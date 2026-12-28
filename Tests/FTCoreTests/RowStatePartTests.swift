// 状態を持たない行に一致した checkIsON/OFF は、行の中の同じ名前の部品で判定する(RowStatePart と StepExecutor の配線)

import XCTest
@testable import FTCore

final class RowStatePartTests: XCTestCase {

    private let rowFrame = FTRect(x: 0, y: 1513, width: 1280, height: 228)
    private let switchFrame = FTRect(x: 1028, y: 1555, width: 156, height: 144)

    private func el(_ ref: Int, _ type: String, label: String? = "ダークモード", value: String? = nil, checked: Bool? = nil,
                    _ frame: FTRect) -> ElementInfo {
        var element = ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: value, placeholder: nil,
                                  enabled: true, frame: frame, depth: ref)
        element.checked = checked
        return element
    }

    private var row: ElementInfo { el(1, "clickable", rowFrame) }
    private var onSwitch: ElementInfo { el(2, "switch", value: "1", checked: true, switchFrame) }
    private var offSwitch: ElementInfo { el(2, "switch", value: "0", checked: false, switchFrame) }

    private func part(_ elements: [ElementInfo]) -> Int? {
        RowStatePart.inner(of: elements[0], in: elements, isAndroid: true)?.ref
    }

    func testTheOnlySameNamedStatePartInsideTheRowIsJudged() {
        XCTAssertEqual(part([row, el(3, "staticText", rowFrame), onSwitch]), 2)
        XCTAssertEqual(part([row, offSwitch]), 2)
    }

    /// Compose のタブ: 選ばれると部品のラベルが消え、中の文字だけが名前を持つ
    func testATextIsJudgedByTheUnlabelledControlThatHoldsOnlyIt() {
        let frame = FTRect(x: 426, y: 1224, width: 426, height: 144), textFrame = FTRect(x: 556, y: 1265, width: 167, height: 61)
        func outer(_ elements: [ElementInfo]) -> Int? { RowStatePart.outer(of: elements[1], in: elements, isAndroid: true)?.ref }
        let tab = el(1, "other", label: nil, checked: true, frame), text = el(2, "staticText", label: "メディア", textFrame)
        XCTAssertEqual(outer([tab, text]), 1)
        XCTAssertNil(outer([el(1, "other", label: nil, frame), text]), "包む部品が状態を持たない")
        XCTAssertNil(outer([tab, text, el(3, "staticText", label: "12件", FTRect(x: 560, y: 1330, width: 60, height: 30))]), "文字が2つ = 行")
        XCTAssertNil(outer([el(1, "other", label: "別", checked: true, frame), text]), "包む部品が別の名前を持つ")
    }

    func testOtherShapesKeepTheMatchedElement() {
        XCTAssertNil(part([row]), "0個")
        XCTAssertNil(part([row, onSwitch, el(3, "checkBox", label: "別", checked: false, FTRect(x: 40, y: 1555, width: 90, height: 90))]), "2個")
        XCTAssertNil(part([row, el(2, "switch", label: "別", value: "1", switchFrame)]), "名前が違う")
        XCTAssertNil(part([el(1, "clickable", checked: false, rowFrame), onSwitch]), "行自身が状態を持つ")
        XCTAssertNil(part([el(1, "textField", rowFrame), onSwitch]))
        XCTAssertNil(part([el(1, "clickable", label: nil, rowFrame), el(2, "switch", label: nil, value: "1", switchFrame)]))
        XCTAssertNil(part([row, el(2, "switch", value: "1", FTRect(x: 1028, y: 1900, width: 156, height: 144))]), "枠の外")
        // 同じ大きさの重なり(文字の下の選択中の押せる層)は行ではない
        XCTAssertNil(part([el(1, "staticText", switchFrame), el(2, "clickable", checked: true, switchFrame)]))
    }

    private func passed(_ outcome: StepOutcome) -> Bool {
        if case .passed = outcome.status { return true }
        return false
    }

    private func check(_ assert: String, _ elements: [ElementInfo]) async -> StepOutcome {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        return await executor.execute(FlowStep(assert: assert, locator: FlowLocator(label: "ダークモード"), timeout: 0))
    }

    func testCheckAssertionsOnTheRowReadTheSwitchInside() async {
        for (element, on) in [(onSwitch, true), (offSwitch, false)] {
            let isOn = await check("checked", [row, element])
            let isOff = await check("notChecked", [row, element])
            XCTAssertEqual(passed(isOn), on, "\(isOn.status)")
            XCTAssertEqual(passed(isOff), !on, "\(isOff.status)")
        }
    }
}
