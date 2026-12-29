# describeCommand, procedure, beforeEach, afterEach, beforeAll, afterAll, setUpDevice, tearDownDevice

[in English](descriptors.md)

ステップをレポート上でまとめたり、任意の Swift のコードを1ステップとして記録したり、テストの前後の処理を
書いたりするためのコマンドと関数です。

## 関数

| 関数 | 説明 |
|---|---|
| `describeCommand("説明")` | 次のステップの実行ログ・レポートの表示を、渡した文字列に置き換えます(そのステップの `//` コメントより優先されます)。実行時に決まる値(ループの変数など)を説明に入れるときに使います。後にステップが無ければ、この説明だけが1行で表示されます。`condition` / `action` / `expectation` の外に書いても、何も表示されません。詳しくは [テストコードの構造](../testclass/testcode_structure_ja.md) を参照してください。 |
| `procedure("説明") { ... }` | 一連の手順に名前を付けて1つにまとめます。ブロックの中でコマンドを呼べます。実行ログとレポートでは、中のステップを折りたたみ、最後に手順の名前を1行で表示します。失敗したときは、その場で手順の名前の行に ❌ と理由を表示します(失敗したコマンドは結果 JSON に残ります)。throw するとシナリオが失敗します。`group` は廃止したので、代わりに `procedure` を使ってください。 |
| `func beforeEach()` | テストクラスに定義すると、各 `@Test` の前に自動実行されます。 |
| `func beforeAll()` | テストクラスに定義すると、**1回の run × 1クラスで1回だけ**、全デバイスを通じて、そのクラスのどのシナリオよりも前に自動実行されます(順序は `beforeAll()` → `setUpDevice()` → `beforeEach()` → 本体 → `afterEach()`)。そのクラスのシナリオを割り当てられた他のデバイスは、`beforeAll()` が終わるまで待ちます。用意した値は [`writeRunMemo` / `readRunMemo`](memo_ja.md) で他のシナリオへ渡します。 |
| `func setUpDevice()` | テストクラスに定義すると、**1回の run × 1デバイス × 1クラスで最大1回**、そのデバイスに割り当てられたそのクラスの最初のシナリオで、`beforeEach()` の前に自動実行されます。デバイスごとの準備に使います。run メモは読めますが([`readRunMemo`](memo_ja.md))、書けません。 |
| `func afterEach()` | テストクラスに定義すると、各 `@Test` の後に自動実行されます。**失敗後でも実行されます**。 |
| `func tearDownDevice()` | テストクラスに定義すると、**そのデバイスがその run のシナリオをすべて終えた後**に1回だけ自動実行されます(そのデバイスでそのクラスのシナリオが1本でも実行された場合)。`setUpDevice()` で準備したものの片付けに使います。 |
| `func afterAll()` | テストクラスに定義すると、**1回の run × 1クラスで1回だけ**、run の全デバイスの処理が終わった後(各デバイスの `tearDownDevice()` の後)に、専用のプロセスで自動実行されます。その run でそのクラスのシナリオが1本でも実行されたときだけ実行されます。`beforeAll()` の成否に関わらず実行されるので、run 全体の片付け(作ったテストデータの削除など)に使います。run メモは読めます。中断した run では実行されません。結果は実行ログとレポートに残りますが、テストの合否には影響しません。 |

## 例

```swift
@TestClass
class ログインフロー {
    func beforeEach() {
        irregularHandler("#promo_modal", dismiss: "#btn_promo_close")
    }

    func afterEach() {
        terminateApp()
    }

    @Test("正しい認証情報でログインできる")
    func S0010() {
        scenario {
            procedure("API 経由でアカウントを投入する") {
                let response = httpRequest("https://api.example.com/test-accounts", method: "POST",
                                           body: #"{"email":"user@example.com"}"#)
                response.status.thisIs(201)
            }
            scene(1, "ログインする") {
                action {
                    launchApp()
                    type("#email", "user@example.com")
                    type("#password", account("[account1].password"))
                    tap("#login_btn")
                }.expectation {
                    exist("#welcome_text")
                }
            }
        }
    }
}
```

## 注意点

- **前のステップが失敗した後に実行したくない処理は、`procedure { }` の中に書きます。** `action { }` / `expectation { }` などシーンのブロックに直接書いた
  通常の Swift コードは、前のステップが失敗していてもスキップされずに実行されます。`procedure { }` の中のコードだけは、前のステップが失敗していれば実行されません
  (中で throw すると、コマンドの失敗と同じようにシナリオが中断します)。
- `beforeAll()` はそのクラスの最初のシナリオのプロセスの中で実行されるため、中で設定したインスタンスのプロパティは他のシナリオからは見えません。値の受け渡しには `writeRunMemo` / `readRunMemo` を使ってください。他のデバイスが `beforeAll()` を待つ時間は、シナリオの所要時間にもタイムアウトにも含めません。`beforeAll()` が失敗したとき(または開始後にプロセスが異常終了したとき)は再試行せず、その run では、そのクラスの残りのシナリオを実行しないまま失敗として記録します。`beforeAll()` を実行するはずのシナリオが、その開始前に終わった場合(アプリが起動できないなど)は、別のデバイスが引き継いで実行します。run が複数のマシンに分かれる場合は、マシンごとに1回実行されます。
- `setUpDevice()` は、そのデバイスでのそのクラスの最初のシナリオのプロセスの中で実行されるため、**中で設定したインスタンスのプロパティは他のシナリオからは見えません**。値を渡すには、`beforeAll()` の中で `writeRunMemo` を使って書き、`readRunMemo` で読んでください(`setUpDevice()` では run メモに書けません)。`setUpDevice()` が失敗すると、同じデバイスでは、同じクラスの残りのシナリオは実行されずに失敗として記録されます。同じ run の中で再試行もされません。
- `afterEach()` は `@Test` が失敗した後でも実行されます。アプリの終了など、成否に関わらず
  必要な片付けに使ってください。
- `tearDownDevice()` は専用のプロセスで実行されます。run メモは読めます。`setUpDevice()` が失敗していても実行されますが、デバイスが途中で使えなくなった場合や run を中断した場合は実行されません。結果は run のログとレポートに残りますが、テストの合否には影響しません。
- `@Deleted("理由")` と `@Draft("理由")` は `@TestClass` または `@Test` に付けて、それぞれ削除済み・
  作業中であることを示します。どちらも一括実行(全件・フォルダ・クラス名指定)からは除外され、
  シナリオの ID を完全一致で指定したときだけ実行できます。アノテーションの一覧は
  [テストクラスの作成](../testclass/creating_testclass_ja.md) を参照してください。
- 手順の説明は scene の題名に書きます。

### Link
- [index](../../index_ja.md)
