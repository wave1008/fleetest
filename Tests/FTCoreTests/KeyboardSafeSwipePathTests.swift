// path の無い払いがキーボードの上を通らない(Android の滑らせ入力で単語が欄へ入る)ことの固定。
// swipeWithFallback に木を渡す呼び手(`guardingKeyboardIn:`)が漏れていないかの走査も持つ。

import XCTest
@testable import FTCore

private final class KeyboardSwipeDriver: AppDriver {
    private(set) var swipePaths: [FTSwipePath?] = []
    private(set) var hideKeyboardCalls = 0
    var keyboardFrame: FTRect?

    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipePaths.append(path) }
    func swipe(_ direction: FTSwipeDirection) async throws { swipePaths.append(nil) }
    func hideKeyboard() async throws { hideKeyboardCalls += 1; keyboardFrame = nil }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2340, height: 1080),
                         elements: [], truncatedCount: 0, keyboardShown: keyboardFrame != nil, keyboardFrame: keyboardFrame)
    }
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

final class KeyboardSafeSwipePathTests: XCTestCase {
    private func snapshot(keyboard: FTRect?) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2340, height: 1080),
                         elements: [], truncatedCount: 0, keyboardShown: keyboard != nil, keyboardFrame: keyboard)
    }

    private func run(keyboard: FTRect?, driver: KeyboardSwipeDriver) async throws {
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await sut.swipeWithFallback(.up, intent: .search, path: nil, guardingKeyboardIn: snapshot(keyboard: keyboard),
                                            step: FlowStep(), phase: &phase)
    }

    func testKeyboardOnScreenGivesAPathAboveIt() async throws {
        let driver = KeyboardSwipeDriver()
        let keyboard = FTRect(x: 0, y: 344, width: 2340, height: 736)
        try await run(keyboard: keyboard, driver: driver)
        let sent = try XCTUnwrap(driver.swipePaths.first ?? nil, "path 無しのまま全画面の払いを撃った")
        XCTAssertLessThan(max(sent.fromY, sent.toY), keyboard.y, "軌跡がキーボードの帯に入った")
        XCTAssertEqual(driver.hideKeyboardCalls, 0)
    }

    func testBandTooNarrowClosesTheKeyboardInstead() async throws {
        let driver = KeyboardSwipeDriver()
        let keyboard = FTRect(x: 0, y: 20, width: 2340, height: 1060)
        driver.keyboardFrame = keyboard
        try await run(keyboard: keyboard, driver: driver)
        XCTAssertEqual(driver.hideKeyboardCalls, 1, "軌跡を作れない帯でキーボードを閉じなかった")
    }

    func testNoKeyboardLeavesThePathAlone() async throws {
        let driver = KeyboardSwipeDriver()
        try await run(keyboard: nil, driver: driver)
        XCTAssertEqual(driver.swipePaths.count, 1)
        XCTAssertNil(driver.swipePaths[0])
        XCTAssertEqual(driver.hideKeyboardCalls, 0)
    }

    /// 木を渡さない呼び手は、flick の path 無しの落ち先(木が手元に無い汎用スワイプ)の1本だけ
    func testEverySwipeWithFallbackCallerPassesTheSnapshot() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTCore")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("StepExecutor") && $0.hasSuffix(".swift") }
        var unguarded: [String] = []
        for file in files {
            let text = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
            var from = text.startIndex
            while let hit = text.range(of: "try await swipeWithFallback(", range: from..<text.endIndex) {
                let window = String(text[hit.upperBound...].prefix(500))
                let body = window.components(separatedBy: "phase: &phase").first ?? window
                if !body.contains("guardingKeyboardIn:") { unguarded.append(file) }
                from = hit.upperBound
            }
        }
        // ScrollSearch の1本はキーボードが出ていない回だけ撃つ container-redirect(`!KeyboardWait.isShown` の門の内側)
        XCTAssertEqual(unguarded.sorted(), ["StepExecutor+DirectActions.swift", "StepExecutor+ScrollSearch.swift"], "木を渡さない呼び手が増えた/減った: \(unguarded)")
    }
}
