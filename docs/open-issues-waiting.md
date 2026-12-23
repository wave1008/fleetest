# 残件(待ち)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 先頭の属性が「木に材料なし」「低頻度」「環境側」の未解決の項目(次の一手が材料・出た回・環境を待つもの) | 同じ症状を見たとき・材料が手に入ったとき・soak で出た回を足すとき | 他の属性の項目と属性の表・書式(→ [open-issues.md](open-issues.md)) |

[open-issues.md](open-issues.md) から分けた節(大きさの上限)。書式・属性の表・項目の足し方/消し方は open-issues.md の冒頭に従う(属性の表はあちらで、このファイルの項目も数える)。

## 目次

- 木に材料なし
- 低頻度
- 環境側

## 木に材料なし

### OI-828 E2EY-CMP の iOS(xcuitest)で、バーを隠した後の `textIs("bars=hidden")` が、XCUITest の木の削られた枠(高さ 8pt)のまま切り抜いた文字の上端だけを FM が別の文字と読み赤(送りの向きでバーが隠れても扱えること.S0010)
- 状態: 再現済み
- 確認: 6ccf70be8(2026-12-14)
- 属性: 木に材料なし
- 運用: 再実行で吸収 — xcuitest の3周で1回(残る2周は絵が古いときの救済 `stale-screenshot` の経路で緑)。inapp-boost・Android は枠が戻って緑
- 優先度: 低 — 誤った赤(文字は描かれている)
- 費用: 重 — XCUITest の木に一覧の上端を示す材料が無い(下の測定)

出典: 隠れるバーに `.hidden` を足した回のデバイス確認(2026-12-14・手元 iPhone 18 Pro(iOS 27.2)-01・E2EY-CMP の ios-xcuitest・run 20261213-161049Z-e8998490)
- 観測: 画面には「bars=hidden」が欠けずに描かれている(scene3 のスクリーンショット)のに、木の `#txt_bars_state` は `(16,160 100x8)`。切り抜きは文字の上端の帯だけになり、FM は「here - hidden」と読み・OCR は何も読めず `textMismatch` で ❌。同じ枠は MCP の XCUITest の木でも出る(`#row_h_10` の上端 y=168 がテキストの下端に接し、一覧の行が固定領域より上の y=24 からも申告される)。inapp-boost(2/2)と Android(1/1)の同じ行は注記 `a11y-frame-restored`(V8 `TouchOverhangFrameRestore`)が付いて緑。xcuitest の緑の2周には付かない
- 原因の観測: 一部 — 枠が削られる形は `TouchOverhangFrameRestore` の冒頭の形(Compose が一覧の上端を越えて申告された行のタッチ範囲でテキストの枠を削る)と同じ。戻さないのは、条件②の「行を切り抜くスクロール容器の上端」が XCUITest の木では画面全体の `scrollView (0,0 402x874)` しか取れず、テキストの下端 168 がその上端 0 より上にならないため(コードの読み・`TouchOverhangFrameRestore.swift:27-29`)。XCUITest の全体の木(interactiveOnly でない)にも一覧の上端を示す要素は無い(下の測定)
- 測定(2026-12-14・同じ台・MCP の XCUITest の全体の木・`expandBulk`): スクロールの容器は画面全体の `scrollView (0,0 402x874)` だけで、一覧(`LazyColumn`)の枠は出ない。一覧の上端より上へはみ出した行 `#row_h_37`〜`#row_h_39`(y 0〜166)がラベル無しで残り、`#row_h_40` は `(0,168 402x43)` と欠けた高さで出る。境目はラベルの有無・行の高さの欠けでしか推せない = 形の推測で判定の材料にしない(MN-108)
- 次の一手: XCUITest の木が一覧の枠を出すようになるか、ブリッジが一覧の上端を申告するまで据え置く(xcuitest モードには in-app の木が無い)
- 検証の所要(2026-12-14): 結果 JSON・レポートの絵の読みと MCP で XCUITest の全体の木を1回採る・約15分
- 関係: OI-422(同じ画面の xcuitest の上部バー)。戻す処理の元の形は E2EX-CMP の無限スクロール

### OI-583 実機 iPhone SE3(xcuitest モード)の CMP で、ダイアログを開いたまま `tap(scroll: .down)` が探索の払いでダイアログを閉じ、裏のタブを押して注記なしの ✅
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 木に材料なし
- 運用: 要注意 — xcuitest モードだけ(実機でも Simulator でも出る = OI-786。inapp-boost では断る)。払った後にダイアログが残っているかを確かめれば赤になる
- 優先度: 高 — 注記も無い誤った成功(xcuitest モードに限る)
- 費用: 重 — 見込み・不確か: xcuitest モードには in-app ブリッジの `modalScope` の申告が無く、関所の材料が木に無い。OI-197 は「xcuitest モードは警告だけの設計」で据え置き

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の phys F3(iPhone SE3 実機 00008110-000260242EEB801E・iOS 26.6.2・縦向き・E2E-CMP のダイアログ画面)
- 観測: DSL 2/2(`Phys7_ios.S0020`: `tap("#btn_show_dialog")` → `exist("#txt_dialog_title")` ✅ → `tap("#tab_about", scroll: .down, maxSwipes: 3)` ✅(events: actions=3・notes なし)→ `exist("#txt_about_marker")` ✅ = 情報の画面へ移った。`exist("#tab_about", scroll: .down, maxSwipes: 3)` も 1/1 ✅)。MCP 9/9(`ft_snapshot` で `確認`/`キャンセル`/`OK` だけの木を確かめてから `ft_batch tap "#tab_about" scroll: .down` → ok 約 2.9 秒・直後の木は情報の画面。`.up` の `tap "#btn_back"` も ok・ホームへ戻った。ダイアログを開いたまま裏のスイッチ `#sw_auto_dialog` を押すと `auto=off` ↔ `auto=on` が毎回切り替わった)。同じ端末の SwiftUI・RN・Flutter の同じ手は「nothing moved at all」で赤・ダイアログは残る(CMP だけが誤った成功)。横向きは `exist(scroll: .down)` が「nothing moved」で赤・ダイアログ残る(MCP 1/1・DSL 1/1)。続く `exist("#txt_dialog_title")` の失敗文は前の tap を「全く変えなかった」と帰属する誤り(撃った後の観測で直した = 2026-12-09。この形での再確認は未)
- 原因の観測: 観測済み(対照): 同じ SE3・同じシナリオを `--set iosMode=inapp-boost` で回すと(run の Modes: inapp-boost)`tap("#tab_about")` が「scroll search not started: nothing inside the open modal is reported as a scroll area … (nothing was swiped) — a modal view or popup layer at (71,295 232x96) is open」で払わずに赤。関所(replay r-oi487-modal-outside-scroll-start が守る直し)は in-app ブリッジのモーダルの申告を材料にするので、in-app の無い xcuitest モードの実機では立たない。xcuitest の木はダイアログの要素だけ(`確認`/`キャンセル`/`OK`)で、裏の対象は木に無い
- 関係: OI-786(同じ CMP のダイアログの形。Simulator の測定と、ボトムシートの形の直し = DR-331)
- 直し方: 原因を測る — xcuitest の木だけで言える材料(ダイアログだけの木で、探す対象が木に無いこと・前面の窓の申告)を、既存の SUT 全数で誤検知 0 まで確かめる。材料が無ければ、払った後に前面がダイアログから別の画面へ変わったことの注記(Android の `ScrollSearchVerdict.androidCoverGone` と同じ考え方)。docs/verification/overlay-search.md の「アプリのダイアログ × 縦 × iOS」に xcuitest モード・実機の行を足す
- 追記(2026-12-11・探索 r3 iultra F3 の所見を統合): 探索でない素の送り(`scrollDown()` / `scrollToBottom()`)も CMP のダイアログを閉じる(M1Ultra の Simulator・inapp-boost 4/4・xcuitest 6/6)。DR-311 で、閉じたことを注記 `modal-gone-after-scroll` で言うようにした(inapp-boost のモーダルの申告・Android の浮いた窓・xcuitest の木の alert とアクションシート。デバイスで確かめた: E2E-CMP の iOS inapp-boost で `scrollDown()` / `scrollToBottom()`・Android で `scrollDown()`・E2EX-iOS の xcuitest のアクションシートで `scrollDown()`)。xcuitest モードの CMP のダイアログは木に材料が無く、素の送りでも言えないまま = この項目と同じ穴

### OI-570 Flutter の iOS(inapp-boost)で、シートを開いたまま横向きにしてから選択肢を押すと、画面には出ている結果の文字が `textIs` の可視性検証で「見えない」と赤になる
- 状態: 再現済み
- 確認: 986cb4e20(2026-12-06)
- 属性: 木に材料なし
- 運用: 回避可 — 先に横向きにしてからシートを開けば通る(12/12)
- 優先度: 中 — 普通の書き方で誤った赤
- 費用: 重 — 見込み・不確か: 切り抜きの座標がずれる理由(回転前の枠か・座標の変換か)が未観測

出典: 探索的テスト(2026-12-06)の ilocal2 F1(手元 -04・-05・E2EX-Flutter・5/5。待ちを足しても同じ)
- 観測: `tap("#btn_open_sheet")` → `rotateTo(.landscape)` → `tap("#btn_sheet_opt_2")` → `select("#txt_sheet_result").textIs("sheet=opt2")` が「not visible: returned an empty element」と可視性検証の失敗(読めた文字は「100%」)。simctl の画面ではシートは閉じて文字が見える。MCP(XCUITest 経由)は緑
- 原因の観測: 可視性検証の切り抜き(`~/Library/Logs/fleetest/occlusion/occlusion-2026-12-06T14-05-34.263Z.png`)は文字の枠でなく下の「シートを開く」ボタンの下端を写している = 切り抜きの座標がずれている。ずれの理由は材料不足
- 測定(2026-12-07・-06・DSL 2/2・MCP 1): 横向きにした後の木の `#txt_sheet_result` は (16,134 78x20)、スクリーンショットの文字は y≈75〜89pt。木の枠は y だけ 62pt 下(縦向きの上端の安全領域と同じ量)= 回転前の座標のまま。`#btn_open_sheet`・一覧の容器も同じ量だけずれ、AppBar の要素は正しい。読み直し(`ft_snapshot`・前に `exist` を置く)でも直らず、縦横をもう一度往復すると直る。**in-app の木(DSL)と XCUITest の木(MCP)が同じずれた枠を返す** = Flutter が出す枠そのものが古い(シートで隠れていた間に回転を跨いだ要素)。切り抜きはその枠を切るので文字が写らない
- 次の一手: ツールの木には正しい枠の材料が無い(両方のブリッジが同じ値)。直すなら別の材料(画素で文字の位置を探す・回転の後に Flutter の意味木の更新を促す操作)が要る。費用: 重(材料から作る)
- 検証の所要(2026-12-07): 再現と枠の採取・約 10 分

