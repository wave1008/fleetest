// in-app ブリッジは、Return のキーを持たないキーボード(数字・電話・小数のパッド)の UITextField / UITextView へ
// Enter を合成しない(人が押せない操作を通さない)。ObjC の実体は単体で動かせないのでソースの形で固定する。
// Compose の受け口は keyboardType に答えれば読む(E2EX-CMP の数字欄で実測)。読めない実体(Flutter の受け口・答えない受け口)は変えない。

import XCTest
@testable import FTCore

final class InAppNoReturnKeySourceTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func body(of marker: String, in text: String, length: Int = 1200) throws -> String {
        let start = try XCTUnwrap(text.range(of: marker), "\(marker) が見つからない")
        return String(text[start.upperBound...].prefix(length))
    }

    func testTheDetectorReadsOnlyUIKitFieldsAndOnlyThePadsWithoutReturn() throws {
        let m = try source("InAppBridge/Sources/InAppInput.m")
        let fn = try body(of: "BOOL FTFocusedKeyboardHasNoReturnKey(void) {", in: m, length: 1800)
        XCTAssertTrue(fn.contains("if (ftIsFlutterTextInput(v)) return NO;"), "Flutter の受け口は読まない")
        XCTAssertTrue(fn.contains("[v isKindOfClass:[UITextField class]]") && fn.contains("[v isKindOfClass:[UITextView class]]"))
        XCTAssertTrue(fn.contains("else if ([v respondsToSelector:@selector(keyboardType)])"), "Compose の受け口は keyboardType に答えれば読む")
        for kind in ["UIKeyboardTypeNumberPad", "UIKeyboardTypePhonePad", "UIKeyboardTypeDecimalPad"] {
            XCTAssertTrue(fn.contains(kind), kind)
        }
        XCTAssertFalse(fn.contains("NamePhonePad"), "NamePhonePad は Return を持つ")
        XCTAssertTrue(fn.contains("else return NO;"), "読めない実体は変えない(NO)")
    }

    func testPressEnterRefusesBeforeSendingAndWithTheInvalidArgumentReason() throws {
        let swift = try source("InAppBridge/Sources/InAppBridge.swift")
        let fn = try body(of: "private func handlePressEnter() throws -> InAppHTTPServer.Response {", in: swift, length: 1400)
        let gate = try XCTUnwrap(fn.range(of: "FTFocusedKeyboardHasNoReturnKey()"))
        let send = try XCTUnwrap(fn.range(of: "FTPressEnterOnComposeFirstResponder()"))
        XCTAssertLessThan(gate.lowerBound, send.lowerBound, "断りは Enter を撃つより前")
        XCTAssertTrue(fn.contains("reason: BridgeAPI.invalidArgumentReason"))
    }

    /// Flutter の既定(↵)の欄への Enter は撃たずに理由付きで断る(Flutter の受け口だけ・UIReturnKeyDefault だけ)
    func testPressEnterRefusesAFlutterFieldWhoseReturnKeyInsertsALineBeforeSending() throws {
        let m = try source("InAppBridge/Sources/InAppInput.m")
        let detector = try body(of: "BOOL FTFocusedFlutterReturnKeyInsertsLine(void) {", in: m, length: 500)
        XCTAssertTrue(detector.contains("if (!ftIsFlutterTextInput(v)"), "Flutter の受け口だけ")
        XCTAssertTrue(detector.contains("== UIReturnKeyDefault;"))
        let swift = try source("InAppBridge/Sources/InAppBridge.swift")
        let fn = try body(of: "private func handlePressEnter() throws -> InAppHTTPServer.Response {", in: swift, length: 1400)
        let gate = try XCTUnwrap(fn.range(of: "FTFocusedFlutterReturnKeyInsertsLine()"))
        let send = try XCTUnwrap(fn.range(of: "FTPressEnterOnComposeFirstResponder()"))
        XCTAssertLessThan(gate.lowerBound, send.lowerBound, "断りは Enter を撃つより前")
        XCTAssertTrue(fn.contains("reason: BridgeAPI.returnKeyInsertsLineReason"))
    }

    func testTypeWithTrailingNewlineDoesNotFireReturnOnAKeyboardWithoutOne() throws {
        let swift = try source("InAppBridge/Sources/InAppBridge.swift")
        XCTAssertTrue(swift.contains("enterFired = noReturnKey ? false : FTPressEnterOnComposeFirstResponder()"))
        XCTAssertTrue(swift.contains("if noReturnKey { throw InAppError(422, Self.noReturnKeyMessage(typed: true)) }"))
    }
}
