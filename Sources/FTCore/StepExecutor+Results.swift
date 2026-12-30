// StepExecutor+Results.swift
// FM フック(ReplayDelegate)・結果型(StepResult / StepTiming / StepOutcome)・SnapshotFreshness。実行機本体は StepExecutor.swift

import Foundation

// MARK: - FM フックと結果型(FTCore は FoundationModels に依存しない)

/// FM フック。実装は FTFoundationModels 側(画面検証・occlusion-guard)。
public protocol ReplayDelegate: AnyObject {
    /// 画像を渡せるか。**実行器は OS の版(FMVisionSupport)を直接見ずにこれを聞く** —— OS で決めると、偽の delegate を渡したテストが
    /// macOS 26 の機械で FM の段を1度も通らずに落ちる(M4Max で約 96 件)。既定実装を置かない(渡し忘れをコンパイルで止める)
    var acceptsImages: Bool { get }
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)?
    /// occlusion-guard: ツリー上は一致した要素が、実際にスクショ上で覆われず/切れず/
    /// 明瞭に描画されているかを FM に照合させる。visible=false なら assert を誤った緑として反転する。
    /// 戻り nil = 判定不能(FM 不可・画像不正)で、ガードは何もしない(pass のまま)。
    /// state は TranscriptMatch.State の rawValue のいずれか(FTCore は FM 非依存
    /// のため文字列で受ける)。既定実装は nil(ガード無効時・非対応 delegate は素通り)。
    /// observedText は FM が実際に読み取れた文字列(切り分け用。空 = 何も読めなかった)。
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)?
}

public extension ReplayDelegate {
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)? {
        nil
    }
}

public struct StepResult: Sendable {
    public enum Status: Sendable {
        case passed
        case passedViaFallback(FlowLocator)
        case healed(FlowLocator)
        case failed(String)
        case skipped(String)
        /// verify のブロックにアサーションが1つも無かった等、passed でも failed でもなく
        /// 「結論が出ない」状態(ユーザー決定)。シナリオは中断しない = 失敗扱いしない
        case inconclusive(String)
    }
    public let index: Int
    public let description: String
    public let status: Status
    /// scene 番号(ScenarioEvent.scene 由来)。RunOrchestrator 経由(並列実行)でのみ設定され、
    /// StepExecutor が直接組み立てる場合は scene の概念を知らないため常に nil
    public let scene: Int?
    /// scene タイトル(ScenarioEvent.sceneTitle 由来)
    public let sceneTitle: String?
    /// condition / action / expectation(ScenarioEvent.section 由来。CAE ブロック外や
    /// scene の外で発生した情報行は nil)
    public let section: String?
    /// true = fixSuggestion に伴う合成行(「💡 修正提案: …」固定文言。ScenarioRunner.runOne
    /// 参照)。実際のコマンド実行結果ではないため、機械可読 NDJSON(fleetest api run)では
    /// 除外する目印として使う(人間向けの表示には含める)
    public let synthetic: Bool
    /// ステップの所要時間内訳。--profile 並列実行ではサブプロセスの
    /// ScenarioEvent から復元される(ScenarioRunner.stepResult(from:) 参照)。合成行は nil
    public let timing: StepTiming?
    /// 結果確定時刻(ISO8601+ミリ秒。ScenarioEvent.at 由来)。--profile 並列実行の NDJSON
    /// 再構築(ApiRunCommand.ndjsonLines)で失わないよう運ぶ。逐次実行等の合成行は nil
    public let at: String?
    /// ScenarioEvent の同名欄(command / failureKind / notes / guarded)。並列経路の NDJSON 再構築で
    /// 落とさないために運ぶ(逐次経路はイベントをそのまま流すので落ちない)。nil = 言えない
    public let command: String?
    public let failureKind: String?
    public let notes: [String]?
    public let guarded: Bool?
    /// ScenarioEvent.response(応答時間計測)。並列経路の NDJSON 再構築で落とさないために運ぶ
    public let response: ResponseMeasurementRecord?
    /// ScenarioEvent.trace(判定の足跡)。並列経路の NDJSON 再構築で落とさないために運ぶ。nil = 無い
    public let trace: [StepTraceEntry]?
    /// ScenarioEvent.comment(ソースコメント)。ログはこちらを description より優先して出す。並列経路の NDJSON 再構築でも運ぶ
    public let comment: String?
    /// ScenarioEvent.continuesLine(同じ行の続き)。並列経路の NDJSON 再構築でも運ぶ
    public let continuesLine: Bool?
    /// ScenarioEvent.depth(ブロックの入れ子の深さ)・note(ステップの注記)。並列経路の NDJSON 再構築でも運ぶ
    public let depth: Int?
    public let note: String?
    /// ScenarioEvent.startsSection(節の初め)。並列経路の NDJSON 再構築でも運ぶ
    public let startsSection: Bool?

