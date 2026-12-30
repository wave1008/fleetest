// ScrollSearchVerdict.swift
// スクロール探索の失敗の判定と文(注記側と文言側で同じ条件を使う・払う前に断る門)。呼び手は StepExecutor+ScrollSearch.swift

import Foundation

enum ScrollSearchVerdict {
    /// 「半開きのシートの中で止まった」(注記 `sheet-collapsed` と失敗文のシート展開ヒント)を言う条件の**唯一の定義**。
    /// MCP は注記でシートを広げる自動の操作へ分岐するので、注記側と文言側が別々に持つと食い違う。
    /// シートは縦の概念(横の探索には出さない)・覆いの下のままだった対象には出さない(一覧はシートの中ではなく裏)
    static func sheetCollapsed(stoppedUnmoving: Bool, containerIsPartialHeight: Bool, found: Bool,
                               vertical: Bool, targetStayedCovered: Bool) -> Bool {
        !found && stoppedUnmoving && containerIsPartialHeight && vertical && !targetStayedCovered
    }

    /// 払いの始点が全面の押せる幕の上のとき、その名指し(失敗文が「端に着いた」と言わないための材料)。
    /// 注記(`StepExecutor.noteScrimStart`)と同じ門: Android・枠なしの払い・利用者が枠を書いていない
    static func scrimStartName(isAndroid: Bool, path: FTSwipePath?, hasScrollFrame: Bool, in snapshot: SnapshotResponse,
                               finger: FTSwipeDirection, intent: FTSwipeIntent) -> String? {
        guard isAndroid, path == nil, !hasScrollFrame else { return nil }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
        return ScrollStartCover.coveringScrim(in: snapshot, at: start).map(TapTargetGeometry.describe)
    }

    /// Android の探索の始めに前面にあった覆い。iOS の `modalAtSearchStart`(ブリッジのモーダルの申告)の代わり —— Android は申告しないので
    /// ①前面の浮いた窓(ダイアログ・メニュー。`ScrollStartCover.floatingWindow`)②枠なしの払いの始点の下の全面の押せる幕(シートの暗幕。
    /// `ScrollStartCover.coveringScrim`)を控える。どちらも払いが閉じうる(窓の中身の外の触れ・幕の触れで閉じる)。閉じたまま探索を続けると
    /// 裏で見つけた要素を押して緑になった(横向きの AlertDialog・BottomSheetDialog。どちらも `androidCoverGone` で止める)
    /// ③始点の下の覆い(`ScrollStartCover.coverUnderSearchStart` = 他の要素と重なる全面の押せる幕・`dismiss` を申告する要素)も控える。
    /// 始点が木の空白でアプリ自身のダイアログの窓が前面にある形は窓の行を引くので呼び手が足す(`ScrollStartCover.dismissibleBehindVoidStart`)
    static func androidCoverAtSearchStart(isAndroid: Bool, path: FTSwipePath?, hasScrollFrame: Bool, in snapshot: SnapshotResponse,
                                          finger: FTSwipeDirection, intent: FTSwipeIntent) -> AndroidSearchCover? {
        guard isAndroid else { return nil }
        if let window = ScrollStartCover.floatingWindow(in: snapshot) { return .floatingWindow(window) }
        guard path == nil, !hasScrollFrame else { return nil }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
        if let scrim = ScrollStartCover.coveringScrim(in: snapshot, at: start) {
            return .scrim(frame: scrim.frame, identifier: scrim.identifier, name: TapTargetGeometry.describe(scrim))
        }
        return ScrollStartCover.coverUnderSearchStart(in: snapshot, at: start, vertical: finger == .up || finger == .down)
    }

    /// 控えた覆いが今の木(`now`)で閉じたと言えるか。浮いた窓: 前面の窓の申告が浮いた窓でなくなり、**幅も広がり**(閉じると裏のアプリの窓 =
    /// 左右の余白が無くなる。同じ窓が中身の読み込みで上下に伸びただけの形は幅が変わらない)、もとの窓の外の要素が木に戻った。
    /// 幕: 同じ要素(id があれば id で照合)の全面の押せる要素が木から消えた(裏の画面にも別の全面の押せる要素がある形を取りこぼさない)。
    /// 部分の覆い: 同じ要素が押せる要素として木から消え、同じ型・ほぼ同じ枠の押せる要素が新しく現れず(現れたら自前のカード送り)、
    /// 前後で突き合わせられる残りの要素が払いの軸へ1つも動いていない
    /// (送りで流れて消えたカードは残りの要素が動く。突き合わせられる要素が無ければ言わない)。
    /// 空の木・申告が無い木では言わない。幕はキーボード表示中も言わない(暗幕がキーボードの上までに縮み、全面でなくなる。窓は幅で見るので効かせない)
    static func androidCoverGone(_ cover: AndroidSearchCover, now: SnapshotResponse, open: OpenCoverContent? = nil) -> Bool {
        guard !now.elements.isEmpty else { return false }
        switch cover {
        case .floatingWindow(let window):
            guard let declared = now.activeWindowFrame, ScrollStartCover.floatingWindow(in: now) == nil,
                  declared.width > window.width + ScrollStartCover.fullScreenTolerance else { return false }
            return now.elements.contains { e in e.frame.width > 0 && e.frame.height > 0 && !TapTargetGeometry.contains(window, e.frame) }
        case .scrim(_, let identifier, _):
            guard !KeyboardWait.isShown(now) else { return false }  // 幕はキーボードの上までに縮む = 全面と言えない。窓の判定は幅で見るので効かせない
            return !scrimPresent(identifier: identifier, in: now)
        case .dismissible(_, let identifier, let label, let type, _):
            // 同じ要素(id があれば id・無ければラベルと型)で `dismiss` を申告する要素が木から消えた。枠は見ない(シートが広がる・畳まれると動く)
            return !now.elements.contains { e in
                ScrollStartCover.declaresDismiss(e) && (identifier.map { e.identifier == $0 } ?? (e.label == label && e.type == type))
            }
        case .sheetScrim(_, let identifier, let label, let type, _, let names):
            // 画面いっぱいへ広げたシートも暗幕の枠を失う = シートの中身が1つでも残っていれば閉じたと言わない
            return !now.elements.contains { e in
                ScrollStartCover.declaresDismiss(e) && (identifier.map { e.identifier == $0 } ?? (e.label == label && e.type == type))
            } && !contentNames(now.elements).isEmpty && names.isDisjoint(with: contentNames(now.elements))
                && open?.isShown(in: now.elements) != true
        case .partial(let frame, let identifier, let label, let type, _, let anchors, let vertical):
            guard !KeyboardWait.isShown(now), !now.elements.contains(where: { e in
                guard e.clickable == true else { return false }
                if identifier.map({ e.identifier == $0 }) ?? (e.label == label && e.type == type) { return true }
                // 次のカードが同じ場所へ来た(前からその枠に居た下の層は数えない)
                return e.type == type && ContainerGeometry.sameFrame(e.frame, frame, tolerance: ScrollStartCover.fullScreenTolerance)
                    && !(anchors[AndroidSearchCover.anchorKey(e)].map {
                        ContainerGeometry.sameFrame($0, e.frame, tolerance: ScrollStartCover.fullScreenTolerance)
                    } ?? false)
            }) else { return false }
            let after = AndroidSearchCover.anchors(of: now.elements, excluding: nil)
            let shifts = anchors.compactMap { key, was in
                after[key].map { vertical ? abs($0.centerY - was.centerY) : abs($0.centerX - was.centerX) }
            }
            return !shifts.isEmpty && shifts.allSatisfy { $0 <= ScrollStartCover.fullScreenTolerance }
        }
    }

