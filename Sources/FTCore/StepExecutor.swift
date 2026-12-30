// StepExecutor.swift
// 単一 FlowStep の決定的実行エンジン(Swift DSL のコマンドは全てここを通る)。
// 実証済みのセマンティクス:
// - ロケータ解決失敗は指数バックオフ(100→200→400ms、計3回)で再試行してから指紋照合へ
//   (UI 遷移直後対策。指紋照合までの総待機は計700ms)。step.timeout 指定時はアクションも
//   その秒数を予算にリトライ(0 = リトライなし。省略時(nil)は3回固定)
// - 在ることの確認では type+index のみのフォールバックを使わない(別画面要素への誤った緑防止。`FlowStep.skipsTypeOnlyAlternatives`)。
//   ただしスコープ付き(`#list >> .Cell[2]`)は容器に錨があるので除外しない(FlowLocator.isWeakForAssert)
// - **要素未発見で失敗しない唯一のアクションは `select`**(空要素を返す契約。DSL の
//   `FTElement.isEmpty` が真になる)。自己修復の対象にもしない。他は全て失敗=シナリオ中断
// - 操作後の整定待ちはドライバ側に委譲(Android: ブリッジの a11y 静穏検知 / iOS: XCUITest の
//   暗黙 quiescence)。
//   exists/valueEquals/textEquals はタイムアウトまでポーリング(間隔は PollBackoff の
//   指数バックオフ = 100→200→400→800→1000ms 以降頭打ち)

import Foundation

public final class StepExecutor {
    public let driver: AppDriver
    /// ハイブリッド用: primary(driver=in-app)で要素が解決できないとき、この driver の snapshot でも
    /// 解決を試す(アプリ上に載ったシステム UI=別プロセスのダイアログ等を XCUITest で拾う)。
    /// 解決に使った driver でそのまま act するので ref 名前空間の混同はない。
    public let fallbackDriver: AppDriver?
    /// 主ドライバの絵にキーボード・システムアラートが写らない(inapp-boost モードの in-app ブリッジ)。画像判定の絵の撮り分け
    /// (`JudgmentCapture` / `judgmentScreenshot`)に使う。立てるのは ScenarioRunnerMain の inapp-boost モードだけ
    /// (xcuitest 単独の fallbackDriver は主と同じランナー = 同じ絵なので立てない)
    public let primaryCaptureOmitsSystemUI: Bool
    /// このフェーズで SpringBoard に聞いた「アラートが前面にあるか」。nil = まだ聞いていない
    /// (`armUnregisteredSystemAlertProbe` が戻す)。画像判定の絵を XCUITest で撮るかを決める
    var judgmentAlertCovering: Bool?
    /// このシナリオ(= この実行器)で向きを変える操作(rotateTo・開閉)を撃ったか(`landscapeWithoutRotate` の判定)
    var rotatedThisScenario = false
    /// 直前の rotateTo が返った時刻と向き。次のステップの開始で足跡 `after-rotate` に使って捨てる(`recordElapsedSinceRotate`)
    var lastRotateTo: (at: ContinuousClock.Instant, orientation: String)?
    /// 直前の rotateTo の向きと回す前の木。回した後も配置が前の向きのままか(`OrientationCheck.layoutNotRedone`)の基準
    var rotationBaseline: (orientation: FTOrientation, before: SnapshotResponse)?
    /// 開閉(fold / unfold / hinge)も向きを変える(開いた Duo の内側の画面は横長)。数えないと、シナリオ自身の `unfold()` の後の
    /// 失敗に「回転はシナリオの外から来た」と事実と違う注記を付けた(25〜26周目 duo F1: 2/2・2/2)
    public func noteDeviceReoriented() { rotatedThisScenario = true }
    /// false = 向きの出どころを「このシナリオ」で語らない(MCP の呼び出しにはシナリオが無い)。`noteLandscapeWithoutRotate` が見る
    public var notesLandscapeWithoutRotate = true
    /// 登録の無いシステムアラートへの対処の言い方(シナリオを書いていない ft_batch は自分の手段で言う)
    public var unregisteredAlertGuidance = SystemUIGate.AlertGuidance.scenario
    /// このステップで、ブリッジが届けずに断った手を引き直した事実(`executeActionRetryingUndelivered` が立てる・ステップの開始で消す)。
    /// 注記のコード(結果 JSON)とは別に、手ごとの行を返す呼び手(ft_batch)が読む
    public internal(set) var undeliveredRetryThisStep: UndeliveredRetry?
    /// false = iOS の探索の失敗文でアプリ自身のアラートを名指さない(MCP の ft_scroll_to はアラートの名指しと閉じ方を自分で前置する = 二重になる)
    public var namesInAppAlertInSearchFailure = true
    /// 可視性検証の失敗文の事実(`undrawnScreenFact`)に渡すキーボードの枠。occlusionFlip の入口で判定に使う木から立てる
    /// (キーボードに覆われた文字の要素を「描かれていない」の母数に入れない)
    var guardKeyboardFrame: FTRect?
    /// 失敗時の向きの照会を済ませたか(1シナリオ1回 = 失敗はシナリオを打ち切るので実質1回)
    var landscapeCheckedOnFailure = false
    /// システム許可アラートの登録台帳(DSL の `iosAlertHandler` が登録する)。
    /// 空 = 監視しない。**fallbackDriver がある(inapp-boost モード)ときだけ効く**。
    /// 登録の形・発火で外れる規則は `SystemAlertRule` / `SystemAlertWatchlist` の doc
    public var systemAlertWatchlist = SystemAlertWatchlist()
    /// 現在のシナリオが動かしているアプリの表示名(`FTDriveCore.appDisplayName` から同期)。
    /// nil = 分からない。**未登録アラートの題名にこの名前が無いとき**、そのアラートが
    /// 「前のシナリオ/run の残り」かもしれないという判断材料になる(SystemUIGate.mayBeLeftover)
    public var expectedAppDisplayName: String?
    /// **登録の無い**システムアラートを1回だけ確かめる契機。FTRuntime が launch 系の直後と CAE の各フェーズの
    /// 先頭で立て(`armUnregisteredSystemAlertProbe`)、次の触る操作が消費する。登録がある間は
    /// SystemUIGate(毎ステップ)が担うのでこちらは見ない
    public var systemAlertProbePending = false
    /// このステップで「登録の無いアラートが前面にあった」事実(StepOutcome の注記に合流)
    var systemAlertAdvisoryThisStep: String?

    /// [occlusion-guard] launch 直後だけ開く一度きりの門。launch storyboard(一様色の未描画画面)を
    /// 誤って occlusion の誤った緑反転と扱わないため。noteAppLaunched() と同じ launch 系サイトで
    /// arm する。**systemAlertProbePending と相乗りさせない** —— 消費するタイミングが違う
    /// (あちらは「次の触る操作」、こちらは occlusionFlip で最初に FM の可視性判定が返った瞬間。
    /// 可視でも消費する = 描画が済んでいれば猶予は要らない。StepExecutor+Assert.swift の occlusionFlip 参照)
    public var firstFrameGatePending = false
    /// [occlusion-guard] 直近で firstFrameGatePending を消費した際、crop が全画素同一
    /// (RegionInk.luminanceStdDev == 0)だったか。execute(_:) の入口で毎ステップ false に戻す
    /// (前のステップの観測を持ち越さない)。executeAssertExists/executeAssertTextComparison の
    /// deadline 延長判断に使う
    var firstFrameBlankObserved = false

    /// 次の触る操作で1回だけ SpringBoard に聞く契機を立てる。呼ぶのは FTRuntime の2箇所:
    /// launch 系コマンドの直後(performCustom)と **CAE の各フェーズ(condition / action /
    /// expectation)の先頭**。OS のアラートは起動直後だけでなくオンボーディングの途中
    /// (アプリ内の事前説明を閉じた直後の通知許可・ATT)でも出るので、フェーズ単位で
    /// 1回だけ見る(シーンあたり高々3往復 ≈ 0.2s。毎ステップの往復は登録がある間だけ)
    public func armUnregisteredSystemAlertProbe() {
        systemAlertProbePending = true
        judgmentAlertCovering = nil
    }
    /// launch 系の直後に呼ぶ。システムアラートの確認に加え、**firstFrameGatePending もここで arm する**
    /// (CAE フェーズ先頭の armUnregisteredSystemAlertProbe には乗せない ——
    /// launch storyboard の猶予は launch 系コマンド直後だけに絞る)
    /// 直近に launchApp / restartApp で起こしたアプリ(DSL が `noteAppLaunched(bundleID:)` で運ぶ)。scrollToBottom/Top が
    /// **始める前に前面を離れていた**形(始点の木がランチャー)を拾う基準: Android の木のセッションは前面と一緒に替わるので、
    /// 始点の木からは対象のアプリが分からない。nil = 起こしていない・home / アプリ切替 / 終了の後(意図して別の面に居るかもしれない)
    public var launchedBundleID: String? {
        didSet { if let launchedBundleID { lastLaunchedAppBundleID = launchedBundleID; terminateTargetBundleID = launchedBundleID } }
    }
    /// 直近に launch 系で起こしたアプリ。**home / アプリ切替では消さない**(`launchedBundleID` と違う)——
    /// 背面に回ったアプリへの不達の帰属(`attributingBackgroundedApp`)は、まさに home の後に要る
    public internal(set) var lastLaunchedAppBundleID: String?
    /// DSL の `terminateApp()` が止めるアプリ(Android はこの名前で止める)。`lastLaunchedAppBundleID` と違い、openURL で対象アプリへ
    /// 入ると替わる。nil = 何も起こしていない = 対象アプリ
    public internal(set) var terminateTargetBundleID: String?
    /// `appSwitcher()` を撃ってから、スイッチャーが閉じたと確かめるまで true(DSL が `noteAppSwitcher(opened:)` で運ぶ)。
    /// 立っている間だけステップの前にスイッチャーの覆いを照会する(`appSwitcherRefusal`)
    var appSwitcherMayCover = false

    /// DSL の appSwitcher() の後に true、前面を替えるコマンド(launch 系・tapAppIcon・home・終了)の後に false
    public func noteAppSwitcher(opened: Bool) { appSwitcherMayCover = opened }
    /// アプリが前面を離れたかもしれない(home / appSwitcher / tapAppIcon / openURL の後)。立っている間だけ、ステップの前に
    /// XCUITest へ前面かを聞く(`backgroundedAppRefusal`)。前面と答えたら落とす。launch 系で落とす
    var appMayHaveLeft = false
    /// true の間は、次にアプリへ触れる前に対象アプリが前面かを1回だけ聞く(`unlaunchedAppRefusal`)。
    /// 通常のシナリオの子だけが立てる(afterAll・tearDownDevice の子はアプリを起こさずに走る)
    public var checksForegroundBeforeFirstContact = false
    /// 上の門が断った = in-app は停止中の背面のアプリ(失敗の証跡で読みに行かない)
    var refusedUnlaunchedApp = false
    /// シナリオが自分で画面を選んだ(起動・ホーム・別のアプリ・URL・停止)。以後は聞かない
    public func noteScenarioChoseScreen() { checksForegroundBeforeFirstContact = false }
    /// 起こしたアプリのプロセスが生きているか(iOS Simulator だけ注入 = launchctl。nil = 答えられない)。`backgroundedAppRefusal` が
    /// 前面に無いアプリを「背面」と言う前に、落ちたアプリと分けるのに使う。**`appProcessRunning`(Android の木の持ち主の判定)とは別**
    public var appAliveProbe: (@Sendable (String) async -> Bool?)?
    /// 開閉の読み(iOS Simulator だけ DSL が注入 = devicectl。iOS のドライバはどの包みも開閉を読めない)。nil ならドライバに聞く(Android)
    public var foldObserver: (@Sendable () async -> FoldObservation?)?
    /// 対象 Simulator の起動状態の読み(iOS Simulator だけ DSL が注入 = `simctl list devices -j`)。接続拒否・到達不能の失敗文の
    /// 先頭に「起動していない」事実を足すためだけに使う(`driverFailureText`。失敗の経路だけで1回読む)。nil = 読まない
    public var simulatorStateReader: (@Sendable () async -> SimulatorBootState.Reading?)?
    func observeFold() async -> FoldObservation? {
        if let foldObserver { return await foldObserver() }
        return await (fallbackDriver ?? driver).foldObservation()
    }
    public func noteAppMayHaveLeft(_ value: Bool) {
        appMayHaveLeft = value
        if !value { openedURLMayStillBeLeaving = false }
    }
    /// openURL を配送した後に立てる(DSL の openURL)。立っている間、門は XCUITest が「前面」と答えても in-app が inactive なら
    /// 背面へ移るのをステップの待ちの上限まで待つ: 別のアプリが立ち上がる途中の対象アプリは inactive のまま前面と答え、
    /// in-app の tap がそのまま届いて押されていた(陽性対照 92 の S0070)。測定: 設定アプリが止まっていると openurl の後
    /// 静かな Simulator で 3.6〜4.2 秒・8台同時で 5.9〜6.7 秒 inactive のまま(InAppDriver の待ちの上限 2 秒を越える)
    public func noteOpenedURL() { openedURLMayStillBeLeaving = true }
    var openedURLMayStillBeLeaving = false
    /// 実行プロファイルのアプリ(DSL が init で入れる)。撃つ前の門は「これか、最後に起こしたアプリのどちらかが前面」で通す
    /// (`launchApp("com.android.settings")` → `back()` で対象アプリへ戻った後の否定を、設定が前面に無いと断っていた = 25周目
    /// amax F2。最後に起こしたアプリだけに替えると、別のアプリを意図して操作するシナリオを断る)
    public var appUnderTestBundleID: String?

    /// 起こしたアプリのプロセスが居るか(Android のみ注入。nil = 聞けない = 断らない)。`AppProcessGone` が木の持ち主が違うときだけ呼ぶ。
    /// 注入元: DSL = ScenarioRunnerMain(FTRuntime 経由)/ MCP = ft_batch・ft_scroll_to の executor
    public var appProcessRunning: (@Sendable (String) async -> Bool?)?
    /// 失敗時に「アプリより手前の窓」の表示行を引く(Android のみ注入。`FTDSL.FTRuntime.foregroundOverlays` と同じ注入元・同じ引数 =
    /// 最後に起こしたアプリ)。**対象アプリ自身のダイアログの窓は `OwnDialogWindows.marker` で終わる行**(`AndroidForegroundWindows.ownDialogs`。
    /// 文言の一致は `OwnDialogWindowMarkerPinTests` が固定)。nil = 引けない(従来の文)
    public var foregroundWindowLines: (@Sendable (_ lastLaunchedApp: String?) -> [String])?
    /// 探索の入口の関所(`ownDialogSearchGate`)だけが引く窓の行(MCP が注入する。協調プールの外で呼ぶ = `ownWindowLinesOffPool`)
    public var dialogSearchGateWindowLines: (@Sendable (_ lastLaunchedApp: String?) -> [String])?
    /// このステップが解決に読んだ木(`freshSnapshot` / `assertionSnapshot` が最後に読んだもの)とその持ち主。execute の入口で戻す
    var lastTreeThisStep: SnapshotResponse?
    /// 対象を持たない操作(ジェスチャ・flick・swipe・pressEnter)が撃つ前に読んだ木。`lastTreeThisStep` を使う判定へは混ぜない
    var treeBeforeSendThisStep: SnapshotResponse?
    var lastTreeOwnerThisStep: String? {
        lastTreeThisStep?.sessionBundleID
    }

    public func noteAppLaunched(bundleID: String? = nil) {
        if let bundleID {
            launchedBundleID = bundleID
            noteAppInFront(bundleID: bundleID)
        }
        urlSentWithoutPackage = false
        semanticsOrderUnavailableApp = nil
        semanticsOrderCache = nil
        paintRanksCache = nil
        semanticsOrderTransientMisses = [:]; clearTypeKeyboardMarks()
        armUnregisteredSystemAlertProbe()
        firstFrameGatePending = true
        pendingLaunchSettle = true
    }

    /// 以後の判定(フレームワークで割れる物)を、前面に来たアプリの答えに替える。起こした回だけでなく、対象アプリへ戻った回
    /// (アイコン・openURL)も呼ぶ = 呼ばないと前に起こした別のアプリの答えのまま判定する
    public func noteAppInFront(bundleID: String) {
        guard let uiFrameworkForApp else { return }
        uiFramework = uiFrameworkForApp(bundleID)
        if let renderCollapseCheckForFramework { renderCollapseCheckEnabled = renderCollapseCheckForFramework(uiFramework) }
    }

