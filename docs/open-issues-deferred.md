# 残件(据え置き)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 先頭の属性が「据え置き」の未解決の項目(直さないと決めたもの。症状が出たら見直す) | 同じ症状を見て直したくなったとき・据え置きを見直すとき | 他の属性の項目と属性の表・書式(→ [open-issues.md](open-issues.md)) |

理由が「材料が無い」の項目は [open-issues-no-material.md](open-issues-no-material.md)。
[open-issues.md](open-issues.md) から分けた節。書式・属性の表・項目の足し方/消し方は open-issues.md の冒頭に従う(属性の表はあちらで、このファイルの項目も数える)。

## 目次

- 据え置き

## 据え置き

### 据え置きの理由: 方針で直さない
### OI-928 Android の設定アプリの中で別パッケージの画面(プライバシー・Google・壁紙・Digital Wellbeing)へ移った後、`scroll:` の探索と `scrollToBottom()` が送らずに、または1本で止まって赤になる
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・方針で直さない
- 運用: `swipe(.up)` や `scrollDown()` で1画面ずつ送ってから、`scroll:` なしで確かめる
- 優先度: 中 — 赤。人は普通に送れる
- 費用: 中 — 自分のタップで移った場合と、前面を奪われた場合を分ける材料が要る

出典: 探索的テスト(2026-12-23・版 3437e6700)の aultra r3 F1
- 観測: DSL 3/3・MCP 3/3
- 原因の観測: 起動したアプリと違うパッケージが前面なら探索を止める守り(ランチャーの上で払って通知の幕を開いた件)に掛かる。permissioncontroller は権限のダイアログの持ち主でもあるので、案内が「ダイアログを閉じる」になる
- 判断(2026-12-23・おすすめで決めた): 守りを緩めると、前面を奪われた回に別のアプリを払う。設定アプリの中だけの形なので据え置く
- 見直す条件: 利用者のアプリが別パッケージの画面を中で開く作りで赤になったとき

### OI-930 Flutter(Android)で、文字が描かれていない骨組みの行や、縮んだヘッダで消えたボタンへの `exist` / `textIs` が注記なしの ✅ になる(押せる要素は絵を見ない決まり)
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・方針で直さない
- 運用: 読み込みの完了は、押せない文字の要素か、読み込み後にだけ出る表示で確かめる
- 優先度: 中 — 誤った緑。押せる行・ボタンだけ
- 費用: 重 — 押せる要素まで絵を見ると、アイコンだけのボタンなどで誤った赤が出る

出典: 探索的テスト(2026-12-23・版 3437e6700)の pand r3 F1
- 観測: 実機 Pixel 4a・E2EY-Flutter。骨組みの行 5/5・縮んだヘッダの「フォロー」 2/2
- 原因の観測: trace は `visibility-pass {stage: eligibility}` だけ。型の足切りで絵を1度も見ていない(利用者向け docs の「制限」に書いてある)
- 関係: OI-839

### OI-932 Compose の iOS で、文字に番号を付けた指定(`項目&&[3]`)がボタンの中の同じ文字まで数え、別のボタンを押して ✅ になる
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・方針で直さない
- 運用: 型を添えて `.button&&項目&&[3]` と書くか、id で指す
- 優先度: 中 — 誤った緑。番号つきの文字の指定だけ
- 費用: 中 — 数え方を変えると、今の番号で書いたシナリオの対象がずれる

出典: 探索的テスト(2026-12-23・版 3437e6700)の im4 r3 F1
- 観測: E2E-CMP・inapp-boost で `&&[2]` 1/1・`&&[3]` 2/2 が1つ前のボタンを押す。SwiftUI・Flutter・RN は正しい
- 原因の観測: Compose の iOS だけ、ボタンの中の文字が別の要素として木に出る(`button "項目"` と `staticText "項目"` が交互)
- 判断(2026-12-23・おすすめで決めた): 番号は木に出た候補の順という約束のまま変えず、利用者向け docs の注意点に書く
- 見直す条件: 型を添えても書けない画面が出たとき

### OI-1052 Android の押せる入れ物の説明が、中の文字を含まないと画面の一覧から落ち、`tap("徒歩モード:*")` が「見つからない」で赤になる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・方針で直さない
- 運用: 回避可 — 中に出ている文字か `#id` で指す。文字はデータで変わる
- 優先度: 中 — 同じ並びの他のタブは同じ書き方で選べるので、データ次第で赤になる
- 費用: 重 — `notExist` と待ちの意味が変わる

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r3 amax F2
- 観測: M1Max の Pixel 10 Pro(Android 17)-03・標準の地図アプリの移動手段のタブ・MCP(操作 1/1・画面の読み 3/3)。入れ物の説明は「徒歩モード: 6 時間 43 分」、中の文字は「7 時間」。一覧には `clickable "7 時間"` だけが出る
- 原因の観測: ブリッジは、説明が中の文字を含むときだけ説明を名前にし、含まなければ文字を名前にして説明を捨てる
- 直さなかった理由: 説明の入れ物を一覧に残すと、部分一致の件数・番号の指定・要素数の上限が動き、画面全部に波及する。固定のコーパスには説明が残っておらず、影響を数えられない
- 判断(2026-12-30・おすすめで決めた): 落ちた説明でも探す形は、`notExist` と待ちが画面に出ていない説明まで見つけるようになり、DR-378 で断った形に近いので入れない
- 見直す条件: 中の文字でも `#id` でも指せない入れ物で赤になったとき

### OI-1053 SwiftUI の iOS の横向きで、高さ 0 に潰れて描かれていない一覧の行に、`ifCanSelect` が「ある」・`notExist` が「まだある」と答える(`tap` は断る)
- 状態: 経路確定
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・方針で直さない
- 運用: 回避可 — 縦向きで確かめる。潰れない配置では起きない
- 優先度: 低 — 一覧が潰れる配置だけ
- 費用: 重 — 見込み: 画面の一覧を作る側に切り抜きの範囲を持ち込む

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r2 iultra F2
- 観測: M1Ultra の iPhone 18 Pro(iOS 27.3)・E2E-iOS「スクロール」・横向き。`ifCanSelect("#row_01")` → true 2/2・`notExist("#row_01")` → `element still exists` 1/1・`tap("#row_01")` → `drawn area (78,208 718x0)` で断る 2/2。ios-xcuitest でも各 1/1。`exist` は OCR が描かれていないと読んで正しく赤
- 原因の観測: `notExist` と `ifCanSelect` は可視性を見ない決まり(docs/commands.md の「否定系と Empty 系は可視性を見ない」)。in-app の一覧は高さ 0 の入れ物を落とし、行は切り抜く前の枠で残す。xcuitest モードは見えている範囲(大きさ 0)を申告していて `tap` だけが読む
- 判断(2026-12-30・おすすめで決めた): 見えている範囲が空の要素を「無い」と扱うと、切り取らない親の外に描かれたバッジや、送れば見える行まで無いことになり、今の赤が誤った ✅ に変わる
- 見直す条件: 潰れない配置の画面でも同じ答えになったとき
- 関係: OI-427(一覧が潰れる配置そのもの)

### OI-676 iOS の `back()` が、2画面目でメニュー・アクションシートを閉じただけで画面は戻っていないのに、注記なしの ✅(アクションシートは cancel の動作まで走る)(アクションシートは直した・メニューは閉じるアニメの間に読むので黙る)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 据え置き・方針で直さない
- 運用: 要注意 — `back()` は合否を変えない設計(DR-294)で、戻ったかは次の検証で確かめれば赤になる
- 優先度: 中 — 誤った緑に近い(戻っていない事実を何も言わず、次のステップの赤に理由が付かない)
- 費用: 重 — 見込み: in-app ブリッジに画面の段数(ナビゲーションの深さ)の申告を足して版を上げ、SwiftUI・UIKit・RN の back の前後で確かめる。木と今の申告だけでは見分けられないと確かめた(下の反例の確かめ)

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 im4 F1
- 観測: M4Max -01・-02・E2EX-iOS(SwiftUI・NavigationStack)のメニュー画面(`#nav_menu` → `#btn_open_menu`)とダイアログ画面(`#nav_dialogs` → `#btn_action_sheet`)。Im49_G(run 20261208-191426Z-68558793)で「開く → `back()` → `notExist`(層)→ `exist(#btn_open_menu / #btn_action_sheet)` → `textIs`」を 5 周ずつ。back の 10/10 が status=passed・notes なし・note なし。直後の `exist(#btn_open_menu)`・`exist(#btn_action_sheet)` が緑 = 画面は戻っていない。メニューは `menu=none` のまま閉じ、アクションシートは毎回 `#txt_dialogs_result` = `sheet=cancel`(アプリの cancel 役のボタンの動作が走った)。別 run(Im49_F.S0020/S0030・-01/-02)でも注記なし 2/2
- 追加の形: SwiftUI の横向き(Im49_W・run 20261208-193841Z-c3b879a4・-01)3/3 同じ。RN(E2EX-RN・Im49_V・run 20261208-193634Z-fd20a27c・-02)も 3/3 メニューだけ閉じて notes なし。対照: Flutter(E2EX-Flutter・横向き)は back がメニューに効かず `back-ineffective` が正しく出る。CMP(E2EX-CMP)は1回の back でメニューが閉じ画面もホームへ戻った(notes なし = 戻ったので事実どおり)
- 期待: 画面が戻らず前面の層だけ閉じたなら `back-closed-layer`(`BackEffect.layerClosedNote`)か同等の注記で言う。アクションシートの cancel が走ったことも事実として言えると良い
- 原因の観測: 推測 — `Sources/FTCore/BackEffect.swift` の `closedLayerOnly` は「後の木の識別子が前の木の識別子の真部分集合」を要求する。MCP の木(XCUITest)では、メニューが開いている間は背面の画面が木から消えメニューの 3 項目(menu_item_copy/share/delete)だけになる(`ft_tap #btn_open_menu` の snapshotAfter で観測)。DSL の observationSnapshot も同様なら、閉じた後の木(画面の id)は前の木(メニューの id)の部分集合にならず判定が立たない。アクションシートの項目は id を持たない(SwiftUI confirmationDialog の Button)ので「消えた押せる要素」も空。DSL 側の前後の木は未取得
- 直し方: 原因を測る — DSL の前後の木を取り、部分集合の条件が成り立たない事実を確かめる。広げるなら反例(画面が戻った回)と見分ける(MN-108)
- 関係: DR-294 の「最初の画面で開いたメニュー・ポップアップを `back()` で閉じる形は未測定」の、最初の画面でない側(cac4215de)
- 追記(2026-12-09・探索 r2 aultra の対象外の記録): Android の形 — View で回転が Activity を作り直し自動ダイアログが開き直った後の `back()` が、ダイアログを閉じただけで画面が戻っていないのに注記なしの ✅(Aultra9b_B.S0010・MCP で回転後のダイアログを確認・1/1)。iOS の「前面の層だけ閉じた」と同じ型(Android の `back-closed-layer` の対象外)
- 材料(2026-12-11・手元 iPhone 18 Pro -02/-03・E2EX-iOS・inapp-boost・メニュー画面・各 1/1): DSL の木はメニューを開いている間 `menu_item_copy` / `share` / `delete` と押せる入れ物だけで、in-app のモーダルの申告(3 つのまとまりを外した = 失敗文の `a modal view or popup layer at (0,0 402x874) is open and left 3 element group(s) out of the tree`)が付く。`back()` の後の木は画面の要素(`#btn_open_menu`・`#txt_menu_result = menu=none`・ナビゲーションバー)で、前の木の識別子の部分集合にならない = `closedLayerOnly` が立たない推測は確定。「層だけ閉じた」の材料は木にある: 前の木のモーダルの申告が後の木で消え、枠の外の要素が戻った(`FrontModalWatch.gone` と同じ証拠)。次は反例の確かめ: 申告のある層の上の `back()` が層を閉じたうえで画面も戻した回(シートの上のナビゲーション等)を、この証拠だけでは見分けられないので、外したまとまりの説明(`Toolbar` / 画面の題名)を前後で比べて見分けられるかを既存の SUT で確かめる
- 検証の所要(2026-12-11): 一時シナリオ2本(開いた木・back の後の木を失敗時の要素一覧で採る)約 10 分
- 反例の確かめ(2026-12-11・過去の結果のモーダルの申告の見本の全数と、前回の木): 今の材料では「層だけ閉じた」と「層を閉じて画面も戻った」を見分けられない。①モーダルの枠はメニューでもダイアログでも画面全体(`UITransitionView (0,0 402x874)`)で、`FrontModalWatch.gone` の証拠(枠の外の要素が戻る)は立たない。②外したまとまりの見本のラベルは `"Toolbar" "E2EX ホーム" "メニュー"` の形(親の画面の題名と今の画面の題名)で、戻った先のホーム画面にも題名「E2EX ホーム」と行「メニュー」が両方ある = 「見本のラベルが後の木にある」は戻った回にも当たる。CMP の見本はラベルが無い(`Compose scene behind a popup layer`)。③反例は実在する(CMP の1回の back でメニューが閉じ画面もホームへ戻った)。見分ける材料の候補: in-app ブリッジが画面の段数(`UINavigationController` の積み = SwiftUI の NavigationStack・UIKit・RN の画面のスタックが使う)を申告し、前後で減っていなければ「層だけ」。CMP・Flutter は申告できない = 黙る(反例の側に倒れない)
- 検証の所要(2026-12-11・反例の確かめ): 過去の結果の見本の集計と読み 約 20 分
- 直し(2026-12-11・アクションシートの部分): inapp-boost モードで、back の前の木にモーダルの申告があり後の木で消え、in-app の `/backgesture` の積み(段数 2 以上)の段数が前後で同じなら `back-closed-layer` を付ける(`BackEffect.closedModalOnly`。照会はモーダルの申告がある回だけ)。手元の Simulator・E2EX-iOS で、アクションシートの back に注記が出て(2/2)、モーダル無しで戻る対照は注記なし(2/2)。反例の CMP(E2EX-CMP・1回の back でメニューを閉じて画面も戻る)は注記なし(1/1。CMP は UIKit の積みを持たない)
- 据え置き(2026-12-11・方針で直さない): SwiftUI のメニューは閉じ始めてから約 1.2 秒、モーダルの申告が残ったまま要素 0 個になり(in-app の木と `/backgesture` を 0.1 秒ごとに読んで観測。段数は 2 のまま)、back の直後の1回の読みはこの途中の木 = 黙る(2/2)。拾うには閉じるアニメの終わりまで待つ必要があり、遷移・アニメの完了は待たない方針で据え置く。誤った注記ではなく取りこぼしの側
- 検証の所要(2026-12-11・直し): 実装と単体テスト 30 分・レビュー2回 15 分・デバイスでの確かめ(iOS 2回・CMP 1回・手での読みの観測)約 25 分

### OI-775 iOS(inapp-boost)で別 UIWindow の全面モーダル(半透明の膜)を開いたまま `openURL` した後、`select("#txt_screen_title")` は 5.6 秒待って「element not found」の ⚠️ スキップ(膜の裏は木から外れている注記)なのに、続く `.textIs("セレクタ")` は注記 `found-in-xcuitest-tree` で ✅(1つの検証の中で「無い」と「在って値が合う」が並ぶ)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 据え置き・方針で直さない・低頻度
- 運用: 合否に響かない — 合否は事実どおり(膜の裏の題名は人にも見える)。記録の食い違いと select の待ち 5.6 秒の損
- 優先度: 低 — 記録の食い違い・時間の損(1回だけの観測)
- 費用: 軽 — 見込み・不確か: select が XCUITest の木へ落ちない経路を読んでから決める

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r3 ilocal F2
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01・E2E-iOS(SwiftUI)のダイアログ画面の `#btn_show_overlay`(OverlayWindow・キーウィンドウにしない別 UIWindow)・load1 約 10。`launchApp()` → `tap("#nav_dialog")` → `tap("#btn_show_overlay")` → `wait(2.5)` → `exist("#btn_overlay_close", scroll: .noScroll)` ✅ → `openURL("fte2eios://screen/selector")` → `select("#txt_screen_title")`(5611ms・skipped・absence-behind-modal の文)→ `.textIs("セレクタ")`(5428ms・✅・notes `found-in-xcuitest-tree`)→ `tap("#btn_back")` ❌「a window in front of the app at (0,0 402x874) covers 16 element(s)」。1/1・未反復(run 20261209-202705Z-4da34d22・レポート scenario-20261210-052747-429-Ilocal3_Dlg_S0020.md)。失敗時のスクリーンショットは膜の裏にセレクタ画面
- 原因の観測: 一部 — select と textIs が別の木で答えた事実は結果 JSON の timeline で観測済み。select だけが XCUITest の木へ落ちない理由はコード未読 = 材料不足
- 直し方: 原因を測る — 同じ手順を3回回して再現を確かめ、select の解決の経路(in-app の木で無いときに XCUITest の木を引く分岐)と textIs の経路の違いをコードで読む。揃えるなら「どちらも同じ木の答え・同じ注記」にする
- 関係: なし
- 検証の所要(2026-12-11): 経路を読んだ・約 30 分。原因はコードで確定 — assert 系は未発見のとき XCUITest の木を照会して見えていれば緑にし(`StepExecutor+Assert.swift`・DR-199)、`select` は照会から外してある(`StepExecutor+Actions.swift` の `action != "select"`。掴めなければ skipped の契約)。揃えるには select の契約の変更(膜の裏を掴む)と見えているかの照会が要り、観測も 1/1 = 据え置きの判断材料(反復と方針)待ち
- 検証の所要(2026-12-11・2回目): 探索 r4 で材料は増えていない・約 5 分。select の契約を変えるかの方針待ちのまま
- 据え置き(2026-12-11・ユーザー決定・DR-310): select は膜の裏を掴まない今の契約のまま。合否は事実どおりで、残るのは記録の食い違いと select の待ちの損だけ

### OI-758 Android で `hideKeyboard()` でキーボードを閉じた後(`keyboardIsNotShown()` ✅)の `pressEnter()` が欄の IME アクションを発火し、セレクタなしの `type("zz")` が欄へ文字を足す。どちらも注記なしの ✅(人はキーボードが無いので、欄を叩き直してから打つ)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 据え置き・方針で直さない
- 運用: 合否に響かない — アプリの状態は事実どおりに変わる(人も欄を叩けば同じ結果を作れる)。人の手順と違う状態で通ったことが記録に残らないだけ
- 優先度: 低 — 注記の欠落
- 費用: 軽 — 見込み: (a) なら pressEnter と焦点の欄への type の入口でキーボードの表示を読み(`KeyboardWait.isShown`)、出ていなければ注記を足す1箇所
- 決定(2026-12-10・おすすめで決める委任): (c) 今のまま(DR-304)

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r2 amax F1
- 観測: M1Max Pixel 10 Pro(Android 17)-01/-02・E2E の CMP・Flutter・RN の「テキスト入力」・縦。`launchApp` → `tap("#nav_input")` → `type("#field_single", "ab")` → `hideKeyboard()` → `keyboardIsNotShown()` ✅ → `pressEnter()` ✅(notes なし)→ `textIs("ime=0")` ❌ actual "ime=1"。同じ前置き → `type("zz")` ✅ → `textIs("single=ab")` ❌ actual "single=abzz"。3フレームワーク × 各1回 + RN の追試 = pressEnter 4/4・type も同数(結果 JSON の例: E2E-Flutter run 20261209-193502Z-62cc3ec0 の Amax2_CF.S0010)
- 原因の観測: 推測 — docs/commands.md の pressEnter の焦点待ちは「焦点の欄かキーボードが木に出るまで」= 焦点が残っていれば撃つ設計で、キーボードの表示を門に入れていない筋(コードは未読)
- 選択肢:
  - (a) 撃つ(合否は今のまま)が、キーボードが出ていない欄へ打った・Enter を送った事実を注記に残す
  - (b) 撃つ前に焦点の欄を叩き直してキーボードを出す(人の手順に揃える)
  - (c) 今のまま(human-reachability-policy = 人ができる操作なのでツールが最善を尽くす、の範囲として据え置き)
  - おすすめ: (a)。合否は人が作れる結果と同じで正しい。(b) は欄を叩く操作を足すので、叩くと中身が変わる欄(候補が出る・選択が変わる)で副作用を作る
- 関係: なし

### OI-474 iOS の Compose Multiplatform の範囲スライダーで、つまみを名指して `setSliderValue` すると1段で値を飛び越し、合わせられない
- 状態: 再現済み
- 確認: 9177abc78(2026-12-02)
- 属性: 据え置き・方針で直さない
- 運用: 回避不可 — CMP の範囲スライダーの値を変えて確かめるシナリオは書けない(Flutter はつまみを `#range_slider >> .slider[n]` で合わせられる)
- 優先度: 低 — 赤になる側で、失敗文が飛び越しを言う

出典: シナリオ作成の評価 14回目(2026-12-02・`_work/scen-eval-20261202/`)の ip_e2ex_cmp・r3_e2ex_flutter_ios(範囲スライダーへの `setSliderValue` が両モードで赤)。測った記録は `_work/oi-measure-20261202/NOTES.md`
- 直したところ(2026-12-02): xcuitest の添え書きがフレームワークを Flutter と決めつけていた → 自前描画一般の言い方に。入れ物を指した曖昧の断りに、つまみの書き方を並べる
  (子なら `#id >> .slider[n]`・兄弟ならラベル。DSL と MCP)。Flutter の inapp-boost は `#range_slider >> .slider[1]` / `[2]` で 30% / 70% に合った
- 残り(観測): E2EX-CMP の inapp-boost で `setSliderValue("範囲の先頭", 30)` が `the slider stopped at '80.0', not 30: one step moves it from '20.0' to '80.0', past the value`。
  CMP の木ではつまみが入れ物の兄弟で `slider "範囲の先頭" value="20.0"`・`slider "範囲の末尾" value="80.0"`
- 原因(2026-12-02 に観測): 失敗時の木で `slider "範囲の先頭" value="80.0" (298,408 24x44)`・`slider "範囲の末尾" value="80.0"`・`staticText "range=80-80"` = 読み違いではなく、
  アクセシビリティの増分1回で始点のつまみが終点のつまみの値まで実際に動いた(264ms・帯のタップは撃っていない)。アプリの値も 80-80 のまま残る
- ドラッグの確かめ(2026-12-02・E2EX-CMP の inapp-boost・`gesture("#range_slider")`): 重ならないつまみは 20 → 27、終点と重なった(80-80)つまみも左へのドラッグで始点が動いた(→ 33)。
  ドラッグは届くが、刻みの無いスライダーは 1pt で約 0.27 動くので狙った値ちょうどに止められない
- 据え置き(2026-12-02): `setSliderValue` は値を丸めずに比べる(刻みの無いスライダーで別の値に止まって緑にしない)ので、ドラッグで近づけても合格にできない。
  利用者向けの注意(gestures の注意点・known_caveats)に、`gesture` のドラッグと表示の正規表現で確かめる書き方を書いた。見直すのは刻みのある CMP の範囲スライダーで同じ飛び越しが出たとき(ドラッグで合わせられる)
- 検証の所要(2026-12-02): 名指しの確かめ(Flutter・CMP 各1本)約5分・直しの確かめ約3分・1段の飛び越しの確かめ(失敗時の木を読む)約5分

### OI-379 iOS の in-app ブリッジの読むだけのハンドラの `mainSync` に上限が無い
- 状態: 据え置き
- 確認: コミット未記録(2026-11-25)
- 属性: 据え置き・方針で直さない
- 運用: 合否に響かない — main が塞がった間は /status も同じ `mainSync` で待つので、上限を付けても受け付けの詰まりは変わらない
- 優先度: 低 — 観測例が無く、直しても詰まりの形が変わらない
- 補足: コードで経路を読んだ。デバイスで未観測

- 据え置きの理由: 受け付けは単スレッドで、/status 自身が main で待つ(readiness の設計)ので、他のハンドラへ上限を付けても main が塞がっている間は新しい要求を受けられない。違いは呼び手が時間切れ(504/409)を受けるか自分の待ちで切れるかだけで、上限の数字の根拠(DR-4)が書けない。見直す条件: main が塞がっても /status だけは答える設計へ変えるとき、または読むハンドラの待ちで受け付けが塞がった観測が出たとき
- 経緯: ②(`/clear` の deleteBackward 経路でキャレットを末尾へ寄せる)・④(DOM type の読み返しで枠が同じ欄だけを比べる)は 307 で直した。③(Hybrid の長押しの ref 引き直し)は in-app の `/press` が常に 501 で、`HybridFallbackDriver.press(ref:)` を呼ぶ本番の経路が無い(シナリオ実行は StepExecutor がセレクタで引き直す・ライブ操作は座標・MCP の iOS は XCUITest)ため外した