    /// 控えた幕(id があれば同じ id・無ければどれでもよい)の全面の押せる要素が木に居るか。「閉じた」(`androidCoverGone`)と
    /// 「閉じていない」(`ScrollSearchResult.scrimStillOnScreen`)が同じ照合で決める(別々に持つと id のある幕が消えて別の全面の要素が残った木で割れる)。
    /// id が無ければ `ScrollStartCover.hasFullScreenTouchable` の形(ただし `coveringScrim` が控えた帯抜きの幕も数える緩めの全面。シートの材料には使わない)
    static func scrimPresent(identifier: String?, in snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains {
            $0.clickable == true && $0.scrollable != true && $0.frame.width > 0 && $0.frame.height > 0
                && ScrollStartCover.coversScreenIgnoringSystemBars($0.frame, screen: snapshot.screen) && (identifier == nil || $0.identifier == identifier)
        }
    }

    /// 始点が幕の上だった探索が「動かなくなった」ときの括弧書き。中身が止まったのは端のせいではない: 払いが幕に落ちてシート・ダイアログを
    /// 閉じたせいかもしれない(閉じた後の木は変わらない)。**止めた時点の木にも幕が居るなら(`stillOnScreen`)閉じていない**
    /// (閉じていれば探索の途中で `androidCoverGone` が止める) = 払いは幕に落ちて裏の一覧へ届かなかったので、「閉じたかも・開き直せ」とは言わない
    /// `hasList` = 探索の始めの木に送れる一覧があった(`ScrollStartCover.treeHasList`)。無ければ scrollFrame: を勧めない(名指す相手が無い)
    static func scrimStartStopped(name: String, stillOnScreen: Bool = false, hasList: Bool, remedy: ScrollFrameRemedy) -> String {
        if stillOnScreen {
            return " (the swipe started on \(name), a full-screen touchable that is still on the screen after the search, so the swipes landed on it"
                + " and the content stopped moving because of that, not because the list ended, and raising maxSwipes will not help;"
                + " nothing was dismissed)"
                + FailureTextLayout.remedyLine("If the target is behind it, close the sheet or dialog first"
                    + (hasList ? "; if it is inside, \(remedy.naming("the list inside it"))" : ""))
        }
        return " (the swipe started on \(name), a full-screen touchable, so it may have dismissed a sheet or dialog —"
            + " the content stopped moving after that, which may be the sheet closing rather than the list ending, and raising maxSwipes will not help)"
            + FailureTextLayout.remedyLine(hasList ? "If one was dismissed, reopen it and \(remedy.naming("the list inside it"))"
                                           : "If the target is behind a sheet or dialog, close it from the app before the search (a swipe on its background can dismiss it)")
    }

    /// 点(`start`。XCUITest の木の救済が押す点)が、ブリッジが申告したモーダルの枠のどれの中にもないとき true
    static func startsOutsideModalScope(_ scope: ModalScopeCover, at start: (x: Double, y: Double)) -> Bool {
        scope.droppedCount > 0 && !scope.frames.isEmpty
            && !scope.frames.contains { $0.containsClosed(x: start.x, y: start.y) }
    }

    /// 探索が送るものがモーダルの外か。①容器を名指した探索はその枠がどのモーダルの枠にも収まらないとき ②名指していなければ
    /// (ブリッジの既定の送り = どの容器を送るかはブリッジが決める)木の申告された送れる容器が1つも枠に収まらないとき。
    /// **申告された容器が無ければ掛ける** —— in-app の木はモーダルの裏の要素を外すので、申告が無い = モーダルの中に送れる物が無い。
    /// それでもブリッジの既定の送り(自前描画は画面中央を含む要素への AX の scroll)は裏の一覧まで辿って動かし、Compose のダイアログが
    /// 閉じた(E2E-CMP のダイアログ 85,403 232x96・`modal-watch` で1本目の送りの直後に申告が消えた 3/3)。**点では見ない** ——
    /// ダイアログが画面中央に載ると門を素通りした。反例の形(E2EX-CMP のシート 0,0 402x893 の中の一覧)は中の容器を申告する
    ///
    /// **容器の枠は画面で切ってから収まりを見る**: SwiftUI のメニューの一覧の枠は画面の下へはみ出して申告される(下端 1006・画面 874)ので、
    /// 画面の中ではモーダルの枠に収まっていても「外」と数えていた。画面の外へはみ出しただけの容器を外と数えない(形の一般的な性質)。
    /// 呼び手は切った後の矩形をそのまま足跡・断りの文へも使う(`clippedToScreen`)。切るのは容器だけで、モーダルの枠は申告のまま
    static func searchesOutsideModalScope(_ scope: ModalScopeCover, container: FTRect?, scrollables: [FTRect], screen: FTRect) -> Bool {
        guard scope.droppedCount > 0, !scope.frames.isEmpty else { return false }
        func insideModal(_ r: FTRect) -> Bool { scope.frames.contains { TapTargetGeometry.contains($0, r) } }
        let container = container.flatMap { clippedToScreen([$0], screen: screen).first ?? $0 }
        let scrollables = clippedToScreen(scrollables, screen: screen)
        if let container { return !insideModal(container) }
        return !scrollables.contains(where: insideModal)
    }

