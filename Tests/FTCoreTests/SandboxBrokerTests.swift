// `SimctlPolicy` は「親が子の代わりに実行してよい simctl の形」の唯一の定義元。ここが緩むと、
// サンドボックスの中のシナリオが Simulator(= 枠の外)で任意のコマンドを起こせる。

import XCTest
@testable import FTCore

final class SimctlPolicyTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ft-broker-\(UUID().uuidString)", isDirectory: true)
        for sub in ["tool/InAppBridge/build", "writable/apps/Evil.app", "apps/Good.app"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        try Data().write(to: root.appendingPathComponent("tool/InAppBridge/build/libFTInAppBridge.dylib"))
        try Data().write(to: root.appendingPathComponent("writable/evil.dylib"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func path(_ sub: String) -> String { root.appendingPathComponent(sub).path }

    private var context: SimctlPolicy.Context {
        SimctlPolicy.Context(
            udid: "UDID-1", deviceName: "iPhone A", physical: false, toolRoots: [path("tool")],
            childWritableRoots: [ScenarioSandbox.canonicalPath(path("writable"))],
            childWritablePattern: "^/nonexistent-ft/Devices/[^/]+/data/")
    }

    private func refusal(_ argv: [String], context: SimctlPolicy.Context? = nil) -> String? {
        SimctlPolicy.check(argv, context: context ?? self.context)?.reason
    }

    private func simctl(_ arguments: String...) -> [String] { ["xcrun", "simctl"] + arguments }

    /// 同じ場所の別の綴り(Data ボリュームの別名・`/.nofollow`)と、まだ無いパスでは、書ける場所からの install を通せない
    func testAliasesAndMissingPathsCannotInstallFromAWritablePlace() throws {
        let fm = FileManager.default
        let evil = ScenarioSandbox.canonicalPath(path("writable")) + "/Evil.app"
        try fm.createDirectory(atPath: evil, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: path("apps/Good.app"), withIntermediateDirectories: true)
        func resolved(_ app: String) throws -> String? {
            try BrokerPolicy.resolvedForExecution(simctl("install", "UDID-1", app), context: context).get().last
        }
        XCTAssertEqual(try resolved(path("apps/Good.app")), ScenarioSandbox.canonicalPath(path("apps/Good.app")))
        for alias in ["/System/Volumes/Data" + evil, "/.nofollow" + evil, "/.resolve/0" + evil] {
            XCTAssertThrowsError(try resolved(alias), alias)
        }
        // 書けない場所の symlink の先(子が書ける場所)がまだ無い = 後から作れる
        try fm.createSymbolicLink(atPath: path("apps/later"), withDestinationPath: ScenarioSandbox.canonicalPath(path("writable")) + "/x")
        XCTAssertThrowsError(try resolved(path("apps/later/App.app")))
    }

    /// 固定した引数列にも方針を掛け直す(書けない場所でも、認めた置き場の外のライブラリは注入しない)
    func testThePinnedArgumentsAreCheckedAgainstThePolicyAgain() throws {
        let launch = simctl("launch", "UDID-1", "com.example.app")
        let argv = ["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=" + path("tool/InAppBridge/build/libFTInAppBridge.dylib")] + launch
        XCTAssertNoThrow(try BrokerPolicy.resolvedForExecution(argv, context: context).get())
        XCTAssertThrowsError(try BrokerPolicy.resolvedForExecution(argv, context: context) { _, _ in
            ["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=/bin/ls"] + launch
        }.get())
    }

    /// 固定した後の再検査は容器を文字列のまま比べる(実体へ辿ると、向きを変えられる symlink が通る)
    func testTheLiteralDomainCheckDoesNotFollowLinks() throws {
        let home = ScenarioSandbox.canonicalPath(root.path) + "/home"
        let container = home + "/Library/Developer/CoreSimulator/Devices/UDID-1/data/Containers/Data/Application/ABC-1"
        try FileManager.default.createDirectory(atPath: container + "/Library/Preferences", withIntermediateDirectories: true)
        let link = path("writable/link")
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: container)
        let domain = "/Library/Preferences/com.example.app"
        XCTAssertNil(SimctlPolicy.preferencesDomain(link + domain, context: context, home: home))
        XCTAssertNotNil(SimctlPolicy.preferencesDomain(link + domain, context: context, literally: true, home: home))
        XCTAssertNil(SimctlPolicy.preferencesDomain(container + domain, context: context, literally: true, home: home))
    }

    /// **レーンの UDID が分からなければ、デバイスを名指しする simctl は断る**(素通しすると別のレーンの Simulator へ
    /// install / uninstall / terminate を撃てた)。デバイスを名指ししない list は従来どおり通す
    func testDeviceTargetedCommandsAreRefusedWhenTheLanesUDIDIsUnknown() {
        var unknown = context
        unknown.udid = nil
        XCTAssertNotNil(refusal(simctl("terminate", "UDID-2", "com.example.app"), context: unknown))
        XCTAssertNotNil(refusal(simctl("uninstall", "UDID-1", "com.example.app"), context: unknown))
        XCTAssertNil(refusal(simctl("list", "devices", "-j"), context: unknown))
        XCTAssertNil(refusal(simctl("terminate", "UDID-1", "com.example.app")))
    }

    func testTheShapesTheDriversUseAreAllowed() {
        let bridge = path("tool/InAppBridge/build/libFTInAppBridge.dylib")
        let allowed: [[String]] = [
            simctl("list", "devices", "-j"),
            simctl("list", "-j", "devicetypes", "devices"),
            simctl("listapps", "UDID-1"),
            simctl("bootstatus", "UDID-1", "-b"),
            simctl("terminate", "UDID-1", "com.example.app"),
            simctl("uninstall", "UDID-1", "com.example.app"),
            simctl("get_app_container", "UDID-1", "com.example.app"),
            simctl("get_app_container", "UDID-1", "com.example.app", "data"),
            simctl("get_app_container", "iPhone A", "com.example.app", "app"),
            simctl("privacy", "UDID-1", "reset", "all", "com.example.app"),
            simctl("openurl", "UDID-1", "myapp://x?y=1"),
            simctl("install", "UDID-1", path("apps/Good.app")),
            simctl("launch", "--terminate-running-process", "UDID-1", "com.example.app"),
            simctl("launch", "UDID-1", "com.example.app"),
            simctl("spawn", "UDID-1", "launchctl", "list"),
            simctl("spawn", "UDID-1", "defaults", "delete", Self.containers("UDID-1") + "/Data/Application/ABC-1/Library/Preferences/com.example.app"),
            simctl("spawn", "UDID-1", "defaults", "delete", Self.containers("UDID-1") + "/Data/Application/ABC-1/Library/Preferences/Some SDK"),
            simctl("spawn", "UDID-1", "defaults", "delete", Self.containers("UDID-1") + "/Data/Application/ABC-1/Library/Preferences/ByHost/com.example.app.ABCD"),
            ["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=\(bridge)", "SIMCTL_CHILD_FT_PORT=8135",
             "SIMCTL_CHILD_FT_OWNER_REPO=/x", "SIMCTL_CHILD_FT_WEBVIEW_DOM=0"]
                + simctl("launch", "--terminate-running-process", "UDID-1", "com.example.app"),
        ]
        for argv in allowed {
            XCTAssertNil(refusal(argv), argv.joined(separator: " "))
        }
    }

    private static func containers(_ udid: String) -> String {
        FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Developer/CoreSimulator/Devices/\(udid)/data/Containers"
    }

    /// cfprefsd の起こし直しは通さない(SpringBoard の外観の部品が壊れ、setAppearance がアプリへ届かなくなる = 外観が届かない件 = docs/verification/resolved.md)
    func testRestartingCfprefsdIsRefused() {
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "launchctl", "kickstart", "-k", "system/com.apple.cfprefsd.xpc.daemon")))
    }

    /// `defaults delete` はレーンの Simulator のアプリのコンテナの設定のドメインだけ
    func testDefaultsDeleteIsOnlyForThisLanesAppContainerPreferences() {
        let mine = Self.containers("UDID-1")
        for path in [
            Self.containers("UDID-2") + "/Data/Application/ABC-1/Library/Preferences/com.example.app",   // 別の Simulator
            mine + "/Data/Application/ABC-1/Library/Preferences/../../../../../x/Library/Preferences/com.example.app",
            mine + "/Data/Application/Library/Preferences/com.example.app",                             // 容器の名前が無い
            mine + "/Data/Application/ABC-1/sub/Library/Preferences/com.example.app",                   // 容器の中の深い所
            mine + "/Bundle/Application/ABC-1/Library/Preferences/com.example.app",                     // アプリの本体の側
            mine + "/Data/Application/ABC-1/Library/Caches/com.example.app",                            // 設定の置き場でない
            mine + "/Data/Application/ABC-1/Library/Preferences/a\nb",                                // 制御文字
            mine + "/Data/Application/ABC-1/Library/Preferences/Other/com.example.app",                // ByHost 以外の下の階層
            mine + "/Shared/AppGroup/G-1/Library/Preferences/group.com.example",                       // group の容器(子は書けず、消させる経路も無い)
            FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Preferences/com.apple.dock", // ホストの設定
        ] {
            XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "defaults", "delete", path)), path)
        }
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-2", "defaults", "delete", mine + "/Data/Application/A/Library/Preferences/x")))
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "defaults", "delete")))
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "defaults", "delete", "com.example.app", "key")))
    }

    /// `simctl spawn` は Simulator の中 = 枠の外で任意のコマンドを起こす口。固定の形以外は全部断る
    func testSpawnOfAnythingElseIsRefused() {
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "defaults", "write", "/tmp/x", "k", "v")))
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "launchctl", "list", "extra")))
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "launchctl", "kickstart", "-k", "system/other")))
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1", "/bin/sh", "-c", "touch /tmp/x")))
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-1")))
    }

    func testVerbsOutsideTheListAreRefused() {
        for verb in ["erase", "delete", "boot", "shutdown", "addmedia", "push", "keychain", "io",
                     "pbcopy", "ui", "status_bar", "create", "clone", "diagnose", "location"] {
            XCTAssertNotNil(refusal(simctl(verb, "UDID-1")), verb)
        }
        XCTAssertNotNil(refusal(["xcrun", "devicectl", "list"]))
        XCTAssertNotNil(refusal(["/bin/sh", "-c", "xcrun simctl list"]))
    }

    func testAnotherDeviceIsRefusedWhenTheLaneDeviceIsKnown() {
        XCTAssertNotNil(refusal(simctl("terminate", "UDID-2", "com.example.app")))
        XCTAssertNotNil(refusal(simctl("launch", "booted", "com.example.app")))
        XCTAssertNotNil(refusal(simctl("spawn", "UDID-2", "launchctl", "list")))
        // UDID が分からないレーンは testDeviceTargetedCommandsAreRefusedWhenTheLanesUDIDIsUnknown(断る側)
    }

    /// 子が書ける場所のアプリを入れさせない(枠の中で作った実行物を Simulator = 枠の外で動かせる)
    func testInstallFromAChildWritableLocationIsRefused() {
        XCTAssertNotNil(refusal(simctl("install", "UDID-1", path("writable/apps/Evil.app"))))
        XCTAssertNotNil(refusal(simctl("install", "UDID-1", "/nonexistent-ft/Devices/UDID-9/data/Evil.app")))
        // symlink 越しでも実体で判定する
        let link = root.appendingPathComponent("link.app")
        try? FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: root.appendingPathComponent("writable/apps/Evil.app"))
        XCTAssertNotNil(refusal(simctl("install", "UDID-1", link.path)))
    }

    /// 起動するアプリへ渡せる環境変数は決まった4つだけで、注入できるのはツール本体のブリッジだけ
    func testLaunchEnvironmentIsRestrictedToTheBridgeInjection() {
        let launch = simctl("launch", "--terminate-running-process", "UDID-1", "com.example.app")
        XCTAssertNotNil(refusal(["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=\(path("writable/evil.dylib"))"] + launch))
        XCTAssertNotNil(refusal(["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=/usr/lib/libz.dylib"] + launch))
        let bridge = path("tool/InAppBridge/build/libFTInAppBridge.dylib")
        XCTAssertNotNil(refusal(["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=\(bridge):\(path("writable/evil.dylib"))"] + launch))
        XCTAssertNotNil(refusal(["SIMCTL_CHILD_DYLD_LIBRARY_PATH=\(path("writable"))"] + launch))
        XCTAssertNotNil(refusal(["DYLD_INSERT_LIBRARIES=\(bridge)"] + launch), "接頭辞なし = simctl 自身へ効く")
        XCTAssertNotNil(refusal(["PATH=/tmp"] + simctl("listapps", "UDID-1")), "launch 以外は環境変数を受けない")
        XCTAssertNotNil(refusal(launch + ["--extra-argument"]))
    }

    func testBundleIDShape() {
        XCTAssertTrue(SimctlPolicy.isBundleID("com.example.my-app_2"))
        XCTAssertFalse(SimctlPolicy.isBundleID(""))
        XCTAssertFalse(SimctlPolicy.isBundleID("--help"))
        XCTAssertFalse(SimctlPolicy.isBundleID("com.example.app;ls"))
        XCTAssertFalse(SimctlPolicy.isBundleID("com example"))
    }

    func testSplitSeparatesTheLeadingEnvironmentFromTheSimctlCall() throws {
        let parts = try XCTUnwrap(SimctlPolicy.split(["A=1", "B=x=y", "xcrun", "simctl", "launch", "D", "b"]))
        XCTAssertEqual(parts.environment, ["A": "1", "B": "x=y"])
        XCTAssertEqual(parts.simctl, ["launch", "D", "b"])
        XCTAssertNil(SimctlPolicy.split(["adb", "devices"]))
        XCTAssertNil(SimctlPolicy.split(["xcrun", "simctl"]))
        XCTAssertNil(SimctlPolicy.split(["xcrun", "devicectl", "list"]))
    }
}

