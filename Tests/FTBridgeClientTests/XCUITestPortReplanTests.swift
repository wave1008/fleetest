// 撃つ前に別の台の in-app ブリッジが XCUITest の計画ポートに居ると分かったときの計画し直し。
// 待受の判定(lsof)は純粋関数と注入口で避け、デバイス不要で固定する。

import XCTest
@testable import FTBridgeClient

final class XCUITestPortReplanTests: XCTestCase {
    private var repoRoot: URL!
    private let sim = SimDeviceInfo(udid: "2105CD5F-248C-443F-8977-D591A799D855", name: "iPhone Duo", os: "iOS 27.2", booted: true)

    override func setUpWithError() throws {
        repoRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ftbridge-replan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: repoRoot.appendingPathComponent(".fleetest"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: repoRoot) }

    private func command(udid: String) -> String {
        "/Users/u/Library/Developer/CoreSimulator/Devices/\(udid)/data/Containers/Bundle/Application/X/App.app/App"
    }

    func testAnotherDevicesInAppIsNamed() {
        XCTAssertEqual(PortHolder.anotherDevicesInAppUDID(
            command: command(udid: "0A86B915-626B-40E7-A17B-BA8F0BEA1A8E"), ownerUDID: "2105CD5F-248C-443F-8977-D591A799D855"), "0A86B915-626B-40E7-A17B-BA8F0BEA1A8E")
    }

    func testSameDeviceInAppIsNotAnotherDevices() {
        XCTAssertNil(PortHolder.anotherDevicesInAppUDID(
            command: command(udid: "2105CD5F-248C-443F-8977-D591A799D855"), ownerUDID: "2105CD5F-248C-443F-8977-D591A799D855"))
    }

    func testNonInAppHoldersAreNotNamed() {
        XCTAssertNil(PortHolder.anotherDevicesInAppUDID(
            command: "/usr/bin/xcodebuild test-without-building -xctestrun /x/FleetestRunner-8140.xctestrun",
            ownerUDID: "2105CD5F-248C-443F-8977-D591A799D855"))
        // Simulator 内でもアプリ本体でないもの(Bundle 配下でない)は in-app と読まない
        XCTAssertNil(PortHolder.anotherDevicesInAppUDID(
            command: "/Users/u/Library/Developer/CoreSimulator/Devices/0A86B915-626B-40E7-A17B-BA8F0BEA1A8E/data/Library/x",
            ownerUDID: "2105CD5F-248C-443F-8977-D591A799D855"))
    }

    func testReplanAvoidsHeldAndPlannedPorts() throws {
        let provisioner = BridgeProvisioner(repoRoot: repoRoot, portRange: 8140...8143,
                                            portHeldByAnotherDevice: { _, _ in false })
        provisioner.plannedPorts.withLock { $0 = [8141] }
        let replanned = try provisioner.replanXCUITestPort(sim: sim, heldPort: 8140)
        XCTAssertEqual(replanned.port, 8142)
        XCTAssertFalse(replanned.reclaimInApp)
        XCTAssertTrue(provisioner.plannedPorts.withLock { $0.contains(8142) && $0.contains(8140) })
        // 続けて計画し直しても同じポートを渡さない
        XCTAssertEqual(try provisioner.replanXCUITestPort(sim: sim, heldPort: 8140).port, 8143)
    }

    func testReplanSkipsPortRecordedForAnotherDevice() throws {
        try "0A86B915-626B-40E7-A17B-BA8F0BEA1A8E com.example.app".write(
            to: repoRoot.appendingPathComponent(".fleetest/bridge-8141.inapp"), atomically: true, encoding: .utf8)
        let provisioner = BridgeProvisioner(repoRoot: repoRoot, portRange: 8140...8142,
                                            portHeldByAnotherDevice: { _, _ in false })
        XCTAssertEqual(try provisioner.replanXCUITestPort(sim: sim, heldPort: 8140).port, 8142)
    }

    func testReplanFailsWhenNoFreePort() {
        let provisioner = BridgeProvisioner(repoRoot: repoRoot, portRange: 8140...8140,
                                            portHeldByAnotherDevice: { _, _ in false })
        XCTAssertThrowsError(try provisioner.replanXCUITestPort(sim: sim, heldPort: 8140))
    }

    /// 配線: .foreign の枝が同じ台の in-app を計画し直しの対象にしない・1回だけ(replanned)・物理は対象外
    func testExecuteBridgeWiringIsPinned() throws {
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(
            of: "Tests/FTBridgeClientTests/XCUITestPortReplanTests.swift",
            with: "Sources/FTBridgeClient/BridgeProvisioner+ExecuteBridge.swift"), encoding: .utf8)
        XCTAssertTrue(src.contains("!replanned, !sim.physical,"))
        XCTAssertTrue(src.contains("PortHolder.anotherDevicesInAppUDID(port: port, ownerUDID: sim.udid)"))
        XCTAssertTrue(src.contains("escalating: true, replanned: true)"))
    }
}
