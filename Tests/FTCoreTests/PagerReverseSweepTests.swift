// 横のページャの探索: 逆走査は払った領域の中だけで「もう動かない」を決め、枠の外のページ番号の表示は目印として見つかったにする。
// witness: Apple マップの経路一覧(4ページ)。後ろの地図の要素が木に居て、逆走査が1ページも戻せないまま上限の8本まで引き続けた
// (探索全体で 23.9 秒)。目的の「3ページ目」の表示は枠の外にあり、着いても見つからなかった扱いで通り過ぎた

import XCTest
@testable import FTCore

/// 払い1本で1ページ進み、遅いドラッグでは離すと元のページへ戻るページャ。枠の外の地図のラベルと、枠の後ろまで広がる地図の値は読むたびに変わる。
/// 無名の入れ物が2つあり、次のページは枠の縁にぴったり付く
private final class PagerOverMapDriver: AppDriver {
    private(set) var swipes = 0, drags = 0, reads = 0
    /// 枠の外に置く、ページと一緒に変わる見出し(ページ番号の表示ではない要素)
    var showsHeading = false
    /// ドラッグのたびにページャの中身を 1pt 揺らす(止まる間際の揺れ)
    var jitters = false
    /// 逆走査が始まってから、枠に重なって現れる見出し(枠の子孫ではない)
    var headingDuringSweep: String?
    /// 逆走査が始まってからのページ番号の表示の値
    var indicatorDuringSweep: String?
    /// ページを送るたびに、後ろの地図の地物も入れ替わる
    var mapFollowsPage = false
    private(set) var dragYs: [Double] = []
    /// 送らない別のページャの、ページ番号の表示の値
    var otherIndicator: String?
    private var page: Int { min(swipes, 3) }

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
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws { drags += 1; dragYs.append(fromY) }

    private func el(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, value: String? = nil,
                    _ x: Double, _ y: Double, _ w: Double, _ h: Double, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: depth, scrollable: scrollable)
    }

    func snapshot() async throws -> SnapshotResponse {
        reads += 1
        let dx: Double = jitters && drags % 2 == 1 ? 1 : 0
        let pageText = "全4ページ中の\(page + 1)ページ目"
        var elements = [
            el(1, "other", 0, 0, 402, 874, depth: 0),
            el(10, "other", value: "地図 \(reads)", 0, 0, 402, 874, depth: 1),
            el(2, "other", id: "map_feature", label: "地物 \(reads)", 100, 200, 40, 20, depth: 1),
            el(3, "pageIndicator", id: "pager", value: drags > 0 ? indicatorDuringSweep ?? pageText : pageText, 8, 844, 386, 14, depth: 1),
            el(4, "scrollView", id: "pager", 8 - dx, 700, 386, 130, depth: 1, scrollable: true),
            el(11, "other", 30 - dx, 710, 300, 50, depth: 2),
            el(12, "other", 30 - dx, 770, 300, 50, depth: 2),
            el(13, "other", id: "next_\(page)", label: "次の経路 \(page)", 394 - dx, 723, 211, 46, depth: 2),
            el(5, "other", id: "cell_\(page)", label: "経路 \(page)", 38 - dx, 723, 211, 46, depth: 2),
            el(6, "staticText", id: "time_\(page)", label: "\(48 + page)分", 38 - dx, 780, 49, 25, depth: 2),
        ]
        if mapFollowsPage {
            // 顔ぶれがページごとに入れ替わり、画面の外へはみ出す物もある(= 動いた範囲の推測が画面全体になる形)
            for i in 0..<8 {
                elements.insert(el(20 + i, "other", id: "site_\(page)_\(i)", label: "駅 \(page)-\(i)",
                                   i < 4 ? -60 : 100 + Double(i) * 30, 150 + Double(i) * 50, 30, 30, depth: 2), at: 2)
            }
        }
        if showsHeading { elements.append(el(7, "staticText", label: "見出し \(page)", 8, 640, 200, 20, depth: 1)) }
        if drags > 0, let headingDuringSweep { elements.append(el(8, "staticText", label: headingDuringSweep, 8, 740, 200, 20, depth: 1)) }
        if let otherIndicator { elements.append(el(9, "pageIndicator", id: "other", value: otherIndicator, 8, 400, 386, 14, depth: 1)) }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: elements, truncatedCount: 0)
    }
}

