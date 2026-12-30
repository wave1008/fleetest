// ステップに付く注記のうち、**run を跨いで数えたいもの**の定義。
//
// 表示文言(driverFallback → 記録の `note`。説明には重ねない = DR-283)と機械可読コードを1箇所から供給する。
// 文言をリテラルで散らして集計を文字列一致で作ると、**文言を書き換えた瞬間に集計が静かに 0 件になる**
// (検知として最悪の壊れ方 = 「問題が無い」と「測れていない」が区別できない)。
//
// 運搬経路: StepExecutor.noteCodesThisStep → StepOutcome.notes → FTRuntime.recordStep
//   → ScenarioEvent.notes → ScenarioRecordBuilder → TimelineStepRecord.notes(results/ に永続化)
// どちらの DTO でも Optional の後発追加なので旧レコードは decode できる = ProtocolVersion の +1 は不要。

import Foundation

/// ステップ 1 回に付く機械可読な注記。**失敗ではない**が run 横断で率を見たいものだけを置く
/// (毎回出る注記を足しても集計の役に立たない)。
public enum StepNote: String, Sendable, Codable, CaseIterable {
    /// 整定の収束判定がポーリング上限で打ち切られ、**画面が動いたまま先へ進んだ**。
    /// 赤になる前の先行指標: ここが増えている状態で構造的な高速化を入れると、
    /// フレーク率の上昇として遅れて現れる(docs/performance-tuning/ の採用ゲート)。
    /// 探索の終端で出る場合だけ文言が変わる(`StepExecutor.scrollSearchNote`)が**コードは同じ**
    case settleCapped = "settle-capped"

    /// waitForSettle(throwsException: false)で、画面(または木)が待ちの上限まで止まらなかった。失敗にせず先へ進んだ
    /// (どちらの段で何秒変わり続けたかはステップの注記の本文に載る)
    case settleNotReached = "settle-not-reached"

    /// 掴んだ値だけでアサートを満たし、デバイスを 1 度も見なかった(FTRuntime の高速経路)。
    /// このステップは durationMs=0 で記録されるため、**内訳の母数から抜ける**。
    /// 「速くなったのは実装のおかげか、この経路の当たり率が上がっただけか」を切り分けるために数える
    case heldValue = "held-value"

    /// `scrollFrame` が明示されているのに探索開始時点(または探索中)の snapshot で
    /// 1件も解決できず、**スワイプを1本も送らずに**探索を打ち切った。MCP(RefGuard 経由ではなく
    /// StepOutcome.notes 経由)がこのコードで fail-fast 専用の文へ分岐する。
    /// 実測(Apple マップ): 申告した容器がツリーから消え、黙った全画面スワイプへ
    /// 退化してカードの「計画」ボタンを誤発火させた
    case scrollFrameMissing = "scroll-frame-missing"

    /// 探索が「内容が動かない」で打ち切られ、そのときの容器が**画面高の80%未満**だった
    /// = 半開きのボトムシートの中を探していた公算が高い。
    /// 文言側の同じ判定(`StepExecutor.scrollNotFoundMessage` のシート展開ヒント)を
    /// 機械可読にしたもので、**MCP はこのコードでシートを広げて1度だけ再試行する** ——
    /// 文字列一致で分岐すると、文言を書き換えた瞬間に静かに効かなくなる(このファイル冒頭の理由)
    case sheetCollapsed = "sheet-collapsed"

    /// occlusion-guard のスクショが凍結フレーム疑い(StaleFrameDetector.judge)で、撮り直しても
    /// なお木指紋と食い違わなかった。古い絵を根拠に FM の誤った緑反転を宣言しないための素通り
    /// (StepExecutor+Assert.swift の occlusionFlip)。**古いと判定した絵とバイト同一の絵のままなら、次のステップでも立つ**
    /// (StaleFrameDetector.isKnownStale)。待ちのループを持つ検証(exists・テキスト比較)は、古い間は判定を見送らずに
    /// 待って撮り直し、**締め切りまで古いままだった回だけ**素通りする(追いついた絵で判定した回にも立つ)
    case staleScreenshot = "stale-screenshot"

    /// 「絵が古い」と判定した絵に、期待する文字が丸ごと描かれていたので古くないとみなして合格にした
    /// (木が絵より遅れて追いついた形。StepExecutor+Assert.swift の staleFrameShowsExpectedText)。
    /// 率を見るための注記で、立った回は stale-screenshot の待ちを払っていない
    case staleFrameTextVisible = "stale-frame-text-visible"

    /// テキストの可視性検証(occlusion-guard)か screenLooksLike のスクショがステータスバー以外真っ黒
    /// (`BlankFrameDetector.isBlackApartFromSystemBars`)。絵が撮れていない・表示が凍結した回で、FM も OCR も
    /// 「何も描かれていない」「一致しない」と読むので、判定不能として素通りする(赤にしない)
    case blankScreenshot = "blank-screenshot"
    /// 画像判定(テキストの可視性検証・画像検索・分類・screenLooksLike)の絵が、空か途中で切れた画像だった(`UnreadableScreenshot`)。
    /// 可視性検証は判定せずに素通りし、画像検索は撮り直しを続ける
    case screenshotUnreadable = "screenshot-unreadable"
    /// テキストの可視性検証の対象の枠が、下の一覧の半分隠れた行のタッチ範囲(一覧の上端を越えて申告される)で削られていたので、
    /// 切り抜きに使う枠をその一覧の上端まで戻した(`TouchOverhangFrameRestore`。Compose の枠の性質)。木の枠は変えていない
    case a11yFrameRestored = "a11y-frame-restored"
    /// テキストの可視性検証の対象が WebView の内側にあり、木の上では覆われていないのに、その文字の領域が絵では一色だった
    /// (`BlankFrameDetector.webViewCaptureMissed`)。WebView の層を取り逃した絵なので判定せずに素通りした(赤にしない)。
    /// 木に載らない覆い(ページ内の描画だけで隠す等)は見逃す —— 率を見る注記
    case webViewCaptureBlank = "webview-capture-blank"
    /// findImage / findImages / existImage のスクショのアプリの領域が一色(`BlankFrameDetector.isUnjudgeable`)だったので、照合せずに待って撮り直した
    /// (`FindImage.MatchError.blankScreenshot`・待ちの列は `FindImage.anomalyRetryDelays`)。戻らなければ失敗
    case blankScreenshotRetaken = "blank-screenshot-retaken"

    /// 探索のどこか1周で木が**要素上限で打ち切られていた**。実在する行が候補から
    /// 落ちていた可能性があるので、「見つからない」を不在の証拠にしてはいけない。
    /// **最終木では消えている情報**(ScrollSearchResult.maxTruncatedDuringSearch 参照)なので
    /// 注記として運ぶ。MCP はこのコードで上限引き上げの案内を足す
    case truncatedDuringSearch = "truncated-during-search"

    /// 委譲した WebView が**中身を1つも出さないまま待ちの上限に達した**木で判定した。
    /// 木からは「AX がまだ公開されていない」と「本当に空のページ」を区別できないので判定は変えないが、
    /// **黙るとこの木で成立した不在が後から見分けられない**(否定アサーションは空の木で必ず通る)。
    /// 上限は Simulator の実測 2.3s に対する余裕で、inapp-boost モードは実機でも動く =
    /// 尽きること自体が想定内(`WebViewDelegatingDriver.contentWaitMs`)。
    /// 率が上がっていたら上限か画面の作りを疑う
    case webViewNotRendered = "webview-not-rendered"

    /// **WebView の中身を読めなかった木で判定した**。読めなかった理由はブリッジの申告
    /// (snapshot の note)にあり、`webview-not-rendered` が「委譲したが空だった」なのに対し
    /// こちらは「DOM を読む前に諦めた」。どちらも**不在の証拠にならない木**である点は同じ
    case webViewUnread = "webview-unread"

    /// 否定判定に使った木が**画面を代表していない疑い**があった(`FTCore.TreeCoverage`。
    /// webView の内側に大きな空白帯が残る / アドレス欄はあるのにページ本体が1要素も無い /
    /// 木がモーダルの部分木だけになった形(`collapsedTree` のうち、モーダルの形か、木がセーフエリアの上端に届いていない・測れていないもの)。
    /// 打ち切り(`truncatedDuringSearch`)と失敗の型は同じだが、あちらはブリッジの申告に基づく
    /// 事実、こちらは**幾何からの疑い**なので判定は変えず注記だけにする ——
    /// 断定すると空のページに対する正当な `notExist` が書けなくなる。
    /// **率が上がったらブラウザの a11y 公開待ちを疑う**(木の構築中に撮ると chrome しか返らない)
    case treeUnderreported = "tree-underreported"

    /// 掴んだ要素が**同じ領域の2つ目のコピー**の中に居た(`FTCore.DuplicateRegion`。
    /// 横スクロールした容器の前後のコピーが両方 木に残る形)。片方は画面に描かれていないので、
    /// 撃っても何も起きないか、いま そこに描かれている別の要素へ当たる。
    /// **どちらのコピーが生きているかは木から決められない**(座標は両方それらしい)ので
    /// 操作は止めず注記だけにする —— MCP の `duplicateRegionNote` と同じ判定。
    /// **率が上がったら横スクロール直後の整定を疑う**
    case staleDuplicateRegion = "stale-duplicate-region"

