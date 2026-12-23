// 申告のあるスクロール容器の上下へ丸ごと送り出された行は「見えていない」(ScrolledOutVisibility.swift)。
import XCTest
@testable import FTCore

final class ScrolledOutVisibilityTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func el(_ ref: Int, _ type: String, x: Double = 0, y: Double, w: Double = 400, h: Double = 56,
                    depth: Int = 1, id: String? = nil, label: String? = nil, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: depth, scrollable: scrollable)
    }

    private var scroller: ElementInfo { el(1, "other", y: 182, h: 600, depth: 0, scrollable: true) }

    /// 一覧と、枠の中の行3つに、`extra` を先頭の子として足した木
    private func tree(_ extra: ElementInfo, rowType: String = "button") -> [ElementInfo] {
        [scroller, extra] + [(3, 182.0), (4, 238.0), (5, 294.0)].map { el($0.0, rowType, y: $0.1) }
    }

    private func hidden(_ e: ElementInfo, in elements: [ElementInfo], isAndroid: Bool = false) -> Bool {
        ScrolledOutVisibility.scroller(hiding: e, in: elements, screen: screen, isAndroid: isAndroid) != nil
    }

    func testRowAboveOrBelowTheListIsHidden() {
        for y in [60.0, 116, 126, 782] {
            let row = el(2, "button", y: y, id: "row")
            XCTAssertTrue(hidden(row, in: tree(row)), "y=\(y)")
        }
    }

    /// 一部でも枠に掛かる行は画素の段に任せる
    func testRowTouchingTheListByOnePointIsNotHidden() {
        let row = el(2, "button", y: 127)
        XCTAssertFalse(hidden(row, in: tree(row)))
    }

    /// 行の中の部品は、行ごと外に居ることで言う
    func testTextInsideAPushedOutRowIsHidden() {
        let row = el(2, "button", y: 60)
        let text = el(9, "staticText", x: 16, y: 70, w: 80, h: 20, depth: 2, label: "row")
        var elements = tree(row)
        elements.insert(text, at: 2)
        XCTAssertTrue(hidden(text, in: elements))
    }

    func testUnreliableShapesSayNothing() {
        let row = el(2, "button", y: 60)
        XCTAssertFalse(hidden(row, in: tree(row), isAndroid: true), "Android")

        var web = row
        web.web = true
        XCTAssertFalse(hidden(web, in: tree(web)), "web")

        var elements = tree(row)
        elements[0].type = "webView"
        XCTAssertFalse(hidden(row, in: elements), "clip しない容器(Web)")

        elements = tree(row)
        elements[0].scrollable = nil
        XCTAssertFalse(hidden(row, in: elements), "申告の無い(推定だけの)容器")

        elements = tree(row)
        elements[0].frame = FTRect(x: 0, y: 182, width: 400, height: 0)
        XCTAssertFalse(hidden(row, in: elements), "枠が 0 の容器")

        // 入れ子: 内側の外でも、外側の容器には入る
        let outer = el(10, "other", y: 0, h: 800, depth: 0, scrollable: true)
        let nested = [outer] + tree(row).map { e -> ElementInfo in
            var copy = e
            copy.depth += 1
            return copy
        }
        XCTAssertFalse(hidden(nested[2], in: nested), "入れ子")
    }

    /// 容器の子に見える固定ヘッダ・下部の欄は、行の仲間(型・幅)が居ないので言わない
    func testFixedHeaderOrFooterWithoutRowPeersIsNotHidden() {
        for element in [el(2, "staticText", y: 60, label: "title"), el(2, "button", x: 16, y: 60, w: 368),
                        el(2, "textField", y: 782)] {
            XCTAssertFalse(hidden(element, in: tree(element)), "\(element.type) \(element.frame.width)")
        }
    }

    func testOneRowPeerIsNotEnough() {
        XCTAssertEqual(ScrolledOutVisibility.minimumRowPeers, 2)
        let row = el(2, "button", y: 60)
        XCTAssertFalse(hidden(row, in: [scroller, row, el(3, "button", y: 182)]))
    }

    /// 横は言わない(clipsToBounds を切ったカルーセルの隣のページは描かれる)
    func testSidewaysIsNotHidden() {
        let list = el(1, "other", x: 50, y: 182, w: 300, h: 200, depth: 0, scrollable: true)
        let peek = el(2, "other", x: 0, y: 182, w: 50, h: 200)
        let pages = [el(3, "other", x: 50, y: 182, w: 50, h: 200), el(4, "other", x: 100, y: 182, w: 50, h: 200)]
        XCTAssertFalse(hidden(peek, in: [list, peek] + pages))
    }

    // MARK: - 判定の流れを通す

    private func run(_ step: FlowStep, y: Double) async -> StepOutcome {
        let row = el(2, "button", y: y, id: "row_s_A0")
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree(row)])
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, occlusionGuardEnabled: true,
                                    isAndroid: false, tunables: RunTunables())
        return await executor.execute(step)
    }

    private func exist(_ visibility: Visibility) -> FlowStep {
        FlowStep(assert: "exists", locator: FlowLocator(id: "row_s_A0"), timeout: 0, visibility: visibility)
    }

    func testExistFailsOnAnUnlabeledRowScrolledOutOfTheList() async {
        let outcome = await run(exist(.visible), y: 60)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("entirely outside its scroll area (0,182 400x600)"), message)
    }

    func testExistAnyStillPasses() async {
        let outcome = await run(exist(.any), y: 60)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    func testExistHiddenPassesOnARowScrolledOutOfTheList() async {
        let outcome = await run(exist(.hidden), y: 60)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    // MARK: - 固定コーパス

    /// 全数: 画面の中に在り今まで画面の外と言わなかった要素のうち、ここで「見えていない」に変わるものを固定する。
    /// 中身は地図の経路の一覧で上へ送り出された先頭の1区間(見出し・地図の下で描かれていない)。増えたら1件ずつ見て
    /// 描かれていないと確かめてから変える
    func testRealAppCorpusChangesAreKnown() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertGreaterThan(files.count, 40)
        var changed: [String] = []
        for file in files {
            let snap = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            for e in snap.elements
            where TapTargetGeometry.offscreenScrollGateCentre(for: e, screen: snap.screen) == nil
                && ScrolledOutVisibility.scroller(hiding: e, in: snap.elements, screen: snap.screen,
                                                  isAndroid: file.lastPathComponent.hasPrefix("and-")) != nil {
                changed.append("\(file.lastPathComponent): \(e.ref)")
            }
        }
        let expected = [("ios-maps_transit_boarding_cards.json", [8, 9, 10, 11]),
                        ("ios-maps_transit_steps.json", [56, 57, 58, 59, 60]),
                        ("ios-maps_transit_steps_expanded.json", [7, 8, 9, 10, 11])]
            .flatMap { file, refs in refs.map { "\(file): \($0)" } }
        XCTAssertEqual(changed, expected, changed.joined(separator: "\n"))
    }
}
