import XCTest
@testable import FTCore

/// (DR-303) の注記。openURL が package なしで配られた後の前面の別のアプリ・iOS の止めたアプリへの否定の注記コード・
/// removeApp の後の入れ直し済みの案内
final class OpenURLLandingAndStoppedNoteTests: XCTestCase {
    private let app = "com.example.app"
    private let other = "com.example.other"

    private func positive() -> FlowStep { FlowStep(assert: "exists", locator: FlowLocator(id: "x")) }

    // MARK: openURL が package なしで配られた後の注記(DR-303)

    func testLandedOnAnotherAppOnlyForPositiveReadsAfterPackagelessDelivery() {
        func landed(android: Bool = true, sent: Bool = true, step: FlowStep, owner: String? = "com.example.other") -> Bool {
            StepExecutor.openedURLLandedOnAnotherApp(isAndroid: android, sentWithoutPackage: sent, step: step, owner: owner, appUnderTest: app)
        }
        XCTAssertTrue(landed(step: positive()))
        XCTAssertTrue(landed(step: FlowStep(action: "tap", locator: FlowLocator(id: "x"))))
        XCTAssertFalse(landed(android: false, step: positive()), "iOS は前面の門が断る")
        XCTAssertFalse(landed(sent: false, step: positive()), "package なしで配っていない")
        XCTAssertFalse(landed(step: positive(), owner: app), "前面が対象アプリ")
        XCTAssertFalse(landed(step: positive(), owner: nil), "持ち主が読めない")
        XCTAssertFalse(landed(step: FlowStep(assert: "notExists", locator: FlowLocator(id: "x"))), "否定は absence-checked-on-another-app が言う")
        XCTAssertFalse(landed(step: FlowStep(action: "select", locator: FlowLocator(id: "x"))))
        XCTAssertFalse(landed(step: FlowStep(action: "wait")), "木を読まないステップ")
    }