    public init(index: Int, description: String, status: Status,
                scene: Int? = nil, sceneTitle: String? = nil, section: String? = nil,
                synthetic: Bool = false, timing: StepTiming? = nil, at: String? = nil,
                command: String? = nil, failureKind: String? = nil,
                notes: [String]? = nil, guarded: Bool? = nil,
                response: ResponseMeasurementRecord? = nil,
                comment: String? = nil, continuesLine: Bool? = nil, depth: Int? = nil, note: String? = nil, startsSection: Bool? = nil,
                trace: [StepTraceEntry]? = nil) {
        self.response = response
        self.trace = trace
        self.comment = comment
        self.continuesLine = continuesLine
        self.depth = depth
        self.note = note
        self.startsSection = startsSection
        self.index = index
        self.description = description
        self.status = status
        self.scene = scene
        self.sceneTitle = sceneTitle
        self.section = section
        self.synthetic = synthetic
        self.timing = timing
        self.at = at
        self.command = command
        self.failureKind = failureKind
        self.notes = notes
        self.guarded = guarded
    }
}

/// ステップ 1 回分の時間内訳(計測は ContinuousClock。単位はミリ秒)。
/// durationMs はステップ全体の所要。snapshotMs/actionMs/waitMs は StepExecutor が計測できた
/// 場合のみ値が入る(launchApp/wait/procedure 等 performCustom 経由のステップは durationMs のみ)
public struct StepTiming: Sendable, Equatable {
    public var durationMs: Int
    public var snapshotMs: Int?
    public var actionMs: Int?
    public var waitMs: Int?
    /// 順番待ち(async タスクが走り出すまで)と、その間にプロセスが貰えた CPU 時間。
    /// **StepExecutor は測れない**(どちらも DSL 側の FTRuntime で測る)ので、ここを通るのは
    /// サブプロセスの ScenarioEvent から写した値だけ。意味は ScenarioEvent の同名欄の doc
    public var scheduleDelayMs: Int?
    public var cpuMs: Int?
    public var ioBlockedMs: Int?
    public var stallMs: Int?
    public var poolStallMs: Int?
    public var guardMs: Int?
    public var ocrMs: Int?
    /// ステップの減速で待った時間。StepExecutor は測れない(FTRuntime が計時の前に待つ)ので、
    /// サブプロセスの ScenarioEvent から写した値だけ。意味は ScenarioEvent の同名欄の doc
    public var pacingMs: Int?

    public init(durationMs: Int, snapshotMs: Int? = nil, actionMs: Int? = nil, waitMs: Int? = nil,
                scheduleDelayMs: Int? = nil, cpuMs: Int? = nil, ioBlockedMs: Int? = nil,
                stallMs: Int? = nil, poolStallMs: Int? = nil, guardMs: Int? = nil,
                ocrMs: Int? = nil, pacingMs: Int? = nil) {
        self.durationMs = durationMs
        self.snapshotMs = snapshotMs
        self.actionMs = actionMs
        self.waitMs = waitMs
        self.scheduleDelayMs = scheduleDelayMs
        self.cpuMs = cpuMs
        self.ioBlockedMs = ioBlockedMs
        self.stallMs = stallMs
        self.poolStallMs = poolStallMs
        self.guardMs = guardMs
        self.ocrMs = ocrMs
        self.pacingMs = pacingMs
    }
}

