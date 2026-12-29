# クイックスタート

[in English](quick-start.md)

fleetest をインストールし、サンプルアプリを対象に、テストシナリオの作成と実行を体験するまでの最短の手順です。

## 1. 環境

本ツールは Apple silicon の Mac、macOS 26以降で動作します。環境の詳細は[環境](overview/environments_ja.md)を参照してください。

## 2. 事前準備

次のものをインストールしてください。

- **Xcode 27.2以降**
  - <https://apps.apple.com/jp/app/xcode/id497799835>
  - インストールしたら Xcode を一度起動し、最初に表示される画面で必要なコンポーネントをインストールしてください。iOS Simulator のランタイムは、後の手順で必要になったときに自動でインストールされます。
- **Homebrew**
  - <https://brew.sh/ja/>
  - macOS 用のパッケージ管理ツールです。公式サイトにあるコマンドをターミナルで実行してインストールします。
- **VSCode**
  - <https://code.visualstudio.com/docs/setup/mac>
  - シナリオの編集・実行と、AIアシスタントとのやり取りに使います。
- **Android SDK(adb・Command-line Tools)**(Android をテストする場合)
  - <https://developer.android.com/studio/install?hl=ja>
  - Android Studio をインストールすると、adb を含む Android SDK と、Emulator を作るのに必要な Java が入ります。Command-line Tools が入っていない場合は、後の手順で、インストールしてよいかを AIアシスタントが確認します(Android Studio の SDK Manager の「SDK Tools」タブから先に追加しておくこともできます)。
- **AIアシスタント(Claude Code など)**
  - MCP に対応した AIアシスタントをインストールしてください。Claude Code や Codex の場合は VSCode 拡張からインストールできます。

## 3. fleetest のインストール

1. Finder で**テスト専用の新規フォルダ**（myTestなど）を作成します

2. 作成したフォルダを VSCode で開きます

3. AIアシスタント(Claude Code 拡張など)を起動して次のように指示します(所要時間: 約5分)

```text
https://github.com/wave1008/fleetest をこのフォルダの隣にcloneして
../fleetest/.claude/skills/fleetest-setup/SKILL.md の手順でセットアップして。
```

4. **Claude Code 以外の AIアシスタント**を使う場合は、セットアップの途中で MCP を登録するかどうかを聞かれるので、登録してください

5. インストールが完了すると、AIアシスタントが環境の確認結果(`fleetest doctor`)を報告します。エラーが報告されていないことを確認します(FM の行は ❌ でも先へ進んで構いません)

6. VSCode を再起動します

7. VSCode の下部のステータスバーに表示される **fleetest** をクリックします。デバイスモニターが開きます

   <img src="images/quick_start/ja/device_monitor.png" width="1200" alt="デバイスモニターが開いたところ">

## 4. サンプルアプリの準備

