// ブラウザの欄への CDP の入力: 押す点の座標の写しと、ページ側の焦点の判定(本番の JS を JavaScriptCore で評価する)

import XCTest
import JavaScriptCore
@testable import FTAndroid
@testable import FTCore

final class AndroidPageInputTests: XCTestCase {
    /// 木の座標(`WebViewDOM.elements`)から戻した点が、元の CSS 座標になる(密度・拡大・見えている範囲のずれを両軸で)
    func testPagePointIsTheInverseOfTheTreeCoordinates() throws {
        let payload = try WebViewDOM.decode("""
        {"viewport":{"offsetLeft":10,"offsetTop":50,"scale":2,"width":360,"height":640,"pageLeft":0,"pageTop":0},
         "nodes":[{"role":"textField","x":30,"y":100,"width":40,"height":20}]}
        """)
        let frame = FTRect(x: 24, y: 142, width: 1080, height: 1500)
        let field = try XCTUnwrap(WebViewDOM.elements(payload: payload, webViewFrame: frame, density: 3, startingRef: 1).first)
        let page = AndroidBrowserPage(packageID: "p", route: .browser(socket: "s"), urlBarValue: nil, fields: [1], inAccessibilityTree: false,
                                      frame: frame, density: 3, viewport: try XCTUnwrap(payload.viewport))
        let point = page.pagePoint(x: field.frame.centerX, y: field.frame.centerY)
        XCTAssertEqual(point.x, 50, accuracy: 0.001)
        XCTAssertEqual(point.y, 110, accuracy: 0.001)
    }

    /// `active` = 押した後の焦点、`hit` = 押した点の要素。押す前の焦点は `before`
    private func answer(before: String, hit: String, active: String, visibility: String = "visible", richOnly: Bool = false) throws -> String {
        let context = try XCTUnwrap(JSContext())
        var failure: String?
        context.exceptionHandler = { _, exception in failure = exception?.toString() }
        context.evaluateScript("""
        function El(tag, type, label) { this.tagName = tag; this.type = type; this._label = label || null; }
        El.prototype.contains = function (o) { return o === this; };
        El.prototype.closest = function () { return this._label; };
        var a = new El("INPUT", "text"), b = new El("INPUT", "text"), check = new El("INPUT", "checkbox"), rich = new El("DIV"), body = new El("BODY");
        rich.isContentEditable = true;
        var caption = new El("SPAN", undefined, { control: b });
        var window = {};
        var document = { visibilityState: "\(visibility)", activeElement: \(before), hasFocus: function () { return true; },
                         elementFromPoint: function () { return \(hit); } };
        """)
        let armed = context.evaluateScript(AndroidPageInput.focusJavaScript(armAt: (1, 2), richOnly: richOnly))?.toString()
        if richOnly, armed == "none" { return "none" }
        context.evaluateScript("document.activeElement = \(active);")
        let value = context.evaluateScript(AndroidPageInput.focusJavaScript(armAt: nil, usesArmed: true))?.toString()
        XCTAssertNil(failure)
        return try XCTUnwrap(value)
    }

    /// 押した欄に焦点が移った回だけ打つ。前からの焦点が別の欄に残っている回(押しても移らなかった)は打たない
    func testOnlyTheTappedFieldIsAccepted() throws {
        XCTAssertEqual(try answer(before: "body", hit: "a", active: "a"), "field")
        XCTAssertEqual(try answer(before: "a", hit: "a", active: "a"), "field", "もう焦点のある欄を押した")
        XCTAssertEqual(try answer(before: "a", hit: "b", active: "a"), "other")
        XCTAssertEqual(try answer(before: "b", hit: "caption", active: "b"), "field", "label を押した")
        XCTAssertEqual(try answer(before: "body", hit: "check", active: "check"), "none", "文字を打てない欄")
        XCTAssertEqual(try answer(before: "body", hit: "a", active: "a", visibility: "hidden"), "hidden", "裏のタブ")
    }

    /// アプリの中の WebView は書式の付く欄だけを相手にする(それ以外はブリッジの SET_TEXT)
    func testOnlyRichFieldsAreTakenInAnAppWebView() throws {
        XCTAssertEqual(try answer(before: "body", hit: "rich", active: "rich", richOnly: true), "field")
        XCTAssertEqual(try answer(before: "body", hit: "a", active: "a", richOnly: true), "none")
        XCTAssertEqual(try answer(before: "body", hit: "rich", active: "rich"), "field")
        // 押さずに焦点の欄へ打つ回(armAt なし)も、普通の欄は相手にしない
        XCTAssertEqual(try focused("a", richOnly: true), "none")
        XCTAssertEqual(try focused("rich", richOnly: true), "field")
        XCTAssertEqual(try focused("a", richOnly: false), "field")
    }

