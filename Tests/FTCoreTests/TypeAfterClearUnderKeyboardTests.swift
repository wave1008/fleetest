// 消去の後に欄がキーボードの下へ戻る形・包みの ref・消した後の失敗文・スライダーの値の読みを固定する

import XCTest
@testable import FTCore

final class TypeAfterClearUnderKeyboardTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, value: String? = nil,
                         y: Double = 236, depth: Int = 1, focused: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 78, y: y, width: 718, height: 48), depth: depth, focused: focused)
    }

    private let keyboard = FTRect(x: 0, y: 218, width: 874, height: 184)

    /// in-app が消さず(Flutter の 409)XCUITest で消し、欄が丸ごとキーボードの下に戻る回: 焦点が見える typeDriver で打つ。
    /// typeDriver がその欄の焦点を申告しなければ打たせない(主経路へ = in-app)
    func testTypesViaTypeDriverOnlyWhenItSaysTheFieldHasFocus() async throws {
        for (focused, expectViaRunner) in [(true, true), (false, false)] {
            let field = element(8, "textField", id: "field_single")
            var runnerField = element(3, "textField", id: "field_single")
            runnerField.focused = focused
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field]])
            primary.retapsFocusedFieldWithoutPriorTap = true
            primary.clearInputError = DriverError.badResponse(status: 409, body: "no focused input field")
            primary.screenOrientation = .landscape
            let runner = FakeAppDriver(name: "runner", log: log, snapshotElements: [[runnerField]])
            runner.screenOrientation = .landscape
            runner.onMutatingCall = { [unowned primary, keyboard] in primary.keyboardFrame = keyboard }
            let executor = StepExecutor(driver: primary, typeDriver: runner, isAndroid: false,
                                        tunables: RunTunables(defaultTimeout: 0.3), uiFramework: .flutter)
            _ = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "field_single"), text: "yoko",
                                                replace: true))
            XCTAssertEqual(log.entries.contains("runner.type(ref:3)"), expectViaRunner, "\(log.entries)")
            XCTAssertEqual(log.entries.contains { $0.hasPrefix("primary.type(") }, !expectViaRunner, "\(log.entries)")
        }
    }

    func testFocusTapUnderKeyboardOnlyWhenNoBandIsLeft() {
        XCTAssertTrue(TapTargetGeometry.focusTapWouldBeUnderKeyboard(element(1, "textField"), keyboard: keyboard))
        XCTAssertFalse(TapTargetGeometry.focusTapWouldBeUnderKeyboard(element(1, "textField", y: 190), keyboard: keyboard))
        XCTAssertFalse(TapTargetGeometry.focusTapWouldBeUnderKeyboard(element(1, "textField"), keyboard: nil))
    }

    func testTypeRefIsTheInnerFieldOnlyForTheRunner() {
        let tree = [element(1, "other", id: "field_password"), element(2, "textField")]
        func ref(_ isAndroid: Bool, _ retaps: Bool, _ elements: [ElementInfo]) -> Int {
            TapTargetGeometry.typeRefElement(elements[0], in: elements, isAndroid: isAndroid, bridgeRetapsFocused: retaps).ref
        }
        XCTAssertEqual(ref(false, false, tree), 2)
        XCTAssertEqual(ref(false, true, tree), 1, "in-app は包みのまま")
        XCTAssertEqual(ref(true, false, tree), 1, "Android は変えない")
        XCTAssertEqual(ref(false, false, tree + [element(3, "textField")]), 1, "欄が2つなら選ばない")
    }

    func testFocusedInputNeedsTheSameFieldToBeFocused() {
        let field = element(8, "textField", id: "a")
        let wrapped = [element(1, "other", id: "a"), element(2, "textField", focused: true)]
        XCTAssertEqual(TypeReadback.focusedInput(matching: field, in: wrapped)?.ref, 2)
        let elsewhere = [element(1, "textField", id: "a"), element(2, "textField", id: "b", y: 300, focused: true)]
        XCTAssertNil(TypeReadback.focusedInput(matching: field, in: elsewhere))
    }

    func testClearedFactGoesOnTheFirstLine() {
        let message = TypeReadback.notingClearedContent("first\nsecond")
        XCTAssertEqual(message, "first (replace: true had already cleared the field's previous content)\nsecond")
    }

    /// 消した後の失敗は消した事実を言い、空だった欄の失敗は言わない
    func testFailureAfterClearingSaysTheContentIsGone() async throws {
        for (value, expected) in [("tate" as String?, true), (nil, false)] {
            let field = element(8, "textField", id: "field_single", value: value)
            var cleared = field
            cleared.value = nil
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field]])
            primary.screenOrientation = .landscape
            primary.onMutatingCall = { [unowned primary] in primary.snapshotElements = [[cleared]] }
            primary.typeError = DriverError.badResponse(status: 409, body: "no focused input field")
            let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3),
                                        fastReplace: false)
            let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "field_single"),
                                                          text: "x", replace: true))
            guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
            XCTAssertEqual(message.contains("had already cleared"), expected, message)
        }
    }

    func testValueOfAContainerIsItsOnlySlider() {
        let container = element(1, "other", id: "slider_volume")
        let tree = [container, element(2, "slider", label: "75%", depth: 2)]
        XCTAssertEqual(TypeReadback.assertedValue(of: container, in: tree), "75%")
        XCTAssertNil(TypeReadback.assertedValue(of: container, in: tree + [element(3, "slider", label: "1%", depth: 2)]))
        XCTAssertNil(TypeReadback.assertedValue(of: container, in: tree + [element(3, "textField", depth: 2)]))
    }

    func testSecureTypeUncheckedSuffixOnlyWhenNothingCouldBeRead() {
        XCTAssertFalse(TypeReadback.secureTypeUncheckedSuffix(fieldAfter: nil, focusRead: false).isEmpty)
        XCTAssertEqual(TypeReadback.secureTypeUncheckedSuffix(fieldAfter: 2, focusRead: false), "")
        XCTAssertEqual(TypeReadback.secureTypeUncheckedSuffix(fieldAfter: nil, focusRead: true), "")
    }

    /// in-app の dylib は swift test でリンクされないので配線はソースで守る
    func testInAppRotateWaitsForTheSettle() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"),
                                encoding: .utf8)
        XCTAssertTrue(bridge.contains("settleAfterRotation()\n                return .json(RotateResponse("))
        let body = try XCTUnwrap(bridge.range(of: "private func settleAfterRotation()"))
        XCTAssertNotNil(bridge.range(of: "self.settleAfterAction(", range: body.upperBound..<bridge.endIndex))
    }
}
