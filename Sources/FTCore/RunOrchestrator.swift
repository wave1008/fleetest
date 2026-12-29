// RunOrchestrator.swift
// シナリオ並列実行のオーケストレーション。CLI(fleetest run --port / fleetest api run)が使う。
// シナリオ実行の実体は fleetest-scenarios サブプロセス(ScenarioHost)で、
// FM フックはサブプロセス側が持つ。ワーカーのドライバはウォームアップ・接続確認用。

import Foundation
import Synchronization

/// 1 シナリオの間にステップが報告した snapshot 所要の最大(runWorker の測り直しの門の材料)。
/// onEvent は同期の @Sendable クロージャで、runOne が返る前に全ステップを配り終えるので
/// actor + Task だと読む時点で書き込みが済んでいる保証が無い。`@unchecked Sendable` の根拠は lock
final class SlowestStepSnapshot: @unchecked Sendable {
    private let lock = NSLock()
    private var maxMs: Int?

    func note(_ ms: Int) {
        lock.lock()
        defer { lock.unlock() }
        maxMs = Swift.max(maxMs ?? ms, ms)
    }

    var value: Int? {
        lock.lock()
        defer { lock.unlock() }
        return maxMs
    }
}

/// 並列ワーカーからの文字列記録の収集(劣化ワーカー・振り直し監査)。run() が summary に畳む。
actor NoteCollector {
    private var entries: [String] = []
    func add(_ entry: String) { entries.append(entry) }
    func snapshot() -> [String] { entries }
}

/// 振り直しの監査記録。`all` は run.json の freezeRetries(時系列で混ぜた全件)、requeued / limit は同じ記録を種類で分けた写し
actor RetryCollector {
    private var all: [String] = []
    private var requeued: [String] = []
    private var limit: [String] = []
    func addRequeued(_ entry: String) { all.append(entry); requeued.append(entry) }
    func addLimitReached(_ entry: String) { all.append(entry); limit.append(entry) }
    func snapshot() -> (all: [String], requeued: [String], limit: [String]) { (all, requeued, limit) }
}

actor AnomalyCollector {
    private var entries: [WorkerAnomalyRecord] = []
    func add(_ entry: WorkerAnomalyRecord) { entries.append(entry) }
    func snapshot() -> [WorkerAnomalyRecord] { entries }
}

/// 並列ワーカーから数える用の素朴なカウンタ
actor Counter {
    private var value = 0
    func increment() { value += 1 }
    func snapshot() -> Int { value }
}

/// 通過数を OS ごとに数える。仕事の列は OS ごとなので、別の OS の通過は「このレーンだけが不調」の証拠にならない
actor PlatformPassCounter {
    private var values: [String: Int] = [:]
    func increment(_ platform: String) { values[platform, default: 0] += 1 }
    func snapshot(_ platform: String) -> Int { values[platform, default: 0] }
}

/// 中断要求の状態(RunOrchestrator.requestInterrupt() が立てる)。並列ワーカーから
/// 読まれるため actor で直列化する(他の Counter 等と同じ理由)
actor RunInterruptFlag {
    private var requested = false
    private var waiters: [CheckedContinuation<Bool, Never>] = []
    func request() {
        requested = true
        resumeWaiters(with: true)
    }
    func isRequested() -> Bool { requested }
    /// 中断が来たら true・`stopWaiting()` で打ち切られたら false を返す(待ち手を漏らさないため、
    /// 待ちの相手が先に終わった呼び手は必ず stopWaiting を呼ぶ)
    func waitUntilRequested() async -> Bool {
        if requested { return true }
        return await withCheckedContinuation { waiters.append($0) }
    }
    func stopWaiting() { resumeWaiters(with: false) }
    private func resumeWaiters(with value: Bool) {
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: value) }
    }
}

/// 1 シナリオあたりの凍結再実行上限。ポイズンシナリオのフリート全滅を防ぐ
/// (2→1: 意図的に NG になるテストがデバイス不調と重なった際の再実行を最小化。ユーザー決定)
let MAX_FREEZE_RETRIES = 1

/// ワーカー・サーキットブレーカ: 同一ワーカーで通常失敗(凍結/消失に該当しない)が連続でこの回数に
/// 達し、**かつその間に別のレーンが通っていたら**、原因不明でも「不調ワーカー」とみなして離脱させ
/// 現シナリオを振り直す(判定は WorkerCircuitBreaker)。凍結/消失の個別プローブで拾えない不良
/// (ブリッジのウェッジ・ANR 連発等)で死んだワーカーへ投げ続ける事故を防ぐ
let WORKER_FAILURE_CIRCUIT_THRESHOLD = 3

/// 1論理デバイスの復帰試行上限。復帰→即死→復帰の暴走防止
let MAX_WORKER_REVIVES = 2

/// 参加したレーンの key 集合(broadcast のドレイン文言用)。lease の記帳は RunLeaseLedger
private actor JoinedLaneKeys {
    private var keys: Set<String> = []
    func insert(_ key: String) { keys.insert(key) }
    func snapshot() -> Set<String> { keys }
}

/// runWorker() の離脱理由。.retired は「デバイス使用不能でループを抜けた」場合のみで、
/// superviseWorker の復帰トライへ渡す worker を保持する(キュー消化を再開できる)
enum WorkerExit {
    case completed(Int)
    case retired(failed: Int, worker: RunWorker)
}

