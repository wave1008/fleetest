// GuardDeadlineExtension.swift
// executeAssertExists / executeAssertTextComparison の待ちのループで、締め切りに着いた回に「もう1周」を許す判定。
// 2つのループに同じ形で書かれていた条件を1か所へ置く(DS-24.6「待ちのループ側」)。**判定だけ**を持ち、
// 延長後の副作用(deadline の再設定・注記・`cachedScreenshot = nil`・`continue`)は呼び手が決定ごとに行う。

enum GuardDeadlineExtension {
    /// どの延長をするか。評価順が優先順(①→②→③)
    enum Decision: Equatable {
        /// ① 遅い木の撮り直し(`AssertFreshRetry.arm` が呼び手で続く)
        case freshRetake
        /// ② 起動直後の門が一様な絵を見た回(`first-frame-pending`)。締め切りを1予算ぶん延ばす
        case firstFramePending
        /// ③ 最初の判定(`GuardEvalTally.isFirstLook`)が締め切りを跨いだ回(`guard-retaken`)。締め切りを延ばし直近スクショの再利用を切る
        case guardCost
        case none
    }

    /// - mayRetake: `SlowSnapshotBudget.mayRetake` の答え(①②③の全部が前提にする)
    /// - freshRetryArmable: `AssertFreshRetry.canArm(ifSupported:)`(ドライバが迂回に対応し、この待ちで未使用)
    /// - isFirstLook: `GuardEvalTally.isFirstLook`(締め切りを跨いだ赤が最初の判定か)
    /// - hasLastOcclusion: 直近の評価が覆い(flip)のまま = `lastOcclusion != nil`
    /// - stepTimeoutSeconds: `step.timeout ?? tunables.defaultTimeout`。0 は「初回1回だけ」の意味なので③はしない
    static func decide(mayRetake: Bool, freshRetryArmable: Bool,
                       firstFrameExtended: Bool, firstFrameBlankObserved: Bool,
                       guardCostExtended: Bool, isFirstLook: Bool,
                       hasLastOcclusion: Bool, stepTimeoutSeconds: Double) -> Decision {
        if mayRetake, freshRetryArmable { return .freshRetake }
        if !firstFrameExtended, firstFrameBlankObserved, hasLastOcclusion, mayRetake {
            return .firstFramePending
        }
        if !guardCostExtended, isFirstLook, hasLastOcclusion, stepTimeoutSeconds > 0, mayRetake {
            return .guardCost
        }
        return .none
    }
}

/// 1つの検証の待ちの中で、可視性の評価が何回目に・どの段で・どれだけかけて赤になったか。
/// 延長③の「1回目」の判定と、赤で終わったときの足跡(`visibility-rounds`)の材料
struct GuardEvalTally {
    private(set) var evaluations = 0
    /// 絵を見て赤と決めた回数
    private var pictureReds = 0
    private var lastRedJudgedPicture = false
    private var firstRed: String?
    private var lastRed: String?

    mutating func begin() { evaluations += 1 }

    mutating func recordRed(stage: String, ms: Int, judgedPicture: Bool) {
        let line = "#\(evaluations) \(stage) \(ms)ms" + (judgedPicture ? "" : " (no picture)")
        if judgedPicture { pictureReds += 1 }
        lastRedJudgedPicture = judgedPicture
        if firstRed == nil { firstRed = line }
        lastRed = line
    }

    /// 直近の赤が最初の判定か。**絵を見た赤は、絵を見た赤だけで数える** —— 枠だけで決める赤(画面の外 = 0ms)や古い絵の見送りの後の
    /// 最初の絵の判定も、所要を待ちの予算から引いてはいけない1回目。評価の回数で数えると、下端に足された行(1回目は画面の外・
    /// 2回目は送りの途中の絵)が撮り直されずに赤で終わる。絵を見ない赤は評価の回数で数える(遅い木の後の1回だけの評価)
    var isFirstLook: Bool { lastRedJudgedPicture ? pictureReds == 1 : evaluations == 1 }

    /// 赤で終わった検証の足跡の材料
    var facts: [String: String] {
        ["evaluations": String(evaluations), "firstRed": firstRed ?? "none", "lastRed": lastRed ?? "none"]
    }
}
