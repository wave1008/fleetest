// ステップの「判定の足跡」(step trace)。判定が分かれた直後の一次情報(数値・枠・id・Bool)だけを構造化して残す。
//
// 結果 JSON は事実だけ(推測・分類を書かない。DR-1)。欄が無い = 測っていない(省略可の欄。DR-75)ので、
// 互換の読み替えは置かず、プロトコル版も上げない。
// 運搬経路: StepExecutor.traceThisStep → StepOutcome.trace → FTRuntime.recordStep → ScenarioEvent.trace
//   → ScenarioRunner.stepResult(from:) → StepResult.trace / ScenarioRecordBuilder → TimelineStepRecord.trace・FailedStepRecord.trace

import Foundation

/// 足跡の段の名前。**rawValue は永続化される(結果 JSON)ので一度出したものは変えない**。
/// 各段の facts のキーの意味は docs/results-json.md の「trace」
public enum StepTraceStage: String, CaseIterable, Sendable {
    /// `liftCoveredTarget`(キーボード・固定帯に覆われた対象を持ち上げる判定)の分かれ目
    case keyboardCoverLift = "keyboard-cover-lift"
    /// 容器の外か(`ContainerGeometry.isOutsideContainer`)の判定の結果
    case containerOutside = "container-outside"
    /// スクロール探索の終端(止まった理由・払いの本数・最後の1本の種類)
    case scrollSearchEnd = "scroll-search-end"
    /// 探索が `type` / `clearInput` の薄い対象(高さが `KeyboardPinchedField.maxSliverHeightPt` 以下)を見つかったで返す回の、切れ端の判定の材料
    /// (`type`・`textInput`・`keyboardShown`・`keyboard`・`frame`・`visible`・`retryTried`・`startedOnOther`・`liftedModal`)。測る口(判定には使わない)
    case keyboardPinchedCheck = "keyboard-pinched-check"
    /// 可視性検証で FM が近い外れと判定したときの OCR 分岐
    case ocrNearMiss = "ocr-near-miss"
    /// 可視性検証の `notRendered` の赤の後の白紙の公表(`publishScreenStateAfterNotRendered`)がどこまで進んだか
    case screenStatePublish = "screen-state-publish"
    /// 塗り順(DR-235)を聞いた結果(名指しを抑える組・検証の注記の確かめ)(`outcome` = answered / unavailable、答えが無ければブリッジの `reason`)
    case semanticsOrder = "semantics-order"
    /// 撃つ前の「覆いの文字が描かれている」確かめ(`coverDrawnOver`)の分かれ目(`reason`)。
    /// 値: ocr-not-ready / no-screenshot / budget-exhausted / unreadable / own-text-readable / no-cover-text-readable /
    /// unexplained-line(読み違いの行が混じり決めなかった・`lines` `target` `window` = 対象の枠と容器の窓。窓が無ければ none)/ cover-text-readable(手前と読んだ・`lines` `target` `cover`) /
    /// cover-text-readable-in-cover-frame(対象の枠では決まらず、覆いの枠を読んで手前と読んだ・欄は同じ) / clear-part-tapped(iOS で覆いの枠の外の帯を押した・`part`)。
    /// 候補が無い回(ほとんどのタップ)と OCR の段を切った回は残さない。inapp-boost で確かめが黙る理由・断りが事実かを測る材料
    case coverDrawnCheck = "cover-drawn-check"
    /// 塗り順のある木の検証で「手前の要素に覆われている」の注記(`covered-by-front-element`)を立てた回の覆いと枠(`cover` `coverFrame` `target`)
    case coveredByFront = "covered-by-front"
    /// スクロール探索の払い(寄せ・逆走査を含む)ごとの種類・始点→終点・経路・所要と、各読みの容器の先頭の要素(`g01`…。測る口)
    case scrollSearchGestures = "scroll-search-gestures"
    /// 探索の終端の空打ちの後の静止待ちの結果(`found` = 見つけた枠・`lastFrame` = 待ちの最後の枠・`movingPolls`・`rested`・
    /// `secondDrag` = 2回目の空打ちの分かれ目・`pass`・`textLost` = 枠は縮まずに文字の子が潰れた・消えた・`clippedBack` / `clippedBackSent` = 流れて縁で切られた行を戻す量と送った量(`SettleDriftClip`))。空打ちを撃った回だけ
    case settleAfterFind = "settle-after-find"
    /// ステップの間に 1 秒以上かかったドライバ呼び出し(`c01`… = `<包みの役>.<呼び出し> <ms>ms`。`SlowDriverCalls`。測る口)
    case slowDriverCalls = "slow-driver-calls"
    /// 可視性検証・画像照合が「絵が古い」と読んだ回の、比べた控えと絵の出どころ(`at` = fresh / known / find-image・`baseline` = 控えを置いた段と
    /// 絵の出どころ・`shot` / `retake` = 今回の絵の出どころ(main / xcuitest / cached-…))。測る口(OI-552)
    case staleFrame = "stale-frame"
    /// 可視性検証の FM の赤で、失敗文の observed の出どころ(`source` = fm / fm-enlarged / ocr-near-miss)と FM の転写そのもの
    /// (`fmTranscript`・拡大して読み直したら `fmEnlargedTranscript`)。測る口
    case visibilityTranscript = "visibility-transcript"
    /// 可視性検証の FM の照会が答えずに返った出口(`reason` = png-unreadable / orientation-mismatch(絵と画面の縦横が違う)/ crop-empty /
    /// os-unsupported / fm-not-admitted(死の記録・枠の待ち)/ no-transcript・`frame` `screen`・読めた絵は `image` = `<幅>x<高さ>` px)。測る口
    case visibilityNoVerdict = "visibility-no-verdict"
    /// 払いの始点が「前面の小さな窓の外」と読んで注記した回の判定の入力(`window` = ブリッジが申告した前面の窓の枠・`screen`・`start`)。測る口
    case floatingWindowStart = "floating-window-start"
    /// 撃つ前に「外側の一覧に切り取られている」と断った回の切り取る枠(`outer` `target` `screen`)と、0.1 秒後に読み直した木での同じ判定の枠
    /// (`rereadOuter`。切り取られていなければ `none`)・最も幅の広い送れる容器(`rereadWidestScrollable`)。測る口
    case outerClipRefusal = "outer-clip-refusal"
    /// 覆いに中心を覆われた対象を XCTest の押す点で押すか(`hitPointPartPlan`)の分かれ目。点が覆いの外に出た回だけ残す。
    /// `outcome` `point` `avoid` `asked`、聞いたら `lands` `unresolved` `receiver`。測る口
    case hitPointPart = "hit-point-part"
    /// 探索の終端の空打ち(`emptyDrag`)を撃ったか・押せる要素の中で始まり終わるので撃たなかったか(`outcome` `from` `to` `pass`)
    case emptyDrag = "empty-drag"
    /// 探索の始めにモーダルが開いていたときの関所(`ScrollSearchVerdict.searchesOutsideModalScope`)の材料と答え
    /// (`dropped` `frames` `container` `scrollables` `refused`。断る前に背面へ届くかを聞いた回は `behindProbe` `behindLands`(`[ref,…]`・`unresolved`・`none`)`behindReached`)。
    /// モーダルの申告が無い回は残さない
    case modalGate = "modal-gate"
    /// 探索の始めにモーダルが開いていたステップで、閉じたと読んだ木のモーダルの申告(`at` = search-read = 探索が止まった読み /
    /// before-xcuitest-press = XCUITest の木の救済が押さなかった読み。`dropped` = 外した要素の群の数・申告が無ければ `none`、`frames`)
    case modalWatch = "modal-watch"
    /// 注記 `ax-hit-other-element-at-centre` を立てた回の材料(`action` = 撃つ前の確かめを呼んだ操作(言えないときは欄ごと省く)・`axHit` = AX の当たり判定が答えた要素・
    /// `suspect` = 同じ回に木から立てた覆いの疑い(無ければ `none`))。測る口(OI-170 ①)
    case axHitAtCentre = "ax-hit-at-centre"
    /// 可視性検証が注記の無いまま `.pass(.keep)` で降りた段(`stage` = `VisibilityStage` の case 名)。段 `entry`(照合が無効)は残さない。
    /// 緑の回に検証が走ったか・どの段で降りたかを測る口(判定には使わない)
    case visibilityPass = "visibility-pass"
    /// 可視性検証が赤で降りた回の、足切り(`stageInkCutoff`)が測った切り抜きの輝度の標準偏差(`sd`)と閾値(`inkThreshold` = `occlusionInkThreshold`)と赤の段(`stage`)。
    /// sd を測っていない回は残さない。`visibility-pass` の同じ欄の赤の側(判定には使わない)
    case visibilityInk = "visibility-ink"
    /// 可視性検証の赤で終わった検証の、待ちの中の評価の回数(`evaluations`)と最初・最後の赤(`firstRed` `lastRed` = `#<何回目> <段> <所要>ms`。
    /// 絵を見ずに決めた回は ` (no picture)`)。締め切りの延長が効かなかった理由を測る口(判定には使わない)
    case visibilityRounds = "visibility-rounds"
    /// 撃つ前の判定が「覆いの疑い」(失敗時に名指す相手)を立てた経路と相手(`path` = advisory-overlay / other-layer-cover / pinned-band・`target`・`targetFrame`・
    /// `suspect`・`suspectType`・`suspectId`(無ければ `none`)・`suspectFrame`・`suppressed` = 名指しを抑える組か)。測る口(判定には使わない)
    case coverSuspect = "cover-suspect"
    /// DSL の tap が撃つ点を決めた木で、その点を含む要素を木の順の後ろ(= 手前に描かれる側)から最大5件(`point`・`target`・`n` = 含む要素の総数・`c1`〜`c5` = `<型> <id> <枠> "<ラベル>"`)。
    /// 撃った瞬間に何が点にあったかを測る口(判定には使わない)
    case tapPointStack = "tap-point-stack"
    /// XCUITest ランナーが、押す前に画面が止まるのを木で待った時間(`ms`。`OKResponse.stableWaitMs`)。押すたびに1つ・XCTest の知らせで済んだ回は無い。
    /// 測る口(判定には使わない)
    case touchSettleWait = "touch-settle-wait"
    /// in-app ブリッジが座標の tap をどこへ届けたか(`point`・`window` = 撃った窓の型名・`receiver` = 当たり判定が答えた view の型名(無ければ `none`)・
    /// `delivery` = activate / syntheticTouch。`OKResponse.tapReceipt`)。緑なのに効かなかった tap の届き先を測る口(判定には使わない)
    case coordinateTapReceipt = "coordinate-tap-receipt"
    /// 入力の要求をブリッジが 409 / 422 で断った本文(`InputRefusalTrace`)。もう一方のブリッジで通った回にも残る。測る口(判定には使わない)
    case inputRefused = "input-refused"
    /// type の読み返しの打ち直しの消去の前後(`before` = 消す前の値・`afterClear` = 消した後の値・`via` = in-app / xcuitest・`outcome` = cleared / residual。
    /// 値は先頭だけ)。打ち直しが欄を消し切ったかを測る口(DR-322)
    case typeRetypeClear = "type-retype-clear"
    /// 届けていないと確定した断りを受けてステップをやり直した回の断り(`reason` = 注記のコード・`detail` = ブリッジの本文。
    /// やり直しが成功すると失敗文が残らないので、ここにだけ残る)。測る口(判定には使わない)
    case undeliveredRetry = "undelivered-retry"
    /// 打った後に欄を OCR で読んだ回の材料(`lines` = 読んだ行を ` | ` で繋いだ先頭・`frame` = 読んだ欄の枠・`verdict` = drawn / not-drawn / nothing-drawn / under-keyboard = 欄がキーボードに掛かるので読まなかった)。
    /// 読めなかった回(行が0)は `lines` が空。打った文字が描かれていないと言った回の原因を測る口(DR-315)
    case typedEchoOCR = "typed-echo-ocr"
    /// type の読み返しが「欄の外の画面の変化 = アプリが入力を消費した」(`type-consumed-by-app`)と読んだ回の、欄の外の差の中身
    /// (`removed` / `added` = 消えた・増えた要素の先頭5件を ` | ` で繋いだ `<型> <id> "<ラベル先頭20字>"`・`removedCount` / `addedCount` = 総数・
    /// `keyboardBefore` / `keyboardAfter` = true / false(分からなければ欄ごと省く))。外の変化が何だったか(キーボードの閉じ・別の欄・描き替え)を測る口。別の欄が打った文字を含んで変わったときは失敗の判定にも使う
    case typeOutsideChange = "type-outside-change"
    /// type の間に、指定していない別の入力欄が空になった回(`after` = clear / type = どちらの後の木で見たか・`target`・`field` = 空になった最初の欄・
    /// `priorCount` = 前の文字数・`n` = 欄の数・`focused` = その木で焦点を持つ要素)。消去と打鍵のどちらで消えたかを測る口。値は載せない
    case otherFieldEmptied = "other-field-emptied"
    /// pressEnter が届いた回の、in-app ブリッジが撃つ前に読んだ焦点の受け口(`note` = `in-app pressEnter: focused receiver <クラス> keyboardType=<値>`)。
    /// Return キーの無いキーボードを見分けられるかを測る口。判定には使わない
    case pressEnterFocus = "press-enter-focus"
    /// back() が実際に撃ったもの(`fired` = tap-back-button / drag / none)と判断の材料(`backButton` = 先に読んだ木の BackButton の枠・無ければ `none`、
    /// `gate` = in-app の戻る身振りの照会の答え present / absent / unknown・戻るボタンがあって聞かなかった回は `not-asked`、ドラッグなら `dragFrom` `dragTo`)。
    /// 撃ったものがドラッグか BackButton の座標への tap かを測る口。判定には使わない
    case backFired = "back-fired"
    /// 素の送り(scroll* と scrollToEdge。探索の外)が撃った払いごとの経路・所要・ブリッジの応答の注記と、各回の読み・端送りの周ごとの署名の変化。
    /// 書式は `scroll-search-gestures` と同じ(`g01`…)。測る口(判定には使わない)
    case scrollGestures = "scroll-gestures"
    /// rotateTo が返った時点の事実(`orientation`・`requests` = 回転の要求の回数・`reads` = 向きが揃うまでの木の読みの回数・`matched`・
    /// `rotateMs` = 回転の要求の所要・`verifyMs` = 向きの確認の所要・`settleMs` = 整定の所要(整定を飛ばした回は無い)・`totalMs`)。測る口(判定には使わない)
    case rotateSettled = "rotate-settled"
    /// 直前の rotateTo の次のステップの開始時点で、rotateTo が返ってからの経過(`sinceRotateMs`)と回した向き(`orientation`)。そのステップだけ。測る口(判定には使わない)
    case afterRotate = "after-rotate"
    /// 上限を超えて捨てた足跡の数(`dropped`)。`StepTraceBuffer` だけが置く
    case traceTruncated = "trace-truncated"
}

