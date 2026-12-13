import XCTest
import FTCore
@testable import fleetest_mcp

/// ft_draft_scenario `source: "live"`。操作記録は一時ディレクトリへ置く(本物の .fleetest へ書かない)
final class LiveOperationLogSourceTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("live-oplog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func server() -> MCPServer {
        let fake = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        server.liveOperationLogDirectoryOverride = directory
        return server
    }

    private func line(_ device: String, label: String, ok: Bool = true, error: String? = nil, app: String? = "com.example.app",
                      step: [String: Any]?) -> String {
        let object: [String: Any] = ["device": device, "platform": device.hasPrefix("ios") ? "ios" : "android",
                                     "at": "2026-12-12T00:00:00Z", "label": label, "ok": ok,
                                     "error": error ?? NSNull(), "app": app ?? NSNull(), "step": step ?? NSNull()]
        let data = try! JSONSerialization.data(withJSONObject: object)
        return String(data: data, encoding: .utf8)!
    }

    private func write(_ name: String, _ lines: [String]) throws {
        try (lines.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private func draft(_ server: MCPServer, _ args: [String: Any] = [:]) async throws -> String {
        try await server.call(tool: "ft_draft_scenario",
                              args: args.merging(["source": "live", "commentLanguage": "en"]) { given, _ in given })
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    func testDraftFromSampleLog() async throws {
        let d = "ios:UDID-1"
        try write("ios-UDID-1.ndjson", [
            line(d, label: "Restart app", step: ["action": "restartApp", "text": "com.example.app"]),
            line(d, label: "Tap #login", step: ["action": "tap", "locator": ["id": "login"]]),
            line(d, label: "Tap #broken", ok: false, error: "element not found", step: ["action": "tap", "locator": ["id": "broken"]]),
            line(d, label: "Type", step: ["action": "type", "text": "", "note": LiveOperationDSL_secureNote]),
            "not json at all",
            line(d, label: "Unknown op", step: nil),
        ])
        let text = try await draft(server())
        XCTAssertTrue(text.contains("1 unreadable line(s)"), text)
        XCTAssertTrue(text.contains("com.example.app"), text)
        XCTAssertTrue(text.contains("tap(\"#login\")"), text)
        XCTAssertTrue(text.contains("TODO: this step FAILED"), text)
        XCTAssertFalse(text.contains("tap(\"#broken\")"), text)
        XCTAssertTrue(text.contains(LiveOperationDSL_secureNote), text)
        XCTAssertTrue(text.contains("TODO: no stable selector"), text)
        XCTAssertTrue(text.contains("fleetest live control"), text)
        XCTAssertFalse(text.contains("launched the app again"), "最初の restartApp は condition の launchApp() になる: \(text)")
    }

    func testSecondRestartBecomesTodoWithAll() async throws {
        let d = "android:emu-1"
        try write("android-emu-1.ndjson", [
            line(d, label: "Restart app", step: ["action": "restartApp", "text": "com.example.app"]),
            line(d, label: "Tap #a", step: ["action": "tap", "locator": ["id": "a"]]),
            line(d, label: "Restart app", step: ["action": "restartApp", "text": "com.example.app"]),
            line(d, label: "Tap #b", step: ["action": "tap", "locator": ["id": "b"]]),
        ])
        let all = try await draft(server(), ["all": true])
        XCTAssertTrue(all.contains("launched the app again"), all)
        let recent = try await draft(server())
        XCTAssertFalse(recent.contains("tap(\"#a\")"), recent)
    }

    func testPicksMostRecentFileAndNamesOthers() async throws {
        try write("ios-OLD.ndjson", [line("ios:OLD", label: "Tap #x", step: ["action": "tap", "locator": ["id": "x"]])])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)],
                                              ofItemAtPath: directory.appendingPathComponent("ios-OLD.ndjson").path)
        try write("android-NEW.ndjson", [line("android:NEW", label: "Tap #y", step: ["action": "tap", "locator": ["id": "y"]])])
        let text = try await draft(server())
        XCTAssertTrue(text.contains("device android:NEW"), text)
        XCTAssertTrue(text.contains("ios:OLD"), text)
        let chosen = try await draft(server(), ["device": "OLD"])
        XCTAssertTrue(chosen.contains("tap(\"#x\")"), chosen)
    }

    /// 素の id は丸ごと一致だけ(末尾一致だと `5554` が `emulator-5554` に当たる)
    func testBareIdMatchesOnlyTheWholeId() async throws {
        try write("android-emulator-5554.ndjson", [line("android:emulator-5554", label: "Tap #y", step: ["action": "tap", "locator": ["id": "y"]])])
        let partial = try await draft(server(), ["device": "5554"])
        XCTAssertTrue(partial.contains("No live-control operation log for device \"5554\""), partial)
        let whole = try await draft(server(), ["device": "emulator-5554"])
        XCTAssertTrue(whole.contains("tap(\"#y\")"), whole)
    }

    /// 素の id で他の機械のデバイス(`<id>_<機械>`)も選べる。手元に同じ id があれば手元が先
    func testBareIdFallsBackToAnotherMachinesDevice() async throws {
        try write("android-emulator-5556_M1Ultra.ndjson", [line("android:emulator-5556@M1Ultra", label: "Tap #r", step: ["action": "tap", "locator": ["id": "r"]])])
        let remote = try await draft(server(), ["device": "emulator-5556"])
        XCTAssertTrue(remote.contains("tap(\"#r\")"), remote)
        let keyed = try await draft(server(), ["device": "android:emulator-5556@M1Ultra"])
        XCTAssertTrue(keyed.contains("tap(\"#r\")"), keyed)
    }

    /// 失敗した step なしの行(失敗した再起動)は「セレクタが決まらない手」にせず、後の再起動を condition の launchApp() に写す
    func testFailedRowWithoutStepDoesNotBlockTheLaterRestart() async throws {
        let d = "ios:UDID-3"
        try write("ios-UDID-3.ndjson", [
            line(d, label: "Restart app", ok: false, error: "not in front", step: nil),
            line(d, label: "Restart app", step: ["action": "restartApp", "text": "com.example.app"]),
            line(d, label: "Tap #login", step: ["action": "tap", "locator": ["id": "login"]]),
        ])
        let text = try await draft(server(), ["all": true])
        XCTAssertFalse(text.contains("no stable selector"), text)
        XCTAssertTrue(text.contains("TODO: this operation FAILED during the live operation (Restart app: not in front)"), text)
        XCTAssertTrue(text.contains("launchApp()"), text)
        XCTAssertFalse(text.contains("launched the app again"), text)
    }

    /// 再起動の無い記録は対象アプリを最後の手のアプリから採る・前面のアプリが変わっても「複数のアプリを起動した」と言わない
    func testTargetIsTheLastAppWithoutRestartAndNoLaunchWarning() async throws {
        let d = "ios:UDID-4"
        try write("ios-UDID-4.ndjson", [
            line(d, label: "Tap #a", app: "com.example.first", step: ["action": "tap", "locator": ["id": "a"]]),
            line(d, label: "Tap #b", app: "com.example.second", step: ["action": "tap", "locator": ["id": "b"]]),
        ])
        let text = try await draft(server())
        XCTAssertTrue(text.contains("Draft for com.example.second"), text)
        XCTAssertFalse(text.contains("different apps"), text)
    }

    /// 失敗した step ありの行の TODO も、step なしの失敗行と同じ「live operation」の言い方(探索中と言わない)
    func testFailedStepTodoSaysLiveOperationNotExploration() async throws {
        let d = "ios:UDID-5"
        try write("ios-UDID-5.ndjson", [
            line(d, label: "Tap #broken", ok: false, error: "element not found", step: ["action": "tap", "locator": ["id": "broken"]]),
        ])
        let text = try await draft(server())
        XCTAssertTrue(text.contains("this step FAILED during the live operation (Tap #broken: element not found)"), text)
        XCTAssertFalse(text.contains("during the exploration"), text)
    }

    /// 他の機械のデバイスの綴りは一覧・案内でも `@<機械>`(ファイル名の `_<機械>` を出さない)
    func testOtherMachineDeviceIsListedWithAtSpelling() async throws {
        try write("android-emulator-5556.ndjson", [line("android:emulator-5556", label: "Tap #a", step: ["action": "tap", "locator": ["id": "a"]])])
        try write("android-emulator-5556_M1Ultra.ndjson", [line("android:emulator-5556@M1Ultra", label: "Tap #b", step: ["action": "tap", "locator": ["id": "b"]])])
        let missing = try await draft(server(), ["device": "ios:nope"])
        XCTAssertTrue(missing.contains("android:emulator-5556@M1Ultra"), missing)
        XCTAssertFalse(missing.contains("emulator-5556_M1Ultra"), missing)
    }

    func testNoLogExplainsHowToCreateIt() async throws {
        let text = try await draft(server())
        XCTAssertTrue(text.contains("live control"), text)
        XCTAssertTrue(text.contains("deletes it"), text)
    }

    func testStemSanitizing() {
        XCTAssertEqual(LiveOperationLogSource.stem(forKey: "android:192.168.0.2:5555"), "android-192.168.0.2_5555")
        XCTAssertNil(LiveOperationLogSource.stem(forKey: "UDID"))
        // 他の機械のデバイスの鍵(拡張の liveOplogDeviceKey が `@<機械>` を付ける)も同じ置換でファイル名になる
        XCTAssertEqual(LiveOperationLogSource.stem(forKey: "android:emulator-5554@M1Ultra"), "android-emulator-5554_M1Ultra")
    }

    func testSourceEnumIsRefusedAtTheDoor() {
        XCTAssertNotNil(MCPServer.enumValueRefusal(tool: "ft_draft_scenario", args: ["source": "bogus"]))
        XCTAssertNil(MCPServer.enumValueRefusal(tool: "ft_draft_scenario", args: ["source": "live"]))
    }
}

private let LiveOperationDSL_secureNote = "TODO: the typed value is not recorded (it may be a password) — fill it in"
