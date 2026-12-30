// CommandsAppControl.swift
// アプリ制御・スクリーンショット・分岐(ifCanSelect/FTBranch)・共通ステップとライフサイクル。
// 操作コマンドと共通経路の解説は Commands.swift 冒頭のコメント参照。

import Foundation
import FTCore


// MARK: - アプリ制御

/// ブリッジ自身(`BridgeSelfApps`)を起動・データ消去・アンインストールの対象に指定したシナリオを、撃つ前に断る(撃つとブリッジが自滅する)。
/// app ID を取って操作する DSL コマンド(launchApp・restartApp・clearAppData・removeApp)は全部ここを通す
func refuseBridgeItself(command: String, bundleID: String) throws {
    guard BridgeSelfApps.isBridgeItself(bundleID) else { return }
    throw FTCommandError.message(
        "\(command): \(bundleID) is fleetest's own bridge, not an app under test — launching, wiping or removing it would"
        + " stop the bridge itself. Nothing was sent. Pass your app's bundle ID / package.")
}

/// 実機の clearAppData(入れ直し)を断る文言。nil = 通す。**止めるかは MCP と同じ判定(`blocksUninstall`)**で決め、ここは文言だけ
/// (MCP の `reinstallPackageRefusal` と同じ形)。入れ直し元はプロファイルの記録(呼び手が名指ししたものではない)= packageNamedByCaller: false
func clearAppDataReinstallRefusal(_ verdict: ReinstallPackageCheck, path: String, bundle: String) -> String? {
    guard verdict.blocksUninstall(packageNamedByCaller: false) else { return nil }
    switch verdict {
    case .ok: return nil
    case .simulatorBuild:
        return "clearAppData: the app was NOT uninstalled. The reinstall source \(path) is a Simulator build"
            + " (iphonesimulator SDK), which a physical device cannot install (invalid signature) — wiping"
            + " the data by reinstalling it would leave the app removed from the device. Set"
            + " \"appPathPhysical\" in the app profile to a device build."
    case .differentApp(let packageBundleID):
        return "clearAppData: the app was NOT uninstalled. The reinstall source \(path) is \(packageBundleID),"
            + " not \(bundle) — wiping \(bundle) would leave a different app installed in its place."
            + " Fix \"appPathPhysical\" in the app profile."
    case .unreadable:
        return "clearAppData: the app was NOT uninstalled. Could not read the bundle ID of the reinstall"
            + " source \(path), so it is not known to be \(bundle). Fix \"appPathPhysical\" in the app profile."
    }
}

/// 起動の内訳から立てる注記(launchApp / restartApp で共有。1つしか載せられないので、起こし直した事実を先に)
func launchNote(_ timing: LaunchTiming?) -> StepNote? {
    if timing?.relaunchedAfterUnconfirmedLaunch == true { return .launchRetriedAfterUnconfirmedProcess }
    return timing?.activatedBeforeForeground == true ? .launchActivatedBeforeForeground : nil
}

/// アプリを起動する(引数省略時は実行プロファイルのアプリ)。url を渡すと「起動 → URL 配送」を
/// 1ステップで行う(driver.openURL が再起動直後の warm な状態へそのまま届く)。
/// **配送は最初の画面が描かれてから**(`StepExecutor.awaitInteractiveUI` / LaunchURLReadiness): in-app の
/// launch はブリッジが答えた時点で返るので、JS が listener を登録する前に撃つと React Native は URL を捨てる
public func launchApp(_ appID: String? = nil, url: String? = nil,
                      file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "launchApp")
    let bundle = appID ?? core.appBundleID
    let driver = core.driver
    let description = url.map { "launch \(bundle) and open \($0)" } ?? "launch \(bundle)"
    var deliveredBeforeUI = false
    core.performCustom(description: description, command: "launchApp", launchedBundleID: bundle, file: file, line: line,
                       launchTiming: { driver.lastLaunchTiming },
                       note: {
                           if deliveredBeforeUI { return .launchURLBeforeInteractiveUI }
                           return launchNote(driver.lastLaunchTiming)
                       }) {
        try refuseBridgeItself(command: "launchApp", bundleID: bundle)
        try await driver.launch(bundleID: bundle)
        try await core.awaitDisplayReachedApp()
        if let url {
            deliveredBeforeUI = try await !core.executor.awaitInteractiveUI(
                timeoutMs: Int(core.defaultTimeout * 1000))
            try await driver.openURL(url, bundleID: bundle)
            // 開いた先が別のアプリなら前面を離れている。launchApp は印を落とす(FTRuntime の hook は本体より前)ので、
            // 配送の後に立て直す = 次のステップの前に前面かを聞き直す(StepExecutor.backgroundedAppRefusal)。立てないと停止した
            // in-app への読みが上限(約 45 秒)まで返らなかった(22周目 im4 F1・iultra F2: openURL の後は約 6 秒で断るのに約 50 秒)
            core.executor.noteAppMayHaveLeft(true)
            core.executor.noteOpenedURL()
        }
    }
    applyProfileOrientation(core, file: file, line: line)
}

/// 実行プロファイルの `orientation` を、launch(launchApp / restartApp)のたびに直後に撃つ。
/// 毎回撃つ理由: iOS inapp-boost の回転は scene への要求で、アプリを起動し直すと残らない(縦へ戻る)。
/// 向きが残る経路(Android の user_rotation 等)では同じ向きへの回転が重なるだけ。
/// シナリオの終わりには rotateTo の復元が最初の元の向きへ戻す(ドライバが元の向きを最初の1回だけ控える)。
/// 通常の `rotateTo` ステップとしてレポートに載る
func applyProfileOrientation(_ core: FTDriveCore, file: StaticString, line: UInt) {
    guard let orientation = core.profileOrientation else { return }
    rotateTo(orientation, file: file, line: line)
}

/// 起動済みのアプリへ URL(ディープリンク)を配送する。画面遷移を飛ばして目的の画面から
/// 始めるためのもの
public func openURL(_ url: String, file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "openURL")
    let driver = core.driver
    // package なしで配った回(Android。対象アプリに口が無い)の前面のアプリ。配送の後に1回読む(DR-303)
    let landing = LockedValue<(sentWithoutPackage: Bool, front: String?)>((false, nil))
    // 配送の前に in-app の接続が断られて起こし直した事実(UnobservedAppProcessLoss の材料)
    let relaunch = OpenURLRelaunchSink()
    core.performCustom(description: "openURL \"\(url)\"", command: "openURL",
                       relaunchedByURL: { relaunch.relaunchedAfterRefusal }, file: file, line: line,
                       note: {
                           if driver.lastActionNote?.hasPrefix(StepNote.openURLSessionNotRestoredPrefix) == true {
                               return .openURLSessionNotRestored
                           }
                           return landing.withLock { $0.sentWithoutPackage } ? .openURLSentWithoutPackage : nil
                       },
                       noteText: {
                           let state = landing.withLock { $0 }
                           guard state.sentWithoutPackage else { return nil }
                           return OpenURLLanding.sentWithoutPackageText(appUnderTest: core.appBundleID, front: state.front)
                       }) {
        landing.withLock { $0 = (false, nil) }
        try await OpenURLRelaunchSink.$current.withValue(relaunch) {
            try await driver.openURL(url, bundleID: core.appBundleID)
        }
        // 対象アプリに口が無く package なしで配った事実(`AndroidDriver.openURL` が載せる)と、そのとき前面に居るアプリを記録する。
        // 前面が対象アプリに戻るまでの肯定の読み・操作に注記が付く(`StepExecutor.noteOpenedURLLanding`)。合否は変えない
        // Android だけ読む(iOS の lastActionNote は note クロージャが読む `open-url-session-not-restored` の控えで、先に読むと消える)
        if core.platform == "android", driver.lastActionNote == StepNote.openURLSentWithoutPackageMarker {
            let front = (try? await driver.snapshot())?.sessionBundleID
            landing.withLock { $0 = (true, front) }
            core.executor.noteOpenedURLSentWithoutPackage(front != core.appBundleID)
            // 対象アプリに着いたと読めた回だけ帰属の基準にする(ブラウザ等に着いた回に控えると、続く送り・否定が「背面」で断られる)
            if front == core.appBundleID {
                core.executor.noteAppEnteredByURL(bundleID: core.appBundleID)
                core.noteAppUnderTestFoundRunning()
            }
        } else {
            core.executor.noteOpenedURLSentWithoutPackage(false)
            // Android の package つきの配送は対象アプリへ届く。iOS は着いた先を読めない(in-app の木は常に対象アプリを名乗る)ので控えない
            // 届いた = terminateApp() で止めていてもこの配送が起こした(止めたままと数えると、後の不在が「has not been started since」になる)
            if core.platform == "android" {
                core.executor.noteAppEnteredByURL(bundleID: core.appBundleID)
                core.noteAppUnderTestFoundRunning()
            } else if let target = core.executor.terminateTargetBundleID, core.otherAppsStopped.contains(target) {
                // 別のアプリを止めた後の iOS はセッションが空 = ドライバは次に対象アプリへ張る(`SessionRecoveryDriver.openURL`)
                core.executor.noteTerminateTarget(bundleID: core.appBundleID)
            }
        }
        // 配送(simctl openurl)はアプリと話さずに成功する = 配送の途中・直後にアプリが落ちても緑のまま返り、次の操作で初めて赤になった。
        // 起こしたアプリが居ないことはプロセスの照会で言える(別のアプリを開く URL でも、対象アプリは背面で生きている)
        if core.appUnderTestLife == .launched, let evidence = core.appProcessEvidence?(
            AppProcessEvidenceRequest(bundleID: core.appBundleID, mayRecordProcessGone: true)), !evidence.isEmpty {
            throw FTCommandError.message("the URL was delivered, but the app under test is not running afterwards"
                + " (\(evidence.filter { !$0.isEmpty }.joined(separator: " / "))) — it exited or crashed while the URL was being handled")
        }
    }
}

/// アプリを終了してから起動し直す(scene 間の状態リセット用)。**データは消えない**
/// (消したいときは clearAppData)
public func restartApp(_ appID: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "restartApp")
    let bundle = appID ?? core.appBundleID
    let driver = core.driver
    core.performCustom(description: "restart \(bundle)", command: "restartApp", launchedBundleID: bundle, file: file, line: line,
                       launchTiming: { driver.lastLaunchTiming },
                       note: { launchNote(driver.lastLaunchTiming) }) {
        try refuseBridgeItself(command: "restartApp", bundleID: bundle)
        // 終了は launch が含む(名指しのアプリだけ)。引数なしの terminate() は控えのアプリ(= 別のアプリ)を止める
        try await driver.launch(bundleID: bundle)
        try await core.awaitDisplayReachedApp()
    }
    applyProfileOrientation(core, file: file, line: line)
}

/// データだけ消す。初回起動・オンボーディング・権限ダイアログを何度でも再現するために使う。
/// Android は `pm clear` 相当。
///
/// **iOS の実機だけは「入れ直し」で代替する**(`ReinstallSource`)—— devicectl に同等手段が無く
/// ブリッジが 501 を返すため。MCP の `ft_clear_app_data` も同じ扱いをしている ——
/// DSL に受け皿が無いと**同じ端末・同じ意図の操作が経路によって割れる**。
/// 意味の差は2つ: **権限の付与も消える**(次の起動で OS のアラートが出る)/ install のぶん遅い。
/// どちらも注記 `reinstalled-to-clear-data` で報告に残す。
/// **消す前に入れ直せることを確かめる** —— 確かめずに uninstall すると端末からアプリだけ消える
public func clearAppData(_ appID: String? = nil,
                         file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "clearAppData")
    let bundle = appID ?? core.appBundleID
    let driver = core.driver
    // 実行プロファイルが解決した配布物。実機の run では `appPathPhysical` が入っている
    // (RunOrchestrator / ApiRunCommand が `packagePath(physical:)` で決め、`--app-path` で届く)
    let profilePackage = core.appPackagePath
    let outcome = ClearAppDataOutcome()
    core.performCustom(description: "clearAppData \(bundle)", command: "clearAppData", stoppedBundleID: bundle,
                       file: file, line: line,
                       note: { outcome.viaReinstall ? .reinstalledToClearData : outcome.cookiesKept ? .webViewCookiesKept : nil }) {
        try refuseBridgeItself(command: "clearAppData", bundleID: bundle)
        do {
            try await driver.clearAppData(bundleID: bundle)
            outcome.cookiesKept = driver.lastActionNote?.contains(StepNote.webViewCookiesKept.text) == true
        } catch let error where ReinstallSource.isClearAppDataUnsupported(error) {
            switch ReinstallSource.resolve(
                explicit: nil, remembered: profilePackage,
                exists: { FileManager.default.fileExists(atPath: $0) }
            ) {
            case .usable(let path):
                // **消す前に**: 実機へ入れられるパッケージか・消すアプリのものか(MCP の ft_clear_app_data と同じ判定)
                if let refusal = clearAppDataReinstallRefusal(
                    await ReinstallPackageCheck.inspectOffPool(path: path, expectedBundleID: bundle), path: path, bundle: bundle) {
                    throw FTCommandError.message(refusal)
                }
                try await driver.uninstall(bundleID: bundle)
                if let note = try await driver.install(packagePath: path) { core.emit(.log("⚠️ \(note)")) }
                outcome.viaReinstall = true
            case .unknown:
                throw FTCommandError.message(
                    "clearAppData: a physical iOS device has no clearAppData, so the data is wiped"
                    + " by reinstalling the app — but no package path is known. Set"
                    + " \"appPathPhysical\" in the app profile to a device build, and run with"
                    + " --profile so it reaches the scenario.")
            case .missing(let path):
                throw FTCommandError.message(
                    "clearAppData: the app was NOT uninstalled. The reinstall source \(path) does"
                    + " not exist (a rebuild or clearing DerivedData can move or remove it) —"
                    + " rebuild the device package or fix \"appPathPhysical\" in the app profile.")
            }
        }
    }
}

