// 一覧の窓を覆う一覧の外の手前の層(シート)を窓から外す。木はデバイスで採った E2EY-RN の横向きの実物の形
// (in-app・RN = 塗り順あり。depth の復元ではシート d16 が一覧 d15 の子孫に見えるが、keptDepth では兄弟)。
// 破ると: 見切れの寄せの始点がシートに乗ってシートを half に引き、行は中心がシートの下のまま「収まった」で押しがシートに吸われる

import XCTest
@testable import FTCore

final class DragStartFrontLayerTests: XCTestCase {

    private func el(_ ref: Int, _ id: String, _ frame: FTRect, z: Int?, depth: Int, kept: Int,
                    type: String = "other", scrollable: Bool? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: frame, depth: depth, scrollable: scrollable, z: z)
        e.keptDepth = kept
        return e
    }

    private let viewport = FTRect(x: 0, y: 141, width: 874, height: 241)

    private func tree(z: Bool = true, sheetWidth: Double = 874) -> [ElementInfo] {
        [
            el(5, "list_main", FTRect(x: 0, y: 141, width: 874, height: 241), z: z ? 20 : nil, depth: 15, kept: 1, scrollable: true),
            el(9, "row_main_03", FTRect(x: 8, y: 299, width: 858, height: 48), z: z ? 32 : nil, depth: 18, kept: 2, type: "button"),
            el(10, "row_main_04", FTRect(x: 8, y: 351, width: 858, height: 48), z: z ? 35 : nil, depth: 18, kept: 2, type: "button"),
            el(12, "row_main_05", FTRect(x: 8, y: 403, width: 858, height: 48), z: z ? 38 : nil, depth: 18, kept: 2, type: "button"),
            el(11, "sheet", FTRect(x: 0, y: 317, width: sheetWidth, height: 292), z: z ? 149 : nil, depth: 16, kept: 1, type: "slider"),
            el(13, "mini_player", FTRect(x: 0, y: 317, width: sheetWidth, height: 64), z: z ? 151 : nil, depth: 17, kept: 2),
        ]
    }

    private var target: ElementInfo { tree().first { $0.ref == 10 }! }

    func testSheetCoveringTheBottomIsCutFromTheViewport() {
        let cut = DragStartFrontLayer.visibleViewport(viewport, target: target, in: tree(), paintOrderIsReal: true)
        XCTAssertEqual(cut, FTRect(x: 0, y: 141, width: 874, height: 176), "シートの上端 317 で切る(後ろの行 row_main_05 は一覧の中身 = 層にしない)")
    }

    func testTreeWithoutPaintOrderKeepsTheViewport() {
        let elements = tree(z: false)
        XCTAssertEqual(DragStartFrontLayer.visibleViewport(viewport, target: elements[2], in: elements, paintOrderIsReal: false), viewport)
    }

    func testNarrowLayerDoesNotCutTheViewport() {
        let cut = DragStartFrontLayer.visibleViewport(viewport, target: target, in: tree(sheetWidth: 56), paintOrderIsReal: true)
        XCTAssertEqual(cut, viewport, "FAB ほどの層では窓を削らない")
    }
}

extension DragStartFrontLayerTests {
    /// 一覧そのものを払う窓(scrollPath)でも、一覧の直後に並ぶシート(depth では子孫・keptDepth では兄弟)を外す。
    /// 破ると: E2EY-RN の半分のシートで、シートの裏の本文の一覧を払う始点がシートの上に落ち、一覧が動かなかった
    func testSheetAfterTheListItselfIsCutWhenTheListIsTheTarget() {
        let elements = tree()
        let list = elements.first { $0.ref == 5 }!
        XCTAssertEqual(DragStartFrontLayer.visibleViewport(viewport, target: list, in: elements, paintOrderIsReal: true),
                       FTRect(x: 0, y: 141, width: 874, height: 176))
    }

    /// 既定値の固定(根拠は定数の doc。変えるときは窓から外す層・外さない層の両方を実測し直す)
    func testBandMinimumWidthRatioIsPinned() {
        XCTAssertEqual(DragStartFrontLayer.bandMinimumWidthRatio, 0.9)
    }
}