### OI-558 実機 iPhone(xcuitest)の E2EX-CMP の「伸縮するヘッダ」で、`tap("#row_c_30", scroll: .down)` が縮んだヘッダの帯の裏に半分入った行の中心を押し、行が選ばれないのに ✅(7 回中 5 回)
- 状態: 再現済み
- 確認: e824be0f2(2026-12-04)
- 属性: 木に材料なし
- 運用: 要注意 — 操作の段は ✅(「the screen did not change」の警告つき)・続く検証の失敗文は事実と逆の覆いを言う
- 優先度: 中 — 誤った成功(7 回中 5 回)
- 費用: 重 — 見込み: 木に手前の帯の材料が無く、位置を戻す直しは10回中1回しか緑にならず、点の照会も使えないと測定済み

出典: 探索 2026-12-04 の r3-phys F5(貼り付く見出しのリストの赤の項目の追記から分けた。貼り付く見出しの形は直した)
- 観測: 実機 iPhone SE3(xcuitest)の E2EX-CMP の「伸縮するヘッダ」で `tap("#nav_collapse", scroll: .down)` → `tap("#row_c_30", scroll: .down)` が縮んだヘッダの裏に半分入った行の中心を押して ✅(警告「the screen did not change after this tap — it may have been swallowed …」・echo `collapse=none`)が **7 回中 5 回**(MCP の ft_batch 4/6・DSL 1/1。外れた 2 回は正しく `collapse=row_c_30`)。直後の木: 容器 `scrollView (0,0 375x667)`(画面全体)・縮んだヘッダの `#txt_collapse_header (16,122 123x28)`・`#txt_collapse_result (254,124 116x24)` の行のすぐ下に `#row_c_30 (0,130 375x56)`(中心 y=158)= 行の上半分がヘッダの帯と重なる位置で探索が止まり中心を押した。row_c_27・28 は label の無い button としてヘッダの裏(y=-28・27)に残る。ft_screenshot ではヘッダの帯(「大きな見出し」「collapse=none」の灰色の帯)が約 y=168pt まで画面を覆い、「行 C30」は帯の下に文字の下端がわずかに覗くだけ = 押したのはヘッダの帯。対照: 同じ手順は Android(Pixel 4a)の CMP・RN・View・Flutter で全部 `collapse=row_c_30`・iOS の CMP でも `#row_c_31`(中心 y=214)・`#row_c_40` / `#row_c_20` / `#row_c_25` / `#row_c_35` は正しい行 = 探索の止まり位置で行の中心がヘッダの帯に入る行(row_c_30)だけ。DSL の回: `tap` の注記は「the target's label is only 7 tall inside the 56-tall target … the tap may land on whatever is drawn there」・続く `textIs("collapse=row_c_30")` が「actual "collapse=none" … **(the target is covered by #row_c_30)**」= 検証の失敗文が「echo が行に覆われている」と事実と逆の覆いを言う(行がヘッダの帯の下に潜っている)。ツールが行の枠と帯の重なりを数えなかった理由(帯が木で別の要素として見えていないのか)は材料不足
- 関係: OI-170(塗り順の無い木で手前を言えない)
- 2026-12-04(SE3 実機・xcuitest・DSL 3 回): 1 回赤。`tap("#row_c_37")` の後に `collapse=none`(「did not change the screen」)。この回は空打ちの後に流れた行の戻し(`clippedBack`)も見出しの帯の送り(`pinned-band-drawn`)も動いていない = この形はどちらの直しの条件にも当たらない
- 原因を観測(2026-12-04・SE3 実機・xcuitest・DSL 10+10 回・trace `settle-after-find` と赤の回の押した後の木・絵): 直す前 10/10 赤。毎回、探索が丸ごと見える位置で行を見つけ(`found` 0,183〜241)、
  終端の空打ちの後の静止待ちの1周で 105〜170pt 上へ流れて(`movingPolls 1`)ヘッダの帯の裏で止まる。帯(Material3 の `LargeTopAppBar`・
  一覧は `contentPadding` で帯の裏まで描かれる)は木に要素として載らず、載るのは帯の中の文字(`#txt_collapse_header` / `#txt_collapse_result`)だけ。
  帯の裏の行は、木では枠 56 のまま切られずに申告され、文字の子も多くは 24pt のまま(潰れる・消えるのは 10 回中 2 回)= 手前に帯があることを木から言う材料が無い。
  さらに帯の高さは探索・戻しのドラッグに合わせて変わる: 文字を失った形で行を見つけた位置へ戻した回(`clippedBack -139`)は、指を下げる戻しで帯が広がり
  (`#txt_collapse_header` が `16,122 123x28` → `16,200 157x36`)、戻した行 `0,189` が再び帯の裏に入って赤 = 位置を戻す直しでは届かない
- 直しとの関係(2026-12-04): 空打ちの後に流れて帯の下に入った行の直し(文字の子が潰れた・消えた行も戻す = `SettleDriftClip.textLost`)は、この画面でも 10 回中 2 回動くが緑にはならない(直した後 1/10 緑)。
  塗り順の無い木で帯の文字の枠から手前を補う直しは入れない(fm-occlusion.md の規律・OI-170)
- 次の一手(2026-12-04 の精査(コードの読み)で訂正): 点の照会は使えない — XCUITest の `isHittable` は OI-216 で見出しの下の行にも true を返すと測定済み・`/hittable` の `hitPoint` も CMP は中心のまま(2026-12-04 実測・E2EY-CMP の A13)。残る道は、ランナーの生の AX で帯が要素として在るかの測定(`BridgeRouter+Snapshot.swift` は id の無い `other` を捨てている)か、OCR の門を「枠に重なる」へ広げる案(ユーザー判断)。それまでは据え置き
- 検証の所要(2026-12-04): SE3 実機 10 回・約 4 分(1 回約 25 秒)
- 生の AX の測定(2026-12-05・手元 Sim -06・xcuitest モード・縮めた後): 帯は id の無い要素として居る(`other (0,126 402x126)`・その中に `other (0,188 402x64)` 等。ランナーが捨てていた)が、一覧の容器 `other (0,126 402x714)` と枠が重なり、どちらが手前かは木の順でしか言えない(塗り順は無い)。帯の裏の行 `#row_c_22 (0,150 402x56)`・`#row_c_23 (0,206 402x56)` の `visibleFrame` は枠と同じ(可視域は祖先の切り取りで、兄弟の覆いを数えない)= **材料なしで据え置き**(手前を木の順・型で補わない = fm-occlusion.md)。検証の所要: 12/5 の生の AX の測定と同じ回

