# テスト結果に何が残るかを確認する

[in English](test_outputs.md)

テストを実行すると、Mac のディスクにレポート・結果・ログ・録画が残ります。そこには**アプリの画面の文字**
(ボタンのラベル・入力した値・表示された本文)が含まれます。このページでは、何がどこに残るかを実際にファイルを開いて確認したうえで、
秘密情報を伏せる、外部へ送る前に内容を確認する、不要になったものを消す、という手順を順に説明します。
[クイックスタート](../quick-start_ja.md)のステップ 8 まで(シナリオを1本作って実行するところまで)を終えていることを前提にしています。

> fleetest 自身は、テストの実行で残るデータを Mac とデバイスの外へ送りません(シナリオが `sandbox.allowedDomains` の宛先へ送るデータと、リモート実行でランナー機との間でやり取りするデータを除きます)。ただし、AIアシスタントにテストを実行させたり結果を読ませたりすると、渡した出力(画面の文字を含む)はそのアシスタントのモデル提供元へ送られます。FM は Mac の中だけで動作します。
> 詳しくは[品質特性](../overview/quality_ja.md)の「プライバシー」と[ネットワークの露出とセキュリティ](network_security_ja.md)を参照してください。

## 1. シナリオを1本実行する

クイックスタートで作ったシナリオを実行します。

### AIへの指示文

```text
クイックスタートで作ったシナリオを iOS で実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --profile ios-run
```

</details>
<br>

## 2. 残ったファイルを開いて確認する

実行のたびに、次の場所にファイルが追加されます(`<プロジェクト>` は `project1` など)。

| 場所 | 中身 | 画面の文字 |
|---|---|---|
| `TestProjects/<プロジェクト>/reports/` | シナリオごとの Markdown レポート(`scenario-*.md`)。失敗したときは、失敗した瞬間の要素一覧とスクリーンショット(`.png`)、`.failure.json`(失敗時の要素一覧。VSCode 拡張が読み込む。伏せ字の設定は適用される)も保存される | ステップの説明に、ラベルや入力した値が含まれる。要素一覧には、画面の文字がそのまま含まれる |
| `TestProjects/<プロジェクト>/results/runs/<月>/<runID>/` | `run.json`・`scenarios/<シナリオID>.json`(結果 JSON)・`events/<シナリオID>.ndjson`(シナリオの実行ログ) | 実行ログにステップの説明と `print()` の出力が含まれる |
| `TestProjects/<プロジェクト>/results/runs/<月>/<runID>/recordings/` | シナリオごとの録画 | 画面に写った文字がすべて含まれる |

何がどこに出力されるかの一覧は[テスト結果ファイル](../reference/testclass/test_result_files_ja.md)、結果 JSON の読み方は
[結果の分析](../reference/running/results_analysis_ja.md)にあります。

### AIへの指示文

```text
今の実行で残ったファイルの場所を一覧にして。レポートを1つ開いて、ステップの説明にアプリの画面の文字が入っている行を見せて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
ls TestProjects/project1/reports/ | tail -3
ls -d TestProjects/project1/results/runs/*/* | tail -1
../fleetest/.build/debug/fleetest results log latest
```

`results log latest` は、直近の run のシナリオごとの実行ログを表示します。ステップの行には、タップしたラベルや
入力した文字が表示されます。レポートは VSCode で開くとそのまま読めます。

</details>
<br>

期待する結果:

- レポートのステップに `tap "ログイン"` のように、アプリの画面の文字が含まれています(これはログインの手順があるアプリの例で、実際には自分のアプリのラベルが表示されます)。
- 録画は VSCode 拡張の「テストセッション」タブで再生できます。
- 録画には画面の文字がそのまま写ります。

## 3. 秘密情報を伏せ字にする

ログインのパスワードなど、シナリオが使う秘密情報は、`account()` で読み込むと、レポートに出力される文字列の中で伏せ字にできます
([テストデータ・アカウント](../reference/commands/dataset_ja.md))。既定では伏せ字になりません。伏せ字にしない状態と、伏せ字にした状態を
順に確認して比べます。

まず、シナリオを `account()` を使うように直します。パスワードなどの実際の値は、**この Mac だけの**
`~/.config/fleetest/dataset/<プロジェクト>/accounts.json` に自分で書きます(リポジトリには入れません)。

