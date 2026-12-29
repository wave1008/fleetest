# 長く使うためのメンテナンス

[in English](maintenance.md)

このページの `fleetest` は、作業フォルダで `../fleetest/.build/debug/fleetest` と読み替えてください([呼び方](../reference/tools/cli_ja.md#呼び方))。

fleetest を長く使っていると、ディスクにデータが溜まったり、macOS や Xcode の更新に合わせた作業が必要になったりします。
多くは fleetest が自動で処理します。このページでは、自動で処理されるものと、自分で行う
必要がある作業をまとめます。

## 自動で処理されるもの

次のものは操作しなくても処理されます。

| 対象 | 処理 | 詳細 |
|---|---|---|
| 録画・レポート・ログ・ブリッジ診断ログ | テストが終わると、上限の 90% を超えたカテゴリのファイルをバックグラウンドで古いものから削除します | [VSCode 拡張](../reference/tools/vscode_extension_ja.md)の「ログ・録画のクリーンアップ」 |
| iOS Simulator の壁紙キャッシュ・診断ログ・ニュースのウィジェットの保存データ | fleetest が Simulator を起動する直前に削除します(停止しているデバイスだけが対象です) | [VSCode 拡張](../reference/tools/vscode_extension_ja.md)の「iOS Simulator の壁紙キャッシュ(CLI のみ)」 |
| Android Emulator のデータ | テストの開始時に、データがしきい値(既定 8GB)を超えていれば Wipe Data します。アプリのインストールが容量不足で失敗したときも Wipe Data して入れ直します | [実行プロファイルの設定項目](../reference/project/run_profile_ja.md)の `wipeDataOnBloat` |
| デバイス側のブリッジ | fleetest の版が変わると、次に使うときにインストールし直すか、ビルドし直します | — |
| 応答しなくなったブリッジ | 拡張が検出すると、テストが実行されていない間に自動で修復を試みます(設定 `fleetest.autoRepairBridge`、既定 ON) | — |
| 異常終了した run が残したもの(実行されなかったスクリプトの後処理、止まっていないサービス) | 次の run の開始時、または `fleetest hooks reap` の実行時に処理します(ランナー機では `fleetest remote clean` が同じ処理を行います) | — |
| 更新の確認 | 拡張が1日1回確認して通知します(更新そのものは自動では行いません) | [更新](../update_ja.md) |

Simulator の掃除は、fleetest が Simulator を起動するときだけ行われます(Xcode や Simulator.app から起動したときは
行われません)。起動したまま使い続けているデバイスは、次に fleetest が起動し直すときに掃除されます。

## 自分で行う作業

### fleetest を更新したとき

更新の通知が来たら、[更新](../update_ja.md)の手順で更新します。リモートのランナー機を使っている場合に
版を揃える方法も、そのページにあります。

### macOS や Xcode を更新したとき

- **macOS のベータを使っている場合は、macOS を更新したら Xcode も同じベータに揃えます。** 揃っていないと、
  fleetest のプログラムが起動した直後に dyld のエラーで異常終了します。このエラー(`dyld[…]: Symbol not found` /
  `Library not loaded`)が出ると、VSCode 拡張やインストール・更新のスクリプトが検出し、次の直し方を表示します。
- Xcode を揃えたら、fleetest とシナリオをビルドし直します。`<TOOL_ROOT>` は fleetest のクローン
  (既定では作業フォルダの隣の `fleetest`)です。

  ```bash
  rm -rf <TOOL_ROOT>/.build <作業フォルダ>/.build
  bash <TOOL_ROOT>/Scripts/update.sh --force
  ```

  ビルドには数分かかります。

- Xcode を更新したあと、iOS の Simulator のランタイムが無いと表示されたら、`xcodebuild -downloadPlatform iOS` で
  インストールします。

#### AIへの指示文

```text
macOS と Xcode を更新した。fleetest のクローンと作業フォルダの .build を消して、update.sh --force でビルドし直して。iOS の Simulator のランタイムが無ければ入れて。
```

### FM(Foundation Models)が止まったとき

テストの最後に `FM is dead on this machine` と出たら、この Mac の FM(オンデバイスのモデル)が止まっています。
`fleetest doctor --fm-only` で確認できます(止まっていれば終了コードが 1 になります)。

- 止まった FM は数分で自然に復旧することもあります。**`fleetest doctor --fm-only` が失敗し続ける場合は、テストが実行されていないときに Mac を再起動してください**。
- 止まっている間もテストは動きますが、`screenLooksLike` の判定は省略され、テキストの可視性検証は
  OCR だけで判定されます。**OCR で判定できない文字は、確認されないまま成功扱いになります**(そのステップには
  `visibility-guard-skipped` の注記が付きます)。
- 止まっていると分かっている間、fleetest は FM を呼びません(止まった FM を呼ぶと 1 回に十数秒かかるためです)。
  2 分ごとに 1 回だけ確認し直し、復旧していれば再び使います。

#### AIへの指示文

```text
fleetest doctor --fm-only を実行して、この Mac の FM が使えるか確認して。使えなければ、理由と直し方を教えて。
```

### ディスクの空きを確保する

- **録画・レポート・ログ**: 自動で削除されます。すぐに減らしたいときは、拡張の「設定」タブの
  「今すぐクリーンアップ」を押すか、ターミナルで `fleetest clean` を実行します(`--dry-run` を付けると、削除せずに
  量だけを確認できます)。
- **ブリッジ診断ログ**: 実機の画面を配信し続けたり、MCP のセッションを続けたりして、ブリッジを起動したままに
  しておくと、1台あたり1日に数 GB 増えます。VSCode 拡張を開いていれば、上限を超えたときに、テストにも MCP にも
  ライブ操作にも使われていないブリッジを自動で起動し直し、ログを削除します(その間、そのデバイスの画面は数十秒止まります)。
  拡張を開かずに使っている場合は、上限を超えたら、使っていないブリッジを自分で止めてください
  (`fleetest bridge down --port <ポート番号>`)。
- **停止している Simulator の壁紙キャッシュ**: `fleetest clean --simulator-poster-cache` で、停止している
  Simulator のキャッシュをまとめて削除できます。
- **仮想デバイスそのもの**: 大きくなりすぎたデバイスは、デバイスモニターの「プロファイル」タブで、
  実行プロファイルの欄にあるデバイスを右クリックし、「Wipe Data」を選んで初期化できます。インストール済みのアプリ・設定・保存データはすべて消え、元に戻せません。
  アプリを自動でインストールする設定をしていない場合は、アプリをインストールし直してください。仮想デバイスごとの使用量は、
  結果ダッシュボードの「デバイスの健全性」で「ストレージ使用を更新」を押すと表示されます。
- **compose.yaml のサービスが使うもの**: fleetest がビルドしたイメージ・中継用のイメージ・名前付きボリュームは、自動では削除されません。
  大きさは `fleetest services status` で確認できます。`fleetest services reset` で削除できるのは名前付きボリューム(中のデータを含む)だけで、
  イメージは削除されません(プロジェクトが複数あるときは、`--project <名前>` を付けてプロジェクトごとに実行します)。fleetest がビルドしたイメージ、
  中継用のイメージ、自分でビルドしたイメージ、取得したイメージ(例 `ghcr.io/wave1008/sut-ec-mobile-server:latest`)は、
  `container image rm` / `docker image rm` で削除します。失敗した run のサービスのログは
  `results/runs/<月>/<runID>/services/<サービス>.log` に残ります。
- **自動では削除されないもの**: 結果の記録(合否・所要時間の JSON)は削除されませんが、数千回実行しても数十 MB 程度です。
  ビルドフォルダ(`.build`)は数 GB ありますが、使い続けても増え続けることはありません。削除すると、次に使うときに
  数分かけてビルドし直されます。

#### AIへの指示文

```text
fleetest clean --dry-run で消える量を見せて、問題なければ fleetest clean を実行して。使っていないブリッジが動いていたら止めて。compose.yaml のサービスが使っている容量も fleetest services status で教えて。
```

### リモートのランナー機

ランナー機の結果・レポート・録画の掃除は[リモート実行](../fleet/remote_runners_ja.md)の「ランナー機の保守」にあります。

### 学習用画像

`findImage` などで使う学習用画像は、OS の版ごとに見え方が変わります。テストに使う端末の OS を更新したら、
新しい OS で撮った学習用画像を追加してください([画像で探す](../reference/commands/find_image_ja.md))。

#### AIへの指示文

```text
テストに使う iOS の Simulator を新しい OS にした。findImage で使っている学習用画像を、新しい OS の画面から採り足して。
```

### 自己修復の提案

自己修復を使っている場合、修復後のセレクタは実行の終わりにシナリオのソースへ書き戻されます
([自己修復](../reference/running/self_healing_ja.md))。`git diff` で確認してコミットしてください。

#### AIへの指示文

```text
直近の実行で自己修復がシナリオに書き戻したセレクタを git diff で一覧にして。問題なければ dry-run で確認して。
```

### Link
- [index](../index_ja.md)
