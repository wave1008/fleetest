# サーバーの応答の差し替え(stub, clearStubs)

[in English](stub.md)

サーバーの応答を、シナリオから差し替えます。サーバーのエラー、応答の遅れ、通信の切断、特定のデータなどを再現して、アプリの
動作をテストできます。アプリを変更する必要はありません。

差し替えられるのは、iOS Simulator と Android Emulator のアプリが、
[compose.yaml に書いたサーバー](../writing/services_ja.md)に送る HTTP/1.x のリクエストです。

### 使い分け

サーバーの応答を用意する方法は3つあります。

| 方法 | 使う場面 | 本物のサーバーへのリクエスト |
|---|---|---|
| 差し替えない | 通常の動作をテストするとき。画面の操作や [`httpRequest`](http_request_ja.md) で必要なデータを用意できるとき | 送られる |
| `stub` | エラー・遅延・切断や、一部だけ違うデータなど、1つのリクエストの応答だけを変えたいとき | 固定の応答と切断では送られない。それ以外では送られる |
| [`fake`](fake_ja.md) | 「登録した商品が一覧に表示される」のような、複数のリクエストが関係する状態が必要で、本物のサーバーでは用意できないとき | 指定したパスには送られない |

表の上にある方法ほど、本番に近い条件でテストできます。迷ったら、上から順に検討してください。

### 準備

応答を差し替えるサービスに `x-fleetest-stub: true` を書きます。対象は、`ports` で TCP のポートを公開しているサービスです。

```yaml
services:
  api:
    x-fleetest-stub: true
    image: example/api:latest
    ports: ["127.0.0.1:8080:8080"]
```

このように書くと、`ports` のポート(この例では 8080)に届いたリクエストは、fleetest の中継を通ってサーバーに届きます。応答を
差し替えるのはこの中継です。アプリの接続先を変える必要はありません。

中継は、サービスと一緒に起動します。`fleetest run`・VS Code 拡張・MCP の `ft_start_run` で実行するときは、自動で起動します。
`ft_run_scenario` などでシナリオを1つだけ実行するときは、先に `fleetest services up` を実行してください。

## 関数

| 関数 | 説明 |
|---|---|
| `stub(request, status:, body:, delaySeconds:, times:, disconnect:)` | `request` に一致するリクエストに、決まった応答を返します。応答を遅らせることや、通信を切ることもできます。 |
| `stub(request, delaySeconds:, times:) { request in … }` | `request` に一致するリクエストに、ブロックで作った応答を返します。本物の応答の一部だけを変えることもできます。 |
| `clearStubs()` | それまでに書いた `stub` をすべて無効にします。以後のリクエストには、本物のサーバーが応答します。`fake` は無効になりません。 |

宣言:

```swift
stub(_ request: String, status: Int? = nil, body: String? = nil,
     delaySeconds: Double = 0, times: Int? = nil, disconnect: Bool = false)
stub(_ request: String, delaySeconds: Double = 0, times: Int? = nil) { request in ServerResponse }
clearStubs()
```

| 引数 | 説明 |
|---|---|
| `request` | メソッドとパス。`"GET /api/v1/orders"` のように、間に空白を入れて書きます。メソッドを `*` にすると、すべてのメソッドに一致します。パスの末尾に `*` を付けると、その前の部分で始まるすべてのパスに一致します(`*` を書けるのは末尾だけです)。クエリは、`?` 以降を書いたときだけ比較します。日本語などを含むパスは、`/検索` と `/%E6%A4%9C%E7%B4%A2` のどちらの形で書いても一致します |
| `status` | 返すステータスコード(200〜599)。`status` だけを指定すると、本文は空になります |
| `body` | 返す本文。`body` だけを指定すると、ステータスは 200 になります。`{` か `[` で始まる本文は JSON として扱います。JSON の形式が正しくないと、シナリオが失敗します |
| `delaySeconds` | 応答を遅らせる秒数。`status` と `body` を省略すると、本物の応答が遅れて返ります |
| `times` | 差し替える回数(1以上)。最初の `times` 回だけ差し替えます。省略すると、すべて差し替えます |
| `disconnect` | `true` にすると、応答を返さずに通信を切ります。リクエストは本物のサーバーに送られません |

ブロックを書かないときは、`status`・`body`・`delaySeconds`・`disconnect` のどれかを指定してください。

