// 置き換えの消去が値を残した欄へ1回だけ打つ救済(`UnemptiedFieldAppend`): 判定と DSL のセレクタあり/なしの配線

import XCTest
@testable import FTCore

final class UnemptiedFieldAppendTests: XCTestCase {

    private static let hint = "検索候補は次のとおりです"

    private static func field(_ value: String, type: String = "textView") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "f", label: nil, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 100, width: 300, height: 40), depth: 1, focused: true)
    }

    func testOnlyAnUnchangedValueIsTypedInto() {
        let before = Self.field(Self.hint)
        XCTAssertNotNil(UnemptiedFieldAppend.target(before: before, in: [Self.field(Self.hint)], typed: "ap"))
        XCTAssertNil(UnemptiedFieldAppend.target(before: before, in: [Self.field("検索候補は")], typed: "ap"))
        XCTAssertNil(UnemptiedFieldAppend.target(before: before, in: [Self.field("")], typed: "ap"))
        XCTAssertNil(UnemptiedFieldAppend.target(before: before, in: [], typed: "ap"))
        XCTAssertNil(UnemptiedFieldAppend.target(before: nil, in: [before], typed: "ap"))
        XCTAssertNil(UnemptiedFieldAppend.target(before: before, in: [before], typed: ""))
        XCTAssertNil(UnemptiedFieldAppend.target(before: before, in: [before], typed: "ap\n"))
        let secure = Self.field("••", type: "secureTextField")
        XCTAssertNil(UnemptiedFieldAppend.target(before: secure, in: [secure], typed: "ap"))
    }

    func testOnlyTheExactTypedTextCounts() {
        XCTAssertTrue(UnemptiedFieldAppend.holdsOnlyTyped(Self.field("ap"), typed: "ap"))
        XCTAssertFalse(UnemptiedFieldAppend.holdsOnlyTyped(Self.field("oldap"), typed: "ap"))
        XCTAssertFalse(UnemptiedFieldAppend.holdsOnlyTyped(nil, typed: "ap"))
    }

    func testOtherRefusalsAreNotEmptyRefusals() {
        XCTAssertTrue(UnemptiedFieldAppend.isEmptyRefusal(DriverError.badResponse(
            status: 422, body: "could not empty the field (12 character(s) still there after 4 round(s))")))
        XCTAssertFalse(UnemptiedFieldAppend.isEmptyRefusal(DriverError.badResponse(
            status: 422, body: "nothing has keyboard focus, so there is no field to clear.")))
    }

    private final class Driver: AppDriver, @unchecked Sendable {
        var typed: [String] = []
        /// 打った後の値(nil = 打った文字だけ)
        var afterType: String?
        var refusal = "could not empty the field (12 character(s) still there after 4 round(s))"
        var verifiesTypedText: Bool { true }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            let value = typed.last.map { afterType ?? $0 } ?? UnemptiedFieldAppendTests.hint
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [UnemptiedFieldAppendTests.field(value)], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws { typed.append(text) }
        var clearSucceeds = false
        func clearInput(ref: Int?) async throws {
            if !clearSucceeds { throw DriverError.badResponse(status: 422, body: refusal) }
        }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ driver: Driver, locator: FlowLocator?) async -> StepOutcome {
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.presenceOCRMode = .off
        return await executor.execute(FlowStep(action: "type", locator: locator, text: "ap", timeout: 1, replace: true))
    }

    /// 「消した」と返ったのに値が残る欄は、削除キーを送る typeDriver も空にできないと断ったときだけ打つ
    func testASucceededClearThatLeftTheValueIsTypedOnlyAfterTheTypeDriverAlsoRefuses() async {
        for locator in [FlowLocator(id: "f"), nil] {
            func typed(typeDriver: Driver?) async -> (main: Driver, outcome: StepOutcome) {
                let main = Driver()
                main.clearSucceeds = true
                let executor = StepExecutor(driver: main, typeDriver: typeDriver, occlusionOCRMode: .off, isAndroid: false,
                                            tunables: RunTunables())
                executor.presenceOCRMode = .off
                return (main, await executor.execute(
                    FlowStep(action: "type", locator: locator, text: "ap", timeout: 1, replace: true)))
            }
            let alone = await typed(typeDriver: nil)
            guard case .failed = alone.outcome.status else { XCTFail("\(alone.outcome.status)"); continue }
            XCTAssertEqual(alone.main.typed, [], "消し残りがあるのに打った")

            let refusing = Driver()
            let both = await typed(typeDriver: refusing)
            guard case .passed = both.outcome.status else { XCTFail("\(both.outcome.status)"); continue }
            // 打つのはどちらのドライバでも1回だけ(セレクタありは主ドライバ・なしは typeDriver)
            XCTAssertEqual(both.main.typed + refusing.typed, ["ap"])

            let clearing = Driver()
            clearing.clearSucceeds = true
            let cleared = await typed(typeDriver: clearing)
            XCTAssertEqual(cleared.main.typed + clearing.typed, [], "typeDriver が消せた回は打たない")
            // セレクタなしだけがこの経路で typeDriver の消去に回る(ありは performClearInput が先に回している)
            if locator == nil, case .failed(let message) = cleared.outcome.status {
                XCTAssertTrue(message.contains("cleared the field without"), message)
            }
        }
    }

    func testBothTypeRoutesTypeOnceAndPass() async {
        for locator in [FlowLocator(id: "f"), nil] {
            let driver = Driver()
            let outcome = await run(driver, locator: locator)
            guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertEqual(driver.typed, ["ap"])
        }
    }

    /// この経路も叩く直前の木を控える(無いと、欄が動いた回に続く欄を指定しない入力が隣の欄へ入る)
    func testTheTreeBeforeTheTouchIsKeptForTheNextType() async {
        let driver = Driver()
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.presenceOCRMode = .off
        let outcome = await executor.execute(
            FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "ap", timeout: 1, replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(executor.lastFieldTouchTarget?.identifier, "f")
        XCTAssertEqual(executor.tapTreeForRescue?.first?.value, Self.hint)
    }

    func testBothTypeRoutesFailWhenTheTextWasAddedToContent() async {
        for locator in [FlowLocator(id: "f"), nil] {
            let driver = Driver()
            driver.afterType = Self.hint + "ap"
            let outcome = await run(driver, locator: locator)
            guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertTrue(message.contains("typed once"), message)
            XCTAssertEqual(driver.typed, ["ap"], "打ち直さない")
        }
    }

    func testOtherClearRefusalsTypeNothing() async {
        for locator in [FlowLocator(id: "f"), nil] {
            let driver = Driver()
            driver.refusal = "nothing has keyboard focus, so there is no field to clear."
            let outcome = await run(driver, locator: locator)
            if case .passed = outcome.status { XCTFail("\(outcome.status)") }
            XCTAssertEqual(driver.typed, [])
        }
    }
}

