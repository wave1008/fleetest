// Flow.swift
// ステップのインメモリ内部モデル。コード生成(ScenarioCodeGen)の入力・
// StepExecutor の実行単位として使う(永続化フォーマットではない)。

import Foundation

public struct Flow: Codable, Sendable {
    public var name: String
    public var app: String
    /// ios / android。省略時は実行時の --platform 指定に従う
    public var platform: String?
    public var goal: String?
    public var generatedBy: String
    /// 自己修復などで書き換えられ、人間のレビューが必要な状態
    public var dirty: Bool?
    public var steps: [FlowStep]

    public init(name: String, app: String, platform: String? = nil, goal: String?,
                generatedBy: String, dirty: Bool? = nil, steps: [FlowStep]) {
        self.name = name
        self.app = app
        self.platform = platform
        self.goal = goal
        self.generatedBy = generatedBy
        self.dirty = dirty
        self.steps = steps
    }
}

/// action(操作)か assert(検証)のどちらか一方を持つステップ。
/// enum ではなくフラットな構造(片方だけが非 nil)にしている。
public struct FlowStep: Codable, Sendable {
    /// tap / type / swipe / press / scrollTo(要素が見つかるまでスクロール)
    public var action: String?
    /// exists / notExists / valueEquals / textEquals / enabled / disabled / count / screenMatches
    public var assert: String?
    public var locator: FlowLocator?
    /// ロケータ解決の代替チェーン(id > label > type+index)
    public var fallbacks: [FlowLocator]?
    /// swipeElementToElement の終点。ヒール・フォールバック連鎖の対象は始点(locator)のみ
    public var endLocator: FlowLocator?
    public var text: String?
    public var direction: String?
    /// screenMatches 用の期待状態(自然言語。マルチモーダル画面検証に使う)
    public var expected: String?
    /// 秒(小数可)。検証(assert)では要素出現待ちの上限。アクションではロケータ解決の
    /// 再試行待ち上限(nil = 既定の約0.7秒 / 0 = 再試行なし。出るか不定の要素を待つ空振りの短縮用)
    public var timeout: Double?
    /// scrollTo のスクロール回数上限(省略時 8)
    public var maxSwipes: Int?
    /// `scroll: .noScroll` を明示した(true だけ載せる)。向き nil は「引数を省いた」と同じ形に畳まれるので、送らない明示はこの欄で運ぶ。
    /// 明示したステップは、容器の外と報告された対象を引き戻す救済の払いも送らず、外のままなら押さずに断る(DR-332)
    public var noScroll: Bool?
    /// tap の長押し秒数(nil / 0 = 通常タップ)。既定と同じなら nil のまま置く
    /// (生成コード・JSON を既定ケースで太らせないため)。swipeElementToElement では移動時間(秒)
    public var duration: Double?
    /// `duration` の上限をこのステップだけ引き上げる(nil = 既定 `BridgeAPI.defaultMaxGestureSeconds`
    /// = 10 秒。最大 `BridgeAPI.gestureSecondsCeiling` = 60 秒)。
    /// DSL の `maxGestureSeconds:` 引数がそのまま入る。`duration` を持たないステップでは無視される
    public var maxGestureSeconds: Double?
    /// false = このステップだけ操作後の整定待ちを飛ばす(nil = 整定する)。DSL の `settle: false`。
    /// `StepExecutor.execute` が `SettleOverride` に載せ、ホスト側の整定は `skipsSettle` で飛ばす
    public var settle: Bool?
    public var skipsSettle: Bool { settle == false }
    /// count アサーションの期待個数(DSL の countIs)。他のステップでは nil
    public var expectedCount: Int?
    /// テキスト比較を**厳密に**行う(一切正規化しない)。DSL の `strict: true`。
    /// 既定(nil / false)は「見た目が完全に一致していれば同じ」= 不可視文字を無視し、
    /// 半角と全角は別物として扱う。**追加 optional のみ**なので旧レコードも decode できる
    public var strictText: Bool?
    /// 探索時に FM が述べた意図(リプレイでは使わないがレビューの助けになる)
    public var note: String?
    /// [occlusion-guard] true のとき、この検証(exists/textEquals)がツリー一致で pass した直後に
    /// FM でスクショ視覚照合し、覆われ/切れ/不在なら誤った緑として失敗へ反転する。DSL の visible() が立てる。
    /// nil = executor 既定(StepExecutor.occlusionGuard)に従う。
    public var occlusionGuard: Bool?
    /// DSL の `visibility: .hidden`。true のとき `occlusionGuard` も true で、**描かれていないと確かめられた一致**だけを採る
    /// (exist / select だけ。判定できない一致は採らない = `StepExecutor.observeHidden` / `confirmedHidden`)
    public var requiresHidden: Bool?
    /// DSL の `visibility:` の値(`occlusionGuard` と `requiresHidden` の組から決まる。nil = 実行器の既定)
    public var visibility: Visibility? {
        if requiresHidden == true { return .hidden }
        return occlusionGuard.map { $0 ? .visible : .any }
    }
    /// **容器の推測に依存する補正**をこのステップで行うか(見切れ判定・掴み直し・救済ドラッグ・
    /// 見えている部分を撃つ座標補正・壊れた座標の候補除外)。nil = 実行プロファイルの既定に従う。
    /// 想定外のツリーで補正が裏目に出る画面だけ、利用者が1コマンド単位で切れるようにするためのもの
    public var containerInference: Bool?
    /// スワイプの高速化をこのステップで使うか。**切る方向だけ効く**(プロファイルが false なら true を書いても無効)。nil = プロファイルに従う
    public var fastSwipe: Bool?
    /// type の replace の消去を、欄が空なら省く高速化をこのステップで使うか(DR-361)。**切る方向だけ効く**(プロファイルが false なら true を書いても無効)。nil = プロファイルに従う
    public var fastReplace: Bool?
    /// type のとき: 撃つ前に同じ要素を空にする(clearInput 相当)。**実行機は true のときだけ消す = nil は追記**。
    /// 既定が置き換えなのは生産者(DSL・MCP・ft_batch)の側で、必ず明示の true/false を立てる(DR-360)。nil を出すのはライブ操作の記録(消さずに打つ = 追記)
    public var replace: Bool?

