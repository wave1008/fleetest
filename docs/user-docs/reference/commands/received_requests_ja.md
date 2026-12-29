# アプリが送ったリクエストの確認(recordRequests, receivedRequests)

[in English](received_requests.md)

アプリがサーバーに送ったリクエストの回数と内容を、シナリオで確認します。「注文を二重に送っていないか」「正しい数量を送ったか」
のように、画面ではわからないことをテストできます。モックやスパイと呼ばれる機能に当たります。期待する呼び出しを先に宣言する
のではなく、記録したリクエストを操作の後で確認します。

使うには、compose.yaml のサービスに `x-fleetest-stub: true` を書きます([書き方](stub_ja.md#準備))。応答を差し替えない
シナリオでも使えます。

## 関数

| 関数 | 説明 |
|---|---|
| `recordRequests()` | リクエストの記録を開始します。[`stub`](stub_ja.md) か [`fake`](fake_ja.md) を使うと自動で記録が始まるので、その場合は不要です。 |
| `receivedRequests(request)` | 記録したリクエストのうち、`request` に一致するものを、届いた順に返します。 |

宣言:

```swift
recordRequests()
receivedRequests(_ request: String) -> ReceivedRequests
```

`request` は `"POST /api/v1/orders"` のように、メソッドとパスで指定します。書き方は [`stub`](stub_ja.md#関数) と同じで、`*` も使えます。

戻り値の `ReceivedRequests` は、配列と同じように使えます。

| プロパティ | 説明 |
|---|---|
| `count` | リクエストの数 |
| `first` / `last` | 最初・最後のリクエスト。リクエストが1つも無いと、シナリオが失敗します |

リクエストの内容は、`method`・`path`・`query`・`headers`・`text`・`json` などで読みます
([リクエストのプロパティ](stub_ja.md#リクエストapprequest))。

## 例

注文ボタンを続けて押しても、注文が1回しか送られないことを確認します。

```swift
recordRequests()
launchApp()
tap("#product_1")
doubleTap("#btn_order")
exist("注文を受け付けました")          // 画面で結果を確認してから読む

let orders = receivedRequests("POST /api/v1/orders")
orders.count.thisIs(1)                              // 二重に送っていない
orders.last.json["quantity"].int.thisIs(1)          // 数量が正しい
```

注文の応答を受け取れなかったときに、アプリが注文を自動で送り直さないことを確認します。`stub` を使っているので、
`recordRequests()` は不要です。

```swift
stub("POST /api/v1/orders") { request in
    _ = request.forward()       // サーバーには届いたが
    return .disconnect          // 応答だけが失われた
}
tap("#btn_order")
exist("注文の結果を確認できませんでした")
receivedRequests("POST /api/v1/orders").count.thisIs(1)
```

## 注意点

- **記録を開始する前のリクエストは、結果に含まれません。** `recordRequests()` は、リクエストが送られる操作より前に書いて
  ください。`stub`・`fake`・`recordRequests()` のどれも使わずに `receivedRequests` を呼ぶと、シナリオが失敗します。
- **操作の直後は、リクエストがまだ届いていないことがあります。** 操作の結果が画面に表示されたことを確認してから、
  `receivedRequests` を呼んでください。
- **0件であることの確認は、パスを書き間違えていても成功します。** 同じ書き方で1件以上になる場合も、あわせて確認してください。
- **`stub` で通信を切ったリクエストも数えます。** アプリが送ったリクエストは、応答の内容に関係なくすべて記録します。
- **dry-run では、常に0件です。** `first` と `last` を使っても、dry-run では失敗しません。
- **記録できる本文は、1つのリクエストにつき 8 MiB、1つのシナリオの合計で 32 MiB までです。** 超えた分も件数には入りますが、
  本文を読むとシナリオが失敗します。
- **使えるデバイスと通信の種類は、`stub` と同じです。** 実機と、アプリが HTTPS で接続するサーバーには使えません。シナリオの `httpRequest` で
  送ったリクエストは記録されません。詳しくは [`stub` の注意点](stub_ja.md#注意点)を参照してください。

### Link
- [index](../../index_ja.md)
