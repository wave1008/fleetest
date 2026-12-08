// runScrollSearch の**見切れ寄せ(clip recovery)の周回**が、未検出側の周回と同じ会計を
// 通ることを固定する: 明示 scrollFrame の fail-fast / `swipes` の計上 / previousSnapshot の更新。
//
// 旧実装は寄せの `continue` が3つとも飛ばしていた —— 解決できない scrollFrame のまま
// 全画面スワイプが1本出る・MCP の内訳に swipes=0 と報告される・「2周不変」の打ち切りが
// 寄せの周回では効かない

import XCTest
@testable import FTCore

/// snapshot() 呼び出しごとに台本の次の木を返す最小ドライバ(尽きたら最後を繰り返す)。
/// drag は AppDriver の既定(501)のまま = slowDrag は失敗して従来スワイプへ落ちる
private final class ScriptedSwipeDriver: AppDriver {
    private let scripted: [[ElementInfo]]
    private var index = 0
    private(set) var swipeCount = 0

    init(scripted: [[ElementInfo]]) { self.scripted = scripted }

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
    func swipe(_ direction: FTSwipeDirection) async throws { swipeCount += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        swipeCount += 1
    }
    func snapshot() async throws -> SnapshotResponse {
        let elements = scripted[min(index, scripted.count - 1)]
        index += 1
        return SnapshotResponse(sessionBundleID: nil,
                                screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: elements, truncatedCount: 0)
    }
}

final class ScrollSearchClipRecoveryTests: XCTestCase {

