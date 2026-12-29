# サンドボックスの既定(書ける場所・読めない場所・通信先)

[in English](sandbox_access.md)

サンドボックスの中で動くシナリオが、どのフォルダを読み書きでき、どこと通信できるかをまとめています。
仕組みは[サンドボックスの動作を確認し、必要なアクセスを許可する](../../security/sandbox_ja.md)を参照してください。

<img src="../../images/security/ja/folders.png" width="720" alt="書ける場所(レポートの出力先・シナリオ専用の一時フォルダ・fleetest が使う場所)、読めるだけの場所(シナリオのソース・fleetest 本体・その他のホーム・/tmp)、読めない場所(~/.ssh などの認証情報・~/.config・キーチェーンやブラウザ)を色で分けた図">

## 書けるフォルダ

**シナリオのコードからファイルを書くときは、次の2つだけを使ってください。**

| フォルダ | 説明 |
|---|---|
| [`TestLog.directoryForLog`](../commands/test_log_ja.md) | このテストクラスの出力フォルダ。レポートと一緒に残ります |
| [`TestLog.directoryForTemp`](../commands/test_log_ja.md) | このシナリオ専用の一時フォルダ。シナリオが終わると消えます |

このほかに、fleetest 自身が使うために、書き込みを許可している場所があります(シナリオのコードから使う場所ではありません)。

| 場所 | 用途 |
|---|---|
| レポートの出力先 | 結果・スクリーンショット・ログ |
| プロジェクト・作業フォルダ・fleetest 本体のクローンの `.fleetest/`、`~/.fleetest/` | fleetest の状態の記録。ただし、次の run やデバイスの準備のときに fleetest 本体が読み込んで実行・配布するもの(`hooks/`・ブリッジの台帳・`DerivedData*` など)には書けません |
| `~/Library/Logs/fleetest`・`~/Library/Caches/fleetest` | ログ、Apple Intelligence の呼び出しが同時に重ならないようにするための管理 |
| `~/Library/Caches/<シナリオ実行バイナリ名>`・`~/Library/HTTPStorages/<シナリオ実行バイナリ名>` | 画像照合のモデルのキャッシュ、`URLSession` の既定の保存先 |
| macOS のユーザーごとの一時領域のうち、`model_*.mlmodelc`・`CreateMLModels/`・`TemporaryItems/NSIRD_<シナリオ実行バイナリ名>_*` と、キャッシュ領域の `<シナリオ実行バイナリ名>/` | 画像分類のモデルの学習とコンパイル、macOS がファイルを置き換えるときの作業場所、描画のキャッシュ |
| シナリオが使っている Simulator の全アプリのデータ(テスト対象以外のアプリも含む) | `clearAppData` がデータを消すため(他の Simulator のデータには書けません)。この中でシナリオにできるのは通常のファイルの削除と書き込みだけで、フォルダ・シンボリックリンク・ハードリンクは作れません |

**書けない場所の例**: シナリオのソースとプロジェクトの他のファイル、fleetest 本体のクローン(`.fleetest/` を除く)、ホームフォルダの他の場所、
`/tmp`、`NSTemporaryDirectory()` や `FileManager.default.temporaryDirectory` が返す場所(上の表に挙げた場所を除く)。
これらの場所に書こうとすると「You don’t have permission」で失敗します。

## 読めるフォルダ

**読み取りは、次の一覧にある場所を除いて許可されています**(プロジェクト・データセット・fleetest 本体などは読めます)。
既定で読み取りを禁止しているのは、認証情報や個人データがよく保存される場所です。

| 種類 | 読めない場所(ホームフォルダからの相対パス) |
|---|---|
| 認証情報・鍵 | `.ssh`・`.aws`・`.azure`・`.gnupg`・`.kube`・`.docker`・`.config`(ただし `.config/fleetest` の `config.json` と、そのプロジェクトのデータセットは読めます)・`.netrc`・`.git-credentials`・`.npmrc`・`.pypirc`・`.pgpass`・`.vault-token`・`.terraform.d` |
| AIアシスタントの設定 | `.claude`・`.claude.json`・`.codex` |
| ビルド・配布の資格情報 | `.gradle`・`.m2`・`.gem/credentials`・`.cargo/credentials`(`.toml` も)・`.pub-cache/credentials.json`・`.yarnrc`・`.yarnrc.yml`・`.bundle/config`・`.appstoreconnect`・`private_keys`・`.private_keys`・`.fastlane`・`.expo` |
| Android の鍵 | `.android`(adb の鍵)・`.emulator_console_auth_token`(マシン設定 `sandbox.allowDirectAdb: true` のときは読めます) |
| キーチェーン・アプリのデータ | `Library/Keychains`・`Library/Cookies`・`Library/Safari`・`Library/Mail`・`Library/Messages`、Chrome・Firefox・Edge・Brave・Arc のプロファイル、VSCode・Cursor・Slack・Claude のアプリのデータ |
| シェルの履歴 | `.zsh_history`・`.zsh_sessions`・`.bash_history`・`.bash_sessions`・`.python_history`・`.node_repl_history`・`.psql_history`・`.mysql_history` |

