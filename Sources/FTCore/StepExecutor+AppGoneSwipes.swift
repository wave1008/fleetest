// 送りを撃った後にアプリが消えた回の失敗文に、撃った本数を事実として足す。

import Foundation

extension StepExecutor {
    /// `driverFailureText` に、ステップがこの中で撃ち終えた送りの本数(`scrollSwipesThisStep`)を足す。
    /// 足すのは in-app ブリッジが切れた失敗(`bridgeUnreachable`)だけ・本数が 1 以上のときだけ(`bridgeConnectionRefused` の文は
    /// 1行が「Detail: …」で終わり、節が detail の一部に読めるので足さない)。
    /// 切断の文はそのまま残す(1行目の末尾へ節を足す)。failureKind は変えない(型で仕分けた結果をそのまま使う = DR-1)
    func driverFailureTextNotingSentSwipes(for error: Error, step: FlowStep) async -> String {
        var text = await driverFailureText(for: error, step: step)
        if let leaving = leavingAppForKeyboard { text = FailureTextLayout.addingToFact(leaving, to: text) }
        switch error as? DriverError {
        case .bridgeUnreachable?:
            guard let sent = scrollSwipesThisStep, sent > 0 else { return text }
            return FailureTextLayout.addingToFact(AppProcessGone.bridgeWentAwayAfterSwipes(sentSwipes: sent), to: text)
        default:
            return text
        }
    }

    /// 明示 scrollFrame が送りの途中で木から消えた回の失敗の状態。消えた理由がアプリの不在なら本数つきの `AppProcessGone` の文で
    /// failureKind を省く(`appGoneFailure` の他の呼び手と同じ)・容器が引けない注記も付けない。そうでなければ
    /// `scrollFrameFailFastMessage`(動詞は `action`)を `.notFound` と `scrollFrameMissing` の注記で。
    /// `owner`: 容器が消えたと読んだ木の持ち主。`swipes == 0`(送る前)は不在の話をしない = 従来の文
    func scrollFrameDisappearedStatus(_ step: FlowStep, action: String, swipes: Int, owner: String?,
                                      typeAdvice: String?) async -> StepResult.Status {
        if swipes > 0, let gone = await appGoneFailure(owner: owner, sentSwipes: swipes,
                                                       swipeKind: action == "swipe" ? "scroll" : action) {
            return failedWithoutKind(gone)
        }
        noteCodesThisStep.insert(.scrollFrameMissing)
        return failed(.notFound, Self.scrollFrameFailFastMessage(step, action: action, swipes: swipes, typeAdvice: typeAdvice))
    }
}
