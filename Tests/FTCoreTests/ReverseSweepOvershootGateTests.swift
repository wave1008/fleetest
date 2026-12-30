// 逆走査は通り過ぎた根拠(飛び越し・対象を見た・重なりが行より薄い/測れない)がある探索でだけ撃つ(DR-337)。
// 破ると: 撃つ側へ倒れれば行が丸ごと見え続けた失敗する探索で遅いドラッグを払い続け(SampleApp の設定で1回 1〜3 本)、
// 撃たない側へ倒れれば飛び越した行を拾えない(E2E-CMP の飛び越しの再現 S0020)

import XCTest
@testable import FTCore

final class ReverseSweepOvershootGateTests: XCTestCase {
    private typealias Gate = ScrollRecoveryGeometry

    private func overlap(_ answers: [Bool?]) -> Gate.ForwardOverlap {
        var o = Gate.ForwardOverlap()
        answers.forEach { o.note($0) }
        return o
    }

    func testEveryPairProvenWithholdsTheSweep() {
        XCTAssertFalse(Gate.reverseSweepWarranted(overlap: overlap([true, true]), contentSkipped: false, targetSeenForward: false))
        XCTAssertEqual(overlap([true, true]).fact, "proven")
    }

    /// 材料の無い所を「通り過ぎていない」で埋めない
    func testNothingMeasuredStillSweeps() {
        XCTAssertTrue(Gate.reverseSweepWarranted(overlap: overlap([]), contentSkipped: false, targetSeenForward: false))
        XCTAssertEqual(overlap([]).fact, "none")
    }

    func testOneThinOrUnmeasuredPairSweeps() {
        XCTAssertTrue(Gate.reverseSweepWarranted(overlap: overlap([true, false, true]), contentSkipped: false, targetSeenForward: false))
        XCTAssertTrue(Gate.reverseSweepWarranted(overlap: overlap([true, nil]), contentSkipped: false, targetSeenForward: false))
        XCTAssertEqual(overlap([true, false, nil]).fact, "thin")
        XCTAssertEqual(overlap([true, nil]).fact, "unmeasured")
    }

    /// 重なりが足りていても、飛び越し・前向きで対象を見た事実があれば撃つ(貼り付く見出しが飛び越しを隠す形 = E2EX-Flutter)
    func testSkipOrSeenTargetSweepsEvenWhenProven() {
        XCTAssertTrue(Gate.reverseSweepWarranted(overlap: overlap([true]), contentSkipped: true, targetSeenForward: false))
        XCTAssertTrue(Gate.reverseSweepWarranted(overlap: overlap([true]), contentSkipped: false, targetSeenForward: true))
    }

    // MARK: - ScrollTravel.overlapCoversRows / movedRowsWindow

