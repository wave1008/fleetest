# スクロール(scrollTo, scrollDown, withScrollDown, scrollFrame, …)

[in English](scroll.md)

コンテンツ基準のスクロールです。要素が見つかるまで探索する・1画面ぶん送る・端まで送る、の3種類があります。

## 関数

| 関数 | 説明 |
|---|---|
| `scrollTo(sel, direction: .down, scrollFrame:, startMarginRatio:, endMarginRatio:, containerInference:, fastSwipe:, settle:, waitSeconds:, maxSwipes: 8)` | 要素が見つかるまでスクロールします(見つかったら成功。タップはしません)。探すのは `direction:` の向きだけです。`waitSeconds:` を書くと、端に着いて中身が動かなくなっても、その秒数の間は端と決めずに待ちます(一覧がまだ出ていない・骨組みのまま・末尾に「再試行」などが遅れて出る形)。秒数は、1度も動いていなければ探し始めから、途中まで動いた後なら端に着いたときから数えます。待つ間は送らずに画面を読み直すだけなので、`maxSwipes:` の本数は使いません(中身が変われば探索を続けます)。省略時は2周動かなければ打ち切ります(ただし `tap` など指で触る操作の `scroll:` の探索は、`waitSeconds:` を書かなくても、中身が1度も動かなかったとき(画面を開いた直後で一覧がまだ読み込み中のとき)だけ `exist` と同じ既定の待ち(5 秒)の間は待ちます。中身が動いた後に端に着いたときは待ちません。下端で続きを読み込む一覧では `waitSeconds:` を書いてください)。`maxSwipes:` はスワイプする回数の上限ですが、1回で送る領域の長さに満たない距離しか動かなかったスワイプは、動いた割合だけ数えます(1回で動く距離が短い経路でも同じ距離まで探せるように。スワイプする回数は最大で `maxSwipes:` の2倍です)。その向きに中身が動いたあとで、端まで送って(または `maxSwipes:` を使い切って)も見つからなかったときだけ、送りが行を飛び越した分を拾うために、ゆっくりした小さなドラッグ(最大 8 本)で少しずつ戻して探し直します。ただし、どのスワイプの後も前の画面の行が2つ以上、一覧の中に丸ごと残っていた(飛ばした行が無い)ときは戻りません。最初から端にいて1度も動かなかったときは、戻らず、反対側を探さずに失敗します。`#` の無いラベルがどの要素とも一致せず、同じ文字の id を持つ要素が画面にあるときは、送らずに「`#…` と書く」よう案内して失敗します。探索を始めた画面が起動したアプリでなく別のアプリのものだったときも戻りません。キーボードが送る領域の下を覆ったまま何も動かなかったとき(横向きで一覧が丸ごとキーボードの下に入った場合も含みます)は、副作用のない手段(`tap` と同じ。Enter は送りません)でキーボードを閉じて、探索を1回だけやり直します。やり直すときは `maxSwipes:` の本数を数え直します。閉じられなかったときは、閉じようとして何を試したかを失敗のメッセージに書きます。スワイプの直前にキーボードを閉じたときは、閉じた後の画面に要素があるかを先に確認し、無ければその画面に合わせてスワイプします。指定した `scrollFrame:` がキーボードの出ている間だけ画面の要素の一覧から消えている場合も、閉じてから探し直します。 |
| `scrollDown(scrollFrame:, startMarginRatio:, endMarginRatio:, repeat: 1, settle:)` / `scrollUp` / `scrollRight` / `scrollLeft` | 1画面ぶんスクロールします(`repeat:` 回繰り返します)。画面が1つも動かなかったときは、成功のまま注記 `scroll-moved-nothing` を付けます(既に端に着いているか、スワイプの始点が一覧の外です。特定の一覧の中でスワイプするなら `scrollFrame:` を渡してください。`scrollFrame:` を渡した送りでは、端に着いている可能性だけを言います)。 |
| `scrollToBottom(scrollFrame:, startMarginRatio:, endMarginRatio:, settle:, maxSwipes: 50)` / `scrollToTop` / `scrollToRightEdge` / `scrollToLeftEdge` | 端まで送ります(画面が変化しなくなり、ステップを始めてから、または最後に中身が動いてから 1 秒の間変わらないままのとき。読み込み中の骨組みや末尾の「読み込み中」の行を端と決めません。それより長く居座る画面では、このステップの前に読み込みの完了を待ってください)。`maxSwipes` は暴走を止める上限で、上限で打ち切るとステップに注記が付きます。 |
| `withScrollDown { … }` / `withScrollUp` / `withScrollRight` / `withScrollLeft` | ブロック内の `tap` / `type` / `clearInput` / `select` / `exist` / `notExist` / `findImage` / `existImage` / `hold` / `setSliderValue` / `setPickerValue` を**すべてスクロール探索**にします(明示の `scroll:` があればそちらが優先。`setSliderValue` / `setPickerValue` は `scroll:` 引数を持たないので、探索するのはブロックの中だけです)。**`notExist` は意味が変わります** —— 探索中に見つかった時点で失敗になります。 |
| `withoutScroll { … }` | 外側の `withScroll*` を打ち消し、ブロック内は現在画面だけで解決します。 |
| `withoutContainerInference { … }` | ブロック内のすべてのコマンドで、コンテナの推測に依存する補正(後述)を止めます。 |
| `withoutFastSwipe { … }` | ブロック内のすべてのコマンドで、スワイプの高速化(後述)を止めます。 |
| `scroll: .noScroll`(`tap` / `type` / `clearInput` / `select` / `exist` / `notExist` / `findImage` / `existImage` / `hold` の引数) | `withScroll*` の中でも、この1コマンドだけスクロールしません(現在画面だけで解決します)。引数を省いた場合は、ブロックの向きに従います。 |

