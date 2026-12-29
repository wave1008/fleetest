# 用語集

[in English](glossary.md)

fleetest 固有の用語を五十音順に並べています。英字で始まる語は、読みに従って並べています。各語の説明の末尾に、詳しい説明があるページへのリンクを付けています。

## 用語

- **アプリプロファイル** — テスト対象のアプリ(bundle ID / パッケージ名、ビルド成果物のパス)を記述する設定です。`profiles/apps/<name>.json` に置きます。 詳しくは [プロファイル(アプリ / 実行)](../reference/project/profiles_ja.md)。
- **FM(Foundation Models)** — Apple のオンデバイスの言語モデルです。macOS 26 以降で使えます(有効にする方法は環境のページを参照してください)。ただし、画像を渡す機能(`screenLooksLike` と、テキストの可視性検証のうち FM を使う段階)には macOS 27 以降が必要です。オンデバイス OCR も macOS 27 以降で使えますが、消した欄に文字が残っていないかの確認だけは macOS 26 でも行います。`draft-from-testbase` の構造化はテキストだけを扱うので、macOS 26 で動きます。使うのはオンデバイスのモデルだけで、画面の情報は Mac の外に出ません。 詳しくは [環境](environments_ja.md)。
- **MCP サーバー(ft_*)** — デバイス操作・シナリオ実行・シナリオ作成を `ft_*` ツールとして公開する stdio の MCP サーバー(`fleetest-mcp`)です。AIアシスタントは、これを使って CLI や VSCode 拡張と同じ機能を人の代わりに呼び出せます。 詳しくは [MCP サーバー](../reference/tools/mcp_server_ja.md)。
- **仮想デバイス** — Simulator(iOS)と Emulator(Android)の総称です。実機とは区別します。 詳しくは [フリートの考え方](../fleet/concepts_ja.md)。
- **型付きセレクタ(Sel)** — セレクタ記法を型で書けるようにしたものです(例: `.id("login_btn").or(.text("ログイン"))`)。文字列のセレクタと併用でき、綴りの誤りをコンパイル時に検出できます。 詳しくは [型付きセレクタ(Sel)](../reference/selector/typed_selector_ja.md)。
- **結果 JSON** — `results/runs/<YYYY-MM>/<runID>/` に保存される機械可読な実行記録です。run 全体の記録は `run.json`、シナリオ1本ごとの記録は `scenarios/<シナリオID>.json` で、CI のゲート判定やダッシュボードの情報源になります。 詳しくは [テスト結果ファイル](../reference/testclass/test_result_files_ja.md)。
- **コンテナ** — 要素を囲むスクロール領域(リスト・スクロールビューなど)です。fleetest は画面のツリーからコンテナを推測し、要素が見切れているかの判定や、タップする座標の補正に使います(コンテナの推測)。補正によってかえって正しく動かない画面では、`containerInference: false` などで無効にできます。 詳しくは [スクロール](../reference/commands/scroll_ja.md)。
- **サービス(compose.yaml)** — テスト対象のアプリが依存する DB・API・スタブサーバーなどです。`scripts/compose.yaml` に宣言すると、fleetest が run ごとに起動し、run が終わると停止します。探索のために使うときは、`fleetest services up` で手動で起動します。 詳しくは [アプリが依存するサービス(compose.yaml)](../reference/writing/services_ja.md)。
- **作業フォルダ** — `TestProjects/` があるフォルダです。fleetest を使う人が自分で用意するフォルダで、fleetest のクローンは既定ではその隣に置きます。 詳しくは [クイックスタート](../quick-start_ja.md)。
- **サンドボックス(Seatbelt)** — シナリオを実行する環境を制限する macOS の仕組み(Seatbelt)です。シナリオは常にこの中で実行され、秘密情報の読み取り・任意の書き込み・許可していない宛先への通信などを OS が拒否します。デバイス操作と外部への通信は、サンドボックスの外で動く fleetest 本体が代行・中継します。 詳しくは [サンドボックスの動作を確認し、必要なアクセスを許可する](../security/sandbox_ja.md)。
- **シーン(CAE)** — シナリオの中の場面を表す単位で、`scene(n, "題")` と書きます。その中を `condition`(前提)・`action`(操作)・`expectation`(検証)の3層で構成します(CAE)。番号と題はレポートの見出しになります。 詳しくは [テストコードの構造](../reference/testclass/testcode_structure_ja.md)。
- **JUnit** — `fleetest run --junit <パス>` で追加で出力できる JUnit XML 形式のレポートです。JUnit XML を読み込める CI システムでテスト結果を扱うために使います。 詳しくは [CI で実行する](../in_action/ci_ja.md)。
- **自己修復** — セレクタに一致する要素が見つからなくなったときに、代わりの要素を探す仕組みです。直前に見つかった要素の型とラベルを記録した「ロケータのフィンガープリント」に、今の画面でちょうど1件だけ一致する要素があれば、その要素を使います。FM は使いません。修復したセレクタは、実行の終わりにシナリオのソースへ自動で書き戻されます(git で差分を確認してからコミットしてください)。 詳しくは [自己修復](../reference/running/self_healing_ja.md)。
- **実機** — 物理端末(本物の iPhone / Android)だけを指す語です。Simulator・Emulator は含みません(これらは「仮想デバイス」と呼びます)。実行プロファイルには `"kind": "physical"` と端末の識別子を書きます。 詳しくは [実機を追加する](../fleet/adding_physical_devices_ja.md)。
- **実行プロファイル** — どのアプリを、どのデバイスで、どんな実行時設定で実行するかを決める設定です。デバイスごとに、そのデバイスがあるマシンも指定します。`profiles/runs/<name>.json` に置きます。 詳しくは [実行プロファイルの設定項目](../reference/project/run_profile_ja.md)。
- **シナリオ** — AIアシスタントが書く Swift のファイルです(1つのファイルに複数のテストを書けます)。個々のテスト(`@Test` メソッド)を指すこともあります。実行時のシナリオ ID は `クラス名.メソッド名` です。 詳しくは [テストクラスの作成](../reference/testclass/creating_testclass_ja.md)。
- **スキル** — 導入・プロファイル設定・シナリオ作成などを自動化する Claude Code のスキルです。インストーラが作業フォルダの `.claude/skills/` へコピーし、`/fleetest-scenario` のように名前で呼び出します。 詳しくは [Claude Code のスキル](../reference/tools/claude_code_skills_ja.md)。
- **スナップショット** — 今の画面のアクセシビリティツリーです。シナリオを書くときは、スナップショットから実際の id やラベルを調べてセレクタに使います(MCP の `ft_snapshot`、CLI の `fleetest snapshot`)。 詳しくは [MCP サーバー](../reference/tools/mcp_server_ja.md)。
- **整定(settle)** — 操作のあとに画面の遷移が落ち着くのを待つことです。ドライバの中で自動で行うので、固定時間の `wait()` を書く必要はありません。明示的に待つための `waitForSettle` もあります。 詳しくは [wait, waitForDisplay, waitForClose, waitForSettle](../reference/commands/wait_ja.md)。
- **セレクタ** — 画面の要素を1つの文字列で指定する記法です。`#login_btn`(accessibility id)・`ログイン`(ラベル)・`.button[2]`(型と順番)を、`&&`(かつ)・`||`(または)・`>>`(スコープ)で組み合わせます。 詳しくは [セレクタ式](../reference/selector/selector_expression_ja.md)。
- **相対セレクタ** — 基準の要素からの位置関係で対象の要素を指定するセレクタです(例: `通知:rightSwitch`)。対象自身に id や確実なラベルが無い画面で使います。基準の要素を先に書きます。 詳しくは [相対セレクタとスコープ](../reference/selector/relative_selector_ja.md)。
- **テキストの可視性検証** — ツリーでセレクタに一致した要素について、その文字が画面に実際に描かれているかをスクリーンショットで確認し、見えていなければ失敗にする検証です。OCR と FM を組み合わせて判定します。 詳しくは [テキストの可視性検証の判定](../reference/testclass/text_visibility_check_ja.md)。
- **テストクラス** — `@TestClass` を付けたクラスで、`@Test` メソッドが1つ以上あります。シナリオのファイルには、このテストクラスを書きます。 詳しくは [テストクラスの作成](../reference/testclass/creating_testclass_ja.md)。
- **テストプロジェクト** — 1つのアプリに対するシナリオ・プロファイル・レポートをまとめる単位です。`TestProjects/<name>/` に置きます。 詳しくは [テストプロジェクトの作成](../reference/project/creating_project_ja.md)。
- **テストベース** — シナリオの根拠にする仕様・テスト観点・参考資料を Markdown で書いたファイルです。`TestProjects/<プロジェクト>/docs/testbases/` に置くと、`fleetest draft-from-testbase` でシナリオの下書き(`@Draft` 付き)を作れます。 詳しくは [テストベースとシナリオの下書き](../reference/running/testbases_ja.md)。
- **デバイスモニター** — デバイスの画面と状態を確認するための、VSCode 拡張のタブです。上から順に、ラインビュー(デバイスのタイルを並べた表示)・グリッドビュー(選択したデバイスの拡大表示)・実行ログビュー(選択したデバイスの実行ログ)の3つの常設のペインに分かれます。グリッドビューと実行ログビューに表示されるのは、ラインビューで選択したデバイスだけです。 詳しくは [VSCode 拡張](../reference/tools/vscode_extension_ja.md)。
- **dry-run** — デバイスも FM も使わずに、シナリオのステップを列挙して検証する実行方法です(`fleetest run --dry-run`)。セレクタの構文誤りやアサーションの無い `expectation` などを数秒で見つけます。 詳しくは [dry-run](../reference/running/dry_run_ja.md)。
- **フィンガープリント照合(ロケータのフィンガープリント)** — セレクタで要素が見つからなくなったとき、直前に見つかった要素の型とラベル(ロケータのフィンガープリント)を使って、今の画面から要素を探し直すことです。ちょうど1件だけ一致したときに限り、その要素を使います。自己修復で行うのはこの照合だけで、FM は使いません。 詳しくは [自己修復](../reference/running/self_healing_ja.md)。
- **hooks(run-setup.sh / run-teardown.sh)** — run の前後に実行するスクリプトです。ワークスペースの `scripts/` に置きます。`run-setup.sh` はサービスの起動完了を待ってから実行され、`run-teardown.sh` は run の後に実行されます。異常終了した run の後処理が残っているときは、`fleetest hooks reap` で実行します。 詳しくは [アプリが依存するサービス(compose.yaml)](../reference/writing/services_ja.md)。
- **フリート** — テストを実行するデバイス(仮想デバイスと実機)の集まりです。手元の Mac やリモートの Mac のデバイスを追加して増強できます。マシンと実行プロファイルの組を並べた「フリート定義」(`profiles/fleets/<名前>.json`)を `--fleet` で指定することもできます。 詳しくは [フリートの考え方](../fleet/concepts_ja.md)。
- **ブリッジ** — fleetest とデバイスをつなぐ、デバイス側で常駐するプログラムです。iOS には、XCUITest のランナーと、アプリの中に注入する in-app の2種類があります。Android では、デバイス上の常駐サーバーです。`fleetest bridge up` / `down` / `status` で起動・停止・状態の確認をします。 詳しくは [CLI リファレンス](../reference/tools/cli_ja.md)。
- **保持容量** — 録画・レポート・ログなどを保存しておく量の、カテゴリごとの上限です。使用量が上限の 90% を超えたカテゴリでは、90% になるまで古いものから削除します。結果の JSON は削除されません。上限はこの Mac の設定で決まります。`fleetest clean` で手動で削除することもできます。 詳しくは [長く使うためのメンテナンス](../in_action/maintenance_ja.md)。
- **マシン設定** — この Mac の `~/.config/fleetest/config.json` に書く設定です。サンドボックスの許可・サービスのランタイム・保持容量など、その Mac を使う人が決める項目を書きます。プロジェクトや実行プロファイルから制限を緩めることはできません。 詳しくは [マシン設定(config.json)](../reference/project/machine_settings_ja.md)。
- **マシン名** — ランナー機を手元の Mac に登録するときに付ける名前(例: `M1Max`)です。プロファイルにはホスト名や IP アドレスではなくこの名前を書きます。手元の Mac の名前は `local` です。`fleetest remote machines add` で登録します。 詳しくは [Mac を追加する](../fleet/adding_mac_ja.md)。
- **モード** — iOS で画面の読み取りと操作に使うブリッジの構成です。`inapp-boost`(既定)と `xcuitest` があります。`inapp-boost` は XCUITest ブリッジに in-app ブリッジを足したハイブリッド構成で、in-app ブリッジで実行できる操作は in-app ブリッジで高速に実行し、できない操作は XCUITest ブリッジで実行します。`xcuitest` は汎用の XCUITest ブリッジだけを使います。iOS の実機でも、アプリが**開発署名**(デバッグ可能)なら inapp-boost モードを使えます。そうでなければ、自動で xcuitest モードに切り替わります。Android では、モードの選択肢はありません。 詳しくは [実行プロファイルの設定項目](../reference/project/run_profile_ja.md)。
- **ライブ操作** — デバイスモニターで1台だけ選択したときに、グリッドビューに表示されたデバイスの画面をマウスで直接操作する機能です(クリックでタップ、ドラッグでスワイプ)。 詳しくは [VSCode で見る](../tutorial/watching_in_vscode_ja.md)。
- **run** — `fleetest run` などでシナリオをまとめて実行したときの、1回分の実行を指します。runID が付き、結果が `results/` に記録されます。 詳しくは [シナリオの実行](../reference/running/running_scenarios_ja.md)。
- **ランナー機** — テストの実行に使う、手元とは別の Mac です。手元の Mac から SSH でログインできれば、同じ LAN になくても構いません。ランナー機は、ログインしたままの状態にしておきます。 詳しくは [フリートの考え方](../fleet/concepts_ja.md)。
- **レーン** — run の中で、実行プロファイルのデバイス1台分に当たる実行の流れです(ワーカーと同じ単位)。 詳しくは [並列実行](../reference/running/parallel_execution_ja.md)。
- **レスポンス計測** — 実機で既存のシナリオを実行しながら、画面を動かす操作ごとに応答時間を測る機能です。測るのは「最初のフレームまで」と「操作可能まで」の2つです。「最初のフレームまで」は、入力を注入してから、アプリが最初のフレームを表示するまでの時間です。「操作可能まで」は、入力を注入してから、次に操作する要素が見つかり、有効で、他の要素に覆われておらず、動きも止まった状態になるまでの時間です。実行プロファイルの `responseMeasurement: true` で有効になります。 詳しくは [レスポンス計測](../reference/running/response_measurement_ja.md)。
- **レポート** — シナリオを実行するたびに、成否にかかわらず `reports/scenario-*.md` に出力される Markdown ファイルです。`scene → condition/action/expectation → ステップ` の階層、失敗時の要素一覧とスクリーンショット、セレクタの修正提案を含みます。 詳しくは [テスト結果ファイル](../reference/testclass/test_result_files_ja.md)。
- **ワーカー** — run の中でシナリオの実行を担当する単位です。実行プロファイルのデバイス1台が1ワーカーになり、シナリオは各ワーカーに分配されます。並列数は、ワーカーの数(実際に使うデバイスとして解決された台数)です。 詳しくは [並列実行](../reference/running/parallel_execution_ja.md)。
- **ワークスペース(workspace)** — テストプロジェクトの `workspace/` フォルダです。実行のために用意したアプリの一式、compose.yaml、データを置きます。VSCode のワークスペースとは別のものです。

## コマンドのオプション

[CLI リファレンス](../reference/tools/cli_ja.md)のオプションのうち、実行先のマシンやシナリオの分配に関わるものです。

- **`--fleet`** — フリート定義(マシンと実行プロファイルの組の一覧)を指定して、複数のマシンで同時に実行します。`--split` を付けると、同じシナリオを全マシンで実行する代わりに、シナリオを各マシンに振り分けます。 詳しくは [リモート実行](../fleet/remote_runners_ja.md)。
- **`--broadcast`** — 選んだシナリオを分配せずに、実行プロファイルの全デバイスで1回ずつ実行します(ウォームアップなどの用途)。`--profile` が必須です。 詳しくは [並列実行](../reference/running/parallel_execution_ja.md)。
- **`--runner`** — `fleetest run` を、登録したマシン名(または `user@host`)で指定したランナー機で実行します。実行プロファイルが必要です。 詳しくは [リモート実行](../fleet/remote_runners_ja.md)。

### Link
- [index](../index_ja.md)