`stub` は、書いたシナリオが終わるまで有効です。次のシナリオや、並列に実行している他のデバイスには影響しません。同じリクエストに
複数の `stub` が一致するときは、後に書いたものを使います。

## 例

読み込みに失敗させた後、元に戻して再試行します。

```swift
stub("GET /api/v1/products", status: 500)
launchApp()
exist("読み込みに失敗しました")

clearStubs()
tap("#btn_retry")
exist("#list_products", waitSeconds: 5)
```

応答を遅らせて、読み込み中の表示を確認します。

```swift
stub("GET /api/v1/products", delaySeconds: 5)
launchApp()
exist("#view_loading")
exist("#list_products", waitSeconds: 10)
```

データが0件のときの画面を確認します。

```swift
stub("GET /api/v1/orders", body: #"{"orders": []}"#)
tap("#btn_orders")
exist("注文はまだありません")
```

通信が切れたときの動作を確認します。

```swift
stub("POST /api/v1/orders", disconnect: true)
tap("#btn_order")
exist("通信に失敗しました")
```

## 本物の応答を加工する

本物の応答の一部だけを変えるには、`stub` にブロックを書きます。`request.forward()` を呼ぶと、リクエストが本物のサーバーに送られ、
その応答が返ります。必要な部分を書き換えて、ブロックの戻り値にします。応答の全体を書く必要が無いので、サーバーの応答に項目が
増えても、シナリオを直さずに済みます。

```swift
// 商品の在庫を0にする。他の項目は本物のまま
stub("GET /api/v1/products/*") { request in
    var response = request.forward()
    response.json["stock"] = 0
    return response
}
tap("#product_1")
exist("在庫切れ")
```

応答を返さずに `.disconnect` を返すと、「注文はサーバーに届いたが、アプリは応答を受け取れなかった」という状態になります。
一方、`disconnect: true` を指定した場合は、リクエスト自体がサーバーに届きません。

```swift
stub("POST /api/v1/orders") { request in
    _ = request.forward()
    return .disconnect
}
```

### リクエスト(AppRequest)

ブロックの引数 `request` は、アプリが送ったリクエストです。

| プロパティ・関数 | 説明 |
|---|---|
| `method` / `path` | メソッドとパス |
| `query: [String: String]` | クエリの名前と値 |
| `headers` | ヘッダ。`request.headers["Authorization"]` のように名前で読みます。大文字と小文字は区別しません。無い名前は `nil` です |
| `pathComponents` | パスを `/` で区切った配列。末尾の ID は `request.pathComponents.last` で読めます |
| `body: Data` / `text` / `json: JSONValue` | 本文(データ・文字列・JSON) |
| `forward()` | リクエストを本物のサーバーに送り、応答(`ServerResponse`)を返します。`stub` のブロックの中だけで使えます |

### 応答(ServerResponse)

ブロックの戻り値には、`request.forward()` の応答か、次の書き方で作った応答を指定します。

| 書き方 | 説明 |
|---|---|
| `.json(値, status: 200)` | JSON を返します |
| `.text(文字列, status: 200)` | 文字列を返します |
| `.status(204)` | ステータスコードだけを返します |
| `.disconnect` | 応答を返さずに通信を切ります |

応答の `status`・`headers`・`text`・`json` は書き換えられます。ヘッダは `response.headers["X-Plan"] = "free"` のように変え、
`nil` を設定すると消えます。

`stub` や `fake` の応答がアプリのキャッシュに残らないように、`Cache-Control: no-store` を付けて返します。`forward()` で受け取った
応答からは、`ETag` や `Cache-Control` などのキャッシュ用のヘッダを外します。キャッシュの動作を試すときは、ブロックの中で
`Cache-Control` を設定してください。

WebView のページから読めるように、応答に `Access-Control-Allow-Origin` が無ければ付けます。サーバーの CORS の設定を確認する
テストでは、そのリクエストに `stub` や `fake` を使わないでください。

### JSON の読み書き(JSONValue)

| 書き方 | 説明 |
|---|---|
| `json["items"][0]["name"]` | 項目や配列の要素を指定します |
| `.string` / `.int` / `.double` / `.bool` / `.array` | 値を読みます |
| `.exists` | 項目があるかを調べます |
| `.isNull` | 値が `null` かを調べます |
| `.count` | 要素の数を返します |
| `json["stock"] = 0` | 既にある項目の値を変えます。変数の値を設定するときは、`JSONValue(値)` と書きます |
| `json.add("key", 値)` | 項目を追加します |
| `json.remove("key")` | 項目を削除します |
| `json["items"].append(値)` | 配列の末尾に要素を追加します |