/// 親の broker と子の gateway を、実際の unix ソケット越しに往復させる
final class SandboxBrokerRoundTripTests: XCTestCase {

    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [[String]] = []
        func record(_ argv: [String]) { lock.lock(); calls.append(argv); lock.unlock() }
        var all: [[String]] { lock.lock(); defer { lock.unlock() }; return calls }
    }

    private func makeBroker(_ recorder: Recorder) throws -> SandboxBroker {
        try SandboxBroker(
            context: SimctlPolicy.Context(udid: "UDID-1", deviceName: "iPhone A", physical: false, toolRoots: [],
                                          childWritableRoots: []),
            directory: NSTemporaryDirectory(),
            execute: { argv, _, stdin in
                recorder.record(argv)
                return (7, Data("ran:".utf8) + (stdin ?? Data()))
            })
    }

    func testAllowedCallIsExecutedByTheParentAndItsResultComesBack() throws {
        let recorder = Recorder()
        let broker = try makeBroker(recorder)
        defer { broker.stop() }
        let argv = ["xcrun", "simctl", "terminate", "UDID-1", "com.example.app"]
        let result = try XCTUnwrap(SandboxGateway.forward(
            argv, timeout: 3, stdin: Data([0x00, 0xFF, 0x0A]), socketPath: broker.socketPath))
        XCTAssertEqual(result.0, 7)
        XCTAssertEqual(result.1, Data("ran:".utf8) + Data([0x00, 0xFF, 0x0A]))
        XCTAssertEqual(recorder.all, [argv])
    }

    func testRefusedCallIsNotExecutedAndTheReasonComesBack() throws {
        let recorder = Recorder()
        let broker = try makeBroker(recorder)
        defer { broker.stop() }
        let result = try XCTUnwrap(SandboxGateway.forward(
            ["xcrun", "simctl", "spawn", "UDID-1", "/bin/sh", "-c", "id"], timeout: nil, stdin: nil,
            socketPath: broker.socketPath))
        XCTAssertEqual(result.0, SandboxGateway.refusedStatus)
        XCTAssertTrue(String(decoding: result.1, as: UTF8.self).contains("sandbox: refused"))
        XCTAssertEqual(recorder.all, [])
    }

    /// simctl / devicectl / adb 以外は素通し(nil)。broker へは何も送らない
    func testNonSimctlCommandsAreNotForwarded() throws {
        let recorder = Recorder()
        let broker = try makeBroker(recorder)
        defer { broker.stop() }
        XCTAssertNil(SandboxGateway.forward(["git", "status"], timeout: nil, stdin: nil, socketPath: broker.socketPath))
        XCTAssertNil(SandboxGateway.forward(["/usr/bin/xcrun", "xcodebuild", "-version"], timeout: nil, stdin: nil,
                                            socketPath: broker.socketPath))
        XCTAssertEqual(recorder.all, [])
    }

    /// 検めたパスは実体パスに固定してから実行する。子が書ける場所の symlink を途中に挟んで検めさせ、実行の直前に
    /// 向きを変える(判定と実行の間の差し替え)と、子が作ったアプリ・ライブラリを入れさせられる
    func testCheckedPathsArePinnedToTheirRealPathsBeforeRunning() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("ftb-pin-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        try fm.createDirectory(at: base.appendingPathComponent("real/App.app"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: base.appendingPathComponent("link"), withDestinationURL: base.appendingPathComponent("real"))
        let link = base.appendingPathComponent("link").path
        let real = ScenarioSandbox.canonicalPath(base.appendingPathComponent("real").path)
        func pinned(_ argv: [String]) -> [String] { BrokerPolicy.pinnedPaths(argv, physical: false) }

        XCTAssertEqual(pinned(["xcrun", "simctl", "install", "UDID-1", link + "/App.app"]).last, real + "/App.app")
        XCTAssertEqual(pinned(["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=" + link + "/lib.dylib", "xcrun", "simctl", "launch",
                               "UDID-1", "com.example.app"]).first,
                       "SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=" + real + "/lib.dylib")
        XCTAssertEqual(pinned(["xcrun", "devicectl", "device", "install", "app", "--device", "P-1", link + "/App.app"]).last,
                       real + "/App.app")
        let copyTo = BrokerPolicy.pinnedPaths(
            ["xcrun", "devicectl", "device", "copy", "to", "--device", "P-1", "--source", link + "/lib.dylib",
             "--destination", "tmp/libFTInAppBridge.dylib", "--domain-type", "appDataContainer",
             "--domain-identifier", "com.example.app", "--json-output", "-", "-q"], physical: true)
        XCTAssertEqual(copyTo[copyTo.firstIndex(of: "--source")! + 1], real + "/lib.dylib")
        XCTAssertEqual(pinned(["/sdk/adb", "-s", "emulator-5554", "install", "-r", link + "/x.apk"]).last, real + "/x.apk")
        XCTAssertEqual(pinned(["xcrun", "simctl", "spawn", "UDID-1", "defaults", "delete", link + "/com.example.app"]).last,
                       real + "/com.example.app")
        XCTAssertTrue(pinned(["bundletool", "install-apks", "--apks=" + link + "/x.apks", "--adb=/a"])
            .contains("--apks=" + real + "/x.apks"))
        // パス以外は変えない
        let terminate = ["xcrun", "simctl", "terminate", "UDID-1", "com.example.app"]
        XCTAssertEqual(pinned(terminate), terminate)
    }

    /// 子が書ける場所の symlink を行き来させる間に検査と固定が別の答えを得ても、実行してよい引数列にならない
    func testAPathThatChangesBetweenTheCheckAndThePinIsRefused() throws {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: ScenarioSandbox.canonicalPath(fm.temporaryDirectory.path))
            .appendingPathComponent("ftb-race-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        for sub in ["safe/App.app", "writable/evil/App.app"] {
            try fm.createDirectory(at: base.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        let link = base.appendingPathComponent("writable/link")
        let safe = base.appendingPathComponent("safe"), evil = base.appendingPathComponent("writable/evil")
        func point(_ link: URL, to target: URL) throws {
            try? fm.removeItem(at: link)
            try fm.createSymbolicLink(at: link, withDestinationURL: target)
        }
        let context = SimctlPolicy.Context(udid: "UDID-1", deviceName: nil, physical: false, toolRoots: [],
                                           childWritableRoots: [base.appendingPathComponent("writable").path])
        let argv = ["xcrun", "simctl", "install", "UDID-1", link.path + "/App.app"]
        // 向きが変わらなければ、安全な実体へ固定した引数列になる
        try point(link, to: safe)
        XCTAssertEqual(try BrokerPolicy.resolvedForExecution(argv, context: context).get().last, safe.path + "/App.app")
        // 検査の後・固定の前に子の作ったアプリへ向けた
        try point(link, to: safe)
        XCTAssertThrowsError(try BrokerPolicy.resolvedForExecution(argv, context: context) { fixed, physical in
            try? point(link, to: evil)
            return BrokerPolicy.pinnedPaths(fixed, physical: physical)
        }.get())
        // さらに固定の後・再検査の前に、固定した先(子が書ける場所)を安全な場所への symlink に替えた
        try point(link, to: safe)
        XCTAssertThrowsError(try BrokerPolicy.resolvedForExecution(argv, context: context) { fixed, physical in
            try? point(link, to: evil)
            let pinned = BrokerPolicy.pinnedPaths(fixed, physical: physical)
            try? point(evil, to: safe)
            return pinned
        }.get())
    }

    /// 容器の外の symlink を先頭に持つ設定のドメインは、実体の置き場へ固定されて実行される(固定を外した形は断る)。
    /// 子は検査の後に向きを変えられるので、送られた文字列のまま実行するとホストの設定を消させられる
    func testDefaultsDeleteRunsOnTheRealContainerPath() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("ftb-defaults-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        let udid = "FT-NONEXISTENT-UDID"
        let application = ScenarioSandbox.canonicalPath(
            ScenarioSandbox.realHome() + "/Library/Developer/CoreSimulator/Devices/\(udid)/data/Containers/Data/Application/ABC-1")
        let link = base.appendingPathComponent("container")
        try fm.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: application))
        let context = SimctlPolicy.Context(udid: udid, deviceName: nil, physical: false, toolRoots: [], childWritableRoots: [])
        let direct = ["xcrun", "simctl", "spawn", udid, "defaults", "delete", application + "/Library/Preferences/com.example.app"]
        XCTAssertEqual(try BrokerPolicy.resolvedForExecution(direct, context: context).get(), direct)
        let viaLink = Array(direct.dropLast()) + [link.path + "/Library/Preferences/com.example.app"]
        // 実体が無いので realpath は link の先を辿れず、容器の外のままになる = 断る。固定を飛ばしても通らない
        XCTAssertThrowsError(try BrokerPolicy.resolvedForExecution(viaLink, context: context).get())
        XCTAssertNotNil(SimctlPolicy.preferencesDomain(viaLink.last!, context: context, literally: true))
        XCTAssertThrowsError(try BrokerPolicy.resolvedForExecution(direct, context: context) { _, _ in viaLink }.get())
    }

    /// devicectl の出力ファイルは親が子の書ける場所へ書かない(symlink を辿らされる)。親だけの一時ファイルに書かせ、
    /// 中身を応答で返して子が自分で(= 枠の中から)書く
    func testDevicectlOutputFileIsWrittenByTheChildNotByTheParent() throws {
        let fm = FileManager.default
        let childDir = fm.temporaryDirectory.appendingPathComponent("ftb-child-\(UUID().uuidString)")
        try fm.createDirectory(at: childDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: childDir) }
        let recorder = Recorder()
        let broker = try SandboxBroker(
            context: SimctlPolicy.Context(udid: "PHONE-1", deviceName: nil, physical: true, toolRoots: [],
                                          childWritableRoots: [ScenarioSandbox.canonicalPath(childDir.path)]),
            directory: NSTemporaryDirectory(),
            execute: { argv, _, _ in
                recorder.record(argv)
                if let i = argv.firstIndex(of: "--json-output") {
                    try? Data("{\"ok\":1}".utf8).write(to: URL(fileURLWithPath: argv[i + 1]))
                }
                return (0, Data())
            })
        defer { broker.stop() }
        let target = childDir.appendingPathComponent("processes.json").path
        let result = try XCTUnwrap(SandboxGateway.forward(
            ["xcrun", "devicectl", "device", "info", "processes", "--device", "PHONE-1", "--json-output", target],
            timeout: nil, stdin: nil, socketPath: broker.socketPath))
        XCTAssertEqual(result.0, 0)
        XCTAssertEqual(fm.contents(atPath: target), Data("{\"ok\":1}".utf8))
        let ran = try XCTUnwrap(recorder.all.first)
        let parentPath = ran[ran.count - 1]
        XCTAssertNotEqual(parentPath, target, "親は子のパスへ書かない")
        XCTAssertFalse(fm.fileExists(atPath: parentPath), "親の一時ファイルは片付ける")
    }

    /// デバイス名の名指しは udid に置き換えて実行する(同名の別の Simulator へ当てない)
    func testADeviceNameIsReplacedWithTheLanesUDIDBeforeRunning() throws {
        let recorder = Recorder()
        let broker = try makeBroker(recorder)
        defer { broker.stop() }
        for argv in [["xcrun", "simctl", "terminate", "iPhone A", "com.example.app"],
                     ["xcrun", "simctl", "launch", "--terminate-running-process", "iPhone A", "com.example.app"]] {
            _ = SandboxGateway.forward(argv, timeout: nil, stdin: nil, socketPath: broker.socketPath)
        }
        XCTAssertEqual(recorder.all, [
            ["xcrun", "simctl", "terminate", "UDID-1", "com.example.app"],
            ["xcrun", "simctl", "launch", "--terminate-running-process", "UDID-1", "com.example.app"],
        ])
    }

    /// broker が居ないときは simctl を**自分で実行しに行かず**失敗を返す(枠の中では繋げないので、
    /// 素通しすると CoreSimulator の接続エラーになり原因が読めない)
    func testUnreachableBrokerFailsInsteadOfFallingThrough() throws {
        let result = try XCTUnwrap(SandboxGateway.forward(
            ["xcrun", "simctl", "listapps", "UDID-1"], timeout: nil, stdin: nil,
            socketPath: NSTemporaryDirectory() + "ftb-missing.sock"))
        XCTAssertEqual(result.0, SandboxGateway.refusedStatus)
        XCTAssertTrue(String(decoding: result.1, as: UTF8.self).contains("cannot reach the fleetest broker"))
    }

    func testStopRemovesTheSocket() throws {
        let broker = try makeBroker(Recorder())
        XCTAssertTrue(FileManager.default.fileExists(atPath: broker.socketPath))
        broker.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: broker.socketPath))
    }

    /// 枠の外(`FT_SANDBOX_BROKER` が無い)では `Shell.run` は何も転送しない
    func testShellRunIsUntouchedOutsideTheSandbox() throws {
        XCTAssertNil(ProcessInfo.processInfo.environment[SandboxGateway.environmentKey])
        XCTAssertNil(SandboxGateway.intercept(["xcrun", "simctl", "listapps", "UDID-1"], timeout: nil, stdin: nil))
    }
}

