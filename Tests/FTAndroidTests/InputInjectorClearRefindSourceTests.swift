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
        let start = try XCTUnwrap(text.range(of: "static void clearTextAt("))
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

    func testMaskedAppendRefusalNamesTheRemedyThatMatchesReplaceByDefault() throws {
        let text = try source()
        XCTAssertTrue(text.contains("drop replace: false (type replaces by default)"))
        XCTAssertFalse(text.contains("Call clearInput first"))
    }
}
