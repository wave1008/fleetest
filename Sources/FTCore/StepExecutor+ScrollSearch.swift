// StepExecutor+ScrollSearch.swift
// スクロール探索(runScrollSearch とその注記・ジャンプ計算)。本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {
    /// 主の木が見切れた行の枠を見えている部分へ詰めて出すか(`flushClipEstimate` の門)。**根拠があるのは Flutter の in-app の木だけ**
    /// (InAppSnapshot の `rescaleBelow` = Flutter の縮んだ AX 矩形の補正)。UIKit / SwiftUI / XCUITest の木は枠を詰めず、縁に付いた
    /// 本当に低い行を見切れと読むと寄せのドラッグ(引っ張って更新)を撃つ。Compose は詰めると言える材料が無いので含めない
    var treeTrimsFramesToVisibleSlice: Bool {
        primaryCaptureOmitsSystemUI && uiFramework == .flutter
    }

    /// 半開のボトムシートの中で止まった探索の総称ヒント(失敗文の末尾)。**MCP はシート展開の救済を撃った回にこれを
    /// 失敗文から外す**(救済が同じことを試して結果を名指ししているので、残すと「3回目もうまくいかない」の直後に
    /// 「広げて再試行」と言う矛盾になる = 計測で指摘)
    public static let halfOpenSheetHint = FailureTextLayout.remedyLine("If the list sits inside a half-open bottom sheet, expand the sheet first"
        + " (drag its grabber upward) and retry.")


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
        /// 本数を使い切る間際に、キーボードが縦の一覧の下端を押さえていて閉じられなかった(一覧の高さ・試したこと)。
        /// 「still moving」の失敗文に添える(押さえられた一覧では maxSwipes を上げても払いは短いまま)
        var keyboardHeldAreaNotClosed: (extent: Double, tried: String)?
        /// 1度も動かずキーボードを閉じて探し直そうとしたが、副作用の無い手段で閉じられなかった(試したこと)。失敗文が事実を言う(キーボードの対処の行で scrollFrame を勧めない)
        var keyboardRescueNotClosed: String?
        /// 探索の途中でキーボードを閉じて本数を数え直した(払った本数が maxSwipes を超える理由)
        var keyboardClosedAndRecounted = false
        /// 前の読みと共通なのが動かない要素だけ(か共通の要素なし)で中身が入れ替わった回があった = 読み飛ばしがありうる(吸着するページャの1ページ送りも同じ形)
        var contentSkipped: Bool = false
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
        /// 実際に撃った逆走査のドラッグ本数(`reverseSweepDragsSent`)。失敗文は上限でなくこの数を言う
        /// (最初の slowDrag が撃てずに打ち切る回があり、上限を言うと探索の範囲を実際より広く読ませる)
        var reverseSweepDrags: Int = 0
        /// 逆走査のドラッグで中身が1度も変わらなかった(吸着するページャは半ページのドラッグで元へ戻る)。失敗文は「始めた位置まで探した」と言わない
        var reverseSweepMovedNothing: Bool = false
        /// 逆走査が始めた位置(か反対の端)まで戻ったと言えて終わったか。false = 本数の上限で止まった。失敗文が「back to where the search started」と言う条件
        var reverseSweepReachedStart: Bool = false
        /// 端まで来ても見つからず、**逆向きの細刻みで拾い直した**回数(0 か 1。注記に載せる)
        var reverseSweeps: Int = 0
        /// 逆走査で見つけた対象が、前向きの読みには一度も居なかった(行き過ぎではなく、逆向きの送りで現れる形 = 隠れるバー)
        var targetNeverSeenForward = false
        /// 探索の払いの指の向き(`step.direction`)。「行き過ぎではない」注記が名指す逆の `scroll:` は、探索の `scroll:` の逆 = この指の向きの名前(指が上 = `scroll: .down` で探す → 逆は `scroll: .up`)。nil = 既定の探索(指が上)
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
        /// 見切れの寄せを撃ったのに、見つけた対象が容器の縁をはみ出したままだった事実(found のときだけ。注記と、続く触る操作の失敗文が言う)
        var clipRecoveryUnresolved: String? = nil
        /// `scrollFrameMissing` のとき、同じ id の別の型の要素があれば書き方の案内(`scrollFrameTypeAdvice`)
        var scrollFrameTypeAdvice: String? = nil
        /// 探索の向きが縦か(`ScrollSearchVerdict.sheetCollapsed` の入力。シートは縦の概念)
        var searchedVertically = true
        /// 払いの始点が全面の押せる幕の上だった(`ScrollSearchVerdict.scrimStartName`)ときのその名指し。失敗文が「端に着いた」と言わない
        var startedOnScrim: String? = nil, scrimStillOnScreen = false, scrimStartTreeHasList = true  // 2つ目 = 止めた時点の木にも全面の押せる要素が居る(閉じていない)/ 3つ目 = 探索の始めの木に送れる一覧があった
        var targetShelf: String?  // 探索中の木で対象を窓の外に持っていた横の棚(`scrollSearchTargetShelf`)。あれば失敗文はその棚だけを名指す
        var horizontalShelves: [String] = []  // 縦の探索の終わりの木に居る横の棚(`horizontalOverflowingShelves`)。失敗文が横へ送る形を添える
        /// 横の探索の終わりの木に、中身が縁をはみ出す縦の一覧があるか(`overflowingVerticalList`)と、書けるセレクタ。失敗文が縦へ送る形を添える
        var verticalListOverflows = false
        var verticalListSelector: String?
    }

    /// **半開きシートを広げるドラッグ**(探索が半開きシートの中で1度も動かずに止まったときに1回だけ撃つ)。
    /// 探索の送りは短く遅い(容器基準・速度 50pt/s)ので、一覧の上の払いを先にシートの伸縮へ使う作り
    /// (Compose の ModalBottomSheet・SwiftUI の detents)では、しきい値に届かず元の高さへ戻って「動かない」になる
    /// (E2EY-CMP のシート S0020・XCUITest: 64pt を 1.3 秒で払って毎回戻った。同じ容器の中で 166pt を 0.3 秒で払うと
    /// 全開になった)。始点は容器の下端(画面下端の a11y 空白帯は避ける)・終点は容器の上端 = 容器の高さぶん。
    /// **利用者が scrollFrame で指した容器の中だけを払う**(当てずっぽうに画面を動かさない)。
    /// 払える距離が無ければ nil
    /// `bottomGestureBand` は Android の下端のジェスチャ帯の高さ(px。iOS・3 ボタンは 0)。**帯の中から払うとホームへ抜ける**
    /// (E2EY-Flutter のシート S0020: 床が iOS の pt の空白帯 48 のままで、Android の px の木では帯 84px の中 = y 2375 から払い、
    /// ランチャーが前面になった)ので、大きいほうを床にする
    static func sheetExpandDrag(container: FTRect, screen: FTRect,
                                bottomGestureBand: Double) -> (x: Double, fromY: Double, toY: Double)? {
        let fromY = min(container.y + container.height - 1,
                        screen.y + screen.height - max(bottomUncoveredBand, bottomGestureBand) - 1)
        let toY = container.y + 1
        guard fromY - toY >= minSheetExpandDistance else { return nil }
        return (container.x + container.width / 2, fromY, toY)
    }

    /// 進む先の縁に付いた要素を送り直す量(容器の送る向きの長さに対する比)。縁から出始めた要素の先頭が中央へ来る = 半分。
    /// これより大きいと先頭が反対側の縁へ寄り、慣性が無くても次の判定で再び縁に付きうる
    static let leadingEdgeNudgeRatio: Double = 0.5
    /// 送り直す見えている厚みの上限(pt/dp。Android は `pointScale` で px へ)。根拠: 指で押せる大きさ(Apple の 44pt・Material の 48dp の
    /// 小さいほう)。これ以上見えていれば中心を押して届く
    static let leadingEdgeNudgeMinVisiblePt: Double = 44

    /// 広げるドラッグの所要(秒)。根拠は sheetExpandDrag の doc の実測(0.3 秒で全開・探索の 1.3 秒では戻った)
    static let sheetExpandDragSeconds: Double = 0.3
    /// これより払える距離が短ければ撃たない(pt)。探索の1本(実測 64pt)より短い払いでは広げられない
    static let minSheetExpandDistance: Double = 64

    /// 探索の注記を組み立てつつ、**機械可読コードを今のステップへ記録する**。
    /// 探索の打ち切りは文言が別(「after the search」)だが `settleCapped` として同じ棚で数える ——
    /// 集計側の関心は「動いている画面のまま進んだか」で、どの経路で起きたかではない
    func recordedScrollSearchNote(_ result: ScrollSearchResult,
                                  scrollFrameNote: String? = nil) -> String? {
        scrollSwipesThisStep = result.swipes
        if result.found, let unresolved = result.clipRecoveryUnresolved, let element = result.element {
            clipRecoveryFactThisStep = (unresolved, Self.clipFactKey(element))
        }
        if result.settleCapped { noteCodesThisStep.insert(.settleCapped) }
        if result.scrollFrameMissing { noteCodesThisStep.insert(.scrollFrameMissing) }
        // 文言側のシート展開ヒント(scrollNotFoundMessage)と同じ条件(`ScrollSearchVerdict.sheetCollapsed`)。MCP はこのコードで自動展開へ分岐する。
        // 見つかった回には出ない: 逆走査で見つかっても `stoppedUnmoving` / `containerIsPartialHeight` は立ったまま返る
        if ScrollSearchVerdict.sheetCollapsed(stoppedUnmoving: result.stoppedUnmoving,
                                              containerIsPartialHeight: result.containerIsPartialHeight, found: result.found,
                                              vertical: result.searchedVertically, targetStayedCovered: scrollSearchTargetStayedCovered) {
            noteCodesThisStep.insert(.sheetCollapsed)
        }
        // **見つかった回には出さない**: 打ち切りが害になるのは「不在」と読まれる回だけで、
        // 成功した探索にまで付けると毎回出る注記になる(StepNote の採用基準に反する)
        if !result.found, result.maxTruncatedDuringSearch > 0 {
            noteCodesThisStep.insert(.truncatedDuringSearch)
        }
        return Self.scrollSearchNote(result, scrollFrameNote: scrollFrameNote)
    }

    /// スクロール探索の注記(XCUITest フォールバック / ヒント跳躍)。無ければ nil
    static func scrollSearchNote(_ result: ScrollSearchResult,
                                 scrollFrameNote: String? = nil) -> String? {
        var parts: [String] = []
        if result.viaXCUITest { parts.append("fell back to XCUITest") }
        if result.hintJumps > 0 { parts.append("\(result.hintJumps) long drag(s) from scroll hints") }
        if result.settleCapped { parts.append("the screen did not settle after the search (poll limit)") }
        // **黙って拾い直さない**: 順方向で飛び越したことは利用者の書き方(scrollFrame 未指定)に
        // 由来するので、逆走査で救えたことを見せて `scrollFrame` を書く判断材料にする
        if result.reverseSweeps > 0 {
            // **具体名まで出す**: 総称の「scrollFrame を書け」だけだと、読み手は容器の名前を
            // 探すためにスナップショットを撮り直すことになる(困った瞬間に答えを渡す)
            let how = result.suggestedScrollFrame.map { "specify scrollFrame: \($0)" }
                ?? "specify scrollFrame:"
            if result.targetNeverSeenForward {
                parts.append("found by sweeping back, but it was not in the tree during any forward swipe, so it was not overshot — it appears only"
                    + " when the list is scrolled the other way (for example a bar that hides while the list scrolls: scroll: .\((result.searchFinger ?? .up).rawValue))")
            } else {
                parts.append("found by sweeping back after overshooting it"
                    + " (\(how) to step within the container instead)")
            }
        }
        if !result.found, let changed = result.ownerChangedDuringSearch { parts.append(ownerChangeFact(changed)) }
        if !result.found, let started = result.startedOnOtherApp { parts.append(startedOnOtherAppFact(started)) }
        if result.found, let unresolved = result.clipRecoveryUnresolved { parts.append(unresolved) }
        if let scrollFrameNote { parts.append(scrollFrameNote) }
        return parts.isEmpty ? nil : parts.joined(separator: " / ")
    }

    /// 探索の始点の木の持ち主が、起こしたアプリでなく別のアプリのとき、その持ち主。起こしていない(`launched` が nil)・
    /// システムのダイアログ(割り込みとして閉じられる)・同じアプリは nil
    /// 探索の始点の持ち主と比べる基準。起こしたアプリがあればそれ、無くても対象アプリを止めた・前面を離れたかもしれない印が
    /// 立っていれば対象アプリ(印が無ければ nil = 比べない = 従来どおり)
    var startBaselineBundleID: String? {
        if let launchedBundleID { return launchedBundleID }
        guard appUnderTestStopped || appMayHaveLeft else { return nil }
        return appUnderTestBundleID
    }

    static func startOwnerOtherThanLaunched(treeSession: String?, launched: String?) -> String? {
        guard let launched, !launched.isEmpty, let treeSession, !treeSession.isEmpty, treeSession != launched,
              !ForegroundState.systemDialogPackages.contains(treeSession) else { return nil }
        return treeSession
    }

    /// `select` が掴めなかったときの skip 理由。**失敗ではない**(DSL は空要素を返す)ので、
    /// 読み手が「見つからないのに緑」と誤読しないよう理由文で契約を名乗る
    static let selectNotFoundReason = "element not found; select returned an empty element"

    /// `defaultMaxSwipes`: step に上限が無いときの既定(呼び手の `tunables.defaultMaxSwipes`)
    /// `headline`: 文の頭。対象が木に居て画面へ出せなかった回は呼び手が「見つからない」以外を渡す(`scrollSearchFailureMessage`)
    /// `ownDialog`: 前面の自前のダイアログ窓の名指し(`ownDialogHint()`。Android だけ)。**使う分岐でだけ評価する**(Android は窓の問い合わせ =
    /// adb の往復。select(scroll:) の skipped のような失敗でない経路でも文を組むので、先に評価すると毎回払う)
    /// `frontAlert`: iOS でアプリ自身のアラートが前面(`AlertTreeScope.frontInAppAlert`)。立つと名指しと閉じる案内だけにする(待ち・向き・容器・
    /// キーボードを勧めない = `alertOwnsText`。覆いの下のまま・覆いの申告がある回は名指しを呼び手・申告に任せ、案内は同じく消す)。名指し(`ownDialog`)を呼び手が切った回(MCP)も立てる
    static func scrollNotFoundMessage(_ step: FlowStep,
                                      _ result: ScrollSearchResult? = nil,
                                      defaultMaxSwipes: Int, headline: String = ScrollSearchVerdict.notFoundHeadline,
                                      targetStayedCovered: Bool = false, ownDialog: @autoclosure () -> String? = nil,
                                      frontAlert: Bool = false) -> String {
        if let gone = result?.appGone { return gone }
        if let refusal = result?.immediateRefusal { return refusal }
        // **fail-fast は別の文**: 実際にはスワイプを1本も送っていないので、通常の
        // 「N 回振って見つからなかった」は嘘になる
        if result?.scrollFrameMissing == true {
            let base = Self.scrollFrameFailFastMessage(step, action: "search", swipes: result?.swipes ?? 0,
                                                       typeAdvice: result?.scrollFrameTypeAdvice)
            guard let front = result?.appLeftForeground else { return base }
            return FailureTextLayout.appending(
                " The app was not in the foreground at that point (\(front) was in front: the screen went off,"
                    + " a shade or another app came up), so the container did not vanish from the app."
                    + FailureTextLayout.remedyLineCapitalizing(bringBackAdvice(front: front)), to: base)
        }
        let direction = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let vertical = direction == .up || direction == .down
        let limit = max(0, step.maxSwipes ?? defaultMaxSwipes)
        // 打ち切ったときは**実際の回数**を出す(上限を名乗ると「8回も振ったのに」と読めてしまう)
        // 回数切れも実数: 容器に満たない払いは動いた割合だけ数えるので、払った本数は上限を超えうる(ScrollSearchBudget.weight)
        let swipes = result?.stoppedUnmoving == true || result?.appLeftForeground != nil || result?.screenResized == true
            || result?.exhaustedWhileMoving == true
            ? (result?.swipes ?? limit) : limit
        if let scope = result?.scopeHint, !scope.isEmpty, result?.appLeftForeground == nil {
            // 容器が木に無くて止まった回は stoppedUnmoving 等の印が立たず、上限を名乗ると記録(1回)と食い違う
            return "\(headline) after \(result?.swipes ?? swipes) scroll(s): \(step.locatorSummary)" + scope
        }
        // 「stopped early」と言わない(末尾に着いただけの回を欠陥と読ませ、maxSwipes を上げた再試行を誘う。上げても変わらないので明言する)。
        // 2形を分ける: `contentEverMoved` で「動いた末の停止」か「1度も動かなかった」か(後者は逆走査しない = 反対側は探していないと言う)
        var stopped: String
        // 対処(DR-283): 事実の節の後ろ、失敗文の2行目以降に置く
        var stoppedRemedy = ""
        // 事実の節の後ろへ足す、事実と分けた対処の行(`remedyLine` 済み)
        var extraRemedyLines = ""
        if let front = result?.appLeftForeground {
            // 端とも「何も動かなかった」とも言わない: 前面が別のアプリになった間の払いは、木が変わらないだけで端の証拠にならない
            stopped = " (the app was not in the foreground when the search stopped — \(front) was in front — so the"
                + " screen did not show where the list ends)"
            stoppedRemedy = bringBackAdvice(front: front).prefix(1).uppercased() + bringBackAdvice(front: front).dropFirst() + "."
        } else if result?.stoppedUnmoving == true {
            if let scrim = result?.startedOnScrim {
                let split = FailureTextLayout.splitRemedy(
                    ScrollSearchVerdict.scrimStartStopped(name: scrim, stillOnScreen: result?.scrimStillOnScreen == true,
                                                         hasList: result?.scrimStartTreeHasList != false))
                stopped = split.fact
                extraRemedyLines += split.remedyLines
            } else if result?.contentEverMoved == true {
                stopped = " (the scroll area reached its end — the content stopped moving)"
                stoppedRemedy = "Raising maxSwipes will not help."
            } else if result?.stoppedAtDeclaredTop == true {
                let split = FailureTextLayout.splitRemedy(Self.declaredTopStopped(step: step, finger: direction))
                stopped = split.fact
                extraRemedyLines += split.remedyLines
            } else {
                // 何も動かなかったとき、スワイプが領域に届いていないのか、既にその向きの端なのかは
                // ツールには区別できない(どちらも木が変わらない)。帰属を断定せず両方を事実として言う
                // 反対側は探していないので、向きを名指しして書き直せるようにする。`direction` は指の向き =
                // 反対の**スクロールの向き**はその rawValue そのもの。引数名はコマンドで違う(scrollTo = `direction:` /
                // tap・exist 等 = `scroll:`。MCP の ft_scroll_to は `direction`、ft_batch は DSL の行なので同じ名前で通じる)
                let oppositeArgument = step.action == "scrollTo" ? "direction" : "scroll"
                // **渡した容器が別の軸にしか動かないなら、逆向きを勧めない**(横の一覧に縦の逆向きを勧めても動かない)。
                // 軸の向きは一覧の並びから言うだけで、どちらへ送るかは対象の側による
                let tail = result?.scrollFrameOtherAxis == true
                    ? "the scrollFrame container scrolls \(vertical ? "horizontally" : "vertically"), not \(vertical ? "vertically" : "horizontally"),"
                        + " so search along its own axis with \(oppositeArgument): \(vertical ? ".left / .right" : ".up / .down")"
                    : "the opposite direction was not searched — if the element"
                        + " is on that side, search with \(oppositeArgument): .\(direction.rawValue)"
                // 記録が「moved N」と言っているなら、同じ文で「何も動かなかった」と言い切らない(読んだ中身が動かなかったことだけを言う)
                let shift = result?.measuredShiftWhileUnmoving ?? 0
                let nothing = shift > 0
                    ? "nothing the search was reading moved during the search (the \"moved N of M\" in [search] is"
                        + " the largest shift of some other element, up to \(Int(saturating: shift.rounded())))"
                    : "nothing moved at all during the search"
                stopped = result?.coverHint != nil
                    ? " (\(nothing))"
                    : " (\(nothing) — either the swipes did not reach a"
                    + " scrolling area or it was already at its end in this direction; the tool cannot tell which)"
                if result?.coverHint == nil, !frontAlert {
                    stoppedRemedy = "Raising maxSwipes will not help; " + tail + "."
                    // 上下いっぱいの自前のダイアログ窓(RN の Modal)は浮いた窓の関所(`ScrollStartCover.floatingWindow`)に掛からず、払いは窓の中へ撃たれる。
                    // 窓の申告があれば事実と閉じ方を先に言う(対象が窓の中の一覧に居る場合もあるので、他の案内は消さない。OI-609)
                    if let dialog = ownDialog() {
                        stopped += FailureTextLayout.splitRemedy(dialog).fact
                        stoppedRemedy = "If the target is behind it, close the dialog first — swipes do not reach what is behind it.\n" + stoppedRemedy
                    }
                }
            }
        } else if result?.screenResized == true {
            stopped = " (the screen size changed during the search — the device was probably rotated — so the layout and"
                + " the scroll area moved; nothing is known about the end of the list)"
            stoppedRemedy = "Take a fresh snapshot and search again."
        } else if result?.exhaustedWhileMoving == true, result?.scrollFrameOtherAxis != true {
            // 天井では「上げろ」と言わない(MCP の入口が断る)
            // 上限より多く払ったときは理由を言う(「maxSwipes 8 なのに 16 回」を不具合と読ませない)
            let shortSwipes = swipes <= limit ? ""
                : result?.keyboardClosedAndRecounted == true
                ? " the soft keyboard was closed during the search and the swipe count restarted, so \(swipes) were sent for maxSwipes \(limit);"
                : " swipes that moved the content less than the scroll area's length count only for the part they moved, so"
                    + " \(swipes) were sent for maxSwipes \(limit);"
            // 押さえられた一覧では本数を上げても1本ごとの送りは短いまま = 上げろとは言わず、閉じられなかった事実と閉じ方を言う
            let held = result?.keyboardHeldAreaNotClosed.map {
                "; the soft keyboard held the scroll area to a height of \(Int(saturating: $0.extent.rounded())) and could not be closed"
                    + " without side effects (\($0.tried))"
            } ?? ""
            stopped = " (the content was still moving when the last swipe was used, so the end was not reached" + (shortSwipes.isEmpty ? "" : " —" + shortSwipes.dropLast()) + held + ")"
            stoppedRemedy = !held.isEmpty
                ? "Close the keyboard before this step (hideKeyboard(); it sends Enter when tapping outside does not close it, which fires the field's action), then search again."
                : Double(limit) >= ArgumentBounds.swipeCountCeiling
                ? "\(limit) swipes is the ceiling: scroll part of the way first, or search from nearer the target."
                : "Raise maxSwipes (now \(limit)) to search further."
        } else {
            stopped = ""
            // 上限が止まりの判定(`unmovedRoundsToStopSearch`)より先に尽きた回(maxSwipes: 1 など)は上の分岐を通らない。
            // 何も動かなかったなら、止まった回と同じく窓を名指す(名指しが払いの本数で割れないように)
            if result?.contentEverMoved != true, result?.coverHint == nil, !frontAlert, let dialog = ownDialog() {
                stopped = FailureTextLayout.splitRemedy(dialog).fact
                stoppedRemedy = "If the target is behind it, close the dialog first — swipes do not reach what is behind it."
            }
        }
        // シート展開のヒント: 半開ボトムシート内のリストは容器が動いても中身は動かず、「動かなくなった」だけではシートの状態に気付けない。
        // 条件(全画面リストの末尾到達・横の探索・覆いの下のままの対象には出さない)は `ScrollSearchVerdict.sheetCollapsed`
        let sheetHint = ScrollSearchVerdict.sheetCollapsed(
            stoppedUnmoving: result?.stoppedUnmoving == true, containerIsPartialHeight: result?.containerIsPartialHeight == true,
            found: false, vertical: vertical, targetStayedCovered: targetStayedCovered) ? Self.halfOpenSheetHint : ""
        // `scrollFrame` を指定していれば全画面探索はそもそも起きない = 未指定のときだけ
        // 埋まる(ScrollSearchResult.directionMatchedScrollFrameCandidate の doc)。
        // 画面に探索方向へ動かせそうな容器が申告されているのに、全画面スワイプだけを繰り返して
        // 「シートを広げろ」「端に着いた」と的外れに言っていた場合の案内
        // **`scrollFrame:` を取るのは scrollTo だけ**(tap / exist の `scroll:` は取らず、書くと
        // 「has no scrollFrame: parameter」で落ちる)。それ以外は withScroll*(scrollFrame:) { } を勧める
        let takesScrollFrame = step.action == "scrollTo"
        // 貼ってそのまま書けるブロック名(`direction` は指の向き = スクロールの向きはその逆。FTScrollDirection.swipe と対)
        let withScrollBlock: String = switch direction {
        case .up: "withScrollDown"
        case .down: "withScrollUp"
        case .left: "withScrollRight"
        case .right: "withScrollLeft"
        }
        // **動いた末に止まった(端まで送った)なら勧めない**: 全画面スワイプが送っていたのは多くがその容器自身で、
        // 包んでも同じ端に着く。動かなかった(届いていないのか既に端なのか区別できない)ときだけ勧める
        let sweptToItsEnd = result?.stoppedUnmoving == true && result?.contentEverMoved == true
        let multiAreaHint = result?.stoppedAtDeclaredTop == true ? nil : Self.multiAreaHintParts(result, takesScrollFrame: takesScrollFrame, withScrollBlock: withScrollBlock)
        let scrollFrameHint = (multiAreaHint != nil || sweptToItsEnd || targetStayedCovered || result?.targetShelf != nil ? nil : result?.directionMatchedScrollFrameCandidate).map {
            FailureTextLayout.remedyLine(takesScrollFrame
                ? "A scroll area matching this direction is declared on screen (scrollFrame: \(ScenarioCodeGen.literal($0)))"
                    + " — consider passing scrollFrame: to search inside it instead of the whole screen."
                : "A scroll area matching this direction is declared on screen (scrollFrame: \(ScenarioCodeGen.literal($0)))"
                    + " — consider wrapping the step in \(withScrollBlock)(scrollFrame: \(ScenarioCodeGen.literal($0))) { }"
                    + " to search inside it instead of the whole screen.")
        } ?? ""
        // キーボードが主因の可能性を名指しする: 始点が画面全体の固定比率で作られ、キー面に乗るとタッチを飲まれて動かない。
        // 1度も動かなかった回にだけ出す(末尾に着いた回はキーボードと無関係)
        var keyboardFact = ""
        var keyboardRemedy = ""
        if result?.stoppedUnmoving == true, result?.contentEverMoved == false,
           let kb = result?.keyboardFrame {
            keyboardFact = ": the soft keyboard covers (\(Int(saturating: kb.x)),\(Int(saturating: kb.y))"
                + " \(Int(saturating: kb.width))x\(Int(saturating: kb.height)))"
            if let tried = result?.keyboardRescueNotClosed {
                keyboardFact += " and the search could not close it without side effects (\(tried))"
                // hideKeyboard() で閉じると言い切らない: 外のタップで閉じない欄・Enter が次の欄へ移るだけの欄では同じく閉じない(探索は Enter を送らない = DR-28)
                keyboardRemedy = FailureTextLayout.remedyLine("Reach the element before the keyboard opens, or close the keyboard first in a way"
                    + " the app supports (hideKeyboard() taps an empty spot and, as a last resort, presses Enter, which can run the field's action).")
            } else {
                keyboardRemedy = FailureTextLayout.remedyLine("Pass scrollFrame or close the keyboard.")
            }
        }
        // 逆走査を撃った失敗だけ(数に入らない遅いドラッグが走り、画面が戻されていることを見せる)。順方向の事実を言う語
        // 「reached its end」「not reaching a scrolling area」を含めない。逆走査は探索を始めた位置で止める(DR-189)= その手前は探していない
        let sweepNote = result?.reverseSweepRan == true && result?.reverseSweepMovedNothing == true
            ? " (then \(result?.reverseSweepDrags ?? 0) slow drag(s) the opposite way (not counted in the \(swipes) above)"
              + " moved nothing, so the part between where the search started and where it ended was not searched again"
              + " and the screen is left where the search ended)"
            : result?.reverseSweepRan == true && result?.reverseSweepReachedStart == false
            ? " (then a reverse sweep of \(result?.reverseSweepDrags ?? 0) slow drag(s) the opposite way"
              + " (not counted in the \(swipes) above) found nothing, but it stopped at its limit before it returned to the position the search started from,"
              + " so the part between there and where the search ended was not searched again and the screen is left at the position"
              + " where the sweep stopped, not where the search started)"
            : result?.reverseSweepRan == true
            ? " (then a reverse sweep of \(result?.reverseSweepDrags ?? 0) slow drag(s) the opposite way"
              + " (not counted in the \(swipes) above) also \(targetStayedCovered ? "did not bring it out from under the cover" : "found nothing")"
              + " back to where the search started, so the screen is"
              + " left at the swept-back position; what lies before that starting position was not searched)"
            : ""
        if result?.reverseSweepRan == true, result?.reverseSweepMovedNothing != true, result?.reverseSweepReachedStart != false, !targetStayedCovered {
            extraRemedyLines += FailureTextLayout.remedyLine(
                "If the element is on that side, search with \(step.action == "scrollTo" ? "direction" : "scroll"): .\(direction.rawValue)")
        }
        // 入れ子で外側の一覧が動いた失敗(動かなかった形は上の stopped が言う)。払いが届いたのは scrollFrame ではない
        let otherAxisNote = result?.scrollFrameOtherAxis == true && result?.stoppedUnmoving != true
            ? " (the scrollFrame container scrolls \(vertical ? "horizontally" : "vertically"), not \(vertical ? "vertically" : "horizontally"):"
              + " the swipes moved the enclosing scroll area, not the scrollFrame)"
            : ""
        if result?.scrollFrameOtherAxis == true, result?.stoppedUnmoving != true {
            extraRemedyLines += FailureTextLayout.remedyLine(
                "Search along its own axis with \(step.action == "scrollTo" ? "direction" : "scroll"): \(vertical ? ".left / .right" : ".up / .down")")
        }
        let ownerNote = result?.ownerChangedDuringSearch.map { " (\(ownerChangeFact($0)))" } ?? ""
        let startedNote = result?.startedOnOtherApp.map { " (\(startedOnOtherAppFact($0)))" } ?? ""
        // 上限を超えた本数を言う回は、なぜ超えたかを添える(数えるのは撃った本数で、maxSwipes が数えるのは中身を動かした払い)
        let overLimitNote = swipes > limit
            ? " (more than maxSwipes \(limit): a swipe that moved nothing or less than the scroll area, and an extra send such as the"
              + " retry inside the only scroll area, does not use up maxSwipes, but every send is counted here)"
            : ""
        // iOS のアラートが前面なら名指し(MCP は呼び手が名指す = nil)と閉じる案内だけ(対象は裏 = 逆向き・scrollFrame:・キーボード・待ち・容器の数は届かない)。前面を離れた・回転した・動いたまま使い切った(アラートの中の一覧を送った)回は除く
        let alertOwnsText = frontAlert && result?.appLeftForeground == nil && result?.screenResized != true && result?.exhaustedWhileMoving != true
        if alertOwnsText { stoppedRemedy = ""; extraRemedyLines = "" }
        return "\(headline) after \(swipes) scroll(s)\(overLimitNote)\(stopped)\(otherAxisNote)\(sweepNote)\(ownerNote)\(startedNote): \(step.locatorSummary)"
            + (alertOwnsText ? "" : keyboardFact + (multiAreaHint?.fact ?? ""))  // 数えた容器はアラート自身の枠(r4 ilocal F2)
            // 覆いの下のままだった回は、覆いは呼び手の文が名指す(モーダルの申告の「閉じよ」・読み込み待ちの案内は重ねない)。
            // 覆いの案内は事実 + 対処の行なので、他の対処の行より先に置く(その事実が1行目に載る)
            + (targetStayedCovered ? "" : (result?.coverHint ?? ""))
            + (alertOwnsText && !targetStayedCovered && result?.coverHint == nil ? (ownDialog() ?? "") : "")
            + (stoppedRemedy.isEmpty || Self.coveredStopDropsDirectionAdvice(covered: targetStayedCovered, result) ? "" : FailureTextLayout.remedyLine(stoppedRemedy))
            + extraRemedyLines
            + (alertOwnsText ? "" : sheetHint + (targetStayedCovered ? "" : keyboardRemedy + (multiAreaHint?.remedy ?? "")) + scrollFrameHint)
            // アラートが前面・払いが閉じていない全面の幕に落ちた回は待ちを勧めない(Android のダイアログの窓は残す = 窓の中の一覧は待てば伸びる。OI-609)
            + (targetStayedCovered || result?.coverHint != nil || alertOwnsText || result?.scrimStillOnScreen == true && result?.startedOnScrim != nil
                ? "" : loadingWaitHint(step, result))
            + (alertOwnsText ? "" : shelfSearchHint(result, headline: headline, targetStayedCovered: targetStayedCovered)
                + verticalListSearchHint(step, result, headline: headline, targetStayedCovered: targetStayedCovered))
    }

    /// 検証の「見つからない」に添える理由(覆いかスコープのどちらか1つ)。**スコープの容器に中身が無いならそれだけを言い、
    /// 覆いの案内(モーダルを閉じろ)は言わない** —— 容器に中身が無いのは覆いの有無に関わらない事実で、閉じても直らない
    /// (tap の `cannot resolve the locator` と同じ順。57周目 im4・imax・alocal)
    /// 申告の無い Android の Flutter のダイアログだけ、最後にダンプへ聞く(`flutterDialogHint`。失敗の経路だけ)。
    /// `askFlutterDialog` = 呼び手が他の理由(前面を離れた・自分のダイアログの窓)をまだ言っていない(失敗の文に載る案内は1つ)
    func notFoundCoverOrScopeHint(_ step: FlowStep, _ snapshot: SnapshotResponse?, askFlutterDialog: Bool) async -> String {
        let scope = Self.scopeReasonHint(step, snapshot?.elements, isAndroid: isAndroid, framework: uiFramework)
        if !scope.isEmpty { return scope }
        if let inModal = Self.scopeIsTheModalHint(step, snapshot) { return inModal }
        if let covered = Self.coverReportHint(snapshot) { return covered }
        guard askFlutterDialog else { return "" }
        return await flutterDialogHint(snapshot, step: step) ?? ""
    }

    /// 木の覆いの申告の名指し(モーダル → 手前の窓の順。`cannot resolve the locator` と同じ順)。申告が無い木・木が無いは nil
    static func coverReportHint(_ snapshot: SnapshotResponse?) -> String? {
        guard let snapshot else { return nil }
        return modalScopeHint(snapshot) ?? frontWindowCoverHint(snapshot)
    }

    /// 木が動かなくなって止めた探索に、`waitSeconds:` が使える(読み込み中の骨組み・末尾の読み込みは待てば伸びる)ことを添える。
    /// 書かれていない探索だけ(書かれた予算は使い切った後なので、足せと言わない)。止めた理由が前面を離れた・別の軸のときは言わない
    static func loadingWaitHint(_ step: FlowStep, _ result: ScrollSearchResult?) -> String {
        guard result?.stoppedUnmoving == true, step.timeout == nil, result?.appLeftForeground == nil else { return "" }
        // 触る操作は既定の予算を使い切った後(`endWaitBudget`)なので「長い」を添える。scrollTo・notExist は既定で待たない
        let longer = step.action.map(interactsByTouch) == true ? "a longer " : ""
        return FailureTextLayout.remedyLine("If the screen was still loading (a skeleton or a trailing spinner), add \(longer)waitSeconds: so the search waits for more content before stopping.")
    }

    /// in-app ブリッジが「手前の窓(別ウィンドウのモーダル等)に覆われた要素を木から落とした」と申告した木で解決できなかったときの案内
    /// (`SnapshotResponse.coveredByFrontWindow`)。待っても窓は閉じないので `waitSeconds:` は案内しない。
    /// 申告が無い木(XCUITest・Android・旧ブリッジ)は nil = 従来の案内
    static func frontWindowCoverHint(_ snapshot: SnapshotResponse) -> String? {
        guard let cover = snapshot.coveredByFrontWindow, cover.droppedCount > 0 else { return nil }
        let frames = cover.frames.prefix(2).map { "(\(Int(saturating: $0.x)),\(Int(saturating: $0.y)) \(Int(saturating: $0.width))x\(Int(saturating: $0.height)))" }
            .joined(separator: ", ")
        return " — a window in front of the app at \(frames) covers \(cover.droppedCount) element(s), which are left out"
            + " of the tree; the target may be behind it"
            + FailureTextLayout.remedyLine("Close that window (dismiss the dialog or sheet) before acting on"
                + " what is behind it — waiting will not bring the target back")
    }

    /// 探索(`scroll:`)を撃った手順の「見つからない」に添える待ちの案内(`cannot resolve the locator` の文。呼び手は StepExecutor+Actions)。
    /// 探索が対象に着いた後に整定の待ちが上限で切れ(`settleCapped`)、撮り直した木で触れなかったなら、`waitSeconds:` を案内せず
    /// その事実を言う —— `waitSeconds:` は対象を探す待ちで、従っても流れ去った対象は戻らない(12周目 iultra F5)。それ以外は従来の `defaultWaitHint`
    static func waitHintAfterSearch(_ step: FlowStep, settleCutOff: Bool, hasScrollContainer: Bool, suggestScroll: Bool) -> String {
        guard step.direction != nil, settleCutOff else { return defaultWaitHint(step, hasScrollContainer: hasScrollContainer, suggestScroll: suggestScroll) }
        return ". The scroll search had reached the element, but the screen was still moving when the settle wait ran out"
            + " and the element was not touchable when the screen was read again; waitSeconds: does not apply"
    }

    /// 明示した scrollFrame(rect か解決できる locator)の枠。名指しが無い・解決できないは nil(= 木全体を比べる)。
    /// `scrollContainer` と違い注記(`pendingScrollFrameNote`)を積まない
    /// 書いた scrollFrame(セレクタ)が一覧でない要素か(自身も子孫も scrollable を申告しない = 行・入力欄)。矩形だけの指定・引けないときは false
    static func writtenFrameIsNotScroller(_ step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        guard let locator = step.scrollFrame, let element = ScrollFrameResolution.resolve(locator, in: snapshot) else { return false }
        return element.scrollable != true
            && !LocatorResolver.descendants(of: element, in: snapshot.elements).contains { $0.scrollable == true }
    }

    static func explicitScrollFrameRegion(_ step: FlowStep, in snapshot: SnapshotResponse, vertical: Bool? = nil) -> FTRect? {
        if let rect = step.scrollFrameRect { return rect }
        guard let locator = step.scrollFrame else { return nil }
        return (vertical.map { ScrollFrameResolution.resolve(locator, in: snapshot, vertical: $0) }
            ?? ScrollFrameResolution.resolve(locator, in: snapshot))?.frame
    }

    /// 探索が「動いたか」を比べる領域。名指しの scrollFrame → 無ければブリッジが払う画面中央の下にある申告済みのスクロール容器
    /// (軸に合う最小のもの = `scrollContainerElement`) → 無ければ形から採った容器(`overflowingContainer`)のうち画面中央を含むもの
    /// (中央を含まない容器は入れ子の横カルーセルなどで、払いの当たらない所の動きだけを見てしまう)。
    /// どれも無ければ nil = 木全体。容器の外の動き続ける表示(時計・ティッカー)を「動いた」と数えないための領域
    static func searchContentRegion(_ step: FlowStep, in snapshot: SnapshotResponse) -> FTRect? {
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let vertical = finger == .up || finger == .down
        if let explicit = explicitScrollFrameRegion(step, in: snapshot, vertical: vertical) { return explicit }
        if step.scrollFrame != nil { return nil }
        if let declared = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: vertical) { return declared.frame }
        guard let shaped = overflowingContainer(in: snapshot),
              shaped.containsClosed(x: snapshot.screen.centerX, y: snapshot.screen.centerY) else { return nil }
        return shaped
    }

    /// 2つの木が探索の比べる領域(`searchContentRegion`)の中で同じ内容か。ft_swipe の「慣性が収まったか」の判定が共有する
    public static func sameContentInSearchRegion(_ step: FlowStep, _ a: SnapshotResponse, _ b: SnapshotResponse) -> Bool {
        let regionA = searchContentRegion(step, in: a), regionB = searchContentRegion(step, in: b)
        let insideA = elementsInside(regionA, a.elements), insideB = elementsInside(regionB, b.elements)
        // **中心が枠に入る中身(枠そのもの以外)が前後とも無いなら、枠と重なる要素で比べる**: 枠だけの一致は「動かなかった」の材料にならない。
        // 実測(Pixel 3a・E2EY-CMP): 画面の下端に 5px だけかかった `#shelf_6` を払い、カードは x=44 → 0 へ動いたのに
        // カードの中心(y 約 2195)が枠 2171..2176 の外で、空どうしを「同じ」と読み「nothing on the screen moved」と言った
        // 枠そのもの(枠を丸ごと含む容器)は中身ではない = 数えない
        func onlyContainers(_ inside: [ElementInfo], _ region: FTRect?) -> Bool {
            guard let region else { return false }
            return inside.allSatisfy { TapTargetGeometry.frameContains($0.frame, region) }
        }
        guard onlyContainers(insideA, regionA), onlyContainers(insideB, regionB), let regionA, let regionB else {
            return sameContent(insideA, insideB)
        }
        return sameContent(elementsOverlapping(regionA, a.elements), elementsOverlapping(regionB, b.elements))
    }

    /// 枠と重なる(面積のある交わりを持つ)要素
    static func elementsOverlapping(_ region: FTRect, _ elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter { ScrollGeometry.intersection($0.frame, region) != nil }
    }

    /// 中心が `region` の中にある要素だけ(nil = 全部)
    static func elementsInside(_ region: FTRect?, _ elements: [ElementInfo]) -> [ElementInfo] {
        guard let region else { return elements }
        return elements.filter { region.containsClosed(x: $0.frame.centerX, y: $0.frame.centerY) }
    }

    /// 探索の基準にするアプリ。始点の木が起こしたアプリのものでない(送る前から前面を離れていた = Android の木はランチャー)ときは
    /// 起こしたアプリを基準にする(木のままだとランチャーを払い続け、動かない木を「端」と見て前面の確認も通る)。
    /// `launchedBundleID` が nil(起こしていない・home / アプリ切替 / 終了の後 = 意図して別の面に居うる)なら木のまま
    static func searchBaselineBundleID(treeSession: String?, launched: String?) -> String? {
        guard let launched, !launched.isEmpty, let treeSession, treeSession != launched else { return treeSession }
        return launched
    }

    /// 探索の対象のアプリ(`sessionBundleID`)が前面に居ないとき、前面(または覆っている面)の呼び名を返す。居る・確かめられない
    /// (ドライバが答えない・照会が失敗)は nil = 従来どおり端の判定へ進む(嘘を足さない)。
    /// 前面を名指しできないドライバ(iOS)は `isAppForeground` だけで判断し、名前は "another app"。
    /// `tree` = 打ち切る時点の木。Android はシェード/ロック画面の下でも前面のアプリ名が下のアプリのままなので、
    /// 木が systemui のものなら木の種別で言う(費用ゼロ)。iOS の覆い(通知センター・スイッチャー等)は
    /// `systemUICovering` を1回聞く。`asksAppState: false` = 前面の名前・木・覆いだけで言う(/appstate の「前面ではない」は聞かない。
    /// 成功が正の経路(scrollToEdge)で、名前を言えない iOS の `false` を失敗に倒さないため)(打ち切りの1回だけ。毎手の照会ではない)
    func frontAppIfSessionAppLeft(_ sessionBundleID: String?, tree: SnapshotResponse? = nil,
                                  asksAppState: Bool = true) async -> String? {
        guard let bundleID = sessionBundleID, !bundleID.isEmpty else { return nil }
        // 判定は ForegroundState.judge
        var facts = ForegroundFacts(launched: nil, sessionBundleID: bundleID)
        if let tree, let treeSession = tree.sessionBundleID, treeSession != bundleID,
           ForegroundState.systemDialogPackages.contains(treeSession) {
            facts.sessionBundleID = treeSession
            facts.tree = SystemUITreeKind.classify(sessionBundleID: treeSession, identifiers: tree.elements.map(\.identifier))
            facts.keyguardShowing = await ForegroundState.keyguardProbe(driver)
        }
        facts.front = await ForegroundState.frontProbe(driver)
        if asksAppState, facts.front.value == nil {
            facts.sessionInForeground = await ForegroundState.inForegroundProbe(driver, bundleID: bundleID)
        }
        facts.covering = await ForegroundState.coveringProbe(driver)
        switch ForegroundState.judge(facts) {
        case .otherApp(let name): return name ?? "another app"
        case .dialog(let package): return package == bundleID ? nil : package
        case .covered(let surface): return surface.displayName
        case .locked: return ForegroundState.lockScreenName
        default: return nil
        }
    }

    /// `notExist(scroll:)` の裏返し: スクロール探索中に見つかってしまったら不在検証は失敗
    /// (executeAssertNotExists の scroll-search prelude が使う。scrollNotFoundMessage の対)
    static func scrollFoundMessage(_ step: FlowStep) -> String {
        "element found via scroll search: \(step.locatorSummary)"
    }

    /// 明示 scrollFrame が「解決できない」ことの判定。**scrollContainer には委ねない** ——
    /// scrollContainer は殺しスイッチ(`FT_SCROLL_TARGET=legacy`)のとき常に nil を返すため、
    /// それを fail-fast の根拠にすると legacy 指定時に「セレクタが実在するのに matched nothing」
    /// と誤判定する。殺しスイッチ有効時は判定自体をスキップし、legacy 挙動へ流す。
    /// runScrollSearch(scrollTo/exist/notExist 系)と scroll/scrollToEdge/flick の両方から呼ぶ
    static func scrollFrameUnresolved(_ step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        guard Self.coordinateScrollEnabled, let locator = step.scrollFrame else { return false }
        return ScrollFrameResolution.resolve(locator, in: snapshot) == nil
    }

    /// scrollToEdge が端を確定してよいのは、見えている中身が最後に変わってからこの時間が経った後だけ
    /// (「不変」の判定とドライバの端申告の両方に掛ける)。根拠は RN の FlatList(in-app)の実測: 端へ飛んでから
    /// 窓の外に続きを描き足すまで 0.4〜0.7 秒(0.4 秒後の送りは余地が無く、0.7 秒後の送りは先へ進んだ)。
    /// 1.0 = 0.7 + 余裕。費用は速い経路(in-app / CDP)が本当の端に着いたときの最大 1.0 秒で、実スワイプ
    /// (XCUITest / Android)は1本で1秒近くかかるのでふつう払わない。一度も変わっていない(送る前から端)
    /// ときはステップの開始から数える(一時的な末尾を端と確定しない。DR-321)。尽きたとき(描き足しが 1.0 秒を超える)は途中で端と確定し、後段の exist が
    /// 「送った先に無い」で落ちる
    static let edgeClaimGraceAfterMove: Duration = .milliseconds(1000)
    /// 利用者の `waitSeconds:` の間、何も動かない探索が次の1本を送るまでの間隔(`edgeClaimGraceAfterMove` の半分)。
    /// 上限は `waitSeconds` 自身。尽きたら従来の「nothing moved at all」を言う(予算を使い切った事実が失敗文の所要時間に出る)
    static let unmovedBudgetPollInterval: Duration = .milliseconds(500)

    /// 探索が端で動かないときに中身が増えるのを待つ予算。`waitSeconds:` を書かない触る操作も exist / select と同じ既定(`tunables.defaultTimeout`)の内は
    /// 待つ(端で動かないときだけ = 緑の経路は遅くならない)。scrollTo・notExist は書かれたときだけ(毎回の「無い」の確認を遅くしない)
    static func endWaitBudget(stepTimeout: Double?, action: String?, defaultTimeout: Double) -> Double? {
        if let stepTimeout { return stepTimeout }
        return action.map(interactsByTouch) == true ? defaultTimeout : nil
    }

    /// 書かれた `waitSeconds:` の予算を数え始める時刻。動かなかった探索 = 探索の開始、動いた後の端 = 端に着いた最初の時刻
    static func endWaitStart(contentEverMoved: Bool, searchStart: ContinuousClock.Instant,
                             firstEndClaim: inout ContinuousClock.Instant?, now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        guard contentEverMoved else { return searchStart }
        if firstEndClaim == nil { firstEndClaim = now }
        return firstEndClaim ?? now
    }

    /// `scrollToEdge` が端と認めるまでに必要な「署名が不変だった周回数」。
    ///
    /// 既定は **2**。Android では次のスワイプがフリングの停止だけに消費されて1回空振りすることがあり、
    /// 1回で打ち切ると途中で止まる(実測: scrollToTop が row_22 付近で停止)。
    ///
    /// **ヒントを供給する画面(WebView)だけ 1 に下げる**。`offscreen` はその方向にまだ内容が
    /// あるかの**肯定的な証拠**で、`remainingJump == nil` = 「もう先が無い」。これがあるなら
    /// 署名の不変化を2回重ねる必要はない。
    /// 効くのは iOS xcuitest の WebView で、**端に着いた後に捨てのスワイプを2回撃っていた**
    /// (1スワイプ約2.5秒 = 実測 scrollToTop 中央値 12.1s の主成分。PT-8)。
    /// 供給の無い画面(ネイティブ・旧ブリッジ・inapp-boost モードの WebViewDelegatingDriver)は
    /// `offscreen` が nil なので 2 のまま
    static func unchangedRoundsForEdge(snapshot: SnapshotResponse,
                                       remainingJump: Double?) -> Int {
        guard remainingJump == nil, let hints = snapshot.offscreen, !hints.isEmpty else { return 2 }
        return 1
    }

    /// シートを広げるドラッグの後に一覧が伸びたか(`before` は画面と交わった枠)。判定は `SheetGeometry.expansionGrew`(MCP の救済と共有)。
    /// 広げた後の容器が引けなければ伸びていない
    static func sheetExpandGrew(before: FTRect, after: FTRect?, screen: FTRect) -> Bool {
        guard let after else { return false }
        return SheetGeometry.expansionGrew(beforeVisibleHeight: SheetGeometry.visibleHeight(before, screen: screen),
                                           afterVisibleHeight: SheetGeometry.visibleHeight(after, screen: screen))
    }

    /// 明示 scrollFrame の容器が、探索の軸(`vertical`)と**違う軸にしか動かない**か。申告した向きがあればそれが全て、
    /// 無ければ中の子の並び(同じ段に横へ並ぶ = 横)で言う。**縦横比は使わない**(横向きの低い縦の一覧が横に見える)。
    /// 言い切れなければ false(従来の文言)
    static func scrollFrameRunsOtherAxis(step: FlowStep, in snapshot: SnapshotResponse, vertical: Bool) -> Bool {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil,
              let container = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot) else { return false }
        return ContainerGeometry.runsOtherAxis(container, in: snapshot.elements, vertical: vertical)
    }

    /// **スクロール探索の本体**。`scrollTo` コマンドと、`tap(scroll:)` / `exist(scroll:)` の
    /// 内蔵探索が共有する(同じ挙動を2箇所に書かない)。見つけたら静止させてから返すので、
    /// 呼び手はそのまま解決・操作してよい
    /// StepExecutor+Assert.swift の executeAssertExists(`exist(scroll:)`)からも呼ぶため internal。
    /// `recoverOnMiss` = 見つからずに端まで来たとき、**逆向きの細刻みで1往復だけ拾い直す**か。
    /// `notExist(scroll:)` の前奏だけは false(見つからないのが期待値なので、往復は丸損)
    /// 探索の本編と逆走査が「見つかった」と言わない対象か(理由は `searchTouchBlock`)
    func buriedUnderBarForTouch(_ element: ElementInfo, step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        searchTouchBlock(element, step: step, in: snapshot) != nil
    }

    /// 探索が「見つかった」と言わない理由(覆い・外側の一覧の名指し)。判定は撃つ前の断り・最初に掴む一致と同じ
    /// `TapTargetGeometry.touchBlock`(1か所)。**どの操作でも効かせる**(select / exist も、見えていない対象を見つかったにしない =
    /// 探索が止まって select が切り取られた欄の値を読み ✅・撃つ前の断りと食い違う、が起きた。11周目の探索 im4 F2・iultra F7)
    func searchTouchBlock(_ element: ElementInfo, step: FlowStep, in snapshot: SnapshotResponse) -> String? {
        if let block = TapTargetGeometry.touchBlock(element, in: snapshot.elements, screen: snapshot.screen,
                                                    safeAreaTop: snapshot.safeAreaTop, scale: driver.pointScale,
                                                    inferring: step.containerInference ?? true,
                                                    searchFinger: FTSwipeDirection(rawValue: step.direction ?? ""),
                                                    paintOrderIsReal: paintOrderIsReal(snapshot.elements)) {
            return block.cover
        }
        // 撃つ前の断り(`coveredTouchPlan` の `.tooThin`)と同じ判定。探索がシートの下で見つかったにして撃つ前に断っていた
        // (RN の半分のシートの背面の行: 送ればシートの上へ出せる = 12周目 iultra F4)。`scroll:` を書ける触る操作だけ。
        // **探索の向きに送れば覆いから離れる形だけ**: 逆側の覆い(`scroll: .up` で下のタブ列の下)は見つかったにして、撃つ前の
        // 送り(`liftCoveredTarget`)に任せる(ここで断ると逆へ送り続けて対象を画面の外へ出す)
        guard Self.coveredTouchAcceptsScroll(step.action) else { return nil }
        if paintOrderIsReal(snapshot.elements),
           case .tooThin(_, _, let over)? = TapTargetGeometry.coveredTouch(
               for: element, in: snapshot.elements, screen: snapshot.screen, inferring: step.containerInference ?? true,
               scale: driver.pointScale, zIsPaintOrder: true) {
            return Self.searchLeavesCover(over.frame, step: step, screen: snapshot.screen) ? TapTargetGeometry.describe(over) : nil
        }
        // **塗り順の無い木(SwiftUI)は、ブリッジが申告したモーダルの枠(`modalScope.frames`)で同じことを言う**:
        // E2EY-iOS の A9 の畳んだシート(枠 28,791 346x55)の裏の本文の行 `#row_main_08`(0,755 402x74)を見つかったにして撃つ前に
        // 「lands on Sheet Grabber」で断っていた。判定は `modalScopeCovering`
        guard let modal = Self.modalScopeCovering(element, in: snapshot),
              Self.searchLeavesCover(modal, step: step, screen: snapshot.screen) else { return nil }
        return "the presented sheet or dialog \(Self.traceRectText(modal))"
    }

    /// 覆いが画面のどちら側に付いているかで、探索の向きに送れば覆いから離れるかを決める(下半分のシート・タブ列は中身を上へ送る
    /// `scroll: .down` で離れる)。覆いと対象の中心どうしを比べない: シートのキューの行の中心は対象の中心のわずかに上にもある
    static func searchLeavesCover(_ cover: FTRect, step: FlowStep, screen: FTRect) -> Bool {
        switch FTSwipeDirection(rawValue: step.direction ?? "") {   // **指の向き**(`scroll: .down` は .up。`FTScrollDirection.swipe`)
        case .up?: return cover.centerY >= screen.centerY
        case .down?: return cover.centerY <= screen.centerY
        case .left?: return cover.centerX >= screen.centerX
        case .right?: return cover.centerX <= screen.centerX
        case nil: return false
        }
    }

    /// 対象の中心がブリッジの申告したモーダルの枠(`SnapshotResponse.modalScope`)の中にあり、**横がその枠からはみ出す**(= モーダルの
    /// 中身ではなく裏の物)なら、その枠。モーダルの中身(E2EY-iOS の半分のシートのキューの行 8,465 386x71 / 枠 8..394)は横が枠に収まるので
    /// 外れる。裏の物も横が枠に収まる形は見分けられないので言わない(従来どおり見つかったにする)
    static func modalScopeCovering(_ element: ElementInfo, in snapshot: SnapshotResponse) -> FTRect? {
        guard let frames = snapshot.modalScope?.frames else { return nil }
        let f = element.frame
        return frames.first { m in
            m.containsClosed(x: f.centerX, y: f.centerY) && (f.x < m.x - 1 || f.x + f.width > m.x + m.width + 1)
        }
    }

    /// 失敗文に添える回の数の上限(既定の maxSwipes 8 の回と0回目が収まる倍。逆走査の回は記録しない。長い探索で文が膨らまないように)
    static let searchTraceLimit = 16

    /// 上限を超えたら最初の記録(round 0 = 払う前の読み)と後ろの記録を残し、間を省いたことを言う
    /// (動かなかった払いは回数に数えないので、払いの本数は maxSwipes を超えうる)
    static func boundedTrace(_ trace: [String]) -> [String] {
        guard trace.count > searchTraceLimit else { return trace }
        let tail = trace.suffix(searchTraceLimit - 1)
        return [trace[0], "… \(trace.count - 1 - tail.count) more"] + tail
    }

    /// 直近の回の事実に書き足す
    /// 明示した scrollFrame の部分木の外で当たった回の記録(見つからなかった扱いの理由)
    func noteSearchTraceEntry(attempt: Int, outside element: ElementInfo) {
        scrollSearchTrace.append("round \(attempt): only outside scrollFrame \(Self.traceRectText(element.frame))")
    }

    /// **明示した scrollFrame(locator)の部分木の外で当たったら、部分木の中で当たり直す**(当たらなければ match は nil =
    /// この回は見つからなかった)。部分木の外の一致は一覧の行ではないので、見切れの寄せ(`isClippedByViewport`)で
    /// 一覧の中を逆へ払うと、一覧ではなく外側(シート)を動かす。実測(Google マップの経路詳細・計測2周とも): シートの見出しの
    /// 「中央線」が #details_cardlist の上に見えていて、それを一覧の上に見切れた行と読んで指を下へ3回払い、シートを畳んでから
    /// 枠の外の見出しを「見つかった」と返した。nil = 絞らない(scrollFrame が無い・rect・解決できない・部分木が空 = 子を出さない構成・
    /// 元の一致が部分木の中)。実アプリのコーパスでは、容器の枠の中で子孫でない要素は重ね物(キーボード・バー・見出し)だけだった
    struct ScrollFrameNarrowing {
        let match: (ElementInfo, FlowLocator?)?
    }

    static func matchInsideScrollFrame(_ step: FlowStep, matched element: ElementInfo,
                                       in snapshot: SnapshotResponse) -> ScrollFrameNarrowing? {
        guard step.scrollFrameRect == nil, let locator = step.scrollFrame,
              let container = ScrollFrameResolution.resolve(locator, in: snapshot) else { return nil }
        let inside = LocatorResolver.descendants(of: container, in: snapshot.elements)
        guard !inside.isEmpty, !inside.contains(where: { $0.ref == element.ref }) else { return nil }
        var scoped = snapshot
        scoped.elements = inside
        return ScrollFrameNarrowing(match: LocatorResolver.resolve(step: step, in: scoped, strictForAssert: true))
    }

    func noteSearchTrace(_ text: String) {
        guard let last = scrollSearchTrace.last else { return }
        scrollSearchTrace[scrollSearchTrace.count - 1] = Self.appendingTraceNote(text, to: last)
    }

    /// 探索の見切れの枠。容器推定(`ContainerGeometry.clippingContainer`)が選んだ枠を使うが、対象が**申告したスクロール容器の上に浮く物**
    /// (`ContainerGeometry.isFloatingOverDeclaredScroller` = タップの経路の ghost の判定と同じ1か所。仲間の行が並ぶ本物の容器の外の行は
    /// 浮く物にしない)なら、中心を含む最小の申告容器を枠にする。RN の木では一覧の上に浮く FAB が上の隠れるバーの子に並び、バーの枠で
    /// 「見切れ」と読んで逆へ送り戻し、バーごと FAB が隠れるのを繰り返した(E2EY-RN の iOS・既定の8本で not found、送り1本なら押せた)
    /// **タップの経路(`isOutsideContainer`)と同じ順**: 推定した枠と対象が重ならないときだけ浮く物かを見る(重なる・見切れた本物の中身・
    /// 推定が無い(nil = 画面全体)は従来どおり)。枠に使う容器は浮く物の判定が比べた容器と同じ(申告の祖先、無ければ中心を含む最小の申告容器)
    static func searchClipContainer(of element: ElementInfo, in elements: [ElementInfo], inferring: Bool) -> FTRect? {
        guard let inferred = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring),
              ScrollGeometry.intersection(inferred, element.frame) == nil,
              ContainerGeometry.isFloatingOverDeclaredScroller(element, in: elements),
              let index = elements.firstIndex(where: { $0.ref == element.ref }),
              let holder = ContainerGeometry.nearestScrollableAncestor(of: element, at: index, in: elements)
                ?? ContainerGeometry.smallestDeclaredScroller(containingCentreOf: element, in: elements)
        else { return ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring) }
        return holder.frame
    }

    static func traceRectText(_ r: FTRect) -> String {
        func n(_ v: Double) -> String { v.isFinite ? String(Int(saturating: v.rounded())) : "?" }
        return "(\(n(r.x)),\(n(r.y)) \(n(r.width))x\(n(r.height)))"
    }

    /// 探索の本体(`searchBody`)の結果に、最後に読んだ木の覆いの申告を載せる(戻り口が多いので1箇所で包む)
    func runScrollSearch(step: FlowStep, recoverOnMiss: Bool = true,
                         phase: inout PhaseAccumulator) async throws -> ScrollSearchResult {
        let cover = CoverHintBox()
        scrollTraceLastSend = "none"
        scrollTraceContainer = nil
        beginSearchGestureLog()
        var result: ScrollSearchResult
        do {
            result = try await searchBody(step: step, recoverOnMiss: recoverOnMiss, cover: cover, phase: &phase)
        } catch {
            finishSearchGestureLog()
            throw error
        }
        finishSearchGestureLog()
        result.coverHint = cover.hint
        result.scopeHint = cover.scope
        // 足跡(判定には使わない)。止まった理由は結果の印から順に読む(複数立つときは先に挙げたもの)。
        // 1本も送らずに見つかった回は残さない(`tap(…, scroll:)` の大半 = 材料にならず量だけ増える)
        if result.found, result.swipes == 0, result.hintJumps == 0, result.reverseSweepDrags == 0 { return result }
        // 言えないときは reason を省く(「その他」に丸めない)。appGone / scrollFrameMissing は途中の回でも立つので
        // 「送る前に断った」と言えるのは1本も送っていない回だけ
        let reason: String?
        if result.found { reason = "found" }
        else if result.appGone != nil { reason = "app-gone" }
        else if result.scrollFrameMissing { reason = "scroll-frame-missing" }
        else if result.immediateRefusal != nil {
            // 引き返しのドラッグは swipes に数えないので、両方 0 のときだけ「送る前」と言える(見出しへの寄せは swipes にも数える)
            let sentNothing = result.swipes == 0 && result.reverseSweepDrags == 0 && !result.keyboardCloseChangedScreen
            reason = sentNothing ? "refused-before-send" : "refused"
        }
        else if result.stoppedAtDeclaredTop { reason = "declared-top" }
        else if result.stoppedUnmoving { reason = "content-unmoving" }
        else if result.exhaustedWhileMoving { reason = "max-swipes" }
        else if result.screenResized { reason = "screen-resized" }
        else { reason = nil }
        var facts: [String: String] = [
            "swipes": String(result.swipes),
            "lastSend": scrollTraceLastSend, "hintJumps": String(result.hintJumps),
            "reverseSweepDrags": String(result.reverseSweepDrags),
            "contentEverMoved": StepTraceFormat.bool(result.contentEverMoved),
            "settleCapped": StepTraceFormat.bool(result.settleCapped),
            "elementFrame": StepTraceFormat.frame(result.element?.frame),
            "element": result.element.map(TapTargetGeometry.describe) ?? "none",
            "container": StepTraceFormat.frame(scrollTraceContainer),
        ]
        if let reason { facts["reason"] = reason }
        trace(.scrollSearchEnd, facts: facts)
        return result
    }

    final class CoverHintBox {
        var hint: String?
        /// 最後に読んだ木でのスコープの理由(`scopeReasonHint`。無ければ "")
        var scope = ""
    }

    private func searchBody(step: FlowStep, recoverOnMiss: Bool, cover: CoverHintBox,
                            phase: inout PhaseAccumulator) async throws -> ScrollSearchResult {
        // 始点の木で scrollFrame を容器へ切り替えることがある(enclosingScrollable)ので var
        var step = step
        let clock = ContinuousClock()
        let searchStart = clock.now
        // 動いた後に端へ着いた最初の時刻(書かれた waitSeconds: の起点。endWaitStart)
        var firstEndClaim: ContinuousClock.Instant?
        let direction = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        // 負値だと 0...(-1) が ClosedRange 生成で trap(クラッシュ)するため 0 で下限クランプ
        let maxSwipes = max(0, step.maxSwipes ?? tunables.defaultMaxSwipes)
        var viaXCUITest = false
        // この探索の動きが慣性を残したか = 見つけた後に空打ちを撃つ根拠(settleAfterFind)。ドラッグは常に残しうる側に数える
        var leftInertia = false
        var hintJumps = 0
        var settleCapped = false
        // 自己補正の材料(直前の周回のツリー)。**較正値は持たず毎周測り直す**
        var previousSnapshot: SnapshotResponse?
        // 送る前の木(逆走査を開始位置で止める基準 = DR-189)
        var startSnapshot: SnapshotResponse?
        // 撃ったスワイプ数と、**振っても木が1文字も変わらなかった**連続回数。
        // 端に着いた後も上限まで振り続けるのは丸損なので、2周続けて変化が無ければ打ち切る
        // (1周で切らないのは、遅れて描画される行を「動かなかった」と誤断しないため)
        var swipes = 0 { didSet { scrollSwipesThisStep = swipes } }  // 投げて終わる経路(ブリッジの切断)でも撃った本数を execute の失敗文へ残す(`driverFailureTextNotingSentSwipes`)
        var targetSeenForward = false  // 前向きの読みに対象が一度でも居たか(逆走査で見つけた注記が「行き過ぎ」と言えるかの材料)
        var unmovedRounds = 0
        /// 既定の払いの始点が別の一覧(半分のシート)に落ちる間は、比べる一覧の見えている帯から払う(`unframedSwipeAvoidingOtherScrollable`)。
        /// 比べる一覧が端に着いたら false = 既定の払いへ戻す(対象が別の一覧の中の先にある画面のため)
        var avoidingOtherList = true
        var swipesAtLastTraceEntry = -1
        // 最後に中身が動いた時刻。打ち切りの猶予(edgeClaimGraceAfterMove)の起点
        var lastMoveAt: ContinuousClock.Instant?
        // 打ち切りの理由文を分けるためだけの記録(ScrollSearchResult.contentEverMoved 参照)
        var contentEverMoved = false
        var contentSkipped = false   // ScrollSearchResult.contentSkipped
        // 記録が測った移動量の最大(ScrollSearchResult.measuredShiftWhileUnmoving 参照)
        var measuredShiftMax = 0.0
        // 最後の周回の読みで直前の1本が動かしたか(弾切れの文言だけが見る)
        var lastSwipeMoved = true
        var lastSwipeMovedBeyondJitter = true
        // 明示 scrollFrame の容器が探索の軸と違う軸にしか動かないと最初の木から言えるか(入れ子で払いが外側へ伝わる形)。
        // 動いたのは外側の一覧なので、逆走査(容器の推測は外側になる)を撃たず、失敗文でこの事実を言う
        var frameOtherAxis = false
        var truncatedDuringSearch = 0
        // スクロールした容器(中身が入れ替わった領域)。逆走査の刻みの基準
        var scrolledContainer: FTRect?
        // 横の探索の前に外側の縦の容器を送った回数(上限 2。送るたびに枠の位置が変わるので毎周測り直す)
        var bringIntoViewDrags = 0
        // 半開きシートを広げるドラッグを撃ったか(1 探索に 1 回。sheetExpandDrag の doc)
        var sheetExpandTried = false
        // 進む先の縁に付いた要素を見つけて同じ向きへ送り直したか(1 探索に 1 回。下の touchesLeadingEdge の分岐)
        var leadingEdgeNudged = false
        var modalGateChecked = ModalGateState()  // `modalGateOnce`
        // 見切れの寄せ(下の isClippedByViewport 分岐)を撃った直後の周回か・寄せを撃っても木が変わらなかった連続回数。
        // 容器の外(キーボードの下・固定バー)にある対象は、寄せを何本撃っても可視域へ入らず maxSwipes まで空振りしていた
        var justSentClipRecovery = false
        var clipRecoveryUnmoved = 0
        // 見切れの寄せ(clip-recovery-drag / clip-recovery-swipe)を撃った本数。寄せの後も縁をはみ出したまま見つかった回の注記の材料
        var clipRecoverySent = 0
        var dragRefusedBesidePressables = false  // この探索で寄せのドラッグを押せる要素の脇で断った(以後この探索では払いも撃たない)
        // 寄せを撃った時点の対象と画面(次の読みで居なくなったかを見る。読んだら捨てる)
        var clipRecoveryTargetBeforeSend: ElementInfo?
        var clipRecoveryScreenBeforeSend: FTRect?
        // 探索を始めた時点で木が名乗っていたアプリ。Android は木の持ち主が前面と一緒に替わるので、
        // 打ち切るときの「前面は探索の対象のままか」を現在の木ではなくこちらで引く(frontAppIfSessionAppLeft)
        var searchBundleID: String?
        // 2周目以降の木で、持ち主が基準から変わっていた最初の周回(ScrollSearchResult.ownerChangedDuringSearch)
        var ownerChanged: (bundleID: String, round: Int)?
        // 始点の木が起こしたアプリでなく別のアプリのものだったときの持ち主(startOwnerOtherThanLaunched)。基準(searchBundleID)は
        // 起こしたアプリのまま(前面を離れた検知のため)だが、この持ち主のままなのは「途中で替わった」ではない
        var startedOnOther: String?
        // 途中のアプリの消失を照会した直近の木の持ち主(替わったときだけ照会する)
        var lastCheckedOwner: String?
        // 動いたかの比較(端・弾切れの判定)。**容器の中だけ**を比べる(領域は searchContentRegion: 名指し → 申告された容器 → 形から採った容器) ——
        // 容器の外の動き続ける表示(時計・カウンタ)を「動いた」と数えると端を検知できず、動かなかった探索で撃たない
        // はずの逆走査まで走って一覧が先頭へ戻された。領域が採れない画面だけ木全体
        // 枠なしの払いが動かず、唯一の scrollable の中で払い直して動いたら、以降の探索はその容器を枠にして続ける
        var searchStep = step
        var containerRedirectTried = false
        // キーボードが容器の下部を覆ったまま動かなかった探索・下端を押さえたまま本数を使い切りかけた探索で、閉じてやり直すのは1回だけ
        var keyboardRetryTried = false
        // 下端を押さえられた一覧の高さと、閉じられなかったときに試したこと(失敗文が「maxSwipes を上げろ」だけで終わらないため)
        var keyboardHeldAreaNotClosed: (extent: Double, tried: String)?
        var searchStepBeforeAreaFrames: FlowStep?  // 払い直し・飛び越しで枠を立てる前の searchStep(キーボードを閉じたら戻す)
        var keyboardRescueNotClosed: String?
        var keyboardClosedAndRecounted = false  // 閉じて本数を数え直した(失敗文が払った本数の多さの理由を取り違えないため)
        let searchSignature: (SnapshotResponse) -> String = { snapshot in
            Self.contentSignature(Self.elementsInside(Self.searchContentRegion(searchStep, in: snapshot), snapshot.elements))
        }
        // while で回すのは、書かれた waitSeconds: の待ちの周回に払いの回数(maxSwipes)を使わせないため
        var attempt = -1; var declaredTopRetries = 0  // 申告の上端の待ちで木が変わって戻った回数(払いの周回に数えない = attempt を戻す)。まだ払っていなければ近道を判定し直す
        // 直前の払いが木を動かしたか(動かさなかった払いは数えない = ScrollSearchBudget)。周回ごとに戻す = 比べていない周回の払いは数える
        var previousSwipeMoved = true
        // 容器に満たない払いの端数(ScrollSearchBudget.weight)。払った後の最初の読みで1回だけ量り、その周回のうちに戻す(最後の端数も上限に効く)
        var swipeAwaitingWeight = false
        var scrimStartName: String?
        var budgetCredit = 0.0
        let strokeRatio = 1 - FTScrollDefaults.startMarginRatio(intent: .search, vertical: direction == .up || direction == .down)
            - FTScrollDefaults.endMarginRatio(intent: .search, vertical: direction == .up || direction == .down)
        scrollSearchBuriedByOuterList = false; scrollSearchTargetShelf = nil; scrollSearchUnderKeyboard = false; scrollSearchOnlyAreaSwept = nil
        scrollSearchBuriedCover = nil; modalAtSearchStart = nil; androidCoverAtSearchStart = nil; searchStartTreeHasList = true
        scrollSearchOffscreen = nil
        scrollSearchClipRecoveryVanished = false
        scrollSearchTrace = []
        while attempt < maxSwipes {
            attempt += 1; let firstRead = attempt == 0 && declaredTopRetries == 0  // 最初の読みの準備(基準・始点の断り・関所)は申告の上端の待ちから戻った周回でやり直さない
            previousSwipeMoved = true
            // **1周目だけは静止を待ってから撮る**。直前の操作がプログラム的なアニメーションスクロール(「先頭へ」等)だと、ブリッジの整定はすり抜けることがあり(アニメが始まる前に
            // 「変化なし」と判定される)、動く前のツリーで解決すると **古い座標をタップして別の要素が選ばれる**(CMP で実測。ステップは成功のまま = 黙って誤った結果)。2周目以降はスワイプ後の
            // settleAfterScroll / settledSignature が既に待っているので素取得でよい
            var snapshot: SnapshotResponse
            if firstRead {
                snapshot = try await settledSignature(phase: &phase).snapshot
                // **直前の type のキーボードを、探索が判断する前に待つ**(ロケータ解決の段より先に探索が走るため)。
                // 待たないと、上がる前のキーボード(画面の外の申告)の木で「見えている」と判断して送らず、その後に上がった
                // キーボードの下へ対象が入る(E2EX-iOS xcuitest 入力の種類 S0040: 日本語キーボードは /type の後 約 1.3 秒で上がり、
                // select(#txt_bottom_echo, scroll: .down) が送らずに止まって可視性検証で赤。この Mac で 5/5)
                snapshot = try await consumePendingTypeKeyboardCheck(snapshot, phase: &phase)
                // hideKeyboard の後も同じ(閉じかけのキーボードの木で判断すると、要らない送りや早すぎる停止になる)
                snapshot = try await consumePendingHideKeyboardWait(snapshot, phase: &phase)
                searchBundleID = Self.searchBaselineBundleID(treeSession: snapshot.sessionBundleID, launched: launchedBundleID)
                lastCheckedOwner = snapshot.sessionBundleID
                reconcileLiftedModal(snapshot, searchStep: &searchStep)
                // 起こしたアプリの記録が消えた後(terminateApp / removeApp / home の後)は対象アプリを基準に比べる
                // (基準が無いと門が働かず、ランチャーを払って通知のシェードを開いた = 33周目 amax F1・F2)
                startedOnOther = Self.startOwnerOtherThanLaunched(treeSession: snapshot.sessionBundleID, launched: startBaselineBundleID)
                // 始点の木が、プロセスの居ないアプリに代わって前面へ出た別アプリのものなら、その画面を払わず断る(AppProcessGone)
                if let gone = await appGoneFailure(owner: snapshot.sessionBundleID) { searchReportedAppGoneThisStep = true
                    return ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                              hintJumps: hintJumps, swipes: swipes, appGone: gone)
                }
            } else {
                let start = clock.now
                // **スワイプ直後は必ずキャッシュを捨てて撮る**(Android のみ実費。iOS は素通し)。
                // ブリッジの整定(a11y の静穏待ち)を通っても、**Compose の a11y ツリーは
                // 数十 ms 遅れて公開される** —— 応答時点の素の snapshot が**スワイプ前の位置**を
                // 返す瞬間があり(実測: 4回中2回。素=row_01 / refresh=1=row_06)、
                // 古いツリーで探索を続けると「動かなかった」と誤認する・見つけた要素が直後の
                // 解決で消える(`cannot resolve the locator` として現れる)。
                // 検証系の期限切れ直前の1回とは別で、ここは**毎周払う**必要がある
                snapshot = try await freshSnapshot(.afterOwnMove)
                phase.snapshotMs += Self.ms(clock.now - start)
                // **探索の途中でアプリが落ちたら、そこで止める**(0回目だけの確かめでは、落ちた後もランチャーの上で払い続けて
                // 上向きの払いでシェードを引き下ろし、失敗文はシェードを名指した = 15周目 amax F1)。**割り込みを閉じる前に**見る
                // (落ちた後の別アプリの画面のボタンを、登録した割り込みの処理が押さないように = 0回目と同じ順)。
                // 聞くのは木の持ち主が前の回から替わったときだけ(別のアプリで正当に探す間、毎回プロセスを照会しない)。
                // 生きていれば(システムの画面が一時的に前に出ただけ)従来どおり続ける
                if let base = searchBundleID, !base.isEmpty, let owner = snapshot.sessionBundleID, !owner.isEmpty,
                   owner != base, owner != lastCheckedOwner {
                    lastCheckedOwner = owner
                    if await appGoneFailure(owner: owner) != nil { searchReportedAppGoneThisStep = true
                        return ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                  hintJumps: hintJumps, swipes: swipes,
                                                  appGone: AppProcessGone.messageAfterSearch(
                                                    launched: launchedBundleID ?? base, owner: owner, sentSwipes: swipes))
                    }
                }
                if let closed = modalClosedBySearchResult(snapshot, step: step, base: searchBundleID, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return closed }
            }
            let dismissalsBeforeRead = interruptDismissals.values.reduce(0, +)
            try await dismissInterruption(in: &snapshot, phase: &phase)
            // 割り込みの処理が閉じた物は払いが閉じたのではない(`swipeClosedCoverResult` を掛けない)
            let interruptionClosedThisRead = interruptDismissals.values.reduce(0, +) != dismissalsBeforeRead
            logSearchRead("read r\(attempt + declaredTopRetries)", snapshot, container: Self.searchContentRegion(searchStep, in: snapshot))
            // 明示 scrollFrame を XCUITest の木で解く(DR-241)のは、この周の案内(cover.scope)を作る前
            if firstRead {
                try await rereadWhileModalTreeIsEmpty(&snapshot, phase: &phase)  // 以降の判断(関所・案内)は読み直した木で
                step = await scrollFrameFromXCUITestTree(step, inApp: snapshot,
                                                         vertical: direction == .up || direction == .down, phase: &phase)
                searchStep = step
            }
            cover.hint = Self.coverReportHint(snapshot)
            cover.scope = Self.searchScopeHint(step, snapshot.elements, isAndroid: isAndroid, framework: uiFramework)
            if firstRead { startSnapshot = snapshot }
            // scrollFrame が行(自身は scrollable でない)なら、それを収める容器の中を払う。行は中身と一緒に動いて払う場所が細くなる
            if firstRead, step.scrollFrameRect == nil, let frameLocator = step.scrollFrame,
               let named = ScrollFrameResolution.resolve(frameLocator, in: snapshot, vertical: direction == .up || direction == .down),
               let container = ScrollFrameResolution.enclosingScrollable(of: named, in: snapshot.elements,
                                                                       vertical: direction == .up || direction == .down) {
                step.scrollFrame = nil
                step.scrollFrameRect = container.frame
                searchStep = step
                if pendingScrollFrameNote == nil {
                    pendingScrollFrameNote = ScrollFrameResolution.enclosingScrollableNote(
                        frame: Self.traceRectText(named.frame), container: container)
                }
            }
            if !firstRead, ownerChanged == nil, let base = searchBundleID, !base.isEmpty,
               let owner = snapshot.sessionBundleID, !owner.isEmpty, owner != base, owner != startedOnOther {
                ownerChanged = (owner, attempt + declaredTopRetries)
            }
            // **割り込みの処理の後も木の持ち主が基準のアプリでなく、前面が探索の対象のアプリでないと確かめられたら、そこで止める**
            // (途中で外から HOME を押された探索が、ランチャーの上で 7〜12 回払ってシェードを引き下ろした)。止めるのは前面の照会が
            // 「対象のアプリが居ない」と答えたときだけ(答えない・前面にいる・一時的なシステムの画面は従来どおり続ける)
            if !firstRead, let base = searchBundleID, !base.isEmpty,
               let owner = snapshot.sessionBundleID, !owner.isEmpty, owner != base,
               let front = await frontAppIfSessionAppLeft(base, tree: snapshot) {
                var left = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                              hintJumps: hintJumps, swipes: swipes,
                                              maxTruncatedDuringSearch: truncatedDuringSearch)
                // 持ち主の替わり(`ownerChangeFact` =「戻ってきたかもしれない」)は載せない: 前面に無いと確かめた後なので食い違う
                left.appLeftForeground = front
                return left
            }
            // **同じ顔ぶれの要素が枠だけ違うなら、整定してから比べる**(払いの直後の1枚は端のバウンスの途中かもしれない。全部が収まる一覧を
            // 「まだ動いていた」と読んで maxSwipes まで回り逆走査まで撃っていた。ScrollSearchBounce)。顔ぶれが変わる普通のスクロールには掛からない
            if let earlier = previousSnapshot, searchSignature(earlier) != searchSignature(snapshot),
               ScrollSearchBounce.sameElementsOnlyDisplaced(
                   Self.elementsInside(Self.searchContentRegion(searchStep, in: earlier), earlier.elements),
                   Self.elementsInside(Self.searchContentRegion(searchStep, in: snapshot), snapshot.elements)) {
                snapshot = try await settledSignature(phase: &phase).snapshot
            }
            // **キーボードの実効矩形は周回ごとに引き直す**(整定待ち中に閉じることがある)。
            // hintDrag/slowDrag の viewport クリップと、末尾の keyboardFrame 注記の両方で使う
            let effectiveKeyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame,
                                                              in: snapshot.elements, screen: snapshot.screen).frame
            // **周回ごとに記録する**(最終木では消えている情報。ScrollSearchResult の宣言参照)
            truncatedDuringSearch = max(truncatedDuringSearch, snapshot.truncatedCount)
            if firstRead {
                frameOtherAxis = Self.scrollFrameRunsOtherAxis(step: step, in: snapshot, vertical: direction == .up || direction == .down)
            }
            if let previousSnapshot {
                scrolledContainer = Self.changedContentContainer(before: previousSnapshot,
                                                                 after: snapshot)
                    ?? Self.movedContentContainer(before: previousSnapshot, after: snapshot,
                                                  vertical: direction == .up || direction == .down)
                    ?? scrolledContainer
                scrollTraceContainer = scrolledContainer
            }
            if justSentClipRecovery, let previousSnapshot {
                if !interruptionClosedThisRead, let stopped = clipRecoveryChangedScreenStop(step: step, before: previousSnapshot, after: snapshot, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }  // 割り込みを閉じた読みは閉じた押しの変化かもしれない
                clipRecoveryUnmoved = Self.contentSignature(previousSnapshot.elements) == Self.contentSignature(snapshot.elements) ? clipRecoveryUnmoved + 1 : 0
            }
            justSentClipRecovery = false
            // **1回の移動量が容器を超えると要素を飛び越す**(スクロール探索は行き過ぎた要素を
            // 拾い直さない)。実測して超えていたら次の刻みを詰める。
            //
            // **基準は画面ではなく容器**: 画面の高さを基準にすると、容器は定義上それより小さいので
            // **ほぼ発火しない** —— PT-3.18(f) の実測では SwiftUI は 1 スワイプ 681pt に対し
            // 画面基準の閾値 0.8×874=699pt で素通りする一方、リストの可視高は 492pt =
            // **1.38 倍の超過**(いちばん取りこぼす SUT で無効になる)。
            //
            // **効くのは `scrollFrame` を書いた経路だけ**。刻みを縮める唯一の口は `spanScale` →
            // `scrollPath` で、あちらは領域未指定なら nil を返してブリッジ既定に任せるため。
            // 既定経路の飛び越しをホスト側で塞ぐには座標スワイプを常用するしかなく、それは
            // 2度撤回済み(PT-3.19)。**ここを既定経路へ広げないこと**(例外は飛び越しを観測した後だけ容器の大きさへ切り替える DR-263 = 下の skippedThisRead)
            let vertical = direction == .up || direction == .down
            // 記録に添える移動量(前の回と重なっていたか = 飛び越しの有無を後から読むための測る口。端・飛び越しの判定には使わず、払いの回数の重みにだけ使う)
            var travelTrace = ""
            var skippedThisRead = false
            if let previousSnapshot {
                // searchStep = 払い直した容器を持つ(scroll-redirected-to-container の後は画面ではなくその容器で量る)
                let container = scrollContainer(step: searchStep, in: snapshot, vertical: vertical)
                    .flatMap { ScrollGeometry.intersection($0, snapshot.screen) } ?? snapshot.screen
                let extent = vertical ? container.height : container.width
                if let travel = Self.measuredTravel(before: previousSnapshot, after: snapshot, vertical: vertical) {
                    let moved = Self.measuredTravel(before: previousSnapshot, after: snapshot, vertical: vertical,
                                                    ignoringUnmoved: true) ?? travel
                    let heading = Self.measuredContentDirection(before: previousSnapshot, after: snapshot, vertical: vertical)
                        .map { ", content went \($0)" } ?? ""
                    measuredShiftMax = max(measuredShiftMax, moved)
                    // 共通に残ったのが動かない要素だけで、容器に新しい要素が出た = 中身が入れ替わった(吸着するページャ等)。「moved 0」と書かない
                    let replaced = heading.isEmpty && (Self.contentReplaced(before: previousSnapshot, after: snapshot, region: container)  // ラベルが1つも共通しない読みも飛び越し(`labelsShareNone`)
                        || Self.labelsShareNone(before: previousSnapshot, after: snapshot, region: container))
                    if replaced { contentSkipped = true; skippedThisRead = true }
                    let unmatched = !replaced && heading.isEmpty && Self.labelsChanged(before: previousSnapshot, after: snapshot, region: container)
                    travelTrace = replaced
                        ? " (moved ? of \(Int(saturating: extent.rounded())) — the content was replaced: only elements that did not move"
                            + " are in common with the previous read)"
                        : unmatched
                        ? " (moved ? of \(Int(saturating: extent.rounded())) — the labels in the scroll area changed, but no element that moved"
                            + " could be matched with the previous read)"
                        : " (moved \(Int(saturating: moved.rounded())) of \(Int(saturating: extent.rounded()))\(heading))"
                    // 動いた要素が無い(heading が nil)なら量らない: 容器ぶん以上動いて行が入れ替わった払いは、共通に残るのが動かない要素(容器自身・固定ヘッダ)だけになり「0 動いた」と読める = 1本と数える側(nil)へ倒す
                    if swipeAwaitingWeight, extent > 0, heading != "" {
                        attempt = ScrollSearchBudget.attemptAfterMovedSwipe(
                            attempt: attempt,
                            weight: ScrollSearchBudget.weight(travelRatio: moved / extent, strokeRatio: strokeRatio),
                            credit: &budgetCredit)
                    }
                    if travel > extent * Self.travelCeilingRatio {
                        spanScale = max(Self.minSpanScale, spanScale * Self.spanShrinkFactor)
                    }
                } else {
                    // 前後の両方に identifier の付いた要素があったのに共通のものが無い周だけ数える(id の無い画面は量れない ≠ 入れ替わった)
                    if Self.hasIdentifiedElement(previousSnapshot), Self.hasIdentifiedElement(snapshot) {
                        contentSkipped = true; skippedThisRead = true
                    }
                    travelTrace = Self.labelledFramesUnchanged(before: previousSnapshot, after: snapshot, region: container)  // 鍵の無い木で同じ = 動いていない(r4 imax F4)
                        ? " (moved 0 of \(Int(saturating: extent.rounded())))" : " (moved ? of \(Int(saturating: extent.rounded())) — no element in common with the previous read)"
                }
                swipeAwaitingWeight = false
                // 枠なしの縦の探索で1本が共通の行を残さないほど送った(飛び越した)なら、以後の払いは比べている容器の大きさで撃つ(DR-263)。
                // 既定の払いを常に容器基準にする案は2度撤回(PT-3.19 = 届く距離が縮む)ので、飛び越しを観測した探索だけ。
                // 別の一覧(半分のシート)を避けて払う形(`unframedVisibleBandAboveOtherScrollable`)は枠を立てると避けが外れるので切り替えない
                if skippedThisRead, vertical, step.scrollFrame == nil, step.scrollFrameRect == nil, searchStep.scrollFrameRect == nil,
                   unframedVisibleBandAboveOtherScrollable(step: searchStep, intent: .search, in: snapshot) == nil,
                   let declared = DeclaredScrollEdge.scrollContainerElement(step: searchStep, in: snapshot, vertical: true) {
                    if searchStepBeforeAreaFrames == nil { searchStepBeforeAreaFrames = searchStep }
                    searchStep.scrollFrameRect = declared.frame
                    noteSearchTrace(" a swipe skipped past rows (no row in common with the previous read), so the following swipes"
                        + " use the size of the scroll area \(TapTargetGeometry.describe(declared))")
                }
            }
            // スクロール探索でも type+index フォールバックは誤検知のもとなので使わない
            var traced = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true)
            let resolvedInAppBeforeNarrowing = traced
            // **明示した scrollFrame の部分木の外の一致は、その一覧の行として扱わない**(`matchInsideScrollFrame`)
            if let (element, _) = traced, let narrowed = Self.matchInsideScrollFrame(step, matched: element, in: snapshot) {
                traced = narrowed.match
                if narrowed.match == nil { noteSearchTraceEntry(attempt: attempt + declaredTopRetries, outside: element) }
            }
            // スコープの容器が in-app の木で空の形(CMP の ScrollableTabRow 等)は、探索の各周の解決を XCUITest の木で補う(DR-199)。
            // 撃つ操作の ref は後段(executeAction の解決)が引き直すので、ここは「見つかったか・どこか」だけに使う
            if traced == nil, resolvedInAppBeforeNarrowing == nil,
               let tree = await scopedPresenceTree(step: step, snapshot: snapshot, phase: &phase),
               let found = LocatorResolver.resolve(step: step, in: tree, strictForAssert: true) {
                traced = found
                noteCodesThisStep.insert(.scopeResolvedViaXCUITestTree)
            }
            // 待ちの読み直し(払わずに同じ回を読み直す)は1つにまとめる(長い waitSeconds: で記録が膨らみ、前の回の理由が押し出されないように)。
            // **間に払いがあった回はまとめない** —— 動かなかった払いは同じ回の番号で払い直す(`ScrollSearchBudget`)= 払った本数と記録の数を揃える
            let entry = "round \(attempt + declaredTopRetries): " + (traced.map { Self.traceRectText($0.0.frame) } ?? "not in the tree")
            if !(scrollSearchTrace.last?.hasPrefix(entry) ?? false) || swipes != swipesAtLastTraceEntry {
                scrollSearchTrace.append(entry + travelTrace)
            }
            swipesAtLastTraceEntry = swipes
            if traced == nil { scrollSearchOffscreen = nil; scrollSearchUnderKeyboard = false }
            // 見切れの寄せの直後の読み: 寄せの前の木に居て中心が画面内だった対象が居なくなっていたら事実を控える(失敗文が言う)
            if let sentAt = clipRecoveryTargetBeforeSend, let earlier = clipRecoveryScreenBeforeSend {
                scrollSearchClipRecoveryVanished = ScrollSearchVerdict.clipRecoveryTargetVanished(
                    before: sentAt, screenBefore: earlier, foundAfter: traced != nil)
                clipRecoveryTargetBeforeSend = nil
            } else if traced != nil {
                scrollSearchClipRecoveryVanished = false   // 後の読みで戻った = 失敗の理由ではない
            }
            if traced != nil { targetSeenForward = true }
            if let (element, fallback) = traced {
                // **見つけただけでは足りない**: 画面の縁で見切れている要素は、フレームワークに
                // よっては frame がクランプされて**タップが外れる**(Compose iOS の既知の上流制約)。
                // まだ送れるなら、完全に見えるまでもう1回スワイプする。
                // 1回の移動量が小さいほど「見えた瞬間 = 見切れ位置」で止まるので、
                // 領域指定(scrollFrame)や刻みの細かい設定ほどここに掛かる
                // (実測: CMP で #row_40 が y=829/高さ56 = 下端 885 > 画面 874 で見つかり、
                // タップが別の行に取られた。全画面スワイプでは y=720 で見つかっていた)
                // 領域が指定されていないときは**報告された木から clip 元の祖先**を採る。
                // これが無いと viewport が画面全体になり、容器の外に並ぶ ghost 要素を
                // 「見えている」と判定して探索がそこで止まる(実測: #row_30 が
                // label=nil・y=783 = 容器 230..692 の外で見つかり、タップが飲まれた)
                // 枠なしのステップでキーボード表示中に `scrollContainer` が返す容器(キーボードの上の払いの置き場)は見切れの判定に使わない:
                // 容器の外に固定された見出し(容器の上のエコーの文字)を「はみ出した」と読み、動かない寄せを撃ってから注記していた(Pixel 4a で実測)。
                // キーボードの下はすぐ下の `excludingKeyboard` が別に除く
                let explicitFrame = step.scrollFrame != nil || step.scrollFrameRect != nil
                let containerViewport = ((explicitFrame ? scrollContainer(step: step, in: snapshot,
                                                                         vertical: direction == .up || direction == .down) : nil)
                                ?? Self.searchClipContainer(of: element, in: snapshot.elements,
                                                            inferring: step.containerInference ?? true))
                    .flatMap { ScrollGeometry.intersection($0, snapshot.screen) } ?? snapshot.screen
                // **キーボードの下は見えていない**: 差し引かないと、打った後にキーボードの下へ残った echo を
                // 「見つけた」で止まり、可視性検証が描かれていないと赤にした(E2EX-iOS 入力画面 S0040・XCUITest)
                // **窓を覆う一覧の外の手前の層(シート等)も見えていない**(塗り順のある木だけ。`DragStartFrontLayer`):
                // 外さないと、行の中心がシートの下のまま「収まった」で止まり、寄せの始点もシートの上に乗ってシートを引いた
                let unclipped = ScrollGeometry.intersection(
                    containerViewport, ScrollGeometry.viewport(snapshot.screen, excludingKeyboard: effectiveKeyboard)) ?? containerViewport
                var viewport = DragStartFrontLayer.visibleViewport(unclipped, target: element, in: snapshot.elements,
                    paintOrderIsReal: paintOrderIsReal(snapshot.elements), systemBottomBand: DragStartFrontLayer.bottomSystemBand(
                        of: unclipped, screen: snapshot.screen, isAndroid: isAndroid, pointScale: driver.pointScale))
                // 別の一覧(シート)を避けて払っている間は、その上の帯だけが見えている(塗り順の無い Flutter・CMP でシートの裏の行を見つけたにしない)
                // 対象が別の一覧の中(シートの行)なら帯で切らない(切ると見えているシートの行を見切れと読み、背面を寄せ続けた)
                if avoidingOtherList, let (band, other) = unframedVisibleBandAboveOtherScrollable(step: searchStep, intent: .search, in: snapshot),
                   !other.frame.containsClosed(x: element.frame.centerX, y: element.frame.centerY) {
                    viewport = ScrollGeometry.intersection(viewport, band) ?? viewport
                }
                if let holes = liftedModalFramesThisStep {  // シートの下の行は見切れ = 寄せる
                    viewport = ScrollSearchVerdict.largestUncoveredPiece(of: viewport, holes: holes, spanningAcross: direction == .up || direction == .down)
                        ?? ScrollSearchVerdict.largestUncoveredPiece(of: viewport, holes: holes) ?? viewport }
                // **in-app の自前描画(Compose / Flutter)の送りは path の長さに関係なく a11y の scroll = 1ページ**なので、
                // 見切れを戻す1本が逆側へ飛び越して往復し、予算を使い切った(E2EY-CMP の反転チャット: 容器の外の
                // #msg_40 を8本で拾えず)。この経路では戻しを必ず距離どおりのドラッグで撃つ(下の slowDrag)。
                // 縁にぴったり(浮動小数の差)は見切れと数えない(`TapTargetGeometry.clipTolerance`)。中心が中なら撃つ、にはしない —— 見切れた行の中心を撃つと別の行に当たる(Compose iOS の実測・上の doc)。
                // SwiftUI は含めない(下の +28% は SwiftUI の実測)
                let pagesPerSwipe = typeDriver != nil
                    && AppUIFrameworkQuery.hostsOwnTouches(element, app: uiFramework, renderer: nil) == true
                // **見えている部分へ枠を詰めて出す木(Flutter の in-app)の縁の行**は、枠が丸ごと viewport の中に見えて見切れと読めない。
                // 縁に付き背の高い兄弟が2つ以上ある形(`flushClipEstimate`)は、切られる前の枠の推定で
                // 以降の見切れの判定・向き・量を決める(寄せの部品は既存のまま)
                let flushEstimate = treeTrimsFramesToVisibleSlice
                    ? TapTargetGeometry.flushClipEstimate(of: viewport, element: element, in: snapshot.elements) : nil
                let clipSubject = flushEstimate ?? element
                // 探索軸と直交する向きだけの見切れ(縦の一覧の中の横の棚)は探索軸の送りでは直らない = 寄せずに見つかったにする(中心は容器の中 = 撃てる)
                // 中心が直交する向きの外の形(`visibleFloor`)は検証・中心を撃つ操作の探索に効かせない(`searchLeavesAcrossClip`)。中心が容器の中なら全ステップで見つかった
                let clippedOnlyAcross = TapTargetGeometry.isClippedOnlyAcrossSearchAxis(clipSubject.frame, container: viewport, vertical: vertical, visibleFloor: searchLeavesAcrossClip(step) ? TapTargetGeometry.minimumVisibleTapExtent * driver.pointScale : nil)
                    && TapTargetGeometry.tapReachesAcrossClippedTarget(element, in: snapshot.elements, inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                if clippedOnlyAcross { noteSearchTrace(" clipped across the search axis by \(Self.traceRectText(viewport)) (left as found)") }
                if attempt < maxSwipes, !clippedOnlyAcross, DeclaredScrollEdge.namedContainerOnOtherAxis(step: searchStep, in: snapshot, vertical: vertical) == nil,  // 別の軸と申告した容器へ寄せを撃たない(見えている対象は見つかったまま)
                   clipRecoveryUnmoved < Self.unmovedRoundsToStopSearch,
                   Self.isClippedByViewport(clipSubject, screen: viewport) {
                    if vertical, scrollSearchTargetShelf == nil { scrollSearchTargetShelf = Self.holdingHorizontalShelf(of: element, in: snapshot) }
                    noteSearchTrace(" clipped by \(Self.traceRectText(viewport))"
                        + (flushEstimate != nil ? " (flush-clipped, estimated full frame \(Self.traceRectText(clipSubject.frame)))" : ""))
                    // 寄せる前にも関所を通す(木に居て見切れた対象は触れられない側の関所を通らず、モーダルの上で寄せを撃っていた。`modalGateOnce`)
                    if let refusal = try await modalGateOnce(&modalGateChecked, firstRead: firstRead, snapshot, step: step, searchStep: &searchStep,
                                                             vertical: vertical, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return refusal }
                    // **寄せる前にも fail-fast を通す**(未検出側と同じ判定)。ここを飛ばすと
                    // 解決できない明示 scrollFrame のまま viewport が画面全体へ落ち、寄せの1本が
                    // 文書化した「1本も振らない」を素通りして全画面スワイプになる
                    if await scrollFrameGone(&step, in: snapshot, swipesSent: swipes, phase: &phase) {
                        var missing = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                         hintJumps: hintJumps, swipes: swipes,
                                                         scrollFrameMissing: true,
                                                         maxTruncatedDuringSearch: truncatedDuringSearch)
                        missing.scrollFrameTypeAdvice = Self.scrollFrameTypeAdvice(step, in: snapshot)
                        return missing
                    }
                    // **行き過ぎた側なら逆へ送る**(recoveryDirection 参照)。探索方向のまま
                    // 送り続けると、既に通り過ぎた要素は遠ざかるだけで永久に可視域へ戻らない
                    // 関所を外した回はドラッグを撃たず、聞いた容器の中の払い(`searchStep` の軌跡)で寄せる。軌跡が無ければ止める
                    var recovery = liftedModalFramesThisStep != nil ? searchStep : step
                    let back = Self.recoveryDirection(for: clipSubject, container: viewport,
                                                      searching: direction)
                    recovery.direction = back.rawValue
                    let path = scrollPath(step: recovery, intent: .search, in: snapshot).map { p in liftedModalFramesThisStep == nil ? p : Self.shortenedNudge(
                        p, distance: Self.clipRecoveryJump(for: clipSubject, viewport: viewport, finger: back).map { max(abs($0), Self.clipRecoveryMinimumJump) } ?? .infinity) }
                    if path == nil, let stopped = liftedNoPathRefusal(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                    // **path が無い(= 全幅フリングになる)既定経路だけ**、必要距離の遅いドラッグで
                    // 寄せる(clipRecoveryJump 参照。フリングは逆側へ再飛び越しして往復振動する)。
                    // scrollFrame あり = path は元々容器基準の短い送りなので置き換えない
                    // (置き換えると SwiftUI で +28% の実退行。92s/72s の A/B で確定)。
                    // ジャンプ量 40pt 未満は嘘 frame(クランプ)の兆候なので通常のスワイプへ
                    // 1ページの払いよりは、小さな量を広げて寄せるほうが近い(dragGesture は 50 以下を撃たない)
                    // **中心が中・片方の縁だけで少しはみ出した回も広げる**: 払いへ落とすと約1ページ動いて反対の縁へ
                    // 飛び越し、次の回も少しはみ出して払いへ落ちる往復で maxSwipes を使い切った(E2EY-iOS の高さの揃わない
                    // グリッドの XCUITest: はみ出し 5pt / 3pt → 寄せ 29 / 27 → 払い。8/8 赤)
                    // **この形は path があっても(scrollFrame・推定した容器)ドラッグで寄せる**: path の送りも XCUITest では
                    // 慣性で容器幅以上流れ、横の棚(容器 370pt・カード 140pt)で 268 → -50 → 333 → -48 と往復した(xcuitest の
                    // E2EY-iOS の入れ子スクロール 9 回中 2 回)。下の +28% は寄せ全体を置き換えた版の値
                    let oneEdgeCentreInside = TapTargetGeometry.isClippedAtOneEdgeWithCentreInside(
                        clipSubject.frame, container: viewport, vertical: back == .up || back == .down)
                    let widened = pagesPerSwipe || oneEdgeCentreInside
                    slowDragRefusedBesidePressables = false  // この寄せで slowDrag を呼んだ回の結果だけを読む(前の周・前のステップの true を持ち越さない)
                    if liftedModalFramesThisStep == nil, path == nil || pagesPerSwipe || oneEdgeCentreInside,
                       let raw = Self.clipRecoveryJump(for: clipSubject, viewport: viewport, finger: back),
                       case let jump = widened ? (raw < 0 ? -1 : 1) * max(abs(raw), Self.clipRecoveryMinimumJump) : raw,
                       abs(jump) >= 40,
                       // **キーボードを避けて掴む**: slowDrag は渡した container を自分の viewport にも使う(始点・終点の両方)ので事前に帯を切り落とす
                       await slowDrag(jump: jump,
                                      container: keyboardAvoidingViewport(viewport, screen: snapshot.screen,
                                                                              keyboard: effectiveKeyboard),
                                      screen: snapshot.screen,
                                      vertical: back == .up || back == .down,
                                      avoidingPressablesIn: snapshot.elements, refusingStartBesidePressables: !contentEverMoved, phase: &phase) {
                        // 寄せの1本も**撃った数と比較材料に載せる**(載せないと「2周不変で打ち切り」と弾切れ後の逆走査が寄せの周回で効かない)
                        swipes += 1
                        scrollTraceLastSend = "clip-recovery-drag"
                        clipRecoverySent += 1
                        clipRecoveryTargetBeforeSend = element; clipRecoveryScreenBeforeSend = snapshot.screen
                        leftInertia = true
                        previousSnapshot = snapshot
                        justSentClipRecovery = true
                        continue
                    }
                    // **押せる要素の脇で断った回は払いへ落とさない**(払いの始点は確かめない = 隣のボタンの押下。再生ケース oi631)。見つかったにできなければ下で止める
                    if slowDragRefusedBesidePressables {
                        noteSearchTrace(" clip recovery not sent (the drag start would be beside a pressable element)")
                        dragRefusedBesidePressables = true
                    } else {
                        let finger = FTSwipeDirection(rawValue: recovery.direction ?? "") ?? direction
                        let swipedViaXCUITest = try await swipeWithFallback(finger, intent: .search,
                                                                            path: path,
                                                                            guardingKeyboardIn: snapshot, step: step,
                                                                            phase: &phase)
                        if swipedViaXCUITest { viaXCUITest = true }
                        if !swipeLeavesNoInertia(swipedViaXCUITest: swipedViaXCUITest) { leftInertia = true }
                        swipes += 1
                        scrollTraceLastSend = "clip-recovery-swipe"
                        clipRecoverySent += 1
                        clipRecoveryTargetBeforeSend = element; clipRecoveryScreenBeforeSend = snapshot.screen
                        previousSnapshot = snapshot
                        justSentClipRecovery = true
                        continue
                    }
                }
                // **進む先の縁に付いている = 枠が見えている部分へ切り詰められている**ことがある(Android の Flutter は
                // 画面の外にはみ出した要素の枠を見えている幅へ詰めて出すので、上の見切れの判定で分からない。実測: E2EY-Flutter の
                // #card_0_14 が右端に 18px だけ出た所で見つかったとし、その中心 = 右端の戻るの帯を撃って飲まれた。並列で 5/5)。
                // 同じ向きへ1回だけ、**容器の半分の距離を慣性の出ない遅いドラッグで**送り直す(縁から出始めた要素の先頭は中央までしか
                // 動かない = 飛び越さない)。探索の払いで送ると慣性で反対側の縁の外まで流れ、以後は遠ざかる向きに送り続けて見つからなかった
                // (E2EY-RN の XCUITest と Android の横向きで実測)。ドラッグが撃てなければ送らずに従来どおり見つかったとする。
                // in-app の 1 ページ送り(pagesPerSwipe)は除く(1本で1ページ動くので、半分の距離の寄せにならない)
                // **見えている厚みが指で押せる大きさ未満のときだけ**(`leadingEdgeNudgeMinVisiblePt`)。Android はどのフレームワークでも
                // 見切れた行の枠を見えている部分へ詰めるので、縁に付いただけで送ると探索のたびに遅いドラッグ(最大 3 秒)を払う。
                // 押せる大きさが見えていれば人もそのまま押す(RN の XCUITest の 140pt のカードは縁に付いていても押せる)
                let alongVertical = direction == .up || direction == .down
                if attempt < maxSwipes, !leadingEdgeNudged, !pagesPerSwipe, DeclaredScrollEdge.namedContainerOnOtherAxis(step: searchStep, in: snapshot, vertical: vertical) == nil,
                   ScrollGeometry.touchesLeadingEdge(element.frame, viewport: viewport, finger: direction),
                   (alongVertical ? element.frame.height : element.frame.width)
                       < Self.leadingEdgeNudgeMinVisiblePt * driver.pointScale {
                    // 寄せる前にも関所を通す(木に居て見切れた対象は触れられない側の関所を通らず、モーダルの上で寄せを撃っていた。`modalGateOnce`)
                    if let refusal = try await modalGateOnce(&modalGateChecked, firstRead: firstRead, snapshot, step: step, searchStep: &searchStep,
                                                             vertical: vertical, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return refusal }
                    leadingEdgeNudged = true
                    let extent = alongVertical ? viewport.height : viewport.width
                    let jump = (direction == .up || direction == .left ? 1.0 : -1.0) * extent * Self.leadingEdgeNudgeRatio
                    // 関所を外した回はドラッグの代わりに聞いた容器の中の払いを同じ向きへ1本(軌跡が無ければ止める)
                    let liftedPath = liftedModalFramesThisStep != nil ? scrollPath(step: searchStep, intent: .search, in: snapshot).map { Self.shortenedNudge($0, distance: abs(jump)) } : nil
                    if liftedPath == nil, let stopped = liftedNoPathRefusal(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                    var nudged = false
                    slowDragRefusedBesidePressables = false  // 寄せの領域が取れず slowDrag を呼ばない回に、前の true を読まない
                    if let liftedPath {
                        let viaX = try await swipeWithFallback(direction, intent: .search, path: liftedPath, guardingKeyboardIn: snapshot, step: searchStep, phase: &phase)
                        if viaX { viaXCUITest = true }
                        if !swipeLeavesNoInertia(swipedViaXCUITest: viaX) { leftInertia = true }
                        nudged = true
                    } else if let nudgeArea = await nudgeDragArea(for: element, in: snapshot, viewport: keyboardAvoidingViewport(viewport, screen: snapshot.screen, keyboard: effectiveKeyboard)),
                              await slowDrag(jump: jump, container: nudgeArea,
                                             screen: snapshot.screen, vertical: alongVertical,
                                             avoidingPressablesIn: snapshot.elements, refusingStartBesidePressables: !contentEverMoved, phase: &phase) {
                        leftInertia = true; nudged = true
                    } else if slowDragRefusedBesidePressables {
                        // 押せる要素の脇で断った回は撃たない(再生ケース oi631)。見つかったにできなければ下で止める
                        noteSearchTrace(" leading-edge nudge not sent (the drag start would be beside a pressable element)")
                        dragRefusedBesidePressables = true
                    }
                    if nudged { swipes += 1; scrollTraceLastSend = "leading-edge-nudge"; previousSnapshot = snapshot; continue }
                }
                // **木に居ること ≠ 画面に居ること**: 中心が**画面**の外なら「見つかった」に
                // しない(下の未検出経路へ合流)。**効くのは弾切れの周回だけ** —— それ以外は上の
                // isClippedByViewport が先に寄せに行く。
                // **isClippedByViewport と同じサイズ免除が要る**(offscreenScrollGateAdvisory 参照):
                // ビューポートより大きい/ゼロサイズの要素は isClippedByViewport が false を返し
                // 続けるので、免除しないとゲートだけが弾切れ前から found を拒否し、探索方向へ
                // 進むたび遠ざかる(縦3000pt の要素で確認)。
                // **基準は viewport(容器)ではなく screen**: 容器の外だが画面には映っている
                // ghost は、掴み直し + `RefGuard` の警告つきタップという既存の設計で扱う
                // (ここで failed にすると、その警告が拒否へ格上げされて
                // `testTapAfterSearchNotesWhenTheGhostPersists` の経路ごと消える)。
                // 見切れ(中心は画面内)も同じ理由で found のまま —— タップは通る。
                // 判定は MCP の ⚠️offscreen と共有(TapTargetGeometry.offscreenScrollGateAdvisory)
                // **触る操作は、容器の外で縁に接しない覆い(ナビゲーションバー)の下に潜った対象を「見つかった」にしない**
                // (利用者が向きを書いている。そのまま撃つと覆いに当たり、何も起きないまま ok になる。
                // 送って外れなければ弾切れの失敗で断る = 撃たない。coveredOutsideContainerBeyondOneLift の doc)
                // 覆い・外側の一覧・送れば外れる側の縁のバーの下に中心がある対象は見つかったにしない(`searchTouchBlock`)
                let buriedCover = searchTouchBlock(element, step: step, in: snapshot)
                let buriedUnderBar = buriedCover != nil
                if let buriedCover {
                    scrollSearchBuriedCover = buriedCover; noteSearchTrace(" under \(buriedCover)")
                    // 覆いの正体が外側の一覧による見切れなら、対処は覆いを閉じることではなく棚を横へ送ること(`touchBlock` の分岐の順と同じ)
                    scrollSearchBuriedByOuterList = (step.containerInference ?? true)
                        && TapTargetGeometry.clippedByOuterScroller(element, in: snapshot.elements, screen: snapshot.screen, scale: driver.pointScale) != nil
                        && !(paintOrderIsReal(snapshot.elements) && TapTargetGeometry.coveredOutsideContainerBeyondOneLift(
                            element, in: snapshot.elements, screen: snapshot.screen, inferring: true) != nil)
                    if scrollSearchBuriedByOuterList { scrollSearchTargetShelf = Self.holdingHorizontalShelf(of: element, in: snapshot) }
                }
                // **同じ点へ潰れた送り残し(`OcclusionGeometry.stackedRefs`)は見つかったにしない**: 描かれていない行の座標で、
                // 撃つ前の断り(`StepExecutor+Actions` の stacked)は撃たずに断る。ここで見つかったにすると1度も払わずに止まり、
                // ft_scroll_to は「NOT hittable」、tap(scroll:) は「scrollTo せよ」と言う袋小路になった(iOS の連絡先の編集フォーム・
                // 3件)。送れば実際の枠を持つ(素の swipe で届いた)
                let stackedClamp = OcclusionGeometry.stackedRefs(snapshot.elements).contains(element.ref)
                if stackedClamp { noteSearchTrace(" stacked onto the same spot as other rows (not drawn there)") }
                // **中心がソフトキーボードの下の対象は見つかったにしない**(撃つ前の「キーボードの下」の断りと同じ
                // `keyboardCoveredAdvisory`)。容器の外に固定された要素(タブ・フッター)は寄せても動かず、見切れの注記つきで ✅ になっていた。
                // 失敗へ落ちた回は下のキーボードを閉じて探し直す段が拾う
                let underKeyboard = TapTargetGeometry.keyboardCoveredAdvisory(element, keyboardFrame: effectiveKeyboard) != nil
                scrollSearchUnderKeyboard = underKeyboard; if underKeyboard { noteSearchTrace(" under the soft keyboard") }
                let offscreen = TapTargetGeometry.isOffscreenForSearch(element, in: snapshot.elements, screen: snapshot.screen, vertical: direction == .up || direction == .down, leavesAcrossClip: searchLeavesAcrossClip(step), inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                scrollSearchOffscreen = offscreen ? (element.frame, snapshot.screen) : nil
                if attempt > 0, swipes > 0, !interruptionClosedThisRead, let previousSnapshot,
                   let closed = swipeClosedCoverResult(step: step, element: element, before: previousSnapshot, after: snapshot,
                                                       viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return closed }
                if !buriedUnderBar, !stackedClamp, !underKeyboard, !offscreen {
                    // **スワイプしたなら静止を待つ**(空打ち→静止待ちの順。settleAfterFind 参照)。
                    // スワイプしていない周回(attempt == 0)は静止しているので追加コストを払わない
                    if attempt > 0 {
                        settleCapped = try await settleAfterFind(step: step, element: element,
                                                                 snapshot: snapshot, afterInertialMove: leftInertia, returnsDrift: true,
                                                                 phase: &phase)
                    }
                    // **整定の待ちが上限で切れた回は、撮り直した木でまだ見えていて触れるときだけ見つかったにする**(見つけた時点の木で ok にすると
                    // 対象が固定領域の裏へ流れたまま返った = CMP の隠れるバーの scrollTo)。見えなければ探索を続ける。整定した回には読みを足さない
                    var confirmed: ElementInfo? = element
                    if settleCapped {
                        let after = try await freshSnapshot(.afterOwnMove)
                        confirmed = LocatorResolver.resolve(step: step, in: after, strictForAssert: true).map(\.0).flatMap { again in
                            !TapTargetGeometry.isOffscreenForSearch(again, in: after.elements, screen: after.screen, vertical: direction == .up || direction == .down, leavesAcrossClip: searchLeavesAcrossClip(step), inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                                && searchTouchBlock(again, step: step, in: after) == nil ? again : nil
                        }
                        if confirmed != nil { snapshot = after } else { noteSearchTrace(" the settle wait was cut off and the re-read did not show it touchable") }
                    }
                    // 成功時も swipes を載せる(MCP の ft_scroll_to が所要時間の内訳へ「何本振って辿り着いたか」を出す)
                    if let confirmed {
                        var found = ScrollSearchResult(found: true, fallback: fallback, viaXCUITest: viaXCUITest,
                                                       hintJumps: hintJumps, settleCapped: settleCapped,
                                                       swipes: swipes,
                                                       maxTruncatedDuringSearch: truncatedDuringSearch,
                                                       element: confirmed)
                        found.contentEverMoved = contentEverMoved  // 撃つ前の断りの文が読む。見つけた読みは下の動きの比較より前に返るので直前の読みと比べる
                            || previousSnapshot.map { searchSignature($0) != searchSignature(snapshot) } == true
                        // 寄せを撃ったのに、見つけた時点でもまだ容器の縁をはみ出している(合否は変えない = 警告)。直交する向きだけの見切れは寄せなしでも言う
                        let acrossOnly = TapTargetGeometry.isClippedOnlyAcrossSearchAxis(confirmed.frame, container: viewport, vertical: vertical, visibleFloor: TapTargetGeometry.minimumVisibleTapExtent * driver.pointScale)
                            && TapTargetGeometry.tapReachesAcrossClippedTarget(confirmed, in: snapshot.elements, inferring: searchStep.containerInference ?? true, scale: driver.pointScale)
                        if clipRecoverySent > 0 || acrossOnly, Self.isClippedByViewport(confirmed, screen: viewport) {
                            found.clipRecoveryUnresolved = Self.clipRecoveryUnresolvedNote(
                                element: confirmed, viewport: viewport, sent: clipRecoverySent, acrossSearchAxisOnly: acrossOnly, vertical: vertical)
                        }
                        return found
                    }
                }
                if dragRefusedBesidePressables { return refusedDragStop(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) }  // 探索の払いも始点を確かめない = 撃たずに止める
            }
                // **始点の木が起こしたアプリでなく別のアプリのものなら、1本も払わずに断る**(見えている対象は上で返した後。撃つとランチャーの上の送りが通知のシェードを開いた)。
            // 断り文は appGone に載せる = 「対象の有無を確かめていない」扱い(searchStoppedWithoutLooking)に乗る
            if firstRead, attempt < maxSwipes, let owner = startedOnOther, let launched = startBaselineBundleID {
                return ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                          hintJumps: hintJumps, swipes: swipes,
                                          startedOnOtherApp: (owner, launched),
                                          appGone: Self.startedOnOtherAppRefusal((owner, launched)))
            }
            // **素のラベルが無く同じ文字の id が画面に在るなら、払わずに断る**(始点の木で分かる事実。払うと 18 秒かけて同じことを言う)
            if firstRead, let locator = step.locator,
               let refusal = LocatorResolver.idWrittenAsLabelRefusal(for: locator, fallbacks: step.fallbacks, in: snapshot.elements) {
                var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
                result.immediateRefusal = refusal
                return result
            }
            // **モーダルの関所**(対象に触れられずモーダルが開いていて、送る先がモーダルの外なら払わずに断る。`modalGateRefusal`)
            if let refusal = try await modalGateOnce(&modalGateChecked, firstRead: firstRead, snapshot, step: step, searchStep: &searchStep,
                                                     vertical: vertical, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes,
                                                     searchSwipe: true) { return refusal }
            if firstRead, let stopped = declaredOtherAxisStop(step: searchStep, in: snapshot, vertical: vertical, viaXCUITest: viaXCUITest) { return stopped }  // 名指しの容器が申告で別の軸 = 何も撃たずに断る(寄せのドラッグより前)
            // **横の探索で枠がほとんど窓の外なら、先に外側の縦の容器を送って枠を窓へ入れる**
            // (見えている帯が低いと横の払いが画面の縁に乗る。`ScrollGeometry.bringIntoView`)。
            // 探索の払いを1本も撃っていない間だけ・上限 2 回。外側が無ければ従来どおり探索する
            if !vertical, bringIntoViewDrags < 2, swipes == bringIntoViewDrags,
               step.scrollFrame != nil || step.scrollFrameRect != nil,
               let frame = scrollContainer(step: step, in: snapshot, vertical: false),
               let reach = ScrollGeometry.bringIntoView(
                   frame: frame,
                   screen: ScrollGeometry.viewport(snapshot.screen, excludingKeyboard: effectiveKeyboard),
                   elements: snapshot.elements),
               await slowDrag(jump: reach.jump, container: reach.outer, screen: snapshot.screen, vertical: true, phase: &phase) {
                bringIntoViewDrags += 1
                leftInertia = true
                swipes += 1
                scrollTraceLastSend = "bring-into-view-drag"
                previousSnapshot = snapshot
                if pendingScrollFrameNote == nil {
                    pendingScrollFrameNote = "the scrollFrame was mostly off-screen, so the enclosing"
                        + " scroll area was moved first to bring it into view"
                }
                continue
            }
            // **最後の周回は送らないが、直前の1本が動かしたかは比べる**(読みはもう撮ってある = 費用ゼロ)。
            // 比べないと maxSwipes: 1 で1本が動いて対象を通り過ぎた探索を「1度も動かなかった」と読み、弾切れの逆走査を撃たない
            if attempt == maxSwipes, let earlier = previousSnapshot {
                lastSwipeMoved = searchSignature(earlier) != searchSignature(snapshot)
                // 「まだ動いていた(maxSwipes を上げよ)」の文言だけは止まる間際の揺れを数えない(`ScrollMotionEvidence`)。逆走査の門(contentEverMoved)は署名のまま
                lastSwipeMovedBeyondJitter = lastSwipeMoved
                    && ScrollMotionEvidence.moved(before: earlier.elements, after: snapshot.elements, pointScale: driver.pointScale)
                if lastSwipeMoved {
                    contentEverMoved = true
                    previousSnapshot = snapshot
                }
                // キーボードが縦の一覧の下端を押さえたまま最後の払いでもまだ動いていたら、1回だけ閉じて本数を数え直す(`closeKeyboardHoldingMovingList`)
                if lastSwipeMovedBeyondJitter, vertical, !keyboardRetryTried, startedOnOther == nil {
                    switch try await closeKeyboardHoldingMovingList(step: step, snapshot: snapshot, keyboard: effectiveKeyboard,
                                                                    swept: scrolledContainer, viaXCUITest: viaXCUITest, hintJumps: hintJumps,
                                                                    swipes: swipes, phase: &phase) {
                    case .notApplicable: break
                    case .stopped(let stopped): return stopped
                    case .notClosed(let extent, let tried): keyboardRetryTried = true; keyboardHeldAreaNotClosed = (extent, tried)
                    case .startedOver(let after):
                        // 途中で立てた枠(払い直しの容器・DR-263 の飛び越し)は縮んだ一覧の矩形 = 閉じた後は立てる前へ戻す
                        // (`step` へ戻さない: Android の自分のダイアログの関所が固定した枠 = `ownDialogSearchGate` は1度しか決めない)
                        keyboardRetryTried = true; keyboardClosedAndRecounted = true
                        if let base = searchStepBeforeAreaFrames { searchStep = base; searchStepBeforeAreaFrames = nil }
                        previousSnapshot = after; unmovedRounds = 0; attempt = 0; budgetCredit = 0
                        continue
                    }
                }
            }
            if attempt < maxSwipes {
                // **明示 scrollFrame が解決できないなら、ここで打ち切る(1本も振らない)**。
                // 空振りしたまま全画面スワイプへ黙って退化すると、カード上のボタン等
                // 無関係な要素を発火させ得る(Apple マップの実害: 申告した
                // #MUScrollableStackView が次の瞬間ツリーから落ち、退化したスワイプが
                // カードの「計画」ボタンを叩いて画面遷移した)。**探索中に容器が消えた場合も同型**
                // なので、初回だけでなく毎周チェックする。
                // **scrollContainer ではなく Self.scrollFrameUnresolved で判定する**
                // (scrollContainer は殺しスイッチ時に常に nil を返すため、それをそのまま使うと
                // legacy 指定時に「セレクタが実在するのに matched nothing」と誤検知する)
                if await scrollFrameGone(&step, in: snapshot, swipesSent: swipes, phase: &phase) {
                    var missing = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                     hintJumps: hintJumps, swipes: swipes,
                                                     scrollFrameMissing: true,
                                                     maxTruncatedDuringSearch: truncatedDuringSearch)
                    // 容器が消えた理由が「前面を奪われた(消灯・シェード・別のアプリ)」なら、それを言う(払いを送った後だけ)
                    missing.scrollFrameTypeAdvice = Self.scrollFrameTypeAdvice(step, in: snapshot)
                    if swipes > 0 { missing.appLeftForeground = await frontAppIfSessionAppLeft(searchBundleID, tree: snapshot) }
                    return missing
                }
                // XCUITest の木で引き直した枠(DR-241)は、比べる範囲の側にも写す
                if scrollFrameViaXCUITestTreeThisStep != nil { searchStep.scrollFrameRect = step.scrollFrameRect }
                // **探索の途中で画面の大きさが変わった(端末が回った)なら、端とは言わず止める**:
                // 木の座標系が替わると容器・始点の前提が崩れ、動かないのは端ではなく払いが届かないため
                if let earlier = previousSnapshot, earlier.screen != snapshot.screen {
                    var turned = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                    hintJumps: hintJumps, swipes: swipes,
                                                    maxTruncatedDuringSearch: truncatedDuringSearch)
                    turned.screenResized = true
                    return turned
                }
                // 端は木の署名(2回の不変と猶予)で確かめる。払う前の申告で止めるのは行の順で反転チャットと分かれる上端だけ(`searchStartsAtDeclaredTop`)
                if previousSnapshot.map({ searchSignature($0) == searchSignature(snapshot) }) ?? false {
                    unmovedRounds += 1
                    previousSwipeMoved = false
                    // **最後に動いてから `edgeClaimGraceAfterMove` 経つまでは打ち切らず、残りを待って
                    // もう1本送る**(scrollToEdge と同じ猶予)。末尾に着いてから続きを読み込む一覧は、
                    // 読み込むまで「動かない」に見える(実測: SwiftUI の無限スクロールが loaded=40 で
                    // 打ち切られた。読み込みは末尾到達の 0.8 秒後)。待った後の周回がまた動かなければ打ち切る
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch, let lastMoveAt,
                       clock.now - lastMoveAt < Self.edgeClaimGraceAfterMove {
                        let waitStart = clock.now
                        try await Task.sleep(for: Self.edgeClaimGraceAfterMove - (clock.now - lastMoveAt))
                        phase.waitMs += Self.ms(clock.now - waitStart)
                        unmovedRounds = Self.unmovedRoundsToStopSearch - 1
                    }
                    // **利用者が `waitSeconds:` を書いたのに何も動かないままなら、その予算の間は端と確定しない**
                    // (読み込み中の骨組みの一覧は数秒後に伸びる。1.5 秒で「何も動かない」と断ると予算を使い切らずに赤になった)。
                    // 書かれていなければ従来どおり(既定の待ちで毎回の失敗探索を遅くしない)。
                    // **動いた後に端へ着いた探索も、書かれた予算の間は端と確定しない**(末尾で遅れて出る要素 = 読み込みの後の「再試行」を
                    // 待つ。人は末尾で読み込みを待つ)。起点は端に着いた最初の時刻(探索に費やした時間を予算から引かない)。
                    // 動かなかった探索は従来どおり探索の開始から数える
                    // **唯一の容器の中での払い直しがまだ撃てるなら、書かれた予算を待つ前に撃つ**(下の打ち切りの段の払い直し)。
                    // 先に待つと、既定の払いが届かない形(SwiftUI の半分のシートの中の行)で select / exist だけが予算(既定 5 秒)を
                    // 待ってから容器の中へ送り直していた(tap は予算が無いので待たない)。払い直しが動かなければ予算の待ちへ戻る
                    // **別の一覧(半分に開いたシート)を避けて比べる一覧の帯を払っていて、その一覧が端に着いた**なら、端とは言わず既定の払い
                    // (始点がシートの中 = シートの一覧を送る)へ戻す。対象がシートの中の先にある画面のため。戻すのは1回だけ。
                    // 逆の順(シートを先に送る)は不可: Flutter のシートは中の一覧を送ると全面まで伸び、背面の一覧を覆い切った(Pixel 4a で実測)
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch, avoidingOtherList,
                       unframedSwipeAvoidingOtherScrollable(step: searchStep, intent: .search, in: snapshot) != nil {
                        avoidingOtherList = false
                        unmovedRounds = 0
                        noteSearchTrace(" the searched list stopped moving while swiped above another scroll area — swiping from the default start (inside that area) instead")
                    }
                    let redirectPending = !containerRedirectTried && !contentEverMoved && step.scrollFrame == nil
                        && step.scrollFrameRect == nil && !KeyboardWait.isShown(snapshot)
                        && ContainerGeometry.uniqueListContainer(in: snapshot, vertical: vertical) != nil
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch, !redirectPending, let budget = Self.endWaitBudget(stepTimeout: step.timeout, action: step.action, defaultTimeout: tunables.defaultTimeout),
                       clock.now - Self.endWaitStart(contentEverMoved: contentEverMoved, searchStart: searchStart,
                                                     firstEndClaim: &firstEndClaim, now: clock.now) < .seconds(budget) {
                        let waitStart = clock.now
                        try await Task.sleep(for: Self.unmovedBudgetPollInterval)
                        phase.waitMs += Self.ms(clock.now - waitStart)
                        unmovedRounds = Self.unmovedRoundsToStopSearch - 1
                        // **待ちの周回は払わず、払いの回数(maxSwipes)にも数えない**(数えると 0.5 秒ごとに1本ずつ食い、書かれた待ちより
                        // 先に尽きる)。払わないのは: 上端で払うと引っ張って更新が走る・待つ前に読んだ古い木で払うと待つ間に出た行を飛ばす。
                        // 引っ張って読む一覧は、待ちに入る前の端の払い(unmovedRoundsToStopSearch 本)で読み込みが始まっている。
                        // 木はこの周回の頭で撮ったもの = 次の周回の比較の基準(変われば上の else が動いたと読む)
                        previousSnapshot = snapshot
                        attempt -= 1
                        continue
                    }
                    if unmovedRounds >= Self.unmovedRoundsToStopSearch {
                        // **打ち切る前に整定まで待って確かめる**(Flutter/Android で
                        // 誤発火): a11y ツリーは遅れて公開されるので、**動いている最中でも
                        // 2周続けて同じ木**が返ることがある。`settledSignature` は
                        // キャッシュを捨てて連続2回一致まで待つので、遅れと停止を区別できる。
                        // 費用は打ち切る局面の1回だけ(正常系には掛からない)
                        let confirmed = try await settledSignature(phase: &phase)
                        if searchSignature(confirmed.snapshot)
                            != searchSignature(snapshot) {
                            snapshot = confirmed.snapshot
                            previousSnapshot = snapshot
                            unmovedRounds = 0
                            contentEverMoved = true
                            continue
                        }
                        // **前面を奪われていたなら、端とは言わず、展開も逆走査も撃たない**(別のアプリの上へ払い続けない)。
                        // 木が変わらない = 端、は自アプリが前面に居る間だけ成り立つ。確かめるのは打ち切る局面の1回だけ
                        if let front = await frontAppIfSessionAppLeft(searchBundleID ?? snapshot.sessionBundleID, tree: snapshot) {
                            var left = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                                          hintJumps: hintJumps, swipes: swipes,
                                                          maxTruncatedDuringSearch: truncatedDuringSearch)
                            left.appLeftForeground = front
                            return left
                        }
                        // シート展開ヒントは対象の容器がボトムシートの幾何に合い、かつシートの材料が木にあるときだけ(`SheetGeometry.isPlausibleSheet`)。
                        // scrollFrame 未指定でも判定する: 半開きシートの中で止まる形は指定の有無に関係なく起きる(Apple マップの経路手順)
                        let containerIsPartialHeight = scrollContainer(
                            step: step, in: snapshot, vertical: vertical)
                            .map { SheetGeometry.isPlausibleSheet(frame: $0, in: snapshot) }
                            ?? SheetGeometry.declaredSheetExists(in: snapshot)
                        // **半開きシートの中で1度も動かなかったら、1回だけシートを広げて探し直す**(sheetExpandDrag の doc)
                        // 容器は scrollFrame で指した物だけ(scrollContainer は未指定なら nil・キーボードが出ていれば画面全体 =
                        // シートの幾何に合わない)= 利用者が指していない画面は動かさない
                        let bottomGestureBand = isAndroid ? (await driver.backGestureEdgeWidths())?.bottom ?? 0 : 0
                        if !sheetExpandTried, !contentEverMoved, direction == .up, !defersPartialSheetRecovery, liftedModalFramesThisStep == nil,
                           let frame = scrollContainer(step: step, in: confirmed.snapshot, vertical: true)
                               .flatMap({ ScrollGeometry.intersection($0, confirmed.snapshot.screen) }),
                           SheetGeometry.mayExpandNamedFrame(frame, in: confirmed.snapshot),
                           let drag = Self.sheetExpandDrag(container: frame, screen: confirmed.snapshot.screen,
                                                              bottomGestureBand: bottomGestureBand) {
                            sheetExpandTried = true
                            try await dragWithFallback(fromX: drag.x, fromY: drag.fromY, toX: drag.x, toY: drag.toY,
                                                       pressSeconds: FlowStep.defaultDragPressSeconds,
                                                       durationSeconds: Self.sheetExpandDragSeconds)
                            swipes += 1
                            scrollTraceLastSend = "sheet-expand-drag"
                            let expanded = try await settledSignature(phase: &phase).snapshot
                            if Self.sheetExpandGrew(before: frame, after: scrollContainer(step: step, in: expanded, vertical: true),
                                                    screen: expanded.screen) {
                                if pendingScrollFrameNote == nil {
                                    pendingScrollFrameNote = "the list sat in a partially open sheet and did not move,"
                                        + " so the sheet was expanded by a drag inside the scrollFrame first"
                                }
                                unmovedRounds = 0
                                previousSnapshot = expanded
                                continue
                            }
                            scrollSearchTrace.append("drag to expand the sheet \(Self.traceRectText(frame)): it did not grow")
                        }
                        // **キーボードが容器の下部を覆ったまま1度も動かなかったら、副作用の無い手段で閉じて探索を1回だけやり直す**。
                        // キーボードが出ても容器の枠が縮まない構成(RN の Android)では、キーボードの下の欄は送りで出せない。人はキーボードを
                        // 閉じてから探す(tap / type と同じ `closeKeyboardWithoutSideEffects`。Enter は撃たない)。閉じられなければ従来の失敗文
                        if !keyboardRetryTried, !contentEverMoved, startedOnOther == nil, KeyboardWait.isShown(confirmed.snapshot),
                           let keyboard = KeyboardOcclusion.resolve(reported: confirmed.snapshot.keyboardFrame,
                                                                    in: confirmed.snapshot.elements, screen: confirmed.snapshot.screen).frame,
                           Self.keyboardCoversContainerBottom(
                               keyboard, container: ContainerGeometry.unlessInputField(scrollContainer(step: step, in: confirmed.snapshot, vertical: vertical), step: step, in: confirmed.snapshot)
                                   ?? ContainerGeometry.uniqueListContainer(in: confirmed.snapshot, vertical: vertical)?.frame
                                   ?? confirmed.snapshot.screen) {
                            keyboardRetryTried = true
                            let closing = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase)
                            if case .notClosed(let tried) = closing { keyboardRescueNotClosed = tried }
                            if case .closed(let closedNote, let after, _) = closing {
                                // 閉じた後にキーボードの上の要素が消えていたら画面が変わった = 探索を止めて押さない(`keyboardCloseStoppedSearch`)
                                if let stopped = keyboardCloseStoppedSearch(step: step, closedNote: closedNote, before: confirmed.snapshot, keyboard: keyboard,
                                                                            after: after, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                                if pendingScrollFrameNote == nil {
                                    pendingScrollFrameNote = "nothing moved while the soft keyboard covered the scroll area, so the search \(closedNote)"
                                        + " and started over"
                                }
                                // 本数も数え直す(途中で閉じた経路 `.startedOver` と同じ)。数え直さないと閉じる前の払いが予算を食い、閉じた後は1本で尽きる
                                previousSnapshot = after; unmovedRounds = 0; attempt = 0; budgetCredit = 0; keyboardClosedAndRecounted = true
                                continue
                            }
                        }
                        // **枠なしの払いが1度も動かなかったら、木に唯一の scrollable の中で1回だけ払い直す**(横向きの低い一覧で
                        // 既定の始点が一覧の外に落ちる)。ブリッジ既定の始点は変えない = この失敗経路でだけ撃つ。
                        // 動かなかったと観測した後の別の始点での払いで、探索の一部(届いたか分からない操作の撃ち直しではない)。
                        // 容器が複数なら当てずに払わない(失敗文が scrollFrame を勧める)。動いたときだけ探索を続ける
                        if !containerRedirectTried, !contentEverMoved, step.scrollFrame == nil, step.scrollFrameRect == nil, liftedModalFramesThisStep == nil,
                           !KeyboardWait.isShown(confirmed.snapshot),
                           let only = ContainerGeometry.uniqueListContainer(in: confirmed.snapshot, vertical: vertical) {
                            containerRedirectTried = true
                            var redirected = step
                            redirected.scrollFrameRect = only.frame
                            if let path = scrollPath(step: redirected, intent: .search, in: confirmed.snapshot) {
                                let viaX = try await swipeWithFallback(direction, intent: .search, path: path, phase: &phase)
                                if viaX { viaXCUITest = true }
                                if !swipeLeavesNoInertia(swipedViaXCUITest: viaX) { leftInertia = true }
                                swipes += 1
                                scrollTraceLastSend = "container-redirect-swipe"; scrollSearchOnlyAreaSwept = only.frame
                                let after = try await settledSignature(phase: &phase).snapshot
                                let regionSignature: (SnapshotResponse) -> String = {
                                    Self.contentSignature(Self.elementsInside(Self.searchContentRegion(redirected, in: $0), $0.elements))
                                }
                                if regionSignature(after) != regionSignature(confirmed.snapshot) {
                                    if searchStepBeforeAreaFrames == nil { searchStepBeforeAreaFrames = searchStep }
                                    searchStep = redirected
                                    noteCodesThisStep.insert(.scrollRedirectedToContainer)
                                    if pendingScrollFrameNote == nil {
                                        pendingScrollFrameNote = "the default swipe moved nothing, so the search swiped inside the only \(vertical ? "vertically" : "horizontally")"
                                            + " scrollable area on screen instead (pass scrollFrame: to do this from the first swipe)"
                                    }
                                    contentEverMoved = true
                                    lastMoveAt = clock.now
                                    unmovedRounds = 0
                                    previousSnapshot = after
                                    continue
                                }
                                // 払った1本は swipes に数えたので記録にも残す(残さないと失敗文の本数と記録が食い違う)
                                scrollSearchTrace.append("swipe inside the only scroll area \(Self.traceRectText(only.frame)): nothing moved")
                            }
                        }
                        // 予算の待ちを払い直しのために飛ばした回(上の redirectPending)は、払い直しが動かなかった・撃てなかった
                        // (整定した木で門が閉じた)なら、予算が残っていれば待ちへ戻る(払わずに読み直す)。待たずに打ち切ると書かれた予算を縮める
                        if redirectPending, let budget = Self.endWaitBudget(stepTimeout: step.timeout, action: step.action, defaultTimeout: tunables.defaultTimeout),
                           clock.now - Self.endWaitStart(contentEverMoved: contentEverMoved, searchStart: searchStart,
                                                         firstEndClaim: &firstEndClaim, now: clock.now) < .seconds(budget) {
                            containerRedirectTried = true
                            unmovedRounds = Self.unmovedRoundsToStopSearch - 1
                            previousSnapshot = confirmed.snapshot
                            attempt -= 1
                            continue
                        }
                        // 打ち切り確定時点(confirmed)で引き直す(ループ先頭の effectiveKeyboard は settledSignature より前の木)
                        let stoppedKeyboard = KeyboardOcclusion.resolve(reported: confirmed.snapshot.keyboardFrame,
                            in: confirmed.snapshot.elements, screen: confirmed.snapshot.screen).frame
                        var result = ScrollSearchResult(found: false, fallback: nil,
                                                        viaXCUITest: viaXCUITest,
                                                        hintJumps: hintJumps,
                                                        swipes: swipes, stoppedUnmoving: true,
                                                        contentEverMoved: contentEverMoved,
                                                        containerIsPartialHeight: containerIsPartialHeight,
                                                        maxTruncatedDuringSearch: truncatedDuringSearch,
                                                        keyboardFrame: stoppedKeyboard)
                        result.scrollFrameOtherAxis = Self.scrollFrameRunsOtherAxis(
                            step: step, in: confirmed.snapshot, vertical: vertical)
                        result.contentSkipped = contentSkipped
                        recordSameAxisAreas(&result, step: step, snapshot: confirmed.snapshot, vertical: vertical, swept: scrolledContainer)
                        result.searchedVertically = vertical
                        result.startedOnScrim = scrimStartName
                        result.keyboardRescueNotClosed = keyboardRescueNotClosed
                        result.scrimStartTreeHasList = searchStartTreeHasList
                        result.measuredShiftWhileUnmoving = measuredShiftMax
                        result.ownerChangedDuringSearch = ownerChanged
                        result.startedOnOtherApp = startedOnOther.flatMap { owner in launchedBundleID.map { (owner, $0) } }
                        // 未指定の全画面探索が的外れな案内(シート展開・端到達)を出す前に、
                        // 探索方向に合う宣言済みの容器を名指しできないか確かめる
                        if step.scrollFrame == nil, step.scrollFrameRect == nil {
                            result.directionMatchedScrollFrameCandidate =
                                Self.directionMatchedScrollFrameCandidate(in: confirmed.snapshot,
                                                                          vertical: vertical, excludingSwept: scrollSearchOnlyAreaSwept)
                        }
                        // **順方向で1度も動かなかったら逆走査しない**: 逆走査は飛び越しの救済で、動いていなければ
                        // 何も通り過ぎていない。撃つと指定と逆の向きを探す別の機能になり、`scrollTo(direction: .up)` が
                        // 先頭から下の要素を見つけて成功する(「上にある」の確認にならない)
                        // 始点が起こしたアプリでない探索は撃たない(別のアプリの画面を逆向きの遅いドラッグで動かす)
                        guard startedOnOther == nil, contentEverMoved, !frameOtherAxis, recoverOnMiss, step.containerInference ?? true,
                              // 半開きシートで呼び手が展開・再試行するなら、逆走査はそちらの
                              // 再試行(全画面高)に譲る(defersPartialSheetRecovery の宣言参照)
                              !(defersPartialSheetRecovery && containerIsPartialHeight),
                              let container = (scrolledContainer
                                               ?? Self.overflowingContainer(in: snapshot))
                                  .flatMap({ ScrollGeometry.intersection($0, snapshot.screen) })
                        else { return result }
                        // **端に着いたのに見つからない = 途中で飛び越した可能性**。
                        // 既定経路(scrollFrame 未指定)は刻みがブリッジ任せで縮められないので、
                        // ここでだけ推測した容器で細刻みの逆走査を掛ける
                        // (通常の送りには触らない = 2度撤回した「暗黙の座標化」にならない)
                        let recoveredBySweep = try await reverseSweep(step: step, container: container,
                                                                      searching: direction, start: startSnapshot,
                                                          maxDrags: Self.reverseSweepBudget(forwardSwipes: swipes, contentSkipped: contentSkipped),
                                                          phase: &phase)
                        // 撃てた本数で決める(最初の1本が撃てずに諦めた回に「逆走査した」と言わない)
                        result.reverseSweepRan = reverseSweepDragsSent > 0
                        result.reverseSweepDrags = reverseSweepDragsSent
                        result.reverseSweepMovedNothing = reverseSweepDragsSent > 0 && !reverseSweepMovedContent
                        result.reverseSweepReachedStart = reverseSweepReachedStart
                        if let recovered = recoveredBySweep {
                            result.found = true
                            result.fallback = recovered.fallback
                            result.element = recovered.element
                            result.reverseSweeps += 1
                            result.searchFinger = direction
                            result.targetNeverSeenForward = !targetSeenForward && !contentSkipped  // 順方向が行を飛び越した探索は行き過ぎの証拠が立っている
                            // 推測した容器に**申告済みの容器**が重なっていればその名前を出す。
                            // 重ならなければ nil のまま = 注記は総称に留める(推測した矩形を
                            // 座標で名乗っても `scrollFrame:` には書けない)
                            result.suggestedScrollFrame = ScrollFrameCandidates.selector(
                                matching: container, in: snapshot)
                        }
                        return result
                    }
                } else {
                    previousSwipeMoved = true
                    // **比較が成立した回だけ**「動いた」と数える(1周目は previousSnapshot が
                    // 無いので、ここへ来ても何とも比べていない)
                    if let earlier = previousSnapshot {
                        contentEverMoved = true
                        lastMoveAt = clock.now
                    }
                    unmovedRounds = 0
                }
                // ヒント跳躍: 距離が分かるときは固定幅スワイプでなく長距離ドラッグで寄せる。
                // ドラッグ後は静止を待たず次周回のスナップショット(25ms)で測り直す(自己補正)
                if let jump = Self.offscreenJump(step: step, snapshot: snapshot, finger: direction),
                   let container = Self.webViewContainer(in: snapshot),
                   // **キーボードを避けて掴む**(ScrollGeometry.viewport 参照。無ければ screen のまま)
                   await hintDrag(jump: jump, container: container,
                                  viewport: ScrollGeometry.viewport(snapshot.screen,
                                                                    excludingKeyboard: effectiveKeyboard),
                                  screen: snapshot.screen,
                                  phase: &phase) {
                    hintJumps += 1
                    leftInertia = true
                    swipes += 1
                    scrollTraceLastSend = "hint-drag"
                    previousSnapshot = snapshot
                    continue
                }
                // **この探索がまだ1度も動かせておらず、直前の1本も何も動かさなかったときだけ**離す瞬間に
                // 速度を残す(FTSwipeIntent.searchFling)。一度でも動いた後は掛けない —— 木の公開の遅れで
                // 「動かなかった」に見える周回があり、そこで慣性を足すと対象を飛び越す
                let intent: FTSwipeIntent = !contentEverMoved && unmovedRounds > 0 ? .searchFling : .search
                // 枠なしの払いの始点(ブリッジ既定の点)が全面を覆う押せる要素の上なら、撃ったうえで注記する(`ScrollStartCover`)
                if swipes == 0, previousSnapshot == nil, ownerChanged == nil, traced == nil, startedOnOther == nil, !(avoidingOtherList && unframedVisibleBandAboveOtherScrollable(step: searchStep, intent: .search, in: snapshot) != nil),  // 申告の上端で払わずに止める(対象が木に無い回だけ = 覆われた対象は払って出す。暗幕の注記より前。シートの上の帯を払う形は容器が違う)
                   DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: isAndroid, step: searchStep, in: snapshot, finger: direction) {
                    if let stopped = try await declaredTopWaitOrStop(step: searchStep, first: snapshot, since: searchStart, viaXCUITest: viaXCUITest, phase: &phase) { return stopped }
                    declaredTopRetries += 1; attempt -= 1; continue }  // 木が変わった = 次の周回(前面・持ち主の確かめ・解決)で読み直す。待ちは払いの周回を使わない。払っていないので前の読みは残さない(残すと木の変化を払いの移動・飛び越しと数える)
                if swipes == 0 {
                    let startPath = scrollPath(step: searchStep, intent: intent, in: snapshot)
                        ?? (avoidingOtherList ? unframedSwipeAvoidingOtherScrollable(step: searchStep, intent: intent, in: snapshot) : nil)
                    noteScrimStart(path: startPath, step: step, in: snapshot, finger: direction, intent: intent)
                    scrimStartName = await recordAndroidSearchStartCover(path: startPath, step: step, in: snapshot, finger: direction, intent: intent)
                }
                let searchPath = scrollPath(step: searchStep, intent: intent, in: snapshot)
                    ?? (avoidingOtherList ? unframedSwipeAvoidingOtherScrollable(step: searchStep, intent: intent, in: snapshot) : nil)
                if searchPath == nil, let stopped = liftedNoPathRefusal(step: step, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) { return stopped }
                let swipedViaXCUITest = try await swipeWithFallback(direction, intent: intent,
                                                                    path: searchPath,
                                                                    guardingKeyboardIn: snapshot, step: searchStep,
                                                                    phase: &phase)
                if swipedViaXCUITest { viaXCUITest = true }
                if !swipeLeavesNoInertia(swipedViaXCUITest: swipedViaXCUITest) { leftInertia = true }
                swipes += 1
                scrollTraceLastSend = "swipe"
                previousSnapshot = snapshot
                attempt = ScrollSearchBudget.attemptAfterSending(attempt: attempt, previousSwipeMoved: previousSwipeMoved)
                swipeAwaitingWeight = true
            }
        }
        // **弾切れでも逆走査を1回だけ試す**(実測: 端のバウンスで内容署名が毎周
        // 揺れ、「2周連続不変」の端判定に到達しないまま maxSwipes を使い切る形が RN の
        // 横カルーセルで 2/10 残った。既に通り過ぎている公算が高い局面で、失敗経路限定なので
        // 正常系のコストはゼロ。ゲートは stoppedUnmoving 側の逆走査と同じ)
        var reverseSweepRan = false
        var reverseSweepDrags = 0
        var reverseSweepMovedNothing = false
        var reverseSweepStartReached = false
        // **「動いた」の根拠が木全体の署名だけのときは撃たない**: 領域が採れない画面(searchContentRegion が nil)で、位置の動いた/
        // 入れ替わった容器(scrolledContainer)を1度も観測していないなら、動いたのは容器の外の動き続ける表示(時計・ティッカー)かもしれず、
        // 動いていない一覧を先頭側へ引き戻す(順方向で動かなかった探索は逆走査しない、という決定の裏口になる)
        let movedByEvidence = contentEverMoved
            && (scrolledContainer != nil || previousSnapshot.flatMap { Self.searchContentRegion(searchStep, in: $0) } != nil)
        // 順方向で1度も動かなかったら撃たない(端で打ち切った側の guard と同じ理由)
        if startedOnOther == nil, movedByEvidence, !frameOtherAxis, recoverOnMiss, step.containerInference ?? true,
           let latest = previousSnapshot,
           let container = (scrolledContainer ?? Self.overflowingContainer(in: latest))
               .flatMap({ ScrollGeometry.intersection($0, latest.screen) }) {
            let recoveredBySweep = try await reverseSweep(step: step, container: container,
                                                          searching: direction, start: startSnapshot,
                                                          maxDrags: Self.reverseSweepBudget(forwardSwipes: swipes, contentSkipped: contentSkipped),
                                                          phase: &phase)
            reverseSweepRan = reverseSweepDragsSent > 0
            reverseSweepDrags = reverseSweepDragsSent
            reverseSweepMovedNothing = reverseSweepRan && !reverseSweepMovedContent
            reverseSweepStartReached = reverseSweepReachedStart
            if let recovered = recoveredBySweep {
                var result = ScrollSearchResult(found: true, fallback: recovered.fallback,
                                                viaXCUITest: viaXCUITest,
                                                hintJumps: hintJumps, swipes: swipes,
                                                maxTruncatedDuringSearch: truncatedDuringSearch)
                result.element = recovered.element; result.reverseSweeps = 1
                result.searchFinger = direction
                result.targetNeverSeenForward = !targetSeenForward && !contentSkipped  // 順方向が行を飛び越した探索は行き過ぎの証拠が立っている
                result.contentEverMoved = true  // 逆走査は中身が動いた探索でだけ走る(上の guard)
                result.suggestedScrollFrame = ScrollFrameCandidates.selector(matching: container,
                                                                             in: latest)
                return result
            }
        }
        var exhausted = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest,
                                           hintJumps: hintJumps, swipes: swipes,
                                           reverseSweepRan: reverseSweepRan,
                                           maxTruncatedDuringSearch: truncatedDuringSearch)
        exhausted.reverseSweepDrags = reverseSweepDrags
        exhausted.reverseSweepMovedNothing = reverseSweepMovedNothing
        exhausted.reverseSweepReachedStart = reverseSweepStartReached
        exhausted.scrollFrameOtherAxis = frameOtherAxis
        exhausted.contentSkipped = contentSkipped
        if let latest = previousSnapshot {
            recordSameAxisAreas(&exhausted, step: step, snapshot: latest, vertical: direction == .up || direction == .down, swept: scrolledContainer)
        }
        exhausted.ownerChangedDuringSearch = ownerChanged
        exhausted.startedOnOtherApp = startedOnOther.flatMap { owner in launchedBundleID.map { (owner, $0) } }
        // 最後の払いで動いたときだけ(途中で動いて末尾で止まった探索に「端に着いていない」と言わない)
        exhausted.exhaustedWhileMoving = movedByEvidence && lastSwipeMovedBeyondJitter
        exhausted.contentEverMoved = contentEverMoved  // 記録(`scrollSearchEnd` の contentEverMoved)が「moved N」と食い違わないように
        exhausted.keyboardHeldAreaNotClosed = keyboardHeldAreaNotClosed
        exhausted.keyboardClosedAndRecounted = keyboardClosedAndRecounted
        if step.scrollFrame == nil, step.scrollFrameRect == nil, let latest = previousSnapshot {
            exhausted.directionMatchedScrollFrameCandidate =
                Self.directionMatchedScrollFrameCandidate(in: latest,
                                                          vertical: direction == .up || direction == .down, excludingSwept: scrollSearchOnlyAreaSwept)
        }
        return exhausted
    }
}
