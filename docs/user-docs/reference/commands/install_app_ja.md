# installApp, removeApp, clearAppData

[in English](install_app.md)

テスト対象アプリのインストール・アンインストール・データ初期化を行います。

## 関数

| 関数 | 説明 |
|---|---|
| `installApp(appPackageFile?)` | アプリをインストールします(iOS: `.app` / Android: `.apk` または `.apks`。`.apks` は Mac に bundletool が必要です)。`appPackageFile` を省略すると、アプリプロファイル(実行プロファイルの `app` が指すもの)の `<platform>.appPath` が使われます。実機では、`appPathPhysical` があればそちらを優先します。引数で明示した値は、どちらのプロファイルの値よりも優先されます。 |
| `removeApp(appID?)` | アプリをアンインストールします。`appID` を省略したときの解決は `launchApp()` の `appID` と同じです。 |
| `clearAppData(appID?)` | アプリは残したまま、データと権限だけを消します。オンボーディングや権限ダイアログが再び出るようになります。`appID` を省略したときの解決は `launchApp()` の `appID` と同じです。 |

## 例

```swift
installApp()                       // アプリプロファイルの appPath から
launchApp()                        // inapp-boost モードの iOS では install の直後に呼ぶ
installApp("/path/to/MyApp.app")
clearAppData()                     // 初回起動相当の状態に戻す
removeApp()
```

## 注意点

- **iOS の既定(inapp-boost モード)では、`installApp()` の直後に `launchApp()` を呼んでください。** インストールするとアプリの中のブリッジが
  終了し、次の `launchApp()` で入れ直すまで `tap` などの操作が届きません(ステップに `the in-app bridge will be reinjected on the next
  launchApp()` の注記が出ます)。
- **アプリを入れ直しても権限は戻りません。** iOS Simulator では、アプリを削除して再インストール
  しても TCC(位置情報など)の許可が残ったままで、許可ダイアログは再び出ません。「入れ直せば
  初回の状態になる」ことを前提にしたシナリオは書けないので、権限も初回の状態に戻したいときは `clearAppData()` を
  使ってください。
- **`clearAppData()` は権限(iOS の TCC / Android の実行時権限)も未許可へ戻します。** 権限
  ダイアログが再び出るので、オンボーディングや初回起動時に権限を求める流れを検証したいときに使います。
- iOS の実機にはデータだけを消す手段が無いので、`clearAppData()` は**アプリを入れ直して**データを消します(インストールの
  分だけ時間がかかります。注記 `reinstalled-to-clear-data` が付きます)。入れ直すときに使うアプリとして、アプリプロファイルの `appPathPhysical` に
  実機用のビルドを設定し、`--profile` で実行してください。入れ直すアプリが無いとき、別のアプリ(bundle ID 違い)のとき、
  Simulator 用のビルド(実機は受け付けません)のときは入れ直せないので、アンインストールせずに失敗します。
- `clearAppData()` は `NSUserDefaults` / `SharedPreferences` を消しますが、**キーチェーン
  (iOS)/ Keystore(Android)に保存した値は消えません**。オンボーディングを表示するかどうかの判定に使う値をそこに保存している
  アプリでは、初回起動の状態を再現できません。
- **iOS Simulator の `clearAppData()` は WebView の Cookie を消しません。** Cookie は、ほかのアプリと共用する
  デバイス全体の保存先にあるため、Web のログイン状態が残ることがあります(アプリが WebKit を使っていた場合は
  注記 `webview-cookies-kept` が出ます)。ログアウトした状態から始める必要があるときは、シナリオでログアウトしてください。
- **fleetest 自身のブリッジは対象にできません。** ブリッジの ID(Android の `com.example.ftbridge`、iOS の ID が `.ftrunner`・`.ftrunner.uitests`・`.ftrunner.uitests.xctrunner` で終わるランナー)を `removeApp` / `clearAppData` に渡すと、
  何も送らずに失敗します。消すとブリッジ自身が止まり、デバイスを操作できなくなるためです。
- **シナリオのテスト対象アプリ自身を `removeApp()` で消すと、以降のシナリオを正しく実行できなくなります。**
  そこでシナリオを終えるつもりのときだけ呼んでください。
- **Android では(実機・Emulator を問わず)、インストールの間だけ `adb install` の検証
  (Play Protect の「アプリをセキュリティ確認のために送信しますか?」)を無効にし、終わったら端末の
  設定を元に戻します。** テスト対象のアプリが Google へ送られることはありません。この検証が有効だと、release 署名の
  APK では、ダイアログが出て `adb install` が止まったままになります(Google Play
  入りの Emulator でも同じです)。この切り替えをやめるには、実行プロファイルの `playProtectBypass`(既定 true)を false にします。

### Link
- [index](../../index_ja.md)
