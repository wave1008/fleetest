# フレームワーク別の注意事項

[in English](framework_caveats.md)

UI フレームワークごとに、シナリオの書き方や結果が変わる点をまとめた索引です。対象アプリのフレームワークの節だけを読めば足ります(アプリの中に WebView の画面があれば、「WebView・ブラウザ」の節も読みます)。
各行は要点だけです。詳しい条件と書き方はリンク先で確認してください。
フレームワークによらない注意事項は[注意事項の一覧](known_caveats_ja.md)に、部品ごとの書き方は[UI 部品ごとの書き方と癖](ui_component_patterns_ja.md)にあります。

## Compose Multiplatform・Jetpack Compose

### Compose Multiplatform・Jetpack Compose の注意事項

- [iOS の Material 3 の SearchBar は、消した後も値が残って見えます](../commands/clear_input_ja.md#注意点) — 画面の文字の読み取り(OCR)で空と分かれば、注記付きで成功します。
- [Android では、読み上げ専用のラベルを持つ部品に、文字が描かれていることを求めません](../commands/existence_assertion_ja.md#注意点)
- [iOS の xcuitest モードと MCP では、`doubleTap` が認識されません](../commands/gestures_ja.md#注意点) — 既定の inapp-boost モードでは動きます(開発署名でないアプリを実機で動かすときを除く)。
- [範囲スライダーは、つまみをラベルで1つ指定します](../commands/gestures_ja.md#注意点) — iOS ではつまみが値を飛び越し、合わせられないことがあります。
- [途中までスワイプするとボタンが出る自前の行は、iOS のモードによって削除まで進むことがあります](../commands/gestures_ja.md#注意点) — 本番と同じモードで確認します。
- [iOS では、`back()` がメニューやシートを閉じただけのときの注記 `back-closed-layer` が、付かないことがあります](../commands/navigation_ja.md#注意点)
- [iOS の xcuitest モードでは、`type` の注記に、ほかの中身が残り、欄が動いたかフォーカスが離れたと出ると、直後の `pressEnter()` は失敗します](../commands/press_enter_hide_keyboard_ja.md#注意点) — 欄をタップして入力し直します。アプリが次の欄へフォーカスを移す作りなら、Enter を押したい欄をタップしてから呼びます。
- [iOS の `hideKeyboard()` は、背景のタップでキーボードを閉じます](../commands/press_enter_hide_keyboard_ja.md#注意点)
- [iOS の xcuitest モードでは、スクロールでダイアログが閉じても検知できません(注記が付きません)](../commands/scroll_ja.md#注意点)
- [iOS のチェックボックスはオンのときだけ状態を報告します](../commands/state_assertion_ja.md#注意点) — `checkIsOFF` の前に、一度 `checkIsON` で確認します。
- [選択中のタブなど、文字だけが中にある部品は、その部品の状態で判定します](../commands/state_assertion_ja.md#注意点)
- [無効な行の中の文字は、有効と申告されます](../commands/state_assertion_ja.md#注意点) — `enabledIsTrue` / `enabledIsFalse` は行の `#id` で確認します。
- [iOS では、開いているダイアログやメニューの裏にある要素は見つかりません](../commands/tap_ja.md#注意点) — 待ち時間を延ばさず、先に閉じます。
- [iOS の inapp-boost モードでは、ダイアログやメニューを開いたまま裏の一覧を探すと失敗します](../commands/tap_ja.md#注意点) — 中の一覧は `scrollFrame:` で指定します。
- [iOS の xcuitest モードと MCP では、半分開いたシートの裏の描かれていない行が、押せていないのに成功することがあります](../commands/tap_ja.md#注意点) — 押した後に結果を確認します。
- [重なりの順が分からないので、覆われた要素でも中心を押すことがあります](../commands/tap_ja.md#注意点) — 押した後に結果を確認します。iOS では、覆われていると画面から読み取れれば、押さずに失敗することもあります。
- [iOS の xcuitest モードと MCP では、一覧の縁で切れた要素は、`tap` が見えている部分を押します](../commands/tap_ja.md#注意点) — `doubleTap` や `type` などは中心を押すので、先にスクロールして全体を出します。
- [Android では、数字キーボードの欄に英字を入力しても注記が付きません](../commands/type_ja.md#注意点)
- [iOS の `type` は、欄が空でも原則として自動で消してから入力します(Android では、空と分かれば省きます)](../commands/type_ja.md#注意点)
- [iOS の Material 3 の SearchBar は、値が入力を映しません](../commands/type_ja.md#注意点) — 入力は `valueIs` ではなく、候補や確定後の結果で確認します。`type` はツールが画面の文字の読み取り(OCR)で確認するので、macOS 26 や OCR がオフのときは失敗します。
- [iOS の inapp-boost モードでソフトウェアキーボードを表示していないときは、1文字ごとに次の欄へ進む画面で続けて `type("2")` と書けません](../commands/type_ja.md#注意点) — `type(sel, "2")` で欄を指定します。
- [iOS の inapp-boost モードでは、確認コード全体を1回で入力すると、文字が最初の欄に残ることがあります](../commands/type_ja.md#注意点) — 1つの欄に数文字ずつ入れる作りや、フォーカスが遅れて移る作りのときです。欄ごとに分けて入力します。
- [横向きの Android では、入力した欄がキーボードの表示中だけ画面の要素から消えると、キーボードを閉じて値を読み直します](../commands/type_ja.md#注意点) — 成功した後もキーボードは閉じたままです。
- [日付・時刻ピッカーの数字入力では、続く `type` が前の欄を上書きすることがあります](ui_component_patterns_ja.md#日付ピッカー) — 次の欄を `tap` してから入力し、決まった値を検証します。
- [iOS の空の入力欄は、`text` がプレースホルダーを返します](../commands/value_assertion_ja.md#注意点) — `value*` で確認します。
- [iOS のパスワード欄は型で分からないことがありますが、値が `•` だけなら伏せ字の欄として扱います](../commands/value_assertion_ja.md#注意点) — `value*` の否定の検証は失敗するので、伏せ字の長さで確認します。`text*` の否定は中身を見ずに成功します。
- [Android では、画像が文字の要素として現れ、ラベル指定に一致することがあります](../selector/selector_expression_ja.md#注意点)
- [iOS では、`testTag` だけを付けた Row/Column をスコープ(`>>`)の祖先にすると、何にも一致しません](../selector/selector_expression_ja.md#注意点)
- [iOS では、ボタンと中の文字を別々に数えます](../selector/selector_expression_ja.md#注意点) — 番号は `.button&&項目&&[3]` のように型を添えて書きます。
- [`testTag` の無い `LazyRow` は、iOS の xcuitest モードで `scrollFrame:` に指定できません](ui_component_patterns_ja.md#横に送るコンテナは-scrollframe-を必ず渡す) — アプリ側で `#id` を付けます。
- [Android では、一覧の途中から上へ探して上端に着くと、更新が走ることがあります](ui_component_patterns_ja.md#引っ張って更新)
- [iOS では、隠れた下部のバーは `scroll: .up` で出てきません](ui_component_patterns_ja.md#スクロールで隠れるバー) — 一覧の先頭まで戻してから押します。
- [iOS で Ktor の CIO エンジンを使うと、WebSocket の突然の切断でアプリが落ちることがあります](../commands/fake_ja.md#注意点) — Darwin エンジンを使うか、アプリで SIGPIPE を無視します。

## Flutter

### Flutter の注意事項

- [iOS では、`clearInput` だけ自動で XCUITest ブリッジに切り替わり、1〜2秒余分にかかります](../commands/clear_input_ja.md#注意点)
- [Android では、読み上げ専用で描かれないラベルの要素は `exist` で失敗します](../commands/existence_assertion_ja.md#注意点) — あることだけなら `visibility: .any` を付けます。
- [iOS の xcuitest モードでは、スライダーを `setSliderValue` で合わせられません](../commands/gestures_ja.md#注意点)
- [範囲スライダーは、つまみを `#range_slider >> .slider[1]` のように1つ指定します](../commands/gestures_ja.md#注意点)
- [途中までスワイプするとボタンが出る自前の行は、iOS のモードによって削除まで進むことがあります](../commands/gestures_ja.md#注意点) — 本番と同じモードで確認します。
- [iOS では、最初の画面でも `back()` がスワイプを送ります](../commands/navigation_ja.md#注意点) — 押せる要素を押していないか、注記と画面で確認します。メニューやシートを閉じただけのときの注記 `back-closed-layer` は、付かないことがあります。
- [iOS の `hideKeyboard()` は、inapp-boost モードでは Enter を送らずに閉じ、xcuitest モードでは Enter で閉じます](../commands/press_enter_hide_keyboard_ja.md#注意点) — Enter で閉じると、検索や送信も実行されることがあります。
- [iOS の inapp-boost モードでは、リターンキーが既定(↵)の欄で `hideKeyboard()` が失敗することがあります](../commands/press_enter_hide_keyboard_ja.md#注意点) — アプリの閉じるボタンなどで閉じます。
- [iOS の inapp-boost モードでは、操作する要素がキーボードの下にあると、ツールが自動でスクロールし、それでも隠れていれば欄のフォーカスを外してキーボードを閉じます](../commands/press_enter_hide_keyboard_ja.md#注意点)
- [iOS の xcuitest モードでは、`scrollFrame:` の領域が短く、指の移動が 18pt 以下になると失敗します](../commands/scroll_ja.md#注意点)
- [重なりの順が分からないので、覆われた要素でも中心を押すことがあります](../commands/tap_ja.md#注意点) — 押した後に結果を確認します。iOS では、覆われていると画面から読み取れれば、押さずに失敗することもあります。
- [Android のデバッグビルドでは、アプリが重なりの順を答えれば、中心を覆われた要素は、スクロールして外せないかぎり押さずに失敗します](../commands/tap_ja.md#注意点)
- [iOS の inapp-boost モードでは、指では別の部品に当たる位置でも `tap` が成功し、注記も付かないことがあります](../commands/tap_ja.md#注意点) — 押した後に結果を確認します。
- [2行に折り返した文中のリンクは、リンクの文字で `tap` しても押せないことがあります](../commands/tap_ja.md#注意点) — 段落と `linkText:` で押します。
- [Android では、数字キーボードの欄に英字を入力しても注記が付きません](../commands/type_ja.md#注意点)
- [`type` は、欄が空でも原則として自動で消してから入力します](../commands/type_ja.md#注意点) — 先に `clearInput` を書く必要はありません。
- [Android では、入力した文字が1文字も描かれていないと失敗することがあります](../commands/type_ja.md#注意点) — macOS 27 以降で画面の文字の読み取り(OCR)がオンのときだけで、欄が空のままなら失敗しません。入力できたかは、アプリが画面に出す値で確認します。
- [iOS の inapp-boost モードでソフトウェアキーボードを表示していないときは、1文字ごとに次の欄へ進む画面で続けて `type("2")` と書けません](../commands/type_ja.md#注意点) — `type(sel, "2")` で欄を指定します。
- [横向きの Android では、入力した欄がキーボードの表示中だけ画面の要素から消えると、キーボードを閉じて値を読み直します](../commands/type_ja.md#注意点) — 成功した後もキーボードは閉じたままです。
- [iOS の inapp-boost モードでも、通常の欄への追記は値の途中に入って失敗することがあります](../commands/type_ja.md#注意点) — 長い値の欄で起きます。`clearInput` で空にしてから、値全体を1回で入力します。
- [iOS の空の入力欄は、`text` がプレースホルダーを返します](../commands/value_assertion_ja.md#注意点) — `value*` で確認します。
- [iOS のパスワード欄は型で分からないことがありますが、値が `•` だけなら伏せ字の欄として扱います](../commands/value_assertion_ja.md#注意点) — `value*` の否定の検証は失敗するので、伏せ字の長さで確認します。`text*` の否定は中身を見ずに成功します。
- [iOS の xcuitest モードでは、ダイアログやツールチップを一度出すとタップの位置がずれます](ui_component_patterns_ja.md#モーダルが開いている間背後の画面はツリーから消える) — 別の画面へ移って戻ってから操作します。
- [`DropdownMenu` の候補には id が無いので、ラベルで選びます](ui_component_patterns_ja.md#選択式の入力欄読み取り専用ドロップダウン)
- [iOS では、`scrollToTop()` で更新が走ることがあります](ui_component_patterns_ja.md#引っ張って更新) — 更新の回数はその前に確認します。
- [iOS では、`AnimatedOpacity` で隠した要素がツリーに残ります(Android では消えます)](ui_component_patterns_ja.md#アニメーションフェード切り替え) — `notExist` は iOS で失敗するので、アプリが画面に出す状態(`visible=false` など)で確認します。
- [Android のオートコンプリートは候補の位置がずれ、選べていないのに `tap` が成功します](ui_component_patterns_ja.md#入力の種類) — 選んだ値を必ず確認します。
- [Android の一部の入力欄は `ACTION_SET_TEXT` を拒否するので、`type` が失敗します](ui_component_patterns_ja.md#入力の種類)
- [Android では、アプリが書き込みを受け付けていない空の欄(自動送信した後の OTP の欄など)に、`type` がキー入力で入力します](ui_component_patterns_ja.md#入力の種類) — 日本語・改行を含む文字列は失敗します。
- [iOS では、`AnimatedSlide` で隠したバーが元の位置にあると報告され、見えないボタンを押すことがあります](ui_component_patterns_ja.md#スクロールで隠れるバー) — ツリーでは見分けられないので、押した後に結果を確認します。
- [iOS の `CupertinoPicker` は `setPickerValue` で合わせられません](ui_component_patterns_ja.md#フレームワーク固有部品) — `swipeBy` か `gesture` で回します。

### Flutter の部品の書き方

- [iOS では、`back()`(画面端からのスワイプ)で戻らないことがあります](ui_component_patterns_ja.md#画面遷移ナビゲーション) — アプリの戻るボタンを `tap` します。
- [シートは、高さの半分を越えてスワイプしないと閉じないことがあります](ui_component_patterns_ja.md#ボトムシート)
- [Android の `DropdownMenu` は、選んだ値がツリーに出ません](ui_component_patterns_ja.md#選択式の入力欄読み取り専用ドロップダウン) — アプリが別の場所に出す選択結果の文字で確認します。
- [日付ピッカーの OK / Cancel には id がありません](ui_component_patterns_ja.md#日付ピッカー) — 日付は `*January 20, 2026*` のように年まで書きます。
- [時刻ピッカーの文字盤はツリーに出ません](ui_component_patterns_ja.md#時刻ピッカー) — 数字入力に切り替えて入力します。
- [タブのラベルに「Tab 3 of 3」のような文言が付くので、`*タブC*` のように部分一致で指定します](ui_component_patterns_ja.md#タブ固定横スクロールナビゲーションバー)
- [検索バーを押すと、id の無い別の入力欄が開きます](ui_component_patterns_ja.md#検索バー) — `type(".textField", "…")` で入力します。
- [入力欄に付けた id は、欄を包む入れ物に付きます](ui_component_patterns_ja.md#入力の種類) — `type("#field >> .textField", "…")` のように中の欄を指定します(パスワード欄は `>> .input`)。
- [アラートやアクションシートのボタンには id が無いので、ラベルで指定します](ui_component_patterns_ja.md#ダイアログアラート入力つきアクションシート全画面トースト)

## React Native

### React Native の注意事項

- [iOS では、`@react-native-community/slider` を `setSliderValue` で合わせられません](../commands/gestures_ja.md#注意点)
- [入力欄を `memoTextAs` で控えると、プレースホルダーが入ることがあります](../commands/memo_ja.md#注意点) — `.value` を `writeMemo` で控えます。
- [`setAppearance` / `setTextSize` の後に、アプリが最初の画面へ戻ることがあります(Android・iPad)](../commands/navigation_ja.md#注意点) — シナリオの最初に変えます。
- [iOS の `hideKeyboard()` は、inapp-boost モードでは Enter を送らずに閉じます](../commands/press_enter_hide_keyboard_ja.md#注意点) — xcuitest モードでは Enter を送ることがあります。
- [iOS の inapp-boost モードでは、操作する要素がキーボードの下にあると、ツールが自動でスクロールし、それでも隠れていれば欄のフォーカスを外してキーボードを閉じます](../commands/press_enter_hide_keyboard_ja.md#注意点)
- [iOS の inapp-boost モードでは、1回のスクロールで進む距離が xcuitest モードの約半分です](../commands/scroll_ja.md#注意点) — `scrollTo` か `tap(..., scroll:)` を使います。
- [重なりの順が分かるので、覆われた要素を誤って押さないための確認が働きます(iOS は inapp-boost モードだけで、MCP の操作では働きません)](../commands/tap_ja.md#注意点)
- [iOS の inapp-boost モードでは、ダイアログやシートを開いたまま裏の一覧を探すと、原則として失敗します](../commands/tap_ja.md#注意点)
- [Android では、ラベルも `testID` も無い自前の暗幕は認識されず、裏の要素への操作が成功します](../commands/tap_ja.md#注意点) — `accessibilityLabel` を付けます。
- [空の入力欄は、`text` がプレースホルダーを返します](../commands/value_assertion_ja.md#注意点) — `value*` で確認します。
- [iOS の `xcuitest` モードでは、プレースホルダーと同じ文字を入れた欄は空と読まれます](../commands/value_assertion_ja.md#注意点) — プレースホルダーと違う文字を入れます。
- [iOS では、`accessible` な祖先の中身が1つの要素にまとめられ、中の要素が見つかりません](ui_component_patterns_ja.md#モーダルが開いている間背後の画面はツリーから消える) — アプリ側で `accessible={false}` にします。
- [iOS では、半分開いた `BottomSheet` が探索では広がりません](ui_component_patterns_ja.md#ボトムシート) — 見出しから上へスワイプして全開にしてから探します。
- [iOS の `RefreshControl` は、約 470pt 引かないと始まりません](ui_component_patterns_ja.md#引っ張って更新) — `gesture` で大きく引きます。
- [Android では、一覧の途中から上へ探して上端に着くと、更新が走ることがあります](ui_component_patterns_ja.md#引っ張って更新)
- [iOS の `react-native-collapsible-tab-view` では、タブを替えた直後に先頭の行がヘッダの裏に隠れます](ui_component_patterns_ja.md#伸縮するヘッダ) — 見えている行を押します。
- [Android では、全画面の `Modal` を開いたままでも、裏の要素を探すスワイプが送られます](ui_component_patterns_ja.md#ダイアログアラート入力つきアクションシート全画面トースト) — 先に閉じます。
- [iOS の inapp-boost モードでは、欄のすぐ下に出る候補がキーボードに隠れて押せないことがあります](ui_component_patterns_ja.md#入力の種類)
- [`FlatList` は、スクロールしなくても次のページを読み込むことがあります](ui_component_patterns_ja.md#無限スクロール) — 初期の件数を厳密に確認しません。

### React Native の部品の書き方

- [`native-stack` の戻るボタンには `testID` が付きません](ui_component_patterns_ja.md#戻るボタンの指し方はフレームワークで違う) — `back()` で戻ります。
- [Android では、メニューを開いて `back()` を呼ぶと、画面ごと戻ることがあります](ui_component_patterns_ja.md#ドロップダウンメニュー--ポップアップメニュー)
- [Android の日付ピッカーの OK / Cancel には `testID` が付きません](ui_component_patterns_ja.md#日付ピッカー) — ラベルで指定します。
- [Android では、端からのスワイプが OS の「戻る」と重なります](ui_component_patterns_ja.md#ドロワー) — ドロワーはアプリのボタンで開きます。
- [iOS の下部タブのラベルには「tab, 2 of 3」が付くので、部分一致で指定します](ui_component_patterns_ja.md#タブ固定横スクロールナビゲーションバー)
- [`react-native-paper` のツールチップは押している間だけ出ます](ui_component_patterns_ja.md#ツールチップ) — `hold { }` の中で確認します。
- [`react-native-paper` には、つまみが2本の範囲スライダーがありません](ui_component_patterns_ja.md#チップと分割ボタン) — アプリが2本のスライダーで作っていれば、別々に操作します(iOS の `@react-native-community/slider` は `setSliderValue` で合わせられません)。
- [ドラッグの並べ替えは、作りによっては指を離した位置まで一度に動きます](ui_component_patterns_ja.md#並べ替えドラッグ)

## SwiftUI・UIKit(iOS)

### SwiftUI・UIKit の注意事項

- [スライダーは `swipeBy` では動かないことがあります](../commands/gestures_ja.md#注意点) — `setSliderValue` で合わせます。
- [SwiftUI の `hideKeyboard()` は Enter で閉じるので、検索や送信も実行されることがあります](../commands/press_enter_hide_keyboard_ja.md#注意点) — 複数行の欄では、閉じずに改行が入ります。
- [inapp-boost モードでは、1回のスクロールで進む距離が xcuitest モードの約半分です](../commands/scroll_ja.md#注意点) — `scrollTo` か `tap(..., scroll:)` を使います。
- [inapp-boost モードでは、スクロールしても `scrollPosition(id:)` に同期した「今の項目」が変わらないことがあります](../commands/scroll_ja.md#注意点) — 横の列や `.viewAligned` では `flick` を使います(1ページずつ止まる作りでは起きません)。
- [アクションシートやアラートを開いたままスクロールすると、閉じてしまうことがあります](../commands/scroll_ja.md#注意点) — 注記 `modal-gone-after-scroll` が付きます。
- [SwiftUI の `Button` で自作したチェックボックスは、状態を報告しません](../commands/state_assertion_ja.md#注意点) — `textIs` で確認するか、アプリ側で状態を公開します。
- [UIKit は inapp-boost モードで重なりの順が分かるので、覆われた要素を誤って押さないための確認が働きます(MCP の操作では働きません)](../commands/tap_ja.md#注意点)
- [inapp-boost モードでは、ダイアログやシートを開いたまま裏の一覧を探すと、原則として失敗します](../commands/tap_ja.md#注意点) — 背面を操作できる折りたたんだシートで、背面の一覧に指が届くと確認できたときだけ探します。
- [SwiftUI は重なりの順が分からないので、覆われた要素でも中心を押すことがあります](../commands/tap_ja.md#注意点) — 押した後に結果を確認します。覆われていると画面から読み取れれば、押さずに失敗することもあります。
- [inapp-boost モードでは、スワイプのボタンが出たままの行を押すと、ボタンが閉じるだけです](../commands/tap_ja.md#注意点) — 人が押したときと同じ動きです。
- [SwiftUI の文中のリンクは、MCP では見えてもシナリオでは見つかりません](../commands/tap_ja.md#注意点) — `tap(要素, linkText:)` を使います。
- [inapp-boost モードでは、空と分かる欄を消す操作を省きます](../commands/type_ja.md#注意点)
- [SwiftUI の `TabView(.page)` などは、モードによって型が変わります](../selector/typed_selector_ja.md#注意点) — `#id` のある要素を型で絞り込みません。
- [SwiftUI の `.refreshable` は、約 470pt 引かないと始まりません](ui_component_patterns_ja.md#引っ張って更新) — `gesture` で大きく引きます。
- [iOS の `xcuitest` モードでは、プレースホルダーと同じ文字を入れた欄は空と読まれます](../commands/value_assertion_ja.md#注意点) — プレースホルダーと違う文字を入れます。

### SwiftUI・UIKit の部品の書き方

- [戻るボタンは、固定の id `#BackButton` で指定します](ui_component_patterns_ja.md#戻るボタンの指し方はフレームワークで違う)
- [SwiftUI の `Menu` の項目に付けた id は、ツリーに出ないことがあります](ui_component_patterns_ja.md#ドロップダウンメニュー--ポップアップメニュー) — そのときはラベルで指定します。
- [`Picker(.menu)` で選んだ値は、ラベルに出ます(`.value` はありません)](ui_component_patterns_ja.md#選択式の入力欄読み取り専用ドロップダウン)
- [`.swipeActions` の行は、スワイプの後に出る「削除」ボタンを押して消します](ui_component_patterns_ja.md#スワイプで削除)
- [`.searchable` の検索欄には id を付けられません](ui_component_patterns_ja.md#検索バー) — プレースホルダーで指定します。
- [`.alert` の中の `TextField` には id を付けられません](ui_component_patterns_ja.md#ダイアログアラート入力つきアクションシート全画面トースト) — 欄が1つなら `type(".textField", "…")` で入力します。
- [`Stepper` の増減ボタンは `#<id>-Increment` / `#<id>-Decrement` で指定します](ui_component_patterns_ja.md#ステッパーと進捗)

## Android の View(View/XML)

### Android の View の注意事項

- [読み上げ専用のラベルを持つ部品に、文字が描かれていることを求めません](../commands/existence_assertion_ja.md#注意点)
- [検索・移動・送信キーを持つ欄では、`pressEnter()` が欄のアクションに届かないことがあります](../commands/press_enter_hide_keyboard_ja.md#注意点) — ステップは注記付きで成功するので、結果を検証します。
- [重なりの順が分かるので、覆われた要素を誤って押さないための確認が働きます(MCP の操作では働きません)](../commands/tap_ja.md#注意点)
- [ラベルの無い自前の暗幕は認識されず、裏の要素への操作が成功します](../commands/tap_ja.md#注意点) — `contentDescription` を付けます。
- [空と分かる欄を消す操作は省きます](../commands/type_ja.md#注意点)
- [`TextInputLayout` の `#id` をタップした後の `type("…")` は、中の入力欄に入力します](../commands/type_ja.md#注意点)
- [`MaterialAutoCompleteTextView` の候補には id が無いので、ラベルで選びます](ui_component_patterns_ja.md#選択式の入力欄読み取り専用ドロップダウン)
- [画面を何段も進んだ状態では、ツールバーの戻るで1つ戻らないことがあります](ui_component_patterns_ja.md#画面遷移ナビゲーション) — `back()` を使います。
- [Material の `SearchView` などは `ACTION_SET_TEXT` を拒否するので、`type` が失敗します](ui_component_patterns_ja.md#入力の種類)
- [`BottomAppBar` は、幅が足りないと項目を「その他のオプション」にまとめます](ui_component_patterns_ja.md#fabフローティングアクションボタン) — ラベルは端末の言語で変わるので、先に `tap("More options||その他のオプション")` で開きます。

### Android の View の部品の書き方

- [ツールバーの戻るボタンには id が無いので、ラベルで指定します](ui_component_patterns_ja.md#戻るボタンの指し方はフレームワークで違う)
- [`PopupMenu` の項目には id が無いので、ラベルで指定します](ui_component_patterns_ja.md#ドロップダウンメニュー--ポップアップメニュー)
- [`MaterialDatePicker` の OK / キャンセルには id を付けられません](ui_component_patterns_ja.md#日付ピッカー) — ラベルで指定します。
- [`MaterialTimePicker` の OK / キャンセルには id を付けられません](ui_component_patterns_ja.md#時刻ピッカー) — ラベルで指定します。
- [端からのスワイプが OS の「戻る」と重なるので、ドロワーはアプリのボタンで開きます](ui_component_patterns_ja.md#ドロワー)
- [ツールチップの文字はツリーに出ません](ui_component_patterns_ja.md#ツールチップ) — `hold { }` の中で、アプリが出す状態を確認します。
- [貼り付いている間の見出しは、作りによってはツリーに出ません](ui_component_patterns_ja.md#貼り付く見出し)

## WebView・ブラウザ

### WebView・ブラウザの注意事項

- [Android では、ブラウザなど別のアプリが前面にあるまま通ったジェスチャに、注記 `acted-on-other-app` が付きます](../commands/gestures_ja.md#注意点)
- [iOS Simulator の `clearAppData()` は WebView の Cookie を消しません](../commands/install_app_ja.md#注意点) — ログアウトした状態から始めるときは、シナリオでログアウトします。
- [iOS の Safari では、`openURL` で開いたページが履歴に入らないことがあります](../commands/launch_app_ja.md#注意点) — 戻る・進むはリンクで移って確認します。
- [`launchApp` はアプリのデータを消しません](../commands/launch_app_ja.md#注意点) — `clearAppData()` でも、iOS Simulator の WebView の Cookie は残ります。
- [Android では、ブラウザの新しいタブで `back()` を呼ぶと、タブを閉じずに前のアプリへ移ります](../commands/navigation_ja.md#注意点) — タブは、タブの一覧の閉じるボタンで閉じます。
- [iOS の `hideKeyboard()` は、inapp-boost モードでは入力欄からキーボードを外して閉じます](../commands/press_enter_hide_keyboard_ja.md#注意点) — xcuitest モードでは背景のタップ、続けて Enter になります。
- [iPad の xcuitest モードと MCP では、`hideKeyboard()` が失敗します](../commands/press_enter_hide_keyboard_ja.md#注意点)
- [対象がキーボードの下にあると、キーボードを閉じてから操作します](../commands/press_enter_hide_keyboard_ja.md#注意点)
- [iOS の inapp-boost モードでは、`pressEnter()` は複数行の欄に改行を1つ入れます](../commands/press_enter_hide_keyboard_ja.md#注意点) — 欄を読めないときは注記付きで成功するので、値を検証します。
- [Android では、スクリーンショットに WebView の画面が写らないことがあります](../commands/screenshot_ja.md#注意点) — 画面の確認には `exist` / `notExist` を使います。
- [WebView のキャッシュが効くと、`stub` で差し替えたい通信のリクエストが出ません](../commands/stub_ja.md#注意点) — キャッシュが無い状態にしてから検証します。
- [WebView にキャッシュがあると、`fake` にリクエストが届かないことがあります](../commands/fake_ja.md#注意点) — キャッシュを消してからテストします。
- [WebView の欄では、`type` は欄が空でも原則として自動で消してから入力します](../commands/type_ja.md#注意点)
- [Android では、セレクタの無い `type` に注記 `type-focus-not-reported` が付くことがあります](../commands/type_ja.md#注意点) — 入力できたかを確認します。
- [Android の Chrome の小さいスクロール領域は、枠を指定しないと行を飛び越す・届かないことがあります](../selector/webview_ja.md#android-の-chrome) — ページの中の領域は `scrollFrame:` で指定するか、`maxSwipes:` を増やします。
- [Android の Chrome では、数値の入力欄の値が空と読まれます](../selector/webview_ja.md#android-の-chrome) — その値を表示する別の要素か、スクリーンショットで確認します。
- [Android では、上へ戻る向きに探す前に、まだ動かせるものがあるかをページに問い合わせます](../selector/webview_ja.md#android-の-chrome) — 何も動かないと分かれば、スワイプせずに終えます。
- [Android の Chrome では、上へ戻る向きに探すときに、動く一覧を1つに決められないとスワイプせずに失敗します](../selector/webview_ja.md#android-の-chrome) — `scrollFrame:` で一覧を指定します。
- [iOS の MCP では、一覧が実行のときと違うことがあります](../selector/webview_ja.md#mcp-サーバーで見た一覧と実行のときの一覧の違いios) — 理由は MCP の応答に出ます。
- [iOS の inapp-boost モードでは、どの欄にもフォーカスが無いと、セレクタなしの `type` は失敗します](../commands/type_ja.md#注意点) — 欄を `tap` するか、セレクタを渡します。
- [iOS の inapp-boost モードでは、確認コード全体を1回で入力すると、文字が最初の欄に残ることがあります](../commands/type_ja.md#注意点) — ページが遅れてフォーカスを移す作りのときです。欄ごとに分けて入力します。
- [書式を付けられる入力欄は、Android のリリースビルドでは入力がページに伝わりません](../selector/webview_ja.md#書式を付けられる入力欄)

### WebView・ブラウザの部品の書き方

- [iOS の xcuitest モードでは、HTML の id を `#id` で指定できません](../selector/webview_ja.md#id-が使えるかは読み取り経路で決まる)
- [画面に見えている文字のとおりに指します](../selector/webview_ja.md#画面に見えているとおりに指定する) — 文の途中のリンクは、文全体でもリンクの部分だけでも指せます。
- [入力欄は、id とプレースホルダーを `||` で並べて `#email_input||#Email` のように書きます](../selector/webview_ja.md#入力欄は2つの節で書く) — どちらが出るかは環境で変わります。

### Link
- [index](../../index_ja.md)
