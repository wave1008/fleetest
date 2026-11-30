// inapp-boost で明示 scrollFrame が in-app の木で解けないとき、払わずに赤にする前にアプリの XCUITest の木を1回照会し、
// 解けて XCUITest が押せると答えた容器の枠で払う(DR-241)。実測の形: `TabView(.page)` は XCUITest で `collectionView`・
// in-app で `other` なので、MCP の木で書いた `.collectionView#pager_main` が本番だけ「matched nothing」になった
import XCTest
@testable import FTCore

final class ScrollFrameXCUITestTreeConsultTests: XCTestCase {

    private static let pagerFrame = FTRect(x: 0, y: 200, width: 390, height: 300)
    private static let inAppPager = ElementInfo(ref: 1, type: "other", identifier: "pager_main", label: nil, value: nil,
                                                placeholder: nil, enabled: true, frame: pagerFrame, depth: 1)
    private static let xcuitestPager = ElementInfo(ref: 7, type: "collectionView", identifier: "pager_main", label: nil, value: nil,
                                                   placeholder: nil, enabled: true, frame: pagerFrame, depth: 1)

    private func flick(hittable: HitTestAnswer = .hittable(true), xcuitestTree: [ElementInfo] = [xcuitestPager],
                       withTypeDriver: Bool = true) async -> (StepOutcome, FakeAppDriver, CallLog) {
        let log = CallLog()
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [[Self.inAppPager]])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [xcuitestTree])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = hittable
        let executor = StepExecutor(driver: inApp, typeDriver: withTypeDriver ? xcuitest : nil, isAndroid: false,
                                    tunables: RunTunables())
        executor.launchedBundleID = "com.example.pager"
        var step = FlowStep(action: "flick", direction: "rightToLeft", maxSwipes: 1)
        step.scrollFrame = FlowLocator(id: "pager_main", type: "collectionView")
        return (await executor.execute(step), inApp, log)
    }

    func testFlickUsesTheFrameFromTheXCUITestTree() async {
        let (outcome, inApp, log) = await flick()
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) / \(log.entries)") }
        XCTAssertTrue(outcome.notes.contains(.scrollFrameResolvedViaXCUITestTree), "\(outcome.notes)")
        let moves = inApp.dragCalls
        XCTAssertFalse(moves.isEmpty && !log.entries.contains { $0.contains(".swipe") }, "払っていない: \(log.entries)")
        if let first = moves.first {
            XCTAssertTrue(Self.pagerFrame.contains(FTRect(x: first.0, y: first.1, width: 0, height: 0)),
                          "XCUITest の木の枠の中から払っていない: \(first)")
        }
    }

    /// XCUITest が押せないと答えた容器(モーダルの裏)は採らない = 今までどおり払わずに赤
    func testNotHittableContainerStaysRed() async {
        let (outcome, inApp, log) = await flick(hittable: .hittable(false))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the flick was not sent"), message)
        XCTAssertTrue(inApp.dragCalls.isEmpty && !log.entries.contains { $0.contains(".swipe") }, "\(log.entries)")
        XCTAssertFalse(outcome.notes.contains(.scrollFrameResolvedViaXCUITestTree))
        XCTAssertFalse(outcome.notes.contains(.xcuitestTreeNoMatch), "一致はしている(押せないだけ)= no-match と記録しない: \(outcome.notes)")
    }

    func testAbsentFromBothTreesStaysRed() async {
        let (outcome, _, _) = await flick(xcuitestTree: [])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the flick was not sent"), message)
        XCTAssertTrue(outcome.notes.contains(.xcuitestTreeNoMatch), "\(outcome.notes)")
    }

    /// scroll・scrollToEdge・scrollTo の探索も同じ照会を通す(払う前の1回)。払えたら「matched nothing」で止まらない
    private func run(_ step: FlowStep, xcuitestTrees: [[ElementInfo]] = [[xcuitestPager]],
                     inAppTree: [ElementInfo] = [inAppPager]) async -> (StepOutcome, FakeAppDriver, CallLog) {
        let log = CallLog()
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [inAppTree])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: xcuitestTrees)
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = .hittable(true)
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.pager"
        var step = step
        step.scrollFrame = FlowLocator(id: "pager_main", type: "collectionView")
        return (await executor.execute(step), inApp, log)
    }

    func testScrollScrollToEdgeAndSearchAlsoConsult() async {
        let steps = [FlowStep(action: "scroll", direction: "up", maxSwipes: 1),
                     FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 1),
                     FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), maxSwipes: 1)]
        for step in steps {
            let (outcome, inApp, log) = await run(step)
            let action = step.action ?? "?"
            XCTAssertTrue(outcome.notes.contains(.scrollFrameResolvedViaXCUITestTree), "\(action): \(outcome.notes)")
            XCTAssertFalse(outcome.notes.contains(.scrollFrameMissing), "\(action): \(outcome.notes)")
            XCTAssertTrue(!inApp.dragCalls.isEmpty || log.entries.contains { $0.contains(".swipe") }, "\(action) が払っていない: \(log.entries)")
        }
    }

    /// 払った後に XCUITest の木からも容器が消えた(シート・モーダルが置き換えた)なら、古い枠を払い続けずに止める。
    /// 失敗文は元のセレクタを名指す
    func testContainerGoneAfterASwipeStopsTheSwipes() async {
        let steps = [FlowStep(action: "scroll", direction: "up", maxSwipes: 3),
                     FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 3),
                     FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), maxSwipes: 3)]
        for step in steps {
            let (outcome, inApp, log) = await run(step, xcuitestTrees: [[Self.xcuitestPager], []])
            let action = step.action ?? "?"
            guard case .failed(let message) = outcome.status else { XCTFail("\(action) が止まらなかった: \(outcome.status)"); continue }
            XCTAssertTrue(message.contains("pager_main"), "\(action): \(message)")
            XCTAssertTrue(outcome.notes.contains(.scrollFrameMissing), "\(action): \(outcome.notes)")
            let sent = inApp.dragCalls.count + log.entries.filter { $0.contains(".swipe") }.count
            XCTAssertEqual(sent, 1, "\(action): 消えた後も払った: \(log.entries)")
        }
    }

    /// scrollToEdge は比べる範囲を作る前に解く = 動かない画面で「動かなかった」と言える(1周目だけ別の範囲で比べると「動いた」に数える)
    func testScrollToEdgeOnAStillScreenSaysNothingMoved() async {
        // ページャの外の見出し = 画面全体で比べた回と枠の中で比べた回で署名が変わる(範囲が割れると「動いた」に化ける)
        let title = ElementInfo(ref: 2, type: "staticText", identifier: "txt_title", label: "見出し", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 16, y: 80, width: 200, height: 30), depth: 1)
        let (outcome, _, _) = await run(FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 5),
                                        inAppTree: [title, Self.inAppPager])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(outcome.driverFallback?.contains("the visible content did not move") == true, outcome.driverFallback ?? "nil")
    }

    /// xcuitest モード(XCUITest の補助ドライバが無い)は照会しない
    func testNoConsultWithoutTheXCUITestDriver() async {
        let (outcome, _, log) = await flick(withTypeDriver: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(log.entries.contains("xcuitest.snapshot"), "\(log.entries)")
    }

    /// in-app の木が scrollable を申告していて、XCUITest の木で解いた枠と同じ枠の scrollable が無ければ払わない(OI-448 の CMP:
    /// XCUITest の scrollView は全画面の1つだけで、その中央の別の棚を払った)
    func testFrameThatIsNotAnAppScrollerIsNotSwiped() async {
        let log = CallLog()
        let shelf = ElementInfo(ref: 2, type: "other", identifier: "shelf_0", label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 0, y: 202, width: 402, height: 120), depth: 1, scrollable: true)
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [[shelf]])
        let fullScreen = ElementInfo(ref: 1, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                     frame: FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true)
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [[fullScreen]])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = .hittable(true)
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.nested"
        var step = FlowStep(action: "flick", direction: "rightToLeft", maxSwipes: 1)
        var frame = FlowLocator(); frame.type = "scrollView"
        step.scrollFrame = frame
        let outcome = await executor.execute(step)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(inApp.dragCalls.isEmpty && !log.entries.contains { $0.contains(".swipe") }, "\(log.entries)")
    }
}