### OI-422 隠れた上部バーのボタンへの `tap(scroll: .up)` が xcuitest モードで割れる(RN は送らずに断る・SwiftUI と CMP は押せないまま ✅ がある)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 木に材料なし
- 運用: 要注意 — xcuitest モードで、隠れたバーのボタンは先に上端まで送ってバーが出たことを確かめてから押す(SwiftUI 3/8・CMP 8/8 は ✅ で押せていない)。CMP は inapp-boost も 5/8 赤。既定の inapp-boost の RN・SwiftUI・Flutter は通る(RN は文字サイズを `.extraLarge` 以上にすると ✅ で押せていない = 下の 11/30 の再発)
- 優先度: 中 — 既定でない xcuitest モードの誤った成功(後続の検証で赤)と、CMP の既定のモードの不安定な赤
- 費用: 重 — 見込み: 木の材料不足・各 SUT×モードの採取が要る。12/5 に見送り決定済み

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r3-im4 F1(と追記)・F2
- 観測(M4Max・各 8 本): clearAppData → launchApp → `tap(#nav_hide_bars, scroll:.down)` → `tap(#row_h_40, scroll:.down, maxSwipes:30)`(バーが隠れる)→ `tap(#btn_top_action, scroll:.up, maxSwipes:30)`。E2EY-RN: xcuitest 8/8 ❌「did not touch id=btn_top_action: the platform reports it cannot be hit at its position (something else is drawn over it) — nothing was touched」・そのステップに scroll-search の trace が無い = 1回も送っていない / inapp-boost 8/8 ✅。E2EY-iOS(SwiftUI): inapp-boost 7/8 緑・xcuitest 0/8(5 本は「#row_h_N が上に描かれている」等で断られ、3 本は ✅ なのに hide=row_h_40 のまま)。E2EY-CMP: inapp-boost 3/8 緑(5/8 は「cannot be hit」で赤)・xcuitest 0/8(8/8 が ✅ で押せていない・うち 7 本に「中心が #row_h_N に覆われている」の注記)。E2EY-Flutter は両モード 8/8 緑だが、xcuitest の tap の 7/8 に「中心が #row_h_NN に覆われ、そちらに当たったかも」の注記(実際は押せている = 誤った注記。inapp-boost は 0/8。既定のスイートの S0020 でも xcuitest 1/1)
- 原因(RN・観測): バーが隠れた後の XCUITest の `GET /snapshot` に `#bar_top_hiding`(0,84 402x56)・`#btn_top_action`(301,90 88x44)が残り(`#txt_bars_state` は bars=hidden)、simctl のスクリーンショットではバーは描かれていない = XCUITest の木が transform で外したバーを元の位置で返す。木に居るので探索が始まらず、撃つ段で当たらないと答えて断る(探索に入らない経路のコードは未読)。inapp-boost の RN はバーが木から外れるので探索に入る
- 材料不足: CMP の inapp-boost の赤 5/8(in-app の木も隠れたバーを残すと推測・木は未採取)・SwiftUI と CMP の xcuitest の ✅(OI-170 の「隠れた間の木は容器を落とすのに中のボタンを固定領域の下に残す」と同じ形の見込み)・Flutter の誤った注記(木の順で行がバーより手前に来ると推測・木は未採取)
- 次の一手: 各 SUT・各モードで、バーが隠れた状態の木(対象の枠・覆いと読まれた行の枠)とスクリーンショットを採り、「scroll: が付き、当たらないと答えた対象は送って探す」形が、送っても出ない覆いの下の要素と見分けられるかを確かめる(見分けられなければ材料なしのまま)
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 再発(4周目・版 cec0cba12・r4-im4 F1・XCUITest ブリッジ 321 の後): M4Max の同じ流れを SUT × モードごとに 9 本(8 本は hide=top_action まで・1 本はバーが隠れたことだけを確かめる)。E2EY-iOS: inapp-boost 9/9・xcuitest 1/9(4 本が「cannot be hit at its position (something else is drawn over it)」・4 本は ✅ なのに hide=row_h_40 のまま)/ E2EY-RN: inapp-boost 9/9・xcuitest 1/9(7 本が同じ断り・1 本が ✅ の後に赤)/ E2EY-CMP: inapp-boost 0/9(8 本が同じ断り・残る1本は bars=shown で赤)・xcuitest 1/9(✅ に「中心が #row_h_32/33 に覆われ」の注記・押せていない)/ E2EY-Flutter: 両モード 9/9。321 の3本目の引き当て(id もラベルも無い要素を型と枠で引く)は対象のボタンの当たり判定には効いていない様子(2026-11-29 深夜: 3本目は型の名前の写像が大文字小文字の違いで1つも一致せず、v323 まで一度も動いていなかった = この回の結果は3本目の無い形と同じ。v323 で測り直す)。木・`/hittable` の答えは採っていない
- 測定(2026-11-30 未明・手元 -07・E2EY-CMP の inapp-boost・`fleetest snapshot --json` と simctl のスクリーンショット): バーが隠れた後(`bars=hidden`)も in-app の木に `#btn_top_action`(285,140 101x48)が元の位置で残り、同じ位置に見えている `#txt_bars_state`(16,160)が重なる。絵にはバーもボタンも描かれていない。木に塗り順(z)は無い = どちらが手前かを木から言えない。既定のモードの赤(「当たらない」と断って送らない)は、貼り付く見出し(OI-216)と同じく覆いの下から送り出さない決定(DR-145)どおりで、赤になる側。xcuitest の誤った緑も同じく材料が無い。`#btn_top_action` は id を持つので、v323 で直した `/hittable` の3本目(id もラベルも無い要素)とは関係が無い。属性を「木に材料なし」だけへ(ブリッジが塗り順を送るようになったら見直す)
- 再発(2026-11-30 午後・6周目の iultra F1・M1Ultra -01〜-04・inapp-boost): E2EY-RN の A10 で `setTextSize(.extraLarge)` のとき(`.accessibility` も)、隠れた上部バーのボタンへの `tap("#btn_top_action", scroll: .up)` が送らずに ✅・押せていない(通算 20/20)。既定の文字・`.large` は 8/8 緑・横向き+extraLarge は 2/2 緑・SwiftUI は 8/8 緑。失敗時の木に `#bar_top_hiding`(0,95)・`#btn_top_action`(282,101)が居残り、注記は「a real touch … lands on another view」と言いつつ ✅(OI-172 の形)= inapp-boost の RN でも文字サイズしだいで出る

### OI-387 Android の Flutter で、木に残る覆い(非モーダルの常駐シート)の裏の行への検証が注記なしの ✅
- 状態: 再現済み
- 確認: c38ddf4f1(2026-11-26)
- 属性: 木に材料なし
- 運用: 要注意 — 覆いを開いたまま裏の行を検証しない(先に閉じる)
- 優先度: 中 — 既定の経路の誤った成功(注記なし)
- 費用: 重 — 見込み・不確か: 画素の材料と注記は入り、全体の回帰での誤検知 0 も確かめた(2026-11-26)。残りは警告を赤へ上げるかの決定

出典: 探索的テスト(2026-11-25・3周×7担当・`_work/explore-20261125/findings-r<周>-<担当>.md`)
- 観測: E2EY-Flutter の Android「引き伸ばせるシート」(sheet=half)で、裏の `#row_main_10` への `tap` がシートの行 `#queue_row_01` に当たって ✅(DSL 1/1・MCP 2/2×3担当)。注記は `occluder-naming-suppressed` だけで覆いの警告は無い。同じ画面の View・RN は「was not touched: its centre is covered by #queue_row_01」で断る。裏の行への `exist` / `textIs` も 12/12 注記なしの ✅(RN は `covered-by-front-element` 付き・View は赤)
- 原因(観測済み): 画面の 30 要素は全部 `renderer=virtual`・`renderHost=3`・`inOverlayWindow` なし。`OccluderNaming.mayName` の申告の枝(両方 virtual・同じ土台)で名指しを抑えた(DR-230)。**この画面では葉の行どうしの z の向きが実際の塗り順と一致していた**(対象 z=45 < シートの行 z=57)が、E2EX-Flutter の FAB の画面(DR-230 の元になった誤りの名指し)では逆だった = Flutter の木の z は画面によって合う・合わないがあり、木からは見分けられない。検証の注記の段(`stageCoveredByFront`)は `paintOrderIsReal` が前提で、Android の Flutter では素通り(DR-230 より前から)。Flutter のダイアログ・メニュー・ボトムシートは裏を木から外すので、この形は木に残る常駐シートだけ
- 処理(2026-11-25・要判断をおすすめの案で): tap の側は、名指しを止めた出口でも相手を名指さない注意を出すようにした(DR-230。DSL の緑の tap の注記 `TapTargetGeometry.unnamedCoverCaution`・失敗後の案内・MCP の注記)。残るのは検証の側: `stageCoveredByFront` は塗り順のある木が前提で、Android の Flutter の木は塗り順かどうかを見分けられない(木に材料なし)
- 測定(2026-11-25 夜・手元 Emu -01・E2EY-Flutter の Android・半分のシート): 裏の `#row_main_10` への `exist` は可視性検証の所要が 0ms(ボタンは V9 の足切りで画素を読まない = 検証の段に材料が届いていなかった)。**木の外の材料(画素)で手前を決められる**: 端末のスクリーンショットの `#row_main_10` の枠(1280×168)を OCR で読むと「キュー02」(重なるシートの行 `#queue_row_02` のラベル)、覆われていない `#row_main_06` の枠は「本文 06」(自分のラベル)
- 処理(2026-11-25 夜): 塗り順の分からない木では、検証の V3 で「対象の中心に重なるラベル付きの別の要素(祖先・子孫は除く)があれば、対象の枠を OCR で1回読み、自分の文字が読めず重なる要素のラベルが読めたら注記 `covered-by-front-element-read-on-screen`」を足した(**新しい検知なので警告から** = 合否は変えない。OCR の段が無効なら撃たない。どちらのラベルも読めなければ何も言わない)。同じ画面で注記が付くことを確認(ステップの説明にも文が出る)。**既存の資産の全数での誤検知の確かめは次の回帰で行う**(対象は塗り順の分からない木 = CMP・Flutter・SwiftUI の全 SUT)
- 確かめ(2026-11-26・b1b4e83 + 作業ツリー・手元 Emu -01): 同じ手順(半分のシート → 裏の `#row_main_10` へ `exist` と `tap`)を `fleetest run-file` で1本回し、`exist` に「描かれている文字は重なる別の要素のもの」の注記、`tap` に覆いの注意が出た = 記述どおり。残りは回帰での全数の確かめのまま
- 再発(2026-12-09・探索 r3 im4): iOS の形 — E2EY-Flutter(iOS・-01)で sheet=half のまま `exist("#row_main_30", scroll: .down)` が行をシートの裏 (0,734)(`#list_queue` は 0,524 402x350)で見つけて ✅、続く `select("#row_main_30").textIs("本文 30")` も ✅・どちらも注記なし(同じ位置の `#queue_row_03` の textIs も ✅)。同じ行への tap は「#queue_row_03 is drawn over it」で断る。1/1(run-20261209-062259-3e5a056d)。RN(-02)の同じ手順は探索が行をシートの上 (8,413) まで寄せてから ✅ = 正しい(Flutter だけ裏で止まる)
- 検証の所要(11/26): 台帳の読み 約5分 + 一時シナリオを書いて `run-file` で1本 約3分(実行 37 秒。`android` のプロファイルは4台の機械にまたがるが、1本なら手元の1台だけで回る)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): 材料(画素の OCR)は入っている。残りは全体の回帰での誤検知の確かめだけ
- 全体の回帰(2026-11-26 夕・489cb16・4 台・24 対象・1,189 本・全部緑。iOS は inapp-boost と Android): 注記 `covered-by-front-element-read-on-screen` は 0 件 = 塗り順の分からない全 SUT での誤検知の確かめが済んだ。警告を赤へ上げるかはユーザーの決定待ち
- 生の AX の測定(2026-12-05・手元 Sim -06・xcuitest モード・ランナーに一時的な生の木の書き出しを足して測った = E2EX-CMP のホーム・横向きのメニュー・伸縮するヘッダ、E2EY-CMP / E2EY-RN の入れ子、E2E-iOS のスクロール): ランナーが捨てていた id の無い `other` に、CMP でも一覧の容器が要素として居る(E2EX-CMP のホーム `other (0,126 402x714)`・横向きのメニューの台 `other (78,242 280x138)` と中の容器 `(78,250 280x122)`)。さらに **切られた子の `visibleFrame` は祖先の枠で切った可視域を返す**: `#nav_chips (0,798 402x48)` → `0,798 402x42`・`#opt_fruit_cherry (78,346 280x48)` → `78,346 280x26`・容器の外の行 `#nav_search (0,854 402x56)` は空(丸ごと切られた)。RN(`#card_4_00 (16,802 140x120)` → 高さ 56)・SwiftUI(`#row_08` → 高さ 3)も木の容器の縁と一致し、画面の縁で切れた分を除けば可視域が枠より小さいのは祖先に切られた所だけ(6 画面で反例なし)。**塗り順ではない**(伸縮するヘッダの帯の裏の行は全部見えると返す)
- 処理(2026-12-05・iOS ブリッジ 337): ランナーが `ElementInfo.visibleFrame` を送る(画面で切った枠と `BridgeCoordinateTapTarget.clipTolerance` を越えて違うときだけ・丸ごと切られたら大きさ 0・大きさ 0 の要素には送らない)。読み方は `FTCore.DeclaredVisibleFrame.lastResortTapRect` の1か所(DSL と MCP が共有): 容器の推測・覆いと当たり点の確かめ・薄い帯の断りを全部通した後、ref で中心を押す直前にだけ、中心が可視域の外なら可視域を撃つ。**推測や確かめより先に置く形はレビューで外した**(申告は兄弟の覆いを数えず、祖先の「枠」で切った形 = 切らない親からはみ出したバッジも切れて見える。先に置くと確かめを飛ばす・中心で確かめて断る・薄い帯で描かれた要素を断る、の3つが出た)。DSL の tap では描かれた覆いの OCR の確かめ(DR-233/234)の後で ref の代わりに座標で押す(上端の帯は避ける。**座標なので stale-ref の断りは効かない** = 容器の推測で見えている部分を押す分岐と同じ)。配線は holdSeconds: なしの tap・holdStart・MCP の ft_tap だけ(holdSeconds: 付きの tap・doubleTap・type の焦点のタップ・ドラッグの始点は中心)。**撮る木の所要は測っていない**(含める要素ごとに非公開の `visibleFrame` を KVC で読む。密な木で前後を測るのが残り)。申告が中心を外と言うのに推測が中と言う形(薄い帯・丸ごと切られた)は中心を押したまま(注記も無い = 材料はあるが、切らない親の形と見分けていない)。**探索の見切れの窓を申告の縁で詰める直しはレビューで外した**(送らない軸の縁・送っても変わらない祖先の切りで寄せ続ける。単体テストもデバイスの差も無かった)。丸ごと切られた(大きさ 0)の申告はまだ読まない。デバイス: 手元 Sim -06 の E2EX-CMP 横向きのホームで一覧を 56pt 引いて `#nav_snackbar (62,372 750x30)`(可視 `62,372 750x10`)を MCP の `ft_tap` で押す陽性対照 = 直しを外した版は画面が変わらず(1/1)・直した版は可視域 (437,377) を押して遷移(1/1)。DSL の同じ形(横向きの `tap("#nav_refresh")`・伸縮するヘッダの `tap("#row_c_34", scroll: .down)`)は直す前から緑(空打ちの後の整定で行が上へ流れる)= 差は出ない。**正例の SUT Store の住所の保存は手元にコンテナの実行環境が無く未確認**(閉じるのはそこで確かめてから)
- 検証の所要(2026-12-05): 生の木の測定(一時シナリオ 4 本 + CLI で 6 画面)約 40 分・実装と単体テスト約 40 分・陽性対照と対照の run 約 30 分
- xcuitest モードの全体の回帰(2026-11-26 夕・652aa2c・594 本): 注記は 1 件だけ、緑のシナリオ(E2EX-RN のナビゲーション S0010)で、詳細画面の「次へ」の遷移の直後の `select "#txt_detail_id"` に付いた(次の `textIs` には `stale-frame-text-visible` = 切り替え途中の古い絵を読んだ一時の形)。**赤へ上げるなら、絵が古いかの判定(`StaleFrameDetector`)と組んで、古い絵では言わない形にしてから**(このまま上げるとこの緑が赤になる)
- 処理(2026-11-26 夜・DR-235): Android の Flutter の debug / profile のビルドでは、アプリの VM サービスの塗り順(Android ブリッジ v154 の `POST /semanticsorder`)で手前を決めて、tap の注記と赤の案内が覆いを名指す。同じ手順の陽性対照(`E2EY-Flutter/scenarios/_disabled/91_半分のシートの裏の行の名指し.swift`)で、裏の `#row_main_10` への tap に「covered by #queue_row_02」、後続の赤に同じ名指しが出た(手元 Emu・1本)。MCP の `ft_tap` も同じ画面で「#queue_row_02 is drawn over the center of #row_main_10」と名指す(新しいプロセスで確かめた)。release のビルドは今のまま
- 処理(2026-11-26 夜・DR-235): 検証の側も、Android の debug / profile のビルドでは塗り順の答えで覆いが手前なら注記 `covered-by-front-element-from-semantics`(合否は変えない。ラベルの無い覆いでも言える)。一時シナリオで、裏の `#row_main_10` への `exist` にだけ付き、覆われていない `#row_main_06`・シートの行 `#queue_row_02` には付かないことを確かめた。Flutter の Android の3スイート 135 本で発火 0。残りは release のビルド(OCR の注記だけ)と、警告を赤へ上げるかの判断
- 2026-11-26(ユーザー決定「おすすめで」): 赤へは上げない。xcuitest の回帰の1件は、その回に古い絵の印(`stale-screenshot`)が立っていなかった = 既存の古い絵の判定では消せない形。上げるなら、遷移の途中の絵をその場で古いと言える材料を先に測る
- 原因を測って直した(2026-11-28・手元 Sim 8台・E2EX-RN・xcuitest): xcuitest の回帰の1件と同じ形(詳細の「次へ」の直後の `select "#txt_detail_id"`)は、今は 60 回中ほぼ毎回付いた。直後の木には新旧のページの同じ `#txt_detail_id` が並び、`select` は最初に一致した**古い実体**(id=2・(-105,132 370x17) = 画面の左へはみ出し)を対象にし、新しい実体(id=3・(16,132 370x17))の文字を覆いと読んでいた(読む瞬間の枠を一時的な足跡で測った)。撮り直し(8/8 同じ読み)・古い絵の判定(0/8 働かない)・「候補の側だけがはみ出し」の条件(8/8 付いたまま)では見分けられず外した。覆いの読み(`coverDrawnOver` = 検証の注記と撃つ前の断り DR-234 の両方)で、**同じ id・同じ大きさで、どちらかが画面の縁からはみ出した2つの実体**(`isTransitionTwin`)は覆いにしない(id の一致だけでは除かない = 使い回しの id の本物の覆いは画面の中なので今までどおり。単体テストの反例で固定): ナビゲーションは 8/8 緑で注記 0、貼り付く見出しの撃つ前の断りは 6/8 で残る。赤へ上げるかは、全体の回帰で誤検知を数え直してからユーザーの決定
- 残り(コードレビュー 11/28): 幾何だけで覆いを名指す経路(`OcclusionGeometry.overlayCovering`・`TapTargetGeometry` の名指し)は同じ遷移の2つの実体を除いていない(未測定 = 出る画面を見ていない)。`select` が遷移の途中で古い実体を選ぶこと自体は別の形(同じ id が2つ並ぶ間の解決)
- 検証の所要(11/28): 頻度の確かめ(60 回)約5分 + 3案を測って外す 約30分 + 読む瞬間の枠を測り原因を特定・テスト・変異・8台の確かめ 約40分
- 追記(探索 2026-12-04): (関連): r1-amax F5(DR-262 で直した)は Flutter の Android の畳んだシートの裏の行への `tap(scroll: .down)` の形。同型(探索 2026-12-04 の r3-phys の対象外の記録 = 材料の無い覆い): Android の Flutter(Pixel 4a)で半分のシートの裏に入った背面の `tap("#row_main_09")` が「中心が別の要素に覆われているかも」の注記付きで ✅・シートの `queue_row_02` を押した(`player=queue:queue_row_02`・1/1)

### OI-245 iOS の hideKeyboard が背景のタップで閉じられない複数行の欄では、続けて送る Enter が欄に改行を入れて値を変え、それでも閉じずに赤(E2EY-CMP の iOS の `#field_title`・6/6)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 木に材料なし
- 運用: 要注意 — Compose Multiplatform(と SwiftUI・xcuitest モードの Flutter)では欄の値が変わる(hideKeyboard を繰り返すたびに改行が増える)。SwiftUI の失敗文は「Enter の後に欄の値が変わった」と事実を言うが、Compose Multiplatform は木が焦点を出さないので言わない。複数行の欄では hideKeyboard を使わず、アプリの閉じるボタンを押す。inapp-boost モードの Flutter は直した(下の「直した」)
- 優先度: 中 — 赤になるが、テスト対象の画面の状態を変えてしまう
- 費用: 重 — 見込み: CMP・Flutter は1行か複数行かを申告せず、キーボード表示の測定でも見分けられない

出典: 59周目 iultra F1(M1Ultra の iPhone 18 Pro 6台・inapp-boost)。同じ画面の SwiftUI と Flutter の単一行の欄は背景のタップで閉じず Enter で閉じて ✅
- 経緯: 「焦点の欄の型が `textView` なら Enter を送らない」で直した(DR-185・0.22.1)が、iOS の Compose Multiplatform は1行の欄も `textView` で出すため、背景のタップで閉じず Enter で閉じる1行の欄(sut-ec-mobile の住所フォーム)で hideKeyboard が失敗する退行になり、取り消した
- 材料が無いこと: 木の型では1行と複数行を見分けられない(E2E-CMP の iOS の `#field_single`(singleLine)も `textView`)。枠の高さ・ラベルで決める形は推測になるので取らない
- 測った(11/16・E2E-CMP の iOS の `#field_single`・`#field_password`・`#field_multiline`): 型は XCUITest の木(MCP)でも in-app の木でも3つとも `textView`。焦点を持つ実体は3つとも Compose の `OverlayInputView` で、入力の特性(`UITextInputTraits` = リターンキーの種類・キーボードの種類)を持たない(in-app ブリッジに一時的に足した診断で確認)。打った文字を受ける UIKit の部品も無い = UIKit の側からは1行か複数行かを読めない(→ 12/5 の測り直しで「受け口は特性を持つ」と訂正)
- 測った(2026-11-25・手元 Sim・xcuitest モード・XCUITest ランナーに一時的な記録を足して、木の要素の本当のクラス名・基の型・特性(traits)・追加の属性の全部を記録): E2E-CMP の `#field_single`・`#field_password`・`#field_multiline` と E2EY-CMP の `#field_title` は全部 `AccessibilityElement`(基は `UIAccessibilityElement`)で、特性の値も同じ(焦点の有無で2つの値を行き来するだけ)。E2E-Flutter の `#field_single`・`#field_multiline` も同じく `TextInputSemanticsObject`・同じ特性の値(パスワードだけ型 50)。追加の属性は 5004 のクラス名だけ = XCUITest の側にも1行か複数行かの材料は無い
- 次の一手: Compose Multiplatform は直さない(下の 12/5 の測定どおり、動作の無い1行の欄と複数行の欄が同じ Default)。Compose が1行か複数行かを申告するようになったら見直す
- 探索 2026-11-25(`_work/explore-20261125/findings-r1-im4.md`・`findings-r2-im4.md`): 同じ形が他の SUT の複数行の欄にもある(E2E-iOS・E2E-Flutter・E2EX-iOS・E2EX-Flutter の `#field_multiline`。E2E-Flutter は 5/5)。E2EX-CMP の数字・パスワードの欄の赤は、SUT がこの2欄に `singleLine = true` を付けていない = Compose では複数行の欄(Enter が改行を入れる)で、欄の種類のせいではない(SUT 側。ui-contract-wave2.md:87-89 は複数行と書いていない)。E2E-CMP が緑なのは InputScreen.kt:54 が背景のタップで `clearFocus` するため。手の順は `executeIOSHideKeyboard`(StepExecutor+DirectActions.swift:966)・`closeKeyboardByTappingOutside`(:1130)で、Done を探して無かったことは文にも結果にも残らない。CMP と Flutter の木は焦点(`focused`)を出さないので、Enter が欄に改行を入れて値が変わっても失敗文に「値が変わった」が付かない(SwiftUI は付く。`focusedValueChanged` :1112)
- 棚卸し(2026-11-25 夜): 新しい材料なし(Compose・Flutter は1行か複数行かを申告しない。直さない)
- 材料の測定(2026-11-26・手元 Sim・xcuitest モード・スクリーンショット): キーボードの改行キーの表示は欄の動作を写すだけ。CMP の `#field_single`(検索の動作)= 🔍、`#field_password`(1行・動作なし)と `#field_multiline` = どちらも ↵。Flutter も `#field_single` = 🔍・`#field_multiline` = ↵(パスワードはキーボードが絵に写らない)。XCUITest ランナーは木からキーボードのキーを外す(`BridgeRouter+Snapshot.swift:173`)。→ 動作の無い1行の欄と複数行の欄を見分けられない = 材料なしのまま
- 再発(2026-12-09): r1 iultra — E2E-iOS の複数行の欄で縦へ回した後の `hideKeyboard()` が Enter を送って値を変え赤(1/1)。数字キーパッドの欄の `hideKeyboard()` 赤(E2EX・1/1)は 12/08 の所見どおり
- 再発(2026-12-09・探索 r2 phys): iPhone SE3(実機)・xcuitest・E2E-iOS の `#field_multiline` で `type("m9")` → `hideKeyboard()` ❌「tapping (117, 363) above the keyboard did not close it, and then sent Enter … the focused field's value changed after Enter」(1/1・run 20261208-195736)
- 再発(2026-12-10・探索 r1 imax): SwiftUI(E2E-iOS)の形 — 縦・`type("#field_multiline", "cd")` → `hideKeyboard()` ❌「tapping (25, 464) above the keyboard did not close it, and then sent Enter … the focused field's value changed after Enter (a newline was probably added to it …)」。M1Max -02・1/1。失敗文は欄の値を変えたことを言っている(OI-245 は E2EY-CMP の `#field_title` の形)
- 再発(2026-12-10・探索 r2 ilocal F3・im4): E2E-iOS(SwiftUI)の `#field_multiline`(textView)で `type("#field_multiline","m1")` → `hideKeyboard()` が Enter を送って改行を足し「the focused field's value changed after Enter …」で赤。手元 -01/-02 = 2/2(run 20261210-045807-1d4c071c の Ilocal2_Ops8.S0010)・M4Max 1/1。新しい材料: MCP の ft_hide_keyboard は同じ画面で「Enter was not sent — ft_type pressEnter: true may close it」と撃たずに断る(MCP は Enter へ進まない設計 = `hideKeyboardFallsBackToEnter` の違い。判定の割れでなく手段の違い)。所見の直し方「焦点の欄が textView なら Enter を送らない」は DR-185 で入れて取り消した形(CMP の1行の欄も textView)なので、そのまま採らない。SwiftUI(ネイティブの textView)だけを分ける材料が UIKit の受け口の特性(returnKeyType)から取れるかは、12/5 の Flutter の測り直しと同じ手順で確かめられる。E2E-Flutter の同じ欄は Enter を送らずに赤(12/5 の直しどおり)
- 検証の所要(11/26): 約6分
- 近縁(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r1-ilocal2・r3-ilocal2 F3): E2EX-CMP の iOS の1行の欄(`#field_second` が textView で出る)で `type` + `pressEnter()` の後の `hideKeyboard()` が「tapping (25, 462) above the keyboard did not close it, and then sent Enter …」で赤(1/1)。入力つきダイアログでも 8/8 赤で、Enter が欄に改行を入れて値を汚す。E2EX-Flutter の DSL と CMP の MCP では同じ背景のタップでダイアログごと閉じる(Flutter は後続の `tap("保存")` が 3/3 赤)
- 追記(探索 2026-12-04): 再発(探索 2026-12-04): r1-ilocal(E2E-Flutter の iOS の `#field_multiline` で type の後の `hideKeyboard()` が「tapping … above the keyboard did not close it, and then sent Enter … did not close it either」で赤・-01 1/1。E2E-iOS(SwiftUI)の `#field_multiline` で赤 + 「a newline was probably added」・-02 1/1。E2EY-CMP の A8 `#field_title` で同じ赤・-02 1/1 = 原形)・r1-phys(iPhone SE3 実機・xcuitest モードの E2E-iOS(SwiftUI)横向きで `type("#field_multiline","m1")` → `hideKeyboard()` が「tapping (125, 34) above the keyboard did not close it, and then sent Enter …」で赤・欄の値が "m1 " に変わった・1/1)。関連: 数字キーパッドの欄の Enter の直し(12/4)・入力バーの点の待ちの直し(12/4。入力バーが inputAccessoryView の画面の hideKeyboard)。
- 訂正(2026-12-04 の精査(コードの読み)): 上の「Compose / Flutter が申告するようになったら見直す」「材料なし」は Flutter では言い過ぎ — Flutter の受け口は `returnKeyType` を既に読んでいる(in-app)ので、Flutter の hideKeyboard の Enter を既定(↵)の欄では断る道がある。CMP は上の測定どおり「動作の無い1行」と複数行が同じ ↵ で分けられないが、コードのコメントと台帳が食い違っているので測り直す
- 測り直し(2026-12-05・手元 Sim iPhone 18 Pro・inapp-boost・in-app ブリッジの /pressEnter に一時的な記録を足して焦点の受け口の `returnKeyType` を読んだ。値は UIKit の enum の数値): E2E-Flutter は `#field_single`(TextInputAction.search)= 6(Search)・`#field_password`(動作の指定なし・1行。`FlutterSecureTextInputView`)= 9(Done)・`#field_multiline`(maxLines 3)= 0(Default)。Flutter SDK の EditableText は動作の指定が無いと1行 = `done`・複数行 = `newline` を選ぶ(editable_text.dart)= 1行で動作の無い欄は Default にならない。`#field_password` は pressEnter で閉じた・`#field_multiline` は pressEnter(XCUITest へ回る)で値が "m\n" になり閉じない。E2E-CMP は焦点の実体(first responder)が `OverlayInputView` だが、`isFirstResponder` の受け口は ComposeTextInputView で `UITextInputTraits` に適合し答える: `#field_single`(ImeAction.Search)= 6・`#field_password`(singleLine・動作なし)= 0・`#field_multiline` = 0。`#field_password` は pressEnter で閉じ、`#field_multiline` は改行が入って閉じない = **Compose は Default だけでは1行と複数行を分けられない**(11/16 の「特性を持たない」は first responder の方を見ていた)
- 直した(2026-12-05・Flutter だけ・inapp-boost モードだけ): in-app ブリッジの /pressEnter は焦点の Flutter の受け口のリターンキーが Default なら撃たずに理由 `return-key-inserts-line` の 409 で断る(`FTFocusedFlutterReturnKeyInsertsLine`・ブリッジ版 336)。ホストの pressEnter は従来どおり XCUITest の Enter へ回し(改行が入る = 人の Enter と同じ)、hideKeyboard だけは回さずに「Enter was not sent: the focused Flutter text field's return key is the default (↵), which inserts a new line in a multi-line field …」で失敗する(種別は付けない = 背景のタップは撃った。値が必ず変わるとは言わない)。XCUITest ブリッジの無い構成の pressEnter は「欄を叩け」でなく専用の文言で失敗する。E2E-Flutter の `#field_multiline` で値が "m" のまま失敗・`#field_password` は従来どおり Enter で閉じて ✅ を確かめた。xcuitest モード(in-app ブリッジが無い)は従来どおり。**現時点の制約(止めてしまう形)**: Flutter の1行の欄に `TextInputAction.newline` を明示した欄(Enter で閉じる)も Default なので断る(自前 SUT には無い)。受け口(FlutterTextInputView)の ivar・プロパティに複数行かを表すものは無く(Flutter.framework の otool -ov で確認。keyboardType は実測で全欄 0)、ブリッジから事実として読めない。`unspecified` / `none` の1行の欄も Default で断るが、こちらは Enter でも焦点を外さない(閉じない)ので値が変わるとは言えない
- 検証の所要(12/5): 測定(Flutter・CMP 各1回)と直した後の確かめ(Flutter 2回)で約25分
- 追記(2026-12-08・探索 r3 ilocal F2): 原形(E2EY-CMP の iOS の `#field_title`・inapp-boost・手元 -01〜-03・4/4)で、`type("#field_title", "x")` → `hideKeyboard()` ❌ の失敗文に「— the focused field's value changed after Enter …」が付かない(失敗時の要素一覧は `textView "タイトル" id=field_title value="x "` = 改行が入っている)= 運用の行の「失敗文は Enter の後に欄の値が変わったと事実を言う」は CMP では成り立たない。失敗の直後の in-app の `GET /snapshot` は keyboardFrame (0,573 402x301) なのに、どの要素にも `focused` が無い(`field_title` は `value: 'x\n'`)。`focusedValueChanged`(Sources/FTCore/StepExecutor+DirectActions.swift:1135-1136・1193-1201)は Enter の前の木の `focused == true` の要素を控えるので、控えが nil → 常に「変わっていない」。in-app の focused は `(node as? UIResponder)?.isFirstResponder`(InAppBridge/Sources/InAppSnapshot.swift:526)で、CMP の欄はアクセシビリティ要素なので立たない(11/25 の「CMP と Flutter の木は焦点を出さない」の再確認)。運用の行の言い方を CMP では値の変化を言えない形に直すか、Enter の前後で焦点の欄の代わりに同じ id の値を比べる
- 再発(2026-12-21・探索的テスト(2026-12-21・版 277728cb7・`_work/explore-20261221/`)の r2 pios・r2 im4・r2 iultra): 複数行の欄への `hideKeyboard` が閉じられず赤 — 実機 iPhone SE3 の DSL で inapp-boost・xcuitest とも 2/2、MCP の ft_hide_keyboard 4/4。M4Max・M1Ultra の Simulator でも同じ形

### OI-163 キーボードの下の欄への clearInput の時間切れ・タブの下の行への tap ほか
- 状態: 再現済み
- 確認: 4605aa35(2026-11-03)
- 属性: 木に材料なし・低頻度
- 運用: ①再実行で吸収 — 残るのは撃たずに断り続けて時間切れの赤(xcuitest 経路で 8 回中 1〜2 回・壊さない)。先に `hideKeyboard()` で閉じれば出ない ④回避可 — 既定の inapp-boost モードの DSL では出ない(xcuitest モードと MCP だけ) ⑥要注意 — 押されずに ok・後続で赤 ⑫再実行で吸収(run の制御) ⑯⑱合否に響かない(文言)
- 優先度: 中 — ⑥押されずに ok(後続で赤。11/7 は 0/6)
- 費用: 重 — 見込み: 小項目が多く材料なし・低頻度。④は押す前の OCR を絞った DR-233 を変える話

出典: `_work/explore-20261103c/findings-*.md`(8周目・11/3)。**重いもの**: ①iOS の CMP で、キーボードの下に隠れた欄への clearInput が、焦点のある別の欄を書き換える形(kbd F3)は 11/3 の直しで 16 回中 0 回。残るのは撃たずに断り続けて時間切れの赤(xcuitest 経路で 8 回中 1〜2 回・壊さない。11/7 は 0/12)④iOS の CMP の xcuitest モードと MCP で、タブの下に潜った行への tap がメディアのタブを押す(cover F4。試して取り消した直し: 「木の順で奥の操作できる要素が中心を含み、ヒットテストが当たらないと断言したら覆いとして送る」= E2EY-CMP の xcuitest で 8/8 赤のまま。送った後の木では行がタブから外れて見えるのに撃つとタブに当たる = 木の行の位置が描かれた位置とずれている疑い)。**その他**: ⑥Android の RN でタブの下の行を送って外してから押す tap が飲まれて ok(cover F3・慣性の疑い。11/7 は 0/6)⑫決定的に赤のシナリオだけで健全な端末が離脱する(run F1。別のデバイスでも落ちたシナリオの赤は数えない = `ScenarioFailureWitnesses`。各シナリオを1回ずつ回す初回の run で赤が多いと離脱する形が残る = 区別の材料が無い)⑯アプリが欄を空にした後の type に「the field already held」の事実と違う注記(kbd F4。11/7 は 0/7)⑱Flutter の iOS の secure 欄の後の hideKeyboard が「still shown」(land F4。11/7 は 0/10)
- ③は OI-170 へ(塗り順の無い木では中心を撃ち、後続の赤の文で直し方を言う = 11/5 の決定)
- 11/7: ④の XCUITest の木のタブの枠の高さの揺れ(24/42/48)は送った位置で決まる(同じ静止画面は同じ高さ)。タブの下端は最初の行の上端と一致し、描かれたタブは 48pt = 木に材料なし
- 棚卸し(2026-11-25 夜): 新しい材料なし(小項目ごとの材料は従来の記載のとおり)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): ④(CMP の xcuitest の木の行の位置のずれ)は重なりの無い所でも対象の枠を OCR で読むしかなく、押す前の OCR を絞った決定(11/10・DR-233)を変えることになる。

