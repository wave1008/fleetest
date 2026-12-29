# 型付きセレクタ(Sel)

[in English](typed_selector.md)

セレクタ式はただの文字列なので、綴りを誤ってもコンパイラでは検出できず、実行時の構文検証に頼ることに
なります。`Sel` は、同じセレクタを型付きで書けるようにしたものです。文字列版を置き換えるものではなく、
**どちらも**使えます。

## 例

```swift
tap(.id("login_btn"))                            // #login_btn
tap(.id("login_btn").or(.text("ログイン")))        // #login_btn||ログイン
tap(.id("list").find(.type(.cell).nth(2)))       // #list >> .cell[2]
tap(.text("通知").right(.switch))                 // 通知:rightSwitch
exist(.type(.button).text("保存", .contains))     // .button&&textContains=保存
tap(.type(.button).not(.text("キャンセル")))         // .button&&text!=キャンセル
```

対象のセレクタを引数に取るコマンドには、すべて `String` 版と `Sel` 版のオーバーロードがあります。
どちらで書いても構いません。内部で組み立てられるロケータは同じなので、実行・レポート・
自己修復の挙動は変わりません。

## 語彙

- `.id(_)`、`.text(_)`、`.value(_)`、`.placeholder(_)` —— いずれも第2引数 `mode` に、`.exact`(既定)/ `.contains` / `.startsWith` / `.endsWith` / `.matches` の
  どれかを指定できます(省略可)。
  ほかに `.type(_)`、`.checked(_)`、`.enabled(_)`、`.nth(_)`(1から数える序数)があります。
- `.or(_)`(和集合)と `.find(_)`(子孫へのスコープ)で、複数のセレクタを組み合わせます。
- `.not(_)` で、条件に合う要素を除外します。文字列記法の `属性!=値` / `!値` に当たります。文字列版と同じく、
  否定だけの条件では使えず、実行前に失敗します。`.type(.button).not(.text("キャンセル"))` のように、**肯定の条件と組み合わせてください。**
  引数に `.or(_)` が含まれるときは、**そのすべての節**が除外されます。
  除外の照合に使うのは属性(id・テキスト・値・型など)だけなので、引数に `nth`・`right` / `left` / `above` / `below`・`find` を使うと実行前に失敗します。
- 相対: `.right(_)`、`.left(_)`、`.above(_)`、`.below(_)`。文字列版の相対セレクタと同じく、
  `matching:`(フィルタ)と `nth:`(近い順の序数)を指定できます(どちらも省略可)。
- 型名: `.button`、`.staticText`、`.textField`、`.secureTextField`、`.switch` と、
  エイリアスの `.input`(入力欄・検索欄と、Web ページの複数行の欄)と `.widget`(`.input` に button・staticText・switch・checkBox を加えたもの)があります。ほかに、
  OS によってはツリーに出ない `.cell`、`.image`、`.clickable` もあります(エイリアスではなく実際の型名です)。
  ここに無い型は `.custom("...")` で書きます。

フィルタ系メソッド(`.text`、`.type`、`.nth` など)は、常に**現在の対象**に適用されます。相対
セレクタ(`.right(_)` など)より前に書けば基準に、後に書けば見つかった候補に適用されます。

## 注意点

- 綴り誤り(`.buton`)は `Sel` では**コンパイルエラー**になります。文字列版の `"buton"` は、
  実行時に構文エラーになればよいほうで、警告なしにただのラベルとして扱われることもあります。
- **`scrollFrame:` に指定できるのは文字列だけ**です。他の引数に `Sel` を使えるコマンドでも、
  この引数には使えません。
- **#id のある要素は型で絞りません**(`.collectionView#pager_main` ではなく `#pager_main`)。iOS では同じ要素が、XCUITest ブリッジ(MCP の `ft_*` ツールが常に使う)と inapp-boost モードで別の型になることがあります(SwiftUI の `TabView(.page)` は XCUITest では `collectionView`、inapp-boost では `other`)。型で絞ると、MCP では成功するのに、本番の run では何にも一致しないことになります。同じ id が複数の要素に一致するときは、`[n]` か祖先で選びます。
- エージェントがシナリオを作成するときは、
  **既定で文字列版のコードを出力します**。`Sel` は、自分でコードを書くときに型付きの書き方を好む人のための選択肢です。

セレクタの記法全体については[セレクタ式](./selector_expression_ja.md)を参照してください。

### Link
- [index](../../index_ja.md)
