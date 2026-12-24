# テキストの検証(textIs, textContains, …)

[in English](text_assertion.md)

要素のラベル(表示テキスト)を検証します。

**対象は常に「直前に取得した要素」で、これらのコマンドにセレクタは渡しません。**
まず `select`(または `exist` / `tap` など)で要素を取得し、そのうえで検証します。
次の3つの書き方はまったく同じ意味で、記録されるステップもデバイス往復の回数も同じです。

```swift
select("#msg").textIs("完了")                 // 戻り値へチェーン
select("#msg"); lastElement.textIs("完了")    // lastElement を明示
select("#msg"); textIs("完了")                // 暗黙(直前に取得した要素)
```

引数は、肯定形が `(期待値, visibility:, strict:, waitSeconds:)`、否定形が `(期待値, strict:, waitSeconds:)`、空判定が `(strict:, waitSeconds:)` です(`textMatchesDateFormat` は `strict:` を取りません。下の表のとおり)。セレクタを渡す形はありません
— `textIs("#msg", "完了")` はコンパイルできません。

暗黙形(`textIs("…")` のように lastElement を省いた形)に、`#` の後に英数字・`_`・`-`・`*` だけが続く(空白を含まない)文字列や `||`・`>>` を含む文字列を渡すと、セレクタの書き誤りとみなして実行前に失敗します。そういう文字列を期待値にしたいときはチェーン形(`select("#tag").textIs("#swift")`)で書いてください。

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

上記はすべて `exist` / `select` の戻り値にチェーンでき、直前に取得した要素に効く
暗黙形(自由関数。引数はチェーン形と同じ)も持ちます。

## 例

```swift
select("#msg").textIs("完了")

exist("#total")
    .textStartsWith("合計")
    .textEndsWith("円")
```

## 注意点

- **比べ方の約束は4つです。**
  1. 画面に見えているとおりに比べます(目に見えない文字は無視します)。
  2. 半角スペース・全角スペース・改行は区別します(要素を探すセレクタでは区別せずに見つけます)。
     MCP の `ft_snapshot` の行は、1要素を1行に収めるため改行を半角スペースで表示します。複数行の欄の値は改行のまま返るので、行に `value="a b"` と出ていても期待値は `valueIs("a\nb")` と改行で書きます。
  3. 含む・前方・後方一致に空の期待値は書けません(書くとエラーになります)。
  4. 正規表現は書いたとおりに使い、画面の文字に目に見えない文字が混ざっていても見た目どおりに一致します。
- **正規表現が空のとき、`textMatches` / `valueMatches` / `thisMatches` とその `Not` 形は比べる前に失敗します。** 空文字・空白だけ・見えない文字だけのパターンは、どんな文字にも一致してしまうためです。
- **期待値が空のとき、`textContains` / `textStartsWith` / `textEndsWith` とその `Not` 形(`value…` / `this…` も)は比べる前に失敗します。**
  空文字・空白だけ・見えない文字(ゼロ幅スペースなど)だけの期待値は、どんな文字にも当てはまってしまうためです。見えない文字は、画面の文字と期待値の両方から比べる前に取り除きます。
- **比較は「見た目が完全に一致していれば同じ」という規則**です。ゼロ幅・双方向制御・
  ソフトハイフンなど目に見えない文字は無視しますが、見た目が違うものは別物として扱います
  — 半角スペースと全角スペース(U+3000)は違いますし、連続空白・両端の空白も残ります。
  例外はノーブレークスペース(NBSP、U+00A0)で、半角スペースと同じに扱います。
  `strict: true` を渡すと(NBSP の寄せも含め)一切正規化しません(`textIs("完了", strict: true)`)。
  不一致で落ちたときは、失敗文が正規化比較・厳密比較のどちらなら一致したかを言います。
- 要素はある前提で、`waitSeconds` までかけて値の変化を待ちます。値が更新されるのを待つ用途にも使えます。
- 否定系と空判定(`textIsNot`・`textIsEmpty` など)は可視性を見ません
  — 「見えていないこと」は画面照合できないためです。
- **ラベルの無い要素(値だけを持つ入力欄など)に `textIsNot`・`textIsEmpty` などを当てると、中身を比べないまま成功します。**
  ステップに注記 `text-assert-ignored-value` が付くので、`valueIsNot`・`valueIsEmpty` などで確認してください。
- `textMatchesDateFormat` / `valueMatchesDateFormat` は、書式どおりの表記だけが成功します(`yyyy/MM/dd` に `2026/7/5` や前後の空白は失敗)。
  書式にタイムゾーンの記号か、ミリ秒より細かい桁(4つ以上続く `S`)がある場合は日付として解釈できれば成功し、曜日が日付と合うかは確認しません。
  年は `yyyy` と書いてください。`YYYY` は週を基準にした年なので、年末年始の日付で失敗します。
- **これらに `scroll:` はありません。** 静止した画面を検証するためのコマンドなので、
  対象を先に `select(selector, scroll: .down)` などでビューに入れてから検証してください。
- `exist(…)` / `select(…)` / `lastElement` にチェーンした検証は、まず取得した時点の値で判定します。
  それで条件を満たしていればデバイスを見に行きません(ステップは記録され、説明に
  `(from the grabbed value)` が付きます)。満たしていなければ `waitSeconds` までポーリングします。

### Link
- [index](../../index_ja.md)
