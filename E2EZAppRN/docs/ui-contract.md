# E2EZ の殻(React Native 版)

**契約の唯一の正は `E2EZWeb/docs/ui-contract.md`**。ここには React Native 固有の差だけを書く。

- bundle id / applicationId: `com.ftester.e2ez.rn`・表示名: `FT E2EZ RN`
- ディープリンクのスキーム: `fte2ezrn`
- WebView は `react-native-webview`。`webviewDebuggingEnabled` を付ける(Release の Android で DOM を読むのに要る)

## 他の殻との差

- 新しい窓は `onOpenWindow` で URL だけを受けて2枚目を開く。`window.opener` は無く、`window.close()` は効かない
  (今の E2EZWeb はどちらも使わない)
- ダイアログの文言はネイティブ側で差し替える(iOS はライブラリのメソッドの入れ替え・Android は `WebChromeClient` の差し替え)。
  `react-native-webview` の版を上げたら確かめる
- 新しい窓の裏の本体は、iOS では `opacity: 0` で残す(他の iOS の殻は画面の階層から外す)
- 読み込み失敗のときは、ライブラリ既定のエラー表示が WebView に重なる(状態は `shell=failed`)
