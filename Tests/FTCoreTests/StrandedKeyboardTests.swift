import XCTest
@testable import FTCore

/// 焦点の欄の無いまま残った iOS のキーボードを、ホームへ出てアプリを前面へ戻して閉じる(OI-916・DR-370)
final class StrandedKeyboardTests: XCTestCase {

    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let keyboard = FTRect(x: 0, y: 538, width: 402, height: 336)
    private static let app = "com.example.maps"
    private static let noFocus = DriverError.badResponse(status: 422, body: "nothing has keyboard focus, so Enter has nowhere to go."
        + " Tap the input field first (or type into it), then press Enter")

    private func card(focused: Bool? = nil) -> [ElementInfo] {
        [ElementInfo(ref: 1, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                     frame: screen, depth: 0),
         ElementInfo(ref: 2, type: "searchField", identifier: "search", label: nil, value: "立川駅", placeholder: nil, enabled: true,
                     frame: FTRect(x: 16, y: 402, width: 370, height: 64), depth: 1, focused: focused)]
    }

    private func driver(_ name: String, _ log: CallLog, focused: Bool? = nil) -> FakeAppDriver {
        let driver = FakeAppDriver(name: name, log: log, snapshotElements: [card(focused: focused)])
        driver.keyboardFrame = keyboard
        driver.sessionBundleIDs = [Self.app]
        driver.tapProbeAnswer = TapProbeResponse(background: true, receiver: nil, reason: nil)
        driver.supportsHome = true
        return driver
    }

    private func hide(_ executor: StepExecutor) async -> StepOutcome {
        await executor.execute(FlowStep(action: "hideKeyboard"))
    }