サンプルアプリ
([sut-ec-mobile](https://github.com/wave1008/sut-ec-mobile)。Compose Multiplatform の EC 買い物アプリ)を
セットアップし、そのサーバー(Kotlin(Ktor)+ PostgreSQL)を fleetest で起動できるように宣言して、アプリをビルドします。

### AIへの指示文

```text
https://github.com/wave1008/sut-ec-mobile をこのフォルダの隣にcloneして(既にあればgit pullで最新にして)、このフォルダで bash ../sut-ec-mobile/fleetest/prepare.sh を実行して。
続けて bash ../sut-ec-mobile/fleetest/build.sh を実行してアプリをビルドして。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

作業フォルダで実行します。

```bash
git clone https://github.com/wave1008/sut-ec-mobile.git ../sut-ec-mobile
bash ../sut-ec-mobile/fleetest/prepare.sh
bash ../sut-ec-mobile/fleetest/build.sh
#   -> App (iOS): …/sut-ec-mobile/build/ios-sim/Build/Products/Debug-iphonesimulator/iosApp.app
#   -> App (Android): …/sut-ec-mobile/androidApp/build/outputs/apk/debug/androidApp-debug.apk
```

`../sut-ec-mobile` が既にあるときは、clone の代わりに `git -C ../sut-ec-mobile pull` で最新にします。

テストプロジェクトの名前を変えるときは、`bash ../sut-ec-mobile/fleetest/prepare.sh <名前>` のように渡します。

Android SDK が無い場合、`build.sh` は iOS だけをビルドします。片方の OS だけをビルドするときは `ios` か `android` を渡します(例: `bash ../sut-ec-mobile/fleetest/build.sh ios`)。

</details>
<br>

期待する結果:

- Apple Container がインストールされます。
- サーバーのコンテナイメージがダウンロードされます。
- テストプロジェクト `project1` が作成されます。
- `TestProjects/project1/workspace/scripts/compose.yaml` が作成されます。
- アプリのビルドに使う JDK 25 がインストールされます。
- アプリがビルドされます。iOS のランタイムが未導入なら、数 GB のダウンロードに数分〜数十分かかります。

## 5. プロファイルを用意する

ステップ4でビルドしたアプリを使って、アプリプロファイルと実行プロファイルを作成します。

### AIへの指示文

```text
project1に、sut-ec-mobileのアプリのプロファイルを作成して。

iOSアプリのプロファイル
表示名：SUT Store
アプリID: com.sutec.mobile.ios
アプリの配布場所： ../sut-ec-mobile/build/ios-sim/Build/Products/Debug-iphonesimulator/iosApp.app
Simulator 2台

Androidアプリのプロファイル　（Androidアプリがある場合）
表示名： SUT Store
アプリID: com.sutec.mobile.android
アプリの配布場所： ../sut-ec-mobile/androidApp/build/outputs/apk/debug/androidApp-debug.apk
Emulator 2台
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

作業フォルダで実行します。プロファイルは、ステップ4で作られたテストプロジェクト project1 の中に作成されます。

```bash
# iOS
../fleetest/.build/debug/fleetest profile setup --platform ios --app-id com.sutec.mobile.ios --auto-device --count 2 --app-name "SUT Store" \
  --app-path ../sut-ec-mobile/build/ios-sim/Build/Products/Debug-iphonesimulator/iosApp.app

# Android
../fleetest/.build/debug/fleetest profile setup --platform android --app-id com.sutec.mobile.android --auto-device --count 2 --app-name "SUT Store" \
  --app-path ../sut-ec-mobile/androidApp/build/outputs/apk/debug/androidApp-debug.apk
```

`--app-name` を省略すると、プロジェクト名がアプリの表示名になります。その場合、ホーム画面のアイコン名と一致しないので、実行の開始時に警告が出ます。
`--app-path` にビルドしたアプリを渡すと、実行時にデバイスへ自動でインストールされます。
`--auto-device` を付けると、最新の iOS ランタイムを使う Simulator と、最新の Pixel を使う Emulator が自動で選ばれます。
足りなければ作成されます。iOS のランタイムが未導入のときは、数 GB をダウンロードするので数分〜数十分かかります。
起動していないデバイスは、実行時に自動で起動します。アプリプロファイルの名前は `ios-app`・`android-app`、実行プロファイルの名前は `ios-run`・`android-run` になります。
`--count 2` は、その実行プロファイルに登録する該当 OS のデバイスを、合計2台にする指定です(指示文の「Simulator 2台」「Emulator 2台」と同じです)。同じ内容の既存デバイスがあれば番号の小さい順に再利用し、足りない分を作成します。デバイスは、VSCode 拡張のデバイスモニターの「プロファイル」タブにある「デバイスを追加」で後から追加することもできます。
Android のシステムイメージが未導入のときは、Android SDK のライセンスに同意する `--accept-licenses` を付けてください。付けないとコマンドが失敗します(ライセンスの内容は、失敗したときの表示で確認できます)。

</details>
<br>

VSCode のデバイスモニターの「プロファイル」タブを開き、アプリプロファイルと実行プロファイルが作成されたことを確認します。

<img src="images/quick_start/ja/profiles_tab.png" width="640" alt="デバイスモニターの「プロファイル」タブに実行プロファイル ios-run が並んだところ">

期待する結果:

- 「プロファイル」タブに実行プロファイルとして ios-run と android-run(それぞれデバイス2台)が作成されます。

## 6. サンプルアプリを起動する

サンプルアプリのサーバーを起動し、デバイスでアプリを起動して、デバイスモニターから自分で操作してみましょう。

### AIへの指示文

```text
project1のサーバーを起動して。
iOSのデバイス1台にSUT Storeアプリを入れて起動して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

サーバーは作業フォルダで起動・停止します。

```bash
../fleetest/.build/debug/fleetest services up --project project1
../fleetest/.build/debug/fleetest services down --project project1
```

デバイスモニターの操作は[VSCode で見る](tutorial/watching_in_vscode_ja.md)の「自分で操作する(ライブ操作)」を参照してください。

</details>
<br>

- MCPの許可ダイアログが表示された場合は許可してください。
- Android で実行したい場合は「iOS」を「Android」に読み替えてください。

続けて、デバイスモニターで操作します。

グリッドビューには、選択したデバイスの画面が表示されます。そこに表示されたアプリの画面を、いろいろ操作してみてください

<img src="images/quick_start/ja/live_control.png" width="1200" alt="デバイスモニターのグリッドビューでアプリを操作しているところ">

サーバーは止めるまで動き続けます。次のステップのシナリオ作成でもそのまま使います。止めるときは「project1 のサーバーを止めて」と指示します。

## 7. シナリオを作る

商品を開くまでの基本ルートを確認するテストを作成してみましょう。

### AIへの指示文

```text
project1で、SUT Storeアプリの「商品詳細を開くテスト」をiOSで1本作成して。ファイル名は 商品詳細を開く.swiftにして。
ホームから商品を1つ開いて商品詳細が表示されるまでの基本ルート(正常に進む流れ)を確認する。アプリを日本語モードに切り替える処理はsetUpDeviceに書いて。
シナリオのファイル名を報告したら終わりにして。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

自分で書くときは[テストクラスの作成](reference/testclass/creating_testclass_ja.md)を参照してください。

サーバーを手動で起動してからテストを作り、終わったら止めます。

```bash
../fleetest/.build/debug/fleetest services up
../fleetest/.build/debug/fleetest services down
```

</details>
<br>

- MCPの許可ダイアログが表示された場合は許可してください。
- `setUpDevice` は、テストの前にデバイスごとに1回だけ行う準備を書く関数です。
- Android の場合は「iOS で」を「Android で」に読み替えてください。
- AIアシスタントはデバイス上でアプリを起動し、画面を操作しながら要素を読み取り、その流れをシナリオとして書き起こします。

期待する結果:

- `scenarios/` にシナリオが1本作成されます。

<img src="images/quick_start/ja/create_scenario.png" width="600" alt="作成されたシナリオ(商品詳細を開く.swift)">

## 8. デバイスで実行する

作成したシナリオを実行してみましょう。

### AIへの指示文

```text
project1のシナリオをios-runプロファイルで実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --profile ios-run
```

`--profile` には、ステップ5で用意した実行プロファイルの名前(`ios-run`。Android なら `android-run`)を渡します。
アプリ・デバイス・実行時設定は、この実行プロファイルの内容で決まります。

VSCode からは **Test Explorer** でシナリオを選び、**実行**をクリックします。
初めて実行する前に、コマンドパレットの `fleetest: 実行プロファイルを選択` で使う実行プロファイル(例: `ios-run`)を
選んでおきます。実行プロファイルが1つしか無いときは、選ばずに実行しても、その実行プロファイルが自動で使われます。

</details>
<br>

- MCPの許可ダイアログが表示された場合は許可してください。

※Android で作ったシナリオの場合は、「android-run プロファイルで実行して」と指示します。

<img src="images/quick_start/ja/run_in_progress.png" width="640" alt="実行が終わったところ(デバイスモニターの実行ログとAIアシスタントの報告)">

期待する結果:

- テストセッションタブに結果が表示されます。

<img src="images/quick_start/ja/test_sessions.png" width="640" alt="テストセッションタブに実行の結果が並んだところ">

- 直近のセッションをクリックすると、録画の再生画面が表示されます。

<img src="images/quick_start/ja/session_replay.png" width="640" alt="テストセッションの録画の再生画面">

## 9. 結果を見る

実行ログの report にあるハイパーリンクをクリックすると、レポートが開きます。

<img src="images/quick_start/ja/report.png" width="640" alt="シナリオのレポート">

失敗したときは、サーバーのログが `TestProjects/<プロジェクト>/results/runs/<年-月>/<runID>/services/server.log` に残ります。

レポートを要約してみましょう。

### AIへの指示文

```text
project1の直近の実行結果を要約して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

`reports/` のレポートを開きます。VSCode では Test Explorer が成否を直接表示し、そこからレポートを
開けます。

</details>
<br>

期待する結果:

- 実行結果の要約が表示されます。

<img src="images/quick_start/ja/run_summary.png" width="300" alt="AIアシスタントが返した実行結果の要約">

## 10. トラブルシュート

問題が起きたら AIアシスタントに相談してください。よくある症状と原因の調べ方は
[トラブルシューティング](in_action/troubleshooting_ja.md)にまとめてあります。

### 例: レポートに警告が出ている

先ほどのレポートでは、scene 2 のタップに次の警告が出ています。この警告について、AIアシスタントに次のように質問します。

### AIへの指示文

```text
このメッセージの意味は？　⚠️ activate did not fire -> synthetic touch (if the element does not respond, consider adding a testTag or iosMode: "xcuitest")
```

回答例:

> このメッセージは、「要素を直接操作するタップが効かなかったので、画面上の座標をタッチする方法に切り替えて押した」という意味です。今回はそれで商品詳細が開き、後の確認もすべて通っているので、テストの結果に問題はありません。
>
> iOS の既定の実行方式(inapp-boost)では、タップを次の順に試します。
>
> 1. **activate(要素の既定動作の呼び出し)**: 座標を使わず、要素の「押されたときの動作」を直接呼びます。速くて確実ですが、部品によっては効きません。
> 2. **synthetic touch(合成タッチ)**: 1 が効かなかったときに、要素の位置へタッチを送ります。人が指で押すのに近い方法です。
>
> 「activate did not fire」は 1 が効かなかったことを、「-> synthetic touch」は 2 に切り替えたことを表しています。fleetest の docs(framework-differences.md)には、activate が効くかどうかは部品によって違い、効かなければ合成タッチに切り替えて、この注記を残すと書かれています。
>
> 括弧の中は、「合成タッチでも反応しない場合は」の対処です。今回は反応しているので、何もしなくて構いません。
>
> - **testTag を付ける**: 押す部品に id を付けてもらうと、確実に押せることがあります。testTag は Compose での id の付け方で、SUT Store は Compose Multiplatform 製です。
> - **iosMode: "xcuitest"**: そのデバイスを、本物のタッチで操作する XCUITest 方式で実行します。そのぶん遅くなります。
>
> 今回 activate が効かなかったのは、シナリオが商品名「ミニマルデザイン腕時計」で指していて、カードのボタンではなく商品名の文字の部品に当たったためかもしれません。文字の部品には「押されたときの動作」が無いことがあるからです。ただし推測で、確認してはいません。

<br>

次へ: [fleetest の使い方の基本](tutorial/basic_usage_ja.md)

### Link
- [index](index_ja.md)
