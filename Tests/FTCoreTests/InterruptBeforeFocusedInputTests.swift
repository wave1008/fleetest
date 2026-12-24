// 欄を指定しない入力(type / clearInput / pressEnter)の前でも、宣言した割り込みを閉じることの固定。
// 欄へ直に送る手は木を読まないので、閉じる処理が無いと割り込みに入力を送って失敗する(Android の Google マップの許可で観測)

import XCTest
@testable import FTCore

/// 割り込みが前にある間は欄が木に無く、入力を 409 で断るドライバ
private final class CoveredFieldDriver: AppDriver {
    /// 割り込みが出るまでの木の枚数(0 = 最初から出ている)
    private let appearsAfter: Int
    /// 続けて出る割り込みの枚数
    private var remaining: Int
    /// 閉じた後の欄が焦点を申告するか
    private let reportsFocus: Bool
    /// 閉じるタップを stale-ref で断る回数 / 木を読めない回数
    var staleTaps = 0
    var unreadable = 0
    /// 割り込みが出ていても焦点の残った欄(焦点を奪わないバナー)
    var keepsFocusedField = false
    /// 先に当たる、閉じても消えない別の割り込み
    var showsStubborn = false
    /// 上限を上げて撮るまで、割り込みを間引いて返す
    var truncates = false
    /// 割り込みの後ろで、入力欄でない要素が焦点を申告する
    var focusesNonField = false
    /// 閉じた直後の木を1回読めない
    var unreadableAfterClose = false
    /// 見張りが欄を見た後、入力が届く前に割り込みが出る回数(Android の実測)
    var raisesOnInput = 0
    /// 断りに「何も送っていない」の理由を付けるか(付けるのはブリッジ)
    var saysNotSent = true
    /// 本文は入り、続く Enter だけが断られる(末尾が改行の type)
    var landsTextBeforeRefusal = false
    /// 焦点の欄が、待ちを切り上げない送りでだけ見つかる
    var needsFullWait = false
    /// 割り込みの背後に、焦点を申告しない欄とキーボードが残る
    var keepsKeyboardAndField = false
    /// 断りを始める前に通す入力の数
    var passesFirst = 0
    /// 欄の中身(消去で空になる)
    var fieldValue: String?
    /// 前面のアプリを聞かれたら、別のアプリと答える残りの回数(許可以外のダイアログの持ち主)
    var foreignFronts = 0
    private(set) var focusWaits: [Int?] = []
    private(set) var attempts = 0
    private var raised = false
    private(set) var snapshots = 0
    private(set) var closes = 0
    private(set) var inputs: [String] = []

    init(appearsAfter: Int = 0, dialogs: Int = 1, reportsFocus: Bool = true) {
        self.appearsAfter = appearsAfter
        self.remaining = dialogs
        self.reportsFocus = reportsFocus
    }

