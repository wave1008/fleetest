# 残件(未解決の不具合の候補)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 未解決の不具合の候補(探索・回帰・負荷テスト・仕様監査で見つかり、まだ直していないもの) | 未解決の不具合の候補を探す/足す/直したら消すとき | 直した項目の経緯(→ コミット)・設計判断の根拠(→ [maintainer-notes/](maintainer-notes/README.md))・仕様監査で「欠陥ではなかった」と確かめた項目(→ MN-106) |

未解決の項目だけを置く。いまの項目の多くは探索の周回(20分・10/29 から。経緯は MN-107)と回帰で観測したもので、各項目に観測した日付・範囲・回数を書く。「状態」の「推測」は、症状の経路をコードから推して特定したもの(デバイスで再現していない)。

直したら項目を消す(経緯はコミットに残す)。低頻度で優先度が低く誤った緑の恐れが無いものは、直していなくても消す(出たら新しく起こす = DR-239)。検証・再現を試したら本文に `- 検証の所要(<日付>): <何をして>・<時間>` を書き、次の見積もりに使う(消す項目の所要は docs/verification/judgment.md の「残件の検証の所要(目安)」の節へ)。新しい残件は同じ形(見出しの ID と題・状態・確認・属性・運用・優先度の5行・本文)で足し、属性の節へ置く。
各項目は属性の次に `- 運用:` を置き、直らないまま運用で回避できるかを書く(**回避可** = 書き方・環境で避けられる / **再実行で吸収** = 低率の赤 / **要注意** = 誤った緑。押した後に結果を確かめるシナリオなら赤にできる / **回避不可** = 運用では避けられない / **合否に響かない** = 文言・注記・表示・時間の損だけ)。小項目ごとに違うときは番号ごとに書く。その次に `- 優先度:` を置く(**高** = 黙って合否を誤るか、普通の書き方で避けられない赤 / **中** = 誤った緑だが後続で赤になるか、避けるのに知識が要る / **低** = 回避可・再実行で吸収・合否に響かない・MCP や特定の機械だけ)。

先頭の属性が「据え置き」の項目は [open-issues-deferred.md](open-issues-deferred.md) に置く(大きさの上限 = docs/README.md「大きさ」。属性の表はこのファイルの表が両方の項目を数える)。

## 目次

- 属性ごとの一覧
- 着手可
- 要測定
- 要判断
- 木に材料なし
- 低頻度
- 環境側

## 属性ごとの一覧

各項目に当てはまる属性を**全部**付ける(`- 属性:` の行に `・` 区切り)。**先頭は次の一手を決める属性**で、項目はその節に置く。下の表には属性ごとに該当する項目を全部載せる(同じ項目が複数の行に出る)。

| 属性 | 意味 | 件数 | 項目 |
|---|---|---|---|
| 着手可 | 原因を観測していて(MN-108)、次の手が決まっているもの | 2 | OI-545・OI-551 |
| 要測定 | 症状は観測したが原因は推測のもの。次の一手は原因を測ること(推測のまま直さない = MN-108) | 25 | OI-497・OI-498・OI-501・OI-502・OI-503・OI-505・OI-506・OI-507・OI-509・OI-526・OI-528・OI-529・OI-530・OI-532・OI-535・OI-536・OI-537・OI-539・OI-540・OI-552・OI-553・OI-554・OI-555・OI-556・OI-557 |
| 要判断 | 直し方の選択をユーザーが決めるもの | 0 |  |
| 木に材料なし | 木(スナップショット)に判定の材料が無く、ブリッジの申告など別の材料が要るもの | 27 | OI-156・OI-161・OI-163・OI-170・OI-200・OI-205・OI-211・OI-216・OI-238・OI-245・OI-279・OI-327・OI-386・OI-387・OI-408・OI-411・OI-422・OI-434・OI-444・OI-445・OI-448・OI-449・OI-483・OI-500・OI-504・OI-524・OI-542 |
| 低頻度 | たまにしか出ない(数十〜数百回に1回)か、しばらく再現していないもの。効果の判定や再現に多くの周回が要る | 20 | OI-146・OI-161・OI-163・OI-198・OI-269・OI-289・OI-320・OI-325・OI-378・OI-405・OI-406・OI-412・OI-413・OI-428・OI-430・OI-442・OI-446・OI-450・OI-501・OI-505 |
| 環境側 | OS・Simulator・GPU・マシンの側が原因と測定で分かった部分があるもの。ツールは検知と回復まで | 10 | OI-184・OI-198・OI-235・OI-315・OI-406・OI-413・OI-425・OI-450・OI-482・OI-506 |
| 据え置き | 直さないと決めたもの。症状が出たら見直す | 51 | OI-58・OI-140・OI-155・OI-161・OI-168・OI-170・OI-172・OI-181・OI-182・OI-186・OI-192・OI-193・OI-194・OI-195・OI-197・OI-200・OI-201・OI-202・OI-204・OI-205・OI-206・OI-207・OI-208・OI-209・OI-210・OI-211・OI-216・OI-219・OI-224・OI-225・OI-235・OI-253・OI-255・OI-256・OI-282・OI-291・OI-298・OI-315・OI-370・OI-379・OI-425・OI-427・OI-435・OI-441・OI-466・OI-474・OI-480・OI-481・OI-482・OI-484・OI-504 |

低頻度の項目は、手順のシナリオが分かるものを `Scripts/soak.py` で空いた機械に回し続けて出た回を貯める(対象の表は `Scripts/soak-targets.json`・使い方は docs/verification/operations.md)。各ステップの判定の分かれ目は結果 JSON の `trace`(docs/results-json.md)に残る。





## 着手可

### OI-545 iOS の `rotateTo` が、アプリが動いていない・前面にいない・登録済みのシステムアラートが横向きで押せない間に断られて赤になる(人はどの状態でも端末を回せる)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 着手可
- 運用: 回避可 — `launchApp()` / `tapAppIcon()` を先に置く・シナリオの冒頭の `rotateTo` の前に起動する。シナリオの冒頭に `rotateTo` を置くと、前のシナリオがアプリを止めて終わったかで合否が割れる(LPT の並び順で変わる)
- 優先度: 中 — 誤った失敗・順序依存(同じ書き方が前のシナリオの終わり方で赤になる)・iOS と Android で倒す向きが割れている

出典: 探索 2026-12-04 の r3-imax F1・F2
- 観測: iOS(M1Max・inapp-boost・DSL)・E2E-iOS・E2E-Flutter。①アプリが動いていない間(止めた後 3/3(SwiftUI 2・Flutter 1)・home の後 2/2・前のシナリオの止めた状態を引き継いだ冒頭 3/3): `terminateApp(); rotateTo(.portrait)` が「The driver returned an error (503): the target app (com.ftester.e2e.ios) is not running, so it cannot be driven …」・`home()` の後の `rotateTo(.portrait)` が「The app under test is not in the foreground … a person could not either」。冒頭が `condition { iosAlertHandler(…); rotateTo(.portrait); clearAppData() … }` のシナリオ(S0020・S0030・S0090)は、前の S0010 がアプリを止めて終わったため全部赤「the app com.ftester.e2e.ios is not running (it crashed or exited) … not relaunched here」(このシナリオはアプリを起こしていない・落ちてもいない = 「crashed or exited」は事実と違う)。対照: 同じ書き方でも前のシナリオがアプリを動かしたまま終わった run では全部緑。止めた後の `home()`・`appSwitcher()`・`setTextSize(.extraLarge)`・`setAppearance(.dark)` は緑(4/4)= アプリの不在で断られる端末の操作は回転だけ ②登録した `iosAlertHandler` が横向きで押せないアラートが出ている間は、`rotateTo(.portrait)`(押せるようになる唯一の手)が「None of the registered iosAlertHandler entries … matched a button on it」で赤(3/3・durationMs 約 6.9 秒・actionMs 0 = 回していない)。対照: 登録の無い同じ流れ(横でアラート → `rotateTo(.portrait)` → `tap("許可しない")`)は 1/1 緑・縦の同じ登録は緑
- 材料(コードで観測): ①の2つ目の文は `Sources/FTBridgeClient/AppAttachDriver.swift:111-115` の `appGoneMessage`(`refuseIfAppGone` が launchctl でアプリの不在を確かめて撃たずに投げる文)。`rotateTo` は `StepExecutor+DirectActions.swift:56-58` で `typeDriver ?? driver` の rotate を呼び、iOS は XCUITest ブリッジの付け直し(`AppAttachDriver`)を通るので、アプリの不在で回転ごと断られる。同 :59-66 の Android の分岐には「止めたまま回すこと自体は正しい = 断らない」とある ②`StepExecutor+Actions.swift:98` の `waitOutSystemUI` は「どのアクションも撃たない」として全アクションの前に置かれ、`rotateTo` の分岐(同 :125-128)はその後ろ。`StepExecutor+SystemUIWait.swift:35-56` は登録がある間 `isCovered` なら①(ロケータがアラートの中の要素に一致)か②(閉じる)でしか抜けず、`rotateTo` はロケータを持たないので期限で `SystemUIGate.failureMessage`(「一致しない」)を返す。横向きで②の押しが効かないのは 「横向きのシステムアラートのボタン」(12/4 に直した)(MN-66.6)の制約
- 次の一手: `rotateTo` を、アプリの不在・前面外・システムアラートの門から外す(端末の向きはアプリを触らない操作。Android と同じ)。外せない理由があるなら、失敗文を「前のシナリオがアプリを止めて終わった」と言い、「crashed or exited」と言わない。陽性対照は E2E-iOS の `terminateApp(); rotateTo(.portrait)`・`home(); rotateTo(.portrait)`・横向きの登録アラート + `rotateTo(.portrait)`(直しを外した版で赤を確かめる)。DR-260 付近の「起動し直さない」門の対象に回転が入っている経緯を先に読む
- 関係: 「横向きのシステムアラートのボタン」(12/4 に直した)
- 直しの経過(2026-12-04): 登録済みのシステムアラートの門から `rotateTo` を外した(横向きの権限アラートで縦へ戻せる)。アプリ不在・前面外の断りは据え置き: iOS の回転は `AppAttachDriver.rotate` → `ensureAttached` の activate で対象アプリを付け直し(`home()` の後に撃つと背面のアプリを黙って前面へ戻して ✅ になった = 34 周目)、ランナーの `handleRotate` も前面のアプリの窓を読むので、外すにはランナーの改修(ブリッジの版上げ)が要る。断りの文は「crashed or exited」と決めつけず「it was not launched in this scenario, or it crashed or exited」と言うようにした

### OI-551 入れ子(縦の一覧の中の横の棚)で、下端で見切れたカードを押す前に送る直し(88e2aea83)が、送り先に内側の横の棚(見切れて画面の下端に貼り付いた枠)を選んで「no-drag-area」で諦め、見えている細い帯の中心を押す(Flutter はその帯が丸ごとジェスチャの帯の中)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 着手可
- 運用: 合否に響かない — この回は緑(押した結果は正しかった)。Flutter はジェスチャの帯の中を押すが、帯の注記・断りが出ない
- 優先度: 低 — 直しが効かない形・押す点がジェスチャの帯の中(合否は緑)

出典: 探索 2026-12-04 の r3-aultra F2
- 観測: M1Ultra の Pixel 10 Pro(Android 17)-03(CMP)・-01(Flutter)・E2EY 入れ子スクロール(A1)・縦向き・DSL。CMP 5/5(同じ run の3段 + 別の run の `#card_9_00`・`#card_9_01` 各 1/1。全部 `no-drag-area`・容器 `0,2599 1280x185`)・Flutter 3/3(`#card_9_00` 2回・`#card_9_01` 1回。見えている 86px・`no-drag-area`・帯の中を押して ✅)・RN・View は探索が全体の見える位置で止まり出ない(各 1/1)。`tap("#nav_nested", scroll: .down)` → `tap("#card_9_00", scroll: .down)` ✅(探索は棚 9 を画面の下端で見切れた位置で止める)→ 注記「the target is cut off at the bottom edge of #list_nested — only 185 of its height is drawn (px); its visible centre was tapped, but … may have landed on that padding … Scroll it fully into view first」。CMP はさらに `scrollToRightEdge(scrollFrame: "#shelf_9")` の後の `tap("#card_9_14")`・`scrollToLeftEdge` の後の `tap("#card_9_00")` も同じ注記で送らずに押す。Flutter は `container: 0,2770 1280x86`・`targetFrame: 48,2770 420x86`・`jump: 286`・`no-drag-area` = 見えている 86px は全部 y ≥ 2760(続く `scrollToRightEdge(scrollFrame: "#shelf_9")` は「the swipe for the scroll lies inside the Android bottom gesture band (y >= 2760) … nothing was sent」で断った = 帯の境は 2760)。それでもカードの tap は帯の中の中心(y≈2813)へ撃って ✅・ジェスチャの帯の注記も付かない(同じ run の `#btn_bottom_b` は「touched the part of the element above the Android bottom gesture band」と言っている)
- 材料(trace・コードで観測): trace の stage `keyboard-cover-lift`: CMP は `container: 0,2599 1280x185`・`containerIsOwn: true`・`coverKind: bottom-edge-clip`・`coverFrame: 0,2599 1280x185`・`jump: 187`・`outcome: no-drag-area`(3段とも同じ)。この容器は見切れた `#shelf_9`(横の棚)自身の枠で、送りが要るのは外側の `#list_nested`(探索の trace の container `0,468 1280x2316`)。覆いの矩形が容器の全部なので、ドラッグを置く場所が無い。送り先は `StepExecutor+KeyboardCover.swift:161-163` の `ContainerGeometry.clippingContainer(of: current…)`(最も近い送れる祖先)、見切れの判定は `TapTargetGeometry.bottomEdgeClipLift` → `clippedAtContainerEdge`(注記の名指し = `#list_nested`)で、判定と送り先が別の容器を見ている。帯の注記が付かないのは `BottomGestureBandTap.tapY`(`Sources/FTCore/BottomGestureBandTap.swift:29-35`)が「要素が帯より上に出ていない = 寄せられない」ときは nil を返し、注記も断りも無いまま中心(帯の中)を押す作りのため
- 次の一手: ①見切れの送りは、見切れの原因の容器(注記が名指した `#list_nested`)を送る(判定と送り先で同じ容器を使う)。②送れないとき、帯の中の点を撃つ前に帯の注記・断りの規則(他の押す操作と同じ)を通す(`BottomGestureBandTap.tapY` が nil のときの扱い)。陽性対照は E2EY の入れ子の `#card_9_00` / `#card_9_01`(CMP 5/5・Flutter 3/3)
- 関係: 88e2aea83(下端の見切れは送ってから押す)の取りこぼし

## 要測定
- 直しの経過(2026-12-04): ①を直した(見切れの原因の容器を `TapTargetGeometry.bottomEdgeClip` が返し、送る先に同じ容器を使う)。②(送れないとき帯の中の点を撃つ前の注記・断り)は据え置き: 他の押す操作にも「要素が丸ごとジェスチャの帯の中」の注記・断りの規則が無く、新しい検知になる(入れるなら警告から)

### OI-497 Android(CMP)の横ページャの探索の失敗文が「払い戻した」「端に着いていない・maxSwipes を上げよ」と言うが、端のページ(page=4)のまま
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定
- 運用: 合否に響かない — 赤になる。失敗文の帰属だけ
- 優先度: 低 — 文言

出典: 探索 2026-12-03 の r1-aultra F2・r3-aultra(材料)
- 観測: E2EX-CMP の Android で page=2 から `withScrollRight(scrollFrame: "#pager_main") { tap("#btn_page_0", maxSwipes: 3) }` →「the content was still moving … raise maxSwipes」+「a reverse sweep of 2 slow drag(s) … so the screen is left at the swept-back position」・事実は page=4(DSL 6/6・MCP 1/1)。Flutter は「moved nothing … left where the search ended」と事実どおり
- 材料(コードで観測): 前半は最後の払いの 2px の揺れを「動いた」と数える `exhaustedWhileMoving`、後半は逆走査の各ドラッグ直後の木の署名が開始時と1度でも違えば「戻した」とする `reverseSweepMovedContent`(最終位置が開始に近づいたかは見ない)。trace の `contentEverMoved` は弾切れ側の `exhausted` が値を入れないので false(逆走査は真の門を通って撃たれている = trace だけの食い違い)
- 未観測: 署名が違った理由(2px の揺れの途中の木か、ドラッグの過渡か)。trace に払いごとの moved・逆向きのドラッグの動き量が無い
- 次の一手: trace に払いごと・逆向きのドラッグごとの動き量を残し、署名の差の出どころを測る
- 追記(探索 2026-12-04): 再発・文言の同じ部品(探索 2026-12-04): r2-phys(iPhone SE3 実機・xcuitest の E2EX-CMP で `withScrollRight(scrollFrame: "#pager_main") { tap("#btn_page_9") }`(無いページ)が赤は正しいが、失敗文「a reverse sweep of 8 slow drag(s) … back to where the search started, so the screen is left at the swept-back position」・事実は直後の ft_snapshot で page=4(右端のまま)・DSL 1/1)。実機の Flutter では `sweepNote`(`StepExecutor+ScrollSearch.swift:394〜`)が逆走査の上限(`reverseSweepMaxSwipes = 8`)で止めた回も「back to where the search started」と言う(失敗後 top=row_17 = 始点 row_01 に戻っていない)= OI-537 と同じ部品。次の一手の候補: OI-497 の次の一手に「上限で止めた回の文言」を足す。(探索 2026-12-04 の r3-aultra F1 から)失敗文の「back to where the search started」の分岐(`StepExecutor+ScrollSearch.swift:393-398`)が逆走査の本数の上限で止めた回・位置が始点に届いていない回も同じ文を言う形は 逆走査の「始点まで戻した」の文言の直し(12/4) へ分けた(OI-497 の端のページの形・trace の `contentEverMoved` の食い違いはこの項目に残す。E2EX-CMP の Android のページャでは始点側(page=0 → page=2 で止まる)でも同じ文)

### OI-498 Android の横向きで、「前面のウィンドウ(ダイアログかメニュー)の外から始めた」の注記が、ダイアログの無い画面で出る
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定
- 運用: 合否に響かない — 注記だけ
- 優先度: 低 — 注記

出典: 探索 2026-12-03 の r1-amax F3・r2-amax(DSL 2/2)
- 観測: E2EY-CMP の Android の「折りたたみヘッダとタブ」を横向きにして `scrollDown()` → 「ok (the swipe started outside the window in front (a dialog or menu smaller than the screen); …)」(MCP 3/3・DSL 2/2)。dumpsys の可視の窓は ScreenDecorOverlay・Taskbar・StatusBar とアプリの MainActivity。縦向き・View 版は出ない
- 未観測: 判定の入力(どの窓を「前面の窓」と読んだか)

### OI-501 iOS で、画面遷移の直後の最初の tap が、見えている要素を「外側のスクロール一覧に切り取られている」と断る(低率・trace なし)
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定・低頻度
- 運用: 再実行で吸収 — 低率の赤
- 優先度: 中 — 誤った赤で案内(`scroll: .right` を足せ)に従えない

