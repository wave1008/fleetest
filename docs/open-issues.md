# 残件(未解決の不具合の候補)

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 台帳 | 未解決の不具合の候補(探索・回帰・負荷テスト・仕様監査で見つかり、まだ直していないもの) | 未解決の不具合の候補を探す/足す/直したら消すとき | 直した項目の経緯(→ コミット)・設計判断の根拠(→ [maintainer-notes/](maintainer-notes/README.md))・仕様監査で「欠陥ではなかった」と確かめた項目(→ MN-106) |

未解決の項目だけを置く。いまの項目の多くは探索の周回(20分・10/29 から。経緯は MN-107)と回帰で観測したもので、各項目に観測した日付・範囲・回数を書く。「状態」の「推測」は、症状の経路をコードから推して特定したもの(デバイスで再現していない)。

直したら項目を消す(経緯はコミットに残す)。低頻度で優先度が低く誤った緑の恐れが無いものは、直していなくても消す(出たら新しく起こす = DR-239)。検証・再現を試したら本文に `- 検証の所要(<日付>): <何をして>・<時間>` を書き、次の見積もりに使う(消す項目の所要は docs/verification/judgment.md の「残件の検証の所要(目安)」の節へ)。新しい残件は同じ形(見出しの ID と題・状態・確認・属性・運用・優先度の5行・本文)で足し、属性の節へ置く。
各項目は属性の次に `- 運用:` を置き、直らないまま運用で回避できるかを書く(**回避可** = 書き方・環境で避けられる / **再実行で吸収** = 低率の赤 / **要注意** = 誤った緑。押した後に結果を確かめるシナリオなら赤にできる / **回避不可** = 運用では避けられない / **合否に響かない** = 文言・注記・表示・時間の損だけ)。小項目ごとに違うときは番号ごとに書く。その次に `- 優先度:` を置く(**高** = 黙って合否を誤るか、普通の書き方で避けられない赤 / **中** = 誤った緑だが後続で赤になるか、避けるのに知識が要る / **低** = 回避可・再実行で吸収・合否に響かない・MCP や特定の機械だけ)。その次に `- 費用: 軽 | 重 — 見込みの根拠` を置く(**軽** = 目安として 1〜2時間・レビュー3回以内で終わる見込み。DR-268)。

**着手するかは優先度でなく、誤った緑かどうかと費用で決める(DR-268)**: 運用が「要注意」「回避不可(見逃し)」の項目は費用によらず直す(判定の材料が取れることを先に確かめる)。それ以外(回避可・再実行で吸収・合否に響かない)は軽ければ優先度が低でも直す。重いと見込んだものは、いきなり据え置きにせず先頭の属性を要測定にして置き、測った結果か直している途中で軽く収まらないと分かったら据え置きへ移す(見込みだけでは移さない)。作業中に目安を超えたら止めて報告する。測った記録は最終の結果と所要だけを本文に残し、版ごとの陽性対照のような途中の経緯はコミットに残す。

先頭の属性が「据え置き」の項目は [open-issues-deferred.md](open-issues-deferred.md) に、「木に材料なし」「低頻度」「環境側」の項目は [open-issues-waiting.md](open-issues-waiting.md) に置く(大きさの上限 = docs/README.md「大きさ」。属性の表はこのファイルの表が3つのファイルの項目を数える)。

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
| 着手可 |  | 原因を観測していて(MN-108)、次の手が決まっているもの | 0 |  |
| 要測定 | コードを読む | 判定のコードが未読。デバイスは要らない | 10 | OI-597・OI-609・OI-618・OI-624・OI-683・OI-702・OI-840・OI-843・OI-844・OI-845 |
|  | デバイスで採る | 手順は再現済み。今の記録(木・trace)を採れば原因が分かる見込み | 25 | OI-582・OI-600・OI-626・OI-678・OI-680・OI-682・OI-692・OI-695・OI-707・OI-716・OI-753・OI-773・OI-781・OI-782・OI-783・OI-784・OI-801・OI-825・OI-831・OI-834・OI-836・OI-839・OI-841・OI-842・OI-846 |
|  | 測る口を足す | 今の記録に原因の材料が残らない。先に記録の欄(ブリッジの申告を含む)を足す | 19 | OI-552・OI-603・OI-628・OI-641・OI-672・OI-689・OI-696・OI-700・OI-704・OI-710・OI-711・OI-719・OI-727・OI-749・OI-767・OI-768・OI-786・OI-814・OI-820 |
|  | 反例と見分ける | 原因はほぼ分かっている。直す条件が別の形と区別できるかを既存の画面の全数で確かめる(MN-108) | 16 | OI-660・OI-669・OI-681・OI-691・OI-723・OI-738・OI-788・OI-795・OI-796・OI-797・OI-798・OI-821・OI-847・OI-848・OI-849・OI-851 |
|  | 再現待ち | 手順では出ないか環境側。出た回を待つか soak で回す | 11 | OI-198・OI-320・OI-378・OI-406・OI-483・OI-633・OI-648・OI-730・OI-750・OI-827・OI-850 |
| 要判断 |  | 直し方の選択をユーザーが決めるもの | 0 |  |
| 木に材料なし |  | 木(スナップショット)に判定の材料が無く、ブリッジの申告など別の材料が要るもの | 28 | OI-156・OI-161・OI-163・OI-170・OI-200・OI-205・OI-211・OI-216・OI-238・OI-245・OI-279・OI-386・OI-387・OI-411・OI-422・OI-434・OI-445・OI-448・OI-504・OI-526・OI-552・OI-555・OI-558・OI-570・OI-583・OI-604・OI-798・OI-828 |
| 低頻度 |  | たまにしか出ない(数十〜数百回に1回)か、しばらく再現していないもの。効果の判定や再現に多くの周回が要る | 18 | OI-146・OI-161・OI-163・OI-198・OI-320・OI-325・OI-405・OI-406・OI-412・OI-413・OI-450・OI-483・OI-552・OI-648・OI-730・OI-768・OI-775・OI-850 |
| 環境側 |  | OS・Simulator・GPU・マシンの側が原因と測定で分かった部分があるもの。ツールは検知と回復まで | 10 | OI-184・OI-198・OI-235・OI-315・OI-406・OI-413・OI-425・OI-450・OI-482・OI-564 |
| 据え置き | 方針で直さない | 挙動が意図どおりか、DR・ユーザーの決定で直さないと決めたもの。方針を変えるときに見直す | 17 | OI-140・OI-172・OI-182・OI-186・OI-193・OI-195・OI-197・OI-206・OI-224・OI-225・OI-291・OI-379・OI-474・OI-526・OI-676・OI-758・OI-775 |
|  | 材料が無い | 木・ブリッジに判定の材料が無く、直すにはブリッジの申告・版上げ・新しい測り方が要るもの。材料が手に入ったら見直す | 27 | OI-58・OI-161・OI-170・OI-181・OI-200・OI-201・OI-205・OI-210・OI-211・OI-216・OI-238・OI-279・OI-298・OI-386・OI-411・OI-435・OI-445・OI-448・OI-481・OI-484・OI-504・OI-604・OI-670・OI-671・OI-720・OI-777・OI-822 |
|  | OS や機械の側 | OS・Simulator・機械の側が原因で、ツールは検知と回復までのもの。OS・機械が変わったら見直す | 8 | OI-184・OI-235・OI-255・OI-315・OI-425・OI-450・OI-480・OI-482 |
|  | 費用に見合わない | 直せるが、影響(文言・表示・時間の損・MCP だけ・既定でない経路)に対して重いもの。実害・利用者の実例が出たら見直す | 16 | OI-155・OI-168・OI-192・OI-194・OI-202・OI-204・OI-207・OI-208・OI-209・OI-219・OI-253・OI-256・OI-282・OI-370・OI-564・OI-687 |
|  | アプリの作り | ツールの誤りではなく、アプリ・SUT の配置や部品の作りによるもの。SUT・部品を直すときに見直す | 3 | OI-427・OI-441・OI-466 |

低頻度の項目は、手順のシナリオが分かるものを `Scripts/soak.py` で空いた機械に回し続けて出た回を貯める(対象の表は `Scripts/soak-targets.json`・使い方は docs/verification/operations.md)。各ステップの判定の分かれ目は結果 JSON の `trace`(docs/results-json.md)に残る。

## 着手可

(いまは無い)

## 要測定

### 次の一手: コードを読む
### OI-845 1行に書いた枝が1つの `if a { x() }` と同じ行に別の文(`; tap("#z")`・同じ行の兄弟の if・偽の内側の if)があると、a が偽でもその文のステップで「if a → true」が出る
- 状態: 経路確定
- 確認: 58288748e + 作業ツリー(2026-12-14 のコードレビュー。コードを追った結果)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — ステップは事実どおり撃たれ合否も正しい。見出しの真偽だけが誤り
- 優先度: 低 — 記録の誤り(1行に複数の文を書く形だけ)
- 費用: 軽 — 見込み: マクロの表(`FTIfChain`)に行の中の位置か「同じ行に外の文がある」を載せられるかを読むだけ

出典: 2026-12-14 のコードレビュー(1行の if/else の見出しを出さない直しの3回目)
- 観測: コードを追った結果だけ(デバイスでは未確認)。`if a { x() }; tap("#z")`・`tap("#z"); if a { x() }`・`if a { x(); if b { y() } }`(b が偽)・`if a { x() }; if b { z() }` で、a(b)が偽でも同じ行の別の文のステップが枝の本体の行に当たり「→ true」になる
- 原因の観測: 観測済み(コード)— `branchHeadings` はステップの行が枝の本体の行に入るかだけで枝を引く。表は行しか持たず、同じ行の枝の外の文と区別する材料が無い。枝が2つ以上乗る1行の連なりは見出しを出さない形にしたが、枝が1つの形は拾えない
- 次の一手: `IfChainCollector` が列(または同じ行の外の文の有無)を表へ載せられるかを読み、載せられないなら「枝の本体の行が if の行と同じで、その行に他の連なり・外の文がありうる」形も見出しを出さない側に倒すかを決める
- 関係: OI-836・DR-284

### OI-843 入れ子の `withScrollDown(scrollFrame: "#list_nested") { withScrollRight(scrollFrame: "#shelf_9") { tap(…) } }` で、内側が「scrollFrame matched nothing … Fix the scrollFrame selector」で赤になり外側の縦の探索が走らない(セレクタは正しい)
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r4)
- 属性: 要測定・コードを読む
- 運用: 回避可 — 先に `scrollTo` で縦へ送ってから内側を書けば通る(1/1)
- 優先度: 低 — 誤った赤・従えない対処文(入れ子の仕様が docs に無い)
- 費用: 軽 — 見込み: with ブロックの入れ子で内側の scrollFrame をいつ解決するかを読むだけ

出典: 2026-12-14 の探索 r4 imax F1(M1Max の iPhone 18 Pro(iOS 27.2)・E2EY-iOS の入れ子の一覧・1/1)
- 原因の観測: 材料不足 — 内側の棚 `#shelf_9` は画面の外(外側の一覧の下)にあり、内側の scrollFrame を外側の探索の前に解決して断った筋書き
- 次の一手: 入れ子の with ブロックの解決の順を読み、入れ子を支えるなら外側で送ってから内側を解決する・支えないなら docs に書き、失敗文で「外側の容器で先に送る」と言う

### OI-844 iOS の写真の権限のアラートを `iosAlertHandler(button: "写真を選択")` で押した後に前面に居座る写真の選択シート(システムの UI)を、続く失敗文が名指さず「a menu or transition that is still closing」(待てば直る)と言い、コマンドごとに4通りに割れる
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r4)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — 赤は正しい
- 優先度: 低 — 事実と違う帰属(待っても閉じない)
- 費用: 軽 — 見込み: 失敗文の前面の確かめが別プロセスのシステムの UI をどう数えるかを読むだけ

出典: 2026-12-14 の探索 r4 im4 F1(M4Max の iPhone 18 Pro(iOS 27.2)・E2E-iOS の写真の権限・5/5)
- 観測: 押した数秒後に写真の選択シートが前面に出て、MCP の木では 6 秒以上閉じない。`exist` / `tap` は「still closing」、`textIs` は「left it」、`notExist` は「not built yet」と割れる
- 原因の観測: 材料不足 — 担当は観測済みと書いたが、根拠のファイル・行を所見に書いていない
- 次の一手: 失敗文の前面の帰属(システムの UI・別の窓)を読み、4 つのコマンドで同じ判定を通すか確かめる
- 関係: OI-200(前面の窓の名指しの取りこぼし)

### OI-840 Android の `pinchOut(scale: 2.0)` / `pinchIn(scale: 0.5)` の実効の倍率が指定より約 10〜15% 小さい(往復で 1.0 に戻らず 0.9)・注記なし
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r2)
- 属性: 要測定・コードを読む
- 運用: 回避可 — 倍率を確かめる検証は赤になる(誤った緑にならない)。倍率の値に依らない検証なら影響なし
- 優先度: 低 — 誤った赤の側
- 費用: 軽 — 見込み: 指の始点・終点の距離の計算(タッチの遊び = touch slop の分)を読むだけ

出典: 2026-12-14 の探索 r2 alocal F1(手元の Pixel 10 Pro(Android 17)・E2E のジェスチャ画面・DSL 3/3・MCP)
- 観測: DSL の `pinchOut(scale: 2.0)` → `pinchIn(scale: 0.5)` で E2E-Flutter は 3/3 とも zoom=0.9。MCP の `ft_pinch` で 1.0 から 2.0 → 0.5 → 2.0 → 0.5: Flutter 1.7 / 0.9 / 1.6 / 0.9・View 1.8 / 0.9 / 1.7 / 0.9・CMP 1.9 / 1.0 / 1.8 / 0.9・RN 1.9 / 1.0 / 1.9 / 1.0
- 原因の観測: 材料不足 — 指の移動の最初の一部がタッチの遊び(touch slop)に食われてアプリの倍率に入らない筋書きだが、ジェスチャの組み立てを読んでいない。iOS の実効の倍率は測っていない
- 次の一手: Android のピンチの組み立て(指の始点の距離・終点の距離・刻み)を読み、遊びの分を足すべきかを決める。iOS で同じ往復を測って差を確かめる

### OI-597 縦の探索(`scroll: .down`)が、縦の一覧の中の横の棚(カルーセル)を縦の容器に数える(RN: `notExist(scroll: .down)` が赤・SwiftUI/CMP: 送った容器が棚に決まり逆走査が戻りきらない)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・コードを読む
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
- 関係(2026-12-11・OI-691 の読み): 入口は同じ形(棚の子が枠の外へはみ出して `childrenFlow` が nil になり、縦の容器に数える)。この項目の「2 scroll areas」は `recordSameAxisAreas`(`runsOtherAxis` を通す)の側で、それでも棚が残った = その木の棚に `scrollExtent` が載っていたかが材料不足

### OI-609 失敗文の注記が繰り返し出る(ドロワーを開いたままの探索で同じ括弧書きが 2 回・`exist` の `[search]` で「under the soft keyboard」が 10 回)・覆いで断ったのに逆向きの案内を出す
- 状態: 再現済み
- 確認: 2f1218131 + 作業ツリーの直し(2026-12-09)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — 文言だけ(赤は正しい)
- 優先度: 低 — 文言
- 費用: 軽 — 見込み: 払いごとに注記を足している箇所を探す

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の aultra F4・iultra F5
- 観測: aultra F4(M1Ultra -01・E2EX-Android・「ドロワー」画面で `#btn_open_drawer` の後・縦): MCP の `tap '#txt_drawer_state' scroll: .up` / `tap '#txt_drawer_result' scroll: .up`(2/2)の失敗文の末尾に「(the swipe started on #nav_view_drawer, which reports it can dismiss — …)」が 2 回続けて出る。DSL(-03・08:06 の run)では実行ログの行の説明に 1 回・失敗文の末尾に 1 回 = 同じ行に 2 回(1/1)。失敗の本体(「element stayed covered … under #drawer_item_inbox … nothing was touched」)は正しくドロワーは開いたまま。同じ文の中で「the opposite direction was not searched — … search with scroll: .down」と案内するが、対象は覆いの下に居て向きの問題ではない(従っても届かない)。iultra F5(M1Ultra -01・-02・E2EX-RN・入力の種類・`exist("#field_bottom", scroll: .down)` の 2/2・`type`・`tap` の同じ手順では出ない): 失敗文の末尾が `round 3: (16,632 370x56) (moved 0 of 422) under the soft keyboard under the soft keyboard …`(report.md の 1 行で計 10 回)
- 原因の観測: 材料不足 — 出力の観測のみ。払いが 2 回 / 周ごとに注記を足している筋書きは推測(aultra: 2026-12-05 のブリッジ 163 の `stateActions` の注記の近辺。直しとの関係は不明)
- 直し方: 原因を測る — 注記を足している箇所(`stateActions` の注記・`exist` の経路の `under the soft keyboard`)を読み、注記は 1 回だけにする。覆いで断ったときは逆向きの案内を出さない
- 追記(2026-12-08・探索 r1 aultra F1・r1 alocal F5・r1 amax・r2 imax F2・r2 ilocal F2): 同型 — 前面のダイアログ・キーボードの裏の対象に、従えない向き・容器の案内を出す形
  - r1 aultra F1(M1Ultra -01・-02・E2EX-Android の日付ピッカー・時刻ピッカー・全画面ダイアログ・縦の BottomSheetDialog、E2EX-CMP の日付ピッカー、E2EX-Flutter のシート・各 1/1 = 計 3 形 3/3 + 追加): 開いたままの `tap(…, scroll: .down)` / `exist(…)` が、払いをダイアログ・シートの中へ撃った末に `element not found after 2 scroll(s) (nothing moved at all …)` / `Raising maxSwipes will not help; the opposite direction was not searched — … search with scroll: .up.`(シートの形は `Raise maxSwipes (now 2)` / `… withScrollDown(scrollFrame: "#recycler_sheet_rows")`)。⚠️ の行に `Another window is in front of the app: … (the app's own dialog window)` は出るが失敗文に前面の窓の事実が無い(Flutter は窓の行も無い)。trace は `[swipe] swipe-up bridge-default main` × 2・`contentEverMoved=false`・gate の行なし。AlertDialog・PopupMenu・長押しメニューは `floating-window-start gate=refused` で「no scroll was sent」。原因は推測(始点がダイアログの中身の上にあるので関所 `ScrollStartCover.startsOutsideFloatingWindow` / `ownDialogSearchGate` が通した筋書き)。同じ根で時刻ピッカーの値を変える形は 12/08 に直した(再生ケース oi613)(関所 `ownDialogSearchGate` が窓の中でも一覧の上でない始点を断る = 浮いた窓の時刻・日付ピッカーはこの形も「no scroll was sent」で断るようになった)
  - r1 alocal F5(手元 -01・E2E-RN のダイアログ画面・縦横 2/2): `tap("#btn_show_dialog")` → `tap("#btn_maybe_dialog", scroll: .down)` ❌ `… (nothing moved at all …)` / `Raising maxSwipes will not help; the opposite direction was not searched — … search with scroll: .up.`。ダイアログは ⚠️ 行 `Another window is in front of the app: … [frame 0,0 1280x2856] (the app's own dialog window)` だけ。対照の E2EX-Android の PopupWindow は `If the target is behind it, close the dialog first`。原因は材料不足(窓の申告が全画面のとき関所が断らずに払いに進んだところまで観測)
  - r1 amax(対象外の記録): RN / Flutter のダイアログを開いたまま `tap(scroll:)` が「nothing moved … search with scroll: .up/.down」と逆向きを案内
  - r2 imax F2(M1Max -02・E2EX-CMP の入力の種類・横向き・4/4): `type("#field_number", "12")` の後の `type("#field_password", "pw", scroll: .down)` ❌ 1行目 `element not found after 3 scroll(s) (the scroll area reached its end …): id=field_password [search: … round 1: (78,320 718x62) … under the soft keyboard; round 2: … under the soft keyboard …]` / `Raising maxSwipes will not help.` / `If the element is on that side, search with scroll: .up` / `… add waitSeconds: …` = 探索は対象を見つけて「キーボードの下」と記録しているのに見出しは not found・対処は向きと読み込み。検索バーの `tap("#suggestion_apricot", scroll: .down)`(1/1)も見出しは not found・対処に .up が混ざる。原因は材料不足(組み立ての箇所は未読)
  - r2 ilocal F2(手元 -03・E2EX-iOS のボトムシート・横向き・1/1): シートを開いたまま `tap("#btn_open_sheet", scroll: .up)` ❌ `… a modal view or popup layer at (0,0 874x402) is open …` / `If the target is behind it, close the modal …` / `A scroll area matching this direction is declared on screen (scrollFrame: "#list_sheet") — consider wrapping the step in withScrollUp(scrollFrame: "#list_sheet") …` = モーダルの裏と言った同じ失敗文でモーダルの中の容器を勧める(メニューの形は出さない)。原因は推測(モーダルの案内と申告された容器の案内が独立に足される筋書き)
  - 直し方への追記: 前面の窓・覆い・キーボードの裏と判っているときは、逆向き(`scroll: .up`)・`maxSwipes`・`waitSeconds:`・覆いの中の `scrollFrame:` の案内を出さない。見出しは「見つからない」でなく「裏にある・キーボードの下にある」にする
- 追記(2026-12-08・探索 r3 ilocal F5): 読み込み中(骨組みの行・押せない 8 行)の一覧の形(手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2EY-CMP の「読み込みの状態」・4/4): `tap("#btn_reload")` → `tap("#row_l_25", scroll: .down)` ❌「… [search: …; swipe inside the only scroll area (0,268 402x572): nothing moved] / Raising maxSwipes will not help; the opposite direction was not searched … / A scroll area matching this direction is declared on screen (scrollFrame: "#list_loading") — consider wrapping the step in withScrollDown(scrollFrame: "#list_loading") { } to search inside it instead of the whole screen. / If the screen was still loading …, add waitSeconds: …」。失敗時の要素一覧の `[8] other id=list_loading scroll (0,268 402x572)` は払った唯一の容器と同じ枠 = 既にその中を払っている(従っても変わらない)。効く対処(waitSeconds:)は最後の行。案内を出す側の条件はコード未読。直すなら、払った枠と名指す容器が同じなら scrollFrame の案内を出さず、木の行が全部押せない(骨組み)回は waitSeconds の案内を先に出す。同じ画面で tap だけが待たない形は 12/08 に直した(DR-291)
- 直し(2026-12-08・未コミット): ①同じ注記の繰り返し(失敗文の括弧書きと driverFallback の二重 = `droppingNote`・探索の足跡の同じ周への重ね書き = `appendingTraceNote`)②対象が木に居て覆い・キーボードの下のまま終わった回の逆向き・maxSwipes・scrollFrame・複数容器・キーボードの scrollFrame の案内(`coveredStopDropsDirectionAdvice`)③キーボードの下で見つけたのに見出しが not found(`scrollSearchUnderKeyboard` →「element stayed covered」+ hideKeyboard())④払った唯一の容器と同じ枠の scrollFrame の案内(`excludingSwept`)は直した。**残り**: 前面のダイアログ・窓の裏で対象が木に居ない形(r1 aultra F1・alocal F5)は窓の申告が失敗文に載らない経路(`ownDialogSearchGate` が全画面の窓を断らない理由)が未読 = 材料不足。モーダルの裏と言いながらモーダルの中の容器を勧める形(r2 ilocal F2)は、対象がモーダルの中の一覧に居る反例と見分ける材料が無いので据え置き。骨組みの行の回に waitSeconds を先に出す案は一般化の材料が無い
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
### OI-618 `doUntilTrue` / `repeatWhileCanSelect` の本体の中の if の見出し・コメント・tap が出ない(for / while の中では周ごとに出る)・周のコメントがループの締めの行より前に直前の別のステップの子として並び、締めの行が消える形もある
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・コードを読む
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
- 追記(2026-12-09・探索 r1 alocal F4): 別の形 — ループの本体の中の `describeCommand` の範囲に procedure を入れ、その中で失敗すると、範囲の表示も procedure の行も出ない(失敗で中断した周)。手元 emulator-5556・E2E-Android(View)のダイアログ画面・縦・`clearAppData` から・run 24c99ad6 の Alocal9_流れ.S0010・1/1: `repeatWhileCanSelect("#btn_dialog_cancel", maxLoopCount: 3, title: "閉じる周") { describeCommand("周の説明"); tap("#btn_dialog_cancel"); procedure("開き直す") { tap("#btn_maybe_dialog"); tap("#btn_no_such_alocal", waitSeconds: 1) } }`(describeCommand から procedure の閉じまで空行なし)→ 実行ログ・report.md とも `閉じる周 #1 (Alocal9_流れ.swift:28) ❌` + `cannot resolve the locator …` だけで、範囲の表示「周の説明」も procedure「開き直す」も出ない。events(Alocal9_流れ.S0010.ndjson の 12〜14 行): line 25 の tap に `comment:"周の説明"`・`ownComment:"周の説明"`・`continuesLine:true`、line 27・28 の tap は `comment:"閉じる周 #1"`・description `[閉じる周 #1/開き直す] …`。期待: docs/commands.md(1014 行)「repeatWhileCanSelect / doUntilTrue の本体の中で自分の範囲(// か describeCommand)に属するステップは周の名前に畳まず範囲の表示で周ごとに出し」どおり、周 #1 の中に「周の説明」の行(と procedure の行)が出て、どの手順で落ちたかが読める。原因: 材料不足(events の comment / ownComment の付き方は観測済み。表示の段が範囲を捨てた箇所 = 失敗で中断した周だけか・procedure を含む範囲だけかは切り分けていない)。f6ee0dfc6 の締めの行は出ていない = その直しは効いている
- 再発(2026-12-09): r1 ilocal — `repeatWhileCanSelect("#btn_dialog_cancel", maxLoopCount: 3, title: "閉じ続ける") { tap("#btn_dialog_cancel"); procedure("無い物を押す") { tap("#ilocal_nothing", waitSeconds: 1) } }` の本体の中の失敗が、実行ログ・レポートとも `閉じ続ける #1 (Ilocal9_Log.swift:24) ❌ / cannot resolve the locator: id=ilocal_nothing` だけ(procedure の名前・落ちた tap・成功した tap が出ない。events には `[閉じ続ける #1/無い物を押す] tap "#ilocal_nothing"` が continuesLine: true で記録)。E2E-iOS・-02・run 20261208-190709Z-57d324c6・1/1。不具合と断じない(ループの周は procedure と同じ runGroup = DR-276 で、user-docs testcode_structure_ja.md:138-139 の「procedure の中は畳み、失敗は外の名前の行に ❌」と同じ出方の可能性が高い)。f6ee0dfc6 の直し(成功の締めの行)は効いていた = 締めの行は出ない
- 再発(2026-12-09): r1 im4 — repeatWhileCanSelect の本体の中のコメント(`// 2周目でだけ赤`)が覆う `select().textIs` の失敗が、コメントでなく「閉じて開く #1 ❌」で出て、その前の skipped の select は `[閉じて開く #1] select …` の生の説明で出る(Im49_R.S0020・run 20261208-192830Z-8bf6d586・-02・1/1)

### OI-624 縦の一覧の外へ送り出された・一覧に切られて見えない棚を `withScrollRight(scrollFrame:)` で探すと、棚を画面へ戻さずに見えない棚を横へ払い続け、失敗文は「覆いを閉じよ」/「scrollFrame のセレクタを直せ」と言う
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・コードを読む
- 運用: 回避可 — 先に外側の一覧を送って棚を出す(人は一覧を戻して棚を払える)。所見では回避の書き方は試していない
- 優先度: 中 — 普通の書き方で誤った赤・従えない対処文(同じ画面で棚が「画面の外」のときはツールが一覧を先に動かして通す)
- 費用: 重 — 見込み・不確か: `the scrollFrame was mostly off-screen` の判定のコードが未読

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 imax F5
- 観測: M1Max -02・E2EY-iOS(SwiftUI)・入れ子スクロール。①木に居る形(2/2): 横向きで `withScrollRight(scrollFrame: "#shelf_1") { tap("#card_1_07") }` ✅(注記 `the scrollFrame was mostly off-screen, so the enclosing scroll area was moved first …`)→ `rotateTo(.portrait)` → `withScrollRight(scrollFrame: "#shelf_0") { tap("#card_0_11") }` ❌ `element stayed covered after 8 scroll(s) … under the outer scrolling list #list_nested at (0,144 402x730), which clips it (the target is at (-132,13 140x120)) … [round 4: (312,13 140x120) (moved 222 of 370, content went left) clipped by (16,13 370x120); …]` / `Close or collapse the cover, …`。棚 0 の枠 y 13〜133 は一覧の上端 144 より上 = 見えない棚を横に 222pt ずつ 7 回払った。②木に居ない形(SwiftUI 2/2・E2EY-CMP 2/2): `tap("#card_6_02", scroll: .down)` → `withScrollRight(scrollFrame: "#shelf_0") { tap("#card_0_05") }` ❌ `scrollFrame "id=shelf_0" matched nothing on this screen, so the search was not run …` / `Fix the scrollFrame selector, …`。対照: E2EY-CMP の①の手順は ✅(2/2)
- 原因の観測: 推測 — 注記 `the scrollFrame was mostly off-screen` の判定が画面との交わりだけを見て、外側の一覧による切り取りを見ていない筋書き。棚の枠 (16,13 370x120) が画面の中にあることは trace で観測。判定のコードは未読。①の文言は 12/08 の直しの前の入れ子の棚の失敗文と同じ「the outer scrolling list … which clips it」を覆いと呼ぶ文
- 直し方: 原因を測る — 「mostly off-screen」の判定の入力を読む。直すなら scrollFrame の棚が外側の一覧に切られて見えない・木に居ないときも外側の一覧を先に動かして棚を出し、出せないなら `scrollTo("#shelf_0", scrollFrame: "#list_nested")` を案内する

### OI-683 E2EY-CMP(Android)の引き伸ばせるシートを半分に開いたまま背面の一覧の下の行へ `tap(scroll: .down)` すると、払いがシートを畳み、背面の一覧は一度も送られないまま 28 秒で赤。失敗文は木に無い枠を払った容器と名指す
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・コードを読む
- 運用: 回避可 — シートを閉じてから背面を探す。赤は誤った失敗だが、画面の状態を勝手に変える副作用がある(`sheet=half` → `collapsed`)
- 優先度: 中 — 誤った失敗 + 状態を変える副作用 + 存在しない枠を名指す文言
- 費用: 重 — 見込み・不確か: `(0,1116 1280x1668)` を作る箇所(容器の推定か払いの帯の切り詰めか)が未読。OI-58 / OI-161 の近傍で、E2EY の View・RN は緑 = CMP だけ残る

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 alocal F3
- 観測: emulator-5558・E2EY-CMP(com.ftester.e2ey)の「引き伸ばせるシート」(A9)・縦・`#txt_mini_title` を押して `sheet=half`。DSL 2/2(run 36e17526 の Alocal9_半分.S0010 = tap・S0020 = exist)+ MCP 5/5。`tap "#row_main_15" scroll: .down maxSwipes: 4` → `FAILED (28142ms): element not found after 6 scroll(s) … (the scroll area reached its end …) (then a reverse sweep of 5 slow drag(s) …) 2 scroll areas on screen move this way and the swipes moved only one of them. The search swiped the one at (0,1116 1280x1668). [search: round 1: not in the tree (moved 978 of 2856, content went up); …]` + `If the element is on that side, search with scroll: .up`。maxSwipes: 1 でも `moved 978` → `Raise maxSwipes (now 1)`。前の木: `sheet=half`・背面の一覧 `other scroll (0,546 1280x1020)`・シートの `#list_queue (0,2094 1280x762)`。後の木: `sheet=collapsed`・背面の一覧は先頭(`#row_main_00` が (0,546))のまま = 送られていない。全部の木に (0,1116 1280x1668) の要素は無い。同じ手順で E2EY-Android(View)・E2EY-RN は払いが背面の一覧を送って `player=main:row_main_15` の ✅(各 1/1)
- 追記(DSL): 文は MCP と同じに加えて `Raising maxSwipes will not help.` / `The element may be in another one — name the area that holds it with withScrollDown(scrollFrame: …) { } (declared: "#row_main_00", "#list_queue")` = 背面の一覧の名として**行** `#row_main_00` を scrollFrame に勧める(従うと行を容器として払う)。`exist` でも同じ赤
- 期待: 背面の一覧(画面の中心が載っている (0,546 1280x1020))を送って届く。届かないなら、払いがシートを動かしたこと・シートの状態が変わったことを言う。存在しない枠を名指さない
- 原因の観測: 材料不足 — 払いがシートを伸ばし(moved 978)、戻しの払いが畳んだ筋書きは前後の木の差からの推測。(0,1116 1280x1668) がどこで作られた枠かはコード未読
- 直し方: 原因を測る — 払いの始点がシートの上に落ちる形(OI-58)かを trace で確かめ、容器の推定の枠の出どころを読む。scrollFrame に行を勧める件は候補の作り方(declared の一覧)も直す
- 関係: OI-161 の追記(E2EY-Android(View)・E2EY-RN の A9 で半分のシートを開いたまま背面に scrollTo が赤)の CMP の形(今回 View・RN は緑)/ OI-58 / OI-582
- 追記(2026-12-13・探索 r2 alocal): 横向きの再発 — 手元 -01・E2EY-CMP の引き伸ばせるシートを半分にしたまま `tap("#row_main_05", scroll: .down)` が「the scroll area reached its end — the content stopped moving」で赤(DSL 1/1・run 20261213-033931-e242d9a6)。MCP の `ft_scroll_to`(-03)も同じ形で、探索の後は `sheet=collapsed`・一覧は本文 00 のまま(送られていない)。畳んだ状態からの探索は2払いで届く

### OI-702 CMP・Flutter(Android)の横向きの WebView で、下へ送った後の `exist(…, scroll: .up)` / `type(…, scroll: .up)` が、払いを WebView の上端より上(ツールバーの帯 y=384・WebView の上端は 396)から撃って 1px も動かせず「nothing moved at all … the tool cannot tell which」で赤(人は上へ戻せる)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・コードを読む
- 運用: 回避可 — `scrollToTop()`(同じ状態で ✅ で見出しに戻った)か、`scrollFrame` で WebView を名指す。`scrollUp()` は ✅ に注記「nothing on the screen moved after the swipe(s) … or the swipe started outside it」を付ける
- 優先度: 低 — 回避可。誤った失敗
- 費用: 重 — 見込み・不確か: 上向きのときだけ容器を推定しなかった理由が未読。WebView が scrollable の印を持たない件(素の tap の失敗文の側は 12/11 に直した)と同根かは未確認

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 aultra F2
- 観測: M1Ultra Pixel 10 Pro(Android 17)-01(emulator-5554)・E2E-CMP(com.ftester.e2e)の WebView 画面・横向き(2856x1280)。3/3(run 20261209-052108-b55126c2 の Aultra9b_J.S0010 / S0020 と run 20261209-051541-753b1a1c の Aultra9b_H.S0020 scene 2): `launchApp()` → `rotateTo(.landscape)` → `tap("#nav_webview", scroll: .down)` → `exist("WebView 見出し", waitSeconds: 20)` → `scrollTo("WebView 行 03", maxSwipes: 8)` ✅ → `notExist("WebView 見出し")` ✅ → `exist("WebView 見出し", scroll: .up)` ❌「element not found after 2 scroll(s) (nothing moved at all during the search — either the swipes did not reach a scrolling area or it was already at its end in this direction; the tool cannot tell which): … Raising maxSwipes will not help; the opposite direction was not searched — if the element is on that side, search with scroll: .down.」。H.S0020 は `select("wv_result=*", scroll: .down)` ✅ の直後の `type("#wv_input||#WebView 入力", "cmp2", replace: true, scroll: .up)` が同じ文で赤
- trace: 上向きの探索は `modal-watch start=1428,384`・`[swipe] swipe-down bridge-default` ×2・`ids -0 +0`・`container: none`・`reason: content-unmoving`。直前の下向き(`scrollTo`)は `start=1428,896`・`container: 156,396 2700x668`(= WebView)で送れていた。失敗時の木は `[4] webView (156,396 2700x668)`・`[16] "WebView 行 01" (204,230 …)` = 上に戻せる中身がある
- 追加: E2E-Flutter(Android)の同じ形(run 20261209-052824-e35dc94c の Aultra9b_L.S0010 / S0020)も横向きで同じ文の赤(WebView の上端は 396)・縦向きの対照(S0030)は ✅。同じ画面の CMP 横向きで(run 20261209-053128-7853aed2 の Aultra9b_N)`scrollTo` の後の `scrollUp()` ×2 は両方 ✅ に注記 + 続く `exist("WebView 見出し")` ❌ = 始点が WebView の外に落ちる、をツール自身が言う。`scrollToTop()` は ✅
- 対照: E2E-Android(View)の同じ形(Aultra9b_K・2/2 ✅)は同じ `start=1428,384` の払いで WebView の上端が 372 なので中に入り、`container: 156,372 2700x692`・3 本で見出しに届く。E2E-RN(Android)の同じ形(Aultra9b_M・横 2 本 + 縦 1 本)は 3/3 ✅ = 横向きで WebView の上端が y=384 より下に来る CMP・Flutter だけ
- 期待: 上向きの探索も、下向きで使った容器(WebView 156,396 2700x668)の中から払う。容器が推定できないときの既定の払いの始点が容器の外(上の帯)に落ちる形を避ける
- 原因の観測: 一部 — trace で、上向きの探索が `container: none` のまま始点 y=384(WebView の上端 396 より上)から bridge-default の払いを撃ち、内容が 1 度も動いていない(`ids -0 +0`)。View では同じ y=384 が WebView の中に入って送れる。上向きのときだけ容器を推定しなかった理由は材料不足。WebView が scrollable の印を持たない(WebView が scrollable の印を持たない件)ことが容器推定に効いている、は推測
- 直し方: 原因を測る — 容器推定が WebView の型をどう扱うか(下向きは払いの後の差分から容器を取れた・上向きは取れなかった)を読む。固定コーパスと E2E の全 SUT で前後を突き合わせる(DR-3)
- 関係: Flutter・CMP の Android の WebView が scrollable の印を持たない件と同根の疑い。OI-641 の「moved 0」とは別(キーボード無し)
- 追記(2026-12-10・探索 r1 amax F1): WebView でない・scrollable の印を持つ一覧でも同じ = OI-702 の「WebView が scrollable の印を持たない件と同根」の推測への反例。M1Max Pixel 10 Pro(Android 17)-01〜-03・E2EY-Android(View/XML)・横向き 2856x1280・load1 10.5。①折りたたみヘッダとタブ: `tap("#post_27", scroll: .down)` ✅ → `tap("#btn_follow", scroll: .up)` ❌「element not found after 2 scroll(s) (nothing moved at all …)」= DSL 2/2・MCP ft_scroll_to 2/2。trace `modal-watch start=1428,384`・`[swipe] swipe-down bridge-default` ×2・`top=appbar_tabhdr@543 ids -0 +0`・`container: none`・`reason: content-unmoving`。②スクロールで隠れるバー: `scrollDown(repeat: 2)` ✅(bars=hidden)→ `scrollUp()` が注記「nothing on the screen moved after the swipe(s) … or the swipe started outside it」つきの ✅ → `textIs("bars=shown")` ❌(DSL 4/4・MCP 1/1)。同じ形が E2EY-CMP・E2EY-RN・E2EY-Flutter(Android)でも各 1/1 = 4 フレームワーク全部。一覧(`#list_hiding 156,486 2700x722` / `#pager_profile 156,687 2700x521`)は木で `scroll` の印を持つ collectionView。一覧の中から撃つ ft_drag は送れる。対照: 縦向き ✅・横向きの `scrollToTop()` ✅・横向きの下向きの払いは送れる。運用欄の `scrollUp()` の注記つき ✅ は誤った緑(動いていない)の側で、続く検証で赤になる
- 追記(2026-12-13・探索 r5 alocal F2・amax・aultra): r1 amax F1 の①の再発 — 手元・M1Max・M1Ultra の Pixel 10 Pro(Android 17)・E2EY-Android(View)の横向きでヘッダを縮めた後の `tap("#btn_follow", scroll: .up)` が「nothing moved at all … search with scroll: .down」で赤(alocal 4/4・amax DSL 2/2 + MCP `ft_scroll_to` 1/1・aultra 1/1)。失敗文は反対向きを勧め、送れる容器を scrollFrame: で名指さない。alocal の答え合わせ(MCP・-01): 全画面の `ft_swipe finger: down` も動かず、`scrollFrame: "#pager_profile"`(156,687 2700x521)なら動く・`adb shell input swipe` を一覧の中で1回撃つとヘッダが戻り `#btn_follow` が木に載る。同じ手順の E2EY-Flutter(Android)は 3/3 ✅・縦は ✅
- 追記(2026-12-13・探索 r5 aultra): E2EY-CMP(Android)の横向き(ヘッダが広がったまま)の `tap("#post_30", scroll: .down)` も「nothing moved at all … moved 0 of 1280」で赤(1/1)= OI-628 の追記(r3 ilocal F6・iOS の CMP)と同じ形の Android 版

### 次の一手: デバイスで採る
### OI-846 Android の Flutter で半分のシートの裏の行への tap が、送り出しの3回目に「覆いなし」と読んで押し、行は選ばれないのに tap は ✅ になる(陽性対照の期待は「撃たずに断る」)
- 状態: 再現済み
- 確認: c6fbeecbe(2026-12-14 の陽性対照)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — tap のステップは注記つきの ✅ で、押した先が対象でない。続く検証が無いと誤った緑のまま通る
- 優先度: 中 — 誤った緑だが、押した結果を確かめる検証があれば赤になる(この対照も続く textIs で赤)
- 費用: 重 — 見込み: 送り出しの後の木(シートの見出し・行以外の部分の枠)と、押した点に何があったかを採ってから

出典: 2026-12-14 の陽性対照(`Scripts/e2e-negative.sh`)の E2EY-Flutter / android / `_disabled/91_半分のシートの裏の行の名指し.swift` S0010
- 観測: `tap("#row_main_10")` が「its centre is covered by #queue_row_02 … nothing was touched」で断られず、注記「scrolled the container to bring the target out from under #queue_row_02 before touching it」つきの ✅ になり、続く `textIs("#txt_player_result")` が「player=queue:queue_row_01」(前の tap の結果のまま = 行は選ばれていない)で赤。M1Max 1 回・手元の Emulator 2 回の 3/3。1つ前のコミット 58288748e に戻しても同じ形(1/1)= c6fbeecbe の変更とは関係が無い
- 記録の事実(足跡 `keyboard-cover-lift`): 覆いの種類は `semantics-confirmed`(VM サービスの塗り順でシートの行を手前と決めた)。送り出しは3回で、対象は #queue_row_02(y 2202)→ #queue_row_01(y 2034)→ #queue_row_00(y 1866)の下と上がり、3回目の後の対象の枠は `0,1736 1280x168` で `retaken-clear`(覆う行が無い)と読んだ
- 原因の観測: 材料不足 — 「送り出しの後の確かめ(`semanticsConfirmedCover`)はシートの行だけを覆いとして見て、行でないシートの部分(見出し・つまみ等)が中心を覆う形を数えない」は推測。シートの行以外の部分の枠と、押した点に何があったかは記録に無い
- 次の一手: 同じ対照で送り出しの後の木(シートの枠・行以外の要素)と VM サービスの塗り順の答えを採り、中心(y 1820 付近)を覆っていたものを確かめる。陽性対照の最後の緑の記録(`.fleetest/verification-watch.json`)以後に `StepExecutor+KeyboardCover.swift` を変えたコミットも併せて見る
### OI-836 コメントの無い else の無い真の if が action の最後にあると、次の expectation の欄に評価していない「if n == 1 → false」の見出しが出る
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r3)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — ステップは事実どおり撃たれ合否も正しい。見出しだけが誤り
- 優先度: 低 — 記録の誤り(読み手が走った枝を取り違える)
- 費用: 軽 — 見込み: 再現シナリオの該当行(action の最後の if と expectation の最初のステップの行番号)を見るだけ

出典: 2026-12-14 の探索 r3 iultra(M1Ultra の iPhone・E2E-iOS・デバイス 3 run と dry-run)
- 観測: コメントの無い else の無い**真の** if を action の最後に置くと、次の expectation の欄に「if n == 1 → false」が出る。説明のコメント付きの真の if は出ない
- 原因の観測: 材料不足 — 「節が変わると控えを作り直し、次の欄の最初のステップが偽の else 無し if の判定へ流れる」筋書きは、`branchHeadings` の `guard chain.scopeStart < line, line <= chain.scopeEnd`(囲む節の閉じ括弧の行)で次の欄の行が外れるのでコードの上では成り立たない。成り立つのは次の欄のステップが action の閉じ括弧と同じ行にある形(`}.expectation { exist(...) }` を1行に書く)だけで、コメントの有無で変わる理由は読んで説明できない
- 次の一手: 再現シナリオのソース(action の最後の if と expectation の最初のステップの行)を採って、`scopeEnd` と同じ行かを確かめる
- 関係: DR-284(if 文の見出し)。同じ見出しの1行形(`if c { A } else { B }` で c が偽でも「→ true」・1行の else if・1行の入れ子)は、ステップの行に枝が2つ以上乗る連なりの見出しを出さない形で直した。if の本体を1行に `;` で2文書くと見出しが2回出るのは、本体が1行のループの周ごとの見出しと行から見分けられないので据え置き(重複の側 = 真偽は誤らない)
### OI-841 E2EX-iOS(SwiftUI・inapp-boost)のページャで `scrollRight(scrollFrame: "#pager_main", repeat: n)` が n−1 ページしか進まないのに注記なしの ✅
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r4)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — 送った後のページを検証すれば赤になる。送りだけで次の操作へ進むと別のページで操作する
- 優先度: 高 — 既定の経路の誤った成功(注記なし)
- 費用: 重 — 見込み・不確か: 2 本目以降の払いが吸われた理由を採っていない

