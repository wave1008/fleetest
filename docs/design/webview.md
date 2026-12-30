# 設計: WebView とブラウザの中身

| 種別 | 範囲 | 読む場面 | 扱わないこと |
|---|---|---|---|
| 正典 | 木の出どころ・ブラウザと自作アプリの WebView を DOM から読むしくみ(DS-19〜21) | WebView / ブラウザの読み取りを変える前 | ブリッジ全般(→ [bridge.md](bridge.md)) |

WebView の中身をどの経路で読むかの設計。

## DS-19 木はどこから来るか(WebView / ブラウザの一覧)

**軸は2つ**(対象 × ブリッジ)。ここが唯一の一覧で、以下の節はその詳細。

| 対象 | ブリッジ | 木の出どころ | 殺しスイッチ |
|---|---|---|---|
| 自作アプリの WebView | Android の a11y ブリッジ | **DOM**(CDP。`webView` ノードがある画面だけ) | `FT_WEBVIEW_DOM=off` |
| 自作アプリの WebView | iOS **in-app** | **DOM**(`InAppWebViewDOM`) | `FT_WEBVIEW_DOM=off` |
| 自作アプリの WebView | iOS **xcuitest**(シナリオの実行・実機) | **a11y** | — |
| 自作アプリの WebView | iOS xcuitest を **MCP** で操作(シミュレータ) | **DOM**(`AppWebViewInspector`。読めなければ a11y のまま申告 = DS-19.1) | `FT_WEBVIEW_DOM=off` |
| **ブラウザ**(Safari / Chrome) | ホスト側 | **a11y。足りないときだけ DOM** | `FT_BROWSER_DOM=off` |

**スイッチは2つで意味が割れている**: `FT_WEBVIEW_DOM` = 自作アプリの WebView(OS 共通)/
`FT_BROWSER_DOM` = ブラウザ本体(OS 共通)。**1つに束ねない** —— 束ねると
「ブラウザだけ止めて A/B」が取れない。

**iOS in-app が DOM なのは別の事情**: あちらは in-app ブリッジから WKWebView の a11y ツリーが
そもそも見えない(別プロセス提供)。

**Android の自作アプリが DOM なのは版差**(詳細は DS-21「Android の自作アプリの
WebView も DOM から読む」)。「a11y で読めるなら +147ms を払う理由が無い」とはしない ——
**読めることと、どの端末でも同じ属性で読めることは別**。

**どちらの木を見ているかの判別**: 要素の `web: true` が DOM 由来の印。ブラウザなのに
DOM 由来が1件も無ければ `browserA11yFallbackNote` が「a11y から来ている」と言う
(**粒度と命名を揃えてあるので中身では見分けられない**)。

**Android の自作アプリで DOM が読めなかったときは黙らない**: `route` が `.appWebView`
なのに `AndroidWebViewDOM.read` が nil のとき、`WebViewDOMFallback` が stderr へ理由を言う
(`warnBlankCaptureOnce` と同じく判定・文言は純粋関数、メモは static)。
**stderr の警告は 1 回でも、木には毎回申告する**: 結論の理由を (serial, package) ごとに控え、
以後の snapshot に iOS in-app と同じ `webViewPath = dom-unread` + `note`(短い理由)を載せる。DSL は注記
`webview-unread` と失敗文言(申告の note を引く)、MCP は目録の `webViewUnreadNote` で引用する —— stderr だけだと
MCP の応答にも結果 JSON にも残らない。
実測の起点: E2E-RN の `placeholder=` 検査が **local(`android-35/google_apis` = userdebug・
`ro.debuggable=1`)では緑・ランナー(`google_apis_playstore` = user・`ro.debuggable=0`)では決定的に
赤**で、APK も WebView 版も同一だった。SUT は release ビルド(非 debuggable)なので Chromium は
`webview_devtools_remote_<pid>` を開かず、DOM 読みが黙って a11y へ落ちていた。
**言うのは端末の事実で決まる2つだけ**: ①ソケットが無く、かつシステムもアプリも非 debuggable と
確認できた(構造的に開かない)/ ②同名プロセスが複数でソケットを1つに選べない。
**nil の大半は正常な過渡**(WebView 未生成・タブ未選択・遷移直後)なので、ソケットがある回・
debuggable なのにソケットがまだ無い回・事実が読めなかった回は**黙る**(鳴らすと健全な構成でも
毎回鳴る)。**回数は (serial, package) ごとに診断1回**: ソケット解決が結論(有り / 無し / 曖昧)を
返した時点でメモし、以後は問い合わせも警告もしない。未起動・adb 不能は結論ではないので次の
miss で引き直す。追加コストは miss 経路の adb 1往復(構造的の回だけ debuggable の問い合わせが
もう1往復)で、結論後は 0。文言では**アプリ自身の `setWebContentsDebuggingEnabled(true)` という
3つ目の口**に必ず触れる —— 「2つのフラグだけで決まる」と断定すると、その呼び出しを持つ受け手に
誤った直し方を指す(`WebViewDOMFallbackTests` が断定文言を否定で固定)。**挙動は変えない**
(警告だけ)。子の stderr を中継する `ScenarioHost` は、ドライバが自分で `⚠️` を付けた行に
重ねない(重ねると `⚠️ ⚠️` になる)。受け手向けの説明は
docs/user-docs/reference/selector/webview(.md/_ja.md)。