/// 足跡の上限。根拠: 結果 JSON は run ごとに全ステップの timeline を持つので、1ステップの足跡が
/// 膨らむと1シナリオの大きさが線形に増える。単位は entry 数 / 文字数(Swift の Character)。
/// 尽きたとき: 古い entry から捨て、先頭に `trace-truncated`(`dropped=<捨てた数>`)を1つ置く(実 entry は最大 `maxEntries` + この1つ)。
/// 値は末尾を `…` で切る(切った後の長さが `maxValueLength` ちょうど)
public enum StepTraceLimits {
    public static let maxEntries = 16
    public static let maxValueLength = 240
}

public struct StepTraceEntry: Codable, Sendable, Equatable {
    public let stage: String
    public let facts: [String: String]

    public init(stage: String, facts: [String: String]) {
        self.stage = stage
        self.facts = facts
    }

    // キーの順序は書き手の `.sortedKeys` に任せる(RunResultsStore・ScenarioEvent の両方が指定。JSONEncoder は挿入順を保たない)
}

/// 1ステップ分の足跡の累積器(上限の処理を1箇所に閉じる)。
public struct StepTraceBuffer: Sendable {
    private(set) var entries: [StepTraceEntry] = []
    private(set) var dropped = 0

    public init() {}

    public mutating func append(_ stage: StepTraceStage, _ facts: KeyValuePairs<String, String>) {
        var map: [String: String] = [:]
        for (key, value) in facts { map[key] = value }
        append(stage, facts: map)
    }

