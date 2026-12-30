// FTRuntime+PerformCustom.swift
// performCustom・静止画の撮影・performScreenshot・debugCheckpoint。状態は FTRuntime.swift の FTDriveCore が持つ
import Foundation
import FTCore

extension FTDriveCore {
    /// XCUITest を通ってアラートに塞がれる操作のうち `FlowStep` を通らないもの。本体の先頭で
    /// `closeRegisteredAlert` を呼ぶ(tap と同じ門)
    static let alertGatedCommands: Set<String> = ["home", "back", "appSwitcher", "tapAppIcon"]
    /// 任意の async 処理を 1 ステップとして実行・記録する(launch / procedure / wait 等)。
    /// launchTiming は launchApp/restartApp だけが渡す(body 完了後に読む actionMs/waitMs 取得元。
    /// 他の呼び出しは既定 nil = durationMs のみ)。
    /// isAssertion は **appIs だけ** true(FlowStep を持たない唯一の検証コマンドで、
    /// 渡さないと verify も expectation も「検証0本」と数えてしまう)
    /// paced は**それ自体が操作でない**ステップだけ false(wait = 眠るだけ / doUntilTrue・procedure =
    /// 入れ物で、中の操作が各自で待つ。true だと入れ物の前と中の最初の操作の前で二重に待つ)
    @discardableResult
    func performCustom(description: String, command: String? = nil, launchedBundleID: String? = nil,
                       stoppedBundleID: String? = nil,
                       installedPackagePath: String? = nil,
                       relaunchedByURL: (() -> Bool)? = nil,
                       file: StaticString, line: UInt,
                       launchTiming: (() -> LaunchTiming?)? = nil,
                       isAssertion: Bool = false,
                       paced: Bool = true,
                       note: (() -> StepNote?)? = nil,
                       noteText: (() -> String?)? = nil,
                       trace: (() -> [StepTraceEntry])? = nil,
                       _ body: @escaping () async throws -> Void) -> StepResult.Status {
        let filePath = relativePath("\(file)")
        if isAssertion { noteAssertion() }
        debugCheckpoint(description: description, file: filePath, line: Int(line))
        // プロセスが入れ替わると壊れた絵が消えて確かめられなくなるので、その直前が区切り。afterEach の中は
        // ftRunAfterEach が入る前に確かめ済み(片付けの起動を崩壊の赤で飛ばさない)
        if let command, Self.processReplacingCommands.contains(command), rulePhase != "afterEach" {
            renderCollapseCheckpoint("before \(command)")
        }
        if scenarioAborted {
            let status = StepResult.Status.skipped(skipReason)
            recordStep(description: description, status: status, file: filePath, line: Int(line),
                       command: command)
            return status
        }
        if let refused = refuseDeviceCommandInRunHook(command: command, description: description, file: filePath, line: Int(line)) { return refused }
        if dryRun {
            // durationMs を必ず付与する理由は perform() 内の同種コメント参照
            let clock = ContinuousClock()
            let start = clock.now
            recordStep(description: description, status: .passed,
                       file: filePath, line: Int(line),
                       durationMs: DurationConversion.milliseconds(clock.now - start),
                       command: command)
            return .passed
        }

        // appIs(検証)の前には待たない(perform と同じ理由)
        let pacingMs = isAssertion || !paced ? nil : paceBeforeOperation()
        // launch/wait/procedure 等は画面を変え得る → occlusion-guard のスクショ再利用を無効化
        executor.invalidateScreenshotCache()
        // launch 系の直後は OS のアラート(通知・ATT・権限)が出やすい。登録の無い run でも
        // **次の触る操作で1回だけ**前面を確かめる(StepExecutor.systemAlertProbePending)
        if let command, ["launchApp", "restartApp", "clearAppData", "installApp"].contains(command) {
            executor.noteAppLaunched(bundleID: launchedBundleID)
        }
        // 画面を移すコマンドの後は、その前の tap の記録を失敗の注記に使わない(back() で tap の前の画面へ戻ると木が
        // tap の前と同じになり「直前の tap は画面を変えなかった」と事実と逆を言った)。wait / procedure は消さない
        if let command, Self.screenMovingCommands.contains(command) { executor.forgetLastInteraction() }
        // home / アプリの切り替え・終了の後は、意図して別の面に居るかもしれない(scrollToEdge の「始める前に前面を離れていた」の基準を捨てる)。
        // clearAppData もアプリを止める = terminateApp と同じ扱い(残すと止めたアプリの notExist が「動いていない」の門で赤になり、terminateApp の後だけ注記つきの緑 = 合否が割れた)
        if let command, ["home", "appSwitcher", "tapAppIcon", "terminateApp", "removeApp", "clearAppData"].contains(command) {
            executor.launchedBundleID = nil
            // 自分で選んだ移動の後の前面を、前の openURL の配送のせいにしない(openURL の注記の印を落とす)
            executor.noteOpenedURLSentWithoutPackage(false)
        }
        // アプリを離れる・止める・URL で遷移する操作でキーボードは消える: 直前の type の出現待ちの印を持ち越さない
        if let command, Self.keyboardDismissingCommands.contains(command) { executor.clearTypeKeyboardMarks() }
        // スイッチャーが前面の間はアプリへのステップを断る(StepExecutor.appSwitcherRefusal)。前面を替えるコマンドで落とす
        if let command {
            if command == "appSwitcher" { executor.noteAppSwitcher(opened: true) }
            // back() の印は本体が撃った後に立てる(CommandsAppControl.back。ここで立てると本体の門が先に落とす)
            if ["home", "appSwitcher", "tapAppIcon", "openURL"].contains(command) { executor.noteAppMayHaveLeft(true) }
            if command == "openURL" { executor.noteOpenedURL() }
            // 前面へ出すコマンドだけで落とす(clearAppData / installApp は前面へ出さない)
            // 止めた・消した後は「自分で止めたアプリ」の扱い(appStoppedBySession)へ渡す
            if ["launchApp", "restartApp", "terminateApp", "removeApp"].contains(command) { executor.noteAppMayHaveLeft(false) }
            if ["home", "tapAppIcon", "terminateApp", "removeApp", "launchApp", "restartApp", "clearAppData", "installApp"]
                .contains(command) { executor.noteAppSwitcher(opened: false) }
        }
        // 画面を自分で選んだ後は、起動前の前面の確かめをしない(StepExecutor.unlaunchedAppRefusal。back は確かめる側)
        if let command, ["launchApp", "restartApp", "home", "appSwitcher", "tapAppIcon", "openURL", "terminateApp", "removeApp",
                               "clearAppData"].contains(command) { executor.noteScenarioChoseScreen() }
        // 上の一覧のうち、アプリを前面へ出すものだけ(起動の前の絵を控える対象)
        let launches = command == "launchApp" || command == "restartApp"
        if launches { appLaunchedInThisProcess = true }
        if !isAssertion { captureStillFrameBeforeFirstAction() }
        let clock = ContinuousClock()
        let start = clock.now
        let lifeBeforeLaunch = appUnderTestLife
        let result = FTSync.runThrowing { [executor, launches] in
            // 起動の前の絵を控える(StepExecutor.recordPreLaunchFrame)。**body より前**でなければ意味が無い
            if launches { await executor.recordPreLaunchFrame() }
            try await body()
        }
        let elapsedMs = DurationConversion.milliseconds(clock.now - start)
        let status: StepResult.Status
        // 素性は**エラーの型**から採る(文言一致で仕分けない。StepFailureKind.of(thrown:))
        var failureKind: StepFailureKind?
        switch result {
        case .success:
            status = .passed
        case .failure(var error):
            // back は FlowStep を通らないので、背面のアプリの帰属をここで付ける(ステップの catch・ifCanSelect と同じ関数)。
            // home / tapAppIcon / launchApp は背面からも撃つ手 = 「先にアプリを前面へ」は当てはまらないので通さない
            if command == "back" {
                let thrown = error
                error = FTSync.run({ [executor] in await executor.attributingBackgroundedApp(thrown) }) ?? thrown
            }
            // XCUITest を通る操作の断りは「登録すれば閉じる」と言う。登録している人にはそう言わない
            if let command, Self.alertGatedCommands.contains(command) { error = executor.alertRegistrationNoted(error) }
            status = .failed(error.localizedDescription)
            failureKind = StepFailureKind.of(thrown: error)
        case nil:
            status = .failed("the operation timed out (\(Int(FTSync.commandTimeout))s)")
            failureKind = .timeout
        }
        if case .passed = status, let command {
            if stopsAppUnderTest(command: command, stoppedBundleID: stoppedBundleID) {
                executor.appUnderTestLife.noteStopped(by: command)
            } else if Self.stoppingCommands.contains(command) {
                // 別のアプリを止めた: 対象アプリの生死の記録は動かさない
                if let stoppedBundleID { otherAppsStopped.insert(stoppedBundleID) }
            } else if ["launchApp", "restartApp"].contains(command), launchedBundleID == appBundleID {
                executor.appUnderTestLife.noteLaunched()
            } else if command == "installApp" {
                // removeApp の後の入れ直し: 案内が「入れ直せ」を繰り返さない(起動はしていないので止めたまま)
                // 入れたのが対象アプリと分かるときだけ(別のアプリ・パスから ID を引けないときは入れ直し済みにしない)
                let installedID = installedPackagePath.flatMap {
                    ReinstallPackageCheck.packageIdentifier(path: InstallPackagePath.expanded($0))
                }
                executor.appUnderTestLife.noteReinstalled(installedPackageID: installedID, targetBundleID: appBundleID)
            }
        }
        // 起こし直した(失敗した起動も含む = 起動で落ちた形は疑う)
        if launches, let launchedBundleID {
            otherAppsStopped.remove(launchedBundleID)
            if failureKind == .argumentRejected {
                launchRefusedApps.insert(launchedBundleID)
            } else {
                launchRefusedApps.remove(launchedBundleID)
            }
        }
        let timing = launchTiming?()
        // installApp は成否によらず控える(途中まで入れ直せばアプリは止まる)
        if command == "installApp" { installedSinceAppLaunch = true }
        // openURL は起こし直した回だけ「対象アプリを起こした」に数える
        let openedByRelaunch = relaunchedByURL?() == true
        let startedBundleID = openedByRelaunch ? appBundleID : launchedBundleID
        if case .passed = status, appAbsentBeforeCommand == nil,
           UnobservedAppProcessLoss.shouldNoteAbsentBeforeLaunch(
               command: command, launchedBundleID: startedBundleID, target: appBundleID,
               lifeBeforeLaunch: lifeBeforeLaunch, installedSinceLaunch: installedSinceAppLaunch,
               bridgeRefused: openedByRelaunch || timing?.inAppBridgeRefusedBeforeLaunch == true) {
            appAbsentBeforeCommand = command
        }
        if case .passed = status, startedBundleID == appBundleID,
           command == "launchApp" || command == "restartApp" || openedByRelaunch { installedSinceAppLaunch = false }
        // note は perform() の driverFallback と同じく note 欄で運ぶ。StepNote.notes へも積むのは
        // perform() の heldValue と同じ理由(run 横断で率を見たい注記は notes: 経由にする)
        let resolvedNote = note?()
        recordStep(description: description, status: status, file: "\(file)", line: Int(line),
                   launchedBundleID: launchedBundleID, stoppedBundleID: stoppedBundleID,
                   durationMs: elapsedMs, actionMs: timing?.actionMs, waitMs: timing?.waitMs,
                   pacingMs: pacingMs, at: ISO8601Millis.string(from: Date()),
                   notes: resolvedNote.map { [$0] } ?? [], trace: trace?() ?? [],
                   command: command, failureKind: failureKind, shownNote: noteText?() ?? resolvedNote?.text)
        captureStillFrameIfRecording(changedScreen: !isAssertion, status: status)

        if case .failed(let reason) = status {
            var alertInFront = false
            if let command, Self.alertGatedCommands.contains(command) {
                let executor = self.executor
                alertInFront = FTSync.run { await executor.systemAlertIsInFront() } ?? false
            }
            handleFailure(stepDescription: description, reason: reason, systemAlertPresent: alertInFront,
                          failureKind: failureKind)
        }
        return status
    }

