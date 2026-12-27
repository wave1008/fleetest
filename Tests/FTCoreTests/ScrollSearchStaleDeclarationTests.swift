// Web の頁は送った後も端の申告を更新しないことがある(Android の Chrome)。離れるのを見た画面のままなら申告を信じない(`DeclaredEdgeDeparture`)

import XCTest
@testable import FTCore

/// 申告は常に「上へは動かせない」の Web の頁。`offset` は行の位置(指を上へ = 下へ進む)
private final class StaleDeclarationDriver: AppDriver {
    private let containerType: String
    private(set) var swipes = 0
    private var offset = 0
    /// 送っても行が動かず、見出しの文字だけが変わる
    private let onlyTextChanges: Bool
    /// 画面全体を覆うキーボードが出ていて、閉じると行が組み直される(送りは何も動かさない)
    private var keyboardUp: Bool
    private var relayout = 0.0
    /// 非 nil = 送った回数ごとの位置(行って戻る一覧)
    private let script: [Int]?
    init(containerType: String = "webView", onlyTextChanges: Bool = false, keyboardUp: Bool = false, script: [Int]? = nil) {
        self.keyboardUp = keyboardUp
        self.script = script
        self.containerType = containerType
        self.onlyTextChanges = onlyTextChanges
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
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { move(direction) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { move(direction) }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws { move(toY < fromY ? .up : .down) }
    private func move(_ direction: FTSwipeDirection) {
        swipes += 1
        if onlyTextChanges || relayout > 0 { return }
        if let script { offset = script[min(swipes, script.count) - 1]; return }
        if direction == .up { offset += 1 } else if direction == .down { offset = max(0, offset - 1) }
    }
    func hideKeyboard() async throws {
        keyboardUp = false
        relayout = 100
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: containerType, identifier: "page", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 0, y: 300, width: 1280, height: 2400), depth: 1,
                                    scrollable: true, scrollActions: ["forward", "down"])]
        if onlyTextChanges {
            elements.append(ElementInfo(ref: 2, type: "staticText", identifier: "echo", label: "n=\(swipes)", value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 0, y: 300, width: 1280, height: 60), depth: 2))
        }
        for row in 0..<4 {
            elements.append(ElementInfo(ref: 10 + row, type: "staticText", identifier: nil, label: "品\(offset + row)", value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: 20, y: 400 + relayout + Double(row) * 300, width: 300, height: 56), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2800),
                                elements: elements, truncatedCount: 0, keyboardShown: keyboardUp,
                                keyboardFrame: keyboardUp ? FTRect(x: 0, y: 10, width: 1280, height: 2790) : nil)
    }
}

final class ScrollSearchStaleDeclarationTests: XCTestCase {
    private func executor(_ driver: StaleDeclarationDriver) -> StepExecutor {
        StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
    }
    private let down = FlowStep(action: "scroll", direction: "up", maxSwipes: 2)
    private let toTop = FlowStep(action: "scrollToEdge", direction: "down", maxSwipes: 6)
    private let absentAbove = FlowStep(assert: "notExists", locator: FlowLocator(label: "品0"), direction: "down", timeout: 0, maxSwipes: 4)