    /// [occlusion-guard] launch 系の**直前**の絵と木を、凍結フレーム検知の基準として控える(Android だけ)。
    /// Android のスクショは、アプリが切り替わった直後に**前のアプリの最後の絵**を返し続けることがある
    /// (実測: 配信中の 8 レーンで、切り替え後の最初のシナリオだけ 2 分前の別アプリの画面が写った)。
    /// シナリオの最初の照合には比べる相手が無く、古い絵を「描かれていない」と読んで赤になっていた。
    /// 木も控えるのは、起動の前後で同じ画面(同じアプリの同じ初期画面)なら絵が同じで正しいから。
    /// 失敗は握る(基準が無いだけで、照合そのものは今までどおり走る)
    public func recordPreLaunchFrame() async {
        guard isAndroid, occlusionGuardEnabled else { return }
        guard let shot = try? await driver.screenshot(),
              let tree = try? await driver.snapshot() else { return }
        let source = StaleFrameDetector.TreeSource(ofMainDriver: tree)
        storeGuardFrame(StaleFrameDetector.judge(png: shot, elements: tree.elements, treeSource: source, previous: nil).record,
                        elements: tree.elements, treeSource: source, label: "pre-launch main")
    }

    /// このステップで照会が落ちた理由(ステップの入口で nil に戻す)。失敗の文言に添える
    var systemAlertProbeFailure: String?
    /// 登録が一致して押そうとしたが押す手が失敗した直近の事実(`dismissSystemAlert` が書き、押せたら消す。ステップの入口で消す)。
    /// 門が期限で落ちるとき「一致しない」と言わないために使う
    var lastAlertPressFailure: SystemUIGate.PressFailure?
    /// 最後に押したシステムアラートの題名と時刻(`treeAfterPressedAlertCloses` が、閉じる途中の同じアラートを押し直さないために見る)
    var lastPressedAlert: (title: String, at: ContinuousClock.Instant)?
    /// 押したが、届いたか分からないまま失敗したシステムアラート。前面から消えたと読めるまで残し、その間は同じ題名を押さない
    /// (同じ題名の次の1枚とは見分けられないので、それも押さずに赤にする)。`ruleIndex` は消えたときに枚数へ数える登録
    public internal(set) var uncertainAlertPress: (title: String, ruleIndex: Int, failure: SystemUIGate.PressFailure, at: ContinuousClock.Instant)?
    /// このステップで `uncertainAlertPress` の相手が閉じたと分かった(検証は、押す前の木で出した赤を判定し直す)
    var uncertainPressSettledThisStep = false
    /// 押したアラートが閉じるアニメーションの間とみなす長さ。実測(iOS 27.3 Simulator・写真の権限・5回): 押した次の照会(0.6 秒以内)で
    /// もう前面に無い = 普段は待たない。1 秒はその上の余裕で、尽きたら「閉じなかったか同じ題名の次の1枚」として押す。テストが差し替える
    var alertClosingWindow: Duration = .seconds(1)
    /// 押してから `alertClosingWindow` が過ぎていないアラート(閉じる途中かもしれない)
    public var pressedAlertStillClosing: (title: String, at: ContinuousClock.Instant)? {
        lastPressedAlert.flatMap { ContinuousClock.now - $0.at < alertClosingWindow ? $0 : nil }
    }
    /// `backgroundedAppRefusal` の断りの種類。既定は app-in-background で、openURL の後に inactive のままの理由がシステムアラートだったときだけ
    /// system-ui-covered(アプリは背面ではない)。`appLeftRefusal` が撃つ前に既定へ戻す
    var backgroundedRefusalKind: StepFailureKind = .appInBackground

    /// inapp-boost モード用: type アクションを XCUITest(アプリ attach)で実行する代替ドライバ。inapp が
    /// UIKit 非依存アプリ(Compose 等)で type 不能(409)なときの経路。fallbackDriver(springboard
    /// 参照・システム UI 用)とは別物。
    public let typeDriver: AppDriver?
    /// inapp /status の uiFramework=="compose" 検出時 true。type を inapp で試さず最初から
    /// typeDriver で実行する(409 の無駄打ち回避)。
    public var preferTypeDriver: Bool
    /// in-app ブリッジが /status の unsupportedActions で申告したジェスチャ("swipe"/"press")。
    /// 含まれるアクションは inapp で試さず最初から typeDriver で実行する。
    /// **アクション別に持つ**: uikit は press だけ申告する(swipe は contentOffset 直接操作で
    /// 決定的に効く)。一括 Bool だと press の申告だけで swipe まで XCUITest 実スワイプ化し、
    /// バウンス由来の非決定性で scrollTo 直後のタップが flake した(実害)。
    /// type 用の preferTypeDriver(廃止済み・常に false)とは別物。
    public var typeDriverGestures: Set<String>
    /// swipe が「このブリッジでは不可」を1回でも受けたら true。以降は直接 typeDriver へ
    /// (scrollTo は最大 maxSwipes 回 swipe するため、毎回往復させないため)。**path の有無と press で分ける**:
    /// path 付き(scrollFrame 指定)は in-app が必ず 501 を返すので、共有すると1回撃っただけで path 無しの
    /// swipe まで XCUITest の実スワイプ化し、バウンス由来の flake を持ち込む(dragFallbackLatched と同じ理由)
    var swipeFallbackLatched = false
    /// path 付き swipe 専用(path 付きどうしの往復を省くだけ。path 無しの swipe には効かせない)
    var pathSwipeFallbackLatched = false
    /// press(長押し)専用。swipe とは申告も経路も別(typeDriverGestures もアクション別に持つ)
    var pressFallbackLatched = false
    /// drag(スクロール探索直後の空打ち)専用のラッチ。**swipeFallbackLatched と共有しない**:
    /// in-app の drag は UIKit/SwiftUI では 501 になるが、swipe は UIKit なら
    /// contentOffset 経路で決定的に効く。共有すると drag の 501 だけで全 swipe が XCUITest 実
    /// スワイプ化し、バウンス由来の flake を持ち込む(typeDriverGestures の注意書きと同じ理由)
    var dragFallbackLatched = false
    /// `hold { }` が指を下ろした結果、ブリッジが自分の時計で指を離す時刻(nil = hold していない/
    /// 既に離れたことを確認した)。`holdStart` が送信の直前の時刻から立て、`holdEnd`(または
    /// 中断中に直接呼ぶ `waitOutHold()`)がこの時刻(+ `holdReleaseMargin`)まで待って nil に戻す。
    /// **StepExecutor+Hold.swift の1箇所だけが読み書きする**
    var holdLiftsAt: ContinuousClock.Instant?
    public var delegate: ReplayDelegate?
    /// 自己修復(指紋照合)を許す(`execute` の入口で畳む)。FM は使わない
    public var healingEnabled: Bool
    /// occlusion-guard のマスタースイッチ(既定 true)。実行プロファイルでは
    /// `fmTextVisibilityCheck || ocrTextVisibilityCheck`(FTRuntime が合成)。false なら occlusionGuard/perStepGuard の
    /// 値に関わらず occlusion-guard 自体を無効化する(Tier-0 の幾何も止まる)
    public var occlusionGuardEnabled: Bool
    /// occlusion-guard の FM の段を使うか = 実行プロファイルの `fmTextVisibilityCheck`(既定 true)。
    /// OCR の段(`occlusionOCRMode` = `ocrTextVisibilityCheck`)とは独立で、false なら OCR の読みだけで判定する。
    /// delegate が nil なら true でも FM は撃てない(OCR だけ)
    public var fmVisibilityCheckEnabled: Bool
    /// 実行プロファイルの screenLooksLike に対応するマスタースイッチ(既定 true)。false なら
    /// screenMatches ステップを skip する
    public var screenLooksLikeEnabled: Bool
    /// occlusion-guard: true のとき、exists/textEquals がツリー一致で pass した直後に
    /// FM で「その要素がスクショ上で実際に見えているか」を1回照合し、覆われ/切れ/減光/不在なら
    /// 誤った緑として失敗へ反転する。delegate が verifyElementVisible を実装していなければ無効。
    /// occlusionGuardEnabled(実行プロファイル由来のマスタースイッチ)とは別物: こちらは
    /// exist の visibility 既定値由来のステップ既定(step.occlusionGuard が per-step 指定)
    public var occlusionGuard: Bool
    /// occlusion-guard: 事前フィルタの閾値。対象 frame 領域の輝度 stddev がこの値以上なら
    /// 「明瞭にインクあり=見えている」とみなし FM を省略する(疑いのある低インク領域だけ FM へ回す)。
    /// 単位はスクショの輝度分散(0〜約128)。実測(合成フィクスチャ)で可視 stddev≳25 / 覆い・空・減光
    /// stddev≲8 に分離するため既定 12。0 にするとインクでは省かない(その先の Tier-2 OCR は通る。必ず OCR にしない根拠 = DR-327)。
    public var occlusionInkThreshold: Double
    /// [occlusion-guard Tier-2] Vision OCR ゲートの動作モード。既定は環境変数 `FT_OCCLUSION_OCR`
    /// から決まる(`RegionText.mode` 参照。**既定 on**・殺しスイッチは `FT_OCCLUSION_OCR=0`)。
    /// テストから直接差し替えられる
    public var occlusionOCRMode: RegionTextGateMode
    /// 欄に文字があるかだけを見る確かめ(消え残り = `checkClearResidual`)の OCR。`occlusionOCRMode` と違い macOS 26 でも off にならない
    /// (`RegionText.presenceMode`・`OCRUse.presenceOnly`)。**既定 off** = 設定を読まない呼び手(MCP の StepExecutor は OCR を使わない = DR-61)
    /// へ漏らさない。立てるのは FTRuntime(実行プロファイルの `ocrTextVisibilityCheck`)だけ
    public var presenceOCRMode: RegionTextGateMode = .off
    /// [occlusion-guard] スクショ再利用キャッシュ。操作を挟まない連続ガード(exist を並べる等)で
    /// 直近のスクショを使い回し、往復(~125ms)を省く。無効化は action/performCustom(launch/wait)/
    /// poll 待機、および 200ms TTL(下記 guardScreenshot)。静止画面前提のため TTL で staleness を上限。
    /// StepExecutor+Assert.swift の occlusionFlip/executeAssert からも直接クリアされるため internal
    /// (private のままだと拡張ファイルからの `cachedScreenshot = nil` がコンパイルできない)。
    var cachedScreenshot: Data?
    private var cachedShotAt: ContinuousClock.Instant?
    /// cachedScreenshot が画面全体の絵(fallbackDriver)か。撮り分けが変わったら使い回さない
    private var cachedShotWholeScreen = false
    /// [occlusion-guard] StaleFrameDetector の前回観測(凍結フレーム検知用)。絵は cachedScreenshot と同じ1系列、
    /// 木の指紋は出どころごと(1つの executor が in-app の木と XCUITest へ照会した木の両方を可視性検証へ渡す)。
    /// 更新は `storeGuardFrame` だけ(木と段の控えを必ず揃える)。
    /// **cache 供給(同一 Data 使い回し)のときは更新しない** —— guardScreenshot 参照
    var lastGuardFrameRecord: StaleFrameDetector.Record?
    /// 控え(`lastGuardFrameRecord`)を置いた段と絵の出どころ(足跡 `stale-frame` の材料。測る口: OI-552)
    var lastGuardFrameSource = "none"
    /// 控えの指紋を作った木(出どころごと。足跡 `stale-frame` の差の材料 = `StaleFrameDetector.treeDiffFacts`。測る口: OI-552)
    var lastGuardFrameElements: [StaleFrameDetector.TreeSource: [ElementInfo]] = [:]

    func storeGuardFrame(_ record: StaleFrameDetector.Record, elements: [ElementInfo],
                         treeSource: StaleFrameDetector.TreeSource, label: String) {
        lastGuardFrameRecord = record
        lastGuardFrameSource = label
        lastGuardFrameElements = lastGuardFrameElements.filter { record.treeFingerprints[$0.key] != nil }
        lastGuardFrameElements[treeSource] = elements
    }
    /// `guardScreenshot` が最後に返した絵の出どころ(main = 主ドライバ / xcuitest = 画面全体を XCUITest で / cached- = 200ms 以内の使い回し)
    var lastGuardShotSource = "none"
    /// occlusion-guard が古いと判定した絵のハッシュ(同じ絵のままなら次のステップでも判定しない。
    /// StaleFrameDetector.isKnownStale)。新しい絵で判定したら消す
    var knownStaleGuardImageHash: Int?
    /// occlusion-guard が緑で抜けた要素(identifier)→ そのとき期待した文字列。FM が読んだ文字が「1つ前の緑の値」なら古い絵として扱う材料(StaleFrameDetector.showsPreviousValue)。操作では消さない
    var lastGreenTextByElement: [String: String] = [:]
    /// 直前の swipe が慣性を残しうる(`swipeWithFallback` が立て、`emptyDrag` が下げ、次のステップの入口の `takeSwipeInertia` が読んで下げる)
    var swipeInertiaPending = false
    /// 慣性を残した直前の swipe の向き(座標ドラッグ由来など向きを持たない慣性は nil)。慣性を吸う空打ちを撃つ向きの軸を決める材料
    /// (横に送った一覧を横の空打ちで払うと一覧が戻る。`emptyDragEnd` の `searching:`)。`swipeInertiaPending` と同じ箇所で立て・下げる
    var swipeInertiaDirection: FTSwipeDirection?
    /// 直近の occlusionFlip が「絵が古い」で降りた(nil を返した)か。待ちのループを持つ呼び手(exists・テキスト比較)は
    /// これを「まだ整定していない」と読み、締め切りまで待って撮り直す(素通りは締め切りを過ぎても古いときだけ)。
    /// ループの無い select は素通りのまま(掴むだけ)
    var guardFrameStaleThisEval = false
    /// [occlusion-guard] FM 判定の控え(鍵は FM への入力そのもの。宣言は VisibilityVerdictMemo)。
    /// select→textIs のように同じ要素を続けて確かめる書き方で FM を2度呼ばないため
    var visibilityVerdictMemo = VisibilityVerdictMemo()
    /// FM の空の転写を訊き直した絵(OCR オフの構成。同じ絵には1回だけ訊き直す = `StepExecutor+Assert` の訊き直しの節)
    var reaskedEmptyTranscripts: Set<ReaskKey> = []
    struct ReaskKey: Hashable {
        let imageHash: Int
        let key: VisibilityVerdictMemo.Key
    }
    /// 白フレーム確定時に呼ぶ。FTDriveCore が凍結中断+deviceFrozen emit を行う
    public var onDeviceFrozen: (@Sendable () -> Void)?
    /// 端末が「起きていない」と申告したときだけ true(読めない・口が無いときは false = 絵の判定のまま)。
    /// 消灯は一様な絵を出すので、true の間は凍結・描画の異常と数えない
    public var screenReportedOff: (@Sendable () -> Bool)?
    /// システム許可アラートを自動で押したときに呼ぶ(FTDriveCore が run ログへ流す)。
    /// **報告は判定の中(dismissSystemAlert)で1回だけ**行う —— 呼び出し側3箇所に書くと
    /// どれかが落ちて「押したのに記録が無い」に戻る
    public var onSystemAlertDismissed: (@Sendable (String) -> Void)?
    /// FM の空の転写の確かめが何も読めなかったとき、Vision が読めるようになるまで待つ(`RegionText.awaitReadableVision`)。
    /// テストが呼ばれたことを数えるための差し替え口(production は既定のまま)
    var awaitReadableVision: @Sendable () async -> RegionText.ReadableVisionWait = {
        await RegionText.awaitReadableVisionOutcome()
    }
    /// 宣言順に評価する。`times` 回閉じた宣言はここから外す(`InterruptHandler`)
    public var interruptHandlers: [InterruptHandler] = []

    /// **自動クローズを止めている入れ子の深さ**(`suppressHandler { }`。Shirates 準拠の名前)。
    /// 0 より大きい間は宣言済みハンドラを閉じない —— **シナリオ自身がそのモーダルを
    /// 検証・操作したいとき**のためのもの(宣言する場所をずらす回避策を書かせない)。
    ///
    /// **止まるのは「こちらが閉じること」だけ**: 割り込みが出ること自体はアプリの都合なので、
    /// 抑止しても「送った操作が吸われる」形は変わらない(責務表は docs/commands.md)。
    /// `iosAlertHandler` の登録も同じく押さない(`dismissSystemAlert`)。覆われているかの門(`waitOutSystemUI`)は残る
    public var handlerSuppressionDepth = 0

    /// `disableHandler()` で止めているか(`enableHandler()` で戻す)。
    /// **ブロック形と別に持つ理由は CAE**(ユーザー指摘): `suppressHandler { }` は
    /// **1つの CAE ブロックの内側にしか置けない**ので、`condition` で止めて `expectation` で
    /// 戻す、という書き方ができない。命令形の対だけが**ブロックを跨いで**制御できる
    public var handlersDisabled = false

