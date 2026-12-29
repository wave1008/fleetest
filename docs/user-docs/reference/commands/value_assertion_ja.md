# 値の検証(valueIs, valueContains, …)

[in English](value_assertion.md)

要素のラベルではなく**値**(入力欄の内容など)を検証します。コマンドの構成は
[テキストの検証](./text_assertion_ja.md)と同じです。

**対象は常に「直前に取得した要素」で、これらのコマンドにセレクタは渡しません。**
まず `select`(または `exist` / `tap` など)で要素を取得し、そのうえで検証します。

```swift
select("#email").valueIs("test@example.com")              // 戻り値へチェーン
select("#email"); lastElement.valueIs("test@example.com") // lastElement を明示
select("#email"); valueIs("test@example.com")              // 暗黙(直前に取得した要素)
```

引数は、肯定形が `(期待値, visibility:, strict:, waitSeconds:)`、否定形が `(期待値, strict:, waitSeconds:)`、空判定が `(strict:, waitSeconds:)` です。ただし、`valueMatchesDateFormat` に `strict:` はありません(下の表を参照)。セレクタを渡す書き方はありません。暗黙形に渡せない期待値の制約は[テキストの検証](./text_assertion_ja.md)を参照してください。

## 関数

| 肯定 | 否定 | 判定 |
|---|---|---|
| `select(selector).valueIs(expected, visibility:, strict:, waitSeconds:)` | `valueIsNot(expected, strict:, waitSeconds:)` | 完全一致 |
| `valueContains(expected, visibility:, strict:, waitSeconds:)` | `valueContainsNot(expected, strict:, waitSeconds:)` | 部分一致 |
| `valueStartsWith(expected, visibility:, strict:, waitSeconds:)` | `valueStartsWithNot(expected, strict:, waitSeconds:)` | 前方一致 |
| `valueEndsWith(expected, visibility:, strict:, waitSeconds:)` | `valueEndsWithNot(expected, strict:, waitSeconds:)` | 後方一致 |
| `valueMatches(pattern, visibility:, strict:, waitSeconds:)` | `valueMatchesNot(pattern, strict:, waitSeconds:)` | 正規表現(部分一致。全体一致は `^…$`) |
| `valueMatchesDateFormat(format, visibility:, waitSeconds:)` | — | `DateFormatter` の書式文字列 |
| `valueIsNotEmpty(strict:, waitSeconds:)` | `valueIsEmpty(strict:, waitSeconds:)` | 空でない / 空 |

比較規則はテキストの検証と同じで、見た目が完全に一致していれば同じとみなします(`strict:` で正規化を無効にできます)。
詳細は[テキストの検証](./text_assertion_ja.md)を参照してください。

## 例

```swift
select("#email").valueIs("test@example.com")
select("#email").valueContains("@example.com")
```

## 注意点

- 入力欄の内容は `value*` で検証してください。空欄かどうかは `valueIsEmpty` で判定できます(どの UI フレームワークでも、空欄の value は空です)。`valueIs("")` でも同じ結果になります。
  入力欄の `text` は Compose Multiplatform(iOS)・Flutter(iOS)・React Native では placeholder の文字列を返すので、入力欄の検証に
  `textIsEmpty` / `textIs` を使わないでください。
- テキストの検証と同じく、否定形と空判定では可視性を確認しません。
  また、これらのコマンドに `scroll:` はありません。
- チェーンした検証は、まず取得した時点の値で判定し、条件を満たしていなければデバイスをポーリングします。
  詳細は[テキストの検証](./text_assertion_ja.md)を参照してください。
- 伏せ字の入力欄(パスワード欄)を `value*` / `text*` の否定形で検証すると、「比べられない」という理由で失敗します。OS が返すのは伏せ字だけなので、
  実際に入力された値に関わらず、否定形の検証は常に成り立ってしまうためです。伏せ字の長さ(`valueIs("••••")`)か、入力内容をアプリが画面に表示しているラベルで確認してください。
  iOS の Flutter・Compose Multiplatform のように、パスワード欄であることが要素の型から分からない入力欄も、値が `•` だけなら同じ扱いになります。
  例外は iOS の `text*`(`textIsNot` など)です。値ではなくラベル(フレームワークによってはプレースホルダー)と比較するので、中身を確認しないまま成功します。注記 `text-assert-ignored-value` が付くのは、ラベルの無い入力欄だけです。中身は `value*` で確認してください。
- iOS の SwiftUI と React Native では、プレースホルダーと同じ文字を入力した欄を、`xcuitest` モードでは空欄と見分けられません。
  この場合、`valueIsEmpty` は成功し、`valueIs("その文字")` は失敗します。プレースホルダーと違う文字を入力するか、入力内容をアプリが画面に表示している場所で確認してください。

### Link
- [index](../../index_ja.md)
