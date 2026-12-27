package com.ftester.e2ez.flutter

import android.app.AlertDialog
import android.content.Intent
import android.os.Bundle
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** 殻のうちネイティブが要る分(ディープリンク・alert / confirm・Cookie の書き出し)。相手は lib/main.dart。 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingInitialUrl: String? = null

    /** 出ているダイアログ。リンクで開き直すときに取り消す */
    private var dialog: AlertDialog? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingInitialUrl = intent?.data?.toString()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ftester.e2ez.flutter/shell")
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialUrl" -> {
                    result.success(pendingInitialUrl)
                    pendingInitialUrl = null
                }
                "ask" -> ask(call.argument<String>("message")!!, call.argument<Boolean>("cancellable")!!, result)
                "cancelDialog" -> {
                    dialog?.cancel()
                    result.success(null)
                }
                "flushCookies" -> {
                    CookieManager.getInstance().flush()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.data?.toString()?.let { channel?.invokeMethod("onNewUrl", it) }
    }

    /** 標準のダイアログは取り消しの文言が端末の言語で変わるので自前で出す */
    private fun ask(message: String, cancellable: Boolean, result: MethodChannel.Result) {
        dialog?.cancel()
        val builder = AlertDialog.Builder(this, android.R.style.Theme_Material_Light_Dialog_Alert)
            .setMessage(message).setCancelable(false)
            .setPositiveButton("OK") { _, _ -> result.success(true) }
            .setOnCancelListener { result.success(false) }
            .setOnDismissListener { if (dialog === it) dialog = null }   // 後から届くので、次のダイアログの控えを消さない
        if (cancellable) builder.setNegativeButton("キャンセル") { _, _ -> result.success(false) }
        dialog = builder.show()
    }
}
