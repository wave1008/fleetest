# 状態の検証(enabledIsTrue, enabledIsFalse, checkIsON, checkIsOFF)

[in English](state_assertion.md)

直前に取得した要素の有効/無効・チェック状態を検証します。

## 関数

| 関数 | 説明 |
|---|---|
| `select(selector).enabledIsTrue(waitSeconds:)` | 要素が有効であることを検証します。`waitSeconds` まで状態変化を待ちます。対象は直前に取得した要素です。 |
| `select(selector).enabledIsFalse(waitSeconds:)` | 要素が無効であることを検証します。待機の挙動は同じです。 |
| `select(selector).checkIsON(prefer:, waitSeconds:)` | 要素がチェックされていることを検証します。`prefer:` で、状態を読む先の優先(`.classifier` / `.accessibility`)をこの1コマンドだけ指定できます(省略時は実行プロファイルに従います)。 |
| `select(selector).checkIsOFF(prefer:, waitSeconds:)` | 要素がチェックされていないことを検証します。`prefer:` は `checkIsON` と同じです。要素がチェック状態(オン/オフ)を一度も報告しなかった場合、run 終了時に警告が出ます。 |

いずれも `exist` / `select` の戻り値にチェーンでき、直前に取得した要素に効く暗黙形(自由関数。
例: `enabledIsTrue()`)も持ちます。

## 例

```swift
select("#login_btn").enabledIsFalse()
tap("#email"); type("test@example.com")
tap("#password"); type("password123")
select("#login_btn").enabledIsTrue()

select("#toggle_notifications").checkIsON()
```

## 注意点

- チェック状態はアクセシビリティから読みます。iOS は実装ごとに出し方が違い、fleetest はその違いを
  吸収します(selected trait・スイッチの値 `"1"`/`"0"`・React Native の `"checkbox, checked"` 等)。
- **状態を一切報告しない要素もあります**(例: SwiftUI の `Button` で自作したチェックボックス)。
  その要素に `checkIsON` を書くと「状態を報告していない」という理由で失敗します
  (CheckStateClassifier の学習用画像を置いていれば画像で判定します。下の節を参照してください)。
  画面に状態を表す文字があれば `textIs` で確認するか、アプリ側で状態を公開してください
  (SwiftUI なら `.accessibilityRepresentation { Toggle(...) }`)。
  一方 `checkIsOFF` は、状態を報告しない要素でも通ります(run 終了時に警告が出ます)。オフであることを確認したいなら、状態を表す文字を `textIs` で見るか、CheckStateClassifier の学習用画像を置いてください。
- **オンのときだけ報告する実装**(iOS の Compose のチェックボックス等)では、同じシナリオで
  一度オンを確認した要素に限り、報告が無いことをオフと判定します。一度もオンを見ていない要素の
  `checkIsOFF` は状態が分からないまま通り、run 終了時に警告が出ます。
- 「一部だけ選択」(indeterminate)の要素は、`checkIsON` でも `checkIsOFF` でも失敗します。
- `select` の後の `enabledIsTrue` / `enabledIsFalse` は、**選んだ時点の状態**で判定します(満たしていなければ
  取り直して待ちます)。文字を描かない要素(読み込み中の骨組みの行など)は、`select` が「見えない」と判定して
  空の要素を返しますが、その場合も選んだ時点の状態で判定します(文字の値は読ませません)。
- **押せると申告されない文字の要素**(状態を表す文字など。iOS は押せるかを申告しないので、文字の要素はすべて)は、`prefer: .classifier` を書いたときだけ画像で判定します。
  実行プロファイルの `preferCheckStateClassifier` だけでは画像に回しません(分類器は文字の切り出しにもラベルのどれかを答えるため)。
  記号の文字で描いた自作のチェックボックスは `checkIsON(prefer: .classifier)` と書いてください。
- **要素の中心が画面の外か、その要素が入っているスクロール領域の外**(下のタブバーの裏など)にあるときは、画像では判定しません。
  スクリーンショットに要素が写っていないためです。CheckStateClassifier の学習用画像を置いたプロジェクトでは、アクセシビリティが状態を報告しない要素に対して `checkIsON` も `checkIsOFF` も
  「見えていない」という理由で失敗します。先に `scrollTo` などで見える位置へ出してください。

- **一致した要素が状態を持たず、中の部品が持つとき**(スイッチを含む設定の行など): 行の枠の中に状態を持つ要素が
  ちょうど1つあり、ラベルが行と同じなら、`checkIsON` / `checkIsOFF` はその部品を直接指定したときと同じように判定します。
  無いか2つ以上なら、一致した要素そのものを判定します。`ft_capture_element` も同じ部品を切り出します。`tap` の打ち先は行のままです。