### OI-156 iOS のテキストの可視性検証が、SwiftUI・CMP・Flutter のボタンは縁で切れていてもタブバーの下でも読まずに緑にする
- 状態: 再現済み
- 確認: 0a67f89b(2026-11-04)
- 属性: 木に材料なし
- 運用: 回避不可(見逃し) — SwiftUI・CMP・Flutter のボタンがタブバーの下・縁で切れていても、テキストの可視性検証は緑にする(容器の縁・画面の端で切れている疑いがあれば注記 `edge-cut-label-not-checked` が付く)。押した後の結果を確かめれば、押せないことは赤にできる
- 優先度: 中 — ボタンの見えにくさの見逃し(回避不可)。押した後の確かめで補える
- 費用: 重 — 見込み: SwiftUI は描画層の測定が12/5に済んだが、DR-267 で近い案を外したばかり。CMP・Flutter も未

11/3 の7周目の探索(vis F2・F3)。Android と iOS の行(セル)は直した(`OcclusionEligibility.sameLabelTextDescendant` / `isLabelledRowWithoutText`)。UIKit と RN のボタンは、in-app ブリッジがタイトルとして描いている文字を申告する(`ElementInfo.drawnTitle`・iOS v308)ようにして直した(`OcclusionEligibility.drawsOwnTitle`)
- 残り(CMP は文字の子を持たないボタンだけ = 下の 11/26 の訂正): SwiftUI・CMP・Flutter のボタンは、描かれない説明文をラベルに持つアイコンのボタンと文字のボタンを木で見分ける材料が無い(描かれた文字を申告できない)
- 関連(2026-11-25 夜): 塗り順の分からない木で、対象の中心に重なるラベル付きの別の要素の文字が対象の枠に描かれていれば注記を付ける検知を足した(`covered-by-front-element-read-on-screen`・OI-387)。タブバーの項目が対象の中心に重なる形はこれで注記が付く見込み(未確認)。縁で切れた形は、文字のボタンかアイコンのボタンかを木からも画素からも決められない(据え置き)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): SwiftUI・Flutter はボタンの文字が絵として描かれているかを分ける材料が無い。CMP は iOS のアクセシビリティ要素が文字の子を分けて持つかを E2EY-CMP のボタンの画面で記録すれば分かる(未測定)
- 2026-11-26(記述の訂正): CMP の文字のボタンは同じ文字の子(`staticText`)を持つので、11/3 の `sameLabelTextDescendant`(V5)で子の枠を読む = 縁で切れた CMP のボタンは赤になる(実例: 11/26 の sut-ec-mobile の `#btn_save`(xcuitest)・11/22 の `#btn_logout`(inapp-boost)が notRendered の赤)。材料が無いのは文字の子を持たないボタン = SwiftUI・Flutter(11/26 の in-app のダンプで Flutter のボタンは子に文字が無くラベルが自分に畳まれる)と CMP のアイコンのボタン(描かれない説明文 = 読まないのが正しい)
- 検証の所要(11/26): コードと既存の観測の突き合わせ 約5分
- 測定(2026-12-05・iOS 27.2 の Simulator -07・in-app に一時的な層とAXの書き出しの口): **SwiftUI** は Text を1つずつ非公開の層 `…CGDrawingLayer` に描き、層の枠は文字の外接と一致する(E2EY-iOS の PIN の数字キー「1」: 層 7.67x20.33・システム書体 17pt で測った「1」7.5x20.29 / 隠れるバーの「並べ替え」: 層 63.67x20.33・測定 63.61x20.29)。アイコン(SF Symbols)は別の層 SwiftUI.ImageLayer(`#key_del` 18x15.3・`#fab_hiding` 14x14)で文字の層は無い。AX の `accessibilityAttributedLabel` の属性に書体(`.SFUI-Regular`・17pt)が載るが、**説明文に差し替えたラベル(「削除」「作成」)にも環境の書体が載る**ので書体だけでは見分けられない。traits もアイコンのボタンは 0x1(image を立てない)。**Flutter** は材料なし: AX の要素(`FlutterSemanticsObject`)の属性付きラベルに書体が無く、traits も文字のキーとアイコンのキー(`Icon(semanticLabel:)`・`tooltip` の FAB)で同じ 0x1、描画は Metal の1枚で層も無い(残る道は VM サービスのレンダーツリー = DR-235 の iOS 化)
- 2026-12-05: inapp-boost の SwiftUI のボタンを、ラベルの大きさに合う文字の層から推して申告し警告を付ける版を作り、陽性対照(E2EY-iOS の隠れるバーの `exist("行 H12")`)で警告が付くことは確かめたが、採用しなかった(DR-267)
- 検証の所要(12/5): 層と AX の書き出し・3 SUT の画面の測定 約40分 / 推しの版の陽性対照・撮影の所要・誤った赤の確かめ 約60分