    /// いま自動クローズを止めているか(ブロック形と命令形の**どちらか**が効いていれば止める)
    public var handlersSuppressed: Bool { handlerSuppressionDepth > 0 || handlersDisabled }

    /// **抑止中に、宣言した割り込みが画面に出ていた**か(そのステップだけの記録)。
    /// 抑止の最大の危険は「抑止したまま忘れる」なので、**失敗したときにだけ**注記へ出す
    /// (成功しているステップには何も足さない = 正常な使い方の出力を増やさない)
    var suppressedInterruptionSeenThisStep = false

    /// スクロール探索の直後に「空打ち」の極小ドラッグを入れるか(**iOS だけ true**)。
    /// iOS(Compose)のスクロール容器は次の1タッチを消費してタップが効かないため必要だが、
    /// **Android では 2pt のドラッグがクリックとして発火してしまう**(タップしていないのに
    /// 行が選択される = 二重実行。実測)。プラットフォームで分ける唯一の理由
    let releasesScrollTouch: Bool

    /// タップの遮蔽・切り詰め注記の文言分岐にだけ使う。`TapTargetGeometry.advisory` /
    /// `advisoryKind` の判定そのものは変えない —— 判定は1箇所、文言だけが OS で違う。
    /// **既定値を置かない**(呼び忘れをコンパイルで止める。overlayWindows: と同じ規律)
    let isAndroid: Bool
    /// ステップが待ちを明示しないときの既定(`tunables.defaultTimeout`)など、環境で正解が変わる既定
    let tunables: RunTunables

    /// 対象アプリの UI フレームワーク(`AppUIFrameworkQuery` の答え。nil = 不明)。
    /// アプリ単位の判定(空打ち・整定のしきい値・待つ間の読み直しの迂回・`PaintOrder.isReal` 等)の入力で、
    /// 要素単位の申告(`ElementInfo.renderer`)が無い所の答え。不明のまま判定に持ち込まない
    private(set) var uiFramework: AppUIFramework?
    /// launch 系で起こしたアプリの答え(プロファイルと別のアプリを起こしたら判定もそのアプリの答えにする)。nil = 差し替えない
    public var uiFrameworkForApp: ((String) -> AppUIFramework?)?

    /// 要素が現れる・値が変わるのを**待つ間の 2 回目以降の読み**で、ドライバのキャッシュを迂回するか。
    /// Android の Compose は、新しく出たノードを a11y のキャッシュへ 800ms 以上出さない
    /// (実測: 1 秒後に表示される要素を、ポーリング間隔 100/200/400/800/1000ms で読むと
    /// 押してから 1.8 秒の読みでまだ無く 2.8 秒で見つかる。`refresh=1` なら 1.08 秒。
    /// 50ms 刻みで読み続けると遅れは出ない = 読む頻度に依存する)。View/XML と Flutter の E2E では
    /// 遅れが出ていない。迂回は 1 回あたり約 +50ms(要素 19 個の画面で 8 → 50〜60ms)なので、
    /// **1 回目の読み(ふだんの経路)では払わず**、見つからずに待っている周だけ払う。
    /// 自前描画で分ける(個別の値で分けると語彙を足した日に黙って外れる)。不明なら迂回しない。
    /// **アプリの答え(これ)に加え、その待ちで読んだ木に Compose の要素があれば迂回する**(`repollMayBypassOnComposeTree`)
    var repollBypassesCache: Bool {
        driver.supportsCacheBypass && CacheBypass.repollBypassesCache(isAndroid: isAndroid, app: uiFramework)
    }

    /// 木の中の Compose の要素(`renderer`)で迂回してよい土台(ドライバが対応し Android)。
    /// 「見たか」のラッチは待ちのループだけが持つ(`AssertFreshRetry.observe` / `SnapshotFreshness.repoll`)
    var repollMayBypassOnComposeTree: Bool { driver.supportsCacheBypass && isAndroid }

    /// 空打ちを撃ってよいか。releasesScrollTouch(iOS)に加え、uiFramework が判明していれば
    /// Compose/Flutter だけに絞る —— タッチ消費はそれらの自前描画スクロール容器に固有で、
    /// UIKit 系(RN 含む)の容器は消費しない。**RN は逆に空打ちが害になる**: 横抜き4pt の終点が
    /// Pressable の pressRetentionOffset(既定20pt)内に収まり onPress が成立し、`scrollTo` しただけで
    /// 行が選択された(E2E-RN S0100 実測: `selected=row_40`)。Android がタッチ消費を
    /// 持たず releasesScrollTouch=false で対象外なのと同型の理由。
    /// **nil(不明)は打たない**: 打って外れると行やボタンが押されてアプリの状態が
    /// 黙って変わる(取り消せない)が、打たずに外れるとタップが吸われて失敗として見える。不明になるのは
    /// 材料(.app / .ipa)も台帳も in-app の自己申告も無い物理端末だけ
    /// **`FT_EMPTY_DRAG=off` は保守者の殺しスイッチ**(空打ちが今も要るかを E2E の規模で測るため。
    /// `FT_CONTAINER_INFERENCE=off` と同じ位置づけで、利用者向けの口ではない)
    var shouldEmptyDrag: Bool {
        guard ProcessInfo.processInfo.environment["FT_EMPTY_DRAG"] != "off" else { return false }
        return releasesScrollTouch && uiFramework?.isSelfRendered == true
    }

    /// 探索の送り1本が慣性を残さないか(見つけた後の空打ちを省いてよい唯一の形)。**Flutter の in-app の送りだけ** ——
    /// in-app ブリッジは Flutter をセマンティクスの scroll で送り、Flutter はそれを速度 0 のドラッグとして処理する
    /// (flutter/lib/src/widgets/gesture_detector.dart の `_getVerticalDragUpdateHandler` = `primaryVelocity: 0.0`)。
    /// 続く空打ちは本物の合成ドラッグなので空打ち自身が慣性を作り、流れている間 Flutter は一覧の中の操作を全部塞ぐ
    /// (Scrollable の IgnorePointer = `isBlockingUserActions`)。整定の 2pt のしきい値は尾の這いを「止まった」と読むので、
    /// 直後のタップは activate も合成タッチも効かないまま ✅ になった(E2EY-Flutter の折りたたみヘッダ。FD-2.2)。
    /// Compose の in-app の送りはアニメで動くので対象外(空打ちが要らない根拠が無い)。XCUITest で撃った送りは慣性を残す
    func swipeLeavesNoInertia(swipedViaXCUITest: Bool) -> Bool {
        primaryCaptureOmitsSystemUI && !swipedViaXCUITest && uiFramework == .flutter
    }

    /// 探索の送り1本が慣性を残さないか。上の Flutter に加えて **Compose の in-app の送り**(アクセシビリティの scroll =
    /// 指を使わないので慣性が無い。DR-349)。Compose は探索の中だけ —— 送りが一覧の枠ごと動かした回(入れ子の親 = シートが
    /// 途中で止まった)は見つけた所で空打ちを撃ってシートを確定させる(`StepExecutor+ScrollSearch` の領域の比較。E2EY-CMP S0020)
    func searchSendLeavesNoInertia(swipedViaXCUITest: Bool) -> Bool {
        swipeLeavesNoInertia(swipedViaXCUITest: swipedViaXCUITest)
            || (primaryCaptureOmitsSystemUI && !swipedViaXCUITest && uiFramework == .compose)
    }

    /// 見切れの寄せ・上端の寄せの遅いドラッグの後も、次のタップが届かないことがあるか = 空打ちを省かない(DR-347 の例外)。
    /// xcuitest モードの Compose は、寄せの直後のタップが間を置かないと届かない。Flutter(空打ち自身が慣性を作る)と
    /// inapp-boost へ広げない。空打ちで行を押さない砦は `settleAfterFind`(`EmptyDragGeometry`)側
    var restingDragMayLoseNextTouch: Bool {
        !isAndroid && !primaryCaptureOmitsSystemUI && uiFramework == .compose
    }

    /// 掴んだ要素に対して空打ちを撃つか。アプリのフレームワークが判っていればそれ、
    /// 不明なら**要素のクラス名**(`AppUIFrameworkQuery.hostsOwnTouches`)。どちらも無ければ撃たない
    /// `renderer` = `emptyDragRenderer(for:)` の答え(同期の判定の前に聞いておく。聞かない構成は nil)
    func shouldEmptyDrag(for element: ElementInfo, in elements: [ElementInfo], renderer: String?) -> Bool {
        guard ProcessInfo.processInfo.environment["FT_EMPTY_DRAG"] != "off", releasesScrollTouch,
              !WebContent.contains(element, in: elements) else { return false }  // Web の指は WebKit が受け、横の短い空打ちはリンクの click になる
        return AppUIFrameworkQuery.hostsOwnTouches(element, app: uiFramework, renderer: renderer) == true
    }

    /// このステップで `emptyDragRenderer` が聞いた答え(対象の素性 → 聞いた ref と答え)と、撃つ前に聞いた `/touchlands`(`TouchLandsAsked`)。execute の入口で空に戻す
    var rendererAsksThisStep: [String: (ref: Int, answer: String?)] = [:], touchLandsAskedThisStep: TouchLandsAsked?

    /// 空打ちの判断の前に、**アプリが不明の iOS で主のドライバが XCUITest のときだけ**要素の描画の出どころを聞く
    /// (`AppDriver.elementRenderer`。要素の公開クラスは UIKit の自前の要素 = 地図のピン・キーボードのキーを自前描画と取り違える)。
    /// 聞く意味の無い構成(Android・inapp-boost の in-app が主・アプリが判っている・空打ちの無い構成)では呼ばない。
    /// **同じ対象(identifier・型・ラベル)はステップ内で1回**: 見つけた木(古い)と撮り直した木で同じ要素を引き直すので、
    /// 答えが出たらそれを使い、nil(古い ref・答えられない)のときだけ ref が変わった次の問い合わせでもう1度聞く
    func emptyDragRenderer(for element: ElementInfo) async -> String? {
        guard !isAndroid, typeDriver == nil, uiFramework == nil, releasesScrollTouch,
              ProcessInfo.processInfo.environment["FT_EMPTY_DRAG"] != "off" else { return nil }
        let key = [element.identifier ?? "", element.type, element.label ?? ""].joined(separator: "\u{1F}")
        if let asked = rendererAsksThisStep[key], asked.answer != nil || asked.ref == element.ref { return asked.answer }
        let answer = await driver.elementRenderer(ref: element.ref)
        rendererAsksThisStep[key] = (element.ref, answer)
        return answer
    }

    /// **容器の推測に依存する補正**の既定(実行プロファイルの `containerInference`。既定 true)。
    /// ステップ側の指定(`FlowStep.containerInference`)があればそちらが勝ち、
    /// 環境変数 `FT_CONTAINER_INFERENCE=off` はどちらより上位の殺しスイッチ。
    /// **`execute` の入口でステップへ畳む**ので、下流(解決・探索・タップ)はステップだけ見ればよい
    let containerInference: Bool

    /// **スワイプの高速化**のプロファイル値(`fastSwipe`。既定 true)。false なら常に無効(ステップ側の指定で上げられない)
    let fastSwipe: Bool
    /// **置き換え(replace)の消去を、欄が空なら省く高速化**のプロファイル値(`fastReplace`。既定 true。DR-361)。false なら常に消す(ステップ側の指定で上げられない)。
    /// 実効値は `ReplaceClearSkip.effective(profile:step:)` を type の実行で畳む
    let fastReplace: Bool
    /// まとめた type を断られた後のやり直し中(`executeActionRetryingUndelivered` だけが立て、その手の終わりに戻す)= 消去を任せない
    var clearsBeforeTyping = false
    /// 何も送らずに断られた手の途中で宣言済みの割り込みが見えたとき、閉じてやり直してよいか(`executeActionRetryingUndelivered` だけが立てる。1つの手で1回)
    var mayResendAfterInterruption = false
    /// このステップの実効値(`RestingDrag.fastSwipeEffective`)。execute の入口で畳む。`execute` を通らずに slowDrag を撃つ口(`revealClippedAppIcon`)は自分で畳む
    var fastSwipeThisStep: Bool
    /// ロケータ無しの type の replace が消去を省いた回の、焦点の欄(`ReplaceClearSkip`。DR-361)。安全網の読み返しの相手。ステップごとに executeDirectUnfocusedType が捨てる
    var replaceClearSkippedFocusedField: ElementInfo?

    /// レスポンス計測モード(`--response-measurement`)。画面を動かす操作の前後で prepare / collect を撃つ(executeStep)
    let responseMeasurement: Bool

    /// 直近に注入した計測ステップの注入の事実(次の計測ステップが対象を解決した時点で、その木の履歴を判定する宛先)。
    /// execute は DSL から1ステップずつ同期で呼ばれるので競合しない
    var pendingResponseObservation: ResponseInjectionFacts?

    /// **半開きシート内で停滞したら、逆走査(飛び越しの拾い直し)を掛けずに即返す**(既定 false)。
    /// true にしてよいのは「呼び手がシートを展開して再試行する」場合だけ —— 展開後の再試行は
    /// 全画面高の容器で同じ逆走査を持つので救済は落ちない(MCP の ft_scroll_to の1回目が使う。
    /// 実測: 畳まれた Apple マップの経路カードで逆走査 7.8s が丸損だった)。
    /// **DSL には展開する者がいない**ので false のまま = 逆走査が唯一の救済として残る
    let defersPartialSheetRecovery: Bool

    /// FTDSL コマンド1回分の外枠(`FTDSL.FTSync.commandTimeout`)をミリ秒にしたもの。
    /// **FTCore から FTDSL は参照できない**ため、呼び出し側(FTRuntime)が渡す値をそのまま持つ
    /// だけで、ここでは既定値を作らない。nil は「外枠を持たない呼び出し元」(MCP 等)を表し、
    /// `SlowSnapshotBudget.mayRetake` は常に許可を返す
    let commandTimeoutMs: Int?

    /// 画面が変わり得る操作の直後に呼び、スクショ再利用キャッシュを捨てる(performCustom から呼ぶ)。
    public func invalidateScreenshotCache() { cachedScreenshot = nil }

    /// occlusion-guard 用スクショ。直近(200ms 以内・無効化なし)なら再利用、無ければ取得してキャッシュ。
    /// StepExecutor+Assert.swift の occlusionFlip から呼ばれるため internal。
    /// **freshlyCaptured** = キャッシュ供給ではなく今回 driver.screenshot() を呼んだか。
    /// キャッシュ供給は同一 Data オブジェクトを返すため、StaleFrameDetector の判定に使うと
    /// 「画像同一・木は微変化」で必ず偽 stale になる —— 呼び出し側はこれが false のとき判定しない
    /// keyboardShown: 判定に使う木がキーボードを申告しているか(`KeyboardWait.isShown`。撮り分けの材料)
    func guardScreenshot(keyboardShown: Bool,
                         phase: inout PhaseAccumulator) async throws -> (data: Data, freshlyCaptured: Bool) {
        let clock = ContinuousClock()
        let wholeScreen = await judgmentUsesWholeScreen(keyboardShown: keyboardShown, alwaysWholeScreen: false,
                                                        phase: &phase)
        if let shot = cachedScreenshot, let at = cachedShotAt, clock.now - at < .milliseconds(200),
           cachedShotWholeScreen == wholeScreen {
            if !lastGuardShotSource.hasPrefix("cached-") { lastGuardShotSource = "cached-" + lastGuardShotSource }
            return (shot, false)
        }
        let start = clock.now
        let captured = try await judgmentCapture(wholeScreen: wholeScreen)
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        // 撮れなかった回の空は使い回さない(次の判定が撮り直しもせず、注記の無いまま素通りする)
        cachedScreenshot = captured.data.isEmpty ? nil : captured.data
        cachedShotAt = clock.now
        cachedShotWholeScreen = captured.wholeScreen
        lastGuardShotSource = captured.wholeScreen ? "xcuitest" : "main"
        return (captured.data, true)
    }

