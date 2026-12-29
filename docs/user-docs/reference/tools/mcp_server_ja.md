# MCP サーバー

[in English](mcp_server.md)

`fleetest-mcp` はデバイス操作・シナリオ実行・シナリオ作成を `ft_*` ツールとして公開する stdio
[MCP](https://modelcontextprotocol.io) サーバーです。CLI・VSCode 拡張と同じ機能を、エージェントから
呼び出せるようにしたものです。

## セットアップ

`fleetest` サーバーは導入時(`install.sh` / `/fleetest-setup`)に登録されます。Claude Code の場合は、
作業フォルダの `.mcp.json` に**クローンの絶対パス**で書かれるので、どこでエージェントを開いても
同じサーバーが起動します(最初の呼び出しのときにビルドが実行されます)。VSCode 拡張のインストールやプロジェクトの作成をせずに、
別のプロジェクトに MCP サーバーだけを追加したい場合は
[Claude Code スキル](./claude_code_skills_ja.md)(`/fleetest-mcp`)を参照してください。

**それ以外のエージェント(Codex・Cline など)でも使えます。** `fleetest-mcp` は標準の stdio
MCP サーバーなので、MCP に対応したクライアントならどれでも登録できます。設定の書き方は各
クライアントに従い、起動コマンドとして次を渡してください(`<ABS_TOOL_ROOT>` は clone の
絶対パスです。TOML での書き方と手順書の渡し方は[Claude Code 以外の AIアシスタント](./other_agents_ja.md)にあります):

```json
"fleetest": {
  "command": "bash",
  "args": ["-c", "exec \"<ABS_TOOL_ROOT>/Scripts/mcp-server.sh\""],
  "env": { "FT_TOOL_ROOT": "<ABS_TOOL_ROOT>" }
}
```

シェルのオプションは `bash -c` で十分です。`mcp-server.sh` 自身が最初に `/opt/homebrew/bin:/usr/local/bin` を PATH に追加するので、
最小限の PATH でサーバーを起動するクライアントでも Swift/Xcode が見つかります。`-l`(ログインシェル)は付けないでください。
`~/.bash_profile` の `echo` の出力が stdout に混ざり、JSON-RPC のハンドシェイクが失敗します。`FT_TOOL_ROOT` にはブリッジ関連のファイルがある場所を指定します。
cwd(あなたのパッケージ)とは別の場所です。

Claude Code では、セットアップがこの設定に `"alwaysLoad": true` も書き込みます。これにより、`ft_*` のツールは、使うときに検索して読み込むのではなく、セッションの開始時にすべて読み込まれます(検索のための往復が無くなり、`ft_batch` もすぐに使えます)。他のクライアントでは、このキーは必要ありません。

## 共通引数

デバイスを扱うツールはすべて、操作するデバイス(宛先)を指定する同じ引数を受け取ります。

| 引数 | 意味 |
|---|---|
| `platform` | `ios`(既定)または `android` |
| `project` | テストプロジェクト名 |
| `profile` | 実行プロファイル名(`profiles/runs/<name>`)。`ft_run_scenario` と同じデバイスを動かす(iOS のモードは [iOS のモード選択](#ios-のモード選択))。`udid` / `serial` / `port` とは併用できない |
| `udid` | iOS デバイスの UDID(Simulator・実機とも。`ft_list_devices` で取得) |
| `serial` | Android デバイスのシリアル番号 |
| `port` | iOS ブリッジのポート(通常は省略して `udid` を渡す。どちらも省略し、セッションでまだデバイスを指定していなければ、起動中のブリッジを使う) |
| `allowVersionSkew` | ブリッジのプロトコル版がツールと合わなくても操作する(既定は off で、合わなければ拒否する)。許可したい呼び出しのたびに渡す。付けずに呼び出すと、ブリッジの版を照合し直し、食い違いが残っている限り拒否する。この引数で操作した応答には、毎回警告が付く。Android では、デバイスに入っている新しい版のブリッジをそのまま使える(インストールも削除もしない) |

いずれかの呼び出しでデバイスを明示(`udid` / `port` / `serial`、または `profile`)すると、サーバーがそのデバイスを記憶し、以降の呼び出しでは
これらを省略できます。その後、別のデバイスを一度でも明示すると(`profile` で別のデバイスを指定した場合も含みます)、以降は毎回の明示が必要になります。

宛先が違うデバイスへの操作や読み取り(`ft_tap`・`ft_snapshot`・`ft_batch` など)は、並行して処理します。同じデバイスへの呼び出しは、届いた順に1つずつ処理します。
ただし、そのデバイスへの最初の呼び出し、宛先を省略した呼び出し、`ホスト:ポート` の形の `serial` で指定した Android への呼び出しと、`ft_run_status`・`ft_run_scenario`・`ft_install`・`ft_clear_app_data` などは、他の呼び出しが終わってから単独で処理します。
MCP サーバーの環境変数に `FT_MCP_CONCURRENT_DEVICES=0` を設定すると、すべての呼び出しを1つずつ処理します。

## ツール一覧

| ツール | 内容 |
|---|---|
| `ft_status` | 接続を確認する。宛先のデバイスと、セッションで起動したアプリが今も前面にあるかどうかを返す。Android で `serial` を省略し、複数台がつながっているときは、失敗にせず全台を一覧で返す |
| `ft_doctor` | FM(Foundation Models)・Vision・OCR が使えるかどうかを返す。**`fmAndVision: true` を渡したときだけ確認する**(MCP は既定でこれらを使わないので、渡さなければ何も確認しない)。FM が使えないときは、無効になる機能(`screenLooksLike`・テキストの可視性検証)を返す。自己修復は FM を使わないため影響を受けない |
| `ft_launch` / `ft_terminate` | アプリの起動・終了 |
| `ft_install` | パッケージファイルからアプリをインストール(iOS: `.app` / Android: `.apk` または分割バンドルの `.apks`) |
| `ft_snapshot` | 画面の要素一覧のスナップショットを返す(圧縮された set-of-mark 形式)。`waitFor` を渡すと、セレクタに一致する要素が出るまで待つ。対象アプリが前面に無ければ、応答の先頭で警告する。スクロールコンテナの外に取り残された要素(ghost)には `⚠️scroll-leftover` を付けて、どの要素かを示す(その座標には別のものが描かれていることがある)。スクロールコンテナの行には `scroll` の印が付く(`scrollFrame:` に指定できる領域)。ただし、印が無くてもスクロールしないとは限らない(Compose / Flutter は画面を自前で描画するため、in-app のツリーではスクロールできることを伝えられない)。同じ id の要素が大量にあるとき(地図の POI など、操作できない要素が20件以上)は、1行にまとめて表示する(`expandBulk: true` で展開できる。まとめられた要素も selector か ref で指定できる)。要素数の上限を超えて省かれた要素があるときは、先頭にその件数を示す(省かれた要素は `waitFor` でも `ft_scroll_to` でも見つからず、スクロールしても一覧に戻らない。`maxElements` で上限を上げて取得し直す。上げた上限は、次の `ft_snapshot` まで、そのデバイスでの操作の読み直しにも適用される)。`interactiveOnly: true` でレイアウト専用の行を隠せる(ref・frame は変わらず、隠れた行も selector か ref で指定できる)。同じラベルや id が複数の要素に一致するときは、代わりに書けるセレクタを要素ごとに示す(順番でしか指定できない要素には、同じ行の文字を起点にした相対形を示す)。`ft_*` が返したツリー(このツールのほか、操作の `snapshotAfter`・`ft_scroll_to`・`ft_batch` など)の `#id` は `<プロジェクト>/.fleetest/selector-inventory.json` に蓄積され、`ft_dry_run` が綴りの誤りを調べるときに使う |
| `ft_tap` / `ft_type` / `ft_swipe` / `ft_long_press` | タップ・入力・スワイプ・長押しをする。`ft_type` は、既定で欄の内容を置き換え、入力した結果を読み返して確認する(`ft_clear_input` + `ft_type` の2回に分けるより効率がよい)。追記するときは `replace: false`、入力後に Enter/IME まで実行するときは `pressEnter: true` を渡す。対象の指定には `selector` を優先して使う(構文も要素の選び方もシナリオの行と同じで、取得し直したツリーから探す)。`selector` を使えるのは `ft_tap` / `ft_type` / `ft_long_press` / `ft_double_tap` / `ft_clear_input` / `ft_set_picker_value` / `ft_set_slider_value` で、`ft_swipe` では使えない(コンテナを `scrollFrame` で指定する)。`selector` なら、再描画で ref が古くなっても対象を見失わず、その操作をそのままシナリオの行にできる。`ref`・座標とは併用できない。一致する要素が無ければ呼び出しは失敗し、何も実行しない(アプリの手前にアラートがあれば、そのアラートの名前を示す)。複数の要素に一致したときは、シナリオの行が選ぶものと同じ1つを操作し、応答でそのことを知らせる(iOS ではモードによってツリーが違うので、xcuitest モードで数えたスコープ無しの `[n]` や複数一致の先頭は、既定の inapp-boost モードで実行するシナリオでは別の要素になることがある)。ref で指定したときは、実行する直前に画面を取得し直して照合する(要素が動いていれば今の位置を操作し、消えていれば実行せずに理由を返す。スクロール残像は警告を付けて実行する)。ref で操作すると、応答に「その操作を再現するセレクタ」が付く(`tap [40] done (selector: #btn_add)`)。ref はそのセッションだけの番号で、シナリオには書けないためである。安定したセレクタが無ければ、無いことを知らせる。操作系のツールに `snapshotAfter: true` を渡すと、操作後の要素一覧も一緒に返す(`waitFor` も渡せば、目的のセレクタが出るまで待つ。その場で書き換わる画面では `waitForChange: true` を使う)。`ft_tap` に `linkText` を渡すと、段落の中のリンクを押せる(シナリオの `tap(selector, linkText:)` と同じ。ツリーで要素になっていない文字は OCR で探すので、`fmAndVision: true` のときだけ押せる)。長押しの秒数は `holdSeconds` で指定する |
| `ft_scroll_to` | セレクタに一致する要素が出るまでスクロールし、取得し直した要素一覧を返す。`scrollFrame:` には、`scroll` の印が付いたコンテナのセレクタのほか、**任意の要素の ref** も渡せる(その要素の frame の範囲をスクロールする。Compose のチップ列・カルーセル向け) |
| `ft_batch` | 複数の操作やスクロールを1回の呼び出しにまとめ、1回の承認で実行する。応答には操作ごとの行があり、所要時間が付く。iOS の XCUITest ブリッジでは、タップの前に画面が止まるのを待った時間と、対象が動いてタップが届かなかったために画面を読み直して送り直したことも記録される |
| `ft_rotate` | デバイスを回転し、新しい向きの要素一覧を返す。回転前の ref は、位置ではなく同じ要素かどうかで照合し直されるので、回転後は返ってきた一覧の新しい ref を使う。シナリオの `rotateTo()` と違い、終了時に向きが戻らないので、次の作業に移る前に自分で戻す |
| `ft_fold` | 折りたたみ端末を畳む/開く(状態 "fold" / "unfold"、またはヒンジ角) |
| `ft_navigate` | 前の画面へ戻る / ホーム画面へ移動する / タスク切替を開く |
| `ft_hide_keyboard` | ソフトキーボードを閉じる。Android では戻る操作を行う。iOS ではキーボードより上の、何も無い場所をタップする。それでも閉じないときは、フォーカスのある欄が無ければ、いったんホーム画面へ出てからアプリを前面に戻し、フォーカスのある欄があれば失敗にする。Return は送らない |
| `ft_open_url` | アプリを再起動せずにディープリンクを開く(`ft_launch` は逆に、必ずアプリを再起動する)。リンクは非同期で処理されるので、`snapshotAfter: true` を渡すと、画面が変わるのを待ってから要素一覧を取得する(遷移先の画面にしか無い要素を待つなら `waitFor`、待たずに取得するなら `waitForChange: false` を渡す) |
| `ft_clear_input` | 入力欄を空にする。欄は `selector` か `ref` で指定する(省略するとフォーカス中の欄)。`ft_type` は既定で内容を置き換えるので、このツールは何も入力せずに空にしたいときに使う |
| `ft_clear_app_data` | アプリのデータと権限をリセットする(iOS 実機では、代わりに `ft_install` のパスか `packagePath:` を使って uninstall + install を行う)。Apple のアプリ(`com.apple.*`)のデータは、iOS Simulator でだけ消せる(対象はデータコンテナと、そのアプリグループのコンテナ。消せたものと消せなかったものを応答に示す。連絡先のように端末全体のストアに保存されたデータは残る)。iPhone 実機、SpringBoard、Simulator と確認できない宛先(この場合は `udid` を渡す)では拒否される。Android のプリインストール(システム)アプリのデータは、同じセッションの `ft_launch` で起動した後でだけ消せる(それ以外は拒否される) |
| `ft_dsl_commands` | DSL コマンドの索引(名前と引数の形)を返す。シナリオに書く前に、コマンドがあるかどうかを確認できる |
| `ft_double_tap` / `ft_pinch` / `ft_drag` | ダブルタップ(`selector`・`ref`・x/y で指定する)・ピンチ・任意の方向へのドラッグをする。Compose の iOS アプリでは、MCP のダブルタップは反応しない(inapp-boost モードでシナリオを実行すれば反応する)。拡大が目的なら `ft_pinch` を使う([ジェスチャ](../commands/gestures_ja.md))。`ft_drag` は `fromRef`(要素の中心から始める)と `dx`/`dy`(移動量)でも指定できる(たとえば半開きのボトムシートは、グラバーを引き上げて広げる)。`ft_pinch` の対象は `ref` か `x`/`y` で指定する(地図は要素としてツリーに出ない。対象を省くと画面全体に指を広げるので、手前にあるシートが動くことがある) |
| `ft_set_picker_value` / `ft_set_slider_value` | ピッカーのホイール1つ(iOS の `pickerWheel`・Android の `NumberPicker`)またはスライダーを、ドラッグや入力をせずに、1回の呼び出しで指定の値に合わせる。DSL の `setPickerValue` / `setSliderValue` に当たる([gestures](../commands/gestures_ja.md))。対象は `selector` か `ref` で指定する。ピッカーでは、ピッカー本体ではなく内側のホイール1つを指定する。`pickerWheel` 以外を指定すると、何も送らずに失敗にする。`value` には、ピッカーならホイールに表示されている文字(数字だけを渡すと先頭の数字に合わせる)、スライダーなら `ft_snapshot` の value に出ている数を渡す(% は無視する)。目盛りの刻みに無い値や範囲外の値のために合わせられなかったときは、止まった値を示して失敗する |
| `ft_gesture` | 指ごとに時刻付きで指定した経路を、1回の連続したタッチとして再生する(途中で指を離さない)。パターンロック・長押しからのドラッグ・独自の複数指ジェスチャに使う。指定できるのは絶対座標だけで、ref やセレクタは使えない |
| `ft_screenshot` | 画面を目で確認するためのスクリーンショット画像を返す |
| `ft_capture_element` | 要素を画像分類器の学習用画像として保存し、学習の結果を確認して返す(`checkIsON` / `imageIs` の学習用画像。[imageIs](../commands/image_assertion_ja.md))。`variant`(プロファイルが宣言するバリアントの名前。`profile` と `selector` が必須で `ref` は使えない。外観・文字サイズだけ)を付けると、端末をそのバリアントの表示条件にし、画面が落ち着くのを待ってからセレクタで要素を探し直して撮影し、`<日時>-variant-<名前>.png` で保存する。最後に表示条件を開始時の値へ戻し、戻ったことを読み返して確認する。戻せなかったときは応答で知らせる。向きを指定したバリアントには使えない(プロファイルの最上位に `orientation` があると、全バリアントがそれを受け継ぐので使えない)。`name` とは併用できない。画面が落ち着かない、要素が見つからないなどの理由で保存しなかったときは、その理由を返す。`variant` はバリアント用の画像を追加するときだけ使い、そのバリアントの画像が既にあるときは追加で撮影しない |
| `ft_list_scenarios` / `ft_run_scenario` | シナリオの一覧を返す / シナリオを決定的に実行する(ビルドは自動で行い、コンパイルエラーはそのまま返す)。バリアントのあるプロファイルでは、`variant` に名前を1つ渡せる。省くと、最初に宣言したバリアントで1回だけ実行し、応答でそのことを知らせる(バリアントの無いプロファイルで `variant` を渡すとエラーになる)。`id` にクラス名を渡すと、`fleetest run` と同じく `@Deleted`/`@Draft` 以外のすべてのシナリオを順に実行する。`profile:` は `port`/`serial`/`platform`/`udid` と併用できない。**`fleetest run` と違い、プロファイルの setup/teardown スクリプトの実行・run 開始時にホーム画面へ戻す操作・`results/` への記録は行わない**。iOS では、`profile:` を渡せばプロファイルのモード(既定は inapp-boost)で、渡さなければ xcuitest で実行する(完全な run は CLI で行う)。アプリをインストールするのは、`autoInstall` のアプリがある `profile:` を iOS で指定したときだけ(ワークスペースへコピーし、入っている版が古ければインストールする)。それ以外は、先に `ft_install` でインストールしておく。**失敗は isError で返り**、失敗したステップ・失敗した瞬間の要素一覧とスクリーンショット(最初に失敗した1本だけ)・レポートのパスが含まれる。**既定では FM と Vision を使わずに動く**(テキストの可視性検証は行わず、`screenLooksLike` のステップはスキップし、`checkIsON` はツリーだけで判定する)。使うときは `fmAndVision: true` を渡す。`heal` を渡すと、フィンガープリント照合を行うかどうかを上書きできる(既定はプロファイルの値、無ければ false)。`scripts/compose.yaml` のサービスは起動しない(先に `ft_services` で起動しておく) |
| `ft_start_run` / `ft_run_status` / `ft_stop_run` | `fleetest run --profile` と同じ、本番の実行。結果の履歴(`results/`)・録画・セットアップ/後処理のスクリプトまで含む。`ft_start_run` は、バックグラウンドで実行を始めてすぐに返る。引数は、`profile`(必須)・`scenario` / `folder`(配列。`scenario` には `Class.method@variant` の形で1つのバリアントだけも指定できる)・`variant`(バリアント名の配列)・`failed`・`broadcast`・`runner`(その回だけ別のマシンへ送る。登録済みのマシン名か `local`)。`ft_run_status` は、進み具合と結果(runID・合否・失敗したシナリオのレポート・ログの末尾)を返す。結果を待つときは、`ft_run_status` に `waitSeconds`(1回で最大 50 秒)を渡すと、run が終わった時点か、指定した秒数がたった時点で返るので、何度も呼び直さずに済む(50 を超える指定は 50 秒として扱う)。まだ実行中なら応答の先頭にそう出るので、同じ呼び出しを繰り返す。待っている間、他の ft_* の呼び出し(`ft_stop_run` も含む)は、その応答が返るまで処理されない。run を止めるには `ft_stop_run` を使う(SIGTERM を送る)。MCP サーバーの中で動くので、シェルがサンドボックスの中で動くエージェント(Codex の既定など)からも使える。1つのサーバーから同時に実行できる run は1本だけ。**この Mac で別の run が実行中だと、既定ではすぐに終了する**(1台の Mac で同時に実行できる run は1本)。順番を待たせるときは `waitLockSeconds`(待つ上限の秒数。`fleetest run --wait-lock` と同じ)を渡す。順番を待っている run も `ft_stop_run` で止められる。**`ft_run_scenario` と同じく、`fmAndVision: true` を渡さなければ FM と Vision を使わずに動く**(プロファイルの4つのスイッチを `--set` でオフにする) |
| `ft_services` | `scripts/compose.yaml` が宣言するサービスを、探索・ライブ操作のために起動・停止・確認する(`fleetest services up` / `down` / `status` と同じ)。`action`: `up` / `down` / `status`・`profile`(すべての実行プロファイルが同じワークスペースなら省略可)・`project`・`physical`・`androidSerials`(文字列の配列)。`ft_start_run` と同じく承認を求める(「サンドボックスと承認」を参照)。詳細は[アプリが依存するサービス](../writing/services_ja.md)を参照 |
| `ft_results` | 結果の履歴を返す。内容は `fleetest results <query>` の表示と同じ(JSON では返さない)。`query` は必須で、`list` / `summary` / `flaky` / `trend`(`scenario` 必須) / `devices` / `slow` / `insights` / `log`(1つの run の、シナリオごとの実行ログ。`runId` で run を指定する。既定は `latest`)のどれか。任意の引数は `since`(既定 `90d`・`log` では使わない)・`scenario`・`limit`(`list` / `slow`)・`minRuns`(`flaky`)。ファイルを読むだけなので、シェルがサンドボックスの中で動くエージェント(Codex の既定など)からも使える |
| `ft_dry_run` | デバイスを使わずにシナリオを検証する。セレクタの構文の誤りは失敗(isError)にする。アサーションの無い expectation と実在しない `#id` は、⚠️ の行で警告するだけで、失敗にはしない。platform を宣言していないシナリオでは、`platform:`(既定 ios)で、`ios { } / android { }` のどちらの分岐と、どちらの `#id` の記録を使うかを選ぶ |
| `ft_list_projects` | テストプロジェクトと実行プロファイルの一覧 |
| `ft_draft_scenario` | 探索で行った一連の操作を、Swift シナリオの下書きにして返す(ファイルには書かない)。`selector` で実行した操作は渡したセレクタで、ref や x/y で実行した操作は MCP が推奨したセレクタで書かれる。セレクタを決められなかった操作と、アプリに届いたか分からないまま失敗した操作は、TODO コメントとして残る。expectation は空のまま出力される(アサーションは作者が書く。書かないと `ft_dry_run` が警告する)。`commentLanguage: "ja" | "en"` は必須で、各コマンド行の前に、画面に出ている名前をもとにした1行のコメント(何をするか・何を確認するか)が付くので、画面と合っているか確認する。番号を含む `#id` の行には、代わりに画面の文字で指定することを勧める `TODO` の行が1行付く。応答には、使った操作が番号付きで並ぶ。`drop: [n, …]` や `lastN: k` で余分な操作を除いてから採用する(対象になる範囲は直近の `ft_launch` 以降で、その直前に続けて行った `ft_clear_app_data`・`ft_rotate`・`ft_fold` も含む。`all: true` ですべての操作を対象にする)。`scenes: [9, 13]` で scene を区切り、`className:` / `title:` で `@TestClass` 名と `@Test` の題を指定する。`source: "live"` を渡すと、VS Code のモニターのライブ操作の操作記録(人が手動で行った操作)から下書きを作る(`device: "ios:<udid>"` / `"android:<serial>"` でデバイスを選ぶ。省くと最後に操作したデバイス。範囲は最後の「アプリを再起動」以降で、その直前に続けて行った開閉も含む)。ファイルを読むだけなので、デバイスがつながっていなくても使える |
| `ft_list_devices` / `ft_list_apps` / `ft_logs` | デバイス・アプリの一覧とログを返す。`ft_list_devices` に `profile:` を渡すと、その実行プロファイルが参照するデバイスだけに絞る。別のマシンにあるデバイスは、名前を示すだけで一覧には出さない。`ft_list_apps` が既定で返すのは user アプリだけで、地図やブラウザのようなプリインストール(system)のアプリは出ない。`filter:`(id と表示名の部分一致)を渡すと system のアプリも探し、`includeSystem: true` を渡すと system のアプリにも `[system]` を付けてすべて返す。表示名が出るのは iOS だけ。ブリッジの無い iOS のデバイスには「no bridge」と表示され、MCP からは操作できない |
| `ft_release_device` | 操作し終えたデバイスを解放する。MCP セッションが操作したデバイスは使用中として扱われ、セッションが終わるか `--force` を付けない限り、`fleetest bridge down` などで止めようとしても拒否される。このツールは、その使用中の記録と、セッションが記憶しているそのデバイスの情報(スナップショット・ref・起動したアプリ・既定の宛先)を破棄する。以後、宛先を付けない呼び出しは、このセッションがまだ記憶している別のデバイスを対象とし、残っていなければ拒否される(宛先を一度も指定していないセッションでは、これまでどおり起動中のブリッジを対象とする)。ブリッジ・アプリ・デバイスは止めない。ブリッジが無くなった後でも使える。解除するのはこのセッション自身の記録だけで、別のセッションが使用中なら応答でそう知らせる。そのデバイスを操作する呼び出しを次に行うと、また使用中になる。宛先の指定方法は他のツールと同じ(`udid` / `serial` / `port` / `profile`) |

## 実機

画面操作系のツールは、iPhone / Android の実機でも同じように使えます。Simulator/Emulator
専用の方法で行っている操作は、実機向けの方法に自動で切り替わります。iOS 実機では、`ft_install` は `simctl` の代わりに
`devicectl` を使い、`ft_clear_app_data` は uninstall + install(直前の `ft_install` の
パス、または `packagePath:` を使用)でデータを消します(Android は実機でも `pm clear` で消せます)。Apple のアプリ(`com.apple.*`)は iPhone 実機では消せません。
iOS のシステムアラート(位置情報の許可など)は `ft_tap alertButton: "許可しない"` のように
ボタン名を指定すると、1回の呼び出しでボタンを押してアプリへ戻れます(ボタン名はアラートの注記に出ます)。
`ft_tap` の `selector` や `ft_type`・`ft_batch` と一緒に `alertButton` を渡すと、アラートのボタンを押してからその操作をするまでを、1回の呼び出しで行います。
`ft_batch` の `launch` と一緒に渡すと、起動した後にアラートが出るのを待って押します(5秒待っても出なければ、手順を1つも実行せずに失敗します)。
シナリオと同じく、`ft_batch` の `irregularHandler` ではシステムアラートは閉じません。
出るかどうか分からないアラートには、`steps` の先頭に `iosAlertHandler alert: '*位置情報*' button: '許可しない'` と書きます。アラートが出たときだけ閉じて、次の手順へ進みます([iosAlertHandler](../commands/ios_alert_handler_ja.md#mcp-の-ft_batch-で使う))。
`alertButton` で指定したボタンがアラートの枠の外にあるとき(横向きの画面で出たアラート)は、押さずに、縦向きに戻すよう案内します。
押した後も同じ題名のアラートが残っていれば、成功とせずにそのことを知らせます(押し直しはしません)。
システムアラートが出ていなければ、アプリ自身が出したアラートのボタンを押します。
システムアラートが出ている間は、アプリの要素を操作できません。応答には、アラートを閉じた後に操作できる要素だけが、見出し付きで示されます。
`alertButton` と次の操作を一緒に渡せば、アラートを閉じてその要素を操作するまでを1回で行えます。
その操作の対象は、一覧の `ref` で指定してください。ラベルで指定すると、一覧に無い同じ文字の要素に一致することがあります。
アプリ自身がアラートを出しているときは、背面の画面を省き、アラートの要素だけを返します。
SpringBoard でシステムアラートを閉じた後は `ft_launch bundleId: <app> resume: true` で、
終了せずにアプリへ戻れます。

## iOS のモード選択

**MCP の画面操作は、iOS では常に xcuitest モードで動きます。** `profile` を渡しても渡さなくても同じで、モードを選ぶ引数はありません。
シナリオの実行だけがプロファイルのモードに従います。

| ツール | iOS のモード |
|---|---|
| 画面操作と読み取り(`ft_launch` / `ft_tap` / `ft_snapshot` / `ft_batch` など) | 常に xcuitest |
| `ft_run_scenario` | `profile` を渡せばプロファイルの `iosMode`(書いていなければ inapp-boost)、渡さなければ xcuitest。プロファイルのデバイスが実機のときも xcuitest |
| `ft_start_run` | プロファイルの `iosMode`(書いていなければ inapp-boost) |

- 別のアプリ・SpringBoard・システムアラートも、そのまま操作できます。
- Simulator のアプリでは、アプリが WebView の検査を許可していれば、WebView の中の要素は inapp-boost モードで実行したときと同じ一覧になります。
  許可のしかたは [MCP サーバーで見た一覧と、実行のときの一覧の違い](../selector/webview_ja.md#mcp-サーバーで見た一覧と実行のときの一覧の違いios) にあります。
- inapp-boost モードでの動きを確認するときは、シナリオに書いて `ft_run_scenario` に `profile` を渡します。

## 注意点

- iOS では、MCP で確認したときとシナリオを実行したときで、セレクタの数え方が違うことがあります。MCP の画面操作は xcuitest モード、シナリオの実行は
  既定で inapp-boost モードなので、`[n]` や複数一致の先頭が別の要素を指すことがあります。順番に頼らず、1つの要素に決まるセレクタで
  書き、`ft_run_scenario` に `profile` を渡して確認します。

## シナリオに写すときの違い

`ft_*` で確認した操作をシナリオ(DSL)に写すときは、次の違いに合わせて書き換えます。

| MCP | DSL | 写し方 |
|---|---|---|
| `ft_tap` に `scroll:` は無い | `tap("#id", scroll: .down)` | 探索では `ft_scroll_to` で画面に出してから `ft_tap` で押す。シナリオでは `tap(..., scroll:)` の1行にまとめる |
| `ft_type` の `pressEnter: true` | `type` に Enter の引数は無い | `type("#id", "文字")` の次の行に `pressEnter()` を書く |
| キーボードの下の対象 | キーボードの下の対象 | どちらも Enter を送らずにキーボードを閉じてから押す(MCP は、閉じられなければ拒否する) |
| アプリの自動インストール(`autoInstall`) | 実行プロファイルのとおり | MCP で有効なのは iOS のプロファイルの `autoInstall` だけ。Android では `ft_install` でインストールする。端末に入っているアプリが `appPath` と違っていても、探索中の画面を失わないように再インストールはせず、そのプロファイルを使った最初の呼び出しの応答に注記を出す。最新のアプリで探索するには `ft_install` を使う |
| `waitFor` / `waitForChange` と `waitSeconds` | 各コマンドの `waitSeconds:` | 操作ツールの `waitSeconds` は `waitFor` / `waitForChange` で待つ時間の上限で、単独で渡しても何も起きない(`ft_run_status` の `waitSeconds` は run の終わりを待つ秒数)。操作ツールの `waitFor` は `snapshotAfter: true` と一緒に渡す。シナリオでは待つ対象のコマンドに `waitSeconds:` を書く |
| 対象を指定しない操作(`ft_navigate` の `back`、座標のタップなど) | `back()`・`tap(x:y:)` など | 探索では次の呼び出しまでの間に画面の遷移が終わるが、シナリオはすぐに次の行へ進む。通信の後に遷移する画面では、次の操作の前に `waitForDisplay` などで遷移先の要素を待つ |
| 対象を指定しない `ft_type` は、いまフォーカスのある欄に入力する | 直前に入力した欄に戻って入力することがある | 続けて別の欄へ入力するときは、どちらの行にもセレクタを書く |
| `ft_tap` は無効なボタンもすぐ押す(下書きに `TODO` が付く) | `tap` は有効になるまで待ってから押す | 探索で何も起きなかったタップの行は消す |
| `ft_hide_keyboard` は Enter を送らない | iOS の `hideKeyboard()` と `ft_batch` の `hideKeyboard` は、他の方法で閉じられなければ Enter を送る | Enter で検索・送信が始まる画面では `hideKeyboard()` を書かず、次の操作をそのまま書く(`tap` などは Enter を送らずにキーボードを閉じる) |
| `ft_batch` に書いた `irregularHandler` は、その呼び出しの中だけで有効 | 書いた行からシナリオの最後まで有効 | 後で同じダイアログを意図的に開くなら、その部分を `suppressHandler` で囲む |
| `ft_open_url` の `bundleId` | `openURL` には渡す先のアプリを指定する引数が無く、常にテスト対象のアプリへ渡す | Android で URL を別のアプリへ渡した操作には、下書きに `TODO` が付く |
| `ft_launch` は画面の向き・外観・文字サイズを変えない | 実行プロファイルの設定を適用してから始まる | 向きなどを指定したプロファイルで実行するシナリオは、`ft_rotate` などで同じ状態にしてから探索する |

`waitFor` は、操作の前から同じ文字で表示されていた要素にもすぐに一致するので、操作の結果を待ったことになりません。その場合は応答に
注記が付くので、新しい値そのものを待つか、`waitForChange: true` を使います。

`waitFor` は、待っても出ないと見込まれるときは上限の時間より前に終わり、応答にその理由が出ます。たとえば、待っている文字が空の入力欄の
プレースホルダーとして表示されているとき(その欄を指定する `placeholder=…` の書き方を案内します)や、アプリ内のアラートや
Android の権限のダイアログが前面に出たときです。

## 役割分担

「探索」のためのツールは、意図的に用意していません。スナップショットと基本の操作があればエージェントが自分で探索できるため、
探索と判断は呼び出し元のエージェントに任せます。`fleetest` は、操作・再生・検証を決定的に(毎回同じように)
行う役割を担います。

## サンドボックスと承認

MCP サーバーはエージェントのシェルのサンドボックスの**外**で動きます。ビルドと実行を伴うツール
(`ft_list_scenarios`・`ft_dry_run`・`ft_run_scenario`・`ft_start_run`)は、プロジェクトのシナリオ(`.swift`)を
任意の Swift のコードとして実行します(dry-run でもコードは実行されます)。`ft_services` は、プロジェクトが `scripts/compose.yaml` で
宣言したコンテナを起動します。

- **シナリオは常に fleetest のサンドボックス(macOS の Seatbelt)の中で動きます。** MCP からでも、CLI からでも、
  拡張からでも同じです。書き込める場所・読み取れない場所・通信できる宛先と、その設定(この Mac の `~/.config/fleetest/config.json` の
  `sandbox`)は[サンドボックスの既定](../running/sandbox_access_ja.md)にあります。サンドボックスで防げないもの
  (localhost のサービス・他のデバイスのブリッジなど)は
  [注意事項と制限事項](../../security/limitations_ja.md)にあります。
- **承認を省く範囲は、エージェントのサンドボックスの外で何が動くかをもとに選んでください。**

  | 承認を求めるツール | 使い勝手 | 人の承認を通すもの |
  |---|---|---|
  | なし | 承認待ちで止まらない | なし(信頼できるリポジトリとアプリが前提) |
  | `ft_start_run`・`ft_services`(おすすめ) | テストの実行やサービスの起動を指示したときに1回承認を求められる | サービスの起動と停止・setup / teardown スクリプト・別のマシンへの送信 |
  | `ft_list_scenarios`・`ft_dry_run`・`ft_run_scenario`・`ft_start_run`・`ft_services` | シナリオ作成中もコンパイル・確認のたびに承認を求められる | シナリオの実行すべて |

  Claude Code では、インストーラが作業フォルダの `.claude/settings.json` に、fleetest のツールを許可し
  (`mcp__fleetest`)、`ft_start_run` と `ft_services` だけ確認を求める(`ask`)設定を書きます。これがおすすめの設定です。確認が不要なら `ask` から
  削除してください。以後の更新で元に戻ることはありません。あわせて、fleetest 本体のクローンを読み取り専用にする設定(読み取りは許可し、
  編集は拒否する)も書きます(作業フォルダがクローンの中にある構成では書きません)。Auto モードでは、確認が必要かどうかを
  AI が自動で判断します。ただし、判断の対象はツールの呼び出しで、シナリオの中身ではありません。
  Codex での書き方は[Claude Code 以外の AIアシスタント](other_agents_ja.md)にあります(サーバー全体の設定は `default_tools_approval_mode`、
  ツールごとの設定は `[mcp_servers.fleetest.tools.<ツール名>]` の `approval_mode`)。`writes` を指定すると、承認が省かれるのは読むだけのツールに限られます。
  画面の操作(タップ・入力)も書き込みとして承認を求められるので、探索のたびに数十回の承認が必要になります。
- **各ツールは MCP の annotations で性質を宣言します。** この宣言をもとに承認の要否を決めるクライアントでは、宣言どおりに
  扱われます。

  | 宣言 | ツール |
  |---|---|
  | 読むだけ(`readOnlyHint: true`) | `ft_status`・`ft_list_devices`・`ft_list_apps`・`ft_list_projects`・`ft_snapshot`・`ft_screenshot`・`ft_logs`・`ft_results`・`ft_run_status`・`ft_dsl_commands`・`ft_doctor`・`ft_draft_scenario` |
  | デバイスの画面やアプリの状態を変える | タップ・入力・スワイプ・`ft_set_picker_value` / `ft_set_slider_value` などの操作、`ft_launch`・`ft_terminate`・`ft_open_url`・`ft_batch`、`ft_capture_element`(プロジェクトへ学習用画像を書く) |
  | このセッション自身の使用中の記録と記憶だけを変える(`readOnlyHint: false`・`destructiveHint: false`) | `ft_release_device` |
  | 取り返しがつかない(`destructiveHint: true`) | `ft_clear_app_data`・`ft_install`・`ft_stop_run` |
  | プロジェクトのコードを実行する(`destructiveHint: true`・`openWorldHint: true`) | `ft_list_scenarios`・`ft_dry_run`・`ft_run_scenario`・`ft_start_run`・`ft_services` |
- **他の人から受け取ったシナリオは、中身を確認してから実行してください。** サンドボックスはホストを守りますが、
  [注意事項と制限事項](../../security/limitations_ja.md)に挙げたものと、テスト対象のアプリやアカウントへの操作(削除・購入など)は防げません。
- **`ft_start_run` の `runner` は、登録済みのマシン名と `local` だけを受け付けます。** `user@host` のように
  宛先を直接書くと拒否します(シナリオとプロファイルを、利用者が登録していないマシンへ送らないため)。
  マシンは `fleetest remote machines add` で登録します。CLI の `fleetest run --runner` では、宛先を直接書くこともできます。
- `ft_stop_run` / `ft_run_status` が扱うのは、そのサーバーが `ft_start_run` で起動した実行だけです。
- `ft_start_run` は決まったコマンド(`fleetest run`)に、検査した引数を配列で渡します(シェルを通さないので、
  引数に任意のコマンドを紛れ込ませることはできません)。`profile`・`runner`・`scenario`・`folder` の値が `-` で始まると拒否します
  (`fleetest run` のオプションとして解釈され、上の `runner` の制限を回避できてしまうためです)。
- `ft_services` も同じです。決まったコマンド(`fleetest services`)に、検査した引数を配列で渡し、`-` で始まる `profile`・`project`・`androidSerials` の値は拒否します。

## 構造化出力(明示的に有効にしたときだけ)

サーバーの環境(MCP の登録の `env`)に `FT_MCP_STRUCTURED_CONTENT=1` を設定すると、`ft_run_scenario`・
`ft_dry_run`・`ft_list_scenarios` が `structuredContent`(シナリオごとの成否とレポートのパス、または
シナリオの一覧を JSON にしたもの)も返します。これを返すのは、クライアントが MCP 2025-06-18 以降の版で接続したときだけ
です。**Claude Code では有効にしないでください。** Claude Code は `structuredContent` があると
それだけをモデルに渡すため、本文に書かれた注記と失敗時のスクリーンショットが届かなくなります。

### Link
- [index](../../index_ja.md)