/// `clearAppData` が実機で入れ直しに化けたか・WebView の Cookie が残りうるかを、注記の評価まで運ぶだけの箱。
/// `performCustom` の body と note は別クロージャなので、可変ローカルでは渡せない
private final class ClearAppDataOutcome: @unchecked Sendable {
    var viaReinstall = false
    var cookiesKept = false
}

public func terminateApp(file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "terminateApp")
    let driver = core.driver
    // 最後に起動したアプリか、その後に openURL で入った対象アプリ。止める相手と記録する相手を同じ名前にする
    let target = core.executor.terminateTargetBundleID ?? core.appBundleID
    core.performCustom(description: "terminate", command: "terminateApp",
                       stoppedBundleID: target, file: file, line: line) {
        try await driver.terminate(bundleID: target)
    }
}

/// アプリをインストールする。**実行はオーケストレータ(親プロセス)の仕事**: 子は
/// installControl 経由で依頼を送るだけで、親が実行プロファイルの appPath 解決・実インストール・
/// (iOS inapp-boost モードの)再注入注記までを担う。appPackageFile 省略時は親側でプロファイルの appPath を
/// 解決する。ホスト無しの単独実行(installControl が nil)では子が直接
/// driver.install を呼び、パス解決は 明示引数 ?? --app-path(親が解決して渡した場合) ?? 明示エラー
public func installApp(_ appPackageFile: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "installApp")
    let driver = core.driver
    let description = appPackageFile.map { "installApp \"\($0)\"" } ?? "installApp"
    core.performCustom(description: description, command: "installApp",
                         installedPackagePath: appPackageFile ?? core.appPathOverride, file: file, line: line) {
        if let installControl = core.installControl {
            // 110s: FTSync.commandTimeout(120s。performCustom を包む外枠)より内側に収め、
            // ここで先に installApp 固有の理由を返す(外枠だと汎用の "operation timed out" になる)
            let (emit, scenarioID) = (core.emit, core.scenarioID)
            let result = await installControl.request(timeoutSeconds: 110) { id in
                var event = ScenarioEvent(kind: "installRequest")
                event.scenario = scenarioID
                event.requestID = id
                event.installPath = appPackageFile
                emit(event)
            }
            guard result.ok else { throw FTCommandError.message(result.message) }
            if !result.message.isEmpty { core.emit(.log("ℹ️ \(result.message)")) }
            return
        }
        let resolvedPath = appPackageFile ?? core.appPathOverride
        guard let resolvedPath else {
            throw FTCommandError.message(
                "installApp: no package path was given and it cannot be resolved automatically "
                + "(the scenario process only knows the app's bundle ID, not a package file path). "
                + "Pass the path explicitly: installApp(\"/path/to/App.app\")")
        }
        let expanded = InstallPackagePath.expanded(resolvedPath)
        guard InstallPackagePath.exists(resolvedPath) else {
            throw FTCommandError.message("installApp: package not found at \(expanded)")
        }
        if let note = try await driver.install(packagePath: expanded) { core.emit(.log("⚠️ \(note)")) }
    }
}

/// アプリをアンインストールする。nil のときは実行中アプリの既定 bundleID/package
/// (launchApp() 引数なしと同じ解決 = core.appBundleID)
public func removeApp(_ appID: String? = nil,
                      file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "removeApp")
    let driver = core.driver
    let target = appID ?? core.appBundleID
    core.performCustom(description: "removeApp \"\(target)\"", command: "removeApp", stoppedBundleID: target,
                       file: file, line: line) {
        try refuseBridgeItself(command: "removeApp", bundleID: target)
        try await driver.uninstall(bundleID: target)
    }
}

/// tapAppIcon の「アイコンが無い」失敗に添える事実: 探している名前が対象アプリで、このシナリオが removeApp() で消したまま
/// (起動の手が無い)のとき、無いのは消したからで、入れ直す手順を言う。他のアプリのアイコン・removeApp 以外で止めたときは空
func appIconRemovedByScenarioNote(iconName: String, appDisplayName: String?, stoppedCommand: String?) -> String {
    guard stoppedCommand == "removeApp", iconName == appDisplayName else { return "" }
    return ". This scenario removed the app with removeApp(), so its icon is gone"
        + FailureTextLayout.remedyLine(StoppedAppAdvice.startAgain(afterStopping: stoppedCommand))
}

/// appIs のポーリング(PollBackoff の再利用はコピペ禁止の契約。
/// Sources/FTCore/PollBackoff.swift 参照)。waitSeconds==0 でも初回照会は必ず1回行う
func pollForegroundMatch(waitSeconds: Double, isForeground: () async throws -> Bool) async throws -> Bool {
    let deadline = Date().addingTimeInterval(waitSeconds)
    var backoff = PollBackoff()
    while true {
        var unreadable: ForegroundUnreadable?
        do {
            if try await isForeground() { return true }
        } catch let error as ForegroundUnreadable {
            unreadable = error   // 遷移の途中でも読めない。期限までに読めなければ「読めなかった」を投げる
        }
        if Date() >= deadline {
            if let unreadable { throw unreadable }
            return false
        }
        try await Task.sleep(for: backoff.nextDelay())
    }
}

/// フォアグラウンドのアプリが appID(iOS=bundle ID / Android=package 名)と一致することの検証。
/// fleetest はニックネーム機構を持たないため、引数は ID そのもの。
/// waitSeconds までポーリングする。Android は失敗メッセージに actual の package 名を含める
/// (iOS は前面 bundle ID を取得する手段が無いため自然と省かれる。foregroundAppID 参照)
public func appIs(_ appID: String, waitSeconds: Double? = nil,
                  file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "appIs")
    let waitSeconds = waitSeconds ?? core.tunables.screenWaitTimeout
    // **前面のアプリは XCUITest のランナーに聞く**(inapp-boost / xcuitest モードでは `homeScreenDriver` = SpringBoard 参照のドライバ)。
    // 主ドライバ(inapp-boost モードでは in-app ブリッジ)は自分のアプリが前面かどうかしか答えられず、`appIs("com.apple.Preferences")` が
    // 既定の inapp-boost モードで必ず赤になった。XCUITest ブリッジが無いときと Android は主ドライバに戻る(homeScreenDriver の既定)
    let driver = core.homeScreenDriver
    core.performCustom(description: "appIs \"\(appID)\"", command: "appIs", file: file, line: line,
                       isAssertion: true) {
        let matched: Bool
        do {
            matched = try await pollForegroundMatch(waitSeconds: waitSeconds) {
                try await driver.isAppForeground(bundleID: appID)
            }
        } catch is ForegroundUnreadable {
            throw FTCommandError.message("appIs \"\(appID)\": the foreground app could not be read"
                + " within \(FTSeconds.format(waitSeconds))s")
        }
        guard !matched else { return }
        var message = "appIs \"\(appID)\" did not hold within \(FTSeconds.format(waitSeconds))s"
        // 聞けない(iOS)・読めなかったは actual を省く
        if let actual = await driver.foregroundAppID().value {
            message += " (actual=\"\(actual)\")"
            // 落ちた・外から止められたアプリを待っていたなら、前面が別のアプリなのはそのため(Android。検証の失敗と同じ事実 = DR-317)
            let executor = core.executor
            if appID == executor.launchedBundleID, let probe = executor.appProcessRunning,
               await AppProcessGone.isGone(launched: appID, owner: actual, processRunning: { await probe(appID) }) {
                message += " — the app process (\(appID)) is not running"
                    + FailureTextLayout.remedyLine("Relaunch \(appID) before the next step")
            }
        }
        throw FTCommandError.message(message)
    }
}

// MARK: - スクリーンショット

/// 現在の画面をスクリーンショットとして撮り、レポートのこのステップの直後に埋め込む。
/// ファイル名省略時はステップ連番(.png)。Shirates の force/onChangedOnly/withXmlSource は未実装。
/// **ファイル名はラベル無し**(他の1引数コマンドと同じ。`screenshot(filename:)` は置かない =
/// UnavailableCommands.swift が受け止める)
public func screenshot(_ filename: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
    FTRuntime.requireCore(command: "screenshot").performScreenshot(
        filename: filename, file: file, line: line)
}

/// ホーム画面へ戻る
public func home(file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "home")
    let driver = core.systemDriver
    let executor = core.executor
    core.performCustom(description: "home", command: "home", file: file, line: line) {
        try await closeRegisteredAlert(executor, action: "home")
        try await driver.home()
    }
}

