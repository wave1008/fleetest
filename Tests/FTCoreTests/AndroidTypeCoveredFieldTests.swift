import Foundation
import XCTest
@testable import FTCore

/// Android のブリッジは type の前に欄の中心を実タップするので、中心が手前の押せる要素の下なら撃たずに断る
/// (欄の上に重ねたボタンが押され、アプリの状態が変わったまま ✅ になった)
final class AndroidTypeCoveredFieldTests: XCTestCase {
    private func run(_ step: FlowStep, _ driver: CoveredFieldDriver) async -> StepOutcome {
        await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView).execute(step)
    }

    private func typeStep(replace: Bool? = nil) -> FlowStep {
        var step = FlowStep(action: "type", locator: FlowLocator(id: "field_mid"), text: "new", timeout: 0.1)
        step.replace = replace
        return step
    }

    func testTypeIntoACoveredFieldIsRefusedWithoutTouching() async {
        for replace in [nil, true] as [Bool?] {
            let driver = CoveredFieldDriver(covered: true)
            let outcome = await run(typeStep(replace: replace), driver)
            guard case .failed(let message) = outcome.status else { return XCTFail("覆われた欄へ撃った: \(outcome.status)") }
            XCTAssertTrue(message.contains("#btn_buy"), message)
            XCTAssertEqual(driver.touches, 0, "断ったのに撃った(replace: \(String(describing: replace)))")
        }
    }

    /// 欄の上に出ている小窓(別の欄を触った直後のカーソルのつまみ)は、消えるのを待ってから打つ。消えなければ触れずに断る
    func testWaitsForAWindowOverTheFieldToGoAway() async {
        for (reads, passes) in [(3, true), (Int.max, false)] {
            let driver = CoveredFieldDriver(covered: false)
            driver.overlayReads = reads
            var step = typeStep()
            step.timeout = 2
            let outcome = await run(step, driver)
            XCTAssertEqual(driver.touches > 0, passes, "\(outcome.status)")
            XCTAssertEqual(outcome.driverFallback?.contains("for a window drawn over the field to go away") == true, passes, outcome.driverFallback ?? "nil")
            if !passes, case .failed(let message) = outcome.status { XCTAssertTrue(message.contains("overlay window"), message) }
        }
    }

    func testTypeIntoAnUncoveredFieldIsNotRefused() async {
        let driver = CoveredFieldDriver(covered: false)
        _ = await run(typeStep(), driver)
        XCTAssertGreaterThan(driver.touches, 0, "覆いが無いのに撃たなかった")
    }

    func testCoverTheAppReportsInFrontRefusesTypingButNotAnswerBehind() async {
        let field = ElementInfo(ref: 1, type: "textField", identifier: "field_password", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 300, width: 400, height: 100), depth: 1)
        let tabs = ElementInfo(ref: 2, type: "button", identifier: "tab_controls", label: "tab", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 320, width: 400, height: 100), depth: 1)
        for (order, refused) in [([field, tabs], true), ([tabs, field], false)] {
            let driver = FakeAppDriver(name: "p", log: CallLog())
            driver.semanticsOrderAnswer = SemanticsOrderResponse(
                dump: "SemanticsNode#0\n" + order.map { " ├─SemanticsNode#\($0.ref + 10)\n" }.joined(),
                nodes: order.map { .init(ref: $0.ref, semanticsId: $0.ref + 10, cx: $0.frame.centerX, cy: $0.frame.centerY) },
                reason: nil)
            let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .flutter)
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                            elements: [field, tabs], truncatedCount: 0, keyboardShown: false, keyboardFrame: nil)
            let refusal = await executor.typeTouchRefusal(field, in: snapshot, step: typeStep())
            XCTAssertEqual(refusal != nil, refused, refusal ?? "nil")
            if refused {
                XCTAssertTrue(refusal?.contains("#tab_controls") == true, refusal ?? "nil")
                XCTAssertTrue(refusal?.contains("nothing was typed") == true, refusal ?? "nil")
            }
            let clearing = await executor.coveredFieldRefusal(field, in: snapshot, step: FlowStep(action: "clearInput"), verb: "clear")
            XCTAssertEqual(clearing?.contains("nothing was cleared") == true, refused, clearing ?? "nil")
        }
    }
}

private final class CoveredFieldDriver: AppDriver {
    let covered: Bool
    var touches = 0
    /// この回数の読みまで、欄の中心の上に小窓がある
    var overlayReads = 0
    private var reads = 0
    private var value = ""
    init(covered: Bool) { self.covered = covered }
    var supportsCacheBypass: Bool { true }
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
    func snapshot() async throws -> SnapshotResponse {
        reads += 1
        let field = ElementInfo(ref: 1, type: "textField", identifier: "field_mid", label: nil, value: value, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 600, width: 1000, height: 120), depth: 1, z: 1)
        let button = ElementInfo(ref: 2, type: "button", identifier: "btn_buy", label: "buy", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 340, y: covered ? 600 : 1200, width: 320, height: 130), depth: 1, z: 2)
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                elements: [field, button], truncatedCount: 0,
                                overlayWindowFrames: reads <= overlayReads ? [FTRect(x: 450, y: 610, width: 110, height: 110)] : nil)
    }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws { touches += 1 }
    func tap(x: Double, y: Double) async throws { touches += 1 }
    func type(ref: Int?, text: String) async throws { touches += 1; value += text }
    func clearInput(ref: Int?) async throws { touches += 1; value = "" }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}
