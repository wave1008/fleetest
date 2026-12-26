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

    /// AVD 名が読めない回は、adb の一覧を読めて serial が無いと確かめたときだけ断る
    func testGoneEmulatorIsRefusedOnlyWhenADBConfirmsIt() throws {
        func message(startAVD: String? = "Pixel_A", currentAVD: String? = nil, overSSH: Bool = false,
                     listed: Set<String>?) -> String? {
            ApiLiveServe.androidGoneMessage(serial: "emulator-5554", startAVD: startAVD, currentAVD: currentAVD,
                                            overSSH: overSSH, listedSerials: { listed })
        }
        let gone = try XCTUnwrap(message(listed: ["emulator-5556"]))
        XCTAssertTrue(gone.hasPrefix("emulator-5554 (Pixel_A) is no longer listed by adb"), gone)
        XCTAssertNil(message(listed: ["emulator-5554"]))
        XCTAssertNil(message(listed: nil))
        XCTAssertNil(message(startAVD: nil, listed: []))
        XCTAssertNil(message(currentAVD: "Pixel_A", listed: []))
        XCTAssertNil(message(overSSH: true, listed: []))
    }

    func testServeAsksADBWhenTheEmulatorIsUnreadable() throws {
        XCTAssertTrue(try liveSource().contains("?? Self.androidGoneMessage(serial: androidSerial,"))
    }

    /// 入れ替わりを断ったら、撃たずに応答を返して終わる(残ると、同じデバイスを開き直しても毎回断る)
    func testSwappedEmulatorEndsTheServeAfterAnswering() throws {
        let text = try liveSource()
        let start = try XCTUnwrap(text.range(of: "let refusal = Self.androidSwappedMessage("))
        let end = try XCTUnwrap(text.range(of: "\n            }\n", range: start.upperBound..<text.endIndex))
        let branch = text[start.upperBound..<end.lowerBound]
        let answer = try XCTUnwrap(branch.range(of: "emitRefusal("))
        let done = try XCTUnwrap(branch.range(of: "noteCommandEnd()"))
        let leave = try XCTUnwrap(branch.range(of: "break"))
        XCTAssertLessThan(answer.lowerBound, leave.lowerBound)
        XCTAssertLessThan(done.lowerBound, leave.lowerBound)
    }

    /// 断りは操作の結果と観測の2行で答える(観測が無いと拡張が時間切れまで待つ)
    func testRefusalAnswersBothEvents() throws {
        let text = try liveSource()
        let start = try XCTUnwrap(text.range(of: "private func emitRefusal("))
        let end = try XCTUnwrap(text.range(of: "\n    }\n", range: start.upperBound..<text.endIndex))
        let body = text[start.upperBound..<end.lowerBound]
        XCTAssertTrue(body.contains("emitLine(ApiLiveActionResultEvent("))
        XCTAssertTrue(body.contains("emitLine(ApiLiveSnapshotEvent("))
    }

    private func liveSource() throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest/ApiLiveCommand.swift"), encoding: .utf8)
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