extension ScrollFrameXCUITestTreeConsultTests {
    /// XCUITest の木で解いた枠が縦にしか送れない容器なら、横の flick に軸の注記を付ける(in-app の木の同じ枠の容器の広さで見る)。
    /// 破ると: E2EX-iOS のページャへ型だけの `.scrollView` で横に flick すると、全画面の縦の容器に当たって動かないのに注記なしの ✅(xcuitest モードは注記が出る)
    func testXCUITestResolvedFrameThatScrollsTheOtherWayIsNoted() async {
        let log = CallLog()
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        var column = ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                 frame: screen, depth: 1, scrollable: true)
        column.scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: 400, contentHeight: 2400,
                                           visibleWidth: 400, visibleHeight: 800)
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [[column]])
        let xcuitestColumn = ElementInfo(ref: 3, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil,
                                         enabled: true, frame: screen, depth: 1, scrollable: true)
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [[xcuitestColumn]])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = .hittable(true)
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.pager"
        var step = FlowStep(action: "flick", direction: "rightToLeft", maxSwipes: 1)
        var frame = FlowLocator(); frame.type = "scrollView"
        step.scrollFrame = frame
        let outcome = await executor.execute(step)
        XCTAssertTrue(outcome.notes.contains(.scrollFrameResolvedViaXCUITestTree), "\(outcome.notes) / \(outcome.status)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("scrolls vertically only"), "\(outcome.driverFallback ?? "nil")")
    }
}
