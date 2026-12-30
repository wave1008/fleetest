// WKWebView の中身を DOM から読む in-app 経路。
//
// **なぜ必要か**: in-app ブリッジは WKWebView の a11y ツリーを見られない(Web コンテンツの AX は
// WebContent プロセスが提供する)。従来はこの画面だけ XCUITest へ委譲していたが、委譲中は
// 1 手 378ms(in-app は 3ms)で約120倍の劣化が乗る。同じプロセスに居る利点を使い、
// evaluateJavaScript 1往復で DOM を読む。
//
// **スレッド契約**: capture は**メインスレッドから呼んではいけない**。
// evaluateJavaScript の完了はメインキューへ配送されるため、メインで待つと確実にデッドロックする。
// HTTP ハンドラは detachNewThread 上で動く(InAppHTTPServer)ので、その文脈から呼ぶこと。
//
// 操作(タップ・入力)は DOM 側で行わない。element.click() や value 直接代入は
// user activation・IME・:active の挙動を壊すため、従来どおり合成タッチを使う
// (ref に AX ノードを紐付けないと InAppBridge.tapByRef が座標タップへ落ちる = それが狙い)。

import UIKit
import WebKit

enum InAppWebViewDOM {

    struct Captured {
        /// DOM から得た要素(ref は未採番。呼び出し側が採番する)
        var elements: [ElementInfo]
        /// elements と同じ並びの画面座標フレーム(tap の座標解決用)
        var frames: [CGRect]
        /// elements と同じ並びの親(この要素を中に含む DOM の要素の添字。無ければ nil = WebView の直下)
        var parents: [Int?]
        /// 取りこぼしの申告(クロスオリジン iframe・上限での打ち切り)。無ければ nil
        var note: String?
        /// JS が上限で走査を打ち切った(mergeWebViewDOM が truncated を立てる)
        var truncated: Bool
        /// 部品が動いている途中に読んだ(`WebViewDOM.rereadDelay`)
        var rereadDelay: Double?
        /// 上に塗る物が乗って `elements` に載せなかった文字(`SnapshotResponse.coveredWebTexts`)
        var covered: [ElementInfo]
        /// ページがスクロールに追いついていない(`WebViewDOM.isBehindScroll`)
        var isBehindScroll: Bool
        /// 固定・貼り付く要素だけがスクロールの前の位置で答えた(`WebViewDOM.Viewport.fixedBehind`)
        var isFixedBehind: Bool
    }

    /// 読めなかった理由。**nil を返して黙らないため**にある ——
    /// 呼び出し側(mergeWebViewDOM)は「中身が無い WebView」と「中身を読めなかった WebView」を
    /// 区別できず、XCUITest ブリッジが無いときは委譲先の XCUITest が居ないので、黙ると Web の要素が
    /// 丸ごと消えた木を「これが全部」として返すことになる(E2E-CMP の WebView シナリオが
    /// 並列負荷で約 39% 落ちていた原因。2026-08-30 に results DB から特定)。
    /// **rawValue は注記として永続化される** —— 一度出したものは変えない。
    enum Unread: String, Error {
        /// ページ読み込み中(`loadHTMLString` の途中を含む)。次の読みで回復しうる
        case loading = "webview-loading"
        /// JS の往復が待ち上限に返らなかった。**メインスレッドが詰まっているときに出る**
        /// (Compose の iOS 描画のように、静止していてもメインを回し続けるホストで起きる)
        case evaluationTimedOut = "webview-eval-timeout"
        /// JS は返ったが使える payload ではない(例外・viewport 無し・readyState != complete)
        case notReadable = "webview-not-readable"
        /// `FT_WEBVIEW_DOM=off` の殺しスイッチ
        case disabled = "webview-dom-off"
    }