出典: 2026-12-14 の探索 r4 iultra F1(M1Ultra の iPhone 18 Pro(iOS 27.2)-01〜-03)
- 観測: repeat 2 は 3/3 で page=1(期待 2)・repeat 3 は 3/3 で page=2・単発の `scrollRight` を for で 3 回回しても page=2(1 run)。repeat 1 は 3/3 で正しい。同じシナリオの E2EX-CMP・E2EX-Flutter(inapp-boost)は 3/3 緑・E2EX-iOS の xcuitest モードも緑・Android の 3 フレームワークも n ページ進む(amax)
- 原因の観測: 材料不足 — 2 本目以降の払いが前のページの整定(吸着のアニメーション)の最中に撃たれて吸われた筋書きだが、払いごとの木(ページの番号)と整定の待ちを採っていない
- 次の一手: repeat の払いごとに trace(整定の待ち・払いの前後の木の差)を採り、2 本目が届いていないのか、届いて戻されたのかを分ける。届いていないなら「動かなかった払い」として注記・赤にできるかを確かめる

### OI-842 E2EX-CMP(Android)の横の棚を右端まで送った後の `withScrollLeft { tap("#carousel_item_0") }` が ✅(注記 `acted-outside-container` だけ)なのに押されていない
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r4)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — 押した結果を確かめれば赤になる(直後の textIs は `native=carousel:4` で赤)
- 優先度: 中 — 誤った成功だが注記が付き、後続で赤になる
- 費用: 重 — 見込み・不確か: DSL と MCP で木の読みが違う理由を分けていない

出典: 2026-12-14 の探索 r4 aultra F2(M1Ultra の Pixel 10 Pro(Android 17)・2/2)
- 観測: `tap("#carousel_item_4", scroll: .right)` → `withScrollLeft { tap("#carousel_item_0") }` が ✅・注記は「容器の外の切れ端で、押下が飲まれるかもしれない」(`acted-outside-container`)。直後の `textIs("native=carousel:0")` は actual `native=carousel:4` で赤。MCP では同じ状態で `#carousel_item_0` が木に居ない
- 原因の観測: 材料不足 — DSL が押した `#carousel_item_0` の枠(容器の外の切れ端)がどの読みから来たのかを採っていない
- 次の一手: 同じ手順で押す前の木と押した点を trace で採る。容器の外の切れ端しか見えない対象を「見つかった」にした判定を特定する

### OI-839 手前の部品(貼り付く見出し・下部バー・拡張 FAB)の真裏に隠れて文字が描かれていない行への `exist`(既定の `.visible`)と `select().textIs` が注記なしの ✅(E2EX-iOS・E2EX/E2EY の Flutter・RN の iOS と Android。同じ状態の tap は覆いを名指して断るか、描かれている高さが足りないと警告する)
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r2)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — 押す操作なら断られて気づくが、検証だけなら緑のまま
- 優先度: 高 — 既定の経路の誤った成功(注記なし)・フレームワークと OS を跨いで出る
- 費用: 重 — 見込み・不確か: OCR の読みが崩れた理由と、低い枠を読まずに通す分岐との関係を分けないと直し方が決まらない

出典: 2026-12-14 の探索 r2 imax F2(M1Max の iPhone 18 Pro(iOS 27.2)・inapp-boost・3 run とも)
- 観測: `launchApp(); tap("#nav_sticky", scroll: .down); tap("#row_s_F3", scroll: .down); exist("#row_s_E9")` ✅・notes なし。木は `#row_s_E9` (0,147 402x52)・`#hdr_E` (0,160 402x40)・一覧 (0,160 402x713)。行の中心 y=173 は `#hdr_E` の中。simctl のスクリーンショットで「行 E9」は描かれず「セクション E」だけ。結果 JSON の trace は `cover-drawn-check {reason: unexplained-line, lines: "SUICKYErOW_S_FS | セクション E"}` → `visibility-pass`。同じ状態の `tap("#row_s_E9")` は「the target's centre is covered by #hdr_E」で断る。`visibility: .hidden` は「cannot tell」で赤
- 原因の観測: 材料不足 — OCR が対象の文字を読めず、読めた行を unexplained-line として通したことまでは trace で観測。覆いの判定(`cover-drawn-check`)が覆いのラベル「セクション E」を読めていたのに、行の崩れ(`SUICKYErOW_S_FS`)のせいで覆いと認めなかったのかは採っていない
- 次の一手: 同じ画面で可視性検証の切り抜き・OCR の読み・`cover-drawn-check` の入力(覆いの候補とラベル)を採る。tap の撃つ前の確かめ(覆いを名指せる)と同じ材料を検証にも使えるかを、既存の SUT の全数で確かめる(MN-108)
- 関係: OI-387(覆いのラベルが読めたら注記するだけの検知)の同じ型の別の形
- 追記(2026-12-14・探索 r3。同じ型の別のフレームワーク・OS。どれも DSL の既定の経路・スクリーンショットで文字が描かれていないことを確認):
  - ①E2EX-Flutter(iOS・inapp-boost)の貼り付く見出し: 見出しの真裏の `#row_s_E6`(木の枠 0,170 402x16 = 上端の 16pt だけ見出しの下に残る)への `exist` / `textIs` が ✅(ilocal2 3/3・imax 2/2)。trace は `visibility-pass {stage: eligibility}` だけで ocrMs 0・guardMs 0・notes なし = 可視性の確かめが文字を読まずに通した。同じ状態の tap は「only 16 of its height is drawn」と警告して E6 に届く(描かれていないが押せる行)。RN の E6・CMP の E3 は同じ形で正しく赤
  - ②E2EX-Flutter・E2EX-RN(Android)の貼り付く見出し: `#row_s_C7`(Flutter 2/2)・`#row_s_C5`(RN)への `exist` / `textIs` が ✅(amax)
  - ③E2EY「スクロールで隠れるバー」(Android・縦): 下部バーの真裏の `#row_h_12`(Flutter 3/3 + 2/2)・`#row_h_13`(RN 2/2)への `exist` / `textIs` が ✅(alocal・amax)。同じ画面の E2EY-CMP は notRendered で赤・E2EY-Android(View)も赤 = フレームワークで判定が割れる
  - ④E2EX-RN(Android・横向き)の FAB 画面: 拡張 FAB「新規作成」の真裏に文字がほぼ隠れた `#row_f_03` への `exist` が ✅(aultra 3/3。同じ形の `#row_f_04` の textIs は赤。SUT の拡張 FAB が左端に出て崩れている)
  - ⑤E2EY-RN(Android)の A9: 畳んだシートに中心だけ覆われ、文字の上端の数 px だけ見える `#row_main_13` への `exist` / `textIs` が ✅(alocal 4/4。完全に覆われた行には注記が付く = 判定の境目)
  - 原因の観測(追記の分): ①は trace で可視性の確かめの eligibility の段で通したことまで観測(`StepExecutor+VisibilityPipeline.swift` の `stageEligibility` = 型・ラベルの足切りか、iOS の枠が文字の1行より低い `tooShortForText`。どちらで通したかは注記が無く分からない)。②〜⑤は材料不足

### OI-831 iOS(inapp-boost)で探索が端に着いた後の逆向きの掃き寄せの最中にアプリが消えると、失敗文は普通の「見つからない」で「the scroll area reached its end … Raising maxSwipes will not help」と言い、アプリが居ないことは ⚠️ 行だけ
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r1)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — 赤のまま。ただし本文の対処(端に着いた・横の棚を疑え)は従っても届かない
- 優先度: 低 — 帰属の誤り
- 費用: 軽 — 見込み: 掃き寄せの読みが何を返したかを trace で読めば分かれる

出典: 2026-12-14 の探索 r1 imax F1(M1Max の iPhone 18 Pro(iOS 27.2)-01/-02・E2E-iOS・5回中2回 = 消した時刻を起動の検知の 13 秒後・17 秒後にした回)・iultra F1(M1Ultra・E2E-CMP・1/1。結果 JSON は `failureKind=not-found`・`reason=content-unmoving`・`appCrash.evidence=processGone`)
- 観測: `exist("#row_99", scroll: .down)` の探索の途中に `simctl terminate`。早い時刻(8・11・14 秒)に消した3回は「The app under test is not running …」(本数つき)。掃き寄せの最中に消えた回だけ、本文が見つからないの文になる
- 原因の観測: 推測 — 掃き寄せの読みが in-app ブリッジの切断を失敗として受けずに「動かなかった」と数えたか、XCUITest の読みへ切り替わって別のアプリ(ホーム画面)の木を読んだか。`StepExecutor+ScrollSearch.swift` の途中の消失の門(1058 行付近)は木の持ち主が替わったときだけ立ち、iOS はプロセスの生死を聞けない
- 次の一手: 同じ手順で掃き寄せの最中に消し、結果 JSON の trace(掃き寄せの各読みの持ち主・要素数・読みの経路)を採る

### OI-834 E2EY-iOS「はみ出すシート」で、上端で切られて何も描かれていない行 `#row_ov_00`(木の枠 0,-30 402x60・中心 y=0)への `exist`(既定の `.visible`)が注記なしの ✅・`select` も空要素にならない
- 状態: 再現済み
- 確認: 58288748e(2026-12-14 の探索 r1)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — 押す・読む検証なら後で赤になる。exist だけなら緑のまま
- 優先度: 中 — 誤った緑
- 費用: 重 — 見込み・不確か: 描かれていない理由(シートの切り抜き・型 button で視覚の照合を走らせない)を分けてからでないと直し方が決まらない

出典: 2026-12-14 の探索 r1 ilocal2 F1(手元の iPhone 18 Pro(iOS 27.2)-04・inapp-boost・exist 4/4・select 1/1)
- 観測: `launchApp(); tap("#nav_overflow_sheet", scroll: .down); tap("#btn_open_overflow")` → `exist("#row_ov_00")` ✅。`exist("#row_ov_00", visibility: .hidden)` は「cannot tell whether id=row_ov_00 is drawn: 1 of 1 match(es) could not be checked」で赤。simctl の screenshot ではその位置に行は無く、白いシートと灰色の帯だけ。「はみ出し 00」の文字は画面のどこにも無い(01〜05 は下に描かれている)
- 原因の観測: 材料不足 — 幾何は中心が画面の上端ちょうどで外と言えず、型が button なので視覚の照合を走らせない側に倒れたと読めるが、判定の内部(どの段で「描かれている」に倒れたか)は採っていない
- 次の一手: 同じ画面で trace(可視性の段・幾何の判定)を採り、シートの枠(切り抜く容器)が木にあるかを見る。あれば切り抜きの判定で外せるかを既存の SUT の全数で確かめる(MN-108)
- 関係: 1f85d14fe(「ボタン・画像は判定できない一致を採る」の仕様の帰結)

### OI-801 RN の iOS(inapp-boost)でポップアップメニューに覆われた裏の文字への `textIs` が、3回中2回は「文字が薄い(コントラスト 1.15:1)」と事実と違う帰属で赤、1回は可視性検証が走らず(guardMs 0・ocrMs 0)注記なしの緑
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — 緑の回は覆われた文字を見えたと言う(1/3)。メニューを閉じてから確かめれば避けられる
- 優先度: 中 — 誤った緑(低率)+ 事実と違う帰属
- 費用: 重 — 見込み・不確か: 可視性検証が走らなかった理由が足跡に残らない

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r2 ilocal F1
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01・E2EX-RN「メニュー」・縦・load1 10.4: `launchApp(); tap("#nav_menu", scroll: .down); tap("#btn_open_menu"); exist("#menu_item_copy")` → `select("#txt_menu_result").textIs("menu=none")` → `exist("#menu_item_copy")`。run-20261213-034349-bc29631a・run-20261213-034600-020f4627 は ❌「text visibility check failed … the on-device model read "100%" … drawn with a contrast of only 1.15:1 … too faint for a person to read … OCR found no text there」。run-20261213-034505-c07d4f1f は textIs ✅・notes なし・guardMs 0・ocrMs 0・durationMs 24(後の exist も ✅ = メニューは開いたまま)
- 別の手段: 失敗時の木で `#txt_menu_result` (16,184 370x17)・メニューの面 `#menu-surface` (16,132 128x160)(木の順で後ろ = 手前)。絵ではメニューが文字の左端を覆い、枠の残り(x>144)は白 = 文字は左寄せで丸ごとメニューの下(薄い文字ではない)
- 原因の観測: 材料不足 — 赤の回はメニューの面の一様な背景を文字の薄さと数えた筋(OI-753 と同じ型)と推測。緑の回で検証が走らなかった理由は trace に無い
- 直し方: 原因を測る — 可視性検証を飛ばした回に、どの門で飛ばしたかを足跡に残す口を足し、同じ手順を反復して緑の回を採る。赤の回は、中心を覆う手前の要素(`OcclusionGeometry`)があるときに「薄い」と言わず覆いを名指す形を検討する
- 関係: OI-753(バーの裏を「薄い文字」と言う)のポップアップメニューの形。緑の回は不明
- 観測(2026-12-13・要測定の周・M1Max iPhone 18 Pro・6周で赤 5・緑 1。メニューを閉じた同じ `textIs` は 6/6 緑): 赤の回はメニューの面が文字枠の左 128pt を覆い、切り抜きもその面の色(FM は「100%」と読む。「薄い」がこの面を含めた切り抜きから出たのは推測)。覆いの中心は文字枠の外なので中心で名指す判定(`OcclusionGeometry`)では言えない。緑の回は `guardMs` 0・`ocrMs` 0・trace 空(run.json は `guarded: 7`)= `stageEntry` の後の注記の無い早期の降り口のどれかで降りたが記録に無い
- 測る口を足した(2026-12-13): 注記の無い早期の降り口(`.pass(.keep)`・`entry` 以外)で trace `visibility-pass`(`stage` = 段の名前)を1行残す。次の一手: 同じ手順を回して緑の回の降りた段を採る

### OI-825 Android の横向きで背面を操作できる半分のシートを開いたまま、シートの裏にある背面の行への `tap(…, scroll: .down)` が ✅ なのに押した結果が出ない(撃つ前の覆いの確かめが「覆いなし」= `retaken-clear`)
- 状態: 再現済み
- 確認: 2026-12-13 の作業ツリー(寄せがシートを伸ばす件の直しの後)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — 押した後に結果を確かめるシナリオなら赤になる
- 優先度: 高 — 誤った成功(押していないのに ✅)
- 費用: 重 — 見込み・不確か: どの要素が押されたか(タップの座標・シートの当たり判定)が分かっていない

出典: 寄せのドラッグがシートを伸ばす件の直しのデバイス確認(2026-12-13・M1Ultra Pixel 10 Pro(Android 17)・E2EY-Flutter の A9)
- 観測: ミニプレーヤーで sheet=half → 横 → `tap("#row_main_12", scroll: .down)` が ✅ だが `#txt_player_result` は `player=none` のまま(横・縦とも 1/1・3秒待っても同じ)。寄せた後の対象は横で `0,939 2856x168`(中心 y≒1023 はシートの枠 886〜1280 の内側)なのに `retaken-clear`。覆いとして見ているのは `#queue_row_00` だけ。直す前は寄せがシートを全開へ伸ばし、`#queue_row_03` が中心を覆って赤だった(寄せの帯からシートの枠を外す直しで副作用が消えた後に出た)
- 原因の観測: 材料不足 — タップの座標と、それを受け取った要素(シートの余白か行か)を採っていない。Flutter の Android は木に塗り順が無く、手前は `semanticsConfirmedCover`(VM サービスの答え)に頼る
- 次の一手: 同じ手順で、撃った座標(trace)と VM サービスの当たり判定の答え・撃った直後のシートの状態を採る。シートの面が対象の中心を覆うのに確かめが言わない経路を特定してから直す(型・深さで手前を補わない = fm-occlusion.md)
- 関係: 寄せがシートを伸ばす件(2026-12-13 に直した)の後に見えた形。OI-716(シートの裏で found と止まる)・OI-170 の近縁

### OI-781 xcuitest モードで、アラートを出したままの裏への `exist(waitSeconds:)` の赤が、直前の tap のアラートを無視して「clickable に覆われたせい」と帰属する(型名だけの包みを覆った相手と名指す)
- 状態: 再現済み
- 確認: f60aeafe9(2026-12-11)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — 文言だけ(赤は正しい。事実と違う帰属)
- 優先度: 低 — 文言
- 費用: 軽 — 見込み: 直前の tap で `coverSuspect` が型名 clickable を選んだ理由を木で測る。不確か: 木は採っていない

出典: 探索的テスト(2026-12-11・版 f60aeafe9・`_work/explore-20261211/`)の r2 ilocal F2
- 観測: 手元 M2Ultra iPhone 18 Pro -02・E2EX-iOS のダイアログ画面・xcuitest(3/3。inapp-boost 1/1 は出ない・アラートを閉じた後の exist の赤も出ない = アラート表示中だけ): `tap("#btn_alert")`(アラート表示)→ `exist("#btn_prompt", waitSeconds: 1)` ❌ `element not found: id=btn_prompt (timeout 1s) (when the preceding tap id=btn_alert was fired, clickable overlapped the target's centre on this device, so the touch may have landed on clickable instead)`。アラートは出ていてタップは効いており(要素一覧に alert "確認"・キャンセル・OK)、「clickable」はダイアログ画面の SwiftUI の木の型名だけの行(`[203] clickable (-105,359 370x52)` と並ぶ素の包み)
- 原因の観測: 材料不足 — `coveredTouchHint` の `coverSuspect` が型名 clickable を名指す文は `StepExecutor+TapDiagnosis.swift:264` で組まれる。なぜ直前の tap で `coverSuspect` が clickable になったかは木を採っていない
- 直し方: 原因を測る(直前の tap の後の木と `coverSuspect` の入力を取る)。期待は、アラートが出ていることを言う(同じ画面の素の tap は 3c382348f で名指す)・型名だけの包みを「覆った相手」と名指さない。直しとの関係は不明(深掘りしていない)
- 追記(2026-12-11・探索 r3 ilocal F3): 材料 — **アラートと無関係**。ダイアログを出さない静的な文字の `tap("#txt_dialogs_result")` の後の `exist("#nothing_zz", waitSeconds: 1)` でも同じ帰属が出る(xcuitest・縦 1/1・横は出ない・inapp-boost は出ない)。xcuitest の木(-03・縦)には遷移前のホームの一覧が `[397] collectionView scroll (-121,0 402x874)`・`[409] clickable (-105,148 370x52)`・`[417] clickable (-105,252 370x52)` … のまま残り(視差で左へずれた前のページ)、`#btn_alert` の中心 (59.5,193) は行 [409] に、`#btn_prompt` の中心 (59.5,263) は行 [417] に入る。横向きは前のページの行が画面の外へ出るので出ない。`coverSuspect` を立てた経路(PreTouch の当たり判定・帯・描かれた覆いのどれか)は trace に出ず材料不足 —— 次の一手は、失敗時に覆いの疑いを立てた経路を trace に1行足す
- 追記(2026-12-11・探索 r3 ilocal F4): 同じ exist の赤で、入力つきアラート(`#btn_prompt`)の裏への `exist` はキーボードの案内(`hideKeyboard()`)がアラートを閉じる案内より先に出る(xcuitest 1/1)。exist の理由の連鎖でキーボードがアラートより先に立つ順の問題と思われる(コードは未読)
- 材料(2026-12-11・探索 r4 iultra・xcuitest・E2EX-iOS・-01・2/2): アラートの無い `tap("#txt_dialogs_result")` の後でも同じ「clickable に覆われた」の帰属が出る(アラートがあるときは帰属の後ろにアラートの名指しが付く)。失敗時の要素一覧(10 行)に `clickable` は1行も無い。`ft_snapshot` ではホームの木の各行 `button id=nav_*` と同じ枠の id もラベルも無い `clickable` が兄弟に並ぶ(前の画面の木)。結果 JSON に覆いの推定(`coverSuspect`)の経路が出ない(tap 行は `cover-drawn-check: own-text-readable` だけ・exist 行は `covered-touch-before-failure` だけ)= 経路を trace に出す口が次の一手。原因は材料不足のまま

### OI-782 一覧のあるダイアログ(View の MaterialDatePicker の年の選択)で `ft_scroll_to` すると、一覧は実際に動いたのに「moved 0 of 2856」と言う(基準が画面の高さ)
- 状態: 再現済み
- 確認: f60aeafe9(2026-12-11)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — 文言だけ(数値が事実と違う)
- 優先度: 低 — 文言・MCP
- 費用: 軽 — 見込み: 関所が閉じ込めた一覧を量る基準に使う1箇所。不確か: 原因は推測

出典: 探索的テスト(2026-12-11・版 f60aeafe9・`_work/explore-20261211/`)の r2 aultra F2
- 観測: M1Ultra Pixel 10 Pro -01・E2EX-Android の日付ピッカーを開き「2026年1月」(年の選択・`#mtrl_calendar_year_selector_frame` = scroll)を押した状態(3/3): `ft_scroll_to #nope maxSwipes:2` → `[search: round 1: not in the tree (moved 0 of 2856); round 2: … (moved 0 of 2856)]` + `content was still moving when the last swipe was used`。`ft_snapshot` では年の表示が 2026 近辺 → 2044〜 → 2065〜 へ大きく動いていた。基準の 2856 は画面の高さで、一覧の高さ(1848)でも枠でもない。DSL の同じ探索の文言は未確認(同じ関数の記録なら同じ)
- 原因の観測: 推測 — `StepExecutor+ScrollSearch.swift:1165-1173` の extent が `scrollContainer(step:)` が nil のとき画面になる。関所の `confineTo` は `searchStep.scrollFrameRect` だけを書き容器を返さないのでは。行が入れ替わる年の格子では `contentReplaced` も効かず 0 になる、までは確かめていない
- 直し方: 原因を測る(関所が閉じ込めた回の extent の入力を trace に残す)。期待は、一覧の窓(関所が閉じ込めた list)で量る・動いたら「moved 0」と言わない。直しとの関係は不明(今日の変更ではない可能性が高い)
- 追記(2026-12-11・探索 r3 aultra F1): 「moved 0」の原因を観測 —— 年のセルに id が無く(`[95] staticText "2026" (244,732 264x156)` 等)、共通の id の要素は動かない部品(`mtrl_picker_header_*`・`month_navigation_fragment_toggle` 等)だけなので `measuredTravel` が 0。`scrollFrame: "#mtrl_calendar_year_selector_frame"` を付けても(分母は 1848 になる)`moved 0` のまま = 分母とは別の原因。**同日に直した**: 共通の要素が動かず容器の中のラベルが入れ替わった読みは「moved ? … the labels in the scroll area changed, but no element that moved could be matched with the previous read」と書く(Emulator の同じ画面で確認)。残るのは分母が画面の高さ(2856)になる件(枠なしでは `scrollContainer(step:)` が容器を返さない)
- 追記(2026-12-11・探索 r3 aultra F4): 同じ族 —— 行が同じ id を共有する一覧(E2EX-RN の年の一覧 = 各行 `android:id/text1`)で、探索の記録が各行を前の木の先頭の行と組んで「content went down」と逆を言っていた(同日に、id を共有する要素は id とラベルの組が1つだけのときその組で組むよう直した)。同じ画面の maxSwipes 1 の逆向きの掃引が開始位置を 10 年ぶん通り越すのに「stopped at its limit before it returned to the position the search started from」と言う形(3/3・約 30 秒)は残るか未確認。推測: 掃引の `reverseSweepCrossing`(`StepExecutor+Settle.swift`)は木の中で1つだけの id しか組まず、行が全部 `text1` の一覧では越えた量が常に 0 = 開始位置を越えても気づかず上限まで掃く(同じ族)。直した版で同じ手順を回し、残るなら掃引の入力を trace に出して確かめてから直す
- 状態の更新(2026-12-11): 「moved 0」の半分は直した。分母の件と上の掃引の件が要測定
- 追記(2026-12-11・探索 r4): ①直しの退行を直した — 04c0446ef で id を共有する行を組まなくした結果、RN の年の一覧(各行 `text1`・1払いで 13〜14 行進み窓は 8 行)の飛び越しを数えず、一覧にある年を「見つからない」と赤にした(alocal F1・下向き 7/12)。id を共有する行の中で、動かなかった物を外したラベルが1つも共通しない読みを飛び越しと数えるようにして 6/6 見つかる(id の無い一覧・その場で書き換わる表示は従来どおり数えない)(最初の1本で飛び越した年 = 2036 は逆向きの掃引で見つかり約 70 秒)②鍵の無い木でラベルと枠が前の読みと同じなら「moved 0」と書く(Flutter のピッカー = imax F4・amax F2)③逆向きの掃引が開始位置を約 3 行(500px)通り越して止まるのに「back to where the search started」と言う形が Flutter の E2E の一覧でも 3/4(amax F4)= この項目の「掃引」の残り