### DS-19.1 MCP の iOS は、読み取りだけをページに聞く(DR-395)

操作は XCUITest のまま、木の WebView の中だけを `webinspectord` 越しに同じ JS で読む(`BridgeClient.readAppWebViewsFromPage()` を立てるのは MCP だけ)。
申告は `dom-interop`(DOM で読み、実タッチで操作)。読めない回は a11y のまま `accessibility` と理由を申告する。

- **接続は張ったまま**(`WebInspectorSession`)。`webinspectord` は最後の接続が切れると終了し、繋ぎ直した接続は約10秒答えない(実測 2026-12-28)。
  張ったままなら1回の評価は 1〜3ms。読むたびに繋ぐ `SafariWebInspector.read` の形を真似ない
- **アプリは PID で照合する**。申告の bundle ID は `process-Runner` のように崩れる。PID から実行ファイルの場所 → Info.plist
- **ページは見えているものが1つのときだけ**使う。裏のページは `visibilityState` が hidden か大きさ 0(Compose の殻が残す `about:blank`)
- **位置は枠の左上**。ページの大きさが枠と違うとき(キーボード・バーの下まで広がる WebView)は、a11y とページの両方に1つずつある文字の差で決める
  (`WebViewDOM.pageOrigin`)。決められなければ使わない
- **入力**は、置き換えた a11y の欄があればその ref(`WebViewDOM.bridgeRefMap`。Android と共通)、無い欄(空の日付欄等)は座標で押し、
  焦点が移ったことをページに聞いてから打つ
- **分かっている穴(未観測)**: 許可していない WebView が手前・許可した同じ大きさの WebView が裏で見えている扱いのままだと、裏のページを載せる。
  手前のページが 1.5 秒を超えて答えないとき(JS が止まっている 等)も同じ。
  大きさが同じときに a11y の文字と突き合わせないのは、遷移の直後は a11y の方が古いから。差し込んだ要素の ref は最大なので、
  WebView の上に浮いたネイティブの部品の「覆っている」注記は出ない(Safari の経路と同じ。撃つ先は変わらない)
- シナリオの xcuitest モードに広げていない理由: 子のサンドボックスが unix ソケットを閉じている・シナリオごとに接続が切れて次の約10秒読めない・実機に口が無い

## DS-20 ブラウザの中身は DOM から読む

殺しスイッチは `FT_BROWSER_DOM=off`(自作アプリ側の `FT_WEBVIEW_DOM=off` とは別の口)。
**自作アプリの WebView は別の理由で別の門**(次節)。

### なぜ

「`android.webkit.WebView` は `<table>` のセルを a11y へ1つも公開しない」は根拠にならない
(セルは a11y に在る。取りこぼしは `SnapshotBuilder.mappedType` の葉テキスト救済の側にあった。
4 SUT で揃って再現したのは WebView の性質ではなく共通のフィルタ。教訓は docs/verification/)。

本物の根拠は**ブラウザ本体**。あちらは実際にページを部分的にしか a11y へ出さない
(監査22/23/25 の実 web ページ。Android Chrome が本文を1要素も公開しない形が2サイトで再現)。
a11y からは埋めようがないので DOM を直接読む。

### 既定は a11y。足りないときだけ DOM

**「ブラウザでは常に DOM」にはしない。** 「ページごとに a11y の充実度が変わるので条件で切り替えると
**このページでは通るが別のページでは落ちる**」という前提が実測で崩れたため:

- 充実度が変わって見えた正体は **a11y サービス接続から木が出来るまでの数秒の窓**で、
  ページの性質ではなかった(§実機だけの罠 の ⑵ と同じ現象)
- 窓を過ぎた実ページでは **a11y と DOM のラベル集合が完全に一致**した
  (Wikipedia 34 / 気象庁 61 / tenki.jp 75、いずれも差 0)
- **a11y は 6〜20 倍速い**(126ms 対 1430ms)

判定は `WebViewDOM.browserA11yLooksSufficient` の1箇所。足りないと見なすのは
**`webView` ノードが無い / その内側にラベルが1つも無い**の2つだけ。
DOM を入れるときは `webView` ノードの内側の a11y 要素を落としてから足す
(素朴に append すると本文が二重に並ぶ)。ブラウザ chrome は a11y のまま残す。

