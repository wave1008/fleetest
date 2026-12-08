# 残件(未解決の不具合の候補)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 未解決の不具合の候補(探索・回帰・負荷テスト・仕様監査で見つかり、まだ直していないもの) | 未解決の不具合の候補を探す/足す/直したら消すとき | 直した項目の経緯(→ コミット)・設計判断の根拠(→ [maintainer-notes/](maintainer-notes/README.md))・仕様監査で「欠陥ではなかった」と確かめた項目(→ MN-106) |

未解決の項目だけを置く。いまの項目の多くは探索の周回(20分・10/29 から。経緯は MN-107)と回帰で観測したもので、各項目に観測した日付・範囲・回数を書く。「状態」の「推測」は、症状の経路をコードから推して特定したもの(デバイスで再現していない)。

直したら項目を消す(経緯はコミットに残す)。低頻度で優先度が低く誤った緑の恐れが無いものは、直していなくても消す(出たら新しく起こす = DR-239)。検証・再現を試したら本文に `- 検証の所要(<日付>): <何をして>・<時間>` を書き、次の見積もりに使う(消す項目の所要は docs/verification/judgment.md の「残件の検証の所要(目安)」の節へ)。新しい残件は同じ形(見出しの ID と題・状態・確認・属性・運用・優先度の5行・本文)で足し、属性の節へ置く。
各項目は属性の次に `- 運用:` を置き、直らないまま運用で回避できるかを書く(**回避可** = 書き方・環境で避けられる / **再実行で吸収** = 低率の赤 / **要注意** = 誤った緑。押した後に結果を確かめるシナリオなら赤にできる / **回避不可** = 運用では避けられない / **合否に響かない** = 文言・注記・表示・時間の損だけ)。小項目ごとに違うときは番号ごとに書く。その次に `- 優先度:` を置く(**高** = 黙って合否を誤るか、普通の書き方で避けられない赤 / **中** = 誤った緑だが後続で赤になるか、避けるのに知識が要る / **低** = 回避可・再実行で吸収・合否に響かない・MCP や特定の機械だけ)。その次に `- 費用: 軽 | 重 — 見込みの根拠` を置く(**軽** = 目安として 1〜2時間・レビュー3回以内で終わる見込み。DR-268)。

**着手するかは優先度でなく、誤った緑かどうかと費用で決める(DR-268)**: 運用が「要注意」「回避不可(見逃し)」の項目は費用によらず直す(判定の材料が取れることを先に確かめる)。それ以外(回避可・再実行で吸収・合否に響かない)は軽ければ優先度が低でも直す。重いと見込んだものは、いきなり据え置きにせず先頭の属性を要測定にして置き、測った結果か直している途中で軽く収まらないと分かったら据え置きへ移す(見込みだけでは移さない)。作業中に目安を超えたら止めて報告する。測った記録は最終の結果と所要だけを本文に残し、版ごとの陽性対照のような途中の経緯はコミットに残す。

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
| 着手可 | 原因を観測していて(MN-108)、次の手が決まっているもの | 2 | OI-631・OI-651 |
| 要測定 | 症状は観測したが原因は推測のもの。次の一手は原因を測ること(推測のまま直さない = MN-108)。または赤になる側で費用を重いと見込んだもの(軽く収まるかを測る。DR-268) | 48 | OI-198・OI-269・OI-320・OI-378・OI-406・OI-483・OI-506・OI-552・OI-580・OI-582・OI-583・OI-584・OI-591・OI-592・OI-596・OI-597・OI-600・OI-602・OI-603・OI-609・OI-610・OI-612・OI-613・OI-615・OI-617・OI-618・OI-620・OI-622・OI-624・OI-626・OI-628・OI-633・OI-638・OI-639・OI-640・OI-641・OI-643・OI-644・OI-646・OI-647・OI-648・OI-649・OI-655・OI-658・OI-660・OI-661・OI-662・OI-663 |
| 要判断 | 直し方の選択をユーザーが決めるもの | 0 |  |
| 木に材料なし | 木(スナップショット)に判定の材料が無く、ブリッジの申告など別の材料が要るもの | 27 | OI-156・OI-161・OI-163・OI-170・OI-200・OI-205・OI-211・OI-216・OI-238・OI-245・OI-279・OI-386・OI-387・OI-411・OI-422・OI-434・OI-445・OI-448・OI-504・OI-505・OI-526・OI-552・OI-555・OI-558・OI-570・OI-583・OI-604 |
| 低頻度 | たまにしか出ない(数十〜数百回に1回)か、しばらく再現していないもの。効果の判定や再現に多くの周回が要る | 20 | OI-146・OI-161・OI-163・OI-198・OI-269・OI-320・OI-325・OI-378・OI-405・OI-406・OI-412・OI-413・OI-450・OI-483・OI-505・OI-506・OI-552・OI-640・OI-648・OI-663 |
| 環境側 | OS・Simulator・GPU・マシンの側が原因と測定で分かった部分があるもの。ツールは検知と回復まで | 11 | OI-184・OI-198・OI-235・OI-315・OI-406・OI-413・OI-425・OI-450・OI-482・OI-506・OI-564 |
| 据え置き | 直さないと決めたもの。症状が出たら見直す | 61 | OI-58・OI-140・OI-155・OI-161・OI-168・OI-170・OI-172・OI-181・OI-182・OI-184・OI-186・OI-192・OI-193・OI-194・OI-195・OI-197・OI-200・OI-201・OI-202・OI-204・OI-205・OI-206・OI-207・OI-208・OI-209・OI-210・OI-211・OI-216・OI-219・OI-224・OI-225・OI-235・OI-238・OI-253・OI-255・OI-256・OI-279・OI-282・OI-291・OI-298・OI-315・OI-370・OI-379・OI-386・OI-411・OI-425・OI-427・OI-435・OI-441・OI-445・OI-448・OI-450・OI-466・OI-474・OI-480・OI-481・OI-482・OI-484・OI-504・OI-526・OI-564 |

低頻度の項目は、手順のシナリオが分かるものを `Scripts/soak.py` で空いた機械に回し続けて出た回を貯める(対象の表は `Scripts/soak-targets.json`・使い方は docs/verification/operations.md)。各ステップの判定の分かれ目は結果 JSON の `trace`(docs/results-json.md)に残る。

## 着手可

### OI-631 実機 SE3(xcuitest)の横向き・キーボード表示中に `tap(…, scroll: .down)` を撃つと、「容器の中へ寄せる」払い(clip-recovery-drag)が対象や隣のボタンを押す(入力クリアが最大3回押される・送信を押さずに隣のクリアを押して ✅)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 着手可
- 運用: 要注意 — 別のボタン・同じボタンの多重の押下(送信・購入なら取り返しがつかない形)。送信の形は後続の検証で赤になる。scroll: を付けない素の tap は寄せずに押す(対照 1/1)
- 優先度: 高 — 黙って別のボタンを押して ✅・多重の実行
- 費用: 軽 — 見込み: 寄せの後の読みで画面が変わったら止める分岐を足す
- 一部を直した(2026-12-08): 中身が動いていない探索では、寄せの払いの始点を押せる要素の上・16pt 以内に置かず、置けなければ寄せも探索の払いも撃たずに止める(`dragStartOffPressables`・`refusedDragStop`。中身が動いた探索で断ると、全面が押せるタイルのグリッドの E2E が赤になった = E2EY-iOS / RN の xcuitest)。残りは寄せの後に画面が変わっていたら言って止めることと、ステップのタップが撃たれないまま ✅ を返す経路の読み

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 phys F3・F4
- 観測: iPhone SE3(実機・iOS 26.6.2)・xcuitest モード(既定の inapp-boost は Wi-Fi だけの実機で断られるため未確認 = DR-287)・E2E-iOS(SwiftUI)のテキスト入力画面・横向き(667x375)・キーボード (0,215 667x160)。`#btn_input_submit` (16,156 313x62)・`#btn_input_clear` (337,156 313x62) の下端 218 がキーボードの上端 215 に掛かる
  - F3(MCP 5/5・DSL 1/1): `type "#field_single" "cd"` → `tap "#btn_input_clear" scroll: .down` → 「ok (sent 3 drag(s) to bring the element inside its container, but it still sticks out of the container by 4 …) (warning: the screen did not change after this tap — it may have been swallowed …)」→ field_single は empty。DSL の trace: `[clip-recovery-drag] drag 334,181>334,127` → `read r1 … ids -0 +0 text=1`(1本目の寄せの直後に文字が変わった)→ 寄せをさらに2本 → `reason=found contentEverMoved=false`。ブリッジのログでは3本とも「Press (333.5, 182.8) for 0.1 seconds, then drag to (333.5, 128.8) …」、その後に `#btn_input_clear` への Tap の行が無い。対照: 同じ始点・終点の `ft_drag` 1本で "cd" → empty(2/2)
  - F4(MCP 4/4・DSL 1/1): `type "#field_single" "g1"` → `tap "#btn_input_submit" scroll: .down` → 「ok (sent 3 drag(s) … still sticks out … by 4)」だけ → field_single は empty・`#txt_input_submitted` は `submitted=`(送信されていない)。DSL は `tap` ✅ の後 `textIs("submitted=hk")` が `actual "submitted="`。RN の iOS も「sent 2 drag(s) … by 10」+「warning: … swallowed」で送信されず ok(MCP 1/1)。CMP・Flutter の iOS は「nothing moved」で赤(押さない)
- 原因の観測: 観測済み(ブリッジのログの払いの座標・単発の ft_drag の対照) — 寄せの払いの始点 (333.5, 182.8) は送信(x 16〜329)と入力クリア(x 337〜650)の間の 8pt の隙間(画面の中央 x)で、中身は動かないので SwiftUI のボタンが払いを押しとして受ける。払いの始点を決めるコードは読んでいない。ステップ自身のタップがログに出ないまま ✅ を返す理由はコードを読んでいない(推測しない)。「飲まれた」の警告は、払いでクリアが済んだ後に撃ったタップの前後を比べた筋書き(推測)
- 直し方: 寄せの後の読みで画面が変わっていたら、変わったことを言って止める(撃たない = 届いたか分からない操作を重ねない)。ステップのタップが撃たれていない経路は直す前に読む。replay に SE3 の横向きの形を足す(実機の形なので Simulator で同じ配置を作れるかを先に確かめる)

### OI-651 隠れたもの・見えない所に居るものへの案内の文言: 隠れる FAB を払い戻しで見つけた ✅ に「行き過ぎ・scrollFrame: で刻め」と言う・RN の FAB の失敗文から scroll: の案内が止まり位置しだいで消える・折り返しの下の遅延表示への waitForDisplay が「not found」だけ・下端で切れた文字の可視性の赤に寄せの対処が付かない(Android)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 着手可
- 運用: 合否に響かない — 文言だけ(合否は正しい)
- 優先度: 低 — 文言(事実と違う帰属・従えない対処・対処の欠け)
- 費用: 軽 — 見込み: ②③は判定の条件(切られた行の数え方・容器の下へ動けるか)を文言の分岐に足す
- 一部を直した(2026-12-08): ①(前向きの読みに一度も居なかった対象は「行き過ぎ」と言わない)と④(容器の縁で切られた枠も容器に切られたと数え、対処を2行目に置く)。残りは②③

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r3 alocal F2・F3・r3 amax F2・F4
- 観測:
  - ①r3 alocal F2(手元 Pixel 10 Pro(Android 17)-01〜-03・E2EY-CMP の「スクロールで隠れるバー」・縦・4/4): `scrollDown()`(バーと FAB が隠れる)→ `tap("#fab_hiding", scroll: .down)` ✅ ⚠️ `found by sweeping back after overshooting it (specify scrollFrame: to step within the container instead)` → `textIs("hide=fab")` ✅。trace は前向きの払い 9 本で一覧の末尾まで送った後(対象は一度も木に居ない)、`[reverse-sweep-drag] drag 640,882>640,1889` 1本の直後の読みで `top=bar_top_hiding@546 ids -4 +12` = 上へ払い戻したから隠れていたバーと FAB が戻った。tap 1回に 12.4 秒。対照: 素の `tap("#fab_hiding")` の失敗文は「… hidden by scrolling (for example a bar that hides while the list scrolls), add scroll: …」と隠れるバーの形を知っている
  - ②r3 amax F4(M1Max の Pixel 10 Pro(Android 17)・E2EY の「スクロールで隠れるバー」・縦): `tap("#row_h_40", scroll: .down)` の後の素の `tap("#fab_hiding")` ❌。Flutter(2/2)は `If it is off the screen or was hidden by scrolling …, add scroll: …` を言う。RN は `add waitSeconds:` だけ(5回中4回)。RN で送りの止まり位置を変えた3本では、端の行が兄弟の高さの半分以上残る形で scroll: の行が消え、半分未満の形(`row_h_23` 5 / `row_h_39` 7)だけで出た
  - ③r3 alocal F3(手元 -01〜-03・E2E-CMP の非同期表示画面・横向き・4/4。同じ手の View は ✅): `tap("#btn_delay_8")` → `waitForDisplay("#txt_delayed", waitSeconds: 12)` ❌ `element not found: id=txt_delayed (timeout 12s)`(続く行なし)。失敗時の要素一覧は `scrollView scroll (204,444 2604x572)` の中に `state=done` まで = 遅延表示は出た後で、容器の下端の下(折り返しの下)に居る
  - ④r3 amax F2(M1Max -01・-03・E2E-Flutter のライフサイクル画面・横向き・3/3): openURL で着地した後の `select("#txt_last_deeplink").textIs("deeplink=…")` → select は「⚠️ not visible: returned an empty element」の ✅、textIs は「present in the tree but not visually visible」の ❌ で、どちらも寄せの対処を言わない。失敗時の木は容器 `(966,396 1080x668)` の下端 1064 に対し `txt_last_deeplink (1014,1032 984x32)`(文字の高さ 60 のうち 32 だけ容器の内)
- 原因の観測:
  - ①観測済み(trace) — `scroll-search-end` は `reason: found`・`lastSend: reverse-sweep-drag`。注記は「払い戻しで見つかった」を一律に「行き過ぎ」と言う。行き過ぎかどうかは前向きの読みに一度でも対象が居たかで分かる(trace にある)
  - ②観測済み(コードと木) — 案内の前提 `StepExecutor.contentOverflows`(Sources/FTCore/StepExecutor+ScrollOffHint.swift:83-102)は、縁をまたぐ要素が無いとき「縁に接し、高さが同じ幅の兄弟の中央値の半分に満たない行」を切られた行とみなす。RN の端の行は半分以上残るので当たらない。「送る前に居た id が送った後に木から消えた」形は見ていない
  - ③材料不足(案内が出ない仕組みはコードを読んでいない)。対象が出ていて容器の下に居ることまでは失敗時の要素一覧と `state=done` で観測
  - ④観測済み(コードと木) — FM の赤の文 `stageFMRed`(StepExecutor+VisibilityPipeline.swift:953-959)は容器に切られた形の対処 `scrollContainerClipFact`(同:1046-1052)を添えるが、条件 `TapTargetGeometry.centreOutsideScrollContainer` は中心が容器の外かで決める。Android の木は容器の外へはみ出す要素の枠を見える範囲へ切って返す(ScrollOffHint.swift:80-81 のコメント)ので、中心 y=1048 が容器の内になり対処が付かない。対処が1行目の末尾に「 — 」でつながる形も DR-283 の取りこぼし
- 直し方: ①前向きの読みに一度も居なかった対象を払い戻しで見つけたときは「行き過ぎ」と言わず、隠れるバーの形(上へ送ると現れる = `scroll: .up`)を言う ②「送る前に居た id が送った後に木から消えた」も切られた中身として数え、フレームワークで案内が割れないようにする ③画面に下へ動ける容器があるときは waitForDisplay / exist の「見つからない」にも「折り返しの下かもしれない・`exist(…, scroll: .down)` / scrollTo」の行を出す(③は直す前に出ない仕組みを読む。12/08 に直した setSliderValue の「scroll: を持たないコマンドが waitSeconds: だけ案内する」と同じ型 = DR-288)④容器の縁に接して切られた枠も「容器に切られた」と数えて寄せの対処を出し、対処は2行目に置く(DR-283)

## 要測定

### OI-483 xcuitest モードで、Simulator のキーボードが日本語のかなのとき、`type` が欄に何も入れないまま注記付きの ✅ になる
- 状態: 再現済み
- 確認: 9177abc78(2026-12-02)
- 属性: 要測定・低頻度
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

### OI-552 CMP の iOS でドロワー・日付ダイアログを開いたまま `notExist(…, scroll: .down)` を撃つと、直後の `exist`(開いたままの面の要素・画面は止まっている)が「古い絵」(`stale-screenshot`)と判定されて毎回約 4.6 秒余計に待つ
- 状態: 再現済み
- 確認: 038021b5a(2026-12-04)
- 属性: 要測定・木に材料なし・低頻度
- 運用: 合否に響かない — 時間の損と誤った注記 `stale-screenshot`(合否は緑)
- 優先度: 低 — 余計な待ち(3.6〜4.7 秒/回)
- 費用: 重 — 見込み: 絵と木の指紋からどちらが遅れたか分けられない。soak 通算0/21で再現も弱い

出典: 探索 2026-12-04 の r3-im4 F1
- 観測: M4Max iPhone 18 Pro(iOS 27.2)-01 / -02・E2EX-CMP のドロワー(ModalNavigationDrawer)と日付ピッカー(DatePickerDialog)・inapp-boost・DSL。`launchApp(); tap("#nav_drawer", scroll: .down); tap("#btn_open_drawer"); exist("#drawer_item_inbox"); notExist(<裏の #btn_open_drawer か 無い #im4_nope>, scroll: .down); exist("#drawer_item_inbox")` の最後の exist が durationMs 6086〜6195・waitMs 4589〜4664・notes `["stale-screenshot"]`(ドロワー 8 回中 6 回・日付ダイアログ 1/1)。H005・J005 だけ 134〜138ms・注記なし。日付ダイアログ: `notExist("#btn_open_date", scroll: .down)` の後の `exist("#btn_date_ok")` が 5111ms・waitMs 3588。対照(モーダルなしの同じ画面・3/3): exist は 132〜137ms・注記なし。前後の形: 遅い回も早い回も、前の `notExist(scroll:)` は説明に「(fell back to XCUITest)」が付き(対照には付かない)・trace は `scroll-search-end {container: none, contentEverMoved: false, swipes: 2, reason: content-unmoving}`・modal-gate の段なし(ドロワーは modalScope の申告が無い)。ドロワーは閉じていない
- 材料: 観測(12/4 夜の soak 33/33)= 基準にした木が移り変わりの途中(ドロワーの裏の画面が残り暗幕のボタンが無い)で、絵だけが最終の形だった。「絵が同じで木が変わった」は「絵が古い」とも「前の木が古かった」とも読め、**どちらが遅れたかは絵と木の指紋からは分からない**(本物の古い絵 = E2E-RN の WebView の `wv_result=-` も、木が新しく絵が止まったまま安定する同じ形)。以下の当初の推測(XCUITest に退いた絵)は外れ
- 次の一手: 見分ける材料を先に取る(ブリッジが「木がまだ移り変わっている」を申告する・木の取得の前後で画面の更新を数える 等)。材料なしに「消えた要素は覆いの裏だった」「足された要素はラベルの無いボタン」のような形で古い絵の判定を外すと、本物の古い絵を黙って通す(MN-108・反例を同じ材料で見分けられない)。`stale-frame` の差の足跡(`treeDiffFacts`)は測る口として残す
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

### OI-406 `fleetest` という名前のプロセスだけ OCR が何も読めなくなり、doctor が ❌ と再起動を案内する(同じバイナリを別の名前にすると読める・シナリオの実行は読める)
- 状態: 再現済み
- 確認: d89c7a80d(2026-11-29。M2Ultra で 02:57〜03:12 に止まり、長生きのプロセスを止めて戻った)
- 属性: 要測定・低頻度・環境側
- 運用: 合否に響かない — 止まるのは `fleetest` という名前のプロセスの OCR で、シナリオのバイナリ(`fleetest-scenarios-*`)は読める。ただし doctor が ❌ と「再起動で戻った」を出すので、利用者は要らない再起動をしうる
- 優先度: 中 — 合否は変えないが、doctor の答えがシナリオの実行の OCR を代表していない
- 費用: 重 — 見込み: OS 側の挙動で、①②③の測定がまだ要る。長生きプロセスを止めると戻る程度まで
- 観測(2026-11-29): サンドボックスの件(56d28ee45・0d3198684)の確かめの最中、`swift build --product fleetest` で作り直した直後から、外で撃った `fleetest doctor` の OCR が 4/4 で ❌。同じ時刻に ①別に作った小さなプログラムは同じテスト画像を読めた ②同じバイナリを `ftcopyA` の名前でコピーすると外で ✅ ③`ftcopyB` をサンドボックスの中で撃ち(⚠️)、続けて外で撃つと ✅ = サンドボックスの実行は原因ではない ④シナリオのバイナリ `fleetest-scenarios-E2E-iOS compile-ocr` は en-US・ja-JP とも読めた(44 秒のコンパイルの後)。直前の同じ手順(1回前の作り直しの後)では外の doctor は ✅ だった
- 原因の候補を1つ外した: `~/Library/Caches/fleetest/com.apple.e5rt.e5bundlecache` を退避して撃つと、作り直されたキャッシュでも ❌(1分7秒)= そのキャッシュではない(退避した元に戻した)。プロセス名ごとの状態が他の場所(システムのデーモン側等)にあると推測するが、見ていない
- 戻った(2026-11-29 03:12): `monitor pause` の後、利用者がモニターの「全て終了」で残りを止め、`fleetest` という名前のプロセスが1つも無い状態にすると、再起動なしで doctor の OCR が 2/2 で ✅。`monitor resume` でモニター(`api monitor`・`api host-metrics`・リモートへの `remote exec`)が起き直した後も ✅(03:14)。止めたのは長生きの `fleetest` のプロセス全部とブリッジ全部が同時なので、どれが止まった状態を抱えていたかは分けられていない。止まる直前に起きたこと: 長生きのプロセスが動いたまま、その実行ファイル(`.build/out/Products/Debug/fleetest`)を `swift build` で2回作り直した(1回目の後は ✅・2回目の後から ❌)= 作り直しとの関係は推測
- 次の一手: ①次に止まったとき、長生きのプロセスを1種類ずつ止めて(FM の常駐 → `api host-metrics` → `api monitor`)戻る種類を分ける ②止まる起点を測る(長生きのプロセスを動かしたまま実行ファイルを作り直すと止まるかを繰り返す)③doctor の OCR の確かめを、シナリオの実行と同じ名前の子で行う形にするかは、①②の後に決める(判定の置き場を変える決定になる)
- 検証の所要(2026-11-29): 名前違いのコピー・キャッシュの退避・シナリオのバイナリでの確かめで約 10 分。長生きのプロセスを止めて戻るかの確かめで約 5 分
- 測定(2026-11-30 未明・M2Ultra の再起動の後): 次の一手②を試した。長生きのプロセス(`api monitor`・`api host-metrics`・`api retention`・`api fm-serve`)が動いたまま、ソースの時刻を変えて `swift build --product fleetest` で実行ファイルを3回作り直し、そのたびに `fleetest doctor` の OCR を読むと 3/3 で ✅ = 「動いたままの作り直し」だけでは起きない。起点は分からないまま。属性を「低頻度」へ(次に止まったら①の順に長生きのプロセスを1種類ずつ止めて分ける)。検証の所要: 約 3 分

