// 子の中のレーンが終わった知らせ(`gone`)の親の配り手の規律。デバイス不要。
// 破ると: 単位を受け取った直後に台が抜けたレーンの印が残り、同じ子の他のレーンへの返事を「対象外で戻ってくるかもしれない」と
// 見直しの時刻なしに保留し続ける(11/30 の回帰で E2E-CMP/android の手元の4台が3.5時間止まった)。

import XCTest
import FTCore
@testable import fleetest

final class DynamicDispatcherLaneGoneTests: XCTestCase {
    private let unitA = ScenarioUnitKey(id: "A.S1", variant: nil)

    private func makeDispatcher(sent: LockedValue<[String]>) -> DynamicDispatcher {
        DynamicDispatcher(
            scenarios: [DynamicSplit.Scenario(id: "A.S1", variant: nil, platform: "android")],
            estimateMs: { _, _ in 1000 },
            lpt: true,
            entryPlatforms: [0: ["android"]],
            entryCandidate: { _, _ in true },
            entryKinds: { _ in [:] },
            send: { entry, reply in sent.withLock { $0.append("\(entry):\(WorkQueueProtocol.encode(reply))") } })
    }

    private func want(_ req: Int, lane: String) -> WorkQueueProtocol.Want {
        WorkQueueProtocol.Want(req: req, lane: lane, platform: "android")
    }

    func testEndedLaneReleasesTheHeldRequestOfASiblingLane() {
        let sent = LockedValue<[String]>([])
        let d = makeDispatcher(sent: sent)
        XCTAssertEqual(d.handle(want(1, lane: "Pixel-04"), fromEntry: 0), .init(req: 1, unit: unitA))
        XCTAssertNil(d.handle(want(2, lane: "Pixel-01"), fromEntry: 0),
                     "前提: 同じ子の別のレーンが走らせている間は保留する(mayReceiveHandBack)")
        XCTAssertTrue(sent.value.isEmpty)
        d.handleLaneGone(WorkQueueProtocol.LaneGone(lane: "Pixel-04", platform: "android"), fromEntry: 0)
        XCTAssertEqual(sent.value, ["0:" + WorkQueueProtocol.encode(.init(req: 2, none: true))],
                       "終わったレーンの印を消して見直し、保留していた要求に「もう無い」を返す")
        XCTAssertEqual(d.assignedUnits(entry: 0), [unitA], "渡し済みの単位は回し直さない(子の中で再キュー・赤にしている)")
    }

    func testGoneLineIsRoutedFromTheChildOutput() {
        let sent = LockedValue<[String]>([])
        let d = makeDispatcher(sent: sent)
        _ = d.handle(want(1, lane: "Pixel-04"), fromEntry: 0)
        _ = d.handle(want(2, lane: "Pixel-01"), fromEntry: 0)
        let line = WorkQueueProtocol.encode(WorkQueueProtocol.LaneGone(lane: "Pixel-04", platform: "android"))
        let writer = ChildStdinWriter()
        XCTAssertTrue(d.intercept(line: line + "\r", entry: 0, writer: writer), "ftWork の行は表示へ出さない")
        XCTAssertEqual(sent.value, ["0:" + WorkQueueProtocol.encode(.init(req: 2, none: true))])
    }

    func testLaneGoneRoundTrips() {
        let gone = WorkQueueProtocol.LaneGone(lane: "Pixel 10 Pro(Android 17)-04", platform: "android")
        XCTAssertEqual(WorkQueueProtocol.decodeLaneGone(WorkQueueProtocol.encode(gone)), gone)
        XCTAssertNil(WorkQueueProtocol.decodeLaneGone(WorkQueueProtocol.encode(WorkQueueProtocol.Want(req: 1, lane: "x", platform: "ios"))))
    }
}