**`settle: false`** を渡すと、このコマンドの操作後の「画面が落ち着くまでの待ち」を省きます(次のステップは動いている最中の画面を見ることがあります)。詳細は [tap](./tap_ja.md) 参照。

**スクロールの指定は、各コマンドの `scroll:` 引数だけで行います。** 向き(`.down` / `.up` / `.right` / `.left`)を渡すと
その方向へスクロールしながら探し、`.noScroll` を渡すと `withScroll*` の中でもスクロールしません。省略した場合は
ブロックの向きに従います(ブロックの外なら現在画面だけ)。`tapWithScrollDown` や `existWithoutScroll` のように
関数名で指定する別名はありません(書くと、コンパイルエラーが `scroll:` を使った書き方を示します)。

`scroll:` を付けた探索(`tap` / `exist` / `select` など)で `maxSwipes:` を省くと、
その方向へのスワイプは最大 8 回です(iOS の inapp-boost モードは進んだ距離で数えるので、その2倍までスワイプします)。リストの端に着いて中身が動かなくなったとき
(2回続けて画面が変わらなかったとき)は、上限の手前で打ち切ります。諦める前に、
その向きに中身が動いていたときだけ、逆向きへ細かい刻みでもう一度探します(1度も動かなかったときは
反対側を探しません)。それでも見つからなければそのコマンドの通常の扱いに
なります(`exist` / `tap` は失敗、`select` は空の要素)。端に着いて打ち切ったときは、
`maxSwipes` を上げても変わらないので、失敗文がそう伝えます。

## 例

```swift
tap("設定", scroll: .down)          // 画面外(スクロールしないと見えない位置)にある項目を探索してからタップ
withScrollDown {
    tap("#row_40")                  // 書かなくても探索される
    exist("#header", scroll: .noScroll)   // 固定ヘッダは現在画面で確認
}
```

## 注意点

- **`scrollFrame:` で指定した領域の中にスワイプできる余地が無い場合は、スワイプを送らずに失敗します**(領域が画面の外にある、
  見えている部分がごく細い、マージンで幅が残らない)。画面全体をスワイプすると、シートが閉じたり別の一覧が
  動いたりするためです。エラーは `scrollFrame "…" … has no room to swipe in` で始まります。先に領域を見える位置へ出す
  (領域の入ったシートを広げる、まわりをスクロールする)か、マージンを小さくしてください。`scrollFrame:` を外すのは、
  画面全体をスワイプしてよいときだけにします。
  ソフトキーボードが領域を隠しているときは、キーボードを閉じてから領域の中をスワイプします。
  iOS の xcuitest モードの Flutter アプリでは、領域が短く、指の移動が 18pt 以下になるときも、スワイプできる余地が無いものとして失敗します(Flutter がタップとして扱うためです)。
  `scrollDown` や `scrollToTop` などでスクロールしている間に領域が半分未満に縮むと(シートが折りたたまれたときなど)、ステップは成功し、注記が付きます。一覧ではなくシートが動いた可能性があるので、一覧の位置を確認してください。
