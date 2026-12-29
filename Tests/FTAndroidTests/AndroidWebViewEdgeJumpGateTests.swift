// CDP の端送り(`AndroidWebViewDOM.shouldJumpToEdge` / `ScrollJump`)の門。
// 木に webView が無いのに撃つと、保持された裏の WebView を動かして true を返し、ネイティブのリストが送られない。

import FTCore
import JavaScriptCore
import XCTest
@testable import FTAndroid

final class AndroidWebViewEdgeJumpGateTests: XCTestCase {

    func testDoesNotFireWithoutAWebViewInTheLastTree() {
        XCTAssertFalse(AndroidWebViewDOM.shouldJumpToEdge(
            treeHasWebView: false, unavailableFor: nil, package: "com.example"))
        XCTAssertTrue(AndroidWebViewDOM.shouldJumpToEdge(
            treeHasWebView: true, unavailableFor: nil, package: "com.example"))
    }

    func testUnavailablePackageIsNotRetriedButAnotherIs() {
        XCTAssertFalse(AndroidWebViewDOM.shouldJumpToEdge(
            treeHasWebView: true, unavailableFor: "com.example", package: "com.example"))
        XCTAssertTrue(AndroidWebViewDOM.shouldJumpToEdge(
            treeHasWebView: true, unavailableFor: "com.other", package: "com.example"))
    }

    /// Chrome はブラウザのソケットへ撃つ(自作アプリの経路だと pid のソケットが無く、指の払いへ落ちて先頭でページを再読み込みした)。
    /// 名指しの枠(`path`)・切るスイッチでは使わない
    func testTheBrowserUsesItsOwnSocketAndAppsKeepTheirs() {
        func route(_ package: String, hasPath: Bool = false, browser: Bool = true, app: Bool = true) -> AndroidWebViewDOM.Route? {
            let path = hasPath ? FTSwipePath(fromX: 50, fromY: 80, toX: 50, toY: 20) : nil
            return AndroidWebViewDOM.edgeJumpRoute(package: package, path: path, webViewFrame: FTRect(x: 0, y: 0, width: 100, height: 100),
                                                   browserDOMEnabled: browser, appWebViewDOMEnabled: app)
        }
        XCTAssertEqual(route("com.android.chrome"), .browser(socket: "chrome_devtools_remote"))
        XCTAssertNil(route("com.android.chrome", hasPath: true))
        XCTAssertNil(route("com.android.chrome", browser: false))
        XCTAssertEqual(route("com.example", hasPath: true, browser: false), .appWebView)
        XCTAssertNil(route("com.example", app: false))
    }

    /// アプリ内 WebView は、名指しの枠が WebView そのもののときだけページを飛ばす(外の一覧・ページの中の枠は指で払う)
    func testAnAppWebViewJumpsOnlyWhenTheNamedFrameIsTheWebViewItself() {
        let webView = FTRect(x: 0, y: 1000, width: 1000, height: 800)
        func route(_ path: FTSwipePath?, webView frame: FTRect? = webView) -> AndroidWebViewDOM.Route? {
            AndroidWebViewDOM.edgeJumpRoute(package: "com.example", path: path, webViewFrame: frame,
                                            browserDOMEnabled: true, appWebViewDOMEnabled: true)
        }
        func path(y: Double, region: FTRect?) -> FTSwipePath {
            FTSwipePath(fromX: 500, fromY: y, toX: 500, toY: y - 200, region: region)
        }
        XCTAssertEqual(route(nil), .appWebView)
        XCTAssertEqual(route(path(y: 1700, region: webView)), .appWebView)
        XCTAssertNil(route(path(y: 800, region: FTRect(x: 0, y: 0, width: 1000, height: 1000))), "WebView の外の一覧")
        XCTAssertNil(route(path(y: 1400, region: FTRect(x: 0, y: 1100, width: 1000, height: 300))), "ページの中の枠")
        XCTAssertEqual(route(path(y: 1400, region: nil)), .appWebView)
        XCTAssertNil(route(path(y: 800, region: nil)))
        XCTAssertNil(route(path(y: 1400, region: webView), webView: nil))
        var keyboardOnly = path(y: 800, region: nil)
        keyboardOnly.onlyAvoidsKeyboard = true
        XCTAssertEqual(route(keyboardOnly), .appWebView)
    }

