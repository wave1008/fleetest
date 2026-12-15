# 残件(据え置き)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 先頭の属性が「据え置き」の未解決の項目(直さないと決めたもの。症状が出たら見直す) | 同じ症状を見て直したくなったとき・据え置きを見直すとき | 他の属性の項目と属性の表・書式(→ [open-issues.md](open-issues.md)) |

[open-issues.md](open-issues.md) から分けた節。書式・属性の表・項目の足し方/消し方は open-issues.md の冒頭に従う(属性の表はあちらで、このファイルの項目も数える)。

## 目次

- 据え置き

## 据え置き

### 据え置きの理由: 方針で直さない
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

### OI-225 実機の iOS(inapp-boost)で、合成タッチに、表示が変わったのに「the screen looked the same when it settled」と注記する(WebView の DOM 要素・UIKit の入力欄・SwiftUI の行)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・方針で直さない
- 運用: 合否に響かない(注記だけ・判定は緑で正しい)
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
  - 材料(コードで観測): `unchangedEarlierTaps` は tap 以外の画面を変える操作でしか空にならず(`Sources/FTCore/StepExecutor+Actions.swift:54-72`。検証は消さない・tap は残す)、scene の境でも捨てない。失敗時の絞りは「今の木の署名 == そのタップの時点の木の署名」だけ(`StepExecutor+TapDiagnosis.swift:65` `stillUnchangedEarlierTaps`)なので、A→B→A と同じ画面へ戻ると何 scene 前のタップでも残る(コードの doc 自身は「その後に画面が変わったなら挙げない」と言う)。1行目に連結する形(`earlierTapsHint` = TapDiagnosis.swift:224-232)は DR-283 の対象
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
- 関連(2026-12-07): OI-583 は同じ xcuitest の実機で、警告も無く探索の払いがダイアログを閉じて裏を押す形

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
- 据え置きの理由: 重なりは判定を足さず書き手を促す側で扱う決定(11/5)の範囲。記録は MN-108.4
- 再発(探索 2026-11-29(`_work/explore-20261129/findings-r<周>-<担当>.md`・版 5913887e4)・r2-imax F2): E2EX-RN の iOS(inapp-boost・M1Max -02)でメニューを開いたまま `tap("#field_fruit")` が ✅・注記「in-app operated the element directly, but a real touch at the centre of its frame lands on another view (RCTViewComponentView at (201, 237)) / activate did not fire -> synthetic touch …」の後、`menu=dismissed` で欄は開かない(人の操作と同じ結果)。同じ操作が SwiftUI・CMP・Flutter では「modal / popup」で赤 = 同じ画面の形で覆いの判定の答えが SUT で割れる(各1回)
- 再発(2026-11-30・手元 -06・E2EY-RN の iOS(inapp-boost)の A10 隠れるバー・1/1): 最初の画面で中心が下のバー `#bar_bottom_hiding`(押せない `other`)の中の `#row_h_11` を送らずに `tap` すると、注記「the target's centre is covered by #bar_bottom_hiding … a real touch at the centre of its frame lands on another view (RCTViewComponentView at (201, 822))」付きの ✅ で `hide=none` のまま。E2EY-iOS(SwiftUI)の同じ手順は押せて緑
- 追記(探索 2026-12-04): (関連・探索 2026-12-04): r1-iultra の E2E-Flutter の iOS(-01・`setTextSize(.accessibility)`・横向き)で `tap("#field_single", scroll: .up)` が送らずに撃ち、注記「the target's centre is covered by #tab_controls, so this may have hit #tab_controls instead」付きの ✅。実際にはタブ「コントロール」へ移り(失敗時の木の `txt_screen_title`=コントロール)、次の `type("#field_single")` が not found で赤(1/1)。`scroll:` を付けていても、タブバーの下に潜った欄を送って出さずに押す点は OI-181 の逆の形。
- 再発(2026-12-07・探索 iultra): E2EX-RN の iOS でメニューを開いたまま `tap("#field_fruit")`・`tap("#txt_fruit_result", scroll: .down)`(縦・横向き)が注記「real touch … lands on another view (RCTViewComponentView)」付きの ✅ で、実際はメニューが閉じる(`menu=dismissed`)。3/3。
- 再発(2026-12-10・探索 r2 imax F1): SwiftUI の `.swipeActions` の横向きの形 — 払ってボタンを出したままの行の本体への `tap` が「in-app operated the element directly, but a real touch … lands on another view (_UICollectionViewListSwipeActionsView …)」の注記つきの ✅ で `action=rowN:open`(人は `action=none`)。M1Max・2/2。縦の形(注記なし)も含めて DR-306 で XCUITest の本物のタッチへ回すように直した(縦は一覧にスワイプのボタンが見えていることで見分ける)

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
  - 材料: 推測(セレクタなしの消去は木の焦点の欄 `focusedEditable` を要し、押し潰されて木から外れると no-input-focus で断ると読める。消去側のコードは読んでいない)。DR-264(木に焦点の欄が無い type はキーイベントで送らない)と同じ扱いなら断るのは決まりどおりで、残るのは失敗文に対処の行が無い点(`inputFocusMissMessage` = OI-648 の文言の直しと同じ箇所)

### 据え置きの理由: 材料が無い
### OI-879 iOS の xcuitest モードで、半分のシートを開いたまま背面の一覧の行への `tap("#row_main_12", scroll: .down)` が、行を見つけられず・画面へ出せずに赤(inapp-boost の CMP・RN は同じ手順で押せる)
- 状態: 経路確定
- 確認: bac64ebd2(2026-12-15)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — 先にシートを畳む(`tap("#btn_player_collapse")`)。押していないので誤った緑ではない
- 優先度: 中 — 人には押せる行(inapp-boost の CMP・RN は横向きで押して `player=main:row_main_12`)を、xcuitest モードだけ探索で取りこぼす
- 費用: 重 — xcuitest の木にシートの申告も塗り順も無く、背面の一覧だけの容器も無い(下の原因)。払いの始点をシートの外へ寄せる材料が無い

