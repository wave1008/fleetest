@file:OptIn(ExperimentalForeignApi::class, BetaInteropApi::class)

package com.ftester.e2ez

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.ObjCSignatureOverride
import kotlinx.cinterop.readValue
import platform.CoreGraphics.CGRectZero
import platform.Foundation.NSError
import platform.Foundation.NSSelectorFromString
import platform.Foundation.NSURL
import platform.Foundation.NSURLComponents
import platform.Foundation.NSURLErrorCancelled
import platform.Foundation.NSURLQueryItem
import platform.Foundation.NSURLRequest
import platform.UIKit.UIAlertAction
import platform.UIKit.UIAlertActionStyleCancel
import platform.UIKit.UIAlertActionStyleDefault
import platform.UIKit.UIAlertController
import platform.UIKit.UIAlertControllerStyleAlert
import platform.WebKit.WKFrameInfo
import platform.WebKit.WKNavigation
import platform.WebKit.WKNavigationAction
import platform.WebKit.WKNavigationDelegateProtocol
import platform.WebKit.WKUIDelegateProtocol
import platform.WebKit.WKWebView
import platform.WebKit.WKWebViewConfiguration
import platform.WebKit.WKWindowFeatures
import platform.darwin.NSObject

private const val BASE = "http://127.0.0.1:18090"

/** 本体と新しい窓の WebView を持つ。動きは E2EZAppIOS の WebShell と同じ(片方だけ変えない)。 */
class WebShell : NSObject(), WKNavigationDelegateProtocol, WKUIDelegateProtocol {
    /** ページごとの状態。1つにまとめると、閉じた窓の loading / failed が本体の表示に残る */
    private var mainState by mutableStateOf("loading")
    private var popupState by mutableStateOf("loading")
    /** 不正なリンクを受けた。次の正しいリンクまで表示に残す(ページの読み込みでは消さない) */
    private var badLink by mutableStateOf(false)
    private var popup by mutableStateOf<WKWebView?>(null)
    private var main by mutableStateOf(newWebView(WKWebViewConfiguration()))

    /** 殻の `shell=` の後ろ */
    val state: String get() = if (badLink) "bad-link" else if (popup != null) popupState else mainState
    val front: WKWebView get() = popup ?: main

    /** 出ているダイアログと、その返事(ページは返事が来るまで止まる) */
    private var dialog: UIAlertController? = null
    private var answer: ((Boolean) -> Unit)? = null

    init {
        openFresh(NSURL(string = BASE))
    }

    private fun newWebView(configuration: WKWebViewConfiguration): WKWebView {
        val webView = WKWebView(frame = CGRectZero.readValue(), configuration = configuration)
        webView.navigationDelegate = this
        webView.UIDelegate = this
        // iOS 16.4 より前には無い
        if (webView.respondsToSelector(NSSelectorFromString("setInspectable:"))) webView.setInspectable(true)
        return webView
    }

    /**
     * 新しい WebView で開く = 履歴はここから始まる。リンクで起動したときにホームが履歴へ混ざるかどうかが、OS の呼び出し順で変わらない。
     * loading は開始の通知を待たずに出す(待つと、前のページの loaded がリンクの直後に読めてしまう)
     */
    private fun openFresh(url: NSURL) {
        dialog?.dismissViewControllerAnimated(false, completion = null)
        reply(false, dialog)
        popup = null
        main = newWebView(WKWebViewConfiguration())
        mainState = "loading"
        main.loadRequest(NSURLRequest(uRL = url))
    }

    /** 遅れて届いた古いダイアログのボタンが、新しいダイアログに返事をしないよう相手を確かめる */
    private fun reply(ok: Boolean, alert: UIAlertController?) {
        if (alert !== dialog) return
        val pending = answer
        dialog = null
        answer = null
        pending?.invoke(ok)
    }

