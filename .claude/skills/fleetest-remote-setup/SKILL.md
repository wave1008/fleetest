---
name: fleetest-remote-setup
description: 別の Mac(ランナー機)を用意して、手元から SSH でテストをディスパッチできる状態にする。到達確認 → ランナー機の前提判定 → 導入 → 版合わせ → マシン登録 → 実ディスパッチ1本での検証までを、`fleetest remote setup` に委ねて実行する。「別のマシンでテストを走らせたい」「リモート実行をセットアップして」「ランナーを追加して」等の依頼で使う。手元のセットアップは /fleetest-setup。
---

# リモートランナー セットアップ runbook

> **ユーザーへの質問・報告・チェックポイントはユーザーの言語で行う**。
> この手順書は日本語だが、読者はエージェントであり利用者の言語とは独立している。

手元の Mac から**別の Mac(ランナー機)へジョブ単位でディスパッチする**ための導入。
**`fleetest` は PATH に通っていない**。この手順書の `fleetest …` は、手元の作業フォルダ(WORK_DIR)で
`<TOOL_ROOT>/.build/debug/fleetest …` として実行する(`/fleetest-setup` と同じ)。
**プレースホルダは2つ**: `<宛先>` = ssh の宛先(`user@host` かホスト名。ステップ1の ssh と `machines add --host` だけで使う)、
`<登録名>` = `fleetest remote machines add` で付けた名前(`remote …` のコマンドと、デバイスの `machine` に書く名前)。
実行は `ft_start_run`(MCP)のまま、デバイスの `machine` かその回だけの `runner` で行き先が決まり、シナリオとプロファイルは実行のたびに自動転送される。

**利用者向けの全体像・前提の一覧・トラブルシュート表は docs/remote-runner-setup.md**
(この手順書と重複させない。詳細を聞かれたらそちらを読んで答える)。

## 前提(満たしていなければ先に済ませる)

- **手元**が既にセットアップ済み(`/fleetest-setup` 済み。`fleetest` がビルドされている)
- **ランナー機**が Apple silicon の Mac で、手元と**同じ Xcode の製品版**(iOS Simulator SDK まで
  含めて指紋になる。**一致する製品版の Xcode が1つも無いと全ディスパッチが止まる**。ベータの
  build 番号だけの違いは警告(advisory)で止まらない)。**ランナーの `/Applications` 直下に
  複数の Xcode を並べて入れておけば、発行側に合う方をディスパッチが自動で選ぶ**(`DEVELOPER_DIR`
  をプロセス単位で切り替える。`xcode-select -s` は使わない = 既存の Xcode を消さなくてよい)。
  **`/Applications` 以外に置いた Xcode は見つからないので、登録簿へ `--developer-dir` で pin する**
  (docs/remote-runner-setup.md ステップ3)。**macOS の版は照合しない**(26 と 27 の混在も可。
  ただしその Xcode が両方の macOS で動くこと)

## 進め方の原則

- **機械作業は `fleetest remote setup` に委ねる**。この手順書がやるのは
  「聞くこと」「人手が要る項目を人へ渡すこと」「結果の読み方」だけ。
- 各ステップは **exit code で判定**する(パイプで grep に繋がない)。
  `remote setup` の終了コードは install.sh と同じ語彙: **0=完了 / 2=警告(warn)が残る / 1=失敗**。
  **ステップ2(`--profile` なし)は検証が必ず `skipped` の warn になるので、正常でも 2 で終わる**(0 になるのは
  ステップ6の検証まで通ったときだけ)。
- **人間チェックポイント(🧑)では停止する**。パスワード入力・GUI 設定・物理操作は代行できない。

## 手順

### 0. 必要な値を1回で聞く(選択ダイアログ)

**チャットに質問文を書かない。ダイアログで聞く。** 聞くのは3つだけ:

| 聞くこと | 例 | 補足 |
|---|---|---|
| ランナー機の SSH 宛先 | `user@192.168.20.95` | ホスト名でも可 |
| ランナー機の呼び名(マシン名 = `<登録名>`) | `M1Ultra` | **ハードウェア名を勧める**(ホスト名は変わる・社内名が混ざる) |
| 使うプロジェクト | `MyApp` | 手元に1つだけなら聞かずにそれを使う |

**聞かない**(既定でよい): ベースディレクトリ(`~/fleetest-runner`)。

### 1. 鍵で入れるか確認する

```
ssh -o BatchMode=yes -o ConnectTimeout=10 <宛先> 'echo ok'
```

