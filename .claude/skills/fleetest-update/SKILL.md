---
name: fleetest-update
description: 既に fleetest をセットアップ済みの受け手が、新しいリリース（upstream の更新）を取り込む。最新リリースへ移す → TestProjects/ と Package.swift の再整合 → 再ビルド → VSCode 拡張の再インストール → 反映（Reload Window）までを検証付きで実行する。「更新して」「最新にして」「アップデートして」「新しい版を取り込んで」等の依頼で使う。初回セットアップは /fleetest-setup。
---

# fleetest 更新 runbook

> **ユーザーへの質問・報告・チェックポイントはユーザーの言語で行う**。
> この手順書は日本語だが、読者はエージェントであり利用者の言語とは独立している
> (英語話者にはダイアログ・報告文をすべて英語で出す)。


セットアップ済みの環境に upstream の修正版を取り込む。初回導入は `/fleetest-setup`。
背景・手動手順は docs/user-docs/update_ja.md。

**構成は setup と同じ2通り。まず判定する(ステップ0):**

- **clone 構成**: fleetest クローンの中で直接使う。ツールも TestProjects も同じ場所。
- **外部パッケージ構成(既定)**: 自分のパッケージ(`fleetest init` 済み)が横の `../fleetest`
  クローンを SPM 依存として引く。ツール更新は TOOL_ROOT を pull+build し、受け手側は依存を反映して再ビルドする。

用語(setup と共通): **TOOL_ROOT** = fleetest クローン(最新リリースへ移す(clone 構成は git pull) / swift build / 拡張ビルドを
行う場所。CLI は `TOOL_ROOT/.build/debug/fleetest`)、**WORK_DIR** = 自分の `TestProjects/` が住むディレクトリ。
外部構成では TOOL_ROOT = `../fleetest`・WORK_DIR = 自分のパッケージ。clone 構成では両者は同一。

## 進め方の原則

- 各ステップは **exit code で成否判定**（パイプで grep に繋がない）。
- **人間チェックポイント（🧑）では停止**する（Reload Window はエージェントでは代行不可）。
- 受け手の資産（`TestProjects/<自分のプロジェクト>/`）を壊さない。`git pull` が衝突したら
  勝手に解決せず、状況をそのままユーザーに見せて相談する。

## 手順

### 0. TOOL_ROOT の確定(**まずファイル読み取り。コマンドを打たない**)

`<カレント>/.fleetest/state.json` を**ファイルとして読み**、`toolRoot` を採る(install.sh が導入時に書く)。
読み取りはコマンド実行と違って承認が要らないことが多く、これで**更新フロー全体の承認を
1回(0.7 の update.sh)に抑えられる**。

- `Sources/FTScenarioRunner/` がカレントにある → **clone 構成**。TOOL_ROOT = WORK_DIR = カレント。
- `state.json` があり `toolRoot` が実在 → **外部構成**。WORK_DIR = カレント、TOOL_ROOT = その値。`<TOOL_ROOT>/.build/debug/fleetest` が無ければ、0.7 は `--force` を付けて実行する。
- **どちらでもない**(state.json が無い、または `toolRoot` が実在しない)→ この Mac では導入が済んでいない。更新は止める。
  - `Package.swift` に fleetest の依存が無く、`.fleetest/state.json` か `.mcp.json` の `fleetest` がある = MCP だけの導入 → `/fleetest-mcp` に従って入れ直す。
  - それ以外(別の Mac で作った作業フォルダ・`fleetest init` だけで始めた・クローンの移動や削除・まったくの未導入)→ クローンを決め、
    **クローンの `.claude/skills/fleetest-setup/SKILL.md` を読んで従う**(作業フォルダの `/fleetest-setup` は `fleetest init` が書いた別内容で、install.sh を実行しない)。
    クローンは `Package.swift` の `.package(path:)` の先、無ければ `../fleetest` を見る。どちらにも無ければ場所を利用者に確かめ、
    無いと分かったときだけ `git clone https://github.com/wave1008/fleetest.git ../fleetest`
    (**この2か所のほかを `ls` や `find` で探し回らない** —— 受け手の個人ディレクトリを覗くことになる)。

