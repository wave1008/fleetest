import XCTest
@testable import FTCore

/// ブリッジ不達で振り直した item は、落としたレーン以外が生きている間そのレーンへ戻さない(OI-163 ⑪)
final class ScenarioQueueAvoidLaneTests: XCTestCase {
    private func makeItem(_ id: String) -> ScenarioRunItem {
        ScenarioRunItem(info: ScenarioInfo(id: id, title: id, platform: "android"), variant: nil)
    }
    /// 待ちが解けない退行でテストが止まらず落ちるための上限(期待どおりなら 0.1〜0.3 秒で返る)
    private static func deadline(_ seconds: Double = 5) -> @Sendable () async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        return { Date() > end }
    }

    func testAvoidedItemGoesToAnotherLaneNotTheOneThatDroppedIt() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("A")
        await queue.laneJoined("B")
        _ = await queue.requeue(makeItem("S1"), avoiding: "A")
        // A が先に聞いても渡さない(B が取るまで待つ)。B が取った時点で A の待ちは解ける
        async let forA = queue.next(lane: "A")
        try? await Task.sleep(for: .milliseconds(100))
        let forB = await queue.next(lane: "B")
        XCTAssertEqual(forB?.info.id, "S1")
        await queue.laneEnded("B")
        let a = await forA
        XCTAssertNil(a, "B が取った後に残りは無い")
    }

    func testAvoidedLaneStillGetsOtherItemsFirst() async {
        let queue = ScenarioQueue([makeItem("S2")])
        await queue.laneJoined("A")
        await queue.laneJoined("B")
        _ = await queue.requeue(makeItem("S1"), avoiding: "A")
        let first = await queue.next(lane: "A")
        XCTAssertEqual(first?.info.id, "S2")
    }

    func testOnlyLaneStillGetsItBack() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("A")
        _ = await queue.requeue(makeItem("S1"), avoiding: "A")
        let got = await queue.next(lane: "A", shouldStop: Self.deadline())
        XCTAssertEqual(got?.info.id, "S1", "他のレーンが無ければ従来どおり戻す")
    }

    func testReturnsToAvoidedLaneOnceOthersEnded() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("A")
        await queue.laneJoined("B")
        _ = await queue.requeue(makeItem("S1"), avoiding: "A")
        async let forA = queue.next(lane: "A", shouldStop: Self.deadline())
        try? await Task.sleep(for: .milliseconds(100))
        await queue.laneEnded("B")
        let a = await forA
        XCTAssertEqual(a?.info.id, "S1")
    }

    func testShouldStopEndsTheWaitWithoutTakingTheItem() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("A")
        await queue.laneJoined("B")
        _ = await queue.requeue(makeItem("S1"), avoiding: "A")
        let got = await queue.next(lane: "A", shouldStop: { true })
        XCTAssertNil(got)
        let left = await queue.nextLocal()
        XCTAssertEqual(left?.info.id, "S1")
    }

    func testRequeueWithoutAvoidingKeepsFifoForAnyLane() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("A")
        await queue.laneJoined("B")
        _ = await queue.requeue(makeItem("S1"))
        let got = await queue.next(lane: "A")
        XCTAssertEqual(got?.info.id, "S1")
    }

    // MARK: - 落としたレーンしか取れない item(レーン同士が待ち合って run が終わらない形)

    private let foldable = DeviceRequirementSet(required: [.foldable])
    private func requiring(_ id: String) -> ScenarioRunItem {
        ScenarioRunItem(info: ScenarioInfo(id: id, title: id, platform: "ios", deviceRequirements: foldable), variant: nil)
    }
    private func traits(foldable: Bool) -> DeviceTraits {
        DeviceTraits(platform: "ios", physical: false, foldable: foldable, homeButton: false, osVersion: "iOS 27.2", model: "iPhone")
    }

    /// 避ける × 台の条件: 生きているのは条件に合わないレーンだけ → 落としたレーンが自分で取り、合わないレーンはその後に終わる
    func testAvoidedLaneTakesItBackWhenTheOthersDoNotMeetTheDeviceCondition() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("duo", traits: traits(foldable: true))
        await queue.laneJoined("phone", traits: traits(foldable: false))
        _ = await queue.requeue(requiring("S1"), avoiding: "duo")
        async let forPhone = queue.next(lane: "phone", shouldStop: Self.deadline())
        let forDuo = await queue.next(lane: "duo", shouldStop: Self.deadline())
        XCTAssertEqual(forDuo?.info.id, "S1", "取れるレーンが自分だけなら待たない")
        let left = await queue.next(lane: "duo", shouldStop: Self.deadline())
        XCTAssertNil(left)
        await queue.laneEnded("duo")
        let phone = await forPhone
        XCTAssertNil(phone)
    }

    /// 避ける × 対象外を宣言済み: 他の全レーンが試し終えた item を最後のレーンが落とした
    func testAvoidedLaneTakesItBackWhenTheOthersDeclaredItNotApplicable() async {
        let s1 = makeItem("S1")
        let queue = ScenarioQueue([s1])
        await queue.laneJoined("A")
        await queue.laneJoined("B")
        let first = await queue.next(lane: "B", shouldStop: Self.deadline())
        XCTAssertEqual(first?.info.id, "S1")
        let verdict = await queue.noteNotApplicable(s1, lane: "B", reason: "no camera")
        XCTAssertEqual(verdict, .handOn)
        let second = await queue.next(lane: "A", shouldStop: Self.deadline())
        XCTAssertEqual(second?.info.id, "S1")
        _ = await queue.requeue(s1, avoiding: "A")
        let again = await queue.next(lane: "A", shouldStop: Self.deadline())
        XCTAssertEqual(again?.info.id, "S1")
    }

    /// 逆方向: 合うレーンがほかに1つでも生きていれば、合わないレーンが混じっていても従来どおり譲る
    func testAvoidedLaneStillYieldsWhenAnotherLaneMeetsTheDeviceCondition() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("duo1", traits: traits(foldable: true))
        await queue.laneJoined("duo2", traits: traits(foldable: true))
        await queue.laneJoined("phone", traits: traits(foldable: false))
        _ = await queue.requeue(requiring("S1"), avoiding: "duo1")
        let early = await queue.next(lane: "duo1", shouldStop: Self.deadline(0.5))
        XCTAssertNil(early, "取れるレーンが居るのに落としたレーンが取った")
        let other = await queue.next(lane: "duo2", shouldStop: Self.deadline())
        XCTAssertEqual(other?.info.id, "S1")
    }

    /// 判定は item ごと: 譲れる item が先に並んでいても、自分しか取れない方を取る
    func testAvoidedLanePicksTheItemOnlyItCanTake() async {
        let queue = ScenarioQueue([])
        await queue.laneJoined("duo", traits: traits(foldable: true))
        await queue.laneJoined("phone", traits: traits(foldable: false))
        _ = await queue.requeue(makeItem("anyone"), avoiding: "duo")
        _ = await queue.requeue(requiring("onlyDuo"), avoiding: "duo")
        let got = await queue.next(lane: "duo", shouldStop: Self.deadline())
        XCTAssertEqual(got?.info.id, "onlyDuo")
        let phone = await queue.next(lane: "phone", shouldStop: Self.deadline())
        XCTAssertEqual(phone?.info.id, "anyone")
    }
}
