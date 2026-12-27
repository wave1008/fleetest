// キーボードと入力の経路: 閉じた後の覆い・直前の type/clearInput が立てた焦点・RN の「閉じるだけ」の tap・409 の文言

import XCTest
@testable import FTCore

final class KeyboardInputPathsTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, _ id: String, _ f: FTRect, depth: Int = 1, scrollable: Bool? = nil,
                    value: String? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: id, value: value, placeholder: nil, enabled: true,
                            frame: f, depth: depth)
        e.scrollable = scrollable
        return e
    }

    /// F2: 閉じた後の木で中心が下のタブ列に潜っていたら、タブを押さずに断る(注記だけで撃たない)。
    /// 塗り順のある木(`PaintOrder.isReal` = フレームワークが分かる Android)
    func testTapAfterClosingKeyboardRefusesWhenTabBarCoversTheTarget() async throws {
        let log = CallLog()
        let target = el(1, "button", "btn_submit", FTRect(x: 20, y: 700, width: 300, height: 60))
        let tab = el(2, "button", "tab_home", FTRect(x: 0, y: 680, width: 400, height: 120))
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[target]])
        primary.keyboardFrame = FTRect(x: 0, y: 450, width: 400, height: 350)
        primary.afterHideKeyboard = {
            primary.keyboardFrame = nil
            primary.snapshotElements = [[target, tab]]
        }
        let executor = StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_submit")))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertTrue(message.contains("covered by"), message)
        XCTAssertTrue(message.contains("nothing was touched"), message)
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.tap(") }, log.entries.description)
    }

    /// 塗り順の無い木(フレームワーク不明の Android)では、閉じた後の木に載る覆いを再判定せず断らない
    func testTapAfterClosingKeyboardDoesNotRefuseWhenPaintOrderIsUnknown() async throws {
        let log = CallLog()
        let target = el(1, "button", "btn_submit", FTRect(x: 20, y: 700, width: 300, height: 60))
        let tab = el(2, "button", "tab_home", FTRect(x: 0, y: 680, width: 400, height: 120))
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[target]])
        primary.keyboardFrame = FTRect(x: 0, y: 450, width: 400, height: 350)
        primary.afterHideKeyboard = {
            primary.keyboardFrame = nil
            primary.snapshotElements = [[target, tab]]
        }
        let executor = StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_submit")))
        if case .failed(let message) = outcome.status {
            XCTAssertFalse(message.contains("which scrolling its container did not clear"), message)
        }
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("primary.tap(") }, "断った: \(outcome.status) \(log.entries)")
    }

    /// F5: 直前の type が叩いた欄は、焦点の印を木に出さない構成でも clearInput がキーボードの下で閉じずに消す
    func testClearInputRightAfterTypeOnTheSameFieldDoesNotCloseTheKeyboard() async throws {
        let log = CallLog()
        let early = el(1, "textField", "field_single", FTRect(x: 78, y: 100, width: 718, height: 48))
        var covered = early
        covered.frame = FTRect(x: 78, y: 260, width: 718, height: 48)
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[early]])
        primary.tapProbeAnswer = TapProbeResponse(background: true, receiver: "UIView", reason: nil)
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2),
                                    uiFramework: .flutter)
        _ = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "field_single"), text: "abc"))
        primary.snapshotElements = [[covered]]
        primary.keyboardFrame = FTRect(x: 0, y: 218, width: 874, height: 184)
        log.entries.removeAll()
        primary.coordinateTaps.removeAll()
        let outcome = await executor.execute(FlowStep(action: "clearInput", locator: FlowLocator(id: "field_single")))
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("primary.clearInput(") }, "\(outcome.status) \(log.entries)")
        XCTAssertTrue(primary.coordinateTaps.isEmpty, "閉じるために叩いた: \(primary.coordinateTaps)")
    }

    /// F5: replace の type は、自分の消去が欄を叩いて焦点を立てた後に欄がキーボードの下へ潜っても閉じずに打つ
    func testReplaceTypeDoesNotCloseTheKeyboardItselfRaised() async throws {
        let log = CallLog()
        let early = el(1, "textField", "field_single", FTRect(x: 78, y: 100, width: 718, height: 48), value: "old")
        var covered = early
        covered.frame = FTRect(x: 78, y: 260, width: 718, height: 48)
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[early]])
        primary.tapProbeAnswer = TapProbeResponse(background: true, receiver: "UIView", reason: nil)
        primary.onMutatingCall = {
            primary.snapshotElements = [[covered]]
            primary.keyboardFrame = FTRect(x: 0, y: 218, width: 874, height: 184)
        }
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2),
                                    uiFramework: .flutter)
        let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "field_single"),
                                                      text: "abc", replace: true))
        if case .failed(let message) = outcome.status {
            XCTAssertFalse(message.contains("under the soft keyboard"), message)
        }
        XCTAssertTrue(primary.coordinateTaps.isEmpty, "閉じるために叩いた: \(primary.coordinateTaps)")
    }

    /// replace の type も、replace なしと同じく、最初からキーボードの下にある欄へは「送る・副作用なく閉じる」を消去より先に試し、
    /// どちらもできなければ消去も打鍵もせずに断る(消去の焦点のタップがキーの上になり、キーを押して焦点のある別の欄を書き換えうる)
    func testReplaceTypeIntoAFieldUnderAKeyboardThatWillNotCloseRefusesBeforeClearing() async throws {
        let log = CallLog()
        let covered = el(1, "textField", "field_single", FTRect(x: 78, y: 260, width: 718, height: 48), value: "old")
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[covered]])
        primary.keyboardFrame = FTRect(x: 0, y: 218, width: 874, height: 184)
        primary.tapProbeAnswer = TapProbeResponse(background: true, receiver: "UIView", reason: nil)
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2),
                                    uiFramework: .flutter)
        let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "field_single"),
                                                      text: "abc", replace: true))
        guard case .failed(let message) = outcome.status else { return XCTFail("断るはず: \(outcome.status)") }
        XCTAssertTrue(message.contains("under the soft keyboard") && message.contains("pressEnter()"), message)
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.clearInput(") || $0.hasPrefix("primary.type(") },
                       "消去・打鍵を撃った: \(log.entries)")
    }

    /// e2ey F5: RN の ScrollView の中の行は、キーボードが出ている間の最初のタップが閉じるだけなので撃つ前に閉じる
    func testTapOnlyDismissesKeyboardJudgement() {
        let list = el(1, "scrollView", "list_chat", FTRect(x: 0, y: 0, width: 400, height: 500), depth: 0, scrollable: true)
        let row = el(2, "button", "msg_30", FTRect(x: 10, y: 100, width: 380, height: 40), depth: 1)
        let outside = el(3, "button", "btn_send", FTRect(x: 300, y: 520, width: 80, height: 40), depth: 0)
        var shown = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                     elements: [list, row, outside], truncatedCount: 0)
        shown.keyboardFrame = FTRect(x: 0, y: 560, width: 400, height: 240)
        XCTAssertTrue(PreFireGuard.tapOnlyDismissesKeyboard(row, in: shown, framework: .reactNative))
        XCTAssertFalse(PreFireGuard.tapOnlyDismissesKeyboard(outside, in: shown, framework: .reactNative), "ScrollView の外")
        XCTAssertFalse(PreFireGuard.tapOnlyDismissesKeyboard(row, in: shown, framework: .flutter))
        XCTAssertFalse(PreFireGuard.tapOnlyDismissesKeyboard(row, in: shown, framework: nil), "不明は撃つ側")
        var hidden = shown
        hidden.keyboardFrame = nil
        XCTAssertFalse(PreFireGuard.tapOnlyDismissesKeyboard(row, in: hidden, framework: .reactNative))
    }

    /// 行が画面を埋めて叩ける空きが無い RN の反転チャットでは、キーボードを閉じられないまま撃つ。黙って ok にせず、閉じられなかった事実を注記に残す
    func testTapInRNScrollViewThatCannotCloseKeyboardNotesIt() async throws {
        let log = CallLog()
        let list = el(1, "scrollView", "list_chat", FTRect(x: 0, y: 0, width: 400, height: 560), depth: 0, scrollable: true)
        let rows = (0..<7).map { el(2 + $0, "button", "msg_\($0)", FTRect(x: 0, y: Double($0) * 80, width: 400, height: 80), depth: 1) }
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[list] + rows])
        primary.keyboardFrame = FTRect(x: 0, y: 560, width: 400, height: 240)
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2),
                                    uiFramework: .reactNative)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "msg_3")))
        XCTAssertTrue(outcome.driverFallback?.contains("could not be closed before the tap") == true,
                      "\(outcome.status) \(String(describing: outcome.driverFallback))")
    }

    /// F6: ブリッジの 409 の文言(ref を渡せ)を DSL の利用者へ出さない。断られた事実だけ言う
    func testClearInput409MessageDoesNotAdviseARef() async throws {
        let log = CallLog()
        let field = el(1, "textField", "field_single", FTRect(x: 78, y: 100, width: 718, height: 48))
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field]])
        primary.clearInputError = DriverError.badResponse(status: 409, body: "pass the ref of the input element itself")
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        let outcome = await executor.execute(FlowStep(action: "clearInput", locator: FlowLocator(id: "field_single")))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(message.contains("pass the ref"), message)
        XCTAssertTrue(message.contains("HTTP 409"), message)
    }

    /// F1: 409 の理由を推測で言わない(焦点が立っていても 409 は返る)
    func testTypeFocusMissMessageStatesOnlyTheFact() {
        let message = StepExecutor.typeFocusMissMessage(FlowStep(action: "type", locator: FlowLocator(id: "f")), tried: true, isAndroid: false)
        XCTAssertFalse(message.contains("could not give"), message)
        XCTAssertTrue(message.contains("HTTP 409"), message)
    }

    func testRescuedTypeRefusalDoesNotCallTheLastOperationATap() {
        let m = StepExecutor.rescuedTypeRefusalMessage(aimedAt: "textField \"q\"")
        XCTAssertFalse(m.contains("preceding tap") || m.contains("If the tap"), m)
        XCTAssertTrue(m.contains("HTTP 409") && m.contains("textField"), m)
    }

    func testInputFocusMissMessageDoesNotNameIOSBridgesOnAndroid() {
        let step = FlowStep(action: "clearInput", locator: FlowLocator(id: "f"))
        let android = StepExecutor.inputFocusMissMessage(step, verb: "clear", tried: false, isAndroid: true)
        XCTAssertFalse(android.contains("in-app") || android.contains("XCUITest"), android)
        XCTAssertTrue(android.contains("Android bridge") && android.contains("HTTP 409"), android)
        let ios = StepExecutor.inputFocusMissMessage(step, verb: "clear", tried: false, isAndroid: false)
        XCTAssertTrue(ios.contains("no XCUITest bridge"), ios)
    }

    /// 打てなかった後の木に欄が無いときだけ、その事実と scroll: の案内を足す
    func testAFieldGoneFromTheTreeIsNamedWithTheScrollHint() {
        func el(_ ref: Int, _ type: String, _ id: String, y: Double, h: Double, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 400, height: h), depth: ref == 1 ? 0 : 1, scrollable: scrollable)
        }
        func tree(_ extra: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [el(1, "scrollView", "list", y: 60, h: 740, scrollable: true),
                                        el(2, "cell", "a", y: 20, h: 100), el(3, "cell", "b", y: 700, h: 200)] + extra, truncatedCount: 0)
        }
        let step = FlowStep(action: "type", locator: FlowLocator(id: "f"))
        let gone = StepExecutor.inputGoneFromTreeHint(step, in: tree([]))
        XCTAssertTrue(gone.contains("not on the screen now") && gone.contains("scroll: .down"), gone)
        XCTAssertEqual(StepExecutor.inputGoneFromTreeHint(step, in: tree([el(4, "textField", "f", y: 300, h: 40)])), "")
    }
}