出典: 探索 2026-12-03 の r2-imax F2・r3-imax F1・r3-ilocal2(手元 0/12)
- 観測: M1Max の E2EX-iOS「ステッパーと進捗」で遷移直後の最初の tap がステッパーの + を「外側のスクロール一覧に切り取られている」と断る(4/18)。E2EY-iOS「折りたたみヘッダとタブ」の `tap("#tab_likes")` も同じ文(2/41)。失敗のステップは約 165ms で trace が無く、探索も XCUITest への寄せも走っていない。手元(M2Ultra)では 0/12
- 未観測: 断った回の木(切り取る祖先の枠・対象の枠)
- 関係: c367cf38e(in-app の木でスクロール容器の枠を切り取る祖先の範囲に絞る・ブリッジ v327)の後に出た形
- 測る口(2026-12-04): 断りの文に、切り取っていると判定した外側の一覧の枠と対象の枠を添えた(`TapTargetGeometry.touchBlock`。「the outer scrolling list … at (x,y wxh), which clips it (the target is at (x,y wxh))」)
- 材料(2026-12-04・soak・M1Max の4台へ broadcast・144 回中5回 = 約 3.5%・-01 と -03 で出た): 5回とも同じ文「its centre is under the outer scrolling list other at (0,0 281x874), which clips it (the target is at (339,132 47x32))」。画面の幅は 402pt なので、全幅のはずの外側の一覧が幅 281 で読まれ、対象は最終の位置(右端)にある = 画面の切り替え(push)の途中の木で、切り取る祖先の枠がまだ動いている間に判定した形と見える。失敗のステップは遷移を起こした tap の次(#3)
- 未観測: 枠 281 の祖先が遷移のどの view か(遷移の容器か新しい画面の一覧か)・同じ読みの直後にもう一度読めば全幅になるか
- 次の一手: 同じ画面で遷移直後に木を 0.1 秒刻みで読み、切り取る祖先の枠の幅が 281 → 402 に動くこと(と所要)を観測する。観測できたら、切り取りの断りを「祖先の枠が画面の幅に揃っていない読み」では撃たずに読み直す形を検討する
- 追記(探索 2026-12-04): 再発なし(探索 2026-12-04): r1-imax で遷移直後の最初の操作 約 70 回(E2E-CMP・E2E-RN・E2E-Flutter・E2EX 4 SUT・E2EY 4 SUT)で 0 回。

### OI-502 横向きの CMP のメニューの最下項目への tap が ✅ なのに選ばれない(iPhone SE3 の実機。Android は直した)
- 状態: 再現済み
- 確認: 10559456b(2026-12-03)
- 属性: 要測定
- 運用: 要注意 — 選んだ後に値を確かめれば赤になる
- 優先度: 中 — 誤った緑

出典: 探索 2026-12-03 の r2-phys F2・r3-phys F1(材料)
- 観測: E2EX-CMP の横向きでメニューを開き最下項目 `#opt_fruit_cherry` を tap → ✅・`fruit=none`(SE3 の DSL 7/7 + scroll 付き 1/1)。縦向き・RN・Flutter・View は選べる。座標で押すと項目の上端 + 8pt より下は入力を受けない
- Android(Pixel 4a)の分は直した: 容器の枠が送られない内側の余白(8dp)を含み、見えている部分の中心がそこに落ちていた → 下端で見切れた対象は撃つ前に送る(DR-231 の追補・`Scripts/replay-cases/oi502-dropdown-bottom-item-padding.json`)
- iOS の材料(2026-12-03・SE3 の XCUITest の木・MCP): 木に容器もメニューの台も無く(全画面の `scrollView (0,0 667x375)` だけ)、`#opt_fruit_cherry` は `(16,328 280x47)` と画面の下端まで伸びるが、絵の台は y≈342pt で終わる(見えているのは上の約 14pt)。兄弟は 48pt = 縁に付いた背の低い行に見えず、送りの判定(`clippedAtContainerEdge`)に掛からない
- 未観測: DSL(inapp-boost)の in-app の木での枠と、ツールが撃った点
- 次の一手: SE3 の inapp-boost で同じ画面の in-app の木を読み、台か容器の縁が木にあるかを見る。無ければ属性を「木に材料なし」へ移す
- 所要(2026-12-03): Android の原因の観測(MCP で 4a・3a の木と絵を比べる)約 20 分・replay 3 周 約 2 分・SE3 の XCUITest の木と絵 約 3 分

### OI-503 実機の iOS で、合成タッチの注記「the screen looked the same」の画素の指紋が、画面の違いに関係なく run の中で同じ値
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定
- 運用: 合否に響かない — 注記だけ(直後の検証は緑)
- 優先度: 低 — 注記

出典: 探索 2026-12-03 の r1-phys F1
- 観測: iPhone SE3(inapp-boost)で、行の選択の表示が変わるステップも別の画面の入力欄の tap も、注記「the screen looked the same … (same as before)」の指紋が同じ値(実機の run 4本)。Simulator のレポートでは differs が 278 件ある
- 未観測: 実機で画素の指紋が何を撮っているか(撮れていない・黒い絵等)
- 関係: OI-225(実機の合成タッチの「同じに見えた」の誤り)

### OI-505 accessibility の文字サイズで、上の約 1/3 が見えている半分覆われた行を、CMP・Flutter の iOS が「覆われている」と断る
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定・低頻度
- 運用: 回避可 — 見えている部分が大きくなるよう送ってから押す
- 優先度: 低 — 誤った赤(1回ずつ)

出典: 探索 2026-12-03 の r2-ilocal2 F3
- 観測: E2EY-CMP・E2EY-Flutter の iOS の「半分覆われた行」で `setTextSize(.accessibility)` の後に `row_q_03`(上の約 24pt = 行の 1/3 が見えている)を「覆われている」と断る(各 1/1)。既定の文字サイズ・RN は通る
- 未観測: 断った判定(見えている部分の幅の下限か・覆いの枠か)

### OI-506 実機の iOS(SE3)でソフトウェアアップデートのシステムアラートが run をまたいで残り、back() が 422 で断られる
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定・環境側
- 運用: 回避可 — 台のアラートを手で閉じる
- 優先度: 低 — 実機の台の状態

出典: 探索 2026-12-03 の r1-phys F2
- 観測: SE3 で「ソフトウェアアップデート」のアラートが残ったまま run が始まり、tap 系は注記つきで通り back() だけ 422「a system alert is in front of the app」(2/2)。ボタンを押して消しても別のボタン名(あとでインストール / あとで通知)で再び出た。MCP の ft_snapshot の応答はアラートに触れず、ft_tap だけが断る
- 未観測: シナリオの開始前の掃除(ソフトウェアアップデートの保留を押す = executor.md)がこの台で何をしたか

### OI-507 探索の失敗文「element not found after N scroll(s)」の N が `maxSwipes:` を超える(容器を探し直す追加の払いも数に入る)
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定
- 運用: 合否に響かない — 文言だけ
- 優先度: 低 — 文言

出典: 探索 2026-12-03 の r2-im4 F1
- 観測: M4Max の E2EX-RN(シート表示中)の `tap("#btn_open_sheet", scroll: .down, maxSwipes: 2)` と E2EX-iOS の `tap("#item_veg_2", scroll: .down, maxSwipes: 2)` が「after 3 scroll(s)」(各 1/1)。探索の経過に「swipe inside the only scroll area: nothing moved」の追加の払いが入る。中身が動かずに打ち切った回は maxSwipes より少ない数(2)を言う
- 原因(推測): 数は結果 JSON の探索の経過の行数と一致して見える = 容器を切り替えた追加の払いも数えている。失敗文の組み立ては読んでいない
- 次の一手: 失敗文の数の出どころ(`StepExecutor+ScrollSearch.swift` の失敗文)を読み、追加の払いを数に入れるなら文言でそう言う
- 追記(探索 2026-12-04): 近縁(探索 2026-12-04): r2-aultra で探索の経過に同じ round 番号が2回並ぶ(「round 4 … round 4 …」)。N の出どころ(追加の払いを数えるか)と合わせて見る。

### OI-509 xcuitest モードの「貼り付く見出しのリスト」で、見出しの裏から出した行への tap が1回ずつ赤(iOS は「見出しの文字が見える」と断る・Flutter は押しても画面が変わらない)
- 状態: 再現済み
- 確認: fc21726d9 + 未コミットの直し(2026-12-03)
- 属性: 要測定
- 運用: 再実行で吸収 — 同じ版の単独の回し直しは 6/6 緑
- 優先度: 低 — 赤は正しく出る(誤った緑ではない)

出典: 全マシンの回帰(2026-12-03 08:11・`_work/explore-20261203/regress-final2.log`)。E2EX-iOS・E2EX-Flutter の `貼り付く見出しのリストを扱えること.S0010`(手元・xcuitest)
- 観測: E2EX-iOS は `tap("#row_s_B1")` が「where its frame is, the screen shows the text of #hdr_B ("セクション B") instead of its own … (nothing was touched)」で断った。E2EX-Flutter は `tap("#row_s_F3")` の後の `textIs` が `sticky=none`(「the preceding tap … did not change the screen at all」)。どちらも同じ回帰の1回目(07:25)は緑、手元で同じ版を単独で各3回回すと全部緑
- 材料不足: 撃つ時点の行と見出しの枠・画面の絵(行がまだ見出しの下を流れていたのか)を回帰のログからは分けられない。手元は回帰の間 load が高かった
- 次の一手: 次に出たら結果 JSON の trace(`cover-drawn-check` の `lines` と枠)と失敗時の絵で、撃つ時点に行が見出しの下にあったかを確かめる
- 追記(探索 2026-12-04): 同型(探索 2026-12-04 の r3-phys F5): 実機 iPhone SE3(xcuitest)の E2EX-CMP の「伸縮するヘッダ」で `tap("#nav_collapse", scroll: .down)` → `tap("#row_c_30", scroll: .down)` が縮んだヘッダの裏に半分入った行の中心を押して ✅(警告「the screen did not change after this tap — it may have been swallowed …」・echo `collapse=none`)が **7 回中 5 回**(MCP の ft_batch 4/6・DSL 1/1。外れた 2 回は正しく `collapse=row_c_30`)。直後の木: 容器 `scrollView (0,0 375x667)`(画面全体)・縮んだヘッダの `#txt_collapse_header (16,122 123x28)`・`#txt_collapse_result (254,124 116x24)` の行のすぐ下に `#row_c_30 (0,130 375x56)`(中心 y=158)= 行の上半分がヘッダの帯と重なる位置で探索が止まり中心を押した。row_c_27・28 は label の無い button としてヘッダの裏(y=-28・27)に残る。ft_screenshot ではヘッダの帯(「大きな見出し」「collapse=none」の灰色の帯)が約 y=168pt まで画面を覆い、「行 C30」は帯の下に文字の下端がわずかに覗くだけ = 押したのはヘッダの帯。対照: 同じ手順は Android(Pixel 4a)の CMP・RN・View・Flutter で全部 `collapse=row_c_30`・iOS の CMP でも `#row_c_31`(中心 y=214)・`#row_c_40` / `#row_c_20` / `#row_c_25` / `#row_c_35` は正しい行 = 探索の止まり位置で行の中心がヘッダの帯に入る行(row_c_30)だけ。DSL の回: `tap` の注記は「the target's label is only 7 tall inside the 56-tall target … the tap may land on whatever is drawn there」・続く `textIs("collapse=row_c_30")` が「actual "collapse=none" … **(the target is covered by #row_c_30)**」= 検証の失敗文が「echo が行に覆われている」と事実と逆の覆いを言う(行がヘッダの帯の下に潜っている)。この形は 5/7 のため低頻度を外した。関係: OI-557(下端で見切れた行)。ツールが行の枠と帯の重なりを数えなかった理由(帯が木で別の要素として見えていないのか)は材料不足

### OI-526 横向きの Android の Flutter の複数行の欄で、`pressEnter()` はキーイベントへ回って通るのに、直後のセレクタなしの `type("e")` が「no-input-focus」で赤になる(欄の入力接続は生きたまま)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 回避可 — セレクタを付けて `type("#field_multiline", …)` する・`hideKeyboard()` してから打つ
- 優先度: 低 — 誤った赤だが回避可(`pressEnter` と `type` の判断が割れる)

出典: 探索 2026-12-04 の r1-amax F1
- 観測: M1Max の Pixel 10 Pro(Android 17)-03(emulator-5558)・E2EX-Flutter「入力の種類」・横向き・DSL 2/2。`rotateTo(.landscape)` → `type("#field_multiline", "d", replace: true)`(注記「closed the keyboard — the field was not on the screen while it was up」)→ `pressEnter()`(注記「Enter was sent as a key event: the focused field is not in the accessibility tree …」= v159 の新経路)→ `type("e")` が `500 no-input-focus: nothing has input focus (2000ms waited; … ACTION_SET_TEXT accepted 0 times, the IME window is in front) … Close the keyboard (hideKeyboard), then type by selector`。対照: 同じ流れで `pressEnter(); hideKeyboard()` の後の `#txt_multiline_echo` は `lines=2`(キーイベントの Enter は欄に届き、欄は焦点と接続を持ったまま)
- 材料: 推測(セレクタなしの type は木の焦点の欄に ACTION_SET_TEXT を撃つ経路で、v159 で pressEnter にだけ入った「入力接続が生きていればキーイベントへ」(`InputInjector.liveConnectionOwnedBy`)が type には無い、という筋書き)
- 未観測: type 側のコード(読んでいない)
- 次の一手: type 側のコード(セレクタなしの経路)を読み、pressEnter と同じ「前面のアプリの入力接続が生きている」判断を使えるかを確かめる(使うなら pressEnter と同じ「キーイベントが欄に届くか」の材料の問題を踏む。pressEnter は v161 で Enter が改行になる欄を断るようにした)
- 関係: 9f01c69ec の取りこぼし。pressEnter の v161 の直しと同じ入口
- 直しの経過(2026-12-04): v161 で、木に欄が無い焦点の欄が Enter で改行になる欄(EditorInfo の複数行・アクション無し)なら、pressEnter もキーイベントへ回さず 409 `multi-line-not-in-tree` で止めるようにした(View の欄で改行が入らず焦点が移った形)。この形の pressEnter も赤になり、pressEnter と type の判断は揃った。残るのは「人はそのままキーボードで打てる(Flutter はキーイベントの Enter で改行が入った)のに両方が赤」の点

### OI-528 横向きの Android の Flutter で、容器の下端(画面の下端 = ジェスチャの帯)で切れた欄への `tap/type(…, scroll: .down)` の探索の払いがホームへ出る(アプリが背面へ)。失敗文は「アプリが前面に居なかった・launch して探し直せ」と言い、自分の払いが原因とは言わない
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 回避可 — `scroll:` を付けない(`type(…, replace: true)` は ok)。対象が「木にあって下端で数十 px だけ見えている」ときだけ
- 優先度: 高 — 誤った失敗・アプリの状態を変える(前面を離れる)・失敗文の対処に従っても同じ払いで再びホームへ出る

出典: 探索 2026-12-04 の r1-amax F4
- 観測: M1Max の Pixel 10 Pro(Android 17)-03・-01・E2EX-Flutter「入力の種類」・横向き。DSL 3/3(type 1・tap 1・type 1)・MCP の ft_batch 5/5。`rotateTo(.landscape)` → `type("#field_multiline", "d", replace: true, scroll: .down)` → 「element not found after 1 scroll(s) (the app was not in the foreground when the search stopped — com.google.android.apps.nexuslauncher was in front … bring the app back with launch and search again): id=field_multiline [search: round 0: (48,1239 2760x41)]」+「Another window is in front of the app: …NexusLauncherActivity」。直後の ft_status は foreground: no(ランチャー)。対照: `scroll:` 無しの同じ type は ok・縦向きは ok。CMP・RN・View の同じ画面・横向きは容器が 1208〜1232 で止まり ok・前面のまま。MCP で木に無い `#field_auto`・`#field_second` への `tap(scroll: .down)` は通常の払いで ok = ホームへ出るのは「木にあって下端で数十 px だけ見えている」対象のときだけ。E2EY-Flutter の 2px だけ見えるタイル `#stag_04` では出ない
- 材料(木・trace で観測): 木: scrollView が (0,783 2856x2073) で画面の下端 1280 まで伸び、`#field_multiline` は (48,1239 2760x41) = 下端の 41px だけ見えている(ジェスチャの帯の中)。trace(Amax1_Home.S0010 の scroll-search-end): `lastSend: leading-edge-nudge`・`swipes: 1`・`contentEverMoved: false`・`container: none` = 送ったのは縁の寄せ1回だけで、その後はアプリが居ない
- 未観測: 払いの始点の座標(trace に無い)。88e2aea83 の「下端の見切れた対象を送ってから押す」の寄せか、探索の通常の払いか未切り分け
- 次の一手: trace に払い(寄せを含む)の始点・終点を残し、ジェスチャの帯(タップで避けている帯 = 「touched the part of the element above the Android bottom gesture band」)に始点が落ちているか測る。落ちているなら、払いの始点を帯の外へ置く(タップにある判定を共有)。失敗文は、前面を離れたのが自分の払いの直後なら、そう言う
- 関係: 88e2aea83(下端の見切れは送ってから押す)

### OI-529 横向きの Android の Flutter で、畳んだ常駐シート(ミニプレーヤー)の裏に丸ごと入った行への `tap(…, scroll: .down)` が、送らずにシートの上を押して ✅ になる(何も選ばれない)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 要注意 — 注記「may have hit #txt_mini_title instead」付きの ✅。後続の検証が赤になり、失敗文は覆いを正しく名指す。シートを畳んだままの裏の行は `tap(scroll:)` で押せない
- 優先度: 高 — 誤った成功(DSL 2/2・MCP 6/6)・`scroll:` を付けているのに送らない

出典: 探索 2026-12-04 の r1-amax F5
- 観測: M1Max の Pixel 10 Pro(Android 17)-02・-03・E2EY-Flutter「引き伸ばせるシート」(A9)・横向き。DSL(Amax1_Sheet.S0010)`rotateTo(.landscape)` → `tap("#row_main_12", scroll: .down)` → ✅「resolved to #row_main_12 (button) / the target's centre is covered by #txt_mini_title, so this may have hit #txt_mini_title instead / touched the part of the element above the Android bottom gesture band」→ `#txt_player_result` は `player=none`(sheet=collapsed のまま)。対照: 縦向きの `#row_main_20` は ok で `player=main:…`(MCP 2/2)・CMP・RN・View の同じ画面・横向きの `#row_main_12` は ok で選ばれる(各 1/1。一覧の容器がシートの上で止まる)
- 材料(木で観測): 背面の一覧の scrollView (0,492 2856x788) は画面の下端まで・`#row_main_12` (0,1113 2856x167)・`#mini_player` / `#list_queue` (0,1088 2856x192) が手前 = 行の見えている範囲は全部シートの下。帯を避けて上へずらした点もシートの中
- 未観測: 探索が round 0 で「見つけた」とした理由・覆いの寄せ・断りの入口を通ったか(コードは読んでいない)
- 次の一手: trace(modal 関所・寄せの足跡)を採り、覆いの判定が注記だけで撃った経路を特定する。直すなら、覆いが木にあり `scroll:` が付いているとき、行をシートの上へ送ってから押す(見切れの寄せと同じ扱い)・送れなければ撃たずに断る
- 関係: OI-387(Flutter の常駐シートの裏の行の検証が注記なしの ✅)の tap 版・88e2aea83

### OI-530 背面を操作できる SwiftUI のシート(`.presentationBackgroundInteraction(.enabled)`)を畳んだ画面で、背面の一覧の下の行への `tap(…, scroll: .down)` をモーダルの関所が払わずに断る(閉じられないシートなので対処文にも従えない)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 回避不可 — 背面の一覧の下の行を `scroll:` で押せない(`scrollFrame:` を付けても関所は掛かる)。畳んだシートでは背面の行が見えているときだけ押せる
- 優先度: 高 — 誤った失敗(4/4)・普通の書き方・対処文(閉じよ)に従えない

出典: 探索 2026-12-04 の r1-iultra F4
- 観測: M1Ultra -02・-03・E2EY-iOS(SwiftUI)の「引き伸ばせるシート」A9(`.sheet` + `.presentationDetents([.height(64), .medium, …])` + `.presentationBackgroundInteraction(.enabled)` + `.interactiveDismissDisabled()`)・inapp-boost・DSL。`launchApp()` → `tap("#nav_player", scroll: .down)` → `tap("#row_main_33", scroll: .down)`(sheet=collapsed のまま)が 3/3 で 0.65〜0.71 秒の赤(+ `setTextSize(.accessibility)` の後でも 1/1)。失敗文「element not found: id=row_main_33 — scroll search not started: the scroll areas on the screen ((0,163 402x711)) are outside the open modal's frame … a modal view or popup layer at (28,790 346x55) is open and left 1 element group(s) out of the tree (UIDimmingView …); if the target is behind it, close the modal first」。対照: 同じ画面の CMP(BottomSheetScaffold)は背面の一覧を送って緑。E2EY-RN・E2EY-Flutter・E2EY-CMP の同じ手順も緑(modal-gate の trace なし)。同じシートを半分(sheet=half)にした後の `tap("#row_main_30", scroll: .down)` は緑(modal-gate: frames=8,415 386x451・scrollables=背面 + シートの中・refused=false)= 関所の答えは「シートの中に送れる容器が1つあるか」で決まり、背面を送れるかとは関係しない
- 材料(trace・コードで観測): trace の modal-gate: dropped=1(UIDimmingView のみ)・frames=28,790.9 346x55.1・scrollables=0,163.3 402x710.7(背面の一覧)・refused=true。`StepExecutor+ScrollSearch.swift:1602-1616` の関所は申告された容器がモーダルの枠(畳んだシート)に収まるかだけを見る(`ScrollSearchVerdict.swift:44-48`)
- 未観測: 「外した要素が暗幕だけで背面の要素が木に残っている」ことを関所の判定に使ってよいか(反例: 背面を操作できないダイアログでも暗幕だけが外れる形)。実アプリのコーパスでの前後の発火
- 次の一手: 関所の判定に使える形の材料(外した要素の件数・背面の容器が木に残っているか・暗幕の外した理由)で、「背面を操作できるシート」と「背面を操作できないダイアログ」を既存の SUT(E2E-iOS のアラート・E2EX の Menu・E2EY のシート)で見分けられるかを全数で確かめる(MN-108・DR-3。名前の一致 UIDimmingView で決めない)。見分けられなければ判定にしない・文言を「閉じよ」から外す案へ
- 関係: cc0a59e70(探索の始めのモーダルの関所)・1fea98020 の重点③・DR-258(シートの材料)・「画面の下へはみ出すメニューの枠」(12/4 に直した)(同じ関所の別の形)

### OI-532 RN の iOS で入力つきダイアログ(react-native-paper の Dialog・キーボードが出ている)を開いたままの裏への `tap(sel, scroll: .down)` が、1〜2回払ってダイアログを閉じ、裏のボタンを押して注記なしの ✅ になる
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 要注意 — ダイアログを開いたまま裏へ `tap(scroll:)` すると、ダイアログが閉じて裏が押される。押した後に結果を確かめれば赤になる。先にダイアログを閉じる
- 優先度: 高 — 注記なしの誤った成功(6/6)・1fea98020 が止めた形そのもの

出典: 探索 2026-12-04 の r2-im4 F4
- 観測: M4Max -01・-02・E2EX-RN「ダイアログ」の `#btn_prompt`(契約: react-native-paper の Dialog + TextInput)・inapp-boost・DSL。`launchApp(); tap("#nav_dialogs", scroll: .down); tap("#btn_prompt"); tap("#btn_fullscreen", scroll: .down); exist("#txt_fullscreen_title")` が 6/6(-02 で 3/3・-01 で 3/3)で ✅ 1.66〜2.15 秒(「activate did not fire -> synthetic touch … / fell back to XCUITest」)・続く exist も ✅ = 裏の「全画面」が押された。別の手順(1回): `type("#field_prompt", "abc")` の後の `tap("#btn_alert", scroll: .down)` が「nothing moved while the soft keyboard covered the scroll area, so the search closed the keyboard by resigning the focused React Native text input … and started over」の後に裏のアラートを押して ✅。対照: 同じ手順の SwiftUI は門で赤・Flutter は 「キーボードを閉じるタップの後の画面の変化」(12/4 に直した) の形・CMP は門で赤
- 材料(trace で観測): trace(Im4r2_Q.P001): `scroll-search-end: container=none, contentEverMoved=true, lastSend=swipe, swipes=2, reason=found, elementFrame=16,288 370x44` = 枠の無い払いを2回払った後に裏のボタンが木に現れた。modal-gate / modal-watch の足跡は無い = 探索の始めにモーダルの申告が無かったと読める
- 未観測: ダイアログを閉じたのが払いのどちらか・幕への接触か(trace に払いごとの座標・前後の木が無い)
- 次の一手: 払いごとの始点・終点と、払いの前後で消えた要素(ダイアログの中身)を trace に残して、閉じた手を特定する。直すなら、払いの後にダイアログの中身が消えて裏の要素が戻ったら押さずに赤にする(「キーボードを閉じるタップの後の画面の変化」(12/4 に直した) の形と同じ出口で、消えた要素の件数で決める)
- 関係: 1fea98020 の取りこぼし(申告の無いモーダル)
- 直しの経過(2026-12-04): Flutter の同型(「キーボードを閉じるタップの後の画面の変化」(12/4 に直した))は、探索の「キーボードを閉じるタップ」の後にキーボードの上の要素が消えたら止める直しで塞いだ(iOS)。RN の形がその経路(キーボードを閉じる段)を通るかは未観測 —— 本文の1つ目の形(枠なしの払いの組・trace にキーボードを閉じる段が無い)は別の経路で、この直しでは塞がらない。次の一手: RN の形の trace にキーボードを閉じる段があるかを見る

### OI-535 RN の iOS の折りたたみヘッダで、`textIs` の可視性検証の失敗文が、画面に無い英文を「そこに描かれている文字」と言う(FM の転写の作話の疑い)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 合否に響かない — 赤自体は見出しが描かれていないので正しい。観測値の文が事実と違う
- 優先度: 低 — 文言(事実と違う観測値)

出典: 探索 2026-12-04 の r2-ilocal F3(後半)・r3-ilocal(材料)
- 観測: 手元 -02・E2EY-RN の A11 折りたたみヘッダとタブ(メディアのタブで `#media_30` を押した後・header=collapsed)・inapp-boost・DSL 2/2(決定的)。`textIs("#txt_profile_header", "プロフィール見出し")` が「text visibility check failed (on screen): … [textMismatch] the text drawn there reads "100% of the time, you'll be able to get a refund", not the expected text」。切り抜き画像(`~/Library/Logs/fleetest/occlusion/occlusion-2026-12-03T20-32-45.556Z.png`・20-44-58.635Z.png)は日本語の題「折りたたみヘッダとタブ」の上半分だけで、英文はどこにも無い
- 材料(結果 JSON で観測): step 15 は `guardMs: 4525〜4590`・`ocrMs: 699`・notes `first-frame-pending` / `first-frame-timeout`・`fm.byKind.occlusion.calls = 4`(失敗 0)。crop に英文は無く OCR がこの英文を読む形は考えにくい = FM の転写の作話の疑い(推測)。fm-serve.log に転写は残らない(grep 0 件)ので、どの段の答えかを確かめる口が無い
- 外した部分(3周目で SUT 側と確かめた): r2 では「上への探索が見出しを広げられない」も所見にしたが、失敗後に MCP の `ft_swipe(finger: down)` 5 本で一覧を先頭まで戻しても見出しは (116,47) のまま・`header=collapsed`・撮影でも現れない = react-native-collapsible-tab-view の SUT の挙動(SUT 契約 ui-contract.md A11「上端まで戻すとヘッダが戻る」と違う)。ツールの赤は正しい
- 未観測: 英文がどの段(OCR か FM)から来たか
- 次の一手: 失敗文か結果 JSON に観測値の出どころ(ocr / fm)を書く測る口を足す。FM の答えを観測値として出す文言を、切り抜きに実際にある文字か「読めなかった」に限るかを fm-occlusion.md の規則で確かめる

### OI-536 iOS の SwiftUI の Stepper が上限に着いて「+」が無効(灰色)になっても、inapp-boost の木は `#stepper_qty-Increment` を有効と読み、`enabledIsFalse()` が赤・`enabledIsTrue()` が誤った緑になる(xcuitest モードは正しい)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 要注意 — 上限・下限の無効ボタンの `enabledIsTrue()` は緑になる。xcuitest モードでは正しい
- 優先度: 中 — 誤った失敗と誤った成功(上限・下限の両方・2台で 3/3)・SwiftUI の Stepper だけ

出典: 探索 2026-12-04 の r2-iultra F1
- 観測: M1Ultra iPhone 18 Pro(iOS 27.2)-02・-03・E2EX-iOS「ステッパーと進捗」(`Stepper("数量: \(qty)", value: $qty, in: 0...10)`・`E2EXAppIOS/Sources/Screens/StepperScreen.swift:13`)・inapp-boost・DSL。`tap("#stepper_qty-Increment")` ×10 → `textIs("qty=10")` ✅ → `select("#stepper_qty-Increment").enabledIsFalse()` が 5.82 秒で「the element is enabled: id=stepper_qty-Increment」(1/1)。-03 の `enabledIsTrue()` は ✅(誤った成功)・下限 qty=0 の「−」の `enabledIsFalse()` も赤(計 3/3・2台)。失敗時のスクショは「+」が灰色。対照(xcuitest モード・-02): 下限の「−」の `enabledIsFalse()` が ✅。E2EX-Flutter のステッパーの上限は `enabledIsFalse` で緑(SwiftUI の Stepper だけ)
- 材料(木で観測): 同じ画面・同じ要素で、in-app の木 `[4] button "数量: 10, Increment" id=stepper_qty-Increment value="10" (339,132 47x32)`(disabled の印なし)と XCUITest の木(MCP)`[151] button "数量: 10, Increment" … disabled (339,132 47x32)` が食い違う。in-app の木の enabled は `InAppBridge/Sources/InAppSnapshot.swift:506` の `!traits.contains(.notEnabled)` だけから作る
- 未観測: SwiftUI の Stepper の子ボタンが `.notEnabled` を立てないのか、XCUITest が別の材料(`isEnabled`)で読んでいるのか
- 次の一手: SwiftUI の Stepper の子ボタンの accessibility 要素の `accessibilityTraits` と `isEnabled` の両方を in-app で記録して、どちらに差が出るかを測る(測る口を足す)。差が `isEnabled` にあるなら木の enabled を `isEnabled` も見て作る(反例: 他の SwiftUI の部品の enabled の読みが変わらないかをコーパスで確かめる)。ブリッジの版を上げる

### OI-537 実機 iPhone の Flutter で、一覧の途中の行への `tap(…, scroll: .down)` / `scrollTo` が毎回赤になる(順方向の払いが1画面を超えて行を飛び越し、逆走査は 8 本の上限で始点まで戻らずに止まる)。失敗文は「始点まで戻して見つからなかった」と事実と違うことを言う
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 回避可 — `scrollFrame: "#list_rows"` を付ける(2 払い・3 払いで届く)。枠なしの払いだけが飛び越す
- 優先度: 中 — 在る行に届かない誤った失敗(7/7)・実機の iOS の Flutter の普通の書き方

出典: 探索 2026-12-04 の r2-phys F1(OI-497 の再発 = r2-phys も参照)
- 観測: iPhone SE3(実機・iOS 26.6・xcuitest・ポート 8128)・E2E-Flutter のスクロール画面(`#list_rows` = 16,184 343x339・行の高さ 56pt・row_01〜row_40)。DSL 2/2(row_14・row_15)+ MCP 5/5(row_14)。`launchApp()` → `tap("#nav_scroll")` → `tap("#row_14", scroll: .down)` → ❌ 26 秒「element not found after 8 scroll(s) (the scroll area reached its end — the content stopped moving, so raising maxSwipes will not help) (then a reverse sweep of 8 slow drag(s) … also found nothing back to where the search started, so the screen is left at the swept-back position …)」。search の行: round 1 moved 336 of 667 → round 2〜4「the content was replaced」→ round 5 で末尾。失敗の直後の ft_snapshot は毎回 `top=row_17`(始点 row_01 に戻っていない)。対照: CMP・RN・SwiftUI では `ft_scroll_to(#row_14)` が到達(Flutter だけ 1 払いが容器の高さ 339pt を超えて送られる)。`scrollFrame: "#list_rows"` を渡した `ft_scroll_to` は row_14 に 2 払い・row_16 に 3 払いで到達(2/2)。trace の container は枠なしの回も同じ 16,184 343x339 なのに、枠なしの払いだけが飛び越す。枠なしで row_10 は 1 払い 3.4 秒・row_25 は末尾まで払ってから逆走査 5 本で 23.6 秒(届くが遅い)
- 材料(trace・コードで観測): trace: `reverseSweepDrags 8`・`reason content-unmoving`・`swipes 8`。上限 `reverseSweepMaxSwipes = 8`(`StepExecutor+ScrollFrame.swift:28`)。文言は `StepExecutor+ScrollSearch.swift:394〜` の `sweepNote` が上限で止めた回も「back to where the search started」と言う(OI-497 の材料「最終位置が開始に近づいたかは見ない」と同じ部品)
- 材料の追加(3周目 r3-phys・MCP): 払い 1 本ずつの距離: 枠あり(`scrollFrame: "#list_rows"`)は 1 本目 → top=row_06・2 本目 → top=row_12(約 310pt ずつ・2 本続けても同じ・2/2)、**枠なし(画面全体)は 1 本で約 11 行 = 約 620pt(容器 339pt の約 2 倍。2/2)**。探索の各周の動き(ft_scroll_to の search 行・maxSwipes を 1/2/3 に絞った回 + 全量の回): round 1 は毎回 `moved 331〜336 of 667`(= 1 容器ぶん・5/5)・round 2 は毎回「moved ? of 667 — the content was replaced」(共通の行が残らないほど送った・4/4)・round 3 も同じ(2/2)。r2 の DSL の回(row_15)は round 2 で `row_15` を `(16,184 343x29)`(上端で 29pt 見切れ)で一度見つけ「the settle wait was cut off and the re-read did not show it touchable」の後 round 3 で再び「content was replaced」。逆走査: maxSwipes 1・2 の回は逆走査の後 top=row_01(始点へ戻った)・maxSwipes 3 の回は top=row_09・全量(6〜8 本)の回は top=row_17(8 本で戻り切れない)。**上向きでも同じ**(ft_batch・1/1): `tap("#row_40", scroll: .down)` ✅ の後の `tap("#row_26", scroll: .up)` が 31 秒で赤・直後 top=row_19(row_26 を通り過ぎ)。CMP・RN(SE3)の同じ手順は全部 ✅(Flutter の iOS だけ)。trace に残るのは `empty-drag from 188,198 to 363,198`(容器の上端から 14pt の横ドラッグ)と scroll-search-end の要約だけで、**周ごとの払いの始点・終点・所要は trace に無い**(round 2 以降が枠なしの全画面払いか、1 本目の慣性が残った所へ重ねた払い(Flutter の iOS の物理は流れている最中の払いに勢いを足す)かは分けられない = 材料不足)。この飛び越しは誤った成功の側にも出る(`notExist` = 「見た」と言えない notExist(scroll:) の直し(12/4) の④)
- 未観測: Flutter の 1 払いがなぜ容器を超えて送るか(実機の慣性)。枠の有無で払いの形が違う理由(枠なしの払いの始点・長さ。撃った座標は trace に無い)
- 次の一手: trace に払い(逆走査を含む)ごとの始点・終点・所要と、払いの前後の木の先頭の行(`top=`)を残して実機で採る(これが無いと慣性の重なりか枠なしの払いの形かを分けられない)。「始点まで戻した」の文言は 逆走査の「始点まで戻した」の文言の直し(12/4) へ分けた
- 関係: OI-497(同じ `sweepNote`)・OI-58(枠なしの始点)・OI-500(一覧の直下に横のカルーセルがある画面)

### OI-539 ワーカーの蘇生が、今動いている SpringBoard の launchctl の「前回の終了の状態 -15(SIGTERM)」を「異常終了した」と読み、45 秒見張ってから蘇生する(落ちたのは対象アプリが外から止められたこと)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 合否に響かない — 回復が 45 秒遅れる・帰属の文が原因と違う物を名指す(蘇生の後のシナリオは緑)
- 優先度: 低 — 回復の遅れ・1/1 未反復

出典: 探索 2026-12-04 の r1-ilocal2 F3
- 観測: -05・E2E-RN・inapp-boost・DSL の run。故障の注入 = `xcrun simctl terminate <-05> com.ftester.e2e.rn`(供給の途中・アプリが起動した 7 秒後)。「❌ Worker … dropped out — cannot connect (no response to status)」→「🔍 iPhone 18 Pro(iOS 27.2)-05: SpringBoard exited abnormally before (status -15) — watching it for 45s before reviving」→ 45 秒後「SpringBoard is running normally — reviving」→ 蘇生 21 秒 → シナリオ緑。run 全体 103.6 秒のうちテスト 17.2 秒(1/1)
- 材料(診断ファイルで観測): `results/runs/2026-12/20261203-193322Z-a039cfec/diagnostics/0D8467AF-20261203T193324Z-worker-revive.txt` の launchctl は `10572 -15 com.apple.SpringBoard` = pid 10572 は生きていて、同じファイルの統合ログで 04:33:19〜23 に SpringBoard[10572] が動いている。04:33:22.957 に「Termination requested by simulator host … com.ftester.e2e.rn」= 落ちたのはアプリ(注入)で SpringBoard ではない。見張りに入る条件は `Sources/fleetest/ProfileRunOrchestrator.swift:191-196` の `SimulatorSpringBoard.probeCrashLoop` の onWatch
- 未観測: -15 を付けたのが誰か(ツール自身の表示の回復の起こし直しも付ける可能性)
- 次の一手: 生きている SpringBoard の過去の SIGTERM を落ち続けの兆候に数えない(pid が生きていて起動時刻が新しい等の事実で)か、見張る理由を言うなら「前の SpringBoard が SIGTERM で止まった」と事実の形で言う。-15 の出どころ(ツールの起こし直しか)を `launchctl` の出力と起こし直しのログの突き合わせで測る
- 関係: DR-200(見張り)

### OI-540 登録の無いシステムアラートが出たまま、送りの要る `tap(…, scroll: .down)` が毎回約 6.5 秒余計にかかる(送りの要らない tap は差が無い)。最後は送って押して注記付きの緑
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 合否に響かない — 注記 `system-alert-present` 付きの緑(既知の設計どおり)。時間の損だけ
- 優先度: 低 — 遅さ

出典: 探索 2026-12-04 の r2-imax F5
- 観測: M1Max -01・E2E-iOS・inapp-boost・DSL。写真の権限アラートを出したまま `restartApp`(または `terminateApp` → `launchApp`)の後のホームで 5/5。結果 JSON の actionMs: アラート有り・送り1本(`tap("#nav_lifecycle", scroll: .down)`・trace の swipes=1・lastSend=clip-recovery-swipe)は 7874ms / 7549ms / 約 7.5s(run-a S0030 の durationMs 8.42s)・アラート無しの同じ送り1本は 1408ms。アラート有り・送り不要(`tap("#nav_selector", scroll: .down)`)は 145ms / アラート無しは 137ms。run-j で `clearAppData` → `launchApp` の後(アラートは残る)の `tap("#nav_diagnostics", scroll: .down)`(送り2本)が 8431ms / 8379ms・アラート無しの同じ送りは 3545〜3568ms
- 材料: 推測(`Runner/FleetestRunnerUITests/InterruptionGuard.swift:1-12` の doc「何もせず true を返すモニタを置くと XCTest は約 7 秒モニタを呼び直したあと操作を諦める」と時間が合う = 送りの1本が XCUITest へ回ってアラートに遮られ、約 7 秒後に別の手段で送り直されたと読める。見切れの寄せの1本は `StepExecutor+ScrollSearch.swift:1476` の `swipeWithFallback`)
- 未観測: 送りの経路ごとの所要(trace に無い)・どちらで撃ったか
- 次の一手: 送りの手段ごとの所要を trace に残す(どこで約 6.5 秒待ったかの内訳)。アラートが出ていると分かっている(同じステップで題名を注記している)なら、XCUITest の送りの待ちを払わない

### OI-552 CMP の iOS でドロワー・日付ダイアログを開いたまま `notExist(…, scroll: .down)` を撃つと、直後の `exist`(開いたままの面の要素・画面は止まっている)が「古い絵」(`stale-screenshot`)と判定されて毎回約 4.6 秒余計に待つ
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 合否に響かない — 時間の損と誤った注記 `stale-screenshot`(合否は緑)
- 優先度: 低 — 余計な待ち(3.6〜4.7 秒/回)

出典: 探索 2026-12-04 の r3-im4 F1
- 観測: M4Max iPhone 18 Pro(iOS 27.2)-01 / -02・E2EX-CMP のドロワー(ModalNavigationDrawer)と日付ピッカー(DatePickerDialog)・inapp-boost・DSL。`launchApp(); tap("#nav_drawer", scroll: .down); tap("#btn_open_drawer"); exist("#drawer_item_inbox"); notExist(<裏の #btn_open_drawer か 無い #im4_nope>, scroll: .down); exist("#drawer_item_inbox")` の最後の exist が durationMs 6086〜6195・waitMs 4589〜4664・notes `["stale-screenshot"]`(ドロワー 8 回中 6 回・日付ダイアログ 1/1)。H005・J005 だけ 134〜138ms・注記なし。日付ダイアログ: `notExist("#btn_open_date", scroll: .down)` の後の `exist("#btn_date_ok")` が 5111ms・waitMs 3588。対照(モーダルなしの同じ画面・3/3): exist は 132〜137ms・注記なし。前後の形: 遅い回も早い回も、前の `notExist(scroll:)` は説明に「(fell back to XCUITest)」が付き(対照には付かない)・trace は `scroll-search-end {container: none, contentEverMoved: false, swipes: 2, reason: content-unmoving}`・modal-gate の段なし(ドロワーは modalScope の申告が無い)。ドロワーは閉じていない
- 材料: 推測(遅くなるのは「notExist が XCUITest に退いた」回の次の可視性検証だけ。古い絵の判定 `FTCore.StaleFrameDetector` の控えが XCUITest に退いた読みの木/絵と in-app の木で食い違う、という筋書きは見ていない。8 回中 2 回は出ない理由も材料不足)
- 次の一手: 退いた回の次の検証で `StaleFrameDetector` が比べる木と絵の出どころ(in-app / XCUITest)を trace に残し、出る回・出ない回を分ける。9964cff6f・1fea98020 のどちらの経路かを確かめる
- 関係: 「見た」と言えない notExist(scroll:) の直し(12/4)(同じ形の notExist(scroll:))

### OI-553 SwiftUI の半分のシートの中の行へ、枠なしの `select(…, scroll: .down)` / `exist(…, scroll: .down)` は毎回約 5.5 秒余計に待ってから容器の中へ送り直す(同じ行への `tap(…, scroll: .down)` は待たない)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 回避可 — `withScrollDown(scrollFrame: "#list_sheet") { select(…) }` で枠を名指す(待ちが 0.2 秒に縮む)。合否は緑
- 優先度: 低 — 余計な待ち(5.5 秒/回・注記は待ったことを言わない)

出典: 探索 2026-12-04 の r3-im4 F2
- 観測: M4Max iPhone 18 Pro(iOS 27.2)-02・-01・E2EX-iOS(SwiftUI)の「ボトムシート」(`.sheet` + `.presentationDetents([.medium, .large])`)を開いたまま・inapp-boost・DSL。select / exist 12/12・tap 0/5: `select("#row_sheet_22", scroll: .down).textIs("シート行 22")` durationMs 8184〜8365・waitMs 5504〜5593・`select("#row_sheet_25", scroll: .down)` 6666 / 6752ms・`exist("#row_sheet_22", scroll: .down)` 8292ms。対照: `tap("#row_sheet_22", scroll: .down)` 3694 / 3695ms・waitMs 427 / 409・`tap("#row_sheet_25", scroll: .down)` 2015ms・枠つき `withScrollDown(scrollFrame: "#list_sheet") { select(…) }` 2844ms・waitMs 214。他の SUT(E2EX-CMP の ModalBottomSheet・E2EX-Flutter)は送り直し(`scroll-redirected-to-container`)が無く select と tap に差が無い。trace は select・tap とも `modal-gate {frames: 0,0 402x874, scrollables: 8,492.5 386x373.5, refused: false}` → `scroll-search-end {container: 8,492.5 386x373.5, swipes: 8, reason: found}`(送りの本数は同じ 8)。select/exist だけ注記 `scroll-redirected-to-container` の回に waitMs が 5.5 秒乗る
- 材料: 推測(waitMs が defaultTimeout(5 秒)+α に揃う・枠を名指すと消える・tap では出ない、までは観測。select/exist の探索で「既定の払いが動かなかった」の後にどの待ちが走るかは見ていない。9964cff6f の「0 要素の木を数えず defaultTimeout まで読み直す」か、検証側の「見えるまで待つ」のどちらかの筋書きだけ)
- 次の一手: select / exist の探索で、既定の払いが動かなかった後の待ちの内訳を trace の段に足して(どの待ちが 5.5 秒か)から直す。tap と同じく待たずに容器の中へ送り直す入口を使えるかを確かめる
- 関係: 9964cff6fの副作用の疑い

### OI-554 実機 iPhone(xcuitest モード)で `terminateApp()` → `openURL(自分のスキーム)` の直後の `select` / `waitForDisplay` / `tap` が、遷移済みの画面を前に「launch せよ」の 409 で即赤になる(driver-error)。従うと着地した画面を捨てる。間に `wait(3.0)` を挟むと緑
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 回避可 — 間に `wait(3.0)` を挟む・`terminateApp()` → `tapAppIcon()` の形にする(1/1 緑)。`home()` → `openURL(同じ URL)` は緑
- 優先度: 中 — 誤った失敗 + 従えない対処文(launchApp は冷間起動で最初の画面に戻る)(4/4)

出典: 探索 2026-12-04 の r3-phys F1
- 観測: iPhone SE3(実機・iOS 26.6・xcuitest・ポート 8128)・E2E-iOS(SwiftUI)・DSL。`launchApp()` → `terminateApp()` → `openURL("fte2eios://screen/lifecycle?tag=uN")` → `select("#txt_screen_title").textIs("ライフサイクル")` が 4/4 ❌(step 4 の `select` が 16〜545ms で「The driver returned an error (409): the XCUITest runner has no session: the app has not been launched from this session yet (or it was terminated). Launch it first (DSL: launchApp / …)」・failureKind `driver-error`・openURL の段は 285〜348ms で ✅)。`waitForDisplay("#txt_last_deeplink", waitSeconds: 8)` を挟んでも ❌(549ms の 409 = 待つためのコマンドが待たない)。`wait(3.0)` を挟むと ✅。`terminateApp()` → `openURL(…?tag=v5)` → `tap("#btn_session_inc")` も同じ 409。`terminateApp()` → `tapAppIcon()` → `select` は ✅。MCP でも同じ・SUT を問わない(CMP の iOS・1/1: `ft_launch` → `ft_terminate` → `ft_open_url`(0.4 秒で「Delivered」)→ `ft_snapshot` が同じ 409)。別の手段: T4 の赤の直後に MCP の `ft_launch(resume: true)` で木を読むと `#txt_screen_title "ライフサイクル"`・`#txt_last_deeplink "deeplink=fte2eios://…"` = URL は届いて画面は遷移済み(赤の時点でアプリは在る)
- 材料(コードで観測・一部推測): `SessionRecoveryDriver.openURL`(`Sources/FTBridgeClient/SessionRecoveryDriver.swift:132〜138`)は openURL が返った**その瞬間に** `isAppForeground` が true のときだけ `lastBundleID` を覚える(コメント:129〜131 は「覚えないと次の照会が『launch せよ』で赤になり、従うと着地した画面を捨てる」とこの形そのものを防ぐと言う)。openURL の段が 285〜348ms で返っている(実機の冷間起動はまだ前面に来ていない)ので、その照会が false で覚えなかったという筋書きは**推測**(照会の答えは記録に無い)。`lastBundleID == nil` のまま次の照会の 409 は `withRecovery`(同 110〜112)で `noSessionMessage` になる(「止めたアプリの読み」(12/4 に直した) と同じ部品)
- 未観測: openURL 直後の `isAppForeground` の答え・`wait(3.0)` の後に誰が張るか。inapp-boost モードの Simulator での形
- 次の一手: openURL が返った直後の `isAppForeground` の答えと `lastBundleID` の更新を trace(または診断ログ)に出して実機で採る。直すなら、前面に来るまで短く待ってから覚える(または `terminateApp()` の後の `openURL` は起こされたアプリへ張る)。MCP の対処文(`resume: true`)に対し、DSL の対処文を従える形にする
- 関係: 「止めたアプリの読み」(12/4 に直した)(同じ部品 `SessionRecoveryDriver`)

### OI-555 Android の Flutter で折りたたみヘッダを縮め切った後、画面に描かれていない「フォロー」への `tap("#btn_follow", scroll: .up)` が送らずにその場を押して ✅(アプリはフォローを受け取る)。`exist("#btn_follow")` も ✅。同じ手順の RN・CMP は上へ送ってヘッダを出してから押す
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 要注意 — 人には見えない・押せないボタンを押して緑。続く検証があれば赤にできる。`scroll: .up` を付けても送らない
- 優先度: 高 — 誤った成功(8/8)

出典: 探索 2026-12-04 の r3-phys F2
- 観測: Pixel 3a・Pixel 4a(実機・ジェスチャナビ)・E2EY-Flutter の A11「折りたたみヘッダとタブ」(NestedScrollView + pinned SliverAppBar + FlexibleSpaceBar(CollapseMode.pin))・DSL 2/2(Pixel 3a)+ MCP の ft_batch 6/6(Pixel 3a 3・Pixel 4a 3)= 8/8: `tap("#nav_tab_header", scroll: .down)` → `tap("#post_30", scroll: .down)`(ヘッダが縮み切る・`header=collapsed`)→ `tap("#btn_follow", scroll: .up)` ✅ 1.0〜1.8 秒・送りの注記なし(DSL の注記は `semantics-order-unavailable` だけ)→ echo `tabhdr=follow`・`header=collapsed` のまま。送りなしの素の `tap("#btn_follow")` も ✅ 0.5 秒・`tabhdr=follow`。`exist("#btn_follow")` も ✅(46ms)。同じ画面の `#txt_profile_header` は「element not found」= 木から落ちている。adb の screencap(Pixel 3a・4a)では、タブの列の上(木の `#btn_follow` の枠 396,440 288x61)は**何も描かれていない空白**。木には `button "フォロー" id=btn_follow (396,440 288x61)` が残る(縦の容器 `scrollView (0,440 1080x1736)` の上端に重なる)。対照: 同じ手順を E2EY-RN・E2EY(CMP)の Android(Pixel 4a)で撃つと `tap("#btn_follow", scroll: .up)` は 6.5〜7.8 秒かけて上へ送り `header=expanded` になってから押す(各 1/1)
- 材料(SUT のソースで観測): `E2EYAppFlutter/lib/screens/tab_header_screen.dart:112〜131` は SliverAppBar(pinned)の FlexibleSpaceBar の background にフォローを置く = 縮み切ると FlexibleSpaceBar は中身を透明にするが、木(セマンティクス)には残り、当たり判定も生きている(echo が follow になる = 押されたことは観測済み)
- 未観測: ツールが「見えていない」を知る材料が木に在るか(Android の `visibleToUser` 等)。ブリッジが申告する欄
- 次の一手: Android のブリッジが `AccessibilityNodeInfo.isVisibleToUser`(または不透明度)を木へ載せるか測る(ブリッジの版を上げる)。材料があれば、見えていない対象は「上へ送ってから押す」(RN・CMP と同じ)・送れなければ断る。FD-5.1(SwiftUI で不透明度 0 にした FAB・バーは XCUITest の木に残る)の Android の Flutter 版として docs/framework-differences.md の表へ1行

### OI-556 Android で引き伸ばせるシートを半分に開いた画面の、背面の一覧の行(シートの裏の少し先)への `tap("#row_main_12", scroll: .down)` が「端に着いた・maxSwipes を上げても無駄」で赤になる(Flutter・CMP・RN の一部)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 回避可 — 背面の一覧を `scrollFrame:`(id の無い一覧は ref)で名指す・シートを畳んでから押す。人は背面の一覧の上半分を払って行を出して押せる
- 優先度: 中 — 誤った失敗(Flutter 2/2・CMP 1/1・RN(Pixel 4a)2/2)・MCP の ft_batch でのみ確認(DSL の run では未確認)

出典: 探索 2026-12-04 の r3-phys F4
- 観測: Pixel 3a・Pixel 4a・E2EY-Flutter の A9「引き伸ばせるシート」で `tap("#txt_mini_title")` → `sheet=half`(背面 `scrollView (0,385 1080x1791)`(Pixel 3a)に row_main_00〜11 が木に載り・06〜11 はシートの裏・シート `#list_queue (0,1281 1080x895)`)・MCP の ft_batch(DSL の行を StepExecutor で実行)。`tap("#nav_player", scroll: .down)` → `tap("#txt_mini_title")` → `tap("#row_main_12", scroll: .down)` → ❌ 28〜36 秒「element not found after 5〜6 scroll(s) (the scroll area reached its end — the content stopped moving, so raising maxSwipes will not help) (then a reverse sweep of 6 slow drag(s) … back to where the search started …)」。search 行: round 1 moved 896〜915・round 2 moved 1432〜1534・round 3〜4 moved 0 =「端に着いた」。失敗後の木は sheet=half・player=none・背面は row_main_00〜11 に戻っている。E2EY(CMP)の Android(Pixel 3a)も ❌ 38.8 秒・同じ文(1/1)。E2EY-RN でも Pixel 4a では `tap("#row_main_14", scroll: .down)` が ❌ 33.8 秒(2/2)。対照: E2EY-RN の Pixel 3a は ✅ 14.5 秒・`player=main:row_main_12`(2/2)・シートを開かない画面の Flutter の `tap("#row_main_38", scroll: .down)` は ✅(1/1)・半分のシートのまま上向きの `tap("#row_main_05", scroll: .up)`(row_main_30 まで送った後)は ✅ = 下向きの送りだけ届かない
- 材料: 材料不足。search 行の「moved」がどの容器(背面の一覧・シートの `#list_queue`・シート自体の伸縮)の動きかは trace に無く、払いの始点・終点も記録されていない。失敗文末尾の注記は「2 scroll areas on screen: (0,385 1080x1791 — no id) / #list_queue」と言う(背面の一覧は id が無いので `scrollFrame:` は ref でしか渡せない)。背面の一覧は 40 行 = 末尾まで約 4,300px あり、送ったのは合計約 2,450px
- 次の一手: trace に払いごとの始点・終点・どの容器が動いたか(払いの前後の木の先頭の行)を残して、背面の一覧の動きとシートの伸縮を分ける。DSL の run で再現するか確かめる(MCP の ft_batch は DSL の行を実行するが DSL の run の経路は別)
- 関係: OI-58(枠なしの始点)・「容器が複数のときの案内」(12/4 に直した)(容器が複数のときの選び方)・OI-387

### OI-557 実機 iPhone(xcuitest)の E2EX-CMP のホームで、`tap("#nav_sticky", scroll: .down)` が、送りの探索で画面の下端に 4〜5pt だけ覗いた行で止まってそのまま押し、遷移しないのに ✅(5 回中 2 回 = MCP 2/5・DSL 1/1)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 要測定
- 運用: 要注意 — 操作の段は ✅・画面は遷移しない。注記は「切れているかも・押した所に別の物があるかも」の可能性だけ。続く検証の失敗文は「#nav_sticky が画面の上端の見出しを覆っている」と事実と逆の覆いを言う
- 優先度: 中 — 誤った成功寄り(5 回中 2 回)

出典: 探索 2026-12-04 の r3-phys F6
- 観測: iPhone SE3(実機・xcuitest・8128)・E2EX-CMP(com.ftester.e2ex)の「E2EX ホーム」(縦の一覧 28 行・容器 `scrollView (0,0 375x667)` = 画面全体)・DSL(1/1)+ MCP の ft_batch(2/5)。`launch com.ftester.e2ex` → `tap("#nav_sticky", scroll: .down)` → ✅ 4.0 秒・注記「the target's label is only 4〜5 tall inside the 44〜45-tall target (pt) — the target is probably cut off by the edge of a container this tree does not report, so the tap may land on whatever is drawn there instead of the target. Scroll it fully into view first」→ 直後の木は `#txt_screen_title "E2EX ホーム"` のまま(遷移していない)。1 回目は続く `tap("#row_s_F3", scroll: .down)` がホームの一覧を送って「端に着いた」で赤。残り 3 回は 4.0 秒で ✅ 遷移あり(注記なし)。DSL の回: `select("#txt_screen_title").textIs("貼り付く見出し")` ❌「actual "E2EX ホーム" … (the target is covered by #nav_sticky) (the preceding tap id=nav_sticky did not change the screen at all …)」
- 材料: 一部観測: 注記が言うとおり、押した時点の `#nav_sticky` は「枠 44〜45pt・文字 4〜5pt」= 枠は容器の下端の外まで伸びて申告され、見えているのは文字の上端だけ。探索の止め方(枠が容器に入ったと見たか)は trace に無く材料不足
- 未観測: 探索の止め方・DSL の回の枠(記録で未確認)
- 次の一手: 探索の止めた時点の対象の枠と容器の枠を trace に残し、枠が容器の下端の外へ伸びているのに探索が止まる条件を測る。直すなら容器の上端側の見切れの `leading-edge-nudge` と同じ寄せを下端にも掛ける(OI-412 の寄せの形と合わせる)。押して画面が変わらなかったなら ✅ にしない、または押した物を言う
- 関係: OI-501(遷移直後の tap を「外側の一覧に切り取られている」と断る形とは逆向き)・OI-412

## 要判断

## 木に材料なし

### OI-524 Android の Flutter で文中リンク(段落の途中のリンク)を押すと、リンクが効いて緑なのに「中心が後ろの文字の片に覆われている・そちらに当たったかもしれない」と事実と違う注記が付く
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 木に材料なし
- 運用: 合否に響かない — 注記だけ(緑・echo は正しい)
- 優先度: 低 — 文言(事実と違う帰属)

出典: 探索 2026-12-04 の r1-alocal F1
- 観測: Pixel 10 Pro(Android 17)Emulator・E2EY-Flutter の A6 文中リンク。DSL 4/4(`setTextSize(.extraLarge)` で2本・標準で2本)・MCP 5/5 で `tap("プライバシーポリシー")` / `tap("利用規約")` に「the target's centre is covered by staticText "に同意したものとみなされます。", so this may have hit staticText … instead」が付き、続く `textIs("link=privacy")` / `link=terms` は緑(押した点はリンクに当たっている)。同じ画面の RN は警告なし・`こちら`(行の中の入れ子)と `@alice` の段落には出ない
- 材料(木で観測): `[238] button "プライバシーポリシー" (432,492 423x84)` / `[239] staticText "に同意したものとみなされます。" (36,492 1179x141)` — 折り返した後ろの片の枠が2行の外接矩形(左端 36・幅 1179)で、1行目のリンクの中心がその枠に入る。文言は `TapTargetGeometry` の `.overlayCovering`(`Sources/FTCore/TapTargetGeometry.swift:673`)
- 材料の追加(3周目 r3-alocal): 回し直しても出る(MCP 1/1 + DSL 1/1・「利用規約」も MCP 3/3)。撃つ前の木: `[115] button "プライバシーポリシー" (432,492 423x84)`・`[116] staticText "に同意したものとみなされます。" (36,492 1179x141)`(y 492〜633 = 2 行ぶん・x 36〜1215 = 1 行目の全幅を含む外接矩形・幅 1179 は親 `#txt_terms` の 1184 とほぼ同じ = 1行目の右端から2行目の左端へ折り返した片)。リンクの中心 (643.5, 534) はこの枠に入り、撃った後の木は `link=privacy`(当たっている)。DSL の結果 JSON: `notes: ["occluder-order-from-semantics"]`・`trace: [{stage: "semantics-order", facts: {outcome: "answered"}}]`・description に「covered by staticText "に同意したものとみなされます。"」。= 覆いの数え方は「後ろの片の枠(2行の外接矩形)がリンクの中心を含む」+「Flutter のセマンティクスの順序の照会が、後ろの片が後 = 手前と答えた」の組(観測済み)。撃った座標は trace に無い(木の中心 (643.5, 534) と推定)
- 未観測: 「外接矩形が2行に跨る文字の片を覆いと数えない」判定の反例(本当に別の文字が覆っている形)を既存の SUT で見分けられるか(直しの確かめ)
- 次の一手: 覆いの数え方のうち、折り返した片(外接矩形が2行に跨る文字の片)を覆いに数えない、または覆いの面積(文字の片の実際の描画の広がり)を使う。反例(本当に別の文字が覆っている形)が見分けられることを直しの一部として固定コーパスと E2EY の覆いの形の全数で確かめ、発火の増減を1件ずつ見る(見分けられなければ注記の文言をぼかす案へ戻す)。陽性対照は E2EY-Flutter の A6 の「プライバシーポリシー」「利用規約」(標準・extraLarge)
- 関係: 10559456b・DR-257 は iOS の Flutter の折り返したリンクの押す点を直したが、Android の覆いの注記は同じ「折り返した片の外接矩形」の形
- 直しの経過(2026-12-04): 注記に「枠が2行に跨るので同じ文の折り返しかもしれない」と添えた(覆いの文字の要素の高さが対象の 1.5 倍以上 = `TapTargetGeometry.wrappedTextHeightRatio`)。覆いの判定は変えていない —— 木の材料(2つの枠と親の `#txt_terms`)では折り返しと本当の覆いを見分けられない(親の段落のラベルが観測されていない・Android の Flutter の木に塗り順が無い)。次の一手: デバイスの木で親の段落のラベルを採り、折り返しの片を覆いに数えない判定が反例と見分けられるかを確かめる

### OI-542 E2EX-CMP(iOS)で、アラートを一度開いて閉じた後に回転して開き直すと、アラートのボタンのラベルと本文が木から消え、`tap("OK")` / `tap("キャンセル")` が「モーダルが開いている・裏なら先に閉じよ」と赤になる(ボタンは描かれている)
- 状態: 再現済み
- 確認: 9f01c69ec(2026-12-04)
- 属性: 木に材料なし
- 運用: 回避可 — `#btn_alert_ok` / `#btn_alert_cancel` を id で押す(ボタンは id が木にある)・回転の後に最初に開く(開閉してから回転しない)。SUT・Compose の iOS のアクセシビリティ側の疑いが強い
- 優先度: 低 — 誤った赤だが、ツールの不具合と言い切れない(失敗文の帰属だけ残る)

出典: 探索 2026-12-04 の r1-ilocal F1
- 観測: 手元 -01・-02・E2EX-CMP(com.ftester.e2ex)・ダイアログ画面の `#btn_alert`・inapp-boost・DSL。3/3(回転を挟んだ直後に開いた回): `rotateTo(.landscape)` → `tap("#btn_alert", scroll: .down)` → `tap("OK", scroll: .down)` が 0.42 秒で「element not found: text=OK — scroll search not started: nothing inside the open modal is reported as a scroll area … a modal view or popup layer at (321,153 232x96) is open … if the target is behind it, close the modal (dismiss the dialog) first」。失敗時の木は `staticText "アラート"`・`button id=btn_alert_cancel`・`button id=btn_alert_ok` の3つだけ(ボタンにラベル無し・本文「よろしいですか?」も無い)。横向きで開いて OK(緑)→ `rotateTo(.portrait)` → `tap("#btn_alert")` → `tap("キャンセル")`(scroll なし 1.23 秒)も両方赤。MCP の ft_snapshot(数十秒後)も `button id=btn_alert_cancel` / `button id=btn_alert_ok` がラベル無しのまま = 一時的ではない。注記 `xcuitest-tree-no-match` = XCUITest の木でも一致しない。simctl の画面撮影ではボタンに「キャンセル」「OK」が描かれ、本文は描かれていない。決定的な手順(MCP・-01): **アラートを開閉 → 回転 → 開く**(2/2。frame も本文の分だけ詰まる)。反例: 回転を最初に1回だけして 0.5 秒待ち、同じ向きで開閉を繰り返す形は 18/18 緑・開いたことの無い状態で回転して開くとラベル・本文とも木にある(1/1)。E2EX-Flutter の同じ手順は回転の後もラベル・本文が木にある(1/1)= CMP の SUT だけの形
- 材料: ラベルの無いボタンは in-app と XCUITest の両方の木で観測済み(= ツールが読み落としたのではなく、アプリのアクセシビリティが出していない側)。本文が描かれていないことから SUT の作り(回転の後のダイアログの組み直し)の疑い
- 未観測: なぜ消えるか(Compose の iOS の a11y・SUT のダイアログの再構成)
- 次の一手: Compose の素のアプリ(SUT 以外)で「アラートを開閉 → 回転 → 開く」を測り、SUT の作りか Compose の側かを切り分ける。ツール側に残るのは失敗文の帰属(対象がモーダルの中にあり id で押せるのに「裏なら閉じよ」とだけ言う = 「モーダルの中の id の無い要素の案内」(12/4 に直した) と同じ入口)。1fea98020 の modal-gate はこの赤の原因ではない(scroll なしでも同じ赤)

### OI-500 縦の探索の払いが、同じ画面の横のカルーセルの項目を選ぶ(失敗は正しく言うが、選択の状態が残る)
- 状態: 再現済み
- 確認: aa0fff122(2026-12-04)
- 属性: 木に材料なし
- 運用: 要注意 — 探索が赤で終わった後に選択が残る(後続が別の状態から始まる)
- 優先度: 中 — アプリの状態を黙って変える

出典: 探索 2026-12-03 の r2-aultra F1・r3-aultra(材料)
- 観測: E2E-Android(View)・E2E-RN・E2E-CMP の Android のスクロール画面で、横のカルーセルの項目を縦の向きで探して見つからずに終わると、`tag=-` が `tag=tag_19` 等に変わる(DSL 1/1・MCP の `ft_scroll_to` 3/3・`ft_swipe` 1/1)。Flutter は選ばれない
- 原因(観測 12/04・emulator-5554・E2E-Android・MCP): `ft_swipe finger: up scrollFrame: "#carousel_tags"`(枠 48,2355 1184x180)1本で `tag=tag_02`(1/1)。払いの軌跡は `ScrollGeometry.path` の `.down` = 枠の中央 x=640 で、始点・終点とも枠の高さ 180px の中(タッチの遊びの補正 24px を足しても)= 指はずっと `tag_02`(x 408〜768・y 2355〜2523)の上。縦に送る祖先が無いので、Android の View は指が要素の外へ出ない押し上げをクリックとして扱う(選ばれたのは軌跡の x にある項目そのもの)。Flutter はタップの判定が指の移動(touch slop 超え)で外れるので選ばれない
- 直せない理由(材料): 探索は最初の周で「枠が別の軸にしか動かない」(`scrollFrameRunsOtherAxis`)を知っているが、Android の木のカルーセルは向きの無い `scrollActions: ["forward"]` だけで、軸は直下の子の並び(`ContainerGeometry.directChildrenFlow`)から推している。**この推しを「払わない」の判定に使うと反例がある**: 実アプリのコーパスの Maps の場所シート(`ios-place_guides_scrolled.json` の `MUScrollableStackView` 0,72 402x802 = 縦に動く)・`ios-maps_station.json` は、見えている直下の子が横一列のボタン3つで「横の容器」と読まれる
- 次の一手: Android のブリッジが `AccessibilityNodeInfo.CollectionInfo`(行数・列数。RecyclerView の LinearLayoutManager・Compose の LazyRow が申告する)を木へ載せ、それで軸が言える容器だけ、軸の合わない探索の払いを撃たずに断る。先に CMP・RN・View の各 SUT で何を申告するかをブリッジに足して測る(ブリッジの版上げを伴う)
- 検証の所要(2026-12-04): MCP で再現と軌跡の計算 約10分・コーパスの反例の走査(`directChildrenFlow` を Python で写して 55 件に当てる)約10分
- 追記(探索 2026-12-04): 逆向きの形(探索 2026-12-04): 枠なしの横の探索の払いが縦の一覧の行を押す形が E2E-CMP・View・RN の Android で再現した(OI-435 の追記①②)。r2-phys の `tap(scroll: .down)` が一覧の直下に横のカルーセルがある画面で枠の有無で割れる(OI-537)にも関わる可能性がある。

### OI-504 RN の Android で、確認ダイアログ(戻るの横取り)を開いたままの背面のボタンへの tap、ドロワーの暗幕「Close drawer」への tap が ✅ のまま効かない
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 木に材料なし・据え置き
- 運用: 要注意 — 押した後に結果を確かめれば赤になる
- 優先度: 中 — 誤った緑

出典: 探索 2026-12-03 の r3-alocal F2・F3
- 観測: ①E2EY-RN の Android の「戻るの横取り」で確認ダイアログを出したまま `tap("#btn_open_panel")` → ✅(注記なし)・効かない(DSL 1/1・MCP 1/1)。赤になる回の失敗文は「swallowed」とだけ言いダイアログを名指さない ②ドロワーを開いたまま `tap("Close drawer")` → ✅(注記なし)・閉じない。暗幕の中心はドロワーの面の下(adb で (640,1590) は開いたまま・(1150,1590) は閉じる)(DSL 1/1・MCP 3/3)
- 測定(12/03・1fea98020・emulator-5556・MCP): ①確認ダイアログを開いた木は、ダイアログの中の文字とボタン(`#txt_discard_title`・`#btn_discard`・`#btn_keep`)と背面の要素だけで、暗幕(SUT の `styles.overlay` = ラベルも testID も無い全面の View)とダイアログの白い枠は木に無い(別の窓でもない)。tap の注意点「Android でラベルも testID も無い自前の暗幕は見えない」の形そのもの ②ドロワーを開いた木(探索の r1 の生の木)は暗幕 `Close drawer`(z=28・0,324 1280x2532)と項目(z=32・x 48〜1032)だけで、ドロワーの面(ラベルの無い View)が無い。押した暗幕の中心 (640,1590) は項目のどれにも覆われず、面の下にある
- 原因(観測): どちらも手前の覆いがラベルの無い View で、Android のアクセシビリティの木に出ない。Android のブリッジはアプリの外から木を読むので、撃つ点の当たり判定も取れない。項目の列から面の広がりを補うのは、木の形から手前を推測する直し(fm-occlusion.md)なので入れない
- 方針: 据え置き。利用者向けには tap の注意点(ラベルの無い暗幕・面)で案内する。押した後に結果を確かめれば赤になり、失敗文は「swallowed」と言う
- 追記(探索 2026-12-04): (関連): 再発なし。r1-alocal の RN の Android A8 で確認ダイアログ(同じ窓の重ね描き)を出したまま `pressEnter` → 注記なしの ✅(木に焦点の欄(裏の `#field_title`)が残る・従来の ACTION_IME_ENTER の経路)・ダイアログは残り画面は変わらない(OI-504 ①の同型。押す相手が欄の Enter)。

### OI-483 xcuitest モードで、Simulator のキーボードが日本語のかなのとき、`type` が欄に何も入れないまま注記付きの ✅ になる
- 状態: 再現済み
- 確認: 9177abc78(2026-12-02)
- 属性: 木に材料なし
- 運用: 要注意 — 打った後に欄の値を確かめれば赤になる。既定の inapp-boost では起きない。台のキーボードを英字にしておけば避けられる
- 優先度: 中 — 失敗文から原因(キーボードの配列)が読めない

出典: 評価 14回目の duo_e2ex_rn(iPhone Duo -02。11/30 に作り直した台)
- 観測: `the field did not change after re-sending the missing text (2 round(s) of keystrokes left 0 character(s) against the expected 9)`。地球儀のキーで英字の配列にしたら直後に通った
- 未観測: 打つ経路(キーの合成か貼り付けか)がかなの配列で効かない理由と、木からキーボードの種類を読めるか
- 次の一手: かなのキーボードの台で `type` の trace と木(キーボードの要素)を採り、配列を名指して案内できるか確かめる
- 確認(2026-12-02): Duo -02 の `com.apple.keyboard.preferences.plist` の 「KeyboardsCurrentAndNext」 に `ja_JP-Kana@sw=Kana` がある(作成者が英字へ替えた後)。
  普段の Simulator(-03)は QWERTY だけ。ツールが起動時に書くのは `AutomaticMinimizationEnabled` だけで配列には触らない(IOSSoftwareKeyboard.swift)
- 方針: ツールは Simulator のキーボードの配列を書き換えない(DR-255)。失敗文・注記で配列を言えるかを先に測る
- 測定(2026-12-02・Duo -02 の設定を一時的にかなへ戻して測り、元へ戻した): inapp-boost は `type("#field_search", "abcdefghi")` で欄が "abcdefghi" になった(かなでも打てる)。
  xcuitest モードは欄が空のまま `type` が ✅(`when read back right after typing, the field did not show the typed text, while the screen outside it changed — taken as the app consuming the input … not re-sent`)。
  保存された木はアプリの要素だけで、キーボード(配列)は出ていない
- 材料(2026-12-02 に確認): XCUITest ランナーの木はキーボードとキーの要素を除く(`BridgeRouter+Snapshot.swift` の `.keyboard` / `.key` = 枠だけ keyboardFrame に残す)。xcuitest モードには in-app ブリッジが無いので入力の方式も聞けない = 配列を言う材料が木に無い
- 次の一手: ランナーが打つ前後にキーボードの種類(キーの並び・入力方式の言語)を申告する口を足す(ブリッジの版が上がる)。「打った後に欄が空のまま・外が変わった = アプリが入力を使った」の読みがかな以外でも誤った緑になるかも併せて見る

### OI-445 E2EX-Flutter でシートを開いたまま背面のボタンを tap すると、失敗文がモーダルに触れず「waitSeconds: を足せ・scroll: を足せ」と案内する(SwiftUI・CMP・RN は「先に閉じよ」と言う)
- 状態: 再現済み
- 確認: 9d0cc0598(2026-11-30)
- 属性: 木に材料なし
- 運用: 要注意 — Flutter でシートを開いたまま背面を押す失敗は、待ちや送りでは直らない。先にシートを閉じる
- 優先度: 低 — 赤になる側・文言

出典: 探索的テスト(2026-11-30 未明の5周目・版 9d0cc0598・`_work/explore-20261130/`) の iultra F1
- 観測: Flutter 4/4・xcuitest でも同じ。木の最前面に全面の `staticText "Scrim"` がある
- 材料: 「モーダルが背面を木から外した・先に閉じよ」の案内(`modalScopeHint`・`StepExecutor+TypeClear.swift`)はブリッジが `snapshot.modalScope`(`droppedCount > 0`)を申告した木でだけ立つ。Flutter の木にはその申告が無く、材料は全面の "Scrim" の名前だけ = 名前の一致に頼ることになる(DR-3)。直すなら Flutter の in-app ブリッジが `modalScope` を申告する側で、デバイスで材料を取ってから(2026-11-30 の担当 D の調べ)
- 同型(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r2-aultra F2): Android の Flutter(E2E-Flutter)でもダイアログを開いたまま背面への tap の失敗文が `cannot resolve the locator` だけでダイアログに触れない(3/3。CMP・RN・View は「close the dialog first」を付ける)
- 追記(探索 2026-12-04): 同型の再発(探索 2026-12-04): ①r1-ilocal(E2E-Flutter の iOS・inapp-boost で `#btn_show_dialog` を開いたまま `tap("#btn_maybe_dialog", scroll: .down)` が XCUITest へ落ちて2回払い(moved 0 of 874)・失敗文はダイアログに触れず「nothing moved … scroll: .up」・ダイアログは閉じずに残った・-02 1/1。CMP は「scroll search not started … close the modal first」で払わずに赤)②r1-ilocal2 F2(E2EY-Flutter の iOS・A8 戻るの横取りの確認ダイアログを開いたまま `tap("#btn_open_panel", scroll: .down)` が 4/4 で払わずに断る門を通らず2回払い、1.59 秒で「nothing moved at all … search with scroll: .up」(`.up` でも同じ文で `.down` を勧める)・trace に `modal-gate` / `modal-watch` が無く `scroll-search-end`(container=none・swipes=2)だけ・ダイアログは残り panel=closed)③r1-aultra(Android の E2EX-Flutter でアラートを開いたまま背面への tap の失敗文がダイアログに触れず waitSeconds を案内・1/1)④r2-imax F4(E2E-Flutter の iOS・確認ダイアログを開いたまま `openURL(自分のスキーム)` した後の `select` / `textIs` が「element not found」だけで赤・失敗時の木は `staticText "確認"`・`button キャンセル`・`button OK`・`staticText "Dismiss" (0,0 402x874)` の4つ・1/1。撮影では暗い膜の裏にライフサイクル画面が描かれている。CMP は遷移でダイアログが閉じて緑)⑤r2-im4(E2EX-Flutter の iOS でアクションシート・メニュー・長押しメニューを開いたままの裏への `tap(…, scroll: .down)` / `select(…, scroll: .down)` の赤がモーダルに触れない・各 3〜4/4。E2EY-Flutter の確認ダイアログを開いたままの裏の欄への `type(…, scroll: .down)` も同じ文・1/1)⑥r2-alocal(Android の E2E-Flutter で確認ダイアログを開いたまま `openURL` → 裏の `#txt_screen_title` の `textIs` が「element not found」だけで赤・ダイアログに触れない・Flutter の Android のダイアログは別の窓でなく申告が無い形)。材料は同じ(Flutter の木に `modalScope` の申告が無い・全面の `Scrim` / `Dismiss`)。Flutter のダイアログ形(キーボードが出ているとき)の誤った成功は 「キーボードを閉じるタップの後の画面の変化」(12/4 に直した)。材料(探索 2026-12-04 の r3-ilocal2・ブリッジの答えを直に読んだ): E2EY-Flutter の iOS の確認ダイアログが出たまま、in-app ブリッジ(port 8123・uiFramework=flutter)の `GET /snapshot` の最上位の欄は `keyboardShown, sessionBundleID, screen, truncatedCount, safeAreaTop` だけで **`modalScope` が無い**(`coveredByFrontWindow` も無い)。要素はダイアログの5つだけで scrollable の申告も無い。門は `if attempt == 0, !isAndroid, let scope = snapshot.modalScope`(`StepExecutor+ScrollSearch.swift:1605`)なので掛からない = Flutter の in-app は裏の要素を木から落としているのに、落とした事実(modalScope)を申告しない(観測済み)。回し直し 1/1 で `notExist("#btn_open_panel", scroll: .down)` も trace は `scroll-search-end` だけ・5.6 秒・注記 `tree-underreported` の ✅(「見た」と言えない notExist(scroll:) の直し(12/4) の⑤・OI-200 の形)。次の一手の候補: 次の一手を「Flutter の in-app ブリッジが、モーダルの幕(ModalBarrier など)が最前面にあるとき `modalScope`(外した要素の件数・枠)を申告できるか測る」に更新する(ブリッジの版を上げる)。Android の Flutter(r3-phys・Pixel 4a・ft_batch 1/1)も E2EX-Flutter で確認アラートを開いたまま `tap("#btn_toast", scroll: .down)` が「nothing moved at all … search with scroll: .up」でダイアログに触れずに赤(ダイアログは開いたまま・裏は押していない)

### OI-422 隠れた上部バーのボタンへの `tap(scroll: .up)` が xcuitest モードで割れる(RN は送らずに断る・SwiftUI と CMP は押せないまま ✅ がある)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 木に材料なし
- 運用: 要注意 — xcuitest モードで、隠れたバーのボタンは先に上端まで送ってバーが出たことを確かめてから押す(SwiftUI 3/8・CMP 8/8 は ✅ で押せていない)。CMP は inapp-boost も 5/8 赤。既定の inapp-boost の RN・SwiftUI・Flutter は通る
- 優先度: 中 — 既定でない xcuitest モードの誤った成功(後続の検証で赤)と、CMP の既定のモードの不安定な赤

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r3-im4 F1(と追記)・F2
- 観測(M4Max・各 8 本): clearAppData → launchApp → `tap(#nav_hide_bars, scroll:.down)` → `tap(#row_h_40, scroll:.down, maxSwipes:30)`(バーが隠れる)→ `tap(#btn_top_action, scroll:.up, maxSwipes:30)`。E2EY-RN: xcuitest 8/8 ❌「did not touch id=btn_top_action: the platform reports it cannot be hit at its position (something else is drawn over it) — nothing was touched」・そのステップに scroll-search の trace が無い = 1回も送っていない / inapp-boost 8/8 ✅。E2EY-iOS(SwiftUI): inapp-boost 7/8 緑・xcuitest 0/8(5 本は「#row_h_N が上に描かれている」等で断られ、3 本は ✅ なのに hide=row_h_40 のまま)。E2EY-CMP: inapp-boost 3/8 緑(5/8 は「cannot be hit」で赤)・xcuitest 0/8(8/8 が ✅ で押せていない・うち 7 本に「中心が #row_h_N に覆われている」の注記)。E2EY-Flutter は両モード 8/8 緑だが、xcuitest の tap の 7/8 に「中心が #row_h_NN に覆われ、そちらに当たったかも」の注記(実際は押せている = 誤った注記。inapp-boost は 0/8。既定のスイートの S0020 でも xcuitest 1/1)
- 原因(RN・観測): バーが隠れた後の XCUITest の `GET /snapshot` に `#bar_top_hiding`(0,84 402x56)・`#btn_top_action`(301,90 88x44)が残り(`#txt_bars_state` は bars=hidden)、simctl のスクリーンショットではバーは描かれていない = XCUITest の木が transform で外したバーを元の位置で返す。木に居るので探索が始まらず、撃つ段で当たらないと答えて断る(探索に入らない経路のコードは未読)。inapp-boost の RN はバーが木から外れるので探索に入る
- 材料不足: CMP の inapp-boost の赤 5/8(in-app の木も隠れたバーを残すと推測・木は未採取)・SwiftUI と CMP の xcuitest の ✅(OI-170 の「隠れた間の木は容器を落とすのに中のボタンを固定領域の下に残す」と同じ形の見込み)・Flutter の誤った注記(木の順で行がバーより手前に来ると推測・木は未採取)
- 次の一手: 各 SUT・各モードで、バーが隠れた状態の木(対象の枠・覆いと読まれた行の枠)とスクリーンショットを採り、「scroll: が付き、当たらないと答えた対象は送って探す」形が、送っても出ない覆いの下の要素と見分けられるかを確かめる(見分けられなければ材料なしのまま)
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 再発(4周目・版 cec0cba12・r4-im4 F1・XCUITest ブリッジ 321 の後): M4Max の同じ流れを SUT × モードごとに 9 本(8 本は hide=top_action まで・1 本はバーが隠れたことだけを確かめる)。E2EY-iOS: inapp-boost 9/9・xcuitest 1/9(4 本が「cannot be hit at its position (something else is drawn over it)」・4 本は ✅ なのに hide=row_h_40 のまま)/ E2EY-RN: inapp-boost 9/9・xcuitest 1/9(7 本が同じ断り・1 本が ✅ の後に赤)/ E2EY-CMP: inapp-boost 0/9(8 本が同じ断り・残る1本は bars=shown で赤)・xcuitest 1/9(✅ に「中心が #row_h_32/33 に覆われ」の注記・押せていない)/ E2EY-Flutter: 両モード 9/9。321 の3本目の引き当て(id もラベルも無い要素を型と枠で引く)は対象のボタンの当たり判定には効いていない様子(2026-11-29 深夜: 3本目は型の名前の写像が大文字小文字の違いで1つも一致せず、v323 まで一度も動いていなかった = この回の結果は3本目の無い形と同じ。v323 で測り直す)。木・`/hittable` の答えは採っていない
- 測定(2026-11-30 未明・手元 -07・E2EY-CMP の inapp-boost・`fleetest snapshot --json` と simctl のスクリーンショット): バーが隠れた後(`bars=hidden`)も in-app の木に `#btn_top_action`(285,140 101x48)が元の位置で残り、同じ位置に見えている `#txt_bars_state`(16,160)が重なる。絵にはバーもボタンも描かれていない。木に塗り順(z)は無い = どちらが手前かを木から言えない。既定のモードの赤(「当たらない」と断って送らない)は、貼り付く見出し(OI-216)と同じく覆いの下から送り出さない決定(DR-145)どおりで、赤になる側。xcuitest の誤った緑も同じく材料が無い。`#btn_top_action` は id を持つので、v323 で直した `/hittable` の3本目(id もラベルも無い要素)とは関係が無い。属性を「木に材料なし」だけへ(ブリッジが塗り順を送るようになったら見直す)
- 再発(2026-11-30 午後・6周目の iultra F1・M1Ultra -01〜-04・inapp-boost): E2EY-RN の A10 で `setTextSize(.extraLarge)` のとき(`.accessibility` も)、隠れた上部バーのボタンへの `tap("#btn_top_action", scroll: .up)` が送らずに ✅・押せていない(通算 20/20)。既定の文字・`.large` は 8/8 緑・横向き+extraLarge は 2/2 緑・SwiftUI は 8/8 緑。失敗時の木に `#bar_top_hiding`(0,95)・`#btn_top_action`(282,101)が居残り、注記は「a real touch … lands on another view」と言いつつ ✅(OI-172 の形)= inapp-boost の RN でも文字サイズしだいで出る

### OI-386 iPhone SE3(実機)で、キーボードで窓が縮んだ画面の複数行の欄への焦点タップが1つ上の欄に当たる(E2E-CMP S0060・決定的・両モード)
- 状態: 再現済み
- 確認: e5c085382(2026-11-25)
- 属性: 木に材料なし
- 運用: 回避の手は未確認(読み返しの検知が正しく赤にする = 誤った緑にはならない。"x" は別の欄に入る)
- 優先度: 低 — SE3(375x667 の小画面)だけ。iPhone 13・Simulator では出ていない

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

### OI-387 Android の Flutter で、木に残る覆い(非モーダルの常駐シート)の裏の行への検証が注記なしの ✅
- 状態: 再現済み
- 確認: c38ddf4f1(2026-11-26)
- 属性: 木に材料なし
- 運用: 要注意 — 覆いを開いたまま裏の行を検証しない(先に閉じる)
- 優先度: 中 — 既定の経路の誤った成功(注記なし)

出典: 探索的テスト(2026-11-25・3周×7担当・`_work/explore-20261125/findings-r<周>-<担当>.md`)
- 観測: E2EY-Flutter の Android「引き伸ばせるシート」(sheet=half)で、裏の `#row_main_10` への `tap` がシートの行 `#queue_row_01` に当たって ✅(DSL 1/1・MCP 2/2×3担当)。注記は `occluder-naming-suppressed` だけで覆いの警告は無い。同じ画面の View・RN は「was not touched: its centre is covered by #queue_row_01」で断る。裏の行への `exist` / `textIs` も 12/12 注記なしの ✅(RN は `covered-by-front-element` 付き・View は赤)
- 原因(観測済み): 画面の 30 要素は全部 `renderer=virtual`・`renderHost=3`・`inOverlayWindow` なし。`OccluderNaming.mayName` の申告の枝(両方 virtual・同じ土台)で名指しを抑えた(DR-230)。**この画面では葉の行どうしの z の向きが実際の塗り順と一致していた**(対象 z=45 < シートの行 z=57)が、E2EX-Flutter の FAB の画面(DR-230 の元になった誤りの名指し)では逆だった = Flutter の木の z は画面によって合う・合わないがあり、木からは見分けられない。検証の注記の段(`stageCoveredByFront`)は `paintOrderIsReal` が前提で、Android の Flutter では素通り(DR-230 より前から)。Flutter のダイアログ・メニュー・ボトムシートは裏を木から外すので、この形は木に残る常駐シートだけ
- 処理(2026-11-25・要判断をおすすめの案で): tap の側は、名指しを止めた出口でも相手を名指さない注意を出すようにした(DR-230。DSL の緑の tap の注記 `TapTargetGeometry.unnamedCoverCaution`・失敗後の案内・MCP の注記)。残るのは検証の側: `stageCoveredByFront` は塗り順のある木が前提で、Android の Flutter の木は塗り順かどうかを見分けられない(木に材料なし)
- 測定(2026-11-25 夜・手元 Emu -01・E2EY-Flutter の Android・半分のシート): 裏の `#row_main_10` への `exist` は可視性検証の所要が 0ms(ボタンは V9 の足切りで画素を読まない = 検証の段に材料が届いていなかった)。**木の外の材料(画素)で手前を決められる**: 端末のスクリーンショットの `#row_main_10` の枠(1280×168)を OCR で読むと「キュー02」(重なるシートの行 `#queue_row_02` のラベル)、覆われていない `#row_main_06` の枠は「本文 06」(自分のラベル)
- 処理(2026-11-25 夜): 塗り順の分からない木では、検証の V3 で「対象の中心に重なるラベル付きの別の要素(祖先・子孫は除く)があれば、対象の枠を OCR で1回読み、自分の文字が読めず重なる要素のラベルが読めたら注記 `covered-by-front-element-read-on-screen`」を足した(**新しい検知なので警告から** = 合否は変えない。OCR の段が無効なら撃たない。どちらのラベルも読めなければ何も言わない)。同じ画面で注記が付くことを確認(ステップの説明にも文が出る)。**既存の資産の全数での誤検知の確かめは次の回帰で行う**(対象は塗り順の分からない木 = CMP・Flutter・SwiftUI の全 SUT)
- 確かめ(2026-11-26・b1b4e83 + 作業ツリー・手元 Emu -01): 同じ手順(半分のシート → 裏の `#row_main_10` へ `exist` と `tap`)を `fleetest run-file` で1本回し、`exist` に「描かれている文字は重なる別の要素のもの」の注記、`tap` に覆いの注意が出た = 記述どおり。残りは回帰での全数の確かめのまま
- 検証の所要(11/26): 台帳の読み 約5分 + 一時シナリオを書いて `run-file` で1本 約3分(実行 37 秒。`android` のプロファイルは4台の機械にまたがるが、1本なら手元の1台だけで回る)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): 材料(画素の OCR)は入っている。残りは全体の回帰での誤検知の確かめだけ
- 全体の回帰(2026-11-26 夕・489cb16・4 台・24 対象・1,189 本・全部緑。iOS は inapp-boost と Android): 注記 `covered-by-front-element-read-on-screen` は 0 件 = 塗り順の分からない全 SUT での誤検知の確かめが済んだ。警告を赤へ上げるかはユーザーの決定待ち
- xcuitest モードの全体の回帰(2026-11-26 夕・652aa2c・594 本): 注記は 1 件だけ、緑のシナリオ(E2EX-RN のナビゲーション S0010)で、詳細画面の「次へ」の遷移の直後の `select "#txt_detail_id"` に付いた(次の `textIs` には `stale-frame-text-visible` = 切り替え途中の古い絵を読んだ一時の形)。**赤へ上げるなら、絵が古いかの判定(`StaleFrameDetector`)と組んで、古い絵では言わない形にしてから**(このまま上げるとこの緑が赤になる)
- 処理(2026-11-26 夜・DR-235): Android の Flutter の debug / profile のビルドでは、アプリの VM サービスの塗り順(Android ブリッジ v154 の `POST /semanticsorder`)で手前を決めて、tap の注記と赤の案内が覆いを名指す。同じ手順の陽性対照(`E2EY-Flutter/scenarios/_disabled/91_半分のシートの裏の行の名指し.swift`)で、裏の `#row_main_10` への tap に「covered by #queue_row_02」、後続の赤に同じ名指しが出た(手元 Emu・1本)。MCP の `ft_tap` も同じ画面で「#queue_row_02 is drawn over the center of #row_main_10」と名指す(新しいプロセスで確かめた)。release のビルドは今のまま
- 処理(2026-11-26 夜・DR-235): 検証の側も、Android の debug / profile のビルドでは塗り順の答えで覆いが手前なら注記 `covered-by-front-element-from-semantics`(合否は変えない。ラベルの無い覆いでも言える)。一時シナリオで、裏の `#row_main_10` への `exist` にだけ付き、覆われていない `#row_main_06`・シートの行 `#queue_row_02` には付かないことを確かめた。Flutter の Android の3スイート 135 本で発火 0。残りは release のビルド(OCR の注記だけ)と、警告を赤へ上げるかの判断
- 2026-11-26(ユーザー決定「おすすめで」): 赤へは上げない。xcuitest の回帰の1件は、その回に古い絵の印(`stale-screenshot`)が立っていなかった = 既存の古い絵の判定では消せない形。上げるなら、遷移の途中の絵をその場で古いと言える材料を先に測る
- 原因を測って直した(2026-11-28・手元 Sim 8台・E2EX-RN・xcuitest): xcuitest の回帰の1件と同じ形(詳細の「次へ」の直後の `select "#txt_detail_id"`)は、今は 60 回中ほぼ毎回付いた。直後の木には新旧のページの同じ `#txt_detail_id` が並び、`select` は最初に一致した**古い実体**(id=2・(-105,132 370x17) = 画面の左へはみ出し)を対象にし、新しい実体(id=3・(16,132 370x17))の文字を覆いと読んでいた(読む瞬間の枠を一時的な足跡で測った)。撮り直し(8/8 同じ読み)・古い絵の判定(0/8 働かない)・「候補の側だけがはみ出し」の条件(8/8 付いたまま)では見分けられず外した。覆いの読み(`coverDrawnOver` = 検証の注記と撃つ前の断り DR-234 の両方)で、**同じ id・同じ大きさで、どちらかが画面の縁からはみ出した2つの実体**(`isTransitionTwin`)は覆いにしない(id の一致だけでは除かない = 使い回しの id の本物の覆いは画面の中なので今までどおり。単体テストの反例で固定): ナビゲーションは 8/8 緑で注記 0、貼り付く見出しの撃つ前の断りは 6/8 で残る。赤へ上げるかは、全体の回帰で誤検知を数え直してからユーザーの決定
- 残り(コードレビュー 11/28): 幾何だけで覆いを名指す経路(`OcclusionGeometry.overlayCovering`・`TapTargetGeometry` の名指し)は同じ遷移の2つの実体を除いていない(未測定 = 出る画面を見ていない)。`select` が遷移の途中で古い実体を選ぶこと自体は別の形(同じ id が2つ並ぶ間の解決)
- 検証の所要(11/28): 頻度の確かめ(60 回)約5分 + 3案を測って外す 約30分 + 読む瞬間の枠を測り原因を特定・テスト・変異・8台の確かめ 約40分
- 追記(探索 2026-12-04): (関連): r1-amax F5(OI-529)は Flutter の Android の畳んだシートの裏の行への `tap(scroll: .down)` の形。同型(探索 2026-12-04 の r3-phys の対象外の記録 = 材料の無い覆い): Android の Flutter(Pixel 4a)で半分のシートの裏に入った背面の `tap("#row_main_09")` が「中心が別の要素に覆われているかも」の注記付きで ✅・シートの `queue_row_02` を押した(`player=queue:queue_row_02`・1/1)

### OI-327 XCUITest の木で容器が全画面に申告され、スクロール容器の下端で切られたボタンへの `tap(scroll: .down)` が払わずに押して飲まれる
- 状態: 再現済み
- 確認: 7521d189b(2026-11-21)
- 属性: 木に材料なし
- 運用: 回避可 — 押す前に `scrollTo` で容器を送る(inapp-boost は押せる)
- 優先度: 中 — 作成時(MCP = XCUITest)の判断を誤らせる。本番の既定(inapp-boost)は押せる

出典: シナリオ作成の評価 5回目(2026-11-21・`_work/scen-eval-20261121/`。作成 80 セッション・406 本・本番 116 回・延べ 633 本・緑 598。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・本番のログは `logs/run-*.log`)
- 観測(本番 9 回): SUT Store iOS の登録直後のアカウント画面で `exist("#btn_logout")` が `text visibility check failed (on screen): present in the tree but not visually visible [notRendered] no legible text is drawn in the element's area`(sutstore_ios 3・r2_sutstore_ios 3・hk_sutstore_ios 3。M1Ultra と手元 Sim -08)。失敗時の木: `other scroll (0,188 402x538)`(下端 726)・`button "ログアウト" id=btn_logout (16,717 370x43)`・`staticText "ログアウト" (166,728 70x24)`。スクリーンショットはカードの上端だけで文字が無い = **検証は真陽性**(文字は容器の枠の外)
- 作成時(XCUITest・検証なし): `exist` は緑。hk_sutstore_ios の住所フォームの `#btn_save`(下の staticText の高さ 4pt)は `tap` が飲まれて次の検証で赤、`tap("#btn_save", scroll: .down)` も効かず `swipe(.up)` で回避(AI の記述「既に画面内と判定され scroll が発火しない」)
- 推測: ①文言が「容器に切られている・送れば出る」を言わないのは、遮蔽の判定が祖先の容器の枠を見ていない ②`scroll:` が「画面内」を画面の枠だけで判定し、祖先の容器の枠で切られた要素を到達済みと扱う
- 次の一手: 同じ画面で ①in-app と XCUITest の木で `#btn_logout` の祖先にその scroll 容器が居るか ②`tap(scroll: .down)` が払うかどうか(ログ)③遮蔽の判定がどの段で notRendered を出したか、を測る
- **測定(11/21 06:5x・手元 Sim -05・SUT Store iOS・`_work/scen-eval-20261121/logs/m327-*.log`)**: 登録直後のアカウント画面の in-app の木(`fleetest snapshot --json`)で、スクロール容器 `other scrollable (0,188 402x538)` は depth 8、`#btn_logout (16,717 370x43)` は depth 10、ラベルの `staticText "ログアウト" (166,728.7 70x24)` は depth 11 = 容器の子孫で、ラベルは容器の下端 726 の完全に外。`tap("#btn_logout", scroll: .down)` は inapp-boost・xcuitest とも払わずに押せてログアウトした(押す側は問題なし)
- 原因(①・観測): 可視性検証の赤は真陽性。赤の文言(`stageFMRed`)は木から言える「容器の枠の外にある」を足さない
- **測定 ②(11/21 07:1x・同じ Sim・住所フォーム・`logs/m327b-*.log`)**: キーボードを閉じた後の `exist("#btn_save")` は両モードとも可視性検証の notRendered で赤(in-app の木: 容器 `other scroll (0,188 402x618)` = 下端 806・`#btn_save (16,789 370x48)` の中心 813 は外・ラベルは高さ 4pt / XCUITest の木: 容器は `scrollView (0,0 402x874)` で全画面・ラベル `staticText "保存" (187,801 28x4)`)。`tap("#btn_save", scroll: .down)` は **xcuitest は払わずに押して ✅、保存されずに次の検証で赤(1/1)**、inapp-boost は保存できた(1/1)
- 原因 ②(観測): XCUITest の木では容器が全画面に申告され、ボタンは画面の中に見える。切られている材料はラベルの高さ(4pt)だけ = `scroll:` は到達済みと判断して中心(容器の外)を押す
- ①(可視性検証の赤が「容器に切られている」を言わない)は直した(赤に「要素の中心が属するスクロール容器の枠の外 = scrollTo で送ってから確かめる」の事実を足した。判定は変えない。11/21 に同じ画面で文言を確認)
- 同じ材料の別の影響(11/22 に測定・Sim -06・E2E-CMP の入力画面で複数行の欄に打った直後): XCUITest の木は CMP の全画面の容器 `scrollView (0,0 402x874)` が下端まで残るので、キーボードで窓が縮んだ判定(`KeyboardOcclusion.windowResizedAboveKeyboard`)も立たない(in-app の木は最下端 538 = キーボードの上端で立つ)。DSL の not found の文言は `KeyboardWait.isShown` で「縮む作りなら消えうる・先に hideKeyboard()」を添えるようにした(判定は変えていない)
- 次の一手(②): XCUITest の木で「ラベルが要素に比べて極端に切られている」を到達の判定に入れるかは、既存の SUT と実アプリのコーパスで反例を見分けられるか確かめてから(MN-108)
- 評価 6回目(11/21・`_work/scen-eval-20261121b/`): hk_sutstore_ios の本番 M1Ultra 0/4(登録直後の `exist "#btn_logout"`・赤の文言は「容器の外」を言う = ①の直しが効いた)・作成時の `#btn_save` の飲まれ(hk_sutstore_ios・r8_order_ios)。e2ey_rn_ios で入れ子のリストの下端のカードへの `tap(scroll: .down)` も同じ形で飲まれた
- 評価 7回目(11/22・`_work/scen-eval-20261122/`): hk_sutstore_ios の本番 M1Ultra 1 本(赤の文言は「容器の枠の外」を名指し = 正しい赤)・作成時の `#btn_save` の飲まれ 2 セッション
- 測定(2026-11-25・手元 Sim・E2E-CMP の入力画面を xcuitest モードで1本・XCUITest ランナーに一時的な記録を足して測った): XCTest のスナップショットの `visibleFrame` は取れるが、CMP の全画面の容器 `scrollView (0,0 402x874)` には枠と同じ全画面を返す(217/217)。枠と違ったのはキーボードの窓の中・画面の縁で切れたノードだけ = 容器の窓を言う材料にならない
- 材料の候補の測定(2026-11-25 夜・固定の実アプリのコーパス 55 画面): 押せる要素(button・link・cell・clickable。高さ 20 以上)の中に収まる文字の子で、高さが床(`TapTargetGeometry.minimumVisibleTapExtent` = 8 pt × 密度。DR-231 と同じ床)未満のものは **0 件** = 「子の文字の枠だけが床より細く切られている」は実アプリの普通の画面では出ない(反例なし)。正例(縁で切れたボタン = SUT Store の住所の保存・高さ 4pt)もコーパスには無い。次の一手: この形を `tap(scroll:)` の到達の判定(XCUITest の木)に足す前に、正例が出る SUT の画面(xcuitest モード)と、文字の小さいボタンの反例を同じ材料で見分けられるかをデバイスで確かめる
- 正例を探した(2026-11-26・手元 Sim -08・XCUITest の木): E2EY-RN の入れ子の一覧の下端のカード(評価で `tap(scroll: .down)` が吸われた形)は、XCUITest の木でも容器 `list_nested` の枠が正しく(下端 858)、カード(下端 921)が容器の外へはみ出すと木から言える = 「子の文字の枠だけが細い」形ではない。E2EY-CMP の同じ画面は容器の枠が正しく、外のカードは木から落ちる。自前の SUT(E2E・E2EX・E2EY の CMP)に、全画面の容器の下端でボタンが半分切れる画面は無い = 正例は外部の SUT Store の住所のフォームだけ。判定に足すのは、正例の画面を自前の SUT に足すか、SUT Store で測ってから
- 再現(2026-11-26・b1b4e83 + 作業ツリー・手元 Sim・xcuitest モード): 登録 → 住所を入れて閉じる → `tap("#btn_save", scroll: .down)` を `fleetest run-file` で回し、同じ形(容器 `scrollView (0,0 402x874)`・`button "保存" (16,789 370x48)`・中の `staticText "保存" (187,801 28x4)`)で注記なしの ✅・保存されず次の検証で赤 = 記述どおり
- 処理(2026-11-26・**警告から**): 中の文字の子だけが床(`minimumVisibleTapExtent`)より薄い押せる要素に、容器の縁が木に無いまま切られている疑いの警告を足した(`TapTargetGeometry.collapsedLabelInside` → 警告の連鎖の `collapsedLabel`。DSL と MCP が共有・Android は「たぶん押せている」の弱い文言)。実アプリのコーパスの発火は1件(Android の画面の最下端で切れた行 = 真陽性)。同じ画面で tap の ✅ に警告が出ることを確認。**払う・寄せる(合否や動きを変える)のはまだ** —— 回帰と作成の評価で誤検知が出ないことを見てから
- 検証の所要(11/26): 一時シナリオを書いて `run-file` で4回(書き方の誤りの直しを含む)約25分 + 警告の実装・コーパス・変異 約30分 + デバイスでの確認 約5分。`run-file` は `--scenario` を付けないとプロファイルの全台を起動する(本数が分からないので絞らない。今回は5台)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): 材料(中の文字の子だけが薄い)は 11/26 に警告として入れた。送ってから押す動きに上げる前に、送った後に文字の枠が伸びるか(画面の反応)で確かめる形が候補
- 全体の回帰(2026-11-26 夕・489cb16・4 台・24 対象・1,189 本・全部緑。iOS は inapp-boost と Android): 11/26 に足した中の文字が潰れた警告は1件だけ = E2EX-CMP の Android の貼り付く見出しの下で本当に切られた行(高さ 50px・ふだん 168px・文字の子 2px)で、Android の弱い文言どおりタップは効いた(真陽性)

### OI-279 CMP の iOS で、要素の中心への XCUITest のタップが効かず、作成時に誤った欠陥の起票・座標のシナリオを生む
- 状態: 再現済み
- 確認: 657e032d1(2026-11-19)
- 属性: 木に材料なし
- 運用: 回避可 — 本番(inapp-boost)では効く。作成時は ft_start_run で確かめる(DR-196)
- 優先度: 中 — 作成ループで誤った判断を招く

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
- 2026-11-26: ②は OI-327 と同じ材料で、タップに警告が付くようにした(`collapsedLabel`。動きは変えない)。①(検索バー)は材料なしのまま
- 検証の所要(11/26): OI-327 と同じ回(②の再現と警告の確認)。①は試していない
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): ②は OI-327 と同じ材料で警告を足した(11/26)。①は in-app ブリッジで UIEvent の届き先を記録する計測の部品を足せば、XCUITest の合成タッチがどこで落ちるかを測れる(未着手)