存在しない項目を読んだり、`==` や `isNull` で調べたり、値を設定したりすると、シナリオが失敗します。項目名の書き間違いに気づけるようにするためです。型が
違う値を読んだときも失敗します。項目があるかわからないときは、先に `.exists` で確認してください。

## リクエストのパスを調べる

アプリがどのパスにリクエストを送っているかわからないときは、`stub("GET /unknown", status: 500)` のように、存在しないパスを
指定してシナリオを1回実行します。使われなかった `stub` の警告に、アプリが送ったリクエストの一覧が表示されます。

`stub` を使えるのは、シナリオの中だけです。MCP の `ft_batch` では使えません。差し替えた後の画面を調べるときは、`stub` を書いた
シナリオを `ft_run_scenario` で実行し、その後で画面を読みます。

## 失敗と警告

次の場合は、シナリオが失敗します。

- 引数の書き方が正しくない(dry-run でも失敗します)
- 中継が起動していない
- 実機で実行している
- どのデバイスで実行しているか、中継が特定できない
- ブロックの中でエラーが起きた、またはブロックの処理が30秒を超えた

次の場合は、警告が表示されます。シナリオは失敗になりません。

- 一度も使われなかった `stub` がある。警告には、アプリが送ったリクエストの一覧が付きます(クエリの値は表示しません)
- どのデバイスから届いたかわからないリクエストがあった。中継は、そのリクエストの通信を切ります

シナリオの `httpRequest` と、他のコンテナからのリクエストは、差し替えの対象になりません。

## ログの見方

`stub` か `fake` が応答すると、そのとき実行していたステップの下に、`[STUB]` か `[FAKE]` の付いた行が表示されます。この行は、run の
ログ・レポート・MCP の `ft_run_scenario` の結果に出ます。

```text
↳ [STUB] GET /api/v1/products/12 → 200 (real response modified)
↳ [FAKE] Shop POST /api/v1/cart → 200
```

行の末尾で、どのように応答したかがわかります。

| 行の末尾 | 意味 |
|---|---|
| `(fixed, not sent to the server)` | 決まった応答を返した。本物のサーバーには送っていない |
| `(real response modified)` | 本物の応答を加工して返した |
| `(made by the block, not sent to the server)` | ブロックで作った応答を返した。本物のサーバーには送っていない |
| `→ the real response, delayed 5s` | 本物の応答を遅らせて返した |
| `→ disconnected (not sent to the server)` | 通信を切った。本物のサーバーには送っていない |
| `→ disconnected (the server answered, but the response was dropped)` | 本物のサーバーに送ったが、アプリには応答を返さずに通信を切った |

同じ応答が続いたときは、`×18` のように回数を付けて1行にまとめます。クエリの値と本文は表示しません。

シナリオの終わりには、各 `stub` を使った回数(`[STUB] stub ...: used N time(s)`)と、応答した回数の合計が表示されます。

```text
[STUB][FAKE] server replies: 3 by stub, 5 by fake (Shop), 12 by the real server (since the first stub / fake)
```

シナリオの結果の行、レポートの見出し、run のまとめにも `[STUB]` と `[FAKE]` が付きます。
[結果 JSON](../testclass/test_result_files_ja.md) では `stubUsage` に記録されます。ログから探すときは、
`grep -E '\[(STUB|FAKE)\]'` を使ってください。

`[STUB]` と `[FAKE]` の行は、そのステップの実行中に応答したことを表します。アプリが定期的に通信している場合などは、
そのステップの操作とは関係の無いリクエストのこともあります。

## 外部のサーバーを使う場合

コンテナで起動できないステージング環境などのサーバーでも、応答を差し替えられます。compose.yaml のトップレベルの
`x-fleetest-fakes` に、fleetest が使うアドレス(`port`)と、本物のサーバーの URL(`forwardTo`)を書きます。

```yaml
x-fleetest-fakes:
  api:
    port: "127.0.0.1:8080"
    forwardTo: https://staging.example.com
    forwardWrites:
      - "POST /api/v1/auth/*"
```

