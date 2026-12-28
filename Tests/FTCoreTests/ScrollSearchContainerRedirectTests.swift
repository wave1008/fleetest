// 枠なしの払いが「nothing moved at all」で終わる経路で、木に唯一の scrollable があればその中で1回払い直す。
// ブリッジ既定の払い(path == nil)は一覧に当たらず、容器の中の座標つきの払いだけが動く画面を模す。

import XCTest
@testable import FTCore

private final class LowListDriver: AppDriver {
    private(set) var containers: [FTRect]
    /// 容器の中の払いが1本動いた後の一覧の枠(縮むヘッダ)
    var frameAfterFirstMove: FTRect?
    private(set) var lastPathRegion: FTRect?
    private(set) var defaultSwipes = 0
    private(set) var pathSwipes = 0
    /// 始点も終点も容器の中の払い(キーボードを閉じる前に作った全画面の軌跡は数えない)
    private(set) var containerPathSwipes = 0
    private var offset = 0.0
    /// false = 容器の中の払いも動かない(払い直しが効かない画面)
    var pathSwipeMoves = true
    /// 非 nil = hideKeyboard されるまで画面の大半を覆うキーボードが出ていて、木には上の欄だけが居る
    var keyboard: FTRect?
    /// true = ブリッジ既定の払いも一覧を動かす
    var defaultSwipeMoves = false
    var scrollActions: [String]? = ["up", "down"]
    /// 一覧の外に属する浮いたボタン。上から始まる払いは何も動かさない
    var floating: FTRect?
    let created = ContinuousClock.now
    private(set) var firstPathSwipeAfter: Duration?
    init(containers: [FTRect]) { self.containers = containers }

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
    func hideKeyboard() async throws { keyboard = nil }
    func swipe(_ direction: FTSwipeDirection) async throws { defaultSwipes += 1; if defaultSwipeMoves, defaultSwipes <= 2 { offset += 60 } }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        guard let path else { try await swipe(direction); return }
        pathSwipes += 1
        lastPathRegion = path.region
        let inside = containers.contains { c in
            c.x <= path.fromX && path.fromX <= c.x + c.width && c.y <= path.fromY && path.fromY <= c.y + c.height
                && c.y <= path.toY && path.toY <= c.y + c.height
        }
        if let floating, floating.containsClosed(x: path.fromX, y: path.fromY) { return }
        guard inside else {
            if defaultSwipeMoves { offset += 60 }
            return
        }
        containerPathSwipes += 1
        if firstPathSwipeAfter == nil { firstPathSwipeAfter = ContinuousClock.now - created }
        if pathSwipeMoves, containerPathSwipes <= 2 {
            offset += 60
            if let next = frameAfterFirstMove { containers = [next] }
        }
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = containers.enumerated().map { index, frame in
            ElementInfo(ref: 10 + index, type: "other", identifier: "list\(index)", label: nil, value: nil,
                        placeholder: nil, enabled: true, frame: frame, depth: 1,
                        scrollable: true, scrollActions: scrollActions)
        }
        elements.append(ElementInfo(ref: 1, type: "clickable", identifier: "anchor", label: "行", value: nil,
                                    placeholder: nil, enabled: true,
                                    frame: FTRect(x: 20, y: 800 - offset, width: 300, height: 56), depth: 2))
        if let floating {
            elements.append(ElementInfo(ref: 3, type: "button", identifier: "fab", label: "追加", value: nil,
                                        placeholder: nil, enabled: true, frame: floating, depth: 1))
        }
        if keyboard != nil {
            elements = [ElementInfo(ref: 2, type: "textField", identifier: "field", label: "欄", value: nil,
                                    placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 0, width: 2400, height: 18), depth: 2)]
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2400, height: 1080),
                                elements: elements, truncatedCount: 0, keyboardShown: keyboard != nil, keyboardFrame: keyboard)
    }
}

