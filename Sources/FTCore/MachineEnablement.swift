// MachineEnablement.swift
// 設定タブの「マシン有効」(登録簿 `remoteHosts[].enabled` と手元の `LocalConfig.localMachineEnabled`)
// から、**プロファイル駆動の振り分けで配らない機械**を決める純粋ロジック。
//
// 効かせるのは「どの機械へ配るかをツールが決める」経路だけ(DeviceMachineRunner.plan・FleetRunner)。
// **明示の `--runner` には効かせない** —— 機械分担・フリートの子は必ず `--runner <machine|local>` で
// 起こされ、ランナー機の上でも `--runner local` で走る。ここで断ると配った先で自分の run を止める。

import Foundation

public enum MachineEnablement {
    /// その実行だけ外す機械(カンマ区切りの表示名)。登録簿を書き換えずに1回の実行から機械を外す口
    /// (回帰・陽性対照のスクリプトが `--exclude-machine` から立てる)。子の fleetest へは環境ごと継がれる
    public static let excludeEnvironmentKey = "FT_EXCLUDE_MACHINES"

    /// 環境で外した機械。**登録簿に無い名前は断る** —— 綴りの誤りを黙って通すと、外したつもりの機械へ配る
    public static func excludedByEnvironment(_ environment: [String: String], config: LocalConfig) throws -> Set<String> {
        let names = (environment[excludeEnvironmentKey] ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let known = Set((config.remoteHosts ?? []).map(\.machine)).union([DeviceMachineGrouping.localDisplayName])
        let unknown = names.filter { !known.contains($0) }
        if !unknown.isEmpty {
            throw MachineEnablementError.unknownExcludedMachines(unknown, known: known.sorted())
        }
        return Set(names)
    }

    /// 無効な機械の表示名の集合(手元は `DeviceMachineGrouping.localDisplayName`)= 設定タブで切った機械 + 環境で外した機械
    public static func disabledMachines(config: LocalConfig, environment: [String: String]) throws -> Set<String> {
        var result = Set((config.remoteHosts ?? []).filter { !$0.isEnabled }.map(\.machine))
        if config.localMachineEnabled == false {
            result.insert(DeviceMachineGrouping.localDisplayName)
        }
        return result.union(try excludedByEnvironment(environment, config: config))
    }

    /// デバイスを有効な機械のものと無効な機械のものに分ける。excluded は無効で外した機械(出現順・重複なし)
    public static func partition(
        _ devices: [RunDeviceMachine], disabled: Set<String>
    ) -> (kept: [RunDeviceMachine], excludedMachines: [String]) {
        var kept: [RunDeviceMachine] = []
        var excluded: [String] = []
        for device in devices {
            let label = DeviceMachineGrouping.display(device.machine)
            if disabled.contains(label) {
                if !excluded.contains(label) { excluded.append(label) }
            } else {
                kept.append(device)
            }
        }
        return (kept, excluded)
    }

    /// 無効で外した機械を知らせる1行。外した理由(設定タブ / 環境)を機械ごとに言う
    public static func skippedNotice(_ machines: [String], environment: [String: String]) -> String {
        "→ Skipping disabled machine(s): " + reasons(machines, environment: environment)
    }

    /// 配れる機械が1つも残らなかったときの文言
    public static func allDisabledMessage(_ machines: [String], subject: String, environment: [String: String]) -> String {
        "every machine that \(subject) is disabled: " + reasons(machines, environment: environment)
            + " — turn \"Machine enabled\" back on in the monitor's Settings tab or drop the machine from "
            + "\(excludeEnvironmentKey), or pass --runner <machine> to run there explicitly"
    }

    private static func reasons(_ machines: [String], environment: [String: String]) -> String {
        let byEnvironment = Set((environment[excludeEnvironmentKey] ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        let excluded = machines.filter { byEnvironment.contains($0) }
        let turnedOff = machines.filter { !byEnvironment.contains($0) }
        var parts: [String] = []
        if !turnedOff.isEmpty {
            parts.append(turnedOff.joined(separator: ", ") + " (\"Machine enabled\" is off in the monitor's Settings tab)")
        }
        if !excluded.isEmpty {
            parts.append(excluded.joined(separator: ", ") + " (excluded for this run by \(excludeEnvironmentKey))")
        }
        return parts.joined(separator: "; ")
    }
}

public enum MachineEnablementError: Error, LocalizedError, Equatable {
    case unknownExcludedMachines([String], known: [String])

    public var errorDescription: String? {
        switch self {
        case let .unknownExcludedMachines(names, known):
            return "\(MachineEnablement.excludeEnvironmentKey) names machine(s) that are not registered: "
                + names.joined(separator: ", ") + " (registered: " + known.joined(separator: ", ") + ")"
        }
    }
}
