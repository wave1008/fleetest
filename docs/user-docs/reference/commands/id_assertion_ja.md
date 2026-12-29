# id の検証(idIs)

[in English](id_assertion.md)

直前に取得した要素の identifier を検証します。

## 関数

| 関数 | 説明 |
|---|---|
| `select(selector).idIs(expected, strict:, waitSeconds:)` | 要素の identifier が `expected` と一致することを検証します。対象は直前に取得した要素です。`select(selector).` を省いた暗黙形 `idIs(expected, strict:, waitSeconds:)` でも書けます。 |

暗黙形に渡せない期待値の制約は[テキストの検証](./text_assertion_ja.md)を参照してください。

比較規則はテキストの検証と同じで、見た目が完全に一致していれば同じとみなします([テキストの検証](./text_assertion_ja.md)を参照)。
`strict: true` を指定すると、正規化せずに比較します。

## 例

```swift
exist("#login_btn").idIs("login_btn")
select("#row_01"); idIs("row_01")
```

### Link
- [index](../../index_ja.md)