### OI-238 Flutter の iOS で、back() の縁の払いが戻らないのに、注記付きの ✅ を返す(どの画面でも。inapp-boost 42/42・xcuitest 12/12)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-16)
- 属性: 木に材料なし
- 運用: 回避可 — `tap("#btn_back")` で戻る(既存の 01_ナビゲーション の書き方)
- 優先度: 低 — 注記が「効かなかったかもしれない」と言い、後続の検証で赤になる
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

### OI-245 iOS の hideKeyboard が背景のタップで閉じられない複数行の欄では、続けて送る Enter が欄に改行を入れて値を変え、それでも閉じずに赤(E2EY-CMP の iOS の `#field_title`・6/6)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-16)
- 属性: 木に材料なし
- 運用: 要注意 — 欄の値が変わる(hideKeyboard を繰り返すたびに改行が増える)。失敗文は「Enter の後に欄の値が変わった」と事実を言う。複数行の欄では hideKeyboard を使わず、アプリの閉じるボタンを押す
- 優先度: 中 — 赤になるが、テスト対象の画面の状態を変えてしまう

出典: 59周目 iultra F1(M1Ultra の iPhone 18 Pro 6台・inapp-boost)。同じ画面の SwiftUI と Flutter の単一行の欄は背景のタップで閉じず Enter で閉じて ✅
- 経緯: 「焦点の欄の型が `textView` なら Enter を送らない」で直した(DR-185・0.22.1)が、iOS の Compose Multiplatform は1行の欄も `textView` で出すため、背景のタップで閉じず Enter で閉じる1行の欄(sut-ec-mobile の住所フォーム)で hideKeyboard が失敗する退行になり、取り消した
- 材料が無いこと: 木の型では1行と複数行を見分けられない(E2E-CMP の iOS の `#field_single`(singleLine)も `textView`)。枠の高さ・ラベルで決める形は推測になるので取らない
- 測った(11/16・E2E-CMP の iOS の `#field_single`・`#field_password`・`#field_multiline`): 型は XCUITest の木(MCP)でも in-app の木でも3つとも `textView`。焦点を持つ実体は3つとも Compose の `OverlayInputView` で、入力の特性(`UITextInputTraits` = リターンキーの種類・キーボードの種類)を持たない(in-app ブリッジに一時的に足した診断で確認)。打った文字を受ける UIKit の部品も無い = UIKit の側からは1行か複数行かを読めない
- 測った(2026-11-25・手元 Sim・xcuitest モード・XCUITest ランナーに一時的な記録を足して、木の要素の本当のクラス名・基の型・特性(traits)・追加の属性の全部を記録): E2E-CMP の `#field_single`・`#field_password`・`#field_multiline` と E2EY-CMP の `#field_title` は全部 `AccessibilityElement`(基は `UIAccessibilityElement`)で、特性の値も同じ(焦点の有無で2つの値を行き来するだけ)。E2E-Flutter の `#field_single`・`#field_multiline` も同じく `TextInputSemanticsObject`・同じ特性の値(パスワードだけ型 50)。追加の属性は 5004 のクラス名だけ = XCUITest の側にも1行か複数行かの材料は無い
- 次の一手: 直さない(in-app・XCUITest のどちらの側にも材料が無い)。Compose / Flutter が1行か複数行かを申告するようになったら見直す
- 探索 2026-11-25(`_work/explore-20261125/findings-r1-im4.md`・`findings-r2-im4.md`): 同じ形が他の SUT の複数行の欄にもある(E2E-iOS・E2E-Flutter・E2EX-iOS・E2EX-Flutter の `#field_multiline`。E2E-Flutter は 5/5)。E2EX-CMP の数字・パスワードの欄の赤は、SUT がこの2欄に `singleLine = true` を付けていない = Compose では複数行の欄(Enter が改行を入れる)で、欄の種類のせいではない(SUT 側。ui-contract-wave2.md:87-89 は複数行と書いていない)。E2E-CMP が緑なのは InputScreen.kt:54 が背景のタップで `clearFocus` するため。手の順は `executeIOSHideKeyboard`(StepExecutor+DirectActions.swift:966)・`closeKeyboardByTappingOutside`(:1130)で、Done を探して無かったことは文にも結果にも残らない。CMP と Flutter の木は焦点(`focused`)を出さないので、Enter が欄に改行を入れて値が変わっても失敗文に「値が変わった」が付かない(SwiftUI は付く。`focusedValueChanged` :1112)
- 棚卸し(2026-11-25 夜): 新しい材料なし(Compose・Flutter は1行か複数行かを申告しない。直さない)
- 材料の測定(2026-11-26・手元 Sim・xcuitest モード・スクリーンショット): キーボードの改行キーの表示は欄の動作を写すだけ。CMP の `#field_single`(検索の動作)= 🔍、`#field_password`(1行・動作なし)と `#field_multiline` = どちらも ↵。Flutter も `#field_single` = 🔍・`#field_multiline` = ↵(パスワードはキーボードが絵に写らない)。XCUITest ランナーは木からキーボードのキーを外す(`BridgeRouter+Snapshot.swift:173`)。→ 動作の無い1行の欄と複数行の欄を見分けられない = 材料なしのまま
- 検証の所要(11/26): 約6分
- 近縁(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r1-ilocal2・r3-ilocal2 F3): E2EX-CMP の iOS の1行の欄(`#field_second` が textView で出る)で `type` + `pressEnter()` の後の `hideKeyboard()` が「tapping (25, 462) above the keyboard did not close it, and then sent Enter …」で赤(1/1)。入力つきダイアログでも 8/8 赤で、Enter が欄に改行を入れて値を汚す。E2EX-Flutter の DSL と CMP の MCP では同じ背景のタップでダイアログごと閉じる(Flutter は後続の `tap("保存")` が 3/3 赤)
- 追記(探索 2026-12-04): 再発(探索 2026-12-04): r1-ilocal(E2E-Flutter の iOS の `#field_multiline` で type の後の `hideKeyboard()` が「tapping … above the keyboard did not close it, and then sent Enter … did not close it either」で赤・-01 1/1。E2E-iOS(SwiftUI)の `#field_multiline` で赤 + 「a newline was probably added」・-02 1/1。E2EY-CMP の A8 `#field_title` で同じ赤・-02 1/1 = 原形)・r1-phys(iPhone SE3 実機・xcuitest モードの E2E-iOS(SwiftUI)横向きで `type("#field_multiline","m1")` → `hideKeyboard()` が「tapping (125, 34) above the keyboard did not close it, and then sent Enter …」で赤・欄の値が "m1 " に変わった・1/1)。関連: 数字キーパッドの欄の Enter の直し(12/4)・入力バーの点の待ちの直し(12/4。入力バーが inputAccessoryView の画面の hideKeyboard)。

