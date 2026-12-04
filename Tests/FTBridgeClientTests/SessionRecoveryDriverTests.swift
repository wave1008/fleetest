// SessionRecoveryDriver の契約を検証する:
// - ref を使わない操作は 409 → activate → 再試行(1回だけ)
// - ref を使う操作は 409 → activate はするが再試行しない(refFrames クリアで別要素を操作しかねないため)
// - launch 前(lastBundleID なし)は回復せずそのまま再スロー
// - 再試行後も 409 なら無限ループせずそのまま再スロー

import XCTest
@testable import FTBridgeClient
@testable import FTCore

private final class FakeAppDriver: AppDriver {
    private(set) var activateCalls: [String] = []
    private(set) var snapshotCallCount = 0
    private(set) var tapRefCallCount = 0
    var snapshotBundleID: String?
    var snapshotElements: [ElementInfo] = []

    /// 呼び出し順ごとの成否(true=409 を throw)。尽きたら最後の値を繰り返す
    var snapshotShouldFail: [Bool] = []
    var tapRefShouldFail: [Bool] = []

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    var foreground = false
    /// 非 nil なら、この回数目(0 起点)以降の前面照会は true(起動途中のアプリが遅れて前面に来る形)
    var foregroundFromQuery: Int?
    private(set) var foregroundQueries = 0
    func isAppForeground(bundleID: String) async throws -> Bool {
        defer { foregroundQueries += 1 }
        return foreground || foregroundFromQuery.map { foregroundQueries >= $0 } == true
    }
    func launch(bundleID: String) async throws {}
    func activate(bundleID: String) async throws { activateCalls.append(bundleID) }
    private(set) var attachCalls: [String] = []
    func attach(bundleID: String) async throws { attachCalls.append(bundleID) }
    func openAppSwitcher() async throws {}
    func home() async throws {}
    func openURL(_ url: String, bundleID: String?) async throws {}

    private static let sessionLost = DriverError.badResponse(status: 409, body: "セッションがありません")

    func snapshot() async throws -> SnapshotResponse {
        defer { snapshotCallCount += 1 }
        if shouldFail(snapshotShouldFail, callCount: snapshotCallCount) { throw Self.sessionLost }
        return SnapshotResponse(sessionBundleID: snapshotBundleID,
                                screen: FTRect(x: 0, y: 0, width: 100, height: 100),
                                elements: snapshotElements, truncatedCount: 0)
    }

    func tap(ref: Int) async throws {
        defer { tapRefCallCount += 1 }
        if shouldFail(tapRefShouldFail, callCount: tapRefCallCount) { throw Self.sessionLost }
    }

    private func shouldFail(_ schedule: [Bool], callCount: Int) -> Bool {
        guard !schedule.isEmpty else { return false }
        return schedule[min(callCount, schedule.count - 1)]
    }

    func tap(x: Double, y: Double) async throws {}
    var typeError: Error?
    func type(ref: Int?, text: String) async throws { if let typeError { throw typeError } }
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
             pressSeconds: Double, durationSeconds: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func press(x: Double, y: Double, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    private(set) var terminateCallCount = 0
    var terminateShouldFail = false
    /// 非 nil なら terminate がこれを投げる(409 以外 = 届いたか分からない失敗の再現)
    var terminateError: Error?
    func terminate() async throws {
        terminateCallCount += 1
        if let terminateError { throw terminateError }
        if terminateShouldFail { throw Self.sessionLost }
    }

    private(set) var pressEnterCallCount = 0
    var pressEnterShouldFail: [Bool] = []
    func pressEnter() async throws {
        defer { pressEnterCallCount += 1 }
        if shouldFail(pressEnterShouldFail, callCount: pressEnterCallCount) { throw Self.sessionLost }
    }
}

final class SessionRecoveryDriverTests: XCTestCase {
    func testSnapshotRecoversAfterSingle409() async throws {
        let fake = FakeAppDriver()
        fake.snapshotShouldFail = [true, false]
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")

        _ = try await driver.snapshot()

        XCTAssertEqual(fake.activateCalls, ["com.example.app"])
        XCTAssertEqual(fake.snapshotCallCount, 2)
    }

