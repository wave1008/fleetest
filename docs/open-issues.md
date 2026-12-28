# 残件(未解決の不具合の候補)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 未解決の不具合の候補(探索・回帰・負荷テスト・仕様監査で見つかり、まだ直していないもの) | 未解決の不具合の候補を探す/足す/直したら消すとき | 直した項目の経緯(→ コミット)・設計判断の根拠(→ [maintainer-notes/](maintainer-notes/README.md))・仕様監査で「欠陥ではなかった」と確かめた項目(→ MN-106) |

未解決の項目だけを置く。いまの項目の多くは探索の周回(20分・10/29 から。経緯は MN-107)と回帰で観測したもので、各項目に観測した日付・範囲・回数を書く。「状態」の「推測」は、症状の経路をコードから推して特定したもの(デバイスで再現していない)。

直したら項目を消す(経緯はコミットに残す)。低頻度で優先度が低く誤った緑の恐れが無いものは、直していなくても消す(出たら新しく起こす = DR-239)。検証・再現を試したら本文に `- 検証の所要(<日付>): <何をして>・<時間>` を書き、次の見積もりに使う(消す項目の所要は docs/verification/judgment.md の「残件の検証の所要(目安)」の節へ)。新しい残件は同じ形(見出しの ID と題・状態・確認・属性・運用・優先度の5行・本文)で足し、属性の節へ置く。
各項目は属性の次に `- 運用:` を置き、直らないまま運用で回避できるかを書く(**回避可** = 書き方・環境で避けられる / **再実行で吸収** = 低率の赤 / **要注意** = 誤った緑。押した後に結果を確かめるシナリオなら赤にできる / **回避不可** = 運用では避けられない / **合否に響かない** = 文言・注記・表示・時間の損だけ)。小項目ごとに違うときは番号ごとに書く。その次に `- 優先度:` を置く(**高** = 黙って合否を誤るか、普通の書き方で避けられない赤 / **中** = 誤った緑だが後続で赤になるか、避けるのに知識が要る / **低** = 回避可・再実行で吸収・合否に響かない・MCP や特定の機械だけ)。その次に `- 費用: 軽 | 重 — 見込みの根拠` を置く(**軽** = 目安として 1〜2時間・レビュー3回以内で終わる見込み。DR-268)。

**着手するかは優先度でなく、誤った緑かどうかと費用で決める(DR-268)**: 運用が「要注意」「回避不可(見逃し)」の項目は費用によらず直す(判定の材料が取れることを先に確かめる)。それ以外(回避可・再実行で吸収・合否に響かない)は軽ければ優先度が低でも直す。重いと見込んだものは、いきなり据え置きにせず先頭の属性を要測定にして置き、測った結果か直している途中で軽く収まらないと分かったら据え置きへ移す(見込みだけでは移さない)。作業中に目安を超えたら止めて報告する。測った記録は最終の結果と所要だけを本文に残し、版ごとの陽性対照のような途中の経緯はコミットに残す。

先頭の属性が「据え置き」の項目は [open-issues-deferred.md](open-issues-deferred.md)(理由が「材料が無い」のものは [open-issues-no-material.md](open-issues-no-material.md))に、「木に材料なし」「低頻度」「環境側」の項目は [open-issues-waiting.md](open-issues-waiting.md) に置く(大きさの上限 = docs/README.md「大きさ」。属性の表はこのファイルの表が4つのファイルの項目を数える)。

## 目次

- 属性ごとの一覧
- 着手可
- 要測定
- 要判断

先頭の属性が木に材料なし・低頻度・環境側の項目は [open-issues-waiting.md](open-issues-waiting.md) に置く。

## 属性ごとの一覧

各項目に当てはまる属性を**全部**付ける(`- 属性:` の行に `・` 区切り)。**先頭は次の一手を決める属性**で、項目はその節に置く。下の表には属性ごとに該当する項目を全部載せる(同じ項目が複数の行に出る)。**要測定**(症状は観測したが原因は推測のもの。次の一手は原因を測ること = 推測のまま直さない・MN-108。または赤になる側で費用を重いと見込んだもの = 軽く収まるかを測る・DR-268)は副属性(次の一手)の行だけに分けて載せ、**据え置き**も副属性(据え置きの理由と見直す条件)の行だけに分けて載せる。どちらも項目は2番目の属性に副属性を1つ付け、節の中の同じ名前の小見出し(`### 次の一手: …` / `### 据え置きの理由: …`)の下に置く。

| 属性 | 副属性 | 意味 | 件数 | 項目 |
|---|---|---|---|---|
| 着手可 |  | 原因を観測していて(MN-108)、次の手が決まっているもの | 4 | OI-978・OI-1005・OI-1007・OI-1008 |
| 要測定 | コードを読む | 判定のコードが未読。デバイスは要らない | 0 |  |
|  | デバイスで採る | 手順は再現済み。今の記録(木・trace)を採れば原因が分かる見込み | 8 | OI-378・OI-682・OI-692・OI-982・OI-1003・OI-1010・OI-1011・OI-1012 |
|  | 測る口を足す | 今の記録に原因の材料が残らない。先に記録の欄(ブリッジの申告を含む)を足す | 0 |  |
|  | 反例と見分ける | 原因はほぼ分かっている。直す条件が別の形と区別できるかを既存の画面の全数で確かめる(MN-108) | 3 | OI-1000・OI-1002・OI-1004 |
|  | 再現待ち | 手順では出ないか環境側。出た回を待つか soak で回す | 4 | OI-820・OI-988・OI-999・OI-1009 |
| 要判断 |  | 直し方の選択をユーザーが決めるもの | 0 |  |
| 木に材料なし |  | 木(スナップショット)に判定の材料が無く、ブリッジの申告など別の材料が要るもの | 29 | OI-156・OI-161・OI-163・OI-170・OI-200・OI-205・OI-211・OI-216・OI-238・OI-245・OI-279・OI-386・OI-387・OI-411・OI-422・OI-434・OI-445・OI-448・OI-504・OI-526・OI-552・OI-555・OI-558・OI-570・OI-604・OI-828・OI-853・OI-881・OI-945 |
| 低頻度 |  | たまにしか出ない(数十〜数百回に1回)か、しばらく再現していないもの。効果の判定や再現に多くの周回が要る | 19 | OI-146・OI-161・OI-163・OI-198・OI-325・OI-405・OI-406・OI-412・OI-413・OI-450・OI-483・OI-552・OI-730・OI-775・OI-820・OI-916・OI-940・OI-941・OI-947 |
| 環境側 |  | OS・Simulator・GPU・マシンの側が原因と測定で分かった部分があるもの。ツールは検知と回復まで | 9 | OI-184・OI-198・OI-235・OI-406・OI-413・OI-425・OI-450・OI-482・OI-564 |
| 据え置き | 方針で直さない | 挙動が意図どおりか、DR・ユーザーの決定で直さないと決めたもの。方針を変えるときに見直す | 20 | OI-140・OI-172・OI-182・OI-186・OI-193・OI-195・OI-197・OI-206・OI-224・OI-225・OI-291・OI-379・OI-474・OI-526・OI-676・OI-758・OI-775・OI-928・OI-930・OI-932 |
|  | 材料が無い | 木・ブリッジに判定の材料が無く、直すにはブリッジの申告・版上げ・新しい測り方が要るもの。材料が手に入ったら見直す | 54 | OI-58・OI-161・OI-170・OI-181・OI-200・OI-201・OI-205・OI-210・OI-211・OI-216・OI-238・OI-279・OI-298・OI-386・OI-411・OI-435・OI-445・OI-448・OI-481・OI-483・OI-484・OI-504・OI-552・OI-604・OI-609・OI-670・OI-671・OI-720・OI-723・OI-730・OI-773・OI-777・OI-788・OI-821・OI-822・OI-834・OI-839・OI-853・OI-855・OI-865・OI-879・OI-881・OI-916・OI-918・OI-922・OI-933・OI-934・OI-939・OI-940・OI-941・OI-943・OI-945・OI-946・OI-947 |
|  | OS や機械の側 | OS・Simulator・機械の側が原因で、ツールは検知と回復までのもの。OS・機械が変わったら見直す | 9 | OI-184・OI-198・OI-235・OI-255・OI-406・OI-425・OI-450・OI-482・OI-929 |
|  | 費用に見合わない | 直せるが、影響(文言・表示・時間の損・MCP だけ・既定でない経路)に対して重いもの。実害・利用者の実例が出たら見直す | 25 | OI-155・OI-168・OI-192・OI-194・OI-202・OI-204・OI-207・OI-209・OI-219・OI-253・OI-282・OI-564・OI-687・OI-907・OI-920・OI-926・OI-938・OI-942・OI-948・OI-950・OI-954・OI-956・OI-957・OI-958・OI-986 |
|  | アプリの作り | ツールの誤りではなく、アプリ・SUT の配置や部品の作りによるもの。SUT・部品を直すときに見直す | 4 | OI-427・OI-441・OI-466・OI-1006 |