    /// 帯と数える片の直交する幅の欠けの許し[pt / Android は px]。`subtract` の和差の浮動小数の割れを吸う(1pt 以上欠けた片は帯でない)
    static let bandSpanTolerance = 0.5

    /// 矩形から `holes` を全部引いた残りの最大の片(1pt 未満の片は捨てる)。無ければ nil。背面の容器の聞く点と、関所を外した探索の
    /// 見切れの枠(シートの下は見えていない = `StepExecutor.liftedModalFramesThisStep`)が共有する。
    /// `spanningAcross` = 払う軸(true = 縦)を渡したら、払う軸と直交する幅を丸ごと持つ片(帯)だけから選ぶ(見切れの枠。中ほどに浮いたシートの両脇の細い柱を枠にしない)
    static func largestUncoveredPiece(of rect: FTRect, holes: [FTRect], spanningAcross vertical: Bool? = nil) -> FTRect? {
        var pieces = [rect]
        for hole in holes { pieces = pieces.flatMap { TapTargetGeometry.subtract(hole, from: $0) } }
        return pieces.filter { p in
            p.width >= 1 && p.height >= 1
                && vertical.map { $0 ? abs(p.width - rect.width) < bandSpanTolerance : abs(p.height - rect.height) < bandSpanTolerance } ?? true
        }.max { $0.width * $0.height < $1.width * $1.height }
    }

    /// `element` の祖先(`LocatorResolver.keptAncestors`)に `containerFrame` と同じ枠の送れる容器があるか。keptDepth が1つでも欠けたら nil(呼び手が安全側を選ぶ)
    static func isDescendant(_ element: ElementInfo, ofContainerFramed containerFrame: FTRect, in elements: [ElementInfo]) -> Bool? {
        guard let ancestors = LocatorResolver.keptAncestors(of: element, in: elements) else { return nil }
        return ancestors.contains { $0.scrollable == true && ContainerGeometry.sameFrame($0.frame, containerFrame) }
    }

    /// 関所(`searchesOutsideModalScope`)が断る直前に、本物のタッチが背面へ届くかを聞く相手と点。背面の容器 = 名指した容器
    /// (無ければモーダルのどの枠にも収まらず、払う軸と違う軸にしか動かないと言い切れない申告された容器が**ちょうど1つ**のときのそれ。
    /// 呼び手は外した探索をこの容器へ固定する = in-app の枠なしの払いは窓の中央の UIScrollView を選び、聞いた容器と割れうる)。
    /// 点 = その容器からモーダルの枠を全部引いた残りの最大の片の中心。
    /// **払う道筋の帯(容器の軸方向の `margin` 〜 1 − それ)にモーダルの枠がかかるなら nil** —— 点で背面に届いても、払いの始点・
    /// 道筋がモーダルに乗ってシートを引き伸ばす・閉じる。nil = 聞かない(断るまま)。`modalRefs` = 同じ照会に載せる、モーダルの枠と交わる要素のうち
    /// 背面の容器の祖先・子孫でないもの(枠から少しはみ出す中身も拾う。容器の行はシートの下にあっても外す。`touchReachesBehindModal` が使う)。
    /// 木の親子(keptDepth)が取れなければ nil
    /// 背面に届くのは背面を操作できるシート(`.presentationBackgroundInteraction`)を畳んだ形(E2EY-iOS A9)で、アラート・アクションシート・
    /// CMP のダイアログは何にも届かない(`/touchlands` の測定: E2EY A9・E2EX のアラート・アクションシート・E2E-CMP のダイアログ)
    static func behindModalProbe(_ scope: ModalScopeCover, named: FTRect?, elements: [ElementInfo], screen: FTRect,
                                 vertical: Bool, margin: Double) -> (container: ElementInfo, x: Double, y: Double, modalRefs: [Int])? {
        func clipped(_ r: FTRect) -> FTRect? { clippedToScreen([r], screen: screen).first }
        let candidates: [(element: ElementInfo, frame: FTRect)] = elements.compactMap { e in
            guard e.scrollable == true, let f = clipped(e.frame) else { return nil }
            if let named { return ContainerGeometry.sameFrame(f, named) || ContainerGeometry.sameFrame(e.frame, named) ? (e, f) : nil }
            guard !scope.frames.contains(where: { TapTargetGeometry.contains($0, f) }),
                  !ContainerGeometry.runsOtherAxis(e, in: elements, vertical: vertical) else { return nil }
            return (e, f)
        }
        guard candidates.count == 1, let container = candidates.first else { return nil }
        let c = container.frame, m = margin
        let band = vertical
            ? FTRect(x: c.x, y: c.y + c.height * m, width: c.width, height: c.height * (1 - 2 * m))
            : FTRect(x: c.x + c.width * m, y: c.y, width: c.width * (1 - 2 * m), height: c.height)
        guard !scope.frames.contains(where: { TapTargetGeometry.subtract($0, from: band) != [band] }) else { return nil }
        guard let piece = largestUncoveredPiece(of: c, holes: scope.frames) else { return nil }
        // 子孫 = preorder で容器の直後から keptDepth が容器以下になるまでの連続区間(keptAncestors は全要素の keptDepth を要る = 欠けたら nil)
        guard let containerAncestors = LocatorResolver.keptAncestors(of: container.element, in: elements),
              let start = elements.firstIndex(where: { $0.ref == container.element.ref }), let depth = elements[start].keptDepth else { return nil }
        let descendants = elements[(start + 1)...].prefix { ($0.keptDepth ?? 0) > depth }
        let lineage = Set(containerAncestors.map(\.ref) + [container.element.ref] + descendants.map(\.ref))
        let modalRefs = elements.filter { e in
            !lineage.contains(e.ref) && clipped(e.frame).map { f in scope.frames.contains { ScrollGeometry.intersection($0, f) != nil } } == true
        }.map(\.ref)
        return (container.element, piece.centerX, piece.centerY, modalRefs)
    }

