// 塗り順(z)で対象より手前でも、タッチを受けずに下へ通す層を「当たったかも」と名指さない。
// 木は E2EX-RN のドロワー画面・横向きの in-app の木の実測(#Toolbar は z 36 > ボタンの z 26・ボタンの中心を含む。縦の木には #Toolbar が無い)。
// 破ると: in-app の当たり判定が対象に届くと答えても「covered by #Toolbar, so this may have hit #Toolbar instead」を出す
import XCTest
@testable import FTCore

final class PassThroughLayerAdvisoryTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, _ type: String, _ frame: FTRect, depth: Int, z: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: depth, z: z)
    }

    private var tree: [ElementInfo] {
        [el(1, "btn_open_drawer", "button", FTRect(x: 16, y: 94, width: 842, height: 44), depth: 24, z: 26),
         el(2, "txt_drawer_result", "staticText", FTRect(x: 16, y: 146, width: 842, height: 17), depth: 24, z: 29),
         el(6, "Toolbar", "other", FTRect(x: 0, y: 78, width: 874, height: 324), depth: 20, z: 36),
         el(7, "nav", "navigationBar", FTRect(x: 0, y: 24, width: 874, height: 54), depth: 10, z: 55)]
    }

    private func note(lands: TouchLandsResponse?) async -> (String?, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree])
        driver.touchLandsAnswer = lands
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(), uiFramework: .reactNative)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402), elements: tree, truncatedCount: 0)
        return (await executor.occlusionAdvisoryNoted(for: tree[0], in: snapshot), driver)
    }

    func testTouchThatReachesTheTargetDropsTheCoverAdvisory() async {
        let (text, driver) = await note(lands: TouchLandsResponse(receiver: "RCTView", lands: [1], unresolved: []))
        XCTAssertNil(text)
        XCTAssertEqual(driver.touchLandsAsked.first?.refs, [1, 6], "対象と名指した覆いを聞く")
    }

    /// 反例: 答えが無い(xcuitest・Android)・覆いに届く・引けない ref があるときは従来どおり名指す
    func testAdvisoryStaysWithoutAPositiveAnswer() async {
        for lands: TouchLandsResponse? in [nil,
                                           TouchLandsResponse(receiver: "RCTView", lands: [6], unresolved: []),
                                           TouchLandsResponse(receiver: "RCTView", lands: [1, 6], unresolved: []),
                                           TouchLandsResponse(receiver: "RCTView", lands: [1], unresolved: [6])] {
            let (text, _) = await note(lands: lands)
            XCTAssertTrue(text?.contains("covered by") == true, "\(String(describing: lands)): \(String(describing: text))")
        }
    }
    /// 撃つ経路(中心を ref で撃つ)でも同じ: 当たり判定が対象に届けば注記に名指しが載らない。答えが無ければ載る
    func testTapStepDropsTheAdvisoryOnlyWhenTheTouchReachesTheTarget() async {
        func tapNote(_ lands: TouchLandsResponse?) async -> String {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree])
            driver.touchLandsAnswer = lands
            driver.screenOrientation = .landscape  // 偽ドライバの横向きは 800x400(木は 874 幅の実測 = ボタンの中心 437 は画面の中)
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(), uiFramework: .reactNative)
            let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_open_drawer"), occlusionGuard: false))
            guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); return "" }
            return outcome.driverFallback ?? ""
        }
        let reached = await tapNote(TouchLandsResponse(receiver: "RCTView", lands: [1], unresolved: []))
        XCTAssertFalse(reached.contains("covered by"), reached)
        let unknown = await tapNote(nil)
        XCTAssertTrue(unknown.contains("covered by #Toolbar"), unknown)
    }
}