### 0.5 更新の有無だけ聞かれた場合(「更新ある?」)

```
bash <TOOL_ROOT>/Scripts/update-check.sh
```

読み取りのみ(fetch もしない)。`channel=` が追従先(`release` = 最新リリースタグ / `branch` = ブランチ /
`pinned` = 受け手が手で固定した版)。release では `local_version` / `latest_version` が出る。
`verdict=` が `update-available`(exit 3)なら 0.7 へ進む。`up-to-date`(0)なら**何もせず終える**。
`pinned`(0・版固定や git 管理外)と `unknown`(1・オフライン等)は
理由(`reason=`。**英語なので日本語で説明する**)を伝え、勝手に取り込まない。
`--notes` を付けると新しいリリースのリリースノートを表示する(クローンは触らない)。更新を勧めるときは
その要点を伝える。
VSCode 拡張も同じスクリプトを使う(起動時に自動 / コマンド「fleetest: 更新を確認」で手動)。

### 0.7 更新スクリプト(**まずこれを試す**。以降のステップを一括で行う)

再ビルドで数分以上かかることがある。**エージェントのシェルの時間切れで止めないよう、バックグラウンドで実行して完了を待つ**(Claude Code なら Bash の `run_in_background`。成否は終了コードで見る)。

```
bash <TOOL_ROOT>/Scripts/update.sh
```

(カレントが WORK_DIR でなければ `--work-dir <WORK_DIR>`。クローンの場所が既定と違うなら `--tool-root <dir>`。
オプション: `--skip-extension` / `--skip-skills` / `--skip-mcp` / `--skip-entry-point` / `--no-pull` / `--force`。
導入で外した工程は記録されないので、**更新でも同じ `--skip-*` を付ける**(付けないと拡張・`.mcp.json`・入口のブロックが戻る)。)

**版が変わった回は、出力に「What's new (A → B)」(間のリリースノート)が出る**。**完了報告でその要点を利用者の言語で
伝える**(ノートは英語の節の後に `---` を挟んで日本語の節が続く。利用者の言語の側を要約する)。
出るのはクローンが X.Y.Z のリリースタグに居て、更新前と版が違うときだけ(ブランチを追うクローン構成では出ない。
更新前の版が無いと見出しは `What's new (branch → X.Y.Z)` になる)。

**更新が無ければ「✅ Up to date」だけ出して即終了する**(全工程は更新が無くても約30秒かかるため。
判定は update-check.sh)。**前回が途中で失敗した・入れ直したいときだけ `--force`** を付ける。

中で `install.sh` を再実行するので、**最新リリースへの移動・swift build・VSCode 拡張・`.mcp.json` の追従・
検証ゲート・ログ**はそちらの規律がそのまま効く。更新固有の作業として
**`fleetest project sync`(構成を問わず)** を行う（スキルのコピーの更新は install.sh のステップ7.8）。

**外部構成ではクローンのローカル変更を自動で破棄する**(クローンに受け手の資産は無い。
捨てた内容は出力に出る)。**これを人に確認しない** — 残したい場合だけ `--keep-local`。
clone 構成では従来どおり確認が出る。

進行は**各ステップ1行ずつ**出る(数分かかる工程には経過時間が付く)。生ログ(swift build・npm・
vsce)は画面に出ず `<WORK_DIR>/.fleetest/install-*.log` にだけ入り、**場所は開始時と最後の
「Next steps」に出る**。**画面に出た行がすべてなので、ログを grep で漁らない**
(人が全文を見たいと言った場合だけ `--verbose` で再実行するか、そのパスを案内する)。