/// iOS 実機の `devicectl` を親が代行するときの方針
final class DevicectlPolicyTests: XCTestCase {

    private let writable = ScenarioSandbox.canonicalPath(NSTemporaryDirectory()) + "/ft-devicectl-writable"

    private var context: SimctlPolicy.Context {
        SimctlPolicy.Context(udid: "PHONE-1", deviceName: nil, physical: true, toolRoots: ["/Users/x"],
                             childWritableRoots: [writable])
    }

    private func refusal(_ arguments: [String]) -> String? {
        BrokerPolicy.check(["xcrun", "devicectl"] + arguments, context: context)?.reason
    }

    /// **レーンの UDID が分からなければ、デバイスを名指しする devicectl は断る**(simctl と同じ。素通しすると別の実機へ撃てた)
    func testDeviceTargetedCommandsAreRefusedWhenTheLanesUDIDIsUnknown() {
        var unknown = context
        unknown.udid = nil
        let uninstall = ["xcrun", "devicectl", "device", "uninstall", "app", "--device", "PHONE-2", "com.example.app"]
        XCTAssertNotNil(BrokerPolicy.check(uninstall, context: unknown))
        XCTAssertNil(BrokerPolicy.check(["xcrun", "devicectl", "list", "devices", "--json-output", "-", "-q"], context: unknown))
    }

