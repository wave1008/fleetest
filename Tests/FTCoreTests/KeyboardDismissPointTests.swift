import XCTest
@testable import FTCore

/// iOS の hideKeyboard が叩く点(焦点のある欄の左 → 右 → 上 → 下の空き)と、実行機の流れ(当たり判定 → 叩く → 消えたか確かめる)
final class KeyboardDismissPointTests: XCTestCase {

    private func el(_ ref: Int, _ type: String, _ id: String?, _ frame: FTRect, depth: Int,
                    focused: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, focused: focused)
    }

    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let keyboard = FTRect(x: 0, y: 538, width: 402, height: 336)
    private let field = FTRect(x: 16, y: 402, width: 370, height: 64)

    /// 実測の形(住所フォーム・iOS): 全画面のスクロール容器の上に欄が並び、市区町村の欄に焦点
    private func form(extra: [ElementInfo] = []) -> [ElementInfo] {
        [el(1, "scrollView", nil, screen, depth: 0),
         el(2, "staticText", nil, FTRect(x: 56, y: 126, width: 95, height: 22), depth: 1),
         el(3, "textView", "field_city", field, depth: 1, focused: true)] + extra
    }

    private func candidates(_ elements: [ElementInfo], overlays: [FTRect] = []) -> [KeyboardDismissPoint.Choice] {
        KeyboardDismissPoint.candidates(elements: elements, screen: screen, keyboard: keyboard, overlays: overlays)
    }

    /// キーボードの上を下から上へ: 最初の候補はキーボードのすぐ上で、欄にも見出しにも乗らない
    func testScansFromJustAboveTheKeyboardUpward() throws {
        let found = candidates(form())
        let first = try XCTUnwrap(found.first)
        XCTAssertLessThan(first.y, keyboard.y)
        XCTAssertGreaterThan(first.y, field.y + field.height, "キーボードのすぐ上(欄より下)から見るはず")
        XCTAssertEqual(found.map(\.y), found.map(\.y).sorted(by: >), "下から上の順")
        for choice in found {
            XCTAssertFalse(choice.x >= field.x && choice.x <= field.x + field.width
                && choice.y >= field.y && choice.y <= field.y + field.height, "欄の上を候補にした")
        }
    }

    /// 左右の端の1列は戻るジェスチャの帯に入るので、空きが他にあれば候補にしない。端の列にしか空きが無いときは全幅へ戻る
    func testPrefersPointsAwayFromTheScreenEdges() throws {
        let step = screen.width / Double(KeyboardDismissPoint.gridColumns)
        let found = candidates(form())
        XCTAssertFalse(found.isEmpty)
        for choice in found {
            XCTAssertGreaterThanOrEqual(choice.x, step, "左端の列を候補にした")
            XCTAssertLessThanOrEqual(choice.x, screen.width - step, "右端の列を候補にした")
        }
        // 端の列を除いた全域が押せる部品で塞がっていれば、端の列へ戻る(余白を持たない型 = セルで塞ぐ。ボタンで塞いだ形は
        // 余白が端の列まで覆い、余白の外の候補は空 = 呼び手が Done の後に `candidatesIgnoringControlSlop` で端の列を試す
        // = KeyboardDismissEdgeSlopTests.testFallsBackIntoTheSlopWhenNoOtherSpotIsFree)
        let blocker = el(9, "cell", "wide", FTRect(x: step, y: 0, width: screen.width - 2 * step, height: 538), depth: 2)
        let edgeOnly = candidates(form(extra: [blocker]))
        XCTAssertFalse(edgeOnly.isEmpty)
        XCTAssertTrue(edgeOnly.allSatisfy { $0.x < step || $0.x > screen.width - step }, "\(edgeOnly)")
    }

    /// トーストのような画面幅いっぱいでない入れ物の余白は空きに数えない
    func testAToastContainerIsNotAnEmptySpot() {
        let toast = el(4, "other", "toast", FTRect(x: 24, y: 470, width: 354, height: 60), depth: 1)
        let toastText = el(5, "staticText", nil, FTRect(x: 120, y: 490, width: 160, height: 20), depth: 2)
        for choice in candidates(form(extra: [toast, toastText])) {
            XCTAssertFalse(choice.x >= 24 && choice.x <= 378 && choice.y >= 470 && choice.y <= 530, "トーストの上を候補にした")
        }
    }

    /// 木に出ない重ねウィンドウ(overlayWindowFrames)の上も除く
    func testOverlayWindowFramesAreExcluded() {
        let overlay = FTRect(x: 0, y: 470, width: 402, height: 68)
        for choice in candidates(form(), overlays: [overlay]) {
            XCTAssertFalse(choice.y >= 470 && choice.y <= 538, "重ねウィンドウの上を候補にした")
        }
    }

    // MARK: - 実行機の流れ

    private let background = TapProbeResponse(background: true, receiver: "UIView", reason: nil)

    func testIOSHideKeyboardTapsAConfirmedSpotAboveTheKeyboardAndPassesWhenTheKeyboardGoes() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.keyboardFrames = [keyboard, nil]
        driver.tapProbeAnswer = background
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.coordinateTaps.count, 1)
        XCTAssertLessThan(try XCTUnwrap(driver.coordinateTaps.first).y, keyboard.y, "キーボードの上を叩くはず")
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.hideKeyboard") }, "iOS はブリッジの hideKeyboard を撃たない")
        XCTAssertTrue(outcome.driverFallback?.contains("above the keyboard") == true, outcome.driverFallback ?? "nil")
        XCTAssertFalse(executor.hideKeyboardFoundNoKeyboard, "閉じたのに「出ていなかった」の印を立てた")
    }

    /// 当たり判定に答えないブリッジ(XCUITest だけ)は木だけで決めて叩き、確かめていないことを注記に出す
    func testIOSHideKeyboardFallsBackToTheTreeWhenTheBridgeCannotTell() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        // 木だけで決める点は、続けて2回の木が同じ点を選んでから叩く(木がキーボードの枠に追いつく前の点を叩かない)
        driver.keyboardFrames = [keyboard, keyboard, nil]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.coordinateTaps.count, 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(driver.coordinateTaps.first).y, 126, "木に載る最も上の要素より上は叩かない")
        XCTAssertTrue(outcome.driverFallback?.contains("chosen from the tree only") == true, outcome.driverFallback ?? "nil")
    }

    /// どの点も木に載らないものの上(トーストの窓が前面等)のまま上限まで変わらなければ叩かない
    func testIOSHideKeyboardDoesNotTapWhenEverySpotCouldReact() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = TapProbeResponse(background: false, receiver: "ToastWindow",
                                                 reason: "another window is in front there (a toast or another overlay)")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("spot(s) checked, none could be tapped"), message)
        XCTAssertTrue(message.contains("ToastWindow"), message)
        XCTAssertTrue(driver.coordinateTaps.isEmpty)
    }

    /// 同じ点が同じ拒否を返し続けるなら、既定の待ち(5秒)を使い切らずに次の手段へ進む。失敗文は待った秒数を事実で言う
    func testIOSHideKeyboardStopsWaitingWhenTheSameSpotKeepsBeingRefused() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = TapProbeResponse(background: false, receiver: "UITextEffectsWindow",
                                                 reason: "another window is in front there (a toast or another overlay)")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 8))
        executor.hideKeyboardFallsBackToEnter = false  // Enter 後の閉じるのを待つ時間をこのテストに混ぜない
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        let elapsed = clock.now - start
        XCTAssertLessThan(elapsed, .seconds(5), "同じ拒否が続くのに待ち続けた(待ちの上限は 8 秒)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the answers did not change"), message)
        XCTAssertFalse(message.contains("waited 8s"), message)
        XCTAssertTrue(driver.coordinateTaps.isEmpty)
    }

    /// トーストが消えるのを待ってから叩く(最初の木ではトーストが欄の周りを覆い、次の木で消えている)
    func testIOSHideKeyboardWaitsForAToastToGoAway() async throws {
        let log = CallLog()
        // 最初の木ではキーボードの上一面をトースト(画面幅より狭い入れ物)が覆い、次の木で消えている
        let toast = el(4, "other", "toast", FTRect(x: 1.5, y: 0, width: 399, height: 538), depth: 1)
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form(extra: [toast]), form()])
        driver.keyboardFrames = [keyboard, keyboard, nil]
        driver.tapProbeAnswer = background
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.coordinateTaps.count, 1)
    }

    func testIOSHideKeyboardFailsWithTheFactWhenTheAppKeepsTheKeyboard() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("is still shown: tapping"), message)
        XCTAssertTrue(message.contains("sent Enter"), message)
        XCTAssertTrue(log.entries.contains("primary.pressEnter"), log.entries.description)
    }

    /// 背景を叩いても閉じなければ Enter を送り、閉じたら成功(Enter で欄の確定操作が走ったことを注記に出す)
    func testIOSHideKeyboardFallsBackToEnterWhenTappingDoesNotCloseIt() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.afterPressEnter = { driver.keyboardFrame = nil }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.coordinateTaps.count, 1, "先に背景を叩くはず")
        XCTAssertTrue(log.entries.contains("primary.pressEnter"), log.entries.description)
        XCTAssertTrue(outcome.driverFallback?.contains("so sent Enter") == true, outcome.driverFallback ?? "nil")
        XCTAssertFalse(outcome.driverFallback?.contains("gone after Enter") == true, "画面は変わっていない: \(outcome.driverFallback ?? "nil")")
    }

    /// 実測の形(E2EX-iOS・SwiftUI の .alert の入力欄): 背景のタップでは閉じず、Enter がアラートの既定のボタン(保存)を発火させて
    /// ダイアログごと閉じた。✅ のままでも、Enter の後に消えた要素を注記で言う(画面を叩いて閉じた経路と同じ判定)
    func testIOSHideKeyboardSaysWhatEnterMadeDisappear() async throws {
        let log = CallLog()
        let alert = [el(1, "other", nil, screen, depth: 0),
                     el(2, "alert", "dialog", FTRect(x: 60, y: 200, width: 282, height: 220), depth: 1),
                     el(3, "textField", "field_prompt", FTRect(x: 76, y: 280, width: 250, height: 36), depth: 2, focused: true),
                     el(4, "button", "btn_save", FTRect(x: 201, y: 370, width: 141, height: 44), depth: 2)]
        let saved = [el(1, "other", nil, screen, depth: 0),
                     el(5, "staticText", "txt_dialogs_result", FTRect(x: 16, y: 120, width: 200, height: 22), depth: 1)]
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [alert])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.afterPressEnter = { driver.keyboardFrame = nil; driver.snapshotElements = [saved] }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains("so sent Enter"), note)
        XCTAssertTrue(note.contains("gone after Enter"), note)
        XCTAssertTrue(note.contains("#btn_save"), note)
    }

    /// Enter へ進まない設定(MCP)なら、閉じなければ Enter を送らずに失敗
    func testIOSHideKeyboardWithoutEnterFallbackFailsWithoutSendingEnter() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.afterPressEnter = { driver.keyboardFrame = nil }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        executor.hideKeyboardFallsBackToEnter = false
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("Enter was not sent"), message)
        XCTAssertFalse(log.entries.contains("primary.pressEnter"), log.entries.description)
        XCTAssertEqual(driver.coordinateTaps.count, 1)
    }

    /// Return の無いキーボード(数字パッド等)でブリッジが Enter を断ったら、hideKeyboard は「Enter で閉じた」と言わず、
    /// 背景では閉じなかった事実と断りの理由を言う(種別は付けない = 背景のタップは撃った。argument-rejected は「触れていない」と読まれる)
    func testIOSHideKeyboardDoesNotReportSuccessWhenTheBridgeRefusesEnterForALackOfReturnKey() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.pressEnterError = DriverError.argumentRejected(detail: "the focused field's keyboard has no Return key")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the keyboard is still shown"), message)
        XCTAssertTrue(message.contains("Enter was not sent") && message.contains("no Return key"), message)
        XCTAssertNil(outcome.failureKind)
    }

    /// ブリッジの断りの本文が「did not press Enter: 」で始まっても、「Enter was not sent: 」の後ろで否定を二重にしない
    func testIOSHideKeyboardDoesNotDoubleTheNegationWhenTheRefusalBodyStartsWithDidNotPressEnter() async throws {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.pressEnterError = DriverError.argumentRejected(detail: "did not press Enter: the focused field's keyboard has no Return key")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("Enter was not sent: the focused field's keyboard has no Return key"), message)
        XCTAssertFalse(message.contains("did not press Enter"), message)
    }

    /// 外す書き出しは in-app ブリッジの断りの本文と同じ文字列(ブリッジ側だけ変わると黙って否定の二重に戻る)
    func testPressEnterRefusalPrefixMatchesTheInAppBridgeBody() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        XCTAssertTrue(bridge.contains("\"\(StepExecutor.pressEnterRefusalPrefix)\""), "InAppBridge の pressEnter の断りの書き出しが変わった")
    }

    /// XCUITest ランナーが焦点の無い Enter を 422 で断ったら、hideKeyboard は pressEnter 向けの本文をそのまま出さず、
    /// 背景では閉じなかった事実と「焦点の欄が無い」を hideKeyboard の言葉で言う(Apple マップで検索の後に焦点の無いキーボードが残った形)
    func testIOSHideKeyboardRephrasesTheRunnersNoFocusEnterRefusal() async throws {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.pressEnterError = DriverError.badResponse(status: 422, body: "nothing has keyboard focus, so Enter has nowhere to go."
            + " Tap the input field first (or type into it), then press Enter")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the keyboard is still shown: tapping"), message)
        XCTAssertTrue(message.contains("Enter was not sent: nothing has keyboard focus"), message)
        XCTAssertTrue(message.contains("hideKeyboard() again"), message)
        XCTAssertFalse(message.contains("then press Enter"), message)
        XCTAssertNil(outcome.failureKind)
    }

    /// inapp-boost モードの形: in-app の Enter が焦点無しの 409 → XCUITest へ回した Enter もランナーが 422 で断る。同じく言い換える
    func testIOSHideKeyboardRephrasesTheRunnersNoFocusRefusalAfterTheInAppFallback() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        let typeDriver = FakeAppDriver(name: "type", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.pressEnterError = DriverError.badResponse(status: 409, body: "could not fire Enter via the in-app bridge")
        typeDriver.pressEnterError = DriverError.badResponse(status: 422, body: "nothing has keyboard focus, so Enter has nowhere to go."
            + " Tap the input field first (or type into it), then press Enter")
        let executor = StepExecutor(driver: driver, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(log.entries.contains("type.pressEnter(throws)"), log.entries.description)
        XCTAssertTrue(message.contains("Enter was not sent: nothing has keyboard focus"), message)
        XCTAssertFalse(message.contains("then press Enter"), message)
        XCTAssertNil(outcome.failureKind)
    }

    /// 言い換えの目印はランナーの断りの本文と同じ文字列(ランナー側だけ変わると黙って pressEnter の文言に戻る)
    func testRunnerPressEnterNoFocusPrefixMatchesTheRunnerBody() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runner = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter.swift"), encoding: .utf8)
        XCTAssertTrue(runner.contains("\"\(StepExecutor.runnerPressEnterNoFocusPrefix).\""), "ランナーの pressEnter の断りの書き出しが変わった")
    }

    /// in-app ブリッジが「焦点の Flutter の欄のリターンキーは改行」と断ったら、hideKeyboard は XCUITest の Enter へ回さずに止める
    /// (回すと改行が入って値が変わり、閉じない = OI-245)。種別は付けない(背景のタップは撃った)
    func testIOSHideKeyboardDoesNotSendEnterWhenTheFocusedFieldsReturnKeyInsertsALine() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        let typeDriver = FakeAppDriver(name: "type", log: log, snapshotElements: [form()])
        driver.keyboardFrame = keyboard
        driver.tapProbeAnswer = background
        driver.pressEnterError = DriverError.returnKeyInsertsLine(detail: "did not press Enter")
        typeDriver.afterPressEnter = { driver.keyboardFrame = nil }
        let executor = StepExecutor(driver: driver, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the keyboard is still shown: tapping"), message)
        XCTAssertTrue(message.contains("Enter was not sent") && message.contains("inserts a new line"), message)
        XCTAssertFalse(log.entries.contains("type.pressEnter"), log.entries.description)
        XCTAssertNil(outcome.failureKind)
    }

    /// 同じ断りでも pressEnter そのものは XCUITest の Enter へ回す(人の Enter と同じく改行が入るのが正しい)
    func testPressEnterStillFallsBackToXCUITestWhenTheReturnKeyInsertsALine() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        let typeDriver = FakeAppDriver(name: "type", log: log, snapshotElements: [form()])
        driver.pressEnterError = DriverError.returnKeyInsertsLine(detail: "did not press Enter")
        let executor = StepExecutor(driver: driver, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "pressEnter"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(log.entries.contains("type.pressEnter"), log.entries.description)
    }

    /// XCUITest ブリッジの無い構成の pressEnter: 焦点はある(ブリッジが焦点の欄のリターンキーを読んだ)ので「欄を叩け」と言わず、専用の文言で失敗
    func testPressEnterWithoutXCUITestSaysTheReturnKeyIsTheDefaultInsteadOfAskingForATap() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        driver.pressEnterError = DriverError.returnKeyInsertsLine(detail: "did not press Enter")
        let executor = StepExecutor(driver: driver, typeDriver: nil, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await executor.execute(FlowStep(action: "pressEnter"))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("return key is the default"), message)
        XCTAssertFalse(message.lowercased().contains("tap"), message)
        XCTAssertEqual(outcome.failureKind, .argumentRejected)
    }

    func testIOSHideKeyboardDoesNothingWhenNoKeyboardIsShown() async throws {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [form()])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(driver.coordinateTaps.isEmpty, "キーボードが無いのに叩いた")
    }
}
