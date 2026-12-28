// StepExecutor+OpenURLLanding.swift
// Android の openURL が対象アプリの口が無く package なしで配られた後、前面が別のアプリのまま通った肯定の読み・操作に注記を付ける
// (DR-303。合否は変えない)。Android の openURL で対象アプリに着いた回を帰属の基準に置く(`noteAppEnteredByURL`)。注記コードの定義は StepNote.swift・openURL のステップ側の注記は CommandsAppControl.openURL

import Foundation

extension StepExecutor {
    /// `launchApp()` を書かず `openURL` で入ったシナリオの、前面を離れた後の帰属の基準(`leftForegroundHint` / `AppLeftRefusal` が
    /// `lastLaunchedAppBundleID` nil で黙る)。**launch 系が既に起こしたアプリは上書きしない**。`launchedBundleID`(scrollTo の始点の
    /// 基準)には入れない = 起こした事実ではない。
    public func noteAppEnteredByURL(bundleID: String?) {
        noteTerminateTarget(bundleID: bundleID)
        if let bundleID { noteAppInFront(bundleID: bundleID) }
        if lastLaunchedAppBundleID == nil, let bundleID { lastLaunchedAppBundleID = bundleID }
    }

    /// 続く `terminateApp()` の相手が替わった(前面・起動の帰属の基準は動かさない)
    public func noteTerminateTarget(bundleID: String?) {
        if let bundleID { terminateTargetBundleID = bundleID }
    }

    /// 配送が package なしだったことを覚える(DSL の openURL が配送の後に呼ぶ)。前面が対象アプリに戻ると落とす
    public func noteOpenedURLSentWithoutPackage(_ value: Bool) { urlSentWithoutPackage = value }

    /// 成功したステップが読んだ木の持ち主を見て、対象アプリが前面に戻っていれば印を落とし、別のアプリのままなら注記を立てる
    func noteOpenedURLLanding(step: FlowStep) {
        guard urlSentWithoutPackage else { return }
        if let owner = lastTreeOwnerThisStep, owner == appUnderTestBundleID { urlSentWithoutPackage = false; return }
        guard OpenURLLanding.landedOnAnotherApp(isAndroid: isAndroid, sentWithoutPackage: true, step: step,
                                                owner: lastTreeOwnerThisStep, appUnderTest: appUnderTestBundleID),
              let owner = lastTreeOwnerThisStep else { return }
        noteCodesThisStep.insert(.openedURLLandedOnAnotherApp)
        landedOnForeignAppThisStep = owner
    }
}
