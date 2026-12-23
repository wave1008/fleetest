// DSL の失敗文が XCUITest ランナーの 422(MCP 向けの「fresh snapshot を撮れ」「web view が読み直した」)を素通ししない。
// 横向きでシステムアラートに遮られた断りには「縦へ戻してから」を添える。

import XCTest
@testable import FTCore

final class DriverFailureTextTests: XCTestCase {
    private final class ThrowingDriver: AppDriver, @unchecked Sendable {
        var error: Error?
        var orientation: FTOrientation?
        var emptyTree = true
        var alertButton: String?
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil, orientation: orientation)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func systemAlert() async -> Probe<SystemAlertProbeResponse> {
            guard let alertButton else { return .notAnswerable }
            return .value(SystemAlertProbeResponse(present: true, title: "写真", buttons: [alertButton]))
        }
        func snapshot() async throws -> SnapshotResponse {
            if let alertButton {
                return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                                        elements: [ElementInfo(ref: 1, type: "button", identifier: nil, label: alertButton, value: nil,
                                                               placeholder: nil, enabled: true,
                                                               frame: FTRect(x: 1, y: 1, width: 100, height: 40), depth: 0)],
                                        truncatedCount: 0)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                             elements: emptyTree ? [] : [ElementInfo(ref: 1, type: "textField", identifier: "f", label: "Hour", value: nil,
                                                                     placeholder: nil, enabled: true,
                                                                     frame: FTRect(x: 1, y: 1, width: 100, height: 40), depth: 0)],
                             truncatedCount: 0)
        }
        func tap(ref: Int) async throws { if let error { throw error } }
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws { if let error { throw error } }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private let runnerBody = "the field went away while it was being cleared (the screen changed"
        + " under it — for example a web view reloaded its content). Take a fresh snapshot and try again"

    func testFieldWentAwayIsRewrittenForTheDSLAndNamesTheEmptyTree() async {
        let driver = ThrowingDriver()
        driver.error = DriverError.badResponse(status: 422, body: runnerBody)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let text = await executor.driverFailureText(for: driver.error!)
        XCTAssertFalse(text.contains("fresh snapshot"), text)
        XCTAssertFalse(text.contains("web view"), text)
        XCTAssertTrue(text.contains("0 elements"), "直後の木が空だった事実を言う: \(text)")
        driver.emptyTree = false
        let withTree = await executor.driverFailureText(for: driver.error!)
        XCTAssertFalse(withTree.contains("0 elements"), "木が空でなければ言わない: \(withTree)")
    }

    /// 対照: 他の 422 は素通し(整形の対象はこの1文だけ)
    func testOtherDriverErrorsAreUnchanged() async {
        let driver = ThrowingDriver()
        let error = DriverError.badResponse(status: 422, body: "something else")
        let text = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).driverFailureText(for: error)
        XCTAssertEqual(text, "execution error: " + error.localizedDescription)
    }

    /// pressEnter の 422 は「The driver returned an error (422):」の包みを外して本文(事実 → 次の行に対処)をそのまま出す。他のコマンドは従来どおり
    func testPressEnterRefusalDropsTheDriverWrapper() async {
        let driver = ThrowingDriver()
        let error = DriverError.argumentRejected(detail: "did not press Enter: no Return key; nothing was sent.\nClose the keyboard with the app's own control (a toolbar Done button).")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let text = await executor.driverFailureText(for: error, step: FlowStep(action: "pressEnter"))
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "execution error: did not press Enter: no Return key; nothing was sent.", text)
        XCTAssertTrue(lines[1].hasPrefix("Close the keyboard"), text)
        let other = await executor.driverFailureText(for: error, step: FlowStep(action: "tap"))
        XCTAssertTrue(other.contains("The driver returned an error (422)"), other)
    }

    func testSystemAlertBlockedInLandscapeAddsTheRotateRemedy() async {
        let driver = ThrowingDriver()
        let error = DriverError.systemAlertBlocked(detail: "a system alert is in front of the app")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        driver.orientation = .landscape
        let landscape = await executor.driverFailureText(for: error)
        XCTAssertTrue(landscape.contains("rotateTo(.portrait)"), landscape)
        driver.orientation = .portrait
        let portrait = await executor.driverFailureText(for: error)
        XCTAssertFalse(portrait.contains("rotateTo"), "縦向きには言わない: \(portrait)")
    }

    /// 横向きで、対象がアラートのボタンなら「先に閉じよ」を言わず事実 → 対処にする。対照: 対象がアラートのボタンでなければ従来の文
    func testLandscapeTapOnTheAlertsOwnButtonStatesTheFactFirst() async {
        let driver = ThrowingDriver()
        driver.orientation = .landscape
        driver.alertButton = "許可しない"
        let error = DriverError.systemAlertBlocked(detail: "a system alert is in front of the app. Close it first by tapping one of its buttons")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let own = await executor.driverFailureText(
            for: error, step: FlowStep(action: "tap", locator: FlowLocator(label: "許可しない")))
        XCTAssertFalse(own.contains("Close it first"), own)
        XCTAssertTrue(own.components(separatedBy: "\n")[0].contains("cannot be pressed"), own)
        XCTAssertTrue(own.components(separatedBy: "\n").dropFirst().joined().contains("rotateTo(.portrait)"), own)
        let other = await executor.driverFailureText(
            for: error, step: FlowStep(action: "tap", locator: FlowLocator(label: "別のボタン")))
        XCTAssertTrue(other.contains("Close it first"), other)
    }

    /// 縦向きでも、対象がアラートのボタンなら「先に閉じよ」を言わない。縦向きに rotateTo を促さず、はみ出しの対処を言う
    func testPortraitTapOnTheAlertsOwnButtonDoesNotSayCloseItFirst() async {
        let driver = ThrowingDriver()
        driver.orientation = .portrait
        driver.alertButton = "許可しない"
        let error = DriverError.systemAlertBlocked(detail: "a system alert is in front of the app. Close it first by tapping one of its buttons")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let own = await executor.driverFailureText(
            for: error, step: FlowStep(action: "tap", locator: FlowLocator(label: "許可しない")))
        XCTAssertFalse(own.contains("Close it first"), own)
        XCTAssertFalse(own.contains("rotateTo(.portrait)"), own)
        XCTAssertTrue(own.components(separatedBy: "\n").dropFirst().joined().contains("iosAlertHandler"), own)
        let other = await executor.driverFailureText(
            for: error, step: FlowStep(action: "tap", locator: FlowLocator(label: "別のボタン")))
        XCTAssertTrue(other.contains("Close it first"), other)
    }

    /// 登録が一致して押しが失敗した回の横向きの対処は、登録を勧めない(登録の無い断りは勧めたまま)
    func testRegisteredPressFailureInLandscapeDoesNotSuggestRegistering() async {
        let driver = ThrowingDriver()
        driver.orientation = .landscape
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        executor.lastAlertPressFailure = SystemUIGate.PressFailure(label: "許可しない", reason: "HTTP 422", mayHaveLanded: false)
        let registered = await executor.alertGateFailureMessage(covering: "写真", actualButtons: ["許可しない"], frontTitle: nil, pressedTitle: nil)
        XCTAssertTrue(registered.contains("rotateTo(.portrait)"), registered)
        XCTAssertTrue(registered.hasSuffix(SystemUIGate.raiseInPortrait), registered)
        XCTAssertFalse(registered.contains("register iosAlertHandler"), registered)
        let unregistered = await executor.driverFailureText(for: DriverError.systemAlertBlocked(detail: "an alert"))
        XCTAssertTrue(unregistered.contains(SystemUIGate.registerOrRaiseInPortrait), unregistered)
    }

    /// ランナーの文との一致(整形が静かに効かなくなるのを防ぐ。ランナーの文を直したらここも直す)
    /// 裏のアプリにも同じ名前のボタンがある = 撃ったのはそちら。横向きの対処は横向きのときだけ
    func testSameNameInTheAppIsSaidAndLandscapeOnlyInLandscape() async {
        let app = ThrowingDriver(), system = ThrowingDriver()
        app.alertButton = "続ける"
        system.alertButton = "続ける"
        let error = DriverError.systemAlertBlocked(detail: "blocked")
        let executor = StepExecutor(driver: app, fallbackDriver: system, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "続ける"))
        app.orientation = .portrait
        let portrait = await executor.driverFailureText(for: error, step: step)
        XCTAssertTrue(portrait.contains(SystemUIGate.sameNameInAppFact), portrait)
        XCTAssertTrue(portrait.contains(SystemUIGate.sameNameInAppRemedy), portrait)
        XCTAssertFalse(portrait.contains("landscape"), portrait)
        app.orientation = .landscape
        let landscape = await executor.driverFailureText(for: error, step: step)
        XCTAssertTrue(landscape.contains(SystemUIGate.landscapeAlertFact), landscape)
    }

    /// 対照: 裏に無ければ「裏にもある」と言わない
    func testAlertOnlyButtonDoesNotClaimASameNameInTheApp() async {
        let app = ThrowingDriver(), system = ThrowingDriver()
        system.alertButton = "続ける"
        let executor = StepExecutor(driver: app, fallbackDriver: system, isAndroid: false, tunables: RunTunables())
        let text = await executor.driverFailureText(for: DriverError.systemAlertBlocked(detail: "blocked"),
                                                    step: FlowStep(action: "tap", locator: FlowLocator(label: "続ける")))
        XCTAssertTrue(text.contains("on a button of"), text)
        XCTAssertFalse(text.contains(SystemUIGate.sameNameInAppFact), text)
    }

    func testRunnerStillSaysTheSentenceTheRewriteMatches() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains(FieldClearRefusal.fieldWentAwayPrefix), "Runner の requirePresent の文が変わった")
    }

    /// 起動していない Simulator への接続拒否・応答なしは、ランナーの停止を推測する前に事実(起動していない)を先頭に言う。起動中・読めない・実機・他の失敗は従来の文
    func testNotBootedSimulatorIsStatedFirstForConnectionFailures() async {
        let driver = ThrowingDriver()
        let ctx = DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false)
        let refused = DriverError.bridgeConnectionRefused(context: ctx, detail: "Could not connect to the server.")
        let unreachable = DriverError.bridgeUnreachable(context: ctx, detail: "")
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        executor.simulatorStateReader = { SimulatorBootState.Reading(name: "iPhone 17", state: "Shutdown") }
        for error in [refused, unreachable] {
            let text = await executor.driverFailureText(for: error)
            XCTAssertTrue(text.hasPrefix("execution error: The Simulator iPhone 17 is not booted (state: Shutdown)"), text)
        }
        let other = await executor.driverFailureText(for: DriverError.badResponse(status: 500, body: "x"))
        XCTAssertFalse(other.contains("not booted"), other)

        executor.simulatorStateReader = { SimulatorBootState.Reading(name: "iPhone 17", state: "Booted") }
        let booted = await executor.driverFailureText(for: refused)
        XCTAssertEqual(booted, "execution error: " + refused.localizedDescription)
        executor.simulatorStateReader = { nil }
        let unreadable = await executor.driverFailureText(for: refused)
        XCTAssertEqual(unreadable, "execution error: " + refused.localizedDescription)

        executor.simulatorStateReader = { SimulatorBootState.Reading(name: "iPhone 17", state: "Shutdown") }
        let physical = DriverError.bridgeConnectionRefused(
            context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: true), detail: "")
        let physicalText = await executor.driverFailureText(for: physical)
        XCTAssertFalse(physicalText.contains("not booted"), physicalText)
    }
}
