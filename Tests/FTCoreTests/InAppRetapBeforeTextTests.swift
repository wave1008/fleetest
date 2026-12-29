// iOS の in-app で tap した欄へ type / clearInput すると欄をもう一度叩き、CMP は焦点のある欄の
// 2度目のタップで編集メニュー(Select All)を出して残す。直前の tap が焦点を立てた欄は叩き直さない。
// in-app の dylib は swift test でリンクされないので、配線はソースを走査して守る。

import XCTest
@testable import FTCore

final class InAppRetapBeforeTextTests: XCTestCase {

    func testSkipsOnlyWhenPriorTapLandedAndAReceiverExists() {
        XCTAssertTrue(FocusLanding.skipsRetapBeforeText(priorTapLanded: true, receiverPresent: true))
        // 焦点を立てた tap が無い(別の欄・焦点無し)= 叩いて焦点を取る
        XCTAssertFalse(FocusLanding.skipsRetapBeforeText(priorTapLanded: false, receiverPresent: true))
        XCTAssertFalse(FocusLanding.skipsRetapBeforeText(priorTapLanded: false, receiverPresent: false))
        // キーボードが閉じて受け口が無い = 叩き直して焦点を取り直す
        XCTAssertFalse(FocusLanding.skipsRetapBeforeText(priorTapLanded: true, receiverPresent: false))
    }

