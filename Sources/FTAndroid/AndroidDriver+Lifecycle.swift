// AndroidDriver+Lifecycle.swift
// AppDriver のアプリ寿命・前面判定・install/launch/activate/home/back。
import CryptoKit
import Foundation
import FTBridgeClient
import FTCore
import FTEmulatorGrpc

extension AndroidDriver {
    public func status() async throws -> StatusResponse {
        // ブリッジの /status に一本化(ready判定にブリッジ疎通を伴わせ、接続不能なら早期に失敗させる)
        // **ここで撃ち直さない**: 2回目は withBridge がブリッジを起動し直す = run の死活プローブが実行中の操作を巻き込む。
        // 状態確認の道具の撃ち直しは呼び手の ftStatus が持つ
        try await withBridge { try await $0.status() }
    }

    /// `adb install` / `uninstall` / `pm clear` の成否。**終了コードと "Success" の両方** —— 失敗の出力もパスや
    /// パッケージ名に "Success" を含みうる
    static func adbSucceeded(_ result: Shell.Result) -> Bool {
        result.status == 0 && result.output.contains("Success")
    }

    /// アプリを残してデータだけ消す(`pm clear`)。**refs も落とす**: 消したあとの画面は
    /// 別物なので、古い ref でのタップを「先に snapshot」エラーへ倒す(launch と同じ規律)
    public func clearAppData(bundleID: String) async throws {
        try AndroidPackageName.require(bundleID)
        try requireDeviceAnswers()
        let result = try adb(["shell", "pm", "clear", bundleID])
        guard Self.adbSucceeded(result) else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "failed to clear app data (is \(bundleID) installed?): \(result.tail)")
        }
        // **消したのがセッションのアプリのときだけ控えを外す**(別のアプリの消去で控えを外すと、宛先省略の terminate が
        // 何も止めずに終わる)。控えの復元は refs を空にする前(空だと古い refs まで戻る)
        restoreStateIfNeeded()
        refCenters = [:]
        domBridgeRefs = [:]
        browserPage = nil
        webNumberRefs = []
        if currentPackage == bundleID { currentPackage = nil }
        persistState()
    }

    /// URL(ディープリンク)を配送する。`am start -W` は遷移完了を待つ。bundleID が非 nil のときは**先に照会**
    /// (`cmd package resolve-activity`。操作ではない)し、対象アプリがその URL を受けられるときだけ package を付ける
    /// (付けるとチューザ/ブラウザへ流れず対象アプリへ直行する)。受けられない(照会が成功し、対象アプリの口が無い)ときは
    /// package なしで配る = 別のアプリのスキームの URL が iOS と同じく届く。照会が失敗したら package を付けたまま撃つ(従来どおり)。
    /// **am の出力の文言で撃ち直しを決めない**(届いたか分からない操作を重ねない。DR-136)。
    /// 画面遷移を伴うため直前の ref は無効(launch と同じ理由: 次の snapshot 前に古い ref で
    /// タップされると誤爆する)
    public func openURL(_ url: String, bundleID: String?) async throws {
        try requireDeviceAnswers()  // 凍結した端末で `am start -W` が返らず MCP 全体を握るのを入口で断る
        var package = bundleID
        var sentWithoutPackage = false
        if let bundleID, try !targetCanReceive(url: url, bundleID: bundleID) {
            package = nil
            sentWithoutPackage = true
        }
        let startArgs = try Self.amStartArgs(url: url, package: package)
        let driver = UncheckedTransfer(self)
        let result = try await Self.offCooperativePool { try driver.value.adb(startArgs) }
        guard result.status == 0, !Self.amStartIndicatesFailure(output: result.output) else {
            throw DriverError.badResponse(status: Int(result.status),
                body: Self.openURLFailureText(tail: result.tail, bundleID: sentWithoutPackage ? bundleID : nil))
        }
        refCenters = [:]
        domBridgeRefs = [:]
        browserPage = nil
        webNumberRefs = []
        if let package { currentPackage = package; lastTreeForegroundPackage = nil; departedTreePackage = nil }
        // package なしで配った事実を DSL の openURL へ運ぶ(`StepNote.openURLSentWithoutPackageMarker`。読まれたら消える)。配らなかった回は前の値を残さない
        pendingTypeNote = sentWithoutPackage ? StepNote.openURLSentWithoutPackageMarker : nil
        persistState()
    }

    @discardableResult
    public func install(packagePath: String) async throws -> String? {
        try requireDeviceAnswers()
        // .apks(App Bundle 由来のスプリット)は adb install に渡せない(単一 APK ではない)。
        // 署名違いの入れ直し(AndroidSignatureMismatch)は bundletool の失敗出力が別の形なのでこちらには掛けない
        if ApksBundle.isApks(path: packagePath) {
            try installSplitBundle(apksPath: packagePath)
            return nil
        }
        // Play Protect の門は adb(_:) が引数で掛ける(AdbInstallVerifier)
        var result = try adb(["install", "-r", packagePath])
        var note: String?
        if !Self.adbSucceeded(result), AndroidSignatureMismatch.isMismatch(installOutput: result.output) {
            let reinstalled = try reinstallAfterSignatureMismatch(
                packagePath: packagePath, apkPackageName: AndroidPackageInspector.packageName(apkPath: packagePath))
            (result, note) = (reinstalled.result, reinstalled.note)
        }
        guard Self.adbSucceeded(result) else {
            // 入れ直しの途中で落ちたら、アンインストール済み(データは消えた)ことも失敗文に残す
            throw DriverError.badResponse(status: Int(result.status),
                body: "failed to install the app: \(result.tail)" + (note.map { " (\($0))" } ?? ""))
        }
        return note
    }

    /// 署名違いの入れ直し(方針は AndroidSignatureMismatch)。入れ直した結果と、呼び手が見せる1行(`install` の戻り値)を返す。
    /// 入れ直しが失敗しても note は付く(消した事実は変わらない)ので、呼び手は result の成否と別に扱う
    /// 子のサンドボックスからも通る形だけを撃つ(`uninstall <pkg>` / `install <apk>` / debuggable プローブ = AdbPolicy 許可済み)
    func reinstallAfterSignatureMismatch(packagePath: String, apkPackageName: String?) throws -> (result: Shell.Result, note: String) {
        // uninstall / install は期限なし = 撃つ関数の入口で端末が答えるか確かめる(AndroidDeviceAnswerTimeoutScanTests)
        try requireDeviceAnswers()
        let who = serial ?? "?"
        let package = apkPackageName.flatMap { AndroidPackageName.isShellSafe($0) ? $0 : nil }
        var debuggable: Bool?
        if let package, let probe = WebViewDOMFallback.probeCommand(packageID: package),
           let probed = try? adbAnswering(probe) {
            debuggable = AndroidSignatureMismatch.installedDebuggable(probeOutput: probed.output, status: probed.status)
        }
        // 入れ直しの前提が package を要るので、名前が判らなければ事実が揃わない
        // 入れ直してよいのは Emulator と確定したときだけ(読めない TCP の台は nil = 断る側)
        let isEmulator: Bool? = package == nil ? nil : serial.flatMap(AndroidPhysicalness.resolve).map { !$0 }
        let decision = AndroidSignatureMismatch.action(isEmulator: isEmulator, installedDebuggable: debuggable)
        guard let package, case .reinstall(let reason) = decision else {
            var unknown = true
            if case .refuse(let u) = decision, package != nil { unknown = u }
            throw DriverError.badResponse(status: 0, body: AndroidSignatureMismatch.refusalMessage(
                serial: who, package: package, unknown: unknown))
        }
        // 消せたと確かめてから「消した」と言う(失敗した uninstall の後に入れ直しても同じ失敗になるだけ)
        let removed = try adb(["uninstall", package])
        guard Self.adbSucceeded(removed) else {
            throw DriverError.badResponse(status: Int(removed.status),
                body: AndroidSignatureMismatch.uninstallFailedMessage(serial: who, package: package, tail: removed.tail))
        }
        let note = AndroidSignatureMismatch.reinstalledNotice(package: package, reason: reason)
        return (try adb(["install", packagePath]), note)
    }

    /// .apks は bundletool へ委譲する(スプリットの選別は toc.pb の targeting = ApksBundle 参照)。
    /// 端末の指定は `--device-id`(serial 無し = 接続が1台のときだけ通る adb と同じ意味論)
    private func installSplitBundle(apksPath: String) throws {
        guard let bundletool = ApksBundle.findBundletool() else {
            throw DriverError.badResponse(status: 127,
                body: ApksBundle.missingBundletoolMessage(apksPath: apksPath))
        }
        // bundletool は adb を自分で spawn する(= adb(_:) の門を通らない)ので、ここで明示的に掛ける
        let result = try AdbInstallVerifier.withVerificationOff(adb: rawAdb) {
            try Shell.run(ApksBundle.installArgs(
                bundletool: bundletool, apksPath: apksPath, serial: serial, adb: adbPath), timeout: Self.adbHangCeilingSeconds)
        }
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "failed to install the split bundle (.apks): \(result.tail)")
        }
    }

    public func uninstall(bundleID: String) async throws {
        try AndroidPackageName.require(bundleID)
        try requireDeviceAnswers()
        let result = try adb(["uninstall", bundleID])
        guard Self.adbSucceeded(result) else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "failed to uninstall the app: \(result.tail)")
        }
    }

    /// フォアグラウンドのアプリが bundleID と一致するか(DSL の appIs)。
    /// ホスト側で dumpsys を引く(ブリッジはアプリ内 a11y ツリーしか見えず、他プロセスの
    /// window は見えない。AndroidForegroundWindows と同じ制約)
    public func isAppForeground(bundleID: String) async throws -> Bool {
        let result = try adbAnswering(["shell", "dumpsys", "window", "windows"])
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "dumpsys window windows failed: \(result.tail)")
        }
        let front = AndroidForegroundWindows.topmostAppPackage(dumpsys: result.output)
        // 焦点の dumpsys は対象アプリが最前面と読めた回だけ撃つ(正常系に adb を足さない)
        let shadeHolds = front == bundleID && shadeHoldsInputFocus(windows: result.output)
        return try Self.isForeground(bundleID: bundleID, front: front, shadeHoldsInputFocus: shadeHolds)
    }

    /// **前面を読めないときは「前面でない」と答えず投げる**(`ForegroundUnreadable`)。false に畳むと、呼び手は
    /// 「読めない」を「別のアプリが前面」と断定する。遷移の途中でも読めない
    /// **入力の焦点をシェード(NotificationShade)が持つ間は前面と答えない**: `topmostAppPackage` は「`/` を含む最初の可視の窓」なので
    /// シェードを下ろしていても下の対象アプリを返す。焦点の持ち主の判定は `inputFocusHeldByShade` の範囲に留める
    /// (キーボード・トースト・権限のダイアログでは false にならない)
    static func isForeground(bundleID: String, front: String?, shadeHoldsInputFocus: Bool = false) throws -> Bool {
        guard let front else { throw ForegroundUnreadable() }
        return front == bundleID && !shadeHoldsInputFocus
    }

    /// キーガードが出ているか。dumpsys が失敗したら `.failed`・行が無ければ `.notAnswerable`
    public func keyguardShowing() async -> Probe<Bool> {
        let result: Shell.Result
        do { result = try adbAnswering(["shell", "dumpsys", "window", "displays"]) } catch { return .failed(error.localizedDescription) }
        guard result.status == 0 else { return .failed("dumpsys window displays failed: \(result.tail)") }
        guard let showing = AndroidForegroundWindows.keyguardShowing(displaysDumpsys: result.output) else { return .notAnswerable }
        return .value(showing)
    }

    /// 窓の dumpsys が読めて、シェードの窓が可視でなければ `.value(false)`(焦点の dumpsys は撃たない)。読めなければ `.failed`
    public func systemUIHoldsInputFocus() async -> Probe<Bool> {
        let windows: Shell.Result
        do { windows = try adbAnswering(["shell", "dumpsys", "window", "windows"]) } catch { return .failed(error.localizedDescription) }
        guard windows.status == 0 else { return .failed("dumpsys window windows failed: \(windows.tail)") }
        guard AndroidForegroundWindows.shadeCovering(dumpsys: windows.output) else { return .value(false) }
        let focus: Shell.Result
        do { focus = try adbAnswering(["shell", "dumpsys", "window", "displays"]) } catch { return .failed(error.localizedDescription) }
        guard focus.status == 0 else { return .failed("dumpsys window displays failed: \(focus.tail)") }
        return .value(AndroidForegroundWindows.inputFocusHeldByShade(dumpsys: focus.output))
    }

    /// 前面にアプリの窓が無い回も `.notAnswerable`(読めなかった = 投げた回だけ `.failed`)
    public func foregroundAppID() async -> Probe<String> {
        await Probe.of { try readForegroundAppID() }
    }

    /// `foregroundAppID()` の投げる口。`isAppForeground` は読めなかったことを `ForegroundUnreadable` へ写すのでこちらを使う
    func readForegroundAppID() throws -> String? {
        let result = try adbAnswering(["shell", "dumpsys", "window", "windows"])
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "dumpsys window windows failed: \(result.tail)")
        }
        return AndroidForegroundWindows.topmostAppPackage(dumpsys: result.output)
    }

    /// パッケージが入っているか。**判定できないときは nil**(adb 不調でも「未インストール」と
    /// 断じない)。launch 失敗の切り分け文言に使う
    public func isInstalled(bundleID: String) -> Bool? {
        guard AndroidPackageName.isShellSafe(bundleID) else { return nil }
        // 期限つき(凍結した端末は答えない。尽きたら不明 = nil。launch の門・一覧の呼び手を握らせない)
        guard let result = try? adbProbe(["shell", "pm", "list", "packages", bundleID],
                                         timeout: Self.deviceAnswerTimeoutSeconds),
              result.status == 0 else { return nil }
        // pm list packages は前方一致で引くので、行の完全一致で判定する
        return result.output.split(separator: "\n")
            .contains { $0.trimmingCharacters(in: .whitespaces) == "package:\(bundleID)" }
    }

    /// プロセスが走っているか(`pidof`)。**判定できないときは nil**(adb 不調を「走っていない」と断じない)。
    /// 動いていないアプリの `am force-stop` も終了コード 0 で黙るので、止めたと言う前後の確認に使う
    public func isRunning(bundleID: String) -> Bool? {
        guard AndroidPackageName.isShellSafe(bundleID),
              let result = try? adbProbe(["shell", "pidof", bundleID], timeout: Self.deviceAnswerTimeoutSeconds)
        else { return nil }
        let pids = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.status == 0 { return !pids.isEmpty }
        // pidof は該当無しで 1 を返す(出力は空)。それ以外の失敗は判定不能
        return result.status == 1 && pids.isEmpty ? false : nil
    }

    /// OS が常駐させるパッケージ(`dumpsys package` の flags に PERSISTENT。systemui・phone 等)か。**判定できないときは nil**。
    /// force-stop しても OS が再起動し、止めている間は画面(ステータスバー・通知)が崩れるので、テスト対象としては止めない
    public func isPersistentPackage(bundleID: String) -> Bool? {
        guard AndroidPackageName.isShellSafe(bundleID),
              let result = try? adbProbe(["shell", "dumpsys", "package", bundleID], timeout: Self.deviceAnswerTimeoutSeconds),
              result.status == 0 else { return nil }
        return Self.packageDumpIsPersistent(result.output)
    }

    /// system のパッケージか(`-s` に居て `-3` に居ない)。**判定できないときは nil**。更新が当たった system アプリは両方に出ることがあり、
    /// その場合は user 側を採る(`listPackages` と同じ規則)
    public func isSystemPackage(bundleID: String) -> Bool? {
        guard let all = try? listPackages(includeSystem: true) else { return nil }
        guard let match = all.first(where: { $0.id == bundleID }) else { return nil }
        return !match.isUser
    }

    /// `dumpsys package <pkg>` の出力に PERSISTENT フラグがあるか(`flags=[ … ]` または古い版の `pkgFlags=[ … ]` の行)
    static func packageDumpIsPersistent(_ dump: String) -> Bool {
        dump.split(separator: "\n").contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return (trimmed.hasPrefix("flags=[") || trimmed.hasPrefix("pkgFlags=["))
                && trimmed.split(whereSeparator: { $0 == " " || $0 == "[" || $0 == "]" }).contains("PERSISTENT")
        }
    }

    public func launch(bundleID: String) async throws {
        beginAction()
        lastLaunchStoppedForeground = nil
        // force-stop+monkey+am start フォールバックと整定待ちはブリッジ側 handleLaunch() が持つ
        // (ここでの追加 sleep は不要)
        try AndroidPackageName.require(bundleID)
        let lockBefore = rotationSettingsBeforeLaunch()
        defer { restoreRotationSettings(lockBefore) }
        // launch の直前に /status を1往復読む(読みなので張り直してよい)。切れていればここでレジストリを捨てて張り直すので、
        // launch 自体は生きたブリッジへ1回だけ撃つ(launch は届いたか分からない操作 = 撃ち直さない)。答えなくても launch の門に任せる
        _ = try? await withBridge(readOnly: true) { try await $0.status() }
        lastLaunchStoppedForeground = try await withBridge { try await $0.launchReportingStoppedForeground(bundleID: bundleID) }
        // 再起動で旧 snapshot の ref は無効。メモリ・永続化の両方から落とし、
        // 以後の tap(ref:) を「先に snapshot」エラーに倒す(古い座標への誤タップ防止)
        refCenters = [:]
        domBridgeRefs = [:]
        browserPage = nil
        webNumberRefs = []
        currentPackage = bundleID
        departedTreePackage = nil
        lastTreeForegroundPackage = nil  // 前の木の前面は launch した相手より古い(焦点なしの文の名指しは木の前面が先)
        persistState()
    }

    /// 状態を保持したまま前面化する。ブリッジの launch(force-stop+再起動)は使わず adb 直で

    /// ブリッジを経由せず画面を変えた後の整定。**ブリッジの QuietWaiter(a11y イベント駆動)**を
    /// 呼ぶ(プッシュ型。PT-2 の第1原則)。
    ///
    /// **固定 sleep にしない**: 固定値はマシン性能・並列負荷・アニメーション長で過不足が出る
    /// (iOS 側で同じ問題を実測した。PT-3.8)。ブリッジが応答しない・旧版(v19 未満)で
    /// ルートが無い等で失敗したときだけ 800ms へ落ちる(整定ゼロで進むと直後の
    /// snapshot が遷移前の画面を掴むため、黙って素通ししない)。
    func settleViaBridge() async {
        if SettleOverride.skip { return }  // settle: false = 操作後の整定待ちを全部飛ばす(800ms の縮退も含む)
        do {
            try await withBridge(readOnly: true) { try await $0.settle() }
        } catch {
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
    }

    /// monkey の失敗出力から引数のエコー(`bash arg:` / `args:` / ` arg:` / `data=`。失敗のたびに十数行)を
    /// 落とし、理由の行(例 `** No activities found to run, monkey aborted.`)だけを残す。
    /// 残る行が無ければ元の出力をそのまま返す(理由を消して空文にしない)
    static func monkeyFailureDetail(_ output: String) -> String {
        let echoPrefixes = ["bash arg:", "args:", "arg:", "data="]
        let kept = output.split(separator: "\n").filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && !echoPrefixes.contains { trimmed.hasPrefix($0) }
        }
        return kept.isEmpty ? output : kept.joined(separator: "\n")
    }

    /// 前面化の monkey の引数。**`--pct-syskeys 0` を外さない** —— monkey は起動前に「システムキーの割合 > 0 なのに
    /// 端末に物理キーが無い」を検査して何も送らずに終わる(exit 251・出力は `** SYS_KEYS has no physical keys but with
    /// factor 2.0%.` だけ)。Android 17 の Pixel 10 Pro の Emulator で 12/12 そうなった。形は `AdbPolicy` と同期。
    /// パッケージ名を adb shell へ埋めるので、組み立てる前に検める(呼び手の検めに頼らない)
    static func activateMonkeyArguments(bundleID: String) throws -> [String] {
        try AndroidPackageName.require(bundleID)
        return ["shell", "monkey", "--pct-syskeys", "0", "-p", bundleID, "-c", "android.intent.category.LAUNCHER", "1"]
    }

    /// ランチャーが送る intent と同じ形の `am start` の引数(`-f 0x10200000` = NEW_TASK|RESET_TASK_IF_NEEDED)。
    /// ブリッジの `BridgeRouter.attemptLaunch` と同期。形は `AdbPolicy` と同期
    static func launcherStartArguments(component: String) throws -> [String] {
        guard AndroidPackageNameGrammar.isLauncherComponent(component) else {
            throw DriverError.badResponse(status: 400, body: "not a valid Android component name: \"\(component)\"")
        }
        return ["shell", "am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER",
                "-f", "0x10200000", "-n", component]
    }

    /// `cmd package resolve-activity --brief` の出力から `<pkg>/<class>` の行を取る(最後の `/` を含む行)。無ければ nil
    /// 対象のパッケージの起動口だけを返す(LAUNCHER が複数あると選択画面 `android/…ResolverActivity` が返る = nil で monkey へ戻す)
    static func parseLauncherComponent(_ output: String, bundleID: String) -> String? {
        var found: String?
        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("/") { found = trimmed }
        }
        return found.flatMap { AndroidPackageNameGrammar.isLauncherComponent($0) && $0.hasPrefix(bundleID + "/") ? $0 : nil }
    }

    /// パッケージの LAUNCHER の起動口。解決できない(読めない・出力が想定外)ときは nil = 呼び手は monkey へ戻る
    func launcherComponent(bundleID: String) throws -> String? {
        try AndroidPackageName.require(bundleID)
        let result = try adbAnswering(["shell", "cmd", "package", "resolve-activity", "--brief",
                                       "-c", "android.intent.category.LAUNCHER", bundleID])
        guard result.status == 0 else { return nil }
        return Self.parseLauncherComponent(result.output, bundleID: bundleID)
    }

    /// ランチャー intent を送る(起動中ならタスクが前面に来るだけ)。
    public func activate(bundleID: String) async throws {
        beginAction()
        try AndroidPackageName.require(bundleID)
        try requireDeviceAnswers()
        let lockBefore = rotationSettingsBeforeLaunch()
        defer { restoreRotationSettings(lockBefore) }
        // ランチャーと同じ intent(MAIN/LAUNCHER)で前面へ出す。monkey の intent は action・category が無く、既存タスクの root と
        // 一致せず standard の Activity が積まれる。起動口を解決できないときだけ monkey
        let startArgs = try launcherComponent(bundleID: bundleID).map { try Self.launcherStartArguments(component: $0) }
            ?? Self.activateMonkeyArguments(bundleID: bundleID)
        let driver = UncheckedTransfer(self)
        let result = try await Self.offCooperativePool { try driver.value.adb(startArgs) }
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "failed to bring the app to the foreground: \(Self.monkeyFailureDetail(result.tail))")
        }
        // monkey は intent 送信のみで遷移完了を待たないため、直後の snapshot が遷移前の画面を
        // 掴まないよう整定を待つ(settleViaBridge)
        await settleViaBridge()
        // **intent を送れたことは前面に来たことではない**: ロック画面・通知シェードの下ではアプリが前面に来ず、成功と返すと
        // 呼び手は「戻した」と読んで先へ進む。シェードの窓が入力フォーカスを持つなら断る(読めなければ黙る = 従来どおり)
        if let displays = try? adbAnswering(["shell", "dumpsys", "window", "displays"]),
           displays.status == 0, let refusal = Self.activateBlockedByShade(bundleID: bundleID, displaysDumpsys: displays.output) {
            throw DriverError.badResponse(status: 409, body: refusal)
        }
        restoreStateIfNeeded()  // 状態保持の前面化なので refs は維持(空の状態で persist して消さない)
        currentPackage = bundleID
        lastTreeForegroundPackage = nil
        departedTreePackage = nil
        persistState()
    }

    /// activate の直後にシェード・クイック設定・ロック画面の窓が入力フォーカスを持っていれば断りの文。そうでなければ nil。
    /// ロック画面と通知シェードは窓名(NotificationShade)から分けられないので両方を名指しする
    static func activateBlockedByShade(bundleID: String, displaysDumpsys: String) -> String? {
        guard AndroidForegroundWindows.inputFocusHeldByShade(dumpsys: displaysDumpsys) else { return nil }
        return "the launch intent for \(bundleID) was sent, but the app did not come to the front: the notification shade,"
            + " quick settings or the lock screen holds the input focus (a PIN lock cannot be dismissed by the tool)."
            + " Close the shade (DSL: back() / MCP: ft_navigate back) or unlock the device, then bring the app back."
    }

    /// タスク一覧(最近使ったアプリ)を開く。**gRPC の名前付きキーは使わない**(理由は home())。
    /// adb keyevent 直行。
    public func openAppSwitcher() async throws {
        beginAction()
        try await sendKeyevent("KEYCODE_APP_SWITCH", what: "opening the app switcher")
        let sentAt = ContinuousClock.now
        // keyevent は遷移完了を待たないため、直後の snapshot 用の整定待ち(activate と同様)
        await settleViaBridge()
        await waitOutAppSwitch(since: sentAt)
    }

    /// **アプリを切り替えるキー(HOME・APP_SWITCH)の後 `appSwitchTimeout` は次の入力を撃たない**。Android の入力の配送
    /// (AOSP InputDispatcher)は切り替えのキーを受けると上限 APP_SWITCH_TIMEOUT(500ms)まで切り替えを待ち、上限までに
    /// 済まなければ**その時点で配送待ちの入力を捨てる**(端末ログ「Dropped event because of pending overdue app switch」)。
    /// その間に撃ったドラッグは途中の MOVE から捨てられて「injectInputEvent was refused」の赤になり、DOWN だけが届いた形は
    /// ランチャーが長押しと読んだ(Pixel 3a の tapAppIcon。捨てられた時刻はどれもホームのキーの 0.49〜0.5 秒後)。
    /// 起点はキーを送るコマンドが戻った時刻(端末がキーを作った時刻より後 = 待ちが足りなくならない側)。整定待ちの間に過ぎていれば待たない
    static let appSwitchTimeout: Duration = .milliseconds(500)

    static func appSwitchWaitRemaining(elapsed: Duration) -> Duration {
        elapsed >= appSwitchTimeout ? .zero : appSwitchTimeout - elapsed
    }

    private func waitOutAppSwitch(since sentAt: ContinuousClock.Instant) async {
        let remaining = Self.appSwitchWaitRemaining(elapsed: ContinuousClock.now - sentAt)
        guard remaining > .zero else { return }
        try? await Task.sleep(for: remaining)
    }

    /// ホーム画面に戻る。**gRPC の名前付きキー("GoHome" 等)は使わない** — 成功を返すのに
    /// キーが届かない無音 no-op(emulator 36.5.10 / API 36 の2台で確認。
    /// GoHome も AppSwitch も前面が変わらず、adb keyevent なら戻る。送出中の getevent は1イベントも
    /// 受けず、guest の入力デバイスは gpio-keys と multi-touch だけ = キーの載る先が無い。
    /// gpio-keys に載る KEY_POWER/KEY_SLEEP も版によって届かない。DS-16.3)。
    /// adb keyevent 直行。
    public func home() async throws {
        beginAction()
        try await sendKeyevent("KEYCODE_HOME", what: "going to the home screen")
        let sentAt = ContinuousClock.now
        // keyevent は遷移完了を待たないため、直後の snapshot 用の整定待ち(openAppSwitcher と同様)
        await settleViaBridge()
        await waitOutAppSwitch(since: sentAt)
    }

    /// 前の画面へ戻る。**gRPC "GoBack" は使わない** — 成功を返すのにキーが届かない
    /// (実機で確認。KEY_WAKEUP 不発と同型の無音 no-op。機序は home())。adb keyevent 直行。
    public func back() async throws {
        beginAction()
        try await sendKeyevent("KEYCODE_BACK", what: "going back")
        // keyevent は遷移完了を待たないため、直後の snapshot 用の整定待ち(home() と同様)
        await settleViaBridge()
    }
}
