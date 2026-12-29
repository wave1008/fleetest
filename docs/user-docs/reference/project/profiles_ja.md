# プロファイル(アプリ / 実行)

[in English](profiles.md)

テストの実行内容は、`TestProjects/<name>/profiles/` にある2種類の JSON プロファイルを組み合わせて決めます
(継承ではなく、実行プロファイルからアプリプロファイルを参照します)。

| 種類 | ファイル | 役割 |
|---|---|---|
| アプリプロファイル | `apps/<name>.json` | テスト対象アプリ(bundle ID / パッケージ名、ビルド成果物のパス) |
| 実行プロファイル | `runs/<name>.json` | 使うアプリ、使うデバイス(それぞれどのマシンにあるかを含む)、実行時設定([run_profile_ja.md](./run_profile_ja.md)参照) |

## アプリプロファイル

`apps/<name>.json` は最上位のキー(`platform`・`autoInstall`・`healthCheckURL`)と、
`ios`/`android` セクションで構成します。

```json
{ "platform": "hybrid",
  "autoInstall": true,
  "ios":     { "appName": "サンプルアプリ", "app": "com.example.sampleapp",
               "appPath": "~/builds/SampleApp.app" },
  "android": { "appName": "サンプルアプリ", "app": "com.example.sampleapp",
               "appPath": "builds/app-debug.apk" } }
```

- `platform`(任意): `"ios"` / `"android"` / `"hybrid"` — アプリが動く OS です。`hybrid` は両方の OS を表し、省略したときも `hybrid` と同じです
  (VSCode 拡張のプロファイル画面で保存すると、`hybrid` も省略せずに書き込まれます)。
  アプリが対象にしていない OS のデバイスは**実行時に無視**され、1台ごとに警告が出ます(実行プロファイルの
  JSON は変わりません)。すべてのデバイスが無視されるときは、アプリプロファイル名を示してエラーになります。
- `autoInstall` は、アプリを自動でインストールするかどうかを決める最上位のキーです。既定では、`appPath` か `appPathPhysical` があればインストールします。
  パスを書いたままインストールを止めたいときだけ、`false` を明示します。Android で、同じパッケージが別の鍵で署名されて端末に入っているときは、アンインストールしてから入れ直すことがあります(アプリのデータは消えます)。入れ直すのは、Emulator のときか、入っているものが debuggable ビルドのときだけです。それ以外のとき(物理端末にストア版/リリース版が入っている、または判別できないとき)は、アンインストールせずに止まり、自分で実行する `adb uninstall` のコマンドを案内します。
- `appName`(表示名)・`app`(bundle ID / パッケージ名)・`appPath` は、`ios`/`android` セクションに
  書いたものだけが使われます(表示名も OS ごとに変えられます)。
- `appName` には、**ホーム画面でアイコンの下に表示される名前をそのまま**書きます。名前を省略した `tapAppIcon()` は、この名前のアイコンを
  探します。システムアラートがこのアプリのものかどうかも、この名前で判定します。プロファイルを区別するための注記
  (「(実機)」など)は付けないでください。iOS では、`appPath` のアプリから読んだ表示名(`CFBundleDisplayName`、
  無ければ `CFBundleName`。ローカライズされた名前も含む)のどれとも一致しないと、実行時と
  `api validate-profile` の実行時に警告が出ます。Android でも、`appPath` が `.apk` で Android SDK の
  `build-tools`(`aapt2` / `aapt`)があれば、アプリのラベル(`application-label`。ロケール付きも含む)の
  どれとも一致しないときに同じ警告が出ます(`.apks`・`.aab` のときや、`aapt` が無いときは何も出ません)。
- `appPath` の相対パスは、既定ではリポジトリルートを基準にします(`~` や絶対パスも使えます)。Android では、
  `.apk` のほかに `.apks`(App Bundle から作ったスプリット APK をまとめたもの)も書けます(インストールには
  `bundletool` が必要です)。iOS の `appPath` には `.app` を書きます(Simulator には `.app` しかインストールできません)。
  `appPathPhysical` には `.app` と `.ipa` のどちらも書けます。
- ツールは、このパッケージからアプリの UI フレームワーク(Compose Multiplatform / Flutter / それ以外)も
  判定します。スクロールの直後にタップするとき、その前に補助のジェスチャが必要かどうかを決めるためです。判定結果は bundle ID ごとに
  保存します。パッケージも保存した判定結果も無いとき(物理端末に別の方法で入れたアプリなど)は、アクセシビリティツリーの
  要素ごとに決め(Compose / Flutter が出す自前描画の要素には補助のジェスチャを送り、ビューを持つ要素には送りません)、
  そのことを実行時に1回表示します。一度 `appPath` / `appPathPhysical` にパッケージを指定すれば、以後は保存した判定結果を使います。
- `healthCheckURL`(最上位・任意): 実行を始める前に、接続できるかを確認するバックエンドの URL です
  (タイムアウトは3秒です。接続できなくても、警告を出すだけで実行は続けます)。
- `stableBeforeTouchSeconds`(`ios` セクション・任意・既定 0.65・0 より大きく 2 以下): iOS で XCUITest を使って
  タップ・ダブルタップ・長押しをする直前に待つ秒数です(xcuitest モードの操作と、inapp-boost モードで XCUITest を使って
  実行する操作が対象です)。画面の切り替え中はタップが受け付けられないことがあります。そこで、アプリの動きが止まったという XCTest からの通知を
  最大でこの秒数まで待ち、通知が来なければ、画面の要素がこの秒数のあいだ変わらなくなってから押します。切り替えのアニメーションが長いアプリで、タップしても
  反応しないときは値を大きくしてください。MCP では、`ft_launch` に `profile` を渡してそのアプリを起動したときに、この値を使います。