    /// メインキューの完了ブロックと呼び出しスレッドの間で結果を渡す箱。
    /// **待ち上限で先に返った後もブロックは書きに来る**ので、素の var では data race になる
    private final class Box {
        private let lock = NSLock()
        private var value: Result<Captured, Unread> = .failure(.notReadable)
        private var answered = false
        /// 答えを書く。待つ側が先に諦めていたら「答え待ち」の印も外す
        func set(_ v: Result<Captured, Unread>, of webView: WKWebView) {
            lock.lock(); defer { lock.unlock() }
            value = v
            answered = true
            objc_setAssociatedObject(webView, &unansweredKey, nil, .OBJC_ASSOCIATION_RETAIN)
        }
        func get() -> Result<Captured, Unread> { lock.lock(); defer { lock.unlock() }; return value }
        /// 諦める。印を付けるのと `set` が外すのを同じ錠の中で行う(後から付けると、もう来ない答えを待つ印が残る)
        func giveUp(on webView: WKWebView) {
            lock.lock(); defer { lock.unlock() }
            guard !answered else { return }
            objc_setAssociatedObject(webView, &unansweredKey, NSNumber(value: true), .OBJC_ASSOCIATION_RETAIN)
        }
    }

    /// 錠は `Box` ごと・関連オブジェクトの読み書きは atomic(RETAIN)。使うのはアドレスだけ
    nonisolated(unsafe) private static var unansweredKey: UInt8 = 0

    /// 待ち上限で諦めた読みの答えがまだ返っていないページか(alert の表示中・固まった JS)。答えが返れば自分で外れるので、
    /// 読み直しは答えが返り始めてから。読めなくてもよい読み(覆われたページの申告)が、毎回待ち上限まで待たないための印
    static func isUnanswered(_ webView: WKWebView) -> Bool {
        objc_getAssociatedObject(webView, &unansweredKey) != nil
    }

    /// JS 1往復の待ち上限。超えたら DOM 経路をあきらめる(呼び出し側は従来どおり
    /// WebView コンテナだけを返し、ホスト側が XCUITest へ委譲する)。
    /// 実測 3〜10ms なので、これに当たるのは JS 無効・重い同期処理・ページ未生成のとき
    private static let evaluationTimeout: DispatchTimeInterval = .milliseconds(1500)

    /// DOM 経路の殺しスイッチ。`FT_WEBVIEW_DOM=off` で従来動作(XCUITest への画面委譲)に戻る。
    /// 効果測定(委譲時との A/B)と、DOM 経路が疑わしいときの切り分けに使う
    private static let disabled =
        (ProcessInfo.processInfo.environment["FT_WEBVIEW_DOM"] ?? "").lowercased() == "off"

    /// 指定 WKWebView の DOM を読み、画面座標の要素列にして返す。
    /// **読めなかったときは理由を返す**(呼び出し側が申告に載せる)。
    static func capture(webView: WKWebView, screen: CGRect) -> Result<Captured, Unread> {
        captureSettled(webView: webView, screen: screen).map { captured in
            guard captured.isFixedBehind else { return captured }
            var left = captured
            left.note = [left.note, WebViewDOM.fixedBehindNote].compactMap { $0 }.joined(separator: "; ")
            return left
        }
    }

