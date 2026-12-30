// Android の web コンテンツを DOM(CDP)から読む。**対象は2つ**:
// **ブラウザ本体**と**テスト対象アプリ自身の WebView**。
// どちらを DOM で読むかの判定は `route`(純粋)1箇所。経緯と根拠は docs/design/
// §ブラウザの中身は DOM から読む / §木はどこから来るか。
//
// **自作アプリの WebView を DOM で読む理由は、ブラウザとは別**(実測)。
// Android の a11y は WebView の版で属性を**入れ替えて**出す:
//
//   WebView 124 : textField ph="WebView 入力"   (placeholder あり / id なし)
//   WebView 150 : textField id=wv_input          (id あり / placeholder なし)
//
// (記録は `AndroidWebViewVersions.swift` 冒頭)。トレードではなく入れ替えなので、
// **`#id` も `placeholder=` も混在フリートでは移植できない**。DOM から読めば木が両方を持つので、
// **版差が供給源で消える**。ブラウザ側の理由(a11y に本文が出ない)とは無関係なので、
// **門も別**(`route` の宣言参照): ブラウザは a11y が足りていれば読まないが、
// **自作アプリは足りて見えても読む**(問題は「読めているか」ではなく「同じ属性が出るか」)。
//
// **成立条件: アプリが debuggable であること**(emulator-5554 /
// `com.ftester.e2e` で実測)。**アプリ側が `setWebContentsDebuggingEnabled(true)` を
// 呼ぶ必要は無い** —— debuggable なら WebView が1つでも生成された時点で devtools ソケットが開く
// (確認した版は Chrome/150.0.7871.181)。**アプリの協力を要る退化を足さない**
// (プロジェクトの決定。release ビルドは id を難読化するので、id で指すテスト自体が
// debug ビルドの活動)。開いていなければ黙って a11y のまま(下の `read` の宣言参照)。
//
// **JS も木への差し込みロジックも iOS と共有する**(`FTCore.WebViewDOM`)。あちらは in-app
// in-app ブリッジから WKWebView の a11y が見えない事情で先に入った経路で、返す形(role/label/矩形)も
// 共通なので、**同じ JS を Android で走らせれば木が一致する** = セレクタが同じ書き方で通る。
// 座標写し(`elements`)・WebView 選択(`webViewElement`/`webViewFrame`)・差し込み
// (`droppingWebViewSubtree`)は `FTCore.WebViewDOM` の関数を直接呼ぶ(ここに2つ目を持たない)。
// **density だけがこのファイルの担当**(a11y の bounds が物理 px なので、呼ぶ側で
// `displayDensity()` を渡す。iOS は `density: 1` を渡すだけで同じ関数を使う)。
//
// **経路は CDP**(Chrome DevTools Protocol)。Android のブリッジはアクセシビリティサービスで
// 別プロセスなので、他アプリの WebView に `evaluateJavascript` を撃てない。ホスト側から
// `adb forward localabstract:<socket>` で入る。
//
// **ソケット名の規則が2つある**: アプリ内 WebView は `webview_devtools_remote_<pid>` で
// **pid はアプリ自身の pid**(`adb shell pidof <package>`。実測)。一方
// **Chrome のソケットは `@chrome_devtools_remote` で pid が付かない**(実測)。
// pid 一致規則では届かないので、ブラウザは**パッケージ名 → 固定ソケット名**の別規則を使う
// (`browserSocketName` / `appSocketName` の2本立て。選ぶのは `route`)。
//
// **能動タブの選択が要る**: Chrome は複数タブを開くので `/json` は `type=page` を複数返す
// (実測で7件)。**順序では決まらない**(`/json` は MRU 順ではないと実測。詳細は `rankedTabs`)。
// 確からしい順に並べ、**上から評価を試して応答したものを能動タブとみなす** ——
// 背面タブは Chrome が JS を止めるので返らない。
//
// **木への差し込みは重複させない**: Chrome は簡単なページなら a11y へ本文を普通に公開する
// (example.com で `WebView` ノード + 本文の StaticText/Link が実際に出た)。素朴に DOM を
// append すると同じ本文が二重に並ぶ。**読むと決めたら DOM が web コンテンツ領域の唯一の正**
// —— `WebView` ノードの内側にある a11y 要素を落としてから DOM のノードを入れる
// (`droppingWebViewSubtree`)。ノード自身と外側(ブラウザ chrome の `#url_bar` `#toolbar`、
// 自作アプリのネイティブ UI)は a11y のまま残す。**読むか読まないかの判定は `route` だけ**。
//
// **注入は ref の名前空間が違う**: ブリッジは自分の snapshot の ref しか受け付けない。
// DOM ノードにはホストが新しい ref を振るので、`type`/`clearInput` は `WebViewDOM.bridgeRefMap` で
// 写してから送る(宣言参照)。
//
// **殺しスイッチは対象ごとに別の口**(どちらも既定オン。1つに束ねない ——
// 束ねると「ブラウザだけ止めて A/B」が取れず、切り分けで効く道具を失う):
//   ブラウザ本体          → `FT_BROWSER_DOM=off`(iOS Safari 側と同じ変数)
//   自作アプリの WebView  → `FT_WEBVIEW_DOM=off`(**iOS in-app 側と同じ変数・同じ意味**
//                            = 「テスト対象アプリの WebView を DOM で読むか」。OS で別名にしない)
//
// **Chrome 側の成立条件は未実測**(ソケット公開条件。実測できた端末では常に見えていた)。
// 取れないときは例外にせず黙って a11y のまま(下の `read` の宣言参照)。

import CryptoKit
import Foundation
import FTCore

public enum AndroidWebViewDOM {

    /// パッケージ名 → CDP ソケット名(pid 不要)。**`com.android.chrome` だけ実測**。
    /// 他チャンネル(beta/dev/canary)はソケット名が同じという確証が無いので**推測で足さない**
    /// (誤った名前を書くより、対象外として a11y へ黙って落ちるほうが安全)。
    private static let browserSockets: [String: String] = [
        "com.android.chrome": "chrome_devtools_remote",
    ]

    /// 対象パッケージのブラウザ用ソケット名。既知集合に無ければ nil(= ブラウザではない)
    public static func browserSocketName(packageID: String) -> String? {
        browserSockets[packageID]
    }

    /// 自作アプリの CDP ソケット名。**pid が付く**(ブラウザの固定名と規則が違う。冒頭参照)。
    /// pid は**アプリ自身の pid**(WebView のレンダラではない)
    public static func appSocketName(pid: Int) -> String { "webview_devtools_remote_\(pid)" }

    // MARK: - どの木を使うか(純粋。デバイスに触る前にここだけで決まる)

    /// DOM を読む経路。ブラウザと自作アプリは**ソケット規則も門も違う**ので型で分ける
    public enum Route: Equatable {
        /// a11y のまま(DOM は読まない)
        case a11y
        /// ブラウザ本体。ソケット名はパッケージ固定で pid を引かなくてよい
        case browser(socket: String)
        /// テスト対象アプリ自身の WebView。ソケットは pid から引く(`resolveAppSocket`)
        case appWebView
    }

