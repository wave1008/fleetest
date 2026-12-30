// ScenarioEvent.swift
// fleetest-scenarios(サブプロセス)とホスト(CLI/MCP)の間で交わす NDJSON イベントの DTO。
// Foundation 以外に依存しないこと(ホスト側の軽量パースを保つ)。
// kind: scenarioStarted / sceneStarted / step / sceneFinished / fixSuggestion / scenarioFinished / log / deviceFrozen / installRequest / deadlineExclusion / idleAllowance
// step は tap/exist 等 1 操作の結果(既存 StepResult と同語彙)。
// installRequest は installApp() の子→親 RPC 専用(ScenarioInstall.swift)。ScenarioHost.run が
// 横取りして stdin へ応答を書き、呼び出し側の emit へは渡さない — **fleetest api の NDJSON 契約には
// 現れない**(ProtocolVersion の対象外)。
// deadlineExclusion は DeadlineExclusion(FTDriveCore が observer で橋渡し)の子→親通知専用。
// status に "began"/"ended"、durationMs に began なら上限 ms・ended なら実測 ms を積む。
// ScenarioHost.run が横取りして watchdog の延長分(WatchdogExtension)へ積み、emit へは渡さない
// — installRequest と同じく **fleetest api の NDJSON 契約には現れない**。
// idleAllowance は IdleAllowance(同じく observer で橋渡し)の子→親通知専用。status "began"(durationMs = 上限 ms)/ "ended"。
// ScenarioHost.run が横取りして idle 打ち切りの許容へ積み(締め切りからは差し引かない)、emit へは渡さない。
// runMemoWrite / runMemoClear / deviceSetUp / beforeAll / deviceTearDown はデバイスセッション(DeviceSessionHandoff.swift)の子→親通知専用。
// runMemoWrite は memoKey/memoValue(test 範囲のメモはイベントを出さない)、deviceSetUp と beforeAll は status に "began"/"passed"/"failed"、deviceTearDown は "declared"(クラスが tearDownDevice を持つ)。
// ScenarioHost.run が横取りして RunDeviceSession へ反映し、emit へは渡さない(同じく api 契約に現れない)。
// responseReady は応答時間計測の t2 の後追い確定(index = 宛先の計測ステップの添字、readyUpdate = 確定)。ScenarioRecordBuilder が
// その添字の timeline[].response へ当てる。ライブの NDJSON(fleetest api run)には流さない: 宛先の step 行は確定の前に流れ終わっており、
// 結果 JSON(run.json のシナリオ記録)が唯一の置き場。

import Foundation

