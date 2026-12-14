// in-app ブリッジは、Return のキーを持たないキーボード(数字・電話・小数のパッド)の UITextField / UITextView へ
// Enter を合成しない(人が押せない操作を通さない)。ObjC の実体は単体で動かせないのでソースの形で固定する。
// Compose・Flutter の受け口は keyboardType に答えれば読む(E2EX-CMP・E2EX-Flutter の数字欄で実測)。答えない受け口は変えない。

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
        // 焦点の欄の keyboardType を読むのは共有の `ftFocusedKeyboardType`(数字のパッドの判定と共有)。判定はそれを通す
        let reader = try body(of: "static BOOL ftFocusedKeyboardType(UIKeyboardType *outType) {", in: m, length: 1800)
        let fnRaw = try body(of: "BOOL FTFocusedKeyboardHasNoReturnKey(void) {", in: m, length: 1200)
        let fn = String(fnRaw[..<(fnRaw.range(of: "\n}\n")?.lowerBound ?? fnRaw.endIndex)])   // 隣の関数(数字のパッド)を含めない
        XCTAssertTrue(fn.contains("if (!ftFocusedKeyboardType(&type)) return NO;"), "読めない実体は変えない(NO)")
        XCTAssertFalse(reader.contains("if (ftIsFlutterTextInput(v)) return NO;"), "Flutter の受け口も keyboardType に答えれば読む(数字欄で 4 を答える)")
        XCTAssertTrue(reader.contains("[v isKindOfClass:[UITextField class]]") && reader.contains("[v isKindOfClass:[UITextView class]]"))
        XCTAssertTrue(reader.contains("else if ([v respondsToSelector:@selector(keyboardType)])"), "Compose の受け口は keyboardType に答えれば読む")
        XCTAssertTrue(reader.contains("else return NO;"), "読めない実体は変えない(NO)")
        for kind in ["UIKeyboardTypeNumberPad", "UIKeyboardTypePhonePad", "UIKeyboardTypeDecimalPad"] {
            XCTAssertTrue(fn.contains(kind), kind)
        }
        XCTAssertFalse(fn.contains("NamePhonePad"), "NamePhonePad は Return を持つ")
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