    /// **DOM を読むか a11y のままか**(純粋)。
    ///
    /// **門は対象で違う**:
    /// - ブラウザ: **a11y が足りていれば読まない**(a11y は 6〜20 倍速く、木が出来る窓を過ぎれば
    ///   内容は一致する。`WebViewDOM.browserA11yLooksSufficient` の宣言参照)
    /// - 自作アプリ: **a11y の充足度では切り替えない**。足りて見えても版で属性が入れ替わるので
    ///   (冒頭の 124/150 の実測)、問うているのは「読めているか」ではなく「**同じ属性が出るか**」。
    ///   代わりの門は **`webView` ノードの有無**だけ —— 無い画面で pid 引きと forward を払わない
    ///   (ブラウザはこの門を持たない —— Chrome は本文非公開の画面でノードごと落とすため。
    ///   **アプリ自身の WebView は自分の a11y ツリーに出る**ので事情が違う)
    public static func route(packageID: String, hasWebViewNode: Bool, a11yLooksSufficient: Bool,
                             browserDOMEnabled: Bool, appWebViewDOMEnabled: Bool) -> Route {
        if let socket = browserSocketName(packageID: packageID) {
            guard browserDOMEnabled, !a11yLooksSufficient else { return .a11y }
            return .browser(socket: socket)
        }
        guard appWebViewDOMEnabled, hasWebViewNode else { return .a11y }
        return .appWebView
    }

    // MARK: - 自作アプリのソケット解決(pid → ソケット名。純粋部分)

    /// 端末への問い合わせを**1往復に畳む**ための区切り(adb は1回ごとに数十 ms かかり、
    /// ここは毎 snapshot の経路)。前半が `pidof`、後半が `/proc/net/unix` の抜粋
    static let probeMarker = "--ft-sockets--"

    /// pid とソケット一覧をまとめて採る adb 引数(純粋)。
    /// 素のシェル文字列へ埋めるので `AndroidPackageName` で検める。落ちたら nil = この経路を使わない
    static func probeCommand(packageID: String) -> [String]? {
        guard AndroidPackageName.isShellSafe(packageID) else { return nil }
        // grep で端末側から絞る(一覧そのものは数百行あり、要るのは devtools の口だけ)
        return ["shell", "pidof \(packageID); echo \(probeMarker); "
                + "cat /proc/net/unix | grep devtools_remote"]
    }

    /// ソケット解決の結果。**`socket` 以外はすべて「a11y のまま」に読み替える**(呼び出し側)
    public enum AppSocketResolution: Equatable {
        case socket(String)
        /// `pidof` が空 = アプリが起きていない
        case appNotRunning
        /// pid はあるがソケットが無い = WebView がまだ生成されていない / debuggable でない
        case noWebView
        /// 候補が複数(同名プロセスが複数 pid で走っている等)。**推測で1つ選ばない** ——
        /// 外すと**別プロセスの DOM を本物の画面として木へ差し込む**(気付けない誤り)
        case ambiguous([String])
        /// 端末へ問い合わせられなかった(adb 失敗)
        case unavailable
    }

    /// 端末に問い合わせて `resolveAppSocket` の結果を返す(**失敗経路の説明用**。撮る経路は
    /// `withRankedTabs` が同じ判定を内側で行い、結果を nil に畳むのでここで1回だけ引き直す)
    static func appSocketResolution(packageID: String,
                                    adb: (_ args: [String]) throws -> String) -> AppSocketResolution {
        guard let command = probeCommand(packageID: packageID),
              let output = try? adb(command) else { return .unavailable }
        return resolveAppSocket(probeOutput: output)
    }

    /// `probeCommand` の出力 → ソケット名(純粋)。
    ///
    /// 一覧には**他アプリの `webview_devtools_remote_<別 pid>` も Chrome の
    /// `chrome_devtools_remote` も並ぶ**ので、採るのは**自分の pid と厳密一致する名前だけ**。
    public static func resolveAppSocket(probeOutput: String) -> AppSocketResolution {
        guard let marker = probeOutput.range(of: probeMarker) else { return .unavailable }
        let pids = pidList(String(probeOutput[..<marker.lowerBound]))
        guard !pids.isEmpty else { return .appNotRunning }
        let listing = String(probeOutput[marker.upperBound...])
        let names = Set(devtoolsSockets(inProcNetUnix: listing))
        // **一覧そのものを読めない端末**(`/proc/net/unix` が権限で弾かれる)では pid の規則から
        // 名前を組み立て、実在の判定は続く HTTP に任せる。pid が複数のときは組み立てない
        // (実在を確かめられないまま別プロセスを覗きに行くことになる)
        if names.isEmpty, listingUnreadable(listing) {
            let derived = pids.map { appSocketName(pid: $0) }
            return derived.count == 1 ? .socket(derived[0]) : .ambiguous(derived)
        }
        let matched = pids.map { appSocketName(pid: $0) }.filter { names.contains($0) }
        switch matched.count {
        case 0: return .noWebView
        case 1: return .socket(matched[0])
        default: return .ambiguous(matched.sorted())
        }
    }

    /// `pidof` の出力(空白区切り。同名プロセスが複数返ることがある)。
    /// 数字でない語は落とす(stderr が混ざっても pid と読み違えない)
    static func pidList(_ text: String) -> [Int] {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\r" || $0 == "\t" })
            .compactMap { Int($0) }
    }

    /// `/proc/net/unix` の行から**抽象ソケット名**を採る(純粋。先頭の `@` は落とす)。
    /// パス欄は行末なので `@` から行末までが名前。`devtools_remote` を含む行だけ返し、
    /// **どれを使うかは呼び出し側が決める**
    static func devtoolsSockets(inProcNetUnix text: String) -> [String] {
        text.split(separator: "\n").compactMap { line -> String? in
            guard let at = line.lastIndex(of: "@") else { return nil }
            let name = line[line.index(after: at)...].trimmingCharacters(in: .whitespaces)
            guard name.contains("devtools_remote") else { return nil }
            return name
        }
    }

    /// 一覧を読めなかった形(`Shell` は stderr を stdout へ混ぜるので、失敗も同じ文字列に来る)
    private static func listingUnreadable(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("permission denied") || lower.contains("no such file")
            || lower.contains("not permitted")
    }