### OI-320 Flutter の iOS で `type(sel, text, replace: true)` が「tapping the input field did not give it keyboard focus within 1.5s」で赤
- 状態: 再現済み
- 確認: 667a5a9 + 作業ツリー(2026-11-20)
- 属性: 要測定・低頻度
- 運用: 回避可 — 空の欄なら replace を外す
- 優先度: 中 — docs の書き方で赤
- 費用: 重 — 見込み: 単独 6/6・負荷下 48/48 で再現せず、観測は並行11本の時の2回だけ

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

### OI-269 M1Max の iPhone 17e で SpringBoard が落ちてランナーを起動できず、再実行でも同じ失敗(自分では起こし直さない)
- 状態: 再現済み
- 確認: 0b9a7aeb6 + 作業ツリー(2026-11-18)
- 属性: 要測定・低頻度
- 運用: 再実行では吸収できない — 手で起こし直す
- 優先度: 低 — 特定の機械だけ
- 費用: 重 — 見込み: 環境側。起こし直しで直るかの材料不足で、次に出るのを待つ

出典: シナリオ作成の評価(2026-11-18・`_work/scen-eval-20261118/`。AI のセッション 26 本が作った 215 本を、作成と別の端末で本番の経路 = `fleetest run`・inapp-boost・テキストの可視性検証ありで回した。一覧は同フォルダの `ISSUES.md`・各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・実行ログは `logs/run-*.log`)
- 測定(11/18・M1Max のランナーの `bridge-8130.prev.log`): `Simulator device failed to launch com.example.ftrunner.uitests.xctrunner.` / `Host is down` / `Failure Reason: The system shell probably crashed.`。11/18 の処理の時点では SpringBoard は動いていた(終了状態 -6 = 一度落ちて起動し直された跡)ので、起こし直しで直るかは測れなかった
- 直した(11/18): 外部構成のディスパッチのレポートのパス・可視性検証の切り抜きの置き場。Simulator でランナーを起動できなかったとき、xcodebuild のログの理由(`Finished with error` と `Failure Reason`)を初回の文言に出す(`BridgeLauncher.simulatorLaunchFailureReason`)
- 材料不足: SpringBoard が止まった状態で、shutdown → boot で直るか
- 観測(11/18・2回目のシナリオ作成の評価): M1Max の iPhone 17e を2回(e2e_ios_sim・e2ey_cmp_ios の本番の経路)使い、どちらも起動できた(SpringBoard の落ちは出ず)= 低頻度のまま
- 次の一手: 次に起きたとき、手で起こし直して直ることを測る。直るなら、供給で1回だけ起こし直して効いたかを測る形(`RunnerRestartFutility` と同じ規律)を入れる
- 測る口(2026-11-25): ランナーの起動の時間切れとワーカーの蘇生の前に、SpringBoard の launchd の状態と直前の統合ログを保存する(Duo の XCUITest ブリッジの起動の時間切れと同じ日に入れた口)。次に出たら `diagnostics/` の採取で SpringBoard が止まった時刻と終わり方を見る

### OI-198 Vision の異常で `existImage` が距離 0.000 の別の行を返す(機械の状態で出る)
- 状態: 再現済み
- 確認: 9d8f94471(2026-11-10)
- 属性: 要測定・低頻度・環境側
- 運用: 再実行で吸収 — 主に長く動かしたマシンで出る(再起動の後は 0/96。11/10 に再起動から 6.9 時間でも1件)。誤った行を返すと後続の `idIs` が赤にする
- 優先度: 中 — 見つけた要素を取り違える(後続の検証が赤にする)
- 費用: 重 — 見込み: 長時間動かした機械の状態で出る環境側。採り口は11/11に入れて待ち

E2E-Flutter の Android の「画像で要素を探す」S0040 の `existImage("[Diagnostics Nav]", threshold: 0.03, scroll: .down).idIs("nav_diagnostics")` が、距離 0.000 で木の先頭の行 `nav_selector` を返して `idIs` が赤(043600661 の回帰・手元の8台で回し直して 2/24・4/24)。同じ時期に `existImage("[Checkbox]")` が距離 0.369 で見つからない赤も出た(一色の絵の赤は台帳から外した = DR-239)。
- 11/7(対照): 11/6 の版 d2dd8d1e4(ブリッジ v126。古い版は新しいブリッジを自動で引き下げないので `adb uninstall com.example.ftbridge` してから)と HEAD を手元の8台で交互に3周ずつ = `nav_selector` は 3/24 と 9/24(p≈0.1 = 差と言えない)。画像の照合のコードは両版で同一 = 11/7 の変更への帰属は否定
- 11/8: 照合の記述に同じ距離の候補の数と次点の距離を足した(cd6a3f792 = `found (distance …, N candidates at that distance, next …)`)。マシンの再起動の後は手元の8台で4周 96 本すべて緑で、S0040 は 24 本とも特徴量では閾値に届かず分類器で採った(`distance 0.066 > threshold 0.030`)= 健全なら正しい行でも 0.066 で、別の行が 0.000 になるのは候補の特徴量が壊れたときだけ。今の門(白紙との距離・見本の取り直し)は候補の計算の前にしか掛からない。次に赤が出たら記述の同じ距離の候補の数で、全候補が並ぶ縮退か(候補の側にも門を掛ける)を確かめてから直す。長く動かした機械の FM・Vision の停止とも重なりうる
- 11/10: 配信を張ったままの全体の回帰(9d8f94471・`_work/regress-20261110b`)で再発。手元は再起動から 6.9 時間 = 「長く動かした機械」だけではない。記述は `found (distance 0.000, next 0.066) / 11 compared` = 同じ距離の候補は1つだけ(全候補が並ぶ縮退ではない)・次点 0.066 は健全なときの正しい行の距離 = 正しい行の計算は健全で、**別の1行だけが 0.000 になった**。直後に手元の6台で3周(72 本)回すと全部緑(正しい行を分類器が 0.066 で採る)。候補の側の門は、何が 0.000 を作るか(その行の切り出しの絵)を観測するまで掛けない
- 11/11(材料の採り口): 通った単数の `findImage` / `existImage` の照合の絵を次の1ステップへ持ち越し、そのステップ(`idIs` 等)が自分の絵を持たずに落ちたらレポートに添える(印 `preceding-image-match`)。照合の記述に採った候補の切り出しの枠(`cropped at x,y wxh`)も出す。**次に赤が出たら、添えた絵のその枠を切り出して 0.000 を作った絵を見る**(白紙・一色・正しい行と同じ絵か)。同じ時刻のその機械の Vision の死活の履歴(`vision-history.ndjson`)も見る
- 評価 13回目(12/01): 長く動かしたこの Mac(FM も死んでいた)で、va_rn_and の `existImage("[Nav Light]")` が距離 0.233 で赤・判定に使った絵(`…judged_by_findImage.png`)が同じ run の別シナリオの画面(木は Home)。ステップは 9.16 秒(単独では 1〜2 秒)。再起動の後に同じ台で 3/3 緑 = 機械の状態の型