    /// 「none」(スクロール余地なし)は手段の無効化ではない = `.unavailable` と別の値
    func testNoRoomIsDistinctFromUnavailable() {
        XCTAssertNotEqual(AndroidWebViewDOM.ScrollJump.noRoom, .unavailable)
        XCTAssertNotEqual(AndroidWebViewDOM.ScrollJump.jumped(moved: false), .unavailable)
    }

    /// AndroidDriver の分岐の配線(ソース走査): 無効化は `.unavailable` だけ・前面は sessionBundleID 側
    func testDriverDisablesOnlyOnUnavailableAndUsesSnapshotForeground() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let code = try String(contentsOf: root.appendingPathComponent(
            "Sources/FTAndroid/AndroidDriver.swift"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        XCTAssertTrue(code.contains("case .unavailable:\n            webViewEdgeJumpUnavailableFor = package"))
        XCTAssertTrue(code.contains("case .noRoom:\n            return false"))
        XCTAssertTrue(code.contains("Self.treeForegroundUpdate(\n            previous: lastTreeForegroundPackage, departed: departedTreePackage, new: snapshot.sessionBundleID ?? currentPackage,"))
        XCTAssertTrue(code.contains("AndroidWebViewDOM.shouldJumpToEdge("))
        XCTAssertTrue(code.contains("WebViewDOM.hasMultipleWebViews(in: snapshot.elements)"))
        XCTAssertTrue(code.contains("WebViewDOM.isUsable(payload)"))
        XCTAssertTrue(code.contains("WebViewDOM.disclosing("))
    }

    // MARK: - ページの式(本番の JS を JavaScriptCore で評価する)

    private func evaluate(_ javaScript: String, visibility: String = "visible", bodyOverflow: String, pageRoom: Int, inner: String,
                          listAt: Int = 0, centre: String = "null", beneath: String = "list") throws -> String? {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        function box(overflow, room, area) {
          var top = 0;
          return { tagName: "DIV", contains: function (o) { return o === this; }, overflow: overflow, scrollLeft: 0, scrollHeight: 100 + room, clientHeight: 100, scrollWidth: 100, clientWidth: area,
                   getBoundingClientRect: function () { return { left: 0, top: 0, right: area, bottom: 100, width: area, height: 100 }; },
                   get scrollTop() { return top; }, set scrollTop(v) { top = Math.max(0, Math.min(room, v)); } };
        }
        var root = box("visible", \(pageRoom), 100), body = box("\(bodyOverflow)", 0, 100);
        var list = box("auto", 500, 90), clipped = box("hidden", 500, 95);
        list.scrollTop = \(listAt);
        var window = { visualViewport: { offsetTop: 0, offsetLeft: 0, height: 100, width: 100 }, innerWidth: 100, innerHeight: 100, getComputedStyle: function (e) { return { overflowY: e.overflow, overflowX: e.overflow }; } };
        var document = { elementFromPoint: function (x, y) { return x === 50 && y === 50 ? \(centre) : \(beneath); }, visibilityState: "\(visibility)", scrollingElement: root, documentElement: root, body: body,
                         querySelectorAll: function () { return [root, body].concat(\(inner)); },
                         createRange: function () { var at; return { selectNodeContents: function (e) { at = e; },
                             getClientRects: function () { return at.drawn ? [{ width: 10, height: 10 }] : []; } }; } };
        """)
        let value = context.evaluateScript(javaScript)
        XCTAssertNil(context.exception)
        return value?.isString == true ? value?.toString() : nil
    }

    /// 送るのは指で送れるものだけ。背面を止めたページ・切り抜きだけの箱を動かして「端」と言わない
    func testTheEdgeJumpMovesOnlyWhatAFingerCanScroll() throws {
        let toEnd = AndroidWebViewDOM.edgeJavaScript(axis: "v", toEnd: true, visibleTabOnly: true)
        XCTAssertEqual(try evaluate(toEnd, bodyOverflow: "visible", pageRoom: 300, inner: "[list]"), "0|300")
        XCTAssertEqual(try evaluate(toEnd, bodyOverflow: "hidden", pageRoom: 300, inner: "[clipped, list]"), "0|500", "止めたページの中の一覧")
        XCTAssertEqual(try evaluate(toEnd, bodyOverflow: "hidden", pageRoom: 300, inner: "[clipped]"), "none")
        XCTAssertEqual(try evaluate(toEnd, bodyOverflow: "visible", pageRoom: 0, inner: "[clipped, list]"), "0|500")
    }

    /// ページがもう動かなくても、画面の中央の一覧がまだ動くなら端と答えない
    func testTheListUnderTheFingerIsJumpedWhenThePageDoesNotMove() throws {
        let toTop = AndroidWebViewDOM.edgeJavaScript(axis: "v", toEnd: false, visibleTabOnly: true)
        XCTAssertEqual(try evaluate(toTop, bodyOverflow: "visible", pageRoom: 56, inner: "[list]", listAt: 300, centre: "list"), "300|0")
        XCTAssertEqual(try evaluate(toTop, bodyOverflow: "visible", pageRoom: 56, inner: "[list]", listAt: 0, centre: "list"), "0|0")
        XCTAssertEqual(try evaluate(toTop, bodyOverflow: "visible", pageRoom: 56, inner: "[list]", listAt: 300, centre: "null"), "300|0",
                       "中央に無くても、同じ列に見えている一覧")
        XCTAssertEqual(try evaluate(toTop, bodyOverflow: "visible", pageRoom: 56, inner: "[]",
                                    centre: "Object.assign(box('visible', 0, 100), { tagName: 'IFRAME' })"), "none", "本体が iframe なら言い切らない")
        for tag in ["FRAME", "MY-APP"] {
            XCTAssertEqual(try evaluate(toTop, bodyOverflow: "visible", pageRoom: 56, inner: "[]",
                                        centre: "Object.assign(box('visible', 0, 100), { tagName: '\(tag)' })"), "none", "\(tag): 中を読めない")
        }
        XCTAssertEqual(try evaluate(toTop, bodyOverflow: "visible", pageRoom: 56, inner: "[]",
                                    centre: "Object.assign(box('visible', 0, 100), { tagName: 'APP-ROOT', drawn: true })"), "0|0",
                       "中身を普通の子に持つ独自要素の余白が中央に来ても、位置を答える(払いに落とすと引っ張って再読み込みする)")
    }

    // MARK: - 位置と大きさを持つページ(画面 100x100。後ろに書いた箱ほど手前)

    /// `times` 回撃って、毎回動いた箱の id(動かなければ端 = edge / 言い切らない = none)を返す
    private func jumps(_ boxes: String, pageRoom: Int = 0, toEnd: Bool = true, times: Int = 1, setup: String = "") throws -> [String] {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        function box(o) {
          var top = o.at || 0, room = o.room || 0;
          var e = { id: o.id, overflow: o.overflow || (room ? "auto" : "visible"), position: o.position || "static", transform: o.flip ? "matrix(1, 0, 0, -1, 0, 0)" : "none", keeps: o.keeps ? "contain" : "auto",
            tagName: "DIV", parentElement: null, clientWidth: o.w, clientHeight: o.h, scrollWidth: o.w, scrollHeight: o.h + room, scrollLeft: 0,
            getBoundingClientRect: function () { return { left: o.l, top: o.t, right: o.l + o.w, bottom: o.t + o.h, width: o.w, height: o.h }; },
            contains: function (x) { for (; x; x = x.parentElement) if (x === e) return true; return false; },
            matches: function (s) { return s === ":modal" && !!o.modal; },
            get scrollTop() { return top; }, set scrollTop(v) { top = Math.max(0, Math.min(room, v)); } };
          return e;
        }
        var root = box({ id: "page", l: 0, t: 0, w: 100, h: 100, room: \(pageRoom), overflow: "visible" });
        var body = box({ id: "body", l: 0, t: 0, w: 100, h: 100 }); body.parentElement = root;
        var specs = \(boxes), all = specs.map(box);
        all.forEach(function (e, i) { e.parentElement = all.filter(function (p) { return p.id === specs[i].parent; })[0] || body; });
        var window = { innerWidth: 100, innerHeight: 100, visualViewport: { offsetTop: 0, offsetLeft: 0, width: 100, height: 100 },
          getComputedStyle: function (e) { return { overflowY: e.overflow, overflowX: "visible", position: e.position, transform: e.transform, touchAction: e.touchAction || "auto", overscrollBehaviorY: e.keeps }; } };
        var document = { visibilityState: "visible", scrollingElement: root, documentElement: root, body: body,
          querySelectorAll: function () { return [root, body].concat(all); },
          elementFromPoint: function (x, y) {
            for (var i = all.length - 1; i >= 0; i--) {
              var r = all[i].getBoundingClientRect(); if (x >= r.left && x < r.right && y >= r.top && y < r.bottom) return all[i];
            }
            return body; } };
        \(setup)
        """)
        let js = AndroidWebViewDOM.edgeJavaScript(axis: "v", toEnd: toEnd, visibleTabOnly: true)
        return try (0..<times).map { _ in
            context.evaluateScript("var before = [root].concat(all).map(function (e) { return e.scrollTop; });")
            let reply = try XCTUnwrap(context.evaluateScript(js)?.toString())
            XCTAssertNil(context.exception)
            let moved = context.evaluateScript("[root].concat(all).filter(function (e, i) { return e.scrollTop !== before[i]; }).map(function (e) { return e.id; }).join()")?.toString() ?? ""
            return moved.isEmpty ? (reply == "none" ? "none" : "edge") : moved
        }
    }

