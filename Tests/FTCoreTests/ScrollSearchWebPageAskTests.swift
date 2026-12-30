// Android のブラウザのページへ、払う前に「まだ動くか」を聞く(`AppDriver.webPageEdge`)。先頭での払いは引っ張って再読み込みになり、
// 申告(scrollActions)はページの中の一覧を含まず、送った後も古いままのことがある

import XCTest
@testable import FTCore

/// 申告は常に「上へは動かせない」。`offset` = 本当の位置(0 が先頭)。聞かれたら `reply`(既定は本当の位置から答える)
private final class AskablePageDriver: AppDriver {
    private(set) var offset: Int
    private(set) var asked = 0, sent = 0, pulledAtTop = 0
    var reply: ((Int) -> WebPageEdgeAnswer?) = { $0 > 0 ? .canMove : .atEdge }
    private let containerType: String
    /// 1回の問い合わせで、動いているページを待つ秒(渡された残りまで)
    var moves = 0.0
    private(set) var budgets: [Double] = []
    /// 1本で送る行数。4(画面の行数)以上なら、払うたびに行の id が全部替わる
    var stride = 1
    init(offset: Int, containerType: String = "webView") { self.offset = offset; self.containerType = containerType }

    func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply? {
        asked += 1
        budgets.append(motionSeconds)
        return finger == .down ? WebPageEdgeReply(answer: reply(offset), motionSeconds: min(moves, motionSeconds)) : nil
    }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { move(direction) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { move(direction) }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws { move(toY < fromY ? .up : .down) }
    private func move(_ direction: FTSwipeDirection) {
        sent += 1
        if direction == .up { offset += stride }
        if direction == .down { if offset == 0 { pulledAtTop += 1 } else { offset = max(0, offset - stride) } }
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: containerType, identifier: "page", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 0, y: 300, width: 1280, height: 2400), depth: 1,
                                    scrollable: true, scrollActions: ["forward", "down"])]
        for row in 0..<4 {
            elements.append(ElementInfo(ref: 10 + row, type: "staticText", identifier: stride > 1 ? "row_\(offset + row)" : nil, label: "品\(offset + row)", value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: 20, y: 400 + Double(row) * 300, width: 300, height: 56), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2800),
                                elements: elements, truncatedCount: 0)
    }
}

