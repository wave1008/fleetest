// keyevent のコマンドが打ち切られた回: 端末が adb に答え、対象アプリが前面だと確かめられたらブリッジの不達に数えない

import FTCore
import XCTest
@testable import FTAndroid

final class KeyeventCutOffWhileAppInFrontTests: XCTestCase {
    private var dir: URL!
    private var serial: String!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ft-keyevent-cut-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        serial = "fake-\(UUID().uuidString.prefix(8))"
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-android-\(serial!).json"))
    }

    private func backError(keyExit: Int32, front: String, dumpsysExit: Int = 0) async throws -> DriverError {
        let url = dir.appendingPathComponent("adb")
        try """
        #!/bin/sh
        case "$*" in
        *keyevent*) echo 'adb did not complete'; exit \(keyExit);;
        *dumpsys*) echo '  Window #1 Window{c u0 \(front)/\(front).Main}:'; echo '    isVisible=true'; exit \(dumpsysExit);;
        *) exit 1;;
        esac
        """.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        let driver = AndroidDriver(serial: serial, adbPath: url.path)
        driver.currentPackage = "com.app"
        do { try await driver.back() } catch let error as DriverError { return error }
        XCTFail("back() が失敗しなかった")
        throw CancellationError()
    }

    func testCutOffWithTheAppInFrontIsNotAnUnreachableBridge() async throws {
        let error = try await backError(keyExit: SandboxBroker.didNotCompleteStatus, front: "com.app")
        guard case .deliveryUnknown = error else { return XCTFail("\(error)") }
        XCTAssertTrue(error.deliveryIsUnknown)
        XCTAssertEqual(StepFailureKind.of(thrown: error), .driverError, "振り直しの対象に数えている")
        XCTAssertTrue(error.localizedDescription.contains("com.app is in front"), error.localizedDescription)
    }

    /// 代行の時間切れは期限いっぱいかかってから 127 で返る。端末のシェルの「コマンドが無い」127 は即座に返る
    func testOnlyASlow127IsABrokerTimeout() {
        XCTAssertTrue(AndroidDriver.brokerCutItOff(status: 127, elapsed: 15.01, timeout: 15))
        XCTAssertFalse(AndroidDriver.brokerCutItOff(status: 127, elapsed: 0.2, timeout: 15))
        XCTAssertFalse(AndroidDriver.brokerCutItOff(status: 1, elapsed: 15.01, timeout: 15))
    }

    func testOtherFailuresStayUnreachable() async throws {
        let cut = SandboxBroker.didNotCompleteStatus
        for (exit, front, dumpsys) in [(cut, "com.other", 0), (cut, "com.app", 1), (1, "com.app", 0), (255, "com.app", 0)] {
            let error = try await backError(keyExit: exit, front: front, dumpsysExit: dumpsys)
            guard case .bridgeUnreachable = error else { XCTFail("\(exit) \(front) \(dumpsys): \(error)"); continue }
            XCTAssertEqual(StepFailureKind.of(thrown: error), .driverUnreachable)
        }
    }
}
