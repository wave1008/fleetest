// 木に pickerWheel が1つも無いときの setPickerValue の断りは、従えない「ホイールを名指せ」を言わない。

import XCTest
@testable import FTCore

final class SetPickerValueNoWheelMessageTests: XCTestCase {
    private let element = ElementInfo(ref: 1, type: "other", identifier: "picker_cupertino", label: nil, value: nil, placeholder: nil,
                                      enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 100), depth: 1)

    func testNoWheelInTheTreeDoesNotTellTheUserToNameTheWheel() {
        let message = StepExecutor.setPickerValueNotAWheelMessage(element: element, treeHasPickerWheel: false)
        XCTAssertTrue(message.contains("needs a pickerWheel") && message.contains("resolved to a other"), message)
        XCTAssertFalse(message.contains("Name the wheel itself"), message)
        XCTAssertTrue(message.contains("no pickerWheel at all") && message.contains("swipe or drag"), message)
    }

    func testASliderPointsAtSetSliderValueNotAtTurningAWheel() {
        let slider = ElementInfo(ref: 2, type: "slider", identifier: "slider_volume", label: nil, value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 1)
        for hasWheel in [false, true] {
            let message = StepExecutor.setPickerValueNotAWheelMessage(element: slider, treeHasPickerWheel: hasWheel)
            XCTAssertTrue(message.contains("resolved to a slider") && message.contains("setSliderValue"), message)
            XCTAssertFalse(message.contains("swipe or drag") || message.contains("Name the wheel"), message)
        }
    }

    /// メニューを開くボタン・分割の項目は「ホイールを回せ」ではなく tap を案内する
    func testMenuButtonAndSegmentPointAtTappingNotTurning() {
        for type in ["button", "segmentedControl"] {
            let target = ElementInfo(ref: 3, type: type, identifier: "field_fruit", label: "fruit", value: nil, placeholder: nil,
                                     enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)
            let message = StepExecutor.setPickerValueNotAWheelMessage(element: target, treeHasPickerWheel: false)
            XCTAssertTrue(message.contains("resolved to a \(type)") && message.contains("by tapping"), message)
            XCTAssertFalse(message.contains("swipe or drag") || message.contains("no pickerWheel at all"), message)
        }
    }

    func testAWheelInTheTreeStillPointsAtTheWheel() {
        let message = StepExecutor.setPickerValueNotAWheelMessage(element: element, treeHasPickerWheel: true)
        XCTAssertTrue(message.contains("Name the wheel itself"), message)
        XCTAssertFalse(message.contains("no pickerWheel at all"), message)
    }

    func testTheActionPassesWhetherTheTreeHasAWheel() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+Actions.swift"), encoding: .utf8)
        XCTAssertTrue(text.contains(#"treeHasPickerWheel: snapshot.elements.contains { $0.type == "pickerWheel" }"#))
    }
}
