// 塗り順の無い木で一覧の縁を覆う帯を、当たり判定の答えだけで窓から外す。破ると: 横向きの SwiftUI の隠れるバーで寄せのドラッグが
// バーの上から始まって空振りし、行がバーの真裏のまま「見つかった」になってタップが断られる(E2EY-iOS)

import XCTest
@testable import FTCore

final class HitTestedEdgeBandTests: XCTestCase {
    private let window = FTRect(x: 0, y: 125, width: 874, height: 277)

    private func el(_ ref: Int, _ type: String, _ id: String?, _ f: FTRect, depth: Int, scrollable: Bool = false) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: f,
                    depth: depth, scrollable: scrollable ? true : nil)
    }
    /// 失敗時の木(E2EY-iOS「スクロールで隠れるバー」横向き・inapp-boost)の要る所
    private var tree: [ElementInfo] {
        [el(3, "other", "bar_top_hiding", FTRect(x: 0, y: 125, width: 874, height: 52), depth: 2),
         el(6, "button", "fab_hiding", FTRect(x: 740, y: 258, width: 56, height: 56), depth: 2),
         el(7, "other", nil, window, depth: 2, scrollable: true),
         el(11, "button", "row_h_24", FTRect(x: 62, y: 127, width: 750, height: 48), depth: 3),
         el(12, "button", "row_h_25", FTRect(x: 62, y: 175, width: 750, height: 48), depth: 3),
         el(18, "other", "bar_bottom_hiding", FTRect(x: 0, y: 330, width: 874, height: 72), depth: 2)]
    }
    private func cleared(_ lands: TouchLandsResponse?, inApp: Bool = true, elements: [ElementInfo]? = nil,
                         vertical: Bool = true, swiped: Bool = true) async -> (FTRect, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog())
        driver.touchLandsAnswer = lands
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inApp, isAndroid: false, tunables: RunTunables())
        let elements = elements ?? tree
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402), elements: elements, truncatedCount: 0)
        let target = elements.first { $0.identifier == "row_h_24" }!
        return (await executor.clearingHitTestedBands(window, target: target, in: snapshot, vertical: vertical, swiped: swiped), driver)
    }

    func testBandsThatTakeTheTouchLeaveTheWindow() async {
        let (left, driver) = await cleared(TouchLandsResponse(receiver: "Host", lands: [3, 18], unresolved: []))
        XCTAssertEqual(left, FTRect(x: 0, y: 177, width: 874, height: 153))
        XCTAssertEqual(driver.touchLandsAsked.map(\.y), [151, 366], "帯の中ほど")
        XCTAssertEqual(driver.touchLandsAsked.map(\.refs), [[7, 3], [7, 18]])
    }

    /// 一覧に届く(透ける帯)・一覧の view を引けない・答えが無い・xcuitest モードは、窓のまま
    func testAnythingShortOfACertainAnswerKeepsTheWindow() async {
        for answer in [TouchLandsResponse(receiver: "List", lands: [3, 7, 18], unresolved: []),
                       TouchLandsResponse(receiver: "Host", lands: [3, 18], unresolved: [7]),
                       TouchLandsResponse(receiver: nil, lands: [], unresolved: []), nil] {
            let (left, _) = await cleared(answer)
            XCTAssertEqual(left, window, "\(String(describing: answer))")
        }
        let sure = TouchLandsResponse(receiver: "Host", lands: [3, 18], unresolved: [])
        let (xcuitest, asked) = await cleared(sure, inApp: false)
        XCTAssertEqual(xcuitest, window)
        XCTAssertTrue(asked.touchLandsAsked.isEmpty)
        let (across, _) = await cleared(sure, vertical: false)
        XCTAssertEqual(across, window)
    }

    /// 縁を覆う帯の無い画面では聞かない(普通の探索に往復を足さない)。塗り順のある木は `DragStartFrontLayer` の担当
    func testAsksNothingWithoutABand() async {
        let sure = TouchLandsResponse(receiver: "Host", lands: [3, 18], unresolved: [])
        let (left, driver) = await cleared(sure, elements: tree.filter { ![3, 18].contains($0.ref) })
        XCTAssertEqual(left, window)
        XCTAssertTrue(driver.touchLandsAsked.isEmpty)
        let (painted, other) = await cleared(sure, elements: tree.map { e in var e = e; e.z = e.ref; return e })
        XCTAssertEqual(painted, window)
        XCTAssertTrue(other.touchLandsAsked.isEmpty)
    }

    // MARK: 聞く回・外す回を絞る(画面いっぱいの一覧 0..874 と、下端 791..874・上端 0..100 の自前のバー)

    private let phone = FTRect(x: 0, y: 0, width: 402, height: 874)
    private func barTree(rowY: Double, header: Bool = false, rowsAbove: Bool = false) -> [ElementInfo] {
        (header ? [el(2, "other", "header", FTRect(x: 0, y: 0, width: 402, height: 100), depth: 2)] : [])
            + [el(7, "other", "list", phone, depth: 2, scrollable: true)]
            + (rowsAbove ? [el(8, "other", "row_above", FTRect(x: 0, y: -60, width: 402, height: 48), depth: 3)] : [])
            + [el(9, "other", "row", FTRect(x: 0, y: rowY, width: 402, height: 48), depth: 3),
               el(18, "other", "bar", FTRect(x: 0, y: 791, width: 402, height: 83), depth: 2)]
    }
    private func window(_ tree: [ElementInfo], swiped: Bool = false) async -> (window: FTRect, asked: Int) {
        let driver = FakeAppDriver(name: "primary", log: CallLog())
        driver.touchLandsAnswer = TouchLandsResponse(receiver: "Host", lands: [2, 18], unresolved: [])
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: phone, elements: tree, truncatedCount: 0)
        let left = await executor.clearingHitTestedBands(phone, target: tree.first { $0.identifier == "row" }!, in: snapshot,
                                                         vertical: true, swiped: swiped)
        return (left, driver.touchLandsAsked.count)
    }

    /// 画面の中ほどの対象では聞かない。下端だけがバーに掛かり、中心も押せる厚みも見えている行は帯で切らない(切ると検証だけの手が画面を動かす)
    func testARowThatIsNotHiddenByTheBarNeitherAsksNorCuts() async {
        for y in [400.0, 755] {
            let (left, asked) = await window(barTree(rowY: y))
            XCTAssertEqual(left, phone, "y=\(y)")
            XCTAssertEqual(asked, 0, "y=\(y)")
        }
    }

    /// 反例: 中心がバーの下の行・窓の縁を越えた行(帯が無くても寄せる = 始点をバーの上に置かない)は、従来どおり聞いて切る
    func testARowHiddenByTheBarOrCrossingTheWindowStillCuts() async {
        for y in [780.0, 840] {
            let (left, asked) = await window(barTree(rowY: y))
            XCTAssertEqual(left, FTRect(x: 0, y: 0, width: 402, height: 791), "y=\(y)")
            XCTAssertGreaterThan(asked, 0, "y=\(y)")
        }
    }

    /// 上端のバーの下に元から潜る先頭の行: まだ戻せると言えなければ切らない(指を下へ引くと引っ張って更新が走る)。
    /// 行の中心がステータスバーの高さに来るだけでは「戻せる」と数えない
    func testTheTopBarCutsOnlyWhenTheListCanStillGoBack() async {
        let (first, asked) = await window(barTree(rowY: 5, header: true))
        XCTAssertEqual(first, phone)
        XCTAssertEqual(asked, 0)
        let below = FTRect(x: 0, y: 100, width: 402, height: 691)
        let (swiped, _) = await window(barTree(rowY: 5, header: true), swiped: true)
        XCTAssertEqual(swiped, below, "この探索で払った")
        let (above, _) = await window(barTree(rowY: 5, header: true, rowsAbove: true))
        XCTAssertEqual(above, below, "一覧の上端より上に行が残っている")
    }

    func testStayedPutReadsTheTargetsFrameOnly() {
        let row = el(9, "other", "row", FTRect(x: 0, y: 800, width: 402, height: 48), depth: 3)
        let clock = el(1, "staticText", "clock", FTRect(x: 0, y: 0, width: 50, height: 20), depth: 1)
        XCTAssertTrue(HitTestedEdgeBand.stayedPut(row, in: [clock, row]))
        var moved = row
        moved.frame.y = 743
        XCTAssertFalse(HitTestedEdgeBand.stayedPut(row, in: [clock, moved]))
        XCTAssertFalse(HitTestedEdgeBand.stayedPut(row, in: [clock]))
    }

    private func exist(_ driver: BarListDriver, finger: String = "up") async -> StepOutcome {
        await StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(assert: "exists", locator: FlowLocator(id: "row"), direction: finger, timeout: 0, maxSwipes: 8, occlusionGuard: false))
    }

    /// 配線: 帯の外へ出せない末尾の行は、送るたびに変わる文字があっても数本で寄せをやめる。破ると maxSwipes まで引き続ける
    func testATailRowThatCannotLeaveTheBarStopsAfterAFewDrags() async {
        let driver = BarListDriver(rowY: 800, movable: false)
        _ = await exist(driver)
        XCTAssertGreaterThan(driver.drags, 0, "前提: 帯に隠れた行は寄せる")
        XCTAssertLessThanOrEqual(driver.drags + driver.swipes, 3)
    }

    /// 反例: 動く一覧では、バーに隠れた行を帯の外へ出してから見つかったにする
    func testARowThatCanMoveIsBroughtOutOfTheBar() async {
        let driver = BarListDriver(rowY: 800, movable: true)
        let outcome = await exist(driver)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertLessThanOrEqual(driver.rowY + 48, 791.5)
    }

    /// 配線: 検証だけの手は、下端だけが掛かった行でも、先頭の行でも画面を動かさない
    func testAVisibleRowIsFoundWithoutMovingTheScreen() async {
        for (y, header, finger) in [(400.0, false, "up"), (755, false, "up"), (5, true, "down")] {
            let driver = BarListDriver(rowY: y, movable: true, header: header)
            _ = await exist(driver, finger: finger)
            XCTAssertEqual(driver.drags + driver.swipes, 0, "y=\(y)")
        }
    }

    /// 縁に 5pt だけ残った行への tap(E2EY-iOS 縦): 寄せの指が隠れていたバーを出し、行がその真下に入る。破るとバーを押す位置のまま断られる
    func testANudgeThatRevealsABarIsFollowedByOneMoreClearOfIt() async {
        let list = FTRect(x: 0, y: 163, width: 402, height: 710)
        func tree(_ y: Double, bar: Bool) -> [ElementInfo] {
            (bar ? [el(3, "other", "bar_top_hiding", FTRect(x: 0, y: 163, width: 402, height: 52), depth: 2)] : [])
                + [el(7, "other", nil, list, depth: 2, scrollable: true)]
                + (0..<4).map { el(10 + $0, "button", "row_h_\(10 + $0)", FTRect(x: 0, y: y + 48 * Double($0), width: 402, height: 48), depth: 3) }
        }
        func tap(_ trees: [[ElementInfo]]) async -> (StepOutcome, FakeAppDriver) {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
            driver.advancesOnSends = true
            driver.screenOverride = FTRect(x: 0, y: 0, width: 402, height: 874)
            driver.touchLandsAnswer = TouchLandsResponse(receiver: "Host", lands: [3], unresolved: [])
            let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
            return (await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_h_10"))), driver)
        }
        let (outcome, driver) = await tap([tree(120, bar: false), tree(164, bar: true), tree(227, bar: true)])
        XCTAssertEqual(driver.dragCalls.count, 2)
        XCTAssertGreaterThan(driver.dragCalls.last?.fromY ?? 0, 215, "バーの上から引かない")
        XCTAssertEqual(outcome.resolvedElement?.frame.y, 227)
        let (_, plain) = await tap([tree(120, bar: false), tree(175, bar: false)])
        XCTAssertEqual(plain.dragCalls.count, 1, "バーの出ない一覧は今までどおり1本")
        XCTAssertTrue(plain.touchLandsAsked.isEmpty)
    }
}

