// XCUITestランナー内蔵HTTPサーバへのクライアント。AppDriver の iOS 実装。

import Foundation
import FTCore
import Synchronization

public final class BridgeClient: AppDriver, Sendable {
    /// 可変状態はすべてここに集約(スナップショット/スワイプ/回転の各状態)。
    /// withLock の中で await・I/O をしない。複合の読み書き(消費・取り出し)は1回の withLock で行う
    struct Mutable {
        var token: String?
        var tokenReloader: @Sendable () -> String? = { nil }
        var lastActionNote: String?
        var pendingElementLimit: Int?
        var resolvedBrowserDOMTarget: BrowserDOMTarget??
        var browserDOMCenters: [Int: (x: Double, y: Double)] = [:]
        /// `readAppWebViewsFromPage()` で立てる(MCP だけ)
        var readsAppWebViewsFromPage = false
        /// 差し込んだ Web の入力欄 → ランナーの a11y の欄の ref(`WebViewDOM.bridgeRefMap`)
        var domBridgeRefs: [Int: Int] = [:]
        var appWebPage: AppWebPage?
        /// 差し替え口(テスト用)
        var readAppWebPage: @Sendable (_ udid: String, _ bundleID: String) async -> Result<AppWebViewInspector.Reading, AppWebViewInspector.Unread>
            = { await AppWebViewInspector.read(udid: $0, bundleID: $1) }
        /// このクライアントが最後に受けた /snapshot の ref → 期待(identifier・型)。ref を撃つ要求に添える
        var refExpectations: [Int: RefExpectation] = [:]
        /// 同じ /snapshot の ref → 値の文字数(/clear の待ちに足す)
        var refValueLengths: [Int: Int] = [:]
        /// 対象アプリの UI フレームワーク(ホストが `setAppUIFramework` で渡す)。ref なしの type / clear の
        /// `focusTapWhenImeHidden` を決める。nil = 不明
        var appUIFramework: AppUIFramework?
        var atEdgeOnLastSwipe: Bool?
        var lastTapHitAreaMiss: TapHitAreaMiss?
        var lastTapDelivery: TapDelivery?
        var lastBackCrossedTappables = false
        var originalOrientation: FTOrientation?
        /// 直近の rotate の応答の `unconfirmed`(`consumeRotationUnconfirmed` が読んで捨てる)
        var rotationUnconfirmed: String?
        /// 撮り方(`screenshot`)。最初の1回に /status の multiDisplay で決めて使い回す(画面の枚数は機種で決まる)
        var screenCapture: ScreenCapture?
    }
    let mutable: Mutex<Mutable>

    /// /screenshot の撮り方。multiDisplay(Duo)は撮るたびに表示中の画面を devicectl で確かめて `display=` を付ける
    enum ScreenCapture: Equatable {
        case single
        case multiDisplay(udid: String)
    }

    let baseURL: URL
    /// 接続先ポート。`.fleetest/bridge-<port>.device`(実機の記録)を読むために保持する
    /// — baseURL の文字列から逆算しない(host:port の往復に依存すると URL 生成規則が
    /// 変わったときに静かに壊れる)
    let port: UInt16
    let session: URLSession
    /// per-endpoint の壁時計上限(秒)。既定は Timeout.interaction/session。
    /// テスト seam(下の internal init)経由でのみ短縮注入できる
    let interactionTimeout: TimeInterval
    let sessionTimeout: TimeInterval
    /// 実機の UDID(nil = シミュレータ)。install の simctl / devicectl 分岐と、`fleetest launch` の
    /// インストール確認(実機の /status は udid を返さない)に使う
    public let physicalUDID: String?
    /// 既知のシミュレータ UDID(ワーカー構築時に分かっている場合だけ入る。nil = ブリッジに聞く)。
    /// **これが無いと removeApp() の直後に installApp() できない** —— 対象の特定が `status()` に
    /// 依存するため、アプリごと in-app ブリッジを消した後は「入れる先を教えてくれる相手」が
    /// 居なくなる(受け手報告)
    let simulatorUDID: String?
    /// 実機ブリッジ接続時だけ非 nil(LAN・USB トンネルのどちらも)。BridgeAPI.bridgeTokenHeader で送る。
    /// **トークンの要否は宛先がループバックかでは決まらない** —— 実機は USB トンネル経由でも
    /// 到達先はループバックだが、ブリッジ側は `FT_BIND_ALL=1` で fail-closed に認証を要求する
    /// (IOSDeviceTransport.establish 参照)。呼び出し元が `token:`/`endpoint:` で明示しないときは
    /// `inferredToken` が代わりに解決する(既定の推測。詳細はそちらの doc)。
    /// **argv/env で他プロセスへ渡さない** —— 共有ランナー機は全員同一 UNIX ユーザーなので
    /// argv は `ps -E` で見え、拡張の孤児掃除(orphanSweep)や LocalStreamHolder が実際に
    /// `ps -E` を撃って出力をログへ流す経路がある。台帳ファイル(.fleetest/bridge-<port>.endpoint)
    /// 経由なら露出面が増えない
    private(set) var token: String? {
        get { mutable.withLock { $0.token } }
        set { mutable.withLock { $0.token = newValue } }
    }
    /// **401 を受けたときに台帳の token を読み直す口**(既定 = `.fleetest/bridge-<port>.endpoint`)。
    /// ブリッジを起動し直すと token が変わり、init で固定した値のままでは以後すべて 401 で
    /// 「接続断」とも扱われず戻れなかった(実機 iPhone 13)。読み直して**1 回だけ**撃ち直す。
    /// テストは差し替えて注入する
    var tokenReloader: @Sendable () -> String? {
        get { mutable.withLock { $0.tokenReloader } }
        set { mutable.withLock { $0.tokenReloader = newValue } }
    }
    /// `SettleOverride.skip` の間だけ `X-FT-Settle: 0` を載せる(BridgeAPI.settleHeader)。nil = ヘッダ無し = 従来どおり整定
    static func settleHeaderValue(skip: Bool) -> String? { skip ? "0" : nil }
    /// `StableBeforeTouchOverride.seconds` を毎回載せる(BridgeAPI.stableBeforeTouchHeader。in-app・Android は無視する)。
    /// 載せないと、プロファイルの値がランナーの既定に黙って負ける
    static func stableBeforeTouchHeaderValue(seconds: Double) -> String { String(seconds) }

    /// tap(ref:) が受け取った OKResponse.note(AppDriver.lastActionNote 参照)。
    /// tap(ref:) 呼び出しの冒頭で必ずクリアする(残ると別ステップに誤って付く)。
    public internal(set) var lastActionNote: String? {
        get { mutable.withLock { $0.lastActionNote } }
        set { mutable.withLock { $0.lastActionNote = newValue } }
    }

    /// **前提: この接続先は XCUITest ランナー**(BridgeRouter.handleType が読み返し済み)。
    /// **InAppDriver は同じ HTTP プロトコルを in-app ブリッジへ話すのに使うため、この既定 true を
    /// そのまま転送しない**(InAppDriver.verifiesTypedText は固定 false で上書きする)
    public var verifiesTypedText: Bool { true }
    /// XCUITest ランナーの `/type` は `clearFirst` を読む。in-app の `/type` は読まないので InAppDriver は false で上書きする
    public var clearsEmptyFieldWhileTyping: Bool { true }
    /// 同じ前提(接続先は XCUITest ランナー)。InAppDriver は false で上書きする
    public var tapsWithSystemTouch: Bool { true }
    /// XCUITest ランナーの木は慣性の途中を 100〜170ms おきにしか映さない(AppDriver の宣言)。
    /// in-app ブリッジへ向けたときは包む InAppDriver が false を返す
    public var treeLagsBehindMotion: Bool { true }

