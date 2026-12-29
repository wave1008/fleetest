# repeatWhileCanSelect, doUntilTrue

[in English](repeat.md)

セレクタに一致する要素が見つかる間、または任意の条件が満たされるまで、ブロックを繰り返します。

## 関数

| 関数 | 説明 |
|---|---|
| `repeatWhileCanSelect(sel, maxLoopCount: 10, waitSeconds: 0, title:) { }` | セレクタに一致する要素が見つかる間、ブロックを繰り返します。何枚あるか分からないカードをすべて閉じるなど、件数が決まっていない一括操作に使います。上限の `maxLoopCount` に達しても失敗にはなりませんが、記録には残ります。 |
| `doUntilTrue("説明", waitSeconds: 10, intervalSeconds: 0.5, maxLoopCount: 100) { 条件 }` | ブロックが true を返すまで繰り返します。ブロックの中で `scrollDown()` や `select(...)` などのコマンドを呼べます。ブロックの中で throw すると、リトライせずすぐに失敗します。 |

## 例

```swift
repeatWhileCanSelect("#dismiss_card", maxLoopCount: 10) {
    tap("#dismiss_card")
}

doUntilTrue("バックグラウンドジョブの完了", waitSeconds: 10, intervalSeconds: 0.5) {
    select("#job_status", waitSeconds: 0).text == "done"
}

doUntilTrue("「設定」が見えるまで下へ送る") {
    scrollDown()
    return select("設定", waitSeconds: 0).isNotEmpty
}
tap("設定")
```

## 注意点

- `repeatWhileCanSelect` の `maxLoopCount:` は、無限に繰り返すのを防ぐための上限です。ちょうどその回数だけ繰り返した
  ことを検証するものではありません。
- 要素が出るのを、または消えるのを待つだけなら、`doUntilTrue` ではなく `waitForDisplay` / `waitForClose`、
  またはコマンドの `waitSeconds:` を使ってください(これらはコマンド自体がポーリングし、記録も1ステップで済みます)。
- 繰り返しの1回ごとに `"<説明> #n"` のまとまりとして記録され、最後に結果が1ステップ残ります。ブロックの中のコマンドが
  失敗すると、そこでシナリオが止まります。
- `doUntilTrue` の繰り返しを打ち切る上限は、`waitSeconds:` と `maxLoopCount:` だけです(コマンド1つあたりの上限 120 秒は適用されません)。ブロックの中の操作の前に、ステップの減速によって待った時間は、`waitSeconds:` の経過時間に含めません。
- 条件を判定する `select` には `waitSeconds: 0` を書いてください。書かないと、要素が無い間は1回ごとに既定の待ち時間
  (約 5 秒)がかかり、`doUntilTrue` の既定の 10 秒では2回ほどしか繰り返せずに失敗します。
- 条件ブロックの中で `throw` すると、リトライせずにそのステップがすぐに失敗します。一時的な読み取り
  エラーのときではなく、条件が絶対に true にならないと分かったときに使ってください。

### Link
- [index](../../index_ja.md)
