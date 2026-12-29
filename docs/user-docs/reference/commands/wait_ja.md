# wait, waitForDisplay, waitForClose, waitForSettle

[in English](wait.md)

一定時間待つコマンドと、要素の出現・消滅や画面の静止を明示的に待つコマンドです。

## 関数

| 関数 | 説明 |
|---|---|
| `wait(秒)` | 指定した秒数だけ待ちます。小数も指定できます。 |
| `waitForDisplay(sel, waitSeconds: 15)` | 要素が表示されるまで待ちます(**スクロールしません**)。戻り値は `FTElement` で、`exist` と同様にチェーンできます。見つからなければシナリオを失敗させます。 |
| `waitForClose(sel, waitSeconds: 15)` | 要素が消えるまで待ちます(**スクロールしません**)。`sel` は省略できません(直前のセレクタを使い回す省略形はありません)。 |
| `waitForSettle(sel?, quietSeconds:, throwsException: true, waitSeconds: 15)` | 画面(`sel` を渡せばその要素の枠)のピクセルが `quietSeconds` のあいだ1つも変わらなくなるまで待ち、続けてアクセシビリティツリーが追いつくまで待ってから `true` を返します。戻り値は `Bool` です(`@discardableResult`。`if` の条件に使えます)。詳細は下の「waitForSettle」の節を参照してください。 |

## 例

```swift
tap("#submit")
waitForDisplay("#confirmation_toast", waitSeconds: 10)
waitForClose("#loading_spinner", waitSeconds: 15)
wait(0.5)     // セレクタで待てない整定のときだけ(アニメ中の座標ずれ等)

flickCenterToBottom()
waitForSettle()                    // スクロールの慣性が完全に止まるのを待つ
findImage("[Camera Icon]").tap()   // 静止した画面から画像を読む
```

## 注意点

- **要素が出るのを待つ処理は、各コマンドに組み込まれています。** 操作のコマンドは要素が見つかるまで探し直し(`waitSeconds:` を省略すると約 0.7 秒)、検証のコマンドはタイムアウトまで
  ポーリングして判定し直すので、`exist()` の前に `wait()` を書く必要はありません。待ち時間が足りないときは、
  `wait()` を追加するのではなく、コマンドの `waitSeconds:`(小数可)を長くしてください。
- **`wait()` は、画面が落ち着くのをセレクタでは待てないときの最後の手段です**(アニメーション中に座標がずれるときなど)。
  `waitForDisplay` / `waitForClose` の代わりにはなりません。
  画面の動きが止まるのを待ちたいときは、`wait()` ではなく `waitForSettle` を使ってください。
- **`waitForDisplay` は、`exist` と同じく、要素が見えているかどうかも判定します**(表示されるのを待つという、
  コマンド名の意味に合わせています)。ただし、`exist` の `visibility: .any` のように可視性の判定を外す引数はありません。可視性を
  判定せずに待ちたい場合は、`exist(sel, visibility: .any, waitSeconds: 15)` を使って
  ください。
- `waitForDisplay` / `waitForClose` はどちらもスクロールして探しません。要素が画面の外にある可能性が
  あるときは、先にスクロールするか `scrollTo` を使ってください。
- **iOS では、`waitForSettle` でホーム画面やアプリスイッチャーの静止は待てません。** テスト対象のアプリが前面に無いため、失敗します。
- **画面が2枚以上ある iOS の端末(iPhone Duo)では、ピクセルを比べません。** アクセシビリティツリーが `quietSeconds` のあいだ
  変わらなければ「止まった」とみなすので、**ツリーに現れない動き(アニメーション・地図・動画など)は検出できません**。

## waitForSettle

```swift
@discardableResult
waitForSettle(_ selector: String? = nil, quietSeconds: Double? = nil,
              throwsException: Bool = true, waitSeconds: Double? = nil) -> Bool
```

画面の動きが止まるまで待ちます。**待つのは、このコマンドを書いたときだけです。** 通常の操作(`tap`・`swipe`・`scroll*` など)は
ピクセルの静止を待ちません。次のように、画面の画像を使うステップなどの直前に書いてください。

- 画像の判定(`findImage` / `existImage` / `imageIs`)や、OCR を使うテキストの可視性検証の前
- ピクセル単位の位置に依存する操作の前
- レポート用のスクリーンショットの前
- **Compose Multiplatform・Flutter の iOS アプリで、自分でスクロールした(`scrollDown()`・`flick*` など)直後に要素をタップするとき**
  — 慣性が残っている間のタッチは、スクロールコンテナが慣性を止めるために使ってしまい、タップとして要素に届きません。
  要素を探しながらスクロールする操作(`tap(…, scroll:)`・`scrollTo`)では、ツールが自動で対処するので不要です

特に、スクロールやフリックの直後で、慣性によって内容がまだ動いているときに役立ちます。

`waitForSettle` はアプリの画面を読み取るステップなので、対象アプリが前面に無い間は、`exist` などと同じ理由で失敗します。iOS では、`home()`・
`tapAppIcon()`・`openURL()`・`back()` の後で対象アプリが前面に無いときは、`waitSeconds`(省略時 15 秒)まで前面に戻るのを待ってから
失敗します。アプリスイッチャーが開いている間は、すぐに失敗します。Android では、シナリオが止めていないのにアプリのプロセスが
無くなったときに、すぐに失敗します。Android の `home()` の後は、ホーム画面の静止を待てます。
`openURL()` の後にシステムアラートが出ている間は、`selector` を渡さない `waitForSettle()` は成功します。

