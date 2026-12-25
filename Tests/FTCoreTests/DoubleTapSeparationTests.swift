import XCTest
@testable import FTCore

/// ダブルタップの前に、直前のタッチと続きの打に数えられない間隔を空ける
final class DoubleTapSeparationTests: XCTestCase {
    /// 根拠の実測は `DoubleTapSeparation.seconds` の doc。縮めると SwiftUI のダブルタップが黙って失われる
    func testWindowIsPinned() {
        XCTAssertEqual(DoubleTapSeparation.seconds, 0.35)
    }

    func testWaitsOnlyForTheRest() {
        XCTAssertEqual(DoubleTapSeparation.remaining(sinceLastTouchEnded: 0), 0.35, accuracy: 0.0001)
        XCTAssertEqual(DoubleTapSeparation.remaining(sinceLastTouchEnded: 0.1), 0.25, accuracy: 0.0001)
        XCTAssertEqual(DoubleTapSeparation.remaining(sinceLastTouchEnded: 0.35), 0)
        XCTAssertEqual(DoubleTapSeparation.remaining(sinceLastTouchEnded: 5), 0)
    }

    func testNoWaitWithoutAnEarlierTouch() {
        XCTAssertEqual(DoubleTapSeparation.remaining(sinceLastTouchEnded: nil), 0)
        XCTAssertEqual(DoubleTapSeparation.remaining(sinceLastTouchEnded: -1), 0)
    }

    /// ランナーは xcodebuild でしかコンパイルされないので、配線はソースで確かめる
    func testRunnerWaitsRightBeforeTheDoubleTapAndNotesEveryTouch() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/\(name)"), encoding: .utf8)
        }
        func body(_ text: String, from: String) throws -> String {
            let start = try XCTUnwrap(text.range(of: from)?.upperBound, from)
            let end = try XCTUnwrap(text[start...].range(of: "\n    }\n")?.lowerBound)
            return String(text[start..<end])
        }
        let router = try source("BridgeRouter.swift")
        let doubleTap = try body(router, from: "private func handleDoubleTap(")
        let wait = try XCTUnwrap(doubleTap.range(of: "CoordinatePinch.waitForSeparateTapRun()"))
        let send = try XCTUnwrap(doubleTap.range(of: "CoordinatePinch.synthesize("))
        XCTAssertLessThan(wait.lowerBound, send.lowerBound)
        let press = try body(router, from: "private func handlePress(_ body: Data)")
        XCTAssertTrue(press.contains("CoordinatePinch.noteTouchEnded()"))
        let pinch = try source("CoordinatePinch.swift")
        let sendBody = try body(pinch, from: "private static func send(")
        let done = try XCTUnwrap(sendBody.range(of: "done.wait("))
        let noted = try XCTUnwrap(sendBody.range(of: "noteTouchEnded()"))
        XCTAssertLessThan(done.lowerBound, noted.lowerBound)
    }
}
