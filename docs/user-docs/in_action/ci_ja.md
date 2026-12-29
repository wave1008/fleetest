# CI で実行する

[in English](ci.md)

シナリオはクラウドの LLM を使わずに決定的に実行されるので、CI に向いています。結果は exit code と JUnit XML の両方で
機械的に処理できます。一部の検証は Mac 上の Foundation Models を使いますが、実行プロファイルで無効にできます。
このページでは、テストプロジェクトを CI で実行できるようになるまでの手順を説明します。Jenkins を例にしていますが、手順 1〜3 は他の CI でも同じです。

## 1. CI マシンを用意する

- **サポートするのは self-hosted の Mac だけです**(Jenkins 用の常駐機や AWS EC2 Mac インスタンスなど)。
  GitHub ホストランナー(`macos-*`)はサポートしていません。実体が macOS の VM で、動作を検証していないためです。
  VM では Apple Intelligence も使えません。
- CI 機の準備は[Mac を追加する](../fleet/adding_mac_ja.md)のステップ0(リモートログインと画面共有以外)と同じです。
  CI に固有の注意点は次の2つです。
  - **Jenkins エージェントは、ログイン済みの GUI セッションから起動してください**(ヘッドレスの `LaunchDaemon` や ssh で直接ログインしたセッションでは Simulator が不安定になります)。
  - **EC2 Mac には、あらかじめ画面共有経由で GUI にログインしておいてください**。
- CI 機に Xcode をインストールしておきます。Android のシナリオを実行する場合は、Android SDK もインストールします。
- **プロジェクトに `scripts/compose.yaml` がある場合**([サービス宣言](../reference/writing/services_ja.md))は、
  CI 機に Apple Container か Docker が必要です。自分でビルドしたイメージは自動では取得されないので、CI 機でビルドするか、
  `fleetest services load <tar>` で読み込んでください。レジストリのイメージは初回に取得するので、外部ネットワークへの接続が必要です。
  Docker の API を TCP(2375 / 2376)で公開していると、run は始まりません。
- **Apple Intelligence は不要です。** 無くても、シナリオの決定的な実行と自己修復は動きます(有無による違いは末尾の「知っておくこと」にあります)。

期待する結果:

- CI のジョブと同じユーザーのターミナル(ログイン済みの GUI セッション)で `xcodebuild -version` が版を表示する

## 2. fleetest を入れる

CI では VSCode 拡張と MCP は不要です。CI 機でテストプロジェクトを checkout し、その隣に fleetest を clone します
(リリースタグへの切り替えは install.sh が行います)。テストプロジェクトを git で管理する方法は
[テストプロジェクトを共有し、2人目が実行するまで](sharing_project_ja.md)を参照してください。

```bash
git clone https://github.com/wave1008/fleetest.git ../fleetest
```

次のコマンドは冪等で、2回目以降はほとんどの手順を skip します。

```bash
bash ../fleetest/Scripts/install.sh --work-dir "$PWD" --skip-extension --skip-mcp --no-doctor
```

### AIへの指示文

```text
install.sh で fleetest を導入して。拡張と MCP は不要で、冪等に実行して。
```

期待する結果:

- 各手順が1行ずつ表示される
- 2回目以降は大半が skip になる

## 3. ジョブに実行コマンドを書く

```bash
# 実行: --quiet でステップ行を抑制、--junit で JUnit XML を書く
../fleetest/.build/debug/fleetest run --profile ios-run --quiet --junit reports/junit.xml
```

### AIへの指示文

```text
ios-run を --quiet --junit reports/junit.xml 付きで回して。終了コードと reports/junit.xml の有無も教えて。
```

