// AbsenceStep.swift
// 「無い」ことで通る・否定を検証するステップの分類。止めた・離れたアプリへの門(AppLeftRefusal)と openURL の着地の注記が共有する純粋関数

import Foundation

enum AbsenceStep {
    /// 対象が「無い」ことで通る(または分岐が決まる)ステップ: notExist・countIs 0・条件の判定(`canSelect` の門の
    /// ステップ = 動作も検証も持たない)・`select`(掴めなければ空の要素を返し、`.isEmpty` / `doUntilTrue` の条件に使われる)。前面に別の画面があると黙って通る側
    static func passes(_ step: FlowStep) -> Bool {
        if asserts(step) || step.action == "select" { return true }
        return step.action == nil && step.assert == nil
    }

    /// 否定の検証(notExist・countIs 0・keyboardIsNotShown = DR-301)。止めたアプリへの扱い(Android の門・iOS の `holdsOnStoppedApp`)が共有する
    static func asserts(_ step: FlowStep) -> Bool {
        step.assert == "notExists" || step.assert == "keyboardNotShown" || (step.assert == "count" && step.expectedCount == 0)
    }

    /// **iOS で、このシナリオが止めたアプリへの否定の検証を、読みの失敗(`app-stopped-by-session`)のまま赤にせず「無い」で通すか**
    /// (DR-297)。in-app ブリッジはアプリと一緒に居なくなり読みが投げるが、止めたのはシナリオ自身なのでアプリの要素が無いのは事実。
    /// Android は `stoppedAppRefusal` が否定の検証を断らず前面の木で通す(同じ注記)。肯定の検証・操作は通さない
    /// `stopped` = 実行器自身の記録で止めたまま(起動の手がまだ無い)。ドライバの判定(照会が答えない = 止めた扱い)だけで緑にしない
    static func holdsOnStoppedApp(step: FlowStep, thrownKind: StepFailureKind?, stopped: Bool) -> Bool {
        stopped && thrownKind == .appStoppedBySession && step.action == nil && asserts(step)
    }

    /// **Android の「無い」で通った検証が、実行プロファイルのアプリでない前面の木を読んだか**(OI-182 ①)。門は「対象か最後に起こした
    /// アプリのどちらかが前面」で通す(別のアプリを意図して検証するシナリオがある)ので、合否は変えず事実だけを言う。
    /// 持ち主が読めない・実行プロファイルのアプリが無いときは黙る
    static func readAnotherApp(isAndroid: Bool, step: FlowStep, owner: String?, appUnderTest: String?) -> Bool {
        guard isAndroid, passes(step),
              let owner, !owner.isEmpty, let appUnderTest, !appUnderTest.isEmpty else { return false }
        return owner != appUnderTest
    }
}
