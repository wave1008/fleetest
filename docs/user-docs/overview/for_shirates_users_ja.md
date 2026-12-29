# Shirates 利用者向けの対応表

[in English](for_shirates_users.md)

fleetest の Swift DSL は Shirates(Classic)の慣習に準拠しており、コマンド名・引数名・
既定値・挙動を**原則**としてそのまま踏襲しています。ただし、名前が違うもの(下表)や、ニックネームなど
意図的に用意していないものがあるので、乗り換える前にこのページを一度通読してください。

このページでは、同名で使えるもの、名前が違うもの、fleetest に無いもの、fleetest にしか無いものを
順に一覧で示します。

## 構造の対応

| Shirates | fleetest |
|---|---|
| `scenario` / `case` / `condition` / `action` / `expectation` | `scenario` / `scene` / `condition` / `action` / `expectation` |
| `UITest` クラス | `@TestClass` を付けたクラス |
| `@Testrun` | 実行プロファイル(`profiles/runs/<name>.json`) |

## 同名でそのまま使えるもの

| 分類 | コマンド |
|---|---|
| タップ・アプリアイコン | `tap`(+`holdSeconds:`)、`tapAppIcon` |
| 存在検証 | `exist`、`appIs` |
| 取得した要素 | `lastElement` |
| キーボード・入力 | `pressEnter`、`clearInput`、`hideKeyboard`(iOS ではキーボードの閉じ方が違う)、`keyboardIsShown` / `keyboardIsNotShown` |
| 属性・状態の検証 | `idIs`、`enabledIsTrue` / `enabledIsFalse`、`checkIsON` / `checkIsOFF` |
| テキスト・値の検証 | `textIs` / `textIsNot` / `textContains(Not)` / `textStartsWith(Not)` / `textEndsWith(Not)` / `textMatches(Not)` / `textMatchesDateFormat` / `textIsEmpty` / `textIsNotEmpty`、`valueIs…` も同じ10種類がそろっている |
| 任意の値の検証 | `thisIs` / `thisIsNot` / `thisIsTrue` / `thisIsFalse` / `thisIsEmpty` / `thisIsNotEmpty` / `thisIsBlank` / `thisIsNotBlank` / `thisContains(Not)` / `thisStartsWith(Not)` / `thisEndsWith(Not)` / `thisMatches(Not)` / `thisMatchesDateFormat` / `thisIsGreaterThan(OrEqual)` / `thisIsLessThan(OrEqual)` |
| スクロール | `scrollDown/Up/Left/Right`(+`repeat:`)、`scrollToBottom/Top/RightEdge/LeftEdge`(+`maxSwipes:`)、`withScrollDown/Up/Left/Right`、`withoutScroll`、`scrollFrame`、`startMarginRatio` / `endMarginRatio` |
| フリック | `flickCenterToTop/Bottom/Left/Right`、`flickLeftToRight/RightToLeft`、`flickBottomToTop/TopToBottom` |
| スワイプ | `swipePointToPoint`、`swipeElementToElement` |
| 分岐 | `ifCanSelect { }.ifElse { }`、`ios { }` / `android { }` |
| 割り込み制御 | `suppressHandler { }` / `useHandler { }` / `disableHandler()` / `enableHandler()` |
| アプリ制御 | `launchApp` / `terminateApp` / `restartApp` / `installApp` / `removeApp` |
| 待機 | `wait` / `waitForDisplay` / `waitForClose` |
| 記録・フロー | `procedure`、`screenshot`、`verify`、`@Deleted` |
| 前後処理 | `beforeEach` / `afterEach` |
| メモ | `writeMemo` / `readMemo` / `clearMemo` / `memoTextAs`(範囲はテスト関数の中だけ) |
| run メモ | `writeRunMemo` / `readRunMemo` / `clearRunMemo` / `runMemoTextAs` |
| ログのフォルダ | `TestLog.directoryForLog` |

## 名前・形が違うもの

| Shirates | fleetest | 備考 |
|---|---|---|
| `dontExist` | `notExist(sel, waitSeconds:scroll:maxSwipes:)` | `exist` の否定だと分かりやすい名前にしている |
| `sendKeys` | `type("…")` / `type(sel, "…")` | `type(sel, "…")` は既定で入力欄をクリアしてから入力する(Shirates の `sendKeys` は追記で、クリアは別のコマンド)。Shirates と同じく追記したいときは `replace: false` を付ける |
| `pressBack` | `back()` | 両 OS で使える(iOS では、ナビゲーションバーに戻るボタンが無ければエッジスワイプで戻る) |
| `pressHome` | `home()` | 両 OS で使える |
| `irregularHandler { }`(ラムダ登録) | `irregularHandler(sel, dismiss:, times:)` | ラムダではなくセレクタで宣言する。表示されるかどうか決まっていないアプリ内モーダルを、表示されるたびに自動で閉じる |
| `goPreviousApp` | `appSwitcher()` | アプリスイッチャーを開くだけで、直前のアプリへの切り替えまでは行わない |
| `displayedIs` | `visibility:` 引数 + 実行プロファイルの `fmTextVisibilityCheck` / `ocrTextVisibilityCheck` | 可視性の確認は独立したアサーションではなく、各コマンドの引数として指定する |
| `doUntilTrue` | `doUntilTrue` | ブロックが throw するとすぐに失敗する(Shirates の既定はリトライ)。`retryOnError` などの引数は無い |
| `select` | `select` | 見つからなくても失敗せず、空要素を返す。要素があることを保証したいときは `exist` を使う |

