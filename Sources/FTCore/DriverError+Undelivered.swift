// DriverError+Undelivered.swift
// ブリッジが届けていないと構造化して返した断り(`staleRef` / `systemAlertBlocked`)か。撃ち直してよい根拠の全体は CLAUDE.md「失敗の記録と操作の規律」

import Foundation

extension DriverError {
    /// 引き直してよいかの判定。**staleRef だけ**(ブリッジが何も撃っていないと保証した断り)。
    /// 他のエラーは届いたかもしれない操作の失敗を含むので撃ち直さない(届いたか分からない操作は撃ち直さない方針)
    static func isRetryableStaleRef(_ error: Error) -> Bool {
        if case DriverError.staleRef? = error as? DriverError { return true }
        // 開く途中のメニューは木を撮り直すと押せる(整定後の撃ち直しで押せた)ので、clipped-out も1度は引き直す。恒久の切り取りは予算で尽きて失敗になる
        if case DriverError.clippedOut? = error as? DriverError { return true }
        return false
    }

    /// 引き直した断りに付ける注記(`stale-ref-retried` = 参照が古かった / `clipped-out-retried` = 切り取られていた)。
    /// 理由ごとに分けるのは、緑の run で「どの断りで引き直したか」を数え分けるため。引き直す対象でない断りは nil
    static func retriedNote(for error: Error) -> StepNote? {
        switch error as? DriverError {
        case .staleRef?: return .staleRefRetried
        case .clippedOut?: return .clippedOutRetried
        default: return nil
        }
    }

    /// システムアラートに遮られ、ブリッジが届けていないと確定した断りか(`DriverError.systemAlertBlocked`)。
    /// 撃ち直すのは登録がある回だけ(呼び手が `systemAlertWatchlist.isWatching` を見る)—— 登録の無いアラートは閉じない
    static func isUndeliveredBySystemAlert(_ error: Error) -> Bool {
        if case DriverError.systemAlertBlocked? = error as? DriverError { return true }
        return false
    }

    /// 普通のタップの失敗が、**届いたかもしれない**失敗か。`systemAlertPressMayHaveLanded` と違い、HTTP の番号だけでは「届いていない」と
    /// 言わない(4xx の意味はブリッジごとに違う)
    public static func tapMayHaveLanded(_ error: Error) -> Bool {
        if case DriverError.badResponse? = error as? DriverError { return true }
        return systemAlertPressMayHaveLanded(error)
    }

    /// システムアラートのボタンを押す1回のタップの失敗が、**届いたかもしれない**失敗か(true なら押し直さない = DR-136)。
    /// 押していないと言えるのは、送る前の失敗と、ランナーが答えた 4xx・503 だけ(`/systemui/tap` の断りはタップの前
    /// = `SystemAlertUnknownPressTests` がランナーのソースで固定。例外は `InterruptionGuard` が後から差し替える 422 で、XCTest が合成せずに
    /// 諦めた回 = MN-64.5)。500 は合成の途中の例外を含むので「かもしれない」側
    static func systemAlertPressMayHaveLanded(_ error: Error) -> Bool {
        guard let driverError = error as? DriverError else { return !isDefiniteDeliveryFailure(error) }
        switch driverError {
        case .badResponse(let status, _): return !((400..<500).contains(status) || status == 503)
        case .bridgeUnreachable, .deliveryUnknown: return true
        case .bridgeConnectionRefused, .bridgeIdentityMismatch, .staleRef, .clippedOut, .systemAlertBlocked, .realTouchElsewhere,
             .argumentRejected, .returnKeyInsertsLine, .notDelivered, .displayNotApplied, .appNotRunning: return false
        }
    }
}

/// 届けずに断られて引き直した事実。`reason` は最後に断られた理由の注記・`milliseconds` は断られた試行と引き直しまでの間隔の合計
public struct UndeliveredRetry: Sendable, Equatable {
    public var reason: StepNote
    public var count: Int
    public var milliseconds: Int
}
