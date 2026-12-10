// `api start-all-devices --restart-machine <machine>` の計画(純関数)。Scripts/regress.py の定期の起動し直し(DR-307)が撃つ。
// 契約: --restart-machine を渡した呼び出しは「指定した機械の、そのプロファイルの実機以外の動いている台を down→up する」だけ ——
// 止まっている台を起こさない・指定しない機械へ中継しない(プロファイルには回帰に加わらない機械の台も載る = 起こすと他の利用者の台を奪う)。
// 台の名前は機械をまたいで重なるので、中継の引数は指定した機械にだけ渡す(全機械へ一律に渡すと同名の台を起動し直す)。
// 使用中の台は止める前の門(DeviceBooter.shutdownOne の deviceInUseRefusal)が断る。
import FTCore

enum StartAllRestartPlan {
    struct Plan: Equatable {
        /// 手元(または子 = `--device-machine local` の自分)の台を起動し直すか
        let local: Bool
        /// 中継する機械(remoteMachines の順)。子へは `--restart-machine local` を渡す
        let remote: [String]
        /// このプロファイルに台が無い機械(何もしない。呼び手が1行言う)
        let unknown: [String]
    }

    /// requested は `--restart-machine` の値。"local" が手元。remoteMachines は `RemoteDeviceFanout.remoteMachines`
    /// (子では [] = 入れ子で中継しない)
    static func decide(requested: [String], remoteMachines: [String]) -> Plan {
        let wanted = Set(requested.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        let local = wanted.contains(DeviceMachineGrouping.localDisplayName)
        let remote = remoteMachines.filter { wanted.contains($0) }
        let unknown = wanted.subtracting(remote).subtracting([DeviceMachineGrouping.localDisplayName]).sorted()
        return Plan(local: local, remote: remote, unknown: unknown)
    }

    /// 起動し直す台だけの名簿と、動いていないので外した台の名前。実機を除く(実機の「起動」はブリッジの供給で、端末は止まらない)。
    /// **動いていない台を残さない** —— 起動し直しの項目は止める処理が「already stopped」で戻った後に無条件で起動するので、
    /// 残すと利用者が止めた台・落ちていた台を起こす。isRunning は `DeviceBooter.runningDescription(...) != nil`
    static func restartRoster(_ roster: DeviceRoster, isRunning: (DeviceSpec, String) -> Bool)
        -> (roster: DeviceRoster, notRunning: [String]) {
        var notRunning: [String] = []
        func keep(_ devices: [DeviceSpec]?, _ platform: String) -> [DeviceSpec] {
            (devices ?? []).filter { spec in
                guard !spec.isPhysical else { return false }
                if isRunning(spec, platform) { return true }
                notRunning.append(spec.name)
                return false
            }
        }
        let ios = keep(roster.ios?.devices, "ios")
        let android = keep(roster.android?.devices, "android")
        return (DeviceRoster(ios: ios.isEmpty ? nil : DeviceRosterList(devices: ios),
                             android: android.isEmpty ? nil : DeviceRosterList(devices: android)), notRunning)
    }

    /// 中継で機械ごとに足す引数(指定した機械だけ)
    static func machineArgs(_ plan: Plan) -> [String: [String]] {
        Dictionary(uniqueKeysWithValues: plan.remote.map {
            ($0, ["--restart-machine", DeviceMachineGrouping.localDisplayName])
        })
    }
}
