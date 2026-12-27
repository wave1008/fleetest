# E2EZAppFlutter の差分

共通の契約は [E2EZWeb/docs/ui-contract.md](../../E2EZWeb/docs/ui-contract.md)。ここには Flutter 版だけの事項を書く。

| 項目 | 値 |
|---|---|
| bundle ID / パッケージ | `com.ftester.e2ez.flutter` |
| スキーム | `fte2ezflutter` |
| 成果物 | `dist/ios-simulator/FTE2EZFlutter.app`(`scripts/build-ios.sh`)/ `dist/android/ft-e2ez-flutter-debug.apk`(`scripts/build-android.sh`) |

- 新しい窓: webview_flutter は2枚目の窓を Dart に渡さないので、読み込み完了後のページへ JS を足して `target="_blank"` のリンク・`window.open`・`window.close` を横取りし、2枚目を URL で開く。`window.opener` は無い。読み込み完了の前に押したリンクは同じ窓で開く
- ディープリンク・alert / confirm・Cookie の書き出し(Android)はネイティブ側(`MainActivity.kt` / `SceneDelegate.swift`)。Flutter 標準のディープリンク処理は切ってある
- `#id` は `Semantics(identifier:)`
