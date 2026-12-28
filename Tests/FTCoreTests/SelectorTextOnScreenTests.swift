// `id=2` の形の指定が条件として読まれて解けず、画面にはその文字がある回: 失敗は `text=` を案内し、「無い」で通った検証は注記だけ

import XCTest
@testable import FTCore

final class SelectorTextOnScreenTests: XCTestCase {

    private final class Driver: AppDriver, @unchecked Sendable {
        var label = "id=2"
        var fieldValue: String?
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "staticText", identifier: "txt", label: label, value: nil,
                                                    placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 10, y: 100, width: 100, height: 30), depth: 0)]
                                + (fieldValue.map { [ElementInfo(ref: 2, type: "textField", identifier: "field_chat", label: nil, value: $0, placeholder: nil, enabled: true,
                                                                 frame: FTRect(x: 10, y: 200, width: 300, height: 40), depth: 0)] } ?? []),
                             truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ step: FlowStep, label: String = "id=2", fieldValue: String? = nil) async -> StepOutcome {
        let driver = Driver()
        driver.label = label
        driver.fieldValue = fieldValue
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.presenceOCRMode = .off
        var step = step
        step.occlusionGuard = false
        return await executor.execute(step)
    }

    private static let selector = FTSelector.parse("id=2").primary

    func testFailuresPointAtTheTextForm() async {
        for step in [FlowStep(assert: "exists", locator: Self.selector, timeout: 0.1),
                     FlowStep(action: "tap", locator: Self.selector, timeout: 0.1)] {
            let outcome = await run(step)
            guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertTrue(message.contains("write text=id=2"), message)
            let other = await run(step, label: "別の文字")
            guard case .failed(let plain) = other.status else { XCTFail("\(other.status)"); continue }
            XCTAssertFalse(plain.contains("text=id=2"), plain)
        }
    }

    /// 欄の値と一致する文字・countIs の番号と相対は、失敗文で理由を言う(合わない回は言わない)
    func testFailuresExplainFieldValuesAndCountSelectors() async {
        func message(_ step: FlowStep, field: String? = nil) async -> String {
            guard case .failed(let text) = await run(step, label: "項目", fieldValue: field).status else { XCTFail(step.locatorSummary); return "" }
            return text
        }
        func exists(_ s: String) -> FlowStep { FlowStep(assert: "exists", locator: FTSelector.parse(s).primary, timeout: 0.1) }
        func count(_ s: String, _ n: Int) -> FlowStep { FlowStep(assert: "count", locator: FTSelector.parse(s).primary, timeout: 0.1, expectedCount: n) }
        let hit = await message(exists("未送信"), field: "未送信"), other = await message(exists("未送信"), field: "別")
        XCTAssertTrue(hit.contains("value of the input field #field_chat"), hit)
        XCTAssertFalse(other.contains("value of the input field"), other)
        let numbered = await message(count("項目&&[4]", 0)), relative = await message(count("無い:below(項目)", 3)), plain = await message(count("項目", 3))
        XCTAssertTrue(numbered.contains("does not apply the [n]"), numbered)
        XCTAssertTrue(relative.contains("picks one element"), relative)
        XCTAssertFalse(plain.contains("[n]") || plain.contains("picks one element"), plain)
    }

    /// 基準・スコープが画面に無い「無い」は、対象を確かめていないと言う。基準が居る回・手がかりを書いていない回は言わない
    func testAbsenceWithoutItsAnchorOrContainerIsNoted() async {
        for (selector, noted) in [("無い見出し:below(項目)", true), ("#no_such_list >> 項目", true), ("見出し:below(項目)", false), ("項目", false)] {
            for step in [FlowStep(assert: "notExists", locator: FTSelector.parse(selector).primary, timeout: 0.1),
                         FlowStep(assert: "count", locator: FTSelector.parse(selector).primary, timeout: 0.1, expectedCount: 0)] {
                let outcome = await run(step, label: "見出し")
                guard case .passed = outcome.status else { XCTFail("\(selector): \(outcome.status)"); continue }
                XCTAssertEqual(outcome.notes.contains(.absenceReferenceMissing), noted, selector)
            }
        }
    }

    func testAbsenceThatPassesIsNotedAndStaysGreen() async {
        for step in [FlowStep(assert: "notExists", locator: Self.selector, timeout: 0.1),
                     FlowStep(assert: "count", locator: Self.selector, timeout: 0.1, expectedCount: 0)] {
            let outcome = await run(step)
            guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertTrue(outcome.notes.contains(.selectorTextOnScreen), "\(outcome.notes)")
            let other = await run(step, label: "別の文字")
            XCTAssertFalse(other.notes.contains(.selectorTextOnScreen), "\(other.notes)")
        }
    }
}
