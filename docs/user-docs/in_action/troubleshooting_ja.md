# トラブルシューティング

[in English](troubleshooting.md)

このページの `fleetest` は、作業フォルダで `../fleetest/.build/debug/fleetest` と読み替えてください([呼び方](../reference/tools/cli_ja.md#呼び方))。

よくある問題と対処法です。次の領域は、それぞれのページにも「うまくいかないとき」があります。

- サンドボックス(権限のエラー・`403`)→ [注意事項と制限事項](../security/limitations_ja.md)の「うまく動かないとき」
- リモート実行 → [Mac を追加する](../fleet/adding_mac_ja.md)の「うまくいかないとき」
- 実機 → [実機を追加する](../fleet/adding_physical_devices_ja.md)の「うまくいかないとき」
- アプリが依存するサーバー(起きない・商品が出ない)→ [アプリが依存するサービス](../reference/writing/services_ja.md)の「途中で死んだら」

| 症状 | 確認 | 対処 |
|---|---|---|
| サンプルアプリに商品が出ない / `services up` が失敗する | `fleetest services status`・`results/runs/<月>/<runID>/services/<service>.log` | `container ls` が失敗すれば `container system start`(`container system status` は apiserver が launchd の user ドメインに登録されると、動いていても「not registered」と答える。そのときの直し方は `services up` の警告かエラーに出る)。prepare.sh が `run this in your fleetest work folder` で止まるときは、作業フォルダ(Package.swift のある所)で実行する |
| オンデバイスモデルが利用不可 | システム設定で Apple Intelligence が有効か | 有効化する(macOS 27+ で、システム設定 → Siri で Siri をオン(Siri が Apple Intelligence を使います)。`fleetest doctor` が利用不可の理由を表示します)。`availability` が available のまま全呼び出しが失敗することがある(OS 更新の直後などに起きた)ので、実際に推論する `fleetest doctor --fm-only` で確認する。止まった FM は数分で戻ることもありますが、`--fm-only` が失敗し続けるなら Mac を再起動する([長く使うためのメンテナンス](maintenance_ja.md))。FM は experimental。これがブロックするのは `screenLooksLike`・[テキストの可視性検証](../reference/testclass/text_visibility_check_ja.md)だけで、自己修復(ロケータのフィンガープリント照合。FM を使いません)を含め他は無くても動きます |
| OCR(Vision)が止まっている | `fleetest doctor` が OCR(Vision)も実際に呼んで確認し、「read nothing from the built-in test image」と出る | 止まっている間は、文中リンクのタップ・打鍵の読み返し・テキストの可視性検証の OCR 段が失敗します。Mac を再起動すると戻ったことがあります。AIアシスタントのシェルのサンドボックスの中で `fleetest doctor` を実行すると、正常な Mac でも OCR が何も読めないことがあるので ❌ ではなく ⚠️ `not checked — this doctor runs inside a sandbox` と出ます(オンデバイスモデルの2行も、中から確認できないときは同じく ⚠️ `not checked` になります)。その場合はサンドボックスの外で実行し直してください(再起動は必要ありません) |
| run の後も `fleetest api fm-serve` が残っている | アクティビティモニタ / `ps` | 正常です。オンデバイスモデルを呼ぶ処理を1つのプロセスに集め、呼び出しの合間もモデルを載せたままにしています(使うたびに載せ直すと、その瞬間にモデルが止まることがあるため)。どこからも使われないまま 30 分経つと自動で終わり、次の run がまた起動します。今すぐ止めたいときは `pkill -f "fleetest api fm-serve"`(止めても次の run が起動し直すだけで、害はありません)。VSCode 拡張のモニターを開いている間はモデルの死活を毎分確認するので終わりません |
| ドライバに接続できない | iOS: ブリッジが起動しているか。Android: `adb devices` にデバイスが見えているか | iOS: 先に `fleetest bridge up` を実行する(ログは `.fleetest/bridge-<ポート>.log`。前の3回分は `.prev.log`・`.prev2.log`・`.prev3.log` に残る)。Android: デバイス/Emulator を繋ぎ直して `adb devices` に出るようにする |
| iOS の Simulator を止めても、すぐに起動し直す(1分ほどで止まることもある) | Simulator.app のメニューや `xcrun simctl shutdown` で止めていないか | run の後もデバイスには XCUITest ブリッジが残っていて(次の run で使い回すため)、fleetest の外から Simulator を止めると、そのブリッジが Simulator を起動し直します。デバイスモニターの「停止」/「全て終了」か `fleetest devices down --profile <実行プロファイル>` で止めると、ブリッジを止めてから Simulator を止めます |
| fleetest が起動直後に `dyld[…]: Symbol not found` / `Library not loaded` で落ちる | macOS を更新したのに Xcode が古いままではないか(`fleetest doctor` が起動できるなら、macOS と SDK の版を表示します) | Xcode を macOS と同じ世代にそろえ、fleetest のクローンと作業フォルダの `.build` を消して `bash <TOOL_ROOT>/Scripts/update.sh --force` を実行する([長く使うためのメンテナンス](maintenance_ja.md)) |
| 更新しても版が変わらない・何度更新しても「更新があります」と出る | OUTPUT パネルの `fleetest` か `<作業フォルダ>/.fleetest/install-*.log` に `❌ The update did not take effect` や `[warn]` の行が無いか | `git -C <TOOL_ROOT> fetch --tags --force origin` を実行してから、もう一度更新する([更新](../update_ja.md)) |
| コンパイルエラーでシナリオが実行できない | `swift build --product fleetest-scenarios-<プロジェクト名>` を実行してエラーを読む | 表示されたエラーを修正する。`fleetest draft-from-testbase` が生成した下書きがコンパイルできない場合は、プロジェクト全体を止めず自動で `scenarios/_disabled/` に隔離されます |
| コンパイルエラー `var '…' is not concurrency-safe because it is nonisolated global shared mutable state` | ファイル直下(クラスの外)に `var` を書いていないか | シナリオは Swift 6 でビルドされるので、ファイル直下の `var` はエラーになります。変えない値は `let` にします。**テストの間で値を受け渡したいなら `var` では実現できません**(各 `@Test` は別のプロセスで動くので、値は持ち越されません)。同じ run のテスト間で渡すなら `writeRunMemo` / `readRunMemo`(`writeMemo` / `readMemo` はテスト関数の中だけ)、固定のテストデータなら `data()`([テストデータ・アカウント](../reference/commands/dataset_ja.md))を使います。1つのテストの中だけで使う値は、関数の中に `var` を書きます |
| プロジェクトが認識されない(手動コピーや `git pull` の後) | `fleetest project list` が未登録のプロジェクトを警告していないか | `fleetest project sync` で `Package.swift` のマーカー区間を再生成する |
| 「デバイスが見つからない」/デバイスが警告なしにスキップされる | 実行プロファイルの `devices` にそのデバイスが載っているか(`machine`/`name` は正しいか) | `fleetest profile list` で解決結果を確認するか、`fleetest profile setup --auto-device` で登録する |
| Android の snapshot が遅い | `fleetest bridge status --platform android` と `fleetest doctor` でブリッジの導入・起動状況を確認 | `fleetest bridge up --platform android` で常駐ブリッジを強制的に再セットアップする |
| Android で日本語(非 ASCII)入力が入らない | ブリッジは通常 `ACTION_SET_TEXT` で入力するため IME 切替は不要 | `fleetest doctor` でブリッジの導入状況を確認する。ブリッジの再導入(`fleetest bridge up --platform android`)で解消することが多い |

これで解決しない場合は AIアシスタントに相談してください。ブリッジ・実行ログや失敗レポートを直接読んで調査できます。

### 不具合を報告するとき

fleetest の開発者へ不具合を報告するときは `fleetest doctor --bundle fleetest-diag.zip` を実行し、できた zip を
添付してください。ブリッジ/install/cleanup/Emulator の各ログ・直近の run 結果
(`--runs`。既定3件。対象は `--project` または既定プロジェクト。シナリオごとの実行ログを含む)・
ツールと OS の版・`fleetest doctor --roots-only` / `--fm-only` の結果を1つのファイルにまとめます。
ブリッジを止めたり起動し直したりはせず、このコマンド自体はどこへも送信しません。
**zip にはアプリの画面の文字(ステップの説明・要素一覧)が含まれることがある**ので、共有する前に
中身を確認してください。

報告先は GitHub の Issues(<https://github.com/wave1008/fleetest/issues>)です。

### Link
- [index](../index_ja.md)