    /// 静止画方式で録画中に、画面を変え得たステップ(操作)か失敗したステップの直後に1枚撮る
    /// (StillFrameRecorder が停止時に mp4 へまとめる)。検証だけのステップは画面を変えないので撮らない
    /// (1枚 約 50ms = SE3 実測。ステップごとに払う)。**recordStep の外で呼ぶ** —— recordStep は
    /// stateLock を持ったまま走るので、その中でデバイスを待たない
    func captureStillFrameIfRecording(changedScreen: Bool, status: StepResult.Status) {
        var failed = false
        if case .failed = status { failed = true }
        guard changedScreen || failed else { return }
        captureStillFrame()
    }

    /// 最初の操作の**直前**に1回だけ撮る。撮らないと動画は最初の操作の「後」の絵から始まり、
    /// 操作する前の画面(起動直後など)が残らない。シナリオ開始時ではなくここで撮るのは、開始から
    /// 最初の操作までの準備(launch 待ち等)の間の絵より、操作の直前の絵のほうが役に立つため(ユーザー決定)
    func captureStillFrameBeforeFirstAction() {
        guard stillFrameCapture != nil, !capturedBeforeFirstAction else { return }
        capturedBeforeFirstAction = true
        captureStillFrame()
    }

    private func captureStillFrame() {
        guard let stillFrameCapture else { return }
        let driver = self.driver
        let requestedAt = Date()
        guard let png = FTSync.run({ try? await driver.screenshot() }) ?? nil else { return }
        stillFrameCapture.save(png, at: requestedAt)
    }

