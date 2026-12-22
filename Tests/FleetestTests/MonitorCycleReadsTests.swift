// モニターの1周期が余分に読まないこと(実機の一覧・ランナーの照合・run 中の撮影)と、
// 減らした読みが担っていたもの(Emulator の画面の読み出し・読めなかった一覧の扱い)が残ることを固定する。

import XCTest
@testable import FTBridgeClient
@testable import FTCore
@testable import fleetest

final class MonitorCycleReadsTests: XCTestCase {
    private typealias Monitor = ApiMonitorCommand
    private struct ReadFailure: Error {}

    private let udid = "00008110-000260242EEB801E"

    private func phone(_ udid: String, name: String = "iPhone", connected: Bool = true) -> IOSPhysicalDeviceInfo {
        IOSPhysicalDeviceInfo(udid: udid, name: name, os: "iOS 27.0", connected: connected, transport: "wired",
                              deviceCtlIdentifier: "CTL-\(udid)")
    }

    private func physicalTarget(_ name: String, udid: String) -> MonitorTarget {
        MonitorTarget(platform: "ios", spec: DeviceSpec(name: name, kind: .physical, udid: udid))
    }

    private func status() -> StatusResponse {
        StatusResponse(ready: true, device: "iPhone", osVersion: "27.0", sessionBundleID: nil)
    }

    private func iosState(_ target: MonitorTarget, listing: Monitor.PhysicalDeviceListing,
                          hardwareUDID: String? = nil, ports: [String: UInt16] = [:]) -> DeviceRuntimeState {
        Monitor.iosState(target: target, catalog: [], bridgeStatuses: [:], listing: listing,
                         hardwareUDID: hardwareUDID ?? target.spec.udid, iosBridgePorts: ports)
    }

    // MARK: - run 中の撮影

    private func androidState() -> DeviceRuntimeState {
        DeviceRuntimeState(target: MonitorTarget(platform: "android", spec: DeviceSpec(name: "Pixel", avd: "Pixel")),
                           state: "connected", detail: "", iosPort: nil, androidSerial: "emulator-5554")
    }

    private func iosSimState() -> DeviceRuntimeState {
        DeviceRuntimeState(target: MonitorTarget(platform: "ios", spec: DeviceSpec(name: "iPhone 17")),
                           state: "connected", detail: "", iosPort: 8123, androidSerial: nil, iosUdid: "SIM")
    }

    private func androidHelper(serial: String) -> LocalStreamHolder.ProcessRow {
        .init(pid: 1, elapsedSeconds: 10, tokens: ["/x/fleetest-androidstream", "--serial", serial])
    }

    func testSuppressedUnusedDeviceIsNotCapturedAndItsClockStays() {
        let start = Date()
        var lastProbeAt: [String: Date] = [:]
        XCTAssertTrue(Monitor.capturePlan(ids: ["a"], suppressed: { _ in true }, unused: { _ in true },
                                          lastProbeAt: &lastProbeAt, now: start).isEmpty)
        // run が終わった周期ですぐ観測へ戻る(撮らなかった回で時計を進めない)
        XCTAssertEqual(Monitor.capturePlan(ids: ["a"], suppressed: { _ in true }, unused: { _ in false },
                                           lastProbeAt: &lastProbeAt, now: start.addingTimeInterval(2)),
                       [Monitor.CaptureDecision(id: "a", deliver: false)])
    }

    /// 抑制が解けた最初の1枚は run 中でも撮って配る
    func testUnsuppressedDeviceIsDeliveredEvenDuringRun() {
        var lastProbeAt: [String: Date] = [:]
        XCTAssertEqual(Monitor.capturePlan(ids: ["a"], suppressed: { _ in false }, unused: { _ in true },
                                           lastProbeAt: &lastProbeAt),
                       [Monitor.CaptureDecision(id: "a", deliver: true)])
    }

    func testCaptureIsUnusedOnlyDuringRun() {
        XCTAssertTrue(Monitor.captureIsUnused(state: iosSimState(), inRun: true, streamRows: []))
        XCTAssertFalse(Monitor.captureIsUnused(state: iosSimState(), inRun: false, streamRows: []))
        XCTAssertFalse(Monitor.captureIsUnused(state: androidState(), inRun: false,
                                               streamRows: [androidHelper(serial: "emulator-5554")]))
    }