出典: 覆いの形の表(docs/verification/overlay-search.md)の iOS の横向きの半分のシートの欄を埋める確認(2026-12-15・手元 iPhone 18 Pro(iOS 27.2)-01 と M1Ultra・E2EY の A9 引き伸ばせるシート・各 1/1)
- 観測(横向き・xcuitest): `tap("#nav_player", scroll: .down)` → `tap("#txt_mini_title")` → `textIs("sheet=half")` ✅ → `rotateTo(.landscape)` → `tap("#row_main_12", scroll: .down)` ❌。CMP「element not found after 3 scroll(s) (the scroll area reached its end …) [round 1: moved 70 of 402; round 2: moved 0 of 402]」/ Flutter「element not found after 12 scroll(s) … round 1: moved 145 of 402 … a swipe skipped past rows … the following swipes use the size of the scroll area scrollView; round 3〜: moved 175 of 290」/ RN「element not found after 7 scroll(s) (the scroll area reached its end) [moved 126・351・357・357・306 of 402]」
- 観測(縦向き・xcuitest・同じ手順から回転を抜いたもの): CMP「element not brought onto the screen after 9 scroll(s) … the target was in the tree at (0,864 402x56) with its centre outside the screen (0,0 402x874) [round 1: moved 277 of 874; round 2・3: moved 0 of 874]」/ RN は撃たずに断る(「#queue_row_04 is drawn over it … The search never moved the content」= 正しい側)/ Flutter は注記つきの ✅ でキューの行に当たった(OI-170 の形)
- 対照: inapp-boost の横向きは CMP・RN が押して `player=main:row_main_12`(✅)・Flutter は OI-716 の形で断る・SwiftUI は横向きでシートが画面全体に広がり背面が木から外れる(半分のシートの形が無い)
- 原因の観測: 観測済み — 探索の払いがシートを掴んで引き上げ、背面の一覧は動かない。足跡: 3 SUT とも最初の払いは画面全体への既定の払い(`swipe-up bridge-default screen=0,0 874x402`)で、背面の先頭の行は動かずにシートの行が増える(RN は先頭が `queue_row_20` に替わる・Flutter はその後の払いを `0,112 874x290` の中・始点 437,282 = シートの上へ切り替える)。MCP(xcuitest の木・CMP・横・手元 -01)で同じ状態から `scrollDown` を1回 → `sheet=half` が `sheet=expanded` に変わり、`row_main_00` は y148 のまま。木の送れる容器は画面全体の `scrollView (0,0 874x402)` 1つだけで(縦も `0,0 402x874`)、シートの一覧 `list_queue` は送れる容器と申告されない = 背面の一覧とシートを木から分けられない。inapp-boost は in-app の送りが容器へ直に届くので、シートを掴まない
- 次の一手: 材料待ち — xcuitest の木が覆い(シート)の枠か塗り順を申告できるようになったら、払いの始点をシートの外へ寄せる。OI-786(同じ木の欠けで、探索の払いがシート・ダイアログを閉じて誤った緑)と同じ材料で直す
- 検証の所要(2026-12-15): 一時シナリオを 4 SUT の iOS に置き、inapp-boost の横・xcuitest の横・xcuitest の縦を手元と M1Ultra で並列に各1回・約 30 分 / 足跡の払いの容器を3 SUT ぶん読み、MCP で1回払ってシートの状態を読む・約 15 分

### OI-786 xcuitest モードで、CMP のダイアログを出したまま裏の対象を `scroll:` で探すと、探索の払いがそれを閉じて裏の対象を押し、注記なしの緑になる(inapp-boost は「close the modal first」で断る)
- 状態: 経路確定
- 確認: e33fb4cfc(2026-12-11)
- 属性: 据え置き・材料が無い
- 運用: 誤った緑 — xcuitest モード(利用者の既定は inapp-boost)。回避: 裏を触る前にダイアログを閉じる手順を書く
- 優先度: 中 — 誤った緑だが既定のモードでは出ない
- 費用: 重 — 見込み・不確か: xcuitest の木にダイアログの申告が無く、関所の入力が無い

出典: 探索的テスト(2026-12-11・版 e33fb4cfc・`_work/explore-20261211/`)の r3 ilocal F1・iultra F1
- 観測: ilocal(手元 iPhone 18 Pro -01/-02・E2EX-iOS のダイアログ画面・xcuitest): `tap("#btn_action_sheet")` → `tap("#btn_alert", scroll: .down)` / `exist("#btn_fullscreen", scroll: .down)` が縦 9/9・横 4/4 で注記なしの緑。trace は `g02 swipe-up` の直後の `read r1 top=ダイアログ@24`(ダイアログが閉じた後の木)、画面の `#txt_dialogs_result` は `sheet=cancel`。MCP の `ft_batch "scrollTo '#btn_fullscreen'; tap '#btn_alert'"` も「All 2 step(s) passed」、`ft_scroll_to` は赤だが閉じたことを言わない。iultra(M1Ultra -01〜-03・E2E-CMP・xcuitest): ダイアログを出したままの `tap("#btn_back", waitSeconds: 1, scroll: .down)` が 6/6 緑(`read r1 top=btn_back@78 ids -3 +10` = ダイアログの 3 要素が消え裏の 10 要素が出た)。E2EX-CMP のボトムシートも 4/4 緑(逆向きの遅いドラッグがシートを下へ引いて閉じた)。同じ手順の inapp-boost は SwiftUI・CMP・RN とも断る。RN・Flutter の xcuitest はダイアログが閉じず赤(名指しなし = OI-445)
- 原因の観測: 材料不足 — 閉じたのが払いであることは trace で観測。xcuitest の素の `/snapshot` はダイアログを示す欄を持たない(トップの欄は elements・truncatedCount・keyboardShown・safeAreaTop・screen だけ、全要素の axClass は "UIView")ので、inapp-boost の関所(`modalScope` の申告)の入力が無い。確認ダイアログの木に role alert は無い(アラートは `AlertTreeScope` で断る) / 12/15 に xcuitest の木を採った(Simulator)— SwiftUI の確認ダイアログは `sheet (81,62 240x136)`、アラートは `alert "確認" (41,388 320x126)` の型で木に出る。CMP のダイアログ・ボトムシートは scrollView と button・staticText だけで、sheet / alert の型は無い / 12/15 に SwiftUI の形を直した(xcuitest の木に sheet の型があって対象がその外なら払う前に断る)。Simulator の xcuitest で `tap` / `exist` の `scroll: .down` とも 2/2 で「a sheet … is in front at (81,62 240x136) … nothing was swiped」で断る。残るのは CMP のダイアログ・ボトムシートの形で、xcuitest の木に sheet / alert の型が無く判定の材料が無い
- 直し方: 未定。xcuitest で「アプリ自身のモーダルが前面」を言える材料(ランナーの照会)を測るところから。少なくとも払いの直後の木で前面の要素が全部消えたら止める(Android の `androidCoverGone` と同じ考え方)案は、反例(払いで画面が普通に変わる一覧)を既存の SUT で見分けられるかを先に確かめる
- 追記(2026-12-11・探索 r4 ilocal F3・xcuitest・E2EX-iOS): アクションシートが前面のとき、探索の失敗文がシートを名指さない(DSL の `scrollTo`・MCP の `ft_scroll_to`)。縦では探索がシートを閉じ、DSL の `select` は ⚠️ のまま続いて裏の要素が見える・MCP は「Raise maxSwipes」(約 9.5 秒)。横ではシートが残り名指しも案内も無い(2/2)= 向きで割れる
- 測定(2026-12-15・手元 iPhone 18 Pro(iOS 27.2)-01・xcuitest の木を MCP で採った): **CMP のダイアログ**(E2E-CMP `#btn_show_dialog`)の木は `scrollView (0,0 402x874)` とダイアログの中身(題名 85,403・キャンセル・OK)の5要素だけで、裏の画面の要素は全部木から外れる。暗幕の要素も sheet / alert の型も無い。**CMP のボトムシート**(E2EX-CMP `#btn_open_sheet`)の木も裏の要素は全部外れ、シートの中身(ドラッグハンドル 177,437・見出し・選択肢・行)に加えて、シートの上を覆う押せる要素 `button "シートを閉じる" (0,0 402x437)`(子なし・Material 3 の暗幕。ラベルは OS の言語で変わる)が出る。半分のシート(背面を操作できる形 = OI-879)は暗幕を持たず、裏の要素も木に残る
- 見立て(推測・未検証): ボトムシートは「画面の上端から幅いっぱいに、残りの要素が始まる位置までを覆う、子の無い押せる要素」を幾何だけで暗幕と言える見込み(Android の `coveringScrim` に近い)。ダイアログは木に中身しか残らず、閉じたかを言う材料が「払いの前の要素が全部消えた」しか無い = 反例(行を飛び越す払い)と見分けられるかが未確認。どちらも MN-108 の反例の見分け(既存の SUT・実アプリのコーパスの xcuitest の木)を先に行う
- 反例の確かめ(2026-12-15): 暗幕の条件を幾何だけで2形に決めた —— 形A(縦)= 押せる(button / clickable)・送れる容器でない・左端0で画面幅いっぱい・上端0・高さが画面の2割以上で、枠の中に他の要素が無く、それを包む入れ物を除く他の要素が全部その下端より下から始まる / 形B(横)= 押せる・送れる容器でない・画面全体を覆い、木の順で後ろにその枠の中の要素が無い。当てた範囲: `Tests/Fixtures` の 84 枚と、全 SUT・両 OS・両モードの失敗の記録(`TestProjects/*/reports/*.failure.json`)の要素一覧 4304 枚。当たり 72 件は全部本物の暗幕・閉じる幕(CMP の「シートを閉じる」縦 9・横 24、Android の `Scrim` 19・`Dismiss` 20)で、暗幕でない要素への当たりは 0。陽性対照: 手元 -01 の xcuitest の木(E2EX-CMP のシート)で縦は形A・横は形B が当たる。Flutter の iOS の `Dismiss` は staticText で出るので当たらない(対象外)
- 動作の反例: 「暗幕があって対象が木に無い・シートの外なら払う前に断る」(SwiftUI の `FrontSheetGate` の形)は、E2EX-CMP の `tap("#row_sheet_25", scroll: .down)`(シートの中の折り返しの下の行・scrollFrame なし)を断る = 誤った赤(CMP の木は裏の要素を外すので、対象が木に無いだけではシートの中か裏かを言えない)。シートの中を払って 25 行目に届いた後も暗幕は残る(`0,0 402x368`・MCP 1/1)ので、**払いの後に暗幕が木から消えたら止める**(Android の `androidCoverGone` の `.scrim` と同じ考え方)なら、シートの中の探索は止めずに、払いがシートを閉じた探索だけを止められる見込み
- 直した(2026-12-15・DR-331): CMP のボトムシートの形は、払いの後に暗幕(形A・B)が木から消えたら押さずに止める(`SheetScrim`・`modalClosedBySearchResult`)。陽性対照は `Scripts/replay-cases/oi786-cmp-sheet-scrim-gone-ios.json`(縦・横・シートの中の反例)。残るのは CMP のダイアログの形(暗幕の要素が木に無く、閉じたかを言う材料が「払いの前の要素が全部消えた」しか無い)
- 次の一手: ダイアログは材料待ち —— xcuitest で「アプリ自身のモーダルが前面」を言える材料(ランナーの照会)が手に入ったら見直す
- 検証の所要(2026-12-15): ボトムシートの直しを確かめる(直しを外した版と直した版で再生ケース 3 形・E2EX-CMP のボトムシートを両モード・途中の誤った止め(流れた行で形A が崩れる)を MCP の木で突き止めて直す)・約 60 分
- 検証の所要(2026-12-15): 条件を決めて 4388 枚に当てる・取りこぼしの一覧を読む・MCP でシートの中の探索後の木を採る・約 40 分
- 検証の所要(2026-12-15): MCP で CMP のダイアログ・ボトムシートの xcuitest の木を採り、Android の幕の判定を読む・約 20 分

### OI-552 CMP の iOS でドロワー・日付ダイアログを開いたまま `notExist(…, scroll: .down)` を撃つと、直後の `exist`(開いたままの面の要素・画面は止まっている)が「古い絵」(`stale-screenshot`)と判定されて毎回約 4.6 秒余計に待つ
- 状態: 据え置き
- 確認: 038021b5a(2026-12-04)
- 属性: 据え置き・材料が無い・木に材料なし・低頻度
- 運用: 合否に響かない — 時間の損と誤った注記 `stale-screenshot`(合否は緑)
- 優先度: 低 — 余計な待ち(3.6〜4.7 秒/回)
- 費用: 重 — 見込み: 絵と木の指紋からどちらが遅れたか分けられない。soak 通算0/21で再現も弱い

出典: 探索 2026-12-04 の r3-im4 F1
- 観測: M4Max iPhone 18 Pro(iOS 27.2)-01 / -02・E2EX-CMP のドロワー(ModalNavigationDrawer)と日付ピッカー(DatePickerDialog)・inapp-boost・DSL。`launchApp(); tap("#nav_drawer", scroll: .down); tap("#btn_open_drawer"); exist("#drawer_item_inbox"); notExist(<裏の #btn_open_drawer か 無い #im4_nope>, scroll: .down); exist("#drawer_item_inbox")` の最後の exist が durationMs 6086〜6195・waitMs 4589〜4664・notes `["stale-screenshot"]`(ドロワー 8 回中 6 回・日付ダイアログ 1/1)。H005・J005 だけ 134〜138ms・注記なし。日付ダイアログ: `notExist("#btn_open_date", scroll: .down)` の後の `exist("#btn_date_ok")` が 5111ms・waitMs 3588。対照(モーダルなしの同じ画面・3/3): exist は 132〜137ms・注記なし。前後の形: 遅い回も早い回も、前の `notExist(scroll:)` は説明に「(fell back to XCUITest)」が付き(対照には付かない)・trace は `scroll-search-end {container: none, contentEverMoved: false, swipes: 2, reason: content-unmoving}`・modal-gate の段なし(ドロワーは modalScope の申告が無い)。ドロワーは閉じていない
- 材料: 観測(12/4 夜の soak 33/33)= 基準にした木が移り変わりの途中(ドロワーの裏の画面が残り暗幕のボタンが無い)で、絵だけが最終の形だった。「絵が同じで木が変わった」は「絵が古い」とも「前の木が古かった」とも読め、**どちらが遅れたかは絵と木の指紋からは分からない**(本物の古い絵 = E2E-RN の WebView の `wv_result=-` も、木が新しく絵が止まったまま安定する同じ形)。以下の当初の推測(XCUITest に退いた絵)は外れ
- 次の一手: ブリッジが「木がまだ移り変わっている」を申告できるようになったら見直す
- 関係: 「見た」と言えない notExist(scroll:) の直し(12/4)(同じ形の notExist(scroll:))
- 測定(2026-12-04・手元 iPhone 18 Pro(iOS 27.2)-06・inapp-boost・DSL 1/1・古い絵の判定の記録つき): (当時「0/1 出なかった」と読んだのは誤読 — 古い絵の判定は出ていて救済が通した回 = 下の注記 `stale-frame-text-visible`。2026-12-04 の精査(コードの読み))。前の `notExist("#meas_oi552_nope", scroll: .down)` は「fell back to XCUITest」付き・払い 2 本(XCUITest)・`content-unmoving` で、続く `exist("#drawer_item_inbox")` は 380ms・waitMs 0・注記 `stale-frame-text-visible`。trace の `stale-frame` は `baseline: visibility main`・`retake: main`・`shot: main`・`at: fresh`(比べた絵はどれも主ドライバ = in-app)。この回が既に出た回(救済が通した形)。絵の出どころは下の soak で主ドライバと確定した
- 検証の所要(2026-12-04): 1 シナリオのデバイス実行・約 1 分
- 測定(2026-12-04・M4Max の2台・inapp-boost・`--broadcast` × 4 回): 0/8(出なかった)。前回の出た回(8 回中 6 回・11/? の探索)と同じ機械・同じ手順でも再現しない = 低頻度のまま。出たら trace の `stale-frame` で絵の出どころを見る
- 測定(2026-12-04・M4Max の2台・inapp-boost・`--broadcast` × 6 回・e824be0f2 の後): 0/12(出なかった)。出た日から通算 0/21。手順は E2EX-CMP の `ドロワーを操作できること.S0030`(06_ドロワー)として足し、`Scripts/soak-targets.json` の OI-552 に載せた(手元の Simulator と Emulator で各 1 回緑・iOS の notExist は XCUITest に退いた)
- 検証の所要(2026-12-04): M4Max の2台 × 6 回・約 6 分
- 測定(2026-12-04 夕・M4Max の2台・inapp-boost・`Scripts/soak.py --targets OI-552 --hours 1` = `ドロワーを操作できること.S0030` × 135 周): **39/270 で出た**(-01 が 18/135・-02 が 21/135)。出た回は全部、最後の `exist` が durationMs 5001〜6256・waitMs 3581〜4669・注記 `stale-screenshot`。前の `notExist` は出た回も出ない回も「fell back to XCUITest」・払い 2 本・`content-unmoving` で、trace の形も所要(約 5.7 秒)も同じ。出た回の `exist` の trace は `stale-frame {at: fresh, baseline: visibility main, shot: main, retake: main}` の後に `stale-frame {at: known, …}` が 7 回。出ない回は `stale-frame` の段なし。**絵はどれも主ドライバ(in-app)= 「XCUITest の絵と in-app の木が食い違う」筋書きは外れた**。`StepExecutor+VisibilityPipeline.swift` の `stageStaleFresh` の作りから、出た回は「新しく撮った絵が直前の可視性検証(scene 1 の exist)の絵とバイト同一で、木の指紋(要素数・型・id・ラベル・整数に丸めた枠)だけが変わった」と判定されている(画面は本当に止まっているので絵が同じなのは正しい)。変わった要素は記録に無い = 原因は半分だけ観測
- 検証の所要(2026-12-04): soak 1 時間(135 周 × 2 台)+ 集計 約 10 分
- 測定(2026-12-04 夜・同じ soak 30 分・`stale-frame` の足跡に基準の木との差(`StaleFrameDetector.treeDiffFacts`)を足した版): **33/158 で出て、33 回とも差が同じ** = `treeCount 13→10`・`added: button#|ナビゲーションメニューを閉じる`(暗幕の閉じるボタン)・`removed: other#| / button#btn_open_drawer / staticText#txt_drawer_result|drawer=none`(ドロワーの裏の画面)・`moved 0`。**原因の観測**: 基準(scene 1 の `exist` の可視性検証)の木は、ドロワーが開き切って絵は最終の形なのに、裏の画面がまだ木に残り暗幕のボタンが無い**移り変わりの途中の木**だった(iOS はドロワーが開くと裏を木から外す = 06_ドロワー の注記)。scene 2 の検証では木が追いつき、絵は同じ(画面は止まっている)なので「絵が同じで木だけ変わった = 絵が古い」と読まれた。**遅れていたのは絵ではなく基準の木**。`notExist(scroll:)` は差に現れない(間に可視性検証が入らないので基準が scene 1 のまま残る、という役だけと考えられるが、notExist なしの形では測っていない)。出ない回は、scene 1 の検証の時点で木がすでに追いついていたと考えられる(出ない回の基準の木は記録していない)
- 検証の所要(2026-12-04): soak 30 分(79 周 × 2 台)+ 集計 約 5 分
- 測る口(2026-12-04・2162b2892): `stale-frame` の足跡に救済の結果(`rescue`)を残す — 期待する文字が絵に描かれていれば通す救済が、撃たなかった理由(off / not-ready / abandoned-in-flight)か撃った結果(text-visible ほか)を書く。救済は OCR 準備済みの近道(`RegionText.shouldTakeShortcut`)でしか撃たない = not-ready の回は救済なしで待つ。OCR のコンパイル待ちを救済の前に通す直しは、soak で not-ready を観測してから

### OI-834 E2EY-iOS「はみ出すシート」で、上端で切られて何も描かれていない行 `#row_ov_00`(木の枠 0,-30 402x60・中心 y=0)への `exist`(既定の `.visible`)が注記なしの ✅・`select` も空要素にならない
- 状態: 据え置き
- 確認: 58288748e(2026-12-14 の探索 r1)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 押す・読む検証なら後で赤になる。exist だけなら緑のまま
- 優先度: 中 — 誤った緑
- 費用: 重 — 見込み・不確か: 描かれていない理由(シートの切り抜き・型 button で視覚の照合を走らせない)を分けてからでないと直し方が決まらない

出典: 2026-12-14 の探索 r1 ilocal2 F1(手元の iPhone 18 Pro(iOS 27.2)-04・inapp-boost・exist 4/4・select 1/1)
- 観測: `launchApp(); tap("#nav_overflow_sheet", scroll: .down); tap("#btn_open_overflow")` → `exist("#row_ov_00")` ✅。`exist("#row_ov_00", visibility: .hidden)` は「cannot tell whether id=row_ov_00 is drawn: 1 of 1 match(es) could not be checked」で赤。simctl の screenshot ではその位置に行は無く、白いシートと灰色の帯だけ。「はみ出し 00」の文字は画面のどこにも無い(01〜05 は下に描かれている)
- 原因の観測: 材料不足 — 幾何は中心が画面の上端ちょうどで外と言えず、型が button なので視覚の照合を走らせない側に倒れたと読めるが、判定の内部(どの段で「描かれている」に倒れたか)は採っていない / 12/15 に再現 2/2(inapp-boost・Simulator)— trace は `visibility-pass {stage: eligibility}` だけ。木は `button "はみ出し 00" id=row_ov_00 (0,-30 402x60)` で、型が button なので `OcclusionEligibility.eligible` の非テキスト型として読まずに通す。切り抜くシートの枠は木に無く(xcuitest でも確かめた)、行は半分が画面内の枠なので幾何では外せない
- 次の一手: 切り抜く容器の枠が木に出る材料が出たら見直す。それまでは「型が button で描かれた文字を確かめていない」と注記する案だけが残る
- 関係: 1f85d14fe(「ボタン・画像は判定できない一致を採る」の仕様の帰結)

### OI-773 Android View で中心だけを手前のボタンに覆われ上の 24dp が見えている行(E2EY-Android A13 `#row_q_03`)に、`tap` は見えている部分を押して ✅・`ifCanSelect` は true なのに、`exist` / `select(…).textIs` は「[textMismatch] the on-device model read "覆うボタン"」で ❌(人には行の上半分と文字の上半分が見える)
- 状態: 据え置き
- 確認: e09150b34(2026-12-10)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — 行の存在は押した後の echo で確かめる。赤は誤った失敗の側
- 優先度: 低 — 回避可。誤った失敗と、同じ画面での判定の割れ
- 費用: 重 — 見込み・不確か: 見えている部分だけを切り出して読めるかが未測定。読めなければ材料が無い

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r3 aultra F2
- 観測: M1Ultra Pixel 10 Pro(Android 17)-01〜-03・E2EY-Android(View)の A13・縦向き(既定の文字サイズ)・load1 8.1。`launchApp()` → `tap("#nav_partial", scroll: .down)` → `ifCanSelect("#row_q_03", waitSeconds: 1) { tap("#row_q_03") }` → `→ true`・tap ✅「touched the part of the target not covered by #btn_partial_cover」・`partial=row_q_03` ✅ → `exist("#row_q_03")` ❌「text visibility check failed (on screen): present in the tree but not visually visible [textMismatch] the on-device model read "覆うボタン", not the expected text observed="覆うボタン"; OCR read "覆うボタン" there」。exist 4/4(broadcast 3台 + 1)・`select("#row_q_03")` →「✅ ⚠️ not visible: returned an empty element」→ textIs 同じ ❌(1/1)・ラベルの `exist("行 Q03")` も同じ(1/1)。横向き(行の上 83px が見え下端で切れる)の `exist("#row_q_03")` も「read "≠ 0000" … OCR found no text there」で ❌(4/4)。覆いの無い `exist("#row_q_02")` は ✅
- 別の手段: 可視性検証の crop(reports/occlusion/occlusion-2026-12-09T20-33-23.945Z.png)には行の帯と「行 Q03」の上半分が写り、下半分は「覆うボタン」に隠れている。adb の screencap でも人に見える。SUT の契約(E2EYAppCMP/docs/ui-contract.md A13)は「見えている部分を押せば行が押せる = 覆いで断る規則の反例」
- 対照(フレームワーク差): 同じ M1Ultra -01 の E2EY-RN(Android)の A13 は tap → exist とも注記なしの ✅(1/1)= View だけが exist を赤にする
- 原因の観測: 一部 — trace(stage `visibility-transcript`・`fmTranscript: "覆うボタン"`・`fmEnlargedTranscript: "覆うボタン"`)と crop の画像で、FM も OCR も crop の中の大きい方の文字(手前のボタン)だけを転写し、上半分だけ見える「行 Q03」を読まないことは観測済み。ifCanSelect が可視性検証を掛けないのは所見の読み(.claude/rules/e2e-sut.md の条件判定の注記と同じ形)で、この草稿では未読。RN で緑になる理由(crop の範囲か描き方か)は材料不足 / 12/15 に再現 1/1(Emulator)— FM の転写(通常・拡大)も OCR も「覆うボタン」。切り抜き 1280x216 のうち上の 84px の帯に「行 Q03」の上半分だけが写り、その帯だけを Vision OCR(accurate・ja/en。2倍に拡大・余白付きも)に掛けても 0 件。見えている部分だけを切る案は成り立たない
- 直し方: 原因を測る — ①RN と View の crop の矩形と転写を突き合わせ、違いが crop の範囲か描かれ方かを見る ②tap が使う「覆われていない見えている部分」(`CoveredTouchPart`。覆いが押せる要素 = `isOperableCover` のときだけ = 幾何で決まる形)で切った crop なら文字の上半分を読めるか(FM・OCR)を固定の crop で測る。読めるなら、可視性検証も同じ判定で見えている部分を切り、`TranscriptMatch` の先頭の一部の扱い(`text-partially-hidden`)に乗せる。読めなければ「覆いが押せる要素で中心を覆っている」事実を失敗文に名指すだけにする(塗り順の推測はしない = fm-occlusion.md)
- 関係: 窓の下端に切られたボタンへ送れる容器が無いのに送れと言った件(同じ画面・直した)
- 次の一手: 文字の上半分だけを読める材料が出たら見直す。それまでは失敗文で「押せる覆いが中心を覆い、見えているのは上端だけで文字は読めない」と事実を言う案だけが残る

### OI-723 縦の探索・寄せのドラッグで、始点がボタンの枠の外 12pt 以内の帯から避けられないとき、そのまま撃って押下がボタンに拾われうる
- 状態: 再現済み
- 確認: 4d5d05670+作業ツリー(2026-12-09)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 押下が拾われると探索の途中でボタンを押す(遷移・入力クリア)。帯の外に置き場がある画面は始点を帯の外へ寄せる(直した側)
- 優先度: 中 — 誤った操作になりうる
- 費用: 重 — 見込み: 帯の中の始点で押下が拾われる条件(向き・隙間の幅・フレームワーク)を測ってから、断るか別の始点にするかを決める

出典: 探索的テスト(2026-12-09・`_work/explore-20261209/`)の r3。横向きの E2E-iOS の「入力クリア」で枠の外 4pt/6pt の始点が 3/3 で押下になった
- 直した側: `TapTargetGeometry.dragStartOffPressables` は帯(`dragStartPressableSlopPt` = 12pt)の外の候補を先に探す
- 残り: 帯の外に置き場が無いときは従来の枠だけの避けへ戻り、帯の中から撃つ。帯を「撃たない」判定(`dragStartIsBesidePressable`)に含めた版は、行が 12pt 未満の隙間で並ぶ一覧(E2E-iOS のホームの `#nav_diagnostics`・E2EY-RN の高さの揃わないグリッド)で見切れた行の寄せを全部断り、回帰で 4 件赤になったので外した
- 原因の観測: 推測(帯の中の押下は横向きの入力画面で観測しただけ。縦向きの一覧の 8pt の隙間からの寄せは回帰で全部通っている = 帯の中でも拾われない形がある。どちらかを見分ける材料はまだ無い) / 12/15 — 押下が拾われた形(横向きの入力のクリアで枠の外 4〜6pt が 3/3)と拾われない形(8pt の隙間からの寄せ・縦向きの一覧)は木の距離では分けられない(押下を拾うかはジェスチャの時の性質で木に出ない)。帯で断る版は回帰 4 件が赤で外した(`dragStartIsBesidePressable` の doc)
- 次の一手: 見直す条件: 押下が拾われたかをジェスチャの後に確かめる材料(ブリッジの申告)ができたとき

### OI-795 Flutter(Android)の数字だけの欄(digitsOnly)の**空の欄**へ英字だけを `type` すると、欄に1文字も入らないのに ✅(OCR が欄から1行も読めず、DR-315 の確かめが判定しない)。後の `valueIs("abc")` も ✅
- 状態: 再現済み
- 確認: 2026-12-13 の作業ツリー(DR-315 の直しの後)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 打った後にアプリ側の表示(echo 等)を `textIs` で確かめれば赤になる。`valueIs` で欄を確かめる書き方は緑のまま
- 優先度: 高 — 黙って合否を誤る(DR-312 の「1文字も入らない形は赤」に反する)
- 費用: 重 — 見込み・不確か: 「何も描かれていない」と「読めない文字が描かれている」を OCR の行以外の材料(インク量)で見分けられるかが要る

出典: 探索的テスト(2026-12-13)の r1 alocal F2 の残り。DR-315 で、値のある欄への追記(`12` → `ab`)と、ラベル・placeholder が描かれている欄は赤になった
- 観測(2026-12-13・手元 Pixel 10 Pro -01〜03・E2EX-Flutter「入力の種類」の `#field_number`): 空の欄への `type(…, "abc")` / `"xyz"` が 3/3 で ✅・結果 JSON の notes に `typed-text-not-drawn` だけ(コンソールに出ない)。replace の `77` → `abc` も同じ。追記の `12` → `ab` は赤(DR-315 が効く)・数字の `77` は緑
- 原因の観測: 観測済み(結果 JSON + コード)— `TypedEchoOCRCheck.nothingDrawn` は OCR が読んだ行が0本のとき判定しない(空の欄・小さすぎる文字・OCR の不調を区別できない)。この欄は空のとき OCR が1行も読まない / 12/15 に測った — インク量では空の欄と読めない文字を見分けられない(Flutter の欄は空でも下線・ラベル・カーソルが描かれ、輝度の標準偏差は下線だけで 28.5・欄全体で 32〜34.7。閾値 `occlusionInkThreshold` = 12 は文字だけの切り抜きから決めた値)。打った文字の位置は木から決められない
- 次の一手: 見直す条件: 打つ前後の欄の切り抜きの差分を採る口(前の画面を撮る費用が要る)ができたとき
- 関係: DR-315 の残り。OI-720(パッドに無い文字の注記)とは別

### OI-720 数字パッド(`.keyboardType(.numberPad)`)の欄への `type("#field_number", "12a")` が英字を欄へ入れて注記なしの ✅(人は数字パッドで英字を打てない)。同じ欄の `pressEnter` は「Return の無いキーボード」として断っている(UIKit・SwiftUI・RN・CMP の iOS と View・RN の Android は注記を付けた。キーボードの種類が読めない構成が残り)
- 状態: 再現済み
- 確認: ed63738a5 + 未コミットの直し(2026-12-11)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記が出ない構成(iOS の Flutter・xcuitest モード、Android の CMP・Flutter)では、人が打てない文字を入れても黙って緑のまま。打った文字を確かめる検証で拾う
- 優先度: 中 — 誤った緑(人にできない入力の合成)。ただし `type` は日本語もそのまま入ると docs が言う(下の設計の範囲の可能性)
- 費用: 重 — 見込み: 残りの構成は欄のキーボードの種類をブリッジが読めない(Flutter の受け口・XCUITest・inputType を申告しない Compose / Flutter の Android)。読む材料が先に要る

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r3 iultra F1
- 観測: M1Ultra iPhone 18 Pro(iOS 27.2)-01・E2EX-iOS(SwiftUI)の「入力の種類」・縦・inapp-boost。DSL 2/2: run 20261208-204939Z-8a19f1e4 の Iultra9c_A.S0020 `type("#field_number", "12a")` passed 1480ms・注記なし → `textIs("number=12a")` ✅。E2EX-CMP(iOS)・-01 の `type("#field_number", "7z")` → `textIs("number=7z")` ✅(注記なし)。MCP の `ft_type "4b5"`(-02)で SwiftUI・CMP・RN の3つとも `Typed: "4b5"` → 木は `value="4b5"`・echo `number=4b5`(3/3。Flutter は欄を "other" と読んで断ったので比べられず)。SUT の欄は `E2EXAppIOS/Sources/Screens/InputsScreen.swift:28 .keyboardType(.numberPad)`
- 追加の材料: E2EY-iOS の OTP(数字パッドの隠れた欄 `#field_otp`・横・-01・1/1): `type("#field_otp", "12a456")` は英字を打ち込み、アプリが数字以外を捨てたので欄が合わず「retyped the whole text once, but the field still lost the same characters; accepted as input the app transforms」= 人は押せない英字のせいで全文を1回打ち直してから ✅(後の textIs は otp=none で赤)。英字なしの "123456" は同じ横向きで緑。同じ型は `.asciiCapable` の欄にも出る(E2E-iOS の `#field_single`・UIKit の UITextField・`E2EAppIOS/Sources/UIKitViews/UIKitTextInputs.swift:25`。MCP の `ft_type "あいう"` → `Typed: "あいう"`・echo `single=あいう`・-03・1/1)。ただし docs/commands.md:107 は「日本語もそのまま入る(IME 切替なし)」と言うので、キーボードの種類を type が見ないのは設計の範囲かもしれない(pressEnter だけが keyboardType で断る非対称が所見の芯)
- 期待: 焦点の欄のキーボードが数字・電話・小数のパッドで、打つ文字にパッドに無い文字があるとき、少なくとも注記で「人はこのキーボードで打てない文字」と言う(pressEnter の 422 と同じ判断の材料 = in-app ブリッジは keyboardType を読めている)
- 原因の観測(当初・後の「コードの読み」で置き換え): 推測(docs/commands.md:108 の pressEnter は in-app ブリッジが keyboardType を読んで断る。type の経路が keyboardType を見ているかはコードを読んでいない)
- 直し方: ①type の経路で keyboardType が読めるかを測る ②パッドに無い文字を断る/注記にするかを決め(DR-3: 反例の `.asciiCapable` の日本語は docs が許す)、全 SUT の欄の全数で誤検知を見る
- 関係: 数字パッドの pressEnter が Flutter だけ断らなかった件(12/15 にブリッジ 358 で直した)の type 側。ブリッジ版 330・334 の直し(pressEnter を断った)の取りこぼし
- 追記(2026-12-10・探索 r1 aultra F3): Android の形 — `android:inputType="number"` の欄(E2EX-Android「入力の種類」・`E2EXAppAndroid/app/src/main/res/layout/fragment_inputs.xml:66〜69` の `TextInputEditText`)への `type("#field_number", "12a")` が注記なしの ✅ → `select("#txt_number_echo").textIs("number=12a")` ✅(EditText の入力の絞り込みも素通り)。M1Ultra Pixel 10 Pro(Android 17)-01〜-03・DSL 1/1(run 20261209-183133Z-f2ee7976 の Aultra1_ProbeB.S0010)+ MCP `ft_type` 1/1(木 `value="12a"`)。原因の観測: 材料不足(Android の type が入力の種類を見ずに文字を置く経路かは未読)。題の「数字パッド(`.keyboardType(.numberPad)`)」を「数字のキーボードの欄(iOS の keyboardType・Android の inputType)」へ広げる
- 原因の観測(2026-12-11・コードの読み): inapp-boost の type は `FTInsertTextIntoFirstResponder`(受け口の `insertText:` を直に呼ぶ = キーボードを通らない)で入れ、キーボードの種類を見ない。種類を読む関数 `FTFocusedKeyboardHasNoReturnKey`(`InAppInput.m`)は同じ handleType の中で末尾の改行にだけ使っている。Android は `ACTION_SET_TEXT` で書き、書いた後に `getInputType()` を読んで注記する先例(`noKeyboardInputNote`)がある。xcuitest モードには種類を読む手段が無い。直し方の形: 断らずに注記(人も数字パッドの欄へ貼り付け・外付けキーボードで英字を入れられる)。iOS は NumberPad / ASCIICapableNumberPad の欄に 0-9 以外を入れたとき、Android は数字・電話の種類の欄に英字(`Character.isLetter`)を入れたとき。両方のブリッジの版上げが要る。既存の SUT に decimalPad・phonePad の欄は無い(反例を確かめられない = その種類は対象にしない)
- 直し(2026-12-11・注記): 断らずに注記(ブリッジの応答の note・合否は変えない)。iOS の in-app の /type は挿入の前に焦点の欄のキーボードを読み(`FTFocusedKeyboardIsDigitPad` = NumberPad / ASCIICapableNumberPad。Return の有無の判定と読みを共有)、0-9 以外を入れたら注記(`TypeReadback.charactersOffDigitPad`)。Android は inputType の種類が number / phone の欄に文字(`Character.isLetter`)を入れたら注記(`InputInjector.offKeyboardNote`)。ブリッジ版 iOS 353・Android 166。手元のデバイスで `type("#field_number", "12a")` に注記が出た(各 1/1): iOS inapp-boost の SwiftUI・CMP・RN、Android の View・RN。数字だけの "45" は注記なし
- 据え置き(2026-12-11・材料が無い): 注記が出ない構成 — iOS の Flutter(受け口の keyboardType を読めると確かめていない)・xcuitest モード(読む手段が無い)・Android の CMP と Flutter(欄が inputType を申告しない = 種類 0。デバイスで各 1/1 注記なし)。電話・小数のパッドは突き合わせる SUT の欄が無いので対象外。ブリッジがこれらの欄のキーボードの種類を読めるようになったら見直す
- 検証の所要(2026-12-11・直し): 設計と委譲 30 分・ビルドと版の契約 15 分・レビュー1回 10 分・デバイス 8 構成と HEAD の対照 1 本 約 30 分
- 再発(2026-12-13・探索 r1 im4 F2): 据え置きの構成(iOS の Flutter)の形 — M4Max iPhone 18 Pro(iOS 27.2)-01・-02・E2EX-Flutter の `#field_number`(keyboardType: number・digitsOnly)へ `type("#field_number", "12a3")`(2/2)が「fell back to XCUITest / retyped the whole text once, but the field still lost the same characters; accepted as input the app transforms」(type-retyped)の注記だけで、「number pad does not have」の注記が付かない(値 number=123 は事実どおり)。この type は XCUITest へ回っていて、in-app の入力経路(`InAppBridge/Sources/InAppBridge.swift:1483`)を通らない = 据え置きの理由(XCUITest にはキーボードの種類を読む手段が無い)と同じ
- 追記(2026-12-13・探索 r3 imax F1): 上の r1 im4 F2 の「値 number=123 は事実どおり」と食い違う観測 — M1Max の同じ欄・同じ `"12a3"` で 2/2 が number=123123(打ち直しが欄を消し切らずに全文を送り直した)。DR-322 で、消し切れなければ打ち直さず失敗するようにした

### OI-777 E2EY-iOS(SwiftUI)の「折りたたみヘッダとタブ」(A11)の横向きで、ヘッダが縮んで画面から消えたまま、上向きの探索が木に残るフォローのボタン(枠はナビゲーションバーの中)を「found」として止め、`exist("フォロー", scroll: .up)` / `select("#btn_follow", scroll: .up).textIs("フォロー")` / `scrollTo("#btn_follow", direction: .up)` は注記なしの ✅、`tap("フォロー", scroll: .up)` は「#BackButton に当たる」で赤(inapp-boost)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 画面に描かれていないボタンを「在る・フォローと読める」と言って緑(検証)。tap は誤った赤。`scrollToTop()` の後に素で押せば届く。続けてヘッダの状態を確かめれば赤にできる
- 優先度: 中 — 誤った緑(注記なし。後続の検証で赤にできる)。横向き・inapp-boost に限る
- 費用: 重 — 見込み・不確か: 探索の「見つかった」の門(`isOffscreenForSearch`)はタップの整定・検証の探索も共有し、触ると全 SUT + xcuitest モードの確かめが要る(app-framework-scroll.md)。なぜ門を通るかが未読

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r3 imax F1・F2
- 観測: M1Max iPhone 18 Pro(iOS 27.2)-01/-02・E2EY-iOS の A11・横向き・inapp-boost・load1 8.1。誤った緑: `rotateTo(.landscape)` → `tap("投稿 10", scroll: .down)` → `textIs("header=collapsed")` ✅ → `exist("フォロー", scroll: .up)` ✅(4/4)/ `select("#btn_follow", scroll: .up).textIs("フォロー")` ✅(4/4)→ `textIs("header=expanded")` ❌ actual "header=collapsed"(Imax3_I・Imax3_J、両台 = 8/8)。`exist("#btn_follow", scroll: .up)` 1/1・`scrollTo("#btn_follow", direction: .up)` 1/1 も同じ。誤った赤: `tap("いいね", scroll: .down)` → `tap("いいね 30", scroll: .down)` → `tap("フォロー", scroll: .up)` ❌「アプリの当たり判定が #BackButton に当たる … Scrolling in the step's scroll: direction did not bring the target out」(5/5 + タブを替えない形 1/1 = 6/6)
- 別の手段・対照: 失敗時のスクリーンショットにヘッダ(見出し・フォロー)は描かれていない。木では `#btn_follow (393,44 87x34)` がナビゲーションバー (0,24 874x54) の中、外側の縦の容器は (0,145 874x257)。同じ位置の staticText `#txt_profile_header` への同じ検証は可視性検証が「the element's centre is outside the scroll container」で ❌(ボタンのラベルの検証は guardMs 0 = 可視性検証が走っていない)。scroll: なしの `select` / `waitForDisplay` は「element not found」で正しく ❌。縦向きは送ってヘッダを出してから ✅(2/2 + 1/1)。A10 の隠れるバーは縦横とも ✅。xcuitest モードは誤った緑にならない(払いが動かず「nothing moved at all」で ❌。横向きでナビゲーションバーの上から払っていた形 = 2026-12-11 に直した)
- 原因の観測: 一部 — 探索の終わりは trace で観測済み: 全回 `scroll-search-end: reason=found, elementFrame=393.3,44.7 87.7x34.3, container=0,187.7 874x214.3, swipes=8`(F2 は swipes=2)= 要素の枠が払った容器(上端 187.7)の外・ナビゲーションバーの中でも「found」で止める(`reason = "found"` は `Sources/FTCore/StepExecutor+ScrollSearch.swift:873`、門は同 :1463 の `TapTargetGeometry.isOffscreenForSearch`)。なぜこの枠が門を通るか(画面の内なら見つかったとする判定か、容器の推定がナビゲーションバーの枠を含めるか)は未読。ボタンのラベルの検証で可視性検証が走らない理由も未読
- 直し方: 原因を測る — この1本で `isOffscreenForSearch` の入力(要素・推定した容器・画面)と答えを trace に残して読む。「払った容器の外に枠がある要素を found としない」に直すなら、容器の外へはみ出して見えている正当な形(貼り付く見出し・容器の外のヘッダの一部)が既存の SUT・固定コーパスで反例にならないかを先に確かめる(MN-108)。ボタンで可視性検証が走らない理由は別に読む(同じ画面の staticText は走って赤になる)
- 関係: OI-716(シートの裏で木に入った時点で止める)・OI-682(BackButton の断り)と同じ型の、覆いの無い形。OI-555(Android の Flutter の同じ画面の誤った成功・木に材料なし)の iOS の別の根
- 原因の観測(2026-12-11・コードの読み): 「見つかった」の門は `StepExecutor+ScrollSearch.swift` の `!buriedUnderBar, !stackedClamp, !underKeyboard, !offscreen`。`isOffscreenForSearch` は画面の枠だけを見る(中心 (437,62) は画面の中 = 偽。容器の外で画面に映る要素は掴み直しと警告で扱う設計)。ナビゲーションバーの下を止める2つ(`coveredOutsideContainerBeyondOneLift` と `edgeBarCoveringCentre`)は `paintOrderIsReal`(iOS は全要素が z を持つときだけ。in-app は全要素が UIView のときだけ z を送る)が真のときだけ働き、SwiftUI の木では飛ぶ(RN の同じ画面が守られるのは RN の木が z を持つため)。材料不足: 門に着いた経路(結果 JSON の `scroll-search-end` の `lastSend` = 見切れの寄せを使い切ったか)。直し方の形: 申告したスクロール容器の子孫で枠が丸ごと容器の外の対象を found にしない(反例: 容器の外に固定したクローム・FAB・深さから組んだ嘘の親子・`safeAreaInset`・既存の ghost の設計)
- 材料(2026-12-11・手元 iPhone 18 Pro -0x・inapp-boost・同じ手順 1/1 で再現): `scroll-search-end` は `lastSend: swipe`・`swipes: 2`・`reason: found` = 見切れの寄せを使い切った経路ではなく、素の払い2本の後の読みで門を通った。失敗時の木では `#btn_follow (393,44 87x34)` と `#txt_profile_header (352,8 168x24)` が外側の縦の容器 `other scroll (0,145 874x257)` の直後に並び(= その子孫)、枠は丸ごと容器の上端 145 より上。内側の一覧は `other scroll (0,187 874x214)`。直し方の形「申告した容器の子孫で枠が丸ごと容器の外の対象を found にしない」の入力は木にある。次は反例の確かめ: 既存の SUT と固定コーパスで、申告した容器の子孫なのに枠が丸ごと容器の外で、画面に描かれている要素(貼り付く見出し・`safeAreaInset`・容器の外に固定したクローム)が無いかを数える
- 検証の所要(2026-12-11): 一時シナリオを書いて1本回し、足跡と木を読む 約 10 分
- 反例の確かめ(2026-12-11・固定コーパス 55 画面の全数): 「申告したスクロール容器の子孫(深さから組む・z のある木は z で絞る)で、枠が丸ごと容器の外・中心は画面の中」は 6 画面 71 件に当たり、描かれている正当な形を含む — sut-ec-mobile(Android)の下のタブバー(深さの親子が一覧の下に化けた形・10 件)、Apple マップの経路の「出発 赤羽駅」の見出し(一覧の上に固定して描かれる帯・3 画面 14 件。OI-777 と同じ「容器の上の帯にある子孫」)、Google マップの一覧の縁の外のカード(37+10 件)。木の幾何では OI-777 と見分けられない = 「found にしない」は入れない(MN-108)。もう1つの材料の画素の検証は、ボタンのラベルでは設計どおり走らない(`OcclusionEligibility`: 文字の型でなく、タイトルの申告 `drawnTitle` も同じラベルの文字の子も無い SwiftUI のボタン = アイコンのボタンの誤った赤を避ける足切り)。同じ位置の staticText は可視性検証で赤になる
- 据え置き(2026-12-11・材料が無い): 描かれていないことを言う材料が木に無い(SwiftUI の木に z が無い・ボタンのタイトルの申告が無い)。ブリッジが SwiftUI のボタンの描いた文字か塗り順を申告できるようになったら見直す
- 検証の所要(2026-12-11・反例の確かめ): コーパスの走査と読み 約 20 分

### OI-670 View(Android)のドロワーを開いたまま、ドロワーの面に丸ごと覆われた裏のボタンへの `tap` が「may have hit」の注意だけで ✅(撃っている)(実機で撃っていた遅いドラッグは直した)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 押せていない(ドロワーは開いたまま・echo は変わらない)のに ✅。押した効果を後の検証で確かめれば赤になるが、このボタンは効果が `drawer=` に残らない SUT なので確かめにくい
- 優先度: 中 — 誤った緑(警告付き)
- 費用: 重 — 見込み・不確か: 覆いが押せない入れ物(header container)のときだけ撃つ割れの理由と、`pinned-band` の分類の条件の両方が未読

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 amax F2・phys F2
- 観測(Emulator・amax F2): M1Max Pixel 10 Pro(Android 17)-01(DSL)・-03(MCP)・E2EX-Android・ドロワー画面・横向き。DSL 1/1 `tap("#btn_open_drawer", scroll: .up, maxSwipes: 3)`・MCP 1/1 `tap "#btn_open_drawer"`(scroll なし)とも ✅、説明に `the target's centre is covered by #navigation_header_container, so this may have hit #navigation_header_container instead`(MCP は「the screen did not change after this tap」も)。木: `#btn_open_drawer (204,396 440x144)` は `#nav_view_drawer (156,348 1080x860)`(ドロワーの面・木の順で後 = 手前)の枠の中に丸ごと入り、中心 (424,468) は `#navigation_header_container (156,348 1080x190)` の上。押した後も `drawerOpen=true`・`drawer=none` のまま。同じ画面で覆いが押せる要素(`#drawer_item_inbox`)の回は「element stayed covered … nothing was touched」で断る(OI-609 の観測)ので、覆いが押せない入れ物のときだけ撃つ割れ
- 観測(実機・phys F2): Pixel 3a(Android 12・ジェスチャナビ)・E2EX-Android・ドロワー・横向き(2220x1080)。横向き 4/4(素の `tap("#btn_open_drawer")` でも同じ)で同じ注記付きの ✅ と trace の `main.drag` 1本(1124〜1154ms)。縦向きは 1/1 で ✅ のみ(ドラッグなし)。どの回も直後の `exist("#txt_drawer_header")` ✅ = ドロワーは開いたまま。trace: `keyboard-cover-lift {cover: #txt_drawer_header, coverKind: pinned-band, container: "0,253 2220x783"(= #drawer_layout), dragArea: "0,400 2220x636", jump: -111, outcome: retaken-still-covered, stillCovered: true}` + `slow-driver-calls {c01: "main.drag 1119ms"}`。Pixel 4a(Android 13)の DSL は縦 1/1・横 3/3 全部で同じ(4a は縦でもドラッグを撃つ・run 20261209-044354-490adf1e)。MCP の木(3a・縦 3/3・4a 横 1/1)は `#btn_open_drawer (44,297 407x132)` が `#nav_view_drawer (0,253 990x783)` の中に丸ごと入り、中心は押せない `#navigation_header_container` の上で、`drawer=none`・`drawerOpen=true` のまま
- 期待: 対象が丸ごと前面のパネル(ドロワー)の下なら、縦の一覧の `#queue_row_01` の形(「did not touch … its centre is covered by …(nothing was touched)」)と同じく撃たずに断る。少なくとも、送れない容器(ドロワーの枠)の上で「貼り付く帯から出す」ドラッグを撃たない
- 原因の観測: 観測済み(撃ったこと = 説明の「may have hit」と所要・trace の `pinned-band` 分類と `retaken-still-covered`・木の枠の包含)。断りに進まなかった理由はコード未読 = 推測(覆いを押せない other / staticText と見て「押せる覆い」の断りに当てなかった筋書き)。推測: `TapTargetGeometry.pinnedBandCovering`(TapTargetGeometry+TypeTarget.swift)が、容器が scrollable を申告した枠か(`isDeclaredScrollerFrame`、同じファイル)を見ずに押せない見出しの文字を帯と読む。trace の container `#drawer_layout` は木で scroll の申告なし
- 直し方: 原因を測る — 断りの分岐(押せない覆いの扱い)と `pinnedBandCovering` の条件を読み、固定コーパスで「帯」と読まれる件数の前後を突き合わせる
- 関係: OI-282 の「中心が覆われた対象を注意だけで押す」形の別の形か、a31ef12d8(覆いの裏の止めは探索の払いだけで、素の tap の「帯から出す」寄せは別の経路)の取りこぼしか。不明
- 直し(2026-12-11・ドラッグの部分): 貼り付く見出しを外す送り(`liftCoveredTarget` の `pinned-band`)を、容器が送れると申告された枠のときだけにした(MCP の `pinnedBandInDeclaredScroller` と同じ門)。実機 Pixel 3a・横向きの同じ手順で、足跡は `coverKind: overlay`・`outcome: no-jump` になり、ドラッグは撃たない(1/1)。11〜12月の結果の全数で、この門が止める `pinned-band` の送り 11 回はどれも外せずに終わっていた(`retaken-still-covered` 10・`no-drag-area` 1)。外せた回(14)は画素で読む別の段 `pinned-band-drawn` で、門の外。貼り付く見出しのシナリオは RN(Android・iOS inapp-boost)・View・UIKit の4構成で緑
- 据え置き(2026-12-11・材料が無い): 残りの「may have hit」の注記付きで押す形は、覆い `#navigation_header_container` が押せない入れ物だから断らない分岐(OI-671 と同じ)。押せない覆いがタッチを吸うかは木に無い(DR-145)。ブリッジが押せない覆いのタッチの扱いを申告できるようになったら見直す
- 検証の所要(2026-12-11): コードの読み 20 分・直しと単体テスト 20 分・デバイスでの確認(実機1本と貼り付く見出し4構成)約 10 分・過去の結果の突き合わせ 10 分

### OI-671 横向きの RN(Android)の「伸縮するヘッダ」で、`tap("#row_c_02", scroll: .up)` が見出しの板の裏に丸ごと入った行を、ツール自身が「中心は #txt_collapse_header に覆われている」と言いながら撃って ✅(行は選ばれない)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記つきの ✅。続く `textIs("collapse=row_c_02")` が `actual "collapse=row_c_37"` で赤になる(押した後の結果を確かめれば拾える)。縦向きは 4 SUT とも ✅(行が押される)
- 優先度: 中 — 誤った緑(注記付き)
- 費用: 重 — 見込み・不確か: OI-558(iOS 実機・CMP)と同根なら、木に手前の板の材料が無い側(測定済みで重い)。RN の塗り順の扱い・注記止まりの枝は未読

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 alocal F5
- 観測: 手元 Pixel 10 Pro(Android 17)-02・-03・E2EX-RN の「伸縮するヘッダ」・横向き・`tap("#row_c_37", scroll: .down)` の後。DSL 1/1(run 1a7783fd の Alocal9_見出し.S0010・`tap("#row_c_02", scroll: .up, maxSwipes: 8)` が ⚠️ の注記だけで ❌ にならず、続く `textIs("collapse=row_c_02")` が `actual "collapse=row_c_37"` で赤。注記「its point was inside #txt_collapse_header, which is in front of the target」)+ MCP 5/5。MCP: `ok (13749〜14123ms) (resolved to #row_c_02 (button) / the target's centre is covered by #txt_collapse_header, so this may have hit #txt_collapse_header instead / the default swipe moved nothing, so the search swiped inside the only vertically scrollable area …) (warning: the screen did not change after this tap …)`。後の木: `#row_c_02 (48,300 2760x119)`・`#txt_collapse_header (48,311 2760x75)`・`#txt_collapse_result = collapse=row_c_37`(変わらない)。スクリーンショットでは見出しの板(y≈300〜465px)の下から「行 C03」が出ていて「行 C02」は1画素も見えない
- 期待: 人が押せない行なので撃たずに断る(View の同じ形は「did not touch … its centre is covered by …」で断る)か、払って行を板の外へ出してから押す
- 原因の観測: 観測済み(ok の文が覆いを名指している = 木に覆いの材料があり当たり判定もそれを見たが撃った)。撃つ・断るを分けた条件(RN の塗り順の扱い・注記止まりの枝)はコード未読 = 推測
- 直し方: 原因を測る — 注記止まりで撃つ枝と、View で断る枝の条件の差を読む(OI-558 の Android・RN の形)
- 関係: OI-558(実機 iPhone xcuitest の E2EX-CMP の同じ画面の形)の Android・RN の形
- 原因の観測(2026-12-11・コードの読み): 撃った分岐は確定 — RN の Android は塗り順があり `TapTargetGeometry.coveredTouch` を通るが、覆い `#txt_collapse_header` は押せない文字で、押せる親へ持ち上げられず(`liftedToOperableParent`)nil に戻り、「may have hit」の注記を付けて撃つ(押せない覆いで断らない分岐は、押せない見出しの容器を覆いと読み違えて断っていた反例 `CoveredTouchPartTests.testNonOperableCoverIsLeftToTheOldPath` のため)。送りで外さなかったのも押せない覆いだから(`uncoverScrollJump`)
- 据え置き(2026-12-11・材料が無い): 押せない覆いでも断るには、その覆いがタッチを吸うかが要るが木に無い(Android の View は押せない ViewGroup のタッチを裏へ通し、RN の素の View は受ける = 同じ木の形でフレームワークによって逆)。材料の無い重なりの判定を足さない決定(DR-145)に当たる。押せない覆いのタッチの扱いをブリッジが申告できるようになったら見直す

### OI-604 横向きの SwiftUI で、末尾まで送った一覧への `scrollToTop()` が ✅ だが一覧は先頭へ戻っていない(注記は「already at that edge」の可能性を言う)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 要注意 — 注記つきの ✅。後の検証(`exist("#row_01")`)で赤になる。横向きでは SUT の配置で一覧が潰れる(下記)
- 優先度: 中 — 注記つきの誤った成功(横向きの潰れた一覧に限る)
- 費用: 重 — 測った結果: 材料は in-app のプロセスにだけある(下の「材料の測定」)。直すにはブリッジの申告の欄・版上げ・端送りの判定・全 SUT のデバイス実行が要り、半日程度の見込み

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の ilocal F8(-03・E2E-SwiftUI・スクロール画面 `#list_rows`・DSL・再現 2 回中 2 回)
- 観測: `tap("#nav_scroll")` → 縦で `scrollToTop()`(動かない = 先頭なので正しい)→ `scrollToBottom()` ✅ → `scrollToBottom()`(動かない = 末尾なので正しい)→ `rotateTo(.landscape)` → `scrollToTop()` ✅ + 注記 `the visible content did not move during 1 swipe(s) — the list was either already at that edge, or the swipes did not reach a scrolling list (pass scrollFrame: to aim at the list)` → `rotateTo(.portrait)` → `exist("#row_01")` ❌。失敗時の木(縦に戻した後): `#txt_scroll_top` = `top=row_33`・`#list_rows` の中は row_32〜row_40(末尾のまま)
- 原因の観測: 観測済み: 2 回目の run(横向きの `scrollToTop` の後に `exist("#row_01", scroll: .up)`)の失敗時の木は 874x402 に `#list_rows` が無く、row_33〜row_37 が見出し・カルーセル(`#carousel_tags` 78,218 718x56)・タブ(y 320)と重なる位置で木に居る = 横向きでは一覧が高さ 0 近くに潰れる(SUT の横向きの配置)。人も横向きでは一覧を送れない。探索は `nothing moved at all … the tool cannot tell which` と正直に失敗し、カルーセルを `scrollFrame` に案内する = 同じ事実(一覧が先頭でない: `top=row_33`)に対し `scrollToTop` と探索の判定が割れる。7069b8bbf の直しは「no swipe was sent」の文言だけで、今回は 1 本送っている
- 直し方: 選択肢 ①一覧が先頭でない事実があるのに ✅ にしない(払いが一覧に届かなかったなら失敗にする・一覧を推定して送る)②注記だけ直す(直前の `scrollToBottom` で端に着けた事実と「already at that edge」の可能性を並べない)
- 原因の再観測(2026-12-07・コード): ✅ の注記は `StepExecutor+DirectActions.swift` の端送りの終わり(`reachedEdge, sentSwipes > 0, !contentEverMoved`)が出す。端と確定した根拠は「署名の不変が `unchangedRoundsForEdge` 回続いた」だけで、木に一覧が居なければ(横向きで潰れた一覧は `#list_rows` ごと木に無い)払いが一覧に届かなかった事実と、既に先頭だった事実を見分ける材料が無い。見分けに使える物は ①端の申告(`DeclaredScrollEdge`・`scrollExtent`)= 一覧が木に居ないので無い ②別のステップ(前の `scrollToBottom`)の記憶 = 回転・遷移をまたぐと前提が崩れ、ステップ間の状態を判定に持ち込む形になる ③SUT の文字(`top=row_33`)= 特定アプリの形。どれも判定の根拠にできない。「木に容器が居ないときは失敗にする」へ倒すと、容器を申告しない構成(iOS の in-app の多くの一覧・既に先頭の一覧への `scrollToTop`)の正しい ✅ が赤になる(反例を同じ材料で見分けられない = MN-108)ので入れない
- 直し方の見直し: 選択肢 ①は材料が無く見送り(上)。材料の候補: ブリッジが「潰れた・高さ 0 の一覧」を申告する・端送りの前後で撮る絵の変化。注記は既に両方の可能性を並べており、この回の誤りは注記でなく ✅ の側
- 検証の所要(2026-12-07): コードの読み(判定の根拠の洗い出し)のみ 約 20 分・デバイス実行なし(材料が無いと判断して直さず)
- 材料の測定(2026-12-08・手元 -01・inapp-boost の SUT を MCP で同じ形にした後、`xcrun lldb --batch` でアプリへ attach して読む): 横向きで潰れた `#list_rows` の実体は **UITableView の frame (0 0; 718 0)(高さ 0・clipsToBounds)・contentOffset y=1844.7・contentSize 718x2240** = in-app のプロセスには「先頭でない・高さ 0 の一覧」という材料がある。木に居ないのは in-app のスナップショットが見えている広さ 0 の要素を落とすため(`InAppBridge/Sources/InAppSnapshot.swift` の `guard visible.width > 0, visible.height > 0`)。XCUITest の木にも居ない(MCP の ft_rotate の木)。残る決め: ①ブリッジが高さ 0 のスクロール容器を(端の申告 `scrollExtent` つきで)載せるか ②載せたときの scrollToTop / 探索の扱い(「一覧が高さ 0 に潰れて送れない」で赤にするか)。①は木の形が全 SUT で変わる(ブリッジの版上げ・全 SUT の E2E)。xcuitest モードには同じ材料が無い
- 検証の所要(2026-12-08): 再現(MCP 3回)と lldb での読み 約 15 分

**据え置きの理由(2026-12-08・DR-295)**: 直しても赤にできるのは inapp-boost モードの UIKit / SwiftUI の一覧だけで(xcuitest モードには材料が無い・Compose / Flutter の一覧は UIScrollView でない)、観測は自前の SUT の横向きの配置で一覧が高さ 0 に潰れた形だけ(同じ画面の絵で一覧が描かれないことは OI-427 で確認済み)。✅ には「端に着いていたか、払いが一覧に届かなかったか」の注記が付き、一覧の中身を確かめる後の検証で赤になる。費用(ブリッジの欄の新設と全 SUT のデバイス実行)に見合わない。実アプリで一覧が高さ 0 に潰れる形を観測したら見直す

### OI-435 「既定の払いが動かなかったので画面に1つだけの領域の中を払い直す」救済が、同じ枠に scroll の節が重なる木(View のページャ)・id と scroll が別の節の木(Flutter)・RN のスクロール画面で出ず、横の `tap(scroll: .right)` が赤(CMP だけ救済が出て緑)
- 状態: 再現済み
- 確認: cec0cba12(2026-11-29)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 枠なしの `scroll: .right` の払いが縦の一覧の行を押す副作用が、赤にも救済の緑の中にも残る。`scrollFrame:`(`#pager_main`・`#carousel_tags`)を付けると避けられる
- 優先度: 中 — 払いが縦の一覧の行を押す副作用が緑の中にも残る(View)・CMP の Android は救済に入らず赤

出典: 探索的テスト(2026-11-29 の4周目・版 cec0cba12・`_work/explore-20261129/`)の r4-aultra F2・r4-alocal F5
- 観測①(ページャ・r4-aultra F2): M1Ultra -02/-03 の E2EX のページャ(縦向き・ページャは y 396〜1116 で画面中央 y=1428 の外)で `tap("#btn_page_3", scroll: .right)` が View・Flutter・RN で「nothing moved at all … A scroll area matching this direction is declared on screen (scrollFrame: "#pager_main") … [moved 0 of 1280]」で赤(各 1/1・MCP の `ft_scroll_to` も 1/1)。CMP は「(the default swipe moved nothing, so the search swiped inside the only scroll area on screen instead …)」の注記つきで緑(1/1)。木: View は `pager_main scroll (48,396 1184x720)` と同じ枠の無名の `collectionView scroll`(ViewPager2 の内側の RecyclerView)の2つ・Flutter は `other id=pager_main (0,324 1280x720)`(scroll の宣言なし)と同じ枠の無名の `other scroll` の2つ・CMP は `pager_main` が id と scroll を兼ねる1つ
- 観測②(r4-alocal F5): 手元 Emu-01 の E2E-RN のスクロール画面(縦の `#list_rows` と横の `#carousel_tags`)で、`scrollRight` を2回撃った後の `tap("#tag_15", scroll: .right)` が「element not found after 8 scroll(s) … not in the tree (moved 0 of 1280)」で赤(1/1・未反復。案内は `withScrollRight(scrollFrame: "#carousel_tags")`)。CMP・View・Flutter は救済の注記つきで緑。RN の木は見ていない
- 材料不足: 救済の分岐(払い直し先を一意のときだけ選ぶ `ContainerGeometry.uniqueScrollContainer`)に入ったか・どの数え方で外れたかは取っていない(木の形だけ観測)
- 次の一手: 失敗の回に救済の候補の数を trace に残すか、同じ枠の入れ子と id の別の節を数えた結果をコードで確かめる
- 関係: OI-58(払い直し先は払う軸で絞った上で一意のときだけ)
- 検証の所要: 項目ごとの時間は所見に無い(4周目 = 約55分の探索の中で測った)
- 関係: 枠なしの横の払いが縦の一覧の行を押す形と同じ根。この項目の赤は、最初の払いが行を押した文字の幅の変化を「動いた」と数えて救済に入らなかったことによる(下の測定)
- 決定(2026-11-30・DR-250): 始点は変えず、横の払いの始点が縦の一覧の押せる行に落ちるときに注記する(「a horizontal swipe there can be taken as a tap」)。E2E-RN の `tap("#tag_15", scroll: .right)` と E2EX-Android のホームの `scrollToRightEdge()` で注記が付くことをデバイスで確かめた。赤は変わらず、失敗文が `scrollFrame:` を案内する = 据え置き(救済の門は DR-190 のまま)
- 再発(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r3-imax): E2EX-iOS(SwiftUI)のページャで縦向きの `tap("#btn_page_2", scroll: .right)` が赤(標準 3/3・AX 3/3)、E2E-iOS のカルーセルも 1/1。失敗文は `scrollFrame` を案内する = SwiftUI の iOS も救済が出ない側
- 追記(探索 2026-12-04): 再発(探索 2026-12-04・r2-aultra F3・F4): ①E2E-CMP の Android(縦向き・M1Ultra -03)で枠なしの `tap("#tag_10" / "#tag_17" / "#tag_20", scroll: .right)` が最初の払いで縦の一覧の `#row_05` を押し(selected=row_05)、救済に入らず約 3.8 秒で赤(4/4)。失敗文は「the scroll area reached its end — raising maxSwipes will not help」で `scrollFrame:` の案内なし(「the swipe started on #row_05 inside a list that scrolls only vertically … can be taken as a tap on it; to swipe a horizontal area, name it with scrollFrame:」の添え書きだけ)。「moved 149 of 1280, content went right」は押された行の表示の変化を数えたもの(失敗時のスクショは `selected=row_05`・カルーセルは タグ 01〜03 のまま・trace は container none・contentEverMoved true)。`select("#tag_17" / "#tag_10", scroll: .right)` の後の `textIs("selected=-")` は `selected=row_05` で赤(2/2)。OI-435 の時点では CMP は救済で緑だった。②E2E-Android(View・縦向き・-03)で同じ3本が救済で緑(9.6〜11.8 秒・注記 `scroll-redirected-to-container` と「the swipe started on #row_05 … can be taken as a tap on it」)だが、`#txt_row_selected` が `selected=row_05` のまま(3/3)= 払いが行を押した副作用が緑の中に残る(DR-250 は「始点は変えず注記する」と決めた形)。E2E-RN は `select(…, scroll: .right)` の後に `selected=row_04`(2/2)。E2E-Flutter は救済で緑・selected=- のまま(3/3)。③既知の再発: E2EX-Flutter のページャの枠なし `tap("#btn_page_3", scroll: .right)` が「nothing moved」で赤・案内 `#pager_main`(1/1)・E2E-RN のカルーセルも同じ(2/2)。次の一手の候補: ①②の「払いが縦の一覧の行を押す」副作用は 縦の払いが横のカルーセルの項目を選ぶ形(2026-12-05 にブリッジの軸の申告で断るよう直した)の逆向きの形で、始点が容器の外 = OI-58 の形。優先度の見直しを検討する(②は View で緑の中に副作用が残る)。材料の追加(3周目 r3-aultra・原因を観測): ①CMP が救済にも案内にも入らない理由: 枠なしの探索の払いはブリッジ既定の path なし `/swipe` で、`ScrollStartCover.androidDefaultSwipeStart`(`Sources/FTCore/ScrollStartCover.swift:44-53`)= 横は 0.8→0.2・縦は画面中央。画面 1280x2856 の scroll: .right の始点は (1024,1428)。`#row_05`(48,1293 1184x168)が y 1428 を含み、カルーセル `#carousel_tags`(48,2355 1184x180)は 900px 以上下 = 既定の始点は縦の一覧の行の上に落ち、カルーセルには触れない。r2 の結果 JSON の trace は `contentEverMoved: true`・`container: none`・`reason: content-unmoving`・`swipes: 3`・`lastSend: swipe`(`container-redirect-swipe` ではない)で、round 1 の「moved 149 of 1280, content went right」= 行が押されて表示が変わったのを動いたと数えた。払い直しの門は `StepExecutor+ScrollSearch.swift:1806` の `!contentEverMoved`、案内を出さない門は `StepExecutor+ScrollSearchMessages.swift` の `sweptToItsEnd = stoppedUnmoving && contentEverMoved` が真だと `directionMatchedScrollFrameCandidate` を捨てる(「動いた末に止まった = 端まで送った容器自身」)= 押された行の表示の変化 1 回が「端まで送った」に数えられ、案内と救済の両方を同時に止めている。②View(r2 F4)は回し直し(-03・1/1): `tap("#tag_17", scroll: .right)` ✅ 9.9 秒・trace `container: 48,2355 1184x180`(`#carousel_tags`)・`contentEverMoved: true`・`lastSend: swipe`・`swipes: 9`・`reason: found`・注記は「the swipe started on #row_05 … can be taken as a tap」だけで `scroll-redirected-to-container` は無い = この回は枠なしの既定の払い(始点 #row_05 の上)のままでカルーセルが動いて見つかった(払いごとの記録が無く、どの払いが行を押したかは材料不足)。①の「行の表示の変化を『動いた』に数える」(contentEverMoved の数え方)が直す対象(払いが縦の一覧の行を押す副作用が緑の中にも残る)。この入口は 「容器が複数のときの案内」(12/4 に直した)(複数の同軸の容器の選び方)と同じ始点の固定の高さ(`androidDefaultSwipeStart`)が根
- 直しの経過(2026-12-04): 据え置き: trace に「動いた」と数えた変化がどの要素のものか(行の押下か容器の送りか)が残らず、見分ける材料が無い。`sweptToItsEnd` の抑えを `container: none` で外すと OI-192 の型(従っても赤の scrollFrame の案内)を作る。同じ軸の容器が複数ある画面の案内は 「容器が複数のときの案内」(12/4 に直した) の直しで出るようになった(縦の一覧 + 横のカルーセル1つのこの形は対象外)。次の一手: trace の払いごとに、変化した要素(押された行か容器の中身か)を残す測る口を足す

- 再発(2026-12-06・版 986cb4e20・amax F2): M1Max の E2E-RN の Android で枠なしの `tap("#tag_15", scroll: .right)` が赤・失敗の払いで縦の一覧の `#row_04` が押された(selected=row_01 → row_04。1/1)。`withScrollRight(scrollFrame:)` なら緑・Flutter は `scroll-redirected-to-container` 付きで緑
- 再発(2026-12-07・探索 aultra): E2EX-RN(Android・縦・-02)のページャで枠なしの `tap("#btn_page_3", scroll: .right)` が「nothing moved」で赤・案内 `withScrollRight(scrollFrame: "#pager_main")`(1/1)。
- 再発(2026-12-14・探索 r4 ilocal・aultra F1): iOS(inapp-boost)の E2EX-iOS・Flutter・RN・CMP のページャで枠なしの `tap("#btn_page_3", scroll: .right)` が「moved 0 of 402」で赤(4/4)・E2E-iOS と E2E-RN の横の棚も同じ(Flutter・CMP の棚は救済で緑)。CMP の棚は `.right` の緑の直後の `tap("#tag_02", scroll: .left)` が赤(1/1)。Android の E2EX のページャの最後のページからの `exist("#txt_page_1", scroll: .left)` は CMP だけ救済で緑・Flutter と RN は赤(各 1/1)。`scrollFrame:` を付けると届く

### OI-481 Apple マップ(iPad)の地図モードのボタンが、ツールのどの押し方でも開かない(木にメニューが出ないのではなく、メニューが開かない)
- 状態: 再現済み
- 確認: a424baa4c(2026-12-02)
- 属性: 据え置き・材料が無い
- 運用: 回避不可 — その切り替えを確かめるシナリオが書けない(iPhone では押せる)
- 優先度: 低 — 標準アプリの1画面

出典: 評価 14回目の s_maps_ipad(iPad Air 11-inch -01)。評価の報告では「押した後の木に選択肢が出ず、スクリーンショットでも地図は標準のまま・ポップオーバーが写らなかった」
- 観測(2026-12-02・評価と同じ iPad Air 11 -01・一時シナリオ): `#SettingsButton.Explore`(`button "地図モード" (756,48 48x48)`・絵の地図アイコンの位置と一致)を
  inapp-boost(in-app の activate が効かず合成のタッチ。注記は中心にステータスバーの背景のビューが重なると言う)・xcuitest のタップ・1 秒の長押しで押しても、
  2 秒後の絵は押す前と同じ(暗転もポップオーバーも無い)・木にも「航空写真」等が出ない。同じ列のすぐ下の `#UserLocationButton` を xcuitest で押すと
  位置情報のダイアログが出た = その位置までタッチは届いている
- 据え置き(2026-12-02): 木の問題ではなく、ツールの3つの押し方のどれでもボタンが反応しない。人の操作(Simulator のクリック)で開くかは確かめていない
  (確かめるならデスクトップ操作が要る)。人の操作でも開かないならアプリ側・開くならタッチの合成の差で、どちらも木からは分けられない
- 検証の所要(2026-12-02): iPad Air 13 での空振り 約8分 + -01 での両モード・長押し・隣のボタンの確かめ 約12分

### OI-484 Android の木で、一覧の縁で切れた行の枠が見えている部分へ詰めて申告される(縁の行の寄せを Android にも効かせるかは据え置き)
- 状態: 再現済み
- 確認: 6f15ec720(2026-12-02)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — 寄せが要る形では `scrollTo` の後の確かめが赤にする(縁で切れた行を探し当てたと読んで次の操作へ進む)
- 優先度: 低 — Android の回帰で縁の行による赤は未観測

出典: 2026-12-02 のコードレビュー。縁で切れた行の寄せ(scrollTo の見切れの門の `flushClipEstimate`)は Flutter の in-app の木だけに効かせた(`treeTrimsFramesToVisibleSlice`)
- 観測(2026-12-02・Android Emulator・E2E の4 SUT のスクロール画面 `#list_rows`・`fleetest snapshot --platform android`): 行の全高は 168px。
  View: 下の縁 `row_11 (48,2301 1184x54)`・上の縁 `row_01 (48,621 1184x90)`(容器の上端 621)= 両縁とも見えている帯へ詰める。
  RN: `row_01 1184x98`(容器の上端 745)・`row_10 1184x65`(容器の下端 2306)= 両縁とも詰める。Flutter: `row_01 1184x93`・`row_11 1184x99` = 両縁とも詰める。
  CMP: 下の縁は `row_11 1184x78` と詰めるが、上の縁は `row_01 (48,588 1184x162)` = 容器の上端 660 より上へ全高に近いまま出る(詰めない)
- 据え置き(2026-12-02): 詰めた枠は判定の材料として揃ったが、同じ型・同じ幅の本当に低い行(見出しの行など)が縁に付いた形と木だけでは見分けられない
  (MN-108 の反例)。上の縁で取り違えると一覧の先頭で引っ張って更新を撃ちうる。Android では見えている帯の中心を押すので押し先は同じ行に当たり、
  症状(縁の行で止まって次の確かめが赤)も未観測のため門は広げない。見直すのは Android で縁の行に止まった赤を観測したとき(そのときは CMP の上の縁を除く)
- 検証の所要(2026-12-02): 4 SUT の縁の行の採取 約15分(MCP が使えず CLI の snapshot と adb で操作)

### OI-298 inapp-boost の `swipeBy(dxRatio: -0.6)` が CMP の iOS で行を払い切り、削除を確定させる(作成時の XCUITest では途中で止まる。flick も同じ型)
- 状態: 再現済み
- 確認: 91c8c035e + 作業ツリー(2026-11-19。RR-8.3 の実装)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — 本番と同じモードで確かめ、ボタンを出すだけなら flick ではなく小さめの比率の swipeBy(docs の gestures の注意点・known_caveats に記載)
- 優先度: 高 — 誤った操作

出典: シナリオ作成の評価 4回目(2026-11-19・`_work/scen-eval-20261119b/`。67 セッション・本番 98 回・延べ 482 本・緑 442。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・本番のログは `logs/run-*.log`)
- r9_e2ey_cmp_ios(E2EY-CMP の途中まで払うスワイプ)の `swipeBy("#sw_row_1", dxRatio: -0.6, dyRatio: 0)`: 本番(inapp-boost)で手元 Sim -08/-09 と M1Max の 2 回 × 2 本 = 4 本とも赤。失敗時の木で払った行そのものが消え、エコーは `action=row1:delete`・`rows=5`(全部払ったときの動作)。swipeBy は ✅ と報告した。作成時の XCUITest(`ft_run_scenario`)では緑
- 原因: 結果(削除が確定)は観測・機構は未観測(in-app の `/drag` が速さで決まる部品にどう効いたか = 終点・速さ・指を離す瞬間)
- 次の一手: in-app の /drag で払った速さと距離を XCUITest の払いと並べて測る(「終点で止める」案は inapp-drag-selfrendered の決定で不採用)
- **測定(11/19 21:0x・手元 Sim -08/-09・同じ swipeBy の比率だけ変え、払った 2 秒後の結果)**: inapp-boost は `-0.3`・`-0.4` でボタンが出て止まり、`-0.5`・`-0.6` で `action=row1:delete`(削除まで走る)。xcuitest は 4 つとも止まる。行は Compose の `AnchoredDraggable`(Closed / Actions = -160dp / Full = -行幅)で、Actions を越えて離したとき離す速さが閾値を越えれば Full へ走る。in-app の /drag は位置も速さも届け、XCUITest の合成は最後の移動が離す操作と同着になり Compose が捨てる(inapp-drag-selfrendered の 10/22 の測定と同じ)= **人の指に近いのは in-app 側**。作成時の確認(MCP は iOS で常に XCUITest)だけが止まって見え、AI は `-0.6` を「途中まで」と書いた
- 決定: in-app の /drag を終点で止める直しは不採用の決定どおり(速さで決まる部品を壊す)。docs(gestures の注意点・known_caveats)に「離す速さで結果が変わる部品はモードで割れる・本番と同じモードで確かめる・ボタンだけなら小さめの比率」を足した。スキルの「完了の前に本番と同じ経路で回す」(DR-196)が効く形(評価は `ft_start_run` を禁じた構成)
- 評価 5回目(11/21・`_work/scen-eval-20261121/`): e2ey_flutter_ios(Flutter の iOS・作成時の XCUITest)で、`swipeBy` の大きい比率が Dismissible を削除まで走らせ、snapshotAfter は行のボタンが並んだ中間の状態を返した(シナリオでも `exist "#btn_sw_archive_1"` が赤・既に action=row1:delete)
- 評価 9回目(11/23 夜・`_work/scen-eval-20261123b/`): e2ey_cmp_ios の `flickRightToLeft(scrollFrame: "スワイプ行 1")` が本番(inapp-boost)で M1Max 2回・手元 Sim -08 1回とも、続く `exist "#btn_sw_delete_1"` は ✅・`tap "#btn_sw_delete_1"` が「見つからない」の赤。失敗時の木は `action=row1:delete`・`rows=5` = 払いが削除まで走り、`exist` は消えていく行のボタンを読んだ(払った後に「スワイプ行 1」が木に無いことも測定で確認)。作成時の MCP(XCUITest)はボタンで止まって緑。flick(速い払い)でも同じ型。docs の「途中までのスワイプ」と「スワイプで削除」を相互に参照させ、速い払いは削除まで走りうると書いた

### OI-216 xcuitest モードで、貼り付く見出しのリストの行への tap が何も起こさないまま ✅(E2EX の Flutter・iOS。RN は XCTest の押す点で直した)
- 状態: 再現済み
- 確認: 69f3cfe5b(2026-11-11)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 要注意 — Flutter・iOS は tap が ✅ で、後続の結果の検証が赤になる(文言が見出しを名指して直し方を言う)。RN は直した(下の更新)
- 優先度: 中 — 押した後に結果を確かめるシナリオなら赤にできる

出典: `_work/xcui-20261111`・`_work/fix215`(11/11 の xcuitest の3スイート)。E2EX の「貼り付く見出しのリストを扱えること」S0010 で、`tap("#row_s_F3")`・`tap("#row_s_B1")` が ✅ のあと `textIs("#txt_sticky_result", …)` が赤(「the preceding tap … did not change the screen at all」。Flutter は `found by sweeping back after overshooting it` の注記付き)。inapp-boost モードは緑。
- 手元の8台へ配った率: E2EX-Flutter は HEAD(69f3cfe5b)2/8・縁から少しはみ出した要素の寄せを遅いドラッグにした版 2/8、E2EX-RN は HEAD 3/8・その版 5/8 = その直しの退行ではない。E2EX-iOS は 11/11 の xcuitest の回帰で M4Max の1本が赤(回し直し 2/2 緑)
- **原因(11/11 に観測)**: 赤の回は全部、撃った時点の行の中心が貼り付く見出しの帯の下にある(Flutter: `#row_s_F3` 170..187 / 170..215 / 175..231 の中心が、絵で y 約 170〜206 の見出し F の帯の下。木の見出しは文字の枠 `#hdr_F` 16,180 83x20 だけ。RN: `#row_s_B1` 161..205 の中心 183 が `#hdr_B` 156..189 の中)。中心を撃つと見出しに当たる。見出しの下から送り出す段(`TapTargetGeometry.pinnedBandCovering` → `liftCoveredTarget`)は 6fd0771f4(11/5・OI-170 の決定)から塗り順のある木だけ = xcuitest モードの木では飛ばされる。11/1 の印の後に入った門なので、出始めの時期と合う。探索が止まる位置で見出しに掛かるかが決まるので率が割れる
- **決定の残り半分が届いていない**: OI-170 の決定は「中心を撃ち、後続が赤なら失敗の文言が覆いを名指して直し方を言う」(`coveredTouchHint`)。疑いを控える元(`coveredTouchPlan` の `advisoryKind` の `.overlayCovering` と `otherLayerCoverCandidates`)に貼り付く見出しの形が無いので、赤の文言は「画面が全く変わらなかった・飲まれたかシステムアラート」だけ
- ①(11/11 済み): 控える元に `pinnedBandCovering` を足した(文言だけ・決定の範囲内。`OtherLayerHitTestWiringTests.testFailureAfterATapUnderAStickyHeaderNamesTheHeader`)
- ②の材料は無い(11/11 に測定): XCUITest の `isHittable` は見出しの下の行にも true を返す(Flutter: `#row_s_A0` 179..235 の中心 207 が `#hdr_A` の帯 170..210 の下・RN: `#row_s_A0` 162..206 の中心 184 が `#hdr_A` 157..190 の中。どちらも中心を撃つと `sticky=none` のまま = 見出しに当たった。対照の `#row_s_A1` は押せた)。true は見出しの下を見分けられないので門にできない = 送り出しは戻さない(OI-170 の決定のまま)
- 印の扱い(11/11 ユーザー決定): このシナリオは xcuitest モードで探索の止まる位置しだいで赤になる(手元8台で 1〜5/8)ので、xcuitest の印の条件からだけ外す(`Scripts/mark_exclusions.py`。シナリオは回し続け、外した赤は名指す)。失敗の文言は①で見出しを名指して直し方を言う
- シナリオの扱い(11/17 ユーザー決定): SUT のシナリオを「見出しに掛からない位置まで送ってから撃つ」形に書き換えない(罠が試験から見えなくなる)。今の形(赤 + 見出しを名指す文言)で確定。送り出しを戻すのは XCUITest の木に塗り順の材料が出たときだけ(DR-145)
- 11/19 の回帰(`_work/rr83-impl/regress3`): E2EX-CMP の xcuitest で「伸縮するヘッダ」の `tap("#row_c_37", scroll: .down)` が ✅ のあと結果が `collapse=none` のまま(「the preceding tap … did not change the screen at all」)。同じ日の他の2回の回帰では緑 = 同じ系統の断続(送りの後のタップが飲まれる)
- 観測(2026-11-25・全マシンの回帰と手元 Sim の反復・E2EX-RN の xcuitest モード `貼り付く見出しのリストを扱えること.S0010`): `tap("#row_s_B1", scroll: .up)` の探索が行を貼り付く見出し `#hdr_B (16,157 370x33)` の下(行 `(32,163 338x44)` = 中心が見出しの帯の中)で止め、tap が見出しに当たって ✅・続く `textIs` が赤(回帰で1回)。手元の反復は今日の前のコミット 90fb61a66 で 6/8 緑・今日のコード(29c559d73 とXCUITest ランナーの keptDepth の変更)で 4/11 緑 = どちらも揺れる。差は回数が少なく偶然と区別できない(据え置きのまま。率が下がり続けるなら探索の止まり方を測る)
- 棚卸し(2026-11-25 夜): 新しい材料なし(xcuitest モードの木の形)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): RN は見出しの枠が行の中心に重なるので DR-233 の撃つ前の OCR が働きうる(xcuitest で注記が付くかは未測定)。Flutter は見出しの枠が文字の箱だけで中心に重ならない = 候補が無い
- 材料の測定(2026-11-26・手元 Sim 8台へ `--broadcast`・E2EX-RN・xcuitest): 赤 6 台は全部、`tap("#row_s_B1")` に押す前の OCR の注記 `tap-target-drawn-over`(行の枠に見出しの文字が描かれている = DR-233)が付き、緑 2 台には付かなかった(6/6・反例 2/2)。失敗文は `#hdr_B` を名指して送り方を言う。RN の材料は撃つ前に取れている = 送り出す・断るへ上げるのは DR-233 の見直しの条件(全体の回帰で誤検知 0)を満たしてから。Flutter は見出しの枠が文字の箱だけで中心に重ならず候補が出ない(未測定)
- 検証の所要(11/26): 約6分(配って回す 約3分)
- Flutter の測定(2026-11-26・同じく8台へ `--broadcast`): 8/8 緑で行の中心が見出しの下に入る回が出ず、材料は未確認。緑の回の行のタップ 16 回に `tap-target-drawn-over` は付かなかった(誤検知 0/16)
- 検証の所要(11/26): Flutter 約5分
- 全体の回帰(2026-11-26 夕・489cb16・4 台・24 対象・1,189 本・全部緑。iOS は inapp-boost と Android): `tap-target-drawn-over` の誤検知 0 件(DR-233 の条件)。xcuitest モードは回帰に含まれない(上の手元8台の測定が RN の材料)
- 処理(2026-11-26・DR-234): xcuitest モードで撃つ前の OCR が見出しの文字を対象の枠に読めたら撃たずに断るようにした。手元8台へ配り、見出しの下に入った6台は `tap("#row_s_B1")` が「where its frame is, the screen shows the text of #hdr_B ("セクション B") … (nothing was touched)」で撃たずに赤、2台は緑 = 誤ったタップを撃たなくなった(赤の数は変わらず、赤になる位置が tap へ移り覆いを名指す)。残りは Flutter(見出しの枠が文字の箱だけで候補が出ない)と E2EX-iOS(未測定)
- 全マシンの回帰(2026-11-29 夜・60b0037b2・`_work/regress-20261129b/`): xcuitest モードで `貼り付く見出しのリストを扱えること.S0010` が2本赤 = M1Max の E2EX-Flutter(`tap #row_s_F3` の後 `sticky=none`・失敗文が `#hdr_F` を名指す)と M4Max の E2EX-iOS(`tap #row_s_B1` の後 `sticky=row_s_F3`・`#hdr_B` を名指す)。どちらも xcuitest の印の条件から外した型
- 全マシンの回帰(2026-11-29 深夜・0824b5a70・xcuitest モード込み・`_work/regress-20261129c/`): M1Ultra の E2EX-RN の xcuitest で `tap "#row_s_B1"` が「the screen shows the text of #hdr_B … (nothing was touched)」で撃たずに赤(DR-234 の形・1本)。他の 38 対象は全部緑
- 全マシンの回帰(2026-11-30・7a2db89a9・xcuitest モード込み・`_work/regress-20261130b/`): M1Max の E2EX-Flutter(`tap #row_s_F3` の後 `textIs` が赤)と M1Ultra の E2EX-iOS(`tap #row_s_B1` が赤)の xcuitest で `貼り付く見出しのリストを扱えること.S0010` が1本ずつ赤。どちらも xcuitest の印の条件から外した型
- 全マシンの回帰(2026-11-30 昼・f13cf06cc・xcuitest モード込み・`_work/regress-20261130c/`): M1Ultra の E2EX-RN の xcuitest で `貼り付く見出しのリストを扱えること.S0010` が1本赤。他の 35 対象は全部緑
- 全マシンの回帰(2026-11-30 午後・dc7f30d58・`_work/regress-20261130d/`): M1Ultra の E2EX-RN の xcuitest で同じ1本が赤
- 更新(2026-12-04): RN の分は直した — XCTest の `/hittable` の `hitPoint` が中心から外れ、どの覆いの枠にも入らないときだけ、その点を押す(DSL の `coveredTouchPlan` と MCP の `ft_tap` で共有。e3d9f1c7f・7469fb486 ほか)。実測(手元 -07): E2EX-RN の貼り付く見出しは hitPoint が見出しの外で、押すと `sticky=row_s_A0` ✅。xcuitest モードの E2EY-iOS・E2EY-RN の A13 は各 1/1 緑。残る Flutter は材料なしと確定: XCTest が返す点は中心のまま(E2EX-Flutter の貼り付く見出し・E2EY-Flutter の A13・CMP も同じ)で、中心を押すと `sticky=none`。帯・覆いが AX の当たり判定に載らない自前描画。次の一手はランナーの生の AX で帯が要素として在るかの測定(2026-12-04 の精査(コードの読み)・`_work/oi-no-material-review-20261204.md`)

### OI-205 Android の Flutter のオートコンプリートの候補への tap が選ばずに緑(a11y の枠が描画とずれる)・セレクタの末尾の空白ほか
- 状態: 再現済み
- 確認: ad54d899c(2026-11-10)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: ①要注意 — Android の Flutter で、キーボードを閉じた直後のオートコンプリートの候補への `tap` は、候補を選ばずに緑になることがある。選んだ値を検証する
- 優先度: 中 — ①は既定の経路の誤った成功(材料不足)

出典: `_work/explore-20261109e/findings-*.md`(44周目のやり直し・11/9)。①Android の Flutter で、キーボードを閉じた後の候補 `#auto_opt_japan` への `tap` が注記の無い ok で、候補は選ばれず上の欄に落ちる(alocal F1 MCP 4/4・DSL 1/1。木の候補の枠が描画より約 240px 上にずれていた = スクリーンショットで観測。Flutter 側かブリッジの写像かは材料不足)**据え置き**: ⑤(c9fdc9f54 で解消)CMP のドロップダウンを開いたまま欄へ `type` すると「add waitSeconds」を勧め、メニューの窓が前面なことを言わない(amax F1 4/4)⑥覆いの窓の下の欄で断る文の「go back」は、CMP の候補の窓を閉じない(alocal F2 1/1。「tap a neutral spot」は効く)⑦`textStartsWith=検索 `(末尾の空白)は「検索バー」に一致し、同じ意味の `検索 *` は一致しない(ilocal F1・im4)
- 11/9(45周目の材料採り・phys): ①のずれは **OS の a11y の木にすでにある**(ブリッジの `ft_snapshot` と `uiautomator dump` の枠が画素単位で一致・描画は約 600px 下・Flutter の窓は動かない。`SnapshotBuilder.java:571` は `getBoundsInScreen` をそのまま使う)= ブリッジの写像の誤りではない・木だけからは正しい位置が分からない。ずれの量は状態で 222〜718px(候補の祖先の Overlay の層の枠が a11y で上端 0 に固定されている関係)。CMP は候補が別の窓で枠と描画が一致。Flutter 側か Android 側かは材料不足
- 11/10(①の時間の推移): 手元の Emulator(Pixel 10 Pro -01・Android 17)で `type("#field_auto", "Ja")` → `hideKeyboard()` の後 20 秒置き、`fleetest snapshot` を 0.5 秒ごとに撮って枠を記録。**候補の枠は時間で直らない**(閉じた後の 40 秒間 `#auto_opt_japan` = y 1677・h 168 のまま)。欄 `#field_auto`(y 1752〜1920)は描画と一致し、候補の描画(スクリーンショット)は約 1931px から = 木は約 254px 上・木の候補の中心(約 1761)は欄の中 = tap は欄に届いて候補を選ばない。閉じる前も木 1296・描画約 1709 = 約 413px 上で、ずれはキーボードを閉じた後だけの事象ではない。待っても木は正しくならないので、観測できる事象を待つ直しは成り立たない。**木の外の材料(画素)が要る**: 撃つ前にその枠の画素にラベルの文字があるかを OCR で確かめる案(テキストの可視性検証を tap の前にも掛ける = 費用と適用範囲はユーザーの判断)。Flutter 側の既知の不具合は検索で見つからなかった
- 11/10(①の扱い・ユーザー決定): ツールでは吸収せず、制約として文書に書いた(ui_component_patterns の「現時点の制約」と FD-5.1 の表: 候補を押した後は選んだ値を echo で確かめる)。撃つ前の OCR の確かめは費用(全 tap)に見合わないので入れない
- 2026-11-25(⑤の再確認・手元の Emulator・E2EX-CMP のメニュー画面・1/1): 開いたままの `type("#field_fruit", "x")` の失敗文は「the app's own dialog window is in front of the screen (ポップアップウィンドウ) … close the dialog first — waiting will not bring back what is behind it」= アプリ自身のポップアップを名指して閉じるよう言う(11/13 の c9fdc9f54 で解消)。waitSeconds は勧めない
- 11/10(⑦ は据え置き): ⑦ は書き方で空白の扱いが割れる形(フィルタの値は項の端の空白を落とす = `#a && text=b` の書き方を許すため・ワイルドカードは項の中の空白を残す)で、どちらへ揃えてもセレクタの一致が変わる。11/9 のユーザー決定「セレクタの空白は今のまま」の範囲なので、決定が無い限り直さない
- 棚卸し(2026-11-25 夜): 材料の候補あり(枠が描画とずれる形)。対象の枠を OCR で読み、自分の文字が読めず別の要素の文字が読めれば手前を決められる(OI-387 の検知と同じ材料)。オートコンプリートの候補は重なる要素が木に無い形なので、この検知は当たらない(未測定)
- 次の一手の条件(2026-11-26): ①は、押す前の OCR を「対象の中心に、ラベル付きの別の要素が重なる」ときだけに絞れば、全 tap の費用にはならない(OI-170 と同じ形)。ただし 11/10 のユーザー決定(押す前の OCR は入れない)を変えることになるので、検証の側の同じ判定(`covered-by-front-element-read-on-screen`)の誤検知を全体の回帰で確かめた後に、判断をもらう
- 処理(2026-11-26・DR-233): ①は撃つ前に候補の枠を OCR で読み、欄の文字(値 "Ja")が描かれていれば注記 `tap-target-drawn-over` を付けるようにした(合否は変えない = 押した後の値の確かめが赤にする)。手元 Emu -01 で 3/3 注記が付いた。撃つ前に断る・描かれた位置を押す、へ上げるかは全体の回帰で誤検知 0 を確かめてから(⑤は 11/13 の c9fdc9f54 で解消。⑥⑦は従来の記載のまま)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): ①の材料(画素)は DR-233 の撃つ前の OCR で入っている。描かれた位置を押す・断るへ上げるのは全体の回帰で誤検知 0 を確かめてから
- 全体の回帰(2026-11-26 夕・489cb16・4 台・24 対象・1,189 本・全部緑。iOS は inapp-boost と Android): 撃つ前の注記 `tap-target-drawn-over` は 0 件 = DR-233 の見直しの条件(誤検知 0)を満たした。撃つ前に断る・描かれた位置を押すへ上げるかはユーザーの決定待ち
- 2026-11-26(DR-234): 撃たずに断るのは XCUITest が座標で撃つ iOS だけに決めた。①の Android の Flutter は今までどおり撃って注記(押した後の値の確かめが赤にする)
- 再発(2026-12-14・探索 r4 alocal F1): E2EX-Flutter(Android)の「入力の種類」のオートコンプリートで `tap("#auto_opt_jamaica")` が done なのに選ばれず `auto=none`(DSL 3/3・MCP 2/2)。キーボードを閉じた後の木の枠は (48,1845)(「国」欄に重なる位置)・adb の画面の文字は約 y=2170。E2EX-CMP・E2EX-RN は緑

### OI-211 xcuitest モードで、SwiftUI の隠れるバーを送って戻した後の FAB への tap が「行が手前」と断られる
- 状態: 再現済み
- 確認: コミット未記録(2026-11-10)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避可 — xcuitest モードだけ。既定の inapp-boost モードでは押せる。xcuitest モードで要るなら送らずに押す順に書く
- 優先度: 低 — 誤った赤(失敗文が手前の要素を名指すので沈黙しない)・既定でない経路

出典: `_work/explore-20261109l/findings-im4.md`(50周目)と 11/10 の測定。E2EY-iOS「スクロールで隠れるバー」で `scrollDown()` → `scrollUp()` の後、XCUITest の `isHittable` は FAB に false を返すが、同じ点への座標の tap は両モードとも FAB に届く(XCUITest の本物のタッチでも届く)= `isHittable` の答えの誤り。**inapp-boost モードは直した**: in-app の当たり判定 `/touchlands` が「対象に届き、覆いの候補のどれにも届かない」と言えたら撃つ(`TapTargetGeometry.touchClearsCovers`・注記 `touch-reaches-target-despite-hit-test`。測定: FAB の中心は FAB の view だけに届き、行の view〈PlatformGroupContainer〉には届かない。Flutter の半分のシートの裏の行は覆いにも届くので断るまま)。**xcuitest モードには in-app ブリッジが無く、この材料が取れない**ので断るまま。MCP の ref 経路(`otherLayerRefTouchRefusal`)も iOS は XCUITest の木の番号なので `/touchlands` に渡せず、モードに関わらず断るまま
- 戻す条件: XCUITest の側で本物のタッチの当たり先を答える手が見つかったら(公開 API には無い)
- 棚卸し(2026-11-25 夜): 新しい材料なし(xcuitest モードの木の形)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): xcuitest モードには本物のタッチの届き先を答える API が無い(`hitPoint` や点の要素も `isHittable` と同じ AX の当たり判定)。FAB は文字が無く OCR も効かない = 材料なしのまま
- 再確認(2026-12-14): E2EY-iOS の隠れるバーを xcuitest と in-app でテストに分けた。xcuitest の押す部分は S0040(`@Draft`。この項目を名指す)で、断りは 7/7 で同じ(「#row_h_11 is drawn over it」)。in-app の S0010 は押せる

### OI-210 iPhone Duo の折りたたんだ状態で、キーボードに押し上げられて上端で半分切れたテキストの検証が OCR の読み誤りで赤
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・材料が無い
- 運用: ①誤った赤(沈黙しない)— Duo の折りたたんだ状態だけ。上端で切れたテキストを検証するならキーボードを閉じてから
- 優先度: 低 — Duo だけの誤った赤

出典: `_work/explore-20261109k/findings-duo.md`(49周目・11/9)。①`ios-duo`(inapp-boost)で `fold()` の後に入力画面で `type(replace:)` すると、キーボードで画面が上へ押し上げられ、`#txt_echo_single`(枠 (16,-9 94x20) = 上端で半分切れている)への `textIs("single=fold2")` が「the text drawn there reads "single=1010a2"」で赤(duo F1 2/2。木の text と欄の値は期待どおり・開いた状態では 3/3 緑・同じシナリオの1周目は緑)
- 据え置きの理由: 原因は材料不足(上端で切れた絵の OCR の誤読か、切り出しの位置かを分ける材料が無い)

### OI-201 桁上限の欄への type で末尾が切れても注記の無い緑(iOS・Android の改行入り)・replace の読み返しの文言
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・材料が無い
- 運用: ①③要注意 — iOS で桁上限のある欄へ上限を超えて打つ `type`(Android は改行を含むセレクタ無しの `type`)は、末尾が欄に残らなくても注記の無い緑。打った値は `valueIs` / 画面の表示で確かめる ④合否に響かない
- 優先度: 中 — ①③桁上限で末尾が切れた `type` が注記の無い緑(`valueIs` で確かめれば赤にできるが知識が要る)。④は文言

出典: `_work/explore-20261109/findings-*.md`(41周目・11/9)。①iOS(inapp-boost)の桁上限の欄(OTP の 6 桁)へ上限を超える `type` が注記の無い ✅(im4 F1 15/15・SwiftUI・RN・Flutter。iultra F2 6/6。セレクタ無し・付き・replace とも。Android は注入器の読み返しで「did not keep the last N character(s)」を言う) ③Android の改行を含むセレクタ無しの `type` は、桁上限で末尾が切れても「did not keep …」が出ない(phys F2 5/5。読み返しが書いた文字列の先頭部分にならないので注入器が黙る = 整形と区別できない) ④replace の `type` で「whether the field was emptied could not be read back」と読み返した値が同じ行に並ぶ(phys F1 の追記 1/1。消去の段は焦点の欄を読めず、打鍵の段は注入器が読み返した)
- 据え置きの理由: ①iOS のブリッジは書いた文字列と欄の値を突き合わせて切れを言う経路を持たない。この画面は 6 桁で自動送信して欄が空に戻るので、読み返しで切れを見分けられるかも材料不足 ③注入器の判定を広げると整形(区切り・大文字化)を切れと誤認しうる ④消去の段と打鍵の段の別々の事実で、どちらも誤りではない
- 追記(2026-12-13・探索 r3 ilocal2 F2): ①の形が `type-consumed-by-app` の受理で続く — 手元 iPhone 18 Pro(iOS 27.2)-04・inapp-boost・E2EY-CMP / E2EY-RN / E2EY-Flutter の OTP(6 桁で自動送信)へ `type("#field_otp", "1234567")`・`"1234"` + `"5678"`(DSL 計 4/4・run-20261213-035518-c69bc604 ほか)が、行に注記なし(Flutter は容器の注記だけ)の ✅・結果 JSON の notes に `type-consumed-by-app` だけ(note なし)・後段の `otp=123456` ✅ = 7 桁目以降はどこにも入っていない(MCP の木で確認・SwiftUI を含む4フレームワーク)。MCP の応答は「taken as the app consuming the input … Check the field's value if it matters」と言うが DSL の面には出ない(`StepExecutor+TypeClear.swift:153` の分岐は notes の符号だけを立てる。表示の欠けは、別の欄へ入った打鍵を見つける直し(12/15)の後半と同じ)。受理の条件は欄の外の変化だけで、消費された文字数を見ない
- 追記(2026-12-13・探索 r3 amax F1・aultra F1): ③と同じ注入器の先頭判定が、英字を捨てる欄(Flutter の数字欄・RN の OTP)で注記なしの受理になる形は DR-316 で注記するようにした

### OI-200 Flutter(iOS・Android)のダイアログの注記の欠け・MCP の文言ほか
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: ①要注意 — Flutter のダイアログの間の `notExist` は、裏が木から消えても注記の無い緑。裏の要素を確かめるなら先に閉じる(CMP の iOS は v319 で `absence-behind-modal` が付く)
- 優先度: 中 — ①注記の無い誤った緑(先に閉じれば避けられるが知識が要る)。他は文言か MCP だけ

出典: `_work/explore-20261108/findings-*.md`(40周目・11/8)。①Flutter と CMP の iOS(inapp-boost)でダイアログの間に裏の要素への `notExist` が `absence-behind-modal` 無しで ✅、同じ裏への `tap` の赤は `waitSeconds:` を案内してダイアログを名指さない(im4 F3・ilocal F1・各 3/3。木はダイアログの要素と全面の "Dismiss" だけで、`modalScope` も `coveredByFrontWindow` も来ない) ④Android の横向きで全画面の IME がアプリを覆った後の検証の見つからない失敗がキーボードを言わない(amax F4・4/4) ⑤MCP の Android で、押せる `#mini_player` が中心を覆う半分のシートの裏の行への `ft_tap` が警告付きの done(alocal F3・4/4。警告がシートを「sticky header」と呼ぶ) ⑥MCP の ref 無しの `ft_type` が同じ応答で「read back」と「could not be read back」を並べる(alocal F2・3/3)
- 据え置きの理由: ①ブリッジがダイアログを申告しない(材料が木に無い = OI-170 と同じ) ④原因は材料不足 ⑤⑥MCP だけの文言・判定
- ⑦(MCP の `ft_fold` の unfold の後の Duo の SpringBoard の落ち)は OI-184 へ
- 探索 2026-11-25(`_work/explore-20261125/findings-r2-amax.md` F2): ①と同じ形が Android の Flutter にもある。ダイアログが前面のとき、裏の要素への `notExist` が注記なしの ✅(DSL 5/5)、`tap` / `exist` の失敗文もダイアログを名指さない(CMP・RN の Android は「the app's own dialog window」と名指し、`absence-behind-modal` も付く)。原因(観測済み): Flutter のダイアログを開いた状態の生 `/snapshot` は要素4つ(全面の "Dismiss" を含む)で、modalScope も覆いの申告も無く、`dumpsys window` の窓も MainActivity の1枚だけ = 別窓の判定(`ForegroundWindows.swift:54`)に乗らない
- 棚卸し(2026-11-25 夜): 新しい材料なし
- 材料の測定と直し(2026-11-26・手元 Sim・in-app の一時的な診断の口で全ノードのクラス・modal・当たり判定を記録): **CMP** のダイアログ(E2EY-CMP の戻るの横取り)とドロップダウンメニュー(E2EX-CMP)は、本体と別の UIKit の層(`UIKitComposeSceneLayerView` を直接の子に持つ入れ物)に描かれ、開いている間は本体の `AccessibilityRoot` の子が0個(層の無い画面・インラインのパネルでは子がある)。modal の旗はどの要素も false。→ in-app ブリッジ(v319)が「層があり本体の根が空」のときに `modalScope` を申告するようにした。E2EY-CMP で背面への `notExist` に `absence-behind-modal`・背面への tap の失敗文が「a modal view or popup layer … close the modal first」になることを確認。手元の E2EY 4 SUT の4画面・E2EX-CMP のメニュー・E2E-CMP のダイアログ(50 本)は緑・新しい誤った注記なし。**Flutter**(iOS)は同じ FlutterView の中のノードで層も旗も無い(全面の「Dismiss」だけ = 名前からの推測になるので取らない)→ ①の残りは Flutter の iOS と Android(FD-2.1 の表)
- 再発(2026-12-09): r1 amax — E2EX-Flutter の Android・縦でメニューを開いたまま `notExist("#btn_open_menu", scroll: .down)` ✅(trace は `androidCover: scrim` を控えながら払い 2 本・`content-unmoving`・注記なし。DSL 1/1)。OI-609 追記の amax F3 ④(シートの `notExist(scroll: .up)` が「申告だけで上端」で ✅)も同じ型
- 再発(2026-12-10・探索 r3 ilocal2): ①の形 — E2E-Flutter(iOS・手元 -04・inapp-boost)でダイアログを開いたまま裏への `notExist("#btn_show_dialog")` / `notExist("ダイアログを開く")` / `notExist("#txt_dialog_result")` / `waitForClose("#txt_dialog_result")` / `countIs("#btn_show_dialog", 0)` が注記なしの ✅(各 1/1・run-20261210-052257-a73012d6)、裏への `tap("#btn_maybe_dialog", waitSeconds: 2)` は「cannot resolve the locator」だけでダイアログに触れない。同じ手順の RN は全部注記つき / 「close the modal」(run-20261210-052109-33e5146f)
- 検証の所要(11/26): 診断の口を足して3画面を測る 約25分 + 実装(エージェント)と直し・テスト 約30分 + デバイスでの確かめ(一時シナリオ2回・絞った実行 50 本 約9分) 約20分
- 処理(2026-11-26 夜・DR-235): **Android の debug / profile のビルド**では、アプリの VM サービスのダンプ(Android ブリッジ v154 の `POST /semanticsorder`)がダイアログの役割を申告する(破棄の確認ダイアログの間のダンプは幕・`role: alertDialog`・中身だけで、裏のノードは無い)。否定の検証がその間に通ったら注記 `absence-behind-flutter-dialog`(合否は変えない)。一時シナリオで、ダイアログの裏の `#field_title` への `notExist` にだけ付き、ダイアログの前・閉じた後の `notExist` には付かないことを確かめた。Flutter の Android の3スイート 135 本で発火 0。①の残りは Flutter の iOS と Android の release のビルド・失敗文がダイアログを名指さない部分
- 検証の所要(11/26 夜): ダンプでの材料の確かめ 約5分 + 実装・テスト・変異 約20分 + デバイス(一時シナリオ1本・3スイート 135 本)約15分
- 再発(探索 2026-11-29(`_work/explore-20261129/findings-r<周>-<担当>.md`・版 5913887e4)・r2-alocal F3・r2-amax の確認): E2EY-Flutter の Android の A8 で `back()` してダイアログを出した後の `tap("#btn_open_panel")` の失敗文が「cannot resolve the locator … neither waiting nor scrolling helps」だけで、ダイアログを名指さない(DSL 1/1・MCP 1/1。CMP・View は「the app's own dialog window is in front … close the dialog first」)= ①の残り(失敗文がダイアログを名指さない部分)と同じ
- 追記(探索 2026-12-04): 再発(探索 2026-12-04): (直した旧②)r1-aultra・r2-amax の WebView の無い画面(E2EX-RN のダイアログ画面・E2EY-RN の編集画面・E2EX の詳細・スナックバー・アニメ・E2EY の編集画面・検索バー)の `notExist` / `countIs` に `tree-underreported` が毎回付く(View・Flutter・RN)。①r2-im4: E2EX-Flutter の iOS で確認アラートを開いたままの `notExist("#btn_fullscreen", scroll: .down)` が 6/6・`scroll:` 無しが 1/1 で注記なしの ✅(Flutter の iOS のダイアログの間の notExist が注記なし)。RN・SwiftUI の `notExist(scroll:)` は画面によって割れる = 「見た」と言えない notExist(scroll:) の直し(12/4)。再発(探索 2026-12-04 の r3-ilocal2): E2EY-Flutter の iOS で確認ダイアログを開いたままの `notExist("#btn_open_panel", scroll: .down)` が 5.6 秒・注記 `tree-underreported`・「(fell back to XCUITest)」で ✅(1/1)。原因は OI-445 の材料(Flutter の in-app の `/snapshot` が `modalScope` を申告しない = ブリッジの答えで観測済み)
- 更新(2026-12-04・3dba13dbf): Android の debug / profile の Flutter のダイアログは、`cannot resolve the locator` と検証の `element not found` も VM サービスのダンプのダイアログ申告で名指すようになった(`flutterDialogPresented` を否定の検証の注記と共有)。払わずに断る門は変えていない(枠が取れず、送る先がダイアログの外かを言う材料が無い)。①の残り: iOS の Flutter(in-app が `modalScope` を申告しない)と Android の release(ダンプが取れない)。訂正(2026-12-04 の精査(コードの読み)): Android の release にも手掛かりがある — Flutter の ModalBarrier は release でも全面の葉に dismiss の操作を出す(`isDismissable` を木へ載せるのはブリッジの版上げ・Sources に参照は 0 件)
- 再発(2026-12-07・探索 ilocal2 F5): Flutter の iOS(inapp-boost・横/縦)でダイアログを開いたまま裏に見えている物への `notExist(…, scroll: .down)` が 8/8 で注記なしの ✅(木はダイアログの要素と全面の `Dismiss` だけ)。対照の RN は払わずに断る。新しい項目に切り出すなら ① から(運用は要注意)
- 追記(2026-12-08・探索 r3 iultra): ①の残り(Flutter の iOS のダイアログの裏)の再発: E2E-Flutter(M1Ultra -01・inapp-boost・縦/横 各2 = 4/4)で `tap("#btn_show_dialog")` の後の裏の `tap("#tab_controls")` / `tap("#sw_auto_dialog")` が「cannot resolve the locator … if it is not on this screen at all, neither waiting nor scrolling helps」とだけ言い、ダイアログを名指さない(対照の RN は 4/4 で「a modal view or popup layer … is open … close the modal first」)
- 再発(2026-12-11・探索 r2 amax): E2EX-Flutter の Android でボトムシートを開いたままの裏のボタンへ `notExist("#btn_open_sheet")` が注記なしの ✅(DSL 1/1・M1Max Pixel 10 Pro・版 f60aeafe9)。同じ画面の MCP の snapshot は裏が木から消えていると警告する(50% が空)
- 再発(2026-12-11・探索 r2 iultra F2): ①の xcuitest 側 — E2E-CMP(ios-xcuitest・M1Ultra -01/-02・各 1/1)でダイアログを開いたままの `notExist("#txt_dialog_result")` ✅ / `ifCanSelect("#btn_maybe_dialog", waitSeconds: 1)` が false で ✅ で、注記が無い(レポートの注記は「never resolved during this scenario … misspelled」の一般の提案だけ・結果 JSON の `notes` は空)。同じシナリオの inapp-boost は両方とも「a dialog or window in front of the screen keeps what is behind it out of the tree, so this absence may only mean the element is behind it」が付く。E2E-iOS(SwiftUI の `.alert`・xcuitest)の `notExist` は `tree-underreported` が付いた(`ifCanSelect` は注記なし)。原因の観測: 材料不足(inapp-boost の注記は in-app ブリッジの `modalScope` 由来と読めるが、xcuitest 側のコードは追っていない)。優先度の目安: 誤った緑に近い(`notExist` の合否は設計どおりだが、裏の要素の不在と区別できる注記が xcuitest の CMP だけ無い)
- 追記(2026-12-11・探索 r2 aultra F4): MCP の文言が割れる — E2EX-Flutter の日付ピッカー(窓は 1 つ・Flutter 内のダイアログ・M1Ultra Pixel 10 Pro -01・3/3 = 日付ピッカー 1・アラート 2)で `ft_tap #nope` は「no element matches #nope on the current screen — nothing was sent.」だけ、`ft_batch "tap '#nope'"` は「the app is showing a dialog (its semantics report a dialog role) and the screen tree does not include what is behind it / If the target is behind it, close the dialog first」と言う(同じ状態で割れる)。`ft_scroll_to` は日付のカレンダーの中を 3 回スワイプしてダイアログに触れない。原因の観測: 材料不足(`ft_tap` と `ft_batch` の組み立てが別の関数のはずだが読んでいない)。直しとの関係: c43d51736 は Android の「アプリ自身の窓」だけで、Flutter の role=dialog の名指しは `ft_batch` にしか無い可能性
- 追記(2026-12-11・探索 r3 iultra・amax F4): xcuitest でダイアログを出したままの `notExist(裏の #id)` の緑に付く注記が SUT で割れる — RN は `tree-underreported`、CMP・Flutter は注記なし(各 2 形)。`TreeCoverage.underreports` の `collapsedTreeSuspectsModal` は「描かれた要素のどれかが上端(safeAreaTop)から 0.05 以内に届くか」を見るので、CMP の全面の scrollView(y=0)・Flutter の全面の "Dismiss"(y=0)が「上端に届いている」と数えられ、RN の短い木だけが置き換えられた木と見なされる(ダイアログかどうかでなく木の形で決まる)。`ifCanSelect` は 3 SUT とも注記なしの skipped。Android の Flutter のナビゲーションドロワーを開いたままの `notExist("#btn_open_drawer")` も注記なしの緑(1/1)
- 再発(2026-12-13・探索 r2 amax): ①の Android の release の形 — M1Max -01・E2EX-Flutter で DropdownMenu を開いたまま裏の `tap("#txt_menu_result")` が「cannot resolve the locator … add waitSeconds:」で赤(全面の `clickable "Dismiss menu" (0,0 1280x2856)` が木にある・1/1)。①の iOS の残り(r2 ilocal2 F1・imax F1・ilocal・im4 の再発)は、MCP の「画面の大半が空」の判定を材料に別の項目へ切り出した(12/15 に探索付きの失敗文でも覆いの可能性を先に言うよう直した)
- 再発(2026-12-14・探索 r3 im4 F2): E2EX-Flutter・E2EX-RN(iOS・inapp-boost)でドロワーを開いたまま背面の要素を探す失敗文がドロワーに触れず、Flutter は「scroll: / waitSeconds: を足せ」と案内する(各 5/5)。背面への `notExist` は注記なしの ✅(Flutter・RN 各 1/1)。ボトムシートでも Flutter で同じ(1/1)。RN・CMP のボトムシートは `absence-behind-modal` の注記が付く

### OI-181 iPhone SE3 でタブバーの下に潜った要素を、容器を送らずに断る
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・材料が無い
- 運用: ①回避可 — 文言の案内どおり、自分でスクロールして外してから押す(SE3 だけ)
- 優先度: 低 — 案内どおりの回避

出典: `_work/explore-20261106g/findings-*.md`(23周目・11/6)。①iPhone SE3(375x667)でタブバーの下に潜った `#btn_under_footer` を、容器を送って外さずに「#tab_controls が上にある・自分でスクロールしろ」と断る(phys F2・3/3。inapp-boost・xcuitest とも。iPhone 13 では緑)。原因(11/7): iOS の木に z が無いので覆いを外す送りは入らない(塗り順の無い木では手前を推測しない決定 = OI-170)。SE3 は対象が全部タブの下で `/hittable` が false なので断る・iPhone 13 は 10pt がタブの外にある

- 測った(2026-11-25・SE3 の実機・inapp-boost・E2E-iOS の覆い画面・3/3): in-app の当たり判定(`/touchlands`)は `#btn_under_footer` の中心への本物のタッチが**対象と `#tab_controls` の両方に届く**と答えた(タッチを受ける view は両者に共通の SwiftUI の入れ物)。半分のシートの裏の行(OI-170)と違い「対象に届かず覆いに届く」と言い切れないので、当たり判定を送りの根拠にできない(試した直しは取り下げた)= 据え置きのまま
- 別の形(2026-11-27・探索 phys F1・SE3 の実機・xcuitest モード・3/3): `setTextSize(.extraLarge)` で行が下がり、中心だけがタブバーにかかった `#nav_lifecycle` を `tap(…, scroll: .down)` が送らずに押して ✅(説明文に「the target's centre is covered by staticText "コントロール", so this may have hit …」・notes 無し)。実際にタブ「コントロール」が押され、次のステップで赤。断る形(対象が全部タブの下)と違い一部が外に出ているので押す。送らずに押した理由(`/hittable` が真だった等)は材料不足 = 据え置きのまま(覆いの警告は文言だけで判定を変えない = 新しい検知は警告から)
- 別の形(2026-11-27・探索3周目 iultra F1・iPhone 18 Pro(iOS 27.2)の Simulator・**xcuitest モード**・横向きの E2E-Flutter のテキスト入力・DSL 2/2): `tap("#btn_input_submit")` の中心がタブ「ホーム」の枠の中にあり、タブが押されてホームへ飛んだのに ✅(覆いの警告も notes も無い = SE3 の形と違い文言も出ない)。inapp-boost では「#tab_home が覆っていて人には押せない・in-app ブリッジで直接押した」の注記付きで緑。xcuitest で警告が出ない理由は材料不足 = 据え置き(既定のモードでは出ない)
- 再発(探索 2026-11-29(`_work/explore-20261129/findings-r<周>-<担当>.md`・版 5913887e4)・r1-phys F3): 上の 11/27 の別の形と同じ。iPhone SE3 の実機・xcuitest モード・E2E-CMP の 36_表示条件を切り替える S0010 の step 13(`setTextSize(.extraLarge)` + launchApp の後)の `tap("#nav_lifecycle", scroll: .down)` が「covered by staticText コントロール, so this may have hit … instead」付きの ✅ → step 14 の `tap("#btn_open_display")` が見つからず赤(1/1。通常の文字サイズの step 2 の同じ tap は素直に緑)
- 追記(2026-12-08・探索 r2 iultra F2): 同型・上のバーの形 — M1Ultra -01・E2EX-iOS(SwiftUI)の入力の種類・inapp-boost(Simulator)・3/3: 横向きで type number / multiline / `type("#field_bottom", "xyz")`(一覧が下へ送られる)→ `rotateTo(.portrait)` → `select("#txt_number_echo", scroll: .up).textIs("number=42")` → `select ✅` / `⚠️ not visible: returned an empty element` / `textIs … ❌ text visibility check failed (on screen): … [notRendered] … FM transcribed nothing`。失敗時の木 `[1] other scroll (0,0 402x874)`・`staticText "number=42" id=txt_number_echo (16,47 89x20)`・`navigationBar id=入力の種類 (0,62 402x54)`。絵では number=42 はステータスバーとナビゲーションバーのぼかしの下。払いの記録は無い。MCP の `ft_scroll_to "#txt_number_echo" direction: up` も「was already on screen (no scroll needed)」= 探索の入口が「画面に居る」と判断して払わない点は MCP と DSL で同じ。追試の別の手順は ✅(1回中0回)
  - 材料: 材料不足(木の上では要素は画面の内側 y=47・容器は全画面と申告。探索が「画面に居る」と判断した筋書きは推測)。元の項目(SE3 のタブバーの下)と違い、Simulator・上のナビゲーションバーの形で、`select` が ✅ を返し検証が赤になる

### OI-170 塗り順の無い iOS の木で、覆われた・描かれていない要素を in-app が押す
- 状態: 再現済み
- 確認: 6fd0771f(2026-11-05)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避不可(見逃し) — 人には押せない要素を in-app が押せるので、アプリの「覆われて押せない」不具合はテストでは見つからない(押した後の結果を確かめても緑)。user-docs に既知の制約として書いてある
- 優先度: 中 — 回避不可の見逃しだが、推測を足さないと決めた(ブリッジが塗り順を申告できるようになったら見直す)

SwiftUI・CMP・Flutter の iOS の in-app の木は塗り順 `z` を持たない(FD-1.4。RN と UIKit は `z` で断る)。XCUITest の木(MCP の iOS・DSL の xcuitest モード)も同じ。観測した形:
- 全開・半分のシートの裏の行への tap・doubleTap・hold が SwiftUI・Flutter・CMP で ok かキューの行に当たる(12周目 ilocal F18: CMP 11/11・Flutter 4/4 / iultra F1・F2・F6・F8)
- 再発(2026-12-15・xcuitest モード・縦): E2EY-Flutter(iOS)の半分のシートで `tap("#row_main_12", scroll: .down)` が「the target's centre is covered by #queue_row_11, so this may have hit #queue_row_11 instead」の注記つきの ✅ で、結果は `player=queue:queue_row_11`(1/1・M1Ultra)
- CMP の隠れるバー・縮み切ったヘッダの `#btn_top_action`・`#btn_follow` への触る操作が ✅(9周目 iultra F4・2/7・10周目 iultra F2)。隠れた間の木は容器を落とすのに中のボタンを固定領域の下に残し、固定領域の不透明な背景は木に無い
- はみ出した行の tap が別の部品に当たる(se3 F4)・隠れたバーのボタンは警告が出るが撃つ(sim F10)・Flutter の Android 横向きも同じ形
- E2EY-iOS(SwiftUI)の画面全体に半透明の幕を掛ける確認ダイアログの表示中、幕の下の `tap` / `type` が ✅ で下の要素に届く(22周目 im4 F2・6/6・3/3)
- MCP で RN の iOS の半分のシートの上端の下の行への `ft_tap` が警告なしで done・行は押されない(37周目 ilocal F2・6/6。MCP の iOS は XCUITest の木 = 塗り順が無く、覆いの slider も木に出ていない。同じ画面の DSL(inapp-boost の RN = z あり)は slider を名指して見えている部分を押す)
- RN のスワイプ行で同じラベルの「アーカイブ」が複数あるとき、MCP の iOS と xcuitest モードでは覆われた先頭(行1の裏)を撃つ(シナリオは `#btn_sw_archive_4` のように1つを名指す。inapp-boost の RN は z があるので露出した候補を撃つ)
- 据え置きの理由(ユーザー決定 11/4): 9〜11周目に木の順で手前を推測するたびに別の縁で誤った赤が出た。塗り順の無い木では手前の推測で撃ち方を変えず、中心を撃ち、後続が赤になったときに失敗の文言が覆いの疑いと直し方を言う。既知の制約として FD-2.1 と user-docs「覆われた要素を押した後は結果を確かめる」に書いた。探索ではこの形を新しい所見に数えない。見直すのは、ブリッジが塗り順か当たり判定を申告できるようになったとき
- XCUITest の `isHittable`(11/5): false は全部正しく、true は誤ることがある(SwiftUI の半分のシートの裏の行・CMP の縮んだヘッダでナビゲーションバーの裏の `btn_follow`)。そこで「撃つ点に別のスクロール容器の押せる要素が重なり、`isHittable` が false なら断る」だけを入れた(`TapTargetGeometry.otherLayerCoverSuspect`)。残るのは true が誤る2つの形(2026-12-04 の精査(コードの読み)で訂正: 「false は全部正しく」は OI-211 で崩れた — 文字の無い FAB は `isHittable` が false でも本物のタッチが届く)
- 処理(2026-11-25): true が誤る形のうち SwiftUI の半分のシートの裏の行は、inapp-boost モードで true のときも in-app の当たり判定(`/touchlands`)を聞き、対象に届かず覆いに届くと言い切れたときだけ断るようにした(`TapTargetGeometry.touchLandsOnCoverInstead`・FD-2.1)。E2EY-iOS の `#row_main_08`: 直しの前は in-app が行を直接押して ✅(本物のタッチはシートのセルに届く)・直しの後は断る。対照の見えている背面の行・シートの行と、E2EY の CMP・Flutter・RN のシート・E2EX-iOS の FAB は緑のまま。残るのは xcuitest モード(当たり判定を聞けない)と自前描画(CMP の縮んだヘッダの `btn_follow` = 全要素が同じ view で対象にも届く)
- 棚卸し(2026-11-25 夜): 材料の候補あり。塗り順の分からない木で「対象の中心に重なるラベル付きの別の要素の文字が対象の枠に描かれている」を画素(OCR)で読む検知を検証の側に足した(`covered-by-front-element-read-on-screen`・OI-387)。同じ読みを in-app の撃つ前の確かめに使えば、覆われた要素を押す前に注意を出せる。検証の側の誤検知を次の全体の回帰で確かめてから、撃つ前へ広げるかを決める
- 次の一手の条件(2026-11-26): 検証の側の判定(`covered-by-front-element-read-on-screen`)の誤検知を全体の回帰で確かめた後に、押す前の確かめへ広げるかの判断をもらう(OI-205 ①の 11/10 のユーザー決定「押す前の OCR は入れない」と関わる。重なりがあるときだけに絞れば全 tap の費用にはならない)
- 処理(2026-11-26・DR-233): 撃つ前の確かめを入れた(塗り順の分からない木で、対象の枠に重なる要素の文字が描かれていれば注記。in-app の activate で押した回は「人には押せない物を押した」と言う)。ただし手元の SUT の形のうち、Flutter の iOS は既存の当たり判定が断り、SwiftUI はシートがモーダルで裏を木から外す = この確かめに来ない。CMP の縮んだヘッダの下に残る `#btn_follow` は in-app の木でラベルを持たず(自分の文字が無い = 読まない)、注記は付かないまま押されて ✅(11/26 に再現)。自分の文字の無い要素へ広げるかは、アイコンのボタンが文字の上に浮く正常な画面と見分けられるかを測ってから
- 材料の測定(2026-11-26・手元 Sim・E2EY-CMP の縮んだヘッダ): 非公開の AX の当たり判定(`_accessibilityHitTest:withEvent:`)は `#btn_follow` の中心で手前のナビバーの題名を、見えている行・手前のタブでは対象自身を返した(枠の少し外の要素を返すこともある = Compose の最小のタッチ領域)。→ `/touchlands` が答え(`axHit`)を返し、塗り順の無い木で対象の中心に別の要素が重なるタップだけ聞いて、別の要素が答えたら後続の赤の案内で名指すようにした(警告だけ・撃ち方は変えない・v319)。今回の inapp-boost の確かめでは in-app のタップが対象に届いて緑(案内の出る赤にならなかった)。ⓐ(xcuitest モード)は材料なしのまま
- 検証の所要(11/26): OI-200 と同じ回の測定 約5分 + 実装・テスト(OI-200 と一緒)
- 処理(2026-11-26・DR-234): ⓐ(xcuitest モード)は、撃つ前の OCR が重なる要素の文字を対象の枠に読めた回は撃たずに断る(ラベルの無い `#btn_follow` の形は自分の文字が無く読まないので対象外のまま)
- 処理(2026-11-28・DR-240): inapp-boost の in-app で押す回も、押す前の OCR が重なる要素の文字を対象の枠に読めたら押さずに失敗にする(自分の文字が無い要素は今までどおり読まずに押す = 縮んだヘッダの `#btn_follow` の形は残る)
- 測る口(2026-12-05): 自前描画の inapp-boost で、撃つ前の AX の当たり判定が系統の外の要素を答え、その枠が撃つ点を含んだら注記 `ax-hit-other-element-at-centre`(撃ち方・合否は変えない。`TapTargetGeometry.axHitCoversCentre`)。E2EY-CMP の iPhone 18 Pro(iOS 27.2)の Simulator で、開いたヘッダの `#btn_follow` には立たず、縮めた後の `#btn_follow`(人には押せないのに緑)に立った。次の一手: 全体の回帰で緑のステップに立つ回を1件ずつ見て、全部がこの形(人には押せない)なら断る判定にする・正常な押下に立つ形があれば注記のまま
- 検証の所要(2026-12-05): 測る口の実装とテスト 約20分・一時シナリオのデバイス実行 約1分(17秒)
- 再発(探索 2026-11-29(`_work/explore-20261129/findings-r<周>-<担当>.md`・版 5913887e4)・r3-im4 F1 の追記): E2EY-CMP の iOS の隠れた上部バーの `#btn_top_action` への `tap(scroll: .up)` が xcuitest で 8/8 ✅ なのに押せていない(hide=row_h_40 のまま)・SwiftUI の xcuitest も 3/8 が同じ。上の「CMP の隠れるバー … への触る操作が ✅」と同じ形の見込み(木は未採取)。範囲とモードの割れは OI-422
- 再発(2026-12-13・探索 r5 iultra F1): E2EY-CMP の iOS(M1Ultra -01・inapp-boost)の隠れるバーで、下へ送って `bars=hidden` の後の `tap("#fab_hiding")` が ✅・echo `hide=fab`(縦 3/3 + 1/1・横 1/1・run 20261212-195644Z-8fcd86dd ほか)。simctl のスクリーンショットに FAB は描かれていない(木は `#fab_hiding (330,856 56x56)` を残す)。同じ ✅ の注記は「its centre (358, 884) is outside the visible screen, although part of it (56x18) is drawn … this may have done nothing」= 押下が届いた事実と逆。撃った点(中心か見えている部分か)は記録に無い。E2EY-RN(2/2)・E2EY-Flutter(4/4)は隠れた FAB が木から消えて「cannot resolve … add scroll:」の赤

- 再発(2026-12-15・DR-332 で直した残件から移す): E2EY-CMP の引き伸ばせるシートを半分に開いたまま、XCUITest の ft_run_scenario で `tap("#row_main_10", scroll: .noScroll)` が注記なしの ✅ で `player=none`(押したことになっているが行は選ばれない。iPad Air 11)。inapp-boost の側(救済の払いで背面を送って押す)は DR-332 で直した
### OI-58 枠なしの払い・探索の払いの始点が容器の外に落ちる
- 状態: 据え置き
- 確認: コミット未記録(2026-11-07)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — 失敗文の案内どおり `scrollFrame` で一覧を名指せば通る形が多い(半分のシートの裏を探す形は `scrollFrame` でも赤で、回避の手は未確認)
- 優先度: 低 — 多くは `scrollFrame` で回避

**据え置きの理由(1回だけ)**: 始点を容器へ寄せる案は2度取り消している(`StepExecutor+ScrollFrame.swift` の「3度目は無い」)。複数の容器が残る画面は木に区別の材料が無く、当てずっぽうに選ぶと別の一覧を動かすので、赤 + `scrollFrame` の案内のまま据え置く。払い直し先は払う軸で絞った上で一意のときだけ(`ContainerGeometry.uniqueScrollContainer`)

形ごとの観測:
- 横向きで低い縦の一覧: 「nothing moved at all」の経路でだけ、唯一のスクロール容器の中で払い直すようにした(E2EY-Flutter の横向きの `#list_chat` で 0/3。修正を外した版で 3/3 が赤・修正ありで 0/3・`oi58-scrollto-low-list-landscape`)。容器が2つ以上の画面(E2E-Android のスクロール画面 = 高さ 94px の一覧とカルーセル)は払い直さず `scrollFrame` を勧めるだけで、枠なしの `scrollTo` は赤のまま
- 探索の pixel F7・F8 から: 枠なしの払いが一覧の外に落ちる(キーボードなしはブリッジ既定に任せる決定)
- OI-161 ③: E2EY-RN の A11 横向きの `tap("#post_39", scroll: .down)` が2回払っただけで「nothing moved at all」の赤(3/6)。in-app は UIPageViewController の下で 501 → XCUITest の固定の割合の払いの始点がヘッダの上。11/7: この SUT のヘッダは払いを一覧へ渡さない。行の上から払えば動く
- OI-161 ④: iOS の半開のシートの中を `tap(scroll:)` で探すと背面の一覧を送る(e2ey F2・iOS 12/12。`scrollFrame:` を付ければ通る)。in-app の path の無い払いは窓の中心の点を含む最小のスクロールビューを選ぶ = 背面の一覧。直すならホストが選んだ容器の中の点を path に載せる
- OI-163 ⑧: SwiftUI の横向きで高さ 0 に潰れた一覧の探索の払いが横のカルーセルを押す(land F3)。探索の3本目の短い払いの始点がカルーセルの帯
- 9周目 amax F1: CMP の Android の横向きの伸縮するヘッダで、上への払いが2回目以降動かない(素の `scrollUp()` でも。amax F1・6/6)
- 12周目の所見 ⑧: E2EY-Android の横向きで枠なしの `scrollUp()` が動かずに ✅(A10・4/4)。枠なしの払いの始点はブリッジが画面の高さの比率で決め、上への払い(`scrollUp()`)は 30% = 横向きで y≈384px の一覧の上の帯に落ちる(`scrollDown()` は 70% で一覧の中)。何も動かなかった送りには注記 `scroll-moved-nothing` を立てて ✅ で黙らないようにした(11/5)。`tap(scroll: .up)` の nothing moved の赤が逆向きの `scroll: .down` だけを案内し `scrollFrame` に触れない(A1・4/4)のは、`scrollFrame` の候補の案内が名指せる id を持つ容器があるときだけ付き、A1 の容器は id を持たないため。SUT の契約に id を足すかは判断
- 13周目 amax F2: E2EY-Android の A9 でシートを半分にしたまま背面の `本文 20` / `本文 39` を `tap(scroll: .down)` で探すと、背面の一覧が動かないまま「the scroll area reached its end」で赤・対処文は対象の居ない `#list_queue` を勧める(amax F2・10/10。`scrollFrame: "#list_main"` でも 4/4 赤)。E2EY-RN の Android でも同じ形(8/8)。探索の払いの始点がシートの上に落ち、1本目でシートが全開になり、以降は背面の一覧が動かず「端」と読まれる(`scrollFrame` を付けても始点は y=2209 でシートの下)
- 再発(探索 2026-11-29(`_work/explore-20261129/findings-r<周>-<担当>.md`・版 5913887e4)): ①r1-alocal F1: 横向きの E2E-Android(View)のスクロール画面(容器が2つ)で `scrollTo("#row_40", maxSwipes: 20)` が「nothing moved at all」で赤(手元 Emu-03/-02・DSL 2/2・MCP 1/1。`#list_rows` は (204,621 2604x158) で、`ft_swipe(scrollFrame: "#list_rows")` なら動く)。**DSL の失敗文に scrollFrame の案内が出ない**(View の run のログの全文で `declared on screen` 0 件。同じ形の CMP・Flutter の DSL と MCP の `ft_scroll_to` は案内を出す)= 上の「`scrollFrame` を勧めるだけ」と食い違う。View だけ案内が出ない理由は未観測(r2-aultra は横向きの E2EX の View で案内ありを、r3-aultra は既定の文字サイズの同じ画面で案内なしを観測)
  - ②r2-alocal F1・r3-aultra M1: 13周目 amax F2 と同じ形(A9 の半分のシート・始点 y=2209 まで同じ)を E2EY の RN・CMP・Flutter・View の Android で再現(r2-alocal: DSL 4/4 SUT・MCP View 2/2・RN 1/1・約 24 秒 / r3-aultra: View 2/2・Flutter 1/1・RN 1/1)。`scrollFrame: "#list_main"` で `ft_swipe` を5回撃った後も sheet=expanded・`#row_main_00` は元の位置 = 払いは全部シートの伸縮に吸われる
  - 内側の測定(r3-aultra M1): 枠なしは `scrollContainer` が nil(`StepExecutor+ScrollFrame.swift:~303`)→ ブリッジ既定の払い(`BridgeRouter.java` の handleSwipe・画面高の 0.75→0.25・始点 y=2142)、`scrollFrame: "#list_main"` は始点 y≈2210(`ScrollGeometry.path`)で、どちらも半開のシートの上端 1635 より下。「端」の判定は `searchSignature`(`StepExecutor+ScrollSearch.swift:1126`)が比べる領域の中に中心が入る要素の署名で比べ、`#list_main` の枠の中にシートの要素も入るので、シートが伸びると `contentEverMoved = true` → `contentEverMoved && stoppedUnmoving` の分岐(:349)で「reached its end … raising maxSwipes will not help」(動いた要素がどの容器の子かを見ない。「moved 1149 of 2298」は `#list_main` の高さに対する量)。半開のシートを1回広げて探し直す救済(:1677 `!sheetExpandTried, !contentEverMoved, containerIsPartialHeight`)と `ScrollSearchRemedy.halfOpenSheet` は `contentEverMoved` が偽のときだけなので出ず、`scrollFrameHint` も `sweptToItsEnd` で抑えられる(DSL の失敗文に候補が出ない = MCP の「2 scroll areas on screen」との差)。直しの案(推測): (a) 比べる領域の署名から、領域に重なって手前に描かれる別の面(シートの要素)を外すか、払いの始点が手前の別の面に乗るなら断る・注記する (b) 「端」の文言は、動いた要素が探している容器の子だったときだけに限る
- 再発の疑い(4周目・版 cec0cba12・r4-amax F3): M1Max emulator-5556 の E2EY-CMP の A9 で半分のシートを開いたまま、枠なしの scrollDown / scrollUp(緑)の後の `tap("#queue_row_12", scroll: .down, maxSwipes: 20)`(シートの中のキュー)が「scroll area reached its end(7 scroll)」で赤(1/1。View は同じ流れが緑)。失敗時の木・trace は採っていない = 払いがシートの伸縮に吸われる上の形と同じかは未確認
- 再発(2026-12-06・版 986cb4e20・`_work/explore-20261206/`): ①ilocal F5・F8 = E2EY-iOS(SwiftUI 4/4)・E2EY-CMP の iOS(2/2)の半分のシートの中のキューへの枠なしの `exist` / `tap(scroll: .down)`・`scrollTo`(`#queue_row_20`)が「the scroll area reached its end」で赤・失敗時の木でキューも背面の一覧も先頭のまま。同じ画面の MCP `ft_scroll_to` は 1/1 緑・`withScrollDown(scrollFrame: "#list_queue")` は 1/1 緑 = DSL と MCP で割れる(新しい材料)②aultra F2 = E2EY-Android の横向きで半分のシートの背面の `tap("#row_main_20", scroll: .down)` が「swipe started on #player_sheet」で赤・対処文は対象の居ない `#list_queue` を名指す(DSL 2/2・MCP 2/2。縦向き・`scrollFrame: "#list_main"` なら通る。CMP は探索の払いでシートが half から expanded へ変わった)= 13周目 amax F2 の横向きの形
- 再発(2026-11-30 午後・6周目の alocal): E2EY-Android の横向きの A10 で枠なしの `scrollUp()` が「nothing moved」の注記つきのまま動かず、続く `tap("#btn_bottom_a")` が赤(1/1。12周目の所見 ⑧ の形)
- 再発(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r1-amax F2・r2-amax F7・r2-aultra): 横向きの E2EY-Android の5画面(nested・select・tab_header・staggered・hide_bars)で枠なしの `scrollUp()` が「nothing moved」の注記つき ✅ のまま動かない(MCP 10/10・DSL 2/2。縦向きは動く)。同じ形を E2EY-Flutter(5/5)・E2EY-RN(1/1)の横向き、E2E の4 SUT の横向きの `scrollDown()` でも観測(12周目の所見 ⑧ と同じ始点 = ブリッジの既定の比率)
- 追記(探索 2026-12-04): (関連・文言)枠なしの探索が別の棚・背面の一覧を送る形の失敗文は 「容器が複数のときの案内」(12/4 に直した) へ。
- 再発(2026-12-09): r1 phys(13周目 amax F2 の実機での再発)— Pixel 4a(Android 13)の E2EY-Android A9 で `sheet=half` のまま `tap("#row_main_25", scroll: .down)` が「the scroll area reached its end」で赤・「the swipe started on #player_sheet」・対処文は `scroll: .up` を勧める(対象は下)。DSL 1/1・同じ形を Pixel 3a の MCP `ft_scroll_to` でも 1/1。始点は sheet の上(実機でも同じ)。畳んだ状態(`sheet=collapsed`)の `tap("#row_main_30"/"#row_main_39", scroll: .down)`・`tap("#row_main_01", scroll: .up)` は 1/1 緑で echo も一致(寄せの遅いドラッグ `clip-recovery-drag 540,1849>540,1791` は行の上・ジェスチャ帯(y≥2274)にもミニプレーヤー(2098〜2274)にも掛からない)

### OI-386 iPhone SE3(実機)で、キーボードで窓が縮んだ画面の複数行の欄への焦点タップが1つ上の欄に当たる(E2E-CMP S0060・決定的・両モード)
- 状態: 再現済み
- 確認: e5c085382(2026-11-25)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避の手は未確認(読み返しの検知が正しく赤にする = 誤った緑にはならない。"x" は別の欄に入る)
- 優先度: 低 — SE3(375x667 の小画面)だけ。iPhone 13・Simulator では出ていない
- 費用: 重 — 見込み: 枠が整合し木にも当たり判定にも材料が無い。画素の突き合わせは未測定

出典: 実機の関門(2026-11-24・供給の実機の門の修正の陽性対照の run)
- 観測: `テキスト入力が正しくechoされること.S0060` の `type "#field_multiline" "x"`(直前の type でキーボードが出て窓が 399 まで縮んだ状態)が、`#field_single` に "x" を入れて `TypedInputVerdict` の「別の欄が変わった・送り直さない」で赤。2回とも同じステップ・同じ文言。失敗時の木: `#field_single (16,276 343x27)`・`#field_multiline (16,303 343x40)` = 27pt 上の欄に当たっている
- 対照(2026-11-24): 変更一式より前(601bdaf49)を worktree に出し、同一の .app・同一端末で同じ run → S0060 だけ同じ形で赤。= 今回の変更の退行ではない
- inapp-boost でも同じステップ・同じ文言で赤(2026-11-24 の2本)= 撃ち手(XCUITest の合成 / in-app)に依らない
- 同族の疑い: 木の座標と描かれた位置のずれ(OI-163 ④「送った後の木では行がタブから外れて見えるのに撃つとタブに当たる」・OI-279)。ただしこちらはキーボードで窓が縮んだ直後の形で、両モードで出る点が OI-163 ④(xcuitest だけ)と違う
- 測定(2026-11-25・SE3・xcuitest・E2E-CMP を作り直した実機用ビルド): 同じ形で再現。失敗する手の直前の木は `#field_single (16,276 343x27)`・`#field_multiline (16,303 343x40)`、スクリーンショットでは単一行の欄が y≈276〜326(高さ約 50)に描かれ、複数行の欄はタブ(343〜)の下に隠れて見えない。複数行の欄の中心(y≈323)には単一行の欄が描かれている = **木の枠が描画と違う**(撃ち手の側ではない)。数分おいて読み直しても同じ枠 = 遅れではない。木の中の枠どうしは重ならず、焦点のある複数行の欄が木の先頭に並ぶ以外に目立つ形が無い。キーボードが閉じると木と描画は一致する(単一行 343x57・複数行 (16,493 343x101))
- 木に材料が無い理由: 枠どうしが整合しているので、「この枠は描かれていない」を木から言えない。焦点のある欄が木の先頭に並ぶ形は CMP の iOS の並べ方で、判定に使うなら反例(焦点のある欄が正しい位置の画面)と見分けられるかを既存の SUT で先に確かめる必要がある(MN-108)
- XCUITest の当たり判定も材料にならない(同日測定): 複数行の欄に打っただけで同じ食い違いが出た状態で、ランナーの `/hittable` は見えていない `#field_multiline` にも `#field_single` にも `true` を返した(木と同じアクセシビリティの情報から答える)
- 次の一手: 木の外の材料(撃つ点の描画 = スクリーンショットの画素と、木の枠の中に描かれた文字の突き合わせ)で見分けられるかを、反例(キーボードの無い同じ画面・背の高い画面)と合わせて測る。見分けられなければ据え置く(赤で止まる = 誤った緑にはならない)
- 棚卸し(2026-11-25 夜): 新しい材料なし(木の枠どうしは重ならないので、重なりの画素の読み = OI-387 の検知は当たらない。撃つ点の描画と木の枠の文字の突き合わせは未測定)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): SE3 で、キーボードで縮んだ後の in-app の生の枠(`accessibilityFrame`)と CMP の根の view の大きさを記録すれば、古い窓の枠から来ているかを分けられる(実機が要る)
- 測定(2026-11-26・SE3・inapp-boost・in-app に一時的な診断の口): 同じ形で再現。失敗した状態で CMP の view(ComposeContainerView・SurfaceMetalView・OverlayInputView)は全部 375x667 = **窓・view は縮んでいない**(「古い窓の枠」ではない)。アクセシビリティの枠は、見えている範囲(タブの上端 343 まで)に押し込まれている: `#field_single` (16,276 343x27)(描画は高さ約50)・`#field_multiline` (16,303 343x40)(描画はタブの下)・その下の `#field_password`・`#btn_input_submit`・`#btn_input_clear`・`#txt_echo_multiline` は y 327 に高さ 0 で積み重なる = Compose(iOS)の画面外の枠のクランプ(FD の表の既知の性質)がキーボード表示中に起きた形。言えるのは「この画面の枠は押し込まれている」までで、対象の欄の枠が本物かは木から言えない = 判定に使うなら反例の画面で見分けられるかを先に確かめる(MN-108)。赤で止まる(安全側)ので据え置き
- 検証の所要(11/26): 実機用 dylib の作り直しと1本の run・枠の読み 約15分
- 測定(2026-12-05・SE3・xcuitest・iOS ブリッジ 338 = 採用しなかった試作の版。この測定に関わる XCUITest ブリッジは 337 と同じ): 同じステップ・同じ文言で再現(「another input field (#field_single) changed instead」)。失敗した状態のランナーの木: `#field_single (16,276 343x27)`・`#field_multiline (16,303 343x40)`、下部のタブ(`#tab_home` 等)はキーボードの上へ寄って y 343〜399、パスワード欄以下は木に居ない。スクリーンショットでは単一行の欄が y≈276〜326 に描かれ、複数行の欄はタブの下で見えない(11/25 と同じ)。**XCTest の `visibleFrame`(9eb8edf49 で送るようにした値)は両方の欄で枠と同じ**(申告されない = 違いが許容以下)、`/hittable` の `hitPoint` は両方とも枠の中心((187.5,323)・(187.5,289.5))。= XCTest が返す値はどれも Compose が押し込んだ枠から作られていて、「押し込まれている」を言えない。Simulator に小さい画面(SE)の端末は無く、作らなかった。据え置き(赤で止まる = 誤った緑にはならない)
- 検証の所要(12/5): 実機の run 1本と木・絵・当たり判定の読み 約10分
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — 12/5 に SE3 の実機で測り、木・可視域・当たり判定のどれにも材料が無いと分かった(赤で止まる = 誤った緑にならない)
- 追記(2026-12-14〜15・17回目のシナリオ作成の評価・va_cmp_se3): 同型の再発。iPhone SE3(実機・xcuitest モード)の CMP で、`ft_batch` の同じ呼び出しの中で `type '#field_single' '…'` の直後に `type '#field_multiline' '…'` を撃つと `the text did not go into the field — another input field (#field_single) changed instead` となり、2つ目の文字列が最初の欄に連結された(reports-digest.md:963)。回避: 1呼び出しに1つの `type` にして間に `hideKeyboard()` を挟む。OI-386(SE3 実機・窓が縮んだ画面の複数行の欄への焦点タップが1つ上の欄に当たる)と同じ形か、OI-682 の追記(焦点の残っていた欄へ入る帰属の文)と同じ根。未判別

### OI-279 CMP の iOS で、要素の中心への XCUITest のタップが効かず、作成時に誤った欠陥の起票・座標のシナリオを生む
- 状態: 再現済み
- 確認: 657e032d1(2026-11-19)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避可 — 本番(inapp-boost)では効く。作成時は ft_start_run で確かめる(DR-196)
- 優先度: 中 — 作成ループで誤った判断を招く
- 費用: 重 — 見込み: ①は合成タッチを受けない理由が未測定・材料なし。②は警告まで済み

出典: シナリオ作成の評価 2回目(2026-11-18・`_work/scen-eval-20261118b/`。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`)
- 観測: ①spec_ios のホームの検索バー(textView「商品を検索」)を XCUITest で押しても遷移しない(セレクタ2回・座標1回)→ AI は仕様違反 D-01 を起票して赤のまま残した → 本番(inapp-boost)では S0013 を含む 6/6 緑 ②r2_sutstore_ios の住所フォームの「保存」`#btn_save`(木では (16,789 370x48)・整定済み)へのセレクタの tap(中心)が3回とも無反応、上端寄りの座標 `tap(x:201, y:795)` なら保存できた → AI は座標で書いた。staticText「保存」の高さが 4pt
- 対照: 同じ評価で XCUITest のカートの数量±の起票(r4_spec_ios)は本番でも再現 = アプリ側
- 測定(11/18 23:1x・Sim -05・MCP = XCUITest): SUT Store のホームの検索バー(`textView "商品を検索" (16,112 370x56)`)へ ①セレクタの tap(中心)②座標 (201,117)(上端寄り)③0.3 秒の長押し、のどれも遷移しない(木は操作の前と同じ)。同じ画面の本番(inapp-boost)は遷移する = XCUITest の合成の入力が、押す位置・時間によらずこの CMP の欄に効かない。保存ボタンで上端なら効いた形とは別
- 測定(11/19 1:0x・Sim -05・ランナーの /hittable を直接): 検索バーの `textView "商品を検索"` は `hittable: true`(label で引き当て)。それでも要素の tap・座標の tap・0.3 秒の長押しのどれも効かない = 届かない理由は木にもヒットテストの答えにも出ない
- 3回目の評価(11/19・`_work/scen-eval-20261119/`): ①spec_ios で同じ検索バーに同じ仕様違反 D-01 が起票され、本番(inapp-boost)では同じシナリオが緑(3回目)②の保存ボタンを 3 つの AI が踏んだ: r2_sutstore_ios は失敗時の木で文字が `staticText "保存" (187,801 28x4)` = **高さ 4pt に切り詰め**・スクリーンショットでも最下端で見切れ(scrollToBottom → pressEnter → tap の回り道で緑)、r6_sutstore_ios は断念、r7_sutstore_ios は XCUITest で 4 回以上無反応のまま赤で残した。**同じ r7 のシナリオを本番(inapp-boost・M1Ultra)で回すと `tap("#btn_save")` が「nudged the element fully inside its container before touching it」で保存できた** = ②は「容器の縁で切れた要素の中心を押す」形で、inapp-boost の DSL は容器の内側へ寄せてから押すが、XCUITest の作成ループ(MCP・ft_run_scenario)では寄せが働いていない
- 測定(11/19・評価のセッションのログ = MCP の XCUITest の木): 住所フォームの木は `scrollView scroll (0,0 402x874)`(画面全体)と `button "保存" id=btn_save (16,797 370x48)` = **XCUITest の木では保存ボタンが容器の中に収まって見え、「縁にまたがる」の判定(寄せ)の材料が無い**。切られている痕跡は子の文字の枠(`staticText "保存" (187,801 28x4)`)の高さだけ。inapp-boost の木は縁をまたいで見えるので寄せてから押せた
- 次の一手: ②は子の文字の枠が親より大きく切られている形を「見えている部分」の材料にできるか(反例 = 文字が小さいだけのボタン を同じ材料で見分けられるか)を固定コーパスで確かめる。①は材料が出るまで据え置き(XCUITest の合成のタッチを CMP の欄が受け取らない理由をブリッジの側で測る口が要る)
- 4回目の評価(11/19・`_work/scen-eval-20261119b/`): r8_order_ios・r7_sutstore_ios の住所の保存 `tap("#btn_save")` が XCUITest の作成ループで効かず(ボタン `(16,789 370x48)`・子の文字 `staticText "保存" (187,801 28x4)` = 高さ 4pt に切り詰め = 同じ材料)、AI は「サーバーの不具合」と誤って帰属させた(根拠の health 確認は実行されていない)。本番(inapp-boost)では同じ 3 本が 3 回とも緑
- 材料の候補の測定(2026-11-25 夜・固定の実アプリのコーパス 55 画面): 押せる要素(button・link・cell・clickable。高さ 20 以上)の中に収まる文字の子で、高さが床(`TapTargetGeometry.minimumVisibleTapExtent` = 8 pt × 密度。DR-231 と同じ床)未満のものは **0 件** = 「子の文字の枠だけが床より細く切られている」は実アプリの普通の画面では出ない(反例なし)。正例(縁で切れたボタン = SUT Store の住所の保存・高さ 4pt)もコーパスには無い。次の一手: この形を 中心を押す前の寄せ(XCUITest の木の「縁にまたがる」の判定)に足す前に、正例が出る SUT の画面(xcuitest モード)と、文字の小さいボタンの反例を同じ材料で見分けられるかをデバイスで確かめる
- 正例を探した(2026-11-26・手元 Sim -08・XCUITest の木): E2EY-RN の入れ子の一覧の下端のカード(評価で `tap(scroll: .down)` が吸われた形)は、XCUITest の木でも容器 `list_nested` の枠が正しく(下端 858)、カード(下端 921)が容器の外へはみ出すと木から言える = 「子の文字の枠だけが細い」形ではない。E2EY-CMP の同じ画面は容器の枠が正しく、外のカードは木から落ちる。自前の SUT(E2E・E2EX・E2EY の CMP)に、全画面の容器の下端でボタンが半分切れる画面は無い = 正例は外部の SUT Store の住所のフォームだけ。判定に足すのは、正例の画面を自前の SUT に足すか、SUT Store で測ってから
- 2026-11-26: ②は「XCUITest の木で容器が全画面に申告され、下端で切られたボタンを払わずに押す」件と同じ材料で、タップに警告が付くようにした(`collapsedLabel`。動きは変えない)。①(検索バー)は材料なしのまま
- 検証の所要(11/26): 上の件と同じ回(②の再現と警告の確認)。①は試していない
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): ②は上の件と同じ材料で警告を足した(11/26)。①は in-app ブリッジで UIEvent の届き先を記録する計測の部品を足せば、XCUITest の合成タッチがどこで落ちるかを測れる(未着手)
- 2026-12-05: ②は上の件と同じ直し(ブリッジが申告する可視域 `visibleFrame` で、中心が可視域の外なら可視域を押す・iOS ブリッジ 337)。**②は SUT Store の住所の保存ボタンで確かめた(2026-12-05・手元 Sim -05・xcuitest モード・3/3 で保存され、毎回「tapped the part XCUITest reports as visible」)**。①(検索バー)は生の木を測っていない
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — 11/18 に測り、XCUITest の合成のタッチが押す位置・時間によらず効かないと分かった(本番の inapp-boost は効く)

### OI-411 xcuitest モードの SwiftUI の横のカルーセルを scrollFrame にした縦の探索で、失敗文が容器の軸を言わない(inapp-boost・RN は言う)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避可 — flick の scrollFrame は id まで書く(`.other#pager_main`)。払った後に結果を確かめる
- 優先度: 低 — 残るのは xcuitest モードの失敗文だけ(inapp-boost の誤った成功は 2026-11-29 に直した。2026-12-04 の精査(コードの読み)で「高」は古いと確認)
- 費用: 重 — 見込み: 残りは xcuitest の失敗文だけ。軸を見分ける材料が XCUITest の木に無く、ランナー側の申告が要る

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r1-im4 F3・r2-im4 F1・r3-imax M1(原因の測定)・r1-imax F2(scrollTo の同じ曖昧さの文言)
- 観測: E2EX-CMP の iOS のページャで `flickRightToLeft(scrollFrame: ".other")` が inapp-boost で ✅・notes 無し・page=0 のまま(M4Max 5/5・M1Max 3/3。xcuitest は 5/5 で page=1。macOS 26 と 27 で同じ)。E2EY の入れ子画面(縦の一覧 `#list_nested` の中に横の棚)で、RN の両モード・CMP の xcuitest・SwiftUI の両モードの型だけの flick が、別の容器か逆の軸の容器を払って ✅(各1本・未反復)
- 原因(観測・r3-imax M1): inapp-boost の失敗時の木では `.other` が全画面の縦の列 `[3] other scroll (16,142 370x682)` とページャ `[4] other id=pager_main scroll` に当たり、`ScrollFrameResolution.resolve` は先頭が scrollable なら先頭のまま = 列の中心の高さ(y≈483)で横に払い、ページャ(y 142〜382)の外を払う。xcuitest の木では列は `scrollView` で `.other` はページャだけ = 型の呼び名の差で先頭の一致が変わる。`executeDirectFlick`(`StepExecutor+DirectActions.swift:467〜`・枠は :494)は `scrollContainer`(`StepExecutor+ScrollFrame.swift:268`)を通らないので、複数一致の `ambiguousScrollFrameNote`(:172)・scrollable でない `scrollFrameNote`(:154)が積まれず、払う軸の確かめも払った後の前後比較も無い(:463 の「撃つだけ」の設計)。対照: 同じ画面の `scrollRight(scrollFrame: ".other")` は ✅ のまま「the scrollFrame selector matched 2 elements; the first one (16,142 370x682) was used — add [n] to pick another」「nothing on the screen moved after the swipe(s)」の2つの注記が付く
- 直す手: flick の枠取りでも `scrollContainer` と同じ注記(複数一致・scrollable でない)を積む。払う軸に動けない先頭(`ScrollActionsAxis.declaresOnlyOtherAxis`)を注記に留めるか次の一致へ移すかは、型だけ・複数一致・先頭が払う軸に動けないときに限って決める(特定のアプリに合わせない = DR-3)
- 要測定(r1-imax F2): `scrollTo("#tag_12", direction: .right, scrollFrame: ".scrollView")`(縦の一覧と横の棚が同居)で、Flutter の失敗文は「the scrollFrame container scrolls vertically, not horizontally」と軸を言うが、RN は「nothing moved at all … either the swipes did not reach a scrolling area or it was already at its end」だけ(M1Max 各1回・手元 r1-ilocal でも各1回)。RN で枠に選ばれた要素の軸の申告は確かめていない
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 直し(2026-11-29・未コミットの作業ツリー): flick にも複数一致・scrollable でない・軸違いの注記を積み、先頭が払う軸に動けないと申告するときは払う軸の一致へ移す。デバイス(E2EX-CMP の iOS・inapp-boost)では 3/3 で複数一致の注記が付くが、ページャへは移らず page=0 のまま = in-app の木の容器が向きを申告しないので移す条件に当たらない(推測)(`_work/explore-20261129/verify/`)
- 要測定の逆向き(4周目・版 cec0cba12・r4-imax F2): E2E-iOS のスクロール画面で `scrollTo("#row_30", scrollFrame: ".scrollView", maxSwipes: 12)`(`.scrollView` は横のカルーセルだけに一致)が「nothing moved at all … the opposite direction was not searched」(moved 0 of 56)だけで軸を言わない(M1Max -01・両モード 2/2)。逆の `scrollTo("#tag_12", direction: .right, scrollFrame: ".table")` は「the scrollFrame container scrolls vertically, not horizontally」と言う。軸の注記が縦の容器にだけ出る作りか、木の申告の差かは確かめていない
- scrollTo の失敗文と XCUITest の木で型を解いた経路の複数一致の注記の欠けは 2026-11-29 の4周目に直した
- 測定と直し(2026-11-29 夜・手元 -07・E2EX-CMP の iOS・inapp-boost・`fleetest snapshot --json`): in-app の木は縦の列もページャも `scrollActions` を持たない(移す条件に当たらなかった原因)が、`scrollExtent` を持つ = 縦の列 content 370x682・visible 370x682(どちらの軸にも送れない)/ ページャ content 1850x240・visible 370x240(横に送れる)。flick の枠取り(`ScrollFrameResolution.resolve(_:in:vertical:)`)で、向きの申告が無いときは「先頭の中身が払う軸に見えている広さを越えず、後ろの一致が越える」ときに後ろへ移すようにした(広さの無い要素では言わない)。デバイス: `flickRightToLeft(scrollFrame: ".other")` が 3/3 で match [2] の注記つきでページャを払い `page=1`(直す前 0/3)・xcuitest モードの対照も緑(`_work/explore-20261129/verify5/`)。残りは上の要測定(scrollTo の失敗文の軸)
- 測定と直し(2026-11-29 深夜・手元 -07・`fleetest snapshot --json`): E2E-iOS(SwiftUI)のスクロール画面の `#carousel_tags` は、in-app の木で向きの申告なし・内容の広さ content 2552x56 / visible 370x56、子のタグ(y 672.7〜734.7)は容器の枠(675.7〜731.7)より縦にはみ出して直下の子と数えられない = 並びで軸を言えなかった原因。XCUITest の木は `scrollView` に向きの申告も内容の広さも無い。`ContainerGeometry.runsOtherAxis` で、向きの申告が無いときは内容の広さが片方の軸だけ越えるならその軸と言うようにした。デバイス: `scrollTo("#row_30", scrollFrame: ".scrollView")` が inapp-boost で「the scrollFrame container scrolls horizontally, not vertically」を言う(直す前は言わない)/ xcuitest は言わない(材料なし)。E2E-RN の `scrollTo("#tag_12", direction: .right, scrollFrame: ".scrollView")` は両モードで「scrolls vertically, not horizontally」を言う(`_work/explore-20261129/verify6/`)。属性を「木に材料なし」へ(XCUITest の木に軸の材料が出たら見直す)
- 生の AX の測定(2026-12-05・手元 Sim -06・xcuitest モード・E2E-iOS のスクロール画面): `scrollView id=carousel_tags (16,675.7 370x56)` の唯一の子は `other (16,675.7 2552x56)`(UIView = 内容の広さと同じ)で、タグ 20 個は画面の外も枠付きで居る(`#tag_04 (419.7,672.7 81x62)` 以降は可視域が空)。子の枠の和は横 16..2548・縦は 672.7..734.7(タグの枠が容器より上下 3pt はみ出す = 和で縦も越える)= 子の和だと両方の軸に越えて軸を言えず、唯一の子の枠なら横だけ。**直していない**: 唯一の子の枠を内容の広さと読むのは UIKit の作りの形(OI-448 の追記と同じ理由で、下限を上限として読ませない形が要る)
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — 12/5 に生の AX で測り、軸を言う材料(子の枠の和・唯一の子の枠)は内容の広さの下限でしかなく、ランナーの申告を変える必要がある

### OI-448 xcuitest モードで、型だけの `withScrollRight(scrollFrame: ".scrollView")` が払う軸に送れない枠を選び別の棚を送って赤(RN・CMP の iOS の入れ子。inapp-boost は解消)
- 状態: 再現済み
- 確認: f8c23bbc6 + 作業ツリー(2026-11-30)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避可 — 横の棚を id で名指す(`scrollFrame: "#shelf_0"`)
- 優先度: 中 — 型どおりに書くと赤(撃って別の容器を動かす = 黙らない)
- 費用: 重 — 見込み: 容器の広さ・向きの申告が XCUITest の木に無く、ランナーが送る変更(ブリッジ版上げ)が要る

出典: 探索的テスト(2026-11-30 未明の5周目・版 9d0cc0598・`_work/explore-20261130/`) の iultra F2
- 観測: E2EY-RN 4/4・E2EY-CMP 4/4(xcuitest でも同じ)。Flutter は「枠は縦にしか送れない」と軸を正しく言う
- 原因(2026-11-30 にデバイスで観測・`_work/oi448-20261130/`): どちらも in-app の木の型が `other` で `.scrollView` が当たらず、XCUITest の木で枠を解く経路(DR-241)へ回る。
  RN: XCUITest の木は6つの scrollView を持つが向きも広さも無く、先頭の縦の一覧を採った。加えて in-app の木の広さは、RN の包みと中身を畳む `SnapshotDedupe.wrapperScrollMerge` が写さずに捨てていた(CLI の生の木 43 要素には広さがあり、実行中の木 30 要素には無かった)。
  CMP: XCUITest の木の scrollView は全画面(0,0 402x874)の1つだけ(in-app が中身 0x0 として外す Compose の容器)で、その中央(`#shelf_1`)を払った。in-app の木には棚と一覧が広さ付きで載る
- 処理(RN の inapp-boost): 畳むときに広さ・向きを包みへ写し、XCUITest の木で解くときは同じ枠(1pt 以内)の in-app の要素の広さを借りて払う軸に送れる一致へ移すようにした(払う軸は呼び手が渡す = 探索の step は向きを持たない)。-06 で再現シナリオが緑・iOS の inapp-boost の RN・iOS の6対象が全部緑
- 処理(CMP の inapp-boost・2026-11-30): XCUITest の木で解いた枠は、in-app の木が scrollable を申告しているのに同じ枠(1pt 以内)の scrollable が無ければ採らない
  (`ScrollFrameResolution.xcuitestFrameIsAppScroller`)。見分けはデバイスで確かめた: DR-241 の形(SwiftUI の `TabView(.page)` = XCUITest `collectionView#pager_main` 16,132 370x240)と RN の棚6つは in-app に同じ枠の scrollable があり、CMP の全画面の scrollView(0,0 402x874)には無い。
  -06 で CMP は「scrollFrame "scrollView" matched nothing on this screen, so the search was not run」で払わずに赤(別の棚を送らない)・RN と `flickRightToLeft(scrollFrame: ".collectionView#pager_main")` は緑
- 残り: xcuitest モード(in-app の木が無く、XCUITest の木は向きも広さも申告しない = 軸を見分ける材料が無い)。ランナーが容器の広さを送るようになったら見直す
- 検証の所要(11/30): 原因の観測と直しの確かめで約1.5時間(デバイス実行は1回 約1分・6対象の回帰 約15分)
- 生の AX の測定(2026-12-05・手元 Sim -06・xcuitest モード): E2EY-CMP の生の木では `#list_nested` と `#shelf_N` は id の付いた `other`(ランナーは出している)で、木に無いのは画面の外の子(`#card_0_03 (460,202 140x120)` 以降・可視域は空)。子の枠の和は棚が 16..896 × 202..322(横だけ越える)・一覧は下へ 1318 まで(縦)= 軸の材料はある。ただし `.scrollView` に当たるのは全画面の `scrollView`(子は全画面の `other` 1つ = 和が枠と同じ)だけで、和は内容の広さの下限でしかない(越えないことは送れないことを言わない)。RN は `scrollView` の唯一の子(`RCTScrollContentView`)の枠が内容の広さ(棚 740x120・一覧 370x1553)。**直していない**: 和を `scrollExtent`(本物の内容の広さとして読まれ、越えなければ「送れない」と使われる = `ScrollFrameResolution.extentOverflows`)に入れると下限を上限として読ませる。下限として読む別の欄と、越えないときに何も言わない読み手を作るなら、反例(仮想化で子が窓の中だけの一覧)を既存の SUT で見分けてから
- 検証の所要(2026-12-05): 12/5 の生の AX の測定と同じ回
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — 12/5 に生の AX で測り、`.scrollView` に当たる全画面の容器では子の枠の和が内容の広さの下限でしかなく、ランナーの申告を変える必要がある

### OI-238 Flutter の iOS で、back() の縁の払いが戻らないのに、注記付きの ✅ を返す(どの画面でも。inapp-boost 42/42・xcuitest 12/12)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避可 — `tap("#btn_back")` で戻る(既存の 01_ナビゲーション の書き方)
- 優先度: 低 — 注記が「効かなかったかもしれない」と言い、後続の検証で赤になる
- 費用: 重 — 見込み: 本文が「直さない(木にも特性にも材料が無い)」。後続の検証で赤になる
- 補足: 57周目の確認

出典: 56周目 iultra F2(E2EY-Flutter の入れ子スクロール)。57周目 iultra が測った(M1Ultra の iPhone 18 Pro 6台)
- 観測: 入れ子スクロールの画面に限らない。送らずに back()・カードを押してから・縦に送ってから・横の棚の無い反転チャットの4条件がどれも 0/6、E2EX-Flutter のページャも 0/6、xcuitest モードも 0/12。in-app ブリッジは back() を持たないので、どちらのモードも XCUITest ブリッジの縁の払い(左端 +1pt から画面幅の 65% まで・0.05 秒押して 0.25 秒で引く。BridgeClient.swift の back の drag)に落ちる。対照: 同じ6台の E2EY-iOS(SwiftUI)は同じ4条件で 24/24 戻る・Flutter でも `tap("#btn_back")` は 6/6 戻る・押さずに速く払う `flickLeftToRight(startMarginRatio: 0.0)` は Flutter 0/6・SwiftUI 5/6。= 左端からの合成の払いを Flutter の iOS が戻る払いとして受け取らない。E2EX-Flutter の 01_ナビゲーション のコメントにも同じ記録(始点 x=1〜19・0.25〜0.8 秒のどれでも戻らない)
- 材料不足: Flutter 側が合成の払いを受け取らない理由(始点・速度・認識器)。✅ を赤にする直しは取らない —— 「木が同じ = 効かなかった」の読みは Compose の Android で a11y のキャッシュが前の画面の木を返して外れていた(11/16 に直した)。外れうる読みを根拠に赤にすると誤った赤を作る
- 測った(11/16・失敗時の木と実アプリ固定コーパスの全数): back() が押すのは木の `id == "BackButton"` のボタンだけで、それが無い Flutter・CMP・RN(JS の stack)・E2E-iOS の戻るボタンは縁の払いに落ちる。Flutter の iOS の戻るボタンを木で見分ける材料はラベルの語(アプリの tooltip「戻る」・Material の既定の「Back」)とアプリが付けた id だけで、木の要素に特性(traits)の欄は無い。型・寸法・位置は左上の「閉じる」「共有」のアイコンボタン(コーパスの地図の `CardButtonTypeClose`・E2EX-Flutter の全画面ダイアログの leading の閉じる)と同じ形 = 語の一致で拾うと取り違える(DR-3)。57周目の対照「E2EY-iOS は 24/24 戻る」は `BackButton` を押す経路で、縁の払い同士の対照ではなかった
- 測った(2026-11-25・手元 Sim・xcuitest モード・XCUITest ランナーに一時的な記録を足して特性(traits)を記録): SwiftUI の本物の戻るボタン(`UIAccessibilityBackButtonElement`)は `8724152321`、E2EY-Flutter の `#btn_back`(`FlutterSemanticsObject`)と E2EY-CMP の `#btn_back` は `8589934593` = 差の `1<<27` が戻るの特性で、**Flutter(と CMP)の戻るボタンはそれを立てない**。XCUITest ランナーが特性を申告しても Flutter の戻るボタンは見分けられない
- 次の一手: 直さない(木にも特性にも材料が無い)。Flutter が戻るの特性を立てるようになったら見直す
- 測った(2026-11-25・M1Ultra の Sim・inapp-boost・E2EY-Flutter に足した左端の帯で始まるポインタ列の記録 `#txt_touch_trace`・2回とも同じ値): `back()` の縁の払いは Flutter に届いている —— `trace=d1.0,437.0 m14 f100 l261.3,437.0 u316 g0`(DOWN x=1.0・MOVE 14本・最初の MOVE は DOWN の 100ms 後・最後 x=261.3・UP 316ms・その間と UP の 400ms 後まで Navigator の `userGestureInProgress` は一度も立たない)。= ポインタが届かないのではなく、戻るのジェスチャが始まらない。始まらない理由(その画面の遷移が縁の払いで戻る形か・押さえの 100ms か)は未測定。記録は SUT に残してある(後に木から外し、端末の統合ログの `ft-touch-trace:` へ出す形にした = 木の文字が変わると back() が効いたかの判定が「効いた」に倒れるため。E2EYAppCMP/docs/ui-contract.md)
- 棚卸し(2026-11-25 夜): 新しい材料なし(SUT の自己申告で、縁の払いは Flutter に届いているのに戻るのジェスチャが始まらないことまでは測ってある。直さない)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): SUT の記録(`ft-touch-trace`)に戻る操作の可否(Flutter の ModalRoute.popGestureEnabled)と遷移の作りを足して測れば、戻らない理由が分かる。戻ったかの確かめは木だけでなく画面の絵の差で見る案(M1Ultra での測定が要る)
- 再発(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r1-ilocal2): E2EX-Flutter の iOS(inapp-boost)の Exposed メニューの画面から `back()` → 注記「back appears to have had no effect」付きの ✅ → 次の `tap("#nav_sheet")` が解決できずに赤(1/1)
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — 11/16・11/25 に測り、始点・速度を変えた縁の払いはどれも Flutter の iOS で戻らず、戻るボタンを木で見分ける材料(特性・型)も無いと分かった
- 追記(2026-12-08・探索 r3 iultra): 再発: E2EX-Flutter の iOS(M1Ultra・inapp-boost)の詳細を積んだ画面で `back()` が戻らず「the tree is identical … no effect」の注記付きの ✅(2/2)・次の textIs が赤。E2E-Flutter のセレクタ画面でも 1/1
- 再発(2026-12-10・探索 r3 ilocal2): E2E-Flutter(iOS)のセレクタ画面からの `back()` が「the tree is identical … back appears to have had no effect」の ⚠️ つきで進み、次の `exist("#nav_selector")` が赤(1/1)
- 再発(2026-12-13・探索 r3 im4): E2E-Flutter(iOS・inapp-boost・M4Max -01)のスクロール画面で `back()` が戻らず ✅(2/2・run-20261213-035801-4f9047f0 の Im43_F構造 S0020 / S0030)。今回の注記は `back-crossed-tappables` だけで、木が同じなのに no effect の注記が付かない(木が同じなら `back-ineffective` を先に言う形は 2026-12-13 に直した)

### OI-445 E2EX-Flutter でシートを開いたまま背面のボタンを tap すると、失敗文がモーダルに触れず「waitSeconds: を足せ・scroll: を足せ」と案内する(SwiftUI・CMP・RN は「先に閉じよ」と言う)
- 状態: 再現済み
- 確認: 9d0cc0598(2026-11-30)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避可 — 先にシートを閉じる(失敗は赤で出るが、失敗文が待ち・送りを勧める)
- 優先度: 低 — 赤になる側・文言
- 費用: 重 — 見込み: Android は VM サービスで直済み。iOS の Flutter はブリッジの申告が要り全 SUT 確認が絡む

出典: 探索的テスト(2026-11-30 未明の5周目・版 9d0cc0598・`_work/explore-20261130/`) の iultra F1
- 観測: Flutter 4/4・xcuitest でも同じ。木の最前面に全面の `staticText "Scrim"` がある
- 材料: 「モーダルが背面を木から外した・先に閉じよ」の案内(`modalScopeHint`・`StepExecutor+TypeClear.swift`)はブリッジが `snapshot.modalScope`(`droppedCount > 0`)を申告した木でだけ立つ。Flutter の木にはその申告が無く、材料は全面の "Scrim" の名前だけ = 名前の一致に頼ることになる(DR-3)。直すなら Flutter の in-app ブリッジが `modalScope` を申告する側で、デバイスで材料を取ってから(2026-11-30 の担当 D の調べ)
- 同型(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r2-aultra F2): Android の Flutter(E2E-Flutter)でもダイアログを開いたまま背面への tap の失敗文が `cannot resolve the locator` だけでダイアログに触れない(3/3。CMP・RN・View は「close the dialog first」を付ける)
- 追記(探索 2026-12-04): 同型の再発(探索 2026-12-04): ①r1-ilocal(E2E-Flutter の iOS・inapp-boost で `#btn_show_dialog` を開いたまま `tap("#btn_maybe_dialog", scroll: .down)` が XCUITest へ落ちて2回払い(moved 0 of 874)・失敗文はダイアログに触れず「nothing moved … scroll: .up」・ダイアログは閉じずに残った・-02 1/1。CMP は「scroll search not started … close the modal first」で払わずに赤)②r1-ilocal2 F2(E2EY-Flutter の iOS・A8 戻るの横取りの確認ダイアログを開いたまま `tap("#btn_open_panel", scroll: .down)` が 4/4 で払わずに断る門を通らず2回払い、1.59 秒で「nothing moved at all … search with scroll: .up」(`.up` でも同じ文で `.down` を勧める)・trace に `modal-gate` / `modal-watch` が無く `scroll-search-end`(container=none・swipes=2)だけ・ダイアログは残り panel=closed)③r1-aultra(Android の E2EX-Flutter でアラートを開いたまま背面への tap の失敗文がダイアログに触れず waitSeconds を案内・1/1)④r2-imax F4(E2E-Flutter の iOS・確認ダイアログを開いたまま `openURL(自分のスキーム)` した後の `select` / `textIs` が「element not found」だけで赤・失敗時の木は `staticText "確認"`・`button キャンセル`・`button OK`・`staticText "Dismiss" (0,0 402x874)` の4つ・1/1。撮影では暗い膜の裏にライフサイクル画面が描かれている。CMP は遷移でダイアログが閉じて緑)⑤r2-im4(E2EX-Flutter の iOS でアクションシート・メニュー・長押しメニューを開いたままの裏への `tap(…, scroll: .down)` / `select(…, scroll: .down)` の赤がモーダルに触れない・各 3〜4/4。E2EY-Flutter の確認ダイアログを開いたままの裏の欄への `type(…, scroll: .down)` も同じ文・1/1)⑥r2-alocal(Android の E2E-Flutter で確認ダイアログを開いたまま `openURL` → 裏の `#txt_screen_title` の `textIs` が「element not found」だけで赤・ダイアログに触れない・Flutter の Android のダイアログは別の窓でなく申告が無い形)。材料は同じ(Flutter の木に `modalScope` の申告が無い・全面の `Scrim` / `Dismiss`)。Flutter のダイアログ形(キーボードが出ているとき)の誤った成功は 「キーボードを閉じるタップの後の画面の変化」(12/4 に直した)。材料(探索 2026-12-04 の r3-ilocal2・ブリッジの答えを直に読んだ): E2EY-Flutter の iOS の確認ダイアログが出たまま、in-app ブリッジ(port 8123・uiFramework=flutter)の `GET /snapshot` の最上位の欄は `keyboardShown, sessionBundleID, screen, truncatedCount, safeAreaTop` だけで **`modalScope` が無い**(`coveredByFrontWindow` も無い)。要素はダイアログの5つだけで scrollable の申告も無い。門は `if attempt == 0, !isAndroid, let scope = snapshot.modalScope`(`StepExecutor+ScrollSearch.swift:1605`)なので掛からない = Flutter の in-app は裏の要素を木から落としているのに、落とした事実(modalScope)を申告しない(観測済み)。回し直し 1/1 で `notExist("#btn_open_panel", scroll: .down)` も trace は `scroll-search-end` だけ・5.6 秒・注記 `tree-underreported` の ✅(「見た」と言えない notExist(scroll:) の直し(12/4) の⑤・OI-200 の形)。次の一手の候補: 次の一手を「Flutter の in-app ブリッジが、モーダルの幕(ModalBarrier など)が最前面にあるとき `modalScope`(外した要素の件数・枠)を申告できるか測る」に更新する(ブリッジの版を上げる)。Android の Flutter(r3-phys・Pixel 4a・ft_batch 1/1)も E2EX-Flutter で確認アラートを開いたまま `tap("#btn_toast", scroll: .down)` が「nothing moved at all … search with scroll: .up」でダイアログに触れずに赤(ダイアログは開いたまま・裏は押していない)
- 更新(2026-12-04・3dba13dbf): Android の debug / profile の Flutter のダイアログは、失敗文が VM サービスのダンプのダイアログ申告で名指すようになった(OI-200 ①と同じ判定)。払わずに断る門は変えていない。残る: iOS の Flutter(in-app が `modalScope` を申告しない・上の同型)と Android の release(ダンプが取れない。release でも ModalBarrier は全面の葉に dismiss を出すので、`isDismissable` を木へ載せるブリッジの版上げが材料 = 2026-12-04 の精査(コードの読み))
- 据え置き(2026-12-05・DR-268): 測った結果、軽く収まらない — iOS の Flutter で材料になるのは全面の "Scrim" の名前だけで(DR-3 で採らない)、in-app ブリッジが iOS の Flutter でモーダルを申告する材料が要る。その材料が得られたら見直す(VM サービスで答える DR-235 の iOS 化は見送り = e679593e3)
- 再発(2026-12-07・探索 ilocal2 F5・iultra・im4): Flutter の iOS でダイアログ・メニューを開いたままの `tap`/`exist(scroll: .down)` の赤の失敗文が「nothing moved at all」でダイアログを名指さない(縦・横 3/3)
- 追記(2026-12-07): Android の Flutter で探索(`scroll:`)の失敗文が暗幕の払いで「閉じたかも」と言う分は直した(止めた時点の木に暗幕が居れば「閉じていない・先に閉じよ」と言う)。探索の「見つからない」の文へ `flutterDialogHint`(VM サービスのダンプのダイアログ申告)を添える案は未着手: `scrollSearchFailureMessage` は同期でダンプへ聞けず、呼び手(`StepExecutor+Actions` ほか 8 か所)を async にして聞くか、探索の終わりに結果へ載せる口が要る
- 再発(2026-12-10・探索 r3 im4): E2EX-Flutter(iOS・M4Max)でシート・アラートを開いたまま裏のボタンを tap した赤が、モーダルに触れず「waitSeconds: を足せ・scroll: を足せ」と案内(2/2)
- 再発(2026-12-11・探索 r2 ilocal F3・iultra F1・imax F2): xcuitest モードの CMP・RN(と Flutter)でも同じ形 — アプリ内のダイアログ(Compose の popup・Flutter・RN の Modal)を開いたまま裏の要素を狙った赤が、ダイアログを名指さず「waitSeconds を足せ」と言う。再現(各 1/1・版 f60aeafe9): ilocal(M2Ultra iPhone 18 Pro -02・E2E-CMP / E2E-Flutter / E2E-RN のダイアログ画面)・iultra(M1Ultra -01〜-03・同)・imax(M1Max -02・同。CMP・RN・Flutter) とも、ダイアログ(`#btn_show_dialog`)を出したまま `tap("#btn_maybe_dialog")` / `tap("#tab_about", waitSeconds: 3)` が `cannot resolve the locator: id=…` + `Without waitSeconds: this command looks for the element … add waitSeconds:`(Flutter・RN は更に `neither waiting nor scrolling helps`)。`exist(waitSeconds:)`・`tap(scroll: .down)` の赤もダイアログに触れない(「nothing moved at all … search with scroll: .up」)。失敗時の要素一覧はダイアログの要素(CMP は scrollView + 見出し + ボタン・RN は見出し + ボタン・Flutter は見出し + ボタン + 全面の "Dismiss")だけで、裏が木に無い事実は手元にある。対照: inapp-boost の CMP・RN は同じ形で「a modal view or popup layer … is open … close the modal (dismiss the dialog) first — waiting will not bring back what is behind it」と名指す(Flutter は inapp-boost でも名指さない = この項目の本体)。SwiftUI の `.alert`(xcuitest)は 3c382348f で名指す(2/2)。原因の観測: 材料不足(3c382348f の名指しは UIAlertController の role alert の木が対象。これらは role alert でない木で、xcuitest の木にダイアログの要素しか無く `modalScope` を申告する in-app ブリッジが無い。ソースのコードまでは追っていない。ネイティブでない Compose のダイアログが `AlertTreeScope.frontInAppAlert` の対象外で設計どおりの可能性が高い、は推測)。注意: この項目の見出しは「SwiftUI・CMP・RN は先に閉じよと言う」と書くが、xcuitest の CMP・RN では言わないので、見出しの記述は inapp-boost に限ると確かめる価値がある
- 追記(2026-12-11・探索 r3 iultra F2・ilocal F5): xcuitest の材料 — RN・Flutter(E2E 系)のダイアログを出したままの `tap(scroll:)` / `scrollTo` の赤はダイアログを名指さず「the opposite direction was not searched — search with scroll: .up」(各 7/7)。SwiftUI の fullScreenCover を開いたままの `ft_scroll_to` も全画面を名指さず「direction: .up」「waitSeconds:」(1/1)。xcuitest の素の `/snapshot` にダイアログを示す欄は無く(トップの欄は elements・truncatedCount・keyboardShown・safeAreaTop・screen だけ・全要素の axClass は "UIView")、失敗時の木はダイアログの要素だけ(CMP は先頭に全面の scrollView・Flutter は全面の staticText "Dismiss"・RN は短い木のまま)。アプリ自身のアラート(`alert`)だけは 2026-12-11 に止まり方を問わず名指し、従えない案内を外した

### OI-504 RN の Android で、確認ダイアログ(戻るの横取り)を開いたままの背面のボタンへの tap、ドロワーの暗幕「Close drawer」への tap が ✅ のまま効かない
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 要注意 — 押した後に結果を確かめれば赤になる
- 優先度: 中 — 誤った緑
- 費用: 重 — 見込み: 手前の覆いが Android の木に出ず当たり判定も取れない。木の形から推す直しは規則で不可(据え置き済み)

出典: 探索 2026-12-03 の r3-alocal F2・F3
- 観測: ①E2EY-RN の Android の「戻るの横取り」で確認ダイアログを出したまま `tap("#btn_open_panel")` → ✅(注記なし)・効かない(DSL 1/1・MCP 1/1)。赤になる回の失敗文は「swallowed」とだけ言いダイアログを名指さない ②ドロワーを開いたまま `tap("Close drawer")` → ✅(注記なし)・閉じない。暗幕の中心はドロワーの面の下(adb で (640,1590) は開いたまま・(1150,1590) は閉じる)(DSL 1/1・MCP 3/3)
- 測定(12/03・1fea98020・emulator-5556・MCP): ①確認ダイアログを開いた木は、ダイアログの中の文字とボタン(`#txt_discard_title`・`#btn_discard`・`#btn_keep`)と背面の要素だけで、暗幕(SUT の `styles.overlay` = ラベルも testID も無い全面の View)とダイアログの白い枠は木に無い(別の窓でもない)。tap の注意点「Android でラベルも testID も無い自前の暗幕は見えない」の形そのもの ②ドロワーを開いた木(探索の r1 の生の木)は暗幕 `Close drawer`(z=28・0,324 1280x2532)と項目(z=32・x 48〜1032)だけで、ドロワーの面(ラベルの無い View)が無い。押した暗幕の中心 (640,1590) は項目のどれにも覆われず、面の下にある
- 原因(観測): どちらも手前の覆いがラベルの無い View で、Android のアクセシビリティの木に出ない。Android のブリッジはアプリの外から木を読むので、撃つ点の当たり判定も取れない。項目の列から面の広がりを補うのは、木の形から手前を推測する直し(fm-occlusion.md)なので入れない
- 方針: 据え置き。利用者向けには tap の注意点(ラベルの無い暗幕・面)で案内する。押した後に結果を確かめれば赤になり、失敗文は「swallowed」と言う
- 追記(探索 2026-12-04): (関連): 再発なし。r1-alocal の RN の Android A8 で確認ダイアログ(同じ窓の重ね描き)を出したまま `pressEnter` → 注記なしの ✅(木に焦点の欄(裏の `#field_title`)が残る・従来の ACTION_IME_ENTER の経路)・ダイアログは残り画面は変わらない(OI-504 ①の同型。押す相手が欄の Enter)。

### OI-161 横向きの低い一覧で maxSwipes が足りない・Flutter のはみ出した欄の帯を押しても当たらない
- 状態: 再現済み
- 確認: コミット未記録(2026-11-03)
- 属性: 据え置き・材料が無い・木に材料なし・低頻度
- 運用: ①回避可 — `maxSwipes:` を上げる ⑧要注意 — 何も起きずに ok・後続で赤
- 優先度: 中 — ⑧何も起きずに ok・他は回避可か文言
- 費用: 重 — 見込み: ⑧は外から当たり判定を聞く手が無く、押した後の焦点で見るしかない(据え置き済み)

出典: `_work/explore-20261103b/findings-*.md`(7周目・11/3)。①横向きの低い一覧で1回の送りが行の高さを下回り既定の maxSwipes で届かない(ascroll F1)⑧Flutter の横向きで Column からはみ出した欄の、木の上では覆われていない帯(タブの上の 32px)を押しても何にも当たらない(親の箱の外の子へ Flutter のヒットテストが届かない)= 覆われた対象の見えている部分を押す tap は注記付きの ok のまま何も起きない
- 11/4: ①の型の追加の観測: M1Max の Emulator 4 台・横向きで、貼り付く見出し・グリッド・伸縮するヘッダの探索が 12/12 赤(「still moving … raise maxSwipes」。HEAD の対照は無し)
- 11/7: ①払いは容器の高さの 69%(88px)・送り量 ≈ 指の移動 − タッチの遊び 24px・行は 168px で容器より高い = 行が容器より高い低い一覧の形。直すなら払いの長さ
- 11/7: ⑧レンダーツリー(debug ビルドの `debugDumpRenderTree`)で欄は Column の箱の完全に外にあり、a11y の木には出ない(座標で直接撃って 6/6 無反応)
- ③④(払いの始点の形)は OI-58 へ
- 評価 8回目(11/23): 縦向きでも、作成(MCP)では届き本番(inapp-boost)では届かない形が出た。11/23 に `maxSwipes:` を動いた距離で数えるよう直した(容器の長さに満たない払いは動いた割合だけ数える・最大で上限の2倍。`ScrollSearchBudget.weight`)。①の形(1回 88px・容器 218px = 比 0.4 → 0.5 本と数える)では届く距離が2倍になるだけで、60 行の一覧の端には既定の回数で届かない(所見の `maxSwipes: 150` が 75 相当になる見積もり・デバイスでは未確認)= ①は残る
- 棚卸し(2026-11-25 夜): 新しい材料なし
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): ⑧(Flutter の Column の外の欄)は外から当たり判定を聞く手が無く、押した後に焦点・キーボードが出たかで見るのが材料
- 再発(2026-11-30 午後・6周目の alocal・手元の Emulator): ①E2EY-Android(View)・E2EY-RN の A9 で半分のシートを開いたまま背面に `scrollTo("#row_main_25")` が「scroll area reached its end」で赤(DSL 各 1/1・MCP 1/1。13周目 amax F2 と同じ形・44c17b720 でも変わらない)②E2EX-Android の横向きで縮んだボトムシートを開いたまま `tap("#row_sheet_25", scroll: .down)` がシートを閉じて赤(1/1・注記「the swipe started on #touch_outside」。縦・暗い外観・大きい文字は緑)
- 追記(探索 2026-12-04): ①再発(探索 2026-12-04): r1-alocal(E2E-Android の `#nav_scroll` を横向き・`tap("#row_40", scroll: .down)` が一覧の高さ 158px の容器を 80px ずつ送り 15 本で尽きて赤・emulator-5558・1/1)・r1-amax(横向きの E2E の低い一覧(高さ 104〜158px)で CMP・RN が maxSwipes 不足の赤・Flutter と View は緑)・r2-aultra(E2E-CMP 横向き + 大きな文字で `#list_rows` が高さ 66px になり `tap("#row_25", scroll: .down)` が 35px ずつしか送れず maxSwipes 8 で赤・1/1。失敗文は既に払っている `#list_rows` をさらに scrollFrame に勧める = OI-192 の近縁)。④再発: r1-ilocal(E2EY-CMP の iOS・A9 で sheet=half のまま `tap("#queue_row_21", scroll: .down)` が背面の一覧 (0,192 402x291) を送って端まで行き、逆走査の後に赤・1/1。失敗文は `#list_queue` も言わない = 「容器が複数のときの案内」(12/4 に直した) の形)。⑧再発: r1-aultra(E2E-Flutter の Android 横向きで、Column からはみ出してタブの下に一部だけ見える `#btn_input_clear` への `tap` が ✅(注記「closed the keyboard … the target was collapsed, covered by a bar …」)なのに入力は消えず、続く `textIs("single=")` が `single=abc` で赤・BOTTOM OVERFLOWED BY 241 PIXELS・-03・DSL 1/1)。
- 再発(探索 2026-12-04 夜・aultra・M1Ultra の Android Emulator -01 ほか 1 台): 横向きの E2EX-Android「貼り付く見出し」(一覧の高さ 707px)で `tap("#row_s_F3", scroll: .down)` が払い 15 本 + 逆走査 8 本で届かず赤(DSL 2/2・MCP の ft_scroll_to 1/1)。alocal も横向きの E2E-Android の低い一覧(158px)で MCP の ft_scroll_to が 139.7 秒かけて届かず(1/1)
- 再発(2026-12-09・探索 r3 im4): ④の RN の形 — E2EY-RN(iOS)・-02 で sheet=half のまま `tap("#queue_row_21", scroll: .down)` が背面の一覧を送って(moved 571 of 874)端まで行き、逆走査の後 ❌「If the element is on that side, search with scroll: .up」。`#list_queue` を名指さない。1/1(run-20261209-061815-7c438aae)。同じ画面の Flutter は ✅
- 再発(2026-12-10・探索 r1 imax): ④の SwiftUI(E2EY-iOS)の形 — 縦・sheet=half のまま `tap("#queue_row_20", scroll: .down)` が背面の一覧(`top=row_main_00` → `row_main_32`・容器 0,163 402x710)を送って端まで行き、逆走査 8 本(各 3.6 秒)の後に赤(所要 37 秒・注記 sheet-collapsed / xcuitest-tree-no-match)。キューは一度も送られない。M1Max -02・1/1(run-20261210-035042-74765cb3 の Imax1_I.T01)。12/09 r3 im4 は RN の形
- 再発(2026-12-13・探索 r2 ilocal): ④の RN の横向きの形 — E2EY-RN(iOS・手元 -01)の sheet=half で `tap("#queue_row_21", scroll: .down)` が背面の一覧(0,130 874x252)を送り切って逆走査の後に赤。`#list_queue`(0,320 874x188)は一度も送られず、失敗文は scrollFrame も `#list_queue` も名指さず「Raising maxSwipes will not help / waitSeconds」だけ(1/1・run-20261213-032950-48e71afa)

### OI-822 隠れるバー(E2EY A10)で、送って隠れたバーの部品への `scroll:` なしの `tap` の赤が「scroll: を足せ(.up)」の案内を落とし、従っても直らない `waitSeconds:` だけを勧める(Flutter の iOS は毎回・Android の View は止まった位置しだいで 8 回中 2 回)
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 据え置き・材料が無い
- 運用: 合否に響かない — 赤は正しい。対処文が従っても直らない(`scroll: .up` を足せば届く)
- 優先度: 低 — 文言(従えない対処文)
- 費用: 軽 — 見込み: 案内の前提 `contentOverflows` の1箇所。不確か: 広げた条件が収まった一覧(従っても直らない側)で出ないかの確かめ

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r5 im4 F1・alocal F1
- 観測(im4 F1): M4Max iPhone 18 Pro(iOS 27.2)-01・inapp-boost・E2EY-Flutter の A10・縦で `tap("#nav_hide_bars")` → `scrollDown()` → `tap("#btn_bottom_a")` が「cannot resolve the locator … add waitSeconds:」だけ(2/2・run 20261212-194811Z-e287d81f / -200702Z-1002b1c3)。同じ run の横向きのホームの一覧の赤と、E2EY-RN(iOS)の同じ手順の赤には「If it is off the screen or was hidden by scrolling (for example a bar that hides while the list scrolls), add scroll: …」が付く。`tap("#btn_bottom_b", scroll: .up)` は緑
- 観測(alocal F1): 手元 Pixel 10 Pro(Android 17)-01/-03・E2EY-Android(View)の A10 で `tap("#row_h_30", scroll: .down)` → `bars=hidden` の後の `tap("#btn_top_action")` / `tap("#btn_bottom_b")` が 8 回中 2 回、waitSeconds: だけの赤(run-20261213-045506-eb01a89f の S0070 ほか)。他の 6 回は scroll: の案内が付く。`tap("#fab_hiding", scroll: .up)` は 4/4 緑
- 原因の観測: 観測済み(コード + 木)— 案内は `Sources/FTCore/StepExecutor+ScrollOffHint.swift:13-15` の `verticalScrollOffHint` が `contentOverflows`(:136〜)が真のときだけ出す。Flutter(iOS)の木は容器 (0,174 402x700) に対し先頭の行が上端に揃い、末尾の行は高さ 56 の行が 28 に切られて下端に揃う(切られた行の印は「兄弟の中央値の半分**未満**」で、ちょうど半分は当たらない)。View(Android)の落ちた回は端の行が 124〜158px 残り(兄弟の中央値 168 の半分以上)、案内が出た回は末尾の行が高さ 12。View の容器が縦の `scrollActions` を申告していたかは未確認
- 次の一手: 前提を「端の行が縁で切られている(半分ちょうどを含む)」か「容器が送れる」に広げる案が、収まった一覧(メモの空のフォルダ・ホームの一覧)で発火しないかを既存の SUT と `ScrollOffHintOverflowTests` で確かめる
- 関係: 木の外の入力欄への type が waitSeconds: だけを勧めた形(2026-12-13 に `scroll:` を先に案内するよう直した)と同じ型の別の形(案内の前提の判定)。コードのコメントが認める「端の行がちょうど縁で揃って次の行が木に無い形は見逃す」が、隠れるバーの画面で常態になる形
- 観測(2026-12-13・要測定の周・M1Ultra iPhone 18 Pro・E2EY-Flutter A10・3/3): 末尾の行 `row_h_21 (0,846 402x28)` は兄弟の中央値 56 のちょうど半分で、`StepExecutor+ScrollOffHint.swift:163` の切られた行の印 `height < 中央値*0.5` が 28 < 28 で偽 → iOS の木は `scrollActions` が無く縁をまたぐ行も無いので `contentOverflows` が偽になり案内が落ちる。in-app の /snapshot はこの容器の `scrollExtent` を申告する。反例(Flutter 12 画面・CMP 13 画面を巡回): `scrollExtent` で送れると判定すると収まっている一覧でも立つ(余り 6〜33pt)。`<=` は容器 16 件中 1 件だけ変わるが、端の行がちょうど半分に当たる収まった一覧を見分ける材料が無い(実アプリのコーパスに `scrollExtent` も無い)
- 据え置きの理由と見直す条件: 赤は正しく案内が落ちるだけ(合否に響かない)で、見分ける材料が無い。端の行の切れを木が申告する(容器の内容の高さが実アプリのコーパスにも載る)ようになったら見直す。直すなら `<=` が最も軽い(SweepHarness の全数を数え直す)

### 据え置きの理由: OS や機械の側
### OI-480 Pixel 4a(実機)の Chrome で、ページの本文が a11y の木にも DOM にも出ない
- 状態: 再現済み
- 確認: 9177abc78(2026-12-02)
- 属性: 据え置き・OS や機械の側
- 運用: 回避不可 — 検証が URL 欄の値だけになり、本文の描画が壊れても緑になりうる
- 優先度: 中 — ブラウザの本文を確かめるシナリオが実機の Chrome で書けない

出典: 評価 14回目の s_wn_chrome_4a(weathernews.jp・example.com)
- 観測: `the browser published no page content to the accessibility tree at all — not even a webView container, only its own chrome` が毎回。`waitFor` は 3 秒変化が無いと早く諦める
- 未観測: DOM への退避(DS-20)が働かない理由(Chrome の DevTools の口が開いていないか・退避の条件に入らないか)。Emulator の Chrome では同じ評価の s_yahoo_chrome_and が本文を読めている
- 次の一手: 4a で `fleetest snapshot` と DOM の口(`adb forward` の devtools)を確かめ、退避の判定の記録を採る
- 測定(2026-12-02・MCP): 4a で `ft_open_url https://example.com/` の後 13 秒・読み直し 2 回とも Chrome の外枠だけ(絵では本文が描かれている)。
  4a = Android 13・Chrome 158.0.8127.44 / Emu -05 = Android 17・Chrome 149.0.7827.5(Emu は評価で本文を読めた)。どちらも `enabled_accessibility_services` は null。
  DOM の退避(WebViewDOMFallback)はアプリ自身の WebView だけが対象で、非 debuggable の端末の Chrome は devtools のソケットを開かない(コードで確認)
- 追加の測定(2026-12-02): Pixel 3a(Android 12・Chrome 158.0.8127.42)でも同じく本文が出ない = 実機の 2 台(Android 12・13)で再現。利用者向けの注意(webview の「Android 実機の Chrome」の節・known_caveats)に、アドレスバーの値と画面の比較で確かめる・Emulator で回す、を書いた
- 据え置き(2026-12-02 ユーザー決定): 版か実機かを分けるには Emulator の Chrome を 158 へ上げる必要がある(Play ストアのサインインか外部の APK)。利用者向けの注意(webview の「Android 実機の Chrome」の節)に対処を書いたので測らない。見直すのは実機の Chrome で中身を確かめたい要望が出たとき
- 検証の所要(2026-12-02): 約6分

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

### OI-315 E2EX-CMP の iOS(M4Max)で、検索バーの入力欄を空にできず赤(clearInput が「空にできない」/「成功と言ったが値が残る」)
- 状態: 再現済み
- 確認: b1707fd1c(2026-11-27。原因は観測済み = M4Max の macOS 26 で OCR が使えない)
- 属性: 据え置き・OS や機械の側・環境側
- 運用: 回避不可 — macOS 26 の機械(M4Max)では毎回赤。macOS 27 の機械では緑(DR-236)
- 優先度: 低 — 特定の機械だけ・赤になる側(誤った緑ではない)
- 費用: 重 — 見込み: macOS 26 の機械でのみ毎回赤。OCR 依存の判定(環境側)
- 原因(2026-11-27): M4Max の macOS は 26.7.3。この欄(Material 3 の SearchBar の iOS)の value は入力でなく説明文「検索候補は次のとおりです」(12 文字)なので、
  消去の確かめは欄の絵を OCR で読んで「何も描かれていない」ときだけ通す(`clear-residual-not-drawn`・利用者向けの注意点に記載)。OCR は macOS 27+
  でしか動かない(`OCRSupport`)ので、M4Max では毎回「判断できない = 赤」になる。失敗時の絵では欄は空(プレースホルダとカーソルだけ)。
  失敗文は「OCR is off for this run(設定で切った)」と言い違えていた → 「requires macOS 27+ and this Mac runs an older macOS」へ直した
- 決定(2026-11-27・DR-236): 今のまま(除外表に足さない)。M4Max が macOS 27 になれば赤が消えるので、そのとき閉じる

出典: 回帰(`Scripts/regress.py`)の 2026-11-18(`_work/regress-20261118/`)と 2026-11-20(`_work/regress-20261120/`)。どちらも M4Max の E2EX-CMP / ios-inapp-boost の2本(2026-11-19 の回帰では出ていない)
- 観測: ①`検索バーで検索できること.S0040` が「The driver returned an error (422): could not empty the field (12 character(s) still there after 4 round(s))」②`検索バーで検索できること.S0030` が「clearInput reported success but the value remained: "検索候補は次のとおりです"」。②の残った値は入力した文字ではなく、検索候補の読み上げの文に見える
- 次の一手: 失敗時の木(欄の value に何が入っているか・候補の窓が前面か)を M4Max で採る。他の機械で出ない理由(OS の版・負荷)を確かめる。原因を観測するまで直さない(MN-108)
- 回帰 11/21 08:01(`_work/regress-20261121/regress.log`・24 対象・全マシン): M4Max で再出(3回目)。`検索バーで検索できること.S0040` の `clearInput "#field_search"` と S0030 の `type "ap" (replace)` の 2 本
- 11/23 の全マシンの回帰: M4Max の E2EX-CMP(iOS・inapp-boost)「検索バーで検索できること」S0030・S0040 で同じ形(`could not empty the field (12 character(s) still there after 4 round(s))`・`clearInput reported success but the value remained`)
- xcuitest モードの全体の回帰(2026-11-26 夕・652aa2c): M4Max の E2EX-CMP で `clearInput "#field_search"` と `type "ap" (replace)` の赤(2本)= 同じ形が M4Max でだけ続いている
- 範囲を絞った回帰(2026-11-27 未明・b1707fd1c・iOS の inapp-boost 12 対象 + Android 4 対象): M4Max の E2EX-CMP で同じ2本が同じ形の赤(他の 15 対象は緑)
- 4周目の探索(4周目・版 cec0cba12・r4-im4 の追記): M4Max の E2EX-CMP の **xcuitest モード**で「検索バーで検索できること」S0030・S0040 が「could not empty the field (12 character(s) still there after 4 round(s))」で赤 = 同じ形
- 回帰 20261209-172238・20261210-141448(12/9・12/10): M4Max の E2EX-CMP(iOS・inapp-boost)で同じ2本・同じ形。失敗文の末尾は2本とも「not checked against the screen: On-device OCR … requires macOS 27+ and this Mac runs an older macOS」= DR-236 の形のまま
- 全マシンの回帰(2026-11-29 夜・60b0037b2・xcuitest モード込み・`_work/regress-20261129b/`): M4Max の E2EX-CMP の xcuitest モードで S0030・S0040 が同じ形(`could not empty the field (12 character(s) still there after 4 round(s))`)。他の機械は緑
- 全マシンの回帰(2026-11-30 未明・3d0bd723c・xcuitest モード込み・`_work/regress-20261130/`): M4Max の E2EX-CMP の xcuitest で S0030・S0040 が同じ形。他の 37 対象は全部緑
- 全マシンの回帰(2026-11-30 昼・dc7f30d58・`_work/regress-20261130d/`): M4Max の E2EX-CMP(inapp-boost)で `検索バーで検索できること` の S0030・S0040 が `clearInput("#field_search")` の「could not empty the field (12 character(s) still there after 4 round(s))」で赤(2本)
- 探索 2026-12-03(`_work/explore-20261203/`・版 fc21726d9)の r1-im4 F1: M4Max の E2EX-CMP(inapp-boost・broadcast 4周)と xcuitest モードで S0030・S0040 が同じ形の赤(毎回)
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

### 据え置きの理由: 費用に見合わない
### OI-848 MCP の「アラートが出た」の注記で、前の木のアラートを描かれていない(0x0・画面外)ものまで数え、同じラベルのアラートが前面に出たのを言わないことがある
- 状態: 経路確定
- 確認: d6931d10b(2026-12-14 の測定。コードを追った結果・デバイスで再現していない)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — MCP の注記が出ないだけ
- 優先度: 低 — MCP だけ・注記だけ・害の出る形を見たことが無い
- 費用: 軽 — 見込み: 前の木の側を「描かれているアラート全部」(面積があり画面と交わる。`AlertTreeScope` の `front` と同じ条件で、いちばん手前に絞らない)で数える。ft_batch の側は前後とも同じ条件にする

出典: 2026-12-14 のリファクタリング(段3: MCP と DSL の判定の重複の洗い出し)
- 観測(コード): `MCPServer+Hints.swift` の `appearedPromptNote` は、前の木のアラートを型が alert の要素全部(大きさ・位置を見ない)のラベルで集め、今の木の側は `AlertTreeScope.frontInAppAlert`(描かれている・いちばん手前)で取る。前の木に同じラベルの描かれていないアラートが残っていると、前面に出たアラートを「元からあった」と読んで注記を出さない。`MCPServer+Batch.swift` の `batchAlertAppearedNote` は前後とも型が alert の要素全部で数える(対称だが、描かれていないアラートを「出た」と数えうる)
- 測定(2026-12-14): ①`Tests/Fixtures` 全部と `_work` の監査・探索の記録の JSON = 木 1,594 個のうち型が alert の要素を持つ木は 1 個・描かれていない alert は 0。②失敗時のレポート(`TestProjects/*/reports` と `_work` の `.md` の「Element list at the moment of failure」)= alert の行を持つ木 2,739 個・大きさ 0 か画面の外の alert は 0。E2E の結果 JSON は木を持たない(`"alert"` は 29 ファイルともシーンの題名だけ)。レポートの木は失敗した時点だけで、アラートを閉じる途中の木は含まない
- 直し方の注意(反例): 前の木を「いちばん手前のアラート」だけにすると、2枚重なったアラートの手前を閉じて裏の1枚が見えたときに「出た」と誤って言う。前の木は描かれているもの全部で数える
- 据え置きの理由: 描かれていないアラートが木に残る形を約 2,700 個のアラートの木で一度も観測していない(直す前の観測が無い)・影響は MCP の注記の欠落だけ。残る隙はアラートを閉じる途中の木で、採るにはデバイスでその瞬間を撮る必要がある
- 見直す条件: MCP の監査・探索で、アラートが前面に出たのに ft_tap / ft_batch の注記が黙った回、または描かれていない alert を持つ木を見たとき

### OI-851 「動いたか」の比較が、比べる領域を前後の木で別々に採るので、領域が片方だけで採れた・前後で違う容器に決まった回は、止まっている一覧を「動いた」と読む
- 状態: 経路確定
- 確認: ee6cfb686(2026-12-14 のコーパスの測定)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — 切り替わった1組だけ「動いた」と読み、次の組は前後とも同じ経路に戻る。ft_swipe は読み1回ぶんの遅れ。DSL の探索は端の判定(動かない周回が `unmovedRoundsToStopSearch` = 2 回続く)が数え直しになって送りが最大 2 本増え、`lastMoveAt` も進むので端の読み込み待ちも延びうる(本数の上限に先に届くと失敗文が「本数を使い切った」側になる)。誤った緑へ倒す筋書きは無い
- 優先度: 低 — 遅さだけ・害の出る形を見たことが無い
- 費用: 軽 — 見込み: 領域を前の木で1回だけ採り、両方の木をその同じ領域で絞る

出典: 2026-12-14 のリファクタリング(段2)のコードレビュー
- 観測(コード): `SearchContentRegion.sameContent` と探索の署名(`StepExecutor+ScrollSearch.swift` の `searchSignature`)は、比べる領域(名指し → 申告された容器 → 形から採った容器 `ContainerGeometry.overflowingContainer` → nil = 木全体)を各読みで採り直す。どちらも直前の読みとの比較(ft_swipe は `previous`、探索は周回ごとに置き換える `previousSnapshot`)。探索の「動いた」は `unmovedRounds` を 0 に戻し `contentEverMoved` / `lastMoveAt` を立てる
- 測定(2026-12-14・一時のテストで固定コーパス 54 画面 × 上下): 領域の経路は申告された容器 62・木全体 44・形から採った容器 2(`sutec-home` だけ)。領域の外の要素を1つずつ消すと領域が変わるのは 606 回中 2 回で、どちらも `sutec-home` の上で半分切れた見出し「カテゴリ」(y=-17。ページと一緒に流れる)を消したとき = 消えるのはページが実際に動いたときなので「動いた」は正しい。連続した木の組 3 つ(`Tests/Fixtures/EdgeSignature`・`OwnMoveTrees`)は全部申告された容器の経路で前後の領域が一致
- 据え置きの理由: 害が出るのは「一覧は止まっているのに、領域の外の流れない表示(時計・ティッカー)が読みのたびに形から採った容器を出し入れする」形だけで、コーパスに無い。起きても直前の読みとの比較なので、読みのたびに切り替わり続けない限り ft_swipe は読み1回・探索は送り最大 2 本の遅れで済む
- 見直す条件: ft_swipe の「The list may still be coasting」が止まった一覧で出た・探索の端の判定が遅れた回の trace に、形から採った容器と木全体の比較が交互に出たとき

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

### OI-370 リモートで回した run の失敗文のクラス名が、濁点の分かれた形(NFD)で出る
- 状態: 据え置き
- 確認: 07d7fc00a(2026-11-23)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない — fleetest の照合は Swift の比較(正準等価)で通る。出力を文字列で拾う側(スクリプト)だけが一致しない
- 優先度: 低 — 注記・文言だけ

出典: シナリオ作成の評価 9回目(2026-11-23 17:05〜20:30・`_work/scen-eval-20261123b/`。版 07d7fc00a = 0.24.0。作成 86 セッション・本番は手元・M1Max・M1Ultra・M4Max・iPad・Duo・SE3。一覧は同フォルダの `ISSUES.md`・作成の所見の要約は `digest-aa〜ae.md`・観測メモは `findings.md`)
- 観測: M1Ultra へのディスパッチで `Error: every scenario of スクラッチダーク確認 is a draft (@Draft)` の「ダ」が `タ` + 結合の濁点(e3 82 bf e3 82 99)。ソースのクラス名は NFC(e3 83 80)。評価のキットの `q2.sh` が名前の一致で外せず、同じ断りを8回繰り返した
- 原因(11/23・確認): Foundation の `Process` は引数を NFD に分解して子へ渡す(`Process` で `printf` に「ダ」(e3 83 80)を渡すと e3 82 bf e3 82 99 が返る)。リモートへの `ssh` も子なので、受け取った `--scenario` の名前を文言にそのまま出すと NFD になる
- 範囲(11/23・評価 9回目の結果 JSON 2,979 個・日本語の値 57,026 個): NFC でない値は `reportPath`(リモートから集めたレポートのパス)の 1,260 個だけで、シナリオの ID 等の識別子は全部 NFC
- 据え置きの理由: 照合は Swift の比較(正準等価)で通り、APFS も正規化を区別せずに開く = 合否・表示・ファイルを開く操作に響かない。響くのは出力をバイト列で比べるスクリプトだけ。見直す条件: 識別子(シナリオ ID・バリアント名)に NFD が混ざり、拡張などの文字列比較で取りこぼす実例が出たとき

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

### OI-256 ランナー機の上で、そのランナー機に固定した実行プロファイルを `--device-machine <自分の名前>` で回すと、自分自身へ ssh しようとして落ちる
- 状態: 再現済み
- 確認: コミット未記録(2026-11-17)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 手元から `--runner <機>` でディスパッチする
- 優先度: 低 — ランナー機で直接 fleetest を起こす保守者の迂回の経路だけ

出典: 61周目 phys F1(M1Ultra のランナーのクローンで `ios-iphone13` を回した・2/2)。`--runner local` だけでは「pass --device/--device-machine explicitly」と断られ、その案内どおり `--device-machine M1Ultra` を付けると「Could not resolve hostname m1ultra」で落ちて ran=0(従えない案内)。ランナー機が自分の名前を自分と判定しない理由はコードで確かめていない(原因は材料不足)
- 原因(11/17・コードと M1Ultra の登録簿で確かめた): ランナー機の登録簿は自分(`local`)しか持たず、「M1Ultra」のようなマシン名はディスパッチする側だけの概念(ユーザー決定・`FTCore.RunnerProfileView`)。手元から `--runner M1Ultra` で送る通常の経路は、プロファイルを「そのランナーから見た姿」へ畳み(`RunnerProfileTransfer`)、`--device-machine` も常に `local` で渡す(`RemoteRunArgs.build`)。ランナーのクローンの fleetest を直接起こす迂回(探索の手引きの代替)だけが畳まれていない生のプロファイルを読み、自分に固定されたデバイスを別のマシンと見なして、その名前へ ssh する。利用者の経路では起きないので据え置き。欠陥は、この迂回の経路で出る「--device-machine を付けよ」の案内がランナー機の上では従えないことだけ

### OI-253 横向きの iPad の WebView 画面で、欄へ type した後の `tap("送信")` と `hideKeyboard()` が赤(iPad Air・iPad Pro)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-17)
- 属性: 据え置き・費用に見合わない
- 運用: 回避可 — 縦向きで書く
- 優先度: 低 — 横向きの iPad の WebView だけ

出典: 60周目 ipad F1(iPad Air だけ 2/2・同じ run の iPad Pro は「nudged」で緑)・F2(両機 2/2)。キーボードでタブバーが押し上がり、送信が WebView の見える範囲の外に出て木から外れた。閉じようとしたタップ (73, 78) は「戻る」ボタンの 1pt 隣。hideKeyboard は背景のタップも Enter も効かず、iPad のキーボードの閉じるキーは使わない
- 測った(11/17・iPad Air の Simulator・横向き 1180x820): WebView の見える範囲は (0,126 1180x210) で下端 336、「送信」(16,339) はその 3pt 下 = 見える範囲の外(XCUITest の木では ⚠️scroll-leftover)。Pro は寸法が違い端に残ったので寄せて押せた(Air だけ赤の差はこの 3pt)。キーボードを閉じれば WebView が伸びて届くが、WKWebView の欄は外側のタップでも Enter でも焦点を失わず閉じない(DSL で両機 2/2)。iPad のキーボードの右下に閉じるキーがあるが、XCUITest ブリッジはキーボードの部分木をキーごと木から落とす(`BridgeRouter+Snapshot.gather`)= 押す口が無い
- 直した(11/17): 閉じるタップの点が戻るボタンの当たり判定の余白(枠の 1pt 右・12pt 下で戻るが押されホームへ遷移 = MCP の ft_hide_keyboard で再現)に落ちていた → ボタン類(`KeyboardDismissPoint.slopControlTypes`)の周りの余白(`controlHitSlop`)の外の空きを先に選び、無ければ OS の入力補助バーの Done、それも無ければ余白の中の空き、最後に Enter。点は (172,78) へ移り画面は変わらない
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

### OI-209 this* だけのシナリオがステップ0件で赤(1回)・値の改行で表示が割れる・ft_scroll_to の文言ほか
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・費用に見合わない
- 運用: ①再実行で吸収(4回中1回)②⑤合否に響かない(表示・文言)④誤った赤(MCP だけ)
- 優先度: 低 — 誤った赤・文言・MCP だけ

出典: `_work/explore-20261109i/findings-*.md`(48周目・11/9)。①`this*` だけのシナリオが 28ms でステップ0件・失敗文なしの赤(ilocal F1 4回中1回。結果 JSON は passed:false・steps 0・workerAnomalies なし・クラッシュ報告なし。回し直すと緑)②値に改行を含む `this*` のステップの説明と失敗文が2行に割れる(ilocal F2 2/2)③MCP の `ft_batch` で単一行の欄へ type した直後に、上 39pt が見えている複数行の欄への type / clearInput / doubleTap を「中心がキーボードの下」と断る・対処文の ft_hide_keyboard ではこの画面のキーボードを閉じられない(duo F2 7/7)④「a b」の複数行の欄への type(replace) が「could not empty the field」で赤になり値が「 b」に壊れた(duo F3 1回の連鎖だけ・新しい状態からは 0/5)⑤ft_scroll_to が上端から一部はみ出た要素に2回払って何も動かなかったのに「scrolled to」と返す(duo F1 5/5)。ほかに、絵文字の扱いが部分一致(書記素の単位)と正規表現(UTF-16 の単位)で割れる(値 "👍🏽" に `textContains("👍")` は赤・`textMatches("👍")` は緑 = im4 の参考)
- 2026-11-25(③の再確認・手元の iPhone Duo(iOS 27.2)-01・新しい fleetest-mcp を stdin で起こして): `ft_batch` の `type '#field_single' 'abc'` → `type '#field_multiline' 'x'` の2行目が「the target's centre (191, 375) is under the soft keyboard and the keyboard could not be closed without side effects (tapping (378, 344) above the keyboard did not close it) — nothing was typed」で断られる(キーボード (0,374 466x304) = 中心が上端の 1pt 下)。`ft_batch` は DSL と同じ StepExecutor を通るので、③は MCP だけの形ではない(DSL の type も同じ判定)。**③は直した(2026-11-25)**: キーボードを副作用なく閉じられず、欄の上側が見えているときは、見えている部分を押して焦点が立ったのを確かめてから打つ・消す(焦点が立たなければ打たずに断る・押し直さない)。iPhone Duo の inapp-boost・xcuitest で type と clearInput が緑(注記「tapped its visible part above the keyboard and confirmed focus moved to it」)・通常の iPhone の Simulator の両モードは変わらず緑。(f72c623c0)
- 据え置きの理由: ①④原因は材料不足 ②⑤文言・表示。正規表現の照合は UTF-16 の単位(書記素の途中に一致の範囲が落ちても見つける)で、部分一致は書記素の単位のまま

### OI-208 正規表現の値の中の `&&` で切れる・キーボードの下と言い切る失敗文
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・費用に見合わない
- 運用: ②回避可 — 正規表現の値に `&&` / `>>` を書かない(`Sel.text(…, .matches)` なら書ける)③合否に響かない(文言)
- 優先度: 低 — ②③は誤った赤か文言

出典: `_work/explore-20261109h/findings-*.md`(47周目・11/9)。②セレクタの `textMatches=` の値の `&&` / `>>` で値が切れ「the same condition is written twice」で断る・切れたことを言わない(amax F2 4/4・ilocal F2 3/3・im4・phys)③キーボードより上に実在する要素の「見つからない」の失敗文が「キーボードの下で木から消えた・hideKeyboard せよ」と言い切る(phys F2 2/2。`keyboardResizedHint` は窓が縮んだかだけを条件にする)
- 据え置きの理由: ②③文言・誤った赤(沈黙しない)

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

### OI-204 MCP の back と ft_type(replace:) の断りの文言
- 状態: 再現済み
- 確認: コミット未記録(2026-11-09)
- 属性: 据え置き・費用に見合わない
- 運用: 合否に響かない(MCP だけの文言)
- 優先度: 低 — MCP だけの形

出典: `_work/explore-20261109c/findings-*.md`(43周目・11/9)。**据え置き**: ②MCP の Android の `ft_navigate back` はキーボードを閉じただけでも「back sent.」とだけ返す(alocal F1 4/4。`BackEffect` を呼ぶのは DSL だけ)③MCP の `ft_type(replace:)` の「消え残り」の 422 は、fmAndVision が無ければ確かめた事実の無い断りのまま(ilocal F1。`ft_clear_input` と同じ扱い = 既定で OCR を使わない決定)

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

### 据え置きの理由: アプリの作り
### OI-860 `ft_hide_keyboard` が iOS の複数画面で「キーボードの上をタップしても閉じない」で失敗し、次の手が書けない(SwiftUI の Form 風の一覧・長押しメニュー表示中・横向き・検索バー)
- 状態: 据え置き
- 確認: d4f8db9ef(2026-12-14〜15 のシナリオ作成の評価 17回目・r4_e2ex_ios_rest)
- 属性: 据え置き・アプリの作り
- 運用: 回避可 — `pressEnter()` / `ft_type(pressEnter: true)` で閉じる(失敗文が案内する。rn_ios・ip_swiftui はそれで通った)。Enter が効かない欄は閉じる手段が無い
- 優先度: 低 — 回避可・MCP の探索だけ
- 費用: 軽 — 見込み: 該当画面で押した点の周辺の木を採って、空きが無いのかを見る

出典: 17回目の評価 r3_e2ey_ios_sim(SwiftUI・キーボード下の `#key_0` を押す手順を断念)・r4_e2ex_ios_rest(SwiftUI の Form 風・毎回。reports-digest.md:722)・s_files_ios(長押しメニュー表示中・2回)・r3_e2ex_rn_ios(検索バー。:600)・ip_swiftui(横向き)
- 観測: `hideKeyboard failed: the keyboard is still shown: tapping (159, 529) above the keyboard did not close it; Enter was not sent`
- 原因の観測: 未観測 — 「欄が隙間なく並び空き領域が無く、押した点が別の欄・ラベルに当たる」はセッションの推測 / 12/15 に再現(E2EX-iOS の入力の種類・Simulator)— 押した点 (108,513) は `txt_focus_echo (16,497 90x20)` の右の空き(何も無い)で、「空きが無い・別の欄に当たる」は誤り。アプリ(SwiftUI の ScrollView)が空きのタップでキーボードを閉じない作りで、`ft_hide_keyboard` の前提が成り立たない
- 次の一手: スクロールビューの下向きのドラッグ(interactive dismiss)で閉じるかを同じ画面で1回試し、効くなら Enter の効かない欄の代わりの手段として案内するか決める
- 関係: OI-680(Flutter・横向きの形)
- 追記(2026-12-15・18回目のシナリオ作成の評価): iOS の hideKeyboard が経路で3通り — MCP の `ft_hide_keyboard` は「tapping … did not close it; Enter was not sent」で失敗・DSL の XCUITest は1行欄に「so sent Enter」で閉じ、複数行欄は「a newline was probably added」で失敗・inapp-boost は「closed the keyboard by resigning the focused Flutter / React Native text input (no Enter sent)」(r3_e2e_flutter_ios・r2_order_rn_ios ほか。56187b308 の resign は効いた)。数字パッドは inapp-boost で「has no Return key」の赤・XCUITest の作成では Enter で閉じて緑(r4_e2ex_ios_rest・r9_e2ey_ios)。作成者が known_caveats の「Flutter は Enter を送らない」を XCUITest の観測と食い違うと誤読(13 セッションが言及)。次の一手: known_caveats の行に「作成(MCP・XCUITest)と本番(inapp-boost)で違う」の一言を足すか、MCP の ft_hide_keyboard を本番と同じ順にそろえるか
- 測定(2026-12-16・E2EX-iOS の入力の種類・xcuitest モード・手元の Simulator): キーボードを出したまま一覧を下向き・上向きに払う(`swipe(.down)` / `swipe(.up)`)と、中身は約 120pt 動くがキーボードは閉じない(`keyboardIsNotShown` が「keyboard is still shown」で赤・録画のコマで確認)。SwiftUI の ScrollView に `scrollDismissesKeyboard` が無く、空きを押しても払っても閉じない作り = ツールの代わりの手段は無い
- 据え置きの理由: アプリがキーボードを閉じる手段(空きのタップ・払い)を持たない作り。人も Return か欄の外の決まった部品でしか閉じられない。Enter で閉じる回避は失敗文が案内している。追記の経路の割れ(MCP と本番で閉じ方の順が違う)は別の話で、作成者向けの一言を足すかは見直すときに決める
- 検証の所要(2026-12-16): 約 20 分(一時シナリオを xcuitest モードで2回・録画のコマを読む)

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
