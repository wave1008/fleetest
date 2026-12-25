// 名指しの scrollFrame に払いを置ける幅が無いとき、画面全体を払わずに失敗で止める(DR-386)。
// 観測: Pixel Tablet の半開きのシートで一覧の見えている高さが 16px しかなく、画面全体の払いがシートを閉じた

import XCTest
@testable import FTCore

final class ScrollFrameNoRoomTests: XCTestCase {
    /// 画面 400x800 の下端に 6pt だけ見えている一覧
    private let sliver = FTRect(x: 0, y: 794, width: 400, height: 300)
    private let roomy = FTRect(x: 0, y: 200, width: 400, height: 500)

    private func list(_ frame: FTRect) -> [ElementInfo] {
        [ElementInfo(ref: 1, type: "collectionView", identifier: "rows", label: nil, value: nil, placeholder: nil,
                     enabled: true, frame: frame, depth: 1, scrollable: true)]
    }

    private func make(_ elements: [ElementInfo], android: Bool = true) -> (StepExecutor, FakeAppDriver) {
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [elements])
        return (StepExecutor(driver: driver, releasesScrollTouch: false, isAndroid: android, tunables: RunTunables(), uiFramework: .uikit),
                driver)
    }

    private func message(_ outcome: StepOutcome, file: StaticString = #filePath, line: UInt = #line) -> String {
        guard case .failed(let text) = outcome.status else {
            XCTFail("失敗していない: \(outcome.status)", file: file, line: line)
            return ""
        }
        return text
    }

    private var steps: [(String, FlowStep)] {
        let target = FlowLocator(id: "missing")
        return [("scroll", FlowStep(action: "scroll", direction: "up", maxSwipes: 2)),
                ("scrollToEdge", FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 3)),
                ("scrollTo", FlowStep(action: "scrollTo", locator: target, direction: "up", timeout: 0, maxSwipes: 2)),
                ("flick", FlowStep(action: "flick", direction: FlickKind.bottomToTop.rawValue, maxSwipes: 1)),
                ("notExist", FlowStep(assert: "notExists", locator: target, direction: "up", timeout: 0, maxSwipes: 2))]
    }

    func testNamedFrameWithoutRoomFailsWithoutSendingAnything() async {
        for (name, base) in steps {
            for byRect in [false, true] {
                var step = base
                if byRect { step.scrollFrameRect = sliver } else { step.scrollFrame = FlowLocator(id: "rows") }
                let (executor, driver) = make(list(sliver))
                let text = message(await executor.execute(step))
                XCTAssertTrue(text.contains("has no room to swipe in"), "\(name): \(text)")
                XCTAssertTrue(text.contains("only 400x6 of it can be touched"), "\(name): \(text)")
                XCTAssertEqual(text.contains("scrollFrame \"#rows\""), !byRect, "\(name): \(text)")
                XCTAssertFalse(text.contains("MarginRatio"), "書いていない余白を直せと言っている: \(text)")
                XCTAssertEqual(driver.swipeDirections.count, 0, name)
                XCTAssertEqual(driver.dragCalls.count, 0, name)
            }
        }
    }

    /// 余白の比で潰した回は、余白を下げる対処も挙げる
    func testMarginsThatUseUpTheFrameAreNamedInTheRemedy() async {
        let (executor, _) = make(list(FTRect(x: 0, y: 300, width: 400, height: 60)))
        var step = FlowStep(action: "scroll", direction: "up", maxSwipes: 1, scrollFrame: FlowLocator(id: "rows"))
        step.startMarginRatio = 0.45
        step.endMarginRatio = 0.45
        let text = message(await executor.execute(step))
        XCTAssertTrue(text.contains("or lower startMarginRatio / endMarginRatio"), text)
    }

    /// 対照: 枠を書かない払いと、余地のある枠は従来どおり送る
    func testUnframedAndRoomyFramesStillSwipe() async {
        for frame in [nil, FlowLocator(id: "rows")] {
            let (executor, driver) = make(list(frame == nil ? sliver : roomy))
            let outcome = await executor.execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 1, scrollFrame: frame))
            XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
            XCTAssertEqual(driver.swipeDirections.count, 1)
        }
    }

    /// ツールが内部で借りた枠(書き手は名指していない)は止めない
    func testBorrowedFrameIsNotStopped() {
        let (executor, _) = make(list(sliver))
        executor.namedScrollFrameThisStep = NamedScrollFrame(FlowStep(action: "scrollTo", direction: "up"))
        var borrowed = FlowStep(action: "scrollTo", direction: "up")
        borrowed.scrollFrameRect = sliver
        XCTAssertNil(executor.scrollPath(step: borrowed, intent: .search, in: snapshot(sliver)))
        XCTAssertNil(executor.scrollFrameNoRoomThisStep)
        XCTAssertTrue(executor.pendingScrollFrameNote?.contains("the whole screen was swiped") == true)
    }

    /// 探索の自己補正で刻みを縮めたせいで作れない回は、縮めない刻みで払う(自分の縮小で失敗にしない)
    func testShrunkSpanFallsBackToTheFullSpan() {
        let low = FTRect(x: 0, y: 300, width: 400, height: 40)
        let (executor, _) = make(list(low))
        let step = FlowStep(action: "scrollTo", direction: "up", scrollFrame: FlowLocator(id: "rows"))
        executor.namedScrollFrameThisStep = NamedScrollFrame(step)
        let full = executor.scrollPath(step: step, intent: .search, in: snapshot(low))
        XCTAssertNotNil(full)
        executor.spanScale = 0.1
        XCTAssertEqual(executor.scrollPath(step: step, intent: .search, in: snapshot(low)), full)
        XCTAssertNil(executor.scrollFrameNoRoomThisStep)
        XCTAssertEqual(executor.spanScale, 0.1)
    }

    /// キーボードが枠を隠している回は、閉じてから枠の中を払う
    func testKeyboardCoveringTheFrameIsClosedAndTheFrameIsSwiped() async throws {
        let behind = FTRect(x: 0, y: 520, width: 400, height: 240)
        let (executor, driver) = make(list(behind))
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        driver.afterHideKeyboard = { driver.keyboardFrame = nil }
        let outcome = await executor.execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        let path = try XCTUnwrap(driver.swipePaths.last ?? nil)
        XCTAssertTrue(behind.containsClosed(x: path.fromX, y: path.fromY), "\(path)")
        XCTAssertTrue(outcome.driverFallback?.contains("left no room to swipe inside the scrollFrame") == true, "\(outcome.driverFallback ?? "")")
    }

    /// 閉じられなければ、その事実を添えて失敗で止める
    func testKeyboardThatStaysFailsAndSaysSo() async {
        let (executor, driver) = make(list(FTRect(x: 0, y: 520, width: 400, height: 240)))
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        let text = message(await executor.execute(FlowStep(action: "scroll", direction: "up", timeout: 0.2, maxSwipes: 1,
                                                           scrollFrame: FlowLocator(id: "rows"))))
        XCTAssertTrue(text.contains("none of it can be touched, and the soft keyboard on screen could not be closed"), text)
        XCTAssertEqual(driver.swipeDirections.count, 0)
    }

    /// 閉じて見えた対象を、払う前に見つける(閉じた直後に払うと通り過ぎ、notExist が緑になる)
    func testSearchLooksAgainAfterClosingTheKeyboardBeforeSwiping() async {
        let behind = FTRect(x: 0, y: 520, width: 400, height: 240)
        let row = ElementInfo(ref: 2, type: "staticText", identifier: "row", label: "行", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 540, width: 400, height: 44), depth: 2)
        let (executor, driver) = make(list(behind) + [row])
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        driver.afterHideKeyboard = { driver.keyboardFrame = nil }
        let outcome = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "row"), direction: "up", timeout: 0,
                                                      maxSwipes: 2, scrollFrame: FlowLocator(id: "rows")))
        XCTAssertFalse(outcome.status.isSuccess, "見えている行があるのに緑: \(outcome.status)")
        XCTAssertEqual(driver.swipeDirections.count, 0)
    }

    /// 矩形で渡った枠も、閉じて広がった同じ一覧の枠で払う
    func testRectFrameFollowsTheListAfterTheKeyboardCloses() async throws {
        let squeezed = FTRect(x: 0, y: 490, width: 400, height: 10), grown = FTRect(x: 0, y: 290, width: 400, height: 500)
        for action in ["scroll", "scrollTo"] {
            let (executor, driver) = make(list(squeezed))
            driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
            driver.afterHideKeyboard = { [self] in driver.keyboardFrame = nil; driver.snapshotElements = [list(grown)] }
            let outcome = await executor.execute(FlowStep(action: action, locator: action == "scrollTo" ? FlowLocator(id: "missing") : nil,
                                                direction: "up", timeout: 0.2, maxSwipes: 1, scrollFrameRect: squeezed))
            let path = try XCTUnwrap(driver.swipePaths.first ?? nil, "\(action): \(outcome.status)")
            XCTAssertEqual(path.region, grown, action)
        }
    }

    /// 枠が画面の外なら、出ているキーボードは閉じない(閉じても見えない)
    func testOffscreenFrameLeavesTheKeyboardAlone() async {
        let (executor, driver) = make(list(FTRect(x: 0, y: 900, width: 400, height: 100)))
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        _ = message(await executor.execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 1, scrollFrame: FlowLocator(id: "rows"))))
        XCTAssertFalse(driver.log.entries.contains("p.hideKeyboard"), "\(driver.log.entries)")
    }

    /// 中心が画面の外にある枠でも、見えている部分に余地があれば中心からのフリックを作れる
    func testCentreFlickStartsInsideTheVisiblePart() throws {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let low = FTRect(x: 0, y: 500, width: 400, height: 800), right = FTRect(x: 300, y: 0, width: 300, height: 800)
        for (frame, kinds) in [(low, [FlickKind.centerToTop, .centerToBottom]), (right, [.centerToLeft, .centerToRight])] {
            for kind in kinds {
                let path = try XCTUnwrap(ScrollGeometry.flickPath(container: frame, viewport: screen, kind: kind, startMarginRatio: 0.2), "\(kind)")
                let area = try XCTUnwrap(ScrollFrameNoRoom.reachable(frame, in: screen))
                XCTAssertEqual(kind == .centerToTop || kind == .centerToBottom ? path.fromY : path.fromX,
                               kind == .centerToTop || kind == .centerToBottom ? area.centerY : area.centerX, "\(kind)")
            }
        }
    }

    private func snapshot(_ frame: FTRect) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: list(frame), truncatedCount: 0)
    }
}