/// シナリオ群をワーカー群で並列消化する。進捗は events(AsyncStream)で配信され、
/// run() の完了時に finish する。イベントはバッファされるため消費開始が遅れても失われない。
public final class RunOrchestrator: Sendable {
    public let events: AsyncStream<RunEvent>
    let continuation: AsyncStream<RunEvent>.Continuation
    private let workers: [RunWorker]
    let settings: ScenarioExecutionSettings
    let reportDir: URL
    let project: TestProject
    let workspaceRoot: URL
    /// デバッグ実行(ブレークポイント・ステップ実行)。呼び出し側が単一シナリオ実行時のみ指定する
    let debug: ScenarioDebugOptions?
    let recorder: RunRecorder?
    /// run 全体で1つ。レーン鍵(論理名)ごとのデバイスセッション。復帰したワーカーも同じ論理名なので
    /// 同じセッションを引き継ぐ(復帰はアプリのデータを消さないので setUpDevice は再実行しない)
    let deviceSessions = RunDeviceSessionBook()
    /// 仕事を最後まで終えた(離脱しなかった)デバイス。afterAll を走らせる先の候補(終えた順)
    struct FinishedLane: Sendable {
        let label: String
        let platform: String
        let connection: DriverConnection
        let leaseKey: String?
        /// afterAll の宛先を条件で選ぶ入力(DR-237)
        let traits: DeviceTraits
    }
    let finishedLanes = LockedValue<[FinishedLane]>([])
    /// run の終わりの停止を分けるための進み・レーン・段の控え(測る口だけ。`RunStallWatch`)
    let stall = RunStallWatch.State()
    /// run profile の record:true 時のワーカー動画録画(nil = 無効)。VideoRecordingCoordinator.swift
    let videoRecording: VideoRecordingCoordinator?
    /// recordingFinalizing を出す時点の判定(TestingSlots の宣言参照)
    let testingSlots = TestingSlots()
    /// Android の画面凍結(blank-screen)判定。FTCore は FTAndroid に依存できない(循環)ため
    /// 実プローブ(AndroidHealthProbe)の注入は呼び出し側(fleetest ターゲット)が行う。
    /// nil(未注入)時は常に false(凍結扱いしない)
    private let isDeviceFrozen: (@Sendable (String) async -> Bool)?
    /// Android デバイスが実行中に到達不能(adb で offline/未検出=プロセス消滅・watchdog 再起動 down 等)に
    /// なったかの判定。凍結(adb 生存・画面のみ死)とは別で、こちらは adb からデバイス自体が消えた状態。
    /// isDeviceFrozen と同じ理由で呼び出し側が注入(未注入時は常に false)
    private let isDeviceUnreachable: (@Sendable (String) async -> Bool)?
    /// xcuitest ブリッジのランナーログ(.fleetest/bridge-<port>.log)の現在サイズ。ログ成長=ランナー生存
    /// の傍証として bridgeUnreachable の busy/ウェッジ判別に使う。ログパスは FTBridgeClient 側の知識
    /// なので isDeviceFrozen と同じ理由で注入。取得不能・非 xcuitest は nil(判別に使わない)
    private let bridgeLogSize: (@Sendable (RunWorker) -> UInt64?)?
    /// ホスト側のランナープロセス(xcuitest の xcodebuild)の生死。nil を返すのは「分からない」
    /// (in-app ブリッジのようにホスト側にプロセスが無い形)。BridgeLiveness.decide の材料
    private let runnerProcessAlive: (@Sendable (RunWorker) -> Bool?)?
    /// inapp-boost の実機で、in-app のポートの台帳(endpoint の token)か USB トンネルが消えているか。
    /// nil を返すのは「分からない・対象外」(`BridgeLiveness.decide` の材料)。台帳は FTBridgeClient の知識なので注入
    private let inAppBridgeRecordsGone: (@Sendable (RunWorker) -> Bool?)?
    /// 失敗後チェックの /status プローブ 1 回分。isDeviceFrozen と同じ理由で注入(BridgeClient は
    /// FTBridgeClient)。inapp-boost モードは主ポート(in-app)が別アプリのシナリオ中サスペンドされ
    /// 「TCP 受理・HTTP 無応答」になるため、注入側で xcuitest 側ポートを叩く(DS-8.8)。
    /// 未注入時は worker.driver への素朴なプローブにフォールバック
    private let probeBridge: (@Sendable (RunWorker) async -> BridgeProbeOutcome)?
    /// run-lease(RunLease.write/remove、FTBridgeClient)。ワーカーが稼働中のデバイスキーを持ち、
    /// run() 内のハートビートが 5 秒毎に打ち直す。書き手は isDeviceFrozen と同じ理由
    /// (FTCore は FTBridgeClient に依存できない)で fleetest ターゲットが注入
    let runLeases: RunLeaseLedger
    /// 録画中 lease(RecordingLease.write/remove)。videoRecording?.start(_:) が true
    /// (録画プロセスの起動に成功)を返したキーだけ持つ
    let recordingLeases: RunLeaseLedger
    /// どちらかの lease の書き手が注入されているか(未注入ならハートビートを起こさない)
    private let hasLeaseWriters: Bool
    /// 実行プロファイル名(run.json の profile と同じ由来。DS-18 の RunProgressRecord.profile)。
    /// orchestrator は解決済みプロファイルの構造を知らないため、呼び出し側が文字列で渡す
    private let profile: String?
    /// run 進捗の書き手(`RunProgressLedger.write` を pid・ディレクトリで束ねたもの)。
    /// isDeviceFrozen 等と同じ理由(FTCore はプロセス起動側の知識を持たない)で fleetest ターゲットが注入
    private let writeRunProgress: (@Sendable (RunProgressRecord) -> Void)?
    private let removeRunProgress: (@Sendable () -> Void)?
    /// 準備中の端末ごとの供給の段階(台帳の supply)。nil = 台帳を書かない経路
    private let supplyProgress: RunSupplyProgress?
    /// 残り見積もり(DS-18.4)の実績。呼び出し側は**同じ run の `LPTOrdering.apply` に渡したもの**を渡す ——
    /// 別に作ると走査が2回になり、「並び順」と「残り時間」が別々の実績集合を見る
    private let progressHistory: LPTHistory
    /// run() の頭で構築し、その run の間だけ生きる(run をまたいで使い回さない)。
    /// 並行ワーカーが開始する前に一度だけ代入し、以降は読むだけ(TestingSlots 等と違い actor に
    /// しないのは、生成が run() の単一箇所に閉じているため)
    var progressState: RunProgressState? {
        get { progressStateBox.withLock { $0 } }
        set { progressStateBox.withLock { $0 = newValue } }
    }
    private let progressStateBox = Mutex<RunProgressState?>(nil)
    /// 入口の status が通らず離脱したワーカー(label)の XCUITest ブリッジの照会結果。離脱の後始末が1回だけ取り出す
    let entryProbes = LockedValue<[String: BridgeProbeOutcome]>([:])
    /// ワーカー離脱(retired)時の後始末(ウェッジしたブリッジプロセスの停止等)。復帰(revive)の
    /// 有無に関係なく離脱の度に必ず呼ぶ — 復帰しない離脱(キュー空・上限到達)で kill を省くと、
    /// ウェッジしたランナーがシミュレータを掴んだまま生き残り、次回 run の新ブリッジと
    /// 2ランナー競合を起こす。isDeviceFrozen と同じ理由で呼び出し側が注入
    /// 第2引数 = 入口の生存確認(status)が通らず離脱したときの XCUITest ブリッジの照会結果(inapp-boost のときだけ。それ以外は nil)。
    /// 止める範囲の判断は `RetiredBridgeCleanup.scope`
    let cleanupRetiredWorker: (@Sendable (RunWorker, BridgeProbeOutcome?) async -> Void)?
    /// retired ワーカーの論理デバイス復帰。nil(未注入)なら復帰を試みず即ギブアップ
    /// (呼び出し側がプロファイル経由の場合のみ注入。--port 等の非プロファイル経路では nil)
    let reviveWorker: (@Sendable (RunWorker) async -> RunWorker?)?
    /// シナリオの境目で「表示が止まっていないか」を確かめる(FTAndroid.DisplayFreezeWatch。判定は DisplayFreezeDetector)。
    /// 確定したレーンは .frozen と同じ扱い(直前の結果を捨てて振り直し・離脱・revive)。isDeviceFrozen と同じ理由で注入
    let checkLaneDisplay: LaneDisplayCheck?
    /// 描画の状態(白紙・文字消え)で離脱したレーンのデバイスへ、revive の前に回復を1回撃つ(実体は
    /// FTAndroid.ScreenRenderingRecoverer。1台1回の台帳と効いたかの測定はあちらの責務)。nil = 撃たない(離脱と振り直しは行う)
    let recoverRendering: RenderingRecovery?
    /// run の最後のログに出す「再起動では戻らなかった台」の名前(マシンごとの公表 `UnrecoveredDeviceStore`。run の前の分も含む)
    private let unrecoveredDevices: (@Sendable () -> [UnrecoveredDeviceStore.Entry])?
    /// この run の前の点検で除外した台(`DisplayFreezeWatch.key`)。レーンに入らないが、前の run の残りではない
    private let excludedBeforeRun: (@Sendable () -> Set<String>)?
    /// この run のレーンに入ったデバイスの鍵(run の最後の案内を、この run で使った台とそれ以外に分ける)
    let usedDeviceKeys = LockedValue<Set<String>>([])
    /// 切り離しの判定帳(`RenderingLaneBook`)。判定と記録を1回のロックで行う
    let renderingBook = LockedValue<RenderingLaneBook>(RenderingLaneBook())
    /// 描画の状態で離脱し、回復待ちのレーン(レーン key → 状態)。superviseWorker が離脱後に1回だけ引く
    let renderingPending = LockedValue<[String: DeviceScreenState]>([:])
    /// 切り離しを許すか。broadcast は各レーンが同じセットを1回ずつ回すのが目的で、振り直し先が無い
    let detachesRendering = LockedValue<Bool>(true)
    /// 各シナリオを子へ渡す直前に、画面に残ったシステムアラートを消す(`ResidualSystemAlertClearing`)。
    /// 戻り値はレーンへ出す1行(nil = 何もしなかった)。**init に既定値を置かない**(呼び手の渡し忘れを
    /// コンパイルで止める。消せない経路は警告だけを返す口を明示して渡す)
    let clearResidualSystemAlert: (@Sendable (RunWorker) async -> String?)?
    /// 各シナリオの前に済ませる、画面を動かさない準備。前のシナリオの終了直後に裏で始め(`checkLaneDisplay` と並走)、
    /// 次のシナリオの前(`clearResidualSystemAlert` より前)に完了を待つ。そのワーカーの最初のシナリオの前は同期で撃つ。
    /// ワーカーが抜けるときも裏の準備の完了を待ってから抜ける(`runWorker`)。**init に既定値を置かない**
    /// 戻り値はそのシナリオのログへ出す1行(nil = 何も言うことが無い。上限切れ等の警告)
    let prepareBeforeScenario: (@Sendable (RunWorker) async -> String?)?
    /// ワーカーがレーンを離れるとき(キューを掃き切った後)に、向きを最後に1回戻す(iOS は縦へ・Android は run の最初の回転の設定へ。
    /// 中身は `ProfileWorkerFactory.restoreOrientationAtRunEnd`)。戻り値はレーンへ出す1行。
    /// 次のシナリオの前の復元(`clearResidualSystemAlert`)は最後のシナリオの後には走らない。未注入は合法(配線漏れは
    /// `OrientationRestoreBeforeScenarioTests.testRunEndRestoreIsWired` が2経路を固定)
    let restoreOrientationAtRunEnd: (@Sendable (RunWorker) async -> String?)?
    /// 緑で終わったシナリオの直後に、そのレーンの XCUITest ランナーを測り直す(劣化していれば同じポートで
    /// 起動し直す)。引数 = worker・そのシナリオのステップ snapshot 所要の最大(ms。無ければ nil)・
    /// そのレーンへ 1 行出す口。測るか・どう起動し直すかは FTBridgeClient 側の知識なので
    /// isDeviceFrozen と同じ理由で注入。**未注入は合法なので配線漏れはコンパイルで止まらない**
    /// (`RunnerMidRunRecheckTests` が 2 経路を固定)。
    /// 供給時の再利用でしか測っていなかった頃は、run の途中で劣化したレーンが最後まで 1 問 3.7 秒を払った。
    /// **戻り値 `.restarted` = 実際に起動し直した**(WorkerAnomalyRecord kind:"recovered" recovery:.runnerRestart の
    /// 生成に使う。健全・未測定・起動し直し失敗は `.unchanged`)。**`.unusable` = 起動し直した直後でも 1 問にも答えない**:
    /// レーンを離脱させる(復帰の可否は reviveWorker 側の門が決める)
    let recheckRunner: RunnerRecheck?
    /// シナリオの境目の表示の確認。log はそのレーンの実行ログへ
    /// 第 2 引数はそのプラットフォームの SUT の bundle ID / パッケージ名(確認の home の後に前面へ戻す。分からなければ nil)
    public typealias RenderingRecovery = @Sendable (RunWorker, DeviceScreenState, _ log: @escaping @Sendable (String) -> Void) async
        -> RenderingRecoveryOutcome
    public typealias LaneDisplayCheck = @Sendable (RunWorker, String?, _ log: @escaping @Sendable (String) -> Void) async
        -> LaneDisplayCheckOutcome