判定は `FTCore.WebViewDOM` の1箇所(`WebViewDOMTree.swift`)。**`WebViewDOMSnapshot.swift` へ
置かない** —— あちらは `BridgeSourceSet` の inApp ブリッジ入力なので、ホスト専用の関数を足すと
dylib に無駄なコードが入り `BridgeContractTests` の指紋が鳴る。

生死の事前確認の式は**文字列を返す**(`livenessJavaScript`。`evaluate` は文字列の値しか返さず、数値の式は生きていても nil になる)。
スクリーンショットの WebView 層の補完(`WebViewShotComposite`)はブラウザには掛けない(補う口がアプリの WebView のソケットだけ)。

### Android のブラウザで DOM から足すもの

- **ページの要素**: `webView` 型を1つ置き(a11y にノードがあれば置き換え、無ければ作る)、まだ送れる向きは DOM の答えを載せる
  (Chrome の a11y の申告は送った後も古いまま)
- **内側の送れる枠**: 型 `other`(`id` があれば identifier)で載せて送れる向きを申告し、中の要素は1段深くして枠で切る
- **本文の上端**: Chrome はツールバーを隠しても進捗バーの入れ物を木に残すので、ページの見えている高さと突き合わせて選ぶ
  (`WebViewDOM.alignedContentFrame`)

### Android のブラウザの欄への入力(`AndroidPageInput`)

a11y の欄へ写せない DOM の欄(ref 付き)と、木に `webView` ノードが無いページの ref なしの入力・消去は、ブリッジでなく CDP で送る
(ブリッジは相手の欄を見つけられない)。**値は代入しない** —— 欄を実際に押して焦点が移ったのを確かめ、`Input.insertText` で打つ
(ページの input イベントと入力の検査が人の入力と同じに走る)。欄が焦点を取らなければ何も送らず 409、送った後にブラウザが
答えなければ「届いたか分からない」の失敗にする。
email / number の欄はページの側からカーソルを置けない(`setSelectionRange` が例外)ので、継ぎ足しの前に End キーを送る(送らないと、
押した位置 = 値の途中へ入る)。打った後に欄の値を読み、打った文字列(継ぎ足しなら前の値の続き)が無ければ注記を出す(赤にはしない)。

**数値の欄(`<input type="number">`)は a11y が足りているブラウザでも CDP で打つ**(`AndroidWebNumberField`)。Chrome の要素一覧は値があるとき空・
空のとき欄の名前を出すので、ブリッジの「読んで継ぎ足す・読み返す」が成り立たない。目印はブリッジの `ElementInfo.webNumber`。ページに耳を置いてから
押し、**届いたタッチの相手が数値の欄で、焦点もそこにあると確かめた回だけ**打つ(確かめられなければ何も打たずにブリッジへ渡す)。
ブラウザの木では、数値になりえない文字と、ページが空と答えた欄の文字を `value` から外して名前へ移す。CDP が使えない回は、ブリッジの
`[web-number-unread]`(受理されたが読めない)を注記つきの成功に読み替える。アプリの WebView は値が読めるので、どれも当てない。

### 端送りと先頭のページの払い

- **端送り**は、枠の名指しが無ければ a11y が足りていても CDP でページを飛ばす(`edgeJumpRoute`)。申告が古いまま残るので、
  先頭に着いた後の確かめの払いがページを再読み込みする
- **アプリ内 WebView で枠の名指しがある端送り**は、その枠が WebView そのもののときだけ CDP を使う(ページの式はホストの軌跡を
  受け取らないので、WebView の外の一覧やページの中の枠を指す回は指で払う = `pathTargetsWholeWebView`)
- **先頭に居るページの上へ向かう枠なしの探索**は、ページの内側に送れる枠がただ1つあれば枠の中を払う(既定の始点はページに落ち、
  引っ張って更新になる)。下向きの探索の逆走査も同じ枠へ替える(`FTCore.WebPageTopSwipe`)

### 口は3つ、その上の層は1つ

プロトコル層(JS・座標写し・差し込み)は共通で、**開け方だけが違う**。

**可視ビューポートの原点は `pageLeft/Top − scrollX/Y` から導き、`visualViewport.offsetLeft/Top` を読まない**。iOS の WebKit は
キーボード表示中とピンチ中に、`getBoundingClientRect` の原点(`scrollX/Y`)と食い違う offset を返す(実測 iOS 27.2: キーボード表示中に
scrollY=11・pageTop=10.66・offsetTop=10.66 で枠が 11pt 上へずれた。ピンチ中は scrollY=pageTop=199・offsetTop=188.3)。Chrome は仕様どおりで同値。