    /// 払う道筋の帯の縁の割合 = 探索の払いの余白(`scrollPath` と同じ値 = ステップの指定か `FTScrollDefaults` の探索の既定を `ScrollGeometry.clampMargin` で挟む)の最小。
    /// 自己補正(`scaledMargins`)は余白を広げるだけなので帯の内側に収まる。キーボードで詰める余白は呼び手がキーボード表示中に聞かないことで外す。
    /// 外したステップはドラッグを撃たない(`StepExecutor.liftedModalFramesThisStep`)ので、払いの余白だけを見る
    static func behindModalSwipeMargin(_ step: FlowStep, vertical: Bool) -> Double {
        ([FTSwipeIntent.search, .searchFling].flatMap { intent in
            [step.startMarginRatio ?? FTScrollDefaults.startMarginRatio(intent: intent, vertical: vertical),
             step.endMarginRatio ?? FTScrollDefaults.endMarginRatio(intent: intent, vertical: vertical)]
        }.map(ScrollGeometry.clampMargin)).min() ?? 0
    }

    /// `behindModalProbe` の点で聞いた答えが、背面の容器(かその子孫)に届き、モーダルの中の要素のどれにも届かないと言い切れたか
    /// (答えが揃っているときだけ)。言い切れたら関所を外す = 背面は人の指で操作できる(届かない・分からないは断るまま)。
    /// **モーダルの中の要素にも届くなら区別できない答え** —— 自身の view を持たない要素は最寄りの view(根の HostingView 等)に写り、
    /// 同じ view の中に描いたオーバーレイのモーダルと背面の容器がどの点でも「届く」になりうる
    static func touchReachesBehindModal(_ lands: TouchLandsResponse?, container: Int, modalRefs: [Int]) -> Bool {
        guard let lands, lands.unresolved.isEmpty else { return false }
        return lands.lands.contains(container) && !lands.lands.contains(where: modalRefs.contains)
    }

    /// 探索を断る・止める文の文頭。notExist は「見つからない」が期待どおりの語なので、不在を確かめられなかった形の文頭にする。
    /// 呼び手(探索の本体の断り)が step から決める
    static func refusalHeadline(for step: FlowStep) -> String {
        step.assert == "notExists" ? absenceUnverifiedHeadline : notFoundHeadline
    }
    static let absenceUnverifiedHeadline = "absence not verified"
    /// 探索の失敗文の既定の文頭。文頭で分岐する呼び手(`StepExecutor.shelfSearchHint`)と既定値がこの1つを読む(文言を直すと分岐が黙って外れる)
    static let notFoundHeadline = "element not found"
    /// 対象が木に居て中心が画面の外のまま探索が終わった回の文頭
    static let offscreenHeadline = "element not brought onto the screen"

    /// 画面と交わる部分だけにした矩形(画面と全く交わらない矩形は落とす = 見えない容器は送れる容器に数えない)
    static func clippedToScreen(_ rects: [FTRect], screen: FTRect) -> [FTRect] {
        rects.compactMap { ScrollGeometry.intersection($0, screen) }
    }

    /// 対象が木に無くモーダルが開いていて、探索がモーダルの外を送るとき、払わずに断る文。
    /// Compose のポップアップの層は外の操作で閉じ、払った後の探索は背面の要素を押す(誤った成功)
    static func modalStartRefusal(headline: String, locator: String, container: FTRect?, scrollables: [FTRect], modalHint: String, remedy: ScrollFrameRemedy) -> String {
        let what = container.map { "the scroll area to search at \(StepTraceFormat.rect($0)) is outside the open modal's frame" }
            ?? (scrollables.isEmpty ? "nothing inside the open modal is reported as a scroll area (if a list inside it scrolls, \(remedy.naming("it")))"
                : "the scroll areas on the screen (\(scrollables.map { StepTraceFormat.rect($0) }.joined(separator: ", "))) are outside the open modal's frame")
        return "\(headline): \(locator) — scroll search not started: \(what), and scrolling"
            + " behind it can dismiss the modal and then act on what is behind it (nothing was swiped)" + modalHint
    }

    /// notExist(scroll:) が「無い」を結論できない(赤にする)探索の終わり方。探索が「見ていない」と言える形だけ。
    /// 払いの上限・読み飛ばしの疑いは赤にせず `AbsenceCaveat`(緑 + 警告の注記)。判定は1箇所(ここ)・文言は呼び手(`absenceUnverifiedMessage`)が持つ
    enum AbsenceUnverified: Equatable {
        /// 探索の途中で画面の大きさが変わった(回転等。端とも「動かなかった」とも言えない)
        case screenResized
        /// 枠なしの払いが、同じ軸に動かせる容器のうち1つを送り切っただけ(ほかの容器の中は見ていない)
        case otherScrollAreas
        /// 枠なしの払いが一覧の外から始まり、その向きへまだ送れると申告した一覧が一度も送られなかった(シートを畳んで背面だけを送った等)
        case listNeverScrolled
        /// 文字で探す探索が、木に居たのに文字を一度も読めなかった行を通り過ぎた(その行が対象かもしれない。`PassedTextlessRows`)
        case textlessRowsPassed([String])
    }

    /// 緑のまま警告の注記を添える終わり方(新しい検知はまず警告から。量れない材料で赤にしない)
    enum AbsenceCaveat: Equatable {
        /// 本数の上限を使い切り、端に着いたと言えない(払った範囲だけで確かめた)
        case swipeLimit
        /// 前の読みと共通の要素が無い周があり、読み飛ばした区間がありうる(id の付いた要素で量れた周だけ)
        case contentSkipped
        /// 枠なしの払いが1度も動かなかったが、同じ軸に送れると申告された容器がある。ページャの外を払った形と、中身が収まる一覧
        /// (iOS は中身が収まっても UIScrollView を scrollable と申告する)を木では見分けられない = 赤にしない
        case neverMoved
        /// 申告の上端で1本も払わずに止めた(`stoppedAtDeclaredTop`)= 不在は申告だけに拠る
        case declaredTop
    }

