// E2EZ のページを macOS の WKWebView に表示し、①本番の読み取り JS(Sources/FTCore/WebViewDOMSnapshot.swift)②axe-core
// ③メニューの動きを確かめる。scripts/probe-dom.sh から起こす。引数: <ベース URL> <画像の置き場> <axe.min.js> <iframe のベース URL>
// 窓は画面に出さない。エンジンは WebKit だけ = Android の Chromium の違いは分からない
import AppKit
import WebKit


/// 今のツールの既知の食い違い(docs/ui-contract.md「読み取りの既知の食い違い」)。直ったら赤になるので、表から外す
let known = Set(["覆われていない背面", "設定なし: 誤って隠したボタンが載る"] + stacked.map { "設定なし: 欄を隣の文字から指せる \($0.0)" })
/// 設定していない版で、横に並ぶ文字 / 文字の下に広い欄がある形
let sideBySide = ["1名", "警告を出す", "確認を出す", "新しい窓で開く", "空室を読む", "遅い空室を読む", "失敗する空室を読む", "決済へ進む", "プラン", "アクセス", "口コミ",
                  "rooms=idle", "payment=none"]   // 最後の2つは結果の表示
let stacked = [("予算", "range_budget"), ("電話", "field_tel"), ("泊数", "field_nights"), ("クーポン", "field_coupon"), ("到着時刻", "field_arrival"),
               ("パスワード", "field_password"), ("要望", "area_note")]
/// axe の違反のうち意図した罠(「隠し方」のページだけ)。「規則 要素」
let intended: Set<String> = ["color-contrast #btn_low-contrast"]
/// カタログにわざと置いた罠(alt の無い画像・合字のアイコン)と、日付の言い換え(見えている「6 満室」を「3月6日 満室」と読ませる)
func isCatalogTrap(_ found: String) -> Bool {
    ["image-alt #img_noalt", "label-content-name-mismatch #btn_lig"].contains(found) || found.hasPrefix("label-content-name-mismatch #pk_day_")
}
/// 設定していない版の /noa11y/parts で axe が必ず見つける規則(幅 402)。減ったら、版のどこかに設定が紛れ込んでいる
let unsetRules: Set<String> = ["html-has-lang", "image-alt", "label", "button-name", "frame-title", "landmark-one-main", "page-has-heading-one"]

func abort(_ message: String) -> Never { print("❌ 試しが成り立たない: \(message)"); exit(2) }

@MainActor final class Page: NSObject, WKNavigationDelegate {
    let web: WKWebView
    private var loaded: CheckedContinuation<Void, Never>?

