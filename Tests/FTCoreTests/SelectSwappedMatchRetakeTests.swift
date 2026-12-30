// 送った後の一覧で、先頭の一致が容器の外の残りなので枠の中の一致へ替えて掴んだ select の、可視性の撮り直し。
// 破ると: 撮り直した木では替える前の行が返り、別の要素と読んで、見えている後ろの一致を見ずに空の要素を返す(E2EY-CMP の `select("#row_h_*")`)

import XCTest
@testable import FTCore

/// 1回目は見えないと答え、その間に一覧を流す。以後は見える
private final class SlidingDelegate: ReplayDelegate {
    var acceptsImages: Bool { true }
    private var calls = 0
    private let slide: () -> Void
    init(_ slide: @escaping () -> Void) { self.slide = slide }
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? { nil }
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)? {
        calls += 1
        if calls == 1 { slide() }
        return (calls > 1, calls > 1 ? "fullyVisible" : "covered", "test", "")
    }
}

final class SelectSwappedMatchRetakeTests: XCTestCase {
    private func row(_ ref: Int, _ n: Int, y: Double, depth: Int = 2) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: "row_\(n)", label: "行 \(n)", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: 48), depth: depth)
    }

    /// 行 12 = 一覧(y 168〜)の外の残り・行 13 と 14 = 一覧の中
    private func select(_ verdicts: [Bool]) async -> (StepOutcome, SequenceVisibilityDelegate) {
        var list = ElementInfo(ref: 1, type: "other", identifier: "list_rows", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 168, width: 400, height: 600), depth: 1)
        list.scrollable = true
        let driver = FakeAppDriver(name: "primary", log: CallLog(),
                                   snapshotElements: [[list, row(2, 12, y: 100), row(3, 13, y: 172), row(4, 14, y: 224)]],
                                   screenshots: (1...8).map { Data([UInt8($0)]) })
        let delegate = SequenceVisibilityDelegate(verdicts)
        let executor = StepExecutor(driver: driver, delegate: delegate, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "select", locator: FlowLocator(label: "行 ", labelMatch: .startsWith), timeout: 0, occlusionGuard: true)
        return (await executor.execute(step), delegate)
    }

    func testTheLaterDrawnRowIsReturnedAfterTheSwappedRowStaysUndrawn() async {
        let (outcome, delegate) = await select([false, false, true])
        XCTAssertEqual(outcome.resolvedElement?.identifier, "row_14", outcome.driverFallback ?? "nil")
        XCTAssertTrue(outcome.notes.contains(.visibleOtherMatchSelected))
        XCTAssertEqual(delegate.calls, 3, "一覧の外の行 12 は確かめにも行かない")
    }

    /// 飛ばした一致が、自分の容器の中には居て外側の一覧に切られている形(枠の外の判定では落ちない)
    func testASkippedRowClippedByTheOuterListIsNotCheckedAgain() async {
        var outer = ElementInfo(ref: 1, type: "scrollView", identifier: "outer", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 168, width: 400, height: 600), depth: 0)
        outer.scrollable = true
        var inner = ElementInfo(ref: 5, type: "scrollView", identifier: "inner", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 90, width: 400, height: 70), depth: 1)
        inner.scrollable = true
        let driver = FakeAppDriver(name: "primary", log: CallLog(),
                                   snapshotElements: [[outer, inner, row(2, 12, y: 100), row(3, 13, y: 172, depth: 1), row(4, 14, y: 224, depth: 1)]],
                                   screenshots: (1...8).map { Data([UInt8($0)]) })
        let delegate = SequenceVisibilityDelegate([false, false, true])
        let executor = StepExecutor(driver: driver, delegate: delegate, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "select", locator: FlowLocator(label: "行 ", labelMatch: .startsWith),
                                                      timeout: 0, occlusionGuard: true))
        XCTAssertEqual(outcome.resolvedElement?.identifier, "row_14", outcome.driverFallback ?? "nil")
        XCTAssertEqual(delegate.calls, 3)
    }

    func testTheSwappedRowIsKeptWhenItIsDrawnOnTheRetake() async {
        let (outcome, _) = await select([false, true])
        XCTAssertEqual(outcome.resolvedElement?.identifier, "row_13", outcome.driverFallback ?? "nil")
    }

    func testUndrawnRowsStayAnEmptyElement() async {
        let (outcome, delegate) = await select([false])
        XCTAssertNil(outcome.resolvedElement)
        XCTAssertEqual(outcome.driverFallback, "not visible: returned an empty element")
        XCTAssertEqual(delegate.calls, 3)
    }

    /// 撮り直しの間に一覧が流れ、最初に掴んだ行 13 が枠の外へ出た(E2EY-CMP の縮むヘッダの `select("#post_*")`)。
    /// 破ると: 替え先が隣の行 14 になり、別の要素と読んで空の要素を返す
    private func selectWhileSliding(_ thirteen: (inout ElementInfo) -> Void) async -> StepOutcome {
        var list = ElementInfo(ref: 1, type: "other", identifier: "list_rows", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 168, width: 400, height: 600), depth: 1)
        list.scrollable = true
        var gone = row(3, 13, y: 100)
        thirteen(&gone)
        let before = [list, row(3, 13, y: 172), row(4, 14, y: 224), row(5, 15, y: 276)]
        let after = [list, gone, row(4, 14, y: 172), row(5, 15, y: 224)]
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [before],
                                   screenshots: (1...8).map { Data([UInt8($0)]) })
        let delegate = SlidingDelegate { driver.snapshotElements = [after] }
        let executor = StepExecutor(driver: driver, delegate: delegate, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        return await executor.execute(FlowStep(action: "select", locator: FlowLocator(id: "row_", idMatch: .startsWith), timeout: 0, occlusionGuard: true))
    }

    func testTheNextRowIsReturnedWhenTheListSlidUnderTheRetake() async {
        for (name, change) in [("文字つき", { (_: inout ElementInfo) in }), ("枠の外で文字が消えた", { $0.label = nil })]
            as [(String, (inout ElementInfo) -> Void)] {
            let outcome = await selectWhileSliding(change)
            XCTAssertEqual(outcome.resolvedElement?.identifier, "row_14", "\(name): \(outcome.driverFallback ?? "nil")")
            XCTAssertTrue(outcome.notes.contains(.visibleOtherMatchSelected), name)
        }
    }

    /// 掴んだ行の状態が変わっていれば画面が先へ進んだ = 後の状態の行を掴まない
    func testAChangedRowStaysAnEmptyElement() async {
        for change in [{ $0.label = "読み込み済み" }, { $0.enabled = false }] as [(inout ElementInfo) -> Void] {
            let outcome = await selectWhileSliding(change)
            XCTAssertNil(outcome.resolvedElement)
        }
    }
}
