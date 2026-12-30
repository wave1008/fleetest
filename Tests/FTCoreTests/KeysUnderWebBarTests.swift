// 通知の控えが「出ていない」のまま残った回に、Web の欄の入力補助バーの位置からキーボードを読む(`KeyboardAccessoryFrame.keysUnderBar`)。

import XCTest
@testable import FTCore

final class KeysUnderWebBarTests: XCTestCase {
    /// 所見の画像の形(iPhone SE3・横向き 667x375): バーはタブの下、キーはその下
    func testABarAboveKeysTellsTheKeyboardFrame() {
        let keys = KeyboardAccessoryFrame.keysUnderBar(FTRect(x: 0, y: 122, width: 667, height: 46), screenBottom: 375, safeAreaBottom: 0)
        XCTAssertEqual(keys, FTRect(x: 0, y: 122, width: 667, height: 253))
    }

    /// ハードウェアキーボードではバーだけが画面の下端(下の安全領域のすぐ上)に出る = キーは無い
    func testABarAloneAtTheBottomIsNotAKeyboard() {
        for (y, bottom, safe) in [(329.0, 375.0, 0.0), (794, 874, 34), (828, 874, 34), (874, 874, 34)] {
            XCTAssertNil(KeyboardAccessoryFrame.keysUnderBar(FTRect(x: 0, y: y, width: 402, height: 46),
                                                             screenBottom: bottom, safeAreaBottom: safe), "\(y)")
        }
    }

    func testAnEmptyOrUnplacedBarIsNotAKeyboard() {
        XCTAssertNil(KeyboardAccessoryFrame.keysUnderBar(FTRect(x: 0, y: 100, width: 0, height: 0), screenBottom: 375, safeAreaBottom: 0))
        XCTAssertNil(KeyboardAccessoryFrame.keysUnderBar(FTRect(x: 0, y: -46, width: 667, height: 46), screenBottom: 375, safeAreaBottom: 0))
    }

    func testTheBridgeAsksTheBarOnlyWhenTheNotificationsSayHidden() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("guard observedKeyboardShown == true else { return keysUnderWebBar() != nil }"))
        XCTAssertTrue(source.contains("guard observedKeyboardShown == true else { return keysUnderWebBar() }"))
        XCTAssertTrue(source.contains("inputAccessoryView, isWebKitFormAccessory(bar),"))
    }
}