    /// screenshot コマンドの実体。performCustom を使わないのは、取得した Data をこのステップの
    /// 記録へ添付する必要があるため(performCustom の body は Void しか返せない)
    @discardableResult
    func performScreenshot(filename: String?, file: StaticString, line: UInt) -> StepResult.Status {
        let filePath = relativePath("\(file)")
        let label = Self.screenshotLabel(filename: filename, index: stepCounter + 1)
        let description = "screenshot \"\(label)\""
        debugCheckpoint(description: description, file: filePath, line: Int(line))
        if scenarioAborted {
            let status = StepResult.Status.skipped(skipReason)
            recordStep(description: description, status: status, file: filePath, line: Int(line), command: "screenshot")
            return status
        }
        if let refused = refuseDeviceCommandInRunHook(command: "screenshot", description: description, file: filePath, line: Int(line)) { return refused }
        if dryRun {
            recordStep(description: description, status: .passed, file: filePath, line: Int(line),
                       command: "screenshot")
            return .passed
        }

        executor.invalidateScreenshotCache()
        let driver = self.driver
        // **画面全体を撮れる XCUITest を先に使う**(失敗時の証跡 `handleFailure` と同じ順)。inapp-boost モードの主ドライバ(in-app)の
        // 絵はアプリ自身の window だけで、キーボードもシステムアラートも写らない = レポートの絵が実際の画面と違った。
        // 撮れなければ主ドライバへ落ちる。fallbackDriver が無い(Android・in-app 単独)なら主ドライバのまま。
        // 画像判定の絵は別の口で、覆いがあると分かっているときだけ画面全体を撮る(StepExecutor.judgmentScreenshot)
        let wholeScreen = executor.fallbackDriver
        let clock = ContinuousClock()
        let start = clock.now
        let result = FTSync.runThrowing { () async throws -> Data in
            func capture() async throws -> Data {
                if let wholeScreen, let shot = try? await wholeScreen.screenshot() { return shot }
                return try await driver.screenshot()
            }
            do {
                return try await capture()
            } catch is UnreadableScreenshot {
                // 撮影は画面を変えない読みなので撮り直してよい。撮り直しても読めなければ、ほかの撮影失敗と同じく赤
                try await Task.sleep(for: Self.unreadableScreenshotRetryDelay)
                return try await capture()
            }
        }
        let elapsedMs = DurationConversion.milliseconds(clock.now - start)
        switch result {
        case .success(let data):
            recordStep(description: description, status: .passed, file: filePath, line: Int(line),
                      durationMs: elapsedMs, command: "screenshot", screenshotData: data, screenshotLabel: label)
            return .passed
        case .failure(let error):
            let status = StepResult.Status.failed(error.localizedDescription)
            let failureKind = StepFailureKind.of(thrown: error)
            recordStep(description: description, status: status, file: filePath, line: Int(line),
                      durationMs: elapsedMs, command: "screenshot", failureKind: failureKind)
            handleFailure(stepDescription: description, reason: error.localizedDescription, failureKind: failureKind)
            return status
        case nil:
            let reason = "the operation timed out (\(Int(FTSync.commandTimeout))s)"
            let status = StepResult.Status.failed(reason)
            recordStep(description: description, status: status, file: filePath, line: Int(line),
                      durationMs: elapsedMs, command: "screenshot", failureKind: .timeout)
            handleFailure(stepDescription: description, reason: reason, failureKind: .timeout)
            return status
        }
    }

