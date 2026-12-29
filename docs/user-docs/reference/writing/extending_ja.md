# 自分で機能を追加する

[in English](extending.md)

組み込みのコマンドだけでは足りないときに、fleetest 本体を改造せず、自分のプロジェクトの中で機能を追加する方法を
まとめます。方法は大きく分けて5つあります。どれもシナリオ(`.swift`)か、テストプロジェクトのファイルに書きます。

| やりたいこと | 追加する方法 | 詳細 |
|---|---|---|
| 繰り返す手順をまとめたい | Swift の関数(独自コマンド) | [独自コマンド](../testclass/custom_commands_ja.md) |
| DSL に無い処理を1ステップにしたい | `procedure { }` | [記述子](../commands/descriptors_ja.md) |
| テストデータ・外部のサーバーとつなぎたい | `account()` / `data()` / `dataFile()` / `httpRequest` | [テストデータ・アカウント](../commands/dataset_ja.md)・[HTTP リクエスト](../commands/http_request_ja.md) |
| ライブラリを使いたい・共通部品を共有したい | `Package.swift` に依存を追加する | [テストプロジェクトの作成](../project/creating_project_ja.md) |
| run の前後に DB やスタブサーバーを用意したい | `compose.yaml` と開始/終了スクリプト | [アプリが依存するサービス](services_ja.md)と、このページの[run の前後で処理を実行する](#run-の前後で処理を実行する) |

## 1. 手順を関数にまとめる

ログイン・前提状態の用意・画面ごとによく使う操作など、何度も出てくる手順は**普通の Swift 関数**にします。
`@FTCommand("説明")` を付けると、その関数がコマンドの一覧(`ft_dsl_commands`)に表示されます。シナリオを書く AIアシスタントは、
同じ手順を書き直さずに、その関数を再利用するようになります。一覧に表示されるのは名前・呼び出し方・説明文だけです。この情報は、この Mac の
AIアシスタントに返すだけで、外部には送信しません。また、一覧に表示されても、MCP からその関数を実行できるようにはなりません。

```swift
@FTCommand("メールとパスワードでログインし、ホーム画面まで進む")
func login(user: String, password: String) {
    tap("#login_email")
    type(user)
    tap("#login_password")
    type(password)
    tap("#btn_login")
    exist("#home_title")
}
```

取得した要素を操作するヘルパーは、`extension FTElement` に書くと、`select("#x").tapAndConfirm("#y")` のように
続けて呼び出せます。

よくある使い方:

- **アプリ固有の状態を作る関数**: 「ログイン済み」「カートが空」「初回チュートリアルを済ませた」など、
  チームの取り決めを1か所にまとめます。
- **画面ごとのまとまり**: 関数を画面ごとのファイルに分けます(Page Object に近い形)。`@FTCommand` を付けられるのは
  トップレベルの関数と `extension` の中のメソッドだけで、`class` / `struct` の中には付けられません。
- **よく使う部品の操作**: 日付ピッカー、途中までのスワイプ、[`gesture`](../commands/gestures_ja.md) で作った独自のマルチタッチなどです。
  部品ごとの癖は [UI 部品ごとの書き方と癖](ui_component_patterns_ja.md) にあります。

レポートには、関数の中の個々のコマンドが並び、関数の名前は表示されません。1つのまとまりとして表示したいときは
`procedure("名前") { }` で囲みます。

## 2. DSL に無い処理を1ステップにする

`procedure("説明") { ... }` の本体は同期のクロージャ(`() throws -> Void`)なので、`await` は書けません。本体の中では DSL コマンドも呼べます。
中のステップは先頭に `[説明]` を付けて記録され、レポート(.md)では1つのステップに折りたたまれます(結果 JSON にはすべて残ります)。
本体の中で throw すると、コマンドが失敗したときと同じようにシナリオが中断します。

```swift
procedure("テスト用の注文を API で作る") {
    try seedTestOrder()   // 自分で書いた同期の関数(中で DSL コマンドも呼べる)
}
```

API の応答や計算結果など、画面から読み取るのではない値の検証には、[`thisIs` 系](../commands/any_value_assertion_ja.md)を使います
(`response.status.thisIs(201)` など)。

- 前のステップが失敗したときに実行したくない処理は、必ず `procedure { }` で囲みます。囲まずに書いた普通の Swift のコードは、
  前のステップが失敗していても実行されます。
- 表示されるかどうかわからないアプリ内のお知らせやキャンペーンは、`beforeEach()` で
  [`irregularHandler`](../commands/irregular_handler_ja.md) を宣言しておくと、自動で閉じます。
  割り込みに遮られた可能性がある操作を、fleetest は再試行しません。操作をやり直す必要があるなら、その処理を関数に書きます。
  **やり直すのは、もう一度実行しても安全な操作(画面遷移のタップなど)だけ**にしてください。送信や購入を再試行すると、二重に実行されることがあります。
- テストごとの前後処理は `beforeEach()` / `afterEach()` に、クラス単位の準備は `beforeAll()` に書きます。run 全体で1回だけの準備は `@RunHooks` のクラスの `beforeRun()` に、デバイスごとに1回だけの準備と片付けは
  `setUpDevice()` / `tearDownDevice()` に書きます。

## 3. テストデータ・外部のサーバーとつなぐ

| 関数 | 使いどころ |
|---|---|
| `account()` / `data()` | アカウントや入力値を JSON ファイルから読む。パスワードなどはこの Mac の設定側に置き、リポジトリには入れない |
| `dataFile()` | CSV・JSON・画像などをファイルのまま使う |
| `addMedia()` | 写真・動画をデバイスの写真ライブラリに追加する(iOS 実機には追加できない) |
| `httpRequest` / `fleetestURLSession` | API でテストデータの用意や後片付けをする、サーバー側の状態を読む |
| [`writeRunMemo` / `readRunMemo`](../commands/memo_ja.md) | `beforeRun()` / `beforeAll()` で用意した値を他のシナリオへ渡す |

よくある使い方:

- テストの前に API でユーザーや注文を作り、`afterEach()` で削除する
- 認証メールやワンタイムパスワードを受信箱の API から取得して入力する
- 画面に表示された値を、サーバー側の値と比較する

シナリオは、既定では Mac の外と通信できません。通信先をこの Mac の設定で許可してから使います
([シナリオから外部へ通信する](network_access_ja.md))。

## 4. ライブラリと共通部品を追加する

外部の Swift パッケージ(ワンタイムパスワードの生成・暗号・JSON の処理など)や、複数のテストプロジェクトで
共有する自作のターゲットは、`Package.swift` の `dependencies:` と `fleetestScenarioDependencies` の2箇所に書くと、
シナリオから import できます。書き方は[テストプロジェクトの作成](../project/creating_project_ja.md)の
「シナリオで使う依存パッケージを追加する」にあります。

追加した依存パッケージのビルド(マクロとビルドプラグインを含む)は、サンドボックスの外で動きます。信頼できるパッケージだけを追加してください。

共通部品が `withRunLock` を呼ぶ場合は、プロジェクトの `scenarios/` の下にも `withRunLock` の呼び出しを1つ以上書いてください。ロックのサーバーは、`scenarios/` の下に呼び出しが見つかったときだけ起動します(`_disabled/`・コメント・文字列の中は除きます)。別のターゲットやパッケージだけに呼び出しがある場合は、呼んだ時点で失敗します。

## run の前後で処理を実行する

run の前にデータを用意したり(シードの投入・準備用 API の呼び出しなど)、run の後に片付けたりするには、テストプロジェクトの
ワークスペースにスクリプトを置きます。**サーバー・DB・スタブは、スクリプトでは起動しません**。`scripts/compose.yaml` に宣言します
([アプリが依存するサービス](services_ja.md))。

| ファイル | 実行されるとき |
|---|---|
| `TestProjects/<プロジェクト>/workspace/scripts/run-setup.sh` | run の開始時。デバイスを操作する前 |
| `TestProjects/<プロジェクト>/workspace/scripts/run-teardown.sh` | run の終了時 |

- **ファイルを置くだけで実行されます**(プロファイルに書く項目はありません)。ファイルが無ければ何もしません。
- **`run-setup.sh` が 0 以外の終了コードで終わると、run を中止します**(シナリオは1本も実行されません)。その場合も、`run-teardown.sh` は
  必ず最後に実行されます。`run-teardown.sh` が失敗しても警告が出るだけで、その終了コードは run の結果に影響しません。
- 実行権限が無いスクリプトは `/bin/sh` で起動します。実行権限があれば shebang に従うので、Python などでも書けます。
- タイムアウトはありません。何も出力しない時間が 60 秒を超えるたびに、警告が1行出ます。
- **スクリプトはサンドボックス(Seatbelt)の中で動きます。**
  - 書き込めるのは、`<workspace>/data/` の中と、この Mac の設定 `"hooks": {"writablePaths": [...]}` に書いた場所だけです。一時ファイルは
    `$TMPDIR` に書きます(スクリプト専用の場所で、run の後に消えます)。
  - `~/.ssh` などの秘密情報は読めません。
  - 接続できるのは、compose.yaml で公開したポート(`127.0.0.1:<port>`)と、プロキシを通した `sandbox.allowedDomains` の宛先だけです。
    ブリッジ・adb・Docker には接続できません。
  - **サーバー・DB・スタブをスクリプトで起動しないでください**(`docker` / `container` は使えません)。compose.yaml に
    宣言します。コンテナの中を操作するには `fleetest-services` を使います
    ([アプリが依存するサービス](services_ja.md#スクリプトからコンテナを操作する))。
  - バックグラウンドに残したプロセスは、run の後に終了させられます。
  - Android 実機の `adb reverse` は、fleetest が設定します。
- スクリプトには、環境変数 `FT_HOOK`(`setup` / `teardown`)・`FT_WORKSPACE`・`FT_PROJECT`・`FT_PROFILE`・
  `FT_REPORT_DIR`(読めますが書けません)・`FT_IOS_DEVICES`・`FT_ANDROID_DEVICES`(1行に1つのデバイス名。名前に空白を含むことがあります)と、
  compose.yaml が参照した秘密情報の名前の変数が渡されます。値が無いときも、変数自体は渡されます。Emulator の adb serial と Simulator の UDID は
  渡されません。
- デバイスを順に処理するには、1行ずつ読みます: `while IFS= read -r d; do echo "$d"; done <<< "$FT_IOS_DEVICES"`
  (変数が空のときも、`d` が空のままループの本体が1回実行されるので、`[ -n "$d" ] || continue` で飛ばします)。
  名前に改行を含むデバイスは、プロファイルを読み込む時点で拒否されます。
- [リモート実行](../../fleet/remote_runners_ja.md)で別の Mac に送った run では、スクリプトはランナー機で実行されます。
- `fleetest run` と MCP の `ft_start_run` では実行されますが、`ft_run_scenario`(シナリオを1本だけ実行する MCP ツール)では
  実行されません。
- `--dry-run` では、デバイスを操作しないので、スクリプトも実行されません。

## 結果を自分の仕組みで利用する

- **CI**: `fleetest run --junit <パス>` の JUnit XML と exit code を CI に渡します([CI で実行する](../../in_action/ci_ja.md))。
- **集計・通知**: 結果 JSON([スキーマ](../../../results-json.md))を読み込んで、自作のダッシュボードやチャットの通知に使います。
  `fleetest results` で集計できる範囲は[結果の分析](../running/results_analysis_ja.md)にあります。

## 追加できないもの

| できないこと | 理由・代わりの方法 |
|---|---|
| デバイスに新しい種類の操作をする・デバイスから新しい種類の情報を取得する | ドライバとブリッジの機能なので、fleetest 本体の変更が必要です。自分で追加できるのは、組み込みのコマンドを組み合わせて書けるものだけです |
| シナリオから任意のファイルに書き込む・ホームフォルダの秘密情報を読む | シナリオはサンドボックスの中で動くためです。ファイルを書くときは [`TestLog.directoryForLog` / `directoryForTemp`](../commands/test_log_ja.md) を使います |
| シナリオから他のアプリを起動する・adb や simctl を直接使う | 決まった操作だけを fleetest 本体が代わりに行います。adb は、この Mac の設定 `allowDirectAdb` で直接使えるようにできます([サンドボックスの既定](../running/sandbox_access_ja.md)) |
| 独自コマンドを `ft_batch` で実行する | `ft_batch` が実行するのは組み込みのコマンドだけです。独自コマンドはシナリオの `.swift` に書いて実行します |
| シェルの環境変数(トークンなど)をシナリオで読む | シナリオには fleetest が使う変数しか渡されません。秘密情報は、`account()` で読む、この Mac 側のファイルに書きます |

## 注意点

- スクリプトに渡されるデバイスの一覧は、空白区切りではなく、1行に1つずつ書かれています。`iPhone 17 Pro(iOS 27.0)-01` のように名前が空白を含むので、空白で区切ると正しく読めません。`while IFS= read -r d; do ...; done <<< "$FT_IOS_DEVICES"` で読みます。

### Link
- [index](../../index_ja.md)
