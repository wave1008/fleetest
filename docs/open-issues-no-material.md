# 残件(据え置き・材料が無い)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 先頭の属性が「据え置き」で、理由が「材料が無い」の未解決の項目(原因や見分けの材料が手に入ったら見直す) | 同じ症状を見て直したくなったとき・材料(木・ログ・申告)が新しく採れたとき | ほかの理由の据え置き(→ [open-issues-deferred.md](open-issues-deferred.md))・属性の表と書式(→ [open-issues.md](open-issues.md)) |

[open-issues.md](open-issues.md) から分けた節。書式・属性の表・項目の足し方/消し方は open-issues.md の冒頭に従う(属性の表はあちらで、このファイルの項目も数える)。

## 目次

- 据え置き(材料が無い)

## 据え置き(材料が無い)

### 据え置きの理由: 材料が無い

### OI-865 `exist("イタリック", visibility: .hidden)` が、探索の `ft_snapshot` では ⚠️offscreen で木にあったのに run では「element not found (visibility: .hidden needs it in the tree)」になる
- 状態: 再現済み
- 確認: d4f8db9ef(2026-12-14〜15 のシナリオ作成の評価 17回目・s_notes_se3)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — `.any` か `notExist`(known_caveats の使い分け)。赤になる側で誤った緑ではない
- 優先度: 低 — 木の遅延読み込みに由来する可能性があり、材料が無い
- 費用: 重 — 見込み・不確か: ツールバーの読み込みの前後の木を採る必要がある

出典: 17回目の評価 s_notes_se3(iPhone SE3 実機・標準のメモのツールバー。reports-digest.md:903)
- 観測: `element not found: text=イタリック (visibility: .hidden needs it in the tree; timeout 5s)`。探索の手元の `ft_snapshot` では ⚠️offscreen の行として木にあった
- 原因の観測: 未観測 — 「ツールバーのボタンの個数が遅延読み込みで変わる」はセッションの推測 / 12/15 に Simulator では採れず(標準のメモが Simulator に無い)
- 次の一手: 実機(iPhone SE3)の標準のメモで run の直前直後の木を採る
- 関係: OI-834・OI-839(`.hidden` の別の形)
- 判断(2026-12-23・要測定の処理): 据え置き。観測は実機の標準のメモだけで、Simulator に標準のメモが無い