/// 叩いた入れ物の中の欄を ref で消して「空にできない」と断られた回の打ち先は、その欄(焦点が残る別の欄ではない)
final class UnemptiedRescuedFieldTests: XCTestCase {

    private final class Driver: AppDriver, @unchecked Sendable {
        var typed: [(ref: Int?, text: String)] = []
        var cleared: [Int?] = []
        var verifiesTypedText: Bool { true }

        private static func element(_ ref: Int, _ type: String, _ id: String?, _ value: String?, y: Double,
                                    depth: Int, focused: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 300, height: 40), depth: depth, focused: focused)
        }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [
                Self.element(1, "textField", "prev", "previous", y: 40, depth: 1, focused: true),
                Self.element(2, "other", "box", nil, y: 200, depth: 1),
                Self.element(3, "textField", "inner", typed.last?.text ?? "hint", y: 200, depth: 2),
            ], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws { typed.append((ref, text)) }
        func clearInput(ref: Int?) async throws {
            cleared.append(ref)
            throw DriverError.badResponse(status: 422, body: "could not empty the field (4 character(s) still there)")
        }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    func testTheRescuedFieldIsTheOneTypedInto() async {
        let driver = Driver()
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.presenceOCRMode = .off
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "box"), timeout: 1))
        let outcome = await executor.execute(FlowStep(action: "type", text: "ap", timeout: 1, replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.cleared, [3])
        XCTAssertEqual(driver.typed.map(\.ref), [3])
    }
}
