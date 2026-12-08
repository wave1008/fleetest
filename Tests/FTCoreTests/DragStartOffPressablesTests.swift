// 縁をまたいだ行の寄せのドラッグは、始点が押せる行に乗るとその行の押下になることがある
// (RN の iOS の横向き: 始点 289.6 が「WebView」の行 249..297 の上で、寄せが行を押して遷移した)。
// 木は E2E-RN のホームを横向きにした実物の枠(容器 = 一覧 40..333.67)

import XCTest
@testable import FTCore

final class DragStartOffPressablesTests: XCTestCase {

    private func row(_ ref: Int, y: Double, type: String = "button") -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: "r\(ref)", label: "行\(ref)", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 78, y: y, width: 718, height: 48), depth: 2)
    }

    /// 行 81・137・193・249・305(高さ 48・隙間 8)
    private var rnHome: [ElementInfo] { [81, 137, 193, 249, 305].enumerated().map { row($0.offset + 1, y: $0.element) } }
    private let area = FTRect(x: 62, y: 40, width: 750, height: 293.67)

    func testStartOnARowMovesIntoTheGapBetweenRows() {
        let y = TapTargetGeometry.dragStartOffPressables(
            fromY: 289.6, x: 437, distance: 54, fingerUp: true, area: area, elements: rnHome)
        XCTAssertEqual(y, 301, accuracy: 0.001, "行 249..297 と 305..353 の隙間(297 + 4)が最も近い")
    }

    /// 隙間が無い一覧(行が詰まって並ぶ)では元の始点のまま(寄せを止めない)
    func testRowsWithoutGapsKeepTheStart() {
        // 容器 40..333.67 を行 40..328 で埋め尽くす(残りの 5pt は縁から離す量 4 を引くと置けない)
        let packed = [40.0, 88, 136, 184, 232, 280].enumerated().map { row($0.offset + 1, y: $0.element) }
        XCTAssertEqual(TapTargetGeometry.dragStartOffPressables(
            fromY: 289.6, x: 437, distance: 54, fingerUp: true, area: area, elements: packed), 289.6)
    }

    /// 一覧そのものが押せる要素(容器の半分以上の高さ)は避ける対象にしない
    func testListSizedClickableIsNotAvoided() {
        // 容器 40..600 の上側 40..333.67 を占める押せる一覧(容器の半分以上)。避けると一覧の下(337.67)へずれてしまう
        let tall = FTRect(x: 62, y: 40, width: 750, height: 560)
        let whole = ElementInfo(ref: 9, type: "clickable", identifier: "list", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: area, depth: 1)
        XCTAssertEqual(TapTargetGeometry.dragStartOffPressables(
            fromY: 289.6, x: 437, distance: 54, fingerUp: true, area: tall, elements: [whole]), 289.6)
    }

    // MARK: - 再生ケース oi631: ボタンどうしの隙間(実機 SE3 横向き・キーボード表示中の送信 / 入力クリア)

    private func button(_ ref: Int, x: Double, y: Double, w: Double = 313, h: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: "b\(ref)", label: "b\(ref)", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: 2)
    }
    private let aboveKeyboard = FTRect(x: 0, y: 0, width: 667, height: 215)
    private let reach = TapTargetGeometry.dragStartPressableReachPt

    func testGapBetweenSideBySideButtonsMovesOffTheRow() {
        let row = [button(1, x: 16, y: 156, h: 62), button(2, x: 337, y: 156, h: 62)]
        // 隙間 x=333.5(329..337)は枠の外。reach が無いと避けず、始点のまま両方の押下になりうる
        XCTAssertEqual(TapTargetGeometry.dragStartOffPressables(
            fromY: 182.8, x: 333.5, distance: 54, fingerUp: true, area: aboveKeyboard, elements: row), 182.8)
        let y = TapTargetGeometry.dragStartOffPressables(
            fromY: 182.8, x: 333.5, distance: 54, fingerUp: true, area: aboveKeyboard, elements: row, reach: reach)
        XCTAssertEqual(y, 152, accuracy: 0.001, "行の上端 156 の4pt 上へ")
        XCTAssertFalse(TapTargetGeometry.dragStartIsBesidePressable(y: y, x: 333.5, area: aboveKeyboard, elements: row, reach: reach))
    }

    func testNoPlacementLeavesTheStartBesideTheButtons() {
        // 置き場が無い配置(上下に2段・縁へも離せない)
        let rows = [button(1, x: 16, y: 50, h: 60), button(2, x: 337, y: 50, h: 60),
                    button(3, x: 16, y: 114, h: 97), button(4, x: 337, y: 114, h: 97)]
        let y = TapTargetGeometry.dragStartOffPressables(
            fromY: 182.8, x: 333.5, distance: 54, fingerUp: true, area: aboveKeyboard, elements: rows, reach: reach)
        XCTAssertEqual(y, 182.8, "避け先が無ければ元の始点")
        XCTAssertTrue(TapTargetGeometry.dragStartIsBesidePressable(y: y, x: 333.5, area: aboveKeyboard, elements: rows, reach: reach))
    }

    /// 枠の中(隙間なく並ぶ行の上)は「脇」に数えない = 従来どおり撃つ
    func testStartInsideAButtonIsNotBeside() {
        let row = [button(1, x: 16, y: 114, h: 97)]
        XCTAssertFalse(TapTargetGeometry.dragStartIsBesidePressable(y: 182.8, x: 100, area: aboveKeyboard, elements: row, reach: reach))
    }

    func testFarFromTheButtonsIsNotBeside() {
        let row = [button(1, x: 16, y: 114, w: 100, h: 97)]
        XCTAssertFalse(TapTargetGeometry.dragStartIsBesidePressable(y: 182.8, x: 300, area: aboveKeyboard, elements: row, reach: reach))
    }
}