    /// ページ → 指の下の枠 → 同じ列に見えている枠。列の外の枠は動かさない
    func testThePageGoesFirstThenTheFrameUnderTheFingerThenTheColumn() throws {
        let boxes = """
        [{ id: "side", l: 0, t: 0, w: 30, h: 100, room: 500 }, { id: "below", l: 30, t: 70, w: 70, h: 30, room: 500 },
         { id: "centre", l: 30, t: 30, w: 70, h: 40, room: 500 }]
        """
        XCTAssertEqual(try jumps(boxes, pageRoom: 56, times: 4), ["page", "centre", "below", "edge"])
    }

    /// ページに余地が無ければ 指の下 → 見えている最大の枠 → 同じ列。中央を小さなボタンが覆う枠も見えている
    func testWithoutPageRoomTheLargestVisibleFrameIsJumped() throws {
        XCTAssertEqual(try jumps("""
        [{ id: "main", l: 0, t: 0, w: 45, h: 100, room: 500 }, { id: "small", l: 45, t: 0, w: 55, h: 30, room: 500 },
         { id: "centre", l: 45, t: 40, w: 55, h: 20, room: 500 }]
        """, times: 4), ["centre", "main", "small", "edge"])
        XCTAssertEqual(try jumps("""
        [{ id: "list", l: 0, t: 0, w: 100, h: 100, room: 500 }, { id: "latest", l: 40, t: 40, w: 20, h: 20 }]
        """), ["list"])
        XCTAssertEqual(try jumps("""
        [{ id: "list", l: 0, t: 0, w: 100, h: 100, room: 500 }, { id: "scrim", l: 0, t: 0, w: 100, h: 100 }]
        """), ["none"], "全面を覆われた一覧は動かさない")
        XCTAssertEqual(try jumps("[{ id: \"away\", l: 0, t: 200, w: 100, h: 100, room: 500 }]"), ["none"], "画面の外")
    }