    func testGoesHomeAndBackWhenNothingHasFocus() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.pressEnterError = Self.noFocus
        driver.afterActivate = { driver.keyboardFrame = nil }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await hide(executor)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let moves = log.entries.filter { $0.contains("home") || $0.contains("activate") }
        XCTAssertEqual(moves, ["primary.home", "primary.activate(\(Self.app))"], "1回だけ・ホーム → 前面へ")
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains("going to the home screen and back to \(Self.app)"), note)
        XCTAssertTrue(note.contains("did not terminate it"), note)
        XCTAssertFalse(executor.hideKeyboardLeftStranded)
    }

    /// 前の中身が残った type の後は Enter を送らないが、焦点の無いキーボードを閉じる手はそのまま使う
    func testStillClosesItAfterATypeThatLeftOtherContent() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.afterActivate = { driver.keyboardFrame = nil }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        executor.typedOverLeftover.value = true
        let outcome = await hide(executor)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertFalse(log.entries.contains { $0.contains("pressEnter") }, "\(log.entries)")
        XCTAssertTrue(log.entries.contains("primary.home"))
    }

    /// 戻しても閉じなければ、試した事実を言って赤(黙って緑にしない・繰り返さない)
    func testSaysSoWhenGoingHomeAndBackDidNotCloseIt() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.pressEnterError = Self.noFocus
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await hide(executor)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("went to the home screen and back to \(Self.app), and that did not close it either"), message)
        XCTAssertTrue(message.contains("relaunch the app"), message)
        XCTAssertEqual(log.entries.filter { $0 == "primary.home" }.count, 1)
        XCTAssertTrue(executor.hideKeyboardLeftStranded)
    }

    /// ホームへ出た後に戻せなければ、アプリが前面に居ないかもしれない印を立てる(続く手がホーム画面の上で動かないように)
    func testMarksTheAppAsLeftWhenItDoesNotComeBack() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.pressEnterError = Self.noFocus
        driver.activateError = DriverError.badResponse(status: 500, body: "could not launch")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await hide(executor)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("did not come back to the foreground"), message)
        XCTAssertTrue(executor.appMayHaveLeft)
    }

    /// 閉じることを頼まれていない手(MCP の tap の途中)では、アプリを背面へ出さない
    func testDoesNotLeaveTheAppWhenNotAllowed() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        executor.hideKeyboardFallsBackToEnter = false
        executor.hideKeyboardLeavesAppWhenStranded = false
        let outcome = await hide(executor)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("no field in the tree reports keyboard focus"), message)
        XCTAssertFalse(log.entries.contains("primary.home"), log.entries.description)
        XCTAssertTrue(executor.hideKeyboardLeftStranded)
    }

    /// Enter を送らない呼び手(ft_hide_keyboard)は木の焦点で分ける: 焦点の欄があればアプリを離れない(Enter が残る手)
    func testWithoutEnterFallbackOnlyAnUnfocusedKeyboardLeavesTheApp() async throws {
        for focused in [true, false] {
            let log = CallLog()
            let driver = driver("primary", log, focused: focused)
            driver.afterActivate = { driver.keyboardFrame = nil }
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
            executor.hideKeyboardFallsBackToEnter = false
            let outcome = await hide(executor)
            XCTAssertEqual(outcome.status.isSuccess, !focused, "focused=\(focused): \(outcome.status)")
            XCTAssertEqual(log.entries.contains("primary.home"), !focused, "focused=\(focused): \(log.entries)")
            XCTAssertFalse(log.entries.contains("primary.pressEnter"), log.entries.description)
        }
    }

    /// inapp-boost は XCUITest 側で戻す(in-app の activate は注入付きの再起動に落ちて画面の状態を失う)
    func testInAppBoostReturnsThroughTheXCUITestDriver() async throws {
        let log = CallLog()
        let primary = driver("primary", log), attached = driver("attached", log)
        primary.pressEnterError = DriverError.badResponse(status: 409, body: "could not fire Enter via the in-app bridge")
        attached.pressEnterError = Self.noFocus
        attached.afterActivate = { primary.keyboardFrame = nil }
        let executor = StepExecutor(driver: primary, typeDriver: attached, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        executor.appUnderTestBundleID = Self.app
        let outcome = await hide(executor)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(log.entries.contains("attached.home"), log.entries.description)
        XCTAssertFalse(log.entries.contains("primary.home"), log.entries.description)
        XCTAssertTrue(log.entries.contains("attached.activate(\(Self.app))"), log.entries.description)
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.activate") || $0.hasPrefix("primary.launch") }, log.entries.description)
    }

    /// inapp-boost の戻す口は対象アプリ専用: 別のアプリを起こしている間はホームへ出ない
    func testInAppBoostStaysWhenAnotherAppWasLaunched() async throws {
        let log = CallLog()
        let primary = driver("primary", log), attached = driver("attached", log)
        primary.pressEnterError = DriverError.badResponse(status: 409, body: "could not fire Enter via the in-app bridge")
        attached.pressEnterError = Self.noFocus
        let executor = StepExecutor(driver: primary, typeDriver: attached, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        executor.appUnderTestBundleID = Self.app
        executor.launchedBundleID = "com.example.other"
        let outcome = await hide(executor)
        XCTAssertFalse(outcome.status.isSuccess)
        XCTAssertFalse(log.entries.contains("attached.home"), log.entries.description)
    }

    /// 戻った直後は出ておらず、後から出直したキーボードを「閉じた」と言わない
    func testAKeyboardThatComesBackAfterReturningIsNotClosed() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.pressEnterError = Self.noFocus
        let shown: FTRect? = keyboard
        driver.afterActivate = {
            driver.keyboardFrames = Array(repeating: shown, count: driver.snapshotCallCount) + [nil, nil, nil, nil, shown]
        }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await hide(executor)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("did not close it either"), message)
    }

    /// 出直しを見続ける長さは、キーボードが上がりきるまでの実測(0.6〜0.9 秒)を覆う
    func testReturnWatchCoversTheKeyboardRise() {
        XCTAssertEqual(StepExecutor.keyboardReturnWatchSeconds, 1.5)
    }

    /// Enter を送らない呼び手: 1回だけ申告が抜けた木を「閉じた」と読まない・続けて無ければ閉じたと言う
    func testWithoutEnterFallbackASingleMissingFrameIsNotClosed() async throws {
        for reappears in [true, false] {
            let log = CallLog()
            let driver = driver("primary", log, focused: true)
            // 叩ける空きが無く待ちも 0 = 閉じる段は木を1枚だけ読む(枚数が実時間に依らない)。2枚目が Enter を送らない枝の読み
            driver.tapProbeAnswer = TapProbeResponse(background: false, receiver: nil, reason: "test")
            let shown: FTRect? = keyboard
            driver.keyboardFrames = reappears ? [shown, nil, shown] : [shown, nil]
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0))
            executor.hideKeyboardFallsBackToEnter = false
            let outcome = await hide(executor)
            XCTAssertEqual(outcome.status.isSuccess, !reappears, "reappears=\(reappears): \(outcome.status)")
        }
    }

    /// ホームへ出る手が届いたか分からなければ、型を残して投げ(種別と案内が付く)、背面かもしれない印を立てる
    func testKeepsTheErrorTypeWhenGoingHomeIsUnknown() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.pressEnterError = Self.noFocus
        driver.homeError = DriverError.deliveryUnknown(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "timed out")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        let outcome = await hide(executor)
        XCTAssertFalse(outcome.status.isSuccess)
        guard case .deliveryUnknown? = outcome.thrownDriverError else { return XCTFail("\(String(describing: outcome.thrownDriverError))") }
        XCTAssertTrue(executor.appMayHaveLeft)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("may still be in the background"), message)
        XCTAssertFalse(log.entries.contains { $0.contains("activate") }, log.entries.description)
    }

    /// 断られただけなら事実の文で言い、背面の印は立てない
    func testSaysSoWhenGoingHomeIsRefused() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.pressEnterError = Self.noFocus
        driver.homeError = DriverError.badResponse(status: 501, body: "no home button")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        guard case .failed(let message) = await hide(executor).status else { return XCTFail("緑になった") }
        XCTAssertTrue(message.contains("going to the home screen and back to close it failed too: no home button"), message)
        XCTAssertFalse(executor.appMayHaveLeft)
    }

    /// 背面の間に終わったアプリは起こさない(冷間起動を「戻した」と言わない)
    func testDoesNotStartAnAppThatEndedInTheBackground() async throws {
        let log = CallLog()
        let driver = driver("primary", log)
        driver.pressEnterError = Self.noFocus
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        executor.appAliveProbe = { _ in false }
        guard case .failed(let message) = await hide(executor).status else { return XCTFail("緑になった") }
        XCTAssertTrue(message.contains("is no longer running"), message)
        XCTAssertFalse(log.entries.contains { $0.contains("activate") }, log.entries.description)
        XCTAssertTrue(executor.appMayHaveLeft)
    }
}
