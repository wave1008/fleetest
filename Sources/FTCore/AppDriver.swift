// AppDriver.swift
// プラットフォーム境界となる唯一の抽象。iOS は FTBridgeClient が実装し、
// Android フェーズでは adb/UIAutomator2 ベースの実装を追加する(FTFoundationModels/FTCore は無変更)。

import Foundation

/// launch(bundleID:) の所要時間内訳(ミリ秒)。AppDriver.lastLaunchTiming が返す型。
/// actionMs = プロセスを起動させる外部呼び出し自体(simctl launch 等の往復)。
/// waitMs = 起動後、操作可能になるまで待った時間(readiness ポーリング等)。
/// FTDSL の launchApp/restartApp が ScenarioEvent(kind:"step").actionMs/waitMs へ
/// そのまま渡す(StepExecutor 経由のステップと同じフィールドに相乗り。新フィールドは足さない)。
public struct LaunchTiming: Sendable {
    public let actionMs: Int
    public let waitMs: Int
    /// 起動させた後、**XCUITest ランナーがアプリを前面と見ないまま activate を頼んだ**
    /// (FastLaunchDriver。注記 `StepNote.launchActivatedBeforeForeground` の材料)
    public let activatedBeforeForeground: Bool
    /// in-app の Simulator 起動で devicectl が 10004 を返し、アプリが居ず落ちた記録も無いと確かめてから simctl で起こし直した
    /// (`InAppLauncher.unconfirmedLaunchFollowUp`。注記 `StepNote.launchRetriedAfterUnconfirmedProcess` の材料)
    public let relaunchedAfterUnconfirmedLaunch: Bool
    /// 起こし直す**前**に in-app ブリッジのポートが接続を断った = アプリのプロセスが居なかった(inapp-boost の Simulator だけ測る。
    /// false は「居た」ではない = 測っていない・分からないも含む)
    public let inAppBridgeRefusedBeforeLaunch: Bool
    public init(actionMs: Int, waitMs: Int, activatedBeforeForeground: Bool = false,
                relaunchedAfterUnconfirmedLaunch: Bool = false, inAppBridgeRefusedBeforeLaunch: Bool = false) {
        self.actionMs = actionMs
        self.waitMs = waitMs
        self.activatedBeforeForeground = activatedBeforeForeground
        self.relaunchedAfterUnconfirmedLaunch = relaunchedAfterUnconfirmedLaunch
        self.inAppBridgeRefusedBeforeLaunch = inAppBridgeRefusedBeforeLaunch
    }
}

/// `GET /hittable` の答え。**3つを混ぜない** —— 混ぜると「撃てない」と「聞けなかった」が
/// 同じ nil になり、呼び手はどちらとも断定できずに黙るしかなくなる(実際にそうなっていた)。
///
/// - `hittable(false)`: プラットフォームが**その位置では当たらない**と答えた
///   (上のクロムの下へ潜った等)
/// - `unresolvable`: **木が今まさに載せている要素を、ライブのクエリが引き当てられない**。
///   iOS で SpringBoard の面(アプリスイッチャー・コントロールセンター)がアプリを覆うと
///   これになる —— そのとき `/snapshot` は覆う前と1バイト同じ木を返し続けるので、
///   **木と食い違うこの答えだけが「木が画面を代表していない」ことを知っている**
///   (実測: 覆い無し 0/12 → 覆い有り 12/12。判定は
///   `TapTargetGeometry.platformShouldResolve` で「引き当てられて当然の要素」に絞る)
/// - `unavailable`: 旧ブリッジ・in-app・Android・通信失敗。**何も言えない**
public enum HitTestAnswer: Sendable, Equatable {
    case hittable(Bool)
    case unresolvable
    case unavailable

    /// `GET /hittable` の本文から組み立てる。**`hittable` 欠落 = 引き当て不能**
    /// (ランナーは `resolvedBy: "unresolved"` を添える)。
    /// **ここを `.unavailable` へ畳むと検知が丸ごと死ぬ** —— 木が画面を代表していないことを
    /// 知っている唯一の答えが「聞けなかった」と同じ扱いになる。
    /// 呼び出しの失敗(旧ブリッジの 404・通信断)は呼び手が `.unavailable` にする
    public static func fromBridge(hittable: Bool?) -> HitTestAnswer {
        guard let hittable else { return .unresolvable }
        return .hittable(hittable)
    }
}

/// `AppDriver.hitTestWithPoint(query:)` の答え: 可否と、XCTest が押す点(`hitPoint`。画面の pt)。
/// 点は押せる(`.hittable(true)`)と答えたときだけで、中心が切り取られた要素では見えている部分の点になる
/// (キーボードで縮んだメニューの台の縁の項目 = 木の枠は台で切られない)。読めない版・in-app・Android は nil
public struct HitTestDetail: Sendable, Equatable {
    public let answer: HitTestAnswer
    public let pointX: Double?
    public let pointY: Double?
    public init(answer: HitTestAnswer, pointX: Double? = nil, pointY: Double? = nil) {
        self.answer = answer
        self.pointX = pointX
        self.pointY = pointY
    }
}

/// `AppDriver.hitTest(query:)` の問い。ref の名前空間が違うブリッジ(inapp-boost モードの in-app の木)でも
/// 聞けるよう、要素の素性(identifier・label・type)と枠で引き当てる
public struct HitTestQuery: Sendable, Equatable {
    public let identifier: String?
    public let label: String?
    public let type: String
    public let frame: FTRect

    public init(identifier: String?, label: String?, type: String, frame: FTRect) {
        self.identifier = identifier
        self.label = label
        self.type = type
        self.frame = frame
    }

    public init(_ element: ElementInfo) {
        self.init(identifier: element.identifier, label: element.label, type: element.type, frame: element.frame)
    }
}

