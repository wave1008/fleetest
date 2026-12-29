# Claude Code 以外の AIアシスタント

[in English](other_agents.md)

fleetest の中核は**エージェント固有ではありません**。Claude Code では
[スキル](./claude_code_skills_ja.md)を `/fleetest-setup` などの名前で呼び出せます。それ以外のエージェント
(Codex・Cline・Cursor・Copilot など)でも、次の3つを用意すれば同じ runbook を使えます(動作確認は Codex で行っています)。

| 必要なもの | 用意の仕方 | エージェント依存 |
|---|---|---|
| 導入作業(clone・ビルド・テストパッケージの用意・VSCode 拡張) | 下の手順で clone し、インストーラを実行 | 無し |
| `ft_*`(画面の探索・操作・シナリオ実行) | `fleetest-mcp` を MCP サーバーとして登録 | 設定ファイルの書式だけ |
| 手順書(runbook) | クローンの `SKILL.md`(特定のツールに依存しない markdown)を読ませる | ファイルの場所だけ |

Claude Code 以外で使えないのは、**スキルの自動発見**(`/fleetest-setup` のように名前で呼び出せる仕組み)だけです。
手順書は、「このファイルを読んで進めて」と指示すれば同じように使えます。インストーラはテスト用フォルダの
`AGENTS.md` に入口(手順書と[エージェント向けの手引き](agent_guide_ja.md)の場所)を書きます。
`AGENTS.md` を読むエージェントなら、セッションの開始時にこの入口を自動的に読みます。

## 1. インストール

テスト専用の新規フォルダを VSCode で開き、エージェントを起動して次のように指示します:

```text
https://github.com/wave1008/fleetest をこのフォルダの隣に clone して
../fleetest/.claude/skills/fleetest-setup/SKILL.md の手順でセットアップして。
```

エージェントを使わずに自分で進めたいときは、ツールを clone してからインストーラを実行します。行われる作業は同じで、何度実行しても結果は変わりません(冪等):

```bash
mkdir -p ~/my-app-tests && cd ~/my-app-tests
git clone https://github.com/wave1008/fleetest.git ../fleetest
bash ../fleetest/Scripts/install.sh
```

インストーラは Claude Code 向けのファイル(`.mcp.json`・`.claude/settings.json`・スキルのコピー)も
作成します。`.mcp.json` は `--skip-mcp` を、入口(`AGENTS.md` と、それを読み込むだけの
`CLAUDE.md`)は `--skip-entry-point` を付けると作成されません。`.claude/settings.json`(Bash 承認の
許可リストと、本体のクローンを読み取り専用にする規則)の作成は、現状では止められません。他のエージェントはこのファイルを無視するので、残っていても害はありません。
他のエージェントの MCP 登録は、次の「2. MCP サーバーを登録する」で行います
(インストーラはエージェントのグローバル設定には書き込みません)。

手順の全体像と前提は[クイックスタート](../../quick-start_ja.md)、更新は[更新](../../update_ja.md)、
アンインストールは[アンインストール](../../uninstall_ja.md)を参照してください。

## 2. MCP サーバーを登録する

セットアップの途中で、AIアシスタントが MCP を登録するかどうかを質問します。「はい」と答えると、AIアシスタントが自分の CLI で
登録します。「いいえ」と答えた場合も、後から「**MCP を登録して**」と指示すれば同じように登録できます。
Codex なら次のコマンドで登録します(同じ名前で登録し直すと上書きされ、他のサーバーの設定は残ります)。
登録したら AIアシスタントを再起動し、テスト用フォルダで新しいセッションを開いてください。

```bash
codex mcp add fleetest --env FT_TOOL_ROOT=<ABS_TOOL_ROOT> -- bash -c 'exec "<ABS_TOOL_ROOT>/Scripts/mcp-server.sh"'
```

自分で設定ファイルに書く場合は、次のように書きます。

`fleetest-mcp` は標準の stdio MCP サーバーなので、**MCP に対応したクライアントならどれでも**
使えます。設定の書き方は各クライアントに従い、起動コマンドとして次を渡します
(`<ABS_TOOL_ROOT>` は `fleetest` クローンの絶対パスです。2箇所とも同じ値を書きます):