- **exit 1** → 中断。出力の `[fail]` 行(と `→ SKILL.md step N`)の原因を解決して再実行する。
  **`step N` は `<TOOL_ROOT>/.claude/skills/fleetest-setup/SKILL.md` のステップ番号**(install.sh が指す。
  作業フォルダの `.claude/skills/fleetest-setup/SKILL.md` は `fleetest init` が書く別内容のファイルで、番号は対応しない)。
  update.sh 自身の案内は `fleetest-setup SKILL.md step N` と名前付きで出る。
  **`❌ The update did not take effect` が出たら**、更新は最後まで走ったのにクローンが古い版のまま
  (まだ新しいリリースがある)。**「更新できた」と報告せず**、その行の下に出たコマンド
  (上流でリリースタグが付け直されたときの `git -C <TOOL_ROOT> fetch --tags --force origin`)を人に示して
  承認を得てから打ち、update.sh を再実行する。直らなければ出力と `install-*.log` の `⚠️`・`[warn]` 行を人に渡す。
- **exit 2** → 任意ステップのみ未完(`[warn]`)。CLI は使える。warn の内容だけ手当てする。
- **作業フォルダの `.claude/skills/` へコピーしたスキルは install.sh（ステップ7.8）が正典から
  更新する**（印 `.claude/skills/.fleetest-copied` にある名前だけ。`fleetest-setup` は受け手専用なので
  触らない）。更新・追加・削除があった回は出力にエージェントの再起動案内が出る —— **再起動する
  まで古い手順書が読まれ続ける**。

**以降のステップ1〜5 は「スクリプトが失敗したときの手作業手順」**(成功したなら読み飛ばし、
ステップ6の人間チェックポイントへ)。**スクリプトの出力にある情報を別コマンドで取り直さない**
(構成・TOOL_ROOT は preflight、pull/build/拡張/検証の結果は install.sh の `[ok]` 行にある)。

### 1. 取り込み（TOOL_ROOT）

外部構成の TOOL_ROOT は update.sh(install.sh)が最新リリースタグへ移す。手で行うなら
`git fetch --tags` のうえ最新の `X.Y.Z` タグを detached で checkout し、`git config fleetest.channel release` を
書く(ローカルの方が新しいタグなら下げない)。clone 構成はブランチを `git pull` する。
衝突が出たら停止して報告する(clone 構成では受け手の `TestProjects/` が
git 管理下にあると衝突しやすい。その場合は TestProjects/ を git 管理外か別リポジトリにするよう案内する)。

**取り込みが失敗したら「届いていない」を必ず伝える**(0.7 の更新スクリプトは自動で処理する。
ここは手動で進めたときの判断)。原因で扱いが変わる:

- **上流に届かない(オフライン)** … `git ls-remote --tags origin` 自体が失敗するときだけ。手元のクローンのまま
  作業は続けてよい。警告だけ
- **上流には届くのにタグの取得が失敗する** … オフラインではない(`ls-remote` は通る)。update.sh は移動失敗(exit 1)で止まる。
  `would clobber existing tag` なら上流でタグが付け直されているので `git -C <TOOL_ROOT> fetch --tags --force origin` で取り直す
  (リリースタグは上流が正)
- **遅れ かつ 進みの両方がある(分岐)** … `git rev-list --count HEAD..origin/<branch>` と
  `origin/<branch>..HEAD` を見て判定する。**分岐したクローンは二度と fast-forward せず、
  以後すべての更新が届かない**。**ブランチ上に居るクローンで**外部構成(TOOL_ROOT ≠ WORK_DIR)なら受け手の資産は
  WORK_DIR 側にあるので `git fetch origin <branch>` のうえ `git reset --hard origin/<branch>`
  で上流へ寄せる(update.sh の 0.6 もこの条件。detached のクローンには適用しない)。clone 構成では勝手に捨てず、**中止して人に判断を仰ぐ**
- **進みだけ** … 保守者が手元にコミットを持つ通常の状態。取り込むものが無いだけで失敗ではない

**古いクローンのまま「更新できた」と報告しない** —— 旧コードをビルドし直しても表面上は成功に見える。

### 2. 再ビルド（TOOL_ROOT）

TOOL_ROOT で `swift build`。CLI 本体・拡張ランタイム・FTScenarioRunner ソースが更新される。

- 🧑 **macOS/Xcode のベータ世代が変わっていた場合**は、Xcode を同じベータへ揃えてから
  フルリビルドが必要（FoundationModels の ABI 不整合で全バイナリが dyld クラッシュする）。
  クラッシュや dyld エラーが出たらこれを疑い、ユーザーに確認する。

