// scrollFrame の枠を覆う一覧の外の手前の層(シート等)の上で払いを始めない(塗り順のある木だけ)。
// 破ると: E2EY-RN の半分のシートで、型だけの `.scrollView` が当たったシートの裏の本文の一覧(0,168 402x672)を払う始点 y≈740 が
// シート(568〜)の上に落ち、一覧が動かずに「nothing moved」で赤になる

import XCTest
@testable import FTCore

final class ScrollPathFrontLayerTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let body = FTRect(x: 0, y: 168, width: 402, height: 672)

    private func tree(z: Bool) -> [ElementInfo] {
        [
            ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: body, depth: 1, scrollable: true, z: z ? 1 : nil),
            ElementInfo(ref: 2, type: "other", identifier: "sheet", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 568, width: 402, height: 306), depth: 1, z: z ? 5 : nil),
            ElementInfo(ref: 3, type: "other", identifier: "list_queue", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 568, width: 402, height: 608), depth: 2, scrollable: true, z: z ? 6 : nil),
        ]
    }

    private func path(z: Bool) -> FTSwipePath? {
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree(z: z), truncatedCount: 0,
                                        keyboardShown: false, keyboardFrame: nil)
        let sut = StepExecutor(driver: FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [tree(z: z)]),
                               isAndroid: false, tunables: RunTunables())
        var step = FlowStep(action: "scroll", direction: "up")
        step.scrollFrameRect = body
        return sut.scrollPath(step: step, intent: .search, in: snapshot)
    }

    func testSwipeOnTheListBehindASheetStartsAboveTheSheet() throws {
        let sent = try XCTUnwrap(path(z: true))
        XCTAssertLessThan(max(sent.fromY, sent.toY), 568, "払いの始点がシートの上に落ちた")
        XCTAssertGreaterThan(min(sent.fromY, sent.toY), 168)
    }

    /// 塗り順の無い木では手前を推測しない(従来どおり枠と画面の交わり全体)
    func testTreeWithoutPaintOrderIsUntouched() throws {
        let sent = try XCTUnwrap(path(z: false))
        XCTAssertGreaterThan(max(sent.fromY, sent.toY), 568)
    }

    // MARK: - 画面の縁に届かない枠の縁を覆う層(E2EY-RN の Android・横向きの隠れるバー。枠は画面の途中 387 から始まる)

    private let landscape = FTRect(x: 0, y: 0, width: 2340, height: 1080)
    private let list = FTRect(x: 0, y: 387, width: 2340, height: 693)

    /// barWidth: 上のバーの幅。下のバーは画面の下端に接する(画面の窓からも外れる側)
    private func hidingBars(framework: AppUIFramework = .reactNative, barWidth: Double = 2340, barHeight: Double = 154, bottomBarTop: Double = 926,
                            direction: String) -> FTSwipePath? {
        func el(_ ref: Int, _ id: String, _ frame: FTRect, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: frame, depth: 1, scrollable: scrollable, z: ref)
        }
        let elements = [
            el(1, "list_hide", list, scrollable: true),
            el(2, "bar_top_hiding", FTRect(x: 0, y: 387, width: barWidth, height: barHeight)),
            el(3, "bar_bottom_hiding", FTRect(x: 0, y: bottomBarTop, width: 2340, height: 1080 - bottomBarTop)),
        ]
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: landscape, elements: elements, truncatedCount: 0,
                                        keyboardShown: false, keyboardFrame: nil)
        let sut = StepExecutor(driver: FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [elements]),
                               isAndroid: true, tunables: RunTunables(), uiFramework: framework)
        var step = FlowStep(action: "scroll", direction: direction)
        step.scrollFrameRect = list
        return sut.scrollPath(step: step, intent: .search, in: snapshot)
    }

    /// 破ると: 始点 y=522 がバー(387〜541)に乗って一覧が動かず、「端に着いた」と読んで在る行への notExist が ✅ になる
    func testDownwardFingerStartsBelowTheBarOverTheListTop() throws {
        let sent = try XCTUnwrap(hidingBars(direction: "down"))
        XCTAssertGreaterThan(sent.fromY, 541, "始点が上のバーに乗った")
        XCTAssertGreaterThan(sent.toY, sent.fromY)
        XCTAssertEqual(sent.region, list, "払う容器の枠は変えない")
    }

    /// 指が上の払いは始点が下側 = 上のバーで軌跡を縮めない
    func testUpwardFingerIsNotShortenedByTheTopBar() throws {
        let covered = try XCTUnwrap(hidingBars(direction: "up"))
        let bare = try XCTUnwrap(hidingBars(barWidth: 200, direction: "up"))
        XCTAssertEqual(covered, bare)
        XCTAssertLessThan(covered.fromY, 926)
    }

    /// 塗り順を言えない構成(Android の Compose)と幅の足りない層では従来の始点のまま
    func testNoPaintOrderOrNarrowBarKeepsTheStart() throws {
        let narrow = try XCTUnwrap(hidingBars(barWidth: 200, direction: "down"))
        XCTAssertLessThan(narrow.fromY, 541)
        let compose = try XCTUnwrap(hidingBars(framework: .compose, direction: "down"))
        XCTAssertEqual(compose.fromY, 560.25, accuracy: 0.01)
    }

    /// 覆いを外すと指を動かす余地が残らない枠は、従来の窓で払う(「余地が無い」と断らない)
    func testFallsBackWhenNothingIsLeftUnderTheBar() {
        XCTAssertNotNil(hidingBars(barHeight: 490, direction: "down"))
        XCTAssertNotNil(hidingBars(barHeight: 490, bottomBarTop: 885, direction: "down"), "残り 8px では軌跡を作れない")
    }
}