/// 1 ステップの実行結果。自己修復(指紋照合)が発生した場合は差し替え済みステップを返す(修正提案は呼び出し側)
public struct StepOutcome: Sendable {
    public internal(set) var status: StepResult.Status
    public let healedStep: FlowStep?
    /// true = ロケータ指紋(前回解決できた要素の type+label)で決定的に解決した
    public let healedByFingerprint: Bool
    /// ステップの所要時間内訳。action も assert もない(空)ステップの場合のみ nil
    /// (実行エラー時も catch 節でこの時点までの計測値を積んで返す)
    public internal(set) var timing: StepTiming?
    /// ドライバが通常と違う経路を通ったときの注記。FTRuntime が説明文に括弧書きでそのまま付けるため
    /// 表示済み文言で持つ(例 "fell back to XCUITest" / "activate 不発 → 合成タッチ(...)")。
    /// ロケータのフォールバック(.passedViaFallback)とは別物で、セレクタ更新の提案は出さない。
    public let driverFallback: String?
    /// driverFallback のうち **run を跨いで数えたい注記**の機械可読コード(StepNote)。
    /// `execute(_:fingerprint:)` が per-step の累積器から詰めるので、**内側の return では空のまま**でよい
    /// (外側で組み直される)。表示文言との同期は `StepExecutor.note(_:into:)` が担保する
    public let notes: [StepNote]
    /// [occlusion-guard] このステップが `occlusionFlip` の `visibilityGuardActive` 判定を通ったか
    /// (guardEnteredThisStep から詰める)。集計の分母 —— `ScenarioRecordBuilder` はこれが true の
    /// ステップだけを occlusion-guard の母数に数える
    public let guardEntered: Bool
    /// このステップの結果が確定した壁時計時刻(ISO8601+ミリ秒)。execute(_:fingerprint:) が
    /// 返す直前に都度 Date() から採る(failed 以外にも付くが、永続化するのは失敗ステップのみ。
    /// ScenarioEvent.at / FailedStepRecord.at 参照)
    public let at: String
    /// checked / notChecked のとき、**掴んだ要素がチェック状態(オン/オフ/indeterminate)を報告したか**
    /// (`CheckStateReading`)。報告が無いと「オフ」か「状態を持たない要素」の区別が付かない =
    /// `checkIsOFF` が何を指しても通ってしまう。呼び手(FTRuntime)がシナリオ横断で集計し、
    /// 一度も観測できなければ run 終了時に警告する
    public let observedChecked: Bool?
    /// 成功時に実際に照合した要素(exist/textIs 等の assert・tap/type/press 等のアクションで解決した
    /// 要素)。失敗時は常に nil(掴めなかったのに値が読める状態を作らない)。notExists/count/
    /// screenMatches のように要素が1つに定まらない assert も nil のまま
    public let resolvedElement: ElementInfo?
    /// `select` が見えないと判定した要素(利用者には空の要素を返す = `resolvedElement` は nil)。
    /// **状態だけを読む検証(`enabledIsTrue` / `enabledIsFalse`)が「選んだ時点の値」として使うためだけ**に運ぶ ——
    /// 骨組みの行のように文字を描かない要素は、可視性検証が時間を使って「見えない」と結論する間に状態が変わり、
    /// 次の `enabledIsFalse` が取り直した木で落ちた(E2EY-Android の読み込み中)
    public let notVisibleSelection: ElementInfo?
    /// スクロール探索で実際に撃ったスワイプ数(runScrollSearch を経由したときだけ非nil。
    /// scrollSwipesThisStep と同じ受け渡し形)。MCP の ft_scroll_to が所要時間の内訳に使う
    public let scrollSwipes: Int?
    /// このステップで撃った `slowDrag`(フリングを出さない回復用のドラッグ。逆走査・見切れ回復)の本数。
    /// scrollSwipes に数えないので、所要の内訳を分けて言うために運ぶ(1本 最大3秒。実機 Android は
    /// adb input swipe になり1本 約3.5秒 = 2 スワイプの探索が 25 秒かかった時間をスワイプに帰属させていた)
    public let slowDrags: Int?
    /// 逆走査(見つからずに端・上限まで来た後の、逆向きの探し直し)の本数と所要。走らなければ nil。本数は `slowDrags` の内数。
    /// 結果 JSON には載せない(MCP が順方向の探索と分けて言うために運ぶ)
    public let reverseSweep: ReverseSweepSpent?
    /// 失敗したときの素性(`StepFailureKind`)。**言えない失敗では nil のまま**。
    /// notes と同じ累積器方式(`failureKindThisStep`)で内側から立て、`execute` の出口で載せる
    public let failureKind: StepFailureKind?
    /// ステップの実行中に投げられた `DriverError` そのもの(文言に畳む前の型)。結果 JSON には載せない —— MCP の ft_scroll_to が
    /// 失敗を `MCPError` に畳むと配達の情報(`notDelivered` / `deliveryUnknown` / `bridgeUnreachable` の別)が消えるので、
    /// 呼び手が元の case を引けるように運ぶ。投げられなかった失敗・DriverError 以外では nil
    public let thrownDriverError: DriverError?
    /// **画像の判定(分類器・existImage)で落ちたときだけ**、判定に使ったスクリーンショット(PNG そのまま)。
    /// 呼び手がレポートのステップ行に添える。切り出しではなく全体を持つ = 「判定した画面が
    /// 失敗時の画面と同じか」を後から見比べられる(切り出しは要素一覧の枠から再現できる)
    public let evidenceImage: Data?
    /// `evidenceImage` の出どころ(呼び手がファイル名の印を分ける)。絵が無ければ nil
    /// (`EvidenceImageSource`: 自分の判定の絵・直前の通った照合の絵・可視性検証の切り抜き)
    public let evidenceSource: EvidenceImageSource?
    /// findImage / findImages / existImage が見つけた要素(距離の小さい順)。それ以外のステップと失敗時は nil
    public let imageMatches: [FindImage.Match]?
    /// 操作の対象を解決したとき、セレクタが2件以上に一致した数(1件目を撃った。序数・相対の指定は数えない)。
    /// 結果 JSON には載せない(MCP の ft_batch が行に添えるだけ)
    public let ambiguousMatchCount: Int?
    /// true = 撃った要素が一致の先頭ではない(先頭が覆われていて別の候補へ替えた。`AmbiguousMatch.pressedIsFirstMatch`)。`ambiguousMatchCount` があるときだけ意味を持つ
    public let ambiguousMatchReplaced: Bool
    /// notExist・countIs 0 が、消えるのを待つ間に**一度でも木で一致した候補**(`||` は一致した側だけ)。結果 JSON には載せない ——
    /// 呼び手の「一度も解決しなかった id」の集計が、通った否定でも綴りは正しいと知るために運ぶ
    public let absenceMatchedLocators: [FlowLocator]
    /// true = 掴めず空要素を返した select の skipped(`selectNotFound` を立てるのは Actions の select の3箇所だけ)。呼び手は skip の文言でなくこれで判定する
    public let selectNotFound: Bool
    /// 応答時間計測(計測モードで、画面を動かす操作のステップだけ。それ以外は nil)
    public let response: ResponseMeasurementRecord?
    /// このステップの対象で判定した**前の計測ステップ**の t2。前の計測ステップが無い・判定できなかった(注入しなかった等)ときは nil
    public let readyUpdateForPreviousStep: ResponseReadyUpdate?
    /// true = このステップが注入し、次の計測ステップの判定待ち(`readyUpdateForPreviousStep` の宛先)になった。
    /// 呼び手が「前の計測ステップ」の添字を覚える目印(executor の待ちと同じ条件で立つ)
    public let opensReadyObservation: Bool
    /// 判定の分かれ目の足跡(`StepTrace.swift`)。notes と同じ累積器方式(`traceThisStep`)で `execute` の出口で詰める。
    /// 内側の return では空のままでよい
    public let trace: [StepTraceEntry]