### AIへの指示文

```text
ログインする手順を持つ自分のアプリのシナリオで、使っているID とパスワードを、account("[account1].id") と account("[account1].password") から読むように直して。
accounts.json は作らなくていい(値は私が書く)。
```

次に、伏せ字にしない状態で実行し、パスワードがそのまま残ることを確認します。下の `--profile ios-run` と `TestProjects/project1/` は、自分の実行プロファイルとプロジェクトに読み替えてください。

```bash
../fleetest/.build/debug/fleetest run --profile ios-run
grep -rl 'パスワードの値' TestProjects/project1/reports/ TestProjects/project1/results/ | head
```

`パスワードの値` は、`accounts.json` に書いた実際の値に置き換えます。

続けて、マシン設定 `~/.config/fleetest/config.json` に次を**自分で**書き(ファイルが無ければ作ります)、もう一度実行します。

```json
{ "redactAccountValues": true }
```

マシン設定は、AIアシスタントに書かせず、この Mac を使う人が自分で編集します
(Claude Code では、導入時にこのフォルダの編集を拒否する設定が書き込まれます)。設定キーの一覧は
[マシン設定(config.json)](../reference/project/machine_settings_ja.md)にあります。

最後に、新しい run の結果を `grep` で確認します。

```bash
grep -rn '\*\*\*' TestProjects/project1/reports/ | tail -3
```

期待する結果:

- 新しいレポート・実行ログ・結果 JSON では、パスワードが `***` になっています。
- 一方、**スクリーンショットと録画に写った文字は伏せ字になりません**。パスワード欄が平文で表示される画面のスクリーンショットや録画を開くと、値がそのまま写っています。
- 画像や録画に写った文字を消す手段は無いので、本番の資格情報を使わないでください。
- シナリオのコードが `print()` で出した文字列も、実行ログでは伏せ字になります。
- 4文字未満の値は伏せ字になりません。

## 4. 外部へ送る前に中身を確認する

不具合を報告するときは、診断情報を zip にまとめて添付します。共有する前に、zip の中身を確認します。

### AIへの指示文

```text
fleetest doctor --bundle fleetest-diag.zip で診断の zip を作って、unzip -l で中身を一覧にして。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest doctor --bundle fleetest-diag.zip
unzip -l fleetest-diag.zip
unzip -p fleetest-diag.zip | grep -a -c 'ログイン'    # 画面の文字(アプリのラベル)を数える
```

最後の行の `ログイン` は、アプリの画面に出る文字に置き換えます。

</details>
<br>

期待する結果:

- zip にはブリッジなどのログ・直近の run の結果(既定で3件。シナリオごとの実行ログを含む)・ツールと OS の版が入っています。
- 件数が 0 でなければ、アプリの画面の文字が zip に含まれています。
- このコマンドはどこへも送信しません。
- zip が外部へ送られるのは、自分で添付したときだけです。共有する前に必ず中身を確認してください([トラブルシューティング](../in_action/troubleshooting_ja.md)の「不具合を報告するとき」)。

## 5. 不要なデータを消す

たまった録画・レポート・ログは、まず容量を確認してから消します。

### AIへの指示文

```text
fleetest clean --dry-run で消える量を見せて。問題なければ fleetest clean を実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest clean --dry-run
../fleetest/.build/debug/fleetest clean
```

</details>
<br>

期待する結果:

- `--dry-run` は、ファイルを消さずに、削除の対象の一覧を表示します。
- `clean` は、使用量が保持容量の上限の 90% を超えたカテゴリについて、90% になるまで古いものから削除します。
- 上限の 90% を超えたカテゴリが無ければ、何も削除されません。
- 結果の記録(合否・所要時間の JSON)は削除されません([長く使うためのメンテナンス](../in_action/maintenance_ja.md)の「ディスクの空きを確保する」)。

## 知っておくこと

- 録画・レポート・実行ログは、使用量が上限の 90% を超えると、テストが終わった後にバックグラウンドで、90% になるまで古いものから自動で削除されます。
- 録画が不要なときは、実行プロファイルの `record` を `false` にします([実行プロファイルの設定項目](../reference/project/run_profile_ja.md))。

<br>

次へ: [長く使うためのメンテナンス](../in_action/maintenance_ja.md)

### Link
- [index](../index_ja.md)
