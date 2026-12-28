# WebView 内の要素

[in English](webview.md)

ネイティブの WebView(iOS `WKWebView` / Android `android.webkit.WebView`)の中身も、
ネイティブ要素と同じセレクタ・同じコマンドで操作できます。ただし、ネイティブ画面と規約が
次の点で異なります。

## `#id` が使えるかは読み取り経路で決まる

HTML の `id` 属性を `#id` として使えるかどうかは、ツリーの読み取り方法によって決まります。
DOM を直接読める経路(iOS の inapp-boost モード、Android の WebView・ブラウザ)や、a11y が id を
出す構成(Android WebView 150 以降)では使えます。**iOS の xcuitest モードでは出ません**
—— WebKit が HTML の `id` を a11y へ渡さないためです。iOS の既定の inapp-boost モードは WebView
の中身の読み取り・委譲を自動で行うため、シナリオ側で特別な書き分けは不要です。

## 画面に見えているとおりに指す

HTML の作りやアクセシビリティの設定を調べなくても、画面に見えている文字をそのまま書けます。`div` や `span` に
クリックの処理を付けただけのボタンも、同じ書き方で指せます。

```swift
tap("空室を読む")                              // 横に並んだボタンの1つ
type("電話:belowInput", "0901234")             // 「電話」という文字の下にある欄
exist("予約の前に利用規約と取消料をお読みください。")   // 途中にリンクのある文も全体で1つ
tap("取消料")                                 // その文の中のリンク
```

- **1つに読める文字は、1つの要素になります。** HTML の中で文字が細かく分かれていても、同じ書式で続いていればつながります。
- **書式・囲み・余白で分かれて見える文字は、別の要素になります。** 大きさ・太さ・色が違う部分は、アプリの画面と同じように別々です。
  文の前後に付いたバッジやボタンも別の要素です。文の途中にある枠で囲まれた語(「保存は Enter を押します」の Enter など)は、文に含まれます。
- **文の途中のリンク・太字・大きさの違う数字と、改行(`<br>`)で分けた行は、文全体でも、その部分だけでも指せます。** 文を `tap` したとき、中にリンクやボタンがちょうど1つあれば、そこを押します。
  太字の部分や1行だけが選ばれたり数えられたりするのは、ほかに一致する要素が無いときだけです(相対セレクタでは、その方向に無いとき)。文の中に太字の「保存」があり、別に「保存」ボタンもあるページでは、`tap("保存")` はボタンを押します。`exist` と `notExist` は、文の一部も見て判定します。
- **ボタンやリンクは、中の文字と合わせて1つと数えます。** `countIs("詳細", 3)` は、画面に見えている「詳細」の数と合います。

- **同じサイトの `iframe` の中と、開いた shadow DOM の中**も、同じ書き方で指せます。
- **ページの中の、その部分だけがスクロールする枠**は、`id` があれば `scrollFrame: "#box_inner"` で指せます。

iOS の xcuitest モードでは、iOS が公開するアクセシビリティの情報を読みます。この場合、アクセシビリティを設定していない部品の
まとまり方は、WebKit の公開のしかたに従います。

### 一覧に出ないもの

**現時点の制約**:

- **`aria-hidden="true"` を付けた文字**は、画面に見えていても一覧に出ません(アプリで支援技術から隠した文字と同じ扱いです)。
  見出しの文字を隠して欄に `aria-label` を付けた作りでは、`クーポン:belowInput` が「クーポン」という名前の**欄の下の欄**を指します。
  `type("クーポン", "SPRING")` のように、欄を名前で直接指してください。
- **画面の外へスクロールした見出しや、上部に固定された帯に隠れた見出し**は一覧に出ません。欄だけが見えていても `電話:belowInput` は見つからないので、
  `type("電話:belowInput", "0901234", scroll: .down)` のように `scroll:` を付けます。