    public init(status: StepResult.Status, healedStep: FlowStep? = nil,
               healedByFingerprint: Bool = false,
               timing: StepTiming? = nil, driverFallback: String? = nil,
               notes: [StepNote] = [], trace: [StepTraceEntry] = [], guardEntered: Bool = false,
               observedChecked: Bool? = nil, resolvedElement: ElementInfo? = nil,
               notVisibleSelection: ElementInfo? = nil,
               scrollSwipes: Int? = nil, slowDrags: Int? = nil, reverseSweep: ReverseSweepSpent? = nil, failureKind: StepFailureKind? = nil,
               thrownDriverError: DriverError? = nil,
               evidenceImage: Data? = nil,
               evidenceSource: EvidenceImageSource? = nil,
               imageMatches: [FindImage.Match]? = nil,
               ambiguousMatchCount: Int? = nil, ambiguousMatchReplaced: Bool = false,
               absenceMatchedLocators: [FlowLocator] = [],
               selectNotFound: Bool = false,
               response: ResponseMeasurementRecord? = nil,
               readyUpdateForPreviousStep: ResponseReadyUpdate? = nil,
               opensReadyObservation: Bool = false,
               at: String = ISO8601Millis.string(from: Date())) {
        self.trace = trace
        self.response = response
        self.readyUpdateForPreviousStep = readyUpdateForPreviousStep
        self.opensReadyObservation = opensReadyObservation
        self.imageMatches = imageMatches
        self.ambiguousMatchCount = ambiguousMatchCount
        self.ambiguousMatchReplaced = ambiguousMatchReplaced
        self.absenceMatchedLocators = absenceMatchedLocators
        self.selectNotFound = selectNotFound
        self.failureKind = failureKind
        self.thrownDriverError = thrownDriverError
        self.evidenceImage = evidenceImage
        self.evidenceSource = evidenceSource
        self.guardEntered = guardEntered
        self.observedChecked = observedChecked
        self.resolvedElement = resolvedElement
        self.notVisibleSelection = notVisibleSelection
        self.scrollSwipes = scrollSwipes
        self.slowDrags = slowDrags
        self.reverseSweep = reverseSweep
        self.status = status
        self.healedStep = healedStep
        self.healedByFingerprint = healedByFingerprint
        self.timing = timing
        self.driverFallback = driverFallback
        self.notes = notes
        self.at = at
    }
}