```json
"fleetest": {
  "command": "bash",
  "args": ["-c", "exec \"<ABS_TOOL_ROOT>/Scripts/mcp-server.sh\""],
  "env": { "FT_TOOL_ROOT": "<ABS_TOOL_ROOT>" }
}
```

TOML で設定するクライアント(Codex の `~/.codex/config.toml` など)では、同じ内容を次のように書きます:

```toml
[mcp_servers.fleetest]
command = "bash"
args = ["-c", "exec \"<ABS_TOOL_ROOT>/Scripts/mcp-server.sh\""]

[mcp_servers.fleetest.env]
FT_TOOL_ROOT = "<ABS_TOOL_ROOT>"
```

Codex は MCP のツールを呼ぶたびに承認を求めます。画面の探索では承認が数十回になり、非対話の
`codex exec` ではすべて拒否されます。おすすめは、**本番の実行 `ft_start_run` と、サービスを起動する `ft_services` だけ承認を求め、
残りは承認なしで許可する**設定です:

```toml
[mcp_servers.fleetest]
default_tools_approval_mode = "approve"

[mcp_servers.fleetest.tools.ft_start_run]
approval_mode = "prompt"

[mcp_servers.fleetest.tools.ft_services]
approval_mode = "prompt"
```

この設定では、画面の探索やシナリオ作成中の確認は承認待ちで止まらず、テストの実行やサービスの起動を指示したときにだけ承認を求められます。
`ft_start_run` に承認を求めるのは、実行プロファイルの setup / teardown スクリプトを実行し、`runner` の指定で別のマシンへ送ることも
できるためです。承認を求める範囲の選び方は [MCP サーバー](./mcp_server_ja.md#サンドボックスと承認)にあります。
非対話の `codex exec` では `prompt` のツールは拒否されるので、`codex exec` で実行まで任せるときは
この2つの設定(`[mcp_servers.fleetest.tools.ft_start_run]` と `[mcp_servers.fleetest.tools.ft_services]`)を削除します。

> **そのまま追記しないでください。** TOML では同じテーブルを重複して書けないので、
> `[mcp_servers.fleetest]` が2つになると**設定ファイル全体が無効**になります。既にある場合は、
> 追記せずに既存のテーブルの値を書き換えてください。

引数とツールの一覧は [MCP サーバー](./mcp_server_ja.md)にあります。

## 3. 手順書(SKILL.md)を渡す

手順書の元になるファイルはクローンの中の `<TOOL_ROOT>/.claude/skills/<name>/SKILL.md` です。特定の
エージェントの機能に依存しないように書いてあるので、そのまま読ませれば手順どおりに進められます。

| 手順書 | 内容 |
|---|---|
| `fleetest-setup` | 初回導入(clone → build → テストパッケージの用意 → 検証。プロジェクトもプロファイルも作らない) |
| `fleetest-update` | 修正版の取り込み |
| `fleetest-profiles` | アプリ/実行プロファイルの一括作成 |
| `fleetest-scenario` | テストシナリオ(.swift)の作成 |
| `fleetest-operate` | アプリを操作する前の確認(依頼文が指定している手順を1回の `ft_batch` で実行する) |
| `fleetest-mcp` | MCP サーバーだけの登録 |
| `fleetest-remote-setup` | 別の Mac をランナー機にする |

インストーラは手順書を作業フォルダの `.claude/skills/` へコピーします(Claude Code では
`/fleetest-scenario` のように名前で呼び出せます)。他のエージェントには、作業フォルダの `AGENTS.md` の入口
からたどって同じ `SKILL.md` を読ませてください。コピーは `git pull` では更新されないので、更新には
`Scripts/update.sh` を使います。update.sh が install.sh を呼び、元のファイルからコピーし直して
`✅ [ok] skills: <n> placed, <n> refreshed, <n> removed (in <dir>)` と表示します(変化が無ければ `skills: already up to date` と表示します)。コピーした後は**エージェントを再起動**してください。
インストーラは、コピーしたスキルを記録するファイル `.fleetest-copied` を `.claude/skills/` に残します。作業フォルダに無いスキルは、この記録に関わらずコピーします。
この記録は、既にある同名のスキルを更新・削除してよいかを判断するためだけに使います。記録に無い同名のスキルは、あなたが作ったものとみなして変更しません。

## Codex を使う場合(サンドボックス)

Codex はシェルコマンドをサンドボックスの中で実行します。**MCP サーバーはサンドボックスの外で動く**ので、
作業は、影響を受けないものと受けるものの2つに分かれます。

**影響なし(設定不要)** — `ft_*` ツール経由の作業は、すべてそのまま行えます。画面の探索、シナリオの作成と実行、
Simulator や実機の操作が該当します。結果の履歴や録画を残す本番の実行も、`ft_start_run` で行えます
(シェルの `fleetest run` は下の理由で失敗するので、エージェントには `ft_start_run` を使わせます)。
プロジェクトのコードがサンドボックスの外で動くことについての注意は、[MCP サーバー](mcp_server_ja.md#サンドボックスと承認)にあります。`--sandbox read-only` でもファイルシステムと loopback に
アクセスできます。

**サンドボックスの中では失敗する** — 導入・更新の手順です。シェル経由で実行されるためです:

| コマンド | 何が起きるか | 理由 |
|---|---|---|
| `swift build` / `swift package` | `sandbox-exec: sandbox_apply: Operation not permitted` | SwiftPM が自前の `sandbox-exec` を入れ子で使い、外側のサンドボックスがそれを拒否する |
| `xcrun simctl` | `CoreSimulatorService connection became invalid` | CoreSimulatorService への mach 接続が遮断される |
| `adb` | 実行できる | TCP 5037 を使うので `network_access = true` で足りる |

**上の2つの失敗は、`network_access` や `writable_roots` を設定しても解消しません。** 権限の問題ではなく、
1つはサンドボックスの入れ子、もう1つは mach サービスへの接続が原因だからです。Codex はこれらが失敗すると
「サンドボックスの外で実行してよいか」を確認するので、許可すれば導入・更新はそのまま進みます
(VSCode の Codex で確認しています。Codex の起動方法を変える必要はありません)。

**fleetest 本体のクローンは、既定のサンドボックスで読み取り専用に保たれます。** `workspace-write` では
作業フォルダの外へ書けないので、隣の `fleetest` への書き込みは、編集ツール(apply_patch)からでも
シェル(`sed -i`・リダイレクト・python)からでも拒否されます。操作が拒否されると、Codex は
「サンドボックスの外で実行してよいか」を確認します。**許可するのは導入・更新の手順(install.sh・update.sh・
`swift build`)だけにしてください。** それ以外でクローンを書き換えようとしていたら、許可しないでください。
同じ理由で、クローンを `writable_roots` に追加したり、`danger-full-access` で起動したりしないでください。
インストーラが作業フォルダの `AGENTS.md` に書く入口にも「クローンは読み取り専用として扱う」とあります。
Codex はこれに従い、クローンに誤りを見つけても自分では直さずに報告します。

## その他の AIアシスタントを使う場合(Cline・Cursor・Copilot など)

fleetest は、これらの AIアシスタントの設定ファイルを書きません。本体のクローンが書き換えられないようにする手段は、入口の `AGENTS.md` の
行動ルール(`AGENTS.md` を読むアシスタントにだけ有効です)と、各アシスタントの承認の設定です
(fleetest ではこれらのアシスタントでの挙動を確認していません)。

- 作業フォルダの外へのファイルの書き込みと、そこでのコマンドの実行を、自動で承認しない設定にしてください
- クローンへの書き込みを求められたら、導入・更新の手順(install.sh・update.sh・`swift build`)以外は拒否してください
- `AGENTS.md` を読まないアシスタントでは、入口ブロック(`<!-- fleetest:begin -->` から `<!-- fleetest:end -->` まで)の
  内容を、そのアシスタントのルールファイルにコピーしてください

### Link
- [index](../../index_ja.md)