低頻度の項目は、手順のシナリオが分かるものを `Scripts/soak.py` で空いた機械に回し続けて出た回を貯める(対象の表は `Scripts/soak-targets.json`・使い方は docs/verification/operations.md)。各ステップの判定の分かれ目は結果 JSON の `trace`(docs/results-json.md)に残る。

## 着手可

### OI-978 `swipePointToPoint` に固定の座標を書いた SUT のシナリオが、電話と大きさの違う機種で赤になりうる
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 回避可 — その機種で回さない
- 優先度: 低 — ツールは正しい
- 費用: 軽 — シナリオごとに座標を要素の枠から作る形へ直す

出典: 機種横断の探索(2026-12-25)。同じ探索の他の形(シートの払いの量・横長の画面の一覧・検証する文字の画面外・時計と重なるボタン・画像の照合の幅の注意)は 2026-12-26 に直した
- 次の一手: `.claude/rules/e2e-sut.md` の「解像度に依存しない形」に沿って、座標を `select(…)` の枠から求める

### OI-1005 キーボードを出したまま送る・寄せる経路のうち、指の始点がキーの上になりうるものが残っている
- 状態: 経路確定
- 確認: 61a8ace88(2026-12-27)
- 属性: 着手可
- 運用: 回避可 — 送る前に `hideKeyboard()` を呼ぶ
- 優先度: 低 — どれもキーボード表示中で、条件が重なったときだけ。多くは空振りして後段で回復する
- 費用: 軽 — 枠をキーボードの外へ収める式(`keyboardAvoidingViewport`)へ替える

出典: 3周目の変更のレビュー(2026-12-27・コードの読み。直す前の版でも同じ。デバイスでは未確認)
- ①逆走査(`reverseSweep` の枠): 上向きの探索で行を飛び越した回。始点が枠の下端側 = キーの上になり、動かないまま「見つからない」の赤になる
- ②端の確かめの短いドラッグ(`EdgeProbe`): 横向きか画面の下寄せの一覧の `scrollToTop()`
- ③`KeyboardGeometry.visibleDragArea`・④横の棚を窓へ入れる寄せ(`bringIntoView`): 横向きだけ。`ScrollGeometry.viewport` は、キーボードが画面の中心線をまたぐと画面全体を返す
- ⑤シートを広げるドラッグ(`SheetGeometry`): 名指しの枠・半開きのシートで、1度も動かなかった回だけ
- キーに触れて文字が入るかは確かめていない(通常の払いでは入った記録がある)
- 次の一手: ①から順に式を替え、横向きのキーボードの木で始点が帯の中に収まることを単体テストで確かめる

### OI-1007 WebView の中の横の棚で、半分以上隠れたカードを横へ探すと、カード全体を見せる前に「見つかった」で止まる
- 状態: 経路確定
- 確認: 528288e91(2026-12-28)
- 属性: 着手可
- 運用: 許容 — 続く `tap` は見えている部分に当たる。欠けた文字の `exist` は赤になりうる
- 優先度: 低 — 誤った ✅ にはならない
- 費用: 重 — 木に元の枠と見えている枠の両方を持たせる変更が要る

出典: 2026-12-28 のコードレビュー(E2EZ)。コードの経路で確認・デバイスでは未再現
- 仕組み: `WebViewDOM.javaScript` の `trimmed` は、中心が隠れた部品の枠を見えている部分へ詰める(撃つ点が枠の中心なので要る)。詰めた枠は棚の端に接するだけで、`isClippedByViewport` が見切れと読まない。縁の寄せは見えている幅が 44pt 未満のときだけ
- 例: 幅 402 の棚で x=320〜520 のカード → 320〜402 で届き、右側が欠けたまま `scrollTo(direction: .right)` が終わる。中心が見えている 300〜500 のカードは元の枠で届くので全体まで寄せる
- 次の一手: 詰めたことを要素に印として持たせ、横の探索の見切れの判定だけが読む

### OI-1008 Flutter の iOS の WebView で、押してから遅れて焦点が移る欄へ `type` すると、文字が入らず赤になる
- 状態: 再現済み
- 確認: 052eef68f(2026-12-28)
- 属性: 着手可
- 運用: 回避可 — 先に `tap` して焦点が移るのを待ってから `type` する
- 優先度: 低 — 赤になる側。押すとすぐ焦点が移る普通の欄では起きない
- 費用: 重 — ページの焦点を in-app ブリッジからホストへ渡す口が要る

出典: 2026-12-28 の E2EZ 全殻の回帰(E2EZ-Flutter・M4Max 2/2、M1Max 1/1、手元の M2Ultra 0/1)
- 原因の観測(`FT_BRIDGE_TRACE`): Flutter の WebView は XCUITest の座標タップの直後に ref なしの `/type` を送る。間に焦点の確かめが無く、焦点が移る 0.5 秒の間に打った文字が失われる(読み返しが 422 で断る)。in-app ブリッジが打つほかの殻は、ページに焦点を聞いてから打つ(`requirePageFocusMoved`)
- 前の欄の値は変わっていなかった(3回とも `ONSEN` のまま)。前の欄へ入る形は観測していない
- 次の一手: in-app ブリッジに「押した欄へ焦点が移ったか」を答える口(`markFocusTarget` / `focusMoved`)を足し、ホストが座標タップの前後で聞く

## 要測定

### 次の一手: コードを読む

(該当なし)