    /// `tap(holdSeconds:)` の既定。**0 = 通常タップ**(Shirates の `tapHoldSeconds` 準拠)。
    /// 0 より大きいときだけ長押しとしてブリッジの /press へ回す(StepExecutor)
    /// ステップが待ち時間を明示しないときの既定(秒)。値の定義元は `DefaultWait.seconds`(MCP と共有)
    public static let defaultWaitSeconds: Double = DefaultWait.seconds
    public static let defaultTapHoldSeconds: Double = 0
    /// `hold(holdSeconds:)` の既定(秒)。**`hold` は常に長押し**なので tap と違い 0 ではない。
    /// DSL の既定引数はこの1つに揃える
    public static let defaultHoldSeconds: Double = 3

    /// スクロール探索(`scrollTo` / `tap(scroll:)` / `exist(scroll:)`)の既定スワイプ上限。
    /// DSL の既定引数はこの1つに揃える
    public static let defaultMaxSwipes = 8

    /// 「検証として書かれた」ステップか(DSL のアサーション計数の判定)。existImage は findImage の
    /// 探索を通すためアクションとして実行するが、見つからなければ落ちる検証
    public var isVerification: Bool { assert != nil || action == "existImage" }

    /// 「アサーションが無い」の判定で数えるか。**`screenLooksLike`(screenMatches)は数えない** —— 説明文の言い回しや
    /// 撮り方で結果が裏返る大づかみの確認で、合否ゲートに使わない(docs/commands.md)。数えると、それしか無い
    /// expectation / verify / シナリオの「何も検証していない」警告が黙る(ユーザー決定)。合否と中断の扱いは変えない
    public var countsAsAssertion: Bool { isVerification && assert != "screenMatches" }

    /// action を持つが画面を動かさないもの: 画面を読むだけ(select・findImages = 検証とセットで使う)/
    /// 待つだけ(waitForSettle)。hold の押している間は FTDriveCore が別に止める
    static let nonOperationActions: Set<String> = ["select", "findImages", "waitForSettle"]

    /// 「画面を動かす操作」か。ホスト負荷による減速(`HostLoadPacing`)と応答時間計測が**同じ判定**を使う
    /// (別々に持つと、減速した操作と測った操作が食い違う)。`settle` には依らない
    public static func isScreenMovingOperation(action: String?, isVerification: Bool) -> Bool {
        guard !isVerification, let action else { return false }
        return !nonOperationActions.contains(action)
    }

    public var isScreenMovingOperation: Bool {
        Self.isScreenMovingOperation(action: action, isVerification: isVerification)
    }
    /// 端まで送る(scrollToBottom 等)の上限。**終了条件は「画面が変わらなくなること」**で、
    /// これは暴走を止める安全網にすぎないので探索(8)より大きく取る
    public static let defaultMaxEdgeSwipes = 50

    /// swipePointToPoint / swipeElementToElement の既定の移動時間(秒)。
    /// shirates-core の Const.SWIPE_DURATION_SECONDS 準拠。DSL の既定引数はこの1つに揃える
    public static let defaultSwipeDurationSeconds: Double = 1.5

    /// ホストが合成する座標ドラッグの「押下から移動開始までの静止時間」(秒)。ブリッジ側の `DragRequest.press`
    /// が nil のときの最小値と同じ値(ブリッジには FTCore のこのファイルが入らないので値で揃えている)
    public static let defaultDragPressSeconds: Double = 0.05

    /// flickXxx の既定の移動時間(秒)。shirates-core の Const.FLICK_DURATION_SECONDS 準拠。
    /// swipe と低レベル実装は同じ(等速 pointerMove 1本)で、既定値だけ短い
    public static let defaultFlickDurationSeconds: Double = 0.25
    /// flickXxx の repeat 間隔(秒)。shirates-core の Const.FLICK_INTERVAL_SECONDS 準拠。
    /// repeat > 1 のとき、次のストロークの前に必ずこの秒数だけ待つ(Shirates の
    /// swipePointToPointCore と同じ: 1回目も含め毎周の前に待つ)
    public static let defaultFlickIntervalSeconds: Double = 0.3

    /// pinchOut / pinchIn の既定拡大率。**Shirates に対応するコマンドが無い**ので準拠先は無く、
    /// 「1回で目に見えて変わるが行き過ぎない」値として選んだ(倍率と 1/2)
    public static let defaultPinchOutScale: Double = 2.0
    public static let defaultPinchInScale: Double = 0.5
    /// pinch の既定所要時間(秒)。Android はストローク時間、iOS は velocity(scale/秒)の分母になる
    public static let defaultPinchDurationSeconds: Double = 0.5

    /// waitForDisplay/waitForClose の既定待ち秒数(スクロールしない出現/消滅待ち)。
    /// Shirates の WAIT_SECONDS_ON_ISSCREEN 準拠
    public static let defaultIsScreenWaitSeconds: Double = 15.0

