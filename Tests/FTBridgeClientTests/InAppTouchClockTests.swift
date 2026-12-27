// in-app のタップの直後の XCUITest の長押し・ダブルタップは、間隔を空けてから送る

import XCTest
@testable import FTBridgeClient
import FTCore

final class InAppTouchClockTests: XCTestCase {
    override func tearDown() { InAppTouchClock.resetForTests() }

    private func seconds(_ body: () async throws -> Void) async rethrows -> Double {
        let start = ContinuousClock().now
        try await body()
        return Double(DurationConversion.milliseconds(ContinuousClock().now - start)) / 1000
    }

    func testAPressRightAfterAnInAppTapWaits() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        let xcuitest = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost, bundleID: "com.example.target", physicalUDID: nil)
        try await xcuitest.press(x: 1, y: 1, duration: 0.1)   // 付け直しの往復を先に済ませる
        for touch in ["press", "pressRef", "hold", "doubleTap"] {
            InAppTouchClock.noteTap()
            let waited = try await seconds {
                switch touch {
                case "press": try await xcuitest.press(x: 1, y: 1, duration: 0.1)
                case "pressRef": try await xcuitest.press(ref: 1, duration: 0.1)
                case "hold": try await xcuitest.hold(x: 1, y: 1, duration: 0.1)
                default: try await xcuitest.doubleTap(x: 1, y: 1)
                }
            }
            XCTAssertGreaterThanOrEqual(waited, InAppTouchClock.seconds - 0.02, touch)
        }
    }

    /// 縮めると React Native の長押しが黙って失われる(根拠の実測は `InAppTouchClock.seconds` の doc)
    func testTheGapIsPinned() { XCTAssertEqual(InAppTouchClock.seconds, 0.75) }

    func testNoWaitWithoutAnInAppTap() async {
        InAppTouchClock.resetForTests()
        let waited = await seconds { await InAppTouchClock.separate() }
        XCTAssertLessThan(waited, 0.2)
    }

    /// in-app の指を置く手は全部、時刻を控える
    func testEveryInAppTapIsNoted() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTBridgeClient/InAppDriver.swift"), encoding: .utf8)
        for signature in ["func tap(ref: Int)", "func tap(x: Double, y: Double)", "func doubleTap(x: Double, y: Double)"] {
            let start = try XCTUnwrap(source.range(of: "public " + signature), signature)
            let end = try XCTUnwrap(source[start.upperBound...].range(of: "\n    }\n"), signature)
            XCTAssertTrue(source[start.upperBound..<end.lowerBound].contains("InAppTouchClock.noteTap()"), signature)
        }
    }
}