    private func focused(_ active: String, richOnly: Bool) throws -> String {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var a = { tagName: "INPUT", type: "text" }, rich = { tagName: "DIV", isContentEditable: true }, window = {};
        var document = { visibilityState: "visible", activeElement: \(active), hasFocus: function () { return true; } };
        """)
        return try XCTUnwrap(context.evaluateScript(AndroidPageInput.focusJavaScript(armAt: nil, richOnly: richOnly))?.toString())
    }

    /// 偽の入力欄で `caretJavaScript` を評価し、答えと呼ばれた操作を返す
    private func caret(selectAll: Bool, value: String = "abc", throwsOnPlace: Bool = false) throws -> (answer: String, calls: String) {
        let context = try XCTUnwrap(JSContext())
        var failure: String?
        context.exceptionHandler = { _, exception in failure = exception?.toString() }
        context.evaluateScript("""
        var calls = [];
        var a = { value: "\(value)", tagName: "INPUT",
                  select: function () { calls.push("select"); },
                  setSelectionRange: function (s, e) { if (\(throwsOnPlace)) throw new Error("no"); calls.push("range " + s + "," + e); } };
        var document = { activeElement: a };
        """)
        let answer = context.evaluateScript(AndroidPageInput.caretJavaScript(selectAll: selectAll))?.toString()
        let calls = context.evaluateScript("calls.join(';')")?.toString()
        XCTAssertNil(failure)
        return (try XCTUnwrap(answer), try XCTUnwrap(calls))
    }

    /// カーソルは末尾へ置き、置けない型は unplaced。全選択は select() だけ
    func testTheCaretGoesToTheEndOrSelectsAll() throws {
        XCTAssertEqual(try caret(selectAll: false, throwsOnPlace: true).answer, "unplaced")
        let placed = try caret(selectAll: false)
        XCTAssertEqual(placed.answer, "filled")
        XCTAssertEqual(placed.calls, "range 3,3")
        XCTAssertEqual(try caret(selectAll: false, value: "").answer, "empty")
        let all = try caret(selectAll: true)
        XCTAssertEqual(all.answer, "filled")
        XCTAssertEqual(all.calls, "select")
    }

    /// 打った後に読む値は先頭に印が付く(空の欄と欄でないものを分ける)
    func testTheFocusedValueIsMarked() throws {
        let context = try XCTUnwrap(JSContext())
        func read(_ element: String) -> String? {
            context.evaluateScript("var document = { activeElement: \(element) };")
            let value = context.evaluateScript(AndroidPageInput.focusedValueJavaScript)
            return value?.isNull == true ? nil : value?.toString()
        }
        XCTAssertEqual(read("{ value: 'ab' }"), "=ab")
        XCTAssertEqual(read("{ value: '' }"), "=")
        XCTAssertNil(read("{}"))
    }

    /// 欄が受け取らなかった・切った文字列は注記する(値は載せない)。追記・改行の入った欄は読めたと数える
    func testTextThePageDidNotKeepIsNoted() {
        XCTAssertNil(AndroidPageInput.unreadNote(typed: "abc", value: "=xxabc"))
        XCTAssertNil(AndroidPageInput.unreadNote(typed: "a b\nc", value: "=a\u{A0}bc"))
        for value in ["=", "=ab"] {
            XCTAssertTrue(AndroidPageInput.unreadNote(typed: "abc", value: value)?.contains("does not hold the typed text") == true, value)
        }
        // 継ぎ足しは、途中へ入った回と受け取らなかった回も言う
        XCTAssertNil(AndroidPageInput.unreadNote(typed: "a", value: "=bananaa", appendedTo: "=banana"))
        for value in ["=bana1na", "=banana"] {
            XCTAssertNotNil(AndroidPageInput.unreadNote(typed: value == "=banana" ? "a" : "1", value: value, appendedTo: "=banana"), value)
        }
        XCTAssertTrue(AndroidPageInput.unreadNote(typed: "abc", value: nil)?.contains("could not be read back") == true)
    }
}
