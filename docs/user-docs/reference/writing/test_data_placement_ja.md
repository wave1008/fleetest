# テストデータの置き方

[in English](test_data_placement.md)

マシンが1台でも、デバイスが複数あれば、テストは各デバイスに分かれて並列に実行され、実行される順番も決まっていません。

複数のマシンで run を実行すると、さらに `beforeAll()` と [compose.yaml のサーバー](services_ja.md)が
**マシンごとに1組**に分かれます。全マシンが1台の共有サーバーに接続する構成にもできますが、その場合は、すべてのマシンが同じデータベースを同時に操作します。
[run メモ](../commands/memo_ja.md)は run ごとに1つで、マシンをまたいで共有されます(`--fleet` の run は除きます。`--split` の有無にかかわらず、マシンごとに別になります)。
どちらの構成でも同じシナリオが成功するように、次の3つの規則に従って書きます。

## 規則

1. **他のテストが作ったデータに頼らないようにします。** テストで書き換えるデータは、そのテストの `beforeEach()` や `condition` で用意します。
   アカウントはそのテスト専用のものを使い、データには一意な名前を付けて、自分が作ったものだけを書き換えます
   (例外は [`@RunInOrder`](../testclass/creating_testclass_ja.md#クラスのテストを1か所でまたは順番に実行するrunonsinglemachine--runonsingledevice--runinorder) のクラスで、順番に値を渡せます)。
2. **マシン単位の準備(`run-setup.sh` と `beforeAll()`)は、何度実行しても、同時に実行しても問題が起きないように書きます。** 「無ければ作る」処理は問題ありませんが、
   「全部消して入れ直す」処理は書かないでください。共有サーバー全体を初期状態に戻したいときは、1回の run に1回だけ、[`@RunHooks`](../testclass/creating_testclass_ja.md#run-全体の準備と片付けrunhooks--beforerun--afterrun) のクラスの `beforeRun()` で行います
   (CI の前の工程など、fleetest の外で run の前に行ってもかまいません)。ただし、`beforeRun()` で初期化すると、同じサーバーを同時に使っている別の run のデータも消えてしまいます。
3. **片付け(`afterEach()`・`afterAll()`・`run-teardown.sh`)が実行されることを、合否の前提にしません。** 自分が作ったものだけを消し、
   片付けが実行されずにデータが残っても、合否に影響しないようにします。

カウンターなど、どうしても1つの値をテスト間で共有する必要があるときは、排他制御をします。軽い処理なら [run 全体のロック](../commands/run_lock_ja.md)を使い、重い処理や run をまたぐ場合はテスト用サーバーの DB で排他します。

名前付きボリュームは run をまたいで残ります。前の run のデータが残っているものとして、テストごとに、自分が使うデータを用意してください。

## 例

テストごとにキーを分けた `accounts.json`(書式は[テストデータ・アカウント](../commands/dataset_ja.md))。

```json
{
  "[order_S0010]": { "id": "order-s0010@example.com", "password": "..." },
  "[order_S0020]": { "id": "order-s0020@example.com", "password": "..." }
}
```

```swift
type("#login_id", account("[order_S0010].id"))
```

テストが作るデータの一意な名前:

```swift
let itemName = "order-" + UUID().uuidString.prefix(8)
```

データを用意する手段は[テストデータ・アカウント](../commands/dataset_ja.md)と [http_request](../commands/http_request_ja.md) を参照してください。

`--broadcast` と、`--split` の無い `--fleet` では、同じテストが複数のデバイスで同時に実行されるので、テストごとにアカウントを分けていても競合します。

## 順番や1つのまとまりが必要なとき

それでも決まった順番で実行する必要があるときは、まず1つの `@Test` にまとめることを検討します。それができないときだけ、
クラスに [`@RunInOrder`](../testclass/creating_testclass_ja.md#クラスのテストを1か所でまたは順番に実行するrunonsinglemachine--runonsingledevice--runinorder)(順番に実行する)・`@RunOnSingleDevice`(同時に実行しない)・`@RunOnSingleMachine`(1台のマシンにまとめる)を付けます。

## 注意点

- テストで書き換えるデータは、そのテスト専用のアカウントと一意な名前を使って、テストの中で用意します。値を順番に渡せるのは `@RunInOrder` のクラスだけです。
- `run-setup.sh` と `beforeAll()` は、何度実行しても、同時に実行しても問題が起きないように書きます(「全部消して入れ直す」と、共有サーバーでは他のマシンのデータも消えます)。run 全体で1回だけ行う処理は `beforeRun()` に書きます。
- 片付けが実行されることを、合否の前提にしません。片付けでは、自分が作ったものだけを消します。

### Link
- [index](../../index_ja.md)