    /// スクロール対象の領域(Shirates の `scrollFrame`)。**nil = 全画面固定**。
    /// 非 nil のときだけホストが座標を計算してブリッジへ渡す(`ScrollGeometry`)。
    /// **解決できなければ全画面スワイプへ退化させず失敗させる**(`scrollFrameUnresolved` の
    /// fail-fast。黙って退化するとカード上のボタンを発火させる実害があった)。解決できても動かせる幅が無ければ失敗(`ScrollFrameNoRoom`)
    public var scrollFrame: FlowLocator?
    /// 入れ子の `withScroll*` の外側の scrollFrame(セレクタ式)。内側だけが探索に効くので、内側が画面に無いときの失敗文で
    /// 「先に外側の中で内側を画面に出す」書き方を案内する材料(探索・解決には使わない。入れ子でなければ nil = 出力に載らない)
    public var outerScrollFrame: String?
    /// スクロール対象の領域を矩形で直接指定する(MCP 専用。DSL は使わない)。非 nil なら
    /// `scrollFrame`(セレクタ)より優先し、**常に解決済み扱い**(`scrollFrameUnresolved` の
    /// fail-fast は掛からない)。**なぜ rect か**: id が重複・欠落した容器は一意なセレクタで
    /// 指せないため、`MCPServer` が撮り直した木からその場で ref → frame を引いて渡す
    public var scrollFrameRect: FTRect?
    /// 指を置く側 / 離す側の余白比(領域の高さ・幅に対する比)。nil = `FTScrollDefaults` の用途別既定。
    /// **`scrollFrame` が nil のときは無視される**(全画面固定のままスパンを広げると始点が
    /// スクロール領域の外に出て 1 ミリも動かない。PT-3.16)
    public var startMarginRatio: Double?
    public var endMarginRatio: Double?
    /// flick の repeat 間隔(秒)。**flick 以外は未使用**。nil = `FlowStep.defaultFlickIntervalSeconds`
    public var intervalSeconds: Double?
    /// pinch の拡大率(> 1 = 拡大 / 0 < scale < 1 = 縮小)。**pinch 以外は未使用**
    public var scale: Double?
    /// swipeBy の移動量(対象領域の幅・高さに対する比。符号は指の向き)。**swipeBy 以外は未使用**
    public var dxRatio: Double?
    public var dyRatio: Double?
    /// 座標タップの座標(`tap(x:y:)`)。**単位は snapshot の screen と同じ** ——
    /// iOS = pt / Android = px(dp ではない)。**locator と排他**: 両方あるときは locator を使う
    /// (セレクタで指せるならそちらが常に優先。用途を問わない規律)。
    /// **`tap` と `swipePointToPoint`(始点)以外は未使用**
    public var x: Double?
    public var y: Double?
    /// `hinge` の角度(0 = 閉 / 180 = 開)。**下書き(ScenarioCodeGen)へ渡すためだけの欄で、StepExecutor は
    /// fold / unfold / hinge を実行しない**(DSL では FlowStep を通らない)。`hinge` 以外は未使用
    public var degrees: Double?
    /// `swipePointToPoint` の終点(単位は `x` / `y` と同じ)。**`swipePointToPoint` 以外は未使用**
    public var toX: Double?
    public var toY: Double?
    /// findImage / findImages / existImage の特徴量の距離の閾値(`FindImage`)。findImages の nil = 絞らない。
    /// **これら以外は未使用**(ラベルは `expected`)
    public var imageThreshold: Double?
    /// findImage / findImages / existImage のアスペクト比の許容幅(`FindImage.aspectRatioRange`)。nil = 既定
    public var aspectRatioTolerance: Double?
    /// checked / notChecked で CheckStateClassifier を a11y より優先するか(DSL の `prefer:`)。
    /// nil = 実行プロファイルの `preferCheckStateClassifier` に従う。**checked / notChecked 以外は未使用**
    public var preferCheckStateClassifier: Bool?
    /// ひと続きのジェスチャの指の経路(DSL の `gesture` の結果ビルダーが積む)。
    /// 座標は対象の枠に対する比率(`TouchGesture.resolve` が絶対座標へ写す)。**`gesture` 以外は未使用**
    public var gesture: [FTFinger]?
    /// `tap(sel, linkText:)` の対象文字列。locator で解決した要素の**中で**この文字列が描かれている位置を押す
    /// (`LinkTextLocator`)。**tap 以外は未使用**。nil = 従来どおり要素の中心
    public var linkText: String?
    /// waitForSettle の静止の窓(秒)。nil = UI フレームワーク別の既定(`WaitForSettleDefaults`)。**waitForSettle 以外は未使用**
    public var quietSeconds: Double?
    /// waitForSettle で静止しなかったとき失敗にするか(nil / true = 失敗してシナリオ中断・false = 注記 `settle-not-reached` を
    /// 残して先へ進む)。**範囲の要素が見つからないときは常に失敗**(空振りを許す引数は置かない = ユーザー決定。docs/shirates-parity.md の `optional:` の行。
    /// これは時間切れだけに効く)。**waitForSettle 以外は未使用**
    public var throwsException: Bool?
    /// 下書きのコメント用に、操作した要素の画面上の名前(短いラベル。`SnapshotRenderer.labelDisplayLimit` 以内)。
    /// **コメントを作る材料だけで、実行・セレクタ解決には使わない**(ScenarioCodeGen が `comments:` のときだけ読む)
    public var targetName: String?