- **この一覧は、すべての保存場所を網羅しているわけではありません**。ここに無い場所に秘密情報を置いているときは、マシン設定の `sandbox.denyRead` に書いてください
  (既定の一覧を置き換えるのではなく、既定の一覧に**追加**されます)。
- `~/.config/fleetest` の中で読めるのは、`config.json` と、実行中のプロジェクトのデータセット
  (`~/.config/fleetest/dataset/<プロジェクト名>/`)だけです。`account()` / `data()` / `dataFile()` がこの Mac だけの値を読むためです。
  別のプロジェクトのデータセットは読めません。また、読める場所も含めて、書き込みはできません。

## 環境変数

シナリオに渡る環境変数は、fleetest が使うものだけです(`PATH`・`HOME`・`USER`・`LANG`・`DEVELOPER_DIR`・`JAVA_HOME`・
`ANDROID_HOME` などと、`FT_` / `LC_` で始まるもの)。シェルや `.mcp.json` の `env` に設定したトークンは、シナリオからは読めません。ただし、`FT_` で始まる名前の環境変数はシナリオに渡されるので、秘密情報には使わないでください。
シナリオで使う秘密情報は、[`account()`](../commands/dataset_ja.md) が読み込む、この Mac だけに置くファイルに書きます。

## 通信先

<img src="../../images/security/ja/network.png" width="720" alt="シナリオは localhost のサービスへ直接繋がり、Wi-Fi の iOS 実機のブリッジへは fleetest 本体の中継を通って繋がる。adb サーバーと Emulator のポートは閉じている。外部へは fleetest 本体のプロキシを通り、allowedDomains の宛先だけ中継され、それ以外は 403。プロキシを通らない直接の通信は外へ出られない">

| 宛先 | 可否 |
|---|---|
| この Mac の localhost(ブリッジなど) | 接続できます。ただし、adb サーバー(既定 5037)・Emulator のポート(5554〜5585)・TCP で公開した Docker の API(2375 / 2376)への接続だけは拒否されます(Emulator の gRPC のポートへの接続は拒否されません) |
| Wi-Fi で接続した iOS 実機のブリッジ | この Mac の `localhost` にある fleetest 本体の中継を通して接続できます(USB のトンネルと同じ仕組みです)。中継が動くのはそのシナリオの実行中だけで、接続先はその実機のブリッジだけです。実機以外のホストには接続できません |
| `sandbox.allowedDomains` に書いた宛先 | fleetest 本体のプロキシを経由して接続できます |
| それ以外(インターネット・社内 LAN) | 接続できません |

外部の宛先を許可するには、シナリオを実行する Mac の `~/.config/fleetest/config.json` に書きます。

```json
{
  "sandbox": {
    "allowedDomains": ["api.example.com:443", "*.example.org"]
  }
}
```

- `*.example.org` はサブドメインだけに一致し、`example.org` そのものは含みません。
- **ポートを書かない行では、そのホストの全ポートへの通信が許可されます**。使うポートが決まっているときは、ポートまで書いてください。
- 許可した宛先でも、プロキシを通らないと接続できません。`httpRequest` と `fleetestURLSession` には、プロキシがあらかじめ設定されています。
  自分で作った `URLSession` は環境変数のプロキシを読まないので、そのままでは接続できません。

詳しい書き方、接続の方法、つながらないときの調べ方は[シナリオから外部へ通信する](../writing/network_access_ja.md)にあります。

## 設定ファイル

このページの `sandbox.allowedDomains` / `sandbox.denyRead` など、マシン設定(`~/.config/fleetest/config.json`)の全キーは[マシン設定(config.json)](../project/machine_settings_ja.md)にまとめてあります。

### Link
- [index](../../index_ja.md)