### OI-163 キーボードの下の欄への clearInput の時間切れ・タブの下の行への tap・上端の一覧の scroll: が引っ張って更新を走らせるほか
- 状態: 再現済み
- 確認: 4605aa35(2026-11-03)
- 属性: 木に材料なし・低頻度
- 運用: ①再実行で吸収 — 残るのは撃たずに断り続けて時間切れの赤(xcuitest 経路で 8 回中 1〜2 回・壊さない)。先に `hideKeyboard()` で閉じれば出ない ④回避可 — 既定の inapp-boost モードの DSL では出ない(xcuitest モードと MCP だけ) ⑥要注意 — 押されずに ok・後続で赤 ⑩回避可 — 上端に居ると分かっている一覧への読むだけの `select` / `notExist` には `scroll:` を書かない(書くと端の確かめの払いで更新が走り、続く検証が赤) ⑫再実行で吸収(run の制御) ⑯⑱合否に響かない(文言)
- 優先度: 中 — ⑥押されずに ok(後続で赤。11/7 は 0/6)

出典: `_work/explore-20261103c/findings-*.md`(8周目・11/3)。**重いもの**: ①iOS の CMP で、キーボードの下に隠れた欄への clearInput が、焦点のある別の欄を書き換える形(kbd F3)は 11/3 の直しで 16 回中 0 回。残るのは撃たずに断り続けて時間切れの赤(xcuitest 経路で 8 回中 1〜2 回・壊さない。11/7 は 0/12)④iOS の CMP の xcuitest モードと MCP で、タブの下に潜った行への tap がメディアのタブを押す(cover F4。試して取り消した直し: 「木の順で奥の操作できる要素が中心を含み、ヒットテストが当たらないと断言したら覆いとして送る」= E2EY-CMP の xcuitest で 8/8 赤のまま。送った後の木では行がタブから外れて見えるのに撃つとタブに当たる = 木の行の位置が描かれた位置とずれている疑い)。**その他**: ⑥Android の RN でタブの下の行を送って外してから押す tap が飲まれて ok(cover F3・慣性の疑い。11/7 は 0/6)⑩Android で上端に居る一覧への `select` / `notExist` の `scroll: .up` が、端を確かめる払いで「引っ張って更新」を走らせる(scroll F1・Android の 4 SUT で 14/14。続く `textIs` が `refresh=2` で赤)⑫決定的に赤のシナリオだけで健全な端末が離脱する(run F1。別のデバイスでも落ちたシナリオの赤は数えない = `ScenarioFailureWitnesses`。各シナリオを1回ずつ回す初回の run で赤が多いと離脱する形が残る = 区別の材料が無い)⑯アプリが欄を空にした後の type に「the field already held」の事実と違う注記(kbd F4。11/7 は 0/7)⑱Flutter の iOS の secure 欄の後の hideKeyboard が「still shown」(land F4。11/7 は 0/10)
- ③は OI-170 へ(塗り順の無い木では中心を撃ち、後続の赤の文で直し方を言う = 11/5 の決定)
- 11/7: ④の XCUITest の木のタブの枠の高さの揺れ(24/42/48)は送った位置で決まる(同じ静止画面は同じ高さ)。タブの下端は最初の行の上端と一致し、描かれたタブは 48pt = 木に材料なし
- 11/7: ⑩上端の一覧(4 SUT)は子の行の preorder が y 昇順。RN の反転チャットは y 降順で申告が上下鏡映、CMP の reverseLayout も y 降順だが申告は正しい = 木の材料で鏡映と正しいを分けられない。試して取り消した直し: 申告だけで端と確定する(E2EY-RN の Android で過去の行を1本も払わずに赤 2/2)
- 棚卸し(2026-11-25 夜): 新しい材料なし(小項目ごとの材料は従来の記載のとおり)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): ④(CMP の xcuitest の木の行の位置のずれ)は重なりの無い所でも対象の枠を OCR で読むしかなく、押す前の OCR を絞った決定(11/10・DR-233)を変えることになる。⑩は Android のブリッジが別プロセスで `canScrollVertically` を呼べない = 材料なし

