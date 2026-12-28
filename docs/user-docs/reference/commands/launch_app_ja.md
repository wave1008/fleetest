# launchApp, restartApp, terminateApp, openURL

[in English](launch_app.md)

テスト対象アプリの起動・再起動・終了と、ディープリンク URL の配送を行います。

## 関数

| 関数 | 説明 |
|---|---|
| `launchApp(appID?, url:)` | 起動中なら終了してから、あらためて起動します(エントリー画面から始まります)。`url:` を渡すと起動直後にその URL を配送します(配送の詳細は下の `openURL` 参照)。配送は最初の画面が描かれてから(タップできる要素が現れるまで既定の待ち時間だけ待ちます。React Native などは画面が出る前に届いた URL を捨てるためです。現れないまま配送したときは注記 `launch-url-before-interactive-ui` が付き、ステップは失敗しません)。`appID` 省略時は既定アプリになります(後述)。 |
| `openURL(url)` | 起動済みのアプリへ URL(ディープリンク)を配送します(**アプリを再起動しません** = warm 配送)。今の画面の上に遷移が積まれます。カスタムスキーム前提です。Universal Links / App Links(`https://`)は AASA/assetlinks.json の取得状態に左右され、Simulator では Safari に流れることがあります。iOS の inapp-boost モードでは、別のアプリを開く URL のときはアプリが前面から外れるまで(最大 2 秒)待ってから次のステップへ進みます(実機では自分のアプリの URL でも待ちます)。 |
| `restartApp(appID?)` | 終了してから起動し直します(プロセス内状態のリセットに)。`appID` 省略時の解決は `launchApp()` と同じです。 |
| `terminateApp()` | アプリを終了します。 |

## 例

```swift
launchApp()                                  // この run の既定アプリ
launchApp("com.example.myapp")
launchApp(url: "myapp://product/42")         // 新規プロセスで起動してから URL を配送
openURL("myapp://cart")                      // 起動済みのアプリへ配送
restartApp()
terminateApp()
```

## 注意点

- **`launchApp` は起動済みでも前面化ではなく、常にプロセスを終了してから起動し直します。**
  どの呼び出しもエントリー画面から始まります。ただし、**起動すると前の画面を復元するアプリ**(OS の標準アプリの連絡先・メモ等)は例外で、
  連絡先で検索の画面、メモで前回開いたノート、電卓で前回の表示状態、ストップウォッチで動き続ける計測が復元された例があります。
  そうしたアプリは `launchApp()` の直後に、一覧へ戻す手順(`ifCanSelect` で戻るボタンを押す等)を置きます。
- **OS の標準アプリは、端末の OS の版・言語・既に入っているデータで画面が変わります。** 版が違うと id や画面の構成が、言語が違うとラベルや
  表示の書式(ストップウォッチの `00:00.00` と `00` など)が変わり、端末に元からある予定・アラームで並びが変わり、その端末で初めて開くアプリは初回の案内(ようこそ・サインインの勧め)から始まります。シナリオは作成した端末と
  同じ版・言語の端末で回し、既存のデータに依らない書き方(自分で作ったデータを固有の名前で指す)にし、初回の案内は `ifCanSelect` で閉じる手順を置きます。
- **`terminateApp()` の後の条件と「無い」の検証は、止めた答えになります。** `ifCanSelect` / `repeatWhileCanSelect` / `select` は「無い」で、注記 `the app was stopped by terminateApp` が付きます。`notExist` / `countIs(…, 0)` / `keyboardIsNotShown` は注記 `absence-on-stopped-app`(iOS)/ `absence-checked-on-another-app`(Android)付きで通ります。Android では `home()` / `back()` / `appSwitcher()` を挟んだ後や `notExist(…, scroll:)` でも同じです(ランチャーをスクロールしません)。止めたアプリの「無い」は、レポートの提案「ifCanSelect never matched」には数えません。
- **シナリオの最初には `launchApp()` を書いてください。** iOS の既定(inapp-boost モード)では、何も起動していないシナリオの最初の操作や検証のときに
  テスト対象のアプリが前面に無いと、そのステップは「先に `launchApp()` を呼ぶ」という案内つきで失敗します。前のシナリオが残した画面には頼れません。
- **`launchApp` はアプリのデータ(保存内容・ログイン状態など)を消しません。**
  消えるのはプロセスと画面の状態だけです。データを消すのは `clearAppData()` です(iOS Simulator の WebView の Cookie は残ります)。