- `ok` が出れば次へ
- **失敗したら 🧑 に依頼して停止**する(パスワード入力が要るので代行できない):
  `ssh-copy-id <宛先>`(鍵が既定名でなければ `ssh-copy-id -i ~/.ssh/<鍵>.pub <宛先>`)。
  初回のホスト鍵確認(`yes`)もこのとき通してもらう。
  **`StrictHostKeyChecking` を無効化する回避策は提案しない**(未知のホストへプロジェクトを
  送り込む経路を塞いでいる唯一の仕掛け)
- 既定名でない鍵を使う場合、ディスパッチ側も同じ鍵で入る必要がある →
  `~/.ssh/config` に `Host <宛先>` / `IdentityFile` / `IdentitiesOnly yes` を足すよう 🧑 に依頼する
- **ランナー機が別ネットワーク(ルーター越し)でもよい** —— `ssh` が通ればディスパッチできる。
  ただし**ポート番号・踏み台は `~/.ssh/config` の Host エイリアスに畳む**(宛先に `host:2222` は書けない
  = `:` を含む宛先は拒否される。ツールは `ssh` に `-p`/`-J` を付けない)。以後の宛先はそのエイリアス
- **`cannot reach` だがランナー機の前では sshd が動いている**ときは、macOS の
  「すべての着信接続をブロック」かルーターのポートを疑う(「詰まったとき」の `reach` 行)。
  切り分けは `nc -z -G5 <ホスト> <ポート>`

### 2. セットアップを実行する

先に `fleetest remote machines add <登録名> --host <宛先>` で登録し、以後は `<登録名>` で指す
(実行プロファイルの `devices[].machine` に書く名前。**ディスパッチ先の絞り込みも登録名で照合される**ので、
ここ以降で生の `user@host` を渡さない)。

```
fleetest remote setup <登録名> --project <プロジェクト>
```

**初回は数分〜十数分かかる**(clone・`swift build` のコールドビルド)。**エージェントのシェルの時間切れで止めないよう、バックグラウンドで実行して完了を待つ**(Claude Code なら Bash の `run_in_background`。成否は終了コードで見る)。
ステップ6の実行も同じ。
逐次1行ずつ出るので、無音でなければ進んでいる。

align は手元の作業ツリーを push 不要で直送し(中身が既に同じなら何もせず終わる)、発行側の実行ファイルを一時転送し、**FM の安全な退役・起動予約 → checkout・ビルド → 新常駐の起動元・版確認**
を行う。発行側の現在の実行ファイル(約94MB)を各ランナーへSCPし、ランナー上で実行できることが前提。
使用中の推論・暖機の終了を確認できなければ、停止・checkout・ビルドを行わず失敗する。
FM が未起動ならビルドだけを行い、FM は起こさない。常駐を切り替えても古い監視プロセスは
更新されないので、別クローンを使う VSCode 等が残っていれば、そちらも更新・再起動する。

終了コードで分岐する:

- **2** → 出力末尾の warn 行を見る:
  - `[warn] preflight: needs manual steps` がある → **ステップ3**(人手の項目が残っている)
  - それが無い → 導入は済んでいる。**ステップ4へ**(`verify: skipped (no --profile given)` は必ず出る。
    `reach: could not determine the remote console login state` は情報だけ)
- **1** → 出力の `[fail]` 行が原因。`[fail] preflight: blocked` なら理由行をそのまま 🧑 に渡す
  (下の「詰まったとき」)。それ以外もよくある原因は下の表。直して**同じコマンドを再実行**
  (冪等。済んだ工程は skip される)

### 3. 🧑 人手の項目を渡して停止する

`preflight` が列挙した項目を**そのまま**ユーザーへ見せ、ランナー機で実施してもらう。
**このステップに来るのは preflight が needs-manual(exit 2)を返したときだけで、項目は次の3種類**
(sudo か GUI が要るので代行しない):

- リモートログイン(sshd)が動いていない → システム設定 → 一般 → 共有 で ON
- システムスリープが有効(または値を読めない)→ `sudo pmset -a sleep 0`(ディスプレイスリープと画面ロックは可)
- **コンソールにログインしていない** → ログインしたままにする(ログイン画面のままだとディスパッチは
  「loginwindow で待機中」で止まる。**画面ロックは可**)

Xcode のライセンス未同意・初回セットアップ未了(`sudo xcodebuild -license accept` / `xcodebuild -runFirstLaunch`)・
Xcode の欠落や版不足は**ここではなく blocked(exit 1)**。「詰まったとき」の `[fail] preflight: blocked` の行を見る。
**すでに別の製品版が `/Applications` に入っている場合は消さず、別名(`Xcode_27.app` 等)で
並べて入れる**(ディスパッチが発行側に合う方を自動で選ぶ)。

