// --profile 無しで Android を撃つ CLI の経路(run / api run の直接指定・手動駆動のサブコマンド)の宛先。
// serial 省略時は接続中の1台を採り、複数・0台は断る(素の `AndroidDriver(serial: nil)` は adb を -s 無しで撃ち、
// 複数台つながっていると "more than one device/emulator" が生で出た)。
// 判定と文言は `AndroidTargetResolution` / `AndroidSerialResolver` の1箇所。ここは `AndroidTargetError` を
// `ValidationError` へ包むだけ(`names` = その呼び手が受ける引数名: run は .cliRun・手動駆動は .cliManual)

import ArgumentParser
import FTAndroid
import FTBridgeClient
import FTCore

enum DirectAndroidSerial {
    static func resolve(explicit: String?, names: TargetArgumentNames) throws -> String {
        do {
            return try AndroidTargetResolution.serial(explicit: explicit, names: names, log: { ConsoleOut.err($0) })
        } catch let error as AndroidTargetError {
            throw ValidationError(error.message(names))
        }
    }
}

/// 直指定の台の条件(`DirectRunDeviceGate`)へ渡す Android の実機かどうか(`fleetest run` の逐次と `api run` の runDirect が共有)。
/// 宣言の無いシナリオでは読まない(TCP の adb なら端末へ1往復するので)。iOS は nil
enum DirectAndroidPhysical {
    static func of(_ connection: DriverConnection, requirements: DeviceRequirementSet?) -> Bool? {
        guard connection.platform == "android", let requirements, !requirements.isEmpty, let serial = connection.serial else { return nil }
        return AndroidPhysicalness.resolve(serial: serial)
    }
}

/// 直指定の台の観測した性質(foldable・homeButton・OS・機種)。`DirectRunDeviceGate` が接続から言えない性質を埋める。
/// **プロファイルの経路と同じ関数**(`DeviceTraitsObservation.serialTraits` = `AndroidDeviceTraits` / `portTraits` = `IOSPhysicalDeviceTraits`)を呼ぶ。
/// 宣言の無いシナリオでは読まない(adb・devicectl へ往復するので)。Simulator の `--port` は読まない = 読めない性質は unreadable のまま
enum DirectObservedTraits {
    static func of(_ connection: DriverConnection, requirements: DeviceRequirementSet?) -> DeviceTraits? {
        guard let requirements, !requirements.isEmpty else { return nil }
        if connection.platform == "android" {
            return connection.serial.flatMap { DeviceTraitsObservation.serialTraits(serial: $0) }
        }
        guard connection.platform == "ios", connection.physical, let udid = connection.udid else { return nil }
        return DeviceTraitsObservation.portTraits(udid: udid, physical: true, simctlJSON: nil,
                                                  physicalDevices: try? IOSPhysicalDeviceCatalog.devices())
    }
}