public struct ScenarioEvent: Codable, Sendable {
    public var kind: String
    /// このイベントを処理したワーカーの識別子("<platform>:<デバイス論理名>"。
    /// fleetest api monitor の monitorDevices の id と同一規則)。--profile 指定時の並列実行
    /// (fleetest api run)でのみ設定、逐次実行では nil(エンコード時にキーごと省略)
    public var worker: String?
    /// シナリオ ID(クラス名.メソッド名)
    public var scenario: String?
    /// バリアント名(`scenario` と対で単位の鍵 = `ScenarioUnitKey`)。バリアントの無い run は欄ごと省く(DR-75)。
    /// 親が付ける(子のイベントには無い): 親が合成するイベントと、api NDJSON へ流すときの scenarioStarted ほか
    public var variant: String?
    /// シナリオのタイトル(@Test の引数)
    public var title: String?
    /// kind == scenarioStarted。そのシナリオを走らせるプラットフォーム("ios" / "android")。実行ログの開始の見出しに出す
    /// (`ScenarioHeaderLayout`)。言えない経路(合成の失敗等)は欄ごと省く
    public var platform: String?
    public var scene: Int?
    public var sceneTitle: String?
    /// condition / action / expectation(CAE ブロック外は nil)
    public var section: String?
    /// ステップの通し番号(シナリオ内)
    public var index: Int?
    /// ステップの人間可読な説明
    public var description: String?
    /// kind == step。ステップを覆うソースコメント(DR-275。procedure 等のまとまりの中はその名前)。
    /// 表示はこちらを description より優先する(`displayText`)。コメントの無いステップはキーごと省く(DR-75)。
    /// description はコマンドのまま = 照合・集計は description / command を見る
    public var comment: String?
    /// kind == step。**直前のステップと同じソース行の続き**(コメントのある行で、その行でまだ出ていないコマンド =
    /// `select(...).textIs(...)` の `textIs`)と、コメントが2文以上を覆う範囲の表示の行でないステップ・まとまり(procedure 等)の中のステップ
    /// (いちばん外の procedure の締めだけが頭 = DR-275)。1行のループの繰り返し(同じコマンド)は立たない。false はキーごと省く。
    /// 画面はコメントで出すとき、成功(passed)のこの行を前の行に畳む(`foldsIntoPreviousLine`)。記録は全部残す(DR-22)
    public var continuesLine: Bool?
    /// kind == step。ステップの行のブロックの入れ子の深さ(Swift の if 等の本体(ループは除く)と、呼び出しに渡したクロージャ = ifCanSelect 等。
    /// scene・節のクロージャで 0 に戻る。まとまりの中はいちばん外のまとまりを呼んだ行の深さ)。人が読む実行ログ・レポートは1段2字で字下げする
    /// (`StepLogLayout`)。ソースの段(FTDSLMacros の DescribeCommandCollector.depths)を、前に出した行のうち祖先の数へ記録の時に詰めた値
    /// = 表示の段(DR-281。描き手は詰め直さない)。0 はキーごと省く
    public var depth: Int?
    /// kind == step。ステップの注記(`fell back to XCUITest` 等。成功のステップが主で、失敗のステップにも付きうる。伏せ字を通した値)。description・comment には連結しない(DR-283)。
    /// 人が読む形は行の下に子の行、MCP の形は説明の後に `(note)`(`StepLogLayout`)。無ければキーごと省く
    public var note: String?
    /// kind == step。**まとまり(procedure 等。内部の名前は group)の中のステップだけ**: いちばん外のまとまりの名前(このとき comment も同じ名前 =
    /// 実行ログの1行)と、ステップ自身のソースコメント(無ければ省く)。ステップごとの一覧(`fleetest api steps`)が読む。まとまりの外では両方省く
    public var group: String?
    public var ownComment: String?
    /// kind == step。**scene の中で section(condition/action/expectation)の並びが始まるステップ**(直前のステップと scene か
    /// section が違う)。人が読む実行ログはここで section 名の見出しを出す(`StepLogLayout`)。false はキーごと省く
    public var startsSection: Bool?
    /// passed / passedViaFallback / healed / failed / skipped
    public var status: String?
    /// 失敗理由・フォールバック内容・修正提案文など
    public var detail: String?
    /// コマンド呼び出し元のソース位置(修正提案用)
    public var file: String?
    public var line: Int?
    /// kind == fixSuggestion(強い提案)の旧セレクタ・新セレクタ(修復候補の確認 UI 向け)
    public var oldSelector: String?
    public var newSelector: String?
    /// kind == step: このステップの書いたセレクタが修復なしでそのまま解決した(自己修復が有効なときだけ)。
    /// 無ければ省く。親は `ScenarioRunRecord.directSelectors` へ畳む
    public var directSelector: String?
    /// scenarioFinished / sceneFinished 用
    public var passed: Bool?
    /// sceneFinished 用: 手順が全部 skipped で実行されなかった scene(`passed` は true のまま)。
    /// 対の定義は FTDSL の `SceneRecordData.isSkipped`。ホスト → 拡張の api NDJSON では常に書く
    public var skipped: Bool?
    public var reportPath: String?
    /// kind == log(ユーザー print の混入行など)
    public var message: String?
    /// kind == step のステップ全体の所要時間(ミリ秒。計測は ContinuousClock)。
    /// 後発の追加フィールド: Optional なので Codable 合成が欠損キーを自動で nil にし
    /// (decodeIfPresent 相当)、旧クライアントとの互換を保つ
    public var durationMs: Int?
    /// durationMs の内訳: セレクタ解決のための snapshot 取得合計(ミリ秒)
    public var snapshotMs: Int?
    /// durationMs の内訳: driver 操作呼び出し(tap/type/press/swipe/screenshot)の合計(ミリ秒)
    public var actionMs: Int?
    /// durationMs の内訳: 固定 sleep・ポーリング待ちの合計(ミリ秒)
    public var waitMs: Int?
    /// **順番待ち**: このステップの async タスクを作ってから最初の1命令が走るまで(ミリ秒)。
    /// 協調スレッドプールが詰まると、ステップは1命令も実行しないまま壁時計だけが進む ——
    /// 締め切り(FTSync.commandTimeout)が妥当かを判断する材料(実測: 20 秒超の
    /// ステップは snapshot/action/wait のどれにも計上されない時間が 99.7% を占めていた)
    public var scheduleDelayMs: Int?
    /// **このプロセスが実際に貰えた CPU 時間**(user+sys の増分。ミリ秒)。ホストが飽和していると
    /// 壁時計は進むのに CPU はほとんど増えない。**単独ではハングを検出できない**
    /// (I/O 待ちも CPU 0)ので、進捗の尺度と組み合わせて読む
    public var cpuMs: Int?
    /// **出力経路でブロックされた時間**(ミリ秒)。stdout/stderr は全書き手が1個のロックと
    /// blocking な write(2) を共有するので、読み手が詰まると協調スレッドプールごと止まり
    /// **全レーンが同時に固まる**(ConsoleOut の doc)。ここが durationMs の大半を占める
    /// ステップは、仕事をしていないのではなく**書けなくて進めなかった**
    public var ioBlockedMs: Int?
    /// **プロセスごと止まっていた時間**(専用 OS スレッドの心拍が遅れたぶんの合計。ミリ秒)。
    /// ここが durationMs の大半なら、ステップは待たされた側で締め切りは不当(StallMeter の doc)
    public var stallMs: Int?
    /// **協調スレッドプールが詰まっていた時間**(プール上の心拍が遅れたぶん)。
    /// stallMs が小さいのにこちらが大きい = 誰かが cooperative thread をブロックしている
    public var poolStallMs: Int?
    /// durationMs の内訳: occlusion-guard の Vision OCR と FM 照合(ミリ秒)。
    /// **スクショは actionMs 側**。ここが大きいステップは、判定ではなく**見えているかの確認**に
    /// 締め切りを使っている(Vision のモデル初回ロードは実測 25〜47 秒)
    public var guardMs: Int?
    /// guardMs の内訳: **OCR 段だけ**(残りが FM 段)。近道が近道になっているかを見る欄。
    /// 注記 `ocr-budget-exhausted` と併せて読む —— 予算ちょうどで並んでいれば予算が狭い
    public var ocrMs: Int?
    /// kind == step。ステップの減速(`HostLoadPacing`)で**実際に待った**ミリ秒。nil = 待っていない。
    /// durationMs には含まれない(待ちは計時の前)
    public var pacingMs: Int?
    /// kind == scenarioFinished。このシナリオの FM 呼び出し実測(回数・レイテンシ)。
    /// FM を使わなかったシナリオでは nil(キーごと省略)。FM はホスト全体で直列化するため、
    /// 並列実行では他レーンの待ちも含む値になる(FMHealth の doc 参照)
    public var fm: FMUsageRecord?
    /// kind == step。run を跨いで数える注記の機械可読コード(StepNote の rawValue)。
    /// 表示は description の括弧書きに含まれるが、**集計は必ずこちらを見る**
    /// (文言を変えた瞬間に集計が 0 件になるのを防ぐ。StepNote の doc 参照)。
    /// 後発の追加フィールドで Optional = 旧クライアント互換
    public var notes: [String]?
    /// kind == step。判定の分かれ目の足跡(`StepTrace.swift`)。無ければキーごと省略(= 測っていない。DR-75)
    public var trace: [StepTraceEntry]?
    /// kind == step。ステップの結果が確定した壁時計時刻(ISO8601+ミリ秒)。動画録画(record:true)の
    /// 再生位置ジャンプ用(録画の startedAt と突き合わせる)。failed 以外も付与されるが、
    /// 永続化(FailedStepRecord.at)は失敗ステップのみ
    public var at: String?
    /// kind == step。**DSL のコマンド名**(`tap` / `exist` / `textIs` …)。
    /// description から切り出さずに運ぶ —— 説明文は group の前置や注記の括弧書きが付くので、
    /// 文字列を割って数えると書式を変えた瞬間に静かに壊れる(notes と同じ理由)。
    /// 名前の集合は `CommandIndex`
    public var command: String?
    /// kind == step。応答時間計測(計測モードで画面を動かす操作のステップだけ。nil = 測っていない)
    public var response: ResponseMeasurementRecord?
    /// kind == responseReady。`index` のステップの t2 の確定
    public var readyUpdate: ResponseReadyUpdate?
    /// kind == step かつ status == failed。**どの経路で落ちたか**(`StepFailureKind` の rawValue)。
    /// 言えないときはキーごと省略 = 推測で埋めない
    public var failureKind: String?
    /// kind == installRequest。子→親 RPC の相関 id(ScenarioInstallControl が発番)
    public var requestID: Int?
    /// kind == installRequest。installApp() の明示引数(nil = 親が実行プロファイルの appPath を解決する)
    public var installPath: String?
    /// kind == runMemoWrite。writeRunMemo のキーと値(DeviceSessionHandoff.swift)
    public var memoKey: String?
    public var memoValue: String?
    /// kind == runMemoCommitted: ロックの中の書き込みが発行元の正本で確定した通し番号(memoKey / memoValue があれば書き込み・無ければ clear)
    public var memoSeq: Int?
    /// kind == step。[occlusion-guard] このステップが `occlusionFlip` の `visibilityGuardActive`
    /// 判定を通ったか(StepOutcome.guardEntered)。action など occlusionFlip を通らないステップでは
    /// false(意味を持つのは assert のみ)。後発の追加フィールドで Optional = 旧クライアント互換
    public var guarded: Bool?
    /// kind == scenarioFinished。検出できたときだけのアプリのクラッシュ事実
    /// (LastAppCrash.shared.snapshot()。検出無しなら nil = キーごと省略)
    public var appCrash: AppCrashRecord?
    /// kind == scenarioFinished。子が「このシナリオはこの環境では成り立たない」と宣言した理由
    /// (FTRuntime.skipScenarioNotApplicable)。立つのは passed == true のときだけ。
    /// kind == deviceSetUp の status "notApplicable" でも同じ理由を運ぶ(RunDeviceSession が後続を対象外にする)。
    /// 親は結果 JSON に `skipKind: notApplicable` + `skipReason` で残し、RunEvent.flowFinished と
    /// api NDJSON の scenarioFinished にも運ぶ(緑でも赤でもない = skipped。立たなければキーごと省略)
    public var notApplicableReason: String?
    /// scenarioFinished だけ。子は緑で終えたが、親が結果を捨てた理由(白紙・文字消え・凍結)。`passed` は false で来る
    public var resultDiscardedReason: String?
    /// kind == step / scenarioFinished: 前のイベントからの間にデバイスへ実際に送った操作の回数(`ActionCountingDriver`)。
    /// 0 は載せない(キーごと省略)。scenarioFinished は最後のステップの後の端数を運ぶ
    public var actions: Int?
    /// kind == scenarioFinished: このシナリオが run 全体のロックの待ちで止まっていた合計(ミリ秒)。0 は載せない(キーごと省略)。
    /// 親は `ScenarioRunRecord.lockWaitMs`(省略可。欄が無い = 待った記録が無い)へ畳む
    public var lockWaitMs: Int?
    /// kind == scenarioFinished: シナリオの終端で向きを元へ戻せなかったときの失敗の文言(事実。戻せたとき・回していないときはキーごと省略)。
    /// 親は `ScenarioRunRecord.orientationRestoreFailure` へ畳み、次のシナリオの前にその台の向きを戻す(`OrientationRestoreRequests`)
    public var orientationRestoreFailure: String?
    /// kind == scenarioFinished: 終端の復元で実際に撃った戻しの事実の1行ずつ(iOS だけ。回していないときはキーごと省略。`OrientationRestoreFacts`)。
    /// 親は `ScenarioRunRecord.orientationRestoreFacts` へ畳む
    public var orientationRestoreFacts: [String]?
    /// kind == scenarioFinished: 緑で終わったが、途中でアプリが居なくなっていた(見たステップが無い)事実の1行ずつ(英文。無いときはキーごと省略)。
    /// 親は `ScenarioRunRecord.appLossNotices` へ畳む
    public var appLossNotices: [String]?
    /// kind == scenarioFinished: サーバーの代役(stub / fake)を使った事実。宣言が無いシナリオではキーごと省略
    public var stubUsage: StubUsage?