    private static func captureSettled(webView: WKWebView, screen: CGRect) -> Result<Captured, Unread> {
        var first = captureOnce(webView: webView, screen: screen)
        // スクロールの直後は、ページがまだ前の位置で答える。上限 = 60fps の約12枚(追いつかなくても読めた物を使う)
        for _ in 0..<12 {
            guard case .success(let captured) = first, captured.isBehindScroll else { break }
            Thread.sleep(forTimeInterval: 1.0 / 60)
            let again = captureOnce(webView: webView, screen: screen)
            guard case .success = again else { break }
            first = again
        }
        // ページがまだ前の位置に居る間は送らない: 「今と同じ位置」はページの知っている位置なので、いま送った分を巻き戻す
        if case .success(let captured) = first, captured.isFixedBehind, !captured.isBehindScroll {
            let before = DispatchQueue.main.sync { webView.scrollView.contentOffset }
            Thread.sleep(forTimeInterval: 1.0 / 60)
            DispatchQueue.main.sync {
                let scroller = webView.scrollView
                guard !scroller.isTracking, !scroller.isDragging, !scroller.isDecelerating else { return }
                // ページやアプリのなめらかな送りの途中で送ると、そこで止めてしまう
                guard scroller.contentOffset == before else { return }
                if #available(iOS 17.4, *), scroller.isScrollAnimating { return }
                webView.evaluateJavaScript(WebViewDOM.replaceFixedJavaScript, in: nil, in: WKContentWorld.defaultClient)
            }
            // 1枚で直る(実測)。上限 = 60fps の3枚(直らない形のページで毎回待たない)
            for _ in 0..<3 {
                Thread.sleep(forTimeInterval: 1.0 / 60)
                let again = captureOnce(webView: webView, screen: screen)
                guard case .success(let now) = again else { break }
                if now.isBehindScroll { continue }
                first = again
                if !now.isFixedBehind { break }
            }
        }
        guard case .success(let captured) = first, let delay = captured.rereadDelay else { return first }
        Thread.sleep(forTimeInterval: delay)
        let second = captureOnce(webView: webView, screen: screen)
        if case .success = second { return second }
        return first
    }

    /// 欄を押す直前: 押す点(画面の座標)の要素と今の焦点をページに覚えさせる。false = 押す点に要素が無い(焦点は確かめない)/ nil = 答えが返らない
    static func markFocusTarget(webView: WKWebView, at point: CGPoint) -> Bool? {
        guard !disabled else { return false }
        return evaluate(webView) {
            let inWindow = webView.window?.convert(point, from: nil as UIWindow?) ?? point
            let local = webView.convert(inWindow, from: nil), scroller = webView.scrollView
            return WebViewDOM.markFocusTargetJavaScript(
                x: Double(local.x), y: Double(local.y), zoomScale: Double(scroller.zoomScale),
                contentOffsetX: Double(scroller.contentOffset.x), contentOffsetY: Double(scroller.contentOffset.y))
        }.map { $0 == "marked" }
    }

    /// 押した欄へページの焦点が移ったか。答えが無い・ページが変わったは nil。`deadline` を過ぎて待たない
    static func focusMoved(webView: WKWebView, by deadline: Date) -> Bool? {
        switch evaluate(webView, by: min(.now() + evaluationTimeout, .now() + max(0.1, deadline.timeIntervalSinceNow)), { WebViewDOM.focusMovedJavaScript }) {
        case "moved": return true
        case "elsewhere": return false
        default: return nil
        }
    }

    /// ページのどこかに焦点があるか。答えが無い・読めない WebView は nil
    static func hasFocus(webView: WKWebView, by deadline: Date) -> Bool? {
        guard !disabled else { return nil }
        switch evaluate(webView, by: min(.now() + evaluationTimeout, .now() + max(0.1, deadline.timeIntervalSinceNow)), { WebViewDOM.focusPresenceJavaScript }) {
        case "some": return true
        case "none": return false
        default: return nil
        }
    }

    /// 次に挿入してよい長さ(`WebViewDOM.typingRoomJavaScript`)。答えが無い・読めない WebView は 0 = 残り全部。main から呼ばない
    static func typingRoom(webView: WKWebView, starts: Bool) -> Int {
        guard !disabled else { return 0 }
        return awaitAnswer { answer in
            webView.callAsyncJavaScript(WebViewDOM.typingRoomJavaScript, arguments: ["starts": starts], in: nil, in: .defaultClient,
                                        completionHandler: answer)
        }.flatMap(Int.init) ?? 0
    }

