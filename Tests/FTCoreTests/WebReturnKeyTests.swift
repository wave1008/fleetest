// iOS in-app の Web の欄への改行キーと打鍵。キーのイベントだけでは複数行の欄に改行が入らず、本文の分け方は
// WebTypingRoomTests。ページの答え(JS)は本物の WKWebView で、ブリッジの配線は走査で守る

import WebKit
import XCTest
@testable import FTCore

@MainActor
final class WebReturnKeyTests: XCTestCase {

    private final class Loaded: NSObject, WKNavigationDelegate {
        var done: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
    }

    private func page() async -> (WKWebView, Loaded) {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 600)), loaded = Loaded()
        web.navigationDelegate = loaded
        await withCheckedContinuation { next in
            loaded.done = { next.resume() }
            web.loadHTMLString("""
                <!doctype html><body><input id=a><textarea id=t></textarea><textarea id=ro readonly></textarea>
                <div id=rich contenteditable>x</div><textarea id=chat></textarea><textarea id=quiet></textarea>
                <textarea id=mover></textarea><textarea id=send>やあ</textarea>
                <div id=editor contenteditable><p>一</p></div><iframe id=frame srcdoc="<textarea id=inner></textarea>"></iframe>
                <script>
                chat.addEventListener('keydown', function (e) { e.preventDefault(); e.stopPropagation(); });
                quiet.addEventListener('keypress', function (e) { e.preventDefault(); });
                mover.addEventListener('keydown', function () { a.focus(); });
                // Enter を断らず、改行が約 200ms 来なければ自分で段落を足す編集器(ProseMirror 系の形)
                var pending = null;
                function paragraph() { pending = null; editor.appendChild(document.createElement('p')).textContent = '二'; }
                editor.addEventListener('keydown', function () { pending = setTimeout(paragraph, window.patience || 200); });
                editor.addEventListener('input', function () { clearTimeout(pending); pending = null; });
                // Enter で送信して欄を空にする(断らない)
                send.addEventListener('keydown', function () { if (!window.lateSend) send.value = ''; });
                function key(el) {
                  ['keydown', 'keypress'].forEach(function (kind) {
                    el.dispatchEvent(new KeyboardEvent(kind, { key: 'Enter', bubbles: true, cancelable: true, composed: true }));
                  });
                }
                </script>
                """, baseURL: nil)
        }
        return (web, loaded)
    }

    private func js(_ web: WKWebView, _ script: String) async throws -> String? {
        try await web.evaluateJavaScript(script) as? String
    }

    private func outcome(_ web: WKWebView, focus: String, then act: String) async throws -> String? {
        _ = try await js(web, "document.activeElement.blur(); \(focus).focus(); ''")
        let watching = try await js(web, WebViewDOM.watchReturnJavaScript)
        XCTAssertEqual(watching, "watching", focus)
        _ = try await js(web, "\(act); ''")
        return try await js(web, WebViewDOM.returnOutcomeJavaScript)
    }

    func testOnlyAnUnhandledReturnInAMultiLineFieldNeedsALine() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (focus, act, expected) in [
            ("t", "0", "waiting"), ("t", "key(t)", "line"), ("rich", "key(rich)", "line"),
            // 1行の欄・読み取り専用・ページが引き取った欄・焦点が移った欄には入れない
            ("a", "key(a)", "done"), ("ro", "key(ro)", "done"), ("chat", "key(chat)", "done"), ("quiet", "key(quiet)", "done"),
            ("mover", "key(mover)", "done"),
            // もう書かれた改行を重ねない / キーより前の書き込みは数えない / ページが自分で起こした input は数えない
            ("t", "key(t); document.execCommand('insertText', false, 'x')", "done"),
            ("t", "document.execCommand('insertText', false, 'x'); key(t)", "line"),
            ("t", "key(t); t.dispatchEvent(new Event('input', { bubbles: true }))", "line"),
            // 別の回の耳を残さない
            ("t", "0", "waiting"),
        ] {
            let answer = try await outcome(web, focus: focus, then: act)
            XCTAssertEqual(answer, expected, "\(focus): \(act)")
        }
        _ = try await js(web, "window.__fleetestReturn = null; ''")
        let gone = try await js(web, WebViewDOM.returnOutcomeJavaScript)
        XCTAssertEqual(gone, "gone", "ページが変わった")
    }

    /// 本物のキーボードの改行と同じ口(WKWebView の insertText:)
    private func insertLine(_ web: WKWebView) throws {
        try XCTSkipUnless(web.responds(to: #selector(NSTextInputClient.insertText(_:replacementRange:))))
        unsafeBitCast(web, to: NSTextInputClient.self).insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func paragraphs(_ web: WKWebView) async throws -> String? {
        try await js(web, "String(editor.children.length)")
    }

    /// 編集器が自分で段落を足した後は 'changed' = 改行を入れない
    func testAnEditorThatAddsItsOwnParagraphGetsNoSecondLine() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        _ = try await js(web, "editor.focus(); ''")
        _ = try await js(web, WebViewDOM.watchReturnJavaScript)
        _ = try await js(web, "key(editor); ''")
        let deadline = Date().addingTimeInterval(5)
        while try await paragraphs(web) != "2", Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        let answer = try await js(web, WebViewDOM.returnOutcomeJavaScript), count = try await paragraphs(web)
        XCTAssertEqual(answer, "changed")
        XCTAssertEqual(count, "2", "増える段落は1つ")
    }

    /// すぐ入れた改行は編集器が受け取り、自分の段落を足すのをやめる
    func testAPromptLineReachesTheEditorBeforeItsOwnParagraph() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        _ = try await js(web, "window.patience = 60000; editor.focus(); getSelection().selectAllChildren(editor); getSelection().collapseToEnd(); ''")
        _ = try await js(web, WebViewDOM.watchReturnJavaScript)
        _ = try await js(web, "key(editor); ''")
        let before = try await js(web, WebViewDOM.returnOutcomeJavaScript)
        XCTAssertEqual(before, "line")
        try insertLine(web)
        let after = try await js(web, WebViewDOM.returnOutcomeJavaScript), count = try await paragraphs(web)
        let waiting = try await js(web, "String(pending)")
        XCTAssertEqual(after, "done")
        XCTAssertEqual(count, "2", "増える段落は1つ")
        XCTAssertEqual(waiting, "null")
    }

    /// 'line' と答えた後、改行が届く前にページが書いたら、届いた改行を止める
    func testALineThatArrivesAfterThePagesOwnWriteIsStopped() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        for (focus, act, value) in [("editor", "clearTimeout(pending); paragraph()", "String(editor.children.length)"),
                                    ("send", "send.value = ''", "'[' + send.value + ']'")] {
            _ = try await js(web, "window.patience = 60000; window.lateSend = true; \(focus).focus(); ''")
            _ = try await js(web, WebViewDOM.watchReturnJavaScript)
            _ = try await js(web, "key(\(focus)); ''")
            let before = try await js(web, WebViewDOM.returnOutcomeJavaScript)
            XCTAssertEqual(before, "line", focus)
            _ = try await js(web, "\(act); ''")
            let written = try await js(web, value)
            try insertLine(web)
            let after = try await js(web, WebViewDOM.returnOutcomeJavaScript), left = try await js(web, value)
            XCTAssertEqual(after, "changed", focus)
            XCTAssertEqual(left, written, "\(focus): 改行が残った")
        }
        // 耳を外した後の改行は止めない
        _ = try await js(web, WebViewDOM.stopWatchingReturnJavaScript)
        _ = try await js(web, "t.value = ''; t.focus(); ''")
        try insertLine(web)
        let typed = try await js(web, "t.value")
        XCTAssertEqual(typed, "\n")
    }

    func testAFieldEmptiedBySendingGetsNoLine() async throws {
        let (web, loaded) = await page()
        withExtendedLifetime(loaded) {}
        let answer = try await outcome(web, focus: "send", then: "key(send)")
        XCTAssertEqual(answer, "changed")
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheInAppBridgeAsksThePageAroundTheReturnKey() throws {
        let bridge = try source("InAppBridge/Sources/InAppBridge.swift")
        let enter = try XCTUnwrap(bridge.range(of: "private func handlePressEnter()"))
        let body = bridge[enter.upperBound...]
        let watch = try XCTUnwrap(body.range(of: "let returnWatch = watchReturn()"))
        let send = try XCTUnwrap(body.range(of: "inserted = FTPressEnterOnComposeFirstResponder()"))
        let finish = try XCTUnwrap(body.range(of: "try finishReturn(returnWatch, settle: settleAfterReturn(textTyped: false), "
                                                 + "insertLine: insertLineBreak(on: returnWatch, textTyped: false))"))
        XCTAssertLessThan(watch.lowerBound, send.lowerBound)
        XCTAssertLessThan(send.lowerBound, finish.lowerBound)
        XCTAssertTrue(bridge.contains("var returnWatch = hasTrailingNewline ? watchReturn() : nil"))
        XCTAssertEqual(bridge.components(separatedBy: "finishReturn(returnWatch").count - 1, 2)
        XCTAssertTrue(bridge.contains("settle: settleAfterReturn(textTyped: !main.isEmpty)"))
        // 改行をページに聞く前に整定を待たない(待つ間に編集器が自分で段落を足す)
        XCTAssertTrue(bridge.contains("return !(inserted && returnWatch?.isReadable == true)"))
        XCTAssertTrue(bridge.contains("return !(enterFired && returnWatch?.isReadable == true)"))
        XCTAssertTrue(bridge.contains("let typingPage = main.contains(where: \\.isNewline) ? nil : focusedPage()"))
        let focus = try source("InAppBridge/Sources/InAppPageFocus.swift")
        XCTAssertEqual(focus.components(separatedBy: "try insertLine()").count - 1, 1, "改行を入れるのは1回だけ")
        XCTAssertTrue(focus.contains("defer { InAppWebViewDOM.stopWatchingReturn(webView: watch.page) }"))
    }

    /// Return を送った後の時間切れは「まだ何もしていない」と言わず、409(ホストが全文を打ち直す)も返さない
    func testATimeoutAfterTheReturnKeySaysItWasSent() throws {
        for (typed, line) in [(true, false), (true, true), (false, false), (false, true)] {
            let message = TypeReadback.busyAfterReturnMessage(textTyped: typed, lineBreakPending: line)
            XCTAssertTrue(message.contains("the Return key was already sent") && message.contains("Not re-sent"), message)
            XCTAssertFalse(message.contains("nothing was performed"), message)
            XCTAssertEqual(message.contains("the text is already in the field"), typed, message)
            XCTAssertEqual(message.contains("line break"), line, message)
        }
        let bridge = try source("InAppBridge/Sources/InAppBridge.swift")
        let from = try XCTUnwrap(bridge.range(of: "private func settleAfterReturn(")), to = try XCTUnwrap(bridge.range(of: "private func handleHideKeyboard()"))
        let body = String(bridge[from.lowerBound..<to.lowerBound])
        XCTAssertEqual(body.components(separatedBy: "performSettlingIfMoved(").count - 1, 1, "包みの外で待っている")
        XCTAssertEqual(body.components(separatedBy: "try self.performAfterReturn(").count - 1, 2)
        XCTAssertTrue(body.contains("where error.status == 409 {\n            return\n"))
        XCTAssertTrue(body.contains("where error.status == 504 {\n            throw InAppError(504, TypeReadback.busyAfterReturnMessage("))
    }
}
