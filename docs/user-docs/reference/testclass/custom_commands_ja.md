# 独自コマンド

[in English](custom_commands.md)

組み込みの DSL コマンドだけでは足りない、自分のアプリ固有の繰り返し手順(ログイン・共通の前提条件・
[`gesture`](../commands/gestures_ja.md) で組み立てた独自のマルチタッチジェスチャなど)は、`scenarios/`
配下に**通常の Swift 関数**として書きます。

```swift
func login(user: String, password: String) {
    type("#login_email", user)
    type("#login_password", password)
    tap("#btn_login")
    exist("#home_title")
}
```

`scene` の中から他のステップと同じように呼び出せます:

```swift
scene(1, "ログイン") {
    action {
        login(user: account("[user1].id"), password: account("[user1].password"))
    }
}
```

共有してよい値はプロジェクトの `dataset/accounts.json` に、パスワードはこの Mac の `~/.config/fleetest/dataset/<プロジェクト名>/accounts.json` に置きます([テストデータ・アカウント](../commands/dataset_ja.md))。

## コマンドの一覧に載せる(`@FTCommand`)

上のような通常の関数はそのまま動きますが、コマンドの一覧には載りません。MCP サーバー(`ft_dsl_commands`)や
`fleetest-scenario` スキルを使ってシナリオを書くエージェントは、その関数があることを知る手段が無いため、
再利用せずに同じ手順を書き直してしまうことがあります。`@FTCommand("説明")` を付けると、
コマンドの一覧に載ります:

```swift
@FTCommand("メールとパスワードでログインし、ホーム画面まで進む")
func login(user: String, password: String) {
    type("#login_email", user)
    type("#login_password", password)
    tap("#btn_login")
    exist("#home_title")
}
```

`fleetest api dsl-commands --project <name>` と MCP ツール `ft_dsl_commands` は、
この関数を組み込みコマンドと並べて、`[project: ファイル:行]` 付きで一覧に出します。MCP ツールには `project:` を渡します
(省略すると、唯一のプロジェクト → マシン設定の既定プロジェクト → `project1` の順で決まり、決まらなければ組み込みコマンドだけを返します)。
新しいシナリオを書くエージェントには、似た手順を自分で書かずに、この関数を優先して使うよう案内されます。
自分のアプリで「ログイン済み」が何を意味するかなど、チームの取り決めが関数に含まれているためです。

`@FTCommand` は目印であり、コードは何も生成しません。付けても付けなくても関数の挙動は
まったく同じで、一覧に載って見つけやすくなるだけです。

一覧に載るのは関数の名前・呼び出し方・説明文・ファイルと行番号だけで、関数の中身は載りません。
一覧は、MCP サーバーがこの Mac のシナリオのソースを読んで作り、接続している AIアシスタントにだけ返します
(ネットワークに公開されるわけではありません)。一覧に載っても、MCP から実行できるようにはなりません
(下の「規則」の `ft_batch` を参照)。説明文は AIアシスタントに渡るので、何をする関数かだけを書いてください。

### `extension FTElement` のメソッド

取得した要素を対象にするヘルパーは、`FTElement` の extension のメソッドとして書くと、
組み込みの `.textIs(...)` などと同じように、メソッドチェーンでつなげて呼び出せます:

```swift
extension FTElement {
    @FTCommand("この要素をタップし、次の要素が現れることを確認する")
    @discardableResult
    func tapAndConfirm(_ next: String) -> FTElement {
        tap()
        return exist(next)
    }
}
```

```swift
select("#btn_add_to_cart").tapAndConfirm("#txt_cart_badge")
```

コマンドの一覧では、このようなメソッドに目印が付きます。そのため、単独の関数としてではなく、
`select(...).tapAndConfirm(...)` の形で呼び出すものだと分かります。

## 規則

- `@FTCommand` を付けられるのは**トップレベルの関数**、または**`extension` の中のメソッド**
  (多くは `extension FTElement { }` ブロック)だけです。`class` や `struct` の中のメソッドに
  付けると、コンパイルエラーになります。トップレベルの関数として書くか、extension へ移してください。
- 引数には、空でない文字列リテラルを1つ書きます: `@FTCommand("何をするか")`。
- 組み込みの DSL コマンドと同じ名前(`tap`・`type` など)を付けると、一覧に警告が出ます。
  どちらを指しているのか分からなくなるので、別の名前を付けてください。
- `private`/`fileprivate` を付けた `@FTCommand` 関数は、別のシナリオファイルから呼べない
  ため、コマンドとして**一覧に載りません**。代わりに、その関数名を挙げた警告が一覧に付きます。
  他のシナリオファイルからも使いたいときはアクセス修飾子を外し、そのファイルの中だけで使う
  ときは `@FTCommand` を外してください。
- レポートや実行ログに出るのは、ヘルパーの中の個々のコマンドです(ヘルパーの名前は出ません)。
  失敗したときに表示されるのも、ヘルパーの中のコマンドの行です。
- 一覧はヘルパーを**表示するだけ**で、実行はしません。`ft_batch`(シナリオを保存せずに DSL の
  1行ずつを直接実行する MCP ツール)が実行できるのは組み込みのコマンドだけです。
  `@FTCommand` の関数はシナリオの `.swift` ファイルに書いてください。

### Link
- [index](../../index_ja.md)