public protocol AppDriver {
    func status() async throws -> StatusResponse
    /// パッケージファイル(iOS: .app バンドル / Android: .apk / .apks)からアプリをインストールする。
    /// 戻り値 = 単純なインストール以上のことをしたとき(今は署名違いのアンインストール→入れ直し)に
    /// 呼び手が利用者へ見せる1行。無ければ nil。**ラッパーは内側の戻り値をそのまま返す**
    /// (握りつぶすと MCP の応答・run のログに載らず、データが消えたことを呼び手が知れない)
    @discardableResult
    func install(packagePath: String) async throws -> String?
    /// アプリをアンインストールする(DSL の removeApp)。**プロトコル要件として宣言すること**
    /// (install(packagePath:) と同じ理由。extension だけに置くと存在型越しの呼び出しが
    /// 静的ディスパッチで既定実装に落ち、ドライバ側の実装が呼ばれないまま黙って無視される)
    func uninstall(bundleID: String) async throws
    func launch(bundleID: String) async throws
    /// 状態を保持したまま前面へ切り替える(未起動なら起動)。
    func activate(bundleID: String) async throws
    /// **既に前面にあると確かめたアプリ**へ、画面を動かさずにセッションを向け直す。
    /// 前面化も起動も撃たないのが activate / launch との違い。前面でなければ失敗する。
    ///
    /// **利用者が見ているものが必ずしも「アプリ」ではない**ので要る —— Spotlight を開くと
    /// `com.apple.Spotlight` が前面と答えるが、これは SpringBoard の拡張で、activate すると
    /// **ホーム画面が描画を失い画面が真っ黒になる**(実測。陽性対照:
    /// activate でスクリーンショット 2.2MB→68KB・木が 28→6 要素)。自アプリでも同じで、
    /// in-app ドライバの activate は既定実装から launch = dylib 注入の再起動へ落ちる。
    ///
    /// **プロトコル要件として宣言すること**(既定実装へ静的ディスパッチで落ちる)
    func attach(bundleID: String) async throws
    /// アプリスイッチャー(タスク一覧)を開く。
    func openAppSwitcher() async throws
    func home() async throws
    /// 前の画面へ戻る。Android は戻るキー、iOS は左端エッジスワイプ(pop ジェスチャ)と、
    /// ドライバごとに機構が違う。
    func back() async throws
    func snapshot() async throws -> SnapshotResponse
    /// キャッシュを捨てて撮り直す。**プロトコル要件として宣言すること**(extension だけに置くと
    /// 存在型越しの呼び出しが静的ディスパッチで既定実装に落ち、実装したドライバが無視される)
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse
    /// **操作の前後を比べる観測用の読み**(DSL の back() が前後で効果を判定する)。画面ごとに経路を切り替える・読めるまで待つドライバ
    /// (`WebViewDelegatingDriver`: tap の直後の WebView 画面は XCUITest へ委譲して最大 5 秒撮り直す)でも、前後とも**同じ経路の生の木**を
    /// 待たずに返す。ref は操作に使えない(読み取り専用)。既定は `snapshot()`。**プロトコル要件として宣言し、ラッパーは転送すること**
    func observationSnapshot() async throws -> SnapshotResponse
    /// **その ref を撃つと本当にそれに当たるか**をプラットフォームに聞く(iOS の XCUITest だけが
    /// 答えられる。`XCUIElement.isHittable` はヒットテストそのもの)。
    /// nil = 「答えられない」(未対応のドライバ・引き当て不能)で、呼び手は何も言わない。
    ///
    /// **木では原理的に答えられない問い**への逃げ道。iOS は塗り順(z)を出さないので、
    /// 木の順序では「上のクロムの下へスクロールで潜った要素」を見分けられない
    /// (実測: カレンダーのセルを撃つと警告ゼロで戻るボタンが押される)。
    ///
    /// **全要素に付けてはいけない**(実測 121 要素で 5.1 秒 = snapshot の 50 倍)。
    /// 呼び手が疑ったときだけ1件聞く。**プロトコル要件として宣言すること**(理由は上と同じ)
    func hitTest(ref: Int) async throws -> HitTestAnswer
    /// `hitTest(ref:)` に XCTest が押す点を添えた版(同じ1往復)。同じ照合の中で ref の答えを素性+枠の問い
    /// (`hitTestWithPoint(query:)`)の代わりに使い回すための口(`HitTestMemo`)。**プロトコル要件として宣言し、ラッパーは転送すること**
    /// (落ちると点が常に nil = 使い回しが黙って効かなくなる。`HitTestQueryForwardingTests`)
    func hitTestWithPoint(ref: Int) async throws -> HitTestDetail
    /// `hitTest(ref:)` の素性+枠版。ref を持たない呼び手(DSL は inapp-boost モードで in-app の番号しか持たない)用。
    /// 答えられない・失敗は全部 `.unavailable`(throw しない)。**プロトコル要件として宣言すること**(理由は上と同じ)
    func hitTest(query: HitTestQuery) async -> HitTestAnswer
    /// `hitTest(query:)` に XCTest が押す点を添えた版(1往復)。**プロトコル要件として宣言し、ラッパーは転送すること**
    /// (`HitTestQueryForwardingTests`)
    func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail
    /// 直近の木の `ref` の要素の描画の出どころ(`IOSRendererMarkers` の値: flutter / compose / reactNative / swiftUI / uikit / keyboard /
    /// web / uikitCustom)。XCTest の非公開属性の本当のクラス名と祖先から決める = **XCUITest ランナーを話す BridgeClient だけ**が答える。
    /// nil = 答えられない・古い ref・問い合わせの失敗(throw しない)。UI フレームワークが不明の iOS の空打ちの判断だけが聞く。
    /// **プロトコル要件として宣言し、ラッパーは転送すること**(理由は hitTest と同じ)
    func elementRenderer(ref: Int) async -> String?
    func tap(ref: Int) async throws
    func tap(x: Double, y: Double) async throws
    func type(ref: Int?, text: String) async throws
    /// 入力欄をクリアする(ref なし = フォーカス中の欄)。DSL の clearInput
    func clearInput(ref: Int?) async throws
    /// フォーカス中の入力欄のファーストレスポンダを解除しソフトキーボードを閉じる(ref なし。DSL の hideKeyboard)。
    func hideKeyboard() async throws
    /// hideKeyboard と同じ操作で、**実際に閉じる操作を送ったか**を返す(false = キーボードが出ておらず何も送らなかった)。
    /// 確かめてから送るドライバ(Android = dumpsys)だけが本当の答えを返す。既定は hideKeyboard を撃って true
    /// (= 従来どおり「送った」と言う側)。**包む型は中身へ渡す**(渡さないと既定の true に落ちる)
    func hideKeyboardIfShown() async throws -> Bool
    /// **アプリは残したままデータだけ消す**(DSL の clearAppData)。初回起動・オンボーディング・
    /// 権限ダイアログを何度でも再現するためのもので、再インストールは伴わない。
    /// 実行前にアプリを終了する(起動中に消すとプロセスが持っている状態が書き戻る)
    func clearAppData(bundleID: String) async throws
    /// アプリへ URL(ディープリンク)を配送する。**起動済みのアプリへ投げる**のが本来の用途。
    /// bundleID は Android の intent 宛先指定と、iOS in-app の再注入起動にだけ使う
    func openURL(_ url: String, bundleID: String?) async throws
    /// 写真ライブラリへ画像・動画を入れる(DSL の addMedia)。`path` は検め済みの絶対パス
    /// (`PhotoLibraryMedia.resolve` が置き場と拡張子を見る)。iOS Simulator は simctl・Android は adb push(+ 登録の確認)・
    /// iOS 実機は口が無いので失敗。**プロトコル要件として宣言すること**(openURL と同じ理由)
    func addMedia(path: String) async throws
    /// openURL 直後に OS(iOS: SpringBoard)が出す初回確認アラートを、可能なら自動了承する
    /// (ベストエフォート。同意は端末+アプリの組で永続するため以後の openURL では不要になる)。
    /// springboard を見られない接続(in-app ブリッジ等)では何もしない。
    /// **プロトコル要件として宣言すること**(install(packagePath:) と同じ理由。存在型越しの呼び出しは
    /// 要件でなければ静的ディスパッチで既定実装に落ち、実装したドライバが無視される)
    func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async
    /// 次の snapshot() 呼び出しでだけキーボード表示状態(SnapshotResponse.keyboardShown)を採る。
    /// StepExecutor が keyboardShown/keyboardNotShown アサートの直前に呼ぶ。既定は no-op
    /// (iOS はツリー走査中に常に判定できるため不要)。Android は dumpsys 呼び出しが固定費なので、
    /// 必要な snapshot でだけ払うためのフラグ(AndroidDriver 参照)
    func captureKeyboardStateOnNextSnapshot()
    /// 次の snapshot() 1回だけ要素上限を引き上げる(nil = 既定へ戻す)。
    /// **一発限りにする理由**: 上げたままだと以後の応答が全部膨らみ、上げた当人以外
    /// (整定ループ・探索の各周回)が黙って重い木を引く。`captureKeyboardStateOnNextSnapshot`
    /// と同じ形。**プロトコル要件として宣言すること**(既定実装だけに置くと存在型越しの
    /// 呼び出しが静的ディスパッチで no-op に落ち、ブリッジまで届かない)
    func raiseElementLimitOnNextSnapshot(_ max: Int?)
    /// フォーカス中の入力欄で Enter を押す(ref なし。Shirates pressEnter 相当)。
    /// iOS はソフトキー tap ができない(キーボード要素を snapshot から除外しているため)代替経路を
    /// ドライバごとに持つ: xcuitest は typeText("\n")、inapp は Compose 入力欄への insertText("\n")
    /// (design/ 承認済み差分)。inapp が 409(UIKit 入力欄・フォーカス無し)を返したときの
    /// xcuitest フォールバックは StepExecutor が担う
    func pressEnter() async throws
    func swipe(_ direction: FTSwipeDirection) async throws
    /// 用途つきの swipe。既定は通常 swipe と同じで、ブリッジ実装だけが用途を送る。
    /// path 非 nil = **スクロール領域を指定した座標スワイプ**(ホストの ScrollGeometry が計算)。
    /// **包むドライバは必ず素通しすること**(既定実装は自分の swipe(_:) を呼ぶので、受けないと
    /// 最初のラッパーで用途と座標が落ちる)
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws
    /// 直前の**端送り**(`intent: .edge`)で「もう端に着いている」とドライバが**確信できた**か。
    /// 既定 nil = 分からない(ホストは木の署名が2回続けて不変になるまで読む)。
    ///
    /// 端送りの所要は、スクロールそのものではなく**この判定のための読み**が支配する
    /// (ページを1回で飛ばせる画面では 2.3s のほぼ全部。PT-3.27)。
    /// 位置を直接動かせるドライバは「余地が無い」を**事実として**知っているので、
    /// 推測(署名の比較)より強い。**プロトコル要件として宣言すること**(既定実装だけだと
    /// 存在型越しの呼び出しが静的ディスパッチで既定へ落ち、ドライバの答えが捨てられる)
    var reachedEdgeOnLastSwipe: Bool? { get }
    /// 直前の `tap(ref:)` で in-app が activate した要素について、枠の中心で本物のタッチを受けるのが
    /// 別の view だった事実(`TapHitAreaMiss`)。既定 nil = 言えない(in-app 以外・判定不能・届く)。
    /// 「次の tap(ref:) でクリアする」規約(lastActionNote と同じ)。**包むドライバは素通しすること**、
    /// **プロトコル要件として宣言すること**(reachedEdgeOnLastSwipe と同じ理由)
    var lastTapHitAreaMiss: TapHitAreaMiss? { get }
    /// 直前の `tap(ref:)` を in-app がどう押したか(`TapDelivery`。`activate` なら座標を撃っていない)。既定 nil = 言えない(in-app 以外)。
    /// 「次の tap(ref:) でクリアする」規約と、**包むドライバは素通しすること**・**プロトコル要件として宣言すること**は lastTapHitAreaMiss と同じ
    var lastTapDelivery: TapDelivery? { get }
    /// 直前の `back()` が、左端のドラッグの道筋に空きが無く、押せる要素を横切る高さ(真ん中)で撃ったか(BridgeClient が立てる。DSL の back() が `.backCrossedTappables` へ写す)。
    /// 注記の文字列で伝えない(包むドライバが前に別の注記を連ねるので先頭一致が外れる)。**包むドライバは素通しすること**、プロトコル要件として宣言すること
    var lastBackCrossedTappables: Bool { get }
    /// その点が木に載らないもの(キーボード・ステータスバー・別のウィンドウ)の上でないか(in-app ブリッジの POST /tapprobe。
    /// iOS の hideKeyboard が叩く前に聞く)。nil = 答えられない(XCUITest・Android・通信の失敗)。**包むドライバは素通しすること**、
    /// **プロトコル要件として宣言すること**(lastTapHitAreaMiss と同じ理由)
    func tapProbe(x: Double, y: Double) async -> TapProbeResponse?
    /// 点 (x, y) への本物のタッチが、各 ref の要素の view(かその子孫)に届くか(in-app ブリッジの POST /touchlands)。
    /// ref は直近の木の番号。答えられない(in-app でない・旧ブリッジ・通信断)は nil。**プロトコル要件として宣言すること**
    /// (存在型越しの呼び出しが既定実装の nil に落ちる = AppDriverDefaultDispatchTests)
    func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse?
    /// Web の欄を座標で押す前後に、ページの焦点を聞く(in-app ブリッジの POST /pagefocus。契約は `PageFocusRequest`)。
    /// 答えられない(in-app でない・通信断)は nil。**プロトコル要件として宣言すること**(touchLands と同じ理由)
    func pageFocus(_ request: PageFocusRequest) async -> PageFocusAnswer?
    /// 前面のブラウザのページに、指を `finger` へ払って動く物があるか(Android の Chrome の CDP)。**位置は変えない**。
    /// `motionSeconds` = ページが動いている間、止まるのを待ってよい残り。
    /// 答えられないは nil。**包むドライバは素通しすること**・**プロトコル要件として宣言すること**(touchLands と同じ理由)
    func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply?
    /// 直近の木について、Android の Flutter のアプリの VM サービスが答えた塗り順(Android ブリッジの POST /semanticsorder。DR-235)。
    /// 答えられない(Android でない・旧ブリッジ・通信断)は nil(答えられない理由はブリッジが `reason` で返す)。**包むドライバは素通しすること**・
    /// **プロトコル要件として宣言すること**(touchLands と同じ理由)。**名指しの出口と合否を変えない注記だけが使う**(判定と撃ち方には使わない)
    func semanticsOrder() async -> SemanticsOrderResponse?
    /// in-app ブリッジのアプリの `UIApplication.applicationState`("active" / "inactive" / "background")を短い上限で聞く。
    /// 答えられない(in-app でない・停止して答えない・通信断)は nil。**プロトコル要件として宣言すること**(touchLands と同じ理由)。
    /// 使うのは openURL の後に別のアプリが前へ出る途中を待つ門だけ(`StepExecutor.backgroundedAppRefusal`)。
    /// **覆いの有無の判定には使わない** —— 権限アラートでは端末により active のまま(SystemUIGate の doc)
    func inAppApplicationState() async -> String?
    /// in-app ブリッジが申告する、アプリが今受け取っている外観・文字サイズ(`/status`。`DisplayAppCheck`)。
    /// 答えられない(in-app でない・旧ブリッジ・通信断)は nil。**プロトコル要件として宣言すること・包むドライバは素通しすること**
    /// (inAppApplicationState と同じ理由)
    func inAppDisplayReport() async -> InAppDisplayReport?
    /// in-app ブリッジが申告する戻る身振りの事実(GET /backgesture。判定は `BackGestureVerdict`)。答えられない(in-app でない・
    /// 旧ブリッジ・通信断)は nil。**プロトコル要件として宣言すること・包むドライバは素通しすること**(inAppApplicationState と同じ理由)
    func inAppBackGesture() async -> BackGestureFactsResponse?
    /// 2点間ドラッグ(座標は snapshot の screen と同じ座標系)。pressSeconds=押下静止時間、
    /// durationSeconds=移動時間(実機ジェスチャの速度・長押しに反映される)。
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws
    /// ダブルタップ(座標は snapshot の screen と同じ座標系)。**ref を取らない**のは、
    /// ref がブリッジごとに別名前空間で、501 で別ドライバへ回すときに取り直しが要るため
    /// (swipeElementToElement が中心座標へ畳んでから drag するのと同じ方針)。
    /// **プロトコル要件として宣言すること**(install(packagePath:) と同じ理由)
    func doubleTap(x: Double, y: Double) async throws
    /// 2本指のピンチ(DSL の pinchOut / pinchIn)。対象指定が frame と identifier の2本立てな
    /// 理由は BridgeOperations の PinchRequest 参照。**プロトコル要件として宣言すること**
    func pinch(frame: FTRect?, identifier: String?, scale: Double,
               durationSeconds: Double) async throws
    /// ピッカーのホイール(iOS の pickerWheel・Android の NumberPicker)を値で合わせる(DSL の setPickerValue / MCP の ft_set_picker_value)。
    /// `ref` は直近の木の番号(Android が使う)・`frame` / `identifier` は iOS が使う(XCUITest ランナーは frame で引く =
    /// inapp-boost モードの ref は別名前空間なので渡さない)。`currentValue` = 木で読めた現在の値(Android の向きの判断)。
    /// 合わなければ止まった値を言って投げる。**既定は 501**(in-app ブリッジなど)。**プロトコル要件として宣言すること**、包むドライバは素通しする
    func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                        value: String) async throws -> PickerValueOutcome
    /// スライダーを値で合わせる(DSL の setSliderValue / MCP の ft_set_slider_value)。値は木の value に出る数(`SliderValueMatch`)。
    /// `ref` は直近の木の番号(in-app・Android が使う)。**nil = 呼び手の木の番号がこのドライバの番号と違う**(inapp-boost モードで
    /// in-app の木から XCUITest へ回した = 別の名前空間の番号で撃つと別の要素に当たる)ので ref を使う経路を飛ばす。
    /// `frame` / `identifier` は XCUITest ランナーが使う(setPickerValue と同じ理由)。`area` = セレクタで決まった要素の枠(Android が毎回その中からスライダーを探し直す = Flutter のスライダーはつまみの大きさで
    /// 値と一緒に動き、外側の入れ物の枠だけが動かない)。`currentValue` = 木で読めた現在の値(向きの判断)。合わなければ止まった値を言って 422 で投げる。**既定は 501**。
    /// **プロトコル要件として宣言すること**、包むドライバは素通しする
    func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                        value: Double) async throws -> SliderValueOutcome
    /// ひと続きのジェスチャ(DSL の gesture / MCP の ft_gesture)。要求は `TouchGesture.validate` 済み。
    /// **プロトコル要件として宣言すること**(doubleTap / pinch と同じ理由)。包むドライバは必ず素通しする
    func gesture(_ request: GestureRequest) async throws
    /// 画面(または範囲)の画素が止まるまでブリッジの中で待つ(DSL の waitForSettle。契約は `WaitForSettleRequest`)。
    /// timeoutSeconds = HTTP の待ちの上限(要求の timeoutMs より長く取る)。**既定は 501**(画面全体を撮れないドライバ。
    /// in-app はアプリ自身の描画しか撮れない = キーボード・システムアラートが映らない)。**プロトコル要件として宣言すること**、
    /// 包むドライバは必ず素通しする
    func waitForSettle(_ request: WaitForSettleRequest, timeoutSeconds: Double) async throws -> WaitForSettleResponse
    /// 応答時間計測(Android ブリッジ v102〜)。prepare = 描画が止まるまで待って次の最初の DOWN の記録を構える / collect = その downTime と
    /// 最初のフレームまでの遅れ。**既定は 501**。プロトコル要件として宣言すること、包むドライバは素通しする
    /// observeMs = 最初の注入から木を読み続ける上限。fetch = 最初の注入の downTime で締め終わった観測を受け取る / stop = 実行中を止めて記録を捨てる(v104〜)
    func prepareResponseMeasurement(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult
    func collectResponseMeasurement() async throws -> ResponseCollectResult
    func fetchResponseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation
    func stopResponseObservation() async throws
    /// Rotates the device and waits for it to settle, returning the actual settled orientation
    /// (always equals the request — the driver throws instead of returning a mismatch; see
    /// DriverError 422 usage). **Protocol requirement** (same reasoning as doubleTap/pinch above:
    /// existential calls fall back to static dispatch on the default otherwise).
    func rotate(to orientation: FTOrientation) async throws -> FTOrientation
    /// Restores the orientation captured by this driver's first `rotate(to:)` call in the current
    /// scenario, if any (no-op — no round trip — if rotate was never called). Called unconditionally
    /// at scenario end. **Protocol requirement** (same reasoning as above).
    func restoreOrientationIfNeeded() async throws
    /// **回さずに**、指定の向きになったアプリの回転アニメーションの終わりを待つ。別のブリッジ(XCUITest)で回した回に呼ぶ。
    /// in-app だけが実装する(既定は何もしない)。**プロトコル要件**、包むドライバは必ず素通しする
    func settleAfterRotation(to orientation: FTOrientation) async throws
    /// 直近の `rotate(to:)` が「端末は回したが、アプリの窓で向きを確かめていない」と答えたときの理由(英文)。読んだら捨てる。
    /// iOS の XCUITest ランナーが、セッションのアプリが前面にいない間に回したときだけ答える(`RotateResponse.unconfirmed`)。
    /// **プロトコル要件として宣言すること**、包むドライバは必ず素通しする
    func consumeRotationUnconfirmed() -> String?
    /// 折りたたみ機のヒンジ角(`FoldControl.degreesRange`)を送る。送れたことだけを返し、画面の切り替わりは
    /// `FoldControl.apply` が確かめる。**既定は 501**(折りたたみを送れないドライバ)。
    /// **プロトコル要件として宣言すること**、包むドライバは必ず素通しする
    func setHingeAngle(degrees: Double) async throws
    /// 開閉の状態(Android の Emulator だけが実装する。iOS Simulator は `FoldControl.observeIOSSimulator`)。
    /// **既定は nil** = このドライバは読めない。**プロトコル要件**(同じ理由)
    func foldObservation() async -> FoldObservation?
    /// 開閉の後、端末がアプリを覆った(Android の折りたたみ機は閉じるとロック画面 =「上にスワイプで続行」が出る)なら外す。
    /// **既定は何もしない**(iOS の Duo は閉じてもアプリが外側の画面に出る)。**プロトコル要件**(同じ理由)
    func continueAfterFold() async
    func press(ref: Int, duration: Double) async throws
    /// 座標指定のロングプレス(座標は snapshot の screen と同じ座標系)。
    func press(x: Double, y: Double, duration: Double) async throws
    /// 座標指定の hold(座標は snapshot の screen と同じ座標系。DSL の `hold { }` が使う)。
    /// **`press` と違い、応答は指を離すのを待たない** —— ブリッジが `duration` 秒後に自分の時計で
    /// 指を離すので、押している間だけ出る部品(ツールチップ等)をブロックの中で検証できる
    /// (BridgeOperations.HoldRequest 参照)。**プロトコル要件として宣言すること**(install(packagePath:) と同じ理由)
    func hold(x: Double, y: Double, duration: Double) async throws
    func screenshot() async throws -> Data
    func terminate() async throws
    /// 名指しで止める。**名前で止められるのは Android だけ**で、既定実装は `terminate()`(iOS はセッションのアプリを止める)。
    /// `terminate()` は Android ではドライバの控え(最後に起動したアプリ)が無いと何も送らずに成功するので、DSL はこちらを使う
    func terminate(bundleID: String) async throws
    /// フォアグラウンドのアプリが bundleID(iOS)/ package(Android)と一致しているか(DSL の appIs)。
    /// **前面を読めないときは false でなく `ForegroundUnreadable` を投げる**(false は「別のものが前面」の断定)。
    /// **プロトコル要件として宣言すること**(install(packagePath:) と同じ理由)
    func isAppForeground(bundleID: String) async throws -> Bool
    /// **OS のシステム UI(SpringBoard のアラート)が載っているか**。
    /// **観測4つ(systemAlert・systemUICovering・keyguardShowing・foregroundAppID)は `Probe` で返し、投げない**:
    /// `.notAnswerable` = この構成には口が無い(どれが答えるかは `DriverAnswers`)/ `.failed` = 聞いたが失敗。
    /// 素の Optional だと呼び手の `try?` が「聞けない」を「無い」へ畳み、判定が黙って届かなくなる。
    /// **プロトコル要件として宣言すること**(install(packagePath:) と同じ理由 ——
    /// 要件でないと存在型越しの呼び出しが静的ディスパッチで既定実装に落ち、黙って `.notAnswerable` になる)
    func systemAlert() async -> Probe<SystemAlertProbeResponse>
    /// **SpringBoard の木**(セッションを触らない `/systemui/snapshot`)。アラートではない SpringBoard の画面(シート)を見分ける材料
    /// (`SystemUIGate.springBoardSheet`)。`.notAnswerable` = 口が無い(in-app / Android / 旧ブリッジ)。**プロトコル要件として宣言すること**
    func systemUITree() async -> Probe<SnapshotResponse>
    /// **SpringBoard の面がアプリを覆っているか**(iOS xcuitest だけが答えられる)。
    /// `.notAnswerable` = 答えられない(in-app / Android / 旧ブリッジ)。**プロトコル要件として宣言すること**
    /// (存在型越しの呼び出しは要件でなければ既定実装へ静的ディスパッチされる)
    func systemUICovering() async -> Probe<SystemUICoveringResponse>
    /// **キーガード(ロック画面・解除画面)が出ているか**(Android の `dumpsys window displays` の `isKeyguardShowing`)。
    /// `.notAnswerable` = 答えられない(iOS・読めなかった)。**プロトコル要件として宣言すること**(存在型越しの呼び出しが既定実装へ静的ディスパッチされない)
    func keyguardShowing() async -> Probe<Bool>
    /// **通知シェード・クイック設定・解除画面が入力フォーカスを持つか**(Android の `dumpsys window`。前面のアプリ名はシェードの下でも
    /// 下のアプリのままなので、ref なしの入力の前面の判定はこれも聞く)。`.value(false)` = 聞いて持っていなかった・`.notAnswerable` = 答えられない(iOS)。
    /// **プロトコル要件として宣言すること**(存在型越しの呼び出しが既定実装へ静的ディスパッチされない)
    func systemUIHoldsInputFocus() async -> Probe<Bool>
    /// 現在フォアグラウンドのアプリの bundleID/package(Android だけが答える。iOS は `.notAnswerable`)。
    /// Android で前面にアプリの窓が無かった回も `.notAnswerable`(読めなかった = 投げた回は `.failed`)。
    /// **プロトコル要件として宣言すること**(install(packagePath:) と同じ理由)
    func foregroundAppID() async -> Probe<String>
    /// 直前のアクションで通常と違う経路を通ったときの説明(既定 nil)。失敗ではなく観測用。
    /// 「次のアクション呼び出しで上書き/クリアする」実装が前提(1シナリオ=1ドライバの逐次実行なので、
    /// クリアしないと前回の注記が別ステップに誤って付く)。デコレータ実装は base の値を透過すること
    /// (透過しないと最外のドライバから見えない)。
    var lastActionNote: String? { get }
    /// 直近の launch(bundleID:) の内訳。lastActionNote と同じ「次の launch 呼び出しで
    /// 上書き/クリアする」規約(1シナリオ=1ドライバの逐次実行が前提)。計測できないドライバ・
    /// 失敗した呼び出しは既定 nil(嘘の内訳を返さない)。デコレータ実装は base の値を透過すること
    /// (透過しないと最外のドライバから見えない。lastActionNote と同じ理由)。
    var lastLaunchTiming: LaunchTiming? { get }
    /// キャッシュを捨てた snapshot(`snapshot(bypassingCache: true)`)が意味を持つか。
    /// **ラッパードライバは base の値を透過すること**(false 固定にすると最内の Android へ届かない)
    var supportsCacheBypass: Bool { get }
    /// **木が画面の動きに遅れて更新されるか**(XCUITest ランナー = true。慣性で動いている間も木の座標が
    /// 100〜170ms おきにしか変わらない)。true のときだけ整定の周期を延ばす(`SettlePolling.laggingTreeSettlePeriodMs`)。
    /// **プロトコル要件として宣言すること**(install(packagePath:) と同じ理由)。
    /// **ラッパードライバは実際に snapshot を撮る側の値を透過すること**(既定 false に落ちると早すぎる静止判定に戻る)
    var treeLagsBehindMotion: Bool { get }
    /// **木の座標1単位あたり何 px か**(iOS = 1: 木は pt / Android = 表示密度: 木は px)。
    /// 幾何の床(`TapTargetGeometry.minimumVisibleTapExtent`)を木の単位へ換算するために使う。
    ///
    /// iOS の pt(1/163 inch)と Android の dp(1/160 inch)は**物理的にほぼ同じ**なので、
    /// pt で測った床は dp としてそのまま通用する —— 足りないのは px への換算だけ。
    /// 換算しないと 3倍密度の端末で床が約3倍緩くなり、**わずかな重なりを「見えている部分」と
    /// 信じて叩く**(コメントが pt と書いてある値を px の木へ当てていた)。
    /// **プロトコル要件として宣言すること**(install(packagePath:) と同じ理由)。
    /// **ラッパードライバは base の値を透過すること**(1 に落とすと最内の Android へ届かない)
    var pointScale: Double { get }
    /// type(ref:text:) を自前で読み返して検証済みか(xcuitest ランナー・Android 注入器は内部で
    /// 読み返す。iOS in-app ブリッジは読み返さない=false)。false のときだけ StepExecutor が
    /// 読み返しを行う(TypeReadback.swift 参照)。**プロトコル要件として宣言すること**
    /// (install(packagePath:) と同じ理由。存在型越しの呼び出しは要件でなければ静的ディスパッチで
    /// 既定実装に落ち、実装したドライバが無視される)。
    /// **ラッパードライバは実際に type を実行する側の値へ転送すること**(既定 false に落とすと
    /// 無害だが、既に検証済みの経路にも二重読み返しの固定費が乗る)
    var verifiesTypedText: Bool { get }
    /// tap が本物の指と同じシステムの経路(XCUITest の合成タッチ)を通るか。true の経路だけ、表示の切り替えの最中の tap を
    /// UIKit が捨てる(`PresentedOverlayTapWait`)。**プロトコル要件として宣言すること**(verifiesTypedText と同じ理由)。
    /// **ラッパードライバは実際に tap を撃つ側の値へ転送すること**(既定 false に落とすと待ちが黙って効かなくなる)
    var tapsWithSystemTouch: Bool { get }
    /// type / clear の前に、**焦点を持つ欄でも叩き直すか**(直前の ref の tap がその欄に焦点を立てたときだけ省く =
    /// `FocusLanding.skipsRetapBeforeText`)。in-app ブリッジだけ true。XCUITest ランナー(alreadyFocusedInput)・Android は
    /// 焦点の欄を叩かない = false。`StepExecutor.reachPastKeyboard` が、キーボードの下の焦点の欄を閉じずに任せてよいかに使う
    /// (true のドライバは叩き直す = 欄が丸ごとキーボードの下なら撃たずに断られる)。**プロトコル要件として宣言すること**・
    /// **ラッパーは type / clear を撃つ側の値へ転送すること**(verifiesTypedText と同じ理由)
    var retapsFocusedFieldWithoutPriorTap: Bool { get }
    /// `type` が `TypeClearFirstScope` を読み、空と読めた欄の前の中身を残さずに打つか(XCUITest ランナーだけ true。DR-375)。
    /// **ラッパーは type を撃つ側の値へ転送すること**(verifiesTypedText と同じ理由)
    var clearsEmptyFieldWhileTyping: Bool { get }
    /// ジェスチャナビゲーションが back として奪う画面物理端からの帯幅(px。左右)。
    /// 既定 nil = 除外なし(iOS・3ボタン navigation)。**プロトコル要件として宣言すること**
    /// (install(packagePath:) と同じ理由)。**ラッパードライバは base の値を透過すること**
    /// (既定 nil に落とすと、gesture navigation の端末で swipeBy がこの帯の中に始点/終点を
    /// 置き back に化ける。`ScrollGeometry.panPath` の `backGestureEdgeWidths` 参照)
    func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)?
    /// 直前の `backGestureEdgeWidths()` が nil を返した理由(事実の1文。注記に足すだけ = 判定に使わない)。
    /// 既定 nil。**プロトコル要件として宣言すること・ラッパーは base の値を透過すること**(backGestureEdgeWidths と同じ理由)
    func backGestureBandReadFailure() -> String?
}