- **iOS の inapp-boost モードの送りは慣性を持たないので、1回の送りで進む距離が xcuitest モード(MCP の確認も同じ)より短くなります**(SwiftUI・UIKit・React Native では約半分)。`scrollTo` と `tap(..., scroll:)` の探索は `maxSwipes` をスワイプした回数ではなく進んだ距離で数える(書いた回数の2倍までスワイプする)ので、作成時に届いた探索は本番でも届きます。`scrollDown()` / `scrollUp()` は1回ぶんしか送らないので、その後に見えている前提で `scroll:` の無い `tap` や `exist` を書くと、モードで結果が分かれます。行き先は `scrollTo` か `tap(..., scroll:)` で書きます。キーボードが出ていると一覧が縮んで1回の距離が短くなるので、先に `hideKeyboard()` で閉じます。
- **`scrollToBottom()` の後に非同期で末尾へ足される行は対象外です。** 端は画面が動かなくなった時点で決まるので、その後に足された行(読み込み失敗の行・再試行ボタン等)は窓の下に残ることがあります。そのような要素は、`scrollToBottom()` の後に見えている前提にせず、`exist(..., scroll: .down)` や `tap(..., waitSeconds: 5, scroll: .down)` で探します(`tap` は `waitSeconds:` を書かないと、送って端に着いた時点で待たずに失敗します。`exist` は既定の待ちの間は端で待ちます)。
- **Android で、`scrollFrame:` に横にしか動かないとアプリが申告する領域(横のカルーセル)を渡して縦に送る・探す(`scrollToTop` 等の端までの送りも)と、1本もスワイプせずに失敗します**(縦の領域も同じく横には送りません)。そのまま縦にスワイプすると指が項目の上から出ず、項目のタップになって選択の状態が残るためです(失敗文は「the scrollFrame … reports it scrolls only horizontally」)。その領域の軸で送る(`scroll: .left / .right`)か、縦に動く領域を `scrollFrame:` で指定します。中に縦に動く一覧を含む領域・向きを申告しない領域(iOS)は従来どおりスワイプします。
- **Android で、縦の一覧の上から枠なしで横にスワイプすると、行を押したことになる場合があります。** `scrollRight()` / `scrollToRightEdge()` / `tap(..., scroll: .right)` など横のスワイプは、既定では画面の中ほどから始まります。そこが縦の一覧の行だと、指が行の中で離れたときにその行のタップになることがあります(人が同じようにスワイプしても起きます)。そのステップには「a horizontal swipe there can be taken as a tap」の注記が付きます。横に送る領域は `scrollFrame:` で指定します。
- **Android のジェスチャーナビの端末で、画面の最下端の帯(ホーム・アプリ切替の操作を受ける帯)にかかった `scrollFrame:` は、帯より上に見えている部分でスワイプします。** 帯の中から始めたスワイプは OS に取られ、アプリが背面へ回るためです(注記 `the swipe was moved above the Android bottom gesture band`)。枠の全体が帯の中にあるときはスワイプせずに失敗します(「the swipe for the scroll lies inside the Android bottom gesture band」)。先に画面を送って、枠を帯より上へ出します。`flick*(scrollFrame:)` も同じです。
- **Android で、縦のスワイプの始点がピッカーのホイール(日付・時刻ピッカーや `NumberPicker`)の上に来るときは、同じ高さでホイールの無い所へ横にずらしてスワイプします。** ホイールの上から始めたスワイプはホイールが受け取り、画面は動かずにピッカーの値だけが変わるためです(注記 `swipe-start-moved-off-picker`)。同じ高さに指の幅ほどの空きが無いとき(ホイールが横いっぱいに並んでいるとき)は、ずらさずにそのままスワイプし、注記 `swipe-started-on-picker` を付けます(ピッカーの値が変わっていることがあります)。`scrollFrame:` にホイールそのものを渡したときはずらしません。`scrollTo`・`tap(..., scroll:)` の探索、`scrollToTop` などの端までの送り、`swipe`・`flick*` も同じです。
- **アプリのダイアログやシートが前面に出ていても、素のスクロール・スワイプ・フリックはそのまま送られ、ダイアログやシートを閉じてしまうことがあります。** 送る前に前面にあったダイアログ・メニュー・アクションシートが送った後に消えていれば、ステップは成功のまま注記 `modal-gone-after-scroll` が付きます。ダイアログの外側やシートの暗い背景の上をスワイプすると閉じるため、その後の操作は裏の画面に対して行われます。ダイアログが自然に閉じた場合とは区別できません。ダイアログの中の一覧をスクロールしたいときは `scrollFrame:` を指定してください。この注記が付くのは、ダイアログを画面の情報から読み取れる構成だけです(inapp-boost モードのダイアログとシート、Android のダイアログ、xcuitest モードの SwiftUI のアクションシートとアラート)。xcuitest モードの Compose のダイアログは検知できません。なお `scrollTo` と `tap(..., scroll:)` は、inapp-boost モードではこうしたダイアログの下で探索を始めずに失敗します。
- **戻したときだけ現れる要素(下へスクロールすると隠れ、上へ戻すと出るバーの中のボタン等)は、反対の向きの探索では見つかりません。** 探索が少しずつ戻して探し直すのは、スワイプが行を飛ばしたか対象を通り過ぎたときだけです。どのスワイプの後も前の画面の行が2つ以上、一覧の中に丸ごと残っていたときは、戻らずに失敗します(失敗のメッセージに `it did not sweep back the opposite way` と出ます)。そのような要素は、出てくる向きで探します(例: `tap("#bar_button", scroll: .up)`)。
- **`withScroll*` の入れ子は使えません。内側のブロックだけが効きます。** `withScrollDown(scrollFrame: "#list") { withScrollRight(scrollFrame: "#shelf") { tap(...) } }` では `#shelf` だけが使われ、外側のブロックが `#list` をスクロールして `#shelf` を画面に出すことはありません。`#shelf` が画面の外にあると、ステップは「scrollFrame … matched nothing」で失敗します(失敗文に直し方が出ます)。先に `scrollTo("#shelf", scrollFrame: "#list")` で内側の領域を画面に出してから、`withScroll*` を1つだけ使います。