    /// 画面 874pt。下端で見切れる行(下端 906 > 874)
    private func row(ref: Int, id: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "clickable", identifier: id, label: nil, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 370, height: 56), depth: 2)
    }

    /// 申告のある容器(y 100..800)
    private func list() -> ElementInfo {
        ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 100, width: 402, height: 700), depth: 1,
                    scrollable: true)
    }

    /// **見つかったが見切れている**ときも、解決できない明示 scrollFrame なら1本も振らない。
    /// 旧実装は未検出側でしか判定せず、寄せの1本が全画面スワイプになっていた
    func testClippedTargetWithUnresolvableScrollFrameFailsWithoutSwiping() async throws {
        let clipped = [row(ref: 2, id: "target", y: 850)]
        let driver = ScriptedSwipeDriver(scripted: [clipped])
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "target"),
                            direction: "up", maxSwipes: 8)
        step.scrollFrame = FlowLocator(id: "no_such_container")

        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)

        XCTAssertEqual(driver.swipeCount, 0, "scrollFrame が解決できないなら寄せの1本も振らないこと")
        guard case .failed(let reason) = outcome.status else {
            return XCTFail("scrollFrame 未解決は失敗のはず: \(outcome.status)")
        }
        XCTAssertTrue(reason.contains("search was not run"), reason)
        XCTAssertTrue(outcome.notes.contains(.scrollFrameMissing),
                      "MCP が分岐に使う機械可読コードが立っていない: \(outcome.notes)")
    }

    /// 寄せの1本も **`swipes` に載る**(MCP の ft_scroll_to が内訳に出す値)。
    /// 台本: 見切れ(整定の2枚)→ 寄せ → 3枚目で完全に見える
    func testRecoverySwipeIsCountedInSwipes() async throws {
        let clipped = [list(), row(ref: 2, id: "target", y: 780)]   // 下端 836 > 容器下端 800
        let visible = [list(), row(ref: 2, id: "target", y: 700)]
        let driver = ScriptedSwipeDriver(scripted: [clipped, clipped, visible])
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "target"),
                            direction: "up", maxSwipes: 8)
        step.scrollFrame = FlowLocator(id: "list")

        let outcome = await StepExecutor(driver: driver, releasesScrollTouch: true,
                                         isAndroid: false, tunables: RunTunables()).execute(step)

        guard case .passed = outcome.status else {
            return XCTFail("寄せた後に見つかるはずなので pass: \(outcome.status)")
        }
        XCTAssertGreaterThanOrEqual(driver.swipeCount, 1, "寄せの1本が撃たれていない")
        XCTAssertEqual(outcome.scrollSwipes, driver.swipeCount,
                       "寄せの1本が swipes に載っていない(旧実装は 0 と報告した)")
    }

    // 寄せの直前の木に居た対象(中心が画面内)が寄せの直後の木に居ないとき、失敗文が事実を言う
    private func failureReason(scripted: [[ElementInfo]]) async -> String? {
        let driver = ScriptedSwipeDriver(scripted: scripted)
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "target"), direction: "up", maxSwipes: 3)
        step.scrollFrame = FlowLocator(id: "list")
        let outcome = await StepExecutor(driver: driver, releasesScrollTouch: true,
                                         isAndroid: false, tunables: RunTunables()).execute(step)
        guard case .failed(let reason) = outcome.status else { return nil }
        return reason
    }

    func testFailureNamesTheTargetVanishingAfterTheClipRecovery() async throws {
        let clipped = [list(), row(ref: 2, id: "target", y: 780)]
        let got = await failureReason(scripted: [clipped, clipped, [list()]])
        let reason = try XCTUnwrap(got)
        XCTAssertTrue(reason.contains(StepExecutor.clipRecoveryVanishedClause), reason)
    }

    func testNoVanishedClauseWhenTheTargetWasNeverClipped() async throws {
        let got = await failureReason(scripted: [[list()]])
        let reason = try XCTUnwrap(got)
        XCTAssertFalse(reason.contains(StepExecutor.clipRecoveryVanishedClause), reason)
    }

    private func field(value: String, y: Double = 120) -> ElementInfo {
        ElementInfo(ref: 3, type: "textField", identifier: "field", label: nil, value: value,
                    placeholder: nil, enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: 40), depth: 2)
    }

    /// 寄せの後に中身が動かず文字だけ変わった(払いが押しとして届いた形。再生ケース oi631)= 寄せを重ねず、対象も押さずに止める
    func testStopsWhenTheClipRecoveryChangedTextWithoutMovingAnything() async throws {
        let before = [list(), field(value: "cd"), row(ref: 2, id: "target", y: 780)]
        let after = [list(), field(value: ""), row(ref: 2, id: "target", y: 780)]
        let driver = ScriptedSwipeDriver(scripted: [before, before, after])
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "target"), direction: "up", maxSwipes: 8)
        step.scrollFrame = FlowLocator(id: "list")
        let outcome = await StepExecutor(driver: driver, releasesScrollTouch: true,
                                         isAndroid: false, tunables: RunTunables()).execute(step)
        guard case .failed(let reason) = outcome.status else { return XCTFail("止めて赤のはず: \(outcome.status)") }
        XCTAssertTrue(reason.contains("the drag may have pressed something"), reason)
        XCTAssertTrue(reason.contains("field"), reason)
        XCTAssertEqual(driver.swipeCount, 1, "寄せを重ねないこと")
    }

    func testChangedWithoutMovingNeedsNoMoveAndNoIdChurn() {
        let base = [list(), field(value: "cd"), row(ref: 2, id: "target", y: 780)]
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(
            previous: base, now: [list(), field(value: ""), row(ref: 2, id: "target", y: 780)]), ["#field"])
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(previous: base, now: base), [])
        // 動いた(寄せが効いた)ときは文字が変わっても言わない
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(
            previous: base, now: [list(), field(value: "", y: 60), row(ref: 2, id: "target", y: 720)]), [])
        // id の無い行が動いて固定の見出しの文字だけ変わった(スクロールは効いている)ときは言わない
        func unnamed(_ y: Double) -> ElementInfo { ElementInfo(ref: 5, type: "cell", identifier: nil, label: "r", value: nil, placeholder: nil,
                                                               enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: 56), depth: 2) }
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(
            previous: [list(), field(value: "1 / 20"), unnamed(500)], now: [list(), field(value: "2 / 20"), unnamed(440)]), [])
        // 同じ id の行(Android の resource-id)の2つ目が動いたときも言わない
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(
            previous: [list(), field(value: "a"), row(ref: 2, id: "r", y: 300), row(ref: 3, id: "r", y: 400)],
            now: [list(), field(value: "b"), row(ref: 2, id: "r", y: 300), row(ref: 3, id: "r", y: 340)]), [])
        // ちょうど1行ぶん送った同じ高さの行(枠は同じ位置・文字が隣へずれた)は流れた = 言わない
        func cell(_ ref: Int, _ y: Double, _ label: String) -> ElementInfo {
            ElementInfo(ref: ref, type: "cell", identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: 60), depth: 2) }
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(
            previous: [list(), cell(5, 400, "A"), cell(6, 460, "B"), cell(7, 520, "C")],
            now: [list(), cell(5, 400, "B"), cell(6, 460, "C"), cell(7, 520, "D")]), [])
        // スイッチが切り替わった(押しが届いた)のも変化に数える
        var off = field(value: "x"); off.checked = false
        var on = off; on.checked = true
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(previous: [list(), off], now: [list(), on]), ["#field"])
        // id が出入りした(流れた)ときも言わない
        XCTAssertEqual(ScrollSearchVerdict.clipRecoveryChangedWithoutMoving(
            previous: base, now: [list(), field(value: ""), row(ref: 2, id: "target", y: 780), row(ref: 4, id: "next", y: 840)]), [])
    }

    func testVanishedJudgmentNeedsTheCentreOnScreenBeforeAndTheTargetGoneAfter() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let onScreen = row(ref: 2, id: "t", y: 780)
        let offScreen = row(ref: 2, id: "t", y: 900)
        XCTAssertTrue(ScrollSearchVerdict.clipRecoveryTargetVanished(before: onScreen, screenBefore: screen, foundAfter: false))
        XCTAssertFalse(ScrollSearchVerdict.clipRecoveryTargetVanished(before: onScreen, screenBefore: screen, foundAfter: true))
        XCTAssertFalse(ScrollSearchVerdict.clipRecoveryTargetVanished(before: offScreen, screenBefore: screen, foundAfter: false))
    }
}