    private func row(_ id: String, _ y: Double, height: Double = 56) -> ElementInfo {
        ElementInfo(ref: 0, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 368, height: height), depth: 2)
    }
    private func tree(_ rows: [ElementInfo], container: FTRect? = nil) -> SnapshotResponse {
        var elements = rows
        if let container {
            elements.insert(ElementInfo(ref: 0, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                                        enabled: true, frame: container, depth: 1, scrollable: true), at: 0)
        }
        for i in elements.indices { elements[i].ref = i + 1 }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: elements, truncatedCount: 0)
    }
    private let window = FTRect(x: 0, y: 200, width: 400, height: 400)

    /// 窓の中に前後とも丸ごと居て同じだけ動いた行が2つあれば足りる。1 行が窓から丸めの許容(1)を超えてはみ出すと残りは1つ = 薄い
    func testTwoRowsKeptInsideTheWindowProveTheOverlap() {
        let before = tree([row("a", 400), row("b", 488)])
        XCTAssertEqual(ScrollTravel.overlapCoversRows(before: before, after: tree([row("a", 199), row("b", 287)]),
                                                      window: window, vertical: true), true)
        XCTAssertEqual(ScrollTravel.overlapCoversRows(before: before, after: tree([row("a", 198), row("b", 286)]),
                                                      window: window, vertical: true), false)
    }

    /// 窓の外で一緒に動く行(iOS の Compose の ghost 行・帯の外を用意する UITableView)は数えない = 画面の長さで量らない
    func testRowsMovingOutsideTheWindowDoNotProveTheOverlap() {
        let before = tree([row("a", 300), row("b", 380), row("ghost1", -1000), row("ghost2", -900)])
        let after = tree([row("a", -392), row("b", -312), row("ghost1", -1692), row("ghost2", -1592)])
        XCTAssertEqual(ScrollTravel.overlapCoversRows(before: before, after: after, window: window, vertical: true), false)
    }

    /// 押されて少しだけ動く要素1つ(貼り付く見出し)と行の移動量が揃わなければ証明しない。行2つが揃えば証明する
    func testRowsMustMoveTogetherWithinTheTolerance() {
        let before = tree([row("header", 210), row("a", 500)])
        let after = tree([row("header", 205), row("a", 300)])
        XCTAssertEqual(ScrollTravel.overlapCoversRows(before: before, after: after, window: window, vertical: true), false)
        let rows = tree([row("a", 500), row("b", 420)])
        XCTAssertEqual(ScrollTravel.overlapCoversRows(before: rows, after: tree([row("a", 300), row("b", 218)]),
                                                      window: window, vertical: true), true, "揺れ 2 までは揃った行")
        XCTAssertEqual(ScrollTravel.overlapCoversRows(before: rows, after: tree([row("a", 300), row("b", 217)]),
                                                      window: window, vertical: true), false, "揺れ 3 は別の動き")
    }

    /// 動いた共通の行が無ければ測れない(nil)。1 以下の揺れは動いたと数えない
    func testNoMovedCommonRowIsUnmeasured() {
        let still = tree([row("a", 300), row("b", 400)])
        XCTAssertNil(ScrollTravel.overlapCoversRows(before: still, after: tree([row("a", 301), row("b", 400)]),
                                                    window: window, vertical: true))
        XCTAssertNil(ScrollTravel.overlapCoversRows(before: still, after: tree([row("c", 300)]), window: window, vertical: true))
    }

    /// 窓は動いた行の中心を含む申告された容器(画面で切る)。申告が無ければ nil = 量らない(木の形から容器を推し量らない)
    func testMovedRowsWindowIsTheDeclaredContainerHoldingTheMovedRows() {
        let container = FTRect(x: 0, y: 200, width: 400, height: 900)
        let before = tree([row("a", 400), row("b", 480)], container: container)
        let after = tree([row("a", 300), row("b", 380)], container: container)
        XCTAssertEqual(ScrollTravel.movedRowsWindow(before: before, after: after, vertical: true),
                       FTRect(x: 0, y: 200, width: 400, height: 600))
        XCTAssertNil(ScrollTravel.movedRowsWindow(before: tree([row("a", 400)]), after: tree([row("a", 300)]), vertical: true))
        XCTAssertNil(ScrollTravel.movedRowsWindow(before: before, after: before, vertical: true), "動いた行が無い")
        let left = tree([row("a", 1000), row("b", 1080)], container: container)
        XCTAssertEqual(ScrollTravel.movedRowsWindow(before: before, after: left, vertical: true),
                       FTRect(x: 0, y: 200, width: 400, height: 600), "払いで容器の外へ出た行は出る前の位置で窓を決める")
    }

    /// 低い一覧を画面全体の払いで送ると、共通の行は一覧の一方の外から反対の外へ飛び越した行だけになる(E2EY-CMP の横向き: 中心 419 → 129)。
    /// 同じ側の外から外へ動いた行だけでは窓と言わない。中心の入った容器があればそちら
    func testMovedRowsWindowTakesAContainerWhollyJumpedOver() {
        let container = FTRect(x: 0, y: 200, width: 400, height: 100)
        func window(_ from: [Double], _ to: [Double]) -> FTRect? {
            func rows(_ ys: [Double]) -> [ElementInfo] { ys.enumerated().map { row("r\($0.offset)", $0.element) } }
            return ScrollTravel.movedRowsWindow(before: tree(rows(from), container: container), after: tree(rows(to), container: container),
                                                vertical: true)
        }
        XCTAssertEqual(window([360], [80]), container)
        XCTAssertEqual(window([80], [360]), container, "逆向き")
        XCTAssertNil(window([700], [420]), "下の外から下の外")
        XCTAssertNil(window([120], [20]), "上の外から上の外")
        XCTAssertFalse(ScrollTravel.crossesWindow(FTRect(x: 500, y: 360, width: 100, height: 40), FTRect(x: 500, y: 80, width: 100, height: 40),
                                                  window: container, vertical: true), "直交する向きに外れた別の列")
    }
}
