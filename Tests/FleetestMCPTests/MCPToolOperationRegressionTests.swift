// MCP の各ツールの「宛先・後始末・案内」が黙って外れる形の固定。

import XCTest
import FTCore
import FTAndroid
import FTBridgeClient
@testable import fleetest_mcp

final class MCPToolOperationRegressionTests: XCTestCase {
    private let key = MCPServer.sessionKey([:])

    private func make() -> (MCPServer, FakeDriver) {
        let driver = FakeDriver()
        return (MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in }), driver)
    }

    private func body(_ content: [[String: Any]]) -> String {
        content.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private func element(_ ref: Int, _ type: String, id: String, value: String? = nil,
                         focused: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 10, y: Double(ref) * 60, width: 200, height: 40), depth: 1, focused: focused)
    }

    private func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                         elements: elements, truncatedCount: 0)
    }

    // MARK: - ft_list_devices

    /// 読めなかった一覧を「起動していない」「無い」にしない
    func testUnreadableDeviceListsAreNotReportedAsNothing() async {
        struct Unreadable: Error {}
        var catalogs = DeviceInventory.Catalogs()
        catalogs.simulators = { throw Unreadable() }
        catalogs.physicalIOS = { throw Unreadable() }
        catalogs.androidSerials = { throw Unreadable() }
        catalogs.hasADB = { true }
        catalogs.runningAVDs = { throw Unreadable() }
        let text = await DeviceInventory.devicesText(project: "no-such-project-for-this-test", profile: nil,
                                                     platform: nil, catalogs: catalogs)
        XCTAssertTrue(text.contains("could not read the simulator list"), text)
        XCTAssertTrue(text.contains("could not read the Android device list"), text)
        XCTAssertFalse(text.contains("None found."), text)

        // adb が入っていない Mac では、OS を名指さない一覧で Android のことを言わない
        catalogs.hasADB = { false }
        for (platform, says) in [(nil, false), ("android", true)] as [(String?, Bool)] {
            let list = await DeviceInventory.devicesText(project: "no-such-project-for-this-test", profile: nil,
                                                         platform: platform, catalogs: catalogs)
            XCTAssertEqual(list.contains("could not read the Android device list"), says, list)
        }

        var failures = DeviceInventory.CatalogFailures()
        failures.simulators = true
        let row = DeviceInventory.Row(name: "iPhone", platform: "ios", identifier: nil, running: false,
                                      physical: false, registered: true, bridges: [])
        let marked = DeviceInventory.markingStateUnknown([row], failures: failures)
        XCTAssertTrue(DeviceInventory.line(marked[0]).contains("state unknown"), DeviceInventory.line(marked[0]))
    }

    func testEmulatorWithoutAnAVDNameIsNotCalledPhysical() {
        let row = DeviceInventory.androidFallbackRow(
            device: AndroidSerialResolver.Device(serial: "emulator-5554", avd: nil), model: nil)
        XCTAssertFalse(row.physical)
    }

    // MARK: - ft_batch select

    /// DSL の select と同じ: 掴めなくても失敗にせず、続きの手を実行する
    func testBatchSelectThatFindsNothingDoesNotStopTheBatch() async throws {
        let (server, driver) = make()
        let reply = body(try await server.call(tool: "ft_batch",
                                               args: ["steps": "select '#nope' waitSeconds: 0; tap '#login_btn'"]))
        XCTAssertTrue(reply.contains("not found (empty element"), reply)
        XCTAssertTrue(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
    }

    /// waitSeconds を省いた select は DSL の既定と同じだけ待つ
    func testBatchSelectWithoutWaitSecondsWaitsForTheElement() async throws {
        let (server, driver) = make()
        let empty = tree([element(1, "button", id: "other")])
        let late = tree([element(1, "button", id: "other"), element(2, "button", id: "late")])
        driver.scriptedSnapshots = [empty, empty, empty, empty, late]
        let reply = body(try await server.call(tool: "ft_batch", args: ["steps": "select '#late'"]))
        XCTAssertFalse(reply.contains("not found (empty element"), reply)
    }

    // MARK: - 環境変数

    /// このサーバがプロファイルから書いた値を run の子へ継がせない
    func testRunChildDoesNotInheritTheProfileValuesWrittenByThisServer() {
        let keys = [RunEnvironmentKeys.preActionPing, RunEnvironmentKeys.playProtectBypass]
        let launch = keys.map { RunEnvironment.restoringLaunchValues(in: [:])[$0] }
        RunEnvironment.apply(iosPreActionPing: false, enableAnimations: false, playProtectBypass: false)
        defer { RunEnvironment.apply(iosPreActionPing: true, enableAnimations: false, playProtectBypass: true) }
        let env = MCPRunJobs.childEnvironment(packageRoot: URL(fileURLWithPath: "/tmp/p"), toolRoot: nil)
        XCTAssertEqual(keys.map { env[$0] }, launch)
    }

    // MARK: - 版の確かめ

    /// Android の版は androidDriver が見る。共通の確かめが記録を消さない
    func testCommonVersionCheckKeepsTheAndroidSkewRecord() async throws {
        let (server, _) = make()
        let android: AndroidDriver
        do { android = try AndroidDriver(serial: "emulator-9999") } catch { throw XCTSkip("adb がない") }
        server.versionSkew[key] = "newer bridge accepted"
        try await server.enforceVersion(driver: android, key: key, args: [:])
        XCTAssertEqual(server.versionSkew[key], "newer bridge accepted")
    }

    // MARK: - ft_swipe

    /// 控えの後に操作していればキーボードを読み直して決める
    func testSwipeReadsTheKeyboardAgainAfterAnAction() async throws {
        let (server, driver) = make()
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        var shown = driver.snapshotResponse
        shown.keyboardShown = true
        shown.keyboardFrame = FTRect(x: 0, y: 544, width: 390, height: 300)
        driver.snapshotResponse = shown
        let reply = body(try await server.call(tool: "ft_swipe", args: ["finger": "up"]))
        XCTAssertTrue(reply.contains("keyboard"), reply)
    }

    // MARK: - ft_run_status / ft_release_device / ft_run_scenario

    private func meta(_ id: String, host: String, passed: Int, total: Int, group: String?) -> RunMetaRecord {
        var record = RunMetaRecord(runID: id, project: "Shop", profile: "smoke", host: host, trigger: "cli",
                                   startedAt: "2026-01-01T00:00:00Z", pid: 1)
        record.runGroup = group
        record.passed = passed
        record.failed = total - passed
        record.total = total
        return record
    }

    func testRunStatusSumsTheRunsOfEveryMachine() {
        let found = (meta: meta("a", host: "one", passed: 2, total: 3, group: "g"), dir: URL(fileURLWithPath: "/r/a"))
        let other = (meta: meta("b", host: "two", passed: 1, total: 1, group: "g"), dir: URL(fileURLWithPath: "/r/b"))
        let stray = (meta: meta("c", host: "two", passed: 9, total: 9, group: "h"), dir: URL(fileURLWithPath: "/r/c"))
        let group = MCPRunJobs.groupRuns([stray, other, found], of: found, pid: 99)
        XCTAssertEqual(group.map(\.meta.runID), ["b"])
        var input = MCPRunStatusInput(pid: 99, state: .exited(0), elapsedSeconds: 1, project: "Shop",
                                      profile: "smoke", logPath: "/l", logTail: [], progress: nil,
                                      meta: found.meta, runDirPath: "/r/a", failedScenarios: [])
        input.otherRuns = group.map { ($0.meta, $0.dir.path) }
        let text = MCPRunJobs.statusText(input)
        XCTAssertTrue(text.contains("3 passed / 1 failed / 4 total"), text)
        XCTAssertTrue(text.contains("Results: /r/b"), text)
    }

    /// ft_run_scenario で印を置いたデバイスは、宛先を省いた解放で手放せる
    func testReleaseWithoutATargetReleasesTheDevicesUsedByRunScenario() async throws {
        let (server, _) = make()
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("release-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        server.deviceLeaseStateDir = dir
        let me = ProcessInfo.processInfo.processIdentifier
        MCPDeviceLease.write(stateDir: dir, key: "UDID-S", pid: me)
        server.scenarioLeaseKeys["UDID-S"] = .init(platform: "ios", profile: "smoke", project: "zz-shop")
        for other in [["profile": "elsewhere"], ["platform": "android"]] {
            _ = try await server.call(tool: "ft_release_device", args: other)
            XCTAssertTrue(FileManager.default.fileExists(
                atPath: MCPDeviceLease.leaseURL(stateDir: dir, key: "UDID-S", pid: me).path), "\(other)")
        }
        _ = try await server.call(tool: "ft_release_device", args: [:])
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: MCPDeviceLease.leaseURL(stateDir: dir, key: "UDID-S", pid: me).path))
        MCPDeviceLease.write(stateDir: dir, key: "UDID-S", pid: me)
        server.scenarioLeaseKeys["UDID-S"] = .init(platform: "ios", profile: "smoke", project: "zz-shop")
        _ = try await server.call(tool: "ft_release_device", args: ["profile": "smoke", "project": "zz-other"])
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: MCPDeviceLease.leaseURL(stateDir: dir, key: "UDID-S", pid: me).path), "別のプロジェクトの同じ名前")
        _ = try await server.call(tool: "ft_release_device", args: ["profile": "smoke", "project": "zz-shop"])
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: MCPDeviceLease.leaseURL(stateDir: dir, key: "UDID-S", pid: me).path), "選んだプロファイルの名指し")
    }

    /// FM の常駐プロセスはデバイスが要るため、配線の順をソースで固定する
    func testRunScenarioStartsTheFMServeProcessBeforeTheRun() throws {
        let source = try source("Sources/fleetest-mcp/MCPServer+ScenarioTools.swift")
        let serve = try XCTUnwrap(source.range(of: "FMServeHost.ensureRunning"))
        let prepare = try XCTUnwrap(source.range(of: "ScenarioHost.prepareOCRModelForScenarioRun"))
        XCTAssertLessThan(serve.lowerBound, prepare.lowerBound)
    }

    // MARK: - ft_scroll_to

    /// 「届いた」後の2つの断りも、画面を動かした事実を残す(起こすには探索中に画面が変わる台本が要るので配線を数える)
    func testEveryRefusalOfScrollToRecordsThatItMovedTheScreen() throws {
        let source = try source("Sources/fleetest-mcp/MCPServer+ScrollTools.swift")
        XCTAssertEqual(source.components(separatedBy: "recordScrollThatMovedScreen(selectorText, ").count - 1, 3)
    }

    // MARK: - ft_terminate / ft_install

    /// ランナーの terminate は名前を取らない。別のアプリを向いていれば送らない
    func testTerminateSendsNothingWhenTheRunnerIsAttachedElsewhere() async throws {
        let (server, driver) = make()
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        driver.statusResponse.sessionBundleID = "com.apple.springboard"
        do {
            _ = try await server.call(tool: "ft_terminate", args: [:])
            XCTFail("断るはず")
        } catch {
            XCTAssertTrue("\(error)".contains("nothing was sent"), "\(error)")
        }
        XCTAssertFalse(driver.calls.contains("terminate"), "\(driver.calls)")
    }

    func testInstallingAnotherPackageDoesNotClaimItStoppedTheLaunchedApp() async throws {
        let (server, _) = make()
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        let app = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("other-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app) }
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.example.other"], format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Info.plist"))
        _ = try await server.call(tool: "ft_install", args: ["packagePath": app.path])
        XCTAssertNil(server.toolStoppedBundleIDs[key])
        // ID が読めないパッケージは、止めたかもしれないので印を置く
        _ = try await server.call(tool: "ft_install", args: ["packagePath": "/tmp/no-such-other.app"])
        XCTAssertEqual(server.toolStoppedBundleIDs[key], "ft_install")
    }

    // MARK: - maxElements

    /// ft_snapshot で上げた上限は、後の操作の読み直しにも効く
    func testARaisedElementLimitAppliesToTheRereadOfALaterAction() async throws {
        let (server, driver) = make()
        _ = try await server.call(tool: "ft_snapshot", args: ["maxElements": 300])
        let before = driver.elementLimits.count
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        XCTAssertTrue(driver.elementLimits.dropFirst(before).contains(300), "\(driver.elementLimits)")

        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let after = driver.elementLimits.count
        _ = try await server.call(tool: "ft_tap", args: ["ref": server.lastSnapshots[key]?.elements.first?.ref ?? 1])
        XCTAssertFalse(driver.elementLimits.dropFirst(after).contains(300), "\(driver.elementLimits)")
    }

    // MARK: - 改行入りの入力の注記

    func testNewlineInputIsNotWarnedWhereverFocusEndedUp() async {
        let same = tree([element(1, "textField", id: "q", value: "abc", focused: true)])
        let kept = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "abc\n", snapshot: same)
        XCTAssertFalse(kept.contains("warning"), kept)
        XCTAssertTrue(kept.contains("which now reads"), kept)

        let moved = tree([element(2, "textField", id: "next", value: "zz", focused: true)])
        let typed = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "abc\n", snapshot: moved)
        XCTAssertFalse(typed.contains("warning"), typed)
        XCTAssertTrue(typed.contains("was not checked"), typed)
        let replaced = MCPServer.replaceVerificationNote(target: nil, expected: "abc\n", fresh: moved)
        XCTAssertFalse(replaced.contains("warning"), replaced)
        XCTAssertTrue(replaced.contains("was not checked"), replaced)
    }

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }
}