    private func note(_ outcome: StepOutcome) -> String {
        guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); return "" }
        return outcome.driverFallback ?? ""
    }

    func testScrollToTopSaysTheReportIsStaleAndSendsNothing() async {
        let driver = StaleDeclarationDriver()
        let executor = executor(driver)
        _ = await executor.execute(down)
        let outcome = await executor.execute(toTop)
        XCTAssertEqual(driver.swipes, 2, "本当の端の外へ払うと頁が再読み込みされうる = 足さない")
        XCTAssertTrue(note(outcome).contains("stale report"), "\(outcome)")
        XCTAssertFalse(note(outcome).contains("took the edge from the scroll declaration alone"), note(outcome))
    }

    func testAbsenceAboveIsNotPassedOnAStaleReport() async {
        let driver = StaleDeclarationDriver()
        let executor = executor(driver)
        _ = await executor.execute(down)
        let outcome = await executor.execute(absentAbove)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("what is above was not searched"), message)
        XCTAssertEqual(driver.swipes, 2)
    }

    /// 探す手(tap・scrollTo)は申告を信じず払って探す(上に在る行へ届く)
    func testASearchForAnElementSwipesInsteadOfTrustingTheStaleReport() async {
        let driver = StaleDeclarationDriver()
        let executor = executor(driver)
        _ = await executor.execute(down)
        let outcome = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(label: "品0"), direction: "down", maxSwipes: 4))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThan(driver.swipes, 2)
    }

    /// 戻る途中の1本では「上端かもしれない」にしない。動かなくなるまで戻れば緑になる道がある
    func testScrollingPartWayBackKeepsTheReportStaleUntilTheRealTop() async {
        let driver = StaleDeclarationDriver()
        let executor = executor(driver)
        _ = await executor.execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 3))
        let oneUp = FlowStep(action: "scroll", direction: "down", maxSwipes: 1)
        _ = await executor.execute(oneUp)
        let stillBelow = await executor.execute(absentAbove)
        guard case .failed = stillBelow.status else { return XCTFail("\(stillBelow.status)") }
        let backAtFalseTop = await executor.execute(toTop)
        XCTAssertTrue(note(backAtFalseTop).contains("stale report"), note(backAtFalseTop))
        _ = await executor.execute(oneUp)
        _ = await executor.execute(oneUp)
        let outcome = await executor.execute(toTop)
        XCTAssertFalse(note(outcome).contains("stale report"), note(outcome))
    }

    func testATextChangeWithoutMovementIsNotADeparture() async {
        let driver = StaleDeclarationDriver(onlyTextChanges: true)
        let executor = executor(driver)
        _ = await executor.execute(down)
        let outcome = await executor.execute(toTop)
        XCTAssertFalse(note(outcome).contains("stale report"), note(outcome))
    }

    /// 送りの前にキーボードを閉じた組み直しは、送って離れたことにしない
    func testARelayoutFromClosingTheKeyboardIsNotADeparture() async {
        let driver = StaleDeclarationDriver(keyboardUp: true)
        let executor = executor(driver)
        _ = await executor.execute(down)
        let outcome = await executor.execute(toTop)
        XCTAssertFalse(note(outcome).contains("stale report"), note(outcome))
    }

    /// 端まで送る手は送りごとに控える(始めと終わりが同じ並びでも、途中で離れたことが残る)
    func testSendingToAnEdgeRecordsEverySwipe() async {
        let driver = StaleDeclarationDriver(script: [1, 2, 0, 0, 0, 0, 0, 0])
        let executor = executor(driver)
        _ = await executor.execute(FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 6))
        let sent = driver.swipes
        let outcome = await executor.execute(toTop)
        XCTAssertEqual(driver.swipes, sent)
        XCTAssertTrue(note(outcome).contains("stale report"), "\(outcome)")
    }

    func testWithoutADepartureTheReportIsTrusted() async {
        let driver = StaleDeclarationDriver()
        let executor = executor(driver)
        let outcome = await executor.execute(toTop)
        XCTAssertFalse(note(outcome).contains("stale report"), note(outcome))
        let absent = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(label: "無い"), direction: "down",
                                                     timeout: 0, maxSwipes: 4))
        guard case .passed = absent.status else { return XCTFail("\(absent.status)") }
        XCTAssertEqual(driver.swipes, 0)
    }

    func testComingBackToTheTopIsTrusted() async {
        let driver = StaleDeclarationDriver()
        let executor = executor(driver)
        _ = await executor.execute(down)
        _ = await executor.execute(FlowStep(action: "scroll", direction: "down", maxSwipes: 2))
        let outcome = await executor.execute(toTop)
        XCTAssertFalse(note(outcome).contains("stale report"), note(outcome))
    }

    func testNativeContainerIsNotSecondGuessed() async {
        let driver = StaleDeclarationDriver(containerType: "scrollView")
        let executor = executor(driver)
        _ = await executor.execute(down)
        let outcome = await executor.execute(toTop)
        XCTAssertFalse(note(outcome).contains("stale report"), note(outcome))
    }

    /// `swipe` / `flick` で離れた後の「上に無い」も、古い上端の申告で緑にしない
    func testAbsenceAboveAfterASwipeOrFlickIsNotPassedOnAStaleReport() async {
        for step in [FlowStep(action: "swipe", direction: "up"), FlowStep(action: "flick", direction: "bottomToTop")] {
            let driver = StaleDeclarationDriver()
            let executor = executor(driver)
            guard case .passed = await executor.execute(step).status else { XCTFail("\(step.action ?? "")"); continue }
            guard driver.swipes == 1 else { XCTFail("\(step.action ?? ""): \(driver.swipes)"); continue }
            guard case .failed(let message) = await executor.execute(absentAbove).status else { XCTFail("\(step.action ?? "")"); continue }
            XCTAssertTrue(message.contains("what is above was not searched"), message)
        }
    }

    func testDepartureBySearchIsSeenToo() async {
        let driver = StaleDeclarationDriver()
        let executor = executor(driver)
        _ = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(label: "無い"), direction: "up", maxSwipes: 2))
        let sent = driver.swipes
        let outcome = await executor.execute(toTop)
        XCTAssertEqual(driver.swipes, sent)
        XCTAssertTrue(note(outcome).contains("stale report"), "\(outcome)")
    }
}

