// キー入力の前の「焦点が立ったか」(`FocusWait.verdict`)は MCP の ft_type と DSL の pressEnter / type が共有する。
// 破ると: 別の欄に焦点が残ったまま Enter を撃つ(前の欄へ飛ぶ)か、焦点を報告しない経路(キーボードは出ている)で待ち切る

import XCTest
@testable import FTCore

final class FocusWaitVerdictTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func field(_ ref: Int, focused: Bool?) -> ElementInfo {
        ElementInfo(ref: ref, type: "textField", identifier: "field_\(ref)", label: nil, value: nil,
                    placeholder: nil, enabled: true, frame: FTRect(x: 16, y: Double(100 * ref), width: 370, height: 44),
                    depth: 2, focused: focused)
    }

    private func tree(_ elements: [ElementInfo], keyboard: FTRect? = nil) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: screen, elements: elements, truncatedCount: 0,
                         keyboardShown: keyboard != nil, keyboardFrame: keyboard)
    }

    func testTargetFocusedIsReached() {
        XCTAssertEqual(FocusWait.verdict(targetIsFocused: true, in: tree([field(1, focused: true)])), .reached)
    }

    func testAnotherFieldFocusedIsElsewhereOnlyWhenATargetIsNamed() {
        let previousStillFocused = tree([field(1, focused: false), field(2, focused: true)])
        XCTAssertEqual(FocusWait.verdict(targetIsFocused: false, in: previousStillFocused), .elsewhere)
        XCTAssertEqual(FocusWait.verdict(targetIsFocused: nil, in: previousStillFocused), .reached)
    }

    func testNobodyFocusedCountsTheKeyboardAsFocus() {
        let unreported = [field(1, focused: nil), field(2, focused: nil)]
        XCTAssertEqual(FocusWait.verdict(targetIsFocused: false, in: tree(unreported, keyboard: FTRect(x: 0, y: 540, width: 402, height: 334))),
                       .reached)
        XCTAssertEqual(FocusWait.verdict(targetIsFocused: nil, in: tree(unreported)), .unreported)
        // 隠れた(画面の外の矩形の)キーボードは出ていない側
        XCTAssertEqual(FocusWait.verdict(targetIsFocused: nil, in: tree(unreported, keyboard: FTRect(x: 0, y: 874, width: 402, height: 334))),
                       .unreported)
    }
}
