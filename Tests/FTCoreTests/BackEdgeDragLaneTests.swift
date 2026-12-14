// back() の左端エッジスワイプの高さ: 道筋が押せる要素の枠を横切らない高さを選ぶ(真ん中固定ではボタンが押された = 26周目 iultra F1/F2)

import XCTest
@testable import FTCore

final class BackEdgeDragLaneTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
    private func el(_ type: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: nil, label: "x", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: 1)
    }

    func testAvoidsAButtonOnTheMiddleLane() {
        let submit = el("button", 20, 380, 200, 44)   // 真ん中(400)を横切る
        let y = BackEdgeDragLane.y(elements: [submit], screen: screen, fromX: 1, toX: 260)!
        XCTAssertNotEqual(y, 400)
        XCTAssertFalse(y >= 380 - BackEdgeDragLane.fingerSlop && y <= 424 + BackEdgeDragLane.fingerSlop, "\(y) はボタンの帯の中")
    }

    func testKeepsTheMiddleWhenNothingIsInTheWay() {
        let label = el("staticText", 20, 380, 200, 44)   // 押せない要素は避けない
        let farRight = el("button", 300, 380, 80, 44)     // 道筋(〜260)の外
        XCTAssertEqual(BackEdgeDragLane.y(elements: [label, farRight], screen: screen, fromX: 1, toX: 260), 400)
    }

    /// 空きが無ければ nil = 呼び手は真ん中で撃って注記する(撃たないと全幅の行が並ぶ戻れる画面の back() が全部効かない。DR-292)
    func testReturnsNilWhenEveryLaneIsTaken() {
        let wall = el("button", 0, 150, 400, 500)   // 試す高さ(0.25〜0.75 = 200〜600)を全部覆う
        XCTAssertNil(BackEdgeDragLane.y(elements: [wall], screen: screen, fromX: 1, toX: 260))
    }

    /// 開いているキーボードの枠の中の高さは選ばない(横向きで 0.55 がキーボードの中だった)
    func testAvoidsTheKeyboardFrame() {
        let keyboard = FTRect(x: 0, y: 380, width: 400, height: 420)   // 0.5(400)・0.55(440)が枠の中 = 0.45(360)を選ぶ
        XCTAssertEqual(BackEdgeDragLane.y(elements: [], screen: screen, fromX: 1, toX: 260, keyboard: keyboard), 360)
        XCTAssertEqual(BackEdgeDragLane.y(elements: [], screen: screen, fromX: 1, toX: 260, keyboard: nil), 400)
        let wall = FTRect(x: 0, y: 100, width: 400, height: 700)   // 全部覆うキーボード = 空き無し
        XCTAssertNil(BackEdgeDragLane.y(elements: [], screen: screen, fromX: 1, toX: 260, keyboard: wall))
    }

    /// 横向きの編集画面(実機の木の形): 25〜50% を欄とボタン・55% から下をキーボードが塞ぐ = 上の帯(20%)を選ぶ。
    /// キーボードが無ければ上の帯は試さない(全部塞がれたら nil = 呼び手は真ん中で撃って注記する)
    func testKeyboardBlockingEveryLaneFallsToTheUpperBand() {
        let land = FTRect(x: 0, y: 0, width: 874, height: 402)
        let field = ElementInfo(ref: 1, type: "textField", identifier: "field_title", label: nil, value: "abc", placeholder: nil,
                                enabled: true, frame: FTRect(x: 78, y: 106, width: 718, height: 34), depth: 3)
        let panel = ElementInfo(ref: 2, type: "button", identifier: "btn_open_panel", label: "パネルを開く", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 78, y: 152, width: 119, height: 58), depth: 3)
        let back = ElementInfo(ref: 3, type: "button", identifier: "btn_back", label: "戻る", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 50, y: 28, width: 20, height: 36), depth: 3)
        let keyboard = FTRect(x: 75, y: 218, width: 724, height: 184)
        let y = BackEdgeDragLane.y(elements: [field, panel, back], screen: land, fromX: 1, toX: 250, keyboard: keyboard)
        XCTAssertEqual(y ?? -1, 402 * 0.2, accuracy: 0.001)
        let noKeyboard = BackEdgeDragLane.y(elements: [field, panel, back], screen: land, fromX: 1, toX: 250, keyboard: nil)
        XCTAssertEqual(noKeyboard ?? -1, 402 * 0.55, accuracy: 0.001, "キーボードが無いときは上の帯を選ばない")
    }

    /// 配線: back() のエッジスワイプがこの高さを使う(ソース走査。ブリッジ無しでは drag を通せない)
    func testBackUsesTheLane() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTBridgeClient/BridgeClient+Gestures.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("BackEdgeDragLane.y(elements: tree.elements, screen: screen, fromX: fromX, toX: toX, keyboard: keyboard)"))
        XCTAssertTrue(source.contains("?? BackEdgeDragLane.y(elements: tree.elements, screen: screen, fromX: fromX, toX: toX)\n"),
                      "キーボードが全ての高さを塞ぐときは要素だけを避ける高さへ戻す")
        XCTAssertTrue(source.contains("if lane == nil { lastBackCrossedTappables = true }"), "空きが無いときは真ん中で撃って旗を立てる")
        XCTAssertTrue(source.contains("let y = lane ?? (screen.y + screen.height * 0.5)"))
        XCTAssertFalse(source.contains("fromY: screen.y + screen.height * 0.5,"), "真ん中固定のエッジスワイプが残っている")
    }
}