    public enum RunnerRecheckVerdict: Sendable, Equatable {
        case unchanged
        case restarted
        case unusable(reason: String)
    }

    public typealias RunnerRecheck =
        @Sendable (RunWorker, Int?, @escaping @Sendable (String) -> Void) async -> RunnerRecheckVerdict
    /// 遅延参加ワーカー(iOS ブリッジ供給待ち)。platforms は「後から必ず来る platform」の宣言で、
    /// これが無いと初期ワーカーに iOS が居ない時点で iOS シナリオが「担当ワーカーなし」で即失敗する。
    /// provider は供給完了時にワーカー群を返す(失敗時は空配列。キューに残った分は run 末尾の
    /// ドレインが「実行できるワーカーがありません」で失敗確定する)。
    /// Android を iOS 供給(壊れたブリッジの置き換え=数十秒)の完了待ちにしないための機構。
    private let lateWorkers: (platforms: Set<String>, provider: @Sendable () async -> [RunWorker])?
    /// プロファイルが宣言した全デバイス(レーン名 = `RunWorker.logicalName`)。供給が済んでも参加しなかったデバイスを
    /// 「試していない台が落ちた」(DR-214)として `ScenarioQueue.laneNeverJoined` へ記帳する元。空 = 記帳しない
    private let plannedLanes: [(lane: String, platform: String)]
    /// `plannedLanes` の台の性質(レーン名で引く。DR-237)。参加しなかった台を結論で「合う台が欠けた」と言うための入力。無い台は読めなかった扱い
    private let plannedTraits: [String: DeviceTraits]
    /// installApp() の親実行ハンドラ(RPC)。nil なら子は --host-install 無しで起動し、
    /// フォールバック(--app-path・明示引数・明示エラー)に委ねる(ScenarioHost.run 参照)。
    /// 呼び出し側(fleetest ターゲット)が InstallHandlerFactory 経由で注入する
    let installHandler: (@Sendable (RunWorker, String?) async -> (ok: Bool, message: String))?
    /// 実行プロファイルが解決した bundle ID。**platform 別**(ios/android で
    /// 別の ID になりうるので単一値にできない)。シナリオのアプリ
    let appBundleIDs: [String: String]
    /// 実行プロファイルが解決したアプリ。**platform 別**(appBundleIDs と同じ理由)。
    /// 子の UI フレームワーク判定にパッケージのパスを渡すために持つ —— 実機は simctl で
    /// バンドルを引けないため、これが無いと毎ステップ「不明」に落ちる。
    /// **配るビルドは端末の種別で変わる**ので platform だけでは決まらない
    /// (ResolvedAppTarget.packagePath(physical:))
    let appTargets: [String: ResolvedAppTarget]
    /// 劣化・離脱したワーカーの収集(summary/レポートの degradedWorkers に載せる)。
    private let degraded = NoteCollector()
    /// 振り直し(結果取り消し+requeue)の監査記録(summary/レポートの freezeRetries に載せる)。
    let retries = RetryCollector()
    /// 上2つと**同じ事象**の構造化版(run.json の workerAnomalies)。prose と別に持つのではなく
    /// 同じ場所で同時に足す —— 片方だけ足すと「表示には出るが機械可読には無い」に戻る
    let anomalies = AnomalyCollector()
    /// FM の実呼び出しが全滅したまま走ったシナリオ数(summary の fmUnavailableScenarios)。
    /// **合否には使わない** —— 読み手に「この緑は守りが効いていない」と伝えるための数
    let fmUnavailable = Counter()
    /// 通ったシナリオ数(OS ごとの全レーン合計)。ワーカー・サーキットブレーカの「離脱の証拠」
    /// (WorkerCircuitBreaker の冒頭)。自レーンの通過は streak を切るので、streak 中の増分は他レーンの通過
    let runPasses = PlatformPassCounter()
    /// 子が対象外を宣言したシナリオ数(summary.skipped)。`runPasses` にも数える(レーンは健全)
    let runSkipped = Counter()
    /// 台の条件に合う台が無く、全台が読めて対象外(緑)で確定した本数(`RunOrchestrator+DeviceRequirements`。summary.skipped に足し、サマリの1行に出す)
    let deviceGapSkipped = LockedValue<Int>(0)
    /// pulled で配られた本数(= この run の total)。shared / broadcast では使わない。
    /// 対象外を親へ返して他のマシンの台へ回し直した分は引く(`resolveNotApplicable`。その結果はこの子のものでなくなる)
    let handedOut = LockedValue<Int>(0)
    /// 呼び出し側(ローカル `api run`/`run`)が SIGINT/SIGTERM を受けたときに立てる。
    /// 新しいシナリオの配布だけを止める(実行中の子プロセスの SIGTERM は呼び出し側の責務 ——
    /// registerChildProcess 経由でホスト(fleetest ターゲット)が直接持つ登録簿を撃つ。ここに
    /// 二重に持たない)。立った後は通常の完了経路(録画の停止・index.json・lease 解放・
    /// drain)をそのまま通る —— 新規に何かを分岐させない
    let interruptRequested = RunInterruptFlag()
    /// 遅延参加が1台も来なかったときの中止理由(nil = 中止していない)。**中止も interruptRequested を立てて
    /// 配布を止める**が、利用者の中断ではないので、中断のときだけ省く後始末は `stoppedByUser` で見分ける
    let lateJoinAbort = LockedValue<String?>(nil)
    /// 親の取りやめで1本も流さずに止めた理由(`awaitStartGate` で取りやめが中断に勝ったときだけ入る。`lateJoinAbort` にも入る)
    let startCancelled = LockedValue<String?>(nil)
    /// pulled の配り手(中断で待ちを解く相手)。requestInterrupt と run の設定のどちらが先でも解けるよう、中断済みかを一緒に持つ
    private let pullInterrupt = LockedValue<(source: (any ScenarioPullSource)?, interrupted: Bool)>((nil, false))
    /// ScenarioHost.run(registerChildProcess:) への素通し(呼び出し側が実行中の子を SIGTERM
    /// できるようにする登録口。FTCore は fleetest ターゲットの型を知らないので closure で受ける)
    let registerChildProcess: (@Sendable (Process) -> @Sendable () -> Void)?
    /// 連続失敗の台帳(LaneFailureStreakStore)の置き場 = リポジトリの `.fleetest/`。nil = 引き継がない
    let laneStreakStateDir: URL?
    /// シナリオごとの「最後に通ってから落ちたデバイス」(ScenarioFailureWitnesses)。別のデバイスでも落ちたシナリオの赤は
    /// ブレーカに数えない。置き場は laneStreakStateDir(nil なら run の中だけ)
    private let failureWitnesses: LockedValue<ScenarioFailureWitnesses>
    /// 人のライブ操作の台帳の置き場(`ScenarioRecording.humanOperationsStateDir` へ運ぶ)。nil = 引かない
    let humanOperationsStateDir: URL?