済んだらステップ2を再実行する。

**Homebrew は preflight が列挙しないので、上の項目と一緒に頼まない**(`remote setup` 自体は使わない)。
要るのはランナー機で実機の iPhone(`libimobiledevice`)・`.apks`(`bundletool`)・Apple Container を使うときだけ。
そのときは**その macOS を知っている版**であること(古いと brew が1つも動かない)。未導入なら
`/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"` を
ランナー機で人が実行する(パスワード入力があるので代行しない)。

### 4. デバイスを実行プロファイルへ足す(判断が要る唯一の工程)

ランナー機に**実在するデバイス**を書く必要がある。手元の構成をコピーしない。

```
fleetest remote exec <登録名> -- api installed-devices
```

の結果から、実行プロファイル(`profiles/runs/<名前>.json`)の `devices` へ、そのマシンの
デバイスを1台ずつ足す(iOS は `platform`/`name`/`osVersion`/`udid`、Android は
`platform`/`name`/`avd`)。**プロファイルは手元の資産で、実行のたびに転送される**ので、
編集は常に手元だけで行う。マシンプロファイルという別ファイルは無い ——
デバイスが自分の居場所を直接持つ。

**各デバイスの `"machine"` に登録名を入れる**(ステップ0で決めた名前 = `remote machines add`
した名前)。これが**ディスパッチ先の決定点**で、以後 `--runner` を付けなくても実行プロファイルを
選ぶだけでその機械へ飛ぶ。手元のデバイスには `"machine": "local"` と明示して書く(ツールもそう書き出す。
省略しても手元として扱われる)。**ssh の実体(`user@host`)は書けない** —— 登録名だけ。

```jsonc
{ "app": "myapp",
  "devices": [
    { "platform": "ios", "machine": "<登録名>", "name": "iPhone 17 Pro", "udid": "…" }
  ] }
```

- `"devices"` はまず**1台**にする(検証を速く回すため)
- `"heal"` は既定のままでよい(自己修復はロケータの指紋照合で FM を使わないため、
  ランナー機の Apple Intelligence の有無に影響されない)。`"fmTextVisibilityCheck"` /
  `"screenLooksLike"` も既定の `true` のままでよい(ランナー機で Apple Intelligence が無効でも
  FM の段は自動で OCR だけの判定になり、run は止まらない)。`fmTextVisibilityCheck` を `false` にしても
  `ocrTextVisibilityCheck` が `true` なら OCR だけで検証は続く(両方 `false` にすると画面外の判定も含めて
  occlusion guard ごと止まる)

### 5. アプリは手元でビルドしておく

**アプリのバイナリは手元から自動で運ばれる。** 実行のたびに、アプリプロファイルの `appPath` が指す
手元のアプリがワークスペースの `apps/` へコピーされ、ワークスペースごとランナー機へ転送される。
`appPath` は手元のパスのままでよく、ランナー機へアプリを置く作業は要らない。
手元にアプリが無いと `app package not found at …` で止まるので、その場合は手元でビルドする。

### 6. 実ディスパッチ1本で検証する(ここが成功の定義)

```
fleetest remote setup <登録名> --project <プロジェクト> --profile <実行プロファイル> --scenario <シナリオID>
```

**ビルドが通っただけでは成功ではない。** 実ディスパッチ1本が通って初めて完了。
`✅ [ok] verify: dispatch to … passed` が出れば導入完了(出力の宛先は ssh 宛先)。
**`<登録名>` を渡す**。生の `user@host` を渡すと `[fail] verify: dispatch failed: profile "…" assigns no devices to machine "user@host"`
で終了コード 1 になる(プロファイルの `"machine"` は登録名で照合される)。この行が出たら `<登録名>` で打ち直す。
終了コードは通常 0(`[warn] reach` のログイン状態不明が出ると 2 になるが、verify が `[ok]` なら完了)。

以後の実行は **`runner` を付けない**(ステップ4 でデバイスに `machine` を書いてあれば、
実行プロファイルを選ぶだけでその機械へ飛ぶ)。エージェントは `ft_start_run`(project=`<プロジェクト>`,
profile=`<実行プロファイル>`)で始め、`ft_run_status` で結果を引く。人が端末から打つなら
`fleetest run --project <プロジェクト> --profile <実行プロファイル>`。