extension DriverError {
    /// 操作が端末に届いたか分からない失敗か(撃ち直すと二重実行になりうる)。**`default` を置かない**(case を足したらここで決めさせる)。
    /// 再キューの判定(`stepFailureKind`)とは別の問い = `bridgeUnreachable` は再キューの対象だが、届いたかは分からない
    public var deliveryIsUnknown: Bool {
        switch self {
        case .bridgeUnreachable, .deliveryUnknown: return true
        case .bridgeConnectionRefused, .badResponse, .appNotRunning, .bridgeIdentityMismatch, .staleRef, .clippedOut, .systemAlertBlocked, .argumentRejected,
             .returnKeyInsertsLine, .notDelivered, .displayNotApplied, .realTouchElsewhere:
            return false
        }
    }
}

extension DriverError {
    /// 届いたか分からない失敗に足す文(そうでなければ空)。**CLI の操作コマンドとライブ操作が失敗文の後ろへ付ける**
    /// (MCP は自前の同趣旨の注記を持つ)。判定は `deliveryIsUnknown`・自動リトライは足さない
    public var deliveryAdvice: String { deliveryIsUnknown ? DriverErrorMessage.deliveryUnknownNote : "" }

    /// **同じステップで先に撃ったジェスチャが正常に返った(= 端末に届いた)後に、読み取りが投げた失敗の帰属**。
    /// 接続拒否・「送っていない」はその読み取り自身についての事実で、ステップとしては届いた操作が既にある —— そのまま渡すと
    /// 「未送信」と読まれて撃ち直され二重に動く。届いたか不明の側へ倒す(`deliveryUnknown`)。
    /// それ以外の case はそのまま(応答があった・不明は既に不明の側・ref の拒否は撃つ手自身の拒否)。**`default` を置かない**
    public func afterDeliveredGesture() -> DriverError {
        switch self {
        case .bridgeConnectionRefused(let context, _), .notDelivered(let context, _):
            return .deliveryUnknown(
                context: context,
                detail: "An earlier gesture of this step had already been delivered; this failure came from a later"
                    + " read of the screen, not from that gesture. \(localizedDescription)")
        case .bridgeUnreachable, .deliveryUnknown, .badResponse, .appNotRunning, .bridgeIdentityMismatch, .staleRef, .clippedOut, .systemAlertBlocked, .argumentRejected,
             .returnKeyInsertsLine, .displayNotApplied, .realTouchElsewhere:
            return self
        }
    }
}

