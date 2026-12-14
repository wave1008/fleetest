// CacheBypass.swift
// 読み直しでブリッジのキャッシュを迂回するか(迂回は Android で約 +35ms かかるので、払う回を絞る)

import Foundation

enum CacheBypass {
    static func repollBypassesCache(isAndroid: Bool, app: AppUIFramework?) -> Bool {
        isAndroid && app?.isSelfRendered == true
    }

    /// clearInput 事後検証(`attempts` 周)の**最後の1周だけ**キャッシュを捨てるか。
    ///
    /// ポーリングは「撮り直せば新しい値が来る」を前提にしているが、**a11y キャッシュは撮り直しても
    /// 同じ古い値を返す**ので、周回数を増やしてもこの穴からは抜けられない(3周とも同じ古い値を読み、
    /// `after == before` が成立して**誤って「消えていない」と報告する**)。`valueBeforeClear` が
    /// 塞いだのは `before` 側で、こちらは対になる `after` 側。
    ///
    /// **失敗と決まる直前の1周にだけ払う**(既存の `AssertFreshRetry` と同じ規律)。
    /// 通常は消えているので1周目で `nil` を返して終わり、追加費用は発生しない
    static func bypassOnLastAttempt(attempt: Int, attempts: Int, driver: AppDriver) -> Bool {
        attempt == attempts - 1 && driver.supportsCacheBypass
    }
}