    public init(action: String? = nil, assert: String? = nil, locator: FlowLocator? = nil,
                fallbacks: [FlowLocator]? = nil, endLocator: FlowLocator? = nil,
                text: String? = nil, direction: String? = nil,
                expected: String? = nil, timeout: Double? = nil, maxSwipes: Int? = nil,
                duration: Double? = nil,
                maxGestureSeconds: Double? = nil,
                settle: Bool? = nil,
                expectedCount: Int? = nil,
                note: String? = nil, occlusionGuard: Bool? = nil, visibility: Visibility? = nil,
                containerInference: Bool? = nil,
                fastSwipe: Bool? = nil,
                fastReplace: Bool? = nil,
                replace: Bool? = nil,
                scrollFrame: FlowLocator? = nil,
                scrollFrameRect: FTRect? = nil,
                startMarginRatio: Double? = nil, endMarginRatio: Double? = nil,
                intervalSeconds: Double? = nil,
                scale: Double? = nil, dxRatio: Double? = nil, dyRatio: Double? = nil,
                x: Double? = nil, y: Double? = nil, degrees: Double? = nil,
                toX: Double? = nil, toY: Double? = nil,
                imageThreshold: Double? = nil, aspectRatioTolerance: Double? = nil,
                preferCheckStateClassifier: Bool? = nil,
                gesture: [FTFinger]? = nil,
                linkText: String? = nil,
                quietSeconds: Double? = nil, throwsException: Bool? = nil,
                targetName: String? = nil) {
        self.targetName = targetName
        self.linkText = linkText
        self.quietSeconds = quietSeconds
        self.throwsException = throwsException
        self.preferCheckStateClassifier = preferCheckStateClassifier
        self.gesture = gesture
        self.x = x
        self.y = y
        self.degrees = degrees
        self.toX = toX
        self.toY = toY
        self.imageThreshold = imageThreshold
        self.aspectRatioTolerance = aspectRatioTolerance
        self.scale = scale
        self.dxRatio = dxRatio
        self.dyRatio = dyRatio
        self.scrollFrame = scrollFrame
        self.scrollFrameRect = scrollFrameRect
        self.startMarginRatio = startMarginRatio
        self.endMarginRatio = endMarginRatio
        self.intervalSeconds = intervalSeconds
        self.action = action
        self.assert = assert
        self.locator = locator
        self.fallbacks = fallbacks
        self.endLocator = endLocator
        self.text = text
        self.direction = direction
        self.expected = expected
        self.timeout = timeout
        self.maxSwipes = maxSwipes
        self.duration = duration
        self.maxGestureSeconds = maxGestureSeconds
        self.settle = settle
        self.expectedCount = expectedCount
        self.note = note
        self.occlusionGuard = visibility.map { $0 != .any } ?? occlusionGuard
        self.requiresHidden = visibility == .hidden ? true : nil
        self.containerInference = containerInference
        self.fastSwipe = fastSwipe
        self.fastReplace = fastReplace
        self.replace = replace
    }

    /// `duration` が `maxGestureSeconds`(省略時は既定 `BridgeAPI.defaultMaxGestureSeconds` = 10 秒)を
    /// 超えていないかの唯一の判定。**デバイスに触る前に呼ぶ唯一の場所**:
    /// `StepExecutor.executeAction` の入口(FlowStep 経由の全アクション。座標コマンドの
    /// `tap(x:y:holdSeconds:)` / `swipePointToPoint` もここを通る)。
    /// `duration` が nil(通常タップ等、既定のまま)は検査しない。判定は `BridgeAPI` の2関数
    /// (唯一の定義元)を呼ぶだけ —— 「判定は1箇所に置く」を守るための薄いラッパー
    public static func gestureDurationViolation(action: String, duration: Double?,
                                                maxGestureSeconds: Double?) -> String? {
        if let maxGestureSeconds, let violation = BridgeAPI.maxGestureSecondsViolation(maxGestureSeconds) {
            return violation
        }
        guard let duration else { return nil }
        let cap = maxGestureSeconds ?? BridgeAPI.defaultMaxGestureSeconds
        // 主語は DSL で書いた引数名(tap の長押し・hold は holdSeconds・他は durationSeconds)+ コマンド名。
        // holdStart は内部の action 名(利用者は `hold` と書く)なので、文言はそちらへ言い換える
        let argument = action == "tap" || action == "press" || action == "holdStart"
            ? "holdSeconds" : "durationSeconds"
        let displayAction = action == "holdStart" ? "hold" : action
        return ArgumentBounds.hostGestureSecondsViolation(subject: "\(argument) of \(displayAction)", seconds: duration,
                                                          cap: cap, overridden: maxGestureSeconds != nil)
    }

    /// `type` の本文が文字数の上限(`BridgeAPI.maxTypeCharacters`)を超えていないか。呼ぶのは
    /// `StepExecutor.executeAction` の入口(`gestureDurationViolation` と同じ場所)。判定は `ArgumentBounds` の1箇所
    public static func typedTextViolation(action: String, text: String?) -> String? {
        guard action == "type", let text else { return nil }
        return ArgumentBounds.typedTextViolation(text)
    }

    /// 待ち・間隔の秒数(`timeout` = DSL の `waitSeconds:`・flick の `intervalSeconds:`)が 0〜`waitSecondsCeiling` の有限値か。
    /// 範囲外は下流の `.seconds(Double)` / `Int(秒 * 1000)` で trap し、シナリオ実行バイナリごと落ちる
    /// (DSL の値は MCP の `ArgumentBounds` を通らない)。呼ぶのは `StepExecutor.executeStep` の入口1箇所。
    /// `duration` / `maxGestureSeconds` は `gestureDurationViolation` が見る
    public var secondsArgumentViolation: String? {
        for (name, value) in [("waitSeconds", timeout), ("intervalSeconds", intervalSeconds)] {
            if let value, let violation = Self.secondsViolation(name, value) { return violation }
        }
        return nil
    }

