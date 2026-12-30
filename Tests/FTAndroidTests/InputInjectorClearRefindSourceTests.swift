// 消去の読み返しは値を読んだ欄だけを見る(欄が押し上げられた後に別の欄を空と読まない)。ブリッジはデバイスでしか動かないのでソース走査

import XCTest

final class InputInjectorClearRefindSourceTests: XCTestCase {

    private func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(
            "AndroidRunner/src/com/example/ftbridge/InputInjector.java"), encoding: .utf8)
    }

    private func clearBody() throws -> String {
        let text = try source()
        let start = try XCTUnwrap(text.range(of: "static String clearTextAt("))
        let end = try XCTUnwrap(text.range(of: "static String setTextAppending(UiAutomation ua"))
        return String(text[start.lowerBound..<end.lowerBound])
    }

    func testTheFieldThatWasReadIsKeptAndReFoundOnlyByASoleId() throws {
        let body = try clearBody()
        XCTAssertTrue(body.contains("AccessibilityNodeInfo target = pinned != null ? pinned"), "控えの欄を使っていない")
        XCTAssertTrue(body.contains("pinned = target;"), "値を読んだ欄を控えていない")
        XCTAssertTrue(body.contains("if (!fresh && pinned != null && shortId != null && root != null) {"))
        XCTAssertTrue(body.contains("target = soleEditableWithId(root, shortId);"))
        XCTAssertTrue(try source().contains("if (found != null) return null;"), "同じ id が2つ以上でも引き直している")
    }

    func testALostFieldIsReportedAsLostNotAsStillHoldingTheValue() throws {
        let body = try clearBody()
        XCTAssertTrue(body.contains("lost = pinned != null && !fresh;"))
        XCTAssertTrue(body.contains("(lost ? LOST_WHILE_CLEARING : lastState)"))
        XCTAssertTrue(body.contains("from before the field was lost"))
    }

    private func clearFocusedBody() throws -> String {
        let text = try source()
        let start = try XCTUnwrap(text.range(of: "static String clearFocused("))
        let end = try XCTUnwrap(text.range(of: "static String pressImeEnter(", range: start.upperBound..<text.endIndex))
        return String(text[start.lowerBound..<end.lowerBound])
    }

    /// ref なしの消去も、受理した欄だけを読む(引き直すと、焦点を前の欄へ戻すアプリで別の欄まで消す)
    func testClearFocusedKeepsTheFieldThatAcceptedTheClear() throws {
        let body = try clearFocusedBody()
        XCTAssertTrue(body.contains("AccessibilityNodeInfo focus = pinned != null ? pinned : root == null ? null : focusedEditable(root);"))
        // 引き直すのは、受理した欄の id と同じ欄が1つだけのとき(焦点からは引き直さない)
        XCTAssertTrue(body.contains("if (!fresh && pinnedId != null"))
        XCTAssertTrue(body.contains("focus = soleEditableWithId(root, pinnedId);"))
        XCTAssertEqual(body.components(separatedBy: "focusedEditable(root)").count - 1, 1)
        XCTAssertTrue(body.contains("(lost ? LOST_WHILE_CLEARING : lastState)"))
    }

    /// web の数値の欄の空の読みは「消えている」の根拠にしない = "" を送ってから、確かめられないと言う
    func testAnEmptyReadOfAWebNumberFieldIsNotReportedAsAlreadyClear() throws {
        for (body, empty, unknown) in [(try clearBody(), "hiddenBefore.note()", "joinNotes(WebNumberField.UNVERIFIABLE_CLEAR_NOTE, hiddenBefore.note())"),
                                       (try clearFocusedBody(), "null", "WebNumberField.UNVERIFIABLE_CLEAR_NOTE")] {
            XCTAssertTrue(body.contains("if (accepted == 0 && WebNumberField.matches("))
            XCTAssertTrue(body.contains("if (!unverifiableEmpty) return \(empty);"))
            XCTAssertTrue(body.contains("if (unverifiableEmpty && accepted > 0) return \(unknown);"))
        }
    }

    /// 消去の note はホストまで運ぶ(ブリッジの応答 → lastActionNote → AndroidDriver の控え)
    func testTheClearNoteReachesTheHost() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        XCTAssertTrue(try read("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java").contains("note = InputInjector.clearFocused("))
        XCTAssertTrue(try read("Sources/FTBridgeClient/BridgeClient+Gestures.swift")
            .contains("ClearedFieldScope.report(res.clearedField)\n        appendActionNote(res.note)"))
        XCTAssertTrue(try read("Sources/FTAndroid/AndroidDriver+TextInput.swift")
            .contains("try await $0.clearInput(ref: target)\n                return $0.lastActionNote"))
    }

    func testMaskedAppendRefusalNamesTheRemedyThatMatchesReplaceByDefault() throws {
        let text = try source()
        XCTAssertTrue(text.contains("drop replace: false (type replaces by default)"))
        XCTAssertFalse(text.contains("Call clearInput first"))
    }
}