    /// 空・途中で切れた絵が返ったとき、`screenshot()` が1回だけ撮り直す前の待ち。直後だと同じ瞬間の絵をまた求めるので間を置くだけの値
    /// (戻るまでの時間の実測は無い)。撮り直しも読めなければ失敗文がその理由を言う
    static let unreadableScreenshotRetryDelay: Duration = .milliseconds(500)

    private static func screenshotLabel(filename: String?, index: Int) -> String {
        let base = filename ?? "\(index)"
        return base.hasSuffix(".png") ? base : base + ".png"
    }

    /// 停止条件に合致したら paused イベントを流してブロックし、再開コマンドを待つ。
    /// stop コマンドはシナリオ中断(以降のステップは skipped)として扱う
    func debugCheckpoint(description: String, file: String, line: Int) {
        guard let debug = debugControl, !scenarioAborted else { return }
        let result = debug.checkpoint(file: file, line: line) {
            var event = ScenarioEvent(kind: "paused")
            event.scenario = scenarioID
            event.scene = withState { currentScene?.number }
            event.section = currentSection
            event.index = stepCounter + 1
            event.description = description
            event.file = file.isEmpty ? nil : file
            event.line = line == 0 ? nil : line
            emit(event)
        }
        if result == .abort {
            scenarioAborted = true
            stoppedByUser = true
            emit(.log("⏹ The scenario was aborted by the user"))
        }
    }
}
