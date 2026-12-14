// InterruptDismissalLimit.swift
// 宣言された割り込み(アプリ内メッセージ等)を閉じる回数の既定

import Foundation

public enum InterruptDismissalLimit {
    /// 1ステップで割り込みを閉じる上限の**既定値**(宣言ごとに `maxDismissals` で変えられる)。
    /// 長いステップの最中に2度目の配信が湧くので1回きりでは足りない。上限は**閉じても消えない相手に無限に付き合わない**ためだが、
    /// その役目は「閉じたのに残っている」の打ち切り(2回で見切る)が担っている。ここは「湧く回数」の上限でしかないので、
    /// **素直に湧く相手を取りこぼさない側へ寄せて 10**。尽きたときは注記に残る(黙って待ち続けない)
    public static let maxPerStep = 10
}
