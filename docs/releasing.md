# リリース手順(git タグ発行)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 手順 | リリースタグの発行(`Scripts/release.sh`) | リリースタグを打つとき | 利用者の更新手順(→ [user-docs/update_ja.md](user-docs/update_ja.md)) |

**受け手の配布口は「最新リリース」**。リリース = `X.Y.Z`(`v` 無しの semver)の git タグ、最新 = semver 最大。
`main` は開発線で、受け手には直接届かない(壊れた途中状態を受け手が引かないため)。

- 導入はプロンプト(「隣に clone して `../fleetest/.claude/skills/fleetest-setup/SKILL.md` に
  従ってセットアップして」)。clone 直後は `main` だが、SKILL.md ステップ0 の最初に
  `install.sh --align-release-only` を実行し、クローンを最新リリースへ移してから**手順書を読み直す**
  (手順書・スクリプト・ビルドを同じリリースに揃える。`main` の手順書のまま進むと、リリースの
  スクリプトが知らない引数を渡して落ち得る)。
- 外部構成(作業フォルダとクローンが別)のクローンは、最新リリースタグに detached で置かれ、
  `.git/config` の `fleetest.channel=release` で「リリース追従」と記録される(追跡ファイルではないので
  クローンを汚さない)。`install.sh` / `update.sh` は毎回このクローンを最新リリースへ移す
  (ローカルの方が新しいタグなら下げない)。`update.sh` は版が変わったら間のリリースノートを
  「What's new」として表示する。
- 更新の通知は `Scripts/update-check.sh`(読み取りのみ)。`channel=release|branch|pinned` を出し、
  release では `local_version` / `latest_version` を比べて新しいリリースがあれば `update-available`。
  `--notes` でリリースノートを表示する(クローンを触らない)。VSCode 拡張は1日1回これを呼び、
  「変更内容」ボタンでリリースノートを OUTPUT に出す。
- clone 構成(保守者がクローンの中で作業)は `channel=branch`(ブランチ追従のまま)。受け手が手で別のタグを
  checkout したクローン(`fleetest.channel` 未設定の detached)は `pinned` で、動かさない。
- リモートランナー(`fleetest remote setup` / `Scripts/align.sh`)は手元のコミットへ揃える(リリース追従の対象外)。`remote setup` は手元の install.sh を送るので `--track-branch` を渡してリリースタグへ移さない(移すと「手元のスクリプト + リリースのバイナリ」になり新しい引数が通じない。`RemoteSetupPlan.installArgs`)。

配布そのものは git clone + `swift build` / `npm run install-local`(docs/user-docs/quick-start_ja.md)。
プラグインと `install-skill.sh` は廃止済み(理由は MN-2.3)。既定フローは
`fleetest init --fleetest-path`(隣の clone)なので、SPM の `from:` を使う版指定は通らない。

## 版は3つ(独立)

| 版 | 置き場所 | いつ上げる | 参照する側 |
|---|---|---|---|
| **git タグ**(例 `0.1.0`) | `git tag` | 受け手へ届けたい変更をまとめてリリースするたび | 受け手の配布口(最新 = semver 最大)。注釈 = リリースノート。`update-check.sh` / `install.sh` / `update.sh` が参照 |
| **拡張の version** | `vscode-fleetest/package.json` | 拡張の挙動を変えたとき | VSIX(別途 publish。Marketplace 等) |
| **プロトコル版** | `Sources/FTCore/ProtocolVersion.swift` | 拡張↔CLI の JSON/NDJSON 契約を**後方非互換に**変えたとき +1。欄を足すときも、古い形を読み替えず必須にして +1(互換の読み替えは置かない) | 起動時の版照合(compatCheck.ts) |

これらは**別系統**。git タグを切っても拡張の version は変わらない(逆も同様)。プロトコル版は
契約を壊す変更・必須欄の追加のときだけ動かす(CLAUDE.md「版と契約の同期」参照)。

タグは **`v` プレフィックス無しの semver**(`0.1.0`)。

## 手順

**検証は安い順に回す: 単体テストの全体 → 回帰(`Scripts/regress.py`)→ `release.sh`**。単体テストの赤を回帰の後に
見つけると、直した後に回帰(約 25〜40 分)を回し直すことになる。`release.sh` の中の単体テストは、タグを打つコミットが
通ることの最後の関門として残す(前の2つと同じコミットなら結果は同じ・約3分の重複)。

```bash
# 0. 単体テストの全体(FT_FULL_TEST=1 Scripts/unit-tests.py)→ 回帰(FT_FULL_TEST=1 Scripts/regress.py。リモートは先に Scripts/align.sh)
# 1. リリースしたい変更をすべてコミット済みにする(作業ツリーをクリーンに)
# 2. リリースノートを書く(Markdown。受け手が読む —— 何が変わったかを平易に)。本文は英語 → 日本語の順に同じ内容を並べる
#    (英語の節の後に `---` を挟んで日本語の節。見出しも英語側は英語)。題名は release.sh が付ける `fleetest <版>`(英語)
# 3. ヘルパーでビルド+テスト→タグ作成(push はしない)
Scripts/release.sh 0.1.0 --notes-file /path/to/notes.md

# 4. 問題なければ push(= 公開。受け手の次の更新から届く)して GitHub Release を作る
git push origin 0.1.0
gh release create 0.1.0 --verify-tag --title "fleetest 0.1.0" --notes-file /path/to/notes.md
#   または最初から: Scripts/release.sh 0.1.0 --notes-file /path/to/notes.md --push
```