    /// ドライバが実際に使う形(`IOSPhysical*` / `BridgeClient`)は通る
    func testTheShapesTheDriversUseAreAllowed() {
        let out = writable + "/apps.json"
        for arguments in [
            ["list", "devices", "--json-output", "-", "-q"],
            ["device", "info", "apps", "--device", "PHONE-1", "--include-all-apps", "--json-output", out],
            ["device", "info", "lockState", "--device", "PHONE-1", "--json-output", "-"],
            ["device", "info", "details", "--device", "PHONE-1", "--json-output", "-", "-q"],
            ["device", "info", "processes", "--device", "PHONE-1", "--json-output", out],
            ["device", "install", "app", "--device", "PHONE-1", "/Users/x/Build/App.app"],
            ["device", "uninstall", "app", "--device", "PHONE-1", "com.example.app"],
            ["device", "process", "openURL", "--device", "PHONE-1", "myapp://home"],
            ["device", "info", "displays", "--device", "PHONE-1", "--quiet", "--json-output", "-"],
        ] {
            XCTAssertNil(refusal(arguments), arguments.joined(separator: " "))
        }
    }

    /// in-app の実機注入が使う3形(copy to / process launch / process terminate)は通る
    func testInAppInjectionShapesAreAllowed() {
        for arguments in [
            ["device", "copy", "to", "--device", "PHONE-1", "--source", "/Users/x/InAppBridge/build/signed/libFTInAppBridge-8123.dylib",
             "--destination", "tmp/libFTInAppBridge.dylib", "--domain-type", "appDataContainer",
             "--domain-identifier", "com.example.app", "--json-output", "-", "-q"],
            ["device", "process", "launch", "--device", "PHONE-1", "--terminate-existing",
             "--environment-variables", "{\"FT_PORT\":\"8123\"}", "com.example.app", "-q"],
            ["device", "process", "terminate", "--device", "PHONE-1", "--pid", "26057", "-q"],
        ] {
            XCTAssertNil(refusal(arguments), arguments.joined(separator: " "))
        }
    }