/// 画面いっぱいの一覧(0..874)と下端の自前のバー(791..874)。送るたびに時計の文字と幅が変わる。`movable` = 送ると行が動く
private final class BarListDriver: AppDriver {
    private(set) var rowY: Double
    private(set) var drags = 0, swipes = 0
    private let movable: Bool, header: Bool
    init(rowY: Double, movable: Bool, header: Bool = false) { self.rowY = rowY; self.movable = movable; self.header = header }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        drags += 1
        if movable { rowY += toY - fromY }
    }
    func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? {
        TouchLandsResponse(receiver: "Host", lands: [2, 18], unresolved: [])
    }
    func snapshot() async throws -> SnapshotResponse {
        func el(_ ref: Int, _ type: String, _ id: String, _ label: String?, _ f: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: f, depth: depth, scrollable: scrollable)
        }
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874), sent = drags + swipes
        let elements = (header ? [el(2, "other", "header", nil, FTRect(x: 0, y: 0, width: 402, height: 100), depth: 2)] : [])
            + [el(7, "other", "list", nil, screen, depth: 2, scrollable: true),
               el(9, "other", "row", "行", FTRect(x: 0, y: rowY, width: 402, height: 48), depth: 3),
               el(18, "other", "bar", nil, FTRect(x: 0, y: 791, width: 402, height: 83), depth: 2),
               el(19, "staticText", "clock", "残り \(60 - sent) 秒", FTRect(x: 16, y: 300, width: 60 + Double(sent) * 3, height: 20), depth: 2)]
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }
}
