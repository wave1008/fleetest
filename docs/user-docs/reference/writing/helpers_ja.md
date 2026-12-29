# テストコードを書くときの便利機能

[in English](helpers.md)

シナリオはサンドボックスの中で動くので、一時フォルダに書く、環境変数を読む、`URLSession` で通信するといった、
普段の Swift の書き方がそのままでは使えないことがあります。fleetest は、その代わりになる機能を用意しています。
どれも、設定を変えずにサンドボックスの中で使えます。

| やりたいこと | 使う機能 |
|---|---|
| ファイルを書く・残す | `TestLog.directoryForLog` / `TestLog.directoryForTemp` |
| アカウント・パスワード・入力値を使う | `account()` / `data()` |
| CSV・JSON・画像をファイルのまま使う | `dataFile()` |
| 写真・動画をデバイスに入れる | `addMedia()` |
| API でテストデータを用意する・後片付けする | `httpRequest` / `fleetestURLSession` |
| シナリオ間で値を渡す | `writeRunMemo` / `readRunMemo`(テスト関数の中なら `writeMemo` / `readMemo`) |
| 秘密情報をレポートに残さない | `redactAccountValues` |
| 外部の Swift パッケージを使う | `fleetestScenarioDependencies` |
| run の前後に DB やスタブサーバーを用意する | `scripts/compose.yaml` / `run-setup.sh` / `run-teardown.sh` |

## ファイルを書く(TestLog)

ファイルを書けるのは、`TestLog` の2つのフォルダとその下だけです。`NSTemporaryDirectory()` には書けません。

```swift
let csv = TestLog.directoryForLog.appendingPathComponent("prices.csv")     // レポートと一緒に残る
try? "name,price\n".write(to: csv, atomically: true, encoding: .utf8)

let work = TestLog.directoryForTemp.appendingPathComponent("unzipped")     // シナリオの終わりに消える
```

詳細: [出力フォルダと一時フォルダ(TestLog)](../commands/test_log_ja.md)

## アカウントとテストデータ(account, data)

アカウントやテストデータは、シナリオに直接書かず、JSON ファイルから読みます。リポジトリに入れてよい値はプロジェクトの `dataset/` に、
パスワードなどはこの Mac の `~/.config/fleetest/dataset/<プロジェクト名>/` に置きます。両方にある値は、この Mac 側の値で属性ごとに上書きされます。
シェルの環境変数はシナリオに渡されないので、トークンもこの Mac 側のファイルに書きます。

```swift
type("#login_id", account("[account1].id"))
type("#login_password", account("[account1].password"))
```

詳細: [テストデータ・アカウント(account, data)](../commands/dataset_ja.md)

## ファイルを使う(dataFile)・写真を入れる(addMedia)

行数の多い CSV、API に送る本文、画像などは、データセットのフォルダにファイルとして置きます。この Mac 側
(`~/.config/fleetest/dataset/<プロジェクト名>/`)にファイルがあればそれを、無ければプロジェクトの `dataset/` のファイルを使います。

```swift
let body = (try? String(contentsOf: dataFile("api/new_order.json"), encoding: .utf8)) ?? ""
addMedia("img/avatar.png")   // 写真を選ぶ画面のテストに(iOS 実機には入れられません)
```

`addMedia` でデバイスに送れるのは、データセットのフォルダの中のファイルだけです。

詳細: [テストデータ・アカウント(account, data)](../commands/dataset_ja.md)

## 外部と通信する(httpRequest, fleetestURLSession)

通信先を `allowedDomains` で許可したうえで、`httpRequest` を使います。`httpRequest` には、サンドボックスのプロキシが設定されています。

```swift
let response = httpRequest("https://api.example.com/orders", method: "POST",
                           headers: ["Content-Type": "application/json"],
                           body: #"{"item": "widget"}"#)
response.status.thisIs(201)
```

`URLSession` を自分で使うときは、`URLSession.shared` ではなく `fleetestURLSession` を使います
(プロキシを設定済みの `URLSession` です)。

詳細: [HTTP リクエスト(httpRequest)](../commands/http_request_ja.md)・[シナリオから外部へ通信する](network_access_ja.md)

## シナリオ間で値を渡す(memo)

`beforeRun()`(run で1回)や、`@RunOnSingleMachine` を付けたクラスの `beforeAll()`(クラスごと)で用意した値は、`writeRunMemo` / `readRunMemo` を使って、同じ run の他のシナリオに渡せます。デバイスやマシンが違っても渡せるので、自分でファイルに書いて受け渡す必要はありません。`writeMemo` / `readMemo` で値を引き継げるのは、1つのテスト関数の中だけです。

複数のマシンで実行する run では、`beforeAll()` がマシンごとに実行され、後から実行したマシンが値を上書きすることがあります。アプリやマシンが作る値を `beforeAll()` から渡すのは、`@RunOnSingleMachine` を付けたクラスだけにしてください。

詳細: [メモ(writeMemo, readMemo, clearMemo, memoTextAs, writeRunMemo, readRunMemo, clearRunMemo, runMemoTextAs)](../commands/memo_ja.md)

## 秘密情報をレポートに残さない(redactAccountValues)

既定では、`type(account("[account1].password"))` の値はステップの説明・実行ログ・レポートにそのまま残ります。
この Mac の `~/.config/fleetest/config.json` に `"redactAccountValues": true` を書くと、`account()` の値が `***` に置き換えられます。
スクリーンショットに写った文字は置き換えられません。

詳細: [テストデータ・アカウント(account, data)](../commands/dataset_ja.md)

## 外部の Swift パッケージを使う

ワンタイムパスワードの生成や JSON の処理などのパッケージは、`Package.swift` の `dependencies:` と
`fleetestScenarioDependencies` の2箇所に書くと、シナリオから import できます。読み込んだライブラリのコードも、
シナリオと同じサンドボックスの中で動きます。ただし、依存パッケージのビルドはサンドボックスの外で動くので、信頼できるパッケージだけを追加してください。

詳細: [テストプロジェクトの作成](../project/creating_project_ja.md)

## run の前後で処理を実行する(run-setup.sh, run-teardown.sh)

run の開始時と終了時に実行する処理は、`TestProjects/<プロジェクト>/workspace/scripts/run-setup.sh` / `run-teardown.sh` に書きます
(MCP の `ft_run_scenario` では実行されません)。スクリプトも、専用のサンドボックスの中で動きます。書き込めるのは `<workspace>/data/` と
`hooks.writablePaths` の場所だけで、接続できるのは、compose.yaml で公開したポートと、プロキシを通した許可済みのドメインだけです。
テスト対象のアプリが依存する DB やスタブサーバーは、`scripts/compose.yaml` に宣言すると、fleetest が起動・停止します
([サービスの宣言](services_ja.md))。コンテナの中を操作するには `fleetest-services` を使います。

詳細: [自分で機能を追加する](extending_ja.md)

## デバイスの操作は DSL のコマンドで

`adb`・`simctl`・`devicectl` をシナリオから直接呼ぶと、fleetest 本体は決まった形の呼び出しだけを代わりに実行し、
それ以外は拒否します。アプリのインストールや起動、データの消去、URL を開くといった操作には、
DSL のコマンド([installApp](../commands/install_app_ja.md)・[launchApp](../commands/launch_app_ja.md) など)を使ってください。

## 関連

- [サンドボックスの既定(書ける場所・読めない場所・通信先)](../running/sandbox_access_ja.md): 書ける場所・読めない場所・通信先・設定ファイル
- [サンドボックスの動作を確認し、必要なアクセスを許可する](../../security/sandbox_ja.md)

### Link
- [index](../../index_ja.md)
