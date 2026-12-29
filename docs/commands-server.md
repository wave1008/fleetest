# DSL コマンドリファレンス: サーバーの代役

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 正典 | `stub` / `clearStubs` / `fake` / `recordRequests` / `receivedRequests` の引数と挙動 | サーバーの代役のコマンドの挙動を確かめる/変えるとき | 中継と制御ソケットの設計(→ RR-17 = [remote-runner/17.md](remote-runner/17.md))・他のコマンド(→ [commands.md](commands.md)) |

読者は保守者(利用者向けは docs/user-docs/reference/commands/ の `stub`・`fake`・`received_requests`。挙動を変えたらそちらも直す)。
すべて fleetest 独自で、決定は DR-396(中継で行う)と DR-397(`stub` と `fake` に分ける)・DR-398(外部のサーバーへ流す)。

## 共通

- 前提は compose.yaml のサービスの `x-fleetest-stub: true` か、トップレベルの `x-fleetest-fakes`(コンテナの無い待ち受け。`forwardTo` で外部の HTTPS のサーバーへ流せる)。
  Simulator と Emulator だけ・HTTP/1.x と、`fake` の WebSocket(`ws://`)だけ。`ft_batch` は受けない
- 効くのは**そのデバイスのそのシナリオの間だけ**。対象はデバイスからのリクエストだけ(`httpRequest`・コンテナどうしは通すだけ)
- **`request` の書式**は `"<METHOD> <path>"`。メソッドは `*` 可・パス末尾の `*` は前方一致・途中の `*` と `#` は不可・`?` を書かなければクエリは見ない。
  % の符号の書き方の違い(`/検索` と `/%E6%A4%9C…`・`@` と `%40`)は同じとみなす。解くと意味が変わる文字(パスの `%2F`・クエリの `%26` 等)は別(`StubEndpoint.normalized`)。
  `*` の直前が途中で切れた % の符号(`/a%2*`)は失敗
- **失敗(中断)**: 書き方の誤り(dry-run でも)・中継が無い・実機・デバイスを見分けられないとき。dry-run は中継につながない
- **処理のブロック**(加工の `stub` と `f.on`)はシナリオのプロセスで走る。DSL のコマンドは使えない・上限 30 秒・
  リクエストと応答の本文は 8 MiB まで。中の誤り(無い項目・型違い・投げたエラー・時間切れ)はシナリオの失敗
- **終わり**: 代役を使ったシナリオの後はアプリを終了する(`@RunInOrder` のクラスは終了しない)。設計は RR-17

### 値の型

- `AppRequest`: `method`・`path`・`query: [String: String]`・`headers: HTTPHeaders`(`headers["Name"]` で読み書き。大文字と小文字を区別しない・無ければ nil)・`pathComponents`・`body: Data`・`text`・`json: JSONValue`。
  加工の `stub` が受け取るのは同じプロパティに `forward()` を足した `StubbedRequest`
- `ServerResponse`: `.json(_, status: 200)`・`.text(_, status: 200)`・`.status(_)`・`.disconnect`。`status`・`headers`・`text`・`json` は書き換えられる。
  応答には `Cache-Control: no-store` を付け(自分で書けばそちら)、`forward()` の応答からは ETag などのキャッシュ用のヘッダを外す
- `JSONValue`: `["key"]`・`[0]`・`.string` `.int` `.double` `.bool` `.array`・`.exists`・`.isNull`・`.count`。**無い項目を読む・無い項目へ代入する・
  型が違う、は失敗**(綴りの誤りを緑にしない)。足すのは `add("key", value)`(配列は `append(value)`)・消すのは `remove("key")`。リテラル以外の代入は `JSONValue(値)`

## 応答の差し替え(`stub` / `clearStubs`)

```swift
stub(_ request: String, status: Int? = nil, body: String? = nil, delaySeconds: Double = 0, times: Int? = nil, disconnect: Bool = false)
stub(_ request: String, delaySeconds: Double = 0, times: Int? = nil) { request in ServerResponse }
clearStubs()
```

- `status` は 200〜599。`status` だけ = 本文は空 / `body` だけ = 200 / `delaySeconds` だけ = 本物の応答を遅らせる /
  `disconnect: true` = 応答を返さずに切る(サーバーへは届かない)/ どれも無いのは失敗。`{` か `[` で始まる `body` は JSON として検査して
  `application/json`(他は `text/plain`)
- ブロックは `request.forward()` で本物の応答を受け取り、返した `ServerResponse` が応答になる。`_ = request.forward(); return .disconnect` =
  サーバーには届いたが応答だけが失われた形
- `times` は1以上(リクエストの回数)。複数当たれば後から書いたものが先(`times` を使い切ったものは飛ばす)
- `clearStubs()` は `stub` だけをやめる(`fake` と状態は残る)。指定が無ければ何もしない
- 一度も使われなかった指定(そのデバイスから来たリクエストの一覧つき)と、通信元が分からず切った接続は、警告と修正提案にする(失敗にしない)

## 状態を持つ代役(`fake`)

```swift
fake(_ paths: String..., state: State, name: String? = nil) { f in … } -> Fake<State>
f.on(_ request: String) { request, state in ServerResponse }
f.onConnect(_ path: String) { request, state in [ServerMessage] }
f.onMessage(_ path: String) { message, state in [ServerMessage] }
Fake.send(_ message: ServerMessage, to: String? = nil, waitSeconds: Double = 5)
```

- **範囲のリクエストは本物へ1つも流さない**。範囲の外は本物へ流れる。`paths` にメソッドとクエリ(`?`)は書けない・末尾の `*` は前方一致
- `f.on` は書いた順でなく**より具体的なもの**(完全一致 → 長い前方一致)が当たる。`f.on` が1つも無い・同じ指定を2回書く・範囲の外のパスを書く・`fake` 同士の範囲の
  重なりは、宣言の行で失敗