- **iOS の既定(inapp-boost モード)では、シナリオの途中にそのシナリオのアプリ以外を `launchApp` / `restartApp` すると失敗します。**
  in-app ブリッジはテスト対象のアプリの中で動くので、別のアプリを駆動できないためです。別のアプリ(設定アプリ等)の手順は、
  そのアプリをアプリプロファイルに持つ実行プロファイルの別のシナリオに置いてください。そのシナリオは
  自動で XCUITest ブリッジ経由で動きます。
- **fleetest 自身のブリッジは対象にできません。** ブリッジの ID(Android の `com.example.ftbridge`、iOS の ID が `.ftrunner`・`.ftrunner.uitests`・`.ftrunner.uitests.xctrunner` で終わるランナー)を `launchApp` / `restartApp` に渡すと、
  何も送らずに失敗します。起動するとブリッジ自身が止まり、デバイスを操作できなくなるためです。
- **既定アプリ**(`appID` を省略したとき。`launchApp` / `restartApp` /
  `removeApp` / `clearAppData` 共通)は実行プロファイルの
  `app` → アプリプロファイル → 実行中 platform の `ios.app` / `android.app` の順で決まります。
  `@TestClass` に `app:` は書けない(書くとコンパイルエラー)ので、同じシナリオが `--profile ios-run` と
  `--profile android-run` でそれぞれのアプリを対象に走り、クラスを複製する必要がありません。`terminateApp()` は `appID` を取らず、最後に起動したアプリ(その後に `openURL` で対象アプリを開いていればそのアプリ)を止めます。何も起動していなければ既定アプリを止めます。`appIs` には ID が必須です。
  プロファイル無し(`--port` / `--serial`)のときは `--app-id <bundleID>` で渡します。

  複数のアプリをテストするプロジェクトは、アプリごとに実行プロファイルを分けてそのシナリオを置くか、
  別のアプリへ切り替えるステップで bundle ID を明示します(`launchApp("<ID>")`。
  `restartApp("<ID>")`・`clearAppData("<ID>")` も同じ)。
- **Android の `openURL` / `launchApp(url:)` は、対象アプリがその URL を受けられるときは対象アプリへ、受けられないときは受けられるアプリへ配ります** — 送る前に、対象アプリにその URL を受ける画面があるかを OS に問い合わせ、無ければ package を付けずに配ります(iOS と同じ)。別のアプリのスキームの URL も届きます。別のアプリへ届いても合否は変えません(別のアプリを開くつもりのシナリオがあるため)が、`openURL` のステップに注記 `open-url-sent-without-package`(前面のアプリが読めたら名前も)が付き、対象アプリが前面に戻るまでの間、そのアプリの画面で通った `exist` / `tap` / `waitForDisplay` には注記 `opened-url-landed-on-another-app` が付きます。対象アプリにしかないもの(パッケージ名・版の表示など)を確認すると、取り違えに気づけます。別のアプリは `launchApp("<アプリ ID>")` でも開けます。
- **`openURL` はプロセスを再起動しません** — ここが `launchApp(url:)` との違いです(あちらは
  先にプロセスを再起動してから配送します)。アプリが起動済みの状態でディープリンクの着信を
  検証したいときに使います。
- **ブラウザでは、`openURL` で開いたページが履歴に積まれないことがあります。** iOS の Safari で、`openURL` で別のページへ移っても
  「戻る」が無効のままでした。戻る・進むを確認するときは、ページの中のリンクをたどるか、アドレスバーに入力して移ります。
- iOS Simulator では、あるアプリへの初回の `openURL` 配送時に、OS の確認アラート
  (「"アプリ名"で開きますか?」)が1回だけ出ることがあり、どちらの iOS モードでもこれを
  自動了承します。以降は端末+アプリの組で同意が永続します。このアラートの確認の後で、セッションを
  テスト対象のアプリへ向け直せなかったとき(ホーム画面に向いたままの可能性があり、
  続く XCUITest 経由の操作がアプリに届かないことがあります)、ステップは失敗しませんが注記
  `open-url-session-not-restored` が付きます。注記が付くのは、この確認が走った配送の回だけです。
- 未起動のアプリに `openURL` を送ると OS がアプリを起動して開きますが、想定用途ではありません。
  未起動から URL で開く挙動の検証には、`launchApp(url:)` を使ってください。
- URL を届けた後にアプリが落ちていた(処理の途中で終了・クラッシュした)ときは、`openURL` のステップが
  失敗します(Simulator と Android。iOS の実機はアプリの生死を確認できないので、次の操作で失敗します)。

### Link
- [index](../../index_ja.md)
