// 宣言した割り込みの中の要素を次の手が指すと、ツールが先に閉じて対象も消える。失敗文が待ち・スクロールを勧めず、閉じたことと直し方を言う。

import XCTest
@testable import FTCore

/// 送れる一覧(下へはみ出す行を持つ)の手前に、閉じるボタンと `btn_ok` を持つモーダルが出ている画面
private final class DialogOverListDriver: AppDriver {
    /// 閉じるボタンを押した後にも残る id
    private let remaining: [String]
    private let truncatedAfter: Int
    private var closed = false
    private(set) var tapped: [Int] = []

    init(remaining: [String] = [], truncatedAfter: Int = 0) {
        self.remaining = remaining
        self.truncatedAfter = truncatedAfter
    }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {
        tapped.append(ref)
        if ref == 11 { closed = true }
    }
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        var list = ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 400, width: 402, height: 474), depth: 1)
        list.scrollable = true
        var elements = [list]
        for i in 0..<8 {
            elements.append(ElementInfo(ref: 2 + i, type: "button", identifier: "row_\(i)", label: nil, value: nil, placeholder: nil, enabled: true,
                                        frame: FTRect(x: 0, y: 400 + Double(i) * 70, width: 402, height: 70), depth: 2))
        }
        for (ref, id) in [(10, "modal"), (11, "btn_close"), (12, "btn_ok")] where !closed || remaining.contains(id) {
            elements.append(ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                                        frame: FTRect(x: 40, y: 60 + Double(ref - 10) * 60, width: 200, height: 44), depth: 1))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: elements, truncatedCount: closed ? truncatedAfter : 0)
    }
}

final class ClosedWithInterruptionHintTests: XCTestCase {
    private func run(_ driver: DialogOverListDriver, _ step: FlowStep) async -> StepOutcome {
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.5))
        executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "modal"), dismiss: FlowLocator(id: "btn_close"))]
        return await executor.execute(step)
    }
    private func failure(_ driver: DialogOverListDriver, _ step: FlowStep, line: UInt = #line) async -> (message: String, note: String) {
        let outcome = await run(driver, step)
        XCTAssertEqual(driver.tapped.first, 11, "前提: 宣言が先に閉じる", line: line)
        guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)", line: line); return ("", "") }
        return (message, outcome.driverFallback ?? "")
    }
    private func tap(_ id: String) -> FlowStep { FlowStep(action: "tap", locator: FlowLocator(id: id)) }

    func testATargetClosedTogetherWithTheInterruptionIsSaidSo() async {
        for step in [tap("btn_ok"), FlowStep(assert: "exists", locator: FlowLocator(id: "btn_ok"), timeout: 0.5)] {
            let (message, note) = await failure(DialogOverListDriver(), step)
            XCTAssertTrue(message.contains("together with the declared interruption id=modal"), message)
            XCTAssertTrue(message.contains("suppressHandler { }") && message.contains("times:"), message)
            XCTAssertFalse(message.contains("scroll: .down"), message)
            XCTAssertFalse(message.contains("waitSeconds"), message)
            XCTAssertTrue(note.contains("dismissed the interruption id=modal"), note)
            XCTAssertFalse(note.contains("may have been swallowed"), note)
        }
    }

    /// 閉じる前の画面にも居なかった対象は、従来の案内のまま
    func testATargetThatWasNeverThereKeepsTheUsualAdvice() async {
        let (message, note) = await failure(DialogOverListDriver(), tap("nowhere"))
        XCTAssertFalse(message.contains("suppressHandler"), message)
        XCTAssertTrue(message.contains("scroll: .down") && message.contains("waitSeconds"), message)
        XCTAssertTrue(note.contains("may have been swallowed"), note)
    }

    /// 一緒に消えたと言えない回: 検出の対象がまだ出ている・閉じた後の木が上限で間引かれている
    func testItIsNotSaidWhenTheInterruptionStayedOrTheTreeWasCut() async {
        for driver in [DialogOverListDriver(remaining: ["modal"]), DialogOverListDriver(truncatedAfter: 5)] {
            let (message, _) = await failure(driver, tap("btn_ok"))
            XCTAssertFalse(message.contains("suppressHandler"), message)
        }
    }

    /// 閉じても残る対象は、そのまま押す
    func testATargetThatOutlivesTheInterruptionIsPressed() async {
        let driver = DialogOverListDriver(remaining: ["btn_ok"])
        let outcome = await run(driver, tap("btn_ok"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.tapped, [11, 12])
    }

    /// 次のステップへ持ち越さない
    func testTheFactDoesNotLeakIntoTheNextStep() async {
        let driver = DialogOverListDriver()
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.5))
        executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "modal"), dismiss: FlowLocator(id: "btn_close"))]
        _ = await executor.execute(tap("btn_ok"))
        XCTAssertNotNil(executor.interruptTookStepTarget)
        guard case .failed(let message) = await executor.execute(tap("nowhere")).status else { return XCTFail() }
        XCTAssertFalse(message.contains("suppressHandler"), message)
    }
}