### OI-161 横向きの低い一覧で maxSwipes が足りない・Flutter のはみ出した欄の帯を押しても当たらない・覆いが押せない型のときの警告
- 状態: 再現済み
- 確認: コミット未記録(2026-11-03)
- 属性: 木に材料なし・低頻度・据え置き
- 運用: ①回避可 — `maxSwipes:` を上げる ⑧要注意 — 何も起きずに ok・後続で赤 ⑪合否に響かない(警告だけ)
- 優先度: 中 — ⑧何も起きずに ok・他は回避可か文言

出典: `_work/explore-20261103b/findings-*.md`(7周目・11/3)。①横向きの低い一覧で1回の送りが行の高さを下回り既定の maxSwipes で届かない(ascroll F1)⑧Flutter の横向きで Column からはみ出した欄の、木の上では覆われていない帯(タブの上の 32px)を押しても何にも当たらない(親の箱の外の子へ Flutter のヒットテストが届かない)= 覆われた対象の見えている部分を押す tap は注記付きの ok のまま何も起きない⑪覆いの最前面がタブの中の文字(押せない型)のときは、見えている部分を押す扱いに入らず従来どおり警告して中心を撃つ(押せる祖先へ持ち上げる案は、祖先の復元が preorder+depth で行・包む祖先・無関係のボタンを拾うので外した)
- 11/4: ①の型の追加の観測: M1Max の Emulator 4 台・横向きで、貼り付く見出し・グリッド・伸縮するヘッダの探索が 12/12 赤(「still moving … raise maxSwipes」。HEAD の対照は無し)
- 11/7: ①払いは容器の高さの 69%(88px)・送り量 ≈ 指の移動 − タッチの遊び 24px・行は 168px で容器より高い = 行が容器より高い低い一覧の形。直すなら払いの長さ
- 11/7: ⑧レンダーツリー(debug ビルドの `debugDumpRenderTree`)で欄は Column の箱の完全に外にあり、a11y の木には出ない(座標で直接撃って 6/6 無反応)
- ③④(払いの始点の形)は OI-58 へ
- 評価 8回目(11/23): 縦向きでも、作成(MCP)では届き本番(inapp-boost)では届かない形が出た。11/23 に `maxSwipes:` を動いた距離で数えるよう直した(容器の長さに満たない払いは動いた割合だけ数える・最大で上限の2倍。`ScrollSearchBudget.weight`)。①の形(1回 88px・容器 218px = 比 0.4 → 0.5 本と数える)では届く距離が2倍になるだけで、60 行の一覧の端には既定の回数で届かない(所見の `maxSwipes: 150` が 75 相当になる見積もり・デバイスでは未確認)= ①は残る
- 棚卸し(2026-11-25 夜): 新しい材料なし
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): ⑪は両ブリッジが本当の親(kept parent)を持っているのに `keptDepth` だけ送っている(`BridgeSnapshotThinning.swift` の keptParents)= 親の ref を送れば材料になる(ワイヤの変更・版上げ)。⑧(Flutter の Column の外の欄)は外から当たり判定を聞く手が無く、押した後に焦点・キーボードが出たかで見るのが材料
- 再発(2026-11-30 午後・6周目の alocal・手元の Emulator): ①E2EY-Android(View)・E2EY-RN の A9 で半分のシートを開いたまま背面に `scrollTo("#row_main_25")` が「scroll area reached its end」で赤(DSL 各 1/1・MCP 1/1。13周目 amax F2 と同じ形・44c17b720 でも変わらない)②E2EX-Android の横向きで縮んだボトムシートを開いたまま `tap("#row_sheet_25", scroll: .down)` がシートを閉じて赤(1/1・注記「the swipe started on #touch_outside」。縦・暗い外観・大きい文字は緑)
- 追記(探索 2026-12-04): ①再発(探索 2026-12-04): r1-alocal(E2E-Android の `#nav_scroll` を横向き・`tap("#row_40", scroll: .down)` が一覧の高さ 158px の容器を 80px ずつ送り 15 本で尽きて赤・emulator-5558・1/1)・r1-amax(横向きの E2E の低い一覧(高さ 104〜158px)で CMP・RN が maxSwipes 不足の赤・Flutter と View は緑)・r2-aultra(E2E-CMP 横向き + 大きな文字で `#list_rows` が高さ 66px になり `tap("#row_25", scroll: .down)` が 35px ずつしか送れず maxSwipes 8 で赤・1/1。失敗文は既に払っている `#list_rows` をさらに scrollFrame に勧める = OI-192 の近縁)。④再発: r1-ilocal(E2EY-CMP の iOS・A9 で sheet=half のまま `tap("#queue_row_21", scroll: .down)` が背面の一覧 (0,192 402x291) を送って端まで行き、逆走査の後に赤・1/1。失敗文は `#list_queue` も言わない = 「容器が複数のときの案内」(12/4 に直した) の形)。⑧再発: r1-aultra(E2E-Flutter の Android 横向きで、Column からはみ出してタブの下に一部だけ見える `#btn_input_clear` への `tap` が ✅(注記「closed the keyboard … the target was collapsed, covered by a bar …」)なのに入力は消えず、続く `textIs("single=")` が `single=abc` で赤・BOTTOM OVERFLOWED BY 241 PIXELS・-03・DSL 1/1)。

### OI-156 iOS のテキストの可視性検証が、SwiftUI・CMP・Flutter のボタンは縁で切れていてもタブバーの下でも読まずに緑にする
- 状態: 再現済み
- 確認: 0a67f89b(2026-11-04)
- 属性: 木に材料なし
- 運用: 回避不可(見逃し) — SwiftUI・CMP・Flutter のボタンがタブバーの下・縁で切れていても、テキストの可視性検証は緑にする。押した後の結果を確かめれば、押せないことは赤にできる
- 優先度: 中 — ボタンの見えにくさの見逃し(回避不可)。押した後の確かめで補える

11/3 の7周目の探索(vis F2・F3)。Android と iOS の行(セル)は直した(`OcclusionEligibility.sameLabelTextDescendant` / `isLabelledRowWithoutText`)。UIKit と RN のボタンは、in-app ブリッジがタイトルとして描いている文字を申告する(`ElementInfo.drawnTitle`・iOS v308)ようにして直した(`OcclusionEligibility.drawsOwnTitle`)
- 残り: SwiftUI・CMP・Flutter のボタンは、描かれない説明文をラベルに持つアイコンのボタンと文字のボタンを木で見分ける材料が無い(描かれた文字を申告できない)
- 関連(2026-11-25 夜): 塗り順の分からない木で、対象の中心に重なるラベル付きの別の要素の文字が対象の枠に描かれていれば注記を付ける検知を足した(`covered-by-front-element-read-on-screen`・OI-387)。タブバーの項目が対象の中心に重なる形はこれで注記が付く見込み(未確認)。縁で切れた形は、文字のボタンかアイコンのボタンかを木からも画素からも決められない(据え置き)
- 材料の見直し(2026-11-26・コードと API の読み、デバイス未測定): SwiftUI・Flutter はボタンの文字が絵として描かれているかを分ける材料が無い。CMP は iOS のアクセシビリティ要素が文字の子を分けて持つかを E2EY-CMP のボタンの画面で記録すれば分かる(未測定)
- 2026-11-26(記述の訂正): CMP の文字のボタンは同じ文字の子(`staticText`)を持つので、11/3 の `sameLabelTextDescendant`(V5)で子の枠を読む = 縁で切れた CMP のボタンは赤になる(実例: 11/26 の sut-ec-mobile の `#btn_save`(xcuitest)・11/22 の `#btn_logout`(inapp-boost)が notRendered の赤)。材料が無いのは文字の子を持たないボタン = SwiftUI・Flutter(11/26 の in-app のダンプで Flutter のボタンは子に文字が無くラベルが自分に畳まれる)と CMP のアイコンのボタン(描かれない説明文 = 読まないのが正しい)
- 検証の所要(11/26): コードと既存の観測の突き合わせ 約5分

### OI-408 Android の View・CMP で、ボトムシートを開いたままの `scrollToTop()` が画面中央からの払いに落ちてシートを閉じ、注記なしの ✅
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 木に材料なし
- 運用: 回避可 — シートの中を送るときは `scrollFrame:` でシートの一覧を名指す(付ければ閉じない 3/3)
- 優先度: 高 — 注記なしで画面の状態を変える(後続の検証が無ければ緑)

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r2-aultra F1・r3-alocal M2(原因の測定と補足)
- 観測: E2EX の `#nav_sheet` → `#btn_open_sheet` の直後の `scrollToTop()` が 1.7〜2.3 秒・✅・notes 無しでシートが閉じ、`exist("#txt_sheet_title")` が赤(M1Ultra Emu の View 2/2・CMP 2/2・Flutter 0/2・RN 0/1。`scrollDown ×3` の後でも View・CMP は同じ。`scrollDown(repeat:3)` だけならシートは残る)。手元 Emu-02 の View で同じ形(r3-alocal)
- 原因(観測): `executeDirectScrollToEdge`(`StepExecutor+DirectActions.swift:196〜`)の容器は `scrollContainerElement`(`StepExecutor+ScrollFrame.swift:343-371`)で決まり、未指定なら「scrollable で枠が画面の中心点を含む」(:357-358)。View のシートの一覧 `#recycler_sheet_rows`(48,1776 1184x960)・CMP(上端 約 1620)は画面の中央 y=1428 を含まず nil → `declaredAtEdge`(:375)も使えず、`scrollPath(intent:.edge)` が path の無い払い(ブリッジ既定の画面中央の指)を撃つ。中央は全面の押せる暗幕 `#touch_outside`(0,0 1280x2856)の上 = シートが閉じる。Flutter(一覧の上端 1157)・RN(1214)は中央を含むので閉じない。対照(MCP の `ft_swipe finger:down`・clearAppData から毎回): scrollFrame 無しは 3/3 で閉じ、`scrollFrame:"#recycler_sheet_rows"` は 3/3 で残る。known_caveats(`known_caveats_ja.md:351`)の「Android の scrollToTop は a11y の scroll 操作で送るので端を越えた引っ張りにならない」は、容器が決まったときだけ成り立つ
- 直し方の案: (a) 容器が決まらず、払いの始点(画面中央)が全面を覆う押せる要素(暗幕)の上なら撃たず、「中の一覧を scrollFrame: で名指す」と断る (b) 撃ったまま、手前の覆いが消えた事実を注記する(合否は変えない) (c) known_caveats の前提を「容器が決まったとき」に直すだけ
- **おすすめ**: (a) + (c) — 撃つ前に幾何で分かり(名前の一致に頼らない = DR-3)、撃つと閉じたシートは戻せない。始点を容器へ寄せる案(OI-58 の「3度目は無い」)には当たらない。同じ型は枠なしの scrollUp / swipe にも当たるので、判定は払いの経路の共通の段に置く
- 決定(2026-11-29): (a)+(c) を採る(ユーザーの委任「判断が必要なものはおすすめで」)。DR-249。
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 直し(2026-11-29・未コミットの作業ツリー・DR-249): 枠なしの払いの始点(ブリッジ既定の点)が全面を覆う押せる要素の上なら撃たずに断る。デバイスで View は 3/3 で断り・`scrollFrame: "#recycler_sheet_rows"` で 3/3 緑。**CMP の Android は効いていない**(3/3 で ✅ のままシートが閉じる。`#list_sheet` は木に無い)= CMP の暗幕が clickable を申告していないか中央に別の要素がある(推測・木は見ていない)(`_work/explore-20261129/verify/`)。回帰で「画面中央で判定すると、シートの中の一覧へ届く探索の払いまで断る」退行を出し、始点をブリッジ既定の点(縦 0.7/0.3・端送りは中央)に直した(E2EX-Android のボトムシート 3/3 緑)
- 再発(4周目・版 cec0cba12・r4-alocal F2): 手元 Emu-01 の E2EX-CMP で `scrollDown` ×2 → `swipe(.up)` → `scrollToTop()` が ✅(2.23s・注記なし)でシートが閉じる(`sheet=dismissed`・1/1)= CMP の Android は効いていないまま。同じ手順の View(Emu-02)は断る(1/1)・Flutter は注記つきの ✅ でシートが残る。CMP の失敗時の木は別の画面で、暗幕が clickable として出ているかは確かめていない
- 横向きの縮んだシート・Flutter の全画面ダイアログでこの断りが正当な払いを断ったので、4周目に断りから注記に戻した(DR-249 の見直し)
- 2026-11-29 の4周目の見直し: 暗幕の断り(DR-249)は正当な払いまで断ったので注記に戻した。View のボトムシートを開いたままの枠なしの `scrollToTop()` は撃たれ、「the swipe started on #touch_outside — a full-screen touchable …」の注記が付く(2/2)。シートが閉じること自体は防がない(`_work/explore-20261129/verify3/`・`verify4/`)
- CMP の木の測定(2026-11-29 夜・手元 Emu-03・E2EX-CMP の Android・`fleetest snapshot`): シートを開いた木に**全面を覆う押せる要素(暗幕)が無い**。載るのはシートの面 `clickable "シートを閉じる" (0,1488 1280x1368)`・ドラッグハンドル `clickable (568,1428 144x144)`・シートの一覧 `other scroll (48,1836 1184x960)` 等だけで、裏の画面の要素も載らない。端送りの始点(画面中央 640,1428)はドラッグハンドルの上端に重なる = 「始点が全面の押せる要素の上」を木から言えないので、CMP では暗幕の注記(DR-249 の見直し)の材料が無い。始点を一覧へ寄せる案は OI-58 で不採用。View の分は注記で済んでいる(4周目)。属性を「木に材料なし」へ移す(次の一手: CMP の暗幕が木に出る版が来たら注記の条件に当たるかを見る)

### OI-411 xcuitest モードの SwiftUI の横のカルーセルを scrollFrame にした縦の探索で、失敗文が容器の軸を言わない(inapp-boost・RN は言う)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 木に材料なし
- 運用: 回避可 — flick の scrollFrame は id まで書く(`.other#pager_main`)。払った後に結果を確かめる
- 優先度: 高 — 既定の inapp-boost で注記なしの誤った成功(後の検証が無ければ緑)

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

### OI-434 Android で、半分のシートを開いたままの枠なしの払いがシートを畳むのに、注記なしの ✅(幅いっぱいの窓で押せる暗幕が木に無い形。ダイアログの形は注記するようにした)
- 状態: 再現済み
- 確認: cec0cba12(2026-11-29)
- 属性: 木に材料なし
- 運用: 要注意 — ダイアログ・シートを開いたまま枠なしで払わない(中を `scrollFrame:` で名指す)。払った後にダイアログ・シートが残っているかを確かめるシナリオなら赤になる
- 優先度: 中 — 注記なしで画面の状態を変える(後続の検証で赤)

出典: 探索的テスト(2026-11-29 の4周目・版 cec0cba12・`_work/explore-20261129/`)の r4-amax F2・r4-alocal F4
- 観測①(ダイアログ・r4-amax F2): M1Max emulator-5554 の E2E-Android「ダイアログ」で `#btn_show_dialog` の後の `scrollDown()`(✅・注記なし)→ `scrollUp()`(✅ +「nothing moved」)→ `exist("#txt_dialog_title")` が赤・木は `dialog=none`(OK もキャンセルも押されていない = 外側の操作で閉じた)(2/2。`scrollToBottom()` → `scrollToTop()` も 1/1)。E2E-CMP は scrollDown → scrollUp が 1/1 で同じ赤・scrollToBottom → scrollToTop は緑。MCP の `ft_swipe`(up・セレクタなし)1本でも View・CMP は閉じ、Flutter・RN は残る。Android の AlertDialog は窓の外のタッチの離しで閉じる(人の同じ払いでも閉じる)= SUT の性質が大きく、ツール側の論点は「前面にあったダイアログが消えた」を注記しないこと。始点が暗幕の上だったか・どちらの払いで閉じたかは未測定
- 観測②(半分のプレーヤーシート・r4-alocal F4): 手元 Emu-01 の E2EY-CMP で `#nav_player` → `#txt_mini_title`(sheet=half)→ `scrollDown` ×2 ✅ → `scrollUp`(✅・1.15s・注記なし)→ `exist("#txt_player_title")` が赤・失敗時の木は `sheet=collapsed`(4/4)。View・Flutter の同じ流れは緑(シートは半分のまま)。scrollUp の始点・その点の下の要素は見ていない。`scrollDown` ×2 の後の状態が畳みに効いた可能性もある(単独の scrollUp かは未確認)
- 関係: DR-249 の断りは木に全面の押せる暗幕があるときだけ(OI-408)。暗幕が木に無い形の材料の無さは OI-170・OI-172 と同じ系統
- 次の一手: 払いの始点とその点の下の要素を trace に残して採り、払いの前後の木で前面のダイアログ・シートの要素が消えた(状態の文字が変わった)ことを注記の材料にできるかを既存の SUT で確かめる
- 検証の所要: 項目ごとの時間は所見に無い(4周目 = 約55分の探索の中で測った)
- 測定と直し(2026-11-30 未明・手元 Emu・`fleetest snapshot` と dumpsys): ダイアログが前面のとき Android の木はダイアログの窓だけ(E2E-Android: 根 = 80,1274 1120x391)で、枠なしの上向きの払いの既定の始点(縦 0.7 = y 1999)は木の全要素を囲む矩形の外。dumpsys にも自分の `ty=APPLICATION` の窓が出る。注記の条件を木の幾何だけで決めた(`ScrollStartCover.startsOutsideFloatingWindow` = 囲む矩形が画面の幅に届かない・始点がその外・キーボードなし)。固定コーパスの Android 25 画面で当たるのはダイアログとメニューの2画面だけ(幅いっぱいの WebView の穴・キーボードで縮んだ窓は当たらない = `FloatingWindowSwipeStartTests`)。デバイス: E2E-Android と E2E-CMP のダイアログを開いたままの `scrollDown()` に「the swipe started outside the window in front …」が付き、普通のスクロール画面には付かない(各 1/1)。残りは半分のシート(観測②)= 窓が幅いっぱいで囲む矩形の材料にならない。属性を「木に材料なし」だけへ

### OI-448 xcuitest モードで、型だけの `withScrollRight(scrollFrame: ".scrollView")` が払う軸に送れない枠を選び別の棚を送って赤(RN・CMP の iOS の入れ子。inapp-boost は解消)
- 状態: 再現済み
- 確認: f8c23bbc6 + 作業ツリー(2026-11-30)
- 属性: 木に材料なし
- 運用: 回避可 — 横の棚を id で名指す(`scrollFrame: "#shelf_0"`)
- 優先度: 中 — 型どおりに書くと赤(撃って別の容器を動かす = 黙らない)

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

### OI-444 SE3(実機)で、探索の払いがタブを押して別のタブへ移っても、失敗文が「the scroll area reached its end」と言い画面が変わったことに触れない
- 状態: 再現済み
- 確認: 9d0cc0598(2026-11-30)
- 属性: 木に材料なし
- 運用: 要注意 — 失敗の直後の画面が別のタブなら、探索の払いがタブを押した疑い。対象の画面を `scrollFrame:` で名指す
- 優先度: 中 — 帰属が事実と違う(赤になる側)

出典: 探索的テスト(2026-11-30 未明の5周目・版 9d0cc0598・`_work/explore-20261130/`) の phys F1
- 観測: E2E-iOS の覆い画面の `tap("#btn_under_footer", scroll: .down)` が 10/10 赤(inapp-boost 7/7・xcuitest 3/3)。失敗の直後の木はコントロールのタブ。MCP で画面の中央から払うとボタンはタブの上に出る(送れば押せる画面)
- 原因(2026-11-30 にデバイスで観測・SE3・inapp-boost・同じ手順に一時の出力を入れて3回・`_work/oi444-20261130/`): 画面を移したのは**見切れを寄せる遅いドラッグ**
  (`clip-recovery-drag`)。探索の0回目の木は「覆い」の画面・対象 `#btn_under_footer (16,615 343x62)` が画面の下端 667 で見切れ、寄せのドラッグ
  (187,609)→(187,555)・0.6 秒の直後の1回目の木は「コントロール」の画面(3/3)。窓は容器が無く画面全体で、始点はタブバーのボタン `#tab_controls` の上
- 試して戻した直し: 寄せの始点で in-app の当たり判定を聞き、一覧の中身に届かない・一覧の外の固定の押せる要素に届くなら寄せない形。SE3 では聞いた相手が
  画面全体のスクロールする根(`other` scrollable)と `#tab_controls` の2つで、答えは両方に届く(`lands` [1, 21]・axHit 21)。SwiftUI の in-app の木ではタブバーも根の子孫なので、
  「一覧の中身か一覧の外の固定の部品か」を木の親子では分けられず、一覧の行の上から始める正しい寄せも「ボタンに届く」で同じ形になる = 判定にしない(試した版の写しは `_work/oi444-20261130/` に置いた)
- 処理の範囲(2026-11-30): 同じ根(見切れの寄せの始点が一覧の外の層に乗る)の RN の横向きの畳んだシートは、塗り順のある木で窓から手前の層を外す形で直した
  (`DragStartFrontLayer`)。SE3 の SwiftUI の in-app の木は塗り順が無く、一覧の容器もタブバーの下まで画面全体 = 窓からタブバーを外す材料が無い(推測で手前を補わない)。
  ブリッジが SwiftUI でも塗り順か一覧の見えている範囲を送るようになったら見直す
- 検証の所要(11/30): 原因の観測と案の確かめで約30分(SE3 のデバイス実行は1回 約1分)

### OI-449 xcuitest モードで、A13 の半分覆われた行の見えている部分を押せない(E2EY-iOS は中心を押して覆いのボタンに当たり、E2EY-RN は撃たずに断る)
- 状態: 再現済み
- 確認: dc7f30d58(2026-11-30)
- 属性: 木に材料なし
- 運用: 要注意 — xcuitest モードで、押せる部品に中心を覆われた行は見えている部分を選んで押せない。inapp-boost モード(既定)では UIKit・RN は押せる
- 優先度: 低 — 赤になる側(押した後の検証が覆いを名指す・RN は撃たずに断る)

出典: 全マシンの回帰(2026-11-30 昼・dc7f30d58・`_work/regress-20261130d/`)。E2EY の A13 `半分覆われた行を押せること.S0010` の `tap("#row_q_03")`
- 観測: M1Ultra の E2EY-iOS(xcuitest)は ✅ のあと `partial=cover`(失敗文が `#btn_partial_cover` を名指す)、手元の E2EY-RN(xcuitest)は「where its frame is, the screen shows the text of #btn_partial_cover … (nothing was touched)」で撃たずに赤。同じ SUT の inapp-boost は緑
- 原因: XCUITest の木には塗り順(z)が無く、浮いたボタンが行より手前だと言えない = 見えている部分を選ぶ材料が無い(Compose・Flutter の in-app と同じ形。FD-5.1 の残っている制約)。推測で手前を補わない
- 印の扱い: xcuitest の印の条件から外す(`Scripts/mark_exclusions.py`。シナリオは回し続け、外した赤は名指す)
- 2026-12-03 の全マシンの回帰(xcuitest を含む2回)でも E2EY-iOS・E2EY-RN の xcuitest が同じ形で赤(2/2)。HEAD(fc21726d9)の対照でも同じく赤 = 今日の直しの影響ではない
- MCP も同じ形(2026-11-30 午後・6周目の ilocal F4): MCP の iOS は常に XCUITest で動かす(ツールの定義 `MCPServer+ToolDefs.swift` の「iOS is always driven through XCUITest」)ので、E2EY-RN の A13 の `ft_tap("#row_q_03")` は中心を押して覆うボタンに当たる(3/3・警告は付く)。既定の inapp-boost の DSL は見えている部分を押して緑 = 判定の割れではなく、塗り順の無い木の制約。DSL の xcuitest モードが撃たずに断るのに対し MCP が押すのは、MCP が既定で文字の読み取り(fmAndVision)を使わないため(推測・確かめていない)
- 評価 13回目(12/01): 作成 6 プロジェクト(e2e_ios_sim・ip_e2ey_swiftui・ip_swiftui・r9_e2ey_ios・ip_e2ex_cmp・va_e2ey_cmp_ios)が「MCP の `ft_tap` は覆われた要素を警告付きで押し(`… is drawn over the center of #row_q_03, so this may have hit … instead`)、本番の inapp-boost は押さずに失敗」の割れを報告。va_e2ey_cmp_ios は実際に覆い側に当たった(echo `partial=cover`)。覆いを確かめるシナリオは MCP で緑にできず書けない(ip_e2ey_swiftui)。docs の tap に MCP の挙動の行が無い(r9_e2ey_ios が提案)
- 評価 14回目(12/02): ip_e2ey_cmp・va_cmp_se3・sutstore_ios・e2e_ios_sim・e2ey_rn_ios で同じ割れ(MCP は警告付きで押す・本番は断る)。新しい点: 本番の断り `If #btn_partial_cover is part of a sheet or panel, close or collapse it first; otherwise add scroll:` の「scroll: を足せ」が、帯と行が同じ縦スクロールで一緒に動く画面(E2EY-CMP の iPad)では効かず、作成者はその場面を削った。sutstore_ios は `only 43 of its height is drawn … may have hit whatever is drawn there instead` の `done` の後、実際にログアウトされなかった(MCP が押して外した)

## 低頻度

### OI-446 負荷の下で、CLI の `fleetest api results --project E2E-Android --limit 5` が 300 秒で返らなかった(1回・単独では 4 秒)
- 状態: 再現済み
- 確認: 9d0cc0598(2026-11-30)
- 属性: 低頻度
- 運用: 再実行で吸収 — 単独では 4 秒で返る
- 優先度: 低 — 負荷テストの1回

出典: 負荷テスト(2026-11-30 03:30〜04:40・`_work/lt-harness-20261130/`)の CLI のファズ
- 観測: `api results --project E2E-Android --limit 5` が HANG(300 秒で打ち切り)1回。同じ時間帯に `clean --dry-run` が最大 296 秒かかっていた(結果の走査が重い時間帯)
- 材料不足: どこで待っていたか(結果のキャッシュの鍵・保持容量の掃除の排他・走査)を分ける材料が無い
- 次の一手: 次に出たら `sample` で待ち先を採る

### OI-406 `fleetest` という名前のプロセスだけ OCR が何も読めなくなり、doctor が ❌ と再起動を案内する(同じバイナリを別の名前にすると読める・シナリオの実行は読める)
- 状態: 再現済み
- 確認: d89c7a80d(2026-11-29。M2Ultra で 02:57〜03:12 に止まり、長生きのプロセスを止めて戻った)
- 属性: 低頻度・環境側
- 運用: 合否に響かない — 止まるのは `fleetest` という名前のプロセスの OCR で、シナリオのバイナリ(`fleetest-scenarios-*`)は読める。ただし doctor が ❌ と「再起動で戻った」を出すので、利用者は要らない再起動をしうる
- 優先度: 中 — 合否は変えないが、doctor の答えがシナリオの実行の OCR を代表していない
- 観測(2026-11-29): サンドボックスの件(56d28ee45・0d3198684)の確かめの最中、`swift build --product fleetest` で作り直した直後から、外で撃った `fleetest doctor` の OCR が 4/4 で ❌。同じ時刻に ①別に作った小さなプログラムは同じテスト画像を読めた ②同じバイナリを `ftcopyA` の名前でコピーすると外で ✅ ③`ftcopyB` をサンドボックスの中で撃ち(⚠️)、続けて外で撃つと ✅ = サンドボックスの実行は原因ではない ④シナリオのバイナリ `fleetest-scenarios-E2E-iOS compile-ocr` は en-US・ja-JP とも読めた(44 秒のコンパイルの後)。直前の同じ手順(1回前の作り直しの後)では外の doctor は ✅ だった
- 原因の候補を1つ外した: `~/Library/Caches/fleetest/com.apple.e5rt.e5bundlecache` を退避して撃つと、作り直されたキャッシュでも ❌(1分7秒)= そのキャッシュではない(退避した元に戻した)。プロセス名ごとの状態が他の場所(システムのデーモン側等)にあると推測するが、見ていない
- 戻った(2026-11-29 03:12): `monitor pause` の後、利用者がモニターの「全て終了」で残りを止め、`fleetest` という名前のプロセスが1つも無い状態にすると、再起動なしで doctor の OCR が 2/2 で ✅。`monitor resume` でモニター(`api monitor`・`api host-metrics`・リモートへの `remote exec`)が起き直した後も ✅(03:14)。止めたのは長生きの `fleetest` のプロセス全部とブリッジ全部が同時なので、どれが止まった状態を抱えていたかは分けられていない。止まる直前に起きたこと: 長生きのプロセスが動いたまま、その実行ファイル(`.build/out/Products/Debug/fleetest`)を `swift build` で2回作り直した(1回目の後は ✅・2回目の後から ❌)= 作り直しとの関係は推測
- 次の一手: ①次に止まったとき、長生きのプロセスを1種類ずつ止めて(FM の常駐 → `api host-metrics` → `api monitor`)戻る種類を分ける ②止まる起点を測る(長生きのプロセスを動かしたまま実行ファイルを作り直すと止まるかを繰り返す)③doctor の OCR の確かめを、シナリオの実行と同じ名前の子で行う形にするかは、①②の後に決める(判定の置き場を変える決定になる)
- 検証の所要(2026-11-29): 名前違いのコピー・キャッシュの退避・シナリオのバイナリでの確かめで約 10 分。長生きのプロセスを止めて戻るかの確かめで約 5 分
- 測定(2026-11-30 未明・M2Ultra の再起動の後): 次の一手②を試した。長生きのプロセス(`api monitor`・`api host-metrics`・`api retention`・`api fm-serve`)が動いたまま、ソースの時刻を変えて `swift build --product fleetest` で実行ファイルを3回作り直し、そのたびに `fleetest doctor` の OCR を読むと 3/3 で ✅ = 「動いたままの作り直し」だけでは起きない。起点は分からないまま。属性を「低頻度」へ(次に止まったら①の順に長生きのプロセスを1種類ずつ止めて分ける)。検証の所要: 約 3 分

### OI-412 iOS で、scrollTo が見切れの寄せを撃っても対象が容器の縁をはみ出したまま「found」で緑・続く tap の失敗文に寄せを撃った事実が出ない
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 低頻度
- 運用: 要注意 — scrollTo の直後の tap が覆い(容器の下のカルーセル・ミニプレーヤー)で断られたら、送り直してから押す
- 優先度: 中 — scrollTo の誤った成功だが、次の tap が赤にする

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r1-iultra F3・r2-iultra F3・r3-iultra M1・F1(原因の測定と訂正)
- 観測: E2E-iOS(SwiftUI)のスクロール画面で `scrollTo("#row_20")` ✅ → `tap("#row_20")` が「the app's hit test says a touch at its position lands on #tag_02 … scroll the list before this step until the target is clear of it」で赤(M1Ultra -03 で 3/3・r2-iultra は -02 で 1/2)。E2EY-iOS の畳んだシートの `scrollTo("#row_main_30")` → tap が #txt_mini_title で断られた(r1-iultra -05/-06 で 2/2)。結果 JSON の scrollTo の trace は `reason=found / lastSend=clip-recovery-drag / swipes=4 / elementFrame=16,662.3 370x56 / container=16,270.3 370x395.3` = 対象の下端 718 が容器の下端 666 を 52pt はみ出したまま終えた
- 訂正(r3-iultra M1): 1・2周目の「SwiftUI だけ容器の内側へ寄せない(RN・CMP は寄せて緑)」は、XCUITest の指の合成が届かない台(M1Ultra の -02・-03・-04 = OI-413)で寄せのドラッグが空振りしたのを SwiftUI の差と取り違えていた。指の合成が効く -06 では同じ手順が 2/2 緑(寄せの注記なし)・素の座標ドラッグも 3/3 動く。-03 は素の状態の `swipePointToPoint` も一覧を動かさない(2/2)= 赤緑は台で決まり、表示の状態や SUT では決まらない。1周目の -05/-06 の赤は当時の指の合成の状態と未分離
- 原因(観測・コード): 寄せの分岐は発火する(`TapTargetGeometry.straddlingContainerEdge`・`TapTargetGeometry.swift:1414`。`straddleJump` = 52+12 = 64 > 床 60 → `StepExecutor+Actions.swift:880` 付近の `slowDrag(jump: 64)`。失敗した tap の actionMs 1241ms = 遅いドラッグ + 整定)。寄せの後に収まらなくても scrollTo は found で終え、緑の注記にも残らない。`straddleNote`「not fully inside — touched it where it is」は成功のときだけ載る(:1978)ので、失敗の文に寄せを撃った事実が出ず、続く PreTouch(`StepExecutor+PreTouch.swift:265`)のヒットテストの断りだけが出る
- 直す手: ①寄せを撃ったステップは失敗の文にも「寄せを撃った・収まらなかった」を事実として載せる(`straddleNote` を失敗の側へ渡す)②scrollTo が見切れの寄せの後も対象が容器の縁をはみ出したまま found で終えた回は注記を残す(合否は変えない = 新しい検知は警告から)
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 直し(2026-11-29・未コミットの作業ツリー): 見切れの寄せの後も縁をはみ出していた回に、はみ出し量を scrollTo / tap(scroll:) の注記と、同じ対象への次の失敗文に載せる。単体テストと回帰(全マシン・xcuitest 込み)は緑。**この形のデバイスでの確かめはまだ**(確かめたら消す)
- デバイスでの確かめ(2026-11-29): 判定できない — 手元の -05・-07・-08 で 5回とも `scrollTo("#row_20")` の後に対象が容器に収まり(はみ出しが起きない)、新しい注記の出番が無かった。元の赤は M1Ultra の指の合成が届かない台(OI-413)で出ていた(`_work/explore-20261129/verify2/`)
- 再発(4周目・版 cec0cba12・r4-iultra F1): E2EY-RN の半分のシートで `scrollTo("#row_main_30")` ✅ → `tap("#row_main_30")` が「its centre is covered by #queue_row_00, and only 4 of the target is left uncovered … (nothing was touched)」で赤(M1Ultra -05・-06 で 2/2。E2EY-Flutter -04 も 1/1 で「#queue_row_03 is drawn over it」の赤・SwiftUI と CMP は各 1/1 緑)。scrollTo の trace は `reason=found / swipes=2 / contentEverMoved=false / elementFrame=8,587.3 386x48 / container=0,168 402x672`(容器は全面 = シートの覆いが容器に入らない)、tap の trace は `stage=keyboard-cover-lift outcome=retaken-still-covered / jump=73.3 / dragArea=0,168 402x402 / movedFrame=8,587.3 386x48 / cover=#queue_row_00 coverFrame=8,570 386x48` = 寄せを撃っても行が動かず覆いの外へ出せないまま断った(動かない理由は材料不足)。この項目の直し(注記の追加)は scrollTo の緑そのものを変えていない
- 確かめ直し(2026-11-29 夜・作業ツリー・M1Ultra の -02・-03・-04 へ `--runner M1Ultra`・E2E-iOS の inapp-boost・`scrollTo("#row_20")` → `tap("#row_20")`): 3/3 緑で対象が容器に収まり、はみ出しが起きない = 新しい注記の出番が無く判定できない(元の赤の台の指の合成が届かない状態 = OI-413 が今は出ていない)。4周目の E2EY-RN の再発は行が容器に収まったままシートの覆いの下にある別の形で、続く tap が覆いを名指して撃たずに断る(誤った成功にならない)。属性を「低頻度」へ移す(次の一手: OI-413 の台が出たときに同じ手順で注記を読む)。検証の所要: 約 8 分(揃え 3 分・3 台へ配って回す 5 分)(`_work/explore-20261129/verify6/`)
- 再発の形(2026-11-30・5周目の ilocal F1・版 9d0cc0598): E2EY-iOS の畳んだシートで、中心がグラバー・ミニプレーヤーの裏にある行への `tap(scroll: .down)` の探索が、容器の枠の中というだけで found にして送らずに止まり(row_main_09 は容器の縁まで 44pt 寄せただけ)、撃つ前の当たり判定が断って赤(8/8)。断りの文が `scroll:` を書いたステップにも「このステップの前に送れ」と従えない案内をしていた点は同じ日に直した(`hitTestRemedyStep`)。探索の found に当たり判定が入っていない点は残る
- 再発(2026-11-30 午後・6周目の ilocal F1 の追記): SwiftUI の E2EY-iOS の A9 で `scrollTo("#row_main_08")` が 0.12 秒で送らずに ✅ → 続く tap が赤(同じ画面の `tap(scroll:)` は 11/30 夜に `modalScope` の枠で見つかったにしない直しが入ったが、`scrollTo` は触る操作でないので対象外)

### OI-430 E2E-CMP の iOS(xcuitest)の S0130 で、scrollTo が外側の容器ごと送り、続く検証の表示が画面の外へ出て赤(回帰で1回)
- 状態: 再現済み
- 確認: 5913887e4 + 作業ツリー(2026-11-29)
- 属性: 低頻度
- 運用: 再実行で吸収 — 手元で 1/1・8台同時で 8/8 緑
- 優先度: 低 — 9回中1回・赤になる側

出典: 回帰(2026-11-29・`_work/regress-20261129/`・手元の xcuitest モード)
- 観測: `スクロールで折り返し下の要素に到達できること.S0130` の `scrollTo "#row_20"` が「scrollFrame (16,230 370x462) does not scroll itself and sits inside a scroll container … searched inside the container [1] instead」で ✅、`tap "#row_20"` ✅ の後、`select "#txt_row_selected"` が見つからず `textIs` が赤(レポート `TestProjects/E2E-CMP/reports/scenario-20261129-073541-455-…_S0130.md`)。この回の作業ツリーは外側の容器の選び方(`ScrollFrameResolution.enclosingScrollable` の軸の判定を直下の子へ)を変えている。同じ版で手元の1回と8台同時の8回は緑
- 材料不足: 赤の回だけ外側の容器を送った理由(枠の申告の揺れか・送りの量か)は見ていない
- 次の一手: 出たら、その回の trace で探索がどの容器を何本送ったかを見る

### OI-428 iOS の RN で、ダイアログの OK を押した直後に「Cannot reach the driver … The network connection was lost」で赤(1回・未再現)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 低頻度
- 運用: 再実行で吸収 — 同じ流れを clearAppData から 8 回回して 8/8 緑
- 優先度: 低 — 1回だけ・誤った緑の恐れは無い

出典: 探索的テスト(2026-11-29・版 5913887e4・`_work/explore-20261129/`)の r1-ilocal F3
- 観測: 手元 Sim -08・E2E-RN・clearAppData → launch → `#nav_dialog` → `#btn_show_dialog` → `tap(#btn_dialog_ok)` が「execution error: Cannot reach the driver … The network connection was lost / no recent crash report found」で赤(1回)。その run は、直前に Flutter・CMP の run で同じ端末のブリッジを起こし直した直後
- 材料不足: OI-405 の形か、ブリッジの起こし直しの直後の形か
- 次の一手: 出たら、そのときの `.fleetest/bridge-<port>.log` と in-app ブリッジの生死を採る
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)

