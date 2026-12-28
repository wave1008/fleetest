// 失敗ステップの「素性」の定義。
//
// **事実だけを置く**。「環境要因の失敗」「アプリが遅い」のような**原因の推定は置かない** ——
// アプリが重いのかマシンが混んでいるのかはツールから区別できず、推測を混ぜると
// 「誤った緑・誤った赤」を作る(受け手方針)。ここが答えるのは
// 「**どの経路で落ちたか**」だけで、それを何と読むかは読み手の仕事。
//
// 文字列は結果 JSON(FailedStepRecord.failureKind)に出る**機械可読な出口**なので、
// 一度出した rawValue は変えない(読み手の集計が黙って 0 件になる)。
//
// 運搬経路: StepExecutor.failureKindThisStep → StepOutcome.failureKind
//   → FTRuntime.recordStep → ScenarioEvent.failureKind → FailedStepRecord.failureKind
// 後発追加の Optional なので旧レコードもそのまま decode できる(StepNote と同じ理由)。

import Foundation

/// 失敗ステップがどの経路で落ちたか。**言えないときは nil**(推測で埋めない)
public enum StepFailureKind: String, Sendable, Codable, CaseIterable {
    /// 実行前の構文検証で落とした。**デバイスには1度も触っていない** = 端末やアプリの状態と無関係
    case selectorSyntax = "selector-syntax"

    /// 撃つ前の引数の検査(秒数・リンクの文字列)で断った。**デバイスには1度も触っていない**
    /// (`FlowStep.secondsArgumentViolation` / `linkTextArgumentViolation`)
    case argumentRejected = "argument-rejected"

    /// ロケータが解決できなかった(スクロール探索まで含めて、その要素が木に居ない)。
    /// 「画面が違う」と「セレクタが古い」を区別するものではない —— どちらもここに来る
    case notFound = "not-found"

    /// 要素は掴めたが、期待した値・状態と違った(textIs 等の不一致・可視性照合の不成立)
    case assertion = "assertion"

    /// ドライバ(ブリッジ)へ到達できなかった。接続拒否・応答なし・アプリのプロセス死を含む。
    /// **ステップの内容とは独立**に起きる形
    case driverUnreachable = "driver-unreachable"

    /// **このセッション自身が止めたアプリ**(terminateApp / terminate の後に launch していない)への操作が、接続できずに落ちた。
    /// ブリッジの不達ではなくシナリオの書き方の事実なので、run は再キューもブリッジ不達の帰属もしない
    /// (`DriverErrorContext.appFate == .stoppedBySession` から `DriverError` の case + 同伴データで決める)
    case appStoppedBySession = "app-stopped-by-session"

    /// **アプリが背面にあり(XCUITest の照会で確かめた)、iOS に一時停止された in-app ブリッジが答えなかった**。
    /// ブリッジの不達ではないので、run は再キューもブリッジの生存プローブもしない(`AppFate.inBackground`)
    case appInBackground = "app-in-background"

    /// **対象アプリのプロセスが居ない**(このセッションは止めていない。.ips が見つかったか、プロセスの照会で確かめた)ので、アプリの中の
    /// in-app ブリッジが答えなかった。ブリッジの不達ではないので振り直さない —— 実機は .ips を読めず `appCrash` が載らないので、
    /// この種別が無いと「不達」で結果ごと捨てられ、2回目が緑ならクラッシュするアプリが緑になる(`AppFate.crashed` / `.processGone`)。
    /// XCUITest ランナー・ホストが同じ事実で撃つ前に断った回(`DriverError.appNotRunning`)も同じ種別
    case appNotRunning = "app-not-running"

    /// ドライバは応答したがエラーを返した(HTTP のエラー応答)。到達はしている
    case driverError = "driver-error"

    /// ブリッジが撃つ前に断った: 掴んだ要素が撃つ直前の木で動いた・消えた(`ErrorResponse.reason` = `stale-ref`)。
    /// **届いていない**(撃ち直しの予算が尽きた回だけ失敗になる)。ブリッジは答えて木も読んでいるので、レーンの連続失敗には数える
    case staleRef = "stale-ref"

    /// ステップの実行が制限時間内に返らなかった(FTSync.commandTimeout)。waitForSettle で画面・木が `waitSeconds` までに
    /// 静止しなかったときもこれ(待つこと自体が目的のコマンドの時間切れ)
    case timeout = "timeout"

    /// 対象アプリがデバイスに入っていなかった(起動前の検査で確定した事実)
    case appNotInstalled = "app-not-installed"

    /// **OS のシステム UI(SpringBoard のアラート)がアプリを覆っていた**。XCUITest ランナーの
    /// `GET /systemalert` の申告であって推測ではない。
    /// **`iosAlertHandler` の登録が残っている間だけ**出る(判定の費用を登録した人だけが払う)。
    /// もう1つの出どころは `appSwitcher()` の後にスイッチャーが前面のままのステップ(`StepExecutor.appSwitcherRefusal`。
    /// XCUITest の覆いの照会で `SBSwitcherWindow` を見たときだけ)
    case systemUICovered = "system-ui-covered"

    /// **端末の表示条件(外観・文字サイズ)を設定したのに、in-app のアプリが受け取っていなかった**(`/status` の申告と期待の不一致が
    /// `DisplaySettingsLimits.appPropagationSeconds` 続いた)。設定値の読み返しは合っている。iOS の inapp-boost モードだけ。
    /// 親は次のシナリオの前に Simulator の SpringBoard を起こし直す(`DisplayRecoveryRequests`)
    case displayNotApplied = "display-not-applied"
}

/// **エラー自身が素性を名乗る**。`StepFailureKind.of(thrown:)` が文言ではなくこれを見るので、
/// 新しいエラー型を足す側が仕分けを持てる(FTCore が下位モジュールのエラー型を知らずに済む)。
/// 名乗れないエラーは**準拠しない** = nil のまま(「その他」に丸めない)。
public protocol StepFailureKindProviding {
    var stepFailureKind: StepFailureKind? { get }
}

/// このシナリオが止めた対象アプリへの手を、起こさずに断った(DSL の back() と、inapp-boost の XCUITest 側のドライバ
/// `AppAttachDriver` の activate の両方がこれを投げる。断り文は呼び手 = `FTDriveCore.revivalRefusal()` 等が作る)
public struct StoppedAppRefusal: LocalizedError, StepFailureKindProviding {
    public let message: String
    public init(message: String) { self.message = message }
    public var errorDescription: String? { message }
    public var stepFailureKind: StepFailureKind? { .appStoppedBySession }
}

extension StepFailureKind {
    /// 投げられたエラーの素性。**エラーの型が名乗るものだけを見る**
    /// (`StepFailureKindProviding`。localizedDescription の文言一致で仕分けると、
    /// 文言を直した瞬間に静かに分類が消える)。名乗らない型は nil = 推測しない
    public static func of(thrown error: Error) -> StepFailureKind? {
        (error as? StepFailureKindProviding)?.stepFailureKind
    }
}
