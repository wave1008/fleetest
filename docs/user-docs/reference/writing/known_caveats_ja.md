# 注意事項の一覧

[in English](known_caveats.md)

シナリオを書く前に、このページを必ず読んでください。各行は、そのコマンド・部品を使うときに気をつけることの要約で、リンク先に詳しい説明と書き方があります。
気づかないうちに誤る(緑のまま正しくない)ものは特に注意してください。該当するコマンドや部品を使うときは、リンク先の節も開いて確認します。
対象アプリのフレームワークに関わるものだけを見たいときは、[フレームワーク別の注意事項](framework_caveats_ja.md)を使います。

## コマンド

### アプリの検証(appIs)
- [bundle ID / package 名を直接書く](../commands/app_assertion_ja.md#注意点) — ニックネーム機構は無いので、`appIs` には bundle ID / package 名をそのまま渡します。
- [iOS の失敗メッセージには前面の bundle ID が出ない](../commands/app_assertion_ja.md#注意点) — Android は実際の前面 package 名が出ますが、iOS では取得できないので文言から実際のアプリは分かりません。
- [Android で前面アプリを読めない間は待ち続ける](../commands/app_assertion_ja.md#注意点) — `waitSeconds` まで読めなければ「読めなかった」という失敗になります。

### ifCanSelect, ios, android
- [ifCanSelect は既定で即時1回の判定](../commands/branch_ja.md#注意点) — 遅れて出る要素を待つなら `waitSeconds:` を渡さないと「無い」と判定されます。
- [ifCanSelect は出るかどうか決まっていない画面の無害化に使う](../commands/branch_ja.md#注意点) — 出るかどうか決まっていないダイアログやバナーの分岐は、専用の引数が無いので常に `ifCanSelect` で書きます。
- [ifCanSelect はスクロールして探さない](../commands/branch_ja.md#注意点) — `withScroll*` の中でも今の画面だけを照合し、画面外の要素は不成立(ブロック不実行)になります。
- [ifCanSelect / select は画面のツリーが空のとき失敗にし、手前の層は注記する](../commands/branch_ja.md#注意点) — `notExist` と同じく、ツリーが空(Android の全画面のキーボード)なら「判定できない」で失敗します。シート・メニュー・ダイアログの裏では分岐は「無い」のままで、注記 `absence-behind-modal` が付きます。
- [条件判定も宣言済みの割り込みを先に閉じる](../commands/branch_ja.md#注意点) — 覆われた要素は閉じてから判定されます。閉じないと気づかないうちに「無い」と読まれ、誤った分岐になるためです。
- [値や画面状態の分岐は2種類だけ](../commands/branch_ja.md#注意点) — 読んだ値には素の Swift `if`、画面に出ているかには `ifCanSelect` を使います。
- [ios { } / android { } は OS 固有の小さな差だけに使う](../commands/branch_ja.md#注意点) — 両 OS 共有のシナリオで片方だけに当てはまる確認をするときに使います。

### clearInput
- [Android で欄が候補一覧などの下にあると触らず失敗する](../commands/clear_input_ja.md#注意点) — フォーカスを当てるタップが候補を選んで別の欄を書き換えるので、先に一覧を閉じます。
- [入力欄でない要素(ボタン等)を指すと消す前に失敗する](../commands/clear_input_ja.md#注意点) — 事前タップで送信・購入ボタンを押す事故を防ぐための失敗です。入力欄を指して書きます。
- [値が入力を映さない欄は消した後も値が残って見える](../commands/clear_input_ja.md#注意点) — iOS の Material 3 の SearchBar 等では、OCR で欄に何も描かれていなければ注記付きで通り、ほかの文字が描かれている・伏せ字・キーボードが重なる・OCR がオフのときは失敗します。この確認は macOS 26 でも行います。
- [空白は検証できない](../commands/clear_input_ja.md#注意点) — 空白が欠けても検出されないので、空白が意味を持つ値は `valueIs` で確認します。
- [type は既定で置き換える](../commands/clear_input_ja.md#注意点) — 先に欄を空にします(入力の直前に読んだ画面で欄が空と分かれば省くので、空の欄への入力で余分にはかかりません。必ず消すなら `fastReplace: false`)。追記するときは `replace: false` を渡します(複数行の欄へ何手かに分けて入力するときに必要です)。
- [空の行を消すと、行ごと無くなるアプリがある(iOS)](../commands/clear_input_ja.md#注意点) — 空に見える欄でも消す操作は削除キーを送ります。`type` に `replace: false` を付けるか、先に欄をタップします(タップで足りる条件はリンク先にあります)。
- [Flutter の iOS ビルドは XCUITest ブリッジへ自動で切り替わる](../commands/clear_input_ja.md#注意点) — in-app ブリッジでは欄を消せないため、この1コマンドだけ1〜2秒余分にかかります。
- [settle: false は操作後の落ち着き待ちを省く](../commands/clear_input_ja.md#注意点) — 早く戻る代わりに、次のステップが動いている最中の画面を見ることがあります。

### describeCommand, procedure, beforeEach, afterEach, beforeAll, afterAll, setUpDevice, tearDownDevice
- [procedure { } は失敗後に走らせたくない処理の置き場](../commands/descriptors_ja.md#注意点) — シーンのブロックに直接書いた生の Swift は、前段が失敗しても実行されます。
- [beforeAll() で設定したプロパティは他のシナリオから見えない](../commands/descriptors_ja.md#注意点) — 値の受け渡しは `writeRunMemo` / `readRunMemo` を使い、失敗するとそのクラスの残りは実行されず失敗になります。
- [setUpDevice() で設定したプロパティも他のシナリオから見えない](../commands/descriptors_ja.md#注意点) — 値は `writeRunMemo` / `readRunMemo` で渡し(`setUpDevice()` では書けません)、失敗すると同デバイスの同クラスの残りは失敗として記録されます。
- [afterEach() は @Test が失敗した後でも実行される](../commands/descriptors_ja.md#注意点) — アプリの終了など、成否に関わらず必要な後片付けに使います。
- [tearDownDevice() は専用プロセスで走り、合否に数えない](../commands/descriptors_ja.md#注意点) — run メモを読めます。`setUpDevice()` が失敗しても走ります。デバイスが使えなくなった場合や run を中断した場合は走りません。
- [@Deleted / @Draft は一括実行から除外される](../commands/descriptors_ja.md#注意点) — 完全一致 ID を明示したときだけ実行できます。
- [手順の説明は scene の題名に書く](../commands/descriptors_ja.md#注意点) — 説明は scene の題名に書きます。

### exist, notExist, countIs
- [exist の戻り値は text・value・id の検証にチェーンできる](../commands/existence_assertion_ja.md#注意点) — 各検証コマンドのページを参照してチェーンします。
- [exist / notExist / countIs は常にセレクタを取る](../commands/existence_assertion_ja.md#注意点) — 直前に取得した要素へ暗黙に効く形は無いので、毎回セレクタを書きます。
- [読み込み中の骨組みの行は本物と同じ id で、exist が読み込み前に通る](../commands/existence_assertion_ja.md#注意点) — 完了の判定に使わず、`enabledIsTrue()` か読み込み済みの件数の echo で確認します。
- [iOS の inapp-boost では OS の編集メニューの「無い」を確認できない](../commands/existence_assertion_ja.md#注意点) — Cut / Copy / Paste が出ていても `notExist` / `countIs(…, 0)` は通ります。確認するなら xcuitest モードを使います。
- [notExist は可視性を見ない](../commands/existence_assertion_ja.md#注意点) — 別のモーダルに覆われてツリーに残っている要素は「まだある」と扱われ、待ち時間後に失敗します。
- [モーダルの裏で通った「無い」には absence-behind-modal の注記が付く](../commands/existence_assertion_ja.md#注意点) — 裏の要素がツリーから外れると、要素が在っても `notExist` が通ります。合否は変わらないので注記を確認します。
- [コンテナや基準が画面に無いまま通った「無い」には absence-reference-missing の注記が付く](../commands/existence_assertion_ja.md#注意点) — `notExist("#list >> りんご")` は `#list` が画面に無くても通ります。先にコンテナがあることを確認します。
- [Android で別アプリの画面を読んで通った「無い」には注記が付く](../commands/existence_assertion_ja.md#注意点) — 前面がテスト対象でないと、検証は対象について何も言っていません。合否は変わらないので注記を確認します。
- [iOS でシナリオが止めたアプリへの「無い」には absence-on-stopped-app の注記が付く](../commands/existence_assertion_ja.md#注意点) — 止めたのはシナリオ自身なので、画面を読まずに通り、アプリに要素が無いのは事実です。画面を確認するなら先にアプリを起動します。
- [スクロールする一覧の中を数えた countIs には count-in-scrolling-list の注記が付く](../commands/existence_assertion_ja.md#注意点) — 見えている行の数は画面の大きさ・向きで変わるので、別の端末では別の数になりえます。画面の大きさに依らないものを数えます。
- [先頭だけが描かれた文字の扱い(省略記号・半分以上は緑、注記付き)](../commands/existence_assertion_ja.md#注意点) — 末尾が省略記号なら緑(`text-ellipsized`)、描かれたのが期待の半分より多いと緑(`text-partially-hidden`)、半分以下は失敗です。大部分を隠す画面は `visibility: .any` を使います。
- [exist のセレクタに一致する要素が複数あれば、どれか1つの文字が見えていれば緑](../commands/existence_assertion_ja.md#注意点) — 最初の一致が見えなければ残りの一致を確認します。`[n]` と相対セレクタはその1つだけを確認します。
- [screen rendering check の赤はシナリオの誤りではない](../commands/existence_assertion_ja.md#注意点) — iOS Simulator の描画が壊れて文字が描かれていない事実です。書き換えずにもう一度実行し、続けば Simulator を起動し直します。
- [exist(sel, visibility: .hidden) は描かれていないことを確認する](../commands/existence_assertion_ja.md#注意点) — ボタン・画像・説明だけのラベル・文字の無い入力欄は画面外のとき以外は判定できずに失敗します(`notExist` か `.any` を使います)。キーボードに隠れるかは画面の大きさで変わります。文字の位置に模様があるとき(グラデーションや画像の上の透明な文字)・別の文字や文字の一部が読めたとき・画面全体が描かれていないときも判定できない側です。消えたことの確認は `notExist` です。
- [countIs は番号 [n] を使わず、相対セレクタは多くても1と数える](../commands/existence_assertion_ja.md#注意点) — n 番目が無いことは `notExist` で、一覧の中の数は `#list >> 項目` で確認します。
- [ラベルの指定は入力欄の値に一致しない](../commands/existence_assertion_ja.md#注意点) — 欄に残った文字があっても `notExist("文字")` は通ります。欄の中身は `valueIs` で確認します。
- [`#id` で指しても可視性検証はラベルが描かれているかを見る](../commands/existence_assertion_ja.md#注意点) — Android の View・Compose の部品の読み上げ用のラベルは描かれた文字を求めません。Flutter のアプリと部品の種類が分からない端末では、描かれないラベルの要素は失敗します。あることだけなら `visibility: .any` です。
- [可視性検証は、枠の中に濃淡があれば文字を読まずに緑にする](../testclass/text_visibility_check_ja.md#制限) — 要素ツリーに現れない板に覆われた文字・ぼかした文字・半分だけの文字・途中で切れた文字は、読めなくても緑です。
- [iOS の inapp-boost のツリーには部品の中の飾りの画像が出ない](../commands/existence_assertion_ja.md#注意点) — 検索バーの虫眼鏡などは xcuitest モード(MCP の画面操作など)のツリーにだけ出て、本番の run で `element not found` になります。部品そのものを確認します。

### fake
- [fake を使ったパスでは本物のサーバーをテストしていない](../commands/fake_ja.md#注意点) — 本物のサーバーの応答が変わってもテストは成功します。`fakes: false` での実行と組み合わせます。
- [fake に指定したパスへのリクエストには、すべて f.on が必要](../commands/fake_ja.md#注意点) — 足りないとシナリオが失敗します。必要なパスだけを指定します。
- [fake はリクエストが送られる操作より前に書く](../commands/fake_ja.md#注意点) — それまでのリクエストには本物のサーバーが応答します。1回も使われなかった `fake` は警告だけです。
- [dry-run では fake の state は初期値のまま](../commands/fake_ja.md#注意点) — 空の配列の要素を読むと異常終了します。`first` や `count` を使います。
- [clearStubs() を呼んでも fake は無効にならない](../commands/fake_ja.md#注意点) — `fake` とその状態は、シナリオが終わるまで残ります。
- [fake の状態は次のシナリオに引き継がれない](../commands/fake_ja.md#注意点) — 必要な状態は、シナリオごとに `state` の初期値か `update` で用意します。
- [fakes: false で実行すると、fake の state・update・send を使う行は失敗する](../commands/fake_ja.md#注意点) — `if shop.isEnabled` の中に書きます。
- [fake のブロックの中ではコマンドを使えない](../commands/fake_ja.md#注意点) — 処理は30秒、本文と WebSocket のメッセージは 8 MiB までです。超えたときやエラーが起きたときは、シナリオが失敗します。
- [キャッシュがあると fake にリクエストが届かないことがある](../commands/fake_ja.md#注意点) — `clearAppData()` でキャッシュを消してからテストします。
- [Socket.IO などを使うアプリでは、fake でもその形式のままメッセージを読み書きする](../commands/fake_ja.md#注意点) — 接続の開始や死活確認のメッセージも `f.onConnect` と `f.onMessage` に書きます。
- [Ktor の CIO エンジンを使う iOS アプリは、WebSocket を突然切断すると落ちることがある](../commands/fake_ja.md#注意点) — 原因はアプリの側の SIGPIPE です。Darwin エンジンを使うか、アプリで SIGPIPE を無視します。
- [fake を使えるデバイスと通信の種類は stub と同じ](../commands/fake_ja.md#注意点) — 実機と、アプリが HTTPS で接続するサーバーには使えません。シナリオが終わるとアプリを終了します。

### 画像で探す(findImage, findImages, existImage)
- [記録の距離を threshold の目安にする](../commands/find_image_ja.md#注意点) — 記録には距離と比べた候補の数が出ます。見つからないときは最も近かった距離が出ます。
- [文字だけが違う同じ形の部品は別の行を取得することがある](../commands/find_image_ja.md#注意点) — 距離が既定の `threshold`(0.15)を下回るためです。記録の距離を見て `threshold: 0.03` などに絞ります。
- [学習用画像は OS の版・画面の倍率ごとに採る](../commands/find_image_ja.md#注意点) — 版が違うと距離が離れます。版ごとの学習用画像を同じラベルのフォルダへ足せば、両方の端末で取得できます。
- [画面の幅が違う機種では見つからないことがある](../commands/find_image_ja.md#注意点) — タブレット・横向き・折りたたみ端末では部品の大きさや形が変わります。回す機種や向きごとの学習用画像を同じラベルのフォルダへ足します。
- [バリアントの run ではそのバリアントで撮った学習用画像を同じフォルダへ足す](../commands/find_image_ja.md#注意点) — `existImage` / `imageIs` が失敗したとき、そのバリアントの画像が無ければ失敗文が `ft_capture_element` の `variant` で足せると言います。既にあって合わないときは追加で撮らず、画面の崩れを確認します。`findImage` / `findImages` は言わないので、記録の注記(`nearest template …`)の使った学習用画像のファイル名を見ます。
- [findImage の waitSeconds の既定は 0(今の画面を1回だけ見る)](../commands/find_image_ja.md#注意点) — `findImages` は待ちません。`existImage` は実行プロファイルの既定の待ちに従います。画面切り替え直後は `findImage` に `waitSeconds: 3` のように秒数を渡して待ちます。
- [existImage の失敗時は最も近かった距離と使った画像が出る](../commands/find_image_ja.md#注意点) — 失敗文言に距離と `threshold` が出て、判定に使ったスクリーンショットがレポートに添えられます。
- [withScrollDown { } の中ではスクロールしながら探す](../commands/find_image_ja.md#注意点) — 今の画面だけを見るなら `scroll: .noScroll` を渡します。
- [スクロールして探すときは scroll: を渡す](../commands/find_image_ja.md#注意点) — `findImageWithScrollDown` のような別名は無く、`findImage("[Icon]", scroll: .down)` と書きます。
- [学習用画像が1枚も無いと設定の誤りとして失敗する](../commands/find_image_ja.md#注意点) — ラベルのフォルダに学習用画像を置いてから使います。
- [Vision が一時的におかしな特徴量を返すことがある](../commands/find_image_ja.md#注意点) — Mac の負荷が高いときに出ます。待って探し直し、戻らなければ失敗します(注記 `vision-anomaly-retried`)。
- [スクリーンショットが一色だと撮れていないとみなして比べない](../commands/find_image_ja.md#注意点) — 待って撮り直し(注記 `blank-screenshot-retaken`)、それでも一色なら失敗します。
- [inapp-boost モードでの画像の撮り方はテキストの可視性検証と同じ](../commands/find_image_ja.md#注意点) — 覆われた要素は、画面全体の画像では覆いの画像として比べられます。
- [見つけた要素にセレクタがあれば検証をつなげられる](../commands/find_image_ja.md#注意点) — id か一意なラベルがある要素には `textIs` などをチェーンできます。
- [見つけてから画面が動くと tap() は古い座標を押す](../commands/find_image_ja.md#注意点) — 見つけた直後にタップします。
- [候補の切り出しはアクセシビリティ要素の枠](../commands/find_image_ja.md#注意点) — アクセシビリティに出てこない部品は探せません。

### flick
- [flick はコンテンツを見ないジェスチャ](../commands/flick_ja.md#注意点) — 要素が見つかるまで探す `scroll*` と違い、速い1ストロークを送るだけで、既定の時間は `swipe` より短いです。
- [対象領域は scrollFrame: で指定する](../commands/flick_ja.md#注意点) — `scroll` と同じセレクタ式で指します。
- [flick は端に着いたかを判定しない](../commands/flick_ja.md#注意点) — 並べて送っても到達は分かりません。フリックした後は自分で到達先を検証します。

### マップ・キャンバス系のジェスチャ(doubleTap, pinchIn, pinchOut, gesture, hold)
- [iOS の xcuitest モードでは Compose Multiplatform の `doubleTap` が効かない](../commands/gestures_ja.md#注意点) — 既定の inapp-boost モードでは動きます。
- [Android のピンチの倍率は指定より 1〜2 割小さく出る](../commands/gestures_ja.md#注意点) — 一致でなく範囲で確認します。
- [iOS の `gesture` では、指が1本も触れていない時間が書いた長さと少しずれることがある](../commands/gestures_ja.md#注意点) — 正確な間隔を前提にしません。決まった時間内に2回押す必要があるなら `doubleTap` を使います。
- [iOS の `setPickerValue` は、値で合わなかったホイールを押して隣の行を確認する](../commands/gestures_ja.md#注意点) — 値の指定で動かないホイールで届くのは隣の行までです。遠い行は中心から1行ずれた所を押して1行ずつ回します。
- [`setPickerValue` が回すのはホイール1本だけ](../commands/gestures_ja.md#注意点) — ピッカー全体ではなくホイール自体(`.pickerWheel[n]` か `#id`)を指してください。複数のホイールやホイールでない要素は、何も送る前に拒否します。
- [Android の `setPickerValue` は他のホイールを戻すことがある](../commands/gestures_ja.md#注意点) — 回している間に1行だけ動いたホイール(分が 59 と 00 の境を越えたときの時、午前・午後)は、元の値へ戻して警告に残します。それ以外の変化は警告に出すだけです。
- [スライダーは `swipeBy` では動かないことがある](../commands/gestures_ja.md#注意点) — `swipeBy` は要素の中心を挟んでスワイプするので、つまみが中心に無いと動きません。値は `setSliderValue` で合わせます。
- [`setSliderValue` はスライダーの帯をタップすることがある](../commands/gestures_ja.md#注意点) — アクセシビリティの操作で動かせないスライダーは、帯の上のタップで値を合わせます(途中の値を通ります)。
- [`setSliderValue` はスイッチと文字入力欄を受け付けない](../commands/gestures_ja.md#注意点) — 何も送りません。Android で重なった範囲スライダーのつまみは、どちらを指定したか決められないときだけ失敗します。
- [`setSliderValue` / `setPickerValue` は `scroll:` を持たない](../commands/gestures_ja.md#注意点) — 画面の外の部品は先に `scrollTo()` で出すか、`withScrollDown { }` で包みます。
- [スナップショットに値が出ないスライダーは setSliderValue で合わせられない](../commands/gestures_ja.md#注意点) — iOS の xcuitest モードの Flutter のスライダーがこれにあたります。既定の inapp-boost モードでは合わせられます。
- [React Native の `@react-native-community/slider` は iOS ではどちらのモードでも setSliderValue で合わせられない](../commands/gestures_ja.md#注意点) — スナップショットに値の無い `other` として出ます。値は画面の表示で確認します。
- [setSliderValue の値は割合の小数でなくスナップショットに出る数](../commands/gestures_ja.md#注意点) — `75%` と出るスライダーには `75` を渡します。
- [範囲スライダー(つまみ2本)は入れ物を指すと動かさずに失敗にする](../commands/gestures_ja.md#注意点) — つまみを1つ指定します(Flutter は `#range_slider >> .slider[1]`・Compose Multiplatform はつまみのラベル。Android では `.slider[1]` の形でも指定できます。失敗メッセージに書き方が出ます)。iOS の Compose Multiplatform のつまみは1段で値を飛び越して合わせられないことがあり、そのときは `gesture` のドラッグと表示の正規表現で確認します。
- [離す速さで結果が変わる部品はモードで結果が分かれる](../commands/gestures_ja.md#注意点) — 途中までスワイプするとボタンが出る行は inapp-boost で削除まで走り、xcuitest(MCP の確認)ではボタンで止まることがあります。本番と同じモードで確認し、ボタンだけなら小さめの比率にします。
- [Android では別のアプリに効いた操作に注記 `acted-on-other-app` が付く](../commands/gestures_ja.md#注意点) — 別のアプリが前面にあると、ジェスチャ・`flick*`・`swipe`・`back()`・`waitForSettle()` はこの注記付きで通ります。`tap(x:y:)` には付きません。
- [settle: false は操作後の落ち着き待ちを省く](../commands/gestures_ja.md#注意点) — 早く戻る代わりに、次のステップが動いている最中の画面を見ることがあります。

### 画像の検証(imageIs)
- [学習用画像が無いと待たずに失敗する](../commands/image_assertion_ja.md#注意点) — `label` を含むラベルの学習用画像も必要で、無いと待たずに失敗します。
- [失敗の文言に分類されたラベルと確信度が出る](../commands/image_assertion_ja.md#注意点) — 文言を見て、学習用画像とのずれを判断します。
- [バリアントの run の `imageIs` の失敗は、そのバリアントの画像の有無も示す](../commands/image_assertion_ja.md#注意点) — 無いときだけ `ft_capture_element` の `variant` で撮って追加します。

### installApp, removeApp, clearAppData
- [iOS の inapp-boost では installApp() の直後に launchApp() を呼ぶ](../commands/install_app_ja.md#注意点) — インストールでアプリの中のブリッジが終了し、再起動まで tap などが届きません。
- [入れ直しても権限は戻らない](../commands/install_app_ja.md#注意点) — iOS Simulator は再インストールしても許可が残ります。権限から戻すなら `clearAppData()` を使います。
- [clearAppData() は権限も未許可へ戻す](../commands/install_app_ja.md#注意点) — 権限ダイアログが再び出るので、初回起動の権限フローの検証に使えます。
- [iOS 実機の clearAppData() はアプリを入れ直して消す](../commands/install_app_ja.md#注意点) — 時間がかかり、アプリプロファイルの `appPathPhysical` と `--profile` が必要で、有効な入れ元が無ければアンインストールせずに失敗します(注記 `reinstalled-to-clear-data`)。
- [キーチェーン / Keystore の値は clearAppData() で消えない](../commands/install_app_ja.md#注意点) — オンボーディング判定をそこに置くアプリでは初回起動が再現しません。
- [iOS Simulator では WebView の Cookie が clearAppData() で消えない](../commands/install_app_ja.md#注意点) — Web のログイン状態が次に持ち越されることがあります(注記 `webview-cookies-kept`)。必要ならシナリオでログアウトします。
- [fleetest 自身のブリッジは removeApp / clearAppData の対象にできない](../commands/install_app_ja.md#注意点) — ブリッジの ID を渡すと何も送らずに失敗します。消すとデバイスを操作できなくなるためです。
- [自分のテスト対象アプリを removeApp() で消すと以降が壊れる](../commands/install_app_ja.md#注意点) — そこでシナリオを終える意図があるときだけ呼びます。
- [Android のインストール中だけ Play Protect の検証を切る](../commands/install_app_ja.md#注意点) — アプリは Google へ送られず、終わると設定を元に戻します。有効のままだと `adb install` がダイアログで止まります。この切り替えを止めるには `playProtectBypass` を false にします。

### iOS のシステムアラート(iosAlertHandler)
- [1つの登録で既定2枚まで閉じ、残りはシナリオの終わりまで残る](../commands/ios_alert_handler_ja.md#注意点) — 残っている間に一致しないアラートが前に出ると、そのステップは失敗します。1枚だけなら `times: 1` を指定します。
- [抑止中(suppressHandler / disableHandler)は登録したボタンも押さない](../commands/ios_alert_handler_ja.md#注意点) — 覆われているかの確認は残るので、裏のアプリを操作するステップは失敗します。
- [同じタイトルにボタン違いで複数登録してよい](../commands/ios_alert_handler_ja.md#注意点) — 出ているアラートのボタンに合うものが押されます。
- [空または * と見えない文字だけの分岐は宣言時に失敗する](../commands/ios_alert_handler_ja.md#注意点) — どのアラートにも一致してしまうためです。具体的な文言を書きます。
- [作成中と本番で出る許可のアラートは同じとは限らない](../commands/ios_alert_handler_ja.md#注意点) — 許可は端末ごとに覚えられるので、アプリが求めうる許可をそれぞれ登録します。
- [連絡先の許可で「続ける」を押すと共有の画面が出て、アプリを覆う](../commands/ios_alert_handler_ja.md#注意点) — アラートではないので `iosAlertHandler` では閉じられません。連絡先の許可は「許可しない」で答えます。
- [登録が無くても、対象を待ったタップは待つ間に出たアラートで失敗する](../commands/ios_alert_handler_ja.md#注意点) — 裏のアプリへは押しません。文言が挙げるアラートを登録します。
- [アラートのボタンと同じセレクタに当たる要素が裏のアプリにもあると、登録が無いときは裏が押される](../commands/ios_alert_handler_ja.md#注意点) — アラートのボタンは、アプリの画面に無い文言で指定します。

### irregularHandler
- [操作の待機中・検証の待機中のどちらでも発火する](../commands/irregular_handler_ja.md#注意点) — 検証のポーリング中に開いたモーダルも、タップ中に開いたものと同じように閉じられます。
- [`times:` を書かなければシナリオの終わりまで何度でも閉じる](../commands/irregular_handler_ja.md#注意点) — 残しても遅くなりません。1回で外すなら `times: 1` を指定します。
- [`times:` とは別に、1ステップで閉じるのは最大10回まで](../commands/irregular_handler_ja.md#注意点) — 2回(`times: 1` なら1回)閉じても残れば諦め、「完全には閉じられなかった」と記録します。
- [欄を指定しない `type` / `clearInput` と `pressEnter` の前でも閉じる](../commands/irregular_handler_ja.md#注意点) — 入力中の欄があれば閉じずに送ります。入力できる欄がまだ画面に無い間は、遅れて出る割り込みを最大 1.5 秒待ちます。
- [座標の操作、対象を指定しない `swipe` / `scroll` / `flick`、`back()` の前では閉じない](../commands/irregular_handler_ja.md#注意点) — 先に検証か、対象を指定した操作を置きます。
- [閉じるボタンに押せる部分が無ければ押さない](../commands/irregular_handler_ja.md#注意点) — 隠れているかソフトキーボードの下にある場合です。理由を注記に残し、次に画面を読んだときに閉じ直します。スクロールやキーボードを閉じる操作はしません。iOS の `inapp-boost` モードだけは、キーボードの下のボタンも押します(Web ページの中は除く)。
- [条件判定も割り込みを閉じてから答える](../commands/irregular_handler_ja.md#注意点) — 閉じないと覆われた対象が気づかないうちに「無い」と読まれ、誤った分岐になります。
- [OS のシステムダイアログ(権限の許可等)には効かない](../commands/irregular_handler_ja.md#注意点) — 別プロセスが描画するため対象外です。`iosAlertHandler` を使います。
- [閉じるタップの直前に iOS のシステムアラートが出てもステップは失敗しない](../commands/irregular_handler_ja.md#注意点) — タップは届いていないので見送り、アラートを `iosAlertHandler` の登録で閉じてから閉じ直します。登録が無ければアラートの失敗になります。
- [iOS の別ウィンドウのモーダルはツリーに現れるが、全面を覆うと背面がツリーから消える](../commands/irregular_handler_ja.md#注意点) — 背面の `exist` やタップは失敗するので誤成功にはならず、モーダルを閉じてから操作します。

### キーボードの検証(keyboardIsShown, keyboardIsNotShown)
- [表示 / 非表示はブリッジが申告する枠で決まる](../commands/keyboard_assertion_ja.md#注意点) — 枠が画面の外なら非表示で、どちらも不明なときは失敗します。iOS の xcuitest モードでは閉じたことを確定できないことがあるので、閉じた確認は inapp-boost モード(または Android)で書きます。
- [keyboardIsNotShown は notExist と同じ「無い」の検証](../commands/keyboard_assertion_ja.md#注意点) — アプリを止めた後は注記 `absence-on-stopped-app`(iOS)/ `absence-checked-on-another-app`(Android)付きで通り、`home()` / `back()` / `appSwitcher()` で離れた後はアプリが前面に戻るまで失敗にします。

### launchApp, restartApp, terminateApp, openURL
- [launchApp は起動済みでも常にプロセスを終了して起動し直す](../commands/launch_app_ja.md#注意点) — 前面化ではないので、どの呼び出しもエントリー画面から始まります。ただし前の画面を復元するアプリ(OS の標準アプリの連絡先・メモ等)は復元されるので、直後に一覧へ戻す手順を置きます。
- [OS の標準アプリは端末の版・言語・既存のデータ・初回の案内で画面が変わる](../commands/launch_app_ja.md#注意点) — 作成した端末と同じ版・言語で回し、自分で作ったデータを固有の名前で指し、初回の案内は `ifCanSelect` で閉じます。
- [シナリオの最初に launchApp() を書く](../commands/launch_app_ja.md#注意点) — iOS の inapp-boost では、何も起動していないシナリオの最初のステップは、アプリが前面に無いと失敗します。
- [launchApp はアプリのデータを消さない](../commands/launch_app_ja.md#注意点) — 消えるのはプロセスと画面の状態だけです。データを消すのは `clearAppData()` です。
- [iOS の inapp-boost で他のアプリを launchApp / restartApp すると失敗する](../commands/launch_app_ja.md#注意点) — in-app ブリッジは別のアプリを駆動できません。そのアプリの手順は別のシナリオに分けます。
- [fleetest 自身のブリッジは launchApp / restartApp の対象にできない](../commands/launch_app_ja.md#注意点) — ブリッジの ID を渡すと何も送らずに失敗します。
- [既定アプリは実行プロファイルの app → アプリプロファイル → platform の順で決まる](../commands/launch_app_ja.md#注意点) — `@TestClass` に `app:` は書けないので、同じシナリオを別プロファイルで回すとアプリが変わります。複数のアプリを扱うなら bundle ID を渡すか、アプリごとの実行プロファイルを使います。
- [terminateApp() の後の条件と「無い」の検証は止めた答えになる](../commands/launch_app_ja.md#注意点) — `ifCanSelect` / `select` は「無い」(注記 `the app was stopped by terminateApp`)、`notExist` / `countIs(…, 0)` / `keyboardIsNotShown` は注記 `absence-on-stopped-app`(iOS)/ `absence-checked-on-another-app`(Android)付きで通ります。
- [Android の openURL は、対象アプリが URL を受けられないとき package なしで配る](../commands/launch_app_ja.md#注意点) — 別のアプリのスキームはそのアプリへ届く(iOS と同じ)。`openURL` のステップに `open-url-sent-without-package`、対象アプリが戻る前にそのアプリの画面で通った `exist` / `tap` に `opened-url-landed-on-another-app` の注記が付く。
- [openURL はプロセスを再起動しない](../commands/launch_app_ja.md#注意点) — 起動済みのアプリへディープリンクを届ける用途です。`launchApp(url:)` は先に再起動します。
- [ブラウザでは openURL で開いたページが履歴に積まれないことがある](../commands/launch_app_ja.md#注意点) — 戻る・進むの検証はリンクかアドレスバーで移ります。
- [初回の openURL で iOS Simulator の確認アラートが出ることがある](../commands/launch_app_ja.md#注意点) — 自動了承されます。向け直せなかった場合は注記 `open-url-session…` が付き、続く操作が届かないことがあります。
- [未起動のアプリへの openURL は想定用途ではない](../commands/launch_app_ja.md#注意点) — 未起動から URL で開く検証には `launchApp(url:)` を使います。
- [URL を届けた後にアプリが落ちていたら openURL が失敗する](../commands/launch_app_ja.md#注意点) — Simulator と Android で確認します。iOS の実機は次の操作で失敗します。

### home, back, appSwitcher, tapAppIcon, rotateTo, setAppearance, setTextSize, fold, unfold, hinge
- [home() 等の後はアプリを前面へ戻してから操作する](../commands/navigation_ja.md#注意点) — iOS の inapp-boost と Android で、アプリが前面にない間は `select` や `notExist` などが拒否されます。
- [back(settle:) の確実さは画面による](../commands/navigation_ja.md#注意点) — iOS の自前描画のナビバーの画面は戻れないことがあります(アプリ内の戻るボタンを `tap()`)。Android はキーボードが開いていると1回目の `back()` がそれを閉じるだけで消費されます。
- [Android の back() は戻れる画面が無いとアプリを抜ける](../commands/navigation_ja.md#注意点) — ブラウザの新しいタブでは、タブを閉じずに前のアプリへ移ります。タブはタブの一覧の閉じるボタンで閉じます。
- [back() の前後で画面が変わらなくても失敗しない](../commands/navigation_ja.md#注意点) — 注記が付くだけです。アプリ自身の戻るボタンを `tap` するか、`back()` をもう一度呼びます。
- [back() の注記(back-stayed-on-screen など)](../commands/navigation_ja.md#注意点) — 失敗にはならないので、注記が出たらどの画面に着いたかを自分で確認します(メニューを閉じただけ = `back-closed-layer`・避けられる高さが無く、ボタン等を横切ってスワイプした = `back-crossed-tappables`・戻る身振りの無い画面なのでスワイプしなかった = `back-no-gesture` も同じ)。
- [tapAppIcon の探索順](../commands/navigation_ja.md#注意点) — 現在の画面、Android はドロワー、iOS はページ送りと App ライブラリの順に探します。
- [iOS の tapAppIcon はホームの手前のシステムアラートの名前を挙げて失敗する](../commands/navigation_ja.md#注意点) — アラートが出ている間はアイコンがツリーに無いので、先にアラートを処理します。
- [tapAppIcon はホーム画面のツリーが表示中の画面と一致しないと実行しない](../commands/navigation_ja.md#注意点) — 内蔵画面が2枚の Simulator でツリーの画面の大きさが違うと失敗します。
- [Android の tapAppIcon は覆われた・切れたアイコンを押さない](../commands/navigation_ja.md#注意点) — 中心が覆われず枠が切れていないものだけを押し、他アプリでランチャーが前面のままなら失敗します。
- [terminateApp() 等で止めた後の iOS の back() 等は実行せずに失敗する](../commands/navigation_ja.md#注意点) — 止めた後は `launchApp()` でアプリを起動してから操作します。
- [rotateTo が契約するのはアプリの UI の向き](../commands/navigation_ja.md#注意点) — 実機の傾きではありません。値は `.portrait` / `.landscape` の2つだけです。
- [iOS の rotateTo はアプリが止まっていてもホーム画面が前面でも失敗しない](../commands/navigation_ja.md#注意点) — 端末の向きだけを変え、アプリの画面が追従したかは確認せず、ステップに注記が付きます。
- [rotateTo は向きが変わるまで待ってから返る](../commands/navigation_ja.md#注意点) — 向きが変わったことを別に待つ必要はありません。
- [回転は終了時に元の向きへ自動で戻る](../commands/navigation_ja.md#注意点) — Android は自動回転の設定も戻します。
- [アプリがその向きを許可していないと回らない](../commands/navigation_ja.md#注意点) — Android は禁じていれば待たずに失敗し、理由にアプリの宣言を示します。
- [回転の間、Android は自動回転を切る](../commands/navigation_ja.md#注意点) — 切らないと角度が保持されないためです。
- [settle: false は操作後の落ち着き待ちを省く](../commands/navigation_ja.md#注意点) — 早く戻る代わりに、次のステップが動いている最中の画面を見ることがあります。
- [`setAppearance` / `setTextSize` は端末全体を変え、シナリオごとの終わりに元へ戻る](../commands/navigation_ja.md#注意点) — 終わりに light / `.default` へ戻ります。全シナリオに効かせるなら実行プロファイルの `appearance` / `textSize` を使います。
- [`setAppearance` / `setTextSize` は run や端末のフックの中では使えない](../commands/navigation_ja.md#注意点) — `beforeRun` / `afterRun` / `setUpDevice` / `tearDownDevice` / `beforeAll` / `afterAll` の中ではステップが失敗します(各シナリオの後に基準へ戻すので、最初のテストにしか効かないため)。
- [`setAppearance` / `setTextSize` で画面が作り直されることがある(多くは Android)](../commands/navigation_ja.md#注意点) — アプリが `configChanges` に `uiMode` / `fontScale` を宣言していないと Activity が作り直され、メモリだけの状態は失われます。画面の状態を保存しないアプリは最初の画面に戻るので、表示条件はシナリオの最初に変えるか、変えた後にアプリを起動し直して目的の画面を開き直してください。Android に限らず、React Native の iOS(iPad)でも変更の後にアプリがホームへ戻った例があります(観測1件)。目的の画面へ移った後で変えたときは `launchApp()` で開き直します。
- [`beforeEach` / `afterEach` の中では `setAppearance` / `setTextSize` を使える](../commands/navigation_ja.md#注意点) — テストごとに走るので、クラスの全テストに効きます。
- [`setAppearance` / `setTextSize` が確認するのは端末の設定値で、アプリの表示ではない](../commands/navigation_ja.md#注意点) — 配色を外観に追従させないアプリはダークで文字が読めなくなり、テキストの可視性検証がステップを失敗にします(正しい失敗)。
- [MCP(`ft_run_scenario`)の確認では、アプリへ外観が届かない状態から回復しない](../commands/navigation_ja.md#注意点) — 端末は dark なのにアプリが light のままになる Simulator の状態があります(設定をアプリへ届けない状態)。`profile` を渡さないと検出せず、渡して inapp-boost モードで走ればステップが `display-not-applied` で失敗します。本番の run(`inapp-boost`)は検出して回復します。
- [iOS の `inapp-boost` モードでは `setAppearance` / `setTextSize` がアプリへ届いたかも確認する](../commands/navigation_ja.md#注意点) — 変更を届けない Simulator ではステップが `display-not-applied` で失敗し、次のシナリオの前に回復します。`fleetest run` ではそのシナリオを1回だけ回し直します。`xcuitest` モードと Android は端末の設定値だけを確認します。
- [文字サイズの名前は各 OS の段階に対応する](../commands/navigation_ja.md#注意点) — iOS は文字サイズの段階(`.accessibility` は「より大きな文字」も有効にし、シナリオの終わりに戻す)・Android は `font_scale` 0.85〜2.0 で、Android 14 以降は見た目の比が倍率と一致しません。
- [fold / unfold / hinge は折りたたみ端末が必要](../commands/navigation_ja.md#注意点) — iPhone Duo の Simulator か折りたたみの Emulator です。iOS 実機はそのシナリオが対象外(skipped)になります。折りたたみの Android 実機は非対応として失敗します。
- [折りたためないデバイスでは失敗でなく以降を skipped にする](../commands/navigation_ja.md#注意点) — 緑でも実行されていないステップがあるので、レポートで確認します。
- [折りたたみ状態は終了時に自動で元へ戻る](../commands/navigation_ja.md#注意点) — `rotateTo` の向きと同じ扱いです。
- [対象外のシナリオは、まだ試していないデバイスへ回し直される](../commands/navigation_ja.md#注意点) — 1台で対象外になったシナリオ(折りたためないデバイスでの `fold()` など)は同じ run の別のデバイスへ回されます。対象外(skipped)になるのは全デバイスが試したときだけで、試していないデバイスが落ちたときは失敗(`not run`)になります。
- [`beforeAll()` の中の対象外は失敗になる](../commands/navigation_ja.md#注意点) — `beforeAll()` は run に1回だけ走り、別のデバイスでは走り直しません。`fold()` などデバイスで結果が変わる準備は `setUpDevice()` に書きます。
- [Android の折りたたみ機は閉じるとロック画面が出る](../commands/navigation_ja.md#注意点) — `fold()` はスワイプで外して進みますが、PIN やパターンのロックは外せません。
- [既にその状態の `fold()` / `unfold()` は失敗しない](../commands/navigation_ja.md#注意点) — 状態を読んでから信号を送り、その状態になっていることを確認して通ります。
- [`setUpDevice()` で `unfold()` した状態は2本目以降のテストに残らない](../commands/navigation_ja.md#注意点) — 最初のテストの後に元へ戻ります。全テストで開くなら `beforeEach()` に `unfold()` を書きます。
- [hinge はどちらの画面が出るかを確認しない](../commands/navigation_ja.md#注意点) — 切り替わる角度は直前の状態に依存します。特定の画面が必要なら `fold()` / `unfold()` を使います。
- [iOS の fold / unfold は非公開のヒンジイベントを送る](../commands/navigation_ja.md#注意点) — 将来の Xcode で受け付けなくなる可能性がありますが、切り替わりを確認するので、通ってしまうことはなく失敗します。
- [iPhone Duo の Simulator は開くと落ち続けることがある](../commands/navigation_ja.md#注意点) — `unfold()` の後に SpringBoard とキーボードが落ちて起き直す間は、アプリが背景に回りキーボードも消えます。レポートに回数と時刻が載るので、操作の結果を検証で確認します。

### pressEnter, hideKeyboard
- [pressEnter が改行か確定アクションかはフィールドが決める](../commands/press_enter_hide_keyboard_ja.md#注意点) — コマンド側では選べません。`type` の末尾 `\n` も同じです。
- [WebView の複数行の欄の `pressEnter()` は改行を入れる(iOS・inapp-boost モード)](../commands/press_enter_hide_keyboard_ja.md#注意点) — 入らなければ失敗します。別オリジンの iframe の中など、欄を読めないときは注記だけなので、値を検証します。
- [Android の View の検索・移動・送信キーの欄は `pressEnter()` で確定しないことがある](../commands/press_enter_hide_keyboard_ja.md#注意点) — アクション ID だけを見るリスナーは動きません。ステップの注記を見て、結果を検証します。
- [欄にほかの中身が残った `type` の直後の `pressEnter()` は失敗する(iOS・xcuitest モード)](../commands/press_enter_hide_keyboard_ja.md#注意点) — `type` の注記にそう出たときは Enter を送りません。欄をタップして入力し直します。
- [キーボードを閉じた後の pressEnter は Android では欄へ届く](../commands/press_enter_hide_keyboard_ja.md#注意点) — フォーカスが欄に残っていれば確定アクションが発火します。iOS はフォーカスのある欄が無いと言って失敗します。
- [iOS の hideKeyboard はフレームワークで閉じ方が違う](../commands/press_enter_hide_keyboard_ja.md#注意点) — 背景タップで閉じるか Enter で閉じるかが違います。React Native・Flutter・WebView の画面の inapp-boost は先にフォーカスの欄から外して閉じ、Enter を送りません。複数行の欄では Enter が改行を入れます(inapp-boost の Flutter はリターンキーが ↵ の欄では送らずに失敗します)。閉じなければ失敗します。シナリオ作成中の MCP の `ft_hide_keyboard` は Enter を送らないので、MCP で失敗した画面でもシナリオの `hideKeyboard()` は閉じることがあります。
- [フォーカスの無いまま残ったキーボードは、ホームへ出て閉じる(iOS)](../commands/press_enter_hide_keyboard_ja.md#注意点) — `hideKeyboard()` は、どの欄にもフォーカスが無く背景のタップでも閉じないとき、ホーム画面へ出てアプリを前面へ戻します。アプリは再起動しませんが、一瞬バックグラウンドになります。
- [iPad のテンキーの吹き出しの裏は読めない(xcuitest モード・MCP)](../commands/press_enter_hide_keyboard_ja.md#注意点) — 数字の欄がテンキーを吹き出しで出している間、`notExist` などは理由を付けて失敗します。先に `hideKeyboard()` で閉じます。数字の欄への `type` が失敗するときは、iPad(シミュレータ)を再起動します。
- [現時点の制約: iPad の WebView の欄は閉じられない(xcuitest モード・MCP)](../commands/press_enter_hide_keyboard_ja.md#注意点) — 背景のタップでも Enter でも閉じず、`hideKeyboard()` は失敗します。既定の inapp-boost モードでは閉じます。
- [現時点の制約: inapp-boost の Flutter はリターンキーが既定(↵)の1行の欄にも Enter を送らない](../commands/press_enter_hide_keyboard_ja.md#注意点) — `TextInputAction.newline` の欄です(Enter なら閉じられます。`unspecified`・`none` の欄は Enter でも閉じません)。欄が複数行かを読めないためです。アプリの閉じるボタンなどで閉じます。
- [キーボードの下にある対象は先にキーボードを閉じてから操作される](../commands/press_enter_hide_keyboard_ja.md#注意点) — `tap` / `type` / `clearInput` は先に副作用のない手段で閉じます。閉じられないと、上端が見えていれば見えている部分を押し(`type` / `clearInput` はフォーカスが当たったと確認してから入力する・消す)、見えていなければ触らず失敗します。リターンキーが必要なら先に `pressEnter()` を呼びます。探索の MCP `ft_tap` / `ft_type` も、対象がキーボードの下にあれば先にキーボードを閉じます。閉じられなければ、何も送らずに失敗にします。
- [検証はキーボードを閉じない](../commands/press_enter_hide_keyboard_ja.md#注意点) — 閉じるのは `tap` / `type` / `clearInput` と、スクロールして探すときだけです。入力の後にキーボードより下の要素を検証するなら、先に `hideKeyboard()` を呼びます(探索の MCP の操作は手順によって閉じるので、作成中は再現しないことがあります)。キーボードの下のボタンやタブへの検証と、そこの文字を読めなかった文字の検証は、注記 `under-soft-keyboard-not-checked` 付きで通ります。
- [キーボードが出ているかの検証は別のコマンド](../commands/press_enter_hide_keyboard_ja.md#注意点) — `keyboardIsShown` / `keyboardIsNotShown` を使います。
- [settle: false は操作後の落ち着き待ちを省く](../commands/press_enter_hide_keyboard_ja.md#注意点) — 早く戻る代わりに、次のステップが動いている最中の画面を見ることがあります。

### recordRequests, receivedRequests
- [記録を開始する前のリクエストは receivedRequests に含まれない](../commands/received_requests_ja.md#注意点) — `recordRequests()` は、リクエストが送られる操作より前に書きます。
- [操作の直後はリクエストがまだ届いていないことがある](../commands/received_requests_ja.md#注意点) — 結果が画面に表示されたことを確認してから `receivedRequests` を呼びます。
- [receivedRequests が0件であることの確認は、パスを書き間違えていても成功する](../commands/received_requests_ja.md#注意点) — 同じ書き方で1件以上になる場合も確認します。
- [`stub` で通信を切ったリクエストも数える](../commands/received_requests_ja.md#注意点) — アプリが送ったリクエストは、応答の内容に関係なくすべて記録します。
- [receivedRequests は dry-run では常に0件](../commands/received_requests_ja.md#注意点) — `first` と `last` を使っても、dry-run では失敗しません。
- [記録できる本文は1件 8 MiB・シナリオの合計 32 MiB まで](../commands/received_requests_ja.md#注意点) — 超えた分も件数には入りますが、本文を読むとシナリオが失敗します。
- [receivedRequests を使えるデバイスと通信の種類は stub と同じ](../commands/received_requests_ja.md#注意点) — 実機と、アプリが HTTPS で接続するサーバーには使えません。シナリオの `httpRequest` は記録されません。

### repeatWhileCanSelect, doUntilTrue
- [maxLoopCount: は暴走防止の上限](../commands/repeat_ja.md#注意点) — 「ちょうどこの回数繰り返した」ことの検証にはなりません。
- [出る / 消えるを待つだけなら waitForDisplay / waitForClose か waitSeconds:](../commands/repeat_ja.md#注意点) — `doUntilTrue` で書くより記録が1ステップで済みます。
- [1周ごとにまとまりとして記録され、中の失敗でシナリオが止まる](../commands/repeat_ja.md#注意点) — ブロックの中のコマンドが失敗するとそこで止まります。
- [doUntilTrue が止まるのは waitSeconds: と maxLoopCount: だけ](../commands/repeat_ja.md#注意点) — コマンド1つの上限 120 秒は掛かりません。
- [条件の select には waitSeconds: 0 を書く](../commands/repeat_ja.md#注意点) — 書かないと要素が無い間は1周ごとに約 5 秒待ち、既定の 10 秒で2周ほどしか回りません。
- [条件ブロック内の throw はリトライせず即失敗する](../commands/repeat_ja.md#注意点) — 「絶対に true にならない条件」を検出したときに使います。

### 画面の検証(screenLooksLike)
- [screenLooksLike は experimental](../commands/screen_assertion_ja.md#注意点) — 日本語の説明文での判定精度はまだ計測していません。
- [macOS 27+ が必要](../commands/screen_assertion_ja.md#注意点) — macOS 26 では自動でスキップされます。可否は `fleetest doctor` で確認します。
- [厳密な合否ゲートとして使わない](../commands/screen_assertion_ja.md#注意点) — 同じ見た目でも撮られ方で合否が裏返ることがあります。大づかみの確認に留め、重要な検証は `exist` / `textIs` で書きます。
- [アサーションに数えない](../commands/screen_assertion_ja.md#注意点) — `expectation` に `screenLooksLike` しか無いと「アサーションが無い」と警告されます。
- [真っ黒なスクリーンショットは判定しない](../commands/screen_assertion_ja.md#注意点) — ステータスバー以外が真っ黒なときは、失敗にせず注記 `blank-screenshot` を付けて見送ります。
- [画面がどう見えるべきかは呼び出しごとに説明文で書く](../commands/screen_assertion_ja.md#注意点) — 説明文の言い回しが判定に強く効きます。

### screenshot
- [スクリーンショットは撮ったステップの直後にレポートへ入る](../commands/screenshot_ja.md#注意点) — 見たい位置に呼び出しを置きます。
- [読めない画像しか撮れなければ失敗する](../commands/screenshot_ja.md#注意点) — 空の画像や途中で切れた画像は1回だけ撮り直します。それも読めなければ `screenshot` は失敗します。
- [Android の WebView 画面は写らないことがある](../commands/screenshot_ja.md#注意点) — 間欠的で、補完は WebView のデバッグが有効なときだけです。画面の到達確認は `exist` / `notExist` で行います。

### スクロール(scrollTo, scrollDown, withScrollDown, scrollFrame, …)

- [iOS の inapp-boost モードの送りは慣性を持たない](../commands/scroll_ja.md#注意点) — 1回の送りは xcuitest(MCP)より短く(SwiftUI・UIKit・React Native で約半分)、scrollDown() の後に見えている前提で書いた tap・exist はモードで分かれます。行き先は scrollTo か tap(scroll:) で書きます(探索は進んだ距離で数えるので、作成時に届けば本番でも届きます)。キーボードは先に閉じます。
- [iOS の inapp-boost モードでは、スクロールしても SwiftUI の画面の「今の項目」が変わらないことがある](../commands/scroll_ja.md#注意点) — `scrollPosition(id:)` に同期する横の列や `.viewAligned` は、画面が動いても状態が前の項目のまま残ります(1ページずつ止まる作りでは起きません)。`flick` でスクロールし、結果を確認します。
- [scrollToBottom() の後に非同期で足される末尾の行](../commands/scroll_ja.md#注意点) — 端は画面が動かなくなった時点で決まるので、その後に足された行(読み込み失敗・再試行ボタン等)は窓の下に残ることがあります。`exist(..., scroll: .down)` や `tap(..., waitSeconds: 5, scroll: .down)` で探します(`tap` は `waitSeconds:` が無いと端で待ちません)。
- [Android で横にしか動かないと申告する `scrollFrame:` を縦に送る・探すとスワイプせずに失敗する](../commands/scroll_ja.md#注意点) — 縦にスワイプすると項目のタップになるためです。その領域の軸(`scroll: .left / .right`)で送るか、縦に動く領域を指定します。
- [指定した `scrollFrame:` にスワイプできる余地が無いと、スワイプせずに失敗する](../commands/scroll_ja.md#注意点) — 領域が画面の外にある、見えている部分がごく細い、マージンで幅が残らない場合です。先に領域を見える位置へ出します(シートを広げる等)。
- [Android で縦の一覧の上から枠なしで横にスワイプすると行を押すことがある](../commands/scroll_ja.md#注意点) — 横のスワイプは画面の中ほどから始まるためです。横に送る領域は `scrollFrame:` で指定します。
- [Android の画面最下端の帯にかかった `scrollFrame:` は帯より上でスワイプする](../commands/scroll_ja.md#注意点) — 枠の全体が帯の中ならスワイプせずに失敗します。先に画面を送って枠を帯より上へ出します。
- [Android で縦のスワイプの始点がピッカーのホイールの上なら横にずらす](../commands/scroll_ja.md#注意点) — ホイールが指を受け取り、画面は動かず値だけ変わるためです。同じ高さに指の幅ほどの空きが無ければそのままスワイプし、注記 `swipe-started-on-picker` が付きます(値が変わっていることがあります)。
- [前面のダイアログやシートが、素のスクロール・スワイプ・フリックで閉じることがある(`modal-gone-after-scroll`)](../commands/scroll_ja.md#注意点) — スクロールは止めずにそのまま送り、送った後にダイアログが消えていれば注記を付けて成功にします。ダイアログの中の一覧をスクロールするなら `scrollFrame:` を指定します。xcuitest モードの Compose のダイアログは検知できません。
- [戻したときだけ現れる要素は反対の向きの探索では見つからない](../commands/scroll_ja.md#注意点) — 少しずつ戻して探し直すのは、スワイプが行を飛ばしたか対象を通り過ぎたときだけです。出てくる向きで探します(`tap("#bar_button", scroll: .up)`)。
- [`withScroll*` の入れ子は使えない](../commands/scroll_ja.md#注意点) — 内側のブロックだけが効き、外側のブロックは画面外の内側の `scrollFrame` を画面に出しません。先に `scrollTo("#内側", scrollFrame: "#外側")` で画面に出します。
- [`withScroll*(scrollFrame:)` の中では領域の外に見えている要素は見つからない](../commands/scroll_ja.md#注意点) — 固定された表示を読もうとすると一覧を最後まで送ってしまいます。ブロックの外に書くか `scroll: .noScroll` を付けます。
- [Android でダイアログを開いたまま枠なしでスワイプするとダイアログが閉じることがある](ui_component_patterns_ja.md#ダイアログアラート入力つきアクションシート全画面トースト) — スワイプの始点がダイアログの窓の外になり、窓の外へのタッチで閉じることがあります(人が同じようにスワイプしても閉じることがあります)。ステップに「the swipe started outside the window in front」の注記が付きます。ダイアログの中をスクロールするときは `scrollFrame:` で中の一覧を指定します。`scroll:` を付けた探索は窓の外からスワイプせず、そのステップを失敗にします(裏を探すなら先に閉じます)。

### select, lastElement
- [select は最初の要素が描かれていなければ後ろの描かれている要素を取得する](../commands/select_ja.md#注意点) — 注記 `visible-other-match-selected` が付きます。最初の要素が欲しいなら `[1]` か `visibility: .any` です。
- [visibility: .hidden で取得できるのは描かれていないと確認できた要素だけ](../commands/select_ja.md#注意点) — ボタン・画像・説明だけのラベルは画面外のときだけです。MCP の `ft_batch` では画面外と Android の細すぎる要素だけです。
- [select 単体ではシナリオを失敗させない](../commands/select_ja.md#注意点) — 見つからなければ空要素になるだけです。失敗しうるのはチェーンした検証側です。ただし、画面を読めない・探索できないときは失敗します。
- [Android と iOS の inapp-boost モードでは、アプリが前面に無い間の select は拒否される](../commands/select_ja.md#注意点) — 空要素を「要素が無い」と取り違えないための失敗です。先に `launchApp()` か `tapAppIcon()` で戻します。
- [lastElement は各 scene の開始時に空になる](../commands/select_ja.md#注意点) — 一度も取得していなければ空(+警告)です。
- [iOS の select はシステムアラートのボタンも取得する](../commands/select_ja.md#注意点) — アプリの画面に無いとき、空要素を返す直前に1回だけ確認します。型だけ、または部分一致のセレクタは、アラートとシートの中だけを探します。
- [waitSeconds: を省くと defaultTimeout(既定 5 秒)まで探す](../commands/select_ja.md#注意点) — 今の画面を1回だけ見て分岐するなら `select(sel, waitSeconds: 0)` と書きます。

### 状態の検証(enabledIsTrue, enabledIsFalse, checkIsON, checkIsOFF)
- [チェック状態はアクセシビリティから読む](../commands/state_assertion_ja.md#注意点) — iOS は実装ごとに出し方が違い、fleetest が吸収します。
- [状態を一切報告しない要素がある](../commands/state_assertion_ja.md#注意点) — SwiftUI の `Button` 自作チェックボックスなどで `checkIsON` は失敗します(CheckStateClassifier の学習用画像があれば画像で判定)。`textIs` で確認するか、アプリ側で状態を公開します。`checkIsOFF` は状態を報告しない要素でも通ります(run 終了時に警告)。
- [オンのときだけ報告する実装では、オンを見ていない要素の checkIsOFF が通る](../commands/state_assertion_ja.md#注意点) — 状態が分からないまま通り、run 終了時に警告が出ます。先に `checkIsON` で確認します。
- [押せると申告されない文字は prefer: .classifier を書いたときだけ画像で判定する](../commands/state_assertion_ja.md#注意点) — 実行プロファイルの既定だけでは画像に回しません。記号で描いた自作のチェックボックスは `prefer: .classifier` を書きます。
- [スクロール領域の外・画面の外の要素は画像で判定しない](../commands/state_assertion_ja.md#注意点) — 学習用画像を置いたプロジェクトでは、状態を報告しない要素に対して `checkIsON` も `checkIsOFF` も失敗します。先に見える位置へ出します。
- [状態を持たない行は、中のスイッチで判定する](../commands/state_assertion_ja.md#注意点) — 行の中に状態を持つ要素がちょうど1つあり、ラベルが行と同じときだけです。`tap` は行を押します。
- [文字だけを中に持つ名前の無い部品は、その部品の状態で判定する](../commands/state_assertion_ja.md#注意点) — 選択中の Compose のタブなど、文字のほうが状態を持たないときです。
- [「一部だけ選択」の要素は checkIsON でも checkIsOFF でも失敗する](../commands/state_assertion_ja.md#注意点) — indeterminate は別の状態として扱われます。
- [enabledIsTrue / enabledIsFalse は一致した要素の申告だけを読む](../commands/state_assertion_ja.md#注意点) — Compose の無効な行の中の文字は有効と申告されます。行の状態は行の `#id` で確認します。
- [select の後の enabledIsTrue / enabledIsFalse は選んだ時点の状態で判定する](../commands/state_assertion_ja.md#注意点) — 文字を描かない要素(骨組みの行など)も、選んだ時点の状態で判定します。

### stub, clearStubs
- [compose.yaml に書いたサーバーだけが対象](../commands/stub_ja.md#注意点) — 外部のサーバーには `forwardTo` を書き、アプリの接続先を変更します。
- [forwardTo を書くと、差し替えていない読み取りと forwardWrites のリクエストは外部のサーバーに届く](../commands/stub_ja.md#注意点) — テスト用のサーバーだけを書きます。`fake` に指定したパスも、`fake` の行より前とシナリオの後は同じです。GET・HEAD・OPTIONS 以外で `forwardWrites` に無いリクエストは送られず、403 が返ってシナリオが失敗します。前のシナリオのアプリが遅れて送った分で、次のシナリオが失敗することがあります。実機や見分けられない Emulator から送られた分は、警告だけです。
- [本物のサーバーのデータはデバイスごとに分かれない](../commands/stub_ja.md#注意点) — 並列に実行すると互いの注文やカートが混ざります。シナリオごとに新しいアカウントを作るか、`fake` で処理します。
- [stub は実機で使えない](../commands/stub_ja.md#注意点) — iOS Simulator と Android Emulator だけです。実機を含む run では `@ExcludesDevice(.physical)` を付けます。
- [stub はリクエストが出る操作より前に書く](../commands/stub_ja.md#注意点) — 後に書くと本物の応答のまま緑になることがあります。使われなかった指定は警告だけです。
- [times はリクエストの回数](../commands/stub_ja.md#注意点) — アプリが同じ API を何回も呼ぶことがあるので、再試行の検証は `clearStubs()` で元に戻してから再試行のボタンをタップします。
- [delaySeconds はアプリの通信のタイムアウトと比べて決める](../commands/stub_ja.md#注意点) — 超えるとアプリは失敗として扱い、読み込み中の後に商品やデータは出ません。
- [stub は HTTP/1.x だけ](../commands/stub_ja.md#注意点) — HTTPS と gRPC は対象外で、WebSocket は、指定したパスに一致しなければそのまま通ります。SMTP やデータベースのポートは `x-fleetest-stub` の無いサービスで公開します。
- [キャッシュが効くと stub が使われない](../commands/stub_ja.md#注意点) — WebView のキャッシュや端末の画像キャッシュがあると、リクエスト自体が出ません。
- [以前から起動している Emulator では stub が失敗することがある](../commands/stub_ja.md#注意点) — `fleetest devices down --profile <実行プロファイル>` で止めてから run し直します。
- [stub のブロックの中ではコマンドを使えない](../commands/stub_ja.md#注意点) — 応答を作る処理だけを書きます。30秒を超えると、シナリオが失敗します。
- [stub のブロックで扱える本文は 8 MiB まで](../commands/stub_ja.md#注意点) — リクエストと応答のそれぞれの上限です。
- [stub か fake を使ったシナリオが終わるとアプリを終了する](../commands/stub_ja.md#注意点) — 遅れて届いた通信が、次のシナリオに影響しないようにするためです。`@RunInOrder` のクラスでは終了しません。
- [差し替えた応答をアプリが保存すると、次のシナリオにも影響する](../commands/stub_ja.md#注意点) — 影響する場合は、次のシナリオを `clearAppData()` から始めます。
- [同じデバイスの他のアプリの通信も stub で差し替わる](../commands/stub_ja.md#注意点) — 同じサーバーへの同じリクエストは、どのアプリのものか区別できません。
- [stub はリクエストの送り先のサービスを区別しない](../commands/stub_ja.md#注意点) — `x-fleetest-stub` を書いた複数のサービスが同じパスを使っていると、どのサービスへのリクエストも差し替えます。

### suppressHandler, useHandler, disableHandler, enableHandler
- [suppressHandler { } はブロック形で失敗しても自動で戻る](../commands/suppress_handler_ja.md#注意点) — モーダルとのやり取りが1ブロックに収まるならこちらを使います。
- [抑止中は iosAlertHandler の登録も閉じない](../commands/suppress_handler_ja.md#注意点) — アラートに覆われたままアプリを操作するステップは失敗します。アラートのボタンはシナリオで押します。
- [条件・操作・検証を跨げるのは disableHandler() / enableHandler() だけ](../commands/suppress_handler_ja.md#注意点) — `condition {}` で存在を確認して `action {}` で操作したいときに使います。
- [useHandler { } は入れ子のブロックだけ自動クローズを戻す](../commands/suppress_handler_ja.md#注意点) — 外側の抑止は終わらず、ブロックを抜けると再び抑止に戻ります。
- [抑止してもアプリが割り込みを出すこと自体は止められない](../commands/suppress_handler_ja.md#注意点) — 止まるのはツールが閉じることだけで、モーダル中のタップは遮られることがあります。
- [抑止したまま失敗すると失敗の注記が追加される](../commands/suppress_handler_ja.md#注意点) — 成功したステップには何も足されません。
- [enableHandler() の呼び忘れは抑止がシナリオ終了まで続く](../commands/suppress_handler_ja.md#注意点) — 中断後の `afterEach()` で出た割り込みも閉じられません。気になるならブロック形を使います。

### swipe, swipePointToPoint, swipeElementToElement, swipeBy
- [swipe だけが指の動きを方向として扱う](../commands/swipe_ja.md#注意点) — `scroll*` 系はコンテンツ基準です(`.down` は指が上へ動きます)。向きを取り違えないでください。
- [swipe は何かが動いたかを確認しない](../commands/swipe_ja.md#注意点) — 動くものが無くても失敗しません。速い・幅の広いスワイプは途中で止まらず削除まで走りうるので(画面の幅で変わる)、件数の echo などで確認します。
- [swipeBy と swipeElementToElement は地図・画像ビューア等の土台](../commands/swipe_ja.md#注意点) — パンやズームの詳細は gestures のページを参照します。
- [settle: false は操作後の落ち着き待ちを省く](../commands/swipe_ja.md#注意点) — 早く戻る代わりに、次のステップが動いている最中の画面を見ることがあります。

### tap, tapAppIcon
- [`scroll: .noScroll` は一覧の外と報告された対象を引き戻さない](../commands/tap_ja.md#注意点) — 押さずに失敗します。引き戻してから押すなら `scroll:` を省きます。
- [画面の外の行が要素の一覧に入るかは画面の大きさで変わる](../commands/tap_ja.md#注意点) — 大きい画面では `scroll:` 無しで押せた行が、小さい画面では見つからずに失敗します。画面の外にありうる対象には `scroll:` を書きます。
- [重なりの順を知れる画面でだけ3つの保護が働く](../commands/tap_ja.md#注意点) — 知れるのは iOS の UIKit・React Native(inapp-boost)と、Android の View・React Native です。
- [同じセレクタに複数一致するとき、覆われた先頭を避けて押す](../commands/tap_ja.md#注意点) — 覆われていない要素を押します(注記付き)。全部覆われているときは何も押さず失敗します。
- [対象の中心がタブバーや固定フッタの下にあると、見えている部分を押す](../commands/tap_ja.md#注意点) — まず一覧を送って外し、外せなければ見えている部分を押します。薄すぎる(8pt/8dp 未満)と失敗します。
- [スクロールで隠れた対象がナビバーの下にあると scroll: が必要](../commands/tap_ja.md#注意点) — `scroll:` が無いと何も押さず失敗し、向きを案内します。`scroll: .up` 等を書きます。
- [xcuitest モードでは、キーボードで縮んだメニューの台の外の項目に scroll: が必要](../commands/tap_ja.md#注意点) — 台の縁で一部だけ見える項目は見えている部分を押し、台の外の項目は押さずに失敗します。`scroll: .down` 等を書きます(inapp-boost では不要)。
- [xcuitest モードでは、入れ物の縁で切れた対象は見えている部分を押す](../commands/tap_ja.md#注意点) — 中心が XCUITest の報告する見えている部分の外のときです(holdSeconds: なしの tap・hold・MCP の ft_tap だけ。ほかのタッチは中心)。ヘッダに重なっているだけの行はこの対象ではありません。
- [対象が見つからず手前の窓やモーダルがツリーから外しているときは失敗文が名前を挙げる](../commands/tap_ja.md#注意点) — 手前の窓に隠れた要素は押しません。失敗文が窓やモーダルの名前を挙げても、`waitSeconds:` を伸ばして待つのは無駄です(閉じるまで対象は戻りません)。前のステップで閉じるか `irregularHandler` で宣言します。
- [モーダルが開いたまま送りの探索を始めると、モーダルの中を送れなければ探索しない](../commands/tap_ja.md#注意点) — iOS の inapp-boost モードで、モーダルの中にスクロール領域が無い・`scrollFrame:` の枠がモーダルの外なら失敗します。送りでモーダルが閉じたときもそこで止めて失敗します。中の一覧は `scrollFrame:` で指定します。背面を操作できる折りたたんだシートで、背面の一覧に指が届くとアプリへの問い合わせで確認できたときは、その一覧の中で探索します(その一覧を送るだけで、シートの下・一覧の縁にまたがる対象は押しません)。
- [アクションシート・確認ダイアログの外の対象は `scroll:` で探さない(XCUITest の要素の一覧)](../commands/tap_ja.md#注意点) — 一覧を送らずに失敗します。先にシートを閉じるか、`scrollFrame:` でシートの中の一覧を指定します。
- [折りたたんだシートの裏を探した `exist(…, scroll:)` は、シートの下の要素では通らない](../commands/existence_assertion_ja.md#注意点) — iOS の inapp-boost モードで、背面を操作できるシートの裏を探した後、見つけた要素の中心がシートの下にあれば失敗します。
- [重なりの順を知れない画面では推測せず対象の中心を押す](../commands/tap_ja.md#注意点) — SwiftUI・Compose Multiplatform・Flutter・xcuitest・MCP 操作が該当し、覆われていると別の物を押します。ただし iOS は(どちらのモードでも)、対象の枠に重なる要素の文字が描かれていれば、その要素の外に残る部分(8pt 以上)を押し、残らなければ押さずに失敗します。
- [Android の Flutter でアプリが手前と答えた覆いの下の対象は、送って外せなければ押さずに失敗する](../commands/tap_ja.md#注意点) — デバッグビルドで重なりの順が分かるときだけ。中心だけ覆われて端が見えている行も失敗するので、覆いを閉じるか対象を送って外してから押します(`clearInput`・`type` は対象外)。1行に収まる文中のリンクは同じ文の折り返した続きの文字に覆われているとは扱いません(リンクとその文字の2つだけの文は注記が残ります)。
- [Android でラベルも testID も無い自前の暗幕は見えない](../commands/tap_ja.md#注意点) — 全面を覆う自前の View でダイアログを覆うと、裏の要素への `tap` / `type` が注記なしで成功し、ダイアログは開いたままです。暗幕に `accessibilityLabel` を付け、ダイアログを開いたまま裏を操作せず、押した後にダイアログが残っていないかを確認します。ドロワーの面がラベル付きの暗幕の中心を覆うときも、暗幕をラベルで押すと面の下を押して閉じません(面の外を押すか `back()`)。
- [iOS の行の幅いっぱいのスイッチは、行の中心ではなく中のスイッチを押す](../commands/tap_ja.md#注意点) — 注記 `touched the switch control inside` が付きます。
- [Android で浮いた通知やクリップボードの小窓の下を押すと小窓が押される](../commands/tap_ja.md#注意点) — ステップは成功して注記が付くだけです。注記が出たら小窓が消えてから操作します。
- [アプリが落ちて別のアプリが前面のときは失敗する](../commands/tap_ja.md#注意点) — 同じ `#id` を持つ別のアプリを誤って操作しないための失敗です。
- [tap は対象が enabled になるまで待ってから実行する](../commands/tap_ja.md#注意点) — `waitSeconds:`(既定 5 秒)まで待ち、なお無効でもそのまま実行します。
- [要素が現れるまでの待ちは短い(約 0.7 秒)](../commands/tap_ja.md#注意点) — 遷移後に遅れて出る要素は `tap("#btn", waitSeconds: 5)` か `waitForDisplay` で待ちます。
- [tap してから type する書き方もできる](../commands/tap_ja.md#注意点) — Android で `#id` がコンテナに解決してフォーカスが移らないとき、`type` が入力欄を指定して入れ直します。
- [Android の画面最下端の帯の要素は OS に押下を取られることがある](../commands/tap_ja.md#注意点) — ジェスチャーナビの端末では、要素の帯より上の部分を押します(注記付き)。要素が丸ごと帯の中なら中心を押し、警告の注記を付けます(押下が OS に取られることがあるので結果を確認します)。
- [iOS の in-app ブリッジで本物のタッチが別の物に当たる要素](../commands/tap_ja.md#注意点) — XCUITest ブリッジから本物のタッチを送る(`real-touch-after-inapp-hit-miss`)ので、指の届かない要素は押されません。押した後の結果を確認します。
- [座標タップは最後の手段](../commands/tap_ja.md#注意点) — アプリが要素を公開しないときだけ使い、長く使うシナリオではセレクタを優先します。
- [SwiftUI のリンクは MCP では要素に見えてもシナリオでは見えない](../commands/tap_ja.md#注意点) — `tap(要素, linkText:)` と書きます。
- [linkText: にはリンクの文字列だけを渡す](../commands/tap_ja.md#注意点) — 周りの文を含めると文字列の中心を押すので、デバイスでリンクに当たったり外れたりします。
- [折り返した文中のリンクは段落と linkText: で押す](../commands/tap_ja.md#注意点) — リンクのラベルで押すと、枠の中心が同じ段落の別の文字に当たることがあります。
- [左上隅の小さな四角として報告された要素は押さない](../commands/tap_ja.md#注意点) — そこを押すとステータスバーに当たるので、隣の要素を指します。
- [settle: false はそのコマンド1回だけ操作後の待ちを省く](../commands/tap_ja.md#注意点) — 早く戻る代わりに、次のステップが動いている最中の画面を見て位置がずれることがあります。
- [アプリの要素の一覧に無い tap の対象は XCUITest の一覧から押すことがある(iOS の inapp-boost)](../commands/tap_ja.md#注意点) — 1つに決まり、押せて、覆われておらず、押す位置が画面の中にあるときだけ押し、注記が付きます。序数だけのセレクタは調べません。
- [inapp-boost の実行ではタップの行に `activate did not fire -> synthetic touch` / `fell back to XCUITest` の注記が付くことがある](../commands/tap_ja.md#注意点) — どちらもステップは成功のままで、作成時の MCP では出ません。押した結果は後続の検証で確認します。
- [iOS で XCUITest を使って押すときは、アプリが落ち着くのを待ってから押す(知らせが来なければ画面の要素が 0.65 秒変わらなくなるまで)](../commands/tap_ja.md#注意点) — 切り替えのアニメーションが長いアプリでタップが効かないときは、アプリプロファイルの `stableBeforeTouchSeconds` を上げます。
- [Compose Multiplatform の半分のシートの裏で描かれていない行は、押せていないのに成功することがある(iOS の xcuitest モード・MCP)](../commands/tap_ja.md#注意点) — 多くは押さずに失敗しますが、行の一部が見えていると OS が報告しているときは見分けられません。押した後に結果を確認します。

### テキストの検証(textIs, textContains, …)
- [比べ方の約束は4つ](../commands/text_assertion_ja.md#注意点) — 見えているとおりに比較・半角と全角スペースと改行は区別(`ft_snapshot` の行は改行を空白で表示する)・空の期待値は不可・正規表現は書いたとおりです。
- [正規表現が空だと比べる前に失敗する](../commands/text_assertion_ja.md#注意点) — 空文字・空白だけ・見えない文字だけのパターンはどんな文字にも一致してしまうためです。
- [期待値が空の Contains / StartsWith / EndsWith 系も比べる前に失敗する](../commands/text_assertion_ja.md#注意点) — どんな文字にも当てはまるためで、`value…` / `this…` も同じです。
- [比較は見た目が完全に一致していれば同じ](../commands/text_assertion_ja.md#注意点) — ゼロ幅などは無視し、半角と全角スペース・連続空白は別物です。NBSP は半角と同じで、`strict: true` で正規化なしにできます。
- [要素はある前提で waitSeconds まで値の変化を待つ](../commands/text_assertion_ja.md#注意点) — 値が更新されるのを待つ用途にも使えます。
- [否定系と空判定は可視性を見ない](../commands/text_assertion_ja.md#注意点) — `textIsNot`・`textIsEmpty` などは「見えていないこと」を画面照合できません。
- [ラベルの無い要素への textIsNot / textIsEmpty は中身を比べずに成功する](../commands/text_assertion_ja.md#注意点) — 注記 `text-assert-ignored-value` が付きます。`value*` の検証を使います。
- [日付書式の検証は書式どおりの表記だけが成功する](../commands/text_assertion_ja.md#注意点) — `yyyy/MM/dd` に `2026/7/5` は失敗します。
- [これらに scroll: は無い](../commands/text_assertion_ja.md#注意点) — 対象を先に `select(selector, scroll: .down)` などでビューに入れてから検証します。
- [チェーンした検証は取得した時点の値でまず判定する](../commands/text_assertion_ja.md#注意点) — 満たしていればデバイスを見に行かず、説明に `(from the grabbed value)` が付きます。

### type
- [Android で欄が入力を加工した形は注記だけ](../commands/type_ja.md#注意点) — 読み返しが先頭の短縮でない(英字を捨てた・整形した)ときは「the field read back …」が付いて緑のままです。
- [Android の Flutter で1文字も描かれない入力は失敗](../commands/type_ja.md#注意点) — 入力した文字がどれも欄に描かれていなければ失敗します(macOS 27+ の OCR で確認します。画面から判断できないときはアプリに問い合わせますが、答えるのは debug / profile ビルドだけです。どちらでも判断できないと緑のままになり、OCR がオフなら注記 `typed-text-drawn-not-checked` が付きます)。
- [数字キーボードの欄に入力した英字は注記が付くだけ](../commands/type_ja.md#注意点) — 人がそこで入力できない文字でも、ステップは成功します(iOS は inapp-boost モードの数字パッド、Android は入力タイプが数字・電話の欄)。欄が受け付ける文字は自分で確認してください。iOS の `xcuitest` モード、Android の Compose Multiplatform と Flutter の欄では注記が付きません。
- [type("", replace: false) は入力する前に失敗する](../commands/type_ja.md#注意点) — 欄を空にするなら `clearInput()` か `type("")` を使います(既定は置き換えなので空の欄になります。失敗するのは追記の `replace: false` の空の文字列だけです)。dry-run では画面から読んだ値と run メモが空になるので、失敗にせず注記を付けて通します。
- [Android で欄が候補一覧などの下にあると入力する前に失敗する](../commands/type_ja.md#注意点) — フォーカスを当てるタップが候補を選んでしまうので、先に一覧を閉じます。
- [入力欄でない要素(ボタン等)を指すと入力する前に失敗する](../commands/type_ja.md#注意点) — 事前タップで送信・購入ボタンを押す事故を防ぐための失敗です。入力欄を指して書きます。
- [1000 文字を超える type は入力する前に失敗する](../commands/type_ja.md#注意点) — 長い打鍵がランナーの見張りを超えてブリッジごと落ちるのを防ぐ上限です。何回かの `type` に分け、2回目以降に `replace: false` を付けます。
- [iOS では、1行の欄への打ち足しが値の途中に入ると失敗する](../commands/type_ja.md#注意点) — `xcuitest` モードと MCP、`inapp-boost` モードの Flutter の通常の欄では、長い値の欄をタップするとカーソルが文の途中に置かれます。文字は入力済みなので、`clearInput` で空にしてから値全体を1回で入力します。
- [値のある複数行の欄への打ち足しは、途中の行に入ると失敗する(iOS の XCUITest ブリッジ)](../commands/type_ja.md#注意点) — 文字は入力済みなので、入力し直す前に `clearInput` で空にします。最後の行の途中に入った場合や、元の値が改行で終わる場合などは検出できないので、位置が大事なときは `valueIs` で値全体を確認します。
- [値の入っている欄への `type(replace: false)` は追記で、失敗しない](../commands/type_ja.md#注意点) — 置き換えるつもりなら `replace: false` を外します。Android のパスワード欄は例外で、中身があると追記は失敗します。
- [Web ページでどの欄にもフォーカスが無いと、セレクタなしの `type` は失敗する](../commands/type_ja.md#注意点) — iOS の inapp-boost モードです。欄を `tap` するか、セレクタを渡します。
- [改行(\n)は OS 既定の挙動になる](../commands/type_ja.md#注意点) — iOS は Return キーで、単一行なら確定アクションが発火します。Android は文中の改行を文字として書きます。確定には `pressEnter()` を使います。iOS では(どちらのモードでも)、文中に改行のある文は読み返して確認しません。
- [次の操作がソフトキーボードの表示を待つ](../commands/type_ja.md#注意点) — `type` はキーボードが出る前に返ることがあるため、次の操作は最大 1.5 秒待ちます。
- [tap(入力欄) → type("文字列") の書き方に対応している](../commands/type_ja.md#注意点) — Android でフォーカスが当たらなかったときだけ、`type` が入力欄を指定して入れ直します。
- [1文字ごとに次の欄へ進む画面では、続けて type を書ける](../commands/type_ja.md#注意点) — アプリがフォーカスを移した先へ入力します。間に `hideKeyboard()` を挟むと最初にタップした欄へ戻ることがあるので、欄を指定して続けます。時刻ピッカー(Android と、iOS の Compose Multiplatform)は「時」に入力しても「分」へ進まないことがあるので(結果 JSON に注記 `typed-over-previous-type` が付く)、「分」の欄をタップしてから入力します。
- [iOS で、桁ごとに分かれた欄へコード全体を1回で入力できる](../commands/type_ja.md#注意点) — 続く欄に順に入っていれば注記 `type-carried-to-next-fields` 付きで成功し、途中までなら失敗します。フォーカスが遅れて移る画面や、1つの欄に数文字ずつ入れる画面では、欄ごとに入力します。
- [Android のセレクタなし type は入力した先を確認し、フォーカスが出ないと注記が付く](../commands/type_ja.md#注意点) — 注記 `type-focus-not-reported` が出たら、文字がどこにも入っていない可能性があります。欄のセレクタを渡します。
- [Android で別のアプリが前面のままセレクタなしで入力すると注記が付く](../commands/type_ja.md#注意点) — 文字が別のアプリへ入った可能性があります。欄のセレクタを渡して確実に入力します。
- [伏せ字の欄は ASCII でない文字を受け付けないことがある](../commands/type_ja.md#注意点) — 伏せ字の数が足りなければ `type` が失敗します。パスワードは英数字と記号で書きます。
- [入った値は読み返して直す](../commands/type_ja.md#注意点) — 欠けは追送、二重は削除、途中の欠落は全文を入力し直し(1回まで)ます。アプリの加工は受け入れるので、値は `valueIs` で確認します。
- [Android で末尾が欄に残らなかったときは説明にそう書くが合否は変わらない](../commands/type_ja.md#注意点) — 上限のある欄では緑のまま末尾が落ちます。`textIs` / `valueIs` で全部入ったか確認します。
- [Android で欄がキーボードの表示中に消えると、閉じて値を読み直す](../commands/type_ja.md#注意点) — 横向きの Compose・Flutter で起きます。成功した後もキーボードは閉じたままです。
- [値が1文字も動かないときは先に画面を見る](../commands/type_ja.md#注意点) — OCR(macOS 27+)で描かれていれば受け入れ、描かれていなければ追送します。追送は1回までで、なお動かなければ失敗します。macOS 26 では画面を読めないので、追送せずに失敗します。
- [iOS の xcuitest モードでは欄の値を先頭の 512 単位までしか読めない](../commands/type_ja.md#注意点) — 長い文は読めた先頭の一致で受け入れ、残りは確認しません。全文はアプリの表示を `textIs` で見ます。
- [settle: false は操作後の落ち着き待ちを省く](../commands/type_ja.md#注意点) — 早く戻る代わりに、次のステップが動いている最中の画面を見ることがあります。

### 任意の値の検証(thisIs, thisContains, …)
- [値が無い(nil)と否定形の検証は成功する](../commands/any_value_assertion_ja.md#注意点) — `thisIsNot`・`thisContainsNot`・`thisIsEmpty` などは、要素が見つからなかったときの値でも通ります。先に `exist` で確認するか `thisIsNotEmpty()` を書きます。

### 値の検証(valueIs, valueContains, …)
- [入力欄の内容は value* で見る](../commands/value_assertion_ja.md#注意点) — 一部のフレームワーク(Compose Multiplatform と Flutter の iOS・React Native)では入力欄の `text` が placeholder を返すので、`textIs` / `textIsEmpty` を当てません。空欄は `valueIsEmpty` で判定します。
- [否定系と空判定は可視性を見ず、scroll: も無い](../commands/value_assertion_ja.md#注意点) — テキストの検証と同じ規則です。
- [チェーンした検証は取得した時点の値でまず判定する](../commands/value_assertion_ja.md#注意点) — 満たしていなければデバイスをポーリングします。
- [伏せ字の欄への否定の value* / text* の検証は失敗する](../commands/value_assertion_ja.md#注意点) — 伏せ字しか読めず比べられません。伏せ字の長さかアプリのエコーの表示で確認します。iOS の `text*` はラベルを読むので成功します。
- [プレースホルダーと同じ文字を入れた欄は空と読まれる(iOS の SwiftUI・React Native、`xcuitest` モード)](../commands/value_assertion_ja.md#注意点) — `valueIsEmpty` が成功します。プレースホルダーと違う文字を入れます。

### まとめて検証(verify)
- [アサーションが0個だと inconclusive(結論なし)になる](../commands/verify_ja.md#注意点) — passed でも failed でもなく、シナリオも中断しません。レポートには理由が出るので、検証を入れ忘れていないか確認します。
- [ブロック内のコマンドが失敗するとシナリオが中断する](../commands/verify_ja.md#注意点) — 通常の失敗と同じ扱いです。

### wait, waitForDisplay, waitForClose, waitForSettle
- [要素の出現待ちは既に暗黙](../commands/wait_ja.md#注意点) — `exist()` の前に `wait()` は不要です。足りなければ `waitSeconds:` を上げます。
- [wait() は整定のための最後の手段](../commands/wait_ja.md#注意点) — `waitForDisplay` / `waitForClose` の代わりにはならず、画面が止まるのを待つなら `waitForSettle` を使います。
- [waitForDisplay の判定は exist と同じ可視性込み](../commands/wait_ja.md#注意点) — 可視性の判定を外して待ちたいなら `exist(sel, visibility: .any, waitSeconds: 15)` を使います。
- [waitForDisplay / waitForClose はスクロールして探さない](../commands/wait_ja.md#注意点) — 画面外にありうるなら、先にスクロールするか `scrollTo` を使います。
- [iOS ではホーム画面やアプリスイッチャーの静止は待てない](../commands/wait_ja.md#注意点) — `waitForSettle` はテスト対象のアプリが前面に無いと失敗します。
- [画面が2枚ある iOS の端末の waitForSettle はツリーに現れない動きを検出できない](../commands/wait_ja.md#注意点) — iPhone Duo ではピクセルを比べないので、アニメーション・地図・動画が動いていても通ることがあります。

### メモ(writeMemo, readMemo, memoTextAs, writeRunMemo, readRunMemo, …)
- [入力欄への memoTextAs は placeholder を控えることがある](../commands/memo_ja.md#注意点) — `textIs` と同じ読み方になるためです。入力欄の中身は `.value` を `writeMemo` で控えます。
- [dry-run では beforeRun() が走らず、readRunMemo は空](../commands/memo_ja.md#注意点) — `thisIsNotEmpty()` のガードも dry-run では効きません。run メモに頼る手順は run で確認します。

### dry-run(fleetest run --dry-run / ft_dry_run)
- [dry-run は値の検証を比べない](../running/dry_run_ja.md#注意点) — 一致しなくても ✅ になります。dry-run が確認するのはセレクタの綴りなどの形で、値や run メモに頼る手順は run で確認します。
- [dry-run の ifCanSelect は条件の成否に関わらず「→ true」と出る](../running/dry_run_ja.md#注意点) — 両方のブロックをたどるためです。分岐の向きはデバイス実行で確認します。

### MCP での探索(ft_*)
- [iOS では、MCP で確認したセレクタの数え方がシナリオの実行と違うことがある](../tools/mcp_server_ja.md#注意点) — MCP の画面操作は xcuitest モード、実行は既定で inapp-boost モードなので、`[n]` や複数一致の先頭が別の要素を指すことがあります。1つに決まるセレクタで書き、`ft_run_scenario` に `profile` を渡して確認します。

### 実行ログのコメント
- [関数の中のステップの字下げは呼んだ位置の深さを足さない](../testclass/testcode_structure_ja.md#実行ログにはステップのコメントが出る) — 実行ログの字下げは関数の中の入れ子だけで決まり、`for` や `ifCanSelect` の中から呼んでも関数の中のステップはその分下がりません。
- [`switch` の `case` の中のステップは直前の行の子に見える](../testclass/testcode_structure_ja.md#実行ログにはステップのコメントが出る) — `switch` にも `case` にも自分の行が無いためです。分岐の結果を読みたいときは `if` に書き直すか、`case` の中の最初にコメントを書いてください。
- [`@DescribeCommands` を付けられる場所は限られる](../testclass/testcode_structure_ja.md#実行ログにはステップのコメントが出る) — 共通の関数・extension の中の関数のコメントを出すには関数ごとに `@DescribeCommands` を付けます。extension に付けるとコンパイルエラー、同じ型の中(またはトップレベル)の同じ名前の関数2つ、ジェネリックな型・プロトコルの extension の中の関数、関数の中のローカル関数に付けてもコンパイルエラーです。
- [コメントの範囲の最後の文が実行されないと、コメントは次の範囲の前(無ければ節の終わり)に出る](../testclass/testcode_structure_ja.md#実行ログにはステップのコメントが出る) — 最後の文が分岐で走らないと、コメントの位置が実行の順からずれます。別々に出したい文の間は空行で区切ります。ループの直前のコメントと、DSL のコマンドを含まない行(自作の関数だけを呼ぶ行)のコメントは使われません。ループの中で `procedure` だけを覆うコメントも出ません。
- [`else` の無い `if` が偽だったときの見出しは、位置によっては出ない](../testclass/testcode_structure_ja.md#実行ログにはステップのコメントが出る) — 走った枝は「本体のステップが記録されたこと」で決めるので、`→ false` の見出しは同じブロックの中に `if` の後ろのステップが必要です(ブロックの最後の文の `if` では出ません)。本体に DSL のコマンドが無い `if` と `procedure` の中の `if` は見出しを出しません。枝のコマンドが内側の `if` やループの中にしか無い `if` も `→ false` を出しません。条件がステップを記録する1行の `if` は偽でも `→ true` に見えるので、条件は前の行で変数に取ります。`else` / `else if` まで1行に書いた `if` は見出しを出さないので、枝ごとに行を分けます。`if` / `ifCanSelect` の前にはコメントを書いてください。DSL のコマンドと同じ名前の別の呼び出し(`type(of:)`・`semaphore.wait()`)もコマンドとして数えます。

## セレクタ

### セレクタ式
- [型を書かないラベル指定は画像に当たらない](../selector/selector_expression_ja.md#注意点) — 画像しかそのラベルを持たないアイコンは `.image&&ラベル` と書きます。`notExist` / `countIs` も画像を数えません。
- [ラベルは画面に表示された文字とは限らない](../selector/selector_expression_ja.md#注意点) — 読み上げ用の説明にも一致するので、ボタンやアイコンでは、文字が表示されているかを確認しないまま成功することがあります。アイコンや画像のラベルは「表示されていること」の確認に使いません。
- [部分一致のセレクタは検索・絞り込みの「0件」の案内文にも当たる](../selector/selector_expression_ja.md#注意点) — 案内文がクエリを反響するためです。`.clickable&&*…*` のように結果の行の型で絞ります(型は OS で違うのでスナップショットで確認します)。
- [ラベルに番号を付けるときは型も書く](../selector/selector_expression_ja.md#注意点) — iOS の Compose Multiplatform はボタンと中の文字を別々に数えるので、`項目&&[3]` が別のボタンを押すことがあります。`.button&&項目&&[3]` か `#id` で書きます。
- [ラベル指定は入力欄のプレースホルダーに当たらない](../selector/selector_expression_ja.md#注意点) — 値が入った欄では画面からも消えます。`placeholder=…` か `#id` で書きます。
- [`*` が効くのは先頭と末尾だけ](../selector/selector_expression_ja.md#注意点) — 途中の `*` は文字そのものとして比べます。途中を飛ばすなら `textMatches=` の正規表現で書きます。
- [スコープ(>>)の祖先はツリーの上で中身を子に持っている必要がある](../selector/selector_expression_ja.md#注意点) — iOS の Compose Multiplatform で `testTag` だけの Row/Column を祖先にすると、iOS だけ何にも一致しません。一意な `#id`・ラベル・相対セレクタで書きます。

### 型付きセレクタ(Sel)
- [綴り誤りは Sel ではコンパイルエラーになる](../selector/typed_selector_ja.md#注意点) — 文字列版では実行時の構文エラーか、警告なしに生ラベル扱いになります。
- [scrollFrame: だけは文字列版のみ](../selector/typed_selector_ja.md#注意点) — 他の引数が `Sel` 版を持つコマンドでも、`scrollFrame:` には文字列で書きます。
- [#id のある要素は型で絞らない](../selector/typed_selector_ja.md#注意点) — iOS では XCUITest ブリッジ(MCP)と inapp-boost モードで同じ要素の型が違うことがあり(`TabView(.page)` は `collectionView` と `other`)、型で絞ると MCP で通って本番の run で何にも一致しません。同じ id が複数に一致するなら `[n]` か祖先で選びます。
- [生成されるコードは既定で文字列版](../selector/typed_selector_ja.md#注意点) — `Sel` は手書きで型指定を好む人の選択肢です。詳細はセレクタ式のページを参照します。

### WebView
- [`aria-hidden` の文字は一覧に出ない](../selector/webview_ja.md#一覧に出ないもの) — 隠した見出しの下の欄を `:belowInput` で指すと、次の欄に当たります。欄の名前で直接指します。
- [別のサイトの `iframe` と、閉じた shadow DOM の中は読めない](../selector/webview_ja.md#一覧に出ないもの) — 同じサイトの `iframe` と開いた shadow DOM の中は、通常の書き方で指せます。
- [見出しが画面の外にあると、`見出し:belowInput` は見つからない](../selector/webview_ja.md#一覧に出ないもの) — `scroll:` を付けます。
- [アクセシビリティの設定が無いアイコンだけのボタンは、名前の無い `button` として出る](../selector/webview_ja.md#一覧に出ないもの) — 隣の文字から `:rightButton` などで指します。
- [iOS の WebView は、アプリが検査を許可していないと、MCP の一覧と inapp-boost モードの実行で見えるものが違う](../selector/webview_ja.md#mcp-サーバーで見た一覧と実行のときの一覧の違いios) — デバッグ版に `webView.isInspectable = true` を足します。許可しない間は Web の `#id` と空の日付欄が一覧に出ず、画面の外の文字が残ることがあります。`ft_run_scenario` に `profile` を渡して確認します。
- [キーボードの上の「次へ」は、MCP の一覧に出ても inapp-boost モードの実行では見つからない](../selector/webview_ja.md#mcp-サーバーで見た一覧と実行のときの一覧の違いios) — 次の欄を直接指します。
- [Android のリリースビルドの WebView では、書式を付けられる欄への入力がページに伝わらない](../selector/webview_ja.md#書式を付けられる入力欄) — 画面の文字は変わるので、ページ側の変化も検証します。
- [Android の Chrome では、数値の入力欄の値が空と読まれる](../selector/webview_ja.md#android-の-chrome) — その値を表示する別の要素か、スクリーンショットで確認します。
- [Android の Chrome の小さいスクロール領域は、枠を指定しないと行を飛び越す・届かないことがある](../selector/webview_ja.md#android-の-chrome) — ページの中の領域は `scrollFrame:` で指定するか、`maxSwipes:` を増やします。
- [Android の Chrome では、先頭にいるページで `scrollUp()` を使うと再読み込みになる](../selector/webview_ja.md#android-の-chrome) — 先頭へ戻すときは `scrollToTop()` を使い、先頭の要素を `exist` で確認します。
- [Android の Chrome で上へ戻る向きに探すとき、ページの中の動く一覧を1つに決められないと、スワイプせずに失敗する](../selector/webview_ja.md#android-の-chrome) — `scrollFrame:` で一覧を指定します。

## テストデータとクラスを1か所で・順番に流す指定

- [テストは他のテストが作ったデータに頼らない](../writing/test_data_placement_ja.md#注意点) — 書き換えるデータは自分専用のアカウント・一意な名前で `beforeEach()` か `condition` に用意します。
- [run-setup.sh と beforeAll() は何度走っても・同時に走っても壊れない形で書く](../writing/test_data_placement_ja.md#注意点) — 「無ければ作る」は良く、「全部消して入れ直す」は共有サーバーで互いのデータを消します。
- [片付けを合否の前提にしない](../writing/test_data_placement_ja.md#注意点) — 自分が作ったものだけを消し、残っても合否に響かないようにします。
- [beforeRun() / afterRun() はデバッグ実行・プロファイルなしの run・dry-run では走らない](../testclass/creating_testclass_ja.md#注意点) — クラスの `var` では値を渡し合えません(別のプロセス)。run メモを使います。
- [beforeRun() はデバイスも compose.yaml のサーバーも使えない](../testclass/creating_testclass_ja.md#注意点) — 1回の run で fleetest を起動したマシンで1回走り、宛先の許可とデータセットの上書きはそのマシンのものです。マシンごとの準備は `run-setup.sh` / `beforeAll()` に置きます。
- [afterRun() は失敗した run でも走る](../testclass/creating_testclass_ja.md#注意点) — 中断・異常終了のときだけ走らず、合否にも数えません。`@RunHooks` があるプロジェクトの `--fleet` は拒否されます。
- [共有サーバーを初期化する beforeRun() は、同時に使う別の run を壊すことがある](../testclass/creating_testclass_ja.md#注意点) — MCP は `ft_run_scenario` の呼び出しごとに走ります。他の run が動いていても壊れない形で書きます。
- [@RunOnSingleMachine はマシン間で負荷を分けられなくなる](../testclass/creating_testclass_ja.md#注意点) — beforeAll() やデータを1つにまとめたいときと、beforeAll() から run メモ経由で値を渡すクラスにだけ使います。
- [@RequiresDevice / @ExcludesDevice はアプリを起動せずにデバイスの性質を読む](../testclass/creating_testclass_ja.md#注意点) — 接続していない iOS の物理端末は最後に見えた OS を返し、折りたためる Android の物理端末は `.foldable` ではなく、`avdmanager` が失敗すると Emulator の機種名は読めません。実行プロファイルの外のデバイスと `.tag(...)` はまだ使えません。
- [`--serial` / `--port` の指定では @RequiresDevice の条件の一部を確認できない](../testclass/creating_testclass_ja.md#注意点) — iOS Simulator では OS と物理端末・仮想デバイスの別だけを確認し、iOS のモードはどのデバイスでも確認しません。読めない条件は確認せずに実行し、⚠️ の1行で知らせます。ネットワーク越しの端末(`host:port`)は `ro.kernel.qemu` を問い合わせて見分け、これを申告しない仮想デバイスは物理端末として扱います。dry-run は何も飛ばしません。
- [`.minOS(android:)` / `.minOS(ios:)` は自分の OS の台だけを制約する](../testclass/creating_testclass_ja.md#注意点) — `.minOS(android: "13")` だけを書いても iOS の台で走ります。OS を絞るなら `.os("Android *")` / `.os("iOS *")` を併せて書きます。
- [@RunOnSingleDevice はそのクラスの並列が無くなり、順番も決まらない](../testclass/creating_testclass_ja.md#注意点) — 防げるのはそのクラスの中の同時実行だけです。
- [`#if` の中の `@Test` やライフサイクルのメソッドは実行されない](../testclass/creating_testclass_ja.md#注意点) — ビルド時の警告だけで、テストは一覧にも出ません。メソッドは `#if` の外に宣言し、本体の中で分けます。
- [ロックの中でロックを呼ぶとエラーになる](../commands/run_lock_ja.md#注意点) — 入れ子はキーが同じでも別でもエラーです。必要なキーは全部1回の呼び出しで渡します(ロックを取るヘルパー関数をロックの中から呼ぶのも入れ子です)。
- [同時に走らせる必要が無いテストはロックより @RunInOrder を検討する](../commands/run_lock_ja.md#注意点) — `@RunInOrder` のクラスはテストを1台のデバイスで順に流すので、ロックは不要です。
- [@RunInOrder は並列化を妨げ、失敗すると残りは実行されない](../testclass/creating_testclass_ja.md#注意点) — まず1つの @Test にまとめられないかを考えます。@Order は全テストに必須です。後のテストが `launchApp()` / `clearAppData()` をしなければ、アプリの画面の状態がそのまま次のテストに持ち越されます。

- [スクリプトへ渡すデバイス一覧は改行区切り](../writing/extending_ja.md#注意点) — 名前に空白を含むので、`while IFS= read -r d; do ...; done <<< "$FT_IOS_DEVICES"` で読みます。

## 実行プロファイル

- [各シナリオはライト・標準の文字サイズで始まる](../project/run_profile_ja.md#注意点) — プロファイルに書かなくても各シナリオの前後に端末を読んで設定し、run の後もそのまま。ダークや大きな文字を保つなら `appearance` / `textSize` を書く。MCP の `ft_run_scenario` も同じ。
- [書いた値を設定できないとシナリオが失敗する](../project/run_profile_ja.md#注意点) — 書いていない値を戻せないときは警告だけ。確認した版は iOS 26.6.2 の実機と iOS 27.2 の Simulator。
- [フックと run メモはバリアントをまたいで共有する](../project/run_profile_ja.md#注意点) — `beforeAll` / `afterAll` はクラスごとに run で1回、run メモは run 全体で1つ。バリアントごとに分けたい値は `currentVariant` をキーに含める。
- [配置を固定する属性のクラスは全バリアントを同じデバイス(同じマシン)で回し、バリアントごとに続けて回る](../project/run_profile_ja.md#注意点) — `@RunInOrder` の途中の失敗で止まるのは同じバリアントの残りだけ。
- [iOS の「このアプリのみ」の文字サイズは見えない](../project/run_profile_ja.md#注意点) — コントロールセンターでアプリ単位に設定した大きさはツールから読めない。各結果の `displaySettings` に期待・読んだ値・設定したキーが残る。
- [`slimSimulator` は Simulator の次の起動から効く](../project/run_profile_ja.md#注意点) — すでに起動していた Simulator は起動し直さない。run が自分で起動した Simulator は1回だけ起動し直す。止めるのはツールが決めた23個のサービスだけで、`false` で元へ戻す。
- [`@RunInOrder` のテストの間は、表示条件と、実行プロファイルで `landscape` にした向きを戻さない](../project/run_profile_ja.md#注意点) — 同じバリアントのまとまりが終わってから戻す。プロファイルに `orientation` が無ければ、`rotateTo` の向きはテストごとに戻る。MCP の `ft_run_scenario`・デバッグ実行(`--debug`)・`--profile` を付けない実行は、テストの間も向きを戻す。

## UI 部品ごとの癖(現時点の制約)

### 横に送るコンテナは scrollFrame を必ず渡す
- [id の無い横のコンテナは指定できず、横の探索が奥へ届かない](ui_component_patterns_ja.md#横に送るコンテナは-scrollframe-を必ず渡す) — ツリーにコンテナとして出ないと `scrollFrame:` で指せません。アプリ側でコンテナに `#id` を付けます。

### モーダルが開いている間、背後の画面はツリーから消える
- [React Native の accessible な祖先の下は iOS で1要素にまとめられる](ui_component_patterns_ja.md#モーダルが開いている間背後の画面はツリーから消える) — `Tooltip` や `BottomSheetModal` の中身が iOS でだけツリーから消えます。直せるのはアプリ側の `accessible={false}` だけです。
- [Flutter の iOS はオーバーレイを出すと a11y の矩形が縮む](ui_component_patterns_ja.md#モーダルが開いている間背後の画面はツリーから消える) — xcuitest モードでは補正されずタップがずれます。別の画面へ移って戻ってから操作します(既定の inapp-boost は自動補正)。

### ボトムシート
- [RN の BottomSheet を半分開いた状態では iOS の探索がシートを伸ばせない](ui_component_patterns_ja.md#ボトムシート) — 探す前にシートの見出しから上へスワイプして全開にしてから探します。

### 選択式の入力欄(読み取り専用ドロップダウン)
- [候補の行に id が無く、ラベルで選ぶ](ui_component_patterns_ja.md#選択式の入力欄読み取り専用ドロップダウン) — Android View の `MaterialAutoCompleteTextView` と Flutter の `DropdownMenu` は、候補をラベルで指します。

### 日付ピッカー
- [Compose Multiplatform の iOS は、描かれていない前月・翌月の日への exist が通る](ui_component_patterns_ja.md#日付ピッカー) — その日はツリーにだけあります。月を移したことは、見出しの年月かアプリの echo で確認します。

### 引っ張って更新
- [SwiftUI の .refreshable と RN の iOS RefreshControl は長く引かないと始まらない](ui_component_patterns_ja.md#引っ張って更新) — 実測約 470pt 必要です。短い `swipeElementToElement` では反応しないので、画面比率で大きく引く生ジェスチャを使います。
- [iOS の xcuitest モードでは scrollToTop() で更新が1回余分に走ることがある](ui_component_patterns_ja.md#引っ張って更新) — `#id` の無い一覧などで起きます。更新回数の検証は `scrollToTop()` より前に済ませます。
- [Flutter の iOS でも scrollToTop() で更新が走ることがある](ui_component_patterns_ja.md#引っ張って更新) — 一覧がすでに上端にあるときに起きます。更新回数を検証するシナリオでは、回数を読むのを `scrollToTop()` より前に済ませます。
- [更新回数を検証するシナリオは scrollToTop() の後に回数を読まない](ui_component_patterns_ja.md#引っ張って更新) — 上の2件に共通の回避策で、回数の検証はそれより前に済ませます。
- [Android はスクロールする一覧が特定できていれば全フレームワークで起きない](ui_component_patterns_ja.md#引っ張って更新) — `scrollToTop()` / `scrollToBottom()` は a11y のスクロール操作で送るので、端を越えた引っ張りにならないためです。上端の一覧への `scroll: .up` の探索も、一覧が上端と申告し行が上から順に並べば1本もスワイプしません(一覧と一緒に縮むヘッダはこの申告に含まれないので、ヘッダの下のタブを替えた後などに縮んだまま残っていれば、先に `scrollUp()` で開きます)。途中から上へ探して上端に着くと、最後のスワイプの余りで更新が走ることがあります(CMP と RN)。ボトムシートを開いたままスクロールする一覧を特定できない `scrollToTop()` / `scrollUp()` / `swipe` は、画面中央がシートの暗幕なので、スワイプするとシートが閉じることがあります(ステップに「the swipe started on … a full-screen touchable」の注記が付きます。暗幕がツリーに無いシートでも、始点が取っ手など広げる・閉じる操作を持つ要素の上なら「which reports it can expand / dismiss」の注記が付きます)。中の一覧を `scrollFrame:` で指定します。

### アニメーション(フェード・切り替え)
- [Flutter の AnimatedOpacity は iOS では非表示にしてもツリーから消えない](ui_component_patterns_ja.md#アニメーションフェード切り替え) — Android(実機・Emulator)では消えます。OS で結果が違うので、「要素が無いこと」を可視性の根拠にせず、アプリの echo か `checkIsON` / `checkIsOFF` で判定します。

### 画面遷移(ナビゲーション)
- [Android View の NavHostFragment でツールバーの戻るが1つ戻らないことがある](ui_component_patterns_ja.md#画面遷移ナビゲーション) — 調査中です。複数階層を検証するシナリオでは、ツールバーのタップではなく OS の `back()` を使います。

### 伸縮するヘッダ
- [RN の collapsible-tab-view でタブを替えた直後、iOS では先頭の行がヘッダの裏に居る](ui_component_patterns_ja.md#伸縮するヘッダ) — 覆いを避けて送れないので、ヘッダの下に見えている行を押します。

### 入力の種類
- [Android は非フォーカスのポップアップの中身がツリーに現れないことがある](ui_component_patterns_ja.md#入力の種類) — オートコンプリート候補やツールチップは見えない画面があります。候補を直接検証できないときはアプリの echo で確定後の値を確認します。
- [Android の Flutter のオートコンプリートは候補の位置がずれ、tap が選ばずに緑になる](ui_component_patterns_ja.md#入力の種類) — 候補を押した後は必ず選んだ値を `textIs` などで確認します。
- [Android は一部の入力欄で ACTION_SET_TEXT を拒否する](ui_component_patterns_ja.md#入力の種類) — Material の `SearchView` などで起きます。こうした欄では `type` が失敗し、回避策はありません。
- [Android の Flutter で、アプリが書き込みを受け付けていない空の欄には、`type` がキー入力で入力する](ui_component_patterns_ja.md#入力の種類) — 自動送信した後の OTP の欄などです。日本語・改行を含む文字列は失敗になります。
- [RN の iOS(inapp-boost)で欄の直下の候補を押せないことがある](ui_component_patterns_ja.md#入力の種類) — 調査中です。候補がキーボードに隠れない画面構成にするか、確定後の値をアプリの echo で確認します。

### FAB(フローティングアクションボタン)
- [Android View の BottomAppBar は幅が足りないと項目を1アイコンへまとめる](ui_component_patterns_ja.md#fabフローティングアクションボタン) — まとめられた行は id を持てないので、先に `tap("More options||その他のオプション")` でオーバーフローを開いてから押します(ラベルは端末の言語で変わります)。

### 無限スクロール
- [RN の FlatList の onEndReached は初期表示だけで発火することがある](ui_component_patterns_ja.md#無限スクロール) — 回避策は無く、初期読み込み件数を厳密に assert するならアプリの対処に依存します。

### スクロールで隠れるバー
- [Flutter の AnimatedSlide で隠すバーは iOS ではツリーでは元の位置に居ると申告される](ui_component_patterns_ja.md#スクロールで隠れるバー) — 見た目には無いボタンを押すことがあります。Android の Flutter(実機・Emulator)ではツリーから消えました。隠れている間は押さず、バーが出たことを確認してから押します。
- [Compose Multiplatform の iOS で隠れた下部のバーは scroll: .up で出てこない](ui_component_patterns_ja.md#スクロールで隠れるバー) — 一覧の先頭まで戻してバーを出してから押します。

### フレームワーク固有部品
- [Flutter の `CupertinoPicker`(iOS)は `setPickerValue` で値を合わせられない](ui_component_patterns_ja.md#フレームワーク固有部品) — ホイールが `pickerWheel` としてツリーに出ません。`swipeBy` か `gesture` で回し、値はアプリの echo で確認します。

### Link
- [index](../../index_ja.md)