final class PagerReverseSweepTests: XCTestCase {

    private func execute(_ selector: String, on driver: AppDriver) async -> StepOutcome {
        var step = FlowStep(action: "scrollTo", locator: FTSelector.parse(selector).primary, direction: "left", maxSwipes: 8)
        step.scrollFrame = FTSelector.parse(".scrollView&&#pager").primary
        return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
    }

    /// 払った領域が動かなければ2本で止める(枠の外の地図の変化・1pt の揺れを「動いた」と数えない)
    func testTheSweepStopsWhenTheSweptAreaHoldsStill() async {
        for jitters in [false, true] {
            let driver = PagerOverMapDriver()
            driver.jitters = jitters
            let outcome = await execute("#absent", on: driver)
            let message = outcome.status.failureMessage ?? ""
            XCTAssertFalse(outcome.status.isSuccess)
            XCTAssertEqual(driver.drags, 2, "動かないページャを引き続けた(jitters=\(jitters)): \(message)")
            XCTAssertTrue(message.contains("moved nothing"), message)
            XCTAssertEqual(outcome.reverseSweep?.drags, 2)
        }
    }

    /// 枠の外のページ番号の表示は、目的のページに着いた読みで見つかったにする(通り過ぎない・逆走査も寄せもしない)
    func testAPageIndicatorOutsideTheFrameStopsTheSearchOnItsPage() async {
        let driver = PagerOverMapDriver()
        let outcome = await execute(".pageIndicator&&value=全4ページ中の3ページ目", on: driver)
        XCTAssertTrue(outcome.status.isSuccess, outcome.status.failureMessage ?? "")
        XCTAssertEqual(driver.swipes, 2)
        XCTAssertEqual(driver.drags, 0)
        XCTAssertEqual(outcome.resolvedElement?.type, "pageIndicator")
        XCTAssertNil(outcome.reverseSweep)
    }

    /// 対照: ページ番号の表示でない枠の外の一致は、従来どおり一覧の行として扱わない。記録は「枠の外」だけを言い「木に無い」と重ねない
    func testOtherMatchesOutsideTheFrameAreStillNotTheRow() async {
        let driver = PagerOverMapDriver()
        driver.showsHeading = true
        let outcome = await execute("見出し 2", on: driver)
        let message = outcome.status.failureMessage ?? ""
        XCTAssertFalse(outcome.status.isSuccess, "枠の外の見出しを行として見つかったにした")
        XCTAssertEqual(message.components(separatedBy: "round 2:").count - 1, 1, message)
        XCTAssertTrue(message.contains("round 2: only outside scrollFrame (8,640 200x20)"), message)
    }

    /// 最後の読みで枠の外に見えている対象は、失敗文がその事実と書き直し方を言う(逆向き・本数の案内だけだと、一覧を送り直しても見つからない)。
    /// 途中の読みでだけ見えた対象(見出し 2)には言わない
    func testTheFailureSaysTheTargetIsVisibleOutsideTheFrame() async {
        for (label, says) in [("見出し 3", true), ("見出し 2", false)] {
            let driver = PagerOverMapDriver()
            driver.showsHeading = true
            let message = await execute(label, on: driver).status.failureMessage ?? ""
            XCTAssertEqual(message.contains("is on the screen, but outside the scrollFrame"), says, message)
            XCTAssertEqual(message.contains("act on it without scrollTo"), says, message)
        }
        // withScroll… の中の select は空要素を返す(緑)。理由の文に同じ事実が載る
        let driver = PagerOverMapDriver()
        driver.showsHeading = true
        var step = FlowStep(action: "select", locator: FTSelector.parse("見出し 3").primary, direction: "left", maxSwipes: 8)
        step.scrollFrame = FTSelector.parse(".scrollView&&#pager").primary
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        guard case .skipped(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("write this step outside the withScroll"), reason)
    }

