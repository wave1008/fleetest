// 決めた対象を回し先・待ちの後まで持ち越すことと、要素の一覧の読み(打ち切り・前のステップの持ち越し)の固定
import XCTest
@testable import FTCore

final class StepExecutorDecidedTargetTests: XCTestCase {

    private func typed(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, value: String? = nil,
                       y: Double = 100, enabled: Bool = true) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value, placeholder: nil, enabled: enabled,
                    frame: FTRect(x: 16, y: y, width: 300, height: 50), depth: 1)
    }

    /// 409 で XCUITest へ回した type も、伏せ字の欄の文字数を確かめる
    func testTypeSentToTheTypeDriverAfter409StillChecksTheMaskedCount() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log,
                                    snapshotElements: [[typed(1, "secureTextField", id: "password")]])
        primary.typeError = DriverError.badResponse(status: 409, body: "no first responder")
        let typeDriver = FakeAppDriver(name: "typedriver", log: log,
                                       snapshotElements: [[typed(2, "secureTextField", id: "password", value: "•")]])
        let executor = StepExecutor(driver: primary, typeDriver: typeDriver, preferTypeDriver: false,
                                    isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "password"), text: "かな"))
        guard case .failed = outcome.status else { return XCTFail("文字が落ちたのに \(outcome.status)") }
        XCTAssertTrue(log.entries.contains("typedriver.type(ref:2)"), "\(log.entries)")
    }

    /// in-app が 501 で断った tap は、XCUITest の木の先頭一致でなく、決めた要素を押す
    func testRefusedTapPressesTheDecidedElementOnTheTypeDriver() async {
        for listed in [true, false] {
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log,
                                        snapshotElements: [[typed(1, "button", label: "A"), typed(2, "button", label: "B", y: 300)]])
            primary.tapErrors = [DriverError.badResponse(status: 501, body: "use XCUITest")]
            // XCUITest の木は並びが逆
            let typeDriver = FakeAppDriver(name: "typedriver", log: log, snapshotElements: [
                listed ? [typed(8, "button", label: "B", y: 300), typed(9, "button", label: "A")] : [],
            ])
            let executor = StepExecutor(driver: primary, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables())
            let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(type: "button", index: 1)))
            guard case .passed = outcome.status else { XCTFail("\(listed): \(outcome.status)"); continue }
            if listed {
                XCTAssertTrue(log.entries.contains("typedriver.tap(ref:8)"), "\(log.entries)")
                XCTAssertFalse(log.entries.contains("typedriver.tap(ref:9)"), "\(log.entries)")
            } else {
                XCTAssertEqual(typeDriver.coordinateTaps.map(\.y), [325], "引けなければ決めた枠の中心")
            }
        }
    }

    /// 有効になるのを待つ間に一覧が動いても、撃つと決めた行を押す
    func testEnabledWaitKeepsTheDecidedRow() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [
            [typed(1, "cell", label: "行A", enabled: false)],
            [typed(3, "cell", label: "行0"), typed(5, "cell", label: "行A", y: 200)],
        ])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(type: "cell"), timeout: 2))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(log.entries.filter { $0.hasPrefix("primary.tap(") }, ["primary.tap(ref:5)"])
    }

    /// id の無いボタンが有効化と同時に文字を変えても待ち切る。元の木に居た隣の行が詰まって来た形は受け取らない
    func testEnabledWaitAcceptsTheSameButtonRelabeledInPlace() async {
        // 幅は文字に合わせて変わる
        func relabeled(_ label: String) -> ElementInfo {
            var button = typed(3, "button", label: label)
            button.frame.width *= 0.6
            return button
        }
        for (after, pressed) in [("次へ", true), ("隣の行", false)] {
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [
                [typed(1, "button", label: "読み込み中", enabled: false), typed(2, "button", label: "隣の行", y: 300)],
                [relabeled(after)],
            ])
            let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
            let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(type: "button"), timeout: 1))
            XCTAssertEqual(log.entries.contains("primary.tap(ref:3)"), pressed, "\(after): \(outcome.status) \(log.entries)")
        }
    }

    /// 描かれていない申告で退けるのは触る操作だけ(select・scrollTo・検証は見つかったまま)
    func testNotDrawnReportOnlyRejectsTouchSteps() async {
        var badge = typed(1, "staticText", id: "badge")
        badge.visibleFrame = FTRect(x: 0, y: 0, width: 0, height: 0)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[badge]])
        driver.hitTestQueryAnswer = .hittable(false)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let locator = FlowLocator(id: "badge")
        for step in [FlowStep(action: "select", locator: locator), FlowStep(action: "scrollTo", locator: locator),
                     FlowStep(assert: "exists", locator: locator)] {
            let kept = await executor.drawnOrUntouched(badge, step: step)
            XCTAssertTrue(kept, step.action ?? step.assert ?? "")
        }
        let tap = await executor.drawnOrUntouched(badge, step: FlowStep(action: "tap", locator: locator))
        XCTAssertFalse(tap)
    }

    /// 分岐の条件は、打ち切られた木なら上限を上げて読み直し、それでも打ち切られていれば「無い」と言わない
    func testConditionReadRaisesTheElementLimitAndTruncatedAbsenceIsUndecidable() async throws {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[typed(1, "button", id: "a")]])
        driver.truncatedCount = 5
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let snapshot = try await executor.conditionSnapshot()
        XCTAssertEqual(driver.raisedElementLimits, [BridgeAPI.maxSnapshotElementsCeiling])
        XCTAssertEqual(driver.snapshotCallCount, 2)
        let step = FlowStep(action: "select", locator: FlowLocator(id: "missing"))
        let reading = await executor.branchAbsenceReading(snapshot: snapshot, step: step, subject: "the condition")
        XCTAssertTrue(reading.undecidable?.contains("truncated") == true, reading.undecidable ?? "nil")
    }

    /// 別の一致の文字の検証にも、期待値は利用者の文字として渡す(`, ` を含む値で可視性検証が飛ばない)
    func testOtherMatchOfATextAssertionIsStillVisionChecked() async {
        let label = "深夜の, 訪問者"
        let pair = [typed(1, "staticText", id: "title", label: label),
                    typed(2, "staticText", id: "title", label: label, y: 300)]
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [pair], screenshots: [StepExecutorTests.inkedPNG])
        let executor = StepExecutor(driver: primary, delegate: FakeVisibilityDelegate(visible: false),
                                    occlusionInkThreshold: 10_000, occlusionOCRMode: .off, isAndroid: true, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(assert: "textEquals", locator: FlowLocator(id: "title"),
                                                      expected: label, timeout: 0, occlusionGuard: true))
        guard case .failed = outcome.status else { return XCTFail("どちらも見えないのに \(outcome.status)") }
    }

    /// ブリッジがアラートで届けずに断った失敗は、システムアラートの注記を持つ(レポートがアプリの要素一覧を伏せる条件)
    func testAlertBlockedFailureCarriesTheSystemAlertNote() async {
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[typed(1, "button", id: "ok")]])
        primary.tapErrors = Array(repeating: DriverError.systemAlertBlocked(detail: "an alert is in front"), count: 500)
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "ok"), timeout: 0))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(outcome.notes.contains(.systemAlertPresent), "\(outcome.notes)")
    }

    /// OCR の段を指定しても非対応の OS では文字を読まずに通る = 注記を付ける
    func testUnsupportedOCRWithoutFMNotesThatTheTextWasNotChecked() async {
        let primary = FakeAppDriver(name: "primary", log: CallLog(),
                                    snapshotElements: [[typed(1, "staticText", id: "msg", label: "本文")]],
                                    screenshots: [StepExecutorTests.inkedPNG])
        let executor = StepExecutor(driver: primary, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        let outcome = await OCRSupport.$supportedOverride.withValue(false) {
            await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "msg"), timeout: 0, occlusionGuard: true))
        }
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(outcome.notes.contains(.visualTextCheckUnsupported), "\(outcome.notes)")
    }

    /// 探索の刻みの補正と枠の注記は、検証のステップでも前のステップから持ち越さない
    func testScrollSpanAndFrameNoteAreResetForAssertionSteps() async {
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[typed(1, "button", id: "ok")]])
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
        executor.spanScale = 0.25
        executor.pendingScrollFrameNote = "left over from the previous step"
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "ok"), timeout: 0, occlusionGuard: false))
        XCTAssertEqual(executor.spanScale, 1)
        XCTAssertNil(executor.pendingScrollFrameNote)
    }

    /// in-app が 501 で返した割り込みの閉じるボタンは XCUITest で押す。押せない構成でも「届いたか分からない」にしない
    func testRefusedInterruptionDismissGoesToTheTypeDriver() async throws {
        let shown = [typed(1, "button", id: "promo_modal"), typed(2, "button", id: "btn_promo_close", y: 300)]
        for hasTypeDriver in [true, false] {
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [shown, [typed(3, "button", id: "target")]])
            primary.tapErrors = [DriverError.badResponse(status: 501, body: "use XCUITest")]
            let typeDriver = FakeAppDriver(name: "typedriver", log: log, snapshotElements: [shown])
            let executor = StepExecutor(driver: primary, typeDriver: hasTypeDriver ? typeDriver : nil,
                                        isAndroid: false, tunables: RunTunables())
            executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "promo_modal"),
                                                                        dismiss: FlowLocator(id: "btn_promo_close"))]
            executor.beginInterruptionScope()
            let covered = try await primary.snapshot()
            let dismissal = await executor.dismissDeclaredInterruption(in: covered)
            XCTAssertEqual(log.entries.contains("typedriver.tap(ref:2)"), hasTypeDriver, "\(log.entries)")
            XCTAssertEqual(dismissal != nil, hasTypeDriver)
            XCTAssertEqual(executor.interruptionLeftOpen(in: covered) == nil, hasTypeDriver, "残った割り込みを条件判定へ伝える")
            XCTAssertNil(executor.interruptDismissUncertain, "何も送っていない拒否を「届いたか分からない」にした")
        }
    }

    /// XCUITest の木に割り込みがもう無ければ、背面の同じ名前のボタンを押さない
    func testDismissOnTheTypeDriverIsNotSentOnceTheInterruptionIsGone() async throws {
        let log = CallLog()
        let shown = [typed(1, "button", id: "promo_modal"), typed(2, "button", label: "閉じる", y: 300)]
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [shown])
        primary.tapErrors = [DriverError.badResponse(status: 501, body: "use XCUITest")]
        let typeDriver = FakeAppDriver(name: "typedriver", log: log, snapshotElements: [[typed(9, "button", label: "閉じる", y: 700)]])
        let executor = StepExecutor(driver: primary, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables())
        executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "promo_modal"),
                                                                    dismiss: FlowLocator(label: "閉じる"))]
        executor.beginInterruptionScope()
        _ = await executor.dismissDeclaredInterruption(in: try await primary.snapshot())
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("typedriver.tap") }, "\(log.entries)")
        let still = try await primary.snapshot()
        XCTAssertNotNil(executor.interruptionLeftOpen(in: still), "主ドライバの木にはまだ写っている")
    }

    /// 501 の後に木を読めなかった回は「届いたか分からない」にせず、読みのエラー(不達・クラッシュの種別)をそのまま投げる
    func testReadFailureAfterARefusedDismissKeepsItsKind() async throws {
        let shown = [typed(1, "button", id: "promo_modal"), typed(2, "button", id: "close", y: 300)]
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [shown])
        primary.tapErrors = [DriverError.badResponse(status: 501, body: "use XCUITest")]
        let typeDriver = FakeAppDriver(name: "typedriver", log: CallLog(), snapshotElements: [shown])
        typeDriver.snapshotErrors = [DriverError.appNotRunning(detail: "the app is not running")]
        let executor = StepExecutor(driver: primary, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables())
        executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "promo_modal"),
                                                                    dismiss: FlowLocator(id: "close"))]
        executor.beginInterruptionScope()
        var snapshot = try await primary.snapshot()
        var phase = StepExecutor.PhaseAccumulator()
        do {
            try await executor.dismissInterruption(in: &snapshot, phase: &phase)
            XCTFail("読めなかったのに成功した")
        } catch {
            guard case DriverError.appNotRunning = error else { return XCTFail("\(error)") }
        }
        XCTAssertNil(executor.interruptDismissUncertain)
        XCTAssertNotNil(executor.interruptionLeftOpen(in: snapshot))
    }

    /// 押す前に割り込みが自分で消えたら、失敗にも「閉じた」にもせず、新しい木を返す
    func testInterruptionThatWentAwayByItselfIsNotAFailure() async throws {
        let log = CallLog()
        let shown = [typed(1, "button", id: "promo_modal"), typed(2, "button", id: "close", y: 300)]
        let clean = [typed(3, "button", id: "target")]
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [shown, clean])
        primary.tapErrors = [DriverError.badResponse(status: 501, body: "use XCUITest")]
        let typeDriver = FakeAppDriver(name: "typedriver", log: log, snapshotElements: [clean])
        let executor = StepExecutor(driver: primary, typeDriver: typeDriver, isAndroid: false, tunables: RunTunables())
        executor.interruptHandlers = [StepExecutor.InterruptHandler(detect: FlowLocator(id: "promo_modal"),
                                                                    dismiss: FlowLocator(id: "close"))]
        executor.beginInterruptionScope()
        let covered = try await primary.snapshot()
        let result = await executor.dismissDeclaredInterruption(in: covered)
        XCTAssertEqual(result?.count, 0)
        XCTAssertEqual(result?.snapshot.elements.first?.identifier, "target")
        XCTAssertNil(executor.interruptionLeftOpen(in: covered))
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("typedriver.tap") }, "\(log.entries)")
    }

    /// 打ち切られた木でも、対象が見つかった回は天井で撮り直さない
    func testConditionReadDoesNotRetakeWhenTheTargetIsFound() async throws {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[typed(1, "button", id: "a")]])
        driver.truncatedCount = 5
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        _ = try await executor.conditionSnapshot(for: FlowStep(action: "select", locator: FlowLocator(id: "a")))
        XCTAssertEqual(driver.snapshotCallCount, 1)
        _ = try await executor.conditionSnapshot(for: FlowStep(action: "select", locator: FlowLocator(id: "missing")))
        XCTAssertEqual(driver.snapshotCallCount, 3)
        // 一度撮り直したら、次の周は最初から天井で1回だけ読む
        driver.truncatedCount = 0
        _ = try await executor.conditionSnapshot(for: FlowStep(action: "select", locator: FlowLocator(id: "missing")))
        XCTAssertEqual(driver.snapshotCallCount, 4)
        XCTAssertEqual(driver.raisedElementLimits.count, 2)
    }

    /// 実行で作りにくい2経路は形で固定する: 整定が切れた後の読み直しは探索の解決を通る・救済の送りの後は素のセレクタへ戻らない
    func testRereadsAfterToolMovementKeepTheSearchAndRescueRules() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Sources/FTCore/\(name)"), encoding: .utf8)
        }
        let search = try source("StepExecutor+ScrollSearch.swift")
        XCTAssertTrue(search.contains("ScrollFrameResolution.searchMatch(step, in: after)"))
        XCTAssertFalse(search.contains("LocatorResolver.resolve(step: step, in: after, strictForAssert: true)"))
        let actions = try source("StepExecutor+Actions.swift")
        let afterRescueDeclared = try XCTUnwrap(actions.components(separatedBy: "func reresolve(").last)
        // 解決できなかった後の読み直し(上限の撮り直し2箇所・待ちの読み・アラートを閉じた後)はすべて reresolve
        XCTAssertEqual(afterRescueDeclared.components(separatedBy: "resolved = reresolve(in: snapshot)").count - 1, 4)
        XCTAssertTrue(actions.contains("if rescuedFrom == nil, let r = LocatorResolver.resolveDetailed(step: step, in: fsnap)"))
        XCTAssertTrue(actions.contains("if resolved == nil, rescuedFrom == nil, action != \"select\""))
    }
}
