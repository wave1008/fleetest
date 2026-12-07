import FTTestSupport
import Foundation
import XCTest
@testable import fleetest

/// 監視が持ち主なしのサーバーを背景で片付ける起こし方(DR-279)。回収そのものは差し替え口で記録する
final class MonitorServicesOrphanReaperTests: XCTestCase {

    private func lease(pid: Int32, orphan: Bool, project: String = "p") -> ApiMonitorServicesLease {
        ApiMonitorServicesLease(project: project, profile: "r", holder: "run", pid: pid, phase: "running", orphan: orphan)
    }

    /// 背景の count 回目が終わるまで待つ(running が下りるのは reap が返った後なので、呼び出しの数だけでは足りない)
    private func waitIdle(_ reaper: MonitorServicesOrphanReaper, calls: LockedBox<[Set<String>]>, count: Int) {
        let deadline = Date().addingTimeInterval(10)
        while (calls.value.count < count || !reaper.isIdle) && Date() < deadline { usleep(5_000) }
        XCTAssertTrue(calls.value.count >= count && reaper.isIdle, "the background reap did not finish")
    }

    func testNoOrphanDoesNotRunTheReap() {
        let calls = LockedBox<[Set<String>]>([])
        let reaper = MonitorServicesOrphanReaper(reap: { attempted in calls.mutate { $0.append(attempted) }; return .init() })
        XCTAssertFalse(reaper.schedule(leases: [lease(pid: 10, orphan: false)]))
        XCTAssertFalse(reaper.schedule(leases: []))
        XCTAssertTrue(reaper.isIdle, "nothing was started")
        XCTAssertTrue(calls.value.isEmpty)
    }

    func testSameOrphanRunsTheReapOnceAndANewOneRunsItAgainWithTheAttemptedKeys() {
        let calls = LockedBox<[Set<String>]>([])
        let reaper = MonitorServicesOrphanReaper(reap: { attempted in
            var count = 0
            calls.mutate { $0.append(attempted); count = $0.count }
            return .init(tried: ["lease-\(count)"])
        })
        XCTAssertTrue(reaper.schedule(leases: [lease(pid: 10, orphan: true)]))
        waitIdle(reaper, calls: calls, count: 1)
        // 消せずに残った同じ持ち主なしは毎周期起こし直さない
        XCTAssertFalse(reaper.schedule(leases: [lease(pid: 10, orphan: true)]))
        XCTAssertFalse(reaper.schedule(leases: [lease(pid: 10, orphan: true)]))
        // 別の持ち主なしが出たら起こし、試し済みの鍵を渡す(同じ控えを撃ち直さない)
        XCTAssertTrue(reaper.schedule(leases: [lease(pid: 10, orphan: true), lease(pid: 11, orphan: true)]))
        waitIdle(reaper, calls: calls, count: 2)
        XCTAssertEqual(calls.value, [[], ["lease-1"]])
    }

    func testAnOrphanThatWentAwayAndCameBackRunsTheReapAgain() {
        let calls = LockedBox<[Set<String>]>([])
        let reaper = MonitorServicesOrphanReaper(reap: { attempted in calls.mutate { $0.append(attempted) }; return .init() })
        XCTAssertTrue(reaper.schedule(leases: [lease(pid: 10, orphan: true)]))
        waitIdle(reaper, calls: calls, count: 1)
        XCTAssertFalse(reaper.schedule(leases: []))
        XCTAssertTrue(reaper.schedule(leases: [lease(pid: 10, orphan: true)]))
        waitIdle(reaper, calls: calls, count: 2)
        XCTAssertEqual(calls.value.count, 2)
    }

    func testWhileTheReapRunsANewOrphanWaitsForTheNextCycle() {
        let gate = DispatchSemaphore(value: 0)
        let calls = LockedBox<[Set<String>]>([])
        let reaper = MonitorServicesOrphanReaper(reap: { attempted in
            gate.wait()
            calls.mutate { $0.append(attempted) }
            return .init()
        })
        XCTAssertTrue(reaper.schedule(leases: [lease(pid: 10, orphan: true)]))
        XCTAssertFalse(reaper.schedule(leases: [lease(pid: 10, orphan: true), lease(pid: 11, orphan: true)]),
                       "only one reap at a time")
        gate.signal()
        waitIdle(reaper, calls: calls, count: 1)
        gate.signal()
        XCTAssertTrue(reaper.schedule(leases: [lease(pid: 10, orphan: true), lease(pid: 11, orphan: true)]),
                      "the orphan that appeared during the reap is picked up next")
        waitIdle(reaper, calls: calls, count: 2)
    }

    func testFailuresOfTheBackgroundReapAreKeptForTheReader() {
        let calls = LockedBox<[Set<String>]>([])
        let failure = ApiMonitorServicesReapFailure(root: "/repo", reason: "the container system service is not running")
        let reaper = MonitorServicesOrphanReaper(reap: { attempted in
            calls.mutate { $0.append(attempted) }
            return .init(tried: ["a", "b"], failures: ["b": failure])
        })
        XCTAssertTrue(reaper.failures().isEmpty)
        XCTAssertTrue(reaper.schedule(leases: [lease(pid: 10, orphan: true)]))
        waitIdle(reaper, calls: calls, count: 1)
        XCTAssertEqual(reaper.failures(), ["b": failure])
    }

    func testReasonTextDropsTheWarningMarkAndTheServicesLabel() {
        XCTAssertEqual(MonitorServicesOrphanReaper.reasonText(
            "⚠️ services: some resources of pid 7 could not be removed; the lease is kept for the next attempt"),
            "some resources of pid 7 could not be removed; the lease is kept for the next attempt")
        XCTAssertEqual(MonitorServicesOrphanReaper.reasonText("⚠️ cannot lock — the lease x was not removed"),
                       "cannot lock — the lease x was not removed")
        XCTAssertEqual(MonitorServicesOrphanReaper.reasonText("⚠️services: no space"), "no space",
                       "the warning mark is one character; the next letter is kept")
    }
}
