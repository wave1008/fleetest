// ユーザーが書く DSL コマンド(モジュールレベル自由関数)。
// 全て同期・非 throw。カレント実行コンテキスト(FTRuntime)を暗黙参照するので
// レシーバも `try await` も不要:
//
//     scenario {
//         scene(1, "正しい認証情報でログインできる") {
//             condition { launchApp() }
//             .action { type("#email", "a@b.c"); tap("#login_btn||ログイン") }
//             .expectation { exist("ようこそ") }
//         }
//     }
//
// セレクタを取るコマンドは**文字列版と型付き版(Sel)を1対1で併設**する。両者は同じ FTSelector に
// 畳んでから共通の impl を通るので、記録・失敗セマンティクス・ヒールは完全に同一
// (型付き版の書き方は Sel.swift)。
//
// 失敗セマンティクス: コマンド NG → 同一 scene 内の以降のコマンドは自動スキップ(記録あり)。
// ブロック内の生 Swift コードはスキップされないため、失敗後に走らせたくない処理は procedure { } に包む。

import Foundation
import FTCore

// MARK: - 構造(scenario / scene / CAE)

public func scenario(file: StaticString = #filePath, line: UInt = #line, _ body: () -> Void) {
    let core = FTRuntime.requireCore(command: "scenario")
    core.withState { core.scenarioCallSite = ("\(file)", Int(line)) }
    body()
    core.flushPendingDescription()
}

/// case は Swift 予約語のため scene と命名
public func scene(_ number: Int, _ title: String = "", _ body: () -> Void) {
    FTRuntime.requireCore(command: "scene").runScene(number, title, body)
}

/// CAE チェーン: condition { }.action { }.expectation { }
public struct CAEChain {
    @discardableResult
    public func condition(_ body: () -> Void) -> CAEChain {
        FTRuntime.requireCore(command: "condition").runSection("condition", body)
        return self
    }

    @discardableResult
    public func action(_ body: () -> Void) -> CAEChain {
        FTRuntime.requireCore(command: "action").runSection("action", body)
        return self
    }

    @discardableResult
    public func expectation(_ body: () -> Void) -> CAEChain {
        FTRuntime.requireCore(command: "expectation").runSection("expectation", body)
        return self
    }
}

@discardableResult
public func condition(_ body: () -> Void) -> CAEChain { CAEChain().condition(body) }

@discardableResult
public func action(_ body: () -> Void) -> CAEChain { CAEChain().action(body) }

@discardableResult
public func expectation(_ body: () -> Void) -> CAEChain { CAEChain().expectation(body) }

/// **出たら閉じてほしいアプリ内メッセージ**を宣言する(お知らせダイアログ・キャンペーン等)。
/// Shirates の**イレギュラーハンドラー**(TestContext.irregularHandler)に相当する。
/// 以降どのステップでも、出た時点で閉じてから本来の操作を続ける(アクションでも検証でも効く。
/// 各所に `ifCanSelect` を撒く必要がなくなる)。
/// **宣言の寿命はシナリオ1本**なので `beforeEach()` に書くのが定石(各 `@Test` の前に自動で入る)。
///
///     irregularHandler("#promo_modal", dismiss: "#btn_promo_close")
///     irregularHandler("#btn_announce_close")   // 検出したものをそのままタップする場合
///
/// **閉じ方はアプリ作者しか知らない**のでツールは推測しない = 宣言が無ければ何もしない。
/// 閉じたことは必ずステップの注記に残る(黙って閉じると、出続けている異常に気付けないため)。
/// 追加のスナップショットは取らない(操作前に持っているものへ照合するだけ)ので正常系のコストはゼロ。
/// **OS 側のダイアログ(権限・ATT 等)はここに書かない** — 別プロセス(SpringBoard)が描くのでアプリの木に載らない。
/// `iosAlertHandler` で予告する(宣言が無ければ閉じない。宣言なしで閉じるのは openURL の初回確認だけ)
/// `times` は**この宣言が外れるまでに閉じる合計回数**(`iosAlertHandler` と同じ意味)。書かなければ外れない。**0 以下は 1 に丸める** ——
/// 「閉じない宣言」は宣言しないのと同じなので、書き間違いを黙って通さない。1ステップで閉じる回数はこれと別に
/// `InterruptDismissalLimit.maxPerStep` までで打ち切る
public func irregularHandler(_ detect: String, dismiss: String? = nil,
                             times: Int? = nil,
                             file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "irregularHandler")
    let detectSelector = FTSelector.parse(detect)
    let dismissSelector = dismiss.map { FTSelector.parse($0) } ?? detectSelector
    // 宣言の時点で落とす(空・構文の誤りの宣言は黙って発火しない、または空ラベルの要素を割り込みと見て閉じる操作を撃つ)
    let declarationError = FTSelector.validationError(detect).map { "irregularHandler detect: \($0)" }
        ?? dismiss.flatMap { FTSelector.validationError($0) }.map { "irregularHandler dismiss: \($0)" }
    if let declarationError {
        rejectDeclaration(core, command: "irregularHandler", description: "irregularHandler \"\(detect)\"",
                          error: declarationError, kind: .selectorSyntax, file: file, line: line)
        return
    }
    // **セレクタ丸ごと渡す**(`||` / `(a|b)` の代替も)。primary だけだと日本語版の文言が閉じない
    core.addInterruptHandler(detect: detectSelector, dismiss: dismissSelector,
                             times: times)
}

public func irregularHandler(_ detect: Sel, dismiss: Sel? = nil,
                             times: Int? = nil,
                             file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "irregularHandler")
    let declarationError = detect.ftSelector.preflightError.map { "irregularHandler detect: \($0)" }
        ?? dismiss?.ftSelector.preflightError.map { "irregularHandler dismiss: \($0)" }
    if let declarationError {
        rejectDeclaration(core, command: "irregularHandler", description: "irregularHandler \"\(detect.ftSelector.text)\"",
                          error: declarationError, kind: .selectorSyntax, file: file, line: line)
        return
    }
    core.addInterruptHandler(detect: detect.ftSelector,
                             dismiss: (dismiss ?? detect).ftSelector,
                             times: times)
}

/// 宣言(`irregularHandler` / `iosAlertHandler`)の誤りを、宣言の時点で失敗ステップとして落とす(登録はしない)。
/// kind は呼び手が決める(irregularHandler = セレクタの構文 / iosAlertHandler = パターンの引数。既定を置かない)
func rejectDeclaration(_ core: FTDriveCore, command: String, description: String, error: String,
                       kind: StepFailureKind, file: StaticString, line: UInt) {
    core.perform(step: FlowStep(action: command), description: description, command: command,
                 commandError: error, commandErrorKind: kind, file: file, line: line)
}

/// **出たら押してほしい OS のシステムアラート**(権限ダイアログ・ATT 等)を予告する。
/// `irregularHandler`(アプリ内メッセージ用)の OS アラート版 —— あちらはアプリの木に載る
/// ものを閉じるが、**OS のアラートは別プロセス(SpringBoard)でアプリの木に載らない**ので、
/// XCUITest ランナー経由の別の監視(SystemUIGate)が要る。`iosMode` が inapp-boost / xcuitest のどちらでも効く。
///
///     iosAlertHandler(alert: "*写真ライブラリ*", button: "許可しない")
///     iosAlertHandler(alert: "*トラッキング*||*track your activity*",
///                        button: "許可||Allow")                        // 日英両対応(`||` で候補)
///
/// **`alert`(どのアラートか)は必須** —— ボタンのラベルだけでは「なんのウィンドウの
/// ボタンか」が読めず、無関係のアラート(別アプリの許可要求が前面に出る形)を押し得る。
/// `alert` も `button` も**セレクタと同じ記法**: `||` = 候補の和 /
/// `*` = 一致方法(bare = 完全一致・`x*` = 前方・`*x` = 後方・`*x*` = 部分)。
/// 題名にはアプリ名が埋め込まれるので、実用上 `alert` は `*x*` で書くことになる。
///
/// **`times` 枚(既定2)押したら登録は外れ**、全部外れたら監視も止まる(登録が無い間は判定の往復を1回も払わない)。
/// 1枚しか出ないと分かっていて、残りのステップで確認の時間を払いたくないなら `times: 1`。1未満は1として扱う。
/// `irregularHandler` の `times` も同じ意味(あちらは残しても遅くならないので、既定では外れない)。
/// アラートが出る操作の**前に**呼ぶこと(beforeEach() に書けば各 @Test の前に登録される)。
///
/// ボタンのラベルは**各分岐の完全一致**で、ツールは既定ボタンを推測しない(取り違えると
/// 意図しない権限のまま run が緑で進む)。押したことは必ず run ログに残る。
/// 登録があるのにアラートを覆ったまま押せなければ、そのステップは
/// `system-ui-covered` で失敗し、**実際に画面に在るボタン名**をメッセージに出す
public func iosAlertHandler(alert: String, button: String, times: Int = SystemAlertRule.defaultTimes,
                            file: StaticString = #filePath, line: UInt = #line) {
    let core = FTRuntime.requireCore(command: "iosAlertHandler")
    if let error = ValuePattern.patternError(alert, argument: "alert")
        ?? ValuePattern.patternError(button, argument: "button") {
        rejectDeclaration(core, command: "iosAlertHandler", description: "iosAlertHandler alert: \"\(alert)\" button: \"\(button)\"",
                          error: error, kind: .argumentRejected, file: file, line: line)
        return
    }
    core.addSystemAlertRule(SystemAlertRule(alert: alert, button: button, times: times))
}