### OI-434 Android で、半分のシートを開いたままの枠なしの払いがシートを畳むのに、注記なしの ✅(幅いっぱいの窓で押せる暗幕が木に無い形。ダイアログの形は注記するようにした)
- 状態: 再現済み
- 確認: cec0cba12(2026-11-29)
- 属性: 木に材料なし
- 運用: 要注意 — ダイアログ・シートを開いたまま枠なしで払わない(中を `scrollFrame:` で名指す)。払った後にダイアログ・シートが残っているかを確かめるシナリオなら赤になる
- 優先度: 中 — 注記なしで画面の状態を変える(後続の検証で赤)
- 費用: 重 — 見込み・不確か: 12/5 のブリッジ163で stateActions の注記を足したが、暗幕が木に無い形の材料は OI-170・172 と同系統で無い

出典: 探索的テスト(2026-11-29 の4周目・版 cec0cba12・`_work/explore-20261129/`)の r4-amax F2・r4-alocal F4
- 観測①(ダイアログ・r4-amax F2): M1Max emulator-5554 の E2E-Android「ダイアログ」で `#btn_show_dialog` の後の `scrollDown()`(✅・注記なし)→ `scrollUp()`(✅ +「nothing moved」)→ `exist("#txt_dialog_title")` が赤・木は `dialog=none`(OK もキャンセルも押されていない = 外側の操作で閉じた)(2/2。`scrollToBottom()` → `scrollToTop()` も 1/1)。E2E-CMP は scrollDown → scrollUp が 1/1 で同じ赤・scrollToBottom → scrollToTop は緑。MCP の `ft_swipe`(up・セレクタなし)1本でも View・CMP は閉じ、Flutter・RN は残る。Android の AlertDialog は窓の外のタッチの離しで閉じる(人の同じ払いでも閉じる)= SUT の性質が大きく、ツール側の論点は「前面にあったダイアログが消えた」を注記しないこと。始点が暗幕の上だったか・どちらの払いで閉じたかは未測定
- 観測②(半分のプレーヤーシート・r4-alocal F4): 手元 Emu-01 の E2EY-CMP で `#nav_player` → `#txt_mini_title`(sheet=half)→ `scrollDown` ×2 ✅ → `scrollUp`(✅・1.15s・注記なし)→ `exist("#txt_player_title")` が赤・失敗時の木は `sheet=collapsed`(4/4)。View・Flutter の同じ流れは緑(シートは半分のまま)。scrollUp の始点・その点の下の要素は見ていない。`scrollDown` ×2 の後の状態が畳みに効いた可能性もある(単独の scrollUp かは未確認)
- 関係: DR-249 の断りは木に全面の押せる暗幕があるときだけ。暗幕が木に無い形の材料の無さは OI-170・OI-172 と同じ系統
- 次の一手: 払いの始点とその点の下の要素を trace に残して採り、払いの前後の木で前面のダイアログ・シートの要素が消えた(状態の文字が変わった)ことを注記の材料にできるかを既存の SUT で確かめる
- 検証の所要: 項目ごとの時間は所見に無い(4周目 = 約55分の探索の中で測った)
- 測定と直し(2026-11-30 未明・手元 Emu・`fleetest snapshot` と dumpsys): ダイアログが前面のとき Android の木はダイアログの窓だけ(E2E-Android: 根 = 80,1274 1120x391)で、枠なしの上向きの払いの既定の始点(縦 0.7 = y 1999)は木の全要素を囲む矩形の外。dumpsys にも自分の `ty=APPLICATION` の窓が出る。注記の条件を木の幾何だけで決めた(`ScrollStartCover.startsOutsideFloatingWindow` = 囲む矩形が画面の幅に届かない・始点がその外・キーボードなし)。固定コーパスの Android 25 画面で当たるのはダイアログとメニューの2画面だけ(幅いっぱいの WebView の穴・キーボードで縮んだ窓は当たらない = `FloatingWindowSwipeStartTests`)。デバイス: E2E-Android と E2E-CMP のダイアログを開いたままの `scrollDown()` に「the swipe started outside the window in front …」が付き、普通のスクロール画面には付かない(各 1/1)。残りは半分のシート(観測②)= 窓が幅いっぱいで囲む矩形の材料にならない。属性を「木に材料なし」だけへ