| 相手 | 口 | 備考 |
|---|---|---|
| iOS 自作アプリの WKWebView | in-app ブリッジから直に JS | `InAppWebViewDOM` |
| Android Chrome | CDP。`adb forward localabstract:chrome_devtools_remote` | **pid が付かない**ので WebView の pid 一致規則とは別規則 |
| iOS Safari(シミュレータ) | `webinspectord_sim` の unix ソケット | 根が `/private/var/tmp` と `/private/tmp` の**2つ**ある |

**Chrome は debuggable でなくても `@chrome_devtools_remote` を公開する**(`chrome://inspect` が
成り立つ理由)。a11y が6要素しか返さなかった Wikipedia のページから、同じ JS で 64 ノードを
9ms で取得できた。

### 能動タブの選択は「順序」では決まらない

**`/json` は MRU 順ではない**(7タブの Chrome で先頭は前面ではない別サイトだった)。しかも
同じページを2タブ開くと**題名が一致する**。順序や題名で1つに決めると背面タブを掴み、
**Chrome は背面タブの JS を止めるので評価が返らない**(実測 183 秒待っても返らなかった)。

確からしい順に並べ(`rankedTabs`)、**上から試して応答したものを能動タブとみなす**。
根拠は強い順に ①アドレス欄と URL が一致 → ②フラグメントを落とせば一致 → ③部分一致 →
④題名一致 → ⑤残り。**フラグメントを最初から落とさない** —— 同じページの2タブを分ける
唯一の材料がそれのことがある。

**`URLSessionWebSocketTask.receive()` には締切が無い**ので必ず番犬を付ける。snapshot は
最頻の操作で、ここが無期限だと run ごと固まる。

### DOM は a11y の粒度・命名へ揃える

同じ画面を a11y と DOM で読んで**セレクタの書き方が変わらない**ようにする。

- **1つに読める文字は1ノードにする**(DR-390)。Chromium の accname は
  `<td><span>19</span> / <span>24</span></td>` を「19 / 24」1件で出すが、素の DOM 走査は
  葉ごとに3件出す。直に書いた文字のある塊は**文**として全体を1件にし、中の部品(リンク・`#id`・押せる印)も
  その子として載せる(`addSentences`)。文の端に置いた囲みのある箱(札・ボタン。`inline-block`)は文と分ける(`sentenceOf`。前後を同じ行の文字に挟まれた箱・
  行内に流れる背景・欄の名前は分けない)。文の途中の書式の違う部分と `<br>` で分けた行は、全体を残したまま子としても載せる(`visitParts` の `styled`・`linesOf`。大きさの違う要素があれば、直に書いた側も載せる = `visitPieces`。印 `sentencePart` を付け、選ぶ・数える・`[n]` では、ほかに一致があれば外す = `LocatorResolver.droppingSentenceParts`。在る・無いの判定は部分も見る。相対セレクタは、その方向に本物が無いときだけ、文字で指した部分を採る(基準の文の中の部分は除く。基準が部分なら、包む文やカードは除き、同じ文のほかの部分を隣として見る。`resolveRelative`)。要素の上限(120)で間引くときは、部分を本物の文字より先に捨てる(`BridgeSnapshotThinning.tier`)。押せる物そのもの・欄の名前の行と、全体が同じ書式の文は足さない。押せるカードの中がカードと同じ1つの文だけなら、文は外して部分をカードの子にする)。包まれた文字だけの塊は、書式・囲み・改行・0.25em 以上の余白で
  分かれて見えれば部品ごと、そうでなければ1件(`addWriting`・`looksApart`)
- **親子は `Node.host` で運ぶ**(DOM の親子ではなく「どの載せた要素の中か」)。ホスト側が木の深さにし、
  数える・押す側(DR-389)が使う。送れる枠を跨ぐ親子は作らない
- **押せて囲みのある物は `button`** として出す(`div` に onClick を付けただけのボタンやカードも `.button` で指せる)。文字が無くアイコンだけの
  押せる物は、名前の無い `button`(`addPressable`)。押せるカードの上に置いたアイコンは指の形をカードから受け継ぐので、`position: absolute` と大きさで見分ける(`isFloatingIcon`)
- **見えている物だけを載せる**: 窓と祖先の枠で切った残り(`placed`)・透明(`isFaded`。透明な枠の中は、触れる欄だけ残す = `isInFaded`)・大きさ 0 の文字・閉じた `details` を外す。逆に、透明な面の下や
  `pointer-events: none` の文字は見えているので載せる(`showsThrough`)。中心だけを覆われた部品は、見えている側を枠にする(`uncovered`)
- **CSS が足した文字と大文字化は、見えているとおりに読む**(`addedText`)。記号だけの飾りとふりがなは含めない。地の文字と見た目が違う物(「必須」の札)は、
  続きの文にせず別の `staticText` にする(`addBadges`)
