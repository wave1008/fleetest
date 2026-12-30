enum EdgeGrace {
    /// 署名が変わった読みで、端の猶予(`edgeClaimGraceAfterMove`)を数え直すか。前の読みから払っていれば数え直す(同じ位置へ並ぶ一覧は
    /// 文字でしか動きが分からない)。払わずに待っただけなら、位置・id が変わった(描き足し・行のずれ)ときだけ:
    /// 文字が毎秒変わる行(動いているタイマー)で数え直すと、端と申告されていても猶予が満ちず上限まで読み続ける。
    /// `positions` = 文字を除いた署名(`edgeSignature` の `positionsOnly`)
    static func restarts(since last: (sent: Int, tree: SnapshotResponse)?, sent: Int, tree: SnapshotResponse,
                         positions: (SnapshotResponse) -> String) -> Bool {
        guard let last, last.sent == sent else { return true }
        return positions(last.tree) != positions(tree)
    }
}
