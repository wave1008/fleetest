import XCTest
@testable import FTCore

/// 前の操作で閉じ始めた全面の層(メニューの背景ボタン)が対象の中心を覆っていると、撃たずに赤になっていた。
/// 撃つ前に層が消えるのを短く待つ(待つのは「全面の層が覆いの候補 + プラットフォームが押せないと答える」回だけ)
final class ClosingFullScreenLayerWaitTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    /// z を持つ = 塗り順の本物の木(iOS の RN)。z が大きいほど手前
    private func el(_ ref: Int, id: String?, label: String? = nil, type: String, frame: FTRect, z: Int? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 1)
        e.z = z
        return e
    }

    private var target: ElementInfo { el(1, id: "field_fruit", type: "button", frame: FTRect(x: 16, y: 209, width: 370, height: 56), z: 1) }
    private var layer: ElementInfo { el(2, id: nil, label: "Close menu", type: "button", frame: screen, z: 2) }

    private func run(_ trees: [[ElementInfo]], hit: HitTestAnswer = .unavailable,
                     action: String = "tap") async -> (StepOutcome, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
        driver.hitTestQueryAnswer = hit
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3), uiFramework: .reactNative)
        let outcome = await executor.execute(FlowStep(action: action, locator: FlowLocator(id: "field_fruit"), occlusionGuard: false))
        return (outcome, driver)
    }

    func testLayerThatIsGoneAfterAShortWaitIsWaitedForAndTheTapIsFired() async {
        let (outcome, _) = await run([[target, layer], [target, layer], [target]])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue((outcome.driverFallback ?? "").contains("waited"), outcome.driverFallback ?? "nil")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("it was closing"), outcome.driverFallback ?? "nil")
    }

    /// 待つ間に一覧が動いても、撃つと決めた行を押す(型だけのセレクタの先頭へ乗り換えない)
    func testTheDecidedRowIsTappedAfterTheWaitEvenWhenAnotherRowTookItsPlace() async {
        func row(_ ref: Int, _ label: String, y: Double) -> ElementInfo {
            el(ref, id: nil, label: label, type: "cell", frame: FTRect(x: 16, y: y, width: 370, height: 56), z: 1)
        }
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [row(1, "行A", y: 209), layer], [row(1, "行A", y: 209), layer], [row(3, "行0", y: 209), row(5, "行A", y: 265)],
        ])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3), uiFramework: .reactNative)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(type: "cell"), occlusionGuard: false))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.log.entries.filter { $0.hasPrefix("primary.tap(") }, ["primary.tap(ref:5)"])
    }

    /// 層を待つ間に出たシステムアラートの裏へ撃たない(どの操作も同じ答え)
    func testAlertThatCameUpWhileWaitingStopsEveryTouch() async {
        for action in ["tap", "holdStart", "doubleTap"] {
            let log = CallLog()
            let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[target, layer], [target, layer], [target]])
            let system = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[]])
            system.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: "位置情報", buttons: ["許可しない"])]
            let executor = StepExecutor(driver: driver, fallbackDriver: system, isAndroid: false,
                                        tunables: RunTunables(defaultTimeout: 0.3), uiFramework: .reactNative)
            let outcome = await executor.execute(FlowStep(action: action, locator: FlowLocator(id: "field_fruit"), occlusionGuard: false))
            guard case .failed(let message) = outcome.status else { XCTFail("\(action): \(outcome.status)"); continue }
            XCTAssertTrue(message.description.contains("system alert"), "\(action): \(message.description)")
            XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.tap") || $0.hasPrefix("primary.hold") || $0.hasPrefix("primary.doubleTap") }, "\(log.entries)")
        }
    }

    /// 層が残り続けるなら、待ちを上限で打ち切って従来の断り(撃たない)。待った事実は注記に残さず断りの文が言う側に任せる
    func testLayerThatStaysIsStillRefusedAfterTheWait() async {
        let (outcome, _) = await run([[target, layer]])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("Close menu"), message.description)
    }

    func testHoldAndDoubleTapWaitForTheClosingLayerToo() async {
        for action in ["holdStart", "doubleTap"] {
            let (gone, _) = await run([[target, layer], [target, layer], [target]], action: action)
            guard case .passed = gone.status else { return XCTFail("\(action): \(gone.status)") }
            XCTAssertTrue((gone.driverFallback ?? "").contains("it was closing"), "\(action): \(gone.driverFallback ?? "nil")")

            let (stays, _) = await run([[target, layer]], action: action)
            guard case .failed(let message) = stays.status else { return XCTFail("\(action): \(stays.status)") }
            XCTAssertTrue(message.description.contains("Close menu"), message.description)
        }
    }

    /// 全面でない覆いには待ちの読み直しを足さない(覆いの無い木と同じ読みの回数)。塗り順の無い木(z なし)でも待たない
    func testNoWaitWhenTheCoverIsNotFullScreenOrThePaintOrderIsUnknown() async {
        let (_, baseline) = await run([[target]])
        let small = el(3, id: nil, label: "chip", type: "button", frame: FTRect(x: 100, y: 220, width: 80, height: 40), z: 2)
        let (_, partial) = await run([[target, small]])
        XCTAssertEqual(partial.snapshotCallCount, baseline.snapshotCallCount, "全面でない覆いで待った")
        // 対象を丸ごと覆う(撃つ前に断る)が全面でない層(開いたシート)は待たずに従来の断り
        let sheet = el(4, id: nil, label: "Sheet", type: "button", frame: FTRect(x: 0, y: 150, width: 402, height: 300), z: 2)
        let (sheetOutcome, sheetDriver) = await run([[target, sheet]])
        guard case .failed = sheetOutcome.status else { return XCTFail("\(sheetOutcome.status)") }
        XCTAssertEqual(sheetDriver.snapshotCallCount, baseline.snapshotCallCount, "全面でない層(シート)で待った")

        func unordered(_ e: ElementInfo) -> ElementInfo { var c = e; c.z = nil; return c }
        let (_, open) = await run([[unordered(target), unordered(layer)]], hit: .hittable(false))
        let (_, base2) = await run([[unordered(target)]])
        XCTAssertEqual(open.snapshotCallCount, base2.snapshotCallCount, "塗り順の無い木で待った")
    }
}