    public init(kind: String) {
        self.kind = kind
    }

    /// ログに出すステップの文言(ソースコメントがあればそれ、無ければ description)
    public var displayText: String? { comment ?? description }

    /// 画面で前の行に畳む(出さない)ステップ。コメントで出す画面だけが使う(コマンドで出す MCP は畳まない)
    public var foldsIntoPreviousLine: Bool {
        StepLineFolding.folds(continuesLine: continuesLine, status: status)
    }

    /// 人が読む形(コメントで出す画面)で出さないステップ = 前の行に畳む・condition / action / expectation の外の成功とスキップ
    /// (`StepLogLayout.hiddenOutsideSections`)
    public var hiddenInLog: Bool {
        foldsIntoPreviousLine || StepLogLayout.hiddenOutsideSections(section: section, status: status, note: note)
    }

    /// 子の stdout へ書く形。前に改行を1つ足す(親は空行を捨てる): 利用者のコードや引き継いだ子プロセスが改行なしで同じ stdout へ
    /// 書いた直後だと、行がその後ろにつながって読めない(報告なし = 失敗・installRequest は返事が来ない・伏せる値の知らせは
    /// 平文のままログに出る)
    public func encodedChildLine() -> String {
        "\n" + encodedLine()
    }

    /// NDJSON 1 行にエンコードする(改行を含まない)
    public func encodedLine() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self),
              let line = String(data: data, encoding: .utf8) else {
            return #"{"kind":"log","message":"(encode error)"}"#
        }
        return line.replacingOccurrences(of: "\n", with: " ")
    }

    public static func decode(line: String) -> ScenarioEvent? {
        guard let data = line.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ScenarioEvent.self, from: data)
    }

    /// イベントの種類の全部(子が stdout へ書くもの・親が作って流すもの)。**子の stdout の行はこの種類のときだけイベントとして読む**
    /// (`decodeChildLine`)—— 利用者の `print` は同じ stdout に出るので、`"kind"` を持つ JSON(API の応答等)をイベントと読むと
    /// ログから消え、種類によっては合否まで上書きする。新しい種類を作ったらここへ足す(`ScenarioEventChildKindsTests` が
    /// ソース中の `ScenarioEvent(kind:)` と突き合わせる。足し忘れるとそのイベントは生の JSON のログ行に化ける)
    public static let knownKinds: Set<String> = [
        "afterAll", "beforeAll", "deadlineExclusion", "deviceFrozen", "deviceSetUp", "deviceTearDown", "fixSuggestion",
        "idleAllowance", "installRequest", "log", "paused", "recordingFinalizing", "responseReady", "runMemoClear",
        "runMemoCommitted", "runMemoWrite", "scenarioFinished", "scenarioStarted", "sceneFinished", "sceneStarted", "step",
        RunHookOutcome.notDeclaredEventKind, SecretRedactor.hostAnnouncementKind,
    ]

    /// 子の stdout の1行をイベントとして読む(知らない種類は nil = 呼び手が利用者の出力のログ行として扱う)
    public static func decodeChildLine(_ line: String) -> ScenarioEvent? {
        guard let event = decode(line: line), knownKinds.contains(event.kind) else { return nil }
        return event
    }
}