    /// 指の送りを外へ渡さないダイアログの裏は動かさない。中身が短くて送れないダイアログも同じ
    func testNothingBehindAContainedDialogIsJumped() throws {
        for layer in ["position: \"fixed\"", "modal: true"] {
            XCTAssertEqual(try jumps("[{ id: \"dialog\", l: 20, t: 20, w: 60, h: 60, room: 500, keeps: true, \(layer) }]", pageRoom: 300, times: 2),
                           ["dialog", "edge"], layer)
            XCTAssertEqual(try jumps("[{ id: \"dialog\", l: 20, t: 20, w: 60, h: 60, overflow: \"auto\", keeps: true, \(layer) }]", pageRoom: 300),
                           ["none"], "\(layer) 中身が短い")
        }
        XCTAssertEqual(try jumps("""
        [{ id: "scrim", l: 0, t: 0, w: 100, h: 100, position: "fixed" }, { id: "list", l: 20, t: 20, w: 60, h: 60, room: 500, keeps: true, parent: "scrim" }]
        """, pageRoom: 300, times: 2), ["list", "edge"], "浮いているのは祖先の幕")
        XCTAssertEqual(try jumps("[{ id: \"list\", l: 20, t: 20, w: 60, h: 60, room: 500, keeps: true }]", pageRoom: 300, times: 3),
                       ["page", "list", "edge"], "本文の中の一覧ならページも送る")
    }