- **役割だけを付けた枠は入れ物として読む**: `role=progressbar` / `img` の中に書いた文字は子の `staticText`、本物の欄を包む `role=searchbox` / `textbox` は載せず中の欄を載せる(`roleOf`)
- **1つの部品が読めなくても、残りは読む**(`visit`)。読めなかった数は申告に載せる(`unread`)。`id` は属性で読む(`<form>` の `el.id` は、`name="id"` の欄を中に持つと欄を返す)
- **部品の名前**(`labelOf`): `aria-labelledby` → `aria-label` → ボタンの `value` → `<label>` → 見えている文字 → 読み上げ専用の文字 → 中の絵の名前 → `title`。
  欄の名前は隣の文字と同じになるので、数えるとき・相対セレクタの基準は文字のほう、押す・打つ・値を見るときは欄のほうを選ぶ
  (`LocatorResolver.droppingUnwrittenNames`・`controlNamed`)。**名前の文字が送られた・貼り付く帯に隠れたせいで見えない間は、欄に名前を付けない**(`isPutAway`。付けると
  `名前:belowInput` の基準が欄になり、次の欄へ打つ)。見るのは文字の枠だけ: `<label>` が欄を包む作りでは、label 全体の枠に欄の枠も入る
- **隠した `input` の代わりに `<label>` を描いたチェック**は、`<label>` の枠で `checkBox` / `switch` として出す(`hiddenControl`。読み上げ専用に縮めた input は iOS で 2×2px になるので、6px 未満を隠した物とみなす)
- **同じ生成元の iframe・開いた shadow DOM は中まで読む**(`addFrame`・`nodesOf`)。iframe は見えている範囲だけを読み、縮めて描いた物は描かれた大きさで出す。別の生成元の iframe と閉じた shadow DOM は読めず、数だけを申告に載せる
- **ページの内側の送れる枠は、id を持つ `other` として載せる**(中身はその子。`scrollFrame:` で指せる)。名指した枠が「その向きへはもう送れない」と答えたら、探索は払わずに引き返す(`DeclaredScrollEdge.namedWebAreaAtEnd`。払うと送りが外側へ伝わり、枠のほうが画面の外へ出る)。アプリの WebView・Chrome・Safari で同じ。
  Android では、ページ自身の「まだ送れる向き」も `webView` の申告に写す(a11y の申告は送った後に古くなる)
- **枠の中に書かれた `position: fixed` の物は、枠の中身の直後に並べる**(先に書いた固定のバーは中身より手前)。ただし中身の下に描かれている物(固定の背景の絵)は枠の前へ並べる
  (`Node.under`。どちらかは要素の重なる点の当たりの順で決め、中身の1つでも下に回っていれば手前のまま)。並べるのは iOS の in-app(`nesting`)とホスト(`elements`)の両方で、規則は同じ。塗り順の無い木は並びの後ろを手前と読むので、並びを誤ると絵が中身の「覆い」になる
- **Chrome のページは、先頭で上へ払うと引っ張って再読み込みになる**。枠を指定しない上向きの探索は払うたびに、`scrollToTop` は申告が端と言う回に、位置を変えずにページへ聞く
  (`AppDriver.webPageEdge` → `edgeJavaScript(asksOnly:)`。動かす相手の選び方は端送りと同じ式)。答えは「中央を払えば動く」「動くのは中央の外の枠だけ」「何も動かない」「言えない」で、
  言えない回は従来の動作のまま。スクリプトが指で動かしうる作り(`touch-action`・隠れてはみ出す箱・上へ出た中身)では「何も動かない」と言わない = 言うと、払えば届いた物を探さずに終える
  - **まだ動くと答えた回は、位置が2回続けて同じになるまで聞き直す**(`settledPageReply`)。惰性で動いている間の答えで払うと、指が着く頃には先頭に居てページを引っ張る。
    待つのは1ステップの合計で `motionLimitSeconds` まで
  - **`scrollFrame:` でページの中の一覧を指した端送りは、上へ送る回は申告に依らず毎回、下へ送る回は申告が端か不変の回だけ聞く**(`webPageEdgeBeforeClaim`)。逆向きに積む一覧は、先頭に着いても申告が端にならない。
    「その一覧はもう動かず、動くのは外側のページだけ」は、ページの言う枠が指した一覧と合うときだけ、その一覧の端と扱う(`isSameArea`)
  - **`scrollFrame:` で一覧を指した探索も同じ口で聞く**(`searchPageCheck`)。上へ探す回は毎回、下へ探す回は申告が端の回だけ。「その一覧が動く」と答えたら、端の申告で断らずに払う
  - **「動くのは中央の外の枠だけ」と答えた回の枠なしの上向きの探索は、その枠の中を払う**(`areaAside`)。ページは動く枠を全部、位置つきで答える。木の枠と合った物のうち、既定の始点が乗る枠 → ただ1つの枠 → 「まだ送れる」と申告するただ1つの枠の順に採る。
    決まらない回・枠が小さすぎて払えない回は払わない(中央を払うとページを引っ張る)。**先頭とは扱わない**(`heldByAreas`): 上に何があるかは分からないままなので、notExist・select も失敗にし、候補を `scrollFrame:` で案内する
  - **逆走査の指を下へ送るドラッグの前にも聞く**(`reverseDragPullsPage`)。一覧の先頭に着いた後の1本がページを引っ張る
  - **枠なしの探索が本数を使い切った・動かなくなった失敗でも1回聞く**(`innerAreasOfEndedPage`)。ページが端なら「まだ動いている」と言わず、ページの中のまだ送れる一覧を `scrollFrame:` で案内する。合否は変えない