    /// back() の前後で木の指紋が同一 = システム back がこの画面に効かなかった(自前ナビの画面が
    /// システムの戻るを無視するアプリでよくある)。判定は FTCore.BackEffect が唯一の定義元
    /// (MCP の ft_navigate と共有)。before/after とも back() 1回につき1枚ずつ素直に読む
    /// (使い回しキャッシュを持たない理由は BackEffect.swift 参照)
    case backIneffective = "back-ineffective"
    /// iOS の back() が戻るボタンの無い画面で左端のスワイプに落ち、**前後で識別子の組が同じ**(同じ画面に留まった疑い。同じ種類の
    /// 画面を積んだ遷移でも同じになるので言い切らない)。木は変わって
    /// いる(= back-ineffective にならない)ので、スワイプが画面の中身(スワイプを受ける領域・地図)に届いた形を黙って ✅ にしていた
    /// (28周目 iultra F1: ジェスチャ画面で `swipe=right` を残して 30/30・im4 の Flutter 9/9)。合否は変えず事実を言う(`BackEffect.stayedOnSameScreen`)
    case backStayedOnScreen = "back-stayed-on-screen"
    /// iOS の back() が戻るボタンの無い画面で、左端のドラッグの道筋が押せる要素の枠のどれにも掛からない高さが無く、真ん中で撃った
    /// (`BackEdgeDragLane`。撃たない案は、全幅の行が並ぶ戻れる画面の back() が全部効かなくなったので取り下げた = DR-292)。
    /// 戻る身振りの無い最初の画面では押せる要素を押しうる。戻れたかは次の検証が決める。合否は変えない
    case backCrossedTappables = "back-crossed-tappables"
    /// iOS の back() が戻るボタンの無い画面で、in-app ブリッジの申告から「戻る身振りが無い」と言えた(`BackGestureVerdict.absent`)ので
    /// 左端のドラッグを撃たなかった(最初の画面のドラッグが行を押して別の画面へ進んでいた = DR-294)。戻るボタンが木にあっても
    /// 積みが全部根なら押さない(`BackGestureVerdict.isAtStackRoot`)。合否は変えない
    /// (人が最初の画面で戻る身振りをしても何も起きないのと同じ。戻れたかは次の検証が決める)
    case backNoGesture = "back-no-gesture"
    /// Android の back() の後、木の持ち主(前面のパッケージ)が対象アプリでなくなった = アプリの最初の画面で押してランチャー等へ抜けた。
    /// 木は変わる(= back-ineffective にならない)ので黙って ✅ になり、続く読みが別の窓の木で赤になっていた(`BackEffect.leftTheApp`)
    case backLeftApp = "back-left-app"
    /// Android の back() の前にソフトキーボードが出ていて、後に閉じ、木は同じ = back はキーボードを閉じただけで画面は戻っていない
    /// (`BackEffect.closedKeyboardOnly`)。合否は変えない
    case backClosedKeyboard = "back-closed-keyboard"
    /// iOS の back() の前の木にあった要素(前面のメニュー・ポップアップ)だけが後の木から消え、残りの識別子は同じ = back は層を閉じただけで
    /// 画面は戻っていない疑い(`BackEffect.closedLayerOnly`。Android の `back-closed-keyboard` に相当)。言い切らない。合否は変えない
    case backClosedLayer = "back-closed-layer"
    /// 失敗時の絵(スクリーンショット)に、キーボードとパスワードの中身が写っていない。失敗時の木でキーボードが出ていて焦点が secureTextField のとき、
    /// OS は secure 入力の間それらを撮影から除く(木は出ていると答える)。事実だけ・判定は変えない。**ステップの `notes` ではなく
    /// 失敗の記録(レポートの絵の直前・ログ)に載る** —— 絵は失敗したステップの記録の後に撮るため(`FailureScreenshotFacts`)
    case screenshotOmitsSecureKeyboard = "screenshot-omits-secure-keyboard"
    /// in-app ブリッジが答えず、アプリのプロセスは生きていた(`AppFate.aliveButNotAnswering`。固まり・一時停止・ブリッジ側の詰まりは
    /// 区別できない)。run が「unreachable bridge」で振り直すときの理由はこのコードから言う(`ScenarioRunner.unreachableReason`)
    case appAliveInAppBridgeSilent = "app-alive-inapp-bridge-silent"
    /// iOS の openURL の初回の同意の確かめ(`BridgeClient.acknowledgeOpenURLConsent`)が SpringBoard へ張り替えたセッションを、対象アプリへ
    /// 張り戻せなかった(開いた先が別のアプリで前面だと `attach` は失敗する)。以降の XCUITest 経由の操作が SpringBoard に向いたままの疑い。
    /// 合否は変えない。**確かめが走った回だけ**立つ(`openURLSessionNotRestoredPrefix` で始まる lastActionNote を DSL の openURL が写す)
    case openURLSessionNotRestored = "open-url-session-not-restored"
    /// Android の「無い」で通った検証(notExist・countIs 0)が読んだ木の持ち主が、実行プロファイルのアプリでなかった
    /// (別のアプリを `launchApp` した後)。合否は変えない = 別のアプリを意図して検証するシナリオがある(`AbsenceStep.readAnotherApp`)
    case absenceCheckedOnAnotherApp = "absence-checked-on-another-app"
    /// 「無い」で通った検証(notExist・countIs 0)の指定(`id=2` の形)と同じ文字のラベルが画面にあった = 指定は id 等の
    /// 条件として読まれ、画面の文字は確かめていない。合否は変えない(書き方は `text=id=2`)
    case selectorTextOnScreen = "selector-text-on-screen"
    /// 「無い」で通った検証(notExist・countIs 0)の、スコープ(`>>`)の容器か相対セレクタの基準が、最後に読んだ画面に無かった =
    /// 対象が見えていても 0 件になる。合否は変えない(閉じたダイアログの中を `#dialog >> …` で確かめるのは正しい使い方)
    case absenceReferenceMissing = "absence-reference-missing"
    /// iOS で、このシナリオが止めたアプリへの否定の検証(notExist・countIs 0)を、読まずに「無い」で通した(DR-297)。止めたのはシナリオ自身なので
    /// 「無い」は事実で、別のアプリの画面を読んだ Android の `absence-checked-on-another-app`(対象については何も言っていない)とは意味が逆
    /// なので別のコードにする(コードで集計する利用者が取り違えない)。合否は変えない
    case absenceOnStoppedApp = "absence-on-stopped-app"
    /// Android の openURL を、対象アプリが URL を受けられず package なしで配った(DR-303)。どのアプリが開いたかは OS が決める。
    /// 前面のアプリが読めたときは文言に名を載せる(`OpenURLLanding.sentWithoutPackageText`)。合否は変えない
    case openURLSentWithoutPackage = "open-url-sent-without-package"
    /// Android の `AndroidDriver.openURL` が package なしで配った回に `lastActionNote` へ載せる印(DSL の openURL が読む。同期相手: `CommandsAppControl.openURL`)
    public static let openURLSentWithoutPackageMarker = "url-sent-without-package"
    /// 上の配送の後、前面が対象アプリに戻る前に、肯定の読み・操作が前面の別のアプリの画面で通った(DR-303)。対象アプリについては
    /// 何も言っていない。合否は変えない(別のアプリを意図して検証するシナリオがある = OI-182)
    case openedURLLandedOnAnotherApp = "opened-url-landed-on-another-app"
    /// iOS で容器のスコープを持たない序数(`.button[5]`)で解決した。in-app の木と XCUITest の木は並びが違い、モード(と MCP)で
    /// 別の要素を指しうる(`FlowLocator.hasUnscopedOrdinal`)
    case ordinalWithoutScope = "ordinal-without-scope"
    /// inapp-boost モードの tapAppIcon で対象アプリのプロセスが居なかったので、見つけたアイコンを押さず dylib を注入して起動した。
    /// **アイコン(SpringBoard)や XCUITest の activate から起きたアプリには in-app ブリッジが載らない**(注入は InAppLauncher の
    /// 起動だけ)ので、押すと後続が全部届かず「this session stopped it」の赤になっていた(24周目 iultra F1・12/12)
    case appIconLaunchedWithBridge = "app-icon-launched-with-bridge"
    /// 検証が通った要素が、塗り順が本物の木(iOS の in-app の UIKit・RN・Android の View・RN = `PaintOrder.isReal`)で手前の押せる要素に覆われ、
    /// 撃つ前の断り(`TapTargetGeometry.coveredTouch` の `.tooThin`)と同じ判定が成り立つ = 同じ要素への tap なら断る。合否は変えない
    /// (**新しい検知なので警告から**。既存のシナリオの全数で誤検知が0と確かめてから赤へ上げる)。35周目 im4 F2: RN の払う前の行の裏の
    /// スワイプのボタン・半開シートの裏の行への exist / textIs が 13/13 で ✅、同じ要素への tap は「露出 0」で断っていた
    case coveredByFrontElement = "covered-by-front-element"
    /// 塗り順の分からない木(Android の Flutter 等)で、検証が通った要素の枠を読むと、重なる別の要素のラベルが描かれていて自分の文字は
    /// 読めなかった(`StepExecutor.coverReadOnScreen`)。合否は変えない(**新しい検知なので警告から**)。E2EY-Flutter の Android の
    /// 半分のシートの裏の行への exist / textIs が注記なしの ✅ だった(tap の側は `unnamedCoverCaution`)
    case coveredByFrontElementReadOnScreen = "covered-by-front-element-read-on-screen"
    /// 塗り順の分からない木(Android の Flutter)で、検証が通った要素の中心を覆う要素が、アプリの VM サービスの塗り順(DR-235)では
    /// 手前だった。合否は変えない(**新しい検知なので警告から**)。ラベルの無い覆い(下のバー)でも言える(画素の読み = 上の注記は
    /// 覆いのラベルが要る)。答えが無い(release のビルド等)ときは立たない
    case coveredByFrontElementFromSemantics = "covered-by-front-element-from-semantics"
    /// 塗り順の無い Android の Flutter で、撃つ対象の中心の上の押せる要素をアプリが手前と答えたが、重ねて1つの部品にした形と
    /// 区別できないので断らずに撃った(`TapTargetGeometry.frontPressableRefuses`)。合否は変えない。実行時の文は両者を名指す
    case frontPressableNotRefused = "front-pressable-not-refused"
    /// 撃つ前の確かめで、座標で撃った tap の対象の枠に、重なる別の要素の文字が描かれていた(自分の文字は読めなかった)。
    /// 中心への タッチはその要素に当たったかもしれない。注記で合否を変えないのは Android だけ(iOS は撃たずに断る = DR-234・DR-240)。
    /// Flutter の Android のオートコンプリートの候補は木の枠が描画より上にずれ、中心に欄が描かれて押すと欄に当たった(緑のまま選ばれない)
    case tapTargetDrawnOver = "tap-target-drawn-over"

    /// 上の確かめ(重なる要素の文字が描かれているか)の OCR が予算を越え、この回は確かめていない(合否は変えない)
    case coverReadBudgetExhausted = "cover-read-budget-exhausted"
    /// 否定の検証(notExist・count 0)が、手前のダイアログが裏を木から隠している木で通った(iOS の in-app の `modalScope`・
    /// `coveredByFrontWindow`・Android のアプリ自身のダイアログの窓)。合否は変えない(木に無ければ緑)。裏の要素を確かめるならダイアログを閉じてから(39周目 iultra F2・amax F1)
    case absenceBehindModal = "absence-behind-modal"
    /// 否定の検証が、Android の Flutter のアプリの VM サービスのダンプがダイアログの役割を申告している間に通った(DR-235・OI-200)。
    /// Flutter はダイアログの間、裏の画面を木から外す。合否は変えない(**新しい検知なので警告から**)。答えが無い(release 等)ときは立たない
    case absenceBehindFlutterDialog = "absence-behind-flutter-dialog"

    /// 自己修復(指紋照合)が代わりの要素を見つけたのに、**この画面でそれを一意に指せる書き方が無い**
    /// (`SelectorNaming.graded` が nil)。操作はその要素で続けるが、修正提案は作らない ——
    /// 書けないセレクタを利用者の .swift へ書き戻さないため
    /// (run の終わりに `HealSourceWriteBack` が直接書き込む)。
    /// **率が上がったら id/ラベルの一意性を疑う**
    case healUnwritable = "heal-unwritable"

    /// ロケータが未解決のとき、**前回このロケータが解決できた要素の属性(type+label)**で
    /// 現在の木を照合し、一致がちょうど1件だけだったので決定的に解決した
    /// (`LocatorFingerprint`)。id はドリフトで変わる本人なので照合材料にせず、value は
    /// 実行ごとに変わるので控えない。**複数件一致したら不採用**(採ると別要素へ静かに解決し、
    /// 後段の検証が別要素を見て誤った緑・誤った赤を作る)。書けるセレクタが無ければ
    /// `healUnwritable` も併せて立つ。
    /// **率を見たい注記**: 増えているなら、その画面は id のリネーム(ドリフト)が起きている
    case healFingerprintMatch = "heal-fingerprint-match"

    /// このステップの途中で**宣言済みの割り込み**(`irregularHandler`)を実際に閉じた。
    /// 失敗の読み解きに要る事実 —— 割り込みは直前に送った操作を吸うことがあるので、
    /// 「閉じたステップが落ちた」と「もともと落ちるステップだった」を読み手が分けられる。
    /// **文言は動的**(閉じたセレクタと回数を含む)ため `note(_:into:)` は通さず、
    /// StepExecutor.dismissInterruption がコードだけ立てる(text は集計表示用の既定文)
    case interruptionDismissed = "interruption-dismissed"

    /// `tap(入力欄)` → `type("文字列")` の並びで、**タップが焦点を立てられていなかった**ので
    /// ツールが入力欄を名指しして入れ直した(`InputFocusRescue`)。
    /// **率を見たい注記**: 増えているなら、その画面の入力欄は容器と中身に分かれていて
    /// `#id` が容器を指している(セレクタを取る `type` へ寄せる判断材料になる)
    case typeFocusRecovered = "type-focus-recovered"

    /// ロケータなしの `type` / `clearInput` / `pressEnter` を撃つ直前、Android の前面が起こしたアプリではなかった
    /// (焦点の欄が別のアプリのもの = その欄へ入った可能性)。**断る前の観測**: 率を見て、正しいシナリオ(openURL の先・
    /// リンクで開いたブラウザ)での発火が無いと分かってから断る形へ上げる
    case refLessInputOnOtherApp = "ref-less-input-on-other-app"
    /// `scrollDown()` 等を送った後、Android の前面が起こしたアプリでも対象アプリでもなかった(送りは前面の別のアプリへ効く)。
    /// 合否は変えない(リンクで開いたブラウザ・openURL の先を意図して送るシナリオと区別できない)
    case scrolledOnOtherApp = "scrolled-on-other-app"
    /// 対象を持たないジェスチャ・払い・`waitForSettle`・`back()` が通ったとき、Android の前面が起こしたアプリでも対象アプリでもなかった
    /// (既に読んだ木の持ち主。読みは足さない = 撃つ前に木を読まない座標の tap には付かない)。合否は変えない(`scrolledOnOtherApp` と同じ理由)
    case actedOnOtherApp = "acted-on-other-app"
    /// iOS の swipe 系の操作が通った直後、SpringBoard の覆い(通知センター・コントロールセンター・アプリスイッチャー)が
    /// アプリの手前にあった(払いが画面の端から覆いを引き出した)。合否は変えない(操作は意図どおりに届いている)。
    /// 以後のステップ・シナリオ終端の向きの復元はアプリが前面でないと断られる。**前面へ戻す操作は撃たない**(観測しただけの相手へ activate しない)
    case coverOpenedBySwipe = "cover-opened-by-swipe"
    /// Android のロケータなしの `type("…")` の後、木に入力の焦点を申告する要素が無かった(判定は `TypeFocusConfirmation`・MCP と共有)。
    /// 横向きの全画面 IME・WebView の中の欄などは入っていても焦点が木に出ないので、**打った先を確かめられなかった**という事実だけを言う。
    /// 合否は変えない(警告)。**率が上がったら、焦点を申告しない欄・画面を通っている**
    case typeFocusNotReported = "type-focus-not-reported"