    /// 画面全体を固定した作りの本体は、中の一覧が外へ渡さなくても送る
    func testTheMainAreaOfAFixedLayoutIsJumpedAfterItsInnerList() throws {
        XCTAssertEqual(try jumps("""
        [{ id: "main", l: 0, t: 0, w: 100, h: 100, room: 800, position: "fixed" },
         { id: "list", l: 0, t: 30, w: 100, h: 40, room: 500, keeps: true, parent: "main" }]
        """, times: 3), ["list", "main", "edge"])
    }

    /// 本体が shadow DOM の中にあっても(contains は境界を越えない)、固定した外枠の層の中として送る
    func testTheMainAreaInsideAShadowRootIsJumped() throws {
        XCTAssertEqual(try jumps("""
        [{ id: "shell", l: 0, t: 0, w: 100, h: 100, position: "fixed" }, { id: "main", l: 0, t: 0, w: 100, h: 100, room: 800, keeps: true },
         { id: "note", l: 0, t: 70, w: 100, h: 20, room: 300, parent: "shell" }]
        """, times: 3, setup: """
        var main = all[1]; main.parentElement = null; main.getRootNode = function () { return { host: all[0] }; };
        """), ["main", "note", "edge"])
        // shadow root の外側が裏返しなら、画面の末尾は枠の先頭
        XCTAssertEqual(try jumps("[{ id: \"shell\", l: 0, t: 0, w: 100, h: 100, flip: true }, { id: \"main\", l: 0, t: 0, w: 100, h: 100, room: 800, at: 800 }]",
                                 toEnd: true, times: 2, setup: """
        var main = all[1]; main.parentElement = null; main.getRootNode = function () { return { host: all[0] }; };
        """), ["main", "edge"])
        // 裏返した箱が shadow root の中にあり、枠はその slot に入る外側の子
        XCTAssertEqual(try jumps("[{ id: \"host\", l: 0, t: 0, w: 100, h: 100 }, { id: \"flipped\", l: 0, t: 0, w: 100, h: 100, flip: true }, { id: \"main\", l: 0, t: 0, w: 100, h: 100, room: 800, at: 800, parent: \"host\" }]",
                                 toEnd: true, times: 2, setup: "all[2].assignedSlot = all[1];"), ["main", "edge"])
    }

    /// 動く物の無い短いページは「もう先頭」(払うと更新になる)。スクリプトが指で動かしうる作り・末尾へ送る回は言い切らない
    func testAShortPageIsAlreadyAtItsTop() throws {
        func toTop(_ boxes: String, setup: String = "") throws -> [String] { try jumps(boxes, toEnd: false, setup: setup) }
        let plain = "[{ id: \"text\", l: 0, t: 0, w: 100, h: 60 }]"
        XCTAssertEqual(try toTop(plain), ["edge"])
        XCTAssertEqual(try jumps(plain, toEnd: true), ["none"])
        XCTAssertEqual(try toTop("[{ id: \"custom\", l: 0, t: 0, w: 100, h: 60, overflow: \"hidden\", room: 500 }]"), ["none"], "隠れてはみ出す箱")
        XCTAssertEqual(try toTop("[{ id: \"custom\", l: 0, t: 0, w: 100, h: 60, overflow: \"hidden\" }, { id: \"moved\", l: 0, t: -500, w: 100, h: 560, parent: \"custom\" }]"),
                       ["none"], "スクリプトが末尾まで動かした中身(余地は 0)")
        XCTAssertEqual(try toTop("[{ id: \"custom\", l: 0, t: 0, w: 100, h: 60, overflow: \"visible\", room: 500 }]"), ["none"], "overflow の指定が無い枠")
        XCTAssertEqual(try toTop(plain, setup: "all[0].tagName = 'CANVAS';"), ["none"])
        XCTAssertEqual(try toTop(plain, setup: "all[0].touchAction = 'none';"), ["none"])
        XCTAssertEqual(try toTop(plain, setup: "window.visualViewport.offsetTop = 30; window.visualViewport.height = 50;"), ["none"], "拡大中")
    }

