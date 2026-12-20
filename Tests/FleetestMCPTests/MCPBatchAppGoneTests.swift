// ft_batch: 途中の手の後にアプリのプロセスが消えたと確定したときだけ、続く手を撃たない。
// 前面の変化・判定不能(nil)では止めない。プロセスは次の手がセレクタを持たないときだけ聞く(包みは iOS の XCUITest だけで
// 前面のアプリ名を答えない。セレクタの手はランナーの門 `requireLiveApp` が読みか操作を 503 で止める = 別の物に当たらない。
// 落ちた直後の読みは 200 で通ることがあり、止めるのは続く要求。根拠は `MCPServer.batchStepNeedsProcessCheck` の doc)。
// 偽ドライバは既定の iOS の答え方(前面のアプリ名は `.notAnswerable`)で組む = 本番で判定まで届くかをここで見る。

import XCTest
import FTBridgeClient
import FTCore
@testable import fleetest_mcp

final class MCPBatchAppGoneTests: XCTestCase {

    private func make(running: Bool?, front: String? = "com.example.app",
                      probes: LockedValue<Int> = LockedValue(0)) -> (MCPServer, FakeDriver) {
        let fake = FakeDriver()
        fake.foregroundBundleID = front
        XCTAssertEqual(fake.answers, .iosXCUITest, "SessionRecoveryDriver が包むのは iOS の XCUITest だけ")
        let wrapped = SessionRecoveryDriver(base: fake, appIsRunning: { _ in
            probes.withLock { $0 += 1 }
            return running
        }, openURLAttachWaitSeconds: nil)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in wrapped }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.example.app"
        return (server, fake)
    }

    private func run(_ server: MCPServer, _ steps: String) async -> String {
        do {
            return try await server.call(tool: "ft_batch", args: ["steps": steps])
                .compactMap { $0["text"] as? String }.joined(separator: "\n")
        } catch {
            return error.localizedDescription
        }
    }

    func testStopsWhenTheProcessIsGone() async {
        let (server, fake) = make(running: false)
        let text = await run(server, "tap '#login_btn'; tap x: 10 y: 10; tap '#login_btn'")
        XCTAssertTrue(text.contains("Stopped after step 1 of 3"), text)
        XCTAssertTrue(text.contains("the remaining 2 step(s) were NOT sent"), text)
        XCTAssertEqual(fake.calls.filter { $0.hasPrefix("tap") }.count, 1, "\(fake.calls)")
    }

    func testRunningProcessContinues() async {
        let (server, fake) = make(running: true)
        let text = await run(server, "tap '#login_btn'; tap x: 10 y: 10")
        XCTAssertFalse(text.contains("NOT sent"), text)
        XCTAssertEqual(fake.calls.filter { $0.hasPrefix("tap") }.count, 2, "\(fake.calls)")
    }

    func testUnknownProcessStateContinues() async {
        let (server, fake) = make(running: nil)
        let text = await run(server, "tap '#login_btn'; tap x: 10 y: 10")
        XCTAssertFalse(text.contains("NOT sent"), text)
        XCTAssertEqual(fake.calls.filter { $0.hasPrefix("tap") }.count, 2, "\(fake.calls)")
    }

    /// 画面の真実が対象アプリでも、iOS は前面のアプリ名を答えないので毎手聞く(聞かないとアプリ落ちを見逃す)
    func testProcessIsAskedEvenWhenTheAppIsInFrontOnScreen() async {
        let probes = LockedValue(0)
        let (server, fake) = make(running: false, probes: probes)
        let text = await run(server, "tap '#login_btn'; pressEnter; tap '#login_btn'")
        XCTAssertTrue(text.contains("Stopped after step 1 of 3"), text)
        XCTAssertEqual(fake.calls.filter { $0.hasPrefix("tap") }.count, 1, "\(fake.calls)")
        XCTAssertEqual(probes.withLock { $0 }, 1)
    }

    /// 次の手がセレクタを持つなら聞かない(1回約 0.45 秒の節約)。落ちていればその手がブリッジの 500 で失敗する
    func testProcessIsNotAskedBeforeASelectorStep() async {
        let probes = LockedValue(0)
        let (server, fake) = make(running: false, probes: probes)
        let text = await run(server, "tap '#login_btn'; tap '#login_btn'; tap x: 10 y: 10")
        XCTAssertTrue(text.contains("Stopped after step 2 of 3"), text)
        XCTAssertEqual(fake.calls.filter { $0.hasPrefix("tap") }.count, 2, "\(fake.calls)")
        XCTAssertEqual(probes.withLock { $0 }, 1, "聞いたのは座標の手の前の1回だけ")
    }

    /// 宣言(irregularHandler)は確認まで届かないので、その先の座標の手を相手に聞く
    func testDeclarationBeforeACoordinateStepDoesNotSkipTheCheck() async {
        let probes = LockedValue(0)
        let (server, fake) = make(running: false, probes: probes)
        let text = await run(server, "tap '#login_btn'; irregularHandler detect: 'OK'; tap x: 10 y: 10")
        XCTAssertTrue(text.contains("Stopped after step 1 of 3"), text)
        XCTAssertEqual(fake.calls.filter { $0.hasPrefix("tap") }.count, 1, "\(fake.calls)")
        XCTAssertEqual(probes.withLock { $0 }, 1)
    }

    func testCheckLooksPastDeclarationsAndSkipsWhenNothingFiresAfter() {
        let declaration = FlowStep(action: "irregularHandler", locator: FlowLocator(label: "OK"))
        XCTAssertTrue(MCPServer.batchProcessCheckNeeded(beforeRemaining: [declaration, FlowStep(action: "pressEnter")]))
        XCTAssertFalse(MCPServer.batchProcessCheckNeeded(
            beforeRemaining: [declaration, FlowStep(action: "tap", locator: FlowLocator(id: "a"))]))
        XCTAssertFalse(MCPServer.batchProcessCheckNeeded(beforeRemaining: [declaration]))
        XCTAssertFalse(MCPServer.batchProcessCheckNeeded(beforeRemaining: []))
    }

    func testOnlyStepsWithoutASelectorNeedTheCheck() {
        XCTAssertFalse(MCPServer.batchStepNeedsProcessCheck(FlowStep(action: "tap", locator: FlowLocator(id: "login_btn"))))
        XCTAssertFalse(MCPServer.batchStepNeedsProcessCheck(FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "a")))
        XCTAssertTrue(MCPServer.batchStepNeedsProcessCheck(FlowStep(action: "tap", x: 10, y: 10)))
        XCTAssertTrue(MCPServer.batchStepNeedsProcessCheck(FlowStep(action: "type", text: "a")))
        XCTAssertTrue(MCPServer.batchStepNeedsProcessCheck(FlowStep(action: "pressEnter")))
    }
}
