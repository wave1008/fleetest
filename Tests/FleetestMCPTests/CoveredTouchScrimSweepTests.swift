// 実アプリのコーパス全数で、`coveredTouch` の「包む相手でも手前に描かれ祖先でなければ覆いに数える」直しの前後差を列挙する。
// 塗り順が本物の木(PaintOrder.isReal)の tap 対象ごとに、旧条件(legacyWrapperExclusion: true)と新条件の結果を比べ、変わる組を
// 相手の型・frame・z 付きで失敗出力に出す。**期待値を上げるのは、出た組を1件ずつ見て全面の幕などの真陽性だと確かめてから**
// (包む入れ物が手前の z を持つ反例が混じっていれば判定を直す)。
import XCTest
import FTCore
import FTTestSupport
@testable import fleetest_mcp

final class CoveredTouchScrimSweepTests: XCTestCase {
    /// 結果の種別と覆いの名指し(旧・新の比較用)
    private static func summary(_ r: TapTargetGeometry.CoveredTouch?) -> String {
        switch r {
        case nil: return "nil"
        case .visiblePart(let rect, let over)?: return "visiblePart(\(rect.x),\(rect.y) \(rect.width)x\(rect.height)) over=#\(over.ref)"
        case .tooThin(let v, _, let over)?: return "tooThin(visible=\(v)) over=#\(over.ref)"
        }
    }

    private static func describe(_ e: ElementInfo) -> String {
        "#\(e.ref) \(e.type) id=\(e.identifier ?? "-") frame=(\(e.frame.x),\(e.frame.y) \(e.frame.width)x\(e.frame.height)) z=\(e.z.map(String.init) ?? "-") depth=\(e.depth)"
    }

    /// 直しの前後で結果が変わる (画面, 対象) の組。各行に、旧と新の結果と、新で引かれるようになった相手を載せる
    static func changedPairs() throws -> (lines: [String], compared: Int) {
        var lines: [String] = []
        var compared = 0
        for (name, snap) in try RealAppSnapshotCorpus.all() {
            let isAndroid = RealAppSnapshotFrameworks.isAndroid(name)
            let els = snap.elements
            guard PaintOrder.isReal(in: els, isAndroid: isAndroid, framework: RealAppSnapshotFrameworks.table[name] ?? nil) else { continue }
            let scale: Double = isAndroid ? 2.6 : 1
            for e in els where RefGuard.interactiveTypes.contains(e.type) {
                let old = TapTargetGeometry.coveredTouch(for: e, in: els, screen: snap.screen, inferring: true, scale: scale,
                                                         zIsPaintOrder: true, legacyWrapperExclusion: true)
                let new = TapTargetGeometry.coveredTouch(for: e, in: els, screen: snap.screen, inferring: true, scale: scale,
                                                         zIsPaintOrder: true)
                compared += 1
                guard summary(old) != summary(new) else { continue }
                let lineage = TapTargetGeometry.lineage(of: e, in: els, paintOrderIsReal: true)
                let newlyCounted = els.filter { o in
                    o.ref != e.ref && !lineage.contains(o.ref) && o.z != nil && e.z != nil
                        && PaintOrder.drawnAbove(o, e) && TapTargetGeometry.contains(o.frame, e.frame)
                        && TapTargetGeometry.isOperableCover(o) && o.scrollable != true
                }
                lines.append("\(name): target \(describe(e)) old=\(summary(old)) new=\(summary(new)) wrappers=["
                             + newlyCounted.map(describe).joined(separator: "; ") + "]")
            }
        }
        return (lines, compared)
    }

    func testPairsChangedByCountingEnclosingFrontLayersAreReviewed() throws {
        let (lines, compared) = try Self.changedPairs()
        // 塗り順のある木の押せる対象を1件も比べないなら、この検査は無力(コーパスの分類が変わったら気づく)
        XCTAssertGreaterThan(compared, 50, "compared=\(compared)")
        XCTAssertEqual(lines.count, 0, "結果が変わる組(1件ずつ見て、全面の幕など手前に描かれた真陽性か、包む入れ物の反例かを確かめる):\n"
                       + lines.joined(separator: "\n"))
    }
}
