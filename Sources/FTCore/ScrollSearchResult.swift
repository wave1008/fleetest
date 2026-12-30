// ScrollSearchResult.swift
// スクロール探索(`StepExecutor.runScrollSearch` 系)の結果。判定の型(`ScrollSearchVerdict` 等)が読むので実行機の外に置く

import Foundation

struct ScrollSearchResult {
    var found: Bool
    /// 解決に使ったフォールバック節(プライマリで解決したら nil)
    var fallback: FlowLocator?
    /// 1回でも XCUITest 経由で swipe したか(記録の注記に載せる)
    let viaXCUITest: Bool
    /// スクロールヒントで置き換えた長距離ドラッグの回数(記録の注記に載せる)
    let hintJumps: Int
    /// 探索終端の静止待ちが**収束せずに打ち切られた**。黙って返すと「動いている画面で
    /// 掴んだ座標」を後段がタップすることになり、失敗は沈黙(誤った成功)として現れる
    var settleCapped: Bool = false
    /// 実際に撃ったスワイプ数(見つからなかったときの理由文に使う)
    var swipes: Int = 0
    /// **もう動かないので上限より手前で打ち切った**。上限まで振り続けても結果は変わらないため
    var stoppedUnmoving: Bool = false
    var stoppedAtDeclaredTop = false  // 払わずに止めた(`searchStartsAtDeclaredTop`)= 文言は「動かなかった」と言わない
    /// 探索中に木が**一度でも変わったか**。`stoppedUnmoving` の2形(true = 末尾に着いた / false = 1度も動いていない =
    /// 指が容器の外・上に重なったモーダル・スクロールしない画面)を分ける。無いと「stopped early」としか言えず maxSwipes の引き上げを誘う
    var contentEverMoved: Bool = false
    /// 探索の記録(`[search: …]` の「moved N of M」)が測った、どれかの要素のいちばん大きな移動量(単位は木と同じ。0 = 動いたと測った回が無い)。
    /// 探索が読む中身(`searchSignature`)は動いていないのに記録だけ動きを言う回があり、失敗文が「何も動かなかった」と
    /// 言い切ると同じ文の中で矛盾するので、文言がこの値で言い分けを変える
    var measuredShiftWhileUnmoving: Double = 0
    /// 上限の本数を使い切るまで中身が動いていた(= 端に着いていない)。`stoppedUnmoving` が偽の失敗文で
    /// 「上限を上げれば届くかもしれない」と言うための印(上げても無駄と言う枝と取り違えない)
    var exhaustedWhileMoving: Bool = false
    /// 本数を使い切ったとき、対象が木に居て一覧の枠の外のままだった(対象の枠・一覧の見えている枠)。`exhaustedWhileMoving` と一緒に立てる
    var targetLeftOutsideArea: (target: FTRect, area: FTRect)?
    /// 本数を使い切った回に、送っていた Web ページ自身が「もうこの向きへ送れない」と答えた(中身 = まだ送れる、ページの中の枠の指し方)。
    /// `exhaustedWhileMoving` とは同時に立てない(端に着いている)。失敗文だけが使う
    var endedPageInnerAreas: [String]?
    /// 本数を使い切る間際に、キーボードが縦の一覧の下端を押さえていて閉じられなかった(一覧の高さ・試したこと)。
    /// 「still moving」の失敗文に添える(押さえられた一覧では maxSwipes を上げても払いは短いまま)
    var keyboardHeldAreaNotClosed: (extent: Double, tried: String)?
    /// 1度も動かずキーボードを閉じて探し直そうとしたが、副作用の無い手段で閉じられなかった(試したこと)。失敗文が事実を言う(キーボードの対処の行で scrollFrame を勧めない)
    var keyboardRescueNotClosed: String?
    /// 探索の途中でキーボードを閉じて本数を数え直した(払った本数が maxSwipes を超える理由)
    var keyboardClosedAndRecounted = false
    /// 前の読みと共通なのが動かない要素だけ(か共通の要素なし)で中身が入れ替わった回があった = 読み飛ばしがありうる(吸着するページャの1ページ送りも同じ形)
    var contentSkipped: Bool = false
    /// 文字で探す探索が飛び越した行のうち、木に居たのに文字を一度も読めなかった行の id(`PassedTextlessRows`)
    var passedTextlessRows: [String] = []
    /// 文字で探す探索が一覧の窓の中で見た行の id(`PassedTextlessRows.seenInWindow`)。動かなくなって止まった回だけ入る
    var readRowIDs: Set<String> = []
    /// 飛び越しを見た後に払っていた一覧(枠は払いに使った値)。nil = 決まらず画面全体のまま払った・読み直しの途中で同じ一覧と言えなくなった
    var passedRowsArea: ElementInfo?
    /// 枠なしの探索の終わりの、払う軸に動かせる容器の数(`sameAxisAreaCount`。名指しの探索は 0)・送った容器の枠・軸に合う候補のセレクタ
    var sameAxisAreas: Int = 0
    var sweptArea: FTRect? = nil
    var sameAxisCandidates: [String] = []
    /// 探索の途中で画面の大きさが変わった(回転)。端とも「動かなかった」とも言わず、向きが変わったと言う
    var screenResized: Bool = false
    /// 逆走査(slowDrag 最大 `reverseSweepBudget` 本・`swipes` に数えない)を**1本以上撃てた**か(`reverseSweepDragsSent`。見つけた回は found が真なので
    /// 文言は読まない)。失敗文が「after N scroll(s)」と言うだけだと、直後に反対向きへ遅いドラッグが走り画面が
    /// 動いたこと・所要時間の大半がそれであることが読み手に見えない
    var reverseSweepRan: Bool = false
    /// 逆走査の門は開いていたが、前向きの読みが通り過ぎていないと言えたので撃たなかった(DR-337。`ScrollRecoveryGeometry.reverseSweepWarranted`)。
    /// 失敗文は「戻して探していない」と言い、戻したときだけ現れる物は逆向きの探索を書くよう案内する
    var reverseSweepWithheldNoOvershoot: Bool = false
    /// 実際に撃った逆走査のドラッグ本数(`reverseSweepDragsSent`)。失敗文は上限でなくこの数を言う
    /// (最初の slowDrag が撃てずに打ち切る回があり、上限を言うと探索の範囲を実際より広く読ませる)
    var reverseSweepDrags: Int = 0
    /// 逆走査のドラッグで中身が1度も変わらなかった(吸着するページャは半ページのドラッグで元へ戻る)。失敗文は「始めた位置まで探した」と言わない
    var reverseSweepMovedNothing: Bool = false
    /// 逆走査が始めた位置(か反対の端)まで戻ったと言えて終わったか。false = 本数の上限で止まった。失敗文が「back to where the search started」と言う条件
    var reverseSweepReachedStart: Bool = false
    /// 端まで来ても見つからず、**逆向きの細刻みで拾い直した**回数(0 か 1。注記に載せる)
    var reverseSweeps: Int = 0
    /// 逆走査で見つけた対象が、前向きの読みには一度も居なかった(読みの間に通り過ぎたか、逆向きの送りで現れる形 = 隠れるバーか、言い切れない)
    var targetNeverSeenForward = false
    /// 探索の払いの指の向き(`step.direction`)。`targetNeverSeenForward` の注記が名指す逆の `scroll:` は、探索の `scroll:` の逆 = この指の向きの名前(指が上 = `scroll: .down` で探す → 逆は `scroll: .up`)。nil = 既定の探索(指が上)
    var searchFinger: FTSwipeDirection?
    /// 拾い直しに使った容器を**そのまま書けるセレクタ**にしたもの(nil = 名指しできない)。
    /// 注記で `scrollFrame:` を勧めるときに実物の名前を出すために持つ
    var suggestedScrollFrame: String?
    /// `step.scrollFrame` が明示されているのに、探索開始時点(または探索中)の snapshot で
    /// 1件も解決できず、**スワイプを1本も送らずに**打ち切った。全画面スワイプへ黙って
    /// 退化すると画面上の別の物(カードのボタン等)を発火させ得るための fail-fast
    var scrollFrameMissing: Bool = false
    /// `stoppedUnmoving` の時点で、明示 scrollFrame が画面高の80%未満しかない(半開シート等)。
    /// シート展開ヒント(scrollNotFoundMessage)を**全画面リストの末尾到達**にまで出さないためのゲート
    var containerIsPartialHeight: Bool = false
    /// 探索の**どこか1周でも**木が要素上限で打ち切られていた件数の最大。
    ///
    /// **最終木だけを見ても分からない**(ブラウザ監査): 目的の行が画面に
    /// 入っていた周回では打ち切られていても、探索が通り過ぎた先の最終画面は上限に
    /// 当たらないことがある。そのとき失敗文は「見つからない」としか言わず、
    /// **実在する行を探し続ける**。最終木だけで判定していたため、実測の2回のうち
    /// 1回はこの警告が出ないままだった
    var maxTruncatedDuringSearch: Int = 0
    /// `stoppedUnmoving` 判定時点の実効キーボード矩形(chrome 込み。`KeyboardOcclusion`)。
    /// nil = キーボード非表示。**`!contentEverMoved` のときだけ**
    /// scrollNotFoundMessage が読む ——
    /// ソフトキーボードの上でスワイプすると始点がキー面に乗って「1度も動かなかった」に
    /// 見えるため(ScrollGeometry.viewport 参照)、その主因を名指しする
    var keyboardFrame: FTRect? = nil
    /// 探索が最後に読んだ木の覆いの申告の名指し(`coverReportHint`)。失敗文が待ち・逆向きの案内の代わりに言う
    var coverHint: String? = nil
    /// 最後に読んだ木でのスコープの理由(`scopeReasonHint`)。空でなければ失敗文はこれだけを言う(送り・待ち・scrollFrame: の案内は
    /// 従っても直らない。58周目 im4 F3: 中身の無い容器へのスコープ付き tap を withScrollRight の中で撃つと「withScrollRight で包め」と循環した)
    var scopeHint = ""
    /// `scrollFrame` 未指定で全画面探索したときだけ埋める —— 探索方向に合う
    /// (縦横比から推定)、書けるセレクタを持つスクロール容器が木にあったら、その名前。
    /// found の成否に関わらず埋まりうる(失敗文が「scrollFrame: を検討しろ」と
    /// 具体名で言うための材料。`suggestedScrollFrame` とは別 —— あちらは reverseSweeps が
    /// 実際に拾い直した容器、こちらは探索を試す前から木にあった宣言候補)
    var directionMatchedScrollFrameCandidate: String?
    /// 明示 scrollFrame の容器が**探索の軸と違う軸にしか動かない**(横の一覧を縦に払った等)と木から言える。
    /// `stoppedUnmoving` の文が縦の逆向きを勧める誤誘導を避けるためだけに持つ(`scrollFrameRunsOtherAxis`)
    var scrollFrameOtherAxis: Bool = false
    /// 「動かなくなった」と判定した時点で、**探索の対象のアプリが前面に居なかった**ときの前面の名前
    /// (iOS で前面を答えられないドライバでは "another app")。nil = 前面に居た・確かめられなかった。
    /// 木が変わらない理由が「端」ではなく「前面を奪われた」だったのに、失敗文が端と言い切っていた
    var appLeftForeground: String? = nil
    /// 探索の途中の周回で、木の持ち主(`sessionBundleID`)が探索の基準のアプリから**別のものに変わっていた**とき、最初に見えた持ち主と周回番号。
    /// 打ち切りの時点では戻っていても「途中で奪われて戻った」形が端と読まれるのを避けるため、事実として失敗文と注記に添える(判定は変えない。
    /// 既に撮った木を見るだけで照会は足さない)
    var ownerChangedDuringSearch: (bundleID: String, round: Int)? = nil
    /// 探索の**始点の木**が、起こしたアプリでなく別のアプリのもの(`startedOnOtherApp`)だったときの、その持ち主と起こしたアプリ。
    /// 途中で替わったのではなく始めからだった、という事実を失敗文に添える(判定は変えない)。始点がこれなら逆走査は撃たない
    var startedOnOtherApp: (owner: String, launched: String)? = nil
    /// 見つけた要素(found のときだけ)。scrollTo が「掴んだ要素」として返す
    /// (無いと DSL の `scrollTo` が lastElement を空で上書きしていた)
    var element: ElementInfo? = nil
    /// 起こしたアプリのプロセスが居ないのに木が別アプリのものだった(`AppProcessGone`)の断り文、または始点の木が別アプリのもので送らず断った文(`startedOnOtherAppRefusal`)。始点の木なら探索せずに断った
    /// (`message`)、途中の回なら送りを止めた(`messageAfterSearch` = 送った数を言う)
    var appGone: String? = nil
    /// 断った理由(素のラベルが無く同じ文字の id が在る = `idWrittenAsLabelRefusal` / モーダルの関所 / 送りでモーダルが閉じた = `modalClosedBySearchResult`)。
    /// `modalStopped` = 後の2つ(対象の有無を確かめていない = `searchStoppedWithoutLooking`。notExist・select の空要素を緑にしない)
    var immediateRefusal: String? = nil, modalStopped = false
    /// 探索の「キーボードを閉じるタップ」の後にキーボードの上の要素が消えた = 画面が変わったので止めた(`immediateRefusal` が文)。
    /// 対象の有無を確かめていない扱い(`searchStoppedWithoutLooking`)。`modalStopped` にしない = 呼び手(tap)は XCUITest の木の救済より前に断りを返す(押さない。救済へ進むのは `modalStopped` の回だけ)
    var keyboardCloseChangedScreen = false
    /// `swipeClosedCover` = 払いの後に対象の手前の物が消えて対象が現れた(`ScrollSearchVerdict.coverClosedBySwipe`)= 押さずに止めた /
    /// `stoppedBehindSheet` = 関所を外した探索が払い以外の手を要して止めた(`liftedNoPathRefusal`)。扱いはどちらも `keyboardCloseChangedScreen` と同じ
    var swipeClosedCover = false, stoppedBehindSheet = false, refusedOtherAxis = false, clipRecoveryChangedScreen = false  // refusedOtherAxis = `declaredOtherAxisStop`(何も撃たずに断った)・clipRecoveryChangedScreen = `clipRecoveryChangedScreenStop`(扱いは同じ)
    /// 枠なしの横の払いの後に画面ごと入れ替わったので止めた(`swipeChangedScreenStop`)。扱いは `keyboardCloseChangedScreen` と同じ
    var swipeChangedScreen = false
    /// Web の頁の上端の申告が古いと分かって払わずに止めた(`staleDeclaredTopStop`)。扱いは `keyboardCloseChangedScreen` と同じ
    var staleDeclaredTop = false
    /// Web のページの中に動く枠があるのに、払う枠を決められない・払えないまま終わった(`WebPageLane.heldByAreas`)。扱いは `keyboardCloseChangedScreen` と同じ
    var pageAreasHeld = false
    /// 見切れの寄せを撃ったのに、見つけた対象が容器の縁をはみ出したままだった事実(found のときだけ。注記と、続く触る操作の失敗文が言う)
    var clipRecoveryUnresolved: String? = nil
    /// `scrollFrameMissing` のとき、同じ id の別の型の要素があれば書き方の案内(`scrollFrameTypeAdvice`)
    var scrollFrameTypeAdvice: String? = nil
    /// `scrollFrameMissing` の横の探索で、画面に縦に送れる外の容器があれば(`ScrollGeometry.outerList`)
    var scrollFrameOuterList: ScrollGeometry.OuterList? = nil
    /// 探索の向きが縦か(`ScrollSearchVerdict.sheetCollapsed` の入力。シートは縦の概念)
    var searchedVertically = true
    /// 払いの始点が全面の押せる幕の上だった(`ScrollSearchVerdict.scrimStartName`)ときのその名指し。失敗文が「端に着いた」と言わない
    var startedOnScrim: String? = nil, scrimStillOnScreen = false, scrimStartTreeHasList = true  // 2つ目 = 止めた時点の木にも全面の押せる要素が居る(閉じていない)/ 3つ目 = 探索の始めの木に送れる一覧があった
    /// 払う前に「その向きへまだ送れる」と申告していて、一度も送られなかった一覧の名指し(`SwipeSkippedLists`)。空でなければ端に着いたと言わない
    var listsNeverScrolled: [String] = []
    var unsentFrontList: UnsentFrontList?  // 後ろの一覧だけを払って本数を使い切った回の、手前の一覧
    var targetShelf: String?  // 探索中の木で対象を窓の外に持っていた横の棚(`scrollSearchTargetShelf`)。あれば失敗文はその棚だけを名指す
    var horizontalShelves: [String] = []  // 縦の探索の終わりの木に居る横の棚(`horizontalOverflowingShelves`)。失敗文が横へ送る形を添える
    /// 横の探索の終わりの木に、中身が縁をはみ出す縦の一覧があるか(`overflowingVerticalList`)と、書けるセレクタ。失敗文が縦へ送る形を添える
    var verticalListOverflows = false
    var verticalListSelector: String?
    /// 最後の読みで、書いた scrollFrame の外にだけ一致する要素が画面に見えていた(名指し)。枠の中の行とは数えない(`matchInsideScrollFrame`)が、
    /// 固定の表示を枠の中で探している書き方がほとんどなので、失敗文がその事実を言う
    var seenOutsideScrollFrame: String?
}
