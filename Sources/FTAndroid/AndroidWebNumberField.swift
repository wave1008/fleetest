import Foundation
import FTCore

/// ブラウザのページの数値の欄(`<input type="number">`)。Chrome の要素一覧は、値があるとき空・空のとき欄の名前(ラベル・
/// プレースホルダー)を出すので、ブリッジの入力(読んで継ぎ足す・読み返して確かめる)が成り立たない。
/// ページへ聞いて、押した欄が数値の欄だと確かめられた回だけ、ページの側で打って値も確かめる(`AndroidPageInput`)。
/// 相手の目印は `ElementInfo.webNumber`。アプリの WebView は値がそのまま読めるので対象にしない
enum AndroidWebNumberField {
    /// ブリッジの失敗文に付く目印(WebNumberField.java の UNREAD_MARKER と同期): 受理されたが、欄が値を読ませない
    static let unreadMarker = "[web-number-unread]"

    /// ページで確かめられず、ブリッジが受理だけを確かめた回の注記
    static let unreadNote = "the text was sent and the field accepted it, but this number field in a web page does not report its value"
        + " to accessibility, so the result could not be verified; if the field already held a value, it may have been replaced"
        + " instead of appended to (check the screen with a screenshot)"

    /// 要素一覧の文字のうち、値でなく欄の名前だとページの答えで分かった物(同じ欄・同じ文字だけに効く)
    struct Name: Hashable {
        var identifier: String?
        var text: String
    }

    /// 数値の欄の値になりうる文字だけか。同期相手: WebNumberField.java の canBeNumber
    static func canBeNumber(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy {
            $0.properties.generalCategory == .decimalNumber || $0.properties.isWhitespace || "+-.,eE".unicodeScalars.contains($0)
        }
    }

    /// 欄の名前が値として載っている要素を、値なし + 名前へ直す。数値に見える名前(`placeholder="0"`)は `known` にある物だけ
    static func withoutNameAsValue(_ element: ElementInfo, known: Set<Name>) -> ElementInfo {
        guard element.webNumber == true, let text = element.value, !text.isEmpty else { return element }
        let learned = known.contains(Name(identifier: element.identifier, text: text))
        guard learned || !canBeNumber(text) else { return element }
        var fixed = element
        fixed.value = nil
        if learned { fixed.placeholder = element.placeholder ?? text } else { fixed.label = element.label ?? text }
        return fixed
    }

    /// 触る前に置く耳。押した欄(ラベルを押したときは、その相手の欄)と、押した時点で空だったかを控える
    static let armJavaScript = """
        (function(){
          if (document.visibilityState === "hidden") return "hidden";
          var state = window.__fleetestNumber = { field: null, empty: false };
          window.addEventListener("pointerdown", function(e){
            if (window.__fleetestNumber !== state || !e.isTrusted) return;
            var t = e.composedPath()[0], label = t && t.closest ? t.closest("label") : null;
            state.field = t && t.tagName === "INPUT" ? t : label ? label.control : null;
            state.empty = !!state.field && state.field.value === "" && !(state.field.validity && state.field.validity.badInput);
          }, { capture: true, once: true });
          return "armed";
        })()
        """

    /// 焦点が数値の欄にあるか。`tapped` = 押した欄と同じ物であることも求める。答え = hidden / no / empty / filled(押した時点・押さない回は今)
    static func focusedJavaScript(tapped: Bool) -> String {
        """
        (function(){
          if (document.visibilityState === "hidden") return "hidden";
          var a = document.activeElement;
          while (a && a.shadowRoot && a.shadowRoot.activeElement) a = a.shadowRoot.activeElement;
          if (!a || a.tagName !== "INPUT" || a.type !== "number" || a.readOnly || a.disabled || !document.hasFocus()) return "no";
          var state = window.__fleetestNumber;
          if (\(tapped)) { if (!state || state.field !== a) return "no"; }
          else { state = window.__fleetestNumber = { field: a, empty: a.value === "" && !(a.validity && a.validity.badInput) }; }
          return state.empty ? "empty" : "filled";
        })()
        """
    }

    /// 確かめた欄の今の値(先頭に印の1文字)。焦点が次の欄へ移っていても、同じ欄を読む
    static let valueJavaScript = """
        (function(){ var s = window.__fleetestNumber; return s && s.field && s.field.isConnected ? "=" + s.field.value : null; })()
        """
}