/// 前の画面へ戻る(Android = 戻るキー / iOS = ナビゲーションバーの戻るボタン、
/// 無ければ左端エッジスワイプ。Shirates の pressBack 相当)。
/// **自前ナビの画面(SwiftUI の `#btn_back` 等)はシステム back を無視することがある** ——
/// 判定・文言は MCP の ft_navigate と共有(FTCore.BackEffect)。before は毎回素直に1枚読む
/// (前回の back() の木を使い回すキャッシュは持たない。理由は BackEffect.swift 参照。
/// 「間に他のコマンドが挟まっていなければ使い回せる」形は back() が連続しない限り一度も
/// 発火せず、E2E 全 SUT で back() は各1回しか呼ばれないため実質恒久的に沈黙していた)
public func back(settle: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "back")
    let driver = core.systemDriver
    // **木を読むのは systemDriver ではなく driver**: inapp-boost モードの systemDriver は typeDriver
    // (AppAttachDriver)で、snapshot のたびに**テスト対象アプリを再前面化する**(このファイルの
    // homeScreenDriver の宣言参照)。前後で2回読むこの経路で使うと、観測のはずが画面を動かす。
    // 見たいのは「アプリの画面が back で変わったか」なので、対象アプリを映す driver が正しい。
    // 読めなければ黙る(判定材料が無いのに断定しない = MCP の ft_navigate と同じ規律)
    let observer = core.driver
    let executor = core.executor
    var observedNote: StepNote?
    var frontNamed: String?
    var backGate: BackGestureGate?
    core.performCustom(description: "back", command: "back", file: file, line: line, note: { observedNote },
                       noteText: { frontNamed.flatMap { front in observedNote.map { "\($0.text) / \(front)" } } },
                       trace: { backGate?.firedFacts.traceFacts.map { [StepTraceEntry(stage: StepTraceStage.backFired.rawValue, facts: $0)] } ?? [] }) {
        // 動いていない対象アプリへの back は撃たない(notRunningAppBackRefusal)
        if let refusal = await notRunningAppBackRefusal(core: core) { throw refusal }
        // **アプリが前面に無ければ撃たない**(StepExecutor.appLeftRefusal。iOS の inapp-boost の back は XCUITest のセッションを
        // アプリへ向ける activate を挟むので、ホーム画面・スイッチャー・別のアプリの上で撃つと背面のアプリを前面へ引き戻して ✅ だった
        // = 25周目 im4 F2・iultra F1。人はホーム画面の「戻る」でアプリへ戻れない)。Android は止めていないのにプロセスが居ないときだけ断る(appGoneOperationRefusal)・それ以外の back は撃つ
        if let refusal = await executor.appLeftRefusal(step: FlowStep(action: "back")) {
            throw AppLeftRefusalError(message: refusal.message, kind: refusal.kind)
        }
        // 登録済みのアラートが出ていれば、読む・撃つ前に閉じる(tap と同じ門)
        try await closeRegisteredAlert(executor, action: "back")
        // 直前の type のキーボードが出きるのを先に待つ(StepExecutor.awaitKeyboardBeforeBack)
        try await executor.awaitKeyboardBeforeBack()
        // **Android は前後ともキャッシュを迂回して読む**: Compose の画面は画面が替わった後も a11y のキャッシュが前の画面の木を返す
        // (AndroidDriver.sendKeyevent の doc)。直前の tap で進んだ後の前の木も古いまま = 迂回した後の木と同じに見えて「効かなかった」と注記した(5 回中 3 回)
        let bypass = core.platform == "android" && observer.supportsCacheBypass
        func observe() async -> SnapshotResponse? {
            bypass ? try? await observer.snapshot(bypassingCache: true) : try? await observer.observationSnapshot()
        }
        // 直前のステップも back() だったときだけ、pop の名残(戻るボタン)が静まってから before を読む(BackEffect.shouldSettleBeforeRead)
        if BackEffect.shouldSettleBeforeRead(afterBackAtStepCount: executor.backFiredAtStepCount, stepsRecorded: core.stepCounter) {
            await executor.settleBeforeBackObservation()
        }
        let before = await observe()
        // 前の木にモーダルの申告があるときだけ、前後のナビゲーションの積みを照会する(BackEffect.closedModalOnly。他の形では読みを足さない)
        let watchesModal = core.platform != "android" && (before?.modalScope?.droppedCount ?? 0) > 0
        let stacksBefore = watchesModal ? await observer.inAppBackGesture() : nil
        // iOS は in-app ブリッジに戻る身振りの事実を聞き、「無い」と言えたら左端のドラッグを撃たせない(BackGestureVerdict。
        // 答えられない = XCUITest だけ・旧ブリッジ・Flutter は unknown = 撃つ。照会はドライバが撃つ相手の木を読んだ後 = BackGestureGate。DR-294)
        let gestureSource = UncheckedTransfer(observer)
        let isAndroid = core.platform == "android"
        let gate = BackGestureGate(probe: {
            isAndroid ? .unknown : BackGestureVerdict.judge(await gestureSource.value.inAppBackGesture())
        }, stackAtRoot: {
            guard !isAndroid, BackGestureVerdict.isAtStackRoot(await gestureSource.value.inAppBackGesture()) else { return false }
            // in-app の木は去り際の戻るボタンを載せない = そこにも在るならアプリが根の画面に置いた自前のボタン(押す)。読めなければ押す
            guard let tree = try? await gestureSource.value.snapshot() else { return false }
            // 別プロセスの画面(書類・連絡先の選択)が前に出ていると、in-app の積みと木は裏の根の画面のもの = 言えない
            guard (tree.modalScope?.droppedCount ?? 0) == 0 else { return false }
            return BackGestureVerdict.lacksBackButton(tree)
        })
        backGate = gate
        // performCustom は FlowStep を通らないので、ドライバへ届く TaskLocal はここで入れる(`settle:` は tap を参照)
        try await SettleOverride.$skip.withValue(!settle) {
            try await BackGestureGate.$current.withValue(gate) { try await driver.back() }
        }
        // 戻る身振りが無い・戻る先が無いので撃たなかった。読みの注記より優先する
        if gate.skippedDrag {
            observedNote = .backNoGesture
            frontNamed = before.flatMap { executor.frontNamedAfterBack(note: .backNoGesture, before: $0, after: nil) }
            return
        }
        // 左端のドラッグの道筋に空きが無く、押せる要素を横切る高さで撃った(BridgeClient.back)。他の注記の判定の前に決める
        let crossed = driver.lastBackCrossedTappables
        if crossed { observedNote = .backCrossedTappables }
        // このステップの記録で stepCounter が +1 される。次のステップの本体が見る値で控える
        executor.backFiredAtStepCount = core.stepCounter + 1
        // back はアプリを抜けうる(Android の最初の画面 = ランチャーへ出る。24周目 amax F2)。**門の後に立てる**: hook で先に立てると
        // 上の門が「前面」と聞いて落とし、抜けた後に聞き直さなかった
        executor.noteAppMayHaveLeft(true)
        // Android は木にキーボードの枠が無いと「閉じた」とは言えない(照会しないと不明 = nil)。前に出ていた回だけ、後の木で照会を頼む
        // (dumpsys の固定費はこの形の1回だけ。頼まないと closedKeyboardOnly が常に黙った = 42・44周目)
        if core.platform == "android", let before, KeyboardWait.isShown(before) { observer.captureKeyboardStateOnNextSnapshot() }
        guard let before, let after = await observe() else { return }
        let expectedOwners = [core.appBundleID, executor.lastLaunchedAppBundleID].compactMap { $0 }
        // 撃つ前から対象アプリが前面に居なかった(止めた・ホームの後)なら、back の注記は付けない(アプリを抜けたのは back ではない)
        if core.platform == "android",
           BackEffect.startedOutsideTheApp(beforeOwner: before.sessionBundleID, expected: expectedOwners) {
            // 戻った先が対象アプリなら、別のアプリから帰る back() = 注記しない
            if case .otherApp = executor.otherAppInFront(before), let owner = after.sessionBundleID, !expectedOwners.contains(owner) {
                observedNote = .actedOnOtherApp
            }
            return
        }
        if crossed {
            observedNote = BackEffect.noteWhenCrossed(before: before, after: after, isAndroid: core.platform == "android",
                                                      expectedOwners: expectedOwners)
        } else if core.platform == "android",
           BackEffect.leftTheApp(afterOwner: after.sessionBundleID,
                                 expected: expectedOwners) {
            observedNote = .backLeftApp
        } else if core.platform == "android", BackEffect.closedKeyboardOnly(before: before, after: after) {
            observedNote = .backClosedKeyboard
        } else if BackEffect.shouldWarn(before: before, afterObservations: [after]) {
            observedNote = .backIneffective
        } else if core.platform != "android", BackEffect.stayedOnSameScreen(before: before, after: after) {
            observedNote = .backStayedOnScreen
        } else if core.platform != "android", BackEffect.closedLayerOnly(before: before, after: after) {
            observedNote = .backClosedLayer
        } else if stacksBefore != nil,
                  BackEffect.closedModalOnly(before: before, after: after, stacksBefore: stacksBefore,
                                             stacksAfter: await observer.inAppBackGesture()) {
            observedNote = .backClosedLayer
        }
        frontNamed = executor.frontNamedAfterBack(note: observedNote, before: before, after: after)
    }
}

/// フォーカス中の入力のキーボードを閉じる(冪等: 非表示中でも成功扱い)。
/// home/back と違い**アプリ内**のフォーカス操作なので systemDriver ではなく driver を使う
public func hideKeyboard(settle: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
    // **StepExecutor を通す**(ドライバを直に呼ばない): 次のロケータ操作が木からキーボードが消えるのを
    // 待つ印(pendingHideKeyboardWait)を立てるのは executor の hideKeyboard だけ。MCP の ft_batch と同じ経路
    let step = FlowStep(action: "hideKeyboard", settle: stepSettle(settle))
    FTRuntime.requireCore(command: "hideKeyboard")
        .perform(step: step, description: "hideKeyboard", command: "hideKeyboard", file: file, line: line)
}

/// ホームボタンの iPhone で appSwitcher() をスキップとして記録するときの理由
/// (結果 JSON の skipReason・docs/commands.md と同文)
let appSwitcherHomeButtonSkipReason = "appSwitcher is not available on a home-button iPhone"
    + " (the switcher is a hardware double-press XCUITest cannot send)"

/// アプリスイッチャー(タスク一覧)を開く。
/// **ホームボタンの iPhone では撃たず、シナリオを「対象外(skipped)」で記録する**(失敗ではない)—— ブリッジが
/// 設計上 422 で断る操作(下端スワイプ上はコントロールセンター)で、書き手に直せる誤りではない。
/// 判定は文言ではなく画面の寸法(`BridgeAPI.isHomeButtonPhoneScreen`。iOS だけ・Android は対象外)
public func appSwitcher(file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "appSwitcher")
    let driver = core.systemDriver
    if core.platform == "ios", !core.isDryRun, !core.scenarioAborted {
        // 観測は systemDriver ではなく driver(back() と同じ理由: inapp-boost モードの systemDriver は snapshot で対象アプリを前面化する)
        let observer = core.driver
        if let screen = FTSync.run({ try? await observer.snapshot().screen }) ?? nil,
           BridgeAPI.isHomeButtonPhoneScreen(width: screen.width, height: screen.height) {
            core.skipScenarioNotApplicable(description: "appSwitcher", command: "appSwitcher",
                                           reason: appSwitcherHomeButtonSkipReason, file: file, line: line)
            return
        }
    }
    let executor = core.executor
    core.performCustom(description: "appSwitcher", command: "appSwitcher", file: file, line: line) {
        try await closeRegisteredAlert(executor, action: "appSwitcher")
        try await driver.openAppSwitcher()
    }
}

/// ホーム画面のドロワー探索(Android)で試す上限回数。Shirates は無指定(打ち切りは
/// canSelectWithScrollDown の既定に委ねる)なので、ここでは妥当な値を独自に決める
private let tapAppIconAndroidMaxFlicks = 8
/// iOS のページ送り上限。ページインジケータを読めない(Runner が未対応)ため既定値固定
/// (docs 化していない残課題。ページ数が分かればそちらを使う設計に変更余地あり)
private let tapAppIconIOSMaxPages = 5
/// 前面を問えないときのタップ後の整定待ち(Shirates 準拠)。対象アプリは `waitForAppForeground`、Android の他アプリは
/// ランチャーから離れるまでの照会が待つので、これは問えない構成(iOS の他アプリ・前面の窓が読めない)の分だけ
private let tapAppIconSettleSeconds = 1.5
/// App ライブラリの名前順一覧を送る上限(安全弁)。実際の終端は2回連続の不変化(一覧の末尾)。
/// 1回の送りは見えている一覧の 60%(72pt の行で約3行)なので、30回で約90本のアプリまで届く
private let tapAppIconLibraryMaxDrags = 30
/// 一覧を送るドラッグの速さ[pt/秒]。**慣性を出さない**ことが目的で、距離ぶんの時間を取る(`StepExecutor.reverseSweepDragSpeed`
/// = 120 と同じ考え方。所要の下限 0.6 秒・上限 3 秒も `StepExecutor.slowDrag` と同じ)。0.5 秒固定だった頃は 230pt の送りが
/// 386pt 流れ、行が検索バーに潜って押しても起動しなかった
private let tapAppIconLibraryDragSpeed = 120.0

/// 前面の問い合わせが答えなかった(`pollForegroundArrival` の「問えなかった」へ数える。`ForegroundUnreadable` とは別)
private struct ForegroundProbeUnanswered: Error {}

/// 前面になるまで `waitSeconds`(= `tunables.screenWaitTimeout`)ポーリングする。
/// 戻り値: true = 前面 / false = 問えて前面でなかった / nil = 一度も問えなかった(判定材料なし)。
/// **iOS 実機では `isAppForeground` が前面でなくても true を返しうる**(XCUIApplication.state が実機で
/// 信用できない)—— 検知が弱まるだけで、誤って赤にはならない
private func waitForAppForeground(driver: AppDriver, bundleID: String,
                                  waitSeconds: Double) async throws -> Bool? {
    try await pollForegroundArrival(waitSeconds: waitSeconds) { try await driver.isAppForeground(bundleID: bundleID) }
}

/// **`ForegroundUnreadable` は「問えなかった」でなく「前面に来ていない」に数える**(ドライバは答えており、起動の失敗で
/// 可視のアプリ窓が無い形もこれ。nil へ畳むと tapAppIcon が判定材料なしとして緑になる)
func pollForegroundArrival(waitSeconds: Double, isForeground: () async throws -> Bool) async throws -> Bool? {
    let deadline = Date().addingTimeInterval(waitSeconds)
    var backoff = PollBackoff()
    var answered = false
    while true {
        try Task.checkCancellation()
        do {
            let foreground = try await isForeground()
            answered = true
            if foreground { return true }
        } catch is ForegroundUnreadable {
            answered = true
        } catch {}
        if Date() >= deadline { return answered ? false : nil }
        try await Task.sleep(for: backoff.nextDelay())
    }
}

