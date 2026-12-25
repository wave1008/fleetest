import XCTest
@testable import fleetest

/// live serve が宛先の取り違えを検知して断る回の振る舞い
final class ApiLiveRefusalTests: XCTestCase {

    func testSwappedEmulatorIsRefusedAndUnknownIsNot() throws {
        let message = try XCTUnwrap(ApiLiveServe.androidSwappedMessage(
            serial: "emulator-5554", startAVD: "Pixel_A", currentAVD: "Pixel_B"))
        XCTAssertTrue(message.hasPrefix("emulator-5554 is now Pixel_B, not Pixel_A"))
        XCTAssertNil(ApiLiveServe.androidSwappedMessage(serial: "s", startAVD: "Pixel_A", currentAVD: "Pixel_A"))
        XCTAssertNil(ApiLiveServe.androidSwappedMessage(serial: "s", startAVD: nil, currentAVD: "Pixel_B"))
        XCTAssertNil(ApiLiveServe.androidSwappedMessage(serial: "s", startAVD: "Pixel_A", currentAVD: nil))
    }

    /// 乗り換えられなかった回は、前のドライバで追従も観測もせずに次の命令へ進む
    func testRefusalWithoutRerouteDoesNotTouchThePreviousDriver() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest/ApiLiveCommand.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let start = try XCTUnwrap(text.range(of: "guard let resolved = try? await makeLiveDriver(), resolved.1 != port else {"))
        let end = try XCTUnwrap(text.range(of: "continue", range: start.upperBound..<text.endIndex))
        let branch = text[start.upperBound..<end.lowerBound]
        XCTAssertTrue(branch.contains("emitRefusal("), "断った事実を返すこと")
        XCTAssertFalse(branch.contains("followFrontmost("))
        XCTAssertFalse(branch.contains("emitObservation("))
    }
}