- 範囲で `f.on` の無いリクエストは **501 + シナリオの失敗**。WebView の CORS の事前確認(`OPTIONS`)だけは `f.on` が無くても許可を返す
- 重なったら `stub` が先(書いた順に依らない)。`fake` の範囲の `stub` の `forward()` と `delaySeconds` だけの指定は、その `fake` の応答を使う
- 状態はシナリオのプロセスに置く = シナリオ・デバイスごとに独立し、アプリの再起動・`clearAppData()` では消えず、シナリオの終わりで消える。
  処理は `fake` ごとに1つずつ(ロックを持って動くので、`f.on` と `.update` の中から同じ `Fake` の `.state` / `.update` を使うのは失敗)
- `state` に渡せるのは値型だけ(class は宣言で失敗)。`Fake`: `.state`(写し)・`.update { $0… }`・`.isEnabled`。`name` 省略時は State の型名
- **WebSocket**: `ServerMessage` は `.json` / `.text` / `.data` / `.close`(1000 で閉じる)/ `.disconnect`(RST)。`AppMessage` は `json`・`text`・`data`・`isText`・`request`(接続したときのリクエスト)。
  `onConnect` は省略可(何も送らない)。`onMessage` の無いパスにメッセージが届いたら失敗。どちらも無いパスへの接続は 501 と失敗。ブロックの中の誤りは失敗にして 1011 で閉じる。
  `send` はつながっている接続の全部へ送る(`to` で絞る)。1つも無ければ `waitSeconds` まで待って失敗。`stub` が重なれば、`status` / `disconnect` は接続を断り、`delaySeconds` だけなら接続を遅らせ、ブロックの `forward()` は失敗。
  圧縮の拡張は使わない・サブプロトコルは最初の候補を選ぶ・1メッセージ 8 MiB まで。アプリが閉じた番号はそのまま返す。`.close` / `.disconnect` の後ろにメッセージがある配列は失敗。`send` は届いたか分からない失敗を送り直さない。ログは接続と受信ごとに1行(件数だけ。中身は出さない)
- 1度もリクエストが来なかった `fake` は警告
- 実行プロファイルの `fakes: false`(`--set fakes=false`)で外す。外した回は `.isEnabled` が false で、`.state` を読む・`.update` を呼ぶとその行が失敗
- `x-fleetest-fakes` の待ち受けで `stub` にも `fake` にも当たらないリクエストは **502 + 警告**(シナリオが `stub` / `fake` / `recordRequests` のどれも書いていなければ、502 だけで警告は出ない)。`delaySeconds` だけの `stub` に当たった分も同じ。
  そこで `fake` の範囲の外の `forward()` は失敗
- **`forwardTo` のある待ち受け**(DR-398)では、当たらないリクエストは外部のサーバーへ流れ、`forward()` も `delaySeconds` だけの指定も本物の応答を使う。
  GET・HEAD・OPTIONS 以外は、compose.yaml の `forwardWrites` に当たるものだけを流す。当たらなければ **403 + シナリオの失敗**(`forward()` は失敗。代役も記録も使わないシナリオも失敗。シナリオの外・送り主のデバイスを言えない通信は、403 と run のログの警告だけ)。
  `fake` の範囲は流さない。つなげない・応答の無いまま切られたら **502 + 警告**(本物の応答には数えない。再送しない)、`forward()` は失敗(送り終える前にアプリが切っただけなら失敗にせず、ログに `→ no response (the app closed the connection first)`)
- `stub` / `fake` / `receivedRequests` は宛先のポートを見ない(同じパスを持つ複数のサービスのどれにも当たる)

## 届いたリクエスト(`recordRequests` / `receivedRequests`)

```swift
recordRequests()
receivedRequests(_ request: String) -> ReceivedRequests
```

- 返すのは、`stub`・`fake`・`recordRequests()` のどれかで**記録が始まった後**に届いたものだけ(届いた順)。どれも無ければ失敗(0 件と区別する)。dry-run では 0 件で、`first` / `last` の中身は空の値
- `ReceivedRequests` は `Sequence`(`count`・`isEmpty`・`[0]`・`for` は使える)。`first` / `last` は Optional でなく、1件も無いときに読むと失敗。
  **`Collection` に準拠させない**(標準の Optional の `first` / `last` が残り、`first?.` と書いた検証が0件で静かに飛ぶ)

## ログと記録

- 代役が応えた箇所は、その間に実行したステップの行の下に出す(run のログ・レポート・`ft_run_scenario` の結果)。言うのは「その間に起きた」ことだけで、
  操作が原因とは言わない

  ```text
  ↳ [STUB] GET /api/v1/products/12 → 200 (real response modified)
  ↳ [FAKE] Shop POST /api/v1/cart → 200
  ```

  固定は `(fixed, not sent to the server)`・`forward()` しないブロックは `(made by the block, not sent to the server)`・遅延だけは
  `→ the real response, delayed 5s`・切断は `→ disconnected (…)`(括弧の中はサーバーへ届いたか)。同じものは `×18` とまとめる。
  クエリの値と本文は出さない
- シナリオの終わりに、使われた `stub` ごとの `[STUB] stub …: used N time(s)` と、`[STUB][FAKE] server replies: 3 by stub, 5 by fake (Shop), 12 by the real server (since the first stub / fake)`。結果の行・レポートの見出し・run のまとめにも印。
  結果 JSON は `stubUsage`([results-json.md](results-json.md))。**印は `[STUB]` と `[FAKE]` の2つだけ**(`StubUsage.stubMark` / `fakeMark`)で、
  使わないシナリオのログは変えない
