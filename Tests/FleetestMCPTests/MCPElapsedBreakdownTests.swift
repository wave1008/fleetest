// 時間のかかった呼び出しは ⏱ に段階ごとの内訳を添える(実測: 25.2 秒の ft_tap の理由が応答から読めなかった)。
// 下限は `MCPServer.elapsedBreakdownSeconds`、段階の積算は `SlowCallWatchdog`

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPElapsedBreakdownTests: XCTestCase {

    private let phases: [(phase: String, seconds: Double)] = [("running ft_tap", 1.2),
                                                              ("reading the screen after the action", 19.0)]

    func testTheBreakdownIsAddedOnlyToSlowCalls() {
        let clock = ContinuousClock()
        let slow = MCPServer.withElapsed([], since: clock.now - .seconds(20), clock: clock, breakdown: phases)
        let slowText = slow.last?["text"] as? String ?? ""
        XCTAssertTrue(slowText.contains("(running ft_tap 1.2s · reading the screen after the action 19.0s)"), slowText)
        let fast = MCPServer.withElapsed([], since: clock.now - .seconds(3), clock: clock, breakdown: phases)
        XCTAssertFalse((fast.last?["text"] as? String ?? "").contains("("))
    }

    /// 内訳を添える下限の既定(リテラルで固定)
    func testTheBreakdownThreshold() { XCTAssertEqual(MCPServer.elapsedBreakdownSeconds, 5) }

    /// 段の所要を中身へ分けても合計は変わらず、段の所要より多くは移さない
    func testSplittingAPhaseKeepsTheTotal() async throws {
        let watchdog = SlowCallWatchdog.start(callID: 990_002, tool: "ft_swipe")
        defer { watchdog.finish() }
        let start = Date()
        let spent = try await MCPServer.$currentCallID.withValue(990_002) { () async throws -> [(phase: String, seconds: Double)] in
            SlowCallWatchdog.mark("swiping")
            try await Task.sleep(nanoseconds: 300_000_000)
            SlowCallWatchdog.splitCurrentPhase([("sending", 0.1), ("reading", 60)])
            return SlowCallWatchdog.breakdown(minimumSeconds: 0)
        }
        XCTAssertEqual(try XCTUnwrap(spent.first { $0.phase == "sending" }).seconds, 0.1, accuracy: 0.001)
        XCTAssertLessThanOrEqual(spent.reduce(0) { $0 + $1.seconds }, Date().timeIntervalSince(start) + 0.05, "分けた段が二重に数えられている")
        XCTAssertGreaterThanOrEqual(spent.reduce(0) { $0 + $1.seconds }, 0.29)
    }

    /// 容器つきの ft_swipe は、整定が見届けた木を返す木に使う(同じ画面をもう一度読まない)
    func testASwipeReusesTheSettledTree() async throws {
        func reads(snapshotAfter: Bool) async throws -> Int {
            let driver = FakeDriver()
            let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            var count = 0
            // 送りの前後で木を変える(同じだと「変わっていない」の読み直しが入る)
            driver.onSnapshot = { [weak driver] in
                count += 1
                if count == 4, let driver {
                    driver.snapshotResponse.elements.append(ElementInfo(ref: 98, type: "staticText", identifier: nil, label: "next", value: nil,
                                                                        placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 600, width: 90, height: 20), depth: 1))
                }
            }
            _ = try await server.call(tool: "ft_swipe", args: ["finger": "up", "scrollFrame": 1, "snapshotAfter": snapshotAfter])
            return count
        }
        let without = try await reads(snapshotAfter: false), with = try await reads(snapshotAfter: true)
        XCTAssertEqual(with, without)
    }

    /// 段階の積算: 入れ子を抜けても外側の段階へ足し戻す(`phaseSince` は外側の開始へ戻るので積算には使えない)
    func testPhasesAreAccumulatedAcrossNestedMarks() async throws {
        let watchdog = SlowCallWatchdog.start(callID: 990_001, tool: "ft_tap")
        defer { watchdog.finish() }
        let spent = try await MCPServer.$currentCallID.withValue(990_001) { () async throws -> [(phase: String, seconds: Double)] in
            SlowCallWatchdog.mark("outer")
            try await Task.sleep(nanoseconds: 150_000_000)
            try await SlowCallWatchdog.marking("inner") { try await Task.sleep(nanoseconds: 150_000_000) }
            try await Task.sleep(nanoseconds: 150_000_000)
            return SlowCallWatchdog.breakdown()
        }
        XCTAssertEqual(spent.map(\.phase), ["outer", "inner"])
        let outer = try XCTUnwrap(spent.first?.seconds)
        XCTAssertGreaterThanOrEqual(outer, 0.29, "入れ子の後の外側の時間が足し戻されていない: \(spent)")
    }

    /// **操作の時間を直前の「確認」の段に積まない**(計測: Android にも「probing for a system alert 9.2s」と出ていた)
    func testTheActionItselfHasItsOwnPhase() async throws {
        let driver = FakeDriver()
        var phaseAtTap: String?
        driver.onTap = {
            // mark は直前の段を返す = 撃った瞬間の段。読んだらすぐ戻す
            let previous = SlowCallWatchdog.mark("probe")
            SlowCallWatchdog.restore(previous)
            phaseAtTap = previous?.phase
        }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        // ft_tap は押す前の確かめ・押す点の選択と分けた送信の段(`sendingTapPhase`)で撃つ
        XCTAssertEqual(phaseAtTap, "sending the tap to the bridge")
    }

    /// **起動・データ消去は自分の段に積む**(実測: SpringBoard の確認 0.17s が、後ろの起動まで積まれて 4.7s と出た)
    func testLaunchAndClearAppDataHaveTheirOwnPhase() async throws {
        let driver = FakeDriver()
        var phases: [String] = []
        driver.onLifecycle = {
            let previous = SlowCallWatchdog.mark("probe")
            SlowCallWatchdog.restore(previous)
            if let phase = previous?.phase { phases.append(phase) }
        }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "resume": true])
        _ = try await server.call(tool: "ft_clear_app_data", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(phases, ["launching the app", "activating the app", "clearing the app's data"])
    }

    /// **ft_batch の launch: の後の手順を起動の段に積まない**(実機 SE3: 起動 3.2 秒・手順 28 秒の batch が
    /// 「launching the app 31.2s」と出た。ftLaunch が立てた段が戻されないまま手順が走っていた)
    func testBatchStepsAfterLaunchAreNotChargedToTheLaunch() async throws {
        let driver = FakeDriver()
        var phaseAtTap: String?
        driver.onTap = {
            let previous = SlowCallWatchdog.mark("probe")
            SlowCallWatchdog.restore(previous)
            phaseAtTap = previous?.phase
        }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_batch", args: ["steps": "tap '#login_btn'", "launch": "com.example.app"])
        XCTAssertNotNil(phaseAtTap, "手順のタップが撃たれていない")
        XCTAssertNotEqual(phaseAtTap, "launching the app")
    }

    /// **操作の後の撮り直しは自分の段に積む**(「操作の後の読み」の中で、待ちと読みのどちらに時間を使ったか分からなかった)
    func testTheSettleReReadHasItsOwnPhase() async throws {
        let driver = FakeDriver()
        var phases: [String] = []
        driver.onSnapshot = {
            let previous = SlowCallWatchdog.mark("probe")
            SlowCallWatchdog.restore(previous)
            if let phase = previous?.phase { phases.append(phase) }
        }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        // 操作の前後で木が同じ = 木が変わって見えない → 短い待ちの後に1回撮り直す
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1, "snapshotAfter": true])
        XCTAssertTrue(phases.contains("re-reading: the tree looked unchanged"), "\(phases)")
    }

    /// **waitForChange の安定確認は自分の段に積む**(変化を待った時間と分ける)
    func testTheChangeSettleConfirmationHasItsOwnPhase() async throws {
        let driver = FakeDriver()
        var phases: [String] = []
        driver.onSnapshot = {
            let previous = SlowCallWatchdog.mark("probe")
            SlowCallWatchdog.restore(previous)
            if let phase = previous?.phase { phases.append(phase) }
        }
        let a = driver.snapshotResponse
        var b = a
        b.elements.append(ElementInfo(ref: 99, type: "staticText", identifier: nil, label: "next", value: nil,
                                      placeholder: nil, enabled: true,
                                      frame: FTRect(x: 0, y: 700, width: 100, height: 20), depth: 1))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.scriptedSnapshots = [a, b, b]   // ref の確かめ → 操作の後(変わった)→ 安定確認(同じ)
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1, "snapshotAfter": true, "waitForChange": true])
        XCTAssertTrue(phases.contains("confirming the change has settled"), "\(phases)")
    }

    /// **応答では ft_batch の手ごとの段を番号を外して合算する**(mcp-rpc.log は手ごとのまま)。畳まないと 20 手の batch で
    /// 段が手の数だけ ⏱ 行に並ぶ。手の番号の無い段は触らない
    func testBatchStepPhasesAreFoldedByKindInTheReply() {
        let folded = MCPServer.foldedBatchStepPhases([
            ("resolving the device's bridge", 0.2), ("step 1 tap", 2.0), ("step 1 checking the app process", 1.0),
            ("step 2 type", 3.0), ("step 2 checking the app process", 0.9), ("step 3 tap", 4.0),
            ("step 4", 0.5), ("reading the screen after the last step", 1.5),
        ])
        XCTAssertEqual(folded.map(\.phase), ["resolving the device's bridge", "tap", "checking the app process", "type",
                                              "steps", "reading the screen after the last step"])
        XCTAssertEqual(folded.map(\.seconds), [0.2, 6.0, 1.9, 3.0, 0.5, 1.5])
    }

    /// **応答の ⏱ 行は畳んでから足切りする**(手ごとに 0.1 秒未満の段も合算してから数える)。畳む関数を直に呼ぶテストだけだと、
    /// withElapsed へつないだ1行を消しても緑のまま
    func testTheReplyFoldsStepPhasesBeforeDroppingShortOnes() {
        let clock = ContinuousClock()
        let reply = MCPServer.withElapsed([], since: clock.now - .seconds(20), clock: clock, breakdown: [
            ("step 1 tap", 9.0), ("step 1 checking the app process", 0.06), ("step 2 tap", 9.0),
            ("step 2 checking the app process", 0.06), ("reading the screen after the last step", 1.5),
        ])
        let text = reply.last?["text"] as? String ?? ""
        XCTAssertTrue(text.contains("(tap 18.0s · checking the app process 120ms · reading the screen after the last step 1.5s)"), text)
    }
}