- 追記(2026-12-05・ブリッジ 163): 枠なしの払いの始点が状態を変える操作(`stateActions`)を申告する要素の上なら注記するようにした(CMP のシートの取っ手・View のシートの面・Flutter の暗幕)。観測②(E2EY-CMP の半分のプレーヤーシートへの `scrollUp`)の始点(縦 0.3 = y 857)は申告する取っ手(568,2592)の上ではないので、この注記は付かない = 観測②は残る
- 再発(2026-12-07・探索 alocal F5): E2EX-CMP(-03)の縦のボトムシート(`ModalBottomSheet`・木は「シートを閉じる」clickable (0,1488 1280x1368)・ドラッグ ハンドル (592,1494)・`#txt_sheet_title` で、シートより上の暗幕の帯は木に無い)を開いたまま枠なしの `scrollUp` が DSL 1/1(`Alocal7_G.S0010`)・MCP 3/3 で注記なしの ✅(1222ms)・直後の木は `sheet=dismissed`・続く `exist("#txt_sheet_title")` が ❌(失敗文に前の払いでシートが消えた旨なし)。`scrollDown` は 1/1 でシートが残る。DR-249 の全面の暗幕の注記・`stateActions` の注記はどちらも始点 y=0.3×2856=857 = シートの上端 1428 より上の暗幕の帯に要素が無いので出ない(始点の座標は `androidDefaultSwipeStart` の比率から計算しただけ = 推測)。OI-434 の観測②(半分のプレーヤーシート)の「半分」でなく「モーダルのシート」の形で、同じ「暗幕が木に無い」材料なし。加えて aultra の対象外②: E2EX-CMP(Android・縦)の ModalBottomSheet を開いたまま MCP の `tap '#txt_screen_title' scroll: .up` が 3/3 でシートを閉じて裏を押し ok・注記なし。

### OI-555 Android の Flutter で折りたたみヘッダを縮め切った後、画面に描かれていない「フォロー」への `tap("#btn_follow", scroll: .up)` が送らずにその場を押して ✅(アプリはフォローを受け取る)。`exist("#btn_follow")` も ✅。同じ手順の RN・CMP は上へ送ってヘッダを出してから押す
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 木に材料なし
- 運用: 要注意 — 人には見えない・押せないボタンを押して緑。続く検証があれば赤にできる。`scroll: .up` を付けても送らない
- 優先度: 高 — 誤った成功(8/8)
- 費用: 重 — 見込み: 12/5 に見送り決定済み。可視の申告が Flutter の Android 埋め込みで無条件 true と精査済み

