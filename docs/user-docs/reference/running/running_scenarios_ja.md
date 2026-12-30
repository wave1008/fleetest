# シナリオの実行(fleetest run)

[in English](running_scenarios.md)

`fleetest run` は、Swift DSL のシナリオを、書かれた手順どおりに実行します。シナリオの実行そのものと自己修復(ロケータのフィンガープリント照合)では、FM を呼びません。
FM を呼ぶのは、実行プロファイルの `fmTextVisibilityCheck` / `screenLooksLike` が有効なときだけです(どちらも既定は ON で、オンデバイスの FM だけを使います)。
両方を `false` にすれば、run 中に FM は一切呼ばれません([実行プロファイルの設定項目](../project/run_profile_ja.md))。このページでは CLI オプションを説明します。`--dry-run` は
[dry_run_ja.md](./dry_run_ja.md)、`--set` による自己修復の有効化は
[self_healing_ja.md](./self_healing_ja.md) を参照してください。

## CLI の呼び方

このページで `fleetest` と書いているコマンドは、作業フォルダの隣に fleetest をクローンした既定の構成では
`../fleetest/.build/debug/fleetest` を指します。fleetest のクローンの中で作業している場合は、
`swift run fleetest` でも実行できます。

```bash
../fleetest/.build/debug/fleetest run --profile ios-run
```

## 主なオプション