/// ホーム画面のアプリアイコンをタップする(Shirates tapAppIcon の auto 相当。
/// tapAppIconMethod・マクロ・カスタム関数は持たない)。
/// 名前省略時は親(オーケストレータ)が解決して渡したプロファイルの appName
/// (Shirates の appIconName 既定=プロファイル、に相当)。
/// 手順: home()(iOS はもう1回。Shirates 準拠) → 現在の画面で探す → 無ければ
/// Android はドロワーを開いてスクロール探索、iOS はページ送りしながら探索。
/// **撃つ前**: 画面を動かした直後のランチャー(ドロワーの慣性・ページ送り)は動いたままタップを
/// 「流れを止める操作」として飲む —— 目的のアイコンの枠が連続2枚の木で同じになるまで読み直してから撃つ。
/// **撃った後**: 対象アプリのアイコンなら前面になったかを確かめ、ならなければ失敗にする(**撃ち直さない**:
/// 届いていた場合の二重実行を避ける)
public func tapAppIcon(_ appIconName: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "tapAppIcon")
    let driver = core.homeScreenDriver
    let platform = core.platform
    let resolvedName = appIconName ?? core.appDisplayName
    let description = resolvedName.map { "tapAppIcon \"\($0)\"" } ?? "tapAppIcon"
    let executor = core.executor
    var iconNote: StepNote?
    let status = core.performCustom(description: description, command: "tapAppIcon", file: file, line: line,
                                    note: { iconNote }) {
        // 親(プロファイルの appName)からも取れないときだけ明示エラー
        guard let appIconName = resolvedName else {
            throw FTCommandError.message(
                "tapAppIcon: no icon name was given and the profile has no appName to resolve it "
                + "from. Pass the name explicitly (tapAppIcon(\"App Name\")) or set appName in "
                + "the app profile")
        }
        // 登録済みのアラートはホーム画面のアイコンも隠す
        try await closeRegisteredAlert(executor, action: "tapAppIcon")
        let waitSeconds = core.tunables.screenWaitTimeout

        // 撃ってよい候補の選び方(AppIconLocator.findTappableIcon。Android は覆われた・切れた・同名重複の候補を飛ばす)。
        // 一致はあったが全部撃てなかった事実は、見つからなかったときの失敗文に残す(撃って別の物を押すより、撃たずに言う)
        var sawUntappableMatch = false
        func findTappable(in tree: SnapshotResponse) -> ElementInfo? {
            let found = AppIconLocator.findTappableIcon(appIconName, in: tree, isAndroid: platform == "android")
            if found == nil, !AppIconLocator.matches(appIconName, in: tree).isEmpty { sawUntappableMatch = true }
            return found
        }
        func untappableNote() -> String {
            sawUntappableMatch
                ? " (an icon with this name was on screen but its centre was covered by another element or its frame was "
                    + "cut off by the list edge, so it was not tapped)"
                : ""
        }

        // アイコンが木に無いとき、SpringBoard の前面にシステムアラートが出ていればそれを名指して失敗する
        // (アラートの間、木にはアラートの中の要素しか載らず「アイコンが無い」と読んで払い続けていた)。
        // 判定は MCP の systemAlertNote と共有(SystemUIGate.frontAlertPhrase)。答えられない(Android・旧ブリッジ)ときは何もしない。
        // 失敗の経路でだけ呼ぶ = 通常のタップに往復を足さない
        func failIfSystemAlertInFront() async throws {
            guard platform == "ios",
                  let phrase = SystemUIGate.frontAlertPhrase(await driver.systemAlert().value) else { return }
            throw FTCommandError.message(SystemUIGate.appIconBlockedMessage(iconName: appIconName, alertPhrase: phrase))
        }

        // 枠が連続2枚で同じになるまで読み直す。待ちの上限は screenWaitTimeout(尽きたら最後の枠で撃つ —
        // 撃った後の前面確認が受ける)。消えたら nil(呼び手は探索を続ける)
        func settledIcon(from first: ElementInfo) async throws -> (icon: ElementInfo?, snapshot: SnapshotResponse?) {
            var icon = first
            var latest: SnapshotResponse?
            let deadline = Date().addingTimeInterval(waitSeconds)
            while Date() < deadline {
                try Task.checkCancellation()
                let next = try await driver.snapshot()
                latest = next
                guard let found = findTappable(in: next) else { return (nil, next) }
                if found.frame == icon.frame { return (found, next) }
                icon = found
            }
            return (icon, latest)
        }

        // タップ後の共通処理。xcuitest 単独では springboard 参照が**主ドライバと同じランナーの
        // セッションを springboard に付け替える**ため、張り直さないと以降の要素コマンドが
        // springboard のツリーを黙って読む(実機で確認)。タップ先がシナリオ対象アプリのときだけ
        // 張り直す(activate は /session の再バインド+前面化で状態を保持する。
        // 対象外アプリを開いた場合はそのまま = xcuitest は対象アプリ以外を駆動しない)
        func afterTap(_ icon: ElementInfo, launcherID: String?) async throws {
            guard appIconName == core.appDisplayName else {
                // 任意の名前のアプリは期待のパッケージが分からないので「撃つ前の前面(ランチャー)から離れたか」で確かめる。
                // 離れなければ(撃った先がメニュー・別の物だった)赤。前面を問えない構成(iOS・窓なし)は従来どおり固定の整定待ち
                if let launcherID {
                    let left = try await pollForegroundArrival(waitSeconds: waitSeconds) {
                        guard let id = await driver.foregroundAppID().value else { throw ForegroundProbeUnanswered() }
                        return id != launcherID
                    }
                    if left == false {
                        let x = icon.frame.x + icon.frame.width / 2
                        let y = icon.frame.y + icon.frame.height / 2
                        throw FTCommandError.message(
                            "tapAppIcon \"\(appIconName)\": tapped the icon at (\(Int(saturating: x)),\(Int(saturating: y))) but "
                            + "the home screen (\(launcherID)) stayed in the foreground for \(FTSeconds.format(waitSeconds))s "
                            + "— the tap did not start another app")
                    }
                    if left == true { return }
                }
                try await Task.sleep(nanoseconds: ftSleepNanoseconds(tapAppIconSettleSeconds))
                return
            }
            let foreground = try await waitForAppForeground(driver: driver, bundleID: core.appBundleID,
                                                            waitSeconds: waitSeconds)
            if foreground == nil {
                // 一度も問えなかった = 判定材料なし。失敗にはせず、従来どおり固定の整定待ち
                try await Task.sleep(nanoseconds: ftSleepNanoseconds(tapAppIconSettleSeconds))
                return
            }
            guard foreground == true else {
                let x = icon.frame.x + icon.frame.width / 2
                let y = icon.frame.y + icon.frame.height / 2
                throw FTCommandError.message(
                    "tapAppIcon \"\(appIconName)\": tapped the icon at (\(Int(saturating: x)),\(Int(saturating: y))) but "
                    + "\(core.appBundleID) did not come to the foreground within \(FTSeconds.format(waitSeconds))s")
            }
            if core.homeScreenSharesRunnerSession {
                try await core.driver.activate(bundleID: core.appBundleID)
            }
            // 対象アプリが前面に戻ったと確かめた所だけ戻す(performCustom が tapAppIcon の頭で nil にする。nil のままだと
            // XCUITest の木の照会と前面の基準が次の launchApp まで効かない)
            core.executor.launchedBundleID = core.appBundleID
            core.executor.noteAppInFront(bundleID: core.appBundleID)
        }

        // アイコンを撃つ唯一の口。**inapp-boost モードで対象アプリのプロセスが居なければ、押さずに dylib を注入して起動する**
        // (アイコンから起きたアプリには in-app ブリッジが載らず、後続が全部届かない = 24周目 iultra F1。押してから注入付きで
        // 起こし直すと起動が2回走り、アプリの起動時の副作用も2回になる)。背面で生きているときは押す。生死を答えられない(実機)ときは、
        // このシナリオが止めたまま起こしうる操作が無いときだけ注入付きで起動する(`appKnownGoneAfterScenarioStopped`)
        func fire(_ icon: ElementInfo) async throws {
            if platform == "ios", appIconName == core.appDisplayName, core.executor.primaryCaptureOmitsSystemUI,
               await core.appKnownGoneAfterScenarioStopped() {
                try await core.driver.launch(bundleID: core.appBundleID)
                core.executor.noteAppLaunched(bundleID: core.appBundleID)
                iconNote = .appIconLaunchedWithBridge
            } else {
                // 対象アプリ以外を撃つ Android だけ、撃つ前の前面(ランチャー)を控える(afterTap の前面確認の基準)
                let launcherID = platform == "android" && appIconName != core.appDisplayName
                    ? await driver.foregroundAppID().value : nil
                try await driver.tap(ref: icon.ref)
                try await afterTap(icon, launcherID: launcherID)
                return
            }
            try await afterTap(icon, launcherID: nil)
        }

        // 中心が画面の外にある枠は撃たない(AppIconLocator.isCentreOnScreen の doc)。木が直るまで読み直し
        // (上限 waitSeconds)、直らなければ失敗(消えたら nil = 呼び手は探索を続ける)
        func onScreenIcon(_ first: ElementInfo, in tree: SnapshotResponse) async throws
            -> (icon: ElementInfo?, snapshot: SnapshotResponse) {
            var icon = first
            var latest = tree
            let deadline = Date().addingTimeInterval(waitSeconds)
            while !AppIconLocator.isCentreOnScreen(icon, in: latest) {
                guard Date() < deadline else {
                    let centre = AppIconLocator.centre(of: icon)
                    let where_ = "(centre (\(Int(saturating: centre.x)),\(Int(saturating: centre.y))) of "
                        + "\(Int(saturating: latest.screen.width))x\(Int(saturating: latest.screen.height)))"
                    let waited = "\(FTSeconds.format(waitSeconds))s"
                    throw FTCommandError.message(
                        "tapAppIcon \"\(appIconName)\": the home screen reports the icon outside the screen "
                        + where_ + " and it stayed there for " + waited
                        + ", so it was not tapped — the system UI tree does not match the shown display on this device")
                }
                try Task.checkCancellation()
                latest = try await driver.snapshot()
                guard let found = findTappable(in: latest) else { return (nil, latest) }
                icon = found
            }
            return (icon, latest)
        }

        // 安定した枠のアイコンを1回だけ撃ち、後始末をする。撃てたら true
        // (安定待ちの間にアイコンが消えた・画面の外のままなら撃たず false)
        func tapSettled(_ first: ElementInfo) async throws -> (tapped: Bool, snapshot: SnapshotResponse?) {
            let (settled, snapshot) = try await settledIcon(from: first)
            guard var icon = settled else { return (false, snapshot) }
            if let tree = snapshot {
                let (onScreen, latest) = try await onScreenIcon(icon, in: tree)
                guard let onScreen else { return (false, latest) }
                icon = onScreen
            }
            try await fire(icon)
            return (true, snapshot)
        }

        // 内蔵画面が2枚の Simulator だけ: 木の画面が表示中の画面の大きさと違えば、探しても撃っても当たらないので失敗
        // (AppIconLocator.treeMatchesShownDisplay の doc)。実機・udid 不明は何もしない。単画面の Simulator も devicectl を1回
        // 呼んで nil を受け(0.14 秒・M2 Ultra)何もしない —— 木の画面の寸法だけでは「内側の画面の寸法か」を決められない
        func checkHomeScreenTreeMatchesDisplay(_ tree: SnapshotResponse) throws {
            guard platform == "ios", !core.physical, let udid = core.deviceIdentifier,
                  let shown = SimulatorActiveDisplay.resolve(udid: udid)?.pointSize,
                  !AppIconLocator.treeMatchesShownDisplay(screen: tree.screen,
                                                          shownWidth: shown.width, shownHeight: shown.height)
            else { return }
            throw FTCommandError.message(
                "tapAppIcon \"\(appIconName)\": the home screen tree reports a "
                + "\(Int(saturating: tree.screen.width))x\(Int(saturating: tree.screen.height)) screen but the shown display is "
                + "\(Int(saturating: shown.width))x\(Int(saturating: shown.height)) — the system UI tree does not match the shown display "
                + "on this device, so nothing was tapped")
        }

        // 条件を満たす木が来るまで読み直す(上限 waitSeconds)。来なければ最後の木と false
        func readUntil(_ condition: (SnapshotResponse) -> Bool) async throws -> (SnapshotResponse, Bool) {
            let deadline = Date().addingTimeInterval(waitSeconds)
            var backoff = PollBackoff()
            while true {
                try Task.checkCancellation()
                let tree = try await driver.snapshot()
                if condition(tree) { return (tree, true) }
                if Date() >= deadline { return (tree, false) }
                try await Task.sleep(for: backoff.nextDelay())
            }
        }

        // 検索中の App ライブラリ(list)から取り消してライブラリの画面へ戻り、カテゴリのフォルダを1つずつ開いて探す。
        // 撃てたら true。戻れない・閉じられないときは探すのをやめて false(呼び手が見つからないと言う)
        func tapInAppLibraryFolders(_ list: SnapshotResponse) async throws -> Bool {
            guard let cancel = AppIconLocator.appLibrarySearchCancelButton(in: list) else { return false }
            try await driver.tap(ref: cancel.ref)
            var (library, ready) = try await readUntil { !AppIconLocator.appLibraryFolderButtonIDs(in: $0).isEmpty }
            guard ready else { return false }
            for folderID in AppIconLocator.appLibraryFolderButtonIDs(in: library) {
                guard let button = library.elements.first(where: {
                    $0.identifier == folderID && !($0.value ?? "").isEmpty
                }) else { continue }
                try await driver.tap(ref: button.ref)
                let (folder, opened) = try await readUntil { AppIconLocator.appLibrarySearchField(in: $0) == nil }
                guard opened else { return false }
                if let icon = AppIconLocator.findIcon(appIconName, in: folder) {
                    let (settled, _) = try await settledIcon(from: icon)
                    if let settled {
                        try await fire(settled)
                        return true
                    }
                }
                guard let point = AppIconLocator.appLibraryFolderDismissPoint(in: folder) else { return false }
                try await driver.tap(x: point.x, y: point.y)
                (library, ready) = try await readUntil { AppIconLocator.appLibrarySearchField(in: $0) != nil }
                guard ready else { return false }
            }
            return false
        }

        // App ライブラリの検索の名前順一覧(list)から探して撃つ。押せる位置(検索バーの下・キーボードの上)に来るまで一覧を送る。
        // 見つからなければ失敗(撃ち直しはしない)
        func tapInAppLibraryList(_ first: SnapshotResponse) async throws {
            var list = first
            var listSignature = AppIconLocator.signature(of: list)
            var listUnchanged = 0
            var drags = 0
            var sawUnnamedRow = false
            while true {
                sawUnnamedRow = sawUnnamedRow || AppIconLocator.appLibraryListHasUnnamedRow(in: list)
                var seen: ElementInfo?
                if let row = AppIconLocator.findIcon(appIconName, in: list) {
                    let (settled, latest) = try await settledIcon(from: row)
                    if let settled, let latest, AppIconLocator.isTappableInAppLibraryList(settled, in: latest) {
                        try await fire(settled)
                        return
                    }
                    if let latest { list = latest }
                    seen = settled ?? AppIconLocator.findIcon(appIconName, in: list)
                }
                drags += 1
                guard drags <= tapAppIconLibraryMaxDrags,
                      let path = AppIconLocator.appLibraryListDragPath(in: list, bringing: seen) else { break }
                let distance = abs(path.toY - path.fromY)
                try await driver.drag(fromX: path.fromX, fromY: path.fromY, toX: path.toX, toY: path.toY,
                                      pressSeconds: FlowStep.defaultDragPressSeconds,
                                      durationSeconds: min(max(distance / tapAppIconLibraryDragSpeed, 0.6), 3.0))
                list = try await driver.snapshot()
                let signature = AppIconLocator.signature(of: list)
                listUnchanged = signature == listSignature ? listUnchanged + 1 : 0
                listSignature = signature
                if listUnchanged >= 2 { break }
            }
            // 一覧に名前の無い行があったときだけ(AppIconLocator.appLibraryListHasUnnamedRow の doc)、カテゴリの
            // フォルダを上から順に開いて探す。見えているカテゴリだけ・開いたフォルダの中も見えている分だけ(どちらも送らない)
            if sawUnnamedRow, try await tapInAppLibraryFolders(list) { return }
            try await failIfSystemAlertInFront()
            throw FTCommandError.message("App icon not found.(\(appIconName)) — not on the home screen pages "
                + "nor in the App Library list"
                + (sawUnnamedRow ? " (the list had rows without a name; the visible category folders "
                    + "were opened too)" : "")
                + appIconRemovedByScenarioNote(iconName: appIconName, appDisplayName: core.appDisplayName,
                                               stoppedCommand: core.executor.appUnderTestAdviceCommand))
        }

        try await driver.home()
        if platform == "ios" { try await driver.home() }

        var last = try await driver.snapshot()
        try checkHomeScreenTreeMatchesDisplay(last)
        // **App ライブラリの検索が開いたままなら、最初からその一覧で探す**: 前の操作(前のシナリオの赤を含む)が検索を開いたまま
        // 残すと、ホームを2回押しても閉じない。その木の行をホームのページの経路で撃つとキーボードの判定を通らず、キーボードの
        // 下の行を押した(Simulator -06 で同じ (201,558) を撃ち続けた)
        if platform == "ios", AppIconLocator.isAppLibrarySearchOpen(last) {
            try await tapInAppLibraryList(last)
            return
        }
        if let icon = findTappable(in: last) {
            let (tapped, snapshot) = try await tapSettled(icon)
            if tapped { return }
            if let snapshot { last = snapshot }
        } else {
            try await failIfSystemAlertInFront()
        }

        // 画面の矩形はドロワー/ページ送りの間ずっと同じ(内容だけが変わる)ので1回だけ取る
        let screen = last.screen
        let kind: FlickKind = platform == "android" ? .centerToTop : .rightToLeft
        let maxAttempts = platform == "android" ? tapAppIconAndroidMaxFlicks : tapAppIconIOSMaxPages
        var previousSignature = AppIconLocator.signature(of: last)
        var unchanged = 0
        var attempt = 0
        while true {
            attempt += 1
            let startRatio = FTScrollDefaults.startMarginRatio(intent: .gesture, vertical: kind.isVertical)
            if let path = ScrollGeometry.flickPath(container: screen, viewport: screen,
                                                    kind: kind, startMarginRatio: startRatio) {
                try await driver.drag(fromX: path.fromX, fromY: path.fromY,
                                      toX: path.toX, toY: path.toY,
                                      pressSeconds: FlowStep.defaultDragPressSeconds, durationSeconds: core.tunables.defaultFlickDuration)
            } else {
                // 座標を作れない(画面が小さすぎる等): 向き基準の汎用スワイプへ落ちる
                // (flick アクションの座標算出失敗と同じ扱い)
                try await driver.swipe(kind.fingerDirection)
            }

            last = try await driver.snapshot()
            // 一致はあるが一覧の縁で切れて撃てない(末尾まで送ると先頭側の行が上端で切れて縮む)なら、
            // 慣性を出さないドラッグで見える位置へ戻して選び直す。送りの向きに送り続けても戻らない
            if platform == "android", AppIconLocator.findTappableIcon(appIconName, in: last, isAndroid: true) == nil,
               await core.executor.revealClippedAppIcon(named: appIconName, in: last, fastSwipe: core.effectiveFastSwipe(nil)) {
                last = try await driver.snapshot()
            }
            if let icon = findTappable(in: last) {
                let (tapped, snapshot) = try await tapSettled(icon)
                if tapped { return }
                if let snapshot { last = snapshot }
            }

            let signature = AppIconLocator.signature(of: last)
            unchanged = signature == previousSignature ? unchanged + 1 : 0
            previousSignature = signature
            if AppIconLocator.shouldStopSearch(consecutiveUnchanged: unchanged,
                                               attempts: attempt, maxAttempts: maxAttempts) {
                // ホームのページに無い = App ライブラリにしか居ない(送りは右端の App ライブラリで止まる)。
                // 検索欄を押すと全アプリの名前順一覧が出る(行のラベルは名前そのもの)。**文字は打たない** —— 背面から
                // 撃つスコープ経路は type を断る(ref の名前空間が違う)。行が押せる位置に来るまで一覧を送る
                if platform == "ios", let field = AppIconLocator.appLibrarySearchField(in: last) {
                    try await driver.tap(ref: field.ref)
                    // **キーボードが上がるまで読み直してから帯を決める**: 押した直後の木にはまだキーボードが無く、その木で「押せる」と
                    // した行が、撃つ瞬間には上がってきたキーボードの下になる。出ない構成(ハードウェアキーボード)は waitSeconds
                    // 待ってから今の木で進む(見えている行は押せる)
                    let (list, _) = try await readUntil { AppIconLocator.appLibraryKeyboardFrame(in: $0) != nil }
                    try await tapInAppLibraryList(list)
                    return
                }
                try await failIfSystemAlertInFront()
                throw FTCommandError.message("App icon not found.(\(appIconName))" + untappableNote()
                    + appIconRemovedByScenarioNote(iconName: appIconName, appDisplayName: core.appDisplayName,
                                                   stoppedCommand: core.executor.appUnderTestAdviceCommand))
            }
        }
    }
    // 対象アプリのアイコンで起きた(押した・注入付きで起動した)= このシナリオが起こした。注入付きの起動は launchApp と同じく
    // 実行プロファイルの向きを撃ち直す(inapp-boost の回転は起動し直すと残らない = applyProfileOrientation)
    guard case .passed = status, resolvedName == core.appDisplayName else { return }
    core.noteAppUnderTestStarted()
    if iconNote == .appIconLaunchedWithBridge { applyProfileOrientation(core, file: file, line: line) }
}

