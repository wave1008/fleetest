# 取得した要素の値を読む(.text, .value, .id, lastElement)

[in English](reading_values.md)

取得した要素のラベル・値・identifier を、検証に使うだけでなく、変数などに読み取る方法です。

## プロパティ

| プロパティ | 説明 |
|---|---|
| `.text` | 取得した要素の表示テキスト(ラベル)。`String?` |
| `.value` | 取得した要素の値。`String?` |
| `.id` | 取得した要素の identifier。`String?` |
| `.isEmpty` / `.isNotEmpty` | 要素を取得できていないか / 取得できているか |
| `lastElement` | 直前に取得した要素(下の「直前に取得した要素」の節を参照) |

## 例

```swift
orderNumber = exist("#order_id").text   // 表示テキストを読む
let e = select("#total")
if e.isNotEmpty { total = e.text }      // 取得できたかは .isNotEmpty で見る
```

## 取得した要素の値を読む(`.text` / `.value` / `.id`)

`exist`(や `select`)の戻り値からは値そのものも取り出せます。注文番号を控えて後の画面で照合する、
画面に出ている合計を計算に使うなど、期待値をあらかじめシナリオに書けないときに使います。

```swift
var 注文番号: String?

scene(2, "注文を確定して注文番号を控える") {
    action { tap("#btn_order") }
    .expectation {
        select("#order_id").textStartsWith("注文番号:")   // 先に値を確定させてから読む
        注文番号 = exist("#order_id").text
    }
}
scene(3, "確認画面にも同じ注文番号が出る") {
    action { tap("#tab_orders") }
    .expectation { select("#confirm_order_id").textIs(注文番号 ?? "") }
}
```

- `.text` は要素の表示テキスト(ラベル)、`.value` は値、`.id` は identifier です。
- 値は **`exist` が要素を見つけた時点のもの**です。`.text` を読んでも画面を取得し直さないので、
  デバイスとの追加の通信も、ステップの記録も発生しません。最新の値が必要なら、もう一度 `exist` を呼びます。
- **更新途中の画面から、すぐに値を読まないでください。** 値が更新される前から要素自体は存在するので、`exist` はすぐに
  成功し、古い値を取得してしまいます。上の例のように、`textIs` / `textStartsWith` などで目的の値になったことを確認してから
  読んでください。
- **要素を取得できなかったとき・失敗後にスキップされたとき・dry-run では `nil`** になります
  (取得できなかったのに値が読めてしまうことを防ぐためです)。
- **取得できたかどうかは `.isEmpty` / `.isNotEmpty` で確認してください。`.text == nil` では代用できません。**
  ラベルの無い要素(アイコンだけのボタンなど)を取得したときも `.text` は `nil` になるため、
  `.text == nil` で判定すると「取得できていない」と誤って判定してしまいます。

```swift
let e = select("#total")
if e.isNotEmpty { 合計 = e.text }   // 無い・見えていなければ空要素なので読まない
```

- 検証ステップをレポートに残したくないときは、`exist` の代わりに `select` を使ってください。
  `select` は要素を取得するだけなので、検証ステップとしては記録されません(`select("#total").text`)。

## 2回読んで比べる(値が増えた・止まったことの確認)

カウンタやティッカーのように期待値を書けない値は、間を置いて2回読み、数字を比べて確認します。
文字列から数字だけを取り出して `Int` にし、`thisIsGreaterThan` / `thisIs` で比べます。

```swift
scene(1, "動いている間は増える") {
    action { tap("#btn_ticker_toggle") }
    .expectation {
        let before = Int((select("#txt_ticker").text ?? "").filter { $0.isASCII && $0.isNumber }) ?? -1
        wait(1.0)
        let after = Int((select("#txt_ticker").text ?? "").filter { $0.isASCII && $0.isNumber }) ?? -1
        after.thisIsGreaterThan(Double(before))   // "ticker=19" → "ticker=32" なら緑
    }
}
scene(2, "止めると増えない") {
    action {
        tap("#btn_ticker_toggle")
        wait(0.5)                                  // 止めた直後に1つ進むことがあるので、少し置いてから読む
    }.expectation {
        let before = Int((select("#txt_ticker").text ?? "").filter { $0.isASCII && $0.isNumber }) ?? -1
        before.thisIsGreaterThanOrEqual(0)            // 読めたことを先に確認する(読めないと両方 -1 で下が通る)
        wait(1.0)
        let after = Int((select("#txt_ticker").text ?? "").filter { $0.isASCII && $0.isNumber }) ?? -1
        after.thisIs(before)
    }
}
```

