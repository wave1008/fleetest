// ロケータ無しの消去で覚えた欄を引き直すとき、空の identifier は「無い」扱いで frame 照合へ回す。
// 破ると: 空どうしで一致し、id を持たない最初の要素(画面の根など)を欄と取り違えて、別の要素で「消えた」を確かめる

import XCTest
@testable import FTCore

final class MatchFocusedEmptyIdentifierTests: XCTestCase {
    private func element(_ ref: Int, _ type: String, id: String?, frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil,
                    placeholder: nil, enabled: true, frame: frame, depth: 2)
    }

    func testEmptyIdentifierFallsBackToTheFrame() {
        let fieldFrame = FTRect(x: 16, y: 300, width: 370, height: 44)
        let before = element(5, "textField", id: "", frame: fieldFrame)
        let tree = SnapshotResponse(
            sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [element(1, "other", id: "", frame: FTRect(x: 0, y: 0, width: 402, height: 874)),
                       element(9, "textField", id: "", frame: fieldFrame)],
            truncatedCount: 0)
        XCTAssertEqual(ClearedFieldRelocation.matchFocused(before, in: tree)?.ref, 9)
    }

    func testDuplicatedIdentifierPicksTheSameFrameThenTheFocusedOne() {
        let first = FTRect(x: 16, y: 100, width: 370, height: 44)
        let second = FTRect(x: 16, y: 160, width: 370, height: 44)
        let before = element(5, "textField", id: "qty", frame: second)
        func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                             elements: elements, truncatedCount: 0)
        }
        let same = tree([element(1, "textField", id: "qty", frame: first), element(2, "textField", id: "qty", frame: second)])
        XCTAssertEqual(ClearedFieldRelocation.matchFocused(before, in: same)?.ref, 2)

        let moved = FTRect(x: 16, y: 20, width: 370, height: 44)
        var focused = element(4, "textField", id: "qty", frame: moved)
        XCTAssertNil(ClearedFieldRelocation.matchFocused(
            before, in: tree([element(3, "textField", id: "qty", frame: first), focused])), "決まらなければ検証しない")
        focused.focused = true
        XCTAssertEqual(ClearedFieldRelocation.matchFocused(
            before, in: tree([element(3, "textField", id: "qty", frame: first), focused]))?.ref, 4)
    }
}
