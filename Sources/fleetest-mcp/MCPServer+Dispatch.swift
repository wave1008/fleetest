// MCPServer+Dispatch.swift
// ツールの入口(call/dispatch)と共有ヘルパー。各ツールの実装は MCPServer+{Session,Screen,Gestures}Tools.swift 等、
// 本体は MCPServer.swift(instance 状態はそちらに置く)

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    /// `tap(ref:)` の直後、pressEnter を撃つ前に**その欄へフォーカスが立つまで**待つ。
    ///
    /// **フォーカスを報告しないフレームワークで待ち続けない**のが要点: Compose iOS の a11y 要素は
    /// UIResponder ではないので in-app ブリッジは focused を一度も返さない(InAppSnapshot の
    /// makeInfo)。そこで「木の中に focused=true の要素が1つも無い」= 報告しない経路と読み、
    /// 即座に諦める。誰かが focused を名乗っているのに対象でないときだけが**本当の待ち**
    /// (= 前の欄にフォーカスが残っている状態)。
    func awaitFocus(ref: Int, driver: AppDriver, args: [String: Any]) async -> String {
        guard let target = resolveSessionRef(ref, args: args)?.element else { return "" }
        let deadline = Date().addingTimeInterval(Self.focusWaitSeconds)
        while true {
            // **生読み**: この polling read は tap の後に走り、この直後 ft_type は
            // pressEnter → snapshotAfterBody を呼ぶ。freshSnapshot(adoptSnapshot 経由)だと
            // lastSnapshots[key] を tap 後の状態で上書きし、settle-lite の基準が
            // pressEnter 前の状態にずれる(typedIntoNote と同じ理由)
            guard let fresh = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass)
            else { return "" }
            // 引き直せない対象は「焦点が無い」(nil にしない = nil は対象を指定しない意味で、別の欄の焦点を reached と読む)
            let targetIsFocused: Bool = {
                guard case .found(let found, _) = RefGuard.relocate(target, in: fresh.elements, screen: fresh.screen) else { return false }
                return found.focused == true
            }()
            switch FocusWait.verdict(targetIsFocused: targetIsFocused, in: fresh) {
            case .reached: return ""
            // 誰も focused を名乗らずキーボードも無い = 報告しない経路。待っても永遠に立たない(DSL は待つ = 倒し方は呼び手ごと)
            case .unreported: return ""
            case .elsewhere: break
            }
            guard Date() < deadline else {
                return " (warning: \(RefGuard.describe(target)) never took focus within"
                    + " \(Self.focusWaitSeconds)s — the Enter/IME action may have gone to"
                    + " whichever field still had it)"
            }
            try? await Task.sleep(for: .seconds(Self.focusPollSeconds))
        }
    }

    /// ref を撃つ直前に照合したうえで**要素そのもの**を返す(ft_double_tap / ft_pinch / ft_drag
    /// fromRef 用。いずれも ref ではなく座標・identifier で撃つため要素が要る)。
    ///
    /// **isStale の警告は呼び手に返していない**(座標系のジェスチャは verifiedRef ほど頻繁に
    /// 古い ref を渡される想定がなく、対象が消えていれば下の `.gone` が捕まえる)。
    /// **ラベル変化だけは note で返す** —— これは double_tap/drag/pinch が
    /// 再ターゲットした要素へ実際に操作を撃つ経路なので、verifiedRef と同じ危険がある
    /// (RefGuard.labelChangeNote 参照。.found のときだけ = verifiedRef と条件を揃える)
    func verifiedElement(_ ref: Int, driver: AppDriver,
                                 args: [String: Any]) async throws -> (element: ElementInfo, note: String) {
        let resolved = resolveSessionRef(ref, args: args)
        // stderr のみ・応答には何も足さない。警告を付けるかは実運用の頻度を見て決める
        // (依頼側と合意した観測)
        if resolved?.isStale == true {
            Self.logStderr("verifiedElement: stale ref [\(ref)] passed to a"
                + " double_tap/pinch/drag path — no warning is attached here; counting"
                + " occurrences to decide whether to add one")
        }
        // **fresh を撮る前に世代の有無を固定する**: freshSnapshot は内部で adoptSnapshot を通し、
        // 世代が無ければその場で最初の世代を作ってしまう。後から見ると常に「世代あり」に見えて
        // 「そもそも撮っていない」と「見つからない」を区別できなくなる
        let hadGenerations = !(refGenerations[Self.sessionKey(args)]?.isEmpty ?? true)
        let takenFrom = generationSnapshot(containing: ref, args: args)
        let fresh = try await freshSnapshot(driver, args: args)
        // **ref の出自がアプリを跨いでいないか**(verifiedRef と同じガード。理由はあちらの doc)
        if resolved != nil, let message = await refFromAnotherAppRefusal(
            ref: ref, takenFrom: takenFrom, fresh: fresh, driver: driver, args: args) { throw MCPError(message) }
        // **アラートの前面では断る**(`verifiedRef` と同じ門。ここを通る double_tap / drag / pinch だけが
        // 門の外に居て、XCTest が「許可しない」を押して done と返していた —— 実機 SE3 で実測)
        let key = Self.sessionKey(args)
        var gateNote = ""
        if launchedBundleIDs[key] != "com.apple.springboard",
           let described = resolved?.element ?? fresh.elements.first(where: { $0.ref == ref }) {
            switch await Self.systemAlertGate(described, driver: driver, bridge: bridges[key]) {
            case .refuse(let refusal): throw MCPError(refusal)
            case .proceed(let note): gateNote = note
            }
        }
        SlowCallWatchdog.mark(Self.performingActionPhase)   // verifiedRef と同じ(操作の時間を確認の段に積まない)
        guard let target = resolved?.element else {
            // 世代が無かった(ft_snapshot を挟まずに撃たれた)= 撮ったばかりの木から素直に引く。
            // 世代があったのに見つからない(= 直近5世代のどれにも無い番号)なら unknown ref
            guard !hadGenerations else {
                throw MCPError("unknown ref [\(ref)] — it is not from any recent snapshot"
                    + " (refs are per-snapshot; the last 5 snapshots were checked)."
                    + " Take a fresh ft_snapshot")
            }
            guard let element = fresh.elements.first(where: { $0.ref == ref }) else {
                throw MCPError("unknown ref [\(ref)]. Take an ft_snapshot first")
            }
            return (element, gateNote)
        }
        let outcome = RefGuard.relocate(target, in: fresh.elements, screen: fresh.screen)
        let retarget = try Self.retargetNote(
            outcome, ref: ref, target: target, fresh: fresh.elements, taken: takenFrom?.elements ?? [],
            ownActionSince: (sessionActionCounts[key] ?? 0) > (generationActionCount(containing: ref, args: args) ?? 0),
            selector: Self.counterpartSelector(fresh))
        switch outcome {
        case .gone:
            throw MCPError(RefGuard.goneMessage(ref: ref, target: target,
                                                truncatedCount: fresh.truncatedCount,
                                                keyboardShown: KeyboardWait.isShown(fresh),
                                                inAppAlert: Self.frontInAppAlertWithButtons(fresh),
                                                currentCounterpart: Self.counterpartClause(for: target, in: fresh)))
        case .ghost(let found):
            // ft_tap / ft_long_press(verifiedRef の .ghost)と同じ警告。撃つが、何に当たりうるかを言う
            return (found, gateNote + retarget
                + RefGuard.ghostWarning(found: found, in: fresh.elements, screen: fresh.screen,
                                        naming: await refOccluderNaming(fresh, driver: driver, args: args, askingFor: found)))
        case .found(let found, _):
            return (found, gateNote + retarget)
        }
    }

    /// driver(_:) が使うキャッシュキーと同じ引き当て(ブリッジ種別の記録先)。**93 箇所から
    /// 呼ばれる non-throwing 関数**なので型ゲートは `try?` で通す(誤った型は nil = そのまま
    /// port なしのキーに畳む)——実際の接続は `portArgument`/`portForIOS`(throws)が別途
    /// 検査するので、ここが緩くても「文字列を渡したのに繋がってしまう」ことにはならない
    static func sessionKey(_ args: [String: Any]) -> String {
        if let profileName = args["profile"] as? String {
            return driverCacheKey(profile: profileName, project: args["project"] as? String,
                                  platform: args["platform"] as? String)
        }
        return driverCacheKey(platform: platformName(args), port: try? Self.intArgument(args, "port"),
                              serial: args["serial"] as? String)
    }

    /// 引数から見た宛先プラットフォーム。**既定は iOS**(FLEETEST_PLATFORM で上書き)
    static func platformName(_ args: [String: Any]) -> String {
        if let explicit = args["platform"] as? String { return explicit }
        // **宛先そのものが platform を名乗っている**(実機で踏んだ):
        // `serial` は Android のもの・`udid`/`port` は iOS のものなので、platform を省いた
        // `{"serial": "emulator-5554"}` が既定の "ios" に落ちて**黙って iOS の画面を返していた**
        // (エラーにもならず、返ってくる木が別プラットフォームというだけ)。記憶の適用
        // (foldInRememberedDevice)は既にこの推論をしているのに、**ドライバ選択だけが
        // していなかった** —— 判定はここ1箇所に寄せて両者を必ず揃える。
        // 述語は明示ターゲットの唯一の定義元(argsGaveIOSTarget/argsGaveAndroidTarget)
        if argsGaveAndroidTarget(args) { return "android" }
        if argsGaveIOSTarget(args) { return "ios" }
        // **profile だけの呼び出しはプロファイルのデバイスで決める**: driver() は resolveProfileTarget で
        // Android のデバイスに解決するのに、ここが既定の iOS を返すと ft_list_apps が simctl へ落ち、
        // ft_rotate / ft_logs / verifiedRef が iOS 側の記録・言い回しになる。読めなければ既定へ
        // (driver() 側が改めて明確なエラーを出す)。**ドライバが手元にある呼び手は
        // `driver is AndroidDriver` を優先する**(ft_snapshot と同じ。ファイルを読み直さない)
        if let profile = args["profile"] as? String,
           let platform = profilePlatform(profile: profile, project: args["project"] as? String) {
            return platform
        }
        return ProcessInfo.processInfo.environment["FLEETEST_PLATFORM"] ?? "ios"
    }

    /// 実行プロファイルの**最初のデバイス**の platform。resolveProfileTarget が使う
    /// `resolved.devices.first?.platform` と同じ順序(ProfileResolver.runDeviceMachines は resolve()
    /// と同じ devices の記述順で enabled のデバイスを返す)を、アプリ解決・provision 抜きで読む。
    /// プロジェクト/プロファイルが読めなければ nil
    static func profilePlatform(profile: String, project projectName: String?) -> String? {
        guard let project = try? ScenarioHost.project(named: projectName) else { return nil }
        return ProfileResolver.runDeviceMachines(project: project, runProfileName: profile)
            .first?.platform
    }

    /// ft_logs の bundleId 既定。ログはブリッジを通らないので sessionKey が launch 時と
    /// 揃わない(profile で起動し serial 直指定で読む等)。覚えている起動が1つだけならそれを使う。
    /// **別の台を名指しして起動した記録は借りない**(`borrowableLaunchedBundleID`)
    func lastLaunchedBundleID(_ args: [String: Any]) -> String? {
        if let exact = launchedBundleIDs[Self.sessionKey(args)] { return exact }
        var launched: [String: String] = [:]
        for (key, session) in sessions { if let bundleID = session.launchedBundleID { launched[key] = bundleID } }
        return Self.borrowableLaunchedBundleID(launched: launched, platform: Self.platformName(args))
    }

    /// 呼び手の宛先に一致するセッションが無いときに借りてよい起動先。**借りてよいのは、同じ OS で、台を名指ししていない
    /// セッション(profile 鍵・port も serial も無い direct 鍵)の記録が1種類だけのとき**。
    /// serial / port を名指しして起動した記録は別の台のものかもしれず、借りると別の台のログを「そのアプリのもの」として読む
    /// (direct 鍵の形は `driverCacheKey(platform:port:serial:)` = `direct:<platform>:<port or 0>:<serial>`。変えたらここも直す)
    static func borrowableLaunchedBundleID(launched: [String: String], platform: String) -> String? {
        let candidates = launched.filter { key, _ in
            if key.hasPrefix("direct:") {
                let parts = key.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
                return parts.count == 4 && parts[1] == platform && parts[2] == "0" && parts[3].isEmpty
            }
            if key.hasPrefix("profile:") {
                let keyPlatform = key.split(separator: ":", omittingEmptySubsequences: false).last.map(String.init) ?? ""
                return keyPlatform.isEmpty || keyPlatform == platform
            }
            return false
        }
        let known = Set(candidates.values)
        return known.count == 1 ? known.first : nil
    }

    /// drivers キャッシュのキー生成。profile / project / port / serial の違いを別ドライバとして扱う
    static func driverCacheKey(profile: String, project: String?, platform: String?) -> String {
        "profile:\(project ?? ""):\(profile):\(platform ?? "")"
    }

    static func driverCacheKey(platform: String, port: Int?, serial: String?) -> String {
        "direct:\(platform):\(port ?? 0):\(serial ?? "")"
    }

    enum ResolvedDriverTarget {
        case ios(ProvisionedIOSDevice, iosApp: ResolvedAppTarget?)
        case android(serial: String, deviceName: String)
    }

    /// `platformArg` が無いときにどの OS の台へ繋ぐか。**呼び手が選ぶ(既定値を置かない)**
    enum PlatformFallback {
        /// platform を宣言していないシナリオ = `ResolvedProfile.undeclaredScenarioPlatform`(run / api run と同じ OS で走らせる)
        case undeclaredScenario
        /// 直接操作 = プロファイルの先頭のデバイス(`platformName` の `profilePlatform` と同じ。食い違うと記録・言い回しが別の OS になる)
        case firstDevice
    }

    static func fallbackPlatform(_ fallback: PlatformFallback, resolved: ResolvedProfile) -> String {
        switch fallback {
        case .undeclaredScenario: return resolved.undeclaredScenarioPlatform
        case .firstDevice: return resolved.devices.first?.platform ?? "ios"
        }
    }

    /// 手元に `platform` の台が1台も無く、別の機械にはあるときの断り(起こす前に返す)。無ければ nil。
    /// **`deviceName` が指定され、それが別の機械の台に一致するなら、手元に同じ OS の台があっても断る**(名指しされた台は手元にない)。
    /// 指定が手元の台に一致する・どこにも一致しないときは従来どおり(後者は呼び手が「台が無い」と言う)
    static func noLocalDeviceRefusal(profile: String, platform: String,
                                     local: [ResolvedDevice], elsewhere: [ResolvedDevice],
                                     deviceName: String? = nil) -> String? {
        var away = elsewhere.filter { $0.platform == platform }
        if let deviceName {
            guard !local.contains(where: { $0.platform == platform && $0.name == deviceName }) else { return nil }
            away = away.filter { $0.name == deviceName }
        } else {
            guard !local.contains(where: { $0.platform == platform }) else { return nil }
        }
        guard !away.isEmpty else { return nil }
        let machines = Set(away.map { MachineDispatch.normalize($0.spec.machine) ?? "local" }).sorted()
        return "profile \(profile) has no \(platform) device on this machine; its \(platform) device(s) "
            + away.map(\.name).joined(separator: ", ") + " live on \(machines.joined(separator: ", "))"
            + " and cannot be operated from here — use `fleetest run --runner <machine>` to run them there"
    }

    /// profile からデバイスを解決する(ft_run_scenario と直接操作系で共通)。iOS は
    /// BridgeProvisioner.provision を伴うため、初回コールドスタートは分単位かかりうる
    func resolveProfileTarget(
        project: TestProject, profileName: String, platformArg: String?, fallback: PlatformFallback,
        deviceName: String? = nil, mode: String?,
        inAppBoostGate: ((_ bundleID: String?) async -> Bool)? = nil, prologue: inout [String]
    ) async throws -> (platform: String, resolved: ResolvedProfile, target: ResolvedDriverTarget) {
        let resolved = try ProfileResolver.resolve(project: project, runName: profileName)
        prologue.append(contentsOf: resolved.warnings.map { "⚠️ \($0)" })
        // CLI の profile 経路(ProfileRunner/ApiRunCommand)と同じ1箇所(FTCore.RunEnvironment)を
        // 通す —— Play Protect のキルスイッチだけでなく iosPreActionPing/
        // enableAnimations も同時に注入する
        RunEnvironment.apply(resolved)
        // **ブリッジ準備より前に appPath の原本を apps/ へ運ぶ**(ProfileRunner/ApiRunCommand と同じ)。
        // resolved.apps[].appPath は常にステージ先を指すので、運ばずに provision へ渡すと
        // autoInstall が存在しないパスを simctl install して落ちる
        let staged = try WorkspaceAppStaging.stageWorkspaceApps(resolved)
        if !staged.isEmpty {
            prologue.append("→ Staged app package(s) into the workspace: " + staged.joined(separator: ", "))
        }
        let platform = platformArg ?? Self.fallbackPlatform(fallback, resolved: resolved)
        // 手元の台だけが候補(DSL の `filteringDevices` と同じ判定 = `splitByMachine`)。別の機械の台は起こせない
        let (localDevices, elsewhereDevices) = resolved.splitByMachine()
        if let refusal = Self.noLocalDeviceRefusal(
            profile: profileName, platform: platform, local: localDevices, elsewhere: elsewhereDevices,
            deviceName: deviceName) {
            throw MCPError(refusal)
        }
        guard let device = localDevices.first(where: { $0.platform == platform && (deviceName == nil || $0.name == deviceName) }) else {
            throw MCPError("profile \(profileName) has no \(platform) device")
        }
        // 2台以上あるのに先頭を使うことを黙らない(回帰の使っている1台目へ黙って向く)。他の台は serial / udid で指せる
        let sameOS = localDevices.filter { $0.platform == platform }
        if sameOS.count > 1, deviceName == nil {
            prologue.append("⚠️ profile \(profileName) has \(sameOS.count) \(platform) devices; using the first (\(device.name))."
                + " To drive another one, drop profile and pass \(platform == "ios" ? "udid" : "serial")"
                + " (ft_list_devices lists them; profile cannot be combined with it): "
                + sameOS.dropFirst().map(\.name).joined(separator: ", "))
        }
        if platform == "ios" {
            // ブリッジ資産(InAppBridge/・Runner/)を持つ**ツール本体**のルート。受け手パッケージの
            // ルート(root(of:))を渡してはいけない — 外部パッケージ構成では別ディレクトリで、
            // InAppBridge/build.sh が無く provision が必ず落ちる(.fleetest の状態も CLI と食い違う)
            let provisioner = BridgeProvisioner(repoRoot: try RepoRoot.find())
            // bundleID/preinstallAppPath は in-app ブリッジのコールドスタートに必須。
            // 稼働中ブリッジ再利用時は使われないため、欠落しても露見しにくい(実際に欠落バグが起きた)
            let iosApp = resolved.apps["ios"]
            // provision の進捗クロージャは @escaping のため inout の prologue を直接キャプチャできない
            var provisionLog: [String] = []
            // **モードは呼び手が決める**(直接操作は ft_launch の iosMode・ft_run_scenario はプロファイル自身のモード)。実機などで inapp-boost を組めなければ供給側が xcuitest へ縮退する
            var spec = device.spec
            // **実機は常に xcuitest で供給する**(MCP の inapp-boost は Simulator だけ。供給に任せると実機へ注入する)。
            // `inAppBoostGate` = プロファイルのアプリを起動する ft_launch(resume でない)以外は起動し直さないので、in-app が答えているときだけ inapp-boost で供給する
            // (答えない in-app を供給が見ると、注入して起動し直す)。false を返したら xcuitest で供給する
            // mode が nil = プロファイル自身のモード(ft_run_scenario。`scenarioIOSMode`)
            let requestedMode = mode ?? Self.scenarioIOSMode(device: device)
            var gateAllows: Bool?
            if requestedMode == IOSMode.inappBoost, !device.spec.isPhysical, let inAppBoostGate {
                gateAllows = await inAppBoostGate(iosApp?.bundleID)
            }
            let suppliedMode = Self.profileSuppliedMode(requested: requestedMode, isPhysical: device.spec.isPhysical, gateAllowsInApp: gateAllows)
            spec.mode = suppliedMode
            let provisioned = try await provisioner.provision(
                devices: [(device.name, spec)],
                bundleID: iosApp?.bundleID,
                preinstallAppPath: iosApp?.autoInstall == true ? iosApp?.appPath : nil) { provisionLog.append($0) }
            prologue.append(contentsOf: provisionLog)
            return (platform, resolved, .ios(provisioned[0], iosApp: iosApp))
        } else {
            // **起動していない AVD は run と同じ手順で起こしてから解決する**(iOS は provision が
            // シミュレータを起こすのに、Android の MCP だけ起こさず avdNotRunning で止まっていた ——
            // `profile setup --auto-device` が選んだ未起動の AVD で ft_* が最初から使えなかった)。
            // 手順は ProfileRunner/ApiRunCommand と同じ AndroidLaneRecovery(再試行・locale 適用込み)
            if let running = try? AndroidDeviceCatalog.runningAVDs() {
                let laneTargets = AndroidLaneRecovery.plan(devices: [device],
                                                           runningAVDIDs: Set(running.values))
                if !laneTargets.isEmpty {
                    let bootLog = LockedLines()
                    let outcome = await AndroidLaneRecovery.bootMissingDevices(
                        devices: laneTargets.map(\.device), locale: resolved.locale,
                        supplyStage: nil) { bootLog.append($0) }
                    await ProfileWorkerFactory.awaitDurableAndroidBridges(
                        devices: laneTargets.map(\.device)
                            .filter { outcome.booted.contains($0.name) }) { bootLog.append($0) }
                    prologue.append(contentsOf: bootLog.lines)
                }
            }
            let serial = try AndroidDeviceCatalog.resolveSerial(spec: device.spec)
            return (platform, resolved, .android(serial: serial, deviceName: device.name))
        }
    }

    /// `@Sendable` の進捗クロージャから prologue へ行を集める入れ物(復活の処理のログ用)
    final class LockedLines: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String] = []
        func append(_ line: String) { lock.lock(); storage.append(line); lock.unlock() }
        var lines: [String] { lock.lock(); defer { lock.unlock() }; return storage }
    }

    // MARK: - ツール実装

    /// ツール引数の数値を丸ごと `ArgumentBounds` に掛ける(`call` の入口の1箇所)。
    /// 表に無い鍵・`.unbounded` の鍵は素通し。**型違いはここでは断らない** ——
    /// 型は隣の `checkDeclaredArgumentTypes` が(`call` の入口で先に)断る
    static func checkArgumentBounds(_ args: [String: Any]) throws {
        for (key, value) in args {
            let numeric: Double?
            switch value {
            case let intValue as Int: numeric = Double(intValue)
            case let doubleValue as Double: numeric = doubleValue
            default: numeric = nil
            }
            guard let numeric, let violation = ArgumentBounds.violation(key, numeric) else { continue }
            throw MCPError(violation)
        }
    }

    /// スキーマの `type`(integer/number/string/boolean)と値の型の食い違いを入口で全数断る
    /// (`checkArgumentBounds` の隣)。`intArgument` 等の型検査は**読まれた回にしか効かない** ——
    /// 条件付きでしか読まれない引数(`waitSeconds` 等)は、読まれない回に型違いが黙って通る。
    /// 文言は `numericArgumentTypeError` 等と同じ関数を呼ぶ(2つの文言を作らない)。array/object 型
    /// (fingers/drop/scenes)は対象外 = 各ツールが `intArrayArgument` 等で検査する
    static func checkDeclaredArgumentTypes(tool: String, args: [String: Any]) throws {
        let ownMessage = argumentsWithTheirOwnTypeMessage[tool] ?? []
        guard let definition = toolDefinitions.first(where: { $0["name"] as? String == tool }),
              let schema = definition["inputSchema"] as? [String: Any],
              let properties = schema["properties"] as? [String: Any] else { return }
        for (key, value) in args {
            guard !ownMessage.contains(key), let prop = properties[key] as? [String: Any] else { continue }
            let declaredTypes: [String]
            if let single = prop["type"] as? String { declaredTypes = [single] }
            else if let multiple = prop["type"] as? [String] { declaredTypes = multiple }
            else { continue }
            guard !declaredTypes.contains("array"), !declaredTypes.contains("object") else { continue }
            guard !declaredTypes.contains(where: { matchesDeclaredType($0, value: value) }) else { continue }
            throw MCPError(declaredTypeMismatchMessage(key: key, raw: value, declaredTypes: declaredTypes))
        }
    }

    /// スキーマの `required` の欄が無ければ入口で断る(純粋。`enumValueRefusal` と同じく宛先の解決より前 =
    /// 欠けた呼び出しがブリッジの起動を払ってからツールの中で断っていた)。空文字・型違いは各ツールと型の検査が見る
    static func requiredArgumentRefusal(tool: String, args: [String: Any]) -> String? {
        guard let definition = toolDefinitions.first(where: { $0["name"] as? String == tool }),
              let schema = definition["inputSchema"] as? [String: Any],
              let required = schema["required"] as? [String] else { return nil }
        guard let missing = required.first(where: { args[$0] == nil }) else { return nil }
        return requiredArgumentUsage[tool]?[missing] ?? "\(missing) is required"
    }

    /// 欠けたときに使い方を添える欄(ツールの中の同じ throw と文言を共有する)
    static let requiredArgumentUsage: [String: [String: String]] = [
        "ft_batch": ["steps": batchStepsUsage],
        "ft_gesture": ["fingers": gestureFingersRequiredMessage],
        "ft_scroll_to": ["selector": scrollToSelectorRequiredMessage],
        "ft_launch": ["bundleId": launchBundleIDRequiredMessage],
    ]

    /// bundleId はプロファイルから読まない(`ft_launch` は常に明示)。アプリのプロファイルの置き場を名指す
    static let launchBundleIDRequiredMessage = "bundleId is required — ft_launch does not read it from the profile; take it from the"
        + " app profile (ios.bundleId for iOS, android.app for Android) or ft_list_apps"

    static let scrollToSelectorRequiredMessage = "selector is required (same syntax as the DSL: #id, a label, .type, a||b)"

    /// スキーマに `enum` を宣言した文字列の欄は、値が候補の外なら入口で断る(純粋。型の検査の後に呼ぶ)。
    /// 各ツールの中の検査は宛先の解決(`foldingUDIDIntoPort` = 居なければブリッジを起動する)より後なので、
    /// ft_fold の state の打ち間違いがブリッジの起動に 73 秒払ってから断られていた。大文字の "Android" 等も
    /// ここで断る(platformName は "android" との完全一致なので、通すと黙って iOS に落ちる)
    static func enumValueRefusal(tool: String, args: [String: Any]) -> String? {
        guard let definition = toolDefinitions.first(where: { $0["name"] as? String == tool }),
              let schema = definition["inputSchema"] as? [String: Any],
              let properties = schema["properties"] as? [String: Any] else { return nil }
        for key in args.keys.sorted() {
            guard let value = args[key] as? String,
                  let allowed = (properties[key] as? [String: Any])?["enum"] as? [String],
                  !allowed.contains(value) else { continue }
            if let empty = ArgumentBounds.emptyViolation(key, value) { return empty }
            // DSL・ft_batch の書き方(`.down`)をそのまま渡した形: 受け入れずに外し方を言う(緩めると DSL と割れる = DR-3)
            let dropDot = value.hasPrefix(".") && allowed.contains(String(value.dropFirst()))
                ? "; write \(String(value.dropFirst())) without the leading \".\" (\(value) is how scenarios and ft_batch spell it)" : ""
            return "\(key) must be one of \(allowed.joined(separator: ", ")) (got \(value.debugDescription))"
                + dropDot + " — nothing was sent"
        }
        return nil
    }

    /// 宣言した欄の文字列(配列の要素も)に NUL があれば断る(純粋)。URL・プロジェクト名・シナリオ名は外部コマンドの引数へ流れ、
    /// `Process` は NUL を ObjC 例外で abort させる = MCP サーバごと落ちる(`Shell.runRaw` も断るが、`Process` を直に起こす経路がある)
    static func nulCharacterRefusal(tool: String, args: [String: Any]) -> String? {
        guard let definition = toolDefinitions.first(where: { $0["name"] as? String == tool }),
              let schema = definition["inputSchema"] as? [String: Any],
              let properties = schema["properties"] as? [String: Any] else { return nil }
        func hasNUL(_ value: Any) -> Bool {
            if let text = value as? String { return text.contains("\u{0}") }
            if let list = value as? [Any] { return list.contains(where: hasNUL) }
            if let object = value as? [String: Any] { return object.values.contains(where: hasNUL) }
            return false
        }
        guard let key = args.keys.sorted().first(where: { properties[$0] != nil && hasNUL(args[$0]!) }) else { return nil }
        return ArgumentBounds.nulViolation(key, "\u{0}")
    }

    /// 型違いに**専用の文言**(直し方つき)を持つ引数。入口の汎用の文で先に断ると、その案内が消える
    static let argumentsWithTheirOwnTypeMessage: [String: Set<String>] = [
        "ft_batch": ["steps"],  // 配列形は「; で繋いだ1本の文字列へ」と書き換え方を返す
    ]

    /// スキーマの `type` 1個ぶんの判定。**JSON の boolean は NSNumber(内部は CFBoolean)で来る**
    /// ので `as? Int`/`as? Bool` はどちらの向きにも取り違える(true が 1 として通る・逆に 1 が
    /// true と読める) —— `isJSONBoolean`(CFGetTypeID。`FTCore.EventLogFormat.describe` と同じ手)で
    /// 先に弾いてから数値/文字列判定に掛ける
    private static func matchesDeclaredType(_ type: String, value: Any) -> Bool {
        switch type {
        case "boolean": return isJSONBoolean(value)
        case "integer": return !isJSONBoolean(value) && value is Int
        case "number": return !isJSONBoolean(value) && (value is Int || value is Double)
        case "string": return value is String
        default: return true // 未知の宣言(将来の type)は素通し —— ここはスキーマ検査であって型の発明ではない
        }
    }

    /// **`private` ではない**: `describeArgumentValue` も同じ判別を使う
    static func isJSONBoolean(_ value: Any) -> Bool { ArgumentBounds.isJSONBoolean(value) }

    /// 単独型は `numericArgumentTypeError`/`stringArgumentTypeError`/`booleanArgumentTypeError`
    /// をそのまま呼ぶ(2つの文言を作らない)。複数型宣言(`scrollFrame` の `["string","integer"]` 等)
    /// だけ、候補を "or" で繋いだ文を組む
    private static func declaredTypeMismatchMessage(key: String, raw: Any, declaredTypes: [String]) -> String {
        if declaredTypes.count == 1 {
            switch declaredTypes[0] {
            case "integer": return numericArgumentTypeError(key: key, raw: raw, expected: "an integer")
            case "number": return numericArgumentTypeError(key: key, raw: raw, expected: "a number")
            case "string": return stringArgumentTypeError(key: key, raw: raw)
            case "boolean": return booleanArgumentTypeError(key: key, raw: raw)
            default: break
            }
        }
        let phrase = declaredTypes.map(declaredTypePhrase).joined(separator: " or ")
        return "\(key) must be \(phrase) (got \(describeArgumentValue(raw)))"
    }

    private static func declaredTypePhrase(_ type: String) -> String {
        switch type {
        case "integer": return "an integer"
        case "number": return "a number"
        case "string": return "a string"
        case "boolean": return "a boolean"
        default: return type
        }
    }

    /// スキーマに無い引数名を、成功・失敗どちらの応答にも1行で警告する(**断らない** = 警告から)。
    /// 黙って無視すると、打ち間違い(holdSecond / scrollframe)が既定値のまま実行される。
    /// `_` 始まりの鍵は対象外。宛先の引数を宣言していないツールへ渡した宛先も同じ扱い
    /// そのツールのスキーマが宣言した欄だけを残す(入口の値域検査用。スキーマが引けなければそのまま返す)
    /// 改名した引数(ツール → 旧名 → 断る文)。**旧名は黙って既定値に落とさない**: ft_long_press の `duration` が
    /// 1.0 秒の長押しに化けると沈黙した誤りになる。宣言していない欄は本体に届かないので、ここ(入口)で断る
    static let renamedArguments: [String: [String: String]] = [
        "ft_long_press": ["duration": "duration was renamed to holdSeconds (same vocabulary as the"
            + " DSL's tap(holdSeconds:)) — pass holdSeconds instead"],
    ]

    static func renamedArgumentRefusal(tool: String, args: [String: Any]) -> String? {
        renamedArguments[tool]?.first { args[$0.key] != nil }?.value
    }

    static func declaredArgumentsOnly(tool: String, args: [String: Any]) -> [String: Any] {
        guard let definition = toolDefinitions.first(where: { $0["name"] as? String == tool }),
              let schema = definition["inputSchema"] as? [String: Any],
              let properties = schema["properties"] as? [String: Any] else { return args }
        return args.filter { properties[$0.key] != nil }
    }

    /// **`waitSeconds` だけを渡した呼び出しは黙って無視されていた**。`waitFor` / `waitForChange` を宣言するツールでは
    /// `waitSeconds` はその待ちの上限でしかなく(`ft_fold` のように単独で使うツールは `waitFor` を宣言しない)、
    /// DSL の操作の `waitSeconds:`(対象が出るまで探す再試行の上限)と同じ名前なので「出るまで待って撃つ」と読まれる。
    /// 断らない(操作は既に撃てる形で、断ると二度撃ちを誘う)・注記するだけ
    static func ignoredWaitSecondsNote(tool: String, args: [String: Any]) -> String {
        guard args["waitSeconds"] != nil, args["waitFor"] == nil,
              let definition = toolDefinitions.first(where: { $0["name"] as? String == tool }),
              let schema = definition["inputSchema"] as? [String: Any],
              let properties = schema["properties"] as? [String: Any],
              properties["waitFor"] != nil || properties["waitForChange"] != nil else { return "" }
        // 宣言していない waitForChange(ft_launch)は落ちるので、渡されていても待ちは無い
        let takesWaitForChange = properties["waitForChange"] != nil
        if takesWaitForChange, args["waitForChange"] as? Bool == true { return "" }
        // **ft_open_url は snapshotAfter で待ちを省くと自分で waitForChange を立てる**(配送後の着地を待つ =
        // MCPServer+SessionTools.swift の wantsLandingWait)。その形の waitSeconds は使われるので言わない
        if tool == "ft_open_url", args["snapshotAfter"] as? Bool == true, args["waitForChange"] == nil { return "" }
        return "⚠️ waitSeconds was ignored: in \(tool) it only bounds "
            + (takesWaitForChange ? "waitFor / waitForChange, and neither was given." : "waitFor, which was not given.")
            + " It does not wait for the target to appear (in a scenario, an action's waitSeconds: is the"
            + " retry for finding its target, about 0.7 s by default)"
    }

    /// 未知の引数があれば**撃たずに断る**ツール = 端末を動かす・消すツール全部(`toolEffects` が drivesDevice / destructive)。
    /// 他のツールは注記して撃つ(断ると二度撃ちを誘う)が、動かすツールは宛先のつもりの欄(`selector` / `scrollframe` 等)を
    /// 落とすと焦点のある別の欄へ打つ・画面全体を払う・別の要素を押す —— 取り返せない。
    /// 断る前に撃っていない(= 何も送っていない)ので、綴りを直した撃ち直しは二重実行にならない
    static func refusesUnknownArguments(_ tool: String) -> Bool {
        switch toolEffects[tool] {
        case .drivesDevice?, .destructive?: return true
        // 宛先のつもりの欄が落ちると別のデバイスを手放す(何も送らずに断れる)
        case .releasesSession?: return true
        default: return false
        }
    }

    /// 宛先・撃ち方を選ばない「木の読み方」の欄。宣言していないツールへ渡しても落ちて困るのは読み方だけ
    /// (ft_tap に `maxElements` を渡す形は従来どおり注記で通す = `DeclaredArgumentTypeCheckTests`)
    static let viewOnlyArgumentNames: Set<String> = Set(foldingProperties.keys)
        .union(["maxElements", "waitFor", "waitSeconds", "waitForChange", "snapshotAfter"])

    static func unknownArgumentRefusal(tool: String, args: [String: Any]) -> String? {
        guard refusesUnknownArguments(tool) else { return nil }
        let shaping = args.filter { !viewOnlyArgumentNames.contains($0.key) }
        let note = unknownArgumentNote(tool: tool, args: shaping)
        guard !note.isEmpty else { return nil }
        return note.replacingOccurrences(of: "⚠️ ignored unknown argument(s): ", with: "unknown argument(s): ")
            + " — nothing was sent (an argument meant to pick the target or shape the action would be dropped and"
            + " \(tool) would act on whatever it falls back to)"
    }

    static func unknownArgumentNote(tool: String, args: [String: Any]) -> String {
        guard let definition = toolDefinitions.first(where: { $0["name"] as? String == tool }),
              let schema = definition["inputSchema"] as? [String: Any],
              let properties = schema["properties"] as? [String: Any] else { return "" }
        let declared = Set(properties.keys)
        let unknown = args.keys.filter { !$0.hasPrefix("_") && !declared.contains($0) }.sorted()
        guard !unknown.isEmpty else { return "" }
        let described = unknown.map { key -> String in
            closestDeclaredArgumentName(key, candidates: declared)
                .map { "\(key) (did you mean \"\($0)\"?)" } ?? key
        }
        let takes = declared.isEmpty ? "no arguments" : declared.sorted().joined(separator: ", ")
        let reasons = unknown.compactMap { deliberatelyAbsentArguments[tool]?[$0] }
        return "⚠️ ignored unknown argument(s): " + described.joined(separator: ", ")
            + " — \(tool) takes: " + takes
            + reasons.map { ". " + $0 + "." }.joined()
    }

    /// MCP の操作の道具に `scroll` が無い理由(スクロールは ft_scroll_to が持つ。DSL の `scroll:` 引数とは別の口)
    static let scrollArgumentReason = "to reach an element below the fold, ft_scroll_to it first, then act on it;"
        + " in a scenario write the command with scroll: .down as one line, e.g. tap(selector, scroll: .down)"

    /// 他の操作の道具が持つのに、意図して持たない引数と、その理由と代わりの手(「揃っていない」と読まれて試行錯誤させない)。
    /// 宣言側は `afterActionProperties(waitForChange:)`
    static let deliberatelyAbsentArguments: [String: [String: String]] = [
        "ft_tap": ["scroll": scrollArgumentReason],
        "ft_long_press": ["scroll": scrollArgumentReason],
        "ft_double_tap": ["scroll": scrollArgumentReason],
        "ft_type": ["scroll": scrollArgumentReason],
        "ft_swipe": ["direction": "ft_swipe takes the finger's movement as finger (up/down/left/right; finger up scrolls the"
            + " content down) — to read content towards a direction, use ft_scroll_to with direction:"],
        "ft_launch": ["waitForChange": "ft_launch has no waitForChange on purpose: the screen before a launch is no"
            + " baseline (a relaunch often lands on the same screen, so it would just wait out the deadline) —"
            + " pass waitFor with an element only the expected screen has"],
        // 実測(地図の計測): ft_batch に waitForChange を渡して「ignored」と返り、何が代わりか分からなかった
        "ft_batch": ["waitForChange": "ft_batch has no waitForChange on purpose: there is no single \"before\" screen for"
            + " several steps — it always replies with the screen after the last step; to wait for a result that loads"
            + " after it, pass waitFor with an element only that result has"],
        "ft_scroll_to": ["snapshotAfter": alwaysReturnsTreeReason("ft_scroll_to")],
        "ft_rotate": ["snapshotAfter": alwaysReturnsTreeReason("ft_rotate")],
        "ft_fold": ["snapshotAfter": alwaysReturnsTreeReason("ft_fold")],
        "ft_run_status": ["project": runPidOnlyReason("ft_run_status")],
        "ft_stop_run": ["project": runPidOnlyReason("ft_stop_run")],
    ]

    /// 木を常に返す道具の `snapshotAfter`(他の操作の道具と同じ書き方で渡される)
    static func alwaysReturnsTreeReason(_ tool: String) -> String {
        "\(tool) always replies with the resulting tree, so it has no snapshotAfter — interactiveOnly / expandBulk shape that tree"
    }

    /// run を引く道具の `project`(他の ft_* と同じく渡される)。run は ft_start_run が返した pid だけで決まる
    static func runPidOnlyReason(_ tool: String) -> String {
        "\(tool) finds the run by pid alone (the pid ft_start_run returned), whatever project it was started in"
    }

    /// 引数名の言い間違い候補(大文字小文字だけ違う、または編集距離2以下)。距離計算は
    /// `FTCore.SimilarLabels.editDistance`(唯一の定義元)を流用するだけの薄い判定 ——
    /// ラベルの近さ判定(`SimilarLabels.isSimilarText`)は UI ラベル向けの部分文字列規則
    /// (6文字以下限定)を持つので、引数名にはそのまま使わない
    private static func closestDeclaredArgumentName(_ key: String, candidates: Set<String>) -> String? {
        if let caseInsensitive = candidates.first(where: { $0.caseInsensitiveCompare(key) == .orderedSame }) {
            return caseInsensitive
        }
        return candidates.map { ($0, SimilarLabels.editDistance(key.lowercased(), $0.lowercased())) }
            .filter { $0.1 <= 2 }
            .min { $0.1 < $1.1 }?.0
    }

    /// 「対象の指し方」が複数ある引数は、各 case が `if let ref = … else if let x,y = …` の順で
    /// 見るため、両方渡すと後発の枝が黙って捨てられる(実測: `ft_tap {ref:1, x:1, y:1}` →
    /// "tap [1] done." — x/y は一度も読まれない。`ft_drag` は `toX ?? fromX + dx` の形なので
    /// `toX`/`dx` を両方渡すと `dx` が同じ理由で消える)。CLAUDE.md「指定したのに黙って効かない
    /// 形を作らない」。表は tool → 「同じ的を指す鍵グループ」の配列(1ツールに複数の
    /// チェック軸がありうる = ft_drag の from 側と to 側)。**片方だけの指定(x のみ等)は対象外**
    /// (「ref or x/y is required」が別途断る)
    static let exclusiveArgumentGroups: [String: [[[String]]]] = [
        "ft_tap": [[["ref"], ["selector"], ["x", "y"]]],
        "ft_double_tap": [[["ref"], ["selector"], ["x", "y"]]],
        "ft_long_press": [[["ref"], ["selector"], ["x", "y"]]],
        "ft_set_picker_value": [[["ref"], ["selector"]]],
        "ft_set_slider_value": [[["ref"], ["selector"]]],
        // selector は撮り直した木で ref へ畳まれる(withSelectorTarget)。両方渡すと selector が黙って捨てられる
        "ft_type": [[["ref"], ["selector"]]],
        "ft_clear_input": [[["ref"], ["selector"]]],
        "ft_pinch": [[["ref"], ["x", "y"]]],
        // ref が勝ち selector は構文検査だけされて捨てられていた(ftCaptureElement の if let ref … else if selector)
        "ft_capture_element": [[["ref"], ["selector"]]],
        "ft_drag": [
            [["fromRef"], ["fromX", "fromY"]],
            [["toX"], ["dx"]],
            [["toY"], ["dy"]],
        ],
    ]

    /// x / y の両方を省けるが片方だけは意味を成さない道具(`targetExclusivityViolation` が見る)
    static let partialCoordinateTools: Set<String> = ["ft_pinch"]

    /// 違反なら文言、無ければ nil。`checkArgumentBounds` の直後(デバイス/ブリッジに触る前)で呼ぶ
    static func targetExclusivityViolation(tool: String, args: [String: Any]) -> String? {
        // 座標を省ける道具(ft_pinch = 省くと画面中央)は x だけ・y だけを黙って捨てて中央を撃っていた
        if partialCoordinateTools.contains(tool), (args["x"] != nil) != (args["y"] != nil) {
            return "\(tool) takes x and y together (one alone would be ignored): pass both, or neither to act on the middle of the screen"
        }
        guard let checks = exclusiveArgumentGroups[tool] else { return nil }
        for groups in checks {
            let populated = groups.filter { keys in keys.contains { args[$0] != nil } }
            guard populated.count > 1 else { continue }
            // 名指しするのは**実際に併用された組だけ**(ft_tap は3組あり、全部並べると読めない)
            let phrase = populated.map { $0.joined(separator: "/") }.joined(separator: " or ")
            return "\(tool) takes either \(phrase), not both"
        }
        return nil
    }

    /// **呼び出しの番号(`currentCallID`)と見張り(`SlowCallWatchdog`)はここで1回だけ付ける**。本体は `callBody`
    func call(tool: String, args: [String: Any]) async throws -> [[String: Any]] {
        let callID = nextCallID
        nextCallID += 1
        let watchdog = SlowCallWatchdog.start(callID: callID, tool: tool)
        defer { watchdog.finish(); noteScopes[callID] = nil }
        return try await Self.$currentCallID.withValue(callID) { try await Self.$currentTool.withValue(tool) {
            // **全呼び出しの段階の内訳を記録へ残す**(応答に出すのは `elapsedBreakdownSeconds` 以上だけ)。
            // 15 秒未満の差(iOS の ft_launch 6.3 秒 / Android 1.2 秒)の理由を測る材料が無かった
            defer { if rpcTraceEnabled { Self.tracePhases(tool: tool, callID: callID) } }
            return try await callBody(tool: tool, args: args)
        } }
    }

    /// `.fleetest/mcp-rpc.log` へ「phases call#N <tool> <段階> <秒> · …」を1行。`currentCallID` の中で呼ぶ
    static func tracePhases(tool: String, callID: Int) {
        let phases = SlowCallWatchdog.breakdown()
        guard !phases.isEmpty else { return }
        SlowCallWatchdog.traceRPC("phases call#\(callID) \(tool) "
            + phases.map { "\($0.phase) \(elapsedText(milliseconds: $0.seconds * 1000))" }.joined(separator: " · "))
    }

    private func callBody(tool: String, args: [String: Any]) async throws -> [[String: Any]] {
        // **未知のツール名はここで断る**(デバイスを触るより前)。この後の
        // foldingUDIDIntoPort は udid → port の解決にブリッジ走査を撃つので、ここで弾かないと
        // 「打ち間違えたツール名」が「ブリッジが無い」という誤った診断になる
        // (実測: 存在しない udid + 打ち間違えたツール名 → "no running bridge is on udid …")。
        // dispatch(tool:args:) の default: にある同じ throw は二重の備えとして残す
        guard Self.toolDefinitions.contains(where: { $0["name"] as? String == tool }) else {
            throw MCPError("unknown tool: \(tool)")
        }
        // JSON null の欄は「省略」に畳む(droppingNullArguments 参照)。foldingUDIDIntoPort より前
        let cleaned = Self.droppingNullArguments(args)
        // 投げるより前に確定させ、成功(decorated)・失敗(下の catch)の両方へ同じ注記を乗せる
        // **改名した引数は、宣言していない欄を落とす前に断る**(落とした後では本体に届かない)
        if let refusal = Self.renamedArgumentRefusal(tool: tool, args: cleaned) { throw MCPError(refusal) }
        // **iosMode は ft_launch だけ**(読むだけのツールも含め、撃つ前に断る)
        if let refusal = Self.iosModeOnOtherToolRefusal(tool: tool, args: cleaned) { throw MCPError(refusal) }
        // **profile 無しの ft_launch の inapp-boost は、宛先の解決(udid の走査・ブリッジの起動)より前に断る**
        if tool == "ft_launch", cleaned["profile"] == nil, cleaned["iosMode"] as? String == IOSMode.inappBoost {
            throw MCPError(IOSModeDecision.notProfileAppRefusal)
        }
        if let refusal = Self.unknownArgumentRefusal(tool: tool, args: cleaned) { throw MCPError(refusal) }
        let unknownArgumentNote = [Self.unknownArgumentNote(tool: tool, args: cleaned),
                                   Self.ignoredWaitSecondsNote(tool: tool, args: cleaned)]
            .filter { !$0.isEmpty }.joined(separator: " ")
        try Self.checkDeclaredArgumentTypes(tool: tool, args: cleaned)
        if let refusal = Self.nulCharacterRefusal(tool: tool, args: cleaned) { throw MCPError(refusal) }
        if let refusal = Self.requiredArgumentRefusal(tool: tool, args: cleaned) { throw MCPError(refusal) }
        // **配列・オブジェクト型の欄の中身は、型検査(`checkDeclaredArgumentTypes`)が見ない**ので、ft_gesture の指と段は
        // ここで形を全数見る(型違い・未知のキー。宛先の解決より前 = ブリッジの起動を払ってから断らない)
        if tool == "ft_gesture", cleaned["fingers"] != nil { _ = try Self.gestureFingersArgument(cleaned) }
        if let refusal = Self.enumValueRefusal(tool: tool, args: cleaned) { throw MCPError(refusal) }
        // **waitFor の構文は操作を撃つ前に断る**(操作の後の待ちで弾くと、撃ってから上限まで待った。`* *`・`=` が通った)
        // **検査は引用符を剥がした後の文字列で**(後段の `strippingSelectorQuotes` と同じ形。囲みの `"` が先頭にあると
        // `*foo*` の `*` が文字の途中に見えて断っていた)
        if let rawWaitFor = cleaned["waitFor"] as? String {
            let waitFor = Self.strippedQuotes(rawWaitFor)
            _ = try Self.parseSelectorArgument(waitFor, argument: "waitFor")
            if let refusal = Self.innerWildcardWaitForRefusal(waitFor) { throw MCPError(refusal) }
        }
        // **値域は入口で1回だけ全数見る**(`intArgument`/`doubleArgument` の門だけでは足りない)
        // —— 条件付きでしか読まれない欄(`waitSeconds` は snapshotAfter のときだけ等)は、
        // 読まれない回に 0/負がそのまま通り、呼び手は「効いた」と誤解する
        // **見るのはそのツールが宣言した欄だけ**(型の検査と同じ)。宣言していない欄は読まれず注記するだけ
        // (unknownArgumentNote)なので、その値で断ると同じ呼び出しが無視される欄の値しだいで通ったり
        // 断られたりする(ft_status へ lines: -1 を渡すと断られ、lines: 5 なら注記つきで通っていた)
        // **以後はスキーマに宣言した欄だけを渡す**(「無視した」と注記した欄を本体が読んで型で断っていた: ft_tap に
        // `maxElements: "250"` を渡すと snapshotAfter の読みが intArgument で断り、「ignored」と「must be an integer」が同居した)
        let args = Self.declaredArgumentsOnly(tool: tool, args: cleaned)
        try Self.checkArgumentBounds(args)
        // **秒数の相互検査は値域の隣**(seconds ≤ maxGestureSeconds(省略時は既定10秒)。
        // 単独の checkArgumentBounds は型/絶対上限(60秒)のスキーマ検査しかできない)
        if let violation = ArgumentBounds.gestureCapViolation(args) {
            throw MCPError(violation)
        }
        if let violation = Self.targetExclusivityViolation(tool: tool, args: args) {
            throw MCPError(violation)
        }
        // profile と udid/port/serial の併用は**畳む前に**断る(udid の畳み込みはブリッジ走査を撃つ)
        if Self.toolAcceptsDeviceTarget(tool), let refusal = Self.profileWithExplicitTargetRefusal(args) {
            throw MCPError(refusal)
        }
        // platform と udid/port/serial の食い違いも**畳む前に**断る(同じ理由)
        if Self.toolAcceptsDeviceTarget(tool), let refusal = Self.deviceTargetMismatchRefusal(args) {
            throw MCPError(refusal)
        }
        let clock = ContinuousClock()
        let start = clock.now
        // **udid は入口で port へ畳む**。`driver(_:)` は解決後のポートで
        // ドライバを引くのに、`sessionKey` は生の引数しか見ないので、udid で指した機は
        // すべて port=nil の同じキーに落ちていた。sessionKey が引く記憶は
        // lastSnapshots / launchedBundleIDs / uiFrameworkHints / connections /
        // pendingWarnings / udids / bridges / rememberedSnapshotFilters の8つで、
        // **2台を udid で操作すると混ざる**
        // (実測: 機A に Preferences・機B に Maps を launch した後、機A への
        //  ft_open_url が com.apple.Maps へ配ると申告した。Android では intent の
        //  宛先そのものなので、同じ機の中で別アプリへ実際に配送される)。
        // 入口で畳めば 35 箇所の呼び出しを触らずに全部が揃う。
        // **宛先を取らないツールでは畳まない**(`toolAcceptsDeviceTarget`)—— 畳み込みは
        // udid → port の解決にブリッジ走査を撃ち、居なければ「no running bridge」で落ちる。
        // 端末を1つ駆動している呼び手は `udid` を毎回添えるので、ブリッジが死んだ瞬間に
        // **一覧・診断のツールまで道連れ**になり、文面が案内する `ft_list_devices` 自身が
        // 同じエラーを返す袋小路になっていた(実地の負荷テストで確認)
        let folded: [String: Any]
        // 畳み込みの中でランナーを起動し直したか(この呼び出しの応答だけに注記を載せる。セッションに持たない = 持ち越さない)
        let bridgeStarted = BridgeStartedInThisCall()
        if Self.toolAcceptsDeviceTarget(tool) {
            do {
                // **udid を宣言していないツールでは走査しない**(ft_logs = ブリッジが死んだ後に読むツール。
                // 畳むと「no running bridge」で落ち、読みたいクラッシュログに届かない)
                folded = Self.strippingSelectorQuotes(Self.toolFoldsUDID(tool)
                    ? try await SlowCallWatchdog.marking("resolving the target device") {
                        try await Self.foldingUDIDIntoPort(
                            args, rememberedPort: self.rememberedPort(forUDID: args["udid"] as? String),
                            rebuildSimulatorBridge: { [self, sessionKey = Self.sessionKey(args)] udid, diagnosis in
                                let port = await self.rebuildMissingSimulatorBridge(
                                    udid: udid, diagnosis: diagnosis, sessionKey: sessionKey)
                                if port != nil { bridgeStarted.started = true }
                                return port
                            }) } : args)
            } catch {
                let hint = await connectionLostHint(error, args: args, tool: tool)
                let note = bridgeStarted.started ? Self.bridgeStartedForUDIDNote + "\n" : ""
                throw hint.isEmpty && note.isEmpty ? error : MCPError(note + error.localizedDescription + hint)
            }
        } else {
            folded = Self.strippingSelectorQuotes(args)
        }
        // **セッション記憶の適用も同じ入口で畳む**: driver(_:) の内部(キャッシュ参照・
        // sessionKey 計算より後)で適用すると、省略呼び出しは常に `direct:ios:0:` の生キーで
        // キャッシュ/ref 世代/sessionKey を引き、明示切替後も旧デバイスのキャッシュ済み
        // ドライバや ref 世代が返る。ここで args へ埋めてしまえば、明示指定と省略呼び出しが
        // 完全に同じキーへ揃う。
        // **拒否はこの do/catch の外で投げる**: connectionLostHint はデバイスを走査するので、
        // 「宛先が決まらない」という引数だけで決まる失敗に数秒とブリッジ一覧を足してしまう
        let resolved: [String: Any]
        let rememberedNote: String
        switch Self.toolAcceptsDeviceTarget(tool) ? foldInRememberedDevice(folded) : .unchanged {
        case .unchanged:
            (resolved, rememberedNote) = (folded, "")
        case .applied(let foldedArgs, let note):
            (resolved, rememberedNote) = (foldedArgs, note)
        case .ambiguous(let message):
            throw MCPError(message)
        }
        // 成功と「中身を持った失敗」(MCPToolFailure)の両方に同じ前後の注記を付ける
        func decorated(_ body: [[String: Any]]) async -> [[String: Any]] {
            var content = body
            if !unknownArgumentNote.isEmpty {
                content = [["type": "text", "text": unknownArgumentNote]] + content
            }
            if !rememberedNote.isEmpty {
                content = [["type": "text", "text": rememberedNote]] + content
            }
            if Self.holdsDeviceLease(tool), let runNote = markDeviceInUse(args: resolved) {
                content = [["type": "text", "text": runNote]] + content
            }
            // inapp-boost の応答には毎回1行(ft_launch は本文の先頭で自分で付ける)
            if tool != "ft_launch", Self.toolAcceptsDeviceTarget(tool), inAppBoostDrivesItsOwnApp(key: Self.sessionKey(resolved)) {
                content = [["type": "text", "text": Self.inAppBoostCaution]] + content
            }
            if let note = takeUIFrameworkUnknownNote(args: resolved) {
                content = [["type": "text", "text": note]] + content
            }
            if let note = await screenOffAfterCallNote(tool: tool, args: resolved) {
                content = [["type": "text", "text": note]] + content
            }
            // ドライバの供給で溜まったプロファイル警告(複数台の「先頭を使う」等)を、それを生んだ呼び出し自身の応答で吐く。
            // ft_status / ft_snapshot は本文の組み立てで先に取り出すので二重にはならず、他の道具では次の ft_snapshot まで遅れていた
            if Self.toolAcceptsDeviceTarget(tool) {
                let pending = withPendingWarnings("", args: resolved)
                if !pending.isEmpty { content = [["type": "text", "text": pending.trimmingCharacters(in: .newlines)]] + content }
            }
            return Self.withElapsed(content, since: start, clock: clock,
                                    breakdown: SlowCallWatchdog.breakdown(minimumSeconds: 0))
        }
        // モニターの実行中のランプ用に、呼び出しの進行中だけ印を立てる(lease とは別の印。MCPDeviceLease の `.active`)
        // 消すのは自分が立てた印だけ(別のデバイスの呼び出しが同時に走る)
        let activeKey = Self.holdsDeviceLease(tool) ? leaseDeviceKey(args: resolved) : nil
        if let stateDir = deviceLeaseStateDir, let activeKey {
            MCPDeviceLease.beginCall(stateDir: stateDir, key: activeKey, pid: ProcessInfo.processInfo.processIdentifier)
        }
        defer {
            if let stateDir = deviceLeaseStateDir, let activeKey {
                MCPDeviceLease.endCall(stateDir: stateDir, key: activeKey, pid: ProcessInfo.processInfo.processIdentifier)
            }
        }
        do {
            // **失敗したら1回だけブリッジを起動し直して撃ち直す**(MCPServer+BridgeRecovery.swift)。
            // 起動し直せなければ元のエラーがそのまま catch へ落ち、connectionLostHint 等はそのまま効く
            // (MCPToolFailure は接続拒否ではないので撃ち直しの対象にならない = シナリオを二重に走らせない)
            SlowCallWatchdog.mark("running \(tool)")
            noteScope = Self.toolAcceptsDeviceTarget(tool) ? Self.sessionKey(resolved) : ""
            // ref で撃つ ft_tap 等は executor を通らないので、プロファイルの値をここで TaskLocal に入れる
            let touchSeconds = executionDefaults(resolved).tunables.stableBeforeTouchSeconds
            let content = try await StableBeforeTouchOverride.$seconds.withValue(touchSeconds) {
                try await dispatchRetryingAfterBridgeRecovery(tool: tool, args: resolved)
            }
            return await decorated(bridgeStarted.prepended(to: content))
        } catch let failure as MCPToolFailure {
            // 中身は呼び手が組み上げた報告そのもの。接続断の診断(デバイス走査)は足さない
            throw MCPToolFailure(content: await decorated(bridgeStarted.prepended(to: failure.content)))
        } catch {
            // run がデバイスを使っている最中は失敗しやすい(アプリの起こし直し・ブリッジの起動し直し)ので、失敗にも言う
            let runNote = Self.holdsDeviceLease(tool) && !(error is MCPVersionGuardRefusal)
                ? markDeviceInUse(args: resolved) : nil
            // 案内は元のエラーの種類から決める(呼び手が文を足した MCPAnnotatedError でも消さない)
            let cause = (error as? MCPAnnotatedError)?.underlying ?? error
            // 覆い(通知センター等)による断りは、ランナーの文言(別のアプリ・アラートのボタンを押せ)より先に事実を言う
            let coveredHint = await coveredDriverErrorHint(cause, args: resolved)
            let hint = await connectionLostHint(cause, args: resolved, tool: tool,
                                                keepsMemory: Self.isWrappedConnectionRefusal(error))
                + Self.setTextRefusedHint(tool: tool, args: resolved,
                                          message: cause.localizedDescription)
                + Self.noReadableWindowHint(cause)
                + (coveredHint.isEmpty ? Self.systemAlertBlockedHint(cause) : coveredHint)
                + Self.accessibilityOutageHint(cause)
                + (runNote.map { " " + $0 } ?? "")
                + (await screenOffAfterCallNote(tool: tool, args: resolved).map { " " + $0 } ?? "")
                + (unknownArgumentNote.isEmpty ? "" : " " + unknownArgumentNote)
            let note = bridgeStarted.started ? Self.bridgeStartedForUDIDNote + "\n" : ""
            guard !hint.isEmpty || !note.isEmpty else { throw error }
            throw MCPError(note + Self.withoutScenarioAlertAdvice(error.localizedDescription) + hint)
        }
    }

    /// 呼び手が文を足して包んだ接続拒否か(種類で決める。文言の一致では見ない)。`attemptXCUITestBridgeRecovery` は包まれた
    /// 拒否を見ない(撃ち直さない)ので、ここで記憶まで捨てると次の呼び出しも復帰できない
    static func isWrappedConnectionRefusal(_ error: Error) -> Bool {
        guard let wrapped = error as? MCPAnnotatedError,
              case DriverError.bridgeConnectionRefused = wrapped.underlying else { return false }
        return true
    }

    /// 実機で uiFramework が判定できないまま探索した回の直後に1回だけ(resolveExecutorHints が立てる)
    func takeUIFrameworkUnknownNote(args: [String: Any]) -> String? {
        let key = Self.sessionKey(args)
        guard uiFrameworkUnknownPending.remove(key) != nil else { return nil }
        return "ℹ️ the UI framework of the app on this physical device is unknown (no .app/.ipa seen for"
            + " this bundle id yet): the relief drag after a scroll is decided per element from the"
            + " accessibility tree (custom-drawn elements get it; an older bridge that reports no element"
            + " classes sends none). ft_install it from its .app/.ipa once to settle it; the result is"
            + " remembered for the bundle id"
    }

    /// **この MCP が操作しているデバイスに印を置き(run が後回しにする)、run が使用中なら1行で言う**
    /// (ユーザー決定: run は MCP のデバイスを避け、MCP は run のデバイスを触ったら警告する = 断らない)。
    /// デバイスの鍵は解決済みの記録(udids / connectedAndroidSerials)から採る = run の lease と同じ鍵。
    /// 記録が無い(接続する前に失敗した回)ときは引数の udid / serial。どれも無ければ何もしない
    func markDeviceInUse(args: [String: Any]) -> String? {
        guard let stateDir = deviceLeaseStateDir, let deviceKey = leaseDeviceKey(args: args) else { return nil }
        // 印と文言は MCPDeviceLease の1箇所(ft_run_scenario も同じ口を使う)
        return MCPDeviceLease.writeAndWarnIfInUse(
            stateDir: stateDir, key: deviceKey, pid: ProcessInfo.processInfo.processIdentifier)
    }

    /// lease / 進行中の印の鍵(解決済みの記録を先に・無ければ引数の udid / serial)
    func leaseDeviceKey(args: [String: Any]) -> String? {
        let key = Self.sessionKey(args)
        let recorded = (udids[key] ?? nil) ?? connectedAndroidSerials[key]
        guard let deviceKey = recorded ?? (args["udid"] as? String) ?? (args["serial"] as? String),
              !deviceKey.isEmpty else { return nil }
        return deviceKey
    }

    /// ios/android 分岐の共通尾部(掃討・曖昧化対応で拡張):
    /// マーカーを立て、注記を組む(rememberedDeviceNote 参照)。
    /// `firstTime` はキー消費(explainedNotes への insert)を伴うので呼び手のクロージャで渡す
    /// (このメソッドを static のままにするため — instance メソッド化すると呼び出し側で
    /// `Self.` と裸の呼び出しが混在して読みにくくなる)。
    /// **曖昧なときは鍵を消費しない**: 消費してしまうと、後で forgetConnection が候補を
    /// 1件まで減らして非曖昧に戻ったとき、この宛先はまだ一度も「初回の満額注記」を
    /// 受け取っていないのに firstTime が false になり黙ってしまう
    static func finishingFold(
        _ args: [String: Any], chosen: String, allSeenLabels: [String], deviceNoun: String,
        unitNoun: String, otherPlatform: String?, noteKey: String, firstTime: (String) -> Bool
    ) -> RememberedDeviceFold {
        guard !isAmbiguousMemory(allSeenLabels: allSeenLabels, otherPlatform: otherPlatform) else {
            return .ambiguous(message: rememberedDeviceRefusal(
                allSeenLabels: allSeenLabels, deviceNoun: deviceNoun, unitNoun: unitNoun,
                otherPlatform: otherPlatform))
        }
        var out = args
        out[deviceFromMemoryKey] = true
        return .applied(args: out,
                        note: rememberedDeviceNote(chosen: chosen, firstTime: firstTime(noteKey)))
    }

    /// `ft_type(ref:)` が Android の注入器に断られたときの助言。**この 500 が返る時点で
    /// ブリッジは既に tap を撃ち終えている**(BridgeRouter.handleType が tap → type の順で動き、
    /// tap 後に断られる)ので、「まず tap しろ」と言うと二度撃ちになるうえ、擬似検索ボックスが
    /// 実入力欄へ差し替わる画面(ブラウザの新規タブなど)では**渡した ref がもう木に無い**ため
    /// 再タップ自体が別の失敗を返す(実測)。正解は ref なしで撃ち直すこと
    /// (フォーカス済みの欄へキーで撃つ経路は通る)。
    /// 走査から切り離した純粋関数(デバイスが要ると、この枝はテストで一度も実行されない)
    static func setTextRefusedHint(tool: String, args: [String: Any], message: String) -> String {
        // 受理済み(届いたか分からない)の失敗には撃ち直しの手を勧めない: 本文が「打つ前に確かめろ」と言っており、
        // 「ref なしで撃ち直せ」は同じ本文で矛盾し、従うと二重に入る
        guard tool == "ft_type", args["ref"] != nil,
              message.contains(setTextRefusalMarker),
              !message.contains(setTextDeliveryUnknownMarker) else { return "" }
        return " This call already tapped the field before typing into it — that tap may have"
            + " switched focus to a different field (a search box that hands off to a real input,"
            + " common in browsers). Do not re-tap the ref you passed (it is likely no longer in"
            + " the tree); retry ft_type WITHOUT ref first (it types into whichever field is now"
            + " focused, through the keyboard). If that still fails, take a fresh ft_snapshot."
            + " Some widgets refuse ACTION_SET_TEXT outright (Android's NumberPicker among them)."
    }

    /// InputInjector.java(AndroidRunner/src/com/example/ftbridge/)がこの文言を変えると、
    /// 上のガードが二度と当たらなくなる。`SetTextRefusedHintJavaSyncTests` がこの定数の値が
    /// Java 側のソースに実在するかを機械確認する(Java 側は編集しない)
    static let setTextRefusalMarker = "cannot type into the field that was tapped"

    /// InputInjector.deliveryUnknownNote の文言(`SetTextRefusedHintJavaSyncTests` が実在を確認)
    static let setTextDeliveryUnknownMarker = "whether the text reached the field is unknown"

    /// Android の a11y 根が一時的に読めない(422・DriverError.isNoReadableWindow)ときの対処。
    /// **判定(status + 本文接頭辞)は FTCore が持つ・文言はここだけ**(共有するのは判定であって
    /// 文言ではない)。実測 Pixel 3a/Android 12: 13〜37 秒で自然回復。同じ ft_snapshot を
    /// 即座に撃ち直しても同じ答えなので、それを捨てないよう明言する
    static func noReadableWindowHint(_ error: Error) -> String {
        guard DriverError.isNoReadableWindow(error) else { return "" }
        return " This is usually a transient device-side condition that clears on its own (observed 13-37s),"
            + " but it also happens while the app's main thread is stuck (an ANR — check ft_logs). Retrying the exact same call again immediately will"
            + " most likely return this same error, so wait a few seconds first. Bringing the app"
            + " back to the foreground tends to clear it faster: ft_navigate target: \"home\", or"
            + " ft_launch."
    }

    /// XCTest の a11y サーバが読みを断る(500 + kAXErrorAPIDisabled)ときの対処。
    /// **判定は `SessionRecoveryDriver.isAccessibilityTemporarilyDown` の1箇所**(run の
    /// 再キューと同じ判定)・文言はここだけ。`SessionRecoveryDriver` が 1/2/3 秒の間隔で
    /// 読みを撃ち直した**後**に出る。これが無いと生の `Error Domain=… Code=8 …` がそのまま返り、
    /// 呼び手が**アプリの不具合**と読み違える(実地の負荷テストで確認)。
    /// 「アプリの起動し直し(resume でない ft_launch)で即座に直った」は実例2件(MN-65.7)で、原因は不明 ——
    /// 数秒で戻るとだけ言うと、エージェントは失敗1回約 40 秒の読みを数分撃ち続けた。resume では直らなかった
    static func accessibilityOutageHint(_ error: Error) -> String {
        guard SessionRecoveryDriver.isAccessibilityTemporarilyDown(error) else { return "" }
        return " The device's accessibility server is refusing reads (kAXErrorAPIDisabled) —"
            + " an environment fault, not an app or tool bug; the read was already retried."
            + " It can clear within seconds, but it has also lasted for minutes (each failing call"
            + " can take about 40s). If the next call fails the same way, do not keep retrying:"
            + " relaunch the app with ft_launch without resume (its screen state is lost) — that"
            + " cleared it at once in the cases seen so far, while resume did not when tried."
            + " If it still fails after that, restart the simulator/device."
    }

    /// セレクタ引数の両端の引用符を入口で剥がす(実アプリ監査)。
    /// DSL は Swift の文字列リテラルが引用符を剥がすが、MCP は生文字列で受けるので、
    /// `"*立川*"` は**引用符ごと完全一致ラベル**になり黙って一致しない(先頭が `"` なので
    /// `*` 記法も展開されない)。ft_batch は逆に引用符必須なので、跨いで使うと必ず混入する。
    /// 両端が同じ引用符で**中にその引用符が無い**ときだけ剥がす(`"a"||"b"` を壊さない)。
    /// 引用符そのものを含むラベルは `=` エスケープ(`="…"`)でそのまま書ける
    /// 引用符剥がしの対象キー。**ToolDefs のスキーマ記述と同期を取る**
    /// (`MCPServerToolDefinitionsTests.testSelectorSyntaxMarkedPropertiesAreAllQuoteStripped`) ——
    /// セレクタ構文を受ける引数を新設したら、ここへ足し忘れないとテストが落ちる
    static let selectorQuoteStrippedKeys = ["selector", "waitFor", "scrollFrame"]

    static func strippingSelectorQuotes(_ args: [String: Any]) -> [String: Any] {
        var out = args
        for key in selectorQuoteStrippedKeys {
            guard let text = args[key] as? String else { continue }
            out[key] = strippedQuotes(text)
        }
        return out
    }

    static func strippedQuotes(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2, let first = trimmed.first, first == "\"" || first == "'",
              trimmed.last == first else { return text }
        let inner = String(trimmed.dropFirst().dropLast())
        guard !inner.contains(first) else { return text }
        return inner
    }

    /// `udid` を解決して `port` として畳んだ引数。**udid が無いときは触らない**
    /// (Android や profile 指定はブリッジ走査を1回も払わない)。
    /// 解決と食い違い検査は `portForIOS` に委ねる = 宛先の決め方は1箇所のまま
    static func foldingUDIDIntoPort(_ args: [String: Any], rememberedPort: UInt16?,
                                    rebuildSimulatorBridge: ((String, UDIDBridgeDiagnosis) async -> UInt16?)? = nil)
        async throws -> [String: Any] {
        guard (args["udid"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) != nil else { return args }
        return injectingPort(args, port: try await portForIOS(args, rememberedPort: rememberedPort,
                                                              rebuildSimulatorBridge: rebuildSimulatorBridge))
    }

    /// このセッションがその udid で繋いだポート。**1本に決まるときだけ**返す(同じ機に xcuitest と
    /// in-app の2本を覚えていれば nil = 従来の走査に任せる)。候補にすぎず、使う前に本人確認する(portForIOS)
    func rememberedPort(forUDID udid: String?) -> UInt16? {
        guard let udid, !udid.isEmpty else { return nil }
        let ports = Set(sessions.values.compactMap { session -> UInt16? in
            guard session.udid == .some(.some(udid)) else { return nil }
            return session.connectedPort
        })
        return ports.count == 1 ? ports.first : nil
    }

    /// 解決したポートを引数へ載せる。**純粋関数**(走査を伴う解決と切り離してあるので、
    /// 「載せ忘れ」の枝をテストで直接踏める)
    static func injectingPort(_ args: [String: Any], port: UInt16?) -> [String: Any] {
        guard let port else { return args }
        var out = args
        out["port"] = Int(port)
        return out
    }

    /// **デバイス側に何秒かかったかを毎回返す**。読み手はこれが無いと、自分の
    /// 思考時間まで含んだ壁時計しか測れない —— 実測を頼まれたときに `date` をシェルで撃つ
    /// 往復が発生していた。
    ///
    /// **末尾に独立した content ブロックとして足す**(本文へ混ぜない): 本文を読む側は
    /// `content[0].text` を見るので、混ぜると所要時間が結果の文字列の一部になって
    /// 照合や引用を汚す。画像を返す ft_screenshot でも同じ形で足せる
    /// `breakdown` は足切り前の値(畳んでから `shortestReportedPhaseSeconds` 未満を落とす)。
    /// **`elapsedBreakdownSeconds` 以上かかった呼び出しは段階ごとの内訳を添える**(何に時間を使ったかを言う。
    /// 実測: Apple マップの「今はしない」の ft_tap が 25.2 秒かかり、応答からは理由が読めなかった)
    static func withElapsed(_ content: [[String: Any]], since start: ContinuousClock.Instant,
                            clock: ContinuousClock,
                            breakdown: [(phase: String, seconds: Double)]) -> [[String: Any]] {
        let ms = (clock.now - start) / .milliseconds(1)
        var text = "⏱ \(Self.elapsedText(milliseconds: ms))"
        let breakdown = foldedBatchStepPhases(breakdown).filter { $0.seconds >= SlowCallWatchdog.shortestReportedPhaseSeconds }
        if ms >= elapsedBreakdownSeconds * 1000, breakdown.count > 1 {
            text += " (" + breakdown.map { "\($0.phase) \(Self.elapsedText(milliseconds: $0.seconds * 1000))" }
                .joined(separator: " · ") + ")"
        }
        return content + [["type": "text", "text": text]]
    }
    /// 応答の内訳では ft_batch の手ごとの段(`step N <段>`)を番号を外して合算する(mcp-rpc.log は手ごとのまま)。
    /// 畳まないと 20 手の batch で段が手の数だけ並び、毎回の応答の費用になる。順は初出の順
    static func foldedBatchStepPhases(_ phases: [(phase: String, seconds: Double)]) -> [(phase: String, seconds: Double)] {
        var folded: [(phase: String, seconds: Double)] = []
        for (phase, seconds) in phases {
            var name = phase
            if let match = phase.firstMatch(of: /^step \d+ ?/) {
                let rest = String(phase[match.range.upperBound...])
                name = rest.isEmpty ? "steps" : rest
            }
            if let index = folded.firstIndex(where: { $0.phase == name }) {
                folded[index].seconds += seconds
            } else {
                folded.append((name, seconds))
            }
        }
        return folded
    }

    /// 内訳を添える下限(秒)。**根拠**: 地図の計測で、説明の要らない呼び出し(waitFor の空振りの
    /// 切り上げ・データ消去を含む)の最長は 12.8 秒。それを超えた1本(25.2 秒)は理由が読めなかった。
    /// **尽きたとき**: 内訳が付かないだけ(⏱ の総計は常に出る)
    static let elapsedBreakdownSeconds: Double = 15

    /// 1秒未満はミリ秒・以上は小数1桁の秒(読み手が桁を数えなくて済む形)
    static func elapsedText(milliseconds: Double) -> String {
        milliseconds < 1000 ? "\(Int(milliseconds.rounded()))ms"
            : String(format: "%.1fs", milliseconds / 1000)
    }

    /// bridgeUnreachable の3択。**走査から切り離した純粋関数**(reconcilePort/bridgeVanished と
    /// 同じ理由: 実ブリッジが要るとこの判定はテストで一度も両方向を通らず、壊しても素通しする)。
    /// bound(誰かが listen している)は vanished より優先する —— busy なブリッジは scan にも
    /// 載らない(bridgeVanished は true になる)ので、bound を見ずに vanished だけで決めると
    /// busy を死と誤判定する。**ただし bound は無条件に信じない**(trustBound 参照。欠陥④:
    /// 実機は listen を iproxy が引き継ぐため、ランナー死後も bound は true のまま残る)
    enum BridgeUnreachableVerdict: Equatable { case busy, vanished, stillUnclear }

    func dispatch(tool: String, args: [String: Any]) async throws -> [[String: Any]] {
        switch tool {
        case "ft_status":
            return try await ftStatus(args)

        case "ft_list_devices":
            return try await ftListDevices(args)

        case "ft_list_apps":
            return try await ftListApps(args)

        case "ft_logs":
            return try await ftLogs(args)

        case "ft_release_device":
            return try await ftReleaseDevice(args)

        case "ft_install":
            return try await ftInstall(args)

        case "ft_launch":
            return Self.appendingBatchHint(try await ftLaunch(args))

        case "ft_open_url":
            return try await ftOpenUrl(args)

        case "ft_snapshot":
            return try await ftSnapshot(args)

        case "ft_tap":
            // alertButton だけならボタンを押すだけ(ftTap)。対象もあれば、押してからその対象を押す
            if args["alertButton"] != nil, !["selector", "ref", "x", "y"].contains(where: { args[$0] != nil }) {
                return try await ftTap(args)
            }
            if args["linkText"] != nil {
                return try await withSystemAlertPressedFirst(args) { rest in
                    try await self.withSelectorTarget(rest) { try await self.ftTapLinkText($0) }
                }
            }
            return try await withSystemAlertPressedFirst(args) { rest in
                try await self.withSelectorTarget(rest) { try await self.ftTap($0) }
            }

        case "ft_type":
            return try await withSystemAlertPressedFirst(args) { rest in
                try await self.withSelectorTarget(rest) { try await self.ftType($0) }
            }

        case "ft_swipe":
            return try await ftSwipe(args)

        case "ft_scroll_to":
            return try await scrollTo(args)

        case "ft_batch":
            return try await withSystemAlertPressedFirst(args) { try await self.batch($0) }

        case "ft_rotate":
            return try await ftRotate(args)

        case "ft_fold":
            return try await ftFold(args)

        case "ft_navigate":
            return try await ftNavigate(args)

        case "ft_hide_keyboard":
            return try await ftHideKeyboard(args)

        case "ft_clear_app_data":
            return try await ftClearAppData(args)

        case "ft_clear_input":
            return try await withSelectorTarget(args) { try await self.ftClearInput($0) }

        case "ft_draft_scenario":
            return text(try draftScenario(args))

        case "ft_dsl_commands":
            return try dslCommands(args)

        case "ft_double_tap":
            return try await withSelectorTarget(args) { try await self.ftDoubleTap($0) }

        case "ft_set_picker_value":
            return try await withSelectorTarget(args) { try await self.ftSetPickerValue($0) }

        case "ft_set_slider_value":
            return try await withSelectorTarget(args) { try await self.ftSetSliderValue($0) }

        case "ft_drag":
            return try await ftDrag(args)

        case "ft_pinch":
            return try await ftPinch(args)

        case "ft_gesture":
            return try await ftGesture(args)

        case "ft_long_press":
            return try await withSelectorTarget(args) { try await self.ftLongPress($0) }

        case "ft_screenshot":
            return try await ftScreenshot(args)

        case "ft_capture_element":
            return try await ftCaptureElement(args)

        case "ft_terminate":
            return try await ftTerminate(args)

        case "ft_list_scenarios":
            return try listScenarios(args)

        case "ft_dry_run":
            return try await dryRun(args)

        case "ft_run_scenario":
            return try await runScenario(args)

        case "ft_start_run":
            return try startRun(args)

        case "ft_run_status":
            return try await runStatus(args)

        case "ft_stop_run":
            return try stopRun(args)

        case "ft_services":
            return try await ftServices(args)

        case "ft_results":
            return try await ftResults(args)

        case "ft_list_projects":
            return try listProjects()

        case "ft_doctor":
            return try await ftDoctor(args)

        default:
            throw MCPError("unknown tool: \(tool)")
        }
    }

    func text(_ string: String) -> [[String: Any]] {
        [["type": "text", "text": string]]
    }

    /// `ft_open_url` の1行目。**snapshotAfter の有無で出し分ける**:
    /// 木を返すのに「ft_snapshot を撃ち直せ」と言うのは矛盾するので、そちらは待ち方の案内に替える。
    /// **配送が非同期であることは黙らない** —— settle-lite は**操作前の木を覚えているときしか
    /// 走らない**ので、`ft_launch` 直後(記憶が無い)の `snapshotAfter` は遷移前の画面を
    /// 何の断りもなく返し得る
    /// **推測した宛先は推測と分かる形で言う**: `bundleId` を省くと
    /// 「このセッションで最後に ft_launch したアプリ」が既定になるが、素の
    /// "Delivered <url> to <bundleID>." は**利用者が渡した宛先の確認**と字面が同じで、
    /// 読み手は自分が指定していないことに気付けない(実際の探索で気付かなかった)。
    /// しかも Android では bundleID が intent の宛先そのものなので、その間に別アプリへ
    /// 移っていれば**裏に居るアプリが叩き起こされる**。断らずに済ませる代わりに、
    /// 何を根拠に選んだかを必ず添える
    /// `waitFor`/`waitForChangeExplicit`: **要約は実際に何を待つかを言う** —— 呼び手が
    /// `waitFor` を渡しているのに(snapshotAfterBody 側では効いている)要約だけが
    /// 「waitForChange: false」を名乗ると、渡していない引数を渡したことにされる。
    /// `waitForChangeExplicit` は `args["waitForChange"] as? Bool`(渡していなければ nil)。
    /// 優先順: waitFor > 明示 false > それ以外(暗黙の着地待ち・明示 true)は汎用文言
    /// `routedByScheme`: **iOS は宛先を名乗らない** —— simctl openurl / devicectl openURL は
    /// スキームの持ち主へ OS が配る(bundleId は同意ダイアログの了承と in-app の再起動先にしか
    /// 使わない)。名乗ると、別アプリの bundleId を渡した呼び手に「そこへ届けた」と誤って請け合う。
    /// Android は intent の宛先そのものなのでそのまま名乗る
    static func openURLSummary(url: String, bundleID: String?, bundleIDWasRemembered: Bool,
                               routedByScheme: Bool,
                               snapshotAfter: Bool, waitFor: String? = nil,
                               waitForChangeExplicit: Bool? = nil) -> String {
        let target: String
        if routedByScheme {
            let scheme = URL(string: url)?.scheme.map { "\"\($0)\" " } ?? ""
            target = " (iOS hands it to the app that registers the \(scheme)URL scheme —"
                + " bundleId does not choose the recipient)"
        } else {
            target = bundleID.map {
                " to \($0)" + (bundleIDWasRemembered
                    ? " (not given — this session's last ft_launch on this device;"
                        + " pass bundleId if the foreground app has changed since)"
                    : "")
            } ?? ""
        }
        let delivered = "Delivered \(url)" + target + "."
        let asynchronous = " Delivery is asynchronous (the app has to receive and handle it)"
        guard !snapshotAfter else {
            if let waitFor {
                return delivered + asynchronous + " — the tree below was read after waiting for"
                    + " \"\(waitFor)\" to appear"
            }
            // **既定は「待つ」**(配送直後に読むと前の画面が返り得る)。
            // 待っても着地しなかったことは waitForChange の注記が言う
            if waitForChangeExplicit == false {
                return delivered + asynchronous + " — the tree below was read right after delivery"
                    + " (waitForChange: false), so it can still be the previous screen"
            }
            return delivered + asynchronous + " — the tree below was read after waiting for the"
                + " screen to change (pass waitFor with something only the destination has when"
                + " the change alone is not enough, or waitForChange: false to read immediately)"
        }
        return delivered + asynchronous
            + " — if a ft_snapshot right after still shows the old screen, wait and snapshot again"
    }

    /// `ft_swipe(scrollFrame:)` が投げる `FlowStep`(action "scroll" = DSL の
    /// scrollDown/scrollUp/scrollLeft/scrollRight(scrollFrame:) と同じ形)。純関数へ切り出したのは
    /// **direction を書き換えないことをここで固定する**ため: action "scroll" は `FlowStep.direction`
    /// を**指の向き**として読む(`StepExecutor+Actions.swift:55`
    /// `FTSwipeDirection(rawValue: step.direction ?? "")`)。DSL の `scrollImpl`
    /// (`Commands.swift:664`)も `direction.swipe.rawValue`(content→指の向き)を積んでおり、
    /// `ft_swipe` の `finger` 引数は指の向きなので、**ここで逆写像を掛けてはいけない**
    /// (掛けると黙って逆へ振る)。maxSwipes は 1(一画面ぶん)固定。マージン比は渡さない
    /// (nil = `StepExecutor` 側の探索既定に従う。MCP 側で定数を選ばない)
    static func swipeScrollFrameStep(direction: FTSwipeDirection,
                                     scrollFrameArg: ScrollFrameArg) -> FlowStep {
        FlowStep(action: "scroll", direction: direction.rawValue, maxSwipes: 1,
                scrollFrame: scrollFrameArg.locator, scrollFrameRect: scrollFrameArg.rect)
    }

    /// 「撮り直せ」の案内。**snapshotAfter を渡されているときは黙る** —— 木がその下に続くのに
    /// 撮り直しを勧めると、往復を減らすために足した機能が往復を増やす助言と矛盾する
    /// snapshotAfter で木を返すときは「撮り直せ」を畳む(返した木の直上で撮り直しを勧める矛盾を
    /// 作らない)。文言をツール固有にしたいときも**この関数を通す** —— 条件を手元で再導出すると
    /// 抑止の方針変更が各ハンドラへ散る
    /// 既定の文の版。**デバイスごとに初回だけ**(木を返さない操作のたびに同じ促しが付いていた = 計測で指摘)
    func changedHintOnce(_ args: [String: Any]) -> String {
        let hint = Self.changedHint(args)
        return hint.isEmpty ? "" : once("changedHint", full: hint, short: "")
    }

    static func changedHint(_ args: [String: Any],
                            otherwise message: String = " The screen may have changed —"
                                + " take a fresh ft_snapshot") -> String {
        args["snapshotAfter"] as? Bool == true ? "" : message
    }

    /// ft_clear_app_data が実機で uninstall→install に化けるときの再インストール元。
    /// **純粋関数へ切り出したのは、uninstall を撃つ前に判定を終わらせるため** —— 呼び出し側は
    /// `.failure` を投げてから uninstall/install のどちらも呼ばない。`exists` を注入するのは
    /// テストが実ファイルを要らずに両分岐を確かめるため
    static func reinstallSource(explicit: String?, remembered: String?,
                                exists: (String) -> Bool) -> Result<String, MCPError> {
        // **判定は FTCore.ReinstallSource の1箇所**(DSL の clearAppData と共有)。
        // ここが持つのは MCP の読み手向けの文言だけ —— あちらは `packagePath:` を渡せるが、
        // DSL の読み手が渡せるのは実行プロファイルの `appPathPhysical` で、同じ文では言えない
        switch ReinstallSource.resolve(explicit: explicit, remembered: remembered, exists: exists) {
        case .usable(let path):
            return .success(path)
        case .unknown:
            return .failure(MCPError("On a physical device there is no clearAppData equivalent —"
                + " data is wiped by reinstalling the app instead. Pass packagePath:"
                + " <path to the .app/.ipa>, or run ft_install first so this can reuse"
                + " that path."))
        case .missing(let path):
            return .failure(MCPError("The app was NOT uninstalled. The reinstall source \(path)"
                + " no longer exists (a rebuild or clearing DerivedData can move or remove it) —"
                + " pass packagePath: <path to the current .app/.ipa>, or run ft_install first."))
        }
    }

    /// 入れ直しのパッケージが、消そうとしているアプリのものか。**消す前に断る**(uninstall の後では戻せない)。
    /// 控え(`installedPackagePaths`)はデバイスごとに「最後に ft_install したもの」で bundle ID と対応しないので、
    /// `ft_install A.ipa` の後の `ft_clear_app_data bundleId: B` は B を消して A を入れていた。
    /// 止めるかは `ReinstallPackageCheck.blocksUninstall`(DSL と共有。読めないときは控えなら断る / 明示の packagePath なら
    /// 申告を信じる)。ここは文言だけを持つ
    static func reinstallPackageRefusal(bundleID: String, path: String, explicit: Bool,
                                        verdict: ReinstallPackageCheck) -> String? {
        guard verdict.blocksUninstall(packageNamedByCaller: explicit) else { return nil }
        switch verdict {
        case .ok: return nil
        case .simulatorBuild:
            // Simulator 用ビルドは実機へ入らない(0xe8008014)—— uninstall の後で失敗すると端末からアプリだけ消える
            return "The app was NOT uninstalled. The reinstall source \(path) is a Simulator build (iphonesimulator SDK),"
                + " which a physical device cannot install (invalid signature) — wiping the data by reinstalling it would"
                + " leave the app removed from the device. Pass packagePath: <a device build (.app/.ipa signed for this device)>."
        case .differentApp(let packageBundleID):
            return "The app was NOT uninstalled. The reinstall source \(path) is \(packageBundleID), not"
                + " \(bundleID) — wiping \(bundleID) would leave a different app installed in its place."
                + " Pass packagePath: <the .app/.ipa of \(bundleID)>."
        case .unreadable:
            return "The app was NOT uninstalled. Could not read the bundle ID of the remembered reinstall source"
                + " \(path), so it is not known to be \(bundleID). Pass packagePath: <the .app/.ipa of \(bundleID)>."
        }
    }

    /// 操作した要素を**シナリオで再現するためのセレクタ**(E)。
    ///
    /// ref はセッション限りの番号なのでシナリオには書けない。探索の目的が「操作しながら
    /// 実セレクタを採る」ことである以上、ここで返すべきは ref ではなく**その操作を再現する
    /// 文字列**である。判定は B(曖昧ラベル注記)と同じ `SelectorNaming` を通す。
    ///
    /// **書けないときも黙らない** —— 「安定セレクタが無い」と言われて初めて、読み手は
    /// 祖先を掴むなり id を足すなりの次の手を選べる。
    /// `resolvedRef` は verifiedRef が撮り直した木での ref(掴み直しで動いていることがある)
    /// `innerTextOK` = 押す手(tap / doubleTap / press)だけ true。番号入りの #id は中の文字で言い換える(DR-271)
    func reproductionNote(resolvedRef: Int, args: [String: Any], innerTextOK: Bool = false) -> String {
        // ref が属する世代の木で名付ける(下書きの recordInteraction と同じ)。操作の後に撮り直す経路(ft_set_picker_value の
        // 繰り上がりの確かめ)では最新の木に ref が無く、セレクタが黙って出なかった
        guard let snapshot = Self.namingSnapshot(ref: resolvedRef,
                                                 generation: generationSnapshot(containing: resolvedRef, args: args),
                                                 latest: lastSnapshots[Self.sessionKey(args)]),
              let element = snapshot.elements.first(where: { $0.ref == resolvedRef })
        else { return "" }
        // 呼び手が渡したセレクタがこの要素だけを選ぶならそれを返す(別の形を勧めると、状態を映す文字を錨にした
        // 相対形など渡した形より脆いものに書き換わった)
        if var passed = (args["selector"] as? String)?.trimmingCharacters(in: .whitespaces), !passed.isEmpty {
            if passed.count >= 2, passed.hasPrefix("\""), passed.hasSuffix("\"") { passed = String(passed.dropFirst().dropLast()) }
            if Self.SelectorNaming.picksOnlyOne(element, with: passed, in: snapshot) { return " (selector: \(passed))" }
        }
        let naming = Self.SelectorNaming(snapshot)
        if let graded = innerTextOK ? naming.gradedPreferringInnerText(for: element, in: snapshot)
            : naming.graded(for: element, in: snapshot) {
            // **セレクタ自体は毎回出すが、但し書きは初回だけ満額**: id の薄いアプリ
            // (地図等)ではタップのたび同じ index-based 注意が繰り返され、id を足せない他社
            // アプリ相手ではノイズになる。indexedSelectorNote(下書き用・L2677/L2771)とは
            // 文言が違うので鍵を共有しない
            let caution = graded.durability.isPositional
                ? once("indexedSelectorCaution", full: graded.durability.caution,
                      short: graded.durability == .relative ? " — relative (see the first note)"
                          : " — index-based (see the first note)")
                : ""
            return " (selector: \(graded.selector)\(caution))"
        }
        return " — no stable selector for this element, so a scenario cannot reproduce this"
            + " by selector; use a labelled ancestor (or, if you can change the app, give it an id)"
            + Self.homeScreenLaunchHint(snapshot.sessionBundleID)
    }

    /// ホーム画面(ランチャ)で「安定セレクタが無い」と言われた相手への次の手。
    /// アイコンは a11y の id を持たないので**この画面では永久に書けない** —— そこで詰まった読み手が
    /// 欲しいのは別のセレクタではなく「アプリを開く別の口」なので、そちらを名指しする
    static func homeScreenLaunchHint(_ session: String?) -> String {
        guard let session,
              session == "com.apple.springboard" || session.lowercased().contains("launcher")
        else { return "" }
        return ". This is the home screen — if you meant to open an app, ft_launch bundleId:"
            + " <bundle id / package> does it directly (ft_list_apps prints the ids), and a"
            + " scenario can reproduce that."
    }

    /// ブリッジが操作の応答に載せた注記(`AppDriver.lastActionNote`。
    /// `tap(ref:)` の「activate 不発 → 合成タッチ」と `type` の打ち直しが立てる)を、MCP の応答にも
    /// 載せる。DSL は `StepExecutor+Actions.swift` の `driverFallback` へ同じ値を運んでいるので、
    /// MCP だけが黙って捨てると同じ事実を MCP 経由の探索者だけが見えない
    static func driverFallbackNote(_ driver: AppDriver) -> String {
        guard let note = driver.lastActionNote, !note.isEmpty else { return "" }
        return " (\(note))"
    }

    /// `AppDriver.lastTapHitAreaMiss` の MCP 向けの文言(DSL は `StepNote.inAppTapOutsideHitArea` /
    /// `inAppActivationPointOffCentre` が持つ。
    /// 判定はブリッジの1箇所で、ここは写すだけ)。事実だけを言い、原因は推測しない
    static func tapHitAreaMissNote(_ driver: AppDriver) -> String {
        guard let miss = driver.lastTapHitAreaMiss else { return "" }
        let centre = "(\(Int(saturating: miss.x.rounded())), \(Int(saturating: miss.y.rounded())))"
        switch miss.kind {
        case .receivedBy(let receiver):
            return " Note: the in-app bridge operated this element directly, but a real touch at the centre"
                + " of its frame \(centre) lands on \(receiver), not on this element."
        case .activationPoint(let x, let y):
            return " Note: the in-app bridge activated this element at its activation point"
                + " (\(Int(saturating: x.rounded())), \(Int(saturating: y.rounded()))), which is not the centre of its frame \(centre)"
                + " that a coordinate tap presses."
        case .movedBeforeFire:
            return " Note: when the tap was sent, this element was no longer at \(centre) where the snapshot saw it"
                + " (FT_STALE_TAP_PROBE); the tap may have landed on something else."
        }
    }

    /// `ft_type` / `ft_clear_input` が入力欄でない ref(かつ内側に入力欄が
    /// ちょうど1つある容器でもない)へ撃たれたときの拒否文。`TapTargetGeometry.
    /// nonInputTypeTargetNote` が nil を返す(= 警告すら出せない)ケースの受け皿 ——
    /// 0個(そもそも入力の器ではない)・2個以上(どれを指すべきか言えない)のどちらも、
    /// 黙って撃つと**別の要素を操作してしまう**(ボタンを押す・焦点のある別の欄へ入る)
    static func notATextFieldRefusal(_ target: ElementInfo, ref: Int) -> String {
        "[\(ref)] is \(EnglishArticle.indefinite(target.type)), not a text field, and it does not contain exactly one text"
            + " field either — refusing before anything is typed/cleared (typing into it anyway"
            + " tends to fire whatever it is instead — a button, a link — or land on an unrelated"
            + " field that currently has focus). Take a fresh ft_snapshot and target the actual"
            + " input field, or omit ref: to act on whatever currently has focus."
    }

    /// 座標で撃ったときの断り(E-4)。**推測のセレクタを出さない** —— 座標には
    /// 「その点に何があったか」以上の根拠が無い
    /// **「書けない」ではなく「書けるが弱い」と言う**: DSL に `tap(x:y:)` が入ったので
    /// 座標もシナリオ行になる(`ft_draft_scenario` は置き換えを促す行末コメント付きで出す)。
    /// 用途で重みが違う —— **探索中は座標のほうが速いことがあり、それでよい**。
    /// **シナリオに残すならセレクタが最優先**(レイアウトが動けば座標は別の物を叩く)
    static let coordinateReproductionNote =
        " (writable as tap(x:, y:) — fine while exploring, but replace it with a selector"
        + " before keeping it in a scenario: a layout change makes it hit something else)"
    /// `once` の短縮形(セッション内2回目以降)。**理由の再掲は落とす** —— 1度言えば足りる
    static let coordinateReproductionNoteShort =
        " (writable as tap(x:, y:) — see the first note)"

    /// `ft_double_tap` / `ft_drag` / `ft_long_press` を座標で撃ったときの応答は、tap 用の注記を流用せず
    /// 操作ごとに正しい書き方を言う(drag に対応する DSL は `swipePointToPoint`・
    /// long press は holdSeconds を省くとただの tap に化ける)
    static let doubleTapCoordinateNote =
        " (writable as doubleTap(x:, y:) — fine while exploring, but replace it with a selector"
        + " before keeping it in a scenario: a layout change makes it hit something else)"
    static let doubleTapCoordinateNoteShort =
        " (writable as doubleTap(x:, y:) — see the first note)"

    /// 座標どうしの drag の DSL の形は `swipePointToPoint`(docs/commands.md)。tap の note を流用すると
    /// 別の操作(タップ)が書かれる。press(動かす前の静止)は swipePointToPoint に対応が無い
    static let dragCoordinateNote =
        " (writable as swipePointToPoint(startX:startY:endX:endY:) — fine while exploring, but replace it"
        + " with a selector before keeping it in a scenario: a layout change makes it hit something else)"
    static let dragCoordinateNoteShort =
        " (writable as swipePointToPoint — see the first note)"

    /// 長押しの座標形は `tap(x:, y:, holdSeconds:)` —— **holdSeconds を省くとただの tap になる**ので、
    /// tap の note をそのまま出すと holdSeconds が消えたシナリオ行が書かれる。**maxGestureSeconds を
    /// 上書きしていたら同じく落とさない** —— 落とすと既定10秒を超える長押しが書き写した先で断られる
    static func coordinateHoldReproductionNote(holdSeconds: Double, maxGestureSeconds: Double? = nil) -> String {
        " (writable as tap(x:, y:, holdSeconds: \(FTSeconds.format(holdSeconds))\(Self.maxGestureSecondsArgSuffix(maxGestureSeconds))) — fine while"
            + " exploring, but replace it with a selector before keeping it in a scenario:"
            + " a layout change makes it hit something else)"
    }
    static func coordinateHoldReproductionNoteShort(holdSeconds: Double, maxGestureSeconds: Double? = nil) -> String {
        " (writable as tap(x:, y:, holdSeconds: \(FTSeconds.format(holdSeconds))\(Self.maxGestureSecondsArgSuffix(maxGestureSeconds))) — see the first note)"
    }
    /// `, maxGestureSeconds: X` の断片(無ければ空文字)。座標形の複数の reproduction note が共有する
    static func maxGestureSecondsArgSuffix(_ value: Double?) -> String {
        value.map { ", maxGestureSeconds: \(FTSeconds.format($0))" } ?? ""
    }

    /// 溜まっているプロファイル警告を先頭に付けて1度だけ吐き出す
    func withPendingWarnings(_ body: String, args: [String: Any]) -> String {
        let key = Self.sessionKey(args)
        guard let warnings = pendingWarnings.removeValue(forKey: key), !warnings.isEmpty
        else { return body }
        return warnings.joined(separator: "\n") + "\n" + body
    }

    /// 繰り返し出る注記を初回だけ満額にする(F-6)。**通すのは dispatch 経由の
    /// 応答組み立てだけ**にすること — static 関数そのものは short/full を知らないまま変えない
    /// (テストの独立性を保つ: 同じ static 関数を単体で呼ぶテストは常に満額の文を見る)。
    /// **full/short は @autoclosure**: 呼び出し側は素の式を渡すだけでよく、
    /// 選ばれなかった側は評価されない(full/short とも重い計算のことがある —— 実測
    /// unlabeledClickablesNote 等で1本 29〜116ms)
    func once(_ key: String, full: @autoclosure () -> String, short: @autoclosure () -> String) -> String {
        explainedNotes.insert(scopedNoteKey(key)).inserted ? full() : short()
    }

    /// 鍵をデバイス(`noteScope`)ごとに分ける(宣言は MCPServer.noteScope)
    private func scopedNoteKey(_ key: String) -> String { noteScope + "|" + key }

    /// そのデバイスの `once` 系の鍵を忘れる(ft_launch / ft_clear_app_data の入口で呼ぶ)。サーバはプロセスの寿命で鍵を
    /// 持つので、前の呼び手(別のエージェント)が初出を見ていると、次の呼び手は初出を見ないまま「初出の注記を見よ」を受け取る
    /// (実測: 2回目の計測の最初の操作から短縮形だった)。起動・データ消去は新しい探索の始まりなので、そこで数え直す
    func resetOnceNotes(forScope scope: String) {
        explainedNotes = explainedNotes.filter { !$0.hasPrefix(scope + "|") }
        lastRepeatedNotes[scope] = nil
    }

    /// 「この鍵は初出か」だけを返す `once` の同型。本文の2形を持たない注記
    /// (見出しそのものを短縮する類)が使う。**鍵の名前空間は `once` と共有**
    func firstTime(_ key: String) -> Bool {
        explainedNotes.insert(scopedNoteKey(key)).inserted
    }

    /// デバイスで分けない版(宛先の記憶の注記。鍵が宛先を含み、`noteScope` が決まる前に呼ばれるので
    /// scopedNoteKey を通すと直前の呼び出しのデバイスで記録され、同じ注記が2回目にも出る)
    func firstTimeInSession(_ key: String) -> Bool {
        explainedNotes.insert(key).inserted
    }

    /// `once` を「注記が空のときはキーを消費しない」形にした版。full が空の画面で先に呼ぶと、
    /// その画面には何も出ないのにキーだけ記録され、次に本当に出た画面(初出のはず)が
    /// 短縮形になってしまう。truncatedLabelNote/unlabeledClickablesNote/ambiguousLabelsNote/
    /// duplicateIDsNote が共有する。
    ///
    /// **closure 形**: 呼び手はどちらを出すかだけを決める1つの render を渡し、
    /// これが**1回だけ**評価される —— 旧実装(full:/short: の2引数)は空判定のため full を
    /// 必ず評価し、初出でないときは short も評価していた(定常状態で二重評価。full/short とも
    /// 重い計算のことがある)。空判定は「実際に表示する側」の結果で行う: これらの note 関数は
    /// いずれも `guard !xxx.isEmpty else { return "" }` を abbreviated 分岐より手前に持つので、
    /// 空かどうかは abbreviated の値に依らない
    func onceNonEmpty(_ key: String, render: (_ abbreviated: Bool) -> String) -> String {
        let abbreviated = explainedNotes.contains(scopedNoteKey(key))
        let rendered = render(abbreviated)
        guard !rendered.isEmpty else { return "" }
        if !abbreviated { explainedNotes.insert(scopedNoteKey(key)) }
        return rendered
    }

    /// stdout は JSON-RPC 専用(混ぜるとクライアントのパースが壊れる)。診断は必ず stderr へ
    static func logStderr(_ message: String) {
        ConsoleOut.err("[fleetest-mcp] " + message)
    }

}

/// call() 1 回の中で「畳み込みがランナーを起動し直した」かの印。閉包(畳み込み)と応答の組み立ての間で受け渡すだけ
/// (呼び出しごとに作る = 同じ呼び出しの中でしか触らない)
final class BridgeStartedInThisCall {
    var started = false

    func prepended(to content: [[String: Any]]) -> [[String: Any]] {
        started ? [["type": "text", "text": MCPServer.bridgeStartedForUDIDNote]] + content : content
    }
}
