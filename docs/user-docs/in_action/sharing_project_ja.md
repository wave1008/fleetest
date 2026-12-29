# テストプロジェクトを共有し、2人目が実行するまで

[in English](sharing_project.md)

作成したシナリオとプロファイルを git で共有し、2人目が自分の Mac でテストを実行できるようになるまでの手順です。
[クイックスタート](../quick-start_ja.md)を終えた作業フォルダがあることを前提にしています。

## 1. git に入れるもの・入れないものを確認する

作業フォルダ(`Package.swift` があるフォルダ)の `.gitignore` を開きます。

### AIへの指示文

```text
この作業フォルダの .gitignore の中身を見せて。git に入れるファイルと入れないファイルを一覧にして。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
cat .gitignore
git status --short
```

</details>
<br>

期待する結果:

- `.gitignore` に次の5行があります。`fleetest init` が追加したものです(作業フォルダが git のリポジトリなら、インストーラも追加します)。

```text
.build/
.fleetest/
TestProjects/*/reports/
TestProjects/*/results/
TestProjects/*/workspace/apps/
```

| git に入れる | git に入れない(最初の5つは `.gitignore` で除外される) |
|---|---|
| `Package.swift` | `.build/`(ビルド成果物) |
| `TestProjects/<プロジェクト>/scenarios/`(シナリオ) | `.fleetest/`(この Mac の状態) |
| `TestProjects/<プロジェクト>/profiles/`(アプリ・実行プロファイル) | `TestProjects/*/reports/`(Markdown レポート。画面の文字が含まれる) |
| `TestProjects/<プロジェクト>/dataset/`(共有してよいテストデータ) | `TestProjects/*/results/`(結果 JSON と録画。録画には画面の文字が写る) |
| `TestProjects/<プロジェクト>/vision/`(分類器の学習用画像。ある場合)<br>`TestProjects/<プロジェクト>/workspace/data/`(`run-setup.sh` が使う初期データ。秘密情報を含まないもの)<br>`TestProjects/<プロジェクト>/docs/`(ある場合) | `TestProjects/*/workspace/apps/`(run のたびにアプリ本体がコピーされる) |
| `TestProjects/<プロジェクト>/workspace/scripts/compose.yaml`(サーバーの宣言。[アプリが依存するサービス](../reference/writing/services_ja.md)) | `.mcp.json`(絶対パスを含むので、Mac ごとに内容が違う。`.gitignore` には自動で追加されないので、`git add` しないように気をつけるか、自分で `.gitignore` に追加する) |
| | `~/.config/fleetest/` の中身(作業フォルダの外にあるので、もともと git に入らない) |
| `.vscode/settings.json`(`fleetest.binaryPath` の値が相対パスの場合。クローンが作業フォルダの隣か中にあれば、`fleetest init` が相対パスで書く) | `.claude/settings.json` と、`fleetest.binaryPath` が絶対パスの `.vscode/settings.json`(クローンの絶対パスを含む。git に入れる場合は、2人目が自分のパスに書き直す) |

- `results/` は `.gitignore` で除外されます。結果 JSON を共有したいときは、同じ `results/runs/<月>/<runID>/` の下に
  **画面の文字が写った録画**もあることに注意して、git に入れるものを選んでください([テスト結果に何が残るかを確認する](../security/test_outputs_ja.md))。
- シークレットやパスワードは、リポジトリに入れないでください。扱い方は後述のステップ 5 にあります。

## 2. commit して push する

`Package.swift` の `.package(path:)` は、クローンが作業フォルダの隣にあれば `../fleetest` という相対パスで書かれています
(2人目も作業フォルダの隣に clone することを前提にしています)。クローンを別の場所に置いた場合は絶対パス(`/Users/<あなた>/...`)になっているので、commit する前に、
2人目の Mac でも参照できるパスに直してください。

### AIへの指示文