public extension StepResult.Status {
    /// サブプロセス境界を渡った locator は raw に前置き込みの文(event.detail)を持つ(`FlowLocator.raw`)ので、二重に付けない
    private static func prefixedOnce(_ prefix: String, _ summary: String) -> String {
        summary.hasPrefix(prefix) ? summary : prefix + summary
    }

    /// ScenarioEvent.status 用の文字列表現と詳細
    var eventStatus: (status: String, detail: String?) {
        switch self {
        case .passed:
            return ("passed", nil)
        case .passedViaFallback(let locator):
            return ("passedViaFallback", Self.prefixedOnce("resolved via fallback ", locator.summary))
        case .healed(let locator):
            return ("healed", Self.prefixedOnce("self-healed: ", locator.summary))
        case .failed(let reason):
            return ("failed", reason)
        case .skipped(let reason):
            return ("skipped", reason)
        case .inconclusive(let reason):
            return ("inconclusive", reason)
        }
    }
}

/// 同じソース行のつないだ呼び出しを画面で前の行に畳む規則(Swift の表示の全部がここを通る。拡張は stepDisplayText.ts の
/// `foldsIntoPreviousLine` が同じ規則)。畳むのは成功とスキップ —— 続きの印が付いたスキップは、頭の行と同じ打ち切りで走らなかった
/// 続きだけ(自分の理由のスキップには記録の側 `FTDriveCore.stepDisplay` が続きの印を付けない)。失敗・代替で解決等は伝える事実があるので出す
public enum StepLineFolding {
    public static func folds(continuesLine: Bool?, status: String?) -> Bool {
        continuesLine == true && (status == "passed" || status == "skipped")
    }
}

