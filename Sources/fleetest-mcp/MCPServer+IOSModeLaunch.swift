// ft_launch の iosMode: モードの決定・組み替え。本体の起動は `launchOnCurrentComposition`。
// 入口の分け方は `IOSModeDecision.launchScope`(純粋関数)、profile の自アプリの決め方は `IOSModeDecision.decide`。
// **他のツールは iosMode を受けない**(`iosModeOnOtherToolRefusal`)。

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
        let hasProfile = args["profile"] != nil
        // profile 無しは常に xcuitest。inapp-boost は何もする前に(ブリッジにも触れずに)断る
        let facts: ProfileIOSFacts?
        if !hasProfile { facts = nil }
        else if let seamFacts = iosModeSeam?.profileFacts { facts = seamFacts }
        else { facts = await Self.profileIOSFacts(args: args) }
        let scope = IOSModeDecision.launchScope(hasProfile: hasProfile, bundleID: bundleID,
                                                profileAppBundleID: facts?.appBundleID, requested: requested)
        switch scope {
        case .refused(let refusal):
            throw MCPError(refusal)
        case .profileApp:
            return try await launchWithProfileMode(args, bundleID: bundleID, requested: requested, physical: facts?.physical,
                                               profileMode: facts?.mode)
        case .xcuitestOnly:
            // 自アプリでない profile の起動は今の構成のまま(モードを触らない。iosMode: "xcuitest" の明示も同じ = 別のアプリは
            // どの構成でも XCUITest で動くので、明示を設定に写すと自アプリの次の省略まで xcuitest に変わる)
            if requested != nil, try await driver(args) is AndroidDriver {
                throw MCPError("iosMode is an iOS setting — this target is Android. Nothing was launched.")
            }
            return try await launchOnCurrentComposition(args)
        }
    }

    /// 起動の応答の末尾に、次の手をまとめるかを問う1行。サーバは依頼文を見られないので判断はエージェントに委ねる。
    /// 起動の直後 = 次の手を決める直前に必ず読まれる場所(Bench で手順を名指しした課題のまとめる率 4/10 → 8/10。DR-357)。
    /// ft_batch の `launch:` からの起動は ftLaunch を直接呼ぶので付かない(既にまとめている)
    static let batchHintAfterLaunch = "Next: if the request already names the next steps (\"open General, then About\") or this screen "
        + "shows their targets, send them as ONE ft_batch, not one ft_tap per step."

    static func appendingBatchHint(_ content: [[String: Any]]) -> [[String: Any]] {
        content + [["type": "text", "text": batchHintAfterLaunch]]
    }

    static let physicalDeviceReason = "inapp-boost is available for Simulators only (a physical device cannot be injected through MCP)"

    static func explicitInAppBoostRefusal(reason: String) -> String {
        "iosMode \"inapp-boost\" cannot be built here: \(reason). Nothing was launched. Use iosMode: \"xcuitest\", or fix the cause first."
    }

    /// `discardedState`: 捨てるものが実際にあったときだけ「記憶と ref を捨てた」と言う
    static func modeSwitchedNote(from: String, to: String, discardedState: Bool) -> String {
        "iOS mode switched from \(from) to \(to)"
            + (discardedState ? " — this device's session memory and refs were discarded; take a fresh ft_snapshot.\n" : ".\n")
    }

    /// `physical` = 実機(明示しても必ず断られるので、「明示すれば誤りにできる」と案内しない)
    static func modeFallbackNote(reason: String, physical: Bool) -> String {
        "ℹ️ inapp-boost (the profile's mode for its own app) could not be built: \(reason). Running through XCUITest instead"
            + (physical ? ".\n" : "; pass iosMode: \"inapp-boost\" to make this an error instead of a fallback.\n")
    }

    static func resumeStaysOnXCUITestNote(reason: String?) -> String {
        "ℹ️ resume keeps the running app as it is and never relaunches it" + (reason.map { " (\($0))" } ?? "")
            + ", so it stays on XCUITest. Launch without resume to switch to inapp-boost.\n"
    }

    /// profile の iOS の台が実機か・プロファイルの iOS アプリの bundleID・プロファイルの iosMode(読めなければ nil)。ブリッジを触る前の門に使う
    static func profileIOSFacts(args: [String: Any]) async -> ProfileIOSFacts? {
        guard let profile = args["profile"] as? String else { return nil }
        let projectName = args["project"] as? String
        return await offPool {
            guard let project = try? ScenarioHost.project(named: projectName),
                  let resolved = try? ProfileResolver.resolve(project: project, runName: profile) else { return nil }
            let device = resolved.splitByMachine().0.first { $0.platform == "ios" }
            return (device?.spec.isPhysical, resolved.apps["ios"]?.bundleID, device?.spec.mode)
        }
    }

    private func hasDiscardableState(_ key: String) -> Bool {
        lastSnapshots[key] != nil || refGenerations[key] != nil || drivers[key] != nil
    }

    // MARK: - profile 指定(供給側がモードを組む)

    private func launchWithProfileMode(_ args: [String: Any], bundleID: String, requested: String?,
                                       physical: Bool?, profileMode: String?) async throws -> [[String: Any]] {
        let key = Self.sessionKey(args)
        let previous = iosModes[key]
        let resumes = args["resume"] as? Bool == true
        let availability: IOSModeDecision.Availability
        if physical == true {
            availability = .unavailable(Self.physicalDeviceReason)
        } else {
            availability = .available
        }
        let decision = IOSModeDecision.decide(requested: requested, previous: previous, profileMode: profileMode,
                                              availability: availability)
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
            let reason = iosModes[key]?.fallbackReason ?? decision.fallbackReason ?? "the supply built the XCUITest bridge only"
            if decision.setting.explicit {
                forgetDeviceState(key)
                restore()
                throw MCPError(Self.explicitInAppBoostRefusal(reason: reason))
            }
            notes += resumes ? Self.resumeStaysOnXCUITestNote(reason: reason) : Self.modeFallbackNote(reason: reason, physical: physical == true)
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
}
