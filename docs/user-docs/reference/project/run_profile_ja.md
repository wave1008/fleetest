# 実行プロファイルの設定項目

[in English](run_profile.md)

`profiles/runs/<name>.json` は、アプリ・デバイス一覧・実行時設定を組み合わせます。
このページでは認識される全キーを一覧します。参照先のアプリプロファイルとデバイスが
自分の居るマシンをどう名乗るかは [profiles_ja.md](./profiles_ja.md)、`--profile` による選択は
[running_scenarios_ja.md](../running/running_scenarios_ja.md) を参照してください。

```json
{ "app": "myapp",
  "devices": [
    { "platform": "ios", "machine": "local", "name": "iPhone 17 Pro(iOS 27.0)-01", "osVersion": "iOS 27.0", "model": "iPhone 17 Pro" },
    { "platform": "android", "machine": "local", "name": "Pixel 9(Android 16, API 36, APIs)-01", "avd": "Pixel_9_Android_16_API_36_APIs_-01" }
  ],
  "heal": true, "reportDir": "reports", "defaultTimeout": 5,
  "wipeDataOnBloat": true, "wipeDataThresholdGB": 8 }
```

## キー

| キー | 型 | 既定値 | 意味 |
|---|---|---|---|
| `app` | string | — | 使用する `apps/<name>.json` プロファイル名。そのアプリプロファイルの `platform`(対象 OS)を引き継ぎ、対象外の OS の `devices` は実行時に無視されます([profiles_ja.md](./profiles_ja.md)) |
| `devices` | array | — | 実行するデバイスの実体(同じ配列に iOS/Android を混在可)。各要素: `platform`(`"ios"`/`"android"`、必須)、`machine`(そのデバイスが居るマシン。手元は `"local"`、`fleetest remote machines add` で登録した名前も書ける)、`name`(必須。`machine` と組み合わせて一意。iOS Simulator では Simulator 自身の名前)、`enabled`(`false` なら一覧に残すが走らせない。省略 = 走らせる。テストを起動するマシンでモニターの設定タブの「実機をテストで使用する」が OFF なら、実機は `enabled` に関わらず走らせない(ランナー機で走るぶんも))、そのデバイス自身の実体キー(`osVersion`/`udid`/`avd`/`serial`/`kind`/`port`/`mode`/`model`。詳細は [profiles_ja.md](./profiles_ja.md)) |
| `heal` | bool | `--profile` 実行は `true`・プロファイル無しの素の `fleetest run` は `false` | セレクタの自己修復(フィンガープリント照合方式)を許可する([self_healing_ja.md](../running/self_healing_ja.md)参照)。下記の FM・OCR 系のトグルとは独立(自己修復は FM を使わない) |
| `fmTextVisibilityCheck` | bool | `true` | FM(Foundation Models。experimental — [environments_ja.md](../../overview/environments_ja.md))でテキストの可視性検証をする。詳細は[テキストの可視性検証](../testclass/text_visibility_check_ja.md)。FM が呼ばれるのは、これか `screenLooksLike` が `true` のときだけ |
| `screenLooksLike` | bool | `true` | `screenLooksLike`(FM 視覚検証。experimental — [environments_ja.md](../../overview/environments_ja.md))を有効にする。`false` のときは該当ステップが失敗ではなく skip になる |
| `ocrTextVisibilityCheck` | bool | `true` | 端末の OCR(Vision)でテキストの可視性検証をする。`fmTextVisibilityCheck` と独立で、どちらかが `true` なら視覚検証は走る(両方 `false` なら走らない)。FM が判定を返せないときは、この読みだけで判定する。詳細は[テキストの可視性検証](../testclass/text_visibility_check_ja.md) |
| `preferCheckStateClassifier` | bool | `true` | `checkIsON` / `checkIsOFF` の判定で CheckStateClassifier(プロジェクトの `vision/classifiers/CheckStateClassifier/[ON]`・`[OFF]` に置いた学習用画像から学習する画像分類器)をアクセシビリティより優先する。`false` なら、アクセシビリティが状態を報告しない要素にだけ使う。学習用画像が無ければ効かない |
| `reportDir` | string | `"reports"` | Markdown レポートの出力先(プロジェクトルート相対)。プロジェクトのフォルダの下だけを指定できます。外を指すパス(`..`・絶対パス・`~`・シンボリックリンク)と、`.git`・`profiles`・`scenarios`・`workspace` の中(`remoteControl.workspace` で指定したワークスペースも同じ)は実行前に拒否します。外へ出力するときは、このキーを消して `--report-dir` で指定します |
| `defaultTimeout` | number(秒) | `5` | `waitSeconds:` を取る DSL コマンドの既定タイムアウト |
| `scenarioTimeout` | int(秒) | `600` | シナリオ単位のホスト側 watchdog(壁時計タイムアウト)。個々のコマンド待ちを縛る `defaultTimeout` とは別物。シナリオに `@Test(scenarioTimeout:)` を書くとそのシナリオだけこちらより優先される(短くする向きも効く)。別に、シナリオの出力が 250 秒(1 ステップの上限 120 秒と、止まるまでの猶予 5 秒の合計の 2 倍)途切れたときもそこで打ち切る(遅いだけで進んでいるシナリオは止めない)。モニターのプロファイルタブ(実行プロファイルの「テスト実行」)の「シナリオの制限時間(秒)」でも設定できる |
| `iosMode` | string | `"inapp-boost"` | `"inapp-boost"` → iOS デバイスは inapp-boost モード(XCUITest ブリッジに in-app ブリッジを足したハイブリッド構成。in-app ブリッジで実行できる操作はそちらで速く実行し、できない操作は XCUITest ブリッジで実行する)で動く。`"xcuitest"` → XCUITest ブリッジのみ。他の値はエラー。`responseMeasurement` の run では既定が `"xcuitest"` になる(計測は XCUITest ブリッジにあるため)。`devices[]` のその要素自身に `mode` を明示していればそちらが優先。Android には影響しない |
| `wipeDataOnBloat` | bool | `true` | 実行開始時、Android AVD の wipe 対象ファイル(userdata/cache/snapshots)が `wipeDataThresholdGB` を超えていたら Wipe Data する。アプリのインストールが容量不足で失敗したときも、そのデバイスを Wipe Data して 1 回だけ入れ直す(`false` のときは Wipe せず、そのデバイスを実行から外す)。どちらの場合も、他の run や MCP が使っているデバイスは Wipe せず、理由をログに出す |
| `wipeDataThresholdGB` | number(GB) | `8` | `wipeDataOnBloat` のしきい値 |
| `updateWebView` | bool | `true` | 実行開始時に端末上の WebView 版を揃える(同じシナリオが端末の WebView 版によって挙動が変わるのを防ぐ) |
| `recoverCpuFallbackToGpu` | bool | `false` | 実行開始時、CPU 描画(swiftshader)へフォールバック済みの Android Emulator を GPU モードで起動し直す |
| `locale` | string | `"ja_JP"` | Android Emulator のブート時に適用するロケール。iOS には影響しない |
| `iosPreActionPing` | bool | `true` | interop WebView 画面(Compose/Flutter 等の埋め込み WebView)でタップ・入力の直前にランナーへ1回問い合わせてから実行する。attach したままの XCUITest セッションは放置後の座標イベントを成功応答のまま届け損なうことがある。コストは該当画面のイベント1回につき約 +0.4 秒(読み取りと他の画面には掛からない)。inapp-boost モードのときだけ効く |
| `slimSimulator` | bool | `true` | iOS Simulator の中で動くバックグラウンドのサービス(News・Siri の推論・写真の解析・壁紙ギャラリーなど、ツールが決めた固定の23個。利用者は選べない)を止めて、Simulator 1台あたりのメモリを約 27% 減らす(M2 Ultra・iOS 27.2 の実測で 8.37 GB が 6.11 GB)。起動にかかる時間は変わらない。`false` にすると、前の run が止めたサービスを元へ戻す。Android と iOS の実機には効かない |
| `containerInference` | bool | `true` | スクロールコンテナを幾何から推測する補正(端の見切れ・座標補正等)を有効にする。FM とは無関係 |
| `fastReplace` | bool | `true` | 空の欄への入力を高速化します。`type` が先に行うクリア(既定の `replace: true`)を、入力の直前に読んだ画面で欄が空と確実に分かったときだけ省きます(Flutter・WebView・iOS の Compose・xcuitest モードの欄は常に消します。ただし xcuitest モードで、すでにフォーカスのある欄が空に見えるときは、先に消さずに入力します)。省いたときは入力の後に欄を読み返し、入力した文字列のほかに中身があれば、消してから入力し直します。`false` にすると、シナリオ側の指定に関わらず常に先に消します。`true` のとき、コマンド側は `fastReplace: false` で無効にできます |
| `fastSwipe` | bool | `true` | スワイプを高速化します。スクロール探索が慣性を残さないように使うゆっくりしたドラッグを、UI フレームワークごとに短くします。`false` にするとシナリオ側の指定に関わらず run 全体で無効になります。`true` のとき、コマンド側は `fastSwipe: false` / `withoutFastSwipe { }` で切れます |
| `enableAnimations` | bool | `false` | 実行のためにアプリのアニメーションを無効化せず残す |
| `fakes` | bool | `true` | シナリオの [`fake`](../commands/fake_ja.md)(状態を持つフェイクサーバー)を有効にする。`false` にすると `fake` を無効にし、同じシナリオを本物のサーバーで実行する。`fake` の `state` と `update` を使う行は失敗する([本物のサーバーに切り替えて実行する](../commands/fake_ja.md#本物のサーバーに切り替えて実行する))。`stub` には影響しない。`--set fakes=false` でも指定できる |
| `responseMeasurement` | bool | `false` | **Android か iOS の実機 1 台**を対象にしたレスポンス計測モード。使う有効なデバイス(`--device` で絞った後)が 1 台で、`kind: physical` でなければ run を拒否する。アプリのアニメーションを残し(`enableAnimations` を強制的に有効)、iOS は xcuitest モードで走らせ、`fmTextVisibilityCheck`・`ocrTextVisibilityCheck`・`screenLooksLike`・`record`・ホスト負荷による減速を止め、run が終わるまでデバイスモニターを止める。`enableAnimations: false` や、`iosMode`(またはデバイスの `mode`)を `inapp-boost`、FM・OCR・`record` のキーを `true` にした併用はエラー。`--broadcast`・`--fleet`・`--split` とは併用できない。[レスポンス計測](../running/response_measurement_ja.md)参照 |
| `responseRepeat` | int | `5` | `responseMeasurement: true` のときだけ指定できます(無しで指定するとエラー)。各シナリオをデバイス上で続けて回す回数で、`1` 〜 `50`。どの回も計測します。結果ファイルは `<id>`、`<id>~2`、`<id>~3`、… の名前で並びます |
| `orientation` | string | 未指定(向きに触らない) | `portrait` / `landscape`(`rotateTo` と同じ値)。各シナリオの `launchApp` / `restartApp` のたびにその直後に回し(起動し直すと向きが残らないことがあるため)、シナリオの終わりに最初の元の向きへ戻す(`@RunInOrder` のクラスは、`landscape` を[テストの間で戻さず](#注意点)、最後に縦向きへ戻す)。`--set orientation=landscape` でも指定でき、`--profile` の有無は問わない。それ以外の値(大文字を含む)はエラーで、実行を拒否する。回すのは通常の [`rotateTo`](../commands/navigation_ja.md) のステップとしてで、レポートにもその行が載る。アプリがその向きを許可していないとそのステップで失敗する。`launchApp` / `restartApp` を呼ばないシナリオでは回らない |
| `appearance` | string | 未指定(ライト) | `light` / `dark`。各シナリオの開始時の外観。未指定でも各シナリオはライトで始まるので、ダークのまま残っている端末も開始前にライトへ戻る。`--set appearance=dark` でも指定でき、`--profile` の有無は問わない。それ以外の値はエラーで、実行を拒否する。iOS は Simulator も実機も Xcode の `devicectl`・Android は `cmd uimode night` で設定する。[注意点](#注意点)も参照 |
| `textSize` | string | 未指定(`default`) | `small` / `default` / `large` / `extraLarge` / `accessibility`。各シナリオの開始時の文字サイズ。名前は本文の文字の大きさでそろえてあり、iOS の段階(`devicectl` の名前)と Android の倍率で、`small` は small・0.85、`default` は iOS の標準(large)・1.0、`large` は extra-large・1.15、`extraLarge` は extra-extra-extra-large・1.3、`accessibility` は accessibility-large・2.0。Android 14 以降は大きい文字ほど拡大が控えめになるので、見た目の大きさが両 OS で一致するとは限らない。iOS の `accessibility` は、そのシナリオの間だけ「より大きな文字」を有効にし、終わりに元の値へ戻す。`--set textSize=extraLarge` でも指定できる。アプリが受け取る値の一覧は [setTextSize の段階](../commands/navigation_ja.md#settextsize-の段階)の表。それ以外の値はエラーで、実行を拒否する。[注意点](#注意点)も参照 |
| `variants` | 配列 | 未指定(バリアントなし) | 全シナリオを回す表示条件の名前付きの一覧(詳しくは[バリアント](#バリアント))。各要素は `{ "name", "appearance"?, "textSize"?, "orientation"? }` で、実行の単位がシナリオ × バリアントになる |
| `homeOnStart` | bool | `--profile` 実行は `true`・プロファイル無しの素の `fleetest run` は `false` | 実行開始時に各デバイスへ Home を1回送る(一斉起動直後に画面が黒いまま止まるのを防ぐ) |
| `playProtectBypass` | bool | `true` | Android の `adb install` で Play Protect の照会(「アプリをセキュリティ確認のために送信しますか?」)を通さない。インストールの間だけ「USB 経由でアプリを確認」を切って元に戻す(アプリを Google へ送らない)。`false` はキルスイッチ: ツールは端末の設定に触らず、release 署名の APK は端末側のダイアログで止まったままになる(ツールはそのダイアログに答えない) |
| `record` | bool | `--profile` 実行は `true`・プロファイル無しの素の `fleetest run` は `false` | 各ワーカーの画面を run 全体で録画し、シナリオごとの clip に切り出す。物理 iPhone は動画を取り出す手段が無いので、最初の操作の直前と、操作したステップ・失敗したステップの直後に撮った画面を時刻どおりに並べた clip になる(コマ送り。撮影1回ごとに約 50ms かかる)。Android の実機は通常どおり録画する。シミュレータ・エミュレータ・Android 実機で画面録画を起動できなかったデバイスも、警告を出してこのコマ送りに切り替える |
| `recordFailuresOnly` | bool | `false` | `record: true` のとき、失敗(frozen 含む)したシナリオの clip のみ残す |
| `recordBitrateKbps` | int | `1000` | 保存する clip の再エンコード bitrate |
| `recordFullResolution` | bool | `false` | `record: true` のとき、半分解像度化をスキップする。テストの所要時間は変わらないが、クリップの容量と、全テストが終わった後のクリップの切り出しの待ちが増える。どちらも画面の動きが多いほど大きい |
| `remoteControl` | object | — | ワークスペースの宣言(`{ "workspace": "<path>" }`)。ワークスペースは常に有効で、省略時は `TestProjects/<プロジェクト>/workspace`。手元の run でもここに `appPath` の原本をステージングし、`scripts/run-setup.sh` / `run-teardown.sh` と `scripts/compose.yaml` をここから読みます。[リモート実行](../../fleet/remote_runners_ja.md) 参照 |

## バリアント

`variants` を書くと、同じシナリオを複数の表示条件(外観・文字サイズ・向き)で1回の run にまとめて回せます。名前と違う値だけを書くと、選んだシナリオを宣言した順にバリアントごとに1回ずつ回します。

```json
{
  "variants": [
    { "name": "default" },
    { "name": "dark", "appearance": "dark" },
    { "name": "large-text", "textSize": "extraLarge" },
    { "name": "dark-landscape", "appearance": "dark", "orientation": "landscape" }
  ]
}
```

- 名前は必須で、重複させず、先頭が英小文字の英小文字・数字・ハイフン(`[a-z][a-z0-9-]*`)で書きます。知らないキー・名前の重複・空の一覧・不正な値は、実行前にエラーです。「総当たり」の書き方は無いので、回したい組み合わせを並べます。
- バリアントが書かないキーは、プロファイルの最上位の同じキー、それも無ければ基準の値(`light` / `default`)になります。**解決した値は書いたものとして扱う**ので、合わせられないバリアントはそのシナリオが失敗します(`default` という名前のバリアントが、ダークのまま残った端末で緑のまま通ることはありません)。
- どれかのバリアントが `orientation` を書いたら、全バリアントが書く(またはプロファイルの最上位に `orientation` を書く)必要があり、欠けていれば実行前にエラーになります。`launchApp` / `restartApp` のたびに、そのバリアントの向きへ回します(アプリを起動しないシナリオは回りません。ただし `@RunInOrder` のクラスでは、前のテストで回した向きが、アプリを起動しない次のテストにも引き継がれます)。
- `variants` があるプロファイルでは、`--set appearance=` / `textSize=` / `orientation=` を受け付けません(名前と実際の条件がずれるため)。値を変えたいときはバリアントを足します。
- バリアントの結果・レポート・録画の名前は `<シナリオ ID>@<バリアント名>`(例 `<クラス名>.S0010@dark`)、JUnit のテストケース名はメソッド名に `[バリアント名]` を付けたもの(`S0010[dark]`。クラス名は入りません)です。`variants` が無い run は今までと同じです。
- バリアントは `--variant <名前>`(繰り返せます)、単位は `--scenario <クラス名>.S0010@dark`(クラス全体なら `--scenario <クラス名>@dark`)で絞ります([テストの実行](../running/running_scenarios_ja.md))。`--failed` は失敗した単位(シナリオ × バリアント)だけを回し直します。
- **シナリオを書いている途中に、もう一方の表示条件で1回確認するには、MCP の `ft_run_scenario` に `variant: "<名前>"` を渡します**(`profile` はそのプロファイル)。そのバリアントの表示条件へ端末を合わせてシナリオを1回回します。`variant` を省くと宣言した最初のバリアントで回り、応答がそう言います。`variants` の無いプロファイルに `variant` を渡すとエラーになります。MCP の確認は既定ではテキストの可視性検証をせず、プロファイルのスクリプトも実行しないので、完了前に本番の run でも回します。
- バリアントごとに値を変えたいシナリオは `currentVariant` を読みます([メモ](../commands/memo_ja.md))。

## 注意点

- プロファイルに書かなくても、各シナリオはどの端末でもライト・標準の文字サイズで始まる。ツールが各シナリオの前後に端末の値を読み、違っているものを設定する。各シナリオの後はプロファイルの指定に関わらずライト・標準の文字サイズへ戻す(`@RunInOrder` のクラスのテストの間は[戻さない](#注意点))ので、run の後の端末はライト・標準のままで、run の前の値へは戻さない。ダークモードや大きな文字で回していたときは、プロファイルに `appearance` / `textSize` を書く(書かないと、ダークで撮った学習用画像は合わなくなる)。MCP の `ft_run_scenario` も同じなので、他の `ft_*` での探索で端末を自分の状態のままにできるのは、最初の `ft_run_scenario` までになる。
- 書いた値(`appearance` / `textSize`)を設定できない、または読み返して確認できないときは、そのシナリオは始める前に失敗する。何も書いていないのにライト・標準へ戻せないときは、実行ログに警告を出して run を続け、何かの設定が成功するまでその端末では試みない。iOS の `inapp-boost` モードで、変更をアプリへ届けない Simulator(設定値は読み返せるのにアプリは元の値のまま)では、5 秒待ってそのシナリオを `failureKind=display-not-applied` で失敗にし、次のシナリオの前にその Simulator の SpringBoard を再起動し、失敗したシナリオは結果を捨てて1回だけ回し直す。`xcuitest` モードと Android は端末の設定値だけを確認する。確認した環境は iOS 26.6.2 の実機・iOS 27.2 の Simulator・Android の Emulator と実機で、それより古い iOS や Simulator のランタイムは未確認。
- フックと run メモはバリアントをまたいで共有する。`beforeAll` / `afterAll` はクラスごとに run で1回(`beforeAll` は最初に走る単位の表示条件で、`afterAll` は基準の状態で)、`setUpDevice` は端末 × クラスで1回、run メモは run 全体で1つ。バリアントごとに値を分けたいときは、メモのキーに `currentVariant` を含める。
- 配置を固定する属性(`@RunInOrder` など)のクラスは、全バリアントを同じデバイス(同じマシン)で回し、バリアントごとに続けて回る(v1: t1, t2, t3 → v2: t1, t2, t3)。`@RunInOrder` の途中の失敗で止まるのは同じバリアントの残りだけ。
- `@RunInOrder` のクラスでは、同じバリアントのテストの間は、表示条件(外観・文字サイズ)と、プロファイルかバリアントの `orientation: landscape` で回した向きを戻さない。戻すのは、そのまとまりが終わった後(失敗・中断を含む)。途中で戻して設定し直すと、Android では画面が作り直され、引き継ぐはずの状態が消えるため。テストの中で `setAppearance` / `setTextSize` / `rotateTo` で変えた分は、そのテストの終わりか次のテストの開始時に、バリアント(実行プロファイル)の値へ戻る。`orientation` を書いていないとき(と `portrait` のとき)は、`rotateTo` で変えた向きはテストごとに元へ戻る。MCP の `ft_run_scenario`・`fleetest api run --debug`・`--profile` を付けない実行では、テストの間も向きを戻す。そのため、`launchApp` / `restartApp` を呼ばないテストは端末の元の向きで実行され、そのことが応答か出力に表示される。
- iOS で、コントロールセンターから「このアプリのみ」に設定した文字サイズはツールからは見えない。各シナリオの結果の `displaySettings` に、期待した値・読んだ値・開始前に設定したキー(シナリオの途中の `setAppearance` / `setTextSize` は含まない)が残る。
- `slimSimulator` が効くのは Simulator の次の起動からになる。この run が起動した Simulator は、設定を変えた直後に1回だけ起動し直す。すでに起動していた Simulator は、ほかで使っているかもしれないので起動し直さず、次に起動したときから効く。ツールが触るのは決めてある23個のサービスだけで、Simulator の中のほかのものには触れない。

## FM の使われ方

FM(Foundation Models)が呼ばれるのは `fmTextVisibilityCheck` か `screenLooksLike` が `true` の
ときだけです。どちらも既定 `true` です。
両方 `false` の run では FM は一切呼ばれません(FM を一切呼ばせたくない run では両方を `false` に
します)。`fmTextVisibilityCheck` を `false` にしても、`ocrTextVisibilityCheck` が `true` なら可視性検証は OCR だけで
走ります(FM は呼ばれません)。`heal` は FM を使わないため、自分自身のキーだけで制御されます。
自己修復が既定でオンかどうかは実行方法に依存します。**`--profile` を使う実行は `heal` の既定が
ON**、プロファイルを使わない素の `fleetest run` は既定 OFF です。
`fleetest run --profile <name> --set <キー>=<値>` は、プロファイルを書き換えずに1回の
実行だけこの表のほぼどのキーも上書きできます(例: `--set heal=false`・
`--set fmTextVisibilityCheck=false`・`--set reportDir=/tmp/out`・`--set defaultTimeout=8`。
値は上表に示したキーの型と一致させる。複数回指定できる)。`--profile` の有無を問わず効きます —— 例外は実行
プロファイルの devices 一覧・供給工程が必要なキー(`iosMode`・`updateWebView`・
`wipeDataOnBloat`・`recoverCpuFallbackToGpu`・`app`・`slimSimulator`・`locale`・
`wipeDataThresholdGB`・`responseMeasurement`・`responseRepeat`)で、これらは `--profile` が必須です。`devices`/`remoteControl`/`variants` は
配列・オブジェクトなので `<キー>=<値>` の形では指定できません(この3つはプロファイル JSON を
直接編集してください)。`record` は `--profile` か、`--port` を2回以上指定するかのどちらかが必要です(単一接続には録画セッションを付けるところが無いため)。`reportDir` は `--report-dir` と同時指定できません(同じ欄の二重指定になるため)。実行プロファイルのキー `app` はアプリ**プロファイル名**を指し、`fleetest run` の `--app-id` フラグとは別物です。`--set` に未知のキー・型の合わない値を渡すとエラーになります(プロファイル JSON の中の
未知のキーは警告を出して無視されます)。

## iOS のモード

既定の実効モードは `inapp-boost`(XCUITest ブリッジに in-app ブリッジを足したハイブリッド構成。in-app ブリッジで実行できる操作はそちらで速く実行し、できない操作は XCUITest ブリッジで実行する)です。`iosMode: "xcuitest"`
にすると XCUITest ブリッジのみの実行に切り替わります。iOS の実機も、アプリが**開発署名(get-task-allow)**
なら inapp-boost モードを使えます(注入するブリッジはアプリと同じチームの証明書でツールが署名します)。
開発署名でないアプリ(TestFlight / App Store)は自動で xcuitest モードに切り替わります。署名はアプリプロファイルの `appPathPhysical`(無ければ `appPath`)のパッケージで
調べます(`autoInstall: false` でも調べます)。どちらのパスも無いと、実機は xcuitest モードになります。ランナー機へディスパッチするときは、
ディスパッチする側の Mac がアプリの証明書でブリッジに署名して一緒に送るので、ランナー機に署名の鍵は必要ありません。

通常は既定の inapp-boost のままにしてください。xcuitest モードでは次が変わります: キーボードの「非表示」を確定できない([キーボード](../commands/keyboard_assertion_ja.md))・WebView の HTML の id を `#id` で使えない([WebView](../selector/webview_ja.md))・iOS の Compose アプリでダブルタップが効かない([ジェスチャ](../commands/gestures_ja.md))。

### Link
- [index](../../index_ja.md)