    /// 続きの入力で WebKit がページを先頭へ動かしうるか = 送ってあるページで、焦点が欄から欄へ移った。最後の1片を入れる前に呼ぶ。
    /// 焦点が移り終えた後の挿入で次の欄へ進むと、WebKit がページを先頭へ動かす(人の打鍵と XCUITest では動かない。間の JS の有無・
    /// 待ちの長さによらず、焦点が移る前に続けて入れたときだけ起きない = iOS 27.3 で実測)
    static func mayJumpToTop(webView: WKWebView, from before: CGPoint) -> Bool {
        guard !disabled else { return false }
        let top = DispatchQueue.main.sync { -webView.scrollView.adjustedContentInset.top }
        return WebViewDOM.jumpedToTop(from: before.y, to: top, top: top) && evaluate(webView, { WebViewDOM.typedAcrossFieldsJavaScript }) == "yes"
    }

    /// `mayJumpToTop` の入力の後、ページが先頭へ動いて焦点の欄が見えなくなっていれば、入れる前の位置へ戻す。
    /// 先頭でない位置はページが自分で送った先(結果・エラーの見出し)なので触らない
    static func keepTypedFieldOnScreen(webView: WKWebView, from before: CGPoint) {
        let jumped = DispatchQueue.main.sync {
            let scroller = webView.scrollView
            return WebViewDOM.jumpedToTop(from: before.y, to: scroller.contentOffset.y, top: -scroller.adjustedContentInset.top)
        }
        guard !disabled, jumped, evaluate(webView, { WebViewDOM.focusedFieldShownJavaScript }) == "hidden" else { return }
        DispatchQueue.main.sync { webView.scrollView.setContentOffset(before, animated: false) }
        // ページが新しい位置を知るまで(次の読みが前の位置で答えない)。上限 = 60fps の約12枚
        for _ in 0..<12 where evaluate(webView, { WebViewDOM.focusedFieldShownJavaScript }) == "hidden" { Thread.sleep(forTimeInterval: 1.0 / 60) }
    }

    /// 焦点が打った欄か、その続きの欄に残っているか。答えが無いとき(ページが替わった・塞がっている)は false
    static func isFocusOnLastTypedField(webView: WKWebView) -> Bool {
        !disabled && evaluate(webView, { WebViewDOM.focusOnLastTypedFieldJavaScript }) == "yes"
    }

    /// 焦点の欄のカーソルを末尾へ寄せる。寄せ終わるまで待つ(挿入より後に届くと、続きの文字の位置まで動かす)
    static func moveCursorToEnd(webView: WKWebView) {
        if !disabled { _ = evaluate(webView, { WebViewDOM.moveCursorToEndJavaScript }) }
    }

    /// 分かれた欄へ入れた文字の一部をページが捨てたか(`WebViewDOM.droppedText`)。答えが無いときは false
    static func droppedText(webView: WKWebView, typed: String) -> Bool {
        guard !disabled, let fields = evaluate(webView, { WebViewDOM.typedFieldsJavaScript }) else { return false }
        return WebViewDOM.droppedText(typed: typed, heldIn: fields)
    }

    /// 改行キーの耳を外す。答えは待たない(ページは頼んだ順に処理する)
    static func stopWatchingReturn(webView: WKWebView) {
        DispatchQueue.main.async {
            webView.evaluateJavaScript(WebViewDOM.stopWatchingReturnJavaScript, in: nil, in: .defaultClient, completionHandler: nil)
        }
    }

    /// 改行キーの扱いを見る耳を付けられたか
    static func watchReturn(webView: WKWebView) -> Bool {
        !disabled && evaluate(webView, { WebViewDOM.watchReturnJavaScript }) == "watching"
    }

    /// 改行キーの後の答え(`WebViewDOM.returnOutcomeJavaScript`)。nil = 答えが返らない(alert の表示中など)
    static func returnOutcome(webView: WKWebView, by deadline: Date) -> String? {
        evaluate(webView, by: min(.now() + evaluationTimeout, .now() + max(0.1, deadline.timeIntervalSinceNow)), { WebViewDOM.returnOutcomeJavaScript })
    }

