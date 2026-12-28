# テストクラスの作成

[in English](creating_testclass.md)

テストシナリオは、1つ以上の `@Test` メソッドを持つ `@TestClass` を記述した Swift ファイルです。
このページではファイルの置き場所と、最小限必要な形を説明します。

## ファイルの置き場所

`TestProjects/<プロジェクト>/scenarios/` 配下に `.swift` ファイルを置きます(サブフォルダも可。
例: `scenarios/Login/`)。`swift build`(または任意の `fleetest run`)を実行すると新しいファイルは
自動で発見されます。登録の手続きは不要です。

## 最小の例

```swift
import FTDSL

@TestClass                                      // 対象アプリは実行プロファイルが決める
class ログインテスト {

    @Test("正しいメールとパスワードでログインできる")
    func S0010() {
        scenario {
            scene(1, "ログインする") {
                condition {
                    launchApp()
                }.action {
                    type("#email", "test@example.com")
                    type("#password", account("[user1].password"))
                    tap("#login_btn||ログイン")
                }.expectation {
                    exist("#welcome_text||ようこそ")
                }
            }
        }
    }
}
```

値は `dataset/accounts.json` に置きます([テストデータ・アカウント](../commands/dataset_ja.md))。

- `import FTDSL` が必要です。
- `@TestClass` がクラスに付けるマーカーです。**`@TestClass` に `app:` は書けません** —— 対象アプリは
  実行プロファイル(アプリプロファイル → 実行中 platform の `ios.app`/`android.app`)から
  解決されます。これにより、同じシナリオを iOS と Android で別々の bundle ID のアプリに対して
  実行できます(プロファイルを使わない実行では `--app-id` で指定します)。`@TestClass(platform: "ios")`(または `"android"`)は、そのクラスが特定の OS
  でしか意味を持たないときだけ付けます。宣言した OS を回さない実行では、失敗ではなく
  skipped(対象外)として記録されます。
- `@Test("説明")` がテストメソッドに付けるマーカーです。**メソッド名は `S0010`、`S0020`、…**
  という **10 刻み**の命名慣習です(後から途中にステップを差し込んでもリネームは必要ありません)。
  レポート・`--scenario`・CI などで使われるシナリオ ID は `クラス名.メソッド名` です。
- 本体は `scenario { scene(n, "題") { condition { }.action { }.expectation { } } }` の形です
  —— 各ブロックの意味とチェーンの仕方は[コードの構造](./testcode_structure_ja.md)を参照してください。
- コマンド(`tap`、`type`、`exist` など)は**同期・非 throw の自由関数**です。`try`/`await`
  もクロージャ引数(`{ it in }`)も不要で、暗黙にカレントの実行コンテキストへ作用します。

## beforeEach / afterEach

```swift
@TestClass
class ログインテスト {
    func beforeEach() {
        irregularHandler("#promo_modal", dismiss: "#btn_promo_close")
    }
    func afterEach() {
        // 失敗しても必ず走らせたい後処理
    }

    @Test("...")
    func S0010() { scenario { /* ... */ } }
}
```

`beforeEach()` と `afterEach()` は、クラス内の各 `@Test` の前後で自動実行されます。
**`afterEach()` は失敗後でも実行される**ため、シナリオが途中で中断してもスキップされては
困る後処理をここに置きます。
ライフサイクル関数は引数を取らず、`async` / `throws` を付けられません(付けると呼ばれず、
マクロがコンパイル時に警告を出します)。

