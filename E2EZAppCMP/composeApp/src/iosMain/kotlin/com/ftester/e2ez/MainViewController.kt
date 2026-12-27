package com.ftester.e2ez

import androidx.compose.runtime.key
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.uikit.OnFocusBehavior
import androidx.compose.ui.viewinterop.UIKitInteropInteractionMode
import androidx.compose.ui.viewinterop.UIKitInteropProperties
import androidx.compose.ui.viewinterop.UIKitView
import androidx.compose.ui.window.ComposeUIViewController
import platform.Foundation.NSURL
import platform.UIKit.UIViewController

// Compose の画面より先にリンクが届いても受けられるように、画面の外で持つ
private val shell by lazy { WebShell() }

fun openDeepLink(url: NSURL) = shell.open(url)

// 余白は App の safeDrawing(キーボードを含む)で取るので、画面全体の押し上げは止める
@OptIn(ExperimentalComposeUiApi::class)
fun MainViewController(): UIViewController = ComposeUIViewController(
    configure = { onFocusBehavior = OnFocusBehavior.DoNothing }
) {
    App(shell.state, onBack = { shell.back() }) { modifier ->
        // 手前の1枚だけを載せる(裏のページを残すと、同じ id が2組になり読み上げもそこへ入る)
        val front = shell.front
        key(front) {
            UIKitView(
                factory = { front },
                modifier = modifier,
                properties = UIKitInteropProperties(
                    interactionMode = UIKitInteropInteractionMode.NonCooperative,
                    // 立てないと WebView の中身がアクセシビリティの木に出ない
                    isNativeAccessibilityEnabled = true,
                ),
            )
        }
    }
}