    /// ワーカー離脱を通知(イベント yield + 劣化ワーカー収集)を1箇所に集約する。
    /// **cause は呼び出し側が型から決めて渡す**(message の文字列を後から解析しない。既定値を置かない =
    /// 新しい呼び出し元の渡し忘れをコンパイルで止める)
    func reportWorkerFailed(_ worker: RunWorker, _ message: String,
                                    cause: WorkerAnomalyCause?) async {
        continuation.yield(.workerFailed(worker: worker.label, message: message))
        await degraded.add("\(worker.label): \(message)")
        await anomalies.add(WorkerAnomalyRecord(
            kind: "degraded", worker: Self.workerID(worker), label: worker.label, reason: message,
            cause: cause))
    }

    /// 連続失敗の台帳の置き場。注入が無い・鍵が無い(論理名なし)ときは nil = 引き継がない
    func laneStreakKey(_ key: String?) -> (dir: URL, key: String)? {
        guard let dir = laneStreakStateDir, let key else { return nil }
        return (dir, key)
    }

    /// ブレーカに数えた失敗の直後に台帳へ写す。**中断で終わったシナリオの失敗は持ち越さない**
    /// (デバイスの性質ではない)。**trip でも消さない**(消すのは通過だけ)—— 消すと 1 run に 2 件しか
    /// 受け取らない不調機(ロック画面のままだったエミュレータ)は次の run で 0 から数え直し、2 run に 1 回しか外れない。
    /// 復活したレーンは最初の失敗で再び離脱し、直っていれば最初の通過で台帳が消える
    func persistStreak(_ breaker: WorkerCircuitBreaker, key: String?) async {
        guard let s = laneStreakKey(key), await !stoppedByUser() else { return }
        LaneFailureStreakStore.save(stateDir: s.dir, key: s.key, scope: project.name,
                                    consecutiveFailures: breaker.consecutiveFailures)
    }

    /// 通過・失敗を ScenarioFailureWitnesses に写し、失敗はブレーカに数えるかを返す。鍵(論理名)が無いレーンは常に数える。
    /// 中断で終わった失敗は記録しない(persistStreak と同じ)
    func witnessOutcome(unit: ScenarioUnitKey, worker key: String?, passed: Bool) async -> Bool {
        guard let key, await !stoppedByUser() else { return true }
        // 書き込みも錠の中(錠の外で写しを書くと、後から書いたレーンの古い写しが新しい記録を上書きする)
        return failureWitnesses.withLock { w -> Bool in
            let counts: Bool
            if passed { w.recordPass(unit: unit, worker: key); counts = true }
            else { counts = w.recordFailure(unit: unit, worker: key) }
            if let dir = laneStreakStateDir { w.save(stateDir: dir, scope: project.name) }
            return counts
        }
    }

    /// 遅延参加の OS の供給が全滅したときの中止理由(**唯一の定義**。--debug の逐次経路も同じ文で止める)
    public static func lateJoinAbortReason(platforms: Set<String>) -> String {
        let names = platforms.sorted().map { $0 == "ios" ? "iOS" : $0 == "android" ? "Android" : $0 }
            .joined(separator: "/")
        return "no \(names) device joined the run (every \(names) device dropped out during supply"
            + " — the reason for each is in the run log, on the ❌ lines printed during device supply)"
    }

    /// 持ち越しは前の run からだけ(同じ run で復帰したレーンは `runWorker` が台帳を消して 0 から数え直す)
    static func carriedNote(_ carried: Int) -> String {
        carried > 0 ? " (including \(carried) carried over from earlier runs)" : ""
    }

    /// シナリオ記録(ScenarioRunRecord.worker)と join できる形。論理名が無い経路では nil
    public static func workerID(_ worker: RunWorker) -> String? {
        worker.logicalName.map { "\(worker.platform):\($0)" }
    }

    public init(project: TestProject, workspaceRoot: URL, workers: [RunWorker], settings: ScenarioExecutionSettings,
                reportDir: URL,
                debug: ScenarioDebugOptions? = nil, recorder: RunRecorder? = nil,
                recordingConfig: VideoRecordingConfig? = nil,
                isDeviceFrozen: (@Sendable (String) async -> Bool)? = nil,
                isDeviceUnreachable: (@Sendable (String) async -> Bool)? = nil,
                bridgeLogSize: (@Sendable (RunWorker) -> UInt64?)? = nil,
                runnerProcessAlive: (@Sendable (RunWorker) -> Bool?)? = nil,
                inAppBridgeRecordsGone: (@Sendable (RunWorker) -> Bool?)? = nil,
                probeBridge: (@Sendable (RunWorker) async -> BridgeProbeOutcome)? = nil,
                writeRunLease: (@Sendable (String) -> Void)? = nil,
                removeRunLease: (@Sendable (String) -> Void)? = nil,
                writeRecordingLease: (@Sendable (String) -> Void)? = nil,
                removeRecordingLease: (@Sendable (String) -> Void)? = nil,
                profile: String? = nil,
                writeRunProgress: (@Sendable (RunProgressRecord) -> Void)? = nil,
                removeRunProgress: (@Sendable () -> Void)? = nil,
                supplyProgress: RunSupplyProgress? = nil,
                progressHistory: LPTHistory,
                clearResidualSystemAlert: (@Sendable (RunWorker) async -> String?)?,
                prepareBeforeScenario: (@Sendable (RunWorker) async -> String?)?,
                restoreOrientationAtRunEnd: (@Sendable (RunWorker) async -> String?)? = nil,
                cleanupRetiredWorker: (@Sendable (RunWorker, BridgeProbeOutcome?) async -> Void)? = nil,
                reviveWorker: (@Sendable (RunWorker) async -> RunWorker?)? = nil,
                checkLaneDisplay: LaneDisplayCheck? = nil,
                recoverRendering: RenderingRecovery? = nil,
                unrecoveredDevices: (@Sendable () -> [UnrecoveredDeviceStore.Entry])? = nil,
                excludedBeforeRun: (@Sendable () -> Set<String>)? = nil,
                recheckRunner: RunnerRecheck? = nil,
                lateWorkers: (platforms: Set<String>, provider: @Sendable () async -> [RunWorker])? = nil,
                plannedLanes: [(lane: String, platform: String)] = [],
                plannedTraits: [String: DeviceTraits] = [:],
                installHandler: (@Sendable (RunWorker, String?) async
                                  -> (ok: Bool, message: String))? = nil,
                appBundleIDs: [String: String] = [:],
                appTargets: [String: ResolvedAppTarget] = [:],
                registerChildProcess: (@Sendable (Process) -> @Sendable () -> Void)? = nil,
                laneStreakStateDir: URL? = nil,
                humanOperationsStateDir: URL? = nil) {
        self.workspaceRoot = workspaceRoot
        self.laneStreakStateDir = laneStreakStateDir
        self.failureWitnesses = LockedValue(laneStreakStateDir.map {
            ScenarioFailureWitnesses.load(stateDir: $0, scope: project.name) } ?? ScenarioFailureWitnesses())
        self.humanOperationsStateDir = humanOperationsStateDir
        (self.events, self.continuation) = AsyncStream.makeStream(of: RunEvent.self)
        self.workers = workers
        self.settings = settings
        self.reportDir = reportDir
        self.project = project
        self.debug = debug
        self.recorder = recorder
        self.videoRecording = recordingConfig.map {
            VideoRecordingCoordinator(config: $0, probeHardwareEncoder: { await HardwareEncoderProbe.check() },
                                      liveStreamsActive: { LiveEncodeStreams.anyActive() })
        }
        self.isDeviceFrozen = isDeviceFrozen
        self.isDeviceUnreachable = isDeviceUnreachable
        self.bridgeLogSize = bridgeLogSize
        self.runnerProcessAlive = runnerProcessAlive
        self.inAppBridgeRecordsGone = inAppBridgeRecordsGone
        self.probeBridge = probeBridge
        self.runLeases = RunLeaseLedger(write: writeRunLease, remove: removeRunLease)
        self.recordingLeases = RunLeaseLedger(write: writeRecordingLease, remove: removeRecordingLease)
        self.hasLeaseWriters = writeRunLease != nil || writeRecordingLease != nil
        self.profile = profile
        self.writeRunProgress = writeRunProgress
        self.removeRunProgress = removeRunProgress
        self.supplyProgress = supplyProgress
        self.progressHistory = progressHistory
        self.cleanupRetiredWorker = cleanupRetiredWorker
        self.reviveWorker = reviveWorker
        self.checkLaneDisplay = checkLaneDisplay
        self.recoverRendering = recoverRendering
        self.unrecoveredDevices = unrecoveredDevices
        self.excludedBeforeRun = excludedBeforeRun
        self.clearResidualSystemAlert = clearResidualSystemAlert
        self.prepareBeforeScenario = prepareBeforeScenario
        self.restoreOrientationAtRunEnd = restoreOrientationAtRunEnd
        self.recheckRunner = recheckRunner
        self.lateWorkers = lateWorkers
        self.plannedLanes = plannedLanes
        self.plannedTraits = plannedTraits
        self.installHandler = installHandler
        self.appBundleIDs = appBundleIDs
        self.appTargets = appTargets
        self.registerChildProcess = registerChildProcess
    }

