// ブリッジを失った USB トンネル(iproxy)だけがポートを握っている形を、供給の入口で掃除する。
// 実地 2026-09-23 の負荷テスト: 画面ロックで実機のランナーが死ぬたびにトンネルが残り、
// 誰も片付けられないまま採番の窓(32 ポート)を食い潰して `--broadcast` が
// `no free port` で全滅した。
//
// **自分のクローンに `.pid` のあるポートには触らない**(起動中のブリッジは `.pid` をトンネルより先に書く)。
// 別のクローンのトンネルは、トンネルの印が指すクローンの台帳・占有の印で決める(`mayStopTunnel`)。ここではその「触らない」側だけを実プロセス抜きで固定する
// (実際に止める枝は PortHolder.stopOrphanedTunnelHolder = lsof/ps を伴うので、純粋な判定は
//  PortHolderClassifyTests の commandIsIproxyForPort と、ここの tunnelHasLiveRunner が担う)。

import XCTest
import Darwin
@testable import FTBridgeClient

final class TunnelOnlyPortSweepTests: XCTestCase {

    private var stateDir: URL!

    override func setUpWithError() throws {
        stateDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tunnel-sweep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: stateDir)
    }

    /// `.pid` があるポート(= 起動中/稼働中のランナーが記録済み)は走査対象にしない
    func testPortsWithABridgeLedgerAreLeftAlone() async throws {
        let port: UInt16 = 8123
        try "12345".write(to: stateDir.appendingPathComponent("bridge-\(port).pid"),
                          atomically: true, encoding: .utf8)
        var logs: [String] = []
        await StaleLedgerSweep.sweepTunnelOnlyPorts(portRange: port...port, stateDir: stateDir,
                                              log: { logs.append($0) })
        XCTAssertTrue(logs.isEmpty, "台帳のあるポートに手を出している: \(logs)")
    }

    /// `.inapp` があるポートも同じ(in-app ブリッジは pid ファイルを持たない)
    func testPortsWithAnInAppLedgerAreLeftAlone() async throws {
        let port: UInt16 = 8124
        try "UDID com.example.app digest".write(
            to: InAppBridgeState.url(stateDir: stateDir, port: port),
            atomically: true, encoding: .utf8)
        var logs: [String] = []
        await StaleLedgerSweep.sweepTunnelOnlyPorts(portRange: port...port, stateDir: stateDir,
                                              log: { logs.append($0) })
        XCTAssertTrue(logs.isEmpty, "台帳のあるポートに手を出している: \(logs)")
    }

    /// 台帳が無く、誰も待受していないポートは何もせず素通りする(止めるものが無い)。
    /// **採番の窓の外のポートで踏む** —— 窓の中は同じ機械で走っている run / MCP が使うので、
    /// テストが実プロセスに手を出しかねない(並列テストはホストの実体を共有する)
    func testFreePortIsANoOp() async {
        var logs: [String] = []
        await StaleLedgerSweep.sweepTunnelOnlyPorts(portRange: 59999...59999, stateDir: stateDir,
                                              log: { logs.append($0) })
        XCTAssertTrue(logs.isEmpty)
    }

    // MARK: - `.inapp` の残る実機のトンネル(アプリが死んだ後)

    /// 実機の in-app ブリッジはホストの待受がトンネルだけなので、`.inapp` の台帳は掃除されず窓を食い潰す。
    /// 止めてよいのは「固まった転送」かつ宛先に印が無いときだけ
    func testDeadInAppTunnelIsReapedOnlyWhenTransportFailedAndNoLease() {
        XCTAssertTrue(StaleLedgerSweep.shouldReapDeadInAppTunnel(probe: .transportFailed, leaseHeld: false, otherPortAnswers: false))
        XCTAssertFalse(StaleLedgerSweep.shouldReapDeadInAppTunnel(probe: .transportFailed, leaseHeld: true, otherPortAnswers: false))
        XCTAssertTrue(StaleLedgerSweep.shouldReapDeadInAppTunnel(probe: .transportFailed, leaseHeld: true, otherPortAnswers: true),
                      "使っているのは答えている別のポート")
        for probe: BridgeDiscovery.StatusProbe in [.answered, .timedOut, .notBound] {
            XCTAssertFalse(StaleLedgerSweep.shouldReapDeadInAppTunnel(probe: probe, leaseHeld: false, otherPortAnswers: false), "\(probe)")
        }
    }

    /// 印のある端末で「別のポートが答えている」と言うのは、同じ端末の in-app の台帳があるポートだけ
    func testOnlyAnotherInAppPortOfTheSameDeviceCounts() async throws {
        for (port, udid) in [(8130, "UDID-A"), (8131, "UDID-B"), (8132, "UDID-A")] as [(UInt16, String)] {
            InAppBridgeState.write(stateDir: stateDir, port: port, udid: udid, bundleID: "com.example.app")
        }
        func answers(_ answering: Set<UInt16>) async -> Bool {
            await StaleLedgerSweep.otherInAppPortAnswers(than: 8130, udid: "UDID-A", portRange: 8130...8133, stateDir: stateDir,
                                                         probe: { answering.contains($0) ? .answered : .transportFailed })
        }
        let own = await answers([8130]), other = await answers([8131, 8133]), same = await answers([8132])
        XCTAssertFalse(own)
        XCTAssertFalse(other, "別の端末・台帳の無いポート")
        XCTAssertTrue(same)
    }

    /// 入口の掃除の時点では使い終えたポートも今までのポートも死んでいる。実機の in-app ブリッジが答えた後に、その端末だけをもう一度見る
    func testTheDevicesOldTunnelsAreSweptAgainAfterTheNewInAppBridgeAnswers() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient")
        let supply = try String(contentsOf: root.appendingPathComponent("BridgeProvisioner+ExecuteBridge.swift"), encoding: .utf8)
        let relaunch = try XCTUnwrap(supply.range(of: "try await launcher.relaunch(bundleID: bundleID)"))
        let sweep = try XCTUnwrap(supply.range(of: "StaleLedgerSweep.sweepTunnelOnlyPorts("))
        XCTAssertLessThan(relaunch.lowerBound, sweep.lowerBound)
        XCTAssertTrue(supply[sweep.lowerBound...].prefix(300).contains("onlyInAppOf: sim.udid"))
        let body = try String(contentsOf: root.appendingPathComponent("StaleLedgerSweep.swift"), encoding: .utf8)
        XCTAssertTrue(body.contains("if deviceUDID != nil, !hasInApp || udid != deviceUDID { continue }"))
    }

    /// `.inapp` のポートは台帳で一律に素通りせず、トンネルだけが握るときに照会を通す形をソースで固定する
    func testSweepConsultsInAppLedgerPortsThroughTheProbe() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient/StaleLedgerSweep.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "static func sweepTunnelOnlyPorts("))
        let end = try XCTUnwrap(source.range(of: "static func sweepIproxyPidFiles(",
                                             range: start.upperBound..<source.endIndex))
        let body = String(source[start.upperBound..<end.lowerBound])
        XCTAssertTrue(body.contains("PortHolder.isHeldByTunnelOnly(port: port, in: listeners)"))
        XCTAssertTrue(body.contains("shouldReapDeadInAppTunnel(probe: await probe(port)"))
    }

    /// トンネルでない占有者(ここではテストプロセス自身の待受)のポートは、`.inapp` があっても
    /// 照会を撃たず止めない
    func testInAppLedgerPortHeldByANonTunnelIsLeftAlone() async throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_port = 0
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(fd, 4), 0)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(fd, $0, &len) }
        }
        let port = UInt16(bigEndian: addr.sin_port)
        try "UDID com.example.app digest".write(
            to: InAppBridgeState.url(stateDir: stateDir, port: port), atomically: true, encoding: .utf8)
        var probed = false
        var logs: [String] = []
        await StaleLedgerSweep.sweepTunnelOnlyPorts(
            portRange: port...port, stateDir: stateDir,
            probe: { _ in probed = true; return .transportFailed }, log: { logs.append($0) })
        XCTAssertFalse(probed)
        XCTAssertTrue(logs.isEmpty, "\(logs)")
    }

    // MARK: - トンネルの印(起こしたクローン)

    private func otherClone() throws -> URL {
        let dir = stateDir.appendingPathComponent("other clone/.fleetest")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func mayStop(_ mark: PortHolder.TunnelMark, probe: BridgeDiscovery.StatusProbe) async -> Bool {
        await StaleLedgerSweep.mayStopTunnel(mark: mark, ownStateDir: stateDir, port: 8150,
                                             udid: "00008110-000260242EEB801E", probe: { probe })
    }

    func testTunnelOfAnotherCloneWithALedgerIsKept() async throws {
        let other = try otherClone()
        try "UDID com.example.app digest".write(
            to: InAppBridgeState.url(stateDir: other, port: 8150), atomically: true, encoding: .utf8)
        let stop = await mayStop(.stateDir(other), probe: .transportFailed)
        XCTAssertFalse(stop)
    }

    func testTunnelOfAnotherCloneWithoutALedgerIsStopped() async throws {
        let stop = await mayStop(.stateDir(try otherClone()), probe: .answered)
        XCTAssertTrue(stop)
    }

    func testUnmarkedTunnelIsStoppedOnlyWhenTheTransportIsDead() async {
        for probe: BridgeDiscovery.StatusProbe in [.answered, .timedOut, .notBound] {
            let stop = await mayStop(.unmarked, probe: probe)
            XCTAssertFalse(stop, "\(probe)")
        }
        let dead = await mayStop(.unmarked, probe: .transportFailed)
        XCTAssertTrue(dead)
        let unreadable = await mayStop(.unreadable, probe: .transportFailed)
        XCTAssertFalse(unreadable)
    }

    func testTunnelMarkSurvivesSpacesInTheClonePath() {
        let dir = URL(fileURLWithPath: "/Users/u/Mobile Documents/my clone/.fleetest", isDirectory: true)
        let env = IOSDeviceTransport.tunnelOwnerEnvironment(stateDir: dir)
            .map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        let line = "\(tunnel) HOME=/Users/u \(env) LANG=C"
        XCTAssertEqual(IOSDeviceTransport.tunnelOwnerStateDir(inProcessLine: line)?.path, dir.path)
        XCTAssertNil(IOSDeviceTransport.tunnelOwnerStateDir(inProcessLine: "\(tunnel) HOME=/Users/u"))
    }

    /// 起動が印を載せ、掃除が止める前に印を通す
    func testTunnelStartMarksAndSweepReadsTheMark() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient")
        let transport = try String(contentsOf: sources.appendingPathComponent("IOSDeviceTransport.swift"), encoding: .utf8)
        XCTAssertTrue(transport.contains("tunnelOwnerEnvironment(stateDir: stateDir)) { _, new in new }"))
        let sweep = try String(contentsOf: sources.appendingPathComponent("StaleLedgerSweep.swift"), encoding: .utf8)
        XCTAssertTrue(sweep.contains("mayStopTunnel(mark: PortHolder.tunnelMark(port: port)"))
    }

    // MARK: - 宛先のランナーが生きているトンネルは止めない

    private let tunnel = "/opt/homebrew/bin/iproxy 8150 8150 -u 00008110-000260242EEB801E"
    private func runner(udid: String, clone: String, port: UInt16 = 8150) -> String {
        "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild test-without-building"
            + " -xctestrun \(clone)/.fleetest/DerivedData-device/Build/Products/FleetestRunner-\(port).xctestrun"
            + " -destination platform=iOS,id=\(udid) -resultBundlePath \(clone)/.fleetest/xcresult/x.xcresult"
    }

    /// **別のクローンが起動した生きたブリッジ**のトンネルを止めない。台帳(`.fleetest/`)はクローンごとなので、
    /// 台帳が無いことは残骸の証拠にならない(`swift test` の一時ディレクトリからも同じに見え、
    /// 駆動中の実機のトンネルを毎回止めていた)
    func testTunnelWithALiveRunnerForItsDeviceIsNotAnOrphan() {
        XCTAssertTrue(PortHolder.tunnelHasLiveRunner(
            tunnelCommand: tunnel, port: 8150,
            processCommands: ["/sbin/launchd", runner(udid: "00008110-000260242EEB801E",
                                                      clone: "/Users/u/fleetest-runner/fleetest")]))
        // 大文字小文字の違いは同じデバイス
        XCTAssertTrue(PortHolder.tunnelHasLiveRunner(
            tunnelCommand: tunnel, port: 8150,
            processCommands: [runner(udid: "00008110-000260242eeb801e", clone: "/Users/u/repo")]))
    }

    /// ランナーが居ない・別のデバイスのランナーしか居ないなら残骸(止めてよい)
    func testTunnelWithoutARunnerForItsDeviceIsAnOrphan() {
        XCTAssertFalse(PortHolder.tunnelHasLiveRunner(tunnelCommand: tunnel, port: 8150, processCommands: []))
        XCTAssertFalse(PortHolder.tunnelHasLiveRunner(
            tunnelCommand: tunnel, port: 8150,
            processCommands: [runner(udid: "00008110-001460910E0A201E", clone: "/Users/u/repo"),
                              runner(udid: "E38DCA93-95F2-4DDF-B1FE-29527205D3EE", clone: "/Users/u/repo")]))
        // 同じデバイスのランナーが別のポートに居るだけ = このポートのトンネルは残骸
        XCTAssertFalse(PortHolder.tunnelHasLiveRunner(
            tunnelCommand: tunnel, port: 8150,
            processCommands: [runner(udid: "00008110-000260242EEB801E", clone: "/Users/u/repo", port: 8151)]))
        // udid を引数に持つだけの別のプロセス(devicectl 等)はランナーではない
        XCTAssertFalse(PortHolder.tunnelHasLiveRunner(
            tunnelCommand: tunnel, port: 8150,
            processCommands: ["xcrun devicectl device info details --device 00008110-000260242EEB801E"]))
    }

    /// 供給の入口の掃除は、持ち主を確かめる口を通す(名指しの停止用の口を使わない)
    func testSweepUsesTheOwnershipCheckedStop() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient/StaleLedgerSweep.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "static func sweepTunnelOnlyPorts("))
        let end = try XCTUnwrap(source.range(of: "static func sweepIproxyPidFiles(",
                                             range: start.upperBound..<source.endIndex))
        let body = String(source[start.upperBound..<end.lowerBound])
        XCTAssertTrue(body.contains("PortHolder.stopOrphanedTunnelHolder(port: port)"))
        XCTAssertFalse(body.contains("PortHolder.stopTunnelHolder("))
    }
}

