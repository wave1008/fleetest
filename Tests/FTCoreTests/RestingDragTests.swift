// 慣性を残さずに終えるドラッグの経路(`RestingDrag.points`)。破ると: 離す直前が速いと慣性で走って逆向きの飛び越しになり
// (RN は止まった時間を見ずに直前の速さで慣性を出す)、遅すぎると探索の寄せ1本に 3 秒払う
import XCTest
@testable import FTCore

final class RestingDragTests: XCTestCase {
    /// 探索の寄せ(780px を上へ・一定の遅さなら 3 秒): 速く 670px → 0.3 秒で 90px → 20px を 60px/s → 止まって離す
    func testLongDragEasesIntoASlowTailAndAHold() throws {
        let p = try XCTUnwrap(RestingDrag.points(fromX: 640, fromY: 2095, toX: 640, toY: 1315, linearDurationMs: 3000))
        guard p.count == 5 else { return XCTFail("点が5つでない: \(p)") }
        XCTAssertEqual(p[0], GesturePoint(x: 640, y: 2095, t: 0))
        XCTAssertEqual(p[1].y, 2095 - 670, accuracy: 1e-9); XCTAssertEqual(p[1].t, 0.3, accuracy: 1e-9)
        XCTAssertEqual(p[2].y, 1315 + 20, accuracy: 1e-9); XCTAssertEqual(p[2].t, 0.6, accuracy: 1e-9)
        XCTAssertEqual(p[3], GesturePoint(x: 640, y: 1315, t: 0.6 + 20.0 / 60))
        XCTAssertEqual(p[4], GesturePoint(x: 640, y: 1315, t: 0.6 + 20.0 / 60 + 0.1))
    }

    /// 最後の区間は 60px/s 以下・減速の区間は 300px/s 以下・最後は止まっている(距離を変えても)
    func testTailStaysSlowAndEndsAtRestForAnyLength() throws {
        for distance in [150.0, 400, 780, 1500, 2600] {
            let p = try XCTUnwrap(RestingDrag.points(fromX: 0, fromY: distance, toX: 0, toY: 0, linearDurationMs: 3000), "\(distance)")
            guard p.count == 5 else { XCTFail("\(distance): 点が5つでない: \(p)"); continue }
            func speed(_ a: GesturePoint, _ b: GesturePoint) -> Double { abs(b.y - a.y) / (b.t - a.t) }
            XCTAssertLessThanOrEqual(speed(p[2], p[3]), 60 + 1e-9, "\(distance)")
            XCTAssertLessThanOrEqual(speed(p[1], p[2]), 300 + 1e-9, "\(distance)")
            XCTAssertEqual(p[3].y, p[4].y, "\(distance)")
            XCTAssertGreaterThan(p[4].t, p[3].t, "\(distance)")
            XCTAssertEqual(zip(p, p.dropFirst()).filter { $0.t >= $1.t }.count, 0, "\(distance)")
        }
    }

    /// 一定の遅さの方が短いなら使わない(nil)・動かないドラッグも nil
    func testFallsBackWhenNotShorterOrNotMoving() {
        XCTAssertNil(RestingDrag.points(fromX: 0, fromY: 72, toX: 0, toY: 0, linearDurationMs: 600))
        XCTAssertNil(RestingDrag.points(fromX: 5, fromY: 5, toX: 5, toY: 5, linearDurationMs: 3000))
    }

    /// 横のドラッグも同じ形(x だけが動く)
    func testHorizontalDragMovesOnlyX() throws {
        let p = try XCTUnwrap(RestingDrag.points(fromX: 1000, fromY: 500, toX: 200, toY: 500, linearDurationMs: 3000))
        XCTAssertTrue(p.allSatisfy { $0.y == 500 })
        XCTAssertEqual(p.last?.x, 200)
    }
}