extension DriverError: StepFailureKindProviding {
    /// 到達できなかった(接続拒否・応答なし・アプリのプロセス死・別デバイスへの奪取)/
    /// 到達したがエラー応答、の2つ
    public var stepFailureKind: StepFailureKind? {
        switch self {
        // notDelivered = 送る前に到達不能と確定(refused と同じ側 = 再キューしてよい)。
        // deliveryUnknown = ブリッジ以外の理由で届いたか不明: ブリッジは健全かもしれないので driverUnreachable にせず、
        // run のシナリオ再キュー・ブレーカの対象にしない(再キューは二重実行になりうる)
        case .bridgeUnreachable(let context, _), .bridgeConnectionRefused(let context, _):
            switch context.appFate {
            case .stoppedBySession?: return .appStoppedBySession
            case .inBackground?: return .appInBackground
            case .crashed?, .processGone?: return .appNotRunning
            case .aliveButNotAnswering?, nil: return .driverUnreachable
            }
        case .bridgeIdentityMismatch, .notDelivered: return .driverUnreachable
        // realTouchElsewhere は StepExecutor が XCUITest の本物のタッチへ回すので通常は失敗に出ない。出たときは badResponse(501) と同じ扱い
        case .badResponse, .deliveryUnknown, .realTouchElsewhere: return .driverError
        case .appNotRunning: return .appNotRunning
        case .staleRef: return .staleRef
        case .clippedOut: return .driverError
        case .systemAlertBlocked: return .systemUICovered
        case .argumentRejected, .returnKeyInsertsLine: return .argumentRejected
        case .displayNotApplied: return .displayNotApplied
        }
    }
}