    /// ロケータ無しの `clearInput()` / `type(…, replace: true)` で、**消す前の木に焦点のある欄が無かった**ので
    /// 消えたかを読み返せないまま緑にした。読み返しの材料が無いだけで失敗ではない(in-app は Compose の焦点を
    /// 申告しない・背の低い端末ではキーボードで欄自身が木から消える)。黙って緑にすると、消えていない欄を
    /// 消えたと読ませる(実機 iPhone SE3 の CMP: パスワード欄が消えないまま緑)。値は `valueIs` で別途確かめる
    case clearInputUnverified = "clear-input-unverified"

    /// clearInput の事後検証は「消す前と後で value が同じ = 消え残り」と読んだが、欄の絵を OCR すると残りの文字は描かれていなかった
    /// (value が入力を映さない欄 = M3 SearchBar の iOS は固定の案内文を出す)ので、消えたものとして通した。
    /// **率を見たい注記**: 増えるなら、本当に消えていない欄を OCR の読み落としで通している疑い
    case clearResidualNotDrawn = "clear-residual-not-drawn"

    /// 素の scrollUp / scrollDown 等の送りの後、画面の中身が送る前と1つも変わらなかった(端に着いていたか、払いの始点が一覧の外)。
    /// **率を見たい注記**(新しい検知はまず警告から): 端での送りを書いたシナリオでも立つ
    case scrollMovedNothing = "scroll-moved-nothing"

    /// 素の scroll / scrollToEdge / swipe / flick の前に前面にあったダイアログ・シートが、送った後には無かった(DR-311・判定は `FrontModalWatch`)。
    /// 送りは断らず撃っている。**閉じたのが送りのせいかは言えない**(タイマーで消えた場合と見分けられない)= 事実の名前。
    /// **率を見たい注記**: 閉じるつもりの送りでも立つ
    case modalGoneAfterScroll = "modal-gone-after-scroll"

    /// 読み返しで**中央の文字が落ちていた**(`TypeReadback.Plan.retype`)ので、消してから全文を打ち直した
    /// (in-app 経路。XCUITest ランナーの打ち直しは OKResponse.note → driverFallback に出る)。
    /// **率を見たい注記**: 緑の run で増えるなら誤検知(本当は加工された入力を打ち直している)を疑う
    case typeRetyped = "type-retyped"

    /// replace の消去を「欄が空」と読んで省いた(`ReplaceClearSkip`・DR-361)が、打った後の読み返しに打った文字列のほかの中身があった
    /// (省いた判定が誤っていた)ので、消してから全文を打ち直した。**率を見たい注記**: 緑の run で増えるなら判定が合っていない
    /// (`fastReplace: false` で常に消せる)
    case replaceClearSkipRetyped = "replace-clear-skip-retyped"

    /// replace の消去を省いた(`ReplaceClearSkip`)後の読み返しで、欄を読めなかった・木から引けなかったので、**省いた判定が正しかったか確かめていない**。
    /// 合否は変えない(確かめられないものは通す = 既存の読み返しと同じ)。複数行の欄が打つと高さを変えて引けなくなる形など。
    /// 前の中身が残っていないかは `valueIs` 等で別途確かめる(`fastReplace: false` で常に消せる)
    case replaceClearSkipUnverified = "replace-clear-skip-unverified"

    /// `replaceClearSkipRetyped` の後、消してから打ち直しても欄に打った文字列のほかの中身が残った。消した後なので前の中身ではなく、
    /// アプリが足したもの(通貨記号・単位・URL 補完など整形)とみなして通した(`fastReplace: false` の回と同じ結果)
    case replaceClearSkipExtraKept = "replace-clear-skip-extra-kept"

    /// 打ち直し(`TypeReadback.maxRetypes`)・末尾の追送をしても同じ形で欠けたので、アプリ側の加工とみなして受理した。
    /// 打ち直しの側は `typeRetyped` と対で立つ。**これが立つ欄は打鍵の落ちではない** —— `textIs` で値を別途確かめる
    case typeRetypeAbandoned = "type-retype-abandoned"

    /// 欄が返した前後の空白が**打った空白と違った**(半角空白が全角空白 U+3000 に化けた等。RN の iOS で実測)ので、
    /// 検証できないまま受理した。**これが立つ欄は入った値が打った文字と違う** —— `valueIs` で別途確かめる
    case typeWhitespaceAltered = "type-whitespace-altered"

    /// 撃つ前に欄にあった値が読み返しから消え、打った文字だけが残っていた(追記でなく置換)。選択範囲の置き換えとして
    /// 受理した。**置換のつもりなら無害**。追記のつもりなら `textIs` で値を確かめる
    case typeReplacedPriorValue = "type-replaced-prior-value"

    /// 読み返しの値が**入力の前から1文字も動かなかった**が、打った文字は欄の領域に描かれていた(OCR)ので、
    /// 欄の値が入力を映さないものとして追送せずに受理した(M3 SearchBar の iOS は value に説明文を出す。
    /// 追送すると入力が重複する)。**値そのものは読み返していない** —— 必要なら後段で確かめる
    case typeReadbackUnchanged = "type-readback-unchanged"

    /// 打った後に欄が打つ前の値のままで、欄の外の画面が変わった = アプリの消費と読んで追送しなかった(6 桁で送信して欄を空にする等)
    case typeConsumedByApp = "type-consumed-by-app"

    /// 打つ間にアプリが焦点を次の欄へ進め、残りの文字が続く欄へ順に入っていた(`TypeReadback.carriedIntoFollowingFields`)。追送しない
    case typeCarriedToNextFields = "type-carried-to-next-fields"

    /// 打った後に対象が木から居なくなり、読み返せなかった(読み取り専用の欄の候補一覧・打ち終えて自動送信した画面)。赤にしない
    case typeTargetLeftTree = "type-target-left-tree"

    /// type の間に、指定していない別の入力欄の中身が空になった(`OtherFieldLoss`)。アプリが自分で消す画面もあるので赤にしない
    case otherFieldEmptied = "other-field-emptied"

    /// `swipeBy` の比率が片側 `ScrollGeometry.maxPanRatio` を超えていたので丸めた(比率は対象の大きさに対する
    /// 割合)。**新しい検知なので警告から**。対象より遠くへ払いたい指定の書き誤り
    case swipeByRatioCapped = "swipe-by-ratio-capped"

    /// `launchApp(url:)` が、既定の待ち時間のあいだ**利用者が触れる要素が木に載らないまま** URL を配送した
    /// (LaunchURLReadiness)。触れる要素の無い最初の画面もあり得るので失敗にはしないが、React Native の
    /// ように JS が listener を登録するまで URL を捨てるアプリでは、この注記の付いた配送は届いていない疑いがある
    case launchURLBeforeInteractiveUI = "launch-url-before-interactive-ui"

    /// OS のシステム UI(権限アラート等)がアプリを覆っていたので、**消えるまで待ってから**
    /// 操作した(`SystemUIGate`)。**率を見たい注記**: 増えているなら、そのシナリオは
    /// 権限を事前付与するか `iosAlertHandler` を登録するべき画面を通っている
    case waitedForSystemUI = "waited-for-system-ui"

    /// `tap` の対象が**まだ無効**だったので、操作可能になるまで待ってから撃った。
    /// **率を見たい注記**: 増えている画面は「出た直後はまだ触れない」ので、
    /// 到達待ちの書き方(`waitForDisplay` の対象)を見直す材料になる
    case waitedForEnabled = "waited-for-enabled"

    /// 可視性照合(`visibility:`。実行プロファイル `fmTextVisibilityCheck` で有効)が **FM まで
    /// 到達したのに判定が返らなかった**(実呼び出しの失敗・ブレーカ開・直列化待ちの期限切れ・
    /// 画像の不正)。このステップは幾何の Tier-0(中心が画面外でないこと)だけで通っている。
    /// **立てるのは FM に訊いた回だけ** —— マスタースイッチ OFF・macOS 26・インクゲートで
    /// 省いた回は「訊く必要が無かった」のであって skip ではない(毎回出る注記にしない)。
    /// run 横断で率を見ると**環境側の FM 不調**が拾える(受け手報告: availability は
    /// available なのに実呼び出しが ModelManagerError(1001) で落ち、可視判定が黙って通っていた)
    case visibilityGuardSkipped = "visibility-guard-skipped"

    /// 可視性照合が通ったが、**描かれた文字を読む段が無かった**(OCR は macOS 27+ だけ・FM の段も使えない構成。macOS 26 など)。
    /// 通った根拠は木にいることと幾何だけ(領域が空白でも通る)で、文字が読めたことは確かめていない
    case visualTextCheckUnsupported = "visual-text-check-unsupported"

    /// 可視性照合が描かれた文字を確かめずに通した(絵を撮る前の型の足切り・段なし・退化枠と、FM も OCR も判定できなかった出口)要素の中心を、
    /// ソフトキーボードの枠が覆っていた
    /// (`KeyboardOcclusion.coversCentre`)。合否は変えない(警告)。キーボードの下のボタンへの `exist` が注記なしで緑だった
    case underSoftKeyboardNotChecked = "under-soft-keyboard-not-checked"

    /// XCUITest の `isHittable` は「その位置では当たらない」と答えたが、in-app の当たり判定で本物のタッチが対象に届き、
    /// 覆いの候補のどれにも届かないと確かめたので撃った(`TapTargetGeometry.touchClearsCovers`)
    case touchReachesTargetDespiteHitTest = "touch-reaches-target-despite-hit-test"

    /// 自前描画(CMP・Flutter)の iOS の inapp-boost で、撃つ前の AX の当たり判定(`/touchlands` の `axHit`)が対象の系統の外の要素を答え、
    /// その枠が撃つ点を含んだ(`TapTargetGeometry.axHitCoversCentre`)。測る口だけ(撃ち方・合否は変えない・OI-170 ①)。撃つ前の確かめ
    /// (`coveredTouchPlan`)を通るどの操作の回でも立ち、届け方・後段の断りに関わらず残る。どの操作の回かと材料は足跡 `ax-hit-at-centre`
    case axHitOtherElementAtCentre = "ax-hit-other-element-at-centre"

    /// occlusion-guard が緑と判定したが、読めた文字は期待文字列の先頭部分だけ(`TranscriptMatch.State.partiallyHidden`)。
    /// **率を見たい注記**: 増えているならレイアウトが要素を部分的に隠す構成(長いラベルが
    /// 隣の要素に隠れる等)を疑う
    case textPartiallyHidden = "text-partially-hidden"

    /// occlusion-guard が緑と判定し、読めた文字の末尾に省略記号があった(`TranscriptMatch.State.ellipsized`)。
    /// アプリの意図した省略なので判定は変えない —— 率を見ると省略表示の画面が分かる
    case textEllipsized = "text-ellipsized"

    /// occlusion-guard の OCR と FM の判定が割れ、**FM は見えないと言ったが OCR は期待の文字を読めた**ので
    /// 緑にした(見えていると読めた側を採る。OG-5.22)。
    /// **率を見たい注記**: 多ければ FM の書き起こしの取りこぼし、あるいは OCR が見逃しを作っている疑い
    case ocrReadWhatFMMissed = "ocr-read-what-fm-missed"

    /// occlusion-guard が、**ラベルが読み上げ用の説明(contentDescription)だけから来た要素**(Android・Flutter 以外・
    /// 子孫に同じ文字の `text` が無い)の描かれた文字を求めず、在ることと幾何だけで緑にした(`DescriptionOnlyLabel`)。
    /// 説明は画面に描かれないことがある(電卓の空の数式欄・アイコンのボタン)ため。判定は緩める側にしか動かないので
    /// **率を見たい注記**: 率が上がったら、アプリが説明と同じ文字を描いているのに検証を省いている(読み落とし)疑い
    case descriptionOnlyLabelNotChecked = "description-only-label-not-checked"