    /// スキームと `www.` だけを落とした比較用の形。Chrome のアドレス欄はこの2つを隠して出す
    /// (実測: タブ URL `https://www.jma.go.jp/bosai/forecast/` に対し欄の値は
    /// `jma.go.jp/bosai/forecast/`)。**フラグメントはここでは落とさない** ——
    /// 同じページの2タブを分ける唯一の材料がフラグメントのことがあり、
    /// ここで落とすと**区別したい当の差が消えて背面タブと同点になる**
    static func normalizedURL(_ url: String) -> String {
        var s = url
        for prefix in ["https://", "http://"] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
        }
        if s.hasPrefix("www.") { s = String(s.dropFirst(4)) }
        return s
    }

    /// フラグメントまで落とした形(1段ゆるい一致に使う)
    static func withoutFragment(_ url: String) -> String {
        guard let hash = url.firstIndex(of: "#") else { return url }
        return String(url[..<hash])
    }

    /// CDP の `/json` を**確からしい順**に並べる(純粋)。**1つに決め打ちしない** ——
    /// 呼び出し側が上から順に評価を試し、**応答したものを能動タブとみなす**
    /// (`read` の宣言参照)。
    ///
    /// **`/json` は MRU 順ではない**(実測して撤回した。7タブの Chrome で
    /// 先頭は前面ではない別サイトだった)。順序を信じて1つ選ぶと**背面タブを掴む**ことがあり、
    /// **Chrome は背面タブの JS を止めるので評価が返らない**(実測で 183 秒待っても返らなかった)。
    ///
    /// 並べる根拠は強い順に ①アドレス欄の値とタブ URL が一致(スキーム/`www.` だけ正規化)→
    /// ②フラグメントまで落とせば一致 → ③タブ URL がアドレス欄の値を含む → ④タブ title が
    /// a11y の `WebView` ラベルと一致 → ⑤残り。**題名だけでは足りない**(同じページを2タブ開くと
    /// 題名が同じになり、実際にそれで背面タブを選んで固まった)。
    /// about:blank も候補にする。除くのは devtools 自身のページと、ページ以外の型・ソケット欠落だけ
    public static func rankedTabs(webViewLabel: String?, urlBarValue: String?,
                                  targets: [[String: Any]]) -> [String] {
        struct Page { let index: Int; let url: String; let title: String; let socket: String }
        let pages: [Page] = targets.enumerated().compactMap { index, t in
            guard (t["type"] as? String) == "page",
                  let socket = t["webSocketDebuggerUrl"] as? String, !socket.isEmpty else { return nil }
            let url = (t["url"] as? String) ?? ""
            guard !url.hasPrefix("devtools://") else { return nil }
            return Page(index: index, url: url, title: (t["title"] as? String) ?? "", socket: socket)
        }
        let bar = (urlBarValue ?? "").trimmingCharacters(in: .whitespaces)
        let label = (webViewLabel ?? "").trimmingCharacters(in: .whitespaces)
        func rank(_ page: Page) -> Int {
            let url = normalizedURL(page.url)
            let barURL = normalizedURL(bar)
            if !bar.isEmpty, url == barURL { return 0 }
            if !bar.isEmpty, withoutFragment(url) == withoutFragment(barURL) { return 1 }
            if !bar.isEmpty, url.contains(barURL) { return 2 }
            if !label.isEmpty, page.title == label { return 3 }
            return 4
        }
        // 同順位は元の並びを保つ(`sorted` は安定でないので index を第2キーにする)
        return pages.map { (rank($0), $0.index, $0.socket) }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            .map(\.2)
    }

    /// a11y の `#url_bar` の value(能動タブの手掛かり②。宣言コメント参照)
    public static func urlBarValue(in elements: [ElementInfo]) -> String? {
        elements.first(where: { $0.identifier == "url_bar" })?.value
    }

    /// serial ごとに host 側の forward port を固定(pid が使えないブラウザ経路でも、並列 run で
    /// 別デバイスの forward と衝突しないようにする)。SHA256 で決定的に散らす
    /// (`String.hashValue` はプロセスごとに乱数化され再現しない = 同じ入力でも run ごとに port が変わる)
    static func stablePort(seed: String) -> Int {
        let digest = SHA256.hash(data: Data(seed.utf8))
        let value = digest.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        return 10000 + (value % 20000)
    }

    struct AdbNonZeroExit: Error { let args: [String]; let status: Int32; let output: String }

    /// DOM 用 adb の出力の採り方(純粋)。**forward 系だけ終了コード非ゼロで投げる**(失敗した forward を成功と読むと、
    /// 張れていない port へ続く HTTP が空振りして理由が消える)。probe の shell 命令は grep の不一致などで
    /// 非ゼロになるのが普通なので、出力をそのまま返す(`resolveAppSocket` が出力の形で判定する)
    static func outputRequiringSuccess(args: [String], status: Int32, output: String) throws -> String {
        if args.first == "forward", status != 0 { throw AdbNonZeroExit(args: args, status: status, output: output) }
        return output
    }

    /// forward の host port の種(純粋)。**ブラウザは serial だけ**(既存の値を動かさない)。
    /// 自作アプリはソケット名を混ぜる —— 同じ端末のブラウザ経路と自作アプリ経路が
    /// 別プロセスから同時に forward されうるので、同じ port を取り合わせない
    static func portSeed(serial: String, appSocket: String?) -> String {
        guard let appSocket else { return serial }
        return "\(serial)#\(appSocket)"
    }
}

// MARK: - I/O(adb + CDP)。ここはデバイスが要るので純粋部分と分けてある

public extension AndroidWebViewDOM {

    /// **既定はオン**。ブラウザ本体の殺しスイッチ `FT_BROWSER_DOM=off`(iOS Safari 側と同じ変数)
    static var isBrowserDOMEnabled: Bool {
        (ProcessInfo.processInfo.environment[ProcessEnvironmentKey.browserDOM] ?? "").lowercased() != "off"
    }

    /// **既定はオン**。自作アプリの WebView の殺しスイッチ `FT_WEBVIEW_DOM=off`。
    /// **iOS in-app 側と同じ変数・同じ意味**(= テスト対象アプリの WebView を DOM で読むか)で、
    /// ブラウザの `FT_BROWSER_DOM` とは口を分ける(冒頭参照)
    static var isAppWebViewDOMEnabled: Bool {
        (ProcessInfo.processInfo.environment[ProcessEnvironmentKey.webViewDOM] ?? "").lowercased() != "off"
    }

    /// CDP で能動タブ/ページの DOM を1往復読む。**失敗は握って nil**(未対応ブラウザ・非公開ソケット・
    /// WebView 未生成・タブ未選択はどれも普通にあるので、取れないことを例外にしない。呼び出し側は
    /// この nil を「a11y のまま」に読み替える)。
    /// **経路の判定はここでしない**(`route` で済ませて渡す)

