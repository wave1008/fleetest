// OtherAppInFront.swift
// 読んだ木の持ち主から「シナリオが起こしたアプリでない画面が前面にある」と言えるかの判定(純粋関数)と、共有する対処の文。
// 使う側: 条件判定・空の select・対象を持たない操作・back() の注記と、見つからない失敗の案内。合否は変えない

import Foundation

public enum OtherAppInFront {
    public enum Front: Equatable, Sendable {
        case otherApp(String)
        case shade
        case lockScreen
    }

    /// アプリの操作の途中で OS が前面に出す選択の画面(共有・開くアプリの選択・写真と書類の選択)。シナリオが続きを操作する相手なので、
    /// 「別のアプリへ離れた」とは言わない
    static let systemChooserPackages: Set<String> = [
        "android", "com.android.intentresolver",
        "com.android.photopicker", "com.google.android.photopicker",
        "com.android.providers.media.module", "com.google.android.providers.media.module",
        "com.android.documentsui", "com.google.android.documentsui",
    ]

    /// **Android だけ**: 木は前面の窓そのもので、持ち主がその窓の package。iOS の木の持ち主は常に対象アプリ = 言える材料が無い。
    /// `launched` = 最後にシナリオが起こしたアプリ(home・tapAppIcon・停止の後は nil = 黙る)。
    /// `chosenByScenario` = openURL の行き先かもしれない(その注記は `OpenURLLanding` が持つ)
    static func judge(isAndroid: Bool, launched: String?, appUnderTest: String?, tree: SnapshotResponse?,
                      chosenByScenario: Bool) -> Front? {
        guard isAndroid, !chosenByScenario, let launched, !launched.isEmpty,
              let tree, let owner = tree.sessionBundleID, !owner.isEmpty,
              owner != launched, owner != appUnderTest else { return nil }
        switch SystemUITreeKind.classify(sessionBundleID: owner, identifiers: tree.elements.map(\.identifier)) {
        case .lockScreen: return .lockScreen
        case .notificationShade: return .shade
        case .systemUIOther: return nil
        case .app: break
        }
        if ForegroundState.systemDialogPackages.contains(owner) || systemChooserPackages.contains(owner) { return nil }
        return .otherApp(owner)
    }

    // MARK: - 対処の文(FTAndroid の type / clearInput の失敗文と共有)

    public static let bringBackAdvice = "Bring the app back first (DSL: tapAppIcon() or launchApp() / MCP: ft_launch)."
    public static let closeShadeAdvice = "Close it first (DSL: back() / MCP: ft_navigate back, or unlock the device), then retry."
}
