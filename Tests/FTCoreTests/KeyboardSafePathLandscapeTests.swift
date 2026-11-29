// Android の横向きでキーボードが画面の中心線をまたぐと、path のある払いも帯の中へ作り直す(滑らせ入力で欄に単語が入った・2026-11-29 の探索)

import XCTest
@testable import FTCore

final class KeyboardSafePathLandscapeTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 2340, height: 1080)
    private let keyboard = FTRect(x: 136, y: 344, width: 2204, height: 736)

    private func snapshot() -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                         keyboardShown: true, keyboardFrame: keyboard)
    }

    private func executor(android: Bool) -> StepExecutor {
        StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()),
                     releasesScrollTouch: true, isAndroid: android, tunables: RunTunables(), uiFramework: .compose)
    }

    /// 全画面の viewport が作る、キーボードの上を通る軌跡(始点 y=900・終点 y=600)
    private let acrossKeyboard = FTSwipePath(fromX: 1200, fromY: 900, toX: 1200, toY: 600)

    func testPathStartingInsideTheKeyboardIsRebuiltInsideTheBand() async throws {
        var phase = StepExecutor.PhaseAccumulator()
        let made = try await executor(android: true).keyboardSafePath(
            acrossKeyboard, direction: .up, in: snapshot(), step: FlowStep(), phase: &phase)
        let path = try XCTUnwrap(made)
        XCTAssertNotEqual(path, acrossKeyboard)
        for y in [path.fromY, path.toY] { XCTAssertLessThan(y, keyboard.y) }
        XCTAssertGreaterThan(path.distance, 0)
    }

    /// 指を下ろす向き(上へ送る)の払いも、始点がステータスバーの帯(上端から 48dp)に入らない(Pixel 4a の横向きで通知シェードを引き出した)
    func testFingerDownPathDoesNotStartInTheStatusBarBand() async throws {
        var phase = StepExecutor.PhaseAccumulator()
        let downAcross = FTSwipePath(fromX: 1200, fromY: 600, toX: 1200, toY: 900)
        let made = try await executor(android: true).keyboardSafePath(
            downAcross, direction: .down, in: snapshot(), step: FlowStep(), phase: &phase)
        let path = try XCTUnwrap(made)
        for y in [path.fromY, path.toY] {
            XCTAssertGreaterThanOrEqual(y, 48, "ステータスバーの帯(48dp。定数で書くと定数を 0 にした変異が素通りする)")
            XCTAssertLessThan(y, keyboard.y)
        }
    }

    func testPathOutsideTheKeyboardIsKept() async throws {
        var phase = StepExecutor.PhaseAccumulator()
        let above = FTSwipePath(fromX: 1200, fromY: 300, toX: 1200, toY: 100)
        let made = try await executor(android: true).keyboardSafePath(
            above, direction: .up, in: snapshot(), step: FlowStep(), phase: &phase)
        XCTAssertEqual(made, above)
    }

    func testIOSKeepsThePath() async throws {
        var phase = StepExecutor.PhaseAccumulator()
        let made = try await executor(android: false).keyboardSafePath(
            acrossKeyboard, direction: .up, in: snapshot(), step: FlowStep(), phase: &phase)
        XCTAssertEqual(made, acrossKeyboard)
    }

    /// 見切れの寄せの slowDrag の容器: 帯が中心線をまたぐ形では ScrollGeometry.viewport が画面全体を返すので、帯の中へ収める
    func testClipRecoveryViewportStaysAboveTheKeyboardOnAndroid() {
        XCTAssertEqual(ScrollGeometry.viewport(screen, excludingKeyboard: keyboard), screen)
        let area = executor(android: true).keyboardAvoidingViewport(screen, screen: screen, keyboard: keyboard)
        // 上端のステータスバーの分(48dp。この偽ドライバは 1pt = 1)を外す = 上端から指を下ろして通知シェードを引き出さない
        XCTAssertEqual(area.y, 48)
        XCTAssertEqual(area.height, keyboard.y - 48)
        XCTAssertEqual(executor(android: false).keyboardAvoidingViewport(screen, screen: screen, keyboard: keyboard), screen)
    }

    func testViewportAlreadyClippedIsUnchanged() {
        let portrait = FTRect(x: 0, y: 0, width: 1080, height: 2340)
        let kb = FTRect(x: 0, y: 1500, width: 1080, height: 840)
        let expected = ScrollGeometry.viewport(portrait, excludingKeyboard: kb)
        XCTAssertEqual(executor(android: true).keyboardAvoidingViewport(portrait, screen: portrait, keyboard: kb), expected)
    }
}