### OI-291 scrollFrame の枠の外にある固定要素を探すと、最初の読みで枠の外と分かっていても払い切る
- 状態: 再現済み
- 確認: 657e032d1(2026-11-19)
- 属性: 据え置き・方針で直さない
- 運用: 回避可
- 優先度: 低 — 時間の損だけ(①の scrollFrame に行を渡した形は直した = 行を収める容器を払う)

出典: シナリオ作成の評価 3回目(2026-11-19・`_work/scen-eval-20261119/`。AI のセッション 65 本が作った 332 本を、作成と別の端末で本番の経路 = `fleetest run`・inapp-boost・テキストの可視性検証ありで 93 回・延べ 446 本回した。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・実行ログは `logs/run-*.log`)
- ① r3_e2ex_cmp_4a: `ft_scroll_to(selector: "#nav_search", scrollFrame: "#nav_pager")`(一覧の先頭の項目 = 容器でない)が 66px 動いた後「nothing moved at all during the search … raising maxSwipes will not help」で端扱い。AI は一覧が 6 項目だと誤認しかけた(容器は id の無い `other scroll`)
- ② r2_e2ey_cmp_ios: スクロール枠の外の固定要素 `#txt_staggered_result` を `scrollFrame: "#grid_staggered"` で探すと、round 0 で「only outside scrollFrame (16,134 110x24)」と分かっているのに 8 払い+逆 8 で 34.8 秒
- 測定(11/19 06:3x・4a・縦・MCP): 同じ `ft_scroll_to(selector: "#nav_search", scrollFrame: "#nav_pager")` は 2 払いで届いた。1 回目の払いの後、scrollFrame に渡した `#nav_pager` 自身が中身と一緒に送られて `(0,246 1080x68)`(容器 `other scroll (0,312 …)` の上端をまたぐ 68px の帯)になっていた = **scrollFrame に渡した行は中身と一緒に動くので、払う場所が払うたびに細く・画面の外へずれる**。対象が遠いと次の払いが細い帯の中になり「nothing moved」へ落ちる(①の原因)
- 据え置きの理由: 同じ id の要素が後から枠の中に現れうるので、枠の外に見えたことで打ち切らない。症状が実害(誤った結論)になったら見直す
- 評価 5回目(11/21・`_work/scen-eval-20261121/`): mix_cmp_emu。固定のヘッダの `#btn_scroll_top` に `scrollFrame: "#list_rows"` を付けた `ft_scroll_to` が `round 0: only outside scrollFrame (48,516 272x144)` を出した後、8 払い + 逆向き 8 ドラッグ = 35 秒探して失敗

### OI-225 iOS(inapp-boost)で、合成タッチに、表示が変わったのに「the screen looked the same when it settled」と注記する(WebView の DOM 要素・UIKit の入力欄・SwiftUI の行)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・方針で直さない
- 運用: 合否に響かない(注記だけ・判定は緑で正しい)。実機の分は iOS ブリッジ 333 で直した。残りは Simulator の CMP とアラートを開くタッチ
- 優先度: 低 — 注記は「整定した時点で同じに見えた」でぼかしてあり、事実と食い違わない

出典: `_work/explore-20261113c/findings-phys.md`(54周目 phys F1)。iPhone SE3(実機)の E2E-iOS の WebView 画面で、リンク・送信・アリアラベル・変形・固定の5つのボタンへの tap の全部に「activate did not fire -> synthetic touch …; the screen looked the same when it settled after the synthetic touch」(1 run 中 5/5)。直後の `textIs("wv_result=*")` は5つとも緑 = DOM の表示は変わっていた。Simulator の同じシナリオの最近 14 本では 0〜2 件/本。注記は in-app ブリッジの `pixelPrint`(`drawHierarchy(afterScreenUpdates: false)`)の前後一致で出るが、WKWebView の描画が写らないのか、JS の反映が整定より後なのかは確かめていない = 材料不足。同じ SE3 で `tap("#field_single")` にも同じ注記(キーボードが出たかは見ていない)
- 11/13 に測定(SE3・1/1 で再現): in-app の絵(`/screenshot` = `drawHierarchy`。注記の比べと同じ撮り方)は WebView の中身を写す —— タップの前は `wv_result=-`、タップのステップが返った直後の絵は `wv_result=link`、1.5 秒後も同じ。= 「撮り方に写らない」は否定。注記はブリッジの中で合成タッチの直後の整定(メインスレッド)の終わりに比べるので、別のプロセスの WebContent の描画が整定より後に来た(直後の撮影には間に合う)= 間合いの問題
- 2026-11-15(55周目の補い phys F1・SE3・7/7): WebView 以外でも出る —— `tap("#field_single")`(UIKit の欄。直後の `keyboardIsShown` が緑 = キーボードが出た)と `tap("#row_30")`(直後の `textIs("#txt_row_selected", "selected=row_30")` が緑 = 同じプロセスの SwiftUI の文字が変わった)の両方に同じ注記。対照: アラートのボタン `#btn_dialog_ok` の合成タッチには付かない。「別プロセスの WebContent の描画が遅れる」では SwiftUI の行を説明できない。キーボードはアプリの窓の外なので `drawHierarchy` に写らない、SwiftUI の更新が整定より後の描画で入る、はどちらも推測 = 材料不足。次の一手(測る口): 注記を出した回に、比べた前後の指紋と、整定の後さらに1フレーム待って撮った指紋を注記の材料として返す(ブリッジの版上げが要る)。Simulator では同じ画面でこの注記がほぼ出ないので、実機だけの間合いかを見分けられる
- 据え置きの理由: 注記の文は「整定した時点で同じに見えた」+「後から反応する処理(RN の onPress 等)はまだ動きうる」で、事実と食い違わない。直すなら、WebView の DOM へ撃った回は注記の「後から反応する」の例に WebView を足すか注記を出さない(ブリッジの版上げが要る)
- 測る口(2026-11-25・iOS ブリッジ 312): 注記を出した回に、比べた前後の指紋と1フレーム後に撮り直した指紋を同じ注記へ足した(`pixel prints before=… after=… one-frame-later=… (differs from before | same as before)`)。1フレーム後に違えば「整定より後に描画が入った」と分かる。実機では未通過
- 追記(探索 2026-12-04): 再発(探索 2026-12-04): r1-iultra(Simulator・CMP の iOS・M1Ultra -03・E2EY-CMP の引き伸ばせるシートで `tap("#txt_mini_title")` が「the screen looked the same when it settled … pixel prints before=f6995b4a763fbc1a after=… one-frame-later=… (same as before)」の注記付きで緑・直後の読みで sheet=half = シートは開いた。`setTextSize(.accessibility)`・横向きの後に縦へ戻した直後・1/1)。OI-225 は実機の記録で、Simulator の CMP で1フレーム後も同じ指紋の例が出た(指紋の口は同じ)。
- 2026-12-04(実機の分の原因・iOS ブリッジ 333): 実機の指紋は画面が変わっても run の中ずっと同じ値だった —— 同じ撮り方で撮り直した絵は色数 206〜386 と毎回違うのに、指紋(`InAppRenderCatchUp.pixelPrint` の `hasher.combine(data)`)が変わらない(SE3・E2E-RN の2本で合成タッチ 30/30 に「looked the same」)。`Data` のハッシュが実機では中身を畳まない(macOS では全体を畳むことを確かめた。実機の仕組みは推測)。バイト列を明示して畳む直しの後は 0/30。実機で「表示が変わったのに同じに見えた」の分はこれで説明がつく。Simulator の CMP の例(上の追記)は別の形で、据え置きのまま
- 追記(2026-12-08・探索 r3 im4): アラートを開くタッチの形: E2EX-RN の iOS(M4Max -02・Simulator・inapp-boost)で `tap("#btn_alert")`(`Alert.alert` = UIAlertController)に「the screen looked the same when it settled … pixel prints before=X after=X one-frame-later=X (same as before)」が 2/4 で付くが、直後の `tap("キャンセル")` が通り `alert=cancel` = アラートは開いていた。「アラートのボタンの合成タッチには付かない」の対照は、アラートを開くタッチ(アラートは別の窓)には当たらない

### OI-224 失敗文の添え書きが、後の操作が効いた後でも、前の「画面が変わらなかったタップ」(選択中のタブの押し直し等)を「飲まれたかも」と名指す
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・方針で直さない
- 運用: 合否に響かない(添え書きだけ・「may have been swallowed」とぼかしている)
- 優先度: 低 — 帰属が的外れになることがある

出典: `_work/explore-20261113c/findings-im4.md`(54周目 im4 F1)。launchApp の直後(既にホーム)に `tap("#tab_home")` → ダイアログを開いて OK → `back()`(自前の戻るの画面なので効かない・注記は事実どおり)→ `exist("#nav_dialog")` の赤に「earlier, the screen was also unchanged between tap id=tab_home and the tap after it — that interaction may have been swallowed」(RN・SwiftUI・CMP の iOS で 6/6)。原因は観測済み: `StepExecutor.earlierTapsHint` は「直前のタップが画面を変えないのが正常な操作でも、その前のタップが効いていなかった事実は消さない」設計で、後の操作で画面が変わっても外さない。**据え置きの理由**: 名指す事実(そのタップの後に画面が変わらなかった)は正しく、文はぼかしてある。後の操作が効いたことで外すと、空振りした保存の後に戻って赤になった形(sut-ec-mobile)で名指せなくなる。効かなかった `back()` は別の注記が既に言っている
- 追記(探索 2026-12-04): 別の形(探索 2026-12-04・次の一手の候補: 同じ項目で扱い、据え置きを再評価する): ①r1-aultra F2(3/3: E2E-Android・E2E-CMP): `tap("#field_single")` ✅(全画面キーボード・または下半分のキーボードで木が6要素へ変わる = tap は効いて画面は変わっている)→ `tap("#btn_input_clear")` ❌ の失敗文が「(earlier, the screen was unchanged between tap id=field_single and the step after it — that interaction may have been swallowed)」・注記 `unchanged-tap-before-failure`。画面の変化の比べ方が、要素0個の木を「変化なし」側に数えている筋書き(推測・コードは未読)。E2E-RN の同じ手順では出ず(失敗文は覆いの断り)。②r2-amax F3(1/1): E2EY-RN の Android「文中リンク」で `tap("#row_with_link")` ✅(注記「button "こちら" sits inside the target and covers its centre, so this may have triggered button "こちら" instead」= 実際に「こちら」が押された)→ `textIs("#txt_links_result", "link=row")` ❌ の失敗文が「the preceding tap id=row_with_link did not change the screen at all; the interaction may have been swallowed」(注記 unchanged-tap-before-failure)。tap 自身の注記と後続の失敗の添え書きが別々の判定から出て突き合わされていない(推測)。どちらも「その tap 自体が効いた(または注記が事実を言った)」のに「飲まれたかも」と名指す形で、OI-224 の「後の操作が効いた後でも前の tap を名指す」とは入口が違う。r3 の材料: ①(r3-amax)の再現で、`#row_with_link` (48,1059 1184x168)・`button "こちら" (635,1092 225x102)`・行の中心 (640,1143) は「こちら」の枠の中。2つ前の `linkText` の tap も同じ y(1143)の「こちら」を押して link=inner にしている = 結果の文字が変わらないのは「同じリンクを2回押した」ことと矛盾しない。既定の文字では こちら が (424,765) で行の中心から外れ、`tap("#row_with_link")` は link=row で緑(1/1)= 中心が覆われる形だけで出る。2つの文が別々の判定から出て突き合わされていない点はコードを読んでいない
- 追記(2026-12-08・探索 r1 iultra F2・r1 alocal F2): 再発 — 失敗と関係のない別の scene の「画面が変わらなかった tap」を失敗文の1行目の末尾で「飲まれたかも」と名指す
  - iultra F2(M1Ultra -02・E2E-RN 1/1、-03・E2E-Flutter 1/1 = 2/2): scene 2 で空の欄の送信を2回(2回目は変わらないのが正常)→ scene 3・4 で画面が4回変わった後、期待の誤りの `textIs("submitted=-")` の失敗文に `(earlier, the screen was also unchanged between tap id=btn_input_submit and the tap after it — that interaction may have been swallowed, …)`
  - alocal F2(手元 -01・E2E-Android・1/1): scene 5 の `repeatWhileCanSelect` の本体の最後の `tap("#btn_maybe_dialog")`(偶数回目 = 開かないのが契約)が、scene 6 の `tap("#btn_no_such_alocal")` の `cannot resolve the locator` の1行目に `(earlier, the screen was unchanged between tap id=btn_maybe_dialog and the step after it — …)` と付く
  - 材料(コードで観測): `unchangedEarlierTaps` は tap 以外の画面を変える操作でしか空にならず(`Sources/FTCore/StepExecutor+Actions.swift`。検証は消さない・tap は残す)、scene の境でも捨てない。失敗時の絞りは「今の木の署名 == そのタップの時点の木の署名」だけ(`StepExecutor+TapDiagnosis.swift` の `stillUnchangedEarlierTaps`)なので、A→B→A と同じ画面へ戻ると何 scene 前のタップでも残る(コードの doc 自身は「その後に画面が変わったなら挙げない」と言う)。1行目に連結する形(`earlierTapsHint`)は DR-283 の対象
  - 見直しの材料: 「間で画面が変わったか」を署名の一致でなく、そのタップの後に別の署名を観測したかで判定すれば、この形は挙がらなくなる(軽い見込み)
- 追記(2026-12-08・探索 r3 ilocal2): 無関係な前の tap を添える別の文: E2EY-Flutter の iOS(手元 -05・inapp-boost)の選択モードで、長押しで選択モードに入った後の `select("#sel_row_04").checkIsON()` の正しい ❌ の失敗文に「(the element that tap id=sel_row_03 hit has moved (0,48) since that tap — … for example the keyboard opened and pushed the content up …)」が付く(2/2)。動いたのは仕様どおり出たアクションバーのぶんで、検証の対象は別の行。SwiftUI(-04)の同じ手順には付かない
- 再発(2026-12-09・探索 r3 ilocal): 「the preceding tap … did not change the screen at all」が `repeatWhileCanSelect` で同じタブを2回押した後の `textIs` の期待違いに付く(既知の形)。別の入口(寄せで結果の表示が木の外へ出た)は直した(寄せを撃った tap の無変化は寄せの後の木と比べる)
- 再発(2026-12-10・探索 r1 alocal F4): 別の入口 = 押した結果の表示が初めから木の外(折り返しの下)。手元 Pixel 10 Pro(Android 17)-01・E2E-Android(View)のコントロール・横向き・1/1(run 20261210-040317 の Alocal1_H.S0010): `clearAppData()` → `launchApp()` → `tap("#tab_controls")` → `rotateTo(.landscape)` → `tap("#btn_enables_late", scroll: .down)` ✅ → `select("#txt_late_result").textIs("late=tapped")` ❌「element not found: id=txt_late_result (the preceding tap id=btn_enables_late did not change the screen at all; the interaction may have been swallowed)」。失敗時の木で `#btn_enables_late`(204,912 355x144)は容器(156,307 2700x757)の下端・`#txt_late_result` はその下で木の外。検証だけ `select("#txt_late_result", scroll: .down)` にすると 3/3 で `late=tapped` ✅(run 20261210-040640 の Alocal1_I・-01〜-03)= tap は押せている。原因の観測: 推測(無変化の判定が tap の前後の木の比較で、変化が木の外で起きた形を区別できない筋。この回の tap が押せていたかは、縦へ戻すと Activity が作り直される SUT の性質で確かめられず、3/3 の対照からの推測)。12/09 r3 で草稿 置換文字の読みの直し へ入れた「寄せで結果の表示が木の外へ出た」入口とは別
- 再発(2026-12-10・探索 r2 ilocal2 F2・phys F1): WebView の形 — 横向きの WebView で `tap(".link&&WebView リンク")` の結果 `wv_result=link` が WebView の枠の下(折り返しの下・木の外)に出ると、続く `select("wv_result=*"[, scroll: .up]).textIs(…)` の赤が「the preceding tap … did not change the screen at all; the interaction may have been swallowed — its point was inside "WebView リンク", which is in front of the target」と、効いていた tap を名指し、木に居ない対象の「手前」と言う。iOS の E2E-RN(inapp-boost・DOM 経路)手元 -04・1/1(run-20261210-042436-2c8acbc3 の Ilocal22_RN戻り.S0030。`select("wv_result=*", scroll: .down)` にすると ✅ = tap は効いていた)。Android の実機 Pixel 4a・3a(E2E-Android・横)各1回 = 2/2(report scenario-20261210-042704-642-Phys2_Ctl_C3.md ほか。MCP の ft_scroll_to で `wv_result=link` を確認)。原因の観測: 材料不足(「in front of the target」を何と比べたかは未読)。r1 の追記(押した結果の表示が初めから木の外)と同じ型の WebView の形
- 追記(2026-12-10・探索 r3 phys F1): 無関係な理由を添える別の入口 = 動かしたのはツール自身の探索の払い — 実機 iPhone SE3(inapp-boost)・E2E-iOS(SwiftUI)のセレクタ画面・横向き。`rotateTo(.landscape)` → `openURL(…selector…)` → `tap("共通ラベル", scroll: .down)`(複数一致・先頭の staticText を押した注記)→ `select("#txt_selector_result", scroll: .up)`(足跡 `[clip-recovery-drag] … moved=7/max69`)→ `textIs("result=shared")` ❌ の失敗文が「the element that tap text=共通ラベル hit has moved (0,69) since that tap — the layout shifted after that tap (for example the keyboard opened and pushed the content up)」と言い、本命の「押したのは押せない文字だった(複数一致)」を落とす(2/2・run 20261209-202005Z-e5b83503 の Phys3_J.J2・203116Z-fc627925 の Phys3_L.L2)。Android の実機 Pixel 4a・3a の同じ手順は、払いで押した文字が木の外へ出て何も付かない(4/4)。縦で送らない対照は両 OS とも正しい複数一致の診断(2/2・1/1)。原因の観測: 観測済み(コード)— `lastTapHint`(`Sources/FTCore/StepExecutor+TapDiagnosis.swift:362〜389`)は複数一致の押せない型の事実(`ambiguousUnpressableFact`)を「木の署名が tap の前と同じ」枝(:362〜378)でだけ添え、払いで署名が変わると「moved」枝(:379〜389)へ落ちて移動の理由を問わずキーボードの例を言う。直しの候補: tap と失敗の間にツール自身の探索の払いがあった回は「レイアウトが動いた(キーボード等)」と言わず、複数一致の押せない型の事実は署名の一致によらず残す(軽い見込み)
- 再発(2026-12-13・探索 r3 iultra): 冪等な tap の形 — M1Ultra iPhone 18 Pro(iOS 27.2)-01・inapp-boost・E2E-CMP の横向きで、`for` の2周目の同じ `tap("#btn_allow")`(既に result=allow)の後の `textIs` の期待違いの赤に「the preceding tap id=btn_allow did not change the screen at all; the interaction may have been swallowed …」(1/1・run 20261212-185845Z-fd8f304e)。交互に開く `#btn_maybe_dialog` の偶数回目(仕様でダイアログを開かない)の後の赤にも同じ添え書き(E2E-iOS・E2E-Flutter・E2E-RN の iOS で 3/3)

### OI-206 数値比較の this* が全角・桁区切りを読まない・Flutter の起動直後の type の read back の赤
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・方針で直さない
- 運用: ②要注意 — 数値比較の `this*`(`thisIsGreaterThan` 等)は全角数字・桁区切り・前後の空白の付いた値を数値に読まず赤になる。比べる前に数値へ直す
- 優先度: 低 — 誤った赤(沈黙しない)・遅さ・文言

出典: `_work/explore-20261109f/findings-*.md`(45周目・11/9)。①Android の E2EX-CMP のホームで、一覧の上に固定の題 `#txt_screen_title` を「容器の外の残り」と読み、`select` が毎回約 5.7 秒の再解決・`tap` は払いを撃って一覧の位置を戻す(alocal F3 DSL 6/6・MCP 5/5。他の SUT のホームでは起きない)②数値比較の `this*` は正規化前の値を `Double()` で読み、"5"+ZWSP・" 5"・全角の "１０"・"1,200" を赤にする・失敗文が数値に読めなかったことを言わない(amax F2 4/4)③Flutter で起動直後の最初の `type('#field_auto >> .textField')` が、欄に入っているのに「read back ""」の 500 で赤(phys F1 9回中7回。同じ画面で clearInput → type は 4/4 ok)④→ 台帳から外した(DR-239)⑤
- 11/9(46周目の回し直し): ①は直っていない(alocal DSL 6/6・select のたびに 7 回の再解決の注記)②は直っていない(amax 4/4)③は直っていない(phys 実機 6 回中 3 回・赤の回も欄に "Ja" が入っている)・47周目も直っていない(phys 4 回中 4 回)
- 据え置きの理由: (①は 11/25 に解消)②数値の読み方を広げるのは書式の解釈の決定が要る ③原因は材料不足
- 2026-11-25(①の再確認・手元の Emulator・E2EX-CMP のホーム): `select("#txt_screen_title")` を3回続けて 0.36〜0.61 秒・再解決の注記なし(11/9 は毎回約 5.7 秒・7 回の再解決)= 解消(11/18 の keptDepth の門 c516bddf6 と同じ形の見込み。この画面の木の keptDepth は確かめていない)。残りは②③
- 測る口(2026-11-25): ①の容器の外の判定を判定の足跡 `container-outside`(選んだ容器の枠・外と読んだか・容器が画面からはみ出ていたか)に残す

### OI-195 iOS の home() の後の読み・操作が待ちの上限まで待ってから赤
- 状態: 再現済み
- 確認: コミット未記録(2026-11-07)
- 属性: 据え置き・方針で直さない
- 運用: ③合否に響かない(待ちの時間の損)
- 優先度: 低 — 待ちの時間の損

出典: `_work/explore-20261107h/findings-*.md`(37周目・11/7)。③iOS の inapp-boost で `home()` の後の読み・操作が待ちの上限まで前面に戻るのを待ってから「did not read or touch it」で赤(im4 F1・17/17。`terminateApp()` の後は 0.47 秒で断る。openURL の直後の戻る途中を断らないための待ち = `StepExecutor.backgroundedAppRefusal`)
- 据え置きの理由: ③の待ちは openURL の直後の戻る途中を断らないための待ち(遅さとの兼ね合い)
- 追記(2026-12-13・探索 r4 im4 F1): DSL の外から背面へ回された形 — M4Max iPhone 18 Pro(iOS 27.2)-01・inapp-boost・E2E-iOS / E2E-Flutter・3/3(run 20261212-192654Z-6e27ebfa ほか): `wait(20)` の間に `xcrun simctl launch <udid> com.apple.Preferences` → 次の `tap` / `exist` が約 49 秒(trace `slow-driver-calls: main.snapshot 49208ms`)待ってから「in the background, so iOS suspended it」・failureKind app-in-background。帰属は正しいが、in-app の読みが時間切れになるまで背面を判定しない(home の印が無いので openURL の待ちの理由も当たらない)。時間切れの前に前面を確かめる経路の有無は未読
- 再発(2026-12-28・r2 iultra): iPhone 18 Pro(iOS 27.3)・inapp-boost で、外から設定アプリを前面にされた後、12 種の操作が約 49 秒待ってから「in the background」で赤

### OI-193 覆われた要素への exist・テキストの検証が注記付きの緑
- 状態: 再現済み
- 確認: コミット未記録(2026-11-07)
- 属性: 据え置き・方針で直さない
- 運用: ①要注意 — RN・UIKit の in-app・Android の View で、覆われた要素への `exist` / テキストの検証は緑のまま注記 `covered-by-front-element` が付く。見えていることを確かめたいなら同じ要素を `tap` してみる(覆われていれば撃つ前に断る)
- 優先度: 中 — ①覆われた要素への `exist` / テキストの検証が注記付きの緑(全数を見て警告のまま据え置き)