    /// FlowStep を通らない DSL の秒数(`fold(waitSeconds:)`・`ifCanSelect` 等)も同じ判定を使う。
    /// 上限は MCP と同じ `ArgumentBounds.waitSecondsCeiling`(有限でも `.seconds(1e30)` は Int128 の乗算で trap する)
    public static func secondsViolation(_ name: String, _ value: Double) -> String? {
        let ceiling = ArgumentBounds.waitSecondsCeiling
        return value.isFinite && value >= 0 && value <= ceiling ? nil
            : "\(name) must be a finite, non-negative number of seconds no greater than \(ceiling) (got \(value))"
    }
}

/// 文字列属性(label / value / placeholder)の一致方法。**既定は exact**(素のラベルは完全一致)で、
/// 部分一致は記法で明示したときだけ(`*x*` / `x*` / `*x` / `textMatches=`)。
/// matches は**部分一致の正規表現**(全体一致は `^...$`)で、
/// textMatches アサーション(LocatorResolver.matchedText)と同じ規約。
public enum FlowMatchMode: String, Codable, Equatable, Sendable {
    case exact, startsWith, contains, endsWith, matches

    /// 実属性値がこの一致方法で expected を満たすか。nil の属性は常に不一致。
    ///
    /// 正規化は `TextNormalization`。**既定は `.selector`**(この関数はセレクタのフィルタから
    /// 呼ばれる = 「見つける」側なので寛容に寄せる)。テキストと期待値の比較は `.text` を渡す ——
    /// あちらは「見た目が完全に一致していれば同じ」が基準で、規則が違う。
    /// expected は `.matches`(正規表現)のときだけ素通し(パターンを書き換えないため)
    public func matches(_ actual: String?, _ expected: String,
                        normalization: TextNormalization = .selector) -> Bool {
        guard let actual else { return false }
        var normalizedActual = normalization.apply(actual)
        if self == .matches { return TextNormalization.regexMatch(actual, pattern: expected, under: normalization) != nil }
        var normalizedExpected = normalization.apply(expected)
        // セレクタの一致は空の期待値を全モードで何にも一致させない(`.contains` と同じ)。`.text` は対象外 —— `textIs("")` は空のテキストに一致して正しい
        if normalization == .selector, normalizedExpected.isEmpty { return false }
        // ワイルドカード側の境界の空白は利用者が書いた接頭辞/接尾辞の一部(`"投稿 *"` は `"投稿"` に一致させない)。
        // トリムするのは完全一致の寛容さと、ワイルドカードの無い側の端だけ
        if normalization == .selector, self != .exact, self != .matches, !normalizedExpected.isEmpty {
            let scalars = expected.unicodeScalars
            if self != .startsWith, let first = scalars.first, normalization.foldsToSpace(first) {
                normalizedExpected = " " + normalizedExpected
            }
            if self != .endsWith, let last = scalars.last, normalization.foldsToSpace(last) {
                normalizedExpected += " "
            }
            // 実際の値の端の空白も同じ規則で戻す(戻さないと `*  埼京線*` が先頭に NBSP を持つラベル「  埼京線」に当たらない)。
            // **ワイルドカードの無い側は戻さない**(期待値と同じ = その端はトリムで比べる)。戻すと `埼京線*` が先頭 NBSP の
            // 「 埼京線 方面」に当たらず、notExist("埼京線*") が実在する要素を見落として誤った緑になる
            let actualScalars = actual.unicodeScalars
            if !normalizedActual.isEmpty {
                if self != .startsWith, let first = actualScalars.first, normalization.foldsToSpace(first) {
                    normalizedActual = " " + normalizedActual
                }
                if self != .endsWith, let last = actualScalars.last, normalization.foldsToSpace(last) { normalizedActual += " " }
            }
        }
        switch self {
        case .exact: return normalizedActual == normalizedExpected
        case .startsWith: return normalizedActual.hasPrefix(normalizedExpected)
        // セレクタの一致: 空の期待値は何にも一致させない(検証の「含む」= TextContainment とは逆。空白だけの `* *` は正規化で空になり、
        // 「含む」で比べると全要素に一致して先頭を撃った = b0107bf13 の退行・44周目)
        case .contains: return !normalizedExpected.isEmpty && normalizedActual.contains(normalizedExpected)
        case .endsWith: return normalizedActual.hasSuffix(normalizedExpected)
        case .matches: return false   // 上で `TextNormalization.regexMatch` が返す
        }
    }

    /// U+200B/U+200C/U+200D/U+FEFF/U+2060。Google マップ等の実データが混入させる不可視文字で、
    /// 除去しないと目視では同一に見える文字列が完全一致に失敗する(SnapshotRenderer.renderElement も
    /// `normalizeInvisibleCharacters` を通し、コピーした文字列が必ず一致する状態を保つ)
    public static let zeroWidthScalars: Set<Unicode.Scalar> = [
        "\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}", "\u{2060}",
    ]

