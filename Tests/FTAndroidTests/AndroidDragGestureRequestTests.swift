// Android の座標ドラッグはブリッジの /gesture(1本指)で撃つ(DR-186)。経路の組み立て(純粋)を固定する
import XCTest
import FTCore
@testable import FTAndroid

final class AndroidDragGestureRequestTests: XCTestCase {
    /// 普通の払い(E2EX-Android の行を払って消す払い = 0.3 秒・550px): 始点 t=0 → 終点 t=総時間 の2点だけ(最初の区間を速めない)
    func testOrdinarySwipeIsTwoPointsOverTheDuration() {
        let r = AndroidDriver.dragGestureRequest(fromX: 915, fromY: 966, toX: 365, toY: 966, durationMs: 300, densityPxPerDp: 3, comesToRest: false)
        XCTAssertEqual(r.fingers.count, 1)
        XCTAssertEqual(r.fingers[0].points, [GesturePoint(x: 915, y: 966, t: 0), GesturePoint(x: 365, y: 966, t: 0.3)])
        XCTAssertEqual(r.totalSeconds, 0.3, accuracy: 1e-9)
    }

    /// 短くて遅いドラッグ: slop を越えるのが長押しのしきい値に近いので、最初の区間を速める点が入る(OI-168 ⑥ と同じ計画)
    func testShortSlowDragGetsTheLeadInPoint() {
        let r = AndroidDriver.dragGestureRequest(fromX: 500, fromY: 1000, toX: 500, toY: 900, durationMs: 1000, densityPxPerDp: 3, comesToRest: false)
        let points = r.fingers[0].points
        XCTAssertEqual(points.count, 3, "\(points)")
        XCTAssertEqual(points[1].t, 0.15, accuracy: 1e-9)      // leadInMs = 150
        XCTAssertEqual(points[1].y, 1000 - 36, accuracy: 1e-9)   // slop 8dp × 3 × 1.5 = 36px
        XCTAssertEqual(points[2], GesturePoint(x: 500, y: 900, t: 1))
    }

    /// 止めて終える形を頼まれた遅いドラッグ(探索の寄せ: 780px・一定の遅さなら 3 秒): 減速の形の5点で撃つ(一定の速さの2点・最初の区間の点ではない)
    func testRestingRequestUsesTheEasedPath() {
        let r = AndroidDriver.dragGestureRequest(fromX: 640, fromY: 2095, toX: 640, toY: 1315, durationMs: 3000, densityPxPerDp: 3.5,
                                                 comesToRest: true)
        let points = r.fingers[0].points
        XCTAssertEqual(points, RestingDrag.points(fromX: 640, fromY: 2095, toX: 640, toY: 1315, linearDurationMs: 3000))
        XCTAssertEqual(points.count, 5)
        XCTAssertLessThan(r.totalSeconds, 1.1)
    }

    /// 頼まれても、一定の遅さの方が短い(短い寄せ = 下限の 0.6 秒)なら従来の形のまま
    func testRestingRequestKeepsTheLinearPathWhenItIsShorter() {
        let r = AndroidDriver.dragGestureRequest(fromX: 500, fromY: 1000, toX: 500, toY: 950, durationMs: 600, densityPxPerDp: 3,
                                                 comesToRest: true)
        XCTAssertEqual(r, AndroidDriver.dragGestureRequest(fromX: 500, fromY: 1000, toX: 500, toY: 950, durationMs: 600, densityPxPerDp: 3,
                                                           comesToRest: false))
    }

    /// **配線**: `drag()` が呼び手の頼み(`RestingDrag.requested` = slowDrag だけが立てる TaskLocal)をそのまま経路の組み立てへ渡す。
    /// 渡し忘れても上の純粋関数のテストは全部緑のまま、Android の遅いドラッグが一定の遅さ(最大 3 秒)に戻る
    func testDragPassesTheRestingRequestThrough() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTAndroid/AndroidDriver.swift"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        guard let start = source.range(of: "public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,"),
              let end = source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex) else {
            return XCTFail("AndroidDriver.drag が見つからない")
        }
        let body = source[start.lowerBound..<end.lowerBound]
        XCTAssertTrue(body.contains("comesToRest: RestingDrag.requested"), "drag() が頼みを渡していない:\n\(body)")
    }
}
