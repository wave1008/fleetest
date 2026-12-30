// 送れる容器の無い Android の View の画面では、見切れた対象を寄せるドラッグを撃たない(払いは始点の下の別の行を押す)。

import XCTest
@testable import FTCore

/// 画面(幅 1000・高さ 1000)の下端から 30 はみ出した行。何を撃っても動かない
private final class FixedRowsDriver: AppDriver {
    let elements: [ElementInfo]
    private(set) var sent = 0
    init(_ elements: [ElementInfo]) { self.elements = elements }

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
    func swipe(_ direction: FTSwipeDirection) async throws { sent += 1 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws { sent += 1 }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: NothingToScrollTests.screen, elements: elements, truncatedCount: 0)
    }
}

final class NothingToScrollTests: XCTestCase {
    fileprivate static let screen = FTRect(x: 0, y: 0, width: 1000, height: 1000)

    private func row(_ ref: Int, y: Double, type: String = "staticText", renderer: String? = "view",
                     scrollable: Bool? = nil, stateActions: [String]? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: "row_\(ref)", label: "行 \(ref)", value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 1000, height: 100), depth: 1, scrollable: scrollable, z: ref,
                    stateActions: stateActions, renderer: renderer)
    }

    private func holds(_ extra: ElementInfo? = nil, target: ElementInfo? = nil, truncated: Int = 0, isAndroid: Bool = true) -> Bool {
        let target = target ?? row(3, y: 930)
        let elements = [row(1, y: 100), row(2, y: 300)] + (extra.map { [$0] } ?? []) + [target]
        return NothingToScroll.holds(
            for: target, viewport: Self.screen,
            in: SnapshotResponse(sessionBundleID: nil, screen: Self.screen, elements: elements, truncatedCount: truncated),
            isAndroid: isAndroid)
    }

    func testPlainViewsWithoutAScrollerHaveNothingToScroll() {
        XCTAssertTrue(holds())
    }

    /// 1つでも送れるかもしれない材料があれば従来どおり寄せる(常に true にする変異で落ちる)
    func testAnythingThatMayScrollKeepsTheRecovery() {
        XCTAssertFalse(holds(row(9, y: 500, scrollable: true)), "申告された容器")
        XCTAssertFalse(holds(row(9, y: 500, type: "webView")), "中の一覧を申告しない")
        XCTAssertFalse(holds(row(9, y: 500, stateActions: ["expand"])), "引けば伸びるパネル")
        for renderer in ["compose", "virtual", "web", nil] {
            XCTAssertFalse(holds(row(9, y: 500, renderer: renderer)), renderer ?? "nil")
        }
        XCTAssertFalse(holds(truncated: 1), "落ちた要素の中に容器があるかもしれない")
        XCTAssertFalse(holds(isAndroid: false))
        XCTAssertFalse(holds(target: row(3, y: 960)), "中心が画面の外")
    }

    private func sends(renderer: String?) async -> (sent: Int, status: StepResult.Status) {
        let driver = FixedRowsDriver([row(1, y: 100, renderer: renderer), row(2, y: 300, renderer: renderer), row(3, y: 930, renderer: renderer)])
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_3"), direction: "down", maxSwipes: 4)
        let outcome = await StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables()).execute(step)
        return (driver.sent, outcome.status)
    }

    /// 配線: 探索が1本も払わずに見つかったで返す。出どころの申告が無い同じ木は従来どおり寄せる(判定を外すと同じ本数になって落ちる)
    func testTheSearchSendsNoDragWhenNothingScrolls() async {
        let views = await sends(renderer: "view")
        XCTAssertEqual(views.sent, 0)
        guard case .passed = views.status else { return XCTFail("\(views.status)") }
        let unknown = await sends(renderer: nil)
        XCTAssertGreaterThan(unknown.sent, 0)
    }
}
