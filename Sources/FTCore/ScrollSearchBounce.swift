// スクロール探索の「動いたか」の比較で、払いの直後に読んだ木が端のバウンスの途中かもしれない形を見分ける(純粋関数)。
//
// 全部が収まる一覧(動かせない)を払うと、枠が少しずれて戻る(Flutter の ClampingScrollPhysics でない iOS の既定など)。
// 払いの直後の1枚はずれた最中を読むので署名が変わり、「動いた」と数えて端を検知できず、maxSwipes まで回った末に
// 「まだ動いていた」と失敗し、動いたことを根拠に逆走査(ゆっくりしたドラッグ 8 本)まで撃っていた。
// **新しい要素が無く(顔ぶれが同じか、減っただけで)枠が違う**ときは、木の署名だけでは「本当にずれた」と「戻る途中」を
// 分けられないので、呼び手は整定を待ってから比べ直す(整定後も違えば本物の移動)。

import Foundation

public enum ScrollSearchBounce {
    /// 枠を除いた署名(順序つき)。`ContentSignature.of` から枠だけを外したもの
    static func identitySignature(_ elements: [ElementInfo]) -> String {
        var text = ""
        text.reserveCapacity(elements.count * 32)
        for element in elements {
            text += identity(element) + ";"
        }
        return text
    }

    private static func identity(_ element: ElementInfo) -> String {
        "\(element.type)|\(element.identifier ?? "")|\(element.label ?? "")"
            + "|\(element.value ?? "")|\(element.enabled)|\(element.checked ?? false)"
    }

    /// 払いの直後の読みを整定してから比べ直すべきか。待ちが増えるだけで判定は変えない
    public static func mayBeBouncing(_ before: [ElementInfo], _ after: [ElementInfo]) -> Bool {
        sameElementsOnlyDisplaced(before, after) || lostElementsAndDisplaced(before, after)
    }

    /// `after` が `before` から要素が減っただけ(順序は同じ・新しい要素なし)で、残った要素の枠が違うか。
    /// 跳ね返りの間だけ画面の縁の行が木から消える形。新しい行が入る普通の送りは false
    static func lostElementsAndDisplaced(_ before: [ElementInfo], _ after: [ElementInfo]) -> Bool {
        guard !after.isEmpty, after.count < before.count else { return false }
        var cursor = before.startIndex
        var displaced = false
        for element in after {
            let key = identity(element)
            while cursor < before.endIndex, identity(before[cursor]) != key { cursor += 1 }
            guard cursor < before.endIndex else { return false }
            if before[cursor].frame != element.frame { displaced = true }
            cursor += 1
        }
        return displaced
    }

    /// `before` と `after` が「同じ顔ぶれの要素が枠だけ違う」か(= バウンスの途中かもしれない)。
    /// 空の木・顔ぶれが違う木(行が出入りした = 本物のスクロール)は false。
    /// 枠も同じなら false(違いが無いので比べ直す理由が無い)
    public static func sameElementsOnlyDisplaced(_ before: [ElementInfo], _ after: [ElementInfo]) -> Bool {
        guard !before.isEmpty, before.count == after.count else { return false }
        guard identitySignature(before) == identitySignature(after) else { return false }
        return zip(before, after).contains { $0.frame != $1.frame }
    }
}

/// 払いの回数(maxSwipes)の数え方。**直前の払いが何も動かさなかった周回は、次の払いを回数に数えない**。
/// 動かなかった払いは対象へ近づいていないので、数えると「読み込み中の骨組み(一覧が画面に収まる間)や端を確かめる払い」で
/// 予算を使い、読み込みの後に実際に動く払いの分が足りなくなる(E2EY-iOS の読み込みの状態: 骨組みの間に2本使い、
/// 読み込み後の4ページを送り切れず末尾の「再試行」に届かなかった)。
/// 青天井にならない理由: 動かなかった周回は `unmovedRoundsToStopSearch` 回続けば探索を打ち切る(待ち・猶予の間は時間で尽きる)
public enum ScrollSearchBudget {
    /// 次の周回の `attempt`。`previousSwipeMoved == false`(木が変わらなかった)なら1つ戻して同じ番号で払う
    public static func attemptAfterSending(attempt: Int, previousSwipeMoved: Bool) -> Int {
        previousSwipeMoved ? attempt : attempt - 1
    }

    /// 動いた払いの重み(1本 = 1)。**容器の長さに満たない移動しかしなかった払いは、動いた割合だけ数える**。
    /// in-app の払いは慣性が無く刻み(探索は容器の 0.5)ぶんしか動かず、同じ maxSwipes で XCUITest(慣性で容器以上動く)の
    /// 半分の距離しか探せなかった = 作成(MCP・XCUITest)で届いた scrollTo が本番(inapp-boost)で回数切れ。
    /// 下限は払いの刻みの比(`strokeRatio`): 払いの数は maxSwipes ÷ 刻みの比を超えない(探索の刻み 0.5 なら 2 倍まで)。
    /// 測れない(共通の id が無い)回は nil = 1本と数える(従来どおり)
    public static func weight(travelRatio: Double?, strokeRatio: Double) -> Double {
        guard let travelRatio else { return 1 }
        return min(1, max(travelRatio, strokeRatio, 0.01))
    }

    /// 払いを容器の大きさへ縮めた後の重み = 縮める前の1本が使った予算を、進んだ距離で割って数える(`costPerPoint`)。縮めた払いが同じ
    /// maxSwipes で縮める前と同じ距離まで届く(刻みの比の下限 0.5 を掛けると、画面全体の約 1/4 しか進まない低い一覧で末尾の行に届かない)。
    /// 下限は送った軌跡の長さ(`stroke`)のうちタッチの遊びで欠けない分(`iosSlopShareLimit`)。揺れだけの払いで本数が際限なく増えない。
    /// 本数の上限は `maxSwipes` × 縮める前に比べた長さ ÷ (軌跡 × 2/3)。固定の下限(0.25 等)を置くと、低い一覧で縮める前に届いた行へ届かなくなる(DR-263)
    public static func weight(moved: Double, costPerPoint: Double, stroke: Double) -> Double {
        let least = max(stroke, ScrollGeometry.minUsableDistance) * (1 - 1 / ScrollGeometry.iosSlopShareLimit)
        return min(1, max(moved, least) * costPerPoint)
    }

    /// 動いた払いの端数を貯め、1本ぶん貯まったら `attempt` を1つ戻す。`credit` は探索ごとに 0 から
    public static func attemptAfterMovedSwipe(attempt: Int, weight: Double, credit: inout Double) -> Int {
        credit += 1 - weight
        // 浮動小数の誤差で 0.5 + 0.5 が 1 に届かない形を拾う
        guard credit >= 1 - 1e-9 else { return attempt }
        credit -= 1
        return attempt - 1
    }
}