`forwardWrites` には、外部のサーバーに送ってよい書き込みのリクエストを、`stub` と同じ書き方で並べます。GET・HEAD・OPTIONS は、
書かなくても送られます。それ以外のリクエストは、`forwardWrites` に無ければ送られません。このとき、アプリには 403 を返し、`stub` や `fake`、
`recordRequests` を使っているシナリオは失敗になります。共有しているサーバーに、テストの注文などを誤って登録しないためです。
ログインのように、テストに必要なものだけを書いてください。
なお、シナリオで最初の `stub`・`fake`・`recordRequests` の行より前に送られたリクエストは、403 を返して警告を表示するだけで、失敗にはなりません。

次に、テストを実行する Mac の `~/.config/fleetest/config.json` で、そのサーバーへの通信を許可します。許可していない場合は、
サービスの起動がエラーになります。**本番のサーバーは書かないでください。** 差し替えていない読み取りのリクエストと、`forwardWrites` に
書いたリクエストは、本物のサーバーに届きます。

```json
{
  "sandbox": {
    "allowedDomains": ["staging.example.com:443"]
  }
}
```

アプリの接続先は、ビルドの設定で iOS Simulator なら `http://127.0.0.1:8080`、Android Emulator なら `http://10.0.2.2:8080` に
変更してください。アプリは HTTP で fleetest に接続し、fleetest が HTTPS で本物のサーバーに接続します。シナリオでの `stub`・
[`fake`](fake_ja.md)・[`receivedRequests`](received_requests_ja.md) の書き方は、コンテナのサーバーの場合と同じです。
`fake` に指定したパスへのリクエストは、`fake` の行からシナリオが終わるまで、本物のサーバーには送られません。

アプリが `http://` の通信を許可していない場合は、テスト用のビルドで許可してください(Android は `android:usesCleartextTraffic` または
ネットワークセキュリティ設定、iOS は `NSAllowsLocalNetworking`)。リリース用のビルドの設定は変えないでください。

- `forwardTo` には `https://` の URL を、パスを付けずに書きます。証明書は、この Mac が信頼するものが必要です。社内の認証局の
  証明書は、キーチェーンに登録して信頼してください。
- `forwardWrites` は、`stub` のブロックの `request.forward()` と、`delaySeconds` だけを指定した `stub` にも適用されます。
  許可していないリクエストで `request.forward()` を呼ぶと、アプリには 500 が返り、シナリオが失敗します。
- `forwardWrites` は、リクエストの本文を見ません。GraphQL のように、読み取りも POST で送る API では、そのパスを書くと、
  書き込みも送られるようになります。パスに `.` や `..` の区切りを含む書き込みは、`forwardWrites` に当たっても送られません。GET で書き込む API や、接続した後の WebSocket のメッセージは止められません。
- 本物のサーバーに接続できないときや、応答が無いまま接続を切られたときは、アプリに 502 を返し、理由を警告に表示します。`stub` のブロックで `request.forward()` を
  使っているときは、502 を返さず、シナリオが失敗します。
- 本物のサーバーが返す同じサーバーへのリダイレクトと Cookie は、アプリがそのまま使えるように書き換えます。ただし、名前が
  `__Secure-` か `__Host-` で始まる Cookie は使えません。
- 応答の本文に書かれた URL は書き換えません。画像の URL などが `https://` から始まる場合、アプリはそのサーバーに直接接続するので、
  差し替えられません。外部のログイン画面など、別のサーバーとの通信も同じです。
- アプリの接続先は、IP アドレス(`127.0.0.1`、`10.0.2.2`)か `localhost` で書きます。他の名前で接続すると、403 を返します。
- クライアント証明書が必要なサーバーと、HTTP プロキシを経由しないと接続できないサーバーには使えません。

## 通信にかかる時間

`x-fleetest-stub` を書いたサービスでは、中継を通る分だけ通信に時間がかかります。1つのリクエストにつき、`stub` を使っていない
ときは約1ミリ秒以下、使っているときは約0.5〜2ミリ秒です(M2 Ultra の Simulator と Emulator で 2026-12-29 に計測)。

`forwardTo` を書いた場合は、リクエストのたびに外部のサーバーへ接続し直すので、その分の時間が加わります。画面の
表示も遅くなるので、画面を移動した直後の操作には `waitSeconds:` を付けてください。

## 注意点

