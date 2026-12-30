# HTTP リクエスト(httpRequest)

[in English](http_request.md)

シナリオから HTTP(S) のリクエストを送り、応答を待って返します。API でテストデータを用意したり、サーバー側の状態を確認したりするときに
使います。

シナリオは[サンドボックス](../../security/sandbox_ja.md)の中で動くので、**宛先を `allowedDomains` に書いておく必要があります**。
書き方と、つながらないときの調べ方は、[シナリオから外部へ通信する](../writing/network_access_ja.md)にあります。

## 関数

| 関数 | 説明 |
|---|---|
| `httpRequest(url, method:, headers:, body:, waitSeconds:)` | HTTP(S) のリクエストを送り、応答を待って `HTTPResponse` を返します。`method` の既定は `"GET"`、`headers` の既定は空です。 |

宣言:

```swift
httpRequest(_ url: String, method: String = "GET", headers: [String: String] = [:],
            body: String? = nil, waitSeconds: Double? = nil) -> HTTPResponse
```

| 引数 | 説明 |
|---|---|
| `url` | `http://` か `https://` の URL |
| `method` | メソッド(大文字と小文字は区別しません) |
| `headers` | 送るヘッダ |
| `body` | 本文(UTF-8 の文字列) |
| `waitSeconds` | 応答を待つ時間の上限(秒)。省略時は 30 秒。制限はこの値だけで、他のコマンドにある 120 秒の上限は適用されません |

`HTTPResponse` の中身:

| プロパティ | 説明 |
|---|---|
| `status: Int` | HTTP のステータスコード |
| `headers: [String: String]` | 応答ヘッダ(**名前は小文字**) |
| `data: Data` | 本文 |
| `text: String` | 本文を UTF-8 として読んだ文字列。UTF-8 として読めないバイトは `�`(U+FFFD)になります。別の文字コードの本文は `data` から読んでください |
| `json: Any?` | 本文を JSON として読んだもの(読めなければ `nil`) |

## 例

```swift
let response = httpRequest("https://api.example.com/orders", method: "POST",
                           headers: ["Content-Type": "application/json", "Authorization": "Bearer \(account("[api].token"))"],
                           body: #"{"item": "widget"}"#)
response.status.thisIs(201)              // 注文が作られた
```

## 失敗とみなす場合

- URL が正しくない場合(`http`/`https` でない・ホストが無い)、通信に失敗した場合、`waitSeconds` の時間内に応答が無かった場合は、
  そのステップを失敗にしてシナリオを中断します。
- **`4xx` / `5xx` は失敗にしません**。`response.status.thisIs(201)` のように [thisIs 系](any_value_assertion_ja.md) で `status` を検証してください。
- サンドボックスのプロキシの環境変数があるときは、接続がサンドボックスのプロキシを通ることと、`allowedDomains` に無い
  ホストは拒否されることを、エラーメッセージに付け加えます。これは確認する場所の案内で、原因を断定するものではありません。

## ステップの記録

ステップの説明は `httpRequest <メソッド> <URL> → <ステータス>` です(本文は記録しません)。伏せ字化を有効にした Mac では、
URL に含まれる `account()` の値は `***` に置き換えられます([テストデータ・アカウント](dataset_ja.md))。

dry-run では、リクエストを送らずに、ステータス 0 の空の応答を返します(ステップは記録します)。

`URLSession` を使って通信の処理を自分で書くときは、サンドボックスのプロキシを設定済みの `fleetestURLSession` を使ってください。

### Link
- [index](../../index_ja.md)