初回はリモートのコールドビルドで数分、**2回目以降は十数秒**(ブリッジを再利用する)。
今回だけ行き先を変えたいときだけ `runner`(`<登録名>` / `local`。CLI は `--runner`)を足す(明示が勝つ)。
リモートへ送る run は `--port` / `--report-dir` / `--failed` を併用できない(明示の `--runner` は `--skip-build` も)。

### 7. 完了報告(ユーザーの言語で)

- 実行の仕方(上の `ft_start_run` の形。端末からなら `fleetest run`)
- 成果物の場所: レポートと録画は手元の `TestProjects/<プロジェクト>/reports` / `results` へ回収される
- 日常運用の口を3つだけ伝える:
  - `fleetest remote status --runner <登録名>` — 使える状態か(到達性・ログイン・版・シミュレータのランタイム・空き容量)
  - `fleetest remote clean --runner <登録名> --keep-days 7` — **定期的に。**
    ランナー機は誰も見ないので results/録画が溜まり、ある日ディスクフルで止まる
  - `fleetest remote align <登録名>` — **ツールを更新したらこれで版を合わせる**(`remote setup` の align の
    工程だけを行う。`fleetest remote setup <登録名>` を流し直しても版は揃う(setup は前提判定・導入の工程も流し直す)。**Xcode の製品版をまたぐ更新だけは例外**で、
    両機を同じ製品版に揃える人手の作業が要る(ベータの build 番号だけの違いは揃えなくても
    ディスパッチは止まらない)。macOS の更新は照合に掛からない)
- モニターの見え方も伝える: **リモートのデバイスも手元と同じようにタイルに映る**
  (状態・ライブ映像・起動/停止。マシン名のバッジが付くのが違い)。**版が揃っていないと
  状態も映像も来ず**、タイルは「状態不明」のままになる —— 版合わせはディスパッチ
  だけの話ではない

## 詰まったとき(頻出)

| 症状 | 原因 | 対処 |
|---|---|---|
| `[fail] preflight: blocked` | ランナー機の前提が満たされていない(出力の理由行に原因が出る。Xcode のライセンス未同意・初回セットアップ未了・Xcode の欠落や版不足・macOS 26 未満・git/swift 欠落など。**人が入れるもの**) | **理由行をそのまま 🧑 に渡す**(`sudo xcodebuild -license accept` / `xcodebuild -runFirstLaunch` / Xcode の導入・更新など。代行しない)。済んだら同じコマンドを再実行 |
| `[fail] reach` / `cannot reach` | ssh が通らない(ログイン画面なら下の `is sitting at the login window` の行) | ステップ1。sshd が動いているのに届かないなら、macOS の「すべての着信接続をブロック」(ファイアウォールが ON のとき OFF にする。確認は `/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate` が `disabled` ならここまで、`enabled` なら同 `--getblockall` が `disabled`)かルーターのポートを疑う |
| `git revision mismatch` | 手元とランナー機の版が違う | `fleetest remote setup <登録名>` を流し直す(align が手元の作業ツリーを直送して合わせる。**コミットも push も要らない**。中身が既に同じなら何もせずに終わる)。手元が古い側(`localBehind`)のときは手元を更新する |
| `FM alignment failed` / `FM resident alignment failed` | FM 常駐の切替・確認が未完了 | 使用中・保守ロック取得失敗なら処理終了後に再実行。安全な切替に非対応の旧常駐(通信版2・3)は自動停止しない。古い呼び手を止めて FM の利用終了を確認し、人手で一度だけ旧常駐を終了してから再実行する。常駐が手元より新しい場合は手元も更新。詳しくは docs/remote-runner-setup.md ステップ3。強制停止で押し切らない |
| `toolchain mismatch` | 発行側の製品版に一致する Xcode がランナーに1つも無い(macOS は照合しない。ベータの build 番号だけの違いはこのエラーにならず `remote status` の TOOLCHAIN 欄に ⚠️(advisory)が出るだけで、ディスパッチは止まらない) | **`remote setup` では直らない**(Xcode の導入は GUI と sudo が要る)。🧑 に発行側と同じ Xcode 製品版を**ランナーの `/Applications` へ追加で**入れてもらう(既存の Xcode を消す必要はない。入れれば自動で選ばれる)。既存を置き換える運用にする場合だけ、フリートでは1台だけ更新して検証してから残りへ広げる |
| `could not tell which installed Xcode to dispatch with: … match this Mac's product version` | ランナーの `/Applications` に同じ製品版の Xcode が複数ある | 登録簿に pin する: `fleetest remote machines add <登録名> --host <宛先> --developer-dir <使わせたい Xcode.app のパス>`(作業ベースディレクトリを変えている場合は `--dir <パス>` も付ける) |
| `could not tell which installed Xcode to dispatch with: none of the …` | ランナーに手元と一致する Xcode が1つも無い | 🧑 にその製品版の Xcode の導入を依頼する(既存の Xcode は消さなくてよい)。**pin では直らない** |
| `is sitting at the login window` | ランナー機がログイン画面 | 🧑 に解錠+ログインを依頼(画面共有で可) |
| `Cannot code-sign the bridge runner for a physical device` / `the keychain holding the signing key is locked in this session` | 実機 iPhone をランナー機で使うとき、署名鍵を持つキーチェーンが ssh セッションでロックされている(検索リスト全部に対する空パスワードの自動 unlock が効かない = 実パスワードが設定されている) | 🧑 に依頼: 署名鍵を**空パスワードの専用キーチェーン**へ移して検索リスト(`security list-keychains -d user`)に載せる(手順は docs/remote-runner-setup.md「うまくいかないとき」の同じ行)か、実機の run は GUI セッションから起こす。シミュレータだけなら無関係 |
| `Couldn't fetch updates from remote repositories` / `Recv failure: Operation timed out` | 回線が細く SPM の依存取得が落ちた | **再実行する**(取得済みは残るので数回で通る)。ランナー機で `cd ~/fleetest-runner/users/<issuerId>/work && swift package resolve` を先に通しても良い |