### 次の一手: デバイスで採る
### OI-692 Pixel 4a(実機・Android 13)の横向き(全画面の入力ビュー)で、パスワード欄へのセレクタなしの `type` が「no-input-focus: nothing has input focus … the IME window is in front」の 500 で赤(人はそのまま打てる)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 縦向きで打つ・Pixel 3a では通る・1行の欄(`#field_single`)は通る。横向きのパスワード欄に打つ書き方でだけ出る
- 優先度: 低 — 回避可・特定の機種の横向き。誤った失敗
- 費用: 重 — 見込み・不確か: ブリッジが secure 欄を全画面の入力ビューの間に焦点の節として見つけられない理由の測定(節の木を取る)が要る

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 phys F3
- 観測: Pixel 4a(14141JEC204922・Android 13・Gboard・2340x1080)・E2E-Android(View)のテキスト入力画面・横向き。DSL 4/4(run 20261208-201722Z-5e1940db の Phys9b_横.S0010 1/1・run 20261208-202224Z-7e2c9866 の Phys9b_横2.S0010〜S0030 3/3): `type("h1")`(セレクタなし・注記 `type-focus-not-reported` 付きで通り値も入る)→ `pressEnter()` → `tap("#field_password", scroll: .down)` ✅ → `type("p1")` ❌ 500「no-input-focus: nothing has input focus … the IME window is in front」。
  対照(run 20261208-202652Z-2edd0c83・1/1): キーボード無しから `rotateTo(.landscape)` → `tap("#field_password", scroll: .down)` → `type("p7")` も同じ 500 = pressEnter の前段は要らない。1行の欄 `#field_single` への同じ形のセレクタなし type は 5/5 通る。縦向きの同じ欄は通る(Phys9b_本筋.S0010 = `password=m9` ✅)
- trace(tap "#field_password"): `g01 read r0 top=none`(木が空)→ `g02 [swipe] swipe-up 1170,810>1170,248`(入力ビューが前面の画面の上)→ `g03 read r1 top=btn_back ids +14` → found `#field_password (180,714 2116x124)` で押下。type は `main.type 2196ms` の後に 500。失敗時の絵: Gboard の全画面の入力ビュー・入力行の placeholder「パスワード」・右に「NEXT」= 焦点はパスワード欄に移っている。失敗時の要素一覧は `screen: 2340x1080` だけ(空)
- 対照(別の端末・経路): Pixel 3a(Android 12)の DSL(run 20261208-203700Z-e728eacf)は同じ `tap("#field_password")` → `type("p7")` が type-focus-not-reported 付きで ✅(1/1)・MCP は `ft_tap` → `ft_type "k1"` が「Typed … no element reports input focus (… full-screen keyboard …)」で通る(1/1)= 割れているのは端末(4a・Android 13)の側で、DSL と MCP の差ではない。MCP の `ft_tap "#field_password"` は 3a で「A full-screen soft keyboard … hides the app's whole window from the tree」で撃たずに断り、DSL は払ってから押す
- 期待: 焦点が欄に移って全画面の入力ビューが出ているなら、セレクタなしの type は最初の type と同じく打てる(または注記付きで通る)。失敗文が「the window shrank … the field may have been squeezed out」と事実と違う説明をしない(窓は縮んでいない)。探索が木の空の画面で入力ビューの上を払わない
- 原因の観測: 一部 — 症状は trace・絵で観測済み。type が断った理由は `ACTION_SET_TEXT accepted 0 times`・`nothing was read back` の文言まで(焦点の節の木は取っていない)= 材料不足 / 12/15 に再現 2/2(Pixel 4a 実機・横向き・全画面キーボード)— パスワード欄だけ `500 no-input-focus … ACTION_SET_TEXT accepted 0 times`、同じ画面の単一行の欄は 200 で入った(木はどちらも空)。`dumpsys input_method` は `mServedView=…field_password`・入力接続は有効、`dumpsys accessibility` でアプリの窓が Active/Focused。ブリッジの `focusedEditable(root)` だけがパスワード欄で null を返す。単一行で通る理由は未特定。`pressImeEnter` には `liveConnectionOwnedBy` の救済があるが `type` には無い / Pixel 4a で 1/1 再現。logcat: root=FrameLayout children=3 findFocus(INPUT)=null focusedEditable=null。root は null でないが焦点の欄が無い。root が IME 側の窓の木である疑い(窓の種類は未採取)
- 直し方: 原因を測る — 4a の横向きで secure 欄に焦点があるときの accessibility の木(焦点の節)を取り、`no-input-focus` を返す条件を読む
- 関係: OI-378 の近縁(別の形)
- 次の一手: 焦点探しのログに root の窓の種類・package・子の class を足して採る
- 次の一手(2026-12-23): Emulator(Android 17)では再現しない(1/1)。Pixel 4a で1回再現し、logcat の「type: no focused field; root=…」を読む
- 追記(機種横断の探索 2026-12-25): 同じ 409 `no-input-focus` が Pixel 8 の Emulator(Android 14・横向き)の E2E-CMP で決定的に出る(9/9。縦向き 0/3・同じ台の View / RN / Flutter 0/11)。何も打っていない。`adb shell input text` は届く = 入力の接続は生きている。`setTextAppending` は焦点のある節だけを待ち、`pressImeEnter` にある入力の接続を見る救済(`liveConnectionOwnedBy`)を持たない

