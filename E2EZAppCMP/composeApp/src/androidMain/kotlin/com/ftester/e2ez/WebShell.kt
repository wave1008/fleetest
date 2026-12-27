package com.ftester.e2ez

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.graphics.Bitmap
import android.os.Message
import android.view.View
import android.webkit.CookieManager
import android.webkit.JsResult
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** 本体と新しい窓の WebView を持つ。動きは E2EZAppAndroid の MainActivity と同じ(片方だけ変えない)。 */
class WebShell(private val activity: Activity) {
    /** WebView を重ねる入れ物(Compose の AndroidView に載せる) */
    val host = FrameLayout(activity)
    /** 殻の `shell=` の後ろ */
    var state by mutableStateOf("loading")
        private set
    private var main: WebView? = null
    private var popup: WebView? = null
    /** ページごとの状態。1つにまとめると、閉じた窓の loading / failed が本体の表示に残る */
    private val states = mutableMapOf<WebView, String>()
    /** 不正なリンクを受けた。次の正しいリンクまで表示に残す(ページの読み込みでは消さない) */
    private var badLink = false

    /** 新しい窓が出ていれば閉じ、無ければページを1つ戻る。どちらも無ければ false */
    fun back(): Boolean {
        if (popup != null) {
            closePopup()
            return true
        }
        val page = main?.takeIf { it.canGoBack() } ?: return false
        page.goBack()
        return true
    }

    private fun closePopup() {
        val old = popup ?: return
        popup = null
        retire(old)
        main?.visibility = View.VISIBLE
        showState()
    }

    /** 破棄は今の処理の後に回す(old 自身のコールバックの途中で呼ばれることがある) */
    private fun retire(old: WebView) {
        host.removeView(old)
        states.remove(old)
        host.post { old.destroy() }
    }

    fun openHome() = openFresh(BASE)

    /** `fte2ezcmp://open?path=/parts`。path は自分のサーバーの中だけ。ページを開き始めたら true(不正なら今のページのまま・表示だけ bad-link) */
    fun openDeepLink(intent: Intent?): Boolean {
        val data = intent?.data ?: return false
        val path = if (data.isHierarchical) data.getQueryParameter("path") else null
        if (path == null || !path.startsWith("/") || path.startsWith("//")) {
            badLink = true
            showState()
            return false
        }
        badLink = false
        openFresh(BASE + path)
        return true
    }

    /**
     * 新しい WebView で開く = 履歴はここから始まる(iOS と同じ)。
     * loading は開始の通知を待たずに出す(待つと、前のページの loaded がリンクの直後に読めてしまう)
     */
    private fun openFresh(url: String) {
        dialog?.cancel()
        closePopup()
        main?.let { retire(it) }
        val page = newWebView()
        main = page
        host.addView(page)
        setState(page, "loading")
        page.loadUrl(url)
    }

    private fun setState(view: WebView, state: String) {
        if (view === main || view === popup) states[view] = state
        showState()
    }

    private fun showState() {
        state = if (badLink) "bad-link" else (popup ?: main)?.let { states[it] }.orEmpty()
    }

    /** WebView は文字の倍率を作った時にしか読まない(作り直さないので、変わったら自分で写す) */
    fun applyFontScale(fontScale: Float) {
        for (view in listOfNotNull(main, popup)) view.settings.textZoom = (fontScale * 100).toInt()
    }

    /** 出ているダイアログ。リンクで開き直すときに取り消す(残すと新しいページの上に古い窓が出たままになる) */
    private var dialog: AlertDialog? = null

    private fun ask(message: String, result: JsResult, cancellable: Boolean): Boolean {
        val builder = AlertDialog.Builder(activity).setMessage(message).setCancelable(false)
            .setPositiveButton("OK") { _, _ -> result.confirm() }
            .setOnCancelListener { result.cancel() }
            .setOnDismissListener { if (dialog === it) dialog = null }   // 後から届くので、次のダイアログの控えを消さない
        if (cancellable) builder.setNegativeButton("キャンセル") { _, _ -> result.cancel() }
        dialog = builder.show()
        return true
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun newWebView(): WebView = WebView(activity).apply {
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.setSupportMultipleWindows(true)
        webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                setState(view, "loading")
            }

            override fun onPageFinished(view: WebView, url: String) {
                CookieManager.getInstance().flush()   // すぐ止められてもセッションを残す(既定の書き出しはまとめて後から)
                if (states[view] != "failed") setState(view, "loaded")
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) setState(view, "failed")
            }
        }
        // alert / confirm は自前で出す(標準のダイアログは取り消しの文言が端末の言語で変わり、iOS と割れる)
        webChromeClient = object : WebChromeClient() {
            override fun onJsAlert(view: WebView, url: String, message: String, result: JsResult) = ask(message, result, false)
            override fun onJsConfirm(view: WebView, url: String, message: String, result: JsResult) = ask(message, result, true)

            override fun onCreateWindow(view: WebView, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message): Boolean {
                val old = popup   // view 自身のことがある → 新しい窓を渡し終えてから片付ける
                val window = newWebView()
                popup = window
                setState(window, "loading")
                host.addView(window)
                // 裏のページを残すと、同じ id が2組になり読み上げもそこへ入る
                main?.visibility = View.INVISIBLE
                window.requestFocus()
                (resultMsg.obj as WebView.WebViewTransport).webView = window
                resultMsg.sendToTarget()
                old?.let { retire(it) }
                return true
            }

            override fun onCloseWindow(window: WebView) {
                if (window === popup) closePopup()
            }
        }
    }

    private companion object {
        const val BASE = "http://10.0.2.2:18090"
    }
}