    /// copy to の source が子の書ける場所なら断る(枠の中で作った dylib を実機へ送らせない)
    func testInAppCopyFromAChildWritableLocationIsRefused() {
        XCTAssertNotNil(refusal(
            ["device", "copy", "to", "--device", "PHONE-1", "--source", writable + "/evil.dylib",
             "--destination", "tmp/libFTInAppBridge.dylib", "--domain-type", "appDataContainer",
             "--domain-identifier", "com.example.app", "--json-output", "-", "-q"]))
    }

    private func copyTo(_ source: String) -> [String] {
        ["device", "copy", "to", "--device", "PHONE-1", "--source", source,
         "--destination", "tmp/libFTInAppBridge.dylib", "--domain-type", "appDataContainer",
         "--domain-identifier", "com.example.app", "--json-output", "-", "-q"]
    }

    /// 親が子の代わりに読むので、署名済み dylib の置き場の外(子が読めないファイルを含む)は送らない
    func testInAppCopyOnlySendsFromTheSignedBridgeFolder() {
        for source in ["/Users/x/.ssh/id_ed25519", "/Users/x/InAppBridge/build/libFTInAppBridge.dylib",
                       "/Users/x/InAppBridge/build/signed/../../../.ssh/id_ed25519"] {
            XCTAssertNotNil(refusal(copyTo(source)), source)
        }
    }