    /// ソケット解決 → port forward → タブ一覧 → 順位付け までを1箇所に置き、
    /// **繋いだ状態のまま** body へ候補の WebSocket URL を渡す(forward は body の間だけ張る)。
    /// DOM 読みとページ画像の取得が同じ経路を通るための土台
    internal static func withRankedTabs<T>(
        serial: String, packageID: String, route: Route,
        webViewLabel: String?, urlBarValue: String?,
        adb: (_ args: [String]) throws -> String,
        _ body: ([String]) async -> T?) async -> T? {
        let socket: String
        // ブラウザは serial だけで port を決める(既存の値を動かさない。portSeed の宣言参照)
        let appSocket: String?
        switch route {
        case .a11y:
            return nil
        case .browser(let name):
            socket = name
            appSocket = nil
        case .appWebView:
            guard let command = probeCommand(packageID: packageID),
                  let output = try? adb(command),
                  case .socket(let name) = resolveAppSocket(probeOutput: output) else { return nil }
            socket = name
            appSocket = name
        }
        let port = stablePort(seed: portSeed(serial: serial, appSocket: appSocket))
        guard (try? adb(["forward", "tcp:\(port)", "localabstract:\(socket)"])) != nil else { return nil }
        defer { _ = try? adb(["forward", "--remove", "tcp:\(port)"]) }
        guard let list = await getJSON(port: port) else { return nil }
        let ranked = rankedTabs(webViewLabel: webViewLabel, urlBarValue: urlBarValue, targets: list)
        return await body(Array(ranked.prefix(maxTabAttempts)))
    }

    /// **ページの画像を CDP から撮る**(`Page.captureScreenshot`)。
    /// Android の端末側キャプチャ(`UiAutomation.takeScreenshot` / `adb screencap` /
    /// エミュレータ gRPC のいずれも)は **WebView のレイヤを取り逃すことがある**
    /// (E2E-Android の WebView 画面で再現。木には全要素が居るのに
    /// 3経路とも同じ空白を返し、CDP だけが中身を返した)。失敗は握って nil
    static func capturePagePNG(serial: String, packageID: String, route: Route,
                               webViewLabel: String?, urlBarValue: String?,
                               adb: (_ args: [String]) throws -> String) async -> Data? {
        await withRankedTabs(serial: serial, packageID: packageID, route: route,
                             webViewLabel: webViewLabel, urlBarValue: urlBarValue, adb: adb) { tabs in
            for webSocket in tabs {
                if case .browser = route {
                    guard await evaluate(webSocket: webSocket, javaScript: livenessJavaScript, timeout: livenessTimeout) != nil else { continue }
                }
                guard let result = await call(webSocket: webSocket, method: "Page.captureScreenshot",
                                              params: ["format": "png"]),
                      let base64 = result["data"] as? String,
                      let png = Data(base64Encoded: base64), !png.isEmpty else { continue }
                return png
            }
            return nil
        }
    }

    /// **端まで一発で飛ばす**(CDP)。`.jumped` = 代入を撃てた(既に端に居て動かなかった場合も
    /// `.jumped(moved: false)` = 「ジェスチャは要らなかった」)。`.noRoom` = ページに応答はあるが
    /// その向きのスクロール余地が無い(その回だけ通常のスワイプへ。手段の無効化はしない)。
    /// `.unavailable` = ソケット・タブが無い等で使えない。
    ///
    /// **これが効く画面ではスワイプを1本も撃たない**。Android の端送りは 1 本 ≒ 6 行しか進まず、
    /// 長文では往復回数がそのまま所要になる(受け手の実文書で 19.2s)。ページの中身は
    /// **DOM を持っているので位置を代入できる** —— iOS の in-app が `WKScrollView.contentOffset` で
    /// 既にやっているのと同じ判断(PT-3.22 / PT-3.27)。実測 28ms。
    ///
    /// 対象の選び方: `document.scrollingElement` にその向きの余地があればそれ。無ければ
    /// **面積が最大でスクロール余地のある要素**(独自のスクロール容器を持つページ用)。
    /// どちらも見つからなければ false を返して**呼び手はジェスチャへ落ちる**
    static func scrollToEdge(serial: String, packageID: String, route: Route,
                             finger: FTSwipeDirection, urlBarValue: String?,
                             adb: (_ args: [String]) throws -> String) async -> ScrollJump {
        let axis = (finger == .up || finger == .down) ? "v" : "h"
        // 指の向きとコンテンツの向きは逆(指を上へ = 末尾へ送る)
        let toEnd = (finger == .up || finger == .left)
        // ブラウザは裏のタブも一覧に出る。裏を動かして「もう端」と答えると、表のページを送らずに ✅ になる
        let visibleTabOnly: Bool
        if case .browser = route { visibleTabOnly = true } else { visibleTabOnly = false }
        let javaScript = edgeJavaScript(axis: axis, toEnd: toEnd, visibleTabOnly: visibleTabOnly)
        let reply = await withRankedTabs(serial: serial, packageID: packageID, route: route,
                                         webViewLabel: nil, urlBarValue: urlBarValue, adb: adb) { tabs in
            var sawNone = false
            for webSocket in tabs {
                // 答えない裏のタブに評価の締切(3秒)を払わない(`readFromTabs` と同じ)
                if visibleTabOnly {
                    guard await evaluate(webSocket: webSocket, javaScript: livenessJavaScript, timeout: livenessTimeout) != nil else { continue }
                }
                guard let value = await evaluate(webSocket: webSocket, javaScript: javaScript) else { continue }
                if value == "hidden" { continue }
                if value == "none" { sawNone = true; continue }
                return value
            }
            // ブラウザのタブは、読み込み中で一度答えないことがある。使えないと控えさせず、この回だけ通常の払いへ落とす
            return sawNone || visibleTabOnly ? "none" : nil
        }
        guard let reply else { return .unavailable }
        return reply == "none" ? .noRoom : .jumped(moved: scrollMoved(reply))
    }

