// Compose の1桁ずつの欄へまとめて打つときの「隣の欄へ焦点が移ったか」(`FocusLanding.focusedRowField`)と、in-app ブリッジの配線。

import XCTest
import CoreGraphics
@testable import FTCore

final class ComposeRowFieldTests: XCTestCase {
    private let row: [Int: CGRect] = [
        1: CGRect(x: 24, y: 200, width: 80, height: 56), 2: CGRect(x: 116, y: 200, width: 80, height: 56),
        3: CGRect(x: 208, y: 200, width: 80, height: 56), 4: CGRect(x: 300, y: 200, width: 80, height: 56),
    ]

    func testTheFieldHoldingTheReceiverIsNamedAsFocusMoves() {
        XCTAssertEqual(FocusLanding.focusedRowField(receiver: row[1]!, fields: row), 1)
        XCTAssertEqual(FocusLanding.focusedRowField(receiver: row[2]!.insetBy(dx: 16, dy: 16), fields: row), 2)
    }

    func testAReceiverOutsideTheFieldsNamesNothing() {
        XCTAssertNil(FocusLanding.focusedRowField(receiver: CGRect(x: 0, y: 0, width: 402, height: 100), fields: row))
        XCTAssertNil(FocusLanding.focusedRowField(receiver: row[1]!, fields: [:]))
    }

    /// 普通のフォーム(縦に並ぶ・大きさが違う・枠が重なる)は分けない
    func testOrdinaryFormsAreNotARow() {
        let first = CGRect(x: 16, y: 200, width: 370, height: 56)
        for other in [first.offsetBy(dx: 0, dy: 72), CGRect(x: 390, y: 200, width: 60, height: 56), first] {
            XCTAssertNil(FocusLanding.focusedRowField(receiver: first, fields: [1: first, 2: other]), "\(other)")
        }
    }

    func testTheBridgeSettlesAfterEachCharacterOnlyWhileFocusMoves() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        for line in [
            "guard AppUIFramework(rawValue: uiFramework) == .compose, let receiver = Self.receiverMark()?.rect else { return nil }",
            "guard inserted, rest.isEmpty else { return !inserted || rowField != nil }",
            "if let field = rowField { rowField = mainSync { self.focusedComposeRowField() }.flatMap { $0 == field ? nil : $0 } }",
            "guard let next = rowField == nil ? nextPiece(of: rest, on: typingPage, starts: false) : String(rest.prefix(1)) else {",
        ] { XCTAssertTrue(source.contains(line), line) }
    }
}