/// 秒 → ナノ秒。**範囲外の Double で `UInt64(_:)` は trap する**(負値も無限大も
/// UInt64 に入らない巨大値も)。1プロセス=1シナリオなので trap するとレポートごと消えるため、
/// ここで丸める(DS-10)。上限が壁時計上限なのは、**それより長くは待てない**から
/// (超えたステップは FTSync がキャンセルする。docs/commands.md にも書いてある契約)。
/// 負値と NaN は `seconds > 0` が false になって 0 に落ちる
func ftSleepNanoseconds(_ seconds: Double) -> UInt64 {
    guard seconds > 0 else { return 0 }
    return UInt64(min(seconds, FTSync.commandTimeout) * 1_000_000_000)
}

/// 固定秒数待つ(記録に残る)
public func wait(_ seconds: Double,
                 file: StaticString = #filePath, line: UInt = #line) {
    FTRuntime.requireCore(command: "wait")
        .performCustom(description: "wait \(FTSeconds.format(seconds))s", command: "wait", file: file, line: line,
                       paced: false) {
            try await Task.sleep(nanoseconds: ftSleepNanoseconds(seconds))
        }
}

// MARK: - 分岐・任意コード

/// セレクタが解決できる場合のみブロックを実行する(出るかどうか不定なダイアログ処理用)。
/// 戻り値の .ifElse { } で不成立時の処理を書ける
@discardableResult
public func ifCanSelect(_ selector: String, waitSeconds: Double = 0,
                        file: StaticString = #filePath, line: UInt = #line,
                        _ body: () -> Void) -> FTBranch {
    ifCanSelectImpl(FTSelector.parse(selector), waitSeconds: waitSeconds,
                    file: file, line: line, body)
}

@discardableResult
public func ifCanSelect(_ selector: Sel, waitSeconds: Double = 0,
                        file: StaticString = #filePath, line: UInt = #line,
                        _ body: () -> Void) -> FTBranch {
    ifCanSelectImpl(selector.ftSelector, waitSeconds: waitSeconds, file: file, line: line, body)
}

/// FlowStep を通らない待ち(ifCanSelect / repeatWhileCanSelect / doUntilTrue の waitSeconds)の秒数の検査。範囲外は
/// `IdleAllowance.during` の `Int(秒 * 1000)` で trap し、`.infinity` は期限が無くなる。断ったら失敗を記録して true。
/// dry-run でも断る(実行より前の検査 = セレクタの構文誤りと同じ扱い)
private func rejectsOutOfRangeSeconds(_ core: FTDriveCore, _ values: KeyValuePairs<String, Double>,
                                      description: String, command: String,
                                      file: StaticString, line: UInt) -> Bool {
    guard let reason = values.lazy.compactMap({ FlowStep.secondsViolation($0.key, $0.value) }).first else {
        return false
    }
    core.recordStep(description: description, status: .failed(reason), file: "\(file)", line: Int(line),
                    command: command, failureKind: .argumentRejected)
    core.handleFailure(stepDescription: description, reason: reason, failureKind: .argumentRejected)
    return true
}

/// シナリオが中断した後の ifCanSelect / repeatWhileCanSelect は**判定せず skipped で記録して返す**(true = 記録した)。
/// canSelect は中断中 found:false を返すので、通すと「条件不成立」と記録され、run 終わりのサマリが
/// 事実と違う「セレクタが古い」を提案する(tearDown など失敗後も走る本体で起きる)。perform の中断時の扱いと同じ
private func recordSkippedAfterAbort(_ core: FTDriveCore, description: String, command: String,
                                     file: StaticString, line: UInt) -> Bool {
    guard core.scenarioAborted else { return false }
    // 前の失敗で飛ばした入れ物の中身は「検証が無い」のではなく走っていない(expectation の警告に数えない)
    core.noteUnexecutedBlock()
    core.recordStep(description: description, status: .skipped(core.skipReason),
                    file: "\(file)", line: Int(line), command: command)
    return true
}