    public init(driver: AppDriver, fallbackDriver: AppDriver? = nil,
                primaryCaptureOmitsSystemUI: Bool = false,
                typeDriver: AppDriver? = nil, preferTypeDriver: Bool = false,
                typeDriverGestures: Set<String> = [],
                delegate: ReplayDelegate? = nil, healingEnabled: Bool = false,
                occlusionGuard: Bool = false, occlusionInkThreshold: Double = 12,
                occlusionOCRMode: RegionTextGateMode = RegionText.mode(environment: ProcessInfo.processInfo.environment),
                occlusionGuardEnabled: Bool = true, fmVisibilityCheckEnabled: Bool = true,
                screenLooksLikeEnabled: Bool = true,
                releasesScrollTouch: Bool = false,
                isAndroid: Bool,
                // 既定を持たない(渡し忘れをコンパイルで止める)。既定値の定義元は RunTunables.init
                tunables: RunTunables,
                uiFramework: AppUIFramework? = nil,
                containerInference: Bool = true,
                fastSwipe: Bool = true,
                fastReplace: Bool = true,
                responseMeasurement: Bool = false,
                defersPartialSheetRecovery: Bool = false,
                commandTimeoutSeconds: TimeInterval? = nil) {
        self.releasesScrollTouch = releasesScrollTouch
        self.isAndroid = isAndroid
        self.tunables = tunables
        self.uiFramework = uiFramework
        self.containerInference = containerInference
        self.fastSwipe = fastSwipe
        self.fastSwipeThisStep = fastSwipe
        self.fastReplace = fastReplace
        self.responseMeasurement = responseMeasurement
        self.defersPartialSheetRecovery = defersPartialSheetRecovery
        self.commandTimeoutMs = commandTimeoutSeconds.map { Int($0 * 1000) }
        self.driver = driver
        self.fallbackDriver = fallbackDriver
        self.primaryCaptureOmitsSystemUI = primaryCaptureOmitsSystemUI
        self.typeDriver = typeDriver
        self.preferTypeDriver = preferTypeDriver
        self.typeDriverGestures = typeDriverGestures
        self.delegate = delegate
        self.healingEnabled = healingEnabled
        self.occlusionGuard = occlusionGuard
        self.occlusionInkThreshold = occlusionInkThreshold
        self.occlusionOCRMode = occlusionOCRMode
        self.occlusionGuardEnabled = occlusionGuardEnabled
        self.fmVisibilityCheckEnabled = fmVisibilityCheckEnabled
        self.screenLooksLikeEnabled = screenLooksLikeEnabled
        // **ガードに入った時ではなく、ここで**コンパイルを始める。Vision のモデルの初回ロードは
        // プロセスに1回・実測 25〜108 秒かかるので、ここで前もって頼んでおく(実際に近道を撃つ前に
        // 終わるまで待つのは RegionText.awaitModelCompile。occlusionFlip から呼ぶ)。
        // 撃つのは**この executor の既定でガードが効くとき**だけ ——
        // ガードが一度も撃たれない run に Vision を読ませない(compileModelIfNeeded の doc)。
        // **DSL の経路(FTDriveCore)はここを素通りする** —— executor 既定の occlusionGuard は
        // 常に false で、実際に効くかはステップ指定(visibility)次第なので、
        // FTDriveCore.init が実行プロファイルのマスタースイッチだけを見て別に頼む
        if occlusionGuardEnabled, occlusionGuard {
            RegionText.compileModelIfNeeded(mode: occlusionOCRMode)
        }
    }

    /// fingerprint: 前回このロケータが解決できた要素の指紋(`LocatorFingerprint`)。解決順は
    /// プライマリ → フォールバック → 指紋照合(アクションのみ)
    public func execute(_ original: FlowStep,
                        fingerprint rawFingerprint: LocatorFingerprint? = nil) async -> StepOutcome {
        // 常に withValue で入れる = 外側のステップの上書きを持ち越さない
        await StableBeforeTouchOverride.$seconds.withValue(tunables.stableBeforeTouchSeconds) {
            await SettleOverride.$skip.withValue(original.settle == false) {
                await TypeClearFirstScope.$leftoverSeen.withValue(typedOverLeftover) {
                    await executeStepRereadingUnreadableWindow(original, fingerprint: rawFingerprint)
                }
            }
        }
    }


    /// 撮り直す理由 → 実際にキャッシュを迂回するか。**ドライバの対応可否と掛け合わせる唯一の場所**
    /// (SnapshotFreshness の doc)。整定の sleep 長も同じ述語を見るので関数として公開する
    func bypassesCache(_ freshness: SnapshotFreshness) -> Bool {
        guard driver.supportsCacheBypass else { return false }
        switch freshness {
        case .afterOwnMove: return true
        case .afterSearch(let swiped): return swiped
        case .repoll(let swiped, let composeSeen):
            return swiped || repollBypassesCache || (composeSeen && repollMayBypassOnComposeTree)
        }
    }

    /// 理由付きの snapshot(呼び出し側が bool を組み立てない形)。
    /// **`snapshot(_:)` にしない** —— 呼び出し側の多くが `snapshot` という局所変数へ代入するので、
    /// 同名だと変数がメソッドを覆って `cannot call value of non-function type` になる
    func freshSnapshot(_ freshness: SnapshotFreshness) async throws -> SnapshotResponse {
        // one-shot なので、ラッチが立っている間は呼ぶたびに arm し直す(elementLimitCeilingLatchedThisStep の doc)
        if elementLimitCeilingLatchedThisStep {
            driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
        }
        let bypass = bypassesCache(freshness)
        if bypass, case .repoll = freshness { markRepollBypassed() }
        let snapshot = try await driver.snapshot(bypassingCache: bypass)
        lastTreeThisStep = snapshot; observeTreeAfterLastInteraction(snapshot.elements)
        if !KeyboardWait.isShown(snapshot) { lastKeyboardFreeSnapshot = snapshot }
        return snapshot
    }

    /// 直近に読んだ「キーボードが出ていない」木。キーボードを閉じられなかったときの失敗文が、対象が**キーボードの出る前の木に居たか**を
    /// 見るのに使う(居なかった対象をキーボードのせいにしない)。`freshSnapshot` だけが更新する
    var lastKeyboardFreeSnapshot: SnapshotResponse?


    /// 対象アプリをこのシナリオで起こしたか・止めたか(唯一の持ち主。DSL の FTDriveCore が書く = `AppUnderTestLife.swift`)
    public let appUnderTestLife = AppUnderTestLifeRecord()
    /// このシナリオが対象アプリを止めた(`terminateApp`・`removeApp`・`clearAppData`)まま、起動の手がまだ無い
    var appUnderTestStopped: Bool { appUnderTestLife.isStopped }
    /// 止めたコマンド名(止めたままのときだけ)。再び動かす手順の案内が `removeApp` だけ違う(`StoppedAppAdvice`)
    public var appUnderTestStoppedCommand: String? { appUnderTestLife.stoppedCommand }
    /// 止めたアプリを再び動かす案内(`StoppedAppAdvice.startAgain`)に渡す名。removeApp の後に installApp が通ったなら入れ直しを勧めない
    public var appUnderTestAdviceCommand: String? { appUnderTestLife.adviceCommand }

    /// このステップの「無い」の検証が、止めたままの対象アプリでなく別のアプリの木を読んだ(`absenceCheckedOnAnotherApp` の事実を
    /// 持ち主付きで言い直す。コードは同じ)。合否は変えない = 止めたアプリの要素が無いのは事実(OI-182)
    /// owner nil = iOS の止めたアプリ(読める木が無い。文言は `StepExecutor+AppLeftRefusal.swift` の `absenceReadWhileStoppedText`)
    var absenceReadWhileStoppedThisStep: (owner: String?, command: String?)?
    /// このステップが前面の別のアプリの画面で通った(`openedURLLandedOnAnotherApp`)ときの、その前面のアプリ
    var landedOnForeignAppThisStep: String?
    /// 探索が AppProcessGone の文で止まった(始点・途中の2か所だけが立てる。別アプリの始点の断りは立てない)= 落ちた検証の文はもう
    /// AppProcessGone。途中で止めた文は送った数を言うので、検証の後段で「何も送っていない」文へ上書きしない
    var searchReportedAppGoneThisStep = false
    /// openURL が package なしで配られ、前面が対象アプリに戻るのをまだ見ていない(Android。`noteOpenedURLLanding` が読む。DR-303)
    var urlSentWithoutPackage = false

    /// ステップの足跡を閉じる(遅いドライバ呼び出しの記録 `SlowDriverCalls` を最後の段として載せる)
    func finishedTrace() -> [StepTraceEntry] {
        let slow = SlowDriverCalls.bounded(SlowDriverCalls.drain())
        if !slow.isEmpty {
            var facts: [String: String] = [:]
            for (i, line) in slow.enumerated() { facts[String(format: "c%02d", i + 1)] = line }
            traceThisStep.append(.slowDriverCalls, facts: facts)
        }
        return traceThisStep.finished()
    }

    /// 判定の分かれ目の足跡を残す(`StepTraceStage` ごとの facts は docs/results-json.md)。**記録だけで判定には使わない**
    func trace(_ stage: StepTraceStage, _ facts: KeyValuePairs<String, String>) {
        traceThisStep.append(stage, facts)
    }

    /// `StepTraceSink` で集めた他モジュールの足跡を、このステップの累積器へ移す
    func absorbTrace(_ items: [StepTraceItem]) {
        for item in items { traceThisStep.append(item.stage, facts: item.facts) }
    }

    /// 値を組んでから渡す版(キーが条件で増減する記録点用)
    func trace(_ stage: StepTraceStage, facts: [String: String]) {
        traceThisStep.append(stage, facts: facts)
    }

    func collectedNotes() -> [StepNote] {
        noteCodesThisStep.sorted { $0.rawValue < $1.rawValue }
    }

    /// execute(_:fingerprint:) 1 回分の snapshot/action/wait 所要時間(ミリ秒)の積算値。
    /// 呼び出しの中だけで閉じるローカル値のため、並行アクセスの心配はない。
    /// StepExecutor+Assert.swift の executeAssert 系のシグネチャにも使うため internal。
    struct PhaseAccumulator {
        var snapshotMs = 0
        var actionMs = 0
        var waitMs = 0
        /// occlusion-guard のうち**どの内訳にも入っていなかった段**(Vision OCR と FM の照合)。
        /// スクショは actionMs に入っているのでここには足さない(二重計上しない)
        var guardMs = 0
        /// guardMs の内訳: OCR 段だけ(残りが FM 段)。**近道が近道になっているか**を見る欄
        var ocrMs = 0
    }

    // MARK: - アクション

