// ブラウザの DOM を木へ差し込む判定(Android/iOS 共通)。
//
// **`WebViewDOMSnapshot.swift` へ置かない**: あちらは `BridgeSourceSet` の inApp ブリッジ入力に
// 入っているので、ホスト側だけで使う関数を足すと **dylib に不要なコードが入り、
// `BridgeContractTests` の指紋が鳴って版を上げるか問い直される**。
// 共有したいのは JS と Payload の形だけで、木の組み立てはホスト専用。
//
// 呼び手は `FTAndroid.AndroidWebViewDOM`(Chrome)と
// `FTBridgeClient.SafariWebInspector`(Safari)。**片方だけ変えない** ——
// 差し込み規則が OS で割れると、同じページで木の形が変わる。

import Foundation

public extension WebViewDOM {

    // MARK: - 木への差し込み(Android/iOS 共通。判定は1箇所に寄せる。CLAUDE.md「判定は MCP と DSL で共有する」と同じ規律)
    
    /// DOM のノードを**画面座標の要素**へ写す(純粋)。
    ///
    /// JS は CSS px・visual viewport 相対で返す。**density だけが OS で違う**:
    /// Android は `CSS px × density = 物理 px`(a11y の bounds が物理 px のため)。
    /// iOS の a11y frame は既に pt なので `density: 1` で呼ぶ(専用の別関数は作らない)。
    /// 文の全体・ボタン・リンクの中の部品(`Node.host`)は、その子として1段深くする。
    /// `scrollAreas` = ページの内側の送れる枠も載せ、その中の要素を1段深くする(a11y が充実している回の木と同じ形)
    static func elements(payload: Payload, webViewFrame: FTRect,
                                density: Double, startingRef: Int, scrollAreas: Bool) -> [ElementInfo] {
        guard let nodes = payload.nodes, let viewport = payload.viewport else { return [] }
        var drawn: [Drawn] = []
        // 出てきた順の枠の見えている部分。中身は枠で切る(a11y の木と同じ。切らないと枠の上へ流れた行が枠の外の座標で残る)
        var clips: [FTRect] = []
        for (index, node) in nodes.enumerated() {
            let area = scrollAreas && node.role == "scroller"
            guard let type = area ? "other" : typeName(role: node.role) else { continue }
            let local = localRect(node, viewport: viewport)
            var frame = FTRect(x: webViewFrame.x + local.x * density,
                               y: webViewFrame.y + local.y * density,
                               width: local.width * density,
                               height: local.height * density)
            if scrollAreas {
                if let within = node.within, clips.indices.contains(within) {
                    let clip = clips[within]
                    guard let shown = ScrollGeometry.intersection(frame, clip) else {
                        if area { clips.append(FTRect(x: clip.x, y: clip.y, width: 0, height: 0)) }
                        continue
                    }
                    frame = shown
                }
                if area { clips.append(frame) }
            }
            // 高さ・幅が 0 の要素は a11y 側の規約に合わせて落とす(SnapshotBuilder と同じ扱い)
            guard frame.width >= 1, frame.height >= 1 else { continue }
            drawn.append(Drawn(node: node, index: index, type: type, frame: frame, area: area ? clips.count - 1 : nil))
        }
        let hostDepths = BridgeAPI.keptDepths(keptParents: BridgeAPI.keptParents(parents: nodes.map(\.host), order: drawn.map(\.index)))
        for (at, depth) in hostDepths.enumerated() { drawn[at].hostDepth = depth }
        let placed = scrollAreas ? nested(drawn) : drawn.map { ($0, $0.hostDepth) }
        var out: [ElementInfo] = []
        var ref = startingRef
        for (item, depth) in placed {
            let node = item.node
            // **web: true を立てる**。読み手が「#id が効かない画面」だと判断する材料で、
            // ここを落とすと OS で扱いが割れる
            // 空文字は nil に畳む(in-app の InAppWebViewDOM.build と同じ。入力欄の label はほぼ常に "")
            out.append(ElementInfo(ref: ref, type: item.type, identifier: nilIfEmpty(node.identifier),
                                   label: nilIfEmpty(node.label), value: nilIfEmpty(node.value),
                                   placeholder: nilIfEmpty(node.placeholder),
                                   enabled: node.enabled ?? true, frame: item.frame, depth: 1 + depth,
                                   checked: node.checked, web: true))
            if item.area != nil { out[out.count - 1].declareScroll(node.scroll ?? []) }
            ref += 1
        }
        return out
    }
    
