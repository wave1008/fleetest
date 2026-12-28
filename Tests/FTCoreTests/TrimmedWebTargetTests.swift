// 枠の縁で詰めた Web の要素(`untrimmedFrame`)を、探索が元の枠で見て全体まで寄せることと、寄せられない形で赤にしないこと

import XCTest
@testable import FTCore

/// 幅 402 の横の棚(縦に送れるページの中)。カードは x=320...520。中心が隠れている間は JS と同じく見えている部分へ詰める
private final class WebShelfDriver: AppDriver {
    var offset = 0.0
    /// 棚が送れる残り。0 = 端に着いている
    var room: Double
    var marks = true
    /// 引いた分だけ動かない棚(吸着して戻る)
    var snapsBack = false
    var canDrag = true
    private(set) var drags: [(from: Double, to: Double)] = []
    private(set) var swipes = 0
    init(room: Double) { self.room = room }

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
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        guard canDrag else { throw DriverError.badResponse(status: 501, body: "no drag") }
        drags.append((fromX, toX))
        guard !snapsBack, fromY >= 400, fromY <= 520 else { return }
        let moved = min(max(fromX - toX, -offset), room)
        offset += moved; room -= moved
    }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: shelfTree(cardX: 320 - offset, canGoRight: room > 0, canGoLeft: offset > 0, marks: marks), truncatedCount: 0)
    }
}

private func shelfTree(cardX: Double, canGoRight: Bool, canGoLeft: Bool, marks: Bool = true) -> [ElementInfo] {
    func el(_ ref: Int, _ type: String, _ depth: Int, _ frame: FTRect, id: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth, web: true)
    }
    var page = el(2, "other", 1, FTRect(x: 0, y: 60, width: 402, height: 814))
    page.declareScroll(["down"])
    var shelf = el(3, "other", 2, FTRect(x: 0, y: 400, width: 402, height: 120), id: "shelf")
    shelf.declareScroll((canGoLeft ? ["left"] : []) + (canGoRight ? ["right"] : []))
    let whole = FTRect(x: cardX, y: 410, width: 200, height: 100)
    var card = el(5, "button", 3, whole, id: "card")
    if whole.centerX > 402 {
        card.frame.width = 402 - cardX
        if marks { card.untrimmedFrame = whole }
    }
    return [ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 60, width: 402, height: 814), depth: 0),
            page, shelf, el(4, "button", 3, FTRect(x: cardX - 210, y: 410, width: 200, height: 100), id: "before"), card]
}

final class TrimmedWebTargetTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func search(_ driver: WebShelfDriver, frame: String? = nil) async -> StepOutcome {
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "card"), direction: "left", maxSwipes: 4)
        step.scrollFrame = frame.map { FlowLocator(id: $0) }
        return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
    }

    private func assertPassed(_ outcome: StepOutcome, _ message: String, line: UInt = #line) {
        guard case .passed = outcome.status else { return XCTFail("\(message): \(outcome.status)", line: line) }
    }

    func testBringsTheWholeCardIntoTheShelf() async {
        for frame in [nil, "shelf"] {
            let driver = WebShelfDriver(room: 600)
            assertPassed(await search(driver, frame: frame), "寄せて見つかる")
            XCTAssertEqual(driver.drags.count, 1, "1本で収まる(\(frame ?? "枠なし"))")
            XCTAssertLessThanOrEqual(320 - driver.offset + 200, 402, "カードの右端まで見せる")
            XCTAssertGreaterThanOrEqual(320 - driver.offset, 0, "通り過ぎない")
            XCTAssertEqual(driver.swipes, 0)
        }
    }

    /// 印が無ければ見切れと読まない = 上の寄せは印だけが理由
    func testWithoutTheMarkItIsFoundAsIs() async {
        let driver = WebShelfDriver(room: 600)
        driver.marks = false
        assertPassed(await search(driver), "見つかる")
        XCTAssertTrue(driver.drags.isEmpty)
    }

    /// 端に着いた棚・引いても戻る棚・ドラッグを撃てない台は、今までどおり見つかったにする
    func testNeverFailsWhenTheCardCannotBeBroughtIn() async {
        let atEnd = WebShelfDriver(room: 0)
        assertPassed(await search(atEnd), "端")
        XCTAssertEqual(atEnd.drags.count + atEnd.swipes, 0, "送れない棚へは送らない")
        let snapping = WebShelfDriver(room: 600)
        snapping.snapsBack = true
        assertPassed(await search(snapping), "吸着")
        XCTAssertLessThanOrEqual(snapping.drags.count, StepExecutor.unmovedRoundsToStopSearch)
        let noDrag = WebShelfDriver(room: 600)
        noDrag.canDrag = false
        assertPassed(await search(noDrag, frame: "shelf"), "ドラッグ不可")
        XCTAssertEqual(noDrag.swipes, 0, "距離を選べない払いへ落とさない")
    }

    private func subject(_ tree: [ElementInfo], _ finger: FTSwipeDirection, viewport: FTRect) -> ElementInfo? {
        TrimmedWebTarget.searchSubject(tree[4], searching: finger, viewport: viewport, in: tree)
    }

    func testSubjectRestoresOnlyTheSearchedAxis() {
        let shelf = FTRect(x: 0, y: 400, width: 402, height: 120)
        let tree = shelfTree(cardX: 320, canGoRight: true, canGoLeft: false)
        XCTAssertEqual(subject(tree, .left, viewport: shelf)?.frame, FTRect(x: 320, y: 410, width: 200, height: 100))
        XCTAssertNil(subject(tree, .up, viewport: screen), "縦の探索では横の棚のカードを寄せない")
        // 必要な向き(右の中身を出す)へ送れない: 戻る向きだけ・縦だけに送れるページの forward を横の送りと読まない
        XCTAssertNil(subject(shelfTree(cardX: 320, canGoRight: false, canGoLeft: true), .left, viewport: shelf))
        XCTAssertNil(subject(shelfTree(cardX: 320, canGoRight: false, canGoLeft: false), .left, viewport: shelf))
    }

    /// 縦に送れる内側の枠で縦に詰めた行も同じ
    func testVerticalInnerListIsTreatedTheSame() {
        let box = FTRect(x: 0, y: 200, width: 402, height: 300)
        func tree(_ scroll: [String]) -> [ElementInfo] {
            var list = ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: box, depth: 1, web: true)
            list.declareScroll(scroll)
            return [list, ElementInfo(ref: 2, type: "button", identifier: nil, label: "行", value: nil, placeholder: nil, enabled: true,
                                      frame: FTRect(x: 0, y: 480, width: 402, height: 20), depth: 2, web: true,
                                      untrimmedFrame: FTRect(x: 0, y: 480, width: 402, height: 80))]
        }
        func rowSubject(_ scroll: [String]) -> ElementInfo? {
            TrimmedWebTarget.searchSubject(tree(scroll)[1], searching: .up, viewport: box, in: tree(scroll))
        }
        XCTAssertEqual(rowSubject(["down"])?.frame, FTRect(x: 0, y: 480, width: 402, height: 80))
        XCTAssertNil(rowSubject(["up"]), "下の端に着いている")
    }
}
