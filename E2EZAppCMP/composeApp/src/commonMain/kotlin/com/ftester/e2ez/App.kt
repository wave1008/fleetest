package com.ftester.e2ez

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp

/**
 * E2EZWeb を開くだけの殻。契約は E2EZWeb/docs/ui-contract.md「殻」。画面の中身はここに足さない(Web 側だけを直す)。
 * WebView と状態は OS ごと(androidMain / iosMain の WebShell)。
 */
@Composable
fun App(state: String, onBack: () -> Unit, modifier: Modifier = Modifier, web: @Composable (Modifier) -> Unit) {
    MaterialTheme {
        // バーとキーボードのぶんを余白にしないと、下端の要素がキーボードの裏に残る
        Column(modifier.fillMaxSize().background(Color.White).windowInsetsPadding(WindowInsets.safeDrawing)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = onBack, modifier = Modifier.testTag("btn_shell_back")) { Text("戻る") }
                Spacer(Modifier.weight(1f))
                Text("shell=$state", color = Color.Black, modifier = Modifier.padding(end = 8.dp).testTag("txt_shell_state"))
            }
            // WebView は左右に余白を置かない(ページの幅の段階が WebView の幅で決まる)
            web(Modifier.fillMaxWidth().weight(1f))
        }
    }
}