```text
Package.swift の .package(path:) が絶対パスなら ../fleetest に直して。git status で入れてよいものだけを選んで commit して。results/ と reports/ と workspace/apps/ は入れないで。push はまだしないで、commit の内容を見せて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
git add Package.swift .gitignore TestProjects/*/scenarios TestProjects/*/profiles TestProjects/*/workspace/scripts TestProjects/*/dataset TestProjects/*/vision TestProjects/*/docs TestProjects/*/workspace/data   # 無いパスは git add がエラーにするので、ある分だけ足す
git add .vscode/settings.json   # 中の fleetest.binaryPath が相対パスのときだけ
git status --short           # reports/ と results/ が入っていないことを確認する
git commit -m "Add fleetest test project"
git push
```

</details>
<br>

内容を確認したら、push を指示します。

## 3. 2人目が clone してセットアップする

2人目は、自分の Mac でリポジトリを clone し、VSCode で開きます。fleetest のクローンは各自の Mac に必要なので、
クイックスタートのステップ 3 と同じ指示文でセットアップします。

### AIへの指示文

```text
https://github.com/wave1008/fleetest をこのフォルダの隣に clone して
../fleetest/.claude/skills/fleetest-setup/SKILL.md の手順でセットアップして。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest project list
```

`Package.swift` を共有しなかった場合は、先に `project sync` を実行します。このコマンドは、`TestProjects/` を走査して `Package.swift` のマーカー区間を作り直します。
プロジェクトを手動でコピーしたり `git pull` したりした後にも必要です([テストプロジェクトの作成](../reference/project/creating_project_ja.md)の「プロジェクトの管理」)。

```bash
../fleetest/.build/debug/fleetest project sync
```

</details>
<br>

セットアップが終わったら、`Package.swift` の `.package(path:)` が自分のクローン(隣に clone したなら `../fleetest`)を
指しているか確認します。`.vscode/settings.json` も共有されていれば、`fleetest.binaryPath` が同じクローン
(そのパス + `/.build/debug/fleetest`)を指しているかも確認します。

期待する結果:

- `project list` に、共有されたプロジェクトが実行プロファイル名とともに表示されます。
- `⚠️ not registered in Package.swift` の注記が付いていなければ登録済みです(付いている場合は、`project sync` を実行してください)。

## 4. 2人目のデバイスを用意する

プロジェクトが複数あるときは、どのコマンドにも `--project` を付けます(省略すると `project1` が選ばれます)。

実行プロファイルの `devices` は、デバイスを**名前**で指定します。iOS Simulator は `name`(Simulator 自身の名前)と
`osVersion` で、Android は `avd` で探します([プロファイル](../reference/project/profiles_ja.md)の「デバイス」)。
`fleetest run` は、デバイスが見つからなくても**作成しません**。2人目の Mac に同じ名前と OS の Simulator が無いと、
iOS では `simulator not found: <名前>(<OS>)` と、その Mac にある Simulator の名前の一覧を表示して止まります。
Android では、その AVD の起動に 3 回失敗した後(数分かかります)、`no running emulator for AVD "<avd>"` と、
動いている Emulator の一覧を表示して止まります(Emulator 自身のログには `Unknown AVD name` と出ます)。

対処方法は2つあります。

- 同じ名前・同じ OS の Simulator / Emulator を作る。
- 2人目が**自分用の実行プロファイル**を作る。共有されたプロファイルを書き換えないので、1人目の設定に影響しません。
  アプリプロファイルは共有されたものを使います。

### AIへの指示文

```text
テストプロジェクト <プロジェクト> の、共有されている ios-app アプリプロファイルを使う自分用の実行プロファイル ios-run-mine を作って。アプリ ID は ios-app に書いてあるものを使って。
デバイスは、この Mac で使える最新 OS の Simulator を選んで。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest profile setup --project <プロジェクト> --platform ios --app-id <ios-app.json の ios.app と同じ値> \
  --app-ref ios-app --run ios-run-mine --auto-device
../fleetest/.build/debug/fleetest profile list
```

`--auto-device` を付けると、この Mac に合う Simulator / Emulator が選ばれ、無ければ作成されます。
アプリプロファイルの `appPath` はビルド済みのアプリの場所です。2人目の Mac でも同じパスにアプリがあるかを確認します
(無い場合は、2人目がアプリをビルドしてパスを合わせます)。

</details>
<br>

## 5. 2人目がテストを実行する

### AIへの指示文

```text
テストプロジェクト <プロジェクト> の fleetest の ios-run-mine プロファイルで、すべてのシナリオを実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --project <プロジェクト> --profile ios-run-mine
```