/// この失敗が起きた構成(プラットフォーム込みのブリッジ・実機か)。`DriverError.bridgeUnreachable`/
/// `.bridgeConnectionRefused` の必須の同伴データにする(**既定値を置かない** —— 新しい throw
/// サイトが文脈を渡し忘れたらコンパイルで止める。`OverlayWindowOcclusion` と同じ規律)。
///
/// **`BridgeClient`(iOS xcuitest 用クライアント)は in-app・Android にも使い回されるため、
/// 自分の宛先が3つのどれかを知らない**(BridgeClient.send 参照)。in-app は `InAppDriver`、
/// Android は `AndroidDriver.withBridge` が、境界で正しい context へ付け替えて再 throw する。
public struct DriverErrorContext: Sendable, Equatable {
    public enum Bridge: Sendable, Equatable {
        case iosInApp
        case iosXCUITest
        case android
    }
    public let bridge: Bridge
    public let physicalDevice: Bool
    /// アプリがどうなったかを**測れたときだけ**入る(測れなければ nil = 従来の文言)。in-app ブリッジはアプリの中にいるので、
    /// 接続断の原因は「ブリッジの再起動」でなくアプリの終了。推測では入れない(.ips の発見・自分の terminate の記録だけ)
    public let appFate: AppFate?
    public init(bridge: Bridge, physicalDevice: Bool, appFate: AppFate? = nil) {
        self.bridge = bridge
        self.physicalDevice = physicalDevice
        self.appFate = appFate
    }
    public func with(appFate: AppFate?) -> DriverErrorContext {
        DriverErrorContext(bridge: bridge, physicalDevice: physicalDevice, appFate: appFate)
    }
}

/// 接続断のときにアプリが辿った運命の、測れた事実(`DriverErrorContext.appFate`)
public enum AppFate: Sendable, Equatable {
    /// .ips が見つかった(失敗の detail にそのパスと終了理由がある)
    case crashed
    /// このセッションが `terminate` を撃ち、その後 launch していない
    case stoppedBySession
    /// in-app ブリッジが答えず、**クラッシュ報告が無く、アプリのプロセスは生きている**と確かめた(Simulator だけ。InAppDriver)。
    /// これだけでは固まりか一時停止かは言えない(文言は従来どおり)。`StepExecutor.attributingBackgroundedApp` が前面の照会と合わせて
    /// `inBackground` へ進める材料
    case aliveButNotAnswering
    /// **生きているのに答えず、XCUITest がアプリは前面に無いと答えた**(home・別アプリへ出た後。iOS は背面のアプリを
    /// 約 2 秒で一時停止するので、アプリの中の in-app ブリッジは答えなくなる = ブリッジの故障ではない)。
    /// XCUITest ブリッジへの要求が時間切れになった回も、同じ2つを確かめられれば付く。
    /// 付けるのは `StepExecutor.attributingBackgroundedApp` の1箇所
    case inBackground
    /// **アプリのプロセスが居ない(確かめた)が、クラッシュ報告(.ips)は無い**(外からの停止・OS による終了。このセッションが止めたのではない)。
    /// `AppCrashEvidence.processGone` と同じ事実を1行目で言う(ブリッジの不達として語らない)
    case processGone
}

/// `DriverError.errorDescription` の文言組み立て(純粋関数。`DriverErrorMessageTests` が
/// 構成ごとの文面を等号固定する)。**構成ごとに、その構成で実際に起こりうる原因だけを並べる**
/// —— 負荷テストで、Android の一時的な adb 断に iOS inapp-boost モード向けの案内
/// (「シミュレータ専用」)が付き、iOS xcuitest ランナーを外から殺した接続拒否で
/// 「アプリが落ちた」が第一容疑にされていた(xcuitest はアプリと別プロセスなので的外れ)
/// 止めたアプリを再び動かす手順の案内(1箇所)。`removeApp` で消したアプリは `launchApp()` も「not installed」で落ちるので入れ直しから
public enum StoppedAppAdvice {
    public static func startAgain(afterStopping command: String?) -> String {
        command == "removeApp"
            ? "It was uninstalled: install it again first (installApp()), then launch it (launchApp())"
            : "Launch it first (launchApp())"
    }
}

