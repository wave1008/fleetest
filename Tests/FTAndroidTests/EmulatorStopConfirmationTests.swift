// Emulator の停止と起動が、停止を確かめられないまま2つ目を起こさないこと。

import XCTest
@testable import FTAndroid

final class EmulatorStopConfirmationTests: XCTestCase {

    func testAnUnreadableListingIsNotReadAsGone() {
        XCTAssertTrue(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: nil))
        XCTAssertTrue(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: ["emulator-5554"]))
        XCTAssertFalse(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: ["emulator-5556"]))
        XCTAssertFalse(ProfileWorkerFactory.emulatorStillListed(serial: "emulator-5554", listed: []))
    }

    /// 停止待ちの2箇所(待つ間・待ち切った後)がこの判定を通ること
    func testTheRestartWaitsOnThisJudgement() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/FTAndroid/ProfileWorkerFactory.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "static func stopAndStartEmulator("))
        let end = try XCTUnwrap(source.range(of: "DeviceBooter.startEmulator(", range: start.upperBound..<source.endIndex))
        let body = String(source[start.lowerBound..<end.lowerBound])
        XCTAssertEqual(body.components(separatedBy: "emulatorStillListed(serial: serial").count - 1, 2)
        XCTAssertEqual(body.components(separatedBy: "allEmulatorSerials()").count - 1, 2, "判定を通らない一覧の読みがある")
    }
}