    /// per-endpoint の壁時計上限(秒)の既定値。init の 120 は未指定エンドポイントのフォールバック。
    /// URLRequest.timeoutInterval で config の既定を1リクエスト単位に上書きする。
    /// **public**: `ApiLiveServe`(Sources/fleetest/ApiLiveCommand.swift)の command watchdog が
    /// launch/activate の猶予としてそのまま参照する(数字をリテラルで重複させない)
    public enum Timeout {
        /// **public**: AndroidDriver.rotate の待ちの安全上限が参照する
        public static let interaction: TimeInterval = 20  // tap/swipe/type/press/drag
        // snapshot は a11y ツリー直列化で並列飽和時に伸びるため session 側に置く(誤爆回避)
        public static let session: TimeInterval = 45  // launch/activate/screenshot/status/terminate/snapshot/appswitcher/home
        /// 実機の `devicectl device install/uninstall app` に与える timeout(install/uninstall の
        /// Shell.run 呼び出しが参照)。**public**: ApiLiveServe の install の watchdog 猶予も同じ値を使う
        public static let physicalInstall: TimeInterval = 600
    }

    /// press/drag/pinch の1リクエスト予算。**根拠**: これらは `duration`/`durationSeconds` を
    /// 渡すぶんだけランナー側がジェスチャの実行に時間を使う(XCUITest の press/pinch は
    /// 指を動かし切るまで応答を返さない)。DSL 側の `holdSeconds`/`durationSeconds` に上限は無いため、
    /// 固定の `interactionTimeout`(既定 20s)だけでは長い指定(例: 25s)がランナーの応答より
    /// 先にホスト側でタイムアウトし、**まだ押している最中に** bridgeUnreachable を誤って報告する。
    /// 床は `interactionTimeout`(duration 0 以下・duration を持たない操作はこれまでどおり)
    func timeout(forDuration duration: TimeInterval) -> TimeInterval {
        interactionTimeout + max(duration, 0)
    }

    /// `/type` で打つ1文字あたりに足す秒数。**根拠**: XCUITest の `typeText` は打ち終えるまで応答を返さず、
    /// 1文字ずつ打つ(実測: iOS 27.2 の Simulator で `m`×300 = 5.96s・`k`×600 = 11.0s・`🙂`×300 = 8.32s = 約 18〜28ms/文字)。
    /// 固定の 20s では 3000 文字(約 55s)が打っている最中にホストで時間切れになり「Cannot reach the driver」を返していた(OI-205)。
    /// 実測の約 2 倍を取る(負荷・実機の遅さの分)。**尽きたとき**: 打っている最中に時間切れ = 従来の到達不能の失敗(何回届いたか分からない
    /// = 撃ち直さない)。ライブ操作の見張りの猶予(`ApiLiveServeCommand.watchdogAllowanceSeconds` と拡張の `serveCommandAllowanceMs`)も同じ値
    public static let typeSecondsPerCharacter: TimeInterval = 0.05

    /// 打つ文字数ぶんの時間を足した `/type` の予算(床は `interactionTimeout`)
    public static func typeAllowance(for text: String) -> TimeInterval {
        Double(text.count) * typeSecondsPerCharacter
    }

    /// `/clear` の予算。ランナーは欄の文字数ぶん delete を打つ(約 18〜28ms/字)ので、値の長さぶん足す(`/type` の
    /// `typeAllowance` と同じ形)。**長さ = このクライアントが直近の木で見た ref の値**。引けない(木を撮っていない・ref 無し・
    /// 値が無い)ときは足さず従来の固定。伏せ字・省略された値は実長より短く見える = 足りない側へ倒れるだけ(従来の固定と同じ)
    static func clearTimeout(base: TimeInterval, valueLength: Int?) -> TimeInterval {
        base + Double(max(valueLength ?? 0, 0)) * ClearChunking.hostSecondsPerCharacter
    }

    func timeout(forTypedText text: String) -> TimeInterval {
        interactionTimeout + Self.typeAllowance(for: text)
    }

    /// timeoutSeconds: 既定 120 秒(launch や snapshot は数秒かかることがある)。
    /// ポート範囲のスキャン(生存確認)には短い値を渡す。
    /// per-endpoint 既定(interaction/session)は URLRequest.timeoutInterval として config 側を
    /// 上書きするため、timeoutSeconds でクランプしないと短い指定が無効化される(実害:
    /// scanBridgeStatuses の 1s が status() の 45s に化け、suspend ゾンビ存在時に
    /// monitor/list-devices のスキャンが毎回 45s 待った)
    /// token: 省略時は `inferredToken(host:port:physicalUDID:)` が推測する。**呼び出し元が
    /// 既に解決済みの `BridgeEndpoint` を持っているなら、推測させず `init(endpoint:)` を使うこと**
    /// —— host だけを取り出してここへ渡すと token を静かに失う(usb トンネルは host が
    /// ループバックのままなので、この convenience init の既定推測でも拾えないことがある)
    public convenience init(port: UInt16 = BridgeAPI.defaultPort, timeoutSeconds: TimeInterval = 120,
                            host: String = BridgeEndpoint.loopbackHost,
                            token: String? = nil,
                            physicalUDID: String? = nil,
                            simulatorUDID: String? = nil) {
        self.init(port: port, timeoutSeconds: timeoutSeconds,
                  interactionTimeout: min(Timeout.interaction, timeoutSeconds),
                  sessionTimeout: min(Timeout.session, timeoutSeconds),
                  host: host,
                  token: token ?? Self.inferredToken(host: host, port: port, physicalUDID: physicalUDID),
                  physicalUDID: physicalUDID, simulatorUDID: simulatorUDID)
    }

    /// **宛先からトークンの要否を推測しない**。呼び出し元が `BridgeEndpoint` を解決済み
    /// (provision・XCUIBridgeResolver 等)なら、host だけ取り出さずこちらを使うこと。
    /// endpoint.host が usb トンネルのループバックでも endpoint.token をそのまま送る
    public convenience init(endpoint: BridgeEndpoint, timeoutSeconds: TimeInterval = 120,
                            physicalUDID: String? = nil,
                            simulatorUDID: String? = nil) {
        self.init(port: endpoint.port, timeoutSeconds: timeoutSeconds,
                  interactionTimeout: min(Timeout.interaction, timeoutSeconds),
                  sessionTimeout: min(Timeout.session, timeoutSeconds),
                  host: endpoint.host, token: endpoint.token,
                  physicalUDID: physicalUDID, simulatorUDID: simulatorUDID)
    }

