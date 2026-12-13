// Visibility.swift
// DSL の `visibility:`(exist / select / text 系・value 系の検証)。FlowStep へは `occlusionGuard` と `requiresHidden` の組で写す。

/// 同じセレクタに当たった要素のうち、どれを採るか(テキストの可視性検証の結果で選ぶ)。
public enum Visibility: String, Sendable, Codable, CaseIterable {
    /// 描かれていると確かめられた一致(判定できない一致も今までどおり採る)。先頭の一致が描かれていなければ、同じセレクタの次の一致を見る
    case visible
    /// 検証しない(木の順の先頭)
    case any
    /// 描かれていないと確かめられた一致だけ(判定できない一致は採らない)。exist / select だけ
    case hidden
}