public enum DriverErrorMessage {
    /// 要求を送った後に切れた・時限切れの手は端末で実行されていることがある(撃ち直すと二重に打つ・押す)。
    /// **操作の呼び手(CLI の操作・ライブ操作)が `DriverError.deliveryUnknownAdvice` 経由で付ける**。
    /// エラー文そのものには含めない(読むだけの呼び出しと、自前の注記を持つ MCP に二重に出さない)
    static let deliveryUnknownNote = " If this was an action (tap, type, swipe, …), it may already have been"
        + " performed or may still be performed: check the screen before repeating it — repeating a type or tap that"
        + " did go through would do it twice."

    public static func unreachable(context: DriverErrorContext, detail: String) -> String {
        // in-app の一時停止の文は当てはまらない(答えなかったのはアプリの外のランナー)。ランナーは直後の前面の照会に答えている
        if context.bridge == .iosXCUITest, context.appFate == .inBackground {
            return "The app under test is in the background, and the XCUITest bridge could not finish this request"
                + " — the bridge itself is fine (it answered the foreground check right after). A person could not do this step"
                + " either" + (detail.isEmpty ? "" : " — \(detail)")
                + FailureTextLayout.remedyLine("Bring the app back first (DSL: tapAppIcon() or launchApp()).")
        }
        if let fate = context.appFate, let text = appFateMessage(fate, detail: detail, physicalDevice: context.physicalDevice,
                                                        refused: false) {
            return text
        }
        let base = "Cannot reach the driver (not running, or slow to respond)."
        let hint: String
        switch context.bridge {
        case .iosInApp:
            hint = " In inapp-boost mode the backgrounded app can be suspended, so TCP is accepted"
                + " but no HTTP response comes back. Check: fleetest bridge up."
        case .iosXCUITest:
            hint = " Check: fleetest bridge up."
        case .android:
            hint = " Check: adb devices, `fleetest doctor`, or try `fleetest bridge up --platform android --serial <serial>` (without --serial it restarts every connected Android device)."
        }
        return detail.isEmpty ? "\(base)\(hint)" : "\(base)\(hint) \(detail)"
    }

    /// アプリの運命が測れているときの先頭の文(bridge up を勧めない。in-app ブリッジはアプリの中にいる)
    /// `refused` = 接続そのものを断られた。実機ではこの Mac 側のトンネルが無い形を含むので「ブリッジは無事」と言わない
    static func appFateMessage(_ fate: AppFate, detail: String, physicalDevice: Bool, refused: Bool) -> String? {
        switch fate {
        case .crashed:
            return "The app under test crashed, and the in-app bridge went down with it" + (detail.isEmpty ? "" : " — \(detail)")
                + FailureTextLayout.remedyLine("Restarting the bridge will not help; launch the app again"
                    + " (DSL: launchApp / MCP: ft_launch / CLI: fleetest launch <bundle-id>).")
        case .stoppedBySession:
            // 止めたコマンド(terminateApp / clearAppData / removeApp / MCP・CLI の terminate)はドライバ層では分からない。名指さない
            // (DSL の失敗には FTRuntime が「stopped it with <command>()」の行を足す)
            // removeApp の後もここへ来る(1行目で launchApp だけを勧めると、入っていないアプリには従えない = 33周目 im4)
            return "The app under test is not running: this session stopped it and has not launched it since"
                + FailureTextLayout.remedyLine("Launch it again (DSL: launchApp / MCP: ft_launch / CLI: fleetest launch <bundle-id>);"
                    + " if it was uninstalled (removeApp), install it first (installApp).")
        case .aliveButNotAnswering:
            return nil
        case .processGone:
            // 入力・ドラッグ等の途中で消えた回は届いた分が分からない(撃ち直さない = DR-136)ので、その可能性も言う
            // 実機のクラッシュ報告(.ips)はこの Mac から読まない(探していない)ので「無かった」と言わない
            return "The app under test is not running ("
                + (physicalDevice ? "this scenario did not stop it; crash reports on a physical device are not read"
                                  : "no crash report was found yet, and this scenario did not stop it") + "),"
                + " so the in-app bridge inside it is gone" + (physicalDevice && refused ? "" : " — the bridge itself is fine")
                + (detail.isEmpty ? "" : " — \(detail)")
                + FailureTextLayout.remedyLine("Launch the app again (DSL: launchApp / MCP: ft_launch / CLI: fleetest launch <bundle-id>)."
                    + " If this step was an input, part of it may already have reached the app before it went away.")
        case .inBackground:
            return "The app under test is in the background, so iOS suspended it and the in-app bridge inside it"
                + " does not answer — the bridge itself is fine. A person could not do this step either" + (detail.isEmpty ? "" : " — \(detail)")
                + FailureTextLayout.remedyLine("Bring the app back first (DSL: tapAppIcon() or launchApp()).")
        }
    }

    public static func connectionRefused(context: DriverErrorContext, detail: String) -> String {
        if let fate = context.appFate, let text = appFateMessage(fate, detail: detail, physicalDevice: context.physicalDevice,
                                                        refused: true) { return text }
        let base = "Connection to the driver was refused (nothing listening on the port)."
        let suspect: String
        switch context.bridge {
        case .iosInApp:
            // 実機は端末との経路(USB トンネル・WiFi)が間に入るので、アプリの死とは言い切らない
            // (経路ごとの事実は BridgeClient が detail に足す: usbTunnelAdvice / lanTransportAdvice)
            suspect = context.physicalDevice
                ? " If this happened mid-run, either the app under test exited (on iOS the in-app bridge"
                    + " lives inside the app) or the link to the physical device was lost — the note in"
                    + " the detail says which when the transport can tell."
                : " If this happened mid-run, the app under test most likely exited or crashed"
                    + " (the in-app bridge lives inside the app, so it becomes unreachable the"
                    + " moment the app dies)."
        case .iosXCUITest:
            suspect = context.physicalDevice
                ? " If this happened mid-run, either the XCUITest runner stopped or the link to the"
                    + " physical device was lost (USB/Wi-Fi) — the note in the detail says which when the"
                    + " transport can tell. On xcuitest the bridge runs in a separate process from the app"
                    + " under test, so a crashed app alone would not explain this."
                : " If this happened mid-run, the XCUITest runner most likely stopped (on xcuitest"
                    + " the bridge runs in a separate process from the app under test, so a crashed"
                    + " app alone would not explain this)."
        case .android:
            suspect = " If this happened mid-run, the Android bridge (a separate instrumentation"
                + " process) most likely stopped — it does not live inside the app under test."
        }
        let checkHint = context.bridge == .android
            ? " If the app has not been started yet, check: adb devices."
            : " If the app has not been started yet, check: fleetest bridge up."
        return "\(base)\(suspect)\(checkHint) Detail: \(detail)"
    }
}

/// Android の `/snapshot` が「アクティブウィンドウの a11y 根が無い」で断るときの本文接頭辞(422)。
/// 同期相手は `AndroidRunner/src/com/example/ftbridge/BridgeRouter.java` の
/// `NO_ACTIVE_WINDOW_ROOT`(片方だけ変えない。`AndroidNoReadableWindowSyncTests` が固定)。
/// **`BridgeDTO.swift` へ置かない** —— あちらはブリッジのソース集合に入っており、ホストしか
/// 読まない定数を足すと dylib/ランナーの指紋が無意味に動く(`WebViewDOMSnapshot.swift` と同じ規律)
public enum AndroidBridgeErrorPrefix {
    public static let noActiveWindowRoot = "no-active-window-root:"
}

/// 前面のアプリを読めなかった(`AppDriver.isAppForeground`)。**false(別のアプリが前面)と区別する**。
/// 画面遷移の途中でも起きるので、待つ呼び手は読み直す
public struct ForegroundUnreadable: Error, LocalizedError, Equatable {
    public init() {}
    public var errorDescription: String? { "the foreground app could not be read" }
}

