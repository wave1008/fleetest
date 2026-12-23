// 3つの言い分け: 消灯中の systemui の木にシェードの案内を出さない・起動し直した後の手を前の起動の木と比べない・
// 消去の途中でアプリが終わった失敗はそう言う。

import XCTest
import FTBridgeClient
@testable import FTCore
@testable import fleetest_mcp

final class MCPScreenOffStaleTreeExitedAppTests: XCTestCase {

    private var driver: FakeDriver!

    override func setUp() {
        super.setUp()
        driver = FakeDriver()
    }

    private func makeServer(_ wrapped: AppDriver? = nil) -> MCPServer {
        let target: AppDriver = wrapped ?? driver
        return MCPServer(write: { _ in }, makeDriver: { _ in target }, recordSnapshot: { _, _, _ in })
    }

    private func body(_ content: [[String: Any]]) -> String {
        content.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    // MARK: - 消灯

    private static let shadeAdvice = "ft_navigate back closes the shade"

    private func systemUITree(_ ids: [String]) -> SnapshotResponse {
        SnapshotResponse(
            sessionBundleID: SystemUITreeKind.systemUIPackage,
            screen: FTRect(x: 0, y: 0, width: 1080, height: 2220),
            elements: ids.enumerated().map { index, id in
                ElementInfo(ref: index + 1, type: "View", identifier: "com.android.systemui:id/\(id)", label: nil,
                            value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: Double(index) * 100, width: 1080, height: 90), depth: 1)
            },
            truncatedCount: 0)
    }

    private func snapshotOfSystemUI(awake: Bool?, ids: [String] = ["notification_panel", "quick_settings_container"],
                                    checks: LockedValue<[String]>) async throws -> String {
        let server = makeServer()
        let key = MCPServer.sessionKey([:])
        driver.answers = .android
        driver.keyguardShowingAnswer = false
        driver.snapshotResponse = systemUITree(ids)
        server.launchedBundleIDs[key] = "com.example.app"
        server.connectedAndroidSerials[key] = "SERIAL"
        server.androidScreenCheck = { serial in
            checks.withLock { $0.append(serial) }
            return awake
        }
        return body(try await server.call(tool: "ft_snapshot", args: ["waitFor": "#no_such", "waitSeconds": 0.2]))
    }

    func testNoShadeAdviceWhileTheScreenIsOff() async throws {
        let checks = LockedValue<[String]>([])
        let text = try await snapshotOfSystemUI(awake: false, checks: checks)
        XCTAssertTrue(text.contains("the device screen went dark or is locked"), text)
        XCTAssertFalse(text.contains(Self.shadeAdvice), text)
        XCTAssertEqual(checks.value.first, "SERIAL")
    }

    func testShadeAdviceStaysWhileTheScreenIsOnOrUnreadable() async throws {
        for awake in [true, nil] as [Bool?] {
            let text = try await snapshotOfSystemUI(awake: awake, checks: LockedValue([]))
            XCTAssertTrue(text.contains(Self.shadeAdvice), "\(String(describing: awake)): \(text)")
        }
    }

    func testScreenIsCheckedOnlyWhenTheShadeIsSuspected() async throws {
        let checks = LockedValue<[String]>([])
        _ = try await snapshotOfSystemUI(awake: false, ids: ["keyguard_pin_view"], checks: checks)
        XCTAssertEqual(checks.value, [], "ロック画面と分かる木")
        driver.snapshotResponse = FakeDriver().snapshotResponse
        let server = makeServer()
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.example.app"
        server.connectedAndroidSerials[MCPServer.sessionKey([:])] = "SERIAL"
        server.androidScreenCheck = { serial in checks.withLock { $0.append(serial) }; return false }
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        XCTAssertEqual(checks.value, [], "アプリの木")
    }

    /// 木を読まずにシェードを疑う経路(status・ref なしの操作)もロックの事実は `lockedFact` を通す
    func testEveryKeyguardAnswerInMCPGoesThroughLockedFact() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest-mcp")
        var probes = 0
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            let source = try String(contentsOf: file, encoding: .utf8)
            let all = source.components(separatedBy: "ForegroundState.keyguardProbe(").count - 1
            let wrapped = source.components(separatedBy: "lockedFact(keyguard: await ForegroundState.keyguardProbe(").count - 1
            XCTAssertEqual(all, wrapped, file.lastPathComponent)
            probes += all
        }
        XCTAssertGreaterThanOrEqual(probes, 4)
    }

    // MARK: - 起動し直しの前の木

    private func openURLAfter(_ between: [(String, [String: Any])]) async throws -> String {
        let server = makeServer()
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        for (tool, args) in between { _ = try await server.call(tool: tool, args: args) }
        return body(try await server.call(tool: "ft_open_url", args: [
            "url": "app://x", "snapshotAfter": true, "waitFor": "#login_btn", "waitSeconds": 0.2]))
    }

    func testWaitForIsNotComparedWithTheTreeOfThePreviousLaunch() async throws {
        let same = try await openURLAfter([])
        XCTAssertTrue(same.contains("before the action"), same)
        let relaunched = try await openURLAfter([("ft_launch", ["bundleId": "com.example.app"])])
        XCTAssertFalse(relaunched.contains("before the action"), relaunched)
    }

    func testLifecycleToolsDropTheTreeBeforeTheAction() async throws {
        let calls: [(String, [String: Any])] = [
            ("ft_launch", ["bundleId": "com.example.app"]),
            ("ft_terminate", ["bundleId": "com.example.app"]),
            ("ft_clear_app_data", ["bundleId": "com.example.app"]),
            ("ft_install", ["packagePath": "/tmp/app.apk"]),
        ]
        for (tool, args) in calls {
            let server = makeServer()
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            XCTAssertNotNil(server.beforeActionTree([:]))
            _ = try await server.call(tool: tool, args: args)
            XCTAssertNil(server.beforeActionTree([:]), tool)
            _ = try await server.call(tool: "ft_snapshot", args: [:])
            XCTAssertNotNil(server.beforeActionTree([:]), "\(tool): 読み直した後はその木")
        }
    }

    // MARK: - 消去の途中でアプリが終わった

    private func clearFailure(tool: String, args: [String: Any], running: Bool?) async throws -> String {
        driver = FakeDriver()
        driver.clearInputError = DriverError.badResponse(
            status: 422, body: FieldClearRefusal.fieldWentAwayPrefix + " (the screen changed under it)")
        let server = makeServer(SessionRecoveryDriver(base: driver, appIsRunning: { _ in running },
                                                      openURLAttachWaitSeconds: nil))
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        do {
            _ = try await server.call(tool: tool, args: args)
            XCTFail("\(tool) は失敗するはず")
            return ""
        } catch {
            return error.localizedDescription
        }
    }

    func testClearFailureNamesTheExitedApp() async throws {
        for (tool, args) in [("ft_type", ["text": "abc"]), ("ft_clear_input", [:])] as [(String, [String: Any])] {
            let gone = try await clearFailure(tool: tool, args: args, running: false)
            XCTAssertTrue(gone.contains("com.example.app is not running"), "\(tool): \(gone)")
            XCTAssertFalse(gone.contains(FieldClearRefusal.fieldWentAwayPrefix), "\(tool): \(gone)")
            for running in [true, nil] as [Bool?] {
                let other = try await clearFailure(tool: tool, args: args, running: running)
                XCTAssertTrue(other.contains(FieldClearRefusal.fieldWentAwayPrefix), "\(tool): \(other)")
            }
        }
    }
}