    func testTypeAndClearGateTheSyntheticTapOnTheDecision() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"),
                                encoding: .utf8)
        for (name, next) in [("private func handleType(", "private func handleClear("),
                             ("private func handleClear(", "private static func splitTrailingNewline(")] {
            guard let start = bridge.range(of: name),
                  let end = bridge.range(of: next, range: start.upperBound..<bridge.endIndex)
            else { return XCTFail("\(name) の範囲が見つかりません") }
            let body = bridge[start.upperBound..<end.lowerBound]
            let gate = body.range(of: "FocusLanding.skipsRetapBeforeText(")
            let tap = body.range(of: "self.synthTap(try self.pageTapWindow(ref: ref, at: point) ?? self.nodeWindow(ref: ref) ?? window, point)")
            XCTAssertNotNil(gate, "\(name) は叩き直しの判定を通る")
            XCTAssertNotNil(tap)
            if let gate, let tap { XCTAssertLessThan(gate.lowerBound, tap.lowerBound, "\(name) の合成タップは判定の後ろ") }
            // Web の欄: 押す前に相手を覚え、焦点がページの中で移ってから書く(受け口はページに1つ = 前の欄を消した)
            let mark = body.range(of: "let page = try markPageFocus(ref: ref,"), wait = body.range(of: "try requirePageFocusMoved(page,")
            let write = body.range(of: name.contains("Clear") ? "FTClearTextInFirstResponder()" : "FTInsertTextIntoFirstResponder(")
            if let mark, let tap, let wait, let write {
                XCTAssertTrue(mark.lowerBound < tap.lowerBound && tap.lowerBound < wait.lowerBound && wait.lowerBound < write.lowerBound, name)
            } else { XCTFail("\(name): Web の焦点の確かめが無い") }
            XCTAssertTrue(body.contains("page: page, action:"), "\(name): 枠の確かめを Web に当てない")
            // 焦点のタップの点はキーボードを避ける(中心のままキーを押して焦点の別の欄へ打鍵が入った。OI-163 ①)
            XCTAssertTrue(body.contains("point = try self.focusTapPointOffKeyboard(ref: ref, centre: point)\n                    self.synthTap(try self.pageTapWindow(ref: ref, at: point) ?? self.nodeWindow(ref: ref) ?? window, point)"),
                          "\(name) の焦点のタップがキーボードを避けていない")
        }
    }

    /// replace(ref 付きの clear → type)で、clear が焦点を立てて空にした欄を type が叩き直さない(叩き直すと CMP が
    /// 編集メニュー Select All を残し、結果の文字を覆う・続く探索がメニューの消滅を「動いた」と数える)。記録は空にできたときだけ作る
    func testClearRecordsTheFocusForTheFollowingTypeOnlyWhenCleared() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"),
                                encoding: .utf8)
        guard let start = bridge.range(of: "private func handleClear("),
              let end = bridge.range(of: "private static func splitTrailingNewline(", range: start.upperBound..<bridge.endIndex)
        else { return XCTFail("handleClear の範囲が見つかりません") }
        let body = bridge[start.upperBound..<end.lowerBound]
        let clear = body.range(of: "cleared = FTClearTextInFirstResponder()")
        let record = body.range(of: "if cleared, let focusRecord { lastRefTap = focusRecord }")
        XCTAssertNotNil(record, "handleClear が空にした欄の焦点の記録を残していない")
        if let clear, let record { XCTAssertLessThan(clear.lowerBound, record.lowerBound, "記録は空にした後") }
        XCTAssertTrue(body.contains("focusedFrom = landedByPriorTap ? prior?.before : before"),
                      "叩き直さなかった clear は前の tap の記録の受け口を引き継ぐ")
    }

    /// 焦点を動かしうる要求(pressEnter 等)を挟んだら記録を捨てる(探索: tap(姓) → pressEnter → clearInput(姓) が叩き直さずに
    /// 名を消して ok)。読むだけ・記録を作る tap・記録を使う type / clear は残す
    func testPriorTapRecordIsKeptOnlyAcrossReadsAndTheTextRequests() {
        for (method, path) in [("GET", "/snapshot"), ("GET", "/status"), ("POST", "/tap"), ("POST", "/type"), ("POST", "/clear")] {
            XCTAssertTrue(FocusLanding.keepsPriorTapRecord(method: method, path: path), path)
        }
        for path in ["/pressEnter", "/hidekeyboard", "/swipe", "/drag", "/press", "/doubletap", "/rotate", "/tapprobe", "/pinch"] {
            XCTAssertFalse(FocusLanding.keepsPriorTapRecord(method: "POST", path: path), path)
        }
    }

    /// 配線: 要求の入口で判定し、ref の無い type / clear も記録を捨てる
    func testRouterAndRefLessTextRequestsDropTheRecord() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"),
                                encoding: .utf8)
        // 答えが無い回(nil)も「移っていない」と同じに待つ(== false だと、混んだ台でページが答えない回を素通りさせる)
        XCTAssertEqual(bridge.components(separatedBy: "while InAppWebViewDOM.focusMoved(webView: page, by: deadline) != true {").count - 1, 1)
        XCTAssertTrue(bridge.contains("if !FocusLanding.keepsPriorTapRecord(method: req.method, path: req.path) { lastRefTap = nil }"))
        XCTAssertEqual(bridge.components(separatedBy: "if req.ref == nil { lastRefTap = nil }").count - 1, 2)
    }

    /// XCUITest ランナーの type / clear は、焦点を当てるタップの点が撮り直した木のキーボードの上なら撃たずに断る
    /// (inapp-boost モードの CMP の clearInput はランナーを通る。キーを押して焦点のある別の欄を書き換えた。OI-163 ①)
    func testRunnerFocusTapsCheckTheKeyboardFirst() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runner = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        let guarded = "let point = try focusTapPointOffKeyboard(ref: ref, centre: try resolvePoint(ref: ref, x: nil, y: nil), fresh: fresh)\n"
        // type は叩く前に DR-344 の焦点の控え(6行)を挟む。叩く点は guarded の point のまま
        let landing = "            // 待ちを飛ばす経路(DR-344)で入力欄を叩くときだけ、叩く前の焦点を控えて叩いた欄に焦点が乗るまで見る\n"
            + "            let landing = QuiescenceWait.skipping && refElements[ref].map(TypeReadback.isTextInput) == true\n"
            + "            // キーボードが出ているのに木のどの欄も焦点を持たない = 焦点の欄が画面の外。そのときも控える(叩いても移らないと\n"
            + "            // 前の欄へ打つ。木に居ないので `anotherInputHadFocus` では気づけない)\n"
            + "            let focusOffTree = fresh?.keyboardFrame != nil && !refElements.values.contains { $0.focused == true }\n"
            + "            let markBefore = landing || focusOffTree ? Self.focusMark(app) : nil\n"
        XCTAssertEqual(runner.components(separatedBy: guarded + landing + "            Self.tapBeforeTyping(coordinate(app, point))").count - 1, 1, "type")
        XCTAssertEqual(runner.components(separatedBy: guarded + "                let focusBefore = Self.focusMark(app)\n"
            + "                Self.tapBeforeTyping(coordinate(app, point))").count - 1, 1, "clear")
    }

    /// inapp-boost モードで type / clear を XCUITest へ回す前に、撮り直した欄を主ドライバ(in-app)のキーボードの枠と突き合わせる
    /// (XCTest の枠は焦点が移る間 画面の外で来る)。中心が覆われていれば回さない(in-app が帯を叩くか断る)。
    /// 焦点のある欄・画面の外の枠・覆われていない欄は回してよい
    func testHostKeepsTheFocusTapOffXCUITestUnderTheWitnessKeyboard() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let kb = FTRect(x: 0, y: 538, width: 402, height: 336)
        var field = ElementInfo(ref: 18, type: "textView", identifier: "field_first", label: "姓", value: "AB",
                                placeholder: nil, enabled: true, frame: FTRect(x: 16, y: 608, width: 370, height: 64), depth: 3)
        XCTAssertTrue(TapTargetGeometry.focusTapCentreUnderKeyboard(field, keyboardWitness: kb, screen: screen))
        XCTAssertFalse(TapTargetGeometry.focusTapCentreUnderKeyboard(field, keyboardWitness: nil, screen: screen))
        XCTAssertFalse(TapTargetGeometry.focusTapCentreUnderKeyboard(field, keyboardWitness: FTRect(x: 0, y: 891, width: 402, height: 233),
                                                                     screen: screen), "画面の外の枠はキーボード無し")
        field.focused = true
        XCTAssertFalse(TapTargetGeometry.focusTapCentreUnderKeyboard(field, keyboardWitness: kb, screen: screen), "焦点の欄は叩かない")
        field.focused = nil
        field.frame = FTRect(x: 16, y: 450, width: 370, height: 64)
        XCTAssertFalse(TapTargetGeometry.focusTapCentreUnderKeyboard(field, keyboardWitness: kb, screen: screen))
        field.frame = FTRect(x: 16, y: 484, width: 370, height: 112)
        XCTAssertTrue(TapTargetGeometry.focusTapCentreUnderKeyboard(field, keyboardWitness: kb, screen: screen),
                      "中心が縁にかかる欄も回さない(ランナーは自分の枠が画面の外だと中心を撃つ。帯は in-app が叩く)")
    }
}