/// canSelect が画面を読めなかったときに失敗として記録する(true = 記録した)。
/// 失敗の素性は読みが投げたエラーの型から(`SnapshotReadFailure.kind`)
private func recordUnread(_ core: FTDriveCore, _ outcome: FTDriveCore.CanSelectOutcome, command: String,
                          selector: FTSelector, file: StaticString, line: UInt) -> Bool {
    guard let unread = outcome.unread else { return false }
    let description = "\(command) \"\(selector.text)\""
    // 空の木などの「判定できない」は画面を読めたうえでの判断 = 読めなかったとは言わない
    let reason = unread.isDecision ? unread.reason : "could not read the screen to evaluate the condition: \(unread.reason)"
    core.recordStep(description: description, status: .failed(reason),
                    file: "\(file)", line: Int(line), command: command, failureKind: unread.kind)
    core.handleFailure(stepDescription: description, reason: reason, failureKind: unread.kind)
    return true
}

@discardableResult
private func ifCanSelectImpl(_ selector: FTSelector, waitSeconds: Double,
                             file: StaticString, line: UInt,
                             _ body: () -> Void) -> FTBranch {
    let core = FTRuntime.requireCore(command: "ifCanSelect")
    if recordSkippedAfterAbort(core, description: "ifCanSelect \"\(selector.text)\"", command: "ifCanSelect",
                               file: file, line: line) {
        return FTBranch(taken: false)
    }
    if rejectsOutOfRangeSeconds(core, ["waitSeconds": waitSeconds], description: "ifCanSelect \"\(selector.text)\"",
                                command: "ifCanSelect", file: file, line: line) {
        return FTBranch(taken: false)
    }
    // 構文誤りは「不成立」と区別できない(どちらもブロックを飛ばして緑になる)ため、
    // perform を通らないこのコマンドでも実行前に検証する
    if let error = validationError(selector) {
        let reason = "invalid selector syntax: \(error)"
        core.recordStep(description: "ifCanSelect \"\(selector.text)\"", status: .failed(reason),
                        file: "\(file)", line: Int(line), command: "ifCanSelect", failureKind: .selectorSyntax)
        core.handleFailure(stepDescription: "ifCanSelect \"\(selector.text)\"", reason: reason, failureKind: .selectorSyntax)
        return FTBranch(taken: false)
    }
    let outcome = core.canSelect(selector, waitSeconds: waitSeconds)
    // 画面を読めなかったのは「不成立」ではない(クラッシュ・接続断・固まりの後に分岐が黙って飛んで緑になる)
    if recordUnread(core, outcome, command: "ifCanSelect", selector: selector, file: file, line: line) {
        return FTBranch(taken: false)
    }
    let found = outcome.found
    // 不成立は **skipped** で記録する(passed にすると「セレクタが腐って毎回飛んでいる」状態が
    // 緑のまま見えなくなる)。run 終了時のサマリにも不成立を残す
    // 成否は `→ true` / `→ false`(コメントがあれば `<コメント> → true|false` に置き換わる。DR-284)
    // 割り込みを閉じた・止めたアプリだったことは注記(説明に重ねない = DR-283。行の下の ⚠️ の子の行で出る)
    let description = "ifCanSelect \"\(selector.text)\" → \(found)"
    core.recordStep(description: description,
                    status: found ? .passed : .skipped(StepLogLayout.unmetBranchReason),
                    file: "\(file)", line: Int(line),
                    notes: (outcome.dismissed == nil ? [] : [.interruptionDismissed]) + [outcome.behindModal, outcome.onOtherApp].compactMap { $0 },
                    command: "ifCanSelect",
                    shownNote: canSelectNote([interruptNote(outcome), stoppedNote(outcome), outcome.behindModal?.text,
                                              outcome.onOtherApp?.text]),
                    branchTaken: found)
    // シナリオが止めたアプリ・層の裏・別のアプリの画面で読んだ不成立は「セレクタが古い」根拠にならない(修正の提案の集計に数えない)
    if outcome.countsForStaleSelectorTally { core.noteBranchOutcome(selector: selector.text, met: found) }
    if found { body() } else { core.noteUnexecutedBlock() }
    return FTBranch(taken: found, enumeratesBothBranches: core.isDryRun)
}

/// **宣言済みの割り込みを自動で閉じない区間**(Shirates 準拠の名前)。
/// シナリオ自身がそのモーダルを検証・操作したいときに使う —— これが無いと
/// 「`irregularHandler` を宣言する場所をずらす」という回避策になる(自前 E2E でも実際にそうしていた)。
///
/// **止まるのは「ツールが閉じること」だけ**: 割り込みが出ること自体はアプリの都合なので、
/// 抑止しても「送った操作が吸われる」形は変わらない(責務は docs/commands.md の表)。
///
/// **ブロック形と命令形の使い分け**: こちらは**出口で必ず戻る**(途中で失敗しても戻る)が、
/// **1つの CAE ブロックの内側にしか置けない**。`condition` で止めて `expectation` で戻す形は
/// `disableHandler()` / `enableHandler()` でしか書けない(ユーザー指摘)。
///
/// **`iosAlertHandler` の登録も押さない**(DR-373)。ただし登録が残っている間の「覆われているか」の確認は残るので、
/// アラートの裏のアプリを操作するステップは待った末に失敗する(アラート自身のボタンを名指すステップは通る)
public func suppressHandler(_ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "suppressHandler")
    core.executor.handlerSuppressionDepth += 1
    defer { core.executor.handlerSuppressionDepth -= 1 }
    body()
}

/// `suppressHandler { }` / `disableHandler()` の内側で**一時的に自動クローズを戻す**。
/// 抑止していない場所で呼んでも何も変わらない
public func useHandler(_ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "useHandler")
    let savedDepth = core.executor.handlerSuppressionDepth
    let savedDisabled = core.executor.handlersDisabled
    core.executor.handlerSuppressionDepth = 0
    core.executor.handlersDisabled = false
    defer {
        core.executor.handlerSuppressionDepth = savedDepth
        core.executor.handlersDisabled = savedDisabled
    }
    body()
}

/// **CAE のブロックを跨いで**自動クローズを止める(Shirates 準拠。`enableHandler()` で戻す)。
/// `suppressHandler { }` は1つの CAE ブロックの内側にしか置けないので、
/// 「`condition` で止めて `expectation` で戻す」はこちらでしか書けない(ユーザー指摘)。
///
/// **戻し忘れはシナリオの終わりまで効く**。中断した場合、以降の画面操作は afterEach だけなので、
/// 片付けが割り込みに吸われうる点だけ意識する(気になるなら `suppressHandler { }` を使う)
public func disableHandler() {
    FTRuntime.requireCore(command: "disableHandler").executor.handlersDisabled = true
}

/// `disableHandler()` を戻す。`suppressHandler { }` の抑止には影響しない
/// (ブロック形はブロックの出口で必ず戻るため)
public func enableHandler() {
    FTRuntime.requireCore(command: "enableHandler").executor.handlersDisabled = false
}

/// perform を通らないコマンド(ifCanSelect / repeatWhileCanSelect)用。判定は perform と同じ源
private func validationError(_ selector: FTSelector) -> String? {
    selector.preflightError
}

/// 条件判定の最中に割り込みを閉じたことを説明文へ足す。**文言は perform 経路と同じ形**
/// (StepExecutor.noteWithInterrupt。読み手が同じものだと分かるように揃える)。
/// **不成立でも必ず出す** —— 「覆いを閉じたうえで無かった」と「覆われたまま無いことにした」は
/// 読み手にとって別物で、後者を黙って返すのは不具合
private func interruptNote(_ outcome: FTDriveCore.CanSelectOutcome) -> String? {
    guard let dismissed = outcome.dismissed else { return nil }
    return "dismissed the interruption \(dismissed)"
}

/// 読めなかった不成立が「止めたアプリだから」のとき、その事実を記録に残す(「本当に無い」と区別できる)
func stoppedNote(_ outcome: FTDriveCore.CanSelectOutcome) -> String? {
    outcome.stoppedByScenario ? "the app was stopped by \(outcome.stoppedCommand ?? "terminateApp")" : nil
}

/// 注記の断片を1つの注記(`shownNote`)にまとめる。無ければ nil
func canSelectNote(_ parts: [String?]) -> String? {
    let shown = parts.compactMap { $0 }
    return shown.isEmpty ? nil : shown.joined(separator: "; ")
}

/// 素のステップの注記の連結。**複数一致の注記が先頭**(本命の事実と #id で名指す対処が先に読める。ドライバの汎用の対処文は後 = )
func stepShownNote(ambiguousMatch: String?, driverFallback: String?, behindModal: String?) -> String? {
    canSelectNote([ambiguousMatch, driverFallback, behindModal])
}

public struct FTBranch {
    let taken: Bool
    /// dry-run(デバイス無しの列挙)。**成立側に加えて `.ifElse` 側も列挙する** ——
    /// dry-run の `canSelect` は常に成立なので、ここを実行しないと else 側のセレクタ構文誤り・
    /// 台帳に無い `#id` がデバイス実行まで出てこない(3段検証「誤りは早い段の言葉で返す」に反する)。
    /// デバイス実行では成立側が走ったら else は未実行
    let enumeratesBothBranches: Bool

    init(taken: Bool, enumeratesBothBranches: Bool = false) {
        self.taken = taken
        self.enumeratesBothBranches = enumeratesBothBranches
    }

    /// 直前の分岐が不成立だった場合にブロックを実行する。
    /// **成立していた場合はこちらが未実行**なので記録する(ifCanSelect 側と対称。理由は
    /// FTDriveCore.sectionUnexecutedBlocks)。dry-run では両側を列挙するので未実行の記録はしない
    /// (アサーションは両側から数えられる)
    public func ifElse(_ body: () -> Void) {
        if taken, !enumeratesBothBranches {
            FTRuntime.requireCore(command: "ifElse").noteUnexecutedBlock()
        } else {
            body()
        }
    }
}

/// プラットフォームが iOS のときのみブロックを実行する。
/// 実行しなかったことは noteUnexecutedBlock で残す(中身は実行しないと分からないので、
/// 「アサーションが無い」の判定を誤らせないため。FTDriveCore.runSection 参照)
public func ios(_ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "ios")
    if core.platform == "ios" { body() } else { core.noteUnexecutedBlock() }
}

/// プラットフォームが Android のときのみブロックを実行する
public func android(_ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "android")
    if core.platform == "android" { body() } else { core.noteUnexecutedBlock() }
}

/// セレクタが解決できる限り本体を繰り返す(件数不定の一括操作用。上限 max 回)。
/// DSL にループが無いので、これが無いと「ガード付き反復を上限回数ぶん並べる」形になる。
/// **各周回のステップ説明には `[名前 #n]` が前置される**(procedure と同じ記録規約)。
/// 上限に達しても失敗にはしない(消化しきれなかったことは記録に残る)。
/// 本体が要素を減らさないと上限まで空回りするので、max は想定最大件数に合わせる
public func repeatWhileCanSelect(_ selector: String, maxLoopCount: Int = 10, waitSeconds: Double = 0,
                                 title: String? = nil,
                                 file: StaticString = #filePath, line: UInt = #line,
                                 _ body: () -> Void) {
    repeatWhileCanSelectImpl(FTSelector.parse(selector), maxLoopCount: maxLoopCount, waitSeconds: waitSeconds,
                             title: title, file: file, line: line, body)
}

public func repeatWhileCanSelect(_ selector: Sel, maxLoopCount: Int = 10, waitSeconds: Double = 0,
                                 title: String? = nil,
                                 file: StaticString = #filePath, line: UInt = #line,
                                 _ body: () -> Void) {
    repeatWhileCanSelectImpl(selector.ftSelector, maxLoopCount: maxLoopCount, waitSeconds: waitSeconds,
                             title: title, file: file, line: line, body)
}

