// ScenarioExecutionSettings.swift
// 実行経路(runParallel/runSequential → RunOrchestrator → ScenarioRunner.runOne →
// ScenarioHost.run)が**解いて渡さず**そのまま運ぶ実行時設定の束。層ごとに引数へ解くと、
// 渡し忘れがコンパイルでも実行でも見えないまま**その層の既定へ静かに落ちる**。
public struct ScenarioExecutionSettings: Sendable, Equatable {
    public var fm: FMConfig
    /// ロケータ自己修復(指紋照合)。FM を使わないので `fm` の外に置く
    public var heal: Bool
    /// OCR を使ったテキストの可視性検証の実効値(プロファイルの `ocrTextVisibilityCheck`)。
    /// OCR の用途が増えたらこの Bool を再利用せず欄を足す
    public var occlusionOCR: Bool
    /// checkIsON / checkIsOFF で CheckStateClassifier を優先するか(プロファイルの `preferCheckStateClassifier`)
    public var preferCheckStateClassifier: Bool
    /// シナリオの開始時に findImage の見本の特徴量を前もって作るか(Vision を読む)。MCP は既定で切る
    /// (`MCPServer.withoutFMAndVision`)。切っても findImage を使うシナリオは初回に払うだけ
    public var findImagePrewarm: Bool
    public var containerInference: Bool
    /// スワイプの高速化(プロファイルの `fastSwipe`)。子へは `--no-fast-swipe` で運ぶ。false なら常に無効
    public var fastSwipe: Bool
    /// type の replace の消去を欄が空なら省く高速化(プロファイルの `fastReplace`)。子へは `--no-fast-replace` で運ぶ。false なら常に消す
    public var fastReplace: Bool
    /// レスポンス計測モード(プロファイルの `responseMeasurement`)。子へは `--response-measurement` で運ぶ
    public var responseMeasurement: Bool
    /// シナリオの `fake` を使うか(プロファイルの `fakes`)。子へは `DeviceSessionHandoff.fakesEnabled` で運ぶ
    public var fakes: Bool
    /// 環境で正解が変わる既定の束(`defaultTimeout` 含む)。子プロセスへは `--tunables` で運ぶ
    public var tunables: RunTunables
    public var scenarioTimeout: Int?
    /// 実行プロファイル名(`LastResultsStore` が `(project, profile)` 単位で `--failed` の記録を
    /// 分けるための鍵)。**profile-less な run(`DeviceIndependentRunSettings` 経由)は
    /// 意図的に nil のまま** —— そもそも profile という概念が無いので、専用の区分
    /// (`LastResultsStore.noProfileKey`)へ記録される。`ResolvedProfile` 経由(`--profile` あり)は
    /// 必ず `resolved.runName` を運ぶ
    public var profileName: String?
    /// 実行プロファイルの `orientation`。nil = 向きに触らない。子へは `--orientation <portrait|landscape>` で運び、
    /// launchApp / restartApp のたびに直後に `rotateTo` する(FTDSL の `applyProfileOrientation`)
    public var orientation: FTOrientation?
    /// 実行プロファイルの `appearance` / `textSize`。nil = 指定なし(各シナリオはライト・標準の文字サイズで始まる = 基準の状態。DR-221)。
    /// 親が `ScenarioHost.run` で子を起こす前後に端末へ設定する(子へは運ばない)
    public var appearance: FTAppearance?
    public var textSize: FTTextSize?
    /// 解決済みのバリアント(宣言順。`ScenarioRunner.runOne` が `item.variant` の名前で引き、`ScenarioHost.run` へ値ごと渡す)。空 = バリアントの無い run
    public var variants: [ResolvedVariant]

    /// 既定値はこの1箇所だけに置く。他の層(ScenarioHost/RunOrchestrator/CLI)に既定を書かない。
    /// `homeOnStart` はデバイスに触る工程の設定なのでここには入れない
    public init(fm: FMConfig = FMConfig(), heal: Bool = false, occlusionOCR: Bool = true,
                preferCheckStateClassifier: Bool = true, findImagePrewarm: Bool = true,
                containerInference: Bool = true, fastSwipe: Bool = true, fastReplace: Bool = true, responseMeasurement: Bool = false, fakes: Bool = true,
                tunables: RunTunables = RunTunables(),
                scenarioTimeout: Int? = nil, profileName: String? = nil,
                orientation: FTOrientation? = nil,
                appearance: FTAppearance? = nil, textSize: FTTextSize? = nil,
                variants: [ResolvedVariant] = []) {
        self.fm = fm
        self.heal = heal
        self.occlusionOCR = occlusionOCR
        self.preferCheckStateClassifier = preferCheckStateClassifier
        self.findImagePrewarm = findImagePrewarm
        self.containerInference = containerInference
        self.fastSwipe = fastSwipe
        self.fastReplace = fastReplace
        self.responseMeasurement = responseMeasurement
        self.fakes = fakes
        self.tunables = tunables
        self.scenarioTimeout = scenarioTimeout
        self.profileName = profileName
        self.orientation = orientation
        self.appearance = appearance
        self.textSize = textSize
        self.variants = variants
    }

    public init(_ settings: DeviceIndependentRunSettings) {
        var t = RunTunables()
        if let v = settings.defaultTimeout { t.defaultTimeout = v }
        self.init(fm: settings.fm, heal: settings.heal, occlusionOCR: settings.ocrTextVisibilityCheck,
                  preferCheckStateClassifier: settings.preferCheckStateClassifier,
                  containerInference: settings.containerInference,
                  fastSwipe: settings.fastSwipe,
                  fastReplace: settings.fastReplace,
                  responseMeasurement: settings.responseMeasurement, fakes: settings.fakes,
                  tunables: t, scenarioTimeout: settings.scenarioTimeout,
                  orientation: settings.orientation,
                  appearance: settings.appearance, textSize: settings.textSize)
    }

    public init(_ resolved: ResolvedProfile) {
        var t = RunTunables()
        if let v = resolved.defaultTimeout { t.defaultTimeout = v }
        t.stableBeforeTouchSeconds = resolved.stableBeforeTouchSeconds
        self.init(fm: resolved.fm, heal: resolved.heal, occlusionOCR: resolved.ocrTextVisibilityCheck,
                  preferCheckStateClassifier: resolved.preferCheckStateClassifier,
                  containerInference: resolved.containerInference,
                  fastSwipe: resolved.fastSwipe,
                  fastReplace: resolved.fastReplace,
                  responseMeasurement: resolved.responseMeasurement, fakes: resolved.fakes,
                  tunables: t, scenarioTimeout: resolved.scenarioTimeout,
                  profileName: resolved.runName, orientation: resolved.orientation,
                  appearance: resolved.appearance, textSize: resolved.textSize,
                  variants: resolved.variants)
    }
}
