// WebView の DOM 走査 JS(`WebViewDOM.javaScript`)を**実際に評価して**可視判定を固定する。
//
// 他のテスト(WebViewDOMSnapshotTests)は JSON の写像と座標変換だけを守っており、JS 本体は
// 「文字列に elementFromPoint が入っているか」しか見ていない。可視判定の規則はこのファイルの
// 唯一の砦で、破ると**実機でしか出ない取りこぼし**になる(witness: E2E-CMP
// `WebViewの中身を操作できること.S0010` —— ページがスクロールして上端に半分残った入力欄が
// 木から丸ごと落ち、5回中4回赤くなった)。
//
// DOM は JavaScriptCore に無いので、**JS が実際に触る API だけ**を持つ最小の stub を置く
// (getBoundingClientRect / getComputedStyle / elementFromPoint / TreeWalker / 属性)。
// stub は「後に書いた要素が手前」= 文書順の後勝ちで elementFromPoint を解決する。

import XCTest
import JavaScriptCore
@testable import FTCore

final class WebViewDOMVisibilityTests: XCTestCase {

    // MARK: - 実行ハーネス

    /// `spec`(JS のオブジェクトリテラル)を body に見立てて本番 JS を走らせ、写した Payload を返す。
    private func scan(body spec: String,
                      root: String = "{ tag: \"html\", rect: { left: 0, top: 0, width: 402, height: 650 } }",
                      viewport: (width: Double, height: Double) = (402, 650),
                      offset: (left: Double, top: Double) = (0, 0),
                      scrollY: Double = 0,
                      reportedOffsetTop: Double? = nil,
                      animations: String = "",
                      file: StaticString = #filePath, line: UInt = #line) throws -> WebViewDOM.Payload {
        let context = try XCTUnwrap(JSContext(), file: file, line: line)
        var failure: String?
        context.exceptionHandler = { _, exception in
            failure = exception?.toString() ?? "unknown JS exception"
        }
        context.evaluateScript(Self.domStub)
        context.evaluateScript("""
        document.body = new El(\(spec), null);
        document.documentElement = new El(\(root), null);
        window.visualViewport.width = \(viewport.width);
        window.visualViewport.height = \(viewport.height);
        window.visualViewport.offsetLeft = \(offset.left);
        window.visualViewport.offsetTop = \(offset.top);
        window.visualViewport.pageLeft = window.scrollX + \(offset.left);
        window.scrollY = \(scrollY);
        window.visualViewport.pageTop = window.scrollY + \(offset.top);
        \(reportedOffsetTop.map { "window.visualViewport.offsetTop = \($0);" } ?? "")
        \(animations)
        """)
        let value = context.evaluateScript(WebViewDOM.javaScript)
        if let failure { XCTFail("JS 例外: \(failure)", file: file, line: line) }
        let json = try XCTUnwrap(value?.toString(), file: file, line: line)
        let payload = try WebViewDOM.decode(json)
        XCTAssertNil(payload.error, "JS が error を返した: \(payload.error ?? "")", file: file, line: line)
        XCTAssertEqual(payload.unread, 0, "読んでいる途中で例外になった部品がある", file: file, line: line)
        return payload
    }

    private func node(_ payload: WebViewDOM.Payload, id: String) -> WebViewDOM.Node? {
        payload.nodes?.first { $0.identifier == id }
    }

    // MARK: - 可視ビューポートの原点

