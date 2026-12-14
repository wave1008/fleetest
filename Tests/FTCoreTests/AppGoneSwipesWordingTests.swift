// 送りを撃った後にアプリが消えた回の失敗文は、撃った本数を事実として言い、動詞は呼び手の action から言う

import CoreGraphics
import XCTest
@testable import FTCore

/// 送りを `goneAfter` 本撃った後の読みで、in-app ブリッジが切れた(アプリのプロセスが居ない)形
private final class BridgeGoneAfterSwipesDriver: AppDriver, @unchecked Sendable {
    private(set) var swipes = 0
    let goneAfter: Int
    init(goneAfter: Int) { self.goneAfter = goneAfter }
    func snapshot() async throws -> SnapshotResponse {
        if swipes >= goneAfter {
            throw DriverError.bridgeUnreachable(
                context: DriverErrorContext(bridge: .iosInApp, physicalDevice: false, appFate: .processGone), detail: "")
        }
        let list = ElementInfo(ref: 1, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 200, width: 400, height: 600), depth: 1, scrollable: true)
        let row = ElementInfo(ref: 2, type: "staticText", identifier: "row_\(swipes)", label: "行 \(swipes)", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 300, width: 400, height: 60), depth: 2)
        return SnapshotResponse(sessionBundleID: "com.app", screen: FTRect(x: 0, y: 0, width: 400, height: 900),
                                elements: [list, row], truncatedCount: 0)
    }
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

/// 送りを `goneAfter` 本撃った後、木の持ち主がランチャーに代わる(Android でアプリが消えた形)
private final class OwnerSwitchesAfterSwipesDriver: AppDriver, @unchecked Sendable {
    private(set) var swipes = 0
    let goneAfter: Int
    init(goneAfter: Int) { self.goneAfter = goneAfter }
    func snapshot() async throws -> SnapshotResponse {
        let row = ElementInfo(ref: 1, type: "android.widget.TextView", identifier: "row", label: "行", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 300, width: 400, height: 60), depth: 1)
        return SnapshotResponse(sessionBundleID: swipes >= goneAfter ? "com.google.android.apps.nexuslauncher" : "com.app",
                                screen: FTRect(x: 0, y: 0, width: 400, height: 900), elements: [row], truncatedCount: 0)
    }
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

/// 一覧 `#list_rows` を送るたびに行が入れ替わり、`goneAfter` 本送った後は木の持ち主がランチャーに代わって一覧が消える
/// (明示 scrollFrame が「アプリが消えたので」木から消えた形。端送り・画像の探索の配線を execute から縛る)
private final class ListGoneWithAppDriver: AppDriver, @unchecked Sendable {
    private(set) var swipes = 0
    let goneAfter: Int
    init(goneAfter: Int) { self.goneAfter = goneAfter }
    func snapshot() async throws -> SnapshotResponse {
        let screen = FTRect(x: 0, y: 0, width: 300, height: 100)
        guard swipes < goneAfter else {
            return SnapshotResponse(sessionBundleID: "com.google.android.apps.nexuslauncher", screen: screen, elements: [], truncatedCount: 0)
        }
        let list = ElementInfo(ref: 1, type: "android.widget.ScrollView", identifier: "list_rows", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: screen, depth: 1, scrollable: true)
        let rows = (0..<3).map { i in
            ElementInfo(ref: 2 + i, type: "android.widget.TextView", identifier: "row_\(swipes)_\(i)", label: "行 \(swipes)-\(i)", value: nil,
                        placeholder: nil, enabled: true, frame: FTRect(x: 0, y: Double(i) * 30, width: 300, height: 30), depth: 2)
        }
        return SnapshotResponse(sessionBundleID: "com.app", screen: screen, elements: [list] + rows, truncatedCount: 0)
    }
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    /// 送るたびに画素を変える(同じ絵のままだと木だけ進んだ「古い絵」と読まれ、撮り直しの待ち = 計 7.5 秒を毎回払う)
    func screenshot() async throws -> Data {
        let context = CGContext(data: nil, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 100))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: Double(swipes * 40), y: 10, width: 30, height: 20))
        return CheckStateClassifierTests.png(context.makeImage()!)
    }
    func terminate() async throws {}
}

final class AppGoneSwipesWordingTests: XCTestCase {
    private func search(goneAfter: Int) async -> (StepOutcome, BridgeGoneAfterSwipesDriver) {
        let driver = BridgeGoneAfterSwipesDriver(goneAfter: goneAfter)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        var step = FlowStep(assert: "exists", locator: FlowLocator(id: "row_nope"), timeout: 0, occlusionGuard: false)
        step.direction = "up"; step.maxSwipes = 60
        return (await executor.execute(step), driver)
    }