出典: `_work/explore-20261107f/findings-*.md`(35周目・11/7)。①RN の iOS で払う前の行の裏のスワイプのボタン・半開シートの裏の行への `exist` / `textIs` が ✅(im4 F2・13/13)、同じ要素への `tap` は「露出 0」で撃つ前に断る。11/7 に注記 `covered-by-front-element`(合否は変えない)を入れた(f12f698fb。M1Ultra の6台で狙った形 6/6・既存のスワイプのクラスの検証に 0 件)。赤へ上げるのは E2E・E2EX・E2EY の全数で注記が付いた検証を1件ずつ見て、見えている要素に付いた例が0と確かめてから
- 11/8: ①の全数(39cf36280 の回帰・1,099 本): 注記は7か所(E2EX-RN の iOS のメニュー・ダイアログ・長押しメニューで、項目を押して閉じた直後の結果欄の `select`)だけで、7か所とも閉じかけのメニューがまだ木の上で手前に残る間の読み。同じ手順を手元の8台と M1Max の4台へ同時に回すと、直後に読むと 12/12 で注記が付き、1秒待つと 0/12(合否はすべて緑)= 遷移の途中の覆い。このまま赤へ上げると正しいシナリオを赤にする(12/12)。赤にするなら覆いが外れるまで待つ形が要るが、遷移の完了は待たない方針と衝突するので、警告のまま据え置く
- 関連(2026-11-25 夜): 塗り順の分からない木(SwiftUI・CMP・Flutter)でも、重なるラベル付きの要素の文字が対象の枠に描かれていれば、画素(OCR)で読んで注記 `covered-by-front-element-read-on-screen` を付けるようにした(OI-387。合否は変えない)

### OI-197 xcuitest の実機でモーダルの裏への tap が警告付きの ✅
- 状態: 再現済み
- 確認: コミット未記録(2026-11-07)
- 属性: 据え置き・方針で直さない
- 運用: ⑥要注意 — xcuitest モードの実機だけ。別ウィンドウのモーダルの裏への `tap` が警告付きの ✅
- 優先度: 低 — xcuitest モードの設計(警告のみ)

出典: `_work/explore-20261107j/findings-*.md`(39周目・11/7)。②SwiftUI で `back()` の直後の木に前の画面の `#BackButton` が残り `exist` / `tap` が ✅(im4 F1・6/6)。手元の8台で直後 8/8・0.5 秒後 6/8・1 秒後 0/8 = 戻る遷移のフェードの間(画面にも描かれている) ⑥xcuitest モードの実機で別ウィンドウのモーダルの裏のボタンへの `tap` が「the tap will land on that overlay」と警告して撃ち ✅(phys F1・2/2。`OverlayWindowOcclusion` は警告のみの設計。inapp-boost は撃つ前に断る)
- 据え置きの理由: ⑥xcuitest モードは警告だけの設計
- ②は消えた(2026-11-26・04f90dc2a・手元 Sim・E2EY-iOS・inapp-boost): `tap("#nav_links")` / `tap("#nav_nested")` → `back()` の直後の `exist("#BackButton", waitSeconds: 0)` が 10/10 not found(11/7 は直後 8/8 で残った)。iOS ブリッジ 317・318 の去り際の戻るボタンを木に載せない直し(`InAppSnapshot.isLeavingBackButton`)の効き目
- 検証の所要(11/26): 台帳とコードの読み(エージェント) + 一時シナリオを書いて `run-file` で5回(1回 約30秒) = 約10分

### OI-186 iOS の `back()` が自前の「戻る」を押さず、戻らないまま緑になる
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・方針で直さない
- 運用: 要注意 — 戻るボタンがナビゲーションバーの `BackButton` でない iOS の画面の `back()` は、戻らなくても緑(注記 `back-stayed-on-screen` が付く形と、付かない形がある)。自前の戻るがあれば `tap` で押し、`back()` の後は戻った画面を確かめる
- 優先度: 中 — 戻らずに ✅(後続で赤)

iOS の `back()` は画面に押せる自前の「戻る」(`#btn_back`)があっても、ナビゲーションバーの `BackButton` でなければ左端のスワイプに落ちる(28周目 iultra F1)。同じ画面に留まったら注記 `back-stayed-on-screen` を付ける(合否は緑のまま)。E2EY-Flutter(iOS inapp-boost)の入れ子スクロール・スワイプ・選択モードの画面では `back()` が戻らないのに ✅(注記なし・または「no effect」付き。27周目 im4 F1・各 3/3。後続は赤)。11/7 の観測: back は左端から右へのドラッグ(y=437)1本で、スワイプの画面ではそれが5行目のスワイプ操作を開いて識別子の組が変わり `back-stayed-on-screen` が黙る。Flutter の戻るは id=btn_back で `BackButton` の探しに拾われない
- 据え置きの理由: 自前の「戻る」を押すと、どれが戻るかを書き手でなくツールが決めることになる。注記で知らせる(11/6)
- 別の形(2026-11-27・探索4周目 im4 F1・M4Max の iPhone 18 Pro(iOS 27.2)・inapp-boost・DSL): E2EX の RN・CMP のホーム(最初の画面・一覧)で `back()` が一覧の行を押して別の画面(「引っ張って更新」「時刻ピッカー」)へ進んだのに ✅・注記なし(RN 6/7・CMP 2/2。残る1回は「no effect」が事実どおり)。画面が変わったので `back-stayed-on-screen` も黙る。左端のスワイプがどの座標・どの手段で撃たれたかは記録に無い = 材料不足で据え置き(次の一手: back の撃ち方と始点を記録に残す測る口)
  - 5周目 imax(M1Max・inapp-boost)で同じ形を E2EX の CMP 2/2・RN 1/1 で再現。CMP はダイアログの画面から戻った後に下へ送ったホームで back が戻ってきた行をもう一度押して「ダイアログ」へ進む。E2E のホームでは 0/6(どれも「no effect」の注記どおり)
- 再発(探索 2026-11-29(`_work/explore-20261129/findings-r<周>-<担当>.md`・版 5913887e4)): ①r1-ilocal F2: E2E-iOS のスクロール画面(`#row_20` を押した後)で `back()` が ✅ + 「the tree is identical … back appears to have had no effect」・次の `tap("#nav_dialog")` が赤(手元 Sim -06・1/1)②r2-iultra F2: E2E-iOS(SwiftUI)のスクロール画面・セレクタ画面、E2E-RN(iOS)のスクロール画面、E2E-Flutter(iOS)のセレクタ画面で同じ形(M1Ultra・各 1/1。RN の注記は「swiped from the left edge … if it did not go back …」)③r1-imax の本筋の記録: E2E-iOS のライフサイクル画面で「no effect」の注記付きの ✅
  - 注記の付かない形(r2-ilocal F1・r3-ilocal M2): E2EX-CMP(iOS・inapp-boost)の日付ダイアログで `back()` がダイアログを閉じず、注記なしの ✅(手元 Sim -06・8/8。直後の `exist` が「modal view or popup layer … is open」で赤)。原因(観測・MCP で back の前後の木を採った): 左端の払いがカレンダーのページャへ届いて木が変わる(前後の月の端の日の断片 8 要素が出る・前月/翌月のボタンの disabled が外れる)ので、`BackEffect.hadNoEffect`(`BackEffect.swift:46-`・指紋の完全一致)は「効いた」と数え、`stayedOnSameScreen` は識別子が3個未満の画面では黙る(minimumIdentifiers=3。この画面は `btn_date_cancel` / `btn_date_ok` の2つ)。SwiftUI の日付・CMP の入力つきダイアログは木が揺れないか識別子が足りるので注記が付く。直しの案(推測): ダイアログが前後とも開いたままのとき、同じ画面の判定を識別子の数でなく「前の木の操作可能な要素が後の木に全部残る」で補う
- 追記(探索 2026-12-04): 再発(探索 2026-12-04): r1-ilocal(E2E-CMP の iOS・inapp-boost のテキスト入力画面で `back()` が戻らず ✅ + 「the tree is identical … back appears to have had no effect」・次の `exist("#nav_input")` が赤・-02 1/1)・r1-iultra(E2E-RN の iOS・M1Ultra -02・テキスト入力画面の自前の `#btn_back` で注記 back-ineffective 付きの ✅・戻らず後続の `exist("#txt_home_marker")` が 5 秒で赤・4/4)。
- 追記(2026-12-08・探索 r2 im4 F1・r2 imax・r3 imax F3): 「別の形(2026-11-27)」(ホームの back() が真ん中の行を押して進み注記なしの ✅)が 13/13 で再発し、メニューを開いたままの back() がメニューを閉じるだけの注記なしの ✅(8/8)も見つかった。誤った成功なので別項目で直した(DR-292。この項目の本体 = 自前の「戻る」を押さない、の据え置きは変えない)
- 再発(2026-12-10・探索 r2 im4): E2E の SwiftUI・Flutter・RN(iOS・inapp-boost)の入力画面・ディープリンクで積んだライフサイクル画面の `back()` が戻らず `back-ineffective` の注記つきの ✅(3 SUT × 数回・M4Max)。OI-238 の形を含む
- 再発(2026-12-30・版 5a8d29205+未コミット・r1 im4・M4Max): `back()` が SwiftUI・RN で戻らず、注記つきの ✅(回数の記録なし)

### OI-182 Android で別のアプリを launchApp した後の否定の検証が緑(注記付き)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-06)
- 属性: 据え置き・方針で直さない
- 運用: ①要注意 — Android で別アプリを `launchApp` した後の否定(`notExist`・`countIs 0`)は緑のまま、注記 `absence-checked-on-another-app` が付く。対象アプリを確かめるなら否定を書く前に戻す
- 優先度: 低 — 注記で知らせる・直さないと決めた

出典: `_work/explore-20261106h/findings-*.md`(24周目・11/6)。①Android で `launchApp("com.android.settings")` のように別のアプリを起こした後の `notExist`・`countIs 0` が緑(amax F3・4/4)。原因(report-mand): `launchApp(<別>)` は `appMayHaveLeft` を落とす(`FTRuntime` の `noteAppMayHaveLeft(false)`)ので門が照会せず、照会しても候補は起こしたアプリ(`lastLaunchedAppBundleID`)と対象のアプリ(`StepExecutor+AppLeftRefusal.swift` の `backgroundedAppRefusal`)で前面の起こしたアプリが通る = 起こしたアプリを対象と読む設計の帰結
- 据え置きの理由(ユーザー決定 11/6): 別のアプリを意図して検証するシナリオがあり、書き手の意図はツールに分からないので門は変えない。注記 `absence-checked-on-another-app`(`AbsenceStep.readAnotherApp`)で知らせる
- 関係(2026-12-10・探索 r3 amax F1): openURL が対象アプリの口が無く別のアプリへ届いた後の肯定の読み・操作が注記なしの緑になる形は、届いた先が別のアプリだと注記する直しを入れた(DR-303)

### OI-172 in-app の当たり判定が「中心に撃つと別の物に当たる」と名指ししても、合成タッチで撃って ✅ を返す
- 状態: 再現済み
- 確認: 6fd0771f(2026-11-05)
- 属性: 据え置き・方針で直さない
- 運用: 要注意 — 撃って ✅ を返すが、後続の検証で赤になり、失敗文が覆い(NavigationBarContentView)を名指して直し方を案内する。押した後に結果を確かめる
- 優先度: 低 — 後続の赤が覆いを名指して直し方を言う・直さないと決めた

E2EY-RN の iOS(inapp-boost)の A1 入れ子スクロールで、`scrollDown()` の後に一覧の外へ出た先頭のカード `#card_3_00` を id で `tap` すると、注記が「a real touch at the centre of its frame lands on another view (NavigationBarContentView at (86, 110)) / activate did not fire -> synthetic touch」と言いながら撃って ✅、`#txt_nested_result` は `nested=none` のまま(手元8台で 8/8。後続の検証が NavigationBarContentView を名指して赤)。
- 試して取り消した直し(11/5・iOS v270): 撃つ前に合成タッチの受け手が要素と同じ窓の無関係な view なら断る = 上の形は 8/8 で断ったが、E2EY-RN の PIN/OTP(`#otp_box_3`。透明な入力欄が枠の上に重なり、そこに当たるのが正しい)で誤った赤。不透明なナビゲーションバーと透明な入力欄を見分ける材料が無い
- 範囲(コードで確認): 本物のタッチが木の別の要素に届くと言い切れる形は、撃つ前に断る(`TapTargetGeometry.touchLandsOnUnrelatedElement`・DR-249)。この項目に残るのは、受け手が木の要素だと言えない形
- 据え置きの理由: 重なりは判定を足さず書き手を促す側で扱う決定(11/5)の範囲。記録は MN-108.4
- 再発(探索 2026-11-29(`_work/explore-20261129/findings-r<周>-<担当>.md`・版 5913887e4)・r2-imax F2): E2EX-RN の iOS(inapp-boost・M1Max -02)でメニューを開いたまま `tap("#field_fruit")` が ✅・注記「in-app operated the element directly, but a real touch at the centre of its frame lands on another view (RCTViewComponentView at (201, 237)) / activate did not fire -> synthetic touch …」の後、`menu=dismissed` で欄は開かない(人の操作と同じ結果)。同じ操作が SwiftUI・CMP・Flutter では「modal / popup」で赤 = 同じ画面の形で覆いの判定の答えが SUT で割れる(各1回)
- 再発(2026-11-30・手元 -06・E2EY-RN の iOS(inapp-boost)の A10 隠れるバー・1/1): 最初の画面で中心が下のバー `#bar_bottom_hiding`(押せない `other`)の中の `#row_h_11` を送らずに `tap` すると、注記「the target's centre is covered by #bar_bottom_hiding … a real touch at the centre of its frame lands on another view (RCTViewComponentView at (201, 822))」付きの ✅ で `hide=none` のまま。E2EY-iOS(SwiftUI)の同じ手順は押せて緑
- 追記(探索 2026-12-04): (関連・探索 2026-12-04): r1-iultra の E2E-Flutter の iOS(-01・`setTextSize(.accessibility)`・横向き)で `tap("#field_single", scroll: .up)` が送らずに撃ち、注記「the target's centre is covered by #tab_controls, so this may have hit #tab_controls instead」付きの ✅。実際にはタブ「コントロール」へ移り(失敗時の木の `txt_screen_title`=コントロール)、次の `type("#field_single")` が not found で赤(1/1)。`scroll:` を付けていても、タブバーの下に潜った欄を送って出さずに押す点は OI-181 の逆の形。
- 再発(2026-12-07・探索 iultra): E2EX-RN の iOS でメニューを開いたまま `tap("#field_fruit")`・`tap("#txt_fruit_result", scroll: .down)`(縦・横向き)が注記「real touch … lands on another view (RCTViewComponentView)」付きの ✅ で、実際はメニューが閉じる(`menu=dismissed`)。3/3。
- 再発(2026-12-10・探索 r2 imax F1): SwiftUI の `.swipeActions` の横向きの形 — 払ってボタンを出したままの行の本体への `tap` が「in-app operated the element directly, but a real touch … lands on another view (_UICollectionViewListSwipeActionsView …)」の注記つきの ✅ で `action=rowN:open`(人は `action=none`)。M1Max・2/2。縦の形(注記なし)も含めて DR-306 で XCUITest の本物のタッチへ回すように直した(縦は一覧にスワイプのボタンが見えていることで見分ける)
- 再発(2026-12-28・r1 iultra): E2EX-RN・横向き・inapp-boost で、メニューを開いたままの `tap("#field_fruit", scroll: .down)` が「別の view に当たる」の注記つき ✅ で、実際はメニューが閉じる(1/1・run 20261228-080233Z-e8add596)

### OI-140 存在しない `--scenario` 名でも、先に全台のブリッジの供給が走ってから「scenario not found」になる
- 状態: 再現済み
- 確認: dea279d5(2026-11-02)
- 属性: 据え置き・方針で直さない
- 運用: 回避可 — 時間を損するだけ。名前を確かめてから回す
- 優先度: 低 — 時間の損だけ・直さないと決めた

11/2 の探索(1/1)。打ち間違えた名前で -04〜-08 のブリッジの起こし直しと再インストールが走り、他の作業の端末を巻き込んだ。ビルドが要らない回は供給の前に断る(`ScenarioPreflight.rejectUnknownScenarios`)。残るのはビルドが要る回(シナリオ一覧はビルドと並行に解決する作り)
- 据え置きの理由: 前回の一覧で照合すると新しく足したシナリオを誤って弾く。ソースの文字列での照合も誤って弾く恐れがある

### OI-526 横向きの Android の Flutter の複数行の欄で、`pressEnter()` はキーイベントへ回って通るのに、直後のセレクタなしの `type("e")` が「no-input-focus」で赤になる(欄の入力接続は生きたまま)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・方針で直さない・木に材料なし
- 運用: 回避可 — セレクタを付けて `type("#field_multiline", …)` する・`hideKeyboard()` してから打つ
- 優先度: 低 — 誤った赤だが回避可(`pressEnter` と `type` の判断が割れる)
- 費用: 重 — 見込み: 推測の筋書き・選択肢①②をユーザーが決める項目。v161 まで直した後の残りでブリッジ版上げが絡む

出典: 探索 2026-12-04 の r1-amax F1
- 観測: M1Max の Pixel 10 Pro(Android 17)-03(emulator-5558)・E2EX-Flutter「入力の種類」・横向き・DSL 2/2。`rotateTo(.landscape)` → `type("#field_multiline", "d", replace: true)`(注記「closed the keyboard — the field was not on the screen while it was up」)→ `pressEnter()`(注記「Enter was sent as a key event: the focused field is not in the accessibility tree …」= v159 の新経路)→ `type("e")` が `500 no-input-focus: nothing has input focus (2000ms waited; … ACTION_SET_TEXT accepted 0 times, the IME window is in front) … Close the keyboard (hideKeyboard), then type by selector`。対照: 同じ流れで `pressEnter(); hideKeyboard()` の後の `#txt_multiline_echo` は `lines=2`(キーイベントの Enter は欄に届き、欄は焦点と接続を持ったまま)
- 材料: 推測(セレクタなしの type は木の焦点の欄に ACTION_SET_TEXT を撃つ経路で、v159 で pressEnter にだけ入った「入力接続が生きていればキーイベントへ」(`InputInjector.liveConnectionOwnedBy`)が type には無い、という筋書き)
- 未観測: type 側のコード(読んでいない)
- 次の一手: type 側のコード(セレクタなしの経路)を読み、pressEnter と同じ「前面のアプリの入力接続が生きている」判断を使えるかを確かめる(使うなら pressEnter と同じ「キーイベントが欄に届くか」の材料の問題を踏む。pressEnter は v161 で Enter が改行になる欄を断るようにした)
- 関係: 9f01c69ec の取りこぼし。pressEnter の v161 の直しと同じ入口
- 直しの経過(2026-12-04): v161 で、木に欄が無い焦点の欄が Enter で改行になる欄(EditorInfo の複数行・アクション無し)なら、pressEnter もキーイベントへ回さず 409 `multi-line-not-in-tree` で止めるようにした(View の欄で改行が入らず焦点が移った形)。この形の pressEnter も赤になり、pressEnter と type の判断は揃った。残るのは「人はそのままキーボードで打てる(Flutter はキーイベントの Enter で改行が入った)のに両方が赤」の点
- 材料(コードで観測・2026-12-04): セレクタなしの type(`AndroidRunner/.../InputInjector.java` の `setTextAppending`)は木の焦点の欄(`focusedEditable`)に ACTION_SET_TEXT を撃つ経路だけで、木に焦点の欄が無ければ期限まで待って `no-input-focus` で断る。pressEnter が持つ「前面のアプリの入力接続が生きていればキーイベントへ回す」(`liveConnectionOwnedBy`)の口は無い = 筋書きどおり
- 判断が要る点: 木に欄が無いまま文字を送る手段はキーイベント(`input text`)だけで、届いた文字を木から読み返せない(読み返しで確かめる type の規律が効かない)。選択肢: ①今のまま断る(文言で「hideKeyboard の後にセレクタで type」を案内済み)②接続が生きていればキーイベントで送り、読み返せない事実を注記して緑にする ③送った後にキーボードを閉じて欄が木に戻ったら読み返す(閉じると欄の状態が変わりうる)
- 決定(2026-12-04・DR-264): 今のまま断る(キーイベントで送った文字は木から読み返せない)。失敗文は「hideKeyboard の後にセレクタで type」と回避を言う
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — 扱いは DR-264 で決まっている(木に焦点の欄が無い type はキーイベントで送らない)
- 追記(2026-12-08・探索 r2 phys F2): 同型 — セレクタなしの `clearInput()` も同じ形で断る。Pixel 3a(実機・Android 12)・E2E-CMP・横向き(キーボード (0,344 2220x736)・欄は木から外れる)で `type '#field_single' 'cN'` → `clearInput` → 「the Android bridge refused to clear the focused field (HTTP 409)」(DSL 1/1 + ft_batch 3/3)・欄は消えない(`single=c1` → `c1c2` → `c1c2c3`)。MCP の本文は「no-input-focus: nothing has input focus … the IME window is in front」。同じ状態の `pressEnter` はキーイベントで届く(ime=1→2→3)。Pixel 4a の CMP の横向き(全画面キーボード)も 3/3 で同じ 409。対照: 4a の縦の CMP 2/2・4a の横の View 3/3 は消える
  - 材料: 推測(セレクタなしの消去は木の焦点の欄 `focusedEditable` を要し、押し潰されて木から外れると no-input-focus で断ると読める。消去側のコードは読んでいない)。DR-264(木に焦点の欄が無い type はキーイベントで送らない)と同じ扱いなら断るのは決まりどおりで、残るのは失敗文に対処の行が無い点(`inputFocusMissMessage`)
- 再発(2026-12-28・r1 alocal・r1 pand): 手元の Pixel 10 Pro(Android 17)の E2EX-Flutter の横向きで、欄を指定しない `type` / `clearInput` が `no-input-focus`(複数行・ダイアログ・下の欄で各1回)。実機 Pixel 3a の E2EX-Flutter `#field_multiline`・`#field_prompt` も横向きで各 1/1。**縦向き**でも、Android の複数行の欄がキーボードで縮んだ窓の外へ出る画面で `tap("#field_multiline")` → `type("m1")` / `clearInput` が 409(4a・3a で 4/4)
- 再発(2026-12-30・版 5a8d29205+未コミット・aultra・M1Ultra の Pixel 10 Pro(Android 17)): 横向きの E2EX-Flutter で、欄を指定しない `type("bb")` が `no-input-focus`(r2・MCP 2/2。縦向きは緑 1/1)・入力つきダイアログでも 1/1(r3)。横向きの E2E-CMP の WebView の打ち足しも同じ文で赤(r3・MCP 1/1)

### OI-1027 型を書かない相対セレクタが、押せるとだけ申告された行(RN の iOS の `other`・Android の OS の日付ピッカーの `clickable`)を飛ばし、先にある別の部品を選ぶ
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・方針で直さない
- 運用: 要注意 — 注記なしの ✅。`:below(.clickable)` のように型か文字を書けば正しく選ぶ
- 優先度: 中 — 誤った ✅ だが、押した後の結果を検証すれば赤になる
- 費用: 重 — 既定の候補を広げると、書いてあるシナリオの指す先が変わる

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r3 imax F3・r3 amax F7
- 観測(Android): M1Max の Pixel 10 Pro(Android 17)・E2EX-RN の日付ピッカーで `tap("15:below")` が真下の 22 日を飛ばして「キャンセル」を押す(3/3・run 20261228-111804Z-97eab68d)。型を書いた `15:below(.clickable)` は 22 を選ぶ(MCP 3/3)
- 観測(iOS・M1Max の iPhone 18 Pro・inapp-boost): E2EX-RN「展開するリスト」の行(`other`)は3つの指定で見出しを押す(run 20261228-185730-8d3275fa)、「メニュー」は3つの指定 × 2周とも裏を押してメニューを閉じる(run 20261228-191753-037ecc4d)。UIKit の一覧の行(`clickable`・E2EY-iOS「反転チャット」)も飛ばす(2周とも・run 20261228-192056-47d79074)
- 見送った案: 既定の候補(`.widget`)に `other` / `clickable` を足す。実アプリの固定データで 86 件の選び先が変わり、地図の店名のような囲みを隣と読む形が混じる
- 直した範囲: 相対セレクタのページに、型か文字を書く案内を足した
- 見直す条件: 利用者のシナリオで同じ選び違いが出たとき・一覧の行だと言える申告が木に載ったとき

