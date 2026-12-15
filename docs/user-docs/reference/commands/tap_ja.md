# tap, tapAppIcon

[in English](tap.md)

画面上の要素、または座標をタップします。

## 関数

| 関数 | 説明 |
|---|---|
| `tap(sel, holdSeconds: 0, maxGestureSeconds:containerInference:linkText:settle:waitSeconds:scroll:maxSwipes:)` | セレクタにマッチする最初の要素をタップします。`holdSeconds` を 0 より大きくすると長押しになります(既定 0 = 通常タップ。上限は既定 10 秒で、`maxGestureSeconds:` を渡すとこの1回だけ最大 60 秒まで上げられます)。タップ前に対象が操作可能になるまで待ちます(後述)。タップした要素を返すので、検証をそのままチェーンできます(`tap("#btn_ok").textIs("OK")`)。 |
| `tap(sel, linkText: "文字列")` | セレクタで解決した要素の**中で** `linkText` が描かれている位置をタップします。段落の中の文中リンクのように、Compose Multiplatform・Android の View(`ClickableSpan`)・SwiftUI(`AttributedString` のリンク)ではアクセシビリティツリーにノードとして出ないものを押すためのものです。位置は、まずツリー(`linkText` に label か value が一致する子孫。Flutter・React Native はリンクがノードとして出ます)、iOS の inapp-boost モードでそこに無ければ次にアプリの XCUITest ブリッジのツリー(SwiftUI のリンクはそこで見つかります)、それでも無ければ要素のピクセルを OCR で読んで決めます。OCR は **macOS 27+ だけ**で使えます。macOS 26 では、どちらのツリーでも位置が決まらないとき、撮る前にその旨を示して失敗します。いずれでも見つからなければステップは失敗し、OCR が読めた行を添えます。要素の中心へ知らせずに落とすことはありません。どの方法で決めたか(`tree` / `ocr` / `the app's XCUITest tree`)はステップの注記に残ります。iOS の MCP ツール(XCUITest ブリッジ経由)ではこのリンクが独立した要素として見えることがありますが、シナリオは既定の inapp-boost モードで動き、そこでは見えません。探索でリンクが要素として見えても `tap(要素, linkText:)` と書いてください。2行に折り返したリンクは OCR では見つかりません。`linkText:` を省くと要素の中心をタップします。 |
| `tap(x: Double, y: Double, holdSeconds: 0, maxGestureSeconds:, settle:)` | 座標を直接タップします。座標は snapshot の `screen` と同じ座標系です(iOS = pt / Android = px。dp ではありません)。セレクタで指せるならそちらを優先してください。画面の外の点は、何も送らずに失敗になります(負の座標は常に。要素の一覧を読む場面では画面の大きさまで確認します)。iOS の inapp-boost モードでは、画面外の点は失敗になります。ソフトキーボードの上の点は、XCUITest ブリッジで実行するのでキーが押されます。キーボードの下を押したいときは、先に `pressEnter` か `hideKeyboard` でキーボードを閉じてください。スクロールコンテナで切れて見えていない要素は、frame が点を含んでも activate せず、その点に実際に見えている物へタッチを送ります(注記 `<element> contains this point but is clipped by its scroll container here (not drawn), so it was not activated; sent a touch to what is on screen at that point` が付きます)。 |
| `tap(sel, scroll: .noScroll)` | `withScrollDown { }` ブロックの中でも、この1コマンドだけスクロールせずにタップします。 |
| `tapAppIcon(name?)` | ホーム画面のアイコンをタップします。名前の照合と探索の順は [navigation](./navigation_ja.md) を参照。 |

## 例

```swift
tap("#login_btn||ログイン")
tap("設定", scroll: .down)             // 画面外(スクロールしないと見えない位置)にある項目を探索してからタップ
tap("#row_03", holdSeconds: 1)         // 長押し
tap("#txt_terms", linkText: "利用規約")           // 段落の中のリンク
tap(x: 120, y: 640)                    // セレクタで指せないときだけ
```

