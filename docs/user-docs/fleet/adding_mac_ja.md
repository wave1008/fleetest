# Mac を追加する

[in English](adding_mac.md)

このページの `fleetest` は、作業フォルダで `../fleetest/.build/debug/fleetest` と読み替えてください([呼び方](../reference/tools/cli_ja.md#呼び方))。

フリートに別の Mac(ランナー機)を追加し、そこでテストを実行できるようにする手順です。全体像は
[フリートの考え方](concepts_ja.md)、リモート実行でできることや細かな仕組みは[リモート実行](remote_runners_ja.md)を参照してください。

ほとんどの手順は、ターミナル(CLI)でも VSCode 拡張でも行えます。ただし
**ランナー機への fleetest のインストール(ステップ3)はターミナルでしか行えません**。

| ステップ | 作業する場所 | CLI | VSCode 拡張 |
|---|---|---|---|
| 0. ランナー機を準備する | ランナー機 | —(手作業) | — |
| 1. SSH の鍵でログインできるようにする | 手元の Mac | ✅ | — |
| 2. マシンを登録する | 手元の Mac | ✅ | ✅ |
| 3. ランナー機に fleetest を入れる | 手元の Mac | ✅ | — |
| 4. ランナー機のデバイスを実行プロファイルに入れる | 手元の Mac | ✅ | ✅ |
| 5. つながるか確認する | 手元の Mac | ✅ | ✅ |
| 6. 最初のテストを実行する | 手元の Mac | ✅ | ✅ |

以下の例では、ランナー機を `user@192.168.xxx.xxx`、マシン名を `M1Max` とします。

手元の Mac での作業(ステップ1〜6)は、AIアシスタントに任せられます。各ステップの「AIへの指示文」を渡してください。
Claude Code では `/fleetest-remote-setup` スキルが、必要な値(ランナー機の宛先・マシン名・プロジェクト)を質問し、
自動化できる作業を `fleetest remote setup` で行い、人の操作が必要な作業はあなたに依頼して、最後に結果を報告します。
ランナー機での作業(ステップ0)や SSH のパスワード入力など、人にしかできない作業は、AIアシスタントには任せられません。

## 始める前に

- **手元の Mac**: fleetest のセットアップが終わっていて、テストプロジェクトがあること
  ([クイックスタート](../quick-start_ja.md))。
- **ランナー機**: 次の条件を満たしていること。足りないものはステップ0で整えます。

| 条件 | 確認方法(ランナー機で実行) |
|---|---|
| Apple silicon であること | `sysctl -n hw.optional.arm64` が `1` |
| 手元の Mac と同じ製品版の Xcode がランナー機のどこかにあること。ベータのビルド番号までは揃えなくてもよく、macOS の版が手元と違っていても、その Xcode が動けば問題ありません | `xcodebuild -version` |
| Xcode のライセンスに同意し、初回起動のセットアップを済ませていること | `sudo xcodebuild -license accept` → `sudo xcodebuild -runFirstLaunch`(済んでいないと `fleetest remote setup` が止まります) |
| 誰かがコンソールにログインしたままであること | `stat -f%Su /dev/console` がランナー機のユーザー名と一致 |
| システムスリープが無効であること(ディスプレイスリープと画面ロックは可) | `pmset -g \| grep " sleep"` |
| リモートログインが ON であること | ステップ1で確認します |
| ファイアウォールの「外部からの接続をすべてブロック」が OFF であること(ファイアウォール自体は ON のままでかまいません) | ステップ0の2を参照してください |
| Homebrew がインストールされていて、その macOS に対応する版であること(ランナー機で実機の iPhone や `.apks`、Homebrew で入れる Apple Container を使うときだけ) | `brew --version` が動く |
| 画面共有が ON であること(推奨)。ランナー機の再起動後に、手元からログインし直せます。`fleetest remote setup` は、画面共有が ON かどうかを判定に使いません | システム設定 → 一般 → 共有 → 画面共有 |
| テストで使う iOS Simulator のランタイムをダウンロードしていること(iOS のテストを実行するときだけ)。無くても実行は止まりませんが、ステップ5で警告が出ます | `xcodebuild -downloadPlatform iOS` |
| Android SDK と AVD があること(Android のテストを実行するときだけ)。SDK は既定の場所(`~/Library/Android/sdk`)に置きます | `~/Library/Android/sdk/emulator/emulator -list-avds` |
| Apple Container か Docker があること(`scripts/compose.yaml` のあるプロジェクトを実行するときだけ)。サービスはランナー機の上で起動します。自分でビルドしたイメージは手元から転送されないので、ランナー機でもビルドするか、`fleetest services load <tar>` で読み込みます。詳しくは[サービス宣言](../reference/writing/services_ja.md)を参照してください | `container --version` または `docker --version` |

ランナー機の `/Applications` に複数の Xcode が入っている場合は、手元の Mac の Xcode と製品版が
同じものを fleetest が自動で選びます。他の版を削除する必要はなく、`sudo` も必要ありません。別の場所に
置いた Xcode を使いたいときは、マシンを登録するとき(ステップ2)に
`--developer-dir <.app へのパス>` でそのパスを指定してください。指定しないと、fleetest はその
Xcode を見つけられません。一致する Xcode が無いときや、同じ程度に一致する Xcode が複数あるときは、
候補の一覧を表示して実行を中止します。

この自動選択が働くのは、版を揃えるときとテストを実行するときです。`fleetest remote setup` の前提確認と
インストールでは、ランナー機で `xcode-select` が指している Xcode を使います。ランナー機の
`xcode-select -p` が古い Xcode を指しているときは、ランナー機で
`sudo xcode-select -s <新しい Xcode の .app のパス>` を実行して切り替えてください。

テキストの可視性検証(OCR と FM)は、それぞれの Mac の macOS に組み込まれた機能を使います。そのため、
手元の Mac とランナー機で macOS の版が違う場合(例: 26 と 27)、結果が Mac によって異なることがあります。
片方の Mac でだけ検証が失敗するときは、macOS の版の違いが原因でないかを確認してください。

## ステップ0: ランナー機を準備する

👉 **ランナー機で1回だけ作業します。**

ランナー機を直接操作するか、画面共有で作業してください。どの作業も sudo か画面操作が必要なので、
fleetest では自動化していません。

1. **リモートログインを ON にする**: システム設定 → 一般 → 共有 → リモートログイン。
2. **ファイアウォールの「外部からの接続をすべてブロック」が OFF であることを確認する**
   (システム設定 → ネットワーク → ファイアウォール → オプション)。このオプションが ON の間は、SSH の接続も
   ブロックされます。ファイアウォール自体は ON のままでかまいません(OFF なら何もする必要はありません)。
   状態は次のコマンドで確認できます:
   ```bash
   /usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate   # "Firewall is disabled" ならファイアウォール自体が OFF(これで完了)
   /usr/libexec/ApplicationFirewall/socketfilterfw --getblockall      # "… set to disabled" なら OK
   ```
3. **画面共有を ON にする**(推奨)。ランナー機が再起動したあと、手元の Mac からログインし直せます。
4. **システムスリープを無効にする**:
   ```bash
   sudo pmset -a sleep 0
   ```
5. **Xcode をインストールしてライセンスに同意する**。手元の Mac と同じ製品版にします(ベータの
   ビルド番号までは揃えなくてもかまいません)。Xcode は <https://developer.apple.com/download/> から
   ダウンロードできます。
   ```bash
   sudo xcodebuild -license accept
   sudo xcodebuild -runFirstLaunch
   ```
6. **Android Studio をインストールする**(Android のテストを実行するときだけ)。Android Studio は
   <https://developer.android.com/studio> からダウンロードできます。初回起動時のセットアップ
   ウィザードで Android SDK を入れてください。
   - SDK は既定の場所(`~/Library/Android/sdk`)のままにします。fleetest は SSH 越しに動くので、
     `~/.zshrc` などで設定した `ANDROID_HOME` は読まれません(fleetest は `ANDROID_HOME` → `ANDROID_SDK_ROOT` → 既定の場所の順に探します)。既定の場所にあれば、何も設定する必要はありません。
   - Emulator(AVD)は Android Studio の Device Manager で作れます。ステップ4で fleetest から
     作ることもできます。
7. **Homebrew をインストールする**(必要なときだけ)。`fleetest remote setup` 自体は Homebrew を使いません。
   ランナー機で実機の iPhone(`libimobiledevice`)・`.apks`(`bundletool`)・Apple Container(`container`)を
   使うときに、括弧内のツールを入れるために必要です。
   - **Homebrew を入れたことがない場合**: ターミナルで次のコマンドを実行します(手順は
     <https://brew.sh/> にもあります)。途中でランナー機のログインパスワードを聞かれます。
     ```bash
     /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
     ```
     終わると「Next steps」の下に `brew` を使えるようにするコマンドが表示されます。表示どおりに
     実行し、`brew --version` が動くことを確認してください。
   - **Homebrew がすでに入っている場合**: `brew --version` が動くことを確認します。しばらく更新して
     いない Mac では、Homebrew が新しい macOS に対応しておらず、まったく動かないことがあります。
     その場合は `brew update` 自体も動かないので、次のコマンドを使い、git で更新します。
     ```bash
     git -C /opt/homebrew fetch origin && git -C /opt/homebrew reset --hard origin/master
     ```
8. **ログインしたままにする**。ログアウトしないでください。画面のロックはかまいません。

まだ足りないものがあれば、ステップ3の `fleetest remote setup` を実行したときに一覧で表示されます。

## ステップ1: SSH の鍵でログインできるようにする

👉 **手元の Mac で作業します。**

### AIへの指示文

```text
user@192.168.xxx.xxx へSSHで接続できるようにして
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

鍵が無ければ `ssh-keygen -t ed25519` で作ります。

```bash
ssh-copy-id user@192.168.xxx.xxx  # ← 適切なユーザー名とホストに書き換えて実行します
ssh -o BatchMode=yes user@192.168.xxx.xxx 'echo ok'  # ok と表示されれば準備完了です
```

</details>
<br>

途中でパスワードの入力が必要になるため、AIアシスタントが作業を止めて入力を求めることがあります。

期待する結果:

- `ssh -o BatchMode=yes user@192.168.xxx.xxx 'echo ok'` がパスワードなしで `ok` と表示される

fleetest はパスワードを入力せずに接続するので、このコマンドがパスワードなしで成功する必要があります。
初めて接続するときに求められるホスト鍵の承認も、ここで済ませてください。

ルーターの向こうにあるランナー機や、22 以外のポートを使うランナー機では、`~/.ssh/config` に
エイリアスを定義し、そのエイリアスを宛先にします([リモート実行](remote_runners_ja.md)の
「別のネットワーク(ルーター越し)のランナー機」を参照してください)。

## ステップ2: マシンを登録する

👉 **手元の Mac で作業します。**

### AIへの指示文

```text
fleetest にマシン M1Max(user@192.168.xxx.xxx)を登録して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

### VSCode 拡張で登録する

1. コマンドパレットで `fleetest: デバイスモニターを表示` を実行し、デバイスモニターを開きます。
2. 「設定」タブを開き、「マシン」の表の「リモートホストを追加」を押します。表に新しい行が
   追加されます。
3. 「user@host」に SSH の宛先を入れます(例: `user@192.168.xxx.xxx`。`~/.ssh/config` のエイリアスでも
   構いません)。
4. 「マシン(任意のエイリアス)」にマシン名を入れます(例: `M1Max`)。空欄にすると、宛先から
   `user@` を除いたもの(例: `192.168.xxx.xxx`)がマシン名になります。
5. 通常、「作業ベースディレクトリ」と「FM 並列枠」は空欄のままで構いません。作業ベースディレクトリの
   既定は `~/fleetest-runner` です。変えるときは、ランナー機にある fleetest 本体の
   クローンの場所を指定しないでください。
6. 行の「確定」をクリックします。「user@host」を入力するまで「確定」は押せません。
   「確定」を押すまでは何も登録されません。

- 登録済みの行を編集すると、変更はすぐ保存されます。
- 行の右端の「−」を押すと、確認のダイアログが出ます。そこで確定すると登録を削除します。
- 「user@host」とマシン名は、他の行と重複できません(マシン名が空欄なら「user@host」から決まる
  名前で比べます。`local` はこの Mac の名前です)。重複していると保存されず、該当する欄に枠が付いて、
  表の下に理由が表示されます。
- 「バッジ色」のボタンを押すと、バッジの色をパレットから選べます。選ばなかった場合は、
  他のマシンと重ならない色が自動で付きます。色はデバイスモニターのマシン名バッジに使われます。
- 「マシン有効」(バッジ色の右・既定 ON)を外すと、そのマシンへはテストを振り分けません。
  実行プロファイルに書かれたデバイスのうち、そのマシンにあるものは使わず、シナリオを残りのマシンに振り分けます。
  このチェックは、この Mac の行にもあります。`--runner` でマシンを明示した場合は、チェックを外していてもそのマシンで実行されます。
- 2行目以降のリモートマシンの行には、左端に上向き矢印のボタンが出ます。押すとその行が1つ上へ移動し、
  変更後の並び順が保存されます。この Mac の行は先頭から動きません。デバイスモニターとダッシュボードの
  マシンの並び(タイル・グラフの行・run ボード・健全性の表)も、すぐに同じ順になります。
- 保存に失敗したときは、表の下に「マシン登録簿への反映に失敗しました: <理由>」と出ます。

### CLI で登録する

```bash
fleetest remote machines add <マシン名> --host user@192.168.xxx.xxx
fleetest remote machines        # 登録を確認する
```

- 別のマシン名で登録済みの宛先は、重ねて登録できません。

- マシン名に使えるのは英数字と `_` `.` `-` だけです。`local` は手元の Mac を表す名前なので使えません。
- 同じ名前でもう一度 `add` すると、登録を上書きします。
- 登録を削除するときは、`fleetest remote machines remove <マシン名>` を実行します。
- このランナー機で使いたい Xcode が `/Applications` 以外の場所にあるときは、
  `--developer-dir <.app へのパス>`(例: `--developer-dir ~/Xcodes/Xcode_27.app`)を付けて
  使う Xcode を固定します。ランナー機の `/Applications` に、使う製品版の Xcode がそれぞれ1つずつしか無ければ、
  付けなくて構いません。

CLI と拡張は同じ登録簿(`~/.config/fleetest/config.json`)を読み書きします。どちらで登録しても結果は同じです。

</details>
<br>

期待する結果:

- `fleetest remote machines` の一覧にマシン名が出る

## ステップ3: ランナー機に fleetest を入れる

👉 **手元の Mac で作業します。**

**この手順は VSCode 拡張からは行えません。** AIアシスタントに頼むか、ターミナルでコマンドを実行します。
ランナー機へ自分で SSH ログインする必要はありません。

### AIへの指示文

```text
fleetest のリモート実行を M1Max(ssh user@192.168.xxx.xxx)にセットアップして。プロジェクトは project1。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

```bash
fleetest remote setup <マシン名> --project <プロジェクト>
```

- `--project` には、手元のテストプロジェクト名(`TestProjects/<名前>`)を指定します。
  プロジェクトが1つだけなら省略できます。
- 初回はビルドがあるので数分かかります。
- 何度実行しても構いません。途中で止まったときは、原因を直してから同じコマンドをもう一度実行すれば、続きから進みます。

コマンドは次の段階を順に進みます。

1. 手元の対象プロジェクトを特定し、ランナー機へ接続できることと、ランナー機に誰かがログインしていることを確認します。
2. ランナー機の前提条件を確認します。人の操作が必要な項目が残っていれば、一覧を表示して止まります。
3. ランナー機の `~/fleetest-runner/` の下に、fleetest とテストプロジェクトを用意します。
4. ランナー機の fleetest を、手元の Mac と同じ版に揃えます。
5. `--profile <実行プロファイル>`(任意で `--scenario <シナリオID>`)を付けたときだけ、最後に
   テストを1本、ランナー機で実際に実行して確認します。付けないとこの確認は行われず、「未実施」の警告が出ます。
   `--skip-verify` を付けて省略することもできます。

終了コードで結果が分かります。

| 終了コード | 意味 | 次にやること |
|---|---|---|
| `0` | 完了(最後のテスト実行による確認まで成功した) | ステップ4へ進む |
| `2` | 必須の確認は成功したが、まだ済んでいない項目がある。人の操作が必要な項目が残っているときや、最後のテスト実行による確認を省略したとき(`--profile` なし、または `--skip-verify`)にこの値になる | 出力に並んだ項目を直し、同じコマンドをもう一度実行する。確認を省略しただけなら、ステップ4〜6でテストを実行して確認すればよい |
| `1` | 失敗 | メッセージを読んで直す(下の「うまくいかないとき」を参照) |

</details>
<br>

ステップ0の準備が残っていると、AIアシスタントは足りない項目の一覧を示して作業を止めます。ランナー機でその準備を済ませてから、
同じ指示をもう一度渡してください。

期待する結果:

- `✅ [ok] verify: dispatch to … passed` と出て、終了コード 0 で終わる
- または終了コード 2 で、未実施の警告だけが残る

## ステップ4: ランナー機のデバイスを実行プロファイルに入れる

👉 **手元の Mac で作業します。**

どのデバイスでテストを実行するかは、実行プロファイルの `devices` で決めます。どのマシンのデバイスかは、
デバイスごとに `machine` で指定します。プロファイルは手元で編集し、実行のたびにランナー機へ自動で送られます。
ランナー機のファイルを直接編集する必要はありません。

### AIへの指示文

```text
M1Max にあるデバイスを調べて、実行プロファイル ios-run に追加して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

### VSCode 拡張で入れる

1. デバイスモニターの「プロファイル」タブで、ランナー機のデバイスを追加したい実行プロファイルを
   開きます。
2. 「デバイスを追加」の「+」を押します。「デバイスを選択」が開きます。
3. 上部の「マシン:」で <マシン名> を選びます。一覧が、ランナー機にあるデバイスに切り替わります。
4. 使うデバイスにチェックを入れます。使いたいデバイスが無ければ、「デバイスを作成」の「+」を押して
   ランナー機に作成できます。作成の前に「「<デバイス名>」を M1Max 上に作成します。よろしいですか?」と
   確認が出るので、「作成」を押します。
5. 「OK」を押します。手元の実行プロファイルの `devices` に、`"machine": "M1Max"` が付いた
   デバイスが追加されます。
6. 実行プロファイルの「デバイス」で、追加したデバイスにチェックが入っていることを確認します。

### CLI で入れる

1. ランナー機にあるデバイスを確認します。
   ```bash
   fleetest remote exec M1Max -- api installed-devices
   ```
2. 実行プロファイル(`TestProjects/<プロジェクト>/profiles/runs/<名前>.json`)の `devices` に、
   `machine` を付けてデバイスを書きます。
   ```jsonc
   { "devices": [
       { "platform": "ios", "machine": "M1Max", "name": "iPhone 17 Pro-01",
         "osVersion": "iOS 27.0", "model": "iPhone 17 Pro", "udid": "<UDID>" } ] }
   ```

</details>
<br>

期待する結果:

- 実行プロファイルの `devices` に、`"machine": "M1Max"` が付いたデバイスが入っている

### プロファイルを作るときの注意

- **手元のデバイスには `"machine": "local"` と書きます**。拡張で追加した場合は自動でそうなります。
- 手元とランナー機のデバイスを、1つの実行プロファイルに混ぜても構いません。全マシンで同時に実行され、
  空いたデバイスから順に、次のシナリオが1本ずつ割り当てられます。
- **アプリは手元でビルドしておきます**。アプリプロファイルの `appPath` が指すアプリは、実行のたびに
  手元からランナー機へ自動で送られます。ランナー機でアプリをビルドする必要はありません。

## ステップ5: つながるか確認する(手元の Mac で)

### AIへの指示文

```text
M1Max に接続できるか、ランナー機の状態を確認して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

### CLI で確認する

```bash
fleetest remote status --runner M1Max
```

```
HOST          REACHABLE  LOGIN  REV          TOOLCHAIN     RUNTIME             FM  BINARY  FREE    LOCK
user@mac2     yes        yes    ✅ 9655a21…  ✅ Xcode27…   ✅ iOS 27.0: 24A434  -   yes     412 GB  free
```

| 表示 | 意味 | 対処 |
|---|---|---|
| `LOGIN` が `no` | ランナー機がログイン画面で止まっている | 画面共有などでログインします |
| `REV` に ⚠️ | fleetest 本体の版が手元と違う(実行は止まります) | `fleetest remote setup M1Max` をもう一度実行します |
| `TOOLCHAIN` に ❌ | 手元の Mac の Xcode と製品版が一致する Xcode がランナー機に無い、または同じ程度に一致するものが複数ある(実行は止まります) | 一致する製品版の Xcode をランナー機に追加でインストールします(他の版を消す必要はありません)。複数あって1つに絞れないときは `--developer-dir` で固定します |
| `TOOLCHAIN` に ⚠️ | Xcode は同じ製品版だがベータのビルド番号が違う(実行は止まりません) | 揃えなくても実行できます。揃えたい場合は両方の Mac を同じビルドにします |
| `RUNTIME` に ⚠️ | ランナー機の iOS Simulator のランタイムが手元と違う | ランナー機で `xcodebuild -downloadPlatform iOS` を実行します(警告だけで、実行は止まりません) |
| `RUNTIME` に ⚠️ `iOS <版>: none` | ランナー機で使う Xcode に対応する Simulator のランタイムが無い(ランタイムは Xcode に含まれていません)。このままでは、その版の iOS のデバイスを作れません | そのランナー機で `xcodebuild -downloadPlatform iOS` を実行します |
| `BINARY` が `no` | ランナー機に fleetest がビルドされていない | ステップ3をもう一度実行します |

`FM` は、`--fm` を付けたときだけ測定します(付けないと `-` と表示されます)。

### VSCode 拡張で確認する

デバイスモニターを開くと、ランナー機のデバイスも手元のデバイスと同じようにタイルで表示されます。
タイルにはマシン名のバッジが付きます。

- タイルが「状態不明」のまま変わらないときは、ランナー機の fleetest の版が手元と揃っていないか、
  SSH で接続できていません。ステップ3をもう一度実行してから、ツールバーの「モニター再起動」を
  押してください。
- ツールバーのグラフ(MEM/CPU など)には、マシンごとの行が出ます。

</details>
<br>

期待する結果:

- `REACHABLE` と `LOGIN` が `yes`、`BINARY` が `yes` になる
- ⚠️ や ❌ が出ていない(出ている場合は、上の「手動で実行する場合」の表に従って直す)

## ステップ6: 最初のテストを実行する(手元の Mac で)

初回はランナー機でシナリオのビルドなどを行うので、テストが始まるまで数分かかります。2回目からは数秒で
始まります。レポート・録画・ログは手元の Mac へ回収されます。

### AIへの指示文

```text
実行プロファイル ios-run で、M1Max にシナリオ <シナリオ名> を実行して。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

### CLI で実行する

```bash
fleetest run --profile <実行プロファイル> --scenario <シナリオID>
```

実行プロファイルのデバイスに `"machine": "M1Max"` が書いてあれば、`--runner` を付けなくても
ランナー機で実行されます。この1回だけ別のマシンで実行したいときは、`--runner M1Max` のようにマシン名を指定します。

起動していない Android の Emulator は、run の開始前に自動で起動されます。事前に起動しておきたいときだけ、次を実行します(任意)。`remote exec` は何も転送しないので、
一度テストを実行してプロジェクトがランナー機へ送られた後に使ってください。実行プロファイルを直したときは、
もう一度テストを実行してから使います:

```bash
fleetest remote exec M1Max -- devices up --profile <実行プロファイル>
```

### VSCode 拡張で実行する

1. コマンドパレットで `fleetest: 実行プロファイルを選択` を実行し、ステップ4の実行プロファイルを選びます。
2. デバイスモニターのツールバーの「テストを実行」を押します。デバイスを起動してから、テストを実行します。
   テストエクスプローラーから実行することもできます。

実行を始める前に、拡張はランナー機の fleetest の版が手元と揃っているかを確認します。

- ずれているときは「リモートのfleetestのバージョンが本機と異なります」と出ます。
  「更新して実行」を押すと、ランナー機を手元と同じ版に揃えてから実行します。
- 揃えられないときは「リモートのfleetestを更新できないため実行できません」というメッセージと理由が出て、実行は止まります。
  これは、手元の fleetest がランナー機より古い、版が分岐している、どちらが古いか判定できない、ランナー機に接続できない、
  Xcode の製品版が違う、などの場合に起こります。
  **Xcode のベータのビルド番号だけが違うときは、実行は止まりません**(警告だけが出ます)。

</details>
<br>

期待する結果:

- シナリオがランナー機で実行され、結果が出る
- レポート・録画・ログが手元の Mac へ回収される

## fleetest を更新したとき

手元の fleetest を更新したら、ランナー機も同じ版に揃えます。揃っていないと、実行は始まりません。

### AIへの指示文

```text
ランナー機 M1Max の fleetest を手元と同じ版に揃えて。
```

<details>
<summary><b>手動で実行する場合(クリックで詳細表示)</b></summary>

- **CLI**: `fleetest remote setup M1Max` をもう一度実行します。版を揃えるだけなら
  `fleetest remote align M1Max` でも構いません。
- **VSCode 拡張**: テストを実行するときに出る「更新して実行」で揃えられます。

</details>

## 1台のランナー機を複数人で使うとき

- 各自が手元の Mac の `~/.config/fleetest/config.json` に `issuerId`(自分の名前。例: `tanaka@dev-mbp`)を
  書いておきます。この値はランナー機に作る作業場所の名前にもなるので、一度決めたら変えないでください。
- **各自が1回ずつ `fleetest remote setup M1Max` を実行します**。自分用の作業場所がランナー機に
  作られます。
- 同時に実行できるのは1人だけです。順番の待ち方、使用状況の表示、設定については、
  [リモート実行](remote_runners_ja.md)の「1台のランナー機を複数人で使うとき」にまとめてあります。

## うまくいかないとき

| メッセージ・症状 | 原因 | 対処 |
|---|---|---|
| `cannot reach … over ssh` | 鍵でログインできない、または宛先が違う | ステップ1をやり直します |
| `must not contain ':'` | 宛先にポート番号を書いた(`host:2222`) | `~/.ssh/config` にエイリアスを作り、そのエイリアスを宛先にします |
| `remote setup` が終了コード `2` で終わる | 人の操作が必要な項目がランナー機に残っている | 出力に並んだ項目を直し、同じコマンドをもう一度実行します |
| `Xcode 27.2 or later is required` | ランナー機で選択されている Xcode が 27.2 より古い | ランナー機に Xcode 27.2 以降を入れます(ステップ0の5。他の版を消す必要はありません)。`xcode-select -p` が古い Xcode のままなら、ランナー機で `sudo xcode-select -s <新しい .app のパス>` を実行します。そのあと `fleetest remote setup` をもう一度実行します |
| `is sitting at the login window` | ランナー機がログイン画面で止まっている | 画面共有などでログインします |
| `git revision mismatch` | 手元とランナー機で fleetest の版が違う | `fleetest remote setup M1Max` をもう一度実行します |
| `toolchain mismatch` | 手元の Mac の Xcode と製品版が一致する Xcode がランナー機に無い。macOS の版は関係ありません。ベータのビルド番号が違うだけなら、このメッセージは出ません | 一致する製品版の Xcode をランナー機の `/Applications` に追加でインストールします(既に入っている版を消す必要はありません) |
| `could not tell which installed Xcode to dispatch with: … match this Mac's product version` | 手元の Mac の Xcode と製品版が一致する Xcode が、ランナー機に複数ある | 次のコマンドで、使いたい Xcode を固定します: `fleetest remote machines add <マシン名> --host <宛先> --developer-dir <.app へのパス>` |
| `could not tell which installed Xcode to dispatch with: none of the …` | 手元と一致する Xcode がランナー機に1つも無い(見つかったすべての Xcode がメッセージに並びます) | 手元と同じ製品版の Xcode をランナー機に追加でインストールします(他の版を消す必要はありません)。`--developer-dir` で固定しても解決しません |
| `no runner workspace at …` | あなたの作業場所がランナー機にまだ無い | `fleetest remote setup M1Max` を1回実行します |
| `no running emulator for AVD …` | Android の Emulator が起動していない(run の開始前の自動起動にも失敗した) | ステップ6の `devices up` で起動を試し、出力を確認します |
| `app package not found at …` | 手元の `appPath` にアプリが無い | 手元でアプリをビルドするか、`appPath` を直します |
| タイルが「状態不明」のまま | ランナー機の fleetest の版が古い、または SSH で接続できない | ステップ3をもう一度実行し、ツールバーの「モニター再起動」を押します |

ここに無いメッセージは、`fleetest remote status --runner <マシン名>` の出力(ステップ5)と
`fleetest doctor` の結果を添えて、[トラブルシューティング](../in_action/troubleshooting_ja.md)の「不具合を報告するとき」の
手順で報告してください。

### Link
- [index](../index_ja.md)
- [リモート実行](remote_runners_ja.md)