    func testInAppCopyFollowsSymlinksOutOfTheSignedFolder() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ftb-signed-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let signed = root.appendingPathComponent("InAppBridge/build/signed")
        try fm.createDirectory(at: signed, withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("secret"))
        let link = signed.appendingPathComponent("libFTInAppBridge-1.dylib")
        try fm.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("secret"))
        var own = context
        own.toolRoots = [root.path]
        XCTAssertNotNil(BrokerPolicy.check(["xcrun", "devicectl"] + copyTo(link.path), context: own))
        XCTAssertNil(BrokerPolicy.check(
            ["xcrun", "devicectl"] + copyTo(signed.appendingPathComponent("real.dylib").path), context: own))
    }

    func testInAppCopyIsRefusedOnASimulatorLane() {
        var simulator = context
        simulator.physical = false
        XCTAssertNotNil(BrokerPolicy.check(
            ["xcrun", "devicectl"] + copyTo("/Users/x/InAppBridge/build/signed/libFTInAppBridge-8123.dylib"),
            context: simulator))
    }

    /// in-app の注入形も別デバイスは断る
    func testInAppInjectionToAnotherDeviceIsRefused() {
        XCTAssertNotNil(refusal(
            ["device", "process", "launch", "--device", "PHONE-2", "--terminate-existing",
             "--environment-variables", "{}", "com.example.app", "-q"]))
        XCTAssertNotNil(refusal(
            ["device", "process", "terminate", "--device", "PHONE-2", "--pid", "26057", "-q"]))
        XCTAssertNotNil(refusal(
            ["device", "process", "terminate", "--device", "PHONE-1", "--pid", "1;rm", "-q"]), "数字でない pid は断る")
        XCTAssertNotNil(refusal(
            ["device", "process", "terminate", "--device", "PHONE-1", "--bundle-identifier", "com.example.app", "-q"]),
            "devicectl が受けない旧い形は許可表にも無い")
    }

    func testAnotherDeviceIsRefused() {
        XCTAssertNotNil(refusal(["device", "process", "openURL", "--device", "PHONE-2", "x://"]))
        XCTAssertNotNil(refusal(["device", "info", "lockState", "--device", "PHONE-2", "--json-output", "-"]))
        XCTAssertNotNil(refusal(["device", "info", "displays", "--device", "PHONE-2", "--quiet", "--json-output", "-"]))
    }

    /// 親に書かせる出力先は子が元々書ける場所だけ(親を使って任意の場所へ書かせない)
    func testJSONOutputOutsideTheWritableLocationsIsRefused() {
        XCTAssertNotNil(refusal(["device", "info", "processes", "--device", "PHONE-1",
                                 "--json-output", "/Users/x/Library/LaunchAgents/evil.plist"]))
    }

    /// 子が書ける場所のアプリは入れない(枠の中で作った実行物を実機で動かせる)
    func testInstallFromAChildWritableLocationIsRefused() {
        XCTAssertNotNil(refusal(["device", "install", "app", "--device", "PHONE-1", writable + "/Evil.app"]))
    }

    func testOtherVerbsAndEnvironmentAreRefused() {
        for arguments in [
            ["device", "process", "launch", "--device", "PHONE-1", "com.example.app"],
            ["device", "copy", "from", "--device", "PHONE-1"],
            ["manage", "pair", "--device", "PHONE-1"],
            ["list"],
        ] {
            XCTAssertNotNil(refusal(arguments), arguments.joined(separator: " "))
        }
        XCTAssertNotNil(BrokerPolicy.check(["A=1", "xcrun", "devicectl", "list", "devices", "--json-output", "-", "-q"],
                                           context: context))
    }

    /// 子のコードに現れる `devicectl` の呼び出しを全数拾い、方針が知っている形の頭(3語)であること。
    /// 呼び出しを足して方針に足し忘れると、サンドボックスの中の実機の run だけが落ちる(E2E は Simulator で回る)
    func testEveryDevicectlCallInTheSourcesHasAKnownShape() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let known: Set<String> = [
            "list devices --json-output", "device info apps", "device info lockState", "device info details",
            "device info processes", "device install app", "device uninstall app", "device process openURL",
            "device info displays", "device copy to", "device process launch", "device process terminate",
            "device info appearance", "device settings appearance",
        ]
        var found: [String] = []
        for module in ["FTBridgeClient", "FTCore", "FTAndroid", "FTScenarioRunner", "FTDSL"] {
            let dir = root.appendingPathComponent("Sources/\(module)")
            let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let text = try String(contentsOf: url, encoding: .utf8)
                let regex = try NSRegularExpression(pattern: #"\["xcrun", "devicectl",\s*"([^"]+)",\s*"([^"]+)",\s*"([^"]+)""#)
                for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    let words = (1...3).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
                    found.append(words.joined(separator: " "))
                }
            }
        }
        // 親だけが撃つ形(子からは断る = 許可表に足さない)。呼び手は凍結の確認・モニター・run 前の点検
        let parentOnly: Set<String> = ["device capture screenshot"]
        for shape in parentOnly {
            XCTAssertNotNil(refusal(shape.split(separator: " ").map(String.init) + ["--device", "PHONE-1"]), shape)
        }
        XCTAssertGreaterThanOrEqual(found.count, 8, "the scan did not reach the devicectl call sites")
        XCTAssertEqual(found.filter { !known.contains($0) && !parentOnly.contains($0) }, [])
    }

    /// 代行した外部コマンドが時間切れになったら、その事実(時間切れ・秒・コマンド)を子へ返す。
    /// 一律の「起動できない」に置き換えると失敗の記録が事実と食い違う(負荷で simctl terminate が時間切れ → 「cannot run xcrun」)
    func testTimedOutCommandReportsTheTimeoutToTheChild() {
        let result = SandboxBroker.runForChild(["/bin/sleep", "5"], timeout: 0.3, stdin: nil)
        let text = String(decoding: result.output, as: UTF8.self)
        XCTAssertNotEqual(result.status, 0)
        XCTAssertTrue(text.contains("timed out"), text)
        XCTAssertFalse(text.contains("cannot run"), text)
    }
}