- **別のサイトの `iframe` の中と、閉じた shadow DOM の中**は、読み取れません。
- **アクセシビリティの設定が無く、アイコンだけのボタン**は、名前の無い `button` として出ます(名前になる文字が無いため)。
  `大人2名:rightButton` のように隣の文字から指すか、画像で指します。

### MCP サーバーで見た一覧と、実行のときの一覧の違い(iOS)

MCP サーバーからシミュレータのアプリを操作すると、WebView の中は、既定の inapp-boost モードの実行と同じようにページから直接読みます。
Web の `#id` も、空の日付欄も、チェックの状態も同じように見えます。

そのためには、**アプリが WebView の検査を許可している**必要があります。デバッグ版のアプリに、次の1行を足してください。

```swift
webView.isInspectable = true
```

**現時点の制約**:

- 次のときは、iOS が公開するアクセシビリティの情報で読みます。Web の `#id` や空の日付欄は一覧に出ず、画面の外へスクロールした文字が残ることがあります。
  上の2つのときは、ページから読めなかった理由が MCP の応答に出ます。
  - アプリが WebView の検査を許可していない
  - 1つの画面に WebView が2つ以上ある
  - 実機を操作している、または実行プロファイルが xcuitest モード(実行のときも同じ読み方なので、一覧は実行とそろいます)
- **キーボードの上の「次へ」などのボタン**は、MCP の一覧には出ますが、inapp-boost モードの実行では見つかりません。
  日付欄は `tap("日付:rightInput")` のように直接指してください。

シナリオを書いたら、`ft_run_scenario` に実行プロファイル(`profile`)を渡して確認してください。渡さないと iOS では
xcuitest モードで動くので、Web の `#id` が見つからず、inapp-boost モードでの失敗にも気付けません。

### 書式を付けられる入力欄

太字などの書式を付けられる欄(HTML の `contenteditable`)にも、`type("本文:belowInput", "…")` で入力できます。

**現時点の制約**: Android では、アプリの WebView がデバッグ可能なとき(デバッグビルドなど)だけ、入力がページに伝わります。
リリースビルドでは画面の文字は変わりますが、ページは入力があったことに気付きません。保存ボタンが押せるようになるなど、
ページ側の変化もあわせて検証してください。

## 入力欄は2節で書く

```swift
// フィールドの id は "email_input"、placeholder は "Email"
type("#email_input||#Email", "user@example.com")
```

入力欄のセレクタは、**`#` の節を2つ `||` で繋いで**書きます —— フィールドの `id` の節と、
placeholder の節です。`#x` は identifier で引けなければ placeholder を引く(後述)ので、
この2節でも「id だけ出る構成」「placeholder だけ出る構成」の両方を覆えます。これが重要な
のは、**Android は WebView の版で id と placeholder の出方が入れ替わる**からです。片方だけ
書くと、書かなかった側の構成で「セレクタが見つからない」になります。

## コンテナの型とタイミング

コンテナ自体は `.webView` 型で出ます(`.webView >> …` のスコープ起点にできます)。画面遷移
直後は余裕を持ってください —— 中身が a11y/DOM ツリーに現れるまで数秒かかることがあるため、
WebView 画面へ着地した直後の最初の検証は `waitSeconds:` を長めに取ってください。

## `#x` は placeholder も引く

```swift
type("#email_input", "user@example.com")   // id で一致、無ければ placeholder で一致
```

`#x` はまず `id` の完全一致を試み、**identifier で1件も引けなかったときだけ** placeholder
を試します。つまり `#x` の1節だけでも「id/placeholder のどちらか一方しか出ない」構成を
カバーできます。上の2節形が必要なのは、実行時に構成が揺れて(例: Android の WebView の版)
**両方の可能性**を覆いたいときです。

## Android の Chrome

対象は Chrome(`com.android.chrome`)だけです。

- **ページの中身**: Chrome がページの中身(見出し・本文・リンク)を要素の一覧に出さないことがあります(実機で起きます)。
  そのときは、fleetest がページから直接読み取ります。