/// 実行ログのステップの行。CLI の各経路(ScenarioLogFormatter / RunLogFormatter / EventLogFormat)が共用する。
/// `lines` = 人が読む形(コメント表示): 節の初め(startsSection)に section 名だけの見出しを1行出し、ステップは見出しより1段深く
/// 番号を付けずに文だけを出し、印を行末に置く。
/// **✅ は expectation の成功だけ**(前提・操作の成功は印を付けない。ユーザー決定)。失敗・スキップ等の印は節を問わず付ける。
/// 見出しと印の規則は拡張の stepDisplayText.ts の stepLogLines と同じ(片方だけ変えない。detail の置き方は各経路の既存のまま)。
/// `commandLines` = MCP の応答の形(行ごとに印と `[section]` を前置し、コマンドで出す。AI が行単体で突き合わせる。
/// 注記(note)は説明の後に `(note)` で1行に付ける。`lines` は行の下の子の行 = DR-283)
public enum StepLogLayout {
    /// 不成立の `ifCanSelect` の記録の理由(skipped の detail)。記録は skipped のまま(結果 JSON・集計でセレクタが毎回飛ぶのを見えるようにする)
    public static let unmetBranchReason = "condition not met"

    /// 人が読む形(実行ログ・レポート・拡張)にステップを出す節 = コメント・分岐の見出しを使う節(DR-284。ユーザー決定)。
    /// マクロの `DescribeCommandCollector.branchHeadingSections`(IfChainCollector.swift)・拡張の stepDisplayText.ts の `DISPLAY_SECTIONS` と同じ集合(片方だけ変えない)
    public static let displaySections: Set<String> = ["condition", "action", "expectation"]