    /// 載せる1件。`area` = 送れる枠なら、枠の中での番号(`Node.within` と同じ数え方)
    private struct Drawn {
        let node: Node
        let index: Int
        var hostDepth = 0
        let type: String
        let frame: FTRect
        let area: Int?
    }

    /// 属する枠の直後にその中身を文書の順で並べ、深さを付ける。文書の順のままだと、枠の中に書かれていて枠に属さない要素
    /// (position: fixed 等)の後ろの中身が、その要素の子に読まれる。枠に属さない要素は抜けた枠の中身の直後に来る
    private static func nested(_ drawn: [Drawn]) -> [(Drawn, Int)] {
        let shown = Set(drawn.compactMap(\.area))
        // 載らなかった枠の中身は枠の外として扱う(落とさない)
        var inside: [Int: [Drawn]] = [:]
        for item in drawn { inside[item.node.within.flatMap { shown.contains($0) ? $0 : nil } ?? -1, default: []].append(item) }
        var out: [(Drawn, Int)] = []
        func place(_ area: Int, depth: Int) {
            for item in inside[area] ?? [] {
                out.append((item, depth + item.hostDepth))
                if let own = item.area { place(own, depth: depth + item.hostDepth + 1) }
            }
        }
        place(-1, depth: 0)
        return out
    }

    private static func nilIfEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    /// **差し込みに使える payload か**(純粋)。読み込み中は JS が `nodes: []` を返す
    /// (`about:blank` でも readyState は complete)ので、使えない payload で a11y の WebView 部分木を
    /// 落とすと木から本文が消える。in-app(InAppWebViewDOM)の `readyState == "complete"` の門と揃える。
    /// 偽のときは**置き換えず a11y のまま**にする(Android / Safari の呼び手がこの1箇所を通る)
    static func isUsable(_ payload: Payload) -> Bool {
        payload.error == nil && payload.readyState == "complete"
            && (payload.nodes ?? []).contains { $0.role != "scroller" }   // 枠だけのページは中身を読めていない
    }

    /// 木に `webView` 型の要素が2つ以上あるか(純粋)。Android の自作アプリ経路は最初に応答した
    /// ページを最大面積の WebView ノードへ写すので、複数あると別の WebView の矩形へ写りうる
    static func hasMultipleWebViews(in elements: [ElementInfo]) -> Bool {
        elements.filter { $0.type.lowercased() == "webview" }.count >= 2
    }

    /// 差し込んだ回の取りこぼしの申告を木へ載せる(純粋)。note は既存があれば `; ` でつなぐ。
    /// 打ち切りは取りこぼした数が分からないので `truncatedCount` を 1 増やす
    /// (0 のままだと「切り詰めた木では不在を結論しない」`SnapshotTruncation` が働かない)
    static func disclosing(_ payload: Payload, note: String?,
                           truncatedCount: Int) -> (note: String?, truncatedCount: Int) {
        let added = payloadNote(payload)
        let merged = [note, added].compactMap { $0 }.joined(separator: "; ")
        return (merged.isEmpty ? nil : merged,
                payload.truncated == true ? truncatedCount + 1 : truncatedCount)
    }