    /// 内蔵スクロール探索が XCUITest 経由の swipe に落ちたときの注記(execute が載せる)。
    /// StepExecutor+Assert.swift の executeAssertExists からも書くため internal。
    var scrollSearchNote: String?
    /// 見切れの寄せの後も対象が縁をはみ出したまま見つかった事実と対象の鍵(`clipFactKey`)。1ステップだけ持ち越す(`annotatedWithClipRecovery`)
    var clipRecoveryFactThisStep: (note: String, key: String)?, clipRecoveryFactFromPreviousStep: (note: String, key: String)?
    /// swipe を撃ったブリッジの注記(Android の /scrollAction が「点の容器でなく入れ子の容器へ送った」等)。
    /// **撃った直後に消費して持ち越さない**(ドライバの控えは読むまで残るので、残すと次の tap/type の説明に付く
    /// = executeDirectType の doc の罠)。探索の最後に代入される scrollSearchNote とは別に持つ(上書きされない)
    var swipeBridgeNoteThisStep: String?
    /// `scrollPath` が最後に作った払いとその木の画面(`swipeWithFallback` が Android の下端のジェスチャ帯を避ける。同じ払いのときだけ使う)
    var lastScrollPathScreen: (path: FTSwipePath, screen: FTRect)?
    /// checked / notChecked が**チェック状態を観測したか**(execute が StepOutcome に載せる)。
    /// executeAssert は Status しか返さないためインスタンス変数で受け渡す
    /// (StepExecutor+Assert.swift の executeAssertChecked から書くため internal)。
    var observedCheckedThisStep: Bool?
    /// checkIsON/OFF で一度でもオンを報告した要素の鍵(`checkState(of:step:)`)。シナリオ = 実行器の寿命
    var checkStateReporters: Set<String> = []
    /// 画像分類器(`vision/classifiers/<分類器名>/`)を探すプロジェクトのルート。nil = 使わない。
    /// FTDriveCore が実行バイナリの `--project-dir` から渡す(CheckStateClassifier / DefaultClassifier)
    public var visionClassifierProjectRoot: URL?
    /// このシナリオが走っているバリアントの名前(バリアントの無い run は nil)。画像の照合が失敗したときの言い分けにだけ使う
    public var variantName: String?
    /// 分類器が使えるとき、a11y が状態を報告する要素でも分類器を優先するか(プロファイルの
    /// `preferCheckStateClassifier`。**既定 true**)。false なら状態を報告しない要素にだけ使う
    public var preferCheckStateClassifier = true
    /// 分類器名 → 読み込み結果(プロセスで1回。nil の値 = 見本が無い・学習に失敗した)
    /// a11y と分類器の答えが割れたときに撮り直す前の待ち(秒)。根拠は `FindImage.staleRetryDelays` と同じ
    /// (絵が追いつく時間の実測)。尽きても割れていれば赤(`check-state-disagreed`。`prefer: .classifier` を書いた行だけ分類器の答えを採る)。テストだけ差し替える
    var checkStateRetakeDelays: [Double] = FindImage.staleRetryDelays
    var visionClassifiersLoaded: [String: VisionClassifier.Model?] = [:]
    /// 分類器名 → 学習・読み込みに失敗した理由(失敗文言へ添える)
    public var visionClassifierErrors: [String: String] = [:]
    /// 分類器名 → 学習の点検で取り違えた見本(FTRuntime がシナリオ終了時に警告する。新しい検知なので落とさない)
    public var visionClassifierMismatches: [String: [VisionClassifier.Mismatch]] = [:]
    /// [occlusion-guard] このステップが `occlusionFlip` の `visibilityGuardActive` 判定を通ったか
    /// (execute が StepOutcome.guardEntered に載せる)。**分母はここ** —— `visibilityGuardActive`
    /// が true でも tap 等のアクションは occlusionFlip を通らないので、そちらを分母にしてはならない。
    /// 足切り(型・ラベル・インク)で FM を呼ばずに降りた回も総数に入るよう、`occlusionFlip` の入口ガードを通った直後に立てる
    /// (それより後ろの早期 return では立て直さない)。observedCheckedThisStep と同じ受け渡し形
    var guardEnteredThisStep = false
    var visibilityEvalFacts = VisibilityEvalFacts()  // 直近の `occlusionFlip` の出口の事実(`visibilityVerdict` だけが読む)
    /// このステップの検証が、**画素に文字が描かれている**と確かめたか(テキストの可視性検証の合格のうち、文字の型のインク・
    /// OCR・FM が読めた回だけ)。描画崩壊の確かめ(`renderCollapseVerdict`)の義務を下ろす根拠。execute が毎ステップ false へ戻す
    var pixelsShowedTextThisStep = false
    /// このステップで Vision の待ち(`awaitReadableVision`)が上限まで読めずに尽きたか。失敗文の事実だけに使う
    /// (`visionWaitFact`)。execute が毎ステップ false へ戻す
    var readableVisionWaitRanOutThisStep = false
    /// 描画崩壊を確かめるか(Simulator の iOS だけ。FTRuntime が立てる。既定は確かめない)
    public var renderCollapseCheckEnabled = false
    /// フレームワークが替わったとき(`noteAppInFront`)に `renderCollapseCheckEnabled` を決め直す口。nil = 替えない
    public var renderCollapseCheckForFramework: ((AppUIFramework?) -> Bool)?
    /// 描画の状態(白紙・文字消え)を公表する口(FTRuntime が `DeviceScreenStateStore` へ繋ぐ)。nil = 公表しない
    /// (実機・dry-run)。引数 nil = 公表を消す。**赤にするかは `renderCollapseCheckEnabled` が決め、これは別**
    public var screenStatePublisher: (@Sendable (DeviceScreenState?) -> Void)?
    /// 画素で文字を確かめて公表を消した後か(検証のたびにファイルを消しに行かない)
    var screenStateConfirmedDrawn = false
    /// このシナリオの間に、画素で文字を確かめた検証が1度でもあったか(失敗文の「いつから」の語を分ける)
    var drawingConfirmedThisScenario = false
    /// 直近の可視性検証の `notRendered` の絵(赤が確定した時点で判定する = `publishScreenStateAfterNotRendered`)
    var lastNotRenderedFrame: (screenshot: Data, elements: [ElementInfo], screen: FTRect)?
    /// 直近の判定用の絵と、それにステータスバーが写る撮り方だったか(`judgmentCapture` だけが書く。`systemBarsDrawn(in:)` が照合する)
    var lastJudgmentCapture: (data: Data, systemBarsDrawn: Bool)?
    /// 直近の `renderCollapseVerdict` が公表した状態の注記(区切りの失敗ステップへ FTRuntime が載せる)
    public internal(set) var renderCollapseNotes: [StepNote] = []
    /// 赤にしない構成で見つけた崩壊の文(`renderCollapseVerdict` が nil を返す回のステップの説明に出す)
    public internal(set) var renderCollapseWarning: String?
    /// iOS の hideKeyboard が、背景を叩いても閉じないとき Enter まで送るか。DSL と `ft_batch` は送る(ユーザー決定)。`ft_hide_keyboard` は送らない ——
    /// エージェントは「閉じたい」だけで送信・検索を起こしうる(Return は欄の確定操作)。要るなら Enter を明示して送る
    public var hideKeyboardFallsBackToEnter = true
    /// iOS の hideKeyboard が、焦点の欄の無いまま残ったキーボードを、ホームへ出てアプリを前面へ戻して閉じるか(`closeStrandedKeyboard`)。
    /// 閉じることを明示的に求めた手だけ true。tap・type の途中で閉じる呼び手(MCP の closeKeyboardWithoutEnter)は false ——
    /// アプリを一瞬背面へ出す副作用(ロック画面・再生の停止など)を、頼まれていない手で起こさない
    public var hideKeyboardLeavesAppWhenStranded = true
    /// 直前のステップの hideKeyboard が閉じられず、木のどの欄もキーボードの焦点を申告していなかったか(ステップの入口で戻す)。
    /// 呼び手が「Enter なら閉じるかも」を勧めない材料
    public internal(set) var hideKeyboardLeftStranded = false
    /// `closeStrandedKeyboard` がホームへ出てから戻し終えるまでの間に投げたエラーの文へ足す事実(型だけでは、背面に残ったかもしれないと伝わらない)
    var leavingAppForKeyboard: String?
    /// スコープの照会(`scopedPresenceTree`)が最後に読んだ XCUITest の木が、テンキーの吹き出しだけだったときのその木(`KeypadPopover`)
    var keypadPopoverTreeThisStep: SnapshotResponse?
    /// 直前のステップの hideKeyboard が「キーボードが出ていなかった = 何も撃たなかった」で通ったか(ステップの入口で毎回戻す。iOS は実行機の確認・Android は
    /// `AppDriver.hideKeyboardIfShown` の答え。MCP の ft_hide_keyboard が
    /// 「送った」と言わずに済ませるため。DSL のレポートには出さない = 冪等の無操作に注記を付けない)。
    /// **文言の一致で見分けない**(注記を言い換えた瞬間に黙って「送った」へ戻る)
    public internal(set) var hideKeyboardFoundNoKeyboard = false
    /// 計測用: 緑の検証のたびに確かめる(`RenderCollapse.everyAssertionKey`。正常な画面での誤検知を数えるデバイス実行だけで使う)
    public var renderCollapseEveryAssertion = false
    /// 陽性対照: 判定の答えを崩壊に差し替える(`RenderCollapse.injectionKey`)
    public var renderCollapseInjected = false
    /// 画素で文字を確かめないまま緑になった検証(最後に確かめた後から)。空でなければ次の区切りで1回撮って確かめる
    var assertionsWithoutPixelProof: [String] = []
    /// このステップの assert が **SpringBoard 側の木**で解決したか(= シナリオ自身が
    /// システムアラートを検証している)。立っていれば SystemUIGate は緑を取り消さない ——
    /// 取り消すと `exist("許可しない")` のような、アラートを対象にした検証が一切書けなくなる。
    /// **executeAssert が毎ステップ false へ戻す**(立てっぱなしにすると次のステップが素通りする)
    var resolvedViaSystemUIThisStep = false
    /// exist/textIs 等の assert・tap/type/press 等のアクションが**成功時**に実際に照合した要素
    /// (execute が StepOutcome.resolvedElement に載せる)。observedCheckedThisStep と同じ受け渡し形
    /// (StepExecutor+Assert.swift の各 executeAssert* から書くため internal)。失敗時は立てない。
    var resolvedElementThisStep: ElementInfo?
    /// `select` が見えないと判定した要素(execute が StepOutcome.notVisibleSelection に載せる)
    var notVisibleSelectionThisStep: ElementInfo?
    /// スクロール探索が実際に撃ったスワイプ数(execute が StepOutcome.scrollSwipes に載せる)。
    /// recordedScrollSearchNote(StepExecutor+ScrollSearch.swift)が書く。
    /// resolvedElementThisStep と同じ受け渡し形
    var scrollSwipesThisStep: Int?
    /// このステップで撃った slowDrag の本数(execute が StepOutcome.slowDrags に載せる)。slowDrag が書く
    var slowDragsThisStep: Int?
    /// このステップの逆走査の本数と所要(execute が StepOutcome.reverseSweep に載せる)。走らなければ nil。reverseSweep が積む
    var reverseSweepSpentThisStep: ReverseSweepSpent?
    /// 直近の `slowDrag` が、始点が押せる要素の脇(`refusingStartBesidePressables`)で断って false を返したか。slowDrag の呼び出しごとに書き直す。
    /// 呼び手が「撃てなかった」のうち、別の経路(始点を確かめない払い)へ落としてはいけない断りを見分ける(再生ケース oi631)
    var slowDragRefusedBesidePressables = false
    /// このステップで、スワイプ/座標ドラッグ(`swipeWithFallback` / `dragWithFallback`)が正常に返った = 端末に届いた。
    /// 後続の読み取りが投げた失敗の配達の帰属に使う(`DriverError.afterDeliveredGesture`)。**立つのはこの2入口だけ**
    /// (タップ・入力は含めない = false は「届いていない」を意味しない)
    var gestureDeliveredThisStep = false
    /// このステップで立った機械可読な注記(execute が StepOutcome.notes に載せる)。
    /// アクション/検証のどの return 経路から立てても拾えるようインスタンスで持つ
    /// (scrollSearchNote / observedCheckedThisStep と同じ受け渡し形)。
    /// StepExecutor+Assert.swift からも書くため internal
    var noteCodesThisStep: Set<StepNote> = []
    var otherFieldWatch = OtherFieldLoss.Watch()
    /// この手で行の代わりに押した中のスイッチ(`NestedSwitch`)の ref。`lastInteraction.target` は名指した行のままなので、覆いの控えの照合に使う
    var nestedSwitchRefThisStep: Int?
    /// このステップの明示 scrollFrame を XCUITest の木で解いたときの元のセレクタ(DR-241)。step の側は `scrollFrameRect` に置き換わるので、
    /// 払うたびの「容器が消えたか」(`scrollFrameGone`)はこれで XCUITest の木を引き直す(同じ払う軸 `vertical` で選ぶ)
    var scrollFrameViaXCUITestTreeThisStep: (locator: FlowLocator, vertical: Bool?)?
    /// このステップで探索がモーダルの関所を外した(背面に届くと聞いた)ときのモーダルの枠。立っている間は払い(聞いた容器・帯を確かめた道筋)だけを撃ち、
    /// 座標ドラッグ(寄せ・逆走査・ヒント跳躍・空打ち・シートを広げる)は `dragWithFallback` が撃たない = どの矩形から組んだドラッグもシートを引かない。
    /// 立てるのは探索の関所(`modalGateRefusal`)だけ。消すのはステップの始めと、同じステップの次の探索の最初の読みでモーダルの申告が消えたとき
    /// (`reconcileLiftedModal`。枠が変わっただけなら新旧の枠の和で残す = 関所を通る前の寄せでも撃たない側)
    var liftedModalFramesThisStep: [FTRect]?
    /// このステップで、動いているページが止まるのを待った秒の合計(上限は `WebPageLane.motionLimitSeconds`)
    var webPageMotionSecondsThisStep = 0.0
    /// 関所を外したときに聞いた背面の容器の枠(同じステップの次の探索を同じ容器へ固定し直す・押さない判定をその容器の子孫に絞る)。消すのは上と一緒
    var liftedContainerFrameThisStep: FTRect?
    /// このステップの失敗の素性。**最初に立てたものを残す**(内側の救済経路が後から
    /// 別の理由で落ちても、読み手が知りたいのは最初に何が起きたか)
    var failureKindThisStep: StepFailureKind?
    /// このステップの判定の足跡(execute が StepOutcome.trace に載せる。上限は `StepTraceLimits`)
    var traceThisStep = StepTraceBuffer()
    /// このステップの対象を予備のドライバ(inapp-boost の XCUITest)の木で解決したか。主のドライバ(in-app)の ref 表に結びつく照会
    /// (`touchLands` の `axHit`)を、別の番号の木で引かないための印
    public internal(set) var actsOnFallbackTreeThisStep = false
    /// 塗り順の答え(DR-235)の控え。木の内容の署名(`ContentSignature.of`)ごとに1つ = 同じ木で2回聞かない(答えが nil でも控える)
    var paintRanksCache: (signature: String, answer: PaintRankAnswer?)?
    /// ブリッジの `/semanticsorder` の答えの控え(木の内容の署名ごとに1つ)。塗り順とダイアログの確かめが同じ木で2回聞かない
    var semanticsOrderCache: (signature: String, response: SemanticsOrderResponse?)?
    /// ブリッジが「VM サービスが無い」(`no-vm-service`。release のビルド・ログに URI が無い)と答えたアプリ(木の `sessionBundleID`)。
    /// そのアプリへは聞き直さない(聞くたびにブリッジが pidof と logcat を読む)。アプリを起こし直したら捨てる(`noteAppLaunched`。新しい pid は
    /// ログに URI を出し直す)
    var semanticsOrderUnavailableApp: String?
    /// 一時的な理由で答えられなかった木の署名 → 回数と最後の答え(`askSemanticsOrder`。2回続いた木へは聞き直さない)。
    /// 木ごとに持つ = `semanticsOrderCache` は1つの木しか持たないので、木が交互に替わると2回目を数えられず毎回締め切りを払う
    var semanticsOrderTransientMisses: [String: (count: Int, response: SemanticsOrderResponse?)] = [:]
    /// 足跡用: 直近のスクロール探索で最後に撃った1本の種類(`swipe` = 払い・`*-drag` / `*-swipe` = 寄せなどの回復)と、
    /// 内容が動いた容器。`runScrollSearch` の入口で捨てる。判定には使わない
    var scrollTraceLastSend = "none" { didSet { tagLastSearchGesture(scrollTraceLastSend) } }
    /// 探索の払いごとの記録(`StepExecutor+SearchGestureLog`)。nil = 記録していない(探索の外)
    var searchGestureLog: SearchGestureLogState?
    var scrollTraceContainer: FTRect?
    /// 判定そのものができなかった失敗(`failedWithoutKind`)で立つ。立っている間は素性を立てない
    /// = 結果 JSON の failureKind を欄ごと省く(「言えないときは省く」。出口の丸め `markFailure(.assertion)` も止める)
    var failureKindWithheldThisStep = false
    /// このステップで画像の判定(分類器・画像の照合)が最後に使ったスクリーンショット(`StepOutcome.evidenceImage` の元)
    var classifierScreenshotThisStep: Data?
    /// 通った単数の findImage / existImage が照合した絵。**次の1ステップだけ**持ち越し(入口で preceding へ移す)、
    /// そのステップが自分の証跡無しに落ちたら添える(`StepOutcome.evidenceSource`)。
    /// 照合が別の行を採った赤は続く検証(`existImage(…).idIs(…)`)で出るので、照合の絵はそこで要る(OI-198)
    var imageMatchScreenshotForNextStep: Data?
    var precedingImageMatchScreenshot: Data?

    /// このステップの可視性検証が最後に赤とした絵と要素の枠(`VisibilityFailureCrop`。切り抜くのは落ちたときだけ)
    var visibilityFailureThisStep: VisibilityFailureCrop?
    /// このステップで分類器の答えを使わなかった理由(`VisionClassifier.ClassifyError`。直近の1件)
    var classifierFailureThisStep: String?
    /// findImage / findImages が見つけた要素(`StepOutcome.imageMatches` の元)
    var imageMatchesThisStep: [FindImage.Match]?
    /// `StepOutcome.ambiguousMatchCount` の元(操作の対象を解決した時点で立てる)
    var ambiguousMatchCountThisStep: Int?
    /// `StepOutcome.ambiguousMatchReplaced` の元(`recordInteraction` が撃つ要素を決めた後に立てる)
    var ambiguousMatchReplacedThisStep = false
    /// `StepOutcome.absenceMatchedLocators` の元(notExist・countIs 0 が消えるのを待つ間に一致した候補)
    var absenceMatchedLocatorsThisStep: [FlowLocator] = []

    /// 天井の撮り直しで対象を拾ったステップの**後続読み**も天井にする per-step ラッチ。
    /// 立てるのは操作(StepExecutor+Actions)・割り込みの範囲・スクロール探索の撮り直し(Assert のループは
    /// ループ内 var で完結し、後続読みが無いので立てない)。寿命はステップ
    /// (execute(_:fingerprint:) の入口で false に戻す)。
    /// `AppDriver.raiseElementLimitOnNextSnapshot` は次の1回だけ効く one-shot なので、
    /// 立っている間は `freshSnapshot(_:)` および StepExecutor+Actions.swift の直呼び読みが
    /// **呼ぶたびに** arm し直す。StepExecutor+Actions.swift からも立てるため internal
    var elementLimitCeilingLatchedThisStep = false

    /// 注記の**表示文言と機械可読コードを同時に**足す。片方だけ足すと
    /// 「レポートには出ているのに集計に乗らない(逆も)」が起きるので、必ずこれを通す
    func note(_ code: StepNote, into parts: inout [String]) {
        noteCodesThisStep.insert(code)
        parts.append(code.text)
    }

    /// 失敗の素性を立てる。**上書きしない** = 最初の理由が残る(failureKindThisStep の doc)
    func markFailure(_ kind: StepFailureKind) {
        if failureKindThisStep == nil, !failureKindWithheldThisStep { failureKindThisStep = kind }
    }

    /// 期待と違ったのか見つからなかったのかを言えない失敗(木が天井でも切り詰められている・
    /// ブリッジが状態を返さない)。失敗のまま、素性だけを立てない(`.inconclusive` にすると run が緑になる)
    func failedWithoutKind(_ message: String) -> StepResult.Status {
        failureKindWithheldThisStep = true
        return .failed(message)
    }

    /// 実行機が知らない操作・検証・ジェスチャの名前(DSL と実行機の分岐の食い違い = fleetest 側の不具合)の失敗文
    static func unknownStepMessage(kind: String, name: String) -> String {
        "unknown \(kind): \(name) — this fleetest build does not implement it, so the step fails"
            + " instead of passing without doing anything. Update fleetest or report this as a fleetest bug"
    }

    /// 素性を立てつつ失敗を返す。`return .failed(…)` の形を保ったまま素性だけ足せる
    func failed(_ kind: StepFailureKind, _ message: String) -> StepResult.Status {
        markFailure(kind)
        return .failed(message)
    }

    /// このステップで閉じた割り込み(execute が記録の注記に載せる)。
    /// **1ステップにつき1回だけ**発火させるための状態でもある(閉じても消えない相手に対して
    /// アサーションのポーリングごとにタップし続けるのを防ぐ)。宣言の名前を閉じた順に1回につき1つ
    var interruptClosedKeys: [String] = []
    /// 次の数え直しを1回だけ見送る(ステップの前に閉じようとして消えなかった相手を、そのステップの入口でまた押さない)
    var keepsInterruptScopeOnce = false
    /// 閉じるボタンを押した事実を、整定の読みが投げても失わないように押した時点で知らせる口(`closeDeclaredInterruptionsBeforeResolving` だけが使う)
    var onInterruptionPressed: ((String) -> Void)?
    /// このステップの相手そのものを先に押した宣言の鍵(押した要素が、押す前の木でステップのロケータにも一致した)。
    /// 見つからない失敗(`.notFound`)のときだけ注記に出す。後から別の宣言が閉じても残すので別に控える
    private var interruptPressedStepTarget: String?
    /// 閉じる直前の木でこのステップの相手が解決でき、閉じて整定した木に居なくなった宣言の鍵(`closedWithInterruptionHint` が使う)。
    /// 検出の対象が残った回・整定した木が上限で間引かれた回は、一緒に消えたと言えないので控えない
    private(set) var interruptTookStepTarget: String?
    /// このステップのロケータ(代替を含む)。上の判定の材料
    private var interruptStepLocators: [FlowLocator] = []
    /// このステップで割り込みを閉じた回数(**宣言ごと**。上限は `InterruptDismissalLimit.maxPerStep`)
    private(set) var interruptDismissals: [String: Int] = [:]
    /// このスコープで閉じ、**検出の対象が木から消えたと確かめた**宣言の鍵(`InterruptHandler.key`)。押しても残った・
    /// 閉じた後の画面にも検出の対象がある・届いたか分からない相手は入らない。押す前に自分で消えた相手は入る
    public private(set) var goneInterruptionKeys: Set<String> = []
    /// 注記用の合計(複数の宣言が発動したときも「何回閉じたか」を1つで言う)
    var interruptDismissalTotal = 0
    /// 送らずに断られた入力を、割り込みを閉じて送り直したか(`sendingToFocusedField`)。失敗の注記が「送り直していない」と言わないため
    var resentRefusedInputThisStep = false
    /// 直前に閉じた割り込みの detect(閉じた直後にまた一致したかを見る)
    var lastDismissedInterrupt: String?
    /// 閉じたのに消えない相手を諦めたか(注記に残す)
    private(set) var interruptStuck = false
    /// 検出は当たったのに dismiss が解決できず閉じられなかった宣言の detect(失敗したときだけ注記に出す)
    private var interruptDismissUnresolved: String?
    /// このスコープで、閉じるタップが届いたか分からないまま失敗した割り込み(検出の要約と失敗)。撃ち直さない(DR-136)ので、
    /// 条件判定はこれが立っていたら「無い」と言わず判定できないとする(覆いが残っているかもしれない)
    public private(set) var interruptDismissUncertain: (key: String, error: String)?
    /// このスコープで、閉じるボタンをどのブリッジでも押せず(何も送っていない)残った割り込み。条件判定はこれも「判定できない」にする
    private(set) var interruptLeftOpen: (key: String, error: String)?
    /// 閉じるボタンに触れる部分が無く、押さずに残している割り込み(注記用。後の読みで閉じた・消えたら nil)
    private var interruptNotPressed: (key: String, reason: String)?
    /// 閉じるボタンの中心以外を押した等の事実(注記用)
    private var interruptPressNotes: [String] = []
    /// 押せる部分が無いと読んで、落ち着いた木で選び直した割り込み(1スコープに1回だけ読み足す)
    private var interruptRereadKeys: Set<String> = []
    /// キーボードの下の閉じるボタンを要素へ直接押そうとして、何も送らずに断られた割り込み
    var interruptDirectPressRefused: Set<String> = []

