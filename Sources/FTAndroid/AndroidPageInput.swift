// Android のブラウザの欄への入力(CDP)。実機の Chrome は本文も焦点も a11y に出さないことがあり、そのときブリッジの SET_TEXT は
// 相手を見つけられない(DOM の欄の ref はブリッジに無い・焦点なしの 409)。**a11y の欄へ写せない回だけ**ここを通る(`WebViewDOM.bridgeRefMap`)。
// アプリの中の WebView は、書式の付く欄(contenteditable)だけがここを通る: SET_TEXT は中身を書き換えるが input イベントが出ず、
// 画面の文字は変わるのにページは何も受け取らない(textarea・input は SET_TEXT でもイベントが出る)。
// 値を代入せず、欄を本当に押して焦点を取り、キー入力と同じ `Input.insertText` で打つ = ページの input イベント・入力の検査が人の入力と同じに走る

import Foundation
import FTCore

/// 直近の木に差し込んだブラウザのページ。`fields` = ブリッジの ref へ写せなかった入力欄(ホストの ref)
struct AndroidBrowserPage {
    var packageID: String
    var route: AndroidWebViewDOM.Route
    var urlBarValue: String?
    var fields: Set<Int>
    /// 木に `webView` ノードがあった(= 焦点の欄をブリッジが見つけられる)
    var inAccessibilityTree: Bool
    var frame: FTRect
    var density: Double
    var viewport: WebViewDOM.Viewport

    /// 画面の点 → ページの CSS 座標(`WebViewDOM.elements` と `localRect` の逆)
    func pagePoint(x: Double, y: Double) -> (x: Double, y: Double) {
        let k = density * (viewport.scale > 0 ? viewport.scale : 1)
        guard k > 0 else { return (0, 0) }
        return ((x - frame.x) / k + viewport.offsetLeft, (y - frame.y) / k + viewport.offsetTop)
    }
}

enum AndroidPageInput {
    enum Outcome: Equatable {
        /// 撃てた。`note` = 打った文字列が欄の値に読めなかった事実(欄の値は載せない)
        case sent(note: String?)
        /// ページの入力欄に焦点が無い(ref 付きなら、押したのに移らなかった)
        case notFocused
        /// タブに届かない(何も送っていない)
        case unavailable
        /// 打つ手は送ったが、ブラウザが答えない
        case noAnswer
        /// 消す手は送ったが、ページの値が空にならない
        case stillFilled
    }

    /// ページ側の関数。`target` を渡した回は「押す前」の控えを取り、渡さない回は焦点を答える。
    /// 焦点の欄は iframe(同じ出所)と shadow root の中まで辿る。答え = hidden / none / other(焦点は在るが押した欄でも、押して移った欄でもない)/ field
    /// `richOnly` = 書式の付く欄(contenteditable)だけを相手にする(それ以外は none)
    static func focusJavaScript(armAt point: (x: Double, y: Double)?, usesArmed: Bool = false, richOnly: Bool = false) -> String {
        """
        (function(){
          if (document.visibilityState === "hidden") return "hidden";
          function deep(d){ var a = d.activeElement;
            while (a) {
              if (a.shadowRoot && a.shadowRoot.activeElement) { a = a.shadowRoot.activeElement; continue; }
              var inner = null; try { inner = a.tagName === "IFRAME" && a.contentDocument ? a.contentDocument.activeElement : null; } catch (e) {}
              if (!inner) break; a = inner;
            } return a; }
          function editable(a){ return !!a && (!\(richOnly) || a.isContentEditable) && !a.readOnly && !a.disabled && (a.isContentEditable || a.tagName === "TEXTAREA"
            || (a.tagName === "INPUT" && !/^(button|submit|reset|checkbox|radio|file|image|range|color|hidden)$/i.test(a.type))); }
          var a = deep(document), key = "__fleetestInput";
          \(point.map { "var at = document.elementFromPoint(\($0.x), \($0.y)); if (\(richOnly) && !(at && at.isContentEditable)) return \"none\";"
              + " window[key] = { before: a, target: at }; return \"armed\";" } ?? "")
          if (!editable(a) || !document.hasFocus()) return "none";
          var s = \(usesArmed) ? window[key] : null;
          if (s && a === s.before) {
            var t = s.target, label = t && t.closest ? t.closest("label") : null;
            if (!(t && (a === t || a.contains(t) || t.contains(a) || (label && label.control === a)))) return "other";
          }
          return "field";
        })()
        """
    }