    /// 端送りの式。答え = hidden / none / `<前>|<後>`(`scrollMoved` が読む)
    /// 指で送れない箱(overflow: hidden)も代入では動くので除く。動かすとページの配置がずれ、送りたい一覧は動かないまま「端」になる
    /// ページ → 画面の中央(= 指が乗る所。shadow DOM の中も見る)を含む枠 → 同じ列に見えている枠の順に、動くものが出るまで送る。ページに
    /// 少しだけ余地があり本体が内側の一覧の形で、一覧の途中を「もう端」と答えないため。覆われた枠と、指の送りを外へ渡さない枠が浮いた層
    /// (fixed・ダイアログ)にあるときの層の外は動かさない(人の指では動かず、閉じた後の位置が変わる)。
    /// 指の下の枠が層の中かは祖先の並び(`under`)で見る = `contains` は shadow DOM の境界を越えない。
    /// 本体が iframe(中を読めない)・見えている窓に余地がある(拡大中・横へはみ出すページ)回は、端と言わずに none(= 従来の送りへ)
    /// 先頭へ送る回で、縦に動きうる物が1つも無いと言えるブラウザのページ(短いページ)は「もう先頭」と答える(`nothingMoves`)。none にすると
    /// 通常の払いが引っ張って更新になり、押した結果・入力が消える(Pixel 3a で確認)。画面に収まらない要素・はみ出す箱・canvas・iframe・
    /// touch-action の指定が1つでもあれば、ページのスクリプトが指で動かす作りかもしれないので言い切らない(中身を上へずらすと scrollHeight には
    /// 出ないので、余地だけでは分からない)
    /// 先頭へは負の値を入れる(逆向きに積む枠は終わりの側が 0 で先頭が負。普通の枠は 0 で止まる)。
    /// 枠か祖先が裏返し(scaleY(-1) 等)なら、画面での向きと逆へ動くので始まりと終わりを入れ替える
    /// `asksOnly` = 位置を変えずに聞く(縦だけ)。答え = hidden / moves(画面の中央を払えば動く)/ inside(moves のうち、中央を含む枠がただ1つでその枠自身が動く)/ aside(動くのは中央の外の枠だけ)/ outside(中央を含む枠はただ1つで、もう動かない。動くのは外側のページ)/ still(先頭へ送る回だけ: 払っても動く物が無い)/ end(末尾へ送る回だけ: 送れるページが末尾に着いている)/ none(言えない)。
    /// inside・outside・aside には、その枠の見えている部分を `@左,上,幅,高さ`(px)で付ける(aside は動く枠の全部。木のどの枠かをホストが確かめる)。
    /// 引っ張っても再読み込みにならないページ(`overscroll-behavior-y: contain / none`。画面の中央の枠がそこで止める形も)には still と答えない = 払っても失う物が無く、
    /// 引くと前の発言を足す作りでは払わないと届かない。ページに効くのは Chrome 140 から `html` の指定だけで、
    /// それより前は `html` の overflow が visible なら `body` の指定(Chromium の `PropagateOverscrollBehaviorFromRoot`)
    /// 動かす相手の選び方は端送りと同じ式 = moves・inside・aside と答えた回の端送りは、その相手を動かす。例外は先頭へ送る回の aside: 見えていて動く枠を
    /// 全部言う(中央の縦線に掛からない枠だけが途中に居ると none になり、既定の払いがページを引っ張って再読み込みさせた)。端送りはその枠を動かさず
    /// 「もう動かない」と答えるだけ。末尾へ送る回は引っ張りが無く、足すと枠を選べない赤(`heldByAreas`)が増えるだけなので足さない
    static func edgeJavaScript(axis: String, toEnd: Bool, visibleTabOnly: Bool, asksOnly: Bool = false) -> String {
        """
        (function(){
          var axis = "\(axis)", toEnd = \(toEnd);
          if (\(visibleTabOnly) && document.visibilityState === "hidden") return "hidden";
          function room(e){
            return axis === "v" ? e.scrollHeight - e.clientHeight : e.scrollWidth - e.clientWidth;
          }
          function overflowOf(e){
            var style = window.getComputedStyle(e);
            return axis === "v" ? style.overflowY : style.overflowX;
          }
          function fingerScrolls(e){ return /^(auto|scroll|overlay)$/.test(overflowOf(e)); }
          function bodyScrollsItself(){
            var html = window.getComputedStyle(document.documentElement);
            return document.scrollingElement !== document.body && (html.overflowY !== "visible" || html.overflowX !== "visible");
          }
          function pageScrolls(){
            var o = overflowOf(document.documentElement);
            if (o === "visible" && document.body) o = overflowOf(document.body);
            return o !== "hidden" && o !== "clip";
          }
          function underFinger(){
            var x = window.innerWidth / 2, y = window.innerHeight / 2, found = [], e = document.elementFromPoint(x, y);
            while (e && e.shadowRoot) { var i = e.shadowRoot.elementFromPoint(x, y); if (!i || i === e) break; e = i; }
            for (; e; e = e.assignedSlot || e.parentElement || (e.getRootNode && e.getRootNode().host)) found.push(e);
            return found;
          }
          function unreadable(e){
            if (/^I?FRAME$/.test(e.tagName)) return true;
            if (e.tagName.indexOf("-") < 0 || e.shadowRoot) return false;
            var r = document.createRange(); r.selectNodeContents(e);
            return !Array.prototype.some.call(r.getClientRects(), function(b){ return b.width * b.height > 0; });
          }
          function mainIsFrame(chain){
            var e = chain[0]; if (!e || !unreadable(e)) return false;
            var r = e.getBoundingClientRect(); return r.width * r.height >= window.innerWidth * window.innerHeight / 2;
          }
          function isFrame(e){
            return e !== document.documentElement && (e !== document.body || bodyScrollsItself()) && room(e) > 4 && fingerScrolls(e);
          }
          var under = underFinger();
          var frames = Array.prototype.slice.call(document.querySelectorAll("*"), 0, 2000)
            .concat(under.filter(function(e){ return e.getRootNode && e.getRootNode() !== document; })).filter(isFrame);
          frames.sort(function(a, b){ return b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight; });
          function shows(e){
            var r = e.getBoundingClientRect();
            var l = Math.max(r.left, 0), t = Math.max(r.top, 0);
            var w = Math.min(r.right, window.innerWidth) - l, h = Math.min(r.bottom, window.innerHeight) - t;
            return w > 0 && h > 0 && [[.5, .5], [.25, .25], [.75, .25], [.25, .75], [.75, .75]].some(function(at){
              var hit = document.elementFromPoint(l + w * at[0], t + h * at[1]);
              return !!hit && (hit === e || e.contains(hit));
            });
          }
          function floats(e){
            if (window.getComputedStyle(e).position === "fixed") return true;
            return [":modal", ":popover-open"].some(function(s){ try { return e.matches(s); } catch (x) { return false; } });
          }
          function keepsScroll(e){
            var style = window.getComputedStyle(e);
            return /contain|none/.test((axis === "v" ? style.overscrollBehaviorY : style.overscrollBehaviorX) || "");
          }
          function pans(){
            var v = window.visualViewport, d = document.documentElement; if (!v) return false;
            var at = axis === "v" ? v.offsetTop : v.offsetLeft;
            var end = axis === "v" ? Math.max(d.clientHeight, window.innerHeight) - v.height : Math.max(d.clientWidth, window.innerWidth) - v.width;
            return (toEnd ? end - at : at) >= 2;
          }
          var shown = frames.filter(shows), chain = under.filter(isFrame), page = document.scrollingElement || document.documentElement;
          var column = shown.filter(function(e){
            var r = e.getBoundingClientRect();
            return axis === "v" ? r.left <= window.innerWidth / 2 && r.right > window.innerWidth / 2
                                : r.top <= window.innerHeight / 2 && r.bottom > window.innerHeight / 2;
          });
          var stop = under.findIndex(function(e){
            return e !== document.documentElement && e !== document.body && fingerScrolls(e) && keepsScroll(e);
          });
          var layer = stop < 0 ? undefined : under.slice(stop).find(floats), targets;
          if (layer) {
            var depth = under.indexOf(layer);
            targets = chain.filter(function(e){ return under.indexOf(e) <= depth; }).concat(column.filter(function(e){ return layer.contains(e); }));
          } else if (page && room(page) > 4 && pageScrolls()) {
            targets = [page].concat(chain, column);
          } else {
            targets = chain.concat(shown.slice(0, 1), column);
          }
          function fingerIsFree(all){
            var at = under[0];
            if (all.length > 2000 || !at || /^(CANVAS|EMBED|OBJECT|VIDEO)$/.test(at.tagName) || unreadable(at) || pans()) return false;
            return !under.some(function(e){ return !/^(auto|manipulation)?$/.test(window.getComputedStyle(e).touchAction || ""); });
          }
          function nothingMoves(){
            var all = document.querySelectorAll("*");
            if (!fingerIsFree(all)) return false;
            return !Array.prototype.slice.call(all).concat(under).some(function(e){
              var r = e.getBoundingClientRect();
              return room(e) > 4 || (r.width > 0 && r.height > 0 && (r.top < -1 || r.bottom > window.innerHeight + 1));
            });
          }
          function offset(e){ return axis === "v" ? e.scrollTop : e.scrollLeft; }
          function endOf(e){
            var end = toEnd;
            for (var p = e; p; p = p.assignedSlot || p.parentElement || (p.getRootNode && p.getRootNode().host)) {
              var m = (window.getComputedStyle(p).transform || "").replace(/^[^(]*\\(/, "").split(",").map(parseFloat);
              if ((m.length === 16 ? m[axis === "v" ? 5 : 0] : m[axis === "v" ? 3 : 0]) < 0) end = !end;
            }
            return end;
          }
          if (\(asksOnly)) {
            if (axis !== "v") return "none";
            var known = [page].concat(frames);
            if (known.some(function(e){ return !/^(horizontal-tb)?$/.test(window.getComputedStyle(e).writingMode || ""); })) return "none";
            function stacksBack(e){
              var s = window.getComputedStyle(e);
              return e !== page && /flex$/.test(s.display || "")
                && (/^column-reverse/.test(s.flexDirection || "") || (/^row/.test(s.flexDirection || "") && s.flexWrap === "wrap-reverse"));
            }
            function moves(e){
              var at = offset(e);
              if (at < 0 || stacksBack(e)) at += room(e);
              return endOf(e) ? room(e) - at >= 2 : at >= 2;
            }
            function jumpsInPage(e){
              for (; e; e = e.parentElement) {
                if (e.tagName !== "A" || !/^(absolute|fixed)$/.test(window.getComputedStyle(e).position)) continue;
                var to = /^#(.+)$/.exec(e.getAttribute("href") || "");
                return !!to && !!document.getElementById(to[1]);
              }
              return false;
            }
            function pullKeepsThePage(){
              var root = document.documentElement, style = window.getComputedStyle(root);
              var version = /Chrome\\/(\\d+)/.exec((window.navigator && window.navigator.userAgent) || "");
              if (!version) return false;
              var plain = style.overflowX === "visible" && style.overflowY === "visible";
              var holder = +version[1] < 140 && plain && document.body ? document.body : root;
              return /contain|none/.test(window.getComputedStyle(holder).overscrollBehaviorY || "");
            }
            function nothingAbove(){
              var all = Array.prototype.slice.call(document.querySelectorAll("*"));
              if (!fingerIsFree(all)) return false;
              all = all.concat(under);
              var pageHolds = room(page) > 4 && pageScrolls();
              var clips = all.filter(function(e){
                return e !== document.documentElement && e !== document.body && known.indexOf(e) < 0
                  && /^(hidden|clip)$/.test(overflowOf(e)) && e.clientWidth >= 2 && e.clientHeight >= 2;
              });
              return !all.some(function(e){
                if (e === page || e === document.documentElement || (e === document.body && !bodyScrollsItself())) return false;
                var r = e.getBoundingClientRect(), drawn = r.width > 0 && r.height > 0;
                if (drawn && r.bottom <= 0 && jumpsInPage(e)) return false;
                if (drawn && r.top < -1) return true;
                if (drawn && clips.some(function(c){ return c !== e && c.contains(e) && r.top < c.getBoundingClientRect().top - 1; })) return true;
                var held = pageHolds || frames.some(function(f){ return f !== e && f.contains(e); });
                if (drawn && !held && r.bottom > window.innerHeight + 1) return true;
                if (known.indexOf(e) >= 0 || e.clientWidth < 2 || e.clientHeight < 2) return false;
                return room(e) > 4 && !(held && overflowOf(e) === "visible");
              });
            }
            function placeOf(e){
              var r = e.getBoundingClientRect(), l = Math.max(r.left, 0), t = Math.max(r.top, 0);
              var right = Math.min(r.right, window.innerWidth), bottom = Math.min(r.bottom, window.innerHeight);
              for (var p = e.assignedSlot || e.parentElement || (e.getRootNode && e.getRootNode().host); p; p = p.assignedSlot || p.parentElement || (p.getRootNode && p.getRootNode().host)) {
                if (p === document.body || p === document.documentElement || overflowOf(p) === "visible") continue;
                var c = p.getBoundingClientRect();
                l = Math.max(l, c.left); t = Math.max(t, c.top); right = Math.min(right, c.right); bottom = Math.min(bottom, c.bottom);
              }
              var zoom = (window.devicePixelRatio || 1) * ((window.visualViewport && window.visualViewport.scale) || 1);
              return "@" + [l, t, right - l, bottom - t].map(function(n){ return Math.round(n * zoom); }).join();
            }
            if (chain.length === 1 && targets.indexOf(chain[0]) >= 0 && moves(chain[0])) return "inside" + placeOf(chain[0]);
            if (chain.length === 1 && stop < 0 && targets.indexOf(chain[0]) >= 0 && targets.indexOf(page) >= 0 && moves(page)) return "outside" + placeOf(chain[0]);
            if (targets.some(function(e){ return (e === page || chain.indexOf(e) >= 0) && moves(e); })) return "moves";
            var wouldPull = !toEnd && !layer && stop < 0 && !pullKeepsThePage() && !pans() && !mainIsFrame(under);
            var offered = wouldPull ? targets.concat(shown) : targets;
            var beside = offered.filter(function(e, i){ return offered.indexOf(e) === i && moves(e); });
            if (beside.length > 0) return "aside" + beside.map(placeOf).join("") + "|" + beside.map(offset).join();
            if (toEnd && room(page) > 4 && pageScrolls() && stop < 0 && !pans() && !mainIsFrame(under)) return "end";
            return !toEnd && !known.some(moves) && stop < 0 && !pullKeepsThePage() && nothingAbove() ? "still" : "none";
          }
          if (\(visibleTabOnly) && axis === "v" && !toEnd && nothingMoves()) return "0|0";
          if (targets.length === 0) return "none";
          function jump(e){
            var before = offset(e), end = endOf(e);
            var to = end ? room(e) : -room(e);
            if (axis === "v") { e.scrollTop = to; } else { e.scrollLeft = to; }
            return { moved: Math.abs(offset(e) - before) > 1, reply: before + "|" + offset(e) };
          }
          var first = null;
          for (var k = 0; k < targets.length; k++) {
            var result = jump(targets[k]);
            if (result.moved) return result.reply;
            first = first || result;
          }
          if (mainIsFrame(under) || pans()) return "none";
          return first.reply;
        })()
        """
    }

