// 受理した欄がキーボードで木から消えた回の読み直しを固定する(ブリッジはデバイスでしか動かないのでソースを読む)。

import XCTest

final class HiddenFieldReadbackSourceTests: XCTestCase {

    private func read(_ file: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("AndroidRunner/src/com/example/ftbridge/\(file)"), encoding: .utf8)
    }

    /// 受理の後・期限切れのときだけ通り、失敗を投げる前に読み直す
    func testRunsOnlyAfterAnAcceptedInputAtTheDeadline() throws {
        let source = try read("InputInjector.java")
        let start = try XCTUnwrap(source.range(of: "static String setTextAppendingAt("))
        let body = source[start.lowerBound...]
        let deadline = try XCTUnwrap(body.range(of: "if (SystemClock.uptimeMillis() >= deadline) {"))
        let call = try XCTUnwrap(body.range(of: """
        HiddenFieldReadback hidden = accepted > 0 && refindFailed
                                ? HiddenFieldReadback.closeKeyboardAndRead(ua, pinned, shortId, combined, before, masked) : null;
        """))
        let thrown = try XCTUnwrap(body.range(of: "\"cannot type into the field that was tapped (\""))
        XCTAssertLessThan(deadline.lowerBound, call.lowerBound)
        XCTAssertLessThan(call.lowerBound, thrown.lowerBound)
        XCTAssertEqual(source.components(separatedBy: "HiddenFieldReadback.closeKeyboardAndRead(").count - 1, 1)
    }

    /// 消す段(ref あり・なし)も、受理の後に欄を見失った期限切れのときだけ通り、失敗を投げる前に確かめる。
    /// 空と読めても消えたと言えない欄(`unverifiableEmpty`)では通らない
    func testClearConfirmsEmptyOnlyAfterAnAcceptedClearThatLostTheField() throws {
        let source = try read("InputInjector.java")
        for (function, next, limit, id, note) in [
            ("static String clearTextAt(", "static AccessibilityNodeInfo soleEditableWithId(", "if (SystemClock.uptimeMillis() >= deadline) {", "shortId",
             "joinNotes(HiddenFieldReadback.NOTE, hiddenBefore.note())"),
            ("static String clearFocused(", "static String pressImeEnter(",
             "if (SystemClock.uptimeMillis() >= (fieldSeen ? deadline : focusDeadline)) {", "pinnedId != null ? pinnedId : pinnedWrapper",
             "HiddenFieldReadback.NOTE"),
        ] {
            let start = try XCTUnwrap(source.range(of: function))
            let end = try XCTUnwrap(source.range(of: next, range: start.upperBound..<source.endIndex))
            let body = source[start.lowerBound..<end.lowerBound]
            let expired = try XCTUnwrap(body.range(of: limit), function)
            let call = try XCTUnwrap(body.range(of: """
            HiddenFieldReadback hidden = accepted > 0 && lost && !unverifiableEmpty
                                    ? HiddenFieldReadback.closeKeyboardAndConfirmEmpty(ua, pinned, \(id), lastRead, masked) : null;
                            if (hidden != null && hidden.shown) return \(note);
            """), function)
            let thrown = try XCTUnwrap(body.range(of: "throw new BridgeRouter.BridgeException(409,", range: expired.upperBound..<body.endIndex), function)
            XCTAssertLessThan(expired.lowerBound, call.lowerBound, function)
            XCTAssertLessThan(call.lowerBound, thrown.lowerBound, function)
            XCTAssertTrue(body.contains("(hidden == null ? \"\" : hidden.fact + \"; \")"), "閉じて確かめた事実を失敗文に載せていない: \(function)")
        }
        XCTAssertEqual(source.components(separatedBy: "HiddenFieldReadback.closeKeyboardAndConfirmEmpty(").count - 1, 2)
    }

    /// 消去は「空」と突き合わせる(消す前が空・不明なら読み直さない)。書く側は空の文字列では通らない
    func testClearMatchesAgainstEmptyAndTypeNeverDoes() throws {
        let source = try read("HiddenFieldReadback.java")
        XCTAssertTrue(source.contains("if (before == null || before.isEmpty()) return null;"))
        XCTAssertTrue(source.contains("return closeAndMatch(ua, accepted, shortId, \"\", before, masked);"))
        XCTAssertTrue(source.contains("if (written == null || written.isEmpty()) return null;"))
        XCTAssertTrue(source.contains("if (accepted == null || shortId == null) return null;"))
    }

    /// 書き直さない・押さない。窓とキーボードを確かめる前に戻るキーを送らない
    func testOnlyClosesTheKeyboardAndReads() throws {
        let source = try read("HiddenFieldReadback.java")
        for forbidden in ["performAction", "InputInjector.tap", "setTextAppending(", "reconnectInput"] {
            XCTAssertFalse(source.contains(forbidden), "読み直しが操作を送っている: \(forbidden)")
        }
        let gate = try XCTUnwrap(source.range(of:
            "if (window < 0 || InputInjector.activeWindowId(ua) != window || !InputInjector.imeWindowVisible(ua)) return null;"))
        let close = try XCTUnwrap(source.range(of: "InputInjector.closeKeyboard(ua);"))
        XCTAssertLessThan(gate.lowerBound, close.lowerBound)
        XCTAssertEqual(source.components(separatedBy: "InputInjector.closeKeyboard(ua);").count - 1, 1)
    }

    /// 成功と言うのは、同じ窓・ただ1つの同じ id・書いたとおりの値のときだけ
    func testSucceedsOnlyOnTheWrittenValueOfTheSoleSameField() throws {
        let source = try read("HiddenFieldReadback.java")
        XCTAssertTrue(source.contains("root == null || root.getWindowId() != window"))
        XCTAssertTrue(source.contains("null : sameField(root, accepted, shortId);"))
        XCTAssertTrue(source.contains("if (field != null && field.refresh()) {"))
        XCTAssertTrue(source.contains("if (!masked) return written.equals(current);"))
        XCTAssertTrue(source.contains(
            "return current.length() == written.length() && before != null && before.length() != written.length();"))
        XCTAssertEqual(source.components(separatedBy: "new HiddenFieldReadback(true").count - 1, 1)
        XCTAssertTrue(source.contains("if (matches(current, written, before, masked)) return new HiddenFieldReadback(true"))
    }

    /// id が入れ物に付く欄(Flutter)は、入れ物が1つ・中の編集欄が1つ・どちらの編集欄も id なし、のときだけ同じ欄とみなす
    func testAFieldInsideAWrapperWithTheIdIsAcceptedOnlyWhenItIsTheOnlyOne() throws {
        let source = try read("HiddenFieldReadback.java")
        for condition in [
            "AccessibilityNodeInfo direct = InputInjector.soleEditableWithId(root, shortId);",
            "if (direct != null || ownId(accepted) != null) return direct;",
            "if (wrapper != null || node.isEditable()) return null;",
            "wrapper == null ? null : soleEditableIn(wrapper);",
            "return inner == null || ownId(inner) != null ? null : inner;",
            "if (found != null) return null;",
            "if (!outer.equals(own)) return null;",
            "if (ownId(p) != null) return soleEditableIn(p) == null ? null : ownId(p);",
        ] {
            XCTAssertTrue(source.contains(condition), condition)
        }
        // 消えた欄は親を辿れないので、入れ物の id は受理した時に控える
        XCTAssertTrue(try read("InputInjector.java").contains("pinnedWrapper = HiddenFieldReadback.wrapperId(focus);"))
    }

    func testBackKeyIsSentOnlyWhileTheKeyboardIsShown() throws {
        let source = try read("InputInjector.java")
        XCTAssertTrue(source.contains("if (imeWindowVisible(ua)) closeKeyboard(ua);"))
        XCTAssertEqual(source.components(separatedBy: "closeKeyboard(ua);").count - 1, 1)
    }
}
