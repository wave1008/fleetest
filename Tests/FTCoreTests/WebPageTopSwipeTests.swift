// Android のブラウザのページと、その内側の送れる枠。木の形は `WebViewDOM.elements(scrollAreas: true)` が作るものを使う

import XCTest
@testable import FTCore

final class WebPageTopSwipeTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1000, height: 2000)
    private let pageFrame = FTRect(x: 0, y: 200, width: 1000, height: 1800)

    /// 下側 1300〜2000 に枠 `#w` があるページ。`page` / `area` = まだ送れる向き、`rowShift` = 枠の中の行のずれ(CSS px = 物理 px)
    private func snapshot(page: [String], area: [String]?, areaTop: Double = 1100, rowShift: Double = 0, pageY: Double = 300,
                          windowRow: Int = 1) throws -> SnapshotResponse {
        func json(_ d: [String]) -> String { "[" + d.map { "\"\($0)\"" }.joined(separator: ",") + "]" }
        var nodes = ["{\"role\":\"staticText\",\"label\":\"頁05\",\"x\":0,\"y\":\(pageY),\"width\":1000,\"height\":100}"]
        if let area {
            nodes.append("{\"role\":\"scroller\",\"identifier\":\"w\",\"x\":0,\"y\":\(areaTop),\"width\":1000,\"height\":\(1800 - areaTop),\"scroll\":\(json(area))}")
            for i in 0..<4 {
                nodes.append("{\"role\":\"staticText\",\"label\":\"窓\(windowRow + i)\",\"x\":0,\"y\":\(areaTop + Double(i) * 200 - rowShift),\"width\":1000,\"height\":200,\"within\":0}")
            }
        }
        let payload = try WebViewDOM.decode("""
        {"viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":1000,"height":1800,"pageLeft":0,"pageTop":0},
         "pageScroll":\(json(page)),"nodes":[\(nodes.joined(separator: ","))]}
        """)
        let webView = WebViewDOM.pageElement(payload: payload, existing: nil, frame: pageFrame, ref: 1)
        let dom = WebViewDOM.elements(payload: payload, webViewFrame: pageFrame, density: 1, startingRef: 2, scrollAreas: true)
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: WebViewDOM.insertingDOM(dom, after: webView, into: [webView]), truncatedCount: 0)
    }

    private func upwardArea(_ snapshot: SnapshotResponse, isAndroid: Bool = true, stale: Bool = false) -> FTRect? {
        WebPageTopSwipe.innerArea(in: snapshot, isAndroid: isAndroid, finger: .down, intent: .search, pageReportIsStale: { stale })
    }

    /// 枠は送れる容器として申告し、中の行は枠の子になって枠で切られる。枠の外へ出た行は載せない
    func testTheAreaIsAScrollContainerAndClipsItsRows() throws {
        let tree = try snapshot(page: ["down"], area: ["up", "down"], rowShift: 250).elements
        let area = try XCTUnwrap(tree.first { $0.identifier == "w" })
        XCTAssertEqual(area.scrollable, true)
        XCTAssertEqual(area.scrollActions, ["backward", "forward", "up", "down"])
        XCTAssertEqual(area.scrollAxis, "vertical")
        XCTAssertNil(tree.first { $0.label == "窓1" }, "枠の上へ流れきった行")
        let cut = try XCTUnwrap(tree.first { $0.label == "窓2" })
        XCTAssertEqual(cut.frame.y, 1300, accuracy: 0.001)
        XCTAssertEqual(cut.frame.height, 150, accuracy: 0.001)
        XCTAssertEqual(cut.depth, area.depth + 1)
        XCTAssertEqual(tree.first { $0.label == "頁05" }?.depth, area.depth)
    }

    /// 木にあったページの申告は DOM の事実で置き換える(Chrome の a11y は送った後も「上へは動かせない」と言う)。DOM が答えなければそのまま
    func testThePageReportComesFromTheDOM() throws {
        let stale = ElementInfo(ref: 7, type: "webView", identifier: nil, label: "題名", value: nil, placeholder: nil, enabled: true,
                                frame: pageFrame, depth: 3, scrollable: true, scrollActions: ["forward", "down"])
        let moved = try WebViewDOM.decode("{\"pageScroll\":[\"up\",\"down\"]}")
        let page = WebViewDOM.pageElement(payload: moved, existing: stale, frame: pageFrame, ref: 99)
        XCTAssertEqual(page.scrollActions, ["backward", "forward", "up", "down"])
        XCTAssertEqual(page.ref, 7)
        XCTAssertEqual(page.label, "題名")
        XCTAssertEqual(WebViewDOM.pageElement(payload: try WebViewDOM.decode("{}"), existing: stale, frame: pageFrame, ref: 99).scrollActions,
                       ["forward", "down"])
    }

    /// 先頭のページの上向きの探索は、送れる枠の中を払う(ページの上で払うと引っ張って更新になる)
    func testUpwardSearchOnAPageAtItsTopSwipesInsideTheArea() throws {
        let inner = FTRect(x: 0, y: 1300, width: 1000, height: 700)
        XCTAssertEqual(upwardArea(try snapshot(page: ["down"], area: ["up", "down"])), inner)
        XCTAssertEqual(upwardArea(try snapshot(page: [], area: ["up", "down"])), inner, "画面ちょうどの高さのページ(どちらへも動かせない)")
        XCTAssertNil(upwardArea(try snapshot(page: ["up", "down"], area: ["up", "down"])), "ページがまだ上へ動く")
        XCTAssertNil(upwardArea(try snapshot(page: ["down"], area: nil)), "枠が無い")
        XCTAssertNil(upwardArea(try snapshot(page: ["down"], area: ["up", "down"], areaTop: 100)), "既定の始点がもう枠の中")
        XCTAssertNil(upwardArea(try snapshot(page: ["down"], area: ["up", "down"]), stale: true), "先頭という申告が古い")
        XCTAssertNil(upwardArea(try snapshot(page: ["down"], area: ["up", "down"]), isAndroid: false))
    }

    /// 下向きの払いの始点が枠の中だったなら、逆走査は枠をなぞる。ツールバーが縮んでページが先頭でなくなっていても同じ
    func testTheReverseSweepStaysInsideTheAreaTheSwipesMoved() throws {
        func sweep(_ snapshot: SnapshotResponse) -> FTRect {
            WebPageTopSwipe.sweepArea(pageFrame, in: snapshot, isAndroid: true, intent: .search, pageReportIsStale: { false })
        }
        let inner = FTRect(x: 0, y: 1300, width: 1000, height: 700)
        XCTAssertEqual(sweep(try snapshot(page: ["down"], area: ["up"])), inner)
        XCTAssertEqual(sweep(try snapshot(page: ["up", "down"], area: ["up"])), inner)
        XCTAssertEqual(sweep(try snapshot(page: ["up", "down"], area: ["up"], areaTop: 1500)), pageFrame, "払いは枠の外 = ページを送った")
        XCTAssertEqual(sweep(try snapshot(page: ["up", "down"], area: nil)), pageFrame)
    }

    /// 実行機の探索の払いにも通る(始点も終点も枠の中)
    func testScrollToUpwardOnAPageAtItsTopSwipesInsideTheArea() async throws {
        let tree = try snapshot(page: ["down"], area: ["up", "down"])
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tree.elements])
        driver.screenOverride = screen
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(defaultTimeout: 0.3))
        _ = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "absent"), direction: "down",
                                            maxSwipes: 2, occlusionGuard: false))
        let inner = FTRect(x: 0, y: 1300, width: 1000, height: 700)
        let path = try XCTUnwrap(driver.swipePaths.first ?? nil, "\(driver.swipePaths)")
        XCTAssertTrue(inner.containsClosed(x: path.fromX, y: path.fromY), "\(path)")
        XCTAssertTrue(inner.containsClosed(x: path.toX, y: path.toY), "\(path)")
    }

    /// 逆走査の相手は、下へ探す(指は上)枠なしの探索だけ枠へ替える
    func testTheExecutorKeepsTheReverseSweepInsideTheArea() throws {
        let tree = try snapshot(page: ["up", "down"], area: ["up"])
        let executor = StepExecutor(driver: FakeAppDriver(name: "android", log: CallLog()), isAndroid: true, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", direction: "up")
        XCTAssertEqual(executor.sweepAreaKeepingWebPage(pageFrame, searching: .down, step: step, in: tree), pageFrame, "上へ探す回は替えない")
        XCTAssertEqual(executor.sweepAreaKeepingWebPage(pageFrame, searching: .up, step: step, in: tree),
                       FTRect(x: 0, y: 1300, width: 1000, height: 700))
    }

    /// 逆走査の2か所と findImage の払いは実行機を通すのが重いので、呼んでいることをソースで見る
    func testTheCallSitesUseTheWebPageRules() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Sources/FTCore/\(name).swift"), encoding: .utf8)
        }
        XCTAssertEqual(try source("StepExecutor+ScrollSearch")
            .components(separatedBy: "sweepAreaKeepingWebPage($0, searching: direction").count - 1, 2)
        XCTAssertTrue(try source("StepExecutor+FindImage").contains("?? unframedSwipeInsideWebArea("))
    }

    /// 枠の中だけが動いた回は、ページが先頭を離れたと控えない(控えると先頭の申告を疑って、ページの上で払う)
    func testMovingOnlyTheAreaIsNotADepartureOfThePage() throws {
        let step = FlowStep(action: "scroll", direction: "up")
        func contradicts(after: SnapshotResponse) throws -> Bool {
            var departure = DeclaredEdgeDeparture()
            departure.record(step: step, before: try snapshot(page: ["down"], area: ["down"]), after: after, finger: .up)
            return departure.contradicts(step: step, in: after, finger: .down)
        }
        XCTAssertFalse(try contradicts(after: snapshot(page: ["down"], area: ["up", "down"], rowShift: 100)))
        XCTAssertTrue(try contradicts(after: snapshot(page: ["down"], area: ["down"], pageY: 60)), "ページの行が動いた")
    }

    /// 先頭を離れた控えは、上へ戻す払いで枠の中だけが動いた回には消えない(消すと古い「先頭」の申告を信じる)。何も動かなければ消える
    func testMovingOnlyTheAreaKeepsTheRecordedDeparture() throws {
        let down = FlowStep(action: "scroll", direction: "up"), up = FlowStep(action: "scroll", direction: "down")
        let top = try snapshot(page: ["down"], area: ["down"], windowRow: 5)
        let left = try snapshot(page: ["down"], area: ["up", "down"], pageY: 60, windowRow: 5)
        func contradicts(afterSwipingBack back: SnapshotResponse) -> Bool {
            var departure = DeclaredEdgeDeparture()
            departure.record(step: down, before: top, after: left, finger: .up)
            departure.record(step: up, before: left, after: back, finger: .down)
            return departure.contradicts(step: up, in: back, finger: .down)
        }
        XCTAssertTrue(contradicts(afterSwipingBack: try snapshot(page: ["down"], area: ["down"], pageY: 60, windowRow: 1)))
        XCTAssertFalse(contradicts(afterSwipingBack: left))
    }
}
