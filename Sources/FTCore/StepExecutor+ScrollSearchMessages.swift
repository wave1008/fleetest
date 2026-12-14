// StepExecutor+ScrollSearchMessages.swift
// スクロール探索の補助(シート展開ドラッグ・失敗文/ヒント・端の待ち予算・探索の痕跡・クリップ容器)。runScrollSearch 本体は +ScrollSearch.swift

import Foundation

extension StepExecutor {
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
            found: false, vertical: vertical, targetStayedCovered: targetStayedCovered) ? ScrollSearchRemedy.halfOpenSheet : ""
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
        let longer = step.action.map(TouchAction.interactsByTouch) == true ? "a longer " : ""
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

    /// 書いた scrollFrame(セレクタ)が一覧でない要素か(自身も子孫も scrollable を申告しない = 行・入力欄)。矩形だけの指定・引けないときは false
    static func writtenFrameIsNotScroller(_ step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        guard let locator = step.scrollFrame, let element = ScrollFrameResolution.resolve(locator, in: snapshot) else { return false }
        return element.scrollable != true
            && !LocatorResolver.descendants(of: element, in: snapshot.elements).contains { $0.scrollable == true }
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
        return action.map(TouchAction.interactsByTouch) == true ? defaultTimeout : nil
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
        return "the presented sheet or dialog \(StepTraceFormat.rect(modal))"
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
        scrollSearchTrace.append("round \(attempt): only outside scrollFrame \(StepTraceFormat.rect(element.frame))")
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
}
