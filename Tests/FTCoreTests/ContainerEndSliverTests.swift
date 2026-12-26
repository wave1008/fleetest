import XCTest
@testable import FTCore

/// 縦の探索が、容器の進む先の縁で見えている部分に詰められた枠を見つかったにしない判定(幾何 + 申告だけ)
final class ContainerEndSliverTests: XCTestCase {
    private let viewport = FTRect(x: 0, y: 100, width: 400, height: 700)

    private func list(actions: [String]?, frame: FTRect? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: "list", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame ?? viewport, depth: 0, scrollable: true, scrollActions: actions)
    }

    private func card(y: Double, height: Double) -> ElementInfo {
        ElementInfo(ref: 2, type: "view", identifier: "card", label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: y, width: 360, height: height), depth: 1)
    }

    func testSliverAtTheEndOfAContainerThatCanStillMoveKeepsSending() {
        let sliver = card(y: 719, height: 81)
        XCTAssertTrue(ContainerEndSliver.shouldKeepSending(
            element: sliver, viewport: viewport, in: [list(actions: ["forward", "backward"]), sliver], finger: .up))
    }

    func testContainerAtItsEndDoesNotSend() {
        let sliver = card(y: 719, height: 81)
        XCTAssertFalse(ContainerEndSliver.shouldKeepSending(
            element: sliver, viewport: viewport, in: [list(actions: ["backward"]), sliver], finger: .up))
    }

    func testTreeWithoutDeclarationsDoesNotSend() {
        let sliver = card(y: 719, height: 81)
        XCTAssertFalse(ContainerEndSliver.shouldKeepSending(
            element: sliver, viewport: viewport, in: [list(actions: nil), sliver], finger: .up))
    }

    func testElementNotTouchingTheEndDoesNotSend() {
        let inside = card(y: 400, height: 81)
        XCTAssertFalse(ContainerEndSliver.shouldKeepSending(
            element: inside, viewport: viewport, in: [list(actions: ["forward"]), inside], finger: .up))
    }

    func testHorizontalContainerIsIgnored() {
        let sliver = card(y: 719, height: 81)
        XCTAssertFalse(ContainerEndSliver.shouldKeepSending(
            element: sliver, viewport: viewport, in: [list(actions: ["right", "left"]), sliver], finger: .up))
    }

    func testHorizontalSearchIsIgnored() {
        let sliver = card(y: 719, height: 81)
        XCTAssertFalse(ContainerEndSliver.shouldKeepSending(
            element: sliver, viewport: viewport, in: [list(actions: ["forward"]), sliver], finger: .left))
    }

    func testFingerDownLooksAtTheTopEdge() {
        let sliver = card(y: 100, height: 81)
        XCTAssertTrue(ContainerEndSliver.shouldKeepSending(
            element: sliver, viewport: viewport, in: [list(actions: ["backward"]), sliver], finger: .down))
    }

    /// 寄せる距離は「対象が領域に残る分」と「領域の半分」の小さい方(両方向)
    func testBoundedJumpNeverPushesTheElementOutOfTheArea() {
        let low = FTRect(x: 132, y: 632, width: 2268, height: 385)
        func jump(_ e: ElementInfo, _ v: FTRect, _ f: FTSwipeDirection) -> Double {
            ContainerEndSliver.boundedJump(element: e, viewport: v, finger: f, ratio: 0.5)
        }
        XCTAssertEqual(jump(card(y: 773, height: 244), low, .up), 141)
        XCTAssertEqual(jump(card(y: 632, height: 244), low, .down), -141)
        XCTAssertEqual(jump(card(y: 719, height: 81), viewport, .up), 350)
        XCTAssertEqual(jump(card(y: 100, height: 81), viewport, .down), -350)
        XCTAssertEqual(jump(card(y: 90, height: 710), viewport, .up), 0)
    }

    /// 向きの名前の無い申告(forward / backward)の容器でも、直下の子が横に並ぶ(横のカルーセル)なら縦の探索の容器にしない
    /// 伸びる見出しが寄せの大半を取った回だけ残りを送る(Pixel 9 Pro Fold の実測: 891 を頼んで対象は 215 しか動かず、見出しの裏に残った)
    func testRemainingJumpOnlyWhenTheDragFellShortAndTheListCanStillMove() {
        let viewport = FTRect(x: 0, y: 292, width: 2076, height: 1782)
        func remaining(moved: Double, actions: [String]?) -> Double? {
            let list = ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: viewport, depth: 0, scrollable: true, scrollActions: actions)
            let before = FTRect(x: 0, y: 292, width: 2076, height: 137)
            var row = ElementInfo(ref: 2, type: "other", identifier: "row", label: nil, value: nil, placeholder: nil, enabled: true,
                                  frame: before, depth: 1)
            row.frame = FTRect(x: 0, y: 292 + moved, width: 2076, height: 137)
            return ContainerEndSliver.remainingJump(element: row, before: before, jump: -891, viewport: viewport, in: [list, row],
                                                    finger: .down, ratio: 0.5)
        }
        XCTAssertEqual(remaining(moved: 215, actions: ["up", "down"]), -676)
        XCTAssertNil(remaining(moved: 802, actions: ["up", "down"]), "頼んだとおり動いた")
        XCTAssertNil(remaining(moved: 215, actions: ["down"]), "上端に着いた")
        XCTAssertNil(remaining(moved: 215, actions: nil), "申告が無い")
    }

    func testCarouselWithUnnamedActionsIsNotTheVerticalContainer() {
        let carousel = list(actions: ["forward", "backward"], frame: FTRect(x: 0, y: 700, width: 400, height: 100))
        let first = ElementInfo(ref: 2, type: "view", identifier: "c1", label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 20, y: 719, width: 120, height: 81), depth: 1)
        let second = ElementInfo(ref: 3, type: "view", identifier: "c2", label: nil, value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 145, y: 719, width: 120, height: 81), depth: 1)
        let third = ElementInfo(ref: 4, type: "view", identifier: "c3", label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 270, y: 719, width: 120, height: 81), depth: 1)
        XCTAssertFalse(ContainerEndSliver.shouldKeepSending(
            element: first, viewport: viewport, in: [carousel, first, second, third], finger: .up))
    }
}
