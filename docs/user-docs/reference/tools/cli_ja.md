# CLI リファレンス(fleetest のサブコマンド)

[in English](cli.md)

`fleetest` のサブコマンドを用途別に並べた一覧です。各コマンドの引数の全体は `--help` で確認できます。
どんなコマンドがあり、どのページを参照すればよいかを調べるときに使います。

## 呼び方

このドキュメントで `fleetest` と書いているコマンドは、作業フォルダの隣に fleetest をクローンした既定の構成では
`../fleetest/.build/debug/fleetest` を指します([クイックスタート](../../quick-start_ja.md)参照)。
fleetest のクローン内で作業している場合は `swift run fleetest` でも同じです。

```bash
../fleetest/.build/debug/fleetest --help                  # サブコマンドの一覧
../fleetest/.build/debug/fleetest help run                # サブコマンドの詳しいヘルプ
../fleetest/.build/debug/fleetest help bridge up          # 子コマンドの詳しいヘルプ
../fleetest/.build/debug/fleetest bridge --help           # 子コマンドの一覧
```

`fleetest help <サブコマンド>` で、そのサブコマンドの全オプションと既定値が表示されます。
`bridge`・`project`・`profile`・`devices`・`results`・`remote`・`services`・`hooks`・`monitor`・`job`・`vision`・`api` は
子コマンドがあります。`fleetest --version` は `<git の短い revision> (protocol <版>)` を表示します(これとは別に、プロトコル版だけを JSON で返す `fleetest api version` もあります)。

## 準備と診断

| コマンド | 説明 | 主なオプション | 詳細 |
|---|---|---|---|
| `init` | 利用者のパッケージ(SPM で fleetest に依存する `Package.swift` と最初のテストプロジェクト)を作る | `--no-project`・`--name` | [クイックスタート](../../quick-start_ja.md) |
| `doctor` | Foundation Models・Xcode・Simulator の状態を事前に確認する。確実に古いと分かるブリッジは停止する | `--fm-only`・`--roots-only`・`--bundle <zip ファイル>` | [トラブルシューティング](../../in_action/troubleshooting_ja.md) |

`doctor --bundle <zip ファイル>` は、問題を報告するときに添付する診断ログの zip を書き出します(zip はどこにも送信されません)。`fleetest-diag.zip` のように、ファイル名まで指定してください。既存のフォルダを指定するとエラーになります。同じ名前のファイルがあれば置き換えます。

## プロジェクトとプロファイル

| コマンド | 説明 | 主なオプション | 詳細 |
|---|---|---|---|
| `project create <名前>` | テストプロジェクトの雛形を作り、`Package.swift` に登録する | — | [テストプロジェクトの作成](../project/creating_project_ja.md) |
| `project list` | テストプロジェクトと、`Package.swift` への登録状況を一覧する | — | 同上 |
| `project sync` | `TestProjects/` を走査し、`Package.swift` のマーカー部分を作り直す(手動でコピーした後や git pull の後の再同期に使う) | — | 同上 |
| `project lint-selectors` | シナリオの `#id` セレクタと契約(`ui-contract.md`)のずれを検査する(`#id` のみ) | `--project`・`--contract` | 同上 |
| `project copy <元> <新>` | テストプロジェクトを別名で複製する(reports / results / `.fleetest` の状態は除く) | — | 同上 |
| `project rename <旧> <新>` | テストプロジェクトの名前を変え、`Package.swift` を更新する | — | 同上 |
| `project delete <名前>` | テストプロジェクトをゴミ箱へ移し、`Package.swift` から外す | `--yes`(必須。付けないと何もしない) | 同上 |
| `profile setup` | アプリプロファイルと実行プロファイルを、整合した内容で作る(冪等) | `--platform`・`--app-id`・`--auto-device`・`--count`・`--accept-licenses`・`--app-path` | [プロファイル](../project/profiles_ja.md) |
| `profile list` | 実行プロファイルと構成要素を一覧し、この Mac での解決結果を表示する | `--project` | 同上 |

実行プロファイルの設定項目は[実行プロファイルの設定項目](../project/run_profile_ja.md)にあります。

## 実行と結果

