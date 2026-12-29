# flick

[in English](flick.md)

指を1回速く動かすだけのジェスチャです。画面(または `scrollFrame`)を基準に8つの方向があります。

## 関数

| 関数 | 説明 |
|---|---|
| `flickCenterToTop(scrollFrame:, durationSeconds: 0.25, maxGestureSeconds:, repeat: 1, intervalSeconds: 0.3, settle:)` / `flickCenterToBottom` / `flickCenterToLeft` / `flickCenterToRight` | 画面(または `scrollFrame`)の中央を起点に、その方向の端へフリックします。`durationSeconds` の上限は既定 10 秒で、`maxGestureSeconds:` を渡すと、その1回だけ最大 60 秒まで延ばせます。 |
| `flickLeftToRight(scrollFrame:, startMarginRatio:, durationSeconds: 0.25, maxGestureSeconds:, repeat: 1, intervalSeconds: 0.3, settle:)` / `flickRightToLeft` | 端から端へ横方向にフリックします。`startMarginRatio` を省略すると、`scrollRight` などと同じ既定値(0.2)になります。`durationSeconds` の上限は `flickCenterToTop` と同じです。 |
| `flickBottomToTop(scrollFrame:, startMarginRatio:, durationSeconds: 0.25, maxGestureSeconds:, repeat: 1, intervalSeconds: 0.3, settle:)` / `flickTopToBottom` | 端から端へ縦方向にフリックします。`durationSeconds` の上限は `flickCenterToTop` と同じです。 |

**`settle: false`** を渡すと、このコマンドの操作後の「画面が落ち着くまでの待ち」を省きます(次のステップは動いている最中の画面を見ることがあります)。詳細は [tap](./tap_ja.md) を参照してください。

## 例

```swift
flickLeftToRight()                          // 画面全体で1回だけ速く横にフリックする
flickCenterToTop(scrollFrame: "#carousel")  // 特定のスクロール可能領域の中でフリックする
```

## 注意点

- `flick` は**画面の内容を確認しないジェスチャ**です。要素が見つかるまで探して止まる
  `scrollTo` や、`scroll:` を受け取るコマンドと違い、指を1回速く動かすだけです。
  既定の `durationSeconds`(0.25)は `swipe`(1.5)より短くしてあります。
- 対象領域は [scroll](./scroll_ja.md) と同じく `scrollFrame:` のセレクタ式で指定します。
- **`flick` は「端に着いたか」を判定しません。** `scrollToBottom` などの代わりに `flick` を
  何回か続けて実行しても、端に着いたかどうかは分かりません。フリックした後に、目的の位置まで移動したことを自分で
  検証してください。

### Link
- [index](../../index_ja.md)
