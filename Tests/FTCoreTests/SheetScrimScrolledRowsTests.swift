// 中を送ったシートで、切り取られない行が暗幕の枠に丸ごと入っても暗幕を見つける(`SheetScrim.find` の形A)。
// 枠は xcuitest モードの E2EX-CMP のボトムシートで、下の行へ送った後の実物(暗幕 0,0 402x368)。
// 破ると: 探索の始めに暗幕を控えられず、次の払いがシートを閉じて裏の要素を探す
import XCTest
@testable import FTCore

final class SheetScrimScrolledRowsTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func el(_ ref: Int, _ type: String, _ id: String?, _ f: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: f, depth: 1)
    }
    private func row(_ n: Int, y: Double, height: Double = 56) -> ElementInfo {
        el(n, "button", "row_sheet_\(n)", FTRect(x: 16, y: y, width: 370, height: height))
    }
    private func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }
    private var scrim: ElementInfo { el(90, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 368)) }
    private var sheet: [ElementInfo] {
        [el(2, "button", nil, FTRect(x: 177, y: 368, width: 48, height: 48)),
         el(3, "staticText", "txt_sheet_title", FTRect(x: 16, y: 432, width: 108, height: 24)),
         row(13, y: 480, height: 49), row(14, y: 529), row(15, y: 585)]
    }

    func testScrimIsFoundWithARowWhollyInsideItsFrame() {
        let tree = snap(sheet + [row(10, y: 281), row(11, y: 337), row(12, y: 393), scrim])
        XCTAssertEqual(SheetScrim.find(in: tree)?.ref, 90)
        XCTAssertEqual(SheetScrim.panelRegion(in: tree, finger: .up)?.y, 368, "払いの始点の範囲は暗幕の下端から")
    }

    func testAnElementInsideThatDoesNotContinueBelowIsStillNotAScrim() {
        XCTAssertNil(SheetScrim.find(in: snap(sheet + [row(10, y: 281), row(12, y: 393), scrim])), "間の行が無い")
        XCTAssertNil(SheetScrim.find(in: snap(sheet + [row(11, y: 281), scrim])), "暗幕の枠の中だけの行")
        let caption = el(40, "staticText", "caption", FTRect(x: 16, y: 281, width: 370, height: 56))
        XCTAssertNil(SheetScrim.find(in: snap(sheet + [caption, row(11, y: 337), row(12, y: 393), scrim])), "型の違う子")
    }
}