/// snapshot を撮り直す**理由**。「古い木を掴んでよいか」は方針なので、呼び出し側は
/// bool ではなく理由を書き、`supportsCacheBypass` との掛け合わせは
/// `StepExecutor.bypassesCache(_:)` 1箇所に閉じる。
///
/// bool を渡し回すと、新しい呼び出しを足すときに**既定値を何気なく渡してドリフトする** ——
/// しかも失敗モードは沈黙(古い木で「動かなかった」と誤認する / 静止判定が古い位置で成立する)
/// なので、テストでは捕まらない。素取得でよい経路は `driver.snapshot()` を呼ぶ。
enum SnapshotFreshness {
    /// 直前に**自分で画面を動かした**(スワイプ・ドラッグ・整定のポーリング)。
    /// 実測と機構は runScrollSearch のコメントおよび docs/verification/
    case afterOwnMove
    /// 内蔵スクロール探索の後の解決。**探索がスワイプを撃っていなければ**素取得でよい
    /// (撃っていないなら木は古くならない)
    case afterSearch(swiped: Bool)
    /// 要素が現れるのを待つ**再試行の周**(1 回目の解決で見つからなかった後)。
    /// 探索がスワイプを撃っていれば afterSearch と同じ理由で、撃っていなくても
    /// `repollBypassesCache` なら迂回する
    /// `composeSeen` = この待ちで**これまでに読んだ木**のどれかに `renderer == "compose"` の要素があった
    /// (アプリの答えが無くても Android の Compose の遅れを払う。呼び手の待ちのループが持つ局所のラッチで、実行機には残さない)
    case repoll(afterSearchSwiped: Bool, composeSeen: Bool)
}
