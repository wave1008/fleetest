// StepExecutor+OpenURLLanding.swift
// Android の openURL が対象アプリの口が無く package なしで配られた後、前面が別のアプリのまま通った肯定の読み・操作に注記を付ける
// (DR-303。合否は変えない)。Android の openURL で対象アプリに着いた回を帰属の基準に置く(`noteAppEnteredByURL`)。注記コードの定義は StepNote.swift・openURL のステップ側の注記は CommandsAppControl.openURL

import Foundation

extension StepExecutor {
    /// `launchApp()` を書かず `openURL` で入ったシナリオの、前面を離れた後の帰属の基準(`leftForegroundHint` / `AppLeftRefusal` が
    /// `lastLaunchedAppBundleID` nil で黙る)。**launch 系が既に起こしたアプリは上書きしない**。`launchedBundleID`(scrollTo の始点の
    /// 基準)には入れない = 起こした事実ではない。
    public func noteAppEnteredByURL(bundleID: String?) {
        if lastLaunchedAppBundleID == nil, let bundleID { lastLaunchedAppBundleID = bundleID }
    }

    /// 配送が package なしだったことを覚える(DSL の openURL が配送の後に呼ぶ)。前面が対象アプリに戻ると落とす
    public func noteOpenedURLSentWithoutPackage(_ value: Bool) { urlSentWithoutPackage = value }

    /// 前面の別のアプリの画面で通った肯定の読み・操作か。否定・`select`・条件の判定は `absenceReadAnotherApp` が同じ事実を言う
    /// (持ち主が対象アプリでないとき)ので対象にしない。木を読まないステップ(locator も assert も無い)は持ち主が無いので対象外
    static func openedURLLandedOnAnotherApp(isAndroid: Bool, sentWithoutPackage: Bool, step: FlowStep,
                                            owner: String?, appUnderTest: String?) -> Bool {
        guard isAndroid, sentWithoutPackage, step.locator != nil || step.assert != nil, !passesOnAbsence(step),
              let owner, !owner.isEmpty, let appUnderTest, !appUnderTest.isEmpty else { return false }
        return owner != appUnderTest
    }

    /// 成功したステップが読んだ木の持ち主を見て、対象アプリが前面に戻っていれば印を落とし、別のアプリのままなら注記を立てる
    func noteOpenedURLLanding(step: FlowStep) {
        guard urlSentWithoutPackage else { return }
        if let owner = lastTreeOwnerThisStep, owner == appUnderTestBundleID { urlSentWithoutPackage = false; return }
        guard Self.openedURLLandedOnAnotherApp(isAndroid: isAndroid, sentWithoutPackage: true, step: step,
                                               owner: lastTreeOwnerThisStep, appUnderTest: appUnderTestBundleID),
              let owner = lastTreeOwnerThisStep else { return }
        noteCodesThisStep.insert(.openedURLLandedOnAnotherApp)
        landedOnForeignAppThisStep = owner
    }

    /// 前面のアプリが読めたら名を載せる。openURL のステップの注記(DSL が `StepNote.openURLSentWithoutPackage` の本文の代わりに使う)
    public static func openURLSentWithoutPackageText(appUnderTest: String, front: String?) -> String {
        let base = "the app under test (\(appUnderTest)) has no activity for this URL, so it was sent without a package and the system chose which app opened it"
        guard let front, !front.isEmpty else { return base + " — it may not be the app under test" }
        return front == appUnderTest
            ? base
            : base + " — the app in front afterwards is \(front), not the app under test"
    }

    static func openedURLLandedText(owner: String, appUnderTest: String?) -> String {
        "the app in front is \(owner)" + (appUnderTest.map { ", not the app under test (\($0))" } ?? "")
            + " (the URL was sent without a package), so this step read or touched that app's screen — it says nothing about the app under test"
    }
}