    /// 答えない裏のタブに評価の締切を払わず、アドレス欄の値で表のタブを先に試す(`readFromTabs`・`AndroidPageInput` と同じ)
    func testTheEdgeJumpRanksTabsAndChecksThemCheaplyFirst() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTAndroid/AndroidWebViewDOM.swift"), encoding: .utf8)
        let body = try XCTUnwrap(source.components(separatedBy: "static func scrollToEdge(").last?.components(separatedBy: "static func edgeJavaScript(").first)
        XCTAssertTrue(body.contains("urlBarValue: urlBarValue"))
        XCTAssertTrue(body.contains("timeout: livenessTimeout"))
        XCTAssertTrue(body.contains("return sawNone || visibleTabOnly ? \"none\" : nil"), "一度答えなかっただけで、端送りを使えないと控える")
        let driver = try String(contentsOf: root.appendingPathComponent("Sources/FTAndroid/AndroidDriver.swift"), encoding: .utf8)
        XCTAssertTrue(driver.contains("urlBarValue: lastURLBarValue"))
        XCTAssertTrue(driver.contains("lastURLBarValue = AndroidWebViewDOM.urlBarValue(in: snapshot.elements)"))
    }

    /// 答えは「1 より大きく動いた」で読まれるので、ちょうど 1 の動きで止まらず次の枠を試す
    func testAOnePixelMoveIsNotTakenAsTheJump() throws {
        XCTAssertEqual(try jumps("[{ id: \"list\", l: 0, t: 0, w: 100, h: 100, room: 500 }]", pageRoom: 300, setup: "root.scrollTop = 299;"), ["page,list"])
    }

    /// 見えている窓にまだ余地があれば端と言わない(拡大中・横へはみ出してレイアウトの窓が大きいページ)
    func testThePageIsNotAtItsEdgeWhileTheVisibleWindowCanMove() throws {
        func reply(toEnd: Bool, windowTop: Int, height: Int = 50, layout: Int = 100) throws -> [String] {
            try jumps("[]", pageRoom: 300, toEnd: toEnd, setup: """
            root.scrollTop = \(toEnd ? 300 : 0); window.innerHeight = \(layout); window.visualViewport.offsetTop = \(windowTop); window.visualViewport.height = \(height);
            """)
        }
        XCTAssertEqual(try reply(toEnd: false, windowTop: 30), ["none"])
        XCTAssertEqual(try reply(toEnd: false, windowTop: 0), ["edge"])
        XCTAssertEqual(try reply(toEnd: true, windowTop: 30), ["none"])
        XCTAssertEqual(try reply(toEnd: true, windowTop: 50), ["edge"])
        XCTAssertEqual(try reply(toEnd: true, windowTop: 0, height: 100, layout: 150), ["none"], "はみ出すページ")
        XCTAssertEqual(try reply(toEnd: true, windowTop: 50, height: 100, layout: 150), ["edge"])
    }

    /// 裏のタブは生きていても木に採らない
    func testAHiddenTabIsNotAlive() throws {
        let js = AndroidWebViewDOM.livenessJavaScript
        XCTAssertEqual(try evaluate(js, bodyOverflow: "visible", pageRoom: 0, inner: "[]"), "alive")
        XCTAssertNil(try evaluate(js, visibility: "hidden", bodyOverflow: "visible", pageRoom: 0, inner: "[]"))
    }
}
