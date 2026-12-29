# テキストの検証(textIs, textContains, …)

[in English](text_assertion.md)

要素のラベル(表示テキスト)を検証します。

**対象は常に「直前に取得した要素」で、これらのコマンドにセレクタは渡しません。**
まず `select`(または `exist` / `tap` など)で要素を取得し、そのうえで検証します。
次の3つの書き方はまったく同じ意味で、記録されるステップも、デバイスとの通信回数も同じです。

```swift
select("#msg").textIs("完了")                 // 戻り値へチェーン
select("#msg"); lastElement.textIs("完了")    // lastElement を明示
select("#msg"); textIs("完了")                // 暗黙(直前に取得した要素)
```

引数は、肯定形が `(期待値, visibility:, strict:, waitSeconds:)`、否定形が `(期待値, strict:, waitSeconds:)`、空判定が `(strict:, waitSeconds:)` です。ただし、`textMatchesDateFormat` に `strict:` はありません(下の表を参照)。セレクタを渡す書き方はなく、
`textIs("#msg", "完了")` はコンパイルエラーになります。

暗黙形(`textIs("…")` のように lastElement を省いた形)に、`#` の後に英数字・`_`・`-`・`*` だけが続く(空白を含まない)文字列や `||`・`>>` を含む文字列を渡すと、セレクタを誤って書いたものとみなし、実行前に失敗します。このような文字列を期待値にしたいときはチェーン形(`select("#tag").textIs("#swift")`)で書いてください。

## 関数

| 肯定 | 否定 | 判定 |
|---|---|---|
| `select(selector).textIs(expected, visibility:, strict:, waitSeconds:)` | `textIsNot(expected, strict:, waitSeconds:)` | 完全一致 |
| `textContains(expected, visibility:, strict:, waitSeconds:)` | `textContainsNot(expected, strict:, waitSeconds:)` | 部分一致 |
| `textStartsWith(expected, visibility:, strict:, waitSeconds:)` | `textStartsWithNot(expected, strict:, waitSeconds:)` | 前方一致 |
| `textEndsWith(expected, visibility:, strict:, waitSeconds:)` | `textEndsWithNot(expected, strict:, waitSeconds:)` | 後方一致 |
| `textMatches(pattern, visibility:, strict:, waitSeconds:)` | `textMatchesNot(pattern, strict:, waitSeconds:)` | 正規表現(部分一致。全体一致は `^…$`) |
| `textMatchesDateFormat(format, visibility:, waitSeconds:)` | — | `DateFormatter` の書式文字列(例: `"yyyy/MM/dd"`) |
| `textIsNotEmpty(strict:, waitSeconds:)` | `textIsEmpty(strict:, waitSeconds:)` | 空でない / 空 |

上記のコマンドはすべて、`exist` / `select` の戻り値にチェーンして書けます。直前に取得した要素を対象にする
暗黙形(引数はチェーン形と同じ)でも書けます。

## 例

```swift
select("#msg").textIs("完了")

exist("#total")
    .textStartsWith("合計")
    .textEndsWith("円")
```

## 注意点

- **テキストの比較には4つの規則があります。**
  1. 画面に見えているとおりに比べます(目に見えない文字は無視します)。
  2. 半角スペース・全角スペース・改行は区別します(要素を探すセレクタでは区別せずに見つけます)。
     MCP の `ft_snapshot` の行は、1要素を1行に収めるため改行を半角スペースで表示します。複数行の入力欄の値には改行がそのまま含まれるので、`ft_snapshot` の行に `value="a b"` と表示されていても、期待値は `valueIs("a\nb")` のように改行で書いてください。
  3. 部分一致・前方一致・後方一致では、期待値を空にできません(空にするとエラーになります)。
  4. 正規表現は、書いたとおりに使われます。画面の文字に目に見えない文字が混ざっていても、見た目のとおりに照合します。
- **正規表現が空のとき、`textMatches` / `valueMatches` / `thisMatches` とその否定形(`Not` が付くもの)は、比較する前に失敗します。** 空文字・空白だけ・見えない文字だけのパターンは、どんな文字にも一致してしまうためです。
- **期待値が空のとき、`textContains` / `textStartsWith` / `textEndsWith` とその否定形(`Not` が付くもの)は、比較する前に失敗します。** `value…` / `this…` の同じ種類のコマンドも同様です。
  空文字・空白だけ・見えない文字(ゼロ幅スペースなど)だけの期待値は、どんな文字にも一致してしまうためです。見えない文字は、比較する前に、画面の文字と期待値の両方から取り除きます。
- **見た目が完全に一致していれば、同じテキストとみなします。** ゼロ幅文字・双方向制御文字・
  ソフトハイフンなど、目に見えない文字は無視しますが、見た目が違うものは別のテキストとして扱います。
  半角スペースと全角スペース(U+3000)は区別し、連続する空白や両端の空白も取り除きません。
  例外はノーブレークスペース(NBSP、U+00A0)で、半角スペースと同じものとして扱います。
  `strict: true` を渡すと、NBSP の扱いも含めて一切正規化せずに比較します(`textIs("完了", strict: true)`)。
  不一致で失敗したときは、正規化した比較と厳密な比較のどちらなら一致したかが、失敗メッセージに表示されます。
- 要素が既に存在することを前提に、期待した値になるのを `waitSeconds` まで待ちます。値が更新されるのを待つためにも使えます。
- 否定形と空判定(`textIsNot`・`textIsEmpty` など)では、可視性を確認しません。
  見えていないことは、画面との照合では確認できないためです。
- **ラベルの無い要素(値だけを持つ入力欄など)を `textIsNot`・`textIsEmpty` などで検証すると、中身を比較しないまま成功します。**
  ステップに注記 `text-assert-ignored-value` が付くので、`valueIsNot`・`valueIsEmpty` などで確認してください。
- `textMatchesDateFormat` / `valueMatchesDateFormat` は、書式どおりの表記のときだけ成功します(`yyyy/MM/dd` に対して `2026/7/5` や、前後に空白がある表記は失敗します)。
  書式にタイムゾーンの記号か、ミリ秒より細かい桁(4つ以上続く `S`)がある場合は、日付として解釈できれば成功し、曜日が日付と合っているかは確認しません。
  年は `yyyy` と書いてください。`YYYY` は週を基準にした年を表すので、年末年始の日付で失敗します。
- **これらのコマンドに `scroll:` はありません。** 静止した画面を検証するためのコマンドなので、
  先に `select(selector, scroll: .down)` などで対象を画面に表示してから検証してください。
- `exist(…)` / `select(…)` / `lastElement` にチェーンした検証は、まず取得した時点の値で判定します。
  条件を満たしていれば、デバイスの画面は取得しません(ステップは記録され、説明に
  `(from the grabbed value)` が付きます)。満たしていなければ、`waitSeconds` までポーリングします。

### Link
- [index](../../index_ja.md)