### OI-609 失敗文の注記が繰り返し出る(ドロワーを開いたままの探索で同じ括弧書きが 2 回・`exist` の `[search]` で「under the soft keyboard」が 10 回)・覆いで断ったのに逆向きの案内を出す
- 状態: 再現済み
- 確認: 2f1218131 + 作業ツリーの直し(2026-12-09)
- 属性: 据え置き・材料が無い
- 運用: 合否に響かない — 文言だけ(赤は正しい)
- 優先度: 低 — 文言
- 費用: 軽 — 見込み: 払いごとに注記を足している箇所を探す

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の aultra F4・iultra F5
- 観測: aultra F4(M1Ultra -01・E2EX-Android・「ドロワー」画面で `#btn_open_drawer` の後・縦): MCP の `tap '#txt_drawer_state' scroll: .up` / `tap '#txt_drawer_result' scroll: .up`(2/2)の失敗文の末尾に「(the swipe started on #nav_view_drawer, which reports it can dismiss — …)」が 2 回続けて出る。DSL(-03・08:06 の run)では実行ログの行の説明に 1 回・失敗文の末尾に 1 回 = 同じ行に 2 回(1/1)。失敗の本体(「element stayed covered … under #drawer_item_inbox … nothing was touched」)は正しくドロワーは開いたまま。同じ文の中で「the opposite direction was not searched — … search with scroll: .down」と案内するが、対象は覆いの下に居て向きの問題ではない(従っても届かない)。iultra F5(M1Ultra -01・-02・E2EX-RN・入力の種類・`exist("#field_bottom", scroll: .down)` の 2/2・`type`・`tap` の同じ手順では出ない): 失敗文の末尾が `round 3: (16,632 370x56) (moved 0 of 422) under the soft keyboard under the soft keyboard …`(report.md の 1 行で計 10 回)
- 原因の観測: 一部確定(2026-12-15 に読んだ)— 残っている iOS のモーダルシートの形は、モーダルの中の一覧を探す回のために送りの案内を意図して足している(StepExecutor+Actions.swift の modalScopeHint の直後・StepExecutor+ScrollOffHint.swift:9-26 は一覧がモーダルの中か裏かを見ない)= 反例はシートの中の一覧の対象。CMP の DatePickerDialog・Flutter の declared-top・RN の back-crossed-tappables の形は未読 / 12/15 に Android の drawer の形は再現せず 1/1(E2EX-Android・Emulator。括弧書きは1回だけ・反対向きの案内も無い)。iOS の RN の形は未測
- 直し方: 原因を測る — 注記を足している箇所(`stateActions` の注記・`exist` の経路の `under the soft keyboard`)を読み、注記は 1 回だけにする。覆いで断ったときは逆向きの案内を出さない
- 追記(2026-12-08・探索 r1 aultra F1・r1 alocal F5・r1 amax・r2 imax F2・r2 ilocal F2): 同型 — 前面のダイアログ・キーボードの裏の対象に、従えない向き・容器の案内を出す形
  - r1 aultra F1(M1Ultra -01・-02・E2EX-Android の日付ピッカー・時刻ピッカー・全画面ダイアログ・縦の BottomSheetDialog、E2EX-CMP の日付ピッカー、E2EX-Flutter のシート・各 1/1 = 計 3 形 3/3 + 追加): 開いたままの `tap(…, scroll: .down)` / `exist(…)` が、払いをダイアログ・シートの中へ撃った末に `element not found after 2 scroll(s) (nothing moved at all …)` / `Raising maxSwipes will not help; the opposite direction was not searched — … search with scroll: .up.`(シートの形は `Raise maxSwipes (now 2)` / `… withScrollDown(scrollFrame: "#recycler_sheet_rows")`)。⚠️ の行に `Another window is in front of the app: … (the app's own dialog window)` は出るが失敗文に前面の窓の事実が無い(Flutter は窓の行も無い)。trace は `[swipe] swipe-up bridge-default main` × 2・`contentEverMoved=false`・gate の行なし。AlertDialog・PopupMenu・長押しメニューは `floating-window-start gate=refused` で「no scroll was sent」。原因は推測(始点がダイアログの中身の上にあるので関所 `ScrollStartCover.startsOutsideFloatingWindow` / `ownDialogSearchGate` が通した筋書き)。同じ根で時刻ピッカーの値を変える形は 12/08 に直した(再生ケース oi613)(関所 `ownDialogSearchGate` が窓の中でも一覧の上でない始点を断る = 浮いた窓の時刻・日付ピッカーはこの形も「no scroll was sent」で断るようになった)
  - r1 alocal F5(手元 -01・E2E-RN のダイアログ画面・縦横 2/2): `tap("#btn_show_dialog")` → `tap("#btn_maybe_dialog", scroll: .down)` ❌ `… (nothing moved at all …)` / `Raising maxSwipes will not help; the opposite direction was not searched — … search with scroll: .up.`。ダイアログは ⚠️ 行 `Another window is in front of the app: … [frame 0,0 1280x2856] (the app's own dialog window)` だけ。対照の E2EX-Android の PopupWindow は `If the target is behind it, close the dialog first`。原因は材料不足(窓の申告が全画面のとき関所が断らずに払いに進んだところまで観測)
  - r1 amax(対象外の記録): RN / Flutter のダイアログを開いたまま `tap(scroll:)` が「nothing moved … search with scroll: .up/.down」と逆向きを案内
  - r2 imax F2(M1Max -02・E2EX-CMP の入力の種類・横向き・4/4): `type("#field_number", "12")` の後の `type("#field_password", "pw", scroll: .down)` ❌ 1行目 `element not found after 3 scroll(s) (the scroll area reached its end …): id=field_password [search: … round 1: (78,320 718x62) … under the soft keyboard; round 2: … under the soft keyboard …]` / `Raising maxSwipes will not help.` / `If the element is on that side, search with scroll: .up` / `… add waitSeconds: …` = 探索は対象を見つけて「キーボードの下」と記録しているのに見出しは not found・対処は向きと読み込み。検索バーの `tap("#suggestion_apricot", scroll: .down)`(1/1)も見出しは not found・対処に .up が混ざる。原因は材料不足(組み立ての箇所は未読)
  - r2 ilocal F2(手元 -03・E2EX-iOS のボトムシート・横向き・1/1): シートを開いたまま `tap("#btn_open_sheet", scroll: .up)` ❌ `… a modal view or popup layer at (0,0 874x402) is open …` / `If the target is behind it, close the modal …` / `A scroll area matching this direction is declared on screen (scrollFrame: "#list_sheet") — consider wrapping the step in withScrollUp(scrollFrame: "#list_sheet") …` = モーダルの裏と言った同じ失敗文でモーダルの中の容器を勧める(メニューの形は出さない)。原因は推測(モーダルの案内と申告された容器の案内が独立に足される筋書き)
  - 直し方への追記: 前面の窓・覆い・キーボードの裏と判っているときは、逆向き(`scroll: .up`)・`maxSwipes`・`waitSeconds:`・覆いの中の `scrollFrame:` の案内を出さない。見出しは「見つからない」でなく「裏にある・キーボードの下にある」にする
- 追記(2026-12-08・探索 r3 ilocal F5): 読み込み中(骨組みの行・押せない 8 行)の一覧の形(手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2EY-CMP の「読み込みの状態」・4/4): `tap("#btn_reload")` → `tap("#row_l_25", scroll: .down)` ❌「… [search: …; swipe inside the only scroll area (0,268 402x572): nothing moved] / Raising maxSwipes will not help; the opposite direction was not searched … / A scroll area matching this direction is declared on screen (scrollFrame: "#list_loading") — consider wrapping the step in withScrollDown(scrollFrame: "#list_loading") { } to search inside it instead of the whole screen. / If the screen was still loading …, add waitSeconds: …」。失敗時の要素一覧の `[8] other id=list_loading scroll (0,268 402x572)` は払った唯一の容器と同じ枠 = 既にその中を払っている(従っても変わらない)。効く対処(waitSeconds:)は最後の行。案内を出す側の条件はコード未読。直すなら、払った枠と名指す容器が同じなら scrollFrame の案内を出さず、木の行が全部押せない(骨組み)回は waitSeconds の案内を先に出す。同じ画面で tap だけが待たない形は 12/08 に直した(DR-291)
- 直し(2026-12-08・1917ff593): ①同じ注記の繰り返し(失敗文の括弧書きと driverFallback の二重 = `droppingNote`・探索の足跡の同じ周への重ね書き = `appendingTraceNote`)②対象が木に居て覆い・キーボードの下のまま終わった回の逆向き・maxSwipes・scrollFrame・複数容器・キーボードの scrollFrame の案内(`coveredStopDropsDirectionAdvice`)③キーボードの下で見つけたのに見出しが not found(`scrollSearchUnderKeyboard` →「element stayed covered」+ hideKeyboard())④払った唯一の容器と同じ枠の scrollFrame の案内(`excludingSwept`)は直した。**残り**: 前面のダイアログ・窓の裏で対象が木に居ない形(r1 aultra F1・alocal F5)は窓の申告が失敗文に載らない経路(`ownDialogSearchGate` が全画面の窓を断らない理由)が未読 = 材料不足。モーダルの裏と言いながらモーダルの中の容器を勧める形(r2 ilocal F2)は、対象がモーダルの中の一覧に居る反例と見分ける材料が無いので据え置き。骨組みの行の回に waitSeconds を先に出す案は一般化の材料が無い
- 直し(2026-12-09): RN の形(r1 alocal F5)の原因はコード — `ScrollStartCover.floatingWindow` は上下いっぱいの窓を浮いた窓と数えない(分割画面・3ボタンナビの窓と分けるため)ので、画面いっぱいの RN の Modal は関所の外で、払いは窓の中へ撃たれる。探索が1度も動かず、アプリ自身のダイアログの窓の申告(`ownDialogHint`)があるときは、失敗文の1行目に窓を名指し、「裏にあるなら先に閉じる」を最初の対処の行にした(他の案内は対象が窓の中の一覧に居る場合に要るので残す)。窓の申告がある浮いた窓の形(r1 aultra F1 の View・CMP)も同じ文になる。**残り**: 窓の行が無い Flutter のダイアログ(OI-200 と同じ材料なし)と、iOS のモーダルの中の容器を勧める形(r2 ilocal F2。反例と見分ける材料なし)。デバイス: Pixel 4a・E2E-RN のダイアログ画面・縦で、`tap("#btn_show_dialog")` → `tap("#btn_maybe_dialog", scroll: .down, maxSwipes: 2)` の失敗文の1行目に窓(frame 0,0 1080x2340)が載り、2行目が「close the dialog first」になった(1/1・2026-12-09)
- 追記(2026-12-09・探索 r1 alocal F1・amax F3): 同型 — 覆いを名指さない・自己矛盾の対処文
  - r1 alocal F1(手元 emulator-5554 / -5556・E2EX-RN の「メニュー」画面・横向き・`#btn_open_menu` で開いたまま(木に全面の `button "Close menu" (0,0 2856x1280)`)・6/6 = DSL 1・MCP 5): `tap("#field_fruit", scroll: .down, maxSwipes: 3)` → `element not found: id=field_fruit — a full-screen touchable button "Close menu" … was in front when the search began, and after 1 scroll(s) it was gone, so the search stopped … (the target was in the tree but under button "Close menu", which scrolling in this direction did not clear — nothing was touched) [search: round 0: (48,609 2760x168) under button "Close menu"] (the swipe started on button "Close menu" …)` + `If the target is behind it, close it first; …` + `Close or collapse the cover, or scroll so that the target comes out from under it`。「払いの後に覆いが消えた」と「この向きに払っても覆いは晴れなかった」を同じ文で言い、対処に「払って対象を覆いの下から出せ」(全面の覆い・既に消えた)を足す。終わった木は `#txt_menu_result = menu=dismissed`(払いがメニューを閉じた)・対象 `#field_fruit` は見えている。期待は、止めた理由(覆いが払いで消えた)を 1 つだけ言う。round 0 で対象が木にあり全面の覆いの下なら払わずに断る方が筋(払いがメニューを閉じる副作用を残した)。原因は推測(覆いの見張り(DR-277 の止め)の文と、覆いの下の対象の文(stayed covered 系)が両方付いた筋書き。どの段が文を足したかは未読)。a31ef12d8 の止めの文との合流
  - r1 amax F3(M1Max Pixel 10 Pro -01・E2EX-Flutter の Android・各 1/1・run 20261208-191236Z-2cf91362): ①縦・シートを開いたまま `exist("#btn_open_sheet", scroll: .up, maxSwipes: 3)` ❌ `element not found after 0 scroll(s) (no swipe was sent: the scroll area reports it is at its top — a header that collapses …; the opposite direction was not searched)` + `If the element is on that side, search with scroll: .down` / `If it is in a header that collapsed …, reopen the header with scrollUp()`。シートに触れない(trace は `declared-top` で止まり `modal-watch` の段が無い = 上端の申告の止めが覆いの控えより先に効いた。観測済み)。同じ手順の View / CMP は「a full-screen touchable … was in front」とシートを名指す。③横・長押しメニューを開いたまま `tap("#ctx_row_3", scroll: .down)` → 括弧書きでは「the swipe started on clickable "Dismiss menu", which reports it can dismiss」と言いながら、案内は「search with scroll: .up」。④縦・シートを開いたまま `notExist("#btn_open_sheet", scroll: .up)` は ✅(注記は「absence was taken from the scroll declaration alone … scrollUp() first」= シートの裏であることに触れない。OI-200 の再発の形)。②(数に入れない = 材料の無い覆い)横・ドロワーを開いたまま `tap("#btn_open_drawer", scroll: .up)` → `nothing moved at all … search with scroll: .down`(MCP の木はドロワーの項目と見出しだけで暗幕も裏の要素も無い・DSL 1/1・MCP 1/1)。期待: 覆いが前面と分かっている(③は自分で名指している)なら逆向き・縮んだヘッダを案内しない。①④は「申告だけで上端」より先に覆いを言う
  - 直し方への追記: RN のメニュー(alocal F1)は、対象が木に居て全面の覆いの下のとき払う前に断る(払いが覆いを閉じる副作用を作らない)。Flutter の上端の申告の止め(amax F3 ①④)は、覆いの控え(`modal-watch`)を先にして覆いを言う
- 再発(2026-12-09): r1 amax — E2EX-CMP の Android・横向きで日付ダイアログ(DatePickerDialog・窓 156,156 2700x1052)を開いたまま `tap("#btn_open_date", scroll: .up)` → 失敗文が「close the dialog first — swipes do not reach what is behind it」と言いながら「the opposite direction was not searched — … search with scroll: .down」も案内する(DSL 1/1・-02)。同じ r1 amax の文言の小さな形(数に入れない): E2EX-RN の Android・横でメニューを開いたまま `tap("#field_fruit", scroll: .down)` の失敗文が、見出し「element not found」と括弧書き「the target was in the tree but under button "Close menu"」で食い違い、案内が「close it first …」「Close or collapse the cover …」の 2 行で重なる(DSL 1/1)
- 再発(2026-12-09): r1 alocal — ドロワーを開いたまま `tap("#txt_drawer_result", scroll: .down)`(E2EX-CMP・E2EX-Flutter の Android・縦・MCP 各 1/1)が 2 本払って「nothing moved … Raising maxSwipes will not help; … search with scroll: .up」+「longer waitSeconds:」で赤、ドロワーを名指さない。E2EX-Flutter の縦のシート(Scrim が上半分だけ)で `tap("#btn_open_sheet", scroll: .up)` も「no swipe was sent: the scroll area reports it is at its top … search with scroll: .down / reopen the header with scrollUp()」でシートを言わない(MCP 1/1)
- 再発(2026-12-09): r1 alocal — 12/08 r1 aultra F1 の「浮いた窓の時刻・日付ピッカーは no scroll was sent で断るようになった」の取りこぼし: 日付ピッカーを開いたまま `tap("#btn_open_date", scroll: .up, maxSwipes: 3)` が、E2EX-Android(View)の**横向き**・E2EX-CMP の縦横・E2EX-Flutter の横で、ダイアログの中へ 2〜3 本払って「nothing moved … / the swipe started on clickable "Dismiss" …」で赤(MCP 各 1/1・emulator-5556)。View の縦と RN の縦横は「the app's own dialog window is in front … no scroll was sent」で払わずに断る = View は向きで割れる。払いの前後のスクリーンショットで選択日・月は変わらず(View・Flutter の横で確認)= 値を変える害は観測していない
- 検証の所要(2026-12-09): 約 40 分(関所のコードの読み・直し・単体テスト・user-docs)
- 一部を直した(2026-12-09・5e430bba7 の後): 探索の途中でモーダルが消えて断った回(`modalStopped`)に、「この向きでは覆いが晴れなかった」の括弧書きと対処を足さない(RN のメニューの形)。残り: CMP の DatePickerDialog の形・Flutter のシートで端の申告の止めが先に効く形・iOS のモーダルの裏でモーダル内の `scrollFrame:` を勧める形・Flutter のダイアログで窓の行が無い形は、反例と見分ける材料が無く据え置き
- 検証の所要(2026-12-11): 日付ダイアログの自己矛盾の形を読んだ・約 30 分。逆向きの案内は対象が窓の中の一覧に居る回に要るので残した。見分ける条件の候補は「木に同じ軸の送れる容器が窓の中に1つも無い」だが、`sameAxisAreas` の既定 0 が「記録して 0」と「記録していない」を区別できず、CMP の DatePickerDialog の木に容器の申告があるかも未観測 = 材料不足。測るなら E2EX-CMP(Android・横)で日付ダイアログを開いたまま `ft_snapshot` を撮り、窓の中に `scroll` の印の要素があるかを見る
- 追記(2026-12-11・探索 r2 aultra F6): ダイアログ + キーボードで案内が並ぶ — M1Ultra Pixel 10 Pro -01・E2EX-Android(View)・E2EX-CMP の `#nav_dialogs` → `#btn_prompt` → `#field_prompt` に type(キーボード + 窓・各 1/1)の `ft_tap #nope` の断りが「refusing: the app's own dialog window is in front … close the dialog first … The soft keyboard is up — on Android, what sits below it leaves the tree: close it with ft_hide_keyboard and look again.」と、窓を閉じよと「キーボードを閉じて見直せ」を並べる(ダイアログが前面なのでキーボードを閉じても裏は戻らない)。`ft_batch` の同じ形は「(the soft keyboard was up: closed the keyboard (back key); … closing it is not the fix) — the app's own dialog window is in front」と順序と結論が違う(戻るキーを送ってキーボードを閉じているが、ダイアログは閉じなかった)。原因の観測: 材料不足(2文が別の経路で足されているとだけ見えている)。直しとの関係: c43d51736 の名指しと既存のキーボードの案内の合流の取りこぼし。期待は、窓の名指しがあるときはキーボードの「閉じて見直せ」を添えない(または窓の後ろ)
- 追記(2026-12-11・探索 r2 alocal F2): RN の Modal(全画面の窓)の前の `ft_scroll_to maxSwipes:1` の失敗がダイアログを名指さない — 手元 emulator-5554・E2E-RN の `#nav_dialog` → `#btn_show_dialog`(窓の枠 0,0 1280x2856・MCP 5/5)で `ft_scroll_to selector:"#zz_missing" maxSwipes:1` が「did not reach the element (element not found after 1 scroll(s): id=zz_missing [search: round 0: not in the tree; round 1: not in the tree (moved 0 of 2856)]). On screen where the search stopped: #txt_dialog_title …」(名指し無し・スワイプを 1 回送っている)。同じ状態で maxSwipes を省く(2 回スワイプ)と「the app's own dialog window is in front of the screen (… [frame 0,0 1280x2856] …) If the target is behind it, close the dialog first」が付く。同条件の View(AlertDialog)は maxSwipes:1 でも名指し + 「no scroll was sent」。`ft_tap` と `ft_batch` の tap / scrollTo は RN でも名指す。原因の観測: 材料不足(1 回の探索で名指しが落ちる分岐は読んでいない。窓が全画面だと View と違い 1 回スワイプを送ることは出力から観測)。直しとの関係: 62651bf9c の `ft_scroll_to` の名指しの別の形(取りこぼし)。期待は maxSwipes の値によらず窓を名指す
- 追記(2026-12-11・探索 r3 amax F5・F2・F4): Android の RN の AlertDialog(横向き)の `ft_scroll_to` は窓を名指して「close the dialog first」と言った直後に「search with direction: .up」「add waitSeconds:」を続ける(1/1)。窓を名指した回に向き・待ちを残すのは「窓の中の一覧に対象が居る場合」のための意図した形(OI-609 の判断)だが、窓に送れる一覧が無い回まで残している。Flutter の日付ピッカー(縦横)・ナビゲーションドロワーの `tap(scroll:)` / `ft_scroll_to` はダイアログを名指さず「scroll: .up」「waitSeconds:」だけを言う(同じ状態の `select(scroll:)`・`ft_batch` の tap は名指す。経路の割れは未読)。ドロワーを開いたままの `notExist("#btn_open_drawer")` は注記なしの緑(OI-200 の形)
- 追記(2026-12-11・探索 r4): 名指しが欠ける形が Flutter で続く — ①imax F3(iOS・inapp-boost・3/3): ダイアログを開いたままの裏への `exist` / `tap` の scroll: が2本払って「search with scroll: .up」と案内し、ダイアログを名指さない(RN・CMP は払わずに窓を名指す)。ドロワーも MCP 2/2 ②amax F6(Android・入力つきダイアログ `#btn_prompt`・キーボード表示中・MCP 3/3・DSL 2/2): 前面の全画面の「Dismiss」を名指さず「direction .up」「waitSeconds」「scrollFrame:」を並べる ③amax F7(Android・アクションシート = id なしの3ボタンだけで全画面の Dismiss は木に無い・MCP 2/2・DSL 2/2): シートを名指さない。原因の観測: 材料不足(Flutter の木は前面の申告を持たず、全画面の Dismiss が無い形は覆いの手がかりが木に無い)

- 直し(2026-12-12): r2 alocal F2 の形(`maxSwipes: 1` でダイアログを名指さない)の原因はコード — 止まりの判定(`unmovedRoundsToStopSearch` = 2)より先に上限が尽きた回は失敗文の組み立て(`scrollNotFoundMessage`)の「止まった」の分岐を通らず、窓の申告を1度も引かなかった。何も動かずに上限が尽きた回も窓を名指して「close the dialog first」を出すようにした(`FullScreenOwnDialogSearchMessageTests`)。デバイス: 手元の Emulator・E2E-RN のダイアログ画面・縦で `tap("#zz_missing", scroll: .down, maxSwipes: 1)` の失敗文の1行目に窓が載り、2行目が「close the dialog first」になった(1/1)。**据え置き**: r2 aultra F6(窓の名指しの後にキーボードの「閉じて見直せ」が続く)は、ダイアログの中のボタンがキーボードの下に居る形(入力つきダイアログ)ではキーボードの案内が正しく、窓の文は「裏なら」と条件つきで先に出ている = 見分ける材料なし。検証の所要(2026-12-12): 約 40 分(コードの読み・直し・単体テスト・Emulator 1 回)
- 追記(2026-12-13・探索 r2 im4 F1): SwiftUI のモーダルのシートで `scroll:` なしの tap の形 — M4Max iPhone 18 Pro(iOS 27.2)-01・E2EX-iOS のボトムシートを開いたまま裏の `tap("#btn_open_sheet")`(縦 2/2・横 3/3)の失敗文が、シートを名指して「close the modal … first」と言った後に「If it is off the screen or was hidden by scrolling …, add scroll: to this step」を並べる(シートの中の `#row_sheet_*` の一覧がはみ出す)。横のメニュー・RN のダイアログ・CMP の横のシートは出さない。原因は推測(`StepExecutor+ScrollOffHint.swift` の `scrollOffHint`(`StepExecutor+Actions.swift:841・859` で足す)が木にはみ出す一覧があるかだけで決め、覆いの文を出した回を除いていない筋書き)。r2 ilocal F2 の形と同じく、対象がシートの中の一覧に居る反例と見分ける材料が要る
- 追記(2026-12-13・探索 r3 im4 F4): 直前の `back()` が戻っていないと自分で注記した(`back-no-gesture`「nothing was touched and the screen stays as it was」/ `back-crossed-tappables`)直後の、元の画面の要素への `exist("#nav_scroll")` の赤が、前のステップに触れず「If it is in the list outside the part on screen …, search for it with exist(…, scroll: .down) … or bring it on screen with scrollTo() first」と従っても届かない案内を出す(M4Max iPhone 18 Pro(iOS 27.2)-01・inapp-boost・E2E-CMP 2・E2E-RN 2 = 4/4・run-20261213-040800-f0806307 ほか)。原因は推測(案内は木にはみ出す一覧があるかで決まり、`CommandsAppControl.swift` で控える `executor.backFiredAtStepCount` を材料にしていないように読める・未確認)
- 直し(2026-12-13): r3 im4 F4 の形の原因はコード — 失敗文の案内(`existenceScrollOffHint` 等)は木だけで決まり、直前の back() の注記を見ない(`backFiredAtStepCount` は次の back() の整定の印だけ)。直前の back() が戻っていない形の注記なら、続く失敗の ⚠️ 行で名指すようにした(`precedingStepBackStayNote`。キーボードを閉じただけの back() の ⚠️ と同じ形)。`back-no-gesture`(撃っていない)は言い切り、`back-ineffective`(直後に1回読んだ木が同じ)は推量で言う。案内そのものは消さない(対象が今の画面の一覧の外に居る回に要る)。**直ったのは観測 4/4 のうち E2E-CMP の 2 本(`back-no-gesture`)だけ** —— E2E-RN の 2 本は `back-crossed-tappables`(押した要素で画面が替わった回もありうる言い切らない注記)なので名指さず、失敗時の要素一覧が元の画面のまま「scroll: .down で探せ」が出る形が残る(見分ける材料なし・据え置き)。検証の所要(2026-12-13): 約 70 分(コードの読み・直し・単体テスト・変異・レビュー2回)
- 次の一手: CMP の Android の横向きの DatePickerDialog で `ft_snapshot` を採り、窓の中に `scroll` の要素があるかを見る。あれば窓の中の同じ軸の一覧の有無で送りの案内を出し分ける(`sameAxisAreas` の「0 と記録」と「記録なし」を分ける)
- 判断(2026-12-23・要測定の処理): CMP の日付ダイアログの形(送れる容器が無いのに向きの案内が出る)は直した。残り = Flutter の窓の行が無い形と、iOS のモーダルの中の容器を勧める形は材料が無く据え置き
- 追記(2026-12-28・探索 r1 amax F4・版 10735efe7・1回だけ): M1Max の Pixel 10 Pro(Android 17)・E2EZ-Android。`scrollTo("#book_12", scrollFrame: "#box_inner")` が 8 本で止まった回の失敗文に、`maxSwipes` を上げる案内が無く、最後の読みを「moved 0」と言う
- 筋書き(コードの読み・この回の記録とは突き合わせていない): 「Raise maxSwipes」の案内は、最後のスワイプで中身が動いた回(`exhaustedWhileMoving`)だけに出る。途中まで動き、最後の1本だけ動かずに上限が尽きた回は、どの案内も付かない。2026-12-28 の直しは、一度も送られなかった一覧がある回の案内だけを足した

### OI-788 Android の CMP の ExposedDropdownMenu(入力欄のポップアップ)を開いたまま `scroll:` で探すと、関所が通して探索の払いがポップアップを閉じる(同じ画面の DropdownMenu は断る)
- 状態: 再現済み
- 確認: e33fb4cfc(2026-12-11)
- 属性: 据え置き・材料が無い
- 運用: 赤になる側 — ただし払いがポップアップを閉じる副作用がある(失敗文は「after 1 scroll(s) it was gone」で閉じたことを言う)。回避: 先にポップアップを閉じる
- 優先度: 低 — 赤・副作用は失敗文が言う
- 費用: 重 — 見込み・不確か: 窓の行の旗で見分けたいが下記の反例があり、一般の性質で分けられるかが未確認

出典: 探索的テスト(2026-12-11・版 e33fb4cfc・`_work/explore-20261211/`)の r3 aultra F3
- 観測: M1Ultra Pixel 10 Pro -01・E2EX-CMP の `#nav_menu` → `#field_fruit`(果物の入力欄のポップアップ)で `ft_scroll_to #nope maxSwipes:1`(MCP 10/10・ft_batch 1/1・DSL 1/1)が 1 本払って「a window smaller than the screen … was in front when the search began, and after 1 scroll(s) it was gone」。撃った後の木で選択肢 `opt_fruit_*` が消える。同じ画面の DropdownMenu(`#btn_open_menu`)は「the app's own dialog window」と名指して断る
- 原因の観測: 観測済み — dumpsys の窓の旗が、果物のポップアップは `fl=NOT_TOUCH_MODAL ALT_FOCUSABLE_IM WATCH_OUTSIDE_TOUCH`、DropdownMenu は `fl=WATCH_OUTSIDE_TOUCH HARDWARE_ACCELERATED`。`OwnDialogWindows.linesLandedOn` が点の無い問いで NOT_TOUCH_MODAL の窓を落とすので `OwnDialogWindows.namedWithoutPoint` が空になり、関所 `ownDialogSearchGate` は `.clear` / 12/15 — 候補「`NOT_TOUCH_MODAL` かつ `WATCH_OUTSIDE_TOUCH` かつ `NOT_FOCUSABLE` でない窓」はポップアップとカーソルのつまみを分けられるが、他のポップアップ(候補・Spinner・Flutter・RN)の窓の旗がどこにも無い
- 直し方: WATCH_OUTSIDE_TOUCH の窓を点の無い問いで数える案は**反例があり採らなかった**(2026-12-11): E2E-CMP のパスワード欄のカーソルのつまみの実物(`ForegroundWindowsTests.testCursorHandleWindowFromARealDumpIsNotTouchModal` の 2026-11-29 の dump)が `fl=NOT_FOCUSABLE LAYOUT_NO_LIMITS WATCH_OUTSIDE_TOUCH` を持つ(View の E2E-Android のつまみ・選択のつまみは `NOT_FOCUSABLE` だけ = 同日に Emulator で確認)。旗で分けるなら、つまみの NOT_FOCUSABLE とポップアップの「焦点を取る」の違いが一般の性質と言えるかを、他のポップアップ(AutoCompleteTextView の候補・Spinner)の旗で先に確かめる
- 検証の所要: 約 20 分(dumpsys の窓の旗の読み比べと既存の dump の突き合わせ)
- 追記(2026-12-11・探索 r4 aultra F3・MCP 3/3・DSL 1/1): View 版 — E2EX-Android の Material の入力欄のドロップダウン(`#field_fruit`・行3つ・scrollable の申告なし)を開いたまま探すと、断らずに払って閉じ、失敗文は閉じたことを「moved ? … the labels in the scroll area changed」と言う(同じ画面の PopupMenu は断る)。原因は材料不足
- 次の一手: 各 SUT のポップアップ・つまみ・ダイアログを開いた状態で `dumpsys window windows` の `fl=` を採り、候補の条件を当てる(約 20 分)
- 判断(2026-12-23・要測定の処理): 据え置き。View のオートコンプリートと窓の旗が同一で、断ると今は通る探索が赤になる(反例 1/1)

### OI-821 開いた直後・再読み込みの直後の骨組みが 1 秒より長く居座る一覧で、`scrollToBottom()` が払っても動かないのを端と確定して ✅ になり、本物の行が足されても末尾へ行かない(E2EY A3 の罠。注記「did not move during 2 swipe(s)」)
- 状態: 再現済み
- 確認: 2026-12-13 の作業ツリー(DR-321 の直しの後)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — 送る前に読み込みの完了(本物の行)を `waitForDisplay` 等で待つ。末尾の行を確かめるシナリオは赤になる(✅ は送りのステップだけ)
- 優先度: 低 — 注記は出る・後続の検証で赤
- 費用: 重 — 見込み: 骨組みを見分ける判定が要る(DR-3。実アプリの全数で反例を確かめる)

出典: 探索的テスト(2026-12-13)の E2EY A3 の所見の残り。DR-321 で、ステップの開始から 1 秒の猶予の間に本物の行が出る形は直った
- 観測(2026-12-13・M1Ultra Pixel 10 Pro・E2EY の A3): 開いた直後・reload の直後に送る形は Flutter・View・RN(reload のみ)で「did not move during 2 swipe(s)」の ⚠️ のまま ✅、末尾の検証が赤(骨組みは約 2.0 秒)。RN の開いた直後だけ 1/1 で末尾まで行った。reload の後に `wait(0.3〜1.6)` を挟む形・再試行の直後の形は各 3/3 で末尾まで行った。普通の一覧の `scrollToBottom()` は 3/3 緑(誤った赤なし)
- 原因の観測: 観測済み(コード)— 猶予は `edgeClaimGraceAfterMove`(1.0 秒)で、骨組みがそれより長く居座ると、変わらない署名を端と確定する(DR-321 の既知の制約) / 12/15 に全数で見た — SUT の骨組みは「同じ scroll の同じ id 接頭辞の行が全部 disabled」で分けられる(失敗時の木で骨組み 14 本・反例 0 本)が、これは SUT の作りで、実アプリの骨組みが disabled を申告するかの木は実アプリ 84 枚に無い(disabled は最大 2 個/枚)。「同じ寸法の行の繰り返し」は実アプリ 54 枚の 40 枚に出るので使えない
- 次の一手: 実アプリの読み込み中(骨組みの表示中)の木を採り、disabled の申告の有無を見る。無ければ据え置き(材料が無い)へ
- 関係: DR-321
- 判断(2026-12-23・要測定の処理): 据え置き。実アプリの木 84 枚に骨組みの行の disabled の申告が無く、「同じ寸法の行の繰り返し」は 54 枚中 40 枚に出るので見分けに使えない。実アプリの読み込み中の木が採れたら見直す

### OI-881 条件を変えて結果をその場で読み直す画面で、条件の表示(チップ)が先に変わり一覧が後から変わると、`waitFor` も `waitForChange` も古い一覧で待ちを終える
- 状態: 再現済み
- 確認: 560c0daab(2026-12-19)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 合否に響かない — MCP で待ちが早く終わり、古い一覧を読む。初見のエージェントは気付いて読み直した(1回の読み直しと待ちの損)。古い一覧を結果として報告する恐れはある
- 優先度: 低 — MCP だけ。DSL では後続の検証が新しい一覧を待てば赤にも緑にも誤らない
- 費用: 重 — 見込み: ブリッジに進捗表示の役割の申告を足す(版を上げる)うえ、常に出ている進捗表示(反例)と見分けられるかを既存の SUT で確かめる必要がある

出典: 2026-12-19 の初見のエージェントによる MCP 計測(経路検索で出発時刻を変える課題)
- 観測: 手元の Emulator(Android)・Google マップの経路一覧・出発時刻のピッカーで時刻を変えて「設定」を押す。2回再現。条件のチップ(「19:45 に出発」)は約1.2秒で変わり、一覧は 1.6〜3秒まで古いまま。その間に0.6秒あけた2回の読みは同一(木は落ち着いて見える)
- 待ちの結果: `waitFor "19:45*"` はチップに即座に当たって終わる(初見のエージェント4回のうち3回が当たり、それぞれ読み直し1回と待ちを足した)。`waitForChange: true` も古い一覧のまま終わる(12/19 に同じ Emulator で観測: 「設定」の tap から1.2秒で返り、チップは「20:45 に出発」・一覧は 20:38 発のまま。数秒後の読みでは 20:46 発・20:52 発に入れ替わった。注記を直した後の版でも 20:50 に変えて同じ形 = 3回目)。そのとき出た注記(当時の文「the change had already completed by the first read and the tree has stopped changing — another ft_snapshot returns the same tree」)は事実と違った(`MCPServer+Snapshot.swift` の `changedOnFirstRead` の分岐。根拠は直後の読み直しが同じだったことだけ。続く文で静止した読み込み中の疑いと waitFor は案内している)。サーバの説明の「その場で読み直す画面は waitForChange」はこの形を覆わない
- 原因の観測: 古い間だけ木に `other id=result_list_loading`(108x108)があり、新しい一覧の後に消える。ただし id の語で待つ条件は DR-3 で採らない。型はブリッジが未知のクラスを `other` に写すため分からない(スナップショットに className の欄が無く、ブリッジの動作中は `uiautomator dump` も使えない)
- 反例: E2EX のステッパー画面(Android の View/XML)は常に LinearProgressIndicator と CircularProgressIndicator を出している。「進捗表示がある = 読み込み中」は誤って待つ
- 次の一手: ①ブリッジに進捗表示の役割(と確定/不確定)の申告を足す(版を上げる)②E2EX のステッパーの確定の進捗表示と、読み込み中の不確定の表示を見分けられるかを確かめる ③見分けられたら、待ちが不確定の進捗表示が出たまま終わったときに注記を足す(待ちの条件は変えない。新しい検知は警告から)。上の注記の言い切りは観測した事実(「直後の読み直しが同じだった」)までに弱めた(素の読み直しより waitFor を勧める点は残した)
- 説明の手当て: サーバの説明に「条件を変えたら、設定した値ではなく結果の側を待つ」を足した(12/19。初見のエージェント旧版3・新版3で、最初の待ちは 6/6 が古い一覧のまま・読み直しの待ちが結果を狙ったのは新版 3/3・旧版 0/3 = Bench/measurements.md)。最初のつまずきは説明では防げない
- 検証の所要(2026-12-19): Emulator で経路の URL を開き、時刻を変えて waitForChange で押し、読み直す・約10分
- 材料の測定(2026-12-27・仮想デバイス・E2EX の「ステッパーと進捗」・ブリッジは未変更で、一時の計測部品で素の a11y を読んだ): 不確定の進捗表示は Android の View(`ProgressBar`+RangeInfo の type=3)・CMP(`ProgressBar` で RangeInfo 無し)・RN(役割の説明が Progress Bar で RangeInfo 無し)と、iOS の SwiftUI(XCUITest の木に `type36` = activityIndicator が既に出ている・確定は `type35`。in-app は `UIActivityIndicatorView`)で確定の進捗と見分けられる。iOS の RN は value が `busy`、確定は `busy, N%`。Flutter(両 OS)と CMP の iOS は素の a11y に材料が無い
- 実例の確認(2026-12-27): Google マップ(Android)の経路の初回の読み込みで、`result_list_loading` の中に RangeInfo type=3 の `ProgressBar`(id 無し)が居た。検索欄の側の type=3 は起動から約1.3秒で消えた(2/2)。時刻を変えた後の読み直しでは未測定
- 反例(2026-12-27): Android の設定「インターネット」は、Wi-Fi の検索の type=3 が測った12秒の間ずっと出続ける = 消えるまで待つ条件にはできない(注記だけ)。E2EX-Android のステッパーの不確定の表示は進捗中だけ見える(上の「常に出している」は誤り。常に出るのは確定の側)
- 検証の所要(2026-12-27): 両 OS × 4 フレームワークの素の a11y と実アプリの測定・約15分
- 判断(2026-12-23・要測定の処理): 据え置き。進捗表示の役割が木に無く、常に出ている進捗表示(E2EX のステッパー)という反例がある。説明の手当ては 12/19 に済み

### OI-839 手前の部品(貼り付く見出し・下部バー・拡張 FAB)の真裏に隠れて文字が描かれていない行への `exist`(既定の `.visible`)と `select().textIs` が注記なしの ✅(E2EX-iOS・E2EX/E2EY の Flutter・RN の iOS と Android。同じ状態の tap は覆いを名指して断るか、描かれている高さが足りないと警告する)
- 状態: 経路確定
- 確認: 58288748e(2026-12-14 の探索 r2)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 押す操作なら断られて気づくが、検証だけなら注記つきの緑のまま
- 優先度: 高 — 既定の経路の誤った成功(注記なし)・フレームワークと OS を跨いで出る
- 費用: 重 — 見込み・不確か: OCR の読みが崩れた理由と、低い枠を読まずに通す分岐との関係を分けないと直し方が決まらない

出典: 2026-12-14 の探索 r2 imax F2(M1Max の iPhone 18 Pro(iOS 27.2)・inapp-boost・3 run とも)
- 観測: `launchApp(); tap("#nav_sticky", scroll: .down); tap("#row_s_F3", scroll: .down); exist("#row_s_E9")` ✅・notes なし。木は `#row_s_E9` (0,147 402x52)・`#hdr_E` (0,160 402x40)・一覧 (0,160 402x713)。行の中心 y=173 は `#hdr_E` の中。simctl のスクリーンショットで「行 E9」は描かれず「セクション E」だけ。結果 JSON の trace は `cover-drawn-check {reason: unexplained-line, lines: "SUICKYErOW_S_FS | セクション E"}` → `visibility-pass`。同じ状態の `tap("#row_s_E9")` は「the target's centre is covered by #hdr_E」で断る。`visibility: .hidden` は「cannot tell」で赤
- 原因の観測: 材料不足 — OCR が対象の文字を読めず、読めた行を unexplained-line として通したことまでは trace で観測。覆いの判定(`cover-drawn-check`)が覆いのラベル「セクション E」を読めていたのに、行の崩れ(`SUICKYErOW_S_FS`)のせいで覆いと認めなかったのかは採っていない / 12/15 に再現(E2EX-iOS・inapp-boost・1 run で5回)— trace は `cover-drawn-check {reason: unexplained-line, lines: "SUICKYErOW_S_FS | セクション E"}` → `visibility-pass {stage: eligibility}`。`StepExecutor+VisibilityPipeline.swift` の「枠に重なるどの要素の文字とも合わない行が読めたら手前を決めない」守りで、対象の枠 (0,147 402x52) の上端 13pt が一覧 (y=160) の上の帯に掛かり、そこの化けた行が unexplained になって手前を決めず、行が button 型で通る。覆いのラベル「セクション E」は読めていた。化けた行の出どころ(帯の文字)は推測
- 次の一手: 「覆いのラベルが読めていて対象の文字が読めないなら、覆い候補と交わらない部分の化けた行は数えない」案が、本当に別の文字が描かれている形と既存の記録の全数で見分けられるか確かめる
- 関係: OI-387(覆いのラベルが読めたら注記するだけの検知)の同じ型の別の形
- 追記(2026-12-14・探索 r3。同じ型の別のフレームワーク・OS。どれも DSL の既定の経路・スクリーンショットで文字が描かれていないことを確認):
  - ①E2EX-Flutter(iOS・inapp-boost)の貼り付く見出し: 見出しの真裏の `#row_s_E6`(木の枠 0,170 402x16 = 上端の 16pt だけ見出しの下に残る)への `exist` / `textIs` が ✅(ilocal2 3/3・imax 2/2)。trace は `visibility-pass {stage: eligibility}` だけで ocrMs 0・guardMs 0・notes なし = 可視性の確かめが文字を読まずに通した。同じ状態の tap は「only 16 of its height is drawn」と警告して E6 に届く(描かれていないが押せる行)。RN の E6・CMP の E3 は同じ形で正しく赤
  - ②E2EX-Flutter・E2EX-RN(Android)の貼り付く見出し: `#row_s_C7`(Flutter 2/2)・`#row_s_C5`(RN)への `exist` / `textIs` が ✅(amax)
  - ③E2EY「スクロールで隠れるバー」(Android・縦): 下部バーの真裏の `#row_h_12`(Flutter 3/3 + 2/2)・`#row_h_13`(RN 2/2)への `exist` / `textIs` が ✅(alocal・amax)。同じ画面の E2EY-CMP は notRendered で赤・E2EY-Android(View)も赤 = フレームワークで判定が割れる
  - ④E2EX-RN(Android・横向き)の FAB 画面: 拡張 FAB「新規作成」の真裏に文字がほぼ隠れた `#row_f_03` への `exist` が ✅(aultra 3/3。同じ形の `#row_f_04` の textIs は赤。SUT の拡張 FAB が左端に出て崩れている)
  - ⑤E2EY-RN(Android)の A9: 畳んだシートに中心だけ覆われ、文字の上端の数 px だけ見える `#row_main_13` への `exist` / `textIs` が ✅(alocal 4/4。完全に覆われた行には注記が付く = 判定の境目)
  - 原因の観測(追記の分): ①は trace で可視性の確かめの eligibility の段で通したことまで観測(`StepExecutor+VisibilityPipeline.swift` の `stageEligibility` = 型・ラベルの足切りか、iOS の枠が文字の1行より低い `tooShortForText`。どちらで通したかは注記が無く分からない)。②〜⑤は材料不足
- 測定(2026-12-16・E2EX-iOS の貼り付く見出し・inapp-boost・手元の Simulator 1台): `unexplained-line` の trace に対象の枠 `target` と容器の窓 `window` を足して採った(StepExecutor+VisibilityPipeline.swift)。`#row_s_E9` は target (0,148 402x52)・window (0,160 402x714) = 化けた行は対象の枠のうち窓の上の 12pt の帯(窓の外 = 一覧の上の見出しの帯)から読めている。記録の 278 回の `unexplained-line` は枠が無く、同じ形か数えられない
- 直さなかった理由(2026-12-16): 「窓の外の帯の行は数えない」で `exist` を赤にできるのは覆いのラベルが読めた回だけで、ほかの回は注記が増えるだけ。覆いの判定(`coverDrawnOver`)は tap と DR-333 の見えている帯の押下でも使う = 窓の外の帯を外すと tap が窓の外を押す形を作りうる。今後の記録で `target` / `window` 付きの `unexplained-line` を数え、帯が窓の外の回と本当に別の文字がある回を見分けられたら直す
- 検証の所要(2026-12-16): 約 40 分(trace に枠を足す 10 分 → 一時シナリオと既存の2クラスを inapp-boost で1回 10 分 → 記録の `unexplained-line` を数え、直したときの tap への波及を読む 20 分)
- 追記(2026-12-21・探索的テスト(2026-12-21・版 277728cb7・`_work/explore-20261221/`)の r3 ilocal・r3 aultra・r3 imax): ①E2EY A13 の貼り付く見出しの裏の「行 Q03」への `exist` が iOS の SwiftUI で注記なしの ✅・CMP では覆いで切られた枠(54x4)に `tooShortForText` の注記だけで ✅(手元 -01・inapp-boost)②Android の RN の `#row_q_03` で 6/6 ✅(M1Ultra Emulator)③A9 の半分のシートの裏の「本文 08」への `exist` が「covered by a front element read on screen」の注記つきの ✅(M1Max iOS・inapp-boost 5/5・xcuitest 4/4)。どれも同じ状態の tap は覆いを名指して断る。画面の端で切れた形は e32e18455 で直した
- 再発(2026-12-23 の探索・版 3437e6700): E2EY-Flutter の半分覆われた「行 Q03」が「見える」(注記 `covered-by-front-element-read-on-screen`)。Pixel 4a・M1Ultra の Emulator とも
- 判断(2026-12-23・要測定の処理): 据え置き。案(窓の外の行を控える)が効く実例が結果 JSON に 0 件。窓の外の行が原因の unexplained-line が出たら見直す
- 2026-12-26: `exist` / `textIs` などの検証が、手前の部品に中心を覆われた対象を画面の文字の読みだけで通した回に、注記 `covered-by-front-element-read-on-screen` を付けた(合否は変えない = 緑のまま)。赤へ格上げするかはユーザーが決める

### OI-855 同じ画面の `exist(…, visibility: .hidden)` が、作成の端末では「描かれていない」の緑、本番の端末では「cannot tell」の赤に割れた
- 状態: 経路確定
- 確認: d4f8db9ef(2026-12-14〜15 のシナリオ作成の評価 17回目・r3_e2ex_and_4a)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 作成の緑が本番に持ち込めない(作成の端末だけ見て緑と信じる = 本番で赤になる側の割れ。逆向きなら誤った緑)
- 優先度: 中 — 端末で判定が割れるが、本番側は赤で気づける
- 費用: 重 — 見込み・不確か: 両端末で同じ画面の木・OCR/FM の読みを採って比べる必要がある

出典: 17回目の評価 r3_e2ex_and_4a(ドロワーを開いた後の `#txt_drawer_state`。作成は Android 4a の fmAndVision: true で緑、本番は Emulator で cannot tell。orchestrator の確認)
- 観測: 同じシナリオ・同じ画面で端末により結果が割れた。4a は横向き
- 原因の観測: 未観測 — 「ドロワーの板の下か半透明の覆いの下か」は推測。セッションの「ft_start_run が fmAndVision を渡していない」説は根拠が崩れた(run.json の `effectiveSettings` は両方 on。失敗文の誤読は 12/15 に直した) / 12/15 に割れ目を観測(Emulator 赤 1/1・Pixel 3a 緑 1/1・どちらも FM と OCR は on)— 覆いは両方とも木の塗り順で `#drawer_item_inbox`。3a は切り抜きが真っ白で転写が空 → 確定で緑。Emulator は切り抜きの上端に覆いの行「受信箱」の字の断片が入り、FM が `SAMSUNG`(拡大で `士林`)と読む → 非空の食い違う転写は確定にしない設計で cannot tell。割れ目は対象の枠と覆いの行の位置関係(密度・行の高さ)で、覆いの字が切り抜きに入るか
- 次の一手: 「覆いが木の塗り順で確定していれば、転写が覆いの字の断片でも確定にする」案を、FM が化けた転写(本当に描かれている文字)の反例と見分けられるかを既存の記録で確かめる
- 関係: OI-839
- 判断(2026-12-23・要測定の処理): 据え置き。半透明の覆い越しに見えている字を FM が読み違えた回と区別できず、緩めると `.hidden` の誤った緑になる。覆いの不透明さの申告が手に入ったら見直す

### OI-916 iOS(xcuitest)の Apple マップで `tap` → `type` → `pressEnter` が ✅ の後、焦点の欄が無いままキーボードが残る(閉じる手は DR-370 で入れた。残る原因が未観測)
- 状態: 再現済み
- 確認: 277728cb7(0.37.0・2026-12-21 の利用者の報告・MCP から。17回中1回)
- 属性: 据え置き・材料が無い・低頻度
- 運用: 回避可 — `hideKeyboard` / `ft_hide_keyboard` がホームへ出て前面へ戻して閉じにいく(状態は保つ・DR-370。実際に残った回での効きは未観測)。検索では Enter より候補のタップを使う
- 優先度: 低 — 1/17・狙った再現なし・MCP の探索で観測
- 費用: 軽 — 見込み: 出た回に、キーボードを持っているもの(XCUITest の木の焦点・キーボードの窓)を採る

出典: 利用者の報告(M1 Max・iPhone 17(iOS 27.3)・日本語・ヘッドレス・com.apple.Maps・iOS モード xcuitest)
- 観測: `ft_batch` の `tap '#MapsSearchTextField'; type '立川駅'; pressEnter` が3ステップとも ✅、返った木に「the soft keyboard covers (0,573 402x301)」の注記だけ。画面は立川駅の情報カードで、その下に英字(QWERTY)のキーボードが残った(入力前は日本語かな)。続く `hideKeyboard` は背景のタップで閉じず、Enter はランナーが「nothing has keyboard focus」で断った。`ft_hide_keyboard` も「tapping (108, 112) above the keyboard did not close it」。カードを上へドラッグして経路画面へ進んでもキーボードは残った
- 原因の観測: 未観測 — なぜ焦点の欄が無いのにキーボードが残るか(どの窓・どのレスポンダが持っているか)は記録に無い。ランナーの `hasKeyboardFocus` の照会が焦点無しと答えた事実まで
- 再現の試み(2026-12-21・M2Ultra・iPhone 18 Pro(iOS 27.3)・ja-JP・xcuitest): `launch` → `tap '#MapsSearchTextField'` → `type '立川駅'` → `pressEnter` を 計 約 330 回(1台で 43 回の後、8台の並列で 285 回。並列の間の load average は 130〜140)。キーボードが残った回は 0。負荷の下では Maps が入力の途中で終わった回が1回(別事象)。依頼元は高い負荷の下で出た可能性がある(ユーザー)
- 再現の試み(2026-12-23・M1Ultra・MCP の `ft_batch`・同じ3手): iPhone 18 Pro 系 5台で各 25 回・依頼元と同じ機種の iPhone 17 で 60 回。残った回は 0(依頼元の追加の報告は約 20 回中 3 回)。閉じる手は偽のドライバの単体テスト(`StrandedKeyboardTests`)で確かめた
- 検証の所要(2026-12-21): 1台 → 8台の並列で再現を試す・約 30 分(ループの用意を含む)
- 次の一手: 出た回の木と焦点の照会の答えを採る(依頼元の記録でも可)。閉じる手と、焦点の欄が無いことを言う注記(`keyboardCoverageNote`)は入れた
- 関係: 報告の(3)(ft_batch の hideKeyboard の失敗文がランナーの pressEnter 向けの断りのまま)は 2026-12-21 に直した(`StepExecutor.runnerPressEnterNoFocusPrefix`)
- 判断(2026-12-23・要測定の処理): 据え置き。報告 1/17・再現の試み約 330 回で 0。案内文は 12/21 に直した。依頼元の記録が来たら見直す

### OI-853 スワイプで出した3ボタンの最奥「ピン留め」への `tap` が注記なしの ✅ で、結果の echo が変わらず行が閉じるだけ(RN・iOS)
- 状態: 再現済み
- 確認: d4f8db9ef(2026-12-14〜15 のシナリオ作成の評価 17回目・q16_rn_ios)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 要注意 — tap は成功表示のまま。結果 echo を読み合わせる検証が無いと誤った緑になる(押した後に echo を確かめるシナリオなら赤にできる)
- 優先度: 中 — 注記のない誤った緑の疑いだが、検証を足せば避けられる。再現は探索段階の1回
- 費用: 重 — 見込み・不確か: 開いた行の木の枠と、押された点を採って比べる必要がある

出典: 17回目の評価 q16_rn_ios(RN・iOS・探索段階の ft_tap / ft_drag。シナリオには採用せず。reports-digest.md:462,467)
- 観測: `dxRatio: -0.5` 相当の開き方で「ピン留め」をセレクタで押すと、`tap` は成功表示のまま `txt_swipe_actions_result` は更新されず行が閉じるだけ(アーカイブ・削除は同じ開き方で反応)。失敗文・注記の引用は報告に無い
- 原因の観測: 未観測 — 「画面幅の制約で最奥のボタンの中心が露出しきらず行本体に当たった」はセッションの推測 / 12/15 に再現せず 1/1(E2EY-RN・Simulator)— 右へ dx+60 で開いて `tap("#btn_sw_pin_1")` は `action=row1:pin`。3つのボタンは閉じた行の裏にも常に木にある。台帳の dxRatio -0.5 の開き方は未試行
- 次の一手: dxRatio -0.5 の開き方で出た回の木を採る
- 判断(2026-12-23・要測定の処理): 据え置き。xcuitest モードと MCP だけの形で、既定の inapp-boost は正しく断る。XCUITest の木には描画順が無く、開いた行だけ行本体がボタンより先に並ぶので、行本体を「裏」と読んで覆いの注記が消える(M1Ultra・E2EY-RN で 2/2 再現)。手前が決まらないので断る判定にはできない

### OI-483 xcuitest モードで、Simulator のキーボードが日本語のかなのとき、`type` が欄に何も入れないまま注記付きの ✅ になる
- 状態: 再現済み
- 確認: 9177abc78(2026-12-02)
- 属性: 据え置き・材料が無い・低頻度
- 運用: 要注意 — 打った後に欄の値を確かめれば赤になる。既定の inapp-boost では起きない。11/30〜12/2 の Duo -02 では台のキーボードを英字にしたら通った
- 優先度: 中 — 失敗文から原因が読めない
- 費用: 重 — 見込み: 12/5 の測定でかな配列だけでは再現せず、原因は未観測(要測定・約25分測って不発)

出典: 評価 14回目の duo_e2ex_rn(iPhone Duo -02。11/30 に作り直した台)
- 観測: `the field did not change after re-sending the missing text (2 round(s) of keystrokes left 0 character(s) against the expected 9)`。地球儀のキーで英字の配列にしたら直後に通った
- 確認(2026-12-02): Duo -02 の `com.apple.keyboard.preferences.plist` の 「KeyboardsCurrentAndNext」 に `ja_JP-Kana@sw=Kana` がある(作成者が英字へ替えた後)。
  普段の Simulator(-03)は QWERTY だけ。ツールが起動時に書くのは `AutomaticMinimizationEnabled` だけで配列には触らない(IOSSoftwareKeyboard.swift)
- 方針: ツールは Simulator のキーボードの配列を書き換えない(DR-255)。失敗文・注記で配列を言えるかを先に測る
- 測定(2026-12-02・Duo -02 の設定を一時的にかなへ戻して測り、元へ戻した): inapp-boost は `type("#field_search", "abcdefghi")` で欄が "abcdefghi" になった(かなでも打てる)。
  xcuitest モードは欄が空のまま `type` が ✅(`when read back right after typing, the field did not show the typed text, while the screen outside it changed — taken as the app consuming the input … not re-sent`)。
  保存された木はアプリの要素だけで、キーボード(配列)は出ていない
- 測定(2026-12-05・版 1b42ae098・ランナー 336): **かなの配列だけでは再現しない**。①iPhone 18 Pro -08(KeyboardsCurrentAndNext がもともと `ja_JP-Kana@sw=Kana` 先頭で、画面のキーボードもかな)で、E2E-Flutter の入力画面へ `POST /type`(ref = `#field_single`・"abcdefghi")→ 欄が "abcdefghi" になった(1/1)・E2EX-RN の検索バーで `tap("#field_search")` → `type("abcdefghi")` が注記なしの ✅ で欄に入った(1/1)
  ②Duo -02(開いた画面 466x678)は設定ファイルを書き換えても起動で英字に戻った(KeyboardsCurrentAndNext が en 先頭に書き戻された)ので、地球儀のキーでかなに切り替えて測った: `tap` → `type("abcdefghi")` 1/1、`type("#field_search", "abcdefghi")` → `type("#field_search", "XYZ")` → `valueIs("abcdefghiXYZ")` 4/4 がどれも ✅(各回の後にキーボードがかなのままと確かめた)。測った後は地球儀のキーで英字へ戻し、終了してから設定ファイルを退避した元のバイト列へ戻した
  ③キーボードが出す材料(ランナーの木の `.keyboard` の部分木を一時的に書き出して読んだ): かなでは `.key` のラベルが `あ`・`か`・`さ`・`た`…と `Complete`・`Reverse`・`文字`・`Face marks`、制御キーが日本語(`削除`・`空白`・`改行`/`検索`・`音声入力`)。英字では `Q`…`M`・`delete`・`space`・`shift`・`numbers`。地球儀のキーは型 button・identifier `emoji`・label `Next keyboard` で、**value は次に切り替わる配列の名前**(かな表示中 = `English (Japan)`・英字表示中 = `日本語かな`。今の配列の名前ではない)。-08 では地球儀のキーがキーボードの外(`SystemInputAssistantView` の隣)に出ていて、今の木にも `button "Next keyboard" value "English (Japan)"` として載っている = 配列を言う材料はある
- 判断(2026-12-05): 材料はあるが、「かなの配列 → 打てない」が成り立たないので、配列で失敗にする判定・注記は入れない(入れても原因でない事実を名指すだけ)。原因は未観測(候補: 11/30 に作り直した台の初回の状態・キーボードの初回の案内(英字に切り替えた直後に「スライドで入力」の案内が全面に出てキーボードを隠した = 2026-12-05 の Duo -02 で観測)・評価の負荷)
- 次の一手: 再び出たら、その場で画面を撮り、ランナーの木の `inputView` の配下に案内の画面が無いかを見る。キーボードの部分木はランナーの木が除く(`BridgeRouter+Snapshot.swift` の `.keyboard` / `.key` = 枠だけ keyboardFrame に残す)ので、読む口(上の③の書き出し)を足して測る
- 検証の所要(2026-12-05): -08 で 2 本・Duo -02 の起動と 5 本・ランナーの作り直し 3 回・約 25 分
- 判断(2026-12-23・要測定の処理): 据え置き。12/02 が最後で、かなの配列でも 5 回以上入力できた。E2EX-RN の xcuitest の同じ注記は 12/05 以降 0 件。誤った緑になりうるので消さない

### OI-730 `ro.kernel.qemu` を申告しない仮想デバイスを TCP でつなぐと、実機と数える(未観測)
- 状態: 推測
- 確認: 作業ツリー(2026-12-10)
- 属性: 据え置き・材料が無い・低頻度
- 運用: 要注意 — `adb connect` でつないだ台が Emulator 以外の仮想デバイス(Genymotion 等)のときだけ。`@RequiresDevice(.physical)` / `.virtual` の照合・プロファイル作成の `kind` が逆に効く。利用者向けの注意点(creating_testclass の notes・known_caveats)に書いた
- 優先度: 低 — 手元の運用は Android Emulator と USB の実機だけ。TCP の Android Emulator は `ro.kernel.qemu=1` で見分ける(直した)
- 費用: 重 — 見込み: 該当する仮想デバイスが手元に無く、何を申告するかを観測できない

出典: TCP でつないだ Android を serial の形で実機と数える件の直し(2026-12-10)のコードレビュー
- 原因の観測: 推測(レビューの指摘)。`AndroidPhysicalness.fromQemuProperty` は空を実機と読む。実測は Android 17 の Emulator(TCP 越しでも "1")と Pixel 4a / 3a(空)だけ
- 直し方: 該当する仮想デバイスで `getprop` の全体を採り、実機と見分けられる申告があるかを確かめてから判定に足す(目印を推測で足さない = MN-108)
- 判断(2026-12-23・要測定の処理): 据え置き。該当する仮想デバイスが無く未観測。利用者向けの注意は書いてある

### OI-918 Android の Chrome で、見せかけの検索欄(押すと別の欄が開く)への `type` が 500 で赤
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い
- 運用: 先に `tap` で検索欄を開き、開いた先の欄へ `type` する
- 優先度: 低 — 赤。`tap` で開いてから打てば通る
- 費用: 中

出典: 探索的テスト(2026-12-23・版 3437e6700)の pand r1 F2
- 観測: 実機の Chrome。押すと欄が入れ替わり、控えた欄を見つけ直せない

### OI-922 RN(iOS)のボタンへの `doubleTap` が1回ぶんしか届かないことが多いのに ✅ になる
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い
- 運用: RN では `tap` を2回書く(2回押せればよい手)
- 優先度: 中 — 誤った緑(操作が半分)
- 費用: 不確か

出典: 探索的テスト(2026-12-23・版 3437e6700)の pios r2 F2
- 観測: 実機 iPhone SE3・E2E-RN の `#btn_tap_counter`。DSL 1/1・MCP 4/5 で不足。SwiftUI と Flutter は 3/3 で2回届く。2本のタッチの間隔を 0.5 秒に広げても欠ける
- 原因の観測: 材料不足。12/23 の追加の測定(E2E-RN のマップ)では `ft_double_tap` が 2/14 しか数えられず、2打目をドラッグに替えても 1/6(ドラッグだけなら 4/4)= 時間の窓を外れただけでは説明できない。2打目の押し始めが届いていないのか、RN が捨てたのかを分けるには、SUT の iOS に押し始めを数える表示が要る。r3 の続きの測定: 1回の `ft_gesture` に入れた2つのタッチのうち、短くその場で触れたタッチの後に来るものだけが落ちる(1.5 秒空けても・別の点でも 0/3。前がドラッグか 0.4 秒の押しなら 3/3)= 二度押しの間隔を変える直しでは直らない見込み

### OI-933 inapp-boost の SwiftUI で、下に常駐するシートのある一覧の最後の行まで送り切れず、`tap(…, scroll: .down)` が「覆われている」と赤になる(実機 iPhone SE3)
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い
- 運用: `scrollToBottom()` で端まで送ってから、`scroll:` なしで押す
- 優先度: 中 — 赤。人は 64pt 送れば押せる
- 費用: 中 — 探索の一般の直しになる

出典: 探索的テスト(2026-12-23・版 3437e6700)の pios r3 F2
- 観測: E2EY-iOS「引き伸ばせるシート」。inapp-boost は行が y=585〜659 で止まり 1/1 赤・xcuitest は y=521 まで上がって 1/1 緑
- 原因の観測: trace では、行が画面に入った時点で探索が「見つかった」で終わる。SwiftUI の木には手前を表す値が無く、撃つ前の送りは覆いを見ない。覆いを知るのは後段の in-app の当たり判定だけで、そこは断るだけで送り直さない
- 直し方: 当たり判定が別の物に当たると答え、手に `scroll:` があるときだけ、同じ向きに1回送って確かめをやり直す(まだ触れていないので二重の操作にはならない)。反例(送ると対象が画面の外へ出る形)を先に数える
- 2026-12-26(3周目の作業ツリー): iPhone 18 Pro と iPhone SE3 の大きさの Simulator(iOS 27.3・inapp-boost)で `tap("#row_main_39", scroll: .down)` は 1/1・2/2 とも緑で、再現しない(「sent 3 drag(s) … it still sticks out of the container by 10」の注記つき)。その後の直しで消えたのか、実機だけの形かは分からない
- 次の一手: 実機用の E2EY-iOS のビルド(`dist/ios-device`。いまは無い)を作り、実機 iPhone SE3 で同じ1行を回す。緑なら消す
- 検証の所要(2026-12-26): 約 15 分

### OI-934 inapp-boost の実機 iPhone SE3(iOS 26.6)で、アイコンだけの SwiftUI ツールバーのボタンを押しても効かない
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い
- 運用: 型を添えて `.button#btn_back` と書くと効く。押した結果は必ず検証する
- 優先度: 中 — 注記つきの ✅ で、次の検証が赤になる
- 費用: 不確か

出典: 探索的テスト(2026-12-23・版 3437e6700)の pios r3 F3
- 観測: E2EY-iOS「戻るの横取り」の `#btn_back`。inapp-boost 3/3 で効かず、xcuitest は同じ点で 1/1 効く。iOS 27.3 の Simulator では起きない
- 原因の観測: 一部。`accessibilityActivate` が false で、XCUITest へ回す門(SwiftUI かつ UIView でないノード)に当たらず、合成タッチになった
- 木の形(r4 で採った): 同じ id が2つ = 外側の `other` (20,24 36x36) と中の `button` (28,24 20x36)。選ばれたのは外側で、activate が不発・合成タッチも同じ点で効かない。中の `button` は activate で効く
- 次に採るもの: SE3 で、`/status` の `uiFramework`・同じ id の2つのノードのクラス名と UIView かどうか・それぞれの `accessibilityActivate` の戻り値

### OI-939 iOS のアプリが数秒固まって戻った直後の長押しが、届いていないのに ✅ になる
- 状態: 再現済み
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い
- 運用: 長押しの結果を検証する(次の確認は赤になり、「飲まれたかもしれない」と言う)
- 優先度: 低 — 作為的にアプリを止めた形だけ
- 費用: 不確か

出典: 探索的テスト(2026-12-23・版 3437e6700)の im4 r4 F2
- 観測: 7秒止めて戻した約 0.1 秒後の `tap(…, holdSeconds: 1)` が RN・Flutter・CMP で各 1/1 数えられない。SwiftUI は 1/1 で届く。普通の tap・入力は同じ固まりでも数が合う
- 原因の観測: 材料不足。タッチがアプリに届いたか、時刻が古いとして捨てられたかを見ていない

### OI-940 Android の画面が消灯している間に当たった `notExist`(在る要素)が ✅ になる。注記は「前面が対象のアプリでない」だけで、消灯と言わない
- 状態: 推測
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い・低頻度
- 運用: 実機は充電中に点灯したままにする設定で使う
- 優先度: 中 — 誤った緑(注記あり)
- 費用: 不確か

出典: 探索的テスト(2026-12-23・版 3437e6700)の pand r4 F2
- 観測: Pixel 4a・E2E-Android・DSL で 1/1。故障が当たらなかった同じシナリオは赤(3/3)。消灯の開始時刻は記録が無く、推定
- 原因の観測: 注記 `absence-checked-on-another-app` だけ。別のアプリの画面で否定が通るのは決めた動きだが、消灯は書き手が選んだ別のアプリではない
- 測る口: 故障の時刻と `mWakefulness` を同じ回で控えて回し直す

### OI-941 消灯した Android Emulator に、モニターが凍結の印を付ける
- 状態: 推測
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い・低頻度
- 運用: Emulator は消灯しない設定で使う。印が付いたら画面を点ける
- 優先度: 低 — 表示だけ。run の判定(点検・失敗直後・境目)は消灯を凍結と分ける
- 費用: 中 — モニターの周期に adb の照会を足すことになる(周期の中で待たない規律 = MN-55)

出典: 探索的テスト(2026-12-23)で見つけた「消灯を凍結と記録する」不具合を直したときのコードの確認
- 観測: 無し。モニターの Android の観測は一様な絵だけを見て、`mWakefulness` を読まない
- 次に採るもの: `input keyevent 223` で消灯した Emulator のタイルに凍結の印が付くか

### OI-943 iOS の横向きで、欄の下端がキーボードの上端に掛かっていると、入力の直後の `waitForSettle()` がカーソルの点滅を「動いている」と数えて ❌ になる
- 状態: 再現済み
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い
- 運用: 入力の後は `hideKeyboard()` してから待つ。または `waitForSettle("…")` で範囲を絞る
- 優先度: 低 — 誤った赤で、画面を見れば分かる。縦向き・ほかのフレームワークの横向き・ios-xcuitest モードでは出ない
- 費用: 中 — 弱いにじみを捨てる閾値が要る。1画面の観測だけでは、ゆっくりした変化を見落とさない値を決められない

出典: 探索的テスト(2026-12-23)の直しのデバイス確認
- 観測: E2E-RN・inapp-boost・横向きで `type("#field_single","abc")` → `waitForSettle()` が 9/9 で赤(縦は 4/4 緑・xcuitest の横は 3/3 緑)
- 原因の観測: 観測済み(連続撮影の画素の差)。動いているのは幅約 2pt のカーソルだけだが、キーボードの半透明の縁に差 1〜4 階調のにじみが約 53pt 幅で広がり、変化した範囲が `CaretBlink.caretWidthCeilingPt`(4pt)を超える
- 次に採るもの: ほかのアプリの同じ形と、フェード等の弱い変化の階調

### OI-945 Android の Chrome で、手前に固定されたバーのボタンへの `tap` に「一覧の行に覆われている」と注記が付く
- 状態: 再現済み
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 押した結果で確かめる(操作は届いている)
- 優先度: 低 — 注記だけの誤り
- 費用: 不確か

出典: 探索的テスト(2026-12-23)の直しのデバイス確認
- 観測: 画面の上下に固定したバーの「購入」への `tap` に「covered by 行09」
- 原因の観測: 固定バーが手前に描かれる事実が木(並び・深さ・z)に無い

### OI-946 着信で動き続ける一覧の行への `tap` が、ずれた瞬間に当たると隣の行を押すか空振りして、注記なしの ✅ になる(Android)
- 状態: 再現済み
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い
- 運用: 動きが止まってから押すか、押した結果を必ず検証する
- 優先度: 中 — 誤った緑だが、ずれる瞬間を狙った手での率
- 費用: 不確か

出典: 探索的テスト(2026-12-23)の直しのデバイス確認
- 観測: M1Ultra の Pixel 10 Pro(Android 17)3台で、待ちを 0.60〜1.02 秒で刻んで着信中の行を押した。隣の行を押した数と空振りは CMP 2+3/180・Flutter 3+0/90・RN 0+7/90。撃つ直前の確かめが避けた数は CMP 27・Flutter 3・RN 9
- 原因の観測: 無し。確かめの後から指が離れるまでに動いたのか、確かめの読みが古いのかを分けていない
- 次に採るもの: 外れた回の、確かめの読みと注入の時刻、着信の時刻

### OI-947 実機の inapp-boost で、アプリが落ちた直後の失敗を「背面にいる」と言うことがある
- 状態: 経路確定
- 確認: 3437e6700(2026-12-23)
- 属性: 据え置き・材料が無い・低頻度
- 運用: 同じ手順でもう一度流し、`app-not-running` になるかを見る
- 優先度: 低 — 赤のまま。理由の言い方だけ
- 費用: 不確か

出典: 探索的テスト(2026-12-23)の直しのデバイス確認
- 観測: iPhone SE3・E2E-iOS で落とすボタンを押す 6 回のうち 1 回(run 1f89202a / 6e2230f1 / 2236fd3d)。残り 5 回は `app-not-running` で正しい
- 原因の観測: 半分。その回の devicectl の照会は「プロセスが居る」と答えた。落ちた直後でまだ残っていたのかは測っていない
- 次に採るもの: 照会の時刻と、少し後のもう1回の照会の答え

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
- 対照: inapp-boost の横向きは CMP・RN が押して `player=main:row_main_12`(✅)・Flutter はシートの裏として断る・SwiftUI は横向きでシートが画面全体に広がり背面が木から外れる(半分のシートの形が無い)
- 原因の観測: 観測済み — 探索の払いがシートを掴んで引き上げ、背面の一覧は動かない。足跡: 3 SUT とも最初の払いは画面全体への既定の払い(`swipe-up bridge-default screen=0,0 874x402`)で、背面の先頭の行は動かずにシートの行が増える(RN は先頭が `queue_row_20` に替わる・Flutter はその後の払いを `0,112 874x290` の中・始点 437,282 = シートの上へ切り替える)。MCP(xcuitest の木・CMP・横・手元 -01)で同じ状態から `scrollDown` を1回 → `sheet=half` が `sheet=expanded` に変わり、`row_main_00` は y148 のまま。木の送れる容器は画面全体の `scrollView (0,0 874x402)` 1つだけで(縦も `0,0 402x874`)、シートの一覧 `list_queue` は送れる容器と申告されない = 背面の一覧とシートを木から分けられない。inapp-boost は in-app の送りが容器へ直に届くので、シートを掴まない
- 次の一手: 材料待ち — xcuitest の木が覆い(シート)の枠か塗り順を申告できるようになったら、払いの始点をシートの外へ寄せる。ダイアログ・シートの外から始まる払いは、幾何だけで始点を移す形で直した(DR-331)
- 検証の所要(2026-12-15): 一時シナリオを 4 SUT の iOS に置き、inapp-boost の横・xcuitest の横・xcuitest の縦を手元と M1Ultra で並列に各1回・約 30 分 / 足跡の払いの容器を3 SUT ぶん読み、MCP で1回払ってシートの状態を読む・約 15 分
- 再発(2026-12-28・r1 iultra): iPhone 18 Pro(iOS 27.3)・xcuitest・横向きで、半分のシートの裏の行が見つからず赤(CMP・Flutter・RN・SwiftUI)

### OI-552 CMP の iOS でドロワー・日付ダイアログを開いたまま `notExist(…, scroll: .down)` を撃つと、直後の `exist`(開いたままの面の要素・画面は止まっている)が「古い絵」(`stale-screenshot`)と判定されて毎回約 4.6 秒余計に待つ
- 状態: 据え置き
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・材料が無い・木に材料なし・低頻度
- 運用: 合否に響かない — 時間の損と誤った注記だけ。縮んだ見出しの誤った ✅ は直した(下の 2026-12-28)
- 優先度: 低 — 合否は変わらない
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
- **誤った緑になる形を観測**(2026-12-28・r3 ilocal F4・1/1): E2EY-CMP「折りたたみヘッダとタブ」・縮んで描かれていない `exist("プロフィール見出し")` が、FM の「文字は描かれていない」の後、木の行だけが3つ増え(39 → 42)「絵が古い」と読まれて ✅(run 20261228-100601Z-728a0f55)。反復で 6/12(行が足された回 6/6 が緑・足されない回 3/3 が赤・残り 3 回は OCR の準備待ちで1回しか判定できず赤)。直した範囲: 対象が前の木に同じ枠・文字で居て、ほかの要素が足された・消えただけ(動いた要素が無い。値の変化は数えない)なら古い絵と言わない(`StaleFrameDetector.rowsOnlyCameOrWentAwayFromTarget`)。この項目の元の形(暗幕が足され裏の画面が消える)は残る。注記 `stale-screenshot` は実行ログとレポートの行にも出す
- 確認(2026-12-28・2回目・iPhone 18 Pro(iOS 27.3)): 直した版でも誤った ✅ が 1/9 残った(run 20261228-122334Z-1b0cdbef)。残った回は、注記 `a11y-frame-restored` の段が対象の枠を書き換えた後で比べていて、前の木に同じ枠が見つからなかった。これも直した
- 確認(2026-12-28・3回目・ブリッジ iOS 423): 誤った ✅ は 0/8(run 20261228-124852Z-cf8140ad)。ただし手元の Mac の FM が止まっていて全部 OCR だけの判定になり、直した分岐を通っていない = **効き目は未確認**
- 確認(2026-12-28・4回目・ブリッジ iOS 424・M1Max・FM が答える): 誤った ✅ は 0/11(run 20261228-133111Z-9aa1edea)。対照の開いた見出しは ✅ 3/3。直した分岐は通っても足跡を残さないので、行が出入りした回が含まれていたかは分からない(直す前は 6/12 なので、直ったと判断した)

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
- 次の一手: 切り抜く容器の枠が木に出る材料が出たら見直す。「描かれた文字を確かめていない」の注記は、容器の縁・画面の端で切れている疑いのある押せる要素に `edge-cut-label-not-checked` として足した(e32e18455。合否は変えない。この画面での確かめは未)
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

### OI-720 数字パッド(`.keyboardType(.numberPad)`)の欄への `type("#field_number", "12a")` が英字を欄へ入れて注記なしの ✅(人は数字パッドで英字を打てない)。同じ欄の `pressEnter` は「Return の無いキーボード」として断っている(UIKit・SwiftUI・RN・CMP の iOS と View・RN の Android は注記を付けた。キーボードの種類が読めない構成が残り)
- 状態: 再現済み
- 確認: b05153688(2026-12-12)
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
- 関係: OI-682(BackButton の断り)と同じ型の、覆いの無い形。OI-555(Android の Flutter の同じ画面の誤った成功・木に材料なし)の iOS の別の根
- 原因の観測(2026-12-11・コードの読み): 「見つかった」の門は `StepExecutor+ScrollSearch.swift` の `!buriedUnderBar, !stackedClamp, !underKeyboard, !offscreen`。`isOffscreenForSearch` は画面の枠だけを見る(中心 (437,62) は画面の中 = 偽。容器の外で画面に映る要素は掴み直しと警告で扱う設計)。ナビゲーションバーの下を止める2つ(`coveredOutsideContainerBeyondOneLift` と `edgeBarCoveringCentre`)は `paintOrderIsReal`(iOS は全要素が z を持つときだけ。in-app は全要素が UIView のときだけ z を送る)が真のときだけ働き、SwiftUI の木では飛ぶ(RN の同じ画面が守られるのは RN の木が z を持つため)。材料不足: 門に着いた経路(結果 JSON の `scroll-search-end` の `lastSend` = 見切れの寄せを使い切ったか)。直し方の形: 申告したスクロール容器の子孫で枠が丸ごと容器の外の対象を found にしない(反例: 容器の外に固定したクローム・FAB・深さから組んだ嘘の親子・`safeAreaInset`・既存の ghost の設計)
- 材料(2026-12-11・手元 iPhone 18 Pro -0x・inapp-boost・同じ手順 1/1 で再現): `scroll-search-end` は `lastSend: swipe`・`swipes: 2`・`reason: found` = 見切れの寄せを使い切った経路ではなく、素の払い2本の後の読みで門を通った。失敗時の木では `#btn_follow (393,44 87x34)` と `#txt_profile_header (352,8 168x24)` が外側の縦の容器 `other scroll (0,145 874x257)` の直後に並び(= その子孫)、枠は丸ごと容器の上端 145 より上。内側の一覧は `other scroll (0,187 874x214)`。直し方の形「申告した容器の子孫で枠が丸ごと容器の外の対象を found にしない」の入力は木にある。次は反例の確かめ: 既存の SUT と固定コーパスで、申告した容器の子孫なのに枠が丸ごと容器の外で、画面に描かれている要素(貼り付く見出し・`safeAreaInset`・容器の外に固定したクローム)が無いかを数える
- 検証の所要(2026-12-11): 一時シナリオを書いて1本回し、足跡と木を読む 約 10 分
- 反例の確かめ(2026-12-11・固定コーパス 55 画面の全数): 「申告したスクロール容器の子孫(深さから組む・z のある木は z で絞る)で、枠が丸ごと容器の外・中心は画面の中」は 6 画面 71 件に当たり、描かれている正当な形を含む — sut-ec-mobile(Android)の下のタブバー(深さの親子が一覧の下に化けた形・10 件)、Apple マップの経路の「出発 赤羽駅」の見出し(一覧の上に固定して描かれる帯・3 画面 14 件。OI-777 と同じ「容器の上の帯にある子孫」)、Google マップの一覧の縁の外のカード(37+10 件)。木の幾何では OI-777 と見分けられない = 「found にしない」は入れない(MN-108)。もう1つの材料の画素の検証は、ボタンのラベルでは設計どおり走らない(`OcclusionEligibility`: 文字の型でなく、タイトルの申告 `drawnTitle` も同じラベルの文字の子も無い SwiftUI のボタン = アイコンのボタンの誤った赤を避ける足切り)。同じ位置の staticText は可視性検証で赤になる
- 近縁(2026-12-28・探索 r3 im4 F4・M4Max iPhone 18 Pro・E2EX-iOS「伸縮するヘッダ」・縦向き・xcuitest モード / MCP): `tap("行 C20", scroll: .down)` の後の `tap("行 C10", scroll: .up)` が、縮んだナビゲーションバー(0,62 402x54)の下の行(16,80 370x52)を「見つかった」とし、バーの中 (201,106) を押して ✅(C10 は止まる位置で割れ MCP 1/3・DSL 1/1、C09 は 2/2。うち `scroll:` なしの1回は警告も無い)。一覧の容器は画面全体と申告される。既定の inapp-boost は C10 の形で緑 1/1。同じ根(SwiftUI の木に塗り順が無く、縁のバーの判定が飛ぶ)に合うが、門の記録は採っていない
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
- 再発(2026-12-28・版 10735efe7): E2EX-Android のドロワー・**縦向き**でも、開いたまま `tap("#btn_open_drawer")` が注記つきの ✅。M1Max の Pixel 10 Pro(Android 17)で DSL 1/1・MCP 1/1(r1 amax F3)、手元の -01〜-03 で ft_batch 2/2(r1 alocal)。木は `#btn_open_drawer (48,396 440x144)`・手前に `#navigation_header_container (0,348 1080x190)`
- 反例(直すときに要る): E2EY-Android のシートの裏の `tap("#row_main_08")` は、押せない文字 `#txt_player_title` に中心を覆われて同じ注記になるが、`player=main:row_main_08` = 裏の行に届いている(1/1)。「押せない部品が覆うなら押さない」にすると、こちらが誤った赤になる

### OI-671 横向きの RN(Android)の「伸縮するヘッダ」で、`tap("#row_c_02", scroll: .up)` が見出しの板の裏に丸ごと入った行を、ツール自身が「中心は #txt_collapse_header に覆われている」と言いながら撃って ✅(行は選ばれない)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記つきの ✅。続く `textIs("collapse=row_c_02")` が `actual "collapse=row_c_37"` で赤になる(押した後の結果を確かめれば拾える)。縦向きは 4 SUT とも行が押されたが、実機 Pixel 4a の縦向きでも1回出た(下の 2026-12-28)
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
- 別の形(2026-12-28・探索 r2 alocal F3・版 10735efe7): E2EX-RN(Android)のスナックバーで、「短い」→ すぐ「長い」と出すと2枚が重なり、下に隠れた `tap("元に戻す")` が「the target's centre is covered by staticText "保存しました"」の注記つき ✅ で、`snackbar=none` のまま(DSL 6/6・ft_batch 4/4・adb のタップ 4/4)。木でも覆う面の z(25・26)がボタンの z(23)より大きく、画像でも「保存しました」だけが見える
- 覆いは数秒で消えるので、同じ画面の `exist("元に戻す")` は待って緑になる。2026-12-28 に入れた「`waitSeconds:` を指定した tap は覆いが外れるまで待つ」は、覆いが押せる部品のときだけで、この形には効かない(コードの読み)
- 回避: 先に `notExist("保存しました")` などで前のスナックバーが消えるのを待つ(未確認)
- 再発(2026-12-28・r2 pand): 実機 Pixel 4a・E2EX-RN「伸縮するヘッダ」・**縦向き**で、`tap("#row_c_00", scroll: .up)` が見出しの裏の行を押して注記つきの ✅、次の検証が赤(1/1)。短くした5通りは 3a・4a とも緑で、出方は一定しない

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
- 追記(2026-12-21・探索的テスト(2026-12-21・版 277728cb7・`_work/explore-20261221/`)の r4 iultra F2): iOS の E2EY の下端の棚(A16)への枠を書かない `tap("#edge_card_12", scroll: .right)` が「did not reach a scrolling area」で赤(M1Ultra -01・inapp-boost)。スコープで棚を書いた形の取り違えは e32e18455 で直した(DR-354)
- 追記(2026-12-21): 枠を書かずにスコープだけ書いた形(`tap("#carousel_tags >> #tag_16", scroll: .right)`)は DR-354 でスコープの容器を送るようになり、この項目の対象から外れた。逆向きの案内(探索が一度でも動いたなら反対向きも試せと言う)も直した。枠もスコープも無い形は従来どおり
- 再発(2026-12-30・版 5a8d29205+未コミット・探索): ①E2E-iOS「スクロール」・実機 iPhone SE3・inapp-boost で、枠なしの横の探索・`scrollRight()`・`scrollToRightEdge()` が何も動かさない 5/5(文か注記が `scrollFrame:` を案内する)。xcuitest(MCP)では縦の一覧の `行 02` を押す 3/3 ②E2EX-RN(Android)のページャを `scroll: .left` で探す形 1/1
  - 別の形(1回だけ・E2E-CMP・SE3・inapp-boost・run 20261230-000948Z-25501ef9): 右向きは毎回救済されて緑(3/3)なのに、続く `tap("#tag_11", scroll: .left)` は救済に入らず赤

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
- 優先度: 低 — Android の回帰で縁の行による赤は未観測。iOS の Compose では赤が1回(下の 2026-12-28)

出典: 2026-12-02 のコードレビュー。縁で切れた行の寄せ(scrollTo の見切れの門の `flushClipEstimate`)は Flutter の in-app の木だけに効かせた(`treeTrimsFramesToVisibleSlice`)
- 観測(2026-12-02・Android Emulator・E2E の4 SUT のスクロール画面 `#list_rows`・`fleetest snapshot --platform android`): 行の全高は 168px。
  View: 下の縁 `row_11 (48,2301 1184x54)`・上の縁 `row_01 (48,621 1184x90)`(容器の上端 621)= 両縁とも見えている帯へ詰める。
  RN: `row_01 1184x98`(容器の上端 745)・`row_10 1184x65`(容器の下端 2306)= 両縁とも詰める。Flutter: `row_01 1184x93`・`row_11 1184x99` = 両縁とも詰める。
  CMP: 下の縁は `row_11 1184x78` と詰めるが、上の縁は `row_01 (48,588 1184x162)` = 容器の上端 660 より上へ全高に近いまま出る(詰めない)
- 据え置き(2026-12-02): 詰めた枠は判定の材料として揃ったが、同じ型・同じ幅の本当に低い行(見出しの行など)が縁に付いた形と木だけでは見分けられない
  (MN-108 の反例)。上の縁で取り違えると一覧の先頭で引っ張って更新を撃ちうる。Android では見えている帯の中心を押すので押し先は同じ行に当たり、
  症状(縁の行で止まって次の確かめが赤)も未観測のため門は広げない。見直すのは Android で縁の行に止まった赤を観測したとき(そのときは CMP の上の縁を除く)
- 検証の所要(2026-12-02): 4 SUT の縁の行の採取 約15分(MCP が使えず CLI の snapshot と adb で操作)
- 追記(2026-12-28・探索 r1 pios F2・版 10735efe7): iOS の Compose でも詰めた枠が出て、赤になった。実機 iPhone SE3・E2E-CMP「コントロール」・inapp-boost・縦向き。`select("#txt_sw_notify", scroll: .up).textIs("notify=on")` で、`select` は1本も送らずに ✅、`textIs` が「the element sits against the edge of the scroll container」で赤(1/1・run 20261228-080712Z-96fc34d8 の Pios1_Input.B090)。木は `#txt_sw_notify (16,92 76x10)`(見えているときの高さは 24pt)、容器は `(16,92 343x503)`。画像でも下半分だけが見える。横向きの5本は緑
- コードの「Compose は詰めると言える材料が無い」の実例。ただし、縁に付いた本当に低い要素と見分けられない点は Android と同じ(据え置きの理由は変わらない)。2026-12-28 の直しでも、この門は Flutter だけのまま
- 回避: `scrollTo` で文字より上にある要素を出してから検証する(未確認)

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
- 別の形(2026-12-28・探索 r1 iultra F8・M1Ultra の iPhone 18 Pro(iOS 27.3)): 2026-12-04 の直し(`/hittable` の `hitPoint` を押す)が、MCP の**横向き**では使われない。「半分覆われた行」(E2EY)で、中心をボタンに覆われた `tap("#row_q_03")` が中心を押し、覆いの注記つきの ✅ で `partial=cover`(RN 5/5・SwiftUI 1/1)。縦向きの MCP は見えている部分を押して正しい(各 1/1)。DSL は横向きでも正しい(RN の ios-xcuitest 1/1・inapp-boost は RN・SwiftUI 各 1/1。ios-xcuitest では画面の文字を読む確かめが見えている部分を選ぶ。MCP は既定で画面を読まない)
  - 原因: 材料不足。横向きで `hitPoint` の座標系が木とずれ、対象の枠の外として捨てられている、は推測(`/hittable` の生の答えは採っていない)。次の一手: 横向きの `/hittable` の答えを1回採り、木の枠と比べる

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
- 追記(機種横断の探索 2026-12-25): iOS(xcuitest)の Flutter でも同じ。iPhone Air で候補の枠が描画と約 190pt ずれ、`tap '#auto_opt_japan'` が選ばずに ok 4/4(「画面が変わらない」の警告は3回中1回)。iPad Pro 11 は位置が合い 3/3 で選べる
- 再発(2026-12-28・r1 pand): 実機 Pixel 3a(DSL 1/1・MCP 4/4)・Pixel 4a(MCP 2/2)の E2EX-Flutter「入力の種類」で、`type("#field_auto","Jap")` → `tap("Japan")` が ✅ なのに `auto=none`。木の候補の枠は y=535、描画は約 y=1300(4a)。DSL の回には注記が無い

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
- 再発(2026-12-23 の探索・版 3437e6700): inapp-boost モードでも、実機 iPhone SE3 で同じ赤を観測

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
- 再発(2026-12-23・実機の回帰): 11/29 の再発と同じ端末・同じシナリオ(SE3・xcuitest・E2E-CMP の表示条件 S0010)。文字を大きくした後の `tap("#nav_lifecycle")` が「covered by staticText コントロール」付きの ✅ → `#btn_open_display` が見つからず赤(1/1。回し直していない)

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
- 再発(2026-12-28・探索 r2 pios F7・版 10735efe7): 実機 iPhone SE3・E2EY-iOS「引き伸ばせるシート」・縦向き・MCP(XCUITest の木)。`tap("#row_main_07", scroll: .down)` が ✅ なのに、押したのは下の小さいシート(`sheet=collapsed` → `sheet=half`・`player=none` のまま。4/4)。木にはシートの題 `#txt_mini_title (41,584 264x54)` などだけがあり、台(画像では約 28,584 319x55)が無い。XCTest は台の中の点を「押せる」と答えた。もう少し下の `#row_main_12` は送って出るので正しく押せる(1/1)。inapp-boost は未確認
- 2026-12-28 の直し: 注記から「XCUITest が押せると答えた部分を押した」の断定を外し、押した座標と「木に出ない覆いに当たったかもしれない」を言うようにした。**シートを押して ✅ になる点は残る**(覆いの台を言う材料が木に無い)
- 再発(2026-12-28・r1 iultra): M1Ultra の iPhone 18 Pro(iOS 27.3)・E2EY-CMP・横向き・xcuitest の隠れるバーで、`#btn_top_action`・`#btn_bottom_b` への `tap` が断る回と ✅ の回に割れる
- 再発(2026-12-28・探索 r3 iultra・MCP の xcuitest): E2EY-CMP の縮んだヘッダで、縦向きの `tap("#post_27", scroll: .down)` → `tap("#btn_follow", scroll: .up)` が送らずに題名の裏を押し、警告2つつきの ✅(標準・extraLarge・accessibility の文字サイズで各 1/1)。木の `#btn_follow` はラベルが空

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
- 再発(2026-12-28・r1 alocal): 手元の Pixel 10 Pro(Android 17)・E2EY の CMP・Flutter で、半分のシートの裏の行の探索が赤(ft_batch)

### OI-386 iPhone SE3(実機)で、キーボードで窓が縮んだ画面の複数行の欄への焦点タップが1つ上の欄に当たる(E2E-CMP S0060・xcuitest は決定的・inapp-boost は割れる)
- 状態: 再現済み
- 確認: e5c085382(2026-11-25)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 要注意 — 欄を指定した `type` は読み返しの検知が赤にする("x" は別の欄に入る)が、`tap` だけなら別の欄を押して ✅ になる。回避の手は未確認(先に `hideKeyboard()` を呼ぶ形が候補)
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
- 再発(2026-12-23・SE3・実機の回帰 E2E-CMP・xcuitest): 同じステップが同じ文言(422・「#field_single が変わった・送り直さない」)で赤(1/1。回し直していない)
- 再発(2026-12-28・探索 r1 pios F4・版 10735efe7): 実機 iPhone SE3(iOS 26.6.2)・E2E-CMP「テキスト入力」・xcuitest の経路。`type("#field_single", "a1")` → `tap("#field_multiline")` が前の欄の中(187.5,323)を押して ✅ になり、続く `type("c3")` が「cannot clear the field that was tapped」で赤(MCP 5/5・ios-xcuitest の DSL 2/2・run 20261228-082124Z-f49889d6)。inapp-boost の同じ手順は1回だけ緑(1/1・run 20261228-080712Z-96fc34d8)= 「両モードで決定的」と食い違う。同じ画面で木から消えた `#field_password` は、キーボードを閉じてから正しく押す(4/4)
- 再発(2026-12-30・版 5a8d29205+未コミット・r1 pios・実機 iPhone SE3・inapp-boost): E2E-CMP「テキスト入力」の `type("#field_multiline", …, scroll: .down)` が 422「did not move keyboard focus … focus is still on another field」で赤(1/1・run 20261229-212414Z)

### OI-279 CMP の iOS で、要素の中心への XCUITest のタップが効かず、作成時に誤った欠陥の起票・座標のシナリオを生む
- 状態: 再現済み
- 確認: 657e032d1(2026-11-19)
- 属性: 据え置き・材料が無い・木に材料なし
- 運用: 回避可 — 本番(inapp-boost)では効く。作成時は ft_start_run で確かめる(DR-196)
- 優先度: 中 — 作成ループで誤った判断を招く
- 費用: 重 — 見込み: ①は合成タッチを受けない理由が未測定・材料なし。②は 2026-12-05 に直した(iOS ブリッジ 337 の `visibleFrame`)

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
- 運用: 合否に響かない — 赤は正しく、失敗文が軸を言わないだけ(型だけの scrollFrame の flick が別の容器を払う形は 2026-11-29 に直した)
- 優先度: 低 — 残るのは xcuitest モードの失敗文だけ(inapp-boost の誤った成功は 2026-11-29 に直した。2026-12-04 の精査(コードの読み)で「高」は古いと確認)
- 費用: 重 — 見込み: 残りは xcuitest の失敗文だけ。軸を見分ける材料が XCUITest の木に無く、ランナー側の申告が要る

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r1-im4 F3・r2-im4 F1・r3-imax M1(原因の測定)・r1-imax F2(scrollTo の同じ曖昧さの文言)
- 観測: E2EX-CMP の iOS のページャで `flickRightToLeft(scrollFrame: ".other")` が inapp-boost で ✅・notes 無し・page=0 のまま(M4Max 5/5・M1Max 3/3。xcuitest は 5/5 で page=1。macOS 26 と 27 で同じ)。E2EY の入れ子画面(縦の一覧 `#list_nested` の中に横の棚)で、RN の両モード・CMP の xcuitest・SwiftUI の両モードの型だけの flick が、別の容器か逆の軸の容器を払って ✅(各1本・未反復)
- 原因(観測・r3-imax M1): inapp-boost の失敗時の木では `.other` が全画面の縦の列 `[3] other scroll (16,142 370x682)` とページャ `[4] other id=pager_main scroll` に当たり、`ScrollFrameResolution.resolve` は先頭が scrollable なら先頭のまま = 列の中心の高さ(y≈483)で横に払い、ページャ(y 142〜382)の外を払う。xcuitest の木では列は `scrollView` で `.other` はページャだけ = 型の呼び名の差で先頭の一致が変わる。`executeDirectFlick`(`StepExecutor+DirectActions.swift:467〜`・枠は :494)は `scrollContainer`(`StepExecutor+ScrollFrame.swift:268`)を通らないので、複数一致の `ambiguousScrollFrameNote`(:172)・scrollable でない `scrollFrameNote`(:154)が積まれず、払う軸の確かめも払った後の前後比較も無い(:463 の「撃つだけ」の設計)。対照: 同じ画面の `scrollRight(scrollFrame: ".other")` は ✅ のまま「the scrollFrame selector matched 2 elements; the first one (16,142 370x682) was used — add [n] to pick another」「nothing on the screen moved after the swipe(s)」の2つの注記が付く
- 直す手: flick の枠取りでも `scrollContainer` と同じ注記(複数一致・scrollable でない)を積む。払う軸に動けない先頭(`ScrollActionsAxis.declaresOnlyOtherAxis`)を注記に留めるか次の一致へ移すかは、型だけ・複数一致・先頭が払う軸に動けないときに限って決める(特定のアプリに合わせない = DR-3)
- 要測定(r1-imax F2): `scrollTo("#tag_12", direction: .right, scrollFrame: ".scrollView")`(縦の一覧と横の棚が同居)で、Flutter の失敗文は「the scrollFrame container scrolls vertically, not horizontally」と軸を言うが、RN は「nothing moved at all … either the swipes did not reach a scrolling area or it was already at its end」だけ(M1Max 各1回・手元 r1-ilocal でも各1回)。RN で枠に選ばれた要素の軸の申告は確かめていない
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 直し(2026-11-29・df848b2b8): flick にも複数一致・scrollable でない・軸違いの注記を積み、先頭が払う軸に動けないと申告するときは払う軸の一致へ移す。デバイス(E2EX-CMP の iOS・inapp-boost)では 3/3 で複数一致の注記が付くが、ページャへは移らず page=0 のまま = in-app の木の容器が向きを申告しないので移す条件に当たらない(推測)(`_work/explore-20261129/verify/`)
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
- 再発(2026-12-30・版 5a8d29205+未コミット・r1 imax): E2EY-Flutter「文中リンク」・横向きの `back()` が戻らず、注記つきの ✅(1/1)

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
- 再発(2026-12-23 の探索・版 3437e6700): ④の RN のハーフシートが同じ形で赤
- 再発(2026-12-28・r1 pand): ①の形。実機 Pixel 4a・E2EY-CMP・横向き(一覧の高さ 215px)で `tap("#sel_row_12", scroll: .down)` が既定の本数では届かず赤。案内どおり `maxSwipes:` を上げると届く(所見に OI 番号は無く、形から当てた)
- 再発(2026-12-30・版 5a8d29205+未コミット・探索): ①の本数不足 = 横向きで計 10 件ほど、各 1 回(r1: E2E-CMP・E2EX-Android・E2EX-Flutter・E2EY-Android / r2: E2E-CMP・Flutter・RN の `#row_21`、E2EY-Flutter の `#stag_06`、E2E-RN(iOS)の `#row_31` / r3: E2EY-RN の `#stag_06`・`#msg_40`)。③ = E2EY-RN(iOS)の折りたたみヘッダ 1/1
  - ④の半分のシート: E2EY-RN(iOS・縦)の `tap("#queue_row_21", scroll: .down, maxSwipes: 20)` が裏の一覧だけを送って赤 **3/3**(手元 -01〜-03・run 20261229-224710Z-f1ba7d6d)= 縦の RN では毎回起きる形と見てよい。SwiftUI は 1/1 緑。E2EY-CMP(iOS)は 1/1 赤で `#list_queue` を名指した。Android の View・Flutter・RN の縦は、裏を末尾まで送り切ってからシートへ移って成功する(各 1/1・10〜13 秒)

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

### OI-1020 iOS の SwiftUI(xcuitest モード)の横向きで、隠れかけたバーのボタンへの `tap` が、画面の外にある中心を押して別の行に当たり、✅ と「何も起きなかったかもしれない」の注記になる
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記つきの ✅。既定の inapp-boost モードでは正しく押せる(2/2)。押した後の結果を検証する
- 優先度: 中 — 別の行を押す。注記は起きた事実と違う
- 費用: 重 — 押す前に画像で確かめる段が要る

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r1 iultra F6 と追記
- 観測: M1Ultra の iPhone 18 Pro(iOS 27.3)・E2EY-iOS「スクロールで隠れるバー」・横向き(画面の高さ 402)。`scrollDown` → `scrollUp` → `tap("#btn_bottom_b")` が「its centre (626, 408) is outside the visible screen, although part of it (63x4) is drawn … this may have done nothing」の注記つき ✅ で、結果は `hide=row_h_12` = 行を押した(MCP 4/4・ios-xcuitest の DSL 2/2・run 20261228-174831-a060dc41)。`#fab_hiding` も同じ形(MCP 1/1)
- 対照: inapp-boost の DSL は 2/2 で `hide=bottom_b`。1手ずつ分けると、ボタンは木から消えていて赤(各 1/1)
- 原因の観測: 押した点が画面の外であること(注記の座標)と、行が押されたこと(結果の表示)は確認した。画面の外の点がどこに当たったかは見ていない
- 反例: 注記を作る所(`TapTargetGeometry+TouchAdvisory.swift`)に「横向きで下へはみ出した行は押せた・下端の細い帯は押せなかった」とある。画面の外なら一律に断ると、押せる行が赤になる
- 関係: OI-170 の 2026-12-13 の再発(Compose の `#fab_hiding`・inapp-boost)は同じ注記だが、ボタン自身に届いていた
- 原因の観測(2026-12-28): 押した時、下のバーもボタンも**描かれていない**。木だけが画面の下端にボタンを残していて、見えているはずの部分を押しても下の行に当たる(7/7)。下へはみ出した普通の行は、同じ形の枠で正しく押せる(4/4) = 木からは見分けられない
- 直した分: 注記は「何も起きなかったかもしれない」に加えて「別の要素に当たったかもしれない」と言う
- 見直す条件: 描かれていないことを木かブリッジの申告で言えるようになったとき

### OI-1032 Compose の Android の「折りたたみヘッダとタブ」で、`scrollToTop()` がヘッダを半分しか開かずに ✅ で終わり、続く `scrollUp()` でも開かない
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記つきの ✅。引っ張って更新の無い画面なら、一覧を枠にした `scrollUp(scrollFrame:)` で開き切る(3/3)
- 優先度: 中 — 誤った ✅ だが、次に先頭の部品を操作すれば赤になる
- 費用: 重 — 見込み・不確か: ヘッダが開き切ったかを木から見分ける材料が要る

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r3 alocal F4(ft_batch 8/8・DSL 1/1。`scrollDown(repeat: 2)` の後だけ。1回・3回・`scrollToBottom` の後は開く。4回は別の位置で止まる)。同じ手順の View・Flutter・RN は開く
- 観測: 一覧は上端を申告し、ヘッダは y 546〜943。枠を書かない下向きのスワイプの始点は画面の決まった割合の高さ(`BridgeRouter.java` の `h * (0.5 - half)`)で、この画面ではヘッダの中に入る。始点を一覧の上(y 1500)に置いたスワイプなら開く
- 決定との関係: DR-265「上端と申告した容器を1本も払わずに止める」の見直す条件「縮んだヘッダの下の対象への notExist(scroll: .up) が誤った緑になった事例」に当たる。ただし上端でもう1回スワイプすると、ヘッダが開き切っている画面では引っ張って更新が走る。開き切ったかを木から見分ける材料が要る
- 原因の観測(2026-12-28): 一覧の「上へは送れない」という申告は、ヘッダが半分のときも、引っ張って更新の画面の先頭でも同じ。送る前には見分けられない。先頭で `scrollUp()` を送ると、E2EX の Compose・View は必ず更新が走る(18/18)
- 見直す条件: ヘッダが開き切っているかを、送る前に木かブリッジの申告で言えるようになったとき

### OI-1039 SwiftUI の iOS(xcuitest モード)で、プレースホルダと同じ文字を入れた欄を `valueIsEmpty()` が ✅ にする
- 状態: 再現済み
- 確認: 10735efe7(2026-12-28)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記なしの ✅。プレースホルダと違う文字で試せば避けられる
- 優先度: 中 — 注記なしの誤った ✅ で、避けるのに知識が要る。プレースホルダどおりの値を入れたときだけ
- 費用: 重 — 木だけでは、空の欄と見分けられない

出典: 探索的テスト(2026-12-28・`_work/explore-20261228/`)の r3 pios F3
- 観測: 実機 iPhone SE3・E2E-iOS の `#field_single` に「単一行」を入れると、`valueIs("単一行")` と `valueIsNotEmpty()` が赤、`valueIsEmpty()` が ✅(各 1/1〜3/3)
- 原因の観測: XCUITest は、空の欄の値としてプレースホルダの文字を返す。`valueIsEmpty()` はそれを空と読む
- 見直す条件: 値とプレースホルダを分けて読める属性が見つかったとき

### OI-1049 View(Android)の他社のアプリで、開いたドロワーの行に丸ごと覆われたボタンを `tap` すると、手前の行を押して ✅ になる(注記だけ)
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記「the target's centre is covered by …」を見る。ドロワーを閉じてから押し、押した後の画面を確かめる
- 優先度: 中 — 別の部品を押して ✅(注記つき)
- 費用: 重 — 断る条件を広げると、正しく押せている画面を誤って断る

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r2 amax F3
- 観測: M1Max の Pixel 10 Pro(Android 17)-01・標準のファイルアプリ。ドロワーを開いて裏の `音声` を押すと、手前の行「画像」が押される(MCP 5/5・DSL 1/1)。電話アプリでも 1/1
- 原因の観測(コードの読み): 覆われた対象を断る判定は、アプリのフレームワークが分かっているときだけ働く。要素ごとの申告で決める判定は、注記の名指しにしか使っていない
- 入れなかった理由: 手元の画面の記録 182 枚に、要素ごとの申告で断る形を概算で当てると、正しく押せている画面まで断る(同じ名前のキーが同じ枠に2組重なる画面・同じ役目の部品がタブに重なる画面・地図の横向きの検索欄・文字の上に透明な部品を重ねる作り)。名前と型で外せるのは一部だけ
- 見直す条件: 他社のアプリの View の画面(ドロワーを開いた形と、上の誤って断る形。画面写真つき)を固定のコーパスへ足せたとき
- 関係: OI-670(手前が押せない面の形)

### OI-1066 2026-12-30 の直しの後に残る、誤った ✅ になりうる形(まとめ)
- 状態: 推測
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — どれも、操作の後に結果を検証すれば赤になる
- 優先度: 中 — 誤った ✅ だが、形が狭い
- 費用: 重 — どれも、見分ける材料をアプリ側から取れない

出典: 2026-12-30 の直しの記録(`_work/plan-20261230/oi-results.md`)。どれもこの形ではデバイスで確かめていない
- ①Compose の iOS の低い一覧で、払いが飛び越した行が画面の一覧からも消えた回は、文字で探す `notExist(scroll:)` が注記つきの ✅ のまま(飛び越した行を名指せる回は赤にした)
- ②Flutter の Android の release ビルドは塗り順を答えないので、下部のタブに中心が覆われた欄への `tap` がタブを押す。debug ビルドの実機では、同じ形の `tap` が注記「may be covered」つきの ✅ になった(3a・4a で計 3/3・直す前)
- ③Compose の iOS で、1つの欄に数文字ずつ入れる作り・遅れて次の欄へ移る作りの分割欄は、まとめて打つと最初の欄に残りうる(文書に書いた)
- ④Chrome の数値の欄で、ページに問い合わせられない回の `type(…, replace: false)` は、元の値を置き換えうる(注記で言う)
- ⑤`tap(…, linkText:)` は、押す点がスクロール容器の外なら断る直しの範囲に入っているか未確認
- 見直す条件: どれかの形を実際のシナリオで見たとき(その形だけ項目を分ける)

### OI-1076 iOS で、画面の上端(y=0)から始まる一覧の先頭の行を上へ探すと、一覧を引っ張って更新が走る
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・材料が無い
- 運用: 回避可 — 先頭に居ると分かっている行には `scroll:` を付けない
- 優先度: 低 — 上の余白が無く、先頭の行が常にバーの裏に居る作りだけ
- 費用: 重 — in-app の一覧の送り位置の申告が要る

出典: 直しのデバイスでの確認(2026-12-30・`_work/explore-20261230/`)の verify-iultra
- 観測: 確認用のアプリ・`exist("#r_00", scroll: .up)` で更新が 3/3 走る(inapp-boost。xcuitest でも 1/1)。先頭への寄せのドラッグ 1 本が引っ張りになる
- 直さない理由: 「本当に先頭」と「上に行が残っていて、行が上端に揃っている」が木で同じ形になる。引くのをやめると、後の形で行がバーの裏のまま `tap` が緑になる
- 見直す条件: ブリッジが一覧の実際の送り位置を申告するようにしたとき

### OI-1079 SwiftUI の iOS(inapp-boost)で、不透明な固定バーの真裏から出せない行への `tap(scroll: .down)` が、バーに当たっても ✅ になる
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — 注記 `real-touch-after-inapp-hit-miss` が付く。押した結果を検証すれば赤になる
- 優先度: 中 — 誤った ✅ だが、後の検証で赤になる
- 費用: 重 — 透明な重なりと見分ける材料が要る

出典: 直しのデバイスでの確認(2026-12-30・`_work/explore-20261230/`)の verify-iultra
- 直した範囲(2026-12-30): 以前は人には押せない行のアクションが走っていた(6/6・3/3)。いまは XCUITest の本物のタッチを送るので、行のアクションは走らない
- 断らない理由: 不透明なバーと、対象と同じ枠の透明なボタンは、木でも当たり判定の答えでも見分けられない。断ると透明な入力欄(OI-172 の形)が赤になる
- 見直す条件: ブリッジが描画の不透明さを申告できるとき

### OI-1061 Flutter の Android の横向き(実機 Pixel 3a・4a)で、現れた上部バーの裏の行への `tap` が、覆いに触れずに ✅ になり、行は押されない
- 状態: 再現済み
- 確認: 5a8d29205+未コミット(2026-12-30)
- 属性: 据え置き・材料が無い
- 運用: 要注意 — MCP は「the screen did not change after this tap」と警告する。押した結果を検証すれば赤になる(DSL は未実施)
- 優先度: 中 — 誤った ✅ だが、後の検証で赤になる
- 費用: 重 — タッチを受け取る入れ物と、下へ通す飾りを見分ける材料が要る

出典: 探索的テスト(2026-12-30・`_work/explore-20261230/`)の r2 pand F5・直しの確認(`verify2-pand.md`)
- 観測: E2EY-Flutter「スクロールで隠れるバー」・MCP。中心が `#bar_top_hiding (0,385 2220x154)` の中にある行への `tap` が、4a で 6/6・3a で 3/3 ✅ のまま押されない。`tap '行 H12' scroll: .up` 自体も 4a で 3/3 押されない
- 原因の観測: 3a のこの画面で、アプリの塗り順(DR-235)は答え、バーは全部の行より手前だった。ツールが覆いと数えるのは押せる要素とスクロール容器だけで、このバーは操作を持たない入れ物なので数えない(後半はコードを読んだ範囲)
- 断らない理由: 塗り順の答えにあるのは重なりの順だけで、手前の物がタッチを受け取るか下へ通すか(`IgnorePointer` の飾り)は載らない。手前にあるだけで断ると、通す飾りの下の行が赤になる
- 見直す条件: ブリッジか VM サービスが、その点の当たり判定の相手を答えられるとき
