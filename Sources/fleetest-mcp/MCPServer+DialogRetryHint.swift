// MCPServer+DialogRetryHint.swift
// システムのダイアログ(Android の権限ダイアログ等)が前にあって断った ft_tap に添える「次の1回」の書き方

import Foundation
import FTCore

extension MCPServer {
    /// ダイアログのボタンと断った `tap` を1回の ft_batch にした例。**どのボタンを押すかは選ばない**(並べるだけ)。
    /// **irregularHandler を勧めない**: 宣言は残るので、ダイアログが閉じた後にアプリの同名の要素を押しうる。
    /// 同じパッケージは全画面のページも出すので「ダイアログなら」と条件で言う。前面がそのパッケージでない・ボタンが無い・ft_tap 以外・`linkText` 付き(押す場所の指定が行に写らない)なら空
    static func dialogRetryHint(tool: String, args: [String: Any], selector: String, snapshot: SnapshotResponse) -> String {
        guard tool == "ft_tap", args["linkText"] == nil, !selector.contains(where: \.isNewline),
              let owner = snapshot.sessionBundleID, owner != SystemUITreeKind.systemUIPackage,
              ForegroundState.systemDialogPackages.contains(owner) else { return "" }
        var labels: [String] = []
        for element in snapshot.elements where element.type == "button" && element.enabled {
            guard let label = element.label, !label.isEmpty, !label.contains(where: \.isNewline), !labels.contains(label),
                  selectorPicks(label, element, in: snapshot) else { continue }
            labels.append(label)
            if labels.count > maxDialogButtonsListed { break }
        }
        guard !labels.isEmpty else { return "" }
        let shown = labels.prefix(maxDialogButtonsListed).map(batchQuoted).joined(separator: " / ")
            + (labels.count > maxDialogButtonsListed ? " / … more below" : "")
        return "If this is a dialog, answer it and redo this tap in one call: ft_batch steps: \"tap '<button>'; tap \(batchQuoted(selector))\""
            + " — <button> is the one to press (\(shown)).\n"
    }

    /// 権限ダイアログのボタンは多くて4つ(使用中のみ・今回のみ・許可しない・設定)。それを超える分は下の一覧で読める
    static let maxDialogButtonsListed = 4

    /// ft_batch の引用符つきの値(`BatchLineParser` の `'…'` の書き方)
    static func batchQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
    }

    /// `text` をセレクタとして書くと `element`(か、その矩形の中にある同じラベルの子)に当たるか。
    /// 記法の文字を含むラベルと、同じ文字の別の要素(ダイアログの題名等)が先に当たる形を案内しないため
    static func selectorPicks(_ text: String, _ element: ElementInfo, in snapshot: SnapshotResponse) -> Bool {
        guard let hit = try? resolveSelectorTarget(text, in: snapshot, isAndroid: false, inferring: false).element,
              hit.label == element.label else { return false }
        let inner = hit.frame, outer = element.frame
        return hit.ref == element.ref
            || (inner.x >= outer.x && inner.y >= outer.y
                && inner.x + inner.width <= outer.x + outer.width && inner.y + inner.height <= outer.y + outer.height)
    }
}