    /// `result` は `!found` で、アプリ・モーダル・前面の理由の止まり(`searchStoppedWithoutLooking`)・断り(`immediateRefusal`)・scrollFrame の解決失敗・要素上限は呼び手が先に見る。
    /// nil = 赤にしない(動いた末に端まで着いた・上限切れ = `absenceCaveats` が注記・送る物が無い画面)。
    /// 名指しの探索は1度も動かなくても端 = 払いは名指しの容器の中に撃つので、動かない = 端と読める
    static func absenceUnverified(_ result: ScrollSearchResult, hasScrollFrame: Bool) -> AbsenceUnverified? {
        // スコープの容器が木に無くて止まった回は容器ごと不在 = 従来どおり「無い」(失敗文は scopeHint が言う)
        if !result.scopeHint.isEmpty, !result.screenResized { return nil }
        if result.screenResized { return .screenResized }
        // 何か別の物が動いた回だけ(何も動かなかった回は下の `neverMoved` の注記)
        if !hasScrollFrame, result.contentEverMoved, !result.listsNeverScrolled.isEmpty { return .listNeverScrolled }
        // 読み飛ばしの疑い(`contentSkipped`)だけなら注記のまま。読めていない行を名指せる回だけ赤
        if !result.passedTextlessRows.isEmpty { return .textlessRowsPassed(result.passedTextlessRows) }
        // 本数を使い切った回(`!stoppedUnmoving`)は端に着いていないだけ = 赤にしない(`absenceCaveats`)
        guard result.stoppedUnmoving else { return nil }
        // 1度も動かなかった回は赤にしない(`AbsenceCaveat.neverMoved`)
        if !result.contentEverMoved { return nil }
        if !hasScrollFrame, result.sameAxisAreas > 1 { return .otherScrollAreas }
        return nil
    }

    /// 赤にしないが「払った範囲だけで確かめた」と注記で言う終わり方(`absenceUnverified` が nil のときだけ呼ぶ)
    static func absenceCaveats(_ result: ScrollSearchResult, hasScrollFrame: Bool) -> [AbsenceCaveat] {
        if !result.scopeHint.isEmpty { return [] }
        var caveats: [AbsenceCaveat] = []
        if !result.stoppedUnmoving { caveats.append(.swipeLimit) }
        // 申告の上端で払わずに止めた回は「動かなかった」と言わず、申告だけに拠ったと言う(同じ軸に容器が複数の画面では近道を使わない。scrollFrame: を渡した探索はその容器だけを見る)
        if result.stoppedAtDeclaredTop { return [.declaredTop] }
        if result.stoppedUnmoving, !result.contentEverMoved, !hasScrollFrame, result.sameAxisAreas >= 1 { caveats.append(.neverMoved) }
        if result.contentSkipped { caveats.append(.contentSkipped) }
        return caveats
    }

    /// `ScrollSearchResult.listsNeverScrolled` の事実と対処(失敗文が使う)
    static func listsNeverScrolledNote(_ lists: [String], remedy: ScrollFrameRemedy) -> (fact: String, remedy: String) {
        let names = lists.prefix(3).joined(separator: ", ")
        return ("the swipes started outside \(names), which reported that it could still scroll this way and never scrolled, so its end was not reached"
                    + " — a swipe that starts outside a list can expand or collapse the sheet that holds it instead of scrolling the list",
                "to search inside it, \(remedy.naming(lists.first ?? "it")).")
    }

    /// 払う軸に動かせる容器の数。送った容器(`swept`)が分かれば、それと入れ子(包む・包まれる)でない容器の数 + 1。
    /// 分からなければ、ほかの容器を包まない(いちばん内側の)容器の数 —— 外側の頁を包む容器と内側の一覧を2つと数えない
    static func sameAxisAreaCount(containers: [FTRect], swept: FTRect?) -> Int {
        if let swept {
            return 1 + containers.filter { !TapTargetGeometry.contains($0, swept) && !TapTargetGeometry.contains(swept, $0) }.count
        }
        return containers.filter { c in
            !containers.contains { $0 != c && TapTargetGeometry.contains(c, $0) }
        }.count
    }

    /// 背面の一覧を送った探索が見ていない、手前のモーダル(半分のシート)の中の容器の数。枠では背面の一覧にすっぽり入るので
    /// `sameAxisAreaCount` は入れ子と読んで数えない = シートの中を1行も見ずに「無い」で緑になる
    static func areasInFrontModal(containers: [FTRect], swept: FTRect?, modal: [FTRect]) -> Int {
        guard let swept, !modal.contains(where: { TapTargetGeometry.contains($0, swept) }) else { return 0 }
        return containers.filter { area in
            area != swept && TapTargetGeometry.contains(swept, area) && modal.contains { TapTargetGeometry.contains($0, area) }
        }.count
    }

    /// `modal-gate` の足跡の facts(枠は `;` 区切り)
    static func modalGateFacts(_ scope: ModalScopeCover, container: FTRect?, scrollables: [FTRect], refused: Bool) -> [String: String] {
        var facts = ["dropped": String(scope.droppedCount), "frames": scope.frames.map { StepTraceFormat.frame($0) }.joined(separator: ";"),
                     "scrollables": scrollables.map { StepTraceFormat.frame($0) }.joined(separator: ";"), "refused": StepTraceFormat.bool(refused)]
        if let container { facts["container"] = StepTraceFormat.frame(container) }
        return facts
    }