- **枠なしの下向きの探索で、直前の1本が対象ごと一覧だけを送ったら、続きの長いドラッグも一覧の中から始める**(`innerAreaCarryingTarget`)。ページの下端から始めると一覧の外に落ち、
  在る行が「端に着いた」になる。対象が一覧と一緒に動いていなければ一覧の外に居るので、従来どおりページを送る
- **真ん中からの払いを部品に取られたら、ページの縁から払い直す**(`WebPageLane`)。指で運ぶ札・手書きの欄・地図は払いを自分で受け取り、
  ページが動かないのを端と読んでいた。払い直すのは、ページが「まだ送れる」と答えているときだけ。**ページの内側の一覧に取られ続けて本数を使い切ったとき**も、縁から払い直す
  (`tookByInnerArea`。答えの無い iOS でも下へ探す回は払う)。見切れた部品を寄せる短いドラッグも、ページの余白から引く(`margin`)
- **動いている途中の部品を読まない**(`moving`・`rereadDelay`)。文字を持つ部品に終わりのある動き(開く小窓・滑る札)が残っていて、500ms 以内に終わるなら、
  終わってから1回だけ読み直す。途中の枠を押すと外れる。終わらない動き(読み込み中の印)と長い動きは待たない
- **iOS では、ページがスクロールに追いついてから読む**(`isBehindScroll`)。送った直後の JavaScript は1つ前の位置で答えることがあり、
  貼り付く帯の下に入ったボタンを「見えている」と読んでいた。ネイティブの位置と合うまで 1/60 秒おきに最大 12 回読み直す
- **名前と違う文字が見えていれば、その文字も子の `staticText` で載せる**。`aria-label` が「貸切風呂プランを削除」のボタンを、見えている「削除」でも押せる
- **Web の相対セレクタは、基準を囲むカードを最後に回す**(`directionalCandidates`)。押せるカードの中の名前から `:aboveButton` を引くと、カード自身でなく中のハートに当たる
- **Web の中かは `WebContent.contains` で決める**(`web` の印か、`webView` の子孫)。XCUITest の木の部品には印が付かず、印だけを見ると xcuitest モードで
  アプリの規則が当たる(`招待コード:belowInput` が真下の広い欄を飛ばして下の1文字の欄へ打つ・`要望:belowInput` が複数行の欄を飛ばす・探した後の横の空打ちがリンクの click になる = E2EZ の 07・08)
- **窓の外の塊は中を調べずに飛ばす**(`isOutside`)。in-app の評価には 1500ms の期限があり、長い記事で効く(3000 段落で 98ms → 8ms。2026-12-27)
- **折り返したリンクの枠**は、囲む矩形の中心が自分の文字に当たらないときだけ、一番大きい行の枠にする(`frameOf`)
- **`alt` の無い画像は `src` のファイル名を名前にする**(`logo_small.svg` → `logo_small`)。
  Chromium がそうしており、揃えないと置き換えた瞬間に名前が消える

**揃えた副作用**: ラベルだけでは a11y と DOM を見分けられない。**検証は木の構造で行う**
(ブラウザ chrome の後に id 無しノードが続くか。ラベルで見ると a11y の木を「DOM が効いている」と誤読する)。

### 部品ごとの操作の経路

- **枠の縁で中心の隠れた部品は、枠を見えている部分へ詰める**(操作する点が枠の中心なので要る)。詰める前の枠は `ElementInfo.untrimmedFrame` に
  載せ、探索の見切れの判定だけが読む(`TrimmedWebTarget`。包む枠がその向きへまだ送れると申告しているときに限り、距離どおりのドラッグ2本まで。
  寄せられなければ見つかったまま)。Android は組み立て(`WebViewDOM.elements`)でも枠で切るが、中心の見えている物を切っただけの回には載せない
- **Compose・Flutter・RNCWebView に載った WebView の欄は、XCUITest が座標で押す**。押す前後に in-app ブリッジの `POST /pagefocus` でページの焦点を聞き、
  移ってから打つ・消す(`WebViewDelegatingDriver.tapField`。上限 `FocusWait.waitSeconds`。移っていれば待たない)。移らなければ打たずに 409。
  セレクタなしの `type` は押す相手が無いので確かめない