@available(*, unavailable, message: "specify which alert this button belongs to: iosAlertHandler(alert: \"*title part*\", button: \"label\") — a bare button label can press the wrong window's button")
public func iosAlertHandler(_ button: String) { fatalError() }

// MARK: - セレクタを取るコマンドの共通経路

extension FTSelector {
    /// FlowStep のフォールバック欄(空なら nil = 既存の JSON 表現を保つ)
    var stepFallbacks: [FlowLocator]? { fallbacks.isEmpty ? nil : fallbacks }
}

/// 実行前の検証は FTSelector.preflightError に集約(文字列=構文検証 / 型付き=組み立て時の誤り)。
/// 戻り値は status に加え**照合済み要素**も運ぶ(exist 系だけが使い、他は status のみ見て捨てる)。
/// **暗黙保持(`lastElement`)の唯一の更新点でもある** —— セレクタを取るコマンドは全部ここを通るので、
/// 個々のコマンドへ書き足す必要が無い(足し忘れが「更新されるコマンド」の一貫性を壊す)
/// held: FTElement のチェーンだけが渡す「既に掴んである要素」。満たしていればデバイスを見ない
/// (FTDriveCore.perform の高速経路)
@discardableResult
func perform(_ command: String, _ selector: FTSelector, step: FlowStep,
                     description: String, held: ElementInfo? = nil, commandError: String? = nil,
                     commandErrorKind: StepFailureKind = .argumentRejected,
                     file: StaticString, line: UInt) -> PerformResult {
    let core = FTRuntime.requireCore(command: command)
    let result = core.perform(step: step, description: description, command: command,
                              selectorText: selector.text,
                              selectorError: selector.preflightError, commandError: commandError,
                              commandErrorKind: commandErrorKind, heldElement: held,
                              file: file, line: line)
    if definesSingleElement(step) {
        core.lastResolvedElement = FTElement(selector: selector, matched: result.element)
    }
    return result
}

/// `lastElement` を差し替えるステップか。**要素を1つに定めないもの**(不在・個数)は差し替えない
/// = 直前に掴んだ要素をそのまま残す(`notExist` は「何も掴んでいない」であって
/// 「掴めなかった」ではないため。Shirates も dontExist で lastElement を差し替えない)。
/// ここを通るのはセレクタを取るコマンドだけなので locator の有無は見ない
/// (セレクタを取らない `swipe` / `launchApp` 等は core.perform を直接呼ぶ = 差し替わらない)
private func definesSingleElement(_ step: FlowStep) -> Bool {
    // waitForSettle の要素は比べる範囲の指定であって、掴んだ要素ではない
    step.assert != "notExists" && step.assert != "count" && step.action != "waitForSettle"
}

// MARK: - scroll: 引数

/// 各コマンドの `scroll:` に渡す値。**スクロールの指定はこの引数だけ**で行う。
/// 向き(コンテンツ基準。`.down` = 下に読み進める)か、`.noScroll` = **`withScrollDown { }` 等の中でも
/// この1コマンドだけ送らない**。引数を省く(nil)のは「ブロックの文脈に従う」で、`.noScroll` とは別
/// (解決は `FTDriveCore.effectiveScroll` の1箇所)。
/// `FTScrollDirection` に混ぜないのは、向きを取る側(`scrollTo(direction:)`・`withScroll*`・MCP)に
/// 「送らない」が書けてしまうため
public enum FTScrollOption: Sendable, Equatable {
    case down, up, right, left
    case noScroll

    public init(_ direction: FTScrollDirection) {
        switch direction {
        case .down: self = .down
        case .up: self = .up
        case .right: self = .right
        case .left: self = .left
        }
    }

    /// 送る向き(`.noScroll` は nil)
    public var direction: FTScrollDirection? {
        switch self {
        case .down: return .down
        case .up: return .up
        case .right: return .right
        case .left: return .left
        case .noScroll: return nil
        }
    }
}

// MARK: - 操作コマンド

/// FlowStep.settle への写し(true = 既定 = nil。false だけを載せる)
func stepSettle(_ settle: Bool) -> Bool? { settle ? nil : false }

/// settle: false = **この1コマンドだけ操作後の整定待ちを飛ばす**(既定 true)。飛ばすのはブリッジの整定
/// (iOS の XCUITest では XCTest の完了通知の待ちを含む)とホスト側の木の整定で、次のステップは動いている
/// 最中の画面を見うる。確認の待ち(type の読み返し・rotateTo の到達・焦点・起動完了)と操作前の待ちは残る。
/// 操作コマンドの `settle:` はすべて同じ(他の箇所は「`settle:` は tap を参照」と書く)。
/// waitSeconds: 要素解決を待つ上限秒(0 = 初回スナップショットのみ。出るか不定の要素を
/// `ifCanSelect` で見るときの空振り ~0.7s を数十msに短縮)。省略時は既定の再試行(約0.7秒)
/// scroll: 指定するとタップ前に**その方向へスクロールしながら要素を探す**
/// (Shirates の tapWithScrollDown 相当。省略時はブロックの文脈に従い、文脈も無ければ現在画面だけを見る。
/// `.noScroll` は文脈があっても送らない = `FTScrollOption`)。
/// 方向は**コンテンツ基準**(標準用語どおり `.down` = 下に読み進める。Shirates の ScrollDirection と同じ)
@discardableResult
public func tap(_ selector: String, holdSeconds: Double = FlowStep.defaultTapHoldSeconds,
                maxGestureSeconds: Double? = nil,
                containerInference: Bool? = nil,
                fastSwipe: Bool? = nil,
                linkText: String? = nil,
                settle: Bool = true,
                waitSeconds: Double? = nil,
                scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    tapImpl(FTSelector.parse(selector), holdSeconds: holdSeconds, maxGestureSeconds: maxGestureSeconds,
            settle: settle, waitSeconds: waitSeconds, linkText: linkText,
            scroll: scroll, maxSwipes: maxSwipes, containerInference: containerInference,
            fastSwipe: fastSwipe,
            file: file, line: line)
}

@discardableResult
public func tap(_ selector: Sel, holdSeconds: Double = FlowStep.defaultTapHoldSeconds,
                maxGestureSeconds: Double? = nil,
                containerInference: Bool? = nil,
                fastSwipe: Bool? = nil,
                linkText: String? = nil,
                settle: Bool = true,
                waitSeconds: Double? = nil,
                scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    tapImpl(selector.ftSelector, holdSeconds: holdSeconds, maxGestureSeconds: maxGestureSeconds,
            settle: settle, waitSeconds: waitSeconds, linkText: linkText,
            scroll: scroll, maxSwipes: maxSwipes, containerInference: containerInference,
            fastSwipe: fastSwipe,
            file: file, line: line)
}

/// `scroll:` は**同じステップに畳む**(別の scrollTo ステップを作らない)。
/// 利用者が書いたのは1コマンドなので記録も1行にする — 書いていない行が現れると、
/// その行はソース行を持たないためジャンプも修正提案の照合もできず、説明の要る状態になる。
/// `withScrollDown(scrollFrame:) { }` が積んだスクロール領域を FlowStep 用に解決する。
/// **探索するときだけ意味を持つ**(scroll 未指定 = 現在画面だけを見るので領域は無関係)
/// 文脈の式は `runWithScrollContext` が積む前に検査済み(誤りなら積まない)なので、ここでは誤りを見ない
func contextScrollFrame(_ core: FTDriveCore, scrolling: Bool) -> FlowLocator? {
    guard scrolling, let expression = core.effectiveScrollFrame(nil) else { return nil }
    return FTSelector.scrollFrameLocator(expression).locator
}

/// 明示の `scrollFrame:`(なければ文脈の式)を解く。誤りは `commandError` として step の失敗理由にする
func resolvedScrollFrame(_ core: FTDriveCore, _ explicit: String?) -> (locator: FlowLocator?, error: String?) {
    guard let expression = core.effectiveScrollFrame(explicit) else { return (nil, nil) }
    return FTSelector.scrollFrameLocator(expression)
}