    /// 呼び出し側の SIGINT/SIGTERM ハンドラから呼ぶ。**新しいシナリオの配布を止めるだけ**
    /// (実行中の子プロセスの SIGTERM は呼び出し側が registerChildProcess の登録簿で行う ——
    /// ここでは二重に持たない)。立てた後は run() の通常の完了経路(録画停止・lease 解放・
    /// drain・summary)がそのまま走る
    /// 利用者の中断(SIGINT/SIGTERM)か。遅延参加の中止は配布を止めるだけで、中断のときに省く後始末(片付け・
    /// afterAll・表示の停止の確認・連続失敗の記録)は省かない
    func stoppedByUser() async -> Bool {
        await interruptRequested.isRequested() && lateJoinAbort.withLock { $0 } == nil
    }

    /// beforeRun の書き込みを run メモへ入れる(1台のマシンだけの run。`run` を呼ぶ前に)
    public func seedRunMemo(_ ops: [RunMemoOp]) { deviceSessions.shared.seedRunMemo(ops) }

    /// この run の run メモの今の値(afterRun が読む。`run` が終わった後に)
    public func runMemoSnapshot() -> [String: [String]] { deviceSessions.shared.runMemoSnapshot() }

    public func requestInterrupt() {
        // 待っているロックの要求を失敗にし、以後の新しい要求もすぐ失敗にする(RR-8.5)
        deviceSessions.shared.locks.interrupt()
        Task { await interruptRequested.request() }
        let source = pullInterrupt.withLock { p -> (any ScenarioPullSource)? in
            p.interrupted = true
            return p.source
        }
        source?.stopWaiting()
    }

    func deviceUnreachable(_ serial: String) async -> Bool {
        guard let probe = isDeviceUnreachable else { return false }
        return await probe(serial)
    }

    /// 死活確認系の await に期限を切る。ウェッジしたブリッジは「接続は受けるが応答しない」ため、
    /// BridgeClient の既定タイムアウトに任せると status 確認だけで数分止まり run 全体が凍結する
    /// (実測: ウェッジ機への status で run が 5 分以上アイドル固着)。
    ///
    /// **withTaskGroup は使わない**: 構造化並行はスコープ終端で全子タスクの完了を待つため、
    /// op(URLSession)がキャンセルに即応しないと cancelAll しても遅い方を待ち続けてハングする。
    /// ここは「先に終わった方で即確定・遅い方は待たない」レースにする(継続を一度だけ resume。
    /// 期限側が勝ったら op はキャンセルだけして放置=最終的に URLSession の timeout で自然消滅)。
    func withDeadline<T: Sendable>(
        seconds: Double, _ op: @escaping @Sendable () async throws -> T
    ) async -> T? {
        await DeadlineRace.first(seconds: seconds, op)
    }

    /// /status 1回分(5s 期限)。refused=ポート LISTEN なし(プロセス死亡)、silent=期限内無応答。
    /// probeBridge(注入)があればそちら(inapp-boost モードの suspend 回避で xcuitest 側ポートを叩く)。
    /// 未注入時は worker.driver に対する素朴なプローブ
    func probeBridgeOnce(_ worker: RunWorker) async -> BridgeProbeOutcome {
        if let probeBridge { return await probeBridge(worker) }
        let result = await withDeadline(seconds: 5) { () -> BridgeProbeOutcome in
            do {
                let status = try await worker.driver.status()
                // 到達できても相手が別のデバイスなら「接続不能」と同じ扱い(奪った側は健全に答える)
                if worker.platform == "ios", let port = worker.connection.port,
                   case .mismatch(let detail) = BridgeIdentityCheck.verdict(
                       expected: BridgeIdentityCheck.expected(for: worker.connection, probedPort: port),
                       status: status, remedy: BridgeIdentityCheck.runLaneRemedy) {
                    return .hijacked(detail: detail)
                }
                return .ok
            }
            catch DriverError.bridgeConnectionRefused { return .refused }
            catch { return .silent }
        }
        return result ?? .silent
    }

    /// iOS ワーカーの失敗後チェック。1 周ごとの判定は `BridgeLiveness.decide`(純粋関数)。
    /// 観察窓は 60s —— 失敗直後は AX 飽和で健全ブリッジも数十秒 /status に応答しない
    /// (プレフライト不採用と同じ教訓。短い期限は必ず誤検知する)。
    /// 不達と判定したときの事実(離脱理由に写す)。**戻り値で運ぶ** —— レーンが並行して呼ぶので
    /// オーケストレータのメンバー経由だと別レーンの判定が上書き・消去する
    enum BridgeUnreachableVerdict {
        case identityMismatch(String)
        case unreachable(detail: String?)
    }