### 何を待つか

次の2つの段階を、`waitSeconds` を上限として順に待ちます。

1. **画像** — 比べる範囲のピクセルが、`quietSeconds` のあいだ1つも変わらないこと。画面が2枚以上ある iOS の端末ではピクセルを比べません([注意点](#注意点)を参照してください)。
2. **ツリー** — 描画が止まった後、アクセシビリティツリーが追いつくこと。範囲に入る要素だけを比べ、ツリーのスナップショットが
   2回連続で同じなら、追いついたとみなします。ツリーの更新は描画より遅れることがあり、待たないと、次のステップが古いツリーから要素を探してしまうためです。

両方が上限の時間内に終わると `true` を返します。

待っている間に `selector` の要素が動いたり、大きさが変わったりした場合(桁が増えて文字が長くなるなど)は、新しい枠で確認し直します。
このとき、残り時間が `quietSeconds` より短ければ、時間切れと同じ扱いになります(`throwsException` に従います)。

### 引数

| 引数 | 意味 |
|---|---|
| `selector` | 省略すると、画面全体を比べます。渡すと、その要素の枠が比べる範囲になります。動き続けるもの(スピナーや、光が流れるように動くスケルトン表示など)を範囲から外したいときは、それを含まない要素を渡します。要素が見つからなければ、ステップは**必ず失敗**します(`throwsException` を参照)。 |
| `quietSeconds` | 画面がこの時間のあいだ変わらなければ「止まった」とみなす**基準**です。範囲は 0.1〜5 秒です。省略時の既定は、アプリの UI フレームワークで決まります。iOS の Compose Multiplatform(とフレームワークを判定できないとき)は **0.8 秒**、iOS のそれ以外のフレームワークと Android は **0.5 秒**です。これは、慣性が止まる直前の描画の間隔を測り、その最大値(Compose Multiplatform で 1px ずつ動くとき 650ms・SwiftUI 368ms・Android の負荷時 385ms)に約 2 割の余裕を加えた値です。 |
| `waitSeconds` | 待ち全体(`selector` の要素を探す時間 + 画像 + ツリー)の**上限**です。要素が見つからないときは、この時間まで探してから失敗します。省略時は 15 秒です(`waitForDisplay` / `waitForClose` / `appIs` と同じ)。範囲は 0〜60 秒です。 |
| `throwsException` | 既定は `true`。`waitSeconds` までに画面(またはツリー)が止まらなかったとき、`true` ならステップが失敗してシナリオを中断します。`false` ならステップは成功扱いで、注記 `settle-not-reached` を残し、戻り値として `false` を返します。 |

### 注意点

- **比べる範囲は、各辺を 10% ずつ除いた内側です。** スクロールバーやインジケータのフェード、ステータスバー、
  ホームインジケータは、画面の内容の動きが止まった後も変わり続けるためです。画面全体を比べるときも、要素の枠を比べるときも同じです。
  ただし、`selector` に文字だけの要素を渡したときは、枠全体を比べます。
- **`throwsException: false` で成功扱いになるのは、時間切れのときだけです。** `selector` の要素が見つからないときは、どちらの値でも
  必ず失敗します。fleetest には、存在しない要素を成功扱いにする引数はありません。唯一の例外として文書に明記しているのがこの引数で、
  成功扱いにできるのは、このコマンドの時間切れに限られます。
- **失敗メッセージには、起きた事実だけが表示されます。** 画像の段階では `the screen kept changing for N s (last change at x, y, w×h)`、
  ツリーの段階では `the screen was still but the accessibility tree kept changing for N s (changing: …)` と表示されます(ピクセルを比べない端末では、先頭の `the screen was still but` がありません)。要素が動き、確認し直す時間が残っていないときは `the element moved or resized while it was being watched, …` と表示されます。要素を探すのに
  上限の大半を使い、残り時間が `quietSeconds` より短かったときは、`only N s of waitSeconds was left after finding the element, …`
  と表示されます(止まったことを確認する時間が残っていなかったという意味です)。動き続けるものが
  原因で失敗するときは、それを含まない `selector` を渡すか、`quietSeconds` / `waitSeconds` を調整してください。
- **判定はブリッジの中で完結し、画像がホストへ送られることはありません。**
  - iOS は、既定の inapp-boost モードでもピクセルの撮影は常に XCUITest ランナーで行います。in-app ブリッジで撮影できるのは
    アプリ自身の描画だけで、キーボード・システムアラート・他のプロセスの画面は写りません。また、アプリの中で撮影し続けると、メイン
    スレッドを占有してしまいます。ツリーの段階の確認には、次のステップで要素を探すドライバを使います(inapp-boost モードなら in-app のツリー)。
  - Android は、instrumentation の中で動くブリッジが撮影します。
- MCP の `ft_batch` でも、`waitForSettle` を同じ引数で使えます。

### Link
- [index](../../index_ja.md)
