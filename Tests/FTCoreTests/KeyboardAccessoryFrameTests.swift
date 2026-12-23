import XCTest
@testable import FTCore

/// in-app のキーボードの枠(通知の枠)から inputAccessoryView を除く判定
final class KeyboardAccessoryFrameTests: XCTestCase {
    private func keys(_ observed: FTRect, _ bars: [FTRect], screenBottom: Double = 667) -> FTRect? {
        KeyboardAccessoryFrame.keys(observed: observed, accessories: bars, screenBottom: screenBottom)
    }

    private func rect(_ y: Double, _ height: Double, x: Double = 0, width: Double = 375) -> FTRect {
        FTRect(x: x, y: y, width: width, height: height)
    }

    /// ホームボタンの機種: バーだけの通知(バーの下端 = 画面の下端)はキーボードではない
    func testBarAloneAtTheScreenBottomIsNoKeyboard() {
        XCTAssertNil(keys(rect(614, 53), [rect(614, 53)]))
        XCTAssertNil(keys(rect(614, 53), [rect(614.5, 52.5)]))
        // 横向き
        XCTAssertNil(keys(rect(322, 53, width: 667), [rect(322, 53, width: 667)], screenBottom: 375))
        // 2つのバーが重なって枠を埋める
        XCTAssertNil(keys(rect(574, 93), [rect(574, 40), rect(614, 53)]))
    }

    func testBarOnKeysLeavesOnlyTheKeys() {
        XCTAssertEqual(keys(rect(398, 269), [rect(398, 53)]), rect(451, 216))
    }

    /// ハードウェアキーボードの候補バーだけが入力バーの下に出る形
    func testCandidateBarUnderTheAccessoryStays() {
        XCTAssertEqual(keys(rect(559, 108), [rect(559, 53)]), rect(612, 55))
    }

    /// 下の安全領域のある機種のバーだけの通知は、バーより下の帯が残る
    func testSafeAreaStripBelowTheBarStays() {
        XCTAssertEqual(keys(rect(725, 87), [rect(725, 53)], screenBottom: 812), rect(778, 34))
    }

    func testUnmeasuredShapesKeepTheNotifiedFrame() {
        // 画面の下端に着いていない(浮いたキーボード)
        XCTAssertEqual(keys(rect(300, 53), [rect(300, 53)]), rect(300, 53))
        // バーが枠の幅を埋めない
        XCTAssertEqual(keys(rect(614, 53), [rect(614, 53, width: 200)]), rect(614, 53))
        // 枠より下へはみ出すバー
        XCTAssertEqual(keys(rect(614, 53), [rect(614, 87)]), rect(614, 53))
        // 枠の上端に接していないバー・バー無し
        XCTAssertEqual(keys(rect(398, 269), [rect(614, 53)]), rect(398, 269))
        XCTAssertEqual(keys(rect(398, 269), []), rect(398, 269))
    }

    /// ブリッジは表示中かと矩形の両方をこの判定から言い、WebKit のバーを渡さない
    func testInAppBridgeUsesTheSharedJudgment() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"),
                                encoding: .utf8)
        XCTAssertTrue(bridge.contains("return excludingInputAccessory(observed) != nil"))
        XCTAssertTrue(bridge.contains("KeyboardAccessoryFrame.keys(observed: reported"))
        XCTAssertTrue(bridge.contains("filter { !isWebKitFormAccessory($0) }"))
    }
}
