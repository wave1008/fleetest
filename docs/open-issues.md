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
| 着手可 |  | 原因を観測していて(MN-108)、次の手が決まっているもの | 13 | OI-966・OI-967・OI-968・OI-969・OI-970・OI-971・OI-972・OI-973・OI-974・OI-975・OI-976・OI-977・OI-978 |
| 要測定 | コードを読む | 判定のコードが未読。デバイスは要らない | 8 | OI-959・OI-960・OI-961・OI-962・OI-963・OI-964・OI-979・OI-980 |
|  | デバイスで採る | 手順は再現済み。今の記録(木・trace)を採れば原因が分かる見込み | 12 | OI-378・OI-628・OI-682・OI-692・OI-907・OI-955・OI-981・OI-982・OI-983・OI-984・OI-985・OI-986 |
|  | 測る口を足す | 今の記録に原因の材料が残らない。先に記録の欄(ブリッジの申告を含む)を足す | 4 | OI-678・OI-905・OI-965・OI-987 |
|  | 反例と見分ける | 原因はほぼ分かっている。直す条件が別の形と区別できるかを既存の画面の全数で確かめる(MN-108) | 0 |  |
|  | 再現待ち | 手順では出ないか環境側。出た回を待つか soak で回す | 2 | OI-820・OI-988 |
| 要判断 |  | 直し方の選択をユーザーが決めるもの | 1 | OI-989 |
| 木に材料なし |  | 木(スナップショット)に判定の材料が無く、ブリッジの申告など別の材料が要るもの | 31 | OI-156・OI-161・OI-163・OI-170・OI-200・OI-205・OI-211・OI-216・OI-238・OI-245・OI-279・OI-386・OI-387・OI-411・OI-422・OI-434・OI-445・OI-448・OI-504・OI-526・OI-552・OI-555・OI-558・OI-570・OI-583・OI-604・OI-828・OI-853・OI-881・OI-923・OI-945 |
| 低頻度 |  | たまにしか出ない(数十〜数百回に1回)か、しばらく再現していないもの。効果の判定や再現に多くの周回が要る | 19 | OI-146・OI-161・OI-163・OI-198・OI-325・OI-405・OI-406・OI-412・OI-413・OI-450・OI-483・OI-552・OI-730・OI-775・OI-820・OI-916・OI-940・OI-941・OI-947 |
| 環境側 |  | OS・Simulator・GPU・マシンの側が原因と測定で分かった部分があるもの。ツールは検知と回復まで | 9 | OI-184・OI-198・OI-235・OI-406・OI-413・OI-425・OI-450・OI-482・OI-564 |
| 据え置き | 方針で直さない | 挙動が意図どおりか、DR・ユーザーの決定で直さないと決めたもの。方針を変えるときに見直す | 20 | OI-140・OI-172・OI-182・OI-186・OI-193・OI-195・OI-197・OI-206・OI-224・OI-225・OI-291・OI-379・OI-474・OI-526・OI-676・OI-758・OI-775・OI-928・OI-930・OI-932 |
|  | 材料が無い | 木・ブリッジに判定の材料が無く、直すにはブリッジの申告・版上げ・新しい測り方が要るもの。材料が手に入ったら見直す | 64 | OI-58・OI-161・OI-170・OI-181・OI-200・OI-201・OI-205・OI-210・OI-211・OI-216・OI-238・OI-279・OI-298・OI-386・OI-411・OI-435・OI-445・OI-448・OI-481・OI-483・OI-484・OI-504・OI-552・OI-604・OI-609・OI-670・OI-671・OI-720・OI-723・OI-730・OI-773・OI-777・OI-786・OI-788・OI-795・OI-821・OI-822・OI-834・OI-839・OI-853・OI-855・OI-865・OI-879・OI-881・OI-916・OI-917・OI-918・OI-919・OI-922・OI-923・OI-927・OI-933・OI-934・OI-936・OI-939・OI-940・OI-941・OI-943・OI-945・OI-946・OI-947・OI-949・OI-951・OI-952 |
|  | OS や機械の側 | OS・Simulator・機械の側が原因で、ツールは検知と回復までのもの。OS・機械が変わったら見直す | 10 | OI-184・OI-198・OI-235・OI-255・OI-406・OI-425・OI-450・OI-480・OI-482・OI-929 |
|  | 費用に見合わない | 直せるが、影響(文言・表示・時間の損・MCP だけ・既定でない経路)に対して重いもの。実害・利用者の実例が出たら見直す | 32 | OI-155・OI-168・OI-192・OI-194・OI-202・OI-204・OI-207・OI-208・OI-209・OI-219・OI-253・OI-256・OI-282・OI-370・OI-564・OI-687・OI-848・OI-851・OI-852・OI-920・OI-921・OI-924・OI-925・OI-926・OI-938・OI-942・OI-948・OI-950・OI-954・OI-956・OI-957・OI-958 |
|  | アプリの作り | ツールの誤りではなく、アプリ・SUT の配置や部品の作りによるもの。SUT・部品を直すときに見直す | 4 | OI-427・OI-441・OI-466・OI-860 |

低頻度の項目は、手順のシナリオが分かるものを `Scripts/soak.py` で空いた機械に回し続けて出た回を貯める(対象の表は `Scripts/soak-targets.json`・使い方は docs/verification/operations.md)。各ステップの判定の分かれ目は結果 JSON の `trace`(docs/results-json.md)に残る。

## 着手可

### OI-966 iPad の inapp-boost で、XCUITest へ回した `tap`・長押しが届かないまま ✅ になる
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 要注意 — 後続に結果の検証が無いと誤った緑
- 優先度: 高 — 黙って操作が落ちる
- 費用: 軽 — 直しは済み。残りはデバイスの確認

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- iPad Pro 11(iPadOS 27.3)で長押し 0/6・tap 0/4、対照の iPhone Air は全部届く。activate を挟まなければ iPad も 6/6。E2E-CMP・E2E-iOS の「ジェスチャ」が iPad 11 / 13 で赤
- 原因: 前面のアプリへの activate の直後、約 0.25 秒以内の合成タッチを iPad が落とす(0.17〜0.22 秒は 0/8・0.28 秒以上は 12/12)。`AppAttachDriver.snapshot` が前面に居ても毎回 activate していた
- 直しは作業ツリーに入れた(未コミット・単体テストは緑)。E2E-CMP「ジェスチャ」は iPad Pro 11 / 13 で緑になった。次の一手: E2E-iOS の「ジェスチャ」と MCP の長押し・tap を iPad で回し、通ったらこの項目を消す

### OI-967 欄が文字の1行より低く潰れた画面で、`clearInput` が消えていないのに ✅ になる(iPhone Duo)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 要注意 — 消した後に値を検証すれば赤にできる
- 優先度: 高 — 値が1文字も消えていないのに緑
- 費用: 軽 — 直しは済み。残りはデバイスの確認

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2E-CMP `#field_single` に入力 → 長押し → 消去で Duo 3/3・iPhone 18 Pro 0/3。欄の枠は 350x15 で、消去の前から文字が描かれていない
- 原因: 消去の後の絵だけを OCR で読み、「何も読めない」を「消えた」と扱っていた(ランナーは「8文字残っている」と断っていた)
- 直しは作業ツリーに入れた(未コミット・単体テストは緑・デバイスでは未確認)。次の一手: 上の手順をデバイスで回し、通ったらこの項目を消す。1行の下限は 20pt(`ClearResidualDrawn.minimumTextLineHeight`)

