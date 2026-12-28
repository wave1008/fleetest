// WKWebView の DOM 走査経路のうち、デバイス無しで固められる部分の固定。
// デバイスが要るのは「JS が実際に何を返すか」だけで、JSON の写像・座標変換・型語彙はここで守る。

import XCTest
@testable import FTCore

final class WebViewDOMSnapshotTests: XCTestCase {

    /// evaluateJavaScript は**式**を要求する。IIFE の形が崩れると実機でだけ落ちる
    /// (ホスト側のテストが無いと気付けない)ので形だけ固定する
    func testJavaScriptIsSelfContainedExpression() {
        let js = WebViewDOM.javaScript
        XCTAssertTrue(js.hasPrefix("(function"), "IIFE で始まること")
        XCTAssertTrue(js.hasSuffix("})()"), "IIFE で終わること")
        // 可視性判定の要(これが消えると画面に出ていない要素がセレクタに引っかかる)
        XCTAssertTrue(js.contains("elementFromPoint"))
        XCTAssertTrue(js.contains("getComputedStyle"))
        XCTAssertTrue(js.contains("visualViewport"))
        // Swift の複数行文字列で `\s` が `\\s` に化けていないこと(化けると JS が正規表現を誤解する)
        XCTAssertTrue(js.contains(#"replace(/\s+/g, " ")"#))
        XCTAssertFalse(js.contains(#"\\s+"#))
    }

    /// 選ばれているタブは checked で出す(XCUITest の a11y と同じ形)。消すと `exist(".button&&主要&&checked=true")` が inapp-boost でだけ赤
    func testSelectedTabIsReportedChecked() {
        let js = WebViewDOM.javaScript
        XCTAssertTrue(js.contains(#"tab: "button""#))
        XCTAssertTrue(js.contains(#"el.getAttribute("aria-selected") === "true""#))
    }

    func testDecodePayload() throws {
        let json = """
        {"readyState":"complete",
         "viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":390,"height":600,"pageLeft":0,"pageTop":0},
         "crossOriginFrames":2,
         "nodes":[{"role":"link","label":"リンク","x":16,"y":20,"width":100,"height":22,"enabled":true},
                  {"role":"textField","placeholder":"入力","value":"abc","x":16,"y":60,"width":300,"height":44,"enabled":false}]}
        """
        let payload = try WebViewDOM.decode(json)
        XCTAssertEqual(payload.readyState, "complete")
        XCTAssertEqual(payload.crossOriginFrames, 2)
        XCTAssertEqual(payload.nodes?.count, 2)
        XCTAssertEqual(payload.nodes?[0].role, "link")
        XCTAssertEqual(payload.nodes?[1].placeholder, "入力")
        XCTAssertEqual(payload.nodes?[1].value, "abc")
        XCTAssertEqual(payload.nodes?[1].enabled, false)
        XCTAssertNil(payload.error)
    }

    /// JS 側が例外になったときは error だけが返る(呼び出し側は XCUITest へ落とす)
    func testDecodeErrorPayload() throws {
        let payload = try WebViewDOM.decode(#"{"error":"TypeError: x is not a function"}"#)
        XCTAssertNotNil(payload.error)
        XCTAssertNil(payload.nodes)
        XCTAssertNil(payload.viewport)
    }

    /// 未ズーム(scale=1・offset=0)は CSS px がそのまま pt になる
    func testLocalRectWithoutZoom() {
        let viewport = WebViewDOM.Viewport(offsetLeft: 0, offsetTop: 0, scale: 1,
                                           width: 390, height: 600)
        let node = WebViewDOM.Node(role: "button", label: "送信", value: nil, placeholder: nil,
                                   x: 16, y: 100, width: 80, height: 44, enabled: true, checked: nil)
        let rect = WebViewDOM.localRect(node, viewport: viewport)
        XCTAssertEqual(rect.x, 16)
        XCTAssertEqual(rect.y, 100)
        XCTAssertEqual(rect.width, 80)
        XCTAssertEqual(rect.height, 44)
    }

    /// ピンチズーム中は visualViewport の offset を引いてから scale を掛ける。
    /// 順序を逆にすると**ズーム時だけ**タップ座標がずれる(デバイス上でしか気付けない類の事故)
    func testLocalRectWithPinchZoom() {
        let viewport = WebViewDOM.Viewport(offsetLeft: 10, offsetTop: 20, scale: 2,
                                           width: 195, height: 300)
        let node = WebViewDOM.Node(role: "staticText", label: "見出し", value: nil, placeholder: nil,
                                   x: 30, y: 60, width: 100, height: 20, enabled: true, checked: nil)
        let rect = WebViewDOM.localRect(node, viewport: viewport)
        XCTAssertEqual(rect.x, 40)    // (30 - 10) * 2
        XCTAssertEqual(rect.y, 80)    // (60 - 20) * 2
        XCTAssertEqual(rect.width, 200)
        XCTAssertEqual(rect.height, 40)
    }

    /// 上下の覆いの下まで広がる WKWebView(Safari)は、可視ビューポートの左上が contentInset ぶん下にある。
    /// 実測(iOS 27.2 Simulator の Safari): 先頭で contentOffset.y = -62・scrollY 0、500 送ると contentOffset.y = 438・scrollY 500 —
    /// どちらも 62。inset の無い WKWebView(contentOffset = scroll × zoom)では 0
    func testContentOriginFollowsTheInsetNotTheScroll() {
        func viewport(pageTop: Double) -> WebViewDOM.Viewport {
            WebViewDOM.Viewport(offsetLeft: 0, offsetTop: 0, scale: 1, width: 402, height: 714, pageLeft: 0, pageTop: pageTop)
        }
        let top = WebViewDOM.contentOrigin(viewport: viewport(pageTop: 0), zoomScale: 1, contentOffsetX: 0, contentOffsetY: -62)
        XCTAssertEqual(top.x, 0)
        XCTAssertEqual(top.y, 62)
        let scrolled = WebViewDOM.contentOrigin(viewport: viewport(pageTop: 500), zoomScale: 1,
                                                contentOffsetX: 0, contentOffsetY: 438)
        XCTAssertEqual(scrolled.y, 62)
        let plain = WebViewDOM.contentOrigin(viewport: viewport(pageTop: 300), zoomScale: 2,
                                             contentOffsetX: 0, contentOffsetY: 600)
        XCTAssertEqual(plain.y, 0)
    }

    /// 可視ビューポートの文書座標は JS が送る(読み手は欄が無いと decode に失敗する = 黙って 0 にしない)
    func testPayloadCarriesTheVisualViewportPagePosition() throws {
        XCTAssertTrue(WebViewDOM.javaScript.contains("pageTop: vv ? vv.pageTop : window.scrollY"))
        let payload = try WebViewDOM.decode(
            #"{"readyState":"complete","viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":402,"height":714,"pageLeft":0,"pageTop":500},"nodes":[]}"#)
        XCTAssertEqual(payload.viewport?.pageTop, 500)
    }

    /// scale=0(未定義な値が来たとき)で矩形を潰さない
    func testLocalRectTreatsZeroScaleAsIdentity() {
        let viewport = WebViewDOM.Viewport(offsetLeft: 0, offsetTop: 0, scale: 0,
                                           width: 390, height: 600)
        let node = WebViewDOM.Node(role: "button", label: nil, value: nil, placeholder: nil,
                                   x: 5, y: 5, width: 10, height: 10, enabled: true, checked: nil)
        let rect = WebViewDOM.localRect(node, viewport: viewport)
        XCTAssertEqual(rect.width, 10)
        XCTAssertEqual(rect.height, 10)
    }

    /// 型語彙は既存の契約と同じ綴り(ホスト側が先頭小文字へ畳む)。
    /// 未知のロールは**落とす**(Other にすると容器を掴んでしまう)
    func testTypeNameMapping() {
        XCTAssertEqual(WebViewDOM.typeName(role: "link"), "Link")
        XCTAssertEqual(WebViewDOM.typeName(role: "button"), "Button")
        XCTAssertEqual(WebViewDOM.typeName(role: "staticText"), "StaticText")
        XCTAssertEqual(WebViewDOM.typeName(role: "textField"), "TextField")
        XCTAssertEqual(WebViewDOM.typeName(role: "secureTextField"), "SecureTextField")
        XCTAssertNil(WebViewDOM.typeName(role: "div"))
        XCTAssertNil(WebViewDOM.typeName(role: ""))
    }

    /// ブリッジが返す綴りは ElementInfo が先頭小文字へ畳む = セレクタ `.link` と一致する
    func testTypeNameNormalizesToSelectorSpelling() {
        for role in ["link", "button", "staticText", "textField", "secureTextField"] {
            let type = WebViewDOM.typeName(role: role)!
            XCTAssertEqual(ElementInfo.normalizedType(type), role)
        }
    }

    // MARK: - interop 判定(実測した祖先チェーンをそのまま使う)

    /// SwiftUI ネイティブ。`UIKitPlatformViewHost` は名前に "PlatformView" を含むので、
    /// 目印を雑に "PlatformView" にすると**ここが誤判定**して DOM 経路が死ぬ
    func testNativeSwiftUIHostIsNotInterop() {
        let chain = [
            "WKWebView",
            "_TtGC7SwiftUI21UIKitPlatformViewHostGVS_P10$18a5561b832PlatformViewRepresentableAdaptorV8FTE2EIOSP10$1029d04dc16WebViewContainer__",
            "_TtGC7SwiftUI14_UIHostingViewGVS_15ModifiedContentGVS_8LazyViewV8FTE2EIOS8AppShell_VS_12RootModifier__",
            "UIDropShadowView", "UITransitionView", "UIWindow",
        ]
        XCTAssertFalse(WebViewDOM.isInteropHosted(ancestorClassNames: chain))
    }

    /// Compose Multiplatform(UIKitView interop)。フレームワーク名の接頭辞
    /// `ComposeApp` はプロジェクトごとに変わるので目印に使っていないこと
    func testComposeInteropIsDetected() {
        let chain = [
            "WKWebView", "UIView",
            "ComposeAppandroidx.compose.ui.viewinterop.InteropWrappingView18",
            "ComposeAppandroidx.compose.ui.window.BackgroundInputView12",
            "ComposeAppandroidx.compose.ui.window.ComposeContainerView3",
            "_TtGC7SwiftUI21UIKitPlatformViewHostGVS_42PlatformViewControllerRepresentableAdaptorV6iosApp11ComposeView__",
            "UIDropShadowView", "UITransitionView", "UIWindow",
        ]
        XCTAssertTrue(WebViewDOM.isInteropHosted(ancestorClassNames: chain))
        // 接頭辞が別プロジェクト名でも当たること
        let renamed = chain.map { $0.replacingOccurrences(of: "ComposeApp", with: "MyShared") }
        XCTAssertTrue(WebViewDOM.isInteropHosted(ancestorClassNames: renamed))
    }

    /// Flutter(platform view)。**UIKit アプリの add-to-app でもここに当たる**のが要点で、
    /// アプリ単位の判定(bundle に Flutter.framework があるか)では取りこぼす
    func testFlutterPlatformViewIsDetected() {
        let chain = [
            "webview_flutter_wkwebview.WebViewImpl",
            "FlutterTouchInterceptingView", "ChildClippingView", "FlutterView",
            "UIDropShadowView", "UITransitionView", "UIWindow",
        ]
        XCTAssertTrue(WebViewDOM.isInteropHosted(ancestorClassNames: chain))
    }

    /// 素の UIKit(UIViewController に直接載せた WKWebView)
    func testPlainUIKitHostIsNotInterop() {
        XCTAssertFalse(WebViewDOM.isInteropHosted(
            ancestorClassNames: ["WKWebView", "UIView", "UIViewControllerWrapperView", "UIWindow"]))
    }

    // MARK: - 木への差し込み(Android/iOS 共通。守るのは座標の写しと二重表示を作らないことの2つ)

    private func nodePayload(x: Double, y: Double, scale: Double = 1,
                             offsetLeft: Double = 0, offsetTop: Double = 0) -> WebViewDOM.Payload {
        let json = """
        {"readyState":"complete",
         "viewport":{"offsetLeft":\(offsetLeft),"offsetTop":\(offsetTop),"scale":\(scale),
                     "width":360,"height":640,"pageLeft":0,"pageTop":0},
         "crossOriginFrames":0,
         "nodes":[{"role":"staticText","label":"8/15","x":\(x),"y":\(y),
                   "width":56,"height":45,"enabled":true}]}
        """
        return try! WebViewDOM.decode(json)
    }

    /// **Android: density 倍して WebView の原点を足す**。ここを間違えるとタップが画面外や別の行へ飛ぶ
    func testElementsScalesByDensityAndAddsTheWebViewOrigin() {
        // **原点は x も y も 0 にしない**: x=0 で書いたら「x の原点を足し忘れる」
        // 変異が生き残った —— 片方が 0 の座標テストは、その軸を1つも守っていない
        let frame = FTRect(x: 24, y: 142, width: 1080, height: 1500)
        let els = WebViewDOM.elements(payload: nodePayload(x: 16, y: 595),
                                      webViewFrame: frame, density: 3, startingRef: 7)
        XCTAssertEqual(els.count, 1)
        let e = els[0]
        XCTAssertEqual(e.ref, 7)
        XCTAssertEqual(e.label, "8/15")
        XCTAssertEqual(e.frame.x, 24 + 48, accuracy: 0.001)         // 24 + 16 * 3
        XCTAssertEqual(e.frame.y, 142 + 1785, accuracy: 0.001)      // 142 + 595 * 3
        XCTAssertEqual(e.frame.width, 168, accuracy: 0.001)
        XCTAssertEqual(e.web, true, "web の印が無いと OS で扱いが割れる")
    }

    /// CSS px の丸めで縁まで 1px 足りない枠は、WebView の縁に揃える(揃えないと「縁で切れている」と読めない)。1 CSS px 以上の隙間は残す
    func testElementsReachTheEdgeOfTheWebView() {
        let page = FTRect(x: 0, y: 300, width: 1080, height: 2484)
        func bottom(_ height: Double) -> Double {
            let f = WebViewDOM.alignedToEdges(FTRect(x: 96, y: 2760, width: 600, height: height), of: page, within: 3)
            XCTAssertEqual(f.y, 2760); XCTAssertEqual(f.x, 96); XCTAssertEqual(f.width, 600)
            return f.y + f.height
        }
        XCTAssertEqual(bottom(22), 2784)
        XCTAssertEqual(bottom(21), 2781)
        let top = WebViewDOM.alignedToEdges(FTRect(x: 1, y: 302, width: 1078, height: 60), of: page, within: 3)
        XCTAssertEqual(top, FTRect(x: 0, y: 300, width: 1080, height: 62))
        let payload = try! WebViewDOM.decode("""
        {"viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":360,"height":828,"pageLeft":0,"pageTop":0},
         "nodes":[{"role":"staticText","label":"京都旅館","x":32,"y":820,"width":200,"height":7.5}]}
        """)
        XCTAssertEqual(WebViewDOM.elements(payload: payload, webViewFrame: page, density: 3, startingRef: 1).first.map { $0.frame.y + $0.frame.height }, 2784)
    }

    /// **iOS: density: 1 は倍率なしと等価**(a11y frame が既に pt)。原点は足すだけ
    func testElementsWithDensityOneAddsOnlyTheOrigin() {
        // 原点を両軸とも 0 にしない: どちらかの軸だけ足し忘れる変異を検出するため
        let frame = FTRect(x: 12, y: 88, width: 390, height: 700)
        let els = WebViewDOM.elements(payload: nodePayload(x: 16, y: 60),
                                      webViewFrame: frame, density: 1, startingRef: 5)
        XCTAssertEqual(els.count, 1)
        let e = els[0]
        XCTAssertEqual(e.ref, 5)
        XCTAssertEqual(e.frame.x, 28, accuracy: 0.001)   // 12 + 16
        XCTAssertEqual(e.frame.y, 148, accuracy: 0.001)  // 88 + 60
        XCTAssertEqual(e.web, true, "web の印が無いと OS で扱いが割れる")
    }

    /// ピンチ中は visualViewport の offset/scale を通す(density の掛け算と独立に効く)
    func testElementsHonoursTheVisualViewport() {
        let els = WebViewDOM.elements(
            payload: nodePayload(x: 20, y: 100, scale: 2, offsetLeft: 10, offsetTop: 50),
            webViewFrame: FTRect(x: 0, y: 0, width: 1080, height: 1500),
            density: 1, startingRef: 1)
        XCTAssertEqual(els[0].frame.x, 20, accuracy: 0.001)   // (20-10)*2
        XCTAssertEqual(els[0].frame.y, 100, accuracy: 0.001)  // (100-50)*2
    }

    /// 詰める前の枠も同じ式で画面へ写す。JS が付けなかった要素(枠で切っただけの物を含む)には載せない
    func testElementsCarryTheUntrimmedFrame() throws {
        let json = """
        {"viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":360,"height":640,"pageLeft":0,"pageTop":0},
         "nodes":[{"role":"scroller","x":0,"y":10,"width":300,"height":60,"scroll":["right"]},
                  {"role":"button","label":"a","x":100,"y":10,"width":250,"height":40,"within":0},
                  {"role":"button","label":"b","x":220,"y":10,"width":80,"height":40,"within":0,"whole":{"x":220,"y":10,"width":200,"height":40}}]}
        """
        let els = WebViewDOM.elements(payload: try WebViewDOM.decode(json), webViewFrame: FTRect(x: 24, y: 100, width: 1080, height: 1920),
                                      density: 3, startingRef: 1)
        XCTAssertEqual(els.map(\.untrimmedFrame), [nil, nil, FTRect(x: 684, y: 130, width: 600, height: 120)])
        XCTAssertEqual(els.last?.frame.width, 240, "操作する枠は変えない")
    }

    /// 潰れた要素は落とす(a11y 側の規約と揃える)
    func testElementsDropsZeroSizedNodes() {
        let json = """
        {"viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":360,"height":640,"pageLeft":0,"pageTop":0},
         "nodes":[{"role":"staticText","label":"x","x":0,"y":0,"width":0,"height":10}]}
        """
        let els = WebViewDOM.elements(payload: try! WebViewDOM.decode(json),
                                      webViewFrame: FTRect(x: 0, y: 0, width: 10, height: 10),
                                      density: 1, startingRef: 1)
        XCTAssertTrue(els.isEmpty)
    }

    // MARK: - 差し込み先の WebView 選択

    func testWebViewElementPicksTheLargestOne() {
        let small = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil,
                                placeholder: nil, enabled: true,
                                frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)
        let big = ElementInfo(ref: 2, type: "webView", identifier: nil, label: nil, value: nil,
                              placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: 100, width: 1080, height: 900), depth: 1)
        XCTAssertEqual(WebViewDOM.webViewFrame(in: [small, big])?.height, 900)
    }

    func testWebViewElementNilMeansNoInjection() {
        let native = ElementInfo(ref: 1, type: "button", identifier: "ok", label: "OK", value: nil,
                                 placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)
        XCTAssertNil(WebViewDOM.webViewFrame(in: [native]))
    }

    // MARK: - 木への差し込み(重複させない)

    /// WebView の内側の a11y 要素だけを落とす。**外側(ブラウザ chrome)とノード自身は残す**
    /// —— 素朴に木全体を対象にすると url バー等まで消えてしまい、能動タブ選択の手掛かりが壊れる
    func testDroppingWebViewSubtreeDropsOnlyElementsInside() {
        let urlBar = ElementInfo(ref: 1, type: "textField", identifier: "url_bar", label: nil,
                                 value: "example.com", placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)
        let webView = ElementInfo(ref: 2, type: "webView", identifier: nil, label: "Example Domain",
                                  value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 0, y: 40, width: 1080, height: 1800), depth: 1)
        // pre-order: webView の直後に来る depth > 1 の要素が「内側」
        let heading = ElementInfo(ref: 3, type: "staticText", identifier: nil, label: "Example Domain",
                                  value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 10, y: 60, width: 200, height: 30), depth: 2)
        let paragraph = ElementInfo(ref: 4, type: "staticText", identifier: nil, label: "More info...",
                                    value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 10, y: 100, width: 200, height: 30), depth: 2)
        let tabButton = ElementInfo(ref: 5, type: "button", identifier: "tab_switcher_button", label: nil,
                                    value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 0, y: 1840, width: 60, height: 60), depth: 1)
        let elements = [urlBar, webView, heading, paragraph, tabButton]

        let result = WebViewDOM.droppingWebViewSubtree(elements, webView: webView)

        XCTAssertEqual(result.map(\.ref), [1, 2, 5], "内側(3,4)だけを落とし、外側と本体は残す")
    }

    func testDroppingWebViewSubtreeWithNoDescendantsIsANoop() {
        let webView = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil,
                                  placeholder: nil, enabled: true,
                                  frame: FTRect(x: 0, y: 0, width: 100, height: 100), depth: 1)
        let sibling = ElementInfo(ref: 2, type: "button", identifier: nil, label: "OK", value: nil,
                                  placeholder: nil, enabled: true,
                                  frame: FTRect(x: 0, y: 100, width: 100, height: 40), depth: 1)
        XCTAssertEqual(WebViewDOM.droppingWebViewSubtree([webView, sibling], webView: webView).map(\.ref),
                       [1, 2])
    }

    /// DOM の要素は **WebView の直後に depth + 1 で**入り、`.webView >> …` の子孫になる。
    /// 末尾へ足すと子孫に1件も入らず、WebView より後ろのネイティブ要素(タブバー)の手前にも並んでしまう
    func testInsertingDOMMakesTheNodesDescendantsOfTheWebView() {
        func el(_ ref: Int, _ type: String, depth: Int, web: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: "e\(ref)", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: Double(ref) * 10, width: 100, height: 10),
                        depth: depth, web: web)
        }
        let urlBar = el(1, "textField", depth: 2)
        let webView = el(2, "webView", depth: 2)
        let tabButton = el(3, "button", depth: 2)
        let dom = [el(10, "staticText", depth: 1, web: true), el(11, "button", depth: 1, web: true)]

        let result = WebViewDOM.insertingDOM(dom, after: webView, into: [urlBar, webView, tabButton])

        XCTAssertEqual(result.map(\.ref), [1, 2, 10, 11, 3], "WebView の直後に入り、後ろのネイティブ要素はその後")
        XCTAssertEqual(LocatorResolver.descendants(of: webView, in: result).map(\.ref), [10, 11])
        XCTAssertEqual(result.filter { $0.web == true }.map(\.depth), [3, 3])
        // WebView ノードが無い(内容領域だけ推定した)ときは末尾へ足すだけ
        XCTAssertEqual(WebViewDOM.insertingDOM(dom, after: nil, into: [urlBar, tabButton]).map(\.ref), [1, 3, 10, 11])
    }

    // MARK: - webView ノードが無いブラウザ画面の内容領域(2026-08-14 の監査で必要になった)

    private func chrome(_ id: String, _ y: Double, _ h: Double) -> ElementInfo {
        ElementInfo(ref: Int.random(in: 1...9999), type: "other", identifier: id, label: nil,
                    value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 1080, height: h), depth: 1)
    }

