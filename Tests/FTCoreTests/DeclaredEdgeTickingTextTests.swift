// 申告で端と分かっている端送り(scrollToTop / scrollToBottom)の猶予は、払わずに待っている間の文字の変化では数え直さない。
// 破ると: 毎秒表示が変わる行(動いているタイマー)のある一覧で猶予が満ちず、上限(50)まで読み続けて約3分かかる / DSL は 120 秒で赤

import XCTest
@testable import FTCore

/// 先頭に居ると申告する一覧。同じ id の行の文字だけが毎秒変わる(文字の幅で x も動く)
private final class TickingRowsDriver: AppDriver {
    private let born = ContinuousClock.now
    private(set) var swipes = 0
    private(set) var reads = 0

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
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func snapshot() async throws -> SnapshotResponse {
        reads += 1
        let seconds = Int((ContinuousClock.now - born) / .seconds(1))
        return DeclaredEdgeTickingTextTests.tree(rows: 3, text: "残り \(60 - seconds)", x: 20 + Double(seconds % 3))
    }
}

final class DeclaredEdgeTickingTextTests: XCTestCase {
    fileprivate static func tree(rows: Int, text: String, x: Double = 20, firstY: Double = 600) -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 0, y: 516, width: 1280, height: 2268), depth: 1,
                                    scrollable: true, scrollActions: ["forward", "down"])]
        for i in 0..<rows {
            elements.append(ElementInfo(ref: 2 + i, type: "staticText", identifier: "timer_text", label: "\(text) #\(i)", value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: x, y: firstY + Double(i) * 300, width: 900, height: 200), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2800),
                                elements: elements, truncatedCount: 0)
    }

    func testTickingRowsDoNotKeepTheDeclaredEdgeFromSettling() async {
        let driver = TickingRowsDriver()
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollToEdge", direction: "down", maxSwipes: 6))
        guard case .passed = outcome.status else { return XCTFail("申告の端で終わるはず: \(outcome.status)") }
        XCTAssertEqual(driver.swipes, 0, "先頭と申告された一覧を払った")
        XCTAssertFalse((outcome.driverFallback ?? "").contains("stopped at the limit"), outcome.driverFallback ?? "")
        XCTAssertLessThan(driver.reads, 12, "猶予が満ちずに読み直しを繰り返した")
    }

    private func restarts(from: SnapshotResponse, to: SnapshotResponse, sentBetween: Int) -> Bool {
        EdgeGrace.restarts(since: (2, from), sent: 2 + sentBetween, tree: to) {
            StepExecutor.edgeSignature($0, contentRegion: from.elements[0].frame, vertical: true, positionsOnly: true)
        }
    }

    func testOnlyPositionChangesRestartTheGraceWhileWaiting() {
        let base = Self.tree(rows: 3, text: "a")
        XCTAssertFalse(restarts(from: base, to: Self.tree(rows: 3, text: "b", x: 24), sentBetween: 0))
        XCTAssertTrue(restarts(from: base, to: Self.tree(rows: 4, text: "a"), sentBetween: 0), "行の描き足しは中身の動き")
        XCTAssertTrue(restarts(from: base, to: Self.tree(rows: 3, text: "a", firstY: 560), sentBetween: 0), "行のずれは中身の動き")
    }

    /// 払った後の読みは、位置が同じ(同じ並びへ飛ぶ一覧)でも文字の変化で数え直す
    func testAfterASwipeATextChangeRestartsTheGrace() {
        let base = Self.tree(rows: 3, text: "a")
        XCTAssertTrue(restarts(from: base, to: Self.tree(rows: 3, text: "b"), sentBetween: 1))
        XCTAssertTrue(EdgeGrace.restarts(since: nil, sent: 0, tree: base) { _ in "" })
    }
}