### OI-1028 短い見出しを基準にした `棚 2:below` が、真下のカードを飛ばして離れた次の見出しを選ぶ
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・方針で直さない
- 運用: 要注意 — 注記なしの ✅。型か文字(`棚 2:below(カード*)`)を書けば正しく選ぶ
- 優先度: 中 — 誤った ✅ だが、押した後の結果を検証すれば赤になる
- 費用: 重 — 並べ方を変えると、書いてあるシナリオの指す先が変わる

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r3 imax F4
- 観測(2026-12-28・M1Max の iPhone 18 Pro・inapp-boost・各 1/1): 「入れ子スクロール」の `tap("棚 2:below")` が、真下の「カード 2-00」でなく「棚 3」を押して ✅・`nested=none`(SwiftUI run 20261228-185920-02037246・Compose run 20261228-190104-ddab6d94・Flutter run 20261228-190517-dc35bb99)。見出しが画面の幅いっぱいの RN は正しく選ぶ。E2EX-Flutter「貼り付く見出し」の `セクション A:below` も、間の10行を飛ばして「セクション B」を選ぶ(run 20261228-192416-6698a100)
- 原因の観測: 中心が基準の幅の中に入る候補を先に並べる決まり(DR-391)のとおり。短い見出しでは、横に広いカードの中心が幅の外になる
- 見送った案: 基準の幅より広い候補を近い順に先に並べる(2026-12-28 に試作して取り下げ)。固定データで 269 組の選び先が変わり(多くは見た目に近い側)、「書いてあるシナリオの指す先を変えない」に反する
- 見直す条件: 利用者のシナリオで同じ選び違いが出たとき・DR-391 の並べ方を見直すとき
- 再発(2026-12-30・版 5a8d29205+未コミット・r2 aultra・M1Ultra の Pixel 10 Pro(Android 17)): E2EX-Flutter の貼り付く見出しで、`セクション B:below` が真下の「行 B1」を飛ばして「セクション C」を選ぶ(DSL 1・MCP 3。`セクション A:below` も「セクション B」)

### OI-1010 Compose の iOS(xcuitest モード)で、`hideKeyboard()` が Enter で閉じた後の、欄を指定しない `type(…, replace: false)` が文字を入れられず赤になる
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・方針で直さない
- 運用: 回避可 — 続きの文字は `hideKeyboard()` の前に入力する
- 優先度: 低 — 赤になる側。inapp-boost モードと Flutter・SwiftUI では起きない
- 費用: 軽 — 直前に入力した欄を1回押してから打つ形。直さない理由は費用でなく、人もキーボードを閉じた後は欄を押し直すので赤が妥当なこと

出典: 2026-12-28 の「桁ごとの入力欄」(A18)のシナリオ作り
- 観測: 手元の Simulator(iPhone 18 Pro・iOS 27.3)で `tap("#field_digit_4")` → `type("1")` → `hideKeyboard()`(「closed the keyboard: … so sent Enter」の注記)→ `type("2", replace: false)` が
  `the field did not change after re-sending the missing text (2 round(s) of keystrokes left 1 character(s) against the expected 2)` の 422 で赤(2/2。88f647f4e でも同じ)。MCP は Enter を送らず、キーボードが閉じないままなので起きない
- 検証の所要(2026-12-28): 直し前の版との比べ・15分
- 原因の観測(2026-12-28): Enter の後はキーボードが木から消え、入力の受け口も閉じている。同じ欄を1回押すとキーボードが戻り、続きの文字も入る(1/1)
- 見直す条件: 欄を押し直しても入らない形が出たとき

### 据え置きの理由: OS や機械の側
### OI-406 `fleetest` という名前のプロセスだけ OCR が何も読めなくなり、doctor が ❌ と再起動を案内する(同じバイナリを別の名前にすると読める・シナリオの実行は読める)
- 状態: 再現済み
- 確認: d89c7a80d(2026-11-29。M2Ultra で 02:57〜03:12 に止まり、長生きのプロセスを止めて戻った)
- 属性: 据え置き・OS や機械の側・低頻度・環境側
- 運用: 合否に響かない — 止まるのは `fleetest` という名前のプロセスの OCR で、シナリオのバイナリ(`fleetest-scenarios-*`)は読める。ただし doctor が ❌ と「再起動で戻った」を出すので、利用者は要らない再起動をしうる
- 優先度: 中 — 合否は変えないが、doctor の答えがシナリオの実行の OCR を代表していない
- 費用: 重 — 見込み: OS 側の挙動で、①②③の測定がまだ要る。長生きプロセスを止めると戻る程度まで
- 観測(2026-11-29): サンドボックスの件(56d28ee45・0d3198684)の確かめの最中、`swift build --product fleetest` で作り直した直後から、外で撃った `fleetest doctor` の OCR が 4/4 で ❌。同じ時刻に ①別に作った小さなプログラムは同じテスト画像を読めた ②同じバイナリを `ftcopyA` の名前でコピーすると外で ✅ ③`ftcopyB` をサンドボックスの中で撃ち(⚠️)、続けて外で撃つと ✅ = サンドボックスの実行は原因ではない ④シナリオのバイナリ `fleetest-scenarios-E2E-iOS compile-ocr` は en-US・ja-JP とも読めた(44 秒のコンパイルの後)。直前の同じ手順(1回前の作り直しの後)では外の doctor は ✅ だった
- 原因の候補を1つ外した: `~/Library/Caches/fleetest/com.apple.e5rt.e5bundlecache` を退避して撃つと、作り直されたキャッシュでも ❌(1分7秒)= そのキャッシュではない(退避した元に戻した)。プロセス名ごとの状態が他の場所(システムのデーモン側等)にあると推測するが、見ていない
- 戻った(2026-11-29 03:12): `monitor pause` の後、利用者がモニターの「全て終了」で残りを止め、`fleetest` という名前のプロセスが1つも無い状態にすると、再起動なしで doctor の OCR が 2/2 で ✅。`monitor resume` でモニター(`api monitor`・`api host-metrics`・リモートへの `remote exec`)が起き直した後も ✅(03:14)。止めたのは長生きの `fleetest` のプロセス全部とブリッジ全部が同時なので、どれが止まった状態を抱えていたかは分けられていない。止まる直前に起きたこと: 長生きのプロセスが動いたまま、その実行ファイル(`.build/out/Products/Debug/fleetest`)を `swift build` で2回作り直した(1回目の後は ✅・2回目の後から ❌)= 作り直しとの関係は推測
- 次の一手: ①次に止まったとき、長生きのプロセスを1種類ずつ止めて(FM の常駐 → `api host-metrics` → `api monitor`)戻る種類を分ける ②止まる起点を測る(長生きのプロセスを動かしたまま実行ファイルを作り直すと止まるかを繰り返す)③doctor の OCR の確かめを、シナリオの実行と同じ名前の子で行う形にするかは、①②の後に決める(判定の置き場を変える決定になる)
- 検証の所要(2026-11-29): 名前違いのコピー・キャッシュの退避・シナリオのバイナリでの確かめで約 10 分。長生きのプロセスを止めて戻るかの確かめで約 5 分
- 測定(2026-11-30 未明・M2Ultra の再起動の後): 次の一手②を試した。長生きのプロセス(`api monitor`・`api host-metrics`・`api retention`・`api fm-serve`)が動いたまま、ソースの時刻を変えて `swift build --product fleetest` で実行ファイルを3回作り直し、そのたびに `fleetest doctor` の OCR を読むと 3/3 で ✅ = 「動いたままの作り直し」だけでは起きない。起点は分からないまま。属性を「低頻度」へ(次に止まったら①の順に長生きのプロセスを1種類ずつ止めて分ける)。検証の所要: 約 3 分
- 判断(2026-12-23・要測定の処理): 据え置き。11/29 の1回だけ・起点からの再現 3 回で出ず・合否に響かない

### OI-198 Vision の異常で `existImage` が距離 0.000 の別の行を返す(機械の状態で出る)
- 状態: 再現済み
- 確認: 69b540faf(2026-12-09)
- 属性: 据え置き・OS や機械の側・低頻度・環境側
- 運用: 再実行で吸収 — 主に長く動かしたマシンで出る(再起動の後は 0/96。11/10 に再起動から 6.9 時間・12/9 に 5.9 時間でも1件)。誤った行を返すと後続の `idIs` が赤にする
- 優先度: 中 — 見つけた要素を取り違える(後続の検証が赤にする)
- 費用: 重 — 見込み: 長時間動かした機械の状態で出る環境側。採り口は11/11に入れて待ち

E2E-Flutter の Android の「画像で要素を探す」S0040 の `existImage("[Diagnostics Nav]", threshold: 0.03, scroll: .down).idIs("nav_diagnostics")` が、距離 0.000 で木の先頭の行 `nav_selector` を返して `idIs` が赤(043600661 の回帰・手元の8台で回し直して 2/24・4/24)。同じ時期に `existImage("[Checkbox]")` が距離 0.369 で見つからない赤も出た(一色の絵の赤は台帳から外した = DR-239)。
- 11/7(対照): 11/6 の版 d2dd8d1e4(ブリッジ v126。古い版は新しいブリッジを自動で引き下げないので `adb uninstall com.example.ftbridge` してから)と HEAD を手元の8台で交互に3周ずつ = `nav_selector` は 3/24 と 9/24(p≈0.1 = 差と言えない)。画像の照合のコードは両版で同一 = 11/7 の変更への帰属は否定
- 11/8: 照合の記述に同じ距離の候補の数と次点の距離を足した(cd6a3f792 = `found (distance …, N candidates at that distance, next …)`)。マシンの再起動の後は手元の8台で4周 96 本すべて緑で、S0040 は 24 本とも特徴量では閾値に届かず分類器で採った(`distance 0.066 > threshold 0.030`)= 健全なら正しい行でも 0.066 で、別の行が 0.000 になるのは候補の特徴量が壊れたときだけ。今の門(白紙との距離・見本の取り直し)は候補の計算の前にしか掛からない。次に赤が出たら記述の同じ距離の候補の数で、全候補が並ぶ縮退か(候補の側にも門を掛ける)を確かめてから直す。長く動かした機械の FM・Vision の停止とも重なりうる
- 11/10: 配信を張ったままの全体の回帰(9d8f94471・`_work/regress-20261110b`)で再発。手元は再起動から 6.9 時間 = 「長く動かした機械」だけではない。記述は `found (distance 0.000, next 0.066) / 11 compared` = 同じ距離の候補は1つだけ(全候補が並ぶ縮退ではない)・次点 0.066 は健全なときの正しい行の距離 = 正しい行の計算は健全で、**別の1行だけが 0.000 になった**。直後に手元の6台で3周(72 本)回すと全部緑(正しい行を分類器が 0.066 で採る)。候補の側の門は、何が 0.000 を作るか(その行の切り出しの絵)を観測するまで掛けない
- 11/11(材料の採り口): 通った単数の `findImage` / `existImage` の照合の絵を次の1ステップへ持ち越し、そのステップ(`idIs` 等)が自分の絵を持たずに落ちたらレポートに添える(印 `preceding-image-match`)。照合の記述に採った候補の切り出しの枠(`cropped at x,y wxh`)も出す。**次に赤が出たら、添えた絵のその枠を切り出して 0.000 を作った絵を見る**(白紙・一色・正しい行と同じ絵か)。同じ時刻のその機械の Vision の死活の履歴(`vision-history.ndjson`)も見る
- 評価 13回目(12/01): 長く動かしたこの Mac(FM も死んでいた)で、va_rn_and の `existImage("[Nav Light]")` が距離 0.233 で赤・判定に使った絵(`…judged_by_findImage.png`)が同じ run の別シナリオの画面(木は Home)。ステップは 9.16 秒(単独では 1〜2 秒)。再起動の後に同じ台で 3/3 緑 = 機械の状態の型
- 12/9(0.32.0 の前の回帰・69b540faf・手元は起動から 5.9 時間): 同じ S0040 が Pixel 10 Pro(Android 17)-06 で再発。記述は `found (distance 0.000, next 0.066, cropped at 48,447 1184x144) / 11 compared`(11/10 と同じ形)。添えた絵(`preceding_image_match`)のその枠は**正常に写った「セレクタ」の行**(白紙・一色ではない。見本「診断」とは文字だけが違う同じ形の行)= 壊れた絵ではなく、健全な別の行の特徴量が 0.000 になった。この Mac の `vision-history.ndjson` は 12/01 の後に記録が無い(OCR・特徴量のどちらも停止を記録していない = 死活の確かめが捉えない形)。直後に同じクラスを手元で回し直して 4/4 緑(S0040 は正しい行)
- 判断(2026-12-23・要測定の処理): 据え置き。この誤りは 12/09 が最後(12/10 以降 0 件)。距離 0.000 は比べる材料の側が潰れている形で、検知と案内は 12/19 に入った

### OI-929 iOS 27.3 の共有シート・写真の選択の中の項目への `tap` が、シートの外を押してシートを閉じるだけなのに ✅ になる(標準アプリ・xcuitest モードと MCP)
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・OS や機械の側
- 運用: 描かれている位置を `tap(x:y:)` で押す。押した結果は必ず検証する
- 優先度: 中 — 誤った緑(注記は別の覆いを名指す)。共有シートだけ
- 費用: 中 — 不確か

出典: 探索的テスト(2026-12-23・版 3437e6700)の iultra r3 F1
- 観測: Safari で `tap("コピー")`・`tap("リマインダー")`・`tap("表示を増やす")` が DSL 各 1/1・MCP でも再現
- 原因の観測: 共有シート(別プロセスの画面)の要素だけが、シートの左上を (0,0) とする座標で木に載る。画面では下半分に描かれているので、木の座標を押すと外側に当たる。写真の選択(PHPicker)も同じで、`tap("#Cancel")` が別の場所を押して ✅ になる。描かれている位置を座標で押せば効く
- 直し方: 別プロセスの画面の枠と、画面での位置の差を返す口が XCUITest にあるかを先に調べる。無ければ「根が (0,0) から始まる別プロセスのシート」を注記で言えるかを、固定コーパスの反例で確かめる

### OI-235 OCR の近道が準備できていない回に FM が空の転写を返すと、確かめの OCR も「文字なし」を返し、描かれている文字が赤になる(E2EY-Android・11/15 の回帰で 1 回・11/22 の評価で 7 回)
- 状態: 再現済み
- 確認: 6e1dce9ec(2026-11-15)
- 属性: 据え置き・OS や機械の側・環境側
- 運用: 再実行で吸収 — 赤になる(誤った緑ではない)
- 優先度: 中 — 読める文字が赤になり、普通の書き方では避けられない

出典: `_work/vis-pipeline/regress.log`(11/15 の全マシンの回帰)。E2EY-Android「反転チャットを扱えること」S0040 の `textIs("#msg_60" == "着信 60")` が「FM transcribed nothing, but the element's area is not blank (luminance stdDev 20.9); OCR found no text there」で赤。手元の Pixel 10 Pro(Android 17)-04。注記は `fm-empty-transcript-on-ink`・`ocr-shortcut-not-ready`、`ocrMs` 679。切り抜き(`~/Library/Logs/fleetest/occlusion/occlusion-2026-11-15T05-34-42.701Z.png`)には「着信 60」がはっきり写り、失敗の時点の木にも `msg_60` がある
- 通った経路(コードで確認): V16 の近道は準備ができておらず撃たず → FM が空の転写 → V21 の確かめの OCR(`RegionText.resolveWithinBudget`)が行を返さず → `awaitReadableVision()` が読み直しを許さず → FM の訊き直しも可視と言わず → 赤。V21 の処理は可視性検証の組み替え(ec4eeae58)の前後で同じ
- 頻度: 結果 JSON の集計で、`fm-empty-transcript-on-ink` の付いた赤は 10/18〜11/15 に 123 件(10/18〜10/23 に多く、11 月は 1〜5 件/日)。`ocr-shortcut-not-ready` を伴う回は 11/9・11/10 の E2E-RN・E2EX-RN・E2EX-Flutter にもある。起き方の型は MN-92.1・MN-84.4
- 測る口(11/15): 確かめの読みが空だった回の失敗文に、読み直したか・読み直さなかった理由を足した(`RegionText.ReadableVisionWait` を `StepExecutor.visionWaitFact` が写す。`(read again once Vision was ready)` = 読める Vision でも空 / `(not read again: … an earlier wait in this run had already timed out)` = このプロセスの前の待ちで尽きていた / `(not read again: Vision was still not ready after waiting 10.0 seconds)` = この回に待ち切った / `(not read again: Vision's readiness could not be checked)`)。デバイスでは未通過(この赤が起きていない)
- 再現の試み(11/15): M1Ultra の 6 台へ「反転チャットを扱えること」を 4 周 broadcast(96 回)で全部緑 = 再現せず(`_work/oi235`)
- **原因(11/15 の回帰で観測)**: 測る口が出した理由は `(not read again: Vision was not ready, and an earlier wait in this run had already timed out)`(手元の E2E-CMP の Android「WebViewの中身を操作できること」S0010・Pixel 10 Pro -03・`_work/regress-20261115d`)。そのステップの OCR の所要は 10,661ms = Vision が読めるまでの待ち(上限 10 秒)をこのステップの中で使い切り、判定の取り直しで 2 回目に通ったときは尽きていた。切り抜きには `wv_result=-` がはっきり写っている = **はっきり描かれた文字を、同じプロセスの Vision(10 秒探っても空)と FM(空の転写)が同時に読めなかった**。手元の負荷が高く、エミュレータの白紙・固まりが多発していた時間帯(同じ回帰で手元の Android 16 台ぶんが外れた)
- 判断(据え置き): 読み手が 2 つとも読めないとツールには文字が見えていると確かめられない(赤が正しい)。待ちの上限(10 秒)を延ばすと、Vision が長く読めない機械で失敗のたびに 10 秒以上を払う
- 見直す条件: 負荷の低い機械・時間帯でも同じ理由の赤が出たら
- 評価 7回目(11/22・`_work/scen-eval-20261122/`): **同じ形が 7 回**(lk2_e2e_cmp の --broadcast 手元 Sim 6/12・r5_e2ey_cmp_emu 1)。切り抜きは「E2E ホーム」等が鮮明・注記 `fm-empty-transcript-on-ink` と `ocr-shortcut-not-ready`・`ocrMs` 11,147(Vision の準備待ちを使い切った)・FM は4回呼んで失敗0 = 空の転写を返した。同じ run の M1Ultra は 4/4 緑。11 の作成セッションが並行する負荷の下 → 要測定へ戻す。次の一手: 残った切り抜き(`~/Library/Logs/fleetest/occlusion/`)を FM の常駐プロセスへ負荷なしで渡し直して空の転写が再現するかを測る(再現しなければ負荷の下の FM の取りこぼし)
- **測定(11/22 08:2x・`Scripts/occlusion-repro.swift` で本番と同じ指示・負荷なし)**: lk2_e2e_cmp の切り抜き6枚は 18/18 で「E2E ホーム」と転写した = 本番の空の転写は負荷の下の FM の取りこぼし。r5_e2ey_cmp_emu の「再生中: トラック 1」の1枚は負荷なしでも 3/3 空 = この絵は FM が決定的に読まない。本番の失敗文はどれも `OCR found no text there (not read again: Vision was not ready, and an earlier wait in this run had already timed out)` = 確かめの OCR は、同じ run で前に Vision の待ちが時間切れになったので待たずに諦めた(その後の FM の訊き直しも空)
- **訂正(11/22 11:0x・結果 JSON の段ごとの所要)**: lk2 の赤のステップ(S0020 の 17 本目 `exist "#txt_home_marker"`)は `ocrMs` 11,147 で、前のステップの `ocrMs` はどれも 0 = **Vision の待ち(10 秒)はこのステップの中で使い切り**、失敗文の「earlier wait」は同じステップの評価のやり直しで出ていた(11/15 の回帰の形と同じ)。前のステップからの持ち越しではないので、ステップごとに待ち直しても救えない。失敗文はこの2つを分けて言うよう直した(`StepExecutor.visionWaitFact` の `ranOutEarlierThisStep`。`(… this step had already waited 10.0 seconds for it)` / `(… a wait in an earlier step of this scenario had already timed out)`)
- 原因(観測): 負荷の下で、FM の空の転写と、10 秒探っても空を返す Vision が同じステップで重なった。ツールは設計どおり赤にしている(黙った緑ではない)
- 決定(11/22・DR-216): ①今のまま赤。待ちの上限は延ばさず、両方の読み手が読めない回を判定不能の緑にもしない。見直す条件は DR-216
- 評価 8回目(11/23): 本番で同じ形が 4 回(dc_rn_ios の手元 Sim -08・ip_va_cmp の手元 iPad Air 13 で 2 回・r2_e2ey_cmp_4a の手元 Emu)。切り抜きはどれも文字が鮮明。マシンの Vision は alive・ホストの負荷 25〜40(13 の作成セッションが並行)。DR-216 の見直す条件(負荷の低い機械・時間帯)には当たらない
- 関連の直し(2026-11-25 夜): OCR が等倍で0行のときだけ、文字の領域の検出で文字の矩形から切り直して1回読むようにした(`RegionText.readTextRegion`)。保存してある切り出し 553 枚で等倍0行の 368 枚のうち 5 枚(描かれた文字)がこれで読めた。この項目の「確かめの OCR も文字なし」の回のうち、文字が鮮明な切り出しに効く見込み(この項目の回の切り出しでは未確認)。見直す条件は変えない
- 回帰(12/03・`_work/explore-20261203/regress-final4.log`): 同じ形が手元の E2EX-Android で 2 回(グリッド S0010 の「セル 00」・Pixel 10 Pro -03 / 伸縮するヘッダ S0010 の「大きな見出し」・-01。4 秒差・別の Emulator)。切り抜きはどちらも文字が鮮明・理由は `not read again: Vision was not ready, and this step had already waited 10.0 seconds for it`。手元の負荷 14・同じ回帰の手元の E2EY-RN で Emulator の白紙による外れ 1 台。DR-216 の見直す条件には当たらない
- 回帰(12/10・ba7f7489a): 手元の E2EX-Android「伸縮するヘッダの下の行を扱えること」S0010 の `scrollToTop` 直後の `exist("#row_c_00")` で同じ系統が1回(Pixel 10 Pro -01・手元の負荷 21)。切り抜きは「行 C00」が鮮明・木でも行は容器の先頭に収まる。FM は転写・拡大の転写とも空(2回・失敗0)。**今回は確かめの OCR が動いていない**(`ocrMs` 0・注記は `fm-empty-transcript-on-ink` だけで `ocr-shortcut-not-ready` も「not read again」も無い)= 近道の読みが空で返った(nil でない)ので確かめにも FM の訊き直しにも入らなかったと読めるが、近道が何を読んだかは trace に残らず確かめられない(測る口なし)。同じシナリオを手元・リモートの Android 19 台へ broadcast して 19/19 緑。DR-216 の見直す条件には当たらない
- **原因の観測(12/26・手元 M2 Ultra・E2E-iOS の ios-xcuitest。run `20261225-172105Z-17409bf8`)**: スクロールの S0090・S0091 の最初の `exist "#row_01"` が同じ文言で赤(切り抜きは「行 01」が鮮明)。同じ時刻の統合ログで、**機械全体の GPU の処理が打ち切られていた** —— 02:19:14〜02:21:42 に `Execution of the command buffer was aborted … Internal Error (00000206)`(= 518)が、シナリオのプロセス・FM の常駐プロセス(`fm-serve`)・Emulator(qemu)・SimMetalHost / SimRenderServer に出た。02:19:16 からは qemu に `Insufficient Memory (00000008)` も出ている(`_work/oi235-gpu-20261226/ab.txt`)
  - 読めなかった2プロセスは、約 0.5 秒ごとの探りのたびにこのエラーが出ていた(148 件・147 件)。Vision はエラーを投げず空を返すので、ツールには「準備ができていない」としか見えない(`visionFailures` は 0)。FM も同じ時間帯に4回とも空の転写(失敗 0)= **2つの読み手が同時に読めないのは、同じ GPU の異常を受けるためと読める**
  - 同じ run の「横向きでも操作できること」S0020 も同じ状態に入り(140 件)、OCR が途中で読めるようになって緑。02:21:09 までに起きたプロセスはエラーが数件で、約 0.2 秒で読めた
  - 除外したもの: コンパイル(直前の run でも同じ run の別プロセスでもすぐ読めた)・CPU の負荷(50〜80% で、緑の回し直しとほぼ同じ)。同じコードの回し直し3回は全部緑で、1回目(02:25:20〜02:27:15)にこのエラーは 0 件
  - **分からないこと**: GPU のエラーの引き金(Android 8 台の run の直後に iOS の run が続いた時間帯。GPU の使いすぎは推測で、台数を変えた比較はしていない)・この項目の過去の回も同じ原因だったか(当時の統合ログを見ていない)
  - 次に起きたら: `/usr/bin/log show --start … --end … --predicate 'eventMessage BEGINSWITH "Execution of the command buffer was aborted"'` を失敗の時刻で見る(統合ログが消える前に)
  - 直しの候補(未着手): GPU の異常を検知して、失敗文を「文字が描かれていない」でなく「GPU の異常で読めなかった」にする。シナリオのプロセスから検知できるかは未確認。待ちの上限を延ばす案は採らない(エラーは約2分半続いた。DR-216 のまま)
