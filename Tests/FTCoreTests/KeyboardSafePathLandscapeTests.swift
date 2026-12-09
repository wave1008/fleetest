// 横向きでキーボードが画面の中心線をまたぐと、path のある払いも帯の中へ作り直す(Android: 滑らせ入力で欄に単語が入った・2026-11-29 / iOS: 払いがキーを打った・2026-12-09)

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

    /// iOS の横向き(画面 874x402pt・パスワード欄のキーボード 0,178 874x224 = 中心線 201 をまたぐ)でも、キーボードに入る軌跡を帯の中へ
    /// 作り直す(E2EX-RN の xcuitest モードで 437,249>437,235 の払い 8 本がパスワード欄に 8 文字入れた)
    func testIOSLandscapePathInsideTheKeyboardIsRebuiltAboveIt() async throws {
        let screen = FTRect(x: 0, y: 0, width: 874, height: 402)
        let keyboard = FTRect(x: 0, y: 178, width: 874, height: 224)
        let snap = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                                    keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertEqual(ScrollGeometry.viewport(screen, excludingKeyboard: keyboard), screen)
        var phase = StepExecutor.PhaseAccumulator()
        let observed = FTSwipePath(fromX: 437, fromY: 249, toX: 437, toY: 235)
        let made = try await executor(android: false).keyboardSafePath(
            observed, direction: .up, in: snap, step: FlowStep(), phase: &phase)
        let path = try XCTUnwrap(made)
        for y in [path.fromY, path.toY] {
            XCTAssertLessThan(y, keyboard.y)
            XCTAssertGreaterThanOrEqual(y, 48, "上端から指を下ろさない(通知センター)")
        }
        XCTAssertGreaterThanOrEqual(path.distance, ScrollGeometry.minUsableDistance)
        // ブリッジ既定(path なし)の払いも帯の中の軌跡を与える
        let fromDefault = try await executor(android: false).keyboardSafePath(
            nil, direction: .up, in: snap, step: FlowStep(), phase: &phase)
        XCTAssertLessThan(try XCTUnwrap(fromDefault).fromY, keyboard.y)
        // 縦向き(キーボードが中心線の下)の軌跡はもとから帯の中 = そのまま
        let portrait = FTRect(x: 0, y: 0, width: 402, height: 874)
        let portraitKeyboard = FTRect(x: 0, y: 538, width: 402, height: 336)
        let portraitSnap = SnapshotResponse(sessionBundleID: nil, screen: portrait, elements: [], truncatedCount: 0,
                                            keyboardShown: true, keyboardFrame: portraitKeyboard)
        let above = FTSwipePath(fromX: 201, fromY: 450, toX: 201, toY: 150)
        let kept = try await executor(android: false).keyboardSafePath(
            above, direction: .up, in: portraitSnap, step: FlowStep(), phase: &phase)
        XCTAssertEqual(kept, above)
        // 縦向きのブリッジ既定(path なし)は画面中央がキーボードの外 = 既定のまま(置き換えない)
        let keptDefault = try await executor(android: false).keyboardSafePath(
            nil, direction: .up, in: portraitSnap, step: FlowStep(), phase: &phase)
        XCTAssertNil(keptDefault)
    }

    /// 見切れの寄せの slowDrag の容器: 帯が中心線をまたぐ形では ScrollGeometry.viewport が画面全体を返すので、帯の中へ収める
    func testClipRecoveryViewportStaysAboveTheKeyboard() {
        XCTAssertEqual(ScrollGeometry.viewport(screen, excludingKeyboard: keyboard), screen)
        let area = executor(android: true).keyboardAvoidingViewport(screen, screen: screen, keyboard: keyboard)
        // 上端のステータスバーの分(48dp。この偽ドライバは 1pt = 1)を外す = 上端から指を下ろして通知シェードを引き出さない
        XCTAssertEqual(area.y, 48)
        XCTAssertEqual(area.height, keyboard.y - 48)
        // iOS も同じく帯の中へ収める(横向きの iPhone はキーボードが中心線をまたぐ)
        XCTAssertEqual(executor(android: false).keyboardAvoidingViewport(screen, screen: screen, keyboard: keyboard), area)
    }

    func testViewportAlreadyClippedIsUnchanged() {
        let portrait = FTRect(x: 0, y: 0, width: 1080, height: 2340)
        let kb = FTRect(x: 0, y: 1500, width: 1080, height: 840)
        let expected = ScrollGeometry.viewport(portrait, excludingKeyboard: kb)
        XCTAssertEqual(executor(android: true).keyboardAvoidingViewport(portrait, screen: portrait, keyboard: kb), expected)
    }
}