    /// 後ろの地図も一緒に動く画面で、逆走査は指定した枠の中をなぞる(動いた範囲の推測 = 画面全体を使うと地図を動かす)
    func testTheSweepStaysInsideTheGivenFrame() async {
        let driver = PagerOverMapDriver()
        driver.mapFollowsPage = true
        let outcome = await execute("#absent", on: driver)
        XCTAssertFalse(outcome.status.isSuccess)
        XCTAssertEqual(driver.drags, 2, outcome.status.failureMessage ?? "")
        XCTAssertTrue(driver.dragYs.allSatisfy { (700...830).contains($0) }, "指定した枠の外をなぞった: \(driver.dragYs)")
    }

    func testReverseSweepAreaPrefersTheGivenFrameOnlyWhenTheObservedOneSticksOut() {
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [], truncatedCount: 0)
        let given = FTRect(x: 8, y: 700, width: 386, height: 130), inner = FTRect(x: 20, y: 710, width: 300, height: 100)
        func area(_ scrolled: FTRect?, _ explicit: FTRect?) -> FTRect? {
            ContainerGeometry.reverseSweepArea(scrolled: scrolled, explicit: explicit, in: snapshot, isAndroid: false)
        }
        XCTAssertEqual(area(snapshot.screen, given), given)
        XCTAssertEqual(area(inner, given), inner)
        XCTAssertEqual(area(snapshot.screen, nil), snapshot.screen)
        XCTAssertNil(area(nil, given), "動いた範囲が分からない回に枠だけで撃ち始めた")
    }

    /// 枠の縁に付いただけの隣のページと、中心が枠の中に入る全画面の背景の文字を、動きに数えない
    func testHeldStillIgnoresTouchingNeighboursAndBackdropText() {
        func tree(_ area: FTRect, neighbour x: Double, map: String) -> SnapshotResponse {
            func el(_ ref: Int, _ id: String, _ value: String?, _ f: FTRect) -> ElementInfo {
                ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: value, placeholder: nil, enabled: true, frame: f, depth: 1)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [
                el(1, "map", map, FTRect(x: 0, y: 0, width: 402, height: 874)),
                el(2, "row", "行", FTRect(x: 20, y: area.y + 10, width: 200, height: 40)),
                el(3, "next", nil, FTRect(x: x, y: area.y + 10, width: 200, height: 40)),
            ], truncatedCount: 0)
        }
        let sheet = FTRect(x: 0, y: 400, width: 394, height: 474)
        func still(_ x: Double, _ map: String) -> Bool {
            ScrollMotionEvidence.heldStill(before: tree(sheet, neighbour: 394, map: "a"), after: tree(sheet, neighbour: x, map: map),
                                           area: sheet, pointScale: 1)
        }
        XCTAssertTrue(still(394, "b"), "背景の文字を動きに数えた")
        XCTAssertTrue(still(393, "a"), "縁の接触を動きに数えた")
        XCTAssertFalse(still(300, "a"), "入ってきた隣のページを見ていない")
    }

    /// 逆走査の読みも前向きと同じ規則で解決する(枠の外の見出しは採らず、ページ番号の表示は見切れと読まずに採る)
    func testTheSweepResolvesByTheSameRules() async {
        let heading = PagerOverMapDriver()
        heading.headingDuringSweep = "戻りの見出し"
        let missed = await execute("戻りの見出し", on: heading)
        XCTAssertGreaterThan(heading.drags, 0)
        XCTAssertFalse(missed.status.isSuccess, "逆走査が枠の外の見出しを行として拾った")

        let indicator = PagerOverMapDriver()
        indicator.indicatorDuringSweep = "戻りのページ"
        let found = await execute(".pageIndicator&&value=戻りのページ", on: indicator)
        XCTAssertGreaterThan(indicator.drags, 0)
        XCTAssertTrue(found.status.isSuccess, found.status.failureMessage ?? "")
    }

    /// ページ番号の表示が2つあれば例外にしない(送っていない隣のページャの「3ページ目」で成功しない)
    func testAnotherPagersIndicatorIsNotTheLandmark() async {
        let driver = PagerOverMapDriver()
        driver.otherIndicator = "隣の3ページ目"
        let outcome = await execute(".pageIndicator&&value=隣の3ページ目", on: driver)
        XCTAssertFalse(outcome.status.isSuccess, "隣のページャの表示で成功した")
        XCTAssertGreaterThan(driver.swipes, 0)
    }

    /// 動いているのに止まったと読まない: 枠より大きいカードの途中 + 固定のボタン・等間隔に並ぶ同じ見た目の行
    func testHeldStillSeesMotionOfTallCardsAndUniformRows() {
        let area = FTRect(x: 0, y: 100, width: 400, height: 600)
        func tree(_ frames: [(String, FTRect)]) -> SnapshotResponse {
            let elements = frames.enumerated().map { i, f in
                ElementInfo(ref: i + 1, type: f.0, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true, frame: f.1, depth: 1)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 874),
                                    elements: elements, truncatedCount: 0)
        }
        func card(_ y: Double) -> SnapshotResponse {
            tree([("scrollView", area), ("image", FTRect(x: 0, y: y, width: 400, height: 3000)),
                  ("button", FTRect(x: 330, y: 620, width: 56, height: 56))])
        }
        func rows(_ shift: Double) -> SnapshotResponse {
            tree((0..<4).map { ("cell", FTRect(x: 0, y: 120 + Double($0) * 119 + shift, width: 400, height: 100)) })
        }
        func still(_ a: SnapshotResponse, _ b: SnapshotResponse) -> Bool {
            ScrollMotionEvidence.heldStill(before: a, after: b, area: area, pointScale: 1)
        }
        XCTAssertFalse(still(card(-2030), card(-1760)), "枠より大きいカードの動きを見ていない")
        XCTAssertTrue(still(card(-2030), card(-2030)))
        XCTAssertFalse(still(rows(0), rows(3)), "同じ見た目の行のずれを揺れと読んだ")
        XCTAssertTrue(still(rows(0), rows(0)))
    }

    func testHeldStillLooksOnlyInsideTheArea() {
        let area = FTRect(x: 0, y: 700, width: 400, height: 100)
        func tree(row x: Double, _ label: String = "行", outside: String = "a", count: Int = 1) -> SnapshotResponse {
            var elements = [ElementInfo(ref: 1, type: "staticText", identifier: nil, label: outside, value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 0, y: 100, width: 50, height: 20), depth: 1)]
            for i in 0..<count {
                elements.append(ElementInfo(ref: 2 + i, type: "button", identifier: nil, label: label, value: nil, placeholder: nil,
                                            enabled: true, frame: FTRect(x: x + Double(i) * 120, y: 720, width: 100, height: 40), depth: 1))
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 874),
                                    elements: elements, truncatedCount: 0)
        }
        func still(_ a: SnapshotResponse, _ b: SnapshotResponse, scale: Double = 1) -> Bool {
            ScrollMotionEvidence.heldStill(before: a, after: b, area: area, pointScale: scale)
        }
        XCTAssertTrue(still(tree(row: 10), tree(row: 10, outside: "b")), "枠の外の変化を動いたと数えた")
        XCTAssertTrue(still(tree(row: 10), tree(row: 13)))
        XCTAssertFalse(still(tree(row: 10), tree(row: 14)), "下限ちょうどの動きを止まったと読んだ")
        XCTAssertTrue(still(tree(row: 10), tree(row: 20), scale: 3), "px の木で dp に換算していない")
        XCTAssertFalse(still(tree(row: 10), tree(row: 10, "別の行")), "文字の入れ替わりを止まったと読んだ")
        XCTAssertFalse(still(tree(row: 10), tree(row: 10, count: 2)))
        // 領域の中に何も無ければ木全体で比べる(材料の無い所を「止まった」で埋めない)
        XCTAssertFalse(still(tree(row: 10, count: 0), tree(row: 10, outside: "b", count: 0)))
    }
}