    /// 配信ヘルパーの居ない Emulator は run 中も撮り続ける(この1枚が唯一の定期の画面の読み出し)
    func testEmulatorWithoutAStreamHelperKeepsBeingRead() {
        XCTAssertFalse(Monitor.captureIsUnused(state: androidState(), inRun: true, streamRows: []))
        XCTAssertFalse(Monitor.captureIsUnused(state: androidState(), inRun: true,
                                               streamRows: [androidHelper(serial: "emulator-5556")]))
        XCTAssertTrue(Monitor.captureIsUnused(state: androidState(), inRun: true,
                                              streamRows: [androidHelper(serial: "emulator-5554")]))
    }

    /// 配線: ループが判定を capturePlan へ渡し、run 中の台の記憶を撮影の前に毎周期捨てる
    func testLoopForgetsRunningDevicesBeforePlanningTheCapture() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest/ApiMonitorCommand.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("unused: { unusedIDs.contains($0) }"))
        XCTAssertTrue(source.contains("streamRows: processRows"))
        let start = try XCTUnwrap(source.range(of: "for id in inRunIDs {"))
        let end = try XCTUnwrap(source.range(of: "let simctlCandidates = states.filter"))
        XCTAssertLessThan(start.lowerBound, end.lowerBound)
        let block = source[start.lowerBound..<end.lowerBound]
        XCTAssertTrue(block.contains("frozenDebounce.forget(id: id)"))
        XCTAssertTrue(block.contains("staleFrames.forget(id: id)"))
    }

    // MARK: - 実機の一覧は1周期に1回

    func testListingIsReadOnceForSeveralPhones() {
        var reads = 0
        let listing = Monitor.PhysicalDeviceListing { reads += 1; return [self.phone("A"), self.phone("B")] }
        XCTAssertEqual(iosState(physicalTarget("a", udid: "A"), listing: listing).state, "booted")
        XCTAssertEqual(iosState(physicalTarget("b", udid: "B"), listing: listing, ports: ["B": 8124]).iosPort, 8124)
        XCTAssertEqual(reads, 1)
    }

    /// 失敗も控える(台数ぶん締切まで待たない)
    func testFailedListingIsNotRetriedWithinTheCycle() {
        var reads = 0
        let listing = Monitor.PhysicalDeviceListing { reads += 1; throw ReadFailure() }
        XCTAssertFalse(listing.isUnread, "読む前は失敗ではない")
        _ = iosState(physicalTarget("a", udid: "A"), listing: listing)
        _ = iosState(physicalTarget("b", udid: "B"), listing: listing)
        XCTAssertEqual(reads, 1)
        XCTAssertTrue(listing.isUnread)
    }

    /// 周期の中で1台ずつ ps / devicectl を起こす形に戻さない
    func testDeviceStateReadsTheRunnersInOneCall() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest/ApiMonitorCommand+DeviceState.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "BridgeLauncher.portsByUDID(").count - 1, 1)
        XCTAssertFalse(source.contains("portsMatching("))
        XCTAssertEqual(source.components(separatedBy: "IOSPhysicalDeviceCatalog.devices()").count - 1, 1)
    }

    /// devicectl の Identifier で書かれた spec も、ランナーの引数にあるハードウェア UDID で照合する
    /// (読めた一覧 → 控え → 直前の確定値 → spec の順)
    func testRegisteredIdentifierIsResolvedToTheHardwareUDID() {
        let target = physicalTarget("a", udid: "CTL-A")
        func resolve(listed: [IOSPhysicalDeviceInfo] = [], cached: [IOSPhysicalDeviceInfo] = [],
                     known: [String: String] = [:]) -> String? {
            Monitor.registeredHardwareUDIDs(targets: [target], listed: listed, cached: cached, known: known)[target.id]
        }
        XCTAssertEqual(resolve(listed: [phone("A")], known: [target.id: "OLD"]), "A")
        XCTAssertEqual(resolve(cached: [phone("A")], known: [target.id: "OLD"]), "A")
        XCTAssertEqual(resolve(known: [target.id: "A"]), "A")
        XCTAssertEqual(resolve(), "CTL-A")
    }

    /// 解いた UDID を照合・状態判定・重複除去の3か所へ渡し、直前の確定値はモニターが渡す
    func testResolvedUDIDIsWiredIntoEveryUse() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let state = try String(contentsOf: root.appendingPathComponent(
            "Sources/fleetest/ApiMonitorCommand+DeviceState.swift"), encoding: .utf8)
        XCTAssertTrue(state.contains("Set(hardwareUDIDs.values).union(physicalIOS.map(\\.udid))"))
        XCTAssertTrue(state.contains("hardwareUDID: hardwareUDIDs[target.id]"))
        XCTAssertTrue(state.contains("$0.iosUdid }).union(hardwareUDIDs.values)"))
        XCTAssertTrue(state.contains("cached: physicalIOS, known: knownIOSUDIDs)"))
        let loop = try String(contentsOf: root.appendingPathComponent(
            "Sources/fleetest/ApiMonitorCommand.swift"), encoding: .utf8)
        XCTAssertTrue(loop.contains("knownIOSUDIDs: confirmed.compactMapValues(\\.iosUdid)"))
        XCTAssertTrue(loop.contains("Self.listingTransitionLine(result: physicalListing.result"))
    }

    func testRespondingPortSkipsSilentRunners() {
        XCTAssertEqual(Monitor.respondingPorts(["A": [8123, 8124], "B": [8125]], bridgeStatuses: [8124: status()]),
                       ["A": 8124])
    }

    // MARK: - 読めなかった一覧を「未接続」にしない

    func testUnreadListingKeepsAPhoneWhoseRunnerAnswers() {
        let listing = Monitor.PhysicalDeviceListing { throw ReadFailure() }
        let state = iosState(physicalTarget("a", udid: udid), listing: listing, ports: [udid: 8123])
        XCTAssertEqual(state.state, "connected")
        XCTAssertEqual(state.iosPort, 8123)
        XCTAssertTrue(state.iosListingUnread)
    }

    /// spec が Identifier の実機も、解いた UDID のランナーが答えていれば connected
    func testUnreadListingKeepsAPhoneWrittenByItsIdentifier() {
        let listing = Monitor.PhysicalDeviceListing { throw ReadFailure() }
        let state = iosState(physicalTarget("a", udid: "CTL-A"), listing: listing,
                             hardwareUDID: "A", ports: ["A": 8123])
        XCTAssertEqual(state.state, "connected")
        XCTAssertEqual(state.iosUdid, "A")
    }

    /// booted・connected のどちらから読めなくなっても、ハードウェア UDID と USB 接続かを保つ(降格した後も)
    func testUnreadListingCarriesTheUDIDAndWired() {
        let target = physicalTarget("a", udid: "CTL-A")
        for ports in [[:], ["A": 8123]] as [[String: UInt16]] {
            var confirmed: [String: ConfirmedDeviceState] = [:]
            let read = Monitor.PhysicalDeviceListing { [self.phone("A")] }
            _ = Monitor.debounce([iosState(target, listing: read, ports: ports)], confirmed: &confirmed,
                                 onDowngrade: { _ in })
            let unread = Monitor.PhysicalDeviceListing { throw ReadFailure() }
            for _ in 0..<(Monitor.connectedDowngradeMissThreshold + 2) {
                let state = Monitor.debounce([iosState(target, listing: unread)], confirmed: &confirmed,
                                             onDowngrade: { _ in }).first
                XCTAssertEqual(state?.iosUdid, "A")
                XCTAssertEqual(state?.wired, true)
            }
            XCTAssertEqual(confirmed[target.id]?.state, "booted")
        }
    }

    /// offline の確定は繋がりを忘れる
    func testOfflineForgetsTheUDID() {
        let target = MonitorTarget(platform: "ios", spec: DeviceSpec(name: "iPhone 17"))
        var confirmed: [String: ConfirmedDeviceState] = [:]
        _ = Monitor.debounce([DeviceRuntimeState(target: target, state: "offline", detail: "", iosPort: nil,
                                                 androidSerial: nil, iosUdid: "SIM", wired: true)],
                             confirmed: &confirmed, onDowngrade: { _ in })
        XCTAssertEqual(confirmed[target.id]?.state, "offline")
        XCTAssertNil(confirmed[target.id]?.iosUdid)
        XCTAssertNil(confirmed[target.id]?.wired)
    }

    /// 控えの期限内に読めた一覧も控えへ入る = 抜いた端末が、次に読めなかった周期に戻らない
    func testUnpluggedPhoneDoesNotComeBackFromTheCache() {
        let start = Date()
        let first = Monitor.updatedInventory(cached: nil, serials: [],
                                             listing: .init { [self.phone("A"), self.phone("B")] }, now: start)
        XCTAssertEqual(first.ios.map(\.udid), ["A", "B"])
        let read = Monitor.PhysicalDeviceListing { [self.phone("B")] }
        _ = try? read.devices()
        let second = Monitor.updatedInventory(cached: first, serials: [], listing: read,
                                              now: start.addingTimeInterval(2))
        XCTAssertEqual(second.takenAt, start, "期限を延ばすと引き直しが来なくなる")
        let failed = Monitor.PhysicalDeviceListing { throw ReadFailure() }
        _ = try? failed.devices()
        let third = Monitor.updatedInventory(cached: second, serials: [], listing: failed,
                                             now: start.addingTimeInterval(4))
        XCTAssertEqual(third.ios.map(\.udid), ["B"])
    }

    /// 控えだけで足りる周期は一覧を読まない
    func testInventoryWithinTheTTLDoesNotReadTheListing() {
        let start = Date()
        let cached = Monitor.PhysicalInventory(ios: [phone("A")], androidNames: [:], takenAt: start)
        let listing = Monitor.PhysicalDeviceListing { XCTFail("期限内に読んだ"); return [] }
        XCTAssertEqual(Monitor.updatedInventory(cached: cached, serials: [], listing: listing,
                                                now: start.addingTimeInterval(1)).ios.map(\.udid), ["A"])
    }

    /// 読めない状態は始まりと終わりだけ言う(毎周期言わない・読まなかった周期を回復と言わない)
    func testUnreadListingIsReportedOnlyWhenItStartsAndEnds() {
        var unread = false
        XCTAssertNil(Monitor.listingTransitionLine(result: .success([]), unread: &unread))
        let began = Monitor.listingTransitionLine(result: .failure(ReadFailure()), unread: &unread)
        XCTAssertTrue(began?.contains("Could not read the list of physical iOS devices") == true, began ?? "nil")
        XCTAssertNil(Monitor.listingTransitionLine(result: .failure(ReadFailure()), unread: &unread))
        XCTAssertNil(Monitor.listingTransitionLine(result: nil, unread: &unread))
        let ended = Monitor.listingTransitionLine(result: .success([]), unread: &unread)
        XCTAssertTrue(ended?.contains("readable again") == true, ended ?? "nil")
        XCTAssertNil(Monitor.listingTransitionLine(result: .success([]), unread: &unread))
    }

    func testUnreadListingDoesNotTurnAKnownPhoneOffline() {
        let target = physicalTarget("a", udid: udid)
        var confirmed: [String: ConfirmedDeviceState] = [:]
        let read = Monitor.PhysicalDeviceListing { [self.phone(self.udid)] }
        _ = Monitor.debounce([iosState(target, listing: read)], confirmed: &confirmed, onDowngrade: { _ in })
        let unread = Monitor.PhysicalDeviceListing { throw ReadFailure() }
        for _ in 0..<(Monitor.connectedDowngradeMissThreshold + 1) {
            let states = Monitor.debounce([iosState(target, listing: unread)], confirmed: &confirmed,
                                          onDowngrade: { _ in })
            XCTAssertEqual(states.first?.state, "booted")
            XCTAssertEqual(states.first?.iosUdid, udid)
        }
    }

    /// 読めた一覧に居なければ従来どおり offline(読めなかった周期の扱いを広げない)
    func testReadListingWithoutThePhoneIsOffline() {
        let target = physicalTarget("a", udid: udid)
        var confirmed: [String: ConfirmedDeviceState] = [:]
        let read = Monitor.PhysicalDeviceListing { [self.phone(self.udid)] }
        _ = Monitor.debounce([iosState(target, listing: read)], confirmed: &confirmed, onDowngrade: { _ in })
        let gone = Monitor.PhysicalDeviceListing { [] }
        let states = Monitor.debounce([iosState(target, listing: gone)], confirmed: &confirmed, onDowngrade: { _ in })
        XCTAssertEqual(states.first?.state, "offline")
    }

    func testInventoryKeepsThePreviousPhonesWhenTheListingFails() {
        let cached = [phone("A")]
        XCTAssertEqual(Monitor.inventoryIOS(listed: .failure(ReadFailure()), cached: cached).map(\.udid), ["A"])
        XCTAssertEqual(Monitor.inventoryIOS(listed: .success([phone("B"), phone("C", connected: false)]),
                                            cached: cached).map(\.udid), ["B"])
        XCTAssertEqual(Monitor.inventoryIOS(listed: .success([]), cached: cached).map(\.udid), [])
    }
}