- **入力**: ページから読み取った入力欄への入力は、ページへ直接送ります。人が入力したときと同じように、ページの入力イベントと
  入力チェックが動きます。
- **ページの中のスクロール領域**: ページの先頭で、`scrollFrame:` を指定せずに上へ戻る向き(`scroll: .up`)に探すと、
  ページ内にスクロールできる領域が1つだけあれば、その中をスワイプします(ページを引っ張って再読み込みしないためです)。
- **現時点の制約**: `scrollFrame:` を指定しない下向きの探索は、1回目のスワイプが大きいため、ページの中の小さい
  スクロール領域では行を飛び越すことがあります。小さい領域は、既定の8回では目的の行に届かないこともあります。
  `scrollFrame:` で領域を指定するか(領域の `id` を使います)、`maxSwipes:` を増やしてください。

## Android: WebView の層がスクリーンショットに写らないことがある

Android では、端末のスクリーンショットが WebView の層をまるごと落とすことがあります
(a11y ツリーには全要素が実座標のまま載っているのに、撮った画像だけがその領域が空白になる)。
これは間欠的で、アプリを起動し直すと直ることがあります。そのため**到達確認は
スクリーンショットではなくツリーのアサーション(`exist` / `notExist`)で書いてください** ——
スクリーンショットに基づく確認は、シナリオ自体とは無関係な理由で失敗することがあります。
スクリーンショットに WebView の中身を写すには、WebView のデバッグ用の接続が開いている必要も
あります(端末が debuggable な Emulator・アプリが debug ビルド・アプリが
`WebView.setWebContentsDebuggingEnabled(true)` を呼んでいる、のどれか。下の DOM の読み取りと同じ条件です)。スクリーンショットの扱いは[screenshot](../commands/screenshot_ja.md)を参照してください。

## Android: `user` システムイメージ(Play Store イメージ)では DOM 経路が閉じる

Android では、fleetest はアプリの WebView の中身を Chromium の devtools ソケット
(`webview_devtools_remote_<pid>`)経由で読みます。Chromium がこのソケットを開くのは、
次の**どれか1つ**が成り立つときだけです: システムイメージが debuggable である
(`ro.debuggable=1` —— **Google APIs** イメージの `userdebug` ビルド)、アプリが debuggable
ビルドである、アプリ自身が `WebView.setWebContentsDebuggingEnabled(true)` を呼んでいる。

**Play Store イメージ(`google_apis_playstore`)は `user` ビルド(`ro.debuggable=0`)です。**
そこでアプリの release ビルドを回すと3つのどれも成り立たず、ソケットは開かないまま
fleetest は警告なしに a11y ツリーへ落ちます。症状は、DOM にしか無い属性 —— とくに
`placeholder` —— が一致しなくなることで、同じシナリオが Google APIs イメージでは緑に
なります。他はどこも異常に見えません: APK も WebView の版も同一で、違うのは AVD の
システムイメージだけです。

これが起きると fleetest はデバイスごとに1回、原因を stderr に示します:

```
⚠️ [emulator-5556] could not read com.example.app's WebView content over CDP — falling back to
   the accessibility tree. … the system is not debuggable (ro.debuggable=0) and the app under
   test is not a debuggable build either …
```

直し方は3つのどれか1つで足ります:

- **AVD を Google APIs イメージ(`google_apis`。`google_apis_playstore` ではなく)から作る**
  —— release ビルドをそのまま回せるので、テスト用フリートにはこれを勧めます
- アプリの **debuggable ビルド**をテストする
- アプリ側で **`WebView.setWebContentsDebuggingEnabled(true)`** を呼ぶ

どの状況かは `adb -s <serial> shell getprop ro.debuggable` で確認できます(`1` なら
アプリのビルドに関わらずソケットは開けます)。

### Link
- [index](../../index_ja.md)
