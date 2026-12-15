// DSL の `scroll: .noScroll` の明示は、容器の外と報告された対象を引き戻す救済の払いも送らず、外のままなら押さずに断る(DR-332)。
// `.noScroll` は向き nil に畳まれて引数の省略と同じ形になるので、明示は `FlowStep.noScroll` で運ぶ —— その写しを tap / type /
// clearInput / hold ごとに実行して確かめる(省略した tap は従来どおり救済する = 対照)

import XCTest
@testable import FTCore
@testable import FTDSL

final class NoScrollMarkDSLTests: XCTestCase {
    /// 一覧 (0,230 390x462) の外 (0,783) に報告され続ける行。送り・ドラッグ・押下を数える
    private final class GhostDriver: AppDriver {
        private(set) var sends = 0
        private(set) var touches = 0
        private let screen = FTRect(x: 0, y: 0, width: 390, height: 844)
        private func el(_ ref: Int, _ type: String, _ depth: Int, _ y: Double, _ h: Double, id: String) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 390, height: h), depth: depth)
        }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen,
                             elements: [el(1, "scrollView", 1, 230, 462, id: "list_rows"),
                                        el(2, "cell", 2, 240, 60, id: "row_01"),
                                        el(3, "cell", 2, 300, 60, id: "row_02"),
                                        el(4, "cell", 2, 783, 60, id: "row_30")],
                             truncatedCount: 0)
        }
        func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
        func swipe(_ direction: FTSwipeDirection) async throws { sends += 1 }
        func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { sends += 1 }
        func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                  pressSeconds: Double, durationSeconds: Double) async throws { sends += 1 }
        func tap(ref: Int) async throws { touches += 1 }
        func tap(x: Double, y: Double) async throws { touches += 1 }
        func press(ref: Int, duration: Double) async throws { touches += 1 }
        func type(ref: Int?, text: String) async throws { touches += 1 }
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ driver: GhostDriver, _ body: () -> Void) {
        let core = FTDriveCore(driver: driver, platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-noscroll-mark-test.json"),
                               emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
    }

    func testExplicitNoScrollSendsNoRescueOnEachTouchCommand() {
        let commands: [(String, () -> Void)] = [
            ("tap", { tap("#row_30", scroll: .noScroll) }),
            ("type", { type("#row_30", "a", scroll: .noScroll) }),
            ("clearInput", { clearInput("#row_30", scroll: .noScroll) }),
            ("hold", { hold("#row_30", holdSeconds: 0.1, scroll: .noScroll) {} }),
        ]
        for (name, body) in commands {
            let driver = GhostDriver()
            run(driver, body)
            XCTAssertEqual(driver.sends, 0, "\(name): .noScroll なのに救済の払いを送った")
            XCTAssertEqual(driver.touches, 0, "\(name): 容器の外のまま押した")
        }
        let omitted = GhostDriver()
        run(omitted) { tap("#row_30") }
        XCTAssertGreaterThan(omitted.sends, 0, "対照: 省略した tap は救済する")
    }
}