    /// 1往復で文字列を受け取る(スレッド契約は capture と同じ)
    private static func evaluate(_ webView: WKWebView, by limit: DispatchTime? = nil, _ script: @escaping () -> String) -> String? {
        awaitAnswer(by: limit) { answer in
            webView.evaluateJavaScript(script(), in: nil, in: WKContentWorld.defaultClient, completionHandler: answer)
        }
    }

    private static func awaitAnswer(by limit: DispatchTime? = nil,
                                    _ ask: @escaping @MainActor (@escaping (Result<Any, Error>) -> Void) -> Void) -> String? {
        precondition(!Thread.isMainThread, "must not be called on main (deadlocks waiting for evaluateJavaScript)")
        let semaphore = DispatchSemaphore(value: 0), box = AnswerBox()
        DispatchQueue.main.async {
            ask { result in
                if case .success(let value) = result { box.set(value as? String) }
                semaphore.signal()
            }
        }
        guard semaphore.wait(timeout: limit ?? .now() + evaluationTimeout) == .success else { return nil }
        return box.get()
    }

    /// `Box` と同じ理由(待ち上限の後にもブロックが書きに来る)
    private final class AnswerBox {
        private let lock = NSLock()
        private var value: String?
        func set(_ v: String?) { lock.lock(); value = v; lock.unlock() }
        func get() -> String? { lock.lock(); defer { lock.unlock() }; return value }
    }

    private static func captureOnce(webView: WKWebView, screen: CGRect) -> Result<Captured, Unread> {
        precondition(!Thread.isMainThread,
                     "capture must not be called on main (deadlocks waiting for evaluateJavaScript)")
        guard !disabled else { return .failure(.disabled) }

        let semaphore = DispatchSemaphore(value: 0)
        let box = Box()

        DispatchQueue.main.async {
            // 読み込み中は評価しない。`loadHTMLString` の途中は URL が about:blank・DOM が空のまま
            // readyState だけ complete を返すため、ここで弾かないと「中身ゼロの WebView」を
            // 読めたことにしてしまう(ホストは委譲もリトライもしなくなる。2026-07-29 実測)
            guard !webView.isLoading else {
                box.set(.failure(.loading), of: webView)
                semaphore.signal()
                return
            }
            // 隔離ワールド(defaultClient)で評価する: ページ側の CSP・スクリプトと衝突させない
            webView.evaluateJavaScript(WebViewDOM.javaScript,
                                       in: nil,
                                       in: WKContentWorld.defaultClient) { result in
                defer { semaphore.signal() }
                guard case .success(let value) = result, let json = value as? String,
                      let payload = try? WebViewDOM.decode(json), payload.error == nil,
                      let viewport = payload.viewport,
                      // **読み込み中の about:blank でも readyState は complete を返す**(実測)。
                      // ネイティブ側の isLoading と両方見ないと空の DOM を「読めた」と誤判定する
                      payload.readyState == "complete"
                else {
                    box.set(.failure(.notReadable), of: webView)
                    return
                }
                box.set(.success(build(payload: payload, viewport: viewport,
                                       webView: webView, screen: screen)), of: webView)
            }
        }

        guard semaphore.wait(timeout: .now() + evaluationTimeout) == .success else {
            box.giveUp(on: webView)
            return .failure(.evaluationTimedOut)
        }
        return box.get()
    }

