// キーボード救済の入口の形(窓が縮んで潰れた一覧・キーボードに押さえられた入力欄の切れ端)の判定。

import XCTest
@testable import FTCore

final class KeyboardRescueFormTests: XCTestCase {
    private let landscape = FTRect(x: 0, y: 0, width: 874, height: 402)
    private let portrait = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func field(_ type: String = "textView", y: Double, height: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "field_multiline", label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 842, height: height), depth: 1, scrollable: nil, scrollActions: nil)
    }

    func testSqueezedContainerTouchingKeyboardTopFires() {
        let keyboard = FTRect(x: 0, y: 218, width: 874, height: 184)
        XCTAssertEqual(KeyboardGeometry.rescueForm(keyboard, container: FTRect(x: 0, y: 209, width: 874, height: 9), screen: landscape),
                       .squeezed(visibleHeight: 9))
    }

    func testCoveringKeyboardKeepsCoveredForm() {
        let keyboard = FTRect(x: 0, y: 218, width: 874, height: 184)
        XCTAssertEqual(KeyboardGeometry.rescueForm(keyboard, container: FTRect(x: 0, y: 100, width: 874, height: 300), screen: landscape),
                       .covered)
    }

    /// 健全に縮んだ縦向きの一覧(閉じて伸びる高さ 374 が見えている高さ 400 に満たない)は撃たない
    func testHealthySqueezedListDoesNotFire() {
        let keyboard = FTRect(x: 0, y: 500, width: 402, height: 374)
        XCTAssertNil(KeyboardGeometry.rescueForm(keyboard, container: FTRect(x: 0, y: 100, width: 402, height: 400), screen: portrait))
        // 境界: 見えている高さが伸びと同じなら撃たない・1だけ低ければ撃つ
        XCTAssertNil(KeyboardGeometry.rescueForm(keyboard, container: FTRect(x: 0, y: 126, width: 402, height: 374), screen: portrait))
        XCTAssertEqual(KeyboardGeometry.rescueForm(keyboard, container: FTRect(x: 0, y: 127, width: 402, height: 373), screen: portrait),
                       .squeezed(visibleHeight: 373))
    }

    func testKeyboardAwayFromContainerDoesNotFire() {
        XCTAssertNil(KeyboardGeometry.rescueForm(FTRect(x: 0, y: 300, width: 874, height: 102),
                                                 container: FTRect(x: 0, y: 209, width: 874, height: 9), screen: landscape))
    }

    func testHeldAreaGainMatchesExtendedAndSqueezedForms() {
        let keyboard = FTRect(x: 0, y: 500, width: 402, height: 374)
        let squeezed = KeyboardGeometry.heldAreaGain(keyboard: keyboard, held: FTRect(x: 0, y: 100, width: 402, height: 400), screen: portrait)
        XCTAssertEqual(squeezed.visible, 400); XCTAssertEqual(squeezed.gained, 374)
        let extended = KeyboardGeometry.heldAreaGain(keyboard: keyboard, held: FTRect(x: 0, y: 100, width: 402, height: 1378), screen: portrait)
        XCTAssertEqual(extended.visible, 400); XCTAssertEqual(extended.gained, 374)
    }

    // MARK: 切れ端の入力欄

    private let container = FTRect(x: 0, y: 209, width: 874, height: 22)
    private let keyboard = FTRect(x: 0, y: 231, width: 874, height: 171)

    private func pinched(_ element: ElementInfo, in clip: FTRect? = nil, screen: FTRect? = nil, keyboard kb: FTRect? = nil, noKeyboardFrame: Bool = false,
                         shown: Bool = true, action: String? = "type", scale: Double = 1) -> Bool {
        KeyboardPinchedField.isPinched(element, containerViewport: clip ?? container, screen: screen ?? landscape,
                                       keyboard: noKeyboardFrame ? nil : (kb ?? keyboard), keyboardShown: shown, action: action, pointScale: scale)
    }

    func testPinchedFieldFires() {
        let sliver = field(y: 218.8, height: 12.2)
        for action in ["type", "clearInput"] {
            XCTAssertTrue(pinched(sliver, action: action), action)
        }
    }

    /// 容器推定が枠を返さない木・キーボードの下まで伸びる容器(容器の枠 = 画面全体)でも、欄の下端がキーボードの上端なら切れ端
    func testPinchedFieldFiresWhenContainerExtendsUnderKeyboard() {
        let sliver = field(y: 218.8, height: 12.2)
        XCTAssertTrue(pinched(sliver, in: landscape))
        XCTAssertTrue(pinched(sliver, in: FTRect(x: 0, y: 78, width: 874, height: 324)))
    }

    /// キーボードの枠が無い木(Android の dumpsys 算出等)は容器の下端と比べる = 従来の形
    func testPinchedFieldWithoutKeyboardFrameComparesContainerBottom() {
        let sliver = field(y: 218.8, height: 12.2)
        XCTAssertTrue(pinched(sliver, noKeyboardFrame: true))
        XCTAssertFalse(pinched(sliver, in: landscape, noKeyboardFrame: true), "容器が画面全体でキーボードの枠も無い = 下端が合わない")
    }

    func testPinchedFieldDoesNotFireOnCounterExamples() {
        let sliver = field(y: 218.8, height: 12.2)
        XCTAssertFalse(pinched(sliver, shown: false), "キーボードなし")
        XCTAssertFalse(pinched(sliver, action: "tap"), "type 以外")
        XCTAssertFalse(pinched(field("staticText", y: 218.8, height: 12.2)), "入力欄でない小さい行")
        XCTAssertFalse(pinched(field("link", y: 218.8, height: 12.2)), "小さいリンク")
        XCTAssertTrue(pinched(field("other", y: 218.8, height: 12.2)), "Flutter の複数行の欄は in-app の木で other として出る")
        XCTAssertFalse(pinched(field(y: 200, height: 12.2), in: FTRect(x: 0, y: 150, width: 874, height: 100)), "下端が見えている枠の下端と違う")
        // 欄が本当に小さい画面: 下端がキーボードの上端から離れている(キーボードに押さえられていない)
        XCTAssertFalse(pinched(field(y: 100, height: 12.2), in: landscape), "容器が画面全体で、欄はキーボードの上に離れて居る")
    }

    func testPinchedFieldHeightBoundaryAndPointScale() {
        let limit = KeyboardPinchedField.maxSliverHeightPt
        XCTAssertTrue(pinched(field(y: 231 - limit, height: limit)))
        XCTAssertFalse(pinched(field(y: 231 - limit - 1, height: limit + 1)))
        // Android: 16px は 2.625 倍の画面で約 6pt = 切れ端 / 48px(約 18pt)は切れ端でない
        let px = FTRect(x: 0, y: 1000, width: 1080, height: 300)
        let screenPx = FTRect(x: 0, y: 0, width: 1080, height: 2400)
        let keyboardPx = FTRect(x: 0, y: 1300, width: 1080, height: 1100)
        XCTAssertTrue(pinched(field("textField", y: 1284, height: 16), in: px, screen: screenPx, keyboard: keyboardPx, scale: 2.625))
        XCTAssertFalse(pinched(field("textField", y: 1252, height: 48), in: px, screen: screenPx, keyboard: keyboardPx, scale: 2.625))
    }
}
