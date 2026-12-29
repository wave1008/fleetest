# 出力フォルダと一時フォルダ(TestLog)

[in English](test_log.md)

シナリオからファイルを書くときに使うフォルダを返します。シナリオはサンドボックスの中で動くので、
**ファイルを書けるのは、この2つのフォルダとその下だけ**です。`NSTemporaryDirectory()` や
`FileManager.default.temporaryDirectory` が返す場所には書けません(「You don’t have permission」で失敗します)。

## プロパティ

| プロパティ | 説明 |
|---|---|
| `TestLog.directoryForLog: URL` | このテストクラスの出力フォルダ。`<レポートの出力先>/<run の開始 yyyy-MM-dd_HHmmss>/<テストクラス名>/`。同じ run の、同じクラスのシナリオで共有します。レポートと一緒に残ります。 |
| `TestLog.directoryForTemp: URL` | このシナリオ専用の一時フォルダ。**シナリオが終わると消えます**。並列に実行されている他のシナリオとは共有しません。 |

フォルダは、どちらもプロパティを初めて読んだときに作られます。

## 例

```swift
@Test("価格の一覧を書き出す")
func S0010() {
    scenario {
        scene(1, "一覧を保存する") {
            action {
                let csv = TestLog.directoryForLog.appendingPathComponent("prices.csv")
                try? "name,price\n".write(to: csv, atomically: true, encoding: .utf8)

                let work = TestLog.directoryForTemp.appendingPathComponent("unzipped")
                try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            }
        }
    }
}
```

## 残るもの・消えるもの

- `directoryForLog` に書いたファイルは、レポートと同じように残ります。保持容量の掃除の対象にもなり、日付の古いものから削除されます。
  別の Mac で実行した場合(`--runner`)も、レポートと一緒に手元の Mac に転送されます。
- `directoryForTemp` は、シナリオの終わりに中身ごと削除されます。残したいファイルは `directoryForLog` に書いてください。
- dry-run でもシナリオのコードは実行されるので、どちらも使えます(dry-run の出力先は使い捨てです)。
- シナリオの外(MCP の `ft_batch` など)では使えません。

### Link
- [index](../../index_ja.md)