- 再発(2026-12-28 の回帰・f4bc17078): 手元の E2EZ-CMP/android「画面遷移を同じ書き方で通せること」S0090 の `exist "残り3室*"` が 1 回(注記・待ち切った 10 秒とも同じ形。FM は4回とも空)。run の開始の直後で、OCR のモデルの準備を 36 秒待った回。切り抜きは負荷なしなら FM 5/5・OCR 6/6 で読め、M1Ultra の同じシナリオは緑。**GPU のエラーが重なっていた**: 統合ログの `(Metal) Execution of the command buffer was aborted … Internal Error` が、FM と Vision を動かす `fleetest` のプロセスで 11:36:21〜11:36:59 にほぼ 2 秒ごとに出ている(赤は 11:36:46)。11:20〜11:49 に `qemu-system-aarch64-headless` 約 1,250 件・シナリオのプロセス約 1,360 件(手元で E2E の回帰と E2EZ を続けて回した後)
- 再発(2026-12-28 深夜の回帰): 手元の E2EY-CMP/android「シートが畳まれていても背面を操作できること」S0010 の `textIs("#txt_mini_title")` が 1 回(Pixel 10 Pro(Android 17)-02)。FM は空の転写、OCR はモデルの準備の待ちを同じシナリオの前のステップで使い切っていて読み直さず。切り抜きの文字は鮮明。手元の Mac を再起動した約 1 時間後
- 再発(2026-12-30・版 5a8d29205+未コミット・手元 emulator-5556): E2EZ-CMP/android「部品カタログ(設定あり)」S0120 の `select("#txt_last").textIs("last=clean:4")` が 1 回(run 2026-12-29T19:59:12Z・Android の1つ目のプロファイルの冒頭)。FM の転写は空、OCR は準備の待ち 10.6 秒を使い切った。同じ切り抜きは、後で accurate の OCR なら読める(143ms・365ms)が、fast では空

### OI-255 iOS の文字の子を持たない行の OCR だけの判定で、字形の紛らわしい文字が並ぶ行("Il1o0O")を Vision が1文字少なく読み("11000")、描かれた行への `exist` が赤
- 状態: 再現済み
- 確認: コミット未記録(2026-11-17)
- 属性: 据え置き・OS や機械の側
- 運用: 回避可 — 字形の紛らわしい文字だけの並びを検証の値に使わない
- 優先度: 低 — 探索で作った文字列だけ

出典: 61周目 imax F1(M1Max の iPhone 18 Pro × 4・E2EY-iOS の反転チャットに送った行・4/4 赤)。902e88129・9989e8c47 の許容は同じ位置の文字の取り違え(同じ長さ)だけで、文字の欠けは許さない。欠けまで許すと別の行・別の値を緑にする側に倒れるので、直していない(材料: Vision の上位候補は1つしか返らない)

### OI-425 OCR の無い macOS 26 の機械で、CMP の文中のリンクへの `tap(linkText:)` が両モードで「cannot find the link text」で赤(SwiftUI の inapp-boost は直した)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 据え置き・OS や機械の側・環境側
- 運用: 回避不可 — macOS 26 の機械(M4Max)の inapp-boost だけ。macOS 27 の機械では OCR で引ける(2026-12-02 に M2Ultra の E2EY-CMP で確認)
- 優先度: 低 — 特定の機械だけ・赤になる側
- 費用: 重 — 見込み: 機械の OS 側で OCR 不可・macOS 27 では緑

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r2-im4 F3
- 観測: M4Max(macOS 26.7.3)の E2EY-iOS の `#nav_links` で、文中のリンクの3本(`tap("#row_with_link", linkText: "こちら")` 相当)が、xcuitest は「link text "こちら" located by tree at (160, 279)」で緑・inapp-boost は「cannot find the link text "こちら" inside #row_with_link: no descendant in the tree has that label, and reading the element's pixels is unavailable」で赤(3/3 本)。同じシナリオの直前の tap は「fell back to XCUITest」で通っている = XCUITest の木へ回れる状況。E2EY-CMP は両モードとも同じ OCR 無しの赤
- 材料不足: inapp-boost の linkText の解決が XCUITest の木を照会しない(DR-241 の照会の範囲の外)のかは、コードで確かめていない
- 次の一手: linkText の解決の経路を読み、in-app の木に子の文字が無いときに XCUITest の木を照会するかを確かめる。macOS 27 の機械の inapp-boost で同じ3本が緑かを回す
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 測定と直し(2026-11-30 未明): コードを読むと、リンクの文字の位置を木で決める段(`LinkTextLocator.treePoint`)は主の木(in-app)だけを見て、XCUITest の木を照会しない(DR-241 の照会の範囲の外)= xcuitest モードは XCUITest の木の子でリンクを引けていた。OCR の無い機械で in-app の木に子の文字が無いときだけ、アプリの XCUITest の木で同じ要素(id が一意・無ければ枠とラベル)を引き、子の文字の位置を本物のタッチで押すようにした(`StepExecutor.executeTapLinkText`)。M4Max(macOS 26)の E2EY-iOS の inapp-boost で「文中のリンクを押せること」が 3/3 緑・5 本のリンクとも「located by the app's XCUITest tree」(直す前は 3/3 赤)。残りは CMP = XCUITest の木にもリンクの子が無く OCR も無い = macOS 26 では材料が無い(macOS 27 の機械は OCR で引く)。属性を「環境側・据え置き」へ。検証の所要: 約 10 分(揃え・プロファイルの台の名指し・配って回す)
- 経路をそろえた(2026-12-02・DR-253): アプリの XCUITest の木を見る段を、OCR の有無に関わらず主の木の次・OCR の前に置いた(OCR のある機械も木の子の位置で押す = 機械で経路が割れない)。
  M2Ultra(macOS 27・OCR あり)の inapp-boost で、E2EY-iOS の「文中のリンクを押せること」が 3/3 緑・5 本のリンクとも「located by the app's XCUITest tree」(変える前のこの機械は OCR で引いていた)。
  E2EY-CMP の「文中のリンクだけを押せること」は 3/3 緑・5 本とも「located by ocr」(XCUITest の木にも子が無い = 今までどおり OCR へ進む)。
  1ステップの所要(結果の events の durationMs): XCUITest の木で決めた回は 608〜726ms、CMP の OCR の回は 1080〜1155ms(XCUITest の木を読んでから OCR へ進む分を含む。アプリが違うので同じ画面の比較ではない)。
  検証の所要: 約 45 分(コードとテストの差し替え口・変異1本で約 25 分 / docs と DR で約 10 分 / デバイスの2本で約 2 分・所要の取り出しで約 8 分)
- 追記(探索 2026-12-04): 関連(探索 2026-12-04): 行を跨いだ文中リンクの OCR の割れは OCR のある機械(M1Max・macOS 27)でも出る = 「行を跨いだ文中リンク」(12/4 に直した)(OI-425 は OCR が無い機械で木の子が無いとき)。
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — macOS 26 の機械(M4Max)でだけ起き、macOS 27 では通る(DR-236)

### OI-482 iPhone Duo の開いた画面で、xcuitest モード(と MCP)の操作を測れない(開くと Simulator の testmanagerd が落ちる)
- 状態: 再現済み
- 確認: a424baa4c(2026-12-02)
- 属性: 据え置き・OS や機械の側・環境側
- 運用: 回避不可 — 開いた画面の xcuitest モードは測れない。既定の inapp-boost は開いた画面・閉じた画面とも送れる(2/2)
- 優先度: 低 — 既定の inapp-boost では起きない(xcuitest と MCP の開いた画面だけ)
- 費用: 重 — 見込み: OS(testmanagerd)が落ちる環境側で、ツールは検知まで

出典: 評価 14回目の duo_e2ex_rn(iPhone Duo -02・開いた画面)で `scrollTo "#nav_search" — FAILED: nothing moved at all during the search …`(MCP の `ft_batch` の DSL でも同じ)
- 観測(2026-12-02・Duo -02・xcuitest): `unfold` の直後に XCUITest のランナーが答えなくなる(起動の前に開いても・起動してから開いても 4/4。アプリを起こさずに開くだけの回は 1/1 で生き残った)。
  同じ時刻に Simulator の testmanagerd(XCTest のデーモン)の .ips が毎回あり、落ちた場所は 5/5 とも `-[FBSDisplayMode _initWithWidth:height:…]`(EXC_BREAKPOINT。
  `FBSDisplaySource observeValueForKeyPath` からの画面の構成の変化の通知 = 開いて内側の画面へ切り替わる処理)。SpringBoard / InputUI が同じ assert で落ちる既知の形(`SimulatorCrashReport.screenSystemProcesses`)と同じ系統
- 直した(2026-12-02): 落ちた回の報告で testmanagerd を名指す(`screenSystemProcesses` に足した。ヘッダに bundleID が無いので app_name で照合)。
  デバイスで `testmanagerd 1 time (the XCUITest runner loses its test session …)` が出ることを確かめた
- 据え置き(2026-12-02): 評価で見た「開いた画面で1pt も動かない」は、ランナーが開いた画面で生き残った回の事象で、今は再現の手段が無い(測れない = 判定できない)。
  Xcode / Simulator の更新で testmanagerd が開閉に耐えるようになったら、開いた画面の `scrollTo` の trace(払いの座標)を採る
- 検証の所要(2026-12-02): 開閉の再現と .ips の突き合わせ・報告の直しと確かめ 約30分
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — OS 側(testmanagerd)が落ちるもので、ツールにできるのは検知まで

### OI-184 iPhone Duo の開閉の後に SpringBoard が落ちる(FBSDisplayMode の assert)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-06)
- 属性: 据え置き・OS や機械の側・環境側
- 運用: ④再実行で吸収(iPhone Duo だけ・環境側)
- 優先度: 低 — Duo だけ
- 費用: 重 — 見込み: OS 側の assert で、ツールは検知と回復まで

出典: `_work/explore-20261106j/findings-*.md`(26周目・11/6)。④iPhone Duo の `unfold` → `home` → `tapAppIcon()` が「Application com.apple.springboard is not running」の 500 で赤(duo F1・1/1。同じ秒に testmanagerd 等のクラッシュ)・開いた Duo の `home()` が「3 回押しても前面のまま」の 422(duo F2・1/1・-02 だけ)= 環境側。11/6 の .ips 32 件のうち SpringBoard 24 件・testmanagerd 6 件がすべて同じ箇所の EXC_BREAKPOINT(`-[FBSDisplayMode _initWithWidth:height:…validityCheck:]` の assert。表示の構成が変わった通知で作り直した表示モードが妥当性の検査に落ちる)で、落ちたのは 2 台の Duo だけ(report-mduo。開閉の最中の途中の表示モードを受け取る筋書きは推測)。ツールは検知と回復まで。次の手(候補): Duo の開閉の後の赤に直近の .ips を事実として添える・開閉の直後は SpringBoard の pid が変わらないことを確かめてから次を撃つ
- 43周目(11/9): DSL の `unfold()` の後に -01 の SpringBoard が1分に3回落ちた(duo F1 1/1・同じ FBSDisplayMode の EXC_BREAKPOINT。run はレーンを起こし直して緑・失敗文は「bridge up」を勧め SpringBoard を名指さない)。MCP の `ft_fold` の unfold の後は 40・41周目で計 3/3
- 同じ落ちで出た形(どれも Duo だけ・1〜2回): `unfold()` の直後の `fold()` が「devicectl reports 0 active built-in displays」で撃たずに赤・同時に in-app ブリッジが落ちてワーカーが2回離脱(21周目 duo F1・1/1)/ MCP の `ft_fold unfold` の後に誰も触らず畳んだ状態へ戻り揺れ続ける(25周目 duo F3・2/2。SpringBoard が 12〜20 秒おきに落ちて起き直す)/ 開いた Duo で `back()` の直後の `exist` が「Lost connection to the application」の 500(27周目 duo F1・2/2)/ MCP の `ft_launch` が「checking the simulator's SpringBoard」の段のまま 184 秒以上返らず、中継を止めた後も子の fleetest-mcp が残る・開いた Duo の `ft_snapshot` が「screen: 951x951 pt」と言う(28周目 duo F2・F3・各 1/1。個々の赤と落ちの時刻の対応は未確認)/ MCP の `ft_fold` の unfold の直後から SpringBoard が約 18 秒おきに落ち続け(FBSDisplayMode の初期化で SIGTRAP・9 件以上)、`ft_fold` は「Lost connection to the application」か「Unfolded.」と返し、続く `ft_snapshot` が 123.5 秒塞がる・`ft_status` / `ft_snapshot` は SpringBoard を名指さない(40周目 duo F1・41周目 duo F1 で -02 でも・計 3/3。DSL の unfold・fold・hinge では 0/1 = 落ちの起点の候補)
- 53周目の前(11/13): 開いた Duo で `hideKeyboard()` が注記なし 0.00 秒の ✅ のままキーボードが残った件(52周目 2/2)は、この落ちが原因と観測した —— 52周目は `hideKeyboard` の約 3.8 秒前(04:46:16)に両方の Duo で InputUI が同じ FBSDisplayMode の assert で落ちていた(Retired の .ips)= その瞬間はキーボードが本当に無く、in-app の木の「出ていない」は事実(後で InputUI が起き直して出直した)。11/13 に再現: `unfold()` の後に SpringBoard と InputUI が約 18 秒おきに落ち続け、アプリが背景に回って in-app ブリッジが 423(-02 で 1/1・-01 で 2/2・`unfold()` 無しの対照は 2/2 緑)。入力の無い unfold だけでも起きる。**直し**: シナリオの間にそのシミュレータの SpringBoard / InputUI の .ips が出ていたら、緑・赤どちらのレポートにも回数・時刻・報告ファイルを添える(`SimulatorCrashReport.systemCrashes`・Duo の -01 で 2/2 に出て、落ちなかった -02 には出ないことを確かめた)。利用者向けの注意点(navigation の fold)にも足した
- 11/19: 蘇生の入口で SpringBoard の落ち続け・止まったままを判定し、その Simulator を止めてその run では蘇生しないようにした(DR-200)。止めた台は次の run の起動で戻ることを手元の Duo-01 で確かめた
- 評価 6回目(11/21・`_work/scen-eval-20261121b/`): Duo の作成 4 セッションと本番の 5 run 全部で出た(Duo-01 は SpringBoard が止まったまま約 20 分戻らず、XCUITest ブリッジの起動が `the simulator's SpringBoard is not running` の時間切れ = 起動の時間切れの形)。開いた画面のシナリオが Duo の上で本番を最後まで走ったものは 0 本。供給で落ちた後に全部が別の台で対象外になる形は DR-214 で失敗にした
- 評価 7回目(11/22・`_work/scen-eval-20261122/`): 05:48 に FBSDisplayMode の SpringBoard の落ち 1 件(DiagnosticReports)・Duo の作成 6 セッションが全部この落ちに当たった
- 評価 8回目(11/23): 作成の 8 セッションで開いた後に SpringBoard が落ち続け、MCP では起こし直せず探索が止まった(duo_lk_rn・duo_swiftui はシナリオ 0 本)。本番の Duo -02 は供給で合流できず `no iOS device joined the run … Run stopped`(0 本の緑にはならない)。05:30 に手で止めた後の fd_* の本番は 13 回中 11 回緑。M1Ultra の Duo は開いた後に `devicectl reports 0 active built-in displays` で送らずに赤(19d06abd3 どおり)。手元の Duo -02 は run の中で `SpringBoard restarted 5 time(s) in 45s … shutting the simulator down` で切り離された
- 評価 11回目(11/24): 手元の Duo の本番の大半が落ち続けの区間で `423 … is in the background`・`no key window (409)`・`devicectl reports 0 active built-in displays` → 台の離脱 → `no usable workers`。duo2-19・duo2-21 は供給で SpringBoard が居らず0本(`Run stopped: no iOS device joined the run`)。同じプロジェクトを M1Ultra の Duo で回した run は全部緑。MCP の探索中に固まった fd_e2ey_swiftui は、注記が「Simulator の起動し直し」を勧めるが MCP に起動し直す道具が無く、探索が止まった
- 評価 13回目(12/01・`_work/scen-eval-20261201/`): 手元の Duo の作成の最初の2セッション(s_web_duo・fd_va_flutter)が開いた後の SpringBoard の落ち続け・`0 active built-in displays` で時間切れ(シナリオ 0 本)。devices down/up で戻った。作成 6 プロジェクトが開閉の後のランナーの落ち・423 を報告。M1Ultra の本番(fd_va_flutter)は `a frozen screen` でワーカー離脱。M1Ultra を再起動し、Duo を 20 分以上起動したまま負荷 6 前後で回し直しても、開閉の後に `dropped out because of a frozen screen`(起こし直しも失敗)= 起動直後の重さではない。起動直後の回はブリッジの確かめが `took 2.05s for a one-element accessibility query` で遅い(落ち着くと出ない)
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — OS 側(SpringBoard の assert)で落ちるもので、ツールにできるのは検知と回復まで

### OI-450 iPhone Duo の Simulator(Duo 専用の iOS 27.2 ランタイム 24B91016s)で、SpringBoard が約13秒おきに落ち続け、台が使えなくなる
- 状態: 再現済み
- 確認: 1e1eb84c7(2026-11-30)
- 属性: 据え置き・OS や機械の側・環境側・低頻度
- 運用: 回復の操作が要る — モニターの見張り(PosterBoard が 30 分に 10 回を超えたら Simulator を止める)が止めるので、その間の run が誤って緑にはならない。落ち続ける台は削除して同じ名前・機種・ランタイムで作り直す(UDID は変わるが、プロファイルは名前で引くので設定の変更は要らない)
- 優先度: 低 — OS の側の不具合で、ツールは検知して止めている
- 費用: 重 — 見込み: OS 側の不具合で、モニターが検知して止める設計。台の作り直しは運用

出典: 6周目の探索(2026-11-30 午後)の直後。クラッシュの記録の写しは `_work/duo01-crash-20261130/`
- 観測: iPhone Duo(iOS 27.2)-01 で 15:45:48〜15:48:18 に SpringBoard が 11 回(約 13 秒おき)、同じ時刻に PosterBoard・InputUI・chronod も落ちた。SpringBoard は
  FBSDisplayMode の初期化(表示モードの検査)の EXC_BREAKPOINT、PosterBoard は PosterFoundation の pf_posterPathInstanceURLForVersionsURL(壁紙の新しい版の置き場)の
  EXC_BREAKPOINT。Duo-02 と他の Simulator は正常。落ち始めたのは、その台の最後の操作(15:38 の探索の run・開く操作の後で緑)から 7 分あと = 何も撃っていない間。モニターの見張りが 15:48:18 に台を止めた
- 再現の試み(0 回): 同じ台で開閉と角度(hinge 45/120/10 等)の DSL を約 45 回、MCP の ft_fold の開閉 16 回と角度 8 通りを新しいプロセスから撃って、SpringBoard は 0 回。
  開いた・閉じた Duo への rotateTo(.landscape) は 422(既知の OI-202 の形)
- 取り下げた仮説: 落ちた台だけ壁紙の版の番号が 1000 を超えていた(InfographPoster の versions/1011。他の台は最大 636)が、作り直した直後の Duo の2台でも PosterBoard は同じ場所で
  1 回ずつ落ちた(版の番号は最大 12)= 番号は原因ではない。PosterBoard の1回きりのクラッシュは、この Duo のランタイムでは最初の run の間に普通に起きる(開閉の無い run でも)
- 処理(2026-11-30・ユーザー指示): Duo-01・Duo-02 を削除して作り直した(新しい UDID 2105CD5F・1CD1BADA)。どちらもツールの経路のシナリオが緑・SpringBoard のクラッシュ 0
- 見張りの細部: 作り直す前、手で起動し直した直後(PosterBoard は 15:49:27 にまた落ちていた)に見張りがもう一度止めた(15:50:18)。直近 30 分の回数で数えるので、回復の直後でも止めうる
- 次の一手: 再発したら、落ち始める前の数分の Simulator の統合ログ(`xcrun simctl spawn <udid> log show --last 15m`。今回は取り出せなかった)と、その台に撃った最後の操作を採る
- 評価 14回目(12/02): duo_swiftui(Duo -02・作成)で `ft_fold unfold` の直後に `Lost connection to the application` → `the simulator's SpringBoard is not running (launchctl lists it with no pid)` のまま数分戻らず(無人の作成では Simulator を起動し直せない)。本番の Duo@M1Ultra(m1ultra-duomix)でも `unfold` が `devicectl reports 0 active built-in displays` で赤・別の回は Duo のブリッジが落ちて離脱。作成側は評価の構成の誤り(ランナーの持ち主の取り違え)が重なっていて切り分けられていない
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — OS 側(Duo 専用ランタイム)で落ち続けるもので、ツールにできるのは検知と止めるまで

### OI-692 Pixel 4a(実機・Android 13)の横向き(全画面の入力ビュー)で、パスワード欄へのセレクタなしの `type` が「no-input-focus: nothing has input focus … the IME window is in front」の 500 で赤(人はそのまま打てる)
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・OS や機械の側
- 運用: 回避可 — 欄を指定して `type("#field_password", …)` と書く(1/1)・縦向きで打つ・Pixel 3a では通る・1行の欄(`#field_single`)は通る。横向きのパスワード欄に、欄を指定せずに打つ書き方で出る
- 優先度: 低 — 回避可・特定の機種の横向き。誤った失敗
- 費用: 重 — 入力の接続へ直接文字を送る口をブリッジに足す必要がある

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 phys F3
- 観測: Pixel 4a(14141JEC204922・Android 13・Gboard・2340x1080)・E2E-Android(View)のテキスト入力画面・横向き。DSL 4/4(run 20261208-201722Z-5e1940db の Phys9b_横.S0010 1/1・run 20261208-202224Z-7e2c9866 の Phys9b_横2.S0010〜S0030 3/3): `type("h1")`(セレクタなし・注記 `type-focus-not-reported` 付きで通り値も入る)→ `pressEnter()` → `tap("#field_password", scroll: .down)` ✅ → `type("p1")` ❌ 500「no-input-focus: nothing has input focus … the IME window is in front」。
  対照(run 20261208-202652Z-2edd0c83・1/1): キーボード無しから `rotateTo(.landscape)` → `tap("#field_password", scroll: .down)` → `type("p7")` も同じ 500 = pressEnter の前段は要らない。1行の欄 `#field_single` への同じ形のセレクタなし type は 5/5 通る。縦向きの同じ欄は通る(Phys9b_本筋.S0010 = `password=m9` ✅)
