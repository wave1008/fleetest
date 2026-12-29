# マシン設定(config.json)

[in English](machine_settings.md)

シナリオを実行する Mac の `~/.config/fleetest/config.json` に書ける**全キー**の一覧です。
各キーの型・既定値・意味と、詳しい説明のあるページを示します。

- **設定は、シナリオを実行する Mac にだけ置きます**。プロジェクトや[実行プロファイル](run_profile_ja.md)からは上書きできません。
  サンドボックスと `hooks` の設定は、シナリオ側から制限を緩められないように、`XDG_CONFIG_HOME` で別の設定ファイルに切り替えることもできません。
  環境変数が優先されるキーは、下の表に書いてあります。
- **このファイルは、Mac を使う人が自分で編集します**。サンドボックスを無効にする `sandbox.disabled` などの設定があるため、
  fleetest を導入すると、Claude Code に `Edit(~/.config/fleetest/**)` を拒否する設定が入ります。ただし、作業フォルダが fleetest のクローンの内側にある構成では、
  この拒否の設定は書き込まれません。内容を読んで説明することは AI に頼めますが、書き換えは自分で行ってください。
- **知らないキーや壊れた JSON があると、シナリオを起動せずにエラーで止まります**。エラーになるのは、`sandbox`・`hooks`・`services` の中に
  知らないキーがあるときと、ファイル全体が JSON として読めないときです。設定したはずの制限が無効になったまま、気づかずに実行するのを防ぐためです。
  たとえば `"sandbox": { "allowedDomain": [...] }`(`s` の書き忘れ)は、エラーになるので気づけます。
- **最上位のキー(`redactAccountValues` など)の綴り間違いは、警告なしに無視されます**。値の型が違うキーが1つでもあると(数値を書くキーに文字列を書いた場合など)、
  `sandbox`・`hooks`・`services` 以外の設定がすべて既定値に戻り、このときも警告は出ません。設定を書いたら、
  [テスト結果に何が残るかを確認する](../../security/test_outputs_ja.md)の手順で、`***` になっているかを確認してください。
- **設定は、次にシナリオを起動したときから有効になります**。再起動は必要ありません。

## 例

```json
{
  "sandbox": {
    "allowedDomains": ["api.example.com:443"],
    "denyRead": ["~/work/secrets"],
    "allowDirectAdb": false,
    "disabled": false
  },
  "hooks": {
    "writablePaths": ["~/work/shared-fixtures"]
  },
  "services": {
    "runtime": "docker",
    "buildSources": ["/Users/me/work/server-src"],
    "publishForPhysicalDevices": "192.168.1.10"
  },
  "redactAccountValues": true
}
```

## 全キー

