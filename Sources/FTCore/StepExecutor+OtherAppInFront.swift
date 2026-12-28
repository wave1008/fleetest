// StepExecutor+OtherAppInFront.swift
// `OtherAppInFront` の判定を、このステップが既に読んだ木に当てる(読み・照会は足さない)。instance 状態は StepExecutor.swift

import Foundation

extension StepExecutor {
    /// 読み終えた木が、シナリオが起こしたアプリでない画面のものなら、その画面。言えないとき nil
    public func otherAppInFront(_ tree: SnapshotResponse?) -> OtherAppInFront.Front? {
        OtherAppInFront.judge(isAndroid: isAndroid, launched: launchedBundleID, appUnderTest: appUnderTestBundleID, tree: tree,
                              chosenByScenario: openedURLMayStillBeLeaving || urlSentWithoutPackage)
    }

    /// 前面が別のアプリのまま通った、対象を持たない操作・待ちに注記する。**操作は撃つ前の木で見る**(後の木では、その操作が
    /// 別のアプリを開いた形と区別できない)。撃つ前に木を読まない操作(座標の tap)は言えない = 黙る。
    /// 通知の一覧は払って閉じる操作が正しいので数えない
    func noteActedOnOtherApp(action: String, step: FlowStep) {
        let tree: SnapshotResponse?
        switch action {
        case "waitForSettle": tree = step.locator == nil && step.fallbacks?.isEmpty ?? true ? lastTreeThisStep : nil
        case "type", "clearInput", "pressEnter": tree = nil  // 注記は refLessInputOnOtherApp
        default: tree = treeBeforeSendThisStep
        }
        if case .otherApp = otherAppInFront(tree) { noteCodesThisStep.insert(.actedOnOtherApp) }
    }

    /// 見つからない・焦点が無い失敗の理由。前面が別の画面と木で分かる回だけ、待ち・スクロール・欄のタップの案内の代わりに言う
    func otherAppInFrontHint(_ tree: SnapshotResponse?) -> String? {
        guard let front = otherAppInFront(tree), let launched = launchedBundleID else { return nil }
        switch front {
        case .otherApp(let owner):
            return " — \(owner) is in front, not \(launched) (the app this scenario launched)"
                + FailureTextLayout.remedyLine("If this step is meant for \(launched), waiting or scrolling will not help. "
                    + OtherAppInFront.bringBackAdvice)
        case .shade:
            return " — the notification shade or quick settings is in front of the app"
                + FailureTextLayout.remedyLine("Waiting or scrolling will not help. " + OtherAppInFront.closeShadeAdvice)
        case .lockScreen:
            return Self.lockScreenHint(tree)
        }
    }
}
