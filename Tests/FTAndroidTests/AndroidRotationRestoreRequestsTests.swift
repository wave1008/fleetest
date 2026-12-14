// 子が打ち切られて回転の設定を戻せなかった Android の台を、ホストが控えへ戻す。

import XCTest
@testable import FTAndroid
@testable import FTCore

final class AndroidRotationRestoreRequestsTests: XCTestCase {

    private let start = AndroidRotationSettings(userRotation: 0, accelerometerRotation: 1)
    private let stuck = AndroidRotationSettings(userRotation: 1, accelerometerRotation: 0)

    private final class Device {
        var current: AndroidRotationSettings
        var writes: [AndroidRotationSettings] = []
        init(_ current: AndroidRotationSettings) { self.current = current }
    }

    private func run(_ device: Device, _ requests: AndroidRotationRestoreRequests, atRunEnd: Bool) -> String? {
        ProfileWorkerFactory.restoreAndroidRotation(
            label: "L", serial: "S", requests: requests, atRunEnd: atRunEnd,
            read: { device.current }, write: { device.writes.append($0); device.current = $0 })
    }

    /// 最初のシナリオの前に控えを取る(何も書かない)
    private func armed(_ device: Device) -> AndroidRotationRestoreRequests {
        let requests = AndroidRotationRestoreRequests()
        XCTAssertNil(run(device, requests, atRunEnd: false))
        XCTAssertTrue(device.writes.isEmpty)
        return requests
    }

    func testRequestedAndDifferentWritesBaseline() {
        let device = Device(start)
        let requests = armed(device)
        device.current = stuck
        requests.request(serial: "S")
        XCTAssertNotNil(run(device, requests, atRunEnd: false))
        XCTAssertEqual(device.writes, [start])
    }

    func testRequestedButSameDoesNotWrite() {
        let device = Device(start)
        let requests = armed(device)
        requests.request(serial: "S")
        XCTAssertNil(run(device, requests, atRunEnd: false))
        XCTAssertTrue(device.writes.isEmpty)
    }

    func testNoRequestDoesNotWriteBeforeScenario() {
        let device = Device(start)
        let requests = armed(device)
        device.current = stuck
        XCTAssertNil(run(device, requests, atRunEnd: false))
        XCTAssertTrue(device.writes.isEmpty)
    }

    func testRunEndWritesWithoutRequestWhenDifferent() {
        let device = Device(start)
        let requests = armed(device)
        device.current = stuck
        XCTAssertNotNil(run(device, requests, atRunEnd: true))
        XCTAssertEqual(device.writes, [start])
    }

    func testRunEndSameDoesNotWrite() {
        let device = Device(start)
        let requests = armed(device)
        XCTAssertNil(run(device, requests, atRunEnd: true))
        XCTAssertTrue(device.writes.isEmpty)
    }

    func testNoBaselineDoesNothing() {
        let requests = AndroidRotationRestoreRequests()
        let device = Device(stuck)
        var first = true
        // 最初の読みが失敗 = 控え無し
        let line = ProfileWorkerFactory.restoreAndroidRotation(
            label: "L", serial: "S", requests: requests, atRunEnd: false,
            read: { if first { first = false; throw DriverError.badResponse(status: 1, body: "x") }; return device.current },
            write: { device.writes.append($0) })
        XCTAssertNil(line)
        requests.request(serial: "S")
        XCTAssertNil(run(device, requests, atRunEnd: true))
        XCTAssertTrue(device.writes.isEmpty)
    }

    func testWriteFailureReportsAFact() {
        let device = Device(start)
        let requests = armed(device)
        device.current = stuck
        requests.request(serial: "S")
        let line = ProfileWorkerFactory.restoreAndroidRotation(
            label: "L", serial: "S", requests: requests, atRunEnd: false,
            read: { device.current }, write: { _ in throw DriverError.badResponse(status: 1, body: "boom") })
        XCTAssertTrue(line?.contains("could not restore") == true)
    }

    /// 書く順は user_rotation が先(`AndroidDriver.writeRotationSettings`)
    func testWriteOrderIsUserRotationFirstSourceScan() throws {
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(
            of: "Tests/FTAndroidTests/AndroidRotationRestoreRequestsTests.swift",
            with: "Sources/FTAndroid/AndroidDriver+Rotation.swift"), encoding: .utf8)
        let body = try XCTUnwrap(src.range(of: "func writeRotationSettings"))
        let tail = String(src[body.lowerBound...].prefix(400))
        let u = try XCTUnwrap(tail.range(of: "\"user_rotation\""))
        let a = try XCTUnwrap(tail.range(of: "\"accelerometer_rotation\""))
        XCTAssertLessThan(u.lowerBound, a.lowerBound)
    }
}
