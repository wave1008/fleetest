# メモ(writeMemo, readMemo, clearMemo, memoTextAs, writeRunMemo, readRunMemo, clearRunMemo, runMemoTextAs, currentVariant)

[in English](memo.md)

テストの手順の間や、テストの間で値を受け渡します。`@Test` は1本ずつ別のプロセスで動くので、Swift の変数の値は他のテストに引き継がれません。メモは2種類あります。

- **メモ**(`writeMemo` など)は、**テスト関数の中**(`beforeEach()`・本体・`afterEach()`)だけで使えます。同じテストの中で、ある手順から別の手順に値を引き継ぐときに使います。
- **run メモ**(`writeRunMemo` など)は、デバイスやマシンが違っても、**run のすべてのシナリオ**で共有されます。他のテストに値を渡すときに使います。

`fleetest run` の1回の実行(拡張では「実行」1回)が、1つの run です。実行プロファイルに複数のマシンのデバイスを並べた場合も1つの run なので、run メモは全マシンで共有されます。

## 関数

| 関数 | 説明 |
|---|---|
| `writeMemo(key, text)` | キーの履歴に `text` を追記します(このテストの中だけ)。 |
| `readMemo(key) -> String` | このテストの中でキーに書いた**最後の値**を返します。無ければ `""`(失敗にはしません。ステップに注記 `memo-key-not-found` が付きます)。 |
| `clearMemo()` | このテストのメモをすべて消します。 |
| `element.memoTextAs(key)` | 取得した要素のテキスト(ラベル → 値の順で、空でない最初のもの)を書き、要素を返します。要素を取得できていなければ失敗します。 |
| `string.memoTextAs(key)` | 文字列を書き、その文字列を返します。 |
| `writeRunMemo(key, text)` | run メモのキーの履歴に `text` を追記します。 |
| `readRunMemo(key) -> String` | run メモのキーの**最後の値**を返します。無ければ `""`(失敗にはしません。ステップに注記 `run-memo-key-not-found` が付きます)。 |
| `clearRunMemo()` | run メモをすべて消します。 |
| `element.runMemoTextAs(key)` | 取得した要素のテキストを run メモへ書き、要素を返します。要素を取得できていなければ失敗します。 |
| `string.runMemoTextAs(key)` | 文字列を run メモへ書き、その文字列を返します。 |
| `currentVariant` | このシナリオを実行している実行プロファイルの[バリアント](../project/run_profile_ja.md#バリアント)の名前(`String?`。バリアントの無い run では `nil`)。run メモは全バリアントで共有されるので、値を分けたいときは、この名前をキーに含めます: `writeRunMemo("cart-\(currentVariant ?? "base")", text)`。 |

## 共有の範囲

### メモ(`writeMemo` など)

- 共有されるのは、1つのテスト関数の中だけです。`beforeEach()`・本体・`afterEach()` で共有され、次のテストは空のメモから始まります。他のシナリオには渡されません。

### run メモ(`writeRunMemo` など)

- run メモは run の中のすべてのシナリオで共有されます(デバイスやマシンが違っても同じです)。run を始めるたびに初期化され、前の run の値は残りません。
- `fleetest run --target` で同じプロジェクトの複数の実行プロファイル(たとえば Android と iOS)を1回で実行すると、すべてのプロファイルで1つの run メモを共有します。プロファイルごとに値を分けたいときは、キーに OS の名前などを含めます(`ios { }` / `android { }` の中でキーを決めます)。
- おすすめの使い方は、**[`@RunHooks`](../testclass/creating_testclass_ja.md#run-全体の準備と片付けrunhooks--beforerun--afterrun) を付けたクラスの `beforeRun()` で `writeRunMemo` を使って値を書き、各テストで `readRunMemo` を使って読む**方法です。
- シナリオが読めるのは、**そのシナリオが始まった時点の run メモ**と、そのシナリオ自身が書いた値です。テストの実行中に別のシナリオが書いた値は読めません。
- `afterRun()` では、run メモを読めますが、書けません。各テストの値を合算した1行を run の最後に残すには、各テストで合算用のキーに値を書き、`afterRun()` でそのキーを読みます。複数のシナリオが同じキーを更新するときは、`withRunLock` の中で書いてください。
- **書き込みは排他されません。** 排他が必要な場合は、[run 全体のロック](run_lock_ja.md)を使います。

## 例

```swift
import FTDSL

@RunHooks
class RunSetup {
    func beforeRun() {
        writeRunMemo("shop", data("[shop1].name"))
    }
}

@TestClass
class OrderFlow {
    @Test("レシートに店名が出る")
    func S0010() {
        scenario {
            scene(1, "確認する") {
                expectation {
                    select("#receipt_shop").textIs(readRunMemo("shop"))
                }
            }
        }
    }

    @Test("メモで同じテストの中の値を持ち越す")
    func S0020() {
        scenario {
            scene(1, "覚える") {
                action {
                    select("#order_no").memoTextAs("orderNo")
                }
            }
            scene(2, "確認する") {
                expectation {
                    select("#receipt_order_no").textIs(readMemo("orderNo"))
                }
            }
        }
    }
}
```

## 注意点

- **入力欄に `memoTextAs` / `runMemoTextAs` を使うと、`textIs` と同じ読み方をするので、入力した文字ではなく placeholder がメモに書かれることがあります。** 入力欄の中身をメモに書くときは、`.value`(`String?`。[取得した要素の値を読む](reading_values_ja.md))を文字列にして `writeMemo` で書き、`readMemo` の値を `thisIs` で確認します(React Native で観測)。
- **dry-run では `beforeRun()` が実行されないので、`readRunMemo` は空の文字列を返します。** 値が空でないことを `readRunMemo(…).thisIsNotEmpty()` で確認していても、dry-run では失敗せず、✅ になります。値を使った検証でも、実際の比較は行われません。run メモを使う手順は、run を実行して確認してください([dry-run](../running/dry_run_ja.md))。

### Link
- [index](../../index_ja.md)
