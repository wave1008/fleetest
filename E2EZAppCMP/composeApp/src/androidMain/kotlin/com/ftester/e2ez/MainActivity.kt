package com.ftester.e2ez

import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.viewinterop.AndroidView

class MainActivity : ComponentActivity() {
    private lateinit var shell: WebShell

    @OptIn(ExperimentalComposeUiApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        WebView.setWebContentsDebuggingEnabled(true)   // fleetest が DOM を読むのに要る
        shell = WebShell(this)
        if (!shell.openDeepLink(intent)) shell.openHome()
        setContent {
            // testTag を resource-id として出す(#id の解決に要る)
            App(shell.state, onBack = { shell.back() }, modifier = Modifier.semantics { testTagsAsResourceId = true }) { modifier ->
                AndroidView(factory = { shell.host }, modifier = modifier)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        shell.openDeepLink(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (!shell.back()) @Suppress("DEPRECATION") super.onBackPressed()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        shell.applyFontScale(newConfig.fontScale)
    }
}