/// 探索の実体は StepExecutor.runScrollSearch(scrollTo コマンドと共有)
func tapImpl(_ selector: FTSelector, holdSeconds: Double, maxGestureSeconds: Double?,
             settle: Bool, waitSeconds: Double?, linkText: String? = nil,
             scroll: FTScrollOption?, maxSwipes: Int?, containerInference: Bool?, fastSwipe: Bool?,
             file: StaticString, line: UInt) -> FTElement {
    let core = FTRuntime.requireCore(command: "tap")
    let noScroll: Bool? = scroll == .noScroll ? true : nil  // 下で `scroll` を解決後の向きで覆う前に読む(DR-332)
    let scroll = core.effectiveScroll(scroll)
    var step = FlowStep(action: "tap", locator: selector.primary,
                        fallbacks: selector.stepFallbacks,
                        direction: scroll?.swipe.rawValue,
                        timeout: waitSeconds, maxSwipes: scroll == nil ? nil : (maxSwipes ?? core.tunables.defaultMaxSwipes),
                        // 既定(0 = 通常タップ)は載せない(生成コードを太らせない)
                        duration: holdSeconds == FlowStep.defaultTapHoldSeconds ? nil : holdSeconds,
                        maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle),
                        containerInference: core.effectiveContainerInference(containerInference),
                        fastSwipe: core.effectiveFastSwipe(fastSwipe),
                        scrollFrame: contextScrollFrame(core, scrolling: scroll != nil),
                        linkText: linkText)
    step.noScroll = noScroll
    let hold = holdSeconds == FlowStep.defaultTapHoldSeconds ? "" : " (hold \(FTSeconds.format(holdSeconds))s)"
    let result = perform("tap", selector, step: step,
                         description: "tap \"\(selector.text)\"" + hold,
                         file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// **押している間だけ**出る部品(ツールチップ等)を確認するための長押し。`tap(sel, holdSeconds:)`
/// は1ステップの中で押して離すので、離した後にしか検証が走らずこの種の部品を確認できない。
/// `hold` はブリッジが自分の時計で `holdSeconds` 秒後に指を離す(応答はそれを待たない)ので、
/// **ブロックの中身は指が下がっている間に走る**。
///
///     hold("#btn_tooltip_anchor", holdSeconds: 3) {
///         select("#txt_tooltip").textIs("これはツールチップです")
///     }
///
/// ブロックが `holdSeconds` より長く掛かったら、その後は指が上がった状態でブロックの残りが進む
/// (注記 `hold-ended-before-block`。失敗にはしない)。**hold は入れ子にできない**
/// (前の hold が離れる前に次の hold を送ると失敗する)。対象が解決できなければブロックは走らない
/// (`select` と同じ書き方で ifCanSelect のような分岐は作れない —— hold は「押せる前提」のコマンド)。
/// iOS の in-app ブリッジは座標での押下を持たないため、inapp-boost モードではこの押下だけ XCUITest 側で行う
/// (tap の長押しと同じフォールバック)
@discardableResult
public func hold(_ selector: String, holdSeconds: Double? = nil,
                 maxGestureSeconds: Double? = nil,
                 settle: Bool = true,
                 waitSeconds: Double? = nil,
                 scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                 file: StaticString = #filePath, line: UInt = #line,
                 _ body: () -> Void) -> FTElement {
    holdImpl(FTSelector.parse(selector), holdSeconds: holdSeconds, maxGestureSeconds: maxGestureSeconds,
            settle: settle, waitSeconds: waitSeconds, scroll: scroll, maxSwipes: maxSwipes,
            file: file, line: line, body)
}

@discardableResult
public func hold(_ selector: Sel, holdSeconds: Double? = nil,
                 maxGestureSeconds: Double? = nil,
                 settle: Bool = true,
                 waitSeconds: Double? = nil,
                 scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                 file: StaticString = #filePath, line: UInt = #line,
                 _ body: () -> Void) -> FTElement {
    holdImpl(selector.ftSelector, holdSeconds: holdSeconds, maxGestureSeconds: maxGestureSeconds,
            settle: settle, waitSeconds: waitSeconds, scroll: scroll, maxSwipes: maxSwipes,
            file: file, line: line, body)
}

/// **常にホストの `finishHold` まで進む**: ブロックが正常終了しても、その中の失敗でシナリオが
/// 中断していても、`FTDriveCore.finishHold` がブリッジの離し時刻まで待つ(中断中は `holdEnd` という
/// ステップ自体は実行されず記録だけ残るので、待ちは `finishHold` の内側で別途行う)
func holdImpl(_ selector: FTSelector, holdSeconds: Double?, maxGestureSeconds: Double?,
             settle: Bool, waitSeconds: Double?, scroll: FTScrollOption?, maxSwipes: Int?,
             file: StaticString, line: UInt, _ body: () -> Void) -> FTElement {
    let core = FTRuntime.requireCore(command: "hold")
    let holdSeconds = holdSeconds ?? core.tunables.defaultHoldDuration
    let noScroll: Bool? = scroll == .noScroll ? true : nil  // 下で `scroll` を解決後の向きで覆う前に読む(DR-332)
    let scroll = core.effectiveScroll(scroll)
    var step = FlowStep(action: "holdStart", locator: selector.primary,
                        fallbacks: selector.stepFallbacks,
                        direction: scroll?.swipe.rawValue,
                        timeout: waitSeconds, maxSwipes: scroll == nil ? nil : (maxSwipes ?? core.tunables.defaultMaxSwipes),
                        duration: holdSeconds,
                        maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle),
                        scrollFrame: contextScrollFrame(core, scrolling: scroll != nil))
    step.noScroll = noScroll
    let description = "hold \"\(selector.text)\" (\(FTSeconds.format(holdSeconds))s)"
    let result = perform("hold", selector, step: step, description: description, file: file, line: line)
    // 押している間(中のステップと離す操作)は減速しない(FTDriveCore.holdsInProgress)
    core.holdsInProgress += 1
    switch result.status {
    case .passed, .passedViaFallback, .healed:
        body()
    case .failed, .skipped, .inconclusive:
        core.noteUnexecutedBlock()
    }
    core.finishHold(description: "release \"\(selector.text)\"", settle: settle, file: file, line: line)
    core.holdsInProgress -= 1
    return FTElement(selector: selector, matched: result.element)
}

/// フォーカス中の要素にテキストを送信する(直前の tap でフォーカスした欄など。ロケータ指定なし)。
/// ref なし = ブリッジがフォーカス中要素へ入力する(StepExecutor がロケータ解決を挟まず driver.type(ref: nil) を呼ぶ)。
/// **セレクタを渡す引数落としは実行前に落とす**(FTSelector.selectorLikeInputError)
public func type(_ text: String, replace: Bool = true, fastReplace: Bool = true, settle: Bool = true,
                 file: StaticString = #filePath, line: UInt = #line) {
    var step = FlowStep(action: "type", text: text, settle: stepSettle(settle))
    step.replace = replace
    step.fastReplace = fastReplace
    let suffix = replace ? "" : " (append)"
    // **改行等はログ・レポート表示のためにエスケープする** —— 生のまま埋めると
    // `type("xyz\n")` の描画行がそこで割れる。ステップ自身に送るテキスト(`step.text`)は
    // 生のまま(実際に打鍵する内容は変えない)
    let core = FTRuntime.requireCore(command: "type")
    core.perform(step: step,
                 description: "type \"\(StepDescription.escapingControlCharacters(text))\"\(suffix)",
                 command: "type",
                 commandError: FTSelector.selectorLikeInputError(text)
                     ?? emptyTypeRefusal(text, replace: replace, dryRun: core.isDryRun),
                 file: file, line: line)
}

/// 空文字の入力は replace が既定(true)のときだけ通す(欄を空にする形)。replace: false は何も起きないので断る(`ft_batch` の `type` と同じ)。
/// 空白だけの文字列は入力として正しい(空白を打つ)ので断らない。**dry-run では断らない**(DR-211。画面から読んだ値・run メモが
/// 空になるので、正しいシナリオが dry-run だけ赤になる。注記 `dry-run-empty-text` は `FTDriveCore.perform` の dry-run の分岐が付ける)
func emptyTypeRefusal(_ text: String, replace: Bool, dryRun: Bool) -> String? {
    guard text.isEmpty, !replace, !dryRun else { return nil }
    return "type: nothing to type (the text is empty) — to empty a field use clearInput(), or drop replace: false to type an empty string"
}

extension FTDriveCore {
    /// dry-run で値が空だった行の注記(DR-211。付けるのは `perform` の dry-run の分岐)。空の入力(replace: false)と、文字の検証の空の期待値
    static func dryRunEmptyValueNotes(_ step: FlowStep) -> [StepNote] {
        if step.action == "type", (step.text ?? "").isEmpty, step.replace != true { return [.dryRunEmptyText] }
        if step.countsAsAssertion, let expected = step.expected, expected.isEmpty { return [.dryRunEmptyExpected] }
        return []
    }
}

/// フォーカス中の入力欄で Enter を押す(IME の改行/送信アクション相当。Shirates pressEnter 対応。
/// ref なし=ブリッジがフォーカス中要素へ作用する)。
public func pressEnter(settle: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
    let step = FlowStep(action: "pressEnter", settle: stepSettle(settle))
    FTRuntime.requireCore(command: "pressEnter")
        .perform(step: step, description: "pressEnter", command: "pressEnter", file: file, line: line)
}

/// フォーカス中の入力欄を空にする(ref なし。ブリッジがフォーカス中要素へ作用する)。
public func clearInput(settle: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
    let step = FlowStep(action: "clearInput", settle: stepSettle(settle))
    FTRuntime.requireCore(command: "clearInput")
        .perform(step: step, description: "clearInput", command: "clearInput", file: file, line: line)
}