## スクロールさせたい領域: `scrollFrame:`

`scrollFrame:` が空・構文の誤り・代替(`||` や `(a|b)`)を含むときは、スクロールする前に失敗します(領域は1つのコンテナです)。

`scrollFrame:` を書かず、セレクタのスコープ(`#shelf >> #item`)が送る向きに動く一覧のときは、その一覧の中で送ります。そのことは注記で伝えます。

`scrollFrame:` に一覧の行(それ自身はスクロールしない要素)を渡し、その行をスクロールする一覧が収めているときは、その一覧の中で送ります(行は中身と一緒に動くためです)。そうしたことは注記で伝えます。

`scrollFrame:` の枠の一部を、一覧の外の手前の層(ボトムシート・ミニプレーヤー等)が上端か下端から覆っているときは、覆われていない部分でスワイプします(手前の層の上から始めると、層のほうが指を受けて一覧が動かないためです)。手前かどうかが画面のツリーから分かる iOS の inapp-boost モードの UIKit・React Native と、Android の View・React Native(Compose・Flutter 以外)だけで効きます。

iOS の inapp-boost モードで `scrollFrame:` に一致する要素が見つからないときは、失敗にする前に XCUITest のツリーを1回確認し、そこで見つかって押せる位置にあるコンテナなら、その枠の中で送ります(注記 `scroll-frame-resolved-via-xcuitest-tree`)。MCP で見た要素の型がモードで違う(`TabView(.page)` は MCP では `collectionView`、inapp-boost モードでは `other`)ときに、型で絞った `scrollFrame:` が本番だけ一致しないのを避けるためです。

`scrollFrame:`(および `startMarginRatio:` / `endMarginRatio:`)は `scroll*` / `scrollToBottom`
等 / `scrollTo` の引数で、`withScroll*` は `scrollFrame:` のみ取ります。実際にスクロールさせたい
領域をセレクタ式で指定するもので、画面に複数のスクロール可能領域がある(固定ヘッダ+
スクロールするリスト、等)ときに必要です。引数はこの順に書きます(Swift は順序を入れ替えられません):

```swift
scrollTo("#row_40", scrollFrame: "#list_rows")
```

- **省略時は画面中央基準の全画面スクロール**になり、マージン指定も無視されます。
- `withScrollDown(scrollFrame: "#list") { }` に渡すと、ブロック内のすべての探索がその領域を
  引き継ぎます。
- **指定が複数の要素に当たるときは先頭を使います。** ただし先頭がスクロールせず(`scroll` 印が無く、
  重なる場所にも印のある要素が無い)、ほかの一致に `scroll` 印があるときは、その一致を使います
  (ページの点のインジケータと一覧が同じ id を持つ形)。どれを使ったかは注記で分かります。別の一致を使うには `[n]` を付けます。
- **領域は解決できたが中の何も動かない場合**、スワイプ自体は送られますがステップに注記が
  付きます(`the specified scrollFrame is not scrollable (the swipe lands there but nothing moves)`)。
- **半分開いたボトムシート**(指定したコンテナが画面下端に接し、上端が画面の上 1/4 より下)の中で、下へ送る
  探索が1度も動かずに止まったら、そのコンテナの中で1回だけ速くスワイプしてシートを広げてから探し直します
  (注記 `the sheet was expanded by a drag inside the scrollFrame first`)。