出典: 探索 2026-12-04 の r3-phys F2
- 観測: Pixel 3a・Pixel 4a(実機・ジェスチャナビ)・E2EY-Flutter の A11「折りたたみヘッダとタブ」(NestedScrollView + pinned SliverAppBar + FlexibleSpaceBar(CollapseMode.pin))・DSL 2/2(Pixel 3a)+ MCP の ft_batch 6/6(Pixel 3a 3・Pixel 4a 3)= 8/8: `tap("#nav_tab_header", scroll: .down)` → `tap("#post_30", scroll: .down)`(ヘッダが縮み切る・`header=collapsed`)→ `tap("#btn_follow", scroll: .up)` ✅ 1.0〜1.8 秒・送りの注記なし(DSL の注記は `semantics-order-unavailable` だけ)→ echo `tabhdr=follow`・`header=collapsed` のまま。送りなしの素の `tap("#btn_follow")` も ✅ 0.5 秒・`tabhdr=follow`。`exist("#btn_follow")` も ✅(46ms)。同じ画面の `#txt_profile_header` は「element not found」= 木から落ちている。adb の screencap(Pixel 3a・4a)では、タブの列の上(木の `#btn_follow` の枠 396,440 288x61)は**何も描かれていない空白**。木には `button "フォロー" id=btn_follow (396,440 288x61)` が残る(縦の容器 `scrollView (0,440 1080x1736)` の上端に重なる)。対照: 同じ手順を E2EY-RN・E2EY(CMP)の Android(Pixel 4a)で撃つと `tap("#btn_follow", scroll: .up)` は 6.5〜7.8 秒かけて上へ送り `header=expanded` になってから押す(各 1/1)
- 材料(SUT のソースで観測): `E2EYAppFlutter/lib/screens/tab_header_screen.dart:112〜131` は SliverAppBar(pinned)の FlexibleSpaceBar の background にフォローを置く = 縮み切ると FlexibleSpaceBar は中身を透明にするが、木(セマンティクス)には残り、当たり判定も生きている(echo が follow になる = 押されたことは観測済み)
- 未観測: ツールが「見えていない」を知る材料が木に在るか(Android の `visibleToUser` 等)。ブリッジが申告する欄
- 次の一手(2026-12-04 の精査(コードの読み)で訂正): 当初の「Android のブリッジが `isVisibleToUser`(または不透明度)を木へ載せる」は効かない — Flutter の Android 埋め込みは `setVisibleToUser(true)` を無条件に呼び、FlexibleSpaceBar は不透明度 0 でもセマンティクスを残すので、どちらにも出ない。残る道は OCR の門を広げる(描かれていないことを画素で読む。ユーザー判断)
- 2026-12-04: docs/framework-differences.md FD-5.1 の「残っている制約」へ1行足した

## 低頻度

### OI-412 iOS で、scrollTo が見切れの寄せを撃っても対象が容器の縁をはみ出したまま「found」で緑・続く tap の失敗文に寄せを撃った事実が出ない
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 低頻度
- 運用: 要注意 — scrollTo の直後の tap が覆い(容器の下のカルーセル・ミニプレーヤー)で断られたら、送り直してから押す
- 優先度: 中 — scrollTo の誤った成功だが、次の tap が赤にする
- 費用: 重 — 見込み・不確か: 4周目まで再発形が複数。後続の tap が赤にする。直しは複数箇所・全 SUT 確認で大きくなる見込み

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r1-iultra F3・r2-iultra F3・r3-iultra M1・F1(原因の測定と訂正)
- 観測: E2E-iOS(SwiftUI)のスクロール画面で `scrollTo("#row_20")` ✅ → `tap("#row_20")` が「the app's hit test says a touch at its position lands on #tag_02 … scroll the list before this step until the target is clear of it」で赤(M1Ultra -03 で 3/3・r2-iultra は -02 で 1/2)。E2EY-iOS の畳んだシートの `scrollTo("#row_main_30")` → tap が #txt_mini_title で断られた(r1-iultra -05/-06 で 2/2)。結果 JSON の scrollTo の trace は `reason=found / lastSend=clip-recovery-drag / swipes=4 / elementFrame=16,662.3 370x56 / container=16,270.3 370x395.3` = 対象の下端 718 が容器の下端 666 を 52pt はみ出したまま終えた
- 訂正(r3-iultra M1): 1・2周目の「SwiftUI だけ容器の内側へ寄せない(RN・CMP は寄せて緑)」は、XCUITest の指の合成が届かない台(M1Ultra の -02・-03・-04 = OI-413)で寄せのドラッグが空振りしたのを SwiftUI の差と取り違えていた。指の合成が効く -06 では同じ手順が 2/2 緑(寄せの注記なし)・素の座標ドラッグも 3/3 動く。-03 は素の状態の `swipePointToPoint` も一覧を動かさない(2/2)= 赤緑は台で決まり、表示の状態や SUT では決まらない。1周目の -05/-06 の赤は当時の指の合成の状態と未分離
- 原因(観測・コード): 寄せの分岐は発火する(`TapTargetGeometry.straddlingContainerEdge`・`TapTargetGeometry+TouchAdvisory.swift`。`straddleJump` = 52+12 = 64 > 床 60 → `StepExecutor+Actions.swift:880` 付近の `slowDrag(jump: 64)`。失敗した tap の actionMs 1241ms = 遅いドラッグ + 整定)。寄せの後に収まらなくても scrollTo は found で終え、緑の注記にも残らない。`straddleNote`「not fully inside — touched it where it is」は成功のときだけ載る(:1978)ので、失敗の文に寄せを撃った事実が出ず、続く PreTouch(`StepExecutor+PreTouch.swift:265`)のヒットテストの断りだけが出る
- 直す手: ①寄せを撃ったステップは失敗の文にも「寄せを撃った・収まらなかった」を事実として載せる(`straddleNote` を失敗の側へ渡す)②scrollTo が見切れの寄せの後も対象が容器の縁をはみ出したまま found で終えた回は注記を残す(合否は変えない = 新しい検知は警告から)
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 直し(2026-11-29・df848b2b8): 見切れの寄せの後も縁をはみ出していた回に、はみ出し量を scrollTo / tap(scroll:) の注記と、同じ対象への次の失敗文に載せる。単体テストと回帰(全マシン・xcuitest 込み)は緑。**この形のデバイスでの確かめはまだ**(確かめたら消す)
- デバイスでの確かめ(2026-11-29): 判定できない — 手元の -05・-07・-08 で 5回とも `scrollTo("#row_20")` の後に対象が容器に収まり(はみ出しが起きない)、新しい注記の出番が無かった。元の赤は M1Ultra の指の合成が届かない台(OI-413)で出ていた(`_work/explore-20261129/verify2/`)
- 再発(4周目・版 cec0cba12・r4-iultra F1): E2EY-RN の半分のシートで `scrollTo("#row_main_30")` ✅ → `tap("#row_main_30")` が「its centre is covered by #queue_row_00, and only 4 of the target is left uncovered … (nothing was touched)」で赤(M1Ultra -05・-06 で 2/2。E2EY-Flutter -04 も 1/1 で「#queue_row_03 is drawn over it」の赤・SwiftUI と CMP は各 1/1 緑)。scrollTo の trace は `reason=found / swipes=2 / contentEverMoved=false / elementFrame=8,587.3 386x48 / container=0,168 402x672`(容器は全面 = シートの覆いが容器に入らない)、tap の trace は `stage=keyboard-cover-lift outcome=retaken-still-covered / jump=73.3 / dragArea=0,168 402x402 / movedFrame=8,587.3 386x48 / cover=#queue_row_00 coverFrame=8,570 386x48` = 寄せを撃っても行が動かず覆いの外へ出せないまま断った(動かない理由は材料不足)。この項目の直し(注記の追加)は scrollTo の緑そのものを変えていない
- 確かめ直し(2026-11-29 夜・作業ツリー・M1Ultra の -02・-03・-04 へ `--runner M1Ultra`・E2E-iOS の inapp-boost・`scrollTo("#row_20")` → `tap("#row_20")`): 3/3 緑で対象が容器に収まり、はみ出しが起きない = 新しい注記の出番が無く判定できない(元の赤の台の指の合成が届かない状態 = OI-413 が今は出ていない)。4周目の E2EY-RN の再発は行が容器に収まったままシートの覆いの下にある別の形で、続く tap が覆いを名指して撃たずに断る(誤った成功にならない)。属性を「低頻度」へ移す(次の一手: OI-413 の台が出たときに同じ手順で注記を読む)。検証の所要: 約 8 分(揃え 3 分・3 台へ配って回す 5 分)(`_work/explore-20261129/verify6/`)
- 再発の形(2026-11-30・5周目の ilocal F1・版 9d0cc0598): E2EY-iOS の畳んだシートで、中心がグラバー・ミニプレーヤーの裏にある行への `tap(scroll: .down)` の探索が、容器の枠の中というだけで found にして送らずに止まり(row_main_09 は容器の縁まで 44pt 寄せただけ)、撃つ前の当たり判定が断って赤(8/8)。断りの文が `scroll:` を書いたステップにも「このステップの前に送れ」と従えない案内をしていた点は同じ日に直した(`hitTestRemedyStep`)。探索の found に当たり判定が入っていない点は残る
- 再発(2026-11-30 午後・6周目の ilocal F1 の追記): SwiftUI の E2EY-iOS の A9 で `scrollTo("#row_main_08")` が 0.12 秒で送らずに ✅ → 続く tap が赤(同じ画面の `tap(scroll:)` は 11/30 夜に `modalScope` の枠で見つかったにしない直しが入ったが、`scrollTo` は触る操作でないので対象外)

### OI-325 E2EY-RN の iOS(inapp-boost)で、行の長押し(`tap(hold: 1)` を XCUITest へ回した)が選択モードに入らないまま ✅(回帰の負荷の下で1回・単独では 3/3 緑)
- 状態: 再現済み
- 確認: 667a5a9 + 作業ツリー(2026-11-21)
- 属性: 低頻度
- 運用: 要注意 — 長押しの ✅ が効いていない。後の検証で赤になる
- 優先度: 中 — 誤った緑だが後続の検証で赤になる
- 費用: 重 — 見込み: 回帰負荷下で1回・単独3/3緑。反復20分でも未再現、負荷の再現環境が要る

