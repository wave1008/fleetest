// in-app の `/screenshot` は 8bit sRGB で描き、PNG の符号化をメインスレッドの外で行う。
// UIKit の実体は単体で動かせないのでソースの形で固定する。

import XCTest

final class InAppScreenshotFormatSourceTests: XCTestCase {
    /// `handleScreenshot` の本体(コメント行を除く)を、mainSync のクロージャの中と後に分ける
    private func handler() throws -> (onMain: String, afterMain: String) {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        let marker = "private func handleScreenshot() throws -> InAppHTTPServer.Response {\n"
        let start = try XCTUnwrap(source.range(of: marker), "\(marker) が見つからない")
        let rest = source[start.upperBound...]
        let end = try XCTUnwrap(rest.range(of: "\n    }\n"), "handleScreenshot の終わりが見つからない")
        let body = rest[..<end.lowerBound].split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        let open = try XCTUnwrap(body.range(of: "mainSync {\n"), "描画はメインで行う")
        let close = try XCTUnwrap(body.range(of: "\n        }\n", range: open.upperBound..<body.endIndex),
                                  "mainSync の後に符号化が無い")
        return (String(body[open.upperBound..<close.lowerBound]), String(body[close.upperBound...]))
    }

    func testDrawsInStandardRangeAndPassesTheFormatToTheRenderer() throws {
        let onMain = try handler().onMain
        XCTAssertTrue(onMain.contains("let format = UIGraphicsImageRendererFormat.preferred()"), "倍率は画面の既定のまま")
        XCTAssertTrue(onMain.contains("format.preferredRange = .standard"), "既定は 16bit Display P3 になる")
        XCTAssertTrue(onMain.contains("UIGraphicsImageRenderer(bounds: key.bounds, format: format)"), "形式を渡さなければ効かない")
        XCTAssertTrue(onMain.contains("drawHierarchy("), "描画はメインで行う")
    }

    func testEncodesThePNGOutsideTheMainThread() throws {
        let parts = try handler()
        XCTAssertFalse(parts.onMain.contains("pngData()"), "符号化でメインを塞がない")
        XCTAssertTrue(parts.afterMain.contains("image.pngData()"))
        XCTAssertFalse(parts.afterMain.contains("mainSync"), "符号化のためにメインへ戻らない")
    }
}