- trace(tap "#field_password"): `g01 read r0 top=none`(木が空)→ `g02 [swipe] swipe-up 1170,810>1170,248`(入力ビューが前面の画面の上)→ `g03 read r1 top=btn_back ids +14` → found `#field_password (180,714 2116x124)` で押下。type は `main.type 2196ms` の後に 500。失敗時の絵: Gboard の全画面の入力ビュー・入力行の placeholder「パスワード」・右に「NEXT」= 焦点はパスワード欄に移っている。失敗時の要素一覧は `screen: 2340x1080` だけ(空)
- 対照(別の端末・経路): Pixel 3a(Android 12)の DSL(run 20261208-203700Z-e728eacf)は同じ `tap("#field_password")` → `type("p7")` が type-focus-not-reported 付きで ✅(1/1)・MCP は `ft_tap` → `ft_type "k1"` が「Typed … no element reports input focus (… full-screen keyboard …)」で通る(1/1)= 割れているのは端末(4a・Android 13)の側で、DSL と MCP の差ではない。MCP の `ft_tap "#field_password"` は 3a で「A full-screen soft keyboard … hides the app's whole window from the tree」で撃たずに断り、DSL は払ってから押す
- 期待: 焦点が欄に移って全画面の入力ビューが出ているなら、セレクタなしの type は最初の type と同じく打てる(または注記付きで通る)。探索が木の空の画面で入力ビューの上を払わない
- 原因の観測: 一部 — 症状は trace・絵で観測済み。type が断った理由は `ACTION_SET_TEXT accepted 0 times`・`nothing was read back` の文言まで(焦点の節の木は取っていない)= 材料不足 / 12/15 に再現 2/2(Pixel 4a 実機・横向き・全画面キーボード)— パスワード欄だけ `500 no-input-focus … ACTION_SET_TEXT accepted 0 times`、同じ画面の単一行の欄は 200 で入った(木はどちらも空)。`dumpsys input_method` は `mServedView=…field_password`・入力接続は有効、`dumpsys accessibility` でアプリの窓が Active/Focused。ブリッジの `focusedEditable(root)` だけがパスワード欄で null を返す。単一行で通る理由は未特定。`pressImeEnter` には `liveConnectionOwnedBy` の救済があるが `type` には無い / Pixel 4a で 1/1 再現。logcat: root=FrameLayout children=3 findFocus(INPUT)=null focusedEditable=null。root は null でないが焦点の欄が無い。root が IME 側の窓の木である疑い(窓の種類は未採取)
- 関係: OI-378 の近縁(別の形)
- 追記(機種横断の探索 2026-12-25): 同じ 409 `no-input-focus` が Pixel 8 の Emulator(Android 14・横向き)の E2E-CMP で決定的に出る(9/9。縦向き 0/3・同じ台の View / RN / Flutter 0/11)。何も打っていない。`adb shell input text` は届く = 入力の接続は生きている。`setTextAppending` は焦点のある節だけを待ち、`pressImeEnter` にある入力の接続を見る救済(`liveConnectionOwnedBy`)を持たない
- 近い形の再発(2026-12-28・r1 pand): 実機 Pixel 4a・横向き・E2E-CMP `#field_single` で、欄を指定しない `type(…, replace: false)` が 500 `no-input-focus`(1/1)。同じ端末の E2E-Flutter・E2E-RN は注記つきで通り、値も正しい
- 原因の観測(2026-12-28・実機 Pixel 4a): キーボードが出るとアプリの窓が縮み、パスワード欄の**高さが 0** になって焦点を失う(3/3)。1行の欄は高さ 122 で焦点を保つ。Pixel 3a のパスワード欄は高さ 64 で残り、入力できる。失敗文の「窓が縮んで欄が押し出された」は事実に合っている(以前の「事実と違う」は誤り)
- 見直す条件: 縦向きか、普通の高さの画面でも、パスワード欄の高さが 0 になる形が出たとき。縦向きの Android の複数行の欄で出た 409(OI-526 の 2026-12-28 の追記)は、欄が縮んだ窓の外へ出た形として分けてある(高さが 0 になっていたかは未確認)

### 据え置きの理由: 費用に見合わない
### OI-1064 Flutter の Android の横向きで、半分開いたシートの中の行を枠なしで探すと、裏の一覧だけを送り続けて赤になる
- 状態: 経路確定
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 失敗文の案内どおり `withScrollDown(scrollFrame: "#list_queue")` で包む(DSL 1/1・MCP 3/3 で緑)
- 優先度: 低 — 赤になる側で、案内に従えば通る
- 費用: 中 — 本数の数え方を変えると、対象の無い探索の所要が 12 秒から 20 秒強になる見込み

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r2 aultra F2・r3 aultra の確認
- 観測: M1Ultra の Pixel 10 Pro(Android 17)・E2EY-Flutter・横向き・`sheet=half`。`tap("#queue_row_09", scroll: .down)` が、裏の `#row_main_*` だけを 15 本送って赤(3/3)。同じ手順の View・RN と、縦向きの Flutter は緑
- 直した範囲(2026-12-30): 失敗文だけ。「the swipes scrolled only the list behind #list_queue」と名指し、枠の書き方を案内する
- 原因の観測: 枠なしの払いの始点(画面の高さの 0.7)がシートの中の一覧に入る配置では、先に裏の一覧を端まで送り、その後でシートへ移る(先にシートを送ると全面へ伸びて裏を覆う)。横向きは裏の見えている帯が低く、1本で動く距離が 246/788 なのに本数は 0.5 と数えるので、端に着く前に本数が尽きる。View・RN は始点が一覧の枠の外に落ち、シートが広がって通る。縦向きの Flutter は同じ経路で、本数が足りて通る
- 判断(2026-12-30・おすすめで決めた): 本数を実際の払いの長さで数える案は、裏の一覧が短いときだけ 20 秒以上かけて通る部分的な直しなので入れない
- 見直す条件: 利用者の画面で、案内どおりの書き方でも通らない形が出たとき
- 関係: OI-58・OI-161 の④(裏の一覧を送り切る形)

### OI-1004 Android の Chrome で、閉じた shadow DOM の中の一覧を途中まで送った後の `scrollToTop()` が、1回も送らずに ✅ になる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 要注意 — 先頭の要素を `exist` で確かめれば赤になる
- 優先度: 中 — 誤った ✅ だが、閉じた shadow DOM の中の一覧だけで、後の検証で赤になる
- 費用: 重 — 見込み: ページへ聞く経路に CDP の `DOM.describeNode` を足す

出典: 3周目の変更のレビュー(2026-12-27)。普通の一覧と開いた shadow は 2026-12-30 に直して消した
- 観測(2026-12-28・版 10735efe7・M1Max の Pixel 10 Pro(Android 17)-03): `scrollDown()` → `scrollToTop()` が動かないまま ✅(ft_batch 3/3・DSL 1/1)。2026-12-30 の直しの後は回していない
- 直した範囲(2026-12-30): 払う前に、位置を変えずにページへ聞く。普通の一覧・開いた影の木は 0/6 赤(直し無しは 6/6 赤・Pixel 10 Pro(Android 17)-02)。`<slot>` の形は回していない
- 原因の観測: 閉じた shadow DOM の中はページの JS から読めず、「動かせる物があるか」に答えられない。そのときは従来どおり、画面の一覧の「上へは送れない」という申告だけで端と決める
- 決まっていること: 本当の先頭で送ると再読み込みになるので、「申告を信じずに送る」形の直しは入れない
- 次の一手: CDP の `DOM.describeNode`(`depth: -1, pierce: true`)で中の節を読む(1回 35〜47ms で読めることは確認済み)
- 判断(2026-12-30・おすすめで決めた): 残る形が閉じた shadow DOM の中の一覧だけで、ページへ聞く経路の作り替えに見合わない
- 見直す条件: 利用者のページで閉じた shadow DOM の一覧の端送りが問題になったとき


### OI-986 `ft_batch` の最後の画面が、払いの後のアニメーションの途中を写す(E2EX-Flutter「スワイプで削除」・Pixel 9 Pro Fold)
- 状態: 経路確定
- 確認: 7f85a590d(2026-12-26)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — DSL の検証は待つ。MCP の読み手は読み直す
- 優先度: 低 — MCP だけ
- 費用: 重 — 木だけでは落ち着いた画面と区別できず、払いのたびに絵を比べる必要がある

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- 7/7 で削除前の表示が返り、約 0.4 秒後の絵は削除済み。対照の Pixel 10 Pro は 0/3。「まだ動いている」の注記も無い
- 原因の観測(2026-12-26・木を約 0.05 秒ごとに読んだ): 行の部品が消えてから行が詰まるまでの約 0.3 秒、木はまったく変わらない(`removed=none`・`rows=5` のまま)。整定はこの区間を「落ち着いた」と読む
- 見直す条件: DSL の合否に響く例が出たとき、または払いの後の整定に絵を使う仕組みを別の理由で入れるとき

### OI-920 Android の Web の `<input type=range>` を `setSliderValue` で合わせられず、「the slider stopped at '音量'」と名前を値として言う
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・費用に見合わない
- 運用: 帯の上を座標で押すか、アプリの別の操作で合わせる
- 優先度: 低 — 赤。値は動いていない
- 費用: 中

出典: 探索的テスト(2026-12-23・版 3437e6700)の alocal r2 F5
- 観測: DSL 1/1・MCP 3/3。木の `slider` に値が無く、名前しか返らない

### OI-926 Android の Web の1枚ずつ吸着する横の棚(`scroll-snap-type: x mandatory`)で、探索の1回の払いが2枚進み、間のカードを飛ばして「端に着いた」と赤になる
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・費用に見合わない
- 運用: `swipe(.left)` を1回ずつ書くか、`swipeBy` で1枚ぶんだけ送る
- 優先度: 低 — 赤。アプリの部品のページャは 10/10 で通る
- 費用: 中 — 不確か

出典: 探索的テスト(2026-12-23・版 3437e6700)の alocal r2 F6
- 観測: DSL で 頁2・頁4 が 1/1 ずつ赤・奇数の頁は緑
- 原因の観測: 払いの慣性で2枚進む。通り過ぎの疑いは立つが、逆走査の相手の容器が取れず(trace の `container=none`)戻って探さない
- 直し方: 名指しの枠を逆走査の相手の候補に足す。半ページのドラッグは吸着で元へ戻りうるので、戻り切る距離を先に測る

### OI-938 iOS のコントロールセンターを開いたまま、裏のアプリへの `tap` が届いて注記なしの ✅ になる(読めないほどぼけた文字への `exist` / `textIs` も)
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・費用に見合わない
- 運用: シナリオの中でコントロールセンターを開いたら、閉じてから続ける
- 優先度: 低 — 誤った緑だが、自分で開く手を書いたときだけ(ふつうの払いでは開かない)
- 費用: 中 — 覆いを毎ステップ聞くと緑の経路が遅くなる

出典: 探索的テスト(2026-12-23・版 3437e6700)の ilocal r4 F1
- 観測: E2E-iOS・inapp-boost・DSL で `tap` 2/2(アプリの値も進む)・検証 2/2。通知センターは開く途中の約 1 秒だけ通り、開き切れば正しく断る
- 原因の観測: 観測済み。覆いの照会(`ForegroundState.coveringProbe`)は `appSwitcher()` の後と MCP のタップでだけ使う
- 判断(2026-12-23・おすすめで決めた): 広げない。docs/mcp-audit-rounds.md「コントロールセンターの穴」の「DSL での実害は 0 件」に対する最初の観測だが、入口が狭い
- 見直す条件: 自分で開いていないのに開いた例が出たとき

### OI-942 Web の頁を `scrollDown(settle: false)` の最後の1本や `swipePointToPoint` で送った後、`notExist(…, scroll: .up)` が古い上端の申告を信じて ✅ になりうる
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・費用に見合わない
- 運用: 戻る確認の前は `scrollDown` / `scrollToBottom` で送る(送って動いたことを控え、古い申告を信じない)。または先に `scrollToTop()` する
- 優先度: 低 — 誤った緑だが、`swipe` / `flick` / 索引つきの探索を含む普通の送りは塞いだ(2026-12-26)
- 費用: 中 — 控えていない送りを「端は未確認」と扱うと、動かなかった払いの後の本当の上端で誤った赤が出る

出典: 探索的テスト(2026-12-23)の直しのコードレビュー
- 原因の観測: コードの確認。送って動いたことの控え(`DeclaredEdgeDeparture`)を、`scrollDown(settle: false)` の最後の1本と座標の `swipePointToPoint` は記録しない。そこから始めた往復は途中の画面を元の位置と取り違える
- 見直す条件: 実際のシナリオでこの形の ✅ が出たとき

### OI-948 実機 iPhone SE3 の SwiftUI で、欄がナビゲーションバーの下に入ったまま、`type(…, scroll: .up)` が送らずに「別の要素に当たる」と赤になる
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・費用に見合わない
- 運用: `scrollToTop()` で上端まで送ってから打つ
- 優先度: 低 — 誤った赤。失敗文が当たる相手を名指す
- 費用: 中 — 上へ引く払いは引っ張って更新を走らせうるので、許す条件を反例と突き合わせる必要がある

出典: 探索的テスト(2026-12-23)の直しのデバイス確認
- 観測: E2EX-iOS・inapp-boost で「姓」「名」を続けて打った後の `type("#field_number","12", scroll: .up)` が 2/2 で赤(run 49c56c5e)。欄は y=45〜79、バーは y=20〜74 で、上端まで送れば欄は y=90 に出る
- 原因の観測: 観測済み。`TapTargetGeometry.topEdgeDragAllowed` は、まだ1本も送っていない探索では、中心がステータスバーの高さか、容器より上に中身があるときだけドラッグを許す。この木はどちらでもない
- 見直す条件: 引っ張って更新のある画面と区別できる申告が採れたとき

### OI-950 MCP の `ft_rotate landscape` が、毎回「決められた時間で画面が落ち着かなかった」と注記して 3 秒台かかる(iOS)
- 状態: 再現済み
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・費用に見合わない
- 運用: 注記は無視してよい(返る木は新しい向きのもの)
- 優先度: 低 — 時間と注記だけ
- 費用: 不確か

出典: 探索的テスト(2026-12-23)の直しのデバイス確認
- 観測: iPhone 18 Pro(iOS 27.3)Simulator・E2E-iOS で毎回。縦へ戻すときは 0.7〜1.5 秒で注記なし。前の版でも 4/4

### OI-954 権限アラートのボタンを `||` つきのセレクタと `scroll:` で押すと(`tap("許可||.button", scroll: .down)`)、アラートが出ていても先にアプリの画面を探して赤になりうる(iOS)
- 状態: 推測
- 確認: 7318357fa(2026-12-23・コードを読んだだけ)
- 属性: 据え置き・費用に見合わない
- 運用: アラートのボタンは `||` を使わない名前だけのセレクタで、`scroll:` を付けずに押す
- 優先度: 低 — 誤った赤。アラートのボタンに `scroll:` と型の候補を両方書いたときだけ
- 費用: 中 — 候補のどれかがアラートに当たれば押す、と緩めると、型の候補(`.button`)がアラートの無関係なボタンを押す(試して取り消した)

出典: 探索的テスト(2026-12-23)の直しの通しレビュー
- 原因の観測: コードの確認。探索の前にアラートを確かめる `targetIsOnAlertBeforeSearch` は、操作では型の候補(`.button`)がアプリの画面のどれかのボタンに当たると「対象はアプリに在る」と読み、アラートを見に行かない
- 見直す条件: 実際のシナリオでこの形の赤が出たとき

### OI-956 MCP の `ft_batch` で、1手目の ref の照合の前に `iosAlertHandler` の宣言がアラートを閉じた回に、「この間に操作はしていない」という注記が並ぶことがある(iOS)
- 状態: 経路確定
- 確認: 59f750269(2026-12-24・コードを追った結果。デバイスで再現していない)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — 注記だけ。同じ手の行に押したボタンと題名が出る
- 優先度: 低 — MCP の注記だけ
- 費用: 重 — 見込み: 直す行は少ないが、ref の付け替えの判定に触るので、動いていない対象を断る形が戻らないかの確認が要る(この対応のレビューで一度起きた)

出典: DR-371 の1手目の ref の対応(59f750269)のレビュー
- 条件: キーボードが出ている(または直前の手が入力)・宣言がアラートを先に閉じた・ref を採った木と今の木が違う・ref は最新
- 原因の観測: コードの確認。先に閉じたアラートは照合が終わってから操作に数える(`MCPServer+Batch.swift` の `alertActed`)ので、照合の中の `screenChangedUnderRefNote` は「no action since that snapshot changed it」と言う。先に数えると付け替えの判定が厳しくなり、対象を断る
- 直し方の案: 回数は閉じた直後に足し、付け替えの判定にだけ「先に閉じた分は数えない」を渡す(OI-957 も同時に直る)
- 見直す条件: この注記のために手順を誤った実例が出たとき、または ref の照合を別の理由で直すとき

### OI-957 MCP の `ft_batch` で、宣言がアラートを先に閉じた後に1手目の ref が断られると、次に採った ref が「自分の操作より前のもの」と誤った理由で断られることがある(iOS)
- 状態: 経路確定
- 確認: 59f750269(2026-12-24・コードを追った結果。デバイスで再現していない)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 画面を撮り直して新しい ref を使う(1回で済む)
- 優先度: 低 — MCP だけ・条件が重なったときの誤った断り。誤った緑ではない
- 費用: 重 — 見込み: OI-956 と同じ直し

出典: DR-371 の1手目の ref の対応(59f750269)のレビュー
- 条件: OI-956 の条件で ref が断られる・次の `ft_snapshot` が同じ木・その後、次の呼び出しまでに対象のラベルと位置が両方変わる
- 原因の観測: コードの確認。1回目の照合が作った世代は、アラートを押した後の木なのに数える前の `actionCount` を持つ。次の `ft_snapshot` が同じ木なら `adoptSnapshot` がその値を保つので、採った ref は操作より前のものと判定される
- 直し方の案: OI-956 と同じ
- 見直す条件: OI-956 と同じ

### OI-958 MCP の `ft_batch` で、1手目の ref を宣言のダイアログを閉じて照合し直した回は、その前にキーボードを閉じたことが応答に出ないことがある
- 状態: 経路確定
- 確認: 59f750269(2026-12-24・コードを追った結果。デバイスで再現していない)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — 応答に出ないだけ。操作の届き方と下書きは変わらない
- 優先度: 低 — MCP の応答の文言だけ
- 費用: 重 — 見込み・不確か: 断りのエラーに、閉じた事実を運ぶ口を足す必要がある

出典: DR-371 の1手目の ref の対応(59f750269)のレビュー
- 条件: 1回目の照合がキーボードを閉じた後に対象を断る → 宣言のダイアログを閉じる → 2回目の照合が通る
- 原因の観測: コードの確認。「キーボードを先に閉じた」という注記は照合の戻り値で運ぶ(`refAfterClosingKeyboard`)ので、断った回の分は捨てられる
- 見直す条件: キーボードが閉じた理由が分からずに手順を誤った実例が出たとき

### OI-687 scene の外(scene 0)の分岐の中で落ちると、分岐の見出し(`ifCanSelect … → true` / `<コメント> → true`)が実行ログ・レポートから消え、枝の中の失敗した tap が無条件のステップのように最上段に出る
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — 表示だけ(どの条件で走った tap かが読めない)
- 優先度: 低 — 表示
- 費用: 重 — 測った結果(2026-12-09): A(`StepLogLayout.hiddenOutsideSections` が子の失敗を見ない)は実行ログが行を順に流すため見出しを後から出すには先読みか差し戻しが要り、拡張の `stepDisplayText.ts` の `hiddenInLog` と3経路(実行ログ・レポート・拡張)を同時に変える。B(`IfChainCollector` が scene の外の if を表に載せない)はマクロの変更で DR-296 の整理が要る

出典: 探索的テスト(2026-12-09)の r1 ilocal F2。手元 iPhone 18 Pro -01/-03・E2E-iOS のホーム・A 2/2・B 2/2
- A: `scene(1){…}` の後の `ifCanSelect(…) { tap(<無い要素>) }` → 実行ログ・レポートは枝の中の `tap … ❌` だけで、`ifCanSelect … → true` の見出しが出ない(scene の中の同じ形は見出しの下に字下げで出る)
- B: scene の後の `// コメント` + `if flag { tap(<無い要素>) }` → `tap … ❌` だけ。events に分岐の行もコメントも無い
- 原因の観測: 観測済み(コード)— A は `ScenarioEvent.swift` の `hiddenOutsideSections`、B は `IfChainCollector.swift` が condition / action / expectation の中の if だけを表に載せる
- 見直す条件: scene の外に分岐を書く利用者の実例が出たとき

### OI-564 iOS の供給で1台の用意が終わらないと、用意の済んだ他の台も iOS のレーンに加わらない(固まった Simulator では起動の期限 120 秒まで全台が待つ)
- 状態: 再現済み
- 確認: 986cb4e20(2026-12-06)
- 属性: 据え置き・費用に見合わない・環境側
- 運用: 再実行で吸収 — 固まった台の起動は 120 秒で見切ってその台だけ供給の失敗にする(直した)。残りは他の台の待ちの時間の損だけ
- 優先度: 低 — 固まった台があった回に最大 120 秒遅れるだけ
- 費用: 重 — 測った結果: `provision` は全台の結果を一括で返し、`ProfileWorkerFactory` がその後にワーカーを組む。台ごとに加えるには戻り値を段階的な通知に変え、ワーカー生成と run 制御も直す必要がある(2026-12-06 に約 1 時間で収まらないと判断)

出典: 2026-12-06 の回帰(M1Ultra の iPhone 18 Pro -06・E2EX-iOS の ios-inapp-boost)
- 観測: 21:15 に E2E-iOS の `アプリの外へ出ても戻ってこられること.S0010` の `launchApp` が -06 で `the operation timed out (120s)`。続く E2EX-iOS の run は -01〜-05 の in-app ブリッジが用意できた(各ポートの /status が `ready` を答えた)のに、`run has made no progress for 1863s — phase: waiting for late-joining devices; lanes: none` のまま 30 分以上止まった
- 原因の観測: ①run のプロセスを `sample` で採ると、`BridgeProvisioner.executeBridge` → `InAppLauncher.relaunch` → `launchViaCoreSimOrDevicectl` → `CoreSimAppControl.launch` → `FTCoreSimLaunch` → `-[SimDevice launchApplicationWithID:options:pid:error:]` → `host_support_mig_launch_app` の中で止まっていた(子プロセスは無い = プロセスの中の同期呼び出し)。同じ台の `simctl listapps` も 20 秒で時間切れ = 台の側が固まっていた
  ②`BridgeProvisioner.provision` は `runWithLaunchSlots`(TaskGroup)の全員の終わりを待ってから結果を返すので、1台が戻らないと用意の済んだ台も加わらない
- 直したこと(2026-12-06): ①CoreSimulator の起動の直呼びを別スレッドで撃ち、120 秒(devicectl の経路の起動と同じ期限)で見切る。見切ったら devicectl・simctl へ倒さず撃ち直さない(`CoreSimAppControl.runWithDeadline`・DR-136)。インストールの確かめの直呼びも 15 秒で見切って devicectl へ進む(読むだけ)

**据え置きの理由(1回だけ)**: ②は供給と run 制御の作りの変更で、固まった台があった回の最大 120 秒の遅れに見合わない。固まった台が頻繁に出るようなら見直す

### OI-282 注記の誤誘導の残り(OTP の装飾ボックスの重なりに「may have hit」・⑧の文言が両方の可能性を言う)
- 状態: 再現済み
- 確認: 657e032d1(2026-11-19)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない(注記)
- 優先度: 低 — 注記の文言だけ