- `select` は検証のステップとして記録されないので、値を読むだけのときに使えます。読んだ値は `select` を実行した時点のものです。
- 取り出すのは ASCII の数字だけです(`1,200` は `1200` になります。小数点・マイナス記号は取り除かれます)。
  読めなかったときは `-1` になります。このとき `thisIsGreaterThan` は失敗しますが、`thisIs` は2回とも `-1` なら成功してしまいます。
  値が変わらないことを検証するときは、先に `before.thisIsGreaterThanOrEqual(0)` で値を読めたことを確認してください。
- 間隔(`wait`)は、その値が確実に変わる長さにします。負荷の高い端末では値の進みが遅くなるので、
  何回増えたかまでは検証しないでください。

## 直前に取得した要素(`lastElement`)

戻り値を変数に入れていなくても、直前に取得した要素は `lastElement` で参照できます。

```swift
select("#total")
lastElement.text.thisContains("1,200")     // 変数に受けなくても読める
tap("#order_btn")
lastElement.idIs("order_btn")              // 操作コマンドも取得した要素を差し替える
```

- **`lastElement` を更新するのは、要素を1つに特定するコマンド**(`select` / `exist` / `tap` / `type` /
  `waitForDisplay` / text・value・id・state の検証など)です。`notExist` と `countIs` は
  **更新しません**(要素を1つに特定しないため)。セレクタを渡さないコマンド(`swipe` /
  `launchApp` など)も更新しません。
- `.text` / `.value` / `.id` は `exist` の戻り値と同じく**取得した時点の値に固定されます**。
  取得してから読むまでの間にスクロールやタップをすると、古い値を読むことになります。値は取得した直後に読んでください。
  離れた場所で使うなら、要素を変数に入れておいてください(`let e = select(…)`)。
- **要素を取得できなかったときは、`lastElement` を空要素で上書きします。** 前の要素が残っていると、別の要素の値を、
  いま取得したものとして読んでしまうためです。**次の scene に進むと空になります。**
  要素を一度も取得していない状態で読むと、空要素が返り、警告が出ます。

## チェーンした検証の最初の判定(取得した値を先に使う)

チェーンした検証(`exist(…).textIs(…)`・`lastElement.textIs(…)`・暗黙形の `textIs(…)`)は、
**まず取得した時点の値で判定**します。条件を満たしていれば、ステップは記録しますが、デバイスの画面は取得しません
(説明に `(from the grabbed value)` が付きます)。満たしていなければ、`waitSeconds` まで
ポーリングします。

ただし、テキストの可視性検証を行う run(`fmTextVisibilityCheck` か `ocrTextVisibilityCheck` が `true`。既定)では、可視性も確認する肯定形の検証(`textIs` / `valueIs` など。`visibility: .any` を指定したものを除く)は、取得した値だけでは判定せず、必ずデバイスの画面を確認します。`checkIsON` / `checkIsOFF` / `imageIs` も、常にデバイスの画面を確認します。

```swift
let 合計 = exist("#total")
合計.textIs("1,200")              // 取得した値が "1,200" なら往復 0 回(可視性検証を切った run・否定形の場合)
tap("#reload_btn")
合計.textIs("1,500")              // 取得した値は古い → 取り直して "1,500" になるまで待つ
```

取得してから検証するまでの間が空くほど、古い値がたまたま期待値と一致し、最新の値を待たずに成功してしまう
可能性が高くなります。とくに、要素を取得した場所から離れたところで `lastElement` を使うときは注意してください。

### Link
- [index](../../index_ja.md)