    /// 探索の始めに開いていたモーダル(`start`)が、今の木(`now`)で**閉じた**と言えるか。申告が消えた(外した要素なし)だけでは言わない ——
    /// 全画面のカバーは呈示元の view を階層から外すので、開いたまま申告が消える。言うのは次のどちらか:
    /// ①もとのモーダルの枠の外の要素が木に戻った(CMP のダイアログ・メニューは閉じると背面の要素が枠の外に戻る)
    /// ②申告があったときの木の中身(`startElements`)が1つも残らず、別の要素に替わった。枠が画面のほぼ全体の形は①では原理的に言えない
    /// (CMP のボトムシートの層は暗幕込みで `0,0 402x838` 等と申告され、戻った要素が全部その中に入る)。開いたままのカバーは中身が残る。
    /// 探索の止め(`modalClosedBySearchResult`)と XCUITest の木の救済・素の送りの注記(`FrontModalWatch`)が共有する
    static func modalGone(start: ModalScopeCover, startElements: [ElementInfo], now: SnapshotResponse,
                          open: OpenCoverContent? = nil) -> Bool {
        guard (now.modalScope?.droppedCount ?? 0) == 0, !start.frames.isEmpty else { return false }
        let shown = now.elements.filter { $0.frame.width > 0 && $0.frame.height > 0 }
        if shown.contains(where: { e in !start.frames.contains { TapTargetGeometry.contains($0, e.frame) } }) { return true }
        return modalContentReplaced(startElements, now: shown) && open?.isShown(in: shown) != true
    }

    /// Android の窓が自分で敷く帯の id(DecorView。3ボタンのナビゲーションの端末では、どの画面の一覧にも居る)。画面の中身ではないので数えない
    /// (数えると、シートが閉じて中身が全部入れ替わっても「開いたまま」と読む)
    private static let systemBarIdentifiers: Set<String> = ["navigationBarBackground", "statusBarBackground"]

    /// 要素の名前(id。無ければラベル)の集合
    static func contentNames(_ elements: [ElementInfo]) -> Set<String> {
        Set(elements.compactMap { e in
            if let id = e.identifier, !id.isEmpty { return systemBarIdentifiers.contains(id) ? nil : "#" + id }
            return e.label.flatMap { $0.isEmpty ? nil : $0 }
        })
    }

    /// 前後の木に共通の要素が1つも無いか。同じ要素 = id(無ければラベル)が同じ、または送れる容器の枠が同じ(中の行が総入れ替えになる長い払いで
    /// 開いたままのモーダルを閉じたと読まない)。どちらかの木に名前のある要素が無ければ言わない
    static func modalContentReplaced(_ before: [ElementInfo], now: [ElementInfo]) -> Bool {
        let was = contentNames(before), isNow = contentNames(now)
        guard !was.isEmpty, !isNow.isEmpty, was.isDisjoint(with: isNow) else { return false }
        let lists = before.filter { $0.scrollable == true }.map(\.frame)
        return !now.contains { $0.scrollable == true && lists.contains($0.frame) }
    }

    /// **払いの後の読みで見つけた対象が、払いで送られたのではなく手前の物が閉じて現れた形**なら、消えた手前の物の id を返す(無ければ nil)。
    /// 条件はすべて: 対象(id で引く)が前の読みにも同じ枠で居た / 前の読みの id が消え、新しい id が1つも無い / 両方の読みにある id の要素が1つも
    /// 動いていない / 消えた要素のどれかが前の読みで対象の中心を覆っていた。実測: RN の入力つきダイアログを開いたままの `tap(scroll:)` の 2 本目の払いで
    /// `ids -7 +0`・共通の要素は不動 = ダイアログが閉じ、裏のボタンを押して ✅。一覧の末尾で行が流れ出るだけの送り(`ids -N +0`)は共通の要素が動くので当たらない。
    /// 枠の比較に許容を置かない(1px でも動いた = 送った側に倒す = 従来どおり押す)
    /// 覆いと読む面の大きさの下限(対象の面積に対する比)。根拠: 対象と同じ幅・同じ高さほどのスナックバー(比 1〜1.5)を外し、
    /// 対象を囲むダイアログの面(実測の RN Dialog は対象の数倍)を残す間の値。測って詰めた値ではない。
    /// 尽きたとき(対象とほぼ同じ大きさの覆い)は判定しない = 従来どおり押す
    static let coverMinimumAreaRatio: Double = 2

    static func coverClosedBySwipe(previous: [ElementInfo], now: [ElementInfo], target: ElementInfo) -> [String]? {
        guard let targetID = target.identifier, !targetID.isEmpty,
              let before = previous.first(where: { $0.identifier == targetID }), before.frame == target.frame else { return nil }
        func byID(_ elements: [ElementInfo]) -> [String: ElementInfo] {
            var out: [String: ElementInfo] = [:]
            for e in elements { if let id = e.identifier, !id.isEmpty, out[id] == nil { out[id] = e } }
            return out
        }
        let was = byID(previous), isNow = byID(now)
        guard Set(isNow.keys).subtracting(was.keys).isEmpty else { return nil }
        for (id, e) in isNow where was[id].map({ $0.frame != e.frame }) == true { return nil }
        let centre = (x: target.frame.centerX, y: target.frame.centerY)
        let gone = was.filter { isNow[$0.key] == nil }
        // 覆いは対象を丸ごと含み、面積が対象の `coverMinimumAreaRatio` 倍以上のものだけ(ダイアログ・シートの面)。対象と同じ帯の
        // スナックバー・トースト(時間で消える)を「払いが閉じた」と読まない
        guard gone.values.contains(where: { e in
            e.frame.width > 0 && e.frame.height > 0 && centre.x >= e.frame.x && centre.x <= e.frame.x + e.frame.width
                && centre.y >= e.frame.y && centre.y <= e.frame.y + e.frame.height
                && TapTargetGeometry.frameContains(e.frame, target.frame)
                && e.frame.width * e.frame.height >= target.frame.width * target.frame.height * coverMinimumAreaRatio
        }) else { return nil }
        return gone.values.sorted { ($0.frame.y, $0.frame.x) < ($1.frame.y, $1.frame.x) }.compactMap(\.identifier)
    }

