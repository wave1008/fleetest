// 前面が、シナリオが起こしたアプリでない画面(Android の木の持ち主)の回の注記と失敗の案内。判定は `OtherAppInFront` の1箇所。
// 合否は変えない・読みは足さない・正しいシナリオ(openURL・launchApp した別のアプリ・システムの画面)では黙ることを固定する。

import XCTest
@testable import FTCore

final class OtherAppInFrontTests: XCTestCase {

    private let app = "com.example.app"
    private let home = "com.google.android.apps.nexuslauncher"
    private let settings = "com.android.settings"
    private let systemUI = "com.android.systemui"

    private func element(_ id: String) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 10, y: 100, width: 100, height: 40), depth: 1)
    }

    private func tree(_ owner: String?, id: String = "x") -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: owner, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: [element(id)], truncatedCount: 0)
    }

    private func judge(_ owner: String?, id: String = "x", isAndroid: Bool = true, launched: String? = "com.example.app",
                       chosen: Bool = false) -> OtherAppInFront.Front? {
        OtherAppInFront.judge(isAndroid: isAndroid, launched: launched, appUnderTest: app, tree: tree(owner, id: id),
                              chosenByScenario: chosen)
    }

    // MARK: - 判定

    func testAnotherAppTheShadeAndTheLockScreenAreNamed() {
        XCTAssertEqual(judge(home), .otherApp(home))
        XCTAssertEqual(judge(settings), .otherApp(settings))
        XCTAssertEqual(judge(systemUI, id: "notification_panel"), .shade)
        XCTAssertEqual(judge(systemUI, id: "keyguard_header"), .lockScreen)
    }

    func testSilentWhenTheScreenIsOneTheScenarioChoseOrCannotBeTold() {
        XCTAssertNil(judge(app))
        XCTAssertNil(judge(app, launched: settings), "別のアプリを起こした後に対象アプリへ戻った")
        XCTAssertNil(judge(settings, launched: settings), "launchApp した別のアプリ")
        XCTAssertNil(judge(home, launched: nil), "home() / tapAppIcon() の後")
        XCTAssertNil(judge(settings, chosen: true), "openURL の行き先")
        XCTAssertNil(judge(nil))
        XCTAssertNil(judge(""))
        XCTAssertNil(judge(home, isAndroid: false), "iOS の木の持ち主は常に対象アプリ")
    }

    func testSilentForSystemDialogsAndChoosers() {
        let choosers: Set<String> = ["android", "com.android.intentresolver", "com.google.android.photopicker",
                                     "com.google.android.providers.media.module", "com.google.android.documentsui"]
        for owner in ForegroundState.systemDialogPackages.union(choosers) { XCTAssertNil(judge(owner), owner) }
    }

    // MARK: - 注記

    private func run(_ step: FlowStep, owners: [String?], isAndroid: Bool = true,
                     prepare: (StepExecutor, FakeAppDriver) -> Void = { _, _ in }) async -> (StepOutcome, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[element("x")]])
        driver.sessionBundleIDs = owners
        let executor = StepExecutor(driver: driver, isAndroid: isAndroid, tunables: RunTunables())
        executor.launchedBundleID = app
        executor.appUnderTestBundleID = app
        executor.appProcessRunning = { _ in true }
        prepare(executor, driver)
        return (await executor.execute(step), driver)
    }

    private var untargeted: [FlowStep] {
        var pinch = FlowStep(action: "pinchOut")
        pinch.scale = 2
        return [pinch, FlowStep(action: "flick", direction: FlickKind.bottomToTop.rawValue),
                FlowStep(action: "swipe", direction: "up"), FlowStep(action: "waitForSettle", timeout: 5)]
    }

    func testUntargetedStepsOnAnotherAppPassWithTheNoteAndNoExtraRead() async {
        for step in untargeted {
            let name = step.action ?? ""
            let (away, awayDriver) = await run(step, owners: [settings])
            XCTAssertTrue(away.status.isSuccess, "合否は変えない \(name): \(away.status)")
            XCTAssertTrue(away.notes.contains(.actedOnOtherApp), "\(name): \(away.notes)")
            XCTAssertTrue(away.driverFallback?.contains("not the one this scenario launched") == true,
                          "文言がステップの説明に出ない \(name): \(away.driverFallback ?? "nil")")
            let (own, ownDriver) = await run(step, owners: [app])
            XCTAssertTrue(own.status.isSuccess, "\(name): \(own.status)")
            XCTAssertFalse(own.notes.contains(.actedOnOtherApp), "\(name): \(own.notes)")
            XCTAssertEqual(awayDriver.snapshotCallCount, ownDriver.snapshotCallCount, "注記のために木を読み足した: \(name)")
        }
    }

    /// 撃つ前はアプリが前面で、そのジェスチャが別のアプリを開いた形に付けない(撃つ前の木で見る)
    func testAGestureThatOpenedAnotherAppIsNotNoted() async {
        var pinch = FlowStep(action: "pinchOut")
        pinch.scale = 2
        let entries = await run(pinch, owners: [app]).1.log.entries
        let readsBefore = entries.prefix { $0 != "primary.pinch" }.filter { $0 == "primary.snapshot" }.count
        XCTAssertGreaterThan(readsBefore, 0, "\(entries)")
        let (outcome, _) = await run(pinch, owners: Array(repeating: app, count: readsBefore) + [settings])
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertFalse(outcome.notes.contains(.actedOnOtherApp), "\(outcome.notes)")
    }

    /// 通知の一覧は払って閉じる操作が正しい
    func testASwipeOnTheShadeIsNotNoted() async {
        let (outcome, _) = await run(FlowStep(action: "swipe", direction: "up"), owners: [systemUI]) { _, driver in
            driver.snapshotElements = [[self.element("notification_panel")]]
        }
        XCTAssertFalse(outcome.notes.contains(.actedOnOtherApp), "\(outcome.notes)")
    }

    func testAnEmptySelectOnAnotherAppCarriesTheAbsenceNote() async {
        let missing = FlowStep(action: "select", locator: FlowLocator(id: "missing"), timeout: 0)
        let (away, _) = await run(missing, owners: [home])
        XCTAssertTrue(away.selectNotFound)
        XCTAssertTrue(away.notes.contains(.absenceCheckedOnAnotherApp), "\(away.notes)")
        let (own, _) = await run(missing, owners: [app])
        XCTAssertFalse(own.notes.contains(.absenceCheckedOnAnotherApp), "\(own.notes)")
        let (found, _) = await run(FlowStep(action: "select", locator: FlowLocator(id: "x"), timeout: 0), owners: [home])
        XCTAssertFalse(found.selectNotFound)
        XCTAssertFalse(found.notes.contains(.absenceCheckedOnAnotherApp), "見つかった select: \(found.notes)")
        let (ios, _) = await run(missing, owners: [home], isAndroid: false)
        XCTAssertFalse(ios.notes.contains(.absenceCheckedOnAnotherApp), "\(ios.notes)")
    }

    // MARK: - 失敗の案内

    private func failure(_ step: FlowStep, owner: String, id: String = "x") async -> String {
        let (outcome, _) = await run(step, owners: [owner]) { _, driver in
            driver.snapshotElements = [[self.element(id)]]
            driver.pressEnterError = DriverError.badResponse(status: 409, body: "no input focus")
        }
        guard case .failed(let text) = outcome.status else { XCTFail("\(outcome.status)"); return "" }
        return text
    }

    private var failing: [FlowStep] {
        [FlowStep(action: "tap", locator: FlowLocator(id: "missing")),
         FlowStep(assert: "exists", locator: FlowLocator(id: "missing"), timeout: 0.1)]
    }

    func testFailuresOnAnotherAppSayBringItBackInsteadOfWaitScrollOrTapTheField() async {
        for step in failing + [FlowStep(action: "pressEnter")] {
            let text = await failure(step, owner: settings)
            XCTAssertTrue(text.contains("\(settings) is in front, not \(app)"), text)
            XCTAssertTrue(text.contains(OtherAppInFront.bringBackAdvice), text)
            for wrong in ["waitSeconds:", "scroll:", "Tap the field"] { XCTAssertFalse(text.contains(wrong), "\(wrong) — \(text)") }
        }
    }

    func testFailuresOnTheShadeSayCloseIt() async {
        for step in failing + [FlowStep(action: "pressEnter")] {
            let text = await failure(step, owner: systemUI, id: "notification_panel")
            XCTAssertTrue(text.contains("notification shade"), text)
            XCTAssertTrue(text.contains(OtherAppInFront.closeShadeAdvice), text)
            for wrong in ["waitSeconds:", "scroll:", "Tap the field"] { XCTAssertFalse(text.contains(wrong), "\(wrong) — \(text)") }
        }
    }

    func testFailuresOnTheAppItselfKeepTheirAdvice() async {
        for step in failing {
            let text = await failure(step, owner: app)
            XCTAssertFalse(text.contains("is in front"), text)
            XCTAssertFalse(text.contains(OtherAppInFront.bringBackAdvice), text)
        }
        let tap = await failure(failing[0], owner: app)
        XCTAssertTrue(tap.contains("waitSeconds:"), tap)
        let enter = await failure(FlowStep(action: "pressEnter"), owner: app)
        XCTAssertTrue(enter.contains("Tap the field"), enter)
        XCTAssertFalse(enter.contains(OtherAppInFront.bringBackAdvice), enter)
    }
}