出典: 回帰(`_work/regress-20261121/`・手元の Simulator -07)
- 観測: `選択モードで行を選んで削除できること.S0020` の `tap "#sel_row_05" (hold 1s)(fell back to XCUITest)` が ✅、続く `textIs "#txt_select_mode" == "mode=select"` が `actual "mode=normal"`。同じシナリオを単独で 3 回回すと緑。11/20 の回帰では緑
- 関係: XCUITest へ回した長押しからのドラッグが ✅ なのに効かない形(負荷の下。台帳から外した = DR-239)と同じ系統の可能性(推測)
- 次の一手: 回帰と同じ負荷の下(`--broadcast` で手元の全台)で反復し、出たときの XCUITest の press の所要と、アプリが受けた長押しの長さを採る
- 反復(2026-11-29 07:06〜07:26・M1Max の iOS 4台に `--broadcast`・`Scripts/soak.py`・`_work/soak-20261129-oi325c/`): 172 回中 0 回の赤(load1 は 9〜16)。出ないまま
- 検証の所要(2026-11-29): 反復 20 分(作業ツリーの準備と、SUT の成果物の写し忘れによる空回りの切り分けに別に約 30 分)
- 関係の補足(2026-11-29): 台帳から消した長押しからのドラッグの項目(ad5c7b11e で DR-239 により一括で外した)は、SUT の測る口 `#txt_touch_trace`(E2EXAppIOS の並べ替え画面)で「移動の事象が時間どおりにアプリへ届かない回にドラッグが始まらない」と観測していた。長押しの選択モードにも同じ測る口を E2EY-RN に足せば、赤の回に届いた押下の長さを読める

### OI-146 React Native の iOS の横向きで、寄せが収まりきらなかった回の次の画面の最初のタップが飲まれる
- 状態: 再現済み
- 確認: コミット未記録(2026-11-03)
- 属性: 低頻度
- 運用: 要注意 — 横向きの RN の iOS で遷移直後の最初のタップが飲まれる(注記は出る・後続で赤。4/8)。遷移の後に `exist` を挟んで避けられるかは未確認
- 優先度: 中 — 横向きの RN の iOS で 4/8 飲まれる(注記・後続で赤)
- 費用: 重 — 見込み: 11/4 は4/8だが11/7 は0/6(寄せが毎回収まり再現せず)で原因は未観測

E2E-RN の iOS(inapp-boost モード)を `orientation=landscape` で全台(8台)へ配ると、ホームの `tap("#nav_gesture")` の寄せが「not fully inside」(収まりきらない)になった2台だけで、遷移したジェスチャ画面の最初の `tap("#btn_tap_counter")` が飲まれた(`tap=1` / `tap=2`。どちらも in-app の合成タッチで「the screen looked the same when it settled」の注記付き = 誤った成功ではなく後の確かめで赤)。寄せが収まった6台では 0 件。寄せの払いの慣性・跳ね返りが残ったまま遷移し、最初のタッチが RN の応答者の切り替えに使われた疑い(未確認)。次に見るもの: 寄せの後に整定を待っているか・飲まれた回の木の動き
- 11/4: 手元の 8 台・横向きで 2 周とも 4/8
- 11/7: 再現せず 0/6(寄せが毎回収まった)

### OI-405 iOS Simulator で表示条件がアプリへ届かない事象が、907252fa2 の直しの後にも出る(xcuitest モードは検知の口が無く後続の確かめで赤)
- 状態: 再現済み
- 確認: 05f53a121(2026-11-27。907252fa2 = clearAppData で cfprefsd を起こし直さない直しを含む)
- 属性: 低頻度
- 運用: ①inapp-boost: 再実行で吸収 — `setAppearance` が「did not reach the app」で赤 → SpringBoard の起こし直し → 回し直しで緑 ②xcuitest モード(MCP の `ft_run_scenario` を含む): 要注意 — `setAppearance` は緑のまま。アプリの表示で外観を確かめるシナリオなら赤にできる。確かめないシナリオは light の画面のまま緑
- 優先度: 中 — 既定の inapp-boost は検知して赤にする。黙って誤るのは既定でない xcuitest モード(と MCP)だけで、外観を確かめるシナリオなら後続で赤
- 費用: 重 — 見込み: ②は xcuitest モードに読む口が無いのが仕様。原因(SpringBoard/cfprefsd)の測定が先

出典: 回帰 `_work/regress-full-xcuitest-20261127/` と、シナリオ作成の評価の作成時の最初の実行(11/22〜11/24c の dc_* / va_* / ip_va_* の 11 本・Flutter / CMP / iPad。`_work/scen-eval-*/logs/<proj>.jsonl`)
- 観測(回帰・版 05f53a121): E2E の「表示条件を切り替えられること.S0010」が4回赤。①M1Ultra の E2E-iOS・手元の E2E-RN(ios-inapp-boost)は `setAppearance .dark` が `did not reach the app within 5s: appearance: expected dark, the app reports light` で赤 → 回し直しで緑 ②M1Max の E2E-CMP・E2E-Flutter(ios-xcuitest)は `✅ setAppearance .dark — 0.31s` の後 `textIs "#txt_appearance" == "dark"` が `actual "light"`(10 秒)で最後まで赤(例: `TestProjects/E2E-CMP/reports/scenario-20261127-155212-223-…_S0010.md`)
- 観測(評価・直しの前 = 題の「直しの後にも出る」の根拠ではない): 作成時の `ft_run_scenario`(XCUITest)で、`setAppearance` / `setTextSize` が緑の後の確かめが `dark` → `light`・`UICTContentSizeCategoryXXXL` → `L`。どれも 907252fa2 より前。xcuitest モードで検知の口が無いことの例として残す
- 反対の材料: 翌 11/28 の回帰 5 回(ios-inapp-boost と android だけ)ではこのシナリオが 56 回中 0 回の赤。xcuitest モードは回していない(直しの後の xcuitest モードは 11/27 の2回とも赤で頻度が測れていないので、低頻度とはしない)
- 材料: アプリへ届いたかの確かめは `Sources/FTDSL/CommandsDisplay.swift` の `awaitDisplayReachedApp`(in-app ブリッジのアプリの申告を読む)で、xcuitest モードでは仕様で何もしない(読む口が無い)。`applyDisplaySetting` の読み返しは端末の設定の値で、アプリが受け取ったかは見ない
- 次の一手: ①直しの後にも届かない事象が出た回の SpringBoard / cfprefsd の状態を測る(907252fa2 の原因 = clearAppData の cfprefsd の起こし直しとは別の入口があるか)②xcuitest モードで反復して頻度を取る(11/27 の M1Max は2本とも赤・11/28 は未測定)。xcuitest モードに検知の口を足すか(アプリの申告を読む手段が要る)は、①②の後で決める
- 検証の所要(11/28): 評価のログ・回帰のレポート・確かめのコードの照合 約25分
- 再発(2026-11-30・5周目の ipadduo F2・版 9d0cc0598): iPhone Duo(iOS 27.2)-02 で `setTextSize(.extraLarge)` の直後の `setAppearance(.dark)` がアプリへ届かず赤(2 run で 4/4)。再キューの前の SpringBoard の起こし直し(25〜29 秒)は毎回効かない。同じ手順は Duo-01 では 1/1 で届いた = 台に固有の形。診断ファイルは run の diagnostics
- 測定(2026-11-30・M2Ultra の再起動の後): 元の台 iPhone Duo(iOS 27.2)-02 で同じ手順(`clearAppData → launchApp → setTextSize(.extraLarge) → setAppearance(.dark)` → 閉じて openURL)を
  単独 3/3・開閉と回転のシナリオの直後 2/2 = 計 0/5 で届いた(対照の Duo-01 も 1/1)。全マシンの回帰3回(xcuitest モード込み)で「表示条件を切り替えられること」は赤 0(xcuitest の 5 SUT × 3 回を含む)。
  届かなかった回の SpringBoard の記録には `Not push traits update to screen for new style 2, <_UIKeyboardInputScene …>` があったが、届いた回と突き合わせる材料は採れていない = 次に出たら届いた回の同じ行と比べる
- 検証の所要(11/30): 約25分(Duo の run 1回 約1分)
- 再発(2026-12-23 の探索・版 3437e6700): 手元の iPhone 18 Pro(iOS 27.3)で 1/24・1/20・1/26(シナリオ単位)

### OI-413 XCUITest の指の合成が届かなくなった台で、MCP の ft_tap が done・DSL の座標ドラッグが ✅ を返し、ツールは「frozen screen」の離脱でしか言わない(M1Ultra の Simulator)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 低頻度・環境側
- 運用: 要注意 — その台では操作が届かないまま緑になりうる。凍結の離脱が続く台は起こし直す
- 優先度: 中 — 届かなかった操作が緑(多くは後続の検証か凍結の検知で赤・再キューになる)
- 費用: 重 — 見込み: 届かない台が再現できず、操作直後に「届いていない」と言える材料が未採取(環境側)

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r3-iultra M1 の追加の観測と対照・r1-iultra F4・F2・r2-iultra F4
- 観測: M1Ultra(load1≈19・iPhone 18 Pro 6台が同居)の -03・-04 で、MCP の `ft_tap #nav_scroll` が「done」でも遷移せず、`ft_swipe up` も動かない(2台)。DSL の `swipePointToPoint(200,600→350, 1.0s)` が ✅(「fell back to XCUITest」)なのに `#txt_scroll_top` は `top=row_01` のまま(-03 で 2/2)。各 run の終わりに「Worker dropped out because of a frozen screen」で再キュー(-02・-03 の全 run)。同じ時刻の -06 は指の合成が届き、同じ座標ドラッグが 3/3 動いた
- 同じ機械の凍結(r1-iultra F4・3回): -01 で home → launchApp の後に `ft_screenshot` が単色・`ft_tap` が done でも画面不変 → 次の run で frozen の離脱(復帰 49 秒)/ -01 で前の run から 447 秒後の run の頭で frozen → revive 約 27 秒 / -02 で run の途中(60 秒同一フレーム)に frozen → backboardd で復帰・そのシナリオの結果を破棄して再実行(緑)
- 同じ台で割れた判定(関係は未分離): r1-iultra F2 で凍結の直前の -01 では畳んだシートの裏の tap が画面の文字の確かめで断られ、健全な -05/-06 では緑(畳んだシートのグラバーの下の行。2026-11-29 深夜に AX の当たり判定を聞き直して断るようにした)。r2-iultra F4 で -02・-04 の `appSwitcher` が注記なしの ✅ → `tapAppIcon` が「App icon not found」(SwiftUI 2/2・Flutter 1/1。MCP の `ft_navigate appSwitcher` は「SpringBoard reports no switcher over the app」。CMP・RN は緑)。M1Max では同じ手順が 14/14 緑(r3-imax)
- 材料不足: 指の合成が届かなくなる原因(負荷・台の状態)と、届かなかったことを操作の段で知る材料
- 次の一手: 届かない台で、XCUITest の合成の要求の答え・アプリに届いたタッチ(in-app ブリッジの記録)・凍結の検知の材料(同一フレームの時間)を同じ時刻で採り、「届いていない」を操作の直後に言える材料があるかを測る
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 測定(2026-11-30): 全マシンの回帰3回(xcuitest モード込み・M1Ultra は起動 130 時間超・同居 6〜8 台)で、M1Ultra の iOS Simulator の凍結による離脱は 0(今日の離脱は再起動前の手元の Android Emulator の2回だけ)。
  届かない台が出ないので、操作の直後に「届いていない」を言える材料は採れていない = 出たら次の一手のとおり同じ時刻で採る
- 検証の所要(11/30): ログの数え上げ 約5分

## 環境側
