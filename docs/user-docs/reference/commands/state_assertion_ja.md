# 状態の検証(enabledIsTrue, enabledIsFalse, checkIsON, checkIsOFF)

[in English](state_assertion.md)

直前に取得した要素の有効/無効・チェック状態を検証します。

## 関数

| 関数 | 説明 |
|---|---|
| `select(selector).enabledIsTrue(waitSeconds:)` | 要素が有効であることを検証します。有効になるのを `waitSeconds` まで待ちます。対象は直前に取得した要素です。 |
| `select(selector).enabledIsFalse(waitSeconds:)` | 要素が無効であることを検証します。待ち方は `enabledIsTrue` と同じです。 |
| `select(selector).checkIsON(prefer:, waitSeconds:)` | 要素がチェックされていることを検証します。`prefer:` を指定すると、画像分類器(`.classifier`)とアクセシビリティ(`.accessibility`)のどちらを優先して状態を判定するかを、この1コマンドだけ変えられます(省略時は実行プロファイルに従います)。 |
| `select(selector).checkIsOFF(prefer:, waitSeconds:)` | 要素がチェックされていないことを検証します。`prefer:` は `checkIsON` と同じです。要素がチェック状態(オン/オフ)を一度も報告しなかった場合、run 終了時に警告が出ます。 |

どのコマンドも、`exist` / `select` の戻り値にチェーンして書けます。直前に取得した要素を対象にする暗黙形
(例: `enabledIsTrue()`)でも書けます。

## 例

```swift
select("#login_btn").enabledIsFalse()
tap("#email"); type("test@example.com")
tap("#password"); type("password123")
select("#login_btn").enabledIsTrue()

select("#toggle_notifications").checkIsON()
```

## 注意点

- チェック状態はアクセシビリティから読みます。iOS では実装によって状態の表し方が違いますが、fleetest は
  どの形でも読み取れます(selected trait・スイッチの値 `"1"`/`"0"`・React Native の `"checkbox, checked"` など)。
- **状態を一切報告しない要素もあります**(例: SwiftUI の `Button` で自作したチェックボックス)。
  その要素に `checkIsON` を書くと「状態を報告していない」という理由で失敗します
  (CheckStateClassifier の学習用画像を置いていれば画像で判定します。下の「画像でチェック状態を判定する」の節を参照してください)。
  画面に状態を表す文字があれば `textIs` で確認するか、アプリ側で状態をアクセシビリティに公開してください
  (SwiftUI なら `.accessibilityRepresentation { Toggle(...) }`)。
  一方 `checkIsOFF` は、状態を報告しない要素でも成功します(run 終了時に警告が出ます)。確実にオフであることを確認したいなら、状態を表す文字を `textIs` で検証するか、CheckStateClassifier の学習用画像を置いてください。
- **オンのときだけ報告する実装**(iOS の Compose のチェックボックスなど)では、同じシナリオの中で
  一度オンを確認した要素に限り、報告が無いことをオフと判定します。一度もオンを確認していない要素の
  `checkIsOFF` は、状態が分からないまま成功し、run 終了時に警告が出ます。
- 「一部だけ選択」(indeterminate)の要素は、`checkIsON` でも `checkIsOFF` でも失敗します。
- `select` の後の `enabledIsTrue` / `enabledIsFalse` は、**`select` した時点の状態**で判定します(条件を満たしていなければ
  画面を取得し直して待ちます)。文字を表示しない要素(読み込み中に表示されるスケルトンの行など)は、`select` が「見えない」と判定して
  空の要素を返しますが、その場合も `select` した時点の状態で判定します(文字の値は読み取れません)。
- **タップできると報告されない文字の要素**(状態を表す文字など)は、`prefer: .classifier` を書いたときだけ画像で判定します。iOS はタップできるかどうかを報告しないので、文字の要素はすべてこれにあたります。
  実行プロファイルの `preferCheckStateClassifier` を設定しただけでは、画像で判定しません(分類器は、文字を切り出した画像に対しても、いずれかのラベルを返してしまうためです)。
  記号の文字で表示している自作のチェックボックスは `checkIsON(prefer: .classifier)` と書いてください。
- **要素の中心が、画面の外か、その要素を含むスクロール領域の外**(下のタブバーの裏など)にあるときは、画像では判定しません。
  スクリーンショットに要素が写っていないためです。CheckStateClassifier の学習用画像を置いたプロジェクトでは、アクセシビリティが状態を報告しない要素に対して `checkIsON` も `checkIsOFF` も
  「見えていない」という理由で失敗します。先に `scrollTo` などで、要素が見える位置までスクロールしてください。

- **一致した要素は状態を報告せず、その中の部品が状態を報告するとき**(スイッチを含む設定の行など): 行の枠の中に状態を報告する要素が
  ちょうど1つあり、ラベルが行と同じなら、`checkIsON` / `checkIsOFF` はその部品を直接指定したときと同じように判定します。
  そのような要素が無いときや2つ以上あるときは、一致した要素そのものを判定します。`ft_capture_element` も同じ部品を切り出します。`tap` が押すのは行のままです。
