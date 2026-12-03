import XCTest
@testable import FTCore

/// 折り返した文中リンク(子の枠 = 2行の外接矩形)の押す点は XCTest の hitPoint(取れなければ中心)。
/// witness: iOS の AX 文字サイズで子 (16,176 353x66)・hitPoint (281.2,192.8) は効き、中心 (192.5,209) は link=none
final class LinkTextHitPointTests: XCTestCase {
    private static let paragraph = ElementInfo(ref: 1, type: "staticText", identifier: "terms", label: "Read the privacy policy",
                                               value: nil, placeholder: nil, enabled: true,
                                               frame: FTRect(x: 0, y: 160, width: 400, height: 100), depth: 1)
    private static func link(height: Double) -> ElementInfo {
        ElementInfo(ref: 2, type: "link", identifier: nil, label: "privacy policy", value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: 176, width: 353, height: height), depth: 2)
    }

    private func run(inApp: [ElementInfo], xcuitest: [ElementInfo], hitPoint: (x: Double, y: Double)?,
                     answer: HitTestAnswer = .hittable(true)) async -> (StepOutcome, HitPointFakeDriver, FakeAppDriver) {
        let primary = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [inApp])
        let td = HitPointFakeDriver(elements: xcuitest, answer: answer, hitPoint: hitPoint)
        let executor = StepExecutor(driver: primary, typeDriver: td, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.links"
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "terms"))
        step.linkText = "privacy policy"
        return (await executor.execute(step), td, primary)
    }

    /// XCUITest の木の分岐(主の木に子の文字が無い): hitPoint が返ればその点・返らなければ中心
    func testXCUITestTreeBranchPressesTheHitPointOrElseTheCentre() async {
        let tree = [Self.paragraph, Self.link(height: 66)]
        let (hit, hitDriver, _) = await run(inApp: [Self.paragraph], xcuitest: tree, hitPoint: (281.2, 192.8))
        guard case .passed = hit.status else { return XCTFail("\(hit.status)") }
        XCTAssertEqual(hitDriver.taps.map { [$0.0, $0.1] }, [[281.2, 192.8]])
        XCTAssertTrue((hit.driverFallback ?? "").contains("the point XCTest presses"), hit.driverFallback ?? "nil")

        let (none, noneDriver, _) = await run(inApp: [Self.paragraph], xcuitest: tree, hitPoint: nil)
        guard case .passed = none.status else { return XCTFail("\(none.status)") }
        XCTAssertEqual(noneDriver.taps.map { [$0.0, $0.1] }, [[192.5, 209]])
        XCTAssertTrue((none.driverFallback ?? "").contains("the centre of its frame"), none.driverFallback ?? "nil")
    }

    /// 枠の外の点・押せないと答えた点は使わず中心
    func testAHitPointOutsideTheFrameOrNotHittableFallsBackToTheCentre() async {
        let tree = [Self.paragraph, Self.link(height: 66)]
        let (outside, d1, _) = await run(inApp: [Self.paragraph], xcuitest: tree, hitPoint: (5, 5))
        guard case .passed = outside.status else { return XCTFail("\(outside.status)") }
        XCTAssertEqual(d1.taps.map { [$0.0, $0.1] }, [[192.5, 209]])
        let (no, d2, _) = await run(inApp: [Self.paragraph], xcuitest: tree, hitPoint: (281.2, 192.8), answer: .hittable(false))
        guard case .passed = no.status else { return XCTFail("\(no.status)") }
        XCTAssertEqual(d2.taps.map { [$0.0, $0.1] }, [[192.5, 209]])
    }

    /// 主の木で点が決まる経路: 枠が1行の高さを超えるときだけ XCUITest の木を読んで hitPoint へ差し替える
    func testPrimaryTreePointIsReplacedOnlyWhenTheFrameMayWrap() async {
        let tall = [Self.paragraph, Self.link(height: 66)]
        let (wrapped, d1, p1) = await run(inApp: tall, xcuitest: tall, hitPoint: (281.2, 192.8))
        guard case .passed = wrapped.status else { return XCTFail("\(wrapped.status)") }
        XCTAssertEqual(d1.taps.map { [$0.0, $0.1] }, [[281.2, 192.8]])
        XCTAssertEqual(d1.snapshotCount, 1)
        XCTAssertEqual(p1.coordinateTaps.count, 0, "in-app の座標タップへ回した")

        // 1行の高さ(境界 = wrapSuspectMinHeight ちょうど)は読まない・聞かない(従来の経路 = in-app の座標タップ)。
        // 境界はリテラルで固定する(記号だけで呼ぶと値を変えても緑のまま)
        XCTAssertEqual(LinkTextLocator.wrapSuspectMinHeight, 24)
        let one = [Self.paragraph, Self.link(height: LinkTextLocator.wrapSuspectMinHeight)]
        let (single, d2, p2) = await run(inApp: one, xcuitest: one, hitPoint: (281.2, 192.8))
        guard case .passed = single.status else { return XCTFail("\(single.status)") }
        XCTAssertEqual(d2.snapshotCount, 0)
        XCTAssertEqual(d2.hitQueries, 0)
        XCTAssertEqual(p2.coordinateTaps.count, 1)

        // 高い枠でも hitPoint が無ければ従来どおり(in-app の座標タップ・中心)
        let (nohit, d3, p3) = await run(inApp: tall, xcuitest: tall, hitPoint: nil)
        guard case .passed = nohit.status else { return XCTFail("\(nohit.status)") }
        XCTAssertTrue(d3.taps.isEmpty)
        XCTAssertEqual(p3.coordinateTaps.map { [$0.x, $0.y] }, [[192.5, 209]])
    }

    /// DR-257 の追補(Flutter の iOS・AX の文字サイズで測った枠): XCTest の押す点が外接矩形の中心と同じ(= 聞いても nil)とき、段落の前後の片を
    /// 引いた残りの中心を押す。中心 (145,366.5) は前の片「 さんが 」の枠の中 = in-app はそちらを activate して link=none だった
    func testWrappedLinkWithoutAHitPointPressesThePartNoOtherSpanCovers() async {
        func el(_ ref: Int, _ type: String, _ id: String?, _ label: String?, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: w, height: h), depth: depth)
        }
        let post = el(10, "other", "txt_post", nil, 16, 329, 370, 74, 8)
        let spans = [el(11, "link", nil, "@alice", 12, 328, 88, 40, 9), el(12, "staticText", nil, " さんが ", 91, 328, 101, 40, 9),
                     el(13, "link", nil, "https://example.com/a", 12, 328, 266, 77, 9), el(14, "staticText", nil, " を共有しました", 194, 365, 194, 40, 9)]
        // Simulator の答え = 押す点が外接矩形の中心そのもの。押せると答えて点が無い回も同じ
        func run(inApp: [ElementInfo], xcuitest: [ElementInfo], hitPoint: (x: Double, y: Double)? = (145, 366.5)) async -> (StepOutcome, HitPointFakeDriver, FakeAppDriver) {
            let primary = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [inApp])
            let td = HitPointFakeDriver(elements: xcuitest, answer: .hittable(true), hitPoint: hitPoint)
            let executor = StepExecutor(driver: primary, typeDriver: td, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
            executor.launchedBundleID = "com.example.links"
            var step = FlowStep(action: "tap", locator: FlowLocator(id: "txt_post"))
            step.linkText = "https://example.com/a"
            return (await executor.execute(step), td, primary)
        }
        // 主の木に子がある経路(Flutter の inapp-boost): in-app の座標タップで残りの中心
        let (primaryOutcome, _, p1) = await run(inApp: [post] + spans, xcuitest: [post] + spans)
        guard case .passed = primaryOutcome.status else { return XCTFail("\(primaryOutcome.status)") }
        XCTAssertEqual(p1.coordinateTaps.map { [$0.x, $0.y] }, [[210.5, 346.5]])
        XCTAssertTrue((primaryOutcome.driverFallback ?? "").contains("no other text of the paragraph covers"), primaryOutcome.driverFallback ?? "nil")
        // XCUITest の木の分岐(主の木に子が無い): 本物のタッチで同じ点
        let (treeOutcome, d2, _) = await run(inApp: [post], xcuitest: [post] + spans)
        guard case .passed = treeOutcome.status else { return XCTFail("\(treeOutcome.status)") }
        XCTAssertEqual(d2.taps.map { [$0.0, $0.1] }, [[210.5, 346.5]])
        XCTAssertTrue((treeOutcome.driverFallback ?? "").contains("no other text of the paragraph covers"), treeOutcome.driverFallback ?? "nil")
        let (_, _, p3) = await run(inApp: [post] + spans, xcuitest: [post] + spans, hitPoint: nil)
        XCTAssertEqual(p3.coordinateTaps.map { [$0.x, $0.y] }, [[210.5, 346.5]])
        // 押せないと答えた回は計算した点を使わず中心
        let primary = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [[post] + spans])
        let td = HitPointFakeDriver(elements: [post] + spans, answer: .hittable(false), hitPoint: nil)
        let executor = StepExecutor(driver: primary, typeDriver: td, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.links"
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "txt_post"))
        step.linkText = "https://example.com/a"
        _ = await executor.execute(step)
        XCTAssertEqual(primary.coordinateTaps.map { [$0.x, $0.y] }, [[145, 366.5]])
    }

    /// DR-254 の救済: hitPoint が返ればその点・返らなければ中心
    func testSearchMissRescuePressesTheHitPointOrElseTheCentre() async {
        let row = ElementInfo(ref: 3, type: "staticText", identifier: nil, label: "two line label", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 16, y: 300, width: 353, height: 66), depth: 1)
        for (point, expected) in [((281.2, 312.0) as (x: Double, y: Double)?, [281.2, 312.0]), (nil, [192.5, 333.0])] {
            let primary = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [[]])
            let td = HitPointFakeDriver(elements: [row], answer: .hittable(true), hitPoint: point)
            let executor = StepExecutor(driver: primary, typeDriver: td, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
            executor.launchedBundleID = "com.example.links"
            let step = FlowStep(action: "tap", locator: FlowLocator(label: "two line label"), direction: "down", maxSwipes: 1,
                                occlusionGuard: false)
            let outcome = await executor.execute(step)
            guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
            XCTAssertEqual(td.taps.map { [$0.0, $0.1] }, [expected])
        }
    }
}

/// XCUITest ブリッジの擬似: 木・押せるかの答え・押す点を持ち、座標タップと問い合わせを記録する
private final class HitPointFakeDriver: AppDriver, @unchecked Sendable {
    let elements: [ElementInfo]
    let answer: HitTestAnswer
    let hitPoint: (x: Double, y: Double)?
    private(set) var taps: [(Double, Double)] = []
    private(set) var snapshotCount = 0
    private(set) var hitQueries = 0

    init(elements: [ElementInfo], answer: HitTestAnswer, hitPoint: (x: Double, y: Double)?) {
        self.elements = elements
        self.answer = answer
        self.hitPoint = hitPoint
    }

    func hitTest(ref: Int) async throws -> HitTestAnswer { answer }
    func hitTest(query: HitTestQuery) async -> HitTestAnswer { answer }
    func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        hitQueries += 1
        return HitTestDetail(answer: answer, pointX: hitPoint?.x, pointY: hitPoint?.y)
    }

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
    func tap(x: Double, y: Double) async throws { taps.append((x, y)) }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        snapshotCount += 1
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: elements, truncatedCount: 0)
    }
}