    // `===` は Kotlin の包みを比べる。委譲の呼び出しは同じ WKWebView を別の包みで渡すので、`==`(isEqual)で比べる
    private fun setState(state: String, webView: WKWebView) {
        if (webView == main) mainState = state else if (webView == popup) popupState = state
    }

    /** 新しい窓が出ていれば閉じ、無ければページを1つ戻る */
    fun back() {
        if (popup != null) popup = null else if (main.canGoBack) main.goBack()
    }

    /** `fte2ezcmp://open?path=/parts`。path は自分のサーバーの中だけ。不正なら今のページのまま */
    fun open(deepLink: NSURL) {
        val path = NSURLComponents(uRL = deepLink, resolvingAgainstBaseURL = false)
            .queryItems?.filterIsInstance<NSURLQueryItem>()?.firstOrNull { it.name == "path" }?.value
        val url = if (path != null && path.startsWith("/") && !path.startsWith("//")) {
            NSURL.URLWithString(path, relativeToURL = NSURL(string = BASE))
        } else null
        if (url == null) {
            badLink = true
            return
        }
        badLink = false
        openFresh(url)
    }

    @ObjCSignatureOverride
    override fun webView(webView: WKWebView, didStartProvisionalNavigation: WKNavigation?) = setState("loading", webView)

    @ObjCSignatureOverride
    override fun webView(webView: WKWebView, didFinishNavigation: WKNavigation?) = setState("loaded", webView)

    @ObjCSignatureOverride
    override fun webView(webView: WKWebView, didFailNavigation: WKNavigation?, withError: NSError) = fail(withError, webView)

    @ObjCSignatureOverride
    override fun webView(webView: WKWebView, didFailProvisionalNavigation: WKNavigation?, withError: NSError) = fail(withError, webView)

    private fun fail(error: NSError, webView: WKWebView) {
        // 次の読み込みに置き換えられた分は失敗ではない
        if (error.code != NSURLErrorCancelled) setState("failed", webView)
    }

    // WKUIDelegate(実装しないと WKWebView は alert / confirm / window.open を黙って無視する)

    override fun webView(
        webView: WKWebView,
        createWebViewWithConfiguration: WKWebViewConfiguration,
        forNavigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures,
    ): WKWebView {
        val window = newWebView(createWebViewWithConfiguration)
        popupState = "loading"
        popup = window
        return window
    }

    override fun webViewDidClose(webView: WKWebView) {
        if (webView == popup) popup = null
    }

    @ObjCSignatureOverride
    override fun webView(
        webView: WKWebView,
        runJavaScriptAlertPanelWithMessage: String,
        initiatedByFrame: WKFrameInfo,
        completionHandler: () -> Unit,
    ) = ask(runJavaScriptAlertPanelWithMessage, webView, cancellable = false) { completionHandler() }

    @ObjCSignatureOverride
    override fun webView(
        webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage: String,
        initiatedByFrame: WKFrameInfo,
        completionHandler: (Boolean) -> Unit,
    ) = ask(runJavaScriptConfirmPanelWithMessage, webView, cancellable = true, completionHandler)

    private fun ask(message: String, webView: WKWebView, cancellable: Boolean, done: (Boolean) -> Unit) {
        val root = webView.window?.rootViewController ?: return done(false)
        reply(false, dialog)   // 前の返事が残っていれば返す(返さないと前のページが止まったまま)
        val alert = UIAlertController.alertControllerWithTitle(null, message = message, preferredStyle = UIAlertControllerStyleAlert)
        if (cancellable) {
            alert.addAction(UIAlertAction.actionWithTitle("キャンセル", style = UIAlertActionStyleCancel) { reply(false, alert) })
        }
        alert.addAction(UIAlertAction.actionWithTitle("OK", style = UIAlertActionStyleDefault) { reply(true, alert) })
        dialog = alert
        answer = done
        root.presentViewController(alert, animated = true, completion = null)
    }
}
