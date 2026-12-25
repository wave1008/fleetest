// SimulatorReboot.swift
// 描画の回復で Simulator を1台再起動する(shutdown → boot)。凍結の回復(供給のレーン)と run の途中の回復が共有する。

import FTBridgeClient
import FTCore
import Foundation

enum SimulatorReboot {
    /// true = 止まったことと起動し直したことの両方を確かめた。**どちらかを確かめられなければ false で、「戻った」と言わない**
    /// (起動済みの台への `ensureBooted` はすぐ返るので、止まっていない台を再起動した扱いにすると、直っていない台の印が消える)。
    /// 止まったと確かめられない台は起動もしない(CoreSimulator が詰まっていると起動の待ちが 600 秒 × 2 になる。
    /// 実際に落ちていれば、この後のブリッジの張り直しが起動する)
    static func reboot(
        udid: String, label: String, log: @escaping @Sendable (String) -> Void,
        shutdown: () async -> SimulatorShutdownObservation,
        boot: () throws -> Void
    ) async -> Bool {
        switch await shutdown() {
        case .stopped: break
        case .stillBooted:
            log("⚠️ \(label): could not shut the simulator down, so it was not rebooted")
            return false
        case .unreadable(let reason):
            log("⚠️ \(label): could not confirm that the simulator shut down (\(reason)), so it was not rebooted")
            return false
        }
        do {
            // boot 完了まで待つ(待たずに注入すると launch が失敗する)。同時起動の枠もここで掛かる
            try boot()
        } catch {
            log("⚠️ \(label): could not boot the simulator again — \(error.localizedDescription)")
            return false
        }
        log("✅ \(label): simulator is back")
        return true
    }

    static func reboot(udid: String, label: String, log: @escaping @Sendable (String) -> Void) async -> Bool {
        await reboot(udid: udid, label: label, log: log,
                     shutdown: { await SimulatorShutdownRetry.shutdown(udid: udid).observation },
                     boot: { try SimulatorBoot.ensureBooted(udid: udid, log: log) })
    }
}