### OI-968 iPad の CMP(inapp-boost)で、ページャの中の一覧への `scrollToTop()` が1pt も動かさずに ✅ になる
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 要注意 — 注記「did not move during 3 swipe(s)」は出る
- 優先度: 高 — 決定的に起きる誤った成功
- 費用: 軽 — 直しの条件が足りない。直す箇所は分かっている

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EY-CMP「折りたたみヘッダ」S0010 が iPad Air 11 で 4/4・S0090 が 1/1。iPhone 17e・Duo・Pixel は 0/4。xcuitest モードでは出ない
- 観測: 画面の中心がページャの枠に入ると in-app の枠なしの払いが受理だけされて動かない。同じ画面で枠つきの払いは動く。どの要素が受理したかは記録が無い(外側のページャと推測)
- 直しは作業ツリーに入れた(未コミット・単体テストは緑)が、**iPad Air 11 では効かず S0010・S0090 とも赤のまま**。直前の枠つきの払いが 501(古い枠)になると `pathSwipeFallbackLatched` が立ち、払い直しの条件から外れる。次の一手: 立っていても払い直しは主ドライバへ直接送る(`ContainerRedirect.edgeRedirectAllowed` = in-app のアクセシビリティの scroll で送れるときは枠つきで払い直す)

### OI-969 本来の向きが横の端末で、`ft_rotate portrait` が成功と答えた直後に横へ戻る(Pixel Tablet)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 回避可 — 端末の自動回転を先に切る
- 優先度: 中 — MCP だけ。返した座標と ref が次の操作で使えない
- 費用: 軽 — 直しは済み。残りはデバイスの確認

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- Pixel Tablet(Android 17・自動回転 ON)で 6/6・Pixel 10 Pro 0/3
- 原因: 縦を端末の本来の向きと決めつけ、縦へ回した後に自動回転を元へ戻していた
- 直しは作業ツリーに入れた(未コミット・単体テストは緑・デバイスでは未確認)。次の一手: 上の手順をデバイスで回し、通ったらこの項目を消す

### OI-970 iPad の縦向きで、画面の 85% を超える `#id` 付きの要素が木から消え、「cannot resolve the locator」「scrollFrame … disappeared」で赤
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 回避不可 — `#id` で指せない。横向きなら出る SUT もある
- 優先度: 高 — 普通の書き方で避けられない赤
- 費用: 軽 — 直しは済み。残りは全 SUT のデバイスの確認

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2E-CMP・E2E-RN の `#pad_map` が iPad Pro 13 で各 3/3(iPad Pro 11 の CMP も赤)。電話は緑。E2EY-Flutter の `#list_queue`(全開のシート)・`#list_nested` も同じ形と見る(間引きが落とした瞬間は見ていない)
- 原因: `ScreenCoveringContainer` が面積の割合で落とすため、上下の帯の高さが固定の画面では背の高い機種だけ閾値を超える(`#pad_map` は iPad Pro 13 で 86.9%)
- 直しは作業ツリーに入れた(未コミット・ブリッジ版 393・単体テストは緑)。E2E-CMP の `#pad_map` は iPad Pro 11 / 13 で緑になった。id 付きは画面全体と同じ枠のときだけ落とす。木に出る要素が増えるので、次の一手は全 SUT の iOS の両モードで回すこと。Android の同じ規則(`SnapshotBuilder.shouldInclude`)は、View の枠組みの id が全アプリで増えるため変えていない

### OI-971 フローティングのキーボードを画面の幅いっぱい・下端までの覆いと扱い、覆われていない要素の前に戻るキーで閉じる(Android)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 合否に響かない — 押す前にキーボードが閉じる。閉じたことが合否に効く画面だけ注意
- 優先度: 低 — フローティングのときだけ
- 費用: 軽 — 直しは済み。残りはデバイスの確認

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- Pixel Tablet の Gboard で 3/3。面は x1453〜2196 だけなのに `(0,703 2560x897)` を覆いと言う。通常(下付き)の枠は正しい
- 原因: 触れる範囲は浮いた面と下端の操作帯の離れた矩形で、ブリッジはその外接の枠を申告していた
- 直しは作業ツリーに入れた(未コミット・Android ブリッジ版 181・APK はビルド済み・デバイスでは未確認)。API 33 未満は従来どおり

### OI-972 Android 11 で、点灯中の画面を消灯・ロック中と読み、操作の前に最大 20 秒待つ
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 合否に響かない — 時間の損
- 優先度: 中 — その端末の全操作の前に起きうる
- 費用: 軽 — 直しは済み。残りはデバイスの確認

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- Pixel 3(Android 11)の Emulator。原因: Android 11 の dumpsys は前面を `mResumedActivity:` で書き、`topResumedActivity=` だけを探していた(点灯中は出て、消灯中は消えることを確認)
- 直しは作業ツリーに入れた(未コミット・単体テストは緑・デバイスでは未確認)。次の一手: 上の手順をデバイスで回し、通ったらこの項目を消す。点灯+ロック中の出力は採れていない

### OI-973 折りたたみの Android で、`hinge()` の後に半開きのまま次のシナリオ・次の run へ残る
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 回避可 — シナリオの最後に `unfold()` を書く
- 優先度: 中 — 以後のシナリオが別の姿勢で走る
- 費用: 軽 — 直しも確認も済み。残りはコミットだけ

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- Pixel 9 Pro Fold で 3/3(E2E-Android 31_折りたたみ S0020 の後に `HALF_OPENED`)。利用者向けの docs は「呼ぶ前の状態に戻す」と書いている
- 原因: 半開きと全開を同じ「開いた」に写し、戻す必要が無いと判断していた
- 直しは作業ツリーに入れた(未コミット・単体テストは緑)。Pixel 9 Pro Fold で 31_折りたたみ の後に `OPENED` へ戻ることを確認した。次の一手: 直しをコミットしたらこの項目を消す

### OI-974 折りたたみの Android で、`screencap` の出力の先頭に警告文が混ざり、モニターの配信が PNG を読めない
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 合否に響かない — モニターの絵だけ
- 優先度: 中 — その端末のタイルに絵が出ない
- 費用: 軽 — 直しは済み。残りはデバイスの確認

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- Pixel 9 Pro Fold で `fleetest-devicepoll` が 10/10 失敗。先頭 347 バイトが「Multiple displays were found …」。対照の Pixel 10 Pro は正常
- 原因: 終了コードと空でないことだけを見て、PNG の署名を見ていなかった
- 直しは作業ツリーに入れた(未コミット・単体テストは緑・デバイスでは未確認)。次の一手: 上の手順をデバイスで回し、通ったらこの項目を消す

