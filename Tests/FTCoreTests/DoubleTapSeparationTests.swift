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

/// `gesture` の、どの指も触れていない休みで送信を分ける組み方
final class GestureIdleGapsTests: XCTestCase {
    func testFingersAreSplitOnlyWhereNoFingerIsDown() {
        let groups = GestureIdleGaps.groups([(1.2, 1.3), (0, 0.1), (0.5, 0.9), (0.7, 1.0)])
        XCTAssertEqual(groups.map(\.start), [0, 0.5, 1.2])
        XCTAssertEqual(groups.map(\.fingers), [[1], [2, 3], [0]])
        XCTAssertEqual(GestureIdleGaps.groups([(0, 1), (0.2, 0.3), (0.6, 0.8)]).map(\.fingers), [[0, 1, 2]],
                       "長く触れている指がある間は休みではない")
    }

    /// 1つの record に入れると XCTest が休みを詰める(ランナーが組に分けて送っていること)
    func testTheRunnerSendsGesturesThroughTheIdleGapSplit() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let router = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter.swift"), encoding: .utf8)
        let start = try XCTUnwrap(router.range(of: "private func handleGesture("))
        XCTAssertTrue(router[start.upperBound...].prefix(1500).contains("CoordinatePinch.synthesizeKeepingIdleGaps("))
    }

    func testTheWaitBeforeAGroupKeepsTheWrittenPause() throws {
        XCTAssertEqual(GestureIdleGaps.wait(start: 1.7, firstStart: 0.5, elapsed: 0.2), 1.0, accuracy: 0.0001)
        XCTAssertEqual(GestureIdleGaps.wait(start: 0.5, firstStart: 0.5, elapsed: 0), 0, "最初の組は待たない")
        XCTAssertEqual(GestureIdleGaps.wait(start: 1, firstStart: 0, elapsed: 1.4), 0, "過ぎていれば待たない")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/CoordinatePinch.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "static func synthesizeKeepingIdleGaps("))
        let body = source[start.upperBound...]
        let sleep = try XCTUnwrap(body.range(of: "Thread.sleep(forTimeInterval: GestureIdleGaps.wait("))
        let send = try XCTUnwrap(body.range(of: "try synthesize("))
        XCTAssertLessThan(sleep.lowerBound, send.lowerBound)
    }

    /// 2組目以降の失敗は、先の組が届いていることを言い、`reason`(= 届いていないと確定した印)を付けない
    func testAFailureAfterTheFirstGroupSaysTheEarlierFingersWereSent() throws {
        let message = GestureIdleGaps.partlySentMessage(sentFingers: 2, cause: "X")
        XCTAssertTrue(message.contains("the first 2 finger(s) were already sent"))
        XCTAssertTrue(message.hasSuffix("X"))
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/CoordinatePinch.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "catch let error as BridgeError where index > 0 {"))
        let body = source[start.upperBound...].prefix(260)
        XCTAssertTrue(body.contains("GestureIdleGaps.partlySentMessage("))
        XCTAssertFalse(body.contains("reason:"))
    }
}