final class ScrollSearchWebPageAskTests: XCTestCase {
    private func executor(_ driver: AskablePageDriver, isAndroid: Bool = true) -> StepExecutor {
        StepExecutor(driver: driver, isAndroid: isAndroid, tunables: RunTunables())
    }
    private let toTop = FlowStep(action: "scrollToEdge", direction: "down", maxSwipes: 8)
    private func absent(_ label: String) -> FlowStep {
        FlowStep(assert: "notExists", locator: FlowLocator(label: label), direction: "down", timeout: 0, maxSwipes: 8)
    }
    private func passedNote(_ outcome: StepOutcome) -> String {
        guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); return "" }
        return outcome.driverFallback ?? ""
    }

    /// 申告は端でも、ページが「動く」と答えたら先頭まで送る
    func testScrollToTopGoesOnWhileThePageCanMove() async {
        let driver = AskablePageDriver(offset: 3)
        let note = passedNote(await executor(driver).execute(toTop))
        XCTAssertEqual(driver.offset, 0)
        XCTAssertEqual(driver.pulledAtTop, 0)
        XCTAssertFalse(note.contains("scroll declaration alone"), note)
    }

    /// ページが端と答えたら払わない。申告だけで決めた・申告が古い、の注記も付けない
    func testAPageThatSaysItIsAtTheTopIsNotSwiped() async {
        let driver = AskablePageDriver(offset: 0)
        let executor = executor(driver)
        _ = await executor.execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 2))
        XCTAssertEqual(driver.asked, 0, "明示の送りでは聞かない")
        driver.reply = { _ in .atEdge }
        let note = passedNote(await executor.execute(toTop))
        XCTAssertEqual(driver.sent, 2)
        XCTAssertFalse(note.contains("scroll declaration alone"), note)
        XCTAssertFalse(note.contains("stale report"), note)
    }

    /// 動くのが中央に無い一覧だけ: 端送りは送る。探索は払う根拠にしない(中央を払うとページを引っ張る)
    func testAnAreaOutsideTheCentreIsSentToItsTopButNotSearched() async {
        let sending = AskablePageDriver(offset: 2)
        sending.reply = { $0 > 0 ? .canMoveAside : .atEdge }
        _ = passedNote(await executor(sending).execute(toTop))
        XCTAssertEqual(sending.offset, 0)
        let searching = AskablePageDriver(offset: 0)
        searching.reply = { _ in .canMoveAside }
        _ = await executor(searching).execute(absent("無い"))
        XCTAssertEqual(searching.pulledAtTop, 0)
    }

    /// 動き続けるページで周ごとに待たない: 待てる秒は1ステップの合計。次のステップでは戻る。上向きの探索も同じ
    func testTheWaitForAMovingPageIsSharedByTheWholeStep() async {
        XCTAssertEqual(WebPageLane.motionLimitSeconds, 2)
        let search = FlowStep(action: "scrollTo", locator: FlowLocator(label: "無い"), direction: "down", maxSwipes: 8)
        for step in [toTop, search] {
            let driver = AskablePageDriver(offset: 4)
            driver.moves = 1.5
            let executor = executor(driver)
            _ = await executor.execute(step)
            XCTAssertEqual(Array(driver.budgets.prefix(3)), [2, 0.5, 0], step.action ?? "")
            let before = driver.budgets.count
            _ = await executor.execute(toTop)
            XCTAssertEqual(driver.budgets.dropFirst(before).first, 2)
        }
    }

    /// 答えられない回は申告のまま(注記も従来どおり)
    func testWithoutAnAnswerTheDeclarationIsUsed() async {
        let driver = AskablePageDriver(offset: 3)
        driver.reply = { _ in nil }
        let note = passedNote(await executor(driver).execute(toTop))
        XCTAssertEqual(driver.sent, 0)
        XCTAssertTrue(note.contains("scroll declaration alone"), note)
    }

    func testAnUpwardSearchDoesNotPullAPageThatIsAtItsTop() async {
        for step in [absent("無い"), FlowStep(action: "scrollTo", locator: FlowLocator(label: "無い"), direction: "down", maxSwipes: 8)] {
            let driver = AskablePageDriver(offset: 0)
            let outcome = await executor(driver).execute(step)
            XCTAssertEqual(driver.sent, 0, "\(outcome)")
        }
    }

    /// 途中から上へ探して先頭に着いたら、確かめの払いを足さない(足すと再読み込み)
    func testAnUpwardSearchStopsWhenItReachesTheTop() async {
        let driver = AskablePageDriver(offset: 3)
        _ = await executor(driver).execute(absent("無い"))
        XCTAssertGreaterThanOrEqual(driver.sent, 3)
        XCTAssertEqual(driver.pulledAtTop, 0)
    }

    /// 行を飛び越して、ツールがページの大きさの枠を立てた後も聞き続ける
    func testAskingGoesOnAfterTheSearchSkippedRows() async {
        let driver = AskablePageDriver(offset: 12)
        driver.stride = 4
        _ = await executor(driver).execute(FlowStep(action: "scrollTo", locator: FlowLocator(label: "無い"), direction: "down", maxSwipes: 8))
        XCTAssertGreaterThanOrEqual(driver.sent, 3)
        XCTAssertEqual(driver.pulledAtTop, 0)
        XCTAssertGreaterThan(driver.asked, 3)
    }

    /// ツールが立てた枠がページの中のときだけ、立てる前の探索に戻して聞く
    func testOnlyAFrameInsideThePageIsTakenOff() {
        let page = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 100, width: 100, height: 100), depth: 1)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 100, height: 200), elements: [page], truncatedCount: 0)
        func isFramed(_ rect: FTRect, base: FlowStep?) -> Bool {
            var step = FlowStep(action: "scrollTo")
            step.scrollFrameRect = rect
            return WebPageLane.unframed(step, base: base, in: snapshot).scrollFrameRect != nil
        }
        let base = FlowStep(action: "scrollTo")
        XCTAssertFalse(isFramed(page.frame, base: base))
        XCTAssertFalse(isFramed(FTRect(x: 0, y: 120, width: 100, height: 40), base: base))
        XCTAssertTrue(isFramed(FTRect(x: 0, y: 0, width: 100, height: 80), base: base), "ページの外の一覧")
        XCTAssertTrue(isFramed(page.frame, base: nil), "利用者が指した枠")
    }

    /// 古い「上端」の申告で「上に無い」を緑にしない
    func testAnElementAboveIsFoundWhenThePageCanMove() async {
        let driver = AskablePageDriver(offset: 3)
        guard case .failed = await executor(driver).execute(absent("品0")).status else { return XCTFail("上に在るのに無いと読んだ") }
        XCTAssertEqual(driver.pulledAtTop, 0)
    }

    /// 聞くのは Android の、枠を名指ししない、ページを払う縦の送りだけ
    func testOnlyAnUnframedSwipeOfAnAndroidPageAsks() async {
        let ios = AskablePageDriver(offset: 3)
        _ = await executor(ios, isAndroid: false).execute(toTop)
        XCTAssertEqual(ios.asked, 0)
        let native = AskablePageDriver(offset: 3, containerType: "scrollView")
        _ = await executor(native).execute(toTop)
        XCTAssertEqual(native.asked, 0)
        let framed = AskablePageDriver(offset: 3)
        var step = toTop
        step.scrollFrame = FlowLocator(id: "page")
        _ = await executor(framed).execute(step)
        XCTAssertEqual(framed.asked, 0)
    }

    func testThePageIsAskedOnlyWhenTheSwipeLandsOnIt() {
        func element(_ ref: Int, _ type: String, _ frame: FTRect, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: "e\(ref)", label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth, scrollable: true)
        }
        func asks(_ elements: [ElementInfo], finger: FTSwipeDirection = .down) -> Bool {
            WebPageLane.swipesThePage(step: FlowStep(action: "scroll"), finger: finger,
                                      in: SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 100, height: 200), elements: elements, truncatedCount: 0))
        }
        let page = element(1, "webView", FTRect(x: 0, y: 20, width: 100, height: 180), depth: 1)
        XCTAssertTrue(asks([page]))
        XCTAssertFalse(asks([page], finger: .left))
        XCTAssertTrue(asks([page, element(2, "scrollView", FTRect(x: 0, y: 60, width: 100, height: 100), depth: 2)]), "ページの中の一覧")
        XCTAssertFalse(asks([page, element(2, "scrollView", FTRect(x: 0, y: 60, width: 100, height: 100), depth: 1)]), "ページの前に出た一覧")
        XCTAssertFalse(asks([element(1, "webView", FTRect(x: 0, y: 150, width: 100, height: 50), depth: 1)]), "中心がページの外")
        XCTAssertFalse(asks([page, element(2, "webView", FTRect(x: 0, y: 20, width: 100, height: 180), depth: 1)]), "ページが2つ")
        XCTAssertFalse(asks([]))
    }
}