## 注意点

- **`scroll: .noScroll` を渡したとき**: 対象がスクロールの一覧の外にあると報告された場合(一覧の窓の外に残った行など)でも、一覧を送って引き戻しません。外のまま押すと背面の物に当たるか何も起きないので、押さずにステップを失敗にします(`did not touch <セレクタ>: … scroll: .noScroll sends no swipe, so it was not brought back into the container (nothing was touched)`)。`scroll:` を省いた `tap` は、従来どおり一覧を送って引き戻してから押します。`type`・`clearInput`・`hold` も同じです。
- **重なりの順(どの要素が手前に描かれているか)を、ツールが画面から知れるとき**だけ、次の3つ(複数一致・覆われた中心・覆いの下の一覧外の対象)が働きます。知れるのは
  iOS の UIKit・React Native のアプリ(inapp-boost モード)と、Android の View・React Native のアプリです。
- **同じセレクタに複数の要素が一致するとき**: 先頭の要素が手前の別の要素に覆われていて、覆われていない要素が別にあれば、
  そちらを押します(注記が付きます)。どの要素も覆われていて押せる場所が無いときは、何も押さずにステップを失敗にします。
- **対象の中心がタブバーや固定フッタなど手前の要素の下に潜っているとき**: まず一覧を1回送って外します。外せなければ中心は押さず
  (押すと手前のタブに当たって別の画面へ移るため)、対象のうち覆われていない見えている部分を押します(注記が付きます)。
  見えている部分が薄すぎる(8pt・Android は 8dp 未満)ときは、何も押さずにステップを失敗にします。長押し・`doubleTap` も同じです。
- **一覧の外にある対象(スクロールで隠れた上部バーのボタン等)が、ナビゲーションバーなどの下に潜っているとき**: 一覧を1回送っても
  出てこない形なので、`scroll:` が無ければ何も押さずにステップを失敗にし、送る向き(`scroll: .up` 等)を案内します。
  `scroll:` を書くと、対象が覆いの下から出るまで一覧を送ってから押します。
  失敗文は `did not touch <セレクタ>: its centre is under <覆っている物>, and touching it there would land on something else (nothing was touched). Add scroll: .up so the list is scrolled until the target comes out`(向きは状況に合うもの)の形です。
