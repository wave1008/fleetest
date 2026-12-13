// DR-323: `BridgeLauncher.stopInAppMatching` は in-app の台帳(`.inapp`)だけを止め、XCUITest ランナーの控え(`.pid`)に触らない
import Foundation
import XCTest
@testable import FTBridgeClient

final class StopInAppMatchingTests: XCTestCase {

    private var repoRoot: URL!
    private var stateDir: URL { repoRoot.appendingPathComponent(".fleetest") }

    override func setUpWithError() throws {
        repoRoot = FileManager.default.temporaryDirectory.appendingPathComponent("stop-inapp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: repoRoot) }

    func testStopsOnlyTheInAppLedgerOfThatDeviceAndLeavesRunnerFiles() throws {
        InAppBridgeState.write(stateDir: stateDir, port: 8123, udid: "UDID-A", bundleID: "com.example.app", sourceDigest: nil)
        InAppBridgeState.write(stateDir: stateDir, port: 8125, udid: "UDID-B", bundleID: "com.example.app", sourceDigest: nil)
        // 存在しない pid の控え: stopMatching なら stale として消す(= 触る)。stopInAppMatching は触らない
        let runnerPid = stateDir.appendingPathComponent("bridge-8124.pid")
        try "999999".write(to: runnerPid, atomically: true, encoding: .utf8)

        let stopped = BridgeLauncher.stopInAppMatching(udid: "UDID-A", repoRoot: repoRoot)

        XCTAssertEqual(stopped, ["8123"])
        XCTAssertNil(InAppBridgeState.read(at: InAppBridgeState.url(stateDir: stateDir, port: 8123)))
        XCTAssertNotNil(InAppBridgeState.read(at: InAppBridgeState.url(stateDir: stateDir, port: 8125)))
        XCTAssertTrue(FileManager.default.fileExists(atPath: runnerPid.path))
    }

    /// 対照: 従来の stopMatching は同じ控えを片付ける(絞りが効いている差を見る)
    func testStopMatchingStillTouchesRunnerFiles() throws {
        let runnerPid = stateDir.appendingPathComponent("bridge-8124.pid")
        try "999999".write(to: runnerPid, atomically: true, encoding: .utf8)
        _ = BridgeLauncher.stopMatching(udid: "UDID-A", repoRoot: repoRoot)
        XCTAssertFalse(FileManager.default.fileExists(atPath: runnerPid.path))
    }
}