- **exit code**: `0` = 全シナリオ成功 / `1` = 失敗あり(JUnit は失敗時も書き出されます)。
  シナリオが1本も始まらないうちに失敗した run でも、JUnit は書き出されます。デバイスの準備で失敗したときは各シナリオが失敗として記録され、
  シナリオのビルドで失敗したときは `build` という名前の失敗が1件だけ記録されます。`beforeRun()` が失敗した run では、`beforeRun` という名前の失敗が記録されます
  (→ [run 全体の準備と片付け](../reference/testclass/creating_testclass_ja.md#run-全体の準備と片付けrunhooks--beforerun--afterrun))。コマンドラインに誤り(存在しないシナリオ名や
  フォルダ名)があるときは、JUnit は書き出されません。
- **`afterRun()`**: `afterRun()` が失敗しても、終了コードと JUnit には影響しません(ログに「⚠️ afterRun() failed」と1行出るだけです)。また、run を中断したときや、いずれかのマシンの run が異常終了したときは、`afterRun()` は実行されません。共有サーバーの片付けは、最後の `afterRun()` だけでなく `beforeRun()` の冒頭でも行ってください。そうすれば、ジョブが途中で打ち切られても、次のジョブが前のデータの残ったサーバーを使わずに済みます。
- デバイスの準備(Simulator とブリッジの起動)は、`--profile` を付けた実行が自動で行います。ジョブを連続して実行する場合は
  稼働中のブリッジが再利用されるので、コールドスタートは初回だけです。
- **失敗の調査**: `TestProjects/<name>/reports/` に、失敗ごとの Markdown レポート(要素一覧・
  スクリーンショット・自己修復の提案)が出力されます。ビルド成果物として保存しておくと、JUnit の
  `report:` 行からたどれます。
- 1つの CI ジョブで `fleetest run` を何本も順に起動するときは、`fleetest job begin` で予定を宣言しておくと、待機中の本数が run ボードに表示されます。
  CI 機には拡張を入れないので、CI 機を[ランナー機として登録した](../fleet/adding_mac_ja.md#ステップ2-マシンを登録する) Mac の VSCode 拡張で確認します
  (書き方は [CLI](../reference/tools/cli_ja.md#待機中の-run-をジョブとして表示する))。

期待する結果:

- 全シナリオが成功すると、コマンドは exit code `0` で終わり、`reports/junit.xml` ができる
- 1本でも失敗すると exit code `1` で終わるが、`reports/junit.xml` は書き出されている

## 4. JUnit の結果を CI に取り込む

`<testsuite>` がシナリオクラス、`<testcase>` がシナリオに対応します。失敗には、
最初の失敗ステップの要約、全失敗ステップとソース位置、Markdown レポートのパス、実行した
worker が記録されます。**inconclusive**(`verify` のアサーション0個)は、シナリオの**全ステップ**
が inconclusive のときだけ `<skipped>` になります。通常のステップと混在する場合は passed の
`<testcase>` になり、JUnit だけでは見分けられません。実行ログと Markdown レポートに出る ❓ と修正提案で確認してください。

### AIへの指示文

ジョブの定義(Jenkinsfile など)は AI に書いてもらえます。

```text
このリポジトリに Jenkinsfile を作って。ステージは「install.sh で fleetest を冪等に導入(../fleetest が無ければ先に clone)」→「fleetest run --profile ios-run --quiet --junit reports/junit.xml」。post で junit を集計し、失敗時は reports/junit.xml と TestProjects/*/reports/ を成果物に残して。
```

<details>
<summary><b>手動で書く場合(クリックで詳細表示)</b></summary>

Jenkins の例です。

```groovy
pipeline {
  agent { label 'mac' }   // ログイン済み GUI セッションのユーザーで動くエージェント
  stages {
    stage('Install / update') {
      steps { sh '[ -d ../fleetest ] || git clone https://github.com/wave1008/fleetest.git ../fleetest'
              sh 'bash ../fleetest/Scripts/install.sh --work-dir "$PWD" --skip-extension --skip-mcp --no-doctor' }
    }
    stage('Run scenarios') {
      steps { sh '../fleetest/.build/debug/fleetest run --profile ios-run --quiet --junit reports/junit.xml' }
    }
  }
  post {
    always  { junit 'reports/junit.xml' }
    failure { archiveArtifacts artifacts: 'reports/junit.xml, TestProjects/*/reports/**', allowEmptyArchive: true }
  }
}
```

</details>
<br>

期待する結果:

- ジョブの結果ページにシナリオクラスごとのテスト結果が並ぶ
- 失敗したジョブでは、`reports/junit.xml` とレポートがビルド成果物に残り、JUnit の `report:` 行からレポートを開ける

## 5. 定期実行にして、ジョブの間を掃除する

ジョブを定期的に起動するように設定します(Jenkins なら `triggers { cron('H 2 * * *') }`)。毎回実行するテストと夜間に実行するテストの分け方は、
[スモークと回帰を分けて実行する](../tutorial/smoke_and_regression_ja.md)にあります。連続して実行するときは、次の3点を決めておきます。

- **1台の Mac で同時に動く run は1本だけです。** 同じエージェントで2本目の `fleetest run` を起動しても開始されず、
  `another fleetest run is already running on this Mac` と表示して止まります。同じエージェントを使う
  ジョブが重ならないようにするか、`--wait-lock <秒>` を付けて、失敗させずに順番を待たせてください
  ([並列実行](../reference/running/parallel_execution_ja.md)参照)。
- run が終わってもブリッジは止まりません。ブリッジは、最後のリクエストから一定時間(`FT_BRIDGE_TTL`。既定 2 時間)
  通信が無いと自動で終了します。終了したブリッジの作業ファイルは、次のジョブの開始時に削除されます。
  iOS のブリッジの作業ファイルは**動いている間ずっと増えます**(操作中は 1 本あたり毎時 120〜240MB 程度)。
  夜間など、ジョブの間隔が 2 時間以上空く運用なら掃除は不要です。**24 時間ジョブが途切れない運用では**、
  定期的に `fleetest devices down` を実行してください。
- ジョブ間で環境を掃除したい場合は、ジョブの末尾で `fleetest devices down`(すべてのブリッジを停止し、
  Simulator/Emulator をすべて終了する)を実行します。プロファイルを指定しない `devices down` は、マシンの登録簿にあるすべてのランナー機でも同じ処理を行います。
  CI 機にランナー機を登録していると、他のマシンの Simulator まで止まります。`--profile` を付けるか、CI 機にはランナー機を登録しないでください。同じ Mac で別のテストがデバイスを使っている間は、
  実行中のテストを止めないように、何も停止せずに終了コード 1 で終わります。同じ Mac でジョブが
  重なる可能性がある場合は、他のジョブが動いていない時間帯に掃除を実行してください。

### AIへの指示文

```text
Jenkinsfile に毎晩 2 時の定期実行を足して。fleetest run には --wait-lock 1800 を付け、ジョブの末尾で fleetest devices down --profile ios-run を実行して。
```

期待する結果:

- `--wait-lock` を付けていれば、重なったジョブが順番に実行される
- 付けていなければ、後のジョブが上のメッセージを出して止まる

## 知っておくこと

### Apple Intelligence を CI で使う(任意)

Apple Intelligence が無い CI では、次の2つの動作が変わります。**`screenLooksLike` は判定されず、成功扱いになります**。
**テキストの可視性検証は OCR だけで判定します**([テキストの可視性検証](../reference/testclass/text_visibility_check_ja.md))。
起動時に `⚠️` が1行出ます。CI でも画面照合を有効にしたい場合は、次の説明を参照してください。

Apple Intelligence は、CI 機の実体が物理 Mac(ベアメタル)のときだけ使えます。macOS の VM
(Tart・Anka など)では有効にできないため、使えない前提で CI を構成してください。

- 物理 Mac(Jenkins 用の常駐機など): 使えます。
- AWS EC2 Mac(ベアメタル): 原理的には使えるはずですが、未検証です。
- macOS の VM: 使えません。`screenLooksLike` は判定されずに成功扱いになり、テキストの可視性検証は OCR だけで判定します。

ベアメタルで有効にするときの条件と注意点は次のとおりです。

- Apple silicon の Mac と macOS 27 以上が必要です。`screenLooksLike` とテキストの可視性検証は画像を FM に渡すので、macOS 26 では使えません。オンデバイス OCR にも macOS 27 以上が必要です。ただし、消した欄に文字が残っていないかの確認だけは macOS 26 でも行います。
- 有効にする操作は、GUI で1回行います。システム設定 → Siri で Siri をオンにすると(Siri が Apple Intelligence を使います)、
  モデルのダウンロードが始まります。画面の無いマシンでは、画面共有経由で操作します。EC2 Mac は素の AMI から作り直すと設定が消えるので、有効にしたあとでカスタム AMI を作るか、
  プロビジョニングの中で有効にしてください。
- ジョブの先頭で `fleetest doctor --fm-only` を実行し、終了コードで確認してください。設定画面の表示が「使える」でも
  実際には呼び出せないことがあるため、doctor は実際に推論して確認します。
- FM は Mac 全体で共有され、同時に処理できる呼び出しは1つだけです。`screenLooksLike` を多用するスイートは実行時間が延びます。
- 自己修復(ロケータのフィンガープリント照合)は FM を使わないので、Apple Intelligence とは無関係に CI で動きます。
- 自己修復が行われると、修復後のセレクタが、チェックアウトしたシナリオのソースへ書き戻されます(fleetest はコミットしません)。
  チェックアウトしたファイルを変更したくないときは `--set heal=false` を付けてください。変更をそのまま無視しても構いません。

### flaky シナリオの扱い(リトライ機構は意図的に無い)

CI 用に、シナリオ単位でリトライする機能は用意していません。自動でリトライすると、テストの不安定さが隠れ、放置されてしまうためです。
代わりに次の方法を使います。

- **検出**: `fleetest results flaky` は、pass と fail が混在するシナリオを不安定な順に表示します
  (`fleetest results insights` は、回帰・アサーション以外の失敗・古くなったセレクタも検出します)。
- **ローカル再現**: `fleetest run --failed` は、前回失敗したシナリオだけを再実行します。
- デバイスの凍結など、インフラが原因の失敗は、結果を取り消したうえで **run の内部で自動的に再実行されます**。
  JUnit には最終結果だけが記録されます。これはリトライではなく回復処理です。
- **再実行では、シナリオを最初から実行し直します**(同じデバイスのことも、別のデバイスのこともあります)。
  デバイスの表示が止まっていたと確定したときは、そのデバイスで直前に**成功した**シナリオも、結果を破棄して実行し直します
  (止まった画面で判定していたためです)。送信・購入・登録のような取り消せない操作を含むシナリオは、
  1回の run の中で2回実行されることがあります。再実行を止める設定はありません。
  **シナリオは丸ごと再実行される前提で作ってください**([壊れにくいシナリオの書き方](../reference/writing/writing_robust_scenarios_ja.md))。
  取り消せない操作は、2回実行されても困らない環境(テスト用の決済・ステージングのサーバー)に向けてください。

不安定なシナリオが見つかったら、[壊れにくいシナリオの書き方](../reference/writing/writing_robust_scenarios_ja.md)に沿って直し、同じシナリオを数回続けて実行して確認します。

### Link
- [index](../index_ja.md)
