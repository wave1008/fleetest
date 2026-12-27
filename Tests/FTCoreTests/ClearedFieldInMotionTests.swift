// replace の消去の直後の木に欄が居ない回の読み直し。キーボードが上がってページが欄まで送られる途中の1枚で「消えた」と決めると、
// 触れる欄への入力が赤になる(Android の WebView で実測)
import XCTest
@testable import FTCore

final class ClearedFieldInMotionTests: XCTestCase {

    private final class Driver: AppDriver, @unchecked Sendable {
        /// 消去の後、欄が木に居ない読みの残り(Int.max = 戻らない)
        var hiddenReads: Int
        var value = "old"
        var cleared = false
        var typed: [String] = []
        init(hiddenReads: Int) { self.hiddenReads = hiddenReads }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            var elements = [ElementInfo(ref: 1, type: "staticText", identifier: nil, label: "見出し", value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 24, y: 80, width: 354, height: 34), depth: 1)]
            if cleared, hiddenReads > 0 { hiddenReads -= 1 } else {
                elements.append(ElementInfo(ref: 2, type: "textField", identifier: "tel", label: nil, value: value.isEmpty ? nil : value,
                                            placeholder: nil, enabled: true, frame: FTRect(x: 24, y: cleared ? 200 : 600, width: 354, height: 34),
                                            depth: 1, focused: cleared ? true : nil, inputEmpty: value.isEmpty ? true : nil))
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws { typed.append(text); value += text }
        func clearInput(ref: Int?) async throws { cleared = true; value = "" }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func type(into driver: Driver) async -> StepOutcome {
        await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "type", locator: FlowLocator(id: "tel"), text: "090", timeout: 1, replace: true))
    }

    /// 消えたかの確かめの読みに加えて引き直しの読みでも欄が居ない形
    func testTypesOnceTheFieldComesBack() async {
        let driver = Driver(hiddenReads: 2)
        let outcome = await type(into: driver)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.typed, ["090"])
    }

    func testStillFailsWithoutTypingWhenTheFieldNeverComesBack() async {
        let driver = Driver(hiddenReads: .max)
        let outcome = await type(into: driver)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("nothing was typed"), message)
        XCTAssertEqual(driver.typed, [])
    }
}