    /// テキストの可視性検証で、同じセレクタの**木の順で先頭の一致**が描かれていなかったので、後ろの一致のうち描かれている
    /// (判定できない一致を含む)ものを採った(`StepExecutor.visibleOtherMatch`。exist・text 系・value 系・select の `visibility: .visible`)。
    /// select は先頭の一致を撮り直しても描かれていなかったときだけ。**率を見る注記**
    case visibleOtherMatchSelected = "visible-other-match-selected"

    /// occlusion-guard が、**枠の高さが文字を1行も描けない iOS の要素**(`OcclusionEligibility.tooShortForText`。入力バーの欄が
    /// 高さ 2pt で来る・画像地図のリンク)の描かれた文字を求めず、在ることと幾何だけで緑にした。iOS の枠は画面で切られないので、
    /// 文字は申告の枠の外に描かれている = 枠を切り出しても読めない(読むと誤った赤)。**率を見たい注記**
    case frameTooShortForTextNotChecked = "frame-too-short-for-text-not-checked"

    /// occlusion-guard が、**スクロール容器の縁・画面の端で切れている疑いのある押せる要素**(ボタン・clickable。文字の型でないので
    /// 足切りで描かれた文字を読まない。`OcclusionEligibility.isClippedAtEdgeUnread`)を、在ることと幾何だけで緑にした。切れた枠の中の文字は
    /// 確かめていない = 文字が窓の外で見えていなくても緑になりうる。縁に接しているだけの要素(先頭・末尾まで送った行)でも立つ。
    /// 合否は変えない警告。**率を見る注記**
    case edgeCutLabelNotChecked = "edge-cut-label-not-checked"

    /// occlusion-guard の OCR と FM の判定が割れ、**OCR は見えないと言ったが FM は期待の文字を読めた**ので
    /// 緑にした。多ければ OCR の読み違い(短い文字列・字形)を疑う
    case fmReadWhatOCRMissed = "fm-read-what-ocr-missed"

    /// occlusion-guard の FM が「見えない」と答え、**転写が空なのに要素の領域に構造があった**(輝度の stdDev が
    /// `firstFrameBlankStdDevCeiling` を超える)。判定は変えない。**率を見たい注記**: 空の転写は呼び出しとしては成功なので
    /// FM の失敗の集計に出ない。立った回の赤は、読める文字への空振り(誤った赤)か、文字の無い装飾だけが描かれた回
    case fmEmptyTranscriptOnInk = "fm-empty-transcript-on-ink"

    /// OCR の段がオフの構成で、FM が読める文字に空の転写を返したので、同じ絵を1回だけ訊き直したら読めた(緑)。
    /// オフの構成は OCR で確かめられないので、1回の空振りがそのまま赤になっていた(手元の結果で可視性検証 155 万回中 190 回)
    case fmReaskedEmptyTranscript = "fm-reasked-empty-transcript"


    /// **`iosAlertHandler` の登録が無い**のに、OS のシステムアラートがアプリの前面に出ていた
    /// (SpringBoard への1問 `GET /systemalert` で確認した事実)。in-app の操作は OS のイベント経路を
    /// 通らないので**背面のアプリに届いてしまう** = 人手では不可能な操作が通る(受け手報告)。
    /// 聞くのは安い契機だけ: ①launch 系の直後の最初の触る操作 ②ステップが失敗したとき(1回ずつ)。
    /// 常時監視はしない(登録がある間の毎ステップの往復は SystemUIGate が別に担う)。
    /// 判定は変えず注記(+ 失敗文言に題名)に留める —— 閉じるのはシナリオの責務のまま。
    /// **率が上がったら登録漏れ**: 文言に出る題名とボタンをそのまま iosAlertHandler に書ける
    case systemAlertPresent = "system-alert-present"

    /// SpringBoard への1問(`GET /systemalert`)が**失敗した**(USB の token 無し・WiFi の待ち受け断・
    /// ランナーの死亡)。判定は「アラート無し」と同じ側へ倒れて操作は進むが、**確かめていない**ことを
    /// ここに残す —— 失敗を nil に畳んで黙ると、`iosAlertHandler` を登録したのにアラートへ吸われた
    /// 操作が注記なしの緑になる(実機 SE3 で実測)。失敗したステップは文言にも理由が付く。
    /// **率が上がったら経路の不調**(ブリッジの生存・token・LAN)であってシナリオの問題ではない
    case systemAlertProbeFailed = "system-alert-probe-failed"

    /// ステップが失敗した時点で画面が横向きで、**このシナリオは一度も rotateTo していない**(失敗時に1回だけ /status で
    /// 見た事実。iOS のブリッジだけが向きを申告する)。前のセッション(MCP の ft_rotate・ライブ操作)が回したまま残した
    /// 端末で、縦向き前提のシナリオが下のほうの要素を見つけられずに赤になる(実測: Simulator 1台で 19 本)。
    /// run の冒頭の警告(ProfileWorkerFactory.warnOnNonPortraitIOS)は run のログにしか出ず、赤のレポートから辿れなかった
    case landscapeWithoutRotate = "landscape-without-rotate"

    /// launch 直後の occlusion-guard 失敗が launch storyboard(crop が全画素同一)由来と
    /// 判定され、このステップの deadline を一度だけ延ばして待ち直した(`StepExecutor.firstFrameGatePending`。
    /// 一度きりの門なので同じ launch のぶんでは他のステップに重複しない)。
    /// **率が上がったら**このアプリのスプラッシュ/起動遷移が長い ——
    /// 待ってもなお赤なら `firstFrameTimeout` を併せて見る
    case firstFramePending = "first-frame-pending"

    /// `firstFramePending` で一度延ばした deadline でもなお crop が一様色のままで、
    /// occlusion 失敗として赤になった。**判定は変えない**(延長を使い切っただけ) ——
    /// 起動が既定 timeout の2倍を超えて掛かっているか、launch storyboard ではなく
    /// 本物の occlusion(不透明な起動画面が居座っている等)を疑う材料
    case firstFrameTimeout = "first-frame-timeout"

    /// 実機の `clearAppData` を uninstall + install で代替した。**シミュレータとは意味が違う**
    /// (権限の付与も消え、次の起動で OS の権限アラートが出る)ので、所要と挙動の差が
    /// 報告から説明できるように残す。判定は `ReinstallSource`
    case reinstalledToClearData = "reinstalled-to-clear-data"

    /// iOS Simulator の `clearAppData` は WebView の Cookie(デバイス全体のストア)を消せない。そのアプリが WebKit を使っていて
    /// ストアに記録がある回だけ(`BridgeClient.webViewCookiesMayRemain`)。合否は変えない
    case webViewCookiesKept = "webview-cookies-kept"

    /// snapshot 1回の実測がこのステップの待ち予算(`step.timeout ?? tunables.defaultTimeout`)を
    /// 超えた(`TimelineStepRecord.snapshotMs` で内訳を追える)。**判定は変えない** ——
    /// このステップの合否とは無関係に、遅かった事実だけを残す。`SlowSnapshotBudget` が
    /// 期限後の追加取り直しをこの所要を根拠に止める判断の材料と同じ計測値。
    /// **率が上がったらフリートの供給が詰まっている**(冷えたフリートでブリッジの
    /// a11y ツリー直列化が伸びる形の先行指標)
    case slowSnapshot = "slow-snapshot"

    /// occlusion-guard の OCR 段(FM を省くための近道)が予算内に返らず、FM へ落ちた。
    /// **判定は変えない** —— 読めなかったのと同じ扱い。率が上がったら Vision のモデルが
    /// 載っていない(プロセス初回)か、Vision 自体が劣化している(`RegionText.occlusionBudget`)
    case ocrBudgetExhausted = "ocr-budget-exhausted"
    /// OCR の近道を撃たなかった理由。「近道が効くはず」の witness(薄いテキスト)が FM に落ちて
    /// 反転したとき、理由が残らないと 1 回で切れない(負荷テスト F29)
    case ocrShortcutNotReady = "ocr-shortcut-not-ready"
    case ocrShortcutBusy = "ocr-shortcut-busy"

    /// 近道を撃つ前にコンパイルの完了を待った(受け皿。ふつうは ScenarioHost.awaitOCRModelCompile が最初のシナリオの前に
    /// compile-ocr を待ち終えている)。待った時間は `DeadlineExclusion` 経由で締め切りから差し引かれる
    /// ので判定は変えない。**率が上がったらコンパイルの開始(FTDriveCore.init)が間に合っていない**
    /// (実行プロファイルのマスタースイッチが効いているのに最初のガードより前に終わらない)
    case ocrCompileWaited = "ocr-compile-waited"
    /// コンパイルの待ちが `RegionText.modelCompileWaitCap`(120 秒)を使い切っても終わらなかった。
    /// **判定は変えない**(読めなかったのと同じ扱いで FM へ)。**率が上がったら Vision の
    /// コンパイルがハングしている**(ANE を避けていてもこの型は起こりうる。fm-flap-ane-load-failure)
    case ocrCompileCapped = "ocr-compile-capped"

    /// checkIsON / checkIsOFF の状態を **CheckStateClassifier が要素の画像から判定した**
    /// (a11y の報告ではない)。見本画像の不足・見た目の変更で誤りうる側なので、判定の出どころを残す
    case checkStateClassified = "check-state-classified"
    /// CheckStateClassifier の見本画像はあるのに、学習か読み込みに失敗した、または推論の対照が外れて
    /// 答えを使わなかった(`VisionClassifier.ClassifyError`)。どちらも a11y だけで判定した
    case checkStateClassifierFailed = "check-state-classifier-failed"
    /// 撮り直しても a11y と CheckStateClassifier の答えが割れたままだったので、分類器の答えで判定した。
    /// 絵が古いままの可能性も、a11y の報告が誤っている可能性も区別できないので、割れた事実だけを残す
    case checkStateDisagreed = "check-state-disagreed"
    /// 見本画像はあるのに分類器(CheckStateClassifier / DefaultClassifier)を**学習・読み込みできなかった**
    /// (`StepExecutor.loadedVisionClassifier`)。上の推論の対照外れ(負荷の下の揺らぎで起き、次の推論で戻る)と違い、
    /// 設定・環境で決まって run の中で戻らない。**checkIsON/OFF は黙って a11y へ倒れ、a11y で読める部品では緑のまま**
    /// なので、`Scripts/e2e.sh` はこれが立った run を赤にする(全 SUT に見本がある)
    case visionClassifierUnavailable = "vision-classifier-unavailable"
    /// findImage / findImages / existImage で Vision の異常(縮退・測り直しの不一致)を検知し、
    /// 待って走査をやり直した(`FindImage.anomalyRetryDelays`)。**判定は変えない** —— 戻れば通常どおり照合し、
    /// 戻らなければ失敗。**率が上がったら機械の GPU が混んでいる**(実測: 配信 24fps + 8 並列で最初の照合の約半数)
    case visionAnomalyRetried = "vision-anomaly-retried"
    /// Vision の異常を検知した走査を、長寿命の補助プロセス(`fleetest api vision-serve`)に特徴量を計算させてやり直し、
    /// **補助の値が門(縮退・測り直し)を通って**その結果を採った(待たずに済んだ)。判定は変えない。
    /// **率が上がったら、シナリオのプロセスの Vision が負荷下の初期化で壊れている回が多い**(`FindImage.retryingTransientAnomalies`)
    case visionHelperRescued = "vision-helper-rescued"
    /// Vision の異常を検知して補助プロセスに頼もうとしたが、補助が無い・答えない・unhealthy だったので既存の待ち直しへ落ちた
    /// (補助の値が門で落ちた回には立たない)。**立ち続けるなら補助プロセスが起動していない・コンパイルが終わらない**
    case visionHelperUnavailable = "vision-helper-unavailable"
    /// 起動直後の最初のロケータ操作の前に配置の静止を待ち、**待っている間に実際に木が動いた**
    /// (= 待たなければずれる前の座標を撃っていた)。立たない = 既に静止していた(`pendingLaunchSettle`)
    case settledAfterLaunch = "settled-after-launch"
    /// flick・swipe・scroll の前に木の静止を待ち、**待っている間に実際に木が動いた**(= 待たなければ動いている
    /// 最中か古い枠へ指を置いていた)。立たない = 既に静止していた
    case settledBeforeGesture = "settled-before-gesture"
    /// 画面を送る払い(探索・scroll・端送り)の始点が Android のピッカーのホイールの上だったので、同じ高さでホイールの無い所へ横にずらして撃った
    /// (ホイールは縦の払いを受けて値を送り、ページを動かさない = `PickerSwipeStart`)。**率を見る注記**: 立つ画面ではずらす前の払いが値を変えていた
    case swipeStartMovedOffPicker = "swipe-start-moved-off-picker"
    /// 上と同じ形で、同じ高さにホイールの無い所が無く、ずらせないままホイールの上から撃った(その払いはホイールの値を変えうる)。合否は変えない
    case swipeStartedOnPicker = "swipe-started-on-picker"
    /// ブリッジが ref の指す要素はもう同じ場所に居ないと**撃たずに断り**(`DriverError.staleRef`)、木を撮り直して
    /// 引き直した(`executeActionRetryingUndelivered`)。立つのは断りが1回でもあった回だけ。**緑の run でこの経路が
    /// 働いたかを数える唯一の印**(無いと、経路が黙って効かなくなっても赤の率でしか気付けない)
    case staleRefRetried = "stale-ref-retried"
    /// ブリッジが「押す点は対象を切り取る祖先の描画域の外」と**撃たずに**断り(`DriverError.clippedOut`)、木を撮り直して
    /// 引き直した。`staleRefRetried` と別なのは、木が古かったのではなく切り取りだから(恒久の切り取りは予算で尽きて失敗になる)
    case clippedOutRetried = "clipped-out-retried"
    /// システムアラートが前面にあってブリッジが**届けずに**断り(`DriverError.systemAlertBlocked`)、登録(iosAlertHandler)で
    /// 閉じてから撃ち直した(`executeActionRetryingUndelivered`)。立つのは断りが1回でもあった回だけ
    case systemAlertRetried = "system-alert-retried"
    /// `irregularHandler` の閉じるタップを、直前に出たシステムアラートでブリッジが**届けずに**断った(`systemAlertBlocked`)ので、
    /// その回は見送った(待ちの次の読みでアラートを登録が閉じ、割り込みをもう一度閉じる)。
    /// **率が上がったら、割り込みとシステムアラートが重なる画面(起動直後の許可と案内)が多い**
    case interruptDismissBlockedByAlert = "interrupt-dismiss-blocked-by-alert"
    /// scrollToEdge の端の確かめを、全力の送りではなく短くゆっくりしたドラッグで撃った(`EdgeProbe`。端を申告しない
    /// 構成 = iOS の XCUITest で、直前の送りが指の移動量より動かなかったとき)。確かめの送りが上端で引っ張って更新に
    /// 化けないようにする経路が働いた回を数える印
    case edgeProbedGently = "edge-probed-gently"
    /// **測定用(`FT_STALE_TAP_PROBE=1` のときだけ立つ)**: XCUITest の ref タップで、撃つ直前に撮り直した木に要素がもう
    /// 控えた枠に居なかった(`TapHitAreaMiss.Kind.movedBeforeFire`)。**判定は変えない・撃ち直さない**。率を見て `/tap` にも
    /// `/type` と同じ断り → 引き直しを入れるかを決める
    case staleRefAtTap = "stale-ref-at-tap"

