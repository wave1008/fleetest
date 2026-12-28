// 文字入力が何も起こさず(別の欄を壊して)成功になる形の直し。端末でしか動かない側(in-app・ランナー・Android ブリッジ)は配線の走査で守る。

import WebKit
import XCTest
@testable import FTCore

@MainActor
final class TextEntrySilentSuccessTests: XCTestCase {

    private final class Loaded: NSObject, WKNavigationDelegate {
        var done: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
    }

    /// 欄を指定しない打鍵の前の確かめ: どこにも焦点が無いときだけ 'none'(欄・編集できる本文・中を読めない焦点は 'some')
    func testThePageSaysWhetherAnythingHasTheFocus() async throws {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 600)), loaded = Loaded()
        web.navigationDelegate = loaded
        await withCheckedContinuation { next in
            loaded.done = { next.resume() }
            web.loadHTMLString("""
                <!doctype html><body><input id=a><input id=off disabled><div id=rich contenteditable>本文</div><div id=host></div>
                <script>host.attachShadow({mode:'closed'}).innerHTML = "<input>"; window.closedHost = host;</script>
                """, baseURL: nil)
        }
        func answer(_ before: String) async throws -> String? {
            _ = try await web.evaluateJavaScript("document.activeElement && document.activeElement.blur(); \(before); ''")
            return try await web.evaluateJavaScript(WebViewDOM.focusPresenceJavaScript) as? String
        }
        let nothing = try await answer("0")
        XCTAssertEqual(nothing, "none")
        let disabled = try await answer("off.focus()")
        XCTAssertEqual(disabled, "none")
        let field = try await answer("a.focus()")
        XCTAssertEqual(field, "some")
        let rich = try await answer("rich.focus()")
        XCTAssertEqual(rich, "some")
    }

    func testOnlyAnEmptyWebFieldSkipsTheBlindDeletes() {
        XCTAssertTrue(BlindDeletePolicy.isKnownEmptyWebField(value: nil, onWebPage: { true }))
        XCTAssertTrue(BlindDeletePolicy.isKnownEmptyWebField(value: "", onWebPage: { true }))
        // ネイティブの欄の空白だけの中身は値に出ないことがある = 当て推量の削除を残す
        XCTAssertFalse(BlindDeletePolicy.isKnownEmptyWebField(value: nil, onWebPage: { false }))
        // 値がプレースホルダと同じ形は中身かもしれない
        XCTAssertFalse(BlindDeletePolicy.isKnownEmptyWebField(value: "お名前", onWebPage: { true }))
        XCTAssertFalse(BlindDeletePolicy.isKnownEmptyWebField(value: "  ", onWebPage: { true }))
    }

    /// 改行の欄が木から落ちた Enter の断りは、同じ手を繰り返せと言わず、通る書き方を言う
    func testTheSqueezedMultiLineRefusalNamesAWayThatWorks() {
        let advice = StepExecutor.pressEnterRefusalAdvice(isAndroid: true, stopped: false, stoppedCommand: nil,
                                                          multiLineNotInTree: true)
        XCTAssertTrue(advice.contains(#"type("<field>", "first line\nsecond line")"#), advice)
        XCTAssertFalse(advice.contains("then press Enter again"), advice)
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheInAppBridgeChecksThePageAndMovesTheCaretForRefLessTyping() throws {
        let bridge = try source("InAppBridge/Sources/InAppBridge.swift")
        XCTAssertTrue(bridge.contains("try requireFocusOnPage(action: \"type\")"))
        XCTAssertTrue(bridge.contains("try requireFocusOnPage(action: \"clear\")"))
        XCTAssertTrue(bridge.contains("InAppWebViewDOM.hasFocus(webView: web, by: deadline) == false"))
        XCTAssertTrue(bridge.contains("let followsFieldTap = req.ref == nil && lastRefTap?.tappedInput == true"))
        XCTAssertTrue(bridge.contains("if tappedField || followsFieldTap { FTMoveCursorToEndInFirstResponder() }"))
        // 記録は読んでから捨てる(順が逆だとカーソルは送られない)
        let read = try XCTUnwrap(bridge.range(of: "let followsFieldTap ="))
        let drop = try XCTUnwrap(bridge.range(of: "if req.ref == nil { lastRefTap = nil }", range: read.upperBound..<bridge.endIndex))
        XCTAssertLessThan(read.upperBound, drop.lowerBound)
    }

    func testTheRunnerAsksBeforeTheBlindDeletes() throws {
        let runner = try source("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift")
        XCTAssertTrue(runner.contains("!BlindDeletePolicy.isKnownEmptyWebField(value: focused.value as? String,"))
        XCTAssertTrue(runner.contains("Self.isInputType(focused.elementType) && isWebField(app, focused)"))
    }

    /// ACTION_IME_ENTER はフィールドのアクションを届けない = ブリッジが注記を返し、ホストが拾う
    func testTheAndroidEnterNoteReachesTheHost() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/InputInjector.java")
        XCTAssertTrue(java.contains("String note = imeActionNotDeliveredNote(focus, parseEditor(served.editorBlock, focus.getPackageName()));"))
        XCTAssertTrue(java.contains("if (editor == null || editor[2] != 0) return null;"))
        XCTAssertTrue(java.contains("name == null || isComposeNode(focus) || !isTextViewNode(focus)"))
        XCTAssertTrue(try source("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java")
            .contains("String note = InputInjector.pressImeEnter(ua());"))
        let host = try source("Sources/FTAndroid/AndroidDriver+TextInput.swift")
        XCTAssertTrue(host.contains("if let note { pendingTypeNote = [pendingTypeNote, note]"))
    }
}
