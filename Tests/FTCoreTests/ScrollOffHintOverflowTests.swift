// 容器の下端より丸ごと下に置かれて木に残る行(iOS SE3 縦のホーム)も「送れる中身がある」と数え、scroll: の案内を付ける。
// 反例: 本当に収まっている容器・容器の外に並ぶバー(子孫ではない)・横にずれた要素は数えない。
import XCTest
@testable import FTCore

final class ScrollOffHintOverflowTests: XCTestCase {
    private func el(_ ref: Int, _ f: FTRect, id: String, depth: Int) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: f, depth: depth)
        if depth == 0 { e.scrollable = true }
        return e
    }
    private let container = FTRect(x: 0, y: 72, width: 375, height: 532)  // 72..604

    func testRowEntirelyBelowTheContainerEdgeCounts() {
        let tree = [el(1, container, id: "scroll", depth: 0),
                    el(2, FTRect(x: 16, y: 100, width: 343, height: 62), id: "a", depth: 1),
                    el(3, FTRect(x: 16, y: 607, width: 343, height: 62), id: "b", depth: 1)]
        XCTAssertTrue(VerticalListOverflow.contentOverflows(tree[0], in: tree))
    }

    func testRowEntirelyAboveTheContainerEdgeCounts() {
        let tree = [el(1, container, id: "scroll", depth: 0),
                    el(2, FTRect(x: 16, y: -20, width: 343, height: 62), id: "a", depth: 1),
                    el(3, FTRect(x: 16, y: 100, width: 343, height: 62), id: "b", depth: 1)]
        XCTAssertTrue(VerticalListOverflow.contentOverflows(tree[0], in: tree))
    }

    func testContentThatFitsDoesNotCount() {
        let tree = [el(1, container, id: "scroll", depth: 0),
                    el(2, FTRect(x: 16, y: 100, width: 343, height: 62), id: "a", depth: 1),
                    el(3, FTRect(x: 16, y: 540, width: 343, height: 62), id: "b", depth: 1)]
        XCTAssertFalse(VerticalListOverflow.contentOverflows(tree[0], in: tree))
    }

    /// 容器の外に並ぶバー(同じ深さの兄弟 = 子孫ではない)は数えない
    func testBarOutsideTheContainerDoesNotCount() {
        let tree = [el(1, container, id: "scroll", depth: 0),
                    el(2, FTRect(x: 16, y: 100, width: 343, height: 62), id: "a", depth: 1),
                    el(3, FTRect(x: 0, y: 700, width: 375, height: 83), id: "tabbar", depth: 0)]
        XCTAssertFalse(VerticalListOverflow.contentOverflows(tree[0], in: tree))
    }
}