    init(_ url: URL, width: Double, height: Double) async throws {
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        super.init()
        web.navigationDelegate = self
        await withCheckedContinuation { loaded = $0; web.load(URLRequest(url: url)) }
        // iframe は別オリジンの頁が確定するまで contentDocument を持つ(その間に読むと別オリジンと数えられない)
        try await wait("!!document.querySelector('#page_title, #card_number') && (!location.pathname.endsWith('/parts') || document.getElementById('frame_card')?.contentDocument === null)")
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { loaded?.resume(); loaded = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { abort(e.localizedDescription) }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { abort(e.localizedDescription) }

    func truth(_ js: String) async throws -> Bool { try await web.evaluateJavaScript(js) as? Bool ?? false }
    func strings(_ js: String) async throws -> [String] { try await web.evaluateJavaScript(js) as? [String] ?? [] }
    /// 人の指が当たる所に居ることを確かめてから押す(覆われていても click() は通ってしまう)
    func click(_ id: String) async throws {
        try await wait("(() => { const e = document.getElementById('\(id)'), r = e.getBoundingClientRect(); const h = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2); return !!h && e.contains(h); })()")
        _ = try await web.evaluateJavaScript("document.getElementById('\(id)').click(); 1")
    }

    /// 上限 5 秒 = 手元のサーバーなので足りる。尽きたら false
    func settles(_ js: String) async throws -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while try await !truth(js) {
            if Date() > deadline { return false }
            try await Task.sleep(for: .milliseconds(50))
        }
        return true
    }
    func wait(_ js: String) async throws { if try await !settles(js) { abort("待っても成り立たない: \(js)") } }

    func scan() async throws -> [WebViewDOM.Node] {
        let payload = try await payload()
        guard let nodes = payload.nodes, payload.error == nil else { abort("読み取り JS の失敗: \(payload.error ?? "nodes なし")") }
        return nodes
    }
    func payload() async throws -> WebViewDOM.Payload {
        try WebViewDOM.decode(try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String ?? "{}")
    }
    func shoot(_ file: URL) async throws {
        let shot = try await web.takeSnapshot(configuration: nil)
        try NSBitmapImageRep(data: shot.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: file)
    }
    /// 違反の「規則 要素」の一覧。axe が判定できなかった分は表示だけする
    func axe(_ source: String, advice: Bool = true) async throws -> [String] {
        _ = try await web.evaluateJavaScript(source + ";1")
        guard let found = try await web.callAsyncJavaScript("""
            const r = await axe.run(document, {runOnly: ['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa'].concat(advice ? ['best-practice'] : []), iframes: false});
            if (r.passes.length === 0) return null;
            const flat = (l) => l.flatMap(v => v.nodes.map(n => v.id + ' ' + n.target.join(' ')));
            return [flat(r.violations), flat(r.incomplete)];
            """, arguments: ["advice": advice], in: nil, contentWorld: .page) as? [[String]] else { abort("axe が何も調べていない") }
        if !found[1].isEmpty { print("    (axe が判定できない: \(found[1].joined(separator: ", ")))") }
        return found[0]
    }
}

@MainActor func run() async throws {
    let base = CommandLine.arguments[1], out = URL(fileURLWithPath: CommandLine.arguments[2])
    let axe = try String(contentsOfFile: CommandLine.arguments[3], encoding: .utf8)
    var wrong = 0
    func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        let mark = known.contains(name) ? (ok ? "❌ 直っている(既知の表から外す)" : "⚠️ 既知") : (ok ? "✅" : "❌")
        if mark.hasPrefix("❌") { wrong += 1 }
        print("  \(mark) \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }
    func open(_ path: String, _ width: Double, _ height: Double = 2200) async throws -> Page {
        try await Page(URL(string: base + path)!, width: width, height: height)
    }

    for (root, mode) in [("", ""), ("/noa11y", " 設定なし")] { for (tier, width) in [("narrow", 402.0), ("medium", 834.0), ("wide", 1210.0)] {
        // 高さは全項目が収まる大きさ(折り返しの下に出ると「見えない」が隠し方のせいか区別できない)
        let page = try await open(root + "/hidden", width)
        try await page.shoot(out.appending(path: "hidden-\(tier)\(root.isEmpty ? "" : "-noa11y").png"))
        let nodes = try await page.scan()
        let ids = Set(nodes.compactMap(\.identifier))
        print("== 隠し方 \(tier) \(Int(width))\(mode)")
        func listed(_ name: String, _ id: String, _ expected: Bool) async throws {
            // 要素ごと消えた「載らない」を緑にしない
            guard try await page.truth("!!document.getElementById('\(id)')") else { abort("#\(id) がページに無い") }
            check(name, ids.contains(id) == expected, expected ? "載るはず" : "載らないはず")
        }
        check("layout=\(tier)", nodes.contains { $0.label == "layout=\(tier)" })
        // 設定していない版は div を1つの文字へ畳むので id が消える → 文字で見る
        func way(_ key: String, _ expected: Bool) async throws {
            if root.isEmpty { return try await listed(key, "btn_\(key)", expected) }
            guard try await page.truth("!!document.getElementById('btn_\(key)')") else { abort("#btn_\(key) がページに無い") }
            check(key, nodes.contains { $0.label == "対象 \(key)" } == expected, expected ? "載るはず" : "載らないはず")
        }
        for key in ["plain", "low-contrast"] { try await way(key, true) }
        for key in ["display-none", "visibility-hidden", "opacity-zero", "parent-opacity-zero", "offscreen-left", "height-zero",
                    "clip-path", "scale-zero", "details-closed", "covered"] { try await way(key, false) }
        if root.isEmpty { try await listed("上部メニュー", "top_parts", tier != "narrow") }
        else {
            guard try await page.truth("document.getElementById('top_parts').textContent === '部品'") else { abort("上部メニューがページに無い") }
            if tier == "narrow" { check("上部メニュー", !nodes.contains { $0.label?.contains("ホーム") == true }, "載らないはず") }
            else { check("設定なし: 上部メニューを文字で指せる", nodes.contains { $0.label == "部品" }) }
        }
        try await listed("引き出し(閉)", "drawer_parts", false)
        try await listed("メニューボタン", "btn_menu", tier == "narrow")
    } }

    print("== 部品の読み取り narrow")
    let parts = try await open("/parts", 402)
    try await parts.shoot(out.appending(path: "parts-narrow.png"))
    let payload = try await parts.payload()
    func node(_ id: String) -> WebViewDOM.Node {
        guard let node = payload.nodes?.first(where: { $0.identifier == id }) else { abort("#\(id) が読み取り結果に無い") }
        return node
    }
    check("select の値", node("sel_guests").value == "1名")
    check("range の値", node("range_budget").value == "50")
    check("<label> の名前", node("field_email").label == "メール")
    check("<label> の文字", payload.nodes?.contains { $0.label == "メール" } == true)
    check("aria-label の名前", node("field_coupon").label == "クーポン")
    check("aria-labelledby の名前", node("field_arrival").label == "到着時刻")
    check("透明な input を重ねたチェックボックスは載る", node("chk_parking").role == "checkBox")
    check("無効のボタン", node("btn_disabled").enabled == false)
    check("選択中のタブ", node("tab_plan").checked == true && node("tab_access").checked != true)
    check("読み上げ専用の文", payload.nodes?.contains { $0.identifier == "txt_sr_only" } != true, "載らないはず")
    check("別オリジンの iframe を1つと数える", payload.crossOriginFrames == 1)

    print("== アクセシビリティを設定していない版(シナリオに書ける手掛かりがあるか)")
    let unset = try await open("/noa11y/parts", 402)
    try await unset.shoot(out.appending(path: "parts-narrow-noa11y.png"))
    try await unset.wait("document.getElementById('txt_payment').textContent === 'payment=none'")
    let bare = try await unset.scan()
    func text(_ label: String) -> WebViewDOM.Node? { bare.first { ["staticText", "button"].contains($0.role) && $0.label == label } }
    for word in ["朝食付き", "駐車場", "シングル", "ツイン", "満室", "内側 行 01", "a11y=off"] + sideBySide {
        guard try await unset.truth("[...document.querySelectorAll('body *')].some(e => e.children.length <= 1 && e.textContent === '\(word)')") else { abort("「\(word)」がページに無い") }
        check("設定なし: 文字で指せる \(word)", text(word) != nil)
    }
    // 相対セレクタの規則の写し(Sources/FTCore/LocatorResolver.swift の directionalCandidates): 欄の**中心**が基準の幅(右なら高さ)に入り、その向きにある一番近い物。
    // 型は rightInput / belowInput の対象に、スライダーと複数行の欄(型を書いて指す)を足した物
    let fields = bare.filter { ["textField", "secureTextField", "textView", "slider"].contains($0.role) }
    func below(_ base: WebViewDOM.Node) -> WebViewDOM.Node? {
        fields.filter { (base.x...base.x + base.width).contains($0.x + $0.width / 2) && $0.y + $0.height / 2 > base.y + base.height / 2 }.min { $0.y + $0.height / 2 < $1.y + $1.height / 2 }
    }
    func right(_ base: WebViewDOM.Node) -> WebViewDOM.Node? {
        fields.filter { (base.y...base.y + base.height).contains($0.y + $0.height / 2) && $0.x + $0.width / 2 > base.x + base.width / 2 }.min { $0.x + $0.width / 2 < $1.x + $1.width / 2 }
    }
    for (label, id) in stacked + [("日付", "date_checkin")] {
        guard let base = text(label), bare.contains(where: { $0.identifier == id }) else { abort("\(label) の文字か欄が載っていない") }
        let found = label == "日付" ? right(base) : below(base)
        check("設定なし: 欄を隣の文字から指せる \(label)", found?.identifier == id, found?.identifier ?? "無い")
        check("設定なし: 隣の文字から別の欄を掴まない \(label)", found == nil || found?.identifier == id)
    }
    check("設定なし: 欄を placeholder で指せる", bare.contains { $0.role == "textField" && $0.placeholder == "メール" })
    check("設定なし: alt の無い写真はファイル名で指せる", bare.contains { $0.role == "image" && $0.label == "room" })
    // findImage は読み取りに載った要素の枠しか切り出さない = 枠が載らなければ画像でも指せない
    for (name, css) in [("アイコンの枠が載る", ".favorite"), ("名前の無い button の枠が載る", ".map"), ("誤って隠したボタンが載る", "#btn_share")] {
        guard let r = try await unset.web.evaluateJavaScript("(() => { const r = document.querySelector('\(css)').getBoundingClientRect(); return [r.left, r.top, r.right, r.bottom]; })()") as? [Double], r[2] > r[0] else { abort("\(css) が無い") }
        check("設定なし: \(name)", bare.contains { $0.x >= r[0] - 1 && $0.y >= r[1] - 1 && $0.x + $0.width <= r[2] + 1 && $0.y + $0.height <= r[3] + 1 })
    }
    // 設定が紛れ込むと「設定なしで書けるか」を見ていないことになる
    let settings = try await unset.web.evaluateJavaScript("""
        [...document.querySelectorAll('*')].filter(e => e.matches('[role],[alt],[lang],body [title],[tabindex],label,button,select,a[href],h1,h2,h3,nav,main,header,fieldset') || [...e.attributes].some(a => a.name.startsWith('aria-'))).map(e => (e.id || e.className) + ':' + [e.localName, ...[...e.attributes].map(a => a.name).filter(n => !['id', 'class'].includes(n))].join(' '))
        """) as? [String] ?? []
    check("設定なし: 残した設定は決めた物だけ", settings == ["btn icon map:button", "btn_share:div aria-hidden"], settings.joined(separator: ", "))
    let stateful = bare.filter { ["chk_breakfast", "chk_parking", "radio_single"].contains($0.identifier) }
    check("設定なし: 状態は読み取りに出ない(画像で見る)", stateful.count == 3 && stateful.allSatisfy { $0.checked == nil })
    // 状態を画像で見る(checkIsON)には、枠に四角まで入っていないといけない
    check("設定なし: チェックの枠に四角が入る", try await unset.truth("""
        ['chk_breakfast', 'chk_parking', 'radio_single'].every(id => { const e = document.getElementById(id), a = e.getBoundingClientRect(), b = e.querySelector('.box').getBoundingClientRect(); return b.left >= a.left && b.right <= a.right && b.top >= a.top && b.bottom <= a.bottom; })
        """))

    print("== 文字のまとまり(見た目で1つに見える物を1件にする)")
    for (name, html, expected) in writing {
        let nodes = try await page(html: html)
        var depths: [Int] = []
        for node in nodes { depths.append(node.host.map { depths[$0] + 1 } ?? 0) }
        let got = zip(nodes, depths).map { node, depth in
            String(repeating: ">", count: depth) + (node.role == "staticText" ? "" : node.role + ":") + (node.label ?? "") + (node.identifier.map { "#" + $0 } ?? "")
        }
        check(name, got == expected, got == expected ? "" : got.joined(separator: " | "))
    }

    print("== 2つの版で id と操作の結果が同じ")
    let proper = try await open("/parts", 402)
    func idsOf(_ page: Page) async throws -> Set<String> { Set(try await page.web.evaluateJavaScript("[...document.querySelectorAll('[id]')].map(e => e.id)") as? [String] ?? []) }
    let difference = try await idsOf(proper).symmetricDifference(idsOf(unset))
    check("id の差は決めた物だけ", difference == ["btn_favorite", "btn_map", "txt_sr_only", "field_arrival_name"], difference.sorted().joined(separator: ", "))
    for (id, result) in [("chk_breakfast", "last=breakfast:on"), ("chk_breakfast", "last=breakfast:off"), ("chk_parking", "last=parking:on"), ("radio_single", "last=room:single"),
                         ("radio_twin", "last=room:twin"), ("row_01", "last=row:01"), ("btn_share", "last=share"), ("tab_access", "tab=access"), ("btn_rooms", "rooms=loaded:20"), ("btn_rooms_fail", "rooms=error")] {
        for (name, page) in [("設定あり", proper), ("設定なし", unset)] {
            try await page.click(id)
            check("\(name) \(id) → \(result)", try await page.settles("['txt_last', 'txt_rooms', 'tab_panel'].some(i => document.getElementById(i).textContent === '\(result)')"))
        }
    }
    for (name, page) in [("設定あり", proper), ("設定なし", unset)] {
        for (css, result) in [(".favorite", "last=favorite"), (".map", "last=map"), ("#btn_disabled", "last=map")] {   // 最後は無効のボタン = 変わらない
            _ = try await page.web.evaluateJavaScript("document.querySelector('\(css)').click(); 1")
            try await Task.sleep(for: .milliseconds(100))   // 「変わらない」を見るので、効いた場合の描き直しが済むまで待つ
            check("\(name) \(css) → \(result)", try await page.truth("document.getElementById('txt_last').textContent === '\(result)'"))
        }
    }
    // 選び直しは「変わった」と数えない(select と radio の change に合わせる)
    for (name, page) in [("設定あり", proper), ("設定なし", unset)] {
        for id in ["radio_single", "chk_parking", "radio_single"] { try await page.click(id) }
        check("\(name) 同じ選択肢の選び直しは結果を変えない", try await page.settles("document.getElementById('txt_last').textContent === 'last=parking:off'"))
    }
    try await unset.click("sel_guests")
    try await unset.wait("document.querySelectorAll('.option').length === 4")
    check("設定なし: 開いた選択肢を文字で指せる", try await unset.scan().contains { $0.label == "3名" })
    _ = try await unset.web.evaluateJavaScript("document.querySelectorAll('.option')[2].click(); 1")
    check("設定なし 人数 → last=guests:3名", try await unset.settles("document.getElementById('txt_last').textContent === 'last=guests:3名' && document.getElementById('sel_guests').textContent === '3名'"))
    try await unset.click("btn_share"); try await unset.click("sel_guests")
    try await unset.wait("document.querySelectorAll('.option').length === 4 && document.getElementById('txt_last').textContent === 'last=share'")
    _ = try await unset.web.evaluateJavaScript("document.querySelectorAll('.option')[2].click(); 1")
    check("設定なし 同じ人数の選び直しは結果を変えない", try await unset.settles("document.querySelectorAll('.option').length === 0 && document.getElementById('txt_last').textContent === 'last=share'"))
    try await unset.click("btn_menu"); try await unset.click("drawer_hidden")
    check("設定なし: 引き出しから移れて、版が変わらない", try await unset.settles("location.pathname === '/noa11y/hidden' && document.getElementById('txt_a11y').textContent === 'a11y=off'"))

    print("== メニューの動き narrow")
    let focus = { (id: String) in "document.activeElement.id === '\(id)'" }
    let closed = "document.getElementById('nav_drawer').inert && !document.querySelector('main').inert"
    try await parts.click("btn_menu")
    check("開くと背面が操作できず、閉じるボタンへ移る", try await parts.settles("document.querySelector('main').inert && " + focus("btn_menu_close")))
    // 引き出し(幅 240)に中心が覆われる物と覆われない物で結果が違うので、分けて見る。node() は開く前に載っていたことの確かめ
    let behind = Set(try await parts.scan().compactMap(\.identifier))
    for (name, id, covered) in [("覆われた背面", "btn_confirm", true), ("覆われていない背面", "btn_rooms_fail", false)] {
        let before = node(id)
        guard (before.x + before.width / 2 < 240) == covered else { abort("#\(id) の位置が前提と違う") }
        check(name, !behind.contains(id), "載らないはず")
    }
    // 推奨の規則は除く: inert で隠した main と h1 を「無い」と数える(開いている間は正しい状態)
    let openAxe = try await parts.axe(axe, advice: false)
    check("axe(開いた引き出し)", openAxe.isEmpty, openAxe.joined(separator: ", "))
    try await parts.click("btn_menu_close")
    check("閉じるボタンで閉じ、メニューボタンへ戻る", try await parts.settles(closed + " && " + focus("btn_menu")))
    try await parts.click("btn_menu"); try await parts.wait(focus("btn_menu_close"))
    _ = try await parts.web.evaluateJavaScript("window.dispatchEvent(new KeyboardEvent('keydown', {key: 'Escape'})); 1")
    check("Esc で閉じる", try await parts.settles(closed))
    try await parts.click("btn_menu"); try await parts.wait(focus("btn_menu_close"))
    try await parts.click("drawer_parts")
    check("今いる画面のリンクでも閉じる", try await parts.settles(closed))
    try await parts.click("btn_menu"); try await parts.wait(focus("btn_menu_close"))
    parts.web.frame.size.width = 834
    check("開いたまま幅が広がっても背面が使える", try await parts.settles("!document.querySelector('main').inert && document.getElementById('txt_layout').textContent === 'layout=medium'"))
    parts.web.frame.size.width = 402
    try await parts.wait("document.getElementById('txt_layout').textContent === 'layout=narrow'")
    try await parts.click("btn_menu"); try await parts.wait(focus("btn_menu_close"))
    try await parts.click("drawer_hidden")
    check("画面を移ると見出しへ移り、題名が変わる", try await parts.settles(closed + " && " + focus("page_title") + " && document.title.startsWith('隠し方')"))

    print("== フォーカスが貼り付く帯に隠れない(低い窓)")
    let low = try await open("/parts", 402, 500)
    for id in ["chk_breakfast", "radio_single"] {   // 帯より低い物だけ(高い物は隠れきらず、検査にならない)
        // 帯の真下に置いてから移す
        _ = try await low.web.evaluateJavaScript("document.activeElement.blur(); window.scrollTo(0, 0); window.scrollTo(0, document.getElementById('\(id)').getBoundingClientRect().top - 6); document.getElementById('\(id)').focus(); 1")
        check(id, try await low.settles("(() => { const e = document.getElementById('\(id)'); return scrollY > 0 && e.getBoundingClientRect().bottom > document.getElementById('txt_last').getBoundingClientRect().bottom; })()"))
    }

    print("== 文字の拡大(本文 33px = setTextSize(.accessibility) と同じ段階)で、行の高さが文字より小さくならない")
    for path in ["/", "/parts"] {
        let large = try await open(path, 320)
        _ = try await large.web.evaluateJavaScript("document.documentElement.style.fontSize = '33px'; 1")
        check("\(path)", try await large.truth("[...document.querySelectorAll('body *')].every(e => { const s = getComputedStyle(e); return s.lineHeight === 'normal' || parseFloat(s.lineHeight) >= parseFloat(s.fontSize); })"))
    }

    print("== タブの矢印キー")
    _ = try await low.web.evaluateJavaScript("document.getElementById('tab_plan').focus(); document.activeElement.dispatchEvent(new KeyboardEvent('keydown', {key: 'ArrowRight', bubbles: true})); 1")
    check("右で次のタブへ移る", try await low.settles(focus("tab_access") + " && document.getElementById('tab_panel').textContent === 'tab=access'"))

    print("== 空室の読み込み")
    let rooms = try await open("/parts", 402)
    try await rooms.click("btn_rooms_slow"); try await rooms.click("btn_rooms_fail")
    try await rooms.wait("document.getElementById('txt_rooms').textContent === 'rooms=error'")
    try await Task.sleep(for: .milliseconds(3300))   // 遅い応答(3000ms)が届いた後
    check("古い応答が新しい結果を上書きしない", try await rooms.truth("document.getElementById('txt_rooms').textContent === 'rooms=error'"))

    print("== アクセシビリティ(axe)と横幅")
    for path in ["/", "/parts", "/hidden", "/payment"] {
        for width in [320.0, 402, 834, 1210] {   // 320 = WCAG 1.4.10(400% の拡大に当たる幅)
            let page = try await open(path, width)
            let all = try await page.axe(axe)
            let found = all.filter { !(path == "/hidden" && intended.contains($0)) }
            if path == "/hidden" { check("意図した罠を axe が見つける \(Int(width))", intended.isSubset(of: all)) }
            check("\(path) \(Int(width))", found.isEmpty, found.joined(separator: ", "))
            check("\(path) \(Int(width)) 横に送らずに読める", try await page.truth("document.documentElement.scrollWidth <= innerWidth"))
        }
    }
    // カタログと遷移は、目次に並ぶページを全部見る(ページを足したら自動で対象になる)
    for index in ["/catalog", "/flows"] {
        let listed = try await open(index, 402).strings("[...document.querySelectorAll('main a[href^=\"\(index)/\"]')].map(a => a.getAttribute('href'))")
        check("\(index) の目次にページが並ぶ", listed.count >= 5, "\(listed.count) 件")
        for path in [index] + Set(listed).sorted() {
            let page = try await open(path, 402)
            let found = try await page.axe(axe).filter { !isCatalogTrap($0) }
            check("\(path) 402", found.isEmpty, found.joined(separator: ", "))
            for (root, width) in [("", 320.0), ("", 1210), ("/noa11y", 320)] {
                check("\(root)\(path) \(Int(width)) 横に送らずに読める", try await open(root + path, width).truth("document.documentElement.scrollWidth <= innerWidth"))
            }
        }
    }
    let unsetFound = Set(try await open("/noa11y/parts", 402).axe(axe).map { String($0.prefix { $0 != " " }) })
    check("設定していない版の不備を axe が見つける", unsetRules.isSubset(of: unsetFound), unsetFound.sorted().joined(separator: ", "))
    for path in ["/noa11y/", "/noa11y/parts", "/noa11y/hidden", "/noa11y/payment"] {
        check("\(path) 320 横に送らずに読める", try await open(path, 320).truth("document.documentElement.scrollWidth <= innerWidth"))
    }
    let card = try await Page(URL(string: CommandLine.arguments[4] + "/card")!, width: 370, height: 130)
    let cardAxe = try await card.axe(axe, advice: false)   // iframe の中身なので、ページの見出し等の推奨は当てない
    check("iframe の中身", cardAxe.isEmpty, cardAxe.joined(separator: ", "))
    print(wrong == 0 ? "✅ 期待どおり" : "❌ 期待と違う: \(wrong) 件")
    exit(wrong == 0 ? 0 : 1)
}

/// 見た目 → 読み取り結果。`>` は中の部品、`型:` は文字以外
let writing: [(String, String, [String])] = [
    ("文の途中の太字は文に含める(部分も指せる)", "<p>保存するには <b>OK</b> を押します</p>", ["保存するには OK を押します", ">OK"]),
    ("文中のリンクは、文の全体と中のリンクの両方", "<p>続けると<a href='#'>利用規約</a>に同意します</p>", ["続けると利用規約に同意します", ">link:利用規約", ">>利用規約"]),
    ("リンクの無い印だけの文中の押せる語", "<p>残り3室 <span style='cursor:pointer'>予約</span></p>", ["残り3室 予約", ">予約"]),
    ("割れた日付・19 / 24", "<p><span>2026年</span><span>2月</span></p><table><tr><td><span>19</span> / <span>24</span></td></tr></table>", ["2026年2月", "19 / 24"]),
    ("スタイルが違えば分ける", "<p><span style='color:#777'>人数</span> <b>1名</b></p>", ["人数", "1名"]),
    ("スタイルが違っても id のある全体は残す", "<p id=price><b>12,000</b><small>円</small></p>", ["12,000円#price", ">12,000", ">円"]),
    ("空いていれば分ける", "<p><span>前へ</span><span style='margin-left:8px'>次へ</span></p>", ["前へ", "次へ"]),
    ("語の間を広げた文は分けない", "<p style='word-spacing:10px'><span>one</span> <span>two</span></p>", ["one two"]),
    ("改行で分かれた2つ", "<p><span>上</span><br><span>下</span></p>", ["上", "下"]),
    ("文の端の囲みのある箱は別", "<div>素泊まり<br><div class=b id=c style='display:inline-block'>取り消す</div></div>", ["素泊まり", "button:取り消す#c"]),
    ("文の途中の太字は、文とその部分の両方", "<p>当日の取消は<strong>全額</strong>、前日は<em>半額</em>です。</p>", ["当日の取消は全額、前日は半額です。", ">全額", ">半額"]),
    ("文の端の大きい数字も両方", "<p><b>12,840</b>件</p>", ["12,840件", ">12,840"]),
    ("大きい数字を直に書いても両方", "<p style='font-size:20px'>12,840<small>件</small></p>", ["12,840件", ">12,840", ">件"]),
    ("改行した行の中でも、直に書いた大きい数字を指せる", "<p style='font-size:20px'>口コミ<br>12,840<small>件</small></p>", ["口コミ 12,840件", ">口コミ", ">12,840件", ">>12,840", ">>件"]),
    ("包んだだけの文も同じ", "<p style='font-size:20px'><span>12,840<small>件</small></span></p><p><span>上<br>下</span></p>", ["12,840件", ">12,840", ">件", "上 下", ">上", ">下"]),
    ("大きい数字の中の小さい単位", "<p>合計 <strong style='font-size:24px'>12,840<small>円</small></strong></p>", ["合計 12,840円", ">合計", ">12,840円", ">>12,840", ">>円"]),
    ("押せるカードの中の1つの文は、全体と部分だけ", "<div style='cursor:pointer'><p>夕食<br>4,400<b>円</b></p></div><div style='cursor:pointer'><p>空室</p></div>", ["夕食 4,400円", ">夕食", ">4,400円", ">>円", "空室"]),
    ("大きさが同じ太字のまわりは足さない", "<p>残り<b>3</b>室</p>", ["残り3室", ">3"]),
    ("改行で分けた行は、全体とその行の両方", "<p>〒605-0001<br>京都市東山区</p>", ["〒605-0001 京都市東山区", ">〒605-0001", ">京都市東山区"]),
    ("改行した行の中の太字は、その行の子", "<p>合計<br>税込 <b>49,600円</b></p>", ["合計 税込 49,600円", ">合計", ">税込 49,600円", ">>49,600円"]),
    ("全体が同じ書式なら1つ", "<p> <b>全額</b> </p>", ["全額"]),
    ("改行のある押せる物は1つ", "<div class=b>予約を<br>取り消す</div>", ["button:予約を 取り消す"]),
    ("同じ書式で包んだだけの語は足さない", "<p>空室は<span>3</span>件</p>", ["空室は3件"]),
    ("文の途中の囲みのある箱は文に含める(部分も指せる)", "<p>保存は <kbd style='display:inline-block;border:1px solid'>Enter</kbd> を押します</p>", ["保存は Enter を押します", ">Enter"]),
    ("文の中の改行は空白(行も指せる)", "<p>上<br>下</p>", ["上 下", ">上", ">下"]),
    ("押せる箱はボタン", "<div class=b onclick='1'>予約する</div>", ["button:予約する"]),
    ("絵の付いた押せる箱もボタン", "<div class=b style='display:flex'><svg width=16 height=16></svg><span>予約</span></div>", ["button:予約"]),
    ("囲みの無い押せる文字は文字", "<div style='cursor:pointer'>もっと見る</div>", ["もっと見る"]),
    ("押せるカードは全体と部品", "<div class=b><b>宿A</b> <span>和室</span></div>", ["button:宿A 和室", ">宿A", ">和室"]),
    ("flex で割れた値は全体も出す", "<div style='display:flex'><span>12,000</span><span>円</span></div>", ["12,000円", ">12,000", ">円"]),
    ("flex の離れた項目は別", "<div style='display:flex;justify-content:space-between'><span>名前</span><span>値</span></div>", ["名前", "値"]),
    ("ラベルの文字と欄", "<label>メール <input id=m></label>", ["メール", "textField:メール#m"]),
    ("名前の文字が帯に隠れた欄は、名前を持たない", "<div style='position:relative'><label for=m style='display:block;height:40px'>メール</label><input id=m><div style='position:absolute;top:0;left:0;width:300px;height:40px;background:#fff'>帯</div></div>", ["textField:#m", "帯"]),
    ("送られて見えない名前も使わない", "<div style='height:60px;overflow:hidden'><div style='margin-top:-40px'><label for=m style='display:block;height:40px'>メール</label><input id=m></div></div>", ["textField:#m"]),
    ("帯に隠れた名前も使わない(label が欄を包む作り)", "<div style='position:relative'><div style='position:absolute;top:0;left:0;width:300px;height:40px;background:#fff;z-index:2'></div><label style='display:block'><span style='display:block;height:40px'>メール</span><input id=m></label></div>", ["textField:#m"]),
    ("読み上げ専用の名前は使う", "<label for=m style='position:absolute;width:1px;height:1px;overflow:hidden'>メール</label><input id=m>", ["textField:メール#m"]),
    ("欄の中に重ねた名前", "<div style='position:relative'><input id=m style='width:200px;height:40px'><label for=m style='position:absolute;left:8px;top:8px;pointer-events:none'>メール</label></div>", ["textField:メール#m", "メール"]),
    ("押せるカードの上のハート", "<div class=b style='position:relative'><p>宿A</p><div id=h style='position:absolute;right:8px;top:8px;width:44px;height:44px'><svg width=24 height=24></svg></div></div>", ["button:宿A", ">宿A", ">button:#h"]),
    ("文がボタンで分かれる", "<div>あと3件 <button>見る</button> 残りは明日</div>", ["あと3件", "button:見る", "残りは明日"]),
    ("隠した文字は含めない", "<p>空室<span style='display:none'>あり</span></p>", ["空室"]),
    ("表のセルは別", "<table><tr><td>1</td><td>2</td></tr></table>", ["1", "2"]),
    ("リンクの並びは別", "<p id=nav><a href='#'>A</a> <a href='#'>B</a></p>", ["link:A", ">A", "link:B", ">B"]),
    ("段の違う押せるカードも全体と部品", "<div class=b id=c><div>宿A</div><div>和室</div></div>", ["button:宿A 和室#c", ">宿A", ">和室"]),
    ("絵だけの押せる箱", "<div class=b id=c><svg width=16 height=16></svg></div>", ["button:#c"]),
    ("部品の並びは、id があってもまとめない", "<div id=r style='display:flex'><div class=b>春</div><div class=b>夏</div></div>", ["button:春", "button:夏"]),
    ("離れた値の並びは、id があれば全体も出す", "<div id=r style='display:flex;gap:20px'><span>大人</span><span>2名</span></div>", ["大人 2名#r", ">大人", ">2名"]),
    ("見た目の違う、CSS で足した札は別", "<style>.need::after{content:'必須';color:red}</style><p class=need>お名前</p>", ["お名前", ">必須"]),
    ("続きに見える、CSS で足した文字は含める", "<style>.yen::before{content:'¥'}</style><p class=yen>8,800</p>", ["¥8,800"]),
    ("記号だけの飾りは含めない", "<style>.sep::after{content:'/'}</style><p class=sep>ホーム</p>", ["ホーム"]),
    ("見た目の大文字", "<p style='text-transform:uppercase'>sale</p>", ["SALE"]),
    ("ふりがなは含めない", "<p>京都の<ruby>祇園<rt>ぎおん</rt></ruby>です</p>", ["京都の祇園です"]),
    ("大きさ 0 の文字は出さない", "<p><span style='font-size:0'>favorite</span>保存</p>", ["保存"]),
    ("1文字ずつに割って隠した見出しは、読みで出す", "<h3 aria-label='京都の宿'><span aria-hidden=true>京都</span><span aria-hidden=true>の宿</span></h3>", ["京都の宿"]),
    ("ボタンの中の太字は部品にしない", "<button><b>予</b>約する</button>", ["button:予約する"]),
    ("絵だけのボタンの名前は、読み上げ専用の文字", "<button><svg width=16 height=16></svg><span style='position:absolute;width:1px;height:1px;overflow:hidden'>検索</span></button>", ["button:検索"]),
    ("閉じた details の中は出さない", "<details><summary>駐車場</summary>6台</details>", ["button:駐車場"]),
    ("枠で切れた行は出さない", "<div style='height:30px;overflow:hidden'><p style='margin:0;height:30px'>1行目</p><p style='margin:0;height:30px'>2行目</p></div>", ["1行目"]),
    ("透明な親の中は出さない", "<div style='opacity:0'><p>見えない</p></div><p>見える</p>", ["見える"]),
    ("透明な面の下の文字は見えている", "<div style='position:relative'><p>地図</p><div style='position:absolute;inset:0'></div></div>", ["地図"]),
    ("塗った面の下の文字は見えない", "<div style='position:relative'><p>地図</p><div style='position:absolute;inset:0;background:#fff'>手前</div></div>", ["手前"]),
    ("指を通す吹き出し", "<div style='position:relative'><p>本文</p><p style='position:absolute;top:60px;pointer-events:none'>説明</p></div>", ["本文", "説明"]),
    ("同じサイトの iframe の中", "<iframe id=f srcdoc='<button id=k>枠の中</button>' width=200 height=80></iframe>", ["button:枠の中#k"]),
    ("影の木の中", "<div id=h></div><script>document.getElementById('h').attachShadow({mode:'open'}).innerHTML='<button>影の中</button>'</script>", ["button:影の中"]),
    ("既定のチェックを包んだ label の並び", "<label><input type=checkbox id=on checked> NativeOn</label> <label><input type=checkbox id=off> NativeOff</label> <label><input type=radio name=r id=rad checked> RadioOn</label>", ["checkBox:NativeOn#on", "NativeOn", "checkBox:NativeOff#off", "NativeOff", "checkBox:RadioOn#rad", "RadioOn"]),
    ("隠したチェックの代わりの label", "<label><input type=checkbox id=k checked style='display:none'>朝食</label>", ["checkBox:朝食#k"]),
    ("半分覆われたボタンは、見えている側を押す", "<div style='position:relative;height:100px'><button id=u style='position:absolute;top:0;width:200px;height:90px'>奥</button><div style='position:absolute;top:30px;width:200px;height:60px;background:#fff'>手前</div></div>", ["button:奥#u", "手前"]),
    ("本文まるごと押せる指定は印にならない", "<style>body{cursor:pointer}</style><p>朝 <span>昼</span></p>", ["朝 昼"]),
]

@MainActor func page(html: String) async throws -> [WebViewDOM.Node] {
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 402, height: 600))
    web.loadHTMLString("<!doctype html><style>.b{cursor:pointer;border:1px solid;background:#eee}</style><body>" + html, baseURL: nil)
    let deadline = Date().addingTimeInterval(5)
    while true {
        if Date() > deadline { abort("小さなページが開かない") }
        let payload = try WebViewDOM.decode(try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String ?? "{}")
        if payload.readyState == "complete", let nodes = payload.nodes, !nodes.isEmpty { return nodes }
        try await Task.sleep(for: .milliseconds(20))
    }
}

@main struct Main {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)   // 前面を奪わない
        // 全体で 60 秒を超えたら固まったとみなす(通しの実測は 10 秒台)
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { abort("60 秒で終わらない") }
        _ = Task { @MainActor in do { try await run() } catch { abort("\(error)") } }
        NSApplication.shared.run()
    }
}