    /// 飛ばした scene(`sceneFinished` の `skipped`)の1行。本体は節の外の合成ステップで実行ログから消えるので、実行ログはこの行で飛ばしたことを言う。
    /// 理由は決め打たない(前のステップの失敗・対象外の宣言のどちらでも「走らなかった」は事実)
    public static func skippedSceneLine(scene: Int, title: String?) -> String {
        "  scene \(scene)\(title.flatMap { $0.isEmpty ? nil : ": \($0)" } ?? "") — skipped (not run)"
    }

    /// 人が読む形で出さないステップか = condition / action / expectation の外(scene の直下・前後処理)の成功とスキップ(ユーザー決定。DR-284)。
    /// 失敗・判定不能・代替で解決・自己修復・注記つきは出す(黙って消すと気づけない)。記録(結果 JSON・NDJSON)には全部残す。
    /// 拡張の stepDisplayText.ts の `hiddenInLog` と同じ規則(片方だけ変えない)。MCP の形(`commandLines`)は全部出す
    public static func hiddenOutsideSections(section: String?, status: String?, note: String?) -> Bool {
        !displaySections.contains(section ?? "") && (status == "passed" || status == "skipped") && (note ?? "").isEmpty
    }

    /// 人が読む形(実行ログ・レポート・拡張)で、印と `(skipped: …)` を付けずに出すスキップか = condition / action / expectation の中の
    /// 不成立の `ifCanSelect` で、行(text = 出す文言)が `→ false` で結果を言っているもの(DR-284。ユーザー決定)。
    /// まとまり(procedure・周回)の中の不成立の ifCanSelect は、`FTRuntime.stepDisplay` が自分の理由のスキップに数えず(`unmetBranchInGroup`)名前の行へ畳むので、この判定には来ない。
    /// 注記つきのものは畳まずコマンドの形(`→ false` を言わない)で出る = これも来ない(procedure の中も周の中と同じ出方)。
    /// 節の外・打ち切りで飛んだ ifCanSelect は ⚠️ のまま。
    /// 拡張の stepDisplayText.ts の `isUnmetBranch` と同じ規則(片方だけ変えない)。MCP の形(`commandLines`)は事実をそのまま出す
    public static func isUnmetBranch(command: String?, section: String?, status: String?, detail: String?, text: String) -> Bool {
        command == "ifCanSelect" && displaySections.contains(section ?? "") && status == "skipped" && detail == unmetBranchReason
            && text.hasSuffix(" → false")
    }

