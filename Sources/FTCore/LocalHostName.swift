// この Mac の名前。ロックの持ち主・発行者の照合に使う(同じ機械の別プロセスが同じ値を出すことが条件)

import Foundation

public enum LocalHostName {
    /// 照合用(小文字)。**`ProcessInfo.hostName` は使わない**: アドレスの逆引きで決まり、DNS と Bonjour の答えしだいで
    /// 呼ぶたびに変わる(`ldipc95.local` と `studio1`)= 自分が取ったロックを他人のものと読み、返せなかった
    public static var current: String { (raw ?? ProcessInfo.processInfo.hostName).lowercased() }

    /// カーネルが持つ名前(`hostname` の出力と同じ。大文字を含みうる)
    static var raw: String? {
        var buffer = [CChar](repeating: 0, count: 256)
        guard gethostname(&buffer, buffer.count - 1) == 0, buffer[0] != 0 else { return nil }
        return String(cString: buffer)
    }
}