    /// **判断の軸は「宛先がループバックか」ではなく「そのブリッジが token を要求するか」**。
    /// 実機は USB トンネル(到達先はループバック)でも LAN と同じく `FT_BIND_ALL=1` で token を
    /// 要求する(BridgeLauncher.bridgeToken 参照)ため、host だけでは判別できない。
    /// physicalUDID を渡す呼び出し元は「実機だと分かっている」ので host を問わず台帳を読む。
    /// **physicalUDID が無いときは非ループバックのときだけ読む**(既存の最適化を保つ —— シミュレータの
    /// ポートスキャンは範囲を並列で読むため、当たらない読みを増やさない)
    static func inferredToken(host: String, port: UInt16, physicalUDID: String?) -> String? {
        guard host != BridgeEndpoint.loopbackHost || physicalUDID != nil else { return nil }
        return (try? RepoRoot.find()).flatMap { BridgeEndpoint.load(port: port, repoRoot: $0).token }
    }

    /// テスト専用 seam: interaction/session の予算を短縮注入する(未応答ブリッジのタイムアウト
    /// 検証等)。公開 init(port:timeoutSeconds:) はこれを既定予算付きで呼ぶだけで公開 API は不変。
    /// host はシミュレータ(ホストとネットワークスタックを共有)では常に 127.0.0.1。
    /// iOS 実機だけ LAN IP か usb トンネルのループバックを渡す(BridgeEndpoint 参照)。
    /// **token は呼び出し元(上の2つの convenience init)が解決済みの値を渡す**——
    /// ここではもう推測しない(推測は inferredToken の1箇所に閉じる)
    init(port: UInt16, timeoutSeconds: TimeInterval = 120,
        interactionTimeout: TimeInterval, sessionTimeout: TimeInterval,
        host: String = BridgeEndpoint.loopbackHost,
        token: String? = nil,
        physicalUDID: String? = nil,
        simulatorUDID: String? = nil) {
        // host は BridgeEndpoint.load が検証済みのはずだが、二重の備えとして loopback へ倒す
        // (loopbackHost は固定の妥当な値なのでこの URL 生成自体は失敗しない)
        self.baseURL = URL(string: "http://\(host):\(port)")
            ?? URL(string: "http://\(BridgeEndpoint.loopbackHost):\(port)")!
        self.port = port
        self.physicalUDID = physicalUDID
        self.simulatorUDID = simulatorUDID
        // init 内は self のプロパティ経由にせず Mutex を直接組む(全格納プロパティ確定前)
        self.mutable = Mutex(Mutable(token: token, tokenReloader: {
            (try? RepoRoot.find()).flatMap { BridgeEndpoint.load(port: port, repoRoot: $0).token }
        }))
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutSeconds
        self.session = URLSession(configuration: config)
        self.interactionTimeout = interactionTimeout
        self.sessionTimeout = sessionTimeout
    }

    // MARK: - AppDriver

    public func snapshot() async throws -> SnapshotResponse {
        try await snapshot(query: nil)
    }

    /// `AppDriver.hittable`。**XCUITest ブリッジだけが答えられる**(in-app / Android は既定の nil)。
    /// 版 67 より古いブリッジは 404 を返すので、その場合も nil(呼び手は黙る)。
    /// 費用は対象1件で 72〜146ms(実測)なので、**呼び手が疑ったときだけ**呼ぶこと
    /// POST /tapprobe(in-app ブリッジだけが答える。XCUITest ランナーは経路を持たず 404)。失敗は全部 nil = 答えられない
    public func tapProbe(x: Double, y: Double) async -> TapProbeResponse? {
        try? await post("/tapprobe", body: TapProbeRequest(x: x, y: y), timeout: interactionTimeout)
    }

    /// POST /semanticsorder(Android ブリッジだけ。DR-235)。直近の /snapshot の木について、Flutter の VM サービスの塗り順を返す。
    /// 失敗(旧ブリッジの 404・通信断)は nil。上限 5 秒 = ブリッジの HTTP の締め切り(FlutterSemanticsOrder.java の ANSWER_BUDGET_MS 1.5 秒・
    /// 最悪は約 2.5 秒)+ 上限を持てない shell(pidof・logcat)+ 前の要求の待ち。尽きたら nil = 今の挙動のまま(ブリッジは1本ずつ処理するので、
    /// 尽きた後もブリッジ側は答え終えるまで次の要求を待たせる = ブリッジ側の締め切りが実際の砦)
    public func semanticsOrder() async -> SemanticsOrderResponse? {
        struct Empty: Encodable {}
        return try? await post("/semanticsorder", body: Empty(), timeout: Self.semanticsOrderTimeout)
    }

    static let semanticsOrderTimeout: TimeInterval = 5

    /// POST /touchlands(in-app ブリッジだけが答える。XCUITest ランナーは経路を持たず 404)。失敗は全部 nil = 答えられない
    public func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? {
        try? await post("/touchlands", body: TouchLandsRequest(x: x, y: y, refs: refs), timeout: interactionTimeout)
    }

    /// POST /pagefocus(in-app ブリッジだけが答える)。失敗は nil = 答えられない(呼び手が注記に残す)
    public func pageFocus(_ request: PageFocusRequest) async -> PageFocusAnswer? {
        let response: PageFocusResponse? = try? await post("/pagefocus", body: request, timeout: interactionTimeout)
        return response?.answer
    }

    public func hitTest(ref: Int) async throws -> HitTestAnswer {
        try await hitTestWithPoint(ref: ref).answer
    }

    /// `AppDriver.hitTestWithPoint(ref:)`。点の扱いは `hitTestWithPoint(query:)` と同じ(押せると答えたときだけ)
    public func hitTestWithPoint(ref: Int) async throws -> HitTestDetail {
        // DOM の要素はランナーが引けない = 聞くと「引き当て不能」が返り、木が画面を代表していない
        // という別の検知の根拠に化ける。答えられない、と返す
        if browserDOMCenters[ref] != nil { return HitTestDetail(answer: .unavailable) }
        struct Point: Decodable { let x: Double; let y: Double }
        struct Answer: Decodable { let hittable: Bool?; let hitPoint: Point? }
        do {
            let answer: Answer = try await get("/hittable", query: "ref=\(ref)",
                                               timeout: sessionTimeout)
            // **写像は FTCore の1箇所**(HitTestAnswer.fromBridge)。ここに条件を書き直さない
            let result = HitTestAnswer.fromBridge(hittable: answer.hittable)
            guard result == .hittable(true), let point = answer.hitPoint else { return HitTestDetail(answer: result) }
            return HitTestDetail(answer: result, pointX: point.x, pointY: point.y)
        } catch {
            // 未対応(旧ブリッジ)・一時的な失敗は「答えられない」——
            // **タップの手前の照会で失敗して操作ごと落とすのは本末転倒**
            return HitTestDetail(answer: .unavailable)
        }
    }

    /// `AppDriver.elementRenderer(ref:)`。`POST /renderer` に ref と期待(`refExpectations`。/tap と同じ)を送る。
    /// 失敗(旧ブリッジの 404・通信断・古い ref)は全部 nil = 答えられない(throw しない・撃たない側へ倒れる)。
    /// DOM の要素(`browserDOMCenters`)はランナーの木に無いので聞かない
    public func elementRenderer(ref: Int) async -> String? {
        if browserDOMCenters[ref] != nil { return nil }
        do {
            let answer: RendererResponse = try await post(
                "/renderer", body: RendererRequest(ref: ref, expect: refExpectations[ref]), timeout: sessionTimeout)
            return answer.renderer
        } catch {
            return nil
        }
    }

