# ft_e2ez_rn

fleetest の E2E テスト対象アプリ(SUT)。`E2EZWeb/` を WebView(react-native-webview)で開くだけの React Native の殻。

殻の契約の唯一の正は `E2EZWeb/docs/ui-contract.md`。React Native 固有の差は `docs/ui-contract.md`。

## ビルド

```sh
scripts/build-ios.sh      # dist/ios-simulator/FTE2EZRN.app (Release)
scripts/build-android.sh  # dist/android/ft-e2ez-rn-release.apk (Release)
```

依存(node_modules・Pods)はビルドスクリプトが lock に揃える(`Scripts/rn-deps.sh`)。