    /// 条件判定の読みが打ち切られて天井で撮り直したか(このスコープの次の周は最初から天井で読む)
    var conditionReadNeedsCeiling = false

    /// `interruptLeftOpen` の相手がこの木にまだ写っていれば返す(自分で消えた後は判定できる)
    public func interruptionLeftOpen(in snapshot: SnapshotResponse?) -> (key: String, error: String)? {
        guard let left = interruptLeftOpen, let snapshot,
              interruptHandlers.contains(where: { $0.key == left.key && $0.matchDetect(in: snapshot) != nil }) else { return nil }
        return left
    }

    /// 直前の「画面を変えるはずの操作」の記録。**失敗の診断にだけ使い、判定は変えない**。
    ///
    /// タップは 200 を返しても黙って飲まれることがあり(座標が容器の外・容器が最初の1タッチを吸う・
    /// 到達しない)、そのとき落ちるのは2ステップ先の検証なので原因が遠い。ここに操作直前の木を
    /// 置いておき、**失敗した側が既に持っている木と比べる**ことで「あの操作で画面が1ピクセルも
    /// 変わっていない」を証跡として出せる。
    ///
    /// **追加のスナップショットは撮らない**のが要件(実行中に I/O を足すとタイミングが変わって
    /// 事象そのものが消える。docs/verification/judgment.md「Compose の探索直後タップ」の heisenbug)。
    /// 署名の生成も**失敗したときだけ**行う(正常系はフィールドを持ち回るだけ)。
    struct LastInteraction {
        /// 失敗文言に出す操作の呼び名(例: `tap "#row_30"`)
        let description: String
        /// 操作の**直前**に解決で使った木の要素列(比較の基準)
        let before: [ElementInfo]
        /// タップ点を取り得る「手前の別要素」(pointIsTakenByFrontElement と同じ規則)。
        /// **これ単独では注記にしない** —— 画面外要素の frame が容器原点へクランプされる
        /// フレームワーク(実測: XCUITest の UITableView は未実体化行のラベルまで同一座標で返す)が
        /// あり、正常なタップでも普通に非 nil になるため。無変化と同時に成立したときだけ添える
        let pointTakenBy: ElementInfo?
        /// **タップした要素そのもの**(タップ時点の frame を含む)。失敗した側の木で同じ要素を
        /// 探し直し、**あの後どれだけ動いたか**を出すのに使う。
        /// これが「座標が古くなった」と「本当に無反応だった」を分ける唯一の材料
        let target: ElementInfo
        /// 撃つ前に対象の中心へ覆いが重なっている疑いがあったときの覆いの名指し(`coveredTouchPlan` が控える)。
        /// 後続のステップが赤になったときだけ失敗の文言に出す(緑では黙る)
        var coverSuspect: String?
        /// 名指しを抑えた(`OccluderNaming`)疑い・手前の要素があったか。**案内を出す場面になったときだけ**注記
        /// `occluderNamingSuppressed` にする(記録の時点で付けると、何も出さない緑の手にも付く)
        var coverSuspectSuppressed = false
        /// 複数一致で押せない型を先頭に撃っていたときの事実(`AmbiguousMatch.unpressableFact`)。後続の検証が赤で、画面が変わらなかったときだけ失敗文に出す
        var ambiguousUnpressableFact: String?
        /// 撃つ時点で中心がシステムの浮いた窓の下だった。画面が変わらなかった失敗文にだけ添える(失敗時には窓はもう閉じていることがある)
        var underSystemWindow = false
        /// 撃つ前の AX 当たり判定(`TouchLandsResponse.axHit`)が対象の系列の外の要素を答えたときの名指し。警告だけ(`coveredTouchHint`)
        var axHitSuspect: String?
        var pointTakenSuppressed = false
        /// `fired` 後の読みが `before` と署名の違う木を1度でも見た = 「全く変えなかった」と言わない。撃つ前の読みでは立てない
        var fired = false, treeChangedAfterFire = false
    }

    /// 直前の操作(tap / 長押し)の記録。**読むのは失敗文言の組み立てだけ**。
    /// StepExecutor+Assert.swift の各失敗経路から読むため internal
    var lastInteraction: LastInteraction?
    /// 容器の寄せの記録(`StepExecutor+ContainerNudge`): このステップ / 前のステップまで(入口で繰り越す)/ 入口で有効だった分
    var nudgeThisStep: ContainerNudge?, nudgeFromPrecedingStep: ContainerNudge?, nudgeInForceThisStep: ContainerNudge?

    /// 画面を移す DSL コマンド(back・home・launchApp 等。executor の execute を通らない)の前に呼ぶ。直前の tap の前の木は
    /// 移った後の木と比べても tap の話にならない(back で tap の前の画面へ戻ると「tap は画面を変えなかった」と誤って言う)。
    /// **確定済みの `unchangedEarlierTaps` は残す**(次の木と比べて既に画面が変わらなかったと分かった事実)
    public func forgetLastInteraction() {
        lastInteraction = nil
        tapAwaitingNextTree = nil
        typedOverLeftover.value = false
    }
    /// 直前(画面を移すコマンドの後)に撃った tap 系の記録が残っているか。失敗したステップが何も撃っていなくても、その前の tap が前面の窓に
    /// 吸われた可能性は残る(`FTDriveCore.handleFailure`)。**`lastInteraction` だけでは足りない**: tap のステップは入口で前の tap を
    /// `tapAwaitingNextTree` へ移して `lastInteraction` を捨てるので、解決できず落ちた tap では前者にだけ残る。
    /// 画面を動かす別の操作の入口は両方捨てる(その操作が撃っていれば、失敗の側の「撃った」で扱う)
    public var hasPrecedingTapInteraction: Bool { lastInteraction != nil || tapAwaitingNextTree != nil }
    /// **tap が続いたとき、前のタップの記録を次のタップの解決まで持ち越す**入れ物(`executeAction` の入口で
    /// 移し、`recordInteraction` で次のタップの解決に使った木と比べて確定させる)。
    /// 直前 1 件だけだと、`tap(効かなかった) → tap(画面を変えないのが正常)→ 検証` で後者を名指しし、
    /// 本当に効かなかった前者が消える(E2E-iOS S0020 の `#btn_request_photos` →
    /// `#btn_freeze_3s`。この並びでは失敗すれば必ず freeze_3s を名指しし、情報になっていなかった)
    var tapAwaitingNextTree: LastInteraction?
    /// この tap の手の直前の tap が解決に使った木(撃つ前)。`PresentedOverlayTapWait` が「出てきたばかり」を見る材料
    var previousTapTree: [ElementInfo]?
    /// 次のタップが解決に使った木と比べて**画面が変わっていなかった**と確定した、それより前のタップ
    /// (古い順の呼び名)。tap / select 以外の操作が走ったら捨てる(`lastInteraction` と同じ「直前」の意味)。
    /// 追加の撮影はしない(比べるのは既に持っている木だけ)
    var unchangedEarlierTaps: [UnchangedTap] = []
    /// 無変化と確定した tap の呼び名と、その tap の時点の木の `ContentSignature.of`。失敗側の木がこの署名と違えば、
    /// その tap の後に画面が変わった(遅れて効いた)ので失敗文に挙げない(`stillUnchangedEarlierTaps`)。
    /// **呼び名の辞書にしない**: 同じ呼び名の tap が2回あると上書きされ、撃ち直しの退避・復元(StaleRef)も辞書だけ戻らない。
    /// 読みは足さない(失敗側が既に持つ木と比べるだけ)
    struct UnchangedTap: Equatable {
        let description: String
        let signature: String
    }
    /// この手の入口で控えた、まだ比べていない直前の tap と確定済みの無変化の tap(`unresolvedActionTapHint` だけが読む)。
    /// 入口はタップ以外の手で上の記録を消すので、消す前に控えないと解決できなかった失敗で名指しできない
    var tapEvidenceAtEntry: (pending: LastInteraction?, earlier: [UnchangedTap]) = (nil, [])
    /// 持ち越す件数の上限(同じ画面でタップを連打する台本で失敗文言が伸び続けないため。
    /// 実例の S0020 は 1 件で足りる)
    static let unchangedEarlierTapsLimit = 3
    /// 直近の `back()` が撃たれた直後のステップ数(`FTDriveCore.stepCounter` の値)。次のステップがまた `back()` のとき、
    /// 読む前に木の整定を待つ印(`BackEffect.shouldSettleBeforeRead`)。DSL の back() だけが書く
    public var backFiredAtStepCount: Int?
    /// **素取得の木が、既に見た迂回の木より古いかもしれない**まま、次のロケータ操作がまだ木を撮っていない。
    /// 立っている間は、次の操作の対象解決の 1 枚だけ **キャッシュを迂回して撮る**(`.afterOwnMove`)。
    /// Android の `refresh()` はキャッシュを更新しないので、迂回して新しい木を見た直後の素取得は
    /// 古い座標を返す。立てるのは2つ: ①画面を動かした(settledSignature を通った。Pixel 3a 実測:
    /// scrollToTop → exist ×2 → tap が 212px ずれた位置に当たる)②**待つ間の読み直しで迂回した**
    /// (`markRepollBypassed`。exist が迂回の周で成立 → 次の tap が素取得で兄弟の古い位置を叩く。
    /// E2E-CMP 09 S0010 の `#btn_async_reset` が実機 Android で 8/9)。**消費する読み自身では立て直さない**
    /// (立て直すと以後の操作が全部迂回する)。exist / textIs は座標を使わないので消費しない
    var nextResolveBypassesCache = false
    /// 直近の `settledSignature` が2枚続けて同じ署名を見たときの木(見なかった・打ち切った回は nil)。次のステップへ渡すかは呼び手が決める
    var lastSettleEvidence: SettledTreeCarry?
    /// 直前の操作の後の整定が2枚続けて同じと見届けた木(MCP の snapshotAfter の最初の読みに使う)。動き続けた・動きが閾値の内で残った回は nil
    public var settledTree: SnapshotResponse? { lastSettleEvidence?.snapshot }
    /// **この読みがステップの最後のデバイスとのやり取りである呼び手だけが呼ぶ**(後に操作を撃つ呼び手が呼ぶと、次のステップが操作の前の木で解決する)。
    /// 渡すのは直前の `settledSignature` が静止を見たときだけ
    func carrySettledTreeToNextStep() {
        guard carriesSettledTreeBetweenSteps else { return }
        settledTreeCarry = lastSettleEvidence
    }
    /// **持ち越しを使う実行器だけが true にする(既定 false)**。true にしてよいのは、ステップの間に呼び手が自分でデバイスを読まない・撃たない
    /// 実行器だけ(ref は最後に撮った木の中でだけ有効 = 間の読みが ref の表を作り直すと、持ち越した木の ref は別の物を指す)。
    /// 今は MCP の ft_batch だけ。DSL は `performCustom`・`ifCanSelect`・back/home 等がステップの外でドライバを直接呼ぶので使わない(DR-351)
    public var carriesSettledTreeBetweenSteps = false
    /// `waitSeconds:` 付きの操作の相手が無く、同じ文字を出している空の入力欄がある画面が、この秒数変わらなければ待ちを終える。
    /// nil = 上限まで待つ(DSL は nil のまま。待ちの長さで緑が赤に変わるのを避ける)。値と判定は MCP が渡す(DR-379)
    /// `applies` = その欄で待ちを終えてよいか(候補のロケータの全部と、いまの木を渡す)
    public var placeholderWaitCutoff: (seconds: Double, applies: ([FlowLocator], SnapshotResponse) -> Bool)?
    /// このステップの待ちを `placeholderWaitCutoff` で終えたときの、終えるまでの秒数(失敗文に出す)
    var placeholderWaitStoppedAfter: Double?
    /// 次に撃つ手も setPickerValue か(ft_batch が手ごとに置く。既定 false = DSL は使わない)。true の iOS の setPickerValue は落ち着き確認を
    /// 省く(次の手が自分で木を読んで解決する。最後の手の後は今どおり確かめる)。iOS は値を直接置く(1段ずつ送らない)ので隣の輪を
    /// 繰る心配が無く、Android は送った段の後に必ず読む(`PickerCarryRepair`)ので省かない
    public var nextStepSetsPicker = false
    /// 落ち着き確認を省いた前の手(setPickerValue)の撃つ前の木。次の setPickerValue は解決の木の輪の並び(枠)をこれと比べ、違えば
    /// 落ち着いてから解決し直す(止まり切る前の木で序数 `.pickerWheel[n]` が別の輪を指さない)。ピッカー以外の手の入口で捨てる
    var pickerDeferredTree: [ElementInfo]?
    /// 落ち着き確認を省いて続いたピッカーの手の、最初の手の撃つ前の木と、途中の手が合わせた輪(最初の木の座標)と頼んだ値。最後の手(確かめる手)が
    /// 連続の間の輪の変化を言うのに使う(省いた手は自分の後の変化を見ないので、黙って消さない。`PickerValueMatch.runWheelChanges`)
    var pickerRunBaseline: (tree: [ElementInfo], set: [(frame: FTRect, value: String)])?
    /// 前のステップの最後の `settledSignature` が静止を見た木(`carrySettledTreeToNextStep` が置く)。**次のステップの解決の1枚に使う**(読み直すと静止を確かめた直後の同じ木を
    /// もう1回撮るだけ = XCUITest で1回 0.17〜0.5 秒)。使ってよいのは①次のステップが `executeStep` の入口で受け取った(検証を含め、間にステップが挟まらない。
    /// 受け取りは `settledTreeCarryThisStep`)②システムの UI が覆っていなかった(`waitOutSystemUI` が閉じた・待った木は古い)③探すためのスクロールをしていない
    /// ④入口までの経過が静止を見た2枚の間隔(`stableFor`)以内 = 同じ長さの静止を見た根拠の内(呼び手が間で寝ていれば読み直す)。
    /// 起動直後の配置待ち(`pendingLaunchSettle`)と、この1枚より上限を上げた読み(`elementLimitCeilingLatchedThisStep`)にも使わない(DR-351)
    var settledTreeCarry: SettledTreeCarry?
    /// このステップが入口で受け取った持ち越し(`executeAction` の解決が1回だけ取り出す = 撃ち直しの2回目は読み直す)
    var settledTreeCarryThisStep: SettledTreeCarry?
    /// このステップで `waitOutSystemUI` がシステムの UI に覆われていると見た(`settledTreeCarry` の②)
    var systemUICoveredThisStep = false
    /// 前面のシステムアラートと対象の関係(`waitOutSystemUI` の①と `adviseUnregisteredSystemAlert` が書く)。撃ち直しの回ごとに聞き直す(入口で下ろす)
    var frontAlertTarget: FrontAlertTarget = .none
    /// 画面を動かす操作(`StepAction.mayChangeScreen`)が成功した後、**次のアサーションの最初の1読み**を迂回にする印
    /// (`assertionSnapshot` が消費する)。`nextResolveBypassesCache` と別なのは、あちらはアサーションが消費しない(座標を使わない)ため、
    /// 流用すると操作の後の全アサーションが毎回迂回してしまうから
    var assertionReadAfterOwnMove = false