/// 控えそのものの規則(最初に離れた画面へ戻る・動かない)
extension ScrollSearchStaleDeclarationTests {
    private func page(_ offset: Int, height: Double = 2400, rows: Int = 4, shift: Double = 0) -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 0, y: 300, width: 1280, height: height), depth: 1,
                                    scrollable: true, scrollActions: ["forward", "down"])]
        for row in 0..<rows {
            elements.append(ElementInfo(ref: 10 + row, type: "staticText", identifier: nil, label: "品\(offset + row)", value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: 20, y: 400 + shift + Double(row) * 300, width: 300, height: 56), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2800),
                                elements: elements, truncatedCount: 0)
    }

    private func stale(_ departure: DeclaredEdgeDeparture, at offset: Int) -> Bool {
        departure.contradicts(step: FlowStep(action: "scroll", direction: "up"), in: page(offset), finger: .down)
    }

    private func departure(_ sends: [(Int, Int, FTSwipeDirection)]) -> DeclaredEdgeDeparture {
        var departure = DeclaredEdgeDeparture()
        for (from, to, finger) in sends {
            departure.record(step: FlowStep(action: "scroll", direction: "up"), before: page(from), after: page(to), finger: finger)
        }
        return departure
    }

    func testAMismatchIsReportedOnlyWhenTheRecordExistsAndDiffers() {
        let step = FlowStep(action: "scroll", direction: "up")
        XCTAssertNil(departure([]).mismatch(step: step, in: page(9), finger: .down), "控えが無い")
        XCTAssertNil(departure([(0, 9, .up)]).mismatch(step: step, in: page(9), finger: .down), "一致")
        XCTAssertNotNil(departure([(0, 9, .up)]).mismatch(step: step, in: page(5), finger: .down), "食い違い")
    }

    /// 送りの直後にツールバーが縮むと、控えの後で枠が下へ伸びて行が増える。控えた行が同じ高さに在れば同じ画面(Chrome で 2/12 の誤った赤)
    func testAContainerThatGrewWithTheSameRowsInPlaceStillContradicts() {
        let step = FlowStep(action: "scroll", direction: "up")
        var departure = DeclaredEdgeDeparture()
        departure.record(step: step, before: page(0, height: 1500), after: page(9, height: 1500), finger: .up)
        XCTAssertTrue(departure.contradicts(step: step, in: page(9, height: 1900, rows: 6), finger: .down))
        XCTAssertFalse(departure.contradicts(step: step, in: page(9, height: 1900, rows: 6, shift: 40), finger: .down), "行がずれた = 送られた")
        XCTAssertFalse(departure.contradicts(step: step, in: page(0, height: 1900, rows: 6), finger: .down), "先頭の画面")
        XCTAssertFalse(departure.contradicts(step: step, in: page(9, height: 1500, rows: 6), finger: .down), "枠が同じなら完全一致だけ")
    }

    /// 控えの後に枠が伸びた画面から途中まで戻っても、控えは今の画面へ移る(移らないと古い「上端」の申告を信じて緑になる)
    func testTheRecordFollowsAPartialReturnAfterTheContainerGrew() {
        let step = FlowStep(action: "scroll", direction: "up")
        var departure = DeclaredEdgeDeparture()
        departure.record(step: step, before: page(0, height: 1500), after: page(9, height: 1500), finger: .up)
        departure.record(step: step, before: page(9, height: 1900, rows: 6), after: page(5, height: 1900, rows: 6), finger: .down)
        XCTAssertTrue(departure.contradicts(step: step, in: page(5, height: 1900, rows: 6), finger: .down))
        departure.record(step: step, before: page(5, height: 1900, rows: 6), after: page(0, height: 1900, rows: 6), finger: .down)
        XCTAssertFalse(departure.contradicts(step: step, in: page(0, height: 1900, rows: 6), finger: .down), "最初の画面へ戻った")
    }

    /// 伸びた後の続きの送りは、戻り先(本当の先頭)を取り直さない
    func testGrowingDoesNotReplaceTheOrigin() {
        let step = FlowStep(action: "scroll", direction: "up")
        var departure = DeclaredEdgeDeparture()
        departure.record(step: step, before: page(0, height: 1500), after: page(9, height: 1500), finger: .up)
        departure.record(step: step, before: page(9, height: 1900, rows: 6), after: page(18, height: 1900, rows: 6), finger: .up)
        departure.record(step: step, before: page(18, height: 1900, rows: 6), after: page(9, height: 1900, rows: 6), finger: .down)
        XCTAssertTrue(departure.contradicts(step: step, in: page(9, height: 1900, rows: 6), finger: .down), "途中の画面を先頭と取り違えた")
    }

    /// 伸びた枠に同じ名前の行が増えても同じ画面
    func testARepeatedNameEnteringTheGrownContainerIsStillTheSameScreen() {
        let step = FlowStep(action: "scroll", direction: "up")
        var departure = DeclaredEdgeDeparture()
        departure.record(step: step, before: page(0, height: 1500), after: page(9, height: 1500), finger: .up)
        let grown = page(9, height: 1900, rows: 5)
        var elements = grown.elements
        elements.append(ElementInfo(ref: 30, type: "staticText", identifier: nil, label: "品9", value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 20, y: 1900, width: 300, height: 56), depth: 2))
        let repeated = SnapshotResponse(sessionBundleID: nil, screen: grown.screen, elements: elements, truncatedCount: 0)
        XCTAssertTrue(departure.contradicts(step: step, in: repeated, finger: .down))
    }

    func testReturningToTheFirstScreenRemovesTheRecord() {
        XCTAssertTrue(stale(departure([(0, 9, .up)]), at: 9))
        XCTAssertTrue(stale(departure([(0, 9, .up), (9, 5, .down)]), at: 5))
        XCTAssertFalse(stale(departure([(0, 9, .up), (9, 5, .down), (5, 0, .down)]), at: 0))
    }

    /// 控えが残ったまま別の頁で離れたら、戻り先はその頁
    func testAnotherPageTakesItsOwnOrigin() {
        XCTAssertFalse(stale(departure([(0, 9, .up), (100, 109, .up), (109, 100, .down)]), at: 100))
    }

    /// 固定ヘッダ(動かない共通の要素)の下の行がそっくり入れ替わったら送れている。文字の書き換えは送りに数えない
    func testRowsReplacedUnderAFixedHeaderCountAsMovement() {
        func headed(_ labels: [String], shift: Double) -> SnapshotResponse {
            var base = page(0)
            let header = ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "見出し", value: nil, placeholder: nil,
                                     enabled: true, frame: FTRect(x: 0, y: 320, width: 300, height: 56), depth: 2)
            let rows = labels.enumerated().map { index, label in
                ElementInfo(ref: 10 + index, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: 20, y: 500 + shift + Double(index) * 300, width: 300, height: 56), depth: 2)
            }
            base = SnapshotResponse(sessionBundleID: nil, screen: base.screen, elements: [base.elements[0], header] + rows,
                                    truncatedCount: 0)
            return base
        }
        func recorded(_ after: SnapshotResponse) -> Bool {
            var departure = DeclaredEdgeDeparture()
            let step = FlowStep(action: "scroll", direction: "up")
            departure.record(step: step, before: headed(["a", "b", "c"], shift: 0), after: after, finger: .up)
            return departure.contradicts(step: step, in: after, finger: .down)
        }
        XCTAssertTrue(recorded(headed(["d", "e", "f"], shift: 40)))
        XCTAssertFalse(recorded(headed(["a2", "b2", "c"], shift: 0)))
    }

    func testASwipeThatDoesNotMoveRemovesTheRecord() {
        XCTAssertFalse(stale(departure([(3, 9, .up), (9, 9, .down)]), at: 9))
    }

    /// 控えの画面からでない送り(中身が変わった後)では付け替えない
    func testASendFromAnotherScreenDoesNotCarryTheRecordOver() {
        XCTAssertFalse(stale(departure([(0, 9, .up), (20, 15, .down)]), at: 15))
    }
}
