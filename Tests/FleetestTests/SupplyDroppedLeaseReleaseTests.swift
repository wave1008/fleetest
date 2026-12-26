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
        let workers = await ProfileSupplyLanes.releasingDroppedLeases(holder) { noteBuilt in
            noteBuilt([worker("kept"), worker("dropped")])
            XCTAssertTrue(held("dropped"), "段の途中では放さない")
            return [worker("kept")]
        }
        XCTAssertEqual(workers.map(\.label), ["kept"])
        XCTAssertTrue(held("kept"))
        XCTAssertTrue(held("otherLane"), "このレーンが作っていない鍵は放さない")
        XCTAssertFalse(held("dropped"))
    }

    func testReleasesEverythingBuiltWhenTheLaneThrows() async {
        struct Boom: Error {}
        holder.hold(keys: ["a", "otherLane"])
        do {
            _ = try await ProfileSupplyLanes.releasingDroppedLeases(holder) { noteBuilt in
                noteBuilt([worker("a")])
                throw Boom()
            }
            XCTFail("must rethrow")
        } catch {}
        XCTAssertFalse(held("a"))
        XCTAssertTrue(held("otherLane"))
    }
}
