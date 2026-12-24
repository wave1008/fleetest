// tap(id の無い欄) → 欄を指定しない type / clearInput。焦点が立つと欄が上へ動き、叩いた時点の枠に隣の欄が来る形を StepExecutor で通す
// (叩く直前の木 `tapTreeForRescue` が判定へ渡っていないと、名前で決まらない欄で隣を選ぶ)

import XCTest
@testable import FTCore

final class MovedFieldTypeStepTests: XCTestCase {

    private final class Driver: AppDriver, @unchecked Sendable {
        let names: [String?]
        var values: [String]
        var focus: Int?
        var typeRefs: [Int?] = []
        var clearRefs: [Int?] = []
        init(names: [String?], values: [String]) { self.names = names; self.values = values }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            let elements = names.indices.map { i in
                ElementInfo(ref: i + 1, type: "textField", identifier: nil, label: names[i], value: values[i].isEmpty ? nil : values[i],
                            placeholder: nil, enabled: true,
                            frame: FTRect(x: 24, y: 236 + 34 * Double(i) - (focus == nil ? 0 : 24), width: 354, height: 34), depth: 1,
                            focused: focus == i ? true : nil, inputEmpty: values[i].isEmpty ? true : nil)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0)
        }
        func tap(ref: Int) async throws { focus = ref - 1 }
        func tap(x: Double, y: Double) async throws { focus = 0 }
        func type(ref: Int?, text: String) async throws {
            typeRefs.append(ref)
            if let index = ref.map({ $0 - 1 }) ?? focus { focus = index; values[index] += text }
        }
        func clearInput(ref: Int?) async throws {
            clearRefs.append(ref)
            if let index = ref.map({ $0 - 1 }) ?? focus { focus = index; values[index] = "" }
        }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ driver: Driver, _ step: FlowStep) async -> StepOutcome {
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: driver.names[0]), timeout: 1))
        XCTAssertEqual(driver.focus, 0, "前提: 先頭の欄を叩けた")
        return await executor.execute(step)
    }

    func testTypeGoesIntoTheTappedFieldNotTheOneThatMovedIntoItsPlace() async {
        for names in [["甲", "乙", "丙"], ["同じ", "同じ", "同じ"]] {
            let driver = Driver(names: names, values: ["", "", ""])
            let outcome = await run(driver, FlowStep(action: "type", text: "abc"))
            guard case .passed = outcome.status else { return XCTFail("\(names) \(outcome.status)") }
            XCTAssertEqual(driver.values, ["abc", "", ""], "\(names) \(driver.typeRefs)")
        }
    }

    func testClearInputDoesNotEmptyTheFieldThatMovedIntoItsPlace() async {
        for names in [["甲", "乙", "丙"], ["同じ", "同じ", "同じ"]] {
            let driver = Driver(names: names, values: ["old", "keep", "keep"])
            let outcome = await run(driver, FlowStep(action: "clearInput"))
            guard case .passed = outcome.status else { return XCTFail("\(names) \(outcome.status)") }
            XCTAssertEqual(driver.values, ["", "keep", "keep"], "\(names) \(driver.clearRefs)")
        }
    }
}