    /// **幅を持つ不可視空白**。ゼロ幅と違って**桁を食う**ので、除去すると `"A B"` が `"AB"` に
    /// なって別の一致崩れを作る —— こちらは**通常空白(U+0020)へ正規化**する。
    ///
    /// 集合は実データで確認したものだけ(Google マップ Android の路線ラベルが
    /// `"\u{00A0} 埼京線"`)。**推測で足さない** —— 足すなら ft_snapshot で採った生ラベルの
    /// スカラ列挙を根拠にすること。
    /// **U+3000(全角スペース)は入れない**: 日本語ラベルでは有意な文字で、正規化すると
    /// 別物を一致させる
    public static let spaceLikeScalars: Set<Unicode.Scalar> = ["\u{00A0}"]

    /// **描画のための正規化**(SnapshotRenderer が印字前に通す)。規則はテキスト比較側と同じ
    /// `.text` —— 印字は「読み手が画面で見ているもの」を写すためのもので、
    /// 見えない文字だけを落とし、見える差(全角と半角)は残すのが正しい。
    /// 実体は `TextNormalization` に1つだけ置く(片方だけ変えられないように)
    public static func normalizeInvisibleCharacters(_ s: String) -> String {
        TextNormalization.text.apply(s)
    }

    /// セレクタ式のフィルタ名(属性名 + 一致方法)。exact は接尾辞なし。
    /// 属性名は `text`(=ラベル。textIs/textContains アサーションと同じ語) / `value` / `placeholder`
    public func filterName(_ attribute: String) -> String {
        switch self {
        case .exact: return attribute
        case .startsWith: return attribute + "StartsWith"
        case .contains: return attribute + "Contains"
        case .endsWith: return attribute + "EndsWith"
        case .matches: return attribute + "Matches"
        }
    }
}

/// 相対セレクタの1ステップ(`通知:rightSwitch` の `:rightSwitch` 側)。
/// **基準要素から見て** direction 方向にある候補のうち、filter に合うものを近い順に並べ ordinal 番目を採る。
/// 連鎖できる(`通知:right:belowButton`)ので FlowLocator は配列で持つ。
public struct FlowRelativeStep: Codable, Equatable, Sendable {
    public var direction: FlowDirection
    /// 対象の絞り込み。`||` を書けるので配列(先に**方向解決まで成功した**節を採る)。
    /// nil / 空 = `.widget`(型エイリアス。役割が確定した要素だけ = 容器を掴まない)
    public var filter: [FlowLocator]?
    /// 近い順の序数(1 オリジン。nil = 1番目)。表記も内部値も 1 オリジンで統一する
    /// (`index` は 0 オリジンで別物。混同しないこと)
    public var ordinal: Int?

    public init(direction: FlowDirection, filter: [FlowLocator]? = nil, ordinal: Int? = nil) {
        self.direction = direction
        self.filter = filter
        self.ordinal = ordinal
    }
}

/// セレクタ式1節の解釈結果。**属性フィルタは全て AND**(セレクタ式の `&&`)で、
/// 設定されているフィールドだけが条件になる(nil = 条件にしない)。
public struct FlowLocator: Codable, Equatable, Sendable {
    public var id: String?
    /// id の一致方法(nil = exact)。text 系の labelMatch と同じ規約
    public var idMatch: FlowMatchMode?
    public var label: String?
    /// label の一致方法(nil = exact)。値だけ設定して mode を nil にすると完全一致になる
    public var labelMatch: FlowMatchMode?
    public var value: String?
    public var valueMatch: FlowMatchMode?
    public var placeholder: String?
    public var placeholderMatch: FlowMatchMode?
    /// 型名(先頭小文字)。エイリアス(`input` / `widget`)も**綴りのまま**保持し、
    /// 照合時に FlowTypeAlias.expand で展開する(往復・表示を書いたとおりに保つため)
    public var type: String?
    /// ElementInfo.checked との一致条件。false は「true でない」= オフ or 状態を持たない要素
    public var checked: Bool?
    public var enabled: Bool?
    /// 候補内の順番(**0 オリジン**。記法 `[n]` / `pos=n` は 1 オリジンなのでパース時に -1 する)。
    /// 型だけでなく全フィルタの組み合わせに対して効く
    public var index: Int?
    /// ScenarioEvent(サブプロセス発の NDJSON)から復元する際の生テキスト。
    /// サブプロセス境界を跨ぐと構造化ロケータは失われ人間可読テキストしか
    /// 残らないため、その場合はこのフィールドのみ設定し summary でそのまま返す
    /// (RunOrchestrator.ScenarioRunner.stepResult(from:) 参照)。プロセス内解決時は nil のまま
    public var raw: String?
    /// 祖先スコープ(外→内)。セレクタ式 `#list >> .clickable[2]` の `#list` 側。
    /// この連鎖で解決した要素の**子孫だけ**を候補にする。index([n])もスコープ内の順序で数えるため、
    /// 画面クロム(戻るボタン・タブ)やスクロール位置に序数が影響されなくなる。
    /// **相対セレクタの基準・対象の双方に効く**(節の中は全部スコープの中で解決する)
    public var scope: [FlowLocator]?
    /// 相対ステップ列(`通知:right:belowButton`)。空でなければ、この FlowLocator の属性フィルタは
    /// **対象ではなく基準(アンカー)**を指す。最終結果は最後のステップの解決結果
    public var relative: [FlowRelativeStep]?
    /// 除外条件(セレクタ式の `text!=キャンセル`)。**1要素につき属性1つだけ**設定された
    /// FlowLocator が並ぶ(パースの構造上そうなる)。どれかに一致した要素を候補から取り除く。
    /// **単独では条件にならない**(hasNoFilter に数えない = 否定だけの節は検証で落とす。
    /// 「〇〇以外の全要素」は容器やレイアウトノードまで掴んで事故になるため)
    public var not: [FlowLocator]?