`Scripts/release.sh` がやること: semver 検証 → **既存の最新より大きい版かの確認(小さい・同じ版は断る)** →
作業ツリーがクリーンか確認 → タグ重複チェック → `Scripts/source-scan-tests.py`(ソース・docs を読むテストだけ。約1分。赤なら表を今のソースに合わせて通さず、ソースが共有の経路を外れていないかを見る)→ `swift build` + `Scripts/unit-tests.py`(単体テストの全体。合否は exit code) →
注釈付きタグ作成(**注釈 = `fleetest <版>` の題名行 + 空行 + `--notes-file` の本文**。題名は release.sh が付けるので notes に書かない)→(`--push` 時のみ)push → GitHub Release の作成(題名 `fleetest <版>`・本文は `--notes-file`。`--verify-tag` で上流のタグを要求する)。
**GitHub Release は見え方と通知(Watch の Releases only)のためだけ** —— 受け手の導入・更新・拡張の更新通知はタグ(`ls-remote --tags`)しか見ない。
**例外は利用者向けドキュメントの公開**: GitHub Release の作成(published)で `.github/workflows/user-docs-pages.yml` が
そのタグの docs/user-docs を HTML にして GitHub Pages(https://wave1008.github.io/fleetest/)へ出す。リリースを伴わずに
docs だけ出し直すときは Actions から手動実行(ref 空 = 最新リリースのタグ)。変換は `Scripts/md2html`
(Shirates の md2html の Node 移植。切れたリンク・存在しない見出しへのリンクがあれば公開しない)、サイトの見た目と設定は
`Scripts/user-docs-site/`(手元での確認の手順もそこの README.md)。

## 発行後の確認

```bash
git clone https://github.com/wave1008/fleetest.git /tmp/fleetest-check
cd /tmp/fleetest-check && git checkout <version> && swift build && .build/debug/fleetest --help | head -3
git tag -l --format='%(contents)' <version>   # 注釈がリリースノートとして読めること
# (update-check.sh --notes はリリース追従のクローン = fleetest.channel=release でしか注釈を出さない)
```

受け手の利用フローは docs/user-docs/quick-start_ja.md を参照。

## 保守者だけが使う口(`FLEETEST_REF`)

`FLEETEST_REF=<tag/branch/sha>` は**未マージのブランチを受け手経路で検証する・特定版へ退避する保守者の口**で、
受け手向けの手段ではない(README・user-docs には出さない)。指定すると `fleetest.channel` は外れる(タグ・SHA を渡したクローンは以後 pinned として留まる。ブランチは外部構成では次の `FLEETEST_REF` 無しの実行で最新リリースへ戻るので、検証中は毎回渡す)。ブランチの手順書を検証するには、
**そのブランチを clone してその SKILL.md を読ませ**、install.sh にも同じ ref を渡す。
揃えないと **手順書はブランチ・clone は最新リリース** になり、「直したはずの挙動を確認できない」。

```bash
git clone --branch feat/my-branch https://github.com/wave1008/fleetest.git ../fleetest
FLEETEST_REF=feat/my-branch bash ../fleetest/Scripts/install.sh --work-dir <作業フォルダ>
```

## 壊れたリリースを出したとき

**正道は修正版のパッチリリースを打つこと**(例 `0.1.1`)。最新 = semver 最大なので、受け手は次の更新で
修正版へ移る。タグを消して打ち直さない(すでに取り込んだ受け手のクローンは、ローカルの方が新しいタグなので
下げられず、修正が届かない)。受け手を個別に逃がす必要があるときだけ、保守者が `FLEETEST_REF=<sha>` を渡す。

**公開済みのタグを別のコミットへ付け直さない**(履歴の書き換えを含む)。0.14.1 以前の install.sh はタグ取得に
`--force` を持たず、付け直されたタグで fetch が would clobber で拒否され、それを「オフライン」と扱って古い版に
留まる(2026-11-09 に受け手から報告。0.15.0 で `--force` を入れたが、更新は**手元の古い** install.sh が走るので
古い受け手には届かない)。2026-11-09 に付け直した 0.1.0〜0.14.1 を上流から消した(上流に無いタグは食い違わないので、
古い install.sh の `fetch --tags` も通り最新へ移れる)。上流に残るのは 0.15.0 以降。**手元に残る旧タグを `git push --tags` で
戻さない**(release.sh は1本ずつ push する)。

## リポジトリの引っ越し(owner / repo 名を変える)

座標(`<owner>/<repo>`)は **clone 前・ビルド前に走るシェル**と、**受け手が読む docs** に
散っていて、唯一の定義元を持てない(シェルは Swift を呼べず、docs の URL は読者が読むので
リテラルである必要がある)。そこで「1箇所に集める」のではなく
**唯一の可変点 + 機械での一致強制**にしてある。

1. `Scripts/install.sh` の `REPO_URL` 既定値(`https://github.com/<owner>/<repo>.git`)を新しい座標へ
   書き換える(可変点はここ)
2. 全域を置換する(`git grep -l '<旧座標>' | xargs sed -i '' 's|<旧座標>|<新座標>|g'`)。
   **URL 形と裸の形の両方**がある
3. `vscode-fleetest/test/repoSlug.test.mjs` の `LEGACY_SLUGS` へ**旧座標を足す**
4. `cd vscode-fleetest && npm test` —— 取り残しがあれば `file:line` で全部出る
   (旧座標・URL 形・裸の形を見る)
5. **既存の受け手には周知が要る**。クローンの `origin` は旧 URL のままなので、リダイレクトが
   切れた時点で黙って更新されなくなる。引っ越し直後に旧 URL からの `git pull` を実測する。

## まだ手動なもの(未整備)

- **拡張の Marketplace / Open VSX 公開**: publisher アカウントと PAT が要る(`vsce publish` / `ovsx publish`)。
  リポジトリ側のメタデータ(`repository` フィールド等)は整備済み。
- **リリース CI**: 上記を GitHub Actions 等で自動化していない(タグ push を起点にする想定)。
