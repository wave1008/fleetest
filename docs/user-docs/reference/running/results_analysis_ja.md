# 結果の分析(fleetest results・ダッシュボード)

[in English](results_analysis.md)

`fleetest run` と `fleetest api run` は、実行のたびに結果を
`TestProjects/<name>/results/` へ追加します。このページでは、`fleetest results` コマンドと
失敗の調べ方を説明します。JSON スキーマの正式な定義は
[結果 JSON のスキーマ](../../../results-json.md)(日本語)にあります。

## 構成

```
results/runs/<YYYY-MM>/<runID>/
  run.json                     ... この run 全体
  scenarios/<シナリオID>.json  ... シナリオ1回分の実行結果
  scenarios/<シナリオID>~2.json ... 同一 run 内の再実行(連番)
  events/<シナリオID>.ndjson   ... そのシナリオの実行ログ(後述の `fleetest results log` 参照)
  events/.inflight-<UUID>.ndjson ... 書き込み途中(または途中で kill されて確定しなかった)実行ログ
  superseded/<シナリオID>[~N].<k>.json ... 再実行で取り消した記録
  events/superseded/<シナリオID>[~N].<k>.ndjson ... 同じ取り消しの実行ログ
  host-metrics.ndjson          ... 実行中のホスト負荷(cpu/gpu/mem)
```

レポートのフォルダにも、run ごとに Markdown の要約が出力されます。要約では失敗したシナリオが先頭に並び、各シナリオのレポートへのリンクが付きます。パスは `run.json` の `summaryPath` です([テスト結果ファイル](../testclass/test_result_files_ja.md)参照)。

`results/` には新しい結果が追加されるだけで、既存の結果は書き換えられません。git の管理対象外です(`.gitignore` に入っています)。`runID` は `<UTC の時刻>Z-<16進8桁>` の形なので、別のマシンの結果とパスが重なりません。他のマシンの結果は git では共有されませんが、月のフォルダごと手動でコピーすれば取り込めます。`run --runner` でディスパッチした run の結果は自動で回収されます。

## `fleetest results` コマンド