### OI-320 Flutter の iOS で `type(sel, text, replace: true)` が「tapping the input field did not give it keyboard focus within 1.5s」で赤
- 状態: 再現済み
- 確認: 667a5a9 + 作業ツリー(2026-11-20)
- 属性: 低頻度
- 運用: 回避可 — 空の欄なら replace を外す
- 優先度: 中 — docs の書き方で赤

出典: シナリオ作成の評価 2026-11-20 夜(`_work/scen-eval-20261120d/`・本日改修した機能 = run メモ・@RunHooks・withRunLock・配置の属性。作成 10 セッション・本番 16 回)
- 観測: once_flutter_ios(Simulator・MCP の ft_run_scenario = XCUITest)。素の type(追記)は同じ欄で通る
- 測定(2026-11-20 23:45 頃・Simulator -05・単独): `launchApp → tap(#nav_input) → type(#field_single, replace: true)` を xcuitest モード 3 回・inapp-boost 3 回 = 6/6 緑。
  観測した1回は6セッションが同じ Mac で並行していた(負荷の下)。単独では再現しない
- 次の一手: 負荷の下(同じ Mac で並行の run)で反復し、出たときの焦点待ちの所要を採る
- 評価 5回目(11/21・`_work/scen-eval-20261121/`): Flutter の iOS で replace 付きの type を書いたセッションはあったが出なかった
- 評価 6回目(11/21・`_work/scen-eval-20261121b/`): CMP の iOS で replace なしの type が同じ「did not give it keyboard focus within 1.5s」の 422(lk_e2e_cmp・duo_memo_cmp の作成時。どちらも同じ Mac で 11 セッションが並行)
- 測定(11/22 01:2x〜01:5x・Sim -06・`_work/scen-eval-20261121b/logs/m320-*`): CMP の iOS の入力画面で replace なしの type を4回(単一行・パスワード・単一行・複数行)× xcuitest モード 6 run・inapp-boost 6 run を、CPU を `yes` 22 本で埋めて回した = 48/48 の type が緑(1 run 約3分)。再現しない。観測した2回はどちらも同じ Mac で 11 の作成セッション(claude -p)と Simulator・Emulator が並行していた = CPU だけの負荷では作れない形
- 測定(11/21 07:2x・Simulator -05・`_work/scen-eval-20261121/logs/m320b-*.log`): 同じ Mac で run は1本ずつしか走らないので、前回の「6 セッションが並行」の代わりに CPU を `yes` 22 本で埋め、`launchApp → tap(#nav_input) → type(#field_single, …, replace: true)` × 4 を 6 run = 24/24 緑(inapp-boost から XCUITest へ回る経路)。再現しない
- 評価 7回目(11/22・`_work/scen-eval-20261122/`): 作成時の MCP で 4 セッション(CMP・Flutter の iOS)。本番では出ず
- 評価 8回目(2026-11-23・評価 8回目の後の処理): 作成 80 セッション・本番 147 回で 0 回 → 要測定から外し低頻度へ(出たら焦点待ちの所要を採る)
- 関係(2026-11-29 に履歴を見直した): 台帳から消した項目(xcuitest モードの Flutter の type が「nothing has keyboard focus」・8台同時の負荷の下)と同じ系統。その項目は 2592fefa2(11/11・ブリッジ v284)で「上限内に焦点が立たなかった回だけアプリが落ち着くのを1回待って見直す」を入れて消した = **その直しの後の再発**(負荷の下で焦点が待ちに間に合わない)。測るなら消した項目の次の一手(赤の回にタップから焦点が立つまでの所要)と同じ