### OI-783 `ft_scroll_to` が、ダイアログの中に一覧が無い同じ形でも、CMP の日付ピッカーでは断らずに実際に 2 回スワイプし、View・RN の日付ピッカーは「no scroll was sent」で断る
- 状態: 再現済み
- 確認: f60aeafe9(2026-12-11)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — ダイアログの中を探すなら先に `ft_snapshot` で一覧の有無を見る。害は観測していない(月は動かなかった)
- 優先度: 低 — MCP だけ・判定の割れ(動かしてよいかの扱い)
- 費用: 重 — 見込み・不確か: CMP の窓が一覧を持つと見られた理由が未確認。関所の判定は全 SUT の確かめが要る

出典: 探索的テスト(2026-12-11・版 f60aeafe9・`_work/explore-20261211/`)の r2 aultra F3
- 観測: M1Ultra Pixel 10 Pro -01・E2EX-CMP(com.ftester.e2ex)の日付ピッカー(窓 frame 0,618 1280x1704)(1/1 = 未反復): `ft_scroll_to` が「2 swipe(s) … nothing moved at all during the search」でスワイプを送った。E2EX-Android(View)・E2EX-RN の日付ピッカーは「no scroll was sent: the swipe would start inside the dialog window but not on a list in it, so it would move the dialog's own controls, such as a clock face or a picker」で断る。CMP のカレンダーも「dialog's own controls」なのに関所が通した(月は動かなかった)
- 原因の観測: 観測済み(2026-12-11・探索 r3 aultra F2・amax) — CMP の日付ピッカーの窓は `mAttrs={(0,0)(fillxwrap) …}`・`fl=DIM_BEHIND SPLIT_TOUCH …`・`Frames: frame=[0,618][1280,2322]`(画面 1280x2856。横向きは `[156,156][2856,1208]` で右端が画面の縁)。View の日付ピッカーは `wrapxwrap` で左右が縁から離れる(frame 52,576 1176x1788)。関所の入口 `ScrollStartCover.searchStartLeavesFloatingWindowLists` は `floatingWindow(in:)`(`ScrollStartCover.swift` の「左右とも `fullScreenTolerance` = 2px より縁から離れた窓」)が nil だと通すので、全幅の窓は関所の外になる。同じ窓を `ft_tap` の断り(dumpsys の窓の行)は「the app's own dialog window」と名指して断り、DSL も撃った後の注記で窓を名指す = 窓は数えられているのに撃つ前の関所だけが通す(MCP 縦横 2/2・DSL 1/1)。r2 aultra F5(CMP のモーダルボトムシート = 全面の窓)も同じ入口
- 直し方: 全幅でも上下が縁から離れていて、窓の行(`ownWindowLinesOffPool` の `own`)がアプリ自身のダイアログと申告する窓は関所に掛ける案。分割画面・横向きの縁の窓を誤って掛けない確かめ(全 SUT の窓を横向き込みで)が要るので費用は重のまま。期待は同じ形(窓内・一覧なし)は同じ扱い
- 再発(2026-12-11・探索 r4 aultra F1・DSL 2/2・MCP 1/1): E2EX-CMP の日付ピッカーへの tap / exist の scroll: で、DSL の失敗文は窓も「swipe can dismiss」も言わず、MCP は「close the dialog first」の後に従えない「direction: .up」「scrollFrame:」を続ける(DSL と MCP が割れる)。`startNote` / `outsideWindowNote` は「始点が全面の押せる要素の上」「始点が前面の窓の外」のときだけで、幅いっぱいの窓で始点が窓の中の形に当たらない(観測済み・コード)

### OI-784 Flutter・RN(iOS・inapp-boost)の探索の失敗文の `[search: …]` に、同じ round 番号・同じ移動量の行が 2 回並ぶ(払い直した行か同じ読みの転記か文言から区別できない)
- 状態: 推測
- 確認: f60aeafe9(2026-12-11)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — 文言だけ
- 優先度: 低 — 文言
- 費用: 軽 — 見込み: 払い直しの行に印を付ける(例: retry)か重複を1行にまとめる。不確か: 結果 JSON の trace を未確認

出典: 探索的テスト(2026-12-11・版 f60aeafe9・`_work/explore-20261211/`)の r2 imax F1
- 観測: M1Max E2E-Flutter -02・E2E-RN -01(iOS・inapp-boost・縦・SCROLL 画面 `#nav_scroll`)で `tap/exist("#row_99", scroll: .down, maxSwipes: 2)`(各 2/2)→ `[search: round 0: not in the tree; round 1: not in the tree (moved 376 of 874, content went up); round 1: not in the tree (moved 376 of 874, content went up); round 2: … (moved 376 of 874 …)]`。CMP は round 0/1/2 の3項で重複なし(moved 462 of 874)。本文は「after 3 scroll(s) (more than maxSwipes 2 …)」で、3本送った事実と整合するので数え間違いではなく「動かなかった払いは同じ回番号で払い直す」(`StepExecutor+ScrollSearch.swift:1221` のコメント)の形と思われる。ただし払い直した行の moved が直前と全く同じ数字で、2回動いたのか同じ読みの転記か文言から区別できない
- 原因の観測: 材料不足(結果 JSON の `trace` を未確認)
- 直し方: trace を読んで払い直しの行かを確かめる。期待は払い直しの行だと分かる(例: 「retry」)か、重複を1行にまとめる。直しとの関係は不明(62651bf9c 以前からかは未確認。HEAD 対照は未実施)
- 追記(2026-12-11・探索 r3 imax F1・alocal F2・amax): 材料 — **転記ではなく、実際に送った別々の払いの読み**。結果 JSON の `failedSteps[0].trace` で、Flutter(iOS・inapp-boost)は `read r0 top=row_01` → swipe → `read r1 top=row_07` → swipe → `read r2 top=row_14` → swipe → `read r2 top=row_21`(払い 3 本・`scroll-search-end swipes 3`)。maxSwipes 1 では重複せず、4 では文が round 1,1,2,2,3,4。Android でも同じ(E2E-RN の Modal・E2EX-Android のシート・E2EY の入れ子 5/5。1本が領域の約半分以下しか動かない払いだと round が進まない = `ScrollSearchBudget` の端数の数え方)。**文の round 番号は trace の round の札より1つ遅れる**(Flutter: 文 1,1,2 / trace r1,r2,r2)。直しは「払い直し(端数で round を進めなかった追加の送り)の行に印を付ける」と「文と trace の番号を揃える」の2つ。imax の「moved 376 は上限の値」は、trace の `moved=5`(行の数)と単位が違うだけの可能性があり未確定
- 再発(2026-12-11・探索 r4 iultra): iOS の inapp-boost で同じ round の行が2回並び、`moved N of 874` の N が round をまたいで同じ値(r3 imax F1 と同じ = 容器の上限の値)

### OI-582 Android(CMP)の ModalBottomSheet を開いたまま、裏の対象を `tap(scroll: .down)` で探すと、探索の払いがシートを閉じ、閉じたことを言わず「見つからない」で赤(終わったときには対象が画面に出ている)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — シートの中の行は `tap("#row_sheet_20", scroll: .down)` で押せる(1/1)。裏の対象は先にシートを閉じる
- 優先度: 中 — 赤になる側だが、失敗文が事実と違い(対象は今見えている)、画面を勝手に変える副作用とシナリオの時間 26 秒を残す
- 費用: 重 — 見込み・不確か: 払いのどれが閉じたかが未観測。暗幕は全面でなく `シートを閉じる` (0,1488 1280x1368) だけ

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の alocal F2
- 観測: E2EX-CMP(emulator-5554・縦)のボトムシートを開いたまま `exist("#btn_open_sheet", scroll: .down, maxSwipes: 2)`・`tap(同)`・`tap("#btn_back", scroll: .down)` が DSL 2/2・MCP 3/3 で `FAILED (25980ms): element not found after 2 scroll(s) … then a reverse sweep of 7 slow drag(s) … also found nothing … [search: round 1: not in the tree (moved ? of 2856 — the content was replaced …)]`。失敗時の木は `#txt_sheet_result` = `sheet=dismissed`・`#btn_open_sheet` (48,492 399x144) が見えている = シートは払いで閉じられ、対象は画面にある。文は「見つからない・逆向きを探せ」で事実と合わない。View(E2EX-Android の BottomSheetDialog)の同じ手順は 1/1 でシートが残り、払いはシートの中の一覧を送って失敗文がその容器を案内する(View の `.up` / 横向きの形は、払いで閉じたら探索を止める直しの対象)
- 原因の観測: 材料不足 — round 1 の「content was replaced」(1 本目の後に木が入れ替わった)までは照会の答えにある。どの払いが閉じたかは未観測。木では暗幕「シートを閉じる」が (0,1488 1280x1368) で全画面でないので、DR-249 の注記(全面を覆う押せる要素の上の始点)も出ない
- 直し方: 原因を測る(払いごとの始点と前後の木を trace に残して取る)。Android の覆いの見張り(払いの後に覆いが閉じたら止める = `ScrollSearchVerdict.androidCoverAtSearchStart`)は浮いた窓と全面の暗幕だけを控えるので、暗幕が全面でないこの形には効かない
- 追記(2026-12-08・探索 r1 amax F2): 再発 + 新しい材料 — M1Max の Pixel 10 Pro(Android 17)-02・E2EX-CMP のボトムシート・縦・シートを開いたまま `tap("#btn_open_sheet", scroll: .down, maxSwipes: 3)` が 38 秒かけて failed(1/1)。trace(run fef1d26e の Amax8_X覆い.S0020): 払い3回はシートの中の一覧を送り(r1〜r3 とも top=txt_sheet_title)、続く `[reverse-sweep-drag] drag 640,1980>640,2412` ×10 のうち9回目の後の読みが `read back9 top=none ids -10 +4`(シートが閉じた)、その後さらに10回目を裏の画面へ撃って `back10 ids -0 +0`、終わりは `reason=max-swipes reverseSweepDrags=10`。失敗文は「… found nothing back to where the search started, so the screen is left at the swept-back position …」+「Raise maxSwipes (now 3) …」「… search with scroll: .up」で閉じたことを言わない
  - 材料: 「どの払いが閉じたかは未観測」に対して、**閉じたのは本番の払いでなく戻しの払い(reverse-sweep-drag)の9回目**(trace の back9)。閉じた後も10回目を撃った。DR-277 の止めが戻しの払いの読みに掛かっていない仕組みの側はコードを読んでいないので推測
  - 関係: 同じ画面の `scroll: .up` で裏を押して ✅ になる形は 12/08 に直した(再生ケース oi612)(探索の始めに取っ手の `dismiss` の申告とアプリ自身のダイアログの窓で覆いを控える)。`.down` の始点はシートの中の一覧の上なので控えない = この項目は残る
