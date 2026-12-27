import SwiftUI
import WebKit

/// E2EZWeb を開くだけの殻。契約は E2EZWeb/docs/ui-contract.md「殻」。画面の中身はここに足さない(Web 側だけを直す)。
@main
struct FTE2EZIOSApp: App {
    var body: some Scene { WindowGroup { ShellScreen() } }
}

struct ShellScreen: View {
    @StateObject private var shell = WebShell()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { shell.back() } label: { Text("戻る").frame(minWidth: 64, minHeight: 44).contentShape(Rectangle()) }
                    .accessibilityIdentifier("btn_shell_back")
                Spacer()
                Text("shell=\(shell.state)").accessibilityIdentifier("txt_shell_state")
            }
            .padding(.horizontal, 8)
            // WebView は左右に余白を置かない(ページの幅の段階が WebView の幅で決まる)
            // 手前の1枚だけを載せる(裏のページを残すと、同じ id が2組になり読み上げもそこへ入る)
            WebContainer(webView: shell.front).id(ObjectIdentifier(shell.front))
        }
        .onOpenURL { shell.open(deepLink: $0) }
    }
}

struct WebContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
final class WebShell: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let base = URL(string: "http://127.0.0.1:18090")!
    /// ページごとの状態。1つにまとめると、閉じた窓の loading / failed が本体の表示に残る
    @Published private var mainState = "loading"
    @Published private var popupState = "loading"
    /// 不正なリンクを受けた。次の正しいリンクまで表示に残す(ページの読み込みでは消さない)
    @Published private var badLink = false
    @Published private(set) var popup: WKWebView?
    var state: String { badLink ? "bad-link" : popup != nil ? popupState : mainState }
    @Published private(set) var main = WKWebView(frame: .zero)
    var front: WKWebView { popup ?? main }

    override init() {
        super.init()
        openFresh(Self.base)
    }

    /// 新しい WebView で開く = 履歴はここから始まる。リンクで起動したときにホームが履歴へ混ざるかどうかが、OS の呼び出し順で変わらない。
    /// loading は開始の通知を待たずに出す(待つと、前のページの loaded がリンクの直後に読めてしまう)
    private func openFresh(_ url: URL) {
        dialog?.dismiss(animated: false)
        reply(false, to: dialog)
        popup = nil
        main = WKWebView(frame: .zero)
        adopt(main)
        mainState = "loading"
        main.load(URLRequest(url: url))
    }

    /// 出ているダイアログと、その返事(ページは返事が来るまで止まる)
    private var dialog: UIAlertController?
    private var answer: ((Bool) -> Void)?
    /// 遅れて届いた古いダイアログのボタンが、新しいダイアログに返事をしないよう相手を確かめる
    private func reply(_ ok: Bool, to alert: UIAlertController?) {
        guard alert === dialog else { return }
        let answer = answer
        (dialog, self.answer) = (nil, nil)
        answer?(ok)
    }

    private func set(_ state: String, for webView: WKWebView) {
        if webView === main { mainState = state } else if webView === popup { popupState = state }
    }

    private func adopt(_ webView: WKWebView) {
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isInspectable = true
    }

    /// 新しい窓が出ていれば閉じ、無ければページを1つ戻る
    func back() {
        if popup != nil { popup = nil } else if main.canGoBack { main.goBack() }
    }

    /// `fte2ezios://open?path=/parts`。path は自分のサーバーの中だけ。不正なら今のページのまま
    func open(deepLink: URL) {
        guard let path = URLComponents(url: deepLink, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value,
              path.hasPrefix("/"), !path.hasPrefix("//"), let url = URL(string: path, relativeTo: Self.base) else {
            badLink = true
            return
        }
        badLink = false
        openFresh(url)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { set("loading", for: webView) }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { set("loaded", for: webView) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error, webView) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error, webView) }

    private func fail(_ error: Error, _ webView: WKWebView) {
        // 次の読み込みに置き換えられた分は失敗ではない
        if (error as NSError).code != NSURLErrorCancelled { set("failed", for: webView) }
    }

    // MARK: - WKUIDelegate(実装しないと WKWebView は alert / confirm / window.open を黙って無視する)

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let window = WKWebView(frame: .zero, configuration: configuration)
        adopt(window)
        popupState = "loading"
        popup = window
        return window
    }

    func webViewDidClose(_ webView: WKWebView) { if webView === popup { popup = nil } }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(message, from: webView, cancellable: false)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(message, from: webView, cancellable: true)
    }

    private func ask(_ message: String, from webView: WKWebView, cancellable: Bool) async -> Bool {
        guard let root = webView.window?.rootViewController else { return false }
        return await withCheckedContinuation { answer in
            reply(false, to: dialog)   // 前の返事が残っていれば返す(返さないと前のページが止まったまま)
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            if cancellable { alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { [unowned alert] _ in self.reply(false, to: alert) }) }
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [unowned alert] _ in self.reply(true, to: alert) })
            (dialog, self.answer) = (alert, { answer.resume(returning: $0) })
            root.present(alert, animated: true)
        }
    }
}
