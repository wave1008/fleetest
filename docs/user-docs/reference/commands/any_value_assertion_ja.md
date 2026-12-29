# 任意の値の検証(thisIs, thisContains, …)

[in English](any_value_assertion.md)

API 応答や計算結果などの値を、デバイスにアクセスせずに検証します。文字列・数値・`Bool`・Optional の値に対して
直接呼び出します。失敗すると、他のコマンドと同じく1ステップとして記録され、シナリオを中断します。

## 関数

| 肯定 | 否定 | 判定 |
|---|---|---|
| `thisIs(expected, strict:)` | `thisIsNot(expected, strict:)` | 一致 / 不一致 |
| `thisIsTrue()` | `thisIsFalse()` | `Bool` |
| `thisIsNotEmpty()` | `thisIsEmpty()` | 空でない / 空文字 |
| `thisIsNotBlank()` | `thisIsBlank()` | 空白のみでない / 空白のみ(空文字も blank) |
| `thisContains(expected)` | `thisContainsNot(expected)` | 部分一致 |
| `thisStartsWith(expected)` | `thisStartsWithNot(expected)` | 前方一致 |
| `thisEndsWith(expected)` | `thisEndsWithNot(expected)` | 後方一致 |
| `thisMatches(pattern)` | `thisMatchesNot(pattern)` | 正規表現 |
| `thisMatchesDateFormat(format)` | — | `DateFormatter` の書式(書式どおりの表記だけが成功) |
| `thisIsGreaterThan(other)` / `thisIsGreaterThanOrEqual(other)` | — | 数値としてより大きい / 以上(数値として解釈できなければ失敗) |
| `thisIsLessThan(other)` / `thisIsLessThanOrEqual(other)` | — | 数値としてより小さい / 以下(数値として解釈できなければ失敗) |

`thisIs` / `thisIsNot` の `strict:`(既定 `false`)は、`textIs` などと同じく比較規則を切り替える引数です。
既定では目に見えない文字(ゼロ幅など)を無視して比較し、`strict: true` を指定すると一切正規化せずに比較します。
他の関数に `strict:` はありません。

`thisContains` / `thisStartsWith` / `thisEndsWith` / `thisMatches` とその否定形は、期待値(パターン)が空か空白だけのとき、
比較する前に失敗します。どの文字列にも一致してしまうためです。

## 例

```swift
let 合計 = select("#total").text     // 画面から読んだ値や httpRequest の応答など
合計.thisContains("1,200")
合計.thisStartsWith("合計")
(10 * 3).thisIs(30)
"2026/07/27".thisMatchesDateFormat("yyyy/MM/dd")
在庫数.thisIsGreaterThan(0)
```

## 注意点

- 値が無い(nil。`select` で要素が見つからなかったときの値など)ときは、`thisIsNot`・`thisContainsNot` などの否定形と、`thisIsEmpty` / `thisIsBlank` が成功します。値があるはずの場所では、先に `exist` で要素を確認するか、`thisIsNotEmpty()` を書いてください。

### Link
- [index](../../index_ja.md)