- **対象が見つからず、手前の窓やモーダルが対象をツリーから外しているとき**: iOS の inapp-boost モードだけ、アプリが「別の窓が手前にある」「モーダルビュー(`accessibilityViewIsModal`)や Compose Multiplatform のダイアログ・メニューの層が開いていて外側の要素がツリーから外れている」と申告します。このとき失敗文がその窓やモーダルの名前を挙げます(窓: `a window in front of the app at (x,y WxH) covers N element(s), which are left out of the tree; the target may be behind it. Close that window … — waiting will not bring the target back` / モーダル: `a modal view or popup layer at (x,y WxH) is open and left N element group(s) out of the tree; if the target is behind it, close the modal (dismiss the dialog) first …`)。**これに `waitSeconds:` を伸ばして対処しないでください**。窓やモーダルを閉じるまで対象は戻ってきません。前のステップでダイアログやシートを閉じるか、`irregularHandler` で宣言してください。xcuitest モードと Android にはこの申告が無く、従来どおりの「見つからない」の文言になります。
- **対象が見つからないとき(iOS の inapp-boost モード)**: `scroll:` の探索が、アプリの要素の一覧で対象を見つけられずに終わると、ツールは XCUITest の要素の一覧を1回だけ調べます。1つに決まり、プラットフォームが「押せる」と答え、手前に覆う物が無ければ、その中心を本物のタッチで押します(注記が付きます)。そうでなければ従来どおり失敗にし、押さなかった理由を文言に添えます。序数だけのセレクタ(`[2]` のみでスコープ無し)はこの調べの対象外です。
- **モーダルが開いたまま送りの探索を始めるとき(iOS の inapp-boost モード)**: 申告されたモーダル(ダイアログ・メニューの層)の枠の中にスクロールできる領域が1つも無い、または送る領域(`scrollFrame:` で指定した枠)がモーダルの枠の外にあると、探索を始めずにステップを失敗にします(Compose Multiplatform では、裏の一覧を送るとポップアップが閉じ、閉じた後の画面の物を押して緑になるため)。モーダルの中の一覧を送るときは `scrollFrame:` でその一覧を指定してください。背面を操作できる折りたたんだシート(SwiftUI の `.presentationBackgroundInteraction`)のように、背面の一覧に指が届くとアプリへの問い合わせで確認できたときは止めずに、その一覧の中で探索します(UIKit・SwiftUI・React Native のアプリで、キーボードが出ておらず、送る道筋にシートが重ならないときだけ)。このときの探索はその一覧を送るだけです。縁で見切れた・シートの下に隠れた対象は同じ一覧を短く送って出してから押し、一覧の中で送れなければ失敗にします。その一覧の対象が一覧の外・縁にまたがる・シートの下にあるとき、背面の他の要素の中心がシートの下にあるときは押しません(`type` も同じ。シート自身の部品は押せます)。探索の送りでモーダルが閉じ、枠の外の要素が戻ってきたときも、その時点で探索を止めて失敗にします(閉じた後の画面の物は押しません)。上の XCUITest の要素の一覧を調べる段も、探索の始めに開いていたモーダルが消えていれば押しません。
- **重なりの順を知れない画面**(SwiftUI・Compose Multiplatform・Flutter のアプリ、iOS の xcuitest モード、MCP の操作)では、
  ツールは手前かどうかを推測せず、対象の中心を押します。重なりは端末の画面の大きさで変わるので、シナリオを書く時点では
  避けられません。押した後に結果を確認するステップが失敗し、その直前の操作の対象に別の要素が重なっていた疑いがあれば、
  失敗の文言がその要素の名前を挙げ、「その操作の時点で対象が覆われないように、覆っている物を閉じるか、対象を送って外してから押す」
  ようシナリオの直し方を案内します。直すのはあなたです(失敗した端末の画面を見て判断してください)。
  iOS では、プラットフォームが「その位置では押せない」と答えたときだけ、押さずに失敗にします。このときの文言は、手前のシートやパネルを
  閉じるか、このステップの前に一覧を送って対象を外すよう案内します。
  iOS では(どちらのモードでも)、対象の中心に別の要素が重なっているとき、押す前に対象の枠に描かれた文字を画面から読みます
  (OCR によるテキストの可視性検証(`ocrTextVisibilityCheck`)が有効で、対象が自分の文字を持つときだけ。それ以外は従来どおり中心を押します)。
  対象の文字ではなく重なっている要素の文字が描かれていれば、中心を押すとそちらに当たります。対象の枠のうち重なっている要素の外に
  押せる厚み(幅・高さとも 8pt 以上)の部分が残っていれば、その部分を押します(注記 `touched the part of the target outside <要素>`)。
  残っていなければ押さずに失敗にします
  (`did not touch <セレクタ>: where its frame is, the screen shows the text of <要素> … (nothing was touched)`)。
  inapp-boost モードの in-app ブリッジは覆いを通り抜けて対象に届けられますが、人には押せないので同じく失敗にします。
  Android では押したうえで注記を付けます。
  重なっているのが一覧の上端か下端に貼り付いた見出しの帯で、その文字が対象の枠に描かれていると読めたときは、失敗にする前に一覧を送って
  対象を見出しの外へ出してから押します(注記 `scrolled the container to bring the target out from under <見出し>`)。
