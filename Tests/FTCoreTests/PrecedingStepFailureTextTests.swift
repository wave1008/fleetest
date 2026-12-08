import XCTest
@testable import FTCore

/// 前の tap を「画面を全く変えなかった」と帰属するのは、撃った後に別の木を観測していないときだけ。
/// 前のステップが容器を送って対象を窓へ入れたなら、次の「見つからない」にそれを対処の行で添える
final class PrecedingStepFailureTextTests: XCTestCase {

    /// 木を `current` で差し替えられる最小ドライバ(呼び出し回数に依らない)
    private final class SwitchableDriver: AppDriver {
        var current: [ElementInfo]
        init(_ current: [ElementInfo]) { self.current = current }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: current, truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func el(_ id: String, ref: Int, y: Double = 100, label: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: label ?? id, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 10, y: y, width: 100, height: 40), depth: 0)
    }

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: elements, truncatedCount: 0)
    }

    private func failureText(_ outcome: StepOutcome) -> String {
        guard case .failed(let message) = outcome.status else { XCTFail("失敗するはず: \(outcome.status)"); return "" }
        return message
    }

    private func missing(_ id: String) -> FlowStep {
        FlowStep(assert: "exists", locator: FlowLocator(id: id), timeout: 0, occlusionGuard: false)
    }

    // MARK: 撃った後の観測

    func testHintIsDroppedWhenALaterReadAfterTheTapSawAnotherTree() async {
        let a = [el("btn", ref: 1)]
        let b = a + [el("dialog", ref: 2, y: 300)]
        let executor = StepExecutor(driver: SwitchableDriver(a), isAndroid: false, tunables: RunTunables())
        await executor.recordInteraction(step: FlowStep(action: "tap", locator: FlowLocator(id: "btn")), element: a[0], in: snapshot(a))
        executor.lastInteraction?.fired = true
        executor.observeTreeAfterLastInteraction(b)   // 通った検証・探索の払いが見た木
        let hint = executor.tapDiagnosisHint(a)       // 失敗時の木は tap の前と同じ(元へ戻った)
        XCTAssertFalse(hint.contains("did not change the screen at all"), hint)
        XCTAssertFalse(executor.noteCodesThisStep.contains(.unchangedTapBeforeFailure))
    }

    func testHintStaysWhenEveryReadAfterTheTapWasTheSame() async {
        let a = [el("btn", ref: 1)]
        let executor = StepExecutor(driver: SwitchableDriver(a), isAndroid: false, tunables: RunTunables())
        await executor.recordInteraction(step: FlowStep(action: "tap", locator: FlowLocator(id: "btn")), element: a[0], in: snapshot(a))
        executor.lastInteraction?.fired = true
        executor.observeTreeAfterLastInteraction(a)
        XCTAssertTrue(executor.tapDiagnosisHint(a).contains("did not change the screen at all"))
        XCTAssertTrue(executor.noteCodesThisStep.contains(.unchangedTapBeforeFailure))
    }

    /// 撃つ前の読み(寄せ・待ちの読み直し)で違う木が見えても、撃った後でなければ空振りを隠さない
    func testReadBeforeFiringDoesNotCount() async {
        let a = [el("btn", ref: 1)]
        let executor = StepExecutor(driver: SwitchableDriver(a), isAndroid: false, tunables: RunTunables())
        await executor.recordInteraction(step: FlowStep(action: "tap", locator: FlowLocator(id: "btn")), element: a[0], in: snapshot(a))
        executor.observeTreeAfterLastInteraction(a + [el("x", ref: 2, y: 300)])
        XCTAssertTrue(executor.tapDiagnosisHint(a).contains("did not change the screen at all"))
    }

    /// 経路の通し: tap → 効果を見た検証(✅)→ 元へ戻って別の検証が赤。間に木を見ていなければ従来どおり言う
    func testEndToEndAssertionThatSawTheEffectSuppressesTheHint() async {
        let a = [el("btn", ref: 1)]
        let b = a + [el("state_waiting", ref: 2, y: 300)]
        let driver = SwitchableDriver(a)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn")))
        driver.current = b
        let seen = await executor.execute(missing("state_waiting"))
        guard case .passed = seen.status else { XCTFail("効果は見えているはず: \(seen.status)"); return }
        driver.current = a
        let r1 = await executor.execute(missing("state_done"))
        XCTAssertFalse(failureText(r1).contains("did not change the screen at all"))

        let control = StepExecutor(driver: SwitchableDriver(a), isAndroid: false, tunables: RunTunables())
        _ = await control.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn")))
        let r2 = await control.execute(missing("state_done"))
        XCTAssertTrue(failureText(r2).contains("did not change the screen at all"))
    }

    // MARK: 前のステップの容器の寄せ

    private func nudge(treeBefore: [ElementInfo], finger: FTSwipeDirection = .up) -> StepExecutor.ContainerNudge {
        StepExecutor.ContainerNudge(description: "tap id=radio_c", container: FTRect(x: 0, y: 94, width: 874, height: 226),
                                    finger: finger, jump: 157, treeBefore: treeBefore)
    }

    func testNotFoundAfterANudgeNamesTheScrollAndTheWayBack() async {
        let target = el("txt_result", ref: 1)
        let executor = StepExecutor(driver: SwitchableDriver([el("other", ref: 2)]), isAndroid: false, tunables: RunTunables())
        executor.nudgeThisStep = nudge(treeBefore: [target])
        let message = failureText(await executor.execute(missing("txt_result")))
        let lines = message.components(separatedBy: "\n")
        XCTAssertTrue(lines.first?.hasPrefix("element not found") == true, message)
        XCTAssertTrue(lines.dropFirst().contains { $0.contains("The preceding step tap id=radio_c scrolled (0,94 874x226) by 157")
                                                     && $0.hasSuffix("search with scroll: .up") }, message)
    }

    func testDirectionFollowsTheActualMovement() async {
        let target = el("txt_result", ref: 1)
        let executor = StepExecutor(driver: SwitchableDriver([]), isAndroid: false, tunables: RunTunables())
        executor.nudgeThisStep = nudge(treeBefore: [target], finger: .down)
        let r3 = await executor.execute(missing("txt_result"))
        XCTAssertTrue(failureText(r3).hasSuffix("scroll: .down"))
    }

    /// 寄せの前の木に居なかった要素は寄せのせいにしない
    func testNothingIsSaidForAnElementThatWasNotThereBeforeTheNudge() async {
        let executor = StepExecutor(driver: SwitchableDriver([]), isAndroid: false, tunables: RunTunables())
        executor.nudgeThisStep = nudge(treeBefore: [el("txt_result", ref: 1)])
        let r4 = await executor.execute(missing("never_existed"))
        XCTAssertFalse(failureText(r4).contains("The preceding step"))
    }

    /// 検証は画面を動かさないので寄せを持ち越す。次に画面を動かす操作が入れば持ち越さない
    func testNudgeSurvivesAssertionsButNotALaterAction() async {
        let target = el("txt_result", ref: 1)
        let driver = SwitchableDriver([el("here", ref: 2)])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        executor.nudgeThisStep = nudge(treeBefore: [target])
        _ = await executor.execute(missing("here"))
        let r5 = await executor.execute(missing("txt_result"))
        XCTAssertTrue(failureText(r5).contains("The preceding step"))
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "here")))
        let r6 = await executor.execute(missing("txt_result"))
        XCTAssertFalse(failureText(r6).contains("The preceding step"))
    }

    /// 自分で探索(scroll:)する手には言わない
    func testStepThatSearchesItselfIsLeftAlone() async {
        let executor = StepExecutor(driver: SwitchableDriver([]), isAndroid: false, tunables: RunTunables())
        executor.nudgeInForceThisStep = nudge(treeBefore: [el("txt_result", ref: 1)])
        _ = executor.failed(.notFound, "x")   // 見つからないの素性を立てる(立たないと別の理由で黙る)
        var step = missing("txt_result")
        let plain = executor.annotatedWithPrecedingNudge(.failed("element not found: id=txt_result"), step: step)
        guard case .failed(let withNudge) = plain else { return XCTFail("\(plain)") }
        XCTAssertTrue(withNudge.contains("The preceding step"), "前提: 探索なしなら添える")
        step.direction = "down"
        guard case .failed(let searched) = executor.annotatedWithPrecedingNudge(.failed("element not found: id=txt_result"), step: step)
        else { return XCTFail() }
        XCTAssertEqual(searched, "element not found: id=txt_result")
    }
}
