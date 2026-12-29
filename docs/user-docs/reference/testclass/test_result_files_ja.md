# テスト結果ファイル

[in English](test_result_files.md)

run を実行すると、成否にかかわらず何種類かのファイルが残ります。このページでは、それぞれの保存場所を説明します。
詳細は[結果の分析](../running/results_analysis_ja.md)を参照してください。

## Markdown レポート

`TestProjects/<プロジェクト>/reports/scenario-*.md` —— シナリオを実行するたびに、成否を問わず
出力されます。コードと同じ `scene → condition/action/expectation → ステップ` の階層に加え、
失敗時点の失敗メッセージと要素一覧、失敗時点のスクリーンショット(あれば)、自己修復が行われたときの
セレクタの修正案を含みます。iOS(inapp-boost・xcuitest モード)の失敗時のスクリーンショットは画面全体を
撮影します。そのため、権限の要求などの OS のアラートは、アプリの要素一覧には出なくても、スクリーンショットには写ります。

## run の要約

`TestProjects/<プロジェクト>/reports/run-<yyyyMMdd>-<HHmmss>-<16進8桁>.md` —— run ごとに1つ、
シナリオのレポートと同じ場所に出力されます(run のレポートが1つのフォルダにそろっているときは、そのフォルダ)。
先頭に run の情報(マシン・プロファイル・ローカル時刻の開始と終了・件数)と警告があり、その後に、失敗したシナリオの表、対象外のシナリオ、
再実行で取り消された記録、`<details>` で折りたたんだ成功の一覧が続きます。失敗したシナリオの表には、
シナリオ・デバイス・段階・コマンド・失敗の1行目・レポートへのリンクが出ます。デバイスが無かったり、中断したりして始まらなかったシナリオも、この表に含まれます。
その run で失敗したものだけを確認したいときは、このファイルから読み始めてください。パスは `run.json` の `summaryPath` に記録され、`fleetest run` は `→ run summary: <パス>`
と表示します。シナリオのステップの説明・コメントに日本語が含まれるときは日本語、
含まれないときは英語で書かれます(シナリオのレポートと同じ規則)。

## 結果 JSON

`results/runs/<YYYY-MM>/<runID>/` に、プログラムで読み取れる形式の記録が入ります。run 全体の記録は `run.json`、
シナリオ1本ごとの記録は `scenarios/<シナリオID>.json` です。CI での合否判定、ダッシュボード、
スクリプトによる失敗の分類には、これらのファイルを使います。各項目の意味は[結果の分析](../running/results_analysis_ja.md)にあります。
iOS では、どのモード(`inapp-boost` / `xcuitest`)で実行したかもここに残ります(シナリオごとの記録では `mode`、
`run.json` ではデバイスごとの `workerModes`)。コンソールでは各シナリオの見出しの末尾と、run の終わりの
`🔧 Modes:` の行に出ます。指定したモードで実行できなかったデバイスについては、`⚠️ … ran in xcuitest mode instead of inapp-boost mode — <理由>` と表示されます。

run ディレクトリ(`results/runs/<YYYY-MM>/<runID>/`)の直下には、ほかに次のファイルとフォルダが入ります。

- `events/<シナリオID>.ndjson` —— シナリオごとの実行ログ
- `host-metrics.ndjson` —— 実行中のホスト負荷の記録
- `superseded/` —— 再実行によって取り消された記録
- `services/<サービス>.log` —— compose.yaml のある run で、`run-setup.sh` か run が失敗したときのサービスのログ

Markdown レポートと同じ場所には、`scenario-<日時>-….failure.json` と `.png` も置かれます。

## JUnit XML

`fleetest run --junit <パス>` を付けると、JUnit XML 形式を読み込める CI システム向けに、
JUnit XML ファイルも出力されます。

## 録画

実行プロファイルの `record` が `true`(既定)のとき、デバイスごとに run 全体を録画し、
シナリオごとに1本の動画に切り出して `<runDir>/recordings/` に保存します。録画に
失敗しても、run は失敗になりません。録画しないときは `record: false` にします。

## ロケータのフィンガープリント

自己修復が有効なとき、`TestProjects/<プロジェクト>/.fleetest/locator-fingerprints.json` に、
各セレクタで最後に直接見つかった要素の型・ラベル(入力欄はプレースホルダも)が保存されます。
これにより、アプリ側で id やラベルが変わり、ソースのセレクタが古いままになっていても、フィンガープリントを照合して対象の要素を見つけられます。
詳細は[自己修復](../running/self_healing_ja.md)を参照してください。

## 直近の結果(`--failed` 用)

`TestProjects/` があるフォルダ(テストパッケージの直下)の `.fleetest/last-results/<プロジェクト>/<プロファイル>/`(プロジェクト内の `.fleetest/` とは別の場所です)には、**その実行プロファイルでの**
直近の run でどのシナリオが成功/失敗したかが記録されます。`fleetest run --failed` は、この記録を
使って、失敗したシナリオだけを再実行します。記録はプロファイルごとに分かれているので
(プロファイル無しの実行の記録も別に分かれています)、あるプロファイルでの成功によって、別のプロファイルでの
失敗が見えなくなることはありません。

## VSCode 拡張から

拡張の Test Explorer は各テストの成否を直接表示し、生成された Markdown レポートを
「レポートを開く」からそのまま開けます。

### Link
- [index](../../index_ja.md)