| キー | 型 | 既定 | 意味 | 詳細 |
|---|---|---|---|---|
| `sandbox.allowedDomains` | 文字列の配列 | なし(外部とは一切通信できない) | シナリオと、compose.yaml の `forwardTo` からの通信を許可する外部の宛先(`api.example.com:443`・`*.example.org`) | [サンドボックスの既定](../running/sandbox_access_ja.md)・[シナリオから外部へ通信する](../writing/network_access_ja.md) |
| `sandbox.denyRead` | 文字列の配列 | なし | 読み取りを禁止する場所。既定の一覧を置き換えるのではなく、既定の一覧に**追加**されます。`~` を使えます | [サンドボックスの既定](../running/sandbox_access_ja.md) |
| `sandbox.allowDirectAdb` | 真偽値 | `false` | `true` にすると、シナリオから adb と bundletool を直接使えます。その代わり、シナリオは Emulator の中のシェルを経由して外部と通信でき、接続中のすべての Android 端末を操作できます | [サンドボックスの動作を確認し、必要なアクセスを許可する](../../security/sandbox_ja.md) |
| `sandbox.disabled` | 真偽値 | `false` | `true` にすると、この Mac ではサンドボックスを無効にします | [サンドボックスの動作を確認し、必要なアクセスを許可する](../../security/sandbox_ja.md) |
| `hooks.writablePaths` | 文字列の配列 | なし(`<workspace>/data/` だけ) | `run-setup.sh` / `run-teardown.sh` に書き込みを追加で許可する場所(絶対パスか、`~/` で始まるパス) | [run の前後で処理を実行する](../writing/extending_ja.md#run-の前後で処理を実行する) |
| `services.runtime` | `"docker"` か `"apple"` | 未設定 | compose.yaml のサービスに使うコンテナのランタイム。未設定のときは使えるものを探し、1つだけ使えるならそれを使います。両方使えるときは自動では選ばずエラーになるので、その Mac で指定してください | [アプリが依存するサービス](../writing/services_ja.md) |
| `services.buildSources` | 文字列の配列 | なし | `build:` の context として、`scripts/` の下のほかに許可する場所。絶対パスで書きます(`~` は展開しません)。読み取り専用でマウントしてビルドします | [アプリが依存するサービス](../writing/services_ja.md) |
| `services.publishForPhysicalDevices` | 文字列(IPv4) | なし | 実機を含む run で、サービスの公開ポートをすべてのネットワークインターフェースで待ち受けることへの同意。この Mac の LAN の IPv4 アドレスを書くと、実機からそのアドレスでサービスに接続できます | [アプリが依存するサービス](../writing/services_ja.md)・[アプリの反応の速さを測る](../../response/measuring_app_response_ja.md) |
| `redactAccountValues` | 真偽値 | `false`(伏せない) | `true` にすると、レポート・実行ログ・結果 JSON の中の `account()` の値を `***` に置き換えます | [テストデータ・アカウント](../commands/dataset_ja.md) |
| `hostLoadPacing` | オブジェクト | 有効(`disabled` なし) | Mac の CPU 負荷が高い瞬間に、画面を変える操作の前に短い待ちを1回入れる「ステップの減速」。`disabled: true` で無効にし、`tiers`(`cpuPercentAtLeast` と `delayMs` の組の配列)で、待ちを入れる CPU 使用率と待ち時間を変えます | [並列実行](../running/parallel_execution_ja.md) |
| `hostLoadPacing.tiers` | 配列 | CPU 90% 以上で 200ms・95% 以上で 1000ms | 空の配列 `[]` にすると、待ちを入れません。値が正しくないときは既定値で動き、実行の開始時に警告が1回出ます | [並列実行](../running/parallel_execution_ja.md) |
| `usePhysicalDevices` | 真偽値 | `true`(使う) | `false` にすると、実機をテストに使いません。実行プロファイルに実機が書いてあっても、その実機を外して実行し、外した実機を警告に出します(実機しか無いプロファイルはエラーになります)。デバイスモニターの一覧にも表示しません。対象はこの Mac とランナー機の両方の実機で、シミュレータ・エミュレータには影響しません。モニターの設定タブ「デバイスモニター」の「実機をテストで使用する」で切り替えられます | [VSCode 拡張](../tools/vscode_extension_ja.md) |
| `retention` | オブジェクト | 下の表のとおり | ログ・録画・レポートなどの保持容量。このキーが無いときは、すべて既定値になります(「掃除しない」という意味ではありません) | [長く使うためのメンテナンス](../../in_action/maintenance_ja.md)・[VSCode 拡張](../tools/vscode_extension_ja.md) |
| `remoteHosts` | 配列 | なし | リモート実行に使うランナー機の登録一覧(`machine`・`host`・`dir`・`fmConcurrency`・`color`・`enabled`・`developerDir`) | [Mac を追加する](../../fleet/adding_mac_ja.md)・[リモート実行](../../fleet/remote_runners_ja.md) |
| `developmentTeam` | 文字列 | なし(実機のビルドはできない) | iOS 実機ブリッジの署名に使う Apple Developer の Team ID。環境変数 `FT_DEVELOPMENT_TEAM` が優先されます | [実機を追加する](../../fleet/adding_physical_devices_ja.md) |
| `bundleIDPrefix` | 文字列 | `com.example` | iOS 実機ブリッジの bundle id の先頭に付ける文字列。他のチームが登録済みのものと重ならない値にします。環境変数 `FT_BUNDLE_ID_PREFIX` が優先されます | [実機を追加する](../../fleet/adding_physical_devices_ja.md) |
| `issuerId` | 文字列 | `ユーザー名@ホスト名` | リモート実行で、誰が起動したかを記録するための自己申告の名前(認証には使いません)。環境変数 `FT_ISSUER` が優先されます | [リモート実行](../../fleet/remote_runners_ja.md)・[実機を追加する](../../fleet/adding_physical_devices_ja.md) |
| `fmConcurrency` | 整数 | `1` | **この Mac** で Apple Intelligence(Foundation Models)を同時に呼び出す数。1 以上の整数。環境変数 `FT_FM_CONCURRENCY` が優先されます。リモートのランナー機の値は、そのランナー機の登録(`remoteHosts` の `fmConcurrency`)に書きます | 調整の根拠は保守者向けの `docs/performance-tuning/` |
| `defaultProject` | 文字列 | なし | `--project` を省略したときに使うプロジェクト名。`fleetest project` でプロジェクトを改名・削除すると、自動で更新されます | [プロジェクトの作成](creating_project_ja.md) |
| `lastRunProfile` | オブジェクト(プロジェクト名 → 実行プロファイル名) | なし | 拡張が最後に選んだ実行プロファイルを記録するキー。**拡張が書き込むので、手動では編集しません** | — |
| `localMachineEnabled` | 真偽値 | `true` | 拡張の設定タブの「マシン有効」(この Mac の行)。`false` のときだけ保存されます。**拡張が書き込むので、手動では編集しません** | [VSCode 拡張](../tools/vscode_extension_ja.md) |

### `retention` の中身

値の単位はバイトです。run 単位や日単位ではなく、カテゴリ全体で保持する容量の上限を表します。使用量が上限の 90% を超えると、
90% に収まるまで古いものから削除します。値は拡張の「設定」タブの「ログ・録画」からも変えられます。

| キー | 既定 | 対象 |
|---|---|---|
| `deviceCapturesMaxBytes` | 2 GiB | Simulator でのテスト実行で残る添付ファイル |
| `recordingsMaxBytes` | 50 GiB | run の録画 |
| `eventLogsMaxBytes` | 2 GiB | シナリオごとの実行ログ |
| `reportsMaxBytes` | 2000 MiB | プロジェクトの `reports/` のレポート(Markdown とスクリーンショット) |
| `logsMaxBytes` | 100 MiB | ブリッジなどの `.fleetest/*.log` |
| `xcresultMaxBytes` | 5 GiB | XCUITest ランナーの結果バンドル |
| `sweepAfterRun` | `true` | run の完了後に、バックグラウンドで自動的に掃除するかどうか |

下限が効くのは、拡張の「設定」タブか `fleetest api retention --import` で上限を変えるときだけです。このファイルに手で書いた値は、警告なしでそのまま使われます。`0`(や単位を取り違えた小さな値)を書くと、削除してはいけないものを除いてすべて削除されます。下限は次のとおりです(`deviceCapturesMaxBytes` 1 GiB・`recordingsMaxBytes` 2 GiB・
`eventLogsMaxBytes` 100 MiB・`reportsMaxBytes` 100 MiB・`logsMaxBytes` 10 MiB・`xcresultMaxBytes` 1 GiB)。

### Link
- [index](../../index_ja.md)