    public init(id: String? = nil, idMatch: FlowMatchMode? = nil,
                label: String? = nil, labelMatch: FlowMatchMode? = nil,
                value: String? = nil, valueMatch: FlowMatchMode? = nil,
                placeholder: String? = nil, placeholderMatch: FlowMatchMode? = nil,
                type: String? = nil, checked: Bool? = nil, enabled: Bool? = nil,
                index: Int? = nil, raw: String? = nil, scope: [FlowLocator]? = nil,
                relative: [FlowRelativeStep]? = nil, not: [FlowLocator]? = nil) {
        self.id = id
        self.idMatch = idMatch
        self.label = label
        self.labelMatch = labelMatch
        self.value = value
        self.valueMatch = valueMatch
        self.placeholder = placeholder
        self.placeholderMatch = placeholderMatch
        self.type = type
        self.checked = checked
        self.enabled = enabled
        self.index = index
        self.raw = raw
        self.scope = scope
        self.relative = relative
        self.not = not
    }

    /// **容器のスコープを持たない序数(`.button[5]`)か**。iOS の in-app の木と XCUITest の木は要素の並びが違う(in-app は
    /// ナビゲーションバーを末尾に置く)ので、モードで別の要素を指しうる(OI-168 ③: ft_batch で通した列がシナリオで別の行を押した)。
    /// スコープ(`#list >> .button[5]`)の中で数える序数は容器の子の順なので数えない。DSL の注記と MCP の警告が共有する判定
    public var hasUnscopedOrdinal: Bool {
        index != nil && (scope?.isEmpty ?? true)
    }

    /// 属性フィルタが1つも無いか(= 候補を絞れない節)
    public var hasNoFilter: Bool {
        id == nil && label == nil && value == nil && placeholder == nil
            && type == nil && checked == nil && enabled == nil
    }

    /// 否定だけの節か(解決では何にも一致しない)。文字列版の構文検証と型付き(Sel)の実行前の検査が共有する
    public var isNegationOnly: Bool { hasNoFilter && !(not?.isEmpty ?? true) }

    /// この節・スコープ・相対ステップの絞り込みのどこかにある、最初の否定だけの節
    public var firstNegationOnlyClause: FlowLocator? {
        if isNegationOnly { return self }
        let nested = (scope ?? []) + (relative ?? []).flatMap { $0.filter ?? [] }
        return nested.lazy.compactMap(\.firstNegationOnlyClause).first
    }

    public var summary: String {
        if let raw { return raw }
        var text = baseSummary
        for step in relative ?? [] {
            text += ":\(step.direction.rawValue)"
            // 引数の書き方はセレクタ式に合わせる(フィルタ&&[序数] / 序数だけなら括弧に直接)
            var argument = (step.filter ?? []).map(\.summary).joined(separator: "||")
            if let ordinal = step.ordinal, ordinal > 1 {
                argument += argument.isEmpty ? "\(ordinal)" : "&&[\(ordinal)]"
            }
            if !argument.isEmpty { text += "(\(argument))" }
        }
        if let scope, !scope.isEmpty {
            text = scope.map(\.summary).joined(separator: " >> ") + " >> " + text
        }
        return text
    }

    private var baseSummary: String {
        var parts: [String] = []
        if let id { parts.append("\((idMatch ?? .exact).filterName("id"))=\(id)") }
        if let label { parts.append("\((labelMatch ?? .exact).filterName("text"))=\(label)") }
        if let value { parts.append("\((valueMatch ?? .exact).filterName("value"))=\(value)") }
        if let placeholder {
            parts.append("\((placeholderMatch ?? .exact).filterName("placeholder"))=\(placeholder)")
        }
        if let type { parts.append(type) }
        if let checked { parts.append("checked=\(checked)") }
        if let enabled { parts.append("enabled=\(enabled)") }
        // 表示は 1 オリジン、1番目は省略(セレクタ式の表記と揃える。内部 index は 0 オリジン)
        if let index, index > 0 { parts.append("[\(index + 1)]") }
        // 除外条件は各エントリの属性1つを `属性!=値` で見せる(セレクタ式の記法と同じ)。
        // 最初の `=` だけを `!=` に替える(値が `=` を含んでも壊さない)。
        // 型だけの entry は baseSummary が名前を付けない(`button`)ので補う
        for entry in not ?? [] {
            let inner = entry.baseSummary
            if let separator = inner.firstIndex(of: "=") {
                parts.append(inner[..<separator] + "!=" + inner[inner.index(after: separator)...])
            } else {
                parts.append("type!=\(inner)")
            }
        }
        return parts.isEmpty ? "(empty)" : parts.joined(separator: "&&")
    }

    /// 「id も label も無い」= 単独では別画面の要素に誤マッチしやすいロケータか(使わないのは `FlowStep.skipsTypeOnlyAlternatives` のステップだけ)。
    /// アサーションのフォールバック連鎖から除外する判定に使う(LocatorResolver.resolveDetailed)。
    /// scope / 相対セレクタ付きは錨を打っているので type+index でも除外しない。
    public var isWeakForAssert: Bool {
        id == nil && label == nil && value == nil && placeholder == nil
            && (scope?.isEmpty ?? true) && (relative?.isEmpty ?? true)
    }
}

/// 相対セレクタの向き(`通知:rightSwitch`)。**基準要素から見た**対象の位置を限定する。
/// 判定規則は LocatorResolver.directionalCandidates に1箇所だけ置く(記法↔意味の対応表は DS-10)
public enum FlowDirection: String, Codable, Equatable, Sendable {
    case right, left, above, below
}