### 3. 受け手側の反映

- **構成を問わず** `fleetest project sync`（TestProjects/ ↔ Package.swift マーカー再整合）を update.sh が行う
  (外部パッケージ構成でも、受け手の Package.swift に書かれたシナリオのパスは pull だけでは直らない)。
  WORK_DIR に Package.swift が無い(MCP だけの導入)ときは `project sync skipped` と出して飛ばす(異常ではない)。
- **外部パッケージ構成**の依存の解決:
  - `.package(path:)`（既定）: pull 済みソースを SPM が直接見るため反映済み。シナリオは実行時に
    自動ビルドされる（明示するなら WORK_DIR で `swift build --product fleetest-scenarios-<名>`）。
  - `.package(url: branch: "main")`（git 依存）: WORK_DIR で `swift package update`(main を追従するので
    Package.swift の版を書き換える作業は無い)。**ただしこの依存は main に追従し、TOOL_ROOT(リリースタグ)とは
    版がずれうる**(リリース前の変更が入る)。**`.package(path:)` への切り替えを勧める**(TOOL_ROOT と常に同じ版になる)。

**版の一致が要る**: CLI と拡張と（git 依存なら）FTScenarioRunner の版を揃える。protocol 契約を跨ぐ
更新では拡張が起動時に `fleetest api version` で照合し不一致を警告する（`compatCheck.ts`）。

### 4. 環境検証（TOOL_ROOT）

```
fleetest doctor
```

（clone 構成は `swift run fleetest doctor`。）赤が出たら対処してから次へ。

### 5. VSCode 拡張の再インストール（TOOL_ROOT）

ビルドに使う Node.js は Homebrew の `node@26` に固定する(brew は PATH に無くても `/opt/homebrew/bin/brew` を使う)。
1回の呼び出しで実行する(シェル変数は呼び出しをまたいで残らない):

```
BREW="$(command -v brew || echo /opt/homebrew/bin/brew)" && "$BREW" install node@26 && cd -P <TOOL_ROOT>/vscode-fleetest && PATH="$("$BREW" --prefix node@26)/bin:$PATH" npm install && PATH="$("$BREW" --prefix node@26)/bin:$PATH" npm run install-local
```

（clone 構成なら `cd vscode-fleetest && ...`。）`install-local` はパッケージ→インストール→到達確認まで一括。
**exit code で成否判定**。

### 6. 🧑 人間チェックポイント（反映）

ユーザーに依頼する（代行不可）:

- VSCode で `Developer: Reload Window`（インストールだけでは旧版のまま動く）。外部構成では **WORK_DIR を
  開いている窓**で行う。`fleetest.binaryPath` が TOOL_ROOT の CLI
  （`../fleetest/.build/debug/fleetest` 等）を指しているか併せて確認。
- デバイスモニター等のパネルは**開き直す**（retainContextWhenHidden で古い HTML が残るため）。
- スキルのコピーが更新された場合（0.7 の出力に再起動案内が出る）は **エージェントの再起動**
  （再起動するまでスキルは旧版のまま読まれる）。
- **MCP（`ft_*` ツール）を使っている場合も Claude Code の再起動**。install.sh は `fleetest-mcp` を毎回
  ビルドするが、**既に動いている `fleetest-mcp` プロセスは更新前のバイナリのまま応答し続ける**。
  加えて `.mcp.json`(`"alwaysLoad": true` 等)の変更も再起動で初めて効く。再起動せずに動作確認すると、
  取り込んだはずの修正が効いていないように見える（`ft_*` の挙動だけが古い）。

### 7. 動作確認

最小の1本を通して回帰がないことを確認する。`ft_start_run`(project=`<ProjectName>`, profile=`<実行プロファイル名>`(既定 `ios-run`),
scenario=`["<クラス名>.<メソッド>"]`)で始め、`ft_run_status` で結果を引く(`fleetest run --profile` と同じ実行。
作業フォルダで `swift run fleetest run` を起こすので、更新後のソースでビルドされる)。