    /// 待つ間の読み直しで実際に迂回したら呼ぶ(nextResolveBypassesCache の ②)
    func markRepollBypassed() {
        nextResolveBypassesCache = true
    }
    /// **直前のアクションが tap だったときの対象**(`type`(セレクタ無し)の焦点救済に使う)。
    /// `lastInteraction` は次のアクションの入口で捨てられるので流用できない。
    /// tap 以外のアクションが走ったら捨てる = 「直前」の意味を保つ(`executeAction` の入口)
    var lastTapTarget: ElementInfo?
    /// このステップが始まる前の `lastTapTarget`(入口で `lastTapTarget` を捨てる前に控える)。ロケータ付きの type / clearInput が
    /// 「直前の tap が叩いた欄」を知るのに使う(`InputFocusRescue.tapFocusedIt`)
    var tapTargetBeforeThisStep: ElementInfo?
    /// このステップが始まる前の、tap のステップが叩いた要素だけ(type / clearInput が触った欄は含めない)
    var tapStepTargetBeforeThisStep: ElementInfo?
    /// 撃つ前の当たり判定が「本物のタッチは対象でなく別の要素に届く」と答えた対象の ref とその要素の名指し(`touchLandsOnElementAtCentre`)。
    /// `coveredTouchPlan` が毎回置き直し、ref の tap が in-app で押さずに本物のタッチへ回す
    var realTouchElsewhereThisStep: (ref: Int, landed: String)?
    var scrollSearchOutsideFrame: String?  // ScrollSearchResult.seenOutsideScrollFrame へ写す、直近の読みの控え
    /// 直近のスクロール探索で、覆いの下に潜ったまま見つかった対象の覆いの名指し / 最後の周で木に居て中心が画面の外だった対象の枠と画面(失敗文に足す)/ 探索の始めに開いていたモーダルとそのときの木(外した要素あり。`modalGone` の基準。足跡は上限で古いものから捨てるので判定に使わない)/ Android の同じ基準(`AndroidSearchCover`)/ 申告の無い iOS の木(XCUITest)のシートの暗幕(`SheetScrim`)/ 探索の始めの木に送れる一覧があったか(無ければ「scrollFrame: で名指せ」を言わない)。どれも探索の入口で捨てる
    var scrollSearchBuriedCover: String?, scrollSearchOffscreen: (frame: FTRect, screen: FTRect)?, modalAtSearchStart: (scope: ModalScopeCover, elements: [ElementInfo])?, androidCoverAtSearchStart: AndroidSearchCover?, scrimAtSearchStart: ElementInfo?, searchOpenCover: OpenCoverContent?, searchStartTreeHasList = true
    /// 直近のスクロール探索で、覆いの正体が外側の一覧による見切れ(`TapTargetGeometry.clippedByOuterScroller`)だったか / 対象を窓の外に持つ横の棚のセレクタ(探索中の木で見た。失敗時の木には居ないことがある)。探索の入口で捨てる
    var scrollSearchBuriedByOuterList = false, scrollSearchTargetShelf: String?, scrollSearchUnderKeyboard = false, scrollSearchOnlyAreaSwept: FTRect?
    /// 直近のスクロール探索の回ごとの事実(対象が木に居たか・枠・見つかったにしなかった理由)。探索の失敗文の末尾に出す(測る口)。探索の入口で捨てる
    var scrollSearchTrace: [String] = []
    /// 直近のスクロール探索で、相対セレクタの相手が画面に固定で浮いた物だったか(`RelativeTargetDrift`)。探索の入口で捨てる
    var scrollSearchRelativeDrift = RelativeTargetDrift()
    /// 直近のスクロール探索で、見切れの寄せの直後に対象が木から居なくなった(`clipRecoveryTargetVanished`)。探索の入口で捨てる
    var scrollSearchClipRecoveryVanished = false
    /// 直前の type / clearInput が叩いた欄(`InputFocusRescue.tapFocusedIt` の priorTap に使う)。次の手の入口で捨て、type / clearInput が撃つ直前に立て直す
    var lastFieldTouchTarget: ElementInfo?
    /// 直前のステップが type(改行なし)で打った欄。**間に画面へ触る操作が1つも無い間だけ**生きる(ロケータなしの type は保つ・それ以外の
    /// 操作は捨てる。hideKeyboard は焦点を動かさないので保つ)。ロケータなしの type の事後の照合が「焦点を保ったままの追記」と言う根拠
    var lastTypedField: ElementInfo?
    /// 直前の type が、前の中身を消せずに残した(`TypeClearFirstScope.leftoverSeen`)。立っている間は Enter を送らない
    /// (pressEnter・hideKeyboard の最後の手段・追記の改行)。
    /// 画面へ触る操作・欄を置き換える type・画面を移すコマンドが捨てる(追記・hideKeyboard・検証は、残った中身も焦点も変えない)
    public let typedOverLeftover = LockedValue(false)
    /// 直前の type が入れた文字(`typedOverPreviousType` の注記の根拠)
    var typedTextMemory = TypedTextMemory()
    /// このステップが始まる前の `lastTypedField`
    var typedFieldBeforeThisStep: ElementInfo?
    /// 直前に叩いた欄(`tapTargetBeforeThisStep` = `lastTapTarget` か `lastFieldTouchTarget`)を叩く直前の木(`InputFocusRescue` の `before`)。
    /// **どちらかを立てる所は必ず一緒に立てる** —— 無いと id も一意な名前も無い欄が動いた回に、叩いた時点の枠へ来た隣の欄へ打つ
    var tapTreeForRescue: [ElementInfo]?
    /// 直前に叩いた欄を叩いた後に type が成功したか(`InputFocusRescue.place`)。立てるのは操作が成功した所の1箇所
    /// (`executeActionRetryingUndelivered`)、戻すのは入口で `lastTapTarget` を捨てる所
    var typedSinceTap = false

    /// 直前の `type` の成否に関わらず、**次のロケータ操作(tap 等)の解決で1回だけ**
    /// 「打つ前後でキーボードが動いたか」を確かめる印。`case "type"` と `tap(入力欄)`→`type` の
    /// 焦点救済の両方が、成功した type の直後にこれを立てる。
    ///
    /// **「打った後」の観測は読み返し(`verifyTypedText`)に頼らない** —— 読み返しが走るのは
    /// `AppDriver.verifiesTypedText == false`(in-app ブリッジ)のときだけで、実機(xcuitest
    /// ブリッジ)は `verifiesTypedText == true` なので読み返し自体を通らない
    /// (.claude/rules/executor.md「type の読み返しの有無はドライバの能力」)。
    /// 実測したバグは iPhone 13 実機(XCUITest ブリッジ)で起きており、読み返しの木に頼る実装は
    /// **この経路を1度も検知できない**。**「打った後」は次のステップが解決のために
    /// どのみち撮る最初の `freshSnapshot` に譲る**ことで、読み返しの有無・ブリッジに依存しない
    /// (StepExecutor+Actions.swift の消費側 doc 参照)。
    /// **nextResolveBypassesCache と同じ「1回で消費」規律**。立っていても、その1枚で
    /// キーボードが動いていなければ**追加コストはゼロ**(比較だけ)——動いていたときだけ
    /// `settledSignature(phase:)` で収束を待つ。iOS 実機を LAN(往復48ms)で回した実測:
    /// WebView の `type` → 116〜134pt の押し上げの最中に次の `tap` が解決し、
    /// 押し上げ前の座標を撃って別要素に当たった(E2E-iOS S0010・11 本中 5 本)
    /// 値がある = 印が立っている。立てる経路(type の3経路・`carryPendingTypeKeyboardCheck`・欄への tap)は丸ごと作り直し、
    /// 下ろすのは消化(`consumePendingTypeKeyboardCheck`)と `clearTypeKeyboardMarks` だけ
    var pendingTypeKeyboard: TypeKeyboardMark?
    struct TypeKeyboardMark {
        /// `type` の直前(実際に打つ直前)に撮ってあった木の `keyboardFrame`(消費側が「打つ前」として読む)
        let keyboardBefore: FTRect?
        /// 直前の `type` の本文が改行で終わったか(= Enter でキーボードを閉じうる。`keyboardHiddenAfterType` が読む)。
        /// 印が立っている間の pressEnter も true にする(`executeDirectPressEnter`)
        var endedWithNewline: Bool
        /// 印を立てたのが type でなく欄への tap(`armKeyboardAppearanceWaitAfterFieldTap`)のとき true。
        /// 待ち切った回の注記を `keyboardNotShownAfterTap` にする(type を撃っていないのに after-type と言わない)
        let followsFieldTap: Bool
    }
    /// launch 系の直後に立ち、**次のロケータ操作の解決の前に1回だけ** `settledSignature` で木の静止を待つ
    /// (StepExecutor+Actions.swift の消費側)。起動直後の画面は最初の1枚の後で配置が動くことがある
    /// (実測 E2E-RN の Android・データ消去後の起動: 最初の1枚は上端の余白が無く、約 0.2 秒後に全体が
    /// ステータスバーの高さ 142px ぶん下がる = ずれる前の木で解決した `#nav_scroll` の中心が、すぐ上の
    /// `#nav_gesture` に当たった)。Android の tap(ref:) はブリッジが**直前の木の中心**を撃つので、ずれの後の
    /// 木で解決し直す以外に防げない。費用は静止した画面で約 130ms(起動1回につき1度だけ)。
    /// **確実ではない** —— ずれる前の配置が静止判定の窓(2 枚)より長く続けば、静止と見て通る
    var pendingLaunchSettle = false

    /// **Android の `hideKeyboard` の後、次のロケータ操作の解決で木のキーボードが消えるまで待つ上限(秒)**。
    /// 立てるのは hideKeyboard の成功時だけ・消費は次のロケータ操作の最初の解決で1回(pendingTypeKeyboard と
    /// 同じ規律。exist / textIs は自分で待つので消費しない)。木にキーボードが無ければ追加の費用はゼロ。
    /// 実測(Pixel 3a・Android 12・Flutter): 入力欄の外を叩いて IME が閉じ始めると dumpsys は即
    /// 非表示(= hideKeyboard は何もしない)だが、a11y の木は **約 5.4 秒** キーボードを申告し続け、その間
    /// 下端のタブバーを `isVisibleToUser = false` で落とす(refresh しても同じ)。次の tap は既定の解決の
    /// 待ち(約 0.7 秒)で「cannot resolve」になった。Pixel 4a(Android 13)は 0.32 秒で戻る。
    /// **iOS では立てない**(閉じられない種類のキーボードが正当に残り、毎回上限まで待つことになる)
    var pendingHideKeyboardWait: Double?

    /// `KeyboardWait.appearSeconds` を待ち切ってもキーボードが木に出なかった印(`keyboard-appeared-late` の数え用)。
    /// 以降のロケータ操作の解決の木でキーボードが出ていたら注記を立てて消す。次の type の消費時にも消す。
    /// シナリオ(StepExecutor)をまたいで持たない
    var keyboardWaitExhausted = false
    /// 打った後に上限まで待ってもキーボードが現れなかった(ハードウェアキーボード等)と観測済みか。
    /// `KeyboardWait.shouldAwaitAppearance` の iOS・申告なしの待ちを止める。現れたら戻す。MCP は ft_batch のたびに executor を
    /// 作り直すので、前後で受け渡す(`carryPendingTypeKeyboardCheck`)
    public var keyboardKnownAbsent = false

    /// MCP の ft_type が立てた「出現待ち」の印を、新しく作った executor の最初のロケータ操作の解決へ引き継ぐ
    /// (印を持たない executor が打った直後の上がる途中の木で欄を解決し、上がってきたキーボードの上のボタンを押した)
    public func carryPendingTypeKeyboardCheck(keyboardBefore: FTRect?, typedNewline: Bool) {
        pendingTypeKeyboard = TypeKeyboardMark(keyboardBefore: keyboardBefore, endedWithNewline: typedNewline, followsFieldTap: false)
    }

    /// `tap(入力欄)` → `type(文字列)` の焦点救済(`retypeTargetIfUnfocused`)が内部で撮った
    /// snapshot の keyboardFrame(= 打つ前の状態)。戻り値の型(`ElementInfo?`)を変えずに
    /// 呼び出し元(`TypeKeyboardMark.keyboardBefore` の書き手)へ渡す橋渡し。呼び出し元は救済が
    /// 非 nil を返した直後にだけ読む
    var retypeRescueKeyboardFrame: FTRect?
    /// 同じ救済が撮った木(= 打つ前の木)。読み返しの「アプリが消費した」の判定の基準(`verifyTypedText` の consumptionBaseline)
    var retypeRescueTreeBefore: [ElementInfo] = []

    /// 中心を ref で押す代わりに XCUITest が申告した可視域を押したときの注記(`DeclaredVisibleFrame.lastResortTapRect`)
    static let declaredVisiblePartNote = "tapped the part XCUITest reports as visible (the frame's centre is cut off by what contains it)"

    /// tap の中心の分岐で、ref の代わりに申告の可視域を座標で押す(帯は容器の推測で見えている部分を押す分岐と同じ `bandClearedTap` で避ける。MCP は下端の帯だけ = 推測の分岐と同じ)。返すのは注記。
    /// **座標で撃つので ref の鮮度の断り(stale-ref)は効かない**(容器の推測で見えている部分を押す分岐と同じ)・呼び手は tap(ref:) の後の値(`lastTapDelivery` 等)を読まない
    func tapDeclaredVisiblePart(_ part: FTRect, snapshot: SnapshotResponse, driver acting: AppDriver) async throws -> String? {
        let band = await bandClearedTap(for: part, snapshot: snapshot)
        let fellBack = try await tapPoint(x: part.centerX, y: band?.y ?? part.centerY, via: acting)
        return Self.joinNotes(Self.declaredVisiblePartNote, band?.note, fellBack)
    }

    /// 見えている部分が床に届かず撃たなかったときの失敗文。数値は木の単位(iOS=pt / Android=px)
    static func thinVisibleSliverMessage(_ step: FlowStep, thin: (visible: Double, floor: Double)) -> String {
        func n(_ v: Double) -> String { String(format: "%g", (v * 10).rounded() / 10) }
        return "did not tap \(step.locatorSummary): only \(n(thin.visible)) of the target is visible inside its scroll container"
            + " (the minimum is \(n(thin.floor)), in the snapshot's units), and its centre falls outside the container,"
            + " so a tap would land outside the list. Scroll the target further into view first"
    }

    /// 飲まれたタップの証跡を採る(LastInteraction 参照)。**追加のスナップショットは撮らない** ——
    /// 解決に使った木をそのまま基準にする。前面要素の判定も同じ木の上の計算だけ
    func recordInteraction(step: FlowStep, element: ElementInfo, in snapshot: SnapshotResponse) async {
        // 前のタップの確定。**同じタップの中で基準を取り直す**(liftCoveredTarget)2 回目は
        // 持ち越しが既に空なので比べない
        if let earlier = tapAwaitingNextTree {
            tapAwaitingNextTree = nil
            if !earlier.treeChangedAfterFire, ContentSignature.of(earlier.before) == ContentSignature.of(snapshot.elements) {
                unchangedEarlierTaps.append(UnchangedTap(description: earlier.description,
                                                         signature: ContentSignature.of(earlier.before)))
                unchangedEarlierTaps = Array(unchangedEarlierTaps.suffix(Self.unchangedEarlierTapsLimit))
            }
        }
        tapTreeForRescue = snapshot.elements
        // ブリッジは ref を frame の中心へ解決する(iOS/Android とも)。同じ点で判定する
        var taker = FrontElementAtPoint.frontElementTakingPoint(
            x: element.frame.centerX, y: element.frame.centerY,
            of: element, in: snapshot.elements)
        var takerSuppressed = false
        if let front = taker {
            // 撃つ前の木 = ブリッジの直近の木なので聞いてよい(DR-235)。奥と答えたら同じ点の他の候補で見直し、全部が奥なら奪う相手ではない
            let candidates = FrontElementAtPoint.elementsTakingPoint(x: element.frame.centerX, y: element.frame.centerY,
                                                      of: element, in: snapshot.elements)
            let naming = await resolvingPaintOrder(snapshot, fetch: true, { $0 }, suppressed: { naming in
                naming.reconsideredCover(front, target: element, candidates: candidates)
                    .map { !naming.mayName($0, element) } ?? false
            })
            let reconsidered = naming.reconsideredCover(front, target: element, candidates: candidates)
            if let reconsidered, naming.mayName(reconsidered, element) {
                taker = reconsidered
            } else {
                taker = nil
                takerSuppressed = reconsidered != nil
            }
        }
        lastInteraction = LastInteraction(
            description: "tap \(step.locatorSummary)",
            before: snapshot.elements,
            pointTakenBy: taker,
            target: element)
        lastInteraction?.pointTakenSuppressed = takerSuppressed
        lastInteraction?.underSystemWindow = OverlayWindowOcclusion.forNote(snapshot).isUnderSystemWindow(element)
        if ambiguousMatchCountThisStep != nil, let locator = step.locator {
            ambiguousMatchReplacedThisStep = !AmbiguousMatch.pressedIsFirstMatch(locator, pressed: element, in: snapshot.elements)
        }
        lastInteraction?.ambiguousUnpressableFact = ambiguousMatchCountThisStep.flatMap {
            AmbiguousMatch.unpressableFact(count: $0, pressed: element, replaced: ambiguousMatchReplacedThisStep)
        }
    }

