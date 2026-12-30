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

    private func pageOf(_ boxes: String, pageRoom: Int, setup: String) throws -> JSContext {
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
          getComputedStyle: function (e) { return { overflowY: e.overflow, overflowX: "visible", display: e.display, flexDirection: e.flexDirection, writingMode: e.writingMode, position: e.position, transform: e.transform, touchAction: e.touchAction || "auto", overscrollBehaviorY: e.keeps }; } };
        var document = { visibilityState: "visible", scrollingElement: root, documentElement: root, body: body,
          querySelectorAll: function () { return [root, body].concat(all); },
          elementFromPoint: function (x, y) {
            for (var i = all.length - 1; i >= 0; i--) {
              var r = all[i].getBoundingClientRect(); if (x >= r.left && x < r.right && y >= r.top && y < r.bottom) return all[i];
            }
            return body; } };
        \(setup)
        """)
        XCTAssertNil(context.exception)
        return context
    }

    /// `times` 回撃って、毎回動いた箱の id(動かなければ端 = edge / 言い切らない = none)を返す
    private func jumps(_ boxes: String, pageRoom: Int = 0, toEnd: Bool = true, times: Int = 1, setup: String = "") throws -> [String] {
        let context = try pageOf(boxes, pageRoom: pageRoom, setup: setup)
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

    // MARK: - 払う前に聞く(`asksOnly`)

    /// 聞いた答え。位置は1つも変わらないこと
    private func asks(_ boxes: String, pageRoom: Int = 0, toEnd: Bool = false, setup: String = "") throws -> String? {
        let context = try pageOf(boxes, pageRoom: pageRoom, setup: setup)
        let places = "[root].concat(all).map(function (e) { return e.scrollTop; }).join()"
        let before = context.evaluateScript(places)?.toString()
        let reply = context.evaluateScript(AndroidWebViewDOM.edgeJavaScript(axis: "v", toEnd: toEnd, visibleTabOnly: true, asksOnly: true))?.toString()
        XCTAssertNil(context.exception)
        XCTAssertEqual(context.evaluateScript(places)?.toString(), before, "聞くだけで位置を変えた")
        return reply?.split(separator: "@").first.map(String.init)
    }

    func testAskingSaysWhetherTheFingerMovesAnything() throws {
        let rows = "{ id: \"rows\", l: 0, t: 0, w: 100, h: 400 }"
        XCTAssertEqual(try asks("[\(rows)]", pageRoom: 300), "still", "長いページの先頭")
        XCTAssertEqual(try asks("[\(rows)]", pageRoom: 300, toEnd: true), "moves")
        XCTAssertEqual(try asks("[{ id: \"rows\", l: 0, t: -40, w: 100, h: 400 }]", pageRoom: 300, setup: "root.scrollTop = 40;"), "moves")
        XCTAssertEqual(try asks("[{ id: \"text\", l: 0, t: 0, w: 100, h: 60 }]"), "still", "短いページ")
        XCTAssertEqual(try asks("[{ id: \"text\", l: 0, t: 0, w: 100, h: 60 }]", toEnd: true), "none", "末尾の側は言い切らない")
        let list = "{ id: \"list\", l: 0, t: 10, w: 100, h: 80, room: 500, at: AT }"
        func inner(_ at: Int) -> String { "[" + list.replacingOccurrences(of: "AT", with: "\(at)") + "]" }
        XCTAssertEqual(try asks(inner(200), pageRoom: 300), "inside", "ページは先頭でも、中の一覧がまだ動く")
        XCTAssertEqual(try asks(inner(0), pageRoom: 300, setup: "root.scrollTop = 30;"), "outside", "中の一覧は先頭で、動くのはページ")
        XCTAssertEqual(try asks(inner(0), pageRoom: 300), "still")
        XCTAssertEqual(try asks(inner(200)), "inside")
        let nested = "{ id: \"outer\", l: 0, t: 0, w: 100, h: 100, room: 300, at: 40 }, { id: \"list\", l: 0, t: 10, w: 100, h: 80, room: 500, at: 200, parent: \"outer\" }"
        XCTAssertEqual(try asks("[\(nested)]"), "moves", "中央を含む枠が2つなら、どちらが動くかは言わない")
        XCTAssertEqual(try asks(inner(0)), "still")
    }

    /// 末尾へ送る回: 送れるページが末尾に居るときだけ「端」。まだ動く物がある・ページに余地が無い・中を読めない・拡大中は言わない
    func testThePageSaysItIsAtItsEndOnlyWhenItScrolledThere() throws {
        let text = "[{ id: \"text\", l: 0, t: 0, w: 100, h: 60 }]", atEnd = "root.scrollTop = 300;"
        XCTAssertEqual(try asks(text, pageRoom: 300, toEnd: true, setup: atEnd), "end")
        XCTAssertEqual(try asks(text, pageRoom: 300, toEnd: true, setup: "root.scrollTop = 200;"), "moves")
        XCTAssertEqual(try asks("[{ id: \"list\", l: 0, t: 10, w: 100, h: 80, room: 500 }]", pageRoom: 300, toEnd: true, setup: atEnd), "inside")
        XCTAssertEqual(try asks("[{ id: \"list\", l: 0, t: 10, w: 100, h: 80, room: 500, at: 500 }]", pageRoom: 300, toEnd: true), "outside")
        XCTAssertEqual(try asks(text, pageRoom: 300, toEnd: true, setup: atEnd + "all[0].tagName = 'IFRAME';"), "none")
        XCTAssertEqual(try asks(text, pageRoom: 300, toEnd: true, setup: atEnd + "window.visualViewport.height = 50;"), "none")
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer("end"), .pageAtEnd)
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer("outside"), .canMoveOutside)
    }

    /// 答えに付ける位置は、ページと中央を含む枠のどれが動いても変わる
    func testTheReplyCarriesThePositionsThatCanMove() throws {
        let boxes = "[{ id: \"list\", l: 0, t: 10, w: 100, h: 80, room: 500, at: 200 }]"
        let context = try pageOf(boxes, pageRoom: 300, setup: "")
        let js = AndroidWebViewDOM.pageEdgeJavaScript(toEnd: false)
        func ask() -> String { context.evaluateScript(js)?.toString() ?? "" }
        let first = ask()
        XCTAssertTrue(first.hasPrefix("inside@0,10,100,80|"), first)
        XCTAssertEqual(ask(), first)
        context.evaluateScript("all[0].scrollTop = 150;")
        let moved = ask()
        XCTAssertNotEqual(moved, first)
        context.evaluateScript("root.scrollTop = 9;")
        XCTAssertNotEqual(ask(), moved)
        XCTAssertNil(context.exception)
        // 画面と、はみ出しを隠す外側の箱で切る。px へ直す
        let clipped = try pageOf("[{ id: \"hide\", l: 0, t: 20, w: 100, h: 60, overflow: \"hidden\" }, { id: \"list\", l: 0, t: 10, w: 100, h: 300, room: 500, parent: \"hide\" }]",
                                 pageRoom: 300, setup: "window.devicePixelRatio = 3; root.scrollTop = 30;")
        let outside = clipped.evaluateScript(js)?.toString() ?? ""
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer(outside), .canMoveOutside, outside)
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAreas(outside), [FTRect(x: 0, y: 60, width: 300, height: 180)])
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAreas("still|0,0"), [])
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAreas("inside@1,2|0"), [])
    }

    /// 動いている間の「まだ動く」を信じない(信じて払うと、着いた先頭でページを引っ張って再読み込みさせる)
    func testAMovingPageIsAskedAgainUntilItStops() async {
        func settled(_ replies: [String?], polls: Int = 100) async -> (String, asked: Int) {
            var rest = Array(replies.dropFirst()), asked = 0, left = polls
            let word = await AndroidWebViewDOM.settledPageReply(first: replies[0]!, pause: { moving in if moving { left -= 1 }; return left >= 0 },
                                                                ask: { asked += 1; return rest.isEmpty ? nil : rest.removeFirst() })
            return (String(word.prefix { $0 != "|" }), asked)
        }
        let coasting = await settled(["inside|0,300", "inside|0,120", "still|0,0", "inside|9,9"])
        XCTAssertEqual(coasting.0, "still")
        XCTAssertEqual(coasting.asked, 2, "端と答えたら聞き直さない")
        let resting = await settled(["inside|0,300", "inside|0,300", "still|0,0"])
        XCTAssertEqual(resting.0, "inside")
        XCTAssertEqual(resting.asked, 1)
        for word in ["still|0", "end|300", "none|0"] {
            let answer = await settled([word, "inside|1"])
            XCTAssertEqual(answer.asked, 0, word)
        }
        let endless = await settled(["moves|1", "moves|2", "moves|3", "moves|4"], polls: 2)
        XCTAssertEqual(endless.0, "moves", "止まらないページは最後の答えを使う")
        XCTAssertEqual(AndroidWebViewDOM.pageMotionProbeSeconds, 0.05)
        // 待てる秒が尽きていても、最初の1回の確かめはする
        let spent = await settled(["inside|0,9", "still|0,0"], polls: 0)
        XCTAssertEqual(spent.0, "still")
    }

    /// 動くのが中央に無い枠だけなら分けて答える(中央を払うと、その枠でなくページを引っ張る)
    func testAFrameOutsideTheCentreIsAnsweredApart() throws {
        let boxes = "[{ id: \"head\", l: 0, t: 0, w: 100, h: 40 }, { id: \"below\", l: 0, t: 70, w: 100, h: 30, room: 500, at: 80 }]"
        XCTAssertEqual(try asks(boxes, pageRoom: 300), "aside")
        XCTAssertEqual(try asks(boxes, pageRoom: 300, setup: "root.scrollTop = 30;"), "moves")
        // 動く枠の位置を全部付ける(中央の枠の箱では切らない)
        func places(_ boxes: String) throws -> [FTRect] {
            let reply = try pageOf(boxes, pageRoom: 300, setup: "").evaluateScript(AndroidWebViewDOM.pageEdgeJavaScript(toEnd: false))?.toString() ?? ""
            XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer(reply), .canMoveAside, reply)
            return AndroidWebViewDOM.pageEdgeAreas(reply)
        }
        let centre = "{ id: \"clip\", l: 0, t: 45, w: 100, h: 10, overflow: \"hidden\" }", below = "{ id: \"below\", l: 0, t: 70, w: 100, h: 30, room: 500, at: 80 }"
        XCTAssertEqual(try places("[\(centre), \(below)]"), [FTRect(x: 0, y: 70, width: 100, height: 30)])
        XCTAssertEqual(Set(try places("[\(centre), \(below), { id: \"above\", l: 0, t: 0, w: 100, h: 40, room: 500, at: 80 }]").map(\.y)), [0, 70])
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAreas("aside@0,0,1,1@0,x,1,1|3"), [], "読めない枠を黙って減らさない")
    }

    /// 中央の縦線に掛からず、いちばん大きくもない一覧だけが途中でも、先頭へ送る回はその枠を言う(言わないと既定の払いがページを引っ張る)
    func testAMovedListBesideTheCentreIsAlwaysReported() throws {
        func reply(_ boxes: String, toEnd: Bool = false, setup: String = "") throws -> String {
            try pageOf(boxes, pageRoom: 0, setup: setup).evaluateScript(AndroidWebViewDOM.pageEdgeJavaScript(toEnd: toEnd))?.toString() ?? ""
        }
        func lists(_ left: Int, _ right: Int) -> String {
            "[{ id: \"kou\", l: 0, t: 55, w: 52, h: 45, room: 500, at: \(left) }, { id: \"otsu\", l: 52, t: 55, w: 48, h: 45, room: 500, at: \(right) }]"
        }
        let rightOnly = try reply(lists(0, 80))
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer(rightOnly), .canMoveAside, rightOnly)
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAreas(rightOnly), [FTRect(x: 52, y: 55, width: 48, height: 45)])
        XCTAssertEqual(Set(AndroidWebViewDOM.pageEdgeAreas(try reply(lists(80, 80))).map(\.x)), [0, 52], "両方途中なら両方")
        // サイドバーだけが途中で、中央の本文は先頭
        let side = "[{ id: \"side\", l: 0, t: 0, w: 30, h: 100, room: 500, at: 80 }, { id: \"main\", l: 30, t: 0, w: 70, h: 100, room: 500 }]"
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAreas(try reply(side)), [FTRect(x: 0, y: 0, width: 30, height: 100)])
        // 脇の枠が動いている間は答えが変わる(変わらないと、惰性の途中を止まったと読む)
        XCTAssertNotEqual(try reply(lists(0, 80)), try reply(lists(0, 60)))
        XCTAssertEqual(try reply(lists(0, 80)), rightOnly)
        // 末尾へ送る回は足さない
        XCTAssertNotEqual(AndroidWebViewDOM.pageEdgeAnswer(try reply(lists(500, 80), toEnd: true)), .canMoveAside)
        // 中央を払っても引っ張らない・払わないと動かない作り(拡大中・中央が IFRAME・引っ張りを切ったページ)は脇の枠を先にしない
        for setup in ["window.visualViewport.offsetTop = 30; window.visualViewport.height = 50;", "all[1].tagName = 'IFRAME';",
                      "all[1].keeps = 'contain';", "window.navigator = { userAgent: 'Chrome/146.0.0.0' }; root.keeps = 'contain';"] {
            XCTAssertNotEqual(AndroidWebViewDOM.pageEdgeAnswer(try reply(side, setup: setup)), .canMoveAside, setup)
        }
        // 端送りはその枠を動かさず、もう動かないと答える(引っ張らない)
        XCTAssertEqual(try jumps(lists(0, 80), pageRoom: 0, toEnd: false)[0], "edge")
    }

    /// 答えたとおりに端送りが動く(聞いた相手と動かす相手が割れない)
    func testAskingAgreesWithTheEdgeJump() throws {
        for (boxes, room) in [("[{ id: \"list\", l: 0, t: 10, w: 100, h: 80, room: 500, at: 200 }]", 300),
                              ("[{ id: \"side\", l: 0, t: 0, w: 30, h: 100, room: 500, at: 9 }, { id: \"below\", l: 30, t: 70, w: 70, h: 30, room: 500, at: 80 }]", 0)] {
            XCTAssertTrue(try ["moves", "inside", "aside"].contains(asks(boxes, pageRoom: room)), boxes)
            XCTAssertFalse(try ["edge", "none"].contains(jumps(boxes, pageRoom: room, toEnd: false)[0]), boxes)
        }
    }

    /// スクリプトが指で動かしうる作り・動いた跡のある作りは「動かない」と言わない(言うと、払えば届いた物を探さずに終える)
    func testAskingDoesNotClaimTheTopWhenAScriptMayMoveIt() throws {
        let text = "[{ id: \"text\", l: 0, t: 0, w: 100, h: 60 }]"
        XCTAssertEqual(try asks(text, pageRoom: 300, setup: "all[0].touchAction = 'pan-x';"), "none")
        XCTAssertEqual(try asks(text, pageRoom: 300, setup: "all[0].tagName = 'CANVAS';"), "none")
        XCTAssertEqual(try asks(text, pageRoom: 300, setup: "all[0].tagName = 'IFRAME';"), "none")
        XCTAssertEqual(try asks(text, pageRoom: 300, setup: "window.visualViewport.offsetTop = 30; window.visualViewport.height = 50;"), "none", "拡大中")
        XCTAssertEqual(try asks("[{ id: \"custom\", l: 0, t: 0, w: 100, h: 60, overflow: \"hidden\", room: 500 }]", pageRoom: 300), "none", "隠れてはみ出す箱")
        XCTAssertEqual(try asks("[{ id: \"custom\", l: 0, t: 20, w: 100, h: 60, overflow: \"hidden\" }, { id: \"moved\", l: 0, t: 5, w: 100, h: 75, parent: \"custom\" }]",
                                pageRoom: 300), "none", "切り抜いた枠の上へ出た中身")
        XCTAssertEqual(try asks("[{ id: \"up\", l: 0, t: -50, w: 100, h: 100 }]", pageRoom: 300), "none", "画面の上へ出た中身")
        // 送りの向きが変わる枠: 裏返しは枠の末尾側が画面の上・逆積みは 0 が下端
        let flipped = "[{ id: \"list\", l: 0, t: 0, w: 100, h: 100, room: 500, at: AT, flip: true }]"
        XCTAssertEqual(try asks(flipped.replacingOccurrences(of: "AT", with: "0")), "inside")
        XCTAssertEqual(try asks(flipped.replacingOccurrences(of: "AT", with: "500")), "still")
        XCTAssertEqual(try asks("[{ id: \"chat\", l: 0, t: 0, w: 100, h: 100, room: 500 }]",
                                setup: "all[0].display = 'flex'; all[0].flexDirection = 'column-reverse';"), "inside", "逆積みの 0 は下端")
        XCTAssertEqual(try asks(text, pageRoom: 300, setup: "root.writingMode = 'vertical-rl';"), "none")
    }

    /// 画面の上の外に置いた「本文へ移動」は、送って出てくる物ではない。同じ位置の区画・行き先の無いリンクは言い切らない
    func testASkipLinkAboveTheScreenIsNotContentToScrollTo() throws {
        func reply(_ setup: String) throws -> String? {
            try asks("[{ id: \"up\", l: 0, t: -40, w: 60, h: 30, position: \"absolute\" }, { id: \"text\", l: 0, t: 0, w: 100, h: 60 }]", pageRoom: 300, setup: setup)
        }
        func link(_ href: String) -> String {
            "all[0].tagName = 'A'; all[0].getAttribute = function () { return '\(href)'; }; document.getElementById = function (id) { return id === 'text' ? all[1] : null; };"
        }
        XCTAssertEqual(try reply(link("#text")), "still")
        XCTAssertEqual(try reply(link("#/next")), "none")
        XCTAssertEqual(try reply(link("/next")), "none")
        XCTAssertEqual(try reply(link("#text") + "all[0].position = 'static';"), "none")
        XCTAssertEqual(try reply(""), "none", "1画面ずつ動かす区画が、ちょうど上の外に居る形")
    }

    /// 引っ張っても再読み込みにならないページは払う(引くと前の発言を足す作りは、払わないと届かない)。
    /// Chrome 140 からは html の指定だけ、それより前は html の overflow が visible なら body の指定が効く
    func testAPageThatIsNotReloadedByAPullIsSwiped() throws {
        func reply(chrome: Int?, html: String = "auto", body: String = "auto", at: Int = 0) throws -> String? {
            let agent = chrome.map { "window.navigator = { userAgent: 'Mozilla/5.0 (Linux; Android 10; K) Chrome/\($0).0.0.0 Mobile Safari/537.36' };" } ?? ""
            return try asks("[{ id: \"text\", l: 0, t: 0, w: 100, h: 60 }]", pageRoom: 300,
                            setup: "\(agent) root.keeps = '\(html)'; body.keeps = '\(body)'; root.scrollTop = \(at);")
        }
        XCTAssertEqual(try reply(chrome: 149, html: "contain"), "none")
        XCTAssertEqual(try reply(chrome: 149, html: "none"), "none")
        XCTAssertEqual(try reply(chrome: 149), "still")
        XCTAssertEqual(try reply(chrome: 149, body: "contain"), "still", "body の指定はページに効かない")
        XCTAssertEqual(try reply(chrome: 139, body: "contain"), "none")
        XCTAssertEqual(try reply(chrome: 139, html: "contain"), "still")
        XCTAssertEqual(try reply(chrome: nil, html: "contain"), "still", "版が読めなければ払わない")
        XCTAssertEqual(try reply(chrome: 149, html: "contain", at: 40), "moves")
        // 画面の中央の枠が引っ張りを止める形も、ページは再読み込みにならない
        let list = "[{ id: \"list\", l: 0, t: 10, w: 100, h: 80, room: 500, at: AT, keeps: true }]"
        XCTAssertEqual(try asks(list.replacingOccurrences(of: "AT", with: "0"), pageRoom: 300), "none")
        XCTAssertEqual(try asks(list.replacingOccurrences(of: "AT", with: "200"), pageRoom: 300), "inside")
        XCTAssertEqual(try asks("[{ id: \"head\", l: 0, t: 0, w: 100, h: 40 }, { id: \"below\", l: 0, t: 70, w: 100, h: 30, room: 500, keeps: true }]", pageRoom: 300),
                       "still", "中央に無い枠の指定は効かない")
    }

    func testOnlyACertainReplyBecomesAnAnswer() {
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer("moves"), .canMove)
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer("inside"), .canMoveInside)
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer("aside"), .canMoveAside)
        XCTAssertEqual(AndroidWebViewDOM.pageEdgeAnswer("still"), .atEdge)
        XCTAssertNil(AndroidWebViewDOM.pageEdgeAnswer("none"))
        XCTAssertNil(AndroidWebViewDOM.pageEdgeAnswer("hidden"))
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
