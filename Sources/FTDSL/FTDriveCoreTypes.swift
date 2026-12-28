// FTDriveCoreTypes.swift
// FTDriveCore(FTRuntime.swift)の実行で使う値型

import Foundation
import FTCore

/// perform() の内部戻り値。status は既存呼び出し元がそのまま使い、element は exist 系
/// (FTElement.text/value/id)だけが読む
struct PerformResult {
    let status: StepResult.Status
    let element: ElementInfo?
    /// `select` が見えないと判定した要素(StepOutcome.notVisibleSelection)
    var notVisibleSelection: ElementInfo? = nil
    /// findImage / findImages が見つけた要素(StepOutcome.imageMatches)
    var imageMatches: [FindImage.Match]? = nil
    /// ステップの機械可読な注記(StepOutcome.notes)。waitForSettle が「諦めて通った」ことを読む
    var notes: [StepNote] = []
}

extension FTDriveCore {
    /// 条件判定の結果。**閉じた割り込みも運ぶ** —— 不成立の記録に注記を残さないと、
    /// 「本当に無い」のか「覆われていた」のかを読み手が区別できない
    struct CanSelectOutcome {
        let found: Bool
        /// 判定中に閉じた割り込み(検出セレクタの要約と回数)。閉じていなければ nil
        let dismissed: (key: String, count: Int)?
        /// **画面を読めなかった**ときの事実(`found == false` と同時にだけ立つ)。読めなかったことを
        /// 「無い」と言わない —— クラッシュ・接続断・固まりの後に不成立で緑へ抜ける
        var unread: SnapshotReadFailure? = nil
        /// 読めなかったが、**このシナリオが `terminateApp()` で止めたアプリ**なので「無い」として扱った(`unread` は nil)
        var stoppedByScenario = false
        /// 止めたコマンド名(`stoppedByScenario` の注記が言う)
        var stoppedCommand: String? = nil
        /// 層(シート・メニュー・ダイアログ)の裏で読んだ不成立に付ける、notExist と同じ注記(`absence-behind-modal` 等)。合否は変えない
        var behindModal: StepNote? = nil
        /// 前面の別のアプリ・通知の一覧の木で読んだ不成立に付ける、notExist と同じ注記(`absence-checked-on-another-app`)。合否は変えない
        var onOtherApp: StepNote? = nil

        /// 「毎回不成立 = セレクタが古い」の集計(`noteBranchOutcome`)に数えてよい結果か。成立は数える。不成立のうち、シナリオが止めたアプリ・
        /// 層の裏・別のアプリの画面で読んだものは、セレクタが古い根拠にならない
        var countsForStaleSelectorTally: Bool { found || (!stoppedByScenario && behindModal == nil && onOtherApp == nil) }
    }

    /// canSelect の最後の読みが失敗した理由。kind は**エラーの型**から採る(文言で仕分けない)
    struct SnapshotReadFailure {
        let reason: String
        let kind: StepFailureKind?
        /// true = 画面は読めていて、読んだ木(空など)から「判定できない」と決めた(読み失敗ではない)。理由に「読めなかった」を前置しない
        var isDecision = false
    }
}