/// 型エイリアス。**複数の実型をまとめて指す名前だけ**を置く(button/switch のように
/// 実型が1つで足りるものは増やさない = 語彙を増やすと生成側の誤用が増えるため)。
/// 実型の綴りは ElementInfo.normalizedType(先頭小文字)と揃える。
public enum FlowTypeAlias {
    /// OS を跨いで保証される役割型(E2EAppCMP/docs/ui-contract.md の契約)。`.widget` と
    /// 相対セレクタの既定フィルタがこれを使う(役割不明の `clickable` 容器は**入れない**)。`checkBox` は OS を跨いで保証されないが入れる ——
    /// 同じチェックボックスが iOS では `button` / `switch`、Android と Web では `checkBox` になり、外すと `鈴木 様:left` が片方の OS でだけ飛ばす
    public static let widget = ["button", "staticText", "textField", "secureTextField", "searchField", "switch", "checkBox"]
    private static let table: [String: [String]] = [
        "input": ["textField", "secureTextField", "searchField"],
        "widget": widget,
    ]

    /// 型名を実型の集合へ。エイリアスでなければ自分自身1件
    public static func expand(_ type: String) -> [String] {
        table[type] ?? [type]
    }

    /// 要素がこの型名に当たるか。**Web の複数行の欄(`textView`)は `input` / `widget` に含める** —— 外すと `ご要望:belowInput` が
    /// すぐ下の欄を飛ばして次の欄へ打つ。Web の `textView` は必ず打てる欄(`WebViewDOM.typeName`)。ネイティブの `textView` は
    /// 読むだけの文字(`UITextView`。iOS のマップの場所の画面)と見分ける材料が木に無いので含めない
    /// `elements` = スコープで絞る前の木(`WebContent.contains`: XCUITest の木の Web の欄には `web` の印が付かない)
    static func matches(_ type: String, _ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        expand(type).contains(element.type) || (table[type] != nil && element.type == "textView" && WebContent.contains(element, in: elements))
    }
}

public extension FlowStep {
    /// ステップの人間可読な1行表現(ヒールプロンプト・コード生成のフォールバック表示用)
    var summary: String {
        if let action {
            switch action {
            case "type":
                return locator == nil
                    ? "type \"\(text ?? "")\""
                    : "type \(locatorSummary) \"\(text ?? "")\""
            case "swipe": return "swipe \(direction ?? "up")"
            case "rotateTo": return "rotateTo \(direction ?? "landscape")"
            case "scrollTo": return "scrollTo \(locatorSummary)"
            case "holdStart": return "hold \(locatorSummary)"
            case "holdEnd": return "release the hold"
            // 対象なし(画面全体)を取り得るアクションは locatorSummary の "(no locator)" を出さない
            case "pinchOut", "pinchIn", "doubleTap", "swipeBy", "gesture":
                return locator == nil ? action : "\(action) \(locatorSummary)"
            default: return "\(action) \(locatorSummary)"
            }
        }
        if let assert {
            if assert == "screenMatches" { return "assert screenMatches \"\(expected ?? "")\"" }
            if assert == "valueEquals" { return "assert valueEquals \(locatorSummary) == \"\(expected ?? "")\"" }
            if assert == "count" { return "assert count \(locatorSummary) == \(expectedCount ?? 0)" }
            return "assert \(assert) \(locatorSummary)"
        }
        return "(empty step)"
    }

    /// 失敗メッセージ・ヒールプロンプト用のロケータ表示。**節は `||` で連ねる**(セレクタ式と同じ形)。
    /// **節を「fallback」と呼ばない** —— `||` は**候補集合の和**で、
    /// 「片方だけ使われる」という誤った期待を与える
    var locatorSummary: String {
        var parts: [String] = []
        if let locator { parts.append(locator.summary) }
        parts.append(contentsOf: (fallbacks ?? []).map(\.summary))
        return parts.isEmpty ? "(no locator)" : parts.joined(separator: " || ")
    }
}

extension FlowStep {
    /// 欄の操作(消去・打鍵。type の replace の前処理も step.action は "type")か。DR-262 の送りを掛けない。
    /// Android のブリッジは焦点の無い欄の中心を実タップするので、断りは焦点の状態を見て `coveredFieldRefusal` が掛ける
    var operatesFieldWithoutCoordinates: Bool { action == "clearInput" || action == "type" }
}

extension FlowStep {
    /// `||` の代替が型だけ(`FlowLocator.isWeakForAssert`)のとき、その代替を使わないステップか。
    /// **在ることの確認**(どの画面にもある型で緑になる)と**送りながら探す操作**(最初の画面の無関係な要素で探索が終わる)だけ。
    /// 無いことの確認・値の比較・分岐の条件(assert も action も無い)では使う = 捨てると「無い」の誤った緑・分岐の飛ばしになる
    var skipsTypeOnlyAlternatives: Bool { assert == "exists" || (assert == nil && action != nil) }

    /// 在ることの確認の失敗文に足す事実(使わなかった型だけの代替が木に在るとき)。無ければ空
    func unusedTypeOnlyAlternativeFact(in snapshot: SnapshotResponse?) -> String {
        guard assert == "exists", let snapshot,
              let unused = (fallbacks ?? []).first(where: { $0.isWeakForAssert && LocatorResolver.match($0, in: snapshot) != nil })
        else { return "" }
        return " — the alternative \(unused.summary) is on screen, but an alternative that names only a type does not confirm existence"
            + " (any screen may have one); add a label or #id to it"
    }
}
