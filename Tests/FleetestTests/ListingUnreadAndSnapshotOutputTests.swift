// 読めなかった一覧を「停止」と言わないことと、git の出力を丸ごと空にしないこと

import FTCore
import XCTest
@testable import fleetest

final class ListingUnreadAndSnapshotOutputTests: XCTestCase {
    private typealias Monitor = ApiMonitorCommand

    private func offline(_ platform: String, _ spec: DeviceSpec) -> DeviceRuntimeState {
        DeviceRuntimeState(target: MonitorTarget(platform: platform, spec: spec), state: "offline", detail: "",
                           iosPort: nil, androidSerial: nil)
    }

    func testAnUnreadListMarksOnlyTheDevicesItDecides() {
        let avd = offline("android", DeviceSpec(name: "Pixel", avd: "Pixel"))
        let simulator = offline("ios", DeviceSpec(name: "iPhone 17"))
        func mark(_ state: DeviceRuntimeState, sim: Bool = false, avd: Bool = false, serial: Bool = false) -> Bool {
            Monitor.markingListingUnread(state, simulatorUnread: sim, avdUnread: avd, serialUnread: serial).listingUnread
        }
        XCTAssertTrue(mark(avd, avd: true))
        XCTAssertTrue(mark(avd, serial: true))
        XCTAssertFalse(mark(avd, sim: true))
        XCTAssertTrue(mark(simulator, sim: true))
        XCTAssertFalse(mark(simulator, avd: true, serial: true))
        XCTAssertFalse(mark(avd))
    }

    func testTheMonitorMarksEveryRegisteredState() throws {
        XCTAssertTrue(try source("Sources/fleetest/ApiMonitorCommand+DeviceState.swift")
            .contains("return markingListingUnread(state, simulatorUnread: simRead.isFailure"))
    }

    func testAlignSnapshotKeepsUndecodableOutput() throws {
        XCTAssertFalse(try source("Sources/FTRemote/AlignSnapshot.swift").contains("String(data: "))
    }

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }
}
