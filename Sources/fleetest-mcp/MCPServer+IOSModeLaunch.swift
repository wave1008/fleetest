// ft_launch の iosMode: モードの決定・組み替え・巻き戻し。本体の起動は `launchOnCurrentComposition`。
// 決め方は `IOSModeDecision`(純粋関数)。**他のツールは iosMode を受けない**(`iosModeOnOtherToolRefusal`)。

import Foundation
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    func ftLaunch(_ args: [String: Any]) async throws -> [[String: Any]] {
        let bundleID = try Self.requiredStringArgument(args, "bundleId")
        if let refusal = Self.bridgeSelfRefusal(tool: "ft_launch", bundleID: bundleID) { throw MCPError(refusal) }
        // 再帰(組み替え後の起動・フォールバック)はモードの決定を飛ばす
        if args[Self.skipsModeUpgrade] != nil { return try await launchOnCurrentComposition(args) }
        let requested = args["iosMode"] as? String
        let isSpringBoard = bundleID == Self.springboardBundleID
        // SpringBoard は注入できない = 何も決めずに今の構成で attach。明示の inapp-boost だけ、ブリッジを触る前に断る
        if isSpringBoard {
            if requested == IOSMode.inappBoost { throw MCPError(Self.explicitInAppBoostRefusal(reason: Self.springBoardReason)) }
            if requested == nil { return try await launchOnCurrentComposition(args) }
        }
        if args["profile"] != nil {
            return try await launchWithProfileMode(args, bundleID: bundleID, requested: requested, isSpringBoard: isSpringBoard)
        }
        return try await launchWithDirectMode(args, bundleID: bundleID, requested: requested, isSpringBoard: isSpringBoard)
    }

    static let springBoardReason = "SpringBoard cannot be injected"
    static let physicalDeviceReason = "inapp-boost is available for Simulators only (a physical device cannot be injected through MCP)"

    static func explicitInAppBoostRefusal(reason: String) -> String {
        "iosMode \"inapp-boost\" cannot be built here: \(reason). Nothing was launched. Use iosMode: \"xcuitest\", or fix the cause first."
    }

    /// `discardedState`: 捨てるものが実際にあったときだけ「記憶と ref を捨てた」と言う
    static func modeSwitchedNote(from: String, to: String, discardedState: Bool) -> String {
        "iOS mode switched from \(from) to \(to)"
            + (discardedState ? " — this device's session memory and refs were discarded; take a fresh ft_snapshot.\n" : ".\n")
    }

    static func modeFallbackNote(reason: String) -> String {
        "ℹ️ inapp-boost (the default mode) could not be built: \(reason). Running through XCUITest instead;"
            + " pass iosMode: \"inapp-boost\" to make this an error instead of a fallback.\n"
    }

    static func resumeStaysOnXCUITestNote(reason: String?) -> String {
        "ℹ️ resume keeps the running app as it is and never relaunches it" + (reason.map { " (\($0))" } ?? "")
            + ", so it stays on XCUITest. Launch without resume to switch to inapp-boost.\n"
    }

    /// profile の iOS の台が実機か(分からなければ nil)。ブリッジを触る前の門に使う
    static func profileTargetsPhysicalIOS(args: [String: Any]) async -> Bool? {
        guard let profile = args["profile"] as? String else { return nil }
        let projectName = args["project"] as? String
        return await offPool {
            guard let project = try? ScenarioHost.project(named: projectName),
                  let resolved = try? ProfileResolver.resolve(project: project, runName: profile) else { return nil }
            return resolved.splitByMachine().0.first { $0.platform == "ios" }?.spec.isPhysical
        }
    }

    private func hasDiscardableState(_ key: String) -> Bool {
        lastSnapshots[key] != nil || refGenerations[key] != nil || drivers[key] != nil
    }

    // MARK: - profile 指定(供給側がモードを組む)

    private func launchWithProfileMode(_ args: [String: Any], bundleID: String, requested: String?,
                                       isSpringBoard: Bool) async throws -> [[String: Any]] {
        let key = Self.sessionKey(args)
        let previous = iosModes[key]
        let resumes = args["resume"] as? Bool == true
        let availability: IOSModeDecision.Availability
        if isSpringBoard {
            availability = .unavailable(Self.springBoardReason)
        } else if await Self.profileTargetsPhysicalIOS(args: args) == true {
            availability = .unavailable(Self.physicalDeviceReason)
        } else {
            availability = .available
        }
        let decision = IOSModeDecision.decide(requested: requested, previous: previous, availability: availability)
        if let refusal = decision.refusal { throw MCPError(refusal) }
        // 今ある構成が欲しいモードと違えば組み直す(ft_launch の前に XCUITest で答えていた場合を含む)。設定は残す
        let wantedBridge = IOSMode.primaryBridge(forMode: decision.runMode)
        var discarded = false   // 実際に捨てた回だけ true(捨てていないのに「捨てた」と言わない)
        // 端末の記憶(udid)は残す: 門(in-app が今答えているか)が udid で問い合わせる
        if let actual = bridges[key], actual != wantedBridge, actual != "android" {
            discarded = hasDiscardableState(key)
            // **udid は設定の有無に関わらず戻す**(forgetDeviceState が残すのは設定がある鍵だけ。ft_launch の前に XCUITest で
            // 答えた鍵には設定が無く、udid まで消えると門が udid 無しで問い、生きている in-app を見落として resume が XCUITest に落ちた)
            let sameDeviceUDID = udids[key] ?? nil
            forgetDeviceState(key, keepingIOSMode: true)
            if let sameDeviceUDID, (udids[key] ?? nil) == nil { udids[key] = sameDeviceUDID }
        }
        iosModes[key] = decision.setting
        func restore() { iosModes[key] = previous }
        let launchDriver: AppDriver
        do { launchDriver = try await driver(args) } catch { restore(); throw error }
        // 供給で profile の台が入れ替わっていた(keyChangedDevice が設定ごと捨てる)なら、この ft_launch が決めた設定を書き戻す
        // (捨てたままだと、起動した台が以後「No ft_launch yet」になり ft_status もモードを言わない)
        if iosModes[key] == nil { iosModes[key] = decision.setting }
        if launchDriver is AndroidDriver {
            restore()
            if requested != nil { throw MCPError("iosMode is an iOS setting — this profile's device is Android. Nothing was launched.") }
            return try await launchOnCurrentComposition(args)
        }
        var notes = decision.switchedFrom.map { Self.modeSwitchedNote(from: $0, to: decision.setting.mode, discardedState: discarded) } ?? ""
        if decision.setting.mode == IOSMode.inappBoost, bridges[key] != "inapp" {
            let reason = iosModes[key]?.fallbackReason ?? "the supply built the XCUITest bridge only"
            if decision.setting.explicit {
                forgetDeviceState(key)
                restore()
                throw MCPError(Self.explicitInAppBoostRefusal(reason: reason))
            }
            notes += resumes ? Self.resumeStaysOnXCUITestNote(reason: reason) : Self.modeFallbackNote(reason: reason)
        }
        do {
            return Self.prependingText(notes, to: try await launchOnCurrentComposition(withoutRetry(args)))
        } catch {
            // inapp-boost の起動に失敗(注入が通らない等)。既定なら XCUITest で組み直して続ける・明示なら断る。
            // **起動そのものが通っていたら巻き戻さない**(後段の snapshotAfter 等の失敗。巻き戻すと注入済みのアプリを起動し直す)
            guard bridges[key] == "inapp" else { throw error }
            if let port = connectedPorts[key], let udid = udids[key] ?? nil,
               await injectedBridgeAnswers(port: port, udid: udid, bundleID: bundleID, repoRoot: try? RepoRoot.find()) {
                throw error
            }
            // resume の activate は届いたか分からない操作 = 組み直して撃ち直さない(元のエラーをそのまま返す)
            if resumes {
                restore()
                throw error
            }
            let setting = decision.setting
            if setting.explicit {
                forgetDeviceState(key)
                restore()
                throw MCPError("Could not launch \(bundleID) in inapp-boost mode (\(error.localizedDescription)); the app was not"
                    + " relaunched through XCUITest. Retry, or use iosMode: \"xcuitest\".")
            }
            iosModes[key] = IOSModeSetting(mode: IOSMode.xcuitest, explicit: false, fallbackReason: nil)
            forgetDeviceState(key, keepingIOSMode: true)
            do { _ = try await driver(args) } catch {
                iosModes[key] = setting
                throw error
            }
            iosModes[key] = IOSModeSetting(mode: setting.mode, explicit: setting.explicit,
                                           fallbackReason: error.localizedDescription)
            let result = try await launchOnCurrentComposition(withoutRetry(args))
            return Self.prependingText(notes + "Could not launch \(bundleID) in inapp-boost mode"
                + " (\(error.localizedDescription)) — launched it through XCUITest instead.\n", to: result)
        }
    }

    private func withoutRetry(_ args: [String: Any]) -> [String: Any] {
        var out = args
        out[Self.skipsModeUpgrade] = true
        return out
    }

    // MARK: - 直接指定(udid / port。ft_launch が注入して組む)

    private func launchWithDirectMode(_ args: [String: Any], bundleID: String, requested: String?,
                                      isSpringBoard: Bool) async throws -> [[String: Any]] {
        let key = Self.sessionKey(args)
        // 明示の inapp-boost で実機と分かっているなら、ブリッジを起こす前に断る
        if requested == IOSMode.inappBoost, Self.platformName(args) == "ios",
           let early = (args["udid"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) ?? (udids[key] ?? nil),
           await Self.offPool({ SimulatorCatalog.isPhysical(udid: early) }) == true {
            throw MCPError(Self.explicitInAppBoostRefusal(reason: Self.physicalDeviceReason))
        }
        // driver(args) は鍵のドライバを作るので、捨てる状態の有無は呼ぶ前に読む
        let hadDiscardableState = hasDiscardableState(key)
        let launchDriver = try await driver(args)
        if launchDriver is AndroidDriver {
            if requested != nil { throw MCPError("iosMode is an iOS setting — this target is Android. Nothing was launched.") }
            return try await launchOnCurrentComposition(args)
        }
        let udid = iosTargetUDID(key: key, args: args)
        let previous = iosModeSetting(key: key, udid: udid)
        let availability: IOSModeDecision.Availability
        if isSpringBoard {
            availability = .unavailable(Self.springBoardReason)
        } else if let udid, await Self.offPool({ SimulatorCatalog.isPhysical(udid: udid) }) == true {
            availability = .unavailable("a physical device needs the signed app package from a profile (pass profile)")
        } else {
            availability = .available
        }
        let decision = IOSModeDecision.decide(requested: requested, previous: previous, availability: availability)
        if let refusal = decision.refusal { throw MCPError(refusal) }
        let resumes = args["resume"] as? Bool == true
        // 組み替えで forgetDeviceState が走るのは、inapp-boost から戻す回と、resume でなく inapp-boost へ上げる回だけ
        let forgets = (decision.runMode == IOSMode.xcuitest && bridges[key] == "inapp")
            || (decision.runMode == IOSMode.inappBoost && !resumes && bridges[key] != "inapp")
        let discarded = hadDiscardableState && forgets
        var notes = decision.switchedFrom.map { Self.modeSwitchedNote(from: $0, to: decision.setting.mode, discardedState: discarded) } ?? ""
        // resume はアプリを起動し直さない = 注入し直せない。明示の inapp-boost で今が XCUITest なら、黙って続けず断る
        if resumes, decision.setting.explicit, decision.setting.mode == IOSMode.inappBoost, bridges[key] != "inapp" {
            throw MCPError("resume: true keeps the running app as it is and cannot inject the in-app bridge, so iosMode \"inapp-boost\""
                + " cannot be built with it. Launch without resume, or use iosMode: \"xcuitest\". Nothing was launched.")
        }

        if decision.runMode == IOSMode.xcuitest || resumes {
            var effective = withoutRetry(args)
            var switchBack: (session: DeviceSession?, targets: TargetMemory)?
            if decision.runMode == IOSMode.xcuitest, bridges[key] == "inapp" {
                // inapp-boost から XCUITest へ戻す。鍵は XCUITest のポートへ移る
                guard let xcuiPort = hybridFallbackPorts[key] ?? nil else {
                    throw MCPError("could not find this device's XCUITest bridge to switch back to — relaunch with port or udid.")
                }
                let oldPort = connectedPorts[key]
                switchBack = (sessions[key], captureTargetMemory())
                forgetDeviceState(key)
                if let oldPort { seenExplicitIOSPorts.remove(oldPort) }
                effective["port"] = Int(xcuiPort)
                effective["udid"] = nil
                effective[Self.deviceFromMemoryKey] = nil   // 印が残ると新しい宛先が名指しの記憶へ載らない
                rememberResolvedTarget(platform: "ios", args: effective, iosPort: xcuiPort, iosUDID: udid, androidSerial: nil)
            }
            if let reason = decision.fallbackReason { notes += Self.modeFallbackNote(reason: reason) }
            if resumes, makeDriver == nil, decision.runMode == IOSMode.inappBoost, bridges[key] != "inapp" {
                notes += Self.resumeStaysOnXCUITestNote(reason: "it was not started with the in-app bridge")
            }
            let newKey = Self.sessionKey(effective)
            iosModes[newKey] = decision.setting
            do {
                return Self.prependingText(notes, to: try await launchOnCurrentComposition(effective))
            } catch {
                if newKey == key {
                    // resume の組み直しで鍵が移っていたら、捨てた鍵に空のセッションを作らない
                    if sessions[key] != nil { iosModes[key] = previous }
                } else if let switchBack {
                    // 戻す起動に失敗: 捨てた inapp-boost のセッションを戻す(元のままのはずの端末を作り直しにしない)
                    sessions[newKey] = nil
                    sessions[key] = switchBack.session
                    restoreTargetMemory(switchBack.targets)
                }
                throw error
            }
        }

        // inapp-boost: 起動する前に在否を確かめる(注入先の in-app は門を素通しするので、ここで XCUITest 側の目で見る)
        SlowCallWatchdog.mark("checking the app is installed")
        let verdict = await installedVerdict(bundleID: bundleID, driver: launchDriver, args: args)
        if let refusal = Self.launchGuardDecision(verdict: verdict, isAndroid: false, bridge: "xcuitest", bundleID: bundleID) {
            throw MCPError(refusal)
        }
        switch try await inAppBoostUpgrade(bundleID: bundleID, args: args, current: launchDriver) {
        case .alreadyInApp:
            iosModes[key] = decision.setting
            return Self.prependingText(notes, to: try await launchOnCurrentComposition(withoutRetry(args)))
        case .unavailable(let reason):
            if let reason, decision.setting.explicit {
                throw MCPError(Self.explicitInAppBoostRefusal(reason: reason))
            }
            iosModes[key] = IOSModeSetting(mode: decision.setting.mode, explicit: decision.setting.explicit,
                                           fallbackReason: reason ?? decision.setting.fallbackReason)
            if let reason { notes += Self.modeFallbackNote(reason: reason) }
            let settled = try await settleOnXCUITestIfInApp(
                args: args, key: key, bundleID: bundleID, reason: reason ?? "this app could not be injected")
            return Self.prependingText(notes, to: try await launchOnCurrentComposition(withoutRetry(settled)))
        case .upgraded(let upgradedArgs, let rollback, let lock):
            // ProvisionLock は注入した起動が済むまで持つ(採番した空きポートを別プロセスに取らせない)。
            // 成否の判定と XCUITest での起動し直しの前に放す(長い処理の間ほかの供給を止めない)
            var upgraded = withoutRetry(upgradedArgs)
            // udid は渡さない: 新しい in-app のポートはまだ待ち受けておらず、udid との照合で断られる
            upgraded["udid"] = nil
            iosModes[rollback.newKey] = decision.setting
            do {
                let launched = try await launchOnCurrentComposition(upgraded, afterLaunch: { lock?.release() })
                lock?.release()
                return Self.prependingText(notes, to: launched)
            } catch {
                lock?.release()
                // 起動そのものが通っていたら巻き戻さない(後段の snapshotAfter 等の失敗)
                if await injectedBridgeAnswers(rollback, bundleID: bundleID) { throw error }
                let stopped = await rollBackInAppBoostUpgrade(rollback, bundleID: bundleID)
                if decision.setting.explicit {
                    throw MCPError("Could not launch \(bundleID) in inapp-boost mode (\(error.localizedDescription))."
                        + (stopped ? " The injected app was stopped; nothing was relaunched through XCUITest." : " Nothing was relaunched through XCUITest.")
                        + " Retry, or use iosMode: \"xcuitest\".")
                }
                iosModes[rollback.key] = decision.setting
                iosModes[rollback.key]?.fallbackReason = error.localizedDescription
                let settled = try await settleOnXCUITestIfInApp(
                    args: args, key: rollback.key, bundleID: bundleID, reason: error.localizedDescription)
                let result = try await launchOnCurrentComposition(withoutRetry(settled))
                return Self.prependingText(notes + "Could not launch \(bundleID) in inapp-boost mode (\(error.localizedDescription))"
                    + " — launched it through XCUITest instead.\n", to: result)
            }
        }
    }

    /// XCUITest で続ける前に: この鍵がまだ in-app 合成(HybridFallbackDriver)なら、そのまま起動すると
    /// bridge が inapp のまま「XCUITest で続ける」と言い、in-app の注意書き・記録が付く。XCUITest の構成へ組み直した宛先を返す。
    /// **同じアプリでも組み直す**(upgrade が .alreadyInApp より前で .unavailable を返す回 = simctl の一時的な失敗等。残すと注入付きで起動しながら
    /// 「XCUITest で続ける」と言う)
    private func settleOnXCUITestIfInApp(args: [String: Any], key: String, bundleID: String,
                                                reason: String) async throws -> [String: Any] {
        guard bridges[key] == "inapp", drivers[key] is HybridFallbackDriver else {
            return args
        }
        return try await rebuildOnXCUITest(args: args, key: key, reason: reason).args
    }
}