### OI-325 E2EY-RN の iOS(inapp-boost)で、行の長押し(`tap(hold: 1)` を XCUITest へ回した)が選択モードに入らないまま ✅(回帰の負荷の下で1回・単独では 3/3 緑)
- 状態: 再現済み
- 確認: 667a5a9 + 作業ツリー(2026-11-21)
- 属性: 低頻度
- 運用: 要注意 — 長押しの ✅ が効いていない。後の検証で赤になる
- 優先度: 中 — 誤った緑だが後続の検証で赤になる

出典: 回帰(`_work/regress-20261121/`・手元の Simulator -07)
- 観測: `選択モードで行を選んで削除できること.S0020` の `tap "#sel_row_05" (hold 1s)(fell back to XCUITest)` が ✅、続く `textIs "#txt_select_mode" == "mode=select"` が `actual "mode=normal"`。同じシナリオを単独で 3 回回すと緑。11/20 の回帰では緑
- 関係: XCUITest へ回した長押しからのドラッグが ✅ なのに効かない形(負荷の下。台帳から外した = DR-239)と同じ系統の可能性(推測)
- 次の一手: 回帰と同じ負荷の下(`--broadcast` で手元の全台)で反復し、出たときの XCUITest の press の所要と、アプリが受けた長押しの長さを採る
- 反復(2026-11-29 07:06〜07:26・M1Max の iOS 4台に `--broadcast`・`Scripts/soak.py`・`_work/soak-20261129-oi325c/`): 172 回中 0 回の赤(load1 は 9〜16)。出ないまま
- 検証の所要(2026-11-29): 反復 20 分(作業ツリーの準備と、SUT の成果物の写し忘れによる空回りの切り分けに別に約 30 分)
- 関係の補足(2026-11-29): 台帳から消した長押しからのドラッグの項目(ad5c7b11e で DR-239 により一括で外した)は、SUT の測る口 `#txt_touch_trace`(E2EXAppIOS の並べ替え画面)で「移動の事象が時間どおりにアプリへ届かない回にドラッグが始まらない」と観測していた。長押しの選択モードにも同じ測る口を E2EY-RN に足せば、赤の回に届いた押下の長さを読める