- **Android の Flutter でアプリが手前と答えた覆いの下の対象**: アプリ(デバッグビルド)が重なりの順を答えるときは、手前と答えられた要素(押せる要素か、押せる要素の中の文字か、スクロールする一覧。シートの題名と行の間の空いた帯も一覧が受けます)が
  対象の中心を覆っていれば、押す前に一覧を送って対象を外し、外せなければ押さずに失敗にします(`its centre is covered by <要素>, which the app reports is drawn in front of it`)。
  見えている部分を選んで押す段は無いので、中心だけ覆われて端が見えている行も失敗します。覆っている物を閉じるか、対象を送って外してから押してください。
  これは座標で触る操作(tap・doubleTap・長押し・ドラッグの始点・ピンチ・swipeBy・gesture)だけで、`clearInput`・`type` には掛かりません。
  1行に収まる文中のリンクは、同じ文の折り返した続きの文字(その枠がリンクの中心を含む)には覆われていないと扱います(リンクと折り返した文字の他にも、画面に出ている部分が同じ文にあるとき。その2つだけの文は注記が残ります)。
- **iOS の xcuitest モード(と MCP の操作)で、一覧の一部が画面に描かれていないとき**: キーボードを出したまま開いたメニューは、台がキーボードの上に収まるよう縮み、台の外の項目は描かれません。このモードのツリーには台が出ないので、ツールは一覧が画面の外まで続いていると読みます。このとき押す前に XCUITest に押せるかを確認し、台の縁で一部だけ見える項目は見えている部分を押します(注記が付きます)。台の外の項目は押さずにステップを失敗にするので、`tap("項目 14", scroll: .down)` のように `scroll:` を書いて、一覧を送ってから押します。入力欄は中心で操作するので、中心が描かれていない欄への `type` も失敗にします。既定の inapp-boost モードでは `scroll:` が無くても届きます。
- **iOS の xcuitest モード(と MCP の操作)で、対象が入れ物の縁で切れているとき**: XCUITest は、周りのビューに切られた後に見えている部分を報告します。対象の中心がその外なら、見えている部分を押します(注記が付きます)。ツリーに入れ物が出ない画面(Compose Multiplatform 等)でも同じです。シナリオの `tap`(`holdSeconds:` なし)と `holdStart`、MCP の `ft_tap` が対象で、上のほかの確認が何も言わなかったときだけです。ほかのタッチ(`holdSeconds:` 付きの `tap`・`doubleTap`・`type` と `clearInput` のフォーカスを当てるタップ・ドラッグの始点・MCP のほかのタッチの操作)は中心を使います。見えている部分が 8pt 未満なら、この寄せ方はしません。この報告は手前に何が描かれているかは言わないので、ヘッダに重なっているだけの行は中心を押します。
- **Android で、ラベルも `testID` / `contentDescription` も持たない自前の暗幕(全面を覆う View)でダイアログを覆っているとき**: 暗幕がツールに見えないので、裏の要素への `tap` / `type` が注記なしで成功し、ダイアログは開いたままです(`type` は裏の欄に値が入ります)。暗幕にラベル(React Native は `testID` / `accessibilityLabel`、Android の View は `contentDescription`)を付けると、ツールが覆いとして認識し、`its centre is covered by …` でステップを失敗にします。ダイアログを開いたまま裏を操作せず、押した後・入力した後にダイアログが残っていないかを確認してください。同じ理由で、ドロワーの面のようにラベルの無い View が、ラベルの付いた暗幕(`Close drawer` 等)の中心を覆っていると、暗幕をラベルで押すと面の下の中心を押し、注記なしの成功のまま閉じません。暗幕を押して閉じるときは、面の外の座標を押すか、`back()` で閉じてください。
- **アプリが落ちて別のアプリが前面に出ているとき**: 起動したアプリのプロセスが居ないのに、画面のツリーが別のアプリのものなら、
  そのツリーの要素を押したり確認したりせず、ステップを失敗にします(同じ `#id` を持つ別のアプリを誤って操作しないため)。