/// 起動しきれないまま生き続けているランナーの掃除。**判定は StartingRunnerVerdict の再利用**で、
/// ここでは「掃除が見る条件」を明示的に踏む(実プロセスを作らずに踏めるのは「台帳が無い」
/// 「pid が死んでいる」側 —— 生きたランナーを止める枝は実地確認 2026-09-23 と
/// StartingRunnerVerdictTests が担う)。
final class StuckStartingRunnerSweepTests: XCTestCase {

    private var repoRoot: URL!

    override func setUpWithError() throws {
        repoRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("stuck-sweep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: repoRoot.appendingPathComponent(".fleetest"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: repoRoot)
    }

    /// 死んだ pid の台帳は対象外(`isOurRunner` が false。別の掃除が pid ファイルを片付ける)
    func testDeadPidIsNotReapedHere() throws {
        try "999999".write(to: repoRoot.appendingPathComponent(".fleetest/bridge-8199.pid"),
                           atomically: true, encoding: .utf8)
        var logs: [String] = []
        StaleLedgerSweep.sweepStuckStartingRunners(repoRoot: repoRoot, log: { logs.append($0) })
        XCTAssertTrue(logs.isEmpty, "死んだ pid をこの掃除が名乗って消している: \(logs)")
    }

    /// 台帳が1つも無ければ何もしない
    func testNoLedgersIsANoOp() {
        var logs: [String] = []
        StaleLedgerSweep.sweepStuckStartingRunners(repoRoot: repoRoot, log: { logs.append($0) })
        XCTAssertTrue(logs.isEmpty)
    }
}
