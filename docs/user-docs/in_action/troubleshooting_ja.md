# トラブルシューティング

[in English](troubleshooting.md)

このページの `fleetest` は、作業フォルダで `../fleetest/.build/debug/fleetest` と読み替えてください([呼び方](../reference/tools/cli_ja.md#呼び方))。

よくある問題と対処法をまとめています。次の分野については、それぞれのページにも対処法があります。

- サンドボックス(権限のエラー・`403`)→ [注意事項と制限事項](../security/limitations_ja.md)の「うまく動かないとき」
- リモート実行 → [Mac を追加する](../fleet/adding_mac_ja.md)の「うまくいかないとき」
- 実機 → [実機を追加する](../fleet/adding_physical_devices_ja.md)の「うまくいかないとき」
- アプリが依存するサーバー(起動しない・商品が出ない)→ [アプリが依存するサービス](../reference/writing/services_ja.md)の「run が途中で異常終了したとき」

| 症状 | 確認 | 対処 |
|---|---|---|
| サンプルアプリに商品が出ない / `services up` が失敗する | `fleetest services status`・`results/runs/<月>/<runID>/services/<service>.log` | `container ls` が失敗する場合は、`container system start` を実行します。`container system status` は、apiserver が launchd の user ドメインに登録されていると、動いていても「not registered」と表示します。そのときの直し方は、`services up` の警告かエラーに出ます。prepare.sh が `run this in your fleetest work folder` と表示して止まる場合は、作業フォルダ(Package.swift のあるフォルダ)で実行します |
| オンデバイスモデルが利用不可 | システム設定で Apple Intelligence が有効か | Apple Intelligence を有効にします。macOS 27+ で、システム設定 → Siri で Siri をオンにします(Siri が Apple Intelligence を使います)。利用できない理由は `fleetest doctor` が表示します。`availability` が available のまま、すべての呼び出しが失敗することもあります(OS 更新の直後などに起きた例があります)。実際に推論する `fleetest doctor --fm-only` で確認してください。止まった FM は数分で復旧することもありますが、`--fm-only` が失敗し続けるなら Mac を再起動します([長く使うためのメンテナンス](maintenance_ja.md))。FM は experimental です。FM が無いと使えないのは `screenLooksLike` と[テキストの可視性検証](../reference/testclass/text_visibility_check_ja.md)だけです。自己修復(ロケータのフィンガープリント照合。FM を使いません)を含め、他の機能は FM が無くても動きます |
| OCR(Vision)が止まっている | `fleetest doctor` に「read nothing from the built-in test image」と出ていないか(`fleetest doctor` は OCR(Vision)も実際に呼び出して確認します) | 止まっている間は、文中リンクのタップ、入力した文字の画面からの読み取り、テキストの可視性検証の OCR による判定が失敗します。Mac を再起動して復旧した例があります。AIアシスタントのシェルのサンドボックスの中では、正常な Mac でも OCR が何も読み取れないことがあります。そのため、サンドボックスの中で実行した `fleetest doctor` は、❌ ではなく ⚠️ `not checked — this doctor runs inside a sandbox` と表示します(オンデバイスモデルの2行も、サンドボックスの中から確認できないときは同じく ⚠️ `not checked` になります)。その場合はサンドボックスの外で実行し直してください(再起動は必要ありません) |
| run の後も `fleetest api fm-serve` が残っている | アクティビティモニタ / `ps` | 正常です。オンデバイスモデルの呼び出しはこの1つのプロセスにまとめ、呼び出しの合間もモデルを読み込んだままにしています(使うたびに読み込み直すと、そのときにモデルが止まることがあるためです)。どこからも使われないまま 30 分経つと自動で終了し、次の run でまた起動します。今すぐ止めたいときは `pkill -f "fleetest api fm-serve"` を実行します(止めても次の run が起動し直すだけなので、問題ありません)。VSCode 拡張のモニターを開いている間は、モデルが動いているかを毎分確認するので、このプロセスは終了しません |
| ドライバに接続できない | iOS: ブリッジが起動しているか。Android: `adb devices` にデバイスが見えているか | iOS: 先に `fleetest bridge up` を実行します(ログは `.fleetest/bridge-<ポート>.log` です。前の3回分は `.prev.log`・`.prev2.log`・`.prev3.log` に残ります)。Android: デバイス/Emulator を接続し直して、`adb devices` に表示されるようにします |
| iOS の Simulator を止めても、すぐにまた起動する(1分ほどで止まることもある) | Simulator.app のメニューや `xcrun simctl shutdown` で止めていないか | 次の run で再利用するため、run の後もデバイスには XCUITest ブリッジが残っています。fleetest の外から Simulator を止めると、そのブリッジが Simulator を起動し直します。デバイスモニターの「停止」/「全て終了」か `fleetest devices down --profile <実行プロファイル>` で止めてください。先にブリッジを止めてから Simulator を止めます |
| fleetest が起動直後に `dyld[…]: Symbol not found` / `Library not loaded` で異常終了する | macOS を更新したのに Xcode が古いままではないか(`fleetest doctor` が起動できる場合は、macOS と SDK の版が表示されます) | Xcode を macOS と同じ世代にそろえ、fleetest のクローンと作業フォルダの `.build` を削除して、`bash <TOOL_ROOT>/Scripts/update.sh --force` を実行します([長く使うためのメンテナンス](maintenance_ja.md)) |
| 更新しても版が変わらない・何度更新しても「更新があります」と出る | OUTPUT パネルの `fleetest` か `<作業フォルダ>/.fleetest/install-*.log` に `❌ The update did not take effect` や `[warn]` の行が無いか | `git -C <TOOL_ROOT> fetch --tags --force origin` を実行してから、もう一度更新します([更新](../update_ja.md)) |
| コンパイルエラーでシナリオが実行できない | `swift build --product fleetest-scenarios-<プロジェクト名>` を実行してエラーを読む | 表示されたエラーを修正します。`fleetest draft-from-testbase` が生成した下書きがコンパイルできない場合は、プロジェクト全体が止まらないように、下書きが自動で `scenarios/_disabled/` に隔離されます |
| コンパイルエラー `var '…' is not concurrency-safe because it is nonisolated global shared mutable state` | ファイル直下(クラスの外)に `var` を書いていないか | シナリオは Swift 6 でビルドされるので、ファイル直下の `var` はエラーになります。変更しない値は `let` にします。**`var` を使ってテストの間で値を受け渡すことはできません**(各 `@Test` は別のプロセスで動くので、値は引き継がれません)。同じ run のテスト間で値を渡すなら `writeRunMemo` / `readRunMemo` を使います(`writeMemo` / `readMemo` が使えるのは1つのテスト関数の中だけです)。固定のテストデータなら `data()` を使います([テストデータ・アカウント](../reference/commands/dataset_ja.md))。1つのテストの中だけで使う値は、関数の中に `var` で書きます |
| プロジェクトが認識されない(手動コピーや `git pull` の後) | `fleetest project list` が未登録のプロジェクトを警告していないか | `fleetest project sync` で `Package.swift` のマーカー区間を再生成します |
| 「デバイスが見つからない」/デバイスが警告なしにスキップされる | 実行プロファイルの `devices` にそのデバイスが書かれているか(`machine`/`name` は正しいか) | `fleetest profile list` でどのデバイスに解決されたかを確認するか、`fleetest profile setup --auto-device` で登録します |
| Android の snapshot が遅い | `fleetest bridge status --platform android` と `fleetest doctor` で、ブリッジの導入・起動状況を確認する | `fleetest bridge up --platform android` で常駐ブリッジを強制的にセットアップし直します |
| Android で日本語(非 ASCII)の文字を入力できない | ブリッジは通常 `ACTION_SET_TEXT` で入力するので、IME の切り替えは不要 | `fleetest doctor` でブリッジの導入状況を確認します。多くの場合、ブリッジを導入し直すと(`fleetest bridge up --platform android`)解消します |

これで解決しない場合は AIアシスタントに相談してください。AIアシスタントは、ブリッジのログ・実行ログ・失敗レポートを直接読んで調査できます。

### 不具合を報告するとき

fleetest の開発者へ不具合を報告するときは `fleetest doctor --bundle fleetest-diag.zip` を実行し、できた zip を
添付してください。zip には、ブリッジ/install/cleanup/Emulator の各ログ、直近の run の結果、
ツールと OS の版、`fleetest doctor --roots-only` / `--fm-only` の結果がまとめて入ります。
run の結果にはシナリオごとの実行ログも含まれます。対象は `--project` で指定したプロジェクト(省略時は既定のプロジェクト)で、件数は `--runs` で変えられます(既定3件)。
このコマンドがブリッジを止めたり起動し直したりすることはなく、どこかへ送信することもありません。
**zip にはアプリの画面の文字(ステップの説明・要素一覧)が含まれることがある**ので、共有する前に
中身を確認してください。

報告先は GitHub の Issues(<https://github.com/wave1008/fleetest/issues>)です。

### Link
- [index](../index_ja.md)
