// DSL の失敗文が XCUITest ランナーの 422(MCP 向けの「fresh snapshot を撮れ」「web view が読み直した」)を素通ししない。
// 横向きでシステムアラートに遮られた断りには「縦へ戻してから」を添える。

import XCTest
@testable import FTCore

final class DriverFailureTextTests: XCTestCase {
    private final class ThrowingDriver: AppDriver, @unchecked Sendable {
        var error: Error?
        var orientation: FTOrientation?
        var emptyTree = true
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil, orientation: orientation)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                             elements: emptyTree ? [] : [ElementInfo(ref: 1, type: "textField", identifier: "f", label: "Hour", value: nil,
                                                                     placeholder: nil, enabled: true,
                                                                     frame: FTRect(x: 1, y: 1, width: 100, height: 40), depth: 0)],
                             truncatedCount: 0)
        }
        func tap(ref: Int) async throws { if let error { throw error } }
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws { if let error { throw error } }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private let runnerBody = "the field went away while it was being cleared (the screen changed"
        + " under it — for example a web view reloaded its content). Take a fresh snapshot and try again"

    func testFieldWentAwayIsRewrittenForTheDSLAndNamesTheEmptyTree() async {
        let driver = ThrowingDriver()
        driver.error = DriverError.badResponse(status: 422, body: runnerBody)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let text = await executor.driverFailureText(for: driver.error!)
        XCTAssertFalse(text.contains("fresh snapshot"), text)
        XCTAssertFalse(text.contains("web view"), text)
        XCTAssertTrue(text.contains("0 elements"), "直後の木が空だった事実を言う: \(text)")
        driver.emptyTree = false
        let withTree = await executor.driverFailureText(for: driver.error!)
        XCTAssertFalse(withTree.contains("0 elements"), "木が空でなければ言わない: \(withTree)")
    }

    /// 対照: 他の 422 は素通し(整形の対象はこの1文だけ)
    func testOtherDriverErrorsAreUnchanged() async {
        let driver = ThrowingDriver()
        let error = DriverError.badResponse(status: 422, body: "something else")
        let text = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).driverFailureText(for: error)
        XCTAssertEqual(text, "execution error: " + error.localizedDescription)
    }

    func testSystemAlertBlockedInLandscapeAddsTheRotateRemedy() async {
        let driver = ThrowingDriver()
        let error = DriverError.systemAlertBlocked(detail: "a system alert is in front of the app")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        driver.orientation = .landscape
        let landscape = await executor.driverFailureText(for: error)
        XCTAssertTrue(landscape.contains("rotateTo(.portrait)"), landscape)
        driver.orientation = .portrait
        let portrait = await executor.driverFailureText(for: error)
        XCTAssertFalse(portrait.contains("rotateTo"), "縦向きには言わない: \(portrait)")
    }

    /// ランナーの文との一致(整形が静かに効かなくなるのを防ぐ。ランナーの文を直したらここも直す)
    func testRunnerStillSaysTheSentenceTheRewriteMatches() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains(StepExecutor.runnerFieldWentAwayPrefix), "Runner の requirePresent の文が変わった")
    }
}