final class ScrollSearchContainerRedirectTests: XCTestCase {
    private let low = FTRect(x: 0, y: 680, width: 2400, height: 400)
    private func step() -> FlowStep {
        FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "up", maxSwipes: 8)
    }

    func testUniqueContainerHelper() async throws {
        let one = try await LowListDriver(containers: [low]).snapshot()
        XCTAssertNotNil(ContainerGeometry.uniqueScrollContainer(in: one, vertical: true))
        let two = try await LowListDriver(containers: [low, FTRect(x: 0, y: 0, width: 2400, height: 300)]).snapshot()
        XCTAssertNil(ContainerGeometry.uniqueScrollContainer(in: two, vertical: true))
    }

    func testRedirectsIntoTheOnlyContainerAndKeepsSearching() async throws {
        let driver = LowListDriver(containers: [low])
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertGreaterThan(driver.pathSwipes, 0, "容器の中で払い直していない")
        XCTAssertTrue(result.notes.contains(.scrollRedirectedToContainer), "\(result.notes)")
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertFalse(reason.contains("nothing moved at all"), reason)
        XCTAssertTrue(reason.contains("reached its end"), reason)
        // 払い直した後の移動量は容器(高さ 400)で量る。画面(1080)で量ると容器いっぱいの払いも「少し」と数える(探索 11/27 alocal F1)
        // (払い直す前の round 1 は画面の払いなので画面で量るのが正しい)
        XCTAssertTrue(reason.contains("moved 60 of 400, content went up"), reason)
    }

    /// 払い直した後に一覧の枠が変わったら、以降の払いは今の枠へ送る
    func testRedirectedSearchFollowsTheListFrameAfterItMoves() async throws {
        let driver = LowListDriver(containers: [low])
        let moved = FTRect(x: 0, y: 780, width: 2400, height: 300)
        driver.frameAfterFirstMove = moved
        _ = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertEqual(driver.lastPathRegion, moved)
    }

    /// 払い直しの始点が浮いたボタンに乗る画面では、脇から払って一覧を動かし、以降の払いも同じく避ける
    func testRedirectStartsBesideAFloatingButton() async throws {
        let driver = LowListDriver(containers: [FTRect(x: 0, y: 0, width: 2400, height: 1080)])
        driver.floating = FTRect(x: 1100, y: 700, width: 200, height: 200)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertTrue(result.notes.contains(.scrollRedirectedToContainer), "\(result.notes)")
        XCTAssertGreaterThanOrEqual(driver.containerPathSwipes, 2, "払い直した後の払いがボタンの上に戻っている")
    }

    /// 探索がキーボードを閉じた回は、閉じた後の木が比較の起点 = 画面の組み直しを払いの移動と数えない
    func testClosingTheKeyboardBeforeASwipeIsNotCountedAsMovement() async throws {
        let driver = LowListDriver(containers: [low])
        driver.keyboard = FTRect(x: 0, y: 20, width: 2400, height: 1060)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertNil(driver.keyboard, "前提: キーボードを閉じている")
        // 閉じた後は唯一の一覧の中を払う(画面の比の長さで払うと低い一覧の行を飛び越す)。閉じた分を移動と数えていない
        XCTAssertGreaterThan(driver.containerPathSwipes, 0)
        XCTAssertEqual(driver.defaultSwipes, 0, "\(result.status)")
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertFalse(reason.contains("round 1: not in the tree (moved"), reason)
    }

    /// 閉じた後の払いが実際に動かした分は移動と数える(払い直しは撃たない)
    func testASwipeThatMovesAfterClosingTheKeyboardStillCounts() async throws {
        let driver = LowListDriver(containers: [low])
        driver.keyboard = FTRect(x: 0, y: 20, width: 2400, height: 1060)
        driver.defaultSwipeMoves = true
        driver.scrollActions = ["backward", "up"]  // 送り切った後は端と申告している一覧
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertFalse(result.notes.contains(.scrollRedirectedToContainer), "\(result.notes)")
        XCTAssertEqual(driver.defaultSwipes, 0, "閉じた後は一覧の中を払う")
    }

    /// 既定の払いが少し動かしてから止まっても、一覧がまだ送れると申告していれば容器の中で払い直す
    /// (横向き + キーボードを閉じた後の `notExist(…, scroll: .up)` が、在る欄を注記なしで ✅ にした)
    func testRedirectsAfterTheDefaultSwipesStoppedShortOfTheDeclaredEdge() async throws {
        let driver = LowListDriver(containers: [low])
        driver.defaultSwipeMoves = true
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertGreaterThan(driver.defaultSwipes, 0, "前提: 既定の払いが動かしている")
        XCTAssertTrue(result.notes.contains(.scrollRedirectedToContainer), "\(result.notes) \(result.status)")
        XCTAssertGreaterThan(driver.containerPathSwipes, 0)
    }

    func testDoesNotRedirectWhenSeveralContainers() async throws {
        let driver = LowListDriver(containers: [low, FTRect(x: 0, y: 0, width: 2400, height: 300)])
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertEqual(driver.pathSwipes, 0)
        XCTAssertFalse(result.notes.contains(.scrollRedirectedToContainer))
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.contains("nothing moved at all"), reason)
    }

    /// 書かれた予算(select / exist の timeout)があっても、払い直しは予算を待つ前に撃つ(実測: SwiftUI の半分のシートの中の行へ
    /// select だけが既定 5 秒を待ってから送り直していた。tap は予算が無いので待たない)
    func testRedirectIsSentBeforeTheBudgetWait() async throws {
        let driver = LowListDriver(containers: [low])
        var budgeted = step()
        budgeted.timeout = 3
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(budgeted)
        XCTAssertTrue(result.notes.contains(.scrollRedirectedToContainer), "\(result.notes)")
        let first = try XCTUnwrap(driver.firstPathSwipeAfter)
        XCTAssertLessThan(first, .seconds(1.5), "予算の待ちを払ってから容器の中へ送り直した")
    }

    /// 払い直しが動かなければ予算の待ちへ戻る(払い直しのために待ちを飛ばしたまま打ち切ると、書かれた予算を縮める)
    func testUnmovedRedirectStillWaitsOutTheBudget() async throws {
        let driver = LowListDriver(containers: [low])
        driver.pathSwipeMoves = false
        var budgeted = step()
        budgeted.timeout = 2
        let start = ContinuousClock.now
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(budgeted)
        XCTAssertEqual(driver.pathSwipes, 1, "払い直しは1回だけ")
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - start, .seconds(2), "払い直しの後に予算を待たずに打ち切った")
        guard case .failed = result.status else { return XCTFail("\(result.status)") }
    }

    /// Flutter の iOS(指で払う構成)は、遊び以下の払いをタップと読む = 低い容器の中では払い直さない(行が押される)。
    /// 探索と端送りの両方。同じ高さでも他のフレームワークは払い直す(対照)
    func testFlutterDoesNotRedirectIntoAListShorterThanTheTouchSlop() async throws {
        for edge in [false, true] {
            for (framework, height, redirects) in [(AppUIFramework.flutter, 22.0, false), (.uikit, 22, true), (.flutter, 300, true)] {
                let driver = LowListDriver(containers: [FTRect(x: 0, y: 700, width: 2400, height: height)])
                let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: framework)
                _ = await executor.execute(edge ? FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 6) : step())
                XCTAssertEqual(driver.containerPathSwipes > 0, redirects, "edge=\(edge) \(framework) \(height)")
            }
        }
    }
}