    /// iOS の WebKit はキーボード表示中に `visualViewport.offsetTop` を `pageTop − scrollY` と食い違えて返す
    /// (実測 iOS 27.2: scrollY=11・pageTop=10.66・offsetTop=10.66)。offsetTop を引くと枠が 11pt 上へずれ、
    /// 見える範囲の下端も 11pt 下へずれる。原点は page − scroll から導く
    func testViewportOriginIgnoresWebKitOffsetTopWhileTheKeyboardIsUp() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: -11, width: 402, height: 2960 }, children: [
          { tag: "button", id: "transform", text: "変形", rect: { left: 76, top: 324.7, width: 97.5, height: 44 } },
          { tag: "button", id: "below", text: "下", rect: { left: 16, top: 330, width: 50, height: 44 } } ] }
        """, viewport: (402, 328), offset: (0, -0.34), scrollY: 11, reportedOffsetTop: 10.66)
        let viewport = try XCTUnwrap(payload.viewport)
        XCTAssertEqual(viewport.offsetTop, -0.34, accuracy: 0.001)
        let transform = try XCTUnwrap(node(payload, id: "transform"))
        let local = WebViewDOM.localRect(transform, viewport: viewport)
        XCTAssertEqual(local.y, 325.04, accuracy: 0.01, "getBoundingClientRect は scroll 後の座標 = 送りの量を2回引かない")
        XCTAssertNil(node(payload, id: "below"), "可視ビューポートの下端(327.66)より下から始まる要素は見えていない")
    }

    /// 拡大もキーボードも無いのに可視ビューポートがずれているときだけ立つ(どちらかがあれば、ずれは正当)
    func testFixedElementsAreBehindOnlyWithoutZoomOrKeyboard() throws {
        func behind(offset: Double, height: Double = 650, more: String = "") throws -> Bool? {
            try scan(body: "{ tag: \"body\", rect: { left: 0, top: 0, width: 402, height: 2000 }, children: [] }",
                     viewport: (402, height), reportedOffsetTop: offset,
                     animations: "window.innerWidth = 402; window.innerHeight = 650; \(more)").viewport?.fixedBehind
        }
        XCTAssertEqual(try behind(offset: 620), true)
        XCTAssertEqual(try behind(offset: -620), true)
        XCTAssertEqual(try behind(offset: 1), false, "端数の 1px")
        XCTAssertEqual(try behind(offset: 620, height: 328), false, "キーボードが出ている")
        XCTAssertEqual(try behind(offset: 620, more: "window.visualViewport.scale = 2;"), false, "ピンチで拡大している")
    }

    /// カード(overflow: hidden)の中の文字が画面の下端で切れても、枠は元のまま(詰めると、探索が見切れと読まずに送らない)。
    /// カードの縁で切れた物は、見えている部分を枠にする
    func testOnlyInnerCutsTrimTheFrame() throws {
        func frame(cardHeight: Int) throws -> WebViewDOM.Node? {
            node(try scan(body: """
            { tag: "body", rect: { left: 0, top: 0, width: 402, height: 2000 }, children: [
              { tag: "div", overflowX: "hidden", overflowY: "hidden", rect: { left: 16, top: 500, width: 370, height: \(cardHeight) },
                children: [ { tag: "button", id: "name", text: "京都旅館 01", rect: { left: 32, top: 640, width: 338, height: 30 } } ] } ] }
            """), id: "name")
        }
        let atScreenEdge = try XCTUnwrap(frame(cardHeight: 320))
        XCTAssertEqual(atScreenEdge.height, 30, "画面の下端(650)で切れている")
        XCTAssertNil(atScreenEdge.whole, "詰めていない要素には載せない")
        let atCardEdge = try XCTUnwrap(frame(cardHeight: 148))
        XCTAssertEqual(atCardEdge.height, 8, "カードの下端(648)で切れている")
        XCTAssertEqual(atCardEdge.whole?.y, 640)
        XCTAssertEqual(atCardEdge.whole?.height, 30, "詰める前の枠を残す")
        // 横に切れた物は横だけを詰める(画面の下端で縦に切れていることは残る)
        let both = try XCTUnwrap(node(try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 2000 }, children: [
          { tag: "div", overflowX: "hidden", overflowY: "hidden", rect: { left: 16, top: 500, width: 370, height: 320 },
            children: [ { tag: "button", id: "card", text: "金沢", rect: { left: 300, top: 640, width: 200, height: 30 } } ] } ] }
        """), id: "card"))
        XCTAssertEqual(both.width, 86, "棚の右端(386)で切れている")
        XCTAssertEqual(both.height, 30)
        XCTAssertEqual(both.whole.map { [$0.x, $0.width] }, [300, 200])
    }

    // MARK: - テキスト塊の id

    /// インラインの子を持つ段落は1件の staticText に畳むが、**塊自身の id は残す**。落とすと
    /// `<p id="msg">Hello <b>world</b></p>` だけ `#msg` で指せず、子を持たない `<p id="msg">` と書き方が割れる
    /// (a11y 経路の WebView は同じ id を viewIdResourceName に出す)
    func testCollapsedTextBlockKeepsItsID() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "p", id: "msg", text: "Hello ", rect: { left: 16, top: 40, width: 200, height: 20 },
            children: [ { tag: "b", text: "world", display: "inline",
                          rect: { left: 60, top: 40, width: 40, height: 20 } } ] }
        ] }
        """)
        let block = try XCTUnwrap(node(payload, id: "msg"), "畳んだ塊に #msg が無い: \(payload.nodes ?? [])")
        XCTAssertEqual(block.role, "staticText")
        XCTAssertEqual(block.label, "Hello world")
    }

    // MARK: - 文字のまとまり(実際の配置での確かめは E2EZWeb/scripts/probe-dom.swift の表)

    /// 1行の中の要素。文字ごとに左から並べる
    private func outline(_ inner: String, attributes: String = "") throws -> [String] {
        let nodes = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "p", \(attributes) rect: { left: 0, top: 40, width: 402, height: 20 }, children: [ \(inner) ] } ] }
        """).nodes ?? []
        var depths: [Int] = []
        for node in nodes { depths.append(node.host.map { depths[$0] + 1 } ?? 0) }
        return zip(nodes, depths).map { String(repeating: ">", count: $1) + ($0.role == "staticText" ? "" : $0.role + ":") + ($0.label ?? "") }
    }
    private func run(_ text: String, x: Int, width: Int) -> String {
        "{ tag: \"#text\", text: \"\(text)\", rect: { left: \(x), top: 40, width: \(width), height: 20 } }"
    }
    private func span(_ text: String, x: Int, width: Int, _ more: String = "") -> String {
        "{ tag: \"span\", display: \"inline\", text: \"\(text)\", rect: { left: \(x), top: 40, width: \(width), height: 20 }, \(more) }"
    }

    /// 文中のリンクは、文の全体と中のリンクの両方が載る(周りの文が消えていた)
    func testASentenceWithALinkKeepsTheWholeTextAndTheLinkInsideIt() throws {
        let link = "{ tag: \"a\", display: \"inline\", text: \"規約\", attrs: { href: \"#\" }, rect: { left: 50, top: 40, width: 40, height: 20 } }"
        XCTAssertEqual(try outline("\(run("詳しくは", x: 0, width: 50)), \(link), \(run("を見る", x: 90, width: 40))"),
                       ["詳しくは規約を見る", ">link:規約", ">>規約"])
    }

    /// 文の途中の飾りは、文の全体を残したまま、部分の印を付けた子として載せる(印が無いと、選ぶ・数える側が別に出た表示と取り違える)
    func testDecorationInsideASentenceIsAMarkedPart() throws {
        let inner = "\(span("完了", x: 0, width: 40, "fontWeight: \"700\"")), \(run("までお待ちください", x: 40, width: 100))"
        XCTAssertEqual(try outline(inner), ["完了までお待ちください", ">完了"])
        let nodes = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "p", rect: { left: 0, top: 40, width: 402, height: 20 }, children: [ \(inner) ] } ] }
        """).nodes ?? []
        XCTAssertEqual(nodes.filter { $0.part == true }.compactMap(\.label), ["完了"])
    }

    /// 包まれた文字だけの塊は、見た目が同じなら1件・違えば部品ごと
    func testWrappedWordsAreSplitOnlyWhereTheyLookApart() throws {
        let same = "\(span("2026年", x: 0, width: 60)), \(span("2月", x: 60, width: 30))"
        XCTAssertEqual(try outline(same), ["2026年2月"])
        XCTAssertEqual(try outline("\(span("12,000", x: 0, width: 60)), \(span("円", x: 60, width: 30, "color: \"gray\""))"), ["12,000", "円"])
        // 16px の文字で 0.25em = 4px
        XCTAssertEqual(try outline("\(span("前", x: 0, width: 60)), \(span("次", x: 64, width: 30))"), ["前", "次"])
        XCTAssertEqual(try outline("\(span("前", x: 0, width: 60)), \(span("次", x: 63, width: 30))"), ["前次"])
        XCTAssertEqual(try outline("\(span("前", x: 0, width: 60)), \(run(" ", x: 60, width: 4)), \(span("次", x: 64, width: 30))"), ["前 次"])
        XCTAssertEqual(try outline("\(span("前", x: 0, width: 60)), \(span("次", x: 60, width: 30, "id: \"next\""))"), ["前", "次"])
    }

    /// id のある塊は、分けても全体を残す(`#price` に `textIs("12,000円")` と書ける)
    func testASplitBlockWithAnIdKeepsTheWhole() throws {
        XCTAssertEqual(try outline("\(span("12,000", x: 0, width: 60)), \(span("円", x: 60, width: 30, "color: \"gray\""))", attributes: "id: \"price\","),
                       ["12,000円", ">12,000", ">円"])
    }

    /// 押せて囲みのある1行はボタン。囲みだけ・押せるだけは文字のまま。押せる印は受け継いだ子に付けない
    func testAPressableBoxIsAButton() throws {
        func role(_ more: String) throws -> [String] { try outline("{ tag: \"div\", text: \"予約\", rect: { left: 0, top: 40, width: 80, height: 20 }, \(more) }") }
        XCTAssertEqual(try role("cursor: \"pointer\", background: \"rgb(1, 2, 3)\""), ["button:予約"])
        XCTAssertEqual(try role("cursor: \"pointer\", border: \"1px\""), ["button:予約"])
        XCTAssertEqual(try role("cursor: \"pointer\""), ["予約"])
        XCTAssertEqual(try role("background: \"rgb(1, 2, 3)\""), ["予約"])
        XCTAssertEqual(try outline("{ tag: \"div\", text: \"予約\", border: \"1px\", rect: { left: 0, top: 40, width: 80, height: 20 } }",
                                   attributes: "cursor: \"pointer\","), ["予約"])
    }

    /// 折り返したリンクは、全体の矩形の中心が別の文字に落ちるときだけ、一番大きい行を枠にする
    func testAWrappedLinkIsPressedOnItsLargestLine() throws {
        func frame(second: String) throws -> WebViewDOM.Node? {
            try scan(body: """
            { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
              { tag: "a", id: "terms", display: "inline", text: "長いリンク", attrs: { href: "#" },
                rect: { left: 0, top: 40, width: 400, height: 60 },
                lines: [ { left: 300, top: 40, width: 100, height: 20 }, { left: 0, top: 80, width: 60, height: 20 } ] }\(second) ] }
            """).nodes?.first { $0.identifier == "terms" }
        }
        let alone = try XCTUnwrap(try frame(second: ""))
        XCTAssertEqual([alone.x, alone.width], [0, 400])
        let covered = try XCTUnwrap(try frame(second: ", { tag: \"p\", text: \"別\", rect: { left: 150, top: 60, width: 100, height: 20 } }"))
        XCTAssertEqual([covered.x, covered.y, covered.width], [300, 40, 100])
    }

    /// 全面を覆われた一覧の、枠の外へ流れた行は載せない(枠の中の行は手前の物に当たって落ちる)
    func testRowsScrolledOutOfACoveredListAreDropped() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", rect: { left: 0, top: 0, width: 402, height: 500 }, children: [
            { tag: "div", id: "list", overflowY: "auto", scroll: { height: 900, top: 100 }, rect: { left: 0, top: 200, width: 402, height: 300 },
              children: [ { tag: "div", text: "流れた行", rect: { left: 0, top: 120, width: 402, height: 40 } } ] } ] },
          { tag: "div", text: "シート", position: "fixed", rect: { left: 0, top: 200, width: 402, height: 450 } } ] }
        """)
        XCTAssertEqual(payload.nodes?.compactMap(\.label), ["シート"])
    }

    /// 部品は全体の子として1段深く並ぶ
    func testPartsAreChildrenOfTheWholeText() throws {
        let tree = try tree("""
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "p", id: "note", text: "詳しくは", rect: { left: 0, top: 40, width: 200, height: 20 }, children: [
            { tag: "a", display: "inline", text: "規約", attrs: { href: "#" }, rect: { left: 80, top: 40, width: 40, height: 20 } } ] },
          { tag: "p", text: "次", rect: { left: 0, top: 80, width: 200, height: 20 } } ] }
        """)
        XCTAssertEqual(tree.map(\.depth), [1, 2, 3, 1])
        XCTAssertEqual(LocatorResolver.descendants(of: tree[0], in: tree).map(\.type), ["link", "staticText"])
    }

    // MARK: - パスワード欄・ズーム

    /// パスワード欄の値は平文で出さず、文字数ぶんの伏せ字で出す(省くと、打った欄を「空」と読む)。通常の欄は出す
    func testSecureTextFieldValueIsNotEmitted() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "input", id: "pw", rect: { left: 16, top: 40, width: 300, height: 44 },
            attrs: { type: "password" }, value: "s3cre😀" },
          { tag: "input", id: "plain", rect: { left: 16, top: 100, width: 300, height: 44 },
            attrs: { type: "text" }, value: "visible" }
        ] }
        """)
        let pw = try XCTUnwrap(node(payload, id: "pw"))
        XCTAssertEqual(pw.role, "secureTextField")
        XCTAssertEqual(pw.value, "•••••••", "画面と同じ伏せ字(絵文字は2つ = TypedInputVerdict.maskedShortfall の数え方)。平文も「空」も出さない")
        XCTAssertEqual(node(payload, id: "plain")?.value, "visible")
    }

    /// ピンチズーム中の可視範囲は [offset, offset+size]。layout viewport 基準の矩形を width/height だけと
    /// 比べると、右下へ寄せたズームで見えている要素が落ち、見えていない要素が残る
    func testVisibilityRangeFollowsVisualViewportOffset() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 800, height: 1200 }, children: [
          { tag: "button", id: "inView", text: "A", rect: { left: 500, top: 700, width: 60, height: 40 } },
          { tag: "button", id: "leftOfView", text: "B", rect: { left: 10, top: 700, width: 60, height: 40 } }
        ] }
        """, viewport: (200, 300), offset: (450, 650))
        XCTAssertNotNil(node(payload, id: "inView"), "オフセット先の可視範囲の要素が落ちた")
        XCTAssertNil(node(payload, id: "leftOfView"), "可視範囲の外の要素が残った")
    }

    // MARK: - 上端・下端で切れた要素

    /// 見えている部分の中心で当てる —— **これが素の中心に戻ると木から落ちる**(実害の型)。
    /// 上端で 6pt だけ残った入力欄は、素の中心 (y=-16) が viewport の外にある
    func testPartlyVisibleAtTopEdgeIsListed() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "input", id: "wv_input", rect: { left: 16, top: -38, width: 333, height: 44 },
            attrs: { type: "text", placeholder: "WebView 入力", "aria-label": "WebView 入力" },
            value: "hello123" },
          { tag: "button", id: "wv_submit", text: "送信",
            rect: { left: 16, top: 23, width: 49, height: 44 } }
        ] }
        """)
        let input = try XCTUnwrap(node(payload, id: "wv_input"),
                                  "上端で切れた入力欄が木から落ちた(素の中心での判定に戻っている)")
        XCTAssertEqual(input.role, "textField")
        XCTAssertEqual(input.placeholder, "WebView 入力")
        XCTAssertEqual(input.value, "hello123")
        // 矩形は切り取らずそのまま出す(切り出しはホスト側の役目)
        XCTAssertEqual(input.y, -38)
        XCTAssertEqual(input.height, 44)
        XCTAssertNotNil(node(payload, id: "wv_submit"))
    }

    /// 下端でも同じこと(片側だけ直すと横スクロール・下端で同じ穴が残る)
    func testPartlyVisibleAtBottomEdgeIsListed() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "button", id: "wv_fixed", text: "固定ボタン",
            rect: { left: 16, top: 630, width: 97, height: 44 } }
        ] }
        """)
        XCTAssertNotNil(node(payload, id: "wv_fixed"),
                        "下端で切れたボタンが木から落ちた")
    }

    /// 右端で切れた要素(横軸も同じ規則で扱う)
    func testPartlyVisibleAtRightEdgeIsListed() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "button", id: "wv_carousel", text: "次のカード",
            rect: { left: 390, top: 100, width: 200, height: 44 } }
        ] }
        """)
        XCTAssertNotNil(node(payload, id: "wv_carousel"), "右端で切れたボタンが木から落ちた")
    }

    // MARK: - 落とすべきものは落とし続ける(逆向きの変異を殺す)

    /// **完全に画面外**は出さない(「常に出す」変異はここで落ちる)
    func testFullyOffscreenIsNotListed() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "input", id: "wv_above", rect: { left: 16, top: -60, width: 333, height: 44 },
            attrs: { type: "text", placeholder: "上に流れた欄" } },
          { tag: "input", id: "wv_below", rect: { left: 16, top: 700, width: 333, height: 44 },
            attrs: { type: "text", placeholder: "下に流れた欄" } },
          { tag: "button", id: "wv_here", text: "見えている",
            rect: { left: 16, top: 100, width: 97, height: 44 } }
        ] }
        """)
        XCTAssertNil(node(payload, id: "wv_above"), "画面の上へ完全に外れた欄を出した")
        XCTAssertNil(node(payload, id: "wv_below"), "画面の下へ完全に外れた欄を出した")
        XCTAssertNotNil(node(payload, id: "wv_here"))
    }

    /// **別要素に覆われたもの**は出さない = hittable 本来の役目。
    /// 見えている部分の中心へ寄せても、そこが他人に取られていれば落とす
    func testCoveredElementIsNotListed() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "button", id: "wv_behind", text: "背後のボタン",
            rect: { left: 16, top: 100, width: 97, height: 44 } },
          { tag: "div", id: "wv_overlay", text: "覆い",
            rect: { left: 0, top: 0, width: 402, height: 650 } }
        ] }
        """)
        XCTAssertNil(node(payload, id: "wv_behind"), "覆われたボタンを出した")
        XCTAssertNotNil(node(payload, id: "wv_overlay"))
    }

    /// 上端で切れた要素が**さらに覆われている**ときも落とす(寄せた点で判定していることの確認)
    func testPartlyVisibleButCoveredIsNotListed() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "input", id: "wv_input", rect: { left: 16, top: -38, width: 333, height: 44 },
            attrs: { type: "text", placeholder: "WebView 入力" } },
          { tag: "div", id: "wv_overlay", text: "覆い",
            rect: { left: 0, top: 0, width: 402, height: 650 } }
        ] }
        """)
        XCTAssertNil(node(payload, id: "wv_input"), "覆われた入力欄を出した")
    }

    /// display:none / aria-hidden は従来どおりサブツリーごと落ちる(可視判定の他の砦)
    func testHiddenSubtreeIsSkipped() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "wv_hidden", display: "none", rect: { left: 0, top: 0, width: 402, height: 100 },
            children: [ { tag: "button", id: "wv_inside_hidden", text: "隠れたボタン",
                          rect: { left: 16, top: 10, width: 97, height: 44 } } ] },
          { tag: "div", id: "wv_aria", attrs: { "aria-hidden": "true" },
            rect: { left: 0, top: 110, width: 402, height: 100 },
            children: [ { tag: "button", id: "wv_inside_aria", text: "読み上げ対象外",
                          rect: { left: 16, top: 120, width: 97, height: 44 } } ] },
          { tag: "button", id: "wv_visible", text: "見えている",
            rect: { left: 16, top: 300, width: 97, height: 44 } }
        ] }
        """)
        XCTAssertNil(node(payload, id: "wv_inside_hidden"))
        XCTAssertNil(node(payload, id: "wv_inside_aria"))
        XCTAssertNotNil(node(payload, id: "wv_visible"))
    }

    // MARK: - 打ち切りの申告

    /// **文書の末尾が隠れた要素(`<script>` = display:none)なら歩き終えている**。break で抜けて el が残ると
    /// truncated: true を申告し、ホストは「1 要素が上限で落ちた」と言い、notExist は不在を結論できず赤になった
    func testDocumentEndingInAHiddenElementIsNotTruncated() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "button", id: "wv_visible", text: "見えている", rect: { left: 16, top: 30, width: 97, height: 44 } },
          { tag: "script", display: "none", rect: { left: 0, top: 0, width: 0, height: 0 } }
        ] }
        """)
        XCTAssertNotNil(node(payload, id: "wv_visible"))
        XCTAssertEqual(payload.truncated, false)
    }

    /// 末尾が畳んだテキスト塊でも同じ(もう一つの break)
    func testDocumentEndingInATextBlockIsNotTruncated() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "p", id: "msg", text: "Hello ", rect: { left: 16, top: 40, width: 200, height: 20 },
            children: [ { tag: "b", text: "world", display: "inline",
                          rect: { left: 60, top: 40, width: 40, height: 20 } } ] }
        ] }
        """)
        XCTAssertNotNil(node(payload, id: "msg"))
        XCTAssertEqual(payload.truncated, false)
    }

    /// 対照: 上限(400)で本当に打ち切ったときは申告する
    func testHittingTheNodeCapIsTruncated() throws {
        let buttons = (0..<401).map { i in
            "{ tag: \"button\", id: \"b\(i)\", text: \"b\(i)\", rect: { left: \(i % 40 * 10), top: \(i / 40 * 12), width: 8, height: 8 } }"
        }.joined(separator: ",\n")
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [ \(buttons) ] }
        """)
        XCTAssertEqual(payload.nodes?.count, 400)
        XCTAssertEqual(payload.truncated, true)
    }

    // MARK: - 送れる枠

    /// 指で送れる枠は、まだ送れる向きと一緒に載せ、中の要素に包む枠の数を付ける。はみ出していても指で送れない枠(hidden)は載せない
    func testInnerScrollerIsReportedWithTheDirectionsLeft() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "top", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 0, width: 402, height: 100 },
            children: [ { tag: "button", id: "inTop", text: "A", rect: { left: 0, top: 0, width: 80, height: 40 } } ] },
          { tag: "div", id: "end", overflowY: "scroll", scroll: { top: 800, height: 900 }, rect: { left: 0, top: 100, width: 402, height: 100 } },
          { tag: "div", id: "rail", overflowX: "auto", scroll: { left: 50, width: 900 }, rect: { left: 0, top: 200, width: 402, height: 100 } },
          { tag: "div", id: "clipped", overflowY: "hidden", scroll: { height: 900 }, rect: { left: 0, top: 300, width: 402, height: 100 } },
          { tag: "button", id: "outside", text: "B", rect: { left: 0, top: 450, width: 80, height: 40 } } ] }
        """)
        XCTAssertEqual(node(payload, id: "top")?.role, "scroller")
        XCTAssertEqual(node(payload, id: "top")?.scroll, ["down"])
        XCTAssertEqual(node(payload, id: "end")?.scroll, ["up"])
        XCTAssertEqual(node(payload, id: "rail")?.scroll, ["left", "right"])
        XCTAssertNil(node(payload, id: "clipped"))
        XCTAssertEqual(node(payload, id: "inTop")?.within, 0)
        XCTAssertNil(node(payload, id: "outside")?.within)
    }

    /// 枠の中の枠は、外側の枠に切られた残りだけを載せる(指を置ける所)
    func testAnInnerScrollerIsReportedAsItsVisiblePart() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "outer", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 100, width: 402, height: 200 },
            children: [ { tag: "div", id: "inner", overflowY: "auto", scroll: { height: 900 }, rect: { left: 20, top: 60, width: 300, height: 180 } } ] } ] }
        """)
        let inner = try XCTUnwrap(node(payload, id: "inner"))
        XCTAssertEqual([inner.x, inner.y, inner.width, inner.height], [20, 100, 300, 140])
    }

    /// 終わりのある位置の動きの残り時間だけを答える。繰り返す動き・色だけの動き・文字の無い飾りは数えない
    func testTheTimeLeftOfAMovingPartIsReported() throws {
        func moving(_ list: String) throws -> Double? {
            try scan(body: "{ tag: \"body\", rect: { left: 0, top: 0, width: 402, height: 650 } }", animations: """
            function anim(end, now, prop, text, state) { var k = {}; k[prop] = "x"; return { playState: state || "running", playbackRate: 1, currentTime: now,
              effect: { target: { textContent: text }, getComputedTiming: function() { return { endTime: end }; }, getKeyframes: function() { return [k]; } } }; }
            document.getAnimations = function() { return [\(list)]; };
            """).moving
        }
        XCTAssertEqual(try moving("anim(300, 100, 'transform', '朝食つき')"), 200)
        XCTAssertEqual(try moving("anim(300, 100, 'transform', 'a'), anim(400, 100, 'top', 'b')"), 300)
        XCTAssertEqual(try moving("anim(Infinity, 100, 'transform', 'a'), anim(300, 0, 'backgroundColor', 'a'), anim(300, 0, 'width', ''), anim(300, 0, 'top', 'a', 'paused')"), 0)
    }

    func testOnlyAShortMovementIsWaitedFor() throws {
        func delay(_ ms: Double?) throws -> Double? {
            WebViewDOM.rereadDelay(try WebViewDOM.decode("{\"nodes\":[]\(ms.map { ",\"moving\":\($0)" } ?? "")}"))
        }
        XCTAssertEqual(try delay(200), 0.2)
        XCTAssertEqual(try delay(500), 0.5)
        XCTAssertNil(try delay(501))
        XCTAssertNil(try delay(0))
        XCTAssertNil(try delay(nil))
    }

    /// 枠の中に書かれていても position: fixed の要素は枠と一緒に送られず、枠で切られもしない
    func testFixedElementInsideAScrollerIsNotNested() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "area", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 0, width: 402, height: 100 },
            children: [ { tag: "div", id: "bar", position: "fixed", rect: { left: 0, top: 600, width: 402, height: 50 },
                          children: [ { tag: "button", id: "buy", text: "買う", rect: { left: 0, top: 600, width: 80, height: 40 } } ] } ] } ] }
        """)
        XCTAssertNil(node(payload, id: "buy")?.within)
    }

    /// ページ自身の送れる向き。文書の overflow は html が visible なら body から引き継ぐ
    func testPageDirectionsFollowTheDocument() throws {
        let body = "{ tag: \"body\", rect: { left: 0, top: 0, width: 402, height: 650 } }"
        func page(_ scroll: String, body: String) throws -> [String]? {
            try scan(body: body, root: "{ tag: \"html\", rect: { left: 0, top: 0, width: 402, height: 650 }, scroll: \(scroll) }").pageScroll
        }
        XCTAssertEqual(try page("{ height: 2000 }", body: body), ["down"])
        XCTAssertEqual(try page("{ top: 700, height: 2000 }", body: body), ["up", "down"])
        XCTAssertEqual(try page("{ top: 1350, height: 2000 }", body: body), ["up"])
        XCTAssertEqual(try page("{ height: 2000 }", body: "{ tag: \"body\", overflowY: \"hidden\", rect: { left: 0, top: 0, width: 402, height: 650 } }"), [])
    }

    // MARK: - stub

    /// JS が実際に触る DOM API だけの最小実装。**本番 JS は1行も持たない**
    private static let domStub = #"""
    // 子に { tag: "#text", text: …, rect: … } を書くと、要素に包まれていない文字の節になる(rect が無ければ描かれない空白)
    function Txt(spec, parent) {
      this.nodeType = 3; this.data = spec.text || ""; this.textContent = this.data; this.parentElement = parent;
      this._rect = spec.rect;
    }
    function box(r) { return { left: r.left, top: r.top, width: r.width, height: r.height, right: r.left + r.width, bottom: r.top + r.height }; }
    function boxesOf(node) {
      if (node.nodeType === 3) return node._rect ? [box(node._rect)] : [];
      var out = node._lines ? node._lines.map(box) : [];
      if (!node._lines) { node.childNodes.forEach(function (n) { out = out.concat(boxesOf(n)); }); }
      return out;
    }
    function around(r) {
      if (r.length === 0) return { left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0 };
      function edge(pick, name) { return pick.apply(null, r.map(function (b) { return b[name]; })); }
      var left = edge(Math.min, "left"), top = edge(Math.min, "top");
      var right = edge(Math.max, "right"), bottom = edge(Math.max, "bottom");
      return { left: left, top: top, right: right, bottom: bottom, width: right - left, height: bottom - top };
    }

    function El(spec, parent) {
      this.nodeType = 1;
      this.tagName = (spec.tag || "div").toUpperCase();
      this.id = spec.id || "";
      this._attrs = spec.attrs || {};
      this._own = spec.text || "";
      this._rect = spec.rect || { left: 0, top: 0, width: 0, height: 0 };
      this._style = { display: spec.display || "block", contentVisibility: spec.contentVisibility || "visible", willChange: spec.willChange || "auto",
                      visibility: spec.visibility || "visible",
                      position: spec.position || "static", transform: spec.transform || "none",
                      direction: spec.direction || "ltr", writingMode: spec.writingMode || "horizontal-tb",
                      flexDirection: spec.flexDirection || "row", flexWrap: spec.flexWrap || "nowrap",
                      cursor: spec.cursor || (parent ? parent._style.cursor : "auto"),
                      backgroundColor: spec.background || "rgba(0, 0, 0, 0)", backgroundImage: "none",
                      borderTopWidth: spec.border || "0px", borderRightWidth: spec.border || "0px",
                      borderBottomWidth: spec.border || "0px", borderLeftWidth: spec.border || "0px",
                      fontSize: spec.fontSize || (parent ? parent._style.fontSize : "16px"),
                      fontWeight: spec.fontWeight || (parent ? parent._style.fontWeight : "400"),
                      fontStyle: "normal", fontFamily: "serif", color: spec.color || (parent ? parent._style.color : "rgb(0, 0, 0)"),
                      overflowX: spec.overflowX || "visible", overflowY: spec.overflowY || "visible",
                      opacity: spec.opacity || "1", pointerEvents: spec.pointerEvents || "auto", zIndex: spec.zIndex || "auto",
                      textTransform: "none", clipPath: "none" };
      this.offsetWidth = this._rect.width;
      this.offsetHeight = this._rect.height;
      var scroll = spec.scroll || {};
      this.scrollTop = scroll.top || 0;
      this.scrollLeft = scroll.left || 0;
      this.clientHeight = this._rect.height;
      this.clientWidth = this._rect.width;
      this.scrollHeight = scroll.height || this.clientHeight;
      this.scrollWidth = scroll.width || this.clientWidth;
      this.parentElement = parent || null;
      this.matches = function(s) { return s === spec.topLayer || s.split(",").indexOf(this.tagName.toLowerCase()) >= 0; };
      this.children = [];
      this.nextElementSibling = null;
      if (spec.value !== undefined) this.value = spec.value;
      if (spec.disabled) this.disabled = true;
      if (spec.checked !== undefined) this.checked = spec.checked;
      var kids = spec.children || [];
      // `text` は子より前に書かれた、要素に包まれていない文字(枠は要素と同じ)
      this.childNodes = spec.text ? [new Txt({ text: spec.text, rect: this._rect }, this)] : [];
      this._lines = spec.lines;
      for (var i = 0; i < kids.length; i++) {
        var kid = kids[i].tag === "#text" ? new Txt(kids[i], this) : new El(kids[i], this);
        this.childNodes.push(kid);
        if (kid.nodeType === 1) this.children.push(kid);
      }
      for (var j = 0; j + 1 < this.children.length; j++) {
        this.children[j].nextElementSibling = this.children[j + 1];
      }
    }
    El.prototype.getAttribute = function (n) {
      if (n === "id") return this.id || null;
      return this._attrs[n] !== undefined ? this._attrs[n] : null;
    };
    El.prototype.hasAttribute = function (n) { return this._attrs[n] !== undefined; };
    El.prototype.getBoundingClientRect = function () {
      var r = this._rect;
      return { left: r.left, top: r.top, width: r.width, height: r.height,
               right: r.left + r.width, bottom: r.top + r.height };
    };
    El.prototype.getClientRects = function () {
      return this._lines ? this._lines.map(box) : [this.getBoundingClientRect()];
    };
    El.prototype.descendants = function () {
      var out = [];
      for (var i = 0; i < this.children.length; i++) {
        out.push(this.children[i]);
        out = out.concat(this.children[i].descendants());
      }
      return out;
    };
    // 選択子はタグ名の並びと "*" だけ分かる(属性の形は「無い」と答える)
    El.prototype.querySelectorAll = function (s) { return this.descendants().filter(function (e) { return s === "*" || e.matches(s); }); };
    El.prototype.querySelector = function (s) { return this.querySelectorAll(s)[0] || null; };
    El.prototype.closest = function () {
      for (var e = this; e; e = e.parentElement) if (e.getAttribute("aria-disabled") === "true") return e;
      return null;
    };
    El.prototype.getRootNode = function () {
      return { host: null, getElementById: function (id) { return document.body.descendants().filter(function (e) { return e.id === id; })[0] || null; } };
    };
    El.prototype.getElementsByTagName = function () { return this.descendants(); };
    El.prototype.contains = function (other) {
      var n = other;
      while (n) { if (n === this) return true; n = n.parentElement; }
      return false;
    };
    Object.defineProperty(El.prototype, "textContent", {
      get: function () {
        return this.childNodes.map(function (n) { return n.textContent; }).join("");
      }
    });

    var document = {
      readyState: "complete",
      body: null,
      createRange: function () {
        var rects = [], all = [], first = null;
        function reach(n) { return n.nodeType === 3 ? boxesOf(n) : [n.getBoundingClientRect()]; }
        return {
          selectNodeContents: function (el) { rects = boxesOf(el); all = el.nodeType === 3 ? [el] : el.childNodes; },
          setStartBefore: function (n) { first = n; },
          setEndAfter: function (last) {
            var siblings = first.parentElement.childNodes;
            all = siblings.slice(siblings.indexOf(first), siblings.indexOf(last) + 1);
          },
          getClientRects: function () { return rects; },
          getBoundingClientRect: function () {
            return around(all.reduce(function (sum, n) { return sum.concat(reach(n)); }, []));
          }
        };
      },
      querySelectorAll: function () { return []; },
      // 文書順の後勝ち = 後に書いた要素が手前。display:none / visibility:hidden は当たらない。
      // **viewport の外の点には null**(仕様どおり)—— これを省くと「寄せていない点」でも
      // 当たってしまい、寄せを外す変異をテストが素通しする(2026-08-25 に実際に素通しした)
      elementFromPoint: function (x, y) { return document.elementsFromPoint(x, y)[0] || null; },
      elementsFromPoint: function (x, y) {
        var vv = window.visualViewport;
        var ol = vv.pageLeft - window.scrollX, ot = vv.pageTop - window.scrollY;
        if (x < ol || y < ot || x > ol + vv.width || y > ot + vv.height) return [];
        return [document.body].concat(document.body.descendants()).filter(function (e) {
          var r = e.getBoundingClientRect();
          return e._style.display !== "none" && e._style.visibility !== "hidden" && e._style.pointerEvents !== "none"
            && x >= r.left && x <= r.right && y >= r.top && y <= r.bottom;
        }).reverse();
      }
    };

    var window = {
      visualViewport: { offsetLeft: 0, offsetTop: 0, scale: 1, width: 402, height: 650, pageLeft: 0, pageTop: 0 },
      scrollX: 0,
      scrollY: 0,
      getComputedStyle: function (el, side) { return side ? { content: "none" } : el._style; }
    };
    """#

    /// 枠の中に fixed の枠(固定のメニュー)があっても、後に続く本文は自分を包む枠で切られ、メニューの子にならない
    func testContentAfterAFixedScrollerKeepsItsOwnArea() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "app", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 0, width: 402, height: 650 },
            children: [ { tag: "div", id: "nav", position: "fixed", overflowY: "auto", scroll: { height: 900 },
                          rect: { left: 0, top: 0, width: 100, height: 650 },
                          children: [ { tag: "button", id: "item", text: "項目", rect: { left: 0, top: 0, width: 80, height: 40 } } ] },
                        { tag: "button", id: "main", text: "本文", rect: { left: 150, top: 100, width: 80, height: 40 } } ] } ] }
        """)
        let tree = WebViewDOM.elements(payload: payload, webViewFrame: FTRect(x: 0, y: 0, width: 402, height: 650),
                                       density: 1, startingRef: 1)
        let ids = tree.compactMap(\.identifier)
        XCTAssertEqual(ids, ["app", "main", "nav", "item"])
        let main = try XCTUnwrap(tree.first { $0.identifier == "main" })
        XCTAssertEqual(main.frame.x, 150)
        XCTAssertEqual(LocatorResolver.descendants(of: tree[0], in: tree).compactMap(\.identifier), ["main"])
        XCTAssertEqual(LocatorResolver.descendants(of: tree[2], in: tree).compactMap(\.identifier), ["item"])
        XCTAssertEqual(tree.map(\.ref), [1, 2, 3, 4])
    }

    /// 枠が位置指定を持たなければ、中の position: absolute は枠の外を基準に置かれ、枠で切られない(その場に開くメニュー等)
    func testAnAbsoluteElementIsCutOnlyByTheScrollerItIsBasedOn() throws {
        func ids(scrollerPosition: String) throws -> [String] {
            let payload = try scan(body: """
            { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
              { tag: "div", id: "list", position: "\(scrollerPosition)", overflowY: "auto", scroll: { height: 900 },
                rect: { left: 0, top: 0, width: 402, height: 200 },
                children: [ { tag: "div", id: "menu", position: "absolute", rect: { left: 0, top: 300, width: 200, height: 100 },
                              children: [ { tag: "button", id: "item", text: "項目", rect: { left: 0, top: 300, width: 200, height: 40 } } ] },
                            { tag: "button", id: "row", text: "行", rect: { left: 0, top: 20, width: 200, height: 40 } } ] } ] }
            """)
            return WebViewDOM.elements(payload: payload, webViewFrame: FTRect(x: 0, y: 0, width: 402, height: 650),
                                       density: 1, startingRef: 1).compactMap(\.identifier)
        }
        XCTAssertEqual(try ids(scrollerPosition: "static"), ["list", "row", "item"])
        XCTAssertEqual(try ids(scrollerPosition: "relative"), ["list", "row"])
    }

    private func tree(_ body: String) throws -> [ElementInfo] {
        WebViewDOM.elements(payload: try scan(body: body), webViewFrame: FTRect(x: 0, y: 0, width: 402, height: 650),
                            density: 1, startingRef: 1)
    }

    private func ids(under id: String, in tree: [ElementInfo]) throws -> [String] {
        let parent = try XCTUnwrap(tree.first { $0.identifier == id })
        return LocatorResolver.descendants(of: parent, in: tree).compactMap(\.identifier)
    }

    /// 固定のメニューの中の固定の「閉じる」は、後ろの項目の親に読まれない
    func testAFixedElementInsideAFixedScrollerDoesNotTakeTheItemsAfterIt() throws {
        let tree = try tree("""
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "app", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 0, width: 402, height: 650 },
            children: [ { tag: "div", id: "nav", position: "fixed", overflowY: "auto", scroll: { height: 900 },
                          rect: { left: 0, top: 0, width: 100, height: 650 }, children: [
                            { tag: "button", id: "close", position: "fixed", text: "閉じる", rect: { left: 0, top: 0, width: 80, height: 40 } },
                            { tag: "button", id: "item", text: "項目", rect: { left: 0, top: 50, width: 80, height: 40 } } ] } ] } ] }
        """)
        XCTAssertEqual(try ids(under: "nav", in: tree), ["item"])
        XCTAssertEqual(try ids(under: "close", in: tree), [])
    }

    /// 内側の枠を抜けた absolute は基準の箱を持つ外側の枠に属し、その枠で切られる。transform を持つ枠の中の fixed も同じ
    func testAPositionedElementBelongsToTheScrollerItIsBasedOn() throws {
        func sample(top: Int) throws -> [ElementInfo] {
            try tree("""
            { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
              { tag: "div", id: "outer", position: "relative", overflowY: "auto", scroll: { height: 900 },
                rect: { left: 0, top: 0, width: 402, height: 300 }, children: [
                  { tag: "div", id: "inner", overflowX: "auto", scroll: { width: 900 }, rect: { left: 0, top: 0, width: 402, height: 100 },
                    children: [ { tag: "button", id: "abs", position: "absolute", text: "A", rect: { left: 0, top: \(top), width: 80, height: 40 } },
                                { tag: "button", id: "cell", text: "C", rect: { left: 100, top: 10, width: 80, height: 40 } } ] } ] },
              { tag: "div", id: "moved", transform: "matrix(1, 0, 0, 1, 0, 0)", overflowY: "auto", scroll: { height: 900 },
                rect: { left: 0, top: 300, width: 402, height: 100 }, children: [
                  { tag: "button", id: "bar", position: "fixed", text: "B", rect: { left: 0, top: \(top + 300), width: 80, height: 40 } } ] } ] }
            """)
        }
        let shown = try sample(top: 50)
        XCTAssertEqual(try ids(under: "inner", in: shown), ["cell"])
        XCTAssertEqual(try ids(under: "outer", in: shown), ["inner", "cell", "abs"])
        XCTAssertEqual(try ids(under: "moved", in: shown), ["bar"])
        XCTAssertEqual(try sample(top: 310).compactMap(\.identifier), ["outer", "inner", "cell", "moved"])
    }

    /// 文字を直に持つ枠は、枠と文字の2件になる。id は文字の側だけ・文字は枠の中身
    func testAScrollerThatHoldsTextGivesItsIdToTheText() throws {
        let tree = try tree("""
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "pre", id: "log", text: "line", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 0, width: 402, height: 200 } } ] }
        """)
        XCTAssertEqual(tree.filter { $0.identifier == "log" }.map(\.label), ["line"])
        XCTAssertEqual(tree.map(\.depth), [1, 2])
    }

    /// 枠の中の固定のバーは、枠の外で後ろに書かれた(= 手前に描かれる)要素より前に並ぶ
    func testAFixedBarStaysBehindWhatIsWrittenAfterTheScroller() throws {
        let tree = try tree("""
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "app", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
            { tag: "button", id: "cart", position: "fixed", text: "買う", rect: { left: 0, top: 590, width: 402, height: 60 } },
            { tag: "button", id: "row", text: "行", rect: { left: 0, top: 20, width: 402, height: 60 } } ] },
          { tag: "button", id: "chat", position: "fixed", text: "相談", rect: { left: 330, top: 570, width: 60, height: 60 } } ] }
        """)
        XCTAssertEqual(tree.compactMap(\.identifier), ["app", "row", "cart", "chat"])
    }

    /// showModal の中身は、transform を持つ枠の中に書かれていても枠で切られない
    func testAModalDialogIsNotCutByTheScrollerItIsWrittenIn() throws {
        let tree = try tree("""
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "app", transform: "matrix(1, 0, 0, 1, 0, 0)", overflowY: "auto", scroll: { height: 900 },
            rect: { left: 0, top: 350, width: 402, height: 300 }, children: [
            { tag: "dialog", topLayer: ":modal", position: "fixed", rect: { left: 50, top: 100, width: 300, height: 300 }, children: [
              { tag: "button", id: "ok", text: "OK", rect: { left: 60, top: 200, width: 80, height: 40 } } ] } ] } ] }
        """)
        XCTAssertTrue(tree.contains { $0.identifier == "ok" })
    }

    /// 枠しか読めなかったページは、中身を読めた回として扱わない
    func testAPageWithOnlyAScrollerIsNotUsable() throws {
        let payload = try scan(body: """
        { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
          { tag: "div", id: "app", overflowY: "auto", scroll: { height: 900 }, rect: { left: 0, top: 0, width: 402, height: 650 } } ] }
        """)
        XCTAssertEqual(payload.nodes?.count, 1)
        XCTAssertFalse(WebViewDOM.isUsable(payload))
    }

    /// 逆向きに積む枠は、終わりの側に居るとき位置が 0・先頭へ送ると負になる
    func testReversedScrollersReportTheDirectionsActuallyLeft() throws {
        func left(_ spec: String, at: String = "", content: String = "left: 0, top: 0, width: 400, height: 900") throws -> [String]? {
            let payload = try scan(body: """
            { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
              { tag: "div", id: "area", \(spec), rect: { left: 0, top: 0, width: 400, height: 200 },
                scroll: { \(at) height: 900, width: 900 }, children: [ { tag: "div", rect: { \(content) } } ] } ] }
            """)
            return node(payload, id: "area")?.scroll
        }
        let y = "overflowY: \"auto\"", x = "overflowX: \"auto\"", flex = ", display: \"flex\", "
        let chat = y + flex + "flexDirection: \"column-reverse\""
        XCTAssertEqual(try left(y), ["down"])
        XCTAssertEqual(try left(chat), ["up"])
        XCTAssertEqual(try left(chat, at: "top: -300,"), ["up", "down"])
        XCTAssertEqual(try left(chat, at: "top: -700,"), ["down"])
        XCTAssertEqual(try left(y + flex + "flexWrap: \"wrap-reverse\""), ["up"])
        XCTAssertEqual(try left(x + ", direction: \"rtl\""), ["left"])
        XCTAssertEqual(try left(x + ", direction: \"rtl\"", at: "left: 1,"), ["left"], "端数の丸めで 0 を1つ越えた終わり")
        XCTAssertEqual(try left(x + flex + "flexDirection: \"row-reverse\", direction: \"rtl\""), ["right"])
        // 上や左へ少しはみ出す飾りで逆に読まない。縦書きだけは、はみ出す側で見る
        let before = "left: -500, top: -20, width: 900, height: 200"
        XCTAssertEqual(try left(y, content: before), ["down"])
        XCTAssertEqual(try left(x, content: before), ["right"])
        XCTAssertEqual(try left(x + ", writingMode: \"vertical-rl\"", content: before), ["left"])
    }

    /// 枠自身が上下に裏返されていれば、画面での向きも裏返る
    func testAMirroredScrollerReportsScreenDirections() throws {
        func left(top: Int, body: String = "") throws -> [String]? {
            let payload = try scan(body: """
            { tag: "body", \(body)rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
              { tag: "div", id: "area", overflowY: "auto", transform: "matrix(1, 0, 0, -1, 0, 0)", rect: { left: 0, top: 0, width: 400, height: 200 },
                scroll: { top: \(top), height: 900 } } ] }
            """)
            return node(payload, id: "area")?.scroll
        }
        XCTAssertEqual(try left(top: 0), ["up"])
        XCTAssertEqual(try left(top: 700), ["down"])
        XCTAssertEqual(try left(top: 700, body: "transform: \"matrix(1, 0, 0, -1, 0, 0)\", "), ["up"], "祖先の裏返しと打ち消し合う")
    }

    /// html の overflow が visible でなければ、body 自身が送れる枠になる
    func testABodyThatScrollsItselfIsAScroller() throws {
        func bodyScroll(html: String) throws -> [String]? {
            let payload = try scan(body: """
            { tag: "body", id: "body", overflowY: "auto", scroll: { height: 2000 }, rect: { left: 0, top: 0, width: 402, height: 650 },
              children: [ { tag: "button", id: "row", text: "行", rect: { left: 0, top: 20, width: 80, height: 40 } } ] }
            """, root: "{ tag: \"html\", \(html)rect: { left: 0, top: 0, width: 402, height: 650 } }")
            return payload.nodes?.first { $0.role == "scroller" }?.scroll
        }
        XCTAssertEqual(try bodyScroll(html: "overflowY: \"hidden\", "), ["down"])
        XCTAssertNil(try bodyScroll(html: ""), "文書へ引き継がれる")
    }

    /// 枠の中央だけを小さなボタンが覆っても、枠は見えている。全面を覆われた枠は載せない
    func testAScrollerWhoseCentreIsCoveredByASmallButtonIsStillReported() throws {
        func areas(cover: String) throws -> [String] {
            try (scan(body: """
            { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
              { tag: "div", id: "list", overflowY: "auto", scroll: { top: 300, height: 2000 }, rect: { left: 0, top: 250, width: 402, height: 400 } },
              { tag: "button", id: "latest", text: "最新へ", rect: \(cover) } ] }
            """).nodes ?? []).filter { $0.role == "scroller" }.compactMap(\.identifier)
        }
        XCTAssertEqual(try areas(cover: "{ left: 160, top: 430, width: 80, height: 40 }"), ["list"])
        XCTAssertEqual(try areas(cover: "{ left: 0, top: 0, width: 402, height: 650 }"), [])
    }

    /// 拡大中は、ページが端でも見えている窓がまだ動く
    func testAZoomedPageReportsWhatTheVisibleWindowHasLeft() throws {
        func page(top: Double, height: Double) throws -> [String] {
            try XCTUnwrap(scan(body: "{ tag: \"body\", rect: { left: 0, top: 0, width: 402, height: 650 } }",
                               root: "{ tag: \"html\", rect: { left: 0, top: 0, width: 402, height: 650 }, scroll: { height: 650, width: 402 } }",
                               viewport: (402, height), offset: (0, top)).pageScroll)
        }
        XCTAssertEqual(try page(top: 0, height: 650), [])
        XCTAssertEqual(try page(top: 0, height: 325), ["down"])
        XCTAssertEqual(try page(top: 100, height: 325), ["up", "down"])
        XCTAssertEqual(try page(top: 325, height: 325), ["up"])
    }

    /// 箱を作らない祖先(display: contents)と行内の transform は、位置指定の基準にならない = 枠に属さない
    func testAncestorsWithoutABoxAreNotTheBase() throws {
        func within(_ wrapper: String, _ position: String) throws -> Int? {
            try XCTUnwrap(node(scan(body: """
            { tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 }, children: [
              { tag: "div", id: "list", overflowY: "auto", scroll: { height: 2000 }, rect: { left: 0, top: 0, width: 402, height: 200 }, children: [
                { tag: "span", \(wrapper), rect: { left: 0, top: 0, width: 402, height: 20 }, children: [
                  { tag: "button", id: "out", position: "\(position)", text: "A", rect: { left: 0, top: 100, width: 80, height: 40 } } ] } ] } ] }
            """), id: "out")).within
        }
        XCTAssertNil(try within("display: \"contents\", position: \"relative\"", "absolute"))
        XCTAssertNil(try within("display: \"inline\", transform: \"matrix(1, 0, 0, 1, 0, 0)\"", "fixed"))
        XCTAssertEqual(try within("position: \"relative\"", "absolute"), 0)
        XCTAssertNil(try within("willChange: \"scroll-position\"", "absolute"))
        XCTAssertEqual(try within("willChange: \"transform, position\"", "absolute"), 0)
        XCTAssertEqual(try within("contentVisibility: \"auto\"", "fixed"), 0)
        XCTAssertEqual(try within("transform: \"matrix(1, 0, 0, 1, 0, 0)\"", "fixed"), 0)
    }

    /// ページに余地が無くても、指の下の shadow DOM の中の枠(木に載らない)に残りがあれば、その向きを言う
    func testAScrollerInsideAShadowRootUnderTheFingerIsReportedOnThePage() throws {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript(Self.domStub)
        context.evaluateScript("""
        document.body = new El({ tag: "body", rect: { left: 0, top: 0, width: 402, height: 650 } }, null);
        document.documentElement = new El({ tag: "html", rect: { left: 0, top: 0, width: 402, height: 650 } }, null);
        window.visualViewport.width = window.innerWidth = 402; window.visualViewport.height = window.innerHeight = 650;
        var inner = new El({ tag: "div", overflowY: "auto", scroll: { top: 300, height: 950 }, rect: { left: 0, top: 0, width: 402, height: 650 } }, null);
        inner.getRootNode = function () { return { host: document.body }; };
        document.body.shadowRoot = { childNodes: [], elementFromPoint: function () { return inner; } };
        """)
        let payload = try WebViewDOM.decode(XCTUnwrap(context.evaluateScript(WebViewDOM.javaScript)?.toString()))
        XCTAssertNil(payload.error)
        XCTAssertEqual(payload.pageScroll, ["up"])
        // shadow root の外側(host)が上下に裏返されていれば、画面での向きも逆
        context.evaluateScript("document.body._style.transform = 'matrix(1, 0, 0, -1, 0, 0)';")
        XCTAssertEqual(try WebViewDOM.decode(XCTUnwrap(context.evaluateScript(WebViewDOM.javaScript)?.toString())).pageScroll, ["down"])
    }
}
