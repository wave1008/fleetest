# DSL コマンドリファレンス

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 正典 | DSL の操作・検証コマンドの引数と挙動 | コマンドの挙動を確かめる/変えるとき | 構造コマンドとセレクタ記法(→ [user-docs/reference/testclass/](user-docs/reference/testclass/testcode_structure_ja.md)・[selector/](user-docs/reference/selector/selector_expression_ja.md))・Shirates との対応(→ [shirates-parity.md](shirates-parity.md)) |

シナリオ(`TestProjects/<name>/scenarios/*.swift`)で使える**操作・検証コマンド**の説明。読者は**保守者**(fleetest 本体を変える人。利用者向けの説明は docs/user-docs/reference/commands/ にあり、挙動を変えたらそちらも併せて直す)。
**構造コマンド**(`scenario` / `scene` / `condition` / `action` / `expectation`)と**セレクタ記法**
(`#id` `ラベル` `*部分一致*` `.型[n]` `&&` `||` `(a|b)` `!` `>>` `:rightSwitch` など)は
docs/user-docs/reference/testclass/testcode_structure_ja.md と docs/user-docs/reference/selector/selector_expression_ja.md を参照。

引数の `sel` はセレクタ式(文字列)。**対象セレクタを取る全コマンドに型付きセレクタ(`Sel`)版が併設**
されている(`tap(.id("login_btn"))` 等。意味・記録・ヒールは文字列版と同一)。**例外は `scrollFrame:` 引数で、こちらは
文字列のみ**(`scrollDown(scrollFrame: "#list")`。`Sel` 版のコマンドでも同じ)。
`Sel.not(…)` の除外は属性だけで照合する = 引数に `nth`・相対(`right` 等)・`find` を使うと実行前に失敗する。否定だけの条件(`Sel.text("A").right().not(…)`)と空の型名(`.custom("")`)も、何にも一致せず `notExist` が緑になるので実行前に失敗する。

## 目次

- 共通の引数と挙動
- 操作
- スクロール
- スワイプの高速化
- フリック
- 存在・状態の検証
- テキスト・値の検証
- 画面に依らない値の検証(thisIs 系)
- 検証していないシナリオの検知
- `#x` は placeholder も引く
- セレクタの綴り誤りの検知(dry-run)
- まとめて検証(verify)
- アプリ・OS 操作
- 待機・分岐・反復
- 構造化・前後処理・割り込み
- 座標タップをいつ使うか
- システムダイアログ(iOS)

## 共通の引数と挙動

| 引数 | 意味 |
|---|---|
| `waitSeconds: 秒` | 待つ上限。**小数可**(`waitSeconds: 1.2`)。**0〜1e15 秒の有限値**(`.infinity` / `.nan` / 負 / 上限超えはデバイスに触る前にそのステップの失敗。`flick` の `intervalSeconds:` も同じ。`doUntilTrue` の `intervalSeconds:` は断らずに 0〜`waitSeconds:` へ丸める(非有限は 0)。`waitSeconds:` の上限は MCP の `waitSeconds` と同じ `ArgumentBounds.waitSecondsCeiling`)。`0` = 初回スナップショットのみ(出るか不定な要素を `ifCanSelect` で見るときの空振り短縮に)。**省略時の値はコマンドの系統で違う**(下表) |
| `visibility:` | 同じセレクタの一致のうちどれを採るかを可視性で決める(`Visibility`。DR-328)。**`.visible`(既定)** = 描かれている一致を採る(先頭の一致が描かれていなければ後ろの一致を木の順に見る。判定できない一致 = 型の足切り・説明だけのラベルは今までどおり採る。どれも描かれていなければ `exist` は失敗・`select` は空要素)/ **`.any`** = 確認を省き木の順の先頭 / **`.hidden`** = 描かれていないと確かめられた一致だけを採る(`exist` / `select` だけ。**撮り直した木と絵でも描かれていないと出た同じ一致だけ**(並びの位置・id・状態で突き合わせる)= アニメーションの途中の1枚で採らない。「描かれていない」に数えるのは①幾何の画面外(中心が外)・細い要素の赤と、②で「読める文字が無い」(notRendered)と読み、反対の事実(領域にインク = 輝度の標準偏差が `firstFrameBlankStdDevCeiling` の 1.0 を超える・OCR がその領域で文字を読んだ)が無い赤と、キーボードが中心を覆う notRendered の赤(反対の事実を見ない)だけ —— 別の文字(textMismatch。薄い字の誤読でも出る)・一部だけ読めた(mostlyHidden / covered)・行の OCR の赤・画面全体が描かれていない絵(起動画面を含む)は判定できない側(止まった画面では撮り直しも同じ判定の控えを引くので、2回の確認は判定の誤りを防がない)。起動直後の猶予の門は使わずに残す。判定できない一致しか無ければ `exist` は `cannot tell whether … is drawn` で失敗 = 誤った緑にしない。ボタン・画像・説明だけのラベルは画面外でしか描かれていないと言えない。text 系・value 系に渡すと引数の誤りで失敗・`scroll:` とは併用できない(`select` も失敗)。MCP の `ft_batch` の `select` は FM も OCR も無い実行器(`fmAndVision` に関わらず)なので幾何の赤(画面外・細い要素)の一致しか描かれていないと言えない(run と割れるが赤側 = 空要素)。`StepExecutor+VisibilitySelection.swift`)。確認が実際に走るのは実行プロファイルの `fmTextVisibilityCheck`(FM の段)か `ocrTextVisibilityCheck`(OCR の段)が有効な run(どちらも**既定 true**)。確認は2段: **①幾何(FM 不要・決定的)** — 木に居ても**収まる軸の中心が画面外**なら不可視(iOS の木は画面外の要素も frame ごと残すので、通り過ぎた要素への `exist` がこれで止まる。`scroll:` 探索の「見つかった」判定と同じ述語)。画面の中でも、申告のあるスクロール容器の上か下へ丸ごと送り出された行は、ラベルや型によらず画面の外と同じに扱う(`exist` は失敗・`.hidden` は緑。Android・Web・入れ子で外側の容器に入る要素・同じ型と幅の行が容器の中に2件未満の要素・左右の外は言わない = 画素の段に任せる。`notExist` / `waitForClose` は木に在るかだけを見るので変わらない。`ScrolledOutVisibility`)/ **②視覚照合** — 端末の OCR(Vision)が期待テキストを丸ごと読めれば通り、それ以外は FM が**描かれている文字を転写**して期待テキストと突き合わせ(FM に期待テキストは渡さない)、OCR の読み(何も読めなければ領域のインク量)の判定と合わせて**どちらかが期待テキストを読めれば緑・両方が見えないと言ったときだけ赤**(覆い・空白・別の文字はここで赤になる。割れた回は注記 `ocr-read-what-fm-missed` / `fm-read-what-ocr-missed`)。実行プロファイルの `fmTextVisibilityCheck`(FM の段)と `ocrTextVisibilityCheck`(OCR の段)は独立で、FM の段を切ると OCR の読みだけで判定する(失敗文言に `judged by OCR`)。**先頭だけが描かれている**ときは、末尾に省略記号(`…`。日本語フォントの点の列も含む)があればアプリの意図した省略として緑 + 注記 `text-ellipsized`、無ければ描かれた割合が半分より多いと緑 + 注記 `text-partially-hidden`・半分以下で赤(`most of the text is hidden`)。FM が判定を返さなかったステップ(実呼び出しの失敗・ブレーカ開・macOS 26)は、OCR の段が読んだ文字(何も読めなければ領域のインク量)で同じ規則を当て、見えていないと判定したら FM の反転と同じく見えるまで撮り直し、尽きたら赤(失敗文言は `judged by OCR alone because FM gave no verdict`)。FM に実際に訊いて答えが無かった回は結果 JSON の `notes` に **`visibility-guard-skipped`** も残る(「検証したつもりで検証していない緑」を run 横断で拾える。macOS 26 / `fmTextVisibilityCheck:false` の静的に無効な構成では出ない)。**`launchApp` / `restartApp` の直後だけ猶予がある** —— 画面がまだ launch storyboard(全画素同一の未描画フレーム)なら、この待ち時間を**もう一度だけ**払って待ち直し `first-frame-pending` を残す(スプラッシュのあるアプリで起動直後の `exist` が赤くならないため)。それでも一様色のままなら赤にして `first-frame-timeout` を添える。**iOS の文字の子を持たない行(セル。型 `clickable` / `cell`)**は行の枠で同じ検証を走らせるが、**OCR の段(FM は呼ばない)だけ**で読み、読めた文字があるのに期待テキストが無い・先頭だけのときに**赤**(注記 `row-label-not-read`・失敗文言に読めた文字と `judged by OCR`)にする。読めた文字に、期待と同じ位置の字形の取り違え(o と 0・l / I / i / | と 1・大文字の I と l。小文字同士の i と l は数えない)と大文字小文字だけ違う区間があれば赤にしない(`TranscriptMatch.containsWithConfusableGlyphs`。行は FM で確かめ直さないため)。1行も読めない行(文字を描かないアイコン・画像・色の箱のセル)は赤にしない。**行のラベルが子の文字をつないだ結合ラベル(`、` か `, ` 区切り)なら、先頭の区切り(行の題名)が読めれば赤にしない**(「Ztestリスト、0件のリマインダー」の「、0件のリマインダー」は読み上げ用で画面に描かれない。`OCROnlyVisibility.mergedLabelHead`)。`ocrTextVisibilityCheck:false` の構成では走らせない(Android の行は文字の子で確かめて赤。ボタンは対象外) |
| `settle: false` | そのコマンド1回だけ、操作後の「画面が落ち着くまでの待ち」を省く(下記「`settle:`」)。**引数の位置は、コマンド固有の引数の後・`waitSeconds:` の前**。対象は下記の一覧の操作系コマンド |
| `scroll: .down` / `maxSwipes:` | 実行前に**その方向へスクロールしながら要素を探す**(後述「スクロール」)。省略時は現在画面のみ |

**`waitSeconds:` を省略したときの値**:

| コマンド | 省略時 |
|---|---|
| `tap` / `type` / `clearInput` / `doubleTap` / ジェスチャ系(セレクタあり) | 約 0.7 秒(ロケータ解決の再試行)。**読んだ画面の要素情報が0個のまま終わったら**、さらに最長 `defaultTimeout` 読み直す(メニューを閉じる途中などに一時的に空になる。inapp-boost で XCUITest の木から解けたときは待たない) |
| `select` / `exist` / `notExist` / `countIs` / テキスト・値・状態の検証 / `existImage` | 実行プロファイルの `defaultTimeout`(既定 5 秒) |
| `findImage` / `ifCanSelect` / `repeatWhileCanSelect` | 0(今の画面を1回だけ見る) |
| `waitForDisplay` / `waitForClose` / `waitForSettle` / `appIs` | 15 秒 |
| `doUntilTrue` | 10 秒(ブロックであってコマンド1つではないので、120 秒の上限は掛からない) |

- **要素が見つからなければ失敗**(シナリオ中断)。**例外は `select` と画像の `findImage`(複数形の `findImages` は空の配列)** で、掴めなければ
  失敗させず空要素を返す(`.isEmpty` で分岐する)。**「出るか不定」を表す引数は無い** —
  出るか不定のアプリ内メッセージは `irregularHandler` を beforeEach で宣言し、
  その場限りの条件分岐は `ifCanSelect(sel) { … }` で包む
- **要素の出現待ちは暗黙**。操作は解決を再試行し、検証はタイムアウトまでポーリング再判定するので、
  `exist` の前に `wait` を置くのは冗長。待ちが足りなければ `waitSeconds:` を上げる
- **失敗セマンティクス**: コマンド NG → **シナリオ中断**(以降のステップは scene を跨いですべてスキップ。
  `afterEach` だけは失敗後でも実行される)。ブロック内の**生 Swift コードはスキップされない**
  ため、失敗後に走らせたくない処理は `procedure { }` に包む
- **1 コマンド(1 ステップ)の壁時計上限は 120 秒**。超えると NG になり、**その処理はキャンセルされる**
  (途中で止まる。放置すると諦めたはずの操作が後続ステップの最中に効いてしまうため)。
  効くのは `wait` のような長い処理で、**`procedure { }` / `doUntilTrue` には掛からない**
  (中で DSL のコマンドを実行するブロックで、1つのステップではない。`doUntilTrue` が止まるのは自分の `waitSeconds:` / `maxLoopCount:` だけ)。
  長い処理はステップを分けるか、外部プロセスに逃がして完了だけを待つ形にする
- **シナリオ全体の上限は2つ**(実行プロファイル `scenarioTimeout`(既定 600 秒。シナリオごとは `@Test(scenarioTimeout:)`)と、
  **出力の途切れ** = ステップの結果もログも 1 コマンドの上限に打ち切った後の止まり切る待ち(`RunTunables.commandCancelUnwindSeconds` 5 秒)を足した長さの 2 倍(250 秒)出ないと止まったとみなして打ち切る)。
  遅くてもステップが進んでいれば止めない。`ifCanSelect` / `repeatWhileCanSelect` の `waitSeconds:`・`httpRequest`・
  `doUntilTrue` の待ちは申告されるのでその長さの間は止めない。**`procedure { }` の中の素の Swift が 250 秒を超えて黙るなら
  `print()` を挟む**(長さが分からないので申告されない)
- スクロールの方向は**すべてコンテンツ基準**(`.down` = 下に読み進める = 指は上へ動く)。
  **例外は `swipe` だけ**(生のジェスチャなので指の動き)

### `settle:`(操作後の整定を省く)

`settle: false` を渡すと、**そのコマンド1回だけ**、操作の後に「画面が落ち着くまで」待つ処理をすべて飛ばす。省略(= `true`)は従来どおり待つ。

- **飛ばすもの**: ブリッジの整定(iOS の XCUITest は XCTest の完了通知の待ちを含む・in-app ブリッジの整定・Android ブリッジの静止待ち)、コマンド後にホストが木を比べて行う整定、次のステップへ持ち越される待ち(`type` 後のキーボード確認・Android の `hideKeyboard` の待ち)
- **残すもの**: 結果を確かめる待ち(`rotateTo` の向き到達・`home` の到達・`type` の読み返し・焦点待ち・起動の準備待ち)と、操作の**前**の待ち。複数回スワイプするコマンドの中の**アルゴリズムとしての整定**(`scrollToBottom` 等の端の計測・スクロール探索のループ)も残り、ホスト側で省くのは**コマンド最後の整定だけ**。ただしヘッダはステップの全要求に付くので、**探索・端送りの1本ごとのブリッジ側の待ち(XCUITest の XCTest の完了通知の待ちを含む)は飛ぶ** = 慣性の残ったまま次の1本を判定しうる
- **対象**: `tap`(セレクタ・`x:y:`)・`doubleTap`・`hold`・`type`・`clearInput`・`pressEnter`・`swipe` / `swipePointToPoint` / `swipeBy` / `swipeElementToElement`・`flick*`(8本)・`scrollDown/Up/Right/Left`・`scrollToBottom/Top/RightEdge/LeftEdge`・`scrollTo`・`pinchOut` / `pinchIn`・`gesture`・`rotateTo`・`back`・`hideKeyboard`。`ft_batch` も、このうちバッチが持つコマンド(`hold`・`flick*`・`gesture`・`back` は持たない)では `settle` キーを受ける
- **使いどころ**: 速さを優先したく、次のステップが最終的な位置に依存しないとき(連続入力・結果を見ない連打など)。**ステップの減速(Mac の CPU が高いときの操作前の待ち)もこのコマンドでは入らない**(消える表示を叩く操作に付ける)
- **注意**: 次のステップは**まだ動いている最中の画面**を見ることがある(位置がずれうる)。慣性のあるスクロールの直後にタップする、のような使い方は避ける
- **仕組み**: ホストが該当ステップの実行中、ブリッジへの HTTP リクエストに `X-FT-Settle: 0` ヘッダを付ける(`BridgeAPI.settleHeader`)。`FlowStep.settle` → `StepExecutor.execute` が TaskLocal `SettleOverride.skip` に載せる。iOS `bridgeProtocolVersion` 165・Android `VERSION_CODE` 89 の版で入った。設計は docs/design/

### 容器のスコープの無い序数(`[n]`)

iOS では in-app の木(inapp-boost モード)と XCUITest の木(xcuitest モード・MCP)で要素の並びが違う(in-app はナビゲーションバーを末尾に置く)ので、`.button[5]` のように**容器のスコープ(`>>`)を持たない序数**は、モードによって別の要素を指しうる(`ft_batch` で通した列がシナリオで別の行を押した実例)。iOS で `[n]` を書いたステップには注記 `ordinal-without-scope` が付く(`FlowLocator.hasUnscopedOrdinal`・Android は付かない・MCP の警告と共有)。**送った後に見つけた回、番号の1番目が探索の始めと別の要素に替わっていれば注記 `ordinal-shifted-by-scroll`**(両 OS・合否は変えない。番号は送った後の木で数える。相対セレクタと名前の無い要素では言わない)。**送る軸に沿う相対(縦の `:below` / `:above`)で、基準の一覧がまだその向きへ送れると申告しているのに相手がその一覧の外なら注記 `relative-left-the-list`**(一覧の兄弟として並ぶ貼り付く見出しを基準にした回も言う。合否は変えない。向きを申告しない木 = iOS と、`scrollFrame:` を書いた回では言わない。どちらも `SearchMatchCaveat`)。**推奨は `#id`・ラベル、または容器の中で数える `#list >> .button[n]`**(容器の子の順なので並びの差を受けない)。

**inapp-boost で操作(tap・type 等の要素へ撃つ操作)の対象が in-app の木で解けなかったら、キーボードを閉じる・指紋で直す前に、アプリの XCUITest の木を1回照会する**(DR-202。存在のアサーションの DR-199 を操作へ広げた)。前面を activate せずに確かめてから読み、そこで解けて **XCUITest が押せる(`isHittable`)と答えた要素だけ**、その木と XCUITest ブリッジで撃つ(注記 `acted-via-xcuitest-tree`)。押せない・答えられない・前面に無いなら撃たずに従来の経路へ進む。WebView の中の文字で、DOM の読みが「塗る物(暗幕・固定の帯・手前の別ウィンドウ)の下」として載せなかった物は撃たない(`coveredWebTexts`。存在の検証の照会も同じ)。手前の別ウィンドウに中心を覆われて in-app が木から落としたネイティブの要素も撃たない(`coveredByFrontWindow.elements`。XCUITest はこれにも押せると答える。判定は `FrontWindowCoverMatch` で、ウィンドウの枠だけでは断らない)。標準アプリのリマインダーの新規行の入力欄が in-app の木に出ない形。選ぶ要素は xcuitest モードと同じ(同じ木・同じ解決)なので、XCUITest の木で複数に一致するセレクタは xcuitest モードと同じく先頭を撃つ

**スコープの祖先は木の上で中身を子に持っている必要がある**。iOS の Compose Multiplatform は `testTag` だけの Row/Column を子の無い葉で出し、中身を隣へ兄弟として繰り上げる(FD-1.4)ので、その祖先のスコープは iOS だけ何にも一致しない。矩形で中身を補う案は実測で無関係な重なりを拾ったので採らない(DR-181)。代わりに「見つからない」の失敗文で事実を言う(`LocatorResolver.childlessScopeContainer` = 容器は解決できたのに木に子孫が無い。DSL の操作・検証と MCP の selector の断りが共有し、文言は呼び手ごと。操作では待ち・送りの案内の代わりに出す = 待っても出ない)。

**否定形(`notExist` / `waitForClose`)は、この形(スコープの容器が in-app の木で子を持たない)のときだけ、「無い」と結論する前にアプリの XCUITest の木を1回照会する**(DR-199。CMP の iOS の ScrollableTabRow・PullToRefreshBox は容器の直後に同じ枠の兄弟が並び、`#stab_row >> #stab_02` が居るのに in-app の木では空になった)。XCUITest の木に居れば不在を結論せず、他の「まだ在る」と同じく締め切りまで待って赤にする(注記 `absence-contradicted-by-xcuitest-tree`)。居なければ緑(注記 `xcuitest-tree-no-match`)。前面に無い・木を読めないなど答えられないときは従来どおり緑(前面を確かめられない・木を読めない回は注記 `xcuitest-tree-unread` が残る。前面に無いと答えた回は注記なし)。可視性検証は掛けない(`notExist` は「木に無い」を確かめる)。費用は前面の確認1回と XCUITest の snapshot 1回(この形の `notExist` が不在を結論する周ごと)。肯定形も同じ条件のときだけ XCUITest の木で解く: `countIs` はその周の木を XCUITest の木に替えて数え、`select` と肯定の検証(`exist`・`textIs` 等・`enabled`・`checked`)はその木の要素を掴み(撃たないので ref は使わない。`select(...).textIs` の検証は要素を引き直すので検証の側にも要る)、送りの探索は各周の「見つかったか」をその木で補う(撃つ段は従来の `appXCUITestTreeActionTarget` が押せるかを確かめて撃つ)。注記 `scope-resolved-via-xcuitest-tree`。前面に無い・木を読めないときは従来どおり in-app の木で決める

## 操作

| コマンド | 説明 |
|---|---|
| `tap(sel, holdSeconds: 0, maxGestureSeconds:containerInference:fastSwipe:linkText:settle:waitSeconds:scroll:maxSwipes:)` | タップ。**iOS の XCUITest で押すときは、アプリが落ち着くのを待ってから撃つ**(XCTest の知らせか、木が `ios.stableBeforeTouchSeconds`(既定 0.65 秒)変わらないこと。上限 3 秒で、超えたら撃って注記。`settle: false` は待たない。DR-57)。**iOS の xcuitest モード(と MCP)では、ランナーが申告する祖先に切られた後の可視域(`ElementInfo.visibleFrame` = ランナーが祖先の枠との交わりで計算する。XCTest の `visibleFrame` と同じ値。DR-351)を、容器の推測・覆いと当たり点の確かめ(`coveredTouchPlan` / MCP の `coveredRefTouch`)・薄い帯の断りを全部通した後、中心を押すしかないときだけ読み、中心がその外なら可視域を押す(`DeclaredVisibleFrame.lastResortTapRect`。DSL の tap は描かれた覆いの OCR の確かめ(DR-233/234)の後・ref の代わり。holdSeconds: なしの tap・holdStart・MCP の ft_tap。holdSeconds: 付きの tap・doubleTap・type/clearInput の焦点のタップ・ドラッグの始点は未配線)。8pt 未満・丸ごと切られた申告は使わない(XCTest の可視域は祖先の枠で切った形 = 切らない親からはみ出したバッジも薄く見える。塗り順でもない = 兄弟の帯の裏は中心を押す)**。**`holdSeconds:` を付けた tap が探索で見つからず XCUITest の木の救済(DR-254)で押されるときは、救済も同じ長さの長押しで押します**(普通のタップに落とさない。注記 `sent via XCUITest (hold Ns)`)。**XCTest の押す点に差し替えた結果、点が画面の外に出るときはどの経路でも押さずに断ります**(一覧の上の縁で切れた要素の点が y=-4 になると、ステータスバーのタップになる)。**iOS で塗り順が本物の木(RN・UIKit)のとき、対象の中心を全画面の層(閉じ始めたメニューの背景ボタン等)が覆って撃つ前に断る形なら、層が消えるのを最長 1.5 秒待ってから撃ちます**(消えれば撃つ・注記「waited N ms for the full-screen layer … to go away (it was closing)」。残れば従来の断り。名前は見ず、断る覆いが画面を収めることだけで決める。塗り順の無い木は待たない)。**Android は `waitSeconds:` を明示した回だけ、覆いで断る代わりにその秒数まで読み直し、覆いが外れたら撃ちます**(閉じかけの暗幕)。**`linkText:` を渡すと、解決した要素の中でその文字列が描かれている位置を押す**(文中リンク。CMP・Android View の `ClickableSpan`・SwiftUI の `AttributedString` リンクは木にノードが出ない)。位置は ①木(要素の子孫で label/value が一致するもの。Flutter・RN・UITextView のリンク)②**iOS の inapp-boost は、OCR の有無に関わらず OCR より先にアプリの XCUITest の木から引く**(DR-253。in-app の木に子の文字が無くても XCUITest の木はリンクを子として持つ = SwiftUI の文中のリンク。同じ要素を引けて子に文字があればその点を XCUITest で押す。注記 `link text "…" located by the app's XCUITest tree at (x, y)` と `sent via XCUITest`)。**折り返したリンクは子の枠が2行以上の外接矩形で、中心が行間や別の語に落ちる**ので、子の枠の高さが 24pt を超えるとき(①で決まった点も含む・iOS だけ)は XCTest の押す点(`/hittable` の `hitPoint`)を聞き、枠の中で中心から外れていればその点を XCUITest で押す(注記 `the point XCTest presses …`)。**Android は押す点の照会が無い**ので、子の枠が折り返しうる高さで、段落のほかの文字の片を引いた残りが決まればそこを押す(`LinkTextLocator.androidWrappedPoint`。決まらなければ中心。MCP も同じ)。**XCUITest の木で同じ子を引け、押せると答えた点が中心と同じなら、子の枠から同じ段落の前後の文字の片の枠を引いた残りのうち、枠の上端に接する最も右の片(1行目 = 最後の前の片の後ろから折り返しまで)の左端から1行の高さぶんの中心を押す**(重なりが 8pt より薄い片は引かない。地の文が木に出ている証拠(直前の片がリンクでない文字の片・リンクが行の始まりなら段落にリンクでない文字の片がある)と、片の左が行の始まりから隙間なく埋まることを求める = リンクだけを子に出す木では使わない。前の片が折り返して1行目を丸ごと覆う形・押せないと答えた回・xcuitest モード・XCUITest の木を読めない回は中心)(`LinkTextLocator.uncoveredPoint`。Flutter の iOS は外接矩形の中心を返し、中心が前の片の枠の中に落ちて in-app がそちらを activate していた。注記 `the part of its frame that no other text of the paragraph covers …`)。掛かる片が無い・残りが 8pt より薄ければ枠の中心(注記 `the centre of its frame`)③OCR(`RegionText.locateLink`。要素の画素を `RecognizeTextRequest` で読み、候補の文字列内の `linkText` の範囲を `boundingBox(for:)` で矩形にして中心を押す。拡大段は `upscaleLadder`。**語が折り返しで OCR の2行に割れていれば(accessibility の大きな文字)、行間が上の行の高さ以下で縦に連なる隣の行を繋いだ文字列で探し、割れ目を跨ぐ一致の長い方の片(同じ長さなら1行目側)を押す**・`LinkTextLocator.crossLineMatch`。3行以上に跨る語は見つからない扱い)の順で、**見つからなければ失敗**(OCR が読めた行を添える。要素の中心へ落とさない)。**③の OCR は macOS 27+ のみ**(macOS 26 では①②で決まらないとき、撮る前に `reading the element's pixels is unavailable (fleetest matches or locates text with on-device OCR (Vision text recognition) only on macOS 27+)` を添えて失敗する)。押すのは座標タップの既存経路で、決め方は注記 `link text "…" located by tree|ocr`(②は上の注記)。`ft_batch` の `tap` も `linkText:` を受ける(セレクタ形だけ。座標形と併記は拒否)。`holdSeconds` を 0 より大きくすると長押し(既定 0 = 通常タップ)。**秒数の上限は既定 10 秒・`maxGestureSeconds:` でこの1コマンドだけ最大 60 秒まで上書きできる**(DR-48。方針の判定はホスト側 = StepExecutor / MCP・ライブ操作の入口。ランナーと Android の注入層は 60 秒を絶対上限として最後に断る — 桁外れの秒数を素通しすると、シミュレータの testmanagerd が合成列を作り続けて肥大化するため)。**対象がまだ無効なら操作可能になるまで待ってから撃つ**(下記)。**同じセレクタに複数一致し、先頭が手前の要素に覆われていれば覆われていない一致を撃つ(注記付き。判定は `OcclusionGeometry.uncoveredAlternative`)・全部の一致が覆われていれば撃たずに失敗(`coveringWhenEveryMatchIsCovered`。一致が1件なら下記「縁の帯に潜った対象」の扱い = 覆われていない見えている部分を押す・薄ければ撃たない)**。**起動したアプリのプロセスが居ないのに木の持ち主が別のアプリなら撃たずに失敗(`AppProcessGone`。検証・`scrollTo`・MCP の `ft_batch` / `ft_scroll_to` も同じ)**。**Android で止めていないのにアプリのプロセスが居ない(クラッシュ・外からの停止)とき、同じ断りが次にも掛かる**: ①落ちた検証(`exist` / `waitForDisplay` の「見つからない」。`appIs` は actual の後ろに「プロセスが居ない」を添える)も「element not found」と言わず、読んだ木が別のアプリならプロセスが居ない事実で失敗にする(待ちの上限は払う)②条件の判定(`ifCanSelect` / `repeatWhileCanSelect`)はランチャーの木で分岐を決めず失敗にする(「セレクタが古い」の提案にも数えない)③対象を持たない操作(`back()`・`scrollDown()` 等の送り・セレクタ無しの `type` / `clearInput`)は送らずに断る(`failureKind` なし。`appGoneOperationRefusal`)。**下端のタブバー等に潜っているだけなら、撃つ前に容器を送って外す**(下記「縁の帯に潜った対象」)。**スクロール容器の下端で見切れた押す対象(縁に付き、同じ型・幅の兄弟の行より背が低いか、中の文字が縁で潰れている)は、撃つ前に全体が見えるまで容器を送る**(iOS・Android とも。`doubleTap`・長押し・`type`・`clearInput`・要素から始めるドラッグも同じ。iOS は枠の中心が描かれていない所に落ち、Android は木が枠を見えている所に切っても容器の枠が送られない内側の余白を含み、見えている部分の中心がそこに落ちた = DR-231 の追補・`bottomEdgeClipLift`。足跡は `keyboard-cover-lift` の `bottom-edge-clip`)。`containerInference:` は下記「容器の推測に依存する補正」参照。**Android のジェスチャーナビで要素の中心が画面下端のジェスチャ帯の中なら、要素の帯より上に出ている部分の中心を押す**(帯の中の押下はホーム・アプリ切替に取られる。長押し・`doubleTap` も同じ。注記 `touched the part of the element above the Android bottom gesture band`。要素全体が帯の中なら中心を押し、警告の注記 `the element lies entirely inside the Android bottom gesture band (y >= N px) …` を付ける(断らない。`BottomGestureBandTap.Placement.entirelyInBand`。MCP の ft_tap / ft_long_press / ft_double_tap も同じ判定で同じ事実を言う))。**塗り順の分からない木の対象の中心に別の要素が重なり、対象の枠に重なる要素の文字が描かれていれば(撃つ前の OCR)、iOS は(どちらのモードでも)撃たずに失敗にする**(XCUITest の座標 = DR-234、in-app の activate・合成タッチ = DR-240。判定は `drawnCoverRefusal`。**ただし対象の枠を画面・容器で切り、読めた覆いの枠と、対象の系譜(自分・祖先・子孫)の外で対象に掛かる全ての要素(ラベルの無い台・暗幕も)の枠を引いた残りに、幅・高さとも 8pt 以上の片があれば、最大の片の中心を座標で押す**(`TapTargetGeometry.drawnCoverClearPart`・注記 `touched the part of the target outside <要素>`・記録 `cover-drawn-check` の `clear-part-tapped`。DR-333)。**読んだ行に、枠に重なるどの要素の文字とも合わない行(読み違い)が混じる回は手前を決めず撃つ** = 記録 `cover-drawn-check` の `unexplained-line`。OCR の段が有効で対象が自分の文字を持つときだけ。Android は撃って注記 `tap-target-drawn-over` = DR-233)。**XCUITest の木(xcuitest モード・MCP・inapp-boost で XCUITest の木に撃つ回)で、対象の一覧の枠が画面の外へはみ出すときだけ、撃つ前に XCTest へ押せるか・押す点を聞く**(`TapTargetGeometry.screenOverrunningContainer`。点はランナーの `/hittable` の `hitPoint` = 非公開の `hitPointCoordinate`)。点が中心から外れていればその点を押す(注記 `touched the part of the target that XCUITest reports as touchable`)・押せないと答えたら撃たずに失敗(DR-252。inapp-boost で別の層の覆いの候補がある形だけは後段の当たり判定に任せる)・入力欄は中心で操作するので、点が中心から外れた欄への `type` / `clearInput` は失敗(中心がキーボードの下の欄は聞かず、キーボードの段に任せる)。キーボードで縮んだメニューの台の外の項目がこれに当たる(XCUITest の木は台を出さない)ので `scroll:` を書く |
| `hold(sel, holdSeconds: 3, maxGestureSeconds:settle:waitSeconds:scroll:maxSwipes:) { }` | **押している間だけ**出る部品(ツールチップ等)の確認用。`tap(holdSeconds:)` は1ステップの中で押して離すので、離した後にしか検証が走らずこの種の部品を確認できない。**指を離すのはブリッジ**(`holdSeconds` 秒後に自分の時計で。応答はそれを待たない)なので、ブロックの中身は指が下がっている間に走る。ブロックが `holdSeconds` より長く掛かったら、それ以降は指が上がった状態でブロックの残りが進む(失敗にはしない・注記 `hold-ended-before-block`)。**入れ子にはできない**(前の hold が離れる前に次の hold を送ると失敗する)。**指を置く前に OCR の暖機を済ませる**(ブロックの最初の可視性検証が暖機を待つと、その間に指が離れる)。対象が解決できなければブロックは実行しない。**iOS の in-app ブリッジはこの押下を持たない**ので、inapp-boost モードではこの1操作だけ XCUITest ブリッジで行う(`tap` の長押しと同じフォールバック) |
| `select(sel, visibility:waitSeconds:scroll:maxSwipes:)` | 要素を**掴むだけ**(デバイス操作なし)。`exist` と違い**検証ではない**ので、レポートに検証ステップとして残らない。値の読み出し(`.text`/`.value`/`.id`)や検証コマンドへのチェーンの起点に使う。**掴めなければ失敗させず空要素を返す** — 「見つからない」も「見つかったが見えない(覆われ・見切れ)」も同じ形で返るので、呼び出し側は `.isEmpty` で分岐する(`exist` はどちらも失敗へ反転するので意味が違う)。**「見えない」と判定した回だけ、木と絵を1回撮り直してから決める**(遷移の途中の1枚で空を返していた。締切までは撮り直さない = 本当に見えない要素の select を待たせない)。**撮り直しても同じ状態の先頭の一致が描かれていなければ、同じセレクタの後ろの一致で描かれているものを掴む**(状態が変わった・先頭を引けない回は置き換えない = 先へ進んだ画面の別の行を掴まない。注記 `visible-other-match-selected`。`exist` と同じ `visibleOtherMatch`)。**iOS はアプリの木に無いとき、空と答える直前に SpringBoard の木も1回見る**(`selectedFromSystemUI`。id もラベルも完全一致で書いていない節(型だけ・`*…*` 等)はアラート・シートの中だけ。シナリオが止めたアプリの後と `visibility: .hidden` では見ない。`countIs(…, 0)` も通す前に同じ照会)。**在ることを保証したいなら `exist`**。`visibility: .any` で可視性照合自体を外し、`.hidden` で描かれていない一致を掴む(§共通の引数 `visibility:`)。**Android と iOS の inapp-boost モードでアプリが前面に無い間(`home()` の後等)の `select` は、掴みに行く前の門で失敗する**(`The app under test is not in the foreground, so this step did not read or touch it — a person could not either. Bring the app back first (…)`。`select` は「無い」で通る側なので、ランチャーの木の上で空要素を返して `.isEmpty` が緑になるのを防ぐ。`StepExecutor.backgroundedAppRefusal`。iOS の inapp-boost モードも前面に無い間は断り、こちらは読み・操作の全部が対象)。`terminateApp()` で止めた後は、この門ではなく別の扱い(`stoppedAppRefusal`)の対象外 |
| `lastElement` | **直前に掴んだ要素**(引数なし)。要素を1つに定めて解決したコマンド(`select` / `exist` / `tap` / `type` / `waitForDisplay` / テキスト・値の検証など)が通るたびに差し替わる。差し替えないのは**要素を1つに定めない** `notExist` / `countIs` / `findImages` / `waitForSettle` と、**セレクタを取らない** `swipe` / `launchApp` 等。**値は掴んだ時点の凍結値**で、掴んだ後にスクロールやタップを挟むと古い値を読む(下記「掴んだ要素の値を読む」)。**scene を跨ぐと空**・**掴めなかったコマンドは空で上書き**・**一度も掴んでいなければ空+警告**。**セレクタで1要素を掴む操作(`tap` / `type(sel, …)` / `clearInput(sel)` / `doubleTap(sel)` / `swipeBy(sel, …)` / `pinchOut(sel)` / `pinchIn(sel)` / `gesture(sel)` / `swipeElementToElement` / `scrollTo`)は掴んだ要素を返す**ので、`tap("#btn_ok").textIs("OK")` と直接チェーンできる(`exist` / `select` と同じ。暗黙の `lastElement` に頼らず対象がソースに見える) |
| `currentVariant` | **このシナリオが走っている実行プロファイルのバリアント名**(`String?`。バリアントの無い run では `nil`)。子の `--variant <name>` が運ぶ。run メモ(`writeRunMemo` 等)は全バリアント・全マシンで共有されるので、バリアントごとに値を分けたいシナリオはキーにバリアント名を含める(`"cart-\(currentVariant ?? "base")"`)。`beforeAll` / `afterAll` / `setUpDevice` はバリアントをまたいで1回(DR-224) |
| `type("文字列", replace: true, fastReplace: true, settle:)` | **フォーカス中の要素**へ入力(直前に `tap(入力欄)` でフォーカスしてから使う)。直前の `type` が入れた文字を消して置き換えた回(時刻ピッカーで焦点が「分」へ進まない形)は、注記 `typed-over-previous-type` を付ける(`TypedTextMemory`。合否は変えない。焦点の欄が木から分からない iOS の Compose は、in-app ブリッジが消去の応答で申告する欄 `clearedField` を使う)。改行の扱いは下記。**iOS の inapp-boost モードの Web ページでどの欄にも焦点が無ければ、打たずに失敗する**。**引数はテキストであってセレクタではない** — `type("#email")` のようにセレクタらしい1語(`#` の後に英数字・`_`・`-`・`*` だけが続き空白を含まない語、または `\|\|` や `>>` を含む文字列。`type("#タグ")` は通る)を渡すと実行前に失敗する(黙って `#email` と打ち込んで後段の検証で落ちると原因から遠いため)。その文字列を本当に入力したいなら2引数形 `type("#field", "#email")` を使う。**既定は置き換え**(DR-360): 撃つ前に `clearInput` 相当のクリアをしてから入力する(セレクタ解決が1回で済む)。**既存の値の後ろへ足すときは `replace: false`**(消してから読み返す分だけ遅い。ただし空の欄では省く = 下記 `fastReplace`。焦点を木に出さない構成ではこの形に注記 `clear-input-unverified` が毎回付く。複数行の欄へ `type("1行目\n")` → `type("2行目")` と続けるなら後ろの手に `replace: false` が要る)。**入った値を読み返して直す**(`type(sel, …)` と同じ規則。iOS の XCUITest はランナーが焦点の欄を直前の木と突き合わせて読み返す = 改行の有無に関わらない。突き合わせが曖昧・非入力欄・secure 欄は一発撃ち。打鍵は遅れて届くだけでなく失われる = RN の検索欄で 240 回中 23 回欠けた実測)。**iOS の XCUITest が打つ回で、本文がそろい前後に空白が増えただけなら、空白だけの値を読める欄(UIKit 系・Flutter・WebView)ではアプリが足した空白として受け入れる**(Compose と独自に描画した欄は前からの空白と見分けられず打ち直す)。**入力中に焦点が別の欄へ移っていれば打ち直さずに注記し、直後の `pressEnter`・改行を含む追記の `type`・`hideKeyboard` の Enter は送らずに失敗する**(`TypeReadback.holdsLeftover`。末尾に改行のある入力も Return を押さずに失敗)。**ソフトキーボードが出るまで最大 1.5 秒(`KeyboardWait.appearSeconds`)待ってから次の操作を解決する**(`type` はキーボードの表示を待たずに返るため。待つのは Android と、iOS でキーボードの枠が画面の外で申告されている間・申告が無く「打った後に出なかった」と未観測の間 = `KeyboardWait.shouldAwaitAppearance`。改行で終わる入力は待たない。出なければ注記 `keyboard-not-shown-after-type`。**Android だけ**、入力欄を叩く tap の後にも同じ待ちを払い、出なかったときは `keyboard-not-shown-after-tap`)。**Android のセレクタなしの `type("…")` の後に木が入力の焦点を申告する要素を持たないと、注記 `type-focus-not-reported`**(横向きの全画面キーボード・WebView の中の欄などは入っていても焦点が木に出ない = 打った先を確かめられなかった事実だけ。合否は変えない。MCP の `ft_type` と同じ判定 `TypeFocusConfirmation`。改行入りは IME アクションで焦点が移るので見ない)。**iOS で、欄の中心が別の押せる要素に覆われているとき、焦点合わせのタップが覆いを押すので撃たずに断る**(判定は `tap` と同じ `coveredTouchPlan`。見えている部分を押す計画(`.part`)は `tap` の仕様で `type` は中心を撃つので断らない・焦点が欄にありキーボードが出ていれば聞かない)。**直前の `type` の後に `openURL` / `home` / `appSwitcher` / `tapAppIcon` / `terminateApp` / `removeApp` で画面を離れたら、キーボードの出現待ちの印を捨てる**(残すと次のロケータ操作が上限まで待って事実と違う `keyboard-not-shown-after-type` を立てた) **数字・電話のキーボードの欄に、そのキーボードに無い文字を入れたら注記**(ブリッジの応答の note。合否は変えない。iOS の inapp-boost モードは数字パッド / ASCII 対応の数字パッドに 0-9 以外(UIKit・SwiftUI・RN・CMP)、Android は inputType が number / phone の欄に文字(View・RN)。キーボードの種類が読めない構成は注記なし = iOS の Flutter・xcuitest モード・Android の Compose(CMP)と Flutter(inputType を申告しない)。改行を含む type と in-app の 409 で XCUITest へ回った回も付かない)。**Android で読み返しが書いた文字列の先頭部分でない食い違い(英字を捨てた・整形した)は「the field read back "…" after writing "…"」を足す**(`InputInjector.reformatNote`。整形も同じ注記。合否は変えない・DR-316)。**Android の `replace: false` は、欄で選ばれている文字があると末尾へ足さずに置き換え、注記 `"…" was selected in the field, so the text replaced it …` を付ける**(`InputInjector.replacedSelectionNote`)。**Android の Flutter の欄は、打った後に OCR で欄を読み、打った文字が1文字も描かれていなければ失敗**(`TypedEchoOCRCheck.nothingDrawn`・DR-315。木が書いた値を持ち続けるため。replace の有無・欄の名前を問わない。一部でも描かれる回は黙る。文字と数字(空白可)だけの2文字以上だけ。**画面から言えない回(OCR がオフ/非対応・OCR が欄から1行も読めない・欄がキーボードの下)は、欄が打った文字列だけのとき(空の欄へ打った・置き換えた)に限り、アプリの VM サービスに欄の中身を聞き、空と答えて欄の外にも新しい文字が現れていなければ失敗**(`FlutterUntakenText`。debug / profile のビルドだけが答える。MCP の `ft_type` は OCR を使わずこの問いだけ)。OCR がオフ/非対応で答えも得られなければ注記 `typed-text-drawn-not-checked`。数字系の名前の欄の置き換えだけは従来どおり描かれていない注記 `typed-text-not-drawn` も立つ) **置き換えの消去は、打つ前に読んだ木で欄が空と分かれば省く**(`fastReplace`。DR-361。既定有効): 入力欄の型で、ブリッジが「文字が空」と申告した(`ElementInfo.inputEmpty`)ときだけ(申告するのは iOS の in-app の UITextField / UITextView と、Android の View・Compose の編集欄。XCUITest モード・Flutter・WebView・iOS の Compose は申告しない = 常に消す。**例外は XCUITest ブリッジが打つ回**(DR-375・`ReplaceClearSkip.joinsClear`): 焦点がすでにその欄にあって空と読めれば先に消さずに打ち、読み返しで空の読みに隠れた前の中身(空白・placeholder と同じ文字列)が見えたときだけ消して1回打ち直す(欄を名指しする手はキーボードが出ていることも要る。伏せ字・途中の改行・空白だけ・256 文字超は対象外)。value が nil / 空文字だけでは空と読まない・改行を含む text は省かない・伏せ字欄・容器・セレクタ無しで焦点の欄を木から特定できない形は消す)。省いた回は打った後に1回読み返し、打った文字列のほかの中身があれば消して打ち直す(注記 `replace-clear-skip-retyped`。打ち直した後も中身が残れば整形とみなして通し注記 `replace-clear-skip-extra-kept`。読み返せなければ通して注記 `replace-clear-skip-unverified`)。**1手だけ常に消すなら `fastReplace: false`・実行プロファイルの `fastReplace: false`(拡張では「空の欄への入力を高速化する」)で全手が常に消す**(プロファイルが優先)。MCP の `ft_type` / `ft_batch` の type も同じ判定(`ft_type` は ref で指した欄だけ。ref 無しは消す)。 |
| `type(sel, "文字列", replace:fastReplace:settle:waitSeconds:scroll:maxSwipes:)` | 要素を指定して入力。日本語もそのまま入る(IME 切替なし)。改行の扱いは下記。**既定は置き換え**(DR-360): 撃つ前にクリアしてから入力する(下記 `clearInput` 参照)。既存の値の後ろへ足すときは `replace: false`。**Android のパスワード欄は中身があると追記できず、打つ前に失敗する**(読みが伏せ字で、書き戻すと伏せ字が本文になる。`replace: false` を外すか、値全体を1回の `type` で渡す)。クリアの後は画面を読み直して同じ入力欄を見つけ直してから打ち、**見つけ直せなければ打たずに失敗する**(失敗文 `could not be found on the screen afterwards`。別の欄へ打たないため)。**例外: 欄がキーボードに押し出されて木から消え(横向きの Compose の iOS)、キーボードを閉じることもできず、キーボードが出たまま焦点を申告する欄がほかに無いときは、入力を自分で読み返すドライバ(Android と、iOS の XCUITest ブリッジ = xcuitest モード・MCP)に限り、欄を指定せず焦点のある欄へ打ち、読み返していないと注記する**(`ClearedFieldRelocation.keepsFocusOffTree`)。**消去や入力の後に、指定していない別の入力欄の中身が空になっていたら、合否を変えずに注記 `other-field-emptied` を付ける**(アプリが自分で消す画面もあるので赤にしない。同じ欄だと1つに決まるものだけを数える。`OtherFieldLoss`)。**`replace: false` で、前の中身が消えて打った文字だけになった回は失敗する**(焦点のタップが語を選んで置き換える形。欄が placeholder を別に申告するときだけ・前の値も打った文字も1文字の形は除く = `AppendOverwrite`。打ち直さない)。**置き換えの消去が値を残し(XCUITest ブリッジも空にできないと返し)、値が消去の前後で1文字も変わらないときは、1回だけ打って欄が打った文字だけになれば通す**(空でも案内文を value に返す欄 = iOS の Compose の SearchBar。ならなければ失敗 = 打った文字が前の中身に足されていることがある。`clearInput` には当てない = `UnemptiedFieldAppend`)。**入った値を読み返して直す**: 末尾の欠落は追送・二重入力は削除・**中央の1文字が落ちた形(`hello123`→`hllo123`)は消してから全文を打ち直す**(注記 `type-retyped` / XCUITest ランナーは `driverFallback` に "retyped the whole text …")。**iOS の XCUITest が打つ回で、本文がそろい前後に空白が増えただけなら、空白だけの値を読める欄(UIKit 系・Flutter・WebView)ではアプリが足した空白として受け入れる**(Compose と独自に描画した欄は前からの空白と見分けられず打ち直す)。**入力中に焦点が別の欄へ移っていれば打ち直さずに注記し、直後の `pressEnter`・改行を含む追記の `type`・`hideKeyboard` の Enter は送らずに失敗する**(`TypeReadback.holdsLeftover`。末尾に改行のある入力も Return を押さずに失敗)。**撃つ前から欄にあった値の範囲の欠落は打ち直さない**(語を選択して打つと選択範囲が置き換わり、途中の読みが欠落に見える。`TypeReadback.plan` の `protectedPrefixCount`)。**打ち直しは1回まで** —— 打ち直しても同じ形で欠けるなら(英字を捨てる数字欄など)アプリ側の加工なので検証を諦めて受理する(末尾の欠けも、追送しても残らず打った文字の一部が欄にあれば同じ。in-app の読み返し。注記 `type-retype-abandoned`。値は `valueIs` で別途確かめる)。**欄に先頭だけがあり、残りが続く入力欄へ順に入っていれば**(1文字ごとに次の欄へ進む確認コード)、追送せずに受理する(注記 `type-carried-to-next-fields`。途中までなら追送せず失敗。`TypeReadback.carriedIntoFollowingFields`)。**打ち直しの前の全消去は DSL の clearInput と同じく、消えたかを読み直して確かめ、in-app が消さなければ XCUITest で1回消す。消し切れなければ打ち直さず失敗**(二重入力を防ぐ。trace `type-retype-clear`)。**値が1文字も動かないときは先に画面を OCR で見る** —— 打った文字が欄に描かれていれば値が入力を映さない欄(M3 SearchBar の iOS)として撃ち直さずに受理(注記 `type-readback-unchanged`)、描かれていなければ追送。**この OCR は macOS 27+ のみ**(macOS 26 では画面を見ず「分からない」として扱い、追送しない)。**追送は1回まで**で、追送しても値が動かなければ失敗(重ねると入力が重複しうる)。**XCUITest ランナーは、読み返した値が XCTest の木の上限(UTF-16 の 512 単位 = `TypeReadback.xctestValueUTF16Limit`)ちょうどで目標の先頭と一致し、目標がそれより長いときは追送せず受理する**(注記 "the accessibility tree cuts a field's value at 512 UTF-16 units …"。in-app の木は切らない。切れた値を末尾の欠けと読むと残りが二重に入った = OI-205 ②)。**Android で書いた文字列の末尾が欄に残らなかったら(読み返しが書いた文字列の先頭部分で短い = 上限で切られた等)、合否は変えずにステップの説明へ「the field did not keep the last N character(s) written」を足す**(注入器の応答の note = `InputInjector.truncationNote`。整形 = 区切り・大文字化は先頭部分にならないので黙る)。**空の文字列(`replace: false`)は打つ前に失敗する(既定の置き換えなら欄を空にする形で通る)。dry-run では失敗にせず注記 `dry-run-empty-text` を付けて通す**(DR-211。dry-run では画面から読んだ値と run メモが空になる。文字の検証の期待値が dry-run で空なら注記 `dry-run-empty-expected`) **数字・電話のキーボードの欄に、そのキーボードに無い文字を入れたら注記**(ブリッジの応答の note。合否は変えない。iOS の inapp-boost モードは数字パッド / ASCII 対応の数字パッドに 0-9 以外(UIKit・SwiftUI・RN・CMP)、Android は inputType が number / phone の欄に文字(View・RN)。キーボードの種類が読めない構成は注記なし = iOS の Flutter・xcuitest モード・Android の Compose(CMP)と Flutter(inputType を申告しない)。改行を含む type と in-app の 409 で XCUITest へ回った回も付かない) **置き換えの消去は、打つ前に読んだ木で欄が空と分かれば省く**(`fastReplace`。DR-361。既定有効): 入力欄の型で、ブリッジが「文字が空」と申告した(`ElementInfo.inputEmpty`)ときだけ(申告するのは iOS の in-app の UITextField / UITextView と、Android の View・Compose の編集欄。XCUITest モード・Flutter・WebView・iOS の Compose は申告しない = 常に消す。**例外は XCUITest ブリッジが打つ回**(DR-375・`ReplaceClearSkip.joinsClear`): 焦点がすでにその欄にあって空と読めれば先に消さずに打ち、読み返しで空の読みに隠れた前の中身(空白・placeholder と同じ文字列)が見えたときだけ消して1回打ち直す(欄を名指しする手はキーボードが出ていることも要る。伏せ字・途中の改行・空白だけ・256 文字超は対象外)。value が nil / 空文字だけでは空と読まない・改行を含む text は省かない・伏せ字欄・容器・セレクタ無しで焦点の欄を木から特定できない形は消す)。省いた回は打った後に1回読み返し、打った文字列のほかの中身があれば消して打ち直す(注記 `replace-clear-skip-retyped`。打ち直した後も中身が残れば整形とみなして通し注記 `replace-clear-skip-extra-kept`。読み返せなければ通して注記 `replace-clear-skip-unverified`)。**1手だけ常に消すなら `fastReplace: false`・実行プロファイルの `fastReplace: false`(拡張では「空の欄への入力を高速化する」)で全手が常に消す**(プロファイルが優先)。MCP の `ft_type` / `ft_batch` の type も同じ判定(`ft_type` は ref で指した欄だけ。ref 無しは消す)。 |
| `pressEnter(settle:)` | フォーカス中の入力へ Enter/IME アクション(検索・実行・改行)を発火。Android の View の検索・移動・送信の欄へはアクション ID 0 で届く(ID だけを見るリスナーは動かない = 注記で言う)。**直前の `type` が前の中身を消し切れていないときは、送らずに失敗する**(iOS の XCUITest が打った回。欄を tap し直せば送る)。**撃つ前に、焦点の欄かキーボードが木に出るまで最大 `FocusWait.waitSeconds`(1.5 秒)待つ**(出なければ撃ってみて(焦点の欄が無ければ失敗)、撃てたら注記 `no field ever took focus within 1.5s before pressEnter` で「キーは焦点が残っていた別の欄へ行ったかもしれない」と言う。`type` の焦点待ちと同じ判定)。**Android(API 30 以上の IME アクション経路)は、焦点の入力欄が無い・焦点の欄の入力の接続が閉じている(Flutter は Enter の後に閉じる)とき、ブリッジが 409 `no-input-focus` で断り、Enter を送らずに失敗する**(キーイベントへ落とさない。文言は「欄を先に tap せよ」。入力済みかもしれないので、打ち直さず `ft_snapshot` で読む旨を添える)。**木に焦点の欄が無くても、前面のアプリの欄の入力の接続が生きていれば(横向きの Flutter のダイアログはキーボードに押し潰された欄を木から落とす)、キーイベントの Enter を送る**(Android ブリッジ v159。欄を読み返せないので、欄のアクション(確定・次へ)を起こした旨を注記で言う)。**iOS の in-app ブリッジは、焦点の欄が UIKit の UITextField / UITextView(または keyboardType に答える Compose の受け口)で Return の無いキーボード(数字・電話・小数のパッド)なら、撃たずに 422 `invalid-argument` で断る**(人も押せない Enter を合成しない。Compose の受け口も keyboardType に答えれば同じく断る = ブリッジ版 334・E2EX-CMP の数字欄で実測。Flutter の受け口も keyboardType に答えるので同じく断る(E2EX-Flutter の数字欄で 4 = numberPad を答える)。ブリッジ版 330。`/type` の末尾改行も本文だけ入れて Enter は撃たず 422)。**焦点の Flutter の欄のリターンキーが既定(↵ = 複数行の欄の `newline`)なら、in-app から発火できる動作が無いので撃たずに理由 `return-key-inserts-line` の 409 で断り、ホストは XCUITest の Enter へ回す**(改行が入る = 人の Enter と同じ。`hideKeyboard` だけは回さない。XCUITest ブリッジの無い構成では「欄を叩け」でなく、焦点の欄のリターンキーが既定だと言う専用の文言で失敗する。ブリッジ版 336)。**`hideKeyboard()` の後も Android は欄の焦点と入力の接続が残るので、Enter はその欄へ届き確定アクションを起こす**(外付けのキーボードの Enter と同じ = 注記は付けない。iOS はキーボードの焦点が無いと断る)。**ただし Enter が改行になる欄(IME の EditorInfo が複数行でアクション無し・読めないときも)には送らず 409 `multi-line-not-in-tree` で止める**(木から落ちた View の複数行の欄へのキーイベントは改行を入れず焦点を別の部品へ移した。v161。文言は「hideKeyboard で閉じ、欄を指定して改行を途中に含む全文を type せよ」) |
| `hideKeyboard(settle:)` | ソフトキーボードを閉じる。出ていないときは何もせず成功する(冪等)。**Android** は出ているときだけ戻るキーを撃つ。**iOS** は、React Native・Flutter のアプリと WebView のある画面で **inapp-boost モードのときだけ**、先に in-app ブリッジの `/hidekeyboard` で焦点の入力欄(RN の `RCTUITextField` / `RCTUITextView`・Flutter の受け口 `FlutterTextInputView`・WebView の中の欄)を resign して閉じる(Enter を送らない = 検索・送信は走らない。ブリッジ版 276・Flutter は 360・WebView は 418・閉じたら注記「resigning the focused React Native text input」/「… Flutter text input」。断られた・閉じなければ次の手順へ。xcuitest モードでは XCUITest ブリッジの `/hidekeyboard` が常に 501 なので RN・Flutter・WebView でもこの手順は効かず、次の手順から始まる)。次に木を読み、キーボードの上の領域を下から上・左から右へ走査して**何もない点**(どの要素にも載らない点、または画面幅の操作できない容器だけに載る点。文字・画像の葉や操作可能・入力の型の要素の上、`overlayWindowFrames` の上には置かない)を探してタップする。**ボタン・リンク・スイッチ類の枠の周り 16pt(`KeyboardDismissPoint.controlHitSlop`。当たり判定は枠の外へはみ出す = 戻るボタンの枠の 1pt 右・12pt 下で戻るが押された。横向きの iPhone は 33pt・iPad は 28pt)の外の点を先に選ぶ。外に点が無ければ OS の入力補助バーの Done を先に探し、それも無ければ余白の中の点(16pt の外を先に)を試す**。撃つ前に in-app ブリッジの `POST /tapprobe`(ブリッジ版 195)で、その点がキーボード・ステータスバー・キーでない window(トースト等)の上でないことを確かめる。答えられないブリッジ(XCUITest)は木だけで決め、木の最上端の要素より上は撃たない(ステータスバーを避けるため)。点が見つからなければステップの制限時間まで待って探し直す(トーストが消えることがある)。撃った後は最大 1.5 秒キーボードが閉じるのを待つ。閉じれば成功で、注記に撃った点を書く(撃った後にキーボードより上の要素が消えていれば、何も発火させていないか確かめる旨も添える。要素の比較は id があれば id で、キーボードに接した入力補助のバーと焦点の欄の内側のラベルの無い飾りは数えない = `elementsGoneAfterKeyboardClose`)。**撃っても閉じない(または点が無い)ときは、まずキーボードの真上の OS の入力補助バー(型 `toolbar`・識別子 `Toolbar`。WebView の欄が出す Previous / Next / Done)の Done を押し(`KeyboardAccessoryDone`。アプリ独自のバーは識別子が違うので押さない)、それでも閉じなければ Enter を送る**(DR-27。ただし焦点の欄のキーボードに Return が無い数字パッド等では in-app ブリッジが Enter を断るので送らず、「Enter was not sent」を言って失敗する。**inapp-boost モードの Flutter で resign でも閉じず、焦点の欄のリターンキーが既定(↵ = 複数行の欄の既定 `newline`)のときも、in-app ブリッジが理由 `return-key-inserts-line` の 409 で断るので、XCUITest の Enter へ回さずに「Enter was not sent … inserts a new line」で失敗する**(回すと改行が入って値が変わり、閉じなかった。種別は付けない = 背景のタップは撃った。ブリッジ版 336・E2E-Flutter の `#field_multiline` で実測。1行で動作の無い Flutter の欄は既定が `done` なので当たらず Enter で閉じる。受け口から複数行かは読めないので、1行に `newline` を明示した欄(Enter で閉じる)も断る = 現時点の制約。Compose Multiplatform は1行で動作の無い欄も複数行の欄も ↵ で分けられないので変えない = OI-245・xcuitest モードは従来どおり))。注記には、Enter が欄のリターンキーの動作(検索・送信・次の欄)も発火させることを書き、Enter の後にキーボードより上の要素が消えていれば(アラートの入力欄で既定のボタンが発火してダイアログごと閉じた等)、タップで閉じたときと同じ判定(`elementsGoneAfterKeyboardClose`)で消えた要素を添える。**焦点の欄が1つも無いまま残ったとき**(ランナーの Enter が 422「nothing has keyboard focus」・Enter を送らない `ft_hide_keyboard` は木に焦点の申告が無いこと)は、ホームへ出てアプリを前面へ戻して閉じる(起動し直さない・1回だけ・閉じたかを測って注記か失敗文で言う。inapp-boost も XCUITest 側の activate で戻す。tap・type の途中では使わない = DR-370)。それでも出ていれば失敗(Enter の前後で焦点の欄の値が変わっていれば、改行が入ったらしいことを失敗文に添える)。**iPad のテンキーの吹き出し**(xcuitest モードと MCP だけ。XCUITest の木は吹き出しの1要素だけで、`.keyboard` の申告は無い)は、上の手順の代わりに外を1回叩いて閉じ、閉じなければ失敗にする(Enter は送らない。`KeypadPopover`)。フレームワーク別の結果は FD-2.5。**次のロケータ操作は、画面の木からキーボードが消えるまで待ってから要素を解決する**(Android のみ。上限 5 秒 = 検証の既定の待ちと同じ `FlowStep.defaultWaitSeconds`。消えなければそのまま進む。Android 12 の端末では閉じた後も木がキーボードを数秒申告し続け、下端の要素が木に戻らない) |
| ソフトキーボードの下・上へせり上がったバーの下の小さな対象への `doubleTap` / 長押し / `swipeElementToElement` / `swipeBy` / `pinchOut` / `pinchIn` / `gesture`(セレクタ指定) | 下の `tap` と同じ部品で届かせてから撃つ(`swipeElementToElement` の終点がキーボードの下なら注記だけ)。**スクロール容器か高さが画面の半分以上の大きな面**は別: `swipeBy` は入口を通らず、ピンチ・`gesture` はキーボードを閉じる段だけ通す(面を送ると対象が動く)。分類は `StepAction.touchClass` と `PreTouchEntrance.entrancePlan` |
| ソフトキーボードの下の対象への `tap` / `type` / `clearInput`(セレクタ指定) | 対象の中心がソフトキーボードの下にあるとき(iOS の WebView の入力欄がキーボードの上に出す OS の入力補助バー(Previous / Next / Done)の下もキーボードの下に数える。in-app ブリッジはバーを含めた枠を申告し、XCUITest の木ではバーの要素を `KeyboardOcclusion` の実効矩形に足す)、まず従来どおり**容器をスクロールして持ち上げる**。それでも覆われていれば、**副作用のない手段だけ**でキーボードを閉じる(iOS = `hideKeyboard` の何もない点のタップ(RN・Flutter・WebView の画面の inapp-boost モードはその前に焦点の入力欄の resign)。Enter へのフォールバックは無し / Android = 戻るキー)→ 木を読み直して対象を解決し直してから操作する。注記に「キーボードを閉じた(対象が下にあった)」旨が付く。**副作用なしに閉じられない**とき、`tap` は対象の上端がキーボードの上に床(`minimumVisibleTapExtent`)以上見えていればその部分の中心を撃つ(注記「tapped its visible part above the keyboard」。人も見えている端を押す)。`type` / `clearInput` も同じく、見えている部分(床以上)を1回押して焦点を立て、撮り直した木でその欄に焦点が立ったと確かめてから打つ・消す(注記「tapped its visible part above the keyboard and confirmed focus moved to it」。焦点が立ったと確かめられなければ打たずに断り、焦点のタップは撃ち直さない。in-app が焦点の欄を叩き直す構成は、叩き直しがキーボードより上の帯に当たるときだけ通す)。見えている部分の無い対象は何も触らずステップを失敗にする(文言に、リターンキーで閉じられるが欄の動作も発火するため自動では押さないこと、意図するならステップの前に `pressEnter()` を呼ぶことを書く。DR-28: ここでは Enter を自動で押さない)。閉じた後に対象が消えた・まだ覆われているときも失敗。**直前のステップの `tap` がその欄を叩いていて、木のどこにも別の場所の焦点の申告が無ければ**、`type` / `clearInput` は焦点のある欄として閉じずに打つ(焦点の印を木に出さない Flutter の in-app 向け)。**`scroll:` の探索が何も動かさず、キーボードが容器の下を覆っていた**(横向きで一覧が丸ごとキーボードの下に入った形も含む。容器の候補が入力欄の枠そのもの(複数行の欄は送れる要素として申告される)なら一覧の容器を使い、唯一の容器を数えるときも入力欄を数えない)ときも、副作用なしで閉じて1回だけ探し直す(注記「nothing moved while the soft keyboard covered the scroll area, so the search closed the keyboard …」)。探し直しは払いの本数(`maxSwipes`)を数え直す(閉じる前の払いで予算を使い切り、閉じた後に1本で尽きないように)。閉じられなければ、失敗文のキーボードの事実に「the search could not close it without side effects (試したこと)」を足し、キーボードの対処の行は scrollFrame を勧めず「キーボードが出る前に届かせるか、アプリが受ける方法で先に閉じる」と言う(xcuitest モードの RN は欄の焦点を外す手段が無く、外のタップで閉じない欄・Enter が次の欄へ移るだけの欄では `hideKeyboard()` も閉じない)。**閉じた後にキーボードの上にあった要素が消えていたら(iOS。入力つきダイアログの幕を叩いて閉じた)、探索を止めて対象を押さずに失敗にします**(`… are gone after that, so the screen the step was written for may have been closed or replaced and the target was not touched`。裏の対象を押して緑にしない。消えた要素の判定は閉じる経路と同じ1か所で、名前では決めない。焦点の欄の枠の内側にあった文字付きの要素が、閉じた後の同じ欄の枠の内側に同じ型・同じ文字で id だけ違う形で居るとき(焦点で id が入れ替わる欄の見出し)は消えたと数えない。欄が引けなければ数える。XCUITest の木の救済も押さない。足跡の段 `scroll-search-end` の `reason` は `refused`、1本も送っていなければ `refused-before-send`)。in-app ブリッジが `accessibilityViewIsModal` のモーダルで要素を木から外したと申告した木(`SnapshotResponse.modalScope`)では、見つからない対象をキーボードへ帰属させず閉じる tap も撃たない(失敗文がモーダルを名指す)。**見つからない対象**でキーボードが出ていたときも閉じて探し直すので、それでも無ければ失敗文に「閉じた(back key 等)・閉じた後も画面に無い」または「閉じられなかった(試したこと)」を事実で書く(閉じた後に「先に閉じろ」とは言わない)。**Android**: キーボードが出ている間に対象が見つからないとき(窓がキーボードの上まで縮み、下の要素が木に無い。枠を申告せず `keyboardShown` だけの場合もある)は、通常の待ちの後に戻るキーでキーボードを閉じて**1回だけ**解決し直す(注記「対象がキーボードの出ている間は画面に無かった」)。長押し(`holdSeconds` > 0 のタップ)も閉じる対象だが、見えている部分を押す扱いはせず、閉じられなければ撃たずに失敗する。**閉じた後も対象の中心が操作できる帯(タブ列等)に覆われていて見えている部分を押すとき**は、対象と覆いの枠が続けて2回同じになるまで読み直してから部分を決める(閉じた直後の木は窓が伸びる途中で、その木で決めた部分がタブを押した。上限はステップの待ちの予算・読み直しの間に対象が引けなくなれば撃たない・落ち着かなければ注記)。**焦点を当てるタップ(`type` / `clearInput` の対象の欄)はキーボードのキーを押さない**: ブリッジは撃つ直前の位置で中心がキーボードの下なら、欄のキーボードより上に見えている帯(床以上)を叩き、帯が無ければ撃たずに断る(staleRef。ホストは撮り直して容器を送る・`FocusLanding.focusTapPoint`)。inapp-boost モードでは、中心が in-app の申告したキーボードの下にある欄を XCUITest へ回さない(XCUITest のキーボードの枠は焦点が次の欄へ移る間に画面の外で来るため。`TapTargetGeometry.focusTapCentreUnderKeyboard`) |
| `clearInput(settle:)` | フォーカス中の入力欄を空にする。**消す前の木に焦点のある欄が無いと、消えたかを読み返せない**ので成功のまま注記 `clear-input-unverified` を付ける(in-app は Compose の焦点を申告しない・背の低い端末ではキーボードで欄自身が木から消える)。値は `valueIs` で別途確かめる。ロケータ無しの `type(…)`(既定の置き換え)も同じ。**消した後も value が消す前と同じ(消え残り)なら、欄の絵を OCR して確かめる** —— value が入力を映さない欄(M3 SearchBar の iOS は固定の案内文を出す)で、欄の中に飾りの他に何も読めなければ(欄の枠だけを余白なしで拡大の全段で読み、木が言う placeholder・枠内の staticText の行だけを除く。欄自身のラベルは入力を畳む構成があるので除かない。value の文字との照合ではない = この種の欄の value は中身ではない)注記 `clear-residual-not-drawn` 付きで通す。ほかの行が読めた(失敗文に読めた行を添える)・伏せ字・キーボードと重なる・OCR が使えないときは従来どおり失敗(判断できなかった理由を括弧で添える)。XCUITest ランナーの 422「could not empty the field」も同じ確かめで緑にしうる |
| `element.type("文字列", replace:fastReplace:settle:waitSeconds:)` | 掴んだ要素へ入力(`let e = select("#login_id"); e.type("alice")`)。**入力するだけなら `type(sel, "文字列")` を書く**(`select` / `tap` を前に置くとステップが1つ増えるだけ。AI の生成もこちらを優先させる = スキルの雛形・索引の説明文)。**掴んだときのセレクタから引き直して `type(sel, "文字列")` と同じ経路を通す**ので、記録・失敗の文言・読み返し・`account()` の伏せ字化まで同一(`scroll:` は持たない = 文脈の `withScroll*` には従う)。掴めなかった空の要素からは `type(sel, …)` と同じく解決の失敗。**findImage / findImages で掴んだ要素は入力せずに失敗**(書けるセレクタを持たない。`tap()` で焦点を立ててから `type("文字列")`) |
| `clearInput(sel, settle:waitSeconds:scroll:maxSwipes:)` | 要素を指定して入力欄を空にする。**Android で欄の中心が木に出ない別ウィンドウ(候補のポップアップ等。ブリッジの `overlayWindowFrames`)の下なら、窓が消えるのを `waitSeconds:`(省略時は既定の待ち)まで待ち、消えなければ撃たずに失敗する**(待つのは別の欄を触った直後のカーソルのつまみが約4秒で消えるため = `awaitOverlayWindowGone`・注記 `waited Nms for a window drawn over the field to go away`。断るのは焦点のタップが覆いを押して別の欄を書き換えるため。`type(sel, …)` も同じ = `overlayWindowFieldRefusal`。焦点がすでにその欄にあればキーボードの有無で触らずに撃つので断らない)。**ボタン等の入力欄でない要素は消す前に失敗する**(UI フレームワークを問わず Compose・Flutter でも断る。条件は要素の型(button / switch / toggle / link / slider / stepper / segmentedControl / checkBox / menuItem)だけ。内側に入力欄がちょうど1つある容器は従来どおり撃つ(注記付き)。`type(sel, …)` も同じ = 打つ前にタップするので送信ボタン等を押してしまうため)(`type` は既定で置き換える(DR-360)ので、書き換えだけなら `clearInput` は要らない。消すだけなら `type(sel, "")` でも同じ。追記したいときは `replace: false`)。**Flutter の iOS は in-app ブリッジでは消せず XCUITest ブリッジ経由になる**(自動フォールバック。1〜2秒かかる)。**空白だけの内容は a11y の値に載らない**(iOS の Compose で実測)ので、XCUITest ランナーは「空に見える」欄にも短い削除バーストを送り、`type` の読み返しは空白だけの差を検証不能として再送しない(**末尾・途中の空白の欠落も検出できない**ので、空白が意味を持つ値は `valueIs` で別途確かめる) |
| `swipe(.up / .down / .left / .right, settle:)` | 画面全体をスワイプ(**指の動き**)。iOS の XCUITest では縦向きは `XCUIApplication.swipeUp()` 等、**横向きは点→点のドラッグに合成する**(実機の横向きでは `swipeUp()` 系が1pt も動かないため)。**撃つ前に木の静止を待つ**(キーボードを避ける枠を静止した木から取る。flick と同じ・注記 `settled-before-gesture`)。**前面のダイアログ・シートが送った後に消えていたら成功のまま注記 `modal-gone-after-scroll`**(DR-311。断らない・読みを足さない = 既に読んだ前後の木だけで比べる。`settle: false` の最後の送りは後の木が無いので言わない。因果は言わない = タイマーで消えた回と区別できない。判定は `FrontModalWatch`) |
| `tap(x:y:holdSeconds: 0, maxGestureSeconds:, settle:)` | **座標を直接タップ**。座標は snapshot の `screen` と同じ座標系で、**iOS = pt / Android = px**(dp ではない)。`holdSeconds` を 0 より大きくすると長押し(秒数の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き)。**セレクタで指せるならそちらを使う** —— 座標はレイアウトが動いた瞬間に別の物を叩く。要るのは「アプリが要素を1つも公開しない画面」で、実測では操作可能要素の 9.3% が書けるセレクタを持たない。**`ft_batch` でも書ける**(`tap x: 120 y: 640`)。ただし**セレクタと併記はできない** —— どちらを撃ったか読み手に分からなくなるため拒否する。**画面の外の点は何も送らず失敗**(負の座標は常に・木を読む経路 = iOS の inapp-boost の自前描画のアプリでは画面の大きさまで。`doubleTap(x:y:)` も同じ。画面の大きさの判定は MCP・CLI・ライブ操作と共有の `TapTargetGeometry.isPointOnScreen`。それ以外の構成の正の画面外はブリッジの判定に任せる = framework-differences FD-2.1)。**in-app ブリッジは見えない物を撃たない**: 画面外の点は失敗にする。ソフトキーボードの上の点は、in-app ブリッジはキーを押せないので inapp-boost モードでは XCUITest ブリッジで撃つ(キーが押される)。キーボードの下を押したいなら `pressEnter` か `hideKeyboard` で閉じてから。スクロール容器で切れて描かれていない要素は frame が点を含んでも activate せず、その点に実際に見えている物へ撃つ |
| `swipePointToPoint(startX:startY:endX:endY:durationSeconds: 1.5, maxGestureSeconds:, settle:)` | 2点間ドラッグ(座標は snapshot の screen と同じ座標系。iOS = pt / Android = px)。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き。**`ft_batch` でも書ける**(`swipePointToPoint startX: 200 startY: 550 endX: 200 endY: 250`)。MCP の `ft_drag` の下書きもこの行になる。**始点・終点が画面の外なら何も送らず失敗**(縁ちょうどは内 = 閉区間の `TapTargetGeometry.isDragPointOffScreen`。画面の大きさは Android の帯の補正で木を読んだ回だけ見え、読んでいない回は負の座標・非有限だけ断る = 払いの毎手に読みを足さない) |
| `swipeElementToElement(開始sel, 終点sel, durationSeconds: 1.5, maxGestureSeconds:, settle:, waitSeconds:)` | 要素間のドラッグ(スライダー・並べ替え・部分領域のドラッグ用)。**終点はヒール対象外**(始点だけがヒール・フォールバック連鎖を持つ)。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き。**押してから動かすまでは 0.05 秒固定**(長押しから始まる並べ替えは起動しない) —— それが要る画面は下記「`gesture`」で `.hold(seconds:)` してから `.move` を書く |
| `swipeBy(sel?, dxRatio:dyRatio:durationSeconds: 1.5, maxGestureSeconds:, settle:, waitSeconds:)` | 対象の中心から**比率**で指を動かす(**斜め可**。両方を非 0 にすると対角)。比率は対象の幅・高さに対する割合で、符号は指の向き。**片側 0.9 が上限**(指が対象の枠の中に収まる範囲。超えた指定は 0.9 に丸めて注記 `swipe-by-ratio-capped`。対象より遠くへ払うのは `swipeElementToElement` / `swipePointToPoint`)。セレクタ省略 = 画面全体。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き |
| `doubleTap(sel?, settle:, waitSeconds:)` / `doubleTap(x:y:settle:)` | ダブルタップ。**セレクタ形で対象の中心が画面の外なら何も送らず失敗**(長押し = `tap(holdSeconds:)`・`swipeElementToElement` の始点と終点・Android の `pinchOut` / `pinchIn` も同じ。判定は `TapTargetGeometry.offscreenScrollGateCentre` = 画面より大きい軸は免除。押すだけの `tap` は見えている部分へ寄せる経路があり助言に止める)。セレクタ省略 = 画面中心。**`tap` を2回書いても代用できない**(往復で OS のダブルタップ判定時間を超える)。**座標形 `doubleTap(x:y:)`** は座標を直接叩く(座標系は `tap(x:y:)` と同じ = iOS pt / Android px・戻り値なし)。**セレクタで指せるならそちらを使う** —— 座標はレイアウトが動いた瞬間に別の物を叩く。木のどの要素も含まない点を自前描画のアプリで撃つ安全策と、in-app が撃てないときの XCUITest への切り替えは座標タップと同じ。`ft_batch` でも書ける(`doubleTap x: 120 y: 640`)が**セレクタとの併記は拒否** |
| `pinchOut(sel?, scale: 2.0, durationSeconds: 0.5, maxGestureSeconds:, settle:, waitSeconds:)` | 2本指を開く = **拡大**。`scale` は 1 より大きい値のみ。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き **Android**: ボタンへのピンチはタップとして効くことがあるので注記を付ける(実機 Pixel 3a・4a で 15/15)。 |
| `pinchIn(sel?, scale: 0.5, durationSeconds: 0.5, maxGestureSeconds:, settle:, waitSeconds:)` | 2本指を閉じる = **縮小**。`scale` は 0 より大きく 1 未満のみ。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き |
| `setPickerValue(sel, value, waitSeconds:)` | **ピッカーのホイール(iOS の `pickerWheel`・Android の `NumberPicker` = 型 `pickerWheel`)を値で1回で合わせる**。`value` は表示の文字(`"09"`・`"30 minutes"`)の完全一致か、**数字だけなら行の先頭の整数と数値で一致**(`"19"` は `19時` にも、`"7"` は `07` にも合う。今の値と同じ単位を付けた数(`"50分"`)も同じ = 単位は空白を除いて比べる・単位の違う `"50秒"` は完全一致だけ。判定は `FTCore.PickerValueMatch` の1か所・部分一致も丸めもしない)。**セレクタはホイール1本**(`pickerWheel` 以外・複数本に当たれば何も送らず失敗。序数 `[n]`・相対は数えない。MCP の `ft_set_picker_value` も同じ判定 `PickerValueMatch.ambiguousWheelCount` で断る)。掴んだ要素を返す。iOS は XCUITest ブリッジの `POST /pickerValue`(`adjust(toPickerWheelValue:)`。行の文字と value の文字が違う Simulator 言語があるので、現在値から作った候補を順に渡す。**ref でなく frame で引く** = inapp-boost モードでも XCUITest ブリッジへ回る)。Android は**まず `POST /pickerType` で中の入力欄へ値をキー入力で打つ**(欄へ入力の焦点 → 全体を選ぶ → キー → 焦点を外すと NumberPicker が値を確定する = 人が欄を押して打つのと同じ。**途中の値を通らない**(ただし境の値どうしを打って飛ぶと、日付・時刻のピッカー自身が境を越えたとみなして隣の輪を繰る = 日 31 → 1 で月が進む(実測)・12 時間制の時 11 ↔ 12 で午前午後(AOSP の実装から。未観測)。下の戻しが効く)。焦点で OS が出したキーボードは、出ている間だけ BACK で閉じる。前から出ていたキーボードは閉じない。ASCII 以外の値・入力欄の無いホイールは打たない。`FTCore.PickerValueLoop.typingFirst`)。打てない・打っても合わない(範囲の外で戻された等)ときは、読み直した値から `POST /pickerStep`(a11y の `ACTION_SCROLL_FORWARD/BACKWARD` を1段ずつ送って中の EditText を読み直す。`ACTION_SET_TEXT` は true を返して値が変わらないので使わない)を、**一致する・値が動かない(端)・既出の移り(前の値 → 次の値)に戻る(一周。日の輪は月をまたぐと範囲が変わるので、既出の値だけでは一周としない = 5/1 で 31 を打つと 4/30 へ動き、送りで 5/31 まで進む)まで**繰り返す(回数の定数は無い。`FTCore.PickerValueLoop`)。**文字の輪は向きを推して送り、推した向きで最初に端に断られたら1回だけ逆へ**(一周しない輪のいちばん後ろの値から前の値へ)。**数値の向きの段数の半分までは逆向き(一周する側)を試し**、端から反対の端へ飛ぶのが見えたら進み続ける(分の 53 → 00 は前へ7段。一周しないホイールでの上乗せは試した段数の往復まで)。**1段ずつ送る回(打てなかった回)は、日付・時刻のピッカーで途中の隣の輪を繰る**(打った回も境の値どうしの飛びでは繰る)(分 59 ↔ 00 で時・12 時間制の時 11 ↔ 12 で午前午後。12 時間制の時はどちらの向きでも境を通りうる)。合わせた後(送った回だけ)、撃つ前の木と読み直した木で同じ枠の他の `pickerWheel` の値を比べ、**両向きで1行だけ動いた輪を元の値へ戻す**(動いた先が撃つ前の木で、戻す先が直後の木で、その輪の枠の中の隣の行に見えている。**戻すこと自体がまた隣を繰る**(前年の 12/31 へ戻った日付で年→月の順に戻すと月の 12 → 1 で年がまた進む)ので、戻した輪がまた動いたらもう一度戻す = 1本につき2回まで。`FTCore.PickerCarryRepair`。日の詰め 31 → 30 / 28 は直後の隣に 31 が無く、連動する輪の入れ替えは動いた先が見えていないので戻さない = 戻すと日の一周で月を繰る・アプリの決めた値を壊す。**アプリが意図して1行だけずらす輪(開始を変えると終了の時を +1 する等)は見分けられず戻す**。1行でない輪が端を越えていたら(2028-02-29 で年を変えると OS が 3/1 へ送る = 日 29 → 1・月 2 → 3)、月だけ戻すと誰も作らない日付になるので**どの輪も戻さず**警告だけ)。戻す間にページが動く(OS がホイールを画面へ寄せる)ので、木どうしの輪の対応は枠の平行移動を合わせて取る(`PickerValueMatch.wheelShift`)。DSL は整定が読んだ木を使い読み足さない(Android で送った回は整定を省いても1回読む)/ MCP は送った回だけ1回読み足す。戻そうとした輪が戻らなかった・戻した輪につられて合わせた輪が外れた・読み直せなかったら失敗(ツールがずらした値のまま緑にしない)、戻さなかった輪(1行の移動でない変化)は警告に残す(赤にしない)。iOS は adjust で値を直接置くので戻さず、DSL は動いていれば警告だけ(MCP の iOS は読み足さないので見ない)。ブリッジは同じ ref のホイールを段ごとに探し直さない。届かなければ止まった値を文言に入れて失敗。**iOS は失敗にする前に隣の行を押して確かめる**(失敗の経路だけ・`BridgeClient.samplePickerRow`。XCTest の adjust で一度も動かない輪がある = Apple マップの日付の輪): 中心の1行下、次に1行上を押して木で読み、頼まれた値ならそこで成功(戻さない)。違えば最初に読めた行を見本として文言に添え、逆側の1行の押しで戻す(戻らなければ止まった値へ adjust)。押す位置や「この輪は値で動かない」は言わない(adjust の成否は同じ輪でも行の書き方・向きで割れる = E2EX-iOS の時の輪で `11` は届き `11 o’clock` は届かなかった)。押す前と後の木で他の輪を比べ、変わっていれば事実を添える(アプリが日付の変更で時刻を戻した実測)。押した結果が読めなければ次を押さない。行の高さは木に無いので枠の高さの 1/8(外れても別の行に当たるか動かないだけ)。隣より遠い行は探さない。MCP は `ft_set_picker_value`・`ft_batch` は `setPickerValue '<sel>' '<値>'`。**ft_batch で次の手も setPickerValue の iOS の手は合わせた後の整定を省く**(次の手が解決で読む・最後の手は整定する。DR-352) |
| `setSliderValue(sel, 数, waitSeconds:)` | **スライダーを値で1回で合わせる**。**`scroll:` は持たない** —— 画面の外のスライダーは先に `scrollTo()` で出すか、`withScroll* { setSliderValue(…) }` で包む(ブロックの中だけ探索する)。**Android の `/sliderSet` で置いた直後の値は、落ち着いた後(0.4 秒)に読み直して保たれていなければ失敗**(アプリが丸めた値・交差を拒んだ値を書き戻す作りで、直後の読みだけ一致して後で別の値になる。帯のタップの経路と同じ `SliderTapPosition.heldFailure`。書き戻しまでの時間は未計測)。**外側が slider 型でも値も範囲も無く中につまみが2つ以上あれば範囲スライダーとして断る**(Android の View の RangeSlider)。名指しはつまみ自身の id(RN の Android は兄弟)を先に出す。値は**木の value に出る数**(`valueIs` が読むもの: iOS の UIKit・SwiftUI・RN は割合の `"75%"`、iOS の Compose は `"75.0"`、Android は範囲の単位の `"75"`、Flutter の Android はラベルの `"75%"`)で、`%` は落として**数で比べる**(丸めない = 刻みの無いスライダーで 33.3 に止まったのを 33 と言わない。判定は `FTCore.SliderValueMatch` の1か所)。**id が外側の入れ物に付き中にスライダーが1つあれば、その中のスライダーを動かす**(木の子孫か、中心が入れ物の枠の中のスライダー = iOS の in-app の Flutter は親子で並ばない。2つ以上なら何も送らず失敗 = 範囲スライダー。判定は `FTCore.SliderTarget` を MCP と共有)。**iOS は、指した要素(入れ物なら中のスライダー)がスイッチ・文字入力の型なら撃たずに断る**(`SliderTarget.iosHasNoSlider` を MCP と共有。型が slider でないことは根拠にしない = CMP・RN の iOS のスライダーは `other`)。**Android は撃つ前に木で断る**(何も送らない): 指した要素・その位置にスライダー(slider 型か `range` を持つ要素)が無い・値が木の `range` の外(`SliderTarget.androidHasNoSlider` / `outOfRangeRefusal` を MCP と共有。ブリッジは前者を「古い参照」で断り、後者は端へ丸めて動かしてから送りで止まっていた)。掴んだ要素を返す。経路は順に: **Android** は `POST /sliderSet`(`ACTION_SET_PROGRESS` で直接置く。View の SeekBar・Material・Compose)→ 持たないか合わなければ `POST /sliderStep`(`ACTION_SCROLL_FORWARD/BACKWARD` で1段ずつ。Flutter)。Android のブリッジは、**ref のノードがスライダーならそのノードを動かす**(`sliderAt`。範囲スライダーのつまみは枠が重なるので位置で探さない)。入れ物のときだけ送られた枠の中から毎回探し直し(つまみは値と一緒に動く)、**2つ以上で決められなければ撃たずに断る**。**iOS の in-app ブリッジ**(既定の inapp-boost モード)は `POST /sliderStep`(`accessibilityIncrement/Decrement`)で、**1段目で値が動かなければ**(SwiftUI・RN の自前の View で実測)XCUITest ブリッジへ回る。**XCUITest ブリッジ**は `POST /sliderPosition`(`adjust(toNormalizedSliderPosition:)`。**slider 型の要素だけ**。目当ての側の端を読んでから両端の間を値で比例配分して狭め、区間がスライダーの幅の 1pt より狭くなったら止める)。**どのブリッジも動かせなければ(501)、実行器と MCP が帯の上のタップで合わせる**(`FTCore.SliderTapPosition`。タップした位置へ値が飛ぶ作りで効き、撃つたびに木を撮り直して値を読む。注記 `set by tapping along the slider`。**合った後、画面が落ち着いてからもう一度読み、値が保たれていなければ失敗**にする = タップの間に中身がスクロールするとタップがスライダーの操作にならず、直後の読みだけが一瞬目当てを示して後で戻る。判定は `SliderTapPosition.heldFailure` を MCP と共有)。どの経路も**一致する・値が動かない(端)・目当てをまたいだ(刻みが飛ばす)で止まり**、止まった値を文言に入れて失敗(`FTCore.SliderValueLoop`。回数の定数は無い)。MCP は `ft_set_slider_value`・`ft_batch` は `setSliderValue '<sel>' <数>` |
| `gesture(sel?, maxGestureSeconds:settle:waitSeconds:) { FTFinger(x:y:).move(x:y:durationSeconds:).hold(seconds:) }` | `pinchOut`/`pinchIn`/`doubleTap`/`swipeBy` で表せない動き(パターンロック・長押しからのドラッグ・3本指以上のジェスチャ・回転)を1本の生ジェスチャとして組む。指ごとに `FTFinger` を並べ、全体の秒数の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き(下記「`gesture`: 指を離さずに続ける多点ジェスチャ」) |

### `gesture`: 指を離さずに続ける多点ジェスチャ

**iOS の1回の合成では、指が1本も触れていない休みが再生で詰められる**ので、ランナーは休みごとに組へ分けて送る(`GestureIdleGaps`・`CoordinatePinch.synthesizeKeepingIdleGaps`)。休みは送信の往復のぶん延びることも、前の組の再生が延びたぶん縮むこともある(0.5・1.2 秒の指定で届いたのは 0.49・1.20 秒 = iPhone Duo の Simulator・iOS 27.3)。

```swift
gesture("#pad_map") {
    FTFinger(x: 0.3, y: 0.35).hold(seconds: 0.3)
        .move(x: 0.6, y: 0.35, durationSeconds: 0.3)
        .move(x: 0.6, y: 0.65, durationSeconds: 0.3)
}
gesture("#pad_map") {                 // 指が2本 = 手組みのピンチ
    FTFinger(x: 0.45, y: 0.5).move(x: 0.2, y: 0.5, durationSeconds: 0.5)
    FTFinger(x: 0.55, y: 0.5).move(x: 0.8, y: 0.5, durationSeconds: 0.5)
}
gesture { for dot in dots { … } }     // ブロック内はループ・分岐も書ける。セレクタ省略 = 画面全体
```

- **指を離さない**。`swipePointToPoint` を連続で呼ぶと呼ぶたびに指が離れるが、`gesture` は
  ブロック内の全指を**1回のタッチ列**として再生する(区切りで離れない)。パターンロック・
  長押しから離さずドラッグ・複数指の同時操作はこれでしか書けない
- **座標は対象の枠に対する比率**(0...1 が枠の内側。枠の外でも画面内なら書ける)。解像度に依存しない。
  セレクタ省略時は画面全体が対象
  - `FTFinger(x:y:startSeconds:)` で押し始め、`.move(x:y:durationSeconds:)`(等速・指は離れない)/
    `.hold(seconds:)` を順に積む(離す操作は書かない・最後の点で離れる)。`startSeconds` は
    2本目以降の指を遅らせて置くときに使う。ステップの無い指は 0.05 秒だけ触れて離れる
- **上限**: 1〜5本・1本あたり最大625点・全体の秒数は既定10秒(`maxGestureSeconds:` で最大60秒まで上書き。
  他のジェスチャ系コマンドと同じ規則)。0本の指・画面外の点・秒数が0以下・秒数超過はデバイスに触れずステップを失敗させる
- `waitSeconds:` は他のコマンドと同じく対象の出現を待つ
- **iOS は常に XCUITest ブリッジ経由**(既定の inapp-boost モードでも)。in-app ブリッジにはこの経路が無いため
  ——座標ピンチと同じ非公開 API(`XCPointerEventPath`)を使う。この API を持たない Xcode では
  フォールバック先が無く、ステップは 422 で失敗する

### まだ触れない画面を叩かない(`tap` は操作可能になるまで待つ)

画面が出た直後は、**要素は木に居るのにまだ触れない**ことがある(読み込み中のフォーム・
検証が通るまで無効なボタン)。`waitForDisplay` は「出たか」しか見ないので待ち切れない。

`tap` は対象が `enabled` でなければ**操作可能になるまで待ってから**撃つ。**文字を指したときは、それを載せた最も近い押せる部品が無効な間も待つ**(Compose の無効な行の中の文字は無効と申告されない。`RowStatePart.isUsable`)。**要素を指で触る他の操作(長押し・`doubleTap`・`holdStart`)も同じ**(待たないと、読み込み中の行への `doubleTap` が何もしないまま ✅ になり、後段の検証で初めて赤になる)。
待った事実は注記に残る(`waited 1730ms for the target to become enabled` /
機械可読は `waited-for-enabled`)。

- **待ち切れなくても撃つ**。無効な要素をわざと叩いて「反応しない」ことを確かめる書き方は
  正当なので失敗にはしない(待ち切れずに撃った回は `the target was still disabled when last read, after waiting Nms … so the action may have done nothing` の注記が出る。待ちの終わりから撃つまでの間に有効になって効く回があるので「効かない」と断言しない。待たない書き方(`&&enabled=` の明示)では従来の `the target is disabled …`)
- **待ちの最後の読みで対象が画面から消えていたら撃たずに失敗する**(`element not found: … — it was disabled, and after waiting Nms for it to become enabled it was no longer on the screen, so it was not tapped`。読むたびに要素の番号が振り直されるので、待つ前の番号で撃つと別の要素に当たる)
- 予算はステップの `waitSeconds:`、省略時は既定の待ち(5秒)。**待ちたくないときは `waitSeconds: 0`**
- **`&&enabled=` を明示したセレクタでは待たない** —— `#btn&&enabled=false` は
  「無効なものを狙って掴む」宣言なので、待つと必ず予算を捨てる
- **待っている間に湧いた割り込みは閉じる**(`irregularHandler` の宣言があるとき)。
  待ちは撃つまでの時間を伸ばすので、閉じないと**モーダルが被さる窓を自分で広げる**。
  **閉じるタップが iOS のシステムアラートに届けずに断られた(`systemAlertBlocked`)回は見送る**(ステップを赤にしない。
  アラートは待ちの次の読みで `iosAlertHandler` の登録が閉じ、割り込みはその後で閉じ直す。注記 `interrupt-dismiss-blocked-by-alert`。
  `StepExecutor.dismissInterruption`)

これが無いと、空振りしたタップは**後段のアサーションが落ちて初めて**分かる(原因から遠い)。

### 撃つ前のツール自身の動きで相手を替えない

撃つ前にツールが画面を動かすことがあります(容器の縁をまたいだ対象の寄せ・慣性を止める空打ち・覆いやキーボードを外す送り・
キーボードを閉じる・整定の読み直し)。動いた後の木で対象を引き直すときは、**最初に引いた要素と同じ要素**(identifier、無ければ
型とラベル、どちらも無い行のセルは中の最初の識別できる要素)を引き直します。序数(`.clickable[1]`)・ワイルドカード(`項目 *`)・
型だけのセレクタをセレクタのまま引き直すと、動いた一覧では上から入った別の行が先頭になり、その行を押して ok になっていたためです。
同じ要素が動いた後の木に無ければ、何も押さずに失敗にします(判定は `SameTargetResolution`)。行ごとに同じ id・ラベルの要素が並ぶ一覧では、行の入れ物の中にある一意な id・ラベルで同じ行の要素を選びます。入れ物の無い(入れ子になっていない)木では要素自身の文字で見分け、時刻や件数だけが変わった行は同じ行とみなし、行の名前にあたる文字が無くなっていれば押しません(文字まで同じ行は見分けられません)。id の無い「再送 (29秒)」のように名前が変わる要素は、書いたラベル(`再送*`)に一致する物が前後とも1つで場所も同じなら、同じ要素とみなします。
そもそも、`[n]` を書いていないセレクタの先頭の一致が一覧の容器の外に残った行(送り出された残り)で、容器の中に別の一致が
あるときは、初めから容器の中の最初の一致を掴みます(人が見て押すのはそちら。UIKit は外の行を木に出さないので、どのフレームワークでも
同じ結果になる)。序数・相対の指定は利用者が1つを選んでいるので替えません。救済の送りの後は「覆われていない別の一致」へも替えず、
送りで見失ったときは `waitSeconds:` ではなく「送ったら見失った」と言います。

### iOS in-app の「本物のタッチは別の物に当たる」注記(`inapp-tap-outside-hit-area`)

in-app ブリッジの `tap` は要素を**直接**撃つ(`accessibilityActivate`、効かなければ**要素の窓へ直接送る**
合成タッチ)。どちらも手前の窓・重なった view を素通りするので、**本物の指では押せない要素にも届く** ——
アプリの押せる範囲の不具合が in-app では緑、XCUITest(枠の中心を座標で押す)では赤になる。

撃つ点(枠の中心)で本物のタッチを受ける view が、要素ともその祖先・子孫とも無関係なら、**`tap` は in-app で押さずに
XCUITest の本物のタッチへ回す**(DR-306): in-app は activate を撃たずに整定 → 取り直し → 合成タッチの前の確かめへ回し、
点が切り取る祖先の外なら既存の 422(送ってから押し直す)、まだ別の view が受けるなら理由 `real-touch-elsewhere` で断る
(外れが消えていれば撃たずに 422 で最初から)。ホストは XCUITest の木で同じ要素と照合した(一意の id か、同じ枠・ラベル)枠の中心を座標で押す。結果は人がそこを押したときと同じ(押せない行は押されず、透明な入力欄が
重なる OTP の箱は入力欄に焦点が移る)。注記 `in-app's hit test found that a real touch at the centre of its frame lands on another
view, so the tap was sent as a real touch through XCUITest …`(機械可読は `real-touch-after-inapp-hit-miss`)。

- **回すのは inapp-boost モードの `tap` だけ**(XCUITest ブリッジが居るとき)。XCUITest の送信が失敗したら撃ち直さない(DR-136)
- XCUITest ブリッジが居ない構成・`tap` 以外の ref タップは従来どおり in-app が押して、緑のまま注記
  `in-app operated the element directly, but a real touch at the centre of its frame lands on another view (ChatInputBar at (354, 845))`
  (機械可読は `inapp-tap-outside-hit-area`)
- **行がスワイプのボタンを出したまま(UIKit / SwiftUI の一覧)の場合も in-app で押さない**: 撃つ点が行自身でも、人の指は先に開いたボタンを閉じるだけで行は押されない。in-app ブリッジは要素を収める一覧(`UICollectionView` / `UITableView`)にスワイプのボタンの view が見えていたら撃たずに 501 で断り、ホストは XCUITest の本物のタッチで押す(注記は `fell back to XCUITest`。結果は人と同じ = 行が閉じるだけ)。見分けは UIKit のスワイプのボタンの容器の型名だけで、誤って当たっても遅くなるだけ(DR-306)
- **判定できないときは何も言わない**: 要素が UIView に辿れない・点がどの窓にも入らない。Flutter は全部が
  1枚の FlutterView なので常に「届く」になり、この経路では判定できない
- iOS の in-app の ref タップだけ。Android と XCUITest は本物のタッチなので対象外
- **例外(撃つ前に断る)**: 中心を含む別の要素(シートなど)とその子を `/touchlands` に一緒に聞き、本物のタッチが対象の view に届かず、
  聞いた木の別の要素(畳んだシートのグラバーのように、枠は中心を含まず当たり判定だけ広いもの)に届くと言い切れたら、撃たずに断る
  (`TapTargetGeometry.touchLandsOnUnrelatedElement`)。受け手の型名だけでは断らない(木に無い透明な入力欄に届く正しい操作を赤にしない = OI-172)。自前描画(Compose・Flutter)は全要素が同じ view なので断らない
- **届いた先の枠が中心を含む別の要素**(不透明な固定バーの裏の行・対象と同じ枠の透明なボタンの兄弟)は見分けられないので断らず、in-app で押さずに XCUITest の本物のタッチへ回す(注記は同じ `real-touch-after-inapp-hit-miss`。`TapTargetGeometry.touchLandsOnElementAtCentre`)
- **覆われていない部分を押す経路**(中心が手前の押せる子に覆われ、見えている部分を押すとき)も、撃つ点を同じく `/touchlands` に聞き、
  対象に届かず中心を含む別の要素(半分に開いたシートの枠)に届くと言い切れたら断る(`TapTargetGeometry.touchLandsOnCoverInstead`)

**SwiftUI の押せる範囲が文字の部分だけ**(`.plain` の Button に `.contentShape` が無い)の形は hitTest に出ないので、
別の注記で言う: `in-app activated the element at its activation point, which is not the centre of its frame that a
coordinate tap presses (activation point (44, 570), centre (201, 570))`(機械可読は `inapp-activation-point-off-centre`)。

- 対象は **UIView でない a11y 要素を activate で撃った回**で、アプリのフレームワークが **SwiftUI / UIKit** のときだけ
  (`AppUIFramework.activationPointMarksHitArea`)。RN の文字の要素は活性化の点が押せる範囲と無関係にずれるので言わない
- 言うのは「活性化の点を中心に枠へ収まる最大の範囲が、枠の中心に届かない」ときだけ(= 点が枠の外側 4 分の 1 にある)。
  閾値の定数は無い。少しずれるだけ(SwiftUI の Toggle は 1pt)では言わない
- 判定を変えない・撃ち直さないのは上と同じ

### `tap(入力欄)` → `type("文字列")`

**両方書ける**。どちらも同じところへ入る。

```swift
tap("#field"); type("abc")        // 伝統形。フォーカスを作ってから打つ
type("#field", "abc")             // セレクタ形。1コマンドで解決・フォーカス・入力
```

伝統形が Android で落ちることがあるため、**ツール側で吸収**する。
Android の入力欄は**容器**(Material の `TextInputLayout`)と**中身**(`TextInputEditText`)に
分かれ、**id は容器側に付くことが多い**。`#id` は容器に解決し、容器がタップを吸うと
**入力フォーカスは中身へ移らない** —— そこで `type`(ロケータ無し)は、
**焦点が立っていなければその欄を名指しして入れ直す**:

```
✅ type "abc"(typed into textField (the tree showed no focused field, so it went to the field touched last))
```

規律は3つ:
- **払うのはタップの直後と、直前の `type` / `clearInput` が欄を叩いた直後だけ**(間の `select` / `hideKeyboard` は数えない。木を1枚読んで焦点を確かめる)。自動フォーカスに任せる書き方や
  `pressEnter` で欄を移った直後の `type` は従来どおり読み足さない
- **推測しない**。入れる先は「叩いた要素そのもの(入力欄なら)」か「その中のただ1つの入力欄」だけ。
  容器の中に欄が2つ以上あるなら**何もしない**(どちらへ入れるべきかツールには言えない)
- **注記に残す**(`type-focus-recovered`)。これが増えている画面は、`#id` が容器を指している

**ロケータなしの `type` / `clearInput` / `pressEnter` は、Android で前面が起こしたアプリ(`launchApp` / `restartApp`)でなければ
注記 `ref-less-input-on-other-app` を付ける**(撃つ。断らない)。焦点の欄が別のアプリのものなら、そちらへ入った可能性がある
(Android の木は前面の窓のものなので、読み返しもその欄を読んで緑になる)。判定は MCP の `ft_type` / `ft_clear_input`(こちらは断る)と
共有の `PreFireGuard.refLessInputBlocked`。システムのダイアログ・前面を読めないとき・`home` / アプリ切替の後は付けない。
**通知シェード・ロック画面の下も拾う**(前面のアプリ名は下のアプリのままなので、シェードの窓の入力フォーカスを聞き、持っていればキーガードも聞く。MCP と同じ材料)。
通常の費用は前面のアプリ名を1回(dumpsys)とシェードの焦点の確認。断る形へ上げるかは、正しいシナリオ(openURL の先・リンクで開いたブラウザ)での率を見て決める

**それでも入らないとき**(欄が一意に決まらない等)はセレクタ形で書く ——
`type(sel, "文字列")` は解決・フォーカス・読み返しまで引き受ける。

**門は「焦点が無い」ではなく「焦点が叩いた要素の外にある」**(2026-09-11)。Android は容器を
叩いても前の欄の焦点を外さないので、「全体で焦点が無いときだけ救う」形だと `type` が前の欄へ
入って緑になった(F13)。**MCP の `ft_tap(ref)` → ref なし `ft_type` も同じ救済を通る**
(判定は `InputFocusRescue` を共有。一意に決まらなければ撃った上で警告し、どこへ入ったかを
名指しする)。**MCP の警告は焦点が叩く前からそこにあったときだけ**(`focusWasAlreadyThere`)—— 叩いた操作が焦点を
動かした先(検索ボタンが開いた検索欄など)は意図どおりなので警告しない(Google マップの「目的地を入力」で誤った警告が出ていた)。

**叩いた欄がキーボードで動いた回は、動いた後の位置で見る**(2026-12-25)。`#id` のある欄は id + 型で、無い欄は名前(ラベル・プレースホルダー)で引く(`InputFocusRescue.frameWithoutIdentifier`)。叩いた時点の枠のまま見ると、隙間なく並んだ欄ではその枠へ隣の欄が入り、`tap(欄)` → `type` が隣の欄へ打って緑になった(iPhone SE3 の WebView。画面は E2EY の A17)。名前で1つに決まらない欄(名前が無い・同じ名前が並ぶ)は、叩く前後で並びが変わっていれば入れ直さず、焦点のある欄へ打つ(焦点がどこにも無ければ失敗する)。`#id` も一意な名前も無い要素を叩いて、叩く前には無かった焦点が入力欄に立った回も同じ。

**叩いた欄へ1度打った後は、アプリが進めた先の焦点に従う**(2026-12-28。1文字ごとに次の欄へ移る暗証番号の画面で、`tap(欄1)` → `type("1")` → `type("2")` が欄1へ戻り、打ち終えた文字を消して緑になっていた。画面は E2EY の A18)。焦点を木に出さない構成(Compose・Flutter の iOS in-app)は、キーボードが出ていれば欄を名指さずに打つ(`clearInput()` も同じで、消えたかの読み返しはできず注記になる)。まだ打っていない回・焦点もキーボードも無い回は叩いた欄へ入れ直す(穴: 1文字打って焦点が移った直後に `hideKeyboard()` を挟むと、叩いた欄へ戻る。焦点を木に出さない構成でソフトキーボードも出ていない回も同じ)。判定は `InputFocusRescue.place`。

### 誰がどこまで面倒を見るか(割り込みに吸われた操作)

| 割り込みが出た時点 | 誰が扱うか |
|---|---|
| ステップの開始時に**もう出ている** | **ツール**(解決の前に閉じ、整定してから読み直す) |
| `suppressHandler { }` の中 | **シナリオ**(そう宣言したので閉じない) |
| **操作可能になるのを待っている間**・置き換えの `type` が欄を空にした後、打つ前に湧く | **ツール**(待ちの各周回で閉じる) |
| **対象が見つからず探し直している間**に湧く | **ツール**(再試行の各読みで閉じる。まだ撃っていないので撃ち直しの問題は無い) |
| 開始時の確認の後・**タップを撃つ直前**に湧き、ブリッジが**届けずに断った**(`system-alert-blocked`) | **ツール**(登録 `iosAlertHandler` があれば閉じて撃ち直す。登録が無ければ閉じずに落ちる) |
| 開始時の確認の後・**欄を指定しない `type` / `clearInput` / `pressEnter` が欄へ届く前**に湧き、Android のブリッジが**欄へ何も送らずに断った**(`input-not-sent`) | **ツール**(登録 `irregularHandler` があれば閉じて送り直す。無ければ閉じずに落ちる) |
| **操作を送ってから効果が出るまで**の間に湧く | **シナリオ**(下記) |

最後の1つだけがシナリオ側です。タップが着弾済みかどうかは観測から言えないので、
**ツールは撃ち直しません**(届いていた場合に二重実行になる)。規律は「**届いたか分からない操作は撃ち直さない・
届いていないと確定している操作は撃ち直してよい**」で、確定の根拠はブリッジが構造化した理由で返す断りだけ
(`stale-ref` / `clipped-out` / `system-alert-blocked` / `input-not-sent`。`clipped-out` は in-app の ref タップで、押す点が対象を切り取る祖先の描画域の外にあり、代わりに押せる見えている部分も無い回。撮り直して引き直す。`system-alert-blocked` が付くのは XCUITest ランナーの `/tap` だけ ——
入力・ダブルタップ・ドラッグは途中まで届いた可能性が残るので付けない。`input-not-sent` は、焦点の欄への入力で
Android のブリッジが欄の操作を一度も呼ばずに断ったときだけ付く。一度でも呼べば、受理されなくても付けない)。落ちたステップに
「吸われたかもしれない」注記が出るだけです。復帰(遷移を確かめて叩き直す等)は
**もう一度実行しても安全な操作にだけ**書くこと。

**`||` の連鎖は「先に書いたほうが勝つ」**(フォールバックは前が解決できなかったときだけ)。型だけの代替(`||.textField`)は
`exist` と `scroll:` 付きの探索では使わない(どの画面にもある型で「見つかった」になるため)。操作・値の確認・`notExist`・`ifCanSelect` では使う。
`#txtMailAddress||.textField[1]` は容器の id が引ける限り**常に容器**に解決するので、
中身を狙うなら `.textField[1]` を単独で書く。**注記が出るときはツールが解決先を名乗る**
(`resolved to #txtMailAddress (other)`)ので、どちらを掴んだかはそこで読める。

**`type` の中の `\n`**: **OS 既定の挙動**になる。iOS は Return キー押下として届くので、
複数行の欄なら改行が入り、単一行の欄なら確定アクション(検索・完了など)が発火する
= **どちらになるかはフィールドが決める**。Android も末尾の改行は Enter として送る(改行だけの `type("\n")` は分けずに文字として欄に書くので、Enter にならない)。**Android の文中の改行は文字として欄に書く**(`ACTION_SET_TEXT`。単一行の欄にも
改行が残りアクションは発火しない = 注記 `AndroidDriver.innerNewlineNote`。**pressEnter で分けて打つ対処は、ブリッジが焦点の欄を単一行と確かめた(`/type` の note の `singleLineFieldMarker`)ときだけ言う** —— 複数行の欄では改行が文字として入るのが正しい結果。iOS と揃える(Enter に分ける)のは複数行の欄の
改行と打鍵の読み返しを作り直す話なので据え置き)。
**確定アクションを撃つ意図なら `pressEnter()` を使う**(意図が読み手に伝わる。
`type("腕時計\n")` は「改行を入れたいのか送信したいのか」がコードから読めない)。
モード(inapp-boost / xcuitest)によって結果が変わることはない(docs/design/)。
**文中の改行を含む文は読み返さない**(XCUITest ランナー。値のある複数行の欄へ、焦点を取り戻して打ち足した回だけは値を見て、末尾より前に入っていれば失敗にする): 一発で送り、注記 "the text contains a newline in the middle, …
not read back" を返す(読み返していないことを黙らない)。改行ごとに区切って読み返す形にしないのは、Return ごとの待ちと焦点の
読み直しが /type の時間切れを超え、複数行の欄や焦点が移るフォームで誤った赤と遅さを生むため。各行を確かめたいなら
`type("a"); pressEnter(); type("b", replace: false)` と分けて書く(既定の置き換えのままだと「a」が消える)。
**Return キーを撃てなかったときは失敗する**(文字は入っている。Flutter で returnKey が
action を持たない欄など)—— 黙って「全部入った」にはしない。その場合は `pressEnter()` を分けて書く。

**マップ・キャンバス系の画面**(地図・画像ビューア・図面)は、この4つで操作する:
`swipeBy` でパン(斜め含む)・`pinchOut`/`pinchIn` でズーム・`doubleTap` でズームイン。
注意点は3つ:

- **ピンチの指の座標はホスト側 `FTCore.PinchGesture` の1箇所が OS ごとの規則で決め、
  in-app・XCUITest とも同じ座標を再生する**(2026-09-24 統一)。**iOS** は指を横に2本並べ
  (高さが幅の2倍を超える縦長の枠だけ縦)両端の 0.8 内側・両端で 20% 保持、**Android** は 45 度の対角線に、
  領域の短辺の 90% から幅を決めて中心に置く(最小 16px)。**XCUITest は非公開 API(`XCPointerEventPath`。座標ピンチ)で
  ホストの座標をそのまま送る** —— この API を持たない Xcode でだけ要素の枠のピンチへ縮退し、
  **縮退したことがステップの注記に出る**
- **iOS の対象を書かない `pinchOut()` / `pinchIn()` は画面中央の狭い範囲に効く**(画面全体ではない。
  Android は画面全体の枠を使う)。
  **指の2点が別々のものに載るとピンチにならない** —— 実測(2026-09-22・Apple マップ)では、
  画面全体のピンチだと下の指が検索カードに乗り、**縮小が地図のパンに化けた**(拡大は指が中央から
  開くので効く、という非対称があった)。そこで**両方の指が同じものに載る位置**を選んで撃つ。
  置けなければ半径を狭め、それでも駄目なら従来どおり画面全体で撃つ
- **iOS は Compose のダブルタップだけモードで成否が分かれる**(inapp-boost モードなら成立・`ios-xcuitest` では不成立。2026-09-24 に4 SUT で実測。
  ピンチは全フレームワークとも両モードで動く)。Android は全て問題ない:

  | iOS | SwiftUI / UIKit | Compose Multiplatform | Flutter | React Native |
  |---|---|---|---|---|
  | `swipeBy`(斜め含む) | ✅ | ✅ | ✅ | 未実測(想定: uikit 経路 = ✅) |
  | `doubleTap` | ✅ XCUITest | ✅ **in-app のみ** | ✅ | △ XCUITest(2回の独立したタッチは届くが、E2E-RN の PanResponder 判定では間欠。SUT の判定方式に固有) |
  | `pinchOut` / `pinchIn` | ✅ XCUITest | ✅ | ✅ | ✅ |
  | `gesture` | ✅ XCUITest | ✅ XCUITest | ✅ XCUITest | ✅ XCUITest |

  「in-app のみ」= **xcuitest モードと、開発署名でない実機では効かない**(どちらも
  XCUITest ブリッジしか経路が無い)。**MCP の画面操作は iOS では常に XCUITest なので、inapp-boost モードの挙動は、シナリオに書いて `ft_run_scenario` を `profile` 付きで回して確かめる**(DR-363)。理由は注入側の性質で、どちらも実測(2026-09-24)で確定している:
  - **XCUITest ランナーの `/doubletap` は非公開 API で2回の独立したタッチ(0.08秒ずつ・
    2回目は0.25秒後と指定。指が触れていない休みは再生で詰められ、アプリには1打目を離した直後に届く)を送る。直前のタッチから
    0.35秒以内なら、空くまで待ってから送る(続きの打に数えられるため。`DoubleTapSeparation`)**(XCTest の `doubleTap()` は1回のタッチに tapCount=2 が乗るだけで、
    RN の PanResponder には1タップにしか見えず Compose も2打目を捨てていた)。この形に変えた
    結果、Flutter はカウントし、RN は届くようになった(E2E-RN は JS の PanResponder が JS スレッドの時計で判定するので
    間欠的に取りこぼす = 8 回中 3 回。ネイティブの認識器を使うアプリには当てはまらない)。**Compose だけは間隔を 0.1秒・0.25秒のどちらで撃っても
    ダブルタップとして一度も数えない**(XCTest 合成の2タッチそのものを認識器が受理しない)。
    in-app は独自に2タップを合成して送るので、Compose でも inapp-boost モードなら発火する
  - **ピンチも同じ非公開 API でホストが決めた座標をそのまま送る**(前段落)。
    CMP・Flutter・RN とも対象指定・
    対象未指定のピンチが `ios-xcuitest` プロファイルで動く
  - 逆に **UIKit/SwiftUI は合成タッチを受け付けない**(`UIGestureRecognizer` が受理しない。
    in-app の `press`/`drag` が未対応なのと同じ機構)。in-app 側が 501 を返して XCUITest へ回す
- **倍率は指示どおりに出るとは限らない**。指を領域の外へは置けないので、極端な `scale` は
  「その領域で出せる最大」で頭打ちになる(2本指の間隔で決まるため)。**倍率そのものを検証するより、
  拡大/縮小が起きたことを検証する**方が SUT を跨いで安定する

## スクロール

| コマンド | 説明 |
|---|---|
| `scrollTo(sel, direction: .down, scrollFrame:, startMarginRatio:, endMarginRatio:, containerInference:, fastSwipe:, settle:, waitSeconds:, maxSwipes: 8)` | 要素が見つかるまでスクロール(見つかったら成功。タップはしない)。**Android で先頭側へ探す(`direction: .up` / 各コマンドの `scroll: .up`)最初の読みで、一覧が上端と申告し行が上から順に3行以上並ぶときは1本も払わずに止める**(払うと引っ張って更新が走る。反転チャットは行が降順で外れて払う。失敗文は `no swipe was sent`・足跡の `reason` は `declared-top`・待ち(`waitSeconds:`・exist 等の既定の待ち)が残る間は払わずに読み直す(`waitSeconds:` を書かない `scrollTo` は読み直さずに止める)。同じ軸に容器が複数の画面・間引かれた木・キーボードが出ている回・対象が木にある回・シートの上の帯を払う回は従来どおり払う。notExist の緑には申告だけに拠った旨の注記が付く。`searchStartsAtDeclaredTop`。DR-265)。**`maxSwipes:` は動いた距離で数える**: 1本で送る容器の長さに満たない移動しかしなかった払いは動いた割合だけ数える(下限は探索の刻みの比 0.5 = 払う本数は最大で上限の2倍。共通の id で移動量を測れない回・行が丸ごと入れ替わった回は1本。`ScrollSearchBudget.weight`。in-app の払いは慣性が無く容器の半分しか動かず、作成(MCP・XCUITest)で届いた探索が本番の inapp-boost で回数切れになった)。**`#` の無いラベルがどの要素とも一致せず、同じ文字の id の要素が画面にあるときは、払う前に「#… と書け」で失敗する**(払っても見つからないことが最初の画面で分かっている。`LocatorResolver.idWrittenAsLabelRefusal`。`scroll:` 付きの探索と MCP の `ft_scroll_to` も同じ)。**探すのは `direction:` の向きだけ**(DR-139): 送って端に着いても見つからなかったとき(と、`maxSwipes:` を使い切っても端に着かなかったとき。どちらも「順方向で中身が動いた」と木から言えるときだけ)、送りが行を飛び越した分を拾い直すため同じ容器を逆向きに細かく戻す(**逆走査**。ゆっくりしたドラッグ最大 8 本・**払った領域の中**が2本目以降のドラッグで動かなければ途中でやめる = 枠の外の地図・時計の変化と 4dp 未満の揺れは数えない(`ScrollMotionEvidence.heldStill`。DR-377)。MCP の応答と `mcp-rpc.log` の phases は、逆走査の所要を順方向と分けて出す。注記 `found by sweeping back after overshooting it`)。**逆走査は通り過ぎた根拠があるときだけ撃つ**(DR-337。飛び越しを観測した・前向きの読みで対象を木に見た・払いの後に前の読みの行が容器の中に2つ以上丸ごと残らなかった(同じだけ動いた行で数える。容器の外へ出ても木に残る行・押されて少しだけ動く見出しは数えない)か測れない読みの組があった。全部の読みの組で行が残り続けたら撃たず、失敗文に `it did not sweep back the opposite way` と逆向きの探索の案内を足す。戻したときだけ現れる物(隠れるバーの中)は拾わない。`ScrollRecoveryGeometry.reverseSweepWarranted`・足跡は `scroll-search-end` の `overlap` / `reverseSweep`)。**明示した `scrollFrame:` の部分木の外にだけ居る一致は、一覧の行として扱わない**(見つからなかった扱いで送り続け、失敗文の記録に `only outside scrollFrame` と残す)。**例外は iOS の XCUITest の木のページ番号の表示(型 `pageIndicator`)で、画面にただ1つなら、枠の外に居ても見つかったにする** = `scrollTo` で「3ページ目」になるまで送れる(`ScrollFrameResolution.searchMatch`。DR-377。in-app の木はこの型を出さない)。**`scrollFrame:` の無い縦の探索で1本の払いが前の読みと共通の行を残さないほど送った(飛び越した)ときは、以後の払いを比べている一覧の大きさで撃ち、逆走査の上限も順方向の払い1本につき4本(最小8本)へ広げる**(DR-263。実機の Flutter で払いが慣性で容器の1.5〜1.85倍流れ、途中の行に届かなかった)。**最初から端で1度も動かなかったときは逆走査しない** = 反対側は探さずに失敗する(文言 `the opposite direction was not searched`。`runScrollSearch` の guard)。**探索の始点の木が起こしたアプリでなく別のアプリのもの(設定が前面など)だったときも逆走査しない**(別のアプリの画面を動かさない。失敗文は `the search started with the screen owned by <別のアプリ>, not the app launched (<起こしたアプリ>)` と始点の事実を言い、「途中で持ち主が替わった」とは言わない。起こしていない = `launchApp` の前・システムのダイアログは対象外)。渡した `scrollFrame:` の容器が探索と別の軸にしか動かないと木から言えるときは、逆向きでなくその容器の軸(`.left / .right` 等)を案内する(`scrollFrameRunsOtherAxis`)。**`waitSeconds:` を明示したら、端に着いて中身が動かなくなっても、その秒数の間は端と確定せずに待つ**(読み込み中の一覧が後から伸びる形・末尾に「再試行」等が遅れて出る形。省略時は2周で打ち切る。**ただし `tap` など指で触る操作の `scroll:` の探索は、`waitSeconds:` を書かなくても、探索の中で中身が1度も動かなかったときだけ exist と同じ既定の待ち(5 秒)の間は待つ。動いた後に着いた端は待たない(下端で続きを読む一覧は `waitSeconds:` を書く)**(読み込み中の骨組みの一覧で tap だけが先に赤になり、同じ画面の exist が緑になる割れを避ける。緑の経路は遅くならない。DR-291))。数え始めは、1度も動いていなければ探索の開始、動いた後なら最初に端に着いた時刻(`endWaitStart`)。**待つ間は送らず木を読み直すだけで、`maxSwipes` を使わない**。**中身を1ミリも動かさなかった払い(木が変わらなかった周回の次の払い)も `maxSwipes` に数えない**(読み込み中の骨組みの間に撃った払いが回数を食い、読み込みの後に届かなかった。動かない周回が続けば従来どおり打ち切る。失敗文の払いの本数は数えなかった払いも含む)(上端で送ると引っ張って更新が走る。引っ張って読む一覧は待ちの前の端の送りで読み込みが始まる。中身が変われば「動いた」として探索を続ける)。同じ `step.timeout` の判定は `tap` / `exist` / `notExist` の `scroll:` の探索にも効く(`runScrollSearch` を共有)。見えている部分へ寄せる送り(見切れの寄せ)は、送っても木が2周続けて変わらなければやめる(キーボードの下・容器の外の対象で `maxSwipes` まで空振りしない)。本数を使い切った読みで対象が一覧の枠の外なら、近い間だけ寄せを最大8本足し、枠に入らなければ赤にする(`PastBudgetRecovery`。寄せても動かない対象と `notExist` は除く)。`containerInference:` は下記「容器の推測に依存する補正」参照。**XCUITest の木が可視域を大きさ 0 と申告し当たり判定も「触れない」対象は、見つかったにせず送り続ける**(`scroll:` 付きの操作・検証も同じ。`notExist` は除く) |
| `scrollDown(scrollFrame:, startMarginRatio:, endMarginRatio:, repeat: 1, settle:)` / `scrollUp` / `scrollRight` / `scrollLeft` | 1 画面ぶんスクロール(`repeat:` 回繰り返す)。**送りの後の木が別アプリのもので対象アプリのプロセスが居ない(`AppProcessGone`。照会できるのは Android)なら、残りを送らずに送った本数つきで赤**(failureKind は省く。`scrollFrame:` の枠が送りの途中で消えた回も、消えた理由がアプリの不在ならこの文)。送った後の前面が起こしたアプリでも対象アプリでもなければ注記 `scrolled-on-other-app`(Android。断らない = リンクで開いたブラウザを意図して送る形と区別できない。対象を持たないジェスチャ・`flick*`・`swipe`・`back()`・範囲なしの `waitForSettle` は注記 `acted-on-other-app` = `OtherAppInFront`。読みは足さないので座標の `tap` には付かない)。**最初の1本の前に木の静止を待つ**(`scrollFrame:` の枠を静止した木から取る。遷移の直後に古い枠を払わないため。flick と同じ・注記 `settled-before-gesture`)。**送った後の画面が送る前と1つも変わらなければ成功のまま注記 `scroll-moved-nothing`**(既に端か、`scrollFrame:` 無しの払いの始点が一覧の外 = 画面の比率で決まる。原因は名指さない。比べるのは木の完全一致 = 少しでも変われば立てない。`scrollFrame:` を書いた送りでは `scrollFrame:` を勧めない)。**Android のジェスチャーナビで払いの始点が画面下端のジェスチャ帯の中なら、枠の帯より上に見えている部分へ寄せる**(横は縦の中央・縦は始点を帯の上端の上へ。注記 `the swipe was moved above the Android bottom gesture band`)。**枠の全体が帯の中なら撃たずに失敗**(`ScrollSwipeInBottomGestureBand`)。`scrollTo` / `tap(..., scroll:)` の探索・`scrollToEdge`・`flick*(scrollFrame:)` も同じ(`StepExecutor.clearingBottomGestureBand`)。**Android で縦の払い・寄せのドラッグの始点がピッカーのホイール(型 `pickerWheel` = `NumberPicker`)の上なら、同じ高さでホイールの無い区間(送る容器と画面の交わりのうち、いちばん広い区間の中央。区間は指の幅 48dp 以上だけ = `PickerSwipeStart.minimumFreeSpanDp`)へ横にずらす**(ホイールが指を取り、ページは動かず値だけ黙って変わる。注記 `swipe-start-moved-off-picker`。同じ高さに足りる区間が無ければそのまま撃ち注記 `swipe-started-on-picker`。狙った枠(`scrollFrame:`)がホイールの内側ならずらさない。`scrollTo`・`tap(..., scroll:)` の探索と寄せ・`scrollToEdge`・`swipe`・`flick*` も同じ。判定は `PickerSwipeStart`。座標を指定する `swipePointToPoint` はずらさない)。**枠を上端・下端から覆う一覧の外の手前の層(シート等)の上で払いを始めない**(塗り順のある木だけ。`DragStartFrontLayer.visibleViewport`。子孫は `LocatorResolver.scopeDescendants` で引く = depth では一覧の直後のシートが子孫に見える)。**探索の失敗文は、最後の周で対象が木に居て中心が画面の外だった回は `element not brought onto the screen` で始め、枠と画面を添える**(木に居ない回は `element not found`)。**塗り順の無い木(iOS の SwiftUI)の `tap(..., scroll:)` 等の探索は、ブリッジが申告したモーダルの枠(`modalScope.frames`)に中心が入り横がその枠からはみ出す対象を、送れば離れる向きなら見つかったにしない**(`ModalCoverGeometry.modalScopeCovering`。シートの裏の行)。**前面のダイアログ・シートが送った後に消えていたら成功のまま注記 `modal-gone-after-scroll`**(DR-311。断らない・読みを足さない = 既に読んだ前後の木だけで比べる。`settle: false` では最後の送りの前の木で比べる(最後の1本で閉じた回は言わない)。因果は言わない = タイマーで消えた回と区別できない。判定は `FrontModalWatch`) |
| `scrollFrame:` / `startMarginRatio:` / `endMarginRatio:`(`scroll*` / `scrollToBottom` 等 / `scrollTo` の引数。`withScroll*` は `scrollFrame:` のみ取る) | **スクロールさせたい領域**をセレクタ式で指定する。**Android で、指定した領域がブリッジの申告(`scrollAxis`)で払う軸と別の軸にしか動かず、中に払う軸へ動きうる容器も無いときは、探索(`scrollTo`・`scroll:`)も送り(`scroll*`・MCP の `ft_swipe`)も1本も撃たずに失敗する**(`flick*`・`scrollToTop` 等の端送りも同じ。探索は対象を見ていない扱い = select も失敗・failureKind は省く。同じ指定が複数に当たるときは払う軸を申告する一致へ移る。DR-266。縦の払いは指が項目の上から出ず項目の click になる = 選択が残る。文言は「the scrollFrame … reports it scrolls only horizontally」・探索の失敗文は「no swipe was sent」。申告の無い容器(iOS)は従来どおり撃つ。`ContainerGeometry.declaresOnlyOtherAxis`)。**枠なしの払いの始点(ブリッジ既定の点)が、状態を変える操作(`stateActions` = expand / collapse / dismiss)を申告する要素(送れる一覧の中の要素は除く)の上なら、撃ったうえで「which reports it can expand / dismiss」と注記する**(暗幕が木に無い CMP のシートの取っ手。`ScrollStartCover.stateChangingElement`)。「前面の小さな窓の外から始めた」の注記は、ブリッジが申告した木の根の窓の枠(`activeWindowFrame`)の左右が両方とも・上下の少なくとも一方が画面の縁から離れているときだけ。**Android で `scrollFrame:` の無い探索の払いの始点(ブリッジ既定の点)が、探索の比べる一覧(画面中央を含む最小の送れる一覧)と別の縦の一覧(半分に開いたシートの中の一覧)の上に落ちるときは、比べる一覧のうちその一覧(とその上に積まれた幅いっぱいの層)より上の見えている帯から払い、帯の下の行は見つけたにしません。比べる一覧が端に着いたら既定の払いへ戻します**(対象がシートの中の先にある画面のため。逆の順はシートが全面まで伸びて背面を覆い切る)。**`scrollFrame:` を書かない探索で、セレクタのスコープ(`#shelf >> #item`)の最内の容器が払う軸に動く scrollable なら、その中を払う**(`withScrollRight(scrollFrame: "#shelf") { }` と同じ。容器が逆の軸にしか動かない・scrollable でない・木に無い・キーボード表示中・scrollable を申告しない木(iOS の in-app の CMP / Flutter)では今までどおりの既定の払い。注記は「the scope's container … scrolls along this axis」。`ScopeScrollFrame`)。例: `scrollTo("#row_40", scrollFrame: "#list_rows")`。**どれが容器かは MCP の `ft_snapshot` が行末に出す `scroll` 印**で分かる(2つ以上あるときは先頭でも名指しする。**指定が複数に当たると先頭を使うが、先頭がスクロールせず(印が無く重なる場所にも印のある要素が無い)ほかの一致に印があるときはその一致を使う** = `ScrollFrameResolution`。注記が何番目を使ったかを言う。**指した要素が印の無い行で、印のある容器がそれを収めているときは、その容器を払う**(行は中身と一緒に動き、払うたびに払う場所が細く・画面の外へずれる。`ScrollFrameResolution.enclosingScrollable` を MCP と共有・注記で言う)。ただし**印が無い = スクロールしない、ではない** —— Compose / Flutter は xcuitest モードでは申告できない(in-app は申告できる。**MCP の iOS は常に XCUITest なので、Compose / Flutter のアプリでは MCP からは印が出ない**))。**省略時は画面中央基準の全画面スワイプ**(マージン指定も無視)。**iOS の in-app ブリッジも同じく画面中央の下にあるスクロール容器だけを動かす**(画面の別の場所にあるカルーセル等は動かさない = XCUITest・Android と同じ結果)。**例外はソフトキーボードが出ている間だけ**: 全画面の固定比率で始点を作るとキーボード面に乗って何も動かないので(iPhone 13 実測: 始点 y=633 に対しキーボード上端 y=509)、`scrollTo` / `scroll*` / `scrollTo*Edge` はキーボードを除いた残りの画面を対象に始点・終点を作る(キーボードが無ければ従来どおり)。素の `swipe(.up)` / MCP の `ft_swipe` も同じ(キーボードが出ていれば残りの画面で振る)。`withScrollDown(scrollFrame:) { }` に渡すとブロック内の探索が継承する。**inapp-boost で指定が in-app の木に一致しないときは、払わずに赤にする前にアプリの XCUITest の木を1回照会し、解けて `isHittable` が真の容器ならその枠で払う**(DR-241・注記 `scroll-frame-resolved-via-xcuitest-tree`・`scrollFrameFromXCUITestTree`。解くのは払う前の読みだけで、払った後は毎回 XCUITest の木で引き直し(`scrollFrameGone`)、無い・押せなければ今までどおり払わずに赤)。**Compose / Flutter の in-app ブリッジは、指定した要素がスクロール容器(`ft_snapshot` の `scroll` 印。枠が一致する容器)のときだけ in-app で送る**(1回 = 1ページ。刻み幅は選べない)。**容器でない要素(固定ヘッダ等)を指定したときはXCUITest へ自動フォールバックする**(そのぶん遅い)。**スクロールできない領域を指定すると、スワイプは成功するが何も動かない** —— 気付けるようにステップへ注記が付く(`the specified scrollFrame is not scrollable`)。**指定した領域に払える余地が無い(画面の外・見えている部分が低すぎる・margin で潰れた)ときは、全画面へ落とさず1本も送らずに失敗する**(DR-386。`scrollFrame "…" … has no room to swipe in`。キーボードが隠しているだけ(画面の要素の一覧から消える回も)なら閉じて引き直し領域の中を払う。払う直前に閉じた回は、閉じた後の画面で対象を確かめてから軌跡を作る。`flick*`・`scrollTo*` の端送り・MCP の `scrollFrame` も同じ。iOS の Flutter を指で払う構成は、指の移動が 18pt 以下の低い領域も同じ扱い。送りの間に領域が半分未満へ縮んだら注記を付ける)。**半分開いたボトムシート(指定した容器が画面下端に接し、上端が画面の上 1/4 より下 = `SheetGeometry`)の中で、下へ送る探索が1度も動かずに止まったら、その容器の中で1回だけ容器の高さぶん速く払ってシートを広げてから探し直す**(探索の短く遅い送りはシートの伸び縮みに使われて戻ることがある。E2EY-CMP / E2EX-iOS の XCUITest。注記 `the sheet was expanded by a drag inside the scrollFrame first`。`SheetGeometry.sheetExpandDrag`)。**画面に1件も無い scrollFrame を指定すると、スワイプを1本も送らずに失敗する**(`scrollTo` の探索だけでなく `scroll*` / `scrollTo*Edge` 系 / `flick*` / `withScroll*` 配下の探索も同じ。**`select` も失敗する**(探索していないので、空要素を「無い」と読ませない)。黙って全画面スワイプへ退化するとカード上のボタンを発火させるため。探索中に容器が木から消えた場合も失敗になる。**型つきの指定(`.other#pager_main`)が解けず、同じ id の要素が別の型で木にあるときは、失敗文がその型と id での書き方を案内する**(型の呼び名は in-app の木と XCUITest の木で違う。型を無視して採りはしない = `scrollFrameTypeAdvice`))。**`flick*` の枠取りも `scroll*` と同じ注記を付ける**(複数一致・スクロールできない枠・払う軸と違う軸にしか動かない枠。型だけの指定が複数に当たり先頭が払う軸に動けないと申告するときは、払う軸を申告する一致へ移す = `ScrollFrameResolution.resolve(_:in:vertical:)`)。**`scrollFrame:` 無しの払い(`swipe` / `scrollUp` 等 / `scrollToTop` 等 / `scrollTo` の探索)は、始点(ブリッジ既定の点)が全面を覆う押せる要素(ボトムシートの暗幕)の上に落ちるとき、撃ったうえで注記する**(`the swipe started on <名指し> — a full-screen touchable; if a sheet or dialog was dismissed, name the list inside it with scrollFrame:`。押すとシートが閉じることがあるが、閉じる払いを意図した書き方もあるので断らない = `ScrollStartCover`・DR-249。中央に画面より小さい要素が1つでもあれば注記しない。Android だけが `clickable` を申告する)。**`scrollToTop` 等が払わずに木の申告だけで端と確定した回は、その旨を注記する**(木に居ない自前の折りたたみは申告に出ない)。**見切れの寄せを撃っても対象が容器の縁をはみ出したまま見つかった回は、はみ出し量を注記し、同じ対象への次の操作が失敗したらその文にも添える**(合否は変えない)。|
| `scrollToBottom(scrollFrame:, startMarginRatio:, endMarginRatio:, settle:, maxSwipes: 50)` / `scrollToTop` / `scrollToRightEdge` / `scrollToLeftEdge` | 端まで送る(**画面が変化しなくなるまで**。maxSwipes は暴走を止める上限で、上限で打ち切ったときはステップに注記が付く)。**iOS の in-app ブリッジは1回で端まで寄せる** —— 下記「端送りの速さはブリッジで決まる」。**前面のダイアログ・シートが送った後に消えていたら成功のまま注記 `modal-gone-after-scroll`**(DR-311。断らない・読みを足さない = 既に読んだ前後の木だけで比べる。`settle: false` の最後の送りは後の木が無いので言わない。因果は言わない = タイマーで消えた回と区別できない。判定は `FrontModalWatch`) |
| `withScrollDown { … }` / `withScrollUp` / `withScrollRight` / `withScrollLeft` | ブロック内の `tap` / `type` / `clearInput` / `select` / `exist` / `notExist` / `hold` / `findImage` / `existImage` / `setSliderValue` / `setPickerValue` を**すべてスクロール探索**にする(明示の `scroll:` があればそちらが優先。`setSliderValue` / `setPickerValue` は `scroll:` 引数を持たないので、探索するのはブロックの中だけ)。**`notExist` は意味が変わる** — 探索中に見つかった時点で失敗になる |
| `withoutScroll { … }` | 外側の `withScroll*` を打ち消し、ブロック内は現在画面だけで解決する |
| `withoutContainerInference { … }` | ブロック内のすべてのコマンドで、容器の推測に依存する補正を止める(下記) |
| `withoutFastSwipe { … }` | ブロック内のすべてのコマンドで、スワイプの高速化(ゆっくりのドラッグの短い形)を止める(`## スワイプの高速化`) |
| `scroll: .noScroll`(`tap` / `type` / `clearInput` / `select` / `exist` / `notExist` / `hold` / `findImage` / `existImage`) | `withScroll*` の中でも**この 1 コマンドだけ**スクロールしない(現在画面だけで解決する)。**引数を省くのとは別** —— 省略は「ブロックの文脈に従う」。**触る操作(`tap` / `type` / `clearInput` / `hold`)は、容器の外と報告された対象を引き戻す払いも送らず**、外のままなら押さずに失敗する(`… scroll: .noScroll sends no swipe, so it was not brought back into the container (nothing was touched)`。省略した操作は従来どおり引き戻してから押す。明示は `FlowStep.noScroll` で運ぶ = 向きは省略と同じ nil に畳まれる。`ft_batch` も同じ。DR-332)。`*WithoutScroll` という関数は置いていない(書くとコンパイルエラーがこの書き方を指す) |
| `findImage(label, threshold:aspectRatioTolerance:waitSeconds:scroll:maxSwipes:)`  | **画像で要素を掴む**(`Sources/FTCore/FindImage.swift`)。テンプレートは DefaultClassifier の見本(ラベルが `label` で**終わる**フォルダ・自 OS の `@i`/`@a` を先に試す)。a11y 要素を枠で切り出し、見本と**アスペクト比が許容幅に入る**要素だけを近い順に Vision の画像特徴量の距離で比べ、最も近い1件が `threshold`(既定 0.15)以下なら掴む。超えたらその1件を DefaultClassifier に掛け、短いラベルが一致し、**かつ**確信度が `threshold` 以下かそのラベルの見本のどれかとの距離が `threshold` 以下なら掴む(ラベル一致だけでは採らない = 分類器は見本のどれかのラベルを必ず答えるので、無関係な画像にも探しているラベルを返しうる。`StepExecutor.classificationConfirmed`)。**見つからなくても失敗せず空要素**(`select` と同じ)。**`waitSeconds` の既定は 0**(今の画面を1回だけ見る・実行プロファイルの defaultTimeout に従わない。`FindImage.defaultWaitSeconds`。待つのは `existImage` の側)。画像の名前が空・空白・`[` `]` だけ(`existImage` / `findImages` / `imageIs` も同じ = 引数の誤り)・テンプレートが無い・許容幅が 0 < t ≤ 0.5 の外・scrollFrame 不解決・**Vision の縮退**(照合1回につき一様な白の特徴量を1つ作り、見本との距離が 0 なら「何も見分けられない」として失敗。2026-09-19 に3 SUT の別プロセスで同時に全候補が距離 0 になり最初の候補を叩いた。`FindImage.isDegenerate`)だけ失敗(**半端な異常**も同じ扱い: 照合のたびに見本を取り直し、控えと距離 0.0001 を超えてずれたら失敗。健全なら 4 機 1,200 回とも距離 0 = `FindImage.isConsistent`。所要は照合1回につき特徴量1枚ぶん増える)。**絵が木に追いついていなければ照合しない**(前の可視性検証が控えた絵と木に対して「木は変わったのに絵が同じ」か、前に古いと判定した絵と同じ = `FindImage.MatchError.staleScreenshot`・注記 `stale-screenshot`・`FindImage.staleRetryDelays` = 0.5/1/2/4 秒待って撮り直し、**尽きたら失敗にせず最新の絵で照合する** = 検知は照合を赤にしない。遷移前の絵で照合すると 0 件になる実測。**控えが無い = 前に可視性検証が1度も走っていない場面は拾えない**)。**スクショのアプリの領域(ステータスバーと下端の帯を除く)が一色なら照合しない**(黒でも白でも。`BlankFrameDetector.isUnjudgeable`。比べると全候補が似ていない = 見つからない = `isEmpty` の否定が誤った緑。`FindImage.MatchError.blankScreenshot`・注記 `blank-screenshot-retaken`・下と同じ列で待って撮り直す)。**どちらの異常も検知したら待って走査ごとやり直す**(`FindImage.anomalyRetryDelays` = 0.5/1/2/4/8 秒・計 15.5 秒。待ちは `DeadlineExclusion` で締め切りから差し引き、注記 `vision-anomaly-retried`。撮り直しはするがデバイスへの操作は撃たない。尽きたら `FindImage.PersistentAnomaly` = 元の文言 + 待った回数と秒で失敗。実測: 異常はプロセスで最初の照合でだけ起き、30 件中 28 件が 9.2 秒以内に戻った。CPU で計算させる案は異常が増えて所要 2.5〜3 倍で不採用 —— 根拠は定数の doc。**シナリオ開始時に特徴量の暖機を裏で回す**(`FindImage.prewarmIfNeeded` = 見本を持つプロジェクトだけ・健全な値が返るまで 0.5 秒おき・上限 60 秒・シナリオは待たない。OCR の暖機とは別のモデル・装置 = ANE)ので、待って測り直すのは暖機より先に照合した回だけになる(同じ条件で 30/40 → 2/40))。記録の括弧書きに距離(見つからなければ最も近い距離)と比べた候補数が出る。**文字だけが違う同じ形の行は距離 0.08〜0.15 で並び既定の閾値では取り違える**(`threshold` を絞る。E2E-iOS 20 の S0030)。所要は PT-3.30。`lastElement` を差し替える |
| `existImage(label, threshold:aspectRatioTolerance:waitSeconds:scroll:maxSwipes:)`  | **画像が画面にあることの検証**。**探索は `findImage` と同じ1本**(`StepExecutor.executeFindImage`)で、違いは**見つからなければ失敗**(`failureKind` = `not-found`)することと、**`waitSeconds` の既定が実行プロファイルの defaultTimeout**(`exist` と同じ。出るまで撮り直す。`scroll:` 指定時は位置ごとに1回)であることだけ。失敗の文言に最も近かった距離と閾値が出て、判定に使ったスクリーンショットをレポートのステップ行に添える(`StepOutcome.evidenceImage`)。アサーションとして数える(`FlowStep.isVerification`)。見つけた要素を返し `lastElement` を差し替える。**文言の距離は撮り直し・スクロールの全周回の最小**で、添えるスクリーンショットは最後の1枚。スクリーンショットが画像として読めなかったときは `the screenshot could not be read` と言い分ける(「似た形の要素が無い」と混ぜない)。**待っている間は間隔を倍々に広げながら照合を繰り返す**(`PollBackoff` = 0.1 秒から最大 1 秒。既定の 5 秒で 7 回ほど。1回 = スクリーンショット + 候補数ぶんの特徴量。PT-3.30)。`scroll: .noScroll` なら `withScroll*` の中でも送らない |
| `findImages(label, threshold:aspectRatioTolerance:)` | `threshold` 未満(`nil` = 絞らない)を距離の小さい順に `[FTElement]` で返す。ラベルの見本を全部使い、同じ要素は距離の小さいほうで1つに畳む・**待たない・スクロールしない**。`lastElement` は差し替えない |
| `element.tap(holdSeconds:, maxGestureSeconds:, settle:)` | 掴んだ要素をタップ。**findImage / findImages で掴んだ要素は見つけた枠(画面に見えている部分)の中心を座標で叩く**(セレクタで引き直さない)・空の画像要素は失敗。それ以外は `tap(sel)` と同じ(秒数の上限も既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで同じ) |

**スクロールの指定は `scroll:` だけ**です(DR-30)。`tap` / `type` / `clearInput` / `hold` / `select` /
`exist` / `notExist` / `findImage` / `existImage` の `scroll:` に、向き(`.down` / `.up` / `.right` / `.left`)か
`.noScroll`(`withScroll*` の中でも**この1コマンドだけ送らない**)を渡します。省略すると、ブロックの文脈に従います
(文脈も無ければ現在画面だけ)。型は `FTScrollOption` で、`scrollTo(direction:)` や `withScroll*` が取る
`FTScrollDirection` とは別の型です(向きを取る側に `.noScroll` は書けません)。
**関数名でスクロールを指定する別名(`tapWithScrollDown` / `existWithScrollUp` / `selectWithScrollLeft` /
`findImageWithScrollDown` / `tapWithoutScroll` など)は1つも置いていません。** 他のツールの名前を書いても、
コンパイルエラーが正しい書き方を指します(`tapWithScrollDown(sel)` → `Write tap(selector, scroll: .down) instead`)。
`selectWithoutScroll` は置いていません(同じくコンパイルエラーが書き方を指します)。

レポートに出る注記(**失敗ではなく観測**。読み方):

| 注記 | 意味 | 気にするべきか |
|---|---|---|
| `stopped at the limit of N (may not have reached the edge yet)` | `maxSwipes` で打ち切った = 端に着いたとは限らない | **する**。`maxSwipes` を増やすか、そもそも端に着けない画面かを疑う |
| `the screen did not settle (poll limit)` | スワイプの後、基本の待ち(600ms。減速が続く間は最大 2.4 秒)を過ぎても画面の動きが止まらなかった(慣性が長い等)。操作自体は送られている | 通常は不要。**同じ箇所で毎回出るなら**、静止前の座標でタップして flake る余地があるので調べる価値がある |
| `fell back to XCUITest` | in-app ブリッジで実行できず XCUITest ブリッジへフォールバックした(1回あたり数百 ms 遅い) | 通常は不要。多発するなら実行プロファイルの iOS のモード(`iosMode`)を見直す |

### 端送りの速さはブリッジで決まる

`scrollToBottom` 等は「1本振る → 木を読んで動きが止まったか見る」の繰り返しで、
**1ページ進むごとの往復**が所要になる。長文(利用規約・長い規程)ではここがページ数に比例する。
**1ページで進む量と、そもそも往復が要るかはブリッジで違う**:

| ブリッジ | 1回の送り | 長文の所要 |
|---|---|---|
| iOS in-app(UIKit/SwiftUI・WebView) | **端まで一度に寄せる**(`contentOffset` を直接動かす経路で、ジェスチャも慣性も無いため刻む理由が無い) | **文書の長さに依存しない**(実測: 40 行リストの `scrollToTop` が 2.0s → 0.8s) |
| Android の WebView | **CDP でページを一発で飛ばす**(スワイプを撃たない。使えなければジェスチャへ落ちる) | **文書の長さに依存しない**(実測: 6.1s → 2.3s。残りはスクロールではなく端の判定) |
| iOS in-app(Compose / Flutter) | 1回 = 1ページ(UIAccessibility の scroll。刻み幅を選べない API)。枠を指定した `scrollToBottom(scrollFrame:)` は、「もう端」と答えたら(Flutter)、そこから先を XCUITest のスワイプで確かめる(本当に端なら最大2本。注記 `fell back to XCUITest`) | ページ数に比例 |
| iOS XCUITest ブリッジ | 実スワイプ(velocity 1500 のフリング。約 1.1 画面) | ページ数に比例 |
| Android(ネイティブ) | 実スワイプ(中央→端の強いストローク。約 1.2 画面) | ページ数に比例。**`maxSwipes` の既定 50 で届かない文書もある**(その場合は上限打ち切りの注記が出る) |

**端と確定するのは、画面が最後に動いてから 1.0 秒経った後**(`StepExecutor.edgeClaimGraceAfterMove`)。**一度も動いていないときはステップの開始から数える**
(開いた直後の骨組み・再試行直後の「読み込み中」の末尾を、払っても動かないまま端と確定して ✅ にしない。DR-321。猶予の間に木が変われば続けて払う。
骨組みが猶予より長く居座る画面は端と確定する = `waitSeconds:` を書くか読み込みの完了を待つ)。
一度で端へ寄せる経路(上の2行)は本当の端に着いたときに最大 1.0 秒払う(実スワイプは1本で1秒近くかかるので
ふつう払わない)。端へ飛ぶと続きを**窓の外に非同期で描き足す**リスト(RN の `FlatList`: 描き足しまで実測
0.4〜0.7 秒)で、描き足す前の「余地が無い」を端と読んで途中で止まらないため。in-app ブリッジは端送りで
`contentOffset` を動かしたら `atEdge: false` を返す(飛ぶたびにセルが同じ座標に並ぶと、木の署名では
動いたと読めない)。**Compose / Flutter の AX の scroll は返さない**(Compose は端でも受理する)。

**iOS の XCUITest ブリッジ(と in-app の Compose / Flutter の送り)は端を申告しない**ので、端は「木が2回続けて変わらない」で
しか確定できず、確かめの全力の送りが上端で**引っ張って更新**を走らせていた(上端に着いた送りでは走らず、着いた後の1本ごとに
1回 = 実測)。そこで **`scrollToTop` だけ・送りが本物の指の動きだったとき(XCUITest で撃った送り)だけ**、送りの後に**動いた中身の先頭が動かない枠の縁に揃った**か、**基準(指の移動量か1本前の送りが動かした量)より動かなかった**
ときは、確かめを **30pt・1 秒の短くゆっくりしたドラッグ**で撃つ(`FTCore.EdgeProbe`。引っ張りの閾値より短く、タッチの遊びより
長い。始点は直前の送りで中身と一緒に動いた行の上 = スクロールが引き取るのでタップにならない。動かない押せる要素
(浮動ボタン・送りの途中で現れた吹き出し)の上には始点も終点も置かず、置けなければ全力の送りのまま。先頭が枠いっぱいの一覧 = 1ページずつ吸着する形では
揃いを読まない)。下端・横の端は全力の送りのまま(横のページャは短いドラッグを離すと元のページへ戻り、途中を端と誤る)。
端の確定は今までどおり署名の不変だけで、端でなければ短いドラッグで中身が動いて全力の送りへ戻る(損は時間だけ)。
注記 `edge-probed-gently` と、ステップの説明に `confirmed the edge with N short drag(s) …`。行に `#id` が無い一覧と、1本で端に着く短い一覧のうち揃わないものでは
切り替えられず従来どおり(更新が1回余分に走りうる)。**iOS だけ**(距離は pt。Android は容器が送れる向きを申告する)。
**inapp-boost モードの in-app の送り(Compose / Flutter のアクセシビリティの scroll)では使わない** —— 端で撃っても引っ張りにならない
送りなので、確かめを本物の短いドラッグに替えると逆に引っ張って更新を走らせる(実測)

実ジェスチャのブリッジで長文を送るときは `maxSwipes` を上げる。**`flick*` を並べて速くしようとしない** ——
flick は**ジェスチャそのものが目的**のコマンドで端の判定を持たない(着いたかどうかは自分で確かめることになる)。

```swift
tap("設定", scroll: .down)          // 折り返しの下にある項目を探索してからタップ
withScrollDown {
    tap("#row_40")                  // ブロック内は書かなくても探索される
    exist("#header", scroll: .noScroll)   // 固定ヘッダは現在画面で確認
}
```

**縦の探索(`scroll: .down` 等)で、縦の窓に収まり横の棚の端でだけ見切れた対象は、縦に寄せず見つかったにする**(横の送りでしか直らず、縦に寄せると窓の外へ追い出して赤になる)。中心が棚の外へ落ちていても、見えている幅が床(`minimumVisibleTapExtent` 8pt を木の単位へ換算)以上なら同じ(続く操作は素の `tap` と同じく見えている部分を押す。注記 `clipRecoveryUnresolved` が横へ送る書き方を言う)。**中心が棚の外へ落ちている形が効くのは tap と scrollTo 等だけ**で、検証(`exist` 等)と frame の中心を撃つ操作(長押し・`doubleTap` 等)の探索ではその形を従来どおり縦に寄せる(見つかったにすると、後の可視性の確認が「画面の外」と言い、中心を撃つ操作は撃つ前に断るため。失敗文の注記が横へ送る書き方を言う。DR-278)。**中心が棚の中の形でも、`exist` 等の検証はテキストの可視性検証を変えない** —— 文字の大半が棚で切れていれば tap は当たって緑・exist は赤と割れる(判定軸が別 = 当たるか / 読めるか。DR-293)。縦の探索が「見つからない」で終わったとき、木に横の棚があれば失敗文が棚へ横に送る形(`withScrollRight(scrollFrame: <棚>)`)も案内する(覆い・前面を離れた・横の探索・別の軸の容器を渡した回は言わない)。

### 容器の推測に依存する補正

`tap`/`scrollTo` などの座標解決は、見切れ判定・掴み直し・救済ドラッグ・見えている部分を撃つ座標補正・
壊れた座標の候補除外といった「容器の推測」に依存する補正を行う。**既定で有効**だが、想定外の画面構成
(独自のスクロールコンテナ実装など)で補正が裏目に出るときだけ切れる。4つの単位から切る範囲を選べる:

| 単位 | 方法 |
|---|---|
| run 全体(**最上位の殺しスイッチ**) | 環境変数 `FT_CONTAINER_INFERENCE=off`。これを立てると下の3つは全部無視して無効 |
| 1 コマンド | `tap(sel, containerInference: false)` / `scrollTo(sel, containerInference: false)` |
| ブロック | `withoutContainerInference { … }`(`tap`/`exist`/`select` など全コマンドに効く) |
| 実行プロファイル全体 | 実行プロファイルの `containerInference: false`(VSCode 拡張のプロファイルタブからも設定できる) |

環境変数を除けば、明示引数 > ブロックの文脈 > 実行プロファイルの既定 の順。

## スワイプの高速化

探索の寄せ・逆走査などの**ゆっくりのドラッグ**(慣性を残さずに終える形。`RestingDrag`)は、既定でフレームワークと OS ごとの短い形で撃つ
(PT-22 の実測で慣性 0・移動量は従来の形と同等。減速の区間と最後の止まりを無くし、速い区間 Compose 0.2 秒・Flutter / RN / SwiftUI / View/XML 0.3 秒の後に、
遅い尾 iOS 10pt を 60pt/s・Android 40px を 120px/s。ドラッグ1本は約 0.4〜0.6 秒短くなる。UIKit とフレームワークを判定できないアプリは従来の形 = DR-348)。

| 単位 | 方法 |
|---|---|
| 実行プロファイル全体 | 実行プロファイルの `fastSwipe`(既定 true。VSCode 拡張では「スワイプを高速化する」)。**false のときは常に無効**で、下の2つで有効には戻せない |
| 1 コマンド | `tap(sel, fastSwipe: false)` / `scrollTo(sel, fastSwipe: false)` |
| ブロック | `withoutFastSwipe { … }` |

プロファイルが true のときだけ、コマンド・ブロックで**切る**ことができる(`containerInference` と違い、コマンド側の `true` で上書きはできない)。

## フリック

コマンド名は `flick*`。**画面(または `scrollFrame`)基点の8方向**。`scroll*` は
コンテンツ基準(要素が見つかるまで探索)なのに対し、flick は**指を1回速く動かすだけ**の生ジェスチャで、
低レベル実装は `swipe`/`scroll*` と同じ(等速の1ストローク)だが既定の `durationSeconds`/
`intervalSeconds` が短い。

| コマンド | 説明 |
|---|---|
| `flickCenterToTop/Bottom/Left/Right(scrollFrame:, durationSeconds: 0.25, maxGestureSeconds:, repeat: 1, intervalSeconds: 0.3, settle:)` | 画面(または `scrollFrame`)の中央を起点に4方向へ払う。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き。**前面のダイアログ・シートが送った後に消えていたら成功のまま注記 `modal-gone-after-scroll`**(DR-311。断らない・読みを足さない = 既に読んだ前後の木だけで比べる。`settle: false` の最後の送りは後の木が無いので言わない。因果は言わない = タイマーで消えた回と区別できない。判定は `FrontModalWatch`) |
| `flickLeftToRight/RightToLeft(scrollFrame:, startMarginRatio:, durationSeconds: 0.25, maxGestureSeconds:, repeat: 1, intervalSeconds: 0.3, settle:)` | 端から端へ横方向。`startMarginRatio` 省略時は `scrollRight` 等と同じ既定(実測値 0.2)。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き。**払う軸に送れない枠には注記 `the specified scrollFrame scrolls … only`**(iOS の inapp-boost で型だけの指定を XCUITest の木で解いた枠も、in-app の木の同じ枠の容器の広さで言う) |
| `flickBottomToTop/TopToBottom(scrollFrame:, startMarginRatio:, durationSeconds: 0.25, maxGestureSeconds:, repeat: 1, intervalSeconds: 0.3, settle:)` | 端から端へ縦方向。始点は画面(または `scrollFrame`)の下端・右端の座標に `startMarginRatio` を掛けた点(左→右・右→左も同じ)で、**その点が `scrollFrame` の外に出るとき(画面の途中から始まる一覧)は、同じ比率を `scrollFrame` に当てた点から払う**(縁ちょうどに指を置くと一覧に当たらず1px も動かないまま ✅ だった)。`durationSeconds` の上限は既定 10 秒・`maxGestureSeconds:` で最大 60 秒まで上書き。**枠は静止した木から取る**(撃つ前に `settledSignature`。画面遷移の直後に1枚だけ撮った木の枠を撃つと、動いている最中か古い枠へ指を置いてリストが動かなかった = Android の CMP / Flutter / RN で間欠。待っている間に動いた回は注記 `settled-before-gesture`。swipe・scrollDown 等も同じ) |

- `scrollableElement` 引数は無い(`scrollFrame` のセレクタ式で足りる)

### 失敗時の絵に secure 入力のキーボードが写らない(`screenshot-omits-secure-keyboard`)

失敗時の木でキーボードが出ていて焦点が `secureTextField` のとき、OS は secure 入力の間キーボードとパスワードの中身を撮影から除くので、失敗時のスクリーンショットには写らない(木は出ていると答える)。事実だけを言い、判定は変えない。**ステップの `notes` ではなく失敗の記録(レポートの絵の直前・実行ログ)に載る** —— 絵は失敗したステップの記録の後に撮るため。`clearAppData` / `removeApp` / `terminateApp` の後の失敗は、3つとも「このシナリオが止めた」と言い、クラッシュの容疑(`failureAppProcess`)を記録しない(`FTDriveCore.stoppingCommands`)。

### Android の WebView はスクリーンショットに写らないことがある

**端末のキャプチャが WebView の層を落とす**ことがある(2026-08-20 に自前 SUT で再現。
木には WebView の全要素が実座標で載っているのに、ブリッジの `UiAutomation.takeScreenshot`・
`adb exec-out screencap`・エミュレータの gRPC の**3経路とも同じ空白**を返した)。
**撮り方を替えても直らない**ので、その場合だけ **CDP(`Page.captureScreenshot`)から撮った
ページ画像を、空白の領域へ貼って1枚に合成**する。

- 発動するのは「画面の 45% 以上が1色の帯になっている」ときだけ。木に `webView` ノードがあれば、さらにその矩形の 9 割以上が1色(写っていない形)のときに限る。写っている WebView には貼らない
  (実測: 写っている画面 0.23s / 補完した画面 1.1〜2.2s / 帯のない通常画面 +0.1s)
- **貼る位置は木の `webView` ノード**(あれば)。無いときだけ画像から拾った帯を使い、
  **縦横比がほぼ一致するときに限って**貼る —— アプリの chrome ごと写らず画面全体が1色になる
  端末では、帯だけで決めるとナビゲーションバーの上にページを重ねてしまう
- **WebView の devtools ソケットが開いていないと補えない**。開くのは、システムが debuggable
  (Google APIs のエミュレータ・userdebug イメージ)・アプリが debuggable(debug ビルド)・アプリ自身が
  `WebView.setWebContentsDebuggingEnabled(true)` を呼んでいる、のどれかのとき(DOM の読み取りと同じソケット)。
  補えなかったときは、確かめ方(`adb shell cat /proc/net/unix | grep devtools_remote`)
  ごと警告を出す(serial ごとに1回。木に `webView` ノードが無く、ソケットも無いか取得が空だった回は出さない =
  `WebViewShotComposite.warrantsBlankCaptureWarning`)
- 殺しスイッチは `FT_WEBVIEW_DOM=off`(DOM 読みと同じ口)
- **写らないのは間欠的**: 同じ画面でもアプリを起動し直すと写ることがある。到達確認は
  スクリーンショットではなく木のアサーション(`exist` / `notExist`)で書くのが確実

### 縁の帯に潜った対象

スクロール内容の下端が**タブバーや固定フッタの下に潜る**画面があります(実アプリで頻出。
背の高い端末では余白に収まり、小さい端末でだけ露見します)。この形をそのまま撃つと
タップは帯のほうに当たり、失敗は数ステップ後の無関係な場所に出ます。

`tap` は**撃つ前に容器を送って外そうとします**(中心がまだ覆われていて画面が動いている限り、最大3回)。外せたらそのまま対象を撃ち、
ステップの注記に `scrolled the container to bring the target out from under <要素>` が残ります。
**外せないと分かる形では送りません**(下の「外せなかったとき」へ進みます):

- 覆いが操作可能でない(暗幕・装飾)
- 覆いが容器の半分以上を占める(全画面のモーダル)
- 覆いが容器の中心線を跨ぐ(中央のダイアログ。どちらへ送っても外れない)

**ソフトキーボードには下の2つを当てません**(キーボードは常に画面の下から出るので、容器のうちキーボードより上の部分で
送ります)。キーボードが容器の半分より高い背の低い画面でも送って外します(`type` / `clearInput` も同じ。外せなければ
上の表の「ソフトキーボードの下の対象」の手順で閉じます)。

**この節の「覆い」を使う挙動(覆いを外す送り・見えている部分を押す・薄ければ断る・別の一致へ替える・1回の送りで外せない覆い・縁のバー)は、
木の塗り順が本物のときだけ働きます**(`PaintOrder.isReal`: iOS は木の全要素が `z` を持つ = in-app の UIKit・RN、Android は
フレームワークが分かっていて自前描画でない = View・RN)。塗り順の無い木(SwiftUI・Compose・Flutter・iOS の xcuitest モード・MCP の iOS)では
手前を推測せず中心を撃ち(注記は出る)、**後続のステップが赤になったときだけ**、直前の触る操作に覆いの疑い(木の順の覆い・別の層の覆いを
照会で確かめられなかった・in-app の当たり判定のずれ・容器の縁に貼り付いた見出し = `pinnedBandCovering`)があればその覆いを名指して直し方を言います(`coveredTouchHint`・注記のコード
`covered-touch-before-failure`)。重なりは画面の大きさで変わり書く時点では避けられないので、直すのは出たデバイスを見た利用者です。
キーボード・別ウィンドウの覆い(ブリッジの申告)と、外側の一覧に切り取られた形(容器の窓の幾何)はこの条件の外です。

**例外: iOS の塗り順の無い木(SwiftUI・Compose・Flutter・xcuitest モード)の容器の縁に貼り付いた見出し**(`pinnedBandCovering`)は、
その帯の文字が対象の枠に描かれていると画素で読めたとき(撃つ前の確かめと同じ OCR の読み `coverDrawnOver`。OCR の段を切った設定では読まない)だけ、
撃つ前に容器を送って帯の外へ出します(`liftCoveredTarget` の `pinned-band-drawn`。注記は上と同じ)。読めなければ従来どおり(撃つ段の確かめが断るか押す)。

**例外: Android の Flutter(デバッグビルドでアプリの VM サービスが答えるとき)**は、木で手前と言えない組でもアプリが答えた塗り順(DR-235)で手前と分かった覆いが
対象の中心にあれば、撃つ前に容器を送って外し(注記は上と同じ `scrolled the container to bring the target out from under <要素>`)、
外せなければ**中心を撃たずに断ります**(`its centre is covered by <要素>, which the app reports is drawn in front of it`。DR-262)。
同じ段落の折り返した文字の片(2行の外接矩形が1行に収まるリンクの中心を含むだけ)は、アプリの答えで手前でも覆いに数えません(段落は字の位置で当たりを決める。DR-235)。
覆いに数えるのは押せる要素と、押せる要素(シートの本体など)に包まれた文字です。包まれていない文字はタッチを奥へ通しうるので数えません。
対象の中心に対象の外のスクロールする一覧(シートの一覧など)があり、アプリがそれを手前と答えたときも覆いに数えます(一覧は自分の範囲のタッチを奥へ通さない = シートの題名と行の間の空いた帯も含む。名指しは同じ枠の id つきの入れ物)。
効くのは座標で触る操作(tap・doubleTap・長押し・ドラッグの始点・ピンチ・swipeBy・gesture)だけで、clearInput・type は対象外です。見えている部分を選んで押す段はありません。

**外せなかったとき**(送らない形・送っても中心が覆われたまま)は、**中心を撃ちません** —— 撃つと手前の要素
(タブ等)に当たって別の画面へ遷移するためです。対象の枠(画面と容器で切った範囲)から手前に描かれた押せる覆いを全部除いた残り(対象を丸ごと包む相手は除かない。塗り順が本物で両方に `z` があり、対象の祖先でなければ除く)のうち、
幅・高さとも床(`minimumVisibleTapExtent` = 8pt / Android は 8dp を px へ換算)以上で最大の部分の中心を押し、注記
`touched the part of the target not covered by <要素>` を残します。残りが床に届かなければ**何も押さずに失敗**にします
(文言 `did not touch <sel>: its centre is covered by <覆い>, and only N of the target is left uncovered by what is in front of it (the minimum is M, in the snapshot's units), so a touch would land on <覆い> (nothing was touched). …`)。長押し・`doubleTap`・`holdStart`・
ドラッグの始点も同じ判定(`TapTargetGeometry.coveredTouch`)。中心が容器の外に落ちる要素は、先に「容器の中の見えている部分」
を押す既存の扱いが決めます。救済の払いの後も枠が容器の窓と全く交わらない(見えている幅・長さが 0)対象は、探索の軸の向き・直交する向きのどちらに外れていても**押さずに失敗**にします(文言 `did not touch <sel>: … outside the visible window of its scroll container … so none of it is drawn on the screen (nothing was touched)`。窓の外は描かれない = 人には押せない。in-app ブリッジの ref のタップは窓の外の要素も発火させるが、それで ✅ にしない)。塗り順が本物の木では、対象と**枠がぴったり同じ**で手前に描かれた押せる別の要素(シートが伸びて裏の行と同じ位置に並んだキューの行)も覆いに数えます(対象が入力欄のときは数えない = 同じ枠の手前の受け手が欄へタッチを渡す作り)。**次の3形は従来どおり警告して中心を撃ちます**: 覆い(中心の最前面)が押せる型でない(背景・装飾・行の文字。Android はブリッジが押せると申告した覆い(`clickable`。クリックを付けた TextView の行)を押せる覆いとして扱う。中心を撃っても別の部品は押さない。見出しの容器が中の文字を覆うと読む塗り順の推測違いで断らないため。ただしタブの中の文字が最前面のように、覆いの本当の親(`keptDepth` で一意に引ける)が押せる要素なら、その親を覆いとして扱う)/ 対象が押せる型でなく覆いが入力欄(OTP の箱の上の透明な入力欄のように、手前の入力欄が受け手)/ 覆いが対象の祖先でないスクロール容器の中身(一覧の上に浮いたボタンを、木の順から行が手前と読み違える。塗り順が本物で両方に `z` があるときはこの扱いをしない)。**MCP も同じ判定に従います**: Android は木のアプリの UI フレームワークを DSL と同じ静的な材料(パッケージ・台帳)で引き、ref の触る操作(`ft_tap`・`ft_long_press`・`ft_double_tap`・`ft_drag` の始点)と `ft_batch` の行で見えている部分を押す・薄ければ断る(フレームワークが分からなければ塗り順の無い木の扱い)。iOS は常に XCUITest の木なので塗り順の無い木の扱い。
払うのは注記が出る画面だけで、1回の送りはドラッグ1回と木1枚です(最大3回)。

**一覧の外の対象が、一覧の縁に接しない名前つきの覆いに中心を覆われている形**(スクロールで隠れた上部バーのボタンがナビゲーションバーの下に
潜った・縮んだヘッダの中身。対象を切る容器が無いか、一覧と交わらない)は、1回の送りでは外せません(一覧が先頭に着くまで戻らない)。
`scroll:` を書いた操作は探索がこの対象を「見つかった」にせず書かれた向きへ送り続け、外れなければ撃たずに失敗します。**`scroll:` の無い
tap・長押し・`doubleTap`・ドラッグの始点は撃たずに失敗し、`Add scroll: .up` 等の送る向きを案内します**(文言 `did not touch <sel>: its centre is under <覆い>, and touching it there would land on something else (nothing was touched). Add scroll: <向き> so the list is scrolled until the target comes out`。`scroll:` を受けないコマンドは `Scroll the list first (for example scrollUp() before this step) until the target comes out — this command has no scroll: argument`。撃つと覆いの中身に当たり、何も起きないまま緑になっていた。
判定は `TapTargetGeometry.coveredOutsideContainerBeyondOneLift`)。

**塗り順の無い iOS の木(SwiftUI・Compose・Flutter)で、別の層に覆われた要素**(半分のシートの裏の行・隠れたバーのボタン)は、木からは手前が分かりません。
そこで**撃つ点に、対象とは別のスクロール容器の押せる要素が重なっているとき**(と、下に書く2つの形)だけ(`TapTargetGeometry.otherLayerCoverSuspect`)、XCUITest の
`isHittable` を1回聞き(inapp-boost モードでも XCUITest ブリッジへ `GET /hittable` を identifier・label・枠で送る)、**`false` と答えたら撃たずに失敗**にします
(inapp-boost モードでは in-app の当たり判定にも聞き、本物のタッチが対象に届き覆いの候補のどれにも届かないと言えれば撃ちます = 注記 `touch-reaches-target-despite-hit-test`。
送り残しと読まれた窓の外の行が中心に重なる形も同じ扱い。**対象と相手が同じ「画面全体のスクロール容器」の中身で、木の別の枝にある形**も聞きます
(`TapTargetGeometry.sharedFullScreenScrollerOverlapProbe`。CMP の XCUITest の木は送れる容器を画面全体の1つしか申告せず、シートと背面を容器で分けられない。
Web ページの中身とリンク、一方が他方を丸ごと含む重なりは除く)。この形の `false` は「覆われている」と「シートの縁で切られて描かれていない(木には元の枠で残る)」のどちらでも来るので、
文言は `… cannot be hit at its position, where <要素> overlaps its centre — it is covered, or not drawn there at all (nothing was touched)`。
`true` の回も、XCTest が覆いの枠の外の点を返せばその点を押し(覆いの台が木に無いと、点が台の中 = 覆いに当たることがある。当たり判定で対象だけに届くと確かめた回以外は注記でそう言う)、当たり判定が対象でなく覆いに届くと言い切れれば断ります。
文言 `did not touch …: the platform reports it cannot be hit at its position — … is drawn over it (nothing was touched)`。tap・長押し・`doubleTap`・ドラッグの始点・MCP の ref 経路)。
それ以外の `true`・引き当て不能・答えが無い(Android・旧ブリッジ)ときは中心を撃ちます。塗り順のある木では**覆われていない見えている部分を押す判定が先**で、
照会はそれが何も言わなかったときだけ撃ちます(中心だけ帯に覆われた対象は、中心で聞くと `false` になるので先に聞くと押せる行を断る)。
塗り順の無い木では見えている部分を推測しないので、中心だけ帯に覆われた対象でも照会が `false` なら断ります(失敗の文言が直し方を言う)。**`true` は誤ることがある**(SwiftUI の半分のシートの裏の行・CMP の縮んだヘッダの裏のボタン)ので「押せる」の根拠にしません。

**Android: 対象の中心がシステムの浮いた窓(着信中の通知・クリップボードの小窓など)の下なら、`tap`・長押し・`doubleTap`(MCP の操作も)に注記が付く**(`its centre (x, y) is under a system window floating above the app …`。合否は変えない。常設のバーと展開した通知の幕は対象外 = `FloatingSystemWindows`)。続くステップが赤で画面が変わらなかったときは、失敗文にもその事実が添わる。`type`・座標指定のタップには付かない。

### 画面を覆うモーダル(別ウィンドウ)の扱い

アプリ内メッセージの SDK は、**アプリ本体とは別の `UIWindow`** にカードやバナーを載せることが
あります(`UIAlertController` と違ってキーウィンドウにしない形)。ツール側は次のように扱います。

- **モーダルは木に載る**(`exist` で検証でき、`irregularHandler` で閉じられる)
- **覆われた背面は木から消える** —— 覆いの下にある要素の `exist` は落ち、タップは
  「見つからない」で失敗します。**覆われているのに緑になる**(誤った緑)を残さないためです
- **画面の一部だけを覆う形(上部バナー等)では背面は消えません**。判定は
  「その位置で手前の窓が実際にタッチを受けるか」なので、触れる背面は見えたままです
- **操作もスクリーンショットも手前の窓へ届きます**(タップは対象が載っている窓、
  スクロールと座標タップはいま指が当たる窓、スクリーンショットは可視な窓を重ねて描画)

**判定はタッチが届くかであって、目に見えるかではありません**。素通しの飾り窓
(`isUserInteractionEnabled = false`)は視覚的に隠していても背面を残します。

**対象が見つからなかったときの失敗文**は、この覆いを事実として名指します(待っても戻らないので `waitSeconds:` は案内しません)。

- 手前の窓が背面を木から落としたとき(`SnapshotResponse.coveredByFrontWindow`):
  `a window in front of the app at (x,y WxH) covers N element(s), which are left out of the tree; the target may be behind it. Close that window (dismiss the dialog or sheet) before acting on what is behind it — waiting will not bring the target back`
- `accessibilityViewIsModal` のモーダル・CMP の popup 層(v319)が外側を木から外したとき(`SnapshotResponse.modalScope`):
  `a modal view or popup layer at (x,y WxH) is open and left N element group(s) out of the tree` の次の行に `If the target is behind it, close the modal (dismiss the dialog) first …`(キーボードのせいとは言わず、キーボードを閉じる tap も撃ちません)

**探索つきの操作(`tap(…, scroll:)`・`scrollTo` 等)は、最初の読みで対象に触れられず、iOS の in-app の木に `modalScope` の申告(外した要素あり)があり、送る先がモーダルの枠の外なら、払わずに失敗にします**(`element not found: … — scroll search not started: nothing inside the open modal is reported as a scroll area (if a list inside it scrolls, name it with scrollFrame:), … (nothing was swiped)` / `the scroll area to search at … is outside the open modal's frame` + 上の案内)。送る先は、`scrollFrame:` で名指した容器 → 無ければ木の申告された送れる容器(どれか1つでもモーダルの枠の中なら払う)の順で見て、**申告された容器が1つも無ければ払いません**(in-app の木はモーダルの裏の要素を外すので、申告が無い = モーダルの中に送れる物が無い。それでもブリッジの既定の送りは画面中央を含む裏の一覧まで辿って動かします)。Compose のポップアップの層は層の外の操作で閉じるので、背面を送るとダイアログ・メニューが黙って閉じ、背面の要素を押して緑になります。中に一覧を持つシートは、その一覧を申告するので探索は止まりません。**送った後にも見ます**: モーダルが開いた状態で始めた探索で、自分の送りの直後の読みでモーダルの申告が消えていたら、そこで止めて失敗にします(`… a modal at … was open when the search began, and after N scroll(s) it was no longer reported and the elements behind it were back in the tree, so the search stopped …`。閉じたと読むのは、申告が消え、もとの枠の外の要素が木に戻ったとき、または始めの木の中身が1つも残らず別の要素に替わったとき(枠が画面のほぼ全体のボトムシート)だけ。送りがどの容器へ届くかはブリッジが実際のアクセシビリティの木で決めるので、送る前には言えません。メニュー自身を申告していても、送りは画面中央を含む背面の一覧へ届いてメニューを閉じました)。**申告の無いダイアログ(RN の Dialog 等)も、払いが閉じた形なら押しません**(効くのは対象が `#id` を持つときだけ。前後の読みの同じ要素を id で照合します): 払いの後の読みで見つけた対象が前の読みと同じ枠のまま・前の読みの id が消えて新しい id が無い・両方の読みにある要素が1つも動いていない・消えた要素のどれかが対象を丸ごと含む面(対象の2倍以上の面積 = ダイアログの面。対象と同じ帯のスナックバーは除く)だった、のすべてが揃えば、払いが手前の物を閉じたとして探索を止めて失敗にします(`… nothing on the screen had moved, but N element(s) that covered the target (…) were gone — the swipe most likely closed a dialog or sheet instead of scrolling (or it went away on its own), so the target was not touched`。登録した割り込みの処理が閉じた読みは除く。判定は `ScrollSearchVerdict.coverClosedBySwipe` の1か所)。このとき XCUITest の木からの救済(見つからなかった tap を XCUITest の木で押す)も、探索の始めのモーダルが消えていれば押しません。**申告の無い iOS の木(XCUITest の木)で型 `sheet`(アプリのアクションシート・確認ダイアログ)が前面にあり、対象がその外(木に無いか中心が枠の外)なら、払う前に断ります**(`… scroll search not started: a sheet (the app's own action sheet or confirmation dialog) is in front at …`。`scrollFrame:` で sheet の中の容器を名指せば払います。alert は数えません。`FrontSheetGate`)。**どちらの断りも対象の有無を確かめていない扱い**で、`notExist(…, scroll:)` は緑にせず失敗し、`select(…, scroll:)` も空要素を返さず失敗し、失敗の記録に `notFound` を付けません。**`notExist` の断りの文頭は `absence not verified:`**(「element not found」は notExist にとって期待どおりの語で赤の理由に読めない。他の操作は従来どおり)。払いを書いた `scrollDown` 等はこの門を通りません。判定の材料は結果 JSON の足跡 `modal-gate` に残ります。**断る前に、背面の容器に本物のタッチが届くかを in-app ブリッジに聞き、届くと言い切れたら断りません**(背面を操作できる畳んだシート = `.presentationBackgroundInteraction`): 聞くのは主が in-app で主の木で解決した回・アプリが view を持つ UI フレームワーク(UIKit・SwiftUI・RN)と分かっている回・キーボードが出ていない回だけで、背面の容器は名指した容器か、モーダルの枠の外にあって払う軸に動きうる申告された容器がちょうど1つのときのそれ。払う道筋の帯(容器の軸方向の、払いの余白から 1 − 余白まで)にモーダルの枠が掛かるなら聞きません。帯の余白は探索の払いの余白の最小。点は容器からモーダルの枠を引いた残りの最大の片の中心で、答えが背面の容器に届き、同じ照会に載せたモーダルの枠と交わる要素(背面の容器の祖先・子孫を除く)のどれにも届かないときだけ外します(分からない・届かないは断るまま)。外した探索は聞いた容器の中で払うだけで、そのステップでは座標ドラッグ(見切れ・縁の寄せ・逆走査・ヒント跳躍・空打ち・シートを広げるドラッグ)と、容器へ回す払い・探索の後の寄せの払いを撃ちません(払いの記録に `drag-withheld-behind-modal`)。見切れた・縁に薄く見えただけ・一覧の中でもシートの枠の下にある(見切れの判定の枠から外したステップのモーダルの枠を引く)対象は、ドラッグの代わりに聞いた容器の中の払いを1本、必要な距離まで縮めて撃って寄せます(見切れは寄せる向き・縁の薄い片は探索の向き。`ScrollGeometry.shortenedNudge`)。聞いた容器の中に払いの道筋を作れなければ、そこで止めて失敗にします(`… no swipe could be made inside the list behind the open sheet, and a search behind a sheet swipes only inside that list, so it stopped after N scroll(s)`。対象の有無を確かめていない扱い)。指を置く操作(`select`・`waitForSettle` 以外。`type`・`clearInput`・ジェスチャを含む)の対象が、聞いた容器の子孫で容器の外の残り・容器の縁にまたがるとき、または中心がシートの枠の中にあるとき(子孫でなく枠が丸ごとシートの枠の中 = シート自身の部品とみなすものは除く。塗り順の材料は無い)は押しません。`exist(…, scroll:)` も、見つけた対象の中心がシートの枠の中なら緑にしません(`… it was found under the open sheet …`)(`did not touch …: it was found behind the open sheet outside or across the edge of its list, or under the sheet, …`。`ScrollSearchVerdict.behindModalProbe`・`StepExecutor.liftedModalFramesThisStep`。外した事実は同じステップの次の探索へ持ち越し、最初の読みで突き合わせる: 申告が消えたら捨て、枠が同じなら聞いた容器へ固定し直し、枠が変わったら撃たない側を新旧の枠の和で残して固定し直さない = `reconcileLiftedModal`)。見切れの判定の枠は、容器からシートの枠を引いた残りのうち払う軸と直交する幅を丸ごと持つ帯(`largestUncoveredPiece(spanningAcross:)`。帯が無ければ向きを見ない最大の片)。**門は、容器の枠を画面で切ってから「モーダルの枠に収まるか」を見ます**(SwiftUI のメニューの一覧の枠は画面の下へはみ出して申告されるため、画面の中では収まっていても外と数えていた。切るのは容器だけで、モーダルの枠は申告のまま。画面と交わらない名指しの容器は外)。**探索の始めの木が0要素でモーダルの申告だけがあるとき(閉じる途中のメニューなど)は、門を掛けずに最長 `defaultTimeout` 読み直します**(0要素は判定の材料が無い。全画面のキーボードが木を隠している間は読み直さない。上限まで空なら従来どおり門が断り、文は0要素だった事実を言う)。

**Android: アプリ自身のダイアログ(枠の外の触れも受ける窓)が前面で、探索の既定の払いの始点がその窓の外か、窓の中でも窓の中の送れる一覧の上でない(文字盤・ピッカー等の部品の上)なら払いません**(窓の外の払いはダイアログを閉じて裏の要素を押し、部品の上の払いは時刻ピッカーの文字盤を回して時刻を変えていた)。窓の中に探索の軸で送れる一覧がちょうど1つ(枠が丸ごと窓の中・同じ枠の重複と入れ子は1つ)ならその中だけで探し、それ以外は `… (no scroll was sent: a swipe starting outside the dialog window can close it and touch what is behind it)` で断ります(窓に送れる一覧が1つ以上あるときだけ `To scroll one of the lists inside the dialog, name it with scrollFrame:` を添える。一覧の無い窓には勧めない。始点が窓の中の部品の上なら `… (no scroll was sent: the swipe would start inside the dialog window but not on a list in it, …)`。キーボードが出ている間は窓の中の判定は掛けない。`scroll:` の無い同じ操作の断り `ownDialogHint` と同じ窓の行・キーボードが出ていても見る・`scrollFrame:` を書いた探索は見ない。足跡の `floating-window-start` の `gate=confined` / `refused`。`ScrollStartCover.ownDialogSearchGate`・MCP の探索も同じ)。始点が窓の中かは窓の申告でなく窓の中身(窓に丸ごと収まる要素を囲む矩形)で見る(横向きの AlertDialog の窓の申告は影の余白を含み、既定の始点がその帯に落ちていた)。**払った後に、探索の始めに前面にあった覆い(浮いた窓・始点の下の全面の暗幕・始点の下の `dismiss` を申告する要素・始点が木の空白でアプリ自身のダイアログの窓が前面のときの `dismiss` を申告する要素・始点の下の大きい押せる要素(id かラベルがあり、画面の幅・高さとも半分以上 = 横向きのドロワーの暗幕。これは消えて、残った要素が払いの軸へ1つも動いていないときだけ))が消えていたら、対象を見つけていても押さずに止めます**(`… was in front when the search began, and after N scroll(s) it was gone, so the search stopped …`。判定に使った木(この文と始点が暗幕の上だった失敗文は探索の始めの木・払いが手前の物を閉じた文は払う前の木・暗幕の上か浮いた窓の外から払った注記はその払いの時点の木 = 探索でない送りも)に送れる一覧が1つも無ければ、`scrollFrame:` を勧めない = 一覧の無いシート・メニュー・ダイアログには名指す相手が無い。Android だけ(iOS の in-app の木は一覧を申告しないので「無い」と言えない)。BottomSheetDialog の暗幕の上から始まる払いは撃ったうえで注記する = DR-249 の見直し。その払いがシートを閉じたらここで止まる。DR-277。`ScrollSearchVerdict.androidCoverAtSearchStart` / `androidCoverGone`)
**iOS: モーダルの申告(`modalScope`)が無い木(xcuitest モードの CMP 等)で、探索の始めの木にシートの暗幕があり、払った後の読みで暗幕が無くなっていたら、対象を見つけていても押さずに止めます**(`… a sheet's dimmed background at … was in front during the search, and after N scroll(s) it was gone, so the search stopped …`。xcuitest の CMP の木はシートの裏の要素を外すので、払う前には対象がシートの中か裏かを言えず、シートの中を送る探索では暗幕が残る。暗幕は幾何だけで決める = 押せる・送れる容器でない・左上の角から幅いっぱいで、シートの上を覆う形(高さが画面の2割以上・中に要素が無く、他の要素が全部その下端より下から始まる。下へ続く同じ形の行の並び = 送って上へ流れた一覧の行は数えない)か、画面全体を覆い木の順で後ろに中身の無い形。払いの後に「まだある」と読むのは、この形が当たるか、始めの暗幕と同じ型・同じラベルの押せる要素が左上の角から幅いっぱいに残るとき(シートの中を送ると一覧の上へ流れた行が暗幕の下端より上から木に残り、形は崩れる)。特定の語は見ない。止めた後の XCUITest の木の救済も、暗幕が消えていれば押さない。**画面全体の押せる面で後ろにシートの中身が並ぶ暗幕(RN のボトムシート)も、1回の払いの前後の読みで消えたら同じく止める**(子を持つ全面の押せる面は画面の入れ物なので数えない)。**押せる印の無い暗幕(Flutter のボトムシート。`staticText` で出る)は始めに控えず、1回の払いの前後の読みで見る**: 上を覆う形の要素が消え、前後の木に共通の要素(id・ラベル・送れる容器の枠)が1つも残らないときだけ同じ文で止める(画面上端の大きな見出しも同じ形なので、形だけでは言わない)。足跡は `modal-watch` の `scrim` / `scrimGone`。`SheetScrim`・DR-331)

**iOS: 枠を書かない縦の探索の払いが、開いた面(シート・ドロワー)の外の暗幕の上から始まるときは、始点を面の側へ移します**(幅の広い画面では既定の始点 = 画面の中心が暗幕に乗り、最初の払いが面を閉じていた。面の範囲は幾何だけで決める = `SheetScrim.openPanelRegion`。面の幅・高さが画面の2割に満たないとき・始点がもともと面の上のとき(電話の幅のシート等)は変えない)。**素の `scroll*` も同じです。幕が木に無いダイアログ・メニューでも、同じように閉じない始点へ移します**: OS のメニュー(`PopupMenuSwipe`)は項目の上から払い始めてメニューの外で指を離し(何も選ばれず閉じない)、木に画面の内側の中身しか残らない形(xcuitest モードの CMP のダイアログ)は画面の中央 = 中身の中から、端に付くメニュー(CMP の DropdownMenu)は項目の上から始めます(`SheetScrim.contentIsland` / `edgeMenuItems`。島と端のメニューは縦向き・縦の払いだけ)。暗幕は、払いの後の空のドラッグの相手を選ぶときも「手前の要素」と数えません。

**iOS: アプリ自身のアラート(木の `alert`。xcuitest モードの木はその部分木だけになる)が前面のまま裏の要素が見つからないと、`tap` 等の失敗・`exist` の失敗・`scroll:` の探索の失敗(「何も動かなかった」以外の止まり方も。前面を離れた・画面の大きさが変わった・動いたまま使い切った(アラートの中の一覧を送った)・断りの回は除く。覆いの下のまま・覆いの申告がある回は名指しを覆いの文に任せ、案内は同じく添えない。`select` の skip 文を含む)は、アラートとそのボタンを名指して「先に閉じる」と言い、待ち(`waitSeconds:`)は勧めません**(探索の失敗は逆向き・`scrollFrame:`・キーボード・`maxSwipes` の案内も添えない = アラートの部分木に対象が無いなら対象は裏で、どれに従っても届かない。MCP の `ft_scroll_to` も同じ。Android でアプリ自身のダイアログの窓を名指した探索の失敗は待ちの案内を残す = 窓の中の一覧の読み込みは待てば伸びる)(`… alert "確認" (the app's own alert) is in front of the screen (buttons: …)`。判定は MCP の断りと同じ `AlertTreeScope.frontInAppAlert`。in-app のモーダルの申告がある木はモーダルの文のまま・Android は窓の申告の文。MCP の `ft_scroll_to` は自分の文でアラートを名指す = executor の名指しは切る)

この申告ができるのは **in-app ブリッジ(inapp-boost モード)だけ**です。xcuitest モード・Android・古いブリッジの木には申告が無く、従来の「見つからない」の案内のままです。

出るか不定のモーダルは `irregularHandler` を宣言しておけば自動で閉じます(1ステップで
宣言ごとに最大10回まで。`times:` で合計回数を決めて外せる)。

## 存在・状態の検証

| コマンド | 説明 |
|---|---|
| `exist(sel, visibility:waitSeconds:scroll:maxSwipes:)` | 存在検証。テキストの可視性検証を有効にした run(実行プロファイル `fmTextVisibilityCheck`(FM の段)か `ocrTextVisibilityCheck`(OCR の段)が true)では**実際に見えていること**も確認する(幾何 → OCR / FM の視覚照合。§共通の引数 `visibility`)。**同じセレクタに一致する要素が複数あり、最初の一致が見えないと判定されたら、残りの一致を木の順に同じ検証へ通し、どれかの文字が見えていれば緑**(文字の検証 `textIs` 系も同じ = 値が答えに合う別の一致だけを見る。画像の説明ラベルが文字の型で木に出て、同じラベルの文字より先に掴まれる形 = Coil の画像。序数 `[n]` と相対セレクタは対象を1つに決めているので見ない。`StepExecutor.visibleOtherMatch`。採ったときは注記 `visible-other-match-selected`)。**`visibility: .hidden` なら木にあって描かれていないことを確かめる**(§共通の引数 `visibility:`)。塗り順が本物の木(iOS の in-app の UIKit・RN、Android の View・RN)で、同じ要素への `tap` なら撃つ前に断る覆いの下にある(手前の押せる要素に覆われて露出が床に届かない)ときは、合否を変えずに注記 `covered-by-front-element` を残す(新しい検知なので警告から)。幾何で言えない重なり(塗り順の分からない木、または本物の木でも押せる帯が残る覆い・押せない面の覆い)は、OCR の段が on なら対象の枠を読み、自分の文字が読めず重なる要素の文字が読めたときに、合否を変えずに注記 `covered-by-front-element-read-on-screen` を残す(押せる行・ボタンは中心が枠の中にある別の要素の文字も候補。塗り順が本物の木では奥の要素を数えない)。戻り値にチェーン可(後述) |
| `waitForDisplay(sel, waitSeconds: 15)` | 要素が表示されるまで待つ(**スクロールしない**)。戻り値は `FTElement`(`exist` と同様チェーン可)。見つからなければ失敗しシナリオ中断。**判定は `exist` と同じ可視性込み**(コマンド名 displayed の意味に沿わせている)で、**`exist` の `visibility: .any` に当たる逃げ道は無い** — 覆われ検出を外したいなら `exist(sel, visibility: .any, waitSeconds: 15)` を使う |
| `waitForClose(sel, waitSeconds: 15)` | 要素が消えるまで待つ(**スクロールしない**)。`sel` は省略不可(`lastElement` はあるが、待ち対象がソース上で読めなくなるため引数は必須のまま) |
| `waitForSettle(sel?, quietSeconds:, throwsException: true, waitSeconds: 15)` | **画面(`sel` を渡せばその要素の枠)の画素が `quietSeconds` のあいだ1つも変わらなくなる**まで待ち、続けてアクセシビリティの木が追いつくまで待ってから返る。戻り値は `Bool`(`@discardableResult`。`if` の条件に使える)。`findImage` / `imageIs` / OCR を使うテキストの可視性検証・画素単位の操作・レポート用のスクリーンショットの**直前**に、スクロールやフリックの慣性が完全に止まるのを待つために使う。**明示したときだけ待つ** —— 通常の操作はこの待ちをしない。範囲は各辺 10% を除いて比べる(文字だけの要素を渡したときは枠全体)。画面が2枚以上の iOS の端末は画素を比べず木の静止を見る。引数・失敗文言・モード・ブリッジごとの経路は下記「`waitForSettle`」 |
| `notExist(sel, waitSeconds:scroll:maxSwipes:)` | **消えるまで待つ**(初回で不在なら即成功)。ダイアログ・ローディングが閉じた確認に。`scroll:` 指定時は**その方向へスクロールしながら探し、見つかった時点で不在検証を失敗させる**(`exist(scroll:)` の裏返し。**探索が「見ていない」と言える形だけ赤**(`absence not verified after N scroll(s) …`。`failureKind` は付けない。判定は `ScrollSearchVerdict.absenceUnverified` に1つ。DR-261): ①枠なしの払いが、同じ軸に動かせる容器が複数ある画面でそのうち1つを送り切っただけ(失敗文が送った容器と候補を並べて `scrollFrame:` を案内する)・枠なしの払いが一覧の外から始まり、その向きへまだ送れると申告した一覧が一度も送られなかった(Android。シートの見出しを払ってシートを畳み、背面だけを送った形。`SwipeSkippedLists`)・②画面の大きさが変わった・③モーダルの関所の断り(モーダルが開いたまま中の一覧を払って何も動かなかった回を含む。文頭は `absence not verified:`)・キーボードを閉じて画面が変わった止まり・④文字で探し、1本で通り過ぎた行が木に id と枠だけで残り、文字を一度も読めていない(Compose の iOS)。この形は結論の前に、払っていた一覧の枠の中を逆向きに読み直す(`rereadPassedRows`。通り過ぎた行で見つかれば「在る」の赤・通り過ぎた行を全部読めて無ければ緑 + 注記で、一覧は始めの側へ戻っている。枠が決まらない・読み直しも飛び越した・読めない行が残った・通り過ぎた行でない物に当たった・端まで読み切れない回は「確かめていない」の赤 = 失敗文が行の id を並べる。`#id` の指定は文字が要らないので対象外。`PassedTextlessRows`)。**`maxSwipes:` を使い切って端に着かなかった回と、前の読みと共通の要素が無い周があった回(id の付いた要素で量れたときだけ。id の無い画面は量れないので数えない)と、**枠なしの払いが1度も動かなかった回**(同じ軸に容器が申告されていても、中身が収まる一覧か・ページャの外を払ったかを木で見分けられない = iOS は中身が収まっても UIScrollView を scrollable と申告する。送れる容器が0なら注記も付けない。`scrollFrame:` で名指した探索は動かない = 端)は赤にせず緑のまま進み**、注記 `absence was verified only over the part that was swiped: …` で「払った範囲だけで確かめた」と言う(端まで確かめるなら `maxSwipes:` を上げる・`scrollFrame:` を名指す)。容器を数えるとき入力欄(UITextView も UIScrollView)は数えない。素のラベルが無く同じ文字の id が在る断りは断りの文のまま赤。動いた末に端まで着いた回は従来どおり現在のビューポートでの消滅待ちに進む)**Android で、読んだ木の持ち主が実行プロファイルのアプリでない(別のアプリを `launchApp` した後)まま通ったら、注記 `absence-checked-on-another-app` で「対象アプリについては何も言っていない」と言う**(`countIs(0)` も同じ。`AbsenceStep.readAnotherApp`。撃つ前の門は対象か最後に起こしたアプリのどちらかが前面なら通すので、合否は変えない)。**iOS で、このシナリオが止めたアプリへの否定の検証を読まずに通した回は、別のコード `absence-on-stopped-app`**(止めたのはシナリオ自身なので「無い」は事実 = Android の `absence-checked-on-another-app`(対象については何も言っていない)とは意味が逆。DR-297)。**手前のダイアログが裏を木から隠している木で通ったら、注記 `absence-behind-modal`**(根拠はブリッジの申告だけ = iOS の in-app の `modalScope`・`coveredByFrontWindow`(手前の別の UIWindow)・Android のアプリ自身のダイアログの窓。文言もステップの説明に出す(`StepExecutor.readerFacingNotes`)。合否は変えない = 木に無ければ緑。そのときは WebView 向けの `tree-underreported` を外し、綴りの修正案も出さない。`countIs(0)` も同じ)。**iOS の inapp-boost モードでは OS の編集メニュー(Cut / Copy / Paste)の否定は確かめられない**(in-app の木に載らないので、出ていても通る。肯定形は XCUITest の木の照会で見つかる)。スコープの容器・相対セレクタの基準が最後に読んだ画面に無いまま通った回は注記 `absence-reference-missing`(`LocatorResolver.referenceIsAbsent`。`countIs(…, 0)` も同じ) |
| `countIs(sel, 個数, waitSeconds:)` | 候補の個数。**ツリー上の件数**で可視性は見ない。`\|\|` は和集合の総数(重複は 1 度だけ)。**ラベルで数えるときは見えている単位**(ボタンと、その中の同じ条件に当たる文字は合わせて1つ = `LocatorResolver.visibleUnits`・DR-389。型や `#id` だけの節は木の件数のまま)。**一致した要素が、中身が枠の外へ続くスクロール容器(縁で行が切れている・はみ出している)の中にあれば、通っても注記 `count-in-scrolling-list` を付け、ステップの説明にも出す**(見えている件数が画面の大きさ・向きで変わる = 別の端末で別の数になる。判定は変えない。`FTCore.ViewportCount`・DR-204) |
| `enabledIsTrue()` / `enabledIsFalse()` | 有効/無効の検証(タイムアウトまで状態変化を待つ)。**対象は直前に掴んだ要素**(`select("#btn").enabledIsTrue()`)。**初回の判定は選んだ時点の状態**で、`select` が「見えない」と判定して空要素を返した要素(文字を描かない骨組みの行等)でも同じ(`StepOutcome.notVisibleSelection`。文字の値は読ませない) |
| `checkIsON(prefer:, waitSeconds:)` / `checkIsOFF(prefer:, waitSeconds:)` | チェック状態の検証。**対象は直前に掴んだ要素**。**`prefer:`(`.classifier` / `.accessibility`。省略 = 実行プロファイルの `preferCheckStateClassifier`)は状態を読む先の優先を1コマンドだけ上書きする**(`FlowStep.preferCheckStateClassifier`。意味はプロファイルのキーと同じ = `.accessibility` でも a11y が状態を報告しない要素は分類器へ落ちる。指定は記録の説明に `(prefer: …)` と出る。witness は全 SUT の `21_チェック状態の判定元.swift`)。**アクセシビリティと画像の分類器の答えが割れたら撮り直し、割れたままなら両方の答えを言って赤**(注記 `check-state-disagreed`)。そのコマンドに `prefer: .classifier` を書いたときだけ分類器の答えで決める(プロファイルの既定 true だけでは決めない。DR-369)。状態の読み方は `CheckStateReading`(selected trait・スイッチの value "1"/"0"・RN の `checkbox, checked` 等。docs/design/)。**一致した文字が状態を持たず、その文字だけを中に持つ名前の無い部品が状態を持てば、その部品で判定する**(選択中の Compose のタブ。`RowStatePart.outer`)。**状態を報告しない要素**(SwiftUI の Button で自作したチェックボックス等)の `checkIsON` は「reports no check state」で失敗し(見本はあるのに分類器を使えなかった = 学習・読み込み・対照の失敗のときは、見本を置く案内の代わりに「CheckStateClassifier could not judge it from its image」とその理由を前に出す = `StepExecutor.checkStateFailure`)、`checkIsOFF` は通して run 終了時に警告する。indeterminate(一部だけ選択)はどちらでも失敗。オンしか報告しない実装(Compose iOS の Checkbox 等)は、同じシナリオで一度オンを見た要素なら報告の欠落をオフと読む。**プロジェクトの `vision/classifiers/CheckStateClassifier/[ON]`・`[OFF]` に見本画像があれば、要素の画像を分類器で判定する**(実行プロファイルの `preferCheckStateClassifier` = 既定 true で a11y より優先・false なら a11y が状態を報告しない要素だけ。判定した回は注記 `check-state-classified`。**絵を分類器へ渡さない形は `CheckStateImageEligibility` の1箇所**: 押せない素の文字(`staticText` で clickable の申告なし)はステップの `prefer: .classifier` のときだけ渡す(プロファイルの既定 true では渡さない = 分類器は文字の切り出しにも見本のラベルを答える)/ 中心が画面の外・属するスクロール容器の外は渡さず、a11y が報告なしなら checkIsOFF も赤(見本があって分類器を読み込めたときだけ。見本の無いプロジェクトでは従来どおり checkIsOFF は通る)(見ていない OFF を緑にしない。文言は `checkStateFailureWithoutImage`)。`[INDETERMINATE]` の見本を置けば indeterminate も判定する。**分類器の判定で落ちたステップは、判定に使ったスクリーンショット全体をレポートのそのステップ行に添える**(`StepOutcome.evidenceImage`。`imageIs` も同じ)。**スクショのアプリの領域が一色なら分類しない**(黒でも白でも。a11y だけで判定・注記 `check-state-classifier-failed`・待ちの次の周回で撮り直す。黒い切り出しを ON の要素でも [OFF]・確信度 1.00 と答えた実測)。**推論のたびにラベルの違う見本2枚(対照)も掛け、どちらかを取り違えたら答えを使わない**(`VisionClassifier.Model.classify` → `ClassifyError.controlMismatch`。checkIsON/OFF は a11y だけで判定して注記 `check-state-classifier-failed`・`imageIs` は理由を添えて失敗。壊れた Vision / Core ML はエラーを返さず全部に同じラベルを確信度 1.00 で答える = 2026-09-19 負荷テストで ON の crop を [OFF] と 7 回。所要は 1 回 4.7ms → 15ms)。**Android は `isChecked` と `isSelected` の両方を見る**— タブや選択行は `isChecked` を立てず `isSelected` だけで選択状態を出すため |
| `imageIs(label, waitSeconds:)` | 要素の**画像**のラベル検証。**対象は直前に掴んだ要素**。要素の枠で切ったスクリーンショットを DefaultClassifier(プロジェクトの `vision/classifiers/DefaultClassifier/` 以下の見本画像で学習。ラベル = 親フォルダの相対パスを `_` でつないだもの)に掛け、1位のラベルの最後の `[` 以降が `label` を含めば通る。見本が無い・`label` を含むラベルの見本が無いときは待たずに失敗。失敗文言に分類されたラベルと確信度が出る |
| `keyboardIsShown(waitSeconds:)` / `keyboardIsNotShown(waitSeconds:)` | ソフトキーボードの表示/非表示の検証。**`keyboardIsNotShown` は否定の検証として `notExist` と同じ扱い**(シナリオが止めたアプリへは注記つきで通し、`home` / `back` で前面を離れた後は前面の門で断る。DR-301)。開閉はアニメーションを伴うためタイムアウトまでポーリングする。**「非表示」を確定できるのは iOS の in-app ブリッジと Android だけ** — iOS の XCUITest ブリッジは非表示を確定できる答えを返さないことがあり、そのとき `keyboardIsNotShown` は失敗する(キーボードが見えていれば「keyboard is still shown」、見ていなければ「cannot determine the keyboard state」。不明を非表示と読んで嘘の成功にしない設計)。iPad のテンキーの吹き出しだけが読めている木は「表示」と読む(`KeypadPopover`) |
| `screenLooksLike("画面の説明文")` | FM による**見た目の**画面検証(スクリーンショットと説明文の照合)。**アサーションには数えない**(DR-143。これしか無い `expectation` / `verify` / シナリオには「アサーションが無い」警告が出る。落ちたときの中断は他の検証と同じ)。実行プロファイルで `screenLooksLike:false` の場合はスキップ(素通り)。**スクショがステータスバー以外真っ黒なら判定せずに見送る**(注記 `blank-screenshot`。FM は黒い絵を必ず「一致しない」と読む。凍結の根拠にはしない = 回復は撃たない。撮り直しだけが黒なら 1 枚目の不一致を返す) |
| `appIs(id, waitSeconds: 15)` | フォアグラウンドのアプリが `id`(iOS=bundle ID / Android=package 名)と一致することの検証。**ニックネーム機構は無く ID を直接書く**。`waitSeconds` までポーリング。**Android は失敗時に actual の package 名をメッセージへ含める**(iOS は前面 bundle ID を取得する手段が無いため含まれない)。**Android で前面を読めない間は待ち続け、期限まで読めなければ「読めなかった」の失敗**(別のアプリが前面とは言わない) |

> `screenLooksLike` とテキストの可視性検証の FM 段(`visibility` / `fmTextVisibilityCheck`)は FM に画像を渡すため
> **macOS 27+ が必要**。macOS 26 では自動でスキップ/素通りになる(現在の可否は `fleetest doctor`)。
> テキストの可視性検証の**幾何の段(中心が画面外の一致・Android で見えている幅か高さが 8dp 未満の押せる要素を可視と呼ばない)は FM 無しでも効く**(DR-231。横のカルーセルの端の要素は送って見える位置に出してから確かめる)。

> **画像判定の絵の撮り方(iOS の inapp-boost モード)**: テキストの可視性検証・`findImage` / `existImage` / `imageIs`・`checkIsON` / `checkIsOFF` の
> 分類器は、ふだん in-app の絵(キーボードとシステムアラートが写らない)で判定し、**判定に使う木がキーボードを申告しているとき**と
> **そのフェーズで最初に SpringBoard に聞いた時点でアラートが前面にあったとき**(フェーズごとに1回・約 73ms。触る操作の照会の答えも使う)
> だけ XCUITest で画面全体を撮る。`screenLooksLike` は常に画面全体。xcuitest モード・Android は今までどおりそのブリッジの絵。判定は `FTCore.JudgmentCapture`・撮るのは `StepExecutor.judgmentScreenshot`。
> 見逃すもの(通知バナー等の他の覆い・フェーズの途中で出たアラート)は docs/user-docs/reference/testclass/text_visibility_check_ja.md の「制限」

FMの画像推論の一部の中断は、元の20秒の期限に十分な残り時間があれば同じ入力で1回だけ再試行する。
拒否・読み込み失敗・期限切れ・死活確認は対象外。追加試行数と回答を得た数は結果JSONの
`fm.retries` / `fm.retrySuccesses`と用途別の同名欄へ記録する([結果JSON](results-json.md))。

> **`screenLooksLike` は厳密な合否ゲートに使わないこと**(2026-09-03 実測)。判定は
> ①**文言に強く依存し、言語では決まらない**(同じ入力画面で日本語3案が 0/3・英語案が 3/3、
> 逆にホーム画面は日本語 3/3・英語 0/3)、さらに ②**同じ画面の別の撮り方で裏返る**
> —— 目には同じ 1206x2622 の入力画面2枚で、同じ説明文が **5/5 通る画像と 0/5 落ちる画像**があった
> (同一画像に対しては決定的)。**待ちを足しても変わらない**。
> 使うなら「大づかみの確認」に留め、失敗させたくない検証は木のアサーション
> (`exist` / `textIs` / `countIs`)で書く。説明文を変えたら、通したい画面と通したくない画面の
> 両方に**実機のスクショで**当て直すこと。

### `waitForSettle`: 画面の静止と木の同期を待つ

```swift
@discardableResult
waitForSettle(_ selector: String? = nil, quietSeconds: Double? = nil,
              throwsException: Bool = true, waitSeconds: Double? = nil) -> Bool
```

- **画像の判定の前に、止まるのを待つ明示のコマンド**。`findImage` / `existImage` / `imageIs` / OCR を使うテキストの可視性検証、
  画素単位の操作、レポート用のスクリーンショットは絵を読むので、スクロール・フリックの直後に慣性が残っていると別の位置の画素を読む。
  **通常の操作(`tap` / `swipe` / `scroll*` 等)はこの待ちをしない** —— 操作ごとに画像の静止を待つ方式は E2E で +14〜36% 遅く、
  正しさの差が出なかったので入れない(PT-3.34)。絵が要る直前だけ、このコマンドを書く。
- **iOS の Compose Multiplatform・Flutter で、自分で払った直後(`scrollDown()`・`flick*` 等)にタップするときにも効く**。慣性が残る間の
  タッチは容器が慣性を止めるのに使い、タップとして届かない(実測: 空打ちを止めて `scrollTo` → `tap` は 3/3 で吸われ、間に
  `waitForSettle` を挟むと 3/3 で届いた。待ちは 2.3〜2.6 秒)。探索つきの操作は探索の最後の空打ち(約 0.3 秒)が同じ問題を解くので要らない
  `settle: false`(操作後の整定を省く。上の「`settle:`」)とは別の仕組み
- **対象アプリが前面に居ない・居なくなった間は、`exist` 等と同じ理由で失敗する**(アプリを読むステップ)。iOS = `home()` / `tapAppIcon()` /
  `openURL()` / `back()` の後で対象アプリが前面に無いとき(`waitSeconds`(省略時 15 秒)まで前面に戻るのを待ってから失敗する)と、
  アプリスイッチャーが開いている間(待たない)。**iOS ではホーム画面やアプリスイッチャーの静止は待てない**。Android = このシナリオが
  止めていないのにアプリのプロセスが居ないとき(待たない。Android の `home()` の後にランチャーの静止を待つのはそのまま通る)。
  例外: iOS の inapp-boost モードで `openURL()` の後にシステムアラートが出ていてアプリが inactive の間の、範囲なしの `waitForSettle()` は通る
- **待つのは2段**(両段を合わせた全体の上限が `waitSeconds`):
  1. **画像**: 範囲の画素が `quietSeconds` のあいだ**1つも変わらない**まで待つ。**画面が2枚以上の iOS の端末(iPhone Duo)では画素を比べない**(どの画面が表示中かをランナーが言えない)。この段を飛ばし、段2で範囲の要素の木が `quietSeconds` のあいだ変わらないことを静止とする —— **木に出ない動き(アニメーション・地図・動画)は見えない**
  2. **木**: 画素が静止した後、アクセシビリティの木が追いつくまで待つ(**範囲に入る要素だけ**を比べた木のスナップショットが2回連続で同一)。絵が止まっても木が遅れて追いつくことがある(Compose の木は絵より遅れる実測がある。PT-3.34)ので、次のロケータ操作が古い木を読まないための段。両段が上限内に済めば `true` を返す
  - **`selector` の要素が待つ間に動いた・大きさが変わったら**(桁上がりで文字が伸びる等)、見ていたのは古い枠なので、残りが `quietSeconds` 以上あれば新しい枠で2段をやり直し、足りなければ時間切れと同じ扱い(`throwsException` に従う)
  - **例外は入力欄のカーソルの点滅**: 段1が時間切れでも、最後に変化した矩形がカーソルの細さで入力欄(焦点のある欄。焦点の印が無ければキーボードが出ている間の欄)の中に収まるなら、止まったとみなして段2へ進む(注記 `settle-ignored-caret`)
- **引数**:

| 引数 | 意味 |
|---|---|
| `selector` | 省略 = 画面全体。渡すとその要素の枠が範囲(見つからなければ**必ず失敗**。下記の `throwsException` の範囲を参照)。止まらない物(スピナー・シマーの骨組み)を範囲から外したいときに、それを含まない要素を渡す |
| `quietSeconds: 秒` | 画面がこの時間のあいだ変わらなければ「止まった」とする**基準**。範囲 0.1〜5 秒。省略時の既定は**アプリの UI フレームワークで決まる**: iOS の Compose Multiplatform(と判定できないとき)= 0.8 秒・iOS のそれ以外のフレームワークと Android = 0.5 秒。根拠は慣性の終わりに出る描画の間隔の最大の実測(CMP の 1px ずつの這い 650ms・SwiftUI 368ms・Android の負荷時 385ms)に約 1.2 倍の余裕。実測は PT-3.34 |
| `waitSeconds: 秒` | 待ち全体(`selector` の要素の解決 + 画像 + 木)の**上限**。要素が見つからないときは、この時間まで探してから失敗する。省略時 15 秒(`waitForDisplay` / `waitForClose` / `appIs` と同じ)。範囲 0〜60 秒 |
| `throwsException: Bool` | 既定 true。上限までに止まらなかったとき true = ステップが失敗してシナリオ中断・false = ステップは通り、注記 `settle-not-reached` を残して `false` を返す。**効くのは時間切れだけ**(下記) |

- **比べる範囲は、各辺を 10% ずつ除いた内側**。スクロールバー・インジケータのフェード、ステータスバー、ホームインジケータは、本体の動きが止まったあとも変わり続けるため(画面全体のときも要素の枠のときも同じ)。**例外は文字だけの要素(`staticText`)を渡したときで、枠全体を比べる**(縁のインジケータを持たず、末尾の桁は右端の数 pt にしか無い。`BridgeAPI.waitForSettleRegion`)
  - iOS の横向きは撮影の画素が縦のままなので、撮影の向きの申告で回して画面に見えている範囲を比べる。向きが言えない回は範囲を切らず画面全体を比べる(削りも最後に変化した矩形も無し)
- **`throwsException: false` は時間切れだけを通す。範囲の要素が見つからないときは、どちらの値でも必ず失敗する**(DR-34「`optional:` / `throwsException: false` の廃止」の例外。どの引数も存在しない要素を通さない方針は変えず、
  この1コマンドの時間切れに限って許す。docs/shirates-parity.md の「名前の相違」の `optional:` の行は据え置き)
- **失敗文言は事実だけ**: 画像の段は `the screen kept changing for N s (last change at x, y, w×h)`(最後に変化した矩形)・
  木の段は `the screen was still but the accessibility tree kept changing for N s (changing: …)`(止まらなかった要素)。
  要素を探すのに上限の大半を使い、残りが `quietSeconds` より短かったときは「変わり続けた」とは言わず
  `only N s of waitSeconds was left after finding the element, shorter than quietSeconds (Q s)`(`waitSeconds` 自体が短いときは
  `waitSeconds is shorter than quietSeconds …`)。座標は小数1桁に丸める。
  画素を比べない端末では `the accessibility tree kept changing for N s (changing: …)`、要素が動いて確かめ直す時間が無ければ`the element moved or resized while it was being watched, …`。
  どちらの段で何秒変わり続けたかが分かれば、止まらない物を範囲から外す(`selector` を絞る)か `quietSeconds` / `waitSeconds` を調整する
- **判定はブリッジの中で完結し、画像はホストへ出さない**。`POST /waitForSettle` に `{region?, quietMs, timeoutMs}` を送り、
  `{settled, elapsedMs, frames, lastChangeRegion?, comparedPixels?}` が返る(`comparedPixels: false` = 画素を比べていない)。経路:
  - **iOS は inapp-boost モード(既定)でも、撮影は常に XCUITest ランナー**。in-app のスクリーンショットはアプリ自身の描画しか写さず
    (キーボード・システムアラート・他プロセスが無い)、アプリの中で撮り続けるとメインスレッドを塞ぐため。木の同期だけは次のステップを
    解決するドライバで行う(inapp-boost モードなら in-app ブリッジの木)。
  - **Android は instrumentation ブリッジの中で撮る**。実機は続けて撮り、エミュレータは 50ms・変化している間は 50→100ms・
    窓の中ほどと終わり(エミュレータのスクリーンショットはホストの CPU を使うため)
- `ft_batch` も `waitForSettle` を同じ引数で受ける。他ツールの `waitForAnimationToEnd` は `UnavailableCommands` が受け止め、
  `waitForSettle()` を案内する(別名は置かない)

## テキスト・値の検証

`text…` はラベル(表示文字列)、`value…` は入力欄などの値を見る。

**対象は「直前に掴んだ要素」で、セレクタは検証コマンドに渡しません**(2026-08-04)。
まず `select`(または `exist` / `tap` など)で掴み、そのうえで検証します。
**次の3つはまったく同じ意味**で、記録されるステップもデバイス往復の回数も同じです:

```swift
select("#btn_ok").textIs("OK")                  // 戻り値へチェーン
select("#btn_ok"); lastElement.textIs("OK")     // 掴んだ要素を明示
select("#btn_ok"); textIs("OK")                 // 暗黙(直前に掴んだ要素)
```

引数は、肯定形が `(期待値, visibility:, strict:, waitSeconds:)`、否定形が `(期待値, strict:, waitSeconds:)`、空判定が `(strict:, waitSeconds:)`(`textMatchesDateFormat` は `strict:` を取らない)。
**セレクタを渡す形 `textIs("#btn_ok", "OK")` はありません**(コンパイルエラーになります)。
暗黙形(`textIs(…)` 以下の `text*`・`value*` と `idIs`)の期待値が**セレクタに見える**(`#id` の形・`||` か `>>` を含む)ときは、検証せずに失敗します。その文字列そのものを期待値にするときはチェーン形(`select(…).textIs("#id")`)で書きます。

| 肯定 | 否定 | 判定 |
|---|---|---|
| `textIs` / `valueIs` | `textIsNot` / `valueIsNot` | 完全一致 |
| `textContains` / `valueContains` | `textContainsNot` / `valueContainsNot` | 部分一致 |
| `textStartsWith` / `valueStartsWith` | `textStartsWithNot` / `valueStartsWithNot` | 前方一致 |
| `textEndsWith` / `valueEndsWith` | `textEndsWithNot` / `valueEndsWithNot` | 後方一致 |
| `textMatches` / `valueMatches` | `textMatchesNot` / `valueMatchesNot` | 正規表現(**部分一致**。全体一致は `^…$`)。**不正なパターン(括弧の閉じ忘れ等)は実行前に失敗する**(否定形が「一致しない = 成立」で永久に緑になるのを防ぐ。セレクタの `textMatches=` と `thisMatches` も同じ) |
| `textMatchesDateFormat` / `valueMatchesDateFormat` | — | 日付書式(`"yyyy/MM/dd"` 等・DateFormatter の記法) |
| `textIsNotEmpty` / `valueIsNotEmpty` | `textIsEmpty` / `valueIsEmpty` | 空でない / 空 |

- **secure の欄(`secureTextField`、および型で申告せず値が `•` だけの入力欄 = iOS の Flutter / CMP のパスワード欄。実体の View・DOM は型を信じ、期待が `•` を含めば当てない)への否定の `text*` / `value*`(`valueIsNot`・`valueContainsNot`・`textIsNot` 等。空判定は除く)は「比べられない」として赤**(DR-302)。OS は伏せ字しか返さず、否定は入れた値を読まずに常に成り立つため。肯定の `valueIs` と同じ文と対処。読んだ値が伏せ字の文字だけで、期待が空でも伏せ字だけでもないときに限る。期待が伏せ字の文字だけ(`valueIsNot("•••")` 等。長さの確かめ)・期待が空(空でないことの確かめ)・読んだ値が伏せ字の形でない(iOS の `textIsNot` はパスワード欄でも label を読むので、中身を見ずに成功する。注記 `text-assert-ignored-value` が付くのはラベルの無い欄だけ = 中身は `value*` で確かめる)ときは通常の判定。
- **ラベルが無く値を持つ要素への否定・空判定の `text*`(`textIsNot`・`textIsEmpty` 等)は中身を比べずに成立する**。合否は変えず注記 `text-assert-ignored-value`(値は文言に出さない)。
- **日付書式は、解釈した日付を同じ書式で書き戻して元と一致したときだけ成功**(`yyyy/MM/dd` に `2026/7/5`・前後の空白は失敗。空白の種類の違いは許す。`thisMatchesDateFormat` も同じ)。書式の引用符の外にタイムゾーンの記号(`z Z O v V X x`)か4つ以上続く `S`(ミリ秒より細かい桁)があるときは解釈できれば成功。曜日が日付と合うかは見ない。
- **比較は「見た目が完全に一致していれば同じ」**(2026-08-09)。実データには目に見えない文字が
  紛れるので(ゼロ幅・双方向制御・ソフトハイフン等)、それらは無視する。一方**見た目が違うものは
  別物**として扱う —— 半角スペースと全角スペースは違うし、連続空白も両端の空白も残す。
  `👨‍👩‍👦` と `👨👩👦`、`❤️` と `❤` も別物(結合子・異体字セレクタは書記素クラスタを作るので残す)。
  **`strict: true` を渡すと一切正規化しない**(`textIs("OK", strict: true)`)。
  **肯定・否定・空判定・`idIs`・`thisIs` のすべてが同じ規則**を通る —— 片方だけ素の比較だと
  「`textIs("x")` が通るのに `textIsNot("x")` も通る」という矛盾した組が作れてしまう。
  空判定は見た目基準なので、**ゼロ幅だけの文字列は「空」**(空白は幅があるので空ではない)。
  **値・ラベルの無い要素(未入力の欄の value は a11y で無い)は空文字として比べる** —— `valueIs("")` は `valueIsEmpty()` と
  同じ欄で緑・`valueIsNot("")` は赤。**`value` 系だけ** —— `text` 系と `idIs` は値の無い要素を空と読まない(iOS の入力欄はラベルを持たないので、空と読むと中身の入った欄に `textIs("")` が通る)。読み出した値に当てる `thisIs` 系とセレクタの `value=` も値の無い要素に一致しない。失敗文は無い値を `(no value)` と書く(`"nil"` と書くと欄に nil と入って見える)。
  `id` も正規化する —— 実アプリの id には日本語が現れる(Apple マップのキーボード候補が
  `焼いて` 等をそのまま identifier にしている実測)。
  不一致で落ちたときは、失敗文が**どちらの規則なら一致したか**を必ず言う ——
  `(normalized comparison: matches / strict comparison: does not match)` なら、
  差は見えない文字だけなので `strict: true` を外すか期待値を直せばよい。
  **セレクタの照合は規則が違う**(あちらは「見つける」ためのものなので、両端をトリムし、
  空白の種類を問わず吸収し、連続空白を1つに畳む。**ただしワイルドカードの側の空白は書いたとおりに残す** ——
  `"投稿 *"` は「投稿 」で始まるラベルだけに当たり、タブ「投稿」には当たらない。前方一致は末尾・後方一致は先頭・
  部分一致は両端の空白を残し、完全一致とワイルドカードの無い側の端は従来どおり切る)
- 要素は在る前提で、**タイムアウトまで値の変化を待つ**(値の変化待ちに使える)
- 否定系と Empty 系は**可視性を見ない**(「見えていないこと」は画面照合できないため)
- **これらに `scroll:` は無い**。静止した画面を詳細に検証するためのもので、条件が揃うまで自動で
  スクロールしてほしくないため。画面外のテキストは先に `scrollTo` で送ってから検証する

`exist` の戻り値には同じ検証をチェーンできる:

```swift
exist("#total")
    .textStartsWith("合計")
    .textEndsWith("円")
    .idIs("total")        // 解決した要素の id 検証
```

**「その要素」を検証するコマンドはすべてチェーンできます**（`textIs` / `textContains` /
`textMatches` などテキストの全対称、`valueIs` 以下の value の全対称、`enabledIsTrue` / `enabledIsFalse` /
`checkIsON` / `checkIsOFF`、掴んだ要素の id を見る `idIs`、画像のラベルを見る `imageIs`）。**同じ集合がそのまま暗黙形
(1引数の自由関数)にもなっています** — チェーンで書けるものは必ず暗黙形でも書けます。

チェーンできない = 暗黙形も無いのは**要素を1つに定めないコマンド**だけです（`exist` / `notExist` /
`countIs` / `screenLooksLike`）。`screenLooksLike` は画面の説明文を、他はセレクタを取り続けます（`exist` は掴む側なので当然セレクタが要ります）。

### 掴んだ要素の値を読む(`.text` / `.value` / `.id`)

`exist` の戻り値からは**値そのもの**も取り出せる。期待値をシナリオに書き切れないとき
(注文番号を控えて後の画面で照合する・画面に出ている合計を計算に使う)に使う。

```swift
var 注文番号: String?

scene(2, "注文を確定して注文番号を控える") {
    action { tap("#btn_order") }
    .expectation {
        select("#txt_order_id").textStartsWith("注文番号:")   // ← 先に**値を確定させてから**読む
        注文番号 = exist("#txt_order_id").text
    }
}
scene(3, "確認画面にも同じ注文番号が出る") {
    action { tap("#tab_orders") }
    .expectation { select("#txt_confirm_order_id").textIs(注文番号 ?? "") }
}

exist("#txt_total").text.thisContains("1,200")   // thisIs 系へそのまま繋がる
```

- 値は **`exist` が照合した時点のもの**で、`.text` を読んでも**画面を取り直さない**
  (追加のデバイス往復もステップ記録も発生しない)。最新の値が要るなら `exist` を書き直す
- **更新途中の画面をいきなり読まない**。要素自体は先に存在するので `exist` は即座に成功し、
  **古い値を掴む**。上の例のように `textIs` / `textStartsWith` 等で値を確定させてから読む
- **要素を掴めなかったとき・失敗後にスキップされたとき・dry-run では nil**
  (「掴めなかったのに値が読める」状態を作らないため)
- **掴めたかどうかは `.isEmpty` / `.isNotEmpty` で見る**。
  `.text == nil` で代用しない — **ラベルを持たない要素を掴んだとき**に「空」と誤判定する

```swift
let e = select("#txt_total")
if e.isNotEmpty { 合計 = e.text }   // 無い・見えていなければ空要素なので読まない
```

- `.text` は要素の表示テキスト(ラベル)、`.value` は値、`.id` は identifier
- **検証したくない(レポートに検証ステップを残したくない)ときは `exist` の代わりに `select` を使う**。
  `select` は掴むだけで、検証ステップとしては記録されない(可視性は既定で確かめ、見えなければ空要素を返す)。使い方は同じ(`select("#txt_total").text`)

### チェーンした検証の初回判定(掴んだ値を先に見る)

`exist(…)` / `select(…)` / `lastElement` にチェーンした検証は、**まず掴んだ時点の値で判定**し、
満たしていればデバイスを見に行きません（ステップは通常どおり記録され、説明に
`(from the grabbed value)` が付きます）。**満たしていなければ従来どおり**取り直しながら
タイムアウトまでポーリングします。

```swift
let total = exist("#txt_total")
total.textIs("1,200")                 // 掴んだ値が "1,200" なら往復 0 回(可視性検証を切った run・否定形の場合)
tap("#btn_reload")
total.textIs("1,500")                 // 掴んだ値は古い → 取り直して "1,500" になるまで待つ
```

- **3つの書き方すべてに効きます**（チェーン / `lastElement.textIs(…)` / 暗黙の `textIs(…)`）。
  掴んでいない状態で暗黙形を書くと空要素 + 警告になり、検証は落ちます
- **`checkIsON` / `checkIsOFF` は対象外**です（「checked を実際に観測したか」の追跡が
  デバイス経路にあり、飛ばすと *状態を持たない要素を指している* 誤用警告が出なくなるため）
- **可視性照合が走る run（実行プロファイルの `fmTextVisibilityCheck` か `ocrTextVisibilityCheck` が true）では、可視性を見る肯定形は対象外**です。`visibility: .any`・否定形・空判定・`idIs`・`enabledIsTrue` / `enabledIsFalse` は、この run でも掴んだ値で先に判定します
  （見えているかは掴んだ値から言えないので、覆われ検出が静かに消えないようデバイスを見ます）
- **注意**: 掴んでから時間が空くほど「古い値のまま通る」向きの誤りが増えます。とくに
  `lastElement` は掴んだ場所から離れるほど危険です（`textIs` は *期待どおりになるまで待つ* 検証なので、
  古い値が偶然期待に一致すると待たずに通ります）

### 直前に掴んだ要素(`lastElement`)

戻り値を受けていなくても、**直前に掴んだ要素**は `lastElement` で読めます。

```swift
select("#txt_total")
lastElement.text.thisContains("1,200")     // 変数に受けなくても読める
tap("#btn_order")
lastElement.idIs("btn_order")              // 操作コマンドも掴んだ要素を差し替える
```

- **差し替えるのは要素を1つに定めて解決したコマンド**(`select` / `exist` / `tap` / `type` /
  `waitForDisplay` / テキスト・値の検証など)。**`notExist` / `countIs` は差し替えません**
  (要素を1つに定めないため。直前に掴んだ要素がそのまま残ります)。
  セレクタを取らないコマンド(`swipe` / `launchApp` 等)も差し替えません
- **`.text` / `.value` / `.id` は掴んだ時点の凍結値**です(`exist` の戻り値と同じ契約)。
  **掴んでから読むまでにスクロール・タップを挟むと、古い値・古い座標を読みます**。
  値を読むのは掴んだ直後だけにし、離れた場所で使うなら変数に受けてください
  (`let e = select(…)`。そのほうが読み手にも「いつの値か」が見えます)
- `.textIs(…)` 等の**チェーンは掴んだ値で先に判定し、満たしていなければ取り直します**
  (上記「チェーンした検証の初回判定」)
- **掴めなかったコマンドは空要素で上書きします**(前の要素が残ると、別の要素の値を
  「今掴んだもの」として読んでしまうため)。**scene を跨ぐと空**になります
- **一度も掴んでいない状態で読むと空要素+警告**が出ます(黙って通る形にしないため)。
  その空要素にチェーンした検証は必ず落ちます

## 画面に依らない値の検証(thisIs 系)

API 応答・計算結果など**デバイスに触れない値**の検証。文字列・数値・Bool・Optional に直接生え、
失敗すれば他のコマンドと同じく 1 ステップとして記録されシナリオを中断する。

```swift
let 合計 = httpRequest("https://api.example.com/total").text   // API から取った値など
合計.thisContains("1,200")
合計.thisStartsWith("合計")
(10 * 3).thisIs(30)
"2026/07/27".thisMatchesDateFormat("yyyy/MM/dd")
在庫数.thisIsGreaterThan(0)
```

| コマンド | 判定 |
|---|---|
| `thisIs(値)` / `thisIsNot(値)` | 一致 / 不一致 |
| `thisIsTrue()` / `thisIsFalse()` | Bool |
| `thisIsEmpty()` / `thisIsNotEmpty()` | 空文字 |
| `thisIsBlank()` / `thisIsNotBlank()` | 空白のみ(空文字も blank) |
| `thisContains(Not)` / `thisStartsWith(Not)` / `thisEndsWith(Not)` | 部分・前方・後方一致 |
| `thisMatches(Not)` / `thisMatchesDateFormat` | 正規表現 / 日付書式 |
| `thisIsGreaterThan(OrEqual)` / `thisIsLessThan(OrEqual)` | 数値比較(数値に解釈できなければ失敗) |

文字列の比較は画面の文字の検証(`textIs` 等)と同じ規則(`TextNormalization.text`)で、比べる前に見えない文字(ZWSP・BOM 等の
単独で立つ書式文字・制御文字・既定で無視される文字 = 異体字セレクタ・CGJ 等。文字の後ろの表示の切り替え FE0E / FE0F は ASCII でない絵文字の後ろとキーキャップのときだけ残し、字形を変える IVS は残す = `TextNormalization.keepsPresentationSelector`。セレクタの事前の除外も同じ規則)を値と期待値の両方から除外し、見える空白(半角・全角・改行)は残す。
正規表現(`thisMatches` / `textMatches` / セレクタの `textMatches=`)は**パターンを書き換えず**、値の「素のまま」と「見えない文字を除外した後」の両方に当て、どちらかで一致すれば一致(否定形はどちらにも一致しないとき成立。`TextNormalization.regexMatch`。`strict:` は素のままだけ)。パターンから文字を消すと空になる・量指定子が前の文字へ移る・`[]` に化ける(46周目)。セレクタの検査と解析は見えない文字を外した後の文字列で行う(正規表現のフィルタの値は書いたまま = `FTSelector.withoutInvisible`)。
**正規表現の検証(`textMatches` / `valueMatches` / `thisMatches` と否定形)の空のパターン(空白だけ・見えない文字だけを含む)・`type("", replace: false)`・DSL の `scrollFrame:`(構文の誤り・代替)・`irregularHandler` / `iosAlertHandler` の宣言の誤り(空の分岐・`*` と見えない文字だけ)・`swipeElementToElement` の終点の誤りも比べる前(宣言の時点)に失敗する**。ft_batch の明示の `''`(セレクタ・scrollFrame・dismiss)は「省略」と読まず断る。
**`type` の本文は1000文字(書記素。`BridgeAPI.maxTypeCharacters`)まで** —— 超えると打つ前に失敗する(DSL は `executeAction` の入口・MCP は `ft_type` の入口。`ft_batch` の type は DSL と同じ入口)。ランナーの `typeText` は約 18〜28ms/字で、読み返しの打ち直しを含めても 75 秒の見張りに収める字数。長文は `type` を分け、後ろの手に `replace: false` を付けて追記する。
**含む・前方・後方一致(と否定形)の期待値が空(空文字・空白だけ・見えない文字だけ)なら比べる前に失敗する**(`EmptyExpectation.refusal`。
要素の検証 `text*` / `value*` も同じ。DR-46 = 何にでも緑になる検証を書かせない)。
「空白のみ」は見えない文字を除外した残りが空白だけか(`TextNormalization.isBlank`。セレクタの空の判定と共有)。

## 検証していないシナリオの検知

`expectation { }` に**アサーションが1つも無い**と、レポートとログに警告が出ます(失敗にはしません)。
`action` に全部書いて `expectation` には `tap` だけ置いた・`exist` のつもりで `select` を置いた、は
どちらもコンパイルも実行も通り、**アプリがどう壊れても緑**になるためです。
**シナリオ全体でアサーションが0本**ならさらに強い警告が出ます。

- 数えるのは `exist` / `notExist` / `textIs` 以下の検証コマンドと `thisIs` 系・`appIs`
  (= `verify` が数えるものと同じ)。`select` は検証ではないので数えません
- **`ios { }` / `android { }` / `ifCanSelect { }` の中身が実行されなかった**ときは警告しません
  (中に何が書かれているかは実行しないと分からないため。`expectation { android { notExist(…) } }`
  を iOS で回しても黙ります)
- **`fleetest run --dry-run`(MCP は `ft_dry_run`)ならデバイス無しで判定できます**。
  デバイスを触る前にここで落とすのが安上がりです。**dry-run は `ifCanSelect` の成立側と
  `.ifElse` 側の両方を列挙する**(デバイス実行では片側しか走らないが、列挙なら両側のセレクタ
  構文誤り・台帳に無い `#id` をここで返せる)ので、両側とも検証が無ければ警告します

## `#x` は placeholder も引く

`#x` は **identifier で1件も引けなかったときだけ** placeholder が `x` の要素を引きます
(2026-08-15)。入力欄は**指す手段が経路で割れる**ためです —— HTML の id は
XCUITest が読む a11y には出ませんが placeholder は出ますし、Android は WebView の版で
id と placeholder が入れ替わります。同じ欄が実行モードや OS 版で指せたり指せなかったり
するのを、シナリオ側ではなくセレクタ側で吸収します。

```swift
type("#WebView 入力", "hello123")   // id が無い WebView の入力欄も placeholder で掴める
```

- **identifier が当たったらそちらだけ**を使います(placeholder は受け皿)。混ざらないので
  `#x` の引き方(identifier か placeholder か)が経路で変わることはありません(`#x[2]` の序数が、iOS の in-app の木と XCUITest の木の並びの違いで別の要素を指すことはある = 下記)
- placeholder だけを狙いたいときは従来どおり `placeholder=x` と書けます
- **素のラベル(`x`)は placeholder を引きません**。外れたときに、同じ文字を placeholder に持つ欄がただ1つあれば失敗文が `placeholder=x` を案内します(DR-378)

## セレクタの綴り誤りの検知(dry-run)

MCP の `ft_*` が返した木(`ft_snapshot`・操作の `snapshotAfter`・`ft_scroll_to`・`ft_batch` 等)の `#id` はプロジェクトの台帳
(`<プロジェクト>/.fleetest/selector-inventory.json`)に貯まり、**dry-run がシナリオ中の `#id` と
突き合わせて**、どのスナップショットにも無い id を警告します(失敗にはしません)。

- **撮っていない画面については何も言いません**(台帳が無い・そのプラットフォームの記録が無いときも同様)。
  「知らない」を「間違い」と言わないための設計で、セレクタを実画面から採る原則は変わりません
- **台帳が薄いうちも黙ります**。警告が出るのは**そのシナリオが触る `#id` の 2/3 以上が台帳に在るとき**
  だけです(綴り誤りは「多数の正しい id に少数の誤り」という形で出るため)。1画面しか撮っていない
  状態で既存シナリオを一括 dry-run すると、他画面の id を全部疑って**44/47 が誤警告**になったため
  (2026-08-03 の実測)
- 対象は**完全一致の `#id` だけ**。ワイルドカード(`#row_*`)とラベルは対象外です
  (ラベルは文言変更で普通に変わるため)。例外として、型を書かない完全一致のラベルが、撮った画面で画像にしか付いていなければ `.image&&ラベル` を案内します(DR-270。2/3 の条件は掛かりません)
- 台帳は identifier に加えて **placeholder も貯めます**。`#x` は identifier で引けなければ
  placeholder を引く(上記)ので、台帳は「`#` で指せる名前の集合」です
- 台帳は**和集合で増える**だけで、消えた id が残っても警告が増えることはありません。ただし台帳に貯める id は 5,000 件までで、
  上限に達した後に初めて撮った id は足さないので、実在しても警告に出ることがあります
- `ifCanSelect` / `repeatWhileCanSelect` の条件と `scrollFrame:` に書いた `#id` は突き合わせません

## まとめて検証(verify)

```swift
verify("注文情報が正しい") {
    select("#txt_order_id").textIs(注文番号 ?? "")
    exist("#txt_order_total")
}
```

`verify(message) { }` はブロックを実行し、**1ステップ(check)として `message` を記録する**。ブロック内で
`exist` / `textIs` などのアサーション系コマンドが**1つ以上**実行され、全て成功すれば passed。
**アサーションが0個の場合は passed でも failed でもなく inconclusive(結論なし)になる**
(検証したつもりで何も検証していないことに気付かせる)。
inconclusive はシナリオを中断しない。レポート・ログには ❓ とともに理由が出て、弱い修正提案も残る。
ブロック内のコマンドが失敗した場合は通常どおりシナリオが中断する
(その失敗が verify 自身の失敗としても記録される)。

## アプリ・OS 操作

### 既定アプリ(bundleID を省略したとき)

`launchApp()` / `restartApp()` / `terminateApp()` / `removeApp()` / `clearAppData()` が
引数を省略したときの対象は、次の順で決まる:

**ブリッジ自身(Android の `com.example.ftbridge`・iOS の XCUITest ランナー)は `launchApp` / `restartApp` / `clearAppData` / `removeApp` の対象にできない**
(撃つ前に失敗する。起動・データ消去はブリッジを自分で止める。判定は `FTCore.BridgeSelfApps` で MCP と共有)。

実行プロファイル(`runs/<name>.json` の `app`)→ アプリプロファイル(`apps/<name>.json`)→
**実行中 platform の `ios.app` / `android.app`** の順で決まる。

**`@TestClass` に `app:` は書けない**(DR-144。書くとコンパイルエラー。`@TestClass` / `@TestClass(platform: "ios")` の2形だけ)。
同じシナリオが `--profile ios-run` と `--profile android-run` でそれぞれのアプリを対象に走る
(OS で bundle ID が違っていてもクラスを複製しなくてよい)。1プロジェクトで複数のアプリをテストするときは、
アプリごとに実行プロファイル(とフォルダ)を分けるか、別のアプリへ切り替えるステップで
`launchApp("<bundleID>")`(`restartApp("<bundleID>")`・`clearAppData("<bundleID>")` も同じ)に明示する。

どちらからも決まらないとき(実行プロファイル無しの単独実行など)は明示エラーになる。
`fleetest run --app-id <bundleID>` で渡すか、`--profile` を使う。
`installApp()` の `appPath` も同じくアプリプロファイルの `<platform>.appPath` から解決される。

| コマンド | 説明 |
|---|---|
| `launchApp(appID?, url:)` | 起動(省略時は**この run の既定アプリ** = 実行プロファイル → アプリプロファイルの `<platform>.app`)。**iOS の inapp-boost モードで、シナリオの途中にこのシナリオのアプリ以外を起動すると失敗する**(in-app は注入したアプリしか駆動できない。別のアプリの手順は、そのアプリを対象にする別の実行プロファイルのシナリオへ)。**同じモードで、何も起動していないシナリオの最初の操作・検証のときに対象アプリが前面に無ければ、待ちの上限まで待ってから「launchApp() を先に」と断る**(`unlaunchedAppRefusal`)。**起動済みでも前面化ではなく、常にプロセスを終了してから起動し直す**(Android はブリッジが force-stop+起動、iOS は terminate 込み launch。エントリー画面から始まる)。`url:` を渡すと起動直後にその URL を配送する(配送の詳細・制約は `openURL` を参照)。**配送は最初の画面が描かれてから**(利用者が触れる要素が木に載るまで既定の待ち時間だけ待つ。React Native は JS が listener を登録するまで warm な URL を捨てるので、ブリッジが答えた直後に撃つと届かない。載らないまま配送したときは注記 `launch-url-before-interactive-ui`)。**起動の後の最初のロケータ操作は、解決の前に1回だけ配置の静止を待つ**(`StepExecutor.pendingLaunchSettle`。最初の1枚の後で全体が動く画面 = RN の safe area が後から効く形で、ずれる前の座標がすぐ上のボタンに当たった実測。静止した画面なら約 130ms。待っている間に動いた回は注記 `settled-after-launch`) |
| `openURL(url)` | **iOS の inapp-boost モードでは、別のアプリを開きうる URL(対象アプリの URL スキームでないもの)の配送の後、対象アプリが前面から外れる(in-app の `/status` が background か無応答)まで最大 2 秒待ってから返る**(`InAppDriver.awaitLeavingForeground`。simctl / devicectl は開いた先が前に出る前に返り、直後の tap が前面に残ったアプリへ届いていた。自分のスキームは Simulator ではインストール済みのアプリの Info.plist から読み、自アプリのディープリンクでは待たない。**実機はスキームを読めないので常に待つ** = 実機の自アプリのディープリンクは約 2 秒かかる)。起動済みのアプリへ URL(ディープリンク)を配送し、今の画面の上に遷移を積む(**アプリを再起動しない** = warm 配送。`launchApp(url:)` は逆に先にプロセスを再起動してから配送する)。配送はホスト側の外部コマンドで行う(ブリッジは経由しない): iOS シミュレータ = `simctl openurl` / iOS 実機 = `devicectl device process openURL` / Android = `adb shell am start -W -a android.intent.action.VIEW -d '<url>' <package>`。**Android は撃つ前に、対象アプリがその URL を受けられるかを `cmd package resolve-activity --brief -a android.intent.action.VIEW -d '<url>' <package>` で照会する(操作ではない。終了コードを見る)。照会が成功して対象アプリの口が無いときは package なしで配る = 別のアプリのスキームの URL が iOS と同じく届く(届いた先が別のアプリでも合否は変えない = 別のアプリを意図して開くシナリオがある。ただし**黙らない**: openURL のステップに注記 `open-url-sent-without-package`(前面のアプリが読めたら名を載せる。`OpenURLLanding.sentWithoutPackageText`)を付け、**前面が対象アプリに戻るまで**の肯定の読み・操作(exist・textIs・tap・waitForDisplay 等。locator か検証を持つステップ)が前面の別のアプリの画面で通ったら、注記 `opened-url-landed-on-another-app` で「対象アプリについては何も言っていない」と言う。否定・`select`・条件の判定は同じ事実を `absence-checked-on-another-app` が言う。`noteOpenedURLSentWithoutPackage` / `noteOpenedURLLanding`。DR-303。`launchApp(url:)` は対象外)。照会が失敗したら package を付けたまま撃つ。失敗文は1行目が事実(`failed to open the URL via am start …`。package なしで配った回は「対象アプリに口が無く package なしで配った」を1行目に足し、2行目に対処)。am の文言から撃ち直しは決めない(DR-136)**。**カスタムスキーム前提** —— Universal Links/App Links(`https://`)は AASA/assetlinks.json の取得状態に左右され、シミュレータでは Safari に流れることがある。未起動のアプリに撃つと OS がアプリを起動して開くが、想定用途ではない。**iOS の in-app ブリッジでは未起動のまま撃つと dylib が注入されずブリッジが死ぬ**ため、ドライバがブリッジ無応答を検知して注入起動してから配送し直す(利用者が意識する必要はないが、**cold start 検証そのものは in-app ブリッジでは表現できない**)。iOS シミュレータでは配送直後に SpringBoard が出す初回の確認アラート(「"<表示名>"で開きますか?」。以後は端末+アプリの組で同意が永続する)を自動了承する(XCUITest ブリッジが SpringBoard を見られるため)。XCUITest ブリッジが無いとき(in-app ブリッジ単独)は SpringBoard を見られないため自動了承できない(初回は手動でアラートを閉じる)。**確かめの後に SpringBoard へ張り替えたセッションを対象アプリへ張り戻せなかった回(開いた先が別のアプリで前面のとき)は、注記 `open-url-session-not-restored` で「セッションが SpringBoard のままかもしれない・以降の XCUITest 経由の操作が届かないかもしれない」と言う**(確かめが走った回だけ。合否は変えない)。遷移は非同期なので直後の検証は通常どおりポーリングで待つ。**配送の後に起こした対象アプリのプロセスが居なければ赤**(配送 = simctl openurl はアプリと話さずに成功するので、処理の途中で落ちても緑のまま返っていた。照会は Simulator と Android の `appProcessEvidence`・iOS の実機は聞けないので次の操作で赤)。**openURL の後に inactive のまま上限に達した理由が前面のシステムアラートなら、「別のアプリが開く途中」と言わずアラートを名指し、`failureKind` は `system-ui-covered`** |
| `restartApp(appID?)` | 指定したアプリを終了してから起動。ほかのアプリは終了しない(プロセス内状態のリセットに)。省略時の既定アプリは `launchApp()` と同じ解決 |
| `terminateApp()` | 終了。**直後の `ifCanSelect` / `repeatWhileCanSelect` は「無い」(不成立)** —— 止めたのはこのシナリオなので画面を読めなくても失敗にしない(記録の注記 `note` に `the app was stopped by terminateApp`)。解けるのは、止めたアプリを起こしうる操作(対象アプリの `launchApp` / `restartApp`・`tapAppIcon`・`openURL`・`tap`・`doubleTap`・iOS の `back`)が失敗せずに記録されたときだけ。後続の失敗は「クラッシュしたかも」でなく止めた事実を言う。**Android では、止めたまま(起動の手がまだ無い)・プロセスが居ない・対象が今の画面の木に無いのそろったステップを、探さずに撃たずに断る**(`StepExecutor.stoppedAppRefusal`。`failureKind` は `app-stopped-by-session`。`scroll:` 付きでもランチャーを送らない。今の木にある対象(ランチャーのアイコン等)は撃つ・否定の検証は断らない)。**iOS の xcuitest ランナー(XCUITest の木を直接読む構成)は、止めた後の読みを `StoppedAppRefusal`(`failureKind` は `app-stopped-by-session`)で断る**(以前は「まだ launch していない」と同じ 409 = `driver-error` だった)。`select` は失敗させず空要素を返し、次の検証がこの素性で赤になる(Android と同じ)。空要素の skipped の理由も止めた事実を言う(`the app under test is not running — this scenario stopped it with terminateApp(); select returned an empty element`)。**止めたまま(Android)なら `home` / `back` / `appSwitcher` を挟んでも前面の門は断らず、`notExist(…, scroll:)` も探索に入らず(ランチャーを払わず)`scroll:` なしと同じ枝で注記つきで通す。`ifCanSelect` / `repeatWhileCanSelect` の不成立にも `the app was stopped by terminateApp` の注記が付き、提案欄の「never matched」に数えない。`select` と `notExist` は `absence-checked-on-another-app`(iOS の止めた後の否定の検証は `absence-on-stopped-app`)。`keyboardIsNotShown` も否定の検証として同じ扱い(iOS の止めた後も注記つきで通る。DR-301)。止めずに `home` / `back` で離れた後の `keyboardIsNotShown` は `notExist` と同じく前面の門で断る(両 OS)** |
| `installApp(appPackageFile?)` | アプリをインストール(iOS: `.app` / Android: `.apk` または `.apks`。`.apks` は bundletool が要る)。**実行はオーケストレータ(親プロセス)が行う**。パス省略時はアプリプロファイルの `<platform>.appPath` を親が解決する(明示引数 > プロファイル)。プロファイルにも `appPath` が無ければ明示エラー。Android で別の鍵の署名の同名パッケージが入っていて(`INSTALL_FAILED_UPDATE_INCOMPATIBLE`)入れ直すのは Emulator か debuggable ビルドのときだけ(アンインストールでデータが消えるため。物理端末のストア版・判別できないときは消さずに失敗し `adb uninstall` を案内。入れ直したことは1行の通知になり、run ではステップの `⚠️` ログ行(`installApp()`)とワーカーのログ行(自動インストール)・`ft_install` では応答の本文・`fleetest install` では stderr に出る。`ft_*` の自動インストール(プロファイルの autoInstall)は iOS だけの経路なのでこの通知は出ない)。iOS の inapp-boost モードでは simctl install で常駐ブリッジが道連れに終了するが、直後の `launchApp()` が再注入し直すので、続けて `launchApp()` を呼べば問題ない。オーケストレータ無しの単独実行(`fleetest-scenarios run` を直接叩く等)では従来どおり明示引数が必須(省略時は明示エラー) |
| `removeApp(appID?)` | アプリをアンインストール。省略時は起動中アプリの既定 bundleID/package(`launchApp()` 引数なしと同じ解決)。**入れ直しても権限は戻らない**(iOS シミュレータ実測): 削除→再インストールしても TCC(位置情報等)の許可が残り、許可ダイアログは**再び出ない**。実機の挙動とは違うので「入れ直せば初回状態」を前提にしたシナリオは書けない —— 権限から戻したいなら `clearAppData()`。**自分自身の SUT を消すと、以降のシナリオ実行と in-app ブリッジが壊れる**ので、テスト対象アプリに対して呼ぶのは慎重に |
| `clearAppData(appID?)` | アプリは残しデータだけ消す(再インストール不要)。**止めた後の扱いは `terminateApp()` と同じ**(起動していない間の `notExist` は別アプリの木を読んだ注記つきの ✅。launchedBundleID を捨てる)。初回起動・オンボーディング・権限ダイアログの再現に使う。**権限(iOS の TCC / Android の実行時権限)も未許可へ戻す**ので、権限ダイアログが再び出る。**iOS の実機ではアプリを入れ直して消す**(データだけ消す手段が無いため。注記 `reinstalled-to-clear-data`。入れ直す元にアプリプロファイルの `appPathPhysical` が要り、入れ直せないとき —— 元が無い・別のアプリ(bundle ID 違い)・Simulator 用ビルド(`DTPlatformName` = iphonesimulator。実機へは署名違いで入らない)・Info.plist を読めない —— はアンインストールせずに失敗する。判定は `FTCore.ReinstallPackageCheck` で `ft_clear_app_data` と共有)。Android は `pm clear` 相当。**NSUserDefaults / SharedPreferences は消える**(iOS は消す前に各設定のドメインを cfprefsd に消させる。cfprefsd は起こし直さない = 起こし直すと以後の `setAppearance` がアプリへ届かなくなる)。**キーチェーン(iOS)/ Keystore(Android)に置いた値は消えない** — オンボーディング判定をそこに置いているアプリは初回起動が再現しない。**iOS Simulator の WebView の Cookie も消えない**(デバイス全体の共用の保存先。注記 `webview-cookies-kept`) |
| `home()` | ホーム画面へ。**iOS の inapp-boost モードでは、対象アプリが前面から外れたのを確かめてから返る**(`AppAttachDriver.home`。外れなければ押し直し、3回とも前面のままなら 422 `the home gesture was sent 3 times but … is still in the foreground` で失敗。Simulator でスイッチャーから押すとアプリへ戻る形を拾う。xcuitest モードはランナーが同じ確かめをする)。**また、iOS の inapp-boost モードと Android では、`home()`・`appSwitcher()`・`tapAppIcon()`・`openURL()`・`launchApp(url:)`・`back()` の後、アプリが前面に無い間はアプリを読む・触るステップを撃たずに断る**(`StepExecutor.appLeftRefusal`。**`back()` 自身も撃つ前に門を通る**(iOS の inapp-boost の back は XCUITest のセッションを向ける activate を挟み、背面のアプリを前面へ引き戻していた)。前面かは「実行プロファイルのアプリか、最後に起こしたアプリのどちらか」が前面かで聞く。**Android は「無い」で通る側 = `notExist`・`countIs 0`・`select`・条件の判定と、対象アプリでない面を動かすスクロールの送り(`scroll*` 系・今の画面に対象が無い `scrollTo`)だけを断る**(`AbsenceStep.passes`・`scrollSendWouldHitOtherApp`。Android の木は前面の画面そのものなので、ランチャーを読む・押すのは人にもできる)。前面かは iOS は XCUITest の画面を動かさない照会・Android は主ドライバの前面のアプリの読みで聞き(`StepExecutor.foregroundProber`)、ステップの待ち(`ifCanSelect` は `waitSeconds`)の間は 0.5 秒おきに聞き直す。前面と答えたら以後は聞かない・照会が答えなければ断らずに次のステップで聞き直す・Simulator ではプロセスが居なければ(落ちた)断らずに従来の経路へ渡す。`failureKind` は `app-in-background`、スイッチャーが前面なら `system-ui-covered`。`ifCanSelect` の判定も同じ門を通る)|
| `back(settle:)` | 前の画面へ戻る(**iOS で、このシナリオが対象アプリを止めた後(`terminateApp`・`removeApp`・`clearAppData` の後に起動の手が無い)・最後に起こしたのが対象アプリ・そのプロセスが居ないときは撃たずに断る**(照会は止めた後だけ。生死を照会できない実機の inapp-boost モードは「止めた後にアプリを起こしうる操作が無い」ことを根拠にする。back はアプリを起こしてしまう = inapp-boost モードは XCUITest の activate が in-app ブリッジ無しで起こす。`failureKind` は `app-stopped-by-session`。`notRunningAppBackRefusal`)。Android = 戻るキー / iOS = **ナビゲーションバーの戻るボタン、無ければ左端エッジスワイプ**(ナビゲーションの積みが全部根で、in-app の木に戻るボタンが無いときは、XCUITest の木に戻る途中のボタンが残っていても押さず `back-no-gesture` を言う)。エッジスワイプの高さは、道筋が押せる要素の枠を横切らない高さを真ん中から外へ探す = `BackEdgeDragLane`。interactive pop が成立しない画面ではタッチが道筋の下の要素へ渡り、真ん中固定では SwiftUI の送信ボタン等を押していた。空きが無ければ真ん中。**左端のスワイプ(戻るボタンが無い画面)の後も識別子の組が前と同じなら、注記 `back-stayed-on-screen` で「同じ識別子の画面になった・戻っていなければスワイプが中身に届いたかもしれない・どこに着いたか確かめて」と言う**(`BackEffect.stayedOnSameScreen`。同じ種類の画面を積んだ遷移でも同じ組になるので言い切らない・合否は変えない。**前の木の識別子が 3 個未満の画面、または前の木に `BackButton` がある(= 押して戻る)画面では立たない** = 黙るだけで「戻れた」とは言っていない)。 前の木が WebView の委譲(XCUITest)の木で後の木が in-app の DOM の木のときは、後の木が WebView の中身の識別子を足して持つので「前の識別子が後に全部残る」で比べる。**WebView 画面でも前後は同じ経路の木で比べる**(`AppDriver.observationSnapshot()` = 委譲の待ちを払わない in-app の生の木。以前は前が委譲の木・後が DOM の木で、効かなかった back に注記が出ず、前の読みに約 2.35 秒払っていた)。**Android は back の後の木の持ち主(前面のパッケージ)が対象アプリでなくなったら、注記 `back-left-app` で「アプリを抜けた・以降のステップは前面にあるものに対して走る」と言う**(`BackEffect.leftTheApp`。最初の画面での back はランチャーへ抜ける。合否は変えない。持ち主が読めないとき・権限やインストーラ等のシステムのダイアログ(`ForegroundState.systemDialogPackages`)が手前に出ただけのときは立たない)。**back を撃つ前から木の持ち主が対象アプリでなかった(`terminateApp`・`clearAppData`・`home()` の後)ときは、back-left-app も他の back の注記も付けない**(アプリを抜けたのは back ではない。`BackEffect.startedOutsideTheApp`)。**続くステップの失敗で「Another window is in front of the app」の ⚠️ が出るとき、直前のステップがこの注記の付いた back() なら「the preceding back() left the app」を添える**。**iOS で back の前の木にあった押せる要素(前面のメニュー・ポップアップの項目)だけが後の木から消え、残りの識別子は同じなら、注記 `back-closed-layer` で「層を閉じただけかもしれない・もう一度 back() の前に画面を確かめて」と言う**(`BackEffect.closedLayerOnly`。消えた要素が全幅の行を含む・画面の半分を超えて散らばる形(タブバーのあるアプリで詳細から一覧へ戻った遷移)は層と見なさない。言い切らず注記止まり・合否は変えない)。**inapp-boost モードでは、前の木にモーダルの申告(`modalScope`。メニュー・アクションシートの間は裏の画面が木から外れる)があり、後の木で消え、in-app ブリッジのナビゲーションの積みの段数が前後で同じときも同じ注記を付ける**(`BackEffect.closedModalOnly`。前の木にモーダルの申告がある回だけ照会する = 前は必ず、後は手前の注記に当たらなかったときだけ。前に段数 2 以上の積みが要る。積みを持たない画面(CMP・Flutter)・段数 1 の積みだけの画面・xcuitest モード・段が減った回・**閉じるアニメの間に後の木を読んだ回**(SwiftUI のメニューは閉じ始めてから約 1.2 秒、申告が残ったまま要素 0 個。待たない)は付かない)。**戻るボタンの無い画面で、左端のドラッグの道筋が押せる要素の枠のどれにも掛からない高さが無いときは、真ん中の高さで撃ち、注記 `back-crossed-tappables`(押せる要素を横切った)を付けて ✅**(**ただし前後の木が同じ(戻っていない)と言える回は、仮定形のこの注記でなく `back-ineffective`(iOS は識別子の組が同じなら `back-stayed-on-screen`)を付ける** = `BackEffect.noteWhenCrossed`。Android でアプリを抜けた回は従来どおり `back-crossed-tappables`)(`BackEdgeDragLane.y` = nil。撃たない案は、全幅の行が並ぶ戻れる画面の back() が全部効かなくなったので取り下げた = DR-292。戻る身振りの無い最初の画面では行を押しうる。自前の戻るがあれば `tap` する)。**戻るボタンの無い画面で、in-app ブリッジ(inapp-boost モード)が「この画面に戻る身振りが無い」と言えたら左端のドラッグを撃たず、注記 `back-no-gesture` を付けて ✅**(`BackGestureVerdict.absent` = 見える窓のナビゲーションスタックが全部深さ 1(または pop 無効)で、左端の画面端の認識器が全部オフかスタックの pop のもの。仕組みが1つも見つからない・Flutter の面がある・答えが無い(xcuitest モード・MCP・旧ブリッジ)は撃つ = 上の高さ選びのまま。照会は撃つ相手の木を読んだ後 = `BackGestureGate`。DR-294)。**Android で back の前にキーボードが出ていて、back の後にキーボードが閉じ木が同じなら、注記 `back-closed-keyboard` で「キーボードを閉じただけで画面は戻っていない・戻すならもう一度 back()」と言う**(`BackEffect.closedKeyboardOnly`。後のキーボードの状態が読めないときは立たない・合否は変えない)。**Android はキーボードが開いていると1回目がキーボードを閉じるのに消費される**(OS 仕様)。**iOS で確実に戻れるのはシステムのナビゲーションバーを持つ画面だけ** —— UIKit/SwiftUI は戻るボタン(`BackButton`)を押すので決定的。持たない画面(Compose/Flutter の独自ナビ)はエッジスワイプに落ち、**interactive pop に対応していなければ戻れない**(そのときはアプリ内の戻るボタンを `tap` する)。エッジスワイプは成立しないと同じタッチが下の要素へ渡るので、**道筋が押せる要素を横切らない高さを選び、無ければ真ん中で撃って注記する**。**直前の `back()` がキーボードを閉じただけ(注記 `back-closed-keyboard`)なら、続く失敗の ⚠️ 行が「The preceding back() only closed the soft keyboard」と言う**(`precedingStepWasBackLeftApp` と同じ形)。**直前の `back()` が戻っていない形の注記なら、続く失敗の ⚠️ 行がその back() を名指す** —— `back-no-gesture`(撃っていない)は「The preceding back() did not swipe (nothing was touched), so it did not move the app off the screen it started from」と言い切り、`back-ineffective`(直後に1回読んだ木が前と同一 = 遅れて効いた回もありうる)は「appears not to have moved the app off the screen it started from」と推量で言う(言うのは back() がしたことだけ = その後にアプリが自分で画面を替えた回は除けない)(失敗文の案内は木だけで決まり前のステップを見ないので、従っても届かない「送れ」を出しうる。言い切らない注記 `back-stayed-on-screen`・`back-crossed-tappables` の後には言わない = `precedingStepBackStayNote`) |
| `appSwitcher()` | アプリスイッチャーを開く。**ホームボタンの iPhone(SE 等。画面の寸法がホームボタン機の4種のどれかで判定・`BridgeAPI.isHomeButtonPhoneScreen`)では撃たず、そのシナリオを「対象外(skipped)」で記録する**(失敗ではない)。スイッチャーはハードのダブルプレスで XCUITest から送れない(ブリッジは設計上 422)。理由は `appSwitcher is not available on a home-button iPhone (the switcher is a hardware double-press XCUITest cannot send)`。この step 以降は skipped・結果 JSON は `skipKind: notApplicable` + `skipReason`(`passed: true`)・JUnit は `<skipped>`・レポートの Result は skipped。Android は対象外(従来どおり) |
| `rotateTo(.portrait / .landscape, settle:)` | 画面を回す。向きは **`.portrait` / `.landscape` の2つだけ**。**契約は「アプリの UI がその向きになること」**で、デバイスがどう傾いているかではない —— テストが観測できる frame と画面サイズは iOS / Android とも、Compose / SwiftUI / View-XML / Flutter / React Native のどれでもアプリ座標系で返るので、跨いで同じ意味を持つのはここまで(左右の区別は観測できないので語彙に置かない)。回した後は**向きが実際に変わるまで待ってから返る**(要求直後は古い向きが読める)。iOS の inapp-boost モードは XCUITest ブリッジで回すので、続けてアプリ側の回転アニメーションの終わりを待ち、要素の配置が回す前のままなら配置し直されるまで読み直す(`settle: false` では待たない。待ちきれなくても失敗にせず、トレース `rotate-settled` に残す)。**回転を使ったシナリオは終了時に元の向きへ自動で戻る**(Android は自動回転の設定も戻す)。**アプリが横向きを許可していないと回らない**(iOS は Info.plist の `UISupportedInterfaceOrientations`、Android は `screenOrientation`)。Android は前面の宣言(縦専用・ランチャーの nosensor 等)がその向きを禁じていれば待たずに失敗し、理由に宣言を名指す。**Android は書く回転の値を本来の向き(`dumpsys window displays` の `init=WxH`)で決める**(本来が横のタブレットは回転 0 が横 = 偶奇で決め打つと逆に回り、待ち切って失敗した。`AndroidDisplayRotation.userRotation`。run 開始時の「縦でない」警告も本来の向きと比べる)。宣言が回れるときは画面が追いつくまで待つ(上限 20 秒。負荷下の emulator は 5 秒を超えて回り切ることがある)。iOS の inapp-boost モードは **XCUITest ブリッジで端末を回す**(in-app ブリッジのシーンの回転は、React Native の画面の push で縦へ戻る・申告だけ一致して回らない回があった。iPad はアプリから自分の画面を回せない)、xcuitest モードもその接続のブリッジで回す。**回した後は木の画面の寸法で向きを確かめ**、合わなければ1回だけ撃ち直し、それでも違えば失敗にする(向きの変更は冪等なので撃ち直してよい)、Android はホスト側の adb(`user_rotation`)で回すので実機でも効く。**Android は自動回転を切る**(切らないと角度が保持されない。実測)。MCP の `ft_rotate` も、端末の本来の向き(電話は縦・多くのタブレットは横)へ回したときだけ同じ復元を行う(`autoRotateRestorePlan`。本来でない向きのまま探索を終えると自動回転は OFF のまま残る。接続が切れて作り直された場合は控えが失われ戻せない) **iOS は、対象アプリが止まっている・ホーム画面が前面(`home()` の後・`terminateApp()` の後)の間も断らず、端末の向きだけを変える**(人はアプリが止まっていても裏にあっても端末を回せる。Android と同じ。`AppAttachDriver.rotate` は前面にいないと確かめたら(プロセスが居ない・前面でないと答えホーム画面のアイコンが木にある。対象の「前面でない」だけでは言わない = 実機ではセッション外のアプリは前面でも false を返す)付け直さず(activate しない = 背面のアプリを前面へ戻さない)ランナーの `/rotate` を撃ち、ランナーはアプリの窓を読まずに `XCUIDevice.orientation` だけを設定して応答に `unconfirmed` を載せる。`rotateTo` は `StepExecutor.runsWithoutTheApp` に入っていて前面の門・止めたアプリの門を通らない)。このときアプリの UI が従ったかは確かめない(向きの確認・整定の待ちも木を読まずに飛ばす)ので、ステップに注記 `the device was rotated, but the app under test was not in the foreground, so whether its UI followed the rotation was not checked` が付き、MCP の `ft_rotate` も同じ事実を言う(木は読まない)。確かめられないとき(別のアプリ・アプリスイッチャーが前面、照会に答えない)と前面にいるときの挙動(付け直して窓で確かめる・揃わなければ 422)は変わらない |
| `setAppearance(.light / .dark)` | **端末の**外観を切り替え、読み返した値が指定と違えばそのステップを失敗にする(既にその値なら成功。DR-220〜222)。iOS は Simulator も実機も `devicectl device settings appearance --mode`・Android は `cmd uimode night yes/no`(Emulator も実機も)。**シナリオの終わりにツールが light / default へ戻す**(プロファイルの指定に関わらず。開始時にはプロファイルの期待値へ合わせる)。シナリオが使ったら必ず戻し、戻せなければ実行ログに警告する。**`beforeRun` / `afterRun` / `setUpDevice` / `tearDownDevice` / `beforeAll` / `afterAll` の中では使えない(`beforeEach` / `afterEach` では使える = テストごとに走るのでクラスの全テストに効く)**(実行中の前後処理かフェーズ `rulePhase` で断る。終わりに戻すので1本目にしか効かない。全体に効かせるなら実行プロファイルの `appearance` / `textSize`)。**iOS の inapp-boost モードでは、`launchApp` / `restartApp` の直後と `setAppearance` / `setTextSize` の後に、in-app の `/status`(`screenAppearance` / `contentSizeCategory` = `UIScreen.main.traitCollection` と `UIApplication.preferredContentSizeCategory`)を読んで期待と比べ、一致するまで読み直す(上限 `DisplaySettingsLimits.appPropagationSeconds` = 5 秒。尽きたらそのステップを `failureKind=display-not-applied`(`DriverError.displayNotApplied`)で失敗にする)**。期待は親が `--display-expected` で子へ渡す(基準の状態も確かめる)・DSL で変えたら更新する。申告の無い構成(xcuitest モード・Android・in-app が答えない)は確かめない。届かなかった Simulator は次のシナリオの前に `ProfileWorkerFactory.clearResidualSystemAlert` の口が SpringBoard とランナーを起こし直す(`DisplayRecoveryRequests`・実機は回復しない・失敗したシナリオは再実行しない)。注入口 `FT_FAKE_APP_DISPLAY=appearance=light`(申告の差し替えだけ。回復も撃つなら `FT_FAKE_APP_DISPLAY_RECOVERY=on` を足す)。**dry-run では端末へ撃たない**。**Android はアプリの `configChanges` に `uiMode` が無いと表示中の Activity が作り直される**(SUT での割れ方は FD-2.7)。撃つのは子ではなく、サンドボックスの代行(`DevicectlPolicy` の `device info/settings appearance` と `AdbPolicy` の `cmd uimode night`)。iOS で確かめた版は iOS 26.6.2 の実機と iOS 27.2 の Simulator(古いランタイムは未確認) |
| `setTextSize(.small / .default / .large / .extraLarge / .accessibility)` | **端末の**文字サイズを切り替え、読み返した値が指定と違えばそのステップを失敗にする(既にその値なら成功)。名前は本文の文字の大きさの比で両 OS をそろえた対応表: iOS = small / large(標準)/ extra-large / extra-extra-extra-large / accessibility-large、Android = `font_scale` 0.85 / 1.0 / 1.15 / 1.3 / 2.0(Android 14 以降は OS が非線形に拡大するので見た目の比は一致しない)。**iOS の `.accessibility` は「より大きな文字」(`--larger-accessibility-sizes on`)も有効にする**(開始時に読めていれば、終わりに開始時の値へ戻す)。ほかは `setAppearance` と同じ(終わりに戻る・フックの中では使えない・dry-run では撃たない・Android は `fontScale` が `configChanges` に無いと画面が作り直される。`settings put system` は `font_scale` の5つの倍率だけを代行する) |
| `fold(waitSeconds:)` | 折りたたみ端末を**外側の画面**へ畳み、デバイスが切り替わったと報告するまで待つ(上限 `waitSeconds`・省略時は実行の既定タイムアウト `tunables.defaultTimeout`)。切り替わらなければ失敗する。**対応**: iOS = iPhone Duo の **Simulator**(Xcode 27.2 以降。XCUITest ブリッジ経由。`iosMode` は `inapp-boost` でも `xcuitest` でも使える)/ Android = ヒンジセンサー付き AVD の **Emulator**(Pixel 9 Pro Fold 等)。**iOS の実機は開閉を送れず状態も読めないので対象外(skipped)**(理由は `fold / unfold / hinge cannot drive a physical iPhone (fold it by hand); they run on the iPhone Duo simulator`)。**Android の折りたたみの実機は非対応**(手で畳む)で、その旨の文言で失敗する(折りたためない Android の実機は下の対象外の扱い)。**折りたためないデバイスでは撃たず、そのシナリオを「対象外(skipped)」で記録する**(iOS Simulator の「折りたためるか」はデバイスタイプの定義の内蔵画面の数(2枚以上)で決める。折りたためる機種なのに devicectl が内蔵画面を2枚返さない崩れた状態は対象外にせず、読めなかったとして失敗する = 黙った緑にしない)(失敗ではない。`appSwitcher()` と同じ扱い・`skipKind: notApplicable`)。**`setUpDevice()` の中で対象外になったら、同じデバイスの同じクラスの後続も子を起こさずに同じ理由の対象外で記録する**(`RunDeviceSession.setUpDeviceNotApplicable`。失敗に数えると後続が「setUpDevice failed earlier」で赤になった)。理由は `fold / unfold / hinge need a foldable device (the iPhone Duo simulator or a foldable Android Emulator)`。**対象外で終わったシナリオは同じ run のまだ試していないデバイスへ回し直す**(DR-214。`RunOrchestrator.resolveNotApplicable` / `ScenarioQueue.noteNotApplicable` が機械の中、`DynamicDispatcher.handleNotApplicable` が機械をまたぐ run。判定は `NotApplicableHandoff.decide` の1箇所。全デバイスが試して対象外・または他のデバイスが最初から居なければ対象外(skipped)、試していないデバイスが落ちて残らなければ失敗 `not run: …`。`@RunInOrder` / `@RunOnSingleDevice` は動かさず、`@RunOnSingleMachine` は機械の中だけ。`appSwitcher()` も同じ)。**折りたたみ状態はシナリオ終了時に自動で元へ戻る**(`rotateTo` の向きと同じ)。iOS の仕組み: Simulator を畳む公開 API は無く、Xcode の DeviceHub と同じ非公開のヒンジイベントを送る。将来の Xcode が受け付けなくなる可能性があるが、切り替わりを確かめるので**黙って通ることはなく、fold / unfold が失敗として表に出る**。MCP は `ft_fold` Android の折りたたみ機は閉じるとアプリの上にロック画面(上にスワイプで続行)が出るので、`fold` はそれを外してから次へ進む(シナリオ前の画面ロック解除と同じ `AndroidPhysicalDevice.wakeIfAsleep`) |
| `unfold(waitSeconds:)` | 折りたたみ端末を**内側の(大きい)画面**へ開き、切り替わるまで待つ。対応・対象外の扱い・自動復元・失敗の規則は `fold` と同じ |
| `hinge(_ degrees)` | ヒンジ角を 0(閉じる)〜180(全開)で設定する。半開きのブック姿勢は約 130。**どちらの画面が出るかは確かめない**(`fold` / `unfold` は確かめる)。iPhone Duo の Simulator は切り替わりが**直前の状態に依存**する(実測: 開く方向は 120° と 150° の間・閉じる方向は 20° と 10° の間で切り替わる)。折りたたみ Android の Emulator は姿勢が角度の範囲で決まる(Pixel 9 Pro Fold の AVD: 0〜30 が閉じ・30〜150 が半開き・150〜180 が開き)。対応・対象外の扱い・自動復元は `fold` と同じ。MCP は `ft_fold`(状態 "fold"/"unfold" か角度) |
| `tapAppIcon(name?)` | ホーム画面のアプリアイコンをタップ(マクロ機構は無い)。**iOS の inapp-boost モードで対象アプリのプロセスが居ない(Simulator の launchctl で確かめる)ときは、アイコンを見つけた後に押さず dylib を注入して起動し、注記 `app-icon-launched-with-bridge` を付ける**(アイコンや XCUITest の activate から起きたアプリには in-app ブリッジが載らない。押してから起こし直すと起動が2回走る。実機は生死を答えられないので、このシナリオが止めたまま起こしうる操作が無いときだけ同じく注入して起動し、ほかは押す)。**名前省略時はアプリプロファイルの、その OS の `appName`**(`ios.appName` / `android.appName`。親がワーカーの OS で解決して渡す。無ければ明示エラー。ラベルとの完全一致で探すので、`appName` はアイコンの下に出る名前そのものにする —— iOS は `appPath` の表示名と食い違うとプロファイル解決で警告)。手順: `home()`(iOS はもう1回)→ 現在画面で探索 → 見つからなければ Android はドロワーを開いて `flickCenterToTop` で最大8回スクロール探索、iOS は `flickRightToLeft` で最大5ページ送り(2回連続不変化でも打ち切り)。**iOS で送り切っても無ければ、止まった先の App ライブラリの検索欄(`#dewey-search-field`)を押して出る名前順の一覧を、行がキーボードの上に見えるまで送って押す**(文字は打たない)(ホームのページに置かれず App ライブラリにだけ居るアプリ)。**一覧に名前の無い行があったときだけ**(SpringBoard が名前を欠いたまま行を描くことがあり、送り直しても戻らない)、取り消してライブラリの画面へ戻り、見えているカテゴリのフォルダを上から順に開いて探す(フォルダの中では名前付きで並ぶ。ライブラリの画面も開いたフォルダの中も送らない)。最後まで見つからなければ失敗(`"App icon not found.(name)"`。App ライブラリまで探したときは `— not on the home screen pages nor in the App Library list` が付き、フォルダまで開いたときはさらに `(the list had rows without a name; the visible category folders were opened too)`)。**iOS でアイコンが木に無く、SpringBoard の前面にシステムアラートが出ているときは、探索を続けずアラートを名指して失敗する**(`App icon not found.(name) — a system alert (…) is in front of the home screen, so the icons are not in the element list and the search was not run. Close the alert first (…)`。アラートの間、SpringBoard の木にはアラートの中の要素しか載らずアイコンが1つも無い。判定は MCP と共有の `SystemUIGate.frontAlertPhrase`・見つからない経路でだけ照会する。答えられないときは何もしない)。**撃つ前に、目的のアイコンの枠が連続2枚の木で同じになるまで読み直す**(動いている最中のドロワー/ページはタップを飲む。待ちの上限は `screenWaitTimeout`)。**撃った後、対象アプリ(名前省略 = プロファイルの `appName`)なら前面になるまで `screenWaitTimeout` まで待ち、ならなければ失敗**(`tapAppIcon "name": tapped the icon at (x,y) but <bundleID> did not come to the foreground within Ns`。**撃ち直さない**)。iOS 実機は前面判定が甘く、検知が弱まるだけ。別アプリの名前を渡した Android は、撃つ前の前面(ランチャー)から離れるまで `screenWaitTimeout` まで前面の照会で待ち、離れなければ失敗(`the home screen (<package>) stayed in the foreground for Ns — the tap did not start another app`。撃った先がメニュー・別の物だった形)。前面を問えない構成(iOS)は固定 1.5 秒の整定待ち。**Android は撃つ候補を絞る**(`AppIconLocator.findTappableIcon`): ラベルが一致する候補のうち、中心が手前の要素に覆われておらず(`OcclusionGeometry.occluder`)・枠がスクロール容器の縁で切り詰められていない(`TapTargetGeometry.clippedAtContainerEdge`)ものだけ撃つ。ドロワーの行が上端で切れて検索バーの中に中心が入る形・同名が2つ出る形で、別の物を押さない。撃てる候補が無ければ今ある払い探索を続け、尽きたら `App icon not found.(name) (an icon with this name was on screen but its centre was covered … so it was not tapped)` で失敗する。 **ホーム画面の木が表示中の画面と一致しないときは撃たない**(iPhone Duo の Simulator × Xcode 27.2 RC で内側の画面の場面が木に混ざる = docs/open-issues.md): 内蔵画面が2枚の Simulator では木の画面の大きさを表示中の画面(`devicectl`)と照合して違えば `the home screen tree reports a … screen but the shown display is …` で、アイコンの中心が画面の外なら `screenWaitTimeout` まで読み直して直らなければ `the home screen reports the icon outside the screen …` で失敗する |
| `screenshot(filename?)` | 現在の画面を撮り、レポートのこのステップ直後に埋め込む。**iOS では XCUITest ブリッジで画面全体を撮る**(キーボード・システムアラートも写る。Android はそのブリッジの絵)。ファイル名省略時はステップ連番(`.png`)。**ファイル名はラベル無し**(`screenshot("a.png")`。他の1引数コマンドと同じ形。`screenshot(filename:)` は置いていない = コンパイルエラーが書き方を指す)。**Android の WebView 画面**は端末のキャプチャに中身が写らないことがあり、その場合だけ CDP から撮ったページ画像を合成する(下記) |

## 待機・分岐・反復

| コマンド | 説明 |
|---|---|
| `wait(秒)` | 固定待ち。**要素の出現待ちには使わない**(暗黙待ちで足りる)。出番はセレクタで待てない整定(アニメ中の座標ずれ等)だけ。**画面の静止を待ちたいなら固定の `wait` でなく `waitForSettle`**(存在・状態の検証の表) |
| `ifCanSelect(sel, waitSeconds: 0) { … }.ifElse { … }` | セレクタが解決できたらブロック実行。**既定は即時 1 回判定**(待つなら `waitSeconds:`。小数可)。出るか不定のダイアログの無害化に。**notExist と同じ材料で「無い」を断る**: 木が空(0 要素。Android の全画面のキーボードが窓ごと隠した形と、iPad のテンキーの吹き出しだけの木 = `KeypadPopover` を含む)なら「cannot decide the branch condition」で赤(分岐は飛ばない。空の間は `defaultTimeout` まで読み直す。全画面のキーボードは閉じるまで戻らないので読み直さない)・層(シート・メニュー・ダイアログ)の裏で読んだ不成立は今までどおり false のまま、不成立の行と結果 JSON に注記 `absence-behind-modal`(Flutter の Android は `absence-behind-flutter-dialog`)を残す・Android で前面が起こしたアプリでない木で読んだ不成立は注記 `absence-checked-on-another-app`(`OtherAppInFront`)(`StepExecutor.branchAbsenceReading`。`select` が掴めなかった回も同じ判定: 木が空なら「cannot decide whether the element exists」で赤・層の裏なら注記)。**dry-run では両方のブロックを列挙する**(`.ifElse` の中の構文誤り・未知の `#id` もデバイス無しで返すため) |
| `ios { … }` / `android { … }` | 対象 OS のときだけ実行 |
| `repeatWhileCanSelect(sel, maxLoopCount: 10, waitSeconds: 0, title:) { … }` | セレクタが解決できる限り繰り返す(件数不定の一括操作に)。上限到達は失敗にしないが記録に残る |
| `doUntilTrue("説明", waitSeconds: 10, intervalSeconds: 0.5, maxLoopCount: 100) { 条件 }` | ブロック(`() throws -> Bool`)が true を返すまで繰り返す。**中で DSL のコマンドを呼べる**(例: `{ scrollDown(); return select("#target", waitSeconds: 0).isNotEmpty }`。条件の `select` に `waitSeconds: 0` を書かないと要素が無い間は1周ごとに既定の待ち(5 秒)を使い、既定の 10 秒で2周ほどしか回らない)。1周ごとに `"<説明> #n"` のまとまりとして記録し、最後に結果を1ステップ残す。中のコマンドが失敗したらシナリオ中断(重ねて記録しない)。throw したらリトライせず即 NG。上限は `waitSeconds` / `maxLoopCount` だけ(120 秒の上限は掛からない)。中の操作の前でステップの減速が待った分は上限から差し引く。要素が出るのを待つだけなら各コマンドの `waitSeconds:` を使う |

## 構造化・前後処理・割り込み

| コマンド | 説明 |
|---|---|
| ~~`group("名前") { … }`~~ | **廃止**(DR-276)。`procedure("名前") { … }` を使う(書くと `UnavailableCommands` がコンパイルエラーで案内する)。中の仕組み `runGroup` は procedure と repeatWhileCanSelect / doUntilTrue の周回が使う |
| `describeCommand("説明")` | 次のステップの表示(実行ログ・レポート)を渡した文字列にする(そのステップの `//` より優先。DR-273)。`//` と同じく空行までの続くステップを覆い、範囲の最後のステップで1回だけ出す(DR-275)。予約は次のステップの記録で消費し、後にステップが無いまま procedure・verify の入口・scene のブロック・section・scenario の終わりに来たら単独の1行(`command: "describeCommand"`・✅ は付けない)で出す。予約中に再び呼ぶと前の予約を単独の行で出す。procedure の中では procedure の名前の行の代わりにならず、中のステップの `ownComment` になる(procedure の出口で残った予約は中の単独の行として出し切り、外の次のステップに当てない)。同じ行につないだ後続のコマンド(`select(...).textIs(...)`)も同じ表示で畳む。関数・extension の中の関数に `@DescribeCommands` を付けると、その本体の `//` も @TestClass と同じ規則で表示になる(登録クラスを関数の隣に関数名から作るので、同じ型の中・トップレベルの同名の関数2つには付けられない・extension そのものには付けられない) |
| `procedure("説明") { … }` | 手順に名前を付けて1つにまとめる。**中で DSL のコマンドを呼べる**(同期のブロック。DSL スレッドで実行)。中のステップは `[説明]` を前置して記録し、**実行ログとレポート(.md)では畳む**(締めの名前の1行だけ = DR-275。出す行は記録の時に1回だけ決め、両方で同じ = DR-281。失敗は畳まず、その場で procedure の名前の行に ❌ と理由を出す(行番号は失敗したコマンドの行。失敗したコマンドは結果 JSON に残る)。判定不能・フォールバック・自己修復・中で自分の理由で飛ばしたステップと `screenshot()` の絵は、コマンドの形のまま畳まない)。結果 JSON には全部残る。前段が失敗していれば中を実行しない(失敗後に走らせたくない処理の置き場)。throw は NG としてシナリオ中断。120 秒の上限は掛からない。データの投入は中で `httpRequest` を使う |
| `func beforeEach()` / `func afterEach()` | テストクラスに書くと各 `@Test` の前後で自動実行。**afterEach は失敗後でも実行される**。改名前の `setUp()` / `tearDown()` は呼ばれない(普通のメソッドになる)ので、`@TestClass` の中に書くとビルド時に警告が出る |
| `func beforeAll()` | テストクラスに書くと、**1回の run × 1クラスで1回だけ**、そのクラスのどのシナリオよりも前に(どのデバイスでも)走る。そのクラスの最初のシナリオのプロセスの中で走る(順序は beforeAll → setUpDevice → beforeEach → 本体 → afterEach)。走っている間、そのクラスのシナリオを受け取った他のデバイスは終わるまで待つ(待ちはシナリオの所要・タイムアウトに数えない)。run 共有の値は §メモ の `writeRunMemo` に書く。**失敗したら(または開始後にプロセスが落ちたら)撃ち直さず**、その run のそのクラスの残りのシナリオは走らせずに失敗として記録する(「beforeAll of <クラス> failed earlier in this run, so this scenario was not run」)。beforeAll を走らせるはずのシナリオが beforeAll の開始前に終わった場合(アプリが起動できない等)は、別のデバイスが引き継ぐ。**beforeAll の中の対象外の宣言(折りたためない台の `fold()`・ホームボタンの iPhone の `appSwitcher()`)は対象外にせず失敗にする**(別のデバイスで走り直さないため。失敗文が `setUpDevice()` へ移すよう案内する。DR-214)。**1つの run = 1つの fleetest プロセス**なので、run が複数のマシンに分かれる場合(`--fleet`・プロファイルのデバイスが複数のマシンにまたがる)はマシンごとに1回ずつ走る(制約) |
| `func setUpDevice()` | テストクラスに書くと、**1回の run × 1デバイス × 1クラスで高々1回**、そのデバイスに配られたそのクラスの最初のシナリオの `beforeEach()` の前に走る(順序は setUpDevice → beforeEach → 本体 → afterEach)。走らせるかは親(run を束ねる側)が決める。デバイスごとの準備用(run 全体で1回なら `beforeAll()`)。run メモは読めるが書けない(値を他のシナリオへ渡すなら `beforeAll()` で `writeRunMemo`。§メモ)。**インスタンスのプロパティはそのシナリオのプロセスだけで見える**(シナリオごとに別プロセス) |
| `func tearDownDevice()` | テストクラスに書くと、**そのデバイスがその run の仕事を終えた後**(キューを掃き切った後)に、そのデバイスでそのクラスのシナリオが1本でも走っていれば**1回だけ**、専用のプロセスで走る(共有キューでは「このデバイスでのクラス最後のシナリオ」が取り出し時点で決まらないため、シナリオのプロセスの中では走らせない)。`setUpDevice` の成否に関わらず走る(片付け)。run メモは読める。**デバイスが途中で離脱した・中断した run では走らない**。結果は results / JUnit に載らず、run ログの1行(失敗なら ⚠️ と最初の失敗ステップ・レポートのパス)とレポート(`<クラス>.tearDownDevice`)に残る(合否・exit code は変えない) |
| `func afterAll()` | テストクラスに書くと、**1回の run × 1クラスで1回だけ**、run の**全デバイスの仕事が終わった後**(各デバイスの `tearDownDevice()` の後)に、専用のプロセスで走る。走るのは、その run でそのクラスのシナリオが1本でも走っていたときだけ。走らせるデバイスは、そのクラスのシナリオが走った OS で、仕事を最後まで終えたデバイスのうち1台。`beforeAll()` の成否に関わらず走る(片付け)。run メモは読める。**中断した run では走らない**。走らせるデバイスが残っていなければ走らせず、run ログに「was not run」と1行残す。結果は results / JUnit に載らず、run ログの1行とレポート(`<クラス>.afterAll`)に残る(合否・exit code は変えない)。run が複数のマシンに分かれるとマシンごとに1回 |
| `@RunHooks` + `func beforeRun()` / `func afterRun()` | `@RunHooks` を付けたクラス(プロジェクトに1つ。2つ以上は一覧の段でエラー・`@TestClass` と併用はコンパイルエラー)に書くと、**1回の run × 1プロジェクトで1回だけ**、**fleetest を起動したマシン**(1台のマシンの run ならそのマシン・`run --runner <機>` ならランナー機)で、専用のシナリオ実行バイナリの口(`--run-hook before|after`)で走る(DR-209・RR-8.4)。ドライバを持たない: **デバイスを操作するコマンドは「beforeRun()/afterRun() cannot use the device (<コマンド名>)」で失敗**し、compose.yaml のサーバーへの通り道も渡さない。使えるのは run メモ・`httpRequest`(宛先は走ったマシンの `sandbox.allowedDomains`。応答は `status` を確かめる)・`data()` / `account()`・`wait`・値の検証(`thisIs` 等)。メソッドは引数なし・非 async・非 throws(違えばコンパイルエラー)。`beforeRun` と `afterRun` は別プロセスなのでクラスの `var` では値を渡せない(run メモを使う)。デバッグ実行・プロファイルなしの run・dry-run では走らない。`run-setup.sh` との順: 1台の run では run-setup.sh → beforeRun、afterRun → run-teardown.sh(ProfileRunner+Supply.swift の `RunHookRunner.begin` が供給段・`SingleMachineRunHooks.begin` はその後、`runHooks.finish` は終了処理 `cleanup.run()` の前)。マシンをまたぐ run では beforeRun と各マシンの run-setup.sh の前後は不定、afterRun は全子の終了後。宛先の許可・データセットの上書きは**走ったマシンの設定**。`beforeRun` は最初のシナリオをどのマシンへも渡す前に終わり、書いた run メモは全シナリオの開始前に確定する。**失敗したら** run は止まる(シナリオは1本も流さず終了コード 1・abortReason・失敗テストとして記録しない)。結果を報告せずにプロセスが終わった形(`exit()` 等)は終了コード 0 でも失敗(シナリオも同じ)。`afterRun` は全マシンの子が終了コード 0 か 1 で終わったとき(122 = 届かず向こうの run を始めていない子は数えない = DR-256。テストが失敗した run も含む。`beforeRun` が失敗していても走る)に走り、中断・異常終了では「afterRun did not run: <理由>」を1行出して走らない。結果は run ログとレポートに残り合否に数えない。`afterRun` の中の `writeRunMemo` は失敗(読むだけ)。**`@RunHooks` があるプロジェクトの `--fleet` は開始時に断る**・シナリオ0本の run では走らせない・MCP の `ft_run_scenario` は呼び出しごとに走る |
| `@RunOnSingleMachine` / `@RunOnSingleDevice` / `@RunInOrder`(クラス)・`@Order(n)`(`@Test`) | テストクラスの置き方の属性(DR-206・RR-8.3)。**クラスに付けられるのは3つのうち1つだけ**・`@TestClass` と同じクラスにだけ付ける。`@RunOnSingleMachine` は同じクラスのシナリオを1台のマシンにまとめ、`@RunOnSingleDevice` は1台のデバイスにまとめ、`@RunInOrder` は1台のデバイスで `@Order` の順に流す(同じバリアントのテストの間は、表示条件(外観・文字サイズ)と、`orientation: landscape` で回した向きを戻さず、まとまりの後で戻す = DR-221 の追補。失敗・中断・打ち切り・対象外で終わったテストの後はその場で戻す。向きを持ち越すのはプロファイルを使う run で `landscape` を指定した回だけ。指定なし・`portrait` の回と、`ft_run_scenario`・`--debug`・`--profile` なしの実行はテストごとに向きを戻す(後の3つは向きの指定があれば警告する))。**デバイスに束ねる2つ(`@RunOnSingleDevice` / `@RunInOrder`)は全 `@Test` の実効の対象 OS が同じ**でないとコンパイルエラー。**`@RunInOrder` は全 `@Test` に `@Order` が必須・重複不可・整数リテラルだけ**(定数や式はコンパイルエラー・負の整数リテラルは可)。`@RunInOrder` の無いクラスの `@Order` はコンパイルエラー。使い方は user-docs の `reference/testclass/creating_testclass` |
| `@RequiresDevice(...)` / `@ExcludesDevice(...)`(クラス・`@Test`) | **走らせられる台の条件の宣言**(DR-237 段1a)。クラスと `@Test` の両方に書けて両方が効く(置き方の属性とは独立で併用できる)。`@RequiresDevice` = 並べた条件を全部満たす台・`@ExcludesDevice` = どれか1つに合えば外す(許可より優先)。条件は `.foldable`(ツールが開閉を操作できる台。実機は該当しない)・`.physical`・`.virtual`・`.homeButton`(appSwitcher が使えない台 = ホームボタンの iPhone。Android と iPad は該当しないと確定)・`.minOS(ios: "18")` / `.minOS(android: "15")`・`.model("パターン")`・`.os("iOS 27*")`(パターンはセレクタと同じ `*` / `\|\|`。`.os` は OS 名から書く)・`.iosMode(.inappBoost)` / `.iosMode(.xcuitest)`(引数は列挙 `FTIOSMode`。マクロが `IOSMode` の値へ写す。iOS の台の実効モード。Android の台は縛らない。モードは観測でなく実行の側が載せる = プロファイルの台の mode・供給後の接続(実機の縮退後)・MCP は常に xcuitest・`--port` の直指定は読めない。DR-313)。**コンパイルエラー**: 引数がリテラルでない・パターンが不正・OS 名の無い `.os`・矛盾する条件・空の並び・`@RunInOrder` / `@RunOnSingleDevice` / `@RunOnSingleMachine` のクラスの `@Test` 単位の宣言(`DeviceRequirementMacros`)。**ランナー**は台の性質を読み(`DeviceTraitsObserver`。ブリッジ供給の前)、合う台にだけ配る(`RunOrchestrator+DeviceRequirements` / `DeviceRequirementGate`)。台数の絞り込みは条件ごとに合う台を1台残す(`DeviceRequirementTrim`)。台を外す run は、ソースにこの属性があれば一覧が出るまで供給を待つ(`DeviceRequirementEntry`)。**合う台が無い**とき: この run で使う台に読めなかった台が1台でもあれば事実付きの失敗・全台が読めてどれも合わなければ対象外(skipped・`skipKind: notApplicable`)+ サマリ `N scenario(s) had no matching device`。`--broadcast` は台ごと・afterAll と `@RunInOrder` / `@RunOnSingleDevice` は合う台で。**機械をまたぐ run** は子の機械の台の性質を `fleetest api device-traits` で読み(`DeviceRequirementFanout`)、読みに失敗した機械の台は「読めなかった」+ログ1行。どの機械も引き受けられないシナリオは `Skipped N scenario(s): no device of this run matches …` と台ごとの理由をログに出す(OS が合わないシナリオと同じく結果には書かない)。MCP `ft_run_scenario` はプロファイルの合う台を選び、クラスの中の対象外のテスト名を伝え、読めなければエラー。**`--port` / `--serial` の直指定**(逐次・`api run` の直指定)は `DirectRunDeviceGate` で照合する: デバイスから読めた性質で外れると確定した条件が1つでもあれば対象外(`DirectObservedTraits`。Android の `--serial` と iOS 実機の `--port` は OS の版・機種・折りたたみ・ホームボタンも読み、iOS Simulator の `--port` は OS と物理/仮想だけ)、読めない性質(iOS のモードは常に・`emulator-` でない仮想の Android の折りたたみとホームボタン・問い合わせに失敗した値)しか残らなければ確かめずに走らせて ⚠️ を1行出す(名指しの台を赤にしない)。iOS の `--port` で実機の記録も Simulator の UDID も無いときは物理/仮想も確かめない。版を縛らない `.os("iOS *")` は版が読めなくても OS だけで合う。dry-run は外さない(全件を構文検査する。MCP の `ft_dry_run` と同じ)。宣言の無いシナリオは従来どおり。実行時の対象外の回し直し(DR-214)は宣言の書き忘れの安全網として残る。**注意点**: iOS 実機は未接続だと最後に見えた OS を返す・Android の折りたたみの実機は `.foldable` に数えない・Android Emulator の機種名は `avdmanager` の機種定義から読み、失敗すると読めない・プロファイルの外の台を探す(段1b)と `.tag(...)`(段2)は未実装。使い方は user-docs の `reference/testclass/creating_testclass` |
| `@TestClass(platform:)` / `@Test(platform:)` | **対象 OS の宣言**(`"ios"` / `"android"`)。両方あるとメソッド側が勝つ。宣言した OS を回さない実行プロファイルでは**そのシナリオを実行せず skipped(対象外)として記録する**(失敗ではなく、exit code も汚さない)。「iOS では意味がないテスト」(Wi-Fi プロキシ設定など)を、`ios { }` を空にして緑にする代わりに意図として残すためのもの。**実行プロファイルを使う run でだけ効く** —— `--port` / `--serial` の直指定は「この run が回す OS の集合」を宣言しないので従来どおり |
| `@Test(scenarioTimeout:)` | **そのシナリオ1本だけの全体の打ち切り秒**(メソッドのみ・整数)。実行プロファイルの `scenarioTimeout`(`fleetest run` は `--set scenarioTimeout=`、`--scenario-timeout` は `fleetest api run` だけのフラグ。既定 600)より優先し、短くする向きも効く。0 以下はコンパイルエラー(式で渡して実行時に 0 以下なら、そのシナリオを起動せずに赤)。打ち切りの行には値の出所(`@Test scenarioTimeout` / `run profile scenarioTimeout` / `default`)が付く |
| `@Deleted("理由")` | テストクラスまたは `@Test` メソッドに付けて**論理削除**する。一覧には「削除済み」として残り、全実行・フォルダ実行・クラス名指定の一括実行から**除外**される。完全一致 ID の明示指定でだけ実行できる。コードは残るので復活はアノテーションを外すだけ |
| `@Draft("理由")` | 実装中(未完成)のマーク。テストクラスまたは `@Test` メソッドに付ける。一覧には「作業中」として残り(GUI のテストツリーでも表示され、非表示にはならない)、全実行・フォルダ実行・クラス名指定の一括実行からは除外。完全一致 ID の明示指定でだけ実行できる(実装しながら個別に回す経路)。出来たらアノテーションを外す。`@Deleted` との違いは意味だけ(Deleted=もう使わない / Draft=これから使う)。`fleetest draft-from-testbase`(テストベースからの下書き)の生成物にはこれが付く |
| `@FTCommand("説明")` | scenarios/ 配下に書いた**素の Swift 関数**(トップレベル、または `extension` のメソッド)に付けると、`fleetest api dsl-commands` / MCP の `ft_dsl_commands` の索引に載る(名前・シグネチャ・説明・定義位置)。展開は何も生成しない純粋なマーカー。`private`/`fileprivate` を付けた関数は他ファイルから呼べないため索引には載らず警告になる。詳細は下記「独自コマンド(`@FTCommand`)」 |
| `irregularHandler(検出sel, dismiss: 閉じるsel?, times: 回数?)` | **出るか不定のアプリ内メッセージ**(お知らせ・キャンペーン)を宣言すると、以降どのステップでも出た時点で自動的に閉じる。欄を指定しない `type` / `clearInput` と `pressEnter` の前でも閉じる(入力中の欄があれば閉じずに送る。打てる欄がまだ木に無い間は最大 1.5 秒待つ。Android は、その確認の後に出た割り込みで入力が**何も送られずに**断られた回も、閉じて送り直す)。**座標の操作・対象を指定しないジェスチャ(`swipe` / `scroll` / `flick` 等)・`back()` の前では閉じない**(`back()` で画面が戻らなかった回は、前面に残っていた割り込み・モーダルを注記で名指す)。**閉じるボタンは `tap` と同じ点の選び方で押す**(中心が覆い・画面端の帯にかかれば見えている部分。送り・キーボードを閉じる操作はしない)。触れる部分が無ければ、最初の1回だけ落ち着いた木で選び直し、それでも無ければ押さずに理由を注記に残して次の読みで閉じ直す(回数に数えない)。**丸ごとキーボードの下のボタン**は、inapp-boost モードの in-app ブリッジなら ref で押して注記で言う(活性化か、要素の窓へ直接送る合成タッチ = キーを打たない。501 なら XCUITest へ回さず断る)。xcuitest モード・Android・Web の要素は押さない。`dismiss` 省略時は検出したものをタップ。**セレクタは `\|\|` / `(a\|b)` の代替も効く**(`"#promo\|\|お知らせ"`。照合は先に書いたほうが勝つ)。beforeEach で 1 回宣言するのが定石。閉じたことはステップの注記に残る(`times:` = 宣言が外れるまでの合計回数。省略すると外れない = DR-373。**1ステップでは最大10回**まで閉じる。長いステップの最中に2度目が湧いても閉じ切れる。2回閉じても同じものが残っていれば「閉じられていない」と判断して打ち切り、注記に残す)。**OS のシステムダイアログ(権限の許可等)はこれでは閉じない** —— 下の §システムダイアログ(iOS)参照 |

**コメントが覆う範囲**(DR-275): `//` のコメントと `describeCommand` は、空行を挟まずに続く文を覆う(空行・次のコメント(`/* */` を含む)・`describeCommand`・ブロックの終わりで切れる。
ブロックを持つ文はその中も覆い、中で自分のコメントを持つ文はその範囲が上書きする。行末コメントは自分の文だけ。**`if` 文と `ifCanSelect` の文は範囲を作らず**(外の範囲もそこで切れ、中を覆わない)、直前のコメントは見出しの行のもの = DR-284 の段落)。2文以上を覆う範囲は、マクロが表に `rangeByLine`・`displayByRange` を
載せ、実行時は範囲の最後の文(表示の行)のステップでだけ行の頭にする(先のステップは行の続き = 成功は畳む・失敗はその場でコメントに ❌。
範囲の中の失敗が続けて記録されても(verify の中の検証 → verify の締め)コメントの ❌ は1回で、2つ目はコマンドの形。まとまりの中の失敗も、それを呼んだ行の範囲を失敗にする)。
**自分の理由のスキップ**(見つからない `select` 等)は表示の行のものもコマンドの形でその場に出し、コメントは区切りで1回(先に通ったステップを
「skipped の1行」で隠さない)。**注記つきの成功**(`note` 欄で運ぶ注記 = `recordStep` の `shownNote`。説明・コメントには連結しない = DR-283)は畳まない: 範囲の途中はコマンドの形・表示の行と
まとまりの中はコメントの行にする。注記は人が読む形では行の下の子の行(`⚠️ <注記>`)、MCP の応答の形では説明の後の `(注記)`。表示の行が走らないまま、同じファイルの別の範囲に属する後ろの行のステップが記録されたら(`closeRangesFinished`)
その前に、走らないまま区切り(節・scene・前後処理・scenario の終わり)に来たらそこで、説明だけの1行(command `comment`・✅ なし)を記録する(打ち切りの後は出さない)。
範囲に属さないステップ・別のファイルのステップ・範囲と別の関数の中(呼んだヘルパー関数)のステップ・範囲の終わりの行(`endByRange` = ブロックの閉じ括弧まで)より前のステップでは閉じない(表示の行で開き直して2回出る)。範囲は入れ子で持ち(`parentByRange`)、
開いたら区切りまで閉じない。scene・節の呼び出しを含む文とループの文(for / while / repeat)は範囲を作らない(ループはまとめない = 中の文は周ごとに出る。
ループの直前のコメントは使われない = ユーザー決定。DSL のコマンドを含まない行(自作の関数だけを呼ぶ行)のコメントも、表示の行の候補にならず使われない。ループの本体の中で procedure だけを覆う `//` は出ない = 現時点の制約)。
`repeatWhileCanSelect` / `doUntilTrue` の本体の中で自分の範囲(`//` か `describeCommand`)に属するステップは周の名前に畳まず範囲の表示で周ごとに出し、
範囲に属さない本体のステップは周の名前に畳む(自分の理由のスキップだけはコマンドの形)・
複数行にわたる1文は範囲になる。表示の行は範囲に直接属する文の呼び出しのうち最後の行(引数の中・`ios` / `android` / `withScroll*` 等は数えない)

**分岐の見出しの行**(DR-284): `ifCanSelect(…) { }.ifElse { }` は記録の status を変えずに、成立なら `<コメント> → true`・不成立(記録は skipped。人が読む形では ⚠️ と理由を付けない = `StepLogLayout.isUnmetBranch`)なら `<コメント> → false` の1行で出る
(コメント = 直前の `//` / `describeCommand`。無ければ `ifCanSelect "<セレクタ>" → true|false` + 割り込み・停止の括弧書き。成否は `recordStep` の `branchTaken:` が運ぶ = `FTDriveCore.stepDisplay` が付ける)。
Swift の `if` / `else if` / `else`(`guard` は対象外)は、マクロが表 `FTDescribeCommands.ifChains`(`FTIfChain`・`FTIfBranch` = 条件のソース・枝の本体の行・直前のコメント・本体に DSL のコマンドを含むか)を載せ、
実行時(`FTRuntime+BranchHeading.swift`)が `recordStep` の手前で、走った枝(= その枝の本体の行に属するステップが記録された)の最初のステップの直前に command `branch` の1行を記録する
(✅ なし・検証に数えない = `StepLogLayout.marksPassedStep`。字下げは if 文の段で、枝の中は1段下 = 見出しの行も表示の段の祖先)。
文言: 最初の if の枝・偽は `<最初の if> → true|false`(`<最初の if>` = コメントか `if <条件>`)。else if / else の枝は評価した条件を順に並べる
`<最初の if> → false / else if <条件> → false / … / else if <走った条件> → true`(else が走れば末尾は `else`)。
条件のソースは1行に詰め `DescribeCommandCollector.branchConditionMaxCharacters`(60)で切る。
**ステップの行に枝が2つ以上乗る連なり(`if c { A } else { B }` を1行に書いた形)は見出しを出さない**(走った枝を行から決められない = DR-1。その枝の中に入れ子の連なりも出さず、後ろのステップで偽の else 無し if とも言わない)。**枝の本体を if と同じ1行に2文以上書いた形(`if c { A; B }`)も、枝が1つでも `→ true` の見出しを出さない**(意図した抑止。直前の偽の if の `→ false` は出る)。同じ枝へ入り直す(行が戻る・同じ行の同じコマンドが再び来る・同じ関数の枝の外のステップを挟む)たびに出す。
else の無い if が偽 = 枝の本体が必ずステップを記録すると言えるとき(記録するコマンドより前に if・ループ・switch・guard・return 等があると出さない)に、中が1つも記録されずに、if を囲む本体(節のクロージャを含む = `FTIfChain.scopeStart`〜`scopeEnd`)の中で if より後ろのステップが来たとき、その直前に `→ false`
(ブロックの途中へは飛び込めない = 後ろが走ったなら if を通った。前のステップは要らない。囲む if の枝に入っているときだけ。1回の通過で1回 = 後ろのステップの行が戻る・if より前のステップが来たら次の通過)。
状態は scene・節で捨てる。まとまり(procedure 等)の中・打ち切りの後は出さない(まとまりの入口の行で外の if の見出しは出す)。直前の `describeCommand` が残っていれば見出しのコメントにする。
**制約**: if がブロックの最後の文で、同じ本体の中に後ろのステップが無いと、偽の見出しは出ない。本体に DSL のコマンド(ステップを記録するもの)が無い if は表に載らない。
コメントは最初の if のもの(else if / else の部分は条件のソースで出す)。
**出すのは condition / action / expectation の中だけ**: Swift の if はマクロが表に載せる時点で絞り(`DescribeCommandCollector.isInsideBranchHeadingSection`)、
ifCanSelect は実行中の節で絞る(節の外は不成立は ⚠️ と理由のまま = `StepLogLayout.branchHeadingSections`)。
**節の外はコメント(`//`・`describeCommand`)も使わない**: 範囲を開かない・`describeCommand` は予約しない(`FTDriveCore.commentsShownInCurrentSection`)。
**節の外のステップは実行ログ・レポートに出さない**(失敗・判定不能・代替で解決・自己修復・注記つきだけコマンドの形で出す = `StepLogLayout.hiddenOutsideSections` /
`ScenarioEvent.hiddenInLog` / 拡張の `hiddenInLog`。結果 JSON・NDJSON・MCP の形・録画のステップ一覧は全部持つ)

**ステップの表示の字下げ**(DR-274): 実行ログ・レポートは、ブロックの中のステップを1段ずつ下げる(深さは `@TestClass` / `@DescribeCommands` のマクロが
ソースの入れ子から行ごとに数える = Swift の制御構文の本体(ループ = for / while / repeat を除く)と呼び出しに渡したクロージャで1段・`scenario` / `scene` / `condition` / `action` / `expectation`
のクロージャと関数の本体で 0 に戻る・`verify` と中の動かし方だけを変えるブロック(`withScroll*`・`withoutScroll`・`suppressHandler`・`useHandler`・
`withoutContainerInference`・`withoutFastSwipe`)は段を足さない・procedure の中は呼んだ行の深さ)。記録は `ScenarioEvent.depth`(0 は省く)。
関数の中は関数の中の入れ子だけで決まる(呼んだ位置の深さは足さない)

### 出力フォルダと一時フォルダ(`TestLog`)

シナリオはサンドボックスの中で動くので、**利用者が書けるのはこの2つ**(`NSTemporaryDirectory()` /
`FileManager.default.temporaryDirectory` は `TMPDIR` を見ず、書けない一時領域の根を返す)。どちらも初めて読んだときに作る。

| プロパティ | 説明 |
|---|---|
| `TestLog.directoryForLog: URL` | `<reportDir>/<run の開始 yyyy-MM-dd_HHmmss>/<テストクラス名>/`(単位 = 同じ run の同じクラスで共有)。run のフォルダ名は親プロセスの開始時刻(`TestLogSessionLabel.processStart`。`--run-started-at` で子へ渡る)。レポートと一緒に残り、保持容量の掃除はレポートと同じ日の単位で消す。リモートは reportDir ごと回収される。MCP の `ft_run_scenario` では開始時刻が MCP サーバーのものになり、呼び出しをまたいで同じフォルダ |
| `TestLog.directoryForTemp: URL` | 子の `TMPDIR` の下にシナリオごとに一意(`<シナリオID>-<UUID>`)。**シナリオの終わりに消す** |

- シナリオの外(MCP の `ft_batch` 等)では `lastElement` と同じく fatalError
- dry-run でも本体は動くので返す(出力先は使い捨て)

### メモ(テスト1本の値)と run メモ(run 共有の値)

シナリオ(`@Test`)は1本ずつ別プロセスで動くので、値を渡す口がメモ。範囲を名前で分ける(DR-208): 「`Run` が付くと run 全体」。

| コマンド | 説明 |
|---|---|
| `writeMemo(key, text)` | キーの履歴に `text` を追記する(**テスト1本の中だけ**) |
| `readMemo(key) -> String` | そのテストの中でキーに書いた**最後の値**を返す。キーが無ければ `""`(失敗にしない)で、ステップに注記 `memo-key-not-found` が付く |
| `clearMemo()` | そのテストのメモを全部消す |
| `element.memoTextAs(key)` | 掴んだ要素のテキスト(ラベル → 値のうち空でない最初のもの)を書き、要素を返す。要素を掴めていなければ失敗 |
| `string.memoTextAs(key)` | 文字列を書き、その文字列を返す |
| `writeRunMemo(key, text)` | run メモのキーの履歴に `text` を追記する(**run 全体・マシンをまたいで1つ**) |
| `readRunMemo(key) -> String` | run メモのキーの**最後の値**を返す。キーが無ければ `""` で、ステップに注記 `run-memo-key-not-found` が付く |
| `clearRunMemo()` | run メモを全部消す |
| `element.runMemoTextAs(key)` | 掴んだ要素のテキストを run メモへ書き、要素を返す。要素を掴めていなければ失敗 |
| `string.runMemoTextAs(key)` | 文字列を run メモへ書き、その文字列を返す |
| `withRunLock(キー..., waitSeconds:) { }` | run 全体の排他ロック(DR-210・RR-8.5)。ブロックの間、run の他のシナリオはそのキーを持てない。複数キーは名前の順(UTF-8 のバイト列)に1つずつ取る。**ロックの中でロックを呼ぶとエラー**(キーが同じでも別でも・競合が無くても・dry-run でも。要るキーは全部1回の呼び出しで渡す)。待ちは `scenarioTimeout` から外し、上限はその run の最長の `scenarioTimeout`(`waitSeconds:` は短くするだけ)。ロックの中の run メモの書き込みは確定を待つ・読みは最新の値。失敗した後はブロックを実行しない。共通の事項は表の下の「ロックの共通事項」 |

**ロックの共通事項**(`withRunLock`)

- **`waitSeconds:`**: 省略可(省略すると上限 = その run の最長の `scenarioTimeout` まで待つ)。0 より大きい値だけで、0 や負はエラー(「1回だけ試す」にはならない)。上限を短くするだけで延ばせない
- **キー**: 1個以上・空白だけは不可・制御文字は不可(長さと個数に上限は無い。DR-210)
- **使える条件**: プロジェクトの `scenarios/` の下(`_disabled/`・コメント・文字列を除く)に `withRunLock` の呼び出しが見つかったときだけロックのサーバーが起動する。無いと呼んだ時点で理由つきの失敗(Package.swift で足した別のターゲット・パッケージにだけ書いても失敗する)
- **すぐ通る場面**: `beforeRun()` / `afterRun()` の中とデバッグ実行では、待たずにすぐ通る(排他は効かない)
- **値の大きさ**: run メモの1つの値がエンコード後で約 1.4 MB を超えると、ロックの中ではエラー。ロックの外ではそのマシンに留まり警告が1行出る
- **範囲**: 1台のマシンの run と、マシンをまたぐ run の全マシン(ssh 越しのリモートのマシンも効く)。マシンをまたぐ run では発行元のロックのサーバーが効く(手元の子は `--lock-socket`・リモートのマシンは ssh の unix ソケットの転送)。`--fleet` のエントリは呼ぶと失敗する。MCP の `ft_run_scenario` は同じ MCP サーバー・同じプロジェクトの呼び出しどうしで排他が効く
- **持ち主不明**: リモートのマシンへの ssh が途中で切れたキーは「持ち主不明」になり、向こうの run の終わりを確かめるまで、そのキーへの要求は待たずにすぐ失敗し、外した後の最初の取得のステップには注記が付く

- **メモの範囲はテスト1本**(そのテストの `beforeEach()`・本体・`afterEach()`)。シナリオのプロセスの中で完結し、親へ通知しない。
  次のテストは空から始まる。**テスト関数の外(`beforeAll()`・`setUpDevice()`・`tearDownDevice()`・`afterAll()`・`beforeRun()`・`afterRun()`)では読み書きとも実行時のエラー**
  (判定は実行中のフェーズなのでヘルパー関数を経由しても止まる。エラー文は「run 全体で共有するなら `writeRunMemo` / `readRunMemo`」と対処を言う)
- **run メモの共有範囲は「1回の run のすべてのシナリオ(どのデバイスでも・マシンをまたぐ run ではマシンをまたいで)」**。run をまたいでは持ち越さない。
  MCP の `ft_run_scenario` は呼び出しごとに1回の run で、run メモはその呼び出しの `beforeRun()` が書いたものから始まり(無ければ空)、その呼び出しのシナリオどうしで共有する。人がランナーを直接起動した実行は空から始まる(`ft_batch` はメモ・run メモのコマンドを受けない)
- **確実な使い方は「`@RunHooks` の `beforeRun()` で `writeRunMemo` し、各テストで `readRunMemo`」**(run 全体で1回・どのシナリオよりも前に確定)。
  アプリやそのマシンが作る値を `beforeAll()` から渡すのは `@RunOnSingleMachine` のクラスだけにする(`beforeAll()` はクラスごと・マシンをまたぐ run ではマシンごとに走り、別のマシンの `beforeAll()` の書き込みで上書きされうる。run 全体の値は `beforeRun()`)。`beforeAll()` はどのシナリオよりも前に
  1回だけ走る(他のデバイスは終わるまで待つ)ので、どのシナリオがどのデバイスに配られても読める。
  テスト間で値を渡すなら `@RunInOrder` のクラスで先のテストが `writeRunMemo` する
- **書き込みを断る場所**: `setUpDevice()`・`tearDownDevice()`・`afterAll()`・`afterRun()` での `writeRunMemo`・`runMemoTextAs`・`clearRunMemo` はエラー(読むのは可。DR-207)。`tearDownDevice()` / `afterAll()` / `afterRun()` はテストが終わった後なので、文言は「the tests have already finished. Write it in beforeRun() or in the tests instead」。
  `beforeAll()` と各テストでは読み書きできる
- **制約**: シナリオが受け取る run メモは**そのシナリオの開始時点のもの**(走っている間に別デバイスが書いた値は見えない)。
  **マシンをまたぐと書き込みは別のマシンへ少し遅れて届く**(正本は発行元。書いたマシンは次のシナリオから自分の書き込みが見え、最後は全マシンで同じ順にそろう)。
  **ロックの外には排他が無い**(書き込みは消えない・届いた順に追記するが、読んでから書く間の割り込みや同じキーへの同時書き込みの勝ち負けは保証しない。
  1つのキーへ書くのは1か所にしてキーをテストごとに分ける。軽い排他は `withRunLock`、重い排他や run をまたぐ排他はテスト用サーバーの DB)。
  `clearRunMemo()` は、その時点の確定分と自分の未確定分を消す。
  **`--fleet` は(`--split` の有無に関わらず)発行元と各マシンの子がつながっていないため、マシンごとの共有にとどめる**(run の開始時に1行出す)
- `beforeAll()` が失敗したら、その run のそのクラスの残りのシナリオは**走らせずに失敗として記録する**。
  `beforeAll()` は撃ち直さない(結果が不明でも・デバイスの復旧でも)
- `setUpDevice()` が失敗したら、そのデバイスで同じクラスの後続シナリオは**走らせずに失敗として記録する**。
  `setUpDevice()` は**高々1回**で、結果が不明でも同じデバイスで撃ち直さない
- 値の履歴は親が持ち(書き込みは子から親へ片道通知)、シナリオの起動時にその時点の写しが渡る。
  プロトコルは docs/design/dsl-execution.md「セッションの状態」
- **テストクラスのプロパティで受け渡そうとする形はビルド時に警告する**(`@TestClass` マクロの `SharedStateDiagnostics`)。
  書いた部分と読む部分が別プロセスで、読む側に同じプロセスの書き込み(`beforeEach` や自分自身)が1つも無いときだけ出す
  (`beforeEach` で初期化して各テストで書き換える形は出さない)。見るのはライフサイクル6つ(beforeAll / afterAll /
  setUpDevice / tearDownDevice / beforeEach / afterEach)と `@Test` の本体の
  `x = …` / `x += …` / `self.x` / `Self.x` だけ = 出れば正しいが、出なければ安全とは限らない

### テストデータ・アカウント(`account` / `data`)

書式は `account("[account1].password")` / `account("[account1]", "password")`
(longKey は**最後の `.` で**データセット名と属性名に分ける)。実装は `FTCore/ScenarioDataset.swift`(純粋な読み込みと照合)・
`FTDSL/CommandsDataset.swift`。

- **置き場**: `<プロジェクト>/dataset/accounts.json`・`data.json`(属性値は文字列だけ)と、
  マシン側 `<実ホーム>/.config/fleetest/dataset/<プロジェクト名>/accounts.json`・`data.json`(プロジェクト名 = projectDir の
  末尾のディレクトリ名。実ホームは `getpwuid`)。**マシン側が属性単位で上書き**し、マシン側だけの属性・データセットも使える。
  読むのはシナリオのプロセスで種類ごとに初回の1回。サンドボックスはプロジェクトと、マシン側の
  **そのプロジェクトの**データセットだけを読ませる(別プロジェクトのデータセットは読めない = `ScenarioSandbox.readReopenedPaths`)
- **成功してもステップを記録しない**(値を返す関数)。dry-run・一覧はファイルを読まず longKey をそのまま返す
- **値が無い**(ファイル無し・データセット無し・属性無し・JSON 破損・キーに `.` が無い)とそのステップを失敗にして中断し、
  `""` を返す。失敗文は見たファイルを**全部**と何が無かったかを言い、値は出さない。**どれかのファイルが壊れていれば、
  他のファイルに値があっても失敗**(壊れたマシン側を飛ばして古い値で動かない)
- **`account()` の値の伏せ字化は既定で OFF**。マシン側 `~/.config/fleetest/config.json` の `redactAccountValues: true` で有効
  (読むのは親の `ScenarioHost.run` だけ・子へは `--redact-account-values`。プロジェクトには置かない)。
  有効なとき(`FTCore/SecretRedactor.swift`。プロセス大域の登録簿): 返した値のデータセットの全属性
  (4 文字以上)を登録し、`FTDriveCore.recordStep`(説明・失敗の detail = レコードと NDJSON)・`ConsoleOut` の文字列出力
  (NDJSON・テキストログ・stderr の最後の網。JSON エスケープ形も置換)・`ScenarioReportWriter`(Markdown・失敗時の要素一覧)で
  `***` に置換する。**塞げない出口**: スクリーンショット(画素)。`writeRunMemo` に `account()` の値を書くと、親へ運ぶ `runMemoWrite`
  イベントが出口で伏せられるので他シナリオへ渡る run メモの値も `***` になる。`data()` は登録しない

- **`dataFile(filename) -> URL`**(`ScenarioDataset.resolveFile`): データセットのフォルダのファイルの場所。マシン側
  `~/.config/fleetest/dataset/<プロジェクト名>/<filename>` があればそれ、無ければ `<プロジェクト>/dataset/<filename>`
  (**ファイル単位の差し替え**・中身は混ぜない)。`filename` は相対パスだけ(先頭の `/`・`~`・`..`・空の段を断る)。
  見つからなければ失敗で中断し、**一時フォルダの空のファイル**を返す(`/dev/null` は `String(contentsOf:)` が
  EACCES で開けないため使わない)。成功時は記録しない・dry-run は失敗にしない

- **`addMedia(_ filename: String)`**(`PhotoLibraryMedia`): データセットのフォルダの画像・動画をデバイスの写真ライブラリへ入れる。
  置き場は `dataFile` と同じ(`ScenarioDataset.resolveFile`。見つからなければ同じ失敗文で中断)。送れる拡張子は画像
  `jpg jpeg png heic gif`・動画 `mp4 mov`(大文字小文字不問・それ以外は送らずに失敗)。**iOS Simulator** は
  `simctl addmedia`・**Android**(Emulator・実機)は画像を `/sdcard/Pictures/<名前>`・動画を `/sdcard/Movies/<名前>` へ
  `adb push` し、`MEDIA_SCANNER_SCAN_FILE` を1回送って `content query` の `_display_name` に名前が現れるまで待つ
  (上限 `AndroidDriver.mediaRegistrationWaitSeconds` = 10 秒・尽きたら「登録が確認できなかった」で失敗。API 35 の Emulator は
  push の時点で登録済み)。名前は端末の sh へ渡るので英数字・`.`・`-`・`_` だけ。**iOS 実機は失敗**(devicectl でファイルを送れる先は
  temporary / systemCrashLogs だけで写真ライブラリへの口が無い)。**入れたものを消すコマンドは無い**(Simulator に消す CLI が無い。
  デバイスを Erase する)。サンドボックスの中では親が子の代わりに送る(`SimctlPolicy` の `addmedia`・`AdbPolicy` の
  `push` / 再スキャン / 登録確認)ので、**送れるのはデータセットのフォルダの中(symlink を解決した後)だけ**
  (`SimctlPolicy.Context.datasetRoots`)。記録する(`addMedia "<filename>"`)・dry-run は何も送らずステップだけ記録

### HTTP リクエスト(`httpRequest`)

```swift
httpRequest(_ url: String, method: String = "GET", headers: [String: String] = [:],
            body: String? = nil, waitSeconds: Double? = nil) -> HTTPResponse
```

fleetest 独自。`HTTPResponse` は `status` / `headers`(名前は小文字)/ `data` / `text`(UTF-8)/ `json`(`Any?`)。
`public let fleetestURLSession: URLSession` はサンドボックスのプロキシ(環境変数)を `connectionProxyDictionary` に設定済みの
セッション(`FTCore/URLSessionProxy.swift`)。

- DSL スレッドで `dataTask` + セマフォで同期に待つ(`FTSync` を通さない = 締切は `waitSeconds` だけ)。
  `waitSeconds` 省略時は `RunTunables.httpRequestTimeout`(既定 30 秒。`commandTimeout` 120 より小さい)
- **4xx/5xx は失敗にしない**。URL の不正・通信の失敗・時間切れはステップを失敗にして中断し、status 0 の空の応答を返す。
  プロキシの環境変数があるときだけ、失敗文に「接続はサンドボックスのプロキシを通る・`allowedDomains` に無いホストは断られる」を添える
- ステップの説明は `httpRequest <METHOD> <url> → <status>`(本文は載せない)。dry-run は送らず status 0・空の応答(ステップは記録する)
- `ft_batch` は受けない

### サーバーの代役(`stub` / `clearStubs` / `fake` / `recordRequests` / `receivedRequests`)
正典は [commands-server.md](commands-server.md)(応答の差し替え・状態を持つ代役・届いたリクエストの検証。DR-396・DR-397)。
### 独自コマンド(`@FTCommand`)

DSL コマンドで足りない繰り返し手順(ログイン・共通の前処理・自作ジェスチャの組み合わせ等)は、
scenarios/ 配下に**素の Swift 関数**として書く(`func beforeEach()`/`afterEach()` と同じ場所でよい)。
独自の機構ではなく**ただの Swift 関数**(コード生成は無い)。

```swift
@FTCommand("メールとパスワードでログインし、ホーム画面まで進む")
func login(user: String, password: String) {
    tap("#login_email")
    type(user)
    tap("#login_password")
    type(password)
    tap("#btn_login")
    exist("#home_title")
}
```

`@FTCommand("説明")` を付けると `fleetest api dsl-commands` / MCP の `ft_dsl_commands` の索引に
`[project: ファイル:行]` 付きで載る(**付けなくても呼び出せるが、索引に出ないので AI エージェントが
「存在しない」と判断して使わない**)。守る規律:

- 付けられるのは **トップレベルの関数**、または **`extension` のメソッド**だけ(ほかの位置はコンパイルエラー)。
  呼び方まで索引が示すのは `extension FTElement` だけ(`extension FTElement { @FTCommand("…") func dismissToast() { … } }` は索引上
  `select(selector).dismissToast()` の形で呼べることが分かる)。ほかの型の `extension` のメソッドは素の名前で載る
- 引数は空でない文字列リテラル1つ(`@FTCommand("summary")`)。既存の DSL コマンドと同じ名前を
  付けると索引が「組み込みと紛らわしい」警告を出す(改名すること)
- `private`/`fileprivate` を付けた関数は他ファイル(シナリオ)から呼べないため索引には載らず、
  代わりに警告になる
- 索引の一覧であって**コード生成ではない**(展開は何も生成しない、ただのマーカー)。
  `ft_batch` では実行できない(バッチは DSL の1行を直接実行する仕組みで、シナリオファイル内の
  関数までは踏み込まない)

```swift
func beforeEach() {
    irregularHandler("#promo_modal", dismiss: "#btn_promo_close")
}
```

**条件判定も割り込みを閉じてから答える**(`ifCanSelect` / `repeatWhileCanSelect`)。
覆われた要素は木から落ちるので、閉じずに不成立を確定すると**分岐が黙って飛ぶ** ——
失敗ではなく**誤った経路**として現れるため、落ちる場所は原因から遠くなる(2026-08-20 の実害)。
閉じたことは不成立でも判定の記録に残る(注記 `note` の `dismissed the interruption …` と
機械可読な注記 `interruption-dismissed`。説明には重ねない = DR-283)。**「覆いを閉じたうえで無かった」と「覆われたまま無いことにした」は
別物**なので、後者を黙って返さない。

```swift
// 待ちのコマンドを前に置いて割り込みを閉じさせる、という回避策はもう要らない
ifCanSelect("いますぐ利用する", waitSeconds: 10) { … }
```

### シナリオ自身がモーダルを扱う区間(`suppressHandler`)

宣言済みの割り込みを**自動で閉じない**区間を作る。
モーダルそのものを検証したい・別のボタンを押したいときに使う(囲まずに中の要素を指すと、先に閉じて見つからない。失敗文がそう言う)。

```swift
func beforeEach() {
    irregularHandler("#promo_modal", dismiss: "#btn_promo_close")   // 宣言は beforeEach のままでよい
}

suppressHandler {
    exist("#promo_modal")          // 出たことを検証する
    tap("#btn_promo_detail")       // 自分で操作する
}                                   // 抜けたら自動クローズが戻る
```

- **ブロック形**なので、途中で失敗しても抑止は必ず戻る
- 入れ子の `useHandler { }` で、区間の内側だけ自動クローズを戻せる(`useHandler { }` の中で呼んだ `disableHandler()` / `enableHandler()` は、ブロックを抜けると呼ぶ前の状態に戻る)
- **CAE のブロックを跨ぐときは `disableHandler()` / `enableHandler()`**(下記)
- **止まるのは「ツールが閉じること」だけ** —— 割り込みが出ること自体はアプリの都合なので、
  抑止しても「送った操作が吸われる」形は変わらない(下の表)
- **抑止したまま落ちた**ときだけ、失敗の注記に
  `a declared interruption was on screen but automatic closing is suppressed here` が出る
  (抑止の危険は「抑止したまま忘れる」。成功しているステップには何も足さない)
- **`iosAlertHandler` の登録も押さない**(DR-373)。登録が残っている間の「アラートが覆っているか」の門は残るので、裏のアプリを
  操作・検証するステップは待った末に `system-ui-covered` で落ち、文言が `Automatic closing is suppressed here` と言う。
  アラートのボタンを名指すステップは通る(§システムダイアログ)

これが無いと「`irregularHandler` を宣言する場所をずらす」回避策になる。

**CAE を跨ぐときは命令形**(`suppressHandler { }` は1つのブロックの内側にしか置けない):

```swift
condition {
    disableHandler()
    exist("#promo_modal")       // 出たことだけ確かめておく
}.action {
    tap("#btn_promo_detail")    // 別のブロックでも止まったまま
}.expectation {
    exist("#detail_screen")
    enableHandler()             // ここから自動クローズが戻る
}
```

- `useHandler { }` は**どちらの抑止も**一時的に戻す
- `enableHandler()` は**ブロック形の抑止までは解除しない**(ブロックは出口で必ず戻るので、
  内側から外すと入れ子の意味が壊れる)
- **戻し忘れはシナリオの終わりまで効く**。中断した場合、その後の画面操作は afterEach だけなので、
  片付けが割り込みに吸われうる点だけ意識する(気になるならブロック形を使う)

### 割り込みが「操作を吸った」ときの扱い

閉じたあとは**画面が落ち着くのを待ってから木を取り直す**ので、消えるアニメーションの最中の
木を掴んで「閉じたのに同じステップで解決できない」になることはない(待つのは実際に閉じた
ステップだけで、宣言があっても割り込みが出ない run の所要は変わらない)。

面倒を見るのは**ステップ開始の時点で出ている割り込み**まで。**送った操作の効果が出るまでの
間に湧いた割り込み**は、そのタップが着弾済みかどうかを観測から言えないので、
**ツールは撃ち直さない**(届いていた場合に二重実行になる。送信・購入のような不可逆な操作では
取り返しがつかない)。**例外は届いていないと確定している操作だけ** —— Android の焦点の欄への入力が何も送られずに断られた回(`input-not-sent`)は、
`irregularHandler` の宣言があれば閉じて送り直す(DR-380)。XCUITest ランナーがシステムアラートに
遮られた `/tap` を撃つ前に断った/XCTest が合成せずに諦めた回は、ブリッジが理由 `system-alert-blocked` を付けて返すので、
`iosAlertHandler` の登録があれば閉じてから撃ち直す(注記 `system-alert-retried`。`stale-ref` の引き直しと同じ入口。
ツールが対象を待った後の tap は撃つ前の確かめが先にアラートを閉じるので、待つ間に出たアラートでは撃ち直しにならない。撃ち直しが起きるのは、
撃つ前のどの確認でも閉じられなかったアラートに `/tap` が断られたとき(最後の確認の後に出た・確認がアラートを読めなかった等)。毎回起こせないのでデバイスの陽性対照は置かず、`SystemAlertUndeliveredRetryTests`(撃ち直しの判断)・`SystemAlertUndeliveredRunnerWiringTests`(ランナーが `/tap` だけに理由を付けること)・
`RunnerInterruptionGuardScanTests`(ランナーが遮られた操作を 422 で返すこと)で守る = DR-305)。
代わりに、割り込みを閉じたステップが落ちたときだけ注記が出る:

```
the interruption appeared during this step — an interaction sent just before it
may have been swallowed by it (nothing was re-sent: repeating it could double-fire)
```

(`input-not-sent` で送り直した `clearInput` / `pressEnter` が落ちた回は、代わりに `the input was sent again after closing it` と言う。欄を指定しない `type` の本文が断られた失敗には、送り直しの有無に関わらずこの注記は付かない。対象が割り込みと一緒に画面から消えて見つからない回は、代わりに `the target was on screen together with the declared interruption …` と `suppressHandler { }`・`times:` の案内を失敗文に出す)

**復帰はシナリオ側**に書く(`ifCanSelect` で戻ったか確かめて叩き直す等)。
**もう一度実行しても安全な操作にだけ**置くこと —— 遷移やアイコンのタップは安全だが、
確定・送信・支払いに同じ形の再試行を置かない(安全かどうかを判断できるのは書き手だけなので、
ツールはここに踏み込まない)。

## 座標タップをいつ使うか

**セレクタで指せるなら常にセレクタ**。そのうえで、用途で重みが変わる(DR-47):

| 用途 | 方針 |
|---|---|
| **テストを実装する**(シナリオに残す) | **セレクタが最優先**。座標は「アプリが要素を公開しない」等でどうしても書けないときだけ。`ft_draft_scenario` は座標で撃った tap / 長押し / ダブルタップを、押した点にある操作可能な要素に書けるセレクタがあればその行で出し(`FTCore.PointTarget`。ライブ操作の操作記録と同じ判定)、地図のような操作できない要素なら、中心を押してもその要素に当たり安定したセレクタが書けるときだけその行に押した点を添え、どれも無ければ座標の行に「セレクタへ置き換えよ」という行末コメントを付けて出す |
| **アドホックな MCP 実行**(エージェントが調べる・動かす) | セレクタを優先するが、**座標のほうが早く解けるならそれでよい**。実行時間の短縮を優先する |

理由は非対称だから: シナリオは**後から何度も実行される**のでレイアウト変更で壊れる書き方は負債になるが、
その場限りの操作は**壊れる前に終わる**。`ft_tap` の座標応答も、この2つを踏まえた文言になっている
(「探索中はこれでよい。シナリオに残すならセレクタへ」)。

## システムダイアログ(iOS)

位置情報・通知の許可や「"◯◯"で開きますか?」は **SpringBoard が別プロセスで描く**ので、
**アプリのアクセシビリティツリーには最初から現れない**。`irregularHandler` は
アプリ内の要素しか見ないので、これらには効かない。

**既定では自動で閉じるのは1つだけ** —— `openURL` の初回確認アラート(Simulator だけ。実機では押さない。端末+アプリの組で同意は
永続する)。確かめるのは URL が対象アプリのスキームのときだけ(アラートの表題は開く先の表示名なので、別のアプリ向けの URL では出ない。`OpenURLConsent.mayAppear`。スキームが読めないときは従来どおり確かめる)。権限ダイアログは**既定では**自動了承しない(許可/拒否はテストの意図そのもの)。
毎回同じ答えでよいなら、シナリオで `iosAlertHandler` に**押してよいラベルを予告**すると自動で押す(下記)。
**XCUITest を通る操作がアラートに遮られたときも押さない** —— その操作は届かず、ランナーが 422 で
「a system alert is in front of the app (title: …, buttons: …)」と名指しして失敗する(登録が無ければ撃ち直さない。
`tap` だけは届けていないと確定するので、`iosAlertHandler` の登録があれば閉じてから撃ち直す = 注記 `system-alert-retried`。
doubleTap・ピンチ・`gesture` は途中まで届いた可能性が残るので撃ち直さない)。
タッチを直接合成する操作(tap・doubleTap・ピンチ・`gesture`・折りたたみの内側の画面への操作)は
XCTest の割り込み監視を通らないので、ランナーが撃つ直前にシステムアラートの有無を確かめて同じ 422 で断る
(主画面の長押しは XCTest を通るので、割り込み監視が同じ 422 にする)。
**システムアラートの下で失敗した回のレポートはアプリの要素一覧を載せない**(どれも押せなかった画面なので、
読むと原因を取り違える。伏せた理由はレポートに1行出る。アプリ内の alert ならその部分木だけ載せる。
判定は MCP と共有の `FTCore.AlertTreeScope`)。
XCTest の既定の割り込みハンドラ(ボタンを押して撃ち直す。「許可」も押す)は止めてある
(`Runner/FleetestRunnerUITests/InterruptionGuard.swift`)。

| モード | 書き方 |
|---|---|
| **inapp-boost**(実行プロファイルの既定) | **普通に書ける** —— `tap("許可")` のように、アプリ側で解決できないセレクタはホストが SpringBoard 参照セッションへ照会して掴む(`exist` / `textIs` / `ifCanSelect` / `repeatWhileCanSelect` も同じ。**`ifCanSelect` 系は 2026-08-19 まで照会していなかった** = 出るか不定のダイアログを書けなかった)。**既定では自動で閉じないので、出る画面では明示的に書くこと** |
| **xcuitest** | inapp-boost と同じく書ける(ランナーが SpringBoard 参照のドライバも持つ) |

```swift
// 位置情報の許可が出る画面(inapp-boost モード)
tap("#request_location")
ifCanSelect("Appの使用中は許可", waitSeconds: 3) {
    tap("Appの使用中は許可")     // 出なければ何もしない(同意済みの2回目以降)
}
```

### 自動で押す(`iosAlertHandler`)

**シナリオの中で、出るアラートを予告する**:

```swift
iosAlertHandler(alert: "*写真ライブラリ*", button: "許可しない")
iosAlertHandler(alert: "*トラッキング*||*track your activity*",
                   button: "許可||Allow")                        // 日英両対応(`||` で候補)
```

**`alert`(どのアラートか)は必須**。ボタンのラベルだけでは「なんのウィンドウの
ボタンか」が読めず、無関係のアラート(別アプリの許可要求が前面に出る形)を押し得る。

**`alert` も `button` もセレクタと同じ記法**(端末の言語で題名もボタンも変わるため
`||` で候補を並べ、`*` で一致方法を選ぶ): bare = 完全一致 / `x*` = 前方 / `*x` = 後方 /
`*x*` = 部分。題名にはアプリ名が埋め込まれる(「“アプリ名”が…」)ので、
実用上 `alert` は `*x*` で書くことになる。`button` の bare = 完全一致は
`"許可"` が「許可しない」を押す事故を防ぐ —— `*許可*` と書けば部分一致になるが、
その危険も含めて書き手の選択になる。`#id` / `.type` の記法は無く、書いた文字としてそのまま照合する(SpringBoard の題名に
対して意味を持たない)。

**Android で呼んでも何も起きない**(失敗にもならず、登録は使われない。`ft_batch` は送る前に断る)。

**横向きではシステムアラートのボタンを押せない**(SpringBoard の座標は縦のまま = MN-66.6)。登録が一致して押そうとして失敗した回の失敗文は「一致しない」と言わず、
「一致したが押せなかった(理由)」と言い、横向きなら `rotateTo(.portrait)` で縦へ戻してから押すよう言う。`tap("許可しない")` の 422(システムアラートに遮られた)も、
横向きのときは同じ対処を添える。`rotateTo` はこの門に塞がれない(縦へ回すのが押せるようにする唯一の手)。

**`times:` 枚(既定2 = `SystemAlertRule.defaultTimes`。DR-372)押したら登録は外れ**、全部外れたら監視も止まる
(登録が無い間は毎ステップの往復を払わない)。1未満は1と読む(ft_batch は断る)。`irregularHandler` の `times:` も同じ合計回数で、
あちらの既定は無制限(残しても遅くならない)。押した直後は閉じる途中の同じアラートがまだ読めるので、同じ題名に当たる間は
`alertClosingWindow` まで撮り直してから次を押す(`treeAfterPressedAlertCloses`)。
**押す要求が届いたか分からない失敗(時間切れ・切断・500)では、同じ題名のアラートを押し直さない**(DR-136)。閉じたと読めたら1枚に数えて進み、
読めなければ「届いたか分からない・押し直していない」と言って落ちる。`ifCanSelect` は「無い」と言わずに落とす。押していないと分かる断り(4xx・503)は、
操作の門と、`exist` が対象を待つ間は期限まで押し直す(検証の後の門はその場で落とす)。
1枚押した後に、残りの登録のどれも閉じない別の題名のアラートが前面なら、予算を待たずに落とす。

**登録が無いときの防御(2026-08-23)**: 登録漏れでアラートが前面にあっても in-app の操作は
背面のアプリに届いてしまうので、ツールが安い契機で1回だけ SpringBoard に聞く ——
①`launchApp` / `restartApp` / `clearAppData` / `installApp` の直後と、CAE の各フェーズ(`condition` / `action` / `expectation`)の先頭の後の**最初の触る操作**
②**ステップが失敗したとき**(時間切れ・見つからない等)。前面にあれば、操作は止めずに
注記 `system-alert-present` を立て、文言に題名とボタンを出す(失敗なら失敗理由の末尾に
「— a system alert ("…", buttons: "…" / "…") is in front of the app and no iosAlertHandler is
registered for it …」)。**その題名とボタンをそのまま `iosAlertHandler(alert:button:)` に書けば
次の run から自動で押せる**。閉じるのはシナリオの責務のまま(自動では押さない)。
③**指で触る操作がツールの待ちを通った後**(無効な対象が有効になるのを待った・対象が出るまで探し直した)は撃つ直前に1回聞き、
前面なら**撃たずに失敗**(`system-ui-covered`。「a system alert is in front of the app, so the step was not performed (checked after the tool had waited for or scrolled to …)」+ 上の題名と
ボタンの案内)にする(DR-298。待ちの間に出たアラートの裏へ届いて ✅ になるのを防ぐ)。待たなかったステップでは聞かない。
**ステップ自身がそのアラートの中のボタンを操作する(`tap("許可しない")` 等。SpringBoard の木でロケータが解決できる)ときは、この注記を付けない**
(登録が無いのは正しい)。**文の「in-app bridge が背面に届く」は inapp-boost モードだけ**(xcuitest モードは言わない)。
**ボタンの中心がアラートの枠の外にあるとき**: 縦向きの画面なら見えている部分を押す(横向きで出たアラートを縦へ戻した後の形。`SystemAlertDismissal.pressableFrame`)。横向き・見えている部分が 8pt 未満なら押さないが、題名とラベルが一致した登録は拾い、
失敗文は「一致したが押せなかった」+ 横向きなら `rotateTo(.portrait)` の対処になる(`SystemAlertDismissal.matchedButtonOutsideFrame`)。
**横向きでアラートのボタンへ `tap` したときの断りは、1行目に「横向きではアラートのボタンは押せない」の事実・次の行に `rotateTo(.portrait)`**
(ブリッジの「先にボタンを押して閉じよ」は言わない)。
確かめるのは**触る瞬間**なので、要求の直後に非同期で出るアラートと同じ瞬間に触ると「まだ無い」に
なる —— その場合は次のフェーズの最初の操作か、失敗時の1往復で名指しされる(陽性対照:
`TestProjects/E2E-iOS/scenarios/_disabled/96_未登録のシステムアラート.swift`)。
**SpringBoard への照会そのものが失敗した回**(USB の token 無し・WiFi の待ち受け断・ランナーの
死亡)は「アラート無し」に畳まない —— 登録の有無を問わず操作は進めるが、注記
`system-alert-probe-failed` を立て、そのステップが失敗したなら文言に理由を添える(「the check for a
system alert in front of the app failed (…)」)。この注記の率が上がったらブリッジの経路の不調であって
シナリオの問題ではない。
**`FlowStep` を通らない `home()` / `back()` / `appSwitcher()` / `tapAppIcon()` も、ステップの開始時に出ている登録済みの
アラートは `tap` と同じ門で閉じてから実行する**(登録が無ければ何も聞かない)。開始の後に出たアラートに断られた回は撃ち直さず、
失敗文は「登録すれば閉じる」と言わない。`openURL` / `launchApp` 等の端末側の操作はアラートに塞がれないので通さない。
登録を使い切った後の失敗文は「登録が無い」と言わず、登録は全部押し終えたと言う。

**アラートが出る操作の前に呼ぶ**こと
(`beforeEach()` に書けば各 `@Test` の前に登録される。`irregularHandler` と同じ寿命 = シナリオ1本)。
`ft_batch` の `steps` にも書ける(寿命は**その呼び出しの中だけ**・Android は送る前に断る・押したボタンと題名は手の行に出す。DR-371)。

**登録順に試し、先に成立したものを押す**。押すのはアラートが前面にあるとき(操作の直前・検証を終えた時点・対象を探している間)で、
ステップの相手がそのアラートの中の要素なら押さない —— アラートを `tap("許可")` や `ifCanSelect` で
自分で操作しているシナリオからは奪わない。登録が無ければ何もしない(従来どおり)。

**`ifCanSelect` の不成立でも押す**(閉じたうえで要求された要素を見直す)。ここを押さないと、
オンボーディングのガード列が**アラートの上を全部素通りして `false`(不成立)になり**、後続の
`exist` 系で押下が効いた頃には one-shot の窓が過ぎて手遅れになる:

```swift
// アラートが被さっていても、この列は素通りせずに進む
ifCanSelect("#btnStart||はじめる") { tap("#btnStart||はじめる") }
ifCanSelect("#btnAgree||同意する") { tap("#btnAgree||同意する") }
```

**ラベルは完全一致で、ツールは既定ボタンを推測しない。** 位置情報の許可は
「1回だけ許可 / Appの使用中は許可 / 許可しない」のように**どれが是認かが文脈で変わり**、
並びもラベルもロケールと OS 版で変わる。推測して取り違えると、症状は
「意図しない権限のまま run が緑で進む」= 沈黙になる。だから押してよいラベルは書かれた分だけとし、
一覧に無いボタンには触らない(bare の指定は完全一致なので、`"許可"` の指定が「許可しない」を押すことはない)。
**自動拒否も同じ仕組み**で、並べるラベルを拒否側にするだけ。`iosMode` が `inapp-boost` / `xcuitest` のどちらでも効く。

**押したら run ログに残る**(何を押したかまで出す)。権限は後に響く状態なので、自動で
変えておいて痕跡が無いのは沈黙になる —— **対象アプリと無関係のアラート**(別アプリの許可要求が
キューされていて前面に出ることがある)を押していても、記録が無ければ後から気付けない:

```
ℹ️ pressed "アプリの使用中は許可" on the system alert "“マップ”に位置情報の使用を許可しますか?" (iosAlertHandler)
```

### 覆われている間は操作しない

**`iosAlertHandler` の登録が残っている間だけ働く。** 登録があるとき、OS のアラートが
アプリを覆っている間はそのアプリへの操作と検証が通らない。覆いが消える(または登録した
ボタンで閉じられる)のを待ち、待ち切れなければ `failureKind=system-ui-covered` で落ちる:

```
❌ 6. [action] tap "#btn_freeze_3s"
   system UI is covering the app (“FT E2E iOS”に写真ライブラリへのアクセスを許可しますか?).
   The in-app bridge could still reach the app, but a person could not, so the step was not
   performed. None of the registered iosAlertHandler entries
   (*写真ライブラリ*→Appの使用中は許可) matched a button on it.
   Buttons on this alert: "写真を選択" / "フルアクセスを許可" / "許可しない".
   Register the one you want pressed with iosAlertHandler(...), or dismiss it in the scenario.
```

**そのアラートに実際に在るボタン**を出す(2026-08-20 受け手依頼)。ラベルは完全一致なので、
これが無いと**正解の文字列を知る手段が画面の連続撮影しかない**(数秒で消えるアラートは
捕まらない)。ボタンは題名と同じ1往復で読めているので、出さない理由が無い。
読めなかったときは黙らず「読めなかった」と書く —— 「出していない」のか「読めなかった」のかで
次の一手が変わる。

**登録が無い実行は1往復も払わない**。アラートが出る操作は書き手が知っているので直前に
登録でき、登録しない実行に毎ステップの費用(約 73ms)を負わせない。言い換えると、
**登録は「押すボタン」であると同時に「次にアラートが出る」という予告**でもある。
登録したのに一致するボタンが無ければ、素通りさせずに止める。

**アラートが重なっていても順に閉じる**(位置情報の直後に ATT など。1枚閉じたら戻らずに
確かめ直す)。**押しても消えない画面で無限に回ることはない**(ステップの `waitSeconds` が打ち切る)。

**なぜ要るか**: in-app のタップは `accessibilityActivate`(要素への直接のメソッド呼び出し)か
自プロセスの窓への合成タッチで、**OS のイベント経路を通らない**。だからアラートが覆っていても
届いてしまい、**人手では不可能な操作**が通ったまま run が緑になる(受け手報告 2026-08-20)。
in-app の木は自プロセスしか見えないのでレポートにも痕跡が残らなかった。
**Android は元から影響を受けない**(木の根が active window なので、ダイアログが出ると
アプリの要素が木から消える)。

**検証も同じ扱い**: 検証を終えた時点で(緑でも赤でも)覆われていたら、まず宣言で閉じてみて、
閉じられたら**晴れた画面で判定し直す**(覆いの下で出した答えは根拠にならない)。
閉じられないときだけ失敗にする。

**奪わない**: 対象が SpringBoard 側の木で解決できるとき(`tap("許可")` / `exist("許可しない")`)は
止めない。シナリオ自身がアラートを操作しているので、これを止めると権限アラートを扱うシナリオが
1本も書けなくなる。`iosAlertHandler` の登録で閉じられる場合も、閉じてから先へ進む
(注記 `waited-for-system-ui`)。**同じセレクタに当たる要素が裏のアプリの木にも在る `tap` は、セレクタがアラートのボタンに当たり、
登録がそのアラートを閉じないときだけアラートのボタンを押す**(前面をツールが確かめた手だけ = 登録が残っている間の操作と、起動直後・CAE の各フェーズの最初の操作。
`FrontAlertTarget`)。登録が閉じるアラートは登録どおりに閉じてからアプリの側を押す。アラートの題名の文字・`||` の後ろの節だけが
アラートに当たる形、`tap` 以外の操作は、アプリの要素を指しているとみなす(覆われている間は撃たない)。
**ツールが対象を待っている間に出たアラートも、待った相手はアプリの要素なので押さない**。

**判定は XCUITest ランナーに聞く**(`GET /systemalert`)ので、**ランナーが居る構成が要る**
(`iosMode` が `inapp-boost` / `xcuitest` のどちらでも)。
費用は1往復あたり約 73ms(アラート無しのとき。実測 2026-08-21)で、払うのは
**操作の直前**と**検証を終えた後**(緑でも赤でも)の各1回。ポーリングの周回ごとには払わない。
**`applicationState` では判定できない** —— アラート表示中でも `active` を返す端末があり、
同じアラートで端末により割れることを実測した。

**アラートを出すシナリオは、そのシナリオ内で閉じること。** 閉じずに終わると SpringBoard 側に
残る。**次のシナリオの開始前にツールが消す** —— ①ソフトウェアアップデートの保留は「あとで」を押す
(開始前に残っている分だけ。インストール側は押さない)②何も決めないボタン(キャンセル・閉じる・1つだけの OK)を
押す ③権限のダイアログは拒否側を押す(権限が拒否になる旨をシナリオのログに残す)④どれも無ければ
Simulator は SpringBoard の起こし直し + そのデバイスのブリッジの作り直し(約 20 秒。プロファイルの run だけ)。
是認側は押さない・ラベルは完全一致(判定と一覧は `FTCore.ResidualSystemAlertClearing`)。
**④に当たるアラートは、実機とプロファイルの無い run では消せず、同じデバイスに載る後続シナリオが全部
この失敗になる**(下記)。

**残ったアラートは run を跨ぐ**。SpringBoard が描くので、アプリを終了しても
アンインストールしても画面に残る。run 開始時に
ランナーのセッションの木にアラートが残っていると**警告が出る**(この時点では閉じない。SpringBoard が描くアラートはこの木に
写らず、警告が出ないことがある):

```
⚠️ iPhone 17 Pro(iOS 27.0)-01: an alert was still in the runner session's tree before the run starts — …
```

**権限を毎回同じ状態から始めたいなら `clearAppData()`** —— アプリのデータに加えて権限(TCC)も
未許可へ戻すので、ダイアログが再び出る(iOS の実機は入れ直しで代替。元にアプリプロファイルの `appPathPhysical` が要る)。

**MCP(`ft_*`)で詰まったとき**は `ft_launch bundleId: com.apple.springboard` —— 非破壊で
SpringBoard に attach するだけなので、`ft_snapshot` でダイアログを読める。ダイアログのボタンは `ft_tap alertButton: "<ボタン名>"` で押してアプリへ戻れる(ボタン名はアラートの注記に出る)。
終わったら `ft_launch <対象アプリ>` で戻る。座標で叩くと画面サイズや OS 版が変わった瞬間に壊れる。