出典: シナリオ作成の評価 2回目(2026-11-18・`_work/scen-eval-20261118b/`。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`)
- ① `ft_type` の読み返しが CMP の iOS の反映の遅れを「the field did not show the typed text … taken as the app consuming the input」と断定(sutstore_ios(pressEnter あり)・e2e_cmp_ios5(なし)。直後の ft_snapshot では値が入っている)
- ② 「NN% of the screen has no element … a modal, sheet or menu may have replaced it」がモーダルの無い短い画面で出る(sutstore_and のログイン 47%・r3_e2ex_flutter_ios のメニュー等 60%。88154bc65 で下端だけ空いた全幅の形は弱めた = 別の形)
- ③ 「貼り付く見出し(sticky header)」の警告が、行の中のチェック円 `#circle` や OTP の装飾ボックス `#otp_box_1` を「見出し」と名指す(r3_e2ey_ios_sim)/ OTP の装飾ボックスの重なりに「may have hit #otp_box_1 instead」(3件・入力は通る)
- ④ OTP の隠し入力欄への selector なし `type` に「left input focus nowhere … the text may have gone nowhere」(r2_e2ey_cmp_4a。1回目の評価で直した隠し入力欄の焦点の警告の別の形・入力は通る)
- ⑤ `waitForChange` が内容の同じ木でも「the tree differs」(spec_ios)/ 読み返しに出所不明の既存値「the field already held "^_^"」(notes_se3)
- 測定(11/19 1:1x・Sim -05・SUT Store の検索欄): ①は pressEnter 無し・あり の2回とも読み返しは正常(「Typed: …」だけ)= 再現せず。②〜⑤は注記の文言だけで合否に響かないので測っていない
- 3回目の評価(11/19・`_work/scen-eval-20261119/`): ①④⑤は出ず。②はまだ出る(phys_and_3a 50〜77%・e2ey_cmp_3a / r3_e2ey_cmp_3a の PIN 画面 36%・e2ex_flutter_emu 61%)。③はまだ出る(「under the sticky header」が `#circle`・`#otp_box_1`・同じ段落の続きの文・商品名の staticText を名指す 5 件 / OTP の「may have hit #otp_box_1」3 件)。新しい形: ⑥「#pad_swipe is still empty after a short re-read wait — it may be genuinely empty, or still loading」が本文を持つ scrollView・子を持たない設計のジェスチャ板に出る(r3_e2e_flutter_ios・e2e_flutter_en)⑦snapshotAfter の即時の木に別ウィンドウのモーダル・アニメーション中のシートが出ていないのに、注記は「a dynamic list … may not have populated yet」(e2e_ios_sim・r6_e2ey_flutter_ios)⑧遅れて届く更新(着信)に「the action may not have changed the screen」(3 件)
- 次の一手: ①が再び出たら、読み返しの時刻と値が入る時刻の差を測る ②は2画面の木の形を並べ、短い画面とモーダルを見分ける材料があるか ③④は装飾の重なりの形をコーパスで数える ⑤は再現を取る ②⑦は直した(②モーダルの形は左の余白で見る・⑦初回の注記に開きかけのシートと別ウィンドウを足した)。⑧は文言が「変わらなかった」と「窓がまだ木に来ていない」の両方を言っており据え置き。残るのは③と⑥
- ⑥の測定(11/19): 注記は画面の 3 割以上の高さのスクロール可能な要素に depth の子が無いと出す(`emptyLoadingScroller`)。Flutter は中身を容器の子でなく兄弟として返す(r3_e2e_flutter_ios・e2e_flutter_en の木で、容器の枠の中に中身が同じ depth で並ぶ)。「容器の枠の中に中心がある要素があれば空と言わない」で直すと、固定コーパスの真陽性 2 件(`ios-messages_keyboard` = 新規会話の空の一覧の枠の中にナビバー・入力欄が重なる / `and-maps_transit_results`)も消える = 反例を見分けられないので直さなかった。次の一手: Flutter の兄弟と、重なった別部品(ナビバー等)を depth・木の順で見分けられるかを、Flutter の木(depth 付き)と2件で比べる
- 4回目の評価(11/19・`_work/scen-eval-20261119b/`): ③はまだ出る(7 セッション。e2ey_ios5 は注記を鵜呑みにして先頭の行を避けるようにシナリオを変えた)。⑥もまだ出る(Flutter の PIN 画面・日付ピッカー・ジェスチャ板。6 セッション)。②の「モーダルかも」は全部本物のモーダルの場面だった(直しは効いている)
- 11/19 夜: ⑥を直した(`MCPServer.emptyLoadingScroller` に「枠の中に中心のある小さな要素があれば空と言わない」を足した。固定コーパスで発火していた2件 = 器が空のまま中身が兄弟で描かれる誤検知が消えた。**本当に読み込み中の形の witness はコーパスに無い**ので、検知がまだ実画面で発火するかは未確認)。残るのは③(装飾の重なりの形をコーパスで数える)
- ③の測定(11/19 夜・固定コーパス 53 画面の全要素に `pinnedBandCovering` を当てた): **94 件発火し、ほぼ全部が貼り付く見出しではない**(設定の行の題名が同じ行の説明文を覆う・天気の日付の文字片どうし・地図の候補の行の題名が行のボタンを覆う 等 = 同じ行の中の兄弟)。94 件中 89 件は容器が申告の無い推定(`clippingContainer(inferring: true)` が行そのものを容器と読み、行の上端の題名を「容器の上端に貼り付いた帯」と読む)。witness(E2EX-RN・Flutter の sticky の単体テストの木)はどちらも容器が scrollable を申告している。**直しの候補**: MCP の注記(`pinnedBandNote`)は申告された容器のときだけ出す。**未確認なのは反例側** —— scrollable を申告しない CMP iOS(XCUITest)の sticky で witness を落とさないか。反例側を測った(11/19 夜・E2EX-CMP の iOS Simulator・XCUITest の木): 申告された容器は画面全体の `scrollView`(0,0 402x874)だけで、貼り付いた `#hdr_A` は y=182 = 容器の縁に揃わない。**申告された容器に限ると CMP iOS の本物の貼り付く見出しを見逃す**ので、申告だけでは誤検知と witness を見分けられない(MN-108)。**決めてほしいこと**: (a) 注記だけの見逃しとして CMP iOS を諦めて申告された容器に限る (b) 推定の容器でも、帯が行の兄弟(同じ行の中の題名)でないことを別の材料で見分ける形を探す(材料は未発見)(c) 据え置き
- 11/19 深夜(ユーザー決定「おすすめで」= (a)): MCP の貼り付く見出しの注記(`TapTargetGeometry.pinnedBandNote`)を、容器が scrollable を申告した要素の枠のときだけ出すようにした。固定コーパスの発火は 94 → 5 件(`PinnedBandNoteCorpusTests` が上限 5 で固定)。代償として CMP iOS の本物の貼り付く見出しには注記を出さない。DSL の撃つ前の送りは変えていない。**残りは据え置き**: OTP の装飾の重なりの「may have hit #otp_box_1」(入力は通る・注記だけ)と⑧(文言が両方の可能性を言っている)

### OI-253 横向きの iPad の WebView 画面で、欄へ type した後の `tap("送信")` と `hideKeyboard()` が赤(iPad Air・iPad Pro)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-17)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 縦向きで書く
- 優先度: 低 — 横向きの iPad の WebView だけ

出典: 60周目 ipad F1(iPad Air だけ 2/2・同じ run の iPad Pro は「nudged」で緑)・F2(両機 2/2)。キーボードでタブバーが押し上がり、送信が WebView の見える範囲の外に出て木から外れた。閉じようとしたタップ (73, 78) は「戻る」ボタンの 1pt 隣。hideKeyboard は背景のタップも Enter も効かず、iPad のキーボードの閉じるキーは使わない
- 測った(11/17・iPad Air の Simulator・横向き 1180x820): WebView の見える範囲は (0,126 1180x210) で下端 336、「送信」(16,339) はその 3pt 下 = 見える範囲の外(XCUITest の木では ⚠️scroll-leftover)。Pro は寸法が違い端に残ったので寄せて押せた(Air だけ赤の差はこの 3pt)。キーボードを閉じれば WebView が伸びて届くが、WKWebView の欄は外側のタップでも Enter でも焦点を失わず閉じない(DSL で両機 2/2)。iPad のキーボードの右下に閉じるキーがあるが、XCUITest ブリッジはキーボードの部分木をキーごと木から落とす(`BridgeRouter+Snapshot.gather`)= 押す口が無い
- 直した(11/17): 閉じるタップの点が戻るボタンの当たり判定の余白(枠の 1pt 右・12pt 下で戻るが押されホームへ遷移 = MCP の ft_hide_keyboard で再現)に落ちていた → ボタン類(`KeyboardDismissPoint.slopControlTypes`)の周りの余白(`controlHitSlop`)の外の空きを先に選び、無ければ OS の入力補助バーの Done、それも無ければ余白の中の空き、最後に Enter。点は (172,78) へ移り画面は変わらない
- 直した(12/28・ブリッジ版 418): inapp-boost モードは in-app ブリッジが Web の欄を resign して閉じる(縦向きの iPad Pro・iPad Air で確認。横向きは未確認)。残りは xcuitest モードと MCP
- 決定(11/17 ユーザー・DR-187): 据え置き。iPad のキーボードの閉じるキーを押す口はブリッジに足さない(版上げ・全端末のランナーの作り直し・キーの見分け方の実測に対し、影響は横向きの iPad の WebView だけで縦向きで避けられる)。見直すのは横向きの iPad の WebView の利用者から要望が出たとき

### OI-219 Google マップ Android の経路一覧のコーパスで、採取時の検知(overlay 3・misses 1・sliver 2・clippedByContainer 1)を1件ずつ確かめていない
- 状態: 推測
- 確認: コミット未記録(2026-11-25)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない(コーパスの基準値の中身の確認だけ)
- 優先度: 低 — 観測した害は無い

出典: Google マップ Android の公共交通の経路一覧(コーパス `and-maps_transit_results`・11/12)。採取時の値を基準値にしただけで、1件ずつ真陽性かを確かめていない
- 解消した部分(2026-11-25 に確認): 経路カードを直前の横カルーセルの外と読む取り違え。今のブリッジ(keptDepth あり)で同じ画面(東京駅 → 新宿駅の経路)を撮ると、カルーセル `#query_options_filter_carousel` は depth 22・keptDepth 4、経路カード(clickable「14 分」)は depth 23・keptDepth 3 = カルーセルの部分木に居ない → `isOutsideContainer` は keptDepth の門(11/18 c516bddf6)で送り残しと読まない。コーパスの木は keptDepth を持たない古い採取なので、コーパスの上ではまだ取り違える
- 次の一手: この画面を今のブリッジで撮り直してコーパスを差し替え、overlay 3 件の覆いをスクリーンショットで確かめる(差し替えは `SweepHarnessTests` の基準値の変化を1件ずつ見てから)

### OI-202 iOS の CMP 検索バーの value の説明文を中身と読む注記・Duo の形・MCP の文言・SE3 の in-app ブリッジが供給から落ちるほか
- 状態: 再現済み
- 確認: コミット未記録(2026-11-10)
- 属性: 据え置き・費用に見合わない
- 運用: ③M4Max では合否に響く(下の 11/17)・ほかの機械と④〜⑧は合否に響かない(文言・MCP だけ・Duo だけ)⑨再実行で吸収(供給から落ちた台のぶんは残りの台が回す)
- 優先度: 低 — 文言・MCP・Duo の形

出典: `_work/explore-20261109b/findings-*.md`(42周目・11/9)。③iOS の CMP 検索バーで、value の説明文(「検索候補は次のとおりです」)を中身と読んで type の注記が「already held … Call clearInput first」と言う(amax F4)④Flutter の iOS で検索画面に置き換わった欄の clearInput の失敗文がキーボードのせいと言い、Back の 9pt 下を叩く(amax F6)⑤向きの戻しに失敗して再キューされた Simulator が以後「開始時の向き = 横」を戻し先にし続ける(amax F10・1回)⑥iPhone Duo: `rotateTo(.landscape)` が常に 422 で文言が事実と合わない(duo F1)・開いた状態で XCUITest の払いが動かない(duo F3・xcuitest モードと MCP)・`ft_fold degrees` が送る前の状態を言う(duo F6)・開いた状態で value が入力を映さない欄への打ち直しが二重に入る(duo F7)⑦hideKeyboard の文が inputAccessoryView の窓を「toast」と呼ぶ(im4 F4。in-app ブリッジの文)・横向きの replace に「キーボードを閉じた」が2回並ぶ(phys F4)⑧MCP: snapshotAfter 無しの ft_type の後の ft_clear_input が「unchanged」と言う(alocal F2)・容器の ref への ft_clear_input が「別の欄も消えた」と言う(alocal F4)⑨iPhone SE3 の inapp-boost で in-app ブリッジが応答せず供給から落ち、文がケーブル・iproxy に帰属する(phys F5 14回中4回。XCUITest は答え in-app の iproxy も生きていた)
- 11/17(回帰): ③の形が E2EX-CMP の「検索バーで検索できること」S0030・S0040 を **M4Max でだけ**赤にする(`clearInput "#field_search"` が「12 character(s) still there」・`type(replace)` が「value remained: 検索候補は次のとおりです」)。M4Max の2台で一斉に回し直して 4/8 赤・手元の8台で 32/32 緑。11/9 の回帰でも M4Max でだけ同じ2本が赤。M4Max で欄の値が説明文になる理由(Simulator の設定か SUT のビルドの違いか)は未測定
- 測った(2026-11-25): M4Max では今も S0030・S0040 が赤(`clearInput` が「12 character(s) still there」・`type(replace)`)。**M4Max でビルドした SUT(FTE2EX.app)を手元の 8 台へ入れて回すと 4/4 緑** = SUT のビルドの違いではない。Simulator の言語(`ja-JP, en-JP`・`ja_JP`)とランタイム(iOS 27.2 24B8117)も手元と同じ。測った中で違うのはホストの macOS(M4Max 26.7.3・手元 27.2.1)だけ = 原因の候補(確かめていない。M4Max の macOS を上げたら回し直す)
- 実機(2026-11-25): iPhone SE3(iOS 26.6.2・手元の Mac に USB)へ実機用にビルドした E2EX-CMP を入れ、「検索バーで検索できること」4本を inapp-boost・xcuitest の両モードで回して 4/4・4/4 緑 = 実機では起きない。緑の Simulator のホストは全部 macOS 27.2.1(手元・M1Ultra・M1Max)、赤は 26.7.3 の M4Max だけ = ホストの macOS の候補と食い違う事実は無い
- 再発(2026-12-13・探索 r3 im4): ③の形 — M4Max iPhone 18 Pro(iOS 27.2)-01・inapp-boost・E2EX-CMP の検索バーへ `type("#field_search","ap")` の後の `type("#field_search","r")` が `type-consumed-by-app` +「the field already held "検索候補は次のとおりです"; type appends … Call clearInput first」(欄は "ap"・結果 `search=apr` で緑・1/1・run-20261213-040501-83babc70)

### OI-209 this* だけのシナリオがステップ0件で赤(1回)・複数行の欄の書き直しで値が壊れた(1回)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・費用に見合わない
- 運用: ①再実行で吸収(4回中1回)④赤で気づく(1回だけ)
- 優先度: 低 — どちらも1回だけの赤

出典: `_work/explore-20261109i/findings-*.md`(48周目・11/9)。①`this*` だけのシナリオが 28ms でステップ0件・失敗文なしの赤(ilocal F1 4回中1回。結果 JSON は passed:false・steps 0・workerAnomalies なし・クラッシュ報告なし。回し直すと緑) ④「a b」の複数行の欄への type(replace) が「could not empty the field」で赤になり値が「 b」に壊れた(duo F3 1回の連鎖だけ・新しい状態からは 0/5)
- 据え置きの理由: 原因は材料不足(①の結果 JSON にステップも異常も無い・④は新しい状態から 0/5)

### OI-207 MCP の ft_status が返らない(1回)・ft_batch の引数
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・費用に見合わない
- 運用: ②③合否に響かない(MCP だけ)
- 優先度: 低 — MCP か文言

出典: `_work/explore-20261109g/findings-*.md`(46周目・11/9)。②MCP の `ft_status` が -01 で 60 秒以上・-02 で 90 秒以上返らず記録にも残らなかった(duo F4 1/1。同じ時刻に自分の run が -01 のブリッジを起動中)③MCP の `ft_batch` が結合文字・異体字セレクタで始まる引数(`'́x'`・`'️'`)を引用符の文字列として読めずに断る(duo F3)④正規表現が不正なとき・空のときの DSL の赤に理由の行が付かない(ilocal F3)
- 据え置きの理由: ②原因は材料不足(46周目に1回・48周目に MCP の ft_status {udid: -01} が 193.6 秒返らず、その間に MCP サーバ自身が -01 の XCUITest ブリッジを起こしていた = duo F5。失敗文は「tried 0s ago」で理由の本文が空)③MCP の ft_batch の引数の字句解析だけの形(④は 11/25 の 94d0ed48c で直した)

### OI-192 端に着いて動かなかった探索の失敗文が、従っても赤になる scrollFrame を勧める
- 状態: 再現済み
- 確認: コミット未記録(2026-11-07)
- 属性: 据え置き・費用に見合わない
- 運用: ④合否に響かない
- 優先度: 低 — 文言だけで合否は正しい

出典: `_work/explore-20261107e/findings-*.md`(34周目・11/7)。④端に着いて何も動かなかった探索(反転チャットの最下端から下へ・RN と SwiftUI)の見つからない失敗が「withScrollDown(scrollFrame: "#list_chat") { } で包め」と勧めるが、従っても同じく赤(im4 F1・RN 3/3・SwiftUI 2/2。`StepExecutor+ScrollSearch.swift` の scrollFrameHint は全画面の払いが候補の容器の中から撃たれたかを見ていない = 出し分けるには払いの始点と候補の容器の枠が要る)
- 据え置きの理由(11/8): 全画面の払いの始点はブリッジが決めてホストは知らない。端に着いて何も動かなかった回は、払いが容器の中に落ちても外に落ちても同じく動かないので、木の材料では案内を出し分けられない(案内のためにブリッジの応答を変えるのは見合わない)
- 追記(探索 2026-12-04): 近縁(探索 2026-12-04): r2-aultra の E2E-CMP 横向き + 大きな文字で、失敗文が既に払っている `#list_rows` を scrollFrame に勧める(OI-161 ①の追記と同じ 1/1)。
- 再発(2026-12-09・探索 r2 imax・新しい材料): 横向きの低い一覧・グリッドを maxSwipes まで払った `tap(…, scroll: .down)` の失敗文が、払っていた容器そのもの(`#list_rows` / `#grid_main`)を「withScrollDown(scrollFrame: …) { } で包んで全画面ではなくその中を探せ」と勧める。E2E-CMP / E2E-Flutter / E2E-RN / E2EX-Flutter で 4/4(M1Max -02・run 6・11・13・15)。結果 JSON の trace `scroll-search-end.container` = 名指した容器の枠(CMP `78,186 718x48` = `#list_rows` 等)。12/08 の直し `excludingSwept`(`StepExecutor+ScrollSearch.swift:1812`)が除くのは `scrollSearchOnlyAreaSwept`(画面に容器が 1 つのとき)だけで、カルーセルと同居して容器推定で選んだ容器を払った形は除かれない(コードを読んだ推測)

### OI-194 RN の iOS の数字キーへの doubleTap が1回しか届かない
- 状態: 再現済み
- 確認: コミット未記録(2026-11-07)
- 属性: 据え置き・費用に見合わない
- 運用: ④再実行で吸収(後続の検証が赤にする)
- 優先度: 低 — 後続が赤にする届かない操作

出典: `_work/explore-20261107g/findings-*.md`(36周目・11/7)。④RN の iOS の数字キーへの `doubleTap` が ✅(fell back to XCUITest)なのにアプリに届くのが 1 回だけのことがある(im4 F2・4/7。SwiftUI・Flutter は 3/3 で 2 回届く。単発の tap は 6/6 で届く)
- 据え置きの理由(11/8): XCUITest の doubleTap(2回のタッチの間隔が短い)を RN の Pressable が2回目の押下と扱わないのか、タッチが1回しか届いていないのかは、SUT を変えずに分ける材料が無い

### OI-204 MCP の ft_type(replace:) の断りの文言(back の文言は直した)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない(MCP だけの文言)
- 優先度: 低 — MCP だけの形

出典: `_work/explore-20261109c/findings-*.md`(43周目・11/9)。**据え置き**: ②(4ab99964c で直した = 直前の木を覚えているとき「back closed the soft keyboard; the screen did not go back」と注記する)MCP の Android の `ft_navigate back` はキーボードを閉じただけでも「back sent.」とだけ返す(alocal F1 4/4。当時 `BackEffect` を呼ぶのは DSL だけ)③MCP の `ft_type(replace:)` の「消え残り」の 422 は、fmAndVision が無ければ確かめた事実の無い断りのまま(ilocal F1。`ft_clear_input` と同じ扱い = 既定で OCR を使わない決定)

### OI-168 settle: false の flick の直後のワイルドカードの tap が寄せの後に見失う
- 状態: 再現済み
- 確認: a5e87ce1(2026-11-04)
- 属性: 据え置き・費用に見合わない
- 運用: ⑦回避可 — 既定の経路ではない(`settle: false` を使わなければ出ない)
- 優先度: 低 — ⑦は既定の経路ではない

出典: `_work/explore-20261104b/findings-*.md`(10周目・11/4)。⑦`settle: false` の flick の直後のワイルドカードの tap が、寄せの後に見失って赤(im4 F6)。原因(11/7): flick が返った 7ms 後の慣性の残る木で対象を決め、寄せの後に対象が縁の外へ出た(`settle: false` の既定でない経路なので据え置き)

### OI-155 ft_batch の途中で別アプリが前面へ来た後の tap を ok と言い、前面を離れたことを言わずアプリの古い木を返す
- 状態: 再現済み
- 確認: コミット未記録(2026-11-03)
- 属性: 据え置き・費用に見合わない
- 運用: 要注意 — MCP の ft_batch だけでシナリオの実行には響かない。別アプリが前面へ来うる列は ft_batch で通さず、1手ずつ画面を確かめる
- 優先度: 低 — MCP の ft_batch だけ・直さないと決めた

出典: `_work/explore-20261103a/findings-*.md`(6周目・11/3)。冷えた状態から起動した設定アプリが手の開始から 3.8〜4.2 秒後に前面へ来た回で 7/7(MCP。2.2 秒後なら 422 で止まる 9/10 = batch F2)。各行の警告は「画面が変わらなかった」だけで、結論は「All 5 step(s) ran」。別アプリの起動後 1〜2 秒は `/appstate` が元のアプリを前面と答え続ける(検出の限界)
- 据え置きの理由(ユーザー決定 11/6): 待ちを足すと根拠の無い秒数を置くことになり、どの読みなら追いつくかも測っていない。飲まれた tap の警告(「another app had already come to the front」)で足りるとする

### OI-907 xcuitest モードの `type(…, replace: true)` が1回 5.2〜5.8 秒かかる(`replace: false` の `type` は約 1.8 秒・実機 iPhone SE3)
- 状態: 経路確定
- 確認: 7f85a590d(2026-12-26)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — 結果は正しい・時間だけ
- 優先度: 低 — 時間
- 費用: 軽 — 消した直後の木で枠が動いていたら1回読み直す。得は1回 約 0.3 秒

出典: 探索的テスト(2026-12-21・版 277728cb7・`_work/explore-20261221/`)の r2 pios F2
- 観測(実機 iPhone SE3・xcuitest・MCP 8/8・DSL 2/2): 結果 JSON の所要 5476 ms・5800 ms
- 原因の観測: 未観測
- 次の一手(2026-12-23): 遅いのは消去でなく、ブリッジの stale-ref の断りでステップを最初からやり直した分(2/2 で注記 `stale-ref-retried`)。断りの理由を trace に残したので、SE3 で1回回して読む
- 原因の観測(2026-12-26・実機 SE3・`FT_BRIDGE_TRACE`): 打った直後と消した直後だけ、画面の位置が一瞬戻る(欄の y が 173 → 272.5 → 173)。前の値が1文字のときは戻っている間の木を読んで `/type` を送り、ランナーが「同じ所に居ない」と断って最初からやり直す(1文字 8/9・5文字以上 0/3)。やり直しは約 0.3 秒で、今の所要は 3.9〜4.4 秒(値が長いときは約 2.6 秒)
- 検証の所要(2026-12-26): 実機で4回・約 10 分
- 判断(2026-12-26): 直すには消した直後に木を毎回読み直して枠を比べることになり、得の約 0.3 秒が読み直し1回で相殺される
- 見直す条件: 画面の位置が戻る間を、読みを足さずに知る手段(ブリッジの応答に枠を載せる等)が入ったとき

### OI-1017 Compose の iOS(xcuitest モード)の横向きで、`scrollFrame:` に指定した低い一覧を探索が「自分ではスクロールしない」と読み、画面全体の容器へ差し替えて、ある行を見つけられず赤になる
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 既定の inapp-boost モードでは届く。xcuitest モードでは同じ枠への `scrollDown(scrollFrame:)` は動く
- 優先度: 低 — 赤になる側。既定でないモードの横向きだけ
- 費用: 重 — 見込み・不確か: 低い一覧で1回のスワイプの動く量を増やす必要がある

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r1 iultra F3 と追記
- 観測: E2EY-CMP「引き伸ばせるシート」・横向き・全開。`scrollTo("#queue_row_05", direction: .down, scrollFrame: "#list_queue")` が「scrollFrame (117,338 640x44) does not scroll itself and sits inside a scroll container … searched inside the container [1] instead」「nothing moved at all」で赤(MCP 3/3・ios-xcuitest の DSL 2/2)。`containerInference: false` でも同じ(1/1)
- 対照: 同じ状態の `scrollDown(scrollFrame: "#list_queue")` は一覧が動く(MCP・DSL)。縦向きの同じ探索は届く(1/1)。inapp-boost の DSL は 2/2 で届く
- 原因の観測: 差し替えは失敗文、指定した枠が自分で動くことは `scrollDown` で確認。差し替えは `ScrollFrameResolution.enclosingScrollable`。低い窓で「中身が枠の外へ続く」と言う証拠が3つとも立たなかった、という部分は推測
- 次の一手: 低い一覧で1回のスワイプの動く量を増やせる見込みが立ったら着手する。判定(3つの証拠)は緩めない(行を `scrollFrame:` に書いた画面で差し替えが要る)
- 見送った案: 差し替え先が動かなかったら指定した枠でスワイプし直す(2026-12-28 に試作して取り下げ)。44pt の一覧は1回のスワイプで約4pt しか動かず(実測 338 → 334、5回で 321)、`maxSwipes: 20` でも約280pt 先の行には届かない = 赤の理由の文が変わるだけ
- 見直す条件: 低い一覧で1回のスワイプの動く量を増やせる見込みが立ったとき・既定の inapp-boost モードで出たとき

### OI-1026 右から左へ読む言語(アラビア語)の Android で、`scrollToRightEdge` / `scrollToLeftEdge` が ViewPager2 を1ページも動かさないまま「端に着いた」として ✅ になる
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・費用に見合わない
- 運用: 要注意 — 注記つきの ✅ のまま動かない。`swipe` でページを移す形は未確認なので、移った先を必ず検証する
- 優先度: 中 — 注記つきの誤った ✅。移った先を検証すれば赤になる。右から左の言語で、汎用の前後しか申告しない容器だけ
- 費用: 重 — 汎用の前後(backward / forward)と左右の対応は言語の向きで逆になり、容器ごとに確かめる必要がある

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r3 aultra F1
- 観測(2026-12-28・M1Ultra の Pixel 10 Pro(Android 17)・E2EX-Android「ページャ」・アプリの言語 ar-EG): ページ 0 の `scrollToLeftEdge` とページ 4 の `scrollToRightEdge` が、スワイプ 0 本で ✅・ページはそのまま(各1回・run 20261228-100234Z-bac723b2。後の版でも 2/2・run 20261228-112612Z-7fded46a)。注記は「スワイプを送らず申告だけで端とした」と言うが、言語の向きが原因とは言わない
- 原因の観測: ViewPager2 は左右でなく汎用の backward / forward だけを申告する。右から左の言語では前後と左右の対応が逆になるのに、端の判定は左から右の対応で読む
- 次の一手: ブリッジが窓の読む向き(`layoutDirection`)を申告し、汎用の申告を読む側で左右を入れ替える。同じ画面の Compose(向きつきの申告)と左から右の言語を対照にする
- 見直す条件: 利用者のアプリが右から左の言語で赤か誤った ✅ になったとき・ブリッジが読む向きを申告するようになったとき

### OI-1029 行の下に敷かれて隠れた部品(スワイプで出るボタン)を、相対セレクタの基準に選ぶ
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 基準を `#id` か、見えている文字で書く
- 優先度: 低 — 隠れた部品を基準に書いたときだけ
- 費用: 重 — 基準を選ぶ段は通常のセレクタと共有で、隠れた部品を外すと他の書き方の指す先が変わる

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r3 imax F5 の残り
- 観測: E2EY-RN「スワイプの操作」で、基準「アーカイブ」が、スワイプしていない1行目の行の下のボタンを選ぶ。候補の側(隣に選ぶ物)は 2026-12-28 に直した
- 確認(2026-12-28・直した版): E2EY-RN で3行目を払った後の `tap("アーカイブ:right")` も同じ理由で赤(1/1)。`tap("アーカイブ")` は正しい
- 見直す条件: 利用者のシナリオで隠れた部品が基準に選ばれたとき

### OI-682 SwiftUI の iOS の横向きで、ナビゲーションバーの下に入った欄への `type` / `tap` が断られて赤になる(対処文に従えば通るが、欄をバーの下へ送り込む動きは残る)
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 前の手に `scrollUp()` か `hideKeyboard()` のどちらか一方を書く(各 1/1)。両方を書くときは次の手に `scroll: .down` を付ける(1/1)
- 優先度: 低 — 赤になる側で、失敗文が対処を案内する
- 費用: 重 — 欄を画面の縁のバーの外で止める動きの直し。SwiftUI の画面は手前かどうかの情報を持たない

出典: 探索的テスト(2026-12-09)の r1 iultra F2。残りの形は 2026-12-30 の r2 iultra
- 観測(2026-12-30・M1Ultra の iPhone 18 Pro(iOS 27.3)・E2EX-iOS「入力の種類」・横向き): inapp-boost の `type("#field_bottom", "zz", scroll: .down)` → `type("#field_auto", "Ja")` が赤 2/2。xcuitest モードは `#field_auto`・`#field_multiline`(打ち足し・置き換え)の 3 本が赤
- 直した範囲: 対処文。`#入力の種類 is a fixed bar, so scroll the list before this step (scrollUp()) …; if the soft keyboard is up, close it first (hideKeyboard())` と案内し、従うと通る(inapp-boost は上の各 1/1・xcuitest は両方を挟んで 2/2)
- 残る形: ①案内の2つを書いてある順に両方行うと、欄が画面の外へ出て `cannot resolve the locator` の赤(1/1。その文の案内 `scroll: .down` を足せば通る)②`scroll: .up` を付けた手は「The search never moved the content」で赤(3/3)
- 原因の観測: 欄の中心がバーの下に入り、当たり判定がバーを答える。払いが欄を行き過ぎることと、対象が最初から画面の一覧に居ると探索が「見つかった」で終わることによる
- 試して外した直し(2026-12-15): ブリッジが答える相手を「枠が中心を含む要素」に絞ると、断っていた形が押す形に変わり、文字が別の欄へ入った
- 近い記録: 実機 iPhone SE3 の縦向きで同じ断りが 1/1(2026-12-28)。横向きの FAB の画面でも、バーの下の行への対処が逆向きだった(2026-12-30 の r1 im4・対処文の直しの前)
- 検証の所要(2026-12-30): 約 10 分
- 見直す条件: 縁のバーの前後を SwiftUI の画面から決められるようになったとき

### OI-1047 `withScrollDown(scrollFrame:)` の中の `select` が、対象が枠の外に見えていると最初の読みで分かっていても、一覧を末尾まで送る
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — その手をブロックの外に書く(1/1 で緑)。失敗文も案内する
- 優先度: 低 — 約 12 秒の損と、動いた一覧による次の手の赤
- 費用: 重 — 見込み: 枠の中だけを探す仕様との切り分けが要る

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r1 aultra F5・r3 aultra の確認
- 観測: M1Ultra の Pixel 10 Pro(Android 17)-01・E2E-Android のスクロール画面・縦。`withScrollDown(scrollFrame: "#list_rows") { select("#txt_row_selected") }` が、払い 7 回・12.3〜12.6 秒で一覧を末尾へ送ってから空の要素を返す(2/2)
- 直した範囲(2026-12-30): 失敗文。「matches and is on the screen, but outside the scrollFrame」と言い、ブロックの外か `scroll: .noScroll` を案内する
- 原因の観測: 足跡は最初の読みから最後まで `only outside scrollFrame`。枠の外を一致に数えないのは意図した仕様
- 見直す条件: 一覧が動いたことで利用者のシナリオが赤になった実例が出たとき

### OI-1050 Android の設定アプリの検索画面が前にあると、`launchApp("com.android.settings")` が毎回約 12 秒かかり、まれに「前面に来ない」で赤になる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 検索画面を `back()` で閉じてから起動する(未確認)
- 優先度: 低 — 時間の損と、まれな赤。設定アプリの検索だけ
- 費用: 重 — 前に居座る相手を、最初の待ちを使い切る前に見分ける材料が要る

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r2 amax F5
- 観測: M1Max の Pixel 10 Pro(Android 17)-01・-03・MCP の `ft_launch`。`#search_action_bar` を押した後の起動が 11.7〜12.1 秒(9/9)。別に1回だけ 20.8 秒で「the app never came to the foreground」の赤。検索を開いていなければ 1.5〜1.9 秒
- 原因の観測(一部): 検索は別のアプリの画面で、設定を起動し直しても約 11 秒前面に残る(1/1)。ブリッジは最初の前面待ちを使い切ってから、居座る相手を止めて起動し直す。赤になった回の理由は未観測
- 見直す条件: 利用者のアプリで、別アプリの画面が居座って同じ待ちが出たとき

### OI-1051 リモートの run(`run --runner` / `api run --runner`)を供給中に Ctrl-C で止めると、手元の終了コードが 130 でなく 15 になる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — 文と run.json の `interrupted: true` は中断を正しく言う。CI では 15 も中断として扱う
- 優先度: 低 — 終了コードの値だけ
- 費用: 軽 — 見込み: 自分が受けた中断なら、ssh の終了コードを 130 に読み替える

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r2 amax「対象外の記録」・r2 imax
- 観測: 供給中の SIGINT で 3/3(`run` 2・`api run` 1・M1Max)。ほかに `run --runner` で 1/1
- 直した範囲(2026-12-30): 待ち行列の中の中断は 130(`--runner` 1/1・手元 2/2)。供給中のリモートの run は、その後の版で回していない
- 原因の観測: 未確認(ssh の終了コードをそのまま返しているという読みは推測)
- 見直す条件: 終了コードで中断を見分ける CI の実例が出たとき。利用者向けの文書に 130 と書く範囲を広げるとき

### OI-1065 Android の横向きの Compose で、置き換えの前の「消す」段が、欄が画面から消えた回に 4 秒待ってからキーボードを閉じて読む
- 状態: 経路確定
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — 時間の損だけ。続けて打つ前に `hideKeyboard()` を書いても、押すとまた出るので変わらない
- 優先度: 低 — 横向きの Compose の置き換えだけ
- 費用: 重 — 早く閉じると、少し遅れて読める普通の欄のキーボードまで閉じる

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r3 pand「直しの確認」「対象外の記録」とコードの読み
- 観測: 実機 Pixel 4a・3a・E2E-CMP。置き換えは正しく通る(29/29)が、キーボードを出したまま2回続けると 9〜21 秒かかる(両機が同じ MCP を分け合った時の目安)
- 原因(コードの読み): キーボードを閉じて空かを読む処理は、消去の期限(4 秒)が尽きた時にだけ動く
- 見直す条件: 横向きの入力の所要が利用者の実害になったとき。まだ1度も書いていない間の処理(0.7 秒で閉じる)が安全に働くと分かれば、同じ決め方を使えるかを見る

### OI-1070 iOS の xcuitest モードで、横の送りが慣性で行を飛び越し、横の探索に 16〜21 秒かかる・隠れるバーの真裏で止まった行への `tap` が飲まれる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 既定の inapp-boost で回す(同じ手順は緑)
- 優先度: 低 — 既定でないモード
- 費用: 重 — 払いの距離と慣性の作り直し

出典: 直しのデバイスでの確認(2026-12-30・`_work/explore-20261230/`)の verify-iultra
- 観測: E2E-iOS の `scrollRight` 1本で `#tag_03` を飛び越す。E2EY-iOS の枠なしの横の探索は 15.8〜21.4 秒で緑(注記 found by sweeping back)。E2EY-iOS「スクロールで隠れるバー」の `tap("#row_h_12", scroll: .down)` は行がバーの真裏で止まり、注記でバーを名指しして次の検証が赤(2/2)
- 原因の観測: バーの裏かどうかの問い合わせは in-app ブリッジだけが答えられる。慣性の分は XCUITest の払いに含まれる
- 見直す条件: xcuitest モードを主に使う利用者の実例が出たとき

### OI-1071 Android の横向きの低い一覧(窓の高さ 104〜158px)で、1本の払いが 54〜80px しか進まず、離れた行に 40 本でも届かず赤になる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — `maxSwipes:` を増やす(失敗文の案内どおり)か、縦向きで探す
- 優先度: 低 — 赤になる側・低い窓だけ
- 費用: 中 — 1本の距離は飛び越しを防ぐために窓の高さから決めている

出典: 直しのデバイスでの確認(2026-12-30・`_work/explore-20261230/`)の verify-aultra
- 観測: M1Ultra の Pixel 10 Pro・横向きの E2E の CMP / View / RN「スクロール」。`tap("#row_40", scroll: .down, maxSwipes: 40)` が 75〜82 秒で赤(各 1/1・MCP)。失敗文は「まだ動いていた・maxSwipes を増やす」で事実どおり
- 見直す条件: 縦向きや普通の高さの一覧で同じ赤が出たとき

### OI-1078 Android のアプリの WebView の数値の欄に数字でない文字を `type` すると 500 の赤になり、Chrome では注記つきの ✅ になる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 数値の欄には数字を入れる
- 優先度: 低 — 赤になる側・合否の割れ
- 費用: 中 — ブリッジの構造化した返事と版上げ

出典: 直しのデバイスでの確認(2026-12-30・`_work/explore-20261230/`)の verify-alocal の M r4
- 観測: E2EZ「同行する人数」へ `"abc"`。Chrome は「the page's field does not hold the typed text」の注記つきで緑、アプリの WebView は 500
- 揃えるなら Chrome 側(成功と注記)。それには、欄が文字を捨てたことをブリッジが返す必要がある
- 見直す条件: 書式で文字を落とす欄で、利用者の実例が出たとき

### 据え置きの理由: アプリの作り

### OI-1006 Compose Multiplatform の iOS アプリで、WebView を出している画面が、まれにアプリごと落ちる(Compose の中の EXC_BAD_ACCESS)
- 状態: 再現済み
- 確認: ca96341a5(2026-12-28)
- 属性: 据え置き・アプリの作り
- 運用: 再実行で通る。失敗文はクラッシュと .ips の場所を言う
- 優先度: 低 — まれ・赤(誤った緑にはならない)
- 費用: 不明 — Compose Multiplatform 側の直しが要る

出典: E2EZ-CMP(2026-12-27・28)
- 観測: M1Max の iPhone 18 Pro(iOS 27.3)・Compose Multiplatform 1.12.1・inapp-boost。55本の通し2回で 3件。3件とも起動から約 11.6 秒後・番地 0x8。他の殻(SwiftUI・Flutter・RN)では 0件
- 再発: 2026-12-29 の E2EZ の回帰(手元の iPhone 18 Pro・57本×1回)で 1件。同じスタック・同じ番地
- 原因の観測: スタックは `InteropWrappingView` の `actualAccessibilityContainer` ← `accessibilityContainer` ← UIAccessibility ← WebKit `applyAccessibilityFrameScreenPosition`。fleetest のコードは載っていない。Compose が何を失っているかは見ていない
- 見直す条件: Compose Multiplatform の版を上げたとき(出なくなれば消す)・利用者のアプリで繰り返し出たとき

### OI-466 iOS の React Native の `@react-native-community/slider` に `setSliderValue` が両モードで効かない(部品が外側の箱を値の無いアクセシビリティの要素にして、中のスライダーを隠す)
- 状態: 再現済み
- 確認: 9fcdc0156(2026-12-01)
- 属性: 据え置き・アプリの作り
- 運用: 回避可 — 値は画面の表示で確かめ、動かす場面を外す(known_caveats と gestures の注意点に行がある)
- 優先度: 低 — RN のこの部品を使う場面だけ・何も押さずに赤(黙らない)

出典: シナリオ作成の評価 13回目(2026-12-01・`_work/scen-eval-20261201/`)の r3_e2ex_rn_ios。再測定は `_work/oi-measure-20261201/oi466/`・`oi466b/`
- 観測: E2EX-RN の `#range_slider_min` は inapp-boost・xcuitest のどちらの木でも `other`・値なしで、`the slider stopped at an unreadable value … nothing was tapped` で失敗する。
  自前の adjustable の View(E2E-RN)は両モードで通る
- 原因(2026-12-01・観測済み・lldb でビュー階層を採った): testID の付いた `RNCSliderComponentView` が `isAccessibilityElement=1`・traits 0・値なしの要素で、
  子の `RNCSlider`(UISlider・値 `20%`・adjustable)を隠す。同じ画面の RN の普通の箱(`#range_slider`)は要素ではない。この形では VoiceOver も外側の箱に止まり、調整できない
- 据え置きの理由: 部品の作りが原因で、人が支援技術で操作できない形。ツールが中を読みに行くと in-app だけ通り、作成時(XCUITest)と割れる(作成時に失敗して本番で通る形 = この項目の最初の訴えに戻る)。値を読めないまま帯を押すと確かめられないので、何も押さずに赤のままにする

### OI-441 iPhone SE3(実機・xcuitest)の横向きで、type の後の `tap("#btn_input_submit", scroll: .down)` が「not in the tree (moved 0 of 375)」で赤(縦向きは緑)
- 状態: 再現済み
- 確認: cec0cba12(2026-11-29)
- 属性: 据え置き・アプリの作り
- 運用: 回避可 — 縦向きで回す(縦は 2/2 緑)。横向きで届く書き方は確かめていない
- 優先度: 低 — 実機の横向きの1回・SUT の配置の可能性がある

出典: 探索的テスト(2026-11-29 の4周目・版 cec0cba12・`_work/explore-20261129/`)の r4-phys F4
- 観測: SE3 の E2E-CMP(ios-device・xcuitest)で launch → `rotateTo(.landscape)` → `#nav_input` → `#field_single` → `type "abc"`(「closed the keyboard by tapping (41, 83) above the keyboard … the target was not on the screen while the keyboard was up」の注記つきで緑)→ `tap("#btn_input_submit", scroll: .down)` が「element not found after 4 scroll(s) (nothing moved at all during the search …) [… swipe inside the only scroll area (0,0 667x375): nothing moved]」で赤(1/1)。MCP の横向きの木には `#btn_input_submit` が無い(`field_multiline`・タブ3つまで)
- 材料不足: scrollView (0,0 667x375) が払いで動かない理由(キーボードを閉じた後の木・払いの座標は採っていない)。SUT の横向きの配置(画面の外のボタンが木に載らない)か、ツール側かは分けられていない
- 次の一手: 同じ手順でキーボードを閉じた後の木と払いの座標を採る
- 関係: OI-146(RN の iOS の横向き)・OI-161 と同じ系統か(未確認)
- 検証の所要: 項目ごとの時間は所見に無い(4周目 = 約55分の探索の中で測った)
- 測定(2026-11-30 未明・SE3 の実機・E2E-CMP の ios-device・同じ手順で type の後に `hideKeyboard()` で閉じてから木と絵を採った): 横向き(667x375)の絵では、入力欄 `#field_single`(y 256)の下のパスワード欄と送信ボタンが下のタブ(y 327〜)の裏に隠れて見えず、木にも `#btn_input_submit` が無い。探索は画面に1つだけの払える領域(0,0 667x375)の中を払っても何も動かなかった = この画面は横向きの SE3 で送れない配置で、人が触っても送信ボタンへ届かない。赤は事実どおり(ツールの誤りではない)。OI-427 と同じく SUT の横向きの配置の形。据え置き(SUT の入力画面を送れる配置に直すときに見直す)。検証の所要: 約 8 分
- 再発(2026-12-30・版 5a8d29205+未コミット・r1 pios・実機 iPhone SE3): E2E-CMP の横向きで、`type` の後の `type("#field_password", …, scroll: .down)` が「not in the tree (moved 0 of 375)」で赤(1/1)。今回は inapp-boost

### OI-427 iOS(SwiftUI)の横向きで、縦の一覧の容器(`table`・`#list_rows`)が木から消え、`scrollDown(scrollFrame: ".table")` が「matched nothing」
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 据え置き・アプリの作り
- 運用: 回避可 — 横向きでは枠なしで送るか、行を `scroll:` で探す(縦向きでは同じ書き方が緑)
- 優先度: 低 — 撃たずに赤(黙らない)・SUT の木の側の可能性がある

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r1-ilocal F4・r2-iultra の確認
- 観測: E2E-iOS のスクロール画面で `rotateTo(.landscape)` の後の `scrollDown(scrollFrame: ".table")` が notes `scroll-frame-missing` + `xcuitest-tree-no-match` で赤(手元 Sim -05・1/1)。縦向きでは同じセレクタが `scroll-frame-resolved-via-xcuitest-tree` で緑(3/3)。横向きの `ft_snapshot` とブリッジの `GET /snapshot` にも `table` 型・`#list_rows` が出ない(scrollView のカルーセルだけ・行は `clickable` で並ぶ)= in-app と XCUITest の木は揃っている。r2-iultra: 同じ画面の横向きの `scrollTo("#row_05")`(先に `#row_40` まで送った後)が nothing moved で、案内は `scrollFrame:"#carousel_tags"`(横のカルーセルを縦の容器と読む取り違えの疑い。その取り違えは df848b2b8 で直した)
- 材料不足: 横向きで容器が木から消える理由(SwiftUI の木の作り・一覧の高さが潰れるか)
- 次の一手: 横向きの同じ画面で、in-app の生の木(UITableView の有無・枠)とスクリーンショットを採り、一覧が描かれているのに木に無いのか、高さ 0 に潰れているのかを分ける
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 再発(4周目・版 cec0cba12・r4-imax): E2E-iOS の `.table` / `#list_rows` が横向きで「matched nothing」(M1Max・1/1)
- 測定(2026-11-30 未明・手元 -07・inapp-boost・XCUITest の `/status` で横向きを確かめてから in-app と XCUITest の木とスクリーンショットを採った): 横向き(874x402)の絵には縦の一覧が描かれていない(高さが潰れ、見えるのは上のボタン・横のカルーセル・タブだけ)。木は両ブリッジとも一覧の容器(`table` / `#list_rows`)を持たず、行 `row_01`〜`row_04` だけがカルーセルと重なる位置に残る。容器の「matched nothing」は事実どおり = ツールの誤りではなく、E2E-iOS の SwiftUI の画面の横向きの配置で一覧が潰れる形。据え置き(SUT の横向きの配置を直すときに見直す)
- 関係する観測(2026-11-30 午後・6周目の phys F2): iPhone SE3(実機)の E2E-iOS のスクロール画面を横向きにすると一覧が送れない(ft_drag でも動かず `scrollTo("#row_40")` が「nothing moved at all」)。回転の直後(木が整定する前)の木は row_01〜04 を普通の押せる要素として出す = 整定前の木を読むと押せるように見える
- 再発(2026-12-30・版 5a8d29205+未コミット・im4・M4Max): 横向きの E2E-iOS で `#list_rows` が画面の一覧から消える(r1)・高さが 0 になって赤(r3・1/1)

### OI-1062 RN の iOS で、タブを替えてから約 1.5〜2 秒の間、一覧の行への `tap` が飲まれて ✅ になる(E2EY-RN「折りたたみヘッダとタブ」)
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・アプリの作り
- 運用: 要注意 — 注記つきの ✅。タブを替えた後に `wait(2)` を置くか、押した結果を検証する
- 優先度: 低 — 人の指でも同じ間は効かないはずの形
- 費用: 重 — ツールの側に一律の待ちを足しても当たらない

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r1 im4 F2・r2 im4 の測定
- 観測: M4Max の iPhone 18 Pro(iOS 27.3)。`tap("#tab_media")` → `tap("#media_15", scroll: .down)` が inapp-boost で 8/8 効かない
- 測定: 効くかは送ってからの時間でなく、**タブを替えてからの時間**で決まる。替えた後に 1 秒待つと、inapp-boost・ios-xcuitest とも 4/4 で効く。替えて戻しただけの一覧でも 0/5。XCUITest の指・長押し・ダブルタップでも飲まれる = 合成タッチの作りの問題ではない
- 原因の観測(コードの読みと時間の一致): タブのライブラリは、替えた後の約 1.5 秒間、毎フレーム一覧へ位置を送り続ける。RN の一覧は、慣性が続いている間のタッチを自分で取る。どの事象がタッチを取ったかは直接見ていない
- 見直す条件: このライブラリを使わない RN の画面でも同じ形が出たとき
