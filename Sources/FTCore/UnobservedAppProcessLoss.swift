// 緑で終わったシナリオの終わりに、起こした対象アプリのプロセスが居ないときの警告(合否は変えない)の判定を1箇所に置く。
// 最後の操作の最中にアプリが落ちた回は、その後に読みが無ければ誰もプロセスの有無を見ずに緑で終わる(force-stop は crash バッファにも残らない)。

import Foundation

public enum UnobservedAppProcessLoss {

    /// `life == .launched`(起こして、その後このシナリオが止めていない)で、照会が「居ない」(false)と答えたときだけ true。
    /// 止めた後・未起動・居る・読めない(nil)は言わない
    public static func shouldWarn(passed: Bool, life: AppUnderTestLife, processRunning: Bool?) -> Bool {
        passed && life == .launched && processRunning == false
    }

    public static func notice(package: String) -> String {
        "the app process (\(package)) was not running when this scenario finished green (nothing in this scenario stopped it; why it went away was not measured). If the last steps acted on the app, check their effect with an assertion after them"
    }
}