- **領域が画面に1件も無い場合は、スワイプを1本も送らずに失敗します** —— これは `scrollTo`
  の探索だけでなく `scroll*` / `scrollTo*Edge` 系 / `flick*` / `withScroll*` 配下の探索すべてに
  当てはまります。`scroll:` を付けた `select` も同じで、探索していないので空要素を返さずに失敗します。

## レポートに出る注記

失敗ではなく観測です:

| 注記 | 意味 | 気にするべきか |
|---|---|---|
| `stopped at the limit of N (may not have reached the edge yet)` | `maxSwipes` で打ち切った = 端に着いたとは限らない | **する**。`maxSwipes` を増やすか、そもそも端に着けない画面かを疑う |
| `the screen did not settle (poll limit)` | スワイプ後に画面の動きが止まらなかった(慣性が長い等)。操作自体は送られている | 通常は不要。同じ箇所で毎回出るなら、静止前の座標でタップして flake る余地があるので調べる価値がある |
| `fell back to XCUITest` | in-app ブリッジで実行できず XCUITest で行った | 通常は不要。多発するなら実行プロファイルの `iosMode`を見直す |

## 端送りの速さ

`scrollToBottom` 等は「1回送る → 画面の動きが止まったか見る」の繰り返しです。Android と、iOS の xcuitest モード・
Compose / Flutter では1回の送りが約1ページぶんなので、長い画面では `maxSwipes` を上げてください
(既定の `maxSwipes: 50` では届かない文書もあります)。iOS の in-app ブリッジの UIKit / SwiftUI・WebView と Android の WebView・Chrome(Chrome は `scrollFrame:` を指定しないとき)は
端へ一度に寄せるので、文書の長さに依存しません。`flick*` を並べて速くしようとするのは代用になりません ——
flick は端に着いたかどうかを判定しないため([flick](./flick_ja.md) 参照)。

## 端から少しだけ出た要素

探索で見つかった要素が、送っている向きの端から少しだけ出ていて、指で押せる大きさ(44pt / dp)ほども見えていないときは、
コンテナの半分の距離だけゆっくり送ってから押します(1回だけ)。細い部分を押すと、画面の端の操作(Android の戻る・ホームの
ジェスチャ)に取られたり、別の物に当たったりするためです。
iOS の既定のモード(inapp-boost)の Compose Multiplatform / Flutter では1回の送りが1ページ固定なので、この送り直しは入りません。

## コンテナの推測に依存する補正

`tap`/`scrollTo` などの座標解決は、見切れ判定・取得し直し・救済ドラッグ・見えている部分を実行する
座標補正・壊れた座標の候補除外といった「コンテナの推測」に依存する補正を行います。既定で有効
ですが、想定外の画面構成(独自のスクロールコンテナ実装など)で補正が裏目に出るときだけ切れます。
4つの単位のどこで切るかを選べます:

| 単位 | 方法 |
|---|---|
| run 全体 | 環境変数 `FT_CONTAINER_INFERENCE=off`(問題を切り分けるときだけ。下の3つより優先し全部無効にします) |
| 1コマンド | `tap(sel, containerInference: false)` / `scrollTo(sel, containerInference: false)` |
| ブロック | `withoutContainerInference { … }`(`tap`/`exist`/`select` など全コマンドに効きます) |
| 実行プロファイル全体 | 実行プロファイルの `containerInference: false` |

環境変数を除けば、優先順位は 明示引数 > ブロックの文脈 > 実行プロファイルの既定 です。

## スワイプの高速化

スクロール探索では、慣性を残さないように指をゆっくり離すドラッグを使います。このドラッグは既定で UI フレームワークごとに短くなり、
1回あたり約 0.4〜0.6 秒速くなります。UIKit のアプリと、フレームワークを判別できないアプリは、従来のゆっくりしたドラッグのままです。

| 単位 | 方法 |
|---|---|
| 実行プロファイル全体 | 実行プロファイルの `fastSwipe`(既定 `true`。VSCode 拡張では「スワイプを高速化する」)。`false` のときは常に無効で、下の2つで有効に戻すことはできません |
| 1コマンド | `tap(sel, fastSwipe: false)` / `scrollTo(sel, fastSwipe: false)` |
| ブロック | `withoutFastSwipe { … }` |

プロファイルが `true` のときは、コマンドやブロックで切ることだけができます。`containerInference` と違い、コマンド側の `true` でプロファイルの `false` を上書きすることはできません。

### Link
- [index](../../index_ja.md)