### OI-975 iPad のキーボードの「閉じる」キーを使わず、下の欄を送り出す処理も途中で諦めて赤
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 回避可 — 入力の順を変える・閉じるキーを座標で押す
- 優先度: 中 — 人なら閉じられる。iPad だけ
- 費用: 重 — キーが木に載らず、押す点を座標で決める必要がある

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2E-iOS「キーボードの下の欄」が iPad Pro 11 / 13 で赤。`hideKeyboard` は iPad で失敗(空きを叩く → Enter の2手だけ)。閉じるキーの座標を押すと 3/3 で閉じ、続く `type` も 3/3 で通る
- 送り出し: `liftCoveredTarget` の `maxLifts` 3 本で必要な約 288pt に届かない(iPad 11)・`keyboardUncoverDragArea` の床 120pt を見えている 76pt が下回り1本も送らない(iPad 13)
- 次の一手: 閉じるキーを木か型で見分ける材料(XCUITest の `keyboards.buttons`)があるかを iPad で採る。あれば Enter より先に押す。上限と床はその後で見直す

### OI-976 横向きの低いスクロール領域で、ほぼ全部見えている欄を探索が通り越して「見つからない」と赤(Android)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 回避可 — `scrollFrame:` を付ける(0/1 で出ない)
- 優先度: 中 — 決定的。文言も見えていた事実と逆
- 費用: 軽 — 判定は1箇所(`ContainerEndSliver`)

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- Pixel 8(Android 14・横向き)の E2EX-Android「入力の種類」`#field_multiline`。`ft_scroll_to` 3/3・`type(…, scroll:)` 5/5
- 原因: 高さ 245px のうち 244px が見えていたのに、下端が領域の端に接しているため「見えている部分だけ」と扱って1本送り、欄が上へ抜けた。戻りの送りでも拾えない。`type` の赤のうち2本は記録の形が違い、同じ原因とは言えない
- 次の一手: 前の周より見えている部分が増えた事実だけでは残りの量が分からない。送る量を領域の高さに合わせて抑える案を、短い領域と普通の領域の両方で確かめる

### OI-977 可視性の赤が、文字が画面の端・容器の端で欠けていることを言わない
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 合否に響かない — 赤は正しい
- 優先度: 低 — 文言だけ
- 費用: 軽 — 理由を足す1箇所

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2E-iOS「テキスト入力」S0050(iPhone Duo・枠の上端 y=-9)は `observed="singie-nero"` だけ、E2E-Android「テキスト入力」の `#txt_echo_wrapped`(Pixel Tablet・見えている高さ 4px)は「no legible text is drawn」だけ
- 原因: `scrollContainerClipFact` はスクロール容器だけを見て、画面の端を見ない。Pixel Tablet の形は容器で切れているのに言わない理由を読んでいない

### OI-978 電話の大きさを前提にした SUT・シナリオが、iPad・Duo・Pixel Tablet・横向きで赤になる
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 着手可
- 運用: 回避可 — その機種で回さない
- 優先度: 低 — ツールは正しい
- 費用: 重 — 画面・シナリオごとに直す

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- ①`swipePointToPoint` の固定の座標 ②E2EX-iOS「ボトムシート」S0030 の約 310pt の払いでは iPad のシートが閉じない(2/2) ③E2EY-CMP「スワイプの距離」S0010・S0040 は iPad Air 11 で全払いになる(7/7) ④E2EX-Android「ボトムシート」S0020・S0030 は横長の画面で一覧が 16px しか見えない ⑤E2E-CMP「セレクタ画面」S0010・E2E-iOS「テキスト入力」S0050 は Duo で検証する文字が画面の外へ出る ⑥画像の照合は、学習した画像と画面の幅が違う機種で距離が閾値を超える(E2E-Android「画像で要素を探す」S0030・S0040)
- 次の一手: `.claude/rules/e2e-sut.md` の「解像度に依存しない形」に沿って直す。⑥は利用者向けの docs に画面の幅の注意が無いので足す

## 要測定

