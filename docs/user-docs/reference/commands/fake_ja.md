# 状態を持つフェイクサーバー(fake)

[in English](fake.md)

本物のサーバーの代わりに応答するフェイクサーバーを、シナリオの中に書きます。フェイクは状態を持てるので、「支払いを登録すると、
その支払いの状態を問い合わせられる」のような、複数のリクエストが関係する動作もテストできます。

使い方は2つあります。

- **[本物のサーバーが無い場合](#本物のサーバーが無い場合)**: 決済サービスのように、テスト環境に本物を用意できないサーバーを、フェイクだけで
  動かします。
- **[本物のサーバーの一部を置き換える場合](#応用-本物のサーバーの一部をフェイクに置き換える)**: 本物のサーバーを使いながら、指定したパスだけを
  フェイクにします。

1つのリクエストの応答だけを変えたいときは、[`stub`](stub_ja.md) を使います([使い分け](stub_ja.md#使い分け))。

### フェイクが使える条件

次の条件をすべて満たすときに使えます。

| 項目 | 使える | 使えない |
|---|---|---|
| デバイス | iOS Simulator、fleetest が起動した Android Emulator | 実機。自分で起動した Emulator では、使えないことがあります |
| 通信 | アプリが `http://` で送る HTTP/1.x のリクエストと、`ws://` でつなぐ WebSocket(WebView のページの通信も含む) | アプリの `https://` と `wss://` の通信、HTTP/2 だけを使う通信(gRPC など) |
| 送り先 | compose.yaml に書いたアドレス(`x-fleetest-fakes`、または `x-fleetest-stub: true` を書いたサービス) | compose.yaml に書いていないサーバー |
| 実行プロファイル | `fakes` を書いていない、または `true` | [`"fakes": false`](#本物のサーバーに切り替えて実行する) |

使えないデバイスで実行したときや、compose.yaml に必要な設定を書いていないときは、`fake` の行でシナリオが失敗します。一方、`https://` や
HTTP/2 だけの通信、または対象外の送り先の場合は、`fake` の行では失敗しません。リクエストが1回も届かなかったという警告が表示されるので、
アプリの接続先を確認してください。

アプリの接続先が `https://` のサーバーでも、テスト用のビルドで接続先を `http://`(WebSocket は `ws://`)のアドレスに変更できれば使えます。アプリが `http://` の通信を許可していない場合は、
テスト用のビルドで許可してください(Android は `android:usesCleartextTraffic` またはネットワークセキュリティ設定、iOS は `NSAllowsLocalNetworking`)。

実機を含む実行プロファイルで実行するときは、テストに `@ExcludesDevice(.physical)` を付けると、実機では実行されません。

### 本物のサーバーが無い場合

compose.yaml のトップレベルに `x-fleetest-fakes` を書き、サービスの名前と、fleetest が使うアドレスを指定します。名前は、fleetest の
ログとエラーに表示されます。

```yaml
x-fleetest-fakes:
  payment: "127.0.0.1:9090"
```

コンテナは起動しません。指定したアドレスで、fleetest がリクエストを受け取ります。アプリの接続先を、ビルドの設定で次の URL に変更してください。

| 実行先 | 接続先 |
|---|---|
| iOS Simulator | `http://127.0.0.1:9090` |
| Android Emulator | `http://10.0.2.2:9090` |

フェイクは、`fleetest run`・VS Code 拡張・MCP の `ft_start_run` で実行するときは、そのまま使えます。`ft_run_scenario` などでシナリオを1つだけ
実行するときは、先に `fleetest services up` を実行してください。

`fake` に指定していないパスへのリクエストには、ステータス 502 を返します。`stub`・`fake`・`recordRequests()` のどれかを使った
シナリオでは、警告も表示します。

## 関数

| 関数 | 説明 |
|---|---|
| `fake(paths, state:, name:) { f in … }` | `paths` へのリクエストに応答するフェイクを作ります。戻り値は `Fake` です。 |
| `f.on(request) { request, state in … }` | リクエストごとの応答を定義します。`fake` のブロックの中に書きます。 |
| `f.onConnect(path) { request, state in … }` | WebSocket で接続したときに送るメッセージを定義します。[WebSocket に応答する](#websocket-に応答する)を参照してください。 |
| `f.onMessage(path) { message, state in … }` | WebSocket でアプリから届いたメッセージへの返事を定義します。 |

宣言:

```swift
fake(_ paths: String..., state: State, name: String? = nil) { f in … } -> Fake<State>
f.on(_ request: String) { request, state in ServerResponse }
f.onConnect(_ path: String) { request, state in [ServerMessage] }
f.onMessage(_ path: String) { message, state in [ServerMessage] }
```

| 引数 | 説明 |
|---|---|
| `paths` | フェイクを使うパス。複数指定できます。末尾に `*` を付けると、その前の部分で始まるすべてのパスが対象になります。メソッドとクエリ(`?`)は書けません |
| `state` | 状態の初期値。自分で定義した構造体(`struct`)などを渡します。クラス(`class`)は使えません |
| `name` | ログに表示する名前。省略すると `state` の型名になります |
| `request`(`f.on`) | メソッドとパス。`"POST /api/v1/cart"` のように、間に空白を入れて書きます。`paths` に含まれるパスを指定します。`*` は末尾だけに書けます |

`f.on` のブロックには、届いたリクエスト(`request`)と現在の状態(`state`)が渡されます。`state` を書き換えると、次の
リクエストに反映されます。ブロックの戻り値がアプリへの応答になります。リクエスト・応答・JSON の書き方は
[`stub` のブロック](stub_ja.md#本物の応答を加工する)と同じです。ただし、`f.on` のブロックでは `request.forward()` は使えません。

戻り値の `Fake` では、次のことができます。

| プロパティ・関数 | 説明 |
|---|---|
| `state` | 現在の状態を読みます。書き換えても反映されません |
| `update { … }` | 状態を書き換えます。ブロックの中では `$0` が状態です |
| `send(message, to:, waitSeconds:)` | WebSocket で接続しているアプリに、メッセージを送ります |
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

次の例では、決済が承認されるまで待つ画面をテストします。このアプリは、決済を登録した後、承認されるまで決済の状態を
繰り返し問い合わせます。シナリオには、決済サービスのフェイクを書きます。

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

`fake` には、フェイクが応答するパス(`/v1/payments*`)と、状態の初期値(`Payment()`)を渡します。リクエストごとの応答は、`f.on` で定義します。

## 応答の決まり方

リクエストが届くと、次のように応答します。

- **`f.on` が1つだけ一致する場合**は、その `f.on` の応答を返します。
- **複数の `f.on` が一致する場合**は、より具体的なものを使います。パス全体が一致するものを優先し、次に、`*` の前の部分が長い
  ものを優先します。書いた順番は関係ありません。
- **どの `f.on` も一致しない場合**は、ステータス 501 を返し、シナリオを失敗にします。ただし、WebView のページが送る CORS の
  確認(`OPTIONS`)には、`f.on` が無くても許可を返します。

次のように書くと、`fake` の行でシナリオが失敗します。

- 2つの `fake` に、重なるパスを指定した
- `f.on`・`f.onConnect`・`f.onMessage` を1つも書いていない
- 同じリクエストの `f.on`、または同じパスの `f.onConnect`・`f.onMessage` を2回書いた
- `paths` に含まれないパスを、これらに指定した
- `paths` にメソッドかクエリを書いた
- `state` にクラス(`class`)を渡した

## 状態が残る期間

- 状態は、シナリオが終わるまで残ります。途中でアプリを再起動しても、`clearAppData()` でアプリのデータを消しても残るので、
  「アプリを再起動してもカートの中身が残っている」といった確認ができます。
- 次のシナリオは、`state` に指定した初期値から始まります。
- 複数のデバイスで並列に実行しても、状態はデバイスごとに分かれています。
- リクエストが同時に届いた場合も1つずつ処理するので、数え間違いは起きません。

## WebSocket に応答する

チャットや通知のように、サーバーからもメッセージを送る通信(WebSocket)にも、フェイクで応答できます。次の例では、チャットの画面を
テストします。

```swift
struct Chat { var received: [String] = [] }

let chat = fake("/ws/chat", state: Chat()) { f in
    // アプリが接続したときに送るメッセージ
    f.onConnect("/ws/chat") { request, state in
        [.json(["type": "welcome"])]
    }
    // アプリから届いたメッセージへの返事
    f.onMessage("/ws/chat") { message, state in
        let text = message.json["text"].string
        state.received.append(text)
        return [.json(["type": "message", "from": "サポート", "text": "「\(text)」を受け付けました"])]
    }
}

condition {
    launchApp()
    tap("#btn_chat")
}.action {
    type("#input_message", "こんにちは")
    tap("#btn_send")
}.expectation {
    exist("「こんにちは」を受け付けました")
    chat.state.received.count.thisIs(1)
}.action {
    chat.send(.json(["type": "message", "from": "サポート", "text": "担当者が入室しました"]))
}.expectation {
    exist("担当者が入室しました")
}
```

`f.onConnect` と `f.onMessage` は、アプリに送るメッセージを配列で返します。何も送らない場合は `[]` を返します。どちらか一方だけでも
使えますが、`f.onMessage` を書いていないパスにアプリがメッセージを送ると、シナリオが失敗します。パスには、メソッドとクエリ(`?`)を書きません。
末尾には `*` を使えます。

**送るメッセージ**

| 書き方 | 説明 |
|---|---|
| `.json(値)` | JSON を文字列のメッセージとして送ります |
| `.text("…")` | 文字列のメッセージを送ります |
| `.data(Data)` | バイナリのメッセージを送ります |
| `.close` | 接続を正常に閉じます。配列の最後に書きます |
| `.disconnect` | 接続を突然切ります。通信が途切れたときの再接続をテストできます。配列の最後に書きます |

**届いたメッセージ(`message`)**

| プロパティ | 説明 |
|---|---|
| `json`・`text`・`data` | メッセージの内容 |
| `isText` | 文字列のメッセージなら `true`、バイナリのメッセージなら `false` |
| `request` | 接続したときのリクエスト。パス・クエリ・ヘッダを読めます |

`chat.send(…)` は、シナリオの好きなときにメッセージを送ります。`f.onConnect` と `f.onMessage` のブロックの中では使えません。

- アプリがまだ接続していない場合は、接続するまで待ちます。5秒待っても接続しなければ、シナリオが失敗します。待つ時間は `waitSeconds:` で変更できます。
- 接続していても、アプリがメッセージを受け取らず、送信できなかった場合は、シナリオが失敗します。
- 複数の接続がある場合は、すべてに送ります。一部の接続にだけ送れなかった場合は、シナリオを失敗にせず、ログに残します。パスで絞り込むときは `to: "/ws/chat"` のように指定します。
- 通知のように、送った後に画面が変わるまで時間がかかる場合は、`exist(…, waitSeconds: 10)` のように待つ時間を延ばしてください。

サーバーに接続できない場面をテストするときは、`stub("GET /ws/chat", status: 503)` のように、`stub` を組み合わせます。

## 応用: 本物のサーバーの一部をフェイクに置き換える

本物のサーバーを使うテストの中で、一部のパスだけをフェイクにできます。本物では作りにくい状態を用意したいときに使います。

compose.yaml のサービスに `x-fleetest-stub: true` を書きます([書き方](stub_ja.md#準備))。サーバーが compose.yaml の外にある場合は、
`x-fleetest-fakes` に `forwardTo` を書きます([外部のサーバーを使う場合](stub_ja.md#外部のサーバーを使う場合))。

```yaml
services:
  api:
    x-fleetest-stub: true
    image: example/api:latest
    ports: ["127.0.0.1:8080:8080"]
```

**`fake` に指定したパスへのリクエストは、フェイクが有効な間、本物のサーバーには一切送られません。** 指定していないパスには、本物のサーバーが応答します。

次の例では、カートだけをフェイクにします。商品の追加と削除ができ、一覧にはその時点のカートの中身を返します。商品の情報などは、本物の
サーバーから届きます。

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

### stub と組み合わせる

同じリクエストに `stub` と `fake` の両方が一致するときは、`stub` を使います。書いた順番は関係ありません。これを利用すると、
フェイクを使いながら、1回だけ失敗させることができます。

```swift
stub("POST /api/v1/cart", status: 503, times: 1)   // 1回目だけ失敗させる。2回目からは fake が応える
```

`times` はリクエストの回数です。アプリが同じリクエストを自動で送り直す場合は、`times` の代わりに、確認した後で `clearStubs()` を
呼んでください。

`stub` のブロックで `request.forward()` を呼ぶと、フェイクの応答が返ります。`stub` に `delaySeconds` だけを指定した
場合も、フェイクの応答が遅れて返ります。WebSocket では、`delaySeconds` だけを指定すると接続が遅れます。ブロックの `request.forward()` は使えず、
シナリオが失敗します。

本物のサーバーが無い場合も同じです。ただし、`fake` に指定していないパスで `request.forward()` を呼ぶと、送り先が無いので、シナリオが失敗します。

### 本物のサーバーに切り替えて実行する

実行プロファイルに `"fakes": false` を書くと、`fake` がすべて無効になり、同じシナリオを本物のサーバーで実行できます。1回だけ
切り替えるときは、`--set` で指定します。

```sh
fleetest run --profile <実行プロファイル> --set fakes=false
```

フェイクの応答が本物と違っていても、フェイクを使ったテストではわかりません。定期的に本物のサーバーでも実行して、
違いが無いか確認することをおすすめします。

`x-fleetest-fakes` で用意したアドレスに `forwardTo` を書いていない場合は、本物のサーバーが無いので、`fake` を無効にすると 502 が返ります。このアドレスを使う
シナリオは、`fakes: false` で実行する対象から外してください。
`forwardTo` を書いている場合は、`fake` が答えていた書き込みのリクエストも本物のサーバーに送ることになります。
[`forwardWrites`](stub_ja.md#外部のサーバーを使う場合) に無い書き込みは送られず、403 が返ってシナリオが失敗します。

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

WebSocket では、接続したときとメッセージが届いたときに、`↳ [FAKE] Chat WebSocket /ws/chat → received a message, sent 1 message(s)` の
ような行が表示されます。メッセージの内容は表示されません。

## 注意点

- **フェイクを使ったパスでは、本物のサーバーをテストしていません。** 本物のサーバーの応答が変わっても、テストは成功します。
  `fakes: false` での実行と組み合わせてください。
- **指定したパスへのリクエストには、すべて `f.on` が必要です。** 1つでも足りないと、シナリオが失敗します。`fake` には、必要な
  パスだけを指定してください。
- **リクエストが送られる操作より前に書いてください。** 後に書くと、それまでのリクエストには本物のサーバーが応答します
  (本物のサーバーが無い場合は、ステータス 502 を返します)。
  リクエストが1回も届かなかったフェイクがあると、警告が表示されます。シナリオは失敗になりません。
- **dry-run では、`state` は初期値のままです。** リクエストが届かないためです。`shop.state.orders[0]` のように空の配列から要素を
  読むと、その行でシナリオが異常終了します。`orders.first` や `orders.count` を使ってください。
- **`clearStubs()` を呼んでも、`fake` は無効になりません。** `fake` とその状態は、シナリオが終わるまで残ります。
- **状態は次のシナリオに引き継がれません。** 必要な状態は、シナリオごとに `state` の初期値か `update` で用意してください。
- **`fakes: false` で実行すると、`state`・`update`・`send` を使う行は失敗します。** `if shop.isEnabled` の中に書いてください。
- **ブロックの中では、`tap` や `exist` などのコマンドを使えません。** 状態は、ブロックの引数 `state` で読み書きします
  (`shop.state`・`shop.update`・`shop.send` は使えません)。ブロックの処理が30秒を超えたとき、エラーが起きたとき、本文か WebSocket のメッセージが 8 MiB を
  超えたときは、シナリオが失敗します。
- **キャッシュがあると、リクエストが送られないことがあります。** WebView や画像のキャッシュが影響する場合は、`clearAppData()` で
  キャッシュを消してからテストしてください。
- **WebSocket の上で独自の形式を使うライブラリ(Socket.IO など)では、その形式のままメッセージを読み書きします。** 接続の開始や
  死活確認のメッセージも、`f.onConnect` と `f.onMessage` に書く必要があります。
- **Compose Multiplatform の iOS アプリが Ktor の CIO エンジンで WebSocket に接続していると、`.disconnect` でアプリが落ちることがあります。**
  切れた接続に書き込んだときのシグナル(SIGPIPE)が原因で、本物のサーバーから突然切断されたときも同じです。クラッシュの記録は残りません。
  アプリで Darwin エンジンを使うか、`signal(SIGPIPE, SIG_IGN)` を起動時に呼んでください。
- **使えるデバイスと通信の種類には、条件があります。** [フェイクが使える条件](#フェイクが使える条件)を確認してください。また、シナリオが終わるとアプリを終了します。

### Link
- [index](../../index_ja.md)
