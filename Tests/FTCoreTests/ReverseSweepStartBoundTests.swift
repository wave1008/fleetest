// 逆走査は開始位置より先を探さない(DR-189)。実測(SUT Store の iOS・並べ替えの後): 先頭の行は送る前から画面の上に外れていて、
// inapp-boost では下へ送り切った後の逆走査が開始位置より上まで戻って見つけ、xcuitest(容器が木に出ず逆走査しない)と合否が割れた

import XCTest
@testable import FTCore

final class ReverseSweepStartBoundTests: XCTestCase {

    private func el(_ id: String, _ y: Double) -> ElementInfo {
        ElementInfo(ref: 0, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 370, height: 100), depth: 1)
    }

    private let list = FTRect(x: 0, y: 250, width: 402, height: 600)

    /// 指を下へ(中身が下へ戻る)動かして、送る前に y=300 だった行が y=420 に来た = 120 越えた
    func testCrossingIsTheShiftPastTheStartPosition() {
        let start = [el("row_a", 300), el("row_b", 450)]
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepCrossing(start: start, now: [el("row_a", 420)], region: list, finger: .down), 120)
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepCrossing(start: start, now: [el("row_b", 300)], region: list, finger: .down), 0,
                       "開始位置より手前(まだ戻り切っていない)")
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepCrossing(start: start, now: [el("row_c", 300)], region: list, finger: .down), 0,
                       "共通の要素が無ければ測れない = 0")
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepCrossing(start: start, now: [el("row_a", 301)], region: list, finger: .down), 0,
                       "整定の揺れ以下は越えていない")
    }

    func testFoundInTheCrossedBandIsBeyondTheStart() {
        // 120 越えた: 一覧の上端から 120 の帯は送る前の画面より上にあった
        XCTAssertTrue(ScrollRecoveryGeometry.liesBeyondStart(FTRect(x: 16, y: 260, width: 177, height: 60), crossed: 120,
                                                   container: list, finger: .down))
        XCTAssertFalse(ScrollRecoveryGeometry.liesBeyondStart(FTRect(x: 16, y: 500, width: 177, height: 60), crossed: 120,
                                                    container: list, finger: .down), "飛び越した区間(開始位置より下)は拾う")
        XCTAssertFalse(ScrollRecoveryGeometry.liesBeyondStart(FTRect(x: 16, y: 260, width: 177, height: 60), crossed: 0,
                                                    container: list, finger: .down), "越えていなければ従来どおり")
    }

    /// 一覧に1行しか収まらない横向き(E2E-RN Android: row_01 = list_rows = 204,609 2604x121)。行が枠と同じフレームでも
    /// 出発点から外さない。外すのは scrollable の枠そのもの(ラベルが送るたびに変わっても判定を潰さない)
    func testRowWithTheContainerFrameStillCounts() {
        let region = FTRect(x: 204, y: 609, width: 2604, height: 121)
        func row(_ id: String, _ y: Double, _ h: Double) -> ElementInfo {
            ElementInfo(ref: 0, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 204, y: y, width: 2604, height: h), depth: 2)
        }
        func list(_ label: String) -> ElementInfo {
            var e = ElementInfo(ref: 0, type: "scrollView", identifier: "list_rows", label: label, value: nil, placeholder: nil,
                                enabled: true, frame: region, depth: 1)
            e.scrollable = true
            return e
        }
        let start = [list("trace=a"), row("row_01", 609, 121)]
        XCTAssertTrue(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: [list("trace=b"), row("row_08", 609, 121)],
                                                                    now: [list("trace=c"), row("row_01", 609, 121)], region: region, vertical: true))
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: [list("trace=b"), row("row_08", 609, 121)],
                                                                     now: [list("trace=c"), row("row_02", 609, 121)], region: region, vertical: true),
                       "まだ戻り切っていない")
    }

    func testBothCallSitesPassTheStartSnapshot() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTCore/StepExecutor+ScrollSearch.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "searching: direction, start: startSnapshot,").count - 1, 2)
        XCTAssertTrue(source.contains("if firstRead { startSnapshot = snapshot }"))
    }

    // MARK: 出発点が一覧の端のとき、戻り切ったら止める(`reverseSweepBackAtStart`)

    /// 前向きの払いで動いた行(row_a: 500 → 300。どちらも一覧の枠に重なる = 材料になる)が出発前の位置へ戻った = 止まる。ラベルは材料にしない(el は label なし)
    func testBackAtStartWhenMovedRowsReturnToTheirStartFrames() {
        let start = [el("row_a", 500)], beforeSweep = [el("row_a", 300)]
        XCTAssertTrue(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: beforeSweep, now: [el("row_a", 500)], region: list, vertical: true))
        XCTAssertTrue(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: beforeSweep, now: [el("row_a", 501)], region: list, vertical: true),
                      "整定の揺れ以内")
    }

    /// 実測の形(窓が1行): 出発点の行は逆走査の開始の木には居ない(払いで窓の外へ出た)。戻って同じ枠に居れば止まる
    func testBackAtStartWhenTheStartRowReturnsAfterLeavingTheWindow() {
        XCTAssertTrue(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: [el("row_01", 300)], beforeSweep: [el("row_08", 300)],
                                                                     now: [el("row_01", 300)], region: list, vertical: true))
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: [el("row_01", 300)], beforeSweep: [el("row_08", 300)],
                                                                      now: [el("row_02", 300)], region: list, vertical: true), "まだ途中")
    }

    /// 出発点の行が戻らないうちに、形の変わる・隠れる部品(FAB)だけが元の枠へ戻っても止まらない
    func testFloatingPartReturningAloneIsNotBackAtStart() {
        let fab = el("fab", 650), fabHidden = el("fab", 730)
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: [el("row_01", 300), fab], beforeSweep: [el("row_08", 300), fabHidden],
                                                                      now: [el("row_05", 300), fab], region: list, vertical: true))
    }

    /// 行に id の無い一覧で、隠れていた FAB(行の形でない)だけが元の枠へ戻っても止まらない
    func testOnlyRowShapedElementsCountAsMoved() {
        let fab = ElementInfo(ref: 0, type: "button", identifier: "fab", label: nil, value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 320, y: 700, width: 56, height: 56), depth: 1)
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: [fab], beforeSweep: [], now: [fab], region: list, vertical: true))
    }

    /// id の無い行の一覧で、隠れていた全幅のヘッダー(id あり)だけが元の枠へ戻っても、行が戻るまで止まらない
    func testHiddenHeaderReturningBeforeTheRowsIsNotBackAtStart() {
        func row(_ label: String, _ y: Double) -> ElementInfo {
            ElementInfo(ref: 0, type: "cell", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 402, height: 100), depth: 2)
        }
        let header = el("header", 260)
        let start = [header, row("行 1", 400)], beforeSweep = [row("行 9", 300)]
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: beforeSweep,
                                                                      now: [header, row("行 6", 400)], region: list, vertical: true))
        XCTAssertTrue(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: beforeSweep,
                                                                     now: [header, row("行 1", 400)], region: list, vertical: true))
    }

    /// 何も動いていない(前向きの払いの前後で出発点の行が同じ枠)なら「戻った」とは言わない
    func testNothingMovedIsNotBackAtStart() {
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: [el("row_01", 300)], beforeSweep: [el("row_01", 300)],
                                                                      now: [el("row_01", 300)], region: list, vertical: true))
    }

    /// 1本でも出発前と枠が違えば続ける
    func testNotBackAtStartWhileAnyMovedRowIsOffItsStartFrame() {
        let start = [el("row_a", 300), el("row_b", 450)], beforeSweep = [el("row_a", 100), el("row_b", 250)]
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: beforeSweep,
                                                                      now: [el("row_a", 300), el("row_b", 400)], region: list, vertical: true))
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: beforeSweep, now: [el("row_a", 200)], region: list, vertical: true))
    }

    /// 共通の id が無い・前向きで動いた共通の行が無い(貼り付く見出しだけ共通)なら止めない
    func testNotBackAtStartWithoutInformativeCommonRows() {
        let start = [el("row_a", 300)]
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: [el("row_z", 100)], now: [el("row_y", 300)], region: list, vertical: true))
        XCTAssertFalse(ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start, beforeSweep: [el("row_a", 300)], now: [el("row_a", 300)], region: list, vertical: true),
                       "前向きで動かなかった行は材料にしない")
    }

    func testReverseSweepStopsOnBackAtStart() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTCore/StepExecutor+Settle.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("ScrollRecoveryGeometry.reverseSweepBackAtStart("), "逆走査が出発点へ戻り切った判定を使っていない")
    }
}