extension AndroidWebViewDOM {
    /// 前面のタブの数値の欄へ打つ(`text` nil = 消す)。`tap` = 欄を押す手(nil = 焦点の欄)。`wasEmpty` = 打つ前にページの値が空だったか。
    /// 数値の欄だと確かめられない回は**何も打たずに** `.unavailable`
    static func numberInput(_ text: String?, serial: String, packageID: String, route: Route, urlBarValue: String?,
                            adb: (_ args: [String]) throws -> String,
                            tap: (() async throws -> Void)?) async throws -> (outcome: AndroidPageInput.Outcome, wasEmpty: Bool) {
        var tapError: Error?
        let result: (AndroidPageInput.Outcome, Bool)? = await withRankedTabs(
            serial: serial, packageID: packageID, route: route, webViewLabel: nil, urlBarValue: urlBarValue, adb: adb) { tabs in
            for tab in tabs {
                let first = tap == nil ? AndroidWebNumberField.focusedJavaScript(tapped: false) : AndroidWebNumberField.armJavaScript
                guard var state = await evaluate(webSocket: tab, javaScript: first, timeout: livenessTimeout), state != "hidden" else { continue }
                if let tap {
                    do { try await tap() } catch { tapError = error; return (.unavailable, false) }
                    state = await waitForTappedNumberField(tab)
                }
                guard state == "empty" || state == "filled" else { return (.unavailable, false) }
                let outcome = await send(text, tab: tab)
                guard text == nil, case .sent = outcome else { return (outcome, state == "empty") }
                return (await clearedOutcome(tab), state == "empty")
            }
            return nil
        }
        if let tapError { throw tapError }
        return result ?? (.unavailable, false)
    }

    private static func waitForTappedNumberField(_ tab: String) async -> String {
        let deadline = ContinuousClock.now + .seconds(FocusWait.waitSeconds)
        while true {
            let state = await evaluate(webSocket: tab, javaScript: AndroidWebNumberField.focusedJavaScript(tapped: true)) ?? "no"
            guard state == "no", ContinuousClock.now < deadline else { return state }
            try? await Task.sleep(for: .seconds(FocusWait.pollSeconds))
        }
    }

    private static func clearedOutcome(_ tab: String) async -> AndroidPageInput.Outcome {
        let deadline = ContinuousClock.now + .seconds(FocusWait.waitSeconds)
        while true {
            guard let value = await evaluate(webSocket: tab, javaScript: AndroidWebNumberField.valueJavaScript) else {
                return .sent(note: "the page's field could not be read back after clearing, so whether it is empty is not confirmed")
            }
            if value == "=" { return .sent(note: nil) }
            guard ContinuousClock.now < deadline else { return .stillFilled }
            try? await Task.sleep(for: .seconds(FocusWait.pollSeconds))
        }
    }
}

extension AndroidDriver {
    /// ブラウザのページの数値の欄へ打つ・消す(`text` nil = 消す)。true = 済んだ。false = 何も打っていない(ブリッジへ渡す)
    func typedIntoNumberField(ref: Int?, bridgeRef: Int?, text: String?) async throws -> Bool {
        guard !webNumberRefs.isEmpty, bridgeRef.map(webNumberRefs.contains) ?? true, let route = browserRoute() else { return false }
        var tap: (() async throws -> Void)?
        if let ref {
            guard let center = refCenters[ref] else { return false }
            tap = { try await self.withBridge { try await $0.tap(x: center.x, y: center.y) } }
        }
        let target = lastPageElements.first { ref == nil ? $0.webNumber == true && $0.focused == true : $0.ref == ref }
        let (outcome, wasEmpty) = try await AndroidWebViewDOM.numberInput(
            text, serial: serial ?? "", packageID: route.package, route: route.route, urlBarValue: lastURLBarValue,
            adb: { try self.adbForDOM($0) }, tap: tap)
        if wasEmpty, let target, target.webNumber == true, let shown = target.value, !shown.isEmpty {
            webNumberNames.insert(AndroidWebNumberField.Name(identifier: target.identifier, text: shown))
        }
        return try finishedPageInput(outcome, hadRef: ref != nil)
    }

    /// 前面がブラウザのときの経路。利用者が DOM の読みを切っている・ブラウザでないなら nil
    private func browserRoute() -> (package: String, route: AndroidWebViewDOM.Route)? {
        guard let package = lastTreeForegroundPackage ?? currentPackage,
              let route = AndroidWebViewDOM.edgeJumpRoute(package: package, path: nil, webViewFrame: nil,
                                                          browserDOMEnabled: AndroidWebViewDOM.isBrowserDOMEnabled,
                                                          appWebViewDOMEnabled: false) else { return nil }
        return (package, route)
    }

    /// ブリッジの「受理されたが、欄が値を読ませない」失敗を、ブラウザの回だけ注記つきの成功に読み替える。それ以外は nil
    func acceptedButUnreadNote(_ error: Error) -> String? {
        guard case .badResponse(_, let body)? = error as? DriverError, body.contains(AndroidWebNumberField.unreadMarker),
              let package = lastTreeForegroundPackage ?? currentPackage,
              AndroidWebViewDOM.browserSocketName(packageID: package) != nil else { return nil }
        return AndroidWebNumberField.unreadNote
    }
}