    /// nil = 到達できる
    func bridgeUnreachable(_ worker: RunWorker) async -> BridgeUnreachableVerdict? {
        let deadline = Date().addingTimeInterval(BRIDGE_PROBE_OBSERVE_SECONDS)
        var lastSize = bridgeLogSize?(worker)
        let hasLogSignal = lastSize != nil  // in-app 等ホスト側ログが無い場合は窓いっぱい /status のみで判定
        var lastGrowth = Date()
        while true {
            let probe = await probeBridgeOnce(worker)
            if hasLogSignal, let size = bridgeLogSize?(worker) {
                if let prev = lastSize, size > prev { lastGrowth = Date() }
                lastSize = size
            }
            switch BridgeLiveness.decide(
                probe: probe, host: worker.connection.host,
                runnerProcessAlive: runnerProcessAlive?(worker),
                logSilentSeconds: hasLogSignal ? Date().timeIntervalSince(lastGrowth) : nil,
                logSilenceThreshold: BRIDGE_PROBE_LOG_SILENCE_SECONDS,
                inAppBridgeRecordsGone: inAppBridgeRecordsGone?(worker),
                windowExpired: Date() >= deadline) {
            case .reachable:
                return nil
            case .unreachable(let detail):
                if case .hijacked = probe, let detail { return .identityMismatch(detail) }
                return .unreachable(detail: detail)
            case .keepObserving:
                break
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    func deviceFrozen(_ serial: String) async -> Bool {
        guard let probe = isDeviceFrozen else { return false }
        return await probe(serial)
    }

    /// - dispatch: `.shared`(既定。platform 別の共有キュー)/ `.pulled`(キューは空で始まり、空いたワーカーが
    ///   外の配り手から1本ずつもらう。total は配られた本数)/ `.broadcast`(レーン別キュー。
    ///   `fleetest run --broadcast`)。**違うのはキューの切り方と、ワーカーがどのキューを
    ///   取るかだけ** —— スタッガ・CPU 門・復帰・lease・録画・ドレインは同じ経路を通る
    /// - startGate: 親の開始の行を待つ関数(nil = 待たない)。詳細は `awaitStartGate`
    public func run(items: [ScenarioRunItem], defaultPlatform: String,
                    dispatch: ScenarioDispatch = .shared,
                    startGate: (@Sendable () async -> WorkQueueProtocol.StartSignal)? = nil) async -> RunSummary {
        // run 全体のロック(RR-8.5): ソースの走査・待ちの上限(この run の対象の最長の scenarioTimeout)・run ログへの出し口
        let lockLog = continuation; defer { deviceSessions.shared.locks.stop() }
        deviceSessions.shared.locks.configure(project: project, scenarioTimeouts: items.map(\.info.scenarioTimeout),
                                              settingsTimeout: settings.scenarioTimeout) { lockLog.yield(.workerLog(worker: "run", message: $0)) }
        // Vision の特徴量の救済用の補助プロセス(run / api run / リモートのランナー機の run が共有する唯一の入口。
        // デバッグ実行では起こさない)。見本を持たないプロジェクトでは何も起こらない(VisionHelperHost)
        if case .broadcast = dispatch { detachesRendering.withLock { $0 = false } }
        let visionHelper = debug == nil ? VisionHelperHost.acquire(project: project) : nil
        defer { visionHelper?.release() }
        var failed = 0
        var isPulled = false
        /// キューの key(shared = platform / broadcast = レーン key)。ワーカーがどれを取るかは queueKey
        let queues: [String: ScenarioQueue]
        let total: Int
        let queueKey: @Sendable (RunWorker) -> String
        /// ドレイン(残ったまま終わった item)の記録に載せる (platform, worker, 理由)
        let drainInfo: (String, Bool) -> (platform: String, worker: String?, reason: String)
        /// 実際にキューへ乗る(= いつか scenarioStarted される)シナリオの鍵の多重集合。
        /// 残り見積もり(DS-18.4)の未着手初期値。**即スキップ分(担当ワーカーなし)は
        /// 含めない** —— どのレーンにも一生取られないので、含めると見積もりが下がりきらないまま残る
        var runnableScenarios: [RunProgressEstimate.ScenarioKey] = []
        let isSharedDispatch: Bool
        if case .broadcast = dispatch { isSharedDispatch = false } else { isSharedDispatch = true }
        switch dispatch {
        case .shared:
            let grouped = Dictionary(grouping: items) { $0.info.platform ?? defaultPlatform }
            // 遅延参加分の platform も含める(含めないと初期ワーカー不在の platform のシナリオが
            // 供給完了を待たず「担当ワーカーなし」で即失敗する)
            let workerPlatforms = Set(workers.map(\.platform)).union(lateWorkers?.platforms ?? [])

            // 担当ワーカーのない platform のシナリオは即スキップ(失敗扱い)
            for (platform, list) in grouped where !workerPlatforms.contains(platform) {
                for item in list {
                    let reason = "no worker available (platform: \(platform))"
                    continuation.yield(.flowSkipped(worker: nil, flowURL: item.url, reason: reason))
                    recorder?.recordSkipped(unit: item.unitKey, title: item.info.title,
                                            platform: platform, worker: nil, reason: reason)
                }
                failed += list.count
            }
            let runnable = grouped.filter { workerPlatforms.contains($0.key) }
            queues = runnable.mapValues { ScenarioQueue($0) }
            total = items.count
            queueKey = { $0.platform }
            drainInfo = { platform, _ in (platform, nil, "no usable workers") }
            runnableScenarios = runnable.flatMap { platform, list in
                list.map { RunProgressEstimate.ScenarioKey(scenarioID: $0.info.id, variant: $0.variant, platform: platform) }
            }
        case .pulled(let source):
            isPulled = true
            let alreadyInterrupted = pullInterrupt.withLock { p -> Bool in
                p.source = source
                return p.interrupted
            }
            if alreadyInterrupted { source.stopWaiting() }
            let grouped = Dictionary(grouping: items) { $0.info.platform ?? defaultPlatform }
            let workerPlatforms = Set(workers.map(\.platform)).union(lateWorkers?.platforms ?? [])
            // shared と違い、担当ワーカーのない platform のシナリオを失敗にしない —— 配られていない
            // シナリオはこの子のものではない(他のマシンが回す)。配り手はその platform を聞かれない
            queues = grouped.filter { workerPlatforms.contains($0.key) }.reduce(into: [:]) { result, entry in
                var catalog: [ScenarioUnitKey: [ScenarioRunItem]] = [:]
                for item in entry.value { catalog[item.unitKey, default: []].append(item) }
                result[entry.key] = ScenarioQueue(pulled: ScenarioQueue.PullState(
                    source: source, platform: entry.key, catalog: LockedValue(catalog),
                    onHandOut: { [weak self] _ in
                        self?.handedOut.withLock { $0 += 1 }
                        await self?.progressState?.growTotal()
                    },
                    onUnknownID: { [weak self] unit in
                        self?.continuation.yield(.workerLog(
                            worker: "run", message: "work queue handed out an unknown scenario id: \(unit)"))
                    }))
            }
            total = 0
            queueKey = { $0.platform }
            drainInfo = { platform, _ in (platform, nil, "no usable workers") }
            // 残り見積もりは出さない(自分の持ち分が分からない。`RunProgressState.omitsEta`)
        case .broadcast(let lanes):
            let plan = BroadcastPlan.make(items: items, lanes: lanes)
            for item in plan.unassigned {
                let platform = item.info.platform ?? defaultPlatform
                let reason = "no device available (platform: \(platform))"
                continuation.yield(.flowSkipped(worker: nil, flowURL: item.url, reason: reason))
                recorder?.recordSkipped(unit: item.unitKey, title: item.info.title,
                                        platform: platform, worker: nil, reason: reason)
                failed += 1
            }
            queues = plan.queues.mapValues { ScenarioQueue($0) }
            total = plan.total
            queueKey = { BroadcastPlan.laneKey(of: $0) }
            let lanePlatform = Dictionary(lanes.map { ($0.key, $0.platform) },
                                          uniquingKeysWith: { first, _ in first })
            drainInfo = { key, joined in
                let platform = lanePlatform[key] ?? "?"
                // デバイスごとの事実だけ言う(never joined = 供給・triage で落ちて1度も参加しなかった /
                // joined = 参加したが離脱し、復帰できないまま自分のぶんが残った)
                return (platform, "\(platform):\(key)",
                        joined ? "device \(key) dropped out and could not be revived"
                               : "device \(key) never joined the run")
            }
            // broadcast は1レーン1キュー = plan.queues のまま(shared と違い platform で
            // まとめ直さない)。cross-platform 項目(item.info.platform == nil)は各対象レーンの
            // platform で複数回計上される —— 実際に各レーンで1回ずつ走るジョブなので正しい
            runnableScenarios = plan.queues.flatMap { key, list in
                list.map { RunProgressEstimate.ScenarioKey(
                    scenarioID: $0.info.id, variant: $0.variant, platform: lanePlatform[key] ?? defaultPlatform) }
            }
        }
        /// broadcast のドレイン文言用(参加したレーンの key)。shared では使わない
        let joinedKeys = JoinedLaneKeys()

        // run 進捗の記帳(DS-18)。**total はここで確定した値のまま動かさない**
        // (再キュー・失敗で変えない。RunProgressRecord.total の宣言参照)
        if writeRunProgress != nil || removeRunProgress != nil {
            // 残り見積もり(DS-18.4)。記録は LPTOrdering.apply と共有するが **machine 優先はしない**
            // (preferringMachine 無し。手元の run の見積もりに他機の実績を混ぜるかは別の設計判断)
            // pulled でも読む: レーンの expectedSeconds(DR-21)がこの表を引く
            let durations = LPTScheduler.durations(from: progressHistory.records())
            let estimateTable = RunProgressEstimate.estimateTable(
                durations: durations, scenarios: runnableScenarios)

            progressState = RunProgressState(
                pid: ProcessInfo.processInfo.processIdentifier,
                runID: recorder?.runID, runGroup: recorder?.runGroup,
                issuer: LocalConfig.resolveIssuerId(), project: project.name, profile: profile,
                startedAt: Date(), total: total,
                estimates: estimateTable, pendingScenarios: runnableScenarios, omitsEta: isPulled,
                supply: supplyProgress, write: writeRunProgress, remove: removeRunProgress)
        }

        continuation.yield(.runStarted(total: total, workerLabels: workers.map(\.label)))
        // ジョブの行へ全体の本数(claim したプロセスだけが書く。pulled の total は「配られた本数」で全体ではないので書かない)
        if !isPulled { JobMembership.noteScenarioTotal(total) }

        // run-lease/recording-lease ハートビート: mtime を stalenessSeconds(15s)以内に保つため
        // 5s 毎に再書き込み。録画は videoRecording?.start(_:) が成功した時だけ recordingLeases に
        // 積まれる(record:false の run では何も積まれず書き込みも起きない)。
        // **打ち直しは RunLeaseLedger の中で行う**(外でキー一覧を取ってから書くと release と競合する)
        let heartbeat: Task<Void, Never>? = hasLeaseWriters
            ? Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    await self.runLeases.heartbeat()
                    await self.recordingLeases.heartbeat()
                }
            } : nil

        await awaitStartGate(startGate)

        stall.progress()
        let stallWatch = Task { [stall = self.stall, continuation = self.continuation, queues] in
            while !Task.isCancelled {
                try? await Task.sleep(for: RunStallWatch.pollInterval)
                guard !Task.isCancelled else { return }
                var waits: [String: String] = [:]
                for queue in queues.values { waits.merge(await queue.waitDescriptions()) { $1 } }
                if let line = stall.reportIfDue(queueWaits: waits) {
                    continuation.yield(.workerLog(worker: "run", message: line))
                }
            }
        }

        failed += await withTaskGroup(of: Int.self, returning: Int.self) { group in
            // **ワーカーは一斉に起こさない**。各シナリオは `condition { launchApp() }`
            // から始まるので、N 本のワーカーを同時に積むと**最初の launch が N 本同時**に走る。
            // ブリッジ供給側は「in-app の新規起動は同時2台」に絞ってあるのに、その数秒後の
            // 本番の launch は無制限、という非対称だった(実測: 供給は 2 台ずつ進んでいたのに
            // 直後に 9/10 台が画面凍結)。**定常のレーン数は変えない**ので、遅くなるのは
            // 立ち上がりだけ(**先頭 2 本は同時**・3 本目から間隔と CPU の門を通る)。
            // 判定は WorkerStartGate に置いてある(間隔だけでは「本当に空いたか」を見ていないため、
            // **直近の CPU 使用率が上限未満**であることも要求する)。
            // ここで await しても**既に積んだ子タスクは止まらない**(下の遅延参加のコメントと同じ)
            let cpuSampler = CPUSampler(logFailure: { _ in })
            // CPUSampler は**初回だけ必ず nil**(前回サンプルが無く差分が取れない)。ここで
            // 1回捨てておくと、3本目が門に来た時点で既に有効な値が返る
            _ = cpuSampler.sample()
            let startGate = WorkerStartGate(
                sampleCPU: { cpuSampler.sample() },
                sleep: { try? await Task.sleep(for: .seconds($0)) })
            func admit(_ worker: RunWorker, _ queue: ScenarioQueue) async {
                let worker = Self.carryingPlannedTraits(worker, planned: plannedTraits)  // 性質の無い台へ一覧の後に読んだ性質を当てる
                // 実効モードを run.json へ(初期も遅延参加もここを通る = 参加したデバイスだけが載る)
                if let record = worker.modeRecord { recorder?.recordWorkerMode(record) }
                await startGate.waitForTurn(log: { [continuation] message in
                    continuation.yield(.workerLog(worker: worker.label, message: message))
                })
                await testingSlots.open()
                await queue.laneJoined(ScenarioQueue.lane(of: worker), kind: worker.deviceKind, traits: worker.effectiveTraits)
                stall.setLane(ScenarioQueue.lane(of: worker), .waitingForNext)
                group.addTask {
                    let failed = await self.superviseWorker(worker, queue: queue)
                    self.stall.setLane(ScenarioQueue.lane(of: worker), .ended)
                    // 束ねたクラスの残りは別のレーンへ移さず実行しなかった赤にする(中断のときはドレインが記録する)
                    let orphans = await queue.laneEnded(ScenarioQueue.lane(of: worker), orphaning: await !self.stoppedByUser())
                    return failed + self.recordNotRun(orphans, worker: worker) {
                        ClassPlacementRules.orphanReason(
                            placement: $0.info.placement ?? .singleDevice,
                            className: ClassPlacementRules.className(of: $0.info.id),
                            lane: worker.logicalName ?? worker.label)
                    }
                }
            }
            // 参加待ちの枠(下の admit ループ・遅延参加を抜けたら閉じる)
            await testingSlots.open()
            // キューが無いワーカー(shared: その platform のシナリオが無い / broadcast: レーンの
            // ぶんが 0 本、または計画に無いデバイス)は参加させない
            // 供給が済んだ OS(遅延参加でない)で、宣言されたのに参加しない台は、最初のワーカーを走らせる前に落ちた台として記帳する
            // (走らせてからだと、最初の対象外の判定に間に合わず「全部試した」と読まれて緑で確定する)
            await Self.registerNeverJoined(planned: plannedLanes.filter { !(lateWorkers?.platforms.contains($0.platform) ?? false) },
                                           joinedLanes: Set(workers.map { ScenarioQueue.lane(of: $0) }), queues: queues, isShared: isSharedDispatch, traits: plannedTraits)
            for worker in workers {
                guard let queue = queues[queueKey(worker)] else { continue }
                await joinedKeys.insert(queueKey(worker))
                await admit(worker, queue)
            }
            // 遅延参加(iOS ブリッジ供給待ち)。この await の間も上で積んだ初期ワーカーの子タスクは
            // 並行実行される(group スコープ内の await は子を止めない)ため、Android は先に走り出す。
            // **中断が来たら供給を待たない** —— 供給(シミュレータの起動・ブリッジのビルド)は数分かかりうり、
            // 待つと Ctrl-C が効かず、2回目の Ctrl-C が後始末を飛ばして即終了する。供給は背後で最後まで
            // 走る(取り消す口が無い)が、そのデバイスにはシナリオを配らない(キュー残りは中断として記録される)
            if let late = lateWorkers {
                stall.setPhase(.lateJoin)
                let joiners = await awaitUnlessInterrupted(
                    late.provider, interrupted: interruptRequested, fallback: [])
                // **1台も合流しなかった = その OS の供給が全滅 → 異常として配布を止める**(ユーザー決定)。
                // 走っているシナリオは最後まで走らせ(殺すとその結果まで失う)、残りは中止理由つきで記録する。
                // 止めるのはその OS のシナリオが待っているときだけ(待っていなければ全滅しても run の結果に関係しない)。
                // 中断で待つのをやめた場合(fallback の [])は中断として扱う
                if joiners.isEmpty, await !interruptRequested.isRequested() {
                    var pending = false
                    for (key, queue) in queues where late.platforms.contains(drainInfo(key, false).platform) {
                        if await queue.hasItems() { pending = true; break }
                    }
                    if pending {
                        lateJoinAbort.withLock { $0 = Self.lateJoinAbortReason(platforms: late.platforms) }
                        await interruptRequested.request()
                    }
                }
                // 供給が終わっても合流しなかった台(供給失敗・凍結 triage で除外など)。合流するワーカーを走らせる前に記帳する
                await Self.registerNeverJoined(planned: plannedLanes.filter { late.platforms.contains($0.platform) },
                                               joinedLanes: Set(joiners.map { ScenarioQueue.lane(of: $0) }), queues: queues, isShared: isSharedDispatch, traits: plannedTraits)
                stall.setPhase(.lanes)
                for worker in joiners {
                    guard let queue = queues[queueKey(worker)] else { continue }
                    await joinedKeys.insert(queueKey(worker))
                    await admit(worker, queue)
                }
            }
            await closeTestingSlot()
            var failedAcrossWorkers = 0
            for await workerFailed in group { failedAcrossWorkers += workerFailed }
            return failedAcrossWorkers
        }

        // **全デバイスの仕事が終わってから** afterAll を run × クラスで1回(RunSharedSession の申告順)。
        // 走らせる先はそのクラスのシナリオが走った OS で、仕事を最後まで終えたデバイスのうち最初のもの。
        // そのデバイスの lease は runWorker が外し済みなので、走らせる間だけ取り直す(モニターを割り込ませない)
        // 遅延参加の中止は利用者の中断ではない(走り終えたレーンの afterAll は撃つ)
        let abortReason = lateJoinAbort.withLock { $0 }
        let startCancelReason = startCancelled.value
        let cancelledBeforeStart = startCancelReason != nil
        if await !stoppedByUser(), !cancelledBeforeStart {
            stall.setPhase(.afterAll)
            let lanes = finishedLanes.withLock { $0 }
            // 選んだデバイスの名前(runAfterAlls はクラスごとに target を1回ずつ申告順に呼び、結果も同じ順で返す)
            let chosenLabels = LockedValue<[String]>([])
            // 宛先はクラスの条件に合う台(DR-237)。合う台が無かった理由はクラスごとに控え、走らせなかった行に載せる
            let classRequirements = Dictionary(grouping: items) { ClassPlacementRules.className(of: $0.info.id) }
                .mapValues { DeviceRequirementGate.classLevel(of: $0.map(\.info.deviceRequirements)) }
            let afterAllGaps = LockedValue<[String: String]>([:])
            let outcomes = await ScenarioHost.runAfterAlls(
                project: project, workspaceRoot: workspaceRoot, shared: deviceSessions.shared,
                target: { [appTargets, appBundleIDs] className, platforms in
                    let choice = DeviceRequirementGate.chooseAfterAllLane(
                        requirements: classRequirements[className] ?? DeviceRequirementSet(), platforms: platforms,
                        lanes: lanes.map { (id: $0.label, platform: $0.platform, traits: $0.traits) })
                    guard case .lane(let index) = choice else {
                        if case .none(let reason?) = choice { afterAllGaps.withLock { $0[className] = reason } }
                        chosenLabels.withLock { $0.append("run") }
                        return nil
                    }
                    let lane = lanes[index]
                    chosenLabels.withLock { $0.append(lane.label) }
                    return ScenarioHost.LifecycleTarget(
                        connection: lane.connection,
                        appPath: appTargets[lane.platform]?.packagePath(physical: lane.connection.physical),
                        appName: appTargets[lane.platform]?.appName,
                        appBundleID: appBundleIDs[lane.platform])
                },
                noTargetReason: { className, _ in afterAllGaps.withLock { $0[className] } },
                settings: settings, reportDir: reportDir.path, dryRun: false,
                registerChildProcess: registerChildProcess,
                acquire: { [runLeases] connection in
                    guard let key = connection.serial ?? connection.udid else { return }
                    await runLeases.acquire(key)
                },
                release: { [runLeases] connection in
                    guard let key = connection.serial ?? connection.udid else { return }
                    await runLeases.release(key)
                })
            let labels = chosenLabels.withLock { $0 }
            for (index, outcome) in outcomes.enumerated() {
                let label = index < labels.count ? labels[index] : "run"
                continuation.yield(.workerLog(worker: label, message: ScenarioHost.describe(outcome)))
            }
        }

        heartbeat?.cancel()
        // 外し忘れた lease がないよう最終掃除(通常は runWorker / superviseWorker が既に外している)
        await runLeases.releaseAll()
        await recordingLeases.releaseAll()
        // 全ワーカー終了後に 1 回だけ index.json を書く(拡張側との契約。RecordingIndexIO 参照)
        let progressDuringClips = progressState
        stall.setPhase(.recording)
        await videoRecording?.finish { done, total in
            await progressDuringClips?.videoClipsProgress(done: done, total: total)
        }
        stallWatch.cancel()

        // ワーカー全滅(broadcast: そのレーンのデバイスが不在・復帰不能)でキューに残ったシナリオは失敗扱い。
        // 中断による drain は「ワーカーが使えない」ではなく事実が違うので理由を差し替える
        // (results insights が誤って「デバイス側の問題」と読まないように)
        let joined = await joinedKeys.snapshot()
        let interrupted = await stoppedByUser()
        for (key, queue) in queues {
            var drain = drainInfo(key, joined.contains(key))
            if let abortReason {
                drain.reason = abortReason
            } else if interrupted {
                drain.reason = RunRecorder.interruptedBeforeStartReason
            }
            while let item = await queue.nextLocal() {
                if cancelledBeforeStart { continue }
                // 台の条件に合う台が無いまま残った item は、読めなかった台の有無で失敗 / 対象外に確定する(DR-237)
                if abortReason == nil, !interrupted,
                   let counted = await concludeDeviceRequirementGap(item, queue: queue, platform: drain.platform,
                                                                    worker: drain.worker, perDevice: !isSharedDispatch) {
                    failed += counted
                    continue
                }
                // 対象外で戻されたまま試していない台が居なくなった item は、その事実を理由にする(DR-214)
                let reason = (abortReason == nil && !interrupted)
                    ? await queue.declaredReason(for: item).map(NotApplicableHandoff.notRunReason(declared:)) ?? drain.reason
                    : drain.reason
                continuation.yield(.flowSkipped(worker: nil, flowURL: item.url, reason: reason))
                recorder?.recordSkipped(unit: item.unitKey, title: item.info.title,
                                        platform: drain.platform, worker: drain.worker,
                                        reason: reason,
                                        kind: interrupted ? .interrupted : .noWorker)
                failed += 1
            }
        }

        announceNoMatchingDevice()
        await progressState?.finish()
        let unrecovered = unrecoveredDevices?() ?? []
        let used = usedDeviceKeys.withLock { $0 }
        if let notice = UnrecoveredDeviceStore.closingNotice(
            unrecovered, used: used, excludedBeforeRun: excludedBeforeRun?() ?? []) {
            continuation.yield(.workerLog(worker: "run", message: notice))
        }

        let retrySnapshot = await retries.snapshot()
        let skippedTotal = await runSkipped.snapshot() + deviceGapSkipped.value
        // 開始前の取りやめは数えた分だけが母数(流していない分を total に残すと passed = total - failed - skipped に入る)
        let summaryTotal = cancelledBeforeStart ? failed + skippedTotal : (isPulled ? handedOut.value : total)
        let summary = RunSummary(total: summaryTotal, failed: failed, skipped: skippedTotal,
                                 degradedWorkers: await degraded.snapshot(),
                                 freezeRetries: retrySnapshot.all,
                                 requeuedRetries: retrySnapshot.requeued,
                                 retryLimitReached: retrySnapshot.limit,
                                 fmUnavailableScenarios: await fmUnavailable.snapshot(),
                                 workerAnomalies: await anomalies.snapshot(),
                                 interrupted: interrupted,
                                 abortReason: abortReason,
                                 startCancelled: startCancelReason)
        if !isPulled { JobMembership.noteScenariosDone(summary.passed + summary.failed + summary.skipped) }
        continuation.yield(.runFinished(passed: summary.passed, failed: summary.failed,
                                        skipped: summary.skipped))
        continuation.finish()
        return summary
    }

    /// 台の性質を持たずに合流した台(一覧の前の供給は宣言の文字列が無いと観測しない)へ、一覧の後に観測した性質を載せる。**引き継ぎはここだけ**
    /// (レーンの登録・配る判定・復帰の引き継ぎが同じ `deviceTraits` を読む)。鍵はレーン名(= プロファイルの台の名前)。観測が無ければそのまま
    static func carryingPlannedTraits(_ worker: RunWorker, planned: [String: DeviceTraits]) -> RunWorker {
        guard worker.deviceTraits == nil, let traits = planned[ScenarioQueue.lane(of: worker)] else { return worker }
        return worker.with(deviceTraits: traits)
    }

    /// 宣言されたのに合流しなかった台を、その OS のキューへ「落ちた台」として記帳する(DR-214)。
    /// shared / pulled のキューは OS ごと(キー = platform)。broadcast は1レーン1キューで回し直しが無いので記帳しない
    static func registerNeverJoined(planned: [(lane: String, platform: String)], joinedLanes: Set<String>,
                                    queues: [String: ScenarioQueue], isShared: Bool,
                                    traits: [String: DeviceTraits] = [:]) async {
        guard isShared else { return }
        for entry in planned where !joinedLanes.contains(entry.lane) {
            await queues[entry.platform]?.laneNeverJoined(entry.lane, traits: traits[entry.lane])
        }
    }

}
