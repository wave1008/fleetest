// シナリオのレポート(.md)に載せる、writer の外で作る文(修正の提案・注記)の日本語。
// レポートは CLI の英語だけの規則(DR-9)の例外で日本語(DR-272)。同じ事実を CLI(stderr・実行ログ・結果 JSON)へ出す英語の文は
// 呼び手がそれぞれ持ち、ここは置き換えない。見出し・行の枠の文言は FTDSL の ScenarioReportWriter が持つ。
// 埋め込む値(理由・エラー・セレクタ・ロケータの要約)は呼び手から来たまま(訳さない)

import Foundation

public enum ScenarioReportText {
    /// 日本語のレポートの題名の行。ScenarioReportNotice がこの行で言語を見分ける(writer もこれを書く)
    public static let title = "# シナリオの実行レポート"

    // MARK: - 注記(先頭の `- ` の見出しの行の後に `> ⚠️` で並ぶ = ScenarioReportNotice)

    public static func discarded(reason: String) -> String {
        "> ⚠️ この結果は捨てました: シナリオの終わりに \(reason) が見つかったため、通った確認が画面を見ていなかったおそれがあります。"
            + "シナリオは run へ戻したので、やり直した回のレポートを見てください。"
    }

    public static func orientationRestoreFailed(reason: String) -> String {
        "元の画面の向きに戻せませんでした: \(reason) — シナリオを直す必要はありません。次のシナリオの前か run の終わりにツールが向きを戻すので、"
            + "上にアプリを起動し直す・前面へ戻すといった案内があっても当てはまりません"
    }

    public static func screenOffAtFailure(serial: String) -> String {
        "\(serial): このシナリオが失敗したとき、画面が消えているかロックされていました。消えた後のステップはアプリに届かず、"
            + "消える直前に成功と報告したステップも届いていなかったおそれがあります(次のシナリオで画面を起こします。ツールは画面を点けたままにはしません)"
    }

    public static func deepIdleAtFailure(serial: String, state: String) -> String {
        "\(serial): このシナリオが失敗したとき、デバイスは deep idle(Doze。dumpsys deviceidle get deep = \(state))でした"
    }

    public static func unobservedAppCrash(passed: Bool, path: String, reason: String?) -> String {
        "このシナリオの実行中にアプリがクラッシュしました(\(crashUnseen(passed))): \(path)" + (reason.map { "(\($0))" } ?? "")
    }

    /// Android(crash バッファの先頭行)
    public static func unobservedAppCrash(passed: Bool, summary: String) -> String {
        "このシナリオの実行中にアプリがクラッシュしました(\(crashUnseen(passed))): \(summary)"
    }

    private static func crashUnseen(_ passed: Bool) -> String {
        passed ? "それを見たステップはありませんでした" : "失敗の文は、このことを知らずに書かれています"
    }

    /// Android: 緑で終わったときに対象アプリのプロセスが居なかった
    public static func unobservedAppProcessLoss(package: String) -> String {
        "このシナリオが緑で終わった時点で、アプリのプロセス(\(package))が動いていませんでした(このシナリオは止めていません。止まった理由は測っていません)。最後のほうのステップがアプリを操作していたなら、その後に検証を置いて結果を確かめてください"
    }

    /// launchApp() / openURL() の直前に対象アプリが居なかった(inapp-boost の Simulator)
    public static func appAbsentBeforeLaunch(bundleID: String, command: String) -> String {
        "\(command)() の直前に、アプリ(\(bundleID))が動いていないか、アプリ内ブリッジなしで動いていました(アプリ内ブリッジのポートで何も待ち受けていませんでした)。このシナリオは起動した後に止めていません。いつ・なぜそうなったかは、どのステップも見ていません"
    }