- **差し替えられるのは、compose.yaml に書いたサーバーの応答だけです。** 外部のサーバーの応答を差し替えるには、
  [`forwardTo`](#外部のサーバーを使う場合) を書き、アプリの接続先を変更します。本物のサーバーを用意できない場合は、
  [`x-fleetest-fakes`](fake_ja.md#本物のサーバーが無い場合) だけで動かせます。
- **`forwardTo` を書くと、差し替えていない読み取りのリクエストと、`forwardWrites` に書いたリクエストは、外部のサーバーに届きます。**
  テスト用のサーバーだけを書いてください。`fake` に指定したパスも、`fake` の行より前と、シナリオが終わった後は同じです。`@RunInOrder` のクラスでは
  シナリオの間もアプリが動き続けるので、特に注意してください。
- **本物のサーバーのデータは、デバイスごとに分かれません。** `stub` と `fake` はデバイスごとに独立していますが、本物のサーバーに保存される
  注文やカートなどは、並列に実行している全デバイスで共有されます。外部のサーバーでは、他の Mac や他の利用者とも共有されることがあります。
  シナリオごとに新しいアカウントを作るか、データを変更するリクエストを `fake` で処理してください。
- **使えるのは、iOS Simulator と Android Emulator だけです。** 実機では `stub` の行でシナリオが失敗します。実機で実行しないように
  するには、`@ExcludesDevice(.physical)` を付けてください。
- **リクエストが送られる操作より前に書いてください。** 後に書くと差し替えられず、本物の応答のままテストが成功することがあります。
  このとき、使われなかった `stub` の警告は出ますが、シナリオは失敗になりません。
- **`times` は、リクエストの回数です。** アプリは、1回の操作で同じリクエストを何度も送ることがあります。失敗した後に再試行する動作を
  テストするときは、`times` ではなく `clearStubs()` で元に戻してから、再試行のボタンをタップしてください。特に、通信を切った場合は、
  OS が同じ GET のリクエストを自動で送り直すことがあります。
- **`delaySeconds` がアプリの通信のタイムアウトより長いと、アプリは通信に失敗したと判断します。** 読み込み中の表示をテストするときは
  タイムアウトより短く、タイムアウトしたときの動作をテストするときは長くしてください。
- **差し替えられるのは、HTTP/1.x のリクエストだけです。** HTTPS と gRPC は差し替えられません。WebSocket は
  そのまま通します。ただし、`stub` に指定したパスに一致すると、最初の接続のリクエストを差し替えるので、接続できなくなります
  (`delaySeconds` だけを指定した場合は、遅れて接続します)。
  WebSocket のメッセージを代わりに送るには、[`fake`](fake_ja.md#websocket-に応答する) を使います。SMTP やデータベースなど、接続した直後にサーバーからデータを送るサービスには、接続できなくなります。
  そのようなサービスには `x-fleetest-stub` を書かないでください。
- **リクエストの送り先のサービスは区別しません。** `x-fleetest-stub` を書いたサービスが複数あり、同じパスを使っている場合は、
  どのサービスへのリクエストも差し替えます。
- **キャッシュがあると、リクエストが送られないことがあります。** WebView や画像のキャッシュが影響する場合は、`clearAppData()` で
  キャッシュを消してからテストしてください。
- **fleetest が起動していない Emulator では、使えないことがあります。** 通常の方法で起動した Emulator では、どの Emulator から
  届いたリクエストか区別できないためです。`fleetest devices down --profile <実行プロファイル>` で Emulator を止めてから、run を
  実行し直してください。
- **ブロックの中では、`tap` や `exist` などのコマンドを使えません。** 応答を作る処理だけを書いてください。30秒を超えると、
  シナリオが失敗します。
- **ブロックで扱える本文は、リクエストと応答のそれぞれで 8 MiB までです。**
- **`stub` か `fake` を使ったシナリオが終わると、fleetest はアプリを終了します。** 遅れて届いた通信が、次のシナリオに影響しないように
  するためです。`@RunInOrder` のクラスでは、次のテストが画面を引き継ぐので、アプリを終了しません。
- **アプリがデバイスに保存したデータは、元に戻りません。** 差し替えた応答をアプリが保存していると、次のシナリオにも影響します。
  影響する場合は、次のシナリオを `clearAppData()` から始めてください。
- **同じデバイスの他のアプリの通信も差し替えます。** 他のアプリが同じサーバーに同じリクエストを送ると、その応答も差し替わります。

### Link
- [index](../../index_ja.md)
