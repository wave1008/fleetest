// 覆いを外す送りのドラッグは、始点が入力欄に乗ると SwiftUI でスクロールにならない(何も動かない)。
// 木は E2EX-iOS「入力の種類」でキーボードを出した実物の枠(送る領域 = キーボードの上 0..538)

import XCTest
@testable import FTCore

final class DragStartAvoidingTextInputsTests: XCTestCase {

    private func field(_ ref: Int, y: Double, h: Double = 34) -> ElementInfo {
        ElementInfo(ref: ref, type: "textField", identifier: "f\(ref)", label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: h), depth: 2)
    }

    private var tree: [ElementInfo] {
        [field(1, y: 106, h: 33), field(2, y: 184, h: 33), field(3, y: 267, h: 64),
         field(4, y: 379), field(5, y: 425), field(6, y: 503)]
    }
    private let area = FTRect(x: 0, y: 0, width: 402, height: 538)

    func testStartOnAFieldMovesToTheNearestGapAboveOrBelow() throws {
        // 実測の始点 457(「名」425..459 の上)
        let y = try XCTUnwrap(TapTargetGeometry.dragStartAvoidingTextInputs(
            fromY: 457, x: 201, distance: 54, fingerUp: true, area: area, elements: tree))
        XCTAssertEqual(y, 463, "欄の下の縁のすぐ外(459 + 4)が最も近い")
        XCTAssertFalse(tree.contains { y >= $0.frame.y && y <= $0.frame.y + $0.frame.height })
    }

    /// 帯(170pt)の全長を引くと始点が欄の上にしか取れない。縮めれば欄と欄の隙間から始められる(iPhone SE3・E2EX-CMP「入力の種類」)
    func testKeyboardLiftShrinksUntilTheStartClearsTheFields() throws {
        let band = FTRect(x: 0, y: 264, width: 375, height: 170)
        let fields = [field(1, y: 240, h: 49), field(2, y: 301, h: 64), field(3, y: 377, h: 64)]
        func start(_ jump: Double) throws -> Double? {
            let g = try XCTUnwrap(ScrollGeometry.dragGesture(jump: jump, container: band, viewport: band))
            return TapTargetGeometry.dragStartAvoidingTextInputs(fromY: g.fromY, x: g.fromX, distance: g.fromY - g.toY,
                                                                 fingerUp: true, area: band, elements: fields)
        }
        XCTAssertNil(try start(215))
        let sent = TapTargetGeometry.liftJumpStartingOffInputs(215, area: band, elements: fields)
        XCTAssertLessThan(sent, 215)
        XCTAssertGreaterThan(sent, 60)
        XCTAssertNotNil(try start(sent))
        XCTAssertEqual(TapTargetGeometry.liftJumpStartingOffInputs(72, area: band, elements: []), 72)
        // 帯が欄で埋まっていれば元の量のまま
        XCTAssertEqual(TapTargetGeometry.liftJumpStartingOffInputs(215, area: band, elements: [field(1, y: 200, h: 300)]), 215)
    }

    func testStartOffAnyFieldIsKept() {
        XCTAssertEqual(TapTargetGeometry.dragStartAvoidingTextInputs(
            fromY: 360, x: 201, distance: 54, fingerUp: true, area: area, elements: tree), 360)
    }

    func testFieldOutsideTheDragColumnIsIgnored() {
        XCTAssertEqual(TapTargetGeometry.dragStartAvoidingTextInputs(
            fromY: 457, x: 395, distance: 54, fingerUp: true, area: area, elements: tree), 457)
    }

    func testCandidateMustLeaveRoomForTheWholeDrag() throws {
        // 指を上へ 54 送るなら始点は 54 以上。欄 1 の上(102)は置けても、0..54 の帯には置けない
        let y = try XCTUnwrap(TapTargetGeometry.dragStartAvoidingTextInputs(
            fromY: 120, x: 201, distance: 54, fingerUp: true, area: area, elements: tree))
        XCTAssertEqual(y, 102)
        XCTAssertNil(TapTargetGeometry.dragStartAvoidingTextInputs(
            fromY: 120, x: 201, distance: 54, fingerUp: true, area: area,
            elements: [field(9, y: 0, h: 538)]), "全面が欄なら置き場が無い")
    }
}