    /// 焦点の欄の今の値(先頭に印の1文字)。欄でなければ null。`Input.insertText` は欄が受け取らなくても(数字の欄の英字・字数の上限・
    /// ページの取り消し)成功を返すので、打った後に読む
    static let focusedValueJavaScript = """
        (function(){
          var a = document.activeElement;
          while (a) {
            if (a.shadowRoot && a.shadowRoot.activeElement) { a = a.shadowRoot.activeElement; continue; }
            var inner = null; try { inner = a.tagName === "IFRAME" && a.contentDocument ? a.contentDocument.activeElement : null; } catch (e) {}
            if (!inner) break; a = inner;
          }
          if (!a) return null;
          if (a.isContentEditable) return "=" + a.textContent;
          return typeof a.value === "string" ? "=" + a.value : null;
        })()
        """

    /// 打った文字列が欄の値に読めないときの注記(読めれば nil)。受け取ってすぐ空にする・整形する欄と見分けられないので赤にしない
    /// `before` = 末尾へ継ぎ足した回の、打つ前の値(読んだままの印付き)
    static func unreadNote(typed: String, value: String?, appendedTo before: String? = nil) -> String? {
        guard let value else {
            return "the page's field could not be read back after typing, so whether it took the text is not confirmed"
        }
        // 改行は contenteditable で要素の区切りになり、続く空白は U+00A0 に替わる
        func folded(_ text: String) -> String { String(text.unicodeScalars.filter { !$0.properties.isWhitespace }.map(Character.init)) }
        guard !folded(value).contains(folded((before.map { String($0.dropFirst()) } ?? "") + typed)) else { return nil }
        let expected = (before?.count ?? 0) > 1 ? "the earlier value followed by the typed text" : "the typed text"
        return "the page's field does not hold \(expected) (it reads \(value.count - 1) character(s) after \(typed.count) were typed;"
            + " the page may have refused, limited or reformatted them) — check the value"
    }

    /// 焦点の欄のカーソルを末尾へ置く(`selectAll` = 全部選ぶ)。答え = 欄の中身が空なら empty・
    /// カーソルを置けない型(email / number は setSelectionRange が例外)なら unplaced(呼び手が End キーで送る)
    static func caretJavaScript(selectAll: Bool) -> String {
        """
        (function(){
          var a = document.activeElement;
          while (a) {
            if (a.shadowRoot && a.shadowRoot.activeElement) { a = a.shadowRoot.activeElement; continue; }
            var inner = null; try { inner = a.tagName === "IFRAME" && a.contentDocument ? a.contentDocument.activeElement : null; } catch (e) {}
            if (!inner) break; a = inner;
          }
          if (!a) return "none";
          if (a.isContentEditable) {
            var d = a.ownerDocument, r = d.createRange(), s = d.defaultView.getSelection();
            r.selectNodeContents(a); if (!\(selectAll)) r.collapse(false); s.removeAllRanges(); s.addRange(r);
            return a.textContent === "" ? "empty" : "filled";
          }
          var placed = true;
          if (\(selectAll)) { a.select(); } else { try { a.setSelectionRange(a.value.length, a.value.length); } catch (e) { placed = false; } }
          if (a.value === "" && !(a.validity && a.validity.badInput)) return "empty";
          return placed ? "filled" : "unplaced";
        })()
        """
    }
}

extension AndroidWebViewDOM {
    /// 前面のタブの焦点の欄へ打つ(`text` nil = 中身を消す)。`tap` = 欄を押す手(ref 付きの回だけ。`point` = 押す点の CSS 座標)
    static func input(_ text: String?, serial: String, page: AndroidBrowserPage, at point: (x: Double, y: Double)?,
                      adb: (_ args: [String]) throws -> String, tap: () async throws -> Void) async throws -> AndroidPageInput.Outcome {
        var tapError: Error?
        let outcome: AndroidPageInput.Outcome? = await withRankedTabs(
            serial: serial, packageID: page.packageID, route: page.route, webViewLabel: nil, urlBarValue: page.urlBarValue, adb: adb) { tabs in
            for tab in tabs {
                let richOnly = page.route == .appWebView
                let first = AndroidPageInput.focusJavaScript(armAt: point, richOnly: richOnly)
                guard let state = await evaluate(webSocket: tab, javaScript: first, timeout: livenessTimeout), state != "hidden" else { continue }
                if richOnly, state == "none" { return .unavailable }
                if point != nil {
                    do { try await tap() } catch { tapError = error; return .notFocused }
                    guard await waitForField(tab) else { return .notFocused }
                } else if state != "field" {
                    return .notFocused
                }
                return await send(text, tab: tab)
            }
            return .unavailable
        }
        if let tapError { throw tapError }
        return outcome ?? .unavailable
    }