    /// 上限を超えたら**古い方から**捨てる(赤を決めたのは最後の試み = 待ちの間に探索を繰り返すステップでは後ろが要る)
    public mutating func append(_ stage: StepTraceStage, facts: [String: String]) {
        if entries.count >= StepTraceLimits.maxEntries {
            entries.removeFirst()
            dropped += 1
        }
        entries.append(StepTraceEntry(stage: stage.rawValue, facts: facts.mapValues(Self.clipped)))
    }

    /// 結果へ載せる形。捨てた分があれば先頭に `trace-truncated`(捨てたのは最初の `dropped` 件)を置く
    public func finished() -> [StepTraceEntry] {
        guard dropped > 0 else { return entries }
        return [StepTraceEntry(stage: StepTraceStage.traceTruncated.rawValue,
                               facts: ["dropped": String(dropped)])] + entries
    }

    static func clipped(_ value: String) -> String {
        guard value.count > StepTraceLimits.maxValueLength else { return value }
        return String(value.prefix(StepTraceLimits.maxValueLength - 1)) + "…"
    }
}

/// 足跡の facts の書式(枠・Bool)。呼び手ごとに書式が割れないよう1箇所に置く
public enum StepTraceFormat {
    /// `x,y wxh`(小数1桁。ft_snapshot の単位のまま)
    public static func frame(_ rect: FTRect?) -> String {
        guard let rect else { return "none" }
        return "\(number(rect.x)),\(number(rect.y)) \(number(rect.width))x\(number(rect.height))"
    }

