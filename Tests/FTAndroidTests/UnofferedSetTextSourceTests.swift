// 欄が ACTION_SET_TEXT を申告していない間は書かない・空の欄ならキー入力で1回だけ打つ(ブリッジはデバイスでしか動かないのでソースを読む)。

import XCTest

final class UnofferedSetTextSourceTests: XCTestCase {

    private func read(_ file: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("AndroidRunner/src/com/example/ftbridge/\(file)"), encoding: .utf8)
    }

    private func body(_ signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), signature)
        let end = try XCTUnwrap(source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex), signature)
        return String(source[start.upperBound..<end.lowerBound])
    }

    /// 書く4経路のどれも、申告を見てから書く。焦点の無い欄への最後の1回も申告が要る
    func testEveryWriteIsGatedByTheOffer() throws {
        let source = try read("InputInjector.java")
        for (signature, gates) in [
            ("static String setTextAppendingAt(", ["boolean offered = UnofferedSetText.offers(target);", "if (focused && !offered) {",
                                                   "} else if (focused || (offered && SystemClock.uptimeMillis() >= focusGraceUntil && !blindFired)) {"]),
            ("static String clearTextAt(", ["boolean offered = UnofferedSetText.offers(target);", "if (focused && !offered) {",
                                            "} else if (focused || (offered && SystemClock.uptimeMillis() >= focusGraceUntil && !blindFired)) {"]),
            ("static String setTextAppending(UiAutomation ua, String text, long focusWaitMs, boolean replaceAll) {",
             ["boolean offered = UnofferedSetText.offers(focus);", "if (offered) {"]),
            ("static String clearFocused(", ["if (UnofferedSetText.offers(focus)) {"]),
        ] {
            let text = try body(signature, in: source)
            let write = try XCTUnwrap(text.range(of: "performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)"), signature)
            for gate in gates {
                let found = try XCTUnwrap(text.range(of: gate), "\(signature): \(gate)")
                XCTAssertLessThan(found.lowerBound, write.lowerBound, "\(signature): 書いた後に申告を見ている")
            }
        }
        XCTAssertEqual(source.components(separatedBy: "performAction(AccessibilityNodeInfo.ACTION_SET_TEXT").count - 1, 4,
                       "書く経路が増えた: 申告を見る門も足す")
        XCTAssertTrue(source.contains("imeWindowVisible(ua)\n                    && UnofferedSetText.offers(target);"),
                      "申告の無い欄を「焦点あり」と読んでタップを省いている")
    }

    /// 受理の後の失敗文は「何も書いていない」と言わない(入力・消去の4経路)
    func testStateAfterAnAcceptedWriteDoesNotSayNothingWasWritten() throws {
        let source = try read("UnofferedSetText.java")
        XCTAssertTrue(source.contains("return accepted > 0 ? STOPPED_OFFERING : NOT_OFFERED;"))
        XCTAssertTrue(source.contains("state = notOffered(accepted);"))
        let stopped = try XCTUnwrap(source.components(separatedBy: "\n").first { $0.contains("String STOPPED_OFFERING =") })
        XCTAssertFalse(stopped.contains("nothing was written"))
        XCTAssertEqual(try read("InputInjector.java").components(separatedBy: "UnofferedSetText.notOffered(accepted)").count - 1, 2)
    }

    /// 二重に入れない: 受理の後は打たない・空の欄だけ・入力接続を確かめる・送るのは1回だけで、途中の例外を打ち直しへ回さない
    func testKeysAreSentOnceOnlyIntoAnEmptyConnectedField() throws {
        let source = try read("UnofferedSetText.java")
        let entry = try body("String typeByKeysWhenReady(", in: source)
        let accepted = try XCTUnwrap(entry.range(of: "if (accepted > 0) {"))
        XCTAssertLessThan(accepted.lowerBound, try XCTUnwrap(entry.range(of: "keysWhenReady(ua")).lowerBound)

        XCTAssertTrue(entry.contains("return current.isEmpty() && before != null && !before.isEmpty() ? EMPTIED_NOTE : null;"),
                      "空のままの欄を「アプリが受け取った」と読んでいる")

        let ready = try body("private KeyEvent[] keysWhenReady(", in: source)
        XCTAssertTrue(ready.contains("if (!current.isEmpty()) {"))
        XCTAssertTrue(ready.contains("Character.isISOControl("))
        XCTAssertTrue(ready.contains("InputInjector.liveConnectionOwnedBy(ua, field.getPackageName()) == InputInjector.OWNED_NONE"))

        let send = try body("private static String send(", in: source)
        XCTAssertEqual(source.components(separatedBy: "InputInjector.injectKey(").count - 1, 1)
        XCTAssertTrue(send.contains("} catch (RuntimeException e) {"))
        XCTAssertTrue(send.contains("if (sent == 0 && e instanceof BridgeRouter.BridgeException) throw e;"))
        XCTAssertTrue(send.contains("current.length() == text.length() : current.equals(text)"))
        XCTAssertTrue(send.contains("now - changedAt >= QUIET_MS && isTrimmedOrPunctuated(current, text)"))
        XCTAssertTrue(send.contains("current.isEmpty() && !last.isEmpty() && (masked ? last.length() >= text.length() : isTrimmedOrPunctuated(last, text))"))
        let shape = try body("private static boolean isTrimmedOrPunctuated(", in: source)
        XCTAssertTrue(shape.contains("if (current.isEmpty()) return false;"))
        XCTAssertTrue(shape.contains("return !shown.isEmpty() && shown.equals(lettersAndDigits(text));"))
        for forbidden in ["performAction(Acc", "InputInjector.tap("] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
        XCTAssertTrue(source.contains("whether the text reached the field is unknown"), "MCP の撃ち直しの案内を止める印")
    }
}
