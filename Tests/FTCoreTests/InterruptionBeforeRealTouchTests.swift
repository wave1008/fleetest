// in-app が何も送らずに断った tap を XCUITest へ回す途中で、宣言された割り込みが見えたら、送らずに閉じて1回だけやり直すこと

import XCTest
@testable import FTCore

final class InterruptionBeforeRealTouchTests: XCTestCase {

    /// in-app 役と XCUITest 役が見る1つの画面。行への最初の押しの瞬間に、別ウィンドウの案内が湧く
    private final class Screen: @unchecked Sendable {
        var overlay = false
        /// 案内を閉じた後の押しでも、また湧く
        var comesBack = false
        var rowTaps = 0
        var closeTaps = 0
        var realTouches = 0
        let refusal: DriverError
        var realTouchError: Error?
        init(refusal: DriverError) { self.refusal = refusal }

        func tree() -> SnapshotResponse {
            func el(_ ref: Int, _ id: String, _ y: Double) -> ElementInfo {
                ElementInfo(ref: ref, type: "button", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 100, y: y, width: 200, height: 44), depth: 1, inOverlayWindow: ref == 1 ? nil : true)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                    elements: [el(1, "row", 400)] + (overlay ? [el(2, "promo", 200), el(3, "close", 600)] : []),
                                    truncatedCount: 0,
                                    overlayWindowFrames: overlay ? [FTRect(x: 0, y: 0, width: 402, height: 874)] : nil)
        }
    }

    private final class Side: AppDriver, @unchecked Sendable {
        let screen: Screen
        let isInApp: Bool
        init(_ screen: Screen, isInApp: Bool) { self.screen = screen; self.isInApp = isInApp }
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse { screen.tree() }
        func tap(ref: Int) async throws {
            guard isInApp else { screen.realTouches += 1; return }
            if ref == 3 { screen.closeTaps += 1; screen.overlay = false; return }
            screen.rowTaps += 1
            guard screen.rowTaps == 1 || screen.comesBack else { return }
            screen.overlay = true
            throw screen.refusal
        }
        func tap(x: Double, y: Double) async throws {
            screen.realTouches += 1
            if let error = screen.realTouchError { throw error }
        }
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws { screen.realTouches += 1 }
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private let elsewhere = DriverError.realTouchElsewhere(detail: "lands on another view")

    private func tapRow(_ screen: Screen, declared: Bool = true, waitSeconds: Double = 1) async -> StepOutcome {
        let executor = StepExecutor(driver: Side(screen, isInApp: true), typeDriver: Side(screen, isInApp: false),
                                    isAndroid: false, tunables: RunTunables())
        if declared { executor.interruptHandlers = [.init(detect: FlowLocator(id: "promo"), dismiss: FlowLocator(id: "close"))] }
        return await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row"), timeout: waitSeconds))
    }

    /// どちらの断り(中心が別の view・activate 不発の 501)でも、閉じてから押し直す。XCUITest からは何も送らない。待ちの予算が 0 でも1回は
    func testADeclaredInterruptionSeenBeforeTheRealTouchIsClosedAndTheTapIsRepeated() async {
        for refusal in [elsewhere, DriverError.badResponse(status: 501, body: "activate did not fire")] {
            for waitSeconds in [1.0, 0] {
                let screen = Screen(refusal: refusal)
                let outcome = await tapRow(screen, waitSeconds: waitSeconds)
                guard case .passed = outcome.status else { XCTFail("\(refusal): \(outcome.status)"); continue }
                XCTAssertEqual(screen.closeTaps, 1)
                XCTAssertEqual(screen.rowTaps, 2)
                XCTAssertEqual(screen.realTouches, 0)
                XCTAssertTrue((outcome.driverFallback ?? "").contains("dismissed the interruption id=promo"), outcome.driverFallback ?? "nil")
            }
        }
    }

    /// 宣言が無ければ、閉じずに今までどおり断る
    func testAnUndeclaredOverlayIsStillRefused() async {
        let screen = Screen(refusal: elsewhere)
        let outcome = await tapRow(screen, declared: false)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("under an overlay window drawn above the app, so nothing was sent"), message)
        XCTAssertEqual([screen.closeTaps, screen.rowTaps, screen.realTouches], [0, 1, 0])
    }

    /// やり直しは1つの手で1回だけ
    func testTheTapIsRepeatedOnlyOnce() async {
        let screen = Screen(refusal: elsewhere)
        screen.comesBack = true
        let outcome = await tapRow(screen)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual([screen.closeTaps, screen.rowTaps, screen.realTouches], [1, 2, 0])
    }

    /// XCUITest へ送った後の失敗は、割り込みが見えていても送り直さない(届いたか分からない)
    func testNothingIsRepeatedOnceTheRealTouchWasSent() async {
        let screen = Screen(refusal: elsewhere)
        screen.realTouchError = DriverError.bridgeUnreachable(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "timed out")
        let executor = StepExecutor(driver: Side(screen, isInApp: true), typeDriver: NoOverlaySide(screen), isAndroid: false, tunables: RunTunables())
        executor.interruptHandlers = [.init(detect: FlowLocator(id: "promo"), dismiss: FlowLocator(id: "close"))]
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row"), timeout: 1))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(screen.realTouches, 1)
        XCTAssertEqual(screen.rowTaps, 1)
    }

    /// 送る前の読みには案内が写っていない(送った後に湧いた)
    private final class NoOverlaySide: AppDriver, @unchecked Sendable {
        let screen: Screen
        init(_ screen: Screen) { self.screen = screen }
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            screen.overlay = false
            defer { screen.overlay = true }
            return screen.tree()
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {
            screen.realTouches += 1
            if let error = screen.realTouchError { throw error }
        }
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }
}
