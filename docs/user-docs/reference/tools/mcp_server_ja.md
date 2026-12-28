# MCP サーバー

[in English](mcp_server.md)

`fleetest-mcp` はデバイス操作・シナリオ実行・シナリオ作成を `ft_*` ツールとして公開する stdio
[MCP](https://modelcontextprotocol.io) サーバーです。CLI・VSCode 拡張と同じ機能を、人間の代わりに
エージェントから呼び出せるようにしたものです。

## セットアップ

`fleetest` サーバーは導入時(`install.sh` / `/fleetest-setup`)に登録されます。Claude Code は
作業フォルダの `.mcp.json` に**クローンの絶対パス**で書かれるので、どこでエージェントを開いても
同じサーバーが起動します(初回呼び出し時にビルドが走ります)。VSCode 拡張やプロジェクト作成を
伴わず、別のプロジェクトに MCP サーバーだけを追加したい場合は
[Claude Code スキル](./claude_code_skills_ja.md)(`/fleetest-mcp`)を参照してください。

**それ以外のエージェント(Codex・Cline など)でも使えます。** `fleetest-mcp` は標準の stdio
MCP サーバーなので、MCP に対応したクライアントならどれでも登録できます。設定の書き方は各
クライアントに従い、起動コマンドとして次を渡してください(`<ABS_TOOL_ROOT>` は clone の
絶対パス。TOML での書き方と手順書の渡し方は[Claude Code 以外の AIアシスタント](./other_agents_ja.md)):

```json
"fleetest": {
  "command": "bash",
  "args": ["-c", "exec \"<ABS_TOOL_ROOT>/Scripts/mcp-server.sh\""],
  "env": { "FT_TOOL_ROOT": "<ABS_TOOL_ROOT>" }
}
```

`bash -c` で足ります —— `mcp-server.sh` 自身が先頭で `/opt/homebrew/bin:/usr/local/bin` を PATH に足すので、
最小の PATH でサーバーを起動するクライアントでも Swift/Xcode を引けます。`-l`(ログインシェル)にはしないでください:
`~/.bash_profile` の `echo` が stdout に混ざり JSON-RPC のハンドシェイクを壊します。`FT_TOOL_ROOT` はブリッジ資産の位置で、
cwd(あなたのパッケージ)とは別物です。

Claude Code では、セットアップがこの欄に `"alwaysLoad": true` も書きます。これで `ft_*` のツールは、使うときに探して読み込むのではなく、セッションの開始時に全部読み込まれます(探す往復が無くなり、`ft_batch` もすぐ使えます)。ほかのクライアントでは、このキーは必要ありません。

## 共通引数

デバイス系の全ツールは同じ宛先指定引数を受け取ります。

| 引数 | 意味 |
|---|---|
| `platform` | `ios`(既定)または `android` |
| `project` | テストプロジェクト名 |
| `profile` | 実行プロファイル名(`profiles/runs/<name>`)。`ft_run_scenario` と同じデバイスを動かす(iOS のモードは [iOS のモード選択](#ios-のモード選択))。`udid` / `serial` / `port` とは併用できない |
| `udid` | iOS デバイスの UDID(Simulator・実機とも。`ft_list_devices` で取得) |
| `serial` | Android デバイスのシリアル番号 |
| `port` | iOS ブリッジのポート(通常は省略して `udid` を渡す。どちらも無く、まだデバイスを指していないセッションでは起動中のブリッジを使う) |
| `allowVersionSkew` | ブリッジのプロトコル版がツールと合わなくても操作する(既定 off = 拒否)。通したい呼び出しのたびに渡す —— 付けない後続の呼び出しはブリッジと照合し直され、食い違いが残る限り拒否される。押し通した応答には毎回警告が付く。Android ではデバイスに入っている新しいほうのブリッジをそのまま使える(インストールも削除もしない) |

一度いずれかの呼び出しでデバイスを明示(`udid` / `port` / `serial`、または `profile`)すると、以降これらを省略した呼び出しにも
記憶が使われます。別のデバイスを一度でも明示すると(`profile` で別のデバイスを指した場合も)、以降は再び明示が必要になります。

宛先が違うデバイスへの操作や読み取り(`ft_tap`・`ft_snapshot`・`ft_batch` など)は、同時に進みます。同じデバイスへの呼び出しは、届いた順に1つずつ処理します。
そのデバイスへの最初の呼び出し、宛先を省略した呼び出し、`ホスト:ポート` の形の `serial` で指定した Android への呼び出しと、`ft_run_status`・`ft_run_scenario`・`ft_install`・`ft_clear_app_data` などは、ほかの呼び出しが終わってから単独で処理します。
MCP サーバーの環境変数に `FT_MCP_CONCURRENT_DEVICES=0` を設定すると、すべての呼び出しを1つずつ処理します。

## ツール一覧

| ツール | 内容 |
|---|---|
| `ft_status` | 接続確認 — 宛先デバイスと、session のアプリが今も前面かを返す。Android で `serial` を省略して複数台つながっているときは、失敗せず全台を一覧で返す |
| `ft_doctor` | FM(Foundation Models)・Vision・OCR の可用性。**`fmAndVision: true` を渡したときだけ確認する**(MCP は既定でこれらを使わないので、渡さなければ触らない)。FM が使えないときは無効になる機能(`screenLooksLike`・テキストの可視性検証)を返す。自己修復は FM を使わないため影響を受けない |
| `ft_launch` / `ft_terminate` | アプリの起動・終了 |
| `ft_install` | パッケージファイルからアプリをインストール(iOS: `.app` / Android: `.apk` または分割バンドルの `.apks`) |
| `ft_snapshot` | 画面要素一覧のスナップショット(圧縮された set-of-mark 形式)。`waitFor` でセレクタが出るまで待つ。対象アプリが前面に居なければ先頭で警告する。スクロールコンテナの外に取り残された要素(ghost)は `⚠️scroll-leftover` で名前を挙げる(その座標には別のものが描かれていることがある)。スクロールコンテナの行には `scroll` が付く(`scrollFrame:` に指定できる領域)が、印が無い = スクロールしない、ではない(Compose / Flutter の in-app は自前描画で申告できない)。同じ id の大群(地図の POI など、非操作の要素が20件以上)は1行にまとめられる(`expandBulk: true` で展開。まとめられた要素も selector でも ref でも指定できる)。上限で要素が落ちたときは先頭で件数を言う(落ちた要素は `waitFor` でも `ft_scroll_to` でも見つからず、スクロールでは戻らない。`maxElements` で上限を上げて撮り直す)。`interactiveOnly: true` でレイアウト専用の行を隠せる(ref・frame は変わらず、隠れた行も selector でも ref でも指定できる)。同じラベルや id が複数に当たるときは、代わりに書けるセレクタを一致ごとに示す(順番でしか指定できない項目には、同じ行の文字を起点にした相対形を示す)。`ft_*` が返したツリー(これ・操作の `snapshotAfter`・`ft_scroll_to`・`ft_batch` 等)の `#id` は `<プロジェクト>/.fleetest/selector-inventory.json` に貯まり、`ft_dry_run` の綴り誤りの照合に使われる |
| `ft_tap` / `ft_type` / `ft_swipe` / `ft_long_press` | 画面操作 — タップ・入力(`pressEnter: true` で入力後 Enter/IME まで実行する。`ft_type` は既定で欄の内容を置き換える(読み返し付き。`ft_clear_input` + `ft_type` の2手より安い。追記するときは `replace: false`))・スワイプ・長押し。`selector`(シナリオの行と同じ構文・同じ解決を、撮り直したツリーで行う)を優先する。取るのは `ft_tap` / `ft_type` / `ft_long_press` / `ft_double_tap` / `ft_clear_input` / `ft_set_picker_value` / `ft_set_slider_value` で、`ft_swipe` は取らない(コンテナは `scrollFrame`)。再描画で ref が古くなっても外れず、その手がそのままシナリオの行になる。`ref`・座標とは併用できず、一致が無ければ呼び出しは失敗して何も実行されず(アプリの手前にアラートがあればそのアラートの名前を挙げる)、複数一致ならシナリオの行が選ぶ1つを実行する(応答がそう言う。iOS ではモードによってツリーが違うので、xcuitest モードで数えたスコープ無しの `[n]` や複数一致の先頭は、既定の inapp-boost モードで回すシナリオでは別の要素になりうる)。ref は実行する直前に撮り直して照合する(動いていれば今の位置へ送り直し、消えていれば実行せずに理由を返す。スクロール残像は警告つきで実行する)。ref を実行する操作は「その操作を再現するセレクタ」を返す(`tap [40] done (selector: #btn_add)`。ref はセッション限りの番号でシナリオには書けないため。安定したセレクタが無ければ「無い」と言う)。操作系のツールは `snapshotAfter: true` で操作後の要素一覧まで一緒に返す(`waitFor` を併せて渡せば、目的のセレクタが出るまで待つ。その場で書き換わる画面は `waitForChange: true`)。`ft_tap` は `linkText` で段落の中のリンクを押す(シナリオの `tap(selector, linkText:)` と同じ。ツリーで要素になっていない文字は OCR で探すので、`fmAndVision: true` のときだけ)。長押しの秒数は `holdSeconds` |
| `ft_scroll_to` | セレクタが出るまでスクロールして、撮り直した要素一覧を返す。`scrollFrame:` には `scroll` 印のコンテナのセレクタのほか、**任意の要素の ref**(その frame を帯として使う。Compose のチップ列・カルーセル向け)も渡せる |
| `ft_batch` | 複数の操作/スクロール手を1回の呼び出しにまとめ、1回の承認で実行する。手ごとの行には所要時間が付き、iOS の XCUITest ブリッジでは、タップの前に画面が止まるのを待った時間と、対象が動いて届かなかったため画面を読み直して送り直したことも書かれる |
| `ft_rotate` | デバイスを回転し、新しい向きの要素一覧を返す。回転前の ref は位置ではなく要素の同一性で照合し直すので、返った一覧の新しい ref を使う。シナリオの `rotateTo()` と違い終了時に向きを戻さないので、次の作業へ渡す前に自分で戻す |
| `ft_fold` | 折りたたみ端末を畳む/開く(状態 "fold" / "unfold"、またはヒンジ角) |
| `ft_navigate` | 戻る / ホーム / タスク切替 |
| `ft_hide_keyboard` | ソフトキーボードを閉じる(Android は戻る操作。iOS はキーボードの上の空いた所をタップする。それで閉じず、フォーカスのある欄も無ければ、ホーム画面へ出てアプリを前面へ戻す。フォーカスのある欄があれば失敗にする。Return は送らない) |
| `ft_open_url` | アプリを再起動せずディープリンクを配送する(`ft_launch` は逆に必ず再起動する)。配送は非同期なので、`snapshotAfter: true` は画面が変わるのを待ってから読む(目的地固有の物を待つなら `waitFor`、待たずに読むなら `waitForChange: false`) |
| `ft_clear_input` | 入力欄を空にする。欄は `selector` か `ref` で指せる(既定はフォーカス中のもの)(`ft_type` は既定で置き換えるので、何も入力せずに空にしたいときに使う) |
| `ft_clear_app_data` | アプリのデータと権限をリセットする(iOS 実機は `ft_install` のパスか `packagePath:` で uninstall + install に振り替える)。Apple のアプリ(`com.apple.*`)は iOS Simulator でだけ消せる(データコンテナとそのアプリグループのコンテナ。消せたものと消せなかったものは応答に並ぶ。連絡先のように端末全体のストアに置かれたデータは残る)。iPhone 実機・SpringBoard・Simulator と確認できない宛先(`udid` を渡す)では拒否される。Android のプリインストール(システム)アプリは、同じセッションの `ft_launch` で起動した後でだけ消せる(それ以外は拒否される) |
| `ft_dsl_commands` | DSL コマンドの索引(名前と署名)。書く前に存在確認できる |
| `ft_double_tap` / `ft_pinch` / `ft_drag` | ダブルタップ(`selector`・`ref`・x/y で指せる)・ピンチ・任意方向のドラッグ。Compose の iOS アプリでは、MCP のダブルタップは届きません(inapp-boost モードのシナリオの実行なら届きます)。拡大が目的なら `ft_pinch` を使う([ジェスチャ](../commands/gestures_ja.md))。`ft_drag` は `fromRef`(要素の中心から)と `dx`/`dy`(移動量)でも書ける(半開きのボトムシートはグラバーを引き上げて広げる)。`ft_pinch` は `ref` でも `x`/`y` でも対象を指せる(地図は要素としてツリーに無い。対象を省くと指が画面全体に開き、手前のシートが取得されることがある) |
| `ft_set_picker_value` / `ft_set_slider_value` | ピッカーのホイール1つ(iOS の `pickerWheel`・Android の `NumberPicker`)またはスライダーを、ドラッグや入力の代わりに1回の呼び出しで値に合わせる —— DSL の `setPickerValue` / `setSliderValue`([gestures](../commands/gestures_ja.md))。対象は `selector` か `ref` で指す。ピッカーはピッカー本体でなく内側のホイール1つを指し、`pickerWheel` 以外は送らずに失敗にする。`value` はホイールに出ている文字(数字だけなら先頭の数字に合わせる)、スライダーは `ft_snapshot` の value に出ている数(% は無視)。合わせられなかったとき(刻みで飛ばす・範囲外)は、止まった値を添えて失敗する |
| `ft_gesture` | 指ごとの時刻つき経路を1本の連続タッチとして再生する(区切りで指を離さない)—— パターンロック・長押しからのドラッグ・独自の複数指ジェスチャ用。絶対座標のみ・ref/セレクタ形は無い |
| `ft_screenshot` | 視覚確認用のスクリーンショット画像 |
| `ft_capture_element` | 要素を画像分類器の学習用画像として保存し、学習の点検結果を返す(`checkIsON` / `imageIs` の学習用画像。[imageIs](../commands/image_assertion_ja.md))。`variant`(プロファイルが宣言するバリアントの名前。`profile` と `selector` が必須で `ref` は使えない。外観・文字サイズだけ)を付けると、端末をそのバリアントの表示条件にし、画面が落ち着くのを待ってからセレクタで要素を探し直して撮り、`<日時>-variant-<名前>.png` で保存し、終わりに開始時の値へ戻して読み返します。戻せなかったときは応答に出ます。向きを持つバリアントは使えません(プロファイルの最上位に `orientation` があると全バリアントが受け継ぐので、使えません)。`name` とは併用できません。保存しなかったとき(画面が落ち着かない・要素が見つからない など)は理由が返ります。バリアント用の画像を足すときだけ使い、そのバリアントの画像が既にあるときは追加で撮らないでください |
| `ft_list_scenarios` / `ft_run_scenario` | シナリオ一覧 / 決定的実行(自動ビルド込み。コンパイルエラーはそのまま返る)。バリアントのあるプロファイルでは `variant` に名前を1つ渡せ、省くと宣言の最初のバリアントで1回だけ回し、応答にその旨が出る(バリアントの無いプロファイルで `variant` を渡すとエラーになる)。`id` にクラス名を渡すと `fleetest run` と同じく `@Deleted`/`@Draft` 以外の全本を順に流す。`profile:` は `port`/`serial`/`platform`/`udid` と併用できない。**`fleetest run` と違い、プロファイルの setup/teardown スクリプト・run 開始時の home・`results/` への記録は行わない**。iOS では `profile:` を渡せばプロファイルのモード(既定 inapp-boost)で走り、渡さなければ xcuitest で走る(フルの run は CLI で)。アプリを入れるのは、`autoInstall` のアプリを持つ `profile:` を iOS で指定したときだけ(ワークスペースへコピーし、入っている版が古ければインストールする)。それ以外は `ft_install` で入れておく。**失敗は isError で返り**、失敗したステップ・失敗した瞬間の要素一覧とスクリーンショット(最初に落ちた1本だけ)・レポートパスが載る。**既定では FM と Vision を使わずに動く**(テキストの可視性検証なし・`screenLooksLike` のステップは飛ばす・`checkIsON` はツリーだけで読む)。使うときは `fmAndVision: true`。`heal`(フィンガープリント照合の上書き。既定はプロファイルの値、無ければ false)を渡せる。`scripts/compose.yaml` のサービスは起動しない(先に `ft_services` で上げておく) |
| `ft_start_run` / `ft_run_status` / `ft_stop_run` | `fleetest run --profile` と同じ本番の実行。`ft_start_run` は裏で始めてすぐ返り(`profile` 必須・`scenario` / `folder` は配列(`scenario` には `Class.method@variant` でバリアント1つの単位も書ける)・`variant` はバリアント名の配列・`failed`・`broadcast`・その回だけ別のマシンへ送る `runner` = 登録済みのマシン名か `local`)、`ft_run_status` が進み具合と結果(runID・合否・失敗したシナリオのレポート・ログの末尾)を返す。結果を待つときは `ft_run_status` に `waitSeconds`(1回で最大 50 秒)を渡すと、終わった時点か指定の秒数で返る(何度も呼び直さずに済む。50 を超える指定は 50 秒にする)。まだ走っていれば応答の先頭にそう出るので、同じ呼び出しを繰り返す。待っている間は他の ft_*(`ft_stop_run` も)はその応答まで待つ。止めるのは `ft_stop_run`(SIGTERM)。結果の履歴(`results/`)・録画・セットアップ/後処理のスクリプトまで含む。MCP サーバーの中で動くので、シェルのサンドボックスの中のエージェント(Codex の既定など)からも使える。同時に動かせるのはこのサーバーから1本。**この Mac で別の run が走っていると既定ではすぐ終わる**(1台の Mac で同時に走る run は1本)—— 並んで待たせるときは `waitLockSeconds`(待つ上限の秒数。`fleetest run --wait-lock` と同じ)を渡す。並んで待っている run も `ft_stop_run` で止められる。**`ft_run_scenario` と同じく、`fmAndVision: true` を渡さなければ FM と Vision を使わずに動く**(プロファイルの4つのスイッチを `--set` で切る) |
| `ft_services` | `scripts/compose.yaml` が宣言するサービスを、探索・ライブ操作のために起動・停止・確認する(`fleetest services up` / `down` / `status` と同じ)。`action`: `up` / `down` / `status`・`profile`(すべての実行プロファイルが同じワークスペースなら省略可)・`project`・`physical`・`androidSerials`(文字列の配列)。`ft_start_run` と同じく承認を求める(下記)。詳細は[アプリが依存するサービス](../writing/services_ja.md) |
| `ft_results` | 結果の履歴。`fleetest results <query>` と同じ文面(JSON は無い)。`query` は必須で `list` / `summary` / `flaky` / `trend`(`scenario` 必須) / `devices` / `slow` / `insights` / `log`(1 run のシナリオごとの実行ログ。`runId`・既定 `latest`)。任意: `since`(既定 `90d`・`log` では使わない)・`scenario`・`limit`(`list` / `slow`)・`minRuns`(`flaky`)。ファイルを読むだけなので、シェルのサンドボックスの中のエージェント(Codex の既定など)からも使える |
| `ft_dry_run` | デバイス不要の検証(セレクタの構文誤りは失敗 = isError。アサーション無しの expectation・実在しない `#id` は ⚠️ 行の警告で、失敗にはしない)。platform 宣言の無いシナリオは `platform:`(既定 ios)で `ios { } / android { }` の分岐と `#id` 台帳を選ぶ |
| `ft_list_projects` | テストプロジェクトと実行プロファイルの一覧 |
| `ft_draft_scenario` | 探索した操作列を Swift シナリオの下書きにして返す(ファイルには書かない)。`selector` で実行した手は渡したセレクタで、ref や x/y で実行した手は MCP が推奨したセレクタで書かれる。解決できなかった手と、アプリに届いたか分からないまま失敗した手は TODO コメントとして残る。expectation は空の骨格で出る(アサーションは `ft_dry_run` が作者に埋めさせる)。`commentLanguage: "ja" | "en"` は必須で、各コマンド行の前に、画面に出ている名前をもとにした1行のコメント(何をするか・何を確認するか)が付くので、画面と合っているか確認する。番号入りの `#id` の行には、画面の文字で指すことを勧める `TODO` 行が1行付く。応答は使った手を番号付きで並べるので、`drop: [n, …]` や `lastN: k` で回り道を落としてから採用する(範囲は直近の `ft_launch` 以降で、その直前に続けて行った `ft_clear_app_data`・`ft_rotate`・`ft_fold` も含む。`all: true` で全体)。`scenes: [9, 13]` で scene を切り、`className:` / `title:` で `@TestClass` 名と `@Test` の題を指定する。`source: "live"` を渡すと、VS Code のモニターのライブ操作の操作記録(人が手で行った操作)から下書きを作る(`device: "ios:<udid>"` / `"android:<serial>"` でデバイスを選ぶ。省くと最後に操作したデバイス。範囲は最後の「アプリを再起動」以降で、その直前に続けて行った開閉も含む)。ファイルを読むだけなので、デバイスがつながっていなくても使える |
| `ft_list_devices` / `ft_list_apps` / `ft_logs` | デバイス・アプリ・ログの棚卸し。`ft_list_devices` の `profile:` はその実行プロファイルが参照するデバイスだけに絞る。別のマシンに居るデバイスは名前だけ挙げて一覧には出さない。`ft_list_apps` の既定は user アプリだけで、地図やブラウザのようなプリインストール(system)は出ない —— `filter:`(id と表示名の部分一致)を渡すと system も探し、`includeSystem: true` なら全部を `[system]` 付きで並べる。表示名が出るのは iOS だけ。ブリッジの無い iOS 機は「no bridge」と書かれ、MCP からは操作できない |
| `ft_release_device` | 操作し終えたデバイスを手放す。MCP セッションが操作したデバイスは、セッションが終わるか `--force` を付けるまで `fleetest bridge down` などはそのデバイスを止めずに拒否する。これはその保持の印と、セッションが持つそのデバイスの記憶(スナップショット・ref・起動したアプリ・既定の宛先)を捨てる —— 以後、宛先を付けない呼び出しは、このセッションがまだ覚えている別のデバイスへ向かい、残っていなければ拒否される(宛先を一度も指していないセッションは今まで通り起動中のブリッジへ向かう)。ブリッジ・アプリ・デバイスは止めず、ブリッジが無くなった後でも使える。外すのはこのセッション自身の印だけで、別のセッションが持っていれば応答でそう伝える。そのデバイスへ届く次の呼び出しは、また印を取る。宛先は他のツールと同じ(`udid` / `serial` / `port` / `profile`) |

## 実機

画面操作系のツールは iPhone / Android の実機でも同じように使えます。Simulator/Emulator
専用の操作は自動で振り分けられます —— `ft_install` は iOS 実機では `simctl` の代わりに
`devicectl` を使い、`ft_clear_app_data` は iOS 実機では uninstall + install(直前の `ft_install` の
パス、または `packagePath:`)でデータを消します(Android は実機でも `pm clear` が効きます)。Apple のアプリ(`com.apple.*`)は iPhone 実機では消せません。
iOS のシステムアラート(位置情報の許可など)は `ft_tap alertButton: "許可しない"` のように
ボタン名を指定すると、1回の呼び出しで押してアプリへ戻ります(ボタン名はアラートの注記に出ます)。
`ft_tap` の `selector` や `ft_type`・`ft_batch` と一緒に `alertButton` を渡すと、アラートを押してからその操作まで1回で行います。
`ft_batch` の `launch` と一緒に渡すと、起動した後にアラートが出るのを待って押します(5秒待っても出なければ、手順は1つも送らずに失敗します)。
`ft_batch` の `irregularHandler` は、シナリオと同じくシステムアラートを閉じません。
出るか分からないアラートには、`steps` の先頭に `iosAlertHandler alert: '*位置情報*' button: '許可しない'` と書きます。出たときだけ閉じて先へ進みます([iosAlertHandler](../commands/ios_alert_handler_ja.md#mcp-の-ft_batch-で使う))。
ボタンがアラートの枠の外にあるとき(横向きで出たアラート)は押さずに、縦向きに戻すよう案内します。
押した後も同じ題のアラートが残っていれば、成功とは返さずにそのことを伝えます(押し直しはしません)。
システムアラートが出ていなければ、アプリ自身が出したアラートのボタンを押します。
システムアラートが出ている間は、アプリの要素を操作できません。応答には、アラートを閉じた後に使える操作要素だけを、見出しを付けて載せます。
`alertButton` と次の操作を一緒に渡せば、アラートを閉じてその要素を操作するまでを1回で行えます。
その操作の相手は、一覧の `ref` で指定してください。ラベルで指定すると、一覧に載っていない同じ文字の要素に当たることがあります。
アプリ自身が出すアラートは、背面の画面を省いてアラートだけを返します。
SpringBoard でシステムアラートを閉じた後は `ft_launch bundleId: <app> resume: true` で、
終了せずにアプリへ戻れます。

## iOS のモード選択

**MCP の画面操作は、iOS ではいつも xcuitest モードで動きます。** `profile` を渡しても渡さなくても同じで、モードを選ぶ引数はありません。
シナリオの実行だけがプロファイルのモードに従います。

| ツール | iOS のモード |
|---|---|
| 画面操作と読み取り(`ft_launch` / `ft_tap` / `ft_snapshot` / `ft_batch` など) | いつも xcuitest |
| `ft_run_scenario` | `profile` を渡せばプロファイルの `iosMode`(書いていなければ inapp-boost)、渡さなければ xcuitest。プロファイルのデバイスが実機のときも xcuitest |
| `ft_start_run` | プロファイルの `iosMode`(書いていなければ inapp-boost) |

- 別のアプリ・SpringBoard・システムアラートも、そのまま操作できます。
- シミュレータのアプリの WebView の中は、アプリが検査を許可していれば、inapp-boost モードの実行と同じ一覧になります。
  許可のしかたは [MCP サーバーで見た一覧と、実行のときの一覧の違い](../selector/webview_ja.md#mcp-サーバーで見た一覧と実行のときの一覧の違いios) にあります。
- inapp-boost モードでの動きを確認するときは、シナリオに書いて `ft_run_scenario` に `profile` を渡します。

## 注意点

- iOS では、MCP で確認したセレクタの数え方が、シナリオの実行と違うことがあります。MCP の画面操作は xcuitest モード、シナリオの実行は
  既定で inapp-boost モードなので、`[n]` や複数一致の先頭が別の要素を指すことがあります。数え方に頼らず、1つに決まるセレクタで
  書き、`ft_run_scenario` に `profile` を渡して確認します。

## シナリオに写すときの違い

`ft_*` で確認した操作をシナリオ(DSL)に写すときは、次の違いに合わせて書き換えます。

| MCP | DSL | 写し方 |
|---|---|---|
| `ft_tap` に `scroll:` は無い | `tap("#id", scroll: .down)` | 探索では `ft_scroll_to` で出してから `ft_tap`。シナリオでは `tap(..., scroll:)` の1行にまとめる |
| `ft_type` の `pressEnter: true` | `type` に Enter の引数は無い | `type("#id", "文字")` の次の行に `pressEnter()` |
| キーボードの下の対象 | キーボードの下の対象 | どちらも Enter を送らずにキーボードを閉じてから押す(MCP は閉じられなければ拒否する) |
| アプリの自動インストール(`autoInstall`) | 実行プロファイルのとおり | MCP で効くのは iOS のプロファイルの `autoInstall` だけ。Android は `ft_install` で入れる。端末に入っているアプリが `appPath` と違うときは、入れ直さず(探索中の画面を失うため)プロファイルの最初の呼び出しの応答に注記で知らせる。最新で探索するには `ft_install` |
| `waitFor` / `waitForChange` と `waitSeconds` | 各コマンドの `waitSeconds:` | 操作の道具の `waitSeconds` は `waitFor` / `waitForChange` の待ちの上限だけで、単独では効かない(`ft_run_status` の `waitSeconds` は run の終わりを待つ秒数)。操作の道具の `waitFor` は `snapshotAfter: true` と一緒に渡す。シナリオでは待つ対象のコマンドに `waitSeconds:` を書く |
| 対象を指定しない操作(`ft_navigate` の `back`、座標のタップ等) | `back()`・`tap(x:y:)` 等 | 探索では呼び出しの間に画面の遷移が終わっているが、シナリオはすぐ次へ進む。通信の後に遷移する画面では、その前に `waitForDisplay` 等で遷移先の要素を待つ |
| 対象を指定しない `ft_type` は、いまフォーカスのある欄に入力する | 直前に入力した欄へ戻して入力することがある | 続けて別の欄へ入力するときは、どちらの行にもセレクタを書く |
| `ft_tap` は無効なボタンもすぐ押す(下書きに `TODO` が付く) | `tap` は有効になるまで待ってから押す | 探索で効かなかったタップの行は消す |
| `ft_hide_keyboard` は Enter を送らない | iOS の `hideKeyboard()` と `ft_batch` の `hideKeyboard` は、ほかの方法で閉じられなければ Enter を送る | Enter で検索・送信が始まる画面では `hideKeyboard()` を書かず、次の操作をそのまま書く(`tap` などは Enter を送らずにキーボードを閉じる) |
| `ft_batch` に書いた `irregularHandler` は、その呼び出しの中だけで効く | 書いた行からシナリオの最後まで効く | 後で同じダイアログをわざと開くなら、その部分を `suppressHandler` で囲む |
| `ft_open_url` の `bundleId` | `openURL` に渡し先の引数は無く、対象アプリへ渡す | Android で別のアプリへ渡した手には、下書きに `TODO` が付く |
| `ft_launch` は画面の向き・外観・文字サイズを変えない | 実行プロファイルの設定に合わせてから始まる | 向きなどを指定したプロファイルのシナリオは、`ft_rotate` 等で同じ状態にしてから探索する |

`waitFor` は、操作の前から同じ文字で在った要素にも即座に一致します(操作の結果を待ったことにならない)。その場合は応答が
注記で知らせるので、新しい値そのものを待つか、`waitForChange: true` を使います。

`waitFor` は、待っても出ないと見込まれるときは上限より前に終わり、応答がその理由を言います。待っている文字を空の入力欄が
プレースホルダーとして表示しているとき(その欄を指す `placeholder=…` の書き方を案内します)と、アプリ内のアラートや
Android の権限のダイアログが前面に出たときなどです。

## 役割分担

意図的に「探索」ツールは用意していません。探索・判断は呼び出し元のエージェントに残し
(スナップショットと操作プリミティブがあれば自分で探索できるため)、`fleetest` は決定性 ——
操作・再生・検証を担います。

## サンドボックスと承認

MCP サーバーはエージェントのシェルのサンドボックスの**外**で動きます。ビルドと実行を伴うツール
(`ft_list_scenarios`・`ft_dry_run`・`ft_run_scenario`・`ft_start_run`)は、プロジェクトのシナリオ(`.swift`)を
任意の Swift のコードとして実行します(dry-run でも動きます)。`ft_services` は、プロジェクトが `scripts/compose.yaml` で
宣言したコンテナを起動します。

- **シナリオは常に fleetest のサンドボックス(macOS の Seatbelt)の中で動きます。** MCP からでも、CLI からでも、
  拡張からでも同じです。書ける場所・読めない場所・通信先と、その設定(この Mac の `~/.config/fleetest/config.json` の
  `sandbox`)は[サンドボックスの既定](../running/sandbox_access_ja.md)にあります。サンドボックスが止めないもの
  (localhost のサービス・他のデバイスのブリッジなど)は
  [注意事項と制限事項](../../security/limitations_ja.md)にあります。
- **承認を省く範囲は、何を外で動かすかで選んでください。**

  | 承認を求めるツール | 使い勝手 | 人を通るもの |
  |---|---|---|
  | なし | 止まらない | なし(信頼できるリポジトリとアプリが前提) |
  | `ft_start_run`・`ft_services`(おすすめ) | テストの実行やサービスの起動を指示したときに1回 | サービスの起動と停止・setup / teardown スクリプト・別のマシンへの送り出し |
  | `ft_list_scenarios`・`ft_dry_run`・`ft_run_scenario`・`ft_start_run`・`ft_services` | シナリオ作成中もコンパイル・確認のたびに聞かれる | シナリオの実行すべて |

  Claude Code では、インストーラが作業フォルダの `.claude/settings.json` に「fleetest のツールは許可
  (`mcp__fleetest`)・`ft_start_run` と `ft_services` だけ確認(`ask`)」を書きます(おすすめの形。確認を外したければ `ask` から
  消せば、以後の更新でも戻しません)。あわせて、fleetest 本体のクローンを読み取り専用にする設定(読むのは許可・
  編集は拒否)も書きます(作業フォルダがクローンの中にある構成では書きません)。Auto モードでは、確認の要否を
  AI が自動で判断します。ただし判断の対象はツールの呼び出しで、シナリオの中身ではありません。
  Codex での書き方は[Claude Code 以外の AIアシスタント](other_agents_ja.md)にあります(サーバー全体は `default_tools_approval_mode`、
  ツールごとは `[mcp_servers.fleetest.tools.<ツール名>]` の `approval_mode`)。読むだけのツールに承認を省く
  `writes` は、画面の操作(タップ・入力)も書き込みとして聞かれるので、探索のたびに数十回の承認になります。
- **各ツールは MCP の annotations で性質を宣言します。** 承認の扱いをこれで分けるクライアントでは、宣言どおりに
  扱われます。

  | 宣言 | ツール |
  |---|---|
  | 読むだけ(`readOnlyHint: true`) | `ft_status`・`ft_list_devices`・`ft_list_apps`・`ft_list_projects`・`ft_snapshot`・`ft_screenshot`・`ft_logs`・`ft_results`・`ft_run_status`・`ft_dsl_commands`・`ft_doctor`・`ft_draft_scenario` |
  | デバイスの画面やアプリの状態を変える | タップ・入力・スワイプ・`ft_set_picker_value` / `ft_set_slider_value` などの操作、`ft_launch`・`ft_terminate`・`ft_open_url`・`ft_batch`、`ft_capture_element`(プロジェクトへ学習用画像を書く) |
  | このセッション自身の保持と記憶だけを変える(`readOnlyHint: false`・`destructiveHint: false`) | `ft_release_device` |
  | 取り返しがつかない(`destructiveHint: true`) | `ft_clear_app_data`・`ft_install`・`ft_stop_run` |
  | プロジェクトのコードを実行する(`destructiveHint: true`・`openWorldHint: true`) | `ft_list_scenarios`・`ft_dry_run`・`ft_run_scenario`・`ft_start_run`・`ft_services` |
- **他人から受け取ったシナリオは、中身を確認してから実行してください。** サンドボックスはホストを守りますが、
  [注意事項と制限事項](../../security/limitations_ja.md)に挙げたものと、テスト対象のアプリやアカウントへの操作(削除・購入など)は止めません。
- **`ft_start_run` の `runner` は、登録済みのマシン名と `local` だけを受け付けます。** `user@host` のような
  生の宛先は拒否します(シナリオとプロファイルを、利用者が登録していないマシンへ送らないため)。
  マシンは `fleetest remote machines add` で登録します。CLI の `fleetest run --runner` は生の宛先も受け付けます。
- `ft_stop_run` / `ft_run_status` が扱うのは、そのサーバーが `ft_start_run` で起動した実行だけです。
- `ft_start_run` は決まったコマンド(`fleetest run`)に、検査した引数を配列で渡します(シェルを通さないので、
  引数から任意のコマンドは注入できません)。`profile`・`runner`・`scenario`・`folder` の値が `-` で始まると拒否します
  (`fleetest run` のオプションとして読まれ、上の `runner` の制限をすり抜けられるためです)。
- `ft_services` も同じです。決まったコマンド(`fleetest services`)に検査した引数を配列で渡し、`-` で始まる `profile`・`project`・`androidSerials` の値は拒否します。

## 構造化出力(明示的に有効にしたときだけ)

サーバーの環境(MCP の登録の `env`)に `FT_MCP_STRUCTURED_CONTENT=1` を設定すると、`ft_run_scenario`・
`ft_dry_run`・`ft_list_scenarios` が `structuredContent`(シナリオごとの成否とレポートのパス、または
シナリオの一覧を JSON にしたもの)も返します。クライアントが MCP 2025-06-18 以降で交渉したときだけ
送ります。**Claude Code では有効にしないでください**: Claude Code は `structuredContent` があると
それだけをモデルに渡すため、文面の注記と失敗時のスクリーンショットが届かなくなります。

### Link
- [index](../../index_ja.md)