    /// **実測した Chrome の木そのもの**(本文を1要素も公開しない画面)。
    /// `webView` ノードが在るときの矩形 y=210 に近い値へ落ちること
    func testDerivesTheContentBandFromTheBrowserChrome() throws {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
        let elements = [chrome("control_container", 63, 150), chrome("toolbar_container", 63, 150),
                        chrome("toolbar", 63, 147), chrome("url_bar", 71, 131),
                        chrome("toolbar_hairline", 210, 3), chrome("navigationBarBackground", 2361, 63)]
        let frame = try XCTUnwrap(WebViewDOM.browserContentFrame(in: elements, screen: screen))
        XCTAssertEqual(frame.y, 213, accuracy: 0.001, "上端の chrome の最下端")
        XCTAssertEqual(frame.y + frame.height, 2361, accuracy: 0.001, "下端の chrome の最上端")
        XCTAssertEqual(frame.width, 1080, accuracy: 0.001)
    }

    /// **web の中身を chrome と数えない**。`identifier` を持たない要素は無視する ——
    /// 数えると内容領域が潰れ、差し込んだノードが1件も残らない
    func testIgnoresElementsWithoutAnIdentifier() throws {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
        var elements = [chrome("toolbar_container", 63, 150), chrome("navigationBarBackground", 2361, 63)]
        elements.append(ElementInfo(ref: 99, type: "staticText", identifier: nil, label: "本文",
                                    value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 0, y: 300, width: 1080, height: 400), depth: 1))
        let frame = try XCTUnwrap(WebViewDOM.browserContentFrame(in: elements, screen: screen))
        XCTAssertEqual(frame.y, 213, accuracy: 0.001, "本文を chrome と数えてはいけない")
    }

    /// **手掛かりが無ければ nil**。画面全体で代用すると原点が chrome のぶんずれ、
    /// タップが全部上へ外れる(黙って外すより差し込まないほうがよい)
    func testWithoutAnyChromeItRefusesRatherThanGuessing() {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
        let body = ElementInfo(ref: 1, type: "staticText", identifier: nil, label: "本文", value: nil,
                               placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 300, width: 1080, height: 400), depth: 1)
        XCTAssertNil(WebViewDOM.browserContentFrame(in: [body], screen: screen))
        XCTAssertNil(WebViewDOM.browserContentFrame(in: [], screen: screen))
    }

    /// 送ってツールバーが隠れた Chrome: 進捗バーの入れ物だけが元の位置に残る。頁の見えている高さと下端の突き合わせで上端を選び直す
    /// (Pixel 4a・3a の実測の枠と高さ。直さないと 160px 下の座標になり、固定された帯のボタンを押した)
    func testTheContentFrameMovesUpWhenTheToolbarIsHidden() {
        func chrome(_ id: String, _ y: Double, _ h: Double) -> ElementInfo {
            ElementInfo(ref: 0, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 1080, height: h), depth: 1)
        }
        func top(_ elements: [ElementInfo], height: Double, page: Double, safeArea: Double) -> Double? {
            let screen = FTRect(x: 0, y: 0, width: 1080, height: height)
            return WebViewDOM.browserContentFrame(in: elements, screen: screen).map {
                WebViewDOM.alignedContentFrame($0, contentHeight: page * 2.75, safeAreaTop: safeArea, in: elements, screen: screen, density: 2.75).y
            }
        }
        let progress = chrome("toolbar_progress_bar_container", 290, 6), chin = chrome("edge_to_edge_bottom_chin", 2274, 66)
        XCTAssertEqual(top([progress, chin], height: 2340, page: 801.45, safeArea: 136), 136)
        let shown = [chrome("toolbar_container", 136, 157), progress, chrome("bottom_container_slot", 2120, 154), chin]
        XCTAssertEqual(top(shown, height: 2340, page: 665.45, safeArea: 136), 296, "出ている回は動かさない")
        let old = [chrome("toolbar_container", 77, 157), chrome("toolbar_progress_bar_container", 231, 6), chrome("edge_to_edge_bottom_chin", 2176, 44)]
        XCTAssertEqual(top(old, height: 2220, page: 707.27, safeArea: 77), 237)
        XCTAssertEqual(top(shown, height: 2340, page: 400, safeArea: 136), 296, "どちらにも合わない(キーボード)なら動かさない")
        // 翻訳の案内の帯(ページに重なる)。下のバーがある回・無い回とも、ツールバーの下が上端
        let banner = chrome("message_container", 227, 285)
        XCTAssertEqual(top(shown + [banner], height: 2340, page: 663.45, safeArea: 136), 296)
        XCTAssertEqual(top([chrome("toolbar_container", 136, 157), progress, banner, chin], height: 2340, page: 721.45, safeArea: 136), 296)
    }

    /// 帯に覆われたページの要素は帯より奥。帯の入れ物(透明)とツールバーは手前に数えない(Pixel 4a の実測の形)
    func testThePageIsPaintedBelowTheMessageBanner() throws {
        func native(_ ref: Int, _ id: String, _ frame: FTRect, depth: Int, z: Int?) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth)
            e.z = z
            return e
        }
        func tree(bannerZ: Int?) -> [ElementInfo] {
            let page = ElementInfo(ref: 28, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 296, width: 1080, height: 1800), depth: 1)
            let behind = ElementInfo(ref: 29, type: "button", identifier: "behind", label: "B", value: nil, placeholder: nil, enabled: true,
                                     frame: FTRect(x: 22, y: 318, width: 1036, height: 137), depth: 2)
            // 見た目の箱に透明な input を全面に重ねたチェックボックス(帯の外)
            let box = ElementInfo(ref: 30, type: "checkBox", identifier: "box", label: nil, value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 22, y: 900, width: 110, height: 110), depth: 2)
            let input = ElementInfo(ref: 31, type: "checkBox", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                    frame: box.frame, depth: 2)
            return WebViewDOM.placingBelowMessageBanner(
                [native(17, "message_container", FTRect(x: 0, y: 227, width: 1080, height: 285), depth: 1, z: 17),
                 native(18, "message_banner", FTRect(x: 33, y: 268, width: 1014, height: 200), depth: 2, z: bannerZ),
                 native(25, "message_primary_button", FTRect(x: 805, y: 268, width: 242, height: 200), depth: 3, z: 25), page, behind, box, input],
                web: [29, 30, 31])
        }
        let placed = tree(bannerZ: 18)
        let at = Dictionary(uniqueKeysWithValues: placed.map { ($0.ref, $0) })
        let behind = try XCTUnwrap(at[29])
        XCTAssertTrue(PaintOrder.drawnAbove(try XCTUnwrap(at[18]), behind))
        XCTAssertTrue(PaintOrder.drawnAbove(try XCTUnwrap(at[25]), behind))
        XCTAssertFalse(PaintOrder.drawnAbove(try XCTUnwrap(at[17]), behind), "透明の入れ物を覆いと数えた")
        XCTAssertTrue(PaintOrder.drawnAbove(behind, try XCTUnwrap(at[28])), "ページより奥になった")
        XCTAssertNil(tree(bannerZ: nil).first { $0.ref == 29 }?.z)
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2340)
        XCTAssertNil(TapTargetGeometry.coveredTouch(for: try XCTUnwrap(at[30]), in: placed, screen: screen, inferring: true, scale: 2.75,
                                                    zIsPaintOrder: true), "帯の外のチェックボックスを、重ねた input に覆われたと読んだ")
        XCTAssertEqual(OcclusionGeometry.overlayCovering(behind, in: placed, screen: FTRect(x: 0, y: 0, width: 1080, height: 2340))?.identifier,
                       "message_banner")
    }

    /// 別の窓(`<select>` の一覧・メニュー)とアドレス欄の候補の裏のページは差し込まない(Pixel 4a の実測の形)
    func testThePageBehindAPopupOrTheAddressSuggestionsIsNotShown() {
        let toolbar = [chrome("control_container", 136, 157), chrome("toolbar_container", 136, 157)]
        XCTAssertTrue(WebViewDOM.chromeShowsThePage(in: toolbar))
        XCTAssertTrue(WebViewDOM.chromeShowsThePage(in: [chrome("toolbar_progress_bar_container", 290, 6)]), "送ってツールバーが隠れた")
        XCTAssertFalse(WebViewDOM.chromeShowsThePage(in: (0..<12).map { chrome("text1", 136 + Double($0) * 179, 176) }))
        XCTAssertFalse(WebViewDOM.chromeShowsThePage(in: [chrome("app_menu_list", 465, 1655)]))
        XCTAssertFalse(WebViewDOM.chromeShowsThePage(in: toolbar + [chrome("omnibox_suggestions_container", 290, 1140)]))
    }

    /// Safari の部品だけでも内容領域を導く(Chrome の窓の判定を領域の計算に混ぜない)
    func testTheContentBandDoesNotNeedChromeIDs() {
        XCTAssertNotNil(WebViewDOM.browserContentFrame(in: [chrome("BackButton", 792, 44), chrome("MoreMenuButton", 792, 44)],
                                                       screen: FTRect(x: 0, y: 0, width: 402, height: 874)))
    }

    /// 上下のどちらか片方しか無くても成立する(下端の chrome を持たない端末がある)
    func testOneSidedChromeStillYieldsABand() throws {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
        let frame = try XCTUnwrap(WebViewDOM.browserContentFrame(
            in: [chrome("toolbar_container", 63, 150)], screen: screen))
        XCTAssertEqual(frame.y, 213, accuracy: 0.001)
        XCTAssertEqual(frame.height, 2424 - 213, accuracy: 0.001)
    }

    // MARK: - a11y で足りているか(既定を a11y にしたときの判定。2026-08-14)

    private func node(_ ref: Int, _ type: String, label: String?, depth: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: depth)
    }

    /// 本文が来ていれば DOM は読まない(a11y で足りている)
    func testSufficientWhenTheWebViewHasLabelledContent() {
        let els = [node(1, "webView", label: nil, depth: 1),
                   node(2, "staticText", label: "本文", depth: 2)]
        XCTAssertTrue(WebViewDOM.browserA11yLooksSufficient(elements: els))
    }

    /// **`webView` ノードが無い** = 本文がまだ来ていない → DOM を読む
    func testInsufficientWithoutAWebViewNode() {
        let els = [node(1, "other", label: nil, depth: 1)]
        XCTAssertFalse(WebViewDOM.browserA11yLooksSufficient(elements: els))
    }

    /// **内側にラベルが1つも無い** = 器だけ来ている → DOM を読む
    func testInsufficientWhenTheWebViewIsEmptyInside() {
        let els = [node(1, "webView", label: nil, depth: 1),
                   node(2, "other", label: nil, depth: 2)]
        XCTAssertFalse(WebViewDOM.browserA11yLooksSufficient(elements: els))
    }

    /// **外側の要素で足りていると誤判定しない**(子孫だけを見る)
    func testLabelsOutsideTheWebViewDoNotCount() {
        let els = [node(1, "webView", label: nil, depth: 1),
                   node(2, "button", label: "ツールバー", depth: 1)]
        XCTAssertFalse(WebViewDOM.browserA11yLooksSufficient(elements: els))
    }

    // MARK: - ホスト側の差し込みの不変条件(Android / Safari 共通)

    private func payload(_ json: String) -> WebViewDOM.Payload { try! WebViewDOM.decode(json) }

    private let oneNode = """
    "viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":360,"height":640,"pageLeft":0,"pageTop":0},
    "nodes":[{"role":"staticText","label":"a","x":0,"y":0,"width":10,"height":10,"enabled":true}]
    """

    /// 読み込み中(nodes 空・readyState が complete でない)の payload で a11y を置き換えない
    func testIsUsableRejectsLoadingAndEmptyPayloads() {
        XCTAssertTrue(WebViewDOM.isUsable(payload("{\"readyState\":\"complete\",\(oneNode)}")))
        XCTAssertFalse(WebViewDOM.isUsable(payload("{\"readyState\":\"loading\",\(oneNode)}")),
                       "読み込み中の payload で a11y の部分木を落とす")
        XCTAssertFalse(WebViewDOM.isUsable(payload("{\"readyState\":null,\(oneNode)}")))
        XCTAssertFalse(WebViewDOM.isUsable(payload(
            "{\"readyState\":\"complete\",\"viewport\":{\"offsetLeft\":0,\"offsetTop\":0,\"scale\":1,\"width\":1,\"height\":1,\"pageLeft\":0,\"pageTop\":0},\"nodes\":[]}")),
                       "空の nodes で a11y の部分木を落とす")
        XCTAssertFalse(WebViewDOM.isUsable(payload("{\"error\":\"boom\"}")))
    }

    func testHasMultipleWebViewsNeedsTwoOrMore() {
        func web(_ ref: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: "webView", identifier: nil, label: nil, value: nil,
                        placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)
        }
        XCTAssertFalse(WebViewDOM.hasMultipleWebViews(in: []))
        XCTAssertFalse(WebViewDOM.hasMultipleWebViews(in: [web(1)]))
        XCTAssertTrue(WebViewDOM.hasMultipleWebViews(in: [web(1), web(2)]))
    }

    /// 申告: 既存 note とは `; ` でつなぎ、打ち切りは truncatedCount を 1 増やす
    func testDisclosingMergesNoteAndCountsTruncation() {
        let plain = payload("{\"readyState\":\"complete\",\(oneNode)}")
        var out = WebViewDOM.disclosing(plain, note: "prior", truncatedCount: 3)
        XCTAssertEqual(out.note, "prior")
        XCTAssertEqual(out.truncatedCount, 3, "打ち切っていないのに数を増やしている")
        out = WebViewDOM.disclosing(plain, note: nil, truncatedCount: 0)
        XCTAssertNil(out.note)

        let cut = payload("{\"readyState\":\"complete\",\"crossOriginFrames\":2,\"truncated\":true,\(oneNode)}")
        out = WebViewDOM.disclosing(cut, note: "prior", truncatedCount: 0)
        XCTAssertEqual(out.truncatedCount, 1, "打ち切りが SnapshotTruncation に届かない")
        XCTAssertTrue(out.note?.hasPrefix("prior; ") == true)
        XCTAssertTrue(out.note?.contains("2 cross-origin iframe") == true)
        XCTAssertEqual(WebViewDOM.disclosing(cut, note: nil, truncatedCount: 0).note,
                       WebViewDOM.payloadNote(cut))
    }

    /// 空文字は nil に畳む(in-app と同じ。入力欄の label は "" で来る)
    func testElementsFoldsEmptyStringsToNil() {
        let p = payload("""
        {"readyState":"complete",\(oneNode.replacingOccurrences(of: "\"label\":\"a\"", with: "\"label\":\"\",\"identifier\":\"\",\"value\":\"\",\"placeholder\":\"\""))}
        """)
        let els = WebViewDOM.elements(payload: p, webViewFrame: FTRect(x: 0, y: 0, width: 100, height: 100),
                                      density: 1, startingRef: 1)
        XCTAssertEqual(els.count, 1)
        XCTAssertNil(els[0].label)
        XCTAssertNil(els[0].identifier)
        XCTAssertNil(els[0].value)
        XCTAssertNil(els[0].placeholder)
    }

    /// 固定の要素が前の位置で答えたら、指で動かしている間を除いて置き直させて読み直す。オフのトグルボタンは状態なしと区別して送る
    func testTheInAppReaderReplacesFixedElementsLeftBehind() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppWebViewDOM.swift"), encoding: .utf8)
        let from = try XCTUnwrap(source.range(of: "captured.isFixedBehind, !captured.isBehindScroll {"))
        let block = source[from.upperBound...].prefix(1700)
        XCTAssertTrue(block.contains("!scroller.isTracking, !scroller.isDragging, !scroller.isDecelerating"))
        XCTAssertTrue(block.contains("guard scroller.contentOffset == before else { return }"))
        XCTAssertTrue(block.contains("scroller.isScrollAnimating { return }"))
        XCTAssertTrue(block.contains("evaluateJavaScript(WebViewDOM.replaceFixedJavaScript"))
        XCTAssertTrue(block.contains("if now.isBehindScroll { continue }"))
        XCTAssertTrue(source.contains("WebViewDOM.fixedBehindNote"))
        XCTAssertTrue(block.contains("captureOnce("))
        XCTAssertTrue(source.contains("isFixedBehind: viewport.fixedBehind == true"))
        XCTAssertTrue(source.contains("checked: node.checked,"))
        let json = #"{"readyState":"complete","viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":402,"height":730,"pageLeft":0,"pageTop":620,"fixedBehind":true},"nodes":[]}"#
        XCTAssertEqual(try WebViewDOM.decode(json).viewport?.fixedBehind, true)
    }

    /// 追いついていれば原点は 0 から覆いの高さの間。スクロール直後の古い答え・上へ戻した直後はその外
    func testThePageIsBehindWhileItsOriginIsOutsideTheInset() {
        func behind(_ y: Double, _ x: Double = 0, inset: Double = 62) -> Bool {
            WebViewDOM.isBehindScroll(origin: (x: x, y: y), insetX: 0, insetY: inset)
        }
        XCTAssertFalse(behind(0))
        XCTAssertFalse(behind(62))
        XCTAssertFalse(behind(-0.5, inset: 0))
        XCTAssertTrue(behind(-624))
        XCTAssertTrue(behind(300))
        XCTAssertTrue(behind(0, -300))
        XCTAssertTrue(behind(0, 300))
    }
}
