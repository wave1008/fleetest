# 画像の検証(imageIs)

[in English](image_assertion.md)

直前に取得した要素の**画像**を、学習用画像から学習した分類器(DefaultClassifier)で分類し、ラベルを検証します。

## 関数

| 関数 | 説明 |
|---|---|
| `select(selector).imageIs(label, waitSeconds:)` | 要素の画像の分類結果のラベルが `label` を含むことを検証します。`waitSeconds` まで取り直しながら待ちます。 |
| `imageIs(label, waitSeconds:)` | 直前に取得した要素に対する暗黙形です。 |

## 学習用画像の置き場所

```
<プロジェクト>/vision/classifiers/DefaultClassifier/
  @i/Settings/[Camera Icon]/   学習用画像(png / jpg)
  @i/Settings/[General Icon]/
  ...
```

- ラベルは画像の親フォルダです。フォルダは何段でも入れ子にできます(OS や画面ごとに分けるなど)。
- 判定で見るのは、ラベルの**最後の `[` 以降**です(`[Camera Icon]`)。同じ `[…]` を2つのフォルダに置くと
  設定の誤りとして失敗します。
- 学習用画像は、判定したい要素の**枠そのもの**をスクリーンショットから切り出したものを置きます
  (判定のときも要素の枠で切り出すため、切り方を揃えます)。
- 分類器は必ず、学習用画像のどれかのラベルを答えます。**見分けたい要素だけでなく、同じ画面で紛らわしい要素の学習用画像も
  置いてください**(ラベルが2つ以上必要です)。
- `#` で始まるファイルは学習に使いません。分類器のフォルダに置いた `MLImageClassifier.swift` の
  先頭のコメントの `options=`(学習の設定)と `imageFilter=binary`(学習用画像を二値化した画像も学習に加える)も読みます。
- 学習用画像を置くと、初回の判定で学習します(数秒)。学習結果は `.fleetest/` に保存され、学習用画像を変えたときだけ
  学び直します。
- チェック状態を画像で判定する [CheckStateClassifier](state_assertion_ja.md) と同じ仕組みです
  (分類器ごとにフォルダが分かれています)。
- `imageIs` が失敗すると、分類器が判定に使ったスクリーンショットを、レポートの失敗したステップのすぐ下に添えます。
- 判定のたびに、置いた学習用画像のうち2枚も分類し直します。分類器がそれを取り違えたら(Mac の Vision / Core ML が一時的に
  壊れている)答えを使わず、`imageIs` はその理由で失敗します。


## 学習用画像の切り出しと点検(CLI)

学習用画像は手で切り出さず、稼働中の端末から切り出せます。判定のときと同じ関数で要素の枠を切るので、切り方がずれません。

```sh
fleetest vision capture --project <プロジェクト> --classifier DefaultClassifier \
  --label "@i/Settings/[Camera Icon]" --selector "#要素の id" --port <ブリッジのポート>
fleetest vision check --project <プロジェクト>
```

Android は `--port` の代わりに `--platform android --serial <シリアル>` を指定します。

- `vision capture` は、ラベルが分類器に合わない(`[…]` で終わらないフォルダ名)、同じラベルが別のフォルダにある、といった誤りを
  保存前に拒否します。
- `vision check` は必要なら学習してから、**分類器が自分の学習用画像を取り違えないか**を確認します。取り違えた学習用画像は
  名前を挙げて警告します(学習用画像どうしが見分けられていない = 本番でも取り違えうる)。警告だけで、終了コードは 0 です。
- シナリオの実行中に取り違えが見つかった場合も、シナリオの終わりに同じ警告が出ます。
- MCP からの使い方は [MCP サーバー](../tools/mcp_server_ja.md) を参照してください。

## 例

```swift
select("#settings_camera").imageIs("[Camera Icon]")
```

## 注意点

- 学習用画像が無い、または `label` を含むラベルの学習用画像が無いときは、待たずに失敗します。`label` が空・空白・括弧だけのときも失敗します。
- 失敗の文言には、分類されたラベルと確信度が出ます。
- バリアントの run での失敗には、ラベルのフォルダにそのバリアントで撮った画像(`*-variant-<名前>.png`)があるかどうかも出ます。無いときは `ft_capture_element` の `variant` で撮って追加し、あるときは撮らずに画面の崩れを確認します。

### Link
- [index](../../index_ja.md)
