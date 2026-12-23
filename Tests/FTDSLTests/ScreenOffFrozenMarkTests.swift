// 失敗の証跡が一色のとき、消灯を知っていれば凍結の印を立てない(FTRuntime.handleFailure)

import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FTCore
@testable import FTDSL

final class ScreenOffFrozenMarkTests: XCTestCase {
    private final class BlackScreenDriver: AppDriver, @unchecked Sendable {
        var lockScreenTree = false
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: lockScreenTree ? "com.android.systemui" : "com.example.app",
                             screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "other",
                                                    identifier: lockScreenTree ? "keyguard_status_view" : "btn_ok",
                                                    label: nil, value: nil, placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 0, y: 50, width: 80, height: 44), depth: 1)],
                             truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { ScreenOffFrozenMarkTests.blackPNG }
        func terminate() async throws {}
    }

    static let blackPNG: Data = {
        let context = CGContext(data: nil, width: 64, height: 128, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 128))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }()

    private func markedFrozen(reportedOff: Bool?, lockScreenTree: Bool = false) -> Bool {
        let driver = BlackScreenDriver()
        driver.lockScreenTree = lockScreenTree
        let core = FTDriveCore(driver: driver, platform: "android", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-screen-off-mark-test.json"),
                               emit: { _ in })
        if let reportedOff { core.screenReportedOff = { reportedOff } }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        core.handleFailure(stepDescription: "x", reason: "boom")
        return core.deviceFrozen
    }

    func testABlackScreenOfAnAwakeOrUnreadableDeviceIsMarkedFrozen() {
        XCTAssertTrue(markedFrozen(reportedOff: false))
        XCTAssertTrue(markedFrozen(reportedOff: nil))
    }

    func testABlackScreenIsNotMarkedFrozenWhenTheScreenIsOff() {
        XCTAssertFalse(markedFrozen(reportedOff: true))
        XCTAssertFalse(markedFrozen(reportedOff: nil, lockScreenTree: true))
    }

    /// Android の子が端末の申告の口を配線している
    func testTheScenarioRunnerWiresTheDeviceAnswer() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8)
            .contains("core.screenReportedOff = { AndroidPhysicalDevice.reportedAwake(serial: serial) == false }"))
    }
}
