// 探索の始めに前面にあったシートが、送っている間に閉じたか(OpenCoverContent・整定の読み直しの後の照合)。
// 破ると: 開いたままのシートを「閉じた」と読んで止まる(誤った赤)/ 閉じた後の裏の要素を押して緑になる

import XCTest
@testable import FTCore

final class OpenCoverContentTests: XCTestCase {
    private func el(_ ref: Int, _ type: String = "button", id: String? = nil, label: String? = nil, _ frame: FTRect, depth: Int = 1,
                    scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth,
                    scrollable: scrollable)
    }
    private func list(_ top: Double, _ labels: [String]) -> [ElementInfo] {
        [el(1, "scrollView", FTRect(x: 0, y: top, width: 400, height: 800 - top), scrollable: true)] + labels.enumerated().map {
            el(10 + $0.offset, label: $0.element, FTRect(x: 0, y: top + Double($0.offset) * 50, width: 400, height: 50), depth: 2)
        }
    }

    func testRowsAndFramesAreFollowedWhileTheSheetIsOpen() {
        let start = OpenCoverContent(names: ["行1", "行2", "行3"])
        let later = start.extended(by: list(100, ["行2", "行3", "行4", "行5"]))
        XCTAssertTrue(later.isShown(in: list(60, ["行4", "行5", "行6"])), "連なって入れ替わった行")
        XCTAssertFalse(start.isShown(in: list(60, ["行4", "行5", "行6"])))
        XCTAssertTrue(later.isShown(in: list(100, ["行20", "行21"])), "総入れ替えでも同じ枠の一覧")
        XCTAssertFalse(later.isShown(in: list(60, ["行20", "行21"])))
    }

    /// 裏の一覧にも同じ金額の行が1つある。1つの文字の一致で裏の一覧を中身に数えない
    func testOneSharedLabelDoesNotMakeTheListBehindPartOfTheSheet() {
        let open = OpenCoverContent(names: ["行1", "行2"]).extended(by: list(100, ["行1", "行2", "¥500"]))
        let behind = list(60, ["宿A", "¥500", "宿B"])
        XCTAssertFalse(open.isShown(in: behind))
        XCTAssertEqual(open.extended(by: behind), open)
        XCTAssertTrue(open.isShown(in: list(60, ["¥500"])), "相手の名前が全部重なる")
        XCTAssertTrue(OpenCoverContent(names: ["#row_1", "行2"]).isShown(in: [el(3, id: "row_1", FTRect(x: 0, y: 0, width: 9, height: 9))]), "id は1つで足りる")
    }

    /// 広がったシートの一覧は裏の一覧と同じ枠になりうる。閉じて見出しつきの裏の画面に替わった読みを「開いたまま」と読まず、中身にも足さない
    func testTheListBehindAtTheSameFrameIsNotTheSheet() {
        let open = OpenCoverContent(names: ["行1", "行2"]).extended(by: list(100, ["行1", "行2", "行3"]))
        let behind = [el(90, "staticText", label: "お知らせ", FTRect(x: 0, y: 40, width: 200, height: 40))] + list(100, ["宿A", "宿B"])
        XCTAssertFalse(open.isShown(in: behind))
        XCTAssertEqual(open.extended(by: list(100, ["宿A", "宿B"])), open, "枠だけが同じ一覧の行は足さない")
    }

    // MARK: 探索を通す

    /// 申告(`modalScope`)が消えたまま送り続け、一覧の枠も行も始めと重ならなくなる
    func testTheSearchGoesOnWhileTheRowsAreLinkedToTheStartOfTheSheet() async {
        func sheet(_ top: Double, _ rows: ClosedRange<Int>) -> [ElementInfo] {
            [el(1, "scrollView", FTRect(x: 0, y: top, width: 400, height: 800 - top), scrollable: true)] + rows.enumerated().map {
                el(10 + $0.offset, id: "row_\($0.element)", FTRect(x: 0, y: top + Double($0.offset) * 80, width: 400, height: 80), depth: 2)
            }
        }
        let scope = ModalScopeCover(droppedCount: 2, frames: [FTRect(x: 0, y: 0, width: 400, height: 800)])
        func run(_ trees: [[ElementInfo]], _ target: String) async -> StepOutcome {
            let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: trees)
            driver.advancesOnSends = true
            driver.modalScopeBySends = [scope, nil]
            return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: target), direction: "down", maxSwipes: 5, occlusionGuard: false))
        }
        let open = await run([sheet(400, 1...4), sheet(200, 3...8), sheet(100, 7...13)], "row_12")
        XCTAssertTrue(open.status.isSuccess, "\(open.status)")
        let behind = [el(30, id: "btn_behind", FTRect(x: 16, y: 600, width: 300, height: 44))]
        let closed = await run([sheet(400, 1...4), sheet(200, 3...8), behind], "btn_behind")
        guard case .failed(let message) = closed.status else { return XCTFail("\(closed.status)") }
        XCTAssertTrue(message.description.contains("a modal at"), message.description)
    }

    /// 閉じる途中の読みで暗幕の形が先に崩れ、整定した読みは裏の画面。途中の読みとの差では言えないので、払う前の読みと比べる
    func testASheetThatClosedWhileTheReadWasSettlingStopsTheSearch() async {
        let driver = ClosingSheetDriver()
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "btn_behind"), direction: "down", maxSwipes: 4, occlusionGuard: false))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("it was gone, so the search stopped"), message.description)
    }
}

/// 払った直後の1回の読みは閉じる途中(暗幕が縮み、行は残る)、その後は裏の画面
private final class ClosingSheetDriver: AppDriver {
    private var swipes = 0
    private var readsSinceSwipe = 0

    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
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
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1; readsSinceSwipe = 0 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        swipes += 1; readsSinceSwipe = 0
    }

    func snapshot() async throws -> SnapshotResponse {
        defer { readsSinceSwipe += 1 }
        func el(_ ref: Int, _ type: String, _ id: String, _ y: Double, _ height: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 400, height: height), depth: 1)
        }
        let elements: [ElementInfo]
        if swipes == 0 {
            elements = [el(1, "staticText", "scrim", 0, 300)] + (0..<4).map { el(2 + $0, "button", "row_\($0)", 320 + Double($0) * 100, 80) }
        } else if readsSinceSwipe == 0 {
            elements = [el(1, "staticText", "scrim", 0, 100)] + (0..<4).map { el(2 + $0, "button", "row_\($0)", 360 + Double($0) * 100, 80) }
        } else {
            elements = [el(30, "staticText", "title", 60, 40), el(31, "button", "btn_behind", 600, 44)]
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements, truncatedCount: 0)
    }
}