    /// 答えと、画面の中央を含む枠とページの位置。`<答え>|<位置の並び>`。`aside` は脇の枠の位置も載せる(載せないと、脇の一覧が惰性で動く間を
    /// 止まったと読んで払い、着いた頃には先頭に居て、ページを引っ張って再読み込みさせる。`settledPageReply`)
    static func pageEdgeJavaScript(toEnd: Bool) -> String {
        """
        (function(){
          var reply = \(edgeJavaScript(axis: "v", toEnd: toEnd, visibleTabOnly: true, asksOnly: true));
          var x = window.innerWidth / 2, y = window.innerHeight / 2, e = document.elementFromPoint(x, y);
          var at = [(document.scrollingElement || document.documentElement).scrollTop];
          while (e && e.shadowRoot) { var i = e.shadowRoot.elementFromPoint(x, y); if (!i || i === e) break; e = i; }
          for (; e; e = e.assignedSlot || e.parentElement || (e.getRootNode && e.getRootNode().host)) at.push(e.scrollTop);
          return reply + "|" + at.join();
        })()
        """
    }

    /// 止まったかを聞き直す間隔(秒)。60fps で3コマ
    static let pageMotionProbeSeconds: Double = 0.05

    /// まだ動くと答えた回は、位置が2回続けて同じになるまで聞き直す。惰性で動いている間の「まだ動く」で払うと、指が着く頃には先頭に
    /// 着いていて、ページを引っ張って再読み込みさせる。`pause` の引数 = 動いているのを1度でも見たか(false = 最初の確かめ)
    static func settledPageReply(first: String, pause: (_ moving: Bool) async -> Bool, ask: () async -> String?) async -> String {
        func mayMove(_ reply: String) -> Bool { ["moves", "inside", "aside", "outside"].contains(pageEdgeWord(reply)) }
        var last = first, moving = false
        while mayMove(last), await pause(moving), let again = await ask(), again != last { last = again; moving = true }
        return last
    }

