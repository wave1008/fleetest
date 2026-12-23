// スコープ(`#shelf >> #item`)の最内の容器が払う軸に動く scrollable なら、枠を書かない探索がその中を払う(横の棚の項目を探す横の探索が縦の一覧の行を押さない)
import XCTest
@testable import FTCore

final class ScopeScrollFrameTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)
    private let shelfFrame = FTRect(x: 48, y: 2355, width: 1184, height: 180)

    private func el(_ ref: Int, depth: Int, _ frame: FTRect, id: String? = nil, scrollable: Bool? = nil, actions: [String]? = nil,
                    type: String = "button") -> ElementInfo {
        ElementInfo(ref: ref, type: scrollable == true ? "scrollView" : type, identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: depth, scrollable: scrollable, scrollActions: actions)
    }

    /// 縦の一覧(画面全体)の上に横の棚。棚の項目は `tag_00`〜
    private func tree(shelfActions: [String]? = ["left", "right"], shelfScrollable: Bool = true, keyboard: Bool = false,
                      shelfFrame custom: FTRect? = nil) -> SnapshotResponse {
        let shelf = custom ?? shelfFrame
        var elements = [
            el(1, depth: 1, FTRect(x: 0, y: 200, width: 1280, height: 2400), id: "list_rows", scrollable: true, actions: ["up", "down"]),
            el(2, depth: 2, FTRect(x: 0, y: 1400, width: 1280, height: 160), id: "row_05"),
            el(3, depth: 2, shelf, id: "carousel_tags", scrollable: shelfScrollable ? true : nil, actions: shelfScrollable ? shelfActions : nil),
        ]
        for i in 0..<3 {
            elements.append(el(10 + i, depth: 3, FTRect(x: shelf.x + Double(i) * 360, y: shelf.y, width: 360, height: min(168, shelf.height)),
                               id: "tag_0\(i)"))
        }
        var snapshot = SnapshotResponse(sessionBundleID: "app", screen: screen, elements: elements, truncatedCount: 0)
        if keyboard { snapshot.keyboardFrame = FTRect(x: 0, y: 1900, width: 1280, height: 956) }
        return snapshot
    }

    private func scoped(_ inner: String = "carousel_tags", outer: [FlowLocator]? = nil) -> FlowLocator {
        FlowLocator(id: "tag_16", scope: (outer ?? []) + [FlowLocator(id: inner)])
    }

    func testHorizontalShelfScopeGivesTheShelfForHorizontalSearch() {
        let frame = ScopeScrollFrame.implicitFrame(locator: scoped(), in: tree(), vertical: false)
        XCTAssertEqual(frame, FlowLocator(id: "carousel_tags"))
        XCTAssertEqual(ScrollFrameResolution.resolve(try XCTUnwrap(frame), in: tree(), vertical: false)?.ref, 3)
    }

    /// 棚の枠からはみ出す子(SwiftUI)・丸ごと収まる子が2つの棚(RN)は並びが言えない = 内容の広さで横と言う
    private func unflowingShelf(contentWidth: Double?) -> SnapshotResponse {
        var snapshot = tree(shelfActions: nil)
        for i in snapshot.elements.indices {
            if snapshot.elements[i].ref >= 10 { snapshot.elements[i].frame.height = shelfFrame.height + 6 }
            if snapshot.elements[i].ref == 3, let contentWidth {
                snapshot.elements[i].scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: contentWidth,
                                                                 contentHeight: shelfFrame.height, visibleWidth: shelfFrame.width,
                                                                 visibleHeight: shelfFrame.height)
            }
        }
        return snapshot
    }

    func testContentExtentGivesTheAxisWhenTheChildrenFlowCannot() {
        XCTAssertEqual(ScopeScrollFrame.implicitFrame(locator: scoped(), in: unflowingShelf(contentWidth: 3000), vertical: false),
                       FlowLocator(id: "carousel_tags"))
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: unflowingShelf(contentWidth: nil), vertical: false))
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: unflowingShelf(contentWidth: shelfFrame.width), vertical: false))
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: unflowingShelf(contentWidth: 3000), vertical: true))
    }

    /// 広さも向きも申告しない木(XCUITest): 段に並ぶ子が左右の縁を越えていれば横の棚
    func testShelfShapeGivesTheAxisWhenNothingIsDeclared() {
        var snapshot = unflowingShelf(contentWidth: nil)
        for i in snapshot.elements.indices {
            if snapshot.elements[i].ref == 1 { snapshot.elements[i].scrollActions = nil }
            if snapshot.elements[i].ref >= 10 {
                snapshot.elements[i].frame.height = shelfFrame.height + 3
                snapshot.elements[i].frame.x = shelfFrame.x + Double(snapshot.elements[i].ref - 10) * 500
                snapshot.elements[i].frame.width = 480
            }
        }
        XCTAssertEqual(ScopeScrollFrame.implicitFrame(locator: scoped(), in: snapshot, vertical: false), FlowLocator(id: "carousel_tags"))
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: snapshot, vertical: true))
    }

    /// Flutter の木: id は入れ物、送れるのは同じ枠の id の無い子
    private func wrapped(innerFrame: FTRect? = nil, actions: [String] = ["left", "right"]) -> SnapshotResponse {
        var snapshot = tree(shelfScrollable: false)
        let at = snapshot.elements.firstIndex { $0.ref == 3 }! + 1
        for i in at..<snapshot.elements.count { snapshot.elements[i].depth += 1 }
        snapshot.elements.insert(el(4, depth: 3, innerFrame ?? shelfFrame, scrollable: true, actions: actions), at: at)
        return snapshot
    }

    func testWrapperWithTheOnlyScrollerInItsFrameGivesTheWrapper() {
        XCTAssertEqual(ScopeScrollFrame.implicitFrame(locator: scoped(), in: wrapped(), vertical: false), FlowLocator(id: "carousel_tags"))
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: wrapped(), vertical: true))
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: wrapped(actions: ["up", "down"]), vertical: false))
        let narrower = FTRect(x: shelfFrame.x, y: shelfFrame.y + 60, width: shelfFrame.width, height: 120)
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: wrapped(innerFrame: narrower), vertical: false))
    }

    /// 探索が払い先を自分で選ぶ数え方は広げない。送っていない容器の数え方は同じ棚を数える(notExist の注記の材料)
    func testOnlyTheExtentAwareCountIncludesTheUnflowingShelf() {
        let snapshot = unflowingShelf(contentWidth: 3000)
        XCTAssertFalse(ContainerGeometry.scrollContainers(in: snapshot, vertical: false).contains { $0.ref == 3 })
        XCTAssertTrue(ContainerGeometry.scrollContainersIncludingExtent(in: snapshot, vertical: false).contains { $0.ref == 3 })
        let executor = StepExecutor(driver: Driver(snapshot), isAndroid: false, tunables: RunTunables())
        func areas(_ snapshot: SnapshotResponse) -> Int {
            var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 2,
                                                         stoppedUnmoving: true, contentEverMoved: false)
            executor.recordSameAxisAreas(&result, step: FlowStep(action: "notExists", direction: "right"), snapshot: snapshot,
                                         vertical: false, swept: nil)
            return result.sameAxisAreas
        }
        XCTAssertEqual(areas(snapshot), 1)
        XCTAssertEqual(areas(unflowingShelf(contentWidth: shelfFrame.width)), 0)
    }

    /// 汎用の forward だけを申告し `scrollAxis` で横と言う棚(子が1つ = 並びで軸が言えない)は、縦の探索の暗黙の枠にしない
    func testScrollAxisOfTheOtherAxisStaysNil() {
        var snapshot = tree(shelfActions: ["forward"])
        snapshot.elements = snapshot.elements.filter { $0.ref != 11 && $0.ref != 12 }
        if let i = snapshot.elements.firstIndex(where: { $0.ref == 3 }) { snapshot.elements[i].scrollAxis = "horizontal" }
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: snapshot, vertical: true))
        XCTAssertEqual(ScopeScrollFrame.implicitFrame(locator: scoped(), in: snapshot, vertical: false), FlowLocator(id: "carousel_tags"),
                       "横と申告した棚は、子が1つでも横の探索の枠にする")
    }

    func testOuterScopeIsKeptOnTheFrame() {
        let outer = FlowLocator(id: "list_rows")
        let frame = ScopeScrollFrame.implicitFrame(locator: scoped(outer: [outer]), in: tree(), vertical: false)
        XCTAssertEqual(frame?.id, "carousel_tags")
        XCTAssertEqual(frame?.scope, [outer])
    }

    func testCounterExamplesStayNil() {
        // 横の棚を縦に探す(逆の軸)
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: tree(), vertical: true))
        // 縦の一覧のスコープを横に探す
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped("list_rows"), in: tree(), vertical: false))
        // scrollable でない入れ物
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: tree(shelfScrollable: false), vertical: false))
        // 容器が木に無い
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped("missing"), in: tree(), vertical: false))
        // スコープ無し・ロケータ無し
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: FlowLocator(id: "tag_16"), in: tree(), vertical: false))
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: nil, in: tree(), vertical: false))
        // キーボード表示中
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: tree(keyboard: true), vertical: false))
    }

    /// 申告の無い木(iOS の in-app の CMP・Flutter)は scrollable を申告しない = 判定できず nil
    func testUndeclaredTreeStaysNil() {
        var snapshot = tree(shelfScrollable: false)
        snapshot.elements[2].scrollable = nil
        XCTAssertNil(ScopeScrollFrame.implicitFrame(locator: scoped(), in: snapshot, vertical: false))
    }

    final class Driver: AppDriver {
        let tree: SnapshotResponse
        private(set) var starts: [(x: Double, y: Double)?] = []
        private(set) var drags: [(fromX: Double, fromY: Double, toX: Double, toY: Double)] = []
        init(_ tree: SnapshotResponse) { self.tree = tree }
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
        func swipe(_ direction: FTSwipeDirection) async throws { starts.append(nil) }
        func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
            starts.append(path.map { ($0.fromX, $0.fromY) })
        }
        func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
            starts.append((fromX, fromY))
            drags.append((fromX, fromY, toX, toY))
        }
        func snapshot() async throws -> SnapshotResponse { tree }
    }

    private func firstStart(of step: FlowStep, tree: SnapshotResponse) async -> (Bool, StepOutcome) {
        let driver = Driver(tree)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step)
        guard let first = driver.starts.first, let start = first else { return (false, result) }
        let f = shelfFrame
        return (start.x >= f.x && start.x <= f.x + f.width && start.y >= f.y && start.y <= f.y + f.height, result)
    }

    /// 枠を書かない横の探索の払いの始点が棚の中に入る。スコープを外した同じ探索は棚の中から始まらない(縦の一覧の行の上)
    func testSearchSwipesInsideTheScopedShelf() async {
        let scopedStep = FlowStep(action: "scrollTo", locator: scoped(), direction: "right", maxSwipes: 1)
        let (inside, _) = await firstStart(of: scopedStep, tree: tree())
        XCTAssertTrue(inside, "スコープの棚の中から払わなかった")
        let unscoped = FlowStep(action: "scrollTo", locator: FlowLocator(id: "tag_16"), direction: "right", maxSwipes: 1)
        let (insideUnscoped, _) = await firstStart(of: unscoped, tree: tree())
        XCTAssertFalse(insideUnscoped, "陽性対照: スコープの無い探索は棚の中から始まらない")
    }

    /// ほとんど画面外の容器でも既存の「mostly off-screen」の経路が効く = 横の探索の最初の払いは外側の縦の容器を送る縦のドラッグ
    func testMostlyOffScreenShelfUsesTheBringIntoViewPath() async {
        let driver = Driver(tree(shelfFrame: FTRect(x: 48, y: 2820, width: 1184, height: 180)))
        _ = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: scoped(), direction: "right", maxSwipes: 2))
        guard let first = driver.drags.first else { return XCTFail("外側を送るドラッグが無い: \(driver.starts)") }
        XCTAssertEqual(first.fromX, first.toX, accuracy: 1, "最初のドラッグは縦(外側の一覧を送って棚を窓へ入れる)")
        XCTAssertNotEqual(first.fromY, first.toY)
    }
}
