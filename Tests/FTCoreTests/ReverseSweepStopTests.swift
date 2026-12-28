// 逆走査(戻しの払い)は、ドラッグが前面の覆いを閉じたら止まって事実を残し、ドラッグが撃てずアプリが居なければ不在を残す。
// 破ると: シートの中の一覧を先頭まで戻した後も引き続けてシートを閉じる/畳む・ドラッグの失敗が「見つからない」に畳まれる

import XCTest
@testable import FTCore

final class ReverseSweepStopTests: XCTestCase {

    private func el(_ ref: Int, _ id: String, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: 1)
    }

    private let container = FTRect(x: 0, y: 0, width: 400, height: 700)
    private let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"), direction: "up", maxSwipes: 3)

    private func makeExecutor(_ driver: AppDriver) -> StepExecutor {
        StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
    }

    // MARK: アプリの不在(ドラッグが撃てなかった回)

    private func failingDragDriver() -> FakeAppDriver {
        let driver = FakeAppDriver(name: "primary", log: CallLog(),
                                   snapshotElements: [[el(1, "row_a", FTRect(x: 0, y: 100, width: 400, height: 50))]])
        driver.dragError = DriverError.badResponse(status: 500, body: "boom")
        return driver
    }

    func testFailedDragWithAppGoneStopsWithTheAbsence() async throws {
        let driver = failingDragDriver()
        let executor = makeExecutor(driver)
        executor.launchedBundleID = "com.example.app"
        executor.appAliveProbe = { _ in false }
        var phase = StepExecutor.PhaseAccumulator()

        let found = try await executor.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 4, phase: &phase)

        XCTAssertNil(found)
        guard case .appGone(let text)? = executor.reverseSweepStop else { return XCTFail("不在が残っていない: \(String(describing: executor.reverseSweepStop))") }
        XCTAssertTrue(text.contains("is not running"), text)
        XCTAssertTrue(text.contains("com.example.app"), text)
        XCTAssertLessThanOrEqual(driver.dragCalls.count, 1, "失敗したドラッグを撃ち直した")

        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 2)
        executor.adoptReverseSweepStop(into: &result)
        XCTAssertEqual(result.appGone, text)
        XCTAssertTrue(executor.searchReportedAppGoneThisStep)
        XCTAssertEqual(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8), text)
    }

    func testFailedDragWithAppAliveOrUnknownKeepsTheOldBehaviour() async throws {
        for answer: Bool? in [true, nil] {
            let driver = failingDragDriver()
            let executor = makeExecutor(driver)
            executor.launchedBundleID = "com.example.app"
            executor.appAliveProbe = { _ in answer }
            var phase = StepExecutor.PhaseAccumulator()

            let found = try await executor.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 4, phase: &phase)

            XCTAssertNil(found)
            XCTAssertNil(executor.reverseSweepStop, "生きている・分からないのにアプリが居ないと言った(answer: \(String(describing: answer)))")
        }
    }

    func testNoProbeOrNotLaunchedSaysNothing() async throws {
        let withoutProbe = makeExecutor(failingDragDriver())
        withoutProbe.launchedBundleID = "com.example.app"
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await withoutProbe.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 2, phase: &phase)
        XCTAssertNil(withoutProbe.reverseSweepStop)

        let notLaunched = makeExecutor(failingDragDriver())
        notLaunched.appAliveProbe = { _ in false }
        _ = try await notLaunched.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 2, phase: &phase)
        XCTAssertNil(notLaunched.reverseSweepStop, "起こしていない(このシナリオが止めた後等)アプリの不在は言わない")
    }

    // MARK: 覆いの閉じ(ドラッグは撃てた回)

    private let scrim = FTRect(x: 0, y: 0, width: 400, height: 800)
    private let targetFrame = FTRect(x: 100, y: 300, width: 200, height: 50)

    /// 送った本数(ドラッグ)で木が進む偽ドライバ。0 本目 = ドラッグ前、1 本目以降 = ドラッグ後
    private func sweepDriver(afterDrag: [ElementInfo], beforeDrag: [ElementInfo]) -> FakeAppDriver {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [beforeDrag, afterDrag])
        driver.advancesOnSends = true
        return driver
    }

    func testDragThatClosesTheCoverStopsTheSweepAndSaysSo() async throws {
        let target = el(2, "row_target", targetFrame)
        // 画面いっぱいの覆いはシートの暗幕として先に止まる(`SheetScrim.unmarkedScrimClosed`)ので、ダイアログの大きさにする
        let dialog = FTRect(x: 20, y: 200, width: 360, height: 300)
        let driver = sweepDriver(afterDrag: [target], beforeDrag: [el(1, "dialog", dialog), target])
        let executor = makeExecutor(driver)
        var phase = StepExecutor.PhaseAccumulator()

        let found = try await executor.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 5, phase: &phase)

        XCTAssertNil(found, "覆いが閉じて現れた対象を拾い直したにした")
        guard case .coverClosed(let stopped)? = executor.reverseSweepStop else { return XCTFail("閉じた事実が残っていない") }
        XCTAssertTrue(stopped.swipeClosedCover)
        XCTAssertTrue(stopped.immediateRefusal?.contains("closed a dialog or sheet") == true, stopped.immediateRefusal ?? "nil")
        XCTAssertEqual(driver.dragCalls.count, 1, "閉じた後もドラッグを続けた")

        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3)
        executor.adoptReverseSweepStop(into: &result)
        XCTAssertEqual(result.immediateRefusal, stopped.immediateRefusal)
        XCTAssertTrue(result.swipeClosedCover)
        XCTAssertFalse(result.found)
    }

    /// 対照: 覆いが残っていれば止めない(閉じた判定の誤発火を見る)
    func testCoverThatStaysDoesNotStopTheSweep() async throws {
        let target = el(2, "row_target", targetFrame)
        let both = [el(1, "scrim", scrim), target]
        let driver = sweepDriver(afterDrag: both, beforeDrag: both)
        let executor = makeExecutor(driver)
        var phase = StepExecutor.PhaseAccumulator()

        _ = try await executor.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 5, phase: &phase)

        XCTAssertNil(executor.reverseSweepStop)
    }

    // MARK: 払っている容器が消えた(背面を木から外すシート = 覆いの控えも対象の手前の判定も掛からない形)

    private func scrollArea(_ ref: Int, _ frame: FTRect) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: frame, depth: 1)
        e.scrollable = true
        return e
    }

    func testDragThatRemovesTheSweptContainerStopsTheSweep() async throws {
        let rows = [el(2, "row_sheet_01", FTRect(x: 0, y: 100, width: 400, height: 80))]
        let driver = sweepDriver(afterDrag: [el(9, "btn_open_sheet", FTRect(x: 0, y: 20, width: 200, height: 60))],
                                 beforeDrag: [scrollArea(1, container)] + rows)
        let executor = makeExecutor(driver)
        var phase = StepExecutor.PhaseAccumulator()

        let found = try await executor.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 5, phase: &phase)

        XCTAssertNil(found)
        guard case .coverClosed(let stopped)? = executor.reverseSweepStop else { return XCTFail("容器が消えた事実が残っていない") }
        XCTAssertTrue(stopped.modalStopped)
        XCTAssertTrue(stopped.immediateRefusal?.contains("was no longer in the tree") == true, stopped.immediateRefusal ?? "nil")
        XCTAssertEqual(driver.dragCalls.count, 1, "容器が消えた後もドラッグを続けた")
    }

    /// 対照と境界: 容器が残って中身だけ動いた・上のバーの伸縮で枠が少し動いたなら止めない。閉じた・半分以下に畳まれたなら止める
    func testSweptContainerGoneSeparatesClosedSheetsFromMovingBars() {
        func gone(_ before: [ElementInfo], _ after: [ElementInfo]) -> Bool {
            ScrollRecoveryGeometry.sweptContainerGone(container: container, before: before, after: after, vertical: true)
        }
        let row = el(2, "row_a", FTRect(x: 0, y: 100, width: 400, height: 80))
        // id の無い容器(CMP の ModalBottomSheet の一覧)
        XCTAssertFalse(gone([scrollArea(1, container), row], [scrollArea(1, container)]), "同じ枠で残った")
        var barOpened = container; barOpened.y += 120; barOpened.height -= 120
        XCTAssertFalse(gone([scrollArea(1, container)], [scrollArea(1, barOpened)]), "上のバーが開いて一覧が下がっただけ")
        XCTAssertTrue(gone([scrollArea(1, container)], [el(9, "btn_open_sheet", FTRect(x: 0, y: 20, width: 200, height: 60))]), "一覧ごと消えた")
        // id のある容器(E2EY-CMP の #list_queue)
        var listed = scrollArea(1, container); listed.identifier = "list_queue"
        var shrunk = listed; shrunk.frame.y += 120; shrunk.frame.height -= 120
        XCTAssertFalse(gone([listed], [shrunk]), "バーの伸縮で長さが少し変わっただけ")
        var halved = listed; halved.frame.y += 400; halved.frame.height = 300
        XCTAssertTrue(gone([listed], [halved]), "半分以下に畳まれた")
        XCTAssertTrue(gone([listed], []), "同じ id の容器が消えた")
        // 前の読みに同じ枠の要素が無い・scrollable でない同じ枠の要素は容器と数えない = 言わない
        XCTAssertFalse(gone([row], []))
        var plain = scrollArea(1, container); plain.scrollable = nil
        XCTAssertFalse(gone([plain], []))
    }

    func testStopIsClearedAtTheStartOfTheNextSweep() async throws {
        let executor = makeExecutor(failingDragDriver())
        executor.reverseSweepStop = .appGone("stale")
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await executor.reverseSweep(step: step, container: container, searching: .up, start: nil, maxDrags: 2, phase: &phase)
        XCTAssertNil(executor.reverseSweepStop)
    }
}