    private static func pageEdgeWord(_ reply: String) -> String { String(reply.prefix { $0 != "|" && $0 != "@" }) }

    /// `@左,上,幅,高さ` の並び。1つでも読めなければ空(動く枠が減って見えると、選ぶ相手を取り違える)
    static func pageEdgeAreas(_ reply: String) -> [FTRect] {
        let places = reply.prefix(while: { $0 != "|" }).split(separator: "@").dropFirst()
        let areas = places.compactMap { place -> FTRect? in
            let numbers = place.split(separator: ",").compactMap { Double($0) }
            return numbers.count == 4 ? FTRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]) : nil
        }
        return areas.count == places.count ? areas : []
    }

    /// 払う前に、前面のタブへ「`finger` へ払って動く物があるか」を聞く(位置は変えない)。nil = 答えられない・言い切れない
    static func pageEdge(serial: String, packageID: String, route: Route, finger: FTSwipeDirection, motionSeconds: Double, urlBarValue: String?,
                         adb: (_ args: [String]) throws -> String) async -> WebPageEdgeReply? {
        guard case .browser = route, finger == .up || finger == .down else { return nil }
        let javaScript = pageEdgeJavaScript(toEnd: finger == .up)
        return await withRankedTabs(serial: serial, packageID: packageID, route: route, webViewLabel: nil, urlBarValue: urlBarValue, adb: adb) { tabs in
            for webSocket in tabs {
                guard await evaluate(webSocket: webSocket, javaScript: livenessJavaScript, timeout: livenessTimeout) != nil,
                      let value = await evaluate(webSocket: webSocket, javaScript: javaScript), !value.hasPrefix("hidden") else { continue }
                let clock = ContinuousClock()
                var movingSince: ContinuousClock.Instant?
                let last = await settledPageReply(first: value, pause: { moving in
                    if moving {
                        let since = movingSince ?? clock.now
                        movingSince = since
                        guard clock.now - since < .seconds(motionSeconds) else { return false }
                    }
                    try? await Task.sleep(for: .seconds(pageMotionProbeSeconds))
                    return true
                }, ask: { await evaluate(webSocket: webSocket, javaScript: javaScript) })
                return WebPageEdgeReply(answer: pageEdgeAnswer(last), areas: pageEdgeAreas(last),
                                        motionSeconds: movingSince.map { (clock.now - $0) / .seconds(1) } ?? 0)
            }
            return nil
        }
    }

    static func pageEdgeAnswer(_ reply: String) -> WebPageEdgeAnswer? {
        switch pageEdgeWord(reply) {
        case "moves": return .canMove
        case "inside": return .canMoveInside
        case "aside": return .canMoveAside
        case "outside": return .canMoveOutside
        case "still": return .atEdge
        case "end": return .pageAtEnd
        default: return nil
        }
    }

    /// CDP で端へ飛ばした結果。`.jumped(moved: false)` = **もう端に着いていた**
    enum ScrollJump: Equatable {
        case jumped(moved: Bool)
        case noRoom
        case unavailable
    }

    /// 端送りを CDP で撃ってよいか(純粋)。**木に `webView` ノードが無ければ撃たない**
    /// (devtools ソケットは WebView を一度でも作ればプロセスが続く限り残るので、WebView を保持したまま
    /// 別の画面に居ると裏のページを動かして true を返し、ネイティブのリストが送られない)。
    /// `unavailableFor` は使えないと分かったパッケージ
    static func shouldJumpToEdge(treeHasWebView: Bool, unavailableFor: String?, package: String) -> Bool {
        treeHasWebView && unavailableFor != package
    }

    /// 端送りを撃つ経路(純粋)。nil = CDP を使わない。ブラウザは木の読みと違い a11y が足りていても使う —— 申告は送った後も古いまま残り、
    /// 先頭に着いた後の確かめの払いがページを再読み込みする(状態が消える)。`path` 付き(名指しの枠)はページの中の別の容器かもしれないので使わない。
    /// アプリ内 WebView は、名指しの枠が WebView そのもののときだけ使う(`pathTargetsWholeWebView`)
    static func edgeJumpRoute(package: String, path: FTSwipePath?, webViewFrame: FTRect?,
                              browserDOMEnabled: Bool, appWebViewDOMEnabled: Bool) -> Route? {
        // キーボードを避けて置き直しただけの軌跡は名指しの枠ではない
        let named = path.flatMap { $0.onlyAvoidsKeyboard ? nil : $0 }
        if let socket = browserSocketName(packageID: package) {
            return browserDOMEnabled && named == nil ? .browser(socket: socket) : nil
        }
        guard appWebViewDOMEnabled else { return nil }
        if let named, !pathTargetsWholeWebView(named, webViewFrame: webViewFrame) { return nil }
        return .appWebView
    }

    /// ページへ送る式はホストの軌跡を受け取らない = WebView の外の一覧・ページの中の枠を名指しされた回に撃つと、
    /// 別の物を動かして「端」と答える。枠(`region`)があれば WebView の枠と一致すること、無ければ始点が中にあること
    static func pathTargetsWholeWebView(_ path: FTSwipePath, webViewFrame: FTRect?) -> Bool {
        guard let webViewFrame else { return false }
        if let region = path.region {
            return ScrollRegionMatch.overlap(region, webViewFrame) >= ScrollRegionMatch.minimumOverlap
        }
        return webViewFrame.containsClosed(x: path.fromX, y: path.fromY)
    }

    /// `"<before>|<after>"` を読んで動いたかを返す(純粋)。**読めない形は「動いた」に倒す** ——
    /// 端の確定を早めるのは「動かなかった」と読めたときだけにする(誤って早く切り上げない)
    static func scrollMoved(_ reply: String) -> Bool {
        let parts = reply.split(separator: "|")
        guard parts.count == 2, let before = Double(parts[0]), let after = Double(parts[1]) else {
            return true
        }
        return abs(after - before) > 1
    }

    static func read(serial: String, packageID: String, route: Route,
                     webViewLabel: String?, urlBarValue: String?,
                     adb: (_ args: [String]) throws -> String) async -> WebViewDOM.Payload? {
        await withRankedTabs(serial: serial, packageID: packageID, route: route,
                             webViewLabel: webViewLabel, urlBarValue: urlBarValue,
                             adb: adb) { tabs in
            await readFromTabs(tabs, route: route)
        }
    }

    private static func readFromTabs(_ tabs: [String], route: Route) async -> WebViewDOM.Payload? {
        // **応答したタブを能動タブとみなす**(順序の推測では決めない。rankedTabs の宣言参照)。
        // 背面タブは JS が止まっていて返らないので、締切で切って次の候補へ移る。
        // **試す数を絞る**: 上限が無いと、タブを大量に開いた端末で snapshot が候補数×締切だけ延びる
        // **生死を先に安く見る**(凍ったタブは待っても答えない。livenessTimeout の宣言参照)。
        // 当たったタブにだけ本命の JS を撃つ
        for webSocket in tabs {
            // **生死の事前確認はブラウザだけ**。これは凍った背面タブを安く見切る
            // ための仕掛けで、`livenessTimeout` は「答えないタブ」を諦める締切として 0.4s に
            // 詰めてある。**アプリ内 WebView はページが1枚しかなく飛ばす相手が居ない**うえ、
            // 初回 attach がこの締切に収まらないおそれがある
            if case .browser = route {
                guard await evaluate(webSocket: webSocket, javaScript: livenessJavaScript,
                                     timeout: livenessTimeout) != nil else { continue }
            }
            guard let payload = await readPage(webSocket) else { continue }
            guard let delay = WebViewDOM.rereadDelay(payload) else { return payload }
            try? await Task.sleep(for: .seconds(delay))
            return await readPage(webSocket) ?? payload
        }
        return nil
    }

    private static func readPage(_ webSocket: String) async -> WebViewDOM.Payload? {
        guard let json = await evaluate(webSocket: webSocket, javaScript: WebViewDOM.javaScript),
              let payload = try? WebViewDOM.decode(json), payload.error == nil else { return nil }
        return payload
    }

    private static func getJSON(port: Int) async -> [[String: Any]]? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/json") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
    }

    /// DOM 評価の締切(秒)。実測は前面タブで 33ms。**選んだタブが当たった後**の待ちなので広めでよい
    static let evaluateTimeout: Double = 3

    /// **生きているタブかを見る安い問い合わせの締切(秒)**。
    /// **凍ったタブは待っても絶対に答えない**(実測: 19 タブ中 18 が 3005ms で無応答、
    /// 生きている1つは 11ms)。ここを評価と同じ 3 秒にしていたため、外すたびに 3 秒を捨てて
    /// **snapshot の中央値が 9.5 秒**になっていた(DOM オフは 126ms)。
    /// 生死の判定に大きな JS は要らない。**文字列を返す式にする** —— `evaluate` は文字列の値しか返さず、数値(`1+1`)は生きていても nil になる
    /// (ブラウザの DOM が一度も読まれなかった)
    /// **裏に回ったばかりのタブはまだ答える**ので、描かれていないページは答えない側に入れる(採ると、見えていないページの本文が木に入る)
    static let livenessJavaScript = "document.visibilityState === 'hidden' ? null : 'alive'"
    static let livenessTimeout: Double = 0.4

    /// 試すタブ数の上限。**外した候補1つにつき締切ぶん待つ**ので、上限が無いと
    /// タブを大量に開いた端末で snapshot が候補数 × 3秒だけ延びる
    static let maxTabAttempts = 3

    /// `Runtime.evaluate` を1回だけ撃つ(戻り値は評価結果の文字列)
    internal static func evaluate(webSocket: String, javaScript: String,
                                 timeout: Double = evaluateTimeout) async -> String? {
        let result = await call(webSocket: webSocket, method: "Runtime.evaluate",
                                params: ["expression": javaScript, "returnByValue": true,
                                         "awaitPromise": false],
                                timeout: timeout)
        return ((result?["result"] as? [String: Any])?["value"]) as? String
    }

    /// CDP を1往復。**WebSocket は Foundation 標準**を使う
    /// (依存を足さない。CDP に要るのは送信1件・受信1件だけ)。戻り値は `result` の中身
    internal static func call(webSocket: String, method: String, params: [String: Any],
                             timeout: Double = evaluateTimeout) async -> [String: Any]? {
        guard let url = URL(string: webSocket) else { return nil }
        let task = URLSession.shared.webSocketTask(with: url)
        task.resume()
        defer { task.cancel(with: .goingAway, reason: nil) }
        // **必ず締切を付ける**(実害)。`URLSessionWebSocketTask.receive()` には
        // タイムアウトが無く、**Chrome は背面タブの JS を止める**ので評価の応答が永久に来ないことがある。
        // snapshot は最頻の操作なので、ここで止まると run ごと固まる(実測で 183 秒待っても返らなかった)。
        // ソケットを閉じると受信側が throw で起きるため、番犬は cancel するだけでよい
        let watchdog = Task {
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            task.cancel(with: .goingAway, reason: nil)
        }
        defer { watchdog.cancel() }
        let request: [String: Any] = ["id": 1, "method": method, "params": params]
        guard let body = try? JSONSerialization.data(withJSONObject: request),
              let text = String(data: body, encoding: .utf8),
              (try? await task.send(.string(text))) != nil else { return nil }
        // **id で照合する**: CDP はイベントも流すので、最初の1件が応答とは限らない
        for _ in 0..<20 {
            guard let message = try? await task.receive() else { return nil }
            guard case .string(let reply) = message,
                  let object = (try? JSONSerialization.jsonObject(with: Data(reply.utf8)))
                      as? [String: Any] else { continue }
            guard (object["id"] as? Int) == 1 else { continue }
            return object["result"] as? [String: Any]
        }
        return nil
    }
}