    /// 非有限・Int に収まらない値は `Int()` が落ちるので書かない(枠はブリッジの申告のまま来る)
    public static func number(_ value: Double) -> String {
        guard value.isFinite else { return "?" }
        if let exact = Int(exactly: value) { return String(exact) }
        return String(format: "%.1f", value)
    }

    /// 可視性検証の足切りが測った輝度の標準偏差と閾値(`sd` `inkThreshold`)。測っていない(nil・非有限)回は欄ごと無い
    static func inkFacts(sd: Double?, threshold: Double) -> [String: String] {
        guard let sd, sd.isFinite else { return [:] }
        return ["sd": String(format: "%.2f", sd), "inkThreshold": String(format: "%.2f", threshold)]
    }

    public static func bool(_ value: Bool) -> String { value ? "true" : "false" }

    /// `(x,y wxh)`(整数に丸める・非有限は `?`)。探索・覆いの足跡の文が使う(`frame` とは書式が別)
    static func rect(_ r: FTRect) -> String {
        func n(_ v: Double) -> String { v.isFinite ? String(Int(saturating: v.rounded())) : "?" }
        return "(\(n(r.x)),\(n(r.y)) \(n(r.width))x\(n(r.height)))"
    }
}

/// FTCore の外(FTFoundationModels)の判定の分かれ目を足跡へ載せる口。`ReplayDelegate` の戻りの形(平坦なタプル)を
/// 変えずに運ぶため、呼び手(StepExecutor)が task-local に箱を束ね、呼ばれた側が `record` する。
/// 束ねていない呼び出し(MCP など)では何もしない
public enum StepTraceSink {
    @TaskLocal public static var current: LockedValue<[StepTraceItem]>?