| コマンド | 説明 |
|---|---|
| `fleetest results list [--since <期間>] [--limit <n>]` | run を新しい順に一覧表示する |
| `fleetest results summary [--scenario <id>]` | シナリオ別の実行回数・成功率・所要時間を集計し、成功率が低い順に表示する。run が中断されて始まらなかったシナリオは成功率に含めない。`--scenario` にはシナリオ ID かクラス名(そのクラスの全シナリオ)を指定できる。`flaky` と同じく、(シナリオ, バリアント, プラットフォーム) ごとに1行になる(`variants` の無い run にバリアントは無い) |
| `fleetest results flaky [--min-runs <n>]` | 成功することも失敗することもあるシナリオを、不安定な順に一覧表示する((シナリオ, バリアント, プラットフォーム) ごとに1行) |
| `fleetest results trend --scenario <id>` | 1つのシナリオの実行履歴を時系列で表示する(`--scenario` には `Class.method` の形の完全なシナリオ ID を指定する。バーの長さはプラットフォームごとの尺度で表す) |
| `fleetest results devices` | ワーカー(デバイス)別・プラットフォーム別の実行回数と成功率を集計する。名前が同じでも、別のマシンのデバイスは別の行になる |
| `fleetest results slow [--limit <n>]` | シナリオを平均所要時間が長い順に一覧表示する(`--since` で指定した期間の全体で集計) |
| `fleetest results response` | レスポンス計測の run(`responseMeasurement=true`)について、最初のフレームまでの時間(サンプル数・中央値・p90・busy 件数)と、次の操作ができるようになるまでの時間(サンプル数・中央値・p90)をステップごとに表示する。最初のフレームまでの時間には、同じマシン・同じデバイスでの前回の計測 run との差も付く。シナリオ内の (scene, section, command, description, 出現順) が一致するものを同じステップとして扱う。マシンかデバイスが違う run とは比べない。[レスポンス計測](./response_measurement_ja.md)参照 |
| `fleetest results insights` | 実行履歴を10種の検査にかける。[`insights` が検知するもの](#insights-が検知するもの)を参照 |
| `fleetest results log <runID> [--scenario <id>]` | run の実行ログをシナリオごとに表示する。[シナリオの実行ログを読む](#シナリオの実行ログを読む)を参照 |
| `fleetest results frames <runID> --scenario <id>` | シナリオの録画からフレームを切り出し、録画時刻とそのとき実行中のステップを添えて、1枚の PNG(コンタクトシート)にまとめる(既定は最初に失敗したステップと、その直前の5秒)。ほかのオプション: `--device`・`--variant`(複数のバリアントで録画したとき)・`--steps`・`--seconds-before`・`--every`・`--out`・`--json` |

どのコマンドでも `--project` を使えます。`log` と `frames` 以外では、`--since <期間>` と `--variant <名前>` も使えます。
`--since` には、`30d`/`12h` のような相対値か、`YYYY-MM-DD`(その日の **UTC** 0時から)を指定します。既定は `90d` です。表に出る時刻はローカル時刻です。`--variant` は、実行プロファイルの `variants` に書いたバリアントのうち、指定したものの記録だけに絞ります(`variants` の無い run の記録は除かれます)。`frames` の `--variant` は、切り出す録画を選ぶための指定です。`log` 以外では、結果を1行の JSON で出力する `--json` も使えます。正確なフラグは
`fleetest results <サブコマンド> --help` で確認してください。

## シナリオの実行ログを読む

`fleetest results log <runID>` は、`events/<シナリオID>.ndjson` をもとに、各シナリオの実行ログをすべて
表示します。内容は `fleetest run` の実行中に表示されるものと同じで、合否の記号が付いた
各ステップ、scene、stdout/stderr への `print()` の出力のほか、実行の打ち切り(出力の途切れ・全体の制限時間)など Mac 側からの通知も
含みます。`<runID>` には `latest` も指定できます。`--scenario <id>` を付けると1つのシナリオだけに絞り、
`--raw` を付けると元の NDJSON の行を整形せずにそのまま出力します(このとき、シナリオごとの見出しは stderr へ出るので、stdout は NDJSON だけになります)。

古い run や、[ログ・録画のクリーンアップ](../tools/vscode_extension_ja.md#ログ録画のクリーンアップ)で `events/` が
すでに削除された run には、実行ログがありません。その場合は、実行ログが無いことを stderr に出力し、0 以外の exit code で終了します。シナリオが1本も始まらないうちに
中断された run や、デバイスの準備中に中止された run にも実行ログは無く、その理由がメッセージに表示されます。凍結や環境エラーが原因で
再実行されたシナリオでは、再実行前の記録も「(superseded)」という見出しで表示されます。run が強制終了されて
書き込みの途中で残ったログは、「(incomplete)」という見出しで表示されます。

## `insights` が検知するもの

`insights` は、記録された結果から、**複数の run を通して見ないと分からない傾向**を報告します。
検査は10種あり、検知した内容を severity 付きで1行ずつ表示します。

| kind | severity | 出る条件 |
|---|---|---|
| `newFailure` | critical | 続けて成功していたシナリオが失敗した(退行の疑い) |
| `consecutiveFailures` | critical | シナリオが複数の run で連続して失敗している |
| `infraFailures` | warn | アサーションの失敗とは**異なる形**の失敗が繰り返されている(下の注記を参照) |
| `selectorDecay` | warn | そのシナリオで、自己修復やフォールバックに頼って成功することが増えている |
| `healReliance` | warn | 1つのセレクタが、自己修復(ロケータのフィンガープリント照合)でしか成功していない(提案されたセレクタを適用する) |
| `unsettledSteps` | warn | 画面がまだ動いている間に、次のステップへ進んだ(実行結果が不安定になる前兆) |
| `deviceBias` | warn | 失敗が特定のワーカー/デバイスに偏っている |
| `durationRegression` | warn | シナリオの所要時間が、そのシナリオの過去の実績より延びた |
| `unfinishedRuns` | info | 完了しなかった run がある(クラッシュ・強制終了の可能性) |
| `retiredScenarios` | info | 結果は残っているが、すでに実行されなくなったシナリオがある(上の検査の対象からは除外される) |

> **`infraFailures` と「原因」について。** この行は、**環境に問題があったと断定するものではありません**。
> run がタイムアウトした失敗と、1ステップにも到達しないまま `errorLogs` だけを残して終わった失敗を数え、
> アサーションの失敗の件数と並べて示すだけです。失敗の大半がこの形になっている
> シナリオは、アサーションで失敗しているシナリオとは**別の観点で**調べる価値があることを
> 示しています。アプリが重かったのか、マシンの負荷が高かったのかは、
> ツール以外の情報も使って自分で判断してください。

シナリオ名が付く行(上の表のうち `unfinishedRuns`/`retiredScenarios` を除くすべて)は、scenarioID
ごとではなく、**(シナリオ, platform)** の組ごとに出ます。同じシナリオ ID を `ios` と `android` の
両方で実行するプロジェクト(Compose Multiplatform の E2E など)では、platform ごとに別の行になります。
両方をまとめると、無関係な合否や所要時間の履歴が混ざり、誤った傾向に見えるためです。`fleetest results slow`
も同じ単位で行を分けます。デバイスはマシンごとに区別します。`deviceBias` は、名前が同じでも別のマシンのデバイスは別のデバイスとして数えます。`durationRegression` は、シナリオの履歴をマシンごとに比べます(記録が複数のマシンにまたがるときは、メッセージにマシン名が付きます)。

## 失敗した run の読み方

ツールは、観測できる事実だけを記録します。失敗の原因が環境にあったかどうかは判定しません(アプリが
重いのか、マシンの負荷が高いのかを、外からは区別できないためです)。

| 知りたいこと | 確認する欄 |
|---|---|
| どのフェーズで失敗したか | `failedSteps[].section` = `condition` / `action` / `expectation` / `beforeAll` / `setUpDevice` / `beforeEach` / `afterEach` / `afterAll` / `tearDownDevice` |
| どのコマンドで失敗したか | `failedSteps[].command` |
| どのような種類の失敗か | `failedSteps[].failureKind`(下記) |
| そのステップで何が起きていたか | `failedSteps[].notes`(`interruption-dismissed` など) |
| ステップに1つも到達しなかったか | `failedSteps` が空かどうか。空のときは `errorLogs` / `skipKind` を確認する |
| run の途中で使えなくなったデバイスがあるか | `run.json` の `workerAnomalies` |
| iOS のどのモードで実行されたか | シナリオごとのモードは `mode`(`inapp-boost` / `xcuitest`)。デバイスごとのモードは `run.json` の `workerModes` で、指定したモード(`requested`)、実際のモード(`effective`)と、両者が違うときの理由(`reason`。例: 実機のアプリに in-app ブリッジを注入できず、xcuitest モードで実行した)が入る。inapp-boost モードで XCUITest ブリッジを使って実行したステップには、`note` 欄に `fell back to XCUITest` が入る(`timeline[].note`。実行ログではステップの行の下に `⚠️ fell back to XCUITest` と出る)。`steps.passedViaFallback` はこれとは別で、セレクタの代替候補で要素が見つかったステップの数 |
| 1 台だけ遅かったか | `run.json` の `slowWorkers`。記録されるのは、そのデバイスの画面取得時間の中央値が他のデバイスの 10 倍以上かつ 1 秒以上のとき、または、中央値は正常でも画面取得の 5 回以上(2 割以上)が 2 秒を超え、他のデバイスではそれがほとんど起きていないとき。**警告だけで、デバイスは除外しない**。デバイスが 1 台の run では記録されない |

`failureKind` の値: `selector-syntax`(セレクタの構文誤りを、デバイスを操作する前の検証で検出した)、`argument-rejected`(負の秒数など、引数が正しくないため、何も送る前に失敗にした。デバイスは操作していない)、`not-found`
(スクロールして探しても、ロケータに一致する要素が見つからなかった)、`assertion`(値や状態が期待と違った)、
`driver-unreachable`(ブリッジに接続できなかった)、`app-not-running`(iOS で、対象のアプリがクラッシュなどにより途中で終了していた)、`driver-error`(ブリッジがエラー応答を返した)、`stale-ref`(取得した要素が動いたか消えたため、ブリッジが操作を送る前に中止した。操作はアプリに届いていない。決められた範囲で再試行しても成功しなかったときだけ失敗になる)、
`timeout`、`app-not-installed`、`app-stopped-by-session`(シナリオが `terminateApp` で終了したアプリを、起動し直さずに操作した)、`app-in-background`(iOS で、`home()` を実行したか別のアプリへ移動した後、対象のアプリを前面に戻さずに操作した)、`system-ui-covered`(OS のシステム UI がアプリを覆っていた。`iosAlertHandler` を登録している間の権限アラートや、
`appSwitcher()` で開いたアプリスイッチャーなど)、`display-not-applied`(iOS の `inapp-boost` モードで、設定した外観・文字サイズがアプリに反映されていなかった)。`failureKind` が無いときは、**ツールが失敗の種類を判断できなかった**
ことを意味します。推測で値を入れることはありません。

```bash
# 失敗したシナリオを「フェーズ × failureKind × コマンド」で数える
jq -r 'select(.passed==false) | .failedSteps[0]
       | "\(.section // "-")\t\(.failureKind // "-")\t\(.command // "-")\t\(.description)"' \
  results/runs/2026-08/*/scenarios/*.json | sort | uniq -c
```

## VSCode で見る

コマンドパレットの **「fleetest: 結果ダッシュボードを開く」** を実行すると、結果をまとめたパネルが開きます。表示される内容は、注意が必要な点、前回との比較、
直近の実行の一覧、シナリオ別の成功率と所要時間(絞り込みと並べ替えができます)、不安定(flaky)なシナリオ、
デバイスの状態です。デバイスの状態は1台につき1行で、デバイスモニターでの現在の状態とストレージ、run の履歴から数えた回数(run から除外された回数・
再実行・run 前の除外・修復・回復操作・アプリのクラッシュ)が並びます。

集計方法は `fleetest results` と同じです。
集計期間はツールバーから 5分/10分/1時間/3時間/8時間/16時間/1日/2日/3日/7日/30日/90日 に切り替えられます。詳細は
[VSCode 拡張](../tools/vscode_extension_ja.md)の「結果ダッシュボード」を参照してください。

## CI

`fleetest run --junit <path>` を使うと、JSON の結果に加えて、CI のテストレポート用に JUnit XML レポートを出力します。
詳細は [CI 連携](../../in_action/ci_ja.md) を参照してください。

### Link
- [index](../../index_ja.md)
