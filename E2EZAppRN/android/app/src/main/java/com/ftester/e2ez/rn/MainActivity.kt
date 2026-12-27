package com.ftester.e2ez.rn

import android.content.Intent
import android.os.Bundle
import android.view.View
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.facebook.react.ReactActivity
import com.facebook.react.ReactActivityDelegate
import com.facebook.react.defaults.DefaultNewArchitectureEntryPoint.fabricEnabled
import com.facebook.react.defaults.DefaultReactActivityDelegate

class MainActivity : ReactActivity() {
  private val webViews = ShellWebViews(this)

  override fun getMainComponentName(): String = "FTE2EZRN"

  override fun createReactActivityDelegate(): ReactActivityDelegate =
      DefaultReactActivityDelegate(this, mainComponentName, fabricEnabled)

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    // 端まで描くので、バーとキーボードのぶんを余白にしないと下端の要素がキーボードの裏に残る
    ViewCompat.setOnApplyWindowInsetsListener(findViewById<View>(android.R.id.content)) { view, insets ->
      val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime())
      view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
      WindowInsetsCompat.CONSUMED
    }
    webViews.watch()
  }

  // warm 経由のディープリンク。super が JS の Linking 'url' を発行し、setIntent は getInitialURL() 用
  override fun onNewIntent(intent: Intent) {
    webViews.cancelDialog(intent.data)
    super.onNewIntent(intent)
    setIntent(intent)
  }
}