public enum DriverError: Error, LocalizedError {
    case bridgeUnreachable(context: DriverErrorContext, detail: String)
    /// URLSession レベルで「リクエストがサーバに届いていないことが確実」なエラー
    /// (接続拒否・接続断など)。Android ブリッジの自動再プロビジョン判定に使う
    case bridgeConnectionRefused(context: DriverErrorContext, detail: String)
    case badResponse(status: Int, body: String)
    /// **対象アプリのプロセスが居ないと確かめたので、撃つ前に断った**(503)。XCUITest ランナーの `requireLiveApp`
    /// (`ErrorResponse.reason == BridgeAPI.appNotRunningReason`)と、ホストのプロセスの照会(`AppAttachDriver`)。detail は断りの文言
    case appNotRunning(detail: String)
    /// F8b: 事前確認の /status がドライバ自体には届いたが、接続先が期待したデバイスと違った
    /// (ポートが別デバイスのブリッジに奪われた)。detail は BridgeIdentityCheck.verdict が
    /// 組み立てる、事実だけの完成文(呼び出し元で追加の前置きをしない)
    case bridgeIdentityMismatch(String)
    /// ブリッジが「ref が指していた要素はもう同じ場所に居ない」と**何も撃たずに**断った
    /// (`ErrorResponse.reason == BridgeAPI.staleRefReason`)。撃っていないので、木を撮り直して引き直し、
    /// 撃ち直してよい拒否の1つ。detail はブリッジの文言
    case staleRef(detail: String)
    /// ブリッジが「押す点は対象を切り取る祖先の描画域の外で、代わりに押せる可視域も無い」と**何も撃たずに**断った(`BridgeAPI.clippedOutReason`)。
    /// 木が古いのではなく容器に切り取られている事実なので、stale-ref とは言わない。撃ち直しの扱いは `isRetryableStaleRef`。detail はブリッジの文言
    case clippedOut(detail: String)
    /// システムアラートが前面にあって、ブリッジが**届けていないと確定できる**形で断った
    /// (`ErrorResponse.reason == BridgeAPI.systemAlertBlockedReason`。今は XCUITest ランナーの `/tap` だけ)。
    /// 登録(iosAlertHandler)があれば閉じてから撃ち直してよい。detail はブリッジの文言(題名・ボタンを含む)
    case systemAlertBlocked(detail: String)
    /// in-app ブリッジが、押す前の当たり判定で「中心で本物のタッチを受けるのは要素と無関係な view」と見て**何も押さずに**断った
    /// (`ErrorResponse.reason == BridgeAPI.realTouchElsewhereReason`・`TapRequest.handOffWhenHitElsewhere` を頼まれたときだけ)。
    /// 届いていないと確定しているので、StepExecutor が同じ点へ XCUITest の本物のタッチを送ってよい。detail はブリッジの文言(表示だけ)
    case realTouchElsewhere(detail: String)
    /// ブリッジが**要求の値(と焦点の欄の状態)だけで撃つ前に**断った(`ErrorResponse.reason == BridgeAPI.invalidArgumentReason`。今は in-app の
    /// 画面の外の座標)。同じ要求は同じ断りになるので撃ち直さない。レーンの連続失敗に数えない。detail はブリッジの文言
    case argumentRejected(detail: String)
    /// in-app ブリッジが「焦点の Flutter の欄のリターンキーは既定(↵ = 改行)で、in-app から発火できる動作が無い」と**何も撃たずに**断った
    /// (`ErrorResponse.reason == BridgeAPI.returnKeyInsertsLineReason`・409)。入力系の 409 と同じく XCUITest の Enter へ回してよい
    /// (`isTextInputFallback`)。hideKeyboard だけは回さない(改行が入って値が変わり、閉じない)。detail はブリッジの文言
    case returnKeyInsertsLine(detail: String)
    /// **何も送っていないと確定している**到達不能(送る前の門で断った: 端末が adb shell に答えない・`adb forward` が張れない等)。
    /// `bridgeConnectionRefused` と違い URLSession 由来ではなく、ブリッジ以外(adb 等)の理由。
    /// 撃ち直しの判定(`isDefiniteDeliveryFailure`)は URLError だけを見る別の層なので、この case は含めない
    /// (自動リトライの根拠を増やさない)。MCP では「届いたか不明」の注記を付けない
    case notDelivered(context: DriverErrorContext, detail: String)
    /// **ブリッジ以外の理由で、届いたか分からない**(gRPC の途中の失敗等)。ブリッジの生死は言わない。撃ち直さない
    case deliveryUnknown(context: DriverErrorContext, detail: String)
    /// 端末の表示条件(外観・文字サイズ)が設定されたのに、in-app のアプリが受け取っていない(`DisplayAppCheck`)。
    /// ブリッジは答えている・操作は撃っていない。detail は期待値とアプリの申告の事実だけの完成文
    case displayNotApplied(detail: String)

    public var errorDescription: String? {
        switch self {
        case .bridgeUnreachable(let context, let detail):
            return DriverErrorMessage.unreachable(context: context, detail: detail)
        case .bridgeConnectionRefused(let context, let detail):
            return DriverErrorMessage.connectionRefused(context: context, detail: detail)
        case .badResponse(let status, let body):
            // **status 0 は数字を出さない** —— 外部コマンドが終了コード 0 のまま出力で失敗を告げた形
            // (am start の「Error: Activity not started」・pm の「Success」無し)で、「error (0)」は矛盾して読める
            return status == 0 ? "The driver returned an error: \(body)"
                : "The driver returned an error (\(status)): \(body)"
        case .appNotRunning(let detail):
            return "The driver returned an error (503): \(detail)"
        case .bridgeIdentityMismatch(let detail):
            return detail
        case .staleRef(let detail):
            return "The driver refused to act on a stale reference; nothing was sent. Take a new snapshot and"
                + " resolve the target again. \(detail)"
        case .clippedOut(let detail):
            return "The driver did not act: the point to touch is cut off by a container that clips the target, and no visible"
                + " part of the target could be touched instead; nothing was sent. \(detail)"
        case .systemAlertBlocked(let detail):
            return "The driver returned an error (422): \(detail)"
        case .argumentRejected(let detail):
            return "The driver returned an error (422): \(detail)"
        case .realTouchElsewhere(let detail):
            return "The driver returned an error (501): \(detail)"
        case .returnKeyInsertsLine(let detail):
            return "The driver returned an error (409): \(detail)"
        case .notDelivered(_, let detail):
            return "The action was not sent: the device could not be reached, and nothing was sent to it. \(detail)"
        case .deliveryUnknown(_, let detail):
            return "Whether the action reached the device is unknown. \(detail)"
        case .displayNotApplied(let detail):
            return detail
        }
    }

    /// 「このブリッジでは原理的に実行できない」応答か = XCUITest へ回してよいか。
    /// **501 と「ルート不明の 404」だけ**。
    /// - 409 は含めない: キーウィンドウ不在・セッション消失といった一時的競合にも使われ、
    ///   フォールバック判定に使うと「アプリが前面に無い」状況を隠して別画面を操作しかねない
    /// - 404 は in-app では ref 不明(スナップショット取り直しが要る本物の失敗)にも使われるため、
    ///   ルート不明を表す本文前置でだけ拾う(両ブリッジとも "not found: METHOD PATH" 書式。
    ///   InAppBridge.handle / Runner の BridgeRouter.handle と同期が必要)
    public static func isBridgeIncapable(_ error: Error) -> Bool {
        guard let driverError = error as? DriverError,
              case .badResponse(let status, let body) = driverError else { return false }
        return status == 501 || (status == 404 && body.hasPrefix("not found:"))
    }

    /// 501 のうち、その時の画面だけの断り(アプリが今だけ止めている一覧・手前の面に覆われた一覧・指で送る SwiftUI の一覧)か(ブリッジの能力ではないので、以後の送りまで XCUITest へ固定しない)
    static func isOneOffScrollRefusal(_ error: Error) -> Bool {
        guard case .badResponse(501, let body)? = error as? DriverError else { return false }
        return [BridgeAPI.scrollHeldPrefix, BridgeAPI.scrollCoveredPrefix, BridgeAPI.scrollNeedsFingerPrefix].contains(where: body.hasPrefix)
    }

    /// ブリッジが「アクティブウィンドウの a11y 根が無い」と申告した応答か。
    /// **status と宣言した本文接頭辞で見る**(自由文の一致ではない。接頭辞は
    /// AndroidRunner/src/com/example/ftbridge/BridgeRouter.java の NO_ACTIVE_WINDOW_ROOT と同期
    /// = AndroidBridgeErrorPrefix.noActiveWindowRoot)。**`isBridgeIncapable` の「404 は
    /// "not found:" 前置でだけ拾う」と同じ立場** —— 422 は他の一時的競合にも使われるため
    public static func isNoReadableWindow(_ error: Error) -> Bool {
        guard let driverError = error as? DriverError,
              case .badResponse(let status, let body) = driverError else { return false }
        return status == 422 && body.hasPrefix(AndroidBridgeErrorPrefix.noActiveWindowRoot)
    }

    /// Android ブリッジの pressEnter の断りのうち「焦点の欄は Enter が改行になるが木に無い」の目印(InputInjector.pressImeEnter・
    /// AndroidDriver.pressEnterAbort と同期。文言ではなく目印で見る)。DSL の失敗文の対処の出し分けに使う
    public static let multiLineNotInTreeMarker = "multi-line-not-in-tree"

    /// pressEnter の断りが「改行の欄が木から落ちた」か。409 の本文に目印を含むかで見る(本文は JSON に包まれうるので接頭辞にしない。
    /// 他の 409 の本文にこの語は無い)
    public static func isMultiLineNotInTreeRefusal(_ error: Error) -> Bool {
        guard let driverError = error as? DriverError, case .badResponse(409, let body) = driverError else { return false }
        return body.contains(multiLineNotInTreeMarker)
    }

    /// 入力系(pressEnter・type(ref: nil))が一時的競合で失敗したか = 別ドライバ(XCUITest)へ
    /// 回してよいか。**409 だけ**(in-app が非 UIKit 入力欄(Compose/Flutter 等)で first responder を
    /// 張れない兆候。type は要素個別のフォーカス有無に依存する一時的競合であって、
    /// isBridgeIncapable が表す「このブリッジでは原理的に無理」とは事情が違う ——
    /// hideKeyboard が 409 でなく isBridgeIncapable で判定する理由もこの区別から来る)
    public static func isTextInputFallback(_ error: Error) -> Bool {
        guard let driverError = error as? DriverError else { return false }
        if case .returnKeyInsertsLine = driverError { return true }
        guard case .badResponse(let status, _) = driverError else { return false }
        return status == 409
    }

    /// clearInput(ref なし)のフォールバック判定: 409(isTextInputFallback と同じ、in-app の対象なし/
    /// フォーカス無しという一時的競合)、422(XCUITest ランナー側で同じ事情を表す status。
    /// **あちらは 409 を使えない** —— SessionRecoveryDriver が 409 をセッション消失と断定するため。
    /// BridgeRouter.handleClear 参照)、または isBridgeIncapable(このブリッジでは未対応)。
    /// **isTextInputFallback とは別関数にする** —— 対象 status の集合が type/pressEnter と違うので、
    /// 1つに畳むと呼び出し側が clearInput 専用の 422 を type にも誤って許してしまいかねない
    public static func isClearInputFallback(_ error: Error) -> Bool {
        if isBridgeIncapable(error) { return true }
        guard let driverError = error as? DriverError,
              case .badResponse(let status, _) = driverError else { return false }
        return status == 409 || status == 422
    }

