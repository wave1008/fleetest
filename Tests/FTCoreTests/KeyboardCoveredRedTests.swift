import XCTest
@testable import FTCore

/// キーボードが中心を覆う欄への可視性検証の赤は、キーボードを名指し・観測値(キーの文字)を言わない
final class KeyboardCoveredRedTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let keyboard = FTRect(x: 0, y: 538, width: 402, height: 336)

    private func field(y: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "textField", identifier: "field_second", label: nil, value: "bb",
                    placeholder: nil, enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: 56), depth: 1)
    }

    func testNamesTheKeyboardAndOmitsTheObservedText() throws {
        let msg = try XCTUnwrap(StepExecutor.keyboardCoveredRed(
            element: field(y: 750), elements: [field(y: 750)], screen: screen, keyboardFrame: keyboard, state: "textMismatch"))
        XCTAssertTrue(msg.contains("covered by the soft keyboard"), msg)
        XCTAssertTrue(msg.contains("hideKeyboard()"), msg)
        XCTAssertFalse(msg.contains("observed="), msg)
        XCTAssertTrue(msg.hasPrefix("text visibility check failed (on screen)"), msg)
    }

    /// 反例: 中心がキーボードの上にある欄・キーボードが無い・画面の外の申告は名指さない
    func testSilentWhenTheCentreIsNotUnderTheKeyboard() {
        XCTAssertNil(StepExecutor.keyboardCoveredRed(
            element: field(y: 400), elements: [field(y: 400)], screen: screen, keyboardFrame: keyboard, state: "notRendered"))
        XCTAssertNil(StepExecutor.keyboardCoveredRed(
            element: field(y: 750), elements: [field(y: 750)], screen: screen, keyboardFrame: nil, state: "notRendered"))
        XCTAssertNil(StepExecutor.keyboardCoveredRed(
            element: field(y: 750), elements: [field(y: 750)], screen: screen,
            keyboardFrame: FTRect(x: 0, y: 891, width: 402, height: 233), state: "notRendered"))
    }

    /// 両方の赤の出口(FM・OCR だけ)が共有の文言を通る(渡し忘れを落とす)
    func testBothRedExitsGoThroughTheKeyboardCoveredWording() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTCore/StepExecutor+VisibilityPipeline.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "Self.keyboardCoveredRed(").count - 1, 2)
    }
}
