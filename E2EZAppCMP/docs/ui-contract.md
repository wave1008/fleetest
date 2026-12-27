# E2EZ CMP の殻

画面の中身と殻の契約は共通の [E2EZWeb/docs/ui-contract.md](../../E2EZWeb/docs/ui-contract.md)。ここには CMP 版だけの差を書く。

| 項目 | CMP 版 |
|---|---|
| アプリ ID | Android = `com.ftester.e2ez` / iOS = `com.ftester.e2ez`(他の CMP の SUT と同じく両 OS で同じ値) |
| ディープリンクのスキーム | `fte2ezcmp`(両 OS) |
| 成果物 | `dist/ios-simulator/FTE2EZ.app`・`dist/android/ft-e2ez-debug.apk`(`scripts/build-ios.sh` / `build-android.sh`) |
| 殻の作り | `#btn_shell_back`・`#txt_shell_state` は Compose の testTag、WebView は `AndroidView` / `UIKitView`(`WKWebView`) |