    /// **メインで呼ぶこと**(UIView.convert を使う)。evaluateJavaScript の完了ブロック内から呼ばれる。
    private static func build(payload: WebViewDOM.Payload, viewport: WebViewDOM.Viewport,
                              webView: WKWebView, screen: CGRect) -> Captured {
        var elements: [ElementInfo] = []
        var frames: [CGRect] = []
        var sources: [Int] = []
        let scrollView = webView.scrollView
        let origin = WebViewDOM.contentOrigin(viewport: viewport, zoomScale: Double(scrollView.zoomScale),
                                              contentOffsetX: Double(scrollView.contentOffset.x),
                                              contentOffsetY: Double(scrollView.contentOffset.y))

        let nodes = payload.nodes ?? []
        for (source, node) in nodes.enumerated() {
            let area = node.role == "scroller"
            guard let type = area ? "Other" : WebViewDOM.typeName(role: node.role) else { continue }
            let local = WebViewDOM.localRect(node, viewport: viewport)
            // ローカル → 画面。convert は親階層の transform も含めて正しく写す
            func onScreen(_ box: FTRect) -> CGRect {
                InAppSnapshot.screenRect(CGRect(x: box.x + origin.x, y: box.y + origin.y, width: box.width, height: box.height),
                                         in: webView)
            }
            let frame = onScreen(local)
            let whole = node.whole.map {
                onScreen(WebViewDOM.localRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height, viewport: viewport))
            }
            // 画面外は a11y 経路と同じく落とす(落とさないと scrollTo が「スクロール前に見つかる」)
            guard frame.width >= 2, frame.height >= 2 else { continue }
            guard screen.isEmpty || frame.intersects(screen) else { continue }

            let label = (node.label?.isEmpty ?? true) ? nil : node.label
            elements.append(ElementInfo(
                ref: 0,   // 採番は呼び出し側(全体の並びが決まってから)
                type: type,
                // **DOM の id を `#id` として出す**。「WebView 内は #id を使わない」という
                // 旧契約は 2026-08-14 に撤回済みで、共有側(WebViewDOMSnapshot.Node.identifier)は
                // 既に供給していた。ここだけ nil のままだと**同じページで経路によってセレクタが
                // 変わる**(iOS in-app だけ #id が解決できない)
                identifier: (node.identifier?.isEmpty ?? true) ? nil : node.identifier,
                label: label,
                value: (node.value?.isEmpty ?? true) ? nil : node.value,
                placeholder: (node.placeholder?.isEmpty ?? true) ? nil : node.placeholder,
                enabled: node.enabled ?? true,
                frame: FTRect(x: frame.origin.x, y: frame.origin.y,
                              width: frame.width, height: frame.height),
                depth: 0,
                checked: node.checked,   // オフも送る(省くと、オフのトグルボタンが状態の無いボタンと区別できない)
                web: true,
                untrimmedFrame: whole.map { FTRect(x: $0.origin.x, y: $0.origin.y, width: $0.width, height: $0.height) },
                sentencePart: node.part))
            if area { elements[elements.count - 1].declareScroll(node.scroll ?? []) }
            frames.append(frame)
            sources.append(source)
        }

        let covered = (payload.covered ?? []).map { text -> ElementInfo in
            let local = WebViewDOM.localRect(x: text.x, y: text.y, width: text.width, height: text.height, viewport: viewport)
            let frame = InAppSnapshot.screenRect(CGRect(x: local.x + origin.x, y: local.y + origin.y,
                                                        width: local.width, height: local.height), in: webView)
            return ElementInfo(ref: 0, type: "staticText", identifier: nil, label: text.label, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: frame.origin.x, y: frame.origin.y, width: frame.width, height: frame.height),
                               depth: 0, web: true)
        }

        // 黙って要素ゼロにしない(読めない領域があることを記録へ残す)。文は3経路で共有
        let placed = WebViewDOM.nesting(nodes, kept: sources)
        let at = Dictionary(uniqueKeysWithValues: sources.enumerated().map { ($1, $0) })
        return Captured(elements: placed.map { elements[at[$0.node]!] }, frames: placed.map { frames[at[$0.node]!] },
                        parents: placed.map(\.parent),
                        note: WebViewDOM.payloadNote(payload),
                        truncated: payload.truncated == true,
                        rereadDelay: WebViewDOM.rereadDelay(payload),
                        covered: covered,
                        isBehindScroll: WebViewDOM.isBehindScroll(
                            origin: origin, insetX: Double(scrollView.adjustedContentInset.left),
                            insetY: Double(scrollView.adjustedContentInset.top)),
                        isFixedBehind: viewport.fixedBehind == true)
    }
}