- **`tap` は対象が操作可能になるまで待ってから実行します。** 画面が出た直後は、要素はツリーに
  居るのにまだ触れないことがあります(読み込み中のフォーム・検証が通るまで無効なボタン)。
  `tap` は、対象が `enabled` になるまで、最大で `waitSeconds:`(省略時は実行プロファイルの `defaultTimeout`。既定 5 秒)まで解決を
  再試行します。それでも有効にならなければ、そのまま実行します —— 無効な要素をわざとタップして
  「反応しない」ことを確認する書き方も正当に動きます。`&&enabled=false` のようにセレクタで
  状態を明示している場合や `waitSeconds: 0` の場合は待ちません。長押し・`doubleTap` も同じです。
- **要素が現れるまでの待ちは短い**: `waitSeconds:` を省くと、要素が見つかるまでの再試行は約 0.7 秒です
  (見つかった後に有効になるまでは、上のとおり最大で `defaultTimeout`(既定 5 秒)まで待ちます)。画面遷移の後に遅れて出る要素は
  `tap("#btn", waitSeconds: 5)` のように渡すか、先に `waitForDisplay("#btn")` で待ってください。
  `type` などの他の操作も同じです。
- **`tap` してから `type` する書き方**: `tap("#field")` の後に `type("文字列")` と書く形も使えます。Android で
  `#id` が入力欄の中身ではなくコンテナ側に解決するとき、タップだけではフォーカスが入力欄へ
  移らないことがありますが、その場合は `type` がコンテナ内の唯一の入力欄を指定して入れ直します。
  詳細は [type](./type_ja.md) 参照。
- **Android の画面最下端の要素**: ジェスチャーナビゲーションの端末では、画面の最下端の帯(ホーム・アプリ切替の操作を
  受け付ける帯)の中を押すと、その押下が OS に取られてアプリが背面へ回ることがあります。要素の中心がこの帯の中にあり、
  要素が帯より上にも出ているときは、`tap`(長押し・`doubleTap` も)は要素の帯より上の部分の中心を押します
  (注記 `touched the part of the element above the Android bottom gesture band` が付きます)。
  要素がすべて帯の中にあるときは、中心をそのまま押し、注記 `the element lies entirely inside the Android bottom gesture band (y >= N px) …` を付けます
  (その押下は OS のジェスチャに取られることがあります。結果を確認するか、先に要素を帯より上へ出します)。
- **iOS の in-app ブリッジ:「本物のタッチは別の物に当たる」の注記。** in-app ブリッジは要素を直接操作する
  (アクセシビリティの既定動作か、要素の窓へ直接送るタッチ)ので、本物の指では押せない要素にも届くことが
  あります(例: キーボードの上の入力バーの下に潜ったボタン)。要素の枠の中心で本物のタッチが別の view に
  当たるときは、in-app ブリッジでは押さず、XCUITest ブリッジから要素の今の枠の中心へ本物のタッチを送ります。
  結果は人がそこを押したときと同じになり、指の届かない行は押されないので、続く検証が失敗することがあります。
  中心が切り取られた範囲の外にあるとき(シートの上端より上へはみ出した行など)は何も押しません。描かれる範囲まで
  送ってから押し直し、送れなければ「切り取られている」と言って失敗します。
  一覧の行がスワイプのボタンを出したままのとき(UIKit / SwiftUI)も、in-app ブリッジでは押さずに XCUITest ブリッジから
  本物のタッチを送ります。人が押したときと同じく、行は押されずにボタンが閉じるだけです(このときの注記は `fell back to XCUITest`)。
  当たり判定で回したときは、ステップに `in-app's hit test found that a real touch at the centre of its frame lands on another view, so the tap
  was sent as a real touch through XCUITest …` の注記が付きます(機械可読は `real-touch-after-inapp-hit-miss`)。
  その本物のタッチが失敗したときは送り直しません。XCUITest ブリッジが無い構成では、in-app ブリッジが要素を押し、
  `in-app operated the element directly, but a real touch at the centre of its frame lands on another view
  (<view> at (x, y))` の注記が付きます(機械可読は `inapp-tap-outside-hit-area`)。
  判定できないとき(全部を1枚の view に描く Flutter など)は何も言いません。文字の部分しか押せない SwiftUI の
  `.plain` のボタンには、代わりに別の注記 `in-app activated the element at its activation point, which is not the
  centre of its frame that a coordinate tap presses (activation point (x, y), centre (x, y))` が付きます(機械可読は
  `inapp-activation-point-off-centre`。SwiftUI と UIKit のアプリだけ)。
  本物のタッチが画面の別の要素(例: 折りたたんだシートのグラバーが、背面の行の上に重なる)に当たるとアプリの当たり判定が
  言い切れるときは、何も触れずにステップを失敗にします。
