import XCTest
@testable import FTCore

/// Simulator のレーンで devicectl の注入起動を通すときの環境変数(JSON)の検めと、検めた dylib の実体パスへの固定。
/// 検めないと Mac 上の任意の dylib を Simulator のアプリへ注入できる
final class DevicectlSimulatorLanePolicyTests: XCTestCase {
    private var base: URL!
    private var tool: String { base.appendingPathComponent("tool").path }
    private var writable: String { ScenarioSandbox.canonicalPath(base.appendingPathComponent("writable").path) }

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("ft-dcsim-\(UUID().uuidString)")
        for sub in ["tool/InAppBridge/build", "writable"] {
            try FileManager.default.createDirectory(at: base.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: base) }

    private func context(physical: Bool) -> SimctlPolicy.Context {
        SimctlPolicy.Context(udid: "SIM-1", deviceName: nil, physical: physical, toolRoots: [tool], childWritableRoots: [writable])
    }

    private func json(_ object: [String: String]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
    }

    private func launch(_ env: String, device: String = "SIM-1") -> [String] {
        ["xcrun", "devicectl", "device", "process", "launch", "--device", device,
         "--terminate-existing", "--environment-variables", env, "com.example.app", "-q"]
    }

    private var allowedEnvironment: [String: String] {
        ["DYLD_INSERT_LIBRARIES": tool + "/InAppBridge/build/libFTInAppBridge.dylib",
         ProcessEnvironmentKey.port: "8123", ProcessEnvironmentKey.ownerRepo: tool, ProcessEnvironmentKey.webViewDOM: "0"]
    }

    func testSimulatorLaneAcceptsTheToolsBridgeLibraryAndAllowedKeys() {
        XCTAssertNil(BrokerPolicy.check(launch(json(allowedEnvironment)), context: context(physical: false)))
    }

    func testSimulatorLaneRefusesALibraryTheChildCanWrite() {
        var env = allowedEnvironment
        env["DYLD_INSERT_LIBRARIES"] = writable + "/evil.dylib"
        XCTAssertNotNil(BrokerPolicy.check(launch(json(env)), context: context(physical: false)))
    }

    func testSimulatorLaneRefusesKeysOutsideTheAllowedSet() {
        var env = allowedEnvironment
        env["DYLD_LIBRARY_PATH"] = "/tmp"
        XCTAssertNotNil(BrokerPolicy.check(launch(json(env)), context: context(physical: false)))
    }

    func testSimulatorLaneRefusesAnUnreadableEnvironment() {
        XCTAssertNotNil(BrokerPolicy.check(launch("not json"), context: context(physical: false)))
        XCTAssertNotNil(BrokerPolicy.check(launch("{\"A\":1}"), context: context(physical: false)))
        XCTAssertNotNil(BrokerPolicy.check(launch("[]"), context: context(physical: false)))
    }

    /// 実機のレーンの扱いは従来どおり(注入先はデバイスの中の dylib なので中身は問わない)
    func testPhysicalLaneIsUnchanged() {
        var env = allowedEnvironment
        env["DYLD_INSERT_LIBRARIES"] = "/private/var/mobile/Containers/Data/Application/X/tmp/libFTInAppBridge.dylib"
        XCTAssertNil(BrokerPolicy.check(launch(json(env)), context: context(physical: true)))
    }

    func testInfoAppsByBundleIDShape() {
        let ok = ["xcrun", "devicectl", "device", "info", "apps", "--device", "SIM-1", "-q", "--include-all-apps",
                  "--bundle-id", "com.example.app", "--json-output", "-"]
        XCTAssertNil(BrokerPolicy.check(ok, context: context(physical: false)))
        var other = ok; other[6] = "SIM-2"
        XCTAssertNotNil(BrokerPolicy.check(other, context: context(physical: false)))
        var badBundle = ok; badBundle[10] = "--filter"
        XCTAssertNotNil(BrokerPolicy.check(badBundle, context: context(physical: false)))
        var toFile = ok; toFile[12] = writable + "/out.json"
        XCTAssertNotNil(BrokerPolicy.check(toFile, context: context(physical: false)))
    }

    /// 環境変数なしの起動は許可表に無い(FastLaunchDriver は simctl のまま。子が devicectl で注入なしの起動を撃つ経路は無い)
    func testLaunchWithoutEnvironmentIsRefused() {
        let shape = ["xcrun", "devicectl", "device", "process", "launch", "--device", "SIM-1",
                     "--terminate-existing", "com.example.app", "-q"]
        XCTAssertNotNil(BrokerPolicy.check(shape, context: context(physical: false)))
    }

    /// 検めた後に実行する引数が、実体パスへ固定されていること(判定と実行の間の差し替えを許さない)
    func testPinnedRewritesTheInjectedLibraryToItsRealPath() throws {
        let fm = FileManager.default
        let realDir = base.appendingPathComponent("tool/InAppBridge/build").path
        try fm.createSymbolicLink(atPath: base.appendingPathComponent("link").path, withDestinationPath: realDir)
        var env = allowedEnvironment
        env["DYLD_INSERT_LIBRARIES"] = base.appendingPathComponent("link").path + "/lib.dylib"
        let argv = launch(json(env))
        let pinned = BrokerPolicy.pinned(argv, outputDirectory: "/out", physical: false).argv
        let rewritten = try XCTUnwrap(DevicectlPolicy.launchEnvironmentObject(pinned[pinned.count - 3]))
        XCTAssertEqual(rewritten["DYLD_INSERT_LIBRARIES"], ScenarioSandbox.canonicalPath(realDir) + "/lib.dylib")
        XCTAssertEqual(rewritten[ProcessEnvironmentKey.port], "8123")
        // 実機のレーンは触らない
        XCTAssertEqual(BrokerPolicy.pinned(argv, outputDirectory: "/out", physical: true).argv, argv)
    }
}