    /// occlusion-guard の最初の判定(`GuardEvalTally.isFirstLook`)が、ガード自身の所要(FM の呼び出しの枠の待ち+推論)で
    /// このステップの締め切りを跨ぎ、撮り直さないまま反転が確定しかけたので、
    /// deadline を一度だけ延ばして撮り直したところ通った(実測: guardMs 6.3s >
    /// 既定 timeout 5s で1フレームだけ古い描画を反転として確定させた欠陥)。
    /// **立つのは撮り直しが通った回だけ** —— 撮り直しても覆われたままなら本物の occlusion
    /// なので通常の失敗文言に譲り、この注記は立てない。
    /// **率が上がったらガードの所要(gateWait+推論)がステップの既定 timeout に対して重い**
    case guardRetaken = "guard-retaken"

    /// `waitForSettle` の画面全体の待ちで、変わり続けたのが入力欄のカーソルの点滅だけだった(焦点の印のある欄・印が無ければキーボードが出ている間の欄)ので、止まったとみなして
    /// 木の同期へ進んだ(`CaretBlink.isCaretBlink`)。**率が上がったら、点滅以外の細い動き(欄の中の細いインジケータ)を見落としていないか**
    case settleIgnoredCaret = "settle-ignored-caret"

    /// inapp-boost の存在のアサーションが in-app の木では見つからず締め切りに来たので、アプリの XCUITest の木を1回照会し、
    /// そこで見つかって可視性検証も通った(DR-199)。**率が上がったら in-app の木が読めない描き方の画面が増えている**
    case foundInXCUITestTree = "found-in-xcuitest-tree"
    /// DR-199 の照会を撃とうとしたが、前面の確認が答えない・XCUITest の木を読めなかった(照会せずに赤のまま)。率が上がったら照会が効いていない
    case xcuitestTreeUnread = "xcuitest-tree-unread"
    /// DR-199 の照会で、アプリの XCUITest の木にも一致が無かった(赤のまま)。照会の結果を記録から言えるようにする口
    case xcuitestTreeNoMatch = "xcuitest-tree-no-match"
    /// DR-199 の照会で XCUITest の木には一致があったが、見えていると確かめられなかったので採らなかった(赤のまま。可視性検証が反転・
    /// 画素に文字を読めなかった等)。**率が上がったら、XCUITest の木にだけ出る描き方の画面で照会が効いていない**
    case xcuitestTreeUnverified = "xcuitest-tree-unverified"
    /// アプリの XCUITest の木を照会しなかった: テキストの可視性検証が無効(DR-199。照会は見えていると確かめられたときだけ採る)か、
    /// 照会する相手のアプリが分からない(`consultBundleID`)
    case xcuitestTreeNotConsulted = "xcuitest-tree-not-consulted"
    /// inapp-boost の操作(tap・type 等)の対象が in-app の木で解けず、アプリの XCUITest の木で見つかって押せると答えたので、
    /// XCUITest ブリッジで撃った(DR-202)。**率が上がったら in-app の木が読めない描き方の画面が増えている**
    case actedViaXCUITestTree = "acted-via-xcuitest-tree"
    /// tap の送りの探索が in-app の木で対象を見つけられず、失敗にする直前にアプリの XCUITest の木を1回照会し、そこで一意に見つかり
    /// XCUITest が押せると答え・in-app の木で覆われていなかったので、中心を XCUITest で押した(DR-254)。**率が上がったら in-app の木が降りない部品の画面が増えている**
    case xcuitestTreeTap = "xcuitest-tree-tap"
    /// notExist / waitForClose のスコープ(`>>`)の容器が in-app の木で子を持たず「無い」に見えたので、アプリの XCUITest の木を照会したら
    /// 居た(DR-199)。**不在を結論せず、居るものとして待つ・赤にした**。率が上がったら in-app の木が子を落とす部品の画面が増えている
    case absenceContradictedByXCUITestTree = "absence-contradicted-by-xcuitest-tree"
    /// 肯定形(countIs・select・送りの探索)のスコープ(`>>`)の容器が in-app の木で子を持たなかったので、要素の解決を
    /// アプリの XCUITest の木で行った(DR-199)。**率が上がったら in-app の木が子を落とす部品の画面が増えている**
    case scopeResolvedViaXCUITestTree = "scope-resolved-via-xcuitest-tree"
    /// 送り・フリックの明示 scrollFrame が in-app の木で解けなかったので、アプリの XCUITest の木で解いた容器の枠で払った(DR-241)。
    /// **率が上がったら、型・id の出方が両ブリッジで割れる容器を書いたシナリオが増えている**
    case scrollFrameResolvedViaXCUITestTree = "scroll-frame-resolved-via-xcuitest-tree"
    /// countIs の一致が、中身が枠の外へ続くスクロール容器の中にあった = 見えている件数が画面の大きさ・向きで変わる(DR-204。判定は変えない)。
    /// **率が上がったら、画面の大きさに依存する数え方のシナリオが増えている**
    case countInScrollingList = "count-in-scrolling-list"
    /// 番号つきのセレクタ(`#list >> .button[11]`)で探索し、送った後の木で1番目が別の要素に替わっていた(見えている行しか木に無い一覧)=
    /// 番号が最初の画面とは違う行を指す。合否は変えない。**率が上がったら、送る一覧を番号で指すシナリオが増えている**
    case ordinalShiftedByScroll = "ordinal-shifted-by-scroll"
    /// セレクタなしの type(replace)が、直前の type の入れた文字を消して置き換えた(焦点が次の欄へ進んでいなかった)。合否は変えない。
    /// **率が上がったら、焦点が自動で進む前提のシナリオが増えている**
    case typedOverPreviousType = "typed-over-previous-type"
    /// `一覧の行:below` に `scroll:` を付けた探索が、その一覧の外の要素で見つかった(一覧はその向きへまだ送れると申告している)。合否は変えない
    case relativeLeftTheList = "relative-left-the-list"

    /// `type` がソフトキーボードを出した/動かした直後、次のロケータ操作の解決を
    /// `settledSignature` で押し上げアニメーションの収束まで待ったところ、**待っている間に
    /// 実際に木が変わった**(= 待たなければ古い座標を掴んでいた)。`StepExecutor.pendingTypeKeyboard`
    /// の doc 参照。**立つのは救えた回だけ**(最初から静止していれば立てない。guard-retaken と同じ思想)。
    /// **率が上がったらキーボードの押し上げが大きい/遅い画面**(WebView 等)を通っている
    case settledAfterKeyboard = "settled-after-keyboard"

    /// Android の `type` の後、ソフトキーボードが木に出るまで `KeyboardWait.appearSeconds` 待ったが出なかった
    /// (待ちをやめて従来どおり解決した)。**率が上がったら上限が足りないか、キーボードを出さない欄**
    case keyboardNotShownAfterType = "keyboard-not-shown-after-type"
    /// Android で入力欄を叩く tap の後、ソフトキーボードが木に出るまで `KeyboardWait.appearSeconds` 待ったが出なかった
    /// (type は撃っていない。待ちをやめて従来どおり解決した)。`keyboardNotShownAfterType` の rawValue は結果 JSON の契約なので
    /// 変えず、tap の後の待ちには別の case で言う。**率が上がったら上限が足りないか、キーボードを出さない欄**
    case keyboardNotShownAfterTap = "keyboard-not-shown-after-tap"
    /// 上の待ちを待ち切った後のロケータ操作の解決の木で、キーボードが出ていた(= 上限不足の事例)。
    /// 控えは次の type かキーボードの観測で消える。**立つなら `KeyboardWait.appearSeconds` を疑う**
    case keyboardAppearedLate = "keyboard-appeared-late"

    /// 容器の外にあると判定した対象を、掴み直しと追加の送りを上限まで行っても外のまま**操作した**
    /// (止めないのは設計どおり = docs/design/dsl-execution.md「スクロール残像(ghost)は拒否せず、警告して撃つ」)。
    /// ステップは緑のまま。**後段の検証が無いシナリオでは、これだけが「別の物に当たったかもしれない」
    /// 痕跡**になる(実測: iPhone 13 LAN で撃った後、後段の textIs が selected=- で赤。
    /// それまでは説明文の括弧書きにしか残らず run 横断で数えられなかった)。
    /// **率が上がったら往復の遅い経路で寄せ(recoveryJump / recoveryDirection)が収束していない**
    case actedOutsideContainer = "acted-outside-container"

    /// 検証が失敗したとき、それより前のタップのうち**画面を 1 ピクセルも変えなかったもの**を失敗文言で
    /// 名指しした(`StepExecutor.tapDiagnosisHint`。追加の撮影はしない)。**判定は変えない**
    /// (変えないのが正常なタップもある)。立つのは失敗したステップだけ。
    /// **率が上がったらタップが吸われている**(遷移直後の 1 タップ目・遅い Mac。
    /// S0020 は約 130 回中 2 回で、それまでは失敗文言にしか残らず数えられなかった)
    case unchangedTapBeforeFailure = "unchanged-tap-before-failure"

    /// `hold { }` のブロックが `holdSeconds` より長く掛かり、ブリッジが**ブロックの終わりより前に**
    /// 自分の時計で指を離していた(離し時刻+`StepExecutor.holdReleaseMargin` を過ぎてから
    /// `holdEnd` が呼ばれた)。判定は変えない —— ブロックの中身(押している間しか出ない部品の確認)は
    /// 既に終わっているので失敗にはしないが、**ブロックの後半は指が上がった状態で走っていた**ことを残す。
    /// **率が上がったら `holdSeconds` がブロックの所要に対して短い**。
    /// ブロックの中で**失敗したステップ**にも、その時点で指が上がっていれば立てる(中断で `holdEnd` が
    /// 実行されないため。`StepExecutor.noteHoldAlreadyReleased`)
    case holdEndedBeforeBlock = "hold-ended-before-block"