    private static func waitForField(_ tab: String) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(FocusWait.waitSeconds)
        while true {
            if await evaluate(webSocket: tab, javaScript: AndroidPageInput.focusJavaScript(armAt: nil, usesArmed: true)) == "field" { return true }
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .seconds(FocusWait.pollSeconds))
        }
    }

    static func send(_ text: String?, tab: String) async -> AndroidPageInput.Outcome {
        let selectAll = text == nil || TypeClearFirstScope.replacesLateContent
        guard let content = await evaluate(webSocket: tab, javaScript: AndroidPageInput.caretJavaScript(selectAll: selectAll)),
              content != "none" else { return .notFocused }
        if let text {
            if text.isEmpty { return .sent(note: nil) }
            if content == "unplaced" {
                guard await press(tab, key: "End", code: 35) else { return .noAnswer }
            }
            let before = selectAll ? nil : await evaluate(webSocket: tab, javaScript: AndroidPageInput.focusedValueJavaScript)
            return await call(webSocket: tab, method: "Input.insertText", params: ["text": text]) == nil ? .noAnswer
                : .sent(note: AndroidPageInput.unreadNote(
                    typed: text, value: await evaluate(webSocket: tab, javaScript: AndroidPageInput.focusedValueJavaScript),
                    appendedTo: before))
        }
        if content == "empty" { return .sent(note: nil) }
        return await press(tab, key: "Backspace", code: 8) ? .sent(note: nil) : .noAnswer
    }

    private static func press(_ tab: String, key: String, code: Int) async -> Bool {
        for type in ["keyDown", "keyUp"] {
            guard await call(webSocket: tab, method: "Input.dispatchKeyEvent",
                             params: ["type": type, "key": key, "code": key,
                                      "windowsVirtualKeyCode": code, "nativeVirtualKeyCode": code]) != nil else { return false }
        }
        return true
    }
}

extension AndroidDriver {
    /// ブラウザのページの欄へ打つ・消す(`text` nil = 消す)。true = 済んだ。false = この経路の相手でない(ブリッジへ渡す)
    func typedIntoBrowserPage(ref: Int?, text: String?) async throws -> Bool {
        guard let page = browserPage else { return false }
        var center: (x: Double, y: Double)?
        if let ref {
            guard page.fields.contains(ref), let known = refCenters[ref] else { return false }
            center = known
        } else if page.inAccessibilityTree, page.route != .appWebView || page.fields.isEmpty {
            return false
        }
        let outcome = try await AndroidWebViewDOM.input(
            text, serial: serial ?? "", page: page, at: center.map { page.pagePoint(x: $0.x, y: $0.y) }, adb: { try self.adbForDOM($0) },
            tap: { if let center { try await self.withBridge { try await $0.tap(x: center.x, y: center.y) } } })
        return try finishedPageInput(outcome, hadRef: ref != nil)
    }

    func finishedPageInput(_ outcome: AndroidPageInput.Outcome, hadRef: Bool) throws -> Bool {
        switch outcome {
        case .sent(let note):
            pendingTypeNote = note
            return true
        case .unavailable:
            return false
        case .stillFilled:
            throw DriverError.badResponse(status: 409, body: "the clear was sent to the page's field, but its value is still there")
        case .notFocused:
            guard hadRef else { return false }
            throw DriverError.badResponse(status: 409, body: "\(Self.noInputFocusMarker): the page's field was tapped but no input field took"
                + " focus within \(FocusWait.waitSeconds)s; no text was sent")
        case .noAnswer:
            throw DriverError.badResponse(status: 500, body: "the browser did not answer after the text was sent to the page, so whether it"
                + " reached the field is unknown")
        }
    }
}