    /// ① 切断の文は残したまま、撃ち終えた送りの本数を1行目へ足す。failureKind は型の仕分けのまま
    func testBridgeGoneAfterSearchSwipesSaysHowManyWereSent() async {
        let (outcome, driver) = await search(goneAfter: 3)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.swipes, 3, "前提: 3本撃った後に切れる")
        XCTAssertTrue(message.contains("The app under test is not running"), message)
        XCTAssertTrue(message.contains("this step had sent 3 swipe(s) before the bridge went away"), message)
        XCTAssertTrue(message.contains("part of it may already have reached the app"), "切断の文を消した: \(message)")
        let firstLine = message.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        XCTAssertTrue(firstLine.contains("had sent 3 swipe(s)"), "本数は1行目の事実へ足す: \(message)")
        XCTAssertEqual(outcome.failureKind, .driverUnreachable)
    }

    /// 1本も撃つ前に切れた回は本数を言わない(送っていない)
    func testBridgeGoneBeforeAnySwipeSaysNothingAboutSwipes() async {
        let (outcome, _) = await search(goneAfter: 0)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("is not running"), message)
        XCTAssertFalse(message.contains("swipe(s) before the bridge went away"), message)
    }

    func testBridgeWentAwayClauseStatesOnlyTheCount() {
        let clause = AppProcessGone.bridgeWentAwayAfterSwipes(sentSwipes: 7)
        XCTAssertTrue(clause.contains("this step had sent 7 swipe(s) before the bridge went away"), clause)
        XCTAssertFalse(clause.contains("reached"), "届いたかは言わない: \(clause)")
    }

    // MARK: - ② scrollFrame が送りの途中で消えた回

    private func scrollFrameStep() -> FlowStep {
        var step = FlowStep(action: "scrollDown")
        step.scrollFrame = FlowLocator(id: "list_rows")
        return step
    }

    func testFailFastMessageUsesTheCallersVerb() {
        let step = scrollFrameStep()
        for verb in ["search", "swipe", "flick"] {
            let message = StepExecutor.scrollFrameFailFastMessage(step, action: verb, swipes: 10)
            XCTAssertTrue(message.contains("disappeared from the tree after 10 swipe(s), so the \(verb) stopped."), message)
        }
    }

    func testDisappearedFailureSaysTheAppIsGoneWithTheCount() async {
        let executor = StepExecutor(driver: BridgeGoneAfterSwipesDriver(goneAfter: 99), isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.app"
        executor.appProcessRunning = { _ in false }
        let status = await executor.scrollFrameDisappearedStatus(scrollFrameStep(), action: "swipe", swipes: 10,
                                                                 owner: "com.google.android.apps.nexuslauncher", typeAdvice: nil)
        guard case .failed(let message) = status else { return XCTFail("\(status)") }
        XCTAssertFalse(executor.noteCodesThisStep.contains(.scrollFrameMissing), "アプリの不在に容器が引けない注記を付けない")
        XCTAssertTrue(message.contains("the app process (com.app) is not running"), message)
        XCTAssertTrue(message.contains("sent 10 scroll swipe(s)"), message)
        XCTAssertFalse(message.contains("nothing was sent"), message)
        XCTAssertFalse(message.contains("disappeared from the tree"), message)
    }

    func testDisappearedFailureKeepsTheContainerSentenceWhenTheAppIsAlive() async {
        let executor = StepExecutor(driver: BridgeGoneAfterSwipesDriver(goneAfter: 99), isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.app"
        executor.appProcessRunning = { _ in true }
        let status = await executor.scrollFrameDisappearedStatus(scrollFrameStep(), action: "flick", swipes: 4, owner: "com.app",
                                                                 typeAdvice: nil)
        guard case .failed(let message) = status else { return XCTFail("\(status)") }
        XCTAssertTrue(executor.noteCodesThisStep.contains(.scrollFrameMissing))
        XCTAssertEqual(message, StepExecutor.scrollFrameFailFastMessage(scrollFrameStep(), action: "flick", swipes: 4))
        XCTAssertTrue(message.contains("so the flick stopped"), message)
    }

    /// 送る前(swipes == 0)は不在の話をしない = 従来の「送らなかった」文
    func testDisappearedFailureBeforeAnySwipeIsTheNotSentSentence() async {
        let executor = StepExecutor(driver: BridgeGoneAfterSwipesDriver(goneAfter: 99), isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.app"
        executor.appProcessRunning = { _ in false }
        let status = await executor.scrollFrameDisappearedStatus(scrollFrameStep(), action: "swipe", swipes: 0,
                                                                 owner: "com.google.android.apps.nexuslauncher", typeAdvice: nil)
        guard case .failed(let message) = status else { return XCTFail("\(status)") }
        XCTAssertTrue(message.contains("the swipe was not sent"), message)
    }

    // MARK: - repeat の送りの途中でアプリが消えた回

    /// 送りの後の木が別アプリのもので、アプリのプロセスが居ないなら、残りを送らずに本数つきで赤にする
    func testRepeatScrollStopsWhenTheAppIsGoneMidway() async {
        let driver = OwnerSwitchesAfterSwipesDriver(goneAfter: 2)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.app"
        executor.appProcessRunning = { _ in false }
        var step = FlowStep(action: "scroll", direction: "up")
        step.maxSwipes = 25
        let outcome = await executor.execute(step)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.swipes, 2, "消えた後の画面へ残りを送った")
        XCTAssertTrue(message.contains("the app process (com.app) is not running"), message)
        XCTAssertTrue(message.contains("sent 2 scroll swipe(s)"), message)
        XCTAssertNil(outcome.failureKind)
    }

    /// アプリが生きていれば(持ち主が対象アプリのまま)repeat の本数を全部送る
    func testRepeatScrollSendsAllWhileTheAppIsAlive() async {
        let driver = OwnerSwitchesAfterSwipesDriver(goneAfter: 99)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.app"
        executor.appProcessRunning = { _ in true }
        var step = FlowStep(action: "scroll", direction: "up")
        step.maxSwipes = 3
        let outcome = await executor.execute(step)
        if case .failed(let message) = outcome.status { XCTFail(message) }
        XCTAssertEqual(driver.swipes, 3)
    }

    /// 木の持ち主が別アプリでも、アプリのプロセスが居れば止めない(持ち主の違いだけで赤にしない)
    func testRepeatScrollSendsAllWhenAnotherAppIsInFrontButTheProcessRuns() async {
        let driver = OwnerSwitchesAfterSwipesDriver(goneAfter: 1)
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.app"
        let asked = LockedValue(0)
        executor.appProcessRunning = { _ in asked.withLock { $0 += 1 }; return true }
        var step = FlowStep(action: "scroll", direction: "up")
        step.maxSwipes = 3
        let outcome = await executor.execute(step)
        if case .failed(let message) = outcome.status, message.contains("is not running") { XCTFail(message) }
        XCTAssertEqual(driver.swipes, 3)
        XCTAssertGreaterThan(asked.withLock { $0 }, 0, "持ち主が別アプリのときはプロセスを照会する")
    }
    // MARK: - 呼び手の配線(持ち主と本数を渡しているか)を execute から縛る

    private func executorForGoneList(_ driver: ListGoneWithAppDriver) -> StepExecutor {
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.app"
        executor.appProcessRunning = { _ in false }
        return executor
    }

    /// 端送りの途中で一覧ごとアプリが消えたら、容器の文でなく本数つきの不在の文で赤にする
    func testScrollToEdgeSaysTheAppIsGoneWhenTheFrameDisappears() async {
        let driver = ListGoneWithAppDriver(goneAfter: 2)
        let executor = executorForGoneList(driver)
        var step = FlowStep(action: "scrollToEdge", direction: "up")
        step.scrollFrame = FlowLocator(id: "list_rows")
        step.maxSwipes = 10
        let outcome = await executor.execute(step)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.swipes, 2, "消えた後の画面へ送った")
        XCTAssertTrue(message.contains("the app process (com.app) is not running"), message)
        XCTAssertTrue(message.contains("sent 2 scroll swipe(s)"), message)
        XCTAssertFalse(message.contains("disappeared from the tree"), message)
        XCTAssertNil(outcome.failureKind)
    }

    /// 画像の探索の途中で一覧ごとアプリが消えたら、同じく本数つきの不在の文(動詞は search)
    func testFindImageSearchSaysTheAppIsGoneWhenTheFrameDisappears() async throws {
        let root = try FindImageTests().makeProjectForExtension()
        defer { try? FileManager.default.removeItem(at: root) }
        let driver = ListGoneWithAppDriver(goneAfter: 2)
        let executor = executorForGoneList(driver)
        executor.visionClassifierProjectRoot = root
        var step = FlowStep(action: "findImage", expected: "[Circle Icon]", timeout: 0, imageThreshold: FindImage.defaultThreshold)
        step.direction = "down"
        step.scrollFrame = FlowLocator(id: "list_rows")
        step.maxSwipes = 10
        let outcome = await executor.execute(step)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.swipes, 2, "消えた後の画面へ送った")
        XCTAssertTrue(message.contains("the app process (com.app) is not running"), message)
        XCTAssertTrue(message.contains("sent 2 search swipe(s)"), message)
        XCTAssertFalse(message.contains("disappeared from the tree"), message)
    }
}