/// waitSeconds: 要素解決を待つ上限秒(0 = 初回スナップショットのみ)。省略時は既定の再試行(約0.7秒)
@discardableResult
public func type(_ selector: String, _ text: String, replace: Bool = true, fastReplace: Bool = true, settle: Bool = true,
                 waitSeconds: Double? = nil,
                 scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                 file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    typeImpl(FTSelector.parse(selector), text, replace: replace, fastReplace: fastReplace, settle: settle, waitSeconds: waitSeconds,
             scroll: scroll, maxSwipes: maxSwipes, file: file, line: line)
}

@discardableResult
public func type(_ selector: Sel, _ text: String, replace: Bool = true, fastReplace: Bool = true, settle: Bool = true,
                 waitSeconds: Double? = nil,
                 scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                 file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    typeImpl(selector.ftSelector, text, replace: replace, fastReplace: fastReplace, settle: settle, waitSeconds: waitSeconds,
             scroll: scroll, maxSwipes: maxSwipes, file: file, line: line)
}

/// `FTElement.type(_:)` も通る(記録・失敗の文言・伏せ字化を自由関数と同一に保つ)
func typeImpl(_ selector: FTSelector, _ text: String, replace: Bool, fastReplace: Bool, settle: Bool, waitSeconds: Double?,
                      scroll: FTScrollOption?, maxSwipes: Int?,
                      file: StaticString, line: UInt) -> FTElement {
    let core = FTRuntime.requireCore(command: "type")
    let noScroll: Bool? = scroll == .noScroll ? true : nil  // 下で `scroll` を解決後の向きで覆う前に読む(DR-332)
    let scroll = core.effectiveScroll(scroll)
    var step = FlowStep(action: "type", locator: selector.primary,
                        fallbacks: selector.stepFallbacks,
                        text: text, direction: scroll?.swipe.rawValue, timeout: waitSeconds,
                        maxSwipes: scroll == nil ? nil : (maxSwipes ?? core.tunables.defaultMaxSwipes),
                        settle: stepSettle(settle),
                        scrollFrame: contextScrollFrame(core, scrolling: scroll != nil))
    step.noScroll = noScroll
    step.replace = replace
    step.fastReplace = fastReplace
    let suffix = replace ? "" : " (append)"
    // 表示だけエスケープする(打鍵内容の `step.text` は生のまま)
    let result = perform("type", selector, step: step,
                         description: "type \"\(selector.text)\" \"\(StepDescription.escapingControlCharacters(text))\"\(suffix)",
                         commandError: emptyTypeRefusal(text, replace: replace,
                                                        dryRun: FTRuntime.requireCore(command: "type").isDryRun),
                         file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// waitSeconds: 要素解決を待つ上限秒(0 = 初回スナップショットのみ)。省略時は既定の再試行(約0.7秒)
/// scroll: 指定するとクリア前に**その方向へスクロールしながら要素を探す**
@discardableResult
public func clearInput(_ selector: String, settle: Bool = true, waitSeconds: Double? = nil,
                       scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                       file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    clearInputImpl(FTSelector.parse(selector), settle: settle, waitSeconds: waitSeconds,
                   scroll: scroll, maxSwipes: maxSwipes, file: file, line: line)
}

@discardableResult
public func clearInput(_ selector: Sel, settle: Bool = true, waitSeconds: Double? = nil,
                       scroll: FTScrollOption? = nil, maxSwipes: Int? = nil,
                       file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    clearInputImpl(selector.ftSelector, settle: settle, waitSeconds: waitSeconds,
                   scroll: scroll, maxSwipes: maxSwipes, file: file, line: line)
}

private func clearInputImpl(_ selector: FTSelector, settle: Bool, waitSeconds: Double?,
                            scroll: FTScrollOption?, maxSwipes: Int?,
                            file: StaticString, line: UInt) -> FTElement {
    let core = FTRuntime.requireCore(command: "clearInput")
    let noScroll: Bool? = scroll == .noScroll ? true : nil  // 下で `scroll` を解決後の向きで覆う前に読む(DR-332)
    let scroll = core.effectiveScroll(scroll)
    var step = FlowStep(action: "clearInput", locator: selector.primary,
                        fallbacks: selector.stepFallbacks,
                        direction: scroll?.swipe.rawValue, timeout: waitSeconds,
                        maxSwipes: scroll == nil ? nil : (maxSwipes ?? core.tunables.defaultMaxSwipes),
                        settle: stepSettle(settle),
                        scrollFrame: contextScrollFrame(core, scrolling: scroll != nil))
    step.noScroll = noScroll
    let result = perform("clearInput", selector, step: step,
                         description: "clearInput \"\(selector.text)\"",
                         file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// `settle:` は tap を参照
public func swipe(_ direction: FTSwipeDirection,
                  settle: Bool = true,
                  file: StaticString = #filePath, line: UInt = #line) {
    let step = FlowStep(action: "swipe", direction: direction.rawValue, settle: stepSettle(settle))
    FTRuntime.requireCore(command: "swipe")
        .perform(step: step, description: "swipe \(direction.rawValue)", command: "swipe", file: file, line: line)
}

/// Rotates the app UI to the given orientation (`.portrait` / `.landscape` — the contract is what
/// the app ends up in, not how the device is tilted; see `FTOrientation`). The original orientation
/// (captured on the first call in this scenario) is restored automatically when the scenario ends.
/// `settle:` は tap を参照(回転の到達を確かめる待ちは settle: false でも残る)
public func rotateTo(_ orientation: FTOrientation, settle: Bool = true,
                     file: StaticString = #filePath, line: UInt = #line) {
    let step = FlowStep(action: "rotateTo", direction: orientation.rawValue, settle: stepSettle(settle))
    FTRuntime.requireCore(command: "rotateTo")
        .perform(step: step, description: "rotateTo \(orientation.rawValue)", command: "rotateTo", file: file, line: line)
}

/// **座標を直接タップする**(Shirates(Classic) の `tap(x:y:)` 準拠)。
/// 座標は snapshot の screen と**同じ座標系**: iOS = pt / Android = px(**dp ではない**)。
/// `swipePointToPoint` と同じ規約で、`ft_snapshot` の frame・`ft_tap` の x/y とも一致する。
///
/// **セレクタで指せるなら `tap(sel)` を使うこと** —— 座標はレイアウトが動いた瞬間に別の物を
/// 叩く。それでも要る場面がある: 実測(気象庁のページを Android Chrome で開いた画面)では、
/// **ページ本体が a11y に1要素も公開されず**
/// `ft_swipe scrollFrame` も `ft_drag` も効かない = 座標しか手が無かった。
/// 固定コーパス47画面の実測でも、操作可能な要素の 9.3% は書けるセレクタを持たない。
///
/// **Shirates との差**(準拠表に記載): 座標は `Int` ではなく `Double`(fleetest の
/// 座標コマンドは全部 `Double`。`swipePointToPoint` と揃える)/ `repeat:` `safeMode:` は持たない
/// (あちらは tap を swipe で合成するための引数。fleetest はドライバに座標タップの口がある)
public func tap(x: Double, y: Double, holdSeconds: Double = FlowStep.defaultTapHoldSeconds,
                maxGestureSeconds: Double? = nil,
                settle: Bool = true,
                file: StaticString = #filePath, line: UInt = #line) {
    coordinateTap(x: x, y: y, holdSeconds: holdSeconds, maxGestureSeconds: maxGestureSeconds,
                 settle: settle, description: "tap (\(x), \(y))", file: file, line: line)
}

/// 座標タップの本体(`tap(x:y:)` と、findImage で見つけた要素の `FTElement.tap()` が共有する)。
/// **FlowStep を通す**(ft_batch の `tap x: y:` と同じ経路): システム UI の門・秒数の検査・
/// 直前の操作記録のリセットは StepExecutor の入口にしか無い
func coordinateTap(x: Double, y: Double, holdSeconds: Double, maxGestureSeconds: Double?,
                   settle: Bool, description: String, paced: Bool = true, file: StaticString, line: UInt) {
    let step = FlowStep(action: "tap",
                        duration: holdSeconds == FlowStep.defaultTapHoldSeconds ? nil : holdSeconds,
                        maxGestureSeconds: maxGestureSeconds, settle: stepSettle(settle), x: x, y: y)
    FTRuntime.requireCore(command: "tap")
        .perform(step: step, description: description, command: "tap", paced: paced, file: file, line: line)
}

/// 2点間ドラッグ(座標は snapshot の screen と同じ座標系。iOS = pt / Android = px)。
/// スライダー・並べ替え等、要素ではなく座標で操作したいときに使う。durationSeconds 省略時は 1.5 秒
/// (RunTunables.defaultSwipeDuration。Shirates の Const.SWIPE_DURATION_SECONDS 準拠)
public func swipePointToPoint(startX: Double, startY: Double, endX: Double, endY: Double,
                              durationSeconds: Double? = nil,
                              maxGestureSeconds: Double? = nil,
                              settle: Bool = true,
                              file: StaticString = #filePath, line: UInt = #line) {
    // 実体は StepExecutor.executeDirectPointToPoint(撃つのは dragWithFallback だけ)
    let step = FlowStep(action: "swipePointToPoint",
                        duration: durationSeconds,
                        maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle),
                        x: startX, y: startY, toX: endX, toY: endY)
    FTRuntime.requireCore(command: "swipePointToPoint")
        .perform(step: step,
                 description: "swipePointToPoint (\(startX), \(startY)) → (\(endX), \(endY))",
                 command: "swipePointToPoint", file: file, line: line)
}

// MARK: - マップ系のジェスチャ(ピンチ・ダブルタップ・斜めパン)

/// **対象領域の中心を基点に、比率で指を動かす**(斜め可)。マップ・キャンバスのパン用。
/// 比率は対象の幅・高さに対する割合で、**符号は指の向き**(dxRatio > 0 = 指を右へ =
/// コンテンツは左へ動く。`swipe` と同じ規約)。対角に動かすには両方を非 0 にする。
/// 座標を直接指定したいときは `swipePointToPoint`(こちらは pt/px)。
///
///     swipeBy(dxRatio: -0.3, dyRatio: -0.3)          // 画面中心から左上へ
///     swipeBy("#map", dxRatio: 0.4, dyRatio: -0.2)   // その要素の中で右上へ
///
/// durationSeconds 省略時は `swipePointToPoint` と同じ 1.5 秒(RunTunables.defaultSwipeDuration。**ゆっくり引くと慣性が乗らない**ので、
/// 移動量を読みたいマップのパンでは短くしない)
public func swipeBy(dxRatio: Double, dyRatio: Double,
                    durationSeconds: Double? = nil,
                    maxGestureSeconds: Double? = nil,
                    settle: Bool = true,
                    file: StaticString = #filePath, line: UInt = #line) {
    let step = FlowStep(action: "swipeBy",
                        duration: durationSeconds,
                        maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle),
                        dxRatio: dxRatio, dyRatio: dyRatio)
    FTRuntime.requireCore(command: "swipeBy")
        .perform(step: step, description: "swipeBy (\(dxRatio), \(dyRatio))",
                 command: "swipeBy", file: file, line: line)
}

@discardableResult
public func swipeBy(_ selector: String, dxRatio: Double, dyRatio: Double,
                    durationSeconds: Double? = nil,
                    maxGestureSeconds: Double? = nil,
                    settle: Bool = true,
                    waitSeconds: Double? = nil,
                    file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    swipeByImpl(FTSelector.parse(selector), dxRatio: dxRatio, dyRatio: dyRatio,
                durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
                settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func swipeBy(_ selector: Sel, dxRatio: Double, dyRatio: Double,
                    durationSeconds: Double? = nil,
                    maxGestureSeconds: Double? = nil,
                    settle: Bool = true,
                    waitSeconds: Double? = nil,
                    file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    swipeByImpl(selector.ftSelector, dxRatio: dxRatio, dyRatio: dyRatio,
                durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
                settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

private func swipeByImpl(_ selector: FTSelector, dxRatio: Double, dyRatio: Double,
                         durationSeconds: Double?, maxGestureSeconds: Double?,
                         settle: Bool, waitSeconds: Double?,
                         file: StaticString, line: UInt) -> FTElement {
    let step = FlowStep(action: "swipeBy", locator: selector.primary,
                        fallbacks: selector.stepFallbacks, timeout: waitSeconds,
                        duration: durationSeconds,
                        maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle),
                        dxRatio: dxRatio, dyRatio: dyRatio)
    let result = perform("swipeBy", selector, step: step,
                         description: "swipeBy \"\(selector.text)\" (\(dxRatio), \(dyRatio))",
                         file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// ダブルタップ(マップの拡大・カード展開等)。セレクタ無しは**画面中心**。
/// **2回タップに分解しない**: ホスト↔ブリッジの往復が入ると OS のダブルタップ判定時間を
/// 超えて2回の単タップになる。ブリッジ側の1操作として撃つ
public func doubleTap(settle: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
    FTRuntime.requireCore(command: "doubleTap")
        .perform(step: FlowStep(action: "doubleTap", settle: stepSettle(settle)), description: "doubleTap",
                 command: "doubleTap", file: file, line: line)
}

/// 座標のダブルタップ(座標は snapshot の screen と同じ座標系。iOS = pt / Android = px)。
/// 要素を掴まないので戻り値なし。**セレクタで指せるならそちらを使う**(`tap(x:y:)` と同じ規律)。
/// FlowStep を通す(`coordinateTap` と同じ理由)。StepExecutor は x/y 付きを専用経路へ振り分ける
/// (`gestureActions` の対象未指定経路は x/y を見ず画面中心を撃つ)
public func doubleTap(x: Double, y: Double, settle: Bool = true,
                      file: StaticString = #filePath, line: UInt = #line) {
    FTRuntime.requireCore(command: "doubleTap")
        .perform(step: FlowStep(action: "doubleTap", settle: stepSettle(settle), x: x, y: y),
                 description: "doubleTap (\(x), \(y))", command: "doubleTap", file: file, line: line)
}

@discardableResult
public func doubleTap(_ selector: String, settle: Bool = true, waitSeconds: Double? = nil,
                      file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    doubleTapImpl(FTSelector.parse(selector), settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func doubleTap(_ selector: Sel, settle: Bool = true, waitSeconds: Double? = nil,
                      file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    doubleTapImpl(selector.ftSelector, settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

private func doubleTapImpl(_ selector: FTSelector, settle: Bool, waitSeconds: Double?,
                           file: StaticString, line: UInt) -> FTElement {
    let step = FlowStep(action: "doubleTap", locator: selector.primary,
                        fallbacks: selector.stepFallbacks, timeout: waitSeconds,
                        settle: stepSettle(settle))
    let result = perform("doubleTap", selector, step: step,
                         description: "doubleTap \"\(selector.text)\"", file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// ピッカーのホイール(iOS の pickerWheel・Android の NumberPicker)を値で1回で合わせる。
/// 値は表示の文字(`"09"` `"30 minutes"`)か、数字だけなら先頭の整数での一致(`"19"` は `"19時"` にも合う)。
/// セレクタは**ホイール1本**を指すこと(日時ピッカー全体ではなく中のホイール)。pickerWheel 以外・複数本は撃たずに失敗
@discardableResult
public func setPickerValue(_ selector: String, _ value: String, waitSeconds: Double? = nil,
                           file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    setPickerValueImpl(FTSelector.parse(selector), value, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func setPickerValue(_ selector: Sel, _ value: String, waitSeconds: Double? = nil,
                           file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    setPickerValueImpl(selector.ftSelector, value, waitSeconds: waitSeconds, file: file, line: line)
}

private func setPickerValueImpl(_ selector: FTSelector, _ value: String, waitSeconds: Double?,
                                file: StaticString, line: UInt) -> FTElement {
    let core = FTRuntime.requireCore(command: "setPickerValue")
    // `scroll:` 引数は持たない。`withScroll* { }` の中だけ文脈の向きで探索する(ブロックの外では探索しない)
    let scroll = core.effectiveScroll(nil)
    let step = FlowStep(action: "setPickerValue", locator: selector.primary,
                        fallbacks: selector.stepFallbacks, text: value, direction: scroll?.swipe.rawValue, timeout: waitSeconds,
                        maxSwipes: scroll == nil ? nil : core.tunables.defaultMaxSwipes,
                        scrollFrame: contextScrollFrame(core, scrolling: scroll != nil))
    let result = perform("setPickerValue", selector, step: step,
                         description: "setPickerValue \"\(selector.text)\" \"\(value)\"", file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// スライダーを値で1回で合わせる。値は**木の value に出る数**(`valueIs` が読むもの): iOS の UIKit / SwiftUI / RN は割合の
/// `"75%"`、Compose は `"75.0"`、Android は範囲の単位の `"75"`。単位(%)は無視して数で比べる。
/// id が外側の入れ物に付いていて中にスライダーが1つあれば、その中のスライダーを動かす。止まった値が違えば失敗
@discardableResult
public func setSliderValue(_ selector: String, _ value: Double, waitSeconds: Double? = nil,
                           file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    setSliderValueImpl(FTSelector.parse(selector), value, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func setSliderValue(_ selector: Sel, _ value: Double, waitSeconds: Double? = nil,
                           file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    setSliderValueImpl(selector.ftSelector, value, waitSeconds: waitSeconds, file: file, line: line)
}

private func setSliderValueImpl(_ selector: FTSelector, _ value: Double, waitSeconds: Double?,
                                file: StaticString, line: UInt) -> FTElement {
    let text = SliderValueLoop.format(value)
    let core = FTRuntime.requireCore(command: "setSliderValue")
    // `scroll:` 引数は持たない。`withScroll* { }` の中だけ文脈の向きで探索する(ブロックの外では探索しない)
    let scroll = core.effectiveScroll(nil)
    let step = FlowStep(action: "setSliderValue", locator: selector.primary,
                        fallbacks: selector.stepFallbacks, text: text, direction: scroll?.swipe.rawValue, timeout: waitSeconds,
                        maxSwipes: scroll == nil ? nil : core.tunables.defaultMaxSwipes,
                        scrollFrame: contextScrollFrame(core, scrolling: scroll != nil))
    let result = perform("setSliderValue", selector, step: step,
                         description: "setSliderValue \"\(selector.text)\" \(text)", file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// 2本指を開くピンチ = **拡大**(scale > 1)。セレクタ無しは画面全体が対象。
///
///     pinchOut()                    // 2倍に拡大
///     pinchOut("#map", scale: 3.0)  // その要素を対象に3倍
///
/// **iOS の XCUITest 経路では対象要素を identifier で引く**(座標指定の多点ジェスチャが無い)。
/// identifier の無い要素を指定した場合はアプリ全体のピンチに落ち、注記が残る。
/// Android と iOS の in-app は領域の中心で2本指を合成するので identifier に依らない。
/// **フレームワークとブリッジで成否が分かれる**組み合わせがある(表は docs/commands.md)
public func pinchOut(scale: Double = FlowStep.defaultPinchOutScale,
                     durationSeconds: Double? = nil,
                     maxGestureSeconds: Double? = nil,
                     settle: Bool = true,
                     file: StaticString = #filePath, line: UInt = #line) {
    untargetedPinch(action: "pinchOut", scale: scale, durationSeconds: durationSeconds,
                    maxGestureSeconds: maxGestureSeconds, settle: settle, file: file, line: line)
}

@discardableResult
public func pinchOut(_ selector: String, scale: Double = FlowStep.defaultPinchOutScale,
                     durationSeconds: Double? = nil,
                     maxGestureSeconds: Double? = nil,
                     settle: Bool = true,
                     waitSeconds: Double? = nil,
                     file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    pinchImpl(FTSelector.parse(selector), action: "pinchOut", scale: scale,
              durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
              settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func pinchOut(_ selector: Sel, scale: Double = FlowStep.defaultPinchOutScale,
                     durationSeconds: Double? = nil,
                     maxGestureSeconds: Double? = nil,
                     settle: Bool = true,
                     waitSeconds: Double? = nil,
                     file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    pinchImpl(selector.ftSelector, action: "pinchOut", scale: scale,
              durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
              settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

/// 2本指を閉じるピンチ = **縮小**(0 < scale < 1)。対象の決め方は `pinchOut` と同じ
public func pinchIn(scale: Double = FlowStep.defaultPinchInScale,
                    durationSeconds: Double? = nil,
                    maxGestureSeconds: Double? = nil,
                    settle: Bool = true,
                    file: StaticString = #filePath, line: UInt = #line) {
    untargetedPinch(action: "pinchIn", scale: scale, durationSeconds: durationSeconds,
                    maxGestureSeconds: maxGestureSeconds, settle: settle, file: file, line: line)
}

@discardableResult
public func pinchIn(_ selector: String, scale: Double = FlowStep.defaultPinchInScale,
                    durationSeconds: Double? = nil,
                    maxGestureSeconds: Double? = nil,
                    settle: Bool = true,
                    waitSeconds: Double? = nil,
                    file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    pinchImpl(FTSelector.parse(selector), action: "pinchIn", scale: scale,
              durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
              settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func pinchIn(_ selector: Sel, scale: Double = FlowStep.defaultPinchInScale,
                    durationSeconds: Double? = nil,
                    maxGestureSeconds: Double? = nil,
                    settle: Bool = true,
                    waitSeconds: Double? = nil,
                    file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    pinchImpl(selector.ftSelector, action: "pinchIn", scale: scale,
              durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
              settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

/// 対象なし = 画面全体(掴む要素が無いので何も返さない)。倍率と向きの食い違い(pinchOut に scale < 1 等)は
/// StepExecutor が失敗にする(判定を1箇所に置く)
private func untargetedPinch(action: String, scale: Double, durationSeconds: Double?,
                             maxGestureSeconds: Double?, settle: Bool, file: StaticString, line: UInt) {
    let step = pinchStep(nil, action: action, scale: scale, durationSeconds: durationSeconds,
                         maxGestureSeconds: maxGestureSeconds, settle: settle, waitSeconds: nil)
    FTRuntime.requireCore(command: action)
        .perform(step: step, description: "\(action) x\(scale)", command: action, file: file, line: line)
}

private func pinchImpl(_ selector: FTSelector, action: String, scale: Double,
                       durationSeconds: Double?, maxGestureSeconds: Double?,
                       settle: Bool, waitSeconds: Double?,
                       file: StaticString, line: UInt) -> FTElement {
    let step = pinchStep(selector, action: action, scale: scale, durationSeconds: durationSeconds,
                         maxGestureSeconds: maxGestureSeconds, settle: settle, waitSeconds: waitSeconds)
    let result = perform(action, selector, step: step, description: "\(action) \"\(selector.text)\" x\(scale)",
                         file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

private func pinchStep(_ selector: FTSelector?, action: String, scale: Double, durationSeconds: Double?,
                       maxGestureSeconds: Double?, settle: Bool, waitSeconds: Double?) -> FlowStep {
    FlowStep(action: action, locator: selector?.primary,
             fallbacks: selector?.stepFallbacks, timeout: waitSeconds,
             duration: durationSeconds,
             maxGestureSeconds: maxGestureSeconds,
             settle: stepSettle(settle),
             scale: scale)
}

/// 要素間のドラッグ(スライダー・並べ替え・部分領域のスクロール等、要素を掴んで動かす操作用)。
/// **終点(to)はヒール・自己修復の対象外**(始点だけが解決連鎖を持つ)
@discardableResult
public func swipeElementToElement(_ from: String, _ to: String,
                                  durationSeconds: Double? = nil,
                                  maxGestureSeconds: Double? = nil,
                                  settle: Bool = true,
                                  waitSeconds: Double? = nil,
                                  file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    swipeElementToElementImpl(FTSelector.parse(from), FTSelector.parse(to),
                              durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
                              settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func swipeElementToElement(_ from: Sel, _ to: Sel,
                                  durationSeconds: Double? = nil,
                                  maxGestureSeconds: Double? = nil,
                                  settle: Bool = true,
                                  waitSeconds: Double? = nil,
                                  file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    swipeElementToElementImpl(from.ftSelector, to.ftSelector,
                              durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
                              settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

private func swipeElementToElementImpl(_ from: FTSelector, _ to: FTSelector,
                                       durationSeconds: Double?, maxGestureSeconds: Double?,
                                       settle: Bool, waitSeconds: Double?,
                                       file: StaticString, line: UInt) -> FTElement {
    let step = FlowStep(action: "swipeElementToElement", locator: from.primary,
                        fallbacks: from.stepFallbacks, endLocator: to.primary,
                        timeout: waitSeconds,
                        duration: durationSeconds,
                        maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle))
    let result = perform("swipeElementToElement", from, step: step,
                         description: "swipeElementToElement \"\(from.text)\" → \"\(to.text)\"",
                         commandError: to.preflightError.map { "invalid selector syntax in the end selector: \($0)" },
                         commandErrorKind: .selectorSyntax,
                         file: file, line: line)
    return FTElement(selector: from, matched: result.element)
}

// MARK: - 汎用ジェスチャ(指ごとの時刻つき経路。pinchOut/pinchIn/doubleTap/swipeBy で表せない動きに使う)

/// ひと続きの多点ジェスチャ(指を離さずに再生する)。各 `FTFinger` は対象の枠に対する比率座標
/// (0...1)で押し始め、ブロックの中で `.move(x:y:durationSeconds:)` / `.hold(seconds:)` を
/// 順に積む(最後の点で離す。指を離す操作は書かない)。セレクタ無しは画面全体が対象。
///
///     gesture("#pad") {
///         FTFinger(x: 0.2, y: 0.5).move(x: 0.8, y: 0.5, durationSeconds: 0.3)
///     }
///
/// 本数・秒数・画面内かの検査はホスト側(`TouchGesture.validate`)の1箇所に集約する
/// (ここでは検査しない)
public func gesture(maxGestureSeconds: Double? = nil, settle: Bool = true,
                    file: StaticString = #filePath, line: UInt = #line,
                    @FTGestureBuilder _ body: () -> [FTFinger]) {
    untargetedGesture(fingers: body(), maxGestureSeconds: maxGestureSeconds, settle: settle,
                      file: file, line: line)
}

@discardableResult
public func gesture(_ selector: String, maxGestureSeconds: Double? = nil, settle: Bool = true,
                    waitSeconds: Double? = nil,
                    file: StaticString = #filePath, line: UInt = #line,
                    @FTGestureBuilder _ body: () -> [FTFinger]) -> FTElement {
    gestureImpl(FTSelector.parse(selector), fingers: body(), maxGestureSeconds: maxGestureSeconds,
                settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func gesture(_ selector: Sel, maxGestureSeconds: Double? = nil, settle: Bool = true,
                    waitSeconds: Double? = nil,
                    file: StaticString = #filePath, line: UInt = #line,
                    @FTGestureBuilder _ body: () -> [FTFinger]) -> FTElement {
    gestureImpl(selector.ftSelector, fingers: body(), maxGestureSeconds: maxGestureSeconds,
                settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

/// 指の本数・秒数・画面内かの検査は StepExecutor 側の `TouchGesture.validate` に集約する(判定を1箇所に置く)。
/// 対象なし = 画面全体(掴む要素が無いので何も返さない)
private func untargetedGesture(fingers: [FTFinger], maxGestureSeconds: Double?, settle: Bool,
                               file: StaticString, line: UInt) {
    let step = FlowStep(action: "gesture", maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle), gesture: fingers)
    FTRuntime.requireCore(command: "gesture")
        .perform(step: step, description: "gesture (\(gestureShape(fingers)))", command: "gesture",
                 file: file, line: line)
}

private func gestureImpl(_ selector: FTSelector, fingers: [FTFinger], maxGestureSeconds: Double?,
                         settle: Bool, waitSeconds: Double?, file: StaticString, line: UInt) -> FTElement {
    let step = FlowStep(action: "gesture", locator: selector.primary,
                        fallbacks: selector.stepFallbacks, timeout: waitSeconds,
                        maxGestureSeconds: maxGestureSeconds, settle: stepSettle(settle), gesture: fingers)
    let result = perform("gesture", selector, step: step,
                         description: "gesture \"\(selector.text)\" (\(gestureShape(fingers)))",
                         file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

/// 説明文の「N fingers, Xs」。秒の合計は浮動小数の誤差が出る(0.3 × 3 = 0.8999…)ので 1/100 に丸める
private func gestureShape(_ fingers: [FTFinger]) -> String {
    let fingerWord = fingers.count == 1 ? "finger" : "fingers"
    let seconds = FTSeconds.format(((fingers.map(\.endSeconds).max() ?? 0) * 100).rounded() / 100)
    return "\(fingers.count) \(fingerWord), \(seconds)s"
}

// MARK: - フリック(Shirates 準拠のコマンド名。画面基点8種)

/// swipe/scroll と低レベル実装は同じ(等速の1ストローク・加速なし)だが、既定の
/// durationSeconds/intervalSeconds が短い(Shirates の FLICK_DURATION/INTERVAL_SECONDS 準拠)。
/// `scrollableElement` 引数は持たない(scrollFrame のセレクタ式で足りる)。
/// centerTo系4種は startMarginRatio を取らない(始点は常に中心)。
public func flickCenterToTop(scrollFrame: String? = nil,
                             durationSeconds: Double? = nil,
                             maxGestureSeconds: Double? = nil,
                             repeat times: Int = 1,
                             intervalSeconds: Double? = nil,
                             settle: Bool = true,
                             file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.centerToTop, scrollFrame: scrollFrame, startMarginRatio: nil,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

public func flickCenterToBottom(scrollFrame: String? = nil,
                                durationSeconds: Double? = nil,
                                maxGestureSeconds: Double? = nil,
                                repeat times: Int = 1,
                                intervalSeconds: Double? = nil,
                                settle: Bool = true,
                                file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.centerToBottom, scrollFrame: scrollFrame, startMarginRatio: nil,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

public func flickCenterToLeft(scrollFrame: String? = nil,
                              durationSeconds: Double? = nil,
                              maxGestureSeconds: Double? = nil,
                              repeat times: Int = 1,
                              intervalSeconds: Double? = nil,
                              settle: Bool = true,
                              file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.centerToLeft, scrollFrame: scrollFrame, startMarginRatio: nil,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

public func flickCenterToRight(scrollFrame: String? = nil,
                               durationSeconds: Double? = nil,
                               maxGestureSeconds: Double? = nil,
                               repeat times: Int = 1,
                               intervalSeconds: Double? = nil,
                               settle: Bool = true,
                               file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.centerToRight, scrollFrame: scrollFrame, startMarginRatio: nil,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

/// startMarginRatio 省略時は scrollRight 等と同じ既定(`FTScrollDefaults`。実測値 0.2)を使う ——
/// Shirates の 0.2 を別途持ち込まない(承認済み差分)
public func flickLeftToRight(scrollFrame: String? = nil,
                             startMarginRatio: Double? = nil,
                             durationSeconds: Double? = nil,
                             maxGestureSeconds: Double? = nil,
                             repeat times: Int = 1,
                             intervalSeconds: Double? = nil,
                             settle: Bool = true,
                             file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.leftToRight, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

public func flickRightToLeft(scrollFrame: String? = nil,
                             startMarginRatio: Double? = nil,
                             durationSeconds: Double? = nil,
                             maxGestureSeconds: Double? = nil,
                             repeat times: Int = 1,
                             intervalSeconds: Double? = nil,
                             settle: Bool = true,
                             file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.rightToLeft, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

public func flickBottomToTop(scrollFrame: String? = nil,
                             startMarginRatio: Double? = nil,
                             durationSeconds: Double? = nil,
                             maxGestureSeconds: Double? = nil,
                             repeat times: Int = 1,
                             intervalSeconds: Double? = nil,
                             settle: Bool = true,
                             file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.bottomToTop, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

public func flickTopToBottom(scrollFrame: String? = nil,
                             startMarginRatio: Double? = nil,
                             durationSeconds: Double? = nil,
                             maxGestureSeconds: Double? = nil,
                             repeat times: Int = 1,
                             intervalSeconds: Double? = nil,
                             settle: Bool = true,
                             file: StaticString = #filePath, line: UInt = #line) {
    flickImpl(.topToBottom, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
             durationSeconds: durationSeconds, maxGestureSeconds: maxGestureSeconds,
             settle: settle, times: times, intervalSeconds: intervalSeconds,
             file: file, line: line)
}

private let flickCommandNames: [FlickKind: String] = [
    .centerToTop: "flickCenterToTop", .centerToBottom: "flickCenterToBottom",
    .centerToLeft: "flickCenterToLeft", .centerToRight: "flickCenterToRight",
    .leftToRight: "flickLeftToRight", .rightToLeft: "flickRightToLeft",
    .bottomToTop: "flickBottomToTop", .topToBottom: "flickTopToBottom",
]

private func flickImpl(_ kind: FlickKind, scrollFrame: String?, startMarginRatio: Double?,
                       durationSeconds: Double?, maxGestureSeconds: Double?,
                       settle: Bool, times: Int, intervalSeconds: Double?,
                       file: StaticString, line: UInt) {
    let name = flickCommandNames[kind] ?? "flick"
    let core = FTRuntime.requireCore(command: name)
    let frame = resolvedScrollFrame(core, scrollFrame)
    let step = FlowStep(action: "flick", direction: kind.rawValue,
                        maxSwipes: max(1, times),
                        duration: durationSeconds,
                        maxGestureSeconds: maxGestureSeconds,
                        settle: stepSettle(settle),
                        scrollFrame: frame.locator,
                        startMarginRatio: startMarginRatio,
                        intervalSeconds: intervalSeconds)
    core.perform(step: step, description: name + (times > 1 ? " ×\(times)" : ""),
                command: name, commandError: frame.error, commandErrorKind: .selectorSyntax,
                file: file, line: line)
}

// MARK: - スクロール(Shirates 準拠のコマンド名)

/// 1回スクロールする(`repeat` 回ぶん繰り返す)。**コンテンツ基準**なので `scrollDown` は
/// 下に読み進める = 指は上へ動く。fleetest のブリッジは全画面スワイプのみなので、
/// `scrollFrame` はスクロールさせたい領域のセレクタ式(Shirates と同じく式で受ける)。
/// **省略時は画面中央基準の全画面スワイプ**で、マージン指定も無視される
/// (全画面固定のままスパンを変えると始点がスクロール領域の外に出る。design/ 参照)。
/// 時間指定(scrollDurationSeconds / scrollIntervalSeconds)は持たない(承認済み差分)
public func scrollDown(scrollFrame: String? = nil,
                       startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                       repeat times: Int = 1,
                       settle: Bool = true,
                       file: StaticString = #filePath, line: UInt = #line) {
    scrollImpl(.down, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
               endMarginRatio: endMarginRatio, settle: settle, times: times, file: file, line: line)
}

public func scrollUp(scrollFrame: String? = nil,
                     startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                     repeat times: Int = 1,
                     settle: Bool = true,
                     file: StaticString = #filePath, line: UInt = #line) {
    scrollImpl(.up, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
               endMarginRatio: endMarginRatio, settle: settle, times: times, file: file, line: line)
}

public func scrollRight(scrollFrame: String? = nil,
                        startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                        repeat times: Int = 1,
                        settle: Bool = true,
                        file: StaticString = #filePath, line: UInt = #line) {
    scrollImpl(.right, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
               endMarginRatio: endMarginRatio, settle: settle, times: times, file: file, line: line)
}

public func scrollLeft(scrollFrame: String? = nil,
                       startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                       repeat times: Int = 1,
                       settle: Bool = true,
                       file: StaticString = #filePath, line: UInt = #line) {
    scrollImpl(.left, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
               endMarginRatio: endMarginRatio, settle: settle, times: times, file: file, line: line)
}

private func scrollImpl(_ direction: FTScrollDirection, scrollFrame: String?,
                        startMarginRatio: Double?, endMarginRatio: Double?,
                        settle: Bool, times: Int,
                        file: StaticString, line: UInt) {
    let core = FTRuntime.requireCore(command: "scroll\(direction.rawValue.capitalized)")
    let frame = resolvedScrollFrame(core, scrollFrame)
    let step = FlowStep(action: "scroll", direction: direction.swipe.rawValue,
                        maxSwipes: max(1, times),
                        settle: stepSettle(settle),
                        scrollFrame: frame.locator,
                        startMarginRatio: startMarginRatio, endMarginRatio: endMarginRatio)
    core.perform(step: step,
                 description: "scroll\(direction.rawValue.capitalized)"
                     + (times > 1 ? " ×\(times)" : ""),
                 command: "scroll\(direction.rawValue.capitalized)", commandError: frame.error,
                 commandErrorKind: .selectorSyntax, file: file, line: line)
}

/// スクロール領域の端まで送る(**画面が変化しなくなるまで**。maxSwipes は暴走を止める上限で、
/// 到達しなかったときはステップに注記が付く)
public func scrollToBottom(scrollFrame: String? = nil,
                           startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                           settle: Bool = true,
                           maxSwipes: Int = FlowStep.defaultMaxEdgeSwipes,
                           file: StaticString = #filePath, line: UInt = #line) {
    scrollToEdgeImpl(.down, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
                     endMarginRatio: endMarginRatio, settle: settle, maxSwipes: maxSwipes, file: file, line: line)
}

public func scrollToTop(scrollFrame: String? = nil,
                        startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                        settle: Bool = true,
                        maxSwipes: Int = FlowStep.defaultMaxEdgeSwipes,
                        file: StaticString = #filePath, line: UInt = #line) {
    scrollToEdgeImpl(.up, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
                     endMarginRatio: endMarginRatio, settle: settle, maxSwipes: maxSwipes, file: file, line: line)
}

public func scrollToRightEdge(scrollFrame: String? = nil,
                              startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                              settle: Bool = true,
                              maxSwipes: Int = FlowStep.defaultMaxEdgeSwipes,
                              file: StaticString = #filePath, line: UInt = #line) {
    scrollToEdgeImpl(.right, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
                     endMarginRatio: endMarginRatio, settle: settle, maxSwipes: maxSwipes, file: file, line: line)
}

public func scrollToLeftEdge(scrollFrame: String? = nil,
                             startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                             settle: Bool = true,
                             maxSwipes: Int = FlowStep.defaultMaxEdgeSwipes,
                             file: StaticString = #filePath, line: UInt = #line) {
    scrollToEdgeImpl(.left, scrollFrame: scrollFrame, startMarginRatio: startMarginRatio,
                     endMarginRatio: endMarginRatio, settle: settle, maxSwipes: maxSwipes, file: file, line: line)
}

private func scrollToEdgeImpl(_ direction: FTScrollDirection, scrollFrame: String?,
                              startMarginRatio: Double?, endMarginRatio: Double?,
                              settle: Bool, maxSwipes: Int, file: StaticString, line: UInt) {
    let names: [FTScrollDirection: String] = [
        .down: "scrollToBottom", .up: "scrollToTop",
        .right: "scrollToRightEdge", .left: "scrollToLeftEdge",
    ]
    let core = FTRuntime.requireCore(command: names[direction] ?? "scrollToEdge")
    let frame = resolvedScrollFrame(core, scrollFrame)
    let step = FlowStep(action: "scrollToEdge", direction: direction.swipe.rawValue,
                        maxSwipes: maxSwipes,
                        settle: stepSettle(settle),
                        scrollFrame: frame.locator,
                        startMarginRatio: startMarginRatio, endMarginRatio: endMarginRatio)
    core.perform(step: step, description: names[direction] ?? "scrollToEdge",
                 command: names[direction] ?? "scrollToEdge", commandError: frame.error,
                 commandErrorKind: .selectorSyntax, file: file, line: line)
}

/// ブロック内の `tap` / `exist` を**スクロールしながら**解決する(明示の `scroll:` があればそちらが優先)。
/// Shirates の withScrollDown { } 相当
public func withScrollDown(scrollFrame: String? = nil, file: StaticString = #filePath, line: UInt = #line,
                        _ body: () -> Void) {
    FTRuntime.requireCore(command: "withScrollDown")
        .runWithScrollContext(.direction(.down), scrollFrame: scrollFrame, file: file, line: line, body)
}

public func withScrollUp(scrollFrame: String? = nil, file: StaticString = #filePath, line: UInt = #line,
                        _ body: () -> Void) {
    FTRuntime.requireCore(command: "withScrollUp")
        .runWithScrollContext(.direction(.up), scrollFrame: scrollFrame, file: file, line: line, body)
}

public func withScrollRight(scrollFrame: String? = nil, file: StaticString = #filePath, line: UInt = #line,
                        _ body: () -> Void) {
    FTRuntime.requireCore(command: "withScrollRight")
        .runWithScrollContext(.direction(.right), scrollFrame: scrollFrame, file: file, line: line, body)
}

public func withScrollLeft(scrollFrame: String? = nil, file: StaticString = #filePath, line: UInt = #line,
                        _ body: () -> Void) {
    FTRuntime.requireCore(command: "withScrollLeft")
        .runWithScrollContext(.direction(.left), scrollFrame: scrollFrame, file: file, line: line, body)
}

/// 外側の withScroll* を打ち消して、ブロック内は現在画面だけで解決する
public func withoutScroll(_ body: () -> Void) {
    FTRuntime.requireCore(command: "withoutScroll").runWithScrollContext(.none, body)
}

/// ブロック内のコマンドで、容器の推測に依存する補正(見切れ判定・掴み直し・救済ドラッグ・
/// 見えている部分を撃つ座標補正・壊れた座標の候補除外)を止める
public func withoutContainerInference(_ body: () -> Void) {
    FTRuntime.requireCore(command: "withoutContainerInference").runWithContainerInference(false, body)
}

/// ブロック内のコマンドで、スワイプの高速化(ゆっくりのドラッグの短い形)を止める。
/// プロファイルの `fastSwipe` が false なら元から常に無効(このブロックで有効にはならない)
public func withoutFastSwipe(_ body: () -> Void) {
    FTRuntime.requireCore(command: "withoutFastSwipe").runWithFastSwipe(false, body)
}

// MARK: - スクロール

/// 要素が見つかるまでスクロールする(見つかったら成功。タップはしない)。
/// `waitSeconds:` を書くと、1度も動かないままの探索はその秒数の間は端と確定せず送り直す
/// (読み込み中の一覧が後から伸びる形。省略 = 従来どおり)
@discardableResult
public func scrollTo(_ selector: String, direction: FTScrollDirection = .down,
                     scrollFrame: String? = nil,
                     startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                     containerInference: Bool? = nil,
                     fastSwipe: Bool? = nil,
                     settle: Bool = true,
                     waitSeconds: Double? = nil,
                     maxSwipes: Int? = nil,
                     file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    scrollToImpl(FTSelector.parse(selector), direction: direction, scrollFrame: scrollFrame,
                 startMarginRatio: startMarginRatio, endMarginRatio: endMarginRatio,
                 maxSwipes: maxSwipes, containerInference: containerInference, fastSwipe: fastSwipe,
                 settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

@discardableResult
public func scrollTo(_ selector: Sel, direction: FTScrollDirection = .down,
                     scrollFrame: String? = nil,
                     startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                     containerInference: Bool? = nil,
                     fastSwipe: Bool? = nil,
                     settle: Bool = true,
                     waitSeconds: Double? = nil,
                     maxSwipes: Int? = nil,
                     file: StaticString = #filePath, line: UInt = #line) -> FTElement {
    scrollToImpl(selector.ftSelector, direction: direction, scrollFrame: scrollFrame,
                 startMarginRatio: startMarginRatio, endMarginRatio: endMarginRatio,
                 maxSwipes: maxSwipes, containerInference: containerInference, fastSwipe: fastSwipe,
                 settle: settle, waitSeconds: waitSeconds, file: file, line: line)
}

private func scrollToImpl(_ selector: FTSelector, direction: FTScrollDirection,
                          scrollFrame: String?, startMarginRatio: Double?,
                          endMarginRatio: Double?, maxSwipes: Int?, containerInference: Bool?, fastSwipe: Bool?,
                          settle: Bool, waitSeconds: Double?,
                          file: StaticString, line: UInt) -> FTElement {
    let core = FTRuntime.requireCore(command: "scrollTo")
    let frame = resolvedScrollFrame(core, scrollFrame)
    let step = FlowStep(action: "scrollTo", locator: selector.primary,
                        fallbacks: selector.stepFallbacks,
                        direction: direction.swipe.rawValue, timeout: waitSeconds, maxSwipes: maxSwipes ?? core.tunables.defaultMaxSwipes,
                        settle: stepSettle(settle),
                        containerInference: core.effectiveContainerInference(containerInference),
                        fastSwipe: core.effectiveFastSwipe(fastSwipe),
                        scrollFrame: frame.locator,
                        startMarginRatio: startMarginRatio, endMarginRatio: endMarginRatio)
    let result = perform("scrollTo", selector, step: step, description: "scrollTo \"\(selector.text)\"",
                         commandError: frame.error, commandErrorKind: .selectorSyntax, file: file, line: line)
    return FTElement(selector: selector, matched: result.element)
}