- **空の contenteditable は、XCUITest の値が改行1つになる**(詰め物の `<br>`。削除で消えない)。欄の右端を押してから消しても減らなければ空とみなす(`BlindDeletePolicy.isWebFillerBreak`。Flutter の iOS で実測)
- **書式の付く欄(contenteditable)**: Android のアプリ内 WebView は、ここだけ CDP の `Input.insertText` で打つ(`AndroidPageInput`)。`SET_TEXT` は
  画面の文字を変えるがページに input イベントが届かない。`role="textbox"` だけの欄も `textView` として出すのは、この経路を選ぶため
- **二度押し(iOS)**: XCUITest の合成は1本目と2本目の間が 2ms しか無く、WebKit が click 1回にする。ネイティブの WebView の上では in-app の合成を使い、
  ランナーが押すとき(Compose・Flutter・React Native の WebView と xcuitest モード)は、間の休みを保って2本を送る(`synthesizeKeepingIdleGaps`)
- **続けて別の場所を押す(iOS の in-app)**: 直前のタップから 0.4 秒以内・60pt 以内だと、WebKit が二度押しの2本目と見なして click を出さない。間を空けてから押す(`synthTap`)
- **払いの慣性を止める空のドラッグは、Web の部品には撃たない**(`hostsOwnTouches`・印の無い XCUITest の木は `shouldEmptyDrag` の `WebContent.contains`)。WebKit が click にするので、直後のタップと合わせて2回押すことになる
- **スクロール(Compose・Flutter・React Native の WebView)**: in-app が WebView の中の UIScrollView を直接送る。指の下に内側の送れる枠があり、その向きに余地があればそちらを選ぶ(`webContentScrollView`)
- **置き換えの入力(iOS)**: 消去の間にページが自分で送られて欄が画面の外へ出たら、送られた向きを両方の木から読み、戻してから打つ(`ClearedFieldRelocation.fingerBack`)
- **つまみ(iOS の `input type=range`)**: XCUITest の `adjust` は帯の左端から引き、つまみを掴まない(WebKit は位置の割合を常に 0 と答える)。ランナーがつまみを引く。
  つまみの枠は DOM と XCUITest で 1〜2pt ずれるので、帯の中に中心がある物を探し、帯の半分より狭ければ「つまみだけの枠」とみなす。
  居場所は、値から見当を付けた所 → 帯を 40pt ごとに刻んだ所の順に、引いて値が変わるかで探す(`dragWebSlider`)。同じ枠のつまみが2つ重なる物は 422 で断る

### 実機(iOS)は口が違う

シミュレータの unix ソケットは実機に無い。実機は **usbmuxd → lockdownd → TLS → webinspectord**:

    /var/run/usbmuxd に ReadPairRecord / ListDevices / Connect(62078)
      → lockdown: QueryType → StartSession(EnableSessionSSL)→ **クライアント証明書付き TLS**
      → StartService "com.apple.webinspector" → Port と EnableServiceSSL
      → その Port へもう1本 Connect し、**同じ証明書で TLS**
      → 以後はシミュレータと同じ WIR プロトコル

**root は要らない**(ペアリング記録は `/var/db/lockdown/` を読めなくても usbmuxd が渡す)。
**外部ツールも要らない**(`ios-webkit-debug-proxy` は不要)。
iOS 17 以降 RemoteXPC/RSD へ移ったサービスもあるが、`com.apple.webinspector` は
**iOS 26.6 でも従来の lockdown から起こせた**(実測)。移された合図は `InvalidService` で、
そのときだけ stderr に出す。

`SecIdentity` は PKCS#12 を `kSecImportToMemoryOnly` で読む(**キーチェーンに触れない**)。

**Android の実機は特別扱い不要**(Pixel 4a で確認。Chrome は同じく `@chrome_devtools_remote`)。

### 実機だけの罠(3つとも実測で踏んだ)

**⑴ 1通が大きいと黙って捨てられる。** エラーも応答も返らず、60 秒待っても来ない。
しかも**上限は固定ではない** —— 同じ端末・同じページで2回測って境界がフレーム
7917/7981 と 8493/8557 に割れた(約 600 バイトの揺れ)。`Runtime.compileScript` でも同じで、
**コマンドの種類ではなく1通の大きさ**が効く。共有 JS(約 9.7KB)は1通で送れない。