    /// アプリのプロセスが居ないと確かめられたら activate(= 冷間起動)を撃たない。撃つと画面が最初に戻り、
    /// 呼び手は元の画面のつもりで次の操作を撃つ(誤った成功)
    func testDeadAppIsNotColdLaunchedByRecovery() async throws {
        let fake = FakeAppDriver()
        fake.snapshotShouldFail = [true, false]
        fake.tapRefShouldFail = [true]
        let driver = SessionRecoveryDriver(base: fake, appIsRunning: { _ in false }, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        do {
            _ = try await driver.snapshot()
            XCTFail("アプリが居ないのに回復して成功してはいけない")
        } catch {
            guard case DriverError.badResponse(409, let body) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(body.contains("is not running"), body)
        }
        do {
            try await driver.tap(ref: 1)
            XCTFail()
        } catch {
            guard case DriverError.badResponse(409, let body) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(body.contains("is not running"), body)
        }
        XCTAssertEqual(fake.activateCalls, [], "死んだアプリへ activate を撃たない")
        XCTAssertEqual(fake.snapshotCallCount, 1, "撃ち直さない")
    }

    /// 居る(true)・判定できない(nil)は従来どおり回復する(判定できないことで正当な回復を赤にしない)
    func testLiveOrUnknownAppStillRecovers() async throws {
        for answer in [true as Bool?, nil] {
            let fake = FakeAppDriver()
            fake.snapshotShouldFail = [true, false]
            let driver = SessionRecoveryDriver(base: fake, appIsRunning: { _ in answer }, openURLAttachWaitSeconds: nil)
            try await driver.launch(bundleID: "com.example.app")
            _ = try await driver.snapshot()
            XCTAssertEqual(fake.activateCalls, ["com.example.app"], "\(String(describing: answer))")
        }
    }

    /// **包む相手が in-app 自身のときは 409 を回復しない**(in-app の 409 は一時的な競合 = キーウィンドウ無し・
    /// フォーカス無し)。読み違えると activate を撃ち、本文を「ランナーのセッションが失われた」に差し替える
    func testConflictIsPassedThroughWhenTheBaseIsAnInAppBridge() async throws {
        let fake = FakeAppDriver()
        fake.snapshotShouldFail = [true, false]
        let driver = SessionRecoveryDriver(base: fake, readsConflictAsSessionLoss: false, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        do {
            _ = try await driver.snapshot()
            XCTFail("in-app の 409 は回復せずそのまま返るべき")
        } catch {
            guard case DriverError.badResponse(let status, let body) = error, status == 409 else {
                return XCTFail("409 の素通しを期待したが \(error) だった")
            }
            XCTAssertFalse(body.contains("runner session was lost"), body)
        }
        XCTAssertEqual(fake.activateCalls, [], "in-app へ activate を撃たない")
        XCTAssertEqual(fake.snapshotCallCount, 1)
    }

    /// terminateApp 後は回復対象にしない。残すと次の snapshot が activate でアプリを起動し直し、
    /// 明示的な terminate を黙って打ち消してしまう(セッション消失=障害 と 意図的な終了 は別物)。
    func testTerminateStopsRecoveryAndDoesNotRelaunch() async throws {
        let fake = FakeAppDriver()
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        try await driver.terminate()
        fake.snapshotShouldFail = [true, false]

        do {
            _ = try await driver.snapshot()
            XCTFail("terminate 後の 409 は回復せず再スローされるべき")
        } catch {
            // 止めた後は「まだ launch していない」の 409(driver-error)でなく、止めた事実を case で言う
            XCTAssertEqual(StepExecutor.failureKind(thrown: error), .appStoppedBySession, "\(error)")
            XCTAssertTrue(error is StoppedAppRefusal, "\(error)")
        }
        XCTAssertEqual(fake.activateCalls, [], "アプリを起動し直してはいけない")
        XCTAssertEqual(fake.snapshotCallCount, 1, "再試行してはいけない")
    }

    /// 対照: 一度も止めていない launch 前の 409 は従来どおり driver-error(止めた事実を言わない)
    func testPreLaunchStillSaysNoSessionNotStopped() async throws {
        let fake = FakeAppDriver()
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        fake.snapshotShouldFail = [true, false]
        do { _ = try await driver.snapshot(); XCTFail("409 を期待") } catch {
            XCTAssertEqual(StepExecutor.failureKind(thrown: error), .driverError, "\(error)")
        }
    }

    /// terminate の後の openURL は OS がアプリを起こす。前面に居ると観測できたら張り直して読む(張らないと「launch せよ」で赤になり、従うと
    /// 着地した画面を捨てる = 探索 11/27 phys F1・SE3 の実機)。前面に居ない(URL が別のアプリへ開いた)・宛先が無いなら張り直す相手を作らない
    func testOpenURLAfterTerminateReattachesToTheDestinationApp() async throws {
        let fake = FakeAppDriver()
        fake.foreground = true
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        try await driver.terminate()
        try await driver.openURL("myapp://x?tag=cold", bundleID: "com.example.app")
        fake.snapshotShouldFail = [true, false]
        _ = try await driver.snapshot()
        XCTAssertEqual(fake.activateCalls, ["com.example.app"])

        let bare = FakeAppDriver()
        let unnamed = SessionRecoveryDriver(base: bare, openURLAttachWaitSeconds: nil)
        try await unnamed.launch(bundleID: "com.example.app")
        try await unnamed.terminate()
        try await unnamed.openURL("https://example.com", bundleID: nil)
        bare.snapshotShouldFail = [true, false]
        do { _ = try await unnamed.snapshot(); XCTFail("宛先の無い openURL の後に張り直した") } catch {}
        XCTAssertEqual(bare.activateCalls, [])

        let elsewhere = FakeAppDriver()  // foreground = false: Safari 等が前面
        let other = SessionRecoveryDriver(base: elsewhere, openURLAttachWaitSeconds: nil)
        try await other.launch(bundleID: "com.example.app")
        try await other.terminate()
        try await other.openURL("https://example.com", bundleID: "com.example.app")
        elsewhere.snapshotShouldFail = [true, false]
        do { _ = try await other.snapshot(); XCTFail("前面に居ないアプリへ張り直した(冷間起動になる)") } catch {}
        XCTAssertEqual(elsewhere.activateCalls, [])
    }

    /// openURL はアプリを起こしうる。撃った直後の前面照会が false(起動途中)でも「このセッションが止めた」と言い続けない
    /// (言うと起動したアプリへの読みが StoppedAppRefusal になる)。素の launch 前の 409 と同じ扱いに戻る
    func testOpenURLAfterTerminateDropsTheStoppedClaimEvenWhenNotYetForeground() async throws {
        let fake = FakeAppDriver()  // foreground = false(起動途中)
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        try await driver.terminate()
        try await driver.openURL("myapp://x", bundleID: "com.example.app")
        fake.snapshotShouldFail = [true, false]
        do { _ = try await driver.snapshot(); XCTFail("409 を期待") } catch {
            XCTAssertFalse(error is StoppedAppRefusal, "\(error)")
            // 張らなかった理由(openURL の直後の前面照会の答え)を文に残す
            XCTAssertTrue("\(error)".contains("after openURL to com.example.app, the check whether it was in the foreground"), "\(error)")
            XCTAssertTrue("\(error)".contains("answered false"), "\(error)")
        }
    }

    /// terminate が 409 で失敗しても(アプリが既に落ちていた)回復対象から外す。残すと次の snapshot の回復が
    /// 止めようとしたアプリを activate で起こし直す
    func testFailedTerminateAlsoStopsRecovery() async throws {
        let fake = FakeAppDriver()
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        fake.terminateShouldFail = true
        do { try await driver.terminate(); XCTFail("409 は呼び手へ返るべき") } catch {}
        fake.snapshotShouldFail = [true, false]
        _ = try? await driver.snapshot()
        XCTAssertEqual(fake.activateCalls, [], "止めようとしたアプリを起こし直してはいけない")
    }

    /// 止めたアプリをもう一度止める terminate はランナーが 409 を返しても no-op の成功。launch し直した後や、
    /// 一度も止めていないセッションの 409 は従来どおり呼び手へ返す
    func testSecondTerminateAfterStopIsNoOpButOtherConflictsStillThrow() async throws {
        let fake = FakeAppDriver()
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        try await driver.terminate()
        fake.terminateShouldFail = true
        try await driver.terminate()
        XCTAssertEqual(fake.terminateCallCount, 2, "2回目も撃つ(ランナーに聞く)。409 だけを成功に読み替える")
        try await driver.launch(bundleID: "com.example.app")
        do { try await driver.terminate(); XCTFail("起動し直した後の 409 は呼び手へ返るべき") } catch {}
    }

    /// 届いたか分からない失敗(時間切れ)では控えを残す = アプリが生きていれば以後の 409 を回復できる
    func testTerminateTimeoutKeepsRecovery() async throws {
        let fake = FakeAppDriver()
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")
        fake.terminateError = URLError(.timedOut)
        do { try await driver.terminate(); XCTFail("時間切れは呼び手へ返るべき") } catch {}
        fake.snapshotShouldFail = [true, false]
        _ = try await driver.snapshot()
        XCTAssertEqual(fake.activateCalls, ["com.example.app"], "時間切れの後も回復する")
    }

    func testTapRefDoesNotRetryButRecoversSessionAndRethrows() async throws {
        let fake = FakeAppDriver()
        fake.tapRefShouldFail = [true]
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")

        do {
            try await driver.tap(ref: 1)
            XCTFail("409 を再スローするはず")
        } catch let DriverError.badResponse(status, _) {
            XCTAssertEqual(status, 409)
        }

        XCTAssertEqual(fake.activateCalls, ["com.example.app"],
                       "ref 操作でも次ステップ復帰のためセッションは張り直す")
        XCTAssertEqual(fake.tapRefCallCount, 1, "ref 操作は再試行しない")
    }

    func testNoRecoveryBeforeLaunch() async throws {
        let fake = FakeAppDriver()
        fake.snapshotShouldFail = [true]
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)

        do {
            _ = try await driver.snapshot()
            XCTFail("409 を再スローするはず")
        } catch let DriverError.badResponse(status, _) {
            XCTAssertEqual(status, 409)
        }

        XCTAssertTrue(fake.activateCalls.isEmpty, "launch 前は回復対象の bundleID が無い")
        XCTAssertEqual(fake.snapshotCallCount, 1, "再試行しない")
    }

    /// **launch 前の 409 は「何をすべきか」を返す**。ブリッジ側の 409 本文は
    /// 「ランナーが再起動したかもしれない」だが、実際には**まだ起動していない**ときにも出る
    /// (実機の MCP セッションで最初に ft_snapshot を撃つと必ずこれ)。原因の取り違えを防ぐ
    func testPreLaunch409SaysToLaunchFirst() async throws {
        let fake = FakeAppDriver()
        fake.snapshotShouldFail = [true]
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)

        do {
            _ = try await driver.snapshot()
            XCTFail("409 を再スローするはず")
        } catch let DriverError.badResponse(_, body) {
            XCTAssertTrue(body.contains("has not been launched"), body)
            XCTAssertTrue(body.contains("ft_launch"), "次の一手を出すこと: \(body)")
        }
    }