`func beforeAll()`(任意)は、**1回の run × 1クラスで1回だけ**(マシンをまたぐ run ではマシンごとに1回)、そのクラスのどのシナリオよりも前に
(どのデバイスでも)自動実行されます。クラス単位の準備(そのクラスのテストデータの作成など。`writeRunMemo` で書いた値は共有されます。
[メモ](../commands/memo_ja.md))に使います。マシンをまたぐ run では別のマシンの `beforeAll()` が書いた値を上書きすることがあるため、アプリやマシンが作る値を `beforeAll()` から渡すのは `@RunOnSingleMachine` を付けたクラスだけにします。run 全体で1回だけ行う準備は
[`beforeRun()`](#run-全体の準備と片付けrunhooks--beforerun--afterrun) に書きます。そのクラスのシナリオを受け取った他のデバイスは終わるまで待ちます。
失敗すると、その run のそのクラスの残りのシナリオは実行されずに失敗として記録されます。

`func afterAll()`(任意)は、**1回の run × 1クラスで1回だけ**(マシンをまたぐ run ではマシンごとに1回)、run の全デバイスの仕事が終わった後に
専用のプロセスで自動実行されます。`beforeAll()` で作ったテストデータの削除のような、run 全体の片付けに使います。
`beforeAll()` の成否に関わらず走り、run メモを読めます。中断した run では走りません。

`func setUpDevice()`(任意)は、**1回の run × 1デバイス × 1クラスで高々1回**、そのデバイスに
配られたそのクラスの最初のシナリオの `beforeEach()` の前に自動実行されます。テストごとに繰り返したく
ない、デバイスごとに必要な準備(アプリの言語切り替えなど)に使います。シナリオは1本ずつ別プロセスなので、ここで設定した
インスタンスのプロパティはその最初のシナリオからしか見えません。`setUpDevice()` では run メモに書けません(読むだけです)。
値の受け渡しは、`@RunOnSingleMachine` を付けたクラスの `beforeAll()` で `writeRunMemo` に書くか、run 全体の値なら `beforeRun()` に書いてください([メモ](../commands/memo_ja.md))。

`func tearDownDevice()`(任意)は、**そのデバイスがその run のシナリオをすべて終えた後**に、そのデバイスで
そのクラスのシナリオが1本でも走っていれば**1回だけ**自動実行されます。`setUpDevice()` で用意したものの片付けに
使います(`setUpDevice()` が失敗していても走ります)。デバイスが途中で使えなくなった場合や、run を中断した場合は
走りません。結果は run のログとレポートに残りますが、テストの合否には数えません。

## run 全体の準備と片付け(@RunHooks / beforeRun / afterRun)

`beforeAll()` はクラスごとに(複数のマシンにまたがる run ではマシンごとに)走ります。**run 全体で1回だけ**、どのマシンのどのシナリオよりも前に、
またすべての仕事が終わった後に行いたいこと(全マシンが共有するサーバーの初期化、全テストが読む値の用意など)は、`@RunHooks` を付けたクラスに書きます。

```swift
import FTDSL   // 必須: 無いと、別ファイルに切り出したクラスが `unknown attribute 'RunHooks'` で失敗します

@RunHooks
class RunWide {
    func beforeRun() {
        let response = httpRequest("https://test-server.example.com/login")
        response.status.thisIs(200)
        writeRunMemo("token", response.text)
    }

    func afterRun() {
        // 最終の run メモを読めます(書くことはできません)
        let response = httpRequest("https://test-server.example.com/cleanup?token=\(readRunMemo("token"))")
        response.status.thisIs(200)
    }
}
```

- `beforeRun()` と `afterRun()` は、どちらか片方だけでも書けます。引数なし・`async` でも `throws` でもない形(`func beforeRun()`)だけで、それ以外はコンパイルエラーです。`@RunHooks` のクラスは**プロジェクトに1つだけ**です(2つ以上だと run の開始前に
  エラーになります。dry-run も同じです)。同じクラスを `@TestClass` にすることはできません。
- **走る場所と回数**: **1回の run × 1プロジェクトで1回**、fleetest を起動したマシンで走ります(`run --runner <マシン>` ではランナー機)。
  複数のマシンにまたがる run でも1回です。どのマシンで走ったかを示す1行が run のログに出ます。`beforeRun()` は、どのマシンでもシナリオが始まる前に終わります。
  **デバッグ実行・プロファイルなしの run・dry-run では走りません**(dry-run は `beforeAll()` は走らせ、`beforeRun()` / `afterRun()` は走らせません)。 `fleetest run --profile ...`・`fleetest api run --profile ...`・MCP `ft_run_scenario` の毎回の呼び出しでは走ります。
  それぞれ別のプロセスで走るので、**`beforeRun()` から `afterRun()` へクラスの `var` で値は渡せません**。run メモを使います。
  `beforeRun()` が走らないとき、そのキーを `readRunMemo` で読むと `""` が返ります(失敗にはなりません)。読んだ直後に `readRunMemo("token").thisIsNotEmpty()` のように確認してください。**dry-run は `beforeRun()` を走らせないので、このガードも dry-run では効かず(✅ になる)、値の検証も比べられません。run メモに頼る手順は run で確認します。**
- **使えるもの**: run メモ(`writeRunMemo` / `readRunMemo`。`beforeRun()` で書いた値は全テストが最初の行から読めます)・`httpRequest`・`data()` / `account()`・`wait`・値の検証(`thisIs` など)。
  `httpRequest` は、宛先が走ったマシンの `allowedDomains` に入っていないと拒否されます(→ [サンドボックス](../../security/sandbox_ja.md)。例のように `response.status` を確認します)。
  **デバイスを操作するコマンドは失敗になります**(エラーにコマンド名が出ます)。**compose.yaml のサーバーには届きません**(マシンごとにあるため)。
  宛先の許可(`allowedDomains`)とデータセットのマシンごとの上書きは**走ったマシンの設定**で、テストを走らせるマシンのものとは違うことがあります。
- **`beforeRun()` が失敗すると run は止まります**: シナリオは1本も流れず、終了コード 1 で終わり、理由が run の結果に残ります(失敗したテストとしては記録しません)。`--target` で複数のプロジェクトを回すときは、失敗したプロジェクトのシナリオだけが止まり、他のプロジェクトは続きます(終了コードは 1。JUnit には失敗したプロジェクトごとに `beforeRun` の失敗のテストケースが付きます)。
- **結果を報告せずにプロセスを終えると失敗です**: シナリオ・`beforeRun()`・`afterRun()` が結果を報告する前にプロセスを終わらせると(`exit()` を呼んだ等)、終了コードが 0 でも失敗になります。動かしたまま残すプロセスの出力は、ファイルか `/dev/null` へ向けてください。シナリオの終了後に標準出力へ書くと、そのプロセスが終了することがあります。
- **時間の上限**: `beforeRun()` と `afterRun()` は、run のプロファイルの `scenarioTimeout`(プロファイルのうち最も長いもの。`@Test(scenarioTimeout:)` は数えません)で打ち切られ、失敗として数えます。
- **`afterRun()` は走れたら走ります**: 全マシンの仕事(各 `afterAll()` を含む)が終わった後に、`beforeRun()` が失敗していても・テストが失敗していても走るので、
  途中まで作った分を片付けられます(赤の run でも走ります)。**run を中断したとき・どこかのマシンの run が異常終了したときは走りません**(「afterRun did not run: ...」と1行出ます)。ssh で届かず始まらなかったマシンは、異常終了に数えません。
  結果は run のログとレポートに残りますが、テストの合否には数えません。片付けを合否の前提にしないでください。
- **run で使った値を最後に記録に残すには**、`afterRun()` で `readRunMemo("キー")` を呼びます。読んだ値がステップの行(`readRunMemo "キー" → "値"`)として
  run のログとレポートに残ります。記録を残すためだけの値の検証(`thisIsNotEmpty` など)を重ねる必要はありません。
- **シナリオが0本の run と `--fleet` の run は対象外です**: シナリオが1本も走らない run では走りません。`@RunHooks` があるプロジェクトの `--fleet` は開始時に拒否されます。
- **MCP**: `ft_run_scenario` も1回の run なので、呼び出しのたびに `beforeRun()` と `afterRun()` が1回ずつ走ります(`beforeRun()` で書いた値は呼び出しごとに新しくなります)。run メモは呼び出しごとに、空から(またはその呼び出しの `beforeRun()` が書いた値から)始まり、その呼び出しのシナリオ間で共有されます。同じ MCP サーバーで同時に走る別の呼び出しとは run メモが別々なのに、[run 全体のロック](../commands/memo_ja.md)は同じプロジェクトどうしで共有され、`beforeRun()` / `afterRun()` はロックで守られません(別の呼び出しの排他ロックの中の状態を片付けうる)。
- **共有サーバーを初期化する `beforeRun()` は、同じサーバーを同時に使っている別の run(別のターミナル・拡張・MCP)を壊すことがあります。** 別に走っている run は守られません。
- **`run-setup.sh` / `run-teardown.sh` との順序**: 1台のマシンの run では、`run-setup.sh` が終わってから、最初のシナリオの直前に `beforeRun()` が走ります。`afterRun()` はテストと `afterAll()` の後に走り、その後に `run-teardown.sh` が走ります。
  マシンをまたぐ run では、`beforeRun()` は他のマシンが準備している間に走るので、各マシンの `run-setup.sh` との前後は決まっていません。`afterRun()` は全マシンの `run-teardown.sh` が終わった後に走ります。

使い分け:

| | `beforeRun()` / `afterRun()` | `beforeAll()` / `afterAll()` | `setUpDevice()` / `tearDownDevice()` | `run-setup.sh` / `run-teardown.sh` |
|---|---|---|---|---|
| 回数 | 1回の run × プロジェクトで1回 | 1回の run × クラスで1回(複数マシンの run ではマシンごと) | 1回の run × デバイス × クラスで1回 | マシンごとに1回 |
| 走る場所 | fleetest を起動したマシン(`run --runner` ではランナー機) | そのクラスのシナリオが走る各マシン | そのデバイス | 各マシン |
| デバイスのコマンド | 使えない | 使える | 使える | 使えない(スクリプト) |
| compose.yaml のサーバー | 届かない | 届く | 届く | サーバーの起動の前後(→ [サーバー](../writing/services_ja.md)) |
| 向いていること | 全マシンが共有するサーバー・run メモの値の用意 | アプリやそのマシンのサーバーが必要なクラス単位の準備 | デバイスごとの準備(言語・権限) | マシンごとの準備 |

## クラスのテストを1か所で・順番に流す(@RunOnSingleMachine / @RunOnSingleDevice / @RunInOrder)

既定では、クラスのテストは run のデバイス(複数のマシンにまたがることもあります)へ分かれて並列に走り、順番も決まっていません。
テストが互いに独立していれば、これが最も速く、何も付ける必要はありません。**どうしても必要なときだけ**、クラスに次のどれか1つを付けます
(`@TestClass` とは別の行に書きます。理由の文(例: `@RunInOrder("注文の流れ")`)は3つとも省略できます)。

```swift
@RunInOrder("注文の流れ")
@TestClass
class 注文フロー {
    @Test("カートに入れる")
    @Order(10)
    func S0010() { scenario { /* ... */ } }

    @Test("注文を確定する")
    @Order(20)
    func S0020() { scenario { /* ... */ } }

    @Test("注文履歴に出る")
    @Order(30)
    func S0030() { scenario { /* ... */ } }
}
```

| | `@RunOnSingleMachine` | `@RunOnSingleDevice` | `@RunInOrder` |
|---|---|---|---|
| 流す場所 | 1台のマシン | 1台のデバイス | 1台のデバイス |
| クラスの中 | 並列(そのマシンのデバイスへ分かれる) | 1本ずつ。他のクラスを挟まない | 1本ずつ。他のクラスを挟まない |
| 順番 | 決まっていない | 決まっていない(順番に頼れない) | `@Order` の順(保証される) |
| 失敗の後 | 続ける | 続ける | 残りは実行されず、失敗として記録される |
| `--failed` | 落ちたテストだけ | 落ちたテストだけ | クラスの最初から |

- **`@RunOnSingleMachine`** は、クラスのテストをすべて同じマシンに寄せます。別のマシンのテストからは、`beforeAll()` で作ったデータも、
  そのマシンの compose.yaml のサーバーのデータも見えません。同じものを見せたいクラス(例: `beforeAll()` が compose.yaml の
  サーバーに作ったデータを全テストが読む)に付けます。マシンの間で負荷を分けられなくなります。1台のマシンだけで回すなら効果はありません。
- **`@RunOnSingleDevice`** は、クラスのテストを1台のデバイスで1本ずつ流します。そのクラスの並列が無くなるので、同時に走るとぶつかるテストだけに使います。
  **まず別のアカウントで分けられないかを考え、分けられないときに付けます**(例: サーバー全体の設定を切り替えるテストなど、アカウントで分けられない共有のもの)。
  順番は決まっていません(テストどうしが結果に頼ってはいけません)。防げるのは**そのクラスの中の**同時実行だけで、
  同じアカウントを別のクラスも使えばぶつかります(シナリオごとに別のアカウントを使ってください)。
- **`@RunInOrder`** は、1台のデバイスで `@Order` の順に流します。並列化を妨げ、途中で失敗すると残りは実行されず、
  再テストもクラスの最初からになります。必要な場合だけ使ってください。**まず、1つの `@Test` にまとめられないかを考えます**。クラスのテストは1台のデバイスで順に走るので、後のテストが `launchApp()` / `clearAppData()` をしなければ、前のテストが残したアプリの画面の状態がそのまま次のテストに持ち越されます([表示条件と、実行プロファイルで `landscape` にした向き](../project/run_profile_ja.md#注意点)も、テストの間は戻しません)。

この例のような流れは、ふつうは1つの `@Test` にまとめます。分けるのは、長すぎて途中の失敗を分けて見たいときなどです。

`@Order(n)` は `@Test` のメソッドに付ける順番です。`@RunInOrder` のクラスでは**すべての `@Test` に必須**で、値は整数をそのまま書きます
(10, 20, 30 のように飛び番でかまいません。定数名や式は使えません)。同じクラスで同じ値は使えません。`@RunInOrder` の無いクラスに付けるとコンパイルエラーです。

寄せる先(どのマシン・デバイスか)はコードに書けません。クラスの最初の1本を受け取ったマシン・デバイスに寄ります。複数のマシンに分かれる run では、寄せた先が実行ログに1行出ます。
デバイスに寄せた(`@RunOnSingleDevice` / `@RunInOrder`)クラスのデバイスが途中で切れたら、復帰を待ってそのテストを流し直します。
復帰できなかったときは、残りのテストを他のデバイスへ移さず失敗として記録します。

**エラーになる場合**

- 3つの属性を2つ以上同時に付けた、または `@TestClass` の無いクラスや `@Test` のメソッドに付けた(コンパイルエラー)。
- `@Order` を `@RunInOrder` の無いクラスで使った、`@RunInOrder` のクラスに `@Order` の無い `@Test` がある、`@Order` の値が重複している、`@Order` に整数ではなく定数名や式を書いた(コンパイルエラー)。
  `@Order` を `@Test` の無いメソッドやメソッド以外に付けた場合もコンパイルエラーです。`@Draft` / `@Deleted` のテストにも `@Order` は必要で、実行からは外れ、「先頭から連続」はそれを除いた並びで数えます。
- `@RunOnSingleDevice` / `@RunInOrder` のクラスで、テストの OS の宣言(`@TestClass(platform:)` / `@Test(platform:)`)がそろっていない
  (全部が未宣言か、全部が同じ OS でなければなりません。コンパイルエラー)。`@Test(platform: nil)` は書かないのと同じ扱いです。
- `@RunInOrder` のクラスを、クラス全体か先頭から連続した範囲以外の形で選んだ(`--scenario` で途中の1本だけを流す、拡張のツリーからの途中の1本のデバッグ実行、など。run の開始時に拒否されます)。
  途中のテストを確認するときは、クラスごと流します(MCP の `ft_run_scenario` ではクラス名だけを id に渡します。クラスのテストは `@Order` の順に走り、テストが `launchApp()` / `clearAppData()` をしない限りアプリの状態は次のテストへ持ち越されます)。書きかけの後ろのテストには `@Draft` を付けておきます。
- [レスポンス計測](../running/response_measurement_ja.md)の run に `@RunInOrder` のクラスがある(run の開始時に拒否されます)。
- 両方の OS のテストを持つ `@RunOnSingleMachine` のクラスで、両方の OS のデバイスを持つマシンが無い(run の開始時に拒否されます。
  `@TestClass(platform:)` でクラスを OS ごとに分けるか、1台のマシンに両方の OS のデバイスをそろえます)。

`--broadcast` と、複数のマシンで同じものを流す実行(`--split` の無い `--fleet`。[リモート実行](../../fleet/remote_runners_ja.md)参照)では、この属性は効きません(クラスが複数のデバイス・マシンで走ります)。
`--broadcast` ではそのことを示す1行が出ます。`--fleet` では出ません。
テストデータの置き方は[テストデータの置き方](../writing/test_data_placement_ja.md)、メモの共有は[メモ](../commands/memo_ja.md)(run メモは、`--split` の無い `--fleet` を除き、マシンをまたいで共有されます)を参照してください。

## 条件に合うデバイスだけで走らせる(@RequiresDevice / @ExcludesDevice)

折りたたみ端末が必要なテストや、物理端末でしか意味のないテストは、その条件を宣言できます。fleetest は条件に合うデバイスにだけ配るので、
合わないデバイスで走らせてから対象外と分かる、ということがなくなります。クラス・`@Test`・その両方に付けられます(両方あれば両方が効きます)。
属性の無いテストはこれまでどおりです。

```swift
@TestClass
@RequiresDevice(.foldable)
class FoldLayout { /* ... */ }

@TestClass
class Checkout {
    @Test("ウォレットで決済する")
    @RequiresDevice(.physical, .minOS(ios: "18"))
    @ExcludesDevice(.model("iPhone SE*"))
    func S0010() { scenario { /* ... */ } }
}
```

- **`@RequiresDevice(...)`** は並べた条件を**全部**満たすデバイス、**`@ExcludesDevice(...)`** は**どれか1つ**に合うデバイスを外します(`@RequiresDevice` より優先)。
- 条件: `.foldable`(fleetest が開閉を操作できるデバイス = iPhone Duo の Simulator・折りたためる Android の Emulator)・`.physical`・`.virtual`・
  `.homeButton`(`appSwitcher()` が使えないデバイス = ホームボタンのある iPhone。Android と iPad は該当しません)・
  `.minOS(ios: "18")` / `.minOS(android: "15")`・`.model("iPhone 1*")`・`.os("iOS 27*")`。`.model` / `.os` はセレクタと同じ `*` と `||` のパターンで、
  `.os` は OS 名から書きます(`"27*"` ではなく `"iOS 27*"`)。
  `.iosMode(.inappBoost)` / `.iosMode(.xcuitest)` は iOS のデバイスを動かすモード(実行プロファイルの `iosMode` の `inapp-boost` / `xcuitest`)の条件です。Android のデバイスは制約しません。
  実機で inapp-boost モードを使えずに xcuitest モードで動いたデバイスは xcuitest として扱います。MCP の `ft_run_scenario` は、`profile` を渡せば iOS をプロファイルのモードで、渡さなければ xcuitest モードで動かします。
- `.minOS(ios:)` と `.minOS(android:)` は別の条件で、それぞれ自分の OS の台だけを制約します。`.minOS(android: "13")` だけを書いても iOS の台は外れず、`.minOS(ios: "27")` だけを書いても Android の台は外れません(両 OS の下限を1つの `@RequiresDevice` に並べて書けます)。OS を絞るときは `.os`(`.os("Android *")` / `.os("iOS *")`)を併せて書きます。
- 条件はリテラルで書きます。変数・誤ったパターン・OS 名の無い `.os`・矛盾する条件・空の並びはコンパイルエラーです。
  `@RunInOrder` / `@RunOnSingleDevice` / `@RunOnSingleMachine` のクラスの `@Test` 単位の宣言もコンパイルエラーです(クラスに書きます)。
- fleetest は配る前に各デバイスの性質を読みます。プロファイルの台数より少なく準備するときは、条件の組ごとに合うデバイスを1台残します。
  シナリオの一覧が出る前にデバイスを外すことになる run は、ソースにこれらの属性があれば一覧が出るまで待ちます。
- 合うデバイスが無く、run が使う**全デバイスが読めた**ときは、そのテストを対象外(skipped)として記録し、サマリに `N scenario(s) had no matching device` と出します。
  run が使うデバイスに読めないものが1台でもあれば失敗にし、デバイスごとの事実を添えます。
- `--broadcast` では合うデバイスの全部で走ります。`afterAll()` と `@RunInOrder` / `@RunOnSingleDevice` のクラスも合うデバイスで走ります。
- 複数のマシンにまたがる run では、各マシンが自分のデバイスを読みます。読みに失敗したマシンのデバイスは「読めなかった」と数え、ログに1行出します。
  どのマシンも引き受けられないテストは `Skipped N scenario(s): no device of this run matches …` とデバイスごとの理由をログに出して飛ばします(OS が合わないテストと同じく、ログだけで結果には書きません)。
- MCP の `ft_run_scenario` はプロファイルの中から合うデバイスを選び、クラスの中の対象外のテスト名を伝え、読めないデバイスがあればエラーにします。

## 未完成・廃止のマーク

- `@Draft("理由")` は未完成(実装中)であることを示すマークです。一覧には「作業中」として
  残りますが、全実行・フォルダ実行・クラス名指定の一括実行からは除外されます(完全一致 ID
  の明示指定では実行できます)。
- `@Deleted("理由")` は論理削除であることを示す同種のマークです(一括実行から除外・完全一致
  ID では実行可)。コードはファイルに残るので、アノテーションを外すだけで復活します。

どちらもクラス、あるいは個々の `@Test` メソッドに付けられます。

## 注意点

- `@RunOnSingleMachine` はマシン間で負荷を分けられなくなります。`beforeAll()` やデータを1つにまとめたいときだけ使い、寄せる先はコードに書けません(最初の1本を受け取ったマシンに寄ります)。
- `@RunOnSingleDevice` はそのクラスの並列が無くなり、順番も決まっていません。防げるのはそのクラスの中の同時実行だけで、同じアカウントを別のクラスも使えばぶつかります。
- `@RequiresDevice` / `@ExcludesDevice` はアプリを起動せずに各デバイスの性質を読みます。接続していない iOS の物理端末は最後に見えたときの OS を返し、折りたためる Android の物理端末は `.foldable` に数えません(開閉の操作は Simulator / Emulator だけ)。Android Emulator の機種名は `avdmanager` の機種定義から読むので、`avdmanager` が失敗すると読めません。実行プロファイルの外のデバイスを探す機能と `.tag(...)` の条件はまだありません。
- 実行プロファイルを使わず `--serial` / `--port` でデバイスを指定したときも、デバイスから読める性質が宣言に合わないシナリオは対象外として飛ばします。`--serial` の Android と、`--port` の iOS の物理端末では OS の版や機種名も読みます。`--port` の iOS Simulator で読むのは、OS と物理端末・仮想デバイスの別だけです。iOS のモードはどの場合も読めません。読めない条件は確認せずに実行し、そのことを ⚠️ の1行で知らせます。ネットワーク越しにつないだ端末(Wi-Fi の adb などの `host:port`)は、Emulator かどうかを端末に問い合わせて(`ro.kernel.qemu`)見分けます。これを申告しない仮想デバイスは物理端末として扱い、答えない端末は確認せずに実行します。dry-run は飛ばさずに全部のシナリオを検査します。
- `@RunInOrder` は並列化を妨げ、失敗すると残りは実行されず、再テストもクラスの最初からになります。まず1つの `@Test` にまとめられないかを考え、`@Order` は全テストに必須(整数・重複不可)で、選べるのはクラス全体か先頭から連続した範囲だけです。後のテストが `launchApp()` / `clearAppData()` をしなければ、アプリの画面の状態はテストの間で持ち越されます。
- `beforeRun()` / `afterRun()` はデバッグ実行・プロファイルなしの run・dry-run では走らず、クラスの `var` では値を渡し合えません(別のプロセス)。run メモを使います。
- `beforeRun()` はデバイスも compose.yaml のサーバーも使えず、宛先の許可とデータセットの上書きは走ったマシンのものです。マシンごとの準備は `run-setup.sh` / `beforeAll()` に置きます。
- `afterRun()` はテストが失敗した run でも走ります(中断・異常終了では走らず、合否にも数えません)。合否の前提にしないでください。`@RunHooks` があるプロジェクトの `--fleet` は拒否されます。
- 共有サーバーを初期化する `beforeRun()` は、同じサーバーを同時に使う別の run を壊すことがあります(MCP は `ft_run_scenario` の呼び出しごとに `beforeRun()` が走ります)。他の run が動いていても壊れない形で書きます。
- `.minOS(ios:)` / `.minOS(android:)` は自分の OS の台だけを制約します。`.minOS(android: "13")` だけを書いても iOS の台で走ります。OS を絞るときは `.os("Android *")` / `.os("iOS *")` を併せて書きます。

### Link
- [index](../../index_ja.md)
