# ifCanSelect, ios, android

[in English](branch.md)

セレクタに一致する要素が見つかったときだけ、または特定の OS のときだけブロックを実行します。

## 関数

| 関数 | 説明 |
|---|---|
| `ifCanSelect(sel, waitSeconds: 0) { }.ifElse { }` | セレクタに一致する要素が見つかったらブロックを実行します。**既定では、待たずに1回だけ判定します**(待つときは `waitSeconds:` を指定します)。`.ifElse { }` は省略でき、書いた場合は要素が見つからなかったときに実行されます。 |
| `ios { }` | 実行中の platform が iOS のときだけブロックを実行します。 |
| `android { }` | 実行中の platform が Android のときだけブロックを実行します。 |

## 例

```swift
tap("#request_location")
ifCanSelect("Appの使用中は許可", waitSeconds: 3) {
    tap("Appの使用中は許可")     // 出なければ何もしない(同意済みの2回目以降)
}.ifElse {
    // 任意: 解決できなかったときに実行される
}

expectation {
    ios { notExist("#ios_only_banner") }
    android { notExist("#android_only_banner") }
}
```

## 注意点

- **`ifCanSelect` は、既定では待たずに1回だけ判定します。** `waitSeconds:`(小数可)を渡すと、その秒数まで
  ポーリングし、それでも見つからなければ「無い」と判定します。
- 出るかどうか決まっていないダイアログやバナーを閉じるときや、その場限りの分岐に使います。他のコマンドには、
  「出るかどうか決まっていない」ことを表す引数はありません。この用途では常に `ifCanSelect` を使います。
- **`ifCanSelect` はスクロールして探しません。** `scroll:` 引数は無く、
  `withScrollDown { }` などの `withScroll*` ブロックの中でも、今の画面だけを調べます。
  要素が画面の外にあるときは、見つからなかったものとして扱われ、ブロックは実行されません。
- **条件判定でも、宣言済みの割り込みを先に閉じます。** 対象の要素が
  [`irregularHandler`](./irregular_handler_ja.md) で宣言した割り込みに覆われている場合、`ifCanSelect` は
  割り込みを閉じてから判定します。閉じずに判定すると、覆われた要素が「無い」と判定され、
  失敗にならないまま、誤った側の分岐に進んでしまうためです。
- **画面のツリーが空のときは失敗し、手前にシートなどがあるときは注記が付きます。** ツリーに要素が1つも無い
  とき(Android の全画面のキーボードがウィンドウ全体を隠した場合を含みます)、`ifCanSelect` と `select` は
  「無い」とは判定せず、`notExist` と同じく「判定できない」という理由で失敗します。対象がシート・メニュー・
  ダイアログの裏にあるときは「無い」と判定し、ステップに注記 `absence-behind-modal` を付けます。
  Android で、シナリオが別のアプリへ切り替えていないのにアプリが前面から外れていたときも、「無い」と判定し、
  注記 `absence-checked-on-another-app` を付けます。
- 値や画面の状態で分岐する方法は2つあります。既に読んだ値で分岐するときは通常の Swift の `if` を、
  画面に出ているかどうかで分岐するときは `ifCanSelect` を使います。
- `ios { }` / `android { }` は、両 OS で共有するシナリオの中に、片方の OS だけに当てはまる
  小さな違いがあるときに使います(共有の `expectation { }` の中で、OS 固有のバナーだけを確認するときなど)。

### Link
- [index](../../index_ja.md)
