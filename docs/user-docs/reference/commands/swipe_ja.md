# swipe, swipePointToPoint, swipeElementToElement, swipeBy

[in English](swipe.md)

指の動きをそのまま指定するジェスチャです。画面全体のスワイプ、2点間のドラッグ、要素間のドラッグ、要素の大きさに対する比率で指定するドラッグがあります。

## 関数

| 関数 | 説明 |
|---|---|
| `swipe(.up / .down / .left / .right, settle:)` | 画面全体を**指の動きの方向**でスワイプします。`scroll*` 系の「方向はコンテンツ基準」というルールの**例外**です。詳細は [scroll](./scroll_ja.md) を参照してください。 |
| `swipePointToPoint(startX:startY:endX:endY:durationSeconds: 1.5, maxGestureSeconds:, settle:)` | 2点間をドラッグします。座標は snapshot の `screen` と同じ座標系です(iOS = pt / Android = px)。`durationSeconds` の上限は既定 10 秒で、`maxGestureSeconds:` を渡すと、その1回だけ最大 60 秒まで延ばせます。 |
| `swipeElementToElement(開始sel, 終点sel, durationSeconds: 1.5, maxGestureSeconds:, settle:, waitSeconds:)` | ある要素から別の要素までドラッグします(スライダー・並べ替え・限られた領域内のドラッグ用)。自己修復の対象は**始点だけ**で、終点のセレクタは修復されません。`durationSeconds` の上限は `swipePointToPoint` と同じです。押してから動かすまでの時間は 0.05 秒で固定なので、長押しから始まる並べ替えは開始できません([gesture](./gestures_ja.md) を使ってください)。 |
| `swipeBy(sel?, dxRatio:dyRatio:durationSeconds: 1.5, maxGestureSeconds:, settle:, waitSeconds:)` | 対象の中心から**比率**で指を動かします。横方向・縦方向の両方を非 0 にすると斜めのドラッグになります。比率の符号が指の向きを表します。比率は**対象の幅・高さに対する割合で、片側 0.9 が上限**です。これは指が対象の枠の中に収まる範囲で、超えた指定は 0.9 に丸め、注記 `swipe-by-ratio-capped` を残します。対象より遠くへスワイプするには `swipeElementToElement` か `swipePointToPoint` を使います。セレクタを省略すると画面全体が対象になります。`durationSeconds` の上限は `swipePointToPoint` と同じです。 |

画面の外の点を指定すると、何も送らずに失敗します。`swipePointToPoint` は、始点・終点が負の値、または画面の外のときに失敗します(画面の端ちょうどは指定できます)。`swipeElementToElement` は、どちらかの要素の中心が画面の外のときに失敗します。先にスクロールして、要素を画面内へ入れてください。

## 例

```swift
swipe(.up)                                          // 画面全体をスワイプ(指は上へ動く)

swipePointToPoint(startX: 50, startY: 400, endX: 300, endY: 400, durationSeconds: 1.0)

swipeElementToElement("#slider_handle", "#slider_track_end")

swipeBy("#map", dxRatio: -0.3, dyRatio: -0.2, durationSeconds: 0.5)  // 斜めにパン
```

## 注意点

- **方向を `.up` などの値で渡すコマンドのうち、`swipe` だけが方向を指の動きとして扱います**(`flick*` も名前が指の動きを表します)。`scroll*` 系はすべて
  コンテンツ基準です(`.down` = 下方向へ読み進める = 指は上へ動きます)。
- **`swipe` は画面が動いたかどうかを確認しません。** 動くものが無くても、ステップは失敗しません。`swipeBy` で途中までスワイプするつもりでも、**速いスワイプや幅の広いスワイプは途中で止まらず、行の削除まで実行されることがあります**(画面の幅で変わります)。結果は件数の echo などで確認してください([途中までのスワイプ](../writing/ui_component_patterns_ja.md#途中までのスワイプボタンを出す返信)・[スワイプで削除](../writing/ui_component_patterns_ja.md#スワイプで削除))。
  動いたことを確認したいなら、後続の `exist` などで検証してください。
- `swipeBy` と `swipeElementToElement` は、地図・画像ビューア・図面のパン/ズームの基本になる
  コマンドです。詳細は [gestures](./gestures_ja.md) を参照してください。
- **`settle: false`** を渡すと、このコマンドの操作後の「画面が落ち着くまでの待ち」を省きます(次のステップは動いている最中の画面を見ることがあります)。詳細は [tap](./tap_ja.md) を参照してください。

### Link
- [index](../../index_ja.md)
