# Claude Code のスキル

[in English](claude_code_skills.md)

fleetest は、導入・プロファイル設定・シナリオ作成を自動化する Claude Code
スキルを備えています。どのスキルも、人が手動で実行するときと同じスクリプト・CLI コマンドを内部で呼び出します。
途中には検証ゲートがあり、人の判断や承認が本当に必要な箇所にだけ、人間チェックポイントを設けています。

他のエージェントでも同じ runbook を使えます(動作確認は Codex で行っています)。MCP サーバーの登録と
手順書の渡し方は[Claude Code 以外の AIアシスタント](./other_agents_ja.md)を参照してください。

## スキルの導入

スキルはインストーラ(`install.sh`)が作業フォルダの `.claude/skills/` へコピーします。導入は
[クイックスタート](../../quick-start_ja.md)の手順(AIアシスタントへ指示する)で行います。fleetest を更新するたびに
コピーも更新されるので、更新したあとは Claude Code を再起動してください。`fleetest-setup` だけはコピーされません。導入の前に使うスキルなので、クローンの中の SKILL.md を AIアシスタントに読ませて使います。
呼び出しは `/fleetest-scenario` のように名前だけで行います。

配布されるのは最新のリリースです(版を固定する手段は用意していません)。更新の取り込みは
[更新](../../update_ja.md)の手順か `/fleetest-update` で行います。

## スキル一覧

| スキル | コマンド | 役割 |
|---|---|---|
| `fleetest-setup` | `/fleetest-setup` | 初回導入の一式(未クローンなら clone・ビルド・環境検証・VSCode 拡張のインストール)。テストプロジェクトとプロファイルは作らない(`fleetest-profiles` で作る) |
| `fleetest-update` | `/fleetest-update` | 新しいリリースの取り込み(最新リリースへ切り替え → `TestProjects/`/`Package.swift` の再整合 → 再ビルド → VSCode 拡張の再インストール → 反映) |
| `fleetest-profiles` | `/fleetest-profiles` | アプリ/実行プロファイルを1回のフローでまとめて作成(iOS/Android のどちらかと、アプリの表示名/アプリID を質問し、デバイスは既存のものから選ぶか新規に作成する) |
| `fleetest-scenario` | `/fleetest-scenario` | セットアップ済みプロジェクトに Swift DSL のシナリオ(`.swift`)を1本作成(ライブ探索からコンパイル検証まで) |
| `fleetest-operate` | `/fleetest-operate` | `ft_*` でアプリを操作する前に、依頼文が指定している手順を書き出し、起動から1回の `ft_batch` でまとめて実行(手順を指定した依頼では Claude Code が自動で使う) |
| `fleetest-mcp` | `/fleetest-mcp` | MCP サーバー(`fleetest-mcp`)だけを AIアシスタントに登録(Claude Code は `.mcp.json`、Codex などはその設定ファイル。VSCode 拡張・プロジェクト作成・プロファイル設定は行わない) |
| `fleetest-remote-setup` | `/fleetest-remote-setup` | 別の Mac をランナー機として用意し、手元から SSH 経由でシナリオをディスパッチできるように設定 |

`fleetest-setup` が初回導入の入口で、他のスキルはこれ(または同等の手動セットアップ)が
済んでいることを前提にしています。

## `fleetest-scenario` の流れ

`/fleetest-scenario` は次の順で進みます。

1. **対象アプリ(アプリプロファイル)を確認** — 人間チェックポイント。
2. **デバイスを用意してライブ探索**し、動いているアプリから実セレクタを採取する。
3. **シナリオ(`.swift`)を書く**。
4. **コンパイル検証ゲート。**
5. **dry-run ゲート** — デバイス不要・数秒。
6. **デバイスで実行し、意図通りか確認** — 人間チェックポイント。

シナリオを書いてすぐにデバイスで実行すると、誤りに気付くまでにデバイス実行1回分の待ち時間がかかります。
先にコンパイルと dry-run のゲートを通すことで、ほとんどの誤りを数秒で見つけられます。

## 更新

[更新](../../update_ja.md)の手順(モニターの「更新する」ボタン・
`/fleetest-update`・`bash <TOOL_ROOT>/Scripts/update.sh`)で、スキルのコピーも更新されます。
反映には Claude Code の再起動が必要です。

### Link
- [index](../../index_ja.md)
