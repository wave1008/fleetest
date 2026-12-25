// 対象アプリが前面にいない(止まっている・背面)間の rotate は、付け直し(activate)も不在の断りも通さず、そのままランナーの
// /rotate(端末の向きだけを変える)を撃つ。home() の後に付け直すと背面のアプリを黙って前面へ戻していた

import XCTest
@testable import FTBridgeClient
import FTCore

final class AppAttachDriverRotateWithoutAppTests: XCTestCase {
    private static let target = "com.example.target"

    private func status(session: String) -> String {
        #"{"ready":true,"device":"iPhone","osVersion":"27.0","sessionBundleID":"\#(session)"}"#
    }

    private func driver(_ stub: RecordingStubServer) -> AppAttachDriver {
        AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost, bundleID: Self.target, physicalUDID: nil)
    }

    func testRotateDoesNotActivateWhileTheAppIsNotInTheForeground() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"foreground":false}"#, for: "POST /appstate")
        stub.setResponse(status: 200, body: status(session: "com.apple.springboard"), for: "GET /status")
        stub.setResponse(status: 200, body: #"{"orientation":"landscape","unconfirmed":"the runner could not check"}"#,
                         for: "POST /rotate")
        let driver = driver(stub)
        // 止めたアプリの断り(revivalRefusal)・不在の断り(appIsRunning = false)があっても、回転は通る
        driver.revivalRefusal.withLock { $0 = { "stopped" } }
        driver.appIsRunning.withLock { $0 = { _ in false } }

        let settled = try await driver.rotate(to: .landscape)

        XCTAssertEqual(settled, .landscape)
        XCTAssertFalse(stub.paths.contains("POST /session"), "付け直した(activate / attach): \(stub.paths)")
        XCTAssertTrue(stub.paths.contains("POST /rotate"), "\(stub.paths)")
        XCTAssertEqual(driver.consumeRotationUnconfirmed(), "the runner could not check", "ランナーの理由をそのまま運ぶ")
        XCTAssertNil(driver.consumeRotationUnconfirmed(), "読んだら捨てる")
    }

    /// ランナーが理由を載せなかったときも、付け直さなかった事実はホストが言う(セッションが SpringBoard のままのランナー)
    func testHostSuppliesTheReasonWhenTheRunnerSaysNothing() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"foreground":false}"#, for: "POST /appstate")
        stub.setResponse(status: 200, body: status(session: "com.apple.springboard"), for: "GET /status")
        stub.setResponse(status: 200, body: #"{"orientation":"portrait"}"#, for: "POST /rotate")
        let driver = driver(stub)
        driver.appIsRunning.withLock { $0 = { _ in false } }

        _ = try await driver.rotate(to: .portrait)

        XCTAssertEqual(driver.consumeRotationUnconfirmed(), RotateResponse.appNotInForegroundReason)
    }

    /// 対象の `/appstate` が false と言うだけ(プロセスは居る・ホーム画面とも言えない)では付け直しを外さない。
    /// セッション外の proxy の state は実機で前面のアプリにも false を返す(handleAppState)= 外すと向きを確かめずに緑になる
    func testAForegroundFalseAloneStillAttaches() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        // この stub は bundleID を問わず同じ答え = SpringBoard も前面ではない
        stub.setResponse(status: 200, body: #"{"foreground":false}"#, for: "POST /appstate")
        stub.setResponse(status: 200, body: status(session: "com.apple.springboard"), for: "GET /status")
        stub.setResponse(status: 200, body: #"{"orientation":"landscape"}"#, for: "POST /rotate")
        let driver = driver(stub)
        driver.appIsRunning.withLock { $0 = { _ in true } }

        _ = try? await driver.rotate(to: .landscape)

        XCTAssertNil(driver.consumeRotationUnconfirmed(), "前面外と確かめていないのに確かめを外した")
        XCTAssertTrue(stub.paths.contains("POST /session"), "付け直していない: \(stub.paths)")
    }

    /// 対照: 前面にいて、セッションが別のアプリを指すときは付け(`/session` を撃つ)、理由は無い
    func testRotateStillAttachesWhileTheAppIsInTheForeground() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"foreground":true}"#, for: "POST /appstate")
        stub.setResponse(status: 200, body: status(session: "com.apple.springboard"), for: "GET /status")
        stub.setResponse(status: 200, body: #"{"orientation":"landscape"}"#, for: "POST /rotate")
        let driver = driver(stub)

        _ = try await driver.rotate(to: .landscape)

        XCTAssertTrue(stub.paths.contains("POST /session"), "前面にいるのに付けていない: \(stub.paths)")
        XCTAssertNil(driver.consumeRotationUnconfirmed())
    }

    /// 判定そのもの: プロセスが居ない、または対象が前面でないと答えホーム画面が前面のときだけ前面外と言う
    func testOutOfForegroundNeedsTheProcessGoneOrTheHomeScreenInFront() {
        XCTAssertTrue(AppAttachDriver.outOfForeground(processRunning: false, targetForeground: nil, homeScreenInFront: nil))
        XCTAssertTrue(AppAttachDriver.outOfForeground(processRunning: true, targetForeground: false, homeScreenInFront: true),
                      "ホーム画面が前面(home() の後)")
        XCTAssertFalse(AppAttachDriver.outOfForeground(processRunning: nil, targetForeground: false, homeScreenInFront: false),
                       "別のアプリ・スイッチャー・実機の proxy のずれ")
        XCTAssertFalse(AppAttachDriver.outOfForeground(processRunning: nil, targetForeground: false, homeScreenInFront: nil))
        XCTAssertFalse(AppAttachDriver.outOfForeground(processRunning: true, targetForeground: true, homeScreenInFront: true))
        XCTAssertFalse(AppAttachDriver.outOfForeground(processRunning: nil, targetForeground: nil, homeScreenInFront: true))
    }

    /// 前面と答えたら、プロセスの照会(5 秒上限)を撃たない
    func testForegroundAppSkipsTheProcessProbe() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"foreground":true}"#, for: "POST /appstate")
        stub.setResponse(status: 200, body: status(session: Self.target), for: "GET /status")
        stub.setResponse(status: 200, body: #"{"orientation":"landscape"}"#, for: "POST /rotate")
        let driver = driver(stub)
        let probed = LockedValue(0)
        driver.appIsRunning.withLock { $0 = { _ in probed.withLock { $0 += 1 }; return true } }

        _ = try await driver.rotate(to: .landscape)

        XCTAssertEqual(probed.withLock { $0 }, 0, "前面なのにプロセスを照会した")
    }

    /// 前面外と確かめられず付けられもしない(実機の proxy のずれ・別のアプリ)なら、断らずに従来どおり付け直して回す
    func testRotateFallsBackToReattachWhenNeitherInFrontNorConfirmedOut() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"foreground":false}"#, for: "POST /appstate")
        stub.setResponse(status: 200, body: status(session: "com.apple.springboard"), for: "GET /status")
        stub.setResponse(status: 200, body: #"{"orientation":"landscape"}"#, for: "POST /rotate")
        let driver = driver(stub)
        driver.appIsRunning.withLock { $0 = { _ in true } }

        let settled = try await driver.rotate(to: .landscape)

        XCTAssertEqual(settled, .landscape)
        XCTAssertTrue(stub.paths.contains("POST /rotate"), "\(stub.paths)")
        XCTAssertNil(driver.consumeRotationUnconfirmed())
    }
}
