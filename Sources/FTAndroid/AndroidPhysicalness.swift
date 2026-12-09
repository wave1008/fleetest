// Android の台が実機か。判定はここ1か所(直指定の台の条件・プロファイル作成・MCP・シナリオ実行バイナリ・ブリッジの失敗文が共有)。
// serial の形で決まるもの(`emulator-*` = Emulator・`host:port` 以外 = USB の実機)は形で、`host:port`(TCP の adb)は端末の申告
// `ro.kernel.qemu` で決める(実測: Android 17 の Emulator を `adb connect 127.0.0.1:5555` でつなぐと TCP 越しでも "1"・
// Pixel 4a / 3a は空)。読めなければ nil = 呼び手が安全な側を選ぶ。読めた答えだけプロセスの間控える(失敗を控えると一時の不通で一生読めない)
// 控えを捨てるのは切断を観測する MCP だけ。run のプロセスは1回の実行の間なので、その間に同じ `host:port` へ別の台をつなぎ替えると古い答えのまま

import FTCore
import Foundation

public enum AndroidPhysicalness {
    /// 端末へ撃つ形。シナリオ実行バイナリからも撃つので `AdbPolicy.fixedCommands` と一字一句同じ(`AdbPolicyBuilderSyncTests`)
    public static let qemuPropertyCommand = ["shell", "getprop", "ro.kernel.qemu"]

    static let answers = LockedValue<[String: Bool]>([:])

    /// 端末へ聞かずに言える分だけ(serial の形か、前に読めた答え)。待ってはいけない経路(モニターの周期・失敗文の組み立て)が使う
    public static func known(serial: String) -> Bool? {
        DevicePicker.androidPhysicalnessFromSerialShape(serial) ?? answers.withLock { $0[serial] }
    }

    /// 控えを捨てる(切断を観測した呼び手。同じ `host:port` が次は別の台でありうる)
    public static func forget(serial: String) {
        _ = answers.withLock { $0.removeValue(forKey: serial) }
    }

    public static func resolve(serial: String) -> Bool? {
        if let shape = DevicePicker.androidPhysicalnessFromSerialShape(serial) { return shape }
        if let cached = answers.withLock({ $0[serial] }) { return cached }
        guard let adb = try? AndroidDriver.findADB(),
              let output = try? Shell.run([adb, "-s", serial] + qemuPropertyCommand,
                                          timeout: AndroidHealthProbe.adbTimeoutSeconds).outputIfSucceeded,
              let physical = fromQemuProperty(output) else { return nil }
        answers.withLock { $0[serial] = physical }
        return physical
    }

    /// `getprop ro.kernel.qemu` の出力(stderr が混ざる = `Shell.run`)。"1" = Emulator・空か "0" = 実機・それ以外は nil。
    /// adb のデーモンの行(`* daemon …`)は除く
    static func fromQemuProperty(_ output: String) -> Bool? {
        let lines = output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("*") }
        switch lines {
        case []: return true
        case ["0"]: return true
        case ["1"]: return false
        default: return nil
        }
    }
}
