# 実行プロファイルの設定項目

[in English](run_profile.md)

`profiles/runs/<name>.json` は、アプリ・デバイス一覧・実行時設定を組み合わせます。
このページでは、使えるキーをすべて説明します。参照先のアプリプロファイルと、デバイスのあるマシンの
書き方は [profiles_ja.md](./profiles_ja.md)、`--profile` による選択は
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
| `app` | string | — | 使用する `apps/<name>.json` プロファイル名。そのアプリプロファイルの `platform`(対象 OS)を引き継ぎ、対象外の OS の `devices` は実行時に無視される([profiles_ja.md](./profiles_ja.md)) |
| `devices` | array | — | 使うデバイスの一覧(同じ配列に iOS と Android を混在できる)。各要素に書くキーは、`platform`(`"ios"`/`"android"`、必須)、`machine`(そのデバイスがあるマシン。手元の Mac は `"local"`、`fleetest remote machines add` で登録した名前も書ける)、`name`(必須。同じ `machine` の中で重複しない名前。iOS Simulator では Simulator 自身の名前)、`enabled`(`false` なら一覧に残すが使わない。省略すると使う)と、デバイスごとの情報を書くキー(`osVersion`/`udid`/`avd`/`serial`/`kind`/`port`/`mode`/`model`。詳細は [profiles_ja.md](./profiles_ja.md))。テストを起動するマシンで、モニターの設定タブの「実機をテストで使用する」が OFF のときは、`enabled` の値に関わらず実機を使わない(ランナー機で実行する分も同じ) |
| `heal` | bool | `--profile` 実行は `true`・プロファイル無しの `fleetest run` は `false` | セレクタの自己修復(フィンガープリント照合方式)を有効にする([self_healing_ja.md](../running/self_healing_ja.md)参照)。自己修復は FM を使わないので、下記の FM・OCR 系のキーの影響を受けない |
| `fmTextVisibilityCheck` | bool | `true` | FM(Foundation Models。experimental — [environments_ja.md](../../overview/environments_ja.md))でテキストの可視性検証をする。詳細は[テキストの可視性検証](../testclass/text_visibility_check_ja.md)。FM が呼ばれるのは、これか `screenLooksLike` が `true` のときだけ |
| `screenLooksLike` | bool | `true` | `screenLooksLike`(FM 視覚検証。experimental — [environments_ja.md](../../overview/environments_ja.md))を有効にする。`false` のとき、該当するステップは失敗ではなくスキップになる |
| `ocrTextVisibilityCheck` | bool | `true` | 端末の OCR(Vision)でテキストの可視性検証をする。`fmTextVisibilityCheck` とは独立していて、どちらかが `true` なら可視性検証を実行する(両方 `false` なら実行しない)。FM が判定を返せないときは、OCR の結果だけで判定する。詳細は[テキストの可視性検証](../testclass/text_visibility_check_ja.md) |
| `preferCheckStateClassifier` | bool | `true` | `checkIsON` / `checkIsOFF` の判定で CheckStateClassifier(プロジェクトの `vision/classifiers/CheckStateClassifier/[ON]`・`[OFF]` に置いた学習用画像から学習する画像分類器)をアクセシビリティの情報より優先する。`false` なら、アクセシビリティから状態を取得できない要素にだけ分類器を使う。学習用画像が無ければ、分類器は使われない |
| `reportDir` | string | `"reports"` | Markdown レポートの出力先(プロジェクトルートからの相対パス)。指定できるのはプロジェクトのフォルダの下だけ。プロジェクトの外を指すパス(`..`・絶対パス・`~`・シンボリックリンク)と、`.git`・`profiles`・`scenarios`・`workspace` の中(`remoteControl.workspace` で指定したワークスペースも同じ)を指定すると、実行前にエラーになる。プロジェクトの外へ出力するときは、このキーを消して `--report-dir` で指定する |
| `defaultTimeout` | number(秒) | `5` | `waitSeconds:` を指定できる DSL コマンドの既定のタイムアウト |
| `scenarioTimeout` | int(秒) | `600` | シナリオ1本の制限時間。Mac 側で実際の経過時間を測り、超えたシナリオを打ち切る。個々のコマンドの待ち時間を決める `defaultTimeout` とは別のもの。シナリオに `@Test(scenarioTimeout:)` を書くと、そのシナリオだけはその値が優先される(このキーより短くすることもできる)。この制限とは別に、シナリオの出力が 250 秒(1 ステップの上限 120 秒と、止まるまでの猶予 5 秒の合計の 2 倍)途切れたときも打ち切る(遅くても進んでいるシナリオは止めない)。モニターのプロファイルタブ(実行プロファイルの「テスト実行」)の「シナリオの制限時間(秒)」でも設定できる |
| `iosMode` | string | `"inapp-boost"` | iOS デバイスを動かすモード。`"inapp-boost"` は、XCUITest ブリッジに in-app ブリッジを加えたハイブリッド構成(in-app ブリッジで実行できる操作は in-app ブリッジで速く実行し、できない操作は XCUITest ブリッジで実行する)。`"xcuitest"` は XCUITest ブリッジだけを使う構成。他の値はエラー。`responseMeasurement` の run では、計測機能が XCUITest ブリッジにあるため、既定が `"xcuitest"` になる。`devices[]` の要素に `mode` を書いていれば、そのデバイスではそちらが優先される。Android には影響しない |
| `wipeDataOnBloat` | bool | `true` | 実行開始時に、Android AVD の Wipe Data で消えるファイル(userdata/cache/snapshots)が `wipeDataThresholdGB` を超えていたら、Wipe Data を実行する。アプリのインストールが容量不足で失敗したときも、そのデバイスで Wipe Data を実行し、1 回だけインストールし直す(`false` のときは Wipe Data を実行せず、そのデバイスを実行から外す)。どちらの場合も、他の run や MCP が使っているデバイスでは Wipe Data を実行せず、理由をログに出す |
| `wipeDataThresholdGB` | number(GB) | `8` | `wipeDataOnBloat` のしきい値 |
| `updateWebView` | bool | `true` | 実行開始時に、端末の WebView のバージョンをそろえる(バージョンの違いによって、同じシナリオの挙動が端末ごとに変わるのを防ぐ) |
| `recoverCpuFallbackToGpu` | bool | `false` | 実行開始時に、CPU 描画(swiftshader)に切り替わっている Android Emulator を GPU モードで起動し直す |
| `locale` | string | `"ja_JP"` | Android Emulator の起動時に適用するロケール。iOS には影響しない |
| `iosPreActionPing` | bool | `true` | Compose/Flutter などのアプリに埋め込まれた WebView の画面で、タップ・入力の直前にランナーへ1回問い合わせる。XCUITest のセッションは、接続したまましばらく使わないでいると、座標による操作が届いていないのに成功と応答することがあり、それを防ぐために行う。該当する画面では、タップ・入力1回につき約 0.4 秒長くかかる(画面の読み取りと他の画面には影響しない)。inapp-boost モードのときだけ有効 |
| `slimSimulator` | bool | `true` | iOS Simulator の中で動くバックグラウンドのサービス(News・Siri の推論・写真の解析・壁紙ギャラリーなど、ツールが決めた23個。利用者は変更できない)を止めて、Simulator 1台あたりのメモリの使用量を約 27% 減らす(M2 Ultra・iOS 27.2 の実測で 8.37 GB から 6.11 GB)。起動にかかる時間は変わらない。`false` にすると、以前の run が止めたサービスを元に戻す。Android と iOS の実機には影響しない |
| `containerInference` | bool | `true` | 要素の位置と大きさからスクロールコンテナを推測して行う補正(端で見切れた要素への対処、タップ座標の補正など)を有効にする。FM は使わない |
| `fastReplace` | bool | `true` | 空の入力欄への入力を高速化する。`type` は既定(`replace: true`)では入力の前に欄の中身を消すが、入力の直前に読んだ画面で欄が空だと確実に分かったときだけ、この操作を省く。Flutter・WebView・iOS の Compose・xcuitest モードの欄では、省かずに常に消す。ただし xcuitest モードで、すでにフォーカスのある欄が空に見えるときは、先に消さずに入力する。省いたときは、入力の後に欄を読み返し、入力した文字列のほかに中身があれば、消してから入力し直す。`false` にすると、シナリオ側の指定に関わらず常に先に消す。`true` のときは、コマンドごとに `fastReplace: false` で無効にできる |
| `fastSwipe` | bool | `true` | スワイプを高速化する。スクロールしながら要素を探すときは、慣性が残らないようにゆっくりドラッグするが、その時間を UI フレームワークごとに短くする。`false` にすると、シナリオ側の指定に関わらず run 全体で無効になる。`true` のときは、シナリオの中で `fastSwipe: false` / `withoutFastSwipe { }` を使って無効にできる |
| `enableAnimations` | bool | `false` | 実行中にアプリのアニメーションを無効化せず、そのまま残す |
| `fakes` | bool | `true` | シナリオの [`fake`](../commands/fake_ja.md)(状態を持つフェイクサーバー)を有効にする。`false` にすると `fake` を無効にし、同じシナリオを本物のサーバーで実行する。このとき、`fake` の `state` と `update` を使う行は失敗する([本物のサーバーに切り替えて実行する](../commands/fake_ja.md#本物のサーバーに切り替えて実行する))。`stub` には影響しない。`--set fakes=false` でも指定できる |
| `responseMeasurement` | bool | `false` | **Android か iOS の実機 1 台**を対象にしたレスポンス計測モード。有効なデバイス(`--device` で絞った後)が `kind: physical` の 1 台だけでなければ、run を始めずにエラーになる。計測中は、アプリのアニメーションを残し(`enableAnimations` を強制的に有効にする)、iOS は xcuitest モードで実行する。`fmTextVisibilityCheck`・`ocrTextVisibilityCheck`・`screenLooksLike`・`record`・ホスト負荷による減速は無効にし、run が終わるまでデバイスモニターも止める。`enableAnimations: false` を指定したとき、`iosMode`(またはデバイスの `mode`)を `inapp-boost` にしたとき、FM・OCR・`record` のキーを `true` にしたときは、いずれもエラーになる。`--broadcast`・`--fleet`・`--split` とは併用できない。[レスポンス計測](../running/response_measurement_ja.md)参照 |
| `responseRepeat` | int | `5` | 各シナリオをデバイス上で続けて実行する回数(`1` 〜 `50`)。どの回も計測する。`responseMeasurement: true` のときだけ指定できる(それ以外で指定するとエラー)。結果ファイルの名前は `<id>`、`<id>~2`、`<id>~3`、… となる |
| `orientation` | string | 未指定(向きを変えない) | 各シナリオを実行するときの画面の向き。`portrait` / `landscape`(`rotateTo` と同じ値)。アプリを起動し直すと向きが残らないことがあるため、`launchApp` / `restartApp` のたびに、その直後に画面を回転し、シナリオの終わりに最初の向きへ戻す(`@RunInOrder` のクラスでは、`landscape` を[テストの間で戻さず](#注意点)、最後に縦向きへ戻す)。`--set orientation=landscape` でも指定でき、`--profile` の有無は問わない。それ以外の値(大文字を含む)はエラーになり、実行されない。回転は通常の [`rotateTo`](../commands/navigation_ja.md) のステップとして実行され、レポートにもその行が出る。アプリがその向きを許可していないと、そのステップで失敗する。`launchApp` / `restartApp` を呼ばないシナリオでは回転しない |
| `appearance` | string | 未指定(ライト) | 各シナリオの開始時の外観。`light` / `dark`。未指定でも各シナリオはライトで始まるので、ダークのままになっている端末も開始前にライトへ戻る。`--set appearance=dark` でも指定でき、`--profile` の有無は問わない。それ以外の値はエラーになり、実行されない。iOS では Simulator も実機も Xcode の `devicectl` で、Android では `cmd uimode night` で設定する。[注意点](#注意点)も参照 |
| `textSize` | string | 未指定(`default`) | 各シナリオの開始時の文字サイズ。`small` / `default` / `large` / `extraLarge` / `accessibility`。本文の文字の大きさをもとに、iOS の段階(`devicectl` の名前)と Android の倍率を次のように対応させている。`small` は small と 0.85、`default` は iOS の標準(large)と 1.0、`large` は extra-large と 1.15、`extraLarge` は extra-extra-extra-large と 1.3、`accessibility` は accessibility-large と 2.0。Android 14 以降は大きい文字ほど拡大が控えめになるので、見た目の大きさが両 OS で一致するとは限らない。iOS の `accessibility` は、そのシナリオの間だけ「より大きな文字」を有効にし、終わりに元の値へ戻す。`--set textSize=extraLarge` でも指定できる。アプリが受け取る値の一覧は [setTextSize の段階](../commands/navigation_ja.md#settextsize-の段階)の表にある。それ以外の値はエラーになり、実行されない。[注意点](#注意点)も参照 |
| `variants` | 配列 | 未指定(バリアントなし) | 表示条件に名前を付けて並べた一覧。すべてのシナリオを、それぞれの条件で実行する(詳しくは[バリアント](#バリアント))。各要素は `{ "name", "appearance"?, "textSize"?, "orientation"? }` で、実行の単位はシナリオ × バリアントになる |
| `homeOnStart` | bool | `--profile` 実行は `true`・プロファイル無しの `fleetest run` は `false` | 実行開始時に、各デバイスでホーム画面への移動(Home)を1回行う(一斉に起動した直後に、画面が黒いまま止まるのを防ぐ) |
| `playProtectBypass` | bool | `true` | Android の `adb install` で、Play Protect の確認(「アプリをセキュリティ確認のために送信しますか?」)が出ないようにする。インストールの間だけ端末の「USB 経由でアプリを確認」をオフにし、終わったら元に戻す(アプリは Google へ送られない)。`false` にすると、ツールは端末の設定を変更しない。その場合、release 署名の APK のインストールは端末側のダイアログで止まったままになる(ツールはそのダイアログに答えない) |
| `record` | bool | `--profile` 実行は `true`・プロファイル無しの `fleetest run` は `false` | 各ワーカーの画面を run 全体で録画し、シナリオごとのクリップに切り出す。物理 iPhone からは動画を取り出せないので、最初の操作の直前と、操作したステップ・失敗したステップの直後に撮った画面を、時刻どおりに並べたコマ送りのクリップになる(撮影1回ごとに約 50ms かかる)。Android の実機は通常どおり録画する。シミュレータ・エミュレータ・Android 実機で画面の録画を開始できなかったときも、警告を出してコマ送りに切り替える |
| `recordFailuresOnly` | bool | `false` | `record: true` のとき、失敗したシナリオ(frozen を含む)のクリップだけを残す |
| `recordBitrateKbps` | int | `1000` | 保存するクリップを再エンコードするときのビットレート |
| `recordFullResolution` | bool | `false` | `record: true` のとき、解像度を半分に下げずに保存する。テストの所要時間は変わらないが、クリップの容量と、すべてのテストが終わった後にクリップを切り出す時間が増える。どちらも画面の動きが多いほど大きくなる |
| `remoteControl` | object | — | ワークスペースの場所(`{ "workspace": "<path>" }`)。ワークスペースは常に使われ、省略時は `TestProjects/<プロジェクト>/workspace`。手元の run でも、`appPath` のアプリをここにコピーし、`scripts/run-setup.sh` / `run-teardown.sh` と `scripts/compose.yaml` をここから読み込む。[リモート実行](../../fleet/remote_runners_ja.md) 参照 |

## バリアント

`variants` を書くと、同じシナリオを複数の表示条件(外観・文字サイズ・向き)で、1回の run でまとめて実行できます。各バリアントには、名前と、変えたい値だけを書きます。選んだシナリオが、バリアントを書いた順に、バリアントごとに1回ずつ実行されます。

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

- 名前は必須です。英小文字・数字・ハイフンだけを使い、英小文字で始め(`[a-z][a-z0-9-]*`)、重複しないようにします。知らないキー・名前の重複・空の一覧・不正な値があると、実行前にエラーになります。すべての組み合わせを自動で作る書き方は無いので、実行したい組み合わせを並べて書きます。
- バリアントに書かなかったキーには、プロファイルの最上位にある同じキーの値を使い、それも無ければ基準の値(`light` / `default`)を使います。**こうして決まった値も、明示した値と同じように扱います**。端末をその値に設定できなければ、そのシナリオは失敗します(端末がダークのまま残っているのに、`default` という名前のバリアントが成功扱いになることはありません)。
- どれかのバリアントに `orientation` を書いたら、すべてのバリアントに書くか、プロファイルの最上位に `orientation` を書く必要があります。欠けていれば実行前にエラーになります。画面は `launchApp` / `restartApp` のたびに、そのバリアントの向きへ回転します(アプリを起動しないシナリオでは回転しません。ただし `@RunInOrder` のクラスでは、前のテストで回転した向きが、アプリを起動しない次のテストにも引き継がれます)。
- `variants` があるプロファイルでは、名前と実際の条件がずれるのを防ぐため、`--set appearance=` / `textSize=` / `orientation=` は使えません。値を変えたいときはバリアントを追加します。
- バリアントの結果・レポート・録画の名前は `<シナリオ ID>@<バリアント名>`(例 `<クラス名>.S0010@dark`)、JUnit のテストケース名はメソッド名に `[バリアント名]` を付けたもの(`S0010[dark]`。クラス名は入りません)です。`variants` が無い run では、名前にバリアント名は付きません。
- 実行するバリアントは `--variant <名前>`(複数回指定できます)で絞ります。シナリオとバリアントの組み合わせで絞るときは `--scenario <クラス名>.S0010@dark`(クラス全体なら `--scenario <クラス名>@dark`)を使います([テストの実行](../running/running_scenarios_ja.md))。`--failed` を付けると、失敗した単位(シナリオ × バリアント)だけを再実行します。
- **シナリオを書いている途中に、別の表示条件で1回確認するには、MCP の `ft_run_scenario` に `variant: "<名前>"` を渡します**(`profile` にはそのプロファイルを指定します)。端末をそのバリアントの表示条件に合わせて、シナリオを1回実行します。`variant` を省略すると、最初に書いたバリアントで実行し、そのことを応答に表示します。`variants` の無いプロファイルに `variant` を渡すとエラーになります。MCP での実行は、既定ではテキストの可視性検証をせず、プロファイルのスクリプトも実行しません。シナリオを完成とする前に、通常の run でも実行してください。
- シナリオの中でバリアントごとに値を変えたいときは、`currentVariant` を参照します([メモ](../commands/memo_ja.md))。

## 注意点

- プロファイルに `appearance` / `textSize` を書かなくても、各シナリオはどの端末でもライト・標準の文字サイズで始まります。ツールが各シナリオの前後に端末の値を読み、違っているものを設定し直すためです。各シナリオの後は、プロファイルの指定に関わらずライト・標準の文字サイズへ戻します(`@RunInOrder` のクラスのテストの間は[戻しません](#注意点))。そのため、run が終わった端末はライト・標準の文字サイズになり、run の前の値には戻りません。端末側をダークモードや大きな文字にしてテストしていた場合は、プロファイルに `appearance` / `textSize` を書いてください(書かないと、ダークで撮った学習用画像は合わなくなります)。MCP の `ft_run_scenario` も同じように動くので、他の `ft_*` で探索するときに端末を自分で設定した状態のまま使えるのは、最初に `ft_run_scenario` を実行するまでです。
- プロファイルに書いた値(`appearance` / `textSize`)を設定できないか、読み返して確認できないときは、そのシナリオは始まる前に失敗します。何も書いていない場合にライト・標準の文字サイズへ戻せないときは、実行ログに警告を出して run を続け、その端末では、何かの設定が成功するまで戻す操作を試みません。iOS の `inapp-boost` モードでは、設定値は変わっているのにアプリが元の値のままになる Simulator があります。このときは 5 秒待ってからそのシナリオを `failureKind=display-not-applied` で失敗にし、次のシナリオの前にその Simulator の SpringBoard を再起動します。失敗したシナリオは、結果を捨てて1回だけ再実行します。`xcuitest` モードと Android では、端末の設定値だけを確認します。動作を確認した環境は iOS 26.6.2 の実機・iOS 27.2 の Simulator・Android の Emulator と実機で、それより古い iOS や Simulator のランタイムでは確認していません。
- フックと run メモはバリアントをまたいで共有されます。`beforeAll` / `afterAll` はクラスごとに run で1回だけ実行され、`beforeAll` は最初に実行される単位の表示条件で、`afterAll` は基準の状態で動きます。`setUpDevice` は端末とクラスの組ごとに1回実行され、run メモは run 全体で1つです。バリアントごとに値を分けたいときは、メモのキーに `currentVariant` を含めます。
- 実行するデバイスを固定する属性(`@RunInOrder` など)を付けたクラスは、すべてのバリアントを同じデバイス(同じマシン)で、バリアントごとに続けて実行します(v1: t1, t2, t3 → v2: t1, t2, t3)。`@RunInOrder` の途中で失敗したときに中止されるのは、同じバリアントの残りのテストだけです。
- `@RunInOrder` のクラスでは、同じバリアントのテストの間は、表示条件(外観・文字サイズ)と、プロファイルかバリアントの `orientation: landscape` で回転した向きを戻しません。途中で戻して設定し直すと、Android では画面が作り直され、引き継ぐはずの状態が消えるためです。戻すのは、そのバリアントのテストがひととおり終わった後です(失敗・中断で終わったときも戻します)。テストの中で `setAppearance` / `setTextSize` / `rotateTo` を使って変えた値は、そのテストの終わりか次のテストの開始時に、バリアント(実行プロファイル)の値へ戻ります。`orientation` を書いていないときと `portrait` のときは、`rotateTo` で変えた向きはテストごとに元へ戻ります。MCP の `ft_run_scenario`・`fleetest api run --debug`・`--profile` を付けない実行では、テストの間も向きを戻します。そのため、`launchApp` / `restartApp` を呼ばないテストは端末の元の向きで実行され、そのことが応答か出力に表示されます。
- iOS のコントロールセンターで「このアプリのみ」に設定した文字サイズは、ツールからは分かりません。各シナリオの結果の `displaySettings` には、期待した値・読んだ値・開始前に設定したキーが残ります(シナリオの途中の `setAppearance` / `setTextSize` は含みません)。
- `slimSimulator` の設定は、Simulator の次の起動から有効になります。この run が起動した Simulator は、設定を変えた直後に1回だけ起動し直します。すでに起動していた Simulator は、別の用途で使われているかもしれないので起動し直さず、次に起動したときから有効になります。ツールが変更するのは決められた23個のサービスだけで、Simulator の中のそれ以外のものは変更しません。

## FM の使われ方

FM(Foundation Models)が呼ばれるのは、`fmTextVisibilityCheck` か `screenLooksLike` が `true` の
ときだけです。どちらも既定は `true` です。
FM をまったく使わずに実行したいときは、両方を `false` にします。
`fmTextVisibilityCheck` を `false` にしても、`ocrTextVisibilityCheck` が `true` なら、テキストの可視性検証は OCR だけで
実行されます(FM は呼ばれません)。`heal` は FM を使わないので、これらのキーの影響を受けません。
自己修復が既定で有効かどうかは、実行方法によって変わります。**`--profile` を使う実行では `heal` の既定が
ON**、プロファイルを使わない `fleetest run` では既定が OFF です。

`fleetest run --profile <name> --set <キー>=<値>` を使うと、プロファイルを書き換えずに、
この表のほとんどのキーを1回の実行だけ上書きできます(例: `--set heal=false`・
`--set fmTextVisibilityCheck=false`・`--set reportDir=/tmp/out`・`--set defaultTimeout=8`)。
値は上の表に示した型に合わせます。`--set` は複数回指定できます。

ほとんどのキーは、`--profile` が無くても `--set` で指定できます。ただし、実行
プロファイルのデバイス一覧やデバイスの準備処理が必要なキー(`iosMode`・`updateWebView`・
`wipeDataOnBloat`・`recoverCpuFallbackToGpu`・`app`・`slimSimulator`・`locale`・
`wipeDataThresholdGB`・`responseMeasurement`・`responseRepeat`)には `--profile` が必須です。`devices`/`remoteControl`/`variants` は
配列・オブジェクトなので、`<キー>=<値>` の形では指定できません(この3つはプロファイル JSON を
直接編集してください)。`record` には、`--profile` を付けるか、`--port` を2回以上指定する必要があります(接続が1つだけの実行では録画できないためです)。`reportDir` は、同じ設定の二重指定になるため、`--report-dir` と同時には指定できません。実行プロファイルのキー `app` はアプリ**プロファイル名**を指し、`fleetest run` の `--app-id` フラグとは別のものです。`--set` に知らないキーや型の合わない値を渡すとエラーになります(プロファイル JSON の中の
知らないキーは、警告を出して無視されます)。

## iOS のモード

既定のモードは `inapp-boost` です。XCUITest ブリッジに in-app ブリッジを加えたハイブリッド構成で、in-app ブリッジで実行できる操作は in-app ブリッジで速く実行し、できない操作は XCUITest ブリッジで実行します。`iosMode: "xcuitest"`
にすると、XCUITest ブリッジだけを使います。iOS の実機でも、アプリが**開発署名(get-task-allow)**
なら inapp-boost モードを使えます(アプリに注入するブリッジには、アプリと同じチームの証明書でツールが署名します)。
開発署名でないアプリ(TestFlight / App Store)では、自動で xcuitest モードに切り替わります。署名はアプリプロファイルの `appPathPhysical`(無ければ `appPath`)のパッケージで
調べます(`autoInstall: false` でも調べます)。どちらのパスも無いと、実機では xcuitest モードになります。ランナー機へディスパッチするときは、
ディスパッチする側の Mac がアプリの証明書でブリッジに署名して一緒に送るので、ランナー機に署名の鍵は必要ありません。

通常は既定の inapp-boost のままにしてください。xcuitest モードには次の違いがあります: キーボードが「非表示」であることを確定できない([キーボード](../commands/keyboard_assertion_ja.md))・WebView の HTML の id を `#id` で使えない([WebView](../selector/webview_ja.md))・iOS の Compose アプリでダブルタップが効かない([ジェスチャ](../commands/gestures_ja.md))。

### Link
- [index](../../index_ja.md)