- 座標タップは、その位置にアプリが選択可能な要素を1つも公開していないときだけ使います。

  | 用途 | 方針 |
  |---|---|
  | シナリオに残す(長く使う) | セレクタを優先します。座標は最後の手段で、レイアウトが動いた瞬間に別の物をタップします。 |
  | その場限りの調査 | セレクタを優先しますが、座標のほうが早く解決するならそれでも構いません。 |
- **SwiftUI のリンクは MCP の探索では要素に見えても、シナリオ(inapp-boost モード)では見えません。** `tap(要素, linkText:)` と書きます。
- **`linkText:` にはリンクの文字列だけを渡します。** 周りの文を含めて渡すと、その文字列の中心(リンクの外のことがある)を押すので、デバイスによってリンクに当たったり外れたりします(例: リンクが「こちら」なら `"詳細はこちら"` ではなく `"こちら"`)。
- **報告された枠が画面の左上隅の小さな四角になっている要素は押さず、ステップは失敗します。**
  アプリのフレームワークが描かれた位置を報告しておらず、そこを押すとステータスバーに当たります(iOS では前のアプリへ移ることがあります)。
  隣の要素(その行やラベル、`:right` のような相対セレクタ)を指してください。
- **`settle: false` を渡すと、そのコマンド1回だけ、操作後の「画面が落ち着くまでの待ち」を省きます。** 通常はコマンドが
  画面が落ち着くのを待ってから戻るので(ブリッジの整定の待ちと、操作後に fleetest が行う要素の一覧の比較。待つ時間には上限があります)、
  次のステップは最終的な位置を見られます。`settle: false` ではその呼び出しだけ操作後の待ちを省くので、コマンドは早く戻りますが、
  次のステップは動いている最中の画面を見ることがあります(位置がずれうる)。速さを優先したく、次のステップが最終位置に
  依存しないときに使ってください。結果を確認するための待ち(入力した文字の読み返し・向きが実際に変わるまでなど)と
  操作の前の待ちは残ります。取るコマンドは `tap`(セレクタ・`x:y:`)・`doubleTap`・`hold`・`type`・`clearInput`・
  `pressEnter`・`hideKeyboard`・`back`・`rotateTo`・`swipe*`・`flick*`・`scroll*`・`scrollTo*`・`pinchOut` / `pinchIn`・
  `gesture` です。引数の位置はコマンド固有の引数の後・`waitSeconds:` の前です。ステップの減速(Mac の CPU が高いときの操作前の待ち)もこのコマンドでは入りません。
- **inapp-boost モードの実行では、タップの行に `⚠️ activate did not fire -> synthetic touch` や `⚠️ fell back to XCUITest` の注記が付くことがあります。** 前者は部品の既定の動作が効かず合成のタッチに切り替えた、後者は in-app ブリッジで押せず XCUITest の本物のタッチで押したことを表し、どちらもステップは成功のままです。シナリオを作るときの MCP は XCUITest ブリッジで操作するので、この注記は本番の run にだけ出ます。押した結果は後続の検証で確認します。

### Link
- [index](../../index_ja.md)