## デバイス

実行プロファイルの `devices` 配列には、その実行で使うデバイスを列挙します。各要素には、デバイスが
あるマシンと、そのマシンの中で重複しない名前を書きます。別のマシンに同じ名前の
デバイスがあってもかまいません。同じデバイスを複数の実行プロファイルに書き、`enabled` でプロファイルごとに使うかどうかを切り替えることもできます。
全キーと実行時設定の一覧は [run_profile_ja.md](./run_profile_ja.md) を参照してください。

```json
{ "app": "myapp",
  "devices": [
    { "platform": "ios", "machine": "local", "name": "iPhone 17 Pro(iOS 27.0)-01", "osVersion": "iOS 27.0", "model": "iPhone 17 Pro" },
    { "platform": "android", "machine": "M1Max", "name": "Pixel 9(Android 16, API 36, APIs)-01", "avd": "Pixel_9_Android_16_API_36_APIs_-01" },
    { "platform": "android", "machine": "local", "name": "Pixel 8(Android 14, API 34, APIs)-01", "enabled": false, "avd": "Pixel_8_Android_14_API_34_APIs_-01" }
  ],
  "heal": true }
```

- `machine` には、手元の Mac なら `"local"` を書きます。`fleetest remote machines add` で登録したマシン名を書くと、
  そのデバイスでの実行を SSH 経由でそのマシンへディスパッチします([リモート実行](../../fleet/remote_runners_ja.md)参照)。
- iOS Simulator では、`name` に Simulator 自身の名前(Xcode の **Name** = simctl の名前)を、
  `osVersion` に Xcode の **OS Version**(例 `"iOS 27.0"`)を書きます。`udid` が無いときは、この2つで
  Simulator を探します。`model`(Xcode の **Model**)は表示にだけ使います。全キーの一覧は
  [run_profile_ja.md](./run_profile_ja.md) を参照してください。
- 実機では、`"kind": "physical"` を書き、Simulator/AVD を指定するキーの代わりに端末の識別子を書きます。
  iOS は `udid`(`xcrun devicectl list devices` の `hardwareProperties.udid` の形式)、
  Android は `serial`(`adb devices` の左の列)です。

```json
{ "platform": "ios", "machine": "local", "name": "iPhone 実機", "kind": "physical",
  "udid": "00008130-000A1B2C3D4E5678" }
```

- **実機は、端末側で自動ロックを無効にしておいてください**。iOS は 設定 → 画面表示と明るさ →
  自動ロック を **なし** にし、Android は 設定 → ディスプレイ → 画面消灯 の時間を十分長くします。
  **ツールは画面を点灯したままに保ちません。** 長く待つステップの途中で画面が消えると、それ以降のアプリの起動が
  OS に拒否され、実行が止まります。端末がロックされた状態で実行を始めようとしたときは、ロックされていることを表示して
  止まります。ツールからロックを解除することはできません。端末へ入力を送るのは端末上のランナーで、
  ランナーが動いていないあいだは何も送れないためです。
- 実機を使えるようにするまでの手順は[実機を追加する](../../fleet/adding_physical_devices_ja.md)にあります。

`fleetest profile setup --auto-device` は、使うデバイスを自動で選びます。iOS では、選択中の Xcode の最新ランタイムと、
それに対応する最新の `iPhone <N>`(Pro・Pro Max・Plus・Air・e・mini・SE などが付く機種は除く)を選びます。ランタイムが未導入なら
`xcodebuild -downloadPlatform iOS` で自動的に導入します(数 GB あり、数分〜数十分かかります)。Android では、最新の `Pixel <N>` か `Pixel <N>a`(同じ N なら無印。Pro・Fold などが付く機種は除く)と、API レベルが最大の `google_apis` システムイメージを
選びます。VSCode 拡張の「デバイスを追加」ダイアログも、最初は同じ組み合わせが選ばれています。

## コマンド

| コマンド | 説明 |
|---|---|
| `fleetest profile setup --platform <ios\|android\|hybrid> --app-id <id> [--auto-device [--count <N>]] [...]` | アプリプロファイルと実行プロファイルを、内容をそろえてまとめて作成する(繰り返し実行しても結果は同じ)。`--count <N>`(`--auto-device` と併用)は、実行プロファイルにあるその OS のデバイスが合計 N 台になるまで追加する。すでにプロファイルにあるデバイスも台数に数え、同じ機種・OS の既存のデバイスを番号の小さい順に再利用し、足りない分だけ空いている番号で作る。すでに N 台以上なら何もしない。`--platform` の値はアプリプロファイルの `platform` にも書かれ、既存のアプリプロファイルに別の OS を足すと `hybrid` になる。アプリプロファイル名は `--app-ref` で指定し、省略時は実行プロファイルがすでに参照しているもの、それも無ければ `<platform>-app`(`ios-app` / `android-app` / `hybrid-app`)。実行プロファイル名は `--run` で指定し、省略時は `<platform>-run`(`ios-run` / `android-run`。`hybrid` は OS ごとに1つずつ) |
| `fleetest profile list` | 実行プロファイルの一覧とそのデバイスを表示する |

## VSCode での編集

VSCode 拡張の「プロファイル」タブで、実行プロファイルとアプリプロファイルを画面から編集できます。
実行プロファイルの欄には、すべての実行プロファイルに書かれているデバイスが並び、
そのプロファイルで使うデバイスをチェックボックスで選びます。また、`profiles/{apps,runs}/*.json` には拡張が提供する
JSON スキーマ(`schemas/*.schema.json`)が適用されるので、手動で編集するときも、補完、ホバー表示、構造の
検証を利用できます。拡張の使い方は [VSCode 拡張](../tools/vscode_extension_ja.md)を
参照してください。

### Link
- [index](../../index_ja.md)