    private var covered: Bool { remaining > 0 }
    private func input(_ name: String) async throws {
        attempts += 1
        focusWaits.append(FocusedInputProbe.current?.focusWaitMs)
        if passesFirst > 0 {
            passesFirst -= 1
            if name == "clearInput" { fieldValue = nil }
            inputs.append(name)
            return
        }
        if landsTextBeforeRefusal {
            await FocusedInputProbe.track(.text, ref: nil) { inputs.append(name) }
        }
        let missesFocus = needsFullWait && FocusedInputProbe.current?.focusWaitMs != nil
        if raisesOnInput > 0 || missesFocus {
            if raisesOnInput > 0 { raisesOnInput -= 1; remaining += 1 }
            try await FocusedInputProbe.track(landsTextBeforeRefusal ? .enter : .text, ref: nil) {
                if saysNotSent { FocusedInputProbe.current?.answeredNotSent() }
                throw DriverError.badResponse(status: 409, body: "no-input-focus: nothing has input focus")
            }
        }
        if covered, !keepsFocusedField { throw DriverError.badResponse(status: 409, body: "no-input-focus: nothing has input focus") }
        inputs.append(name)
    }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws { try await input("type") }
    func clearInput(ref: Int?) async throws { try await input("clearInput") }
    func pressEnter() async throws { try await input("pressEnter") }
    func tap(ref: Int) async throws {
        guard covered, ref == 2 else { return }
        if staleTaps > 0 { staleTaps -= 1; throw DriverError.staleRef(detail: "the element moved before the tap") }
        remaining -= 1; closes += 1
        if unreadableAfterClose { unreadable = 1 }
    }
    func foregroundAppID() async -> Probe<String> {
        guard foreignFronts > 0 else { return .value("com.example.app") }
        foreignFronts -= 1
        return .value("com.android.settings")
    }
    func raiseElementLimitOnNextSnapshot(_ max: Int?) { raised = true }
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        snapshots += 1
        if unreadable > 0 {
            unreadable -= 1
            throw DriverError.badResponse(status: 422, body: AndroidBridgeErrorPrefix.noActiveWindowRoot)
        }
        let full = raised
        raised = false
        func element(_ ref: Int, _ type: String, _ id: String, focused: Bool? = nil,
                     value: String? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value,
                        placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: Double(ref) * 50, width: 200, height: 40), depth: 1, focused: focused)
        }
        var elements: [ElementInfo]
        var truncated = 0
        if !covered {
            elements = [element(3, "textField", "field", focused: reportsFocus ? true : nil, value: fieldValue)]
        } else if snapshots <= appearsAfter {
            elements = [element(4, "staticText", "previous_screen")]
        } else if truncates, !full {
            elements = [element(5, "textField", "behind")]
            truncated = 1
        } else {
            elements = [element(1, "staticText", "promo_modal"), element(2, "button", "btn_promo_close")]
        }
        if covered, keepsFocusedField, !truncates || full { elements.append(element(6, "textField", "field", focused: true)) }
        if covered, keepsKeyboardAndField { elements.append(element(9, "textField", "field")) }
        if focusesNonField { elements.append(element(8, "webView", "page", focused: true)) }
        if showsStubborn { elements.append(element(7, "button", "stubborn")) }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: elements, truncatedCount: truncated,
                                keyboardFrame: keepsKeyboardAndField ? FTRect(x: 0, y: 600, width: 402, height: 274) : nil)
    }
}

final class InterruptBeforeFocusedInputTests: XCTestCase {

