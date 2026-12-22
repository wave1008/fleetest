// 空の UITextView(縦に伸びる SwiftUI の TextField)の accessibilityValue = placeholder を value に入れない。
// in-app の dylib は swift test でリンクされないのでソースを走査する。

import XCTest

final class InAppTextViewPlaceholderTests: XCTestCase {
    private func snapshotSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppSnapshot.swift"), encoding: .utf8)
    }

    private func body(of marker: String, in s: String) throws -> String {
        let start = try XCTUnwrap(s.range(of: marker))
        return String(s[start.upperBound...].prefix(500))
    }

    func testValueStringDropsEmptyTextViewAndTextField() throws {
        let s = try snapshotSource()
        XCTAssertTrue(try body(of: "private static func valueString(", in: s).contains("isEmptyTextInput(node)"))
        let empty = try body(of: "static func isEmptyTextInput(", in: s)
        XCTAssertTrue(empty.contains("node as? UITextField"))
        XCTAssertTrue(empty.contains("node as? UITextView"), "UITextView も UITextField と同じ除外")
    }

    func testPlaceholderFieldReadsTextViewAndOnlyWhenEmpty() throws {
        let s = try snapshotSource()
        XCTAssertTrue(s.contains("placeholder: placeholderString(node),"))
        let b = try body(of: "private static func placeholderString(", in: s)
        XCTAssertTrue(b.contains("node is UITextView, isEmptyTextInput(node)"), "実テキストがあるときは placeholder を出さない")
        XCTAssertTrue(b.contains("accessibilityValue"))
    }

    /// `ElementInfo.inputEmpty` は実物(UITextField / UITextView)の text が空と読めた欄だけ(`isEmptyTextInput` と同じ判定。DR-361)
    func testInputEmptyIsDeclaredOnlyFromTheRealTextInput() throws {
        let s = try snapshotSource()
        XCTAssertTrue(s.contains("inputEmpty: Self.declaresInputEmpty(node) ? true : nil"), "申告は isEmptyTextInput の1つの判定から")
        let empty = try body(of: "static func isEmptyTextInput(", in: s)
        XCTAssertTrue(empty.contains("(tf.text ?? \"\").isEmpty"), "text が空のときだけ(accessibilityValue は placeholder を返す)")
    }

    /// UISearchTextField はトークンを持つ間は空と申告しない。`valueString` の placeholder 除外(`isEmptyTextInput`)は変えない
    func testInputEmptyIsNotDeclaredWhileASearchFieldHoldsTokens() throws {
        let s = try snapshotSource()
        let declare = try body(of: "static func declaresInputEmpty(", in: s)
        XCTAssertTrue(declare.contains("isEmptyTextInput(node)"))
        XCTAssertTrue(declare.contains("node as? UISearchTextField") && declare.contains("search.tokens.isEmpty"))
        XCTAssertTrue(try body(of: "private static func valueString(", in: s).contains("isEmptyTextInput(node)"),
                      "placeholder の除外はトークンを見ない従来の判定のまま")
    }
}