- **一致した文字が状態を持たず、その文字だけを中に持つ名前の無い部品が状態を持つとき**(選択中の Compose のタブなど)は、その部品で判定します。
- **`enabledIsTrue` / `enabledIsFalse` は、一致した要素が申告する値だけを読みます。** Compose では、無効な行の中の文字は有効と申告されます
  (`select("記事 04")` が行でなく中の文字に一致した場合など)。行の状態は、行の `#id` で確認してください。`tap` は、文字を載せた行が無効なら、有効になるまで最大 `waitSeconds`(既定は 5 秒)待ちます。それでも無効なら、そのまま押して注記を付けます。

## 画像でチェック状態を判定する(CheckStateClassifier)

アクセシビリティが状態を出さない部品は、学習用画像から学習した画像分類器で判定できます。

```
<プロジェクト>/vision/classifiers/CheckStateClassifier/
  [ON]/             オンの学習用画像(png / jpg)
  [OFF]/            オフの学習用画像
  [INDETERMINATE]/  一部だけ選択の学習用画像(任意)
```

- 学習用画像は、判定したい要素の**枠そのもの**をスクリーンショットから切り出したものを置きます
  (判定のときも要素の枠で切り出すため、切り方を揃えます)。iOS の行の幅いっぱいのスイッチ(中に同じ値のスイッチが
  ちょうど1つあるもの)は、判定も `ft_capture_element` も中のスイッチを切り出します。
- `[INDETERMINATE]` に学習用画像を置くと、一部だけ選択の見た目を indeterminate と判定し、`checkIsON` / `checkIsOFF` の両方が
  その理由で失敗します(fleetest 独自のラベルです)。置かないと、一部だけ選択の見た目もオンかオフに振られます。
- 分類器は学習用画像のラベルのどれかを必ず答えます。**同じ画面のスイッチやラジオも判定に使う場合は、
  それらの学習用画像も置いてください**(学習用画像に無い見た目は誤りやすくなります)。
- 学習用画像を置くと、初回の判定で学習します(数秒)。学習結果は `.fleetest/` に保存され、学習用画像を
  変えたときだけ学び直します。
- 実行プロファイルの `preferCheckStateClassifier`(既定 `true`)で、アクセシビリティより分類器を
  優先します。`false` にすると、アクセシビリティが状態を報告しない要素にだけ使います。
- 1コマンドだけ変えたいときは引数で指定します。`checkIsON(prefer: .classifier)` は学習用画像があれば分類器で判定し、
  `checkIsON(prefer: .accessibility)` はアクセシビリティが状態を報告する要素をアクセシビリティで判定します
  (報告しない要素は、この指定でも分類器で判定します)。指定はレポートのステップにも出ます。
- 画像で判定したステップには、結果に注記 `check-state-classified` が付きます。
- アクセシビリティと分類器の答えが違うときは、すぐに判定せず、画面を撮り直して読み直します(最大 7.5 秒)。画面の画像が遅れていることがあるためです。
  それでも違うときは失敗します(注記 `check-state-disagreed`)。失敗文が両方の答えを示すので、添えられたスクリーンショットを見て、
  正しい方を `prefer: .accessibility` か `prefer: .classifier` で指定してください。`prefer: .classifier` を書いた行は、違っていても分類器の答えで判定します。
- 判定のたびに、置いた学習用画像のうち2枚(ラベルごとに1枚)も分類し直します。分類器がそれを取り違えたら答えを使わず、
  アクセシビリティだけで判定します(注記 `check-state-classifier-failed`)。Mac の Vision / Core ML が一時的に
  おかしくなったときに起きます。続くなら Mac を再起動してください。
- スクリーンショットのアプリの部分(ステータスバーと下端の帯を除く)が一色のとき(真っ黒・真っ白。撮れていない・何も描かれていない)も、画像では判定せず
  アクセシビリティだけで判定します(注記 `check-state-classifier-failed`)。待っている間は撮り直します。
- 画像で判定したチェックが失敗すると、分類器が判定に使ったスクリーンショットを、レポートの失敗した
  ステップのすぐ下に添えます(何を見て判定したかを確認できます)。
- 分類器のフォルダに置いた `MLImageClassifier.swift` の先頭のコメントの `options=`(学習の設定)と `imageFilter=binary`(学習用画像を二値化した画像も学習に加える)も読みます。
- 同じ仕組みで、要素の画像のラベルを検証する [imageIs](image_assertion_ja.md) もあります。
- 学習用画像の切り出しと点検は `fleetest vision capture --classifier CheckStateClassifier --label "[ON]" --selector "#…"`
  と `fleetest vision check` でできます(詳しくは [imageIs](image_assertion_ja.md) のページ)。
- Android は `isChecked` と `isSelected` の両方を見ます — タブや選択行のように `isSelected` だけで
  選択状態を出す要素も、チェック済みとして認識されます。

### Link
- [index](../../index_ja.md)
