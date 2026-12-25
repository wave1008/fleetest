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

    /// 中心が見える部分の縁・縁のすぐ内側にあるときも、見える部分の中心から払う。枠が全部見えているときは Shirates の式のまま
    func testCentreFlickNearTheVisibleEdge() throws {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        for offset in [0.0, 5] {
            // 中心 = 画面の上端 + offset(見えている高さ 200 + offset)/ 左端も同じ
            let above = FTRect(x: 0, y: offset - 200, width: 400, height: 400), left = FTRect(x: offset - 200, y: 0, width: 400, height: 800)
            for kind in [FlickKind.centerToTop, .centerToBottom] {
                let path = try XCTUnwrap(ScrollGeometry.flickPath(container: above, viewport: screen, kind: kind, startMarginRatio: 0.2), "\(kind) \(offset)")
                XCTAssertEqual(path.fromY, (200 + offset) / 2, "\(kind) \(offset)")
            }
            for kind in [FlickKind.centerToLeft, .centerToRight] {
                let path = try XCTUnwrap(ScrollGeometry.flickPath(container: left, viewport: screen, kind: kind, startMarginRatio: 0.2), "\(kind) \(offset)")
                XCTAssertEqual(path.fromX, (200 + offset) / 2, "\(kind) \(offset)")
            }
        }
        // 縁から十分離れた中心は動かさない(見える部分は 0...260・中心 60)
        let partly = FTRect(x: 0, y: -140, width: 400, height: 400)
        XCTAssertEqual(ScrollGeometry.flickPath(container: partly, viewport: screen, kind: .centerToTop, startMarginRatio: 0.2)?.fromY, 60)
    }

    /// 借りた枠で払えない回は、払いの出口も止めずにブリッジ既定の払いを送る
    func testBorrowedFrameStillSendsTheSwipe() async throws {
        let (executor, driver) = make(list(sliver))
        executor.namedScrollFrameThisStep = nil
        var borrowed = FlowStep(action: "scrollTo", direction: "up")
        borrowed.scrollFrameRect = sliver
        let path = executor.scrollPath(step: borrowed, intent: .search, in: snapshot(sliver))
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await executor.swipeWithFallback(.up, intent: .search, path: path, guardingKeyboardIn: snapshot(sliver), step: borrowed, phase: &phase)
        XCTAssertEqual(driver.swipeDirections.count, 1)
    }

    /// 見切れた対象の寄せの払いがキーボードを閉じた回も、次の周は広がった枠で払う(古い枠に余地が無いと言って止めない)
    func testClipRecoveryKeepsTheReframedRect() async {
        let squeezed = FTRect(x: 0, y: 490, width: 400, height: 10), grown = FTRect(x: 0, y: 290, width: 400, height: 500)
        func row(_ y: Double, _ height: Double) -> ElementInfo {
            ElementInfo(ref: 2, type: "button", identifier: "row", label: "行", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 400, height: height), depth: 2)
        }
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [list(squeezed) + [row(497, 8)]])
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        driver.afterHideKeyboard = { [self] in driver.keyboardFrame = nil; driver.snapshotElements = [list(grown) + [row(770, 60)]] }
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .uikit)
        let outcome = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "row"), direction: "up", timeout: 0.2,
                                                      maxSwipes: 3, scrollFrameRect: squeezed))
        if case .failed(let text) = outcome.status { XCTAssertFalse(text.contains("no room to swipe in"), text) }
        XCTAssertGreaterThan(driver.swipePaths.count, 1)
        XCTAssertTrue(driver.swipePaths.allSatisfy { $0?.region == grown }, "\(driver.swipePaths)")
        XCTAssertEqual(driver.dragCalls.count, 0, "古い枠に余地が無いと読んでドラッグへ落ちた")
    }

    /// キーボードの裏の枠へのフリックは、閉じてから枠の中で払う。閉じられなければ止める(キーボードの面をなぞって緑にしない)
    func testFlickBehindTheKeyboard() async throws {
        let behind = FTRect(x: 0, y: 520, width: 400, height: 240)
        let step = FlowStep(action: "flick", direction: FlickKind.bottomToTop.rawValue, timeout: 0.2, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows"))
        let (stuck, stuckDriver) = make(list(behind))
        stuckDriver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        let text = message(await stuck.execute(step))
        XCTAssertTrue(text.contains("could not be closed") && text.contains("This flick was not sent"), text)
        XCTAssertEqual(stuckDriver.dragCalls.count, 0)

        let (executor, driver) = make(list(behind))
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        driver.afterHideKeyboard = { driver.keyboardFrame = nil }
        let outcome = await executor.execute(step)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertNil(driver.keyboardFrame)
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertTrue(behind.containsClosed(x: drag.fromX, y: drag.fromY), "\(drag)")
    }

    /// 枠の上の部分がキーボードの上に出ていれば、閉じずにそこで払う。枠を書かないフリックは従来の式のまま
    func testFlickUsesThePartAboveTheKeyboard() async throws {
        let keyboard = FTRect(x: 0, y: 500, width: 400, height: 300)
        for named in [true, false] {
            let (executor, driver) = make(list(roomy))
            driver.keyboardFrame = keyboard
            _ = await executor.execute(FlowStep(action: "flick", direction: FlickKind.bottomToTop.rawValue, maxSwipes: 1,
                                                scrollFrame: named ? FlowLocator(id: "rows") : nil))
            let drag = try XCTUnwrap(driver.dragCalls.first)
            XCTAssertEqual(drag.fromY < keyboard.y, named, "\(drag)")
            XCTAssertFalse(driver.log.entries.contains("p.hideKeyboard"))
        }
    }

    /// 始点がキーボードの外にあるフリックは、終点をキーボードの上端で切らない(切ると数 px のドラッグ = 行のタップになる)
    func testFlickStartingAboveTheKeyboardKeepsItsLength() async throws {
        let (executor, driver) = make(list(FTRect(x: 0, y: 190, width: 400, height: 600)))  // 中心 490・キーボードの上端 500
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        _ = await executor.execute(FlowStep(action: "flick", direction: FlickKind.centerToBottom.rawValue, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")))
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertEqual(drag.fromY, 490)
        XCTAssertGreaterThan(drag.toY - drag.fromY, 200)
    }

    /// 横のフリックの高さもキーボードの縁に置かず、見えている部分の中心を通す
    func testHorizontalFlickAvoidsTheKeyboardEdge() async throws {
        let (executor, driver) = make(list(FTRect(x: 0, y: 400, width: 400, height: 300)))
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        _ = await executor.execute(FlowStep(action: "flick", direction: FlickKind.rightToLeft.rawValue, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")))
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertEqual([drag.fromY, drag.toY], [450, 450])
    }

    /// Android のタッチの遊び(8dp)を越えないフリックは送らない(動かず行のタップになる)。iOS の pt には掛けない
    func testFlickShorterThanTheTouchSlopIsNotSent() async {
        for (android, sends) in [(true, 0), (false, 1)] {
            let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [list(FTRect(x: 0, y: 784, width: 400, height: 300))])
            driver.pointScaleValue = android ? 2.625 : 1
            let executor = StepExecutor(driver: driver, releasesScrollTouch: false, isAndroid: android, tunables: RunTunables(), uiFramework: .uikit)
            let outcome = await executor.execute(FlowStep(action: "flick", direction: FlickKind.bottomToTop.rawValue, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")))
            XCTAssertEqual(driver.dragCalls.count, sends, "\(outcome.status)")
            XCTAssertEqual(outcome.status.isSuccess, !android)
        }
    }

    /// 閉じたら枠ごと消えた回は、枠のあった座標を払わない
    func testFrameThatVanishesWithTheKeyboardStops() async {
        let behind = FTRect(x: 0, y: 520, width: 400, height: 240)
        for (name, base) in steps where name != "notExist" {
            for byRect in [false, true] {
                var step = base
                step.timeout = 0.2
                if byRect { step.scrollFrameRect = behind } else { step.scrollFrame = FlowLocator(id: "rows") }
                let (executor, driver) = make(list(behind))
                driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
                let other = ElementInfo(ref: 5, type: "other", identifier: "page", label: nil, value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 1)
                driver.afterHideKeyboard = { driver.keyboardFrame = nil; driver.snapshotElements = [[other]] }
                let text = message(await executor.execute(step))
                XCTAssertTrue(text.contains("the scrollFrame is no longer on the screen"), "\(name) \(byRect): \(text)")
                XCTAssertEqual(driver.dragCalls.count + driver.swipeDirections.count, 0, "\(name) \(byRect)")
            }
        }
    }

    /// 横向き(キーボードが画面の中心線をまたぐ)でも、裏に隠れた枠は閉じてから枠の中を払う。隣の一覧を払わない
    func testLandscapeKeyboardOverTheFrameIsClosed() async throws {
        let screen = FTRect(x: 0, y: 0, width: 800, height: 400), keyboard = FTRect(x: 0, y: 180, width: 800, height: 220)
        let behind = FTRect(x: 0, y: 200, width: 800, height: 180)
        var neighbour = list(FTRect(x: 0, y: 50, width: 800, height: 130))[0]
        neighbour.ref = 7; neighbour.identifier = "neighbour"
        for action in ["scroll", "flick"] {
            for closes in [true, false] {
                let (executor, driver) = make(list(behind) + [neighbour])
                driver.screenOverride = screen
                driver.keyboardFrame = keyboard
                if closes { driver.afterHideKeyboard = { driver.keyboardFrame = nil } }
                let direction = action == "scroll" ? "up" : FlickKind.bottomToTop.rawValue
                let outcome = await executor.execute(FlowStep(action: action, direction: direction, timeout: 0.2, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")))
                XCTAssertEqual(outcome.status.isSuccess, closes, "\(action): \(outcome.status)")
                XCTAssertEqual(driver.dragCalls.count + driver.swipeDirections.count, closes ? 1 : 0, action)
                guard closes else { continue }
                let start = driver.dragCalls.first.map { ($0.fromX, $0.fromY) } ?? (driver.swipePaths.first ?? nil).map { ($0.fromX, $0.fromY) }
                let point = try XCTUnwrap(start, action)
                XCTAssertTrue(behind.containsClosed(x: point.0, y: point.1), "\(action): \(point)")
            }
        }
    }

    /// 閉じて全行が収まり scrollable の申告を失った一覧も、同じ一覧として枠を追う
    func testRectFrameFollowsAListThatNoLongerScrolls() {
        let grown = FTRect(x: 0, y: 100, width: 400, height: 500)
        var after = snapshot(grown), step = FlowStep(action: "scroll", direction: "up")
        after.elements[0].scrollable = nil
        step.scrollFrameRect = sliver
        XCTAssertEqual(NamedScrollFrame.reframed(step, before: snapshot(sliver), after: after).scrollFrameRect, grown)
        XCTAssertFalse(NamedScrollFrame.vanished(step, before: snapshot(sliver), after: after))
    }

    /// 1度も動かない探索がキーボードを閉じて探し直す回も、矩形の枠を広がった一覧へ替える
    func testRectFrameFollowsTheListWhenTheSearchStartsOver() async {
        let squeezed = FTRect(x: 0, y: 460, width: 400, height: 40), grown = FTRect(x: 0, y: 290, width: 400, height: 500)
        let (executor, driver) = make(list(squeezed))
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        var sentBefore = -1
        driver.afterHideKeyboard = { [self] in
            sentBefore = driver.swipePaths.count
            driver.keyboardFrame = nil; driver.snapshotElements = [list(grown)]
        }
        _ = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "up", timeout: 0.2,
                                            maxSwipes: 6, scrollFrameRect: squeezed))
        XCTAssertGreaterThan(sentBefore, 0, "閉じる前に払っていない = 救済の経路を通っていない")
        let later = driver.swipePaths.dropFirst(max(sentBefore, 0))
        XCTAssertFalse(later.isEmpty)
        XCTAssertTrue(later.allSatisfy { $0?.region == grown }, "\(later)")
    }

    /// 横向きで枠の一部だけがキーボードの上に出ている回: 上に十分出ていれば閉じずにその枠の中で払い(外側の一覧へ替えない)、
    /// 動かせる長さが無ければ閉じる。キーボードにかからない枠(上端のタブ列)は触らない
    func testLandscapeFramePartlyAboveTheKeyboard() async throws {
        let keyboard = FTRect(x: 0, y: 180, width: 800, height: 220)
        var neighbour = list(FTRect(x: 0, y: 0, width: 800, height: 400))[0]  // 画面の中心を含む大きい一覧
        neighbour.ref = 7; neighbour.identifier = "neighbour"
        for (frame, direction, hides) in [(FTRect(x: 0, y: 70, width: 800, height: 320), "up", false),
                                          (FTRect(x: 0, y: 156, width: 800, height: 240), "up", true),
                                          (FTRect(x: 0, y: 0, width: 800, height: 44), "left", false)] {
            let (executor, driver) = make(list(frame) + (frame.y > 60 ? [neighbour] : []))
            driver.screenOverride = FTRect(x: 0, y: 0, width: 800, height: 400)
            driver.keyboardFrame = keyboard
            driver.afterHideKeyboard = { driver.keyboardFrame = nil }
            let outcome = await executor.execute(FlowStep(action: "scroll", direction: direction, timeout: 0.2, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")))
            XCTAssertTrue(outcome.status.isSuccess, "\(frame): \(outcome.status)")
            XCTAssertEqual(driver.log.entries.contains("p.hideKeyboard"), hides, "\(frame)")
            let path = try XCTUnwrap(driver.swipePaths.first ?? nil, "\(frame)")
            XCTAssertTrue(frame.containsClosed(x: path.fromX, y: path.fromY), "\(frame): \(path)")
            XCTAssertTrue(frame.containsClosed(x: path.toX, y: path.toY), "\(frame): 別の一覧の軌跡 \(path)")
            if !hides { XCTAssertFalse(keyboard.containsClosed(x: path.fromX, y: path.fromY) || keyboard.containsClosed(x: path.toX, y: path.toY), "\(path)") }
        }
    }

    /// iOS の横向き: ナビゲーションバーの裏まで伸びる枠は、バーの下から払い始める(バーの上からでは中身が動かない)
    func testLandscapeFrameUnderTheNavigationBarStartsBelowTheBar() throws {
        let (executor, _) = make([], android: false)
        let bar = ElementInfo(ref: 3, type: "navigationBar", identifier: nil, label: nil, value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 20, width: 874, height: 58), depth: 1)
        let screen = FTRect(x: 0, y: 0, width: 874, height: 402)
        let tree = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: list(screen) + [bar], truncatedCount: 0,
                                    keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 178, width: 874, height: 224))
        let step = FlowStep(action: "scrollToEdge", direction: "down", scrollFrame: FlowLocator(id: "rows"))
        executor.namedScrollFrameThisStep = NamedScrollFrame(step)
        let path = try XCTUnwrap(executor.scrollPath(step: step, intent: .edge, in: tree))
        XCTAssertGreaterThan(path.fromY, 78)
        XCTAssertLessThan(path.toY, 178)
    }

    /// 裏に丸ごと隠れた枠の縁で対象が見切れている回も、寄せのドラッグでキーボードをなぞらず、閉じてから払う
    func testClipRecoveryNeverDragsOnTheKeyboard() async {
        for (screen, keyboard, behind) in [(FTRect(x: 0, y: 0, width: 800, height: 400), FTRect(x: 0, y: 180, width: 800, height: 220), FTRect(x: 0, y: 200, width: 800, height: 180)),
                                           (FTRect(x: 0, y: 0, width: 400, height: 800), FTRect(x: 0, y: 500, width: 400, height: 300), FTRect(x: 0, y: 520, width: 400, height: 240))] {
            let row = ElementInfo(ref: 2, type: "button", identifier: "row", label: "行", value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 0, y: behind.y + behind.height - 20, width: screen.width, height: 60), depth: 2)
            let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [list(behind) + [row]])
            driver.screenOverride = screen
            driver.keyboardFrame = keyboard
            var sentOnKeyboard = -1
            driver.afterHideKeyboard = { sentOnKeyboard = driver.dragCalls.count + driver.swipeDirections.count; driver.keyboardFrame = nil }
            let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .uikit)
            _ = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "row"), direction: "up", timeout: 0.2,
                                                maxSwipes: 3, scrollFrame: FlowLocator(id: "rows")))
            XCTAssertEqual(sentOnKeyboard, 0, "\(screen): キーボードを閉じる前に送った(-1 = 閉じていない)")
        }
    }

    /// 横向きで枠の上側だけが見えているフリックは、閉じずに見えている部分で払う
    func testLandscapeFlickUsesThePartAboveTheKeyboard() async throws {
        let (executor, driver) = make(list(FTRect(x: 0, y: 60, width: 800, height: 330)))
        driver.screenOverride = FTRect(x: 0, y: 0, width: 800, height: 400)
        driver.keyboardFrame = FTRect(x: 0, y: 180, width: 800, height: 220)
        driver.afterHideKeyboard = { driver.keyboardFrame = nil }
        _ = await executor.execute(FlowStep(action: "flick", direction: FlickKind.bottomToTop.rawValue, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")))
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertFalse(driver.log.entries.contains("p.hideKeyboard"))
        XCTAssertLessThan(drag.fromY, 180)
        XCTAssertGreaterThan(drag.fromY - drag.toY, 50)
    }

    /// 横向きの失敗文は、キーボードの下の部分を触れる広さに数えず、効かない余白の対処も挙げない
    func testLandscapeMessageCountsOnlyWhatIsAboveTheKeyboard() async {
        for (keyboardTop, room) in [(180.0, "only 800x24 of it can be touched"), (30, "none of it can be touched")] {
            let (executor, driver) = make(list(FTRect(x: 0, y: 156, width: 800, height: 240)))
            driver.screenOverride = FTRect(x: 0, y: 0, width: 800, height: 400)
            driver.keyboardFrame = FTRect(x: 0, y: keyboardTop, width: 800, height: 400 - keyboardTop)
            var step = FlowStep(action: "scroll", direction: "up", timeout: 0.2, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows"))
            step.startMarginRatio = 0.2
            let text = message(await executor.execute(step))
            XCTAssertTrue(text.contains(room), text)
            XCTAssertFalse(text.contains("MarginRatio"), text)
        }
    }

    /// 先頭の縁の寄せも、枠が裏に隠れている回は送らず、閉じた後の周で寄せる(送らないのに使い切ると、切れ端のまま見つかったになる)
    func testLeadingEdgeNudgeWaitsForTheKeyboardToClose() async {
        let row = ElementInfo(ref: 2, type: "button", identifier: "row", label: "行", value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: 745, width: 400, height: 15), depth: 2)
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [list(FTRect(x: 0, y: 520, width: 400, height: 240)) + [row]])
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        var before = -1
        driver.afterHideKeyboard = { before = driver.dragCalls.count + driver.swipeDirections.count; driver.keyboardFrame = nil }
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .uikit)
        _ = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "row"), direction: "up", timeout: 0.2,
                                            maxSwipes: 3, scrollFrame: FlowLocator(id: "rows")))
        XCTAssertEqual(before, 0, "キーボードの面へ送った(-1 = 閉じていない)")
        XCTAssertGreaterThan(driver.dragCalls.count, 0, "閉じた後に寄せていない")
    }

    /// 余白で潰れた回の失敗文も、横向きのキーボードの下を触れる広さに数えない
    func testLandscapeMessageWithCrushingMargins() async {
        let (executor, driver) = make(list(FTRect(x: 0, y: 200, width: 800, height: 60)))
        driver.screenOverride = FTRect(x: 0, y: 0, width: 800, height: 400)
        driver.keyboardFrame = FTRect(x: 0, y: 180, width: 800, height: 220)
        var step = FlowStep(action: "scroll", direction: "up", timeout: 0.2, maxSwipes: 1, scrollFrame: FlowLocator(id: "rows"))
        step.startMarginRatio = 0.45; step.endMarginRatio = 0.45
        let text = message(await executor.execute(step))
        XCTAssertTrue(text.contains("none of it can be touched") && text.contains("MarginRatio"), text)
    }

    /// 枠を書かない探索には、裏に隠れた領域の判定を掛けない
    func testBehindKeyboardIsOnlyForNamedFrames() {
        let (executor, _) = make([])
        let keyboard = FTRect(x: 0, y: 500, width: 400, height: 300), area = FTRect(x: 0, y: 520, width: 400, height: 240)
        var tree = snapshot(area)
        tree.keyboardFrame = keyboard; tree.keyboardShown = true
        XCTAssertFalse(executor.namedFrameIsBehindKeyboard(area, keyboard: keyboard, in: tree))
        executor.namedScrollFrameThisStep = NamedScrollFrame(FlowStep(action: "scrollTo", direction: "up", scrollFrame: FlowLocator(id: "rows")))
        XCTAssertTrue(executor.namedFrameIsBehindKeyboard(area, keyboard: keyboard, in: tree))
        XCTAssertFalse(executor.namedFrameIsBehindKeyboard(roomy, keyboard: keyboard, in: tree))
    }

    /// 閉じる前に同じ形の一覧が2つあったら、残った1つへ枠を替えない
    func testRectFrameIsNotMovedToAnotherList() {
        let first = FTRect(x: 0, y: 100, width: 400, height: 200), second = FTRect(x: 0, y: 400, width: 400, height: 100)
        var before = snapshot(second), step = FlowStep(action: "scroll", direction: "up")
        before.elements += list(first)
        step.scrollFrameRect = second
        XCTAssertEqual(NamedScrollFrame.reframed(step, before: before, after: snapshot(first)).scrollFrameRect, second)
        XCTAssertEqual(NamedScrollFrame.reframed(step, before: snapshot(second), after: snapshot(first)).scrollFrameRect, first)
    }

    /// 矩形の枠で続けて送る回は、キーボードを閉じた後の枠を2本目以降も使う(古い枠に余地が無いと言って途中で止めない)
    func testRepeatedSwipesKeepTheReframedRect() async {
        let squeezed = FTRect(x: 0, y: 490, width: 400, height: 10), grown = FTRect(x: 0, y: 290, width: 400, height: 500)
        for action in ["scroll", "scrollToEdge"] {
            let (executor, driver) = make(list(squeezed))
            driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
            driver.afterHideKeyboard = { [self] in driver.keyboardFrame = nil; driver.snapshotElements = [list(grown)] }
            let outcome = await executor.execute(FlowStep(action: action, direction: "up", timeout: 0.2, maxSwipes: action == "scroll" ? 3 : 8, scrollFrameRect: squeezed))
            XCTAssertTrue(outcome.status.isSuccess, "\(action): \(outcome.status)")
            XCTAssertGreaterThan(driver.swipePaths.count, 1, action)
            XCTAssertTrue(driver.swipePaths.allSatisfy { $0?.region == grown }, "\(action): \(driver.swipePaths)")
            // 閉じて枠が広がっただけで、送りでは何も動いていない
            XCTAssertTrue(action == "scroll" ? outcome.notes.contains(.scrollMovedNothing)
                : outcome.driverFallback?.contains("the visible content did not move") == true, "\(action): \(outcome.notes) \(outcome.driverFallback ?? "")")
        }
    }

    /// 行が逆順の一覧の端送り(Android)も、名指しの枠に余地が無ければ生の枠で埋めずに止める。キーボードなら閉じて払う
    func testReversedListAlsoStops() async throws {
        func chat(_ frame: FTRect) -> [ElementInfo] {
            var container = list(frame)[0]
            container.scrollActions = ["down", "up"]
            return [container] + (0..<4).map { i in
                ElementInfo(ref: 10 + i, type: "button", identifier: "msg_\(i)", label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: frame.y + Double(3 - i) * 60, width: 400, height: 50), depth: 2)
            }
        }
        let behind = FTRect(x: 0, y: 520, width: 400, height: 240)
        let step = FlowStep(action: "scrollToEdge", direction: "down", timeout: 0.2, maxSwipes: 2, scrollFrame: FlowLocator(id: "rows"))
        let (stuck, stuckDriver) = make(chat(behind))
        stuckDriver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        let text = message(await stuck.execute(step))
        XCTAssertTrue(text.contains("no room to swipe in"), text)
        XCTAssertEqual(stuckDriver.dragCalls.count + stuckDriver.swipeDirections.count, 0)

        let (executor, driver) = make(chat(behind))
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        driver.afterHideKeyboard = { driver.keyboardFrame = nil }
        _ = await executor.execute(step)
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertTrue(behind.containsClosed(x: drag.fromX, y: drag.fromY), "\(drag)")
        XCTAssertEqual(driver.swipeDirections.count, 0, "a11y の端送りへ落ちた(反転一覧では逆向き)")
    }

    /// 画像の探索も、閉じて見えた画像を払う前に見つける
    func testFindImageLooksAgainAfterClosingTheKeyboard() async throws {
        let fixture = FindImageTests()
        let root = try fixture.makeProjectForExtension()
        defer { try? FileManager.default.removeItem(at: root) }
        let blank = CheckStateClassifierTests.checkboxPNG(on: true, shift: 0, canvas: 120)
        // 300x100 の画面。枠は 55 より下 = キーボードの裏
        var frame = list(FTRect(x: 0, y: 55, width: 300, height: 45))[0]
        frame.ref = 9
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [[frame]], screenshots: [blank])
        driver.keyboardFrame = FTRect(x: 0, y: 55, width: 300, height: 45)
        driver.screenOverride = FTRect(x: 0, y: 0, width: 300, height: 100)
        driver.afterHideKeyboard = {
            driver.keyboardFrame = nil
            driver.snapshotElements = [[frame] + fixture.screenElements]
            driver.screenshots = [FindImageTests.screenPNG()]
        }
        let executor = StepExecutor(driver: driver, releasesScrollTouch: false, isAndroid: true, tunables: RunTunables(), uiFramework: .uikit)
        executor.visionClassifierProjectRoot = root
        var step = FlowStep(action: "findImage", expected: "[Circle Icon]", timeout: 0, imageThreshold: FindImage.defaultThreshold)
        step.direction = "up"
        step.scrollFrame = FlowLocator(id: "rows")
        step.maxSwipes = 1
        let outcome = await executor.execute(step)
        XCTAssertEqual(outcome.imageMatches?.map(\.element.identifier), ["circle"], "\(outcome.status)")
        XCTAssertTrue(driver.log.entries.contains("p.hideKeyboard"))
        XCTAssertEqual(driver.swipeDirections.count, 0, "閉じた直後に照合せずに払った")
    }

    /// キーボードを閉じて広がった枠を、払いが一覧の枠を動かしたと数えない(Compose では見つけた後に余計な空打ちを送る)
    func testClosingTheKeyboardIsNotCountedAsTheListMoving() async {
        let squeezed = FTRect(x: 0, y: 490, width: 400, height: 10), grown = FTRect(x: 0, y: 290, width: 400, height: 500)
        let row = ElementInfo(ref: 2, type: "staticText", identifier: "row", label: "行", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 500, width: 400, height: 44), depth: 2)
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [list(squeezed)])
        driver.advancesOnSends = true
        driver.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        driver.afterHideKeyboard = { [self] in driver.keyboardFrame = nil; driver.snapshotElements = [list(grown), list(grown) + [row]] }
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, releasesScrollTouch: true, isAndroid: true,
                                    tunables: RunTunables(), uiFramework: .compose)  // 空打ちを撃つ構成。送りは慣性を残さない = 枠の動きだけが撃つ理由になる
        let outcome = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "row"), direction: "up", timeout: 0.2,
                                                      maxSwipes: 2, scrollFrame: FlowLocator(id: "rows")))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.swipeDirections.count, 1)
        XCTAssertEqual(driver.dragCalls.count, 0, "\(driver.dragCalls)")
    }

    private func snapshot(_ frame: FTRect) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: list(frame), truncatedCount: 0)
    }
}
