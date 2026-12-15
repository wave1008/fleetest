import SwiftUI
import WebKit

/// A15: 本文は送れず、見出しの下の div(overflow-y: scroll)だけが送れる WKWebView。
/// **body の `overflow: hidden` と div の高さ(下端まで)を変えない** —— 本文に余地ができると in-app の払いが本文を動かし、
/// div が下端より手前で終わると div の外へはみ出した行が画面内に残って、送らずに見つかる(どちらもこの画面が確かめる形が消える)
struct WebViewInnerScrollScreen: View {
    var body: some View {
        InnerScrollWebView(html: Self.html)
            .accessibilityIdentifier("wv_inner_container")
            .screenTitleTag("内側だけ送れる WebView")
    }

    static let html = """
    <!doctype html>
    <html lang="ja">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>
      html, body { margin: 0; height: 100%; overflow: hidden; font-family: -apple-system, system-ui, sans-serif; font-size: 17px; }
      #wvin_head { height: 56px; box-sizing: border-box; padding: 16px; border-bottom: 1px solid #999; }
      #wvin_list { height: calc(100% - 56px); overflow-y: scroll; }
      #wvin_list button { display: block; width: 100%; height: 56px; font-size: 17px; text-align: left;
                          border: 0; border-bottom: 1px solid #ccc; background: #eef; }
    </style>
    </head>
    <body>
    <div id="wvin_head">wvin=none</div>
    <div id="wvin_list"></div>
    <script>
      var html = '';
      for (var i = 1; i <= 40; i++) {
        var n = (i < 10 ? '0' : '') + i;
        html += '<button onclick="document.getElementById(\\'wvin_head\\').textContent = \\'wvin=row_' + n + '\\'">内側 行 ' + n + '</button>';
      }
      document.getElementById('wvin_list').innerHTML = html;
    </script>
    </body>
    </html>
    """
}

private struct InnerScrollWebView: UIViewRepresentable {
    let html: String

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