    /// 成功したステップに ✅ を付ける節か(expectation だけ)。実行ログ(`lines`)と Markdown レポート(FTDSL の
    /// ScenarioReportWriter)が共有する。拡張の stepDisplayText.ts も同じ規則
    /// `describeCommand` だけの行(直後のステップに当たらなかった説明。DR-273)・範囲の区切りの1行(`comment`。DR-275)・
    /// if 文の見出しの行(`branch`。DR-284)は検証ではないので付けない
    public static func marksPassedStep(section: String?, command: String?) -> Bool {
        section == "expectation" && command != "describeCommand" && command != "comment" && command != "branch"
    }

    public static func commandLines(indent: String, index: Int, section: String?, text: String, note: String?,
                                    status: String?, detail: String?, trailer: String = "") -> [String] {
        let head = "\(index). \(section.map { "[\($0)] " } ?? "")\(text)\(note.map { "(\($0))" } ?? "")"
        switch status {
        case "passed":
            return ["\(indent)✅ \(head)\(trailer)"]
        case "passedViaFallback":
            return ["\(indent)✅ \(head)(\(detail ?? ""))\(trailer)"]
        case "healed":
            return ["\(indent)🔧 \(head) → \(detail ?? "")\(trailer)"]
        case "failed":
            return ["\(indent)❌ \(head)\(trailer)"] + detailLines(detail, prefix: "\(indent)   ")
        case "inconclusive":
            return ["\(indent)❓ \(head) (inconclusive: \(detail ?? ""))\(trailer)"]
        default:
            return ["\(indent)⚠️ \(head) (skipped: \(detail ?? ""))\(trailer)"]
        }
    }

    /// 失敗の理由の行。対処は改行して次の行から書く(DR-283)ので、どの行も同じ字下げにする(2行目以降が行頭へ戻らない)
    static func detailLines(_ detail: String?, prefix: String) -> [String] {
        (detail ?? "").split(separator: "\n", omittingEmptySubsequences: false).map { "\(prefix)\($0)" }
    }

    /// detail: passedViaFallback / healed / failed / inconclusive / skipped の文言。trailer: 文の直後に足す文字列(所要時間等)
    /// depth: ブロックの入れ子の深さ(ScenarioEvent.depth)。1段2字でステップの行と失敗の理由の行を字下げする
    public static func lines(indent: String, section: String?, command: String?, startsSection: Bool, depth: Int = 0,
                             text: String, note: String?, status: String?, detail: String?, trailer: String = "") -> [String] {
        var lines: [String] = []
        if startsSection, let section { lines.append("\(indent)\(section)") }
        let nested = String(repeating: "  ", count: max(0, depth))
        // 番号は出さない・ステップは見出しより1段深く(決定: ユーザー)。節の外(section nil = 見出しの無い行)は見出しと同じ段に戻す
        // (1段深いと直前の節の見出しの下に並んで、その節の行に見える。DR-296)
        let base = section == nil ? indent : "\(indent)  "
        let head = "\(base)\(nested)\(text)"
        let check = marksPassedStep(section: section, command: command) ? " ✅" : ""
        switch status {
        case "passed":
            lines.append("\(head)\(trailer)\(check)")
        case "passedViaFallback":
            lines.append("\(head)(\(detail ?? ""))\(trailer)\(check)")
        case "healed":
            lines.append("\(head) → \(detail ?? "")\(trailer) 🔧")
        case "failed":
            lines.append("\(head)\(trailer) ❌")
            lines += detailLines(detail, prefix: "\(base)   \(nested)")
        case "inconclusive":
            lines.append("\(head) (inconclusive: \(detail ?? ""))\(trailer) ❓")
        default:
            lines.append(isUnmetBranch(command: command, section: section, status: status, detail: detail, text: text)
                         ? "\(head)\(trailer)" : "\(head) (skipped: \(detail ?? ""))\(trailer) ⚠️")
        }
        // 注記は行(失敗なら理由も)の下に1段深く(DR-283)
        if let note { lines.append("\(base)  \(nested)⚠️ \(note)") }
        return lines
    }
}

