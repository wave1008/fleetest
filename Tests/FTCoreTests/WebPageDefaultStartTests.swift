// 枠なしの縦の払いの既定の始点が Web のページの外(横向きのアプリの上のバー)に落ちる回(`WebPageLane.pageMissedByDefaultStart`)

import XCTest
@testable import FTCore

final class WebPageDefaultStartTests: XCTestCase {
    private let landscape = FTRect(x: 0, y: 0, width: 2856, height: 1280)
    private let portrait = FTRect(x: 0, y: 0, width: 1280, height: 2856)

    private func page(top: Double, bottom: Double? = nil, in screen: FTRect, directions: [String]? = ["up", "down"], depth: Int = 1) -> ElementInfo {
        var page = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: top, width: screen.width, height: (bottom ?? screen.height - 100) - top), depth: depth)
        if let directions { page.declareScroll(directions) }
        return page
    }

    private func tree(_ elements: [ElementInfo], _ screen: FTRect) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }

    private func missed(_ elements: [ElementInfo], _ screen: FTRect, finger: FTSwipeDirection = .down,
                        step: FlowStep = FlowStep(action: "scrollTo"), stale: Bool = false) -> FTRect? {
        WebPageLane.pageMissedByDefaultStart(step: step, finger: finger, intent: .search, in: tree(elements, screen), pageReportIsStale: { stale })
    }

    /// 既定の始点は 1280 × 0.3 = 384。上端 396 のページだけが外れる
    func testOnlyAPageBelowTheDefaultStartIsMissed() {
        let flutter = page(top: 396, bottom: 1064, in: landscape)
        XCTAssertEqual(missed([flutter], landscape), flutter.frame)
        XCTAssertNil(missed([page(top: 372, bottom: 1064, in: landscape)], landscape), "View の横向き")
        XCTAssertNil(missed([page(top: 312, bottom: 1064, in: landscape)], landscape), "RN の横向き")
        XCTAssertNil(missed([page(top: 396, in: portrait)], portrait), "縦向き")
        XCTAssertNil(missed([page(top: 340, in: portrait)], portrait), "アドレスバーの下のページ")
        XCTAssertNil(missed([flutter], landscape, finger: .up), "始点 896 は中。終点(384)だけ外の払いは送れている")
    }

    /// 先頭と言うページ・申告の無いページを下へ払うと再読み込みになりうる。申告が古いと分かる回は払う
    func testDraggingDownNeedsThePageToSayItCanMove() {
        XCTAssertNil(missed([page(top: 396, bottom: 1064, in: landscape, directions: ["down"])], landscape))
        XCTAssertNil(missed([page(top: 396, bottom: 1064, in: landscape, directions: nil)], landscape))
        XCTAssertNotNil(missed([page(top: 396, bottom: 1064, in: landscape, directions: ["down"])], landscape, stale: true))
    }

    func testOtherAreasAreLeftToTheirOwnRules() {
        let flutter = page(top: 396, bottom: 1064, in: landscape)
        XCTAssertNil(missed([flutter], landscape, step: FlowStep(action: "scrollTo", scrollFrame: FlowLocator(id: "list"))))
        var outer = ElementInfo(ref: 9, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: landscape, depth: 0, scrollable: true)
        outer.declareScroll(["up", "down"])
        XCTAssertNil(missed([outer, flutter], landscape), "ページを包む一覧が動きうる")
    }

    private func firstSwipe(_ step: FlowStep, top: Double) async -> FTSwipePath? {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[page(top: top, bottom: 1064, in: landscape)]])
        driver.screenOverride = landscape
        _ = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(defaultTimeout: 0.3)).execute(step)
        XCTAssertFalse(driver.swipePaths.isEmpty, "払いが出ていない")
        return driver.swipePaths.first ?? nil
    }

    /// 探索と明示の送りの最初の払いから、始点も終点もページの中
    func testTheFirstSwipeStartsInsideThePage() async throws {
        let search = FlowStep(action: "scrollTo", locator: FlowLocator(id: "absent"), direction: "down", maxSwipes: 2, occlusionGuard: false)
        let scroll = FlowStep(action: "scroll", direction: "down", maxSwipes: 1)
        for step in [search, scroll] {
            let moved = await firstSwipe(step, top: 396)
            let path = try XCTUnwrap(moved, "\(step.action ?? "") が既定の払いのまま")
            XCTAssertGreaterThan(path.fromY, 396)
            XCTAssertLessThan(path.toY, 1064)
            let inside = await firstSwipe(step, top: 372)
            XCTAssertNil(inside, "始点がページの中なら既定の払いのまま")
        }
        let ios = StepExecutor(driver: FakeAppDriver(name: "ios", log: CallLog()), isAndroid: false, tunables: RunTunables())
        XCTAssertNil(ios.unframedSwipeStartingInsidePage(step: scroll, intent: .search, in: tree([page(top: 396, bottom: 1064, in: landscape)], landscape)))
    }

    /// 縁から払い直した注記は、始点がページの外だった回に「部品が指を取った」と言わない
    func testTheNoteBlamesAPartOnlyWhenTheSwipeStartedInside() async throws {
        func note(_ elements: [ElementInfo]) async throws -> String? {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements])
            driver.screenOverride = landscape
            driver.onSwipe = { [unowned driver] _ in
                driver.snapshotElements = [elements + [ElementInfo(ref: 50, type: "staticText", identifier: "moved", label: "動いた", value: nil, placeholder: nil,
                                                                   enabled: true, frame: FTRect(x: 100, y: 600, width: 300, height: 60), depth: 2)]]
            }
            let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(defaultTimeout: 0.3))
            var sent = 0, viaXCUITest = false, leftInertia = false, phase = StepExecutor.PhaseAccumulator()
            let moved = try await executor.swipeFromPageEdge(step: FlowStep(action: "scrollTo", direction: "down"), finger: .down, in: tree(elements, landscape),
                                                             sent: &sent, viaXCUITest: &viaXCUITest, leftInertia: &leftInertia, phase: &phase,
                                                             same: { $0.elements.count == $1.elements.count })
            XCTAssertNotNil(moved)
            return executor.pendingScrollFrameNote
        }
        let outer = ElementInfo(ref: 9, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: landscape, depth: 0, scrollable: true)
        let inside = try await note([page(top: 372, bottom: 1064, in: landscape)])
        XCTAssertEqual(inside, WebPageLane.note)
        let redirected = try await note([page(top: 396, bottom: 1064, in: landscape)])
        XCTAssertEqual(redirected, WebPageLane.note, "中へ移した払いが動かなかった")
        let outside = try await note([outer, page(top: 396, bottom: 1064, in: landscape)])
        XCTAssertEqual(outside, WebPageLane.noteStartOutside)
    }
}
