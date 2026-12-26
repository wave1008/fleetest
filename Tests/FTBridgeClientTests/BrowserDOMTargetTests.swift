import XCTest
@testable import FTBridgeClient
import FTCore

final class BrowserDOMTargetTests: XCTestCase {

    private let twins = [
        SimDeviceInfo(udid: "AAAA", name: "iPhone 17", os: "iOS 27.0", booted: true),
        SimDeviceInfo(udid: "BBBB", name: "iPhone 17", os: "iOS 27.0", booted: true),
    ]

    func testKnownSimulatorUDIDWinsWithoutAskingTheBridge() async {
        let client = BridgeClient(port: 1, simulatorUDID: "BBBB")
        let target = await client.browserDOMTarget()
        XCTAssertEqual(target, .simulator(udid: "BBBB"))
    }

    func testReportedUDIDWinsOverTheName() {
        let status = StatusResponse(ready: true, device: "iPhone 17", osVersion: "27.0", sessionBundleID: nil,
                                    udid: "BBBB")
        XCTAssertEqual(BridgeClient.resolveBrowserDOMTarget(status: status, simulators: { self.twins },
                                                            physicalDevices: { [] }),
                       .simulator(udid: "BBBB"))
    }
}