### OI-269 M1Max の iPhone 17e で SpringBoard が落ちてランナーを起動できず、再実行でも同じ失敗(自分では起こし直さない)
- 状態: 再現済み
- 確認: 0b9a7aeb6 + 作業ツリー(2026-11-18)
- 属性: 低頻度
- 運用: 再実行では吸収できない — 手で起こし直す
- 優先度: 低 — 特定の機械だけ

出典: シナリオ作成の評価(2026-11-18・`_work/scen-eval-20261118/`。AI のセッション 26 本が作った 215 本を、作成と別の端末で本番の経路 = `fleetest run`・inapp-boost・テキストの可視性検証ありで回した。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・実行ログは `logs/run-*.log`)
- 測定(11/18・M1Max のランナーの `bridge-8130.prev.log`): `Simulator device failed to launch com.example.ftrunner.uitests.xctrunner.` / `Host is down` / `Failure Reason: The system shell probably crashed.`。11/18 の処理の時点では SpringBoard は動いていた(終了状態 -6 = 一度落ちて起動し直された跡)ので、起こし直しで直るかは測れなかった
- 直した(11/18): 外部構成のディスパッチのレポートのパス・可視性検証の切り抜きの置き場。Simulator でランナーを起動できなかったとき、xcodebuild のログの理由(`Finished with error` と `Failure Reason`)を初回の文言に出す(`BridgeLauncher.simulatorLaunchFailureReason`)
- 材料不足: SpringBoard が止まった状態で、shutdown → boot で直るか
- 観測(11/18・2回目のシナリオ作成の評価): M1Max の iPhone 17e を2回(e2e_ios_sim・e2ey_cmp_ios の本番の経路)使い、どちらも起動できた(SpringBoard の落ちは出ず)= 低頻度のまま
- 次の一手: 次に起きたとき、手で起こし直して直ることを測る。直るなら、供給で1回だけ起こし直して効いたかを測る形(`RunnerRestartFutility` と同じ規律)を入れる
- 測る口(2026-11-25): ランナーの起動の時間切れとワーカーの蘇生の前に、SpringBoard の launchd の状態と直前の統合ログを保存する(Duo の XCUITest ブリッジの起動の時間切れと同じ日に入れた口)。次に出たら `diagnostics/` の採取で SpringBoard が止まった時刻と終わり方を見る

### OI-146 React Native の iOS の横向きで、寄せが収まりきらなかった回の次の画面の最初のタップが飲まれる
- 状態: 再現済み
- 確認: コミット未記録(2026-11-03)
- 属性: 低頻度
- 運用: 要注意 — 横向きの RN の iOS で遷移直後の最初のタップが飲まれる(注記は出る・後続で赤。4/8)。遷移の後に `exist` を挟んで避けられるかは未確認
- 優先度: 中 — 横向きの RN の iOS で 4/8 飲まれる(注記・後続で赤)

E2E-RN の iOS(inapp-boost モード)を `orientation=landscape` で全台(8台)へ配ると、ホームの `tap("#nav_gesture")` の寄せが「not fully inside」(収まりきらない)になった2台だけで、遷移したジェスチャ画面の最初の `tap("#btn_tap_counter")` が飲まれた(`tap=1` / `tap=2`。どちらも in-app の合成タッチで「the screen looked the same when it settled」の注記付き = 誤った成功ではなく後の確かめで赤)。寄せが収まった6台では 0 件。寄せの払いの慣性・跳ね返りが残ったまま遷移し、最初のタッチが RN の応答者の切り替えに使われた疑い(未確認)。次に見るもの: 寄せの後に整定を待っているか・飲まれた回の木の動き
- 11/4: 手元の 8 台・横向きで 2 周とも 4/8
- 11/7: 再現せず 0/6(寄せが毎回収まった)

### OI-198 Vision の異常で `existImage` が距離 0.000 の別の行を返す(機械の状態で出る)
- 状態: 再現済み
- 確認: 9d8f94471(2026-11-10)
- 属性: 低頻度・環境側
- 運用: 再実行で吸収 — 主に長く動かしたマシンで出る(再起動の後は 0/96。11/10 に再起動から 6.9 時間でも1件)。誤った行を返すと後続の `idIs` が赤にする
- 優先度: 中 — 見つけた要素を取り違える(後続の検証が赤にする)

E2E-Flutter の Android の「画像で要素を探す」S0040 の `existImage("[Diagnostics Nav]", threshold: 0.03, scroll: .down).idIs("nav_diagnostics")` が、距離 0.000 で木の先頭の行 `nav_selector` を返して `idIs` が赤(043600661 の回帰・手元の8台で回し直して 2/24・4/24)。同じ時期に `existImage("[Checkbox]")` が距離 0.369 で見つからない赤も出た(一色の絵の赤は台帳から外した = DR-239)。
- 11/7(対照): 11/6 の版 d2dd8d1e4(ブリッジ v126。古い版は新しいブリッジを自動で引き下げないので `adb uninstall com.example.ftbridge` してから)と HEAD を手元の8台で交互に3周ずつ = `nav_selector` は 3/24 と 9/24(p≈0.1 = 差と言えない)。画像の照合のコードは両版で同一 = 11/7 の変更への帰属は否定
- 11/8: 照合の記述に同じ距離の候補の数と次点の距離を足した(cd6a3f792 = `found (distance …, N candidates at that distance, next …)`)。マシンの再起動の後は手元の8台で4周 96 本すべて緑で、S0040 は 24 本とも特徴量では閾値に届かず分類器で採った(`distance 0.066 > threshold 0.030`)= 健全なら正しい行でも 0.066 で、別の行が 0.000 になるのは候補の特徴量が壊れたときだけ。今の門(白紙との距離・見本の取り直し)は候補の計算の前にしか掛からない。次に赤が出たら記述の同じ距離の候補の数で、全候補が並ぶ縮退か(候補の側にも門を掛ける)を確かめてから直す。長く動かした機械の FM・Vision の停止とも重なりうる
- 11/10: 配信を張ったままの全体の回帰(9d8f94471・`_work/regress-20261110b`)で再発。手元は再起動から 6.9 時間 = 「長く動かした機械」だけではない。記述は `found (distance 0.000, next 0.066) / 11 compared` = 同じ距離の候補は1つだけ(全候補が並ぶ縮退ではない)・次点 0.066 は健全なときの正しい行の距離 = 正しい行の計算は健全で、**別の1行だけが 0.000 になった**。直後に手元の6台で3周(72 本)回すと全部緑(正しい行を分類器が 0.066 で採る)。候補の側の門は、何が 0.000 を作るか(その行の切り出しの絵)を観測するまで掛けない
- 11/11(材料の採り口): 通った単数の `findImage` / `existImage` の照合の絵を次の1ステップへ持ち越し、そのステップ(`idIs` 等)が自分の絵を持たずに落ちたらレポートに添える(印 `preceding-image-match`)。照合の記述に採った候補の切り出しの枠(`cropped at x,y wxh`)も出す。**次に赤が出たら、添えた絵のその枠を切り出して 0.000 を作った絵を見る**(白紙・一色・正しい行と同じ絵か)。同じ時刻のその機械の Vision の死活の履歴(`vision-history.ndjson`)も見る
- 評価 13回目(12/01): 長く動かしたこの Mac(FM も死んでいた)で、va_rn_and の `existImage("[Nav Light]")` が距離 0.233 で赤・判定に使った絵(`…judged_by_findImage.png`)が同じ run の別シナリオの画面(木は Home)。ステップは 9.16 秒(単独では 1〜2 秒)。再起動の後に同じ台で 3/3 緑 = 機械の状態の型

### OI-289 Android 実機の横向きのフルスクリーン IME(extract view)で、DSL の type・Enter・検証が割れる
- 状態: 再現済み
- 確認: 657e032d1(2026-11-19)
- 属性: 低頻度
- 運用: 回避可 — type の後に hideKeyboard()。ただし①は避けられない
- 優先度: 高 — 横向きの実機で普通の書き方が赤になる

出典: シナリオ作成の評価 3回目(2026-11-19・`_work/scen-eval-20261119/`。AI のセッション 65 本が作った 332 本を、作成と別の端末で本番の経路 = `fleetest run`・inapp-boost・テキストの可視性検証ありで 93 回・延べ 446 本回した。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・実行ログは `logs/run-*.log`)
- 横向きの Pixel 4a でキーボードが出るとアプリの窓が木から丸ごと消える(注記「a full-screen keyboard (such as the landscape extract view) hides the app's window from the tree」)。5 セッションで踏んだ
- ① r6_e2ex_flutter_4a(Flutter): 入力の種類のパスワード欄・複数行欄への DSL の `type` が 500「cannot type into the field that was tapped (the field could not be found again after ACTION_SET_TEXT was accepted, 4000ms waited; read back 0 masked characters, …, the IME window is in front; giving up rather than typing into the wrong field)」で赤(2 本)。先頭の数字欄は緑。**縦の Emulator では同じ 9 本が全部緑**。MCP の ft_type は通る
- ② r3_e2ex_and_4a(Android View の SearchView): `ft_type(pressEnter: true)` で値は入るが、結果表示は search=none のまま(2 回)
- ③ e2e_rn_4a・r4_e2e_and_4a: type の直後の `textIs` が「element not found」だけで赤(キーボードが覆っている可能性を言わない)
- 測定(11/19 06:1x〜06:3x・同じ 4a): 作成時の赤(05:10〜05:15 に 5 回とも 500)は、縦で 7/7・横向き(user_rotation=1・ft_rotate)にして 4/4 とも緑。`dumpsys input_method` は横向きでも `mInFullscreenMode=false`(キーボードは窓を縮めるだけ)= 作成時に出ていた全画面入力(extract view)の状態を作り直せなかった。4a の向きは評価の途中(05:15〜06:12 の間)に横から縦へ変わっていた(誰が変えたかは未観測)
- 次の一手: 全画面入力が出る状態(Gboard の横向きの全画面入力)になったら、①の SET_TEXT の後に欄を見つけ直せない理由と②の Enter の宛先を測る
- 4回目の評価(11/19・`_work/scen-eval-20261119b/`): 縦向きでも出た(r6_e2ex_flutter_4a の `ft_batch` の type が `cannot type into the field that was tapped (the field could not be found again after ACTION_SET_TEXT was accepted …)` で FAILED、同じ応答の木では `textField value="山田"`・欄はキーボードで y 1312 → 1125 → 938 と上へ動いていた)。欄が動いたことは観測・見つけ直せなかった理由は未観測
- 2026-11-26(再試行・Pixel 4a・E2EX-Flutter の入力の種類・横向き): パスワード欄に焦点を当ててもキーボードは全画面入力にならない(`mInFullscreenMode=false`・`mExtractViewHidden=false`)= 11/19 と同じく状態を作れない。出る状態になったら測る
- 検証の所要(11/26): 約5分
- 追記(探索 2026-12-04): 近い形(探索 2026-12-04・Emulator): r1-amax(横向きの View の全画面キーボードでセレクタなしの type が注記「no element in the tree reported input focus」付きの ok・値は入っている)。Emulator の全画面キーボードの tap / type の遅さ・`notExist` の文言は 「全画面キーボードの下の tap / type の遅さ」(12/4 に直した) へ。

### OI-442 Pixel 3a(実機)で、回転したシナリオがある run の途中に自動回転の設定が 0/0 になり、run の終わりまで残る(run の終わりにホストが戻す)
- 状態: 再現済み
- 確認: 9d0cc0598(2026-11-30)
- 属性: 低頻度
- 運用: 合否に響かない — run の終わりにホストが「🧹 the rotation settings differed from the start of the run; restored」で戻す(3/3)。run の途中の後続のシナリオは自動回転の切れた台で走る
- 優先度: 低 — 最後の状態は戻る

出典: 探索的テスト(2026-11-30 未明の5周目・版 9d0cc0598・`_work/explore-20261130/`) の phys F2
- 観測: Pixel 3a(自動回転 1/0 で開始)で、回転したシナリオの終わりに 1/0 でなく 0/0 が書き戻され、後続のシナリオでも launchApp の頃に 0/0 になる(0.5 秒ごとに設定を読んだ時系列)。回転しないシナリオだけの run では起きない。Pixel 4a(0/0 で開始)では起きない
- 材料不足: 控えは子ごとのインスタンス変数で、子をまたいで持ち越す筋がコードに無い。0/0 を書いた主体(子の書き戻し・起動の monkey・ホストの戻し)を分けていない
- 測定(2026-11-30・手元の Pixel 3a・同じ `Phys5_Rot` に一時の出力を入れて9回・`_work/oi442-20261130/`): 再現は1回(r3)。そこでは、回転したシナリオの終わりの戻しが
  正しい値(user 0・auto 1)を書いた後、**次のシナリオの起動の前の読みが auto 0 を拾い**、起動の後の戻し(`rotationRestoreWrites`)がその誤った「起動前」を
  0/0 として書き戻し、続く `rotateTo` の控えも 0/0 を元の値として取った(症状どおり)。その回は書き込みの完了時刻を記録していなかった。完了時刻と直後の読み返しを
  足した後の8回(0.5 秒ごとの設定の読みを並べた3回を含む)は、書き込みは約 0.2 秒で終わり、次の子の起動前の読み(約 2 秒後)は毎回正しい = 再現 0/8。
  誰が auto を 0 にしたか(前の子の書き込みの遅れか、端末側の書き換えか)は分けられていない(直さない)
- 次の一手: 再発したら、起動前の読みの時刻と、前の子の書き込みの完了時刻を並べて読む(今の出力の形は `_work/oi442-20261130/` の r4〜r9 の PROBE442 の行)
- 検証の所要(11/30): 約15分(1回 約1分20秒 × 9)

### OI-378 Android の Emulator で、入力した欄を ACTION_SET_TEXT の後に見つけ直せず赤(文字は入っている)
- 状態: 再現済み
- 確認: ac3b32b62(2026-11-24)
- 属性: 低頻度
- 運用: 再実行で吸収 — 手元の同じ OS の Emulator では緑
- 優先度: 低 — 1回・リモートの1台だけ

出典: シナリオ作成の評価 11回目(2026-11-24・`_work/scen-eval-20261124c/`。作成 53 セッション(完了前の `ft_start_run` を初めて許した回)・本番 147 回・延べ 467 本・緑 353。各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・本番のログは `logs/run-*.log`)
- 直しの見込み(未測定): `setTextAppendingAt` / `setTextAppending` は最初の ACTION_SET_TEXT が受理されたノードを控えて以後はそのノードだけを読む・撃つ形にした(二重入力の予防が目的)。控えたノードを固定するので「見つけ直し」自体が要らなくなり、この症状も消える見込み。控えを取り直せない(refresh が false)まま期限が来たときだけ、従来の文言 + refindFacts で赤になる。測ってから消す
- 観測: s_contacts_and(M1Max の Pixel 10 Pro(Android 17) Emulator)の `type ".textField&&placeholder=名||.textField[3]" "タロウ"` が `cannot type into the field that was tapped (the field could not be found again after ACTION_SET_TEXT was accepted, 4000ms waited; read back "", refresh ok, ACTION_SET_TEXT accepted 2 times, the IME window is in front …)` で赤。失敗時の木では名の欄が `value="タロウ" ph="名"`、よみがなの欄にも `value="タロウ"`(入力で画面が変わった)。手元の同じ OS の Emulator は緑。作成者の「入力でプレースホルダが消えて指し直せない」は誤り(入力後の木にも `ph="名"` があり、見つけ直しはセレクタを使わない)
- 材料: 見つけ直しは `AndroidRunner/…/InputInjector.java` の `findEditable(root, shortId, x, y, bounds)`。id の無い欄はタップ座標で追う。どの候補を拾った(拾えなかった)かの記録は無い
- 次の一手: 見つけ直しの候補の数と座標を注記に残す口を足し、次に出たとき「座標が外れたのか・欄が作り直されたのか」を分ける
- 処理(2026-11-24): 次の一手(見つけ直しの候補を注記に残す口)は Android のブリッジの変更なので、次の Android ブリッジの版上げで入れる(147 は要素の出どころの申告 = DR-230 だけで上げ、同乗させていない)
- 処理(2026-11-25・Android ブリッジ 148): 欄を1つも引けなかった周回にも、見つけ直しの候補の事実(findEditable が拾うもの)を失敗文に載せるようにした。次に出たら失敗文で「座標が外れたのか・欄が作り直されたのか」を分ける
- 照合(2026-11-25 夜・`fleetest/TestProjects` と `_work` の 11/24 以降の結果・ログを全数): 同じ文言は 11/24 の元の1回だけ(新しい発生なし)。Android ブリッジ 148 の材料(見つけ直しの候補の事実)は出たときに読む
- 2026-11-26(測る余地の見直し): 測る口は Android ブリッジ 148 で入っている。発生はリモートの1台で1回だけで、手元の同じ OS の Emulator は緑 = 出るのを待つ
- 検証の所要(11/26): 台帳の読み 約3分
- 測定(2026-11-30・手元の Emulator emulator-5554・Android 17・連絡先の新規作成): 元の手 `type(".textField&&placeholder=名||.textField[3]", "タロウ")` と replace の2回を MCP で 3/3 緑(欄の値は打った文字・よみがなの欄は空のまま =
  元の観測の「よみがなの欄にも同じ文字が入る」画面の変化が手元の連絡先では起きない)。11/24 以降の結果・ログの全数に同じ文言は無い(今日の日付で当たったのは 11/8〜9 の記録の控えだけ)。測る口(Android ブリッジ 148 の見つけ直しの候補)は出たときに読む
- 検証の所要(11/30): 約10分

### OI-405 iOS Simulator で表示条件がアプリへ届かない事象が、907252fa2 の直しの後にも出る(xcuitest モードは検知の口が無く後続の確かめで赤)
- 状態: 再現済み
- 確認: 05f53a121(2026-11-27。907252fa2 = clearAppData で cfprefsd を起こし直さない直しを含む)
- 属性: 低頻度
- 運用: ①inapp-boost: 再実行で吸収 — `setAppearance` が「did not reach the app」で赤 → SpringBoard の起こし直し → 回し直しで緑 ②xcuitest モード(MCP の `ft_run_scenario` を含む): 要注意 — `setAppearance` は緑のまま。アプリの表示で外観を確かめるシナリオなら赤にできる。確かめないシナリオは light の画面のまま緑
- 優先度: 中 — 既定の inapp-boost は検知して赤にする。黙って誤るのは既定でない xcuitest モード(と MCP)だけで、外観を確かめるシナリオなら後続で赤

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

### OI-413 XCUITest の指の合成が届かなくなった台で、MCP の ft_tap が done・DSL の座標ドラッグが ✅ を返し、ツールは「frozen screen」の離脱でしか言わない(M1Ultra の Simulator)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 低頻度・環境側
- 運用: 要注意 — その台では操作が届かないまま緑になりうる。凍結の離脱が続く台は起こし直す
- 優先度: 中 — 届かなかった操作が緑(多くは後続の検証か凍結の検知で赤・再キューになる)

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

### OI-482 iPhone Duo の開いた画面で、xcuitest モード(と MCP)の操作を測れない(開くと Simulator の testmanagerd が落ちる)
- 状態: 再現済み
- 確認: a424baa4c(2026-12-02)
- 属性: 環境側・据え置き
- 運用: 回避不可 — 開いた画面の xcuitest モードは測れない。既定の inapp-boost は開いた画面・閉じた画面とも送れる(2/2)
- 優先度: 低 — 既定の inapp-boost では起きない(xcuitest と MCP の開いた画面だけ)

出典: 評価 14回目の duo_e2ex_rn(iPhone Duo -02・開いた画面)で `scrollTo "#nav_search" — FAILED: nothing moved at all during the search …`(MCP の `ft_batch` の DSL でも同じ)
- 観測(2026-12-02・Duo -02・xcuitest): `unfold` の直後に XCUITest のランナーが答えなくなる(起動の前に開いても・起動してから開いても 4/4。アプリを起こさずに開くだけの回は 1/1 で生き残った)。
  同じ時刻に Simulator の testmanagerd(XCTest のデーモン)の .ips が毎回あり、落ちた場所は 5/5 とも `-[FBSDisplayMode _initWithWidth:height:…]`(EXC_BREAKPOINT。
  `FBSDisplaySource observeValueForKeyPath` からの画面の構成の変化の通知 = 開いて内側の画面へ切り替わる処理)。SpringBoard / InputUI が同じ assert で落ちる既知の形(`SimulatorCrashReport.screenSystemProcesses`)と同じ系統
- 直した(2026-12-02): 落ちた回の報告で testmanagerd を名指す(`screenSystemProcesses` に足した。ヘッダに bundleID が無いので app_name で照合)。
  デバイスで `testmanagerd 1 time (the XCUITest runner loses its test session …)` が出ることを確かめた
- 据え置き(2026-12-02): 評価で見た「開いた画面で1pt も動かない」は、ランナーが開いた画面で生き残った回の事象で、今は再現の手段が無い(測れない = 判定できない)。
  Xcode / Simulator の更新で testmanagerd が開閉に耐えるようになったら、開いた画面の `scrollTo` の trace(払いの座標)を採る
- 検証の所要(2026-12-02): 開閉の再現と .ips の突き合わせ・報告の直しと確かめ 約30分

### OI-425 OCR の無い macOS 26 の機械で、CMP の文中のリンクへの `tap(linkText:)` が両モードで「cannot find the link text」で赤(SwiftUI の inapp-boost は直した)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 環境側・据え置き
- 運用: 回避不可 — macOS 26 の機械(M4Max)の inapp-boost だけ。macOS 27 の機械では OCR で引ける(2026-12-02 に M2Ultra の E2EY-CMP で確認)
- 優先度: 低 — 特定の機械だけ・赤になる側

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

### OI-315 E2EX-CMP の iOS(M4Max)で、検索バーの入力欄を空にできず赤(clearInput が「空にできない」/「成功と言ったが値が残る」)
- 状態: 再現済み
- 確認: b1707fd1c(2026-11-27。原因は観測済み = M4Max の macOS 26 で OCR が使えない)
- 属性: 環境側・据え置き
- 運用: 回避不可 — macOS 26 の機械(M4Max)では毎回赤。macOS 27 の機械では緑(DR-236)
- 優先度: 低 — 特定の機械だけ・赤になる側(誤った緑ではない)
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
- 全マシンの回帰(2026-11-29 夜・60b0037b2・xcuitest モード込み・`_work/regress-20261129b/`): M4Max の E2EX-CMP の xcuitest モードで S0030・S0040 が同じ形(`could not empty the field (12 character(s) still there after 4 round(s))`)。他の機械は緑
- 全マシンの回帰(2026-11-30 未明・3d0bd723c・xcuitest モード込み・`_work/regress-20261130/`): M4Max の E2EX-CMP の xcuitest で S0030・S0040 が同じ形。他の 37 対象は全部緑
- 全マシンの回帰(2026-11-30 昼・dc7f30d58・`_work/regress-20261130d/`): M4Max の E2EX-CMP(inapp-boost)で `検索バーで検索できること` の S0030・S0040 が `clearInput("#field_search")` の「could not empty the field (12 character(s) still there after 4 round(s))」で赤(2本)
- 探索 2026-12-03(`_work/explore-20261203/`・版 fc21726d9)の r1-im4 F1: M4Max の E2EX-CMP(inapp-boost・broadcast 4周)と xcuitest モードで S0030・S0040 が同じ形の赤(毎回)

### OI-184 iPhone Duo の開閉の後に SpringBoard が落ちる(FBSDisplayMode の assert)
- 状態: 再現済み
- 確認: コミット未記録(2026-11-06)
- 属性: 環境側
- 運用: ④再実行で吸収(iPhone Duo だけ・環境側)
- 優先度: 低 — Duo だけ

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

### OI-450 iPhone Duo の Simulator(Duo 専用の iOS 27.2 ランタイム 24B91016s)で、SpringBoard が約13秒おきに落ち続け、台が使えなくなる
- 状態: 再現済み
- 確認: 1e1eb84c7(2026-11-30)
- 属性: 環境側・低頻度
- 運用: 回復の操作が要る — モニターの見張り(PosterBoard が 30 分に 10 回を超えたら Simulator を止める)が止めるので、その間の run が誤って緑にはならない。落ち続ける台は削除して同じ名前・機種・ランタイムで作り直す(UDID は変わるが、プロファイルは名前で引くので設定の変更は要らない)
- 優先度: 低 — OS の側の不具合で、ツールは検知して止めている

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
