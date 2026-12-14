// DriverError+Undelivered.swift
// ブリッジが届けていないと構造化して返した断り(`staleRef` / `systemAlertBlocked`)か。撃ち直してよい根拠の全体は CLAUDE.md「失敗の記録と操作の規律」

import Foundation

extension DriverError {
    /// 引き直してよいかの判定。**staleRef だけ**(ブリッジが何も撃っていないと保証した断り)。
    /// 他のエラーは届いたかもしれない操作の失敗を含むので撃ち直さない(届いたか分からない操作は撃ち直さない方針)
    static func isRetryableStaleRef(_ error: Error) -> Bool {
        if case DriverError.staleRef? = error as? DriverError { return true }
        return false
    }

    /// システムアラートに遮られ、ブリッジが届けていないと確定した断りか(`DriverError.systemAlertBlocked`)。
    /// 撃ち直すのは登録がある回だけ(呼び手が `systemAlertWatchlist.isWatching` を見る)—— 登録の無いアラートは閉じない
    static func isUndeliveredBySystemAlert(_ error: Error) -> Bool {
        if case DriverError.systemAlertBlocked? = error as? DriverError { return true }
        return false
    }
}
