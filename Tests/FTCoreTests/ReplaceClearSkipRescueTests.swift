// 消去を省いた回(DR-361)が焦点救済(`retypeTargetIfUnfocused`)へ入る形の安全網と失敗の文言。
// 省く判定の読み(焦点の欄あり・空)と救済の読み(焦点なし)で木が違う、という形でだけ起こる

import XCTest
@testable import FTCore

final class ReplaceClearSkipRescueTests: XCTestCase {

    private final class Driver: AppDriver, @unchecked Sendable {
        var reads = 0
        var typed = false
        var cleared = false
        var clearLeaves = false
        var refusesRefTypeWith409 = false
        var clearRefs: [Int?] = []
        var typeRefs: [Int?] = []
        var verifiesTypedText: Bool { true }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            defer { reads += 1 }
            let value = !typed ? "" : (cleared && !clearLeaves ? "" : "oldhello")
            let container = ElementInfo(ref: 8, type: "other", identifier: "wrap", label: nil, value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 42, y: 417, width: 996, height: 147), depth: 1)
            var field = ElementInfo(ref: 9, type: "textField", identifier: "inner", label: nil, value: value.isEmpty ? nil : value, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 42, y: 417, width: 996, height: 144), depth: 2,
                                    inputEmpty: value.isEmpty ? true : nil)
            field.focused = reads == 0 ? true : nil
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2400),
                                    elements: [container, field], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {
            if ref != nil, refusesRefTypeWith409 {
                throw DriverError.badResponse(status: 409, body: "keyboard focus is not on the tapped element — pass the ref of the input element itself.")
            }
            typeRefs.append(ref)
            typed = true
        }
        func clearInput(ref: Int?) async throws {
            clearRefs.append(ref)
            cleared = true
        }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ driver: Driver, typeDriver: AppDriver? = nil) async -> StepOutcome {
        let executor = StepExecutor(driver: driver, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "wrap"), timeout: 1))
        driver.reads = 0
        return await executor.execute(FlowStep(action: "type", text: "hello", replace: true))
    }

    /// 救済へ入った回の安全網は、消した後に中身が残っていたら打ち直さずに失敗にする(残したまま打ち直すと連結が緑で通る)
    func testRescueSafetyNetFailsWhenTheReClearLeftContent() async {
        let driver = Driver()
        driver.clearLeaves = true
        let outcome = await run(driver)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status) \(driver.typeRefs)") }
        XCTAssertTrue(message.contains("emptying it left"), message)
        XCTAssertEqual(driver.typeRefs, [9], "残ったまま打ち直さない")
    }

    /// 対照: 消えれば打ち直して通る
    func testRescueSafetyNetRetypesWhenTheReClearEmptiedTheField() async {
        let driver = Driver()
        let outcome = await run(driver)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.typeRefs, [9, 9])
    }

    /// 消去を省いた回の救済の断りに、「消した」と事実と違うことを言わない
    func testRescueRefusalAfterASkippedClearDoesNotClaimTheFieldWasCleared() async {
        let driver = Driver()
        driver.refusesRefTypeWith409 = true
        let outcome = await run(driver, typeDriver: Driver())
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(message.contains("cleared the focused field"), message)
        XCTAssertTrue(message.contains("skipped clearing"), message)
        XCTAssertEqual(driver.clearRefs, [], "前提: 消去は省いた")
    }

    /// 打つと整形して次の欄へ進む画面(前の欄の値を消していないかも見る)
    private final class AdvancingDriver: AppDriver, @unchecked Sendable {
        var values = [1: "", 2: "", 3: ""]
        var focus = 2
        var clearRefs: [Int?] = []
        var verifiesTypedText: Bool { true }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            let fields = (1...3).map { ref -> ElementInfo in
                let value = values[ref]!
                var field = ElementInfo(ref: ref, type: "textField", identifier: "part\(ref)", label: nil, value: value.isEmpty ? nil : value,
                                        placeholder: nil, enabled: true, frame: FTRect(x: 20, y: Double(ref) * 60, width: 300, height: 44),
                                        depth: 1, inputEmpty: value.isEmpty ? true : nil)
                field.focused = ref == focus ? true : nil
                return field
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: fields, truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {
            let target = ref ?? focus
            values[target]! += text + "-"
            focus = min(target + 1, 3)
        }
        func clearInput(ref: Int?) async throws {
            clearRefs.append(ref)
            values[ref ?? focus] = ""
        }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    /// 焦点が次の欄へ進んだ後の消し直しは、打った欄を消す(焦点の欄 = 次の欄を消すと、打った欄に同じ文字が続けて入る)
    func testSafetyNetEmptiesTheTypedFieldWhenFocusMovedOn() async {
        let driver = AdvancingDriver()
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", text: "555", replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.clearRefs, [2])
        XCTAssertEqual(driver.values, [1: "", 2: "555-", 3: ""])
    }
}
