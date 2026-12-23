// 「打った欄は単一行」の注記の根拠をソース走査で固定する(ブリッジはデバイスでしか動かない)。

import XCTest

final class InputInjectorSingleLineNoteSourceTests: XCTestCase {

    private func body() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("AndroidRunner/src/com/example/ftbridge/InputInjector.java"),
                                encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "static String singleLineFieldNote("))
        let end = try XCTUnwrap(source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex))
        return String(source[start.lowerBound..<end.upperBound])
    }

    /// isMultiLine を申告しない複数行の欄(Compose・Flutter)を単一行と言わない: フレームワークを問わず EditorInfo で確かめる
    func testEveryFieldIsConfirmedByEditorInfoBeforeCallingItSingleLine() throws {
        let note = try body()
        XCTAssertFalse(note.contains("isComposeNode("), "確かめが特定のフレームワークだけに掛かっている")
        let read = try XCTUnwrap(note.range(of: "\n        int[] editor = editorInfo(ua, focus);"), "確かめが分岐の中にある")
        let unknown = try XCTUnwrap(note.range(
            of: "\n        if (editor == null || (editor[0] & TYPE_TEXT_FLAG_MULTI_LINE) != 0) return null;"),
            "読めない・複数行のときに黙っていない")
        let say = try XCTUnwrap(note.range(of: "return SINGLE_LINE_FIELD_NOTE;"))
        XCTAssertLessThan(read.lowerBound, unknown.lowerBound)
        XCTAssertLessThan(unknown.lowerBound, say.lowerBound)
    }

    /// 単一行と確かめられた欄の注記は残す
    func testAConfirmedSingleLineFieldStillGetsTheNote() throws {
        let note = try body()
        XCTAssertEqual(note.components(separatedBy: "return SINGLE_LINE_FIELD_NOTE;").count - 1, 1)
        XCTAssertTrue(note.contains("if (focus == null || focus.isMultiLine()) return null;"))
    }
}