/// 人が読む実行ログ(コメント表示)のシナリオ開始の見出し。CLI の実行ログ(子の出力・モニター・results log)だけが使う
/// (拡張から起こした実行のレーンは runLaneModel.ts の日英の文言で出す = 別の形)。
/// `scenario` = 「クラス名.メソッド名」(最後の `.` で分ける。無ければ class の行を出さない)。platform が無ければその行を省く
public enum ScenarioHeaderLayout {
    public static func lines(scenario: String, title: String?, platform: String?, variant: String?) -> [String] {
        var lines = ["▶ running test"]
        if let platform { lines.append("platform: \"\(platform)\"") }
        var method = scenario
        if let dot = scenario.lastIndex(of: ".") {
            lines.append("class \(scenario[..<dot])")
            method = String(scenario[scenario.index(after: dot)...])
        }
        let titlePart = title.flatMap { $0.isEmpty ? nil : ": \($0)" } ?? ""
        lines.append("scenario \(method)\(titlePart)\(variant.map { " [\($0)]" } ?? "")")
        return lines
    }

    /// 結果の行の末尾に付ける代役の印(` [STUB][FAKE]`)。使っていなければ空 = 行は変わらない
    public static func standInSuffix(_ usage: StubUsage?) -> String {
        guard let marks = usage?.marks, !marks.isEmpty else { return "" }
        return " \(marks)"
    }

    /// シナリオ終了の行(`S0010: ✅ passed` と `report: <path>`)。method は開始の見出しと同じ分け方
    public static func finishLines(for event: ScenarioEvent) -> [String] {
        let scenario = event.scenario ?? ""
        let method = scenario.lastIndex(of: ".").map { String(scenario[scenario.index(after: $0)...]) } ?? scenario
        let outcome = event.notApplicableReason != nil ? "⏭ skipped (not applicable)"
            : event.passed == true ? "✅ passed"
            : event.resultDiscardedReason.map { "🗑 result discarded: \($0)" } ?? "❌ failed"
        var lines = ["\(method): \(outcome)\(standInSuffix(event.stubUsage))"]
        if let report = event.reportPath { lines.append("report: \(report)") }
        return lines
    }
}

/// ScenarioEvent.continuesLine を決める控え(子の FTDriveCore.recordStep が1シナリオに1つ持つ)。
/// コメントのある行で、直前のステップと同じ行・その行の今の束でまだ出ていないコマンドなら続き。
/// 同じコマンドが再び来たら新しい束 = 1行のループの繰り返しは畳まない(つないだ呼び出しと区別する手が他に無い:
/// 単独の `textIs` も内部で掴んだ要素のメソッドを通るので、通り道では見分けられない)
/// `chainTail`(1行でつないだ DSL のコマンドの最後の名前。マクロの表 `chainTailByLine`)があれば、束の頭はそのコマンドの行 = 前のコマンドは
/// 続きとして畳む(頭の `select` を ✅ で先に出すと、後ろの `textIs` の失敗の ❌ と同じコメントが2行になる)。途中で失敗すれば失敗の行が1行で出る
public struct StepLineContinuation: Sendable {
    private var lineKey: String?
    private var commands: Set<String> = []
    private var awaitingTail: String?
    private var chainSeen = 0
    private var chainLength: Int?

    public init() {}

    /// lineKey: コメントのあるステップの "ファイル:行"(コメントが無ければ nil = 束を切る)
    /// chainLength: 鎖に同じコマンド名が2回以上入る行(`tap("#a").tap()`)の鎖のコマンド数。名前では続きと次の周を見分けられないので位置で数える
    /// (鎖の数だけ来るまでは同じ名前も続き・数え終えたら次の周 = 新しい束)
    public mutating func next(lineKey: String?, command: String?, chainTail: String? = nil, chainLength: Int? = nil) -> Bool {
        if let lineKey, let command, lineKey == self.lineKey {
            let inRepeatedChain = self.chainLength.map { chainSeen < $0 } ?? false
            if !commands.contains(command) || inRepeatedChain {
                commands.insert(command)
                chainSeen += 1
                if awaitingTail == command, !inRepeatedChain || chainSeen == self.chainLength { awaitingTail = nil; return false }
                return true
            }
        }
        self.lineKey = lineKey
        commands = command.map { [$0] } ?? []
        chainSeen = 1
        self.chainLength = lineKey == nil ? nil : chainLength
        if lineKey != nil, let chainTail, let command, command != chainTail || chainLength != nil { awaitingTail = chainTail; return true }
        awaitingTail = nil
        return false
    }

    /// 束の頭が畳まれずに自分の行で出た(失敗・注記つき・代替で解決など)= 最後のコマンドを頭にしない(同じコメントを2行にしない)。
    /// 後ろのコマンドは続き(打ち切りのスキップも畳む)
    public mutating func headShown() { awaitingTail = nil }

}
