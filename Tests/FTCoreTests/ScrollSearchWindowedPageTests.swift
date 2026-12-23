// Android の Web の固定バー・ページの中の窓: 覆いの幾何の判定・逆走査の相手・ヒント跳躍の掴む領域。

import XCTest
@testable import FTCore

final class ScrollSearchWindowedPageTests: XCTestCase {
    private func element(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, frame: FTRect,
                         depth: Int = 2, scrollable: Bool = false) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable ? true : nil)
    }

    private let pageFrame = FTRect(x: 0, y: 324, width: 1280, height: 2460)
    private var page: ElementInfo { element(1, "webView", frame: pageFrame, depth: 1, scrollable: true) }
    private var bar: ElementInfo { element(2, "button", label: "購入", frame: FTRect(x: 639, y: 2544, width: 641, height: 240)) }
    private func row(y: Double) -> ElementInfo {
        element(3, "button", label: "行22", frame: FTRect(x: 0, y: y, width: 1280, height: 150))
    }

    func testARowThatMovedUnderAPinnedButtonIsCovered() {
        let now = [page, bar, row(y: 2580)]
        XCTAssertEqual(TapTargetGeometry.screenPinnedCover(row(y: 2580), previous: [page, bar], in: now)?.label, "購入")
        XCTAssertEqual(TapTargetGeometry.screenPinnedCover(row(y: 2580), previous: [page, bar, row(y: 2900)], in: now)?.label, "購入")
    }

    func testUnmovedTargetsBackgroundsAndMovingNeighboursAreNotCovers() {
        let now = [page, bar, row(y: 2580)]
        XCTAssertNil(TapTargetGeometry.screenPinnedCover(row(y: 2580), previous: now, in: now), "動いていない対象")
        XCTAssertNil(TapTargetGeometry.screenPinnedCover(row(y: 2580), previous: [page], in: now), "相手が新しく現れた")
        let background = element(4, "button", label: "背景", frame: pageFrame)
        XCTAssertNil(TapTargetGeometry.screenPinnedCover(row(y: 900), previous: [page, background], in: [page, background, row(y: 900)]))
    }

    /// 窓(送れる容器)の中の対象と、背面の動かないページの押せる行は取り違えない
    func testAStillRowBehindTheTargetsOwnScrollerIsNotACover() {
        let behind = element(2, "button", label: "品05", frame: FTRect(x: 0, y: 1800, width: 1280, height: 150))
        let sheet = element(3, "scrollView", id: "sh", frame: FTRect(x: 0, y: 1668, width: 1280, height: 1116), scrollable: true)
        let item = element(4, "button", label: "条件03", frame: FTRect(x: 0, y: 1800, width: 1280, height: 140), depth: 3)
        XCTAssertNil(TapTargetGeometry.screenPinnedCover(item, previous: [page, behind, sheet], in: [page, behind, sheet, item]))
    }

    func testTheSearchAsksTheGeometryOnAndroid() async {
        func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                             elements: elements, truncatedCount: 0)
        }
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[]])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let now = snapshot([page, bar, row(y: 2580)])
        // 直前の読みは対象も同じ位置(端に着いた)。基準は始めの読み
        let name = await executor.unhittableUnderAnotherPressable(row(y: 2580), previous: now, start: snapshot([page, bar]), in: now)
        XCTAssertEqual(name, "button \"購入\"")
    }

    func testTheReverseSweepDoesNotTakeAnUndeclaredBrowserBar() {
        let toolbar = FTRect(x: 0, y: 156, width: 1280, height: 168)
        let dialogBody = element(2, "other", id: "dl", frame: FTRect(x: 189, y: 156, width: 903, height: 2370), scrollable: true)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                        elements: [page, dialogBody], truncatedCount: 0)
        XCTAssertNil(ContainerGeometry.reverseSweepArea(scrolled: toolbar, explicit: nil, in: snapshot, isAndroid: true))
        XCTAssertEqual(ContainerGeometry.reverseSweepArea(scrolled: toolbar, explicit: nil, in: snapshot, isAndroid: false), toolbar)
        XCTAssertEqual(ContainerGeometry.reverseSweepArea(scrolled: pageFrame, explicit: nil, in: snapshot, isAndroid: true), pageFrame)
    }

    func testTheHintDragStaysInsideTheNamedFrame() {
        let sheetFrame = FTRect(x: 0, y: 1668, width: 1280, height: 1116)
        let sheet = element(2, "scrollView", id: "sh", frame: sheetFrame, scrollable: true)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                        elements: [page, sheet], truncatedCount: 0)
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[]])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "x"), direction: "down")
        XCTAssertEqual(executor.hintDragArea(step: step, in: snapshot), pageFrame)
        step.scrollFrame = FlowLocator(id: "sh")
        XCTAssertEqual(executor.hintDragArea(step: step, in: snapshot), sheetFrame)
        step.scrollFrame = FlowLocator(id: "missing")
        XCTAssertNil(executor.hintDragArea(step: step, in: snapshot))
    }
}

