package com.ftester.e2ez.rn

import android.app.Activity
import android.app.AlertDialog
import android.net.Uri
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.webkit.JsResult
import android.webkit.WebView
import com.reactnativecommunity.webview.RNCWebChromeClient
import com.reactnativecommunity.webview.RNCWebView

/**
 * react-native-webview の外から足す2つ。描画のたびに WebView を数え直す。
 * 1. alert / confirm を「OK」「キャンセル」で出す(標準のダイアログは取り消しの文言が端末の言語で変わる)
 * 2. 手前の1枚(木で最後の WebView = 新しい窓)だけを見せる。裏を残すと同じ id が2組になり読み上げもそこへ入る
 */
class ShellWebViews(private val activity: Activity) {
  /** 出ているダイアログ。リンクで開き直すときに取り消す */
  private var dialog: AlertDialog? = null

  fun watch() {
    // OnGlobalLayout は使わない: RN の ViewGroup は requestLayout を握りつぶすので、WebView の追加・削除で届かないことがある
    activity.window.decorView.viewTreeObserver.addOnPreDrawListener(ViewTreeObserver.OnPreDrawListener {
      val found = mutableListOf<RNCWebView>()
      collect(activity.window.decorView, found)
      found.forEachIndexed { index, view ->
        val visibility = if (index == found.lastIndex) View.VISIBLE else View.INVISIBLE
        if (view.visibility != visibility) view.visibility = visibility
        // prop の更新でライブラリが client を作り直すことがあるので、毎回確かめる
        if (view.webChromeClient !is DialogClient) {
          view.webChromeClient = DialogClient(view).also { it.setHasOnOpenWindowEvent(true) }
        }
      }
      true
    })
  }

  /** 正しいリンクは出ているダイアログを取り消す(判定は App.tsx の deepLinkPath と同じ) */
  fun cancelDialog(link: Uri?) {
    val path = link?.takeIf { it.isHierarchical }?.getQueryParameter("path") ?: return
    if (path.startsWith("/") && !path.startsWith("//")) dialog?.cancel()
  }

  private fun collect(view: View, into: MutableList<RNCWebView>) {
    if (view is RNCWebView) into.add(view)
    else if (view is ViewGroup) for (i in 0 until view.childCount) collect(view.getChildAt(i), into)
  }

  private fun ask(message: String, result: JsResult, cancellable: Boolean): Boolean {
    val builder = AlertDialog.Builder(activity).setMessage(message).setCancelable(false)
        .setPositiveButton("OK") { _, _ -> result.confirm() }
        .setOnCancelListener { result.cancel() }
        .setOnDismissListener { if (dialog === it) dialog = null }   // 後から届くので、次のダイアログの控えを消さない
    if (cancellable) builder.setNegativeButton("キャンセル") { _, _ -> result.cancel() }
    dialog = builder.show()
    return true
  }

  private inner class DialogClient(view: RNCWebView) : RNCWebChromeClient(view) {
    override fun onJsAlert(view: WebView, url: String, message: String, result: JsResult) = ask(message, result, false)
    override fun onJsConfirm(view: WebView, url: String, message: String, result: JsResult) = ask(message, result, true)
  }
}