    /// type の途中でアプリが死んだ 500 は、アプリが居ないと確かめられたときだけ事実を添える(居る・不明は素通し)
    func testTypeFailureNamesTheDeadAppOnlyWhenItIsGone() async throws {
        for (answer, expectFact) in [(false as Bool?, true), (true, false), (nil, false)] {
            let fake = FakeAppDriver()
            fake.typeError = DriverError.badResponse(status: 500, body: "XCTest failure")
            let driver = SessionRecoveryDriver(base: fake, appIsRunning: { _ in answer }, openURLAttachWaitSeconds: nil)
            try await driver.launch(bundleID: "com.example.app")
            do {
                try await driver.type(ref: nil, text: "abc")
                XCTFail()
            } catch {
                guard case DriverError.badResponse(500, let body) = error else { return XCTFail("\(error)") }
                XCTAssertEqual(body.contains("is no longer running"), expectFact, body)
                XCTAssertTrue(body.hasPrefix("XCTest failure"), body)
            }
        }
    }

    /// ft_status が「死んだ」と「別アプリが前面」を分ける材料。口が無ければ判定しない(nil)
    func testAppProcessRunningAnswersThroughTheProbe() async {
        let gone = SessionRecoveryDriver(base: FakeAppDriver(), appIsRunning: { _ in false }, openURLAttachWaitSeconds: nil)
        let unknown = SessionRecoveryDriver(base: FakeAppDriver(), openURLAttachWaitSeconds: nil)
        let goneAnswer = await gone.appProcessRunning(bundleID: "com.example.app")
        let unknownAnswer = await unknown.appProcessRunning(bundleID: "com.example.app")
        XCTAssertEqual(goneAnswer, false)
        XCTAssertNil(unknownAnswer)
    }

