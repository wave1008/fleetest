import FTCore
import Foundation

extension AndroidDriver {
    /// ホーム画面(HOME の intent を受けるランチャー)のパッケージ。ライブ操作の「アプリを再起動」が
    /// ホーム画面を前面のアプリと読まないために使う(ApiLiveRestartApp)。期限つき(凍結した端末は答えない)。
    /// `.value` = ランチャー / `.notAnswerable` = 端末は答えたがランチャーが1つに決まらない(選択画面
    /// `android/…ResolverActivity` が返る = 答えは確定なので呼び手は覚えてよい)/ `.failed` = 読めなかった(呼び直す)。
    /// **非ゼロの終了は `.failed`**: adb 自体の失敗(端末が一時的にオフライン等)も非ゼロで返り、端末の答えと文言でしか
    /// 分けられない —— 確定に倒すと serve の寿命のあいだランチャーを見分けられなくなる
    public func homePackage() -> Probe<String> {
        let result: Shell.Result
        do {
            result = try adbProbe(["shell", "cmd", "package", "resolve-activity", "--brief",
                                   "-a", "android.intent.action.MAIN", "-c", "android.intent.category.HOME"],
                                  timeout: Self.deviceAnswerTimeoutSeconds)
        } catch {
            return .failed("\(error)")
        }
        guard let output = result.outputIfSucceeded else { return .failed("exit \(result.status): \(result.tail)") }
        return Self.parseHomePackage(output).map { .value($0) } ?? .notAnswerable
    }

    /// `resolve-activity --brief` の出力の最後の `<pkg>/<class>` 行の pkg。選択画面(pkg = `android`)は nil
    static func parseHomePackage(_ output: String) -> String? {
        guard let line = output.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) })
            .last(where: { $0.contains("/") }),
              let slash = line.firstIndex(of: "/") else { return nil }
        let package = String(line[..<slash])
        return package.isEmpty || package == "android" ? nil : package
    }
}
