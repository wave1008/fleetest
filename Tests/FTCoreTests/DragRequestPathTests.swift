// `DragRequest.path`(慣性を残さずに終える iOS のドラッグの経路)の検査と補間。両 iOS ブリッジが共有する純粋関数なので、
// ここが壊れるとランナーは不正な経路を合成し、in-app は経路と違う位置へ指を動かす(どちらもデバイスでしか見えない)

import XCTest
@testable import FTCore

final class DragRequestPathTests: XCTestCase {
    private let path = [GesturePoint(x: 0, y: 100, t: 0), GesturePoint(x: 0, y: 40, t: 0.3),
                        GesturePoint(x: 0, y: 10, t: 0.6), GesturePoint(x: 0, y: 10, t: 0.7)]

    func testPositionInterpolatesBetweenPointsAndClampsOutside() {
        XCTAssertEqual(DragRequest.position(on: path, at: 0.15).y, 70, accuracy: 1e-9)
        XCTAssertEqual(DragRequest.position(on: path, at: 0.45).y, 25, accuracy: 1e-9)
        XCTAssertEqual(DragRequest.position(on: path, at: 0.65).y, 10, accuracy: 1e-9, "止まる区間は終点に留まる")
        XCTAssertEqual(DragRequest.position(on: path, at: -1).y, 100)
        XCTAssertEqual(DragRequest.position(on: path, at: 5).y, 10)
    }

    func testValidPathPasses() {
        XCTAssertNil(DragRequest.pathViolation(path, press: 0.15))
    }

    func testPathMustStartAtZeroAndNeverGoBack() {
        var late = path; late[0].t = 0.1
        XCTAssertNotNil(DragRequest.pathViolation(late, press: 0.15), "先頭が t=0 でない")
        var back = path; back[2].t = 0.2
        XCTAssertNotNil(DragRequest.pathViolation(back, press: 0.15), "時刻が戻る")
        var nan = path; nan[1].x = .nan
        XCTAssertNotNil(DragRequest.pathViolation(nan, press: 0.15), "座標が有限でない")
        XCTAssertNotNil(DragRequest.pathViolation([path[0]], press: 0.15), "点が1つ")
    }

    func testPathLongerThanTheCeilingIsRefused() {
        let long = [GesturePoint(x: 0, y: 0, t: 0), GesturePoint(x: 0, y: 10, t: BridgeAPI.gestureSecondsCeiling)]
        XCTAssertNotNil(DragRequest.pathViolation(long, press: 0.15), "押下を足すと絶対上限を超える")
    }

    /// 経路が無い要求は従来の形のまま(path の鍵を出さない = 旧い形を読む側と同じ本文)
    func testNoPathOmitsTheKey() throws {
        let data = try JSONEncoder().encode(DragRequest(fromX: 1, fromY: 2, toX: 3, toY: 4, press: 0.15, duration: 1))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("path"))
    }
}