    /// URLError のうち、接続そのものが成立しなかったことが確実なものだけを true とする
    /// (タイムアウト・キャンセル等、届いた可能性が残るものは false = 安全のためリトライしない)。
    /// .networkConnectionLost は接続確立後の切断でも出る=届いて処理された可能性が残るため含めない
    /// (Android withBridge が true 時に operation を再実行するので、含めると tap 等が二重実行されうる)
    public static func isDefiniteDeliveryFailure(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .cannotConnectToHost, .notConnectedToInternet, .cannotFindHost:
            return true
        default:
            return false
        }
    }
}

/// activate 未対応ドライバ(InAppDriver/SystemUIDriver 等)は launch(再起動)にフォールバックする。
public extension AppDriver {
    func terminate(bundleID: String) async throws { try await terminate() }
    /// 既定は「答えられない」。**答えられるのは XCUITest ランナーを包むドライバだけ**で、
    /// in-app は自プロセスしか見えず、Android は木の根が active window なので判定自体が要らない
    func systemAlert() async -> Probe<SystemAlertProbeResponse> { .notAnswerable }
    func systemUITree() async -> Probe<SnapshotResponse> { .notAnswerable }
    /// 既定は「答えられない」。答えられるのは XCUITest ブリッジを話す BridgeClient だけ
    func systemUICovering() async -> Probe<SystemUICoveringResponse> { .notAnswerable }
    func keyguardShowing() async -> Probe<Bool> { .notAnswerable }
    func systemUIHoldsInputFocus() async -> Probe<Bool> { .notAnswerable }
    func foregroundAppID() async -> Probe<String> { .notAnswerable }

    var lastActionNote: String? { nil }
    /// 既定は「分からない」。答えられるのは**位置を直接動かせる**ドライバ(AndroidDriver の
    /// CDP 経路・in-app の contentOffset 経路)だけ。**包むドライバは中のドライバの答えを
    /// 素通しすること**(捨てると端送りが毎回ホストの署名判定まで回る)
    var reachedEdgeOnLastSwipe: Bool? { nil }
    var lastTapHitAreaMiss: TapHitAreaMiss? { nil }
    var lastBackCrossedTappables: Bool { false }
    var lastTapDelivery: TapDelivery? { nil }
    func tapProbe(x: Double, y: Double) async -> TapProbeResponse? { nil }
    func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? { nil }
    func pageFocus(_ request: PageFocusRequest) async -> PageFocusAnswer? { nil }
    func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply? { nil }
    func semanticsOrder() async -> SemanticsOrderResponse? { nil }
    func inAppApplicationState() async -> String? { nil }
    func inAppBackGesture() async -> BackGestureFactsResponse? { nil }
    func inAppDisplayReport() async -> InAppDisplayReport? { nil }
    /// 既定は「答えられない」。答えられるのは XCUITest ブリッジを話す BridgeClient だけ
    func hitTest(ref: Int) async throws -> HitTestAnswer { .unavailable }
    func hitTestWithPoint(ref: Int) async throws -> HitTestDetail { HitTestDetail(answer: try await hitTest(ref: ref)) }
    func hitTest(query: HitTestQuery) async -> HitTestAnswer { .unavailable }
    func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail { HitTestDetail(answer: await hitTest(query: query)) }
    func elementRenderer(ref: Int) async -> String? { nil }
    var lastLaunchTiming: LaunchTiming? { nil }

    /// 既定は用途を落として通常 swipe に委譲する(ラッパードライバはこれで素通しになる)。
    /// 用途を実際に送るのは HTTP を話す BridgeClient / AndroidDriver だけ
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        try await swipe(direction)
    }

    /// キャッシュを捨てて撮り直す snapshot。**Android だけが実装を持つ**(a11y ノードは
    /// キャッシュ供給で、IME 等が前面のとき数秒古いツリーを返し続ける)。コストが高い
    /// (1 snapshot あたり約 +65ms)ので、検証が期限切れで失敗と決まる直前の1回にだけ使う。
    /// iOS 系は鮮度問題を持たないので既定の素通しでよい。
    /// **ラッパードライバを足すときは転送すること**(素通しのままだと最内の Android へ届かない)
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        try await snapshot()
    }

    func observationSnapshot() async throws -> SnapshotResponse {
        try await snapshot()
    }

    /// false のドライバでは検証側が取り直しの周回そのものを行わない(無駄な1周を増やさない)
    var supportsCacheBypass: Bool { false }

    var treeLagsBehindMotion: Bool { false }

    /// 既定は未検証(false)= StepExecutor 側の読み返しが働く安全側。検証済みドライバだけが true を宣言する
    var verifiesTypedText: Bool { false }

    /// 既定は false(待たない側)。XCUITest ランナーのクライアントだけが true を宣言する
    var tapsWithSystemTouch: Bool { false }
    var retapsFocusedFieldWithoutPriorTap: Bool { false }
    var clearsEmptyFieldWhileTyping: Bool { false }

    /// 既定は 1(木が pt = iOS 系)。px で木を返す Android だけが密度を申告する
    var pointScale: Double { 1 }

    /// 既定は nil(除外なし)。答えられるのは Android(AndroidDriver)だけ
    func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? { nil }

    func backGestureBandReadFailure() -> String? { nil }

    func activate(bundleID: String) async throws {
        try await launch(bundleID: bundleID)
    }

    /// **activate へ倒さない** —— 向け直せないことより、画面を壊すほうが害が大きい
    /// (要件の doc 参照)。呼び手は失敗を「向け直せなかった」として扱う
    func attach(bundleID: String) async throws {
        throw DriverError.badResponse(
            status: 501, body: "This driver cannot point its session at an app without activating it")
    }

    func openAppSwitcher() async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support the app switcher")
    }

    func home() async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support the home button")
    }

    func back() async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support going back")
    }

    func clearInput(ref: Int?) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support clearing input")
    }

    func hideKeyboard() async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support hiding the keyboard")
    }

    func hideKeyboardIfShown() async throws -> Bool {
        try await hideKeyboard()
        return true
    }

    func clearAppData(bundleID: String) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support clearing app data")
    }

    func openURL(_ url: String, bundleID: String?) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support opening a URL")
    }

    func addMedia(path: String) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support adding media to the photo library")
    }

    /// 既定は no-op: 実装を持つのは springboard の /session を張れる接続(BridgeClient=XCUITest
    /// 接続)だけ。他のドライバは黙って通す(取りこぼしより誤爆を避ける側に倒す)
    func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async {}

    func captureKeyboardStateOnNextSnapshot() {}

    /// 既定は no-op(上限を持たないドライバ = 上げようがない)。ブリッジ接続を持つ
    /// ドライバとラッパーだけが実装する
    func raiseElementLimitOnNextSnapshot(_ max: Int?) {}

    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support point-to-point drag")
    }

    func press(x: Double, y: Double, duration: Double) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support long-press by coordinates")
    }

    func hold(x: Double, y: Double, duration: Double) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support hold")
    }

    /// 実装を持たないドライバの既定。501 = ホストが typeDriver(XCUITest)へ回す合図
    /// (in-app は自前描画フレームワーク向けに実装を持つ。UIKit/SwiftUI は
    /// 合成タッチを受理しないので、あちらが 501 を返して XCUITest へ回る)
    func doubleTap(x: Double, y: Double) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support double tap")
    }

    func pinch(frame: FTRect?, identifier: String?, scale: Double,
               durationSeconds: Double) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support pinch")
    }

    func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                        value: String) async throws -> PickerValueOutcome {
        throw DriverError.badResponse(status: 501, body: "This driver does not support setting a picker value")
    }

    func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                        value: Double) async throws -> SliderValueOutcome {
        throw DriverError.badResponse(status: 501, body: "This driver does not support setting a slider value")
    }

    func waitForSettle(_ request: WaitForSettleRequest, timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        throw DriverError.badResponse(status: 501, body: "This driver cannot capture the whole screen (waitForSettle)")
    }

    func prepareResponseMeasurement(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult {
        throw DriverError.badResponse(status: 501, body: "This driver does not support response measurement")
    }

    func fetchResponseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation {
        throw DriverError.badResponse(status: 501, body: "This driver does not support response measurement")
    }

    func stopResponseObservation() async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support response measurement")
    }

    func collectResponseMeasurement() async throws -> ResponseCollectResult {
        throw DriverError.badResponse(status: 501, body: "This driver does not support response measurement")
    }

    /// 501 = ホストが typeDriver(XCUITest)へ回す合図(in-app ブリッジは /gesture を持たない)
    func gesture(_ request: GestureRequest) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support multi-point gestures")
    }

    func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        throw DriverError.badResponse(status: 501, body: "This driver does not support rotation")
    }

    func restoreOrientationIfNeeded() async throws {}

    func settleAfterRotation(to orientation: FTOrientation) async throws {}

    func consumeRotationUnconfirmed() -> String? { nil }

    func setHingeAngle(degrees: Double) async throws {
        throw DriverError.badResponse(status: 501, body: "This driver cannot fold or unfold the device")
    }

    func foldObservation() async -> FoldObservation? { nil }

    func continueAfterFold() async {}

    func pressEnter() async throws {
        throw DriverError.badResponse(status: 501, body: "This driver does not support pressing the Enter key")
    }
}
