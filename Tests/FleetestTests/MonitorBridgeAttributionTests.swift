// モニターがブリッジを Simulator に結び付ける規則(同名の台が2台ある機械で別の台を connected にしない)

import XCTest
@testable import FTBridgeClient
@testable import FTCore
@testable import fleetest

final class MonitorBridgeAttributionTests: XCTestCase {

    private let catalog = [
        SimDeviceInfo(udid: "AAAA", name: "iPhone 17", os: "iOS 27.0", booted: true),
        SimDeviceInfo(udid: "BBBB", name: "iPhone 17", os: "iOS 27.0", booted: true),
    ]

    private func status(udid: String?, bridge: String) -> StatusResponse {
        StatusResponse(ready: true, device: "iPhone 17", osVersion: "27.0", sessionBundleID: nil,
                       bridge: bridge, udid: udid)
    }

    private func port(of udid: String, _ statuses: [UInt16: StatusResponse],
                      catalog: [SimDeviceInfo]? = nil) -> UInt16? {
        ApiMonitorCommand.iosState(
            target: MonitorTarget(platform: "ios", spec: DeviceSpec(name: "iPhone 17", udid: udid)),
            catalog: catalog ?? self.catalog, bridgeStatuses: statuses,
            listing: ApiMonitorCommand.PhysicalDeviceListing(read: { [] }), hardwareUDID: nil,
            iosBridgePorts: [:]).iosPort
    }

    func testBridgeWithUDIDBelongsOnlyToThatSimulator() {
        let statuses: [UInt16: StatusResponse] = [8123: status(udid: "aaaa", bridge: "xcuitest")]
        XCTAssertEqual(port(of: "AAAA", statuses), 8123)
        XCTAssertNil(port(of: "BBBB", statuses))
    }

    func testTwoBridgesOfOneSimulatorPreferXCUITestEvenWithSameNames() {
        let statuses: [UInt16: StatusResponse] = [
            8123: status(udid: "AAAA", bridge: "inapp"), 8124: status(udid: "AAAA", bridge: "xcuitest"),
        ]
        XCTAssertEqual(port(of: "AAAA", statuses), 8124)
        XCTAssertNil(port(of: "BBBB", statuses))
    }

    func testBridgesWithoutUDIDKeepTheNameRule() {
        let statuses: [UInt16: StatusResponse] = [
            8123: status(udid: nil, bridge: "inapp"), 8124: status(udid: nil, bridge: "xcuitest"),
        ]
        XCTAssertNil(port(of: "AAAA", statuses), "同名が2台なら特定できない")
        XCTAssertEqual(port(of: "AAAA", statuses, catalog: [catalog[0]]), 8124)
    }
}
