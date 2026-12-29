# シナリオから外部へ通信する

[in English](network_access.md)

シナリオは[サンドボックス](../../security/sandbox_ja.md)の中で動くので、**既定では Mac の外へは一切通信できません**。
テストデータを API で用意したり、Web の管理画面から値を取得したりするために、シナリオから外部へ通信したいときは、
宛先を許可したうえで、プロキシを通して接続します。

## 宛先を許可する

シナリオを実行する Mac の `~/.config/fleetest/config.json` に、`sandbox.allowedDomains` を書きます
(別の Mac で実行するときは、その Mac の設定が使われます)。この設定をプロジェクトの中に書くことはできません。

```json
{
  "sandbox": {
    "allowedDomains": ["api.example.com:443", "*.example.org", "[2001:db8::1]:8443"]
  }
}
```

| 書き方 | 許可される宛先 |
|---|---|
| `api.example.com` | `api.example.com` だけ(完全一致) |
| `*.example.org` | `a.example.org`・`a.b.example.org` などのサブドメイン。**`example.org` そのものは含みません**(必要なら並べて書きます) |
| `203.0.113.10` | その IP アドレスを直接指定した宛先(文字列として一致したときだけ) |
| `api.example.com:443` | そのホストの 443 番ポートだけ |
| `[2001:db8::1]:8443` | IPv6 アドレスにポートを付けるときは角括弧で囲みます(`2001:db8::1` のように角括弧なしで書くと、全ポートを許可します) |

- **ポートを省略すると、そのホストの全ポートを許可します。** プロキシは内容を確認せずに TCP を中継するので、
  同じホストで動いている別のサービス(データベースなど)とも通信できます。使うポートが決まっているなら、ポートまで書いてください。
- 1つの宛先に書けるポートは1つです。複数のポートを許可するときは、ポートごとに宛先を分けて並べます(`443-8443` のような範囲は書けません)。
- 大文字と小文字の違いと、末尾のドットの有無は区別しません。
- `*` だけの指定、途中のワイルドカード(`api.*.com`)、`:*` のような、すべてを許可する書き方はできません。正しくない書き方や未知のキー、
  JSON の形式の誤りがあると、シナリオを起動せずにエラーで止まります。
- 設定は、次にシナリオを起動したときから有効になります。

## プロキシを通して接続する

許可した宛先があると、プロキシの場所が、環境変数 `HTTPS_PROXY` / `HTTP_PROXY`(小文字の綴りと `ALL_PROXY` も)で
シナリオに渡されます。**プロキシを通らない接続では、許可した宛先にも接続できません。**
プロキシは HTTPS(`CONNECT`)と平文の HTTP を受け付けます。`CONNECT` では内容を確認せずに TCP を中継するので、
`CONNECT` を送れるクライアントなら、HTTP 以外の通信でも、許可したホストとポートに接続できます。

**`URLSession` はこの環境変数を読みません。** 自分で作った `URLSession` で許可した宛先に接続するには、プロキシを `connectionProxyDictionary` に
設定する必要があります。`httpRequest` と `fleetestURLSession` には、プロキシが設定されています。

```swift
let response = httpRequest("https://api.example.com/health")   // プロキシ経由で繋がります
```

[`httpRequest`](../commands/http_request_ja.md) は、リクエストを送って応答を返します。通信の処理を自分で書きたいときは
`fleetestURLSession` を使います。サンドボックスのプロキシを `connectionProxyDictionary` に設定済みの `URLSession` です。
この Mac でサンドボックスを無効にしているときなど、プロキシが無い場合は、宛先に直接接続します。

環境変数のプロキシを読むクライアント(`curl` や、環境変数を読む HTTP ライブラリ)は、何も設定しなくてもプロキシを通ります。

## 接続できないとき

| 起きること | 理由 |
|---|---|
| `URLSession` で接続できない・タイムアウトする | 自分で作った `URLSession` にプロキシを設定していない(`httpRequest` / `fleetestURLSession` を使う)か、`allowedDomains` を書いていない |
| プロキシが `403 Forbidden` を返す(本文 `fleetest sandbox: <host>:<port> is not in allowedDomains …`) | 宛先が `allowedDomains` に一致しない。`*.example.org` は `example.org` に一致しないことと、ポートを書いた宛先はそのポートにしか一致しないことに注意 |
| プロキシが `403 Forbidden` を返す(本文 `<host> resolves only to addresses the sandbox does not proxy …`) | ホスト名は許可されているが、名前解決で得たアドレスがすべて、この Mac 自身・ループバック・リンクローカル・マルチキャストなど、プロキシが中継しない宛先だった。`allowedDomains` に書いても接続できない |
| `httpRequest` / `fleetestURLSession` が `kCFErrorDomainCFNetwork error 310` で失敗する | HTTPS の宛先が許可されておらず、プロキシが `CONNECT` を 403 で拒否した(エラーメッセージに `allowedDomains` の案内が付く)。`sandbox.allowedDomains` に宛先を追加する |
| プロキシが `502 Bad Gateway` を返す | 宛先は許可されているが、Mac からその宛先に接続できない |
| HTTP 以外の接続(DB への直接接続など)が失敗する | プロキシを通っていない(そのクライアントが `CONNECT` を送れない)か、ポートが許可されていない |

この Mac の localhost で動くサービスには、許可しなくても接続できます。その範囲と注意点は
[注意事項と制限事項](../../security/limitations_ja.md)を参照してください。

### Link
- [index](../../index_ja.md)
