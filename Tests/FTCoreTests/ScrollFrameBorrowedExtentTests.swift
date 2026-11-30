// XCUITest の木(向きも広さも持たない)で型だけの scrollFrame を解くとき、同じ枠の in-app の要素の広さを借りて払う軸に送れる一致へ移る(OI-448)。
// 破ると: E2EY-RN の iOS 入れ子で `withScrollRight(scrollFrame: ".scrollView")` が先頭の縦の一覧を横に払い、別の棚を送って赤になる

import XCTest
@testable import FTCore

final class ScrollFrameBorrowedExtentTests: XCTestCase {

    private func el(_ ref: Int, type: String, frame: FTRect, extent: ScrollExtent? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: frame, depth: 1, scrollable: true, scrollActions: nil, clickable: nil)
        e.scrollExtent = extent
        return e
    }

    private let listFrame = FTRect(x: 16, y: 157, width: 370, height: 701)
    private let shelfFrame = FTRect(x: 16, y: 180.33, width: 370, height: 120)

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0)
    }

    /// 実測の形: XCUITest の木は scrollView が2つ(広さなし)・in-app の木は型 other で同じ枠に広さがある
    private var xcuitestTree: SnapshotResponse {
        snapshot([el(7, type: "scrollView", frame: listFrame), el(10, type: "scrollView", frame: shelfFrame)])
    }

    private var locator: FlowLocator { var f = FlowLocator(); f.type = "scrollView"; return f }

    private func extent(content: (Double, Double), visible: (Double, Double)) -> ScrollExtent {
        ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: content.0, contentHeight: content.1, visibleWidth: visible.0, visibleHeight: visible.1)
    }

    func testHorizontalSearchMovesToTheShelfWithTheBorrowedExtent() {
        let inApp = snapshot([
            el(4, type: "other", frame: FTRect(x: 16, y: 157, width: 370, height: 701), extent: extent(content: (370, 1553), visible: (370, 701))),
            el(8, type: "other", frame: FTRect(x: 16, y: 180.3333, width: 370, height: 120), extent: extent(content: (740, 120), visible: (370, 120)))])
        XCTAssertEqual(ScrollFrameResolution.resolve(locator, in: xcuitestTree, vertical: false, extentsFrom: inApp)?.ref, 10)
        XCTAssertEqual(ScrollFrameResolution.resolve(locator, in: xcuitestTree, vertical: true, extentsFrom: inApp)?.ref, 7,
                       "縦の探索は先頭の縦の一覧のまま")
        XCTAssertNil(ScrollFrameResolution.resolve(locator, in: xcuitestTree, vertical: false, extentsFrom: inApp)?.scrollExtent,
                     "返すのは XCUITest の木の要素(借りた広さを持ち出さない)")
    }

    func testDoesNotBorrowWhenTwoInAppElementsShareTheFrame() {
        let inApp = snapshot([
            el(4, type: "other", frame: listFrame, extent: extent(content: (370, 1553), visible: (370, 701))),
            el(5, type: "other", frame: listFrame, extent: extent(content: (900, 701), visible: (370, 701))),
            el(8, type: "other", frame: shelfFrame, extent: extent(content: (740, 120), visible: (370, 120)))])
        XCTAssertEqual(ScrollFrameResolution.resolve(locator, in: xcuitestTree, vertical: false, extentsFrom: inApp)?.ref, 7,
                       "先頭の枠の広さが割れうるときは移さない")
    }

    func testNoExtentInTheInAppTreeKeepsTheFirst() {
        let inApp = snapshot([el(4, type: "other", frame: listFrame), el(8, type: "other", frame: shelfFrame)])
        XCTAssertEqual(ScrollFrameResolution.resolve(locator, in: xcuitestTree, vertical: false, extentsFrom: inApp)?.ref, 7)
    }

    /// XCUITest の木で解いた枠は、in-app の木の同じ枠に scrollable があるときだけ払ってよい(CMP の全画面の容器は外す・申告の無い木では門にしない)
    func testXCUITestFrameMustBeAnAppScroller() {
        let inApp = snapshot([el(4, type: "other", frame: listFrame), el(8, type: "other", frame: shelfFrame)])
        XCTAssertTrue(ScrollFrameResolution.xcuitestFrameIsAppScroller(shelfFrame, inApp: inApp))
        XCTAssertFalse(ScrollFrameResolution.xcuitestFrameIsAppScroller(FTRect(x: 0, y: 0, width: 402, height: 874), inApp: inApp))
        var undeclared = inApp
        undeclared.elements = undeclared.elements.map { var e = $0; e.scrollable = nil; return e }
        XCTAssertTrue(ScrollFrameResolution.xcuitestFrameIsAppScroller(FTRect(x: 0, y: 0, width: 402, height: 874), inApp: undeclared))
    }
}