    func testPositiveReadOnAnotherAppAfterPackagelessOpenURLPassesWithTheNote() async {
        let executor = StepExecutor(driver: StopTestDriver(), isAndroid: true, tunables: RunTunables())
        executor.appUnderTestBundleID = app
        executor.noteOpenedURLSentWithoutPackage(true)
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(label: "Chrome"), timeout: 0.1))
        XCTAssertTrue(outcome.status.isSuccess, "合否は変えない: \(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.openedURLLandedOnAnotherApp), "\(outcome.notes)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("com.google.android.apps.nexuslauncher"), "前面のアプリを名指す: \(outcome.driverFallback ?? "nil")")
        // 配送が package 付き(印なし)なら付かない
        let plain = StepExecutor(driver: StopTestDriver(), isAndroid: true, tunables: RunTunables())
        plain.appUnderTestBundleID = app
        let none = await plain.execute(FlowStep(assert: "exists", locator: FlowLocator(label: "Chrome"), timeout: 0.1))
        XCTAssertFalse(none.notes.contains(.openedURLLandedOnAnotherApp), "\(none.notes)")
    }

    func testOpenURLStepTextNamesTheFrontApp() {
        let named = StepExecutor.openURLSentWithoutPackageText(appUnderTest: app, front: other)
        XCTAssertTrue(named.contains(other) && named.contains("sent without a package"), named)
        XCTAssertFalse(StepExecutor.openURLSentWithoutPackageText(appUnderTest: app, front: nil).contains(other))
    }

    // MARK: iOS の止めたアプリへの否定の注記コード

    func testIOSAbsenceOnStoppedAppUsesItsOwnNoteCode() async {
        let executor = StepExecutor(driver: StopTestDriver(), isAndroid: false, tunables: RunTunables())
        executor.appUnderTestBundleID = app
        executor.appUnderTestLife.noteStopped(by: "terminateApp")
        let error = DriverError.bridgeUnreachable(
            context: DriverErrorContext(bridge: .iosInApp, physicalDevice: false, appFate: .stoppedBySession),
            detail: "")
        let phase = StepExecutor.PhaseAccumulator()
        let outcome = executor.absenceOnStoppedAppOutcome(step: FlowStep(assert: "notExists", locator: FlowLocator(id: "x")),
                                                          error: error, durationMs: 0, phase: phase)
        XCTAssertNotNil(outcome, "止めたアプリへの否定は通す")
        XCTAssertTrue(outcome?.notes.contains(.absenceOnStoppedApp) == true, "\(String(describing: outcome?.notes))")
        XCTAssertFalse(outcome?.notes.contains(.absenceCheckedOnAnotherApp) == true, "Android 用の意味の逆のコードを付けない")
    }

    // MARK: removeApp → installApp の後の案内

    func testAdviceAfterRemoveAppStopsSayingInstallOnceReinstalled() {
        let record = AppUnderTestLifeRecord()
        record.noteStopped(by: "removeApp")
        XCTAssertEqual(record.adviceCommand, "removeApp")
        record.noteReinstalled()
        XCTAssertEqual(record.stoppedCommand, "removeApp", "止めた事実は変えない")
        XCTAssertNil(record.adviceCommand)
        XCTAssertEqual(record.life, .stoppedByScenario, "入れ直しは起動ではない")
        XCTAssertEqual(StoppedAppAdvice.startAgain(afterStopping: record.adviceCommand), "Launch it first (launchApp())")
        record.noteLaunched()
        record.noteStopped(by: "removeApp")
        XCTAssertEqual(record.adviceCommand, "removeApp", "次に消したらまた入れ直しから")
    }

    func testReinstallOfAnotherAppOrUnknownPackageKeepsAdvice() {
        let record = AppUnderTestLifeRecord()
        record.noteStopped(by: "removeApp")
        record.noteReinstalled(installedPackageID: "com.example.other", targetBundleID: "com.example.target")
        XCTAssertEqual(record.adviceCommand, "removeApp", "別のアプリを入れても対象は消えたまま")
        record.noteReinstalled(installedPackageID: nil, targetBundleID: "com.example.target")
        XCTAssertEqual(record.adviceCommand, "removeApp", "ID を引けないときは入れ直し済みにしない")
        record.noteReinstalled(installedPackageID: "com.example.target", targetBundleID: "com.example.target")
        XCTAssertNil(record.adviceCommand)
    }

    /// 止めたままの select の注記は「何も見つけなかった select」だけ(見つけた select に「別のアプリで確かめた」と付けない)
    func testStoppedSelectNoteRequiresSelectNotFound() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+StepRun.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("if action == \"select\", outcome.selectNotFound, appUnderTestStopped,"))
    }

    /// 前面のアプリを変えるコマンドの後は openURL の配送の印を落とす(FTDSL は FTCore から呼べないのでソース走査)
    func testFrontChangingCommandsDropUrlSentWithoutPackageMark() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/FTRuntime+PerformCustom.swift"), encoding: .utf8)
        let needle = "[\"home\", \"appSwitcher\", \"tapAppIcon\", \"terminateApp\", \"removeApp\", \"clearAppData\"].contains(command) {\n"
            + "            executor.launchedBundleID = nil\n"
        XCTAssertTrue(source.contains(needle))
        let range = try XCTUnwrap(source.range(of: needle))
        XCTAssertTrue(source[range.upperBound...].prefix(400).contains("noteOpenedURLSentWithoutPackage(false)"))
    }

    func testReinstallOnlyAffectsRemoveApp() {
        let record = AppUnderTestLifeRecord()
        record.noteReinstalled()
        XCTAssertEqual(record.life, .notLaunched)
        record.noteStopped(by: "terminateApp")
        record.noteReinstalled()
        XCTAssertEqual(record.adviceCommand, "terminateApp")
    }

    func testStoppedTextAfterReinstallDoesNotAdviseInstall() {
        let text = StepExecutor.absenceReadWhileStoppedText(appUnderTest: app, owner: nil, command: "removeApp", adviceCommand: .some(nil))
        XCTAssertTrue(text.contains("(removeApp())"), text)
        XCTAssertFalse(text.contains("installApp()"), text)
        XCTAssertTrue(text.contains("Launch it first (launchApp())"), text)
    }
}
