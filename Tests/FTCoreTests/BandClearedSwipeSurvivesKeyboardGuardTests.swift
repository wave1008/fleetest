// 下端のジェスチャ帯から寄せた払いの軌跡が、続くキーボード避け(`guardingKeyboardIn:`)で元の軌跡へ戻らない。
// 破ると: 注記は「帯より上へ寄せた」と言うのに帯の中を払い、Pixel 3a で前のアプリへ切り替わって ✅(E2EY-CMP の #shelf_4)

import XCTest
@testable import FTCore

private final class BandSwipeDriver: AppDriver {
    private(set) var swipePaths: [FTSwipePath?] = []
    let screen = FTRect(x: 0, y: 0, width: 1080, height: 2220)
    var pointScale: Double = 2.75   // Pixel 3a の px/dp
    private(set) var bandQueries = 0
    private(set) var drags: [(fromY: Double, toY: Double)] = []
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        drags.append((fromY, toY))
    }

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

    /// 密度が読めない回(AndroidDriver は 1 を返す)の篩いは最大の段の見積もり(192px)で、実際の帯 88px の中の始点は問い合わせる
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

    /// tap の前置きの篩いも同じ見積もり: 密度が読めない回でも帯の中の中心は問い合わせて帯より上へ寄せる
    func testTapWithUnknownDensityStillMovesAboveTheBand() async {
        let driver = BandSwipeDriver()
        driver.pointScale = 1
        let shelf = FTRect(x: 0, y: 2093, width: 1080, height: 94)   // 中心 2140 = 帯 [2132, 2220) の中・48px の篩い(2172)より上
        let y = await BottomGestureBandTap.tapY(for: shelf, screen: driver.screen, isAndroid: true, driver: driver)
        XCTAssertEqual(driver.bandQueries, 1)
        XCTAssertLessThan(try XCTUnwrap(y), 2132)
    }

    /// 密度 1 と読める端末(mdpi)でも篩いは効く = 画面の中ほどの始点では問い合わせない
    func testMidScreenStartIsNotQueriedEvenAtDensityOne() {
        let screen = FTRect(x: 0, y: 0, width: 800, height: 1280)
        XCTAssertFalse(BottomGestureBandTap.mayLieInBand(y: 640, screen: screen, pointScale: 1))
        XCTAssertTrue(BottomGestureBandTap.mayLieInBand(y: 1100, screen: screen, pointScale: 1))
        XCTAssertEqual(BottomGestureBandTap.unknownDensityScale, 4)
    }

    /// 探索の遅いドラッグ(縁の寄せ・逆走査・救済)も帯の外から始める。実測の形: 横向きの Pixel 10 Pro の画面 2856x1280・
    /// 縁の寄せが (1428,1205 > 1428,982) から始まり、ランチャーが前面に出た。帯の幅は払いの寄せのテストと同じ 88px で組む
    func testSlowDragStartingInTheBandIsMovedAboveIt() async throws {
        let driver = BandSwipeDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        let screen = FTRect(x: 0, y: 0, width: 2856, height: 1280)
        let container = FTRect(x: 0, y: 783, width: 2856, height: 497)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 223, container: container, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        let drag = try XCTUnwrap(driver.drags.first)
        XCTAssertLessThan(drag.fromY, 1280 - 88, "帯の中から始めた(アプリが背面へ回る)")
        XCTAssertLessThan(drag.toY, drag.fromY, "向きが変わった")
    }

    /// 帯の外へ寄せられない(横の棚が丸ごと帯の中)なら撃たずに false
    func testSlowDragThatCannotLeaveTheBandIsNotSent() async {
        let driver = BandSwipeDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        let screen = FTRect(x: 0, y: 0, width: 2856, height: 1280)
        let shelf = FTRect(x: 0, y: 1200, width: 2856, height: 80)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 600, container: shelf, screen: screen, vertical: false, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertTrue(driver.drags.isEmpty)
    }

    /// 縦の一覧が丸ごと帯の中なら撃たない(始点を帯の上へ動かすと一覧の外 = 別の物の上から払う)。帯は先に枠から切り落とす
    func testVerticalSlowDragInsideTheBandIsNotSentFromOutsideTheList() async {
        let driver = BandSwipeDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        let screen = FTRect(x: 0, y: 0, width: 2856, height: 1280)
        let list = FTRect(x: 0, y: 1195, width: 2856, height: 85)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 60, container: list, screen: screen, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertTrue(driver.drags.isEmpty, "\(driver.drags)")
    }
}