- 再発(2026-12-09): r1 alocal(横向き)— E2EX-CMP(Android)の ModalBottomSheet を横で開いたまま `exist("#txt_sheet_result", scroll: .down, maxSwipes: 2)`(DSL・run f69794da S0030)/ `tap("#btn_open_sheet", scroll: .down, maxSwipes: 3)`(MCP・emulator-5556)が 25 秒前後で赤、払いはシートを伸ばして(moved 484〜502「content went up」)「Raise maxSwipes」「search with scroll: .up」と言う(2/2)。横向きは暗幕「シートを閉じる」が (0,0 2856x1280) の全面で、文は「the swipe started on clickable "シートを閉じる" — a full-screen touchable」とも言う(実際に動いたのはシート)
- 追記(2026-12-11・探索 r2 amax F1): 同じ画面で名指しが欠ける形 — M1Max Pixel 10 Pro -01〜-03・E2EX-Android(View)と E2EX-CMP のボトムシート・縦・btn_open_sheet 後に `tap("#zz_missing", scroll: .down)`(DSL 各 1/1・版 f60aeafe9)が約 54 秒かけて赤。失敗文は「element not found after 6 scroll(s) … Raising maxSwipes will not help. If the element is on that side, search with scroll: .up / … add a longer waitSeconds:」で、前面のアプリ自身のダイアログ窓を名指さない(同じ状態の scroll 無しの tap(2.7 秒)は「the app's own dialog window is in front … close the dialog first」と名指し、`notExist(scroll:)` は `absence-behind-modal` が付く。errorLogs には「Another window is in front of the app … (the app's own dialog window)」が出ている)。原因の観測: 失敗文の `failedSteps.detail` と errorLogs と scroll 無しの tap の detail の突き合わせまで(探索の失敗文を組む経路にダイアログの名指しが渡っていない。ソースは未読)。直しとの関係: c4b5e5102 の同型の別の形(OI-609 の追記と同じ型)
- 追記(2026-12-11・探索 r2 aultra F5): MCP の `ft_scroll_to` でも閉じる — M1Ultra Pixel 10 Pro -01・E2EX-CMP の `#nav_sheet` → `#btn_open_sheet`(ModalBottomSheet・窓 0,0 1280x2856・中の一覧は id 無しの `other scroll (48,1836 1184x960)`)で `ft_scroll_to #nope`(maxSwipes 1 で 2 回・2 で 1 回 = 3/3)が 18〜27 秒かけて「1〜2 swipe(s) + 5〜7 slow no-fling drag(s)」・「round 1: … moved ? of 2856 — the content was replaced」で赤。失敗時の木は `sheet=dismissed`(シートが閉じた)で、失敗文は閉じたことを言わず「No element in this tree declares itself scrollable, so the search swiped the whole screen」と言う(撃つ前の木にはシートの中の scroll 行がある・撃つ前の `ft_tap #nope` は同じ状態で「refusing: the app's own dialog window is in front」と断る)。追加の形(1/1): E2EX-CMP の `#nav_dialogs` → `#btn_action_sheet`(アクションシート)でも `ft_scroll_to #nope maxSwipes:1` が「moved ? of 2856 — no element in common with the previous read」だけで、撃った後の木は `sheet=cancel`。同じ操作で View(`#touch_outside`)・RN(`#modal-backdrop`)は「a full-screen touchable … was in front when the search began, and after 1 scroll(s) it was gone, so the search stopped … the swipe can close it」と閉じたことを言う(CMP だけ閉じる幕を全面の触れる物と数えない)。View(`#recycler_sheet_rows`)・RN(`#list_sheet`)・Flutter のシートは閉じない。原因の観測: 材料不足(撃つ前の木に `other scroll` があること・`ft_tap` は窓を名指せること・撃った後にシートが閉じていることまで。関所 `ownDialogSearchGate` が .clear を返した理由 = 窓の frame が画面全体で「枠の外の開始点」でも「一覧の外」でもないと見たのか、id 無しの scroll を一覧と数えなかったのかは未確認)。直しとの関係: 取りこぼしか既存か不明(62651bf9c / c43d51736 の「ダイアログの中に送れる一覧が1つなら」の判定が CMP の id 無し scroll を数えない可能性)。DSL の scrollTo が同じ関所を通るかは未確認。直すなら、少なくとも閉じたことを失敗文に書く

### OI-600 Flutter(iOS)の縦の一覧の端で、跳ね返り(±37〜49pt の上下の往復)を「まだ動いている」と数え、「端に届いていない・`maxSwipes` を上げよ」と言う(従えない対処文・空振り)
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — `notExist` の緑は正しい(端まで見ている)が「端まで見ていない」と注記する。`tap` は赤が正しい(対象は木に居ない)が対処文が従えず約 27 秒を空振りする
- 優先度: 低 — 文言(事実と違う帰属・従えない対処文)
- 費用: 重 — 見込み・不確か: 往復の出どころが未確認(整定後の木は不動)

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の ilocal2 F2・iultra F1
- 観測: ilocal2 F2(手元 -05・E2EY-Flutter の入れ子スクロール・縦向き・2 run で 6/6): `notExist("#card_zz_99", scroll: .down)` ×3 が `absence was verified only over the part that was swiped: the search used up its swipe limit without reaching the end of the scroll area — … raise maxSwipes or name the scroll area with scrollFrame:`(fell back to XCUITest)・`tap("#card_8_05", scroll: .down)` が `element not found after 14 scroll(s) … (the content was still moving when the last swipe was used, so the end was not reached … raise maxSwipes (now 8))`。足跡: `round 1: moved 563 (up); round 2: moved 287 (up); round 2: moved 48 (up); round 3: moved 48 (down); round 3: moved 42 (up); round 4: moved 42 (down); … round 8: moved 42 (down)` = 端に着いた後は同じ量の往復を交互に繰り返す。対照: 入れ子でない E2E-Flutter のスクロール画面の `notExist("#row_99", scroll: .down)` は注記なしの緑・同じ入れ子の横向き(1/1)は最初の notExist が注記なしの緑(縦向きだけ)
  iultra F1(M1Ultra -01(DSL)・-03(MCP)・E2EY-Flutter・7 回中 7/7): `tap("#card_6_03", scroll: .down)` が `element not found after 14 scroll(s) … raise maxSwipes (now 8)`・`moved 563 / 287` の後 `moved 42 went up / 42 went down / 45 up / 45 down …` を 12 回。追試: `tap("#nothing_zz" / "#card_9_05", scroll: .down)`(DSL 4/4 + MCP 1/1)・A12 の `MasonryGridView` の `tap("#nothing_zz", scroll: .down)` も同形(戻しの払い 8 回が上限で止まり開始位置に戻れない)。対照: E2EY-Flutter のホームの一覧・E2EX-Flutter のグリッド・貼り付く見出し・引っ張って更新の同じ探しは「reached its end … raising maxSwipes will not help」と正しく言う。入れ子の画面の横向き(08:05・1/1)は正しい。別の手段: 末端で `ft_swipe`(上)→ `ft_snapshot` を 3 回繰り返すと `棚 9` は毎回 (16,696)・`カード 9-00` は (16,720) で不動。`ft_swipe` の直後の読み(snapshotAfter)でも不動
- 原因の観測: 推測 — 整定後の木は不動・探索中の読みだけが交互に ±40pt = 末端の跳ね返り(iOS の Flutter の BouncingScrollPhysics)を整定前に読んで「動いた」と数えている筋書き(ilocal2: 読みの時機は未確認。iultra: 直後の読みでも跳ね返りは見えず単純な跳ね返りの読みではない可能性・往復の出どころは未確認)。`exhaustedWhileMoving` の判定(`StepExecutor+ScrollSearch.swift:334`)の入力は未確認
- 直し方: 原因を測る — 往復の各読みの時機と木を trace に残す。直すなら端での上下の往復(正味ゼロ)を「動いた」と数えず端と判定する(notExist の注記が付かない・tap の失敗文は「端まで送ったが無い」)
- 再発(2026-12-10・探索 r1 ilocal2): 別の画面の形 — E2E-Flutter(iOS・inapp-boost)のコントロール画面を横向きにして上端にいるとき、`select("#txt_slider", scroll: .up)`(対象は下)が上下の往復(moved 28〜33 down / up の交互)を「まだ動いている」と数え、15 本払って「Raise maxSwipes (now 8)」と言う。DSL 2/2(run-20261210-035120-54e249b9・run-20261210-041035-4b3f6ec1 の exist(scroll: .up) の形)・MCP ft_scroll_to direction: up 1/1(17 本・22.5 秒)。同じシナリオの RN は「nothing moved … search with scroll: .down」と正しく言う
- 再発(2026-12-10・探索 r3 im4): E2EX-Flutter(iOS・M4Max)の無限スクロールで存在しない `#row_i_105` を `scroll: .down, maxSwipes: 40` で探すと、端の跳ね返り(38〜44pt の上下の往復)を「まだ動いている」と数え 77 本・100 秒払って「Raise maxSwipes」(1/1・run 20261209-200905Z-308e1ac7 の Im43_A.S0090)。RN は 24 本で「端に着いた・上げても無駄」と正しい

### OI-626 Android(View)の入れ子スクロールで、縦の探索つきの exist が下端で縦に 1/3 ほどしか出ていない棚のカードで止まり、テキストの可視性検証で「見えない(notRendered)」と赤
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・デバイスで採る
- 運用: 回避可かは未確認 — 所見に避ける書き方は無い。tap の側は ✅(ジェスチャ帯の中を押した注記つき)
- 優先度: 中 — 普通の書き方で誤った赤(DSL 3/3)
- 費用: 重 — 見込み・不確か: 見切れに数えない理由(枠の切り詰め)が推測

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 alocal F3
- 観測: 手元 Pixel 10 Pro(Android 17)-01・E2EY-Android の入れ子スクロール・縦・DSL 3/3: `withScrollDown { exist("#card_8_02") }`・`exist("#card_8_00")` / `exist("#card_8_02")` → `exist ❌ text visibility check failed (on screen): present in the tree but not visually visible [notRendered] … observed=""`。失敗時の木 `#shelf_8 (0,2648 1280x136)`・`#card_8_00 (48,2660 420x124)`(本来の高さは 360)。スクリーンショットではカードの上端の帯だけが見え、文字は画面の下の外。MCP の `ft_scroll_to "#card_8_00"` も高さ 81〜88 の所で止まる(4/4)。`#card_5_00`・`#card_9_00` は全体が見える所で止まる(払いの止まり位置で棚が下端に掛かったときだけ・MCP 計 8 回中 6 回)。横向きでは `#card_2_00` が `(204,1199 420x9)` で `scrolled to`(3 回中 1 回)。横向きの `tap("#card_2_00", scroll: .down)` は ✅ だが注記で「the element lies entirely inside the Android bottom gesture band … the target is clipped to a thin sliver at the edge of its container」と言う。対照: CMP・RN・Flutter の同じ `ft_scroll_to` は見えるところで止まる = View だけ
- 原因の観測: 推測 — Android の木は見えている部分に切り詰めた枠を出すので、カードの枠(高さ 124)は画面にも `#shelf_8`(高さ 136)にもはみ出さず、`TapTargetGeometry.isClippedByViewport`(TapTargetGeometry+TouchAdvisory.swift)の比べ方では見切れに数えない筋書き。容器が棚か(OI-597 と同じ入口か)は未確認
- 直し方: 原因を測る — 止まった回の木で、カードの枠・棚の枠と見切れの判定の入力を取る(Android の枠の切り詰めは OI-484 の形)。直すなら縦の探索は対象を縦に見える位置まで寄せてから検証する

### OI-678 SwiftUI のメニュー項目・Picker(.menu) を tap した直後の in-app の整定が返った時点の木が 0 要素で、待たない読み(`waitSeconds: 0`)が「cannot decide」で赤
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 既定の待ち(`waitSeconds` を付けない)なら読み直して通る(既存の 04_メニュー は緑・既定の `ifCanSelect` も 4/4 緑)。赤は明示の `waitSeconds: 0` の検証だけ
- 優先度: 低 — 回避可(待たない読みだけ)。ただし誤った失敗
- 費用: 重 — 見込み・不確か: なぜ 0 要素か(メニューの窓が key のまま閉じかけている等)を見ていない

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 imax F2
- 観測: M1Max iPhone 18 Pro(iOS 27.2)-01・-02・E2EX-iOS(SwiftUI)のメニュー画面・inapp-boost(M1Max load1 35.5)。Menu 13/13: `launchApp()` → `tap("#nav_menu")` → `tap("#btn_open_menu")` → `tap("#menu_item_share")`(⚠️ activate did not fire -> synthetic touch・366ms)→ `notExist("#menu_item_copy", waitSeconds: 0)` ❌ `cannot decide absence: id=menu_item_copy — the screen tree had 0 elements at every read until the timeout`(読み 47ms)/ `select("#txt_menu_result", waitSeconds: 0)` ❌ 同文(`cannot decide the branch condition`)。失敗時の要素一覧は `screen: 402x874` だけ。スクリーンショットでは画面は描かれていて `menu=share`・「メニューを開く」・`fruit=none` が見え、メニューがフェードアウト中。項目の tap は効いている
- 別の形(6/6): `Picker(.menu)`(`tap("#field_fruit")` → `tap("バナナ")`)の直後の `select("#txt_fruit_result", waitSeconds: 0)` も同文で赤 = SwiftUI のメニュー系(UIContextMenu の窓)が閉じる途中の共通の形
- 対照: シートの選択肢・アラートの OK・アクションシートの項目の直後の待たない読みは 9/9 緑。E2EX-CMP(自前描画)のメニューで同じ 12 本は 12/12 緑 = SwiftUI のメニューだけ。メニューの後の既定の待ちの `notExist("#menu_item_copy")` は 3/3 緑だが所要 1647〜1912ms(空の木の間を待ち続けている)
- 期待: 操作の後の整定が返った時点で、描かれている画面の木が読める(0 要素の木で返らない)
- 原因の観測: 材料不足(症状 = 整定の直後の木が 0 要素・画面は描かれている、までは観測済み)。b1f2e3aad の直しの「木が静まるまで待つ」は自前描画(CMP 等)だけに掛かり、SwiftUI のメニューが閉じる途中は CA の整定だけで返っている、は推測
- 直し方: 原因を測る — 返った直後の木と窓の一覧を取り、0 要素の理由(別の窓が key のまま等)を見る。整定を待つ条件へ足す(空の木を「整定済み」と数えない)
- 関係: b1f2e3aad の同じ型の別の形

### OI-680 Flutter(iOS)の横向きで、キーボードを閉じた後の `type(…, replace: true)` が、欄の中身を消してから「キーボードの下で閉じられない — nothing was typed」で赤。失敗文は消したことを言わない
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — `clearInput` と置き換え無しの `type` を別のステップにすれば ✅(同じ前置きで 1/1 ずつ)。MCP の `ft_type replace` は打てる
- 優先度: 中 — 誤った失敗に加え、元の値を消した副作用を言わない(「nothing was typed」だけでは元の値が残っていると読める)
- 費用: 重 — 見込み・不確か: 消去の後の段が MCP と違う判定になる理由が材料不足

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 ilocal2 F1
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-04・E2E-Flutter のテキスト入力・横向き(874x402。この画面は横向きでスクロールせず下が溢れる = SUT の配置。キーボード (75,178 724x224) が出ると `#field_password (78,292 718x48)` は丸ごとキーボードの下)。DSL 1/1(run-20261209-040744-cb47c1ec の Ilocal29_FlutterKbd2.S0010): 縦で `type("#field_password","pw")` → `hideKeyboard()` → `rotateTo(.landscape)` → `type("#field_single","a")` → `hideKeyboard()` → `keyboardIsNotShown()` ✅ → `type("#field_password", "q", replace: true)` ❌ `the target's centre (437, 316) is under the soft keyboard and the keyboard could not be closed without side effects (tapping (127, 159) above the keyboard did not close it) — nothing was typed` / `The return key may close it … call pressEnter() before this step if that is intended`。結果 JSON の注記 `stale-ref-retried`・trace `main.clearInput 1074ms`。失敗時の要素一覧と絵は `password=`(直前は `password=pw`)・欄は空・キーボードは無い
- 追加の再現(run-20261209-041632-89832a5e の Ilocal29_FlutterKbd3): 横・`hideKeyboard` 後(`keyboardIsNotShown()` ✅)の `type(…, replace: true)` が 3/3 ❌ 同じ文言(`#field_password` "pw"→"q"・`#field_single` "ab"→"c")。3 回とも失敗時の要素一覧は `single=` / `password=` = 元の値は消えている。同じ前置きで `clearInput("#field_password")` だけ(S0030)は ✅・置き換え無しの `type("#field_password","z")`(S0040)は ✅ `password=pwz` = 置き換えの組み合わせだけが落ちる。DSL 合計 4/4
- 対照: -05 で同じ状態から MCP `ft_type #field_password "q" replace:true` → 「Typed: "q"」・echo `password=q`(1/1)
- 期待: 打つ(MCP と同じ)。打てないなら、置き換えのために欄を消した事実を失敗文に書く。「pressEnter() を先に」の対処はキーボードの無い状態から始まったステップには当たらない
- 原因の観測: 一部 — 置き換えの消去(clearInput が main で 1074ms)が先に走り、その押下でキーボードが出て欄が丸ごと下に入った後、打つ段が「中心がキーボードの下」で断ったことは trace と echo から観測。消去の後の段がなぜ MCP と違う判定になるかは材料不足
- 直し方: 原因を測る — 消去後の打つ段が MCP の経路と分かれる箇所を読む。直らないうちも、消した事実は失敗文に書く(事実の記録)
- 関係: OI-320(Flutter の iOS で replace 付きの type が焦点を得られず赤)の近い形(文言・条件が違う)。1821e423e・06dc726c1 の直しの周辺。06dc726c1 の縦の形は今回 S0010 で ✅ を確認

### OI-682 横向き・パスワード欄に焦点があるとき、キーボードの下の複数行の欄への `type` / `tap(…, scroll: .down)` が、探索の払い 1 本で欄をナビゲーションバーの下へ送り込み、「アプリの当たり判定が #BackButton に当たる」と断って赤(中心は BackButton の枠の外)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 素の `type`・焦点が数字の欄・縦向きは ✅。対象が単一行の欄なら ✅
- 優先度: 低 — 回避可。誤った失敗・事実と違う帰属(名指す相手が中心に無い)・従えない対処文
- 費用: 重 — 見込み・不確か: `/touchlands` が BackButton を答えた理由(バーの当たり判定が戻るボタンへ回る?)が材料不足

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 iultra F2
- 観測: M1Ultra iPhone 18 Pro(iOS 27.2)-02・-03・E2EX-iOS(SwiftUI)「入力の種類」・横向き・inapp-boost。パスワードに焦点・`scroll: .down` で 5/5(-02 で type 3 回・tap 1 回、-03 で type 1 回)。対照: 素の `type` 1/1 ✅・`scroll: .up` 1/1 ✅・焦点が数字の欄 1/1 ✅・姓の欄 1/1 ✅・縦向きのパスワード 1/1 ✅・対象が単一行の欄(`#field_bottom`・`#field_first`)の `scroll: .down` は各 1/1 ✅ = 横向き × パスワード欄の焦点 × 複数行の欄(textView)に限る。手順(run 20261208-191132Z-0a13cb59 ほか): `launchApp()` → `rotateTo(.landscape)` → `tap("#nav_inputs", scroll: .down)` → `type("#field_password", "abc")` → `type("#field_multiline", "a\nb", scroll: .down)` → `did not touch id=field_multiline: the app's hit test says a touch at its position lands on #BackButton, not on the target … Scrolling in the step's scroll: direction did not bring the target out.` / `If #BackButton is part of a sheet or panel, close or collapse it first; otherwise scroll the list until the target is clear of #BackButton`
- trace: `read r0 top=入力の種類@24` → `[swipe] swipe-up 437,282>437,101`(始点 y=282 はキーボードの枠の中)→ `read r1 top=txt_password_echo@8 … moved=5` → `scroll-search-end` `reason=found`・`elementFrame 84,44.7 706x64.3`・`swipes 1`。失敗時の木: `textView id=field_multiline (84,44 706x64)`・`navigationBar id=入力の種類 (0,24 874x54)`・`button "E2EX ホーム" id=BackButton (38,24 44x44)`。欄の y 78〜108 はバーの下に見えている(失敗時の絵でも下端が描かれている)。中心 (437,77) は BackButton の枠 (38,24 44x44) の外
- 払いの行き過ぎ: 払う前の木(MCP)は `#field_multiline (84,226 706x64)`・キーボード `(75,178 724x224)`・バーの下端 78 = 欄が丸ごと入る窓は y 78〜178 の 100pt(欄の高さ 64)。払い 1 本(437,282→437,101 = 181pt)で欄の上端は 226 → 44.7 へ約 181pt 動き、窓を通り越してバーの下へ入った(必要な移動は 48〜84pt)
- 期待: 払いで行き過ぎたなら戻す/見えている部分を押す(素の type はそれで ✅)。断るなら中心に居る相手(ナビゲーションバー)を言い、対処は「反対向き(`scroll: .up`)」を言う。「シートやパネルなら閉じよ」は BackButton に従えない
- 原因の観測: 観測済み(断りの経路まで)— `Sources/FTCore/StepExecutor+PreTouch.swift:529-538` の `/touchlands` の答えが中心 (437,77) で BackButton を返し、`touchLandsOnUnrelatedElement` がそれで断った(文言がこの分岐のもの)。払いの行き過ぎは観測済み。BackButton が答えられた理由は材料不足
- 直し方: 原因を測る — 払いの距離を窓の高さで抑える箇所(払いの行き過ぎ)と、`/touchlands` の答えが中心でなくバー全体を指す理由を測る
- 関係: 1821e423e の直しの近傍(キーボード × 探索)。「nothing moved」の形は別件(直した)
- 追記(2026-12-09・探索 r2 imax): 別の形 — 焦点が下の欄(パスワード欄ではない)にあるときも出る。M1Max iPhone 18 Pro -02・E2EX-iOS・横向き・1/1: `type("#field_multiline", "p\nq", scroll: .up)` が「the app's hit test says a touch at its position lands on #BackButton」で赤(欄 (84,29 706x64) の中心は BackButton の枠 (16,62 44x44) の外)。「横向き × パスワード欄の焦点 × 複数行の欄」の限定は外れる(`scroll: .up` でも出た)。運用欄の回避は `scroll: .up` が今回の赤で崩れたので外した
- 追記(2026-12-10・探索 r1 iultra F1): 別の形 — 払いを経ない素の `type`・単一行の欄でも出る(OI-682 の「素の type は ✅・単一行の欄なら ✅」の限定が外れる)。M1Ultra iPhone 18 Pro(iOS 27.2)-01〜-03・E2EX-iOS「入力の種類」・横向き・inapp-boost: `type("#field_bottom", "zz", scroll: .down)`(キーボードが出たまま・一覧は下端へ)→ `exist("#field_auto")` ✅(注記なし)→ `type("#field_auto", "Ja")` ❌「did not touch id=field_auto: the app's hit test says a touch at its position lands on #BackButton …」6/6。`scroll: .up` を付けても 2/2 で同じ赤 +「The search never moved the content … (e.g. one scroll in the step's direction)」(対象が最初から木に居て探索が「見つかった」で即終わる = ツールがその向きに送っていないのに送れと言う)。`type("#field_first", "up", scroll: .up)` も 5/5 で同じ形(探索が欄をバーの下端ぎりぎりで止めた = 払いの行き過ぎと同じ)。失敗時の木 `textField id=field_auto (78,53 718x34)`・`navigationBar (0,24 874x54)`・`BackButton (38,24 44x44)` = 中心 (437,70) は BackButton の外。欄の下端 y 78〜87 は見えている(絵で確認)。xcuitest モードの同じ素の type は 3/3 で「another input field (#field_bottom) changed instead … not re-sent」で赤(焦点のある別の欄に "Ja" が入る副作用が残る)。原因の観測: 断りの経路(`touchLandsOnUnrelatedElement`)まで観測・`/touchlands` が BackButton を答える理由は材料不足(OI-682 と同じ)。`exist` と `type` で「見えている」の判断が割れる点も期待に足す
- 関係(2026-12-11・OI-777 の読み): 同じ根 — SwiftUI の木に z が無く、縁のバーの判定(`edgeBarCoveringCentre`)が飛んで found になる。断りが BackButton を名指す理由(`/touchlands`)は別件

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
- 原因の観測: 一部 — 症状は trace・絵で観測済み。type が断った理由は `ACTION_SET_TEXT accepted 0 times`・`nothing was read back` の文言まで(焦点の節の木は取っていない)= 材料不足
- 直し方: 原因を測る — 4a の横向きで secure 欄に焦点があるときの accessibility の木(焦点の節)を取り、`no-input-focus` を返す条件を読む
- 関係: OI-378・OI-648 の近縁(どちらも別の形)

### OI-695 前のシナリオが `home()` / `terminateApp()` で終えた後・アプリをクラッシュさせて終えた後、`launchApp()` を書かない次のシナリオの最初の操作が約 57 秒待った後「Cannot reach the driver … Check: fleetest bridge up」で赤になり、run は「ブリッジに届かない」として再キューする(同じシナリオの中なら即座に「前面に居ない・launchApp() せよ」と正しく言う)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 各シナリオの先頭に `launchApp()` を書く(docs の約束どおりの書き方)。書かないと約 57 秒のハングと再キューの空振り(再実行も赤)
- 優先度: 低 — 回避可。ただし事実と違う帰属・約 57 秒の損・再キューの空振り
- 費用: 重 — 見込み・不確か: 背面の判定の印がシナリオを跨いで引き継がれないのか、ブリッジの接続の扱い(背面のアプリは中断される)かを測る必要

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 iultra F3
- 観測: M1Ultra iPhone 18 Pro(iOS 27.2)-02・-03・E2E-iOS(SwiftUI)・縦・inapp-boost・M1Ultra load1 約 10。run 20261208-202648Z-ba2d5e44(Iultra9b_O): S0010 = `launchApp` → `tap #nav_async` → `home()` → `exist("#iultra_nothing", waitSeconds: 1)` で赤(文言は正しい: `The app under test is not in the foreground … Bring the app back first (tapAppIcon() or launchApp())`)→ S0020 = `tap("#nav_dialog")` から始まる(launchApp なし)→ `execution error: Cannot reach the driver (not running, or slow to respond). In inapp-boost mode the backgrounded app can be suspended, so TCP is accepted but no HTTP response comes back. Check: fleetest bridge up. The request timed out.`(S0010 のレポート 05:26:55 → S0020 のレポート 05:27:52 = 約 57 秒)。run は `🔁 Re-queued because of an unreachable bridge (1/1)`(run.json の workerAnomalies に cause bridgeUnreachable・kind requeued)。再実行の S0020 は間に S0030 の `terminateApp()` が走った後で `Connection to the driver was refused … the app under test most likely exited or crashed … check: fleetest bridge up` で赤・`retry limit reached`。同じ run の S0030(`terminateApp()` の後の exist)は即座に「this session stopped it … Launch it again」と正しく言う。S0040(前のシナリオが terminate したまま launchApp なしで tap)は `Connection … refused … most likely exited or crashed` で赤 → 同じく bridgeUnreachable で再キュー
- 2回目(run 20261209-053003 の Iultra9b_P・-03): S0010 は緑で終わる形(最後に `home()`)→ S0020 = `tap("#btn_delay_1")` から始まる → 同じ `Cannot reach the driver … The request timed out.`(S0010 の緑から S0020 の赤まで約 57 秒)→ bridgeUnreachable で再キュー → 再実行も `… The network connection was lost.` で赤 = 2/2(前のシナリオが緑でも赤でも出る)。E2E-CMP(iOS)の同じ形(Iultra9b_R・-03・05:37〜05:38)でも同じ文言・同じ再キュー = SwiftUI 2/2・CMP 1/1
- 事実: ブリッジは生きている(同じ run の中で直前・直後のシナリオが同じポート 8125 で動き、次の run も同じ in-app ブリッジを使えた)。アプリは前のシナリオが home() / terminateApp() で背面・停止にしただけ
- 期待: 対象アプリが前面に居ない・止まっているなら、同じシナリオの中と同じく即座に「前面に居ない / 止まっている → launchApp() せよ」と言う(57 秒待たない)。「bridge up」「crashed」と言わない。アプリが背面に居るだけのシナリオを「ブリッジに届かない」として再キューしない
- 原因の観測: 観測済み(症状・文言・再キューの記録まで)。背面の判定の印がシナリオを跨いで引き継がれないかは材料不足(同じシナリオの中では `home()` の印で即座に断る)
- 直し方: 原因を測る — シナリオの境界で「アプリの状態の印」(背面・停止)がどう扱われるかと、約 57 秒待つ読みの経路(`Cannot reach the driver` を作る箇所)を読む。印を引き継げないなら、読む前にブリッジの申告(アプリが前面か)を一度聞く
- 関係: OI-195(同じシナリオの中の home() の後の待ち)の別の形(シナリオを跨ぐ・文言が「ブリッジに届かない」・再キューを伴う)
- 追記(2026-12-09・探索 r3 im4 F3): 前のシナリオがアプリをクラッシュさせて終わると、`launchApp` を書かない次のシナリオの最初の `exist` が「Connection to the driver was refused … If the app has not been started yet, check: fleetest bridge up」で即座に赤になり、run は「unreachable bridge」として同じ台へ再キューして同じ赤をもう1回払う(5/5)。M4Max iPhone 18 Pro(iOS 27.2)-01・E2E-iOS(SwiftUI)・inapp-boost: Im49c_C.S0030 = `launchApp()` → `tap("#nav_diagnostics", scroll: .down)` → `tap("#btn_crash", scroll: .down)` → `tap("#btn_crash_confirm")` ❌「The app under test crashed … FTE2EIOS-2026-12-09-055300.ips」→ Im49c_C.S0040 = `exist("#tab_home")` ❌ 即座に「Connection to the driver was refused …」→「🔁 Re-queued because of an unreachable bridge (1/1)」→ 同じ台で同じ赤 →「retry limit reached」(run 20261208-205224Z-8dec46de)。`--broadcast` で -01/-02 に配った run(run-20261209-061239-cf4d8024)でも、クラッシュの後に回った launchApp なしの S0020・S0040 が両台とも同じ「unreachable bridge」で再キュー → 同じ赤(4/4)。home の形は約57秒待ったが、クラッシュの形は待たずに落ちる。期待: 前のシナリオでアプリが落ちたと分かっているレーンでは「アプリが動いていない(前のシナリオでクラッシュ)→ launchApp から始めよ」と言い、ブリッジの不達として再キューしない。原因の観測: 材料不足(再キューの判定がクラッシュの控えを見ていないことは run の記録から言えるが、コードは追っていない)。ツールは直前のシナリオで .ips まで掴んでいる
- 追記(2026-12-09・探索 r3 aultra の既知の形): Android の形 — `--broadcast` の run で、-02 だけ前のシナリオの途中に `adb shell am force-stop` でアプリを止めた(故障の注入)後、`launchApp()` を書かない次のシナリオ(Aultra9c_E.S0020)の最初の `tap("#tab_controls")` が「cannot resolve the locator … Without waitSeconds: … add waitSeconds: to this step」で赤(⚠️ でランチャーが前面とは言う)。同じ状態の前のシナリオの中の操作は「the app process … is not running … nothing was sent … Relaunch」と正しく言う。iOS の形と違い 57 秒待たず即座・再キューもしない(run 20261208-205613Z-093ae1c6・1回中1回)
- 追記(2026-12-13・探索 r2 iultra): iOS の Flutter・RN・CMP でも同じ(M1Ultra -01/-02/-03・inapp-boost・3/3)— 前の @Test が `home()` で終えた後、launchApp なしの次の @Test の最初の `select("#txt_session_count")` が「Cannot reach the driver … The request timed out.」で赤 → bridgeUnreachable で再キュー(run.json 20261212-182507Z-a9a373a7 の workerAnomalies)。Flutter の再キュー後は select ✅ だが `session=0`(間にアプリが起動し直されている)で赤 = 再キューが前の @Test の状態を捨てる

### OI-707 Flutter(Android)で `setSliderValue("#slider_volume", 75)` が「slider now reads "75%"」と言った直後の `select("#slider_volume").valueIs("75")` が「actual (no value)」で赤(setSliderValue は id の付いた入れ物の中のスライダーへ寄せて読むが、valueIs は入れ物を読む)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 値は echo(`textIs("volume=75")`)で確かめる。docs が「値は valueIs が読むもの(… Flutter の Android はラベルの "75%")」と言う書き方で赤になる
- 優先度: 中 — 誤った失敗(docs どおりの書き方が赤)。失敗文が中のスライダーの値を言わない
- 費用: 重 — 見込み・不確か: 中のスライダーの "75%" は value でなくラベルなので、寄せを valueIs に足しても読めない可能性(未確認)。判定は1箇所(`FTCore.SliderTarget` を MCP と共有)に置く必要

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r3 aultra F2
- 観測: M1Ultra Pixel 10 Pro(Android 17)-03・-02・E2E-Flutter のコントロール画面・縦。2/2(run 20261209-061537-1be83232 の Aultra9c_JFlutter.S0010): `tap("#tab_controls")` → reset → `setSliderValue("#slider_volume", 75)` ✅(`⚠️ slider now reads "75%"`)→ `select("#slider_volume").valueIs("75")` ❌ `value does not equal: expected "75", actual (no value)`。失敗時の木: `[15] other id=slider_volume (48,1452 1184x144)` と `[16] slider "75%" (825,1452 144x144)`(id は入れ物・値は中のスライダー)。echo は `volume=75`(動かせている)
- 対照: E2E-Android(View)・E2E-CMP は `valueIs("75")` / `valueIs("25")` が ✅(id がスライダー自身に付く)。MCP(-01・1/1): `ft_set_slider_value` は `slider [62] now reads "75%"` と中のスライダーを名指し、`ft_tap` の木は `[61] other id=slider_volume` / `[62] slider "50%"`(ラベルで value= の欄は無い。View は `slider id=slider_volume value="25" range=0-100`)
- 期待: setSliderValue と同じ寄せ(id の入れ物の中のスライダー1つ)で valueIs も値を読む。読めないなら、失敗文が「id は入れ物・中のスライダーの値は "75%"」と言う(今は (no value) だけ)
- 原因の観測: 観測済み(木 = 上の [15]/[16]。docs/commands.md の setSliderValue の行「id が外側の入れ物に付き中にスライダーが1つあれば、その中のスライダーを動かす」= 寄せは setSliderValue の中だけで、valueIs は select が掴んだ入れ物の value(無い)を読む)
- 直し方: ①中のスライダーのラベルが valueIs で読めるかを測る ②読めるなら寄せの判定を共有して valueIs にも使う ③読めないなら失敗文と docs(`setSliderValue` と `valueIs` の節・known_caveats)に入れ物の形を書く
- 関係: 「判定は1箇所」の取りこぼし(寄せの判定が setSliderValue と valueIs で割れている)

### OI-716 Flutter(iOS)で半分のシートを開いたまま、背面の一覧の下の行への `tap("#row_main_30", scroll: .down)` が、行が木に入った時点(シートの裏)で探索を止め、「Scrolling in the step's scroll: direction did not bring the target out」と事実と違う理由で撃たずに赤(一覧はまだ 7 行ぶん送れる。RN の同じ画面は ✅)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — `exist("#row_main_36", scroll: .down)` で先に送ってから tap する・シートを畳む。注記なしの `exist` ✅ は裏の行を ✅ にする(下の既知の再発)
- 優先度: 中 — 誤った失敗(「その向きに送っても出なかった」は送り続けていないので事実でない・対処「scroll the list until the target is clear」は scroll: .down を書いた手のままでは従えない)
- 費用: 重 — 見込み・不確か: `CoverClearAdvice` がどの枝に落ちたか・なぜ sameDirection にならなかったかが材料不足

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r3 im4 F5
- 観測: M4Max iPhone 18 Pro(iOS 27.2)-01・E2EY-Flutter(iOS)の A9 引き伸ばせるシート(sheet=half)・inapp-boost。2/2(Im49c_SFlutter.S0020・run 20261209-061939 と単独実行 scenario-20261209-062055-745): `launchApp()` → `tap("#nav_player", scroll: .down)` → `tap("#mini_player")` → `textIs("sheet=half")` ✅ → `tap("#row_main_30", scroll: .down)` ❌「did not touch id=row_main_30: the platform reports it cannot be hit at its position — #queue_row_03 is drawn over it … Scrolling in the step's scroll: direction did not bring the target out.」/「If #queue_row_03 is part of a sheet or panel, close or collapse it first; otherwise scroll the list until the target is clear of #queue_row_03」。結果 JSON の trace: `swipe-up … read r1 top=row_main_10 moved` → `swipe-up … read r2 top=row_main_20` → scroll-search-end `reason=found`・`swipes 2`・`elementFrame 0,734 402x56`。失敗時の木: 背面の一覧 (0,174 402x700) に row_main_25〜32 が見え、#list_queue (0,524 402x350) が上に重なる = 行はシートの上端(y 524)の下。一覧は row_main_39 まであり、まだ送れる
- 対照: 同じ画面で `exist("#row_main_36", scroll: .down)` で先に送ってから `tap("#row_main_30")`(scroll なし)は ✅(Im49c_T.S0010)= 同じ向きにもう少し送れば行はシートの上へ出て押せる。E2EY-RN(iOS)の同じ手順(Im49c_SRN.S0020)は ✅。同じ Flutter の画面で上の行 `tap("#row_main_25", scroll: .down)` は ✅(1/1)= 見つかった位置がシートの上か裏かで割れる。畳んだ後の row_main_39 は両 SUT とも ✅
- 期待: 見つかった行が覆いの下なら同じ向きにもう少し送って覆いの外へ出してから押す、または送り続けていない事実のまま「シートの下で見つかった・同じ向きにもう1回送れば出る」と言う(`CoverClearAdvice` の sameDirection の文)
- 原因の観測: 観測済み(trace の reason=found・swipes 2 で探索が止まっている。文は `Sources/FTCore/StepExecutor+PreTouch.swift:216/219` の `CoverClearAdvice` が sameDirection 以外(oppositeDirection / unknown)を返した枝)。どちらに落ちたか・なぜ sameDirection にならなかったかは材料不足
- 既知の再発(下の項目へも追記): OI-161 ④の RN の形(E2EY-RN で `tap("#queue_row_21", scroll: .down)` が背面の一覧を送って端まで行き「search with scroll: .up」で赤・1/1)・OI-387 の iOS の形(E2EY-Flutter で sheet=half のまま `exist("#row_main_30", scroll: .down)` と `select("#row_main_30").textIs("本文 30")` が行をシートの裏 (0,734) で見つけて注記なしの ✅・1/1。RN は行をシートの上へ寄せてから ✅ = 正しい。Flutter だけ裏で止まる = この項目と同じ「found で止まる」)・OI-628 の縦・RN の形(E2EX-RN のボトムシートで `tap("#row_sheet_17", scroll: .down)` が「element not found after 3 scroll(s) (nothing moved at all …)」+「close the modal」で赤・2/2。対象はモーダルの中なので「閉じよ」は従えない。スイートは `withScrollDown(scrollFrame: "#list_sheet")` で書いてある。E2EX-Flutter の同じ手順は ✅ 2/2)
- 関係: OI-161 の A9(半分のシートの中のキュー)とは別(こちらは背面の一覧の行)。`CoverClearAdvice` が sameDirection を返さない枝に落ちる形
- 関係(2026-12-11・OI-777 の読み): 一部同じ — Flutter(iOS)の木も z が無く、薄い残りの判定(tooThin)が飛ぶ。`CoverClearAdvice` の文言は別の原因

### OI-753 横向きで打った後に縦へ戻すと、`select("#txt_number_echo", scroll: .up)` が対象をステータスバー/ナビゲーションバーの裏に置いたまま払わずに止まり(「not visible: returned an empty element」の ✅)、続く textIs の赤は「文字が薄い(コントラスト 1.09:1)・モデルの読み "4:00" は薄い文字の読み違い」と言う("4:00" はステータスバーの時計)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 縦へ戻した後に `hideKeyboard()` してから探す、または検証の前に `scrollUp()`(確かめていない = 推測)。赤は誤った失敗の側(人は上へ送れば読める)
- 優先度: 低 — 誤った失敗・事実と違う帰属
- 費用: 重 — 見込み・不確か: 探索が払わなかった理由が未観測

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r1 ilocal F5
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01〜-03・E2EX-iOS(SwiftUI)「入力の種類」・load1 10〜11。`clearAppData` → `launchApp` → `rotateTo(.landscape)` → `tap("#nav_inputs", scroll: .down)` → `type("#field_number","123")` → `type("#field_bottom","xyz", scroll: .down)` → `rotateTo(.portrait)` → `select("#txt_number_echo", scroll: .up)`(5080ms・actions なし・「⚠️ not visible: returned an empty element」付きの ✅)→ `textIs("number=123")` ❌「text visibility check failed (on screen): present in the tree but not visually visible [textMismatch] the on-device model read "4:00" … contrast of only 1.09:1 … likely a misreading of faint text … OCR found no text there」(run 20261209-190140Z-0b784d4a)。初回 2/3・追試 3/3(run 20261209-190826Z 付近の S0040〜S0060・モデルの読みは "4:00"(時計)×1・"100%"(電池)×2)= 5/6
- 別の手段: 赤の直後の simctl の絵(-01)= キーボードが出たまま、"number=123" はステータスバー(時計 4:02)の裏に、"password_len=0" はナビゲーションバーの戻るボタンの裏にぼやけて見える。一覧の上にはまだ中身がある
- 原因の観測: 材料不足 — 探索が払わなかった理由(木に居るので「見つかった」で終わった筋 = 推測)は見ていない。"4:00" が時計であることは絵で確認
- 直し方: 原因を測る — 探索が「木に居るが見えない」対象で止まった分岐を trace で読む。可視性検証の文は、対象の枠がバー(ステータスバー・navigationBar)と重なるときにバーの文字を対象の読み違いと言わない形を検討する
- 関係: 12/09 r1 の「覆われた文字を『文字が薄い』と言う」(Android のメニューの形)の iOS のバーの形
- 追記(2026-12-13・探索 r1 imax F1): type の形と、事実と違う帰属 — M1Max iPhone 18 Pro(iOS 27.2)-01・-02・E2EX-iOS(SwiftUI)「入力の種類」・4/4: `tap("#nav_inputs", scroll: .down)` → `type("#field_first","ab")` → `rotateTo(.landscape)` → `type("#field_bottom","xyz", scroll: .down)` ✅ → `rotateTo(.portrait)` → `type("#field_number","77", scroll: .up)` ❌「(422): the text did not go into the field — another input field (#field_bottom) changed instead, so the tap meant to focus the field most likely landed on that one; not re-sent」(run 20261212-180050Z-5fc9dd89 ほか)。失敗時の木は `#field_number (16,4 370x34)`(navigationBar (0,62) より上 = ステータスバーの帯の中)・`#field_bottom value="xyz77" (16,532)`。trace に探索の払いが無い(1本も払わずに押した)。押した点と #field_bottom は約 500pt 離れていて「タップがその欄に当たった」は成り立たない = 文字は焦点の残っていた #field_bottom へ入った。帰属の文は `Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift:227-229`(ホストの同じ文は `Sources/FTCore/TypedInputVerdict.swift:89`)の固定の文で、押した点と別の欄の枠を比べていない(推測)。期待は上へ送ってから押す、断るなら「押した点はステータスバーの帯で焦点が移らず、焦点の残っていた欄に入った」と言う

### OI-773 Android View で中心だけを手前のボタンに覆われ上の 24dp が見えている行(E2EY-Android A13 `#row_q_03`)に、`tap` は見えている部分を押して ✅・`ifCanSelect` は true なのに、`exist` / `select(…).textIs` は「[textMismatch] the on-device model read "覆うボタン"」で ❌(人には行の上半分と文字の上半分が見える)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 行の存在は押した後の echo で確かめる。赤は誤った失敗の側
- 優先度: 低 — 回避可。誤った失敗と、同じ画面での判定の割れ
- 費用: 重 — 見込み・不確か: 見えている部分だけを切り出して読めるかが未測定。読めなければ材料が無い

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r3 aultra F2
- 観測: M1Ultra Pixel 10 Pro(Android 17)-01〜-03・E2EY-Android(View)の A13・縦向き(既定の文字サイズ)・load1 8.1。`launchApp()` → `tap("#nav_partial", scroll: .down)` → `ifCanSelect("#row_q_03", waitSeconds: 1) { tap("#row_q_03") }` → `→ true`・tap ✅「touched the part of the target not covered by #btn_partial_cover」・`partial=row_q_03` ✅ → `exist("#row_q_03")` ❌「text visibility check failed (on screen): present in the tree but not visually visible [textMismatch] the on-device model read "覆うボタン", not the expected text observed="覆うボタン"; OCR read "覆うボタン" there」。exist 4/4(broadcast 3台 + 1)・`select("#row_q_03")` →「✅ ⚠️ not visible: returned an empty element」→ textIs 同じ ❌(1/1)・ラベルの `exist("行 Q03")` も同じ(1/1)。横向き(行の上 83px が見え下端で切れる)の `exist("#row_q_03")` も「read "≠ 0000" … OCR found no text there」で ❌(4/4)。覆いの無い `exist("#row_q_02")` は ✅
- 別の手段: 可視性検証の crop(reports/occlusion/occlusion-2026-12-09T20-33-23.945Z.png)には行の帯と「行 Q03」の上半分が写り、下半分は「覆うボタン」に隠れている。adb の screencap でも人に見える。SUT の契約(E2EYAppCMP/docs/ui-contract.md A13)は「見えている部分を押せば行が押せる = 覆いで断る規則の反例」
- 対照(フレームワーク差): 同じ M1Ultra -01 の E2EY-RN(Android)の A13 は tap → exist とも注記なしの ✅(1/1)= View だけが exist を赤にする
- 原因の観測: 一部 — trace(stage `visibility-transcript`・`fmTranscript: "覆うボタン"`・`fmEnlargedTranscript: "覆うボタン"`)と crop の画像で、FM も OCR も crop の中の大きい方の文字(手前のボタン)だけを転写し、上半分だけ見える「行 Q03」を読まないことは観測済み。ifCanSelect が可視性検証を掛けないのは所見の読み(.claude/rules/e2e-sut.md の条件判定の注記と同じ形)で、この草稿では未読。RN で緑になる理由(crop の範囲か描き方か)は材料不足
- 直し方: 原因を測る — ①RN と View の crop の矩形と転写を突き合わせ、違いが crop の範囲か描かれ方かを見る ②tap が使う「覆われていない見えている部分」(`CoveredTouchPart`。覆いが押せる要素 = `isOperableCover` のときだけ = 幾何で決まる形)で切った crop なら文字の上半分を読めるか(FM・OCR)を固定の crop で測る。読めるなら、可視性検証も同じ判定で見えている部分を切り、`TranscriptMatch` の先頭の一部の扱い(`text-partially-hidden`)に乗せる。読めなければ「覆いが押せる要素で中心を覆っている」事実を失敗文に名指すだけにする(塗り順の推測はしない = fm-occlusion.md)
- 関係: 窓の下端に切られたボタンへ送れる容器が無いのに送れと言った件(同じ画面・直した)

### 次の一手: 測る口を足す
### OI-820 ワーカーの起こし直し → 再キューで回し直したシナリオが横向きへ回して緑で終わると、端末は横向きのまま run が終わり、次の run の回転を書いていないシナリオが横向きで始まって赤になる
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 要測定・測る口を足す
- 運用: 回避可 — シナリオの先頭で `rotateTo(.portrait)` を書く。書かないと次の run の無関係なシナリオが赤(注記 `landscape-without-rotate` で気づける)
- 優先度: 中 — 誤った赤(避けるのに知識が要る)
- 費用: 軽 — 見込み・不確か: 起こし直した後のドライバが「元の向き」の控えを持たないのか、シナリオ前の復元の要求の消費かを読んで1箇所

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r4 ilocal F2
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01・E2E-iOS・inapp-boost・2/2(run a5422070・e7818184): 2本のシナリオ(どちらも `rotateTo(.landscape)` → `wait(15)`)の2本目の wait 中に自分の XCUITest ブリッジを `bridge down --port … --force` → `home ❌ … the XCUITest runner most likely stopped` +「⚠️ failed to restore original orientation」→ 起こし直し → 再キューの前に「🧹 … rotated it back to portrait before this scenario」→ 回し直しの2本目が `rotateTo landscape` を含めて ✅ → run の後の `ft_snapshot` は `874x402 pt`。次の run(4912ab51)の `scrollTo("#row_40")` が「nothing moved … the screen was in landscape and this scenario never rotated it」で赤。対照: 起こし直しの無い run(763f2217)の後は 402x874 に戻る(1/1)
- 原因の観測: 材料不足(症状は木の寸法と注記まで)。入口は `Sources/FTCore/OrientationRestoreRequests.swift`・`Sources/FTBridgeClient/BridgeClient+Gestures.swift` の `originalOrientation`
- 次の一手: 起こし直したワーカーの向きの控えと、シナリオ終端・run 終わりの復元の経路を読む。戻せなかった回は行を出す
- 観測(2026-12-13・要測定の周・コードと結果 JSON): 回し直したシナリオの結果 JSON は passed・`orientationRestoreFailure` なし(復元は成功と読める)のに端末は横のまま。回し直したシナリオ自身が `rotateTo(.landscape)` → `home` → `launchApp` と並ぶので、原因が「起こし直し → 再キュー」か「この並び」かが分かれていない
- 次の一手(更新): 起こし直しなしで同じ並びを1本回して終了後の向きを採る。シナリオ終端の復元(`ScenarioRunnerMain.swift:851` 付近)に、成功時も控え・撃った向き・復元後の向きを残す欄を足す

### OI-689 Flutter(iOS・inapp-boost)で、Return キーの無い数字パッドの欄への `pressEnter()` が注記なしの ✅、`hideKeyboard()` も Enter を送って ✅(SwiftUI・RN・CMP は「no Return key」で断る)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 要注意 — 人は数字パッドで Enter を押せないのに緑(欄の onSubmitted 等が発火する)。続けて `keyboardIsNotShown()` ✅ になる(Enter でキーボードが閉じた)ので、押した効果を確かめるシナリオなら拾える
- 優先度: 中 — 誤った緑(人にできない操作を合成する)
- 費用: 重 — 見込み・不確か: Flutter の受け口は keyboardType を読めると確かめていない(測定が要る)。読めないなら断る材料が無い

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 imax F1
- 観測: M1Max iPhone 18 Pro(iOS 27.2)-02・E2EX-Flutter(com.ftester.e2ex.flutter)の入力の種類・`#field_number`。pressEnter は 6/6(run 7 の1本 + run 18 の5本。5本とも `type("#field_number", "NN")` → `pressEnter()` ✅ 注記なし → `textIs("number=NN")` ✅ → `keyboardIsNotShown()` ✅)・hideKeyboard は 1/1(`type("#field_number", "34")` → `hideKeyboard()` ✅「closed the keyboard: tapping (25, 530) above the keyboard did not close it, so sent Enter …」)。-01 の simctl のスクリーンショットで、焦点を当てた欄のキーボードは数字パッド(0〜9 と削除だけ・Return キー無し)
- 対照(同じ手順・各 1/1): E2EX-iOS(SwiftUI `.numberPad`)と E2EX-RN(`number-pad`)は pressEnter ❌「did not press Enter: the focused field's keyboard (number, phone or decimal pad) has no Return key, so a person could not press Enter here; nothing was sent.」・SwiftUI の hideKeyboard も「Enter was not sent」で ❌(RN は resign で閉じて ✅)。E2EX-CMP(ブリッジ版 334 の直し)も pressEnter・hideKeyboard とも「no Return key」で ❌ = 4 SUT のうち Flutter だけが Enter を撃って緑
- 期待: 同じ数字パッドでは SUT を問わず「Return が無いので押せない」で断る。読めないなら少なくとも注記で「Return の無いキーボードかを確かめられなかった」と言う
- 原因の観測: 観測済み(docs/commands.md:108 の pressEnter の行に「Flutter の受け口は keyboardType を読めると確かめていないので変えない」と明記)。known_caveats(`docs/user-docs/reference/writing/known_caveats_ja.md` の pressEnter, hideKeyboard の節 173〜179 行)に Flutter の数字パッドの行が無い(Flutter の行はリターンキーが ↵ の欄の断りだけ)
- 直し方: ①Flutter の受け口が keyboardType を読めるかを測る(読めるなら Compose の直しと同じく断る) ②読めないなら、注記か known_caveats に「Flutter は数字パッドの Return の有無を見分けない」を足す(known_caveats の `en` / `ja` 両方・`knownCaveatsIndex.test.mjs`)
- 関係: OI-245(同じ節の hideKeyboard の Enter)。ブリッジ版 334(Compose の直し)の Flutter の取りこぼし
- 原因の観測(2026-12-11・コードの読み): in-app ブリッジの `FTFocusedKeyboardHasNoReturnKey`(`InAppInput.m`)が Flutter の欄だけ `return NO`(読めると確かめていない、とコメント。`InAppNoReturnKeySourceTests` が固定)。同じ受け口から `returnKeyType` は読めている(`FTFocusedFlutterReturnKeyInsertsLine`・ブリッジ 336)。測ること: E2EX-Flutter の `#field_number` に焦点を当てた状態で受け口の keyboardType を読む(`FTFirstResponderDiagnostics` に1項目足す)。読めれば OI-720 の版上げと一緒にこの行を外す
- 次の一手(2026-12-11): 今の道具では採れない — `FTFirstResponderDiagnostics` に Flutter の受け口の keyboardType の項目が無い。1 項目足して E2EX-Flutter の `#field_number` で読む(ブリッジの版上げ。OI-720 と一緒に)

### OI-749 横向きで一覧を送り切って画面が一様な白になったアプリの画面を「画面の凍結」と判定し、シナリオを再キューしたうえで、応答しているデバイス2台をワーカーから外しブリッジを止める
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 要測定・測る口を足す
- 運用: 回避不可 — 白い画面へ送るシナリオを書いた側では避けにくい。シナリオの赤は正しいが、その後に応答しているデバイスを失い(残りのシナリオはレーンが減る)、帰属(凍結)が事実と違う
- 優先度: 中 — 誤った帰属とレーンの喪失(run の他のシナリオに響く)
- 費用: 重 — 見込み・不確か: 凍結の判定の入力(どの絵が uniformBlank に当たったか)が未観測

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r1 ilocal F1
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01/-02・E2E-iOS(SwiftUI)のキーボードの覆い画面(中身は UIKit の素の UIScrollView)・横向き・load1 13〜15。一時シナリオ Ilocal1_KB.S0070 = `clearAppData` → `launchApp` → `tap("#nav_keyboard_cover", scroll: .down)` → `rotateTo(.landscape)` → `back()`(この画面は戻る身振りが無く無効)→ `exist("#nav_keyboard_cover", scroll: .down)`。探索の最初の払いで中身を 391/402pt 送り、以後「no element in common with the previous read」で赤。約8秒後に events に `deviceFrozen`、「❌ Worker …-02 dropped out because of a frozen screen」「🔧 Stopped stale bridges: port 8126, 8127」→ 再キュー先の -01 でも同じ(port 8124, 8125)。run.json の workerAnomalies に cause=frozen の requeued / degraded ×2 / retryLimit(run 20261209-183830Z-a15af493)= 2/2
- 別の手段: MCP で -02 に再現(ft_swipe finger up ×2)すると木は scrollView だけ・simctl の絵は白一色に右端のスクロールのつまみだけ。続けて ft_swipe finger down ×2 で行 2〜行 6 が戻る = 凍結しておらず入力に応答している。同じ画面で `notExist("#no_such", scroll: .down, maxSwipes: 4)` が ✅ で終わる形(S0110)では凍結と言われない
- 原因の観測: 推測 — 判定材料が一様フレーム(uniformBlank。`FrozenVerdict.swift:9` の doc)であることと、失敗直後の絵が白一色であることまでは観測。どのサンプルが当たったか(判定の入力の絵)は見ていない。赤で終わった後の絵で判定が起きている筋(緑で終わる形では出ない)
- 直し方: 原因を測る — 凍結の判定に使った絵と入力の応答(木の読み・操作の受理)を記録に残す。応答している(木が読め、送りで変わる)デバイスを一様フレームだけで凍結と言わない条件を、凍結の注入口(`FrozenInjection`)と既存の凍結の実例で突き合わせる
- 関係: DR-299(slimSimulator)とは無関係に見える
- 次の一手(2026-12-11): 今の道具では採れない — 凍結の判定に使った絵と、その時点の木の読み・操作の受理が記録に残らない。凍結の判定の記録に入力の絵と応答の事実を足す(`FrozenInjection` で記録の経路を確かめる)

### OI-727 Flutter(iOS・xcuitest モード)の横向きで、パスワード欄への `type("#field_password", "pw")` が注記なしの ✅ なのに欄は空(`password_len=0`)
- 状態: 再現済み
- 確認: 1f8761f9f + 作業ツリー(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 要注意 — type の直後に値・表示を確かめれば赤になる(今回の 2/2 はそれで拾えた)。確かめが無いシナリオは空のまま進む
- 優先度: 中 — 誤った緑(type の段)
- 費用: 重 — 見込み・不確か: 文字がどこへ行ったか(キーボードの下の欄へ届かなかったのか、読み返しが伏せ字の欄で一致と読んだのか)が材料不足

出典: 横向きでキーボードが中心線をまたぐときの探索の払いの測定(2026-12-09)
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01・-02・E2EX-Flutter の入力の種類・xcuitest モード・2/2: `launchApp()` → `tap("#nav_inputs", scroll: .down)` → `rotateTo(.landscape)` → `type("#field_password", "pw", scroll: .down)` ✅(注記なし・所要 4.7 秒のうち `main.type` 4.2 秒)→ `select("#txt_password_echo").textIs("password_len=2")` ❌ `actual "password_len=0"`。失敗時の木はパスワード用のキーボード(Passwords の帯・0,178 874x224 相当)が出たまま・`#field_password` は木に無い(キーボードの下)・`focus=none`・他の欄の表示(`number=`・`bottom=`)も空 = 別の欄へ入った形は見えない
- 対照: 同じ手順の inapp-boost(E2EX-Flutter)と E2EX-RN の xcuitest・inapp-boost は `password_len=2` ✅(各 2/2)
- 原因の観測: 材料不足 — 打鍵が欄へ届かなかったのか、読み返し(xcuitest は `verifiesTypedText` = ランナーが読み返す)が伏せ字の欄で成功と読んだのかを分ける材料が無い
- 直し方: 原因を測る — ランナーの打鍵の前後の欄の値(伏せ字の文字数)と焦点を記録し、読み返しが何を見て成功としたかを確かめる
- 次の一手(2026-12-11): 今の道具では採れない — ランナーの打鍵の前後の欄の値と焦点が記録に無い。XCUITest ランナーの type の応答に打鍵の前後の値(伏せ字の文字数)と焦点の要素を足す(ブリッジの版上げ・`--ios-xcuitest`)

### OI-672 iOS の横向きで、`type` が文字を入れられなかった・別の欄へ入れたのを「アプリが入力を消費した」と読んで ✅(`type-consumed-by-app`)。WebView(SwiftUI ホスト・`type(…, replace: true, scroll: .up)` の後の送信は空の値)と CMP のテキスト入力(複数行の欄への打鍵が上の欄へ入る)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 要注意 — type の直後に `valueIs` を置けば赤になる(今回の 4/4 はそれで拾えた)。type の直後に検証が無いシナリオは空のまま進む
- 優先度: 中 — 誤った緑(type の段)。横向き × SwiftUI ホストの WebView の置き換えに限る
- 費用: 重 — 見込み・不確か: 文字がどこへ行ったか(DOM 経路・合成タッチ)が材料不足。`type-consumed-by-app` の判定(「欄の外の画面の変化」)は type 自身が閉じたキーボードでも立つ

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 ilocal2 F2
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-04・E2E-iOS(SwiftUI)の WebView 画面・横向き(874x402)。run-20261209-041215-b16c5593 の Ilocal29_IosWeb.S0020(1/1): `type(…"ls1", scroll: .down)` → `tap("変形ボタン", scroll: .down)`(`wv_result=transform` ✅)→ scene 2 `type("#wv_input||#WebView 入力", "ls2", replace: true, scroll: .up)` ✅(表示の注記は `closed the keyboard — the field was not on the screen while it was up / cleared the field's prior content before typing` だけ。結果 JSON の notes は `["type-consumed-by-app"]`。探索は swipe-down 1本で `#wv_input` を (78,208 646x44) に見つけて終了)→ `tap("送信")` ✅(`keyboard-not-shown-after-type`・`activate did not fire -> synthetic touch`)→ `select("wv_result=*").textIs("wv_result=ls2")` ❌ `actual "wv_result="`。失敗時の絵は `wv_result=`・キーボード無し
- 追加の再現(run-20261209-042152-fc29281e の Ilocal29_IosWeb2.S0010〜S0030): 同じ前置きで type ✅(notes `type-consumed-by-app`)・直後の `select(同).valueIs("ls2")` が 3/3 `actual (no value)` で ❌。DSL 合計 4/4。`scroll: .up` 無し(S0040)は欄が画面外で `cannot resolve the locator`(妥当だが、失敗文の「interop で埋めた WebView は何も反応しなくても成功と記録する」は SwiftUI ホストの見つからない赤には当たらない)
- 対照: E2E-RN(react-native-webview)の iOS で同じ 4 本は `scroll: .up` 付き 3/3 ✅(`valueIs("ls2")` ✅)・E2E-CMP の WebView 横で type → 変形ボタン → 置き換え → 送信は ✅ `wv_result=ls2`・同じ run の縦(S0010)は `wv_result=x9` ✅ = 横向き × SwiftUI ホスト(DOM 経路・合成タッチ)だけ
- 期待: 欄へ "ls2" が入る。入らなかったなら type を赤にする
- 原因の観測: 一部 — 判定の経路は観測済み(`Sources/FTCore/StepExecutor+TypeClear.swift:146-148` の `TypeReadback.screenChangedOutsideField` が真で追送せず受理)。画面の外の変化が何だったか(キーボードの閉じ・探索の払い)と、文字がどこへ行ったかは材料不足
- 直し方: 原因を測る — 外の変化の中身を trace に残して見分ける。表示(コンソール・report.md)に `type-consumed-by-app` の文言(「Check the field's value if it matters」)が出ず JSON の notes にだけある点も直す
- 関係: 1dce018fb の直し(type 直後の tap が押されない形)とは別(今回は tap は押されている)
- 追記(2026-12-09・探索 r3 iultra F4): CMP(iOS・inapp-boost)の横向きで、`type("#field_multiline", "pq")` の打鍵が上の単一行の欄 `#field_single` へ入り(single "xy" → "xypq")、複数行の欄は空のまま、type は注記 `type-consumed-by-app` を付けて ✅(別の欄を書き換えて緑・注記は「アプリが消費した」と事実と違う帰属)。M1Ultra iPhone 18 Pro(iOS 27.2)-01・E2E-CMP(iOS)のテキスト入力・横(874x402)・7/7(run 20261208-211624Z-72e25cd4 の Iultra9c_KCMP.S0011〜S0032(6/6。"pq" 3本・"p\nq" 3本)・run 20261208-211308Z-27db39de の Iultra9c_ECMP.S0030 scene 2(1/1))。手順: `launchApp` → `tap #nav_input` → `rotateTo(.landscape)` → `type("#field_single", "xy")`(注記 type-target-left-tree)→ `hideKeyboard()`(背景のタップで閉じた)→ `type("#field_multiline", "pq")` ✅ 注記 `type-consumed-by-app`(waitMs 1576)。失敗時の木(キーボードで窓が縮んだ後): `#txt_echo_single "single=xypq"`・`#field_multiline` empty。ECMP.S0030 は "p\nq" で `#field_single value="xypq"`・`ime=1`(改行が単一行の欄の IME アクションとして発火)・その後の `clearInput("#field_multiline")` も空の欄に対して ✅。失敗文は次の `select("#field_single")` が「キーボードで窓が縮んで木から消えた」と言うだけ(type の段で何も言わない)
  - MCP の答え合わせ(-03・3/3): 同じ手順の `ft_type "#field_multiline" "pq"` が `Typed: "pq" (when read back right after typing, the field did not show the typed text, while the screen outside it changed — taken as the app consuming the input …; not re-sent)` → 木は `single=xypq`・`#field_multiline` empty。「欄の外で変わった画面」は打鍵を受けた別の欄(と echo)そのもの = 消費の判定が、別の欄へ入った打鍵を消費と読んでいる
  - 対照: 縦の同じ手順は `single=xy`・`multiline=pq` で ✅(Iultra9c_LCMP)= 横向きだけ。E2E-RN(iOS)の横向き(MCP -03)は `422: the text did not go into the field — another input field (#field_single) changed instead … not re-sent` と正しく赤(= 「別の欄が変わった」を見分ける判定は既にあり、CMP の形でだけ type-consumed-by-app の側へ倒れている。CMP は窓が縮んで `#field_single` 自身が木から外れ、echo だけが残る形 = 推測)。E2E-RN(iOS)の DSL(Iultra9c_MRN)は縦横とも緑(横でも single=xy・multiline=pq)
  - 原因の観測: 観測済み(症状と帰属まで: 結果 JSON の type の notes・失敗時の木)。打鍵がなぜ上の欄へ行ったか(焦点が single に残ったのか・CMP の窓が縮んで複数行の欄が木から外れたのか)は材料不足
  - 関係: 契約 `E2EAppCMP/docs/ui-contract.md:561` の「潜ったまま打つと打鍵が上の欄へ流れ込む」と同じ現象が、キーボードの覆い画面でなく通常のテキスト入力画面の横向きで、緑のまま起きる。OI-672 の「欄の外の画面の変化」の判定(`TypeReadback.screenChangedOutsideField`)が別の欄の変化を消費と読む点は共通(直しは「別の欄が変わった」を先に見分ける)
- 次の一手(2026-12-11): 今の道具では採れない — `TypeReadback.screenChangedOutsideField` が真になった差(どの要素が変わったか)が足跡に残らない。type の足跡に外の変化の中身(消えた・増えた要素の先頭数件とキーボードの有無)を足す
- 追記(2026-12-13・探索 r1 imax F2): **縦向き**・入力を捨てる欄の形 — M1Max iPhone 18 Pro(iOS 27.2)-01・-02・E2EY-iOS(SwiftUI)の「PIN と OTP」。キーボードが出ていない状態から `type("#field_otp", "abc")`(SUT は数字以外を捨てる = `E2EYAppIOS/Sources/Screens/PinScreen.swift:38-39`)が「fell back to XCUITest / … the screen outside it changed — taken as the app consuming the input …」の ✅(inapp-boost 4/4・xcuitest モード 1/1)。直後の木は `#txt_otp_result` = `otp=none`・`#otp_box_1` = `OTP 1`(空)= 何も消費していない。対照: 先に `tap("#otp_box_1")` でキーボードを出してからの同じ type は ❌(追送して動かない = 文書どおり)。E2EY-CMP・E2EY-RN(iOS)の同じ手順は in-app の読み返しのまま ❌(各 2/2)= XCUITest ランナーの読み返しへ回った形だけ緑。原因の観測: 推測(対照の差で裏付け)— ランナーの ref 経路は基準の木に焦点のタップの前の木(`refElements`)を渡す(`Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift:93`)ので、焦点のタップでキーボードが出た変化を `TypeReadback.screenChangedOutsideField`(`Sources/FTCore/TypeReadback.swift:327`)が外の変化と数えた筋。同じファイルの ref 無しの経路(:122-125)はタップの後の木を基準にしている。外の変化の中身は木で見ていない。次の一手: 基準の木をタップの後の木にした版で同じ手順が赤になるかを確かめる

### OI-628 iOS の inapp-boost で、横向きで全面に出たシート(E2EY-iOS の引き伸ばせるシート)の中の一覧を、探索の払いが1ミリも送れず「見つからない・モーダルを閉じよ」で赤(XCUITest の払いは送れる)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・測る口を足す
- 運用: 回避不可 — 案内どおり `withScrollDown(scrollFrame: "#list_queue")` に包んでも同じく赤(1/1)
- 優先度: 中 — 普通の書き方で誤った赤・従えない対処文(対象はモーダルの中の一覧にある)
- 費用: 重 — 見込み・不確か: 払いが効かない理由(届け先・座標系・全面のシートの窓)を木と trace から分けられていない

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 ilocal F5・imax(既知の再発の記録)・r3 ilocal F6
- 観測: ilocal F5(手元 -03・E2EY-iOS の #nav_player(A9)・横向きでシートを出した状態・3/3): `tap("#queue_row_20", scroll: .down)` → `element not found after 3 scroll(s) (nothing moved at all during the search): id=queue_row_20 — a modal view or popup layer at (0,0 874x402) is open and left 1 element group(s) out of the tree (UITransitionView …) [… swipe inside the only scroll area (0,52 874x350): nothing moved]` + `If the target is behind it, close the modal …` と `consider wrapping the step in withScrollDown(scrollFrame: "#list_queue")`。包んだ形(S0035)も `moved 0 of 350`。trace: `[swipe] swipe-up bridge-default main`・`[container-redirect-swipe] swipe-up 437,282>437,140 main`、どの読みも `top=queue_row_00@52`。答え合わせ: 同じ端末・同じ画面で MCP の `ft_scroll_to`(XCUITest の払い)は #list_queue を `moved 354 of 402` で5回送る。同じ run の横向きのホームの一覧は in-app の払いで送れる。imax(r1 既知の再発・-02): 横向き `tap("#queue_row_05", scroll: .down)` が「nothing moved at all」で赤(3/3)・失敗文は対象の居るシート自身を「modal … close the modal」と言う。MCP の `ft_scroll_to "#queue_row_08"` は1回の払いで届く
- 原因の観測: 材料不足 — 事実は trace の `moved 0`・同じ座標系の XCUITest の払いでは動く・横向きのホームの一覧は in-app で動く、の3つ。in-app の払いが #list_queue に効かない理由は分けられていない
- 直し方: 原因を測る — in-app の払いの届け先(どのビューに合成タッチが入ったか)をブリッジの記録に残して取る。失敗文は対象がモーダルの中の一覧に居るときに「モーダルを閉じよ」と言わない
- 追記(2026-12-08・探索 r3 ilocal F6): 別の画面(手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2EY-CMP の「折りたたみヘッダとタブ」・3/3): `tap("#nav_tab_header", scroll: .down)` → `rotateTo(.landscape)` → `tap("#tab_likes")` → `tap("#like_30", scroll: .down)` ❌「element not found after 2 scroll(s) (nothing moved at all …) … round 1: not in the tree (moved 0 of 402) …」。ヘッダが広がったままタブが画面の下端 (y 354〜402) に押し出された状態で、失敗時の in-app の木にはスクロールの容器が1つも無い(縦の一覧は画面の外)。XCUITest の木(MCP)は `scrollView scroll (0,0 874x402)` を持ち、`ft_swipe finger: up` で like_26〜 → like_32〜 へ送れた(ただし MCP 側はヘッダが縮んだ状態からの確かめ)。縦向きの同じシナリオは 3/3 緑。in-app の払いをどこへ撃ったかは記録に無い(材料不足)
- 再発(2026-12-09・探索 r3 im4): 縦・RN の形 — E2EX-RN(iOS・-02)のボトムシート(半分開き)で `tap("#row_sheet_17", scroll: .down)` と `exist("#row_sheet_20", scroll: .down)` が「element not found after 3 scroll(s) (nothing moved at all during the search) … swipe inside the only scroll area (0,374 402x500): nothing moved」→「If the target is behind it, close the modal (dismiss the dialog) first」+「expand the sheet first」で赤(2/2・run-20261209-062955-188d04dd の Im49c_XRN)。対象はモーダルの中 = 「閉じよ」は従えない。スイートの 03_ボトムシートは `withScrollDown(scrollFrame: "#list_sheet")` で書いてある。E2EX-Flutter(-01)の同じ手順は ✅ 2/2
- 次の一手(2026-12-11): 今の道具では採れない — 失敗文・足跡に in-app の払いの届け先(合成したタッチがどのビューに入ったか)が出ない。in-app ブリッジの払いの記録に届け先のビューのクラスと枠を足す(ブリッジの版上げ)
- 再発(2026-12-13・探索 r2 iultra): M1Ultra -02・E2EY-iOS のシートを半分に開いて横へ(1/1・run-20261213-033814-a0610cc8)— `tap("#queue_row_15", scroll: .down)` が「nothing moved at all … a modal view or popup layer at (0,0 874x402) is open … swipe inside the only scroll area (0,52 874x350): nothing moved」+「close the modal」で赤。同じ画面で MCP の `ft_scroll_to "#queue_row_15"` は3回の払いで届く
- 再発(2026-12-14・探索 r2 iultra F1): M1Ultra の iPhone 18 Pro(iOS 27.2)・E2EY-iOS のシートを半分に開いて横へ(3/3)— `tap("#queue_row_14", scroll: .down)` と `withScrollDown(scrollFrame: "#list_queue")` が「nothing moved at all … (moved 0 of 350)」+「close the modal」で赤。同じ状態で MCP の `ft_scroll_to` と xcuitest モードの DSL(1回)は届く

### OI-786 xcuitest モードで、アプリ自身の確認ダイアログ(SwiftUI の confirmationDialog)・CMP のダイアログ・CMP のボトムシートを出したまま裏の対象を `scroll:` で探すと、探索の払いがそれを閉じて裏の対象を押し、注記なしの緑になる(inapp-boost は「close the modal first」で断る)
- 状態: 再現済み
- 確認: e33fb4cfc(2026-12-11)
- 属性: 要測定・測る口を足す
- 運用: 誤った緑 — xcuitest モード(利用者の既定は inapp-boost)。回避: 裏を触る前にダイアログを閉じる手順を書く
- 優先度: 中 — 誤った緑だが既定のモードでは出ない
- 費用: 重 — 見込み・不確か: xcuitest の木にダイアログの申告が無く、関所の入力が無い

出典: 探索的テスト(2026-12-11・版 e33fb4cfc・`_work/explore-20261211/`)の r3 ilocal F1・iultra F1
- 観測: ilocal(手元 iPhone 18 Pro -01/-02・E2EX-iOS のダイアログ画面・xcuitest): `tap("#btn_action_sheet")` → `tap("#btn_alert", scroll: .down)` / `exist("#btn_fullscreen", scroll: .down)` が縦 9/9・横 4/4 で注記なしの緑。trace は `g02 swipe-up` の直後の `read r1 top=ダイアログ@24`(ダイアログが閉じた後の木)、画面の `#txt_dialogs_result` は `sheet=cancel`。MCP の `ft_batch "scrollTo '#btn_fullscreen'; tap '#btn_alert'"` も「All 2 step(s) passed」、`ft_scroll_to` は赤だが閉じたことを言わない。iultra(M1Ultra -01〜-03・E2E-CMP・xcuitest): ダイアログを出したままの `tap("#btn_back", waitSeconds: 1, scroll: .down)` が 6/6 緑(`read r1 top=btn_back@78 ids -3 +10` = ダイアログの 3 要素が消え裏の 10 要素が出た)。E2EX-CMP のボトムシートも 4/4 緑(逆向きの遅いドラッグがシートを下へ引いて閉じた)。同じ手順の inapp-boost は SwiftUI・CMP・RN とも断る。RN・Flutter の xcuitest はダイアログが閉じず赤(名指しなし = OI-445)
- 原因の観測: 材料不足 — 閉じたのが払いであることは trace で観測。xcuitest の素の `/snapshot` はダイアログを示す欄を持たない(トップの欄は elements・truncatedCount・keyboardShown・safeAreaTop・screen だけ、全要素の axClass は "UIView")ので、inapp-boost の関所(`modalScope` の申告)の入力が無い。確認ダイアログの木に role alert は無い(アラートは `AlertTreeScope` で断る)
- 直し方: 未定。xcuitest で「アプリ自身のモーダルが前面」を言える材料(ランナーの照会)を測るところから。少なくとも払いの直後の木で前面の要素が全部消えたら止める(Android の `androidCoverGone` と同じ考え方)案は、反例(払いで画面が普通に変わる一覧)を既存の SUT で見分けられるかを先に確かめる
- 追記(2026-12-11・探索 r4 ilocal F3・xcuitest・E2EX-iOS): アクションシートが前面のとき、探索の失敗文がシートを名指さない(DSL の `scrollTo`・MCP の `ft_scroll_to`)。縦では探索がシートを閉じ、DSL の `select` は ⚠️ のまま続いて裏の要素が見える・MCP は「Raise maxSwipes」(約 9.5 秒)。横ではシートが残り名指しも案内も無い(2/2)= 向きで割れる

### OI-552 CMP の iOS でドロワー・日付ダイアログを開いたまま `notExist(…, scroll: .down)` を撃つと、直後の `exist`(開いたままの面の要素・画面は止まっている)が「古い絵」(`stale-screenshot`)と判定されて毎回約 4.6 秒余計に待つ
- 状態: 再現済み
- 確認: 038021b5a(2026-12-04)
- 属性: 要測定・測る口を足す・木に材料なし・低頻度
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

### OI-603 横向きの Flutter(iOS)の折りたたみヘッダとタブ(A11)で、`tap("#post_27", scroll: .down)` が、一覧が送れるのに「the scroll area reached its end — raising maxSwipes will not help」と赤
- 状態: 再現済み
- 確認: 7069b8bbf(2026-12-07)
- 属性: 要測定・測る口を足す
- 運用: 回避不可 — 避ける書き方は所見に無い(縦向きは緑・MCP の `ft_scroll_to` は届く)
- 優先度: 中 — 普通の書き方で誤った赤・事実と違う「端に着いた」
- 費用: 重 — 見込み・不確か: 探索の払いの始点・払った容器が記録に無い

出典: 探索的テスト(2026-12-07・版 7069b8bbf・`_work/explore-20261207/`)の iultra F8(M1Ultra -01・-02・E2EY-Flutter・折りたたみヘッダとタブ・横向き・DSL 2/2)
- 観測: `clearAppData` → `#nav_tab_header` → `rotateTo(.landscape)` → `tap("#post_27", scroll: .down)` → `element not found after 6 scroll(s) (the scroll area reached its end — the content stopped moving, so raising maxSwipes will not help) …`。[search] は `moved 144 of 402 … (content was replaced) … moved 142 of 270 … moved 0 of 270` ×3。戻しの払いでヘッダが開いた状態へ戻る(失敗時の木 `header=expanded`・一覧は `#post_00` が下端 22pt だけ)。別の手段(MCP・-03・同じ画面・横向き): 画面中央の上向き `ft_swipe` 2 回でヘッダが縮み `投稿 09〜12`、さらに 2 回で `投稿 22〜25` が見える = 一覧は末端でなく普通の払いで `#post_27` の手前まで送れる。`ft_scroll_to("#post_27")` は 15.5 秒で届いた。縦向きの同じシナリオは緑
- 原因の観測: 材料不足 — 探索の払いの始点・どの容器を払ったかは記録に無い。`moved 0 of 270` の容器 (0,132 874x270) は縮んだ後の一覧の窓で、同じ窓の中央を払う MCP の `ft_swipe` は動いた。OI-600 の跳ね返りの読みとは逆の形(端でないのに端と読む)
- 直し方: 原因を測る — 探索の払いごとの始点・容器・前後の木を trace に残して取る
- 再発(2026-12-09): r1 alocal — 別の形(Android・CMP・`.up`): E2EX-CMP の横向きの「伸縮するヘッダ」で `#row_c_37` の後に `tap("#row_c_02", scroll: .up, maxSwipes: 8)` が約 12 秒で「element not found after 3 scroll(s) (the scroll area reached its end — the content stopped moving)」+「If the element is on that side, search with scroll: .down」で赤(MCP 3/3・emulator-5558)。[search] は `moved 264 of 1280, content went down` の後 `moved 0` ×2。終わりの木とスクリーンショットは見出しが開き切り(白い帯 y≈348〜690px)・一覧は `#row_c_34〜39` = 先頭から遠い(端ではない)。Flutter は同じ手順で ✅・View は低い一覧の本数切れ(OI-161 ①)
- 再発(2026-12-13・探索 r5 im4): M4Max iPhone 18 Pro(iOS 27.2)-01・inapp-boost・E2EY-Flutter の横向きで `tap("#post_20", scroll: .down, maxSwipes: 30)` が 20957ms で「the scroll area reached its end … Raising maxSwipes will not help」(1/1・run 20261212-195929Z-b4e906e9)。探索は round 4 で外側の容器 (0,132 874x270) を「moved 0 of 270」と払い続けた。直後に同じ画面で MCP の `ft_swipe(finger: up)` 4回が post_04 → 10 → 16 → 22 と送れた(一覧は内側の容器 (0,236 874x166))

### OI-641 Android の横向きで、入力欄に焦点が残ったまま(type → hideKeyboard の後)の探索の払いがキーボードを出し直す(RN は全画面の入力ビューで木が消える周を「動いた」と数えて 8 本を使い切る・notExist は「cannot decide absence … hideKeyboard()」で赤・Flutter は notExist ✅ の後にキーボードが出たまま残る)
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・測る口を足す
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
- 再発(2026-12-09): r1 aultra — View の E2E-Android・tap の探索: 横向きで `tap("#field_single")`(全画面の入力ビュー)→ `tap("#btn_input_submit", scroll: .down)` ❌ `element not found after 3 scroll(s) … round 0: … keyboard on screen and no swipe path fits above it: closed it before swiping; round 1: not in the tree (moved ? of 1280 — no element in common with the previous read); round 2: … (moved 0 of 1280); round 2: …(同じ行が 2 回)`。この画面は横向きで送信が画面外・容器は送れない(SUT の配置)なので赤は正しい。round 1 の「moved ?」は焦点の残る欄でキーボードが出直した周。-01 で 1/1(run 20261208-19075x の Aultra9_KbA)
- 再発(2026-12-09・探索 r2 phys): 実機 Pixel 4a(Android 13)の横向きで `type("h8")` → `pressEnter()` → `tap("#field_multiline", scroll: .down)` ❌「keyboard on screen and no swipe path fits above it: closed it before swiping; … moved ? … moved 0 of 1080」(Pixel 4a 1/1・run 20261208-202652Z-2edd0c83 + Pixel 3a 1/1・run 20261208-203700Z-e728eacf)

### OI-696 別窓(別 UIWindow)のモーダルが開いたダイアログ(アラート)の上に湧いたとき、ダイアログの中のボタンへの失敗文が、覆っている別窓を名指さず「ダイアログが背面を木から外した → close the modal (dismiss the dialog)」と言う(対象が入っているダイアログを閉じろ = 従うと対象ごと消える)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 合否に響かない — 文言だけ(赤は正しい)
- 優先度: 低 — 文言(事実と違う帰属・従えない対処文)
- 費用: 軽 — 見込み: アラートの枠を「modal view or popup layer」と数える段と、手前の窓の分岐の順を読む(材料不足のため見込み)

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 iultra F1
- 観測: M1Ultra iPhone 18 Pro(iOS 27.2)-01・E2E-iOS(SwiftUI)のダイアログ画面・縦・inapp-boost。5/5(run 20261208-195643Z-a76e0647 の Iultra9b_A.S0040 / run 20261208-200044Z-e495e188 の Iultra9b_D.S0010〜S0030・S0050): `launchApp` → `tap #nav_dialog` → `tap #btn_show_overlay`(1.5秒後に別 UIWindow のモーダルが湧く)→ `tap #btn_show_dialog`(先にアラートが開く)→ `wait(2.5)` → `tap("#btn_dialog_ok")` → `cannot resolve the locator: id=btn_dialog_ok — a modal view or popup layer at (0,0 402x874), (41,388 320x126) is open and left 4 element group(s) out of the tree (UITransitionView (0,0 402x874) "戻る" "ダイアログ" "ホーム"; UIView (0,0 402x874); UIView (0,0 402x874))` / `If the target is behind it, close the modal (dismiss the dialog) first — waiting will not bring back what is behind it`。D.S0050(`exist("#btn_dialog_ok")` ✅ の後 wait → `select(…).textIs("OK")`)も同じ文言で赤
- 木・絵: 失敗時の木は別窓の3要素だけ(`#txt_overlay_title`・`#btn_overlay_action`・`#btn_overlay_close`)。失敗時の絵はアラート(確認・キャンセル/OK)の上にアプリ内メッセージの窓が載っている。(41,388 320x126) はアラートの枠 = 対象 `#btn_dialog_ok` が入っている面
- 対照(2/2・D.S0040 / C.S0010): ダイアログを開かずに別窓だけが湧いた形では `a window in front of the app at (0,0 402x874) covers 15 element(s) … Close that window (dismiss the dialog or sheet)` と正しく「手前の窓」を言う = ダイアログが下にあるときだけ、ダイアログを覆いとして名指し、手前の窓を言わない
- 期待: 対象を隠しているのは手前の別窓(木に居る `#btn_overlay_close` を持つ窓)だと言い、「手前の窓を閉じよ」と案内する。対象を含むアラートを「閉じよ」と言わない
- 原因の観測: 材料不足(症状と文言・木・絵の突き合わせまで。どの段がアラートの枠を「modal view or popup layer」として数え、手前の窓の分岐へ行かないかはコード未読)
- 直し方: 原因を測る — 失敗文の組み立てで、手前の窓の分岐とダイアログの分岐のどちらが先に取るかを読む(手前の窓が木に居るなら先に言う)
- 検証の所要(2026-12-11): 失敗文の組み立てを読んだ・約 30 分。失敗文は `modalScopeHint` を `frontWindowCoverHint` より先に使うので、両方の申告が同じ木に載ればモーダルの文が勝つ —— が、実際の木に両方が載るかは未観測(in-app の `modalChildOnly` が兄弟を先に落とすなら別窓の申告自体が無い)。順を入れ替える直しは一度作ったが、観測の無い木に合わせた直しなので外した(MN-108)。次は E2E-iOS で別窓のモーダル → アラート → `tap("#btn_dialog_ok")` の失敗時の木(`modalScope` と `coveredByFrontWindow` の有無)を採る
- 材料(2026-12-11・探索 r4 iultra・inapp-boost・E2E-iOS・-03・1/1): 失敗時の `failure.json` は `foregroundWindows: []` で、要素の木はオーバーレイの3要素だけ = 失敗時に「手前の窓」の申告が載っていない。判定の順を入れ替えても `frontWindowCoverHint` は出ない(順の入れ替えでは直らない)。申告が空の理由は未観測。MCP の xcuitest の木にはオーバーレイが出ずアラートだけが見える

### OI-700 iOS(inapp-boost)で `rotateTo` の直後のピンチ・ドラッグ(`pinchOut` / `pinchIn` / `swipeBy`)が、注記なしの ✅ なのにアプリへ届かない(0.5〜1 秒待つと届く)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 要注意 — 操作の行は ✅ のまま(note は「fell back to XCUITest」だけ)。直後の `textIs("zoom=in")` 等で赤になる。避けるには `rotateTo` の後に `wait(1.0)` を挟む(知識が要る)
- 優先度: 中 — 誤った緑(操作が捨てられても ✅)。xcuitest モードでは出ない
- 費用: 重 — 見込み・不確か: 回転のアニメーションの終わりを待つ材料(木は静止しても絵は回っている)が未測定

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 im4 F1
- 観測: M4Max iPhone 18 Pro(iOS 27.2)-01・E2E-iOS(SwiftUI)のマップ画面(`#nav_gesture` → `#nav_map`)・M4Max load1 5.7。6/6: `tap("#nav_gesture")` → `tap("#nav_map")` → `rotateTo(.landscape)` → `pinchOut("#pad_map", scale: 2.0)` → `select("#txt_zoom_dir").textIs("zoom=in")` ❌ `actual "zoom=-"`(Im49b_H.S0010〜S0030 3/3・Im49b_G.S0040・Im49b_E.S0020・Im49b_E.S0030 = 縦で pinchIn 0.5 ✅ の後、回してから pinchIn 0.5 → `zoom=0.5` のまま)。結果 JSON: rotateTo は 228〜275ms で passed・pinchOut は 932〜949ms で passed・notes なし。失敗時の木は横(874x402)で `#pad_map (62,94 750x226)`。同じ形の `swipeBy("#pad_map", -0.3, -0.3)` は 1/1 で届かない(`pan=-`。ただし 2 回続けた H9 は drag=2 で届いた = 1/2)
- 他の SUT: E2E-CMP(iOS・run 20261208-201321Z-b538aa72)回した直後の pinchOut が 2/3 で `zoom=-` のまま ✅(注記なし = in-app で撃っている)・`wait(1.0)` を挟むと ✅。E2E-Flutter は 0/3(届いた)。E2E-RN(iOS・run 20261208-201728Z-932d32b4)は pinchOut 3/3 届かず(rotateTo 227〜257ms・続く pinchOut の XCUITest `type.pinch` が 5.8 秒)・`wait(1.0)` で ✅。1 本指の `swipeBy`: RN 3/3・Flutter 1/3 届かず・CMP は 0/2。E2EX-iOS「ピンチで拡大」(Im49b_O.S0010)は `tap("#btn_zoom_reset")` → `rotateTo(.landscape)` → `pinchOut("#zoom_target", scale: 2.0)` が passed なのに `scale=1.0` のまま 1/1。逆向き(横 → 縦)は 2/5
- 対照: 同じ run の `rotateTo` → `wait(0.5)` → pinchOut ✅(H4)・`wait(1.0)` ✅(H5)・`wait(2.0)` ✅(G1)・回した直後の `doubleTap` ✅(G2)・回した直後の `swipe(.left)` ✅ 2/2(swipe は 1.6 秒かかる)・単タップは 4/4 届く。xcuitest モード(同じ -01・同じ手順・run 20261208-202111Z-3aa766d4)は 3/3 届く(rotateTo は 658〜978ms で inapp-boost の 228〜275ms より長い)・RN の xcuitest も swipeBy 3/3 届く = inapp-boost モードだけ
- 付記: E2E-CMP(iOS・Im49b_T)の回した直後の `doubleTap("#pad_map")` が 1/3 で届かず `double=0`。この回だけ「the target's centre is covered by staticText "マップ領域"」の注意が付き、検証の赤に「the element that tap id=pad_map hit has moved (44,-31) since that tap — the layout shifted after that tap」が付く(rotateTo が返った後もレイアウトが動いていた)。対処文は「シートやパネルなら閉じよ」で従えない
- 期待: rotateTo が返った後の最初のジェスチャがアプリへ届く(rotateTo の整定が回転のアニメーションの終わりまで待つ)か、届かなかったことを言う
- 原因の観測: 一部 — `rotateTo(.landscape)` の直後に `screenshot()` を撃った回(Im49b_R・-01)の絵が回転のアニメーションの途中(画面全体が約 15° 傾き、縦と横の配置が重なる。`_work/explore-20261209/im4/r2/after-rotate.png`)で、inapp-boost の rotateTo は木が横になり署名が 2 回揃った時点で返っている(コード: `StepExecutor+DirectActions.swift` の `executeDirectRotateTo`(verifyOrientation → settledSignature)は木だけを見る)。ジェスチャがアニメーション中に捨てられる仕組み自体は推測
- 直し方: 原因を測る — 回転の整定が絵(アニメーション)の終わりを見る材料(窓の変換・レイアウトの変化)を in-app ブリッジが申告できるかを測る。待つ定数を足すなら根拠・単位・尽きたときの発話を書く(DR-4)
- 関係: `executeDirectRotateTo` のコメントの「回転直後のタップのずれ」の整定とは別の形(木が動かない画面では整定が効かない)
- 追記(2026-12-10・探索 r3 im4 F1): 否定の検証が誤って緑になる形 — M4Max iPhone 18 Pro(iOS 27.2)-01/-02・E2EX-CMP(iOS)・inapp-boost・load1 4.0〜4.7。長いスナックバー(約 10 秒)を出したまま `rotateTo(.landscape)` → `notExist("削除しました")` / `waitForClose("削除しました", waitSeconds: 2)` が約 220ms で ✅ → 直後の `exist("削除しました")` も ✅(スナックバーは出たまま・回した後に「元に戻す」も押せる)。`countIs("削除しました", 0)` は 2〜14ms で ✅、`ifCanSelect("削除しました")` は注記なしで ifElse 側、ModalBottomSheet の中の `notExist("#btn_sheet_opt_2")` も ✅。2本の run(20261209-203443Z-2487fccc・204213Z-01f2d099)と先の run を合わせ、横への rotateTo が 238〜324ms で返った回は 38/38 誤り・461〜716ms で返った回は 0/30。xcuitest モード(rotateTo 850〜1056ms)は 24/24 正しい。E2EX-Flutter 0/16・E2EX-RN 0/16(RN は rotateTo 248〜270ms と速くても正しい赤)= CMP のポップアップの層(スナックバー・シート)だけ。ドロワー(層でない)は速い回でも 3/3 正しい赤。アラート・メニュー・日付ピッカーは速い回が来ず判定できない。原因の観測: 推測 — 否定の検証が通った瞬間の木は記録に無い(✅ の行に要素一覧が無い)。rotateTo の整定(`executeDirectRotateTo` = 木の screen の向きと署名の2回一致)が、層が戻る前の木2回で返る筋は OI-700 の原因の観測と同じ。**この形は誤った緑なので、OI-700 の運用・優先度(中)の根拠に足す**(回転の後の否定の検証は `wait(1.0)` を挟まない限り速い回にすり抜ける)。直し方の測る口(回転の整定が絵の終わりを見る材料)は同じ所で塞がる見込み。OI-767(r2 草稿・回転直後の setPickerValue の 422)も同じ「速く返った回」の形

### OI-704 Android の横向きの「読み込みの状態」画面(CMP・RN)で、`scrollToBottom()` / `scrollToTop()`(scrollFrame なし)が一覧を 1 行も送らないまま ✅(注記「did not move … already at that edge, or the swipes did not reach a scrolling list」)。一覧は木に居て同じ画面の `scrollDown()` は送れる
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 要注意 — 注記つきの ✅ のまま末尾・先頭へ着かない。後の `waitForDisplay` / `exist` が赤になる。回避は `scrollFrame:` を指定する(MCP `scrollToBottom scrollFrame: '#list_loading'` は ok で末尾に着いた)
- 優先度: 中 — 誤った緑(注記つき・後続で赤になる)。View・Flutter では出ない
- 費用: 重 — 見込み・不確か: 端送りが何を払ったか(始点・a11y の scroll 操作の宛先)が結果 JSON に trace として見えていない。測る口から

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 amax F1
- 観測: M1Max Pixel 10 Pro(Android 17)-01/-03・E2EY-CMP(com.ftester.e2ey)・A3 読み込みの状態・横向き(2856x1280px)・M1Max load1 10.3。DSL 2/2(Amax9b_E2EY_CMP.S05・Amax9b_端送り_CMP.S02)・MCP 6/6(-01 1 回・-03 5 回)。縦向きは DSL 1/1 で正しく末尾へ着く。E2EY-RN(Android)の横向きでも同じ(DSL 1/1・MCP 3/3(-03・送る前後とも `#row_l_00` が y 675 のまま)・Amax9b_E2EY_RN.S05: 同じ注記の ✅ → `waitForDisplay("#btn_retry")` ❌)。RN の scrollToTop も同じ(DSL 1/1・-03 の Amax9b_端送り3_RN: `withScrollDown` で row_l_25 を押した後の scrollToTop が同じ注記の ✅ → `exist("#row_l_00")` ❌)。E2EY-Flutter の横向きは scrollToBottom・scrollToTop とも届く(各 1/1)。E2EY-Android(View)の同じ手順は縦横とも ✅ で正しい
- 手順と木: `rotateTo(.landscape); tap("#nav_loading", scroll: .down); select("#txt_loading_state").textIs("state=loaded", waitSeconds: 5); scrollToBottom()` → ✅ + 注記 `the visible content did not move during 2 swipe(s) — the list was either already at that edge, or the swipes did not reach a scrolling list (pass scrollFrame: to aim at the list)` → `exist("#btn_retry", waitSeconds: 3)` ❌。木(送る前と後で同じ): `other id=list_loading scroll (156,774 2700x434)` の中に `#row_l_00 (156,774)`・`#row_l_01`・`#row_l_02`・`state=loaded`・`loaded=30` = 先頭のまま。同じ画面で `scrollDown` は ok(木は row_l_03〜05 へ送られる)・`scrollToBottom scrollFrame: '#list_loading'` は ok(6.9s・木は `#row_l_29`・`#txt_footer_error`・`#btn_retry`・`state=error` = 末尾)
- scrollToTop も同じ: MCP 3/3(-02: `scrollDown; scrollDown` で row_l_05→11→17 と送れた直後の `scrollToTop` が同じ注記の ok・木は送る前と同じ)・DSL 2/2(-01 の Amax9b_横_CMP.S01・-02 の Amax9b_端送り3_CMP.S01。後者は直前の `withScrollDown { tap("#row_l_25") }` が同じ一覧を送って正しく押せている)。探索(`scroll:`)は同じ一覧へ届くのに端送りは届かない
- 効かない側の形: E2EX-CMP のグリッド(上部の echo は 1 行だけ)の横向きの端送りは正しく端へ着く(DSL 1/1)。E2EY の読み込みの画面は横向きで上部の固定領域(state・count・result・読み込み直すボタン)が y 348〜750 を占め、一覧は y 774〜1208(高さ 434)= 画面の縦の中央(y 640)が固定領域のボタンの上に来る。View の同じ画面は横向きで一覧が y 543〜1208(中央 y 640 を含む)で scrollToBottom は MCP 3/3 で末尾に着く。同じ E2EY-CMP の横向きの高さの揃わないグリッド(`#grid_staggered` y 468〜1208 = 中央を含む)の scrollToBottom も MCP 1/1 で末尾に着く = 観測した範囲(4 画面)では、中央が一覧の外に来る配置でだけ起きる(隠れるバーの画面は一覧の行が y 714 から始まるが届く(MCP 1/1)ので、中央の位置だけで決まるとは言えない)
- 期待: 一覧が木に居て(scroll の申告つき)同じ画面の scrollDown で動くのだから、scrollToBottom も同じ一覧を送って末尾へ着く。届かなかったなら ✅ にしない
- 原因の観測: 材料不足 — 署名が 2 回不変で端と確定・一覧は先頭のままは観測済みだが、scrollToBottom が何を払ったかは結果 JSON に trace が無く見えていない。推測: 探索には「既定の払いが何も動かさなければ画面で唯一のその軸の scroll 容器の中で払い直す」口(`StepExecutor+ScrollSearch.swift:1750-1766` の container-redirect-swipe・注記 `the default swipe moved nothing, so the search swiped inside the only … scrollable area`)があり、端送り(`StepExecutor+DirectActions.swift` の端送りのループ)には同じ口が無く、2 回不変で端と確定している(横向きでは既定の払いが上部の固定領域に掛かる)
- 直し方: 原因を測る — 端送りの払いの始点・宛先を trace に残す。探索の container-redirect の口を端送りに足す案は、反例(本当に端にある一覧)で緑の誤判定が出ないかを E2E の全 SUT で確かめる
- 関係: OI-604(deferred)の別の形 — OI-604 の据え置きの理由は「一覧が木に居ない(高さ 0)ので見分ける材料が無い」だが、この形は一覧が木に居て scroll を申告し、高さ 434px で scrollDown は届く(材料がある側)。View・Flutter では起きない(CMP・RN の木の形に依存)
- 関係へ追記(2026-12-09・探索 r3 alocal): 別の形(無限スクロールの束の切れ目で `scrollToBottom` が端と確定して止まる・View と Flutter。申告の近道が猶予を通らない)は直した。こちらは容器の選びが原因で別

### OI-710 横向きの E2EY-iOS「読み込みの状態」で `tap("#btn_reload")` の直後に `tap("記事 25", scroll: .down)` すると、骨組みから本物の行へ入れ替わった読みを「払いが行を飛び越した」と数え、以後の払いが 1 本 71pt(容器 237pt の 30%)に縮んで maxSwipes を使い切り赤(読み込み済みからの同じ探索は緑)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 回避可 — 読み込み直しの後に `state=loaded` を待ってから探す。待たない書き方は赤(失敗文の対処は「maxSwipes を上げよ」だけで、読み込み中だったことも `waitSeconds:` も言わない)
- 優先度: 中 — 誤った失敗(人は届く)。SwiftUI の形(CMP・RN の iOS は緑)
- 費用: 重 — 見込み・不確か: 容器の枠に替えた後の1本が 71pt しか送らない理由と、骨組みと本物の行で共通の識別子が無いとされた理由(契約は同じ #id)は木を撮っていない。測る口から

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r3 imax F1
- 観測: M1Max iPhone 18 Pro(iOS 27.2)-01・E2EY-iOS(SwiftUI)・A3 読み込みの状態・横向き・inapp-boost・load1 10.7。読み込み直しの直後の tap 4/4 で赤(Imax9c_Y3.S0110/S0120/S0130・Imax9c_Y2.S0020 の scene 2)。対照: 同じ横向きで `state=loaded` を待ってから同じ tap は 3/3 緑・縦向きで読み込み直しの直後の `tap("#row_l_20", scroll: .down)` は 1/1 緑・E2EY-CMP(iOS)・E2EY-RN(iOS)の同じ7本は読み込み直しの直後もそれぞれ 3/3 緑
- 失敗文の探索の跡(4回とも同じ形): `round 1: (moved 185 of 402) ; round 2: (moved 5 of 402) ; round 3: (moved 0 of 402) ×3 a swipe skipped past rows (no row in common with the previous read), so the following swipes use the size of the scroll area other; round 3〜8: (moved 71 of 237, content went up) ×13` → 「element not found after 16 scroll(s) … the content was still moving when the last swipe was used … Raise maxSwipes (now 8)」。骨組みは 8 行で、2.0 秒後に本物の 30 行へ入れ替わる(契約)。「moved 0」が3回続いた = 骨組みの末尾で止まっていた読みの次に、本物の行に替わった木を読んで「共通の行が無い」とされた
- 追加(Imax9c_Y4): 同じ手順の `exist("記事 25", scroll: .down)` も同じ跡で赤(2/2)。`scrollTo("#row_l_25")` は骨組みの末尾(moved 0 ×3)で止まって「the scroll area reached its end — … Raising maxSwipes will not help」と言い、読み込み中だったことも `waitSeconds:` も言わない(2/2。再試行の前の末尾の赤は「If the screen was still loading (a skeleton …), add a longer waitSeconds:」と言う)。`tap("#row_l_25", waitSeconds: 3, scroll: .down)` も 1/2 で同じ跡の赤
- 期待: 入れ替わり(読み込みの完了)を飛び越しと数えない、または縮めた払いでも届くまで送る。少なくとも「読み込み直しで中身が入れ替わった」と言う
- 原因の観測: 一部 — 飛び越しの判定と払いの縮みは失敗文の跡と `Sources/FTCore/StepExecutor+ScrollSearch.swift:1182-1199`(前後の読みに共通の識別子が無ければ `contentSkipped`、以後 `searchStep.scrollFrameRect = 宣言された容器の枠`)で確かめた。71pt しか送らない理由と共通の識別子が無いとされた理由は材料不足
- 直し方: 原因を測る — 骨組み → 本物の入れ替わりの前後の木を撮り、共通の識別子の有無と容器の枠の払いが縮む理由を見る
- 関係: DR-263(飛び越しを観測した探索だけ容器基準へ)の取りこぼしの形の可能性。OI-603 は「reached its end」と言う別の形
- 再発(2026-12-10・探索 r1 imax): 別の入口 — E2EY-iOS 横向きの「読み込みの状態」で `tap("#btn_reload")` → `tap("#row_l_02")`(有効待ち 2.7 秒)→ `tap("#btn_retry", scroll: .down)` → `exist("#row_l_45", scroll: .down)` が「a swipe skipped past rows」で払いを 71pt に縮めて maxSwipes を使い切り赤。読み込み直しをしない同じ手順は緑(1/1)。M1Max・1/1・未反復

### OI-711 一覧の容器が高さ 0 に潰れた行(木には枠ごと残る)への DSL の `tap("#row_NN")` が、「stale reference(古い参照)」と帰属して `execution error` で赤になり、DSL では従えない MCP の対処「Take a new snapshot and resolve the target again … reference [9]」を言う(failureKind = stale-ref・注記 stale-ref-retried)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 合否に響かない — 文言・帰属だけ(撃っていない・赤は正しい)
- 優先度: 低 — 文言(事実と違う帰属・従えない対処文)
- 費用: 重 — 見込み: 断りの理由の種類をブリッジが分けて返す必要がある(`staleRefReason` に切り取りを混ぜている)= ブリッジ版を上げ、全 SUT のデバイス実行が要る。文言の一致で分けない(規律)

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r3 imax F2
- 観測: M1Max iPhone 18 Pro(iOS 27.2)-01・E2E-iOS(SwiftUI)のスクロール画面・横向き(874x402)・inapp-boost。横向きでは `#list_rows` の描かれる高さが 0(simctl のスクリーンショットで行は1本も描かれていない。MCP の木では `#row_01`〜`#row_04` が (78,208〜432 718x56) で残る)。5/5(Imax9c_横一覧.S0020 の `#row_02`・Imax9c_横一覧2 の `#row_02` ×2・`#row_04`・`#row_01`)。全部同じ形: `execution error: The driver refused to act on a stale reference; nothing was sent. Take a new snapshot and resolve the target again. reference [9] is cut off at the point to touch (437,292 0x0) by a view that clips it (drawn area (78,208 718x0)); nothing was sent — take a new snapshot and bring the target into the drawn area first`。結果 JSON(`results/runs/2026-12/20261208-210619Z-0c6f6203/scenarios/Imax9c_横一覧.S0020.json`): `failureKind: stale-ref`・`notes: ["stale-ref-retried"]`
- 対照: 同じ画面で中心がタブの文字に重なる `#row_03` は「did not touch id=row_03: where its frame is, the screen shows the text of #tab_controls … add scroll: …」と DSL の言葉で正しく言う(1/1)。`exist("行 01")` も「the row's label … is not drawn in its frame」と正しい(1/1)
- 期待: 「対象は容器に切られて描かれていない(描かれる高さ 0)= 撃たなかった」と DSL の言葉で言う。参照が古いわけではない(撃ち直しても同じ)ので stale-ref に数えない。DSL の失敗文に snapshot・reference [n] を出さない
- 原因の観測: 観測済み — `InAppBridge/Sources/InAppBridge.swift:822-832` は「点が対象を切り取る祖先の外」を「ホストの木が古い(開く途中のメニュー)」と見なして `reason: staleRefReason` の 422 で断り、`Sources/FTCore/AppDriver.swift:677-679` の `.staleRef` が「The driver refused to act on a stale reference … Take a new snapshot and resolve the target again.」を前置きする。この画面では切り取りの枠が横向きの配置で恒久的に高さ 0 なので木は古くなく、撃ち直し(stale-ref-retried)でも同じ断りになる
- 関係: DR-136(`stale-ref` = 撃つ前に断ったと確定できる理由。ここの帰属は変えても撃ち直しの規律は動かさない)。OI-604 系の visibleFrame の申告の「丸ごと切られた(大きさ 0)」の形
- 再発(2026-12-13・探索 r5 ilocal2): 手元 iPhone 18 Pro(iOS 27.2)-04・inapp-boost・E2EY-iOS(UIKit)の反転チャットを横向きにして送信した後の `tap("#msg_60")` が、キーボードで一覧が 1pt に潰れた状態(drawn area (62,164 750x1))で同じ「stale reference … Take a new snapshot … reference [5] is cut off」の execution error(1/1)

### OI-719 2枚目の画面から `back()` で最初の画面へ戻った直後の `back()` が、「戻る身振りが無いので撃たない」(`back-no-gesture`)の判定を通らず何かを撃つ(所要 0.7〜1.1 秒)。注記は back-ineffective(縦・送っていない一覧 4/4)か注記なし(横で下へ送った一覧 2/2)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 合否に響かない — 画面は変わらず行を押した形跡も無い(誤った成功は未観測)。注記が事実と合わない・DR-294 が止めたはずの「最初の画面で撃つ」経路が開いている
- 優先度: 低 — 文言・注記の欠落(誤った成功は未観測。失敗モードが沈黙なら塞ぐ価値はあるので材料を取る)
- 費用: 重 — 見込み・不確か: 撃ったものがドラッグか前の画面の `BackButton` の座標への tap かが記録に無い

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r3 ilocal2 F2
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-04・E2EY-iOS(SwiftUI)のホーム(最初の画面)・inapp-boost。run-20261209-061908-a00cc3d8 `Ilocal29c_YBack3`(launchApp → tap(#nav_nested / #nav_chat / #nav_pin、1本は横)→ back() → back())の2本目の back() は 4/4 で notes ["back-ineffective"]・durationMs 963 / 969 / 1058 / 794。`Ilocal29c_YBack.S0010` scene 3→4 と `YBack2.S0050` scene 2(どちらも横・ホームの一覧を下へ送った状態)の2本目の back() は notes なし・durationMs 665 / 783。6回とも続く `textIs("E2EY ホーム")` は ✅
- 対照: 同じ run の `YBack2.S0050` scene 1(縦・launchApp 直後に back() ×2)は 2/2 で notes ["back-no-gesture"]「back did not swipe: this screen has no back button … (its first screen), so nothing was touched」・durationMs 548 / 183。切り分け(`Ilocal29c_YBack5`・各1回): back() で戻った後に `textIs("E2EY ホーム")` を挟んでから back() → back-no-gesture(正しい)/ `tap("#BackButton")`(注記「fell back to XCUITest」)で戻り、同じ検証を挟んでから back() → back-ineffective(撃っている)= 「back() の直後」だけでなく、戻り方によっては検証を挟んでも撃つ(1回ずつなので率は未確定)
- 期待: 最初の画面での back() は、直前のステップに関係なく撃たずに back-no-gesture を言う
- 原因の観測: 材料不足(撃ったものがドラッグか、前の画面の残りの `BackButton` の座標への tap かは記録に無い。in-app の戻る身振りの照会の答えも記録に無い)。推測の筋書き: `BridgeClient.back()`(`Sources/FTBridgeClient/BridgeClient+Gestures.swift`)は先に読んだ木に `BackButton` があればその座標を押して返り、BackGestureGate を通らない。pop のアニメーションの途中の木に前の画面の BackButton が残る/in-app の照会が pop の途中でまだ「戻れる」と答える、のどちらかで撃つ経路へ入る可能性
- 直し方: 原因を測る — 撃った操作(ドラッグか tap か)とゲートの答えを trace に残す
- 関係: DR-294・cac4215de の BackGestureGate の別の形(直前に back() で戻った最初の画面)

### OI-767 iOS(inapp-boost)で回転の直後の `setPickerValue` が「no pickerWheel is at frame (…) now — the screen may have changed; take a new snapshot」で赤になることがある(rotateTo が速く返った回だけ。in-app の木の枠は回転後の正しい値)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 要測定・測る口を足す
- 運用: 再実行で吸収 — 回転の直後だけの低率の赤。`waitForSettle()` を挟めば避けられる(12/12)。失敗文の「snapshot を取り直せ」は DSL では従えない
- 優先度: 低 — 低率の誤った失敗・文言
- 費用: 軽 — 見込み: 0 本のときの 422 に理由(撃っていない)を付けてホストが1回読み直す、か rotateTo の待ちを揃える。どちらもブリッジかホストの1箇所(前者はブリッジの版)

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r2 iultra F1
- 観測: M1Ultra iPhone 18 Pro(iOS 27.2)-01〜-03・E2EX-iOS「時刻ピッカー」のシート(`DatePicker(.wheel)`)・load1 8.6。`tap("#btn_open_time")` → `rotateTo(.landscape|.portrait)` → `setPickerValue(".pickerWheel[1]", "7")` ❌。回転の直後の setPickerValue 65 回(6本の run・`--broadcast` 3台を含む)中 7 回赤(全体 8/83 の数え方もある)。赤は全部 rotateTo が 250〜373ms で返った直後(速く返った回の 8/11)、860ms 以上で返った回は 0/72。速く返るのは主に横→縦で、-01 は毎回この形。序数でない指定(`時刻:left(.pickerWheel)`)でも同じ
- 別の手段・対照: 赤の文の枠は MCP の木(XCUITest)の落ち着いた後のホイールの枠と同じ数字で、MCP の `ft_set_picker_value` は同じ状態で回る。xcuitest モードは 24/24 ✅。rotateTo の後に `waitForSettle()` を挟むと 12/12 ✅(速く返った回の直後の waitForSettle は約 1.45 秒 = 画面がまだ動いていた)。`setSliderValue` の同じ形は 18/18 ✅
- 原因の観測: 一部 — 断りの経路は観測済み(コード): `Runner/FleetestRunnerUITests/BridgeRouter.swift:1558〜1567` が送られた枠と `app.pickerWheels` の枠を ±1pt で突き合わせ、0 本なら理由なしの 422。ホストは in-app の木の枠を渡す(`Sources/FTBridgeClient/HybridFallbackDriver.swift:139` 付近・所見の読み)。なぜ合わないか(回転のアニメーションの間 XCUITest の枠が途中の値だった)は推測 — 撃った時点の XCUITest の枠は記録に無い。DSL の rotateTo の待ち(`StepExecutor+DirectActions.swift:110〜` = 木の screen が要求の向きになるまで)は in-app の木で満たされ、XCUITest の要素の落ち着きは待たない筋(推測)
- 直し方: 原因を測る — 赤の回に XCUITest の `pickerWheels` の枠を 422 の文へ載せ(ブリッジの版)、途中の値かを1回確かめる。そうなら、0 本の 422 は撃つ前に断った事実なので理由(`stale-ref`)を付けてホストが短く読み直して1回撃ち直す(CLAUDE.md の「届いていないと確定している操作は撃ち直してよい」の範囲)。失敗文の「take a new snapshot」は DSL では言わない
- 関係: なし(回転とホイールの組み合わせは台帳に無い)
- 検証の所要(2026-12-11): 422 の出どころ(`BridgeRouter.swift` の pickerWheel の枠の照合)を読んだ・約 30 分。422 に理由が無く(撃つ前に断った確定の印が無い)、ホストの撃ち直しは DR-136 で不可。rotateTo の待ちを揃える案は測定の根拠が無い。測るなら 422 の本文に実際の pickerWheel の枠を載せ、E2EX-iOS の時刻ピッカーで回転の直後に再現して、枠が回転の途中の値かを見る(途中なら stale-ref の理由とホストの読み直しが筋)
- 検証の所要(2026-12-11・2回目): 探索 r4 で材料は増えていない・約 5 分。直すには 422 に実際の pickerWheel の枠を載せる(XCUITest ブリッジの版を上げる)測る口が先 = 軽く収まらない

### OI-768 実機 iPhone SE3(xcuitest モード・E2EX-CMP)の横向きのボトムシートで、`tap("#row_sheet_17", scroll: .down)` が「the target's centre is covered by button "シートを閉じる"」の注記つきの ✅ で、実際に押されたのはシートの先頭の「選択肢 3」(`sheet=opt3`)。名指した覆いは背面の全画面の閉じるボタン(スクリム)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 要測定・測る口を足す・低頻度
- 運用: 要注意 — 別の部品を押して注記つきの緑。押した後の結果を確かめれば赤になる(続く赤も違う部品を名指す)
- 優先度: 中 — 誤った緑(注記はあるが名指しが違う)。xcuitest モードの実機に限る
- 費用: 重 — 見込み・不確か: DSL の回の撃った瞬間の木が記録に無い(足跡の枠では選択肢 3 と重ならない)

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r2 phys F3
- 観測: 手元の実機 iPhone SE3・E2EX-CMP「ボトムシート」・横向き(667x375)・`fleetest run --project E2EX-CMP --platform ios --port 8133`(xcuitest)。`rotateTo(.landscape)` → `tap("#btn_open_sheet", scroll: .down)` → `tap("#row_sheet_17", scroll: .down)`(足跡: 払い5本・`elementFrame 29.5,112 608x43.5`・reason found)✅(注記つき)→ `select("#txt_sheet_result", scroll: .up).textIs("sheet=row17")` ❌ actual "sheet=opt3"。DSL 1/1(report scenario-20261210-045622-112-Phys2_X_X1.md)
- 別の手段: MCP で同じ手順 3 回 → `sheet=opt3` 2/3・`sheet=dismissed` 1/3(row17 は 0/3)。3回目の木は `row_sheet_17 (29,78 608x56)`・`選択肢 3 (244,88 101x24)` = 中心 (333,106) は選択肢 3 の枠の中なのに、ft_scroll_to は「NOT hittable … hidden under a bar or overlay」と言いつつ止まり、ft_tap は「シートを閉じる (0,0 667x375) is drawn over the center」と背面の全画面ボタンを名指して撃つ。`ft_scroll_to #btn_open_sheet` を挟んだ1回は row17 を押せた
- 原因の観測: 一部 — MCP の形は観測済み(木: 対象の中心は見出しの `選択肢 3` の枠の中・名指しは背面の (0,0 667x375))。探索が見出しの下に置いたまま「found」で止まる点も足跡(reason found)で観測。DSL の回の押し違いの理由は材料不足(撃った瞬間の木が無い)
- 直し方: 原因を測る — DSL の回で撃つ直前の木を trace に残し、中心を覆う要素の名指し(`OcclusionGeometry` の選び方)が背面の全画面ボタンを手前に数えた理由を読む。塗り順の無い木なので、手前を型・面積で補う直しは入れない(fm-occlusion.md・OI-170)。探索が「隠れている」と分かりながら止まる点は、見出しの下から出す寄せ(`liftCoveredTarget`)が働かない理由を測る
- 関係: OI-583(SE3・xcuitest・CMP で探索の払いが前面の層を閉じる)の近縁。1回の DSL 観測なので低頻度を付けた

### OI-814 シナリオの途中でアプリがクラッシュレポートを残さずに消えた(`simctl terminate`・jetsam)後、`launchApp()` が起こし直して通ると、緑の記録のどこにも「途中でアプリが居なくなった」事実が残らない
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 要測定・測る口を足す
- 運用: 要注意 — アプリのクラッシュを隠した緑。落ちた後のステップが失敗すれば appCrash が載る(残るかが後のステップの成否で決まる)
- 優先度: 中 — 誤った緑だが、シナリオの検証は事実どおりに通っている
- 費用: 重 — 見込み: `launchApp()` の中に「止めていないのにアプリが居なかった」を見る口を足す(両 OS・起動の所要に響くかを測る)

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r4 ilocal2 F1・amax F2
- 観測①(ilocal2 F1・手元 iPhone 18 Pro(iOS 27.2)-04・E2EX-iOS・inapp-boost・2/2・run 20261212-193552Z-1ea4e334・-194234Z-48a8611e): `wait(12)` の間に `xcrun simctl terminate` → `launchApp()` → `type` → `textIs("number=78")` ✅。全行 ✅・appCrash / errorLogs なし・2回目の launchApp は 2129ms(居たアプリへの起動と区別できない)。`kill -SEGV`(.ips が出る形)では「⚠️ the app crashed while this scenario was running, but no step observed it: …ips」がコンソールと scenario の md に出るが、結果 JSON と run の md には載らない(1/1)
- 観測②(amax F2・M1Max Pixel 10 Pro(Android 17)-01・E2E-Android・4/4): `tap("#btn_crash_confirm")` → `launchApp()` → `exist("#txt_home_marker")` ✅ → シナリオ ✅。crash バッファには各回の FATAL EXCEPTION があり、失敗の回はこの行を ⚠️ に載せている = 材料は読める
- 原因の観測: iOS は観測済み(コード)— `Sources/FTCore/AppCrashRecord.swift:2-7` の検出は失敗を注釈する経路(`InAppDriver` / `InAppLauncher.crashAnnotated`)だけ、`AppUnderTestLife.swift:7-9` も processGone を失敗の時点に限る。緑の .ips の警告は `ScenarioRunnerMain.swift:906-916`。Android の緑の経路に crash バッファを読む口が無いのは推測
- 直したところ(2026-12-13・DR-318): クラッシュレポートが残る形(iOS の .ips・Android の crash バッファ)は、緑の回も結果 JSON の `appLossNotices` と run の要約の警告に残す。残るのは観測①の `simctl terminate` の形(.ips が出ない)と jetsam
- 次の一手: 起動の手が「居なかったアプリを起こした」ことを、起動の所要に響かずに見分けられるかを測る(居たアプリへの起動と所要では区別できない = 観測①の 2129ms)
- 関係: DR-317(クラッシュの後の分岐・操作の断り)

### 次の一手: 反例と見分ける
### OI-847 ft_batch の中で「画面が変わらなかった」の定義が2つあり、飲まれた tap の検知(`ContentSignature.same`)と snapshotAfter・注記の比較(`looksUnchanged`)が同じ前後の木で食い違いうる
- 状態: 経路確定
- 確認: 6a5e28c0b + 作業ツリー(2026-12-14 のリファクタリングの調査。コードを追った結果・デバイスで再現していない)
- 属性: 要測定・反例と見分ける
- 運用: 合否に響かない — MCP の注記(「tap had no visible effect」と「unchanged」系)が片方だけ出る・出ないだけ
- 優先度: 低 — MCP だけ・注記だけ
- 費用: 軽 — 見込み: どちらの定義に寄せるかを `NoteCoverageTests` のコーパスと MCP 監査の木の全数で前後を突き合わせて決める

出典: 2026-12-14 のリファクタリング(段3: MCP と DSL の判定の重複の洗い出し)
- 観測(コード): `MCPServer+Batch.swift` の `flagUnchangedTap` は `ContentSignature.same`(DSL の飲まれたタップの診断と共有。type・id・label・value・enabled・checked・frame を整数に丸めて比べる)。`MCPServer+Snapshot.swift` の `looksUnchanged`(snapshotAfter の撮り直し・waitForChange・ft_batch の最後の木の無変化の注記。呼び手は `Self.looksUnchanged(` で引ける)は、キーボードの出入り(`KeyboardWait.isShown`)・要素数・`truncatedCount`・ref も見て、enabled は見ず、frame は丸めずに比べる
- 食い違う形: キーボードだけが出入りした tap(`looksUnchanged` は「変わった」・`ContentSignature.same` は「同じ」= 飲まれた tap の注記が出る)、enabled だけが変わった tap(逆)、1pt 未満の frame の揺れ(`looksUnchanged` だけ「変わった」)
- 原因の観測: 定義が2つあることはコードで確定。どちらに寄せるべきかの材料(実際に食い違った回)は無い。`looksUnchanged` のキーボードの扱いは意図した規則(.claude/rules/mcp.md ④)なので、寄せるなら `ContentSignature` 側へキーボードの出入りを足す形が候補
- 次の一手: 2つを1つの FTCore の判定にまとめた版で、コーパスの前後の木の組を全数当て、注記の発火が増えた・消えた組を1件ずつ見る
### OI-848 MCP の「アラートが出た」の注記で、前の木のアラートを描かれていない(0x0・画面外)ものまで数え、同じラベルのアラートが前面に出たのを言わないことがある
- 状態: 経路確定
- 確認: 6a5e28c0b + 作業ツリー(2026-12-14 のリファクタリングの調査。コードを追った結果・デバイスで再現していない)
- 属性: 要測定・反例と見分ける
- 運用: 合否に響かない — MCP の注記が出ないだけ
- 優先度: 低 — MCP だけ・注記だけ
- 費用: 軽 — 見込み: 前の木の側も `AlertTreeScope.frontInAppAlert`(描かれている・いちばん手前)で数える形に変え、コーパスの全数で発火の差を見る

出典: 2026-12-14 のリファクタリング(段3: MCP と DSL の判定の重複の洗い出し)
- 観測(コード): `MCPServer+Hints.swift` の `appearedPromptNote` と `MCPServer+Batch.swift` の `batchAlertAppearedNote` は、前の木のアラートを型が alert の要素全部(大きさ・位置を見ない)のラベルで集め、今の木の側は `AlertTreeScope.frontInAppAlert`(描かれている・いちばん手前)で取る。前の木に同じラベルの描かれていないアラートが残っていると、今の木で前面に出たアラートを「元からあった」と読んで注記を出さない
- 原因の観測: 数え方の非対称はコードで確定。描かれていないアラートが前の木に残る形を実際の木で見たことは無い(材料不足)
- 次の一手: コーパスと MCP 監査の木から、型が alert で描かれていない要素を持つ木を数える。0件なら費用に見合わないとして消す

### OI-851 「動いたか」の比較が、比べる領域を前後の木で別々に採るので、領域が片方だけで採れた・前後で違う容器に決まった回は、止まっている一覧を「動いた」と読む
- 状態: 経路確定
- 確認: 20ec125c4(2026-12-14 のリファクタリングのレビュー。コードを追った結果・デバイスで再現していない)
- 属性: 要測定・反例と見分ける
- 運用: 要注意 — 起きると MCP の `ft_swipe` は読み直しを使い切って「The list may still be coasting」と言い(約 6〜10 秒)、DSL の探索は端の判定が遅れる。合否を誤った緑へ倒す筋書きは無い
- 優先度: 低 — 起きた回を見たことが無い・遅さと注記だけ
- 費用: 軽 — 見込み: 領域を前の木で1回だけ採り(前の木で採れなければ後の木)、両方の木をその同じ領域で絞る。コーパスと E2EY の探索の画面で発火の差を見る

出典: 2026-12-14 のリファクタリング(段2)のコードレビュー
- 観測(コード): `SearchContentRegion.sameContent` は `region(step, in: a)` と `region(step, in: b)` を別々に計算してそれぞれの木を絞る。探索の側(`StepExecutor+ScrollSearch.swift` の署名と飛び越しの判定)も各読みで `SearchContentRegion.region` を採り直す。領域は「名指し → 申告された容器 → 形から採った容器(`ContainerGeometry.overflowingContainer` が画面中央を含むとき)→ nil = 木全体」の順で決まるので、一覧の外の要素(ティッカー・切られた子を失った見出し)が変わって形から採った容器が片方の木だけで nil になると、片方は容器の中だけ・片方は木全体の比較になり、必ず「違う」になる
- 原因の観測: 経路はコードで確定。実際の木で領域が前後で食い違った回は見たことが無い(材料不足)
- 次の一手: コーパスの連続した読み(探索の trace の `read rN` の container)で、同じ探索の中で container が変わった・nil になった回を数える。0件なら費用に見合わないとして消す
- 関係: なし

### OI-849 FM が止まった機械で、テキストの可視性検証が OCR だけで判定すると、数字の 0 を英字の O と読んで(`行 C00` → `行 COO`)描かれている行を「見えない」と赤にする
- 状態: 再現済み
- 確認: b17845510(2026-12-14 の回帰・1回)
- 属性: 要測定・反例と見分ける
- 運用: 要注意 — 誤った赤。FM が生きている機械では FM の判定が先に出るので起きない(この回は手元の FM が breaker で止まっていた)
- 優先度: 中 — 誤った赤で回帰を止める。FM が止まった機械でだけ・OCR の読み違いの形に依る
- 費用: 重 — 見込み: `OCRHomoglyphs`(今はキリル・ギリシャの同形の英字だけを畳む)と同じ所で、期待が数字を含む語に限って O と 0(・l と 1 等)を寄せる。寄せると「描かれていない」を見逃す側へ倒れるので、コーパスと陽性対照(95_描かれていない文字)で発火の差を見る

出典: 2026-12-14 の回帰(`Scripts/regress.py`)の E2EX-Android / android / `30_伸縮するヘッダ.swift` S0010 scene 3(手元の Emulator)
- 観測: `scrollToTop` の後の `exist("#row_c_00")` が「text visibility check failed (on screen, judged by OCR alone because FM gave no verdict): present in the tree but not visually visible [textMismatch] observed="行 COO"」で赤。失敗時の切り抜きには「行 C00」がはっきり描かれている(木の枠 0,1008 1280x168・容器 #recycler_collapse の上端と同じ)。手元の FM は text・vision とも breaker で止まっていた(`~/.fleetest/fm-history.ndjson` に ModelManagerError 1001 / SensitiveContentAnalysisML error 15)
- 原因の観測: 観測済み(読み + コード)— OCR の読みが `COO`。突き合わせの前の畳み(`OCRHomoglyphs.linesForMatching`)は数字と英字の取り違えを扱わない。失敗文の「容器の端に接している」は帰属の候補として出ただけで、切り抜きでは切れていない
- 次の一手: OCR だけの判定の記録(コーパス・過去の結果 JSON の observed)から、期待と observed が O/0・l/1・I/1 の取り違えだけで食い違う回を数え、寄せた場合に緑へ変わる陽性対照が無いかを確かめる
### OI-796 Android(View)の全面の窓のボトムシート(BottomSheetDialog)を素の `scrollUp()` で閉じても `modal-gone-after-scroll` が付かない(付くのは「閉じたなら…」の仮定形の注記だけ)
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 要測定・反例と見分ける
- 運用: 合否に響かない — 注記の欠落(シートが閉じたことを事実として言わない。後の検証が赤なら仮定形の注記が手がかり)
- 優先度: 低 — 注記
- 費用: 軽 — 見込み: 前面の窓の覆いの数え方に全面の押せる要素(`touch_outside`)を足す。不確か: 窓の枠の値を採っていない

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r1 aultra F1
- 観測: M1Ultra Pixel 10 Pro(Android 17)-01(DSL)・-02(MCP)・E2EX-Android の `#nav_sheet` → `#btn_open_sheet`・縦横。DSL 3/3: `scrollUp()` ✅ の note は「the swipe started on #touch_outside — a full-screen touchable; if a sheet or dialog was dismissed, name the list inside it with scrollFrame:」(横は「… a swipe there can dismiss a sheet or dialog」)だけで `modal-gone-after-scroll` なし → 直後の `select("#txt_sheet_result").textIs("sheet=dismissed")` ✅(run 20261212-181606Z-094f67ae ほか)。MCP 4/4: `ft_tap #btn_open_sheet`(木に `touch_outside (0,0 1280x2856)`・`#design_bottom_sheet`)→ `ft_swipe finger:down` の後の木は `sheet=dismissed`・シートの要素なし、応答に閉じた旨の文なし
- 原因の観測: 推測 — `FrontModalWatch.cover` の Android 側は `ScrollStartCover.floatingWindow`(`Sources/FTCore/ScrollStartCover.swift:135`)で、窓が画面の端から離れているときだけ覆いと数える(上下いっぱいの窓を数えないのは OI-609 の 12/09 の読みで観測済み)。このシートの窓は `touch_outside` が画面全体なので nil になり比べない筋(activeWindowFrame の値は採っていない)。探索の関所は同じ形を「a full-screen touchable … was in front … it was gone」と言える
- 直し方: 原因を測る — 送りの前後で `activeWindowFrame` と `cover` の値を採る。数えていないなら、全面の押せる要素が送りの前にあって後に消えた形を DR-311 の注記に足す(分割画面・3ボタンナビの窓を誤って数えないことを全 SUT で確かめる)
- 関係: 8befebcdd(DR-311)の取りこぼし。OI-434(暗幕が木に無い形)とは別で、こちらは木に全面の `touch_outside` がある
- 観測(2026-12-13・要測定の周・M1Max Pixel -01・E2EX-Android `#nav_sheet` → `#btn_open_sheet`・ブリッジの生の /snapshot 各1回): 原因は観測済み(木 + コード)— シートを開いた木の `activeWindowFrame` は全面(0,0 1280x2856)で、先頭に `touch_outside`(clickable・全面)と `design_bottom_sheet`(`stateActions: [expand, dismiss]`)。`FrontModalWatch.cover` の Android 分岐は `ScrollStartCover.floatingWindow`(縁から離れた窓だけ)を覆いにするので全面の窓では nil = 注記が出ない(DR-311 が「全幅のボトムシートは当たらない」と書いた範囲どおり)。シートの中身だけ送った回は両要素が残り、閉じた回は両方消えた(同じ材料で閉じた/閉じていないを見分けられる)
- 次の一手: `floatingWindow` が nil のとき `dismiss` を申告する要素か全面の押せる要素を覆いとして控え、「閉じた」の照合は既存の `ScrollSearchVerdict.androidCoverGone` の `.dismissible` / `.scrim` に任せる案を、全面の押せる要素を持つ普通の画面(全面のボタン・スナックバーの dismiss)で画面遷移を「閉じた」と誤発火しないか `SweepHarnessTests` のコーパスと CMP・Flutter・RN の Android のシートで数える

### OI-795 Flutter(Android)の数字だけの欄(digitsOnly)の**空の欄**へ英字だけを `type` すると、欄に1文字も入らないのに ✅(OCR が欄から1行も読めず、DR-315 の確かめが判定しない)。後の `valueIs("abc")` も ✅
- 状態: 再現済み
- 確認: 2026-12-13 の作業ツリー(DR-315 の直しの後)
- 属性: 要測定・反例と見分ける
- 運用: 要注意 — 打った後にアプリ側の表示(echo 等)を `textIs` で確かめれば赤になる。`valueIs` で欄を確かめる書き方は緑のまま
- 優先度: 高 — 黙って合否を誤る(DR-312 の「1文字も入らない形は赤」に反する)
- 費用: 重 — 見込み・不確か: 「何も描かれていない」と「読めない文字が描かれている」を OCR の行以外の材料(インク量)で見分けられるかが要る

出典: 探索的テスト(2026-12-13)の r1 alocal F2 の残り。DR-315 で、値のある欄への追記(`12` → `ab`)と、ラベル・placeholder が描かれている欄は赤になった
- 観測(2026-12-13・手元 Pixel 10 Pro -01〜03・E2EX-Flutter「入力の種類」の `#field_number`): 空の欄への `type(…, "abc")` / `"xyz"` が 3/3 で ✅・結果 JSON の notes に `typed-text-not-drawn` だけ(コンソールに出ない)。replace の `77` → `abc` も同じ。追記の `12` → `ab` は赤(DR-315 が効く)・数字の `77` は緑
- 原因の観測: 観測済み(結果 JSON + コード)— `TypedEchoOCRCheck.nothingDrawn` は OCR が読んだ行が0本のとき判定しない(空の欄・小さすぎる文字・OCR の不調を区別できない)。この欄は空のとき OCR が1行も読まない
- 次の一手: 欄の切り抜きのインク量(`OCROnlyVisibility` の `occlusionInkThreshold` と同じ材料)で、空の欄(インク無し)と描かれているが読めない文字(インクあり)を見分けられるかを、E2E・E2EX の入力欄の全数(空・placeholder あり・値あり)で確かめる
- 関係: DR-315 の残り。OI-720(パッドに無い文字の注記)とは別

### OI-821 開いた直後・再読み込みの直後の骨組みが 1 秒より長く居座る一覧で、`scrollToBottom()` が払っても動かないのを端と確定して ✅ になり、本物の行が足されても末尾へ行かない(E2EY A3 の罠。注記「did not move during 2 swipe(s)」)
- 状態: 再現済み
- 確認: 2026-12-13 の作業ツリー(DR-321 の直しの後)
- 属性: 要測定・反例と見分ける
- 運用: 回避可 — 送る前に読み込みの完了(本物の行)を `waitForDisplay` 等で待つ。末尾の行を確かめるシナリオは赤になる(✅ は送りのステップだけ)
- 優先度: 低 — 注記は出る・後続の検証で赤
- 費用: 重 — 見込み: 骨組みを見分ける判定が要る(DR-3。実アプリの全数で反例を確かめる)

出典: 探索的テスト(2026-12-13)の E2EY A3 の所見の残り。DR-321 で、ステップの開始から 1 秒の猶予の間に本物の行が出る形は直った
- 観測(2026-12-13・M1Ultra Pixel 10 Pro・E2EY の A3): 開いた直後・reload の直後に送る形は Flutter・View・RN(reload のみ)で「did not move during 2 swipe(s)」の ⚠️ のまま ✅、末尾の検証が赤(骨組みは約 2.0 秒)。RN の開いた直後だけ 1/1 で末尾まで行った。reload の後に `wait(0.3〜1.6)` を挟む形・再試行の直後の形は各 3/3 で末尾まで行った。普通の一覧の `scrollToBottom()` は 3/3 緑(誤った赤なし)
- 原因の観測: 観測済み(コード)— 猶予は `edgeClaimGraceAfterMove`(1.0 秒)で、骨組みがそれより長く居座ると、変わらない署名を端と確定する(DR-321 の既知の制約)
- 次の一手: 骨組みの形(同じ寸法の行の繰り返し・読み込み中の表示)を判定にする案を、実アプリのコーパス(`Tests/Fixtures/RealAppSnapshots/`)と E2E の一覧の全数で、普通の一覧の末尾と見分けられるかを確かめる(見分けられなければ据え置き)
- 関係: DR-321

### OI-669 横向きの CMP(Android)でドロワーを開いたまま裏を `tap(…, scroll: .up/.down)` で探すと、払いが暗幕でドロワーを閉じ、現れた裏のボタンを押して注記なしの ✅(覆いの控えが付かない = `androidCover: none`)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・反例と見分ける
- 運用: 要注意 — 押した後に結果を確かめるシナリオなら赤になる(下の `select(…).textIs("drawer=none")` が `element not found`、`exist` 側は次の `textIs("drawerOpen=true")` が `drawerOpen=false`)。縦向きは払いがドロワーの面の上から始まり「nothing moved」で赤(正しい側)
- 優先度: 中 — 誤った緑だが、後続の検証で赤になる
- 費用: 重 — 見込み・不確か: 全面でない暗幕を覆いとして控える条件を広げると、他の形(暗幕でない clickable)で誤検知が出うる。a31ef12d8 の直し(全面の暗幕)を全数で突き合わせる必要

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 amax F1
- 観測: M1Max の Pixel 10 Pro(Android 17)-02・E2EX-CMP・ドロワー画面・横向き。再現は DSL 1/1・MCP 3/3(M1Max load1 12.6)。`tap("#nav_drawer"); rotateTo(.landscape); tap("#btn_open_drawer")` → `exist("#txt_drawer_header")` ✅ → `tap("#btn_open_drawer", scroll: .up, maxSwipes: 3)` ✅(注記なし)→ `exist("#txt_drawer_header")` ✅。結果 JSON の trace: `modal-watch {androidCover: none, at: search-start, start: 1428,384}` → `[swipe] swipe-down bridge-default` → `read r1 … ids -1 +3 moved=3` → `scroll-search-end {reason: found, element: #btn_open_drawer, swipes: 1}`
- 木(MCP の ft_snapshot): 開いた直後は `clickable "ナビゲーションメニューを閉じる" (1236,348 1620x860)`(全面でない暗幕)+ ドロワーの項目だけで、`#btn_open_drawer` は木に無い。払いの始点 (1428,384) は暗幕の上。払いの後 `ids -1 +3`(暗幕が消え、裏の `#btn_open_drawer`・`#txt_drawer_result`・`#txt_drawer_state` が現れた)。押した後の木は暗幕が再び出ている = 裏のボタンが押されてドロワーが開き直った
- 追加の再現(DSL・各 1/1・trace はどれも `androidCover: none` → 払い1本 → `ids -1 +3` → `reason: found`): `tap(…, scroll: .up)` ✅ → 次の `select("#txt_drawer_result").textIs("drawer=none")` が `element not found`(通算 tap .up は DSL 2/2・MCP 5/5)/ `tap(…, scroll: .down)` ✅(始点 1428,896)/ `exist("#txt_drawer_result", scroll: .up)` ✅ → 次の `textIs("drawerOpen=true")` が `actual "drawerOpen=false"`(検証の払いがドロワーを閉じた)/ `notExist("#txt_drawer_result", scroll: .up)` は ❌「element found via scroll search」(覆いに触れない)/ MCP の `scrollTo "#txt_drawer_state" direction: .up`(2/2)は ok で、後の木は暗幕が消え `drawerOpen=false`
- 期待: 探索の始めに暗幕(ラベル「ナビゲーションメニューを閉じる」の clickable・画面の右側だけ)を覆いとして控え、払いで消えたら止めて赤(a31ef12d8 の直しの形)
- 原因の観測: 観測済み(結果 JSON の trace `androidCover: none` = 探索の始めに覆いを控えていない・始点が暗幕の上・払いの後に暗幕が消えて対象が現れた)。控えなかった理由(全面でない暗幕を dismiss を申告する部品と見なさない等)は材料不足
- 直し方: 原因を測る — 覆いの控え(`androidCover`)を決める箇所が、全面でない暗幕を数えない理由を読む。条件を広げるなら固定コーパスと E2E の全 SUT で前後を突き合わせる(DR-3)
- 関係: a31ef12d8 の同じ型の別の形(全面でない暗幕のドロワー)
- 関係(2026-12-11・OI-670 の読み): OI-670・671 とは別の原因 — CMP の Android は塗り順が無く `coveredTouch` を通らない。探索の始めに覆いを控える `androidCoverAtSearchStart` が控えるのは全面の clickable か `dismiss` を申告した要素だけで、全面でない暗幕 (1236,348 1620x860) は控えない。材料不足: 暗幕が `stateActions` に `dismiss` を申告しているか(ft_snapshot の生の木で確かめる)
- 材料(2026-12-11・手元 Pixel 10 Pro -02・E2EX-CMP・ドロワー・横向き・`fleetest snapshot --json`): ドロワーを開いた木の暗幕は `clickable "ナビゲーションメニューを閉じる" (1236,348 1620x860)`・`z: 7` で、`stateActions` に `dismiss` を申告しない(全面でもない)= 控える2つの条件のどちらにも当たらないことを確認。`#btn_open_drawer` は木から消える(裏は木に無い)。直し方の形: 全面でない押せる要素を探索の始めの覆いとして控える条件を足す(例: 前面の窓の残りを埋める押せる要素)。反例(全面でない大きな押せる要素 = カード・一覧の行)と見分けられるかを固定コーパスで先に数える

### OI-691 xcuitest モードの実機 iPhone(横向き)で、縦の探索(`scroll: .down`)の「画面に1つだけの領域の中を払い直す」救済が、横のカルーセルの中を縦に 26pt 払って先頭のタグを押し、アプリの状態を変える。`notExist` は「何も動かなかった」の注記つきの ✅ で、続く `textIs` の赤は前の tap に誤って帰属する
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・反例と見分ける
- 運用: 要注意 — 探索が押した結果は後の検証でしか分からない(赤になる)。notExist 自身は ✅ のまま。既定の inapp-boost モードでは押さない
- 優先度: 中 — 誤った緑(状態を変えた探索を「何も動かなかった」と言う)+ 事実と違う帰属
- 費用: 重 — 見込み・不確か: 救済が横の容器を選ぶ条件(縦の一覧が木に無いので候補が棚だけ)は未読。OI-435・OI-597 の近縁で、容器の軸の判定(`runsOtherAxis`)を測る必要

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r2 phys F1・F2
- 観測(F1): iPhone SE3(実機・00008110-000260242EEB801E・iOS 26.6)・xcuitest(profile ios-device)・E2E-iOS(SwiftUI)のスクロール画面・横向き(667x375)。DSL 1/1(run 20261208-201357Z-bef5bc52): `launchApp(); rotateTo(.landscape); tap("#nav_scroll", scroll: .down); tap("#tag_05")` → `select("#txt_tag_selected").textIs("tag=tag_05")` ✅ → `notExist("#no_such_phys9b", scroll: .down, maxSwipes: 2)` ✅ + 注記「absence was verified only over the part that was swiped: no swipe moved anything although the tree reports a scroll area on this axis (… may have missed a pager or carousel)」→ `select("#txt_tag_selected").textIs("tag=tag_05")` ❌ actual "tag=tag_03"。trace: `g02/g04 [swipe] swipe-up bridge-default` の後 `g06 [container-redirect-swipe] swipe-up 334,255>334,229`。木: `#carousel_tags scroll (16,214 635x56)` の中に `#tag_03 (291,211 81x62)` = 払いの始点 (334,255) は `#tag_03` の上。縦の一覧は横向きで高さが潰れて `#list_rows` が木に無い(deferred の「横向きで一覧が潰れる」= SUT の配置)
- 追加: MCP(XCUITest 経路)`ft_scroll_to "#row_25"` 5/5 で同じ `container-redirect` の後 `tag=tag_05` → `tag_03`(直前に tag_05 を押して確かめてから)。赤の側でも押す: run 20261208-203016Z-9bcd70c2 の `tap("#row_33" / "#row_25", scroll: .down)` の赤 2/2 で、起動直後(tag=-)から失敗時の木が `tag=tag_03`(失敗文は「swipe inside the only scroll area (16,215 635x56): nothing moved」)= DSL xcuitest 計 3/3
- 対照: 既定の inapp-boost モード(profile ios-physical-inapp-boost)は同じ notExist の trace に同じ `container-redirect-swipe 334,255>334,229` があるが `tag=tag_05` のまま ✅(1/1・run 20261208-200921Z-fa0af2bd)・`tap("#row_25", scroll: .down)` の赤の失敗時の木も `tag=-` のまま = in-app の払いは押さない
- 観測(F2): F1 の最後の赤の失敗文が「text does not equal: expected "tag=tag_05", actual "tag=tag_03" … (when the preceding tap id=tag_05 was fired, #row_01 overlapped the target's centre on this device, so the touch may have landed on #row_01 instead) / If #row_01 is part of a sheet or panel, close or collapse it first; otherwise scroll the list before this step until the target is clear of it」。事実: 直後の `textIs("tag=tag_05")` は ✅ で、値を変えたのはその後の notExist の探索の払い。`#row_01` は横向きで潰れた一覧の木の残りで画面には描かれていない。対処文の「一覧を送れ」は潰れた一覧に従えない
- 期待: 縦の探索の救済で、縦に送れない(横にしか動かない)カルーセルの中を縦に払わない。撃って何かを押した(状態の文字が変わった)回を「何も動かなかった」と言わない。検証の赤は、間に画面を触る別のステップ(探索の払い)があり同じ値を前に検証で確かめているなら、前の tap に帰属しない
- 原因の観測: F1 は観測済み(trace = `container-redirect-swipe` の始点が横のカルーセル `#tag_03` の枠の中・26pt の縦の払い。XCUITest の短い払いがボタンの押下になったことは MCP 5/5 と DSL の状態の文字の変化で確認)。救済が横の容器を「画面に1つだけの領域」に選ぶ理由は未読 = 推測。F2 は推測(直前の tap の遮りの控えを、間の探索を挟んでも持ち越している筋書き・コード未読)
- 直し方: 原因を測る — 救済の容器の選び方が軸(縦の探索 × 横の棚)を見ない箇所を読み、固定コーパスで前後を突き合わせる。F2 は遮りの控えの寿命(間に別のステップが挟まったら捨てる)を読む
- 関係: OI-435(横の払いが縦の一覧の行を押す形・こちらは縦の救済が横の棚のボタンを押す形)・OI-597(縦の探索が横の棚を縦の容器に数える)の近縁
- 原因の観測(2026-12-11・コードの読み + 手元 Sim -01 の xcuitest の木): 救済(`StepExecutor+ScrollSearch.swift` の `uniqueScrollContainer` で払い直す2か所)は容器の軸を見ない。`ContainerGeometry.scrollContainers` が縦の探索で外すのは横だけを申告した容器(iOS のブリッジは `scrollActions` を送らない)と、子の並びが横(`childrenFlow`)の容器だけで、`childrenFlow` は容器の枠に ±1pt で収まる子が3つ未満なら nil(= 外さない)。E2E-iOS のスクロール画面の横向きの木で `#carousel_tags (78,218 718x56)` の子のタグ7つは全部 `(…,215 …x62)` = 上下に 3pt はみ出して1つも数えられず、縦の一覧 `#list_rows` は横向きでは木に無い(OI-427)ので、カルーセルが唯一の縦の容器になる。同じ数え方でも `recordSameAxisAreas` は `runsOtherAxis` で横の容器を外す(救済と案内だけが外さない)。直し方の形: ①救済にも `runsOtherAxis` を掛ける(inapp-boost の `scrollExtent` でだけ効く・xcuitest は材料なし)②`childrenFlow` で払う軸と交わる向きのはみ出しを許す(反例: 横向きで1段だけ見える縦のグリッド = E2EX の Grid・E2EY の Staggered、横のページャの中を縦に探す形 = `#pager_main`)③軸の言えない容器だけが候補なら払わずに `scrollFrame:` を案内する(反例: OI-58 の低い縦の一覧)。どれも固定コーパスと5 SUT の横向きの木で発火の前後を数えてから

### OI-788 Android の CMP の ExposedDropdownMenu(入力欄のポップアップ)を開いたまま `scroll:` で探すと、関所が通して探索の払いがポップアップを閉じる(同じ画面の DropdownMenu は断る)
- 状態: 再現済み
- 確認: e33fb4cfc(2026-12-11)
- 属性: 要測定・反例と見分ける
- 運用: 赤になる側 — ただし払いがポップアップを閉じる副作用がある(失敗文は「after 1 scroll(s) it was gone」で閉じたことを言う)。回避: 先にポップアップを閉じる
- 優先度: 低 — 赤・副作用は失敗文が言う
- 費用: 重 — 見込み・不確か: 窓の行の旗で見分けたいが下記の反例があり、一般の性質で分けられるかが未確認

出典: 探索的テスト(2026-12-11・版 e33fb4cfc・`_work/explore-20261211/`)の r3 aultra F3
- 観測: M1Ultra Pixel 10 Pro -01・E2EX-CMP の `#nav_menu` → `#field_fruit`(果物の入力欄のポップアップ)で `ft_scroll_to #nope maxSwipes:1`(MCP 10/10・ft_batch 1/1・DSL 1/1)が 1 本払って「a window smaller than the screen … was in front when the search began, and after 1 scroll(s) it was gone」。撃った後の木で選択肢 `opt_fruit_*` が消える。同じ画面の DropdownMenu(`#btn_open_menu`)は「the app's own dialog window」と名指して断る
- 原因の観測: 観測済み — dumpsys の窓の旗が、果物のポップアップは `fl=NOT_TOUCH_MODAL ALT_FOCUSABLE_IM WATCH_OUTSIDE_TOUCH`、DropdownMenu は `fl=WATCH_OUTSIDE_TOUCH HARDWARE_ACCELERATED`。`OwnDialogWindows.linesLandedOn` が点の無い問いで NOT_TOUCH_MODAL の窓を落とすので `OwnDialogWindows.namedWithoutPoint` が空になり、関所 `ownDialogSearchGate` は `.clear`
- 直し方: WATCH_OUTSIDE_TOUCH の窓を点の無い問いで数える案は**反例があり採らなかった**(2026-12-11): E2E-CMP のパスワード欄のカーソルのつまみの実物(`ForegroundWindowsTests.testCursorHandleWindowFromARealDumpIsNotTouchModal` の 2026-11-29 の dump)が `fl=NOT_FOCUSABLE LAYOUT_NO_LIMITS WATCH_OUTSIDE_TOUCH` を持つ(View の E2E-Android のつまみ・選択のつまみは `NOT_FOCUSABLE` だけ = 同日に Emulator で確認)。旗で分けるなら、つまみの NOT_FOCUSABLE とポップアップの「焦点を取る」の違いが一般の性質と言えるかを、他のポップアップ(AutoCompleteTextView の候補・Spinner)の旗で先に確かめる
- 検証の所要: 約 20 分(dumpsys の窓の旗の読み比べと既存の dump の突き合わせ)
- 追記(2026-12-11・探索 r4 aultra F3・MCP 3/3・DSL 1/1): View 版 — E2EX-Android の Material の入力欄のドロップダウン(`#field_fruit`・行3つ・scrollable の申告なし)を開いたまま探すと、断らずに払って閉じ、失敗文は閉じたことを「moved ? … the labels in the scroll area changed」と言う(同じ画面の PopupMenu は断る)。原因は材料不足

### OI-723 縦の探索・寄せのドラッグで、始点がボタンの枠の外 12pt 以内の帯から避けられないとき、そのまま撃って押下がボタンに拾われうる
- 状態: 再現済み
- 確認: 4d5d05670+作業ツリー(2026-12-09)
- 属性: 要測定・反例と見分ける
- 運用: 要注意 — 押下が拾われると探索の途中でボタンを押す(遷移・入力クリア)。帯の外に置き場がある画面は始点を帯の外へ寄せる(直した側)
- 優先度: 中 — 誤った操作になりうる
- 費用: 重 — 見込み: 帯の中の始点で押下が拾われる条件(向き・隙間の幅・フレームワーク)を測ってから、断るか別の始点にするかを決める

出典: 探索的テスト(2026-12-09・`_work/explore-20261209/`)の r3。横向きの E2E-iOS の「入力クリア」で枠の外 4pt/6pt の始点が 3/3 で押下になった
- 直した側: `TapTargetGeometry.dragStartOffPressables` は帯(`dragStartPressableSlopPt` = 12pt)の外の候補を先に探す
- 残り: 帯の外に置き場が無いときは従来の枠だけの避けへ戻り、帯の中から撃つ。帯を「撃たない」判定(`dragStartIsBesidePressable`)に含めた版は、行が 12pt 未満の隙間で並ぶ一覧(E2E-iOS のホームの `#nav_diagnostics`・E2EY-RN の高さの揃わないグリッド)で見切れた行の寄せを全部断り、回帰で 4 件赤になったので外した
- 原因の観測: 推測(帯の中の押下は横向きの入力画面で観測しただけ。縦向きの一覧の 8pt の隙間からの寄せは回帰で全部通っている = 帯の中でも拾われない形がある。どちらかを見分ける材料はまだ無い)

### OI-660 テキストの可視性検証の失敗文が、FM が切り抜きに無い文字を作った読み(「100% natural, 100% safe, 100% effective」)を「端末のモデルが拡大して読んだ文字」として observed= に載せる
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・反例と見分ける
- 運用: 合否に響かない — 赤は正しい(要素の中心が容器の外)。読み手が「画面にその文が出ていた」と取りうる
- 優先度: 低 — 文言
- 費用: 軽 — 見込み: OCR 段の読みと FM の転写を同じ失敗の記録に並べて、切り抜きに無い文字かを見分ける材料があるかを測る

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r3 ilocal F3
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2E-CMP のライフサイクル画面・横向き・4/4(同じ切り抜きに毎回同じ文): `rotateTo(.landscape)` → `openURL("fte2ecmp://screen/lifecycle?tag=x&n=2")` → `select("#txt_last_deeplink").textIs("deeplink=…")` ❌「text visibility check failed (on screen): present in the tree but not visually visible [textMismatch] the on-device model, reading the area enlarged, read "100% natural, 100% safe, 100% effective", not the expected text observed="100% natural, 100% safe, 100% effective" — the element's centre is outside the scroll container …」。添付の切り抜きは白地にタブのボタンの紫の上端と文字の欠片だけ。要素 (78,322 392x24) はタブ(y 334〜)の下に潜っている
- 原因の観測: 材料不足 — FM の転写が切り抜きに無い文を返したことまでは切り抜きとの照合で観測。なぜその文を返したか・OCR 段が何を読んだかは記録に無い
- 直し方: 原因を測る — 失敗の記録に OCR 段の読みも残し、FM の転写と食い違う回の扱い(「FM は当てにならない読みを返した」と言う・幾何の理由を主に言う)を決める。FM の判定の段は fm-occlusion.md の規律に従う
- 直し(2026-12-08・未コミット): textMismatch の失敗文に、同じ切り抜きを OCR 段が読んでいればその読み(`; OCR read "…" there` / `; OCR found no text there`)を並べる(`ocrReadingFact`。判定は変えない)。**残り**: FM が切り抜きに無い文を返した理由と、OCR と食い違う回を「当てにならない読み」と言うかの判定(見分ける材料が無い)
- 一部を直した(2026-12-11): OCR が1行以上読み、その読みと FM の転写が文字を1つも共有しないときだけ、失敗文にOCR の読みの後ろに「it shares no character with the on-device model's reading, so the observed text may not be what is drawn there」を添える(`ocrReadingFact`。どちらが誤りかは言わない・判定は変えない)。**残り**: OCR が空の回(この項目の元の観測)は、FM だけが薄い字を読めた回と FM が作った回を同じ材料で見分けられない = 材料不足
- 材料(2026-12-11・探索 r4 imax F1・M1Max・CMP の iOS・横向き・3/3): deeplink 表示の行(`#txt_last_deeplink`)がタブに潜る形の可視性検証の赤で、trace に `fmTranscript "100% FREE"` と `fmEnlargedTranscript "100% natural, 100% safe, 100% effective"` が並ぶ。cropDump の PNG はタブの紫の上端だけでどちらの文字も無く、OCR は空 = 通常の読みと拡大の読みが別々の作り話。失敗文の observed= には拡大の読みだけが載る。縦向きの CMP(2/2)と横向きの RN・Flutter(各 2/2)は緑。直し方の候補: 2つの読みが食い違い OCR も空の回は observed= に載せない(読みの信頼を言えない)。原因(なぜ FM が作るか)は対象外

### OI-681 E2EX-Flutter(iOS)の横向きで、キーボードに押さえられて 22pt だけ残った一覧の中の複数行の欄への `type(…, scroll: .down)` が、探索は 12pt の切れ端を「found」にして押し、焦点が移らず 422 で赤(06dc726c1 の直しが届かない形)
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・反例と見分ける
- 運用: 回避可 — 先に `hideKeyboard()` する(人はキーボードを閉じて打てる)。間欠("a\nb" で 4 回中 2 回)
- 優先度: 低 — 回避可・間欠。誤った失敗
- 費用: 重 — 見込み・不確か: 「found」で終わる経路には、本数を使い切る間際だけ働く救済(06dc726c1)が届かない筋(推測)。12pt の切れ端を見つけたと数えない条件は反例(欄が本当に小さい画面)との見分けが要る

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 ilocal2 F4(12/08 iultra F4 の再発・文言は変わった)
- 観測: 手元 iPhone 18 Pro(iOS 27.2)-04・E2EX-Flutter 入力の種類・横向き・`#field_number` に打った直後(キーボード表示中)。DSL 1/1(run-20261209-043609-629c1d51 の Ilocal29_XFlutter.S0010): `launchApp()` → `rotateTo(.landscape)` → `tap("#nav_inputs", scroll: .down)` → `type("#field_number", "7")` ✅ → `type("#field_multiline", "a\nb", scroll: .down)` ❌ `execution error: The driver returned an error (422): after tapping id=field_multiline, keyboard focus did not move when the target was tapped …` / `If the target is a text field, it may be mostly under the soft keyboard (only a sliver shows above it): close the keyboard first (hideKeyboard()) or scroll the field into view`。trace: `scroll-search-end` = `container=0,209 874x22`・`elementFrame=16,218.8 842x12.2`・`swipes=7`・`reason=found`・払いは全部 `swipe-up 437,228>437,215`(13pt)で `moved=1/max0〜12.2`。失敗時の echo は `number=7`・`lines=1`(欄は空)
- 追加の再現: `Ilocal29_XFlutter2`("ab"・3 本)は 3/3 ✅(探索の終わりは同じ trace で、type は「fell back to XCUITest」で通った。ただし検証の `lines=1` は空の欄でも出るので入ったかは確かめ切れていない)。`Ilocal29_XFlutter3`("a\nb"・`lines=2` で確認)は 3 回中 1 回 ❌ 同じ 422・2 回 ✅。合計: "a\nb" で 4 回中 2 回 ❌・"ab" で 3 回中 0 回 = 間欠。12pt の切れ端を押す形そのものは 7/7(trace で同じ)
- 期待: 一覧がキーボードに押さえられて欄が切れ端しか出せないなら、キーボードを閉じてから送る(06dc726c1 の直しの救済の届く形)。少なくとも 12pt の切れ端を「見つけた」として押さない
- 原因の観測: 一部 — 探索が 22pt の容器を払って 12pt の切れ端で found にしたことは trace で観測。06dc726c1 の「閉じて数え直す」救済は「本数を使い切る間際」だけなので、found で終わるこの形には届かない筋は推測
- 直し方: 原因を測る — 容器の高さが対象の高さに満たないとき found で止めずキーボードを閉じる段へ入れる条件を、固定コーパスと E2E の全 SUT で前後を突き合わせる
- 関係: 06dc726c1 の同じ型の別の形。12/08 iultra F4 の再発

### OI-738 横の棚と縦の一覧がある画面で縦の一覧の行を横に探した赤(`tap("#row_30", scroll: .right)`)に、縦に探す案内の直し(24782ee39)の「縦の一覧の行なら scroll: .down で探せ」の案内が出ない(Android の CMP・Flutter・RN の縦向き/iOS の SwiftUI・RN の横向き)
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 要測定・反例と見分ける
- 運用: 合否に響かない — 赤は正しい。従っても届かない対処文(横の棚 `#carousel_tags` を withScrollRight の容器に勧める)だけが残る
- 優先度: 低 — 文言(従えない対処文)
- 費用: 軽 — 見込み: Android の形は門の条件(`!contentEverMoved`)の1箇所。iOS の RN の形が材料不足なので、軽く収まらなければ形ごとに分ける

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r1 alocal F3・imax F3
- 観測(Android・alocal F3): 手元 Pixel 10 Pro(Android 17)-01/-02・E2E のスクロール画面・縦向き・CMP 1/1・Flutter 1/1・RN 1/1(Alocal1_C/B.S0080): `tap("#nav_scroll")` → `tap("#row_30", scroll: .right, maxSwipes: 2)` ❌。CMP・RN は「A scroll area matching this direction is declared on screen (scrollFrame: "#carousel_tags") — consider wrapping the step in withScrollRight(…)」だけ、Flutter は案内の行なし。Flutter の結果 JSON(E2E-Flutter run 20261209-184015Z-fda1c4fd の Alocal1_B.S0080)の trace は `contentEverMoved: true`・`lastSend: container-redirect-swipe`・`g07 … top=tag_04 … moved=1`(救済の払いが横の棚を送った)。CMP・RN は最初の払いが `#row_05` / `#row_04` を押した表示の変化を「moved 149 / 125 of 1280」と数えた(既知 OI-435 の形)
- 観測(iOS・imax F3): M1Max iPhone 18 Pro(iOS 27.2)-01/-02・E2E-iOS(SwiftUI)のスクロール画面・横向き 2/2(run-20261210-035628-a5ed928c の Imax1_L.T02 ほか)。縦向きの同じ形(`.left`)2/2 は「If it is a row of the vertical list ("#list_rows"), search with scroll: .down (or .up).」が出る。横向きの in-app の木には縦の容器 `#list_rows` が無い(行 `#row_01`〜`#row_04` と `#carousel_tags scroll (78,218 718x56)` は居る)。E2E-RN(iOS)の横向き 2/2 も案内なし(棚の中を 431pt ずつ端まで送り逆走査 7 本の後に赤)で、このときの木には `other id=list_rows scroll (78,149 718x75)` が居る
- 原因の観測: 一部 — Android の形は観測済み(コードと trace): 案内の門 `verticalListSearchHint`(`Sources/FTCore/StepExecutor+ScrollSearchAbsence.swift:179〜186`)は `!result.contentEverMoved` と `result.stoppedUnmoving` を要り、救済の払いが横の棚を送った回・押した表示の変化を「動いた」と数えた回で門が閉じる。iOS の SwiftUI は縦の容器が木に無い(`verticalListOverflows` が立たない筋 = 推測)。RN(iOS)は容器が木に居ても出ない理由が材料不足(棚の中へ払い直して端まで送った枝で `contentEverMoved` が立つ筋 = 推測)
- 直し方: 原因を測る — 「横の中身が1度も動かなかった」の判定を、対象の軸と別の軸の容器(横の棚)の動き・押した表示の変化で崩さない形にできるかを読む。iOS の縦の容器が木に無い形は、行が縦に並ぶ事実(行の枠)から言えるかを既存の SUT で反例と突き合わせる(MN-108)
- 関係: 縦に探す案内の直し(24782ee39)の取りこぼし。OI-435(枠なしの横の払いが縦の一覧の行を押す)が Android の CMP・RN の入口
- 検証の所要(2026-12-11): 門 `verticalListSearchHint` の `!contentEverMoved` を読んだ・約 30 分。外すと横の棚を送り切った普通の横探索の赤にも案内が出る(境が木に無い)。Flutter(救済の払いが棚を動かした)と CMP・RN(押した行の表示の変化 = OI-435 の形)で `contentEverMoved` の立つ理由が別 = 1つの門の緩めでは扱えない。材料不足。測るなら Android E2E のスクロール画面で `tap("#row_30", scroll: .right, maxSwipes: 2)` の trace から `contentEverMoved` の根を分ける
- 材料(2026-12-11・探索 r4 alocal F2・版 04c0446ef): Android の View・RN で `tap("#row_30", scroll: .right, maxSwipes: 2)` の `contentEverMoved` が立つ根は、横の払いの始点の行(View `#row_05`・RN `#row_04`)がタップとして届いたこと(表示が `selected=row_05` に変わり `#txt_row_selected` の幅 193 → 318・隣の `#txt_ticker` の x 277 → 402 = trace の `moved=2/max125 text=1` と一致)。縦の一覧・横の棚は動いていない = OI-435 の形が門を閉じる。Flutter の「救済の払いが棚を動かした」形は未取得。検証の所要(2026-12-11): 材料の読み・約 10 分。直すには押した表示の変化を「中身が動いた」から外す判定が要る(OI-435 と同じ境界)= 据え置き

### OI-797 Flutter の iOS(inapp-boost)の横向きで、キーボードに窓が縮んで一覧が 9pt の帯に潰れると、探索はキーボードを閉じる救済に入らず「Pass scrollFrame or close the keyboard.」と従えない案内で赤(どちらも従えない)
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 要測定・反例と見分ける
- 運用: 合否に響かない — 赤そのものは正しい可能性が高い(`hideKeyboard()` も閉じられずに赤)。対処文が従えない(9pt の帯にはどの scrollFrame も払えず、キーボードは閉じられない)
- 優先度: 低 — 文言(従えない対処文)
- 費用: 軽 — 見込み: 救済の入口の条件(下端がキーボードの上端ちょうどの形)を広げる1箇所。不確か: 広げた条件が別の形で救済を撃たないかの確かめ

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r1 ilocal F2・im4 F1・iultra F1
- 観測: 常設の E2EX-RN 36_入力の種類 S0050 と同じ手順(`tap("#nav_inputs", scroll: .down)` → `type("#field_first","ab")` → `rotateTo(.landscape)` → `type("#field_bottom","xyz", scroll: .down)`)を E2EX-Flutter(iOS・inapp-boost)で回すと、手元 iPhone 18 Pro -02・-03(ilocal・4/4)・M4Max -01・-02(im4・2/2)・M1Ultra -01・-02(iultra・3/3)の計 9/9 が ❌「element not found after 2 scroll(s) (nothing moved at all …): id=field_bottom: the soft keyboard covers (0,218 874x184) [search: round 0: not in the tree; round 1: not in the tree (moved 0 of 9); …]」+「Pass scrollFrame or close the keyboard.」。失敗文に閉じる試みの事実が無く、trace にも閉じる段が無い(`scroll-search-end container=none reason=content-unmoving swipes=2`)。失敗時の木は `[9] other scroll (0,209 874x9)`・`[11] textField "姓" value="ab" (16,209 842x9)`(Flutter は viewport をキーボードの上へ縮める)。同じ画面で `hideKeyboard()` を挟むと「tapping (91, 199) above the keyboard did not close it, and then sent Enter … did not close it either」で赤(im4・iultra 各 1/1)= 案内の close the keyboard は従えない。対照: E2EX-iOS(SwiftUI)の同じ手順は ✅(ilocal 3/3・iultra 1/1)・E2EX-RN は欄の焦点を外して閉じる注記つきの ✅・E2EX-CMP は救済に入り「the search could not close it without side effects (tapping (91, 199) above the keyboard did not close it)」の 51c445d6f の文で赤(CMP の容器 `other scroll (62,262 750x120)` は丸ごとキーボードの下。人が閉じられるかは未確認で数えない)
- 別の形(ilocal・数字の欄から始める S0020): 容器 22pt・閉じる試み(tapping (54, 212))は走って失敗した後、8 本払って(多くが moved 0 of 22)「the content was still moving when the last swipe was used, so the end was not reached」= 動いていないのに「まだ動いていた」と言う
- 原因の観測: 観測済み(木 + コード)— 救済の条件 `keyboardCoversContainerBottom`(`Sources/FTCore/StepExecutor+KeyboardCover.swift:426`・呼び手 `StepExecutor+ScrollSearch.swift:1736`)は `keyboard.y < container.y + container.height - 1` を要るが、容器 (0,209 874x9)・キーボードの上端 218 では 218 < 217 が偽 = 覆っていないと判定して `closeKeyboardWithoutSideEffects` に入らない。救済が走らないと `StepExecutor+ScrollSearchMessages.swift` の else 側の「Pass scrollFrame or close the keyboard.」が出る。同じファイルの `keyboardBoundsContainerBottom`(窓が縮んだ一覧も含む)はこの値で真。iultra の trace の `container=none` と木の容器の食い違いは未読
- 直し方: 救済の入口を、容器の下端がキーボードの上端に接して潰れた形(`keyboardBoundsContainerBottom`)にも広げ、閉じられなければ 51c445d6f の失敗文(閉じられなかった事実・scrollFrame を勧めない)にする。広げる前に、縦向きの Flutter の一覧が端で止まった回(下端がキーボードに接するが端に届いている)など、救済を撃つべきでない形と見分けられるかを既存の SUT の全数で確かめる(撃つとキーボードを閉じる副作用が出る)。S0020 の「still moving」の文は別に読む
- 関係: 6d0d6681d / 51c445d6f(横向きのキーボードの下の一覧の救済)の取りこぼし。常設の再生は RN の S0050 だけで、窓を縮めるフレームワークの形が無い
- 追記(2026-12-13・探索 r5 ilocal2): 近縁の CMP の形 — 手元 -04・inapp-boost・E2EY-CMP の反転チャットを横向きにして `type("#field_chat","hello")` → `tap("#btn_send")`(`count=61` = 送信は届いた)の後の `tap("#msg_60")` が、キーボードに一覧が押し潰されて木に行が1つも無い状態で「tapping (236, 163) above the keyboard did not close it … if it is not on this screen at all, neither waiting nor scrolling helps」で赤・`hideKeyboard()` を案内しない(1/1・未反復。`hideKeyboard()` で閉じられるかは未確認)
- 観測(2026-12-13・要測定の周・M1Max iPhone 18 Pro -01・5/5): 容器 `(0,209 874x9)` の下端 218 とキーボードの上端 218 が一致し、`218 < 217` が偽で救済に入らない(台帳の trace の `container=none` は払いに渡した明示枠で、幾何の容器とは別 = 食い違いではない)。縦の対照 5/5 緑は `contentEverMoved: true` で救済の別条件が守る。入口を `keyboardBoundsContainerBottom` にも広げると、新しく撃つのは「縦で1回も動かず対象が木に無い」形 = E2EX・E2EY の入力系を縦横で回して発火を数えてから

### OI-798 Flutter の iOS(inapp-boost)でメニュー・ダイアログ・ボトムシートを開いたまま裏の対象を探す・確かめると、覆いを名指さず「waitSeconds: を足せ」「scroll: .up で探せ」と従えない案内で赤になり、裏への `notExist` は注記なしの緑(MCP は同じ木から「画面の大半が空 = 覆いが置き換えた」と言う)
- 状態: 再現済み
- 確認: 88be31446(2026-12-13)
- 属性: 要測定・反例と見分ける・木に材料なし
- 運用: 要注意 — 覆いを開いたままの裏への `notExist` は注記なしの緑(裏の要素を確かめるなら先に閉じる)。tap・検証の赤は正しいが、対処文に従っても届かない(横のシートの `scroll: .down` は約 45 秒払う)
- 優先度: 中 — 注記の無い誤った緑(先に閉じれば避けられるが知識が要る)+ 従えない対処文
- 費用: 重 — 見込み・不確か: 「画面の大半が空」の判定は fleetest-mcp にだけあり、FTCore へ移して DSL と共有するのと、覆いの無い画面(短い画面・絵だけの領域)での反例の確かめが要る

出典: 探索的テスト(2026-12-13・版 88be31446・`_work/explore-20261213/`)の r2 ilocal2 F1・imax F1・ilocal(OI-200 ①の再発の記録)・im4(OI-609 の再発の記録)
- 観測(ilocal2 F1・手元 iPhone 18 Pro(iOS 27.2)-04・縦横 計 8/8): E2EX-Flutter のメニュー画面で `tap("#btn_open_menu"); exist("#menu_item_copy"); tap("#field_fruit")` → `cannot resolve the locator: id=field_fruit` +「add waitSeconds: to this step」(縦横 2/2・run-20261213-032529-2b1b9fcb)。失敗時の要素一覧はメニューの3項目とスクロールだけで、絵では欄の右側がメニューの横に見えている。検証の `exist("#txt_menu_result")` も `element not found`(notes は `xcuitest-tree-no-match` だけ)。E2E-Flutter の AlertDialog(縦横 2/2・run-20261213-033841-578347d2)・E2EX-Flutter のボトムシート(横 2/2・run-20261213-034253-8f6ca2c1)も同じ。`scroll:` つき(2/2・run-20261213-034108-70716c91)は払いをメニューの中(`swipe inside the only scroll area (16,162 112x160): nothing moved`)へ撃った末に「search with scroll: .up」
- 観測(imax F1・M1Max -01/-02・broadcast 各 2/2・run 20261212-183206Z-233987a5・load1 36〜52 / 10 コア): E2EX-Flutter の横のボトムシートを開いたまま裏の `notExist("#btn_open_sheet")` ✅(notes なし)→ `tap("#btn_open_sheet", scroll: .down)` ❌ 45 秒(払い 8 本 + 逆向き 15 本・「round 2〜6: the content was replaced」・「search with scroll: .up」)。メニュー × 縦横の `tap("#field_fruit", scroll: .down)` ❌ 5.7 秒「nothing moved … search with scroll: .up … add a longer waitSeconds:」
- 観測(openURL の形・各 1/1): E2E-Flutter(手元 -01・run-20261213-033229-d892cd19 / M4Max -01・scenario-20261213-032713-936)でダイアログを開いたまま `openURL(…lifecycle…)` → 絵では暗幕の裏に着地画面が描かれ、`textIs("#txt_last_deeplink")` は「element not found」だけ(失敗時の木はダイアログの3要素と全面の staticText "Dismiss")
- 対照: 同じ手順の E2EX-CMP は「a modal view or popup layer … close the modal first」、E2EX-RN は裏が木に残り覆いを案内、E2EX-iOS(SwiftUI)は notExist に absence-behind-modal が付き tap は覆いを名指す
- 原因の観測: 一部 — 木(MCP の `ft_snapshot`)はメニューで `scrollView (16,162 112x160)` と項目3つだけ(覆いの入れ物も裏の要素も無い)、横のシートで先頭に `staticText "Scrim" (0,0 874x120)`(Flutter の ModalBarrier の a11y ラベル)が居て裏は消える(観測済み)。同じ木で MCP の応答は「63% of the screen has no element in the tree at all — a modal, sheet or menu may have replaced it」と言う(ilocal2 の ft_rotate・imax の ft_snapshot)。この判定は `Sources/fleetest-mcp/MCPServer+WebViewHints.swift:117` にだけあり、DSL の失敗文・否定の検証は使わない(MN-5 の「判定は1箇所」の取りこぼし)。in-app が Flutter の覆いを `modalScope` で申告しないのは OI-200 ①の材料(名前の "Scrim" / "Dismiss" からの推測は採らない)
- 直し方: 「画面の大半が木に無い」の判定を FTCore へ移して MCP と DSL で共有し、DSL の見つからない失敗文では waitSeconds・逆向きの案内より先に「前面の覆いが裏を木から外した可能性・閉じてから」を言い、否定の検証には注記を付ける(合否は変えない・新しい検知は警告から)。先に既存の SUT と実アプリのコーパス(`SweepHarnessTests`)で、覆いの無い画面で発火しないことを確かめる
- 関係: OI-200 ①(据え置き・Flutter の iOS の残り)を新しい材料(MCP の判定)で切り出した項目。OI-609(Flutter のダイアログで窓の行が無い形の残り)・OI-716(半分のシートの裏の行)と同じ根の可能性
- 観測(2026-12-13・要測定の周・M1Max iPhone 18 Pro): ①menu は縦横とも裏への `notExist` に既に `tree-underreported` が付く(`StepExecutor+Assert.swift:320` が `TreeCoverage.underreports` を使う = 台帳の「判定は MCP にだけある」は古い)。メニューを閉じた画面の `notExist` には付かない(同じ材料で見分けられた)。裏への `tap` の見つからない失敗文は覆いを名指さない ②sheet は縦横とも `notExist` に注記が付かない。木は上端の Scrim から下端の行まで画面を埋め「画面の大半が空」に載らない = 見分ける材料が木に無い(OI-200 の申告待ち)
- 次の一手: menu だけ、見つからない失敗文に `underreports` の注記を足す案を `SweepHarnessTests` と既存 SUT の全数で発火を数えてから入れる。sheet は木に材料なし

### 次の一手: 再現待ち
### OI-850 E2E-iOS の陽性対照 `93_待つ間に出た登録済みのアラート`(xcuitest)で、待つ間に出た権限アラートを撃つ直前に閉じられず、撃ってから断られて撃ち直す形(`system-alert-retried`)で通ることがある(期待は撃つ前に閉じて通る)
- 状態: 再現済み
- 確認: c1844dacb(2026-12-14 の陽性対照・1回)
- 属性: 要測定・再現待ち・低頻度
- 運用: 再実行で吸収 — 同じ HEAD で対照だけを手元で3回回すと3回とも期待どおりの緑。tap 自体は ✅ で、届けずに断られた操作の撃ち直し(DR-305 の確定した未達)なので二重の操作ではない
- 優先度: 低 — 陽性対照の期待との食い違いだけ。シナリオの合否は緑のまま
- 費用: 重 — 見込み・不確か: アラートが撃つ直前の確かめより後に出たのか、確かめが出ているアラートを見落としたのかが分かっていない

出典: 2026-12-14 の陽性対照(`Scripts/e2e-negative.sh` の全体・41 本を4台で並列)の M1Ultra・iPhone 18 Pro(iOS 27.2)-01(run 20261214-051851Z-97303d36)
- 観測: `tap("#btn_late_target")` の注記が `system-alert-retried`・`waited-for-enabled`・`waited-for-system-ui` で、所要 9113ms。判定は「緑だが注記 system-alert-retried が付いた(別の救済で通った)」で ❌。同じ HEAD(c1844dacb)で手元の台へ対照だけを3回回すと3回とも ✅(retried なし)。リファクタリング(ba5d470c2・b17845510)で監視対象の `TouchAction.interactsByTouch` を移したが本体は同一
- 原因の観測: 材料不足 — 撃つ直前のアラートの問い合わせ(`StepExecutor+SystemAlertProbe`)の答えと時刻、アラートが出た時刻が結果 JSON に残っていない(tap の trace に問い合わせの足跡が無い)。負荷の下でアラートが問い合わせの後・撃つ前に出た筋書きは推測
- 次の一手: 次に出た回で、撃つ直前の問い合わせの答え・所要とランナーが断った時刻を並べる(足りなければ trace に問い合わせの足跡を足す)。負荷を重ねた機械で対照を反復して頻度を測るのも手
- 関係: なし

### OI-827 E2EX-CMP の iOS(inapp-boost)で、`hold("#btn_tooltip_anchor")` が XCUITest へ切り替わった回にツールチップが一度も出ず、押している間の `select("#txt_tooltip")` が空・続く検証が「element not found: id=txt_tooltip」で赤(ツールチップを出せること.S0010)
- 状態: 再現済み
- 確認: 2026-12-13 の作業ツリー(b98f65bc5 の直しの後の回帰)
- 属性: 要測定・再現待ち
- 運用: 再実行で吸収 — 同じ機械の他の回帰では緑(出たのは回帰の2回だけ・手順での再現は試していない)
- 優先度: 低 — 誤った赤(押していない側に倒れる)
- 費用: 重 — 見込み・不確か: 切り替えた長押しが指を下ろしたのか、下ろした後すぐ離れたのかが分かっていない

出典: 回帰(`Scripts/regress.py`)の M1Ultra・iPhone 18 Pro(iOS 27.2)-02(2026-12-11 の 20261211-190336 と 2026-12-13 の 20261213-213341。どちらも同じ機械・同じ台の番号)
- 観測: 開いた直後の `tooltip=hidden` は ✅。`hold(6s)` に「⚠️ fell back to XCUITest」が付き、ブロックの中の `select("#txt_tooltip")` が「not visible: returned an empty element」(✅ のまま)、続く検証が `element not found: id=txt_tooltip` で ❌。失敗した時点の木には `#txt_tooltip` が無く `#txt_tooltip_state` は `tooltip=hidden` のまま = アプリは長押しを一度も受けていない形。同じシナリオの緑の回(手元の結果)では hold 66ms・select 863ms で出ている
- 原因の観測: 材料不足 — 失敗した回の結果 JSON は M1Ultra のランナーのクローンにあり手元に無い。切り替えた理由と、XCUITest の長押しが指を下ろした時刻・離した時刻を採っていない
- 次の一手: 次に出た回の結果 JSON(M1Ultra のクローンの `TestProjects/E2EX-CMP/results/runs/`)から hold の足跡と切り替えの理由を読む。指が下りていないのか、下りた直後に離れたのかを分けてから直す(シナリオのコメントには、負荷の下で exist が 3.3 秒かかって指が先に離れた前歴がある)
- 関係: なし

### OI-378 Android の Emulator で、入力した欄を ACTION_SET_TEXT の後に見つけ直せず赤(文字は入っている)
- 状態: 再現済み
- 確認: ac3b32b62(2026-11-24)
- 属性: 要測定・再現待ち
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
- 再発(2026-12-10・探索 r1 aultra F5): Flutter・Emulator の形 — 横向きの E2EX-Flutter「入力の種類」で `type("#field_number", "5")` が「cannot type into the field that was tapped (the node could not be refreshed … the field is no longer in the tree while the keyboard is up … refind: 0 editable node(s) in the tree …)」500 で赤。M1Ultra Pixel 10 Pro(Android 17)-02・12回中1回(run 20261209-184148Z-943e94a3 の Aultra1_ProbeG.S0020)。同じ手順の -01・-03 は ✅、`type` → `hideKeyboard()` → `textIs` の9本は 9/9 ✅。原因の観測: 材料不足(失敗の時点の木で編集可能な節が 0)。12/07 phys F2 は CMP・実機の形
- 検証の所要(11/26): 台帳の読み 約3分
- 測定(2026-11-30・手元の Emulator emulator-5554・Android 17・連絡先の新規作成): 元の手 `type(".textField&&placeholder=名||.textField[3]", "タロウ")` と replace の2回を MCP で 3/3 緑(欄の値は打った文字・よみがなの欄は空のまま =
  元の観測の「よみがなの欄にも同じ文字が入る」画面の変化が手元の連絡先では起きない)。11/24 以降の結果・ログの全数に同じ文言は無い(今日の日付で当たったのは 11/8〜9 の記録の控えだけ)。測る口(Android ブリッジ 148 の見つけ直しの候補)は出たときに読む
- 検証の所要(11/30): 約10分
- 再発(2026-12-07・探索 phys F2): 探索 2026-12-07 の phys F2(Pixel 4a・実機・Android 13・Gboard・2340x1080)。E2E-CMP のテキスト入力画面を横向きにして `tap "#field_single"; type "#field_single" "rN"` が 6/6 で約 6 秒後に 500 の赤(「cannot type into the field that was tapped (the node could not be refreshed … no read after ACTION_SET_TEXT was accepted … ACTION_SET_TEXT accepted 1 time, the IME window is in front; the field is no longer in the tree while the keyboard is up (it may have been pushed below the keyboard …); refind: 1 editable node(s) in the tree, 0 with id field_single, tap point (1238,758), nearest editable bounds [180,388][2296,407] …, findEditable now picks none; whether the text reached the field is unknown」)。直後の `ft_hide_keyboard` で `#txt_echo_single` が `single=rN`(6 回中 5 回で読み、5/5 とも入っている)。キーボードは全画面でない(`mInFullscreenMode=false`)。同じ手順で View・RN・Flutter の Android(同じ 4a・横向き)は「closed the keyboard (back key)」で ✅・12/06 の縦向きの CMP も ✅・Pixel 3a(Android 12)の CMP の横向きも ✅(3/3)= 4a の横向きの CMP だけで 100%(6/6)。キーボードが出た後の木では `#field_single` が消え、編集可能な節は `#field_multiline`(高さ 19px に潰れた)1 つだけ = 欄がキーボードの下へ押しやられて木から外れ、見つけ直し(`findEditable`)が拾えない。なぜ CMP だけ外れるかは材料不足。「見つけ直しの候補の事実」(Android ブリッジ 148 の材料)がここで出ている。期待は、文字が入った欄を読み返せないだけなら、閉じてから読み返す(他の SUT の type と同じく「キーボードを閉じた」で ✅)か、6 秒待って 500 にしない。OI-378 の運用「再実行で吸収」は実機・横向きの形では当たらない(決定的)・優先度の見直しを検討する。DSL の同じ手のシナリオは未実施(MCP の ft_batch のみ)。
- 追記(2026-12-13・探索 r1 aultra F2): Flutter・Emulator の形の再発と、**打鍵は届いていた**材料 — M1Ultra Pixel 10 Pro(Android 17)-01・E2EX-Flutter「入力の種類」・横向き・5 回中 2 回: `type("#field_first","ab")` → `rotateTo(.landscape)` → `type("#field_bottom","xyz", scroll: .down)` → `hideKeyboard()` → `select("#field_first", scroll: .up)`(found・欄の上端 = 容器の上端)→ `type("#field_first","c")` が 500「cannot type into the field that was tapped (the node could not be refreshed, so reading it would return stale text, 4000ms waited; read back "ab", refresh failed, ACTION_SET_TEXT accepted 4 times, the IME window is in front; …) refind: 0 editable node(s) in the tree …」(run 20261212-180939Z-a11d4e58 ほか1回)。赤の直後の `ft_hide_keyboard` → `ft_snapshot` で `#field_first` の `value="abc"` = "c" は入っていた(届いた打鍵を「分からない」として赤)。View・CMP の同じ手順は ✅(各 1/1)。なぜ5回中2回だけ節の引き直しに失敗するかは材料不足

### OI-483 xcuitest モードで、Simulator のキーボードが日本語のかなのとき、`type` が欄に何も入れないまま注記付きの ✅ になる
- 状態: 再現済み
- 確認: 9177abc78(2026-12-02)
- 属性: 要測定・再現待ち・低頻度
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

### OI-406 `fleetest` という名前のプロセスだけ OCR が何も読めなくなり、doctor が ❌ と再起動を案内する(同じバイナリを別の名前にすると読める・シナリオの実行は読める)
- 状態: 再現済み
- 確認: d89c7a80d(2026-11-29。M2Ultra で 02:57〜03:12 に止まり、長生きのプロセスを止めて戻った)
- 属性: 要測定・再現待ち・低頻度・環境側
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
- 属性: 要測定・再現待ち・低頻度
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

### OI-198 Vision の異常で `existImage` が距離 0.000 の別の行を返す(機械の状態で出る)
- 状態: 再現済み
- 確認: 69b540faf(2026-12-09)
- 属性: 要測定・再現待ち・低頻度・環境側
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

### OI-633 文言の小物(要測定): 背景の板を「覆い」と名指す括弧が検証の失敗文の1行目に付く・`remote lock` の握り手を「another dispatch」と言い `--wait-lock` を案内しない・上へ押し出された対象を「キーボードの下」と言う
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・再現待ち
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
- 直し(2026-12-08・未コミット): ①覆いの名指しの括弧を1行目から次の行へ移した(`coveringHintNoted` を `FailureTextLayout.remedyLine` で返し、呼び手を `composed` に)。背景の板を名指さない判定は入れていない(木の順で手前と読む理由をデバイスの木で見ていない = fm-occlusion.md)②`--wait-lock` 無しのリモートの断りに「Pass --wait-lock <seconds> …」を2行目で案内する。握り手の種類(dispatch / `remote lock`)はロックの控えに欄が無く言い分けていない(欄を足すと控えの形式と版の変更 = DR-5)③「上へ押し出されて画面の上の外へ出る」形も括弧で言う(DSL・MCP)。上下を幾何で言い分けてはいない(元の位置が木に無い)。**残り**: ①の背景の板の名指しと②の握り手の種類
- 再発(2026-12-09・探索 r2 im4): 背景の板を覆いと名指す括弧(`(the target is covered by #pad_swipe / #pad_map)`)が、E2E-iOS・E2E-CMP のマップ画面の検証の赤に毎回付く(約 15 回)
- 追記(2026-12-09・探索 r2 imax): hideKeyboard の失敗文で「Enter was not sent: did not press Enter: …」と did not が二重に続く(E2EX-iOS / E2EX-CMP の数字欄・各 1/1)
- 一部を直した(2026-12-09・5e430bba7 の後): `hideKeyboard` の失敗文で「Enter was not sent: did not press Enter: …」と否定が2回並ぶ形を直した。remote lock の失敗文は1行目を事実だけにし、対処を2行目へ分けた(手元のロックの文も同じ形にした)。残り: 背景の板を覆いと名指す括弧・上へ押し出された対象を「キーボードの下」と言う形・ロックの握り手の種類(控えの形式を変える必要がある)
- 検証の所要(2026-12-11): 文言の出どころを読んだ・約 30 分。②の `--wait-lock` の案内と③の「キーボードの下」の文は 1917ff593 で直っていた(`RemoteDispatchWaitTests`・`StepExecutor+Assert.swift` の「a screen the keyboard pushes up can also lose rows off its top edge」)。**残り**: ②の握り手を「another dispatch」と言う形は `RemoteDispatchLockInfo` に `remote lock` とディスパッチを分ける欄が無い(控えの形の変更 = 重い)。①の背景の板を名指す括弧は `OcclusionSuspicion.covering` の幾何で選ばれ、板が選ばれた理由が材料不足
- 検証の所要(2026-12-11・2回目): 残り2つ(背景の板の名指し・ロックの握り手の種類)は探索 r4 で材料が増えていない・約 5 分。据え置き
- 再発(2026-12-13・探索 r3 ilocal): ①の形 — 手元 iPhone 18 Pro(iOS 27.2)-01・inapp-boost・E2E-CMP(iOS)のジェスチャ画面で、縦・横とも `textIs("#txt_tap_count")` の赤に `(the target is covered by #pad_swipe)` が毎回付く(3/3・run a88e106a S0030・b2e73583 S0010 / S0030)。スクリーンショットでは "tap=2" は板の上に見える。run の要約の「失敗」欄には載らない

### OI-648 実機 Pixel 3a の横向き(CMP)で、type の直後の `clearInput("#field_single")` が約3割で「the Android bridge refused to clear … (HTTP 409)」の赤になるが、欄は実際には空になっている
- 状態: 再現済み
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・再現待ち・低頻度
- 運用: 再実行で吸収 — 率は DSL 1/4・ft_batch 4/14。ただしシナリオが撃ち直すと二度目の操作になる(欄は既に空)
- 優先度: 低 — 実機の1台・低率(失敗文に理由も対処も無い)
- 費用: 重 — 見込み・不確か: 409 なのに欄が空になる理由(ブリッジが消した後に断ったのか、閉じる操作が消したのか)が未観測

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r2 phys F1
- 観測: Pixel 3a(93MAY0CY1M・Android 12)・E2E-CMP のテキスト入力画面・横向き(キーボード (0,344 2220x736) = 全画面ではない): `rotateTo(.landscape)` → `type("#field_single", "abc")` → `pressEnter()` → `type("#field_single", "de")` → `clearInput("#field_single")` ❌「the Android bridge refused to clear id=field_single (HTTP 409)」(2行目なし。DSL 1/1)。ft_batch で `type → clearInput '#field_single'` の組を 14 回 → 409 が 4 回・4 回とも直後の hideKeyboard の後の木は `single=`(空)。残りは「closed the keyboard (back key) — the target was not on the screen while the keyboard was up」の ok。MCP の `ft_clear_input`(焦点の欄)は 409「no-input-focus: nothing has input focus … the IME window is in front」。同じ状態の `pressEnter` は 3/3 で ime が +1。対照: 3a の View 4/4 ok・Pixel 4a の CMP(全画面キーボード)0/4
- 原因の観測: 文言は観測済み(コード) — `StepExecutor+ActionHelpers.swift:173` の `inputFocusMissMessage` が Android では理由も対処も付けずに返す(ブリッジの `no-input-focus` の本文を落とす・`StepExecutor+TypeClear.swift:1074`)。409 が返ったのに欄が空になっている理由は材料不足(ブリッジのログは見ていない)
- 直し方: 原因を測る — 出た回のブリッジのログ(消した操作と断った順)を取る。少なくとも失敗文に理由(焦点の欄が木に無い)と従える対処(hideKeyboard() → clearInput("#欄"))を出す。欄を読み返して空なら緑にするかは、届いたか分からない操作を撃ち直さない規律(DR-136)と合わせて決める

### OI-730 `ro.kernel.qemu` を申告しない仮想デバイスを TCP でつなぐと、実機と数える(未観測)
- 状態: 推測
- 確認: 作業ツリー(2026-12-10)
- 属性: 要測定・再現待ち・低頻度
- 運用: 要注意 — `adb connect` でつないだ台が Emulator 以外の仮想デバイス(Genymotion 等)のときだけ。`@RequiresDevice(.physical)` / `.virtual` の照合・プロファイル作成の `kind` が逆に効く。利用者向けの注意点(creating_testclass の notes・known_caveats)に書いた
- 優先度: 低 — 手元の運用は Android Emulator と USB の実機だけ。TCP の Android Emulator は `ro.kernel.qemu=1` で見分ける(直した)
- 費用: 重 — 見込み: 該当する仮想デバイスが手元に無く、何を申告するかを観測できない

出典: TCP でつないだ Android を serial の形で実機と数える件の直し(2026-12-10)のコードレビュー
- 原因の観測: 推測(レビューの指摘)。`AndroidPhysicalness.fromQemuProperty` は空を実機と読む。実測は Android 17 の Emulator(TCP 越しでも "1")と Pixel 4a / 3a(空)だけ
- 直し方: 該当する仮想デバイスで `getprop` の全体を採り、実機と見分けられる申告があるかを確かめてから判定に足す(目印を推測で足さない = MN-108)

### OI-750 探索の赤の案内が入力欄を探索の容器に勧める(「scrollFrame: "#field_multiline" … withScrollUp/Down(scrollFrame: "#field_multiline") で中を探せ」)。探している対象そのものを勧める形と、`scroll:` も scrollFrame も書いていないステップで「the specified scrollFrame resolved but leaves nothing to move」と言う形
- 状態: 再現済み
- 確認: e09150b34(2026-12-10)
- 属性: 要測定・再現待ち
- 運用: 合否に響かない — 赤は正しい(対象は画面に無い・画面の外)。従えない対処文と事実と違う言い方だけ
- 優先度: 低 — 文言(従えない対処文)
- 費用: 軽 — 見込み: 候補(`directionMatchedScrollFrameCandidate`)から対象自身と入力欄を外す条件1つ。「specified」は内部で scrollFrame を埋めた箇所を読むところから

出典: 探索的テスト(2026-12-10・版 e09150b34・`_work/explore-20261210/`)の r1 ilocal F2・imax F2
- 観測(ilocal F2): 手元 iPhone 18 Pro(iOS 27.2)-03・E2E-iOS(SwiftUI)のテキスト入力・横向き・キーボードあり・1/1(Ilocal1_KB.S0080): `type("#field_single","ab")` → `back()`(戻らない)→ `exist("#nav_input", scroll: .up)` ❌ の末尾「A scroll area matching this direction is declared on screen (scrollFrame: "#field_multiline") — consider wrapping the step in withScrollUp(scrollFrame: "#field_multiline") { } …」。`#nav_input` はホームのボタンでこの画面に無い・`#field_multiline` は入力欄(textView)
- 観測(imax F2): M1Max iPhone 18 Pro -01・E2E-RN のテキスト入力・横向き・2/2: `tap("#field_single")` → `type("xy")` → `hideKeyboard()` → `tap("#field_multiline")` ❌「element not brought onto the screen after 3 scroll(s) (nothing moved at all …): id=field_multiline (the target was in the tree at (79,379 716x64) with its centre outside the screen …) … (the specified scrollFrame resolved but leaves nothing to move, so the whole screen was swiped) …」+「… withScrollDown(scrollFrame: "#field_multiline") { } …」(report scenario-20261210-034631-945-Imax1_B_T05.md)
- 原因の観測: 一部 — 「specified」の文は `Sources/FTCore/StepExecutor+ScrollFrame.swift:363〜367` が `step.scrollFrame != nil || step.scrollFrameRect != nil` のときに立てる = 書き手が書いていないのにこのステップでは内部で scrollFrame が埋まっていた(どこで埋めたかは未読 = 推測)。案内は `StepExecutor+ScrollSearchMessages.swift` が `result?.directionMatchedScrollFrameCandidate` をそのまま言う(候補に対象自身・入力欄が入る条件は未読 = 材料不足)
- 直し方: 原因を測る — 候補を作る箇所と、scrollFrame を内部で埋める箇所を読む。直すなら候補から対象自身を外し、入力欄(textField / textView)を探索の容器に数えない(複数行の欄は中身がスクロールしても、別の要素の入れ物ではない)。「specified」は書き手が渡したときだけ言う
- 関係: 12/08 r2 ilocal2 の「入力欄を scrollFrame に勧める」(当時は台帳に載せていない)の別の形
- 一部を直した(2026-12-11): 入力欄(`SnapshotRenderer.textInputTypes`)を scrollFrame の候補から外し(唯一の容器の枝は数える前に外す)、書き手が scrollFrame を書いていない回は「the specified scrollFrame」でなく「the scroll frame in use」と言う。**残り**: 入力欄でない対象自身を勧める形は観測が無く材料なし
- 検証の所要(2026-12-11): コードの読み・直し・単体テスト・約 40 分
- 検証の所要(2026-12-11): 残りの形(入力欄でない対象自身を勧める)は探索 r4 でも観測なし・約 5 分。材料なしで据え置き

## 要判断

(いまは無い)