    /// xcuitest の高速起動で、起動させた後に**ランナーがアプリを前面と見ないまま** activate を頼んだ
    /// (`FastLaunchDriver`。ランナーが 5 秒待っても前面にならなかった)。activate はアプリを
    /// 「動いていない」と見ると起動し直し、その起動が時間切れになるとランナーごと落ちる
    /// (負荷テスト L18)。**立つだけでは失敗ではない**(activate が通れば緑)。
    /// **率が上がったら起動の遅いデバイス・高負荷**で、ランナー喪失の手前にいる
    case launchActivatedBeforeForeground = "launch-activated-before-foreground"

    /// inapp-boost の Simulator 起動で devicectl が起こしたプロセスを確かめられず(CoreDeviceError 10004)、アプリのプロセスが
    /// 居ない・落ちた記録も無いと確かめてから simctl で1回だけ起こし直した(DR-260)。**緑のままでも立つ**。率が上がったら devicectl の起動が
    /// 届いていない回が多い
    case launchRetriedAfterUnconfirmedProcess = "launch-retried-after-unconfirmed-process"

    /// `readMemo` のキーが**このテストのメモに無かった**(`""` を返した)。**どこで書かれたかは推測しない**(事実だけ)
    case memoKeyNotFound = "memo-key-not-found"

    /// `readRunMemo` のキーが**この run のメモ(開始時点の写し)に無かった**(`""` を返した)。
    /// 書き手がまだ走っている・別のマシンの書き込みがまだ届いていない形でも立つ。**どれかは推測しない**(事実だけ)
    case runMemoKeyNotFound = "run-memo-key-not-found"

    /// in-app が ref タップで要素を直接撃ったが(activate か、要素の窓へ直接送る合成タッチ)、撃った点
    /// (枠の中心 = 座標タップ・XCUITest が押す点)で本物のタッチを受けるのは別の view だった
    /// (ブリッジの事実 `TapHitAreaMiss` を写すだけ)。
    /// **判定は変えない**(撃つのをやめない・撃ち直さない・赤にしない)。原因は推測しない
    /// (アプリの作り・重なった部品・遷移の途中、のどれかは言えない)。
    /// **率が上がったら in-app では緑・XCUITest では赤になる操作が増えている**(MN-76.1)
    case inAppTapOutsideHitArea = "inapp-tap-outside-hit-area"

    /// in-app が押す前の当たり判定で「枠の中心の本物のタッチは別の view に当たる」と見て**何も押さずに**断り(`DriverError.realTouchElsewhere`)、
    /// 同じ点(枠の中心)へ XCUITest ブリッジの本物のタッチで押した。結果は人がそこを押したのと同じ = 赤にしない・押せたことの証明でもない。
    /// 対象は `.receivedBy` だけ(`.activationPoint` は `inAppTapOutsideHitArea` 系の注記のまま)。**率が上がったら、in-app が直接押すと緑になる
    /// 操作のうち本物の指では別の物に当たる形が多い**
    case realTouchAfterInAppHitMiss = "real-touch-after-inapp-hit-miss"

    /// in-app が UIView でない AX 要素(SwiftUI 等)を activate で撃ったが、その活性化の点が枠の中心
    /// (座標タップ・XCUITest が押す点)と違った(ブリッジの事実 `TapHitAreaMiss.Kind.activationPoint` を写すだけ)。
    /// 典型は文字の部分しか押せない SwiftUI の `.plain` の Button(`.contentShape` 抜け)だが、**原因は推測しない**。
    /// 判定は変えない。**率が上がったら in-app では緑・XCUITest では赤になる操作が増えている**(MN-77)
    case inAppActivationPointOffCentre = "inapp-activation-point-off-centre"

    /// 出てきたばかりのダイアログ・シートの中の要素を本物の指と同じ経路(XCUITest)で押す前に、表示の切り替えが終わる
    /// 長さだけ待った(`PresentedOverlayTapWait`。React Native だけ)。判定は変えない。数えて払った回数を見る口
    case waitedForPresentedOverlay = "waited-for-presented-overlay"

    /// アプリの領域が一色なのに木は文字の要素を報告している画面を検出し、デバイスの描画の状態として公表した
    /// (`DeviceScreenStateStore`・`RenderCollapse.Finding.blankAppArea`)。事実だけ。原因は推測しない
    case screenBlank = "screen-blank"
    /// 消した後に、撃つ前に値のあった別の入力欄が空になった(`TypedInputVerdict.otherInputCleared`)。焦点が動かなかった形か、連動して空になるアプリか、ツールには分からないので赤にしない
    case otherInputCleared = "other-input-cleared"
    /// 図形は描かれているが文字の要素が1つも描かれていない画面を検出し、デバイスの描画の状態として公表した
    /// (`RenderCollapse.Finding.noTextDrawn`)。事実だけ
    case screenTextless = "screen-textless"

    /// 枠なしの払いが1度も動かなかったので、木に1つだけある scrollable の中で払い直したところ動いた。
    /// 以降の探索はその容器の中で続けた。**立つのは払い直しが効いた回だけ**。率が上がったら既定の払いの始点が一覧に当たらない画面が多い
    case scrollRedirectedToContainer = "scroll-redirected-to-container"

    /// Flutter の置き換え入力の後、OCR で画面の欄を読んだが打った文字列が描かれていなかった(木の value は打った文字列のまま = 欄が捨てた入力の疑い)。
    /// OCR の段がオンのときだけ・数字系の名前の欄だけ。**判定は変えない(警告)**。原因は推測しない
    case typedTextNotDrawn = "typed-text-not-drawn"
    /// Android の Flutter の欄へ打ったが、描画の確かめ(OCR)が使えない(OCR の段がオフ・非対応の macOS)ので、
    /// 欄に文字が描かれたかを判定しなかった(木の value は打った文字列のままでも欄が捨てている形がある)。事実だけ
    case typedTextDrawnNotChecked = "typed-text-drawn-not-checked"

    /// 文字の子を持たない行(iOS のセル)のラベルの文字が、枠の中に読めなかった(テキストの可視性検証が見えていないと判定した)。
    /// **判定は変えない(警告。赤にしない)**。ボタンは対象外
    case rowLabelNotRead = "row-label-not-read"

    /// 失敗したステップの直前の触る操作が、対象の中心に覆いが重なった疑いのまま撃たれていた(木の順の覆い・別の層の覆いを照会で
    /// 確かめられなかった・in-app の当たり判定のずれ)と名指した(`StepExecutor.tapDiagnosisHint`)。**立つのは失敗したステップだけ**
    /// (緑の run では黙る)。重なりは画面の大きさで変わるので、直すのは出たデバイスを見た利用者(文言が直し方を言う)。判定は変えない
    case coveredTouchBeforeFailure = "covered-touch-before-failure"

    /// 覆いの名指し(「covered by …」「in front」等)を出す出口で、相手を名指さなかった(`OccluderNaming`)。Android の Flutter は
    /// z が木の順で塗り順ではないので、同じウィンドウの中の「手前」を根拠にしない(DR-230)。判定・撃ち方は変えない。事実だけ
    case occluderNamingSuppressed = "occluder-naming-suppressed"

    /// 名指しを抑える組(`OccluderNaming`)を、アプリの VM サービスの塗り順(DR-235)で名指した・覆いの疑いから外した(同じ段落の折り返した片も)。
    /// 判定は変えない。撃つ前の断り(DR-262)は答えに従う
    case occluderOrderFromSemantics = "occluder-order-from-semantics"

    /// 名指しを抑える組で塗り順(DR-235)を聞いたが答えが無かった(release のビルド・旧ブリッジ・VM サービスが見つからない・木が撮り直された)。
    /// DR-230 の挙動のまま。理由は足跡 `semantics-order` の `reason`。**率を見る注記**(debug のビルドで立ち続けるなら経路が効いていない)
    case semanticsOrderUnavailable = "semantics-order-unavailable"

    /// dry-run で `type` の文字が空だった(DR-211)。デバイスを使わない dry-run では画面から読んだ値と run メモ(beforeRun が走らない)が
    /// 空になるので断らずに通し、事実を残す。デバイスでの実行は replace 無しの空の入力を今までどおり断る
    case dryRunEmptyText = "dry-run-empty-text"

    /// dry-run で文字の検証の期待値が空だった(DR-211)。dry-run は検証を実際の値と比べないので、空の期待値でも緑になったことを残す
    case dryRunEmptyExpected = "dry-run-empty-expected"

    /// dry-run で値の検証(`thisIs` 等)が一致しなかった。dry-run は画面の値・run メモが空なので比べた結果で赤にしない(DR-211)が、
    /// 注記なしの ✅ だと run メモのキーの綴り誤りや `thisIsNotEmpty()` のガードまで「確かめた」に見える
    case dryRunNotCompared = "dry-run-not-compared"


    /// 否定・空判定の text 系(textIsNot・textIsEmpty 等)が、ラベルが無く値を持つ要素で通った = 中身は比べていない。
    /// 合否は変えない(**新しい検知なので警告から**)。値は文言に入れない(secure の欄も通る)
    case textAssertIgnoredValue = "text-assert-ignored-value"

    /// 画像判定の絵を XCUITest で撮れず、in-app の絵で判定した(キーボード・システムアラートは写らない)。合否は変えない
    case judgmentCaptureFellBack = "judgment-capture-fell-back"

    /// `.openURLSessionNotRestored` を示す `AppDriver.lastActionNote` の先頭。BridgeClient が組み、DSL の openURL が判別する(1箇所で共有)
    public static let openURLSessionNotRestoredPrefix = "the session could not be pointed back at "

