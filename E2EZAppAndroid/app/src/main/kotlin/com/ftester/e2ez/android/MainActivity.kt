package com.ftester.e2ez.android

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.Bundle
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
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

/** E2EZWeb を開くだけの殻。契約は E2EZWeb/docs/ui-contract.md「殻」。画面の中身はここに足さない(Web 側だけを直す)。 */
class MainActivity : Activity() {
    private lateinit var host: FrameLayout
    private lateinit var stateText: TextView
    private var main: WebView? = null
    private var popup: WebView? = null
    /** ページごとの状態。1つにまとめると、閉じた窓の loading / failed が本体の表示に残る */
    private val states = mutableMapOf<WebView, String>()
    /** 不正なリンクを受けた。次の正しいリンクまで表示に残す(ページの読み込みでは消さない) */
    private var badLink = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        host = findViewById(R.id.web_host)
        stateText = findViewById(R.id.txt_shell_state)
        findViewById<View>(R.id.btn_shell_back).setOnClickListener { back() }
        // targetSdk 35 は端まで描く。バーとキーボードのぶんを余白にしないと、下端の要素がキーボードの裏に残る
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.shell_root)) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime())
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            WindowInsetsCompat.CONSUMED
        }
        if (!openDeepLink(intent)) openFresh(BASE)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openDeepLink(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (!back()) @Suppress("DEPRECATION") super.onBackPressed()
    }

    /** 新しい窓が出ていれば閉じ、無ければページを1つ戻る。どちらも無ければ false */
    private fun back(): Boolean {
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

    /** `fte2ezandroid://open?path=/parts`。path は自分のサーバーの中だけ。ページを開き始めたら true(不正なら今のページのまま・表示だけ bad-link) */
    private fun openDeepLink(intent: Intent?): Boolean {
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
        stateText.text = "shell=" + if (badLink) "bad-link" else (popup ?: main)?.let { states[it] }.orEmpty()
    }

    /** WebView は文字の倍率を作った時にしか読まない(作り直さないので、変わったら自分で写す) */
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        for (view in listOfNotNull(main, popup)) view.settings.textZoom = (newConfig.fontScale * 100).toInt()
    }

    /** 出ているダイアログ。リンクで開き直すときに取り消す(残すと新しいページの上に古い窓が出たままになる) */
    private var dialog: AlertDialog? = null

    private fun ask(message: String, result: JsResult, cancellable: Boolean): Boolean {
        val builder = AlertDialog.Builder(this).setMessage(message).setCancelable(false)
            .setPositiveButton("OK") { _, _ -> result.confirm() }
            .setOnCancelListener { result.cancel() }
            .setOnDismissListener { if (dialog === it) dialog = null }   // 後から届くので、次のダイアログの控えを消さない
        if (cancellable) builder.setNegativeButton("キャンセル") { _, _ -> result.cancel() }
        dialog = builder.show()
        return true
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun newWebView(): WebView = WebView(this).apply {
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