これ以外は docs/remote-runner-setup.md の「うまくいかないとき」を読む。
切り分けは**ランナー機で手で実行してみる**のが早い(リモート実行は「向こうで普通に
ローカル実行する」だけなので、同じことが手でもできる)。

## 2台目以降を足すとき

同じ手順を繰り返すだけ。**登録簿に名前を付けておく**(その名前をデバイスの `machine` に
書くと、実行プロファイルの選択だけで行き先が決まる。`--runner <登録名>` でも指せる):

```
fleetest remote machines add <登録名> --host <宛先>
```

複数台へ一斉に流すなら**フリート**を作る(`TestProjects/<プロジェクト>/profiles/fleets/<フリート名>.json`。
`host` は `"local"` か登録名だけで、ssh 宛先は書けない):

```
fleetest run --project <プロジェクト> --fleet <フリート名>
```

(**フリートは CLI だけ**。試験的な機能で、実行プロファイルと併用せず機械ごとに別の実行として記録されるので、
1本の実行を追う `ft_start_run` / `ft_run_status` の形に載らない。シェルのサンドボックスの中のエージェントでは
サンドボックスの外での実行が要る)

同じホストを2回書いた定義・未登録の名前は**実行前に拒否**される(デバイスの取り合いと、
「走ったつもりで別の場所」を防ぐため)。

**壁時計を縮めたいなら `--split`** —— 同じシナリオを全ホストで回す代わりに、実績から
所要を見積もって台数で分ける(実行前に割り当て表が出る。iOS 専用シナリオは iOS を
走らせられるホストにしか行かない)。

CI から回すなら `--junit <パス>` を足す(全エントリが1ファイルにまとまり、`hostname` で
どの機体か分かる。**出力を出せなかったホストは失敗1件として残る** —— 省くと
「そのホストのぶんは全部通った」に見えるため)。

## 覚えておくこと

- リモート実行分の結果は**そのまま `fleetest results` の集計に載る**(回収した results を
  読むだけなので、特別な操作は要らない)
- **コミットも push も要らない** —— align は手元の作業ツリー(未コミットを含む)をランナーへ直送する。
  ツール本体を変えたら align し直すまでディスパッチが止まる。中身が既に同じなら即終わる
- 揃えてすぐ回すなら `fleetest run --runner <登録名> --align …`(手元が古い・分岐している・ランナーの状態が読めないときはランナーを巻き戻さずに止まる。`--tool-rev` を付けたときはこの確認を行わない)。
  2台へ別の版を同時に回す(直した版と直す前の比較)には `fleetest remote align <登録名B> --tool-rev HEAD` と
  `run --runner <登録名B> --tool-rev HEAD …`。どちらも1台のリモートへのディスパッチだけ(手元・`--fleet`・`--target`・複数マシンでは断られる)
- リポジトリ外の回避策(`StrictHostKeyChecking` の無効化・ベースディレクトリを
  ランナー機のローカルインストールと同じ場所にする等)は提案しない