    /// 人間向けの文言(FTRuntime がステップ説明へ括弧書きで付ける)
    public var text: String {
        switch self {
        case .openURLSessionNotRestored:
            return "after checking for the open-URL confirmation, the session could not be pointed back at the app under test —"
                + " it may still be on SpringBoard, so the next steps through XCUITest may not reach the app"
        case .coveredTouchBeforeFailure:
            return "a touch before this failure was fired while something overlapped its target's centre on this device"
        case .ocrBudgetExhausted: return "the OCR shortcut ran out of budget (asked FM instead)"
        case .ocrShortcutNotReady: return "the OCR shortcut was skipped: the OCR model was not ready yet (asked FM instead)"
        case .ocrShortcutBusy: return "the OCR shortcut was skipped: an earlier OCR read was still running past its budget (asked FM instead)"
        case .ocrCompileWaited: return "the OCR shortcut waited for the OCR model to finish compiling before using it"
        case .ocrCompileCapped: return "the wait for the OCR model to finish compiling ran out (asked FM instead)"
        case .checkStateClassified: return "the check state was judged by CheckStateClassifier from the element's image"
        case .holdEndedBeforeBlock:
            return "the hold's block ran longer than holdSeconds, so the finger was already up for"
                + " the rest of it"
        case .checkStateDisagreed:
            return "accessibility and CheckStateClassifier kept disagreeing after retaking the screenshot"
        case .checkStateClassifierFailed:
            return "CheckStateClassifier could not be trained or loaded, or its answer could not be trusted,"
                + " so the check state came from accessibility only"
        case .visionClassifierUnavailable:
            return "an image classifier has sample images but could not be trained or loaded"
                + " (the reason is in the end-of-scenario warning)"
        case .settledBeforeGesture:
            return "the screen was still moving before the gesture, so the gesture waited for it to settle"
        case .swipeStartMovedOffPicker:
            return "the swipe would have started on a picker wheel (which turns the wheel instead of scrolling),"
                + " so it was started beside the wheel at the same height"
        case .swipeStartedOnPicker:
            return "the swipe started on a picker wheel because no spot beside the wheels was free at that height;"
                + " it may have turned the wheel instead of scrolling"
        case .staleRefAtTap:
            return "the element had already moved from where the last snapshot saw it when the tap was sent"
                + " (measured with FT_STALE_TAP_PROBE; the tap was sent anyway)"
        case .staleRefRetried:
            return "the bridge refused the action without performing it because the element had moved,"
                + " so the target was resolved again from a fresh tree"
        case .clippedOutRetried:
            return "the bridge refused the action without performing it because the point to touch was cut off by a container"
                + " that clips the element, so the target was resolved again from a fresh tree"
        case .edgeProbedGently:
            return "the edge was confirmed with short slow drags instead of full swipes, so a pull-to-refresh at the edge"
                + " was not triggered"
        case .interruptDismissBlockedByAlert:
            return "a system alert came up just before the irregularHandler dismissal tap, so the bridge refused it without"
                + " delivering it; the dismissal was retried after the alert was handled"
        case .systemAlertRetried:
            return "a system alert came up just before the action, so the bridge refused it without delivering it;"
                + " the alert was closed by iosAlertHandler and the action was sent again"
        case .settledAfterLaunch:
            return "the screen was still laying out after the launch, so the target was resolved again once it settled"
        case .visionAnomalyRetried:
            return "Vision returned untrustworthy image feature prints, so the image search waited and ran again"
        case .visionHelperRescued:
            return "Vision returned untrustworthy image feature prints, so the image search was redone with"
                + " the prints computed by the long-lived Vision helper process"
        case .visionHelperUnavailable:
            return "Vision returned untrustworthy image feature prints and the Vision helper process could not"
                + " help, so the image search waited and ran again"
        case .settleCapped: return "the screen did not settle (poll limit)"
        case .settleNotReached: return "waitForSettle gave up: the screen did not settle within the wait limit (throwsException: false)"
        case .heldValue: return "from the grabbed value"
        case .scrollFrameMissing: return "the scrollFrame did not resolve, so the search stopped early"
        case .sheetCollapsed: return "the list stopped moving inside a partially open sheet"
        case .staleScreenshot: return "the occlusion-guard screenshot looked stale, so the check was skipped"
        case .staleFrameTextVisible:
            return "the screenshot looked stale (the tree changed but the image did not), but the expected text was already drawn in it, so it was treated as current"
        case .blankScreenshot:
            return "the screenshot was black apart from the system bars, so the visual check was skipped"
        case .screenshotUnreadable:
            return "a screenshot for the visual check could not be read as an image (empty or cut off), so nothing was judged on it"
        case .a11yFrameRestored:
            return "the element's accessibility frame was cut short where a half-hidden row of the list below reports"
                + " touch bounds above the list's top edge, so the visual check cropped up to that edge instead"
        case .webViewCaptureBlank:
            return "the text sits in a WebView and nothing covers it in the tree, but its area of the screenshot was a single colour (the capture missed the WebView layer), so the visual check was skipped"
        case .blankScreenshotRetaken:
            return "the app area of the screenshot for the image search was a single colour, so it waited and took it again"
        case .truncatedDuringSearch:
            return "the tree hit the element limit during the search, so the target may have been dropped from it"
        case .webViewNotRendered:
            return "the delegated WebView had published no content when this was judged, so an absence here is not evidence"
        case .staleDuplicateRegion:
            return "the tree listed this element's row twice (a horizontally-scrolled region left"
                + " both copies behind), so this may have hit the copy that is no longer drawn"
        case .webViewUnread:
            return "the WebView contents could not be read, so this tree does not represent the page"
        case .treeUnderreported:
            return "the tree did not appear to cover the whole screen when this was judged, so an"
                + " absence here is not evidence"
        case .backIneffective: return BackEffect.note(advice: BackEffect.dslAdvice)
        case .absenceBehindModal, .absenceBehindFlutterDialog:
            return "a dialog or window in front of the screen keeps what is behind it out of the tree, so this absence may only mean"
                + " the element is behind it; close the dialog first to check what is behind it"
        case .tapTargetDrawnOver:
            return "where the target's frame is, the screen shows another element's text and not the target's own,"
                + " so the touch at its centre may have landed on that element"
        case .coverReadBudgetExhausted:
            return "whether an overlapping element is drawn in front was not checked: the OCR read ran out of its time budget"
        case .frontPressableNotRefused:
            return "the app reports a pressable element is drawn in front of the center of the target, so the touch may have hit it instead"
        case .coveredByFrontElementFromSemantics:
            return "the element is in the tree, but another element that overlaps its centre is drawn in front of it (as the app's"
                + " Dart VM service reports), so it may not be visible to a person"
        case .coveredByFrontElementReadOnScreen:
            return "the element is in the tree, but the text drawn where it is belongs to another element that overlaps it"
                + " (its own text was not read there), so that element is drawn in front of it and it may not be visible to a person"
        case .coveredByFrontElement:
            return "the element is in the tree but an element drawn in front of it covers it (a tap on it would be refused),"
                + " so it may not be visible to a person"
        case .appIconLaunchedWithBridge:
            return "the app was not running, so after finding its icon this launched the app with the in-app bridge"
                + " instead of tapping the icon — an app started from its icon has no in-app bridge in inapp-boost mode"
        case .absenceCheckedOnAnotherApp:
            return "this absence check read a screen whose foreground app is not the app under test — it says nothing about the"
                + " app under test; bring that app back first if it was the one meant"
        case .appAliveInAppBridgeSilent:
            return "the app's process was still alive, but the in-app bridge inside it did not answer"
        case .absenceOnStoppedApp:
            return "the app under test was stopped by this scenario and has not been started since, so it shows no screen and the"
                + " absence holds without reading one"
        case .openURLSentWithoutPackage:
            return "the app under test has no activity for this URL, so it was sent without a package and the system chose which app"
                + " opened it — it may not be the app under test"
        case .openedURLLandedOnAnotherApp:
            return "the app in front is not the app under test (the URL was sent without a package to another app), so this step read or"
                + " touched that app's screen — it says nothing about the app under test"
        case .coverOpenedBySwipe:
            return "after this swipe the screen shows a system cover (notification centre, control centre or app switcher) over the app,"
                + " so the swipe probably started at the screen edge and pulled it out — later steps and the end-of-scenario"
                + " orientation restore may be refused while it stays open; start the swipe away from the edge"
        case .ordinalWithoutScope:
            return "this selector picks by position ([n]) without a container scope — on iOS the in-app tree (inapp-boost mode) and the"
                + " XCUITest tree (xcuitest mode, MCP) order elements differently, so the same [n] can be another element there;"
                + " prefer #id or a label, or count inside a container (#list >> .button[n])"
        case .backClosedKeyboard: return BackEffect.keyboardClosedNote
        case .backLeftApp:
            return "after back the foreground is no longer the app under test (back left the app — it may have been on the app's first screen)"
                + " — steps that read or touch the app do not reach it until it is in front again; bring it back with launchApp() or tapAppIcon() if the scenario continues"
        case .screenshotOmitsSecureKeyboard:
            return "the failure screenshot does not show the soft keyboard or the password text: the focused field is a secure"
                + " input, and the OS leaves both out of screenshots while it has focus (the element tree still reports the keyboard as shown)"
        case .backNoGesture:
            return "back did not swipe or press a back button: the app reports nothing to go back to on this screen,"
                + " so nothing was touched and the screen stays as it was — if the scenario meant to leave this screen, tap() its own control"
        case .backCrossedTappables:
            // 注記は1行(実行ログの注記の行は2行目を字下げしない)
            return "back swiped from the left edge across tappable elements (no height avoided them all), so it may have pressed one"
                + " — if this screen has no back gesture, check which screen the step ended on; if it has its own back or close control, tap() it"
        case .backClosedLayer: return BackEffect.layerClosedNote
        case .backStayedOnScreen:
            // 言い切らない: 識別子の組が同じでも、同じ種類の画面を積んだ遷移(詳細 → 詳細)では戻っている。「戻っていない・自前の
            // 戻るを押せ」と言うと、従った書き手が二重に戻った(29周目 iultra F1: E2EX-CMP の詳細 id=3 → id=2 で 6/6)
            return "back had no navigation back button to tap, so it swiped from the left edge, and the screen afterwards has the"
                + " same element ids as before — if it did not go back, the swipe may have reached the screen's own content."
                + " Check which screen it landed on"
        case .interruptionDismissed: return "dismissed a declared interruption during this step"
        case .waitedForEnabled:
            return "the target was still disabled, so the tap waited for it to become enabled"
        case .waitedForSystemUI:
            return "system UI was covering the app, so this waited for it to go away before acting"
        case .typeRetyped:
            return "a keystroke was dropped mid-string, so the text was cleared and retyped"
        case .replaceClearSkipRetyped:
            return "the field was read as empty so replace skipped clearing it, but it held other content after typing,"
                + " so it was cleared and the text was typed again (fastReplace: false always clears first)"
        case .replaceClearSkipExtraKept:
            return "after clearing the field and typing again it still held more than the typed text, so the extra content is"
                + " taken as added by the app (formatting) and the step passed"
        case .replaceClearSkipUnverified:
            return "the field was read as empty so replace skipped clearing it, but the field could not be read again after typing,"
                + " so it was not checked that nothing else was left in it (fastReplace: false always clears first)"
        case .typeRetypeAbandoned:
            return "the field still lost the same characters after they were typed again, so the value was accepted"
                + " as input the app transforms"
        case .typeWhitespaceAltered:
            return "the field holds different whitespace than the typed text (e.g. a space"
                + " became a full-width space); accepted — check the value with valueIs"
        case .typeReplacedPriorValue:
            return "the field held a value before this step, and it now reads back as only the typed text"
                + " (replaced, not appended); accepted — check the value with valueIs"
        case .swipeByRatioCapped:
            return "dxRatio/dyRatio beyond ±0.9 were capped to 0.9 (the ratio is relative to the target's"
                + " size); to move farther than the target, use swipeElementToElement or swipePointToPoint"
        case .typeReadbackUnchanged:
            return "the field's value did not reflect the input, but the typed text was seen in the"
                + " field on screen (OCR), so it was not sent again"
        case .otherFieldEmptied:
            return "another input field that held text before this step reads as empty after it — if the app does not clear"
                + " that field by itself, the text there was lost; check it"
        case .typeTargetLeftTree:
            return TypeReadback.targetLeftTreeNote
        case .typeCarriedToNextFields:
            return TypeReadback.carriedOnNote
        case .typeConsumedByApp:
            return "when read back right after typing, the field did not show the typed text, while the screen outside it changed —"
                + " taken as the app consuming the input (e.g. submitting a complete code or starting a search); not re-sent."
                + " Check the field's value if it matters"
        case .launchURLBeforeInteractiveUI:
            return "the URL was delivered before any tappable element appeared, so the app may not"
                + " have been listening yet"
        case .scrollMovedNothing:
            return "nothing on the screen moved after the swipe(s) — the list may already be at its end in this direction,"
                + " or the swipe started outside it (without scrollFrame: the swipe starts at a fixed share of the screen);"
                + " to swipe inside a specific list, pass scrollFrame:"
        case .modalGoneAfterScroll:
            return Self.modalGoneAfterScrollText(describing: "a modal")
        case .clearInputUnverified:
            return "no field in the tree reported focus, so whether the field was emptied could not be"
                + " read back — check the value with valueIs"
        case .clearResidualNotDrawn:
            return "the field's value still reads as before the clear, but OCR read nothing in the field on screen except"
                + " its placeholder and the text the tree shows inside it, so it was treated as cleared"
        case .typeFocusRecovered:
            return "the preceding tap did not put a field in focus, so the text went to the"
                + " field it resolved to"
        case .typeFocusNotReported:
            return "after this type (no selector), no element in the tree reported input focus, so where the text went could not be"
                + " confirmed — if the keyboard is up, the tree is empty or a WebView is on screen, the field may be hidden from the"
                + " tree (full-screen keyboard, WebView, hidden input); otherwise the text may have gone nowhere. Check the screen"
        case .scrolledOnOtherApp:
            return "the app in front after the swipes is not the one this scenario launched, so the swipes may have scrolled that app instead"
        case .actedOnOtherApp:
            return "the app in front was not the one this scenario launched, so this step may have acted on, or waited for, that app's"
                + " screen instead"
        case .refLessInputOnOtherApp:
            return "another app, the notification shade or the lock screen was in front, not the launched app, when this was sent without a selector,"
                + " so it may have gone to that app's focused field — pass the field's selector"
        case .systemAlertPresent:
            return "a system alert was in front of the app with no iosAlertHandler registered for it,"
                + " so the app behind it was operated anyway"
        case .selectorTextOnScreen:
            return "an element on the screen has a label spelled like this selector; the selector was read as a condition"
                + " (for example id=), not as text — write text=<the same string> to check the text"
        case .absenceReferenceMissing:
            return "the container (before >>) or the anchor of the relative selector was not on the last screen read, so the target would"
                + " not have been found even if it was visible — check the target without it, or check that the container or anchor exists first"
        case .landscapeWithoutRotate:
            return "the screen was in landscape and this scenario never rotated it — the rotation"
                + " came from outside this scenario (an ft_rotate or live-control rotation, or an earlier scenario)"
        case .systemAlertProbeFailed:
            return "the check for a system alert in front of the app failed, so the step went ahead"
                + " without knowing whether one was there"
        case .firstFramePending:
            return "the screen still looked like the launch storyboard (a uniform, undrawn frame),"
                + " so this waited once more before treating it as occlusion"
        case .firstFrameTimeout:
            return "the screen still looked like the launch storyboard after waiting once more,"
                + " so this failed as occlusion"
        case .webViewCookiesKept:
            return "WebView cookies may remain: on an iOS Simulator they are kept in a device-wide store shared with other"
                + " apps, which clearAppData does not clear (a signed-in web session can survive)"
        case .reinstalledToClearData:
            return "a physical device has no clearAppData, so the app was reinstalled instead —"
                + " permission grants are reset too, so the next launch can show system alerts"
        case .slowSnapshot:
            return "a single snapshot took longer than this step's wait budget"
        case .axHitOtherElementAtCentre:
            return "before touching, the app's accessibility hit test reported another element (outside the target and its ancestors and"
                + " descendants) at the target's centre, whose frame contains that point; this was only recorded and did not change the step"
        case .touchReachesTargetDespiteHitTest:
            return "XCUITest reported the target cannot be hit at its position, but the in-app hit test showed a touch there"
                + " reaches the target and none of the elements suspected to cover it, so it was touched"
        case .visualTextCheckUnsupported:
            return "no stage of the text visibility check could read the drawn text (\(OCRSupport.requirement), and the FM stage is off or unavailable),"
                + " so this passed without confirming the text is drawn (only geometry can fail it; a blank region passes too)"
        case .underSoftKeyboardNotChecked:
            return "the soft keyboard covers this element's centre and the text visibility check passed it without reading the text there,"
                + " so this passed on tree presence alone — hideKeyboard() and check again"
        case .visibilityGuardSkipped:
            return "the FM visibility check gave no verdict, so this passed on tree presence and"
                + " on-screen geometry alone"
        case .textPartiallyHidden: return "part of the text is hidden"
        case .textEllipsized: return "the text is truncated with an ellipsis"
        case .ocrReadWhatFMMissed: return "FM judged the text not visible but OCR read it, so it passed"
        case .fmReadWhatOCRMissed: return "OCR judged the text not visible but FM read it, so it passed"
        case .fmReaskedEmptyTranscript:
            return "FM first transcribed nothing on text that is drawn; asked once more on the same screenshot, it read the text"
        case .fmEmptyTranscriptOnInk:
            return "FM transcribed nothing although the element's area is not blank (the verdict was not changed)"
        case .healUnwritable:
            return "self-heal found a stand-in element but no selector picks it out uniquely on this"
                + " screen, so the fix was not written back — give the element a stable id"
        case .healFingerprintMatch:
            return "self-heal matched the previously-resolved element by its type and label" +
                " (locator fingerprint)"
        case .guardRetaken:
            return "the first occlusion check of a picture ran past this step's deadline,"
                + " so this waited once more and the retaken frame passed"
        case .xcuitestTreeUnread:
            return "could not consult the app's XCUITest tree (the foreground check did not answer or the tree could not be read)"
        case .foundInXCUITestTree:
            return "not in the in-app tree, but found in the app's XCUITest tree and checked visible there"
        case .occluderNamingSuppressed:
            return "an overlapping element was not named: on an Android Flutter app the tree order is not the paint order"
        case .occluderOrderFromSemantics:
            return "whether an overlapping element is drawn in front, or is only the wrapped rest of the same paragraph,"
                + " was read from the app's Dart VM service (debug or profile build)"
        case .semanticsOrderUnavailable:
            return "the app's Dart VM service did not tell which overlapping element is drawn in front, so it was not named"
        case .visibleOtherMatchSelected:
            return "the first match of the selector was not drawn on the screen, so a later match that is drawn was used"
        case .descriptionOnlyLabelNotChecked:
            return "the label comes only from the accessibility description, which is not drawn on the screen, so the drawn text was not checked"
        case .frameTooShortForTextNotChecked:
            return "the element's frame is too short to hold a line of text, so the drawn text was not checked and this passed on tree presence alone"
                + " — check the value through text the app shows elsewhere"
        case .edgeCutLabelNotChecked:
            return "the element touches the edge of its scroll container or of the screen, so part of it may be cut off; the drawn text was not checked"
                + " and this passed on tree presence alone — scroll it fully into view, or check text the app shows elsewhere"
        case .xcuitestTreeNoMatch:
            return "not in the in-app tree, and the app's XCUITest tree had no match either"
        case .xcuitestTreeUnverified:
            return "not in the in-app tree; the app's XCUITest tree had a match, but it could not be confirmed visible on the screen,"
                + " so it was not taken"
        case .absenceContradictedByXCUITestTree:
            return "the in-app tree shows nothing under the scope container, but the app's XCUITest tree has the element,"
                + " so it was not taken as gone"
        case .scopeResolvedViaXCUITestTree:
            return "the in-app tree shows nothing under the scope container, so the element was resolved in the app's XCUITest tree"
        case .scrollFrameResolvedViaXCUITestTree:
            return "the scrollFrame matched nothing in the in-app tree, so the swipe used its frame from the app's XCUITest tree"
        case .xcuitestTreeNotConsulted:
            return "not in the in-app tree; the app's XCUITest tree was not consulted (the text visibility check is off, or the"
                + " scenario has not launched the app, or left it — home, app switcher, another app's icon, terminate — and"
                + " has not launched it again)"
        case .countInScrollingList:
            return "counted inside a scrolling list whose content continues past its edge — how many are on the screen depends on"
                + " the screen size and orientation, so this count may differ on another device; count what does not depend on the"
                + " viewport (or scroll to each item and check it)"
        case .ordinalShiftedByScroll:
            return "the [n] in this selector was counted after scrolling: the list had moved, so the first match is no longer the one that was"
                + " first when the search started, and [n] points at a different element than it did there — point at the target by its label or #id"
        case .typedOverPreviousType:
            return "this replaced the text the previous type entered: input focus had not moved to another field in between"
                + " — if the text was meant for the next field, tap that field first or name it in type(\"<field>\", …)"
        case .relativeLeftTheList:
            return "the element this selector is relative to is in (or over) a list that can still scroll this way, but the match is outside that list"
                + " — if you meant the next row, name it (its label or #id), or scroll the list further first"
        case .actedViaXCUITestTree:
            return "not in the in-app tree, but found in the app's XCUITest tree, reported hittable there, and acted on through XCUITest"
        case .xcuitestTreeTap:
            return "not found by the scroll search in the in-app tree, but found once in the app's XCUITest tree, reported hittable there,"
                + " not covered in the in-app tree, and pressed at its centre through XCUITest"
        case .settleIgnoredCaret:
            return "the only thing still changing was the blinking cursor of the focused input field,"
                + " so the screen was treated as still"
        case .settledAfterKeyboard:
            return "the preceding type shifted the on-screen layout (keyboard), so this waited for"
                + " it to settle before resolving the target"
        case .keyboardNotShownAfterType:
            return "the soft keyboard did not appear within the wait after the preceding type, so this"
                + " resolved the target without it"
        case .keyboardNotShownAfterTap:
            return "the soft keyboard did not appear within the wait after the preceding tap into a text field, so this"
                + " resolved the target without it"
        case .keyboardAppearedLate:
            return "the soft keyboard appeared only after the wait following the preceding type had"
                + " given up, so the target may have been resolved before the layout moved"
        case .launchActivatedBeforeForeground:
            return "the test runner did not see the app in the foreground after launching it, so it was"
                + " asked to activate it anyway (which can make the runner relaunch the app)"
        case .launchRetriedAfterUnconfirmedProcess:
            return "devicectl could not determine the launched process (CoreDeviceError 10004); the app was not running"
                + " and left no crash report, so it was launched once more with simctl"
        case .inAppTapOutsideHitArea:
            return "in-app operated the element directly, but a real touch at the centre of its frame"
                + " lands on another view"
        case .realTouchAfterInAppHitMiss:
            return "in-app's hit test found that a real touch at the centre of its frame lands on another view,"
                + " so the tap was sent as a real touch through XCUITest — the result is what a person's tap there does"
        case .inAppActivationPointOffCentre:
            return "in-app activated the element at its activation point, which is not the centre of its"
                + " frame that a coordinate tap presses"
        case .otherInputCleared:
            return "another input field was emptied too (input focus may not have moved to the target)"
        case .screenBlank:
            return "the app's area of the screenshot was a single colour although the tree reports text there"
        case .screenTextless:
            return "none of the text elements the tree reports was drawn in the screenshot"
        case .waitedForPresentedOverlay:
            return "waited for the just-presented dialog or sheet to finish appearing before tapping"
                + " (a tap during the transition is dropped)"
        case .memoKeyNotFound:
            return "nothing was written under this key in this test (the memo lives inside one test)"
        case .dryRunEmptyText:
            return "the text is empty in this dry-run (values read from the screen or the run memo are empty when no device runs);"
                + " a device run refuses typing an empty text with replace: false"
        case .dryRunEmptyExpected:
            return "the expected value is empty in this dry-run (values read from the screen or the run memo are empty when no device runs);"
                + " a dry-run does not compare it with the screen"
        case .dryRunNotCompared:
            return "this comparison does not hold in this dry-run, but a dry-run does not judge it (values read from the screen or"
                + " the run memo are empty when no device runs, and beforeRun() does not run); a device run compares it"
        case .runMemoKeyNotFound:
            return "nothing was written under this key in the run memo as it was when this scenario started"
        case .unchangedTapBeforeFailure:
            return "a tap before this failure did not change the app's tree at all"
        case .rowLabelNotRead:
            return "the row's label text could not be read inside its frame (the row has no text child in the tree, so it was read by OCR)"
        case .typedTextNotDrawn:
            return "OCR did not find the typed text drawn in the field although the tree reports it as the value"
                + " (the field may have discarded the input)"
        case .typedTextDrawnNotChecked:
            return "the screen was not read to check that the typed text is drawn in the field (OCR is off or unsupported);"
                + " this Flutter field may report the typed text in the tree even when it discarded the input"
        case .scrollRedirectedToContainer:
            return "the default swipe was not moving the list, so the search swiped inside the only scroll area on screen that moves along the search's axis instead"
        case .textAssertIgnoredValue:
            return "the element has no label, so the text assertion did not look at what it holds (it has a value)"
                + " — use the value assertions (valueIsNot, valueIsEmpty, etc.) to check it"
        case .judgmentCaptureFellBack:
            return "the XCUITest screenshot for this visual check failed, so it was judged on the in-app screenshot,"
                + " which does not show the keyboard or system alerts"
        case .actedOutsideContainer:
            return "the element was still reported outside its scroll container when this acted on it,"
                + " so the interaction may have landed elsewhere"
        }
    }
}

