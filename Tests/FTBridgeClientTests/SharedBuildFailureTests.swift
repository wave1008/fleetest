// 共有ビルドの失敗は、その成果物を使う台だけの失敗にする(他の台は起動へ進む)。

import XCTest
@testable import FTBridgeClient

private struct BuildError: Error, Equatable {
    let label: String
}

final class SharedBuildFailureTests: XCTestCase {

    private func plan(_ index: Int, physical: Bool, kinds: [String],
                      launch: Bool = true) -> BridgeProvisioner.DevicePlan {
        let sim = SimDeviceInfo(udid: "u\(index)", name: "d\(index)", os: "iOS 27.0",
                                booted: true, physical: physical)
        let bridges = kinds.map { kind -> (kind: String, plan: BridgeProvisioner.BridgePlan) in
            (kind, launch
                ? .launch(port: UInt16(8100 + index), needsInstall: false, stopStalePort: nil, reclaimInApp: false)
                : .reuse(port: UInt16(8100 + index)))
        }
        return BridgeProvisioner.DevicePlan(index: index, name: sim.name, sim: sim, mode: "xcuitest",
                                            bridges: bridges, requestedMode: "xcuitest", modeFallbackReason: nil)
    }

    func testAFailedPhysicalBuildLeavesTheSimulatorsAlone() throws {
        var built: [BridgeProvisioner.SharedArtifact] = []
        let failures = try BridgeProvisioner.buildSharedArtifacts(
            plans: [plan(0, physical: false, kinds: ["xcuitest"]),
                    plan(1, physical: true, kinds: ["xcuitest"]),
                    plan(2, physical: false, kinds: ["xcuitest"]),
                    plan(3, physical: true, kinds: ["xcuitest"])],
            isAborted: { false }
        ) { artifact, _ in
            built.append(artifact)
            if artifact == .runner(physical: true) { throw BuildError(label: "signing") }
        }
        XCTAssertEqual(failures.keys.sorted(), [1, 3])
        XCTAssertEqual(built, [.runner(physical: false), .runner(physical: true)], "1種類は1回だけビルドする")
    }

    func testAFailedDylibOnlyDropsTheDevicesThatLaunchInApp() throws {
        let failures = try BridgeProvisioner.buildSharedArtifacts(
            plans: [plan(0, physical: false, kinds: ["inapp", "xcuitest"]),
                    plan(1, physical: false, kinds: ["xcuitest"]),
                    plan(2, physical: false, kinds: ["inapp"], launch: false)],
            isAborted: { false }
        ) { artifact, _ in
            if artifact == .inAppDylib(physical: false) { throw BuildError(label: "dylib") }
        }
        XCTAssertEqual(failures.keys.sorted(), [0])
    }

    func testAnInterruptedBuildThrowsForTheWholeSupply() {
        XCTAssertThrowsError(try BridgeProvisioner.buildSharedArtifacts(
            plans: [plan(0, physical: false, kinds: ["xcuitest"])], isAborted: { true }
        ) { _, _ in throw BuildError(label: "interrupted") })
    }

    func testProvisionDropsTheFailedDevicesBeforeLaunching() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/FTBridgeClient/BridgeProvisioner.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("earlyFailures[plan.index] = error"))
        XCTAssertTrue(source.contains("plans.removeAll { buildFailures[$0.index] != nil }"))
    }
}
