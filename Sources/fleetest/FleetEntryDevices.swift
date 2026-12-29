// `--fleet --split` のエントリが実際に使う台(RR-8)。

import FTCore
import Foundation

struct FleetEntryDevices {
    let platforms: Set<String>
    /// 台の条件(DR-237)の観測の口へ渡す台
    let entries: [DeviceMachineGrouping.CatalogEntry]

    /// **子の run と同じ規則で、エントリの `host` の機械の台だけに絞る**(`machineScopedDeviceFilter`)。プロファイル全体の台で
    /// 数えると、その機械に無い OS・台のシナリオを割り当て、子が対象外として飛ばして緑で終わる。
    /// `overrides` = 子へ渡す `--set` と同じ値。プロファイルはプロジェクト資産なので ssh せず手元で解決できる。
    /// その機械に台が1台も無ければ throw(子も同じ理由で断る)
    static func resolve(_ entry: FleetRunEntry, project: TestProject,
                        overrides: [String: RunProfileSetValue]) throws -> FleetEntryDevices {
        let target = DeviceMachineGrouping.display(MachineDispatch.normalize(entry.host))
        let (names, machine) = try machineScopedDeviceFilter(
            project: project, profile: entry.profile, targetMachine: target, overrides: overrides)
        let resolved = try ProfileResolver.resolve(project: project, runName: entry.profile, overrides: overrides)
            .filteringDevices(names: names, deviceMachine: machine)
        let all = ProfileResolver.runDeviceEntries(project: project, runProfileName: entry.profile, overrides: overrides)
        return FleetEntryDevices(
            platforms: Set(resolved.devices.map(\.platform)),
            entries: machine == nil ? all : all.filter { DeviceMachineGrouping.display($0.machine) == target })
    }
}