    /// Simulator のシステムプロセス(SpringBoard 等)の落ち。counts の順と役割は `SimulatorCrashReport.screenSystemProcesses`
    /// last = nil は1回だけ(英語の文と同じ条件 = SimulatorCrashReport.crashSummary)
    public static func systemProcessCrashes(counts: [(file: String, count: Int)], first: String, last: String?,
                                            latestPath: String) -> String {
        let listed = counts.map { "\($0.file) \($0.count) 回(\(systemProcessRole[$0.file] ?? "役割不明"))" }
        let span = last.map { "\(first)〜\($0)" } ?? first
        return "このシナリオの実行中に Simulator のシステムプロセスが落ちました: " + listed.joined(separator: "、")
            + "、\(span)。その間に成功と報告したステップは、起き直す途中で実行されたおそれがあります(最新の報告: \(latestPath))"
    }

    /// `SimulatorCrashReport.screenSystemProcesses` の役割(英語)と同じ事実。プロセスを足したらここにも足す
    /// (`ScenarioReportTextTests` が鍵の集合を突き合わせる)
    public static let systemProcessRole: [String: String] = [
        "SpringBoard": "起き直す間はアプリが背景に回る",
        "InputUI": "起き直す間は画面にキーボードが無い",
        "testmanagerd": "XCUITest ランナーがテストのセッションを失い、XCUITest ブリッジが応答しなくなる",
    ]

    // MARK: - 表示設定の行(英語は DisplaySettingsEngine.reportLine。値は key=value のまま)

    /// 例 `appearance=light, textSize=default(appearance を dark から変更)`
    public static func displayLine(current: String, changes: [(key: String, from: String)],
                                   failures: [(key: String, to: String)]) -> String {
        var notes = changes.map { "\($0.key) を \($0.from) から変更" } + failures.map { "⚠️ \($0.key) を \($0.to) にできなかった" }
        if notes.isEmpty { notes = ["変更なし"] }
        return "\(current)(\(notes.joined(separator: "、")))"
    }

    // MARK: - 修正の提案

    public static func duplicatedScene(number: Int, title: String) -> String {
        "scene \(number) が重複しています(「\(title)」)。scene の番号を振り直してください"
    }

    /// location は nil のとき「ある scene」
    public static func expectationWithoutAssertions(sceneNumber: Int?, title: String?) -> String {
        let location = sceneNumber.map { n in "scene \(n)" + ((title?.isEmpty ?? true) ? "" : "(「\(title!)」)") } ?? "ある scene"
        return "\(location) の expectation ブロックに検証がありません(何も確かめていません。screenLooksLike は数えません)。"
            + "exist / textIs / thisIs などを足してください"
    }

    public static let lastElementUnavailable =
        "まだ要素を掴んでいないうちに lastElement を読んだので、空です。先に掴む(select / exist / tap など)か、変数に持っておいてください"

    public static func verifyWithoutAssertions(message: String) -> String {
        "verify「\(message)」のブロックに検証がありません(何も確かめていません)。exist / textIs / thisIs などを足してください"
    }

    public static let noAssertions =
        "このシナリオには検証が1つもありません(アプリを操作するだけなので、アプリがどう壊れても成功のままです。screenLooksLike は数えません)。"
            + "expectation ブロックに exist / textIs / thisIs などを足してください"

    public static func healedSelector(location: String, old: String, new: String) -> String {
        "\(location) — セレクタ \"\(old)\" を \"\(new)\" に変えてください(ロケータの指紋照合(型+ラベル)で通りました)"
    }

    public static func fallbackSelector(location: String, old: String, fallback: String) -> String {
        "\(location) — \"\(old)\" は主のセレクタで解決できず、フォールバック \(fallback) で通りました(セレクタの更新を検討してください)"
    }

    public static func unknownIDs(listed: String, labelLike: Bool) -> String {
        "\(listed): このプロジェクトで撮ったスナップショットのどれにもこの id がありません(綴りの誤りかもしれません)。"
            + "まだ撮っていない画面の id なら、その画面で ft_snapshot を撮り直してください"
            + (labelLike ? "。`#` で始まるセレクタは id として読みます。`#` で始まるラベルに当てるには先頭に `=` を付けて書いてください(例 `=# 1`)" : "")
    }

    public static func imageOnlyLabel(label: String, description: String, advice: String) -> String {
        "\"\(label)\"(\(description)): このプロジェクトで撮ったスナップショットでは、このラベルを持つのは画像だけで、"
            + "型を書かないラベルは画像に当たりません — \(advice)"
    }