    private func executor(_ driver: AppDriver, declares: Bool = true) -> StepExecutor {
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        if declares {
            executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "promo_modal"),
                                                                        dismiss: FlowLocator(id: "btn_promo_close"))]
        }
        return executor
    }

    private func assertClosesThenSends(_ step: FlowStep, _ input: String, line: UInt = #line) async {
        let driver = CoveredFieldDriver()
        let outcome = await executor(driver).execute(step)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)", line: line) }
        XCTAssertEqual(driver.closes, 1, line: line)
        XCTAssertEqual(driver.inputs.last, input, line: line)
        XCTAssertTrue(outcome.notes.contains(.interruptionDismissed), "\(outcome.notes)", line: line)
    }

    func testTypeWithoutAFieldClosesTheInterruptionFirst() async {
        await assertClosesThenSends(FlowStep(action: "type", text: "abc"), "type")
    }

    func testClearInputWithoutAFieldClosesTheInterruptionFirst() async {
        await assertClosesThenSends(FlowStep(action: "clearInput"), "clearInput")
    }

    func testPressEnterClosesTheInterruptionFirst() async {
        await assertClosesThenSends(FlowStep(action: "pressEnter"), "pressEnter")
    }

    /// 直前のタップから遅れて出る割り込みも、打てる欄が木に無い間は待って閉じる
    func testWaitsForAnInterruptionThatAppearsLate() async {
        let driver = CoveredFieldDriver(appearsAfter: 3)
        let outcome = await executor(driver).execute(FlowStep(action: "type", text: "abc"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, 1)
    }

    /// 1枚目を閉じると2枚目が出る形(Android の許可)
    func testClosesConsecutiveInterruptions() async {
        let driver = CoveredFieldDriver(dialogs: 2)
        let outcome = await executor(driver).execute(FlowStep(action: "pressEnter"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, 2)
    }

    /// 焦点の残った欄があれば閉じずに送る(閉じるタップが焦点を外すと、通っていた入力が落ちる)
    func testDoesNotTouchABannerThatLeavesTheFieldFocused() async {
        let driver = CoveredFieldDriver()
        driver.keepsFocusedField = true
        let outcome = await executor(driver).execute(FlowStep(action: "pressEnter"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, 0)
        XCTAssertEqual(driver.inputs, ["pressEnter"])
    }

    /// 入力欄でない要素の焦点(WebView 等)は「入力中」と読まない
    func testAFocusedNonFieldDoesNotCountAsAField() async throws {
        let driver = CoveredFieldDriver()
        driver.focusesNonField = true
        var phase = StepExecutor.PhaseAccumulator()
        try await executor(driver).dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.closes, 1)
    }

    /// 間引かれた木に写っていない焦点の欄も、上限を上げて読んでから判断する
    func testAFocusedFieldCutByTheLimitStillPreventsClosing() async throws {
        let driver = CoveredFieldDriver()
        driver.truncates = true
        driver.keepsFocusedField = true
        var phase = StepExecutor.PhaseAccumulator()
        try await executor(driver).dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.closes, 0)
    }

    /// 閉じた直後に木を読めなくても落とさない
    func testAnUnreadableScreenRightAfterClosingDoesNotThrow() async throws {
        let driver = CoveredFieldDriver()
        driver.unreadableAfterClose = true
        var phase = StepExecutor.PhaseAccumulator()
        try await executor(driver).dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.closes, 1)
    }

    /// 閉じるボタンが動き続けても stale-ref を外へ出さない(期限で入力へ進む)
    func testAStaleDismissTapNeverLeavesThePreparation() async throws {
        let driver = CoveredFieldDriver()
        driver.staleTaps = 1000
        var phase = StepExecutor.PhaseAccumulator()
        try await executor(driver).dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.closes, 0)
    }

    /// 木を一瞬読めないだけでは落とさず、読めるようになったら閉じる
    func testAnUnreadableScreenDoesNotFailTheStep() async {
        let driver = CoveredFieldDriver()
        driver.unreadable = 2
        let outcome = await executor(driver).execute(FlowStep(action: "type", text: "abc"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, 1)
    }

    /// 閉じるタップが stale-ref で断られたら、ステップをやり直さずに前処理の中で閉じ直す(やり直すと直前に触った欄の記録が消える)
    func testAStaleDismissTapIsRetriedInsideThePreparation() async throws {
        let driver = CoveredFieldDriver()
        driver.staleTaps = 1
        var phase = StepExecutor.PhaseAccumulator()
        try await executor(driver).dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.closes, 1)
    }

    /// 要素の上限で間引かれた木に割り込みが無ければ、上限を上げて撮り直して閉じる
    func testFindsAnInterruptionThatWasTruncatedFromTheTree() async {
        let driver = CoveredFieldDriver()
        driver.truncates = true
        let outcome = await executor(driver).execute(FlowStep(action: "type", text: "abc"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, 1)
    }

    /// 閉じ切れない宣言があっても、残りの宣言は閉じる
    func testAStubbornInterruptionDoesNotStopTheOthers() async throws {
        let driver = CoveredFieldDriver()
        driver.showsStubborn = true
        let executor = executor(driver)
        executor.interruptHandlers.insert(StepExecutor.InterruptHandler(detect: FlowLocator(id: "stubborn"),
                                                                       dismiss: FlowLocator(id: "stubborn")), at: 0)
        var phase = StepExecutor.PhaseAccumulator()
        try await executor.dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.closes, 1)
    }

    // MARK: 見張りが欄を見た後に出た割り込み(sendingToFocusedField)

    /// ブリッジが「何も送っていない」と言えば、閉じて送り直す(1回だけ入る)
    func testResendsWhenTheInterruptionAppearsAfterTheWatch() async {
        for (step, input) in [(FlowStep(action: "type", text: "abc"), "type"), (FlowStep(action: "clearInput"), "clearInput"),
                              (FlowStep(action: "pressEnter"), "pressEnter")] {
            let driver = CoveredFieldDriver(dialogs: 0)
            driver.raisesOnInput = 1
            let outcome = await executor(driver).execute(step)
            guard case .passed = outcome.status else { XCTFail("\(input): \(outcome.status)"); continue }
            XCTAssertEqual(driver.closes, 1, input)
            XCTAssertEqual(driver.inputs, [input])
            XCTAssertTrue(outcome.notes.contains(.interruptionDismissed), "\(input): \(outcome.notes)")
        }
    }

    /// 理由の無い断りは届いたか分からない = 送り直さない(DR-136)
    func testDoesNotResendARefusalWithoutTheReason() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.raisesOnInput = 1
        driver.saysNotSent = false
        let outcome = await executor(driver).execute(FlowStep(action: "type", text: "abc"))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.attempts, 1)
        XCTAssertEqual(driver.closes, 0)
    }

    /// 本文が入った後の Enter だけの断りで、本文から送り直さない(二重に入る)
    func testDoesNotRetypeWhenOnlyTheTrailingEnterWasRefused() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.raisesOnInput = 1
        driver.landsTextBeforeRefusal = true
        let outcome = await executor(driver).execute(FlowStep(action: "type", text: "abc\n"))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.inputs, ["type"])
    }

    /// 宣言が無ければ従来どおり1回だけ・待ちも切り上げない
    func testWithoutADeclarationNothingChanges() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.raisesOnInput = 1
        let outcome = await executor(driver, declares: false).execute(FlowStep(action: "type", text: "abc"))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.focusWaits, [nil])
    }

    /// 閉じるものが無ければ、ブリッジの上限まで待つ送りを1回だけ足す(遅れて立つ焦点を切り上げで落とさない)
    func testGivesTheFullWaitWhenNothingIsInFront() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.needsFullWait = true
        let outcome = await executor(driver).execute(FlowStep(action: "type", text: "abc"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.focusWaits, [1500, nil])
        XCTAssertEqual(driver.inputs, ["type"])
    }

    /// 断られた後は、キーボードと焦点の無い欄が見えていても閉じに行く(アプリ内の割り込みの背後に欄が残る形)
    func testClosesAfterARefusalEvenIfTheKeyboardAndAFieldAreShown() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.raisesOnInput = 1
        driver.keepsKeyboardAndField = true
        let outcome = await executor(driver).execute(FlowStep(action: "pressEnter"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, 1)
    }

    /// 前の回が欄の中身を消していたら、送り直しの末の失敗でもその事実を言う(送り直した回の欄は空に見える)
    func testAFailureAfterResendingStillSaysTheContentWasCleared() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.fieldValue = "old"
        driver.passesFirst = 1
        driver.raisesOnInput = 1000
        var step = FlowStep(action: "type", text: "abc")
        step.replace = true
        step.fastReplace = false
        let outcome = await executor(driver).execute(step)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.inputs, ["clearInput"])
        XCTAssertTrue(message.contains("had already cleared"), message)
    }

    /// 送らなかった回の「別のアプリが前面」を、送り直して通った回の注記に残さない / 送り直しの無い回では残す
    func testTheResentInputDropsTheForeignFrontNoteOfTheRefusedOne() async {
        for (raises, expected) in [(1, false), (0, true)] {
            let driver = CoveredFieldDriver(dialogs: 0)
            driver.raisesOnInput = raises
            driver.foreignFronts = 1
            let executor = executor(driver)
            executor.launchedBundleID = "com.example.app"
            let outcome = await executor.execute(FlowStep(action: "type", text: "abc"))
            guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertEqual(outcome.notes.contains(.refLessInputOnOtherApp), expected, "\(outcome.notes)")
        }
    }

    /// 閉じた直後に画面を読めなくても、閉じた事実を数えて送り直す
    func testResendsEvenIfTheScreenIsUnreadableRightAfterClosing() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.raisesOnInput = 1
        driver.unreadableAfterClose = true
        let outcome = await executor(driver).execute(FlowStep(action: "pressEnter"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, 1)
        XCTAssertTrue(outcome.notes.contains(.interruptionDismissed), "\(outcome.notes)")
    }

    /// iOS では送り直さない(この理由を返すのは Android のブリッジだけ)
    func testNeverResendsOnIOS() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.raisesOnInput = 1
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        executor.interruptHandlers = self.executor(driver).interruptHandlers
        let outcome = await executor.execute(FlowStep(action: "type", text: "abc"))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.focusWaits, [nil])
    }

    /// 閉じても毎回出直す割り込みは、宣言ごとの上限で止まる
    func testStopsAtTheDismissalLimitWhenItKeepsComingBack() async {
        let driver = CoveredFieldDriver(dialogs: 0)
        driver.raisesOnInput = 1000
        let outcome = await executor(driver).execute(FlowStep(action: "clearInput"))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.closes, InterruptDismissalLimit.maxPerStep)
        XCTAssertEqual(driver.inputs, [])
        XCTAssertTrue(outcome.driverFallback?.contains("was sent again after closing it") == true, outcome.driverFallback ?? "nil")
        XCTAssertFalse(outcome.driverFallback?.contains("nothing was re-sent") == true)
    }

    // MARK: ref の照合が断られた後に閉じる入口(closeDeclaredInterruptionsBeforeResolving)

    private func closeForRef(_ driver: CoveredFieldDriver) async throws -> [String] {
        var pressed: [String] = []
        try await executor(driver).closeDeclaredInterruptionsBeforeResolving { pressed.append($0) }
        return pressed
    }

    /// 続けて出る2枚目も閉じ、押すたびに言う
    func testClosingForARefClosesConsecutiveInterruptions() async throws {
        let driver = CoveredFieldDriver(dialogs: 2)
        let pressed = try await closeForRef(driver)
        XCTAssertEqual(driver.closes, 2)
        XCTAssertEqual(pressed.count, 2, "\(pressed)")
    }

    /// 間引かれた木に割り込みが無ければ、上限を上げて読み直して閉じる
    func testClosingForARefFindsATruncatedInterruption() async throws {
        let driver = CoveredFieldDriver()
        driver.truncates = true
        _ = try await closeForRef(driver)
        XCTAssertEqual(driver.closes, 1)
    }

    /// 閉じた直後に木を読めなくても落とさず、閉じた事実を失わない
    func testClosingForARefKeepsTheFactWhenTheScreenIsUnreadable() async throws {
        let driver = CoveredFieldDriver()
        driver.unreadableAfterClose = true
        let pressed = try await closeForRef(driver)
        XCTAssertEqual(driver.closes, 1)
        XCTAssertEqual(pressed.count, 1, "\(pressed)")
    }

    /// 届かずに断られた押し(stale-ref)は、落とさず・押したとも言わない
    func testClosingForARefDoesNotReportAStaleTap() async throws {
        let driver = CoveredFieldDriver()
        driver.staleTaps = 1000
        let pressed = try await closeForRef(driver)
        XCTAssertEqual(driver.closes, 0)
        XCTAssertEqual(pressed, [])
    }

    /// 普通のタップの 4xx は、番号だけでは届いていないと言わない(システムアラートの押しとはここが違う)
    func testA4xxOfAnOrdinaryTapMayHaveLanded() {
        let error = DriverError.badResponse(status: 409, body: "x")
        XCTAssertTrue(DriverError.tapMayHaveLanded(error))
        XCTAssertFalse(DriverError.systemAlertPressMayHaveLanded(error))
    }

    /// 宣言が無ければ木を読まない / 欄があれば焦点の申告が無くても待たない(読むのは1枚)
    func testCostsNothingWithoutADeclarationAndOneReadWhenAFieldIsShown() async throws {
        let driver = CoveredFieldDriver(dialogs: 0, reportsFocus: false)
        var phase = StepExecutor.PhaseAccumulator()
        try await executor(driver, declares: false).dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.snapshots, 0)
        try await executor(driver).dismissInterruptionBeforeFocusedInput(phase: &phase)
        XCTAssertEqual(driver.snapshots, 1)
    }
}
