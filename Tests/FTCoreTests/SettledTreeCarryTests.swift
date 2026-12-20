// 落ち着き待ちが静止を見た木を、次のステップの解決の1枚に使う(`StepExecutor.settledTreeCarry`)。読み直すと静止を確かめた直後の同じ木を
// もう1回撮るだけ(XCUITest で1回 0.17〜0.5 秒)。破ると: 使い回しが黙って止まる(遅くなるだけ)か、間に時間・別のステップが挟まっても
// 古い木で撃つ(別の位置を押す)
import XCTest
@testable import FTCore

/// 読み取りの回数で画面が決まる。`switchAfter` 回目までは A(ボタンは ref 5)、その後は B(同じボタンが ref 9)
private final class CountingDriver: AppDriver {
    let switchAfter: Int
    /// 1回の読みの所要(静止の間隔の上限を確かめる)
    var readDelay: Duration = .zero
    /// 整定の周期を `SettlePolling.laggingTreeSettlePeriodMs` へ広げる = 窓が数百 ms になり、並列の負荷で窓を越えない
    let treeLagsBehindMotion = true
    private(set) var snapshotCount = 0
    private(set) var tappedRefs: [Int] = []
    init(switchAfter: Int) { self.switchAfter = switchAfter }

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
    func tap(x: Double, y: Double) async throws {}
    func tap(ref: Int) async throws { tappedRefs.append(ref) }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}

    func snapshot() async throws -> SnapshotResponse {
        if readDelay > .zero { try await Task.sleep(for: readDelay) }
        snapshotCount += 1
        let ref = snapshotCount <= switchAfter ? 5 : 9
        let button = ElementInfo(ref: ref, type: "button", identifier: "btn", label: "Go", value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 16, y: 400, width: 200, height: 44), depth: 1)
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: [button], truncatedCount: 0)
    }
}

final class SettledTreeCarryTests: XCTestCase {
    private let swipe = FlowStep(action: "swipe", direction: "up")
    private let tap = FlowStep(action: "tap", locator: FlowLocator(id: "btn"))

    /// スワイプの後の落ち着き待ちが読んだ木の数を測り、その数までを A にする(次の読み取りから B)
    private func readsBySwipe() async throws -> Int {
        let probe = CountingDriver(switchAfter: .max)
        let executor = StepExecutor(driver: probe, isAndroid: false, tunables: RunTunables())
        guard case .passed = await executor.execute(swipe).status else { throw XCTSkip("swipe が通らない") }
        return probe.snapshotCount
    }

    private func carrying(_ driver: AppDriver, enabled: Bool = true) -> StepExecutor {
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        executor.carriesSettledTreeBetweenSteps = enabled
        return executor
    }

    func testTheNextStepResolvesOnTheTreeTheSettleSawStill() async throws {
        let reads = try await readsBySwipe()
        let driver = CountingDriver(switchAfter: reads)
        let executor = carrying(driver)
        guard case .passed = await executor.execute(swipe).status else { return XCTFail("swipe") }
        guard case .passed = await executor.execute(tap).status else { return XCTFail("tap") }
        XCTAssertEqual(driver.tappedRefs.first, 5, "静止を見た木(A)で解決する = 読み直さない")
    }

    /// 静止を見た2枚の間隔より長く間が空いたら読み直す(シナリオのコードが寝た・待った)
    func testALongerGapThanTheStillnessSeenReadsAgain() async throws {
        let reads = try await readsBySwipe()
        let driver = CountingDriver(switchAfter: reads)
        let executor = carrying(driver)
        guard case .passed = await executor.execute(swipe).status else { return XCTFail("swipe") }
        try await Task.sleep(for: .seconds(1))
        guard case .passed = await executor.execute(tap).status else { return XCTFail("tap") }
        XCTAssertEqual(driver.tappedRefs.first, 9, "間が空いたので読み直した木(B)で解決する")
    }

    /// 控えを受け取れるのは直後のステップだけ(間のステップが入口で外す)
    func testOnlyTheImmediatelyNextStepGetsTheTree() async throws {
        let reads = try await readsBySwipe()
        let driver = CountingDriver(switchAfter: reads)
        let executor = carrying(driver)
        guard case .passed = await executor.execute(swipe).status else { return XCTFail("swipe") }
        _ = await executor.execute(FlowStep(action: "pressEnter"))
        guard case .passed = await executor.execute(tap).status else { return XCTFail("tap") }
        XCTAssertEqual(driver.tappedRefs.first, 9, "間に別のステップが挟まったので読み直す")
    }

    /// 検証のステップ(executeAction を通らない)も入口で受け取る = 後のステップへ渡らない
    func testAnAssertionInBetweenAlsoTakesTheTree() async throws {
        let reads = try await readsBySwipe()
        let driver = CountingDriver(switchAfter: reads)
        let executor = carrying(driver)
        guard case .passed = await executor.execute(swipe).status else { return XCTFail("swipe") }
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn")))
        guard case .passed = await executor.execute(tap).status else { return XCTFail("tap") }
        XCTAssertEqual(driver.tappedRefs.first, 9, "間に検証が挟まったので読み直す")
    }

    /// 既定(DSL)は持ち越さない = ステップの外でドライバを直接呼ぶ呼び手の間で古い ref を使わない
    func testTheDefaultExecutorDoesNotCarry() async throws {
        let reads = try await readsBySwipe()
        let driver = CountingDriver(switchAfter: reads)
        let executor = carrying(driver, enabled: false)
        guard case .passed = await executor.execute(swipe).status else { return XCTFail("swipe") }
        guard case .passed = await executor.execute(tap).status else { return XCTFail("tap") }
        XCTAssertEqual(driver.tappedRefs.first, 9, "持ち越さないので読み直した木(B)で解決する")
    }

    /// 2枚目の読みの所要は眠った時間ぶんまでしか窓に数えない: 読みが遅い(600ms)と、上限なしの窓は 眠り + 600ms だが、
    /// 上限ありは 眠り × 2(眠りは周期 350ms − 読みの所要 = 下限 100ms)= 200ms。その間(400ms)を空けたら読み直す
    func testASlowSecondReadDoesNotWidenTheWindow() async throws {
        let reads = try await readsBySwipe()
        let driver = CountingDriver(switchAfter: reads)
        driver.readDelay = .milliseconds(600)
        let executor = carrying(driver)
        guard case .passed = await executor.execute(swipe).status else { return XCTFail("swipe") }
        try await Task.sleep(for: .milliseconds(400))
        guard case .passed = await executor.execute(tap).status else { return XCTFail("tap") }
        XCTAssertEqual(driver.tappedRefs.first, 9, "読みが遅かった分で窓を伸ばさない = 読み直した木(B)で解決する")
    }

    /// 持ち越しを使うのは ft_batch の実行器だけ(既定は false)。この1行が消えても遅くなるだけで緑のまま通るので、行で固定する
    func testTheBatchExecutorTurnsTheCarryOn() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/fleetest-mcp/MCPServer+Batch.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("executor.carriesSettledTreeBetweenSteps = true"))
    }
}