## fleetest に無いものと、代わりの書き方

| Shirates | fleetest での代替 |
|---|---|
| ニックネーム(セレクタ/画面/データセットのニックネーム) | セレクタを直接書く(名前から間接的に参照する仕組みは無い) |
| `screenIs` / `screenIsOf` / `isScreen(Of)` / `waitScreen(Of)` / `switchScreen` | `screenLooksLike("説明文")`(FM 視覚検証)、またはその画面にしか無い要素に対する `exist(sel)` を使う |
| `dontExistImage` / `canFindImage` / `imageContains`(画像テンプレートマッチングの検証) | [`findImage`](../reference/commands/find_image_ja.md) の戻り値を `.isEmpty` で確認するか、`screenLooksLike("説明文")`(FM マルチモーダル視覚検証)を使う。`findImage*` / `findImages` / `existImage*` / [`imageIs`](../reference/commands/image_assertion_ja.md) は同じ名前で使える |
| `tapWithoutScroll` / `existWithoutScroll` / `selectWithoutScroll` / `existImageWithoutScroll` | 各コマンドに `scroll: .noScroll` を渡す(`exist(sel, scroll: .noScroll)`)。ブロック全体でスクロールを無効にするときは `withoutScroll { }` を使う |
| `tapWithScrollDown` / `existWithScrollUp` / `selectWithScrollLeft` / `findImageWithScrollDown` など(`*WithScroll*`) | 各コマンドに `scroll:` を渡す(`tap(sel, scroll: .down)` / `existImage(label, scroll: .down)`)。スクロールを指定する方法は `scroll:` 引数だけ |
| `macro` | 通常の Swift 関数を使う。`@FTCommand("説明")` を付けると DSL コマンド索引(`ft_dsl_commands`)に掲載され、エージェントが見つけて再利用できる([独自コマンド](../reference/testclass/custom_commands_ja.md)) |
| `manual` / `knownIssue` | 無い。コマンドが失敗すると必ずシナリオを中断する。失敗を「想定内」として無視する方法は無い |
| `must` / `should` / `want`、`SKIP` / `MANUAL` / `NOTIMPL` | 無い。OS 限定のテストは `@TestClass(platform:)` / `@Test(platform:)` を使う |
| データセットの `app` / `dataPattern` | 無い。Swift のリテラル・定数をシナリオに直接書く |
| データセットの `account` / `data` | 同じ名前・同じ引数で使える([テストデータ・アカウント](../reference/commands/dataset_ja.md)) |
| `canSelect` 単独 | `ifCanSelect { }` か `repeatWhileCanSelect(sel, maxLoopCount:) { }` の形で使う |
| `existAll` / `canSelectAll` / `dontExistAll` | 個別の `exist` をチェーンで並べる(要素ごとに `waitSeconds:` / `scroll:` を指定できる) |
| `tempSelector` / `tempValue` | 呼び出し箇所にセレクタを直接書く |
| `withContext`(native/web コンテキスト切替) | 不要。WebView の中身も、コンテキストを切り替えずに同じセレクタ・同じコマンドで読める |
| `swipeCenterTo*` など swipe 系のコマンド | `swipe(.up)` など(方向を引数で指定する1つのコマンド) |
| `cell` / `cellOf` | セレクタのスコープ `>>` |
| `accessIs*` | `#id` |
| `classIs` | セレクタの `.型` |
| `assertEquals` | `thisIs` |
| `ifTrue` / `ifFalse` / `ifScreenIs` / `ifCheckON` | Swift の `if` |
| `shell` | `procedure { }` |
| `describe` / `caption` / `comment` / `output` | `scene` の説明文 |
| `silent` / `info` / `warn`、`onScreen` / `onError`、`isAppInstalled` | 無い |
| `beforeAllAfterSetup` | `setUpDevice()` |
| `setEventHandlers` | `beforeEach()` の中で書く |
| `typeChars` | 不要 |
| `internetOn/Off`・`wiFiOn/Off`・`mobileOn/Off` | 無い。iOS では Simulator も実機も外部から通信を切れないため、どの構成でも同じ書き方で動くコマンドにはできない。自分で管理しているサーバーの失敗を再現するには、[compose.yaml](../reference/writing/services_ja.md) で起動したテスト用サーバーを、[`httpRequest`](../reference/commands/http_request_ja.md) で失敗を返す状態に切り替える。外部サイトへの通信の失敗は再現できない |

