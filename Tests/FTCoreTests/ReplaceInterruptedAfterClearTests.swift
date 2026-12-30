// 置き換えの消去の後・打つ前に湧いた、宣言済みの割り込み(別ウィンドウ)を閉じてから打つことの固定。
// まだ1文字も送っていないと確定している段だけの扱い

import XCTest
@testable import FTCore

final class ReplaceInterruptedAfterClearTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, _ id: String, y: Double, value: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: y, width: 200, height: 44), depth: 1)
    }

    private struct Run {
        let status: StepResult.Status
        let log: [String]
    }

    /// 消去の直後に、`covers` 枚の割り込みが続けて欄を覆う
    private func run(covers: Int = 1, declared: Bool = true, closes: Bool = true) async -> Run {
        let log = CallLog()
        let field = element(1, "textField", "field_city", y: 100, value: "old")
        let empty = element(7, "textField", "field_city", y: 100)
        let cover = [element(2, "staticText", "promo_title", y: 300), element(3, "button", "btn_promo_close", y: 360)]
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field]])
        var left = covers
        var cleared = false
        driver.onMutatingCall = {
            guard !cleared else { return }
            cleared = true
            driver.snapshotElements = [cover]
        }
        driver.afterTap = {
            guard closes else { return }
            left -= 1
            driver.snapshotElements = left > 0 ? [cover] : [[empty]]
        }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        if declared {
            executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "promo_title"),
                                                                        dismiss: FlowLocator(id: "btn_promo_close"))]
        }
        let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "field_city"), text: "new", replace: true))
        return Run(status: outcome.status, log: log.entries)
    }

    private func sends(_ log: [String], _ prefix: String) -> [String] { log.filter { $0.hasPrefix("primary." + prefix) } }

    func testClosesTheDeclaredInterruptionAndTypesIntoTheFieldFoundAgain() async {
        let result = await run()
        guard case .passed = result.status else { return XCTFail("\(result.status) \(result.log)") }
        XCTAssertEqual(sends(result.log, "tap("), ["primary.tap(ref:3)"], "閉じるボタンを1回だけ")
        XCTAssertEqual(sends(result.log, "clearInput").count, 1, "消し直さずに続きから")
        XCTAssertEqual(sends(result.log, "type(").count, 1)
        XCTAssertTrue(sends(result.log, "type(").first?.contains("ref:7") == true, "引き直した欄へ: \(result.log)")
    }

    func testClosesASecondInterruptionThatFollows() async {
        let result = await run(covers: 2)
        guard case .passed = result.status else { return XCTFail("\(result.status) \(result.log)") }
        XCTAssertEqual(sends(result.log, "tap(").count, 2)
        XCTAssertEqual(sends(result.log, "type(").count, 1)
    }

    /// 宣言が無ければ押さない・閉じなければ打たない(どちらも従来の失敗文)
    func testNeverTypesWhileTheFieldIsCovered() async {
        for (declared, closes) in [(false, true), (true, false)] {
            let result = await run(declared: declared, closes: closes)
            guard case .failed(let message) = result.status else { XCTFail("\(result.status)"); continue }
            XCTAssertTrue(message.contains("nothing was typed"), message)
            XCTAssertTrue(sends(result.log, "type(").isEmpty, result.log.description)
            XCTAssertEqual(sends(result.log, "tap(").isEmpty, !declared, result.log.description)
        }
    }
}