### OI-378 Android の Emulator で、入力した欄を ACTION_SET_TEXT の後に見つけ直せず赤(文字は入っている)
- 状態: 再現済み
- 確認: ac3b32b62(2026-11-24)
- 属性: 要測定・低頻度
- 運用: 再実行で吸収 — 手元の同じ OS の Emulator では緑
- 優先度: 低 — 1回・リモートの1台だけ
- 費用: 重 — 見込み: 1回・リモート1台のみ。測る口は148で入り、出るのを待つ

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
- 再発(2026-12-07・探索 phys F2): 探索 2026-12-07 の phys F2(Pixel 4a・実機・Android 13・Gboard・2340x1080)。E2E-CMP のテキスト入力画面を横向きにして `tap "#field_single"; type "#field_single" "rN"` が 6/6 で約 6 秒後に 500 の赤(「cannot type into the field that was tapped (the node could not be refreshed … no read after ACTION_SET_TEXT was accepted … ACTION_SET_TEXT accepted 1 time, the IME window is in front; the field is no longer in the tree while the keyboard is up (it may have been pushed below the keyboard …); refind: 1 editable node(s) in the tree, 0 with id field_single, tap point (1238,758), nearest editable bounds [180,388][2296,407] …, findEditable now picks none; whether the text reached the field is unknown」)。直後の `ft_hide_keyboard` で `#txt_echo_single` が `single=rN`(6 回中 5 回で読み、5/5 とも入っている)。キーボードは全画面でない(`mInFullscreenMode=false`)。同じ手順で View・RN・Flutter の Android(同じ 4a・横向き)は「closed the keyboard (back key)」で ✅・12/06 の縦向きの CMP も ✅・Pixel 3a(Android 12)の CMP の横向きも ✅(3/3)= 4a の横向きの CMP だけで 100%(6/6)。キーボードが出た後の木では `#field_single` が消え、編集可能な節は `#field_multiline`(高さ 19px に潰れた)1 つだけ = 欄がキーボードの下へ押しやられて木から外れ、見つけ直し(`findEditable`)が拾えない。なぜ CMP だけ外れるかは材料不足。「見つけ直しの候補の事実」(Android ブリッジ 148 の材料)がここで出ている。期待は、文字が入った欄を読み返せないだけなら、閉じてから読み返す(他の SUT の type と同じく「キーボードを閉じた」で ✅)か、6 秒待って 500 にしない。OI-378 の運用「再実行で吸収」は実機・横向きの形では当たらない(決定的)・優先度の見直しを検討する。DSL の同じ手のシナリオは未実施(MCP の ft_batch のみ)。

### OI-506 実機の iOS(SE3)でソフトウェアアップデートのシステムアラートが run をまたいで残り、back() が 422 で断られる
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 要測定・環境側・低頻度
- 運用: 回避可 — 台のアラートを手で閉じる
- 優先度: 低 — 実機の台の状態
- 費用: 重 — 見込み: 12/4 に保留ボタンの名前を足して直し済みで、実機で再び出るまで確かめようがない(アラートは出せない)

出典: 探索 2026-12-03 の r1-phys F2
- 観測: SE3 で「ソフトウェアアップデート」のアラートが残ったまま run が始まり、tap 系は注記つきで通り back() だけ 422「a system alert is in front of the app」(2/2)。ボタンを押して消しても別のボタン名(あとでインストール / あとで通知)で再び出た。MCP の ft_snapshot の応答はアラートに触れず、ft_tap だけが断る
- 未観測: シナリオの開始前の掃除(ソフトウェアアップデートの保留を押す = executor.md)がこの台で何をしたか
- 直し(2026-12-04): 2 回目に出た組(あとでインストール / あとで通知)は、開始前の掃除の保留の判定(`ResidualSystemAlertClearing.softwareUpdateDeferral`)が「今夜インストール」と並ぶ「あとで通知」しか押さなかった(実機では押せるボタンが無いと警告だけ = コードで観測)。「あとでインストール」を同じ印に足し、「あとで通知」を押す(英語の綴りは未観測なので足していない)。アラートは意図して出せないので、実機で再び出た回に開始前の掃除の行で確かめる

### OI-580 探索の払いが前面のダイアログ・シートを閉じた後の検証の失敗文が、直前の tap を「画面が変わらなかった・飲まれたかも」と帰属する
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 失敗文の帰属だけ(赤は正しい)
- 優先度: 低 — 文言(事実と違う帰属。Android の横向きのダイアログ・View のシートの形は、払いで覆いが閉じたら探索を止める直しで、この失敗文まで進まなくなった)
- 費用: 軽 — 見込み: 注記 `unchanged-tap-before-failure` の入力を測る

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の alocal F1・amax F7・phys F3(追記)
- 観測: ダイアログを開く `tap("#btn_show_dialog")` の後、次の探索つきの操作が払いでダイアログを閉じ、続く `exist("#txt_dialog_title")` の失敗文が「the preceding tap id=btn_show_dialog did not change the screen at all; the interaction may have been swallowed」(注記 `unchanged-tap-before-failure`)と言う。事実は、タップでダイアログは開いていて(同じ節の直前の `exist("#txt_dialog_title")` が ✅・木の根 `action_bar_root` が trace の r0 に出ている)、閉じたのは探索の払い。alocal F1(Android View の横向き 1/1)・amax F7(同 S0020 2/2)・phys F3(SE3 の xcuitest・CMP の DSL 2 本目の run で 1/1)
- 原因の観測: 材料不足 — 注記が「直前の tap で画面が変わらなかった」と言う入力(何と何を比べているか)は読んでいない。帰属が誤りであることまでは events の trace で観測
- 直し方: 原因を測る — 注記の入力(`unchanged-tap-before-failure` が比べる木)と、間に探索の払いが挟まった回の扱いを読む
- 追記(2026-12-08・探索 r3 phys F2): 時間で元へ戻る画面の形(Pixel 4a(Android 13)・Pixel 3a(Android 12)・E2E-CMP の非同期表示画面・横向き・2台とも 2/2): `tap("#btn_delay_8")` → `notExist("#txt_delayed")` ✅ → `select("#txt_delay_state", scroll: .up).textIs("state=waiting")` ✅ → `waitForDisplay("#txt_delayed", waitSeconds: 12)` ❌「element not found … (the preceding tap id=btn_delay_8 did not change the screen at all; the interaction may have been swallowed)」・注記 `unchanged-tap-before-failure`。間の検証が tap の効果(state=waiting)を ✅ で観測済みで、失敗時の木は 8 秒の遅延が終わって tap の前と同じ `state=done` へ戻っただけ。入力の観測(コード): Sources/FTCore/StepExecutor+TapDiagnosis.swift:310-313 の `lastTapHint` は失敗の時点の木と tap の前の木(`lastInteraction.before`)の `contentSignature` だけを比べ、間のステップの観測を見ない = この項目の「材料不足(注記の入力は読んでいない)」の答え。直すなら、tap の後に別の署名の木を観測していたら「全く変えなかった」と言わない(据え置きの OI-224 の見直しの材料と同じ形)

### OI-582 Android(CMP)の ModalBottomSheet を開いたまま、裏の対象を `tap(scroll: .down)` で探すと、探索の払いがシートを閉じ、閉じたことを言わず「見つからない」で赤(終わったときには対象が画面に出ている)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — シートの中の行は `tap("#row_sheet_20", scroll: .down)` で押せる(1/1)。裏の対象は先にシートを閉じる
- 優先度: 中 — 赤になる側だが、失敗文が事実と違い(対象は今見えている)、画面を勝手に変える副作用とシナリオの時間 26 秒を残す
- 費用: 重 — 見込み・不確か: 払いのどれが閉じたかが未観測。暗幕は全面でなく `シートを閉じる` (0,1488 1280x1368) だけ

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の alocal F2
- 観測: E2EX-CMP(emulator-5554・縦)のボトムシートを開いたまま `exist("#btn_open_sheet", scroll: .down, maxSwipes: 2)`・`tap(同)`・`tap("#btn_back", scroll: .down)` が DSL 2/2・MCP 3/3 で `FAILED (25980ms): element not found after 2 scroll(s) … then a reverse sweep of 7 slow drag(s) … also found nothing … [search: round 1: not in the tree (moved ? of 2856 — the content was replaced …)]`。失敗時の木は `#txt_sheet_result` = `sheet=dismissed`・`#btn_open_sheet` (48,492 399x144) が見えている = シートは払いで閉じられ、対象は画面にある。文は「見つからない・逆向きを探せ」で事実と合わない。View(E2EX-Android の BottomSheetDialog)の同じ手順は 1/1 でシートが残り、払いはシートの中の一覧を送って失敗文がその容器を案内する(View の `.up` / 横向きの形は、払いで閉じたら探索を止める直しの対象)
- 原因の観測: 材料不足 — round 1 の「content was replaced」(1 本目の後に木が入れ替わった)までは照会の答えにある。どの払いが閉じたかは未観測。木では暗幕「シートを閉じる」が (0,1488 1280x1368) で全画面でないので、DR-249 の注記(全面を覆う押せる要素の上の始点)も出ない
- 直し方: 原因を測る(払いごとの始点と前後の木を trace に残して取る)。Android の覆いの見張り(払いの後に覆いが閉じたら止める = `ScrollSearchVerdict.androidCoverAtSearchStart`)は浮いた窓と全面の暗幕だけを控えるので、暗幕が全面でないこの形には効かない
- 追記(2026-12-08・探索 r1 amax F2): 再発 + 新しい材料 — M1Max の Pixel 10 Pro(Android 17)-02・E2EX-CMP のボトムシート・縦・シートを開いたまま `tap("#btn_open_sheet", scroll: .down, maxSwipes: 3)` が 38 秒かけて failed(1/1)。trace(run fef1d26e の Amax8_X覆い.S0020): 払い3回はシートの中の一覧を送り(r1〜r3 とも top=txt_sheet_title)、続く `[reverse-sweep-drag] drag 640,1980>640,2412` ×10 のうち9回目の後の読みが `read back9 top=none ids -10 +4`(シートが閉じた)、その後さらに10回目を裏の画面へ撃って `back10 ids -0 +0`、終わりは `reason=max-swipes reverseSweepDrags=10`。失敗文は「… found nothing back to where the search started, so the screen is left at the swept-back position …」+「Raise maxSwipes (now 3) …」「… search with scroll: .up」で閉じたことを言わない
  - 材料: 「どの払いが閉じたかは未観測」に対して、**閉じたのは本番の払いでなく戻しの払い(reverse-sweep-drag)の9回目**(trace の back9)。閉じた後も10回目を撃った。DR-277 の止めが戻しの払いの読みに掛かっていない仕組みの側はコードを読んでいないので推測
  - 関係: 同じ画面の `scroll: .up` で裏を押して ✅ になる形は OI-612

### OI-583 実機 iPhone SE3(xcuitest モード)の CMP で、ダイアログを開いたまま `tap(scroll: .down)` が探索の払いでダイアログを閉じ、裏のタブを押して注記なしの ✅
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定・木に材料なし
- 運用: 要注意 — xcuitest モードの実機だけ(inapp-boost では断る)。払った後にダイアログが残っているかを確かめれば赤になる
- 優先度: 高 — 注記も無い誤った成功(xcuitest モードの実機に限る)
- 費用: 重 — 見込み・不確か: xcuitest モードには in-app ブリッジの `modalScope` の申告が無く、関所の材料が木に無い。OI-197 は「xcuitest モードは警告だけの設計」で据え置き

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の phys F3(iPhone SE3 実機 00008110-000260242EEB801E・iOS 26.6.2・縦向き・E2E-CMP のダイアログ画面)
- 観測: DSL 2/2(`Phys7_ios.S0020`: `tap("#btn_show_dialog")` → `exist("#txt_dialog_title")` ✅ → `tap("#tab_about", scroll: .down, maxSwipes: 3)` ✅(events: actions=3・notes なし)→ `exist("#txt_about_marker")` ✅ = 情報の画面へ移った。`exist("#tab_about", scroll: .down, maxSwipes: 3)` も 1/1 ✅)。MCP 9/9(`ft_snapshot` で `確認`/`キャンセル`/`OK` だけの木を確かめてから `ft_batch tap "#tab_about" scroll: .down` → ok 約 2.9 秒・直後の木は情報の画面。`.up` の `tap "#btn_back"` も ok・ホームへ戻った。ダイアログを開いたまま裏のスイッチ `#sw_auto_dialog` を押すと `auto=off` ↔ `auto=on` が毎回切り替わった)。同じ端末の SwiftUI・RN・Flutter の同じ手は「nothing moved at all」で赤・ダイアログは残る(CMP だけが誤った成功)。横向きは `exist(scroll: .down)` が「nothing moved」で赤・ダイアログ残る(MCP 1/1・DSL 1/1)。続く `exist("#txt_dialog_title")` の失敗文は OI-580 と同じ帰属の誤り
- 原因の観測: 観測済み(対照): 同じ SE3・同じシナリオを `--set iosMode=inapp-boost` で回すと(run の Modes: inapp-boost)`tap("#tab_about")` が「scroll search not started: nothing inside the open modal is reported as a scroll area … (nothing was swiped) — a modal view or popup layer at (71,295 232x96) is open」で払わずに赤。関所(replay r-oi487-modal-outside-scroll-start が守る直し)は in-app ブリッジのモーダルの申告を材料にするので、in-app の無い xcuitest モードの実機では立たない。xcuitest の木はダイアログの要素だけ(`確認`/`キャンセル`/`OK`)で、裏の対象は木に無い
- 直し方: 原因を測る — xcuitest の木だけで言える材料(ダイアログだけの木で、探す対象が木に無いこと・前面の窓の申告)を、既存の SUT 全数で誤検知 0 まで確かめる。材料が無ければ、払った後に前面がダイアログから別の画面へ変わったことの注記(Android の `ScrollSearchVerdict.androidCoverGone` と同じ考え方)。docs/verification/overlay-search.md の「アプリのダイアログ × 縦 × iOS」に xcuitest モード・実機の行を足す

### OI-584 ソフトキーボードに全体が隠れた要素への `exist` が、注記なしの ✅(SwiftUI・Flutter・RN の iOS)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 要注意 — キーボードを閉じてから確かめる(`hideKeyboard()`)・押す操作で確かめれば撃つ前に断られる(Flutter の `tap` は「under the soft keyboard … nothing was tapped」)
- 優先度: 高 — 見えていない要素の存在検証が注記なしで緑
- 費用: 重 — 見込み・不確か: 緑になる経路の特定が先。OCR / FM の使えない機械(M4Max)に限る形かの切り分けも要る(OI-193 の覆いの検証は警告のまま据え置き)

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の im4 F7(M4Max iPhone 18 Pro -01・-02・inapp-boost・テキスト入力画面・横向き+縦向き)
- 観測: `tap("#field_single")` → `type(…)` でキーボードが出たまま `keyboardIsShown()` ✅ → `exist("#btn_input_submit")` が SwiftUI・Flutter 各 2/2・RN 1/1 で ✅(status=passed・notes なし・ocrMs 0・durationMs 4)。同じ状態の MCP の木(SwiftUI): 「the soft keyboard covers (0,218 874x184). 6 listed element(s) are beneath it and a tap would hit the keyboard instead: … #btn_input_submit」・`button "送信" id=btn_input_submit (78,297 62x48)` = 全体がキーボードの枠の中。縦向きも同じ(1/1: `exist("#tab_about")` が notes なしの緑)。CMP は窓がキーボードの上に縮み「element not found … the soft keyboard is up」で赤。追加(各 1/1・横向き): SwiftUI の `textIs("#txt_echo_multiline")` には `visual-text-check-unsupported` が付くが、ボタンの `exist("#tab_about")`・`exist("#btn_input_clear")` は notes なし。RN は同じ 2 つの `exist` に `visual-text-check-unsupported`・`select`/`textIs` に `covered-by-front-element` が付く
- 原因の観測: 推測 — ocrMs 0・durationMs 4 = 視覚の段に届いていない。`StepExecutor+VisibilityPipeline.swift:726-728` は「文字を読む段が両方とも無いのに通った」で `visual-text-check-unsupported` を付けるが、その段に届く前に通る経路では付かない。候補: 同ファイル 445-452 の `stageEligibility`(型が button で `drawsOwnTitle` でない要素を `.pass(.keep)` で素通りさせる)。docs/commands.md:40 の可視性の確認の①幾何は「中心が画面外」だけを見て、覆いは②視覚照合に任せる。OCR / FM のある機械でも赤になるかは未確認
- 直し方: 原因を測る — どの早期通過か(`stageEligibility` の素通りか)を、OCR / FM のある機械の同じ手でも確かめる。キーボードの枠は木の申告(`keyboardFrame`・`KeyboardWait.isShown`)にあるので、幾何で言える範囲(全体が枠の中)を注記にする(新しい検知は警告から・既存資産の全数で誤検知 0 を確かめる)

### OI-591 範囲が `ifCanSelect { }.ifElse { }` を覆うと、不成立のとき、スキップの行がコマンドの形でなくコメントの文で出て、else が走った後にコメントがもう 1 回出る(範囲の先頭が不成立 + 最後が `repeatWhileCanSelect` の形では範囲の行が消える)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 合否に響かない — 表示だけ(範囲全体が飛んだように読める。else の中は走っている)
- 優先度: 低 — 表示
- 費用: 軽 — 見込み: `.ifElse` の有無で表示の行の扱いが割れる所を読む

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の imax F6・alocal F6・ilocal2 F6
- 観測: `// <範囲>`(または `describeCommand("…")`)が `ifCanSelect(…) { … }.ifElse { … }` を覆い、条件が不成立で else が走ると、実行ログ・report.md が `<範囲> (skipped: condition not met) ⚠️` → `<範囲>` の 2 行(コマンドの形 `ifCanSelect "#…" → not met` にならない)。`.ifElse` の無い同じ形はコマンドの形 + コメント 1 回で正しい
  - alocal F6(E2E-Android・E2EY-Android・計 3/3): `.ifElse` を付けたときだけ(`//`・`describeCommand` とも)。imax F6(E2EX-CMP・2/2): `ifCanSelect("#zzz_none") { … }.ifElse { tap("タブC") }` でも同じ(決定的)
  - ilocal2 F6(E2E-Flutter・E2E-RN・3/3): 範囲の先頭が不成立の `ifCanSelect { }.ifElse { // 出ていない側 …}` で最後が `repeatWhileCanSelect` のとき、RN(緑)は `<範囲> (skipped …)` → `  出ていない側` の 2 行で終わり(repeat の行も範囲の行も無い)・Flutter は `<範囲> (skipped …)` → `repeat "#btn_dialog_cancel" #2 ❌`。最小形(`// 範囲Q` + `ifCanSelect(…){…}.ifElse{ tap }` + `repeatWhileCanSelect(…, maxLoopCount: 1){ tap }`)は同じコメントが 2 回。対照: 範囲の最後が素の `tap` なら正しい(`ifCanSelect … → not met` → `else の中` → `範囲Z`)。付記(1/1・未再現扱い): Flutter の同じ形で `repeatWhileCanSelect` の 2 周目が閉じかけの `#btn_dialog_cancel` を「選べる」と読んで `cannot resolve the locator` で赤
- 原因の観測: 推測 — 表示の行(else の中の tap)が `ifCanSelect` の文の中にあるため「表示の行が飛ばしたブロックの中」と判定され、不成立の行にコメントを付ける従来の扱い(7069b8bbf の本文の例外)に入ったが、else は実際には走って表示の行がもう一度出た、という筋書き。割れ目が `.ifElse` の有無であることは alocal の突き合わせで観測。`rangedDisplay` の `ownSkip` の判定は読み切っていない。成立した回の順のずれは次の範囲の開始で閉じる直し(12/7)で直した(`closeRangesFinished`)
- 直し方: 原因を測る — `.ifElse` を付けた範囲の表示の行の選び方(`DescribeCommandCollector`)と `rangedDisplay` の `ownSkip` を読み、不成立の行はコマンドの形・コメントは表示の行で 1 回(7069b8bbf の範囲の途中のスキップの形)にする

### OI-592 `repeatWhileCanSelect` の本体の中でステップが失敗してシナリオが打ち切られても、`repeatWhileCanSelect` 自身の締めの行が失敗の後に status passed(「→ N time(s)」)で記録される
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 合否に響かない — 記録(timeline・実行ログ)の事実と違う行だけ
- 優先度: 低 — 文言(記録が事実と違う)
- 費用: 軽 — 見込み: 締めの記録の経路を読む

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の aultra F3(M1Ultra -01・E2EY-RN の入れ子スクロール画面)
- 観測: 本体の `tap("#card_1_99", waitSeconds: 0)` が「cannot resolve the locator」で ❌ のとき、結果 JSON の timeline は `5 tap [repeat "#txt_nested_result" #1] tap "#card_1_99" failed` の後に `6 repeatWhileCanSelect "… → 1 time(s)" passed`。実行ログもこの行を ❌ の後に出す(コメント付きの形ではレポートの ❌ の下に `- 2周回す` が並ぶ)。3/3(コメントなし 1/1・`// 2周回す` + 本体に procedure 1/1 ほか)。対照: 同じ本体の `doUntilTrue("段 1", …)` は締めの行を出さない(1/1)・`verify { textIs が赤 }` の締めは status failed(1/1)・`ifCanSelect` は本体の前に「→ ran」passed(1/1)= 失敗の後に passed の締めを出すのは `repeatWhileCanSelect` だけ
- 原因の観測: 材料不足 — 記録の形は events / timeline で観測。締めの記録の経路はコードを読んでいない。DR-275・DR-276 で周回の締めの扱いが変わった近辺の可能性(不明)
- 直し方: 原因を測る — 締めの記録の経路を読む。打ち切られた周回の締めは出さない(`doUntilTrue` と同じ)か、失敗・打ち切りとして出す(passed にしない)

### OI-596 `describeCommand` の直後が `procedure` のとき、レポートに説明の単独の行が出ない・説明が procedure を素通りして次のステップに付く
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 合否に響かない — 表示だけ(説明が書いた位置と違うステップの表示になる)
- 優先度: 低 — 表示
- 費用: 軽 — 見込み: `procedure` の入口で予約を出し切る呼び出しの有無を読む

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の alocal F7・F9(E2E-Android・emulator-5556・ダイアログ画面)
- 観測 F7(計 3/3): `describeCommand("説明→手順")` + `procedure("手順 Q") { tap; tap }`。実行ログは `説明→手順` / `手順 Q` の 2 行・report.md の action 節は `手順 Q` だけ(events には `describeCommand "説明→手順"` passed があり dry-run の表示も 2 行)。形 3(節の終わり)も実行ログ `説明 3` / `手順 3`・report.md は `手順 3` だけ
- 観測 F9(1/1 + 2/2): `describeCommand("説明 X")` + `procedure("手順 X") { … }` + `repeatWhileCanSelect(…) { … }` → 実行ログ・report.md が `手順 X` / `repeat … #2 (skipped …) ⚠️` / `説明 X`(説明がループの締めの行に付く・events に describeCommand の単独のステップが無い)。procedure の直後に普通の DSL コマンドが続けば必ずそちらに付く(`手順 2` / `説明 2`)。対照: F7 の run の空行 + `//` が続く形では events に単独の describeCommand が出た。imax の確認では「procedure の出口に残った describeCommand は外の次のステップに当たらない」と書く(形の違いは未確認)
- 原因の観測: 推測 — F7: レポートの畳みが procedure の前の単独の describeCommand の行を成功の畳みに含めて落とす。F9: 予約が procedure をまたいで残り次の DSL のコマンド = ループの締めの記録で消費された(events の display 欄は観測)。`procedure`(`Sources/FTDSL/CommandsAppControl.swift:1385〜`)は入口で予約を出し切る呼び出しが見当たらず、出口の `flushPendingDescription(closingRanges: false)` は `runGroup` の中 = どの予約を見ているかは未確認。docs(同ファイル :1371)は「直後が procedure のときは説明だけを 1 行で出す」
- 直し方: 原因を測る — 入口で予約を出し切る形に直し(docs/commands.md:984「後にステップが無いまま procedure … に来たら単独の 1 行で出す」)、レポートにも 1 行出す。7069b8bbf の直しの取りこぼし

### OI-597 縦の探索(`scroll: .down`)が、縦の一覧の中の横の棚(カルーセル)を縦の容器に数える(RN: `notExist(scroll: .down)` が赤・SwiftUI/CMP: 送った容器が棚に決まり逆走査が戻りきらない)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可かは未確認 — 失敗文は `#list_nested` を名指せと言うが、既に送り切った容器で「従っても変わらない」(ilocal2)。`scrollFrame:` を付けた形での結果は ilocal2 F1 では試していない
- 優先度: 中 — `notExist("#card_zz_99", scroll: .down)` が「端まで送って無い」の緑でなく赤(誤った失敗)
- 費用: 重 — 見込み・不確か: 棚を縦の容器から外せない判定(`ContainerGeometry.runsOtherAxis`)の特定が未観測。RN の木では棚の子は窓の 3 枚だけ・枠 370 に対し子が 16〜452 に並ぶ

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の ilocal2 F1・iultra F6・ilocal F7
- 観測: ilocal2 F1(手元 -05・E2EY-RN の入れ子スクロール・縦 + 横): `notExist("#card_zz_99", scroll: .down)` が「absence not verified after 5 scroll(s) (the scroll area reached its end …): … 2 scroll areas on screen move this way and the swipes moved only one of them. The search swiped the one at (16,726 370x120). The element may be in another one — name the area … (declared: "#list_nested") … the search did not cover the content」で赤(4 run で 5/5)。`(16,726 370x120)` は MCP の木の `#shelf_9`(横の棚)で、縦の一覧 `#list_nested` は (16,157 370x701)。探索の各周は縦に 596pt・256pt 動いて端で止まっている = 送ったのは `#list_nested`。期待は端まで送って無い = notExist は緑。iultra F6(M1Ultra・E2EY-RN・2/2): `tap("#nothing_zz" / "#card_9_05", scroll: .down)` が「the scroll area reached its end」の後に同じ「2 scroll areas … The search swiped the one at (16,726 370x120)」と言う([search] は moved 596 → 256 → 0)。A12(容器 1 つ)の同じ探しは「reached its end」だけ
  - ilocal F7(-01〜-03・E2EY-iOS(SwiftUI)の入れ子スクロール・縦の探索 5/5): 結果 JSON の container と逆走査の枠が縦の一覧 `#list_nested`(0,143 402x730)でなく棚の大きさ(`16,444.7 370x120.3` ほか)。`card_6_02` は elementFrame `312,794 140x120.3` で found = 記録の container の外。2 回の失敗文は「a reverse sweep of 8 slow drag(s) … stopped at its limit before it returned to the position the search started from」(棚の高さ 120pt の枠での遅いドラッグが短く 8 本で戻りきらない)
- 原因の観測: ilocal F7 は観測済み(コード): `StepExecutor+ScrollSearch.swift` 1192〜1197 行で `scrolledContainer = changedContentContainer(before:after:) ?? movedContentContainer(…) ?? …` = 中身が入れ替わった容器を採る。縦に送ると棚の中のカードの顔ぶれが入れ替わるので棚が採られ(trace の container が棚の枠と一致)、この枠が 1846・1952 行の `reverseSweep(container:)` に渡る。逆走査が戻りきらず縦の取りこぼしを拾えない(誤った失敗)かは、取りこぼしが起きる形を作っていないので未観測。ilocal2 F1・iultra F6 は数え違いの事実(失敗文の「2 scroll areas」「swiped the one at」= 棚の枠)まで観測。どの判定が棚を外せないかは材料不足。`multiAreaHint` が棚を縦の容器に数える点は同じ入口(文言の矛盾は直済み)
- 直し方: 原因を測る — 縦の探索の「縦に動く容器」の数え(RN の入れ子は棚が向きの無い scroll として木に出る = iultra F6 の MCP の木)と、`scrolledContainer` が棚を採る分岐を、E2EY の 3 UI フレームワークの木で突き合わせる。直すなら固定コーパスの全数で前後の発火を 1 件ずつ見る
- 追記(2026-12-08・探索 r1 ilocal2 F3・r1 imax): 再発 — 横向きの入れ子スクロールで、横の棚を「縦に動く2つ目の容器」と数える
  - ilocal2 F3(-04・E2EY-iOS(SwiftUI)・横向き(874x402)・3/3): `tap("#card_8_05", scroll: .down)` ❌ `element not brought onto the screen after 10 scroll(s) … 2 scroll areas on screen move this way and the swipes moved only one of them. The search swiped the one at (78,247 718x120). (the target was in the tree at (818,72 140x120) with its centre outside the screen …)` + `The element may be in another one — name the area that holds it with withScrollDown(scrollFrame: …) { } (none of them has an id or label to name).`。(78,247 718x120) は `#shelf_9` の枠・縦に動いたのは `#list_nested`(moved 235 of 402)。失敗時の木では `#list_nested`・`#shelf_6`・`#shelf_7` のどれにも id がある。round 4 に `clipped by (78,195 718x120)` があるのに横の棚の案内も出ない。中心が棚の中の card_9_04 は ✅。E2EY-Flutter の iOS の同じシナリオは 3/3 ✅
  - imax(r1・SwiftUI・横向き・1/1): `tap("#card_6_05", scroll: .down)` が「2 scroll areas … The search swiped the one at (78,247 718x120)」・「(none of them has an id or label to name)」(実際に送ったのは縦の一覧 = moved 235 ×4)
  - 材料: 推測 — `Sources/FTCore/StepExecutor+ScrollSearchAbsence.swift:78-108` `recordSameAxisAreas` が `runsOtherAxis` で横の容器を外す前提なのに2つと数え、`sweptArea` に棚の枠が入った(どの判定で外れたかは見ていない)。`none of them has an id` は `directionMatchedScrollFrameCandidates` が空だったことを示すだけ。headline が not found でないので `shelfSearchHint`(同ファイル:130)は出ない = 観測済み(コードの条件)

### OI-600 Flutter(iOS)の縦の一覧の端で、跳ね返り(±37〜49pt の上下の往復)を「まだ動いている」と数え、「端に届いていない・`maxSwipes` を上げよ」と言う(従えない対処文・空振り)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 合否に響かない — `notExist` の緑は正しい(端まで見ている)が「端まで見ていない」と注記する。`tap` は赤が正しい(対象は木に居ない)が対処文が従えず約 27 秒を空振りする
- 優先度: 低 — 文言(事実と違う帰属・従えない対処文)
- 費用: 重 — 見込み・不確か: 往復の出どころが未確認(整定後の木は不動)

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の ilocal2 F2・iultra F1
- 観測: ilocal2 F2(手元 -05・E2EY-Flutter の入れ子スクロール・縦向き・2 run で 6/6): `notExist("#card_zz_99", scroll: .down)` ×3 が `absence was verified only over the part that was swiped: the search used up its swipe limit without reaching the end of the scroll area — … raise maxSwipes or name the scroll area with scrollFrame:`(fell back to XCUITest)・`tap("#card_8_05", scroll: .down)` が `element not found after 14 scroll(s) … (the content was still moving when the last swipe was used, so the end was not reached … raise maxSwipes (now 8))`。足跡: `round 1: moved 563 (up); round 2: moved 287 (up); round 2: moved 48 (up); round 3: moved 48 (down); round 3: moved 42 (up); round 4: moved 42 (down); … round 8: moved 42 (down)` = 端に着いた後は同じ量の往復を交互に繰り返す。対照: 入れ子でない E2E-Flutter のスクロール画面の `notExist("#row_99", scroll: .down)` は注記なしの緑・同じ入れ子の横向き(1/1)は最初の notExist が注記なしの緑(縦向きだけ)
  iultra F1(M1Ultra -01(DSL)・-03(MCP)・E2EY-Flutter・7 回中 7/7): `tap("#card_6_03", scroll: .down)` が `element not found after 14 scroll(s) … raise maxSwipes (now 8)`・`moved 563 / 287` の後 `moved 42 went up / 42 went down / 45 up / 45 down …` を 12 回。追試: `tap("#nothing_zz" / "#card_9_05", scroll: .down)`(DSL 4/4 + MCP 1/1)・A12 の `MasonryGridView` の `tap("#nothing_zz", scroll: .down)` も同形(戻しの払い 8 回が上限で止まり開始位置に戻れない)。対照: E2EY-Flutter のホームの一覧・E2EX-Flutter のグリッド・貼り付く見出し・引っ張って更新の同じ探しは「reached its end … raising maxSwipes will not help」と正しく言う。入れ子の画面の横向き(08:05・1/1)は正しい。別の手段: 末端で `ft_swipe`(上)→ `ft_snapshot` を 3 回繰り返すと `棚 9` は毎回 (16,696)・`カード 9-00` は (16,720) で不動。`ft_swipe` の直後の読み(snapshotAfter)でも不動
- 原因の観測: 推測 — 整定後の木は不動・探索中の読みだけが交互に ±40pt = 末端の跳ね返り(iOS の Flutter の BouncingScrollPhysics)を整定前に読んで「動いた」と数えている筋書き(ilocal2: 読みの時機は未確認。iultra: 直後の読みでも跳ね返りは見えず単純な跳ね返りの読みではない可能性・往復の出どころは未確認)。`exhaustedWhileMoving` の判定(`StepExecutor+ScrollSearch.swift:334`)の入力は未確認
- 直し方: 原因を測る — 往復の各読みの時機と木を trace に残す。直すなら端での上下の往復(正味ゼロ)を「動いた」と数えず端と判定する(notExist の注記が付かない・tap の失敗文は「端まで送ったが無い」)

### OI-602 CMP(Android)の折りたたみヘッダとタブで、ヘッダを縮め切ってから別のタブへ替えると、`tap("#btn_follow", scroll: .up)` が「the scroll area reports it is already at its top」で 1 本も払わず赤(払えばヘッダが戻って押せる)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 回避不可 — 避ける書き方は所見に無い(タブを替えない同じ手順は緑・View は緑。未確認)
- 優先度: 中 — 普通の書き方で誤った赤・事実と違う帰属(「上端」と断定)
- 費用: 軽 — 見込み: DR-265 の `searchStartsAtDeclaredTop` が縮んだヘッダを見ない形の確認

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の alocal F10(emulator-5558・E2EY-CMP・A11 折りたたみヘッダとタブ・縦・DSL 1/1 + MCP 2/2)
- 観測: `tap "#nav_tab_header" scroll: .down; tap "#post_30" scroll: .down; tap "#tab_media"; tap "#btn_follow" scroll: .up` → `FAILED (169ms): element not found after 0 scroll(s) (no swipe was sent: the scroll area reports it is already at its top; … search with scroll: .down)`・`[search: round 0: not in the tree]`。木は `header=collapsed`・メディアのタブの一覧は先頭(`#media_00` (0,768) から)= 縮んだのはヘッダ。対照: タブを替えない同じ手順(`post_30` の後すぐ `tap("#btn_follow", scroll: .up)`)は 1/1 で 4170ms かけて上へ送り `header=expanded` にしてから押す(`tabhdr=follow`)。View(E2EY-Android)はタブを替えた手順でも 1/1 緑
- 原因の観測: 推測 — DR-265 の「Android で先頭側へ探す最初の読みで、一覧が上端と申告し行が上から順に 3 行以上並ぶときは払わずに止める」(`searchStartsAtDeclaredTop`)が、縮んだヘッダ(木に居ない自前の折りたたみ)を見ずに止めた。docs/commands.md:352 の同じ段落は「木に居ない自前の折りたたみは申告に出ない」と scrollToTop 側では断っている
- 直し方: 原因を測る — `searchStartsAtDeclaredTop` の入力(申告の上端・行の並び)を失敗の回の木で取り、縮んだヘッダの分をまだ上へ送れる形を見分けられるかを確かめる(OI-555 は Flutter の別の形)。少なくとも失敗文で「上端」と断定しない

### OI-603 横向きの Flutter(iOS)の折りたたみヘッダとタブ(A11)で、`tap("#post_27", scroll: .down)` が、一覧が送れるのに「the scroll area reached its end — raising maxSwipes will not help」と赤
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 回避不可 — 避ける書き方は所見に無い(縦向きは緑・MCP の `ft_scroll_to` は届く)
- 優先度: 中 — 普通の書き方で誤った赤・事実と違う「端に着いた」
- 費用: 重 — 見込み・不確か: 探索の払いの始点・払った容器が記録に無い

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の iultra F8(M1Ultra -01・-02・E2EY-Flutter・折りたたみヘッダとタブ・横向き・DSL 2/2)
- 観測: `clearAppData` → `#nav_tab_header` → `rotateTo(.landscape)` → `tap("#post_27", scroll: .down)` → `element not found after 6 scroll(s) (the scroll area reached its end — the content stopped moving, so raising maxSwipes will not help) …`。[search] は `moved 144 of 402 … (content was replaced) … moved 142 of 270 … moved 0 of 270` ×3。戻しの払いでヘッダが開いた状態へ戻る(失敗時の木 `header=expanded`・一覧は `#post_00` が下端 22pt だけ)。別の手段(MCP・-03・同じ画面・横向き): 画面中央の上向き `ft_swipe` 2 回でヘッダが縮み `投稿 09〜12`、さらに 2 回で `投稿 22〜25` が見える = 一覧は末端でなく普通の払いで `#post_27` の手前まで送れる。`ft_scroll_to("#post_27")` は 15.5 秒で届いた。縦向きの同じシナリオは緑
- 原因の観測: 材料不足 — 探索の払いの始点・どの容器を払ったかは記録に無い。`moved 0 of 270` の容器 (0,132 874x270) は縮んだ後の一覧の窓で、同じ窓の中央を払う MCP の `ft_swipe` は動いた。OI-600 の跳ね返りの読みとは逆の形(端でないのに端と読む)
- 直し方: 原因を測る — 探索の払いごとの始点・容器・前後の木を trace に残して取る

### OI-609 失敗文の注記が繰り返し出る(ドロワーを開いたままの探索で同じ括弧書きが 2 回・`exist` の `[search]` で「under the soft keyboard」が 10 回)・覆いで断ったのに逆向きの案内を出す
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 文言だけ(赤は正しい)
- 優先度: 低 — 文言
- 費用: 軽 — 見込み: 払いごとに注記を足している箇所を探す

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の aultra F4・iultra F5
- 観測: aultra F4(M1Ultra -01・E2EX-Android・「ドロワー」画面で `#btn_open_drawer` の後・縦): MCP の `tap '#txt_drawer_state' scroll: .up` / `tap '#txt_drawer_result' scroll: .up`(2/2)の失敗文の末尾に「(the swipe started on #nav_view_drawer, which reports it can dismiss — …)」が 2 回続けて出る。DSL(-03・08:06 の run)では実行ログの行の説明に 1 回・失敗文の末尾に 1 回 = 同じ行に 2 回(1/1)。失敗の本体(「element stayed covered … under #drawer_item_inbox … nothing was touched」)は正しくドロワーは開いたまま。同じ文の中で「the opposite direction was not searched — … search with scroll: .down」と案内するが、対象は覆いの下に居て向きの問題ではない(従っても届かない)。iultra F5(M1Ultra -01・-02・E2EX-RN・入力の種類・`exist("#field_bottom", scroll: .down)` の 2/2・`type`・`tap` の同じ手順では出ない): 失敗文の末尾が `round 3: (16,632 370x56) (moved 0 of 422) under the soft keyboard under the soft keyboard …`(report.md の 1 行で計 10 回)
- 原因の観測: 材料不足 — 出力の観測のみ。払いが 2 回 / 周ごとに注記を足している筋書きは推測(aultra: 2026-12-05 のブリッジ 163 の `stateActions` の注記の近辺。直しとの関係は不明)
- 直し方: 原因を測る — 注記を足している箇所(`stateActions` の注記・`exist` の経路の `under the soft keyboard`)を読み、注記は 1 回だけにする。覆いで断ったときは逆向きの案内を出さない
- 追記(2026-12-08・探索 r1 aultra F1・r1 alocal F5・r1 amax・r2 imax F2・r2 ilocal F2): 同型 — 前面のダイアログ・キーボードの裏の対象に、従えない向き・容器の案内を出す形
  - r1 aultra F1(M1Ultra -01・-02・E2EX-Android の日付ピッカー・時刻ピッカー・全画面ダイアログ・縦の BottomSheetDialog、E2EX-CMP の日付ピッカー、E2EX-Flutter のシート・各 1/1 = 計 3 形 3/3 + 追加): 開いたままの `tap(…, scroll: .down)` / `exist(…)` が、払いをダイアログ・シートの中へ撃った末に `element not found after 2 scroll(s) (nothing moved at all …)` / `Raising maxSwipes will not help; the opposite direction was not searched — … search with scroll: .up.`(シートの形は `Raise maxSwipes (now 2)` / `… withScrollDown(scrollFrame: "#recycler_sheet_rows")`)。⚠️ の行に `Another window is in front of the app: … (the app's own dialog window)` は出るが失敗文に前面の窓の事実が無い(Flutter は窓の行も無い)。trace は `[swipe] swipe-up bridge-default main` × 2・`contentEverMoved=false`・gate の行なし。AlertDialog・PopupMenu・長押しメニューは `floating-window-start gate=refused` で「no scroll was sent」。原因は推測(始点がダイアログの中身の上にあるので関所 `ScrollStartCover.startsOutsideFloatingWindow` / `ownDialogSearchGate` が通した筋書き)。同じ根で時刻ピッカーの値を変える形は OI-613
  - r1 alocal F5(手元 -01・E2E-RN のダイアログ画面・縦横 2/2): `tap("#btn_show_dialog")` → `tap("#btn_maybe_dialog", scroll: .down)` ❌ `… (nothing moved at all …)` / `Raising maxSwipes will not help; the opposite direction was not searched — … search with scroll: .up.`。ダイアログは ⚠️ 行 `Another window is in front of the app: … [frame 0,0 1280x2856] (the app's own dialog window)` だけ。対照の E2EX-Android の PopupWindow は `If the target is behind it, close the dialog first`。原因は材料不足(窓の申告が全画面のとき関所が断らずに払いに進んだところまで観測)
  - r1 amax(対象外の記録): RN / Flutter のダイアログを開いたまま `tap(scroll:)` が「nothing moved … search with scroll: .up/.down」と逆向きを案内
  - r2 imax F2(M1Max -02・E2EX-CMP の入力の種類・横向き・4/4): `type("#field_number", "12")` の後の `type("#field_password", "pw", scroll: .down)` ❌ 1行目 `element not found after 3 scroll(s) (the scroll area reached its end …): id=field_password [search: … round 1: (78,320 718x62) … under the soft keyboard; round 2: … under the soft keyboard …]` / `Raising maxSwipes will not help.` / `If the element is on that side, search with scroll: .up` / `… add waitSeconds: …` = 探索は対象を見つけて「キーボードの下」と記録しているのに見出しは not found・対処は向きと読み込み。検索バーの `tap("#suggestion_apricot", scroll: .down)`(1/1)も見出しは not found・対処に .up が混ざる。原因は材料不足(組み立ての箇所は未読)
  - r2 ilocal F2(手元 -03・E2EX-iOS のボトムシート・横向き・1/1): シートを開いたまま `tap("#btn_open_sheet", scroll: .up)` ❌ `… a modal view or popup layer at (0,0 874x402) is open …` / `If the target is behind it, close the modal …` / `A scroll area matching this direction is declared on screen (scrollFrame: "#list_sheet") — consider wrapping the step in withScrollUp(scrollFrame: "#list_sheet") …` = モーダルの裏と言った同じ失敗文でモーダルの中の容器を勧める(メニューの形は出さない)。原因は推測(モーダルの案内と申告された容器の案内が独立に足される筋書き)
  - 直し方への追記: 前面の窓・覆い・キーボードの裏と判っているときは、逆向き(`scroll: .up`)・`maxSwipes`・`waitSeconds:`・覆いの中の `scrollFrame:` の案内を出さない。見出しは「見つからない」でなく「裏にある・キーボードの下にある」にする
- 追記(2026-12-08・探索 r3 ilocal F5): 読み込み中(骨組みの行・押せない 8 行)の一覧の形(手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2EY-CMP の「読み込みの状態」・4/4): `tap("#btn_reload")` → `tap("#row_l_25", scroll: .down)` ❌「… [search: …; swipe inside the only scroll area (0,268 402x572): nothing moved] / Raising maxSwipes will not help; the opposite direction was not searched … / A scroll area matching this direction is declared on screen (scrollFrame: "#list_loading") — consider wrapping the step in withScrollDown(scrollFrame: "#list_loading") { } to search inside it instead of the whole screen. / If the screen was still loading …, add waitSeconds: …」。失敗時の要素一覧の `[8] other id=list_loading scroll (0,268 402x572)` は払った唯一の容器と同じ枠 = 既にその中を払っている(従っても変わらない)。効く対処(waitSeconds:)は最後の行。案内を出す側の条件はコード未読。直すなら、払った枠と名指す容器が同じなら scrollFrame の案内を出さず、木の行が全部押せない(骨組み)回は waitSeconds の案内を先に出す。同じ画面で tap だけが待たない形は 12/08 に直した(DR-291)

### OI-610 Pixel 3a(実機)の横向きの全画面のキーボードで、DSL の `exist` と MCP の失敗文が「窓が縮んだ・容器の中を送れ」と言う(全画面のキーボードと言わない。Pixel 4a では言う)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定
- 運用: 合否に響かない — 赤は正しい。失敗文の対処「scroll inside the container」が従えない(窓ごと隠れている)
- 優先度: 低 — 文言(従えない対処文・実機の端末だけ)
- 費用: 軽 — 見込み: 全画面の判定が木の空を条件にしているかを読む

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の phys F5(Pixel 3a 93MAY0CY1M・Android 12・Gboard・E2E-Android(View)のテキスト入力画面・横向きで `#field_single` に焦点・`mInFullscreenMode=true`)
- 観測: DSL 1/1: `exist("#tab_home", waitSeconds: 2)` → 「element not found: id=tab_home (timeout 2s) (the soft keyboard is up at (0,77 2220x1003) and the window has shrunk to fit above it, so elements that sat below the keyboard are gone from the tree, not just covered. Close it first (hideKeyboard()) or scroll inside the container, then retry.)」。MCP 4/4(`ft_tap`「The soft keyboard is up — on Android, what sits below it leaves the tree」・`ft_snapshot`「the window has shrunk to fit above it …」)。対照: Pixel 4a(Android 13)の同じ画面・同じ手では DSL の `exist` / `select` / `notExist` と MCP がどれも「a full-screen soft keyboard (such as the landscape extract view) … hides the app's whole window … close it first (hideKeyboard())」と言う。3a の RN(`mInFullscreenMode=true`)は木が 0 要素で `ft_snapshot` が「a full-screen keyboard … hides the app's window」と正しく言う(1/1)= ステータスバーの背景の節が残る View の形だけで外れる
- 原因の観測: 観測済み(木): 3a の全画面のキーボードの下の木は空ではなく `other id=statusBarBackground (0,0 2220x77)` の 1 要素が残る(`ft_snapshot`)。キーボードの枠は (0,77 2220x1003) = ステータスバーの下を全部覆う。4a は木が 0 要素(「the element list is empty」)。全画面の判定が「木が空」を条件にしているかはコードを読んでいない = 推測(7069b8bbf のコメント「全画面のキーボードで木が空なら、窓ごと隠れていると言う」)。7069b8bbf の全画面のキーボードの直しの取りこぼし
- 直し方: 原因を測る — 全画面の判定の条件(木が空か)を読み、ステータスバーの背景のような窓の外枠の要素だけが残る木も同じ扱いにする。直しは固定コーパスの全数で前後の発火を見る

### OI-612 Android(Emulator)で、縦の CMP の ModalBottomSheet・RN のメニュー・横の Flutter のシートを開いたまま裏を `scroll: .up` で探すと、探索の始めに覆いを控えず、払いが覆いを閉じた後に裏を押す・在ると言って ✅(DR-277 の止めが効かない)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 要注意 — 裏のボタンが押されて別の画面・別の覆いが開く(後続の検証で赤になった回がある)。先に覆いを閉じれば避けられる
- 優先度: 高 — 普通の書き方で黙って裏を押す(誤った緑)。同じ画面の `scroll: .down` は止まる・横は止まる、と形で割れる
- 費用: 重 — 見込み・不確か: なぜ控えなかったか(払いの始点・始点の下の要素)が記録に無い

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 amax F1・F3・F5・F8
- 観測: いずれも M1Max の Pixel 10 Pro(Android 17)-01〜-03
  - F1(E2EX-CMP のボトムシート・縦・4/4): シートを開いて `exist("#txt_sheet_title")` ✅ → `tap("#btn_open_sheet", scroll: .up, maxSwipes: 3)` が passed・注記なし。trace(run fef1d26e の Amax8_X覆い.S0010)`read r0 top=txt_sheet_title@1620` → `[swipe] swipe-down bridge-default main 980ms` → `read r1 top=btn_back@180 ids -10 +4` → `reason=found swipes=1`。次の `select("#txt_sheet_result")` が「Another window is in front of the app … (the app's own dialog window)」= 押した裏のボタンがシートを開き直した。同じ形の「ダイアログ」画面のアクションシート(1/1)も `tap("#btn_alert", scroll: .up)` が passed・裏のアラートが開いた
  - F3(E2EX-Flutter の showModalBottomSheet・横・4/4): `tap("#btn_open_sheet", scroll: .up, maxSwipes: 3)` が passed。trace `read r1 top=btn_back@156 ids -8 +4` → found。実行ログは「⚠️ the swipe started on clickable "Scrim", which reports it can dismiss …」の警告だけ。撮った木の Scrim は `(0,0 2856x384)`(全面でない)
  - F5(E2EX-CMP のシート・縦・検証の側・各 1/1・run 2fabd9c3): ①`exist("#btn_open_sheet", scroll: .up, maxSwipes: 3)` が passed・note なし(r1 で ids -10 +4 の後 found)、直後の `exist("#txt_sheet_title")` は not found ②`notExist("#row_sheet_29", scroll: .up, maxSwipes: 2)` が passed。r1 でシートが閉じた後に 2 本目を裏へ撃ち、注記は「absence was verified only over the part that was swiped … raise maxSwipes …」でシートが閉じたことを言わない
  - F8(E2EX-RN のメニュー「Close menu」・縦横・5/5): `tap("#field_fruit", scroll: .up, maxSwipes: 3)` が passed・注記なし。trace `read r1 … ids -8 +0 text=1` → found。次の `textIs("#txt_menu_result", "menu=none")` が `actual "menu=dismissed"`
  - 対照: 同じ run の CMP の横(S0030)・RN の `scroll: .down`(run fce1e088 S0040)は「a full-screen touchable … was in front when the search began, and after 1 scroll(s) it was gone, so the search stopped」で止まる。止まった回の trace には stage `modal-watch`(`androidCover: scrim 0,0 2856x1280 at=search-read`)がある
  - 同型(r1 phys F1 の一部): Pixel 3a の CMP 縦は暗幕が `(0,1343 1080x877)` の下半分だけで控えず裏を押す(12/08 に直した。全面と数える条件を緩めた `ScrollStartCover.coversScreen`)
- 原因の観測: 観測済み(控えが無かったこと)+ 推測(なぜ) — 4 形とも trace に stage `modal-watch` が無い = 探索の始めに覆いを控えていない。`ScrollSearchVerdict.androidCoverAtSearchStart`(Sources/FTCore/ScrollSearchVerdict.swift:28)は浮いた窓か「払いの始点の下の全面の押せる幕」しか控えない(r1 phys F1 でコードを観測)。F3 は Scrim が全面でない(木で観測)。F1・F8 は「半分開きのシートの縁が画面中央にあり、始点が暗幕でなくシートの中身の上だった」筋書き(推測)= 払いの始点の座標と始点の下の要素は記録に無い。OI-582(同じ CMP のシートの `.down` で赤・暗幕が全面でない (0,1488 1280x1368))と根は同じと見られる
- 直し方: 原因を測る — 払いごとの始点と始点の下の要素を trace に残し、4 形で控えが立たない条件を分ける。直すなら「探索の始めの木の前面の覆い(全面でない暗幕・シートの中身)」を控えに入れる形を、固定コーパスの全数で前後の発火を見てから決める。検証(exist / notExist)の側も止める対象にする

### OI-613 CMP・Flutter の Android の時刻ピッカー(縦)を開いたまま裏を `scroll:` で探すと、探索の払いが時計の文字盤を回して選択中の時刻を 00:00 に変え、`notExist` は注記つきの ✅(値を変えたことを言わない)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 要注意 — 後で OK を押すと別の時刻が確定する。ピッカーを開いたまま `scroll:` を撃たない書き方で避けられる
- 優先度: 高 — 探索がアプリの状態を黙って変え、そのステップは緑
- 費用: 重 — 見込み・不確か: 払う前の関所が断らなかった理由が未観測(払いの座標も取っていない)

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 aultra F5
- 観測: M1Ultra の Pixel 10 Pro(Android 17)・E2EX-CMP の「時刻ピッカー」(CMP 3/3 = -01〜-03 各1回): `launchApp()` → `tap("#nav_time", scroll: .down)` → `tap("#btn_open_time")` → `notExist("#btn_open_time", scroll: .down, maxSwipes: 2)` ✅(注記 `absence-behind-modal` と「払った範囲だけで確かめた」)→ `tap("#btn_time_ok")` → `textIs("time=09:30")` が `actual "time=00:00"`。対照(notExist を挟まない R000)は 09:30 で ✅(3/3)。trace は `[swipe] swipe-up bridge-default main` × 2・`contentEverMoved=false`。同じ画面の `tap("#btn_open_time", scroll: .down)`(Q020・1/1)の失敗時のスクリーンショットはダイアログが `00 : 00`・分の文字盤へ切り替わった状態。Flutter(showTimePicker・2/2)も同じ。RN(ネイティブの TimePickerDialog)・Flutter と CMP の横向き・View の MaterialTimePicker・CMP / Flutter の日付ピッカーは値が変わらない
- 原因の観測: 症状(値が 00:00 に変わった)と払いの事実(trace の swipe 2 本・⚠️ の窓 `[frame 184,547 912x1846]`)、払いの後のスクリーンショットは観測済み。払いの座標は取っていない。断らなかった理由(払う前の関所 `ownDialogSearchGate` / `ScrollStartCover` が中身の上の始点を「ダイアログの中を払う」として通した)は推測(OI-609 への追記の aultra F1 と同じ筋書き)
- 直し方: 原因を測る — 払いの始点と、関所(`ownDialogSearchGate`)が通した判断の入力を trace に残す。直すなら、前面のアプリ自身のダイアログの中に送れる一覧が無いときは払わずに断る(AlertDialog・PopupMenu の「no scroll was sent」と同じ)

### OI-615 節の外(scene の本体の直下)で失敗したステップが、実行ログでは直前の節(前の scene の expectation・condition・action)の見出しの下に同じ字下げで並び、その節の失敗に見える。レポートには中身の無い「## scene 0」が出て、記録が合格の scene を ❌ と出す形もある
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 表示の帰属だけ(失敗・注記つきは隠れていない)
- 優先度: 低 — 文言・表示(ただし md が記録と食い違って scene を ❌ と出す形がある)
- 費用: 軽 — 見込み: 実行ログの書き手(`RunLogFormatter` / `StepLogLayout`)が節の見出しを閉じる条件を読む

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 alocal F4・amax F6・ilocal F2・im4 F4・imax F4
- 観測:
  - ilocal F2(E2E-iOS・E2E-Flutter・3/3): `condition { launchApp(); tap("#nav_selector") }` の後の節の外の `tap("#btn_none_ilocal", waitSeconds: 1)` ❌ が実行ログで `condition` の下に同じ字下げで並ぶ。結果 JSON の failedSteps に section は無く、レポート md は空行で切り離す
  - im4 F4(E2E-CMP・M4Max・3/3): 同じ形。強い形(2/2): scene 1 が `condition { … }` だけで scene 2 の最初の文が節の外の失敗 → 実行ログでは scene 1 の condition の中の失敗に見える(実行ログには scene の区切りの行が無い)
  - imax F4(E2EY-iOS・E2EY-CMP・3/3): scene 2 の節の外の `tap("#zz_missing")` ❌ が実行ログで scene 1 の `expectation` の下に並ぶ。同じ scene の `action { … }` の後の節の外の失敗は report.md でも `### action` の下に空行1つで置かれる。report.md の先頭に `## scene 0`(scenario 直下の launchApp 等 = 全部隠れた成功)が中身なしで出る
  - amax F6(E2E の CMP・Flutter・RN・3/3): `scenario { rotateTo(.portrait); scene(1, "分岐") { … }; select("#txt_dialog_result").textIs("dialog=WRONG") }` で、レポート md が `## scene 0`(中身なし)/ `## scene 1: 分岐 — ❌` の expectation の後に空行を挟んで WRONG の行。結果 JSON は failedSteps が `scene: 1, section: None`・`scenes` は `[{scene: 1, passed: true}]` = 記録は scene 1 を合格としているのに md は ❌。run の要約の Phase 欄は空で正しい
  - alocal F4(E2E-Android・2/2): scene 2 の本体に節を置かずに `tap(…)` ×3 と `ifCanSelect("#cb_agree") { select(…).textIs("agree=never") }`、その後 `expectation { … }` → 実行ログで scene 1 の `expectation` の直後に同じ字下げで並び、ifCanSelect の中の ❌ は無関係の直前の `tap "#btn_toggle_target"` の子の段に出る(ifCanSelect の見出しの行は出ない)。レポートも ❌ が tap の子の項目に入る
- 原因の観測: 材料不足 — 結果 JSON の section 欠落・scene の番号の引き継ぎ・実行ログと md の並びは観測済み。実行ログの書き手が節の見出しを閉じる条件・md が scene の ❌ を決める入力は読んでいない。alocal F4 の「隠した見出しの代わりに直前の行の子に見える」は推測(`StepLogLayout.hiddenOutsideSections` と DR-274 の depth の組)。bc371a06b(DR-282 の「節の外の成功・スキップは出さない」)の後の形
- 直し方: 原因を測る — 実行ログ・md の書き手が節の見出しを閉じる条件と、md の scene の ❌ の入力(failedSteps の scene か scenes の passed か)を読む。直すなら節の外の行は節の見出しと同じ段に戻すか印を付け、中身が全部隠れた scene は見出しを出さない

### OI-617 前段の失敗で打ち切られた後の if は見出しを出さず走らなかった else の枝のステップだけが前の行の子に並ぶ・`ios { }` の中の if の見出しやコマンドが直前の兄弟の if の真の枝の中へ字下げされる
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 表示だけ
- 優先度: 低 — 表示(別の枝が走ったように読める)
- 費用: 軽 — 見込み: DR-281 の「自分の行を持たない if の中は直前の行の子に見える」の仕組みを読む

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 im4 F7・F9
- 観測:
  - F7(E2E-CMP・横向き・M4Max -01・-02 で 2/2): `tap("#row_20", scroll: .down)` が赤(既知の赤の形)→ `let s = select("#txt_row_selected").text` → `// 20 が選ばれたか` `if s == "selected=row_20" { tap("#row_21", …) } else { tap("#row_19", …) }` → レポートは `- select "#txt_row_selected" (スキップ: …) ⚠️` の下に字下げで `  - tap "#row_19" (スキップ: not run because of an earlier failure) ⚠️`(見出し「20 が選ばれたか → …」は無い)
  - F9(E2E-CMP・2/2): `switch t { case "tap=0": tap(counter) default: tap(reset) }` → `if t.hasPrefix("tap=") && … { tap(counter) }` → `ios { // iOS の中の分岐  if t == "tap=0" { … } else { … } }` → レポートは `  - iOS の中の分岐 → true` が前の if の枝の子(1段下)に出る。switch の case の tap も直前の select の子に見える。別の形(1/1): `withScrollDown { // 中の分岐  if … { tap(row_03) } … }` の後の `ios { tap("#row_01") }` が前の if の真の枝の子に見える
- 原因の観測: F7 はレポートの行と字下げを観測。打ち切り後の select が nil を返して Swift の else が走った筋書きは推測。F9 は推測(DR-281 の「自分の行を持たない if の中は直前の行の子に見える形」と同じ仕組みで、ステップを記録しない ios ブロック・switch の段が直前に出した見出しの子に詰められる。bc371a06b の見出しの導入で別の枝へ入り込んで見える)
- 直し方: 原因を測る — ios / android ブロック・switch・打ち切り後の if の段を決める箇所を読む。直すなら打ち切り後の分岐は「評価していない」と分かる形にし、ios ブロックの中は前の if と同じ段に出す

### OI-618 `doUntilTrue` / `repeatWhileCanSelect` の本体の中の if の見出し・コメント・tap が出ない(for / while の中では周ごとに出る)・周のコメントがループの締めの行より前に直前の別のステップの子として並び、締めの行が消える形もある
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 表示・記録だけ(どの周でどの枝が走ったか・何を押したかが読めない)
- 優先度: 低 — 表示。ただし利用者向けの docs(testcode_structure_ja.md:105〜106・153)と食い違う
- 費用: 重 — 見込み・不確か: 見出し(`branch`)が周の中で出ない仕組みとコメントの段を決める仕組みがどちらも未読

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 im4 F8・ilocal F1・F4
- 観測:
  - im4 F8(E2E-CMP・2 形とも 2/2): `doUntilTrue("3回押す") { n += 1; // 奇数周だけ押す  if n % 2 == 1 { tap } else { tap }; return n >= 3 }`・`repeatWhileCanSelect("#btn_dialog_cancel", maxLoopCount: 3, title: "閉じる") { … if r { tap } else { tap } … }` の events に command `branch` の行が無い(for の中の同じ if は周ごとに記録)。失敗の形(1/1): `doUntilTrue("2周目で落ちる") { … if n == 2 { tap("#btn_absent_im4_loop") } else { … } }` は `2周目で落ちる #2 ❌` / `cannot resolve the locator: …` だけで、どの枝で落ちたかはセレクタからしか読めない
  - ilocal F1(E2E-iOS・-01): `repeatWhileCanSelect("#btn_allow", maxLoopCount: 3, title: "許可を押し続ける") { n += 1; // 奇数周なら \n if n % 2 == 1 { tap("#btn_allow") }; ifCanSelect(…) { … } }` → 実行ログ・レポートに「奇数周なら → true / → false」の見出しも tap も出ない(events には #1・#3 の tap が continuesLine: true で記録)。題なしの `repeatWhileCanSelect { // コメント \n tap }` は本体のコメントが1度も出ない(2/2)。題つきで本体に if があると見出しも枝の中のコメントも出ず `repeatWhileCanSelect "#btn_allow" → 2 time(s)` だけ(2/2)。題つきで本体が `// コメント \n tap` だけなら周ごとに出る(S0090)= 出るかが「題の有無」と「本体に if があるか」で割れる。同じシナリオの `doUntilTrue` は周ごとにコメントが出る(不成立の ifCanSelect の行が漏れる点は 12/08 に直した)
  - ilocal F4(E2E-iOS・3/3): `repeatWhileCanSelect(…)` に続く `doUntilTrue("戻し続ける", maxLoopCount: 2) { k += 1; // 周の中で結果を戻す \n tap(…); return k >= 2 }` → 実行ログで「周の中で結果を戻す」×2 が repeatWhileCanSelect の注記 `⚠️ stopped at the limit` と同じ段で、締めの `doUntilTrue "戻し続ける" → 2 attempt(s)` より前に並ぶ(events の comment の行は depth: 1 で締めの行より前)。ループの直前にコメント付きのステップがあると、周の行が「前のステップ」の子に並び、doUntilTrue の締めの行が出ない(events: doUntilTrue が `comment:"前のステップ"`・continuesLine: true = 前のコメントの範囲に畳まれた。docs の「ループの文は範囲に入りません」と食い違い)。空行で切っても周の行は前のステップの子に並び、続く `ios { … }` の行が doUntilTrue の子に見える
- 原因の観測: 材料不足 — events の記録(branch の行が無い・continuesLine・depth・comment の付き方)は観測済み。マクロが doUntilTrue / repeatWhileCanSelect のクロージャの中の if を表に載せているか・本体のコメントを捨てる箇所・周の行の段を決める箇所は読んでいない(DR-276 で両者は procedure と同じ runGroup を使う)
- 直し方: 原因を測る — マクロの表(クロージャの中の if・コメント)と表示の段の決め方を読む。直すなら周の中の if も DR-284 どおり見出しを記録し、周の行は自分のループの行にぶら下げる。出さないなら docs の「現時点の制約」に書く

### OI-620 自由関数の tap に要素の tap を鎖でつないだ1行(`tap("#id").tap()`)と、同じ行に同じコマンドが続く形(`tap(c); tap(c)`)で、直前のコメントの行が鎖の数だけ出る(1行でつないだ呼び出しのコメントを1行に畳む直し(02bf77033)の取りこぼし)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 表示だけ(押下は正しく効いている)
- 優先度: 低 — 表示
- 費用: 軽 — 見込み: マクロが鎖の末尾として数える形の表を読む

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 im4 F2・ilocal2 F4
- 観測:
  - im4 F2(E2E-CMP・M4Max -01・-02 で 2/2): `// 鎖で2回押す` + `tap("#btn_tap_counter").tap()` と行末コメントの `tap(…).tap() // 行末の鎖` → レポートの action に各2行。events は 4 件とも `continuesLine` 無し。対照: `select(…).textIs(…)`・`tap(…).textIs(…)`・`select(…).tap()`・`exist(…).tap()` は1行。`// C の3つの鎖` の範囲(20行 `tap(c).tap().tap()` と 21行 `tap(c).tap()`)は範囲の途中の 20行は畳まれるのに表示の行の 21行は2回。`// D のセミコロン` `tap(c); tap(c)` も2回
  - ilocal2 F4(E2EY-iOS・3/3): `// 1 を2回押す` + `tap("#key_1").tap()` が2行・`tap("#key_2").tap().tap()` が3行。先頭が失敗する `tap("#key_x", waitSeconds: 0).tap()` は ❌ の後に `(skipped: not run because of an earlier failure) ⚠️` がもう1行。procedure の中の同じ鎖は名前の1行に畳まれる
- 原因の観測: 推測 — 「1行のループで同じコマンドを繰り返す場合は畳みません」(testcode_structure_ja.md:137)の規則に当たっている筋書き(im4)・マクロが行ごとの鎖の末尾として `FTElement.tap()`(Sources/FTDSL/CommandsVerify.swift:945)を数えていない筋書き(ilocal2)。マクロの表・規則のコードは読んでいない
- 直し方: 原因を測る — 鎖の畳み(continuesLine)を決めるマクロの表と「同じコマンドの繰り返しは畳まない」規則の判定を読み、要素のメソッドの `.tap()` が鎖の2つ目のとき畳む

### OI-622 RN の iOS で横の棚の外へ丸ごと出たタグへの `tap` / `exist(scroll: .down)` が、round 0 から「棚に切られている」と記録しながら縦の一覧を端まで送り、対処は縦の一覧の `withScrollDown(scrollFrame:)` だけ(横の棚を送れと言わない)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — `tap("#tag_04", scroll: .right)`・`withScrollRight(scrollFrame: "#carousel_tags") { tap("#tag_04") }` は ✅
- 優先度: 低 — 赤は設計どおり(DR-278 の「丸ごと外は見つかったにしない」)だが、対処文が従えず一覧を端まで送ったまま残す
- 費用: 軽 — 見込み: 「丸ごと外」の形で横の棚の案内が出ない分岐を読む

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 iultra F4
- 観測: M1Ultra -01・-02・E2E-RN のスクロール画面・縦・3/3(tap 2・exist 1): `tap("#tag_04", scroll: .down)` → `element not brought onto the screen after 8 scroll(s): id=tag_04 (the target was in the tree at (400,691 120x60) with its centre outside the screen …) [search: round 0: (400,691 120x60) clipped by (16,691 370x60); round 1: … (moved 367 of 874, content went up) clipped by …; … round 8: (moved 0 of 874)]` / 対処は `… consider wrapping the step in withScrollDown(scrollFrame: "#list_rows") { } …` だけ。`#tag_04` は `#carousel_tags`(横の棚)の子。scroll の無い `exist("#tag_04")` は `text visibility check failed (offscreen) … Scroll it into view before this step`(棚の名指し無し)。Flutter(tag_04 が棚の中に 10pt 見える)は ✅。Flutter の木に無い形(`tap("#row_99", scroll: .down)`)では「It may also be in a shelf that scrolls sideways …」が出る
- 原因の観測: 材料不足 — 案内の分岐(見えている幅 0 の「丸ごと外」で横の棚の案内が出ない理由)は読み切っていない。症状は探索の足跡(毎周 clipped by)と失敗文で観測
- 直し方: 原因を測る — 「丸ごと外」の形の案内の分岐を読む。直すなら round 0 から横の容器に切られて木にある対象は縦に送らないか、少なくとも `withScrollRight(scrollFrame: "<その棚>")` を案内する(12/08 に直した棚の名指し `scrollSearchTargetShelf` と同じ組み立てに寄せる)

### OI-624 縦の一覧の外へ送り出された・一覧に切られて見えない棚を `withScrollRight(scrollFrame:)` で探すと、棚を画面へ戻さずに見えない棚を横へ払い続け、失敗文は「覆いを閉じよ」/「scrollFrame のセレクタを直せ」と言う
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — 先に外側の一覧を送って棚を出す(人は一覧を戻して棚を払える)。所見では回避の書き方は試していない
- 優先度: 中 — 普通の書き方で誤った赤・従えない対処文(同じ画面で棚が「画面の外」のときはツールが一覧を先に動かして通す)
- 費用: 重 — 見込み・不確か: `the scrollFrame was mostly off-screen` の判定のコードが未読

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 imax F5
- 観測: M1Max -02・E2EY-iOS(SwiftUI)・入れ子スクロール。①木に居る形(2/2): 横向きで `withScrollRight(scrollFrame: "#shelf_1") { tap("#card_1_07") }` ✅(注記 `the scrollFrame was mostly off-screen, so the enclosing scroll area was moved first …`)→ `rotateTo(.portrait)` → `withScrollRight(scrollFrame: "#shelf_0") { tap("#card_0_11") }` ❌ `element stayed covered after 8 scroll(s) … under the outer scrolling list #list_nested at (0,144 402x730), which clips it (the target is at (-132,13 140x120)) … [round 4: (312,13 140x120) (moved 222 of 370, content went left) clipped by (16,13 370x120); …]` / `Close or collapse the cover, …`。棚 0 の枠 y 13〜133 は一覧の上端 144 より上 = 見えない棚を横に 222pt ずつ 7 回払った。②木に居ない形(SwiftUI 2/2・E2EY-CMP 2/2): `tap("#card_6_02", scroll: .down)` → `withScrollRight(scrollFrame: "#shelf_0") { tap("#card_0_05") }` ❌ `scrollFrame "id=shelf_0" matched nothing on this screen, so the search was not run …` / `Fix the scrollFrame selector, …`。対照: E2EY-CMP の①の手順は ✅(2/2)
- 原因の観測: 推測 — 注記 `the scrollFrame was mostly off-screen` の判定が画面との交わりだけを見て、外側の一覧による切り取りを見ていない筋書き。棚の枠 (16,13 370x120) が画面の中にあることは trace で観測。判定のコードは未読。①の文言は 12/08 の直しの前の入れ子の棚の失敗文と同じ「the outer scrolling list … which clips it」を覆いと呼ぶ文
- 直し方: 原因を測る — 「mostly off-screen」の判定の入力を読む。直すなら scrollFrame の棚が外側の一覧に切られて見えない・木に居ないときも外側の一覧を先に動かして棚を出し、出せないなら `scrollTo("#shelf_0", scrollFrame: "#list_nested")` を案内する

### OI-626 Android(View)の入れ子スクロールで、縦の探索つきの exist が下端で縦に 1/3 ほどしか出ていない棚のカードで止まり、テキストの可視性検証で「見えない(notRendered)」と赤
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可かは未確認 — 所見に避ける書き方は無い。tap の側は ✅(ジェスチャ帯の中を押した注記つき)
- 優先度: 中 — 普通の書き方で誤った赤(DSL 3/3)
- 費用: 重 — 見込み・不確か: 見切れに数えない理由(枠の切り詰め)が推測

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 alocal F3
- 観測: 手元 Pixel 10 Pro(Android 17)-01・E2EY-Android の入れ子スクロール・縦・DSL 3/3: `withScrollDown { exist("#card_8_02") }`・`exist("#card_8_00")` / `exist("#card_8_02")` → `exist ❌ text visibility check failed (on screen): present in the tree but not visually visible [notRendered] … observed=""`。失敗時の木 `#shelf_8 (0,2648 1280x136)`・`#card_8_00 (48,2660 420x124)`(本来の高さは 360)。スクリーンショットではカードの上端の帯だけが見え、文字は画面の下の外。MCP の `ft_scroll_to "#card_8_00"` も高さ 81〜88 の所で止まる(4/4)。`#card_5_00`・`#card_9_00` は全体が見える所で止まる(払いの止まり位置で棚が下端に掛かったときだけ・MCP 計 8 回中 6 回)。横向きでは `#card_2_00` が `(204,1199 420x9)` で `scrolled to`(3 回中 1 回)。横向きの `tap("#card_2_00", scroll: .down)` は ✅ だが注記で「the element lies entirely inside the Android bottom gesture band … the target is clipped to a thin sliver at the edge of its container」と言う。対照: CMP・RN・Flutter の同じ `ft_scroll_to` は見えるところで止まる = View だけ
- 原因の観測: 推測 — Android の木は見えている部分に切り詰めた枠を出すので、カードの枠(高さ 124)は画面にも `#shelf_8`(高さ 136)にもはみ出さず、`TapTargetGeometry.isClippedByViewport`(TapTargetGeometry.swift:1381)の比べ方では見切れに数えない筋書き。容器が棚か(OI-597 と同じ入口か)は未確認
- 直し方: 原因を測る — 止まった回の木で、カードの枠・棚の枠と見切れの判定の入力を取る(Android の枠の切り詰めは OI-484 の形)。直すなら縦の探索は対象を縦に見える位置まで寄せてから検証する

### OI-628 iOS の inapp-boost で、横向きで全面に出たシート(E2EY-iOS の引き伸ばせるシート)の中の一覧を、探索の払いが1ミリも送れず「見つからない・モーダルを閉じよ」で赤(XCUITest の払いは送れる)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避不可 — 案内どおり `withScrollDown(scrollFrame: "#list_queue")` に包んでも同じく赤(1/1)
- 優先度: 中 — 普通の書き方で誤った赤・従えない対処文(対象はモーダルの中の一覧にある)
- 費用: 重 — 見込み・不確か: 払いが効かない理由(届け先・座標系・全面のシートの窓)を木と trace から分けられていない

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 ilocal F5・imax(既知の再発の記録)・r3 ilocal F6
- 観測: ilocal F5(手元 -03・E2EY-iOS の #nav_player(A9)・横向きでシートを出した状態・3/3): `tap("#queue_row_20", scroll: .down)` → `element not found after 3 scroll(s) (nothing moved at all during the search): id=queue_row_20 — a modal view or popup layer at (0,0 874x402) is open and left 1 element group(s) out of the tree (UITransitionView …) [… swipe inside the only scroll area (0,52 874x350): nothing moved]` + `If the target is behind it, close the modal …` と `consider wrapping the step in withScrollDown(scrollFrame: "#list_queue")`。包んだ形(S0035)も `moved 0 of 350`。trace: `[swipe] swipe-up bridge-default main`・`[container-redirect-swipe] swipe-up 437,282>437,140 main`、どの読みも `top=queue_row_00@52`。答え合わせ: 同じ端末・同じ画面で MCP の `ft_scroll_to`(XCUITest の払い)は #list_queue を `moved 354 of 402` で5回送る。同じ run の横向きのホームの一覧は in-app の払いで送れる。imax(r1 既知の再発・-02): 横向き `tap("#queue_row_05", scroll: .down)` が「nothing moved at all」で赤(3/3)・失敗文は対象の居るシート自身を「modal … close the modal」と言う。MCP の `ft_scroll_to "#queue_row_08"` は1回の払いで届く
- 原因の観測: 材料不足 — 事実は trace の `moved 0`・同じ座標系の XCUITest の払いでは動く・横向きのホームの一覧は in-app で動く、の3つ。in-app の払いが #list_queue に効かない理由は分けられていない
- 直し方: 原因を測る — in-app の払いの届け先(どのビューに合成タッチが入ったか)をブリッジの記録に残して取る。失敗文は対象がモーダルの中の一覧に居るときに「モーダルを閉じよ」と言わない
- 追記(2026-12-08・探索 r3 ilocal F6): 別の画面(手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2EY-CMP の「折りたたみヘッダとタブ」・3/3): `tap("#nav_tab_header", scroll: .down)` → `rotateTo(.landscape)` → `tap("#tab_likes")` → `tap("#like_30", scroll: .down)` ❌「element not found after 2 scroll(s) (nothing moved at all …) … round 1: not in the tree (moved 0 of 402) …」。ヘッダが広がったままタブが画面の下端 (y 354〜402) に押し出された状態で、失敗時の in-app の木にはスクロールの容器が1つも無い(縦の一覧は画面の外)。XCUITest の木(MCP)は `scrollView scroll (0,0 874x402)` を持ち、`ft_swipe finger: up` で like_26〜 → like_32〜 へ送れた(ただし MCP 側はヘッダが縮んだ状態からの確かめ)。縦向きの同じシナリオは 3/3 緑。in-app の払いをどこへ撃ったかは記録に無い(材料不足)

### OI-633 文言の小物(要測定): 背景の板を「覆い」と名指す括弧が検証の失敗文の1行目に付く・`remote lock` の握り手を「another dispatch」と言い `--wait-lock` を案内しない・上へ押し出された対象を「キーボードの下」と言う
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 文言だけ
- 優先度: 低 — 文言(事実と違う帰属・足りない案内)
- 費用: 軽 — 見込み: どれも文言の出どころを読むところから

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 im4 F3・F5・phys F6
- 観測:
  - ①im4 F3(M4Max -01・E2E-CMP のジェスチャ画面・5/5 = この画面の検証の赤は全部): `text does not equal: expected "tap=99", actual "タップ" (…) (the target is covered by #pad_swipe)`。`#pad_swipe` は ui-contract.md の「コンテンツ領域いっぱい。他要素はこの上に重ねる」背景の板で、直前の同じ行の鎖の tap は ✅・echo は tap=1 に増えた。失敗時の木で `#pad_swipe`(0,142 402x650)は木の順で `#txt_tap_count` より後ろ。run の要約の「失敗」欄にも括弧がそのまま載る
  - ②im4 F5(M4Max・1/1): `fleetest remote lock M4Max --holder-pid 79455` の後に `--wait-lock` 無しの `fleetest run --runner M4Max …` → `Error: remote setup failed: another dispatch is already running on this remote host (started by … pid 79455 …) — wait for it to finish, run `fleetest remote unlock …` if it is your own dispatch that died, or pass --force-lock if it is stuck (RR-5)`。握っているのは dispatch でなく `remote lock`(DR-280)で、pid はこの Mac で生きている。`--wait-lock` は案内に無い(`--wait-lock 90` で待って走ることは 1/1 で確認)。1行目に対処も混ざる
  - ③phys F6(SE3・xcuitest・E2E-iOS(SwiftUI)・横向き・DSL 1/1): `type("#field_single", "cd")` の後の `select("#txt_echo_single").textIs("single=cd")` → `element not found: id=txt_echo_single (the soft keyboard is up. If this app shrinks its window above it (Compose Multiplatform does), what sat below it drops out of the tree) / Close it first (hideKeyboard()) …`。同じ画面の ft_snapshot では一覧が押し上げられ `#txt_ime_action` が y=-4、その上の `#txt_echo_single` は木に無い(キーボードの上の画面の外)= 対象はキーボードの下ではなく画面の上へ出ている
- 原因の観測: ①観測済み(コード)+ 材料不足 — `StepExecutor+Assert.swift:120-151` の `coveringHintResult` が `OcclusionSuspicion.covering` の幾何で選んだ要素を名指す(コメントに「過検出寄りなので判定は変えず、文言を足すだけ」)。この画面で板が選ばれた理由(木の順・面積)は材料不足。②材料不足(文言の出どころは読んでいない)。③材料不足(なぜ木から外れたか・文言の分岐は読んでいない)
- 直し方: 原因を測る — ①板が候補に選ばれた入力を取り、押せたばかりの対象・背景の板を覆いと名指さない(括弧は1行目から外す = DR-283)②握り手の種類(remote lock / dispatch)を見分けて言い、待つなら `--wait-lock <秒>` を案内する ③文言の分岐を読み、上へ押し出された形では上下を言わない

### OI-638 WebView の画面で type の直後にキーボードに隠れた要素を探す・押すと、Done でキーボードを閉じた後「キーボードの上の要素が消えた = 画面が閉じたか置き換わった」と言って止まり赤(失敗の時点の木には対象が画面の中に居る)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — type の後に `hideKeyboard()` を挟むと `tap("送信", scroll: .down)` は ✅(1/1)
- 優先度: 高 — 普通の書き方で誤った赤(CMP・SwiftUI の WebView で 10/10)・事実と違う帰属
- 費用: 軽 — 見込み: 除外の側(`KeyboardAccessoryDone.toolbars`)に渡る木と枠を、止めた回で取って食い違いを見る

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 imax F1・ilocal2 F1
- 観測:
  - imax F1(M1Max -01・-02・E2E-CMP・E2E-iOS の WebView 画面・縦横・計 10/10): `type("#wv_input||#WebView 入力", "LL", replace: true)` ✅ → `tap("送信", scroll: .down)` ❌ `element not found: text=送信 — nothing moved while the soft keyboard covered the scroll area, so the search closed the keyboard by tapping the Done button of its toolbar at (773, 182) (…); 4 element(s) that were above the keyboard (#Toolbar, button Done, button Next) are gone after that, so the screen the step was written for may have been closed or replaced and the target was not touched. Close the keyboard from the app first …`。失敗の時点の要素一覧に `button "送信" id=wv_submit (78,138 49x44)` が画面の中。`exist("送信", scroll: .down)`(1/1)・素の `tap("送信")`(`That tap was not side-effect free: #Toolbar, button Done, button Next disappeared …`)・縦の `tap("変形ボタン", scroll: .down)`・上向きも同じ。キーボードの上に見えていた要素は ✅(閉じる手を経ない)。MCP の木(-02): 打った直後は `webView (62,98 750x8)`・`toolbar "Toolbar" id=Toolbar (0,164 874x44)`・`button "Done"`・`other id=inputView (75,218 724x184)`
  - ilocal2 F1(-04・E2E-Flutter の iOS・WebView・縦で入力 → 横向き・9回中1回): `tap("送信")` が同じ文で ❌。消えたと数えた要素は `#Toolbar, #wv_result, #wv_row_01`。失敗時の木は同じ WebView 画面で `button "送信" id=wv_submit (78,305 49x44)`・スクリーンショットにも「送信」が見える。`#wv_result`・`#wv_row_01` は WebView の中身で、キーボードが閉じて WebView のスクロールが戻ったため WebView の表示域の下へ出ただけ(WebView は (62,80 750x260))
- 原因の観測: 止めた判定は観測済み(コード) — `Sources/FTCore/StepExecutor+KeyboardCover.swift:420-436` の `keyboardCloseStoppedSearch` は `allElementsGoneAfterKeyboardClose`(StepExecutor+TypeClear.swift:809〜)が空でなければ止める。素の tap も同じ一覧を「副作用」と呼ぶ(TypeClear.swift:787 付近)。入力補助バーの除外は `KeyboardAccessoryDone.toolbars`(KeyboardAccessoryDone.swift:30〜34。型 toolbar・id `Toolbar`・下端がキーボードの上端から高さ×2 以内)だけで、この回は #Toolbar 自身が除外されずに gone に入った。Done を押す側(`KeyboardAccessoryDone.target`)と同じ判定を使う設計なのに外れた理由(除外の側に渡る木 = 呼び手 StepExecutor+ScrollSearch.swift:1725 の `confirmed.snapshot` か、キー面の枠が違う)は材料不足。WebView の中身がスクロールの戻りで表示域の外へ出た形(ilocal2)を除かないのは、判定が「閉じる前にキーボードの上に居た要素が閉じた後の木に無い」だけで数えることから観測。round 0 で「送信」が木に無かった理由は材料不足
- 直し方: 原因を測る — 止めた回の除外の側の木・キーボードの枠・toolbar の枠を trace に残し、Done を探した側と食い違う所を見る。直すならキーボードと一緒に消える入力補助バーと、WebView・スクロール容器の中身が表示域の外へ出ただけの形を「消えた」に数えない(閉じた後の木で対象が見えていれば押す)

### OI-639 WebView で type した直後(キーボードが出た状態から)の tap が、注記なし(または「Done で閉じた」・`acted-via-xcuitest-tree` の注記だけ)の ✅ なのに押されていない(Flutter の iOS・RN の iOS)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 要注意 — 押した後に結果を確かめれば赤になる
- 優先度: 中 — 誤った緑(後続の検証で赤)
- 費用: 重 — 見込み・不確か: 撃った点・手段・撃った時点のキーボードの有無が記録に無い

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 imax F3・ilocal2 F3
- 観測:
  - imax F3(M1Max -01・E2E-Flutter の iOS の WebView・縦・5/5): `type("#wv_input||#WebView 入力", "S0010", replace: true)` ✅ → `tap("変形ボタン", scroll: .down)` ✅(注記なし・1.0 秒 / または ⚠️ `closed the keyboard by tapping the Done button of its toolbar at (361, 504) …` だけ)→ `textIs("wv_result=transform")` が `actual "wv_result=-"`(3/3)。その時点の木は `button "変形ボタン" id=wv_transform (76,467 97x44)`・`wv_result=-`。対照: type を挟まない同じ tap は ✅ 2/2。SwiftUI の同じ形では `activate did not fire -> synthetic touch … the screen looked the same` の注記が付く
  - ilocal2 F3(-04・E2E-Flutter の iOS の WebView・縦で入力 → 横向き・9回中2回): `tap("送信")` が notes `["acted-via-xcuitest-tree", "settled-after-keyboard"]` / `["acted-via-xcuitest-tree"]` で ✅ → `textIs("wv_result=wN")` が `actual "wv_result=-"`。失敗時のスクリーンショットではキーボードと入力補助バーが出たままで「送信」は下半分がバーの下。同じ回の木(in-app の DOM の木)に「送信」は無く、`wv_result (78,140 718x28)` は絵では画面に出ていない位置 = 木と絵が合っていない。9回中: 効いた6・効いていない2・止まった1(OI-638)。RN の iOS(-05・3回中1回): `tap("送信")` が同じ notes で ✅ → 次の検証は「the soft keyboard is up」で赤(送信が効いたかは未確認)
- 原因の観測: 材料不足 — 撃った点・撃った手段(XCUITest の木で送信の枠がどこにあったか)・撃った時点でキーボードが出ていたかは記録に無い。tap の durationMs 1012・actions 1 の事実と、絵で送信の下半分がバーの下にあることだけ
- 直し方: 原因を測る — WebView の要素を XCUITest の木へ回して撃つ経路で、撃った座標・その時点の XCUITest の木の枠・キーボードの枠を trace に残す。直すなら撃った点が入力補助バーに当たる形は撃たない(閉じてから押す)か、押した後に画面が変わらなかったことを注記する

### OI-640 RN の iOS の WebView で入力した後に横へ回すと、素の `tap("送信")` が対象の居ない下へだけ 9 本払って赤になり、失敗文自身が「XCUITest の木では 送信 が (103, -2) = 画面のすぐ上」と言うのに対処は「maxSwipes を上げよ」
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・低頻度
- 運用: 合否に響かない — 赤だが、対処文が従えない(同じ手順の4回中1回)
- 優先度: 低 — 文言(誤った赤の候補)
- 費用: 重 — 見込み・不確か: round 0 に「送信」が無かった理由・下向きに探した理由・キーボードを閉じなかった理由が未観測

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 ilocal2 F2
- 観測: -05・E2E-RN の iOS・WebView 画面・縦で入力 → 横向き(キーボード表示のまま)・4回中1回: `type("#wv_input||#WebView 入力", "w1")` → `rotateTo(.landscape)` → `tap("送信")` → ❌ `element not found after 9 scroll(s) (…) (then a reverse sweep of 9 slow drag(s) …) : text=送信 [search: round 0: not in the tree; …; round 4: … moved 131 of 402, content went up; …] — the app's XCUITest tree has button "送信" at (103, -2), but its centre is outside the screen, so it was not pressed` + `Raise maxSwipes (now 8) to search further.` / `If the element is on that side, search with scroll: .up`。失敗時のスクリーンショットでは送信は見出しの帯の下へ切れている(キーボードと入力補助バーが下半分)。Flutter の同じ手順(OI-638)はキーボードを Done で閉じに行ったが、RN では 9 本の払いの間キーボードを閉じなかった。反復(3回)はこの形にならず
- 原因の観測: 材料不足 — 対処の並びは失敗文そのもの(観測済み)。round 0 で in-app の木に「送信」が無かった理由・下向きに探した理由・キーボードを閉じなかった理由は見ていない
- 直し方: 原因を測る — 出た回の探索の各周の木と払いの向きを trace で取る。直すなら失敗文が「対象は画面のすぐ上」と分かっているときは maxSwipes を上げよと言わない

### OI-641 Android の横向きで、入力欄に焦点が残ったまま(type → hideKeyboard の後)の探索の払いがキーボードを出し直す(RN は全画面の入力ビューで木が消える周を「動いた」と数えて 8 本を使い切る・notExist は「cannot decide absence … hideKeyboard()」で赤・Flutter は notExist ✅ の後にキーボードが出たまま残る)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避不可 — 所見に避ける書き方は無い(対処文の hideKeyboard() は直前に済んでおり、もう一度呼んでも同じ探索がまた開く)。縦向きでは出ない
- 優先度: 中 — 普通の書き方で誤った赤・検証のステップが画面を変えて黙る(次のステップの誤った赤の元)
- 費用: 重 — 見込み・不確か: どの払いがキーボードを開くか(既定の払いの座標)が記録に無い

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 amax F1・F2・F3
- 観測: M1Max の Pixel 10 Pro(Android 17)・E2E のテキスト入力画面・横向き
  - F1(E2E-RN・-01・1/1・焦点なしの対照 2/2 で起きない): `type("#field_single","Q",replace:true)` → `clearInput` → `hideKeyboard()` の後の `type("#field_multiline", "m1", scroll: .down)` ❌ `element not found after 8 scroll(s): … round 1: not in the tree (moved ? of 1280 — no element in common with the previous read); keyboard on screen and no swipe path fits above it: closed it before swiping; round 2: … (moved ? …)` が 8 周交互。trace `[swipe] swipe-up bridge-default` → `read r1 … top=none ids -15 +0` → キーボードを閉じて `[swipe] swipe-up 1428,960>1428,296` → `read r2 … ids -0 +15` の繰り返し・`contentEverMoved=false`・`swipes=8`。失敗文に「nothing moved」「Raising maxSwipes will not help」が無い。対照(焦点なし)は 2 本で「nothing moved at all」
  - F2(E2E-RN・横 8/8(-01 3/3・-03 5/5)・縦 0/2): `type("#field_single","a")` → `hideKeyboard()` → `keyboardIsNotShown()` ✅ → `notExist("#no_such_id_amax", scroll: .down, maxSwipes: 3)` ❌ `cannot decide absence: … the screen tree had 0 elements at every read until the timeout, and the soft keyboard covers most of the screen (2700x1124 of 2856x1280): a full-screen keyboard … Close the keyboard first (hideKeyboard()), then check again.` に、同じ行の子で `⚠️ absence was verified only over the part that was swiped …`(赤なのに緑の注記)。trace は F1 と同じ交互で、既定の払いで終わって 0 要素の木を読んだ。E2EX-RN「入力の種類」(縦に送れる一覧)の横向きでは焦点ありでも 0/2
  - F3(E2E-Flutter・-02・横 5/5・縦 0/5): F2 と同じ手順で `notExist ✅`(notes なし)→ `keyboardIsNotShown ❌ keyboard is still shown (timeout 5s)`。trace `[swipe] swipe-up bridge-default` → `read r1 … ids -0 +0 moved=3/max72` → `[swipe] swipe-up 1428,444>1428,173` ×2(木は残る)
- 原因の観測: 観測済み(trace) — 既定の払い `bridge-default` の直後の読みでアプリの id が全部消え、座標つきの払いの後に戻る、の交互(RN)。直前の keyboardIsNotShown ✅ と直後の ❌ の間にあるのは notExist の払いだけ(Flutter)。既定の払いがキーボードを出す仕組み(始点が焦点の残る #field_single の帯 765–897 に乗り、指を離した時に EditText が IME を出す)は推測 — 既定の払いはブリッジが画面の中心の x と 0.5±span/2 の y で撃つ(AndroidRunner/src/com/example/ftbridge/BridgeRouter.java:508・521。span はホストが送る)が、座標は trace に出ず span の値も未確認。Flutter でどの払いが開いたかは材料不足
- 直し方: 原因を測る — 既定の払いの座標(span)を trace に残し、始点が焦点の残る入力欄の帯に乗るかを確かめる。直すなら払いの始点を焦点の残る入力欄の上に置かない・払いで開いたキーボードを閉じてから読む・木が消えた周を「動いた」と数えない(contentEverMoved=false なら「nothing moved」で早く止める)・赤と「払った範囲だけで確かめた」の注記を同じステップに並べない

### OI-643 RN の iOS(inapp-boost)の横向きで、画面の下半分だけを占める入力欄の一覧の下の欄へ `type(…, scroll: .down)` すると、容器を決めずに画面の真ん中(一覧の外)を払い続け「nothing moved … Raising maxSwipes will not help」で赤(縦では緑・MCP の ft_scroll_to は1本で届く)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可かは未確認 — 所見に `scrollFrame:` を付けた形は無い
- 優先度: 中 — 普通の書き方で誤った赤(横 5/5)・DSL と MCP の探索の容器の決め方が割れる
- 費用: 重 — 見込み・不確か: 申告のある `other scroll` を選ばなかった理由が未観測

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 iultra F5
- 観測: M1Ultra -03・E2EX-RN の入力の種類・横向き(キーボードの有無に関わらず 5/5・縦 0/2): `type("#field_bottom", …, scroll: .down)` → `element not found after 2 scroll(s) (nothing moved at all during the search …): id=field_bottom [search: round 0: not in the tree; round 1: not in the tree (moved 0 of 402); …]` / `Raising maxSwipes will not help; the opposite direction was not searched — … search with scroll: .up.`。trace(Iultra82_横下.S0020): `[swipe] swipe-up bridge-default main` ×2・`container: none`・`reason: content-unmoving`。失敗時の木: 上に echo の staticText 群 (16,94〜216)、その下に `other scroll (16,228 842x157)`(field_number / password / multiline が入る。multiline は `textView … scroll (16,368 842x17)`)。横の画面の真ん中 y=201 は echo の帯で一覧の外。同じ状態で MCP の `ft_scroll_to "#field_bottom"` は1本で `#field_bottom (16,329 842x56)` まで届く
- 原因の観測: 観測済み(trace) — 対象が木に無いので容器が決まらず(`container: none`)、既定の払い(画面の真ん中)を撃った。横では真ん中が一覧の外に落ちる。なぜ申告のある `other scroll` を選ばなかったか(同じ一覧の中の textView の scroll 申告と競合した等)は材料不足
- 直し方: 原因を測る — 「画面に1つだけの領域の中を払い直す」救済(OI-435 の形)と MCP の `ft_scroll_to` の容器の決め方を、この木で突き合わせる。直すなら申告のある縦の一覧の中を払い、少なくとも「一覧の外を払った」ことを言い、maxSwipes・.up の案内を出さない

### OI-644 Flutter の iOS(inapp-boost)の横向きでキーボードが出たまま、キーボードで 22pt に縮んだ一覧の下の欄へ `type(…, scroll: .down)` すると、13pt の払いを 8 本撃って「the content was still moving … Raise maxSwipes」で赤(キーボードを閉じない・contentEverMoved=false)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — キーボードが無い横向き・縦では出ない(各 0/2)。先に `hideKeyboard()` すれば避けられると読める(所見では試していない)
- 優先度: 中 — 誤った赤・従えない寄りの対処文
- 費用: 軽 — 見込み: キーボードを閉じる救済の発火条件と「still moving」の判定の入力を読む

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 iultra F6
- 観測: M1Ultra -02・E2EX-Flutter の入力の種類・横向き・数字の欄へ打った直後(2/2): `type("#field_bottom", …, scroll: .down)` → `element not found after 8 scroll(s) (the content was still moving when the last swipe was used, so the end was not reached): id=field_bottom [search: … round 4: not in the tree (moved 12 of 22, content went up); round 5: … (moved 0 of 22) …]` / `Raise maxSwipes (now 8) to search further.`。trace: 容器 `0,209 874x22`・払いは毎回 `swipe-up 437,228>437,215`(13pt)・`contentEverMoved: false`・`reason: max-swipes`
- 原因の観測: 観測済み(trace)— 容器が 22pt と決まり、その高さの中だけで払う。キーボードを閉じる救済(RN では「nothing moved while the soft keyboard covered the scroll area … closed the keyboard」)が「何も動かない」ときだけで、少しずつ動いた Flutter の形では発火しない筋書きは推測。「still moving」と `contentEverMoved=false` の食い違いは材料不足
- 直し方: 原因を測る — 救済の発火条件と「still moving」の入力を読む。直すなら容器がキーボードで潰れているときは閉じて探し直すか、「キーボードが一覧を 22pt に潰している」と言う

### OI-646 RN の iOS で、パスワード欄(secure)に焦点があるとき、キーボードの下の送信への `tap(…, scroll: .down)` はキーボードを閉じずに赤(素の tap・単一行の欄に焦点の形は閉じて押せる)・失敗文は複数行の欄を scrollFrame に勧める
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — 素の `tap("#btn_input_submit")` は押せる(2/2)
- 優先度: 中 — 誤った赤・従えない対処文
- 費用: 重 — 見込み・不確か: 探索の経路で secure の焦点のときだけ閉じる手順が走らない理由が未観測

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 ilocal2 F4
- 観測: -05・E2E-RN の iOS・テキスト入力画面・横向き(874x402・キーボード (0,178 874x224))・3/3: `type("#field_single", "bN")` → `type("#field_password", "pN")`(注記「closed the keyboard by resigning the focused React Native text input」)→ `keyboardIsShown()` ✅ → `tap("#btn_input_submit", scroll: .down)` ❌ `element not found after 2 scroll(s) (nothing moved at all …): id=btn_input_submit: the soft keyboard covers (0,178 874x224) [search: round 0: (78,297 62x48) under the soft keyboard; …] — the app's XCUITest tree has #btn_input_submit at (109, 321), but XCTest does not report it hittable there, so it was not pressed` + `Pass scrollFrame or close the keyboard.` / `… consider wrapping the step in withScrollDown(scrollFrame: "#field_multiline") { }`。対照: 素の tap は「closed the keyboard by resigning the focused React Native text input (no Enter sent) — the target was under it」で押せる(2/2)。焦点が単一行の欄のときの `tap(…, scroll: .down)` は「nothing moved while the soft keyboard covered the scroll area, so the search closed the keyboard by resigning …」で押せる(2/2)。#field_multiline は複数行の入力欄で、対象はその中に無い
- 原因の観測: 材料不足 — 素の tap と探索で閉じる経路が別(注記の文言が違う)ことは観測済み。探索の経路で secure の欄の焦点のときだけ閉じる手順が走らない理由は見ていない
- 直し方: 原因を測る — 探索の「キーボードを閉じて探し直す」の発火条件を、secure の欄と単一行の欄の焦点で突き合わせる。失敗文は入力欄を scrollFrame の候補に挙げない

### OI-647 Flutter の iOS で、下半分がキーボードの下の複数行の欄への `type` / `clearInput` が、見えている上の部分を押して焦点を移したのに「keyboard focus did not move to it」と言って何も打たずに赤
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — 先に `tap("#field_multiline")` してから `type("d1")` は ✅(1/1)
- 優先度: 中 — 誤った赤(type 4/4)・事実と違う失敗文
- 費用: 軽 — 見込み: 焦点の確かめが Flutter の iOS の木で効かない筋書きを、確かめの実装の行で確かめる

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 ilocal2 F5
- 観測: -04・E2E-Flutter の iOS・テキスト入力画面・縦(キーボード (0,538 402x336)・`#field_multiline (16,494 370x88)` = 上 44pt が見えている)・4/4: `type("#field_single", "m")` → `type("#field_multiline", "c1")` → ❌ `the target's centre is under the soft keyboard and the keyboard could not be closed without side effects (…) — tapped its visible part above the keyboard, but keyboard focus did not move to it, so typing would go to another field (nothing was typed). The tap was not repeated`。失敗時のスクリーンショットではカーソルが複数行の欄に立ち、キーボードも出たまま。MCP で見えている上の部分を `ft_tap` → `ft_type "zz"` は「into #field_multiline, which now reads "zz"」。`clearInput("#field_multiline")` も同じ文言で ❌(1/1)。`tap("#field_multiline")` → `type("d1")` は ✅ で、その type の注記が `typed into #field_multiline (the tree showed no focused field, so it went to the field touched last)`。対照: E2E-RN の iOS の同じ手順は 3/3 打てた
- 原因の観測: 観測済み(注記)+ 推測 — tap の後の type 自身が「the tree showed no focused field」と注記 = Flutter の iOS の木は焦点の欄を出さない。type / clearInput の「焦点が立ったと確かめる」がその木で焦点を探すので、押下が効いても必ず「did not move」になる筋書き。確かめの実装の行は見ていない
- 直し方: 原因を測る — 焦点の確かめの実装を読み、Flutter の iOS の木で焦点が出ないときの扱いを確かめる。直すなら焦点を確かめる材料が無いときは「focus did not move」と言い切らない(type の「最後に触れた欄へ打つ」と揃えるかは、打った値を読み返せることを条件にする)

### OI-648 実機 Pixel 3a の横向き(CMP)で、type の直後の `clearInput("#field_single")` が約3割で「the Android bridge refused to clear … (HTTP 409)」の赤になるが、欄は実際には空になっている
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・低頻度
- 運用: 再実行で吸収 — 率は DSL 1/4・ft_batch 4/14。ただしシナリオが撃ち直すと二度目の操作になる(欄は既に空)
- 優先度: 低 — 実機の1台・低率(失敗文に理由も対処も無い)
- 費用: 重 — 見込み・不確か: 409 なのに欄が空になる理由(ブリッジが消した後に断ったのか、閉じる操作が消したのか)が未観測

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 phys F1
- 観測: Pixel 3a(93MAY0CY1M・Android 12)・E2E-CMP のテキスト入力画面・横向き(キーボード (0,344 2220x736) = 全画面ではない): `rotateTo(.landscape)` → `type("#field_single", "abc")` → `pressEnter()` → `type("#field_single", "de")` → `clearInput("#field_single")` ❌「the Android bridge refused to clear id=field_single (HTTP 409)」(2行目なし。DSL 1/1)。ft_batch で `type → clearInput '#field_single'` の組を 14 回 → 409 が 4 回・4 回とも直後の hideKeyboard の後の木は `single=`(空)。残りは「closed the keyboard (back key) — the target was not on the screen while the keyboard was up」の ok。MCP の `ft_clear_input`(焦点の欄)は 409「no-input-focus: nothing has input focus … the IME window is in front」。同じ状態の `pressEnter` は 3/3 で ime が +1。対照: 3a の View 4/4 ok・Pixel 4a の CMP(全画面キーボード)0/4
- 原因の観測: 文言は観測済み(コード) — `StepExecutor+ActionHelpers.swift:173` の `inputFocusMissMessage` が Android では理由も対処も付けずに返す(ブリッジの `no-input-focus` の本文を落とす・`StepExecutor+TypeClear.swift:1074`)。409 が返ったのに欄が空になっている理由は材料不足(ブリッジのログは見ていない)
- 直し方: 原因を測る — 出た回のブリッジのログ(消した操作と断った順)を取る。少なくとも失敗文に理由(焦点の欄が木に無い)と従える対処(hideKeyboard() → clearInput("#欄"))を出す。欄を読み返して空なら緑にするかは、届いたか分からない操作を撃ち直さない規律(DR-136)と合わせて決める

### OI-649 横向きで、素の tap の見切れの寄せ(slow-dragged)が対象のはみ出しの3倍以上を送り(実機 SE3 の xcuitest で 48pt に 155pt・Simulator の inapp-boost で 40pt に 131pt)、直前まで画面に居た要素が上へ外れて次の検証が「element not found」だけで赤(送ったことも上へ戻せとも言わない)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — 次の検証に `scroll: .up` を付ければ届く(r3 imax F2 で縦へ戻した後の `select(…, scroll: .up)` が 2/2 ✅)
- 優先度: 低 — 文言(失敗文に原因と対処が無い)+ 送りすぎ
- 費用: 軽 — 見込み: 寄せの量(jump 183)の決め方と、前のステップの払いを失敗文に添える口を読む

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 phys F3・r3 imax F2
- 観測: iPhone SE3(実機・iOS 26.6.2)・xcuitest モード・E2E-iOS(SwiftUI)のコントロールタブ・横向き(667x375・一覧 (0,52 667x260))・DSL 4/4(+ ft_batch 1/1): `rotateTo(.landscape)` → `tap("#sw_notify")` → `tap("#radio_c")`(⚠️「re-resolved 2 time(s) with 1 extra swipe(s) — the element was first reported outside its scroll container [rescue: (86,318 44x44) … slow-dragged (jump 183) … -> (86,163 44x44)]」)→ `select("#txt_sw_notify").textIs("notify=on")` ❌「element not found: id=txt_sw_notify」(2行目なし)。失敗時の木の先頭は `同意する (16,-9)`・`#cb_agree (88,-21)` で、`#sw_notify` / `#txt_sw_notify` は一覧の上へ送り出されて木に無い。`#radio_c` は容器の下端 (314) から 48pt はみ出しただけ
- 原因の観測: 観測済み(実行ログの rescue の注記と失敗時の木)— 寄せは 155pt 送った。寄せの量の決め方・失敗文に前のステップの払いを添えない理由はコードを読んでいない
- 直し方: 原因を測る — 寄せの量(jump)の決め方を読み、対象を窓に入れるのに要る量に留められるかを見る。失敗文には前のステップでツールが容器を送ったこと(と scroll: .up)を添える。OI-631 と同じ寄せの払いの系統
- 追記(2026-12-08・探索 r3 imax F2): Simulator・inapp-boost・キーボードなしの既定の経路でも同じ型(M1Max の iPhone 18 Pro(iOS 27.2)-01・E2E-iOS のセレクタ画面・横向き(874x402)・6/6)。`launchApp(url: "fte2eios://screen/selector")` → `rotateTo(.landscape)` → `tap("#btn_item_3")` ✅ ⚠️「re-resolved 2 time(s) with 1 extra swipe(s) — … [rescue: (78,322 56x38) in (0,94 874x226): slow-dragged (jump 157) within (0,94 874x226) -> (78,191 56x38)]」→ `select("#txt_selector_result")` は「skipped: element not found; select returned an empty element」・`textIs` は「element not found: id=txt_selector_result」だけで ❌。対象のはみ出しは 322+38-320 = 40pt なのに 131pt 送り、寄せの前に (78,110) に居た `#txt_selector_result` が木から落ちた。tap の後に縦へ戻して `select(…, scroll: .up)` は 2/2 で ✅(押す自体は効いている)。対照: `tap("#btn_item_3", scroll: .down)`・`scrollTo` → `tap` は寄せの注記なしで押せて、続く失敗文は「the element's centre is outside the scroll container … bring it into view with scrollTo」と案内する(要素が木に残る)。非同期の画面の `tap("#btn_async_reset")` は jump 195・はみ出し 90pt に 106pt の移動(送りすぎはわずか)。横向きのこの画面は結果表示と項目3が容器に同時に収まらない(SUT の配置)ので赤そのものは正しい。jump が 157 になる理由は材料不足

### OI-655 横向きで権限アラートを残して終わったシナリオの次で、開始前の掃除が「許可しない」を押しても閉じられず(縦へ戻った後もボタンが下で切れて残る)、起こし直しへ進まないまま次のシナリオが赤になる・以後の tap はアラートの裏へ届いて警告つきの ✅ が続く
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 回避可 — 横向きで権限アラートを出すシナリオは、シナリオの中で `rotateTo(.portrait)` → ボタンを押して閉じてから終える(対照で緑)
- 優先度: 中 — 前のシナリオの残りで無関係の次のシナリオが赤になり、run の終わりまで残る形がある
- 費用: 重 — 見込み・不確か: 閉じられる回と閉じられない回の分かれ目を特定していない

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r3 ilocal F4・r3 im4 F2
- 観測:
  - r3 ilocal F4(手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2E-iOS の診断画面・6回中2回): S0010 が横向きで写真の権限アラートを出したまま赤で終わる(登録「フルアクセスを許可」を押そうとして 422 = 正しい赤)→ 次の S0020(縦・`iosAlertHandler(alert: "*写真*", button: "許可しない")`)の開始前に「⚠️ … a system alert was left on screen before this scenario (…) and could not be dismissed: it is still there after pressing “許可しない”」→ clearAppData・launchApp の後も残り、`tap("#nav_diagnostics")` ❌「… None of the registered iosAlertHandler entries (*写真*→許可しない) matched a button on it. … Register the one you want pressed …」。赤の直後の Simulator の絵はアラートが「フルアクセスを許可」の下で切れて「許可しない」が描かれていない。ランナーの `/status` は orientation=portrait、`/systemui/snapshot` は alert (41,96 320x342) に対し「許可しない」(57,429 288x48) が枠の下へはみ出す。MCP の `ft_tap alertButton: "許可しない"` は「Pressed」と返したが残り、`alertButton: "フルアクセスを許可"` で消えた。同じ前段を並べた別の run では 3台とも掃除が効いた(0/3)
  - r3 im4 F2(M4Max の iPhone 18 Pro(iOS 27.2)-01・inapp-boost・2 run で掃除の失敗 3/3・後の 2 run では 0/2): S0010 が横向きで `exist("許可しない", waitSeconds: 15)` ✅ のままアラートを残して緑で終わる → 次の S0020・その次の S0030 とも「could not be dismissed: it is still there after pressing “許可しない”」→ `tap("#nav_diagnostics")`・`tap("#btn_freeze_3s")` は「a system alert … is in front of the app … the in-app bridge still reaches the app behind it, but a person could not」の警告つきで ✅ → `notExist("許可しない")` ❌。S0030 の失敗時の絵は縦のアラートで、横で組まれた配置の「許可しない」が下端で半分切れている。run の後の MCP `ft_tap alertButton: "許可しない"` は1回で閉じた。対照: 縦のまま残した同じアラートは次の前に「pressed “許可しない” to dismiss it」で閉じる(1/1)・シナリオの中で `rotateTo(.portrait)` → `tap("許可しない")` は緑(1/1)・run を分けると閉じる(1/1)
- 原因の観測: 一部観測済み(コード)+ 材料不足 — 掃除の順は `Sources/FTAndroid/ProfileWorkerFactory.swift:312-319` の `clearResidualSystemAlert` がアラートの片付けを先に、向きの戻しを後に撃つ(横のまま押す)。押した後は :519-544 の `pressResidualAlertButton` が 0.5 秒 × 6 回 `present:false` を待ち、尽きたら「still there」を返すだけで起こし直し(`RespringPurpose.systemAlert`)へ渡さない(executor.md・MN-72 の「無ければ SpringBoard の起こし直し」と食い違う)。次のシナリオの赤の文言は 12/08 に直した `matchedButtonOutsideFrame` の手前の枝(縦の木でも「許可しない」が枠の外)。閉じられる回と閉じられない回の分かれ目(実行の順・前の run が残したアラートとの重なり・押した座標と MCP の alertButton の押し方の差)は材料不足
- 直し方: 原因を測る — 掃除が押した座標・押した後のアラートの枠とボタンの枠を記録し、閉じられた回と比べる。直すなら ①押しても残ったら起こし直し(`RespringPurpose.systemAlert`)へ渡す ②次のシナリオの失敗文は「前のシナリオの残りのアラートを消せなかった」を名指す(今は「登録せよ」と従えない対処)。向きの戻しと片付けの順(DR-248)は、残ったアラートが前面だとブリッジが回転を断る前提を確かめてから変える

### OI-658 CMP の iOS(inapp-boost)で、起動直後のホームから行を押して画面を進めた直後の読みが遷移の途中の1枚(見出しは次の画面・中身はまだホームの行)を読み、前の画面の要素への `exist` / `ifCanSelect` が ✅ / → true になる(約2割)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 要注意 — 「前の画面の要素が無い」を確かめる手前の分岐・検証が、遷移した後なのに前の画面を見て通る。次の画面の要素を待つ検証を挟めば避けられる
- 優先度: 高 — 黙って合否・分岐を誤る(起動直後の最初の遷移で 8/36)
- 費用: 重 — 見込み・不確か: tap が何を待って返ったか(整定の判定)と、CMP の遷移のアニメーションがそれに掛かったかが記録に無い

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r3 im4 F1
- 観測: M4Max の iPhone 18 Pro(iOS 27.2)-01・-02・inapp-boost・E2EX-CMP。`launchApp()` → `tap("#nav_drawer")` ✅ → `exist("#nav_menu")`(ホームの行。赤が正しい)が ✅(1/4・tap 411ms・exist 191ms・注記なし)。`launchApp()` → `tap("#nav_drawer")` → `ifCanSelect("#nav_menu", waitSeconds: 0) { screenshot() }` → `exist("#btn_open_drawer")` ✅ で、→ true が 2/8・0/8・5/16(--broadcast の2台で -01 2/8・-02 3/8)。→ true の回の screenshot は上のバーが既に「← ドロワー」なのに本文はホームの行。`tap("#nav_pager")` → `ifCanSelect("#nav_sheet", waitSeconds: 0)` も 1/12、起動直後に横向きにしてからも 1/12。同じシナリオの2つ目以降の遷移(back の後)では 0/48。対照: E2E-CMP の起動直後の `tap("#nav_selector")` → `ifCanSelect("#nav_input", waitSeconds: 0)` は 0/12・E2EX-RN は 0/16。run.json の `workerAnomalies` は空
- 材料: → true の回の tap は durationMs 359〜424・waitMs 100〜103 で → false の回(363〜604・103〜214)と重なる。注記 `settled-after-launch` が付いた 4 回は全部 → false、→ true の回には付いていない(4/11 対 0/5。決め手にならない)
- 原因の観測: 材料不足 — 症状(screenshot と → true)は観測。tap の後の整定がどの判定で終わったか・起動直後だけ出る理由は見ていない。木に材料があるか(見出しと中身が別の画面の木を見分けられるか)も未確認
- 直し方: 原因を測る — → true の回の tap の整定の判定(何を比べて静止と言ったか)と、読んだ木の見出し・中身を trace に残して → false の回と比べる。直すなら遷移の途中の木を読んだと言える材料を先に確かめる(MN-108。→ true の回に古い絵の判定 `stale-screenshot` が立ったかも見る)

### OI-660 テキストの可視性検証の失敗文が、FM が切り抜きに無い文字を作った読み(「100% natural, 100% safe, 100% effective」)を「端末のモデルが拡大して読んだ文字」として observed= に載せる
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 赤は正しい(要素の中心が容器の外)。読み手が「画面にその文が出ていた」と取りうる
- 優先度: 低 — 文言
- 費用: 軽 — 見込み: OCR 段の読みと FM の転写を同じ失敗の記録に並べて、切り抜きに無い文字かを見分ける材料があるかを測る

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r3 ilocal F3
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2E-CMP のライフサイクル画面・横向き・4/4(同じ切り抜きに毎回同じ文): `rotateTo(.landscape)` → `openURL("fte2ecmp://screen/lifecycle?tag=x&n=2")` → `select("#txt_last_deeplink").textIs("deeplink=…")` ❌「text visibility check failed (on screen): present in the tree but not visually visible [textMismatch] the on-device model, reading the area enlarged, read "100% natural, 100% safe, 100% effective", not the expected text observed="100% natural, 100% safe, 100% effective" — the element's centre is outside the scroll container …」。添付の切り抜きは白地にタブのボタンの紫の上端と文字の欠片だけ。要素 (78,322 392x24) はタブ(y 334〜)の下に潜っている
- 原因の観測: 材料不足 — FM の転写が切り抜きに無い文を返したことまでは切り抜きとの照合で観測。なぜその文を返したか・OCR 段が何を読んだかは記録に無い
- 直し方: 原因を測る — 失敗の記録に OCR 段の読みも残し、FM の転写と食い違う回の扱い(「FM は当てにならない読みを返した」と言う・幾何の理由を主に言う)を決める。FM の判定の段は fm-occlusion.md の規律に従う

### OI-661 RN の iOS(inapp-boost)の横向きのドロワー画面で、`tap("#btn_open_drawer")` が毎回「the target's centre is covered by #Toolbar, so this may have hit #Toolbar instead」と注記するが、ドロワーは毎回開く(縦では同じ木の形で注記が出ない)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 合否に響かない — 注記だけ(押せている)
- 優先度: 低 — 事実と違う警告
- 費用: 軽 — 見込み: 名指しの門(`OcclusionGeometry` の occluders の包含の門)のどこで縦だけ外れるかを読む

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r3 iultra F2
- 観測: M1Ultra の iPhone 18 Pro(iOS 27.2)-02・-03・inapp-boost・E2EX-RN のドロワー画面。`rotateTo(.landscape)` → `tap("#nav_drawer", scroll: .down)` → 4周 `tap("#btn_open_drawer")` → `tap("#drawer_item_*")` …: 各 `tap "#btn_open_drawer"` の note が「resolved to #btn_open_drawer (button) / the target's centre is covered by #Toolbar, so this may have hit #Toolbar instead / activate did not fire -> synthetic touch」(横 9/9)。直後の `tap("#drawer_item_*")` は全部通り echo も毎周変わる(= 開いた)。縦は 0/5。MCP の ft_snapshot(-03・開く前)では横 `[70] toolbar "Toolbar" id=Toolbar (0,78 874x324)`・縦 `[70] toolbar "Toolbar" id=Toolbar (0,116 402x758)` が、どちらの向きでも木の最後(手前の扱い)に居て `#btn_open_drawer` の中心を含む
- 原因の観測: 材料不足 — 名指しは Sources/FTCore/OcclusionGeometry.swift の occluders の包含の門(80-124 行)。面積の門 `fullScreenContainerAreaRatio = 0.5` は縦 87%・横 81% でどちらも容器側なので向きの差の説明にならない。どの門(`enclosesAnInnerWrapper`・`drawnWithinOwnScroller` 等)で縦だけ外れるかは読み切っていない
- 直し方: 原因を測る — 縦と横の木を同じ門に通して外れる門を特定する。直すなら縦と横で同じ形に同じ判定をし、押せている対象(子を包む全面の toolbar)を覆いと名指さない。直しは固定コーパスの全数(`SweepHarnessTests`)で前後の発火を見る

### OI-662 戻る身振りの無い最初の画面(inapp-boost のホーム)の `back()` が、左端の払いで真ん中の行を押して別の画面へ進む
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定
- 運用: 要注意 — 注記 `back-crossed-tappables`(押せる要素を横切って撃った)が付くので黙った緑ではないが、行を押して別の画面へ進んだ後も合否は緑のまま
- 優先度: 中 — 届いていた押下は取り返しがつかない(送信・購入になりうる)
- 費用: 重 — 見込み: 「戻る身振りが効く画面か」を木から言える材料が無い(撃たない案は、全幅の行が並ぶ戻れる画面の back() が全部効かなくなり E2E で 2/2 赤になって取り下げた = DR-292)

出典: 探索的テスト(2026-12-08・`_work/explore-20261208/`)の back() の残件
- 観測: iOS・inapp-boost・戻るボタンの無い最初の画面(ホーム)で、左端のドラッグの試す高さが全部押せる行に掛かる形の `back()` が、真ん中の行を押して別の画面へ進んだ(DR-292 の元の観測)。今は真ん中で撃ち、注記 `back-crossed-tappables` を付ける
- 原因の観測: 材料不足 — 画面が戻る身振りを持つかは木に載らない。全幅の行が並ぶ戻れる画面(E2EY-CMP の反転チャット)と戻れない最初の画面を、木の形では見分けられない
- 直し方: 原因を測る — ブリッジが「この画面に戻る身振りがあるか」(ナビゲーションコントローラの深さ・interactive pop の有効)を申告できるかを測る。申告できれば最初の画面では撃たず、できなければ注記のまま(撃たない案へは戻さない)

### OI-663 M4Max の E2EX-CMP(iOS・inapp-boost)の検索バーで、`type(…, replace)` と `clearInput("#field_search")` が「消したのに "検索候補は次のとおりです"(12 文字)が残る」で赤(手元は緑)
- 状態: 再現済み
- 確認: efe36d5e7 + 12/08 の残件の直しの作業ツリー(2026-12-08)・観測は1回
- 属性: 要測定・低頻度
- 運用: 再実行で吸収 — 手元の同じプロファイルでは 4/4 緑
- 優先度: 低 — 赤になる側(誤った緑ではない)
- 費用: 重 — 見込み: M4Max で再現させ、欄の値の読み(in-app の木の value)を採ってから

出典: 2026-12-08 の回帰(`Scripts/regress.py --ios-xcuitest --negative`)
- 観測: M4Max・E2EX-CMP・ios-inapp-boost・`15_検索バー.swift` の S0030(`type("ap")` の置き換え)・S0040(`clearInput("#field_search")`)が各 1/1 で赤。S0030 は「clearInput reported success but the value remained: "検索候補は次のとおりです"」、S0040 は「The driver returned an error (422): could not empty the field (12 character(s) still there after 4 round(s))」。残った値の 12 文字は「検索候補は次のとおりです」の文字数と同じ。同じ作業ツリーの手元(M2Ultra)の同じプロファイルでは S0010〜S0040 が 2 回とも緑
- 原因の観測: 材料不足 — 欄の value に候補の見出しの文が載る仕組みは読んでいない。同じ回に in-app ブリッジの空の UITextView の value の読み(placeholder を value に入れない)を変えている(ブリッジ v340)ので、まずその変更の前後で M4Max で比べる
- 直し方: 原因を測る — M4Max で S0030 / S0040 を反復し、赤の回の木で `#field_search` の value と型(UITextView か)を採る。HEAD(v339)の対照も同じ機械で

## 要判断

(いまは無い)

## 木に材料なし

### OI-604 横向きの SwiftUI で、末尾まで送った一覧への `scrollToTop()` が ✅ だが一覧は先頭へ戻っていない(注記は「already at that edge」の可能性を言う)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 木に材料なし
- 運用: 要注意 — 注記つきの ✅。後の検証(`exist("#row_01")`)で赤になる。横向きでは SUT の配置で一覧が潰れる(下記)
- 優先度: 中 — 注記つきの誤った成功(横向きの潰れた一覧に限る)
- 費用: 重 — 見込み・不確か: scrollToTop の判定(端の注記つき成功が仕様)と探索の判定(どちらか分からないで赤)のどちらへ揃えるかの決めが要る

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の ilocal F8(-03・E2E-SwiftUI・スクロール画面 `#list_rows`・DSL・再現 2 回中 2 回)
- 観測: `tap("#nav_scroll")` → 縦で `scrollToTop()`(動かない = 先頭なので正しい)→ `scrollToBottom()` ✅ → `scrollToBottom()`(動かない = 末尾なので正しい)→ `rotateTo(.landscape)` → `scrollToTop()` ✅ + 注記 `the visible content did not move during 1 swipe(s) — the list was either already at that edge, or the swipes did not reach a scrolling list (pass scrollFrame: to aim at the list)` → `rotateTo(.portrait)` → `exist("#row_01")` ❌。失敗時の木(縦に戻した後): `#txt_scroll_top` = `top=row_33`・`#list_rows` の中は row_32〜row_40(末尾のまま)
- 原因の観測: 観測済み: 2 回目の run(横向きの `scrollToTop` の後に `exist("#row_01", scroll: .up)`)の失敗時の木は 874x402 に `#list_rows` が無く、row_33〜row_37 が見出し・カルーセル(`#carousel_tags` 78,218 718x56)・タブ(y 320)と重なる位置で木に居る = 横向きでは一覧が高さ 0 近くに潰れる(SUT の横向きの配置)。人も横向きでは一覧を送れない。探索は `nothing moved at all … the tool cannot tell which` と正直に失敗し、カルーセルを `scrollFrame` に案内する = 同じ事実(一覧が先頭でない: `top=row_33`)に対し `scrollToTop` と探索の判定が割れる。7069b8bbf の直しは「no swipe was sent」の文言だけで、今回は 1 本送っている
- 直し方: 選択肢 ①一覧が先頭でない事実があるのに ✅ にしない(払いが一覧に届かなかったなら失敗にする・一覧を推定して送る)②注記だけ直す(直前の `scrollToBottom` で端に着けた事実と「already at that edge」の可能性を並べない)
- 原因の再観測(2026-12-07・コード): ✅ の注記は `StepExecutor+DirectActions.swift` の端送りの終わり(`reachedEdge, sentSwipes > 0, !contentEverMoved`)が出す。端と確定した根拠は「署名の不変が `unchangedRoundsForEdge` 回続いた」だけで、木に一覧が居なければ(横向きで潰れた一覧は `#list_rows` ごと木に無い)払いが一覧に届かなかった事実と、既に先頭だった事実を見分ける材料が無い。見分けに使える物は ①端の申告(`DeclaredScrollEdge`・`scrollExtent`)= 一覧が木に居ないので無い ②別のステップ(前の `scrollToBottom`)の記憶 = 回転・遷移をまたぐと前提が崩れ、ステップ間の状態を判定に持ち込む形になる ③SUT の文字(`top=row_33`)= 特定アプリの形。どれも判定の根拠にできない。「木に容器が居ないときは失敗にする」へ倒すと、容器を申告しない構成(iOS の in-app の多くの一覧・既に先頭の一覧への `scrollToTop`)の正しい ✅ が赤になる(反例を同じ材料で見分けられない = MN-108)ので入れない
- 直し方の見直し: 選択肢 ①は材料が無く見送り(上)。材料の候補: ブリッジが「潰れた・高さ 0 の一覧」を申告する・端送りの前後で撮る絵の変化。注記は既に両方の可能性を並べており、この回の誤りは注記でなく ✅ の側
- 検証の所要(2026-12-07): コードの読み(判定の根拠の洗い出し)のみ 約 20 分・デバイス実行なし(材料が無いと判断して直さず)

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

### OI-504 RN の Android で、確認ダイアログ(戻るの横取り)を開いたままの背面のボタンへの tap、ドロワーの暗幕「Close drawer」への tap が ✅ のまま効かない
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 木に材料なし・据え置き
- 運用: 要注意 — 押した後に結果を確かめれば赤になる
- 優先度: 中 — 誤った緑
- 費用: 重 — 見込み: 手前の覆いが Android の木に出ず当たり判定も取れない。木の形から推す直しは規則で不可(据え置き済み)

出典: 探索 2026-12-03 の r3-alocal F2・F3
- 観測: ①E2EY-RN の Android の「戻るの横取り」で確認ダイアログを出したまま `tap("#btn_open_panel")` → ✅(注記なし)・効かない(DSL 1/1・MCP 1/1)。赤になる回の失敗文は「swallowed」とだけ言いダイアログを名指さない ②ドロワーを開いたまま `tap("Close drawer")` → ✅(注記なし)・閉じない。暗幕の中心はドロワーの面の下(adb で (640,1590) は開いたまま・(1150,1590) は閉じる)(DSL 1/1・MCP 3/3)
- 測定(12/03・1fea98020・emulator-5556・MCP): ①確認ダイアログを開いた木は、ダイアログの中の文字とボタン(`#txt_discard_title`・`#btn_discard`・`#btn_keep`)と背面の要素だけで、暗幕(SUT の `styles.overlay` = ラベルも testID も無い全面の View)とダイアログの白い枠は木に無い(別の窓でもない)。tap の注意点「Android でラベルも testID も無い自前の暗幕は見えない」の形そのもの ②ドロワーを開いた木(探索の r1 の生の木)は暗幕 `Close drawer`(z=28・0,324 1280x2532)と項目(z=32・x 48〜1032)だけで、ドロワーの面(ラベルの無い View)が無い。押した暗幕の中心 (640,1590) は項目のどれにも覆われず、面の下にある
- 原因(観測): どちらも手前の覆いがラベルの無い View で、Android のアクセシビリティの木に出ない。Android のブリッジはアプリの外から木を読むので、撃つ点の当たり判定も取れない。項目の列から面の広がりを補うのは、木の形から手前を推測する直し(fm-occlusion.md)なので入れない
- 方針: 据え置き。利用者向けには tap の注意点(ラベルの無い暗幕・面)で案内する。押した後に結果を確かめれば赤になり、失敗文は「swallowed」と言う
- 追記(探索 2026-12-04): (関連): 再発なし。r1-alocal の RN の Android A8 で確認ダイアログ(同じ窓の重ね描き)を出したまま `pressEnter` → 注記なしの ✅(木に焦点の欄(裏の `#field_title`)が残る・従来の ACTION_IME_ENTER の経路)・ダイアログは残り画面は変わらない(OI-504 ①の同型。押す相手が欄の Enter)。

### OI-422 隠れた上部バーのボタンへの `tap(scroll: .up)` が xcuitest モードで割れる(RN は送らずに断る・SwiftUI と CMP は押せないまま ✅ がある)
- 状態: 再現済み
- 確認: 5913887e4(2026-11-29)
- 属性: 木に材料なし
- 運用: 要注意 — xcuitest モードで、隠れたバーのボタンは先に上端まで送ってバーが出たことを確かめてから押す(SwiftUI 3/8・CMP 8/8 は ✅ で押せていない)。CMP は inapp-boost も 5/8 赤。既定の inapp-boost の RN・SwiftUI・Flutter は通る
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
- 費用: 重 — 見込み・不確か: 画素の材料は入り、12/5 に iOS 側の visibleFrame も入ったが、全体の回帰での誤検知確認が残る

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
- 運用: 要注意 — Compose Multiplatform(と SwiftUI・xcuitest モードの Flutter)では欄の値が変わる(hideKeyboard を繰り返すたびに改行が増える)。失敗文は「Enter の後に欄の値が変わった」と事実を言う。複数行の欄では hideKeyboard を使わず、アプリの閉じるボタンを押す。inapp-boost モードの Flutter は直した(下の「直した」)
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
- 検証の所要(11/26): 約6分
- 近縁(探索 2026-12-03(`_work/explore-20261203/findings-r<周>-<担当>.md`・版 fc21726d9)・r1-ilocal2・r3-ilocal2 F3): E2EX-CMP の iOS の1行の欄(`#field_second` が textView で出る)で `type` + `pressEnter()` の後の `hideKeyboard()` が「tapping (25, 462) above the keyboard did not close it, and then sent Enter …」で赤(1/1)。入力つきダイアログでも 8/8 赤で、Enter が欄に改行を入れて値を汚す。E2EX-Flutter の DSL と CMP の MCP では同じ背景のタップでダイアログごと閉じる(Flutter は後続の `tap("保存")` が 3/3 赤)
- 追記(探索 2026-12-04): 再発(探索 2026-12-04): r1-ilocal(E2E-Flutter の iOS の `#field_multiline` で type の後の `hideKeyboard()` が「tapping … above the keyboard did not close it, and then sent Enter … did not close it either」で赤・-01 1/1。E2E-iOS(SwiftUI)の `#field_multiline` で赤 + 「a newline was probably added」・-02 1/1。E2EY-CMP の A8 `#field_title` で同じ赤・-02 1/1 = 原形)・r1-phys(iPhone SE3 実機・xcuitest モードの E2E-iOS(SwiftUI)横向きで `type("#field_multiline","m1")` → `hideKeyboard()` が「tapping (125, 34) above the keyboard did not close it, and then sent Enter …」で赤・欄の値が "m1 " に変わった・1/1)。関連: 数字キーパッドの欄の Enter の直し(12/4)・入力バーの点の待ちの直し(12/4。入力バーが inputAccessoryView の画面の hideKeyboard)。
- 訂正(2026-12-04 の精査(コードの読み)): 上の「Compose / Flutter が申告するようになったら見直す」「材料なし」は Flutter では言い過ぎ — Flutter の受け口は `returnKeyType` を既に読んでいる(in-app)ので、Flutter の hideKeyboard の Enter を既定(↵)の欄では断る道がある。CMP は上の測定どおり「動作の無い1行」と複数行が同じ ↵ で分けられないが、コードのコメントと台帳が食い違っているので測り直す
- 測り直し(2026-12-05・手元 Sim iPhone 18 Pro・inapp-boost・in-app ブリッジの /pressEnter に一時的な記録を足して焦点の受け口の `returnKeyType` を読んだ。値は UIKit の enum の数値): E2E-Flutter は `#field_single`(TextInputAction.search)= 6(Search)・`#field_password`(動作の指定なし・1行。`FlutterSecureTextInputView`)= 9(Done)・`#field_multiline`(maxLines 3)= 0(Default)。Flutter SDK の EditableText は動作の指定が無いと1行 = `done`・複数行 = `newline` を選ぶ(editable_text.dart)= 1行で動作の無い欄は Default にならない。`#field_password` は pressEnter で閉じた・`#field_multiline` は pressEnter(XCUITest へ回る)で値が "m\n" になり閉じない。E2E-CMP は焦点の実体(first responder)が `OverlayInputView` だが、`isFirstResponder` の受け口は ComposeTextInputView で `UITextInputTraits` に適合し答える: `#field_single`(ImeAction.Search)= 6・`#field_password`(singleLine・動作なし)= 0・`#field_multiline` = 0。`#field_password` は pressEnter で閉じ、`#field_multiline` は改行が入って閉じない = **Compose は Default だけでは1行と複数行を分けられない**(11/16 の「特性を持たない」は first responder の方を見ていた)
- 直した(2026-12-05・Flutter だけ・inapp-boost モードだけ): in-app ブリッジの /pressEnter は焦点の Flutter の受け口のリターンキーが Default なら撃たずに理由 `return-key-inserts-line` の 409 で断る(`FTFocusedFlutterReturnKeyInsertsLine`・ブリッジ版 336)。ホストの pressEnter は従来どおり XCUITest の Enter へ回し(改行が入る = 人の Enter と同じ)、hideKeyboard だけは回さずに「Enter was not sent: the focused Flutter text field's return key is the default (↵), which inserts a new line in a multi-line field …」で失敗する(種別は付けない = 背景のタップは撃った。値が必ず変わるとは言わない)。XCUITest ブリッジの無い構成の pressEnter は「欄を叩け」でなく専用の文言で失敗する。E2E-Flutter の `#field_multiline` で値が "m" のまま失敗・`#field_password` は従来どおり Enter で閉じて ✅ を確かめた。xcuitest モード(in-app ブリッジが無い)は従来どおり。**現時点の制約(止めてしまう形)**: Flutter の1行の欄に `TextInputAction.newline` を明示した欄(Enter で閉じる)も Default なので断る(自前 SUT には無い)。受け口(FlutterTextInputView)の ivar・プロパティに複数行かを表すものは無く(Flutter.framework の otool -ov で確認。keyboardType は実測で全欄 0)、ブリッジから事実として読めない。`unspecified` / `none` の1行の欄も Default で断るが、こちらは Enter でも焦点を外さない(閉じない)ので値が変わるとは言えない
- 検証の所要(12/5): 測定(Flutter・CMP 各1回)と直した後の確かめ(Flutter 2回)で約25分
- 追記(2026-12-08・探索 r3 ilocal F2): 原形(E2EY-CMP の iOS の `#field_title`・inapp-boost・手元 -01〜-03・4/4)で、`type("#field_title", "x")` → `hideKeyboard()` ❌ の失敗文に「— the focused field's value changed after Enter …」が付かない(失敗時の要素一覧は `textView "タイトル" id=field_title value="x "` = 改行が入っている)= 運用の行の「失敗文は Enter の後に欄の値が変わったと事実を言う」は CMP では成り立たない。失敗の直後の in-app の `GET /snapshot` は keyboardFrame (0,573 402x301) なのに、どの要素にも `focused` が無い(`field_title` は `value: 'x\n'`)。`focusedValueChanged`(Sources/FTCore/StepExecutor+DirectActions.swift:1135-1136・1193-1201)は Enter の前の木の `focused == true` の要素を控えるので、控えが nil → 常に「変わっていない」。in-app の focused は `(node as? UIResponder)?.isFirstResponder`(InAppBridge/Sources/InAppSnapshot.swift:526)で、CMP の欄はアクセシビリティ要素なので立たない(11/25 の「CMP と Flutter の木は焦点を出さない」の再確認)。運用の行の言い方を CMP では値の変化を言えない形に直すか、Enter の前後で焦点の欄の代わりに同じ id の値を比べる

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

### OI-161 横向きの低い一覧で maxSwipes が足りない・Flutter のはみ出した欄の帯を押しても当たらない
- 状態: 再現済み
- 確認: コミット未記録(2026-11-03)
- 属性: 木に材料なし・低頻度・据え置き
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

### OI-156 iOS のテキストの可視性検証が、SwiftUI・CMP・Flutter のボタンは縁で切れていてもタブバーの下でも読まずに緑にする
- 状態: 再現済み
- 確認: 0a67f89b(2026-11-04)
- 属性: 木に材料なし
- 運用: 回避不可(見逃し) — SwiftUI・CMP・Flutter のボタンがタブバーの下・縁で切れていても、テキストの可視性検証は緑にする。押した後の結果を確かめれば、押せないことは赤にできる
- 優先度: 中 — ボタンの見えにくさの見逃し(回避不可)。押した後の確かめで補える
- 費用: 重 — 見込み: SwiftUI は描画層の測定が12/5に済んだが、DR-267 で近い案を外したばかり。CMP・Flutter も未

11/3 の7周目の探索(vis F2・F3)。Android と iOS の行(セル)は直した(`OcclusionEligibility.sameLabelTextDescendant` / `isLabelledRowWithoutText`)。UIKit と RN のボタンは、in-app ブリッジがタイトルとして描いている文字を申告する(`ElementInfo.drawnTitle`・iOS v308)ようにして直した(`OcclusionEligibility.drawsOwnTitle`)
- 残り: SwiftUI・CMP・Flutter のボタンは、描かれない説明文をラベルに持つアイコンのボタンと文字のボタンを木で見分ける材料が無い(描かれた文字を申告できない)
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

### OI-505 accessibility の文字サイズで、上の約 1/3 が見えている半分覆われた行を、CMP・Flutter の iOS が「覆われている」と断る
- 状態: 再現済み
- 確認: fc21726d9(2026-12-03)
- 属性: 木に材料なし・低頻度
- 運用: 回避可 — 見えている部分が大きくなるよう送ってから押す
- 優先度: 低 — 誤った赤(1回ずつ)
- 費用: 重 — 見込み: 12/5 に直せないと決定済み。塗り順が iOS の自前描画の木に載るまで待ち

出典: 探索 2026-12-03 の r2-ilocal2 F3
- 観測: E2EY-CMP・E2EY-Flutter の iOS の「半分覆われた行」で `setTextSize(.accessibility)` の後に `row_q_03`(上の約 24pt = 行の 1/3 が見えている)を「覆われている」と断る(各 1/1)。既定の文字サイズ・RN は通る
- 未観測: 断った判定(見えている部分の幅の下限か・覆いの枠か)
- 測定(2026-12-04・手元 iPhone 18 Pro(iOS 27.2)-06・inapp-boost・DSL): 既定の文字サイズでも CMP・Flutter の両方で `tap("#row_q_03")` が断る(各 2/2 = 既定 1・accessibility 1)。trace の `cover-drawn-check`: CMP `cover (16,394 370x48)`・Flutter `cover (16,398 370x40)`・どちらも `target (0,374 402x56)`・`lines 覆うボタン`・`reason cover-text-readable` = 撃つ前の文字の読み取りが行の中心に覆いの文字を読んで撃たずに断った。塗り順の無い木(自前描画の iOS)では「見えている部分を押す」が使えない(`coveredTouch` は `PaintOrder.isReal` の木だけ)ので、断るのは既知の制約どおり(docs/framework-differences.md FD-5.1 の「残っている制約」・E2EY の `63_半分覆われた行` の `@Draft`)。文字サイズで変わるのではなかった
- 次の一手: 自前描画の iOS の木に塗り順が載るまで据え置く。DR-235 の VM サービスの塗り順は Android だけで、Flutter の iOS の段2 は無い。**iOS へ広げる案(エンジンの `SemanticsObject.childrenInHitTestOrder` を in-app から読む = release でも効く)は 2026-12-05 にコストに見合わないとして見送った(ユーザー決定・DR-235)**。XCTest の押す点(`/hittable` の `hitPoint`)も CMP・Flutter は中心のままと実測済み(2026-12-04・E2EY A13)= 見えている部分を押す道は無い。in-app の axHit で確かめて押す案は DR-240(断る)を変えるのでユーザー判断
- 検証の所要(2026-12-04): 2 SUT × 2 シナリオのデバイス実行・約 2 分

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
- 原因(観測・コード): 寄せの分岐は発火する(`TapTargetGeometry.straddlingContainerEdge`・`TapTargetGeometry.swift:1414`。`straddleJump` = 52+12 = 64 > 床 60 → `StepExecutor+Actions.swift:880` 付近の `slowDrag(jump: 64)`。失敗した tap の actionMs 1241ms = 遅いドラッグ + 整定)。寄せの後に収まらなくても scrollTo は found で終え、緑の注記にも残らない。`straddleNote`「not fully inside — touched it where it is」は成功のときだけ載る(:1978)ので、失敗の文に寄せを撃った事実が出ず、続く PreTouch(`StepExecutor+PreTouch.swift:265`)のヒットテストの断りだけが出る
- 直す手: ①寄せを撃ったステップは失敗の文にも「寄せを撃った・収まらなかった」を事実として載せる(`straddleNote` を失敗の側へ渡す)②scrollTo が見切れの寄せの後も対象が容器の縁をはみ出したまま found で終えた回は注記を残す(合否は変えない = 新しい検知は警告から)
- 検証の所要: 項目ごとの時間は所見に無い(3周 × 約1時間の探索の中で測った)
- 直し(2026-11-29・未コミットの作業ツリー): 見切れの寄せの後も縁をはみ出していた回に、はみ出し量を scrollTo / tap(scroll:) の注記と、同じ対象への次の失敗文に載せる。単体テストと回帰(全マシン・xcuitest 込み)は緑。**この形のデバイスでの確かめはまだ**(確かめたら消す)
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