</details>
<br>

次のものは**それぞれの Mac に固有のもの**で、共有されません。2人目は自分で用意します。

- `~/.config/fleetest/dataset/<プロジェクト>/accounts.json` などの `account()` の値
  ([テストデータ・アカウント](../reference/commands/dataset_ja.md)の「ファイルの保存場所と上書き」)。
  値が無いと、その `account()` を呼んだステップが失敗し、探したファイルのパスがエラーメッセージに出ます。
- `~/.config/fleetest/secrets/<プロジェクト>.env`(compose.yaml が参照する秘密情報。
  [アプリが依存するサービス](../reference/writing/services_ja.md)の「秘密情報」)。
- `~/.config/fleetest/config.json`(マシン設定。[マシン設定(config.json)](../reference/project/machine_settings_ja.md))。
- compose.yaml の `image:` で指定している、自分でビルドしたイメージ(2人目の Mac でも同じ名前でビルドします。
  [アプリが依存するサーバーを用意する](../own_app/preparing_server_ja.md)のステップ 1)。
- コンテナランタイム(Docker か Apple Container。両方ある場合は、どちらを使うかをマシン設定の `services.runtime` に書きます)。

## 6. 同じランナー機を2人で使う

ランナー機では、**同時に1つの run しか動きません**。2人が同時に実行を依頼したとき、後の人は順番を待つか、失敗させるかを選べます。
実際に試してみましょう。2人がそれぞれの AIアシスタントに、ほぼ同時に指示します(`M1Max` は登録したランナー機の名前です)。

### AIへの指示文

```text
テストプロジェクト <プロジェクト> の fleetest の ios-run プロファイルで、すべてのシナリオを M1Max で実行して。M1Max が使用中なら、最大 10 分まで順番を待って。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

2つのターミナルで、ほぼ同時に次を入力します。

```bash
../fleetest/.build/debug/fleetest run --project <プロジェクト> --profile ios-run --runner M1Max --wait-lock 600
```

</details>
<br>

期待する結果:

- 先に入力したほうの実行が始まります。
- 後に入力したほうは、実行ログに自分の順番を表示して待ち、先の実行が終わると始まります。
- `--wait-lock` を付けないと、後のほうは、ランナー機が使用中であることと、誰がいつから使っているかを表示して止まります。

誰が使っているかは、`fleetest remote status --runner M1Max` の LOCK 欄で確認できます。ここに自分の名前を表示するには、
`~/.config/fleetest/config.json` に `issuerId` を書きます。待ち方・ロックの外し方・設定は
[リモート実行](../fleet/remote_runners_ja.md)の「1台のランナー機を複数人で使うとき」にあります。
ランナー機の追加方法は[Mac を追加する](../fleet/adding_mac_ja.md)にあります。

## 7. AI が書いたシナリオをレビューする

共有するシナリオは、AI が書いたものでも人が目で確認します。確認する観点は、
[壊れにくいシナリオの書き方](../reference/writing/writing_robust_scenarios_ja.md)の各見出しです。詳しい説明もそのページにあります。
直す候補の一覧を作るところまでは AI に頼めます。

### AIへの指示文

```text
fleetest のシナリオを、壊れにくいシナリオの書き方の観点で見直して、直す候補を一覧にして。直すのは、私が一覧を確認してからにして。
```

- 要素の出現待ちに `wait` を置かない
- セレクタは想像で書かず、実際の画面から取得する
- 座標タップをシナリオに残さない
- 表示されるかどうか決まっていないものは `ifCanSelect` と `irregularHandler` で扱う
- `expectation` に必ずアサーションを書く
- 失敗するとシナリオ全体が中断される(`afterEach` は実行される)
- 両方の OS で実行するなら `platform:` を書かない
- 値を読むときは先に確定させる
- 覆われた要素を押した後は結果を確認する
- 不可逆な操作は再試行を書かない
- シナリオは丸ごと再実行される前提で作る
- 引数は決まった順に書く

## 次へ

- [CI で実行する](ci_ja.md)
- [テスト結果に何が残るかを確認する](../security/test_outputs_ja.md)

### Link
- [index](../index_ja.md)
