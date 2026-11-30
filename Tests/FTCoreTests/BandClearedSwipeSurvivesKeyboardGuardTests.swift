// 下端のジェスチャ帯から寄せた払いの軌跡が、続くキーボード避け(`guardingKeyboardIn:`)で元の軌跡へ戻らない。
// 破ると: 注記は「帯より上へ寄せた」と言うのに帯の中を払い、Pixel 3a で前のアプリへ切り替わって ✅(E2EY-CMP の #shelf_4)

import XCTest
@testable import FTCore

private final class BandSwipeDriver: AppDriver {
    private(set) var swipePaths: [FTSwipePath?] = []
    let screen = FTRect(x: 0, y: 0, width: 1080, height: 2220)
    var pointScale: Double = 2.75   // Pixel 3a の px/dp
    private(set) var bandQueries = 0

    func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? {
        bandQueries += 1
        return (left: 78, right: 78, bottom: 88)
    }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipePaths.append(path) }
    func swipe(_ direction: FTSwipeDirection) async throws { swipePaths.append(nil) }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0, keyboardShown: false, keyboardFrame: nil)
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

final class BandClearedSwipeSurvivesKeyboardGuardTests: XCTestCase {
    /// Pixel 3a の実測の形: 帯 [2132, 2220)・棚 (0,2093 1080x83) = 帯より上に 39px
    func testTheMovedPathIsWhatIsSentWhenTheKeyboardGuardRuns() async throws {
        let driver = BandSwipeDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        let shelf = FTRect(x: 0, y: 2093, width: 1080, height: 83)
        let path = FTSwipePath(fromX: 162, fromY: 2134.5, toX: 918, toY: 2134.5, region: shelf)
        sut.lastScrollPathScreen = (path, driver.screen)
        var phase = StepExecutor.PhaseAccumulator()
        let noKeyboard = try await driver.snapshot()
        _ = try await sut.swipeWithFallback(.right, intent: .search, path: path, guardingKeyboardIn: noKeyboard,
                                            step: FlowStep(), phase: &phase)
        let sent = try XCTUnwrap(driver.swipePaths.first ?? nil)
        XCTAssertEqual(sent.fromY, (2093 + 2132) / 2, "寄せた軌跡がキーボード避けで元へ戻った")
        XCTAssertLessThan(sent.fromY, 2132)
        XCTAssertTrue(sut.swipeBridgeNoteThisStep?.contains(StepExecutor.scrollStartBottomBandNote) == true)
    }

    /// 始点が帯の高さの上限(48dp)より上の払いは帯を問い合わせない(横向きは帯を控えないので、払うたびに dumpsys を撃っていた)
    func testASwipeFarAboveTheBottomDoesNotQueryTheBand() async throws {
        let driver = BandSwipeDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        let list = FTRect(x: 0, y: 400, width: 1080, height: 1200)
        let path = FTSwipePath(fromX: 540, fromY: 1400, toX: 540, toY: 600, region: list)
        sut.lastScrollPathScreen = (path, driver.screen)
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await sut.swipeWithFallback(.up, intent: .search, path: path, guardingKeyboardIn: try await driver.snapshot(),
                                            step: FlowStep(), phase: &phase)
        XCTAssertEqual(driver.bandQueries, 0)
        XCTAssertEqual(driver.swipePaths.first??.fromY, 1400)
    }

    /// 密度が読めない回(AndroidDriver は 1 を返す)は篩わずに帯を問い合わせる(48px の篩いは実際の帯 88px より細い)
    func testUnknownDensityStillQueriesTheBandForAStartInsideIt() async throws {
        let driver = BandSwipeDriver()
        driver.pointScale = 1
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        let shelf = FTRect(x: 0, y: 2093, width: 1080, height: 83)
        let path = FTSwipePath(fromX: 162, fromY: 2140, toX: 918, toY: 2140, region: shelf)
        sut.lastScrollPathScreen = (path, driver.screen)
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await sut.swipeWithFallback(.right, intent: .search, path: path, guardingKeyboardIn: try await driver.snapshot(),
                                            step: FlowStep(), phase: &phase)
        XCTAssertEqual(driver.bandQueries, 1)
        XCTAssertLessThan(try XCTUnwrap(driver.swipePaths.first ?? nil).fromY, 2132)
    }
}