private func repeatWhileCanSelectImpl(_ selector: FTSelector, maxLoopCount: Int, waitSeconds: Double,
                                      title: String?,
                                      file: StaticString, line: UInt,
                                      _ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "repeatWhileCanSelect")
    if recordSkippedAfterAbort(core, description: "repeatWhileCanSelect \"\(selector.text)\"",
                               command: "repeatWhileCanSelect", file: file, line: line) {
        return
    }
    if rejectsOutOfRangeSeconds(core, ["waitSeconds": waitSeconds],
                                description: "repeatWhileCanSelect \"\(selector.text)\"",
                                command: "repeatWhileCanSelect", file: file, line: line) {
        return
    }
    if let error = validationError(selector) {
        let reason = "invalid selector syntax: \(error)"
        core.recordStep(description: "repeatWhileCanSelect \"\(selector.text)\"",
                        status: .failed(reason), file: "\(file)", line: Int(line),
                        command: "repeatWhileCanSelect", failureKind: .selectorSyntax)
        core.handleFailure(stepDescription: "repeatWhileCanSelect \"\(selector.text)\"",
                           reason: reason, failureKind: .selectorSyntax)
        return
    }
    let label = title ?? "repeat \"\(selector.text)\""
    var iterations = 0
    var dismissedInterruption: FTDriveCore.CanSelectOutcome = .init(found: false, dismissed: nil)
    // 周回を終わらせた「見つからない」の読みがモーダルの陰だったか(ifCanSelect と同じ `absence-behind-modal`。最後の読みだけ = 周ごとには増やさない)
    var behindModal: StepNote?
    // 同じく最後の読みが前面の別のアプリの木だったか
    var onOtherApp: StepNote?
    // 周回を終わらせた読みが「止めたアプリだから無い」だったか(ifCanSelect と同じ注記)
    var stopped: String?
    while iterations < maxLoopCount {
        let outcome = core.canSelect(selector, waitSeconds: waitSeconds)
        if recordUnread(core, outcome, command: "repeatWhileCanSelect", selector: selector, file: file, line: line) {
            return
        }
        // 閉じた事実は**最後に閉じた周回のもの**を残す(周回ごとに記録を増やさない)
        if outcome.dismissed != nil { dismissedInterruption = outcome }
        behindModal = outcome.behindModal
        onOtherApp = outcome.onOtherApp
        stopped = stoppedNote(outcome)
        guard outcome.found else { break }
        iterations += 1
        core.runGroup("\(label) #\(iterations)", file: "\(file)", line: Int(line), closesInside: false, body)
        // 本体の失敗で中断したら締めの行を出さない(失敗の後に passed の「→ N time(s)」が並ぶ。doUntilTrue と同じ)
        if core.scenarioAborted { return }
        // dry-run は canSelect が常に true を返すため、1 周だけ回してステップ列挙に留める
        if core.isDryRun { break }
    }
    // **上限で止まったのか、出尽くしたのかを区別できるようにする**。`→ 10 回` だけだと
    // 「ちょうど 10 件だった」のか「まだ残っているのに打ち切った」のかが記録から読めない
    // (成功扱いにする契約は変えない = 上限到達を失敗にはしない)
    let reachedMax = iterations >= maxLoopCount && maxLoopCount > 0 && !core.isDryRun
    // 0 周 = 本体を一度も実行していない(ios/android の不一致と同じ扱い。runSection 参照)
    if iterations == 0 { core.noteUnexecutedBlock() }
    // 上限の注記は note だけに置く(説明に重ねない = DR-283)
    core.recordStep(description: "repeatWhileCanSelect \"\(selector.text)\" → \(iterations) time(s)",
                    status: .passed, file: "\(file)", line: Int(line),
                    notes: (dismissedInterruption.dismissed == nil ? [] : [.interruptionDismissed]) + [behindModal, onOtherApp].compactMap { $0 },
                    command: "repeatWhileCanSelect",
                    shownNote: canSelectNote([interruptNote(dismissedInterruption), reachedMax ? "stopped at the limit; more may remain" : nil,
                                              behindModal?.text, onOtherApp?.text, stopped]))
}

// MARK: - 共通ステップ・ライフサイクル

/// ブロックを実行し、1ステップ(check)として message を記録する。ブロック内で1つ以上の
/// アサーション(assert 系コマンド・thisIs 系)が実行され全て成功すれば passed。
/// ブロック内のコマンドが失敗した場合は既定どおりシナリオを中断する(handleFailure は
/// 失敗した内側のコマンドが既に呼んでいるので、ここでは呼ばない=二重に証跡を撮らない)。
/// アサーションが1つも無ければ **inconclusive**(ユーザー決定。Shirates の MANUAL
/// 相当は持たないが、失敗にもしない。理由つきステップ + 弱い修正提案で気付かせる)
public func verify(_ message: String, file: StaticString = #filePath, line: UInt = #line,
                   _ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "verify")
    let description = "verify \"\(message)\""
    if core.scenarioAborted {
        core.noteUnexecutedBlock()
        core.recordStep(description: description, status: .skipped(core.skipReason),
                        file: "\(file)", line: Int(line), command: "verify")
        return
    }
    let outcome = core.runVerify(body)
    if outcome.failed {
        core.recordStep(description: description, status: .failed(message),
                        file: "\(file)", line: Int(line), command: "verify")
        return
    }
    if outcome.assertionCount == 0 {
        core.suggestVerifyWithoutAssertions(message: message)
        core.recordStep(description: description,
                        status: .inconclusive("verify block contains no assertions "
                                              + "(add exist / textIs / thisIs etc.)"),
                        file: "\(file)", line: Int(line), command: "verify")
        return
    }
    core.recordStep(description: description, status: .passed, file: "\(file)", line: Int(line),
                    command: "verify")
}

/// @TestClass マクロが beforeEach() の呼び出しを包むために生成する(利用者が直接書くものではない)。
/// beforeEach 内の失敗はシナリオ全体を中断させる(前提が崩れた状態で本体を走らせない)。
public func ftRunBeforeEach(_ body: () -> Void) {
    FTRuntime.requireCore(command: "beforeEach").runLifecycle("beforeEach", allowAfterFailure: false, body)
}

/// @TestClass マクロが beforeAll() の呼び出しを包むために生成する(利用者が直接書くものではない)。
/// **run 全体でクラスごとに1回**(Shirates の beforeAll と同じ名前)。受け持つシナリオは親が決め(`core.runBeforeAll`)、
/// 親はそれが終わるまで他のデバイスでこのクラスのシナリオを起動しない。"began" を出した後は結果が不明でも撃ち直さない
/// (at-most-once)。失敗はシナリオ中断で、このクラスの残りのシナリオは親が走らせずに落とす。
/// 中断・画面凍結・ユーザー停止で本体が走らなかったときは "began" も出さない(親は未試行へ戻し、別のシナリオが受け持ち直す)。
/// 値を他のシナリオへ渡すのは writeRunMemo(run メモは run 全体で共有)
public func ftRunBeforeAll(_ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "beforeAll")
    guard core.runBeforeAll, !core.scenarioAborted, !core.deviceFrozen, !core.stoppedByUser else { return }
    func event(_ status: String) -> ScenarioEvent {
        var event = ScenarioEvent(kind: "beforeAll")
        event.status = status
        return event
    }
    core.emit(event("began"))
    core.runLifecycle("beforeAll", allowAfterFailure: false, body)
    core.emit(event(core.scenarioAborted || core.deviceFrozen || core.stoppedByUser ? "failed" : "passed"))
}

extension FTDriveCore {
    /// `beforeAll()` の中の対象外の宣言を失敗にするときの文(`skipScenarioNotApplicable`)。beforeAll は run に1回・始めたら撃ち直さない
    /// (at-most-once)ので、対象外にすると最初のシナリオだけが別の台へ回され(DR-214)、残りは「beforeAll failed」になって割れる。
    /// 台に依る手順の置き場(setUpDevice = 対象外ならその台の同じクラスを対象外にする)を示す
    static func beforeAllNotApplicableMessage(reason: String) -> String {
        "\(reason) — beforeAll() runs once per run, on whichever device takes the class's first scenario, and is not run again"
            + " on another device. Put device-dependent steps (fold(), unfold(), appSwitcher()) in setUpDevice() instead:"
            + " it runs on each device, and a not-applicable result there skips that device's scenarios of the class"
    }
}

/// @TestClass マクロが setUpDevice() の呼び出しを包むために生成する(利用者が直接書くものではない)。
/// 走らせるかは親が決める(`core.runSetUpDevice`)。**親は「試行した」時点で済み印を付ける**ので、
/// 結果が不明でも同じデバイスで撃ち直されない。失敗はシナリオ中断(後続シナリオは親が走らせずに落とす)。
/// 中断・画面凍結・ユーザー停止で本体が走らなかったときは "began" も出さない。
/// setUpDevice で設定したインスタンスのプロパティは**このシナリオのプロセスだけ**で見える
/// (他のシナリオへは writeRunMemo / readRunMemo で渡す)
public func ftRunSetUpDevice(_ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "setUpDevice")
    guard core.runSetUpDevice, !core.scenarioAborted, !core.deviceFrozen, !core.stoppedByUser else { return }
    func event(_ status: String) -> ScenarioEvent {
        var event = ScenarioEvent(kind: "deviceSetUp")
        event.status = status
        return event
    }
    core.emit(event("began"))
    core.runLifecycle("setUpDevice", allowAfterFailure: false, body)
    // 対象外の宣言(fold を折りたためない台で撃った等)も scenarioAborted を立てるので、失敗より先に見分ける。
    // 親は同じデバイスの同じクラスの後続を同じ理由の対象外にする(RunDeviceSession.setUpDeviceNotApplicable)
    if !core.deviceFrozen, !core.stoppedByUser, let reason = core.notApplicableReason {
        var notApplicable = event("notApplicable")
        notApplicable.notApplicableReason = reason
        core.emit(notApplicable)
        return
    }
    core.emit(event(core.scenarioAborted || core.deviceFrozen || core.stoppedByUser ? "failed" : "passed"))
}

/// @TestClass マクロが afterEach() の呼び出しを包むために生成する(利用者が直接書くものではない)。
/// **失敗後でも実行される**(片付けが飛ぶと後続シナリオを汚すため)。中断フラグは実行後に復元する。
public func ftRunAfterEach(_ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "afterEach")
    // 本体の検証の描画崩壊は afterEach が画面を動かす前に確かめる(片付けの起動で壊れた絵が消える)
    core.renderCollapseCheckpoint("at the end of the scenario")
    core.runLifecycle("afterEach", allowAfterFailure: true, body)
}

/// @TestClass マクロが afterAll() の呼び出しを包むために生成する(利用者が直接書くものではない)。
/// 呼ばれるのは `--after-all-only` の専用の子だけ(親が run の全デバイスの仕事の後に、run × クラスで1回起こす)。
/// beforeAll の成否に関わらず走る(片付け)。run メモは読める
public func ftRunAfterAll(_ body: () -> Void) {
    FTRuntime.requireCore(command: "afterAll").runLifecycle("afterAll", allowAfterFailure: true, body)
}

/// @TestClass マクロが tearDownDevice() の呼び出しを包むために生成する(利用者が直接書くものではない)。
/// 呼ばれるのは `--device-teardown-only` の専用の子だけ(親がデバイスの仕事の後に1クラス1回起こす)
public func ftRunTearDownDevice(_ body: () -> Void) {
    FTRuntime.requireCore(command: "tearDownDevice").runLifecycle("tearDownDevice", allowAfterFailure: true, body)
}