    public static func record(_ stage: StepTraceStage, _ facts: [String: String]) {
        current?.withLock { $0.append(StepTraceItem(stage: stage, facts: facts)) }
    }

    /// `operation` の中で記録された足跡を集めて返す
    public static func collecting<R>(_ operation: () async -> R) async -> (result: R, items: [StepTraceItem]) {
        let box = LockedValue<[StepTraceItem]>([])
        let result = await $current.withValue(box) { await operation() }
        return (result, box.value)
    }
}

/// 足跡 `input-refused` の中身(`route`・`status`・`body`・`diagnostics`)。本文は長い対処の案内を挟んで末尾に診断が付くので、
/// 値の上限(`StepTraceLimits.maxValueLength`)で診断が落ちないよう分けて載せる
public enum InputRefusalTrace {
    public static func facts(route: String, error: Error) -> [String: String]? {
        guard case DriverError.badResponse(let status, let body)? = error as? DriverError, status == 409 || status == 422 else { return nil }
        let parts = body.components(separatedBy: " Diagnostics: ")
        var facts = ["route": route, "status": String(status), "body": parts[0]]
        if parts.count > 1 { facts["diagnostics"] = parts.dropFirst().joined(separator: " ") }
        return facts
    }
}

public struct StepTraceItem: Sendable {
    public let stage: StepTraceStage
    public let facts: [String: String]
    public init(stage: StepTraceStage, facts: [String: String]) {
        self.stage = stage
        self.facts = facts
    }
}