    /// 撃つ前の重なりの疑いを、この手の操作の記録(`lastInteraction`)に控える。記録が別の要素のもの(この手が記録を
    /// 作らない操作)なら控えない = 別の手の失敗に紐づけない
    func noteCoverSuspect(_ cover: String, for element: ElementInfo) {
        guard interactionIsFor(element) else { return }
        lastInteraction?.coverSuspect = cover
    }

    /// 操作の記録がこの要素のものか(中のスイッチへ移した手は、記録が外側・撃つのが中)
    func interactionIsFor(_ element: ElementInfo) -> Bool {
        guard let target = lastInteraction?.target else { return false }
        return target.ref == element.ref || nestedSwitchRefThisStep == element.ref
    }

    /// 直前の tap が解決に使った木(撃つ前)。tap 以外の操作の後は nil。ft_batch が手ごとに「画面が変わったか」を
    /// 次の手の木・最後の木と比べる材料(判定は `ContentSignature.same` = 飲まれたタップの診断と同じ署名)
    public var lastTapTreeBefore: [ElementInfo]? { lastInteraction?.before }

    /// ステップ横断の注記(内蔵スクロール探索・割り込み)を既存の driverFallback へ合流させる。
    /// `failed` のときは**読み手が原因に辿り着けるように**割り込みの意味を書き足す
    func noteWithInterrupt(_ base: String?, failed: Bool = false, failureText: String? = nil) -> String? {
        var parts = [base, Self.droppingNote(pendingScrollFrameNote, carriedBy: failureText, from: scrollSearchNote), swipeBridgeNoteThisStep].compactMap { $0 }
        if let interruptNote = interruptClosedSummary {
            parts.append((["dismissed the interruption \(interruptNote)"] + interruptPressNotes).joined(separator: " — "))
        }
        if let left = interruptNotPressed {
            parts.append("the declared interruption \(left.key) is on screen, but its close button was not pressed: \(left.reason)")
        }
        if interruptStuck {
            parts.append("the interruption is still on screen after being dismissed"
                + " — the dismiss selector may not close it")
        }
        // **閉じたのに落ちた**ときは、割り込みが「出ていた」ことより「**直前の操作を吸った
        // かもしれない**」ことの方が読み手に要る情報(受け手報告)。
        // 撃ち直しはしない —— 既に届いていた場合に二重実行になる(報告者の指摘どおり)
        // **抑止したまま忘れた**ときに気付けるようにする。出ていたのに閉じなかったのは
        // 宣言どおりの動作なので、**落ちたときにだけ**言う(成功していれば意図どおり)
        if failed, let interruptDismissUnresolved {
            parts.append("the declared interruption \(interruptDismissUnresolved) is on screen but its dismiss"
                + " selector matched nothing, so it was not closed")
        }
        if failed, suppressedInterruptionSeenThisStep {
            // **どちらの止め方かは書かない**(suppressHandler / disableHandler の両方があり、
            // 実行器はどちらで止まっているかを区別しても読み手の役に立たない)
            parts.append("a declared interruption was on screen but automatic closing is"
                + " suppressed here — close it in the scenario, or narrow the suppressed range")
        }
        if failed, failureKindThisStep == .notFound, let interruptPressedStepTarget {
            parts.append("the element this step looks for was already pressed by the declaration \(interruptPressedStepTarget)"
                + " when it closed the interruption — if this step was meant to close it, drop the step; if it was meant for"
                + " another element, change what the declaration detects or presses")
        } else if failed, resentRefusedInputThisStep {
            parts.append("the interruption appeared before the input reached the field, so the input was sent again after closing it"
                + " (only input that had entered nothing is sent again)")
        } else if failed, interruptDismissalTotal > 0, failureKindThisStep != .notFound || interruptTookStepTarget == nil {
            parts.append("the interruption appeared during this step"
                + " — an interaction sent just before it may have been swallowed by it"
                + " (nothing was re-sent: repeating it could double-fire)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " / ")
    }

    /// 宣言された割り込み(アプリ内メッセージ等)が現在の画面に出ていれば閉じる。
    /// **アクションでも検証でも**呼ぶ(割り込みは待機中にこそ出るため、アクション側だけだと
    /// `exist`/`textIs` の待ち中に出たものを閉じられない)。
    /// **1ステップで最大 `InterruptDismissalLimit.maxPerStep` 回まで**閉じる。
    /// スナップショットは呼び手が持っているものを使い、閉じた後だけ取り直す
    /// (**追加のスナップショットを取らない** = 宣言が無ければコストゼロ)
    /// StepExecutor+Assert.swift の executeAssert 系すべてから呼ぶため internal。
    func dismissInterruption(in snapshot: inout SnapshotResponse,
                             phase: inout PhaseAccumulator) async throws {
        guard !interruptHandlers.isEmpty else { return }
        // 抑止中は閉じない。ただし**出ていた事実は覚える**(失敗したときだけ注記に出す)
        guard !handlersSuppressed else {
            if interruptHandlers.contains(where: { $0.matchDetect(in: snapshot) != nil }) {
                suppressedInterruptionSeenThisStep = true
            }
            return
        }
        let clock = ContinuousClock()
        for (index, handler) in interruptHandlers.enumerated() {
            let key = handler.key
            guard (interruptDismissals[key] ?? 0) < InterruptDismissalLimit.maxPerStep else { continue }
            guard handler.matchDetect(in: snapshot) != nil else {
                forgetNotPressed(key)
                continue
            }
            goneInterruptionKeys.remove(key)
            guard let target = handler.matchDismiss(in: snapshot) else {
                interruptDismissUnresolved = key
                continue
            }
            let start = clock.now
            var sentNothing = false
            var rereads = false
            do {
                switch try await pressInterruptionDismiss(target, handler: handler, in: snapshot, phase: &phase, sentNothing: &sentNothing) {
                case .pressed(let note):
                    if let note, !interruptPressNotes.contains(note) { interruptPressNotes.append(note) }
                case .noTouchablePart(let reason):
                    // 何も送っていないので回数に数えず投げない(出てくる途中の覆いなら次の読みで押せる)
                    phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                    interruptNotPressed = (key, reason)
                    interruptLeftOpen = (key, reason)
                    guard interruptRereadKeys.insert(key).inserted else { continue }
                    rereads = true
                case .goneOnOtherTree(let refusal):
                    // 主ドライバの木でも消えていれば、押さずに今の画面で続ける(閉じた数に入れない)
                    snapshot = try await settledSignature(phase: &phase).snapshot
                    guard handler.matchDetect(in: snapshot) != nil else {
                        goneInterruptionKeys.insert(key)
                        return
                    }
                    throw refusal
                }
            } catch where DriverError.isUndeliveredBySystemAlert(error) {
                // 閉じるタップの直前に出たシステムアラートで、ブリッジが**届けずに**断った(DR-136 の確定の印)。
                // ステップを赤にせずこの回は見送る —— 呼び手の待ちの次の読みで、アラートは登録(iosAlertHandler)が閉じ、
                // 登録が無ければ「登録が無い」の文言で落ちる。割り込みはその後の読みでもう一度閉じる(回数は数えない)。
                // 見送らないと 422 がステップの失敗になり、登録したアラートを閉じる処理まで届かない(起動の直後の許可アラートと案内が重なる形で実測)
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                noteCodesThisStep.insert(.interruptDismissBlockedByAlert)
                return
            } catch {
                // 届いたか分からない(DR-136)。このスコープでは同じ相手へ撃ち直さない —— 条件判定の待ち
                // (`dismissDeclaredInterruption`)は throw を飲んで読み直すので、上限に数えないと閉じるボタンを撃ち続ける。
                // **撃っていないと確定した断り(stale-ref / clipped-out)は数えない**: ステップの撃ち直し(executeActionRetryingUndelivered)と
                // 条件判定の次の読みで閉じ直せる。数えると、出てくる途中の割り込みで1回断られただけで以後閉じず、分岐が黙って飛ぶ
                if !DriverError.isRetryableStaleRef(error) {
                    interruptDismissals[key] = InterruptDismissalLimit.maxPerStep
                    // このブリッジでは押せない(501)は何も送っていない = 「届いたか分からない」にしない
                    if sentNothing || DriverError.isBridgeIncapable(error) {
                        interruptLeftOpen = (key, error.localizedDescription)
                    } else {
                        interruptDismissUncertain = (key, error.localizedDescription)
                        if DriverError.tapMayHaveLanded(error) { onInterruptionPressed?("a press to close the declared interruption \(key) was sent without knowing whether it arrived") }
                    }
                }
                throw error
            }
            if rereads {
                // 出てくる途中の一瞬だけ押せない形かもしれない(次の読みが無い条件判定は、判定できないまま終わる)
                snapshot = try await settledSignature(phase: &phase).snapshot
                if handler.matchDetect(in: snapshot) == nil { goneInterruptionKeys.insert(key) }
                return try await dismissInterruption(in: &snapshot, phase: &phase)
            }
            forgetNotPressed(key)
            onInterruptionPressed?("closed the declared interruption \(key)")
            // 押した要素が、同じ木でこのステップの相手でもあったか(見つからない失敗のときに言う)
            let stepTargetBefore = LocatorResolver.matchFirst(interruptStepLocators, in: snapshot)
            if stepTargetBefore?.ref == target.ref { interruptPressedStepTarget = key }
            // 数えるのは**届いたと分かったときだけ**(届いたか分からない・断られた手は上の catch で抜ける)。整定が投げても数えは残す
            let usedUp = interruptHandlers[index].noteClosed()
            if usedUp { interruptHandlers.remove(at: index) }
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            // 閉じた事実は整定より前に残す(直後の読みが投げると、閉じたのに「閉じるものが無かった」と読まれる)
            interruptClosedKeys.append(key)
            // 文言は動的なのでコードだけ立てる(StepNote.interruptionDismissed の doc)
            noteCodesThisStep.insert(.interruptionDismissed)
            interruptDismissals[key, default: 0] += 1
            interruptDismissalTotal += 1
            // **整定してから取り直す**(受け手報告)。閉じた直後の1枚は
            // **消えるアニメーションの最中**のことがあり、そのとき背面はまだ覆われている扱い =
            // 「同じステップの中で割り込みを閉じたのに、直後の解決が失敗する」が起きる。
            // 追加コストは**閉じたときだけ**(宣言が無ければゼロ)
            let settled = try await settledSignature(phase: &phase)
            snapshot = settled.snapshot
            // **閉じた直後にまだ居る = 閉じられていない**。同じ相手に上限まで付き合わず、
            // その場で打ち切って注記に残す(dismiss セレクタが効いていない疑い)。
            // **1回目では切らない** —— 閉じるアニメーションの最中に撮った木で早合点しないため
            // 使い切って外れる宣言には次の機会が無いので、1回目でも残っていることを言う
            let stillShown = handler.matchDetect(in: snapshot) != nil
            if !stillShown { goneInterruptionKeys.insert(key) }
            if !stillShown, stepTargetBefore != nil, snapshot.truncatedCount == 0,
               LocatorResolver.matchFirst(interruptStepLocators, in: snapshot) == nil { interruptTookStepTarget = key }
            if stillShown, lastDismissedInterrupt == key || usedUp {
                interruptStuck = true
                interruptDismissals[key] = InterruptDismissalLimit.maxPerStep
            }
            lastDismissedInterrupt = key
            return
        }
    }

    /// 押せる部分が無くて残していた割り込みを、閉じた・消えたので忘れる(501 で残した `interruptLeftOpen` は消さない)
    private func forgetNotPressed(_ key: String) {
        guard interruptNotPressed?.key == key else { return }
        interruptNotPressed = nil
        interruptLeftOpen = nil
    }

    /// 割り込みの数え直し(1ステップ = 1スコープ)。`execute` と、`perform` を通らない
    /// 条件判定の入口(`beginInterruptionScope`)が共有する
    /// `locators` = このステップの相手(条件判定の入口は渡さない)
    func resetInterruptScope(locators: [FlowLocator] = []) {
        if keepsInterruptScopeOnce {
            keepsInterruptScopeOnce = false
            interruptStepLocators = locators
            return
        }
        interruptClosedKeys = []
        interruptPressedStepTarget = nil
        interruptTookStepTarget = nil
        interruptStepLocators = locators
        interruptDismissals = [:]
        goneInterruptionKeys = []
        interruptDismissalTotal = 0
        lastDismissedInterrupt = nil
        interruptStuck = false
        interruptDismissUnresolved = nil
        interruptDismissUncertain = nil
        interruptLeftOpen = nil
        interruptNotPressed = nil
        interruptPressNotes = []
        interruptRereadKeys = []
        interruptDirectPressRefused = []
        conditionReadNeedsCeiling = false
    }

    /// scrollFrame の空振り申告(ステップの注記へ載せる)。**「1ステップ1回」は nil 判定だけで
    /// 表現できる**(別に立てていた `reportedScrollFrameNote` フラグは、唯一の代入元が
    /// 常に `pendingScrollFrameNote != nil` と同値になり、ガード条件として無力だった)
    var pendingScrollFrameNote: String?
    /// このステップで書き手が scrollFrame を名指したか(ステップの入口で1回だけ控える。途中で借りた枠・推定した枠は名指しに数えない)。
    var namedScrollFrameThisStep: NamedScrollFrame?
    /// 直前の `scrollPath` が名指しの枠で軌跡を作れなかった事実。`swipeWithFallback` が読んで画面全体の払いの代わりに止める
    var scrollFrameNoRoomThisStep: ScrollFrameNoRoom?
    /// 払いの直前に `keyboardSafePath` がキーボードを閉じた回の、閉じて整定した後の木。探索が払うたびに nil へ戻して読む
    var keyboardClosedBeforeSwipe: SnapshotResponse?
    /// この実行で端から離れたのを見た Web の頁の控え(端の申告の古さの検知)。MCP は呼び出しごとに実行器を作るので `DeviceSession` で持ち越す
    public var declaredEdgeDeparture = DeclaredEdgeDeparture()
    /// 注記 `front-pressable-not-refused` が名指す覆いと対象(ステップごと)
    var frontPressableNotRefusedThisStep: (cover: String, target: String)?
    /// 探索が scrollFrame を行の容器へ差し替えたときの注記(`ScrollFrameResolution.enclosingScrollableNote`)。それ以外は nil。
    /// MCP の ft_scroll_to が応答に載せる口(DSL は driverFallback で運ぶ)
    public var scrollFrameSwitchNote: String? {
        pendingScrollFrameNote.flatMap { $0.contains(ScrollFrameResolution.enclosingScrollableMarker) ? $0 : nil }
    }

    /// 探索スワイプの刻み倍率(自己補正)。**1回の移動量が容器を超えると要素を飛び越す**ので、
    /// 実移動量を毎周測って詰める。較正表は持たない(端末・SUT を跨ぐと再現しないため。
    /// PT-3.16 / PT-3.18)。ステップごとに 1.0 へ戻す。
    /// **読むのは `scrollPath` の1箇所だけ** = `scrollFrame` を書いた経路でしか効かない
    var spanScale: Double = 1
    /// 直前の `reverseSweep` が実際に送ったドラッグの本数(0 = 最初の1本も撃てずに諦めた)。
    /// 失敗文の「逆走査を撃った・画面を戻した位置のまま」は 1 本以上のときだけ言う(ScrollSearchResult.reverseSweepRan)
    var reverseSweepDragsSent = 0, reverseSweepMovedContent = false, reverseSweepReachedStart = false  // 後者2つ = 逆走査のドラッグで中身が変わったか・始めた位置(か反対の端)まで戻ったか(false = 本数の上限・ドラッグ不発)
    /// 直前の `reverseSweep` が覆いの閉じ・アプリの不在で打ち切った事実。呼び手は結果へ `adoptReverseSweepStop(into:)` で写す(`reverseSweep` の先頭で nil に戻る)
    var reverseSweepStop: ReverseSweepStop?
}