    /// 木の中の WebView ノード本体(DOM を差し込む先・スコープ算出の起点)。**最大のものを選ぶ**
    /// —— 入れ子の WebView はブリッジ側で既に落としているが、複数並ぶ画面では
    /// 面積の大きいほうが本体である公算が高い
    static func webViewElement(in elements: [ElementInfo]) -> ElementInfo? {
        elements.filter { $0.type.lowercased() == "webview" }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
    
    /// `webViewElement(in:)` の frame だけを要る呼び出し向け
    static func webViewFrame(in elements: [ElementInfo]) -> FTRect? {
        webViewElement(in: elements)?.frame
    }
    
    /// DOM で読む対象のブラウザ(**この集合の外は自作アプリ扱い = a11y のまま**)。
    /// 口の実装は OS ごとに別だが、**「ブラウザかどうか」の判定は1箇所**に置く
    /// —— 割れると「Safari では DOM・注記は a11y 前提」のような食い違いが出る
    public static let knownBrowserIDs: Set<String> = ["com.apple.mobilesafari", "com.android.chrome"]

    /// **ブラウザの a11y が足りているか**(純粋)。足りていれば DOM は読まない。
    ///
    /// **既定は a11y**(ユーザー決定)。実測で、窓を過ぎた実ページでは
    /// a11y と DOM の**ラベル集合が完全に一致**し(Wikipedia 34 / 気象庁 61 / tenki.jp 75、
    /// いずれも差 0)、a11y は 6〜20 倍速い(126ms 対 1430ms)。
    /// 「ページごとに a11y の充実度が変わる」ように見えても、実際に変わっているのは
    /// **サービス接続から木が出来るまでの数秒の窓**だけ(常時 DOM にする理由にはならない)。
    ///
    /// 足りないと見なすのは2つだけ: **`webView` ノードが無い** / **その内側にラベルが1つも無い**。
    /// どちらも「本文がまだ来ていない」形で、`missingPageContentNote` が言うのと同じ状態
    static func browserA11yLooksSufficient(elements: [ElementInfo]) -> Bool {
        guard let webView = webViewElement(in: elements) else { return false }
        return LocatorResolver.descendants(of: webView, in: elements)
            .contains { !($0.label ?? "").isEmpty }
    }

    /// **`webView` ノードが無いブラウザ画面の、web コンテンツ領域**(純粋)。
    ///
    /// **これが無いと DOM 経路は「最も要る場面」で発動しない**(監査で実測):
    /// Chrome は本文を1要素も公開しない画面で **`webView` ノードごと出さない**ことがあり、
    /// `webViewElement(in:)` が nil になって差し込みを諦めていた。同時刻に CDP からは
    /// 9ms で 34 ノード取れていたので、取りこぼしはこちら側の門の掛け方だった。
    ///
    /// 求め方は**上下のブラウザ chrome に挟まれた帯**。chrome は `identifier` を持ち
    /// 画面の上端/下端に貼り付くので、
    /// **上端側の chrome の最下端**から**下端側の chrome の最上端**までを内容領域とする
    /// (実測の Chrome: `toolbar_container` の底 213 に対し `webView` ノードは y=210)。
    /// **`identifier` を持たない要素は見ない** —— それは web の中身の可能性があり、
    /// 中身を chrome と数えると領域が潰れる。
    /// 手掛かりが1つも無ければ nil(**画面全体で代用しない** —— 原点が chrome のぶんずれ、
    /// タップが全部上へ外れる)
    static func browserContentFrame(in elements: [ElementInfo], screen: FTRect) -> FTRect? {
        guard screen.height > 0 else { return nil }
        // Chrome の案内の帯(翻訳等。id は message_…)はページに重なって出るので数えない。数えると中身の座標が 160〜216px ずれ、
        // 押す場所が外れた(Pixel 4a)
        let chrome = elements.filter { !($0.identifier ?? "").isEmpty && !($0.identifier ?? "").hasPrefix("message_") }
        let topBand = screen.y + screen.height * 0.3
        let bottomBand = screen.y + screen.height * 0.9
        // 上端側 = 上から 30% の内側に収まる chrome。その最下端が内容の上端
        let top = chrome.filter { $0.frame.y + $0.frame.height <= topBand }
            .map { $0.frame.y + $0.frame.height }.max()
        // 下端側 = 下から 10% に入る chrome。その最上端が内容の下端
        let bottom = chrome.filter { $0.frame.y >= bottomBand }.map(\.frame.y).min()
        guard top != nil || bottom != nil else { return nil }
        let y = top ?? screen.y
        let maxY = bottom ?? (screen.y + screen.height)
        guard maxY - y >= 1 else { return nil }
        return FTRect(x: screen.x, y: y, width: screen.width, height: maxY - y)
    }

    /// `webView` ノードの無い Chrome の木で、ページが前面に見えているか。false なら差し込まない ——
    /// `<select>` の一覧・日付・メニューは別の窓で、前面の間は本体の窓の部品が1つも載らない(送ってツールバーが隠れても進捗バーの
    /// 入れ物は残る)。アドレス欄の候補は本体の窓のままページを覆う。どちらもページは裏で生きたまま答えるので、差し込むと隠れた文字に
    /// `exist` が通り、端送りが裏のページを動かす(Pixel 4a で確認)。Safari の木には当てない(id が違う)
    public static func chromeShowsThePage(in elements: [ElementInfo]) -> Bool {
        let ids = Set(elements.compactMap(\.identifier))
        return !ids.isDisjoint(with: ["control_container", "toolbar_container", "toolbar_progress_bar_container"])
            && !ids.contains("omnibox_suggestions_container")
    }

    /// `browserContentFrame` の上端を、頁が答えた見えている高さ `contentHeight`(px)と突き合わせて選び直した領域。
    /// Chrome は送るとツールバーを隠すが、進捗バーの入れ物(高さ 6px)は元の位置のまま木に残る = 隠れた回もツールバーの下を上端と読み、
    /// 中身が実際より 160px 下の座標になって別のボタンを押した(Pixel 4a・下端に固定された帯)。
    /// 上端の候補(`frame` の上端・画面の安全領域の上端)のうち、高さを足すと下端の候補(下端側の chrome の上端・画面の下端)に合う方を採る。
    /// どちらも合わないとき(ツールバーが動いている途中・キーボード)は、`frame` の上端からでは画面に収まらない回だけ安全領域の上端にする
    static func alignedContentFrame(_ frame: FTRect, contentHeight: Double, safeAreaTop: Double, in elements: [ElementInfo],
                                    screen: FTRect, density: Double) -> FTRect {
        guard contentHeight > 0, abs(safeAreaTop - frame.y) > contentFrameToleranceDp * density else { return frame }
        let screenBottom = screen.y + screen.height
        let bottoms = elements.filter { !($0.identifier ?? "").isEmpty && $0.frame.y >= screen.y + screen.height * 0.9 }.map(\.frame.y)
            + [screenBottom]
        func fits(_ top: Double) -> Bool { bottoms.contains { abs(top + contentHeight - $0) <= contentFrameToleranceDp * density } }
        let overflows = frame.y + contentHeight > screenBottom + contentFrameToleranceDp * density
        guard !fits(frame.y), fits(safeAreaTop) || overflows else { return frame }
        return FTRect(x: frame.x, y: safeAreaTop, width: frame.width, height: min(contentHeight, screenBottom - safeAreaTop))
    }

    /// 上端・下端の突き合わせの許容(dp)。ツールバーの罫線・進捗バーの入れ物の分のずれを吸う
    /// (実測: Pixel 4a 6px・Pixel 3a 6px = どちらも密度 2.75 で約 2.2dp。ツールバーの高さ 56dp より十分小さい)
    static let contentFrameToleranceDp = 4.0

    /// **ブラウザでは DOM が web コンテンツ領域の唯一の正**。WebView ノードの内側にある a11y 要素を
    /// 落としてから DOM のノードを足す(素朴に append すると同じ本文が二重に並ぶ)。
    /// ノード自身とブラウザ chrome(URL バー等 = WebView の外)は残す。
    /// 子孫の判定は `LocatorResolver.descendants` と同じ pre-order + depth 規約をそのまま使う
    /// (ここに2つ目の子孫判定を書かない = 3ブリッジの組み立て規約から外れさせない)
    static func droppingWebViewSubtree(_ elements: [ElementInfo],
                                              webView: ElementInfo) -> [ElementInfo] {
        let inner = Set(LocatorResolver.descendants(of: webView, in: elements).map(\.ref))
        guard !inner.isEmpty else { return elements }
        return elements.filter { !inner.contains($0.ref) }
    }

    /// ページ自身の要素。`existing` = 木にあった WebView ノード(申告を DOM の事実で置き換える。Chrome の a11y の申告は送った後も
    /// 「上へは動かせない」のまま古い)。無ければ `frame` に作る(a11y が本文をノードごと出さない回)。DOM が向きを答えなければ申告はそのまま
    static func pageElement(payload: Payload, existing: ElementInfo?, frame: FTRect, ref: Int) -> ElementInfo {
        var page = existing ?? ElementInfo(ref: ref, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil,
                                               enabled: true, frame: frame, depth: 1)
        if let scroll = payload.pageScroll { page.declareScroll(scroll) }
        return page
    }

    /// Chrome の案内の帯(翻訳等)が出ている木で、帯と重なる DOM の要素(`web`)に帯より奥の塗り順を付ける。付けないと塗り順の無い要素は
    /// 木の並び(後 = 手前)で比べられ、帯の下のボタンを「覆われていない」と読んで帯を押す(Pixel 4a の木の形)。
    /// 重なる要素だけに同じ値を付ける: 全部に文書順の値を付けると、DOM どうしの重なりまで本物の塗り順と読まれ、見た目の箱に透明な
    /// input を重ねたチェックボックスのタップを断る。帯を包む入れ物(`message_container`)は帯より大きい透明の箱なので手前にしない。
    /// 塗り順の欠けた帯なら何もしない
    static func placingBelowMessageBanner(_ elements: [ElementInfo], web: Set<Int>) -> [ElementInfo] {
        guard let banner = elements.first(where: { $0.identifier == "message_banner" && !web.contains($0.ref) }) else { return elements }
        let parts = [banner] + LocatorResolver.descendants(of: banner, in: elements).filter { !web.contains($0.ref) }
        guard let front = parts.compactMap(\.z).min(), parts.allSatisfy({ $0.z != nil }) else { return elements }
        return elements.map { element in
            var copy = element
            if web.contains(element.ref) {
                if element.z == nil, ScrollGeometry.intersection(element.frame, banner.frame) != nil { copy.z = front }
            } else if let z = element.z, z >= front { copy.z = z + 1 }
            return copy
        }
    }

    /// DOM の要素を **WebView ノードの直後に、その depth の下へ**(`elements` の depth = 1 が直下)差し込む(純粋)。
    /// 子孫は pre-order + depth で決まる(`LocatorResolver.descendants`)ので、末尾へ足すと
    /// `.webView >> …` のスコープに DOM の中身が1件も入らない。in-app(InAppBridge.mergeWebViewDOM)も
    /// 同じ形で差し込む = **片方だけ変えない**。WebView ノードが無い(ブラウザの内容領域だけ推定した)
    /// ときは末尾へ depth 1 のまま足す(子孫にする親が居ない)
    static func insertingDOM(_ added: [ElementInfo], after webView: ElementInfo?,
                             into elements: [ElementInfo]) -> [ElementInfo] {
        guard let webView, let at = elements.firstIndex(where: { $0.ref == webView.ref }) else {
            return elements + added
        }
        let nested = added.map { element -> ElementInfo in
            var copy = element
            copy.depth = webView.depth + element.depth
            copy.keptDepth = webView.keptDepth.map { $0 + element.depth }
            return copy
        }
        var out = elements
        out.insert(contentsOf: nested, at: out.index(after: at))
        return out
    }
}

private extension ElementInfo {
    /// DOM が答えた「まだ送れる向き」を、Android のブリッジの申告(`scrollActions`・`scrollAxis`)と同じ形で載せる
    mutating func declareScroll(_ directions: [String]) {
        scrollable = !directions.isEmpty
        guard !directions.isEmpty else { scrollActions = nil; scrollAxis = nil; return }
        var actions: [String] = []
        if directions.contains("up") || directions.contains("left") { actions.append("backward") }
        if directions.contains("down") || directions.contains("right") { actions.append("forward") }
        scrollActions = actions + directions
        let vertical = directions.contains { $0 == "up" || $0 == "down" }, horizontal = directions.contains { $0 == "left" || $0 == "right" }
        scrollAxis = vertical == horizontal ? nil : vertical ? "vertical" : "horizontal"
    }
}