- **一致した文字は状態を報告せず、その文字だけを含む名前の無い部品が状態を報告するとき**(選択中の Compose のタブなど)は、その部品の状態で判定します。
- **`enabledIsTrue` / `enabledIsFalse` は、一致した要素が報告する値だけを読みます。** Compose では、無効な行の中にある文字は有効と報告されます
  (`select("記事 04")` が、行ではなく中の文字に一致した場合など)。行の状態は、行の `#id` で確認してください。`tap` は、文字を含む行が無効なら、有効になるまで最大 `waitSeconds`(既定は 5 秒)待ちます。それでも無効なら、そのまま押して注記を付けます。

## 画像でチェック状態を判定する(CheckStateClassifier)

アクセシビリティが状態を報告しない部品は、学習用画像で学習した画像分類器で判定できます。

```
<プロジェクト>/vision/classifiers/CheckStateClassifier/
  [ON]/             オンの学習用画像(png / jpg)
  [OFF]/            オフの学習用画像
  [INDETERMINATE]/  一部だけ選択の学習用画像(任意)
```

- 学習用画像には、判定したい要素の**枠のとおり**にスクリーンショットから切り出したものを置きます
  (判定のときも要素の枠で切り出すため、切り出し方をそろえます)。iOS で行の幅いっぱいに広がるスイッチ(中に同じ値のスイッチが
  ちょうど1つあるもの)は、判定のときも `ft_capture_element` でも、中のスイッチを切り出します。
- `[INDETERMINATE]` に学習用画像を置くと、一部だけ選択の見た目を indeterminate と判定し、`checkIsON` / `checkIsOFF` の両方が
  その理由で失敗します(fleetest 独自のラベルです)。置かないと、一部だけ選択の見た目もオンかオフのどちらかに判定されます。
- 分類器の結果は、必ず学習用画像のどれかのラベルになります。**同じ画面のスイッチやラジオも判定に使う場合は、
  それらの学習用画像も置いてください**(学習用画像に無い見た目は、判定を誤りやすくなります)。
- 学習用画像を置くと、初回の判定で学習します(数秒)。学習結果は `.fleetest/` に保存され、学習用画像を
  変えたときだけ学習し直します。
- 実行プロファイルの `preferCheckStateClassifier` が `true`(既定)のときは、アクセシビリティより分類器を
  優先します。`false` にすると、アクセシビリティが状態を報告しない要素にだけ分類器を使います。
- 1つのコマンドだけ優先順位を変えたいときは、引数で指定します。`checkIsON(prefer: .classifier)` は学習用画像があれば分類器で判定し、
  `checkIsON(prefer: .accessibility)` はアクセシビリティが状態を報告する要素をアクセシビリティで判定します
  (報告しない要素は、この指定でも分類器で判定します)。指定した内容は、レポートのステップにも表示されます。
- 画像で判定したステップには、結果に注記 `check-state-classified` が付きます。
- アクセシビリティと分類器の結果が違うときは、すぐに判定せず、画面を撮り直して両方を読み直します(最大 7.5 秒)。画面の画像の更新が遅れていることがあるためです。
  それでも違うときは失敗します(注記 `check-state-disagreed`)。失敗メッセージに両方の結果が表示されるので、レポートのスクリーンショットを確認し、
  正しい方を `prefer: .accessibility` か `prefer: .classifier` で指定してください。`prefer: .classifier` を書いたコマンドは、結果が違っていても分類器の結果で判定します。
- 判定のたびに、分類器が正常かどうかを確認するため、置いた学習用画像のうち2枚(ラベルごとに1枚)も分類します。分類器がこれを取り違えたときは、分類の結果を使わず、
  アクセシビリティだけで判定します(注記 `check-state-classifier-failed`)。これは、Mac の Vision / Core ML が一時的に
  正しく動かなくなったときに起きます。続くときは Mac を再起動してください。
- スクリーンショットのアプリの部分(ステータスバーと下端の帯を除く)が、真っ黒や真っ白など一色のときも、画像では判定せず、
  アクセシビリティだけで判定します(注記 `check-state-classifier-failed`)。正しく撮れていないか、画面に何も表示されていないためです。待っている間はスクリーンショットを撮り直します。
- 画像で判定した検証が失敗すると、分類器が判定に使ったスクリーンショットが、レポートの失敗した
  ステップのすぐ下に表示されます(何をもとに判定したかを確認できます)。
- 分類器のフォルダに `MLImageClassifier.swift` を置くと、先頭のコメントに書いた `options=`(学習の設定)と `imageFilter=binary`(学習用画像を二値化した画像も学習に加える)が反映されます。
- 同じ仕組みで、要素の画像のラベルを検証する [imageIs](image_assertion_ja.md) もあります。
- 学習用画像の切り出しと点検は `fleetest vision capture --classifier CheckStateClassifier --label "[ON]" --selector "#…"`
  と `fleetest vision check` でできます(詳しくは [imageIs](image_assertion_ja.md) のページを参照してください)。
- Android では `isChecked` と `isSelected` の両方を確認します。タブや選択行のように `isSelected` だけで
  選択状態を表す要素も、チェック済みとして認識されます。

### Link
- [index](../../index_ja.md)
