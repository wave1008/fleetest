// キーボード表示中の枠なしの探索で、払いの置き場(キーボードの上の容器)を見切れの判定に使わないことを固定する。
// 容器の外(上)に固定された見出しを「容器からはみ出した」と読み、動かない寄せを撃ってから注記していた(Pixel 4a・E2EX-CMP の入力画面の実測)

import XCTest
@testable import FTCore

/// 木の形は Pixel 4a の実測(1080x2340・キーボード y 1364〜): 見出しのエコーの文字が容器(y 807〜)の兄弟として容器の上に並ぶ
private final class HeaderAboveScrollerDriver: AppDriver {
    private let screen = FTRect(x: 0, y: 0, width: 1080, height: 2340)
    private(set) var drags = 0
    private(set) var swipes = 0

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
              pressSeconds: Double, durationSeconds: Double) async throws { drags += 1 }

    func snapshot() async throws -> SnapshotResponse {
        func el(_ ref: Int, _ type: String, _ id: String, _ f: FTRect, depth: Int, scrollable: Bool? = nil, actions: [String]? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: f, depth: depth, scrollable: scrollable, scrollActions: actions)
        }
        let elements = [
            el(1, "staticText", "txt_number_echo", FTRect(x: 44, y: 334, width: 185, height: 66), depth: 9),
            el(4, "staticText", "txt_focus_echo", FTRect(x: 44, y: 565, width: 245, height: 66), depth: 9),
            el(6, "staticText", "txt_bottom_echo", FTRect(x: 44, y: 719, width: 246, height: 22), depth: 9),
            el(7, "scrollView", "", FTRect(x: 0, y: 807, width: 1080, height: 1467), depth: 9, scrollable: true,
               actions: ["backward", "forward", "up", "down"]),
            el(10, "textField", "field_number", FTRect(x: 44, y: 921, width: 992, height: 176), depth: 10),
        ]
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0,
                                keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 1364, width: 1080, height: 976))
    }
}

final class KeyboardHeaderOutsideContainerTests: XCTestCase {
    func testHeaderAboveTheScrollerIsFoundWithoutClipRecovery() async throws {
        let driver = HeaderAboveScrollerDriver()
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let step = FlowStep(action: "select", locator: FlowLocator(id: "txt_bottom_echo"), direction: "down", maxSwipes: 4)
        var phase = StepExecutor.PhaseAccumulator()
        let result = try await executor.runScrollSearch(step: step, phase: &phase)
        XCTAssertTrue(result.found)
        XCTAssertNil(result.clipRecoveryUnresolved, "容器の外に固定された見出しを、容器からはみ出したと注記した")
        XCTAssertEqual(driver.drags + driver.swipes, 0, "見えている見出しへ見切れの寄せを撃った")
    }
}