/// 条件が満たされるまでブロックを繰り返す(Shirates の doUntilTrue 相当)。**ブロックの中で DSL のコマンドを呼べる**
/// (Shirates の基本形 `{ scrollDown(); canSelect(...) }`)—— DSL スレッドで同期に実行する(repeatWhileCanSelect と同じ)。
/// 1周ごとに `"<title> #n"` のまとまりとして記録し、最後に結果を1ステップ残す。
/// ブロックが true を返せば成功。waitSeconds 経過または maxLoopCount 到達で NG(シナリオ中断)。
/// ブロックが throw したら**リトライせず**その場で NG(状態の待ちと実行時エラーを混ぜない)。
/// 中の DSL コマンドが失敗したらシナリオの中断に従って止まる(その失敗は記録済みなので重ねて記録しない)。
/// **1つのステップではない**ので、コマンド1つの締切(FTSync.commandTimeout)は掛からず waitSeconds だけで止まる。
/// 上限は時計で測り、中の操作の前でステップの減速が待った分は差し引く(負荷が高いときだけ試せる回数が減らないように)。
/// dry-run は1周だけ回して中のステップを列挙する
public func doUntilTrue(_ title: String, waitSeconds: Double? = nil, intervalSeconds: Double? = nil,
                        maxLoopCount: Int? = nil,
                        file: StaticString = #filePath, line: UInt = #line,
                        _ body: () throws -> Bool) {
    let core = FTRuntime.requireCore(command: "doUntilTrue")
    let description = "doUntilTrue \"\(title)\""
    if core.scenarioAborted {
        core.noteUnexecutedBlock()
        core.recordStep(description: description, status: .skipped(core.skipReason), file: "\(file)", line: Int(line),
                        command: "doUntilTrue")
        return
    }
    let waitSeconds = waitSeconds ?? core.tunables.doUntilTrueTimeout
    let intervalSeconds = intervalSeconds ?? core.tunables.doUntilTrueInterval
    let maxLoopCount = maxLoopCount ?? core.tunables.doUntilTrueMaxLoopCount
    if rejectsOutOfRangeSeconds(core, ["waitSeconds": waitSeconds],
                                description: description, command: "doUntilTrue", file: file, line: line) {
        return
    }
    // 間隔は断らずに丸める(負値・NaN・無限大は 0 = CommandDispatchTests.testNegativeIntervalDoesNotCrashTheProcess の契約)。
    // 上限は waitSeconds: 期限を過ぎた後に試すのは1回だけなので、それ以上眠っても試行の回数は変わらず終わりが遅れるだけ
    // (桁外れの有限値で Thread.sleep が戻らない・IdleAllowance の Int(秒 * 1000) が trap する形も消える)
    let pause = intervalSeconds.isFinite ? min(max(0, intervalSeconds), waitSeconds) : 0
    let clock = ContinuousClock()
    let start = clock.now
    var deadline = Date().addingTimeInterval(waitSeconds)
    var loops = 0
    var failure: (reason: String, kind: StepFailureKind?)?
    // 本体が DSL を呼ばない素の Swift なら周回の間は出力が無い。期限を越える最後の1周の間隔までを親の idle 打ち切りへ
    // 申告する(1周の本体そのものの長さは分からない = 本体が長く黙るなら申告の外)
    IdleAllowance.during(seconds: waitSeconds + pause) {
        while true {
            let pacedBefore = core.pacedMsTotal.value
            var held = false
            var thrown: Error?
            core.runGroup("\(title) #\(loops + 1)", file: "\(file)", line: Int(line), closesInside: false) {
                do { held = try body() } catch { thrown = error }
            }
            loops += 1
            deadline += Double(core.pacedMsTotal.value - pacedBefore) / 1000
            if core.scenarioAborted { return }  // 申告を閉じてから下でもう一度見て抜ける
            if let thrown {
                failure = (thrown.localizedDescription, StepFailureKind.of(thrown: thrown))
                break
            }
            if held || core.isDryRun { break }
            if loops >= maxLoopCount {
                failure = ("doUntilTrue \"\(title)\" did not hold within the \(maxLoopCount)-attempt limit", nil)
                break
            }
            if Date() >= deadline {
                failure = ("doUntilTrue \"\(title)\" did not hold within \(FTSeconds.format(waitSeconds))s"
                           + " (\(loops) attempt(s))", nil)
                break
            }
            Thread.sleep(forTimeInterval: pause)
        }
    }
    if core.scenarioAborted { return }
    let durationMs = DurationConversion.milliseconds(clock.now - start)
    if let failure {
        core.recordStep(description: description, status: .failed(failure.reason), file: "\(file)", line: Int(line),
                        durationMs: durationMs, command: "doUntilTrue", failureKind: failure.kind)
        core.handleFailure(stepDescription: description, reason: failure.reason, failureKind: failure.kind)
    } else {
        core.recordStep(description: "\(description) → \(loops) attempt(s)", status: .passed, file: "\(file)",
                        line: Int(line), durationMs: durationMs, command: "doUntilTrue")
    }
}

/// DSL コマンドが自前で NG にするときのエラー(メッセージがそのままステップの失敗理由になる)
enum FTCommandError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

/// 直後のステップの表示(実行ログ・レポート・録画のステップ一覧)を、引数の文字列そのものにする(DR-273。実行時に決まる `//` コメント)。
/// `//` コメントより優先し、同じ行でつないだ続き(`select(...).textIs(...)`)にも付く。直後にステップが無いまま節・scene・前後処理が
/// 終わったとき、直後が `procedure` / `verify` のとき、続けて `describeCommand` を呼んだときは、説明だけを1行で出す(✅ は付けない)。
/// 記録(結果 JSON・events)は `comment` に載り、コマンドは `description` に残る
public func describeCommand(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
    FTRuntime.requireCore(command: "describeCommand").setPendingDescription(message, file: "\(file)", line: Int(line))
}

/// 手順に名前を付けて1つにまとめる(Shirates の procedure = describe + silent)。**ブロックの中で DSL のコマンドを呼べる**
/// —— DSL スレッドで同期に実行する(repeatWhileCanSelect / doUntilTrue と同じ)。中のステップは `[title]` を前置して
/// 記録し、**レポート(.md)では畳む**(成功・skip は出さず `procedure "title"` の1行だけ。失敗・判定不能・フォールバック・
/// 自己修復・screenshot() の絵は畳まない = ScenarioReportWriter)。結果 JSON・イベントには全部残す。
/// 中のコマンドが失敗したらシナリオ中断に従って止まる(その失敗が記録に残るので重ねて記録しない)。
/// throw したらその場で NG。**1つのステップではない**ので FTSync のコマンド上限は掛からない。
/// 中の生の Swift コードは、前段が失敗していれば走らない(scene のブロックと違う = 失敗後に走らせたくない処理の置き場)。
/// dry-run でも中を実行する(中の DSL は dry-run の扱いになる。生の Swift は scene のブロックと同じく走る)
public func procedure(_ title: String,
                      file: StaticString = #filePath, line: UInt = #line,
                      _ body: () throws -> Void) {
    let core = FTRuntime.requireCore(command: "procedure")
    let description = "procedure \"\(title)\""
    // 締めのステップは自分のまとまりの中で記録する = 中のステップは畳まれ、締めが名前の1行になる(DR-275)。
    // 失敗は中のその場で名前の行に ❌。記録の description には自分の名前を前置しない(FTDriveCore.recordStep の groupPrefix)
    if core.scenarioAborted {
        core.noteUnexecutedBlock()
        core.runGroup(title, file: "\(file)", line: Int(line), closesInside: true) {
            core.recordStep(description: description, status: .skipped(core.skipReason), file: "\(file)", line: Int(line),
                            command: "procedure")
        }
        return
    }
    let clock = ContinuousClock()
    let start = clock.now
    var thrown: Error?
    var recordedFailure = false
    core.procedureDepth += 1
    let lastIndexBefore = core.withState { core.stepCounter }
    core.runGroup(title, file: "\(file)", line: Int(line), closesInside: true) {
        do { try body() } catch { thrown = error }
        // 中で置いて使われなかった説明は締めに当てず中の1行として出す(まとまりの出口と同じ)
        core.flushPendingDescription(closingRanges: false)
        core.procedureDepth -= 1
        if core.scenarioAborted {
            // 中で対象外になった: 失敗の行も締めの行も無いと、畳んだ中の成功が実行ログとレポートから消える
            if core.notApplicableReason != nil, thrown == nil {
                core.recordStep(description: description,
                                status: .skipped(core.stoppedPartwayReason(afterStepIndex: lastIndexBefore)),
                                file: "\(file)", line: Int(line),
                                durationMs: DurationConversion.milliseconds(clock.now - start), command: "procedure")
            }
            return
        }
        let durationMs = DurationConversion.milliseconds(clock.now - start)
        if let thrown {
            core.recordStep(description: description, status: .failed(thrown.localizedDescription), file: "\(file)",
                            line: Int(line), durationMs: durationMs, command: "procedure",
                            failureKind: StepFailureKind.of(thrown: thrown))
            recordedFailure = true
        } else {
            core.recordStep(description: description, status: .passed, file: "\(file)", line: Int(line),
                            durationMs: durationMs, command: "procedure")
        }
    }
    if recordedFailure, let thrown {
        core.handleFailure(stepDescription: description, reason: thrown.localizedDescription,
                           failureKind: StepFailureKind.of(thrown: thrown))
    }
}

/// iOS の back() を、最後に起こしたのが対象アプリで、そのプロセスが居ないときは撃たずに断る。**back はアプリを起こしてしまう**
/// (inapp-boost モードは XCUITest の activate でセッションを向けるので、止めたアプリを in-app ブリッジ無しで起こして ✅・後続は
/// 「this session stopped it」の赤 = 25周目 iultra F2・6/6)。人は動いていないアプリへ「戻る」ことはできない。
/// 生死を答えられない(実機)・別のアプリを最後に起こした(そのアプリの上の back)ときは断らない
/// **照会(simctl の launchctl。1回 0.1〜0.3 秒)はこのシナリオが止めた後だけ撃つ**(`appUnderTestLife`。back のたびに払わない)
func notRunningAppBackRefusal(core: FTDriveCore) async -> StoppedAppRefusal? {
    guard core.platform == "ios", core.appUnderTestLife == .stoppedByScenario,
          core.executor.lastLaunchedAppBundleID == core.appBundleID,
          await core.appKnownGoneAfterScenarioStopped() else { return nil }
    return StoppedAppRefusal(
        message: "back: the app under test (\(core.appBundleID)) is not running — this scenario stopped it — so nothing was"
            + " sent. back() would start it, and a person cannot go back into an app that is not running"
            + FailureTextLayout.remedyLine(StoppedAppAdvice.startAgain(afterStopping: core.executor.appUnderTestAdviceCommand)))
}

extension FTDriveCore {
    /// 途中で対象外になった procedure の締めの理由。畳まれた成功のステップ(この番号より後)を実行順に並べる
    func stoppedPartwayReason(afterStepIndex: Int) -> String {
        let prefix = "[\(groupStack.joined(separator: "/"))] "
        let ran = withState { record.scenes.flatMap(\.steps) }.filter { step in
            step.index > afterStepIndex && step.command != "procedure" && !Self.isDisplayOnly(step.command)
                && step.status.eventStatus.status == "passed"
                && StepLineFolding.folds(continuesLine: step.continuesLine, status: "passed")
        }.map { $0.description.hasPrefix(prefix) ? String($0.description.dropFirst(prefix.count)) : $0.description }
        let stopped = "stopped partway: not applicable"
        return ran.isEmpty ? stopped : "\(stopped); ran before that: \(ran.joined(separator: ", "))"
    }

    /// このシナリオが止めた対象アプリが、今も居ないと言えるか(iOS)。照会が答えればその答え(居る = 起きている → false)。
    /// **照会が無い・答えられない**(実機)ときは、inapp-boost モードで「止めた後に起こしうる操作を撃っていない」(`appStoppedByScenario`)
    /// ことを根拠にする = back / tapAppIcon が止めたアプリをブリッジ無しで起こさない(phys F1/F2・31周目)。xcuitest はランナーが別の
    /// プロセスで断るので対象外
    func appKnownGoneAfterScenarioStopped() async -> Bool {
        if let alive = appAliveProbe, let answer = await alive(appBundleID) { return answer == false }
        return executor.primaryCaptureOmitsSystemUI && appStoppedByScenario
    }

    /// inapp-boost モードの XCUITest 側のドライバ(`AppAttachDriver`)が activate の前に聞く断り文(nil = 撃ってよい)。
    /// 判定は back() と同じ「このシナリオが止めた後・今も居ない」(`appKnownGoneAfterScenarioStopped`)。**back() と違い、最後に
    /// 別のアプリを起こした後も断る**(back は別のアプリの上の戻るとして正当だが、activate は必ず対象アプリを起こす)。
    /// 照会は止めた後だけ撃ち、居ると答えたら起動済みへ戻す(DSL の知らない起動 = openURL の注入付きの起こし直し等の後に
    /// activate のたびに照会を払い続けない)
    public func revivalRefusal() async -> String? {
        guard platform == "ios", appUnderTestLife == .stoppedByScenario else { return nil }
        // 照会は1回だけ(答えたらその答え。答えられないときだけ appKnownGoneAfterScenarioStopped の根拠 = 照会は再び撃たない)
        if let alive = appAliveProbe, let running = await alive(appBundleID) {
            if running { noteAppUnderTestFoundRunning(); return nil }
        } else if await !appKnownGoneAfterScenarioStopped() {
            return nil
        }
        return "The app under test (\(appBundleID)) is not running — this scenario stopped it — so this step was not sent:"
            + " it would start the app without the in-app bridge, and every later step would fail"
            + FailureTextLayout.remedyLine(StoppedAppAdvice.startAgain(afterStopping: executor.appUnderTestAdviceCommand))
    }
}

/// `FlowStep` を通らない操作の前に、登録済み(iosAlertHandler)のアラートを閉じる。閉じられなければ撃たずに投げる
private func closeRegisteredAlert(_ executor: StepExecutor, action: String) async throws {
    if let refusal = try await executor.registeredAlertRefusalBeforeDirectOperation(action: action) {
        throw AppLeftRefusalError(message: refusal.message, kind: refusal.kind)
    }
}

/// 撃つ前の門(StepExecutor.appLeftRefusal)の断りを、失敗の種別付きで投げる(performCustom の失敗の種別はエラーの型から採る)
struct AppLeftRefusalError: LocalizedError, StepFailureKindProviding {
    let message: String
    let kind: StepFailureKind?
    var errorDescription: String? { message }
    var stepFailureKind: StepFailureKind? { kind }
}