## まだ無いもの(追加予定)

次のコマンドは、今のところ代わりに書く方法もありません。

| Shirates | 状況 |
|---|---|
| `pressSearch`・`pressTab`・`pressKeys`・`pressAndroid` | 追加予定 |
| `tapCenterOfScreen`・`tapCenterOf`・`tapOffset` | 追加予定 |

## fleetest 独自のコマンド

次の表は、Shirates に対応するものが無いコマンドや機能の一覧です。

| コマンド | 内容 |
|---|---|
| `fold()` / `unfold()` / `hinge(_)` | 折りたたみ端末を折りたたむ / 開く / ヒンジの角度を設定する |
| `beforeAll` / `afterAll` / `setUpDevice` / `tearDownDevice` | run × クラス、またはデバイス × クラスの単位で1回だけ実行される前後処理 |
| `TestLog.directoryForTemp` | 一時フォルダ |
| `maxGestureSeconds:` | 秒数を指定するジェスチャ系コマンド(`tap(holdSeconds:)`・swipe・pinch・flick など)の引数。既定の秒数上限(10秒)を、そのコマンド1回に限り最大60秒まで引き上げる |
| `screenLooksLike("説明文")` | スクリーンショットと自然文を照合する FM マルチモーダル視覚検証 |
| `countIs(sel, n)` | 一致する要素数を検証する |
| `scrollTo(sel, direction:, maxSwipes:)` | セレクタに一致する要素が見つかるまで、指定した方向へスクロールする |
| `swipeBy(sel?, dxRatio:dyRatio:)` | 対象のサイズに対する比率で移動量を指定してドラッグする(斜めも可。地図のパンに使う) |
| `doubleTap(sel?)` | OS がダブルタップと認識する操作を行う(`tap` を2回書いても、通信の往復でダブルタップの判定時間を超えるため代用できない) |
| `pinchOut(sel?, scale:)` / `pinchIn(sel?, scale:)` | 2本指でピンチズームする |
| `gesture(sel?) { FTFinger(x:y:).move(...).hold(...) }` | 1本以上の指の動きを、途中で指を離さない1回の連続したタッチとして再生する。パターンロック・長押しからのドラッグ・独自の複数指ジェスチャに使う |
| `clearAppData(bundleID?)` | 再インストールせずにアプリのデータと権限を消す(初回起動や権限ダイアログのテストに使う) |
| `openURL(url)` / `launchApp(url:)` | ディープリンクを開く(アプリを再起動しない / 再起動する) |
| `rotateTo(.landscape)` | 画面を回転する。シナリオ終了時に元の向きへ自動で戻る |
| `waitForSettle(sel?, quietSeconds:, throwsException:, waitSeconds:)` | 画面(または要素の範囲)のピクセルの変化が完全に止まり、ツリーにもその画面が反映されるまで待つ。スクロールの慣性が完全に止まった画面で、画像の判定やスクリーンショットの撮影をしたいときに使う([wait](../reference/commands/wait_ja.md)) |
| `hold(sel, holdSeconds:) { }` | 押している間だけ表示される部品(ツールチップなど)を確認する。指で押している間にブロックの中身を実行する([gestures](../reference/commands/gestures_ja.md)) |
| `dataFile(filename)` / `addMedia(filename)` | データセットのフォルダにあるファイル(CSV・JSON・画像)の `URL` を取得する / 画像・動画を写真ライブラリに追加する(iOS 実機では失敗する)([dataset](../reference/commands/dataset_ja.md)) |
| `httpRequest(url, method:, headers:, body:, waitSeconds:)` | サンドボックスの中から外部の API を呼び出す。4xx/5xx の応答は失敗にせず、通信の失敗とタイムアウトは失敗にする([http_request](../reference/commands/http_request_ja.md)) |
| `tap(sel, linkText:)` | 段落の文中にあるリンクを、要素の中で文字列が表示されている位置をタップして開く(位置はツリーの子孫 → OCR の順に探し、見つからなければ失敗にする) |
| `iosAlertHandler(alert:, button:)` | iOS のシステムアラート(権限の確認など)を自動で閉じる(アラートはアプリとは別のプロセスが表示するので、`irregularHandler` では扱えない) |
| `@Draft("理由")` | 実装中(未完成)であることを示す。`@Deleted` と同様に一括実行から除外されるが、ID を完全一致で指定すれば実行できる |
| 型付きセレクタ(`Sel`) | `tap(.id("login_btn").or(.text("ログイン")))` のように書く。文字列版と同じロケータだが、綴りの誤りがコンパイルエラーになる |
| `#id` は `placeholder` も参照する | `#id` は、identifier が一致する要素が無ければ `placeholder` の値とも照合する(入力欄の指定方法が経路によって異なるため) |
| セレクタ内の `\|\|` | 候補の和集合を表す。`tap` は最初に見つかった候補をタップするので、`"#id\|\|ラベル"` は「id を優先し、無ければラベル」という意味になる |

### Link
- [index](../index_ja.md)