### 次の一手: コードを読む
### OI-959 同名のデバイスが2台あるとき、台を名前だけで選ぶ経路が別の台を指す
- 状態: 推測
- 確認: 819683ab8(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 回避可 — デバイスに同じ名前を付けない
- 優先度: 低 — 同名の台がある機械だけ
- 費用: 重 — `/status` が udid を持つ版とそうでない版の経路が混ざり、呼び手ごとに確かめが要る

出典: 全体コードレビュー(2026-12-25)の2周目のレビュー(コードを読んで見つけた。デバイスでは再現していない)
- 起動中かどうか・アプリの在否・停止の相手を名前で引く。同名の起動中が2台あると先頭を使う: `ApiMonitorCommand+DeviceState.swift`(ブリッジとの対応付け)・`BridgeClient+AppLifecycle.swift` の `resolveTarget`・`SimulatorAppCatalog.bootedSimulatorUDID`・`InstalledAppCheck.simulatorInstallVerdict(deviceName:)`・`ExploreDriverResolver` の実機の経路
- 次の一手: udid を渡せる呼び手から udid で引く形へ替える(`BridgeIdentityCheck` と同じ「udid が両側にあれば udid で決める」)

### OI-960 供給の途中で外れた台の占有(lease)が、run の終わりまで残る
- 状態: 推測
- 確認: 819683ab8(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — 使わない台がその run の間だけ他のセッションから使用中に見える
- 優先度: 低 — run が終われば放される
- 費用: 重 — 供給・画面の確認・インストールの3段が別々に台を外すので、放す口を各段に通す必要がある

出典: 全体コードレビュー(2026-12-25)の2周目のレビュー(コードを読んで見つけた。デバイスでは再現していない)
- `ProfileRunner.buildWorkersWithFrontLoadedLease` は、ワーカーを作り終えた時点で用意できなかった台だけを放す。その後の画面の確認(`excludeOrRepairBlankScreenWorkers`)・描画の回復・インストールで外れた台は `SupplyLeaseHolder` が持ったままになる
- 次の一手: 供給の終わりに、残ったワーカーの鍵だけへ絞り直す1箇所を置けるか確かめる

### OI-961 ライブ操作: 宛先が替わった・届かない状態の、まれな形の取りこぼし
- 状態: 推測
- 確認: 819683ab8(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 回避可 — デバイスを選び直す
- 優先度: 低 — 表示と待ちだけ。操作が別の台へ届く形ではない
- 費用: 軽 — 番号ごとに1箇所。まれなので形を観測してから

出典: 全体コードレビュー(2026-12-25)の2周目のレビュー(コードを読んで見つけた。デバイスでは再現していない)
1. Emulator が別の serial で起動し直し、元の serial に誰も居ない回は、serve が断らずに失敗し続ける(`androidSwappedMessage` は読めない AVD 名を「替わった」に数えない)。別のデバイスを選んで戻ると直る
2. 他の機械の serve が断って終わる途中(ssh が閉じるまで)に送った操作は、届いていないのに「届いたか分からない」になる
3. 宛先が取れない回の一覧の取り直しが、切り替え直後の座標以外の操作では2回走る
4. `installedDevices` の応答がどの機械のものかを持たないので、期限切れの後に届いた古い応答が新しい要求の行に見えうる

### OI-962 後始末・ロック・プロファイルの小さな穴(まとめ)
- 状態: 推測
- 確認: 819683ab8(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — 番号ごとに書く
- 優先度: 低 — どれも特定の操作・設定のときだけ
- 費用: 軽 — 番号ごとに1箇所(3 と 5 は方針の確認が要る)

出典: 全体コードレビュー(2026-12-25)の2周目のレビュー(コードを読んで見つけた。デバイスでは再現していない)
1. `AndroidWebViewUpdate` は `pm install` の合否を終了コードでなく出力の `Success` で見る(続行するので、誤るのは表示だけ)
2. 再起動の段が毎回エラーで終わる台は、効かなかったという印が進まず、初期化の段に届かない(`BridgeProvisioner+RunnerRecovery.swift`)
3. `unlock --runner <機>` は、同じ発行者の別の Mac が `align` の間に置いたロックを外せる
4. `reportDir` に `profiles` などプロジェクト内で別の意味を持つフォルダを指定できる
5. リモートへ送る1本目の rsync は、手元の実行プロファイルをそのまま含む(2本目がランナー用に整えた版で上書きする)
6. 「すべて終了して閉じる」が、後始末中の孤児の `api run` へ2回目の SIGTERM を送りうる
7. 実行プロファイルの型違いの値(数値・真偽値)を、設定の書き込みの読み直しが既定値として読む経路が残る
8. 機械の名前と host を同時に変えると、登録の書き込みが2回に分かれる(間で落ちると片方だけになる)

### OI-963 止まる・返らないの小さな穴(まとめ)
- 状態: 推測
- 確認: 5e510493e(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — 特定の操作のときの待ち・表示だけ
- 優先度: 低 — どれも起きる条件が狭い
- 費用: 軽 — 番号ごとに1箇所

出典: 全体コードレビュー(2026-12-25)の3周目(コードを読んで見つけた。デバイスでは再現していない)
1. `api monitor`・`api live serve`・`api run --debug` は fd 0 を子から切り離していない(MCP の `detachRequestStream` と同じ形で、子が制御の行を読みうる)
2. ライブ操作: 止めた配信の残りのデータが届くと、古い絵の印(`h264Stale`)が解ける
3. `Scripts/regress.py` は SIGHUP を受けない(端末を閉じるとモニターの一時停止が残りうる)。`regress_device_restart.py` の待ちとスクリプトの ssh にはキープアライブが無い
4. ディスパッチの開始時に他人の終了スクリプトの代行を待つ間(最長5分)は、中断が効くのが待ちの後になる
5. Android の `AndroidDriver.rawAdb`(adb の操作全般)と `.apks` の導入(bundletool)に時限が無い。adb サーバーが詰まるとシナリオの上限まで返らない(iOS の `SimctlTimeout` に当たるもの)

### OI-964 文言・コメント・並べ方の小さなずれ(まとめ)
- 状態: 推測
- 確認: fdec06c9b(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — 注記・失敗の文・コメントと、狭い条件の待ちだけ
- 優先度: 低 — どれも合否を変える形を見つけていない
- 費用: 軽 — 番号ごとに1箇所(1 はブリッジの入力なので、次に版を上げるときに直す)

出典: 全体コードレビュー(2026-12-25)と文書の直し(コードを読んで見つけた。デバイスでは再現していない)
1. Android の `SnapshotBuilder.priorityTier` は、`clickable` でない slider を操作できる段に入れない(iOS の `BridgeSnapshotThinning.operableTypes` は入れる)。上限で切り詰める画面で差が出うる
2. XCUITest ブリッジのピンチの注記(識別子が見つからず全体をピンチした・座標ピンチが使えず別の経路で送った)を、`BridgeClient.pinch` が捨てている
3. `RunLockHost.flushPendingNotesLocked` は接続と送信の間も `forwardLock` を持つので、`forward` を呼んだ側が待ちうる
4. `stoppedNote` の文は `removeApp` で止めた回も `terminateApp` と言う
5. `idIs`・`valueIs` 系の単一引数にセレクタらしい文字列を渡した断りの文が「text を確かめる」と言う
6. `ScrollStartCover.androidDefaultSwipeStart` の端送り(`.edge`)の始点は画面の中央だが、実際の軌跡は画面の端寄りから始まる
7. `PortHolder.tunnelHasLiveRunner` のコメントの「1台に同居できるトンネルは1本」は、inapp-boost の実機(2本)と合わない
8. 拡張の `applyRunProfileData` はフォームの値が同じなら作り直さないので、アプリの選択肢・デバイスカタログだけの変化が開いたままの画面に出ない
9. `Scripts/preflight.sh` のログインの判定は `/dev/console` だけを見る。画面共有だけでログインした機械を未ログインと読みうる(ディスパッチ側は `launchctl print gui/<uid>` を先に聞く)

### OI-979 iPad で横に余白の残るシートの脇に見えている行を `tap` すると、覆われた中心を押して別の行が選ばれ ✅ になる(CMP・xcuitest)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 要注意 — 「中心が覆われている」の注記は毎回付く
- 優先度: 中 — 誤った緑だが注記あり
- 費用: 重 — 見えている部分へ寄せる判定をフレームワークごとに確かめる

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EY-CMP の半分のシートを開き `#row_main_13`(iPad Pro 13)で 3/3、選ばれるのは `#queue_row_00`。同じ形の SwiftUI は見えている所を押す。Flutter・RN は断る
- 次の一手: SwiftUI で効いている「XCUITest が押せると答えた点へ寄せる」が CMP で働かない理由をコードで追う

### OI-980 MCP の文言の不足: `ft_scroll_to` が対象のはみ出しを言わない・`ft_fold` が「前の ref は使えない」と言うが使える・CMP のシートの行に「シートを閉じる」に覆われていると付く
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・コードを読む
- 運用: 合否に響かない — 文言だけ
- 優先度: 低 — MCP の文言
- 費用: 軽 — 番号ごとに1箇所の見込み

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- ①Duo の E2E-iOS `#txt_echo_single` は上端が 9pt 外なのに「scrolled to」だけ(4/4)。`ft_batch` の `scrollTo` は同じ状態を注記する ②Pixel 9 Pro Fold で開閉の前の ref が正しい要素へ当たり直す(3/3) ③iPad Pro 13 の CMP で正しい行を押せているのに注記が付く(5/5。暗幕は木の後ろにある全面のボタン)
- 次の一手: ①は `clipRecoveryUnresolvedNote` が `ft_scroll_to` の応答へ渡る経路を読む

### 次の一手: デバイスで採る
### OI-907 xcuitest モードの `type(…, replace: true)` が1回 5.2〜5.8 秒かかる(`replace: false` の `type` は約 1.8 秒・実機 iPhone SE3)
- 状態: 再現済み
- 確認: 277728cb7(2026-12-21)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — 結果は正しい・時間だけ
- 優先度: 低 — 時間
- 費用: 軽 — 見込み: replace の消す段の所要の内訳(XCTest の待ち・確かめの読み)を結果 JSON の timeline で採り、Simulator でも同じかを見る

出典: 探索的テスト(2026-12-21・版 277728cb7・`_work/explore-20261221/`)の r2 pios F2
- 観測(実機 iPhone SE3・xcuitest・MCP 8/8・DSL 2/2): 結果 JSON の所要 5476 ms・5800 ms
- 原因の観測: 未観測
- 次の一手(2026-12-23): 遅いのは消去でなく、ブリッジの stale-ref の断りでステップを最初からやり直した分(2/2 で注記 `stale-ref-retried`)。断りの理由を trace に残したので、SE3 で1回回して読む

### OI-628 iOS の inapp-boost で、横向きで全面に出たシート(E2EY-iOS の引き伸ばせるシート)の中の一覧を、探索の払いが1ミリも送れず「見つからない・モーダルを閉じよ」で赤(XCUITest の払いは送れる)
- 状態: 経路確定
- 確認: efe36d5e7(2026-12-08)
- 属性: 要測定・デバイスで採る
- 運用: 回避不可 — 案内どおり `withScrollDown(scrollFrame: "#list_queue")` に包んでも同じく赤(1/1)
- 優先度: 中 — 普通の書き方で誤った赤・従えない対処文(対象はモーダルの中の一覧にある)
- 費用: 重 — 見込み・不確か: SwiftUI の全面のシートの形は直した(56187b308)。残りの2形(E2EY-CMP の折りたたみヘッダ・E2EX-RN の半分のシート)が同じ原因かは未確認

出典: 探索的テスト(2026-12-08・版 efe36d5e7・`_work/explore-20261208/`)の r1 ilocal F5・imax(既知の再発の記録)・r3 ilocal F6
- 観測: ilocal F5(手元 -03・E2EY-iOS の #nav_player(A9)・横向きでシートを出した状態・3/3): `tap("#queue_row_20", scroll: .down)` → `element not found after 3 scroll(s) (nothing moved at all during the search): id=queue_row_20 — a modal view or popup layer at (0,0 874x402) is open and left 1 element group(s) out of the tree (UITransitionView …) [… swipe inside the only scroll area (0,52 874x350): nothing moved]` + `If the target is behind it, close the modal …` と `consider wrapping the step in withScrollDown(scrollFrame: "#list_queue")`。包んだ形(S0035)も `moved 0 of 350`。trace: `[swipe] swipe-up bridge-default main`・`[container-redirect-swipe] swipe-up 437,282>437,140 main`、どの読みも `top=queue_row_00@52`。答え合わせ: 同じ端末・同じ画面で MCP の `ft_scroll_to`(XCUITest の払い)は #list_queue を `moved 354 of 402` で5回送る。同じ run の横向きのホームの一覧は in-app の払いで送れる。imax(r1 既知の再発・-02): 横向き `tap("#queue_row_05", scroll: .down)` が「nothing moved at all」で赤(3/3)・失敗文は対象の居るシート自身を「modal … close the modal」と言う。MCP の `ft_scroll_to "#queue_row_08"` は1回の払いで届く
- 原因の観測: 材料不足 — 事実は trace の `moved 0`・同じ座標系の XCUITest の払いでは動く・横向きのホームの一覧は in-app で動く、の3つ。in-app の払いが #list_queue に効かない理由は分けられていない / 12/15 に再現 3/3(E2EY-iOS・横向き・inapp-boost)— 足した in-app の払いの注記「in-app swipe moved nothing: target …」は、ブリッジが応答に載せているのにホストの notes・trace・失敗文のどこにも出なかった(口がホストへ届いていない)。trace は `bridge-default` 2本と `container-redirect-swipe 437,282>437,140`、`modal-gate scrollables=0,52.3 874x349.7`、`reason=content-unmoving` / 12/15 に in-app の払いの注記を足跡で読んだ(2/2)— 払いは UpdateCoalescingCollectionView (0,125 874x276)・content 874x2300 を実際に動かしている(offset 0>157・157>314・314>456)が、ホストの読みは `top=queue_row_00@52 ids -0 +0` のままで、木の容器は `0,52.3 874x349.7`(枠が違う)。払いが木の #list_queue でなく別の一覧に入っている疑い(推測) / 12/15 に払いの届け先の注記で確定(SwiftUI の形)— in-app の払いは候補のスクロールビューから面積の最小を選んでいて、全面のシートの一覧でなく背面の NavigationStackHostingController の一覧へ入っていた。指の点を hitTest した先の祖先の候補を優先する直し(ブリッジ 359)で、払いはシートの #list_queue(owner=PresentationHostingController)に入り、found・3本で届いた(2/2・反例の入れ子と普通の一覧は縦横とも ✅)。その後の赤は、シートを開いたまま背面の結果欄を読む測定シナリオ側の期待による
- 直し方: 残りの2形の払いの届け先を足跡の注記(target・owner)で読む。失敗文は対象がモーダルの中の一覧に居るときに「モーダルを閉じよ」と言わない
- 追記(2026-12-08・探索 r3 ilocal F6): 別の画面(手元 iPhone 18 Pro(iOS 27.2)-01〜-03・inapp-boost・E2EY-CMP の「折りたたみヘッダとタブ」・3/3): `tap("#nav_tab_header", scroll: .down)` → `rotateTo(.landscape)` → `tap("#tab_likes")` → `tap("#like_30", scroll: .down)` ❌「element not found after 2 scroll(s) (nothing moved at all …) … round 1: not in the tree (moved 0 of 402) …」。ヘッダが広がったままタブが画面の下端 (y 354〜402) に押し出された状態で、失敗時の in-app の木にはスクロールの容器が1つも無い(縦の一覧は画面の外)。XCUITest の木(MCP)は `scrollView scroll (0,0 874x402)` を持ち、`ft_swipe finger: up` で like_26〜 → like_32〜 へ送れた(ただし MCP 側はヘッダが縮んだ状態からの確かめ)。縦向きの同じシナリオは 3/3 緑。in-app の払いをどこへ撃ったかは記録に無い(材料不足)
- 再発(2026-12-09・探索 r3 im4): 縦・RN の形 — E2EX-RN(iOS・-02)のボトムシート(半分開き)で `tap("#row_sheet_17", scroll: .down)` と `exist("#row_sheet_20", scroll: .down)` が「element not found after 3 scroll(s) (nothing moved at all during the search) … swipe inside the only scroll area (0,374 402x500): nothing moved」→「If the target is behind it, close the modal (dismiss the dialog) first」+「expand the sheet first」で赤(2/2・run-20261209-062955-188d04dd の Im49c_XRN)。対象はモーダルの中 = 「閉じよ」は従えない。スイートの 03_ボトムシートは `withScrollDown(scrollFrame: "#list_sheet")` で書いてある。E2EX-Flutter(-01)の同じ手順は ✅ 2/2
- 次の一手(2026-12-11。口は 56187b308 で足した): 当時の道具では採れない — 失敗文・足跡に in-app の払いの届け先(合成したタッチがどのビューに入ったか)が出ない。in-app ブリッジの払いの記録に届け先のビューのクラスと枠を足す(ブリッジの版上げ)
- 再発(2026-12-13・探索 r2 iultra): M1Ultra -02・E2EY-iOS のシートを半分に開いて横へ(1/1・run-20261213-033814-a0610cc8)— `tap("#queue_row_15", scroll: .down)` が「nothing moved at all … a modal view or popup layer at (0,0 874x402) is open … swipe inside the only scroll area (0,52 874x350): nothing moved」+「close the modal」で赤。同じ画面で MCP の `ft_scroll_to "#queue_row_15"` は3回の払いで届く
- 再発(2026-12-14・探索 r2 iultra F1): M1Ultra の iPhone 18 Pro(iOS 27.2)・E2EY-iOS のシートを半分に開いて横へ(3/3)— `tap("#queue_row_14", scroll: .down)` と `withScrollDown(scrollFrame: "#list_queue")` が「nothing moved at all … (moved 0 of 350)」+「close the modal」で赤。同じ状態で MCP の `ft_scroll_to` と xcuitest モードの DSL(1回)は届く
- 次の一手: 残りの形(E2EY-CMP の折りたたみヘッダの横向き・E2EX-RN の半分開きのシート)を、払いの注記(target・owner)を読みながら再現させ、同じ届け先の誤りかを分ける
- 次の一手(2026-12-23): in-app の払いは届け先も余地(621pt)も正しいのに、書いた contentOffset がその場で 0 に戻る。何も動かなかった払いを XCUITest へ回す形で直したので、E2EX-RN の半分のシートは 3/3 緑になった。この項目の E2EY-iOS の横向きのシートでも緑なら消す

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

### OI-955 CMP(iOS・xcuitest モード)の複数行の欄へ、別の欄を挟んで `type(…, replace: false)` で打ち足すと、ほぼ毎回打ち直しになり、数%は打ち直しても崩れて 422 で赤になる
- 状態: 再現済み
- 確認: ec3328e57(2026-12-24)
- 属性: 要測定・デバイスで採る
- 運用: 再実行で吸収 — 数%の赤。打ち足さず全文を打つ(既定の置き換え)形で避けられるかは未確認
- 優先度: 低 — 低率の誤った失敗。誤った緑ではない(読み返しが食い違いを見て赤にする)
- 費用: 重 — 見込み・不確か: 直すとランナーの入力処理と版上げになり、xcuitest モードの回帰が要る

出典: 0.39.0 の回帰(2026-12-24・`E2E-CMP/ios-xcuitest` の `テキスト入力が正しくechoされること.S0060`。85 件中 1 件の赤)と、その反復
- 観測: `type("#field_multiline","L3")` → `type("#field_password","p")` → `type("#field_multiline","x", replace: false)` が「the field does not hold the typed text after retyping (3 character(s) against the expected 3)」。失敗後の木は `LL3`(期待 `L3x`)。緑の回にも注記「retyped the whole text 1 time(s)」が付き、所要は約 1.9 秒 → 約 4.2 秒
- 版の対照(同じシナリオの `--broadcast`・iPhone 18 Pro(iOS 27.3)。打ち直し/失敗/回数): ec3328e57 = 70/3/80(3台)・7318357fa = 10/0/10(M4Max)・0.38.0 = 21/3/24(M1Ultra)・4bb01679f = 9/1/10(M4Max)・その1つ前 = 24/0/24(M1Ultra)。**どの版でも出る** = 版の変更が原因ではない
- 時期の偏り: 仮想デバイスの過去の記録は 2026-11-03〜12-22 で打ち直しが約1割・失敗 0。12-23 以降は約9割。SUT(12-19 のビルド)・Xcode / iOS の版・run.json の effectiveSettings は同じ。単独で回すか全件の中で回すかでも説明できない
- 原因の観測: なし — 何が 12-23 に変わったかは不明。ランナーは焦点を取り戻した後に Cmd+↓ でカーソルを末尾へ送ってから打つ(`moveCursorToEndAfterRefocus`)が、それより後にカーソルが先頭へ戻る競合かは推測
- 次の一手: 1回目の打鍵の直後の値・打ち直しの各段(Cmd+↓・delete・打鍵)の値と時刻をランナーのログに足し、`LL3` になる順序を採る
- 検証の所要(2026-12-24): 版の対照と過去の記録の集計・約 30 分

### OI-981 CMP の引き伸ばせるシートの中の行への `tap(…, scroll: .down)` が、押せていないのに ✅ になる(xcuitest・MCP)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — `scrollTo` と `tap` に分けると通る(2/2)
- 優先度: 高 — 注記も付かない回がある
- 費用: 重 — 整定の判定は全 iOS の操作に効く

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EY-CMP `#queue_row_20`。iPad Pro 13 は 9 回中 7 回空振り、iPhone 18 Pro も 5/5(機種依存ではない)。SwiftUI・Flutter・RN は正常。短い送りで届く行・シートなしの一覧は通る
- 観測: 探索が「止まった」と返した後も行が 1〜2pt 動き続ける(y 853 → 851)。推測: 慣性の遅い尾の間の指を Compose が停止に使い、押下にしない
- 次の一手: 押した瞬間の木の枠を小数のまま採り、尾が残っている回と空振りの回が一致するかを確かめる(ランナーの署名は `Int` に切り捨てるので、0.65 秒に 1pt 未満の動きを「変わっていない」と読む)

### OI-982 iPad の数字の欄がテンキーの吹き出しを出すと、画面の要素が木から全部消えて `type` が赤になり、キーボードは「出ていない」と答える(xcuitest・MCP)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 吹き出しの外側を押すと閉じて木が戻る
- 優先度: 高 — 出ている間は `notExist` が誤った緑になりうる(未確認)
- 費用: 重 — 出る条件が分かっていない

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EX の「入力の種類」`#field_number`。iPad Pro 11 で `type` 失敗 11/11(CMP・SwiftUI・Flutter・RN)、対照の iPhone Air は 4/4 成功。木は `UIKeyboardLayoutStar Preview` の1要素だけ。`ft_hide_keyboard` は 4/4 で「The keyboard was not shown」
- 同じ台・同じ欄で普通のキーボードが出て通った回もある(2回)。切り替わる契機は未観測。inapp-boost は未確認
- 次の一手: inapp-boost と `notExist` を1回ずつ確かめる。普通のキーボードへ戻る条件を探す

### OI-983 幅の広い画面で、CMP のボトムシート・ドロワーの中を `scroll:` で探すと、最初の払いが暗幕に乗って閉じる
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — シートを先に広げる・横向きにする
- 優先度: 中 — 赤が多いが、iPad のドロワーは閉じた後の `notExist` が注記つきの ✅ になる
- 費用: 重 — iOS の既定の払いの始点の決め方に触る

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EX-CMP「ボトムシート」は iPad Pro 13 縦で 0/5・iPhone 18 Pro 1/5 成功、「ドロワー」S0030 は iPad 3機種と Pixel Tablet が全部失敗・電話4機種は成功。iPad ではシートの中のスクロール領域が木に無く、文言が勧める `scrollFrame:` に渡せる相手が無い
- 観測: 開いた直後のシートの上端は y884(画面の高さ 1376)で中央が暗幕の上。横向きは始点が高さの 0.75 で 3/3 通る。始点の座標そのものは測っていない。iOS のダイアログの同型は OI-786・OI-583
- 次の一手: iPad の縦の払いの始点を測り、横向きと同じ座標のドラッグにした場合の電話への影響を全 SUT で比べる

### OI-984 展開した見出しの裏に入った行への `tap(…, scroll: .up)` が、押せていないのに ✅ になる(E2EX-CMP「伸縮するヘッダ」・Pixel 9 Pro Fold・MCP)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・デバイスで採る
- 運用: 要注意 — 「画面が変わらなかった」の注記は付く
- 優先度: 中 — 誤った緑だが注記あり
- 費用: 重 — 見出しの面が木に無い

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- `#row_c_02` 6/6・`#row_c_04` 1/1。対照の Pixel 10 Pro は 0/3。近縁: OI-671(RN の横向き)・OI-558(実機の iPhone)
- 観測: 見出しの面は木に無く文字だけがあり、一覧の枠は見出しの下まで含む。探索は「領域の中」に入った時点で止まる。DSL の run(テキストの可視性検証あり)は未確認
- 次の一手: 電話の探索が止まる位置の木を採って比べる。DSL の run で OCR が止めるかを確かめる

### OI-985 横向きの iPhone Duo のグリッドで `tap(…, scroll: .up)` が、上に行が残っているのに「端に着いた」と赤
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・デバイスで採る
- 運用: 回避可 — 縦向きで回す
- 優先度: 低 — 1つの画面・MCP で観測
- 費用: 重 — 払いが動かない理由から調べる

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EX-iOS「グリッド」`#cell_86` → `#cell_46` で 3/3。縦向きの Duo・横向きの iPhone 18 Pro は通る(各1回)。`ft_swipe` でも2回目の払いが動かない(1回の観測)
- 次の一手: 2回目の払いの始点と、その位置の要素を採る

### OI-986 `ft_batch` の最後の画面が、払いの後のアニメーションの途中を写す(E2EX-Flutter「スワイプで削除」・Pixel 9 Pro Fold)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・デバイスで採る
- 運用: 合否に響かない — DSL の検証は待つ。MCP の読み手は読み直す
- 優先度: 低 — MCP だけ
- 費用: 軽 — 整定の材料が採れれば1箇所の見込み

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- 7/7 で削除前の表示が返り、約 0.4 秒後の絵は削除済み。対照の Pixel 10 Pro は 0/3。「まだ動いている」の注記も無い
- 次の一手: 払いの後の木を 0.1 秒ごとに採り、動かない区間がどれだけ続くかを見る

### 次の一手: 測る口を足す
### OI-965 iOS の `gesture` で、前の指を離してから次の指を置くまでの休み(`startSeconds`)が詰められ、間を空けずに届く
- 状態: 経路確定
- 確認: 92f393436(2026-12-25)
- 属性: 要測定・測る口を足す
- 運用: 要注意 — 指が1本も触れていない時間に意味を持たせる `gesture` を書かない(別のコマンドに分けて `wait` を挟む)。指が重なる形・触れたままの `hold` は影響しない見込み
- 優先度: 中 — 誤った緑になりうるが、時間差で置いて前の指がもう離れている書き方だけ
- 費用: 重 — 送信は XCTest の非公開 API の再生なので、休みを保つ手段があるか(record を分けて送る等)から調べる

出典: `tap` の直後の `doubleTap` が失われる件の測定(2026-12-25・iPhone 18 Pro iOS 27.3・E2E-iOS)
- 観測: アプリ側のタッチの記録で、`gesture` に3本の指を時間差(前の指が離れてから 0.1 秒・0.4 秒)で書いても、次の指は前の指が離れたのと同じ時刻に置かれた(0.1 秒は 6 組・0.4 秒は 6 組とも)
- 同じ送り口を使う `doubleTap` も、`BridgeRouter.doubleTapSecondTouchDelay` = 0.25 秒と書いているのに、2打目は1打目が離れた直後(接触 0.08 秒の後)に届いている。SwiftUI・Flutter はこの形をダブルタップと認める。RN(iOS)でダブルタップが間欠的に外れる件(OI-922)と関わるかは未確認
- 次に採るもの: Runner 側で休みの間に送る点を足す形・record を分ける形で、アプリに届く時刻が保たれるか。Android の `gesture` は絶対時刻まで待って送る作りなので影響しない見込み(未確認)

### OI-678 SwiftUI のメニュー項目・Picker(.menu) を tap した直後の in-app の整定が返った時点の木が 0 要素で、待たない読み(`waitSeconds: 0`)が「cannot decide」で赤
- 状態: 再現済み
- 確認: 4d5d05670(2026-12-09)
- 属性: 要測定・測る口を足す
- 運用: 回避可 — 既定の待ち(`waitSeconds` を付けない)なら読み直して通る(既存の 04_メニュー は緑・既定の `ifCanSelect` も 4/4 緑)。赤は明示の `waitSeconds: 0` の検証だけ
- 優先度: 低 — 回避可(待たない読みだけ)。ただし誤った失敗
- 費用: 重 — 見込み・不確か: なぜ 0 要素か(メニューの窓が key のまま閉じかけている等)を見ていない

出典: 探索的テスト(2026-12-09・版 4d5d05670・`_work/explore-20261209/`)の r1 imax F2
- 観測: M1Max iPhone 18 Pro(iOS 27.2)-01・-02・E2EX-iOS(SwiftUI)のメニュー画面・inapp-boost(M1Max load1 35.5)。Menu 13/13: `launchApp()` → `tap("#nav_menu")` → `tap("#btn_open_menu")` → `tap("#menu_item_share")`(⚠️ activate did not fire -> synthetic touch・366ms)→ `notExist("#menu_item_copy", waitSeconds: 0)` ❌ `cannot decide absence: id=menu_item_copy — the screen tree had 0 elements at every read until the timeout`(読み 47ms)/ `select("#txt_menu_result", waitSeconds: 0)` ❌ 同文(`cannot decide the branch condition`)。失敗時の要素一覧は `screen: 402x874` だけ。スクリーンショットでは画面は描かれていて `menu=share`・「メニューを開く」・`fruit=none` が見え、メニューがフェードアウト中。項目の tap は効いている
- 別の形(6/6): `Picker(.menu)`(`tap("#field_fruit")` → `tap("バナナ")`)の直後の `select("#txt_fruit_result", waitSeconds: 0)` も同文で赤 = SwiftUI のメニュー系(UIContextMenu の窓)が閉じる途中の共通の形
- 対照: シートの選択肢・アラートの OK・アクションシートの項目の直後の待たない読みは 9/9 緑。E2EX-CMP(自前描画)のメニューで同じ 12 本は 12/12 緑 = SwiftUI のメニューだけ。メニューの後の既定の待ちの `notExist("#menu_item_copy")` は 3/3 緑だが所要 1647〜1912ms(空の木の間を待ち続けている)
- 期待: 操作の後の整定が返った時点で、描かれている画面の木が読める(0 要素の木で返らない)
- 原因の観測: 材料不足(症状 = 整定の直後の木が 0 要素・画面は描かれている、までは観測済み)。b1f2e3aad の直しの「木が静まるまで待つ」は自前描画(CMP 等)だけに掛かり、SwiftUI のメニューが閉じる途中は CA の整定だけで返っている、は推測 / 12/15 に再現(E2EX-iOS・inapp-boost・Simulator。`notExist(waitSeconds: 0)` 1/1・select と Picker 3/3)— in-app の `/snapshot` を 30ms ごとに読むと、項目を押した後に0要素が約 1.17 秒続き、その間の `modalScope` は `droppedCount 3`(`_UIMorphAnimationContainerView`・`_UITouchFallbackView`・アプリ本体の `UITransitionView`)。閉じかけのメニューの view が `accessibilityViewIsModal` のまま中身を失い、`InAppSnapshot.swift` の modal の扱いが兄弟のアプリ本体を全部落とす / 12/15 に「旗付きの view 以降に a11y の中身が無ければ兄弟を落とさない」を in-app ブリッジに入れて確かめたが効かず(E2EX-iOS・inapp-boost・Simulator 8/8 赤・文言は直す前と同じ)。閉じかけの view が中身を持ったまま(非表示の子が残る等)の形で、守りの条件が成り立っていないとみられる(未観測)。守りは外した
- 直し方: 原因を測る — 返った直後の木と窓の一覧を取り、0 要素の理由(別の窓が key のまま等)を見る。整定を待つ条件へ足す(空の木を「整定済み」と数えない)
- 関係: b1f2e3aad の同じ型の別の形
- 次の一手: 項目を押した直後の約 1 秒、in-app で旗付きの view の `subviews`・`accessibilityElements`・`isHidden`・`alpha` を採り、閉じかけの view の中身の形を観測してから直す
- 次の一手(2026-12-23): 押した直後の約 1.2 秒間の、旗付きの view の子の `isHidden`・`alpha`・`accessibilityElements` を in-app ブリッジで採る(版上げ)

### OI-905 Android の画面が消灯した後の赤に「The app process is not running — it may have crashed」が付く回がある(プロセスは生きている)
- 状態: 再現済み
- 確認: 277728cb7(2026-12-21)
- 属性: 要測定・測る口を足す
- 運用: 再実行で吸収 — run は凍結としてワーカーを外し、起こし直して再キュー・最終は緑
- 優先度: 低 — 文言(帰属は ⚠️ 行が正しく言う)
- 費用: 軽 — 見込み: 消灯の警告を出す所と失敗文の本文を組む所の順を読む

出典: 探索的テスト(2026-12-21・版 277728cb7・`_work/explore-20261221/`)の r4 amax F1・F2
- 観測(M1Max Emulator -01・E2E-Android・DSL 3/3 + E2E-RN 1/1): `wait(8)` の間に `adb shell input keyevent 26` → `tap("#btn_tap_counter")` ❌「cannot resolve the locator … if it is not on this screen at all, neither waiting nor scrolling helps」+ ⚠️「the screen was off or locked when this scenario failed」。`textIs` は「element not found」。1/2 で「⚠️ The app process is not running — it may have crashed」(2回目の直後の `pidof` は生存・mCurrentFocus=NotificationShade)
- 原因の観測: 未観測
- 直した部分(2026-12-21): 前半(消灯中の失敗文が「この画面に無い」と言う)は直した —— 消灯・ロックを見たときは本文で先に言う(`lockScreenHint`)
- 測定(2026-12-21・コードの読み): 「may have crashed」は失敗の後のプロセスの照会(`pidof`)が空を返したときに出る。2回目の直後の `pidof` は生存 = 照会の瞬間だけ空だったか、照会自体が消灯中に失敗したかを分ける材料が今の記録に無い。照会の終了コードと出力を trace へ残す口を足してから測る(`logcat -b events` の `am_kill` も併せて見る)
- 再発(2026-12-23 の探索・版 3437e6700): 前半の形 1/1(Pixel 4a)。消灯中の `tap` の失敗文の本文が「この画面に無い」のまま。⚠️ の行は消灯を正しく言う
- 次の一手(2026-12-23): 警告は `pidof` が空を返したときだけ出る。「プロセスは生きている」は警告の時点では確かめられていない。その回だけ logcat の events の `am_proc_died` / `am_kill` を記録に添える

### OI-987 テキストの可視性検証で FM の答えが遅いと、画面が動いている途中の絵で赤が確定する
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要測定・測る口を足す
- 運用: 再実行で吸収 — 低率の赤
- 優先度: 中 — 避けられない赤だが低率
- 費用: 軽 — 記録の欄を1つ足す

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EY-RN「反転チャット」S0030 が Duo で 1/4(`exist` に 10.5 秒)。判定に使った絵は送りの途中で、直後の画面では全部見えている。機種依存ではない
- 観測: `GuardDeadlineExtension.decide` の延長は1回目の評価だけに効く。赤の回は `waitMs` が 110 で2周目以降に締め切りを跨いでいる。1周目の答えは記録に無い
- 次の一手: 周ごとの判定の答えと所要を `trace` に残す

### 次の一手: 反例と見分ける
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

## 要判断

(いまは無い)

### OI-989 名指しした `scrollFrame:` の一覧が低すぎると画面全体を払ってシートを閉じ、文言がまた `scrollFrame:` を勧める(Pixel Tablet)
- 状態: 再現済み
- 確認: 60333c90f(2026-12-25)
- 属性: 要判断
- 運用: 回避可 — 先にシートを広げる
- 優先度: 中 — 名指しの外を払う副作用がある
- 費用: 軽 — 断るか、今のまま文言だけ直すか

出典: 機種横断の探索(2026-12-25。4機・iPhone 17e〜18 Pro Max と Air・iPhone Duo・iPad 6機種・Pixel 3 / 8 / 10 Pro / 9 Pro Fold / Tablet の仮想デバイス)
- E2EX-Android「ボトムシート」`#recycler_sheet_rows`(見えている高さ 16px)で 3/3。Pixel 10 Pro では閉じない
- 原因: `StepExecutor+ScrollFrame.swift` は軌跡を作れないと注記だけ足して画面全体の払いへ替える(docs/design/dsl-syntax.md の設計どおり)
- 決めること: 名指しした領域の外は払わずに断るか、設計を保って文言だけ直すか。おすすめは断る(名指しの外を動かすと、シートを閉じる・別の一覧を動かす副作用が出る)
