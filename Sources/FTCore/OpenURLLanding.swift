// OpenURLLanding.swift
// Android の openURL が package なしで配られた後、前面が別のアプリのまま通ったステップの判定と文言(純粋関数。実行機の状態を持つ側は StepExecutor+OpenURLLanding)

import Foundation

public enum OpenURLLanding {
    /// 前面の別のアプリの画面で通った肯定の読み・操作か。否定・`select`・条件の判定は `AbsenceStep.readAnotherApp` が同じ事実を言う
    /// (持ち主が対象アプリでないとき)ので対象にしない。木を読まないステップ(locator も assert も無い)は持ち主が無いので対象外
    static func landedOnAnotherApp(isAndroid: Bool, sentWithoutPackage: Bool, step: FlowStep,
                                   owner: String?, appUnderTest: String?) -> Bool {
        guard isAndroid, sentWithoutPackage, step.locator != nil || step.assert != nil, !AbsenceStep.passes(step),
              let owner, !owner.isEmpty, let appUnderTest, !appUnderTest.isEmpty else { return false }
        return owner != appUnderTest
    }

    /// 前面のアプリが読めたら名を載せる。openURL のステップの注記(DSL が `StepNote.openURLSentWithoutPackage` の本文の代わりに使う)
    public static func sentWithoutPackageText(appUnderTest: String, front: String?) -> String {
        let base = "the app under test (\(appUnderTest)) has no activity for this URL, so it was sent without a package and the system chose which app opened it"
        guard let front, !front.isEmpty else { return base + " — it may not be the app under test" }
        return front == appUnderTest
            ? base
            : base + " — the app in front afterwards is \(front), not the app under test"
    }

    static func landedText(owner: String, appUnderTest: String?) -> String {
        "the app in front is \(owner)" + (appUnderTest.map { ", not the app under test (\($0))" } ?? "")
            + " (the URL was sent without a package), so this step read or touched that app's screen — it says nothing about the app under test"
    }
}
