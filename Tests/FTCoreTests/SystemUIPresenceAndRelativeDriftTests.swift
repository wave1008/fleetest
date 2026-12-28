// 「無い」を答えにする手(countIs 0・select)が答える前にシステム UI を1回見ること(`StepExecutor.systemUIMatch`)と、
// 相対セレクタの探索が画面に固定で浮いた物を行の相手にしないこと(`RelativeTargetDrift`)
import XCTest
@testable import FTCore

final class SystemUIPresenceAndRelativeDriftTests: XCTestCase {

    private func el(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, _ x: Double, _ y: Double,
                    _ width: Double, _ height: Double, depth: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: y, width: width, height: height), depth: depth)
    }

    // MARK: - システム UI

    private var appTree: [ElementInfo] { [el(1, "staticText", label: "アプリの見出し", 20, 100, 200, 40)] }
    /// アプリの前に何も無いときの SpringBoard の木
    private var bareSystemUI: [ElementInfo] {
        [el(1, "window", 0, 0, 400, 800, depth: 0), el(2, "scrollView", 0, 0, 400, 800), el(3, "button", label: "9:41", 20, 10, 60, 20)]
    }
    private var alert: [ElementInfo] {
        bareSystemUI + [el(4, "alert", label: "位置情報の使用を許可しますか?", 50, 300, 300, 200, depth: 1),
                        el(5, "button", label: "許可しない", 60, 440, 280, 44, depth: 2)]
    }

    private func run(_ step: FlowStep, app: [ElementInfo]? = nil, systemUI: [ElementInfo]?)
        async -> (outcome: StepOutcome, fallback: FakeAppDriver?, executor: StepExecutor) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [app ?? appTree])
        let fallback = systemUI.map { FakeAppDriver(name: "fallback", log: log, snapshotElements: [$0]) }
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: fallback == nil, tunables: RunTunables())
        return (await executor.execute(step), fallback, executor)
    }

    private func count(_ locator: FlowLocator, _ expected: Int) -> FlowStep {
        FlowStep(assert: "count", locator: locator, timeout: 0, expectedCount: expected)
    }

    func testCountZeroFailsWhileTheSystemAlertHasIt() async {
        let result = await run(count(FlowLocator(label: "許可しない"), 0), systemUI: alert)
        guard case .failed(let message) = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertTrue(message.description.contains("still exists in the system UI"), message.description)
    }

    func testCountZeroPassesAfterOneLookAtTheSystemUI() async {
        let result = await run(count(FlowLocator(label: "許可しない"), 0), systemUI: bareSystemUI)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertEqual(result.fallback?.snapshotCallCount, 1)
    }

    func testCountZeroPassesWithoutASystemUIDriver() async {
        let result = await run(count(FlowLocator(label: "許可しない"), 0), systemUI: nil)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
    }

    /// 1 以上はアプリの木の件数を答える(アラートの分を足さない・見に行かない)
    func testNonZeroCountDoesNotLookAtTheSystemUI() async {
        let result = await run(count(FlowLocator(label: "アプリの見出し"), 1), systemUI: alert)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertEqual(result.fallback?.snapshotCallCount, 0)
    }

    /// 型だけの節は SpringBoard に常に在る部品(空の scrollView・ステータスバーのボタン)に当てない・アラートの中には当てる
    func testTypeOnlyClauseCountsOnlyInsideAnAlert() async {
        for type in ["scrollView", "button"] {
            let bare = await run(count(FlowLocator(type: type), 0), systemUI: bareSystemUI)
            guard case .passed = bare.outcome.status else { return XCTFail("\(type): \(bare.outcome.status)") }
        }
        let wild = await run(count(FlowLocator(label: ":", labelMatch: .contains), 0), systemUI: bareSystemUI)
        guard case .passed = wild.outcome.status else { return XCTFail("\(wild.outcome.status)") }
        let wildInAlert = await run(count(FlowLocator(label: "許可", labelMatch: .contains), 0), systemUI: alert)
        guard case .failed = wildInAlert.outcome.status else { return XCTFail("\(wildInAlert.outcome.status)") }
        let inAlert = await run(count(FlowLocator(type: "button"), 0), systemUI: alert)
        guard case .failed = inAlert.outcome.status else { return XCTFail("\(inAlert.outcome.status)") }
    }

    func testNotExistStillFailsWhileTheSystemAlertHasIt() async {
        let result = await run(FlowStep(assert: "notExists", locator: FlowLocator(label: "許可しない"), timeout: 0), systemUI: alert)
        guard case .failed(let message) = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertTrue(message.description.contains("system UI"), message.description)
    }

    private func select(_ locator: FlowLocator, visibility: Visibility? = nil) -> FlowStep {
        FlowStep(action: "select", locator: locator, timeout: 0, visibility: visibility)
    }

    func testSelectGrabsTheSystemAlertButtonWithoutTouchingIt() async {
        let result = await run(select(FlowLocator(label: "許可しない")), systemUI: alert)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertFalse(result.outcome.selectNotFound)
        XCTAssertEqual(result.executor.resolvedElementThisStep?.label, "許可しない")
        XCTAssertEqual(result.fallback?.snapshotCallCount, 1)
        XCTAssertFalse(result.fallback?.log.entries.contains { $0.contains(".tap") } ?? true)
    }

    func testSelectStaysEmptyWhenNeitherTreeHasIt() async {
        let result = await run(select(FlowLocator(label: "許可しない")), systemUI: bareSystemUI)
        XCTAssertTrue(result.outcome.selectNotFound)
        XCTAssertEqual(result.fallback?.snapshotCallCount, 1)
    }

    /// アプリの木で解けた(部分一致を含む)select は見に行かない
    func testSelectFoundInTheAppDoesNotLookAtTheSystemUI() async {
        let result = await run(select(FlowLocator(label: "見出し", labelMatch: .contains)), systemUI: alert)
        XCTAssertFalse(result.outcome.selectNotFound)
        XCTAssertEqual(result.fallback?.snapshotCallCount, 0)
    }

    func testHiddenSelectDoesNotGrabTheAlert() async {
        let result = await run(select(FlowLocator(label: "許可しない"), visibility: .hidden), systemUI: alert)
        XCTAssertNotEqual(result.executor.resolvedElementThisStep?.label, "許可しない")
    }

    // MARK: - 相対セレクタの浮いた相手

    private func row(_ ref: Int, _ name: String, y: Double) -> ElementInfo { el(ref, "staticText", label: name, 20, y, 200, 40) }
    private var fab: ElementInfo { el(90, "button", id: "fab", label: "相談", 326, 690, 60, 60) }
    private func detail(y: Double) -> ElementInfo { el(80, "button", id: "btn_detail", label: "詳細", 260, y, 60, 40) }
    private let rightOfRow = FlowLocator(label: "宿 B", relative: [FlowRelativeStep(direction: .right)])

    /// 行が画面に入り、右の帯には浮いたボタンだけ → 送ると行の「詳細」が出る
    private var trees: [[ElementInfo]] {
        [[row(1, "宿 A", y: 300), fab],
         [row(1, "宿 A", y: 100), row(2, "宿 B", y: 700), fab],
         [row(2, "宿 B", y: 400), detail(y: 400), fab]]
    }

    private func search(_ step: FlowStep, _ trees: [[ElementInfo]]) async -> (outcome: StepOutcome, driver: FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)
        return (await executor.execute(step), driver)
    }

    private func tapStep() -> FlowStep {
        FlowStep(action: "tap", locator: rightOfRow, direction: "down", maxSwipes: 3, occlusionGuard: false)
    }

    func testTapKeepsScrollingPastTheFloatingButton() async {
        let (outcome, driver) = await search(tapStep(), trees)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.log.entries.filter { $0.contains(".tap(") }, ["primary.tap(ref:80)"], "\(driver.log.entries)")
    }

    func testTapFailsAndNamesTheFloatingButtonWhenNothingElseAppears() async {
        let (outcome, driver) = await search(tapStep(), Array(trees.prefix(2)))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("#fab"), message.description)
        XCTAssertTrue(message.description.contains("in place while the element it is relative to scrolled"), message.description)
        XCTAssertFalse(driver.log.entries.contains { $0.contains(".tap(") }, "\(driver.log.entries)")
    }

    /// `notExist` は木の一致を外さない(外すと、送った先で基準の行が消えて「無い」の緑になる)
    func testNotExistStaysRedOnTheFloatingMatch() async {
        let step = FlowStep(assert: "notExists", locator: rightOfRow, direction: "down", timeout: 0, maxSwipes: 3)
        let (outcome, _) = await search(step, Array(trees.prefix(2)) + [[row(3, "宿 C", y: 400), fab]])
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    private func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements, truncatedCount: 0)
    }

    private func rejects(_ drift: inout RelativeTargetDrift, _ locator: FlowLocator, target: ElementInfo, vertical: Bool = true,
                         previous: [ElementInfo]?, now: [ElementInfo]) -> Bool {
        drift.rejects(step: FlowStep(action: "tap", locator: locator), target: target, usedFallback: nil, vertical: vertical,
                      previous: previous.map(snap), now: snap(now))
    }

    func testDriftIsSaidOnlyWithEvidence() {
        var drift = RelativeTargetDrift()
        XCTAssertFalse(rejects(&drift, rightOfRow, target: fab, previous: nil, now: trees[1]), "最初の読み")
        let bar = [row(2, "宿 B", y: 700), fab]
        XCTAssertFalse(rejects(&drift, rightOfRow, target: fab, previous: bar + [row(1, "宿 A", y: 300)], now: bar + [row(1, "宿 A", y: 100)]),
                       "固定の帯どうし")
        // 1ページぶん送って同じ枠に別の行の同じ名前のボタンが来た
        let button = el(80, "button", label: "詳細", 260, 400, 60, 40)
        XCTAssertFalse(rejects(&drift, rightOfRow, target: button, previous: [row(1, "宿 A", y: 400), button], now: [row(2, "宿 B", y: 400), button]),
                       "ページャ")
        XCTAssertFalse(rejects(&drift, rightOfRow, target: button, previous: [row(1, "宿 A", y: 400), button], now: [row(2, "宿 B", y: 412), button]),
                       "ページャ(説明の行数で名前の高さが違う)")
        // 送りの軸に沿う向き(本文の下の固定のボタン)
        let below = FlowLocator(label: "宿 B", relative: [FlowRelativeStep(direction: .below)])
        XCTAssertFalse(rejects(&drift, below, target: fab, previous: trees[0], now: trees[1]), "軸に沿う向き")
        XCTAssertFalse(rejects(&drift, FlowLocator(id: "fab"), target: fab, previous: trees[0], now: trees[1]), "相対でない")
        XCTAssertNil(drift.floating)
        XCTAssertTrue(rejects(&drift, rightOfRow, target: fab, previous: trees[0], now: trees[1]))
        XCTAssertEqual(drift.floating?.identifier, "fab")
    }

    /// 覚えた相手は端で何も動かなくなっても採らず、中身が動いて基準も動かなければ固定の帯どうしとして採る
    func testKnownFloatingTargetIsReleasedOnlyWhenTheAnchorIsFixedToo() {
        var drift = RelativeTargetDrift()
        XCTAssertTrue(rejects(&drift, rightOfRow, target: fab, previous: trees[0], now: trees[1]))
        XCTAssertTrue(rejects(&drift, rightOfRow, target: fab, previous: trees[1], now: trees[1]), "端で動かない読み")
        XCTAssertFalse(rejects(&drift, rightOfRow, target: detail(y: 400), previous: trees[1], now: trees[2]), "行の相手")
        let moved = [row(1, "宿 A", y: 60), row(2, "宿 B", y: 700), fab]
        XCTAssertFalse(rejects(&drift, rightOfRow, target: fab, previous: trees[1], now: moved), "基準も固定")
        XCTAssertNil(drift.floating)
    }
}
