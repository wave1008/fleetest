# 状態を持つフェイクサーバー(fake)

[in English](fake.md)

本物のサーバーの代わりに応答するフェイクサーバーを、シナリオの中に書きます。フェイクは状態を持てるので、「カートに商品を
追加すると、カートの一覧にその商品が表示される」のような、複数のリクエストが関係する動作もテストできます。

フェイクを使うのは、指定したパスへのリクエストだけです。**指定したパスへのリクエストは、本物のサーバーには一切送られません。**
そのため、本物のサーバーが正しく動くかどうかは、このテストではわかりません。1つのリクエストの応答だけを変えたいときは、
[`stub`](stub_ja.md) を使います。

使うには、compose.yaml のサービスに `x-fleetest-stub: true` を書きます([書き方](stub_ja.md#準備))。決済サービスのように、
テスト環境に本物を用意できないサーバーの場合は、代わりに `x-fleetest-fakes` を書きます
([本物のサーバーが無い場合](#本物のサーバーが無い場合))。iOS Simulator と Android Emulator で使えます。

## 関数

| 関数 | 説明 |
|---|---|
| `fake(paths, state:, name:) { f in … }` | `paths` へのリクエストに応答するフェイクを作ります。戻り値は `Fake` です。 |
| `f.on(request) { request, state in … }` | リクエストごとの応答を定義します。`fake` のブロックの中に書きます。 |

宣言:

```swift
fake(_ paths: String..., state: State, name: String? = nil) { f in … } -> Fake<State>
f.on(_ request: String) { request, state in ServerResponse }
```

| 引数 | 説明 |
|---|---|
| `paths` | フェイクを使うパス。複数指定できます。末尾に `*` を付けると、その前の部分で始まるすべてのパスが対象になります。メソッドとクエリ(`?`)は書けません |
| `state` | 状態の初期値。自分で定義した構造体(`struct`)などを渡します。クラス(`class`)は使えません |
| `name` | ログに表示する名前。省略すると `state` の型名になります |
| `request`(`f.on`) | メソッドとパス。`"POST /api/v1/cart"` のように、間に空白を入れて書きます。`paths` に含まれるパスを指定します。`*` は末尾だけに書けます |

`f.on` のブロックには、届いたリクエスト(`request`)と現在の状態(`state`)が渡されます。`state` を書き換えると、次の
リクエストに反映されます。ブロックの戻り値がアプリへの応答になります。リクエスト・応答・JSON の書き方は
[`stub` のブロック](stub_ja.md#本物の応答を加工する)と同じです。ただし、`request.forward()` は使えません。

戻り値の `Fake` では、次のことができます。

| プロパティ・関数 | 説明 |
|---|---|
| `state` | 現在の状態を読みます。書き換えても反映されません |
| `update { … }` | 状態を書き換えます。ブロックの中では `$0` が状態です |
| `isEnabled` | フェイクが有効なら `true` です。[`fakes: false`](#本物のサーバーに切り替えて実行する) で無効にしたときは `false` です |

パスの途中に ID が入る場合は、末尾に `*` を付けて指定し、`request.pathComponents` で見分けます。`*` は `/` を含む部分にも
一致します。

```swift
// POST /v1/payments/{id}/refund
f.on("POST /v1/payments/*") { request, state in
    guard request.pathComponents.last == "refund" else { return .status(404) }
    let id = request.pathComponents[2]      // ["v1", "payments", "pay_1", "refund"]
    return .json(["id": id, "status": "refunded"])
}
```

## 例

カートのフェイクを作ります。商品の追加と削除ができ、一覧にはその時点のカートの中身を返します。

```swift
struct Shop {
    var cart: [String: Int] = [:]
}

let shop = fake("/api/v1/cart*", state: Shop()) { f in
    f.on("GET /api/v1/cart") { request, state in
        .json(["items": state.cart.map { ["productId": $0.key, "quantity": $0.value] as [String: Any] }])
    }
    f.on("POST /api/v1/cart") { request, state in
        state.cart[request.json["productId"].string, default: 0] += request.json["quantity"].int
        return .status(204)
    }
    f.on("DELETE /api/v1/cart/*") { request, state in
        state.cart[request.pathComponents.last ?? ""] = nil
        return .status(204)
    }
}

launchApp()
tap("#btn_add_to_cart")
exist("カートに追加しました")
shop.state.cart.count.thisIs(1)     // サーバーに届いた内容を検証する

shop.update { $0.cart = [:] }       // 別の端末でカートを空にされた状態を作る
tap("#tab_cart")
exist("カートは空です")
```

## 応答の決まり方

リクエストが届くと、次のように応答します。

- **`f.on` が1つだけ一致する場合**は、その `f.on` の応答を返します。
- **複数の `f.on` が一致する場合**は、より具体的なものを使います。パス全体が一致するものを優先し、次に、`*` の前の部分が長い
  ものを優先します。書いた順番は関係ありません。
- **どの `f.on` も一致しない場合**は、ステータス 501 を返し、シナリオを失敗にします。ただし、WebView のページが送る CORS の
  確認(`OPTIONS`)には、`f.on` が無くても許可を返します。
- **`fake` に指定していないパスの場合**は、本物のサーバーが応答します。

同じリクエストに `stub` と `fake` の両方が一致するときは、`stub` を使います。書いた順番は関係ありません。これを利用すると、
フェイクを使いながら、1回だけ失敗させることができます。

```swift
stub("POST /api/v1/cart", status: 503, times: 1)   // 1回目だけ失敗させる。2回目からは fake が応える
```

`times` はリクエストの回数です。アプリが同じリクエストを自動で送り直す場合は、`times` の代わりに、確認した後で `clearStubs()` を
呼んでください。

`stub` のブロックで `request.forward()` を呼ぶと、フェイクの応答が返ります。`stub` に `delaySeconds` だけを指定した
場合も、フェイクの応答が遅れて返ります。

次のように書くと、`fake` の行でシナリオが失敗します。

- 2つの `fake` に、重なるパスを指定した
- `f.on` を1つも書いていない
- 同じリクエストの `f.on` を2回書いた
- `paths` に含まれないパスを `f.on` に指定した
- `paths` にメソッドかクエリを書いた

## 状態が残る期間

- 状態は、シナリオが終わるまで残ります。途中でアプリを再起動しても、`clearAppData()` でアプリのデータを消しても残るので、
  「アプリを再起動してもカートの中身が残っている」といった確認ができます。
- 次のシナリオは、`state` に指定した初期値から始まります。
- 複数のデバイスで並列に実行しても、状態はデバイスごとに分かれています。
- リクエストが同時に届いた場合も1つずつ処理するので、数え間違いは起きません。

## 本物のサーバーが無い場合

決済サービスのように、テスト環境に本物を用意できないサーバーは、compose.yaml のトップレベルに `x-fleetest-fakes` を書いて、
フェイクだけで動かします。サービスの名前と、fleetest が使うアドレスを指定します。名前は、fleetest のログとエラーに表示されます。
`fake` では、これまでと同じようにパスだけを指定します。

```yaml
services:
  api:
    x-fleetest-stub: true
    image: example/api:latest
    ports: ["127.0.0.1:8080:8080"]

x-fleetest-fakes:
  payment: "127.0.0.1:9090"
```

`payment` のコンテナは起動しません。指定したアドレスで fleetest がリクエストを受け取ります。アプリの接続先を、ビルドの設定で次の URL に
変更してください。

| 実行先 | 接続先 |
|---|---|
| iOS Simulator | `http://127.0.0.1:9090` |
| Android Emulator | `http://10.0.2.2:9090` |

`stub` にも `fake` にも一致しないリクエストには、ステータス 502 を返し、警告を表示します。警告が出るのは、
`stub`・`fake`・`recordRequests()` のどれかを使ったシナリオだけです。`stub` のブロックで `request.forward()` を
使えるのは、`fake` にも指定したパスだけです。それ以外のパスでは、送り先のサーバーが無いので、シナリオが失敗します。

次の例では、決済が承認されるまで待つ画面をテストします。このアプリは、決済を登録した後、承認されるまで決済の状態を
繰り返し問い合わせます。

```swift
import FTDSL

struct Payment {
    var amounts: [String: Int] = [:]
    var approved = false
}

@TestClass
class 決済の承認を待って注文が完了すること {

    @Test("承認されるまで待ち、承認されると完了画面になる")
    func S0010() {
        scenario {
            scene(1, "承認を待ってから完了する") {
                let payment = fake("/v1/payments*", state: Payment()) { f in
                    // 決済を登録する(まだ承認されていない)
                    f.on("POST /v1/payments") { request, state in
                        let id = "pay_\(state.amounts.count + 1)"
                        state.amounts[id] = request.json["amount"].int
                        return .json(["id": id, "status": "pending"], status: 201)
                    }
                    // 状態の問い合わせに答える
                    f.on("GET /v1/payments/*") { request, state in
                        let id = request.pathComponents.last ?? ""
                        guard state.amounts[id] != nil else { return .status(404) }
                        return .json(["id": id, "status": state.approved ? "approved" : "pending"])
                    }
                }

                condition {
                    launchApp()
                    tap("#btn_checkout")
                }.action {
                    tap("#btn_pay")
                }.expectation {
                    exist("承認を待っています")
                    payment.state.amounts.count.thisIs(1)      // 登録は1回だけ
                }.action {
                    payment.update { $0.approved = true }      // 決済が承認された状態にする
                }.expectation {
                    exist("ご注文ありがとうございました", waitSeconds: 10)
                }
            }
        }
    }
}
```

`payment` は `action` と `expectation` でも使うので、`condition` の前で宣言しています。

## 本物のサーバーに切り替えて実行する

実行プロファイルに `"fakes": false` を書くと、`fake` がすべて無効になり、同じシナリオを本物のサーバーで実行できます。1回だけ
切り替えるときは、`--set` で指定します。

```sh
fleetest run --profile <実行プロファイル> --set fakes=false
```

フェイクの応答が本物と違っていても、フェイクを使ったテストではわかりません。定期的に本物のサーバーでも実行して、
違いが無いか確認することをおすすめします。

`x-fleetest-fakes` で用意したアドレスには本物のサーバーが無いので、`fake` を無効にすると 502 が返ります。このアドレスを使う
シナリオは、`fakes: false` で実行する対象から外してください。

`fake` を無効にすると、`shop.state` と `shop.update` は使えず、その行でシナリオが失敗します。フェイクでも本物でも実行する
シナリオでは、結果を画面で確認するか、状態を使う行を `if shop.isEnabled` の中に書きます。

```swift
if shop.isEnabled {
    shop.state.cart.count.thisIs(1)
}
```

## ログの見方

フェイクが応答すると、ログに `↳ [FAKE] Shop POST /api/v1/cart → 200` のような行が表示されます。詳しくは
[`stub` のログの見方](stub_ja.md#ログの見方)を参照してください。

## 注意点

- **フェイクを使ったパスでは、本物のサーバーをテストしていません。** 本物のサーバーの応答が変わっても、テストは成功します。
  `fakes: false` での実行と組み合わせてください。
- **指定したパスへのリクエストには、すべて `f.on` が必要です。** 1つでも足りないと、シナリオが失敗します。`fake` には、必要な
  パスだけを指定してください。
- **リクエストが送られる操作より前に書いてください。** 後に書くと、それまでのリクエストには本物のサーバーが応答します。
  リクエストが1回も届かなかったフェイクがあると、警告が表示されます。シナリオは失敗になりません。
- **dry-run では、`state` は初期値のままです。** リクエストが届かないためです。`shop.state.orders[0]` のように空の配列から要素を
  読むと、その行でシナリオが異常終了します。`orders.first` や `orders.count` を使ってください。
- **`clearStubs()` を呼んでも、`fake` は無効になりません。** `fake` とその状態は、シナリオが終わるまで残ります。
- **状態は次のシナリオに引き継がれません。** 必要な状態は、シナリオごとに `state` の初期値か `update` で用意してください。
- **`fakes: false` で実行すると、`state` と `update` を使う行は失敗します。** `if shop.isEnabled` の中に書いてください。
- **ブロックの中では、`tap` や `exist` などのコマンドを使えません。** 状態は、ブロックの引数 `state` で読み書きします
  (`shop.state` と `shop.update` は使えません)。ブロックの処理が30秒を超えたとき、エラーが起きたとき、本文が 8 MiB を
  超えたときは、シナリオが失敗します。
- **キャッシュがあると、リクエストが送られないことがあります。** WebView や画像のキャッシュが影響する場合は、`clearAppData()` で
  キャッシュを消してからテストしてください。
- **使えるデバイスと通信の種類は、`stub` と同じです。** 実機・HTTPS・外部のサーバーには使えません。また、シナリオが終わると
  アプリを終了します。詳しくは [`stub` の注意点](stub_ja.md#注意点)を参照してください。

### Link
- [index](../../index_ja.md)
