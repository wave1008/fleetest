// 供給の途中で外れた台の占有は、レーンの出口で放す(`ProfileSupplyLanes.releasingDroppedLeases`)

import FTBridgeClient
import FTCore
import Foundation
import XCTest
@testable import fleetest

final class SupplyDroppedLeaseReleaseTests: XCTestCase {
    private var stateDir: URL!
    private var holder: SupplyLeaseHolder!

    override func setUpWithError() throws {
        stateDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ft-supply-lease-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        holder = SupplyLeaseHolder(stateDir: stateDir)
    }

    override func tearDownWithError() throws {
        holder.release()
        try? FileManager.default.removeItem(at: stateDir)
    }

    private func worker(_ key: String) -> RunWorker {
        RunWorker(label: key, platform: "ios", driver: BridgeClient(port: 1),
                  connection: DriverConnection(platform: "ios", udid: key), deviceKind: nil)
    }

    private func held(_ key: String) -> Bool { RunLease.holderPID(stateDir: stateDir, key: key) != nil }

    func testReleasesOnlyTheDroppedDevicesAtTheExit() async throws {
        holder.hold(keys: ["kept", "dropped", "otherLane"])
        let workers = await ProfileSupplyLanes.releasingDroppedLeases(holder, leaseStateDir: stateDir, log: { _ in }) { noteBuilt in
            noteBuilt([worker("kept"), worker("dropped")])
            XCTAssertTrue(held("dropped"), "段の途中では放さない")
            return [worker("kept")]
        }
        XCTAssertEqual(workers.map(\.label), ["kept"])
        XCTAssertTrue(held("kept"))
        XCTAssertTrue(held("otherLane"), "このレーンが作っていない鍵は放さない")
        XCTAssertFalse(held("dropped"))
    }

    /// 回復で戻った台・入れ替わった台は出口で占有を持ち直し、他の run が持っている台は奪わない
    func testHoldsRemainingDevicesAtTheExitWithoutTakingOthers() async {
        let other = getppid()
        RunLease.write(stateDir: stateDir, key: "taken", pid: other)
        var logs: [String] = []
        _ = await ProfileSupplyLanes.releasingDroppedLeases(holder, leaseStateDir: stateDir,
                                                            log: { logs.append($0) }) { noteBuilt in
            noteBuilt([worker("first")])
            return [worker("replaced"), worker("taken")]
        }
        XCTAssertTrue(held("replaced"))
        XCTAssertEqual(RunLease.holderPID(stateDir: stateDir, key: "taken"), other)
        XCTAssertEqual(logs.count, 1)
    }

    func testReleasesEverythingBuiltWhenTheLaneThrows() async {
        struct Boom: Error {}
        holder.hold(keys: ["a", "otherLane"])
        do {
            _ = try await ProfileSupplyLanes.releasingDroppedLeases(holder, leaseStateDir: stateDir, log: { _ in }) { noteBuilt in
                noteBuilt([worker("a")])
                throw Boom()
            }
            XCTFail("must rethrow")
        } catch {}
        XCTAssertFalse(held("a"))
        XCTAssertTrue(held("otherLane"))
    }
}