    /// `GET /hittable` の符号化済みクエリ(ランナーの `handleHittable` が `removingPercentEncoding` で1回戻す)。
    /// 非予約文字だけを残す = 結果は ASCII と `%XX` だけで、`percentEncodedQuery` に渡して壊れない
    static func hitTestQueryString(_ query: HitTestQuery) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        func encoded(_ value: String) -> String? { value.addingPercentEncoding(withAllowedCharacters: allowed) }
        var parts: [String] = []
        if let identifier = query.identifier.flatMap(encoded) { parts.append("identifier=\(identifier)") }
        if let label = query.label.flatMap(encoded) { parts.append("label=\(label)") }
        parts.append("x=\(query.frame.x)")
        parts.append("y=\(query.frame.y)")
        parts.append("w=\(query.frame.width)")
        parts.append("h=\(query.frame.height)")
        return parts.joined(separator: "&")
    }

    /// `AppDriver.hitTest(query:)`。GET /hittable に素性と枠を送る(ref を持たない呼び手用)。
    /// 失敗(in-app・旧ブリッジの 404・通信断)は全部 `.unavailable`
    public func hitTest(query: HitTestQuery) async -> HitTestAnswer {
        await hitTestWithPoint(query: query).answer
    }

    /// `AppDriver.hitTestWithPoint(query:)`。`hitPoint` はランナーが押せると答えたときだけ載せる(旧ブリッジは欄が無い = nil)
    public func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        struct Point: Decodable { let x: Double; let y: Double }
        struct Answer: Decodable { let hittable: Bool?; let hitPoint: Point? }
        do {
            let answer: Answer = try await get("/hittable", query: Self.hitTestQueryString(query),
                                               queryIsPercentEncoded: true, timeout: sessionTimeout)
            let result = HitTestAnswer.fromBridge(hittable: answer.hittable)
            guard result == .hittable(true), let point = answer.hitPoint else { return HitTestDetail(answer: result) }
            return HitTestDetail(answer: result, pointX: point.x, pointY: point.y)
        } catch {
            return HitTestDetail(answer: .unavailable)
        }
    }

    /// 次の1回だけ効く要素上限(AppDriver.raiseElementLimitOnNextSnapshot)。
    /// **消費は snapshot(query:) の1箇所**(取りこぼすと以後の木が全部膨らむ)
    var pendingElementLimit: Int? {
        get { mutable.withLock { $0.pendingElementLimit } }
        set { mutable.withLock { $0.pendingElementLimit = newValue } }
    }
    /// 取り出して nil に戻す(1回の withLock = 並行する2本が同じ上限を二重に消費しない)
    func takePendingElementLimit() -> Int? {
        mutable.withLock { state in
            defer { state.pendingElementLimit = nil }
            return state.pendingElementLimit
        }
    }

    public func raiseElementLimitOnNextSnapshot(_ max: Int?) {
        pendingElementLimit = max
    }

    /// `refresh=1` は Android ブリッジとの契約(AndroidRunner の BridgeRouter.handleSnapshot)。
    /// **iOS ブリッジへ送ってはいけない** —— クエリ付きは別ルート扱いで
    /// `404 not found: GET /snapshot?refresh=1` になる(実測。
    /// 「未知クエリは無視される」と書いてあったが誤りだった)。
    /// 呼び出し側は必ず `supportsCacheBypass`(このクライアントは既定の false)で閉じること
    public func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        try await snapshot(query: bypassingCache ? "refresh=1" : nil)
    }

    private func snapshot(query: String?) async throws -> SnapshotResponse {
        // 上限の指定は**消費してから**送る(送信に失敗しても次の呼び出しへ持ち越さない ——
        // 持ち越すと「1回だけ」の契約が壊れ、以後の整定ループまで重い木を引く)
        let limit = takePendingElementLimit()
        let merged = [query, limit.map { "max=\(BridgeAPI.resolvedSnapshotElementLimit($0))" }]
            .compactMap { $0 }.joined(separator: "&")
        var response: SnapshotResponse = try await get("/snapshot",
                                                       query: merged.isEmpty ? nil : merged,
                                                       timeout: sessionTimeout)
        // ブリッジの ref の表と同じ木(DOM の差し込み前)から控える。ref を撃つ要求がこれを添え、
        // 別のクライアントが木を撮り直して表が入れ替わっていれば、ブリッジが撃たずに断る
        refExpectations = Dictionary(response.elements.map { ($0.ref, RefExpectation($0)) },
                                     uniquingKeysWith: { first, _ in first })
        mutable.withLock {
            $0.refValueLengths = Dictionary(response.elements.compactMap { e in e.value.map { (e.ref, $0.count) } },
                                            uniquingKeysWith: { first, _ in first })
        }
        // 取りこぼしの申告(クロスオリジン iframe 等)は記録に載せる。
        // **無申告なら触らない**: 直前アクションの note を消してしまわないため
        if let note = response.note { lastActionNote = note }
        await injectSafariDOMIfApplicable(&response)
        await injectAppWebPageIfApplicable(&response)
        return response
    }

    /// 自作アプリの WebView の中を、以後のスナップショットでページから読む(シミュレータだけ)。**立てるのは MCP だけ**:
    /// シナリオの xcuitest モードの木は a11y のまま変えない(DR-395)
    public func readAppWebViewsFromPage() {
        mutable.withLock { $0.readsAppWebViewsFromPage = true }
    }

    /// WebView が1つの画面だけ、中身をページの DOM で置き換える(規則は Android の自作アプリと同じ。`WebViewDOM`)。
    /// 読めなければ a11y のまま、理由を `webViewPath` と note で申告する
    private func injectAppWebPageIfApplicable(_ response: inout SnapshotResponse) async {
        mutable.withLock {
            $0.domBridgeRefs = [:]
            $0.appWebPage = nil
        }
        guard mutable.withLock({ $0.readsAppWebViewsFromPage }), AppWebViewInspector.isEnabled,
              let bundleID = response.sessionBundleID, !WebViewDOM.knownBrowserIDs.contains(bundleID),
              let webView = WebViewDOM.webViewElement(in: response.elements),
              case .simulator(let udid)? = await browserDOMTarget() else { return }
        func keepAccessibility(_ reason: AppWebViewInspector.Unread) {
            response.webViewPath = WebViewPath.accessibility
            response.note = reason.rawValue
        }
        guard !WebViewDOM.hasMultipleWebViews(in: response.elements) else { return keepAccessibility(.severalPages) }
        let reading: AppWebViewInspector.Reading
        switch await mutable.withLock({ $0.readAppWebPage })(udid, bundleID) {
        case .failure(let reason): return keepAccessibility(reason)
        case .success(let read): reading = read
        }
        let published = LocatorResolver.descendants(of: webView, in: response.elements)
        guard let page = WebViewDOM.pageOrigin(payload: reading.payload, webView: webView.frame, published: published) else {
            return keepAccessibility(.unplaced)
        }
        let nextRef = (response.elements.map(\.ref).max() ?? 0) + 1
        var added = WebViewDOM.elements(payload: reading.payload, webViewFrame: page, density: 1, startingRef: nextRef)
        let bridgeRefs = WebViewDOM.bridgeRefMap(dom: added, droppedA11y: published)
        // 焦点はページの答えに無い。置き換える a11y の欄が持っていれば写す
        let focused = Set(published.filter { $0.focused == true }.map(\.ref))
        for index in added.indices where bridgeRefs[added[index].ref].map(focused.contains) == true { added[index].focused = true }
        let declared = WebViewDOM.pageElement(payload: reading.payload, existing: webView, frame: webView.frame, ref: webView.ref)
        var kept = WebViewDOM.droppingWebViewSubtree(response.elements, webView: webView)
        if let at = kept.firstIndex(where: { $0.ref == webView.ref }) { kept[at] = declared }
        response.elements = WebViewDOM.insertingDOM(added, after: declared, into: kept)
        response.webViewPath = WebViewPath.domInterop
        // ランナー自身の注記(落ち着く前に撮った 等)は混ぜない: MCP はこの note をページの事情として出す
        // (ランナーの分は `lastActionNote` に控えてある)
        (response.note, response.truncatedCount) = WebViewDOM.disclosing(
            reading.payload, note: nil, truncatedCount: response.truncatedCount)
        if reading.payload.viewport?.fixedBehind == true {
            response.note = [response.note, WebViewDOM.fixedBehindNote].compactMap { $0 }.joined(separator: "; ")
        }
        browserDOMCenters = Dictionary(uniqueKeysWithValues: added.map { ($0.ref, (x: $0.frame.centerX, y: $0.frame.centerY)) })
        mutable.withLock {
            // 解決した後に読み直して番号がずれた ref を、撃つ前に断れるように(ランナーへは送らない)
            for element in added { $0.refExpectations[element.ref] = RefExpectation(element) }
            $0.domBridgeRefs = bridgeRefs
            $0.appWebPage = AppWebPage(reading: reading, origin: page)
        }
    }

    /// **前面が Safari のときだけ WebView の中身を DOM で置き換える**(Android の
    /// `AndroidDriver.snapshot(bypassingCache:)` と同じ規則。宣言は `WebViewDOM.droppingWebViewSubtree`)。
    ///
    /// 前面判定は `sessionBundleID`(ブリッジがデバイス上で見た値)**だけ**を見る。
    /// このクライアントは Android の `currentPackage` に相当する host 側の帳簿を持たないので
    /// 新たに足さない —— Android では「帳簿は launch/openURL 経由でしか更新されず、MCP のように
    /// 既に前面にあるブラウザへ繋ぐと nil のまま」という実害が出ている(AndroidDriver 宣言コメント参照)。
    /// **取れなければ黙って a11y のまま**(例外にしない。Safari 未起動・タブ無し・ペアリング未了はどれも普通にある)。
    private func injectSafariDOMIfApplicable(_ response: inout SnapshotResponse) async {
        browserDOMCenters = [:]
        guard SafariWebInspector.isEnabled,
              response.sessionBundleID == SafariWebInspector.safariBundleID else { return }
        // **`webView` ノードが無くても差し込む**(監査で直した。Android 側と同じ規律。
        // 理由は `WebViewDOM.browserContentFrame` の宣言)
        // **既定は a11y**。足りているなら DOM は読まない(理由は browserA11yLooksSufficient)
        guard !WebViewDOM.browserA11yLooksSufficient(elements: response.elements) else { return }
        let webView = WebViewDOM.webViewElement(in: response.elements)
        guard let frame = webView?.frame ?? WebViewDOM.browserContentFrame(in: response.elements,
                                                                          screen: response.screen),
              let target = await browserDOMTarget(),
              let payload = await readBrowserDOM(target),
              // 読み込み中の空の payload で a11y の WebView 部分木を落とさない(a11y のまま)
              WebViewDOM.isUsable(payload)
        else { return }
        // nextRef は差し込み前の全要素から採る(落とす内側の要素も含めて衝突を避ける)
        let nextRef = (response.elements.map(\.ref).max() ?? 0) + 1
        // **density: 1**(iOS の a11y frame は既に pt。Android は物理 px なので density を掛ける)
        let added = WebViewDOM.elements(payload: payload, webViewFrame: frame,
                                        density: 1, startingRef: nextRef)
        let kept = webView.map { WebViewDOM.droppingWebViewSubtree(response.elements, webView: $0) }
            ?? response.elements
        response.elements = WebViewDOM.insertingDOM(added, after: webView, into: kept)
        (response.note, response.truncatedCount) = WebViewDOM.disclosing(
            payload, note: response.note, truncatedCount: response.truncatedCount)
        browserDOMCenters = Dictionary(uniqueKeysWithValues: added.map {
            ($0.ref, (x: $0.frame.x + $0.frame.width / 2, y: $0.frame.y + $0.frame.height / 2))
        })
    }

    private func readBrowserDOM(_ target: BrowserDOMTarget) async -> WebViewDOM.Payload? {
        guard let payload = await readBrowserDOMOnce(target) else { return nil }
        guard let delay = WebViewDOM.rereadDelay(payload) else { return payload }
        try? await Task.sleep(for: .seconds(delay))
        return await readBrowserDOMOnce(target) ?? payload
    }

    private func readBrowserDOMOnce(_ target: BrowserDOMTarget) async -> WebViewDOM.Payload? {
        switch target {
        case .simulator(let udid): return await SafariWebInspector.read(udid: udid)
        case .physical(let udid): return await SafariWebInspector.read(physicalUDID: udid)
        }
    }

    /// Safari inspector の接続先。シミュレータは simctl UDID、実機は **usbmuxd の識別子
    /// (= ハードウェア UDID)**。**devicectl の identifier とは別物**(`ResolvedTarget.physical` /
    /// `installTarget()` が持つのは devicectl 用の識別子で、usbmuxd の `ReadPairRecord`/
    /// `ListDevices` には通らない。`IOSPhysicalDeviceInfo.udid` がハードウェア UDID)
    enum BrowserDOMTarget: Equatable, Sendable {
        case simulator(udid: String)
        case physical(udid: String)
    }

    /// **クライアント1つにつき1回だけ解決してキャッシュする** —— `status()`/カタログ列挙は
    /// snapshot のたびに引くと重い(相手は接続の生存中に変わらない前提)。
    /// 外側 Optional = 未解決、内側 Optional = 解決済みで対象外(解決不能)
    private var resolvedBrowserDOMTarget: BrowserDOMTarget?? {
        get { mutable.withLock { $0.resolvedBrowserDOMTarget } }
        set { mutable.withLock { $0.resolvedBrowserDOMTarget = newValue } }
    }
    /// Safari に差し込んだ DOM の要素の中心(ref → 画面座標・pt)。**ランナーはこの ref を知らない**
    /// (ホストが最大 ref + 1 から振る = ランナーの refFrames の範囲外 → 404 unknown reference number)ので、
    /// ref を受ける操作はこの表で座標へ解く(Android の refCenters と同じ考え)。スナップショットのたびに作り直す
    var browserDOMCenters: [Int: (x: Double, y: Double)] {
        get { mutable.withLock { $0.browserDOMCenters } }
        set { mutable.withLock { $0.browserDOMCenters = newValue } }
    }
    /// 対象アプリの UI フレームワークを渡す(Android のブリッジが読む `focusTapWhenImeHidden` の元)。nil = 不明
    public func setAppUIFramework(_ framework: AppUIFramework?) {
        mutable.withLock { $0.appUIFramework = framework }
    }
    /// ref なしの type / clear に載せる値。**Flutter の入力接続が切れる対策だけが使う欄なので `== .flutter`**
    /// (自前描画一般ではない)。不明は nil = ブリッジは今まで通り押す
    static func focusTapWhenImeHidden(for framework: AppUIFramework?, ref: Int?) -> Bool? {
        guard ref == nil else { return nil }
        return framework.map { $0 == .flutter }
    }
    var refExpectations: [Int: RefExpectation] {
        get { mutable.withLock { $0.refExpectations } }
        set { mutable.withLock { $0.refExpectations = newValue } }
    }

    func browserDOMTarget() async -> BrowserDOMTarget? {
        if let resolvedBrowserDOMTarget { return resolvedBrowserDOMTarget }
        let target: BrowserDOMTarget?
        if let physicalUDID {
            target = .physical(udid: physicalUDID)
        } else if let simulatorUDID {
            target = .simulator(udid: simulatorUDID)
        } else if let current = try? await status() {
            target = Self.resolveBrowserDOMTarget(status: current, simulators: { try? SimulatorCatalog.devices() },
                                                   physicalDevices: { try? IOSPhysicalDeviceCatalog.devices() })
        } else {
            return nil   // 控えない(一度の失敗で、以後ずっとページを読まなくなる)
        }
        resolvedBrowserDOMTarget = target
        return target
    }

    /// ブリッジが udid を申告すればそれ(名前を引かない)。無ければ名前引き
    static func resolveBrowserDOMTarget(status: StatusResponse, simulators: () -> [SimDeviceInfo]?,
                                        physicalDevices: () -> [IOSPhysicalDeviceInfo]?) -> BrowserDOMTarget? {
        if let udid = status.udid { return .simulator(udid: udid) }
        return resolveBrowserDOMTarget(named: status.device, simulators: simulators(), physicalDevices: physicalDevices)
    }

    /// 純粋な名前引き(`resolveTarget(named:simulators:physicalDevices:)` と同じ形)。
    /// **実機は `.udid`(ハードウェア UDID)を返す** —— `resolveTarget` が返す
    /// `deviceCtlIdentifier` は devicectl 専用でここでは使えない
    /// **同名が複数居たら諦める**(レビュー指摘)。ここで1つ選ぶと
    /// **別端末の Safari の画面内容を、この端末の木へ正として差し込む**ことになる。
    /// 宛先が一意でないときは撃たない規律(MCP の宛先記憶と同じ)。
    /// 取れないときは黙って a11y のまま = 誤った木を返すより無害
    static func resolveBrowserDOMTarget(named device: String, simulators: [SimDeviceInfo]?,
                                        physicalDevices: () -> [IOSPhysicalDeviceInfo]?) -> BrowserDOMTarget? {
        if let simulators {
            let booted = simulators.filter { $0.booted && !$0.physical && $0.name == device }
            if booted.count > 1 { return nil }
            if let simulator = booted.first { return .simulator(udid: simulator.udid) }
        }
        let phones = physicalDevices()?.filter { $0.name == device } ?? []
        if phones.count > 1 { return nil }
        return phones.first.map { .physical(udid: $0.udid) }
    }

    public func screenshot() async throws -> Data {
        let (data, response) = try await request(path: "/screenshot", method: "GET", body: nil,
                                                 query: try await screenshotQuery(), timeout: sessionTimeout)
        try Self.check(response: response, data: data)
        return try UnreadableScreenshot.validated(data)
    }

    /// 画面が2枚以上の Simulator(Duo)は**表示中の画面を devicectl で確かめてから** `display=` を付ける。ランナーは
    /// どちらが表示中か確かに言えず、主画面を撮ると開いている間は外側の絵になる(Runner の DisplayRouting)。
    /// 確かめられない(開閉の途中 = 表示中が1枚に決まらない)ときは撮らずに断る(推測で片方を撮らない)。
    /// 同期相手: Runner/FleetestRunnerUITests/BridgeRouter.swift の handleScreenshot
    private func screenshotQuery() async throws -> String? {
        guard physicalUDID == nil else { return nil }
        let capture: ScreenCapture
        if let known = mutable.withLock({ $0.screenCapture }) {
            capture = known
        } else {
            let current = try await status()
            capture = Self.screenCapture(status: current, simulatorUDID: simulatorUDID)
            mutable.withLock { $0.screenCapture = capture }
        }
        guard case .multiDisplay(let udid) = capture else { return nil }
        guard let display = SimulatorActiveDisplay.resolve(udid: udid) else {
            throw DriverError.badResponse(status: 422,
                body: "this simulator has more than one built-in display and devicectl did not report exactly one"
                    + " of them as showing (folding or unfolding right now?), so no screenshot was taken"
                    + " (guessing would return the picture of a display that is not showing)")
        }
        return "display=\(display.displayID)"
    }

    /// 撮り方の決定(純粋関数)。multiDisplay なのに udid が分からないときも multiDisplay として扱えないので single に
    /// 倒すと主画面を撮って壊すことになる —— 呼び手の udid を使い、それも無ければ udid の要る経路で断る(空文字)
    static func screenCapture(status: StatusResponse, simulatorUDID: String?) -> ScreenCapture {
        guard status.multiDisplay == true else { return .single }
        return .multiDisplay(udid: status.udid ?? simulatorUDID ?? "")
    }

    /// 画面の静穏だけ待つ(状態は変えない)。**Android ブリッジ専用**(v19 以降)。
    /// ホストが adb/gRPC でブリッジを経由せず画面を変えた後、固定 sleep の代わりに使う。
    /// iOS ブリッジにはこのルートが無いので呼ばないこと(404 になる)。
    public func settle() async throws {
        let _: OKResponse = try await post("/settle", body: OKResponse(), timeout: interactionTimeout)
    }

    /// Android v102〜 のみ。応答は描画が止まるまで(最長 timeoutMs)返らないので、HTTP の待ちは timeoutMs から導く
    /// (短いと待っている最中に bridgeUnreachable を誤報する)。余白は shell 往復ぶん(interactionTimeout)
    public func responsePrepare(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult {
        try await post("/responsePrepare",
                       body: ResponsePrepareRequest(quietMs: quietMs, timeoutMs: timeoutMs, observeMs: observeMs),
                       timeout: Double(timeoutMs) / 1000 + interactionTimeout)
    }

    /// Android v104〜。応答は全読みの時刻と変化した木を含み数 MB になりうる(ブリッジの MAX_TREES の見積り)ので、
    /// 転送に余裕のある sessionTimeout(snapshot と同じ枠)で待つ
    public func responseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation {
        try await post("/responseObservation", body: ResponseObservationRequest(firstDownTimeMs: firstDownTimeMs),
                       timeout: sessionTimeout)
    }

    public func responseObservationStop() async throws {
        struct Stopped: Decodable { let stopped: Bool }
        let _: Stopped = try await post("/responseObservationStop", body: OKResponse(), timeout: interactionTimeout)
    }

    public func responseCollect() async throws -> ResponseCollectResult {
        try await post("/responseCollect", body: OKResponse(), timeout: interactionTimeout)
    }

    /// 応答時間計測の AppDriver 要件。XCUITest ランナー(iOS 実機。v192〜)が応える。
    /// Android は AndroidDriver が同じ呼び出しを包む
    public func prepareResponseMeasurement(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult {
        try await responsePrepare(quietMs: quietMs, timeoutMs: timeoutMs, observeMs: observeMs)
    }

    public func collectResponseMeasurement() async throws -> ResponseCollectResult {
        try await responseCollect()
    }

    public func fetchResponseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation {
        try await responseObservation(firstDownTimeMs: firstDownTimeMs)
    }

    public func stopResponseObservation() async throws {
        try await responseObservationStop()
    }

    public func terminate() async throws {
        let _: OKResponse = try await post("/terminate", body: OKResponse(),
                                           timeout: sessionTimeout)
    }

    public struct DeviceLocaleResponse: Decodable, Sendable {
        public let changed: Bool
        public let locale: String
    }

    /// システムロケールの永続変更。Android ブリッジのみ対応(iOS ブリッジは 404。
    /// 同期相手: AndroidRunner/src/.../BridgeRouter.java handleLocale)
    public func setDeviceLocale(_ locale: String) async throws -> DeviceLocaleResponse {
        struct LocaleRequest: Encodable { let locale: String }
        return try await post("/locale", body: LocaleRequest(locale: locale),
                              timeout: sessionTimeout)
    }

    // MARK: - HTTP helpers

    func get<R: Decodable>(_ path: String, query: String? = nil, queryIsPercentEncoded: Bool = false,
                           timeout: TimeInterval? = nil) async throws -> R {
        let (data, response) = try await request(path: path, method: "GET", body: nil,
                                                 query: query, queryIsPercentEncoded: queryIsPercentEncoded,
                                                 timeout: timeout)
        try Self.check(response: response, data: data)
        return try JSONDecoder().decode(R.self, from: data)
    }

    func post<B: Encodable, R: Decodable>(_ path: String, body: B,
                                          timeout: TimeInterval? = nil) async throws -> R {
        let bodyData = try JSONEncoder().encode(body)
        let (data, response) = try await request(path: path, method: "POST", body: bodyData,
                                                 timeout: timeout)
        try Self.check(response: response, data: data)
        return try JSONDecoder().decode(R.self, from: data)
    }

    /// **クエリは path に混ぜない**: appendingPathComponent は "?" を %3F へ逃がすので、
    /// "/snapshot?refresh=1" を渡すとブリッジ側で "GET /snapshot%3Frefresh=1" になり 404 になる
    /// (実際に踏んだ。フェイクドライバの単体テストでは配線が通らず気付けなかった)
    /// `percentEncoded` = 呼び手が値を符号化済み(`%XX` を含む)。`query` の setter は `%` をもう一度符号化する
    /// (`%E8` → `%25E8`)ので、符号化済みの値を素の setter へ渡すと受け手が1回戻しても元に戻らない
    static func url(base: URL, path: String, query: String?, percentEncoded: Bool = false) -> URL {
        let withPath = base.appendingPathComponent(path)
        guard let query, !query.isEmpty,
              var components = URLComponents(url: withPath, resolvingAgainstBaseURL: false)
        else { return withPath }
        if percentEncoded { components.percentEncodedQuery = query } else { components.query = query }
        return components.url ?? withPath
    }

    /// **宛先がループバックでない = 実機に LAN(WiFi)で繋いでいる**ときだけ足す注記。
    /// 実機以外の経路(シミュレータ・Android・USB トンネル)は常にループバックなので、
    /// この判定だけで実機の LAN を名指しできる(IOSDeviceTransport.establish の2分岐と対)。
    /// WiFi の待ち受けは端末の省電力で閉じるため、実行途中の接続拒否は
    /// **アプリの死ではなくトランスポート**であることが多い(実測: LAN で2回とも
    /// 同じ手順で拒否 → USB トンネルで成功、所要も 13.2s → 5.5s)
    static func lanTransportAdvice(baseURL: URL) -> String {
        guard let host = baseURL.host, host != BridgeEndpoint.loopbackHost else { return "" }
        return " (reached over WiFi at \(host) — a physical device closes that listener under power"
            + " saving, so a mid-run refusal here is usually the transport, not the app; confirm with"
            + " a screenshot before suspecting a crash. `brew install libimobiledevice` on the machine"
            + " that owns the device switches to the USB tunnel, and a bridge that is already up keeps"
            + " its LAN transport until it is rebuilt with `fleetest bridge down --port <N>`)"
    }

    /// **宛先がループバック かつ 実機** = USB トンネル(iproxy)越しの接続。lanTransportAdvice の対で、
    /// 常にどちらか一方しか付かない(実機以外の経路は physicalUDID が無く、実機の LAN 接続は
    /// ループバックでないので guard が両方に同時に成立しない)。トンネルは iproxy プロセスが
    /// 保っているだけ。切り分け(実測: SE3・URLSession): 接続時に iproxy が居なければ `.cannotConnectToHost`(確定)。
    /// `.networkConnectionLost` は**2通りある** —— iproxy は居て端末側に待受が無い(iproxy がいったん受けてから切る)と、
    /// **要求の途中で iproxy が消えた**。後者を前者と言わないよう、呼び手が失敗の直後に Mac 側のポートを確かめた結果
    /// (`macSide`)で言い分ける。`.refused` 以外の確かめ(時間切れ等)と他の種類は従来の案内
    static func usbTunnelAdvice(baseURL: URL, physicalUDID: String?, error: Error? = nil,
                                macSide: BridgeDiscovery.ConnectProbe? = nil) -> String {
        guard physicalUDID != nil, baseURL.host == BridgeEndpoint.loopbackHost else { return "" }
        let port = baseURL.port.map(String.init) ?? "<N>"
        switch (error as? URLError)?.code {
        case .cannotConnectToHost?:
            return " (nothing is listening on this Mac's end of the USB tunnel on port \(port) — the iproxy"
                + " tunnel itself is gone, so the device was not reached at all; a stopped app or runner shows"
                + " up as a dropped connection instead. Check the cable and that the device is still connected,"
                + " then rebuild the bridge with `fleetest bridge down --port \(port)` if it does not recover)"
        case .networkConnectionLost? where macSide == .refused:
            return " (the connection through the USB tunnel on port \(port) was dropped and nothing is listening on"
                + " this Mac's end of it now — the iproxy tunnel went away during the request, so this says nothing"
                + " about the app. Check the cable and that the device is still connected, then rebuild the bridge"
                + " with `fleetest bridge down --port \(port)` if it does not recover)"
        case .networkConnectionLost? where macSide == .connected:
            return " (the USB tunnel (iproxy) on port \(port) is up, but the device's end did not take the connection"
                + " — the bridge on the device has stopped (in inapp-boost mode it lives inside the app, in xcuitest mode it"
                + " is the XCUITest runner), or the device is no longer reachable over USB)"
        case .timedOut?:
            // 実測(SE3・端末側のポートを総なめ): 空きのポートは即 reset、背面で止まった(suspend)アプリの in-app ブリッジが
            // 握ったポートは時間切れ。ケーブルを言わない(この形で帰属を言える観測は無い)
            return " (the request through the USB tunnel on port \(port) got no answer in time — something on the device"
                + " holds that port but does not answer: a bridge that is busy, or an app left in the background (suspended)"
                + " from an earlier run whose in-app bridge still holds the port. Stopping that app frees the port)"
        default:
            break
        }
        return " (reached over the USB tunnel — a physical device's bridge stays reachable only while"
            + " iproxy keeps that tunnel open, so an unplugged cable and a killed iproxy process look"
            + " the same from here; check the cable and that the device is still connected, then rebuild"
            + " the bridge with `fleetest bridge down --port <N>` if it does not recover)"
    }

    func request(path: String, method: String, body: Data?, query: String? = nil, queryIsPercentEncoded: Bool = false,
                 timeout: TimeInterval? = nil) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: Self.url(base: baseURL, path: path, query: query, percentEncoded: queryIsPercentEncoded))
        req.httpMethod = method
        req.httpBody = body
        if let timeout { req.timeoutInterval = timeout }
        if body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token {
            req.setValue(token, forHTTPHeaderField: BridgeAPI.bridgeTokenHeader)
        }
        if let v = Self.settleHeaderValue(skip: SettleOverride.skip) {
            req.setValue(v, forHTTPHeaderField: BridgeAPI.settleHeader)
        }
        req.setValue(Self.stableBeforeTouchHeaderValue(seconds: StableBeforeTouchOverride.seconds),
                     forHTTPHeaderField: BridgeAPI.stableBeforeTouchHeader)
        if StableBeforeTouchOverride.ignoreEarlierReads {
            req.setValue("1", forHTTPHeaderField: BridgeAPI.stableBeforeTouchFreshHeader)
        }
        let (data, response) = try await send(req)
        guard (response as? HTTPURLResponse)?.statusCode == 401 else { return (data, response) }
        // **401 = token が合わない**(ブリッジの起動し直しで変わった形が典型)。台帳を読み直して
        // 値が変わっていれば 1 回だけ撃ち直す。**同じ値・読めない**ならそのまま断る ——
        // 繰り返すと台帳が別のブリッジのものだったときに永久に回る
        if let fresh = tokenReloader(), fresh != token {
            token = fresh
            req.setValue(fresh, forHTTPHeaderField: BridgeAPI.bridgeTokenHeader)
            let retried = try await send(req)
            guard (retried.1 as? HTTPURLResponse)?.statusCode == 401 else { return retried }
        }
        throw DriverError.badResponse(status: 401, body: "unauthorized: the bridge on port \(port)"
            + " rejected this session's token. A restarted bridge (fleetest bridge up) issues a new"
            + " token; the session re-read .fleetest/bridge-\(port).endpoint and retried once, so the"
            + " ledger is stale or belongs to another bridge — run fleetest bridge up --port \(port)"
            + " and retry")
    }

    /// 起動待ち(InAppLauncher.waitUntilReady / BridgeLauncher の ready 待ち)の失敗に載せる一次情報。
    /// `"\(error)"` は列挙値のダンプになり、DriverError の完成文は XCUITest 前提の固定文を含む
    /// (in-app の待ちも BridgeClient で叩く = context が iosXCUITest)ので使わない
    public static func readinessDetail(_ error: Error) -> String {
        switch error {
        case DriverError.bridgeConnectionRefused(_, let detail):
            return "connection refused (\(detail))"
        case DriverError.bridgeUnreachable(_, let detail):
            return "no answer (\(detail))"
        default:
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// 出ている最中のブリッジ要求(MCP の止まった呼び出しの記録 `SlowCallWatchdog` が読む)。値は表示用の1行と開始時刻
    private static let inFlight = LockedValue<[UUID: (label: String, started: Date)]>([:])

    /// 出ている最中のブリッジ要求を「METHOD path → host:port (N s)」で返す(古い順)
    public static func inFlightRequests(now: Date) -> [String] {
        inFlight.withLock { $0.values.sorted { $0.started < $1.started } }
            .map { "\($0.label) (\(Int(now.timeIntervalSince($0.started)))s)" }
    }

    private func send(_ req: URLRequest) async throws -> (Data, URLResponse) {
        let requestID = UUID()
        let label = "\(req.httpMethod ?? "GET") \(req.url?.path ?? "?") → \(req.url?.host ?? "?"):\(req.url?.port.map(String.init) ?? "?")"
        Self.inFlight.withLock { $0[requestID] = (label, Date()) }
        defer { _ = Self.inFlight.withLock { $0.removeValue(forKey: requestID) } }
        let started = Date()
        do {
            let result: (Data, URLResponse)
            if let collector = HTTPTimingCollector.shared {
                result = try await session.data(for: req, delegate: collector)
            } else {
                result = try await session.data(for: req)
            }
            BridgeRequestTrace.emit(req, status: (result.1 as? HTTPURLResponse)?.statusCode, started: started,
                                    response: result.0)
            return result
        } catch {
            BridgeRequestTrace.emit(req, status: nil, started: started, response: nil)
            // 切れた接続の帰属は Mac 側の待受を今確かめて分ける(usbTunnelAdvice の doc)。失敗の経路で実機の USB だけ
            let macSide = physicalUDID != nil && baseURL.host == BridgeEndpoint.loopbackHost
                && (error as? URLError)?.code == .networkConnectionLost
                ? baseURL.port.flatMap(UInt16.init).map { BridgeDiscovery.connectProbe(port: $0, repoRoot: nil) } : nil
            let detail = error.localizedDescription + Self.lanTransportAdvice(baseURL: baseURL)
                + Self.usbTunnelAdvice(baseURL: baseURL, physicalUDID: physicalUDID, error: error, macSide: macSide)
            // BridgeClient は元々 XCUITest ランナー向けのクライアント(このクラスの doc 冒頭
            // 参照)なので、自分の宛先が in-app/Android に化けていることを知らない。
            // InAppDriver.withCrashContext / AndroidDriver.withBridge が境界で正しい
            // context へ付け替えて再 throw する(DriverErrorContext の doc 参照)
            let context = DriverErrorContext(bridge: .iosXCUITest, physicalDevice: physicalUDID != nil)
            if DriverError.isDefiniteDeliveryFailure(error) {
                throw DriverError.bridgeConnectionRefused(context: context, detail: detail)
            }
            throw DriverError.bridgeUnreachable(context: context, detail: detail)
        }
    }

    static func check(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let message: String
            if let err = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                // 断りの理由は構造化された欄で見る(本文の文言一致で分岐しない)
                if err.reason == BridgeAPI.staleRefReason { throw DriverError.staleRef(detail: err.error) }
                if err.reason == BridgeAPI.clearFirstRefusedReason { throw ClearFirstRefused() }
                if err.reason == BridgeAPI.clippedOutReason { throw DriverError.clippedOut(detail: err.error) }
                if err.reason == BridgeAPI.systemAlertBlockedReason { throw DriverError.systemAlertBlocked(detail: err.error) }
                if err.reason == BridgeAPI.realTouchElsewhereReason { throw DriverError.realTouchElsewhere(detail: err.error) }
                if err.reason == BridgeAPI.invalidArgumentReason { throw DriverError.argumentRejected(detail: err.error) }
                if err.reason == BridgeAPI.returnKeyInsertsLineReason { throw DriverError.returnKeyInsertsLine(detail: err.error) }
                if err.reason == BridgeAPI.appNotRunningReason { throw DriverError.appNotRunning(detail: err.error) }
                if err.reason == BridgeAPI.inputNotSentReason { FocusedInputProbe.current?.answeredNotSent() }
                message = err.error
            } else {
                message = String(data: data, encoding: .utf8) ?? "<binary>"
            }
            throw DriverError.badResponse(status: http.statusCode, body: message)
        }
    }
}