### OI-682 横向き・パスワード欄に焦点があるとき、キーボードの下の複数行の欄への `type` / `tap(…, scroll: .down)` が、探索の払い 1 本で欄をナビゲーションバーの下へ送り込み、「アプリの当たり判定が #BackButton に当たる」と断って赤(中心は BackButton の枠の外)
- 状態: 経路確定
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 縦向きは ✅。横向きでは素の `type`・単一行の欄・`scroll: .up` でも出た(下の追記)
- 優先度: 低 — 回避可。誤った失敗・事実と違う帰属(名指す相手が中心に無い)・従えない対処文
- 費用: 重 — 見込み・不確か: 名指しの直しは入れた(56187b308)が再現せず未確認。残りは払いの行き過ぎ

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 iultra F2
- 観測: M1Ultra iPhone 18 Pro(iOS 27.2)-02・-03・E2EX-iOS(SwiftUI)「入力の種類」・横向き・inapp-boost。パスワードに焦点・`scroll: .down` で 5/5(-02 で type 3 回・tap 1 回、-03 で type 1 回)。対照: 素の `type` 1/1 ✅・`scroll: .up` 1/1 ✅・焦点が数字の欄 1/1 ✅・姓の欄 1/1 ✅・縦向きのパスワード 1/1 ✅・対象が単一行の欄(`#field_bottom`・`#field_first`)の `scroll: .down` は各 1/1 ✅ = 横向き × パスワード欄の焦点 × 複数行の欄(textView)に限る。手順(run 20261208-191132Z-0a13cb59 ほか): `launchApp()` → `rotateTo(.landscape)` → `tap("#nav_inputs", scroll: .down)` → `type("#field_password", "abc")` → `type("#field_multiline", "a\nb", scroll: .down)` → `did not touch id=field_multiline: the app's hit test says a touch at its position lands on #BackButton, not on the target … Scrolling in the step's scroll: direction did not bring the target out.` / `If #BackButton is part of a sheet or panel, close or collapse it first; otherwise scroll the list until the target is clear of #BackButton`
- trace: `read r0 top=入力の種類@24` → `[swipe] swipe-up 437,282>437,101`(始点 y=282 はキーボードの枠の中)→ `read r1 top=txt_password_echo@8 … moved=5` → `scroll-search-end` `reason=found`・`elementFrame 84,44.7 706x64.3`・`swipes 1`。失敗時の木: `textView id=field_multiline (84,44 706x64)`・`navigationBar id=入力の種類 (0,24 874x54)`・`button "E2EX ホーム" id=BackButton (38,24 44x44)`。欄の y 78〜108 はバーの下に見えている(失敗時の絵でも下端が描かれている)。中心 (437,77) は BackButton の枠 (38,24 44x44) の外
- 払いの行き過ぎ: 払う前の木(MCP)は `#field_multiline (84,226 706x64)`・キーボード `(75,178 724x224)`・バーの下端 78 = 欄が丸ごと入る窓は y 78〜178 の 100pt(欄の高さ 64)。払い 1 本(437,282→437,101 = 181pt)で欄の上端は 226 → 44.7 へ約 181pt 動き、窓を通り越してバーの下へ入った(必要な移動は 48〜84pt)
- 期待: 払いで行き過ぎたなら戻す/見えている部分を押す(素の type はそれで ✅)。断るなら中心に居る相手(ナビゲーションバー)を言い、対処は「反対向き(`scroll: .up`)」を言う。「シートやパネルなら閉じよ」は BackButton に従えない
- 原因の観測: 観測済み(断りの経路まで)— `Sources/FTCore/StepExecutor+PreTouch.swift:529-538` の `/touchlands` の答えが中心 (437,77) で BackButton を返し、`touchLandsOnUnrelatedElement` がそれで断った(文言がこの分岐のもの)。払いの行き過ぎは観測済み。BackButton が答えられた理由は材料不足 / 12/15 に再現(E2EX-iOS・横向き・Simulator)— 欄の中心 (437,70.7) は navigationBar (0,24 874x54) の下。`/touchlands` は receiver=NavigationBarContentView・`lands=[9,8]`(BackButton・navigationBar)。BackButton の枠 (38,24 44x44) は中心を含まない。`InAppTouchLands.swift` の `hit === anchor || hit.isDescendant(of: anchor)` で、BackButton の `nearestView` がバー全体の NavigationBarContentView になり lands に入る。バーに覆われているという判断は正しく、名指しだけが誤り / 12/15 にブリッジで lands を「枠が中心を含む要素」に絞る直しを確かめた(E2EX-iOS・横向き・inapp-boost 3/3)— BackButton の名指しは消えたが、撃つ前に断っていた形が撃つ形に変わり、打鍵が `#field_bottom` に入って「another input field (#field_bottom) changed instead … not re-sent」の赤になった(断りの材料を削った = 悪化)。ブリッジの直しは外した / 12/15 に名指しの直し(ホストで lands のうち枠が中心を含む要素を名指す。断る判定は変えない)を入れて確かめたが 0/2 で再現せず(払いの始点が 437,163 で、断られず found で ✅)
- 直し方: 原因を測る — 払いの距離を窓の高さで抑える箇所(払いの行き過ぎ)。`/touchlands` の答えがバー全体を指す理由は 12/15 に観測済み(上)
- 関係: 1821e423e の直しの近傍(キーボード × 探索)。「nothing moved」の形は別件(直した)
- 追記(2026-12-09・探索 r2 imax): 別の形 — 焦点が下の欄(パスワード欄ではない)にあるときも出る。M1Max iPhone 18 Pro -02・E2EX-iOS・横向き・1/1: `type("#field_multiline", "p\nq", scroll: .up)` が「the app's hit test says a touch at its position lands on #BackButton」で赤(欄 (84,29 706x64) の中心は BackButton の枠 (16,62 44x44) の外)。「横向き × パスワード欄の焦点 × 複数行の欄」の限定は外れる(`scroll: .up` でも出た)。運用欄の回避は `scroll: .up` が今回の赤で崩れたので外した
- 追記(2026-12-10・探索 r1 iultra F1): 別の形 — 払いを経ない素の `type`・単一行の欄でも出る(OI-682 の「素の type は ✅・単一行の欄なら ✅」の限定が外れる)。M1Ultra iPhone 18 Pro(iOS 27.2)-01〜-03・E2EX-iOS「入力の種類」・横向き・inapp-boost: `type("#field_bottom", "zz", scroll: .down)`(キーボードが出たまま・一覧は下端へ)→ `exist("#field_auto")` ✅(注記なし)→ `type("#field_auto", "Ja")` ❌「did not touch id=field_auto: the app's hit test says a touch at its position lands on #BackButton …」6/6。`scroll: .up` を付けても 2/2 で同じ赤 +「The search never moved the content … (e.g. one scroll in the step's direction)」(対象が最初から木に居て探索が「見つかった」で即終わる = ツールがその向きに送っていないのに送れと言う)。`type("#field_first", "up", scroll: .up)` も 5/5 で同じ形(探索が欄をバーの下端ぎりぎりで止めた = 払いの行き過ぎと同じ)。失敗時の木 `textField id=field_auto (78,53 718x34)`・`navigationBar (0,24 874x54)`・`BackButton (38,24 44x44)` = 中心 (437,70) は BackButton の外。欄の下端 y 78〜87 は見えている(絵で確認)。xcuitest モードの同じ素の type は 3/3 で「another input field (#field_bottom) changed instead … not re-sent」で赤(焦点のある別の欄に "Ja" が入る副作用が残る)。原因の観測: 断りの経路(`touchLandsOnUnrelatedElement`)まで観測・`/touchlands` が BackButton を答える理由は材料不足(OI-682 と同じ)。`exist` と `type` で「見えている」の判断が割れる点も期待に足す
- 関係(2026-12-11・OI-777 の読み): 同じ根 — SwiftUI の木に z が無く、縁のバーの判定(`edgeBarCoveringCentre`)が飛んで found になる。断りが BackButton を名指す理由(`/touchlands`)は別件
- 次の一手: 断りが出た回に、名指しが navigationBar になっているかを見る
- 次の一手(2026-12-23): 名指しは直った(覆いを正しく言う)。欄がナビゲーションバーの下に入ったまま、素の `type` が断って赤になる形は残る(1/1)。欄を送り込んだ後に自分で引き出してから打つ形を検討する

### OI-378 Android の Emulator で、入力した欄を ACTION_SET_TEXT の後に見つけ直せず赤(文字は入っている)
- 状態: 再現済み
- 確認: ac3b32b62(2026-11-24)
- 属性: 要測定・デバイスで採る
- 運用: 再実行で吸収 — 手元の同じ OS の Emulator では緑。実機 Pixel 4a の横向きの CMP の形は毎回出るので当たらない(下の 12/07 の再発)
- 優先度: 低 — 1回・リモートの1台だけ
- 費用: 重 — 見込み: 1回・リモート1台のみ。測る口は148で入り、出るのを待つ

出典: シナリオ作成の評価 11回目(2026-11-24・`_work/scen-eval-20261124c/`。作成 53 セッション(完了前の `ft_start_run` を初めて許した回)・本番 147 回・延べ 467 本・緑 353。各セッションの所見は `ws/TestProjects/<proj>/EVAL_REPORT.md`・本番のログは `logs/run-*.log`)
- 直しの見込み(未測定): `setTextAppendingAt` / `setTextAppending` は最初の ACTION_SET_TEXT が受理されたノードを控えて以後はそのノードだけを読む・撃つ形にした(二重入力の予防が目的)。控えたノードを固定するので「見つけ直し」自体が要らなくなり、この症状も消える見込み。控えを取り直せない(refresh が false)まま期限が来たときだけ、従来の文言 + refindFacts で赤になる。測ってから消す
- 観測: s_contacts_and(M1Max の Pixel 10 Pro(Android 17) Emulator)の `type ".textField&&placeholder=名||.textField[3]" "タロウ"` が `cannot type into the field that was tapped (the field could not be found again after ACTION_SET_TEXT was accepted, 4000ms waited; read back "", refresh ok, ACTION_SET_TEXT accepted 2 times, the IME window is in front …)` で赤。失敗時の木では名の欄が `value="タロウ" ph="名"`、よみがなの欄にも `value="タロウ"`(入力で画面が変わった)。手元の同じ OS の Emulator は緑。作成者の「入力でプレースホルダが消えて指し直せない」は誤り(入力後の木にも `ph="名"` があり、見つけ直しはセレクタを使わない)
- 材料: 見つけ直しは `AndroidRunner/…/InputInjector.java` の `findEditable(root, shortId, x, y, bounds)`。id の無い欄はタップ座標で追う。どの候補を拾った(拾えなかった)かの記録は無い
- 次の一手: 見つけ直しの候補の数と座標を失敗文に残す口は足した(Android ブリッジ 148 の `refindFacts`)。次に出たとき「座標が外れたのか・欄が作り直されたのか」を分ける
- 処理(2026-11-24): 次の一手(見つけ直しの候補を注記に残す口)は Android のブリッジの変更なので、次の Android ブリッジの版上げで入れる(147 は要素の出どころの申告 = DR-230 だけで上げ、同乗させていない)
- 処理(2026-11-25・Android ブリッジ 148): 欄を1つも引けなかった周回にも、見つけ直しの候補の事実(findEditable が拾うもの)を失敗文に載せるようにした。次に出たら失敗文で「座標が外れたのか・欄が作り直されたのか」を分ける
- 照合(2026-11-25 夜・`fleetest/TestProjects` と `_work` の 11/24 以降の結果・ログを全数): 同じ文言は 11/24 の元の1回だけ(新しい発生なし)。Android ブリッジ 148 の材料(見つけ直しの候補の事実)は出たときに読む
- 2026-11-26(測る余地の見直し): 測る口は Android ブリッジ 148 で入っている。発生はリモートの1台で1回だけで、手元の同じ OS の Emulator は緑 = 出るのを待つ
- 再発(2026-12-10・探索 r1 aultra F5): Flutter・Emulator の形 — 横向きの E2EX-Flutter「入力の種類」で `type("#field_number", "5")` が「cannot type into the field that was tapped (the node could not be refreshed … the field is no longer in the tree while the keyboard is up … refind: 0 editable node(s) in the tree …)」500 で赤。M1Ultra Pixel 10 Pro(Android 17)-02・12回中1回(run 20261209-184148Z-943e94a3 の Aultra1_ProbeG.S0020)。同じ手順の -01・-03 は ✅、`type` → `hideKeyboard()` → `textIs` の9本は 9/9 ✅。原因の観測: 材料不足(失敗の時点の木で編集可能な節が 0)。12/07 phys F2 は CMP・実機の形
- 検証の所要(11/26): 台帳の読み 約3分
- 測定(2026-11-30・手元の Emulator emulator-5554・Android 17・連絡先の新規作成): 元の手 `type(".textField&&placeholder=名||.textField[3]", "タロウ")` と replace の2回を MCP で 3/3 緑(欄の値は打った文字・よみがなの欄は空のまま =
  元の観測の「よみがなの欄にも同じ文字が入る」画面の変化が手元の連絡先では起きない)。11/24 以降の結果・ログの全数に同じ文言は無い(今日の日付で当たったのは 11/8〜9 の記録の控えだけ)。測る口(Android ブリッジ 148 の見つけ直しの候補)は出たときに読む
- 検証の所要(11/30): 約10分
- 再発(2026-12-07・探索 phys F2): 探索 2026-12-07 の phys F2(Pixel 4a・実機・Android 13・Gboard・2340x1080)。E2E-CMP のテキスト入力画面を横向きにして `tap "#field_single"; type "#field_single" "rN"` が 6/6 で約 6 秒後に 500 の赤(「cannot type into the field that was tapped (the node could not be refreshed … no read after ACTION_SET_TEXT was accepted … ACTION_SET_TEXT accepted 1 time, the IME window is in front; the field is no longer in the tree while the keyboard is up (it may have been pushed below the keyboard …); refind: 1 editable node(s) in the tree, 0 with id field_single, tap point (1238,758), nearest editable bounds [180,388][2296,407] …, findEditable now picks none; whether the text reached the field is unknown」)。直後の `ft_hide_keyboard` で `#txt_echo_single` が `single=rN`(6 回中 5 回で読み、5/5 とも入っている)。キーボードは全画面でない(`mInFullscreenMode=false`)。同じ手順で View・RN・Flutter の Android(同じ 4a・横向き)は「closed the keyboard (back key)」で ✅・12/06 の縦向きの CMP も ✅・Pixel 3a(Android 12)の CMP の横向きも ✅(3/3)= 4a の横向きの CMP だけで 100%(6/6)。キーボードが出た後の木では `#field_single` が消え、編集可能な節は `#field_multiline`(高さ 19px に潰れた)1 つだけ = 欄がキーボードの下へ押しやられて木から外れ、見つけ直し(`findEditable`)が拾えない。なぜ CMP だけ外れるかは材料不足。「見つけ直しの候補の事実」(Android ブリッジ 148 の材料)がここで出ている。期待は、文字が入った欄を読み返せないだけなら、閉じてから読み返す(他の SUT の type と同じく「キーボードを閉じた」で ✅)か、6 秒待って 500 にしない。OI-378 の運用「再実行で吸収」は実機・横向きの形では当たらない(決定的)・優先度の見直しを検討する。DSL の同じ手のシナリオは未実施(MCP の ft_batch のみ)。
- 追記(2026-12-13・探索 r1 aultra F2): Flutter・Emulator の形の再発と、**打鍵は届いていた**材料 — M1Ultra Pixel 10 Pro(Android 17)-01・E2EX-Flutter「入力の種類」・横向き・5 回中 2 回: `type("#field_first","ab")` → `rotateTo(.landscape)` → `type("#field_bottom","xyz", scroll: .down)` → `hideKeyboard()` → `select("#field_first", scroll: .up)`(found・欄の上端 = 容器の上端)→ `type("#field_first","c")` が 500「cannot type into the field that was tapped (the node could not be refreshed, so reading it would return stale text, 4000ms waited; read back "ab", refresh failed, ACTION_SET_TEXT accepted 4 times, the IME window is in front; …) refind: 0 editable node(s) in the tree …」(run 20261212-180939Z-a11d4e58 ほか1回)。赤の直後の `ft_hide_keyboard` → `ft_snapshot` で `#field_first` の `value="abc"` = "c" は入っていた(届いた打鍵を「分からない」として赤)。View・CMP の同じ手順は ✅(各 1/1)。なぜ5回中2回だけ節の引き直しに失敗するかは材料不足
- 再発(2026-12-23 の探索・版 3437e6700): 実機の形は DSL でも出る。Pixel 4a・E2E-CMP・横向きで、入力済みの欄への2回目の `type` が 500 で赤 2/2。Pixel 3a は 1/1 で緑
- 次の一手(2026-12-23): 元の形(連絡先)の再発は 0。12/18 の E2EX-Flutter の時刻ピッカーは id の無い欄がキーボードで 468px 動いて見失った形で、同じ日の直し(押す前に引いた欄を控える)で消えるかを見る
- 追記(機種横断の探索 2026-12-25): Pixel 8 の Emulator(Android 14・ジェスチャナビ)の横向きの E2E-CMP でも、文字は入っているのに `type` が 500 で赤 4/11。3ボタンの横向き・縦向き・同じ台の RN / Flutter / View は 0/3 ずつ。実機だけの形ではない。キーボードが出ると木から欄が消え、読み返しが取り直せない
- 再発(2026-12-25 の回帰・M1Max・Pixel 10 Pro(Android 17)-04・E2EX-Flutter `時刻ピッカーで時刻を確定できること.S0030`・run 20261225-134853Z-debc2388): `type(".textField[1]", "14")` が 500(`target node not found`・`ACTION_SET_TEXT accepted 0 times`・`refind: 0 editable node(s)`・tap point (436,1410))。**失敗時の画面は `time=cancel` でダイアログが閉じていた** = 入れた欄を見失ったのではなく、入力の前にダイアログが取り消された別の形。同じマシンでの単独の回し直しは 6/6 で緑。何がダイアログを閉じたか(欄を押した指がキーボードで動いた後のダイアログの外・Cancel に当たったのか)は材料不足。次に出たら、押す直前と直後の木でダイアログの枠と押した点を比べる

### OI-1003 WebView の中の、touchmove で自前にスクロールする一覧で、端送りが動かないまま「端」と答えうる
- 状態: 推測
- 確認: 61a8ace88(2026-12-27)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — `scrollToTop()` / `scrollToBottom()` が ✅ のまま動いていない。送った先の要素を `exist` で確かめれば赤になる
- 優先度: 中 — 後続の検証で赤になる。一覧を JavaScript で動かすページだけ
- 費用: 軽 — 1画面を足して両 OS で確かめる

出典: 3周目の変更のレビュー(2026-12-27・コードの読み。直す前の版でも同じ。デバイスでは未確認)
- 推測の経路: iOS の in-app の WKWebView は、DOM に動かせる領域が無ければ端と答える。Android のアプリ内の WebView は、ページか別の枠に余地があってそれが端に居る回に端と答える。`transform` で動かす一覧は動かせる領域に数えない(Android の Chrome は、画面の外にはみ出す要素があれば答えずに払う形にした)
- 次の一手: SUT の WebView に `transform` で動く一覧と少し余地のあるページを置き、両 OS で `scrollToBottom()` を打つ

### OI-982 iPad で複数行の欄へ打ち足すと、以後の数字の欄がテンキーの吹き出しになり、閉じるまで画面の要素を読めない(xcuitest・MCP)
- 状態: 再現済み
- 確認: 31a27d9cb(2026-12-26)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 検証は `hideKeyboard()` で閉じれば読める。数字の欄への `type` の赤は、シミュレータを起動し直せば直る。inapp-boost モードではほぼ起きない(吹き出しは出るが、裏の要素を読める。XCUITest の木でしか読めない容器の中は、検証と `select` は理由つきの赤、`tap`・`type` は「容器に中身が無い」とだけ言う赤。`ifCanSelect` はこの照会をせず、容器の中が空のときと同じく不成立になる)
- 優先度: 低 — 誤った緑は 2026-12-26 に塞いだ。残りは赤で、理由と対処を言う
- 費用: 重 — カーソルを末尾へ送る別の手段が見つかっていない

出典: 機種横断の探索(2026-12-25)と、その確認(2026-12-26。手元の iPad Pro 11 (M5) と iPad Air 11 (M4)・iOS 27.3)
- 原因の観測: ランナーがカーソルを末尾へ送る `typeKey`(⌘+↓)を1回送ると、iPadOS はハードウェアキーボードを使っていると見なし、以後の数字の欄がテンキーの吹き出しになる。吹き出しの間、XCUITest の木は `UIKeyboardLayoutStar Preview` の1要素だけになる。キーを送らない版では出ない(消去の4形で 0/4)。⌘ を外した ↓・End でも出る
- 状態は OS の再起動まで続き、別のアプリ・後のシナリオにも残る。戻らなかった操作: キーボードの設定の書き直し、`kbd` と `InputUI` の起動し直し、画面のキーへの接触、`GSEventSetHardwareKeyboardAttached(false)`
- 直した分(2026-12-26・ブリッジ v394): ①`clearInput` と `type` の置き換えは、iPad ではキーなしで消し、一部だけ消え残ったときにだけ送る(`CursorKeyPolicy`)②吹き出しだけの木では「無い」を結論せず、`notExist`・`countIs`・`ifCanSelect`・`select`(`scroll:` 付きを含む)は理由つきで失敗する(直す前は、見えている要素への `notExist` が 3/3 で緑)③`keyboardIsNotShown` は「出ている」と読み、`hideKeyboard()` は吹き出しの外を叩いて閉じる(`KeypadPopover`)
- 残り: 値のある複数行の欄への打ち足し(`replace: false`)と、長い複数行の消え残りには、いまもキーが要る。`type` の読み返しの打ち直し(打つ前に空と読めた欄に前の中身が残っていた・複数行の欄で途中の文字が落ちた)も機種を見ずに送る = 1行の欄でもまれに切り替わる(コードで確認・観測なし)。焦点の戻った複数行の欄で、カーソルが先頭にあり右端も押せないときは、iPad の `clearInput` はキーを送らず赤になりうる(推測)。`typeText` で送る ↓・End ではカーソルが動かない。吹き出しの間の `type` は「欄が見つからない」で赤のまま(吹き出しを名指しする)。`findImage` は吹き出しだけの木でも空の要素を返して通る(要素 0 個の木と同じ、以前からの作り。コードで確認・観測なし)
- 次の一手: キーを使わずに末尾へ送る手段(欄の右下を叩く等)を、長文でスクロールした欄と Compose で測る
- 検証の所要(2026-12-26): 原因の切り分けと直しの確認・約 1.5 時間

### OI-1010 Compose の iOS(xcuitest モード)で、`hideKeyboard()` が Enter で閉じた後の、欄を指定しない `type(…, replace: false)` が文字を入れられず赤になる
- 状態: 再現済み
- 確認: 88f647f4e(2026-12-28)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 続きの文字は `hideKeyboard()` の前に入力する
- 優先度: 低 — 赤になる側。inapp-boost モードと Flutter・SwiftUI では起きない
- 費用: 軽 — 手順は決まっていて、E2EY-CMP の「桁ごとの入力欄」で毎回出る

出典: 2026-12-28 の「桁ごとの入力欄」(A18)のシナリオ作り
- 観測: 手元の Simulator(iPhone 18 Pro・iOS 27.3)で `tap("#field_digit_4")` → `type("1")` → `hideKeyboard()`(「closed the keyboard: … so sent Enter」の注記)→ `type("2", replace: false)` が
  `the field did not change after re-sending the missing text (2 round(s) of keystrokes left 1 character(s) against the expected 2)` の 422 で赤(2/2。88f647f4e でも同じ)。MCP は Enter を送らず、キーボードが閉じないままなので起きない
- 次の一手: Enter で閉じた直後の木で、焦点の申告とキーボードの矩形を採る(Compose が焦点を残したまま受け口だけ閉じ、欄を押し直してもキーボードが出ないのかを見る)
- 検証の所要(2026-12-28): 直し前の版との比べ・15分

### OI-1011 打つと整形して次の欄へ進む画面で、消去を省いた回の安全網が、進んだ先の欄を消しうる
- 状態: 経路確定
- 確認: 88f647f4e(2026-12-28)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 欄ごとに欄を指定して入力する
- 優先度: 低 — 整形・自動で進む・空の欄への `replace: true` が重なったときだけ。デバイスでは観測していない
- 費用: 軽 — 消す相手を、読み返した欄の ref にする(救済の経路の `clearAgain` と同じ形)

出典: 2026-12-28 の桁ごとの入力欄の直しのレビュー(コードの読み)
- 観測: `StepExecutor+DirectActions.swift` の欄を指定しない type の `clearAgain` は `performClearInputFocused`(焦点の欄を消す)。読み返しは打った欄を見て「余分な中身」と判定するので、
  `555` が `555-` に整形されて焦点が次の欄へ進んでいると、消す相手が次の欄になる。打った欄には続けて打ち足され、`555-555` のまま成功になりうる
- 起きるのは、進んだ先に従った後の2欄目以降の type と、同じ欄へ1度打って `clearInput()` で空にしてから打つ回。`tap` の直後の1回目は、押した欄を名指して消すので起きない
- 次の一手: 3桁で整形して次の欄へ進む画面を E2EY に置き、`fastReplace` の有効な構成で、2欄目以降の入力で起きるかを見てから、`clearAgain` を ref で消す形にする

### OI-1012 MCP で、WebView の入力欄を `ft_tap` した直後の欄を指定しない `ft_type` が、参照が古いという断りで失敗する回がある
- 状態: 再現済み
- 確認: 88f647f4e(2026-12-28)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 失敗が返り、文字は送られていない。もう一度 `ft_type` を呼ぶ
- 優先度: 低 — MCP だけ。失敗は明示される
- 費用: 軽 — 手順は決まっていて、数回に1回出る

出典: 2026-12-28 の桁ごとの入力欄の直しで、Web の欄への続けた入力を確かめた回
- 観測: 手元の Simulator(iPhone 18 Pro・iOS 27.3・xcuitest)の E2E-iOS の WebView 画面で、起動 → `ft_tap`(WebView 入力)→ `ft_type "a"` が `The driver refused to act on a stale reference; nothing was sent. … reference [8] no longer points at the element` で失敗(3/16。直しを入れた版でも 2/8)
- 次の一手: 失敗した回の ref 8 が何の要素か(消去の相手か、打つ相手か)と、その前後の木を採る。キーボードが出てページが動く途中の木から ref を引いたのかを見る

### 次の一手: 反例と見分ける

### OI-1002 Android の Chrome の短いページで、上向きの探索・`scrollUp()` がページを引っ張って再読み込みする
- 状態: 経路確定
- 確認: 61a8ace88(2026-12-27)
- 属性: 要測定・反例と見分ける
- 運用: 回避可 — 先頭へ戻すのは `scrollToTop()`(引っ張らない)。先頭にいるページで上へ送らない
- 優先度: 中 — 入力や押した結果が再読み込みで消えるが、後の検証で赤になる
- 費用: 軽 — `scrollToTop` の「動く物が無い」の答えを、払いの前にも聞く

出典: 3周目の変更のレビュー(2026-12-27・コードの読み。直す前の版でも同じ)
- 原因: ページの中を払う直し(`WebPageTopSwipe`)が効くのは、ページ内に送れる領域がちょうど1つある形だけ。領域が無いページでは全画面の軌跡のまま払い、先頭のページを引っ張る
- 次の一手: 引っ張って更新することが目的の `scrollUp()` / `swipe` と見分けられるかを決めてから、探索(`scrollTo`)の払いだけに絞って確かめる

### OI-1004 Android の Chrome で、中を読めない部品(閉じた shadow DOM)の中の一覧を途中まで送った後、`scrollToTop()` が動かないまま ✅ になる
- 状態: 経路確定
- 確認: 61a8ace88(2026-12-27)
- 属性: 要測定・反例と見分ける
- 運用: 要注意 — 先頭の要素を `exist` で確かめれば赤になる
- 優先度: 低 — 閉じた shadow DOM が本体の一覧を持つページは珍しい
- 費用: 軽 — 直す条件が決まれば `edgeJavaScript` の1箇所

出典: 3周目の変更のレビュー(2026-12-27・headless Chrome で本番の JS を実行して再現。デバイスでは未確認)
- 残っている形: 閉じた shadow を `<div>` 等のハイフンの無いタグが持つ / `<slot>` で外から入れた中身が描かれている。独自要素で中身が何も描かれていない形は、読めないと見分けて通常の払いに任せる(2026-12-27)
- 原因: ページの JavaScript から閉じた shadow の有無は読めず、上の2つは普通の空の `div`・普通の独自要素と同じに見える。「読めないかもしれない」を広く取ると、先頭のページを引っ張って再読み込みする
- 次の一手: CDP の `DOM.describeNode`(`pierce`)で閉じた shadow の有無を読めるかを確かめる

### OI-1000 Android のブラウザで、枠の中に先に書かれた固定の背景画像を、後ろの部品の「覆い」と読む
- 状態: 経路確定
- 確認: 61a8ace88(2026-12-27)
- 属性: 要測定・反例と見分ける
- 運用: 合否に響かない — 出るのは「覆われている」の注記。ブラウザの描画方式が標準と判った回だけ、同名の候補への付け替えに届きうる(未確認)
- 優先度: 低 — 固定の背景と、位置指定を持つ部品が重なる形だけ
- 費用: 重 — 並びの順と塗り順を分けて持たせるので、`PaintOrder` の読み手をすべて見直す

出典: 3周目の変更のレビュー(2026-12-27・コードと headless Chrome での JS の実行。デバイスでは未確認)
- 形: 送れる枠の中に `<img style="position:fixed">` があり、その後ろに `position:relative` のボタンがある。描画はボタンが手前だが、`WebViewDOM.nested` は枠に属さない要素を枠の中身の後ろへ並べ、DOM の要素は z を持たないので、画像が手前と読まれる
- 同じ根: 枠の外で先に書かれた popover が、後ろに書かれた要素より奥と読まれる(以前からの挙動)
- 反例: 固定のバーを先に書いた形(後ろの中身は位置指定なし)は今の並びが正しい。文書の順へ戻すとこちらが誤る
- 次の一手: 実際のページで注記が出たら、JS で位置指定と z-index を読んで塗り順を別に持たせる

### 次の一手: 測る口を足す

(該当なし)

### 次の一手: 再現待ち
### OI-820 ワーカーの起こし直し → 再キューで回し直したシナリオが横向きへ回して緑で終わると、端末は横向きのまま run が終わり、次の run の回転を書いていないシナリオが横向きで始まって赤になる
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 要測定・再現待ち・低頻度
- 運用: 回避可 — シナリオの先頭で `rotateTo(.portrait)` を書く。書かないと次の run の無関係なシナリオが赤(注記 `landscape-without-rotate` で気づける)
- 優先度: 中 — 誤った赤(避けるのに知識が要る)
- 費用: 軽 — 見込み・不確か: 起こし直した後のドライバが「元の向き」の控えを持たないのか、シナリオ前の復元の要求の消費かを読んで1箇所

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r4 ilocal F2
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01・E2E-iOS・inapp-boost・2/2(run a5422070・e7818184): 2本のシナリオ(どちらも `rotateTo(.landscape)` → `wait(15)`)の2本目の wait 中に自分の XCUITest ブリッジを `bridge down --port … --force` → `home ❌ … the XCUITest runner most likely stopped` +「⚠️ failed to restore original orientation」→ 起こし直し → 再キューの前に「🧹 … rotated it back to portrait before this scenario」→ 回し直しの2本目が `rotateTo landscape` を含めて ✅ → run の後の `ft_snapshot` は `874x402 pt`。次の run(4912ab51)の `scrollTo("#row_40")` が「nothing moved … the screen was in landscape and this scenario never rotated it」で赤。対照: 起こし直しの無い run(763f2217)の後は 402x874 に戻る(1/1)
- 原因の観測: 材料不足(症状は木の寸法と注記まで)。入口は `Sources/FTCore/OrientationRestoreRequests.swift`・`Sources/FTBridgeClient/BridgeClient+Gestures.swift` の `originalOrientation` / 12/15 に単純な形(`rotateTo(.landscape)` → `home()`・再キュー無し・inapp-boost)は 1/1 で縦に戻り、「orientation restore skipped」の行も出なかった。in-app ブリッジが撃たずに復元を飛ばした回に1行出す口(`HybridFallbackDriver`)を足した
- 次の一手: ワーカーの起こし直し → 再キューで回し直した回に、その行と終わった後の向きを採る
- 観測(2026-12-13・要測定の周・コードと結果 JSON): 回し直したシナリオの結果 JSON は passed・`orientationRestoreFailure` なし(復元は成功と読める)のに端末は横のまま。回し直したシナリオ自身が `rotateTo(.landscape)` → `home` → `launchApp` と並ぶので、原因が「起こし直し → 再キュー」か「この並び」かが分かれていない
- 次の一手(更新): 起こし直しなしで同じ並びを1本回して終了後の向きを採る。シナリオ終端の復元(`ScenarioRunnerMain.swift:851` 付近)に、成功時も控え・撃った向き・復元後の向きを残す欄を足す
- 次の一手(2026-12-23): `rotateTo(.landscape) → home → launchApp → 終了` だけでは再現しない(1/1・終了後は縦)。起こし直しと再キューが絡んだ回を待つ

### OI-999 Flutter(iOS・inapp-boost)で、パスワード欄への `type` の間に、先に入れた別の欄の値が消えて ✅ になる
- 状態: 推測
- 確認: e3c79260c(2026-12-26)
- 属性: 要測定・再現待ち
- 運用: 要注意 — `type` は注記つきの ✅。後で前の欄の値を確かめれば赤になる
- 優先度: 高 — 指定していない欄の中身を消す
- 費用: 重 — 1/138 の頻度。消す直前の焦点とキーの宛先を記録に残す口が先に要る

出典: 2026-12-26 の回帰(版 397・M4Max の iPhone 18 Pro(iOS 27.3)-01・E2E-Flutter「テキスト入力」S0010・run 20261226-112653Z-9cfe1c68)
- 観測(1回。上の版に2周目の未コミットの変更を加えた中身): `type("#field_single", "hello123")` は echo まで緑。続く `tap("#field_password")` → `select("#field_password").type("secret42")` の後、画面は `single=`・`len=0`・`password=secret42`。送信ボタンは効いていて `submitted=` になり、scene 5 の `textIs` が赤。`type` の所要は 3.3 秒(うち待ち 1.5 秒)で、消去は XCUITest へ回っている(Flutter の in-app は欄を消せない)。その回の M4Max はスワップ 12 GB・メモリの逼迫あり
- 頻度: このシナリオの inapp-boost の記録 128 回で初。同じ M4Max の2台で回し直して 0/10
- 原因の観測: 未観測。推測 = 空と読めた欄にも削除キーを固定の本数だけ送ると、木の焦点がパスワード欄へ移っても Flutter の入力の受け口がまだ前の欄のとき、削除が前の欄へ届く。この推測の経路は塞いだ(2026-12-26・`BlindDeletePolicy.isKnownEmpty` = 空と読めた伏せ字の欄へ当て推量の削除キーを送らない)が、この頻度では効いたかを確かめられない
- 次の一手: `type` の間に別の欄が空になった回は、注記 `other-field-emptied` と trace(消去の後か打鍵の後か・焦点の欄)を残すようにした(2026-12-26)。出た回でそれを読む。しばらく出なければ消す
- 検証の所要(2026-12-26): 記録の読みと M4Max での反復 5 回・約 12 分

### OI-988 機種横断の run で1回だけ出た赤(未仕分け)
- 状態: 推測
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・再現待ち
- 運用: 再実行で吸収 — 各1回
- 優先度: 低 — 再現していない
- 費用: 重 — 出た回の材料が無い

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- ①E2EX-CMP「検索バー」S0040(iPad Air 13・422) ②E2EX-RN「ピンチ」S0010(Pixel 3・リセットの tap が効かない) ③E2EX-RN「入力の種類」S0050(iPad mini の横向き)・S0060(Pixel 3 の横向き・全画面入力で木が0要素) ④E2EX-CMP「ボトムシート」S0030(Pixel 3) ⑤E2E-Android「スクロール」S0010 の `exist "#row_01"` ⑥E2EX-CMP「入力の種類」の `type '#field_bottom'`(Pixel 9 Pro Fold・1/5) ⑦E2EX-iOS「メニュー」S0020(iPad Air 13 / mini の inapp-boost。iPad Pro 13 の xcuitest は 3/3 緑)
- 次の一手: 同じ機種で3回ずつ回し直し、出たものだけ項目を分ける

### OI-1009 iOS の Web の日付欄が開くカレンダーで、翌月へ移った直後に日を押すと、押したことになったまま選ばれない
- 状態: 推測
- 確認: 47a786069(2026-12-28)
- 属性: 要測定・再現待ち
- 運用: 回避可 — 翌月のボタンの後に `waitForSettle()` を置く・入った日付を検証する
- 優先度: 中 — 日付を検証しないシナリオでは、違う日付のまま緑になる
- 費用: 重 — 原因を観測していない(ツールの不具合か OS の部品の動きかも未切り分け)

出典: 2026-12-28 の初見のエージェントの評価(E2EZ-iOS・inapp-boost・手元のシミュレータ)。`tap "* 15"` は ✅、続く `Done` で当日が入った 1/1。`waitForSettle()` を挟んだ後は 10/10 で選ばれた
- 観測: そのタップの注記は `pixel prints before=… after=… one-frame-later=… (same as before)` = 押した直後の画素は変わっていない。月が替わる動きの途中だったかは見ていない
- 次の一手: カレンダーは OS のネイティブの部品(ページの外)。翌月のボタンの直後の木と画面を連写し、日のマスが押せる状態になる時刻と撃った時刻を比べる

## 要判断

(該当なし)