/// Web の position:sticky の見出し(押せない文字)の下へ送り込まれた行
final class ScrollSearchStickyHeadingCoverTests: XCTestCase {
    private func element(_ ref: Int, _ type: String, label: String? = nil, frame: FTRect, depth: Int = 2,
                         scrollable: Bool = false) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable ? true : nil)
    }
    private let pageFrame = FTRect(x: 0, y: 324, width: 1280, height: 2460)

    private func cover(heading: FTRect, type: String = "staticText", container: String = "webView") -> ElementInfo? {
        let page = element(1, container, frame: pageFrame, depth: 1, scrollable: true)
        let title = element(2, type, label: "n=0", frame: heading)
        let row = element(3, "button", label: "品02", frame: FTRect(x: 0, y: 324, width: 1280, height: 87))
        return TapTargetGeometry.screenPinnedCover(row, previous: [page, title], in: [page, title, row])
    }

    func testAPinnedFullWidthTextAtTheEdgeOfAWebPageCovers() {
        XCTAssertEqual(cover(heading: FTRect(x: 0, y: 324, width: 1280, height: 90))?.label, "n=0")
    }

    /// 行の入れ物が木に出ない頁: 素の depth では直前の見出しが行の祖先に見えるが、keptDepth では兄弟
    private func coverWithPrunedList(headingBefore: FTRect, headingNow: FTRect, rowKept: Int) -> ElementInfo? {
        func node(_ ref: Int, _ type: String, _ label: String, _ frame: FTRect, depth: Int, kept: Int,
                  scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: frame, depth: depth, scrollable: scrollable, keptDepth: kept)
        }
        let page = node(1, "webView", "s1", pageFrame, depth: 1, kept: 0, scrollable: true)
        let row = node(3, "button", "品02", FTRect(x: 0, y: 324, width: 1280, height: 87), depth: 4, kept: rowKept)
        return TapTargetGeometry.screenPinnedCover(row, previous: [page, node(2, "staticText", "n=0", headingBefore, depth: 3, kept: 1)],
                                                   in: [page, node(2, "staticText", "n=0", headingNow, depth: 3, kept: 1), row])
    }

    func testAHeadingThatOnlyPrecedesTheRowIsNotItsAncestor() {
        let heading = FTRect(x: 0, y: 324, width: 1280, height: 90)
        XCTAssertEqual(coverWithPrunedList(headingBefore: heading, headingNow: heading, rowKept: 1)?.label, "n=0")
        // 対照: keptDepth が本当の親と言う見出しは覆いでない
        XCTAssertNil(coverWithPrunedList(headingBefore: heading, headingNow: heading, rowKept: 2))
    }

    func testAPinnedHeadingWhoseHeightJittersStillCovers() {
        let now = FTRect(x: 0, y: 324, width: 1280, height: 93)
        XCTAssertEqual(coverWithPrunedList(headingBefore: FTRect(x: 0, y: 324, width: 1280, height: 90),
                                           headingNow: now, rowKept: 1)?.label, "n=0")
        XCTAssertNil(coverWithPrunedList(headingBefore: FTRect(x: 0, y: 600, width: 1280, height: 93),
                                         headingNow: now, rowKept: 1), "動いてきた文字は固定の見出しでない")
    }

    func testOtherTextsAreNotCovers() {
        XCTAssertNil(cover(heading: FTRect(x: 0, y: 324, width: 700, height: 90)), "幅いっぱいでない")
        XCTAssertNil(cover(heading: FTRect(x: 0, y: 330, width: 1280, height: 90)), "端に接していない")
        XCTAssertNil(cover(heading: FTRect(x: 0, y: 324, width: 1280, height: 90), container: "scrollView"), "Web の頁でない")
        XCTAssertNil(cover(heading: FTRect(x: 0, y: 324, width: 1280, height: 90), type: "other"), "文字でない")
    }
}

/// XCUITest が描かれていない行を容器の左上へ積む形の、大きさ・深さの違う少数
final class ScrollSearchStackedLeftoverTextTests: XCTestCase {
    private func element(_ ref: Int, _ type: String, _ label: String, frame: FTRect, depth: Int,
                         scrollable: Bool = false) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable ? true : nil)
    }

    func testTextsOfOtherSizesOnTheSameClampAreLeftovers() {
        let table = element(1, "table", "", frame: FTRect(x: 0, y: 62, width: 402, height: 812), depth: 1, scrollable: true)
        let clamp = (0..<4).map { element(10 + $0, "staticText", "行を追加\($0)", frame: FTRect(x: 0, y: 132, width: 290, height: 21), depth: 3) }
        let memo = element(20, "textView", "メモ", frame: FTRect(x: 0, y: 132, width: 330, height: 22), depth: 2)
        let field = element(21, "staticText", "フィールドを追加", frame: FTRect(x: 0, y: 132, width: 330, height: 21), depth: 4)
        let row = element(22, "clickable", "先頭の行", frame: FTRect(x: 0, y: 132, width: 370, height: 56), depth: 2)
        let inset = element(23, "staticText", "描かれた文字", frame: FTRect(x: 16, y: 132, width: 200, height: 20), depth: 3)
        let outside = element(24, "staticText", "容器の外の文字", frame: FTRect(x: 0, y: 132, width: 200, height: 20), depth: 1)
        let refs = OcclusionGeometry.stackedRefs([table] + clamp + [memo, field, row, inset, outside])
        XCTAssertTrue(refs.isSuperset(of: [20, 21]), "\(refs.sorted())")
        XCTAssertTrue(refs.isDisjoint(with: [22, 23, 24]), "\(refs.sorted())")
        XCTAssertFalse(OcclusionGeometry.stackedRefs([table, memo, field]).contains(21), "残骸の群が無ければ足さない")
    }
}