対処は**分割して積む**(`assemblyExpressions`)。`globalThis.__ftSrc` へ `=`/`+=` で積み、
最後に eval して削除する。**共有 JS は1文字も変えない**(変えると他の3経路と別物になる)。
予算は **7000 → 駄目なら 4000**(境界のギリギリは狙わない。壊れ方が沈黙なので気付けない)。
**退避は繋ぎ直す**(同じ接続で RPC をやり直すと2周目のアプリ一覧が返らない)。
**閉じた直後の再接続も失敗する**ので 1.5 秒置く —— どちらも実機で陽性対照を通して確かめた
(予算を 200 に落として退避を強制的に走らせる)。**全体の締切は 30 秒**で、退避も内側。
**切るのはソース長ではなくフレーム長** —— JSON のリテラル化で 1.2 倍に膨らみ、
膨張率は場所によって違う(ソース 3000 → フレーム 5546 / 4000 → 8630)。
**文字単位で切る**(JS に日本語コメントがあり、バイトで切ると UTF-8 が割れる)。

**⑵ Web インスペクタが無効だと、TLS までは通って直後に切られる。**
`_rpc_reportIdentifier:` すら送れない。設定 → Safari → 詳細 → Web インスペクタ。

**⑶ 有効にする前から動いていた Safari は webinspectord に登録されない。**
アプリ一覧にデーモンだけが並び Safari が居ない。起動し直せば載る。

⑵⑶ は**人の操作でしか直せない**ので、黙って a11y へ落ちるだけにせず
**stderr で原因を名指しする**(`inspectorHint`)。**一覧が空のときは何も言わない** ——
単に Safari 未起動の可能性があり、そこで「起動し直せ」は的外れ(誤った助言は無いより悪い)。

## DS-21 Android の自作アプリの WebView も DOM から読む

**ブラウザとは理由も門も違う。** ブラウザは「a11y に本文が出ない」だが、こちらは
**同じ HTML・同じアプリでも WebView の版で属性が入れ替わる**(実測。記録は
`Sources/FTAndroid/AndroidWebViewVersions.swift` 冒頭):

    WebView 124 : textField ph="WebView 入力"   (placeholder あり / id なし)
    WebView 150 : textField id=wv_input          (id あり / placeholder なし)

トレードではなく**入れ替え**なので、`#id` も `placeholder=` も混在フリートでは移植できない。
**DOM から読めば木が両方を持つ**ので、版差が供給源で消える。

**だから門も違う**: ブラウザは a11y が足りていれば読まないが、**自作アプリは足りて見えても読む**
(問うているのは「読めているか」ではなく「**どの端末でも同じ属性が出るか**」)。
自作アプリ側の門は **`webView` ノードの有無だけ** —— 無い画面で pid 引きと forward を払わない。
判定は `AndroidWebViewDOM.route`(純粋)の1箇所。

**ソケット規則が2つある**:

| 相手 | ソケット | 解決 |
|---|---|---|
| Chrome | `@chrome_devtools_remote`(**pid なし**) | パッケージ名 → 固定名 |
| 自作アプリの WebView | `@webview_devtools_remote_<pid>` | `pidof <package>` の**アプリ自身の pid** |

**成立条件は debuggable だけ**(emulator-5554 / `com.ftester.e2e` で実測)。
**アプリが `setWebContentsDebuggingEnabled(true)` を呼ぶ必要は無い** —— debuggable なら
WebView が1つでも生成された時点でソケットが開く(確認した版は Chrome/150.0.7871.181)。
**アプリの協力を要る退化は足さない**(release ビルドは id を難読化するので、id で指すテスト自体が
debug ビルドの活動)。取れないときは例外にせず黙って従来の a11y。

**注入は ref の名前空間が違う**(踏みやすい罠)。ブリッジの `/type` `/clear` は
**自分の snapshot の ref しか受け付けない**(`BridgeRouter.centerOf` は未知の ref を 404)。
DOM ノードにはホストが新しい ref を振るので、そのままでは**入力だけが 404 で落ちる**
(タップは座標をホストが持っているので通る = 落ち方が入力に偏る)。
`AndroidWebViewDOM.bridgeRefMap`(中心点を含む最小の a11y 入力欄)で写してから送り、
注入は従来どおり SET_TEXT + resource-id 追跡 + 読み返しの経路に乗せる。
**木の ref そのものは書き換えない** —— `z` を持たない要素の塗り順は ref 順に落ちるので、
入力欄だけ小さい ref にすると**その欄が兄弟の裏にあると判定される**。
**対応表はブラウザの経路でも作る**(写せない欄だけが上の CDP の入力へ回る)。

**推測で1つ選ばない**: 一覧(`/proc/net/unix`)には他アプリの `webview_devtools_remote_<別 pid>`
も Chrome の口も並ぶ。採るのは**自分の pid と厳密一致する名前だけ**で、複数当たれば
`ambiguous` = a11y のまま(外すと**別プロセスの DOM を本物の画面として木へ差し込む**)。
pid 引きとソケット一覧は**1往復に畳む**(adb は1回ごとに数十 ms かかり、ここは毎 snapshot の経路)。