    public static func neverResolvedID(id: String, description: String) -> String {
        "`#\(id)` はこのシナリオの間に一度も解決できませんでした(\(description))。否定の検証は id の綴りを誤っていても通るので、"
            + "id が本当にあるか確かめてください"
    }

    public static func stubNeverUsed(request: String, seen: [String]) -> String {
        "stub \"\(request)\" は一度も使われませんでした。アプリが受け取ったのは本物のサーバーの応答です。"
            + "最初の stub の後にこのデバイスから来たリクエスト: \(seen.isEmpty ? "なし" : seen.joined(separator: "、"))"
    }

    public static func standIns(_ usage: StubUsage) -> String {
        var parts: [String] = []
        if usage.stubs > 0 { parts.append("stub \(usage.stubReplies) 回") }
        if !usage.fakes.isEmpty { parts.append("fake(\(usage.fakes.joined(separator: "、")))\(usage.fakeReplies) 回") }
        return "\(usage.marks) 応答の内訳: " + (parts + ["本物のサーバー \(usage.realReplies) 回"]).joined(separator: "、")
    }

    public static func fakeNeverUsed(name: String, paths: [String], seen: [String]) -> String {
        "fake \"\(name)\"(\(paths.joined(separator: "、")))には、リクエストが1件も来ませんでした。"
            + "このデバイスから来たリクエスト: \(seen.isEmpty ? "なし" : seen.joined(separator: "、"))"
    }

    public static func standInBlocksUnfinished(count: Int) -> String {
        "シナリオが終わったとき、stub / fake のブロックが\(count)件まだ動いていました。その中の誤りは報告されていません"
    }
    public static func standInUnserved(requests: [String]) -> String {
        "本物のサーバーが無い待ち受け(x-fleetest-fakes)で、stub にも fake にも当たらないリクエストに 502 を返しました: "
            + requests.joined(separator: "、")
    }

    public static func standInUnreachable(requests: [String]) -> String {
        "外部のサーバー(forwardTo)につなげなかったか、応答がありませんでした(アプリが先に接続を閉じていなければ、502 を返しています)。対象のリクエスト: " + requests.joined(separator: "、")
    }

    public static func refusedWritesUnknown(reason: String) -> String {
        "外部のサーバー(forwardTo)へ送られなかった書き込みがあったかを確認できませんでした(\(reason))"
    }

    public static func stubDropped(count: Int) -> String {
        "どのデバイスから来たか分からないリクエストを、スタブの中継が \(count) 件切断しました"
    }

    public static func stubReportMissing(reason: String) -> String {
        "stub が使われたかどうかを確かめられませんでした: \(reason)"
    }

    public static func checkIsOFFUnobserved(selector: String, description: String) -> String {
        "`\(selector)` は checkIsOFF を通りましたが、このシナリオの間にその要素はチェックの状態(オン・オフ)を一度も返しませんでした(\(description))。"
            + "チェックの状態を持たない要素(普通のボタン)や、「オン」か何も返さない実装(自前で描いた SwiftUI のボタン・iOS の Compose のチェックボックス)を"
            + "指しているなら、**どんな検証も通ります**。オンにして checkIsON も確かめてください"
    }

    public static func classifierUnavailable(name: String, error: String, isCheckState: Bool) -> String {
        "\(name) は見本の画像がありますが、このシナリオの間に学習・読み込みができませんでした: \(error)"
            + (isCheckState ? " — checkIsON / checkIsOFF はアクセシビリティの情報だけで判定しました" : "")
    }

    public static func classifierMismatches(name: String, shown: String, more: Int) -> String {
        "\(name) は自分の見本の画像を見分けられません: \(shown)" + (more > 0 ? " ほか \(more) 件" : "")
            + "。これらのラベルを分ける見本を足すか、紛らわしい見本を外してください(`fleetest vision check` で確かめられます)"
    }

    public static func ifCanSelectNeverMatched(selector: String) -> String {
        "ifCanSelect \"\(selector)\" はこのシナリオの間に一度も当たりませんでした"
            + "(セレクタが古いのかもしれません。当たらないことは失敗ではないので、気づかれないまま残ります)"
    }
}
