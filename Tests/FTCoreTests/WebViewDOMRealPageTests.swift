// 読み取り JS(`WebViewDOM.javaScript`)を本物の WebKit(macOS の WKWebView)で評価する。偽の DOM(`WebViewDOMVisibilityTests`)では
// 作れない形 = 影の木の当たり判定・display: contents・CSS で足した箱・縮めた iframe・独自の部品の値

import WebKit
import XCTest
@testable import FTCore

@MainActor
final class WebViewDOMRealPageTests: XCTestCase {
    private final class Loaded: NSObject, WKNavigationDelegate {
        var done: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
    }

    /// 載った要素を「型 名前 #id =値」で。中に入る物は字下げ
    private func outline(_ body: String, script: String = "") async throws -> [String] {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 800)), loaded = Loaded()
        web.navigationDelegate = loaded
        await withCheckedContinuation { next in
            loaded.done = { next.resume() }
            web.loadHTMLString("<!doctype html><meta charset=utf-8><style>body{margin:16px;font:16px sans-serif}</style>" + body, baseURL: nil)
        }
        if !script.isEmpty { _ = try await web.evaluateJavaScript(script + "; 1") }
        let raw = try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String
        let payload = try WebViewDOM.decode(XCTUnwrap(raw))
        XCTAssertNil(payload.error)
        XCTAssertEqual(payload.unread, 0)
        let nodes = payload.nodes ?? []
        func depth(_ i: Int) -> Int { nodes[i].host.map { depth($0) + 1 } ?? 0 }
        return nodes.enumerated().map { i, n in
            String(repeating: "  ", count: depth(i)) + n.role + " " + (n.label ?? "") + (n.identifier.map { " #\($0)" } ?? "")
                + (n.value.map { $0.isEmpty ? "" : " =\($0)" } ?? "")
        }
    }

    private func shadow(_ name: String, _ html: String) -> String {
        """
        <script>customElements.define("\(name)", class extends HTMLElement { connectedCallback() { this.attachShadow({ mode: "open" }).innerHTML = `\(html)`; } })</script>
        """
    }

    /// 1つの部品が文字でない物を答えても、ページの残りは読む
    func testAPartAnsweringSomethingOddDoesNotHideThePage() async throws {
        var read = try await outline("<form><input type=hidden name=id value=5>残り3室</form>")
        XCTAssertEqual(read, ["staticText 残り3室"])
        read = try await outline("<div role=slider id=s style='width:200px;height:20px'></div><p>本文</p>", script: "s.value = 5")
        XCTAssertEqual(read, ["slider  #s =5", "staticText 本文"])
        read = try await outline("<div role=textbox id=s>書いた</div><p>本文</p>", script: "s.value = { a: 1 }")
        XCTAssertEqual(read, ["textField  #s =書いた", "staticText 本文"])
    }

    /// 透明な枠の中は見えていない。触れる欄だけは残す
    func testATransparentDialogIsNotOnTheScreen() async throws {
        let dialog = "<h2>ログイン画面</h2><input id=name><button>ログインする</button></div>"
        var read = try await outline("<p>本文</p><div style='position:fixed;inset:0;opacity:0;pointer-events:none'>" + dialog)
        XCTAssertEqual(read, ["staticText 本文"])
        read = try await outline("<div style='position:relative;width:200px;height:40px'><span style='position:absolute;inset:0'>写真を選ぶ</span>"
            + "<div style='position:absolute;inset:0;opacity:0'><input type=file id=f style='width:200px;height:40px'><b>隠れ</b></div></div>")
        XCTAssertEqual(read, ["staticText 写真を選ぶ", "button  #f"])
        read = try await outline("<ul style='visibility:hidden'><li>見えない</li><li style='visibility:visible'>見える</li></ul>")
        XCTAssertEqual(read, ["staticText 見える"])
    }

    func testPagesBuiltFromWebComponentsReadAsDrawn() async throws {
        var read = try await outline("<my-app></my-app>" + shadow("my-app", """
        <p>裏の文章</p><button>裏</button><div style="position:fixed;inset:0;background:#fff"><p style="margin-top:300px">手前</p></div>
        """))
        XCTAssertEqual(read, ["staticText 手前"])
        read = try await outline("<my-chip>朝食付き</my-chip>" + shadow("my-chip", """
        <div style="display:flex"><svg width=20 height=20><circle r=9 cx=10 cy=10 /></svg><slot></slot></div>
        """))
        XCTAssertEqual(read, ["staticText 朝食付き"])
        read = try await outline("<my-pair>設定</my-pair>" + shadow("my-pair", "<div style=\"display:flex;gap:20px\"><slot></slot><b>右</b></div>"))
        XCTAssertEqual(read, ["staticText 設定", "staticText 右"])
        read = try await outline("<div style='display:flex'><div style='display:contents'>合計金額</div><button>押す</button></div>")
        XCTAssertEqual(read, ["staticText 合計金額", "button 押す"])
    }

    /// 役割だけを付けた枠の中に見えている文字・本物の欄
    func testTextInsideAnAriaPartIsStillThere() async throws {
        var read = try await outline("<div role=progressbar aria-valuenow=25>12件中3件完了</div><div role=img aria-label=評価><span>4.5点</span></div>")
        XCTAssertEqual(read, ["progress  =25%", "  staticText 12件中3件完了", "image 評価", "  staticText 4.5点"])
        read = try await outline("<div role=searchbox aria-label=検索><input id=q></div>")
        XCTAssertEqual(read, ["textField  #q"])
        read = try await outline("<button aria-label=お気に入りに追加><svg width=20 height=20></svg> 保存</button><button><svg width=20 height=20></svg> 普通</button>")
        XCTAssertEqual(read, ["button お気に入りに追加", "  staticText 保存", "button 普通"])
        read = try await outline("<video controls width=200 height=100>対応していません</video><canvas width=100 height=50>代わり</canvas><p>本文</p>")
        XCTAssertEqual(read, ["staticText 本文"])
    }

    /// 直に書いた文の端に置いた、囲みのある箱(ボタン・札)は文と別の要素。まとめると、見えている文に `notExist` が成功する
    func testABoxAtTheEndOfASentenceIsAnotherElement() async throws {
        let style = "<style>.b{display:inline-block;border:1px solid;background:#eee} .y::before{content:'¥'}</style>"
        for (body, expected) in [
            ("<div>素泊まりプラン。<br><div id=c class=b style='cursor:pointer'>取り消す</div></div>", ["staticText 素泊まりプラン。", "button 取り消す #c"]),
            ("<p>京都の宿 <span class=b>新着</span> <span class=b>人気</span></p>", ["staticText 京都の宿", "staticText 新着", "staticText 人気"]),
            ("<p>上の文<br><span class=b>箱</span><br>下の文</p>", ["staticText 上の文", "staticText 箱", "staticText 下の文"]),
            ("<p><span>素泊まり<br><span class=b>取り消す</span></span></p>", ["staticText 素泊まり", "staticText 取り消す"]),
            ("<p>残り3室 <a href=# class=b>予約</a></p>", ["staticText 残り3室", "link 予約", "  staticText 予約"]),
            ("<p class=y>8,800 <span class=b>税込</span></p>", ["staticText ¥8,800", "staticText 税込"]),
            // 全体を1つとして指せる物は、全体も残す
            ("<p id=price>12,000円 <span class=b>税込</span></p>", ["staticText 12,000円 税込 #price", "  staticText 12,000円", "  staticText 税込"]),
            ("<div class=b style='cursor:pointer'>宿A <span class=b>新着</span></div>", ["button 宿A 新着", "  staticText 宿A", "  staticText 新着"])] {
            let read = try await outline(style + body)
            XCTAssertEqual(read, expected, body)
        }
    }

    /// 反例: 文の途中の箱・行内に流れる背景・文字の形に切り抜いた背景・囲みの無い箱・改行だけでは分けない(書式の違う部分と行は、全体を残したまま子に足す)。欄の名前も分けない
    func testDecorationInsideASentenceDoesNotSplitIt() async throws {
        let style = "<style>.b{display:inline-block;border:1px solid;background:#eee}</style>"
        for (body, expected) in [
            ("<p>保存は <kbd class=b>Ctrl</kbd> <kbd class=b>S</kbd> を押します</p>", ["staticText 保存は Ctrl S を押します", "  staticText Ctrl", "  staticText S"]),
            ("<p>実行するのは <code style='background:#eee;border:1px solid'>npm ci</code></p>", ["staticText 実行するのは npm ci", "  staticText npm ci"]),
            ("<p>旅を <span style='display:inline-block;background-image:linear-gradient(red,blue);-webkit-background-clip:text'>もっと</span></p>", ["staticText 旅を もっと"]),
            ("<p>合計 <span style='display:inline-block'>3室</span></p>", ["staticText 合計 3室"]),
            ("<style>.u::after{content:'円'}</style><p>8,800<span class=u></span></p>", ["staticText 8,800円"]),
            ("<p>上<br>下は <b>太字</b></p>", ["staticText 上 下は 太字", "  staticText 上", "  staticText 下は 太字", "    staticText 太字"]),
            ("<p>続けると <a href=# class=b>規約</a> に同意</p>", ["staticText 続けると 規約 に同意", "  link 規約", "    staticText 規約"]),
            ("<label for=n>氏名 <span class=b>必須</span></label><input id=n>", ["staticText 氏名 必須", "textField 氏名 必須 #n"])] {
            let read = try await outline(style + body)
            XCTAssertEqual(read, expected, body)
        }
    }

    /// 文の端の札を分けても、CSS で足した続きの文字は残る(札の外が空白だけの形も)
    func testCSSTextSurvivesABadgeAtTheEdge() async throws {
        let style = "<style>.b{display:inline-block;border:1px solid;background:#eee}.a::after{content:'円'}.y::before{content:'¥'}</style>"
        for (body, expected) in [("<p class=a>1,200 <span class=b>税込</span></p>", "staticText 1,200 円"),
                                 ("<p class=a>1,200 <span class=b>税込</span> </p>", "staticText 1,200 円"),
                                 ("<p class=y><span class=b>特価</span> 980</p>", "staticText ¥ 980")] {
            let read = try await outline(style + body)
            XCTAssertTrue(read.contains(expected), "\(body): \(read)")
        }
    }

    /// CSS で足した札は、どの部品に付いていても1つの文字として出す
    func testABadgeDrawnByCSSIsReadOnAnyPart() async throws {
        let read = try await outline("<style>.r::after{content:'必須';color:#fff;background:red}</style><label class=r>氏名 <input></label><br>"
            + "<button class=r>送信</button><br><span class=r></span><h3 class=r><a href=#>詳細</a></h3>")
        XCTAssertEqual(read.filter { $0.hasSuffix("staticText 必須") }.count, 4, "\(read)")
        XCTAssertTrue(read.contains("textField 氏名") && read.contains("button 送信"), "\(read)")
    }

    /// 触れたときだけ出る吹き出しは見えていない
    func testAHiddenTooltipDrawnByCSSIsNotRead() async throws {
        for hidden in ["opacity:0", "transform:scale(0);position:absolute", "font-size:0", "visibility:hidden"] {
            let read = try await outline("<style>.t::after{content:'満室です';color:#fff;background:red;\(hidden)}</style><button class=t>空室</button>")
            XCTAssertEqual(read, ["button 空室"], hidden)
        }
    }

    /// 背景の透明な欄の下に描いた名前は見えている
    func testANameUnderATransparentFieldIsRead() async throws {
        func field(_ background: String) async throws -> [String] {
            try await outline("<div style='position:relative;height:40px'><label for=n style='position:absolute;left:8px;top:8px'>氏名</label>"
                + "<input id=n style='position:relative;width:200px;height:40px;background:\(background)'></div>")
        }
        var read = try await field("transparent")
        XCTAssertEqual(read, ["staticText 氏名", "textField 氏名 #n"])
        read = try await field("#fff")
        XCTAssertFalse(read.contains("staticText 氏名"))
    }

    /// 自分で押せる文字と同じ名前の欄が別にあれば、文字はボタン(欄の名前と読むと、離れた欄を押す)。欄に結び付けた名前は文字のまま
    func testAPressableTextIsNotTheNameOfAnUnrelatedField() async throws {
        let select = "<select aria-label=並び順><option>安い</select>"
        var read = try await outline("<p><span style='cursor:pointer'>並び順</span></p>" + select)
        XCTAssertEqual(read, ["button 並び順", "picker 並び順 =安い"])
        read = try await outline("<p><span style='cursor:pointer'>絞り込み</span></p>" + select)
        XCTAssertEqual(read.first, "staticText 絞り込み")
        read = try await outline("<p><span id=s style='cursor:pointer'>並び順</span></p><select aria-labelledby=s><option>安い</select>")
        XCTAssertEqual(read.first, "staticText 並び順 #s")
    }

    /// 隠したチェックに label が2つあっても、部品は1つ
    func testAHiddenCheckBoxWithTwoLabelsIsOnePart() async throws {
        let read = try await outline("<style>#a{position:absolute;width:2px;height:2px;clip:rect(0,0,0,0)}</style><input type=checkbox id=a>"
            + "<label for=a><svg width=24 height=24><rect width=24 height=24 /></svg></label><label for=a>朝食付き</label>")
        XCTAssertEqual(read, ["checkBox 朝食付き #a =0", "staticText 朝食付き"])
    }

    /// 背景を `::before` で塗った、貼り付く帯の裏
    func testABandPaintedByAPseudoElementHidesWhatIsBehind() async throws {
        let read = try await outline("<style>.h{position:sticky;top:0;z-index:5;height:60px} .h::before{content:'';position:absolute;inset:0;background:#fff;z-index:-1}</style>"
            + "<div class=h>帯</div>" + (0..<60).map { "<p style='margin:0;height:30px'>行\($0)</p>" }.joined(), script: "scrollTo(0, 300)")
        XCTAssertEqual(Array(read.prefix(2)), ["staticText 帯", "staticText 行9"])
    }

    /// 計測用の見えない別オリジンの iframe は、画面の欠けとして数えない(1つあるだけで覆いの確かめがページ全体で止まる)
    func testOnlyDrawnUnreadableFramesAreCounted() async throws {
        func note(_ style: String) async throws -> String? {
            let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 700))
            let loaded = Loaded()
            web.navigationDelegate = loaded
            await withCheckedContinuation { c in
                loaded.done = { c.resume() }
                web.loadHTMLString("<!doctype html><body><p>文</p><iframe sandbox style='\(style)' srcdoc='<p>中</p>'></iframe>", baseURL: nil)
            }
            let json = try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String
            return WebViewDOM.payloadNote(try JSONDecoder().decode(WebViewDOM.Payload.self, from: Data(try XCTUnwrap(json).utf8)))
        }
        let drawn = try await note("width:200px;height:100px")
        XCTAssertTrue(drawn?.contains("1 cross-origin iframe") == true, drawn ?? "nil")
        for style in ["width:0;height:0;border:0", "display:none", "width:200px;height:100px;visibility:hidden",
                      "width:200px;height:100px;opacity:0", "width:200px;height:100px;position:absolute;left:-9999px"] {
            let hidden = try await note(style)
            XCTAssertNil(hidden, style)
        }
    }

    /// 縮めた iframe は、描かれている大きさと位置で出す
    func testAScaledFrameReportsWhatIsDrawn() async throws {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 800)), loaded = Loaded()
        web.navigationDelegate = loaded
        await withCheckedContinuation { next in
            loaded.done = { next.resume() }
            web.loadHTMLString("<!doctype html><body style='margin:0'><iframe style='border:0;width:300px;height:200px;transform:scale(.5);transform-origin:0 0'"
                + " srcdoc=\"<body style='margin:0'><button style='width:120px;height:40px;margin:20px'>中</button>\"></iframe>", baseURL: nil)
        }
        let raw = try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String
        let payload = try WebViewDOM.decode(XCTUnwrap(raw))
        let button = try XCTUnwrap(payload.nodes?.first { $0.role == "button" })
        XCTAssertEqual([button.x, button.y, button.width, button.height], [10, 10, 60, 20])
    }

    /// 横の棚の半分より多く隠れたカードは、詰める前の枠も出す(iframe の中は外側の座標で)。中心の見えるカードは詰めない = 載せない
    func testATrimmedCardCarriesItsFullFrame() async throws {
        func cards(_ html: String) async throws -> [String: WebViewDOM.Node] {
            let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 800)), loaded = Loaded()
            web.navigationDelegate = loaded
            await withCheckedContinuation { next in
                loaded.done = { next.resume() }
                web.loadHTMLString("<!doctype html><body style='margin:0'>" + html, baseURL: nil)
            }
            let raw = try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String
            let nodes = try WebViewDOM.decode(XCTUnwrap(raw)).nodes ?? []
            return Dictionary(nodes.filter { $0.role == "button" }.map { ($0.label ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        }
        func shelf(_ gap: Int) -> String {
            "<div style='width:300px;height:60px;overflow-x:auto;display:flex'>"
                + "<button style='flex:none;width:\(gap)px;height:40px;margin:0'>前</button><button style='flex:none;width:200px;height:40px;margin:0'>次</button>"
                + "<button style='flex:none;width:200px;height:40px;margin:0'>後</button></div>"
        }
        var read = try await cards(shelf(220))
        XCTAssertEqual(read["次"].map { [$0.x, $0.width] }, [220, 80])
        XCTAssertEqual(read["次"]?.whole.map { [$0.x, $0.width] }, [220, 200])
        XCTAssertNil(read["前"]?.whole)
        read = try await cards(shelf(180))
        XCTAssertEqual(read["次"].map { [$0.x, $0.width] }, [180, 200], "中心が見えている")
        XCTAssertNil(read["次"]?.whole)
        read = try await cards("<iframe style='border:0;width:300px;height:100px;position:absolute;left:50px;top:20px' srcdoc=\"<body style='margin:0'>"
            + shelf(220) + "\"></iframe>")
        XCTAssertEqual(read["次"]?.whole.map { [$0.x, $0.y, $0.width] }, [270, 20, 200])
    }

    /// 中身の高さまで伸ばした iframe は、今見えている所を読む(先頭から数えて上限で打ち切らない)
    func testATallFrameIsReadWhereItIsSeen() async throws {
        let rows = (0..<600).map { "<p style='margin:0;height:40px'>行\($0)</p>" }.joined()
        let read = try await outline("<iframe style='width:100%;border:0;height:24100px' srcdoc=\"\(rows)\"></iframe>", script: "scrollTo(0, 20000)")
        XCTAssertTrue(read.contains("staticText 行505"), "\(read.prefix(3))")
        XCTAssertLessThan(read.count, 30)
    }

    /// 押した欄へ焦点が移ったかを、枠でなく要素で答える(in-app の type / clearInput が前の欄へ書かないための確かめ)
    func testTheFocusIsAskedOfTheTappedField() async throws {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 800)), loaded = Loaded()
        web.navigationDelegate = loaded
        let field = "position:absolute;left:0;width:200px;height:40px;box-sizing:border-box;margin:0"
        await withCheckedContinuation { next in
            loaded.done = { next.resume() }
            web.loadHTMLString("""
                <!doctype html><body style='margin:0;height:3000px'><input id=a style='\(field);top:0'><input id=b style='\(field);top:50px'>
                <label for=b style='position:absolute;left:0;top:100px;width:200px;height:40px'>名前</label>
                <input id=hidden style='position:absolute;left:300px;top:0;width:1px;height:1px;border:0;padding:0'>
                <div id=host style='position:absolute;left:0;top:150px'></div>
                <iframe id=f style='position:absolute;left:0;top:200px;width:300px;height:60px;border:0'
                  srcdoc="<body style='margin:0'><input id=c style='\(field);top:0'>"></iframe>
                <input id=over style='\(field);top:0;z-index:1;display:none'>
                <div style='position:absolute;left:0;top:300px'><div id=box role=textbox tabindex=0 style='width:200px;height:40px'></div>
                  <input id=inside style='opacity:0;width:200px;height:20px'></div>
                <iframe id=g style='position:absolute;left:0;top:400px;width:400px;height:200px;border:0;padding:80px 0 0 0;transform:scale(0.5);transform-origin:0 0'
                  srcdoc="<body style='margin:0'><input id=p style='\(field);top:0'><input id=q style='\(field);top:50px'>"></iframe>
                <iframe id=e style='position:absolute;left:0;top:520px;width:300px;height:60px;border:0' srcdoc="<body contenteditable style='margin:0;height:60px'>本文"></iframe>
                <label style='position:absolute;left:0;top:600px;width:200px;height:90px'>電話<input id=t1 style='\(field);top:0'><input id=t2 style='\(field);top:50px'></label>
                <form><input id=otp name=otp style='position:absolute;left:300px;top:20px;opacity:0'>
                  <input id=who name=who style='\(field);top:700px'><div style='position:absolute;left:0;top:700px;width:30px;height:40px'>〒</div></form>
                <script>host.attachShadow({mode:'open'}).innerHTML = "<input id=d style='width:200px;height:40px'>"</script>
                """, baseURL: nil)
        }
        func js(_ script: String) async throws -> String? { try await web.evaluateJavaScript(script) as? String }
        /// `before` の後に y を押す所として覚え、`after` の後の答え
        func answer(y: Double, before: String, after: String, scrolled: Double = 0, inset: Double = 0) async throws -> String? {
            _ = try await js("document.activeElement && document.activeElement.blur(); \(before); scrollTo(0, \(scrolled)); ''")
            // 送った後・上に覆いのある WebView でも同じ欄を指す(localRect + contentOrigin の逆)
            let marked = try await js(WebViewDOM.markFocusTargetJavaScript(x: 20, y: y - scrolled + inset, zoomScale: 1, contentOffsetX: 0, contentOffsetY: scrolled - inset))
            XCTAssertEqual(marked, "marked")
            _ = try await js("\(after); ''")
            return try await js(WebViewDOM.focusMovedJavaScript)
        }
        for (name, y, before, after, expected) in [
            ("前の欄のまま", 70.0, "a.focus()", "", "elsewhere"), ("どこにも無い", 70, "", "", "elsewhere"),
            ("移った", 70, "a.focus()", "b.focus()", "moved"), ("もともとその欄", 70, "b.focus()", "", "moved"),
            ("移った後にページが動いた", 70, "a.focus()", "b.focus(); scrollTo(0, 500)", "moved"),
            ("動いただけ", 70, "a.focus()", "scrollTo(0, 50)", "elsewhere"),
            ("名前を押す", 120, "a.focus()", "b.focus()", "moved"), ("名前を押す・もともとその欄", 120, "b.focus()", "", "moved"),
            ("隠れた欄へ回す部品", 70, "a.focus()", "document.getElementById('hidden').focus()", "moved"),
            ("shadow の中", 170, "a.focus()", "host.shadowRoot.getElementById('d').focus()", "moved"),
            ("shadow の中・前の欄のまま", 170, "a.focus()", "", "elsewhere"),
            ("押した欄より先に、別の shadow の欄に着いた", 70, "", "host.shadowRoot.getElementById('d').focus()", "elsewhere"),
            ("押した欄より先に、別の iframe の欄に着いた", 170, "", "f.contentDocument.getElementById('c').focus()", "elsewhere"),
            ("iframe の中", 220, "a.focus()", "f.contentDocument.getElementById('c').focus()", "moved"),
            ("iframe の中・前の欄のまま", 220, "a.focus()", "", "elsewhere"),
            // 前の欄に重なって開いた別の欄(検索を押すと同じ所に開く検索の欄)
            ("重なって開いた欄・まだ前の欄", 20, "a.focus(); over.style.display = 'block'", "", "elsewhere"),
            ("重なって開いた欄へ移った", 20, "a.focus()", "over.focus()", "moved"),
            ("見えている別の欄へ移った", 70, "over.style.display = 'none'; ''", "a.focus()", "elsewhere"),
            ("押すと別の所に開いた欄", 70, "a.focus()", "over.style.cssText += ';display:block;top:20px'; over.focus()", "moved"),
            ("1つの名前に2つの欄・まだ1つ目", 670, "over.style.display = 'none'; t1.focus()", "", "elsewhere"),
            ("1つの名前に2つの欄・移った", 670, "t1.focus()", "t2.focus()", "moved"),
            ("見えない前の欄と同じフォーム", 720, "otp.focus()", "", "elsewhere"),
            ("欄に重なる飾り・もともとその欄", 720, "who.focus()", "", "moved"),
            ("欄に重なる飾り・見えている別の欄", 720, "a.focus()", "b.focus()", "elsewhere"),
            ("編集できる body", 550, "a.focus()", "e.contentDocument.hasFocus = () => true; e.focus(); e.contentDocument.body.focus()", "moved"),
            ("編集できる body・まだ前の欄", 550, "a.focus()", "", "elsewhere"),
            ("div の欄を先に押してある", 320, "inside.focus()", "", "moved"),
            ("div の欄・まだ前の欄", 320, "a.focus()", "", "elsewhere"),
            // 縮めて描いた、余白のある iframe: 下の欄の中心は 400 + (80 + 70) / 2
            ("縮めた iframe・まだ中の前の欄", 475, "g.contentDocument.getElementById('p').focus()", "", "elsewhere"),
            ("縮めた iframe・もともとその欄", 475, "g.contentDocument.getElementById('q').focus()", "", "moved"),
            ("打てない枠にある", 70, "a.focus()", "document.body.tabIndex = -1; host.tabIndex = -1; host.focus()", "elsewhere"),
            ("押すと作り直す欄・まだ前の欄", 70, "a.focus()", "window.b2 = b.cloneNode(); b.replaceWith(b2)", "elsewhere"),
            ("作り直した欄へ移った", 70, "a.focus()", "window.b3 = b2.cloneNode(); b2.replaceWith(b3); b3.focus()", "moved")] {
            let got = try await answer(y: y, before: before, after: after)
            XCTAssertEqual(got, expected, name)
        }
        for (scrolled, inset) in [(25.0, 0.0), (0, 62), (25, 62)]   // 換算を外すと、どの欄も名前も無い所に当たる送り
         {
            let kept = try await answer(y: 70, before: "a.focus()", after: "", scrolled: scrolled, inset: inset)
            XCTAssertEqual(kept, "elsewhere", "\(scrolled) \(inset)")
            let there = try await answer(y: 70, before: "b3.focus()", after: "", scrolled: scrolled, inset: inset)
            XCTAssertEqual(there, "moved", "\(scrolled) \(inset)")
        }
        let reborn = try await answer(y: 720, before: "otp.focus()", after: "document.forms[0].innerHTML += ''; document.getElementById('otp').focus()")
        XCTAssertEqual(reborn, "elsewhere", "欄を丸ごと作り直して前の欄へ焦点を戻した")
        // 隠れた欄へ回す部品の2手目: 焦点は動かないが、前に同じ所を押して着いた欄
        let hidden = "document.getElementById('hidden').focus()"
        let first = try await answer(y: 70, before: "a.focus()", after: hidden)
        let second = try await js(WebViewDOM.markFocusTargetJavaScript(x: 20, y: 70, zoomScale: 1, contentOffsetX: 0, contentOffsetY: 0))
        let third = try await js(WebViewDOM.focusMovedJavaScript)
        XCTAssertEqual([first, second, third], ["moved", "marked", "moved"])
        // 覚えた後にページが変わった
        _ = try await js("delete window.__fleetestFocus; ''")
        let lost = try await js(WebViewDOM.focusMovedJavaScript)
        XCTAssertEqual(lost, "unknown")
    }
}
