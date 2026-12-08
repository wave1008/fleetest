// AndroidDriver+OpenURL.swift
// openURL の部品(受け口の照会・am start の引数列・失敗文)。呼び出し側は AndroidDriver.swift の `openURL`(private の状態に触るので動かせない)。

import Foundation
import FTBridgeClient
import FTCore

extension AndroidDriver {
    /// 照会: `bundleID` がその URL を受けられるか。**終了コードが 0 で、出力に bundleID の口が無いときだけ false**
    /// (照会が失敗・想定外 = 分からない → true = 従来どおり package を付けて撃つ)
    func targetCanReceive(url: String, bundleID: String) throws -> Bool {
        let result = try adbAnswering(try Self.resolveURLArgs(url: url, package: bundleID))
        guard let output = result.outputIfSucceeded else { return true }
        return Self.resolvedComponent(output, bundleID: bundleID) != nil
    }

    /// `adb shell cmd package resolve-activity --brief -a android.intent.action.VIEW -d '<url>' <package>` の引数列
    static func resolveURLArgs(url: String, package: String) throws -> [String] {
        try AndroidPackageName.require(package)
        return ["shell", "cmd", "package", "resolve-activity", "--brief", "-a", "android.intent.action.VIEW",
                "-d", try quoteURLForDeviceShell(url), package]
    }

    /// `resolve-activity --brief` の出力から、bundleID の口(`<pkg>/<class>`)の行。無い(`No activity found` 等)ときは nil
    static func resolvedComponent(_ output: String, bundleID: String) -> String? {
        output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix(bundleID + "/") && AndroidPackageNameGrammar.isLauncherComponent($0) }
    }

    /// 失敗文。1行目が事実。`bundleID` は「対象アプリが受けられないと照会で分かり package なしで配った」ときだけ渡す
    static func openURLFailureText(tail: String, bundleID: String?) -> String {
        let fact = tail.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        guard let bundleID else { return "failed to open the URL via am start: \(fact)" }
        return "failed to open the URL via am start (\(bundleID) has no activity for it, so it was sent without a package): \(fact)"
            + FailureTextLayout.remedyLine("Check that an installed app handles the URL scheme; to open another app by its ID, use launchApp(\"<app ID>\")")
    }

    /// URL をデバイス側シェルへ渡すためにシングルクォートで包む。`adb shell` はクライアント側の
    /// 複数引数を空白結合してからデバイス側シェルへ渡す(execve 直結ではない)ため、`&`/`?` 等の
    /// シェル特殊文字を筒抜けにしないためにこちらで引用する。URL 自体にシングルクォートを含む場合は
    /// 安全に引用できないため throw する(黙って壊れた URL を送らない)
    static func quoteURLForDeviceShell(_ url: String) throws -> String {
        guard !url.contains("'") else {
            throw DriverError.badResponse(status: 400,
                body: "cannot deliver a URL containing a single quote via adb shell"
                    + " (it would break the quoting): \(url)")
        }
        return "'\(url)'"
    }

    /// `adb shell am start -W -a android.intent.action.VIEW -d '<url>' [<package>]` の引数列
    static func amStartArgs(url: String, package: String?) throws -> [String] {
        var args = ["shell", "am", "start", "-W", "-a", "android.intent.action.VIEW",
                    "-d", try quoteURLForDeviceShell(url)]
        if let package {
            try AndroidPackageName.require(package)
            args.append(package)
        }
        return args
    }

    /// am start は失敗しても exit 0 で stdout に "Error:" を出すことがある(intent 解決失敗等)ので
    /// 出力も見る。**判定材料は "Error:" だけ** —— `Warning: Activity not started, intent has been
    /// delivered to currently running top-most instance.` は**成功**(既に前面にある同じ Activity の
    /// onNewIntent へ配送済み = ディープリンクの warm 配送そのもの)で、singleTop の SUT では
    /// これが通常の応答になる。ここを失敗にすると Flutter/RN の配送が全滅する(実測)
    static func amStartIndicatesFailure(output: String) -> Bool {
        output.contains("Error:")
    }
}