    /// 見切れの寄せの直後の読みで、全要素の型・id・枠が木の順に同じ(何も動いていない)のにラベル・値・checked だけ変わった要素の名前(id、無ければ型)。無ければ空。
    /// 中身が動かない払いは押しとして届きうる(再生ケース oi631: ボタンの間の隙間から払った寄せで入力クリアが押された)ので、呼び手は寄せを重ねずに止める。
    /// id ごとでなく位置ごとに比べる: id の無い行・同じ id の行(Android の resource-id)が動いて、固定の見出しの文字だけ変わった形を「動かない」と読まない。
    /// **前の読みの文字が別の位置に現れたら流れた**とみなす: ちょうど1ページ・1行ぶん送ったページャ・同じ高さの行は枠が同じ位置へ戻り、文字だけ隣へずれる
    static func clipRecoveryChangedWithoutMoving(previous: [ElementInfo], now: [ElementInfo]) -> [String] {
        guard previous.count == now.count else { return [] }
        func text(_ e: ElementInfo) -> String? {
            let t = (e.label ?? "") + "\u{1F}" + (e.value ?? "")
            return t == "\u{1F}" ? nil : t
        }
        var changed: [Int] = []
        for (index, (was, isNow)) in zip(previous, now).enumerated() {
            guard was.type == isNow.type, was.identifier == isNow.identifier, was.frame == isNow.frame else { return [] }
            if was.label != isNow.label || was.value != isNow.value || was.checked != isNow.checked { changed.append(index) }
        }
        let shifted = changed.contains { i in
            guard let t = text(now[i]) else { return false }
            return changed.contains { j in j != i && text(previous[j]) == t }
        }
        if shifted { return [] }
        return changed.map { now[$0].identifier.flatMap { $0.isEmpty ? nil : "#" + $0 } ?? now[$0].type }
    }

    /// 見切れの寄せの直前の木に居て中心が画面内だった対象が、寄せの直後の木に居ないか(事実の照合だけ。原因は言わない)。
    /// 寄せの前に中心が画面の外だった対象は、寄せで画面外へ出ても「消えた」と言わない
    static func clipRecoveryTargetVanished(before: ElementInfo, screenBefore: FTRect, foundAfter: Bool) -> Bool {
        !foundAfter && TapTargetGeometry.isPointOnScreen(x: before.frame.centerX, y: before.frame.centerY, screen: screenBefore)
    }
}

/// Android の探索の始めの覆い(`ScrollSearchVerdict.androidCoverAtSearchStart`)
enum AndroidSearchCover: Equatable {
    case floatingWindow(FTRect)
    case scrim(frame: FTRect, identifier: String?, name: String)
    /// `dismiss` を申告する要素(シートの暗幕・取っ手。`ScrollStartCover.coverUnderSearchStart` / `dismissibleBehindVoidStart`)。
    /// label・type は id の無い要素の照合に使う(`androidCoverGone`)
    case dismissible(frame: FTRect, identifier: String?, label: String?, type: String, name: String)
    /// 始点の外の、`dismiss` を申告するシートの暗幕(`init(sheetScrimIn:)`)。`names` = 探索の始めの木の要素の名前(閉じたら1つも残らない)
    case sheetScrim(frame: FTRect, identifier: String?, label: String?, type: String, name: String, names: Set<String>)
    /// 全面でない大きい押せる要素(`ScrollStartCover.coverUnderSearchStart` の③)。`anchors` = 探索の始めの他の要素の枠・`vertical` = 払いの軸
    case partial(frame: FTRect, identifier: String?, label: String?, type: String, name: String,
                 anchors: [String: FTRect], vertical: Bool)

    /// 前後の読みで突き合わせる要素(型・id・ラベル・値が木の中で1つだけのもの)の枠
    static func anchorKey(_ e: ElementInfo) -> String { "\(e.type)|\(e.identifier ?? "")|\(e.label ?? "")|\(e.value ?? "")" }

    static func anchors(of elements: [ElementInfo], excluding ref: Int?) -> [String: FTRect] {
        var found: [String: FTRect] = [:]
        var repeated = Set<String>()
        for e in elements where e.ref != ref && e.frame.width > 0 && e.frame.height > 0 {
            guard e.identifier?.isEmpty == false || e.label?.isEmpty == false else { continue }
            let key = anchorKey(e)
            if found.updateValue(e.frame, forKey: key) != nil { repeated.insert(key) }
        }
        for key in repeated { found[key] = nil }
        return found
    }

    var describe: String {
        switch self {
        case .floatingWindow(let w): return "a window smaller than the screen (a dialog or menu) at \(StepTraceFormat.rect(w))"
        case .scrim(_, _, let name): return "a full-screen touchable \(name) (a sheet's or dialog's dimmed background)"
        case .sheetScrim(_, _, _, _, let name, _): return "a sheet's dimmed background \(name)"
        case .dismissible(_, _, _, _, let name): return "a part of a sheet or dialog that reports it can be dismissed (\(name))"
        case .partial(_, _, _, _, let name, _, _): return "a large touchable \(name) (it may be the dimmed background of a drawer or sheet)"
        }
    }

    var traceText: String {
        switch self {
        case .floatingWindow(let w): return "window " + StepTraceFormat.frame(w)
        case .scrim(let f, _, _): return "scrim " + StepTraceFormat.frame(f)
        case .dismissible(let f, _, _, _, _): return "dismissible " + StepTraceFormat.frame(f)
        case .sheetScrim(let f, _, _, _, _, _): return "sheetScrim " + StepTraceFormat.frame(f)
        case .partial(let f, _, _, _, _, _, _): return "partial " + StepTraceFormat.frame(f)
        }
    }

    init(dismissible e: ElementInfo) {
        self = .dismissible(frame: e.frame, identifier: e.identifier, label: e.label, type: e.type, name: TapTargetGeometry.describe(e))
    }

    /// 払いの始点を含まないシートの暗幕(Flutter の縦向きのボトムシート: 暗幕 (0,0 1080x653)・始点 (540,666) はシートの上端の余白で、
    /// どの要素にも入らない。シートはアプリの窓の中 = 窓の行でも見つからない)。シートの面から始めた払いも、シートを引き下げて閉じる。
    /// 幾何(`SheetScrim.find`)だけでは画面の上端の大きな押せる絵も当たるので、`dismiss` の申告を合わせて求める
    init?(sheetScrimIn snapshot: SnapshotResponse) {
        guard !KeyboardWait.isShown(snapshot), let e = SheetScrim.find(in: snapshot), ScrollStartCover.declaresDismiss(e) else { return nil }
        self = .sheetScrim(frame: e.frame, identifier: e.identifier, label: e.label, type: e.type, name: TapTargetGeometry.describe(e),
                           names: ScrollSearchVerdict.contentNames(snapshot.elements))
    }
}

