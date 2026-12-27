// 空の伏せ字の欄へ当て推量の削除を送らないこと(アプリの入力先がまだ前の欄だと、前の欄の中身が消える)

import XCTest
@testable import FTCore

final class BlindDeletePolicyTests: XCTestCase {
    func testOnlyAMaskedFieldCanBeKnownEmpty() {
        XCTAssertTrue(BlindDeletePolicy.isKnownEmpty(isMasked: true, value: "", placeholder: nil))
        XCTAssertTrue(BlindDeletePolicy.isKnownEmpty(isMasked: true, value: nil, placeholder: "パスワード"))
        XCTAssertTrue(BlindDeletePolicy.isKnownEmpty(isMasked: true, value: "パスワード", placeholder: "パスワード"))
        XCTAssertFalse(BlindDeletePolicy.isKnownEmpty(isMasked: false, value: "", placeholder: nil), "空白だけの中身は読めない")
        XCTAssertFalse(BlindDeletePolicy.isKnownEmpty(isMasked: true, value: "•••", placeholder: "パスワード"))
    }

    /// 伏せ字の並びのプレースホルダは、同じ長さの中身と区別できない
    func testAPlaceholderDrawnAsBulletsIsAmbiguous() {
        XCTAssertFalse(BlindDeletePolicy.isKnownEmpty(isMasked: true, value: "••••••", placeholder: "••••••"))
    }

    func testTheRunnerAsksBeforeTheBlindDelete() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "count: Self.invisibleContentDeleteBurst").count - 1, 1)
        XCTAssertTrue(source.contains("== nil, !Self.readsAsEmptyMaskedField(focused) {"))
        XCTAssertTrue(source.contains("isMasked: element.elementType == .secureTextField,"))
    }

    /// Web の書式を付けられる欄の詰め物の改行だけを「空」とみなす。1つでも条件が欠ければ本物の改行かもしれない
    func testOnlyAWebFillerBreakThatDeletesCannotRemoveCountsAsEmpty() {
        func filler(_ text: String = "\n", textView: Bool = true, rounds: Int = 2, stagnant: Int = 1, web: Bool = true) -> Bool {
            BlindDeletePolicy.isWebFillerBreak(text, isTextView: textView, rounds: rounds, stagnantRounds: stagnant, onWebPage: { web })
        }
        XCTAssertTrue(filler())
        XCTAssertFalse(filler("\n\n"))
        XCTAssertFalse(filler("あ"))
        XCTAssertFalse(filler(textView: false))
        XCTAssertFalse(filler(rounds: 1))
        XCTAssertFalse(filler(stagnant: 0))
        XCTAssertFalse(filler(web: false))
    }
}
