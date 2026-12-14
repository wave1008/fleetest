// SnapshotContent.swift
// 木の顔ぶれ(id、無ければ型・ラベル)の比較用の集合と、木から読む素朴な事実(最も上の要素の y・送れる容器の有無)

import Foundation

enum SnapshotContent {
    /// webView は scrollable の印を持たない(Android の CMP・Flutter・iOS の DOM 経路)が、ページの中身は `scroll:` で送れて、
    /// 画面の下に外れた要素へ届く。木からは「ページが送れるか」を言えないので、webView があれば「送っても無駄」と言い切らない
    static func hasScrollContainer(_ snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains { $0.scrollable == true || $0.type == "webView" }
    }

    /// 木に載る要素の最も上の y(画面の内側だけ)。木に載らないステータスバーより下を叩くための境
    static func topmostElementY(_ snapshot: SnapshotResponse) -> Double? {
        snapshot.elements.map(\.frame.y).filter { $0 > snapshot.screen.y }.min()
    }

    /// キーボードの上端より上の要素の顔ぶれ(id、無ければ型・ラベル。位置は見ない)。叩いた後に**消えた要素**があるかを見る比較用 ——
    /// キーボードが閉じると画面が伸び直して位置が変わり、隠れていた要素が現れるので、増えた・動いたは数えない
    /// (画面遷移・ダイアログやトーストが消えた形だけを拾う)
    static func contentAbove(_ keyboard: FTRect, in snapshot: SnapshotResponse) -> Set<String> {
        Set(snapshot.elements.filter { $0.frame.y + $0.frame.height <= keyboard.y }.map(signature))
    }

    static func contents(of snapshot: SnapshotResponse) -> Set<String> { Set(snapshot.elements.map(signature)) }

    /// id があれば id だけで見る(キーボードに一部隠れた要素は Compose の iOS でラベルが空で来て、閉じると付く =
    /// 型・id・ラベルで比べると、残っている要素を「消えた」と言った)
    private static func signature(_ element: ElementInfo) -> String {
        if let id = element.identifier, !id.isEmpty { return "#\(id)" }
        return "\(element.type)|\(element.label ?? "")"
    }
}