extension StepNote {
    /// `modalGoneAfterScroll` の文。`describing` は `FrontModalWatch.Cover.describe`
    public static func modalGoneAfterScrollText(describing: String) -> String {
        "\(describing) was in front before the scroll and was gone after it — a swipe outside a dialog's content or on a sheet's dimmed"
            + " background can dismiss it, so later steps act on what was behind it. If the scroll was meant for a list inside it,"
            + " name that list with scrollFrame:"
    }

    /// `scrollMovedNothing` の、`scrollFrame:` を書いた送りの文(「scrollFrame: を渡せ」と言わない)
    public static let scrollMovedNothingInWrittenFrameText =
        "nothing on the screen moved after the swipe(s) — the list may already be at its end in this direction"

    /// 書いた scrollFrame が一覧でない要素(行・入力欄)で、画面のどこも変わらなかったとき。「端かも」と言わない
    public static let scrollMovedNothingInNonScrollerFrameText =
        "nothing on the screen moved after the swipe(s) — the scrollFrame is not a scroll container (it does not scroll and holds"
            + " no scrolling list), so there was no list to move; name the list itself, or use a drag gesture for a swipe on that element"

    /// 払った枠が半開きのシートの形のとき(`SheetGeometry.halfOpenSheetGrabber`)。端の可能性ではなく、シートを広げる手を言う(形からの推定なので断定しない)
    public static func scrollMovedNothingInHalfOpenSheetText(grabber: ElementInfo) -> String {
        "nothing inside the scrollFrame moved — it looks like a half-open sheet (judged from its shape), and such a sheet"
            + " often keeps its content still until it is expanded and falls back after a swipe this short; try dragging its grabber"
            + " \(TapTargetGeometry.describe(grabber)) up to the top first"
    }
}