| コマンド | 説明 | 主なオプション | 詳細 |
|---|---|---|---|
| `run` | Swift DSL のシナリオを実行する | `--profile`・`--scenario`・`--folder`・`--failed`・`--dry-run`・`--set`・`--junit`・`--runner`・`--fleet` | [シナリオの実行](../running/running_scenarios_ja.md) |
| `run-file <ファイル>` | 登録していない `.swift` のシナリオをそのまま実行する(プロファイルは既存のプロジェクトから借りる) | `--project`・`--profile`・`--scenario` | [シナリオの実行](../running/running_scenarios_ja.md) |
| `job begin` / `job end` | 複数の `run` を順に起動するスクリプトや CI で、予定の run を先に宣言する(VSCode 拡張の run ボードに「あと何本待機しているか」が表示される)。`job begin` は予定を登録するだけで、run の起動はしない | `begin`: `--title`(必須)・`--owner-pid`(必須)・`--run <プロジェクト>:<プロファイル>`(繰り返し)/ `end`: `--id` | [下の節](#待機中の-run-をジョブとして表示する) |
| `draft-from-testbase` | テストベース(`docs/testbases/*.md`)からシナリオの下書きを作ってファイルに書く(AI が実際に行った操作から下書きを作って返す MCP の `ft_draft_scenario` とは別の機能) | `--testbase`・`--name`・`--no-fm`・`--dry-run` | [テストベースとシナリオの下書き](../running/testbases_ja.md) |
| `results list` | run を新しい順に一覧する | `--since`・`--limit`・`--json` | [結果の分析](../running/results_analysis_ja.md) |
| `results summary` | シナリオごとの実行回数・成功率・所要時間を集計する(成功率の低い順) | `--scenario`・`--since`・`--json` | 同上 |
| `results flaky` | 成功と失敗の両方があるシナリオを、結果のばらつきが大きい順に一覧する | `--min-runs`・`--since` | 同上 |
| `results trend` | 1本のシナリオの実行履歴を時系列で表示する | `--scenario`(必須)・`--since` | 同上 |
| `results devices` | ワーカー(デバイス)ごと・プラットフォームごとの実行回数と成功率を集計する | `--since`・`--json` | 同上 |
| `results slow` | 平均所要時間の長い順にシナリオを一覧する | `--limit`・`--since` | 同上 |
| `results response` | レスポンス計測の run の応答時間(最初のフレームまで・操作可能まで)をステップごとに集計し、同じマシン・同じ端末での前回との差を表示する | `--since`・`--json` | [レスポンス計測](../running/response_measurement_ja.md) |
| `results insights` | 注意すべき兆候(退行・連続失敗・アサーション以外の失敗・古くなったセレクタ)を検出する | `--since`・`--json` | [結果の分析](../running/results_analysis_ja.md) |
| `results log <runID>` | run のシナリオごとの実行ログ(`events/*.ndjson`)を表示する。runID に `latest` も使える | `--scenario`・`--raw` | 同上 |
| `results frames <runID>` | シナリオの録画からフレームを切り出し、録画時刻とそのとき実行中のステップを添えた PNG 1枚のコンタクトシートにする(既定は最初に失敗したステップと、その直前の5秒) | `--scenario`(必須)・`--device`・`--variant`・`--steps`・`--seconds-before`・`--every`・`--out`・`--json` | 同上 |
| `clean` | 古い録画・実行ログ・レポート・ログ・Simulator の添付・xcresult を削除する。上限の 90% を超えたカテゴリを、90% に収まるまで削除する | `--dry-run`・`--recordings`・`--event-logs`・`--reports`・`--logs`・`--device-captures`(Simulator の添付)・`--xcresult`・`--simulator-poster-cache`(停止中の Simulator の壁紙キャッシュ。指定したときだけ削除する) | [長く使うためのメンテナンス](../../in_action/maintenance_ja.md) |

### 待機中の run をジョブとして表示する

ここでの「ジョブ」は、これから実行する run の予定の一覧です(CI のジョブとは別のものです)。

```bash
FLEETEST=../fleetest/.build/debug/fleetest   # このページの「呼び方」を参照
FT_JOB_ID=$("$FLEETEST" job begin --title nightly --owner-pid $$ --run App:ios --run App:android) && export FT_JOB_ID
trap '"$FLEETEST" job end --id "$FT_JOB_ID" || true' EXIT
trap 'exit 130' INT TERM
rc=0
"$FLEETEST" run --project App --profile ios || rc=1
"$FLEETEST" run --project App --profile android || rc=1
exit $rc
```

- `job begin` は標準出力にジョブの ID を1行だけ出力します。環境変数 `FT_JOB_ID` に入れて **`export` してください**
  (`export` しないと `run` に渡らず、run ボードの「run」「待機中」の数が変わりません)。ジョブは表示のためだけの機能です。例の書き方
  (`&& export`・trap の `|| true`)なら、`begin` や `end` が失敗してもテストの結果は変わりません。`set -e` を有効にしていても止まりません
  (Jenkins の `sh` ステップは既定で `set -e` です)
- `trap 'exit 130' INT TERM` は、Ctrl-C や CI のジョブの中止で実行中の run を止めたときに、スクリプト全体を終わらせるための行です
  (この行が無いと、止めた run の次の `run` が始まります)。Jenkinsfile では `sh '''…'''`(単一引用符3つ)で囲みます(二重引用符で囲むと、
  `$$` や `$(…)` が Jenkins 側で解釈されます)
- `run` は、プロジェクト名とプロファイル名がどちらも `--run` と完全に一致する予定を、待機 → 実行中 → 成功(終了コード 0)・失敗(それ以外)と
  進めます。Ctrl-C・CI のジョブの中止・強制終了で止まった run は「中止」になります。`--profile` を省いた run や、宣言に無い組み合わせの run を実行すると、
  予定が1本追加され(「run N/M」の M が増えます)、宣言した予定は待機のまま残ります。`--dry-run` の実行では予定は進みません。
  `--runner` で別のマシンへ送る run や、`--target` を複数指定した run でも、同じように予定が進みます
- `--owner-pid` には、ジョブの最後の run が終わるまで生きているプロセスの PID を渡します(通常はそのスクリプトの `$$`)。
  そのプロセスが終わると、ジョブは `end` を呼ばなくても run ボードから消えます。**`begin`・すべての `run`・`end` は同じシェルに書いてください**
  (Jenkins なら1つの `sh` ステップに書きます。ステップを分けると、`begin` のシェルが終わった時点でジョブが消え、`FT_JOB_ID` も次のステップへ渡りません)。
  対話のターミナルで試すときは、`$$` がそのターミナルのシェルを指すので、`end` を実行するかターミナルを閉じるまでジョブが残ります
  (その間は、モニターの「全て終了」も押せません)
- `job end` はジョブを run ボードから消します(結果は各 run のレポートに残ります)。実行しなかった予定は、`end` を実行するまで待機に数えられます
- `job begin` は `fleetest run` を実行するのと同じ Mac で実行します。同じ Mac で複数のジョブを同時に宣言できます(run によって予定が進むのは、
  その run の `FT_JOB_ID` のジョブだけです)。ただし1台の Mac で同時に実行できる run は1本なので、重なる可能性のある run には `--wait-lock` を付けます
  (順番を待っている間も「実行中」に数えられます)

## デバイスとブリッジ

| コマンド | 説明 | 主なオプション | 詳細 |
|---|---|---|---|
| `devices up` | 実行プロファイルのデバイスを起動する(同時に 2 台まで。起動済みのデバイスは対象外) | `--profile`・`--no-bridge`・`--device-machine` | [シナリオの実行](../running/running_scenarios_ja.md) |
| `devices down` | ブリッジを止め、Simulator / Emulator を停止する(実機は停止せず、ブリッジだけを止める)。`--profile` を付けると、そのプロファイルのデバイスだけを止める。`--profile` を付けないと、この Mac に加えて、登録済みのランナー機のデバイスとブリッジも SSH 経由で止める(手元のデバイスだけを止めたいときは `--profile` を付ける)。なお、`devices up` の対象はこの Mac だけ | `--profile`・`--device-machine`・`--force` | [並列実行](../running/parallel_execution_ja.md) |
| `bridge up` | ブリッジを起動して常駐させる(iOS: Simulator のランナー / Android: デバイス上のサーバー) | `--device`・`--port`・`--physical`・`--platform`・`--with-sample-app`(iOS のみ。SampleApp もビルドしてインストールする) | [並列実行](../running/parallel_execution_ja.md) |
| `bridge down` | ブリッジを止める | `--port`・`--all`・`--platform`・`--force` | [並列実行](../running/parallel_execution_ja.md)・[実機を追加する](../../fleet/adding_physical_devices_ja.md) |
| `bridge status` | ブリッジの状態を表示する | `--platform`・`--port`・`--serial` | [トラブルシューティング](../../in_action/troubleshooting_ja.md) |
| `install <パッケージ>` | パッケージからアプリをインストールする(iOS: `.app` / Android: `.apk` か `.apks`) | `--platform`・`--port`・`--serial` | 下の「デバイスをコマンドで操作する」 |
| `launch <bundle-id>` | テスト対象のアプリを起動する | 同上 | 同上 |
| `terminate` | テスト対象のアプリを終了する(Android では、fleetest が最後に起動したアプリを終了する。起動した記録が無ければ失敗する) | 同上 | 同上 |
| `monitor pause` | この Mac のデバイスモニター(観測と配信)を止める | `--for <分>` | [レスポンス計測](../running/response_measurement_ja.md) |
| `monitor resume` | 止めたモニターを再開する(冪等) | — | 同上 |
| `monitor status` | モニターを止めているかどうかを表示する | — | 同上 |

`monitor pause` は、性能を測る実行(`run --performance`)の前などに使います。モニターの定期取得を止め、VSCode 拡張に配信用ヘルパーを終了させます
(モニターのプロセスは kill しません。kill しても拡張がすぐに起動し直すためです)。`--for` の時間が過ぎると自動で解除されます。

## デバイスをコマンドで操作する

MCP の `ft_*` ツール([MCP サーバー](./mcp_server_ja.md))と同じ操作の CLI 版です。ブリッジが起動している端末に対して、
画面の読み取りと基本の操作を直接行います。シナリオを書く前に画面を調べたり、問題の原因を切り分けたりするときに使えます。
対象の端末は、共通のオプション `--platform`(ios / android。既定 ios)・`--port`(iOS のブリッジのポート。既定 8123)・
`--serial`(Android の端末。接続が 1 台だけなら省略可)で指定します。

| コマンド | 説明 | 主なオプション |
|---|---|---|
| `snapshot` | 今の画面のアクセシビリティツリーを(圧縮して)表示する | `--json`(生の JSON) |
| `tap` | 座標をタップする | `--x`・`--y`(iOS は pt・Android は px。`snapshot` が表示する枠と同じ単位) |
| `type <テキスト>` | フォーカスしている要素へテキストを入力する | — |
| `swipe <方向>` | スワイプする(方向は up / down / left / right) | — |
| `press` | 座標を長押しする | `--x`・`--y`・`--hold-seconds`(10 秒まで)・`--max-gesture-seconds`(この1回だけ 60 秒まで延ばす) |
| `screenshot` | スクリーンショットを保存する | `-o` / `--output`(既定 `screenshot.png`) |

`install`・`launch`・`terminate` にも同じ宛先オプションを指定できます。要素を参照番号で指定して操作するときは MCP のツール(`ft_tap` など)を使います。

## サービスと hooks

| コマンド | 説明 | 主なオプション | 詳細 |
|---|---|---|---|
| `services up` | `scripts/compose.yaml` が宣言するサービスを起動し、`services down` まで常駐させる(探索・ライブ操作・シナリオ作成用。run を実行すると、run がこのサービスを引き継いで起動し直す) | `--profile`・`--physical`・`--serial` | [アプリが依存するサービス](../writing/services_ja.md) |
| `services down` | `services up` で起動したサービスを止める(run が管理しているサービスは止めず、run に任せる) | `--profile` | 同上 |
| `services status` | このワークスペースのサービスの貸出・ロック・ランタイム資源を表示する | `--profile` | 同上 |
| `services pull` | `compose.yaml` が宣言するイメージを run の前に取得する(初回は中継用イメージもビルドする) | `--refresh` | 同上 |
| `services load` | レジストリに接続できない Mac で使うために、tar アーカイブからイメージをコンテナランタイムへ読み込む | — | 同上 |
| `services reset` | このワークスペースのサービスのコンテナ・ネットワーク・ボリュームと、貸出の記録を消す | `--force`(常駐中の `services up` を止めてから消す。コンテナのランタイムの接続先が変わっていれば、前の接続先の記録も消す) | 同上 |
| `hooks reap` | 後処理の前に異常終了した run が残した teardown スクリプトを実行する | `--quiet` | 同上 |

## フリート

| コマンド | 説明 | 主なオプション | 詳細 |
|---|---|---|---|
| `remote setup <マシン>` | リモートの Mac を `--runner` の送り先として用意する(冪等) | `--remote-dir`・`--skip-verify` | [Mac を追加する](../../fleet/adding_mac_ja.md) |
| `remote machines` | マシンの登録(手元で使う別名と SSH の宛先の対応)を管理する。子コマンドは `list`(既定)・`add`・`remove` | `add <マシン> --host <宛先>` | [リモート実行](../../fleet/remote_runners_ja.md) |
| `remote status` | ランナー機の到達性・ログイン状態・git の版・ツールチェーン・空きディスクを表示する | `--runner`・`--fm`・`--json` | 同上 |
| `remote align` | 手元の作業ツリー(コミットしていない変更を含む)をランナー機へ送ってビルドする(`remote setup` のうち、版を合わせる処理だけを行う)。`--tool-rev` を付けると、代わりにそのコミットを送る | `--remote-dir`・`--tool-rev` | 同上 |
| `remote exec <マシン> -- <引数>` | ランナー機で `fleetest <引数>` を実行し、出力と終了コードを中継する | `--remote-dir`(`--` の前に書く) | 同上 |
| `remote clean` | ランナー機に残っているブリッジ・Simulator を止め、`--keep-days` の日数より古い結果・レポートなどを消す | `--runner`・`--keep-days`・`--dry-run`(消す対象を表示するだけ)・`--ignore-lock`(実行中の run を止める) | 同上 |
| `remote unlock` | 異常終了した dispatch が残したロックを解除する(実行中の run のロックは、`--force` を付けない限り解除しない。別の Mac が作ったロックの解除にも `--force` が必要) | `--runner`・`--force` | 同上 |
| `remote lock` | run 以外で重い処理(ビルド・テスト)を実行するスクリプト用。そのマシンの dispatch.lock を、待たずに取得する(`--release` で解放する) | `<runner>` か `local`・`--holder-pid`・`--release` | 同上 |
| `remote teardown` | ランナー機のベースディレクトリを削除する(破壊的) | `--remote-dir` | 同上 |

`run` の `--runner`(1 台のランナー機へ送る)・`--fleet`(フリート定義で複数のマシンへ送る)・`--split`・`--broadcast`・
`--wait-lock` は[リモート実行](../../fleet/remote_runners_ja.md)と[並列実行](../running/parallel_execution_ja.md)にあります。

## 画像

| コマンド | 説明 | 主なオプション | 詳細 |
|---|---|---|---|
| `vision capture` | 画面の要素を、アクセシビリティの枠に合わせて切り出し、画像分類器の学習用画像として保存する | `--classifier`・`--label`・`--selector`(いずれも必須)・`--name` | [画像の検証](../commands/image_assertion_ja.md) |
| `vision check` | 必要なら分類器を学習し、各分類器が見分けられない学習用画像を警告として報告する(終了コードは常に 0) | `--classifier`・`--project` | 同上 |

## 外部ツール向け(api)

`api` は、VSCode 拡張や MCP サーバーのような外部ツールが使う**プログラム向けのコマンド**です(結果は標準出力に JSON か NDJSON で、
診断は標準エラー出力に出ます)。人が日常的に入力するものではありません。ここでは代表的な子コマンドだけを挙げます。すべての子コマンドは
`fleetest api --help` で確認できます。

| 子コマンド | 説明 |
|---|---|
| `api list-scenarios` | ソース位置(ファイルと行)付きのシナリオ一覧を JSON で出す |
| `api steps` | シナリオを dry-run し、ステップの一覧に相当する内容を JSON で出す |
| `api run` | シナリオを実行し、イベントを NDJSON で出し続ける |
| `api monitor` | 実行プロファイルのデバイスを一定間隔で観測し、状態と画面を NDJSON で出し続ける |
| `api list-devices` | この Mac のデバイスと現在の状態を一度だけ評価して JSON で出す |
| `api validate-profile` | プロファイル(apps / runs)の JSON を検証する |
| `api results` | 結果データベースを集計する(`fleetest results` のプログラム向けの版) |
| `api retention` | 保持容量(クリーンアップの上限)の方針を読み取り・更新する |
| `api install-ios-runtime --version <SDK の版>` | 選択中の Xcode の iOS Simulator ランタイムを導入する(NDJSON)。導入済みなら何もしない。Xcode の SDK と違う版は拒否する。VSCode 拡張の「デバイスを追加」が、デバイスを作る前に1回だけ呼ぶ |

拡張の使い方は [VSCode 拡張](./vscode_extension_ja.md)、MCP は [MCP サーバー](./mcp_server_ja.md)を参照してください。

### Link
- [index](../../index_ja.md)