    /// pressEnter は ref を使わない(フォーカス中要素へ作用する)ので tap(x:y:) と同じ扱い:
    /// 409 → activate → 1回だけ再試行する
    func testPressEnterRecoversAfterSingle409() async throws {
        let fake = FakeAppDriver()
        fake.pressEnterShouldFail = [true, false]
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")

        try await driver.pressEnter()

        XCTAssertEqual(fake.activateCalls, ["com.example.app"])
        XCTAssertEqual(fake.pressEnterCallCount, 2)
    }

    func testRetryAlsoFailingDoesNotLoop() async throws {
        let fake = FakeAppDriver()
        fake.snapshotShouldFail = [true, true]
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil)
        try await driver.launch(bundleID: "com.example.app")

        do {
            _ = try await driver.snapshot()
            XCTFail("再試行後も 409 ならそのまま再スローするはず")
        } catch let DriverError.badResponse(status, _) {
            XCTAssertEqual(status, 409)
        }

        XCTAssertEqual(fake.activateCalls, ["com.example.app"], "回復の発火は1回だけ")
        XCTAssertEqual(fake.snapshotCallCount, 2, "初回+再試行の2回で打ち切り")
    }

    /// RN のラッパー分離を畳むのは、自前描画(compose / flutter)と判っていないアプリだけ
    /// (判らないアプリには従来どおり畳む)。答えは同じプロセスの静的な控えから引く
    func testWrapperMergeIsSkippedOnlyForAppsKnownToBeSelfRendered() async throws {
        let frame = FTRect(x: 16, y: 251, width: 370, height: 431)
        let wrapper = ElementInfo(ref: 1, type: "Other", identifier: "list_rows", label: nil, value: nil,
                                  placeholder: nil, enabled: true, frame: frame, depth: 1)
        let scroll = ElementInfo(ref: 2, type: "ScrollView", identifier: nil, label: nil, value: nil,
                                 placeholder: nil, enabled: true, frame: frame, depth: 1, scrollable: true)
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("SRD-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app) }
        let bundleID = "com.example.selfrendered-\(UUID().uuidString)"
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleExecutable": "App", "CFBundleIdentifier": bundleID],
                                           format: .binary, options: 0).write(to: app.appendingPathComponent("Info.plist"))
        try Data("…SkikoUIView…".utf8).write(to: app.appendingPathComponent("App"))
        XCTAssertEqual(AppUIFrameworkQuery.staticAnswer(for: .init(platform: "ios", bundleID: bundleID,
                                                                   appPath: app.path, udid: nil, physical: true)).framework,
                       .compose)

        let fake = FakeAppDriver()
        fake.snapshotElements = [wrapper, scroll]
        fake.snapshotBundleID = bundleID
        let selfRendered = try await SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil).snapshot()
        XCTAssertEqual(selfRendered.elements.count, 2, "自前描画と判っているアプリの木を畳んだ")
        fake.snapshotBundleID = "com.example.unknown-\(UUID().uuidString)"
        let unknown = try await SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil).snapshot()
        XCTAssertEqual(unknown.elements.count, 1, "判らないアプリには従来どおり畳む")
        fake.snapshotBundleID = nil
        let noBundle = try await SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: nil).snapshot()
        XCTAssertEqual(noBundle.elements.count, 1)
    }

    /// openURL の直後はまだ前面に居なかった(実機の冷間起動)アプリが、次の 409 の時点で上限までに前面に来たら張って読み直す
    /// (409 = 撃つ前に断られた = 届いていない読みなので、撃ち直しは二重実行にならない)
    func testOpenedAppThatComesToTheForegroundLaterIsAttachedOnTheNext409() async throws {
        let fake = FakeAppDriver()
        fake.foregroundFromQuery = 3   // openURL の直後(0 回目)は false・待ちの 3 回目で前面
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: 2)
        try await driver.launch(bundleID: "com.example.app")
        try await driver.terminate()
        try await driver.openURL("myapp://x", bundleID: "com.example.app")
        fake.snapshotShouldFail = [true, false]
        _ = try await driver.snapshot()
        XCTAssertEqual(fake.attachCalls, ["com.example.app"], "前面に来たアプリへ張っていない")
        XCTAssertEqual(fake.activateCalls, [], "前面と観測しただけの相手へ activate を撃った(向け直しは attach)")
        XCTAssertEqual(fake.snapshotCallCount, 2)
    }

    /// ref の操作は張った後も撃ち直さず、「ランナーが再起動した」とは言わない(初めて張っただけ)
    func testRefOperationAfterOpenURLAttachesWithoutClaimingARunnerRestart() async throws {
        let fake = FakeAppDriver()
        fake.foregroundFromQuery = 1
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: 2)
        try await driver.openURL("myapp://x", bundleID: "com.example.app")
        fake.tapRefShouldFail = [true, false]
        do { try await driver.tap(ref: 3); XCTFail("撃ち直さずに 409 を返すはず") } catch {
            let text = "\(error)"
            XCTAssertTrue(text.contains("had not attached yet to com.example.app"), text)
            XCTAssertFalse(text.contains("runner may have restarted"), text)
        }
        XCTAssertEqual(fake.tapRefCallCount, 1, "ref の操作を撃ち直した")
        XCTAssertEqual(fake.attachCalls, ["com.example.app"])
        XCTAssertEqual(fake.activateCalls, [])
    }

    /// 上限まで待っても前面に来なければ従来どおり「launch せよ」で、待った事実を添える。待たない設定(MCP)は1回だけ聞く
    func testOpenedAppThatNeverComesForwardStillSaysNoSessionWithTheWait() async throws {
        let fake = FakeAppDriver()
        let driver = SessionRecoveryDriver(base: fake, openURLAttachWaitSeconds: 0.3)
        try await driver.launch(bundleID: "com.example.app")
        try await driver.terminate()
        try await driver.openURL("myapp://x", bundleID: "com.example.app")
        fake.snapshotShouldFail = [true]
        do { _ = try await driver.snapshot(); XCTFail("409 を期待") } catch {
            XCTAssertTrue("\(error)".contains("still not in the foreground after waiting 0.3s more"), "\(error)")
        }
        XCTAssertTrue(fake.activateCalls.isEmpty, "前面に居ないアプリを activate で起こした(冷間起動になりうる)")
        let once = FakeAppDriver()
        let mcp = SessionRecoveryDriver(base: once, openURLAttachWaitSeconds: nil)
        try await mcp.openURL("myapp://x", bundleID: "com.example.app")
        once.snapshotShouldFail = [true]
        let before = once.foregroundQueries
        do { _ = try await mcp.snapshot(); XCTFail("409 を期待") } catch {}
        XCTAssertEqual(once.foregroundQueries - before, 1, "待たない設定で聞き直しを繰り返した")
    }
}