extension ScrollSearchVerdict {
    /// 中身が動いたか: 前の周までの印か、直前の読みと今の読みの署名の違い。直前の読みが無ければ印だけ
    static func contentMoved(everMoved: Bool, previous: SnapshotResponse?, current: SnapshotResponse,
                             same: (SnapshotResponse, SnapshotResponse) -> Bool) -> Bool {
        everMoved || previous.map { !same($0, current) } == true
    }

    /// 横の払いで画面ごと入れ替わったか(指の払いが「前の画面へ戻る」身振りになった形)。ナビゲーションバーの題・名前が1つも残らず、
    /// バーの外の id の付いた要素も1つも残らないときだけ true。横のページャ・カルーセル(バーか外の要素が残る)、
    /// バーの無い画面(Compose / Flutter / Android)は区別できないので false。バーの中の子は id を見ない(画面の題は画面をまたいで同じ id を持つ)。
    /// **戻るボタンが在って、消えるか名前(= 戻り先の題)が替わったことも求める**(題も中身もページごとに替わるページャを戻る向きに
    /// 送った形は、戻るボタンが無いか同じまま)。名前の同じ戻るボタンが続く画面へ戻った形は見分けられず false
    static func horizontalSwipeReplacedScreen(before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        func split(_ snapshot: SnapshotResponse) -> (bar: Set<String>, content: Set<String>) {
            let bars = snapshot.elements.filter {
                $0.type == "navigationBar" && $0.frame.width > 0 && $0.frame.height > 0
                    && ScrollGeometry.intersection($0.frame, snapshot.screen) != nil
            }.map(\.frame)
            var bar = Set<String>(), content = Set<String>()
            for element in snapshot.elements {
                if element.type == "navigationBar" {
                    bar.formUnion([element.identifier, element.label].compactMap { $0 }.filter { !$0.isEmpty })
                } else if bars.contains(where: { $0.containsClosed(x: element.frame.centerX, y: element.frame.centerY) }) {
                    if element.type != "button", let label = element.label, !label.isEmpty { bar.insert(label) }
                } else if let id = element.identifier, !id.isEmpty {
                    content.insert(id)
                }
            }
            return (bar, content)
        }
        func backButtons(_ snapshot: SnapshotResponse) -> [String] {
            snapshot.elements.filter { $0.identifier == "BackButton" && $0.type == "button" }.map { $0.label ?? "" }
        }
        let old = split(before), new = split(after)
        let backBefore = backButtons(before)
        guard !backBefore.isEmpty, backBefore != backButtons(after) else { return false }
        return !old.bar.isEmpty && !old.content.isEmpty && !after.elements.isEmpty
            && old.bar.isDisjoint(with: new.bar) && old.content.isDisjoint(with: new.content)
    }

    /// 探索がアプリの消失・前面を離れた・開いたモーダル(`modalStopped`)で止まった = 対象の有無を確かめていない
    /// (「見つからない」の記録・select の空要素・notExist の緑にしない)
    static func searchStoppedWithoutLooking(_ result: ScrollSearchResult) -> Bool {
        result.appGone != nil || result.appLeftForeground != nil || result.modalStopped || result.keyboardCloseChangedScreen
            || result.swipeClosedCover || result.stoppedBehindSheet || result.refusedOtherAxis || result.clipRecoveryChangedScreen
            || result.swipeChangedScreen || result.staleDeclaredTop || result.pageAreasHeld
    }

    /// 覆い(キーボードを含む)の下のまま見つかった対象は、向き・払う上限・待ちでは出せない = その向きの案内を重ねない
    static func coveredStopDropsDirectionAdvice(covered: Bool, _ result: ScrollSearchResult?) -> Bool {
        covered && result?.stoppedUnmoving == true && result?.appLeftForeground == nil
    }

    /// 事実(1行目へ)と対処(次の行)に分けた形。失敗文はこちらを使う(DR-283)
    static func multiAreaHintParts(_ result: ScrollSearchResult?, takesScrollFrame: Bool, withScrollBlock: String) -> (fact: String, remedy: String)? {
        let areas = result?.sameAxisAreas ?? 0
        // 前面のモーダルが申告された木では言わない: 数えた容器はモーダルの中の枠で、対象は裏に居る(名指して送っても届かない。閉じる案内が呼び手の文にある)
        guard areas > 1, result?.coverHint == nil else { return nil }
        let swept = result?.sweptArea.map { " The search swiped the one at \(StepTraceFormat.rect($0))." } ?? ""
        let candidates = result?.sameAxisCandidates ?? []
        let names = candidates.prefix(4).map { ScenarioCodeGen.literal($0) }.joined(separator: ", ")
        let named = names.isEmpty ? " (none of them has an id or label to name)" : " (declared: \(names)\(candidates.count > 4 ? ", …" : ""))"
        // 1度も動かなかった探索は「1つだけ動いた」と言わない(同じ文の「nothing moved at all」と矛盾する)
        let moved = result?.contentEverMoved == true ? "the swipes moved only one of them" : "no swipe moved any of them"
        return (" \(areas) scroll areas on screen move this way and \(moved).\(swept)",
                FailureTextLayout.remedyLine("The element may be in another one — name the area that holds it with "
                    + (takesScrollFrame ? "scrollFrame:" : "\(withScrollBlock)(scrollFrame: …) { }") + named + "."))
    }

    /// 探索が端で動かないときに中身が増えるのを待つ予算。書かれた `waitSeconds:` はいつでもそれ。書かれていない触る操作は、**1度も動かなかった
    /// 探索だけ** exist / select と同じ既定(`tunables.defaultTimeout`)の内は待つ(開いた直後の読み込み中・骨組みは作成時に見分けられず、
    /// 書く側に任せると時々の赤になる。DR-291)。動いた後に着いた端は待たない(下端で続きを読む一覧は書く側が `waitSeconds:` を書く。
    /// 待つと見つからない赤の run が既定の秒数だけ延びる。DR-291)。scrollTo・notExist は書かれたときだけ(毎回の「無い」の確認を遅くしない)
    static func endWaitBudget(stepTimeout: Double?, action: String?, contentEverMoved: Bool, defaultTimeout: Double) -> Double? {
        if let stepTimeout { return stepTimeout }
        guard !contentEverMoved else { return nil }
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
}