| オプション | 説明 |
|---|---|
| `--project <project>` | テストプロジェクト名(省略時の解決順は [creating_project_ja.md](../project/creating_project_ja.md) 参照) |
| `--profile <profile>` | 実行プロファイル名(`profiles/runs/<name>.json`)。デバイスとブリッジの準備や、アプリの自動インストールも行う。`--platform`/`--port`/`--serial`/`--app-id` の内容はプロファイルで決まるので、**これらのオプションとは併用できない**(併用すると、無視されるのではなくエラーになる)。`fleetest run` では繰り返して指定でき(`--profile ios-run --profile android-run`)、同じプロジェクトの複数のプロファイルを1回で実行する(マシンへの割り振りは下の `--target` と同じ)。繰り返したときは、`--target` を2つ以上指定したときと同じ制限がある。`fleetest api run` で繰り返すとエラーになる |
| `--scenario <id>` | 実行するシナリオの ID。クラス名だけを書くとそのクラスの全シナリオ、`Class.method` と書くと1本だけを実行する。複数回指定できる。既定は全シナリオ。`@Deleted`/`@Draft` のシナリオは、ID が完全に一致したときだけ実行される |
| `--variant <名前>` | 実行プロファイルの `variants` のうち、この名前のバリアントだけを実行する(複数回指定可。既定は全バリアント)。知らない名前を指定したときや、実行プロファイルに `variants` が無いときは、実行前にエラーになる。`--scenario <クラス名>.S0010@dark` と書くと、シナリオとバリアントの組み合わせを直接指定できる(`<クラス名>@dark` なら、そのクラスの全シナリオをそのバリアントで実行する)。これを `--variant` や `--failed` と併用すると、両方の条件に合う組み合わせだけを実行する。`--variant` には `--profile` が必須で、`--fleet` とは併用できない。`--target` と使うときは、すべてのプロファイルにそのバリアントが書かれている必要がある。[バリアント](../project/run_profile_ja.md#バリアント)参照 |
| `--folder <folder>` | 実行するシナリオフォルダ(`scenarios/` 直下のサブフォルダ)。複数回指定可、`--scenario`/`--failed` と併用可 |
| `--failed` | 前回失敗したシナリオだけを実行する(`variants` があるときは、失敗したシナリオとバリアントの組み合わせだけを再実行する)。結果は実行のたびに `(project, profile)` ごとに `.fleetest/last-results/` へ記録されるので、あるプロファイルで失敗したシナリオが、別のプロファイルで成功したために対象から外れることはない。`--profile` を付けない実行の結果も、別に分けて記録される。`--failed` が参照するのは、今回の実行に指定したプロファイルの記録だけ(`--profile` を付けないときは、`--profile` 無しの実行の記録だけ)。「失敗」とは、そのシナリオの直近の実行が成功しなかったことを指し、**開始できなかったシナリオ**(実行できるワーカーやデバイスが無い、run が中断された、デバイスの準備に失敗した)も含む。別の OS 向けと宣言されているために対象外になったシナリオは含まない |
| `--set <キー>=<値>` | この実行だけ、実行プロファイルのキーを上書きする(複数回指定可。`--profile` が無くても使える。例: `--set heal=true`・`--set defaultTimeout=8`)。使えるキー、値の型、`--profile` が必要なキーなどの規則は[実行プロファイルの設定項目](../project/run_profile_ja.md)を参照 |
| `--dry-run` | デバイスを使わずにステップを検証する([dry_run_ja.md](./dry_run_ja.md)参照) |
| `--report-dir <dir>` | レポート出力先(既定: `TestProjects/<name>/reports`)。`--set reportDir=...` と同時指定できない |
| `--port <port>` | iOS ブリッジのポート(`--profile` を付けないときに使う)。複数回指定すると、そのポートのデバイスで並列に実行する(`--port 8123 --port 8124`。[parallel_execution_ja.md](./parallel_execution_ja.md)参照) |
| `--skip-build` | 実行前の `swift build` をスキップする |
| `--quiet` | サマリだけを出力する(CI・エージェント向け) |
| `--junit <path>` | JUnit XML レポートをこのパスに出力する |
| `--broadcast` | 選択したシナリオを、デバイスに分配せず、実行プロファイルの**全デバイス**で1回ずつ実行する(ウォームアップなどに使う)。`--profile` が必須。結果は `worker` 欄で区別できる([results_analysis_ja.md](./results_analysis_ja.md)参照) |
| `--no-lpt` | LPT 順序付け(過去の実行時間が長い順に実行する)を無効にし、シナリオ ID の順に実行する |
| `--lpt-history-runs <n>` | LPT 順序付けに使う過去の run の数(既定 5) |
| `--runner <runner>` / `--fleet <fleet>` | SSH 経由でランナー機/フリートへディスパッチする([リモート実行](../../fleet/remote_runners_ja.md)参照) |
| `--wait-lock <秒>` | この Mac で別の run が実行中のとき、すぐに失敗にせず、順番を待つ時間の上限(秒) |
| `--force-lock` | 別の run が実行ロック(この Mac のもの、またはランナー機のもの)を取得していても、失敗にせず、そのロックを強制的に取得して実行する。ロックを取得している run が止まったまま動かないときにだけ使う(まだ動いている run に対して使うと、同じデバイスを2つの run が使うことになる)。`--profile`・`--runner`・`--fleet` のどれかが必要で、`--wait-lock` とは併用できない |
| `--remote-timeout <秒>` | ランナー機へのディスパッチ全体の制限時間(既定はシナリオの本数から自動で決まる) |
| `--device <名>` | 実行プロファイルのうち、この名前のデバイスだけで実行する(複数回指定可)。`--broadcast` で使うデバイスを絞るときにも使える |
| `--all-machines` | `--device` で指定した名前のデバイスが複数のマシンにあるとき、失敗にせず、そのすべてのマシンで実行する(`--device` と一緒に使う) |
| `--align` | 1台のリモートのランナーへディスパッチする(`--runner <マシン>`)前に、そのランナーの fleetest のクローンを、このマシンの作業ツリー(`--tool-rev` があればその版)と同じ内容にしてビルドする。`fleetest remote align <ランナー>` と同じ処理を、run と同じコマンドで行う。すでに同じ内容なら何もしない。このマシンがランナーより古いときや、両者の履歴が分岐しているときは、ランナーを変更せずに止まる(この場合に更新が必要なのは、このマシンのほう)。ランナーの状態を読めないときも止まる。`--tool-rev` を付けたときは、版を明示しているのでこの確認を行わない。1台のリモートへのディスパッチでだけ使える。手元の run・`--fleet`・`--target`・複数のマシンにまたがる run で指定するとエラーになる |
| `--tool-rev <rev>` | ランナーの fleetest の版を、作業ツリーではなく、このマシンのクローンにある指定のコミット(例: `HEAD`)と照合する。たとえば、修正前の版を1台のランナーで、修正中の作業ツリーを別のランナーで同時に実行したいときに使う。`fleetest remote align <ランナーB> --tool-rev HEAD` のあとに `fleetest run --runner <ランナーB> --tool-rev HEAD …` を実行する(`--align` を付ければ1つのコマンドで済む)。このオプションを付けても、シナリオは作業ツリーから送られる。使える範囲は `--align` と同じ |
| `--target <プロジェクト>:<プロファイル>` | 複数のプロジェクトやプロファイルを1回でまとめて実行する(繰り返して指定する。例: `--target AppA:ios-run --target AppB:android-run`)。空いたマシンは、自分のデバイスが実行プロファイルに書かれている対象を、次に受け持つ(より速いマシンに任せたほうが早く終わる見込みなら、受け持たずに待つ)。まだ始まっていない対象が無ければ、実行中の対象にシナリオ単位で加わる。各マシンが同時に実行するのは1つの対象だけ。`--project`/`--profile` とは併用できない。対象が2つ以上のとき(`--profile` を繰り返したときも同じ)は、`--broadcast`・`--fleet`・`--runner`・`--dry-run`・`--scenario`・`--folder`・`--failed`・`--port`・`--platform`・`--serial`・`--app-id`・`--device`・`--all-machines` を併用できない。レスポンス計測の実行プロファイルは、複数の対象の1つとしては指定できない。`fleetest api run` では使えない |
| `--platform <ios\|android>` | 対象のプラットフォーム(`--profile` を付けないときに使う。既定 `ios`) |
| `--app-id <bundleID>` | テスト対象のアプリの bundle ID。`--profile` を付けないときだけ必要(付けたときは、実行プロファイルが参照するアプリプロファイルから決まる)。`--set app=...` とは別のもの(実行プロファイルの `app` キーはアプリ**プロファイル名**を指す) |
| `--serial <s>` | Android デバイスの serial(`--profile` を付けないときに使う) |

最新のオプションの一覧は、`fleetest run --help` で確認してください。

## `run-file`

`fleetest run-file <path.swift>...` は、`Package.swift` に**登録していない** `.swift` ファイルを
そのまま実行します(1つ以上指定できます)。プロファイル、レポートの出力先、自己修復には、`--project` で指定した既存のプロジェクトのものを
使います。プロジェクトに追加する前のシナリオを試すときに便利です。`--project`・`--profile`・
`--scenario`・`--set`(例: `--set heal=true`)・`--report-dir`・`--port`・`--app-id`・
`--wait-lock`・`--platform`/`--serial` を使えます。

## exit code と失敗セマンティクス

`fleetest run` は、すべてのシナリオが成功すれば `0`、1つでも失敗すれば `1` を返します。複数のマシンにまたがる実行や、複数の対象をまとめた実行を中断(Ctrl-C)して、実行していないシナリオや対象が残ったときは `130` を返します。最初のシナリオが始まる前(他の実行が終わるのを待っている間、デバイスの準備中、ビルド中)に中断したときも `130` です。ランナー機に ssh で接続できず、そのマシンでの実行を始められなかったときは `122` を返します。ランナー機の fleetest が手元のものとそろっていないなどの理由で実行を始めなかったときは `125` を返します。複数のマシンにまたがる実行では、他のマシンがすべて成功していても同じです。

シナリオの中でコマンドが
失敗すると、**そのシナリオの以降のステップはすべて中断**されます(残りの scene とステップは
スキップされます)。`afterEach()` だけは失敗した後も実行されます。失敗したときの動作の詳細は
[testcode_structure_ja.md](../testclass/testcode_structure_ja.md) を参照してください。

## Android

同じコマンドに `--platform android` を付けるか、実行プロファイルに Emulator の `name` を
書くだけで、Emulator/実機でテストを実行できます。個別のセットアップは不要です
(端末に常駐するブリッジ `AndroidRunner` が、最初の操作のときに自動でインストール・起動されます)。

```bash
fleetest run --platform android --app-id <パッケージ名>
```

`--profile` を付けないときは `--app-id` でアプリを指定します(どちらも無ければ、実行前にエラーになります)。

## デバイス・ブリッジの管理

| コマンド | 説明 |
|---|---|
| `fleetest devices up` | すべての実行プロファイルに書かれているデバイスを起動する(`--profile` を付けるとそのプロファイルのデバイスだけ)。対象はこの Mac だけ |
| `fleetest devices down` | すべてのブリッジを停止し、**すべての** Simulator / Emulator を終了する。実行プロファイルに書いていないもの(Xcode で使っているものなど)も対象になる。この Mac に加えて、登録済みのランナー機のデバイスとブリッジも SSH 経由で停止する。`--profile` を付けると、この Mac のそのプロファイルのデバイスだけを停止する。run がデバイスを使っている間は実行できない(`--force` を参照) |
| `fleetest bridge up` / `bridge down` / `bridge status` | 常駐ブリッジ(iOS: XCUITest ランナー / Android: 端末常駐サーバー)を管理する |

### Link
- [index](../../index_ja.md)
