// MCPServer+Hints.swift
// 木に添える注記・ヒント(sheet・ghost・スクロール・類似ラベル・切り詰め・pinch・focus・座標等)。WebView・グリッドは MCPServer+WebViewHints.swift、曖昧ラベル・重複 id は MCPServer+LabelHints.swift。本体は MCPServer.swift(instance 状態はそちらに置く)

import Foundation
import Synchronization
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    /// 半開きシートのグラバー。**名前で特定できるときだけ**返す(当てずっぽうのドラッグは
    /// 地図やリストを勝手に動かすので、確信が無いなら何もしないほうが良い)。
    /// UIKit/SwiftUI のシートは `Card grabber` のような id/ラベルを出す(実測: Apple マップ)。
    /// 名前に加えて半開きシートの上端の縁に載っていることを求める(`SheetGeometry.draggableSheetGrabber`。
    /// 救済のドラッグと手で開く案内が共有 = 撃たない部品を「これを引け」と名指ししない)
    static func sheetGrabber(in snapshot: SnapshotResponse) -> ElementInfo? {
        SheetGeometry.draggableSheetGrabber(in: snapshot)
    }

    /// 救済(半開きシートを広げての再試行)がレイアウトを変えた可能性を伝える。
    /// **検出できるものは名指しする**: 救済前に横ページャ(`pageIndicator`)があり救済後に
    /// 消えていれば、`direction` がもうページ送りの意味を持たないことまで言う
    /// (実測: Apple マップの経路一覧が横ページャ→縦リストに化けた回。直前の
    /// ft_snapshot の「direction: right で届く」という案内と実際の結果が食い違っていた)。
    /// 消えていない/両方に無いときは汎用の一文のみ(それ以上の推測はしない=誤検知回避)
    static func sheetExpansionLayoutNote(before: SnapshotResponse, after: SnapshotResponse) -> String {
        let generic = " Expanding the sheet may have changed the layout."
        let hadPager = before.elements.contains { $0.type == "pageIndicator" }
        let stillHasPager = after.elements.contains { $0.type == "pageIndicator" }
        guard hadPager, !stillHasPager else { return generic }
        return generic + " The paged layout (pageIndicator) is gone — it looks like the sheet became"
            + " a single vertical list, so `direction` no longer selects which page to advance."
    }

    /// シート展開救済で scrollFrame 容器が実際に伸びたか。伸びていなければ再試行(逆走査
    /// 8本+通常8本)は最初から無駄なので撃たない(実測: Apple マップの乗換案内
    /// シートはグラバーを引いても伸びず、32.5秒かけて同じ失敗をなぞっていた)。
    /// **どちらかの高さを測れなかったら「伸びた」扱い** = 再試行する(判断できない
    /// ときに救済を奪わない)。+1 は同一高の描画ゆらぎ吸収
    static func sheetExpansionGrew(beforeHeight: Double?, expandedHeight: Double?) -> Bool {
        guard let beforeHeight, let expandedHeight else { return true }
        return SheetGeometry.expansionGrew(beforeVisibleHeight: beforeHeight, afterVisibleHeight: expandedHeight)
    }

    /// シートを広げただけで目標が画面に出たか。出ていれば**再スワイプはしない**
    /// (呼び手の doc 参照 —— この画面ではスワイプがシートの折りたたみに化けるので、
    /// 出した行を自分で引っ込めることになる)。
    ///
    /// **容器の外の一致でも返す**(nil にしない): 探索が `scrollFrame` の中を歩くのは「まだ見えていない行を
    /// 出すため」で、展開でシートの見出しごと出てきた場合(実測: `*立川*` は展開後のシート見出し `立川駅` にも当たる)、
    /// nil を返して再スワイプに入ると、この画面ではシートを畳んで出した行を引っ込める。
    /// ただし**容器が引けて、木の順の先頭が容器の外なら、容器の中の一致を先に採る**(計測: 先頭の見出しだけを見て、
    /// 一覧の中の「立川で降車」を見落とした = 3回中3回)。序数・相対の指定は自分で1つを選んだ書き方なので触らない。
    ///
    /// 呼び手は、返った一致がその容器の外なら**成功にしない**(`matchIsOutsideScrollFrame`。
    /// 再スワイプはしないまま「リストの中では見つからなかった」で終える)。
    ///
    /// 「見えている」は **DSL の探索が見つかったにする関門と同じ FTCore の判定**で言う(StepExecutor+ScrollSearch の found の関門:
    /// 外せない覆い・バーの下 `touchBlock` / 同じ点へ潰れた送り残し `stackedRefs` / キーボードの下 `keyboardCoveredAdvisory` /
    /// 探索の画面外 `isOffscreenForSearch`)。**ここに2つ目の「見えているか」の定義を置かない** —— 素の `offscreenAdvisory` だけでは
    /// DSL が見つかったにしない対象(キーボードやバーの下)を passed にした。退化 frame(幅か高さ 0)は手前で落とす
    /// (画面の内側にある 0x0 を画面内と答えるので、これが無いと**描かれていない一致で救済を打ち切る**)。
    /// `scale` / `inferring` / `paintOrderIsReal` は DSL と同じ値を呼び手が渡す(既定値を置かない)。
    /// **関門で落ちた一致(キーボード・バーの下・積み重なり)は nil = 呼び手は再試行の探索へ進む** —— 撃てない対象を passed にする
    /// 誤った緑より、再スワイプがシートを畳みうる赤を採る(容器の外の一致を返す上の規則は、関門を通った一致にだけ効く)。
    /// 組み合わせの揃いは `SheetExpansionRevealTests.testRescueGateComposesTheSameJudgmentsAsTheDSLFoundGate`
    static func visibleAfterExpansion(step: FlowStep, in snapshot: SnapshotResponse,
                                      scale: Double, inferring: Bool, paintOrderIsReal: Bool) -> ElementInfo? {
        guard let locator = step.locator else { return nil }
        let finger = FTSwipeDirection(rawValue: step.direction ?? "")
        let vertical = finger != .left && finger != .right
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen).frame
        let stacked = OcclusionGeometry.stackedRefs(snapshot.elements)
        let usable: (ElementInfo) -> Bool = {
            $0.frame.width > 0 && $0.frame.height > 0
                && TapTargetGeometry.touchBlock($0, in: snapshot.elements, screen: snapshot.screen, safeAreaTop: snapshot.safeAreaTop,
                                                scale: scale, inferring: inferring, searchFinger: finger,
                                                paintOrderIsReal: paintOrderIsReal) == nil
                && !stacked.contains($0.ref)
                && TapTargetGeometry.keyboardCoveredAdvisory($0, keyboardFrame: keyboard) == nil
                && !TapTargetGeometry.isOffscreenForSearch($0, in: snapshot.elements, screen: snapshot.screen, vertical: vertical,
                                                           leavesAcrossClip: true, inferring: inferring, scale: scale)
        }
        let hit = LocatorResolver.match(locator, in: snapshot)
        // 容器が引けないときは選び直さない(容器の外かを言えない = 外の一致を「中」として採りうる)
        if locator.index == nil, locator.relative?.isEmpty ?? true,
           let container = scrollFrameContainer(step: step, in: snapshot),
           hit.map({ !usable($0) || !container.contains($0.frame) }) ?? true,
           let inside = (LocatorResolver.resolvedCandidates(locator, elements: snapshot.elements, screen: snapshot.screen) ?? [])
               .first(where: { usable($0) && container.contains($0.frame) }) {
            return inside
        }
        guard let hit, usable(hit) else { return nil }
        return hit
    }

    /// `scrollFrame` の容器の矩形(rect の指定か、ロケータを今の木で引いたもの)。分からなければ nil
    static func scrollFrameContainer(step: FlowStep, in snapshot: SnapshotResponse) -> FTRect? {
        step.scrollFrameRect ?? step.scrollFrame.flatMap({ ScrollFrameResolution.resolve($0, in: snapshot)?.frame })
    }

    /// 前面のアプリ内アラートとそのボタン(無ければ nil)。`RefGuard.goneMessage` へ渡す
    static func frontInAppAlertWithButtons(_ snapshot: SnapshotResponse)
        -> (alert: ElementInfo, buttons: [String], buttonRefs: [Int])? {
        AlertTreeScope.frontInAppAlert(in: snapshot).map {
            let elements = AlertTreeScope.buttonElements(of: $0, in: snapshot)
            return ($0, elements.compactMap { $0.label.map(SnapshotRenderer.displayText) }, elements.map(\.ref))
        }
    }

    /// `visibleAfterExpansion` が容器で絞らずに採った一致が、`scrollFrame` の容器の**外**だったときの注記(中・容器が分からないときは空)。
    /// 黙ると「容器の中の行に届いた」と読まれる(計測: `*立川*` がシートの見出しに当たり、リストの行には届いていなかった)
    static func matchOutsideScrollFrameNote(_ hit: ElementInfo, step: FlowStep,
                                            in snapshot: SnapshotResponse) -> String {
        guard matchIsOutsideScrollFrame(hit, step: step, in: snapshot) else { return "" }
        return " The only match [\(hit.ref)] \(RefGuard.describe(hit)) is OUTSIDE the scrollFrame container, so no row"
            + " inside the list was found — the list was NOT confirmed to contain it."
    }

    /// シートを広げても容器の中に一致が無かったときの見出し(エラーにせず、広げた後の木を続けて返す)。
    /// 「見つかった」と読まれない語だけを使う
    static func sheetExpandedWithoutMatchHeadline(_ selectorText: String, truncation: String) -> String {
        "scrollTo \"\(selectorText)\" did NOT find it inside the scrollFrame list\(truncation). The sheet is now expanded,"
            + " so the rows it holds are listed below — read them here instead of searching again."
    }

    /// `scrollFrame`(rect か ロケータ)が分かり、一致がその外にあるか。容器が分からなければ false。
    /// `FTRect.contains` は**中心**で見る(容器の端で数 pt はみ出した行は中 = 見つかった行を失敗にしない)
    static func matchIsOutsideScrollFrame(_ hit: ElementInfo, step: FlowStep,
                                          in snapshot: SnapshotResponse) -> Bool {
        guard let container = scrollFrameContainer(step: step, in: snapshot) else { return false }
        // ページ番号の表示は枠の外でも見つかったにする(探索本体と同じ規則)
        if ScrollFrameResolution.isPageIndicatorOutsideFrame(hit, step: step, in: snapshot) { return false }
        return !container.contains(hit.frame)
    }

    /// **救済が効かないと分かった画面で、手で開く手順を名指しする**(監査)。
    /// 救済が「もう一度やっても同じ」で終わったとき、読み手に残る手は
    /// **グラバーを全開まで引いてから素の ft_snapshot を撮る**(探索が届かなくても、
    /// 展開後の木には行が載る。実測でこれだけが通った)。文言だけの案内では毎回
    /// 座標ドラッグを組み立てさせることになるので、**ref と目標 y まで出す** ——
    /// `ft_drag` は fromRef を取れるので、これはシナリオにも書ける形になる。
    /// グラバーを名指しできない画面では黙る(当てずっぽうの座標は勧めない)
    static func sheetManualExpandHint(_ snapshot: SnapshotResponse) -> String {
        guard let grabber = sheetGrabber(in: snapshot) else { return "" }
        let toY = Int((snapshot.screen.height * expandedSheetTopRatio).rounded())
        return " To open the sheet by hand: ft_drag fromRef: \(grabber.ref) toY: \(toY)"
            + " (that is [\(grabber.ref)] \(RefGuard.describe(grabber))), then read the rows with a"
            + " plain ft_snapshot — a fully expanded sheet lists them even when the scroll search"
            + " cannot walk to them."
    }

    /// 救済(シート展開 + 再試行)が**この画面では効かない**と分かったことを覚える鍵。
    /// **木の指紋そのもの**にする: 同じ画面で ft_scroll_to を撃ち直すと、
    /// 実測で救済だけに 21.2 秒を再び払っていた —— 1回目の結末は「3回目も同じ」と
    /// 明言しているのに、機械側は次の呼び出しで何も覚えていなかった。
    /// **セレクタごとには割らない**: 効かない理由は画面の性質(リスト内のドラッグが外側シートの
    /// 折りたたみに化ける)であって、何を探しているかではない
    static func sheetRescueKey(_ snapshot: SnapshotResponse) -> String {
        "\(treeFingerprint(snapshot))"
    }

    /// 再試行後の scrollFrame 容器の姿(リスト端でのスワイプが外側シートの折りたたみ/閉鎖に
    /// 化ける画面の検出)。救済前に測れていた容器が再試行後の木から消えていたら `gone`
    /// (実測: Apple マップの乗換案内は再試行のスワイプでシートごと閉じ、
    /// 最終画面が地図だけになっていた)。縮んでいたら `shrunk`。救済前から測れていない
    /// 容器については黙る(嘘を足さない)
    enum SheetRetryContainerState { case silent, shrunk, gone }
    /// 縮んだかの基準: 救済前に**見えていた**高さ、無ければ展開直後の高さ。救済前の容器が木に居ても画面の外(見えている高さ 0)なら
    /// 基準にしない —— 0 を基準にすると最終の高さが何であれ縮んだと言えず、「再試行がまた畳んだ」を黙る
    static func sheetRescueReferenceHeight(before: Double?, expanded: Double?) -> Double? {
        if let before, before > 0 { return before }
        return expanded
    }
    static func sheetRetryContainerState(beforeHeight: Double?, finalHeight: Double?)
        -> SheetRetryContainerState {
        guard let beforeHeight else { return .silent }
        guard let finalHeight else { return .gone }
        return finalHeight < beforeHeight - 1 ? .shrunk : .silent
    }

    /// 待ちの秒数の印字。`5.0s` ではなく `5s`(既定値の桁が増えるだけで情報が無い)。
    /// **`Int(_:)` へ直に渡さない**: waitSeconds の値域は下限だけなので 2^63 以上も届き、変換がトラップしてサーバごと落ちる
    static func secondsText(_ seconds: Double) -> String {
        guard seconds == seconds.rounded() else { return String(format: "%.1fs", seconds) }
        return Int(exactly: seconds).map { "\($0)s" } ?? String(format: "%.0fs", seconds)
    }

    /// 満額待って外れた回に、**払った場所で**上限の変え方を名指しする。
    /// `waitSeconds` は全ての待ち(ft_snapshot / 操作系の snapshotAfter)に元からあるが、
    /// 外れた回の文がどこにもそれを名指していなかったため、読み手には「5秒固定」と読まれ、
    /// **外れると分かっている待ちにも毎回満額**を払っていた。
    /// 逃げ道は払った場所で言う(`SnapshotTruncation.remedy` と同じ規律)
    /// waitFor が外れたときの見出し(ft_snapshot・snapshotAfter・ft_batch が共有)。**切り上げたなら、そう言う** ——
    /// 黙って「現れなかった」とだけ言うと、読み込みの遅い画面で誤った「無い」として読まれる
    /// 勧めるのは ft_snapshot の waitFor だけ(ft_snapshot は waitForChange を持たず、操作に付け直すと同じ操作をもう一度送る)
    /// `explain`: 逃げ道の説明(ft_snapshot waitFor・waitSeconds)を付けるか。**デバイスごとに初回だけ**(呼び手が
    /// `firstTime("waitMissExplained")` を渡す。同じ長文が1計測で3回出ていた)
    /// `alertStopAfter`: 前面に新しく出たアラートで待ちを止めた経過秒(`waitBlockingAlert`)。アラートの名前とボタンはここでは言わない
    /// (比べる木がある呼び手は続く `appearedPromptNote` が言い、無くても返す木はアラートだけに絞られ `snapshotBody` の注記が名指す)
    /// `final`: 返す木。一致する文字が位置を持たずに在れば「現れなかった」と言わず、そのとおり言う(`framelessMatch`)
    static func waitMissHeadline(_ waitFor: String, in final: SnapshotResponse, seconds: Double, quietStopAfter: Double?,
                                 alertStopAfter: Double?, framelessStopAfter: Double?, placeholderStopAfter: Double?,
                                 before: SnapshotResponse?, explain: Bool = true) -> String {
        if framelessMiss(waitFor, in: final, found: false, alertStopAfter: alertStopAfter), let text = framelessMatch(waitFor, in: final) {
            return "waitFor \"\(waitFor)\" matches a text that is there but has no position: \(describeFrameless(text, in: final))."
                + " It is not counted as found — no selector or ref reaches it and whether it is drawn cannot be confirmed from the"
                + " tree (a scenario's exist / tap does not match it either) — but its content can be read as is; the wait "
                + (framelessStopAfter.map { "stopped after \(secondsText(($0 * 10).rounded() / 10)) because two reads in a row had it"
                    + (before?.framelessTexts?.contains { $0.label == text.label } == true
                        ? " (it was already there before the action, so it does not show the action's result — wait for the new value itself if it should change)" : "") }
                   ?? quietStopAfter.map { "stopped after \(secondsText($0)) because the screen had stopped changing" }
                   ?? placeholderStopAfter.map { "stopped after \(secondsText(($0 * 10).rounded() / 10)) because the screen had stopped changing"
                       + " with this text shown as an empty input field's placeholder" }
                   ?? "ran to the \(secondsText(seconds)) cap")
        }
        if let stopped = alertStopAfter {
            return "waitFor \"\(waitFor)\" did not appear — an alert came up in front of the app, so the wait stopped"
                + " after \(secondsText((stopped * 10).rounded() / 10))"
                + " instead of running to the \(secondsText(seconds)) cap (the screen behind it waits until it is closed)"
        }
        if let stopped = placeholderStopAfter {
            return "waitFor \"\(waitFor)\" did not appear — an empty input field shows \(shownPlaceholder(waitFor, in: final)) as its placeholder, and the screen had"
                + " stopped changing, so the wait stopped after \(secondsText((stopped * 10).rounded() / 10))"
                + " instead of running to the \(secondsText(seconds)) cap"
        }
        guard let stopped = quietStopAfter else {
            return "waitFor \"\(waitFor)\" did not appear within \(secondsText(seconds))"
                + (explain ? waitTimeoutRemedy : "")
        }
        return "waitFor \"\(waitFor)\" did not appear — the screen had not changed for"
            + " \(secondsText(waitForQuietCutoffSeconds)), so the wait stopped after \(secondsText(stopped))"
            + " instead of running to the \(secondsText(seconds)) cap"
            + (explain ? " (if it is still loading without changing the screen, read it again with ft_snapshot waitFor:"
                + " <something the loaded screen has>, more than once if needed, before deciding to repeat the action)" : "")
    }

    /// 外れた待ちが「位置を持たない文字には一致した」形か。この形では、呼び手は「下へスクロール」「似たラベルは無い」を足さず
    /// (どちらも見出しと食い違う)、1回だけの説明(`waitMissExplained`)も使わない
    static func framelessMiss(_ waitFor: String, in final: SnapshotResponse, found: Bool, alertStopAfter: Double?) -> Bool {
        !found && alertStopAfter == nil && framelessMatch(waitFor, in: final) != nil
    }

    /// **待ちが外れたとき、前面に新しく出たものを名指しする**(待ちは足さない = 外れた応答に事実を足すだけ)。
    /// 実測(Apple マップ): 操作の後に遅れて出た通知の全面シートと「安全に目的地に到達するために」に3回ぶつかり、
    /// 待ちが外れても木を読み直すまで気付かなかった(1回あたり待ち約4秒 + 思考約3秒)。
    /// waitFor が当たったときの1行。**何に当たったかを名指しする**(計測: `*円*` が畳まれた地図のピンの
    /// ラベルに当たり、エージェントは運賃が出たと読み違えた)。畳まれた群の中なら下の一覧に行が無いことも言う
    /// waitFor が、操作の前から同じ id・ラベル・値で在った要素に一致した = 待たずに返り、操作の結果を待ったことにならない
    /// (実測: ft_batch の waitFor が開く前の `overlay=none` に即一致し、AI がその値を期待値に書いて本番で赤)。事実だけを言う
    static func waitMatchedBeforeNote(_ selector: String, before: SnapshotResponse?, now: SnapshotResponse,
                                      canWaitForChange: Bool) -> String {
        guard let before, let first = matchedElements(selector, in: now).first,
              matchedElements(selector, in: before).contains(where: {
                  $0.identifier == first.identifier && $0.label == first.label && $0.value == first.value
              }) else { return "" }
        return "note: \"\(selector)\" already matched \(RefGuard.describe(first)) with the same text before the action, so the wait"
            + " returned at once and does not show the action's result. "
            + (canWaitForChange ? "To wait until the screen changes, pass waitForChange: true instead; to wait for a new value, wait for that value itself.\n"
                                : "To wait for a new value, wait for that value itself.\n")
    }

    static func waitForAppearedNote(_ selector: String, in snapshot: SnapshotResponse,
                                    collapsingBulk: Bool) -> String {
        let matched = matchedElements(selector, in: snapshot)
        guard let first = matched.first else { return "waitFor \"\(selector)\" appeared.\n" }
        let folded = SnapshotRenderer.foldedGroups(snapshot, flagging: [:], collapsingBulk: collapsingBulk)
            .first(where: { $0.value.contains(first.ref) })?.key
        // **数えるのは画面に描かれた、他の一致に入れ子でない要素だけ**(セルとその中の文字は1つ。計測で「+23 more」と
        // 出たが画面の行は十数行だった)
        let drawn = matched.filter { element -> Bool in
            element.frame.width > 0 && element.frame.height > 0
                && TapTargetGeometry.offscreenAdvisory(for: element, screen: snapshot.screen) == nil
        }
        func encloses(_ outer: ElementInfo, _ inner: ElementInfo) -> Bool {
            let outerArea: Double = outer.frame.width * outer.frame.height
            let innerArea: Double = inner.frame.width * inner.frame.height
            // 同じ枠なら木の深いほうが内側(行と、その中で行いっぱいの文字)
            return outer.ref != inner.ref && outer.frame.contains(inner.frame)
                && (outerArea > innerArea || (outerArea == innerArea && outer.depth < inner.depth))
        }
        let outermost = drawn.filter { inner in !drawn.contains { encloses($0, inner) } }
        let more = outermost.filter { $0.ref != first.ref && !$0.frame.contains(first.frame) }.count
        let others = more > 0 ? " (+\(more) more)" : ""
        let where_ = folded.map { " — inside the folded group #\($0) (a folded map-style label: it may not be the content you waited for; expandBulk lists the group)" } ?? ""
        // **ラベルを必ず出す**(describe は #id を優先するが、畳まれる群は id を共有するので id では区別できない)
        let described = RefGuard.describe(first)
        var label = ""
        if let text = first.label, !described.contains("\"\(text)\"") { label = " \"\(text)\"" }
        return "waitFor \"\(selector)\" appeared: matched [\(first.ref)] \(described)\(label)\(others)\(where_).\n"
    }

    /// ①操作前に無かった alert → 名前とボタン ②操作前に無かったラベルの操作子だけが `appearedPromptMaxButtons` 個以下
    /// しか無い画面 → そのボタン(型の無い全面シートはこの形でしか見えない)。比べる木(操作前・前回の読み)が無ければ言わない
    static func appearedPromptNote(before: SnapshotResponse?, now: SnapshotResponse) -> String {
        guard let before else { return "" }
        func buttonLabels(_ elements: [ElementInfo]) -> [String] {
            elements.filter { BridgeSnapshotThinning.operableTypes.contains($0.type) }
                .compactMap { $0.label.map(SnapshotRenderer.displayText) }.filter { !$0.isEmpty }
        }
        // **木を伏せる側と同じ判定**(`AlertTreeScope.frontInAppAlert` = いちばん手前・描かれているもの)。別に数えると
        // 注記と木で別のアラートを指す
        if let alert = newFrontAlert(before: before, now: now) {
            let buttons = AlertTreeScope.buttonLabels(of: alert, in: now)
            // `describe` が型名(alert)を含むので「an alert」を重ねない(計測で "an alert alert" と指摘)
            return " — \(RefGuard.describe(alert)) has come up since the previous read"
                + (buttons.isEmpty ? "" : " (buttons: " + buttons.map { "\"\($0)\"" }.joined(separator: " / ") + ")")
                + "; it may be what is in the way"
        }
        let buttons = buttonLabels(now.elements)
        let earlierButtons = buttonLabels(before.elements)
        let earlierLabels = Set(before.elements.compactMap { $0.label.map(SnapshotRenderer.displayText) })
        // **「全部が新しい」を求めない**(実測: 通知の販促シートの「閉じる」は前の画面にもあり、黙った)。
        // 押せる物が減って(= 画面が置き換わった)、そのうち1つでも前に無かったなら言う
        guard (1...appearedPromptMaxButtons).contains(buttons.count), earlierButtons.count > buttons.count,
              buttons.contains(where: { !earlierLabels.contains($0) }) else { return "" }
        return " — the screen now offers only " + buttons.map { "\"\($0)\"" }.joined(separator: " / ")
            + " (fewer than before, and not all of them were in the previous read): a prompt or sheet may have come up in front"
    }
    /// `before` に同じラベルの alert が無い、いちばん手前の alert(`AlertTreeScope.frontInAppAlert`)。注記(`appearedPromptNote`)と
    /// 待ちの打ち切り(`waitBlockingAlert`)が共有する = 名指すアラートと止めたアラートを同じにする
    static func newFrontAlert(before: SnapshotResponse, now: SnapshotResponse) -> ElementInfo? {
        guard let alert = AlertTreeScope.frontInAppAlert(in: now) else { return nil }
        let earlier = Set(AlertTreeScope.drawnAlerts(in: before.elements, screen: before.screen).map { $0.label ?? "" })
        return earlier.contains(alert.label ?? "") ? nil : alert
    }

    /// 「前面に出たもの」とみなす操作子の上限。**根拠**: 実測の全面シートは2個(通知を有効にする / 今はしない)、
    /// アプリ内 alert のボタンは1〜3個。普通の画面は操作子がこれより多い。**尽きたとき**: 注記が出ないだけ
    static let appearedPromptMaxButtons = 3

    static let waitTimeoutRemedy =
        " (waitSeconds: <seconds> sets this cap — a smaller one to find out sooner,"
        + " a larger one for a slow load)"

    /// シート展開救済が走った(または意図的に省いた)ことを表す、応答の先頭に立つ固定の語。
    /// **所要時間の内訳(`scrollTimingNote`)と同じ語**にしてあるので、1つの文字列で
    /// 「起きたか」と「いくらかかったか」の両方を拾える —— 散文からの判別が難しいとして
    /// 構造化フラグを求められたことがあるが、この応答は宛先が
    /// エージェントの本文1本なので、**別の機械可読チャネルを増やさず語を固定する**側で応える
    static let sheetRescueMarker = "note: sheet-expand rescue "

    /// この長さ未満(ms)の探索は、救済(シート展開)が無ければ内訳を出さない —— 短い探索まで
    /// 毎回「何本振ったか」を出すと、実際に遅い回(実測 9.8/12.8/15.6s)の内訳が
    /// 埋もれる。救済ありは長さに関わらず出す(遅さの主因を切り分けたい回だから)
    static let scrollTimingNoteThresholdMs = 2000

    /// 届かなかった ft_scroll_to が画面を動かした事実の TODO(下書きへ。行は残さない)
    static func failedScrollTodo(selector: String, swipes: Int) -> String {
        "TODO: during the exploration scrollTo \"\(selector)\" did not reach the element after \(swipes) swipe(s),"
            + " so the screen was scrolled from where it was — the steps after this one assume that position"
    }

    /// ft_scroll_to の所要時間の内訳(成功・見つからない の両方の応答の先頭)。**純粋関数**にして計測点(ContinuousClock)と
    /// 切り離す。swipes が nil(runScrollSearch を経由しなかった)でも壊れない
    /// ft_scroll_to の応答の見出し。**1回もスワイプしていなければ「スクロールした」と言わない**(目的の要素が最初から
    /// 画面に居た形。実測: 「scrolled to」と返り、動いたと読まれた)。回数が分からない(nil)ときは従来の文
    /// `hiddenUnderChrome` = プラットフォームが「その位置では hittable でない」と答えた(`hiddenUnderChromeWarning`)。
    /// 木に居るだけで描かれていないものを「画面にある」「スクロールした」と言わない
    /// `underKeyboard` = 着いた要素の中心がソフトキーボードの下(`keyboardCoverageNote` が「beneath it」と言うのと同じ判定)。
    /// 成功の見出しと注記が食い違うと「届いた」と読まれる。ここでは到達を言わず、キーボードの下だと言う
    static func scrollToHeadline(_ selectorText: String, swipes: Int?, hiddenUnderChrome: Bool, underKeyboard: Bool) -> String {
        if underKeyboard {
            return "\"\(selectorText)\" is in the tree but under the soft keyboard — scrolling did not bring it clear of"
                + " the keyboard, so a tap or type there would hit the keyboard (close it first: ft_hide_keyboard)"
        }
        if hiddenUnderChrome {
            return "\"\(selectorText)\" is in the tree but the platform reports it is NOT hittable at its position"
                + " — it is hidden under a bar or overlay (or not drawn), so it is not on screen in a tappable form"
        }
        return swipes == 0 ? "\"\(selectorText)\" was already on screen (no scroll needed)"
            : "scrolled to \"\(selectorText)\""
    }

    /// `timing` は探索の段階ごとの積算(木の読み・ジェスチャ・待ち)。遅い探索の時間がどこへ行ったかを言う
    /// (実測: 目的の語が無い探索が 3 スワイプで 15.9 秒・6 スワイプで 38 秒かかり、内訳が読めなかった)
    /// `slowDrags` = スワイプに数えないフリング無しのドラッグ(逆走査・見切れ回復。1本 最大3秒)。分けて言わないと
    /// その時間がスワイプに帰属して読まれる(実測: 実機 Android の「2 swipe(s)」の探索が逆走査7本で 25 秒)。
    /// 既定値を置かない(新しい呼び手の渡し忘れをコンパイルで止める)
    static func scrollTimingNote(totalMs: Int, swipes: Int?, slowDrags: Int?, rescueMs: Int?,
                                 timing: StepTiming?, reverseSweep: ReverseSweepSpent?) -> String {
        guard totalMs >= scrollTimingNoteThresholdMs || rescueMs != nil else { return "" }
        var parts: [String] = []
        if let swipes {
            let drags = slowDrags.map { $0 > 0 ? " + \($0) slow no-fling drag(s)" : "" } ?? ""
            parts.append("\(swipes) swipe(s)\(drags)")
        }
        // 逆走査は総計の内数。順方向と分けて言う(ドラッグの本数だけでは、どちらに時間を使ったか読めない)
        if let reverseSweep {
            parts.append("of this, sweeping back the opposite way took \(Self.elapsedText(milliseconds: Double(reverseSweep.ms)))"
                + " (\(reverseSweep.drags) of the slow drags)")
        }
        if let timing {
            let phases = [("reading the tree", timing.snapshotMs), ("gestures", timing.actionMs), ("waiting", timing.waitMs)]
                .compactMap { name, ms in ms.flatMap { $0 > 0 ? "\(name) \(Self.elapsedText(milliseconds: Double($0)))" : nil } }
            if !phases.isEmpty { parts.append(phases.joined(separator: ", ")) }
        }
        if let rescueMs {
            parts.append("sheet-expand rescue +\(Self.elapsedText(milliseconds: Double(rescueMs)))")
        }
        let detail = parts.isEmpty ? "" : " (\(parts.joined(separator: "; ")))"
        return "note: search took \(Self.elapsedText(milliseconds: Double(totalMs)))\(detail).\n"
    }

    /// ft_batch の手の所要のうち、逆走査とそれ以外(探索・見つけた後の操作)の内訳。逆走査が走らなければ空
    static func batchSweepTimeNote(totalMs: Int, _ sweep: ReverseSweepSpent?) -> String {
        guard let sweep else { return "" }
        return " = \(Self.elapsedText(milliseconds: Double(sweep.ms))) sweeping back the opposite way"
            + " + \(Self.elapsedText(milliseconds: Double(max(0, totalMs - sweep.ms)))) everything else"
    }

    /// Android の通知シェード等が入力フォーカスを持つか。**読めなければ `.notAnswerable`**(`shadeHoldsInputFocus` は
    /// 読めないとき false を返すので、false を「持たない」とは言えない)。dumpsys は同期の子プロセスなので
    /// 協調スレッドプールを塞がないよう別キューで撃つ
    static func shadeProbe(_ android: AndroidDriver) async -> Probe<Bool> {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: android.shadeHoldsInputFocus() ? .value(true) : .notAnswerable)
            }
        }
    }

    /// ft_status の " / foreground: …" の文言(判定は `ForegroundState.judge`)。判定できない(unknown)は空 =
    /// 嘘を足さない。セッションが起動したアプリと違うとき(`session != launched`)は、付け替わった事実を言う
    static func statusForegroundText(_ verdict: ForegroundVerdict, launched: String?, session: String?) -> String {
        let reattached = launched != nil && session != nil && launched != session
        switch verdict {
        case .inFront:
            return " / foreground: yes"
        case .home:
            if reattached, let launched {
                return " / foreground: no (the session now points at SpringBoard, not \(launched), the app this session"
                    + " launched — ft_launch \(launched) to come back)"
            }
            // SpringBoard は常に動いているので appstate は「前面」と答える —— アプリを開いた後でも。iOS は別アプリの前面を知る手段が無い
            // ので yes と断定せず、アプリを開いたなら向け直しが要ると言う
            return " / foreground: unknown (the session is SpringBoard — if you opened an app from the home screen,"
                + " ft_launch its bundleId with resume: true to drive it)"
        case .locked:
            return " / foreground: no (the lock screen or always-on display is up\(launched.map { " over \($0)" } ?? "") —"
                + " unlock the device, then ft_launch the bundleId with resume: true if the app is not back)"
        case .covered(let surface):
            switch surface {
            case .shade:
                return " / foreground: no (the notification shade or quick settings is drawn over\(launched.map { " \($0)" } ?? " the app") —"
                    + " the app is usually still running underneath, not crashed; ft_navigate back closes the shade and keeps the app's state)"
            case .coverSheet:
                // iOS(XCUITest ブリッジだけが答える): ロック中・通知センターが降りている間は、アプリは前面のまま木に答えるか、
                // `/appstate` が false を返す。どちらも「別のアプリかホーム画面」とは言えない
                return " / foreground: no (the lock screen or the notification centre is drawn over the app —"
                    + " unlock the device or dismiss it, then ft_launch the bundleId with resume: true if the app is not back)"
            default:
                return " / foreground: no (\(coveringSurfaceName(surface)) is drawn over the app —"
                    + " dismiss it, then ft_launch the bundleId with resume: true if the app is not back)"
            }
        case .dialog(let package):
            let over = launched.map { " over \($0)" } ?? ""
            return " / foreground: no (\(package) — system UI (a permission dialog, the notification shade, quick settings"
                + " or the lock screen) is drawn\(over); the app is usually still running underneath, not crashed;"
                + " ft_snapshot says which one it is, ft_navigate back closes a shade and keeps the app's state)"
        case .otherApp(let name?):
            if reattached, let launched {
                return " / foreground: no (the session now points at \(name), not \(launched), the app this session"
                    + " launched — \(launched) may have crashed or been left; ft_snapshot says which, ft_launch \(launched) to come back)"
            }
            return " / foreground: no (\(name) is in front — ft_launch to come back)"
        case .otherApp(nil):
            return " / foreground: no (\(notInFrontCauses) — ft_launch to come back)"
        case .processGone:
            return " / foreground: no (\(launched ?? "the app") has no process any more: it may have crashed;"
                + " ft_launch to start it again)"
        case .toolStopped(let by):
            return " / foreground: no (\(launched ?? "the app") is not running because \(by) stopped it (not a crash);"
                + " ft_launch to start it again)"
        case .unknown:
            return ""
        }
    }

    /// FM が死んでいるなら status に出す。**生きているときは黙る** —— 毎回「FM: alive」と
    /// 言っても次の一手が変わらないのに、行だけが増える(注記は黙る側に倒す)。
    ///
    /// 台帳が古ければ実呼び出しで取り直すが、**誰かが FM を使っている間は撃たない**
    /// (FMLivenessProbe.refresh の門)ので、ft_status が FM の枠を奪って run を遅らせることはない。
    /// ここで出さないと、エージェントは「occlusion-guard が効いていない画面」を
    /// **健全な画面と同じ形で受け取る**(FM の失敗は screenLooksLike では素通り・occlusion-guard では OCR だけの判定になる)
    /// **台帳を読むだけ**(FM を呼ばない)。ft_status は接続の状態を手早く見る口で、FM の実呼び出し(1回 1〜5 秒・
    /// 死んだ ANE では戻らない)を抱えない —— 実測: この呼び出しで ft_status が2分以上止まり、FMCallSlots も握ったままだった。
    /// 台帳はモニター(`api host-metrics --fm-probe`)と run の実呼び出しが養う。古ければ「不明」= 何も言わない。
    /// 確かめたいときは ft_doctor(実呼び出しで確かめる)
    static func fmLivenessNote() async -> String {
        let reading = FMLiveness.current()
        guard let reason = reading.deadSummary(limit: 200) else { return "" }
        // text 経路を使うのはシナリオの下書きだけ(run の中では使わない)
        let disabled = reading.deadPaths == ["vision"]
            ? "screenLooksLike is silently skipped and the occlusion-guard of runs " + OCROnlyVisibility.fmFallbackGuardPhrase(ocrSupported: OCRSupport.isSupported)
            : reading.deadPaths == ["text"]
                ? "FM-based scenario drafting (draft-from-testbase) is unavailable"
                : "screenLooksLike is silently skipped and the occlusion-guard of runs " + OCROnlyVisibility.fmFallbackGuardPhrase(ocrSupported: OCRSupport.isSupported) + ", and FM-based"
                    + " scenario drafting (draft-from-testbase) is unavailable"
        return "\n⚠️ FM is dead on this machine (\(reading.deadPaths.joined(separator: " + "))):"
            + " \(disabled). \(reason)"
    }

    /// 接続中の Android 全台の状態。**1台ずつ独立に見る**(1台落ちていても他を隠さない)
    static func androidFleetStatus(_ serials: [String]) async -> String {
        var lines = ["\(serials.count) Android devices are connected."
            + " Pass serial: (or profile:) to operate one — this listing is status-only."]
        for device in AndroidSerialResolver.describe(serials: serials) {
            let line: String
            // 一覧は読むだけ: 動いていないブリッジを起動しない(statusIfBridgeRunning の doc)
            if let driver = try? AndroidDriver(serial: device.serial),
               let status = await driver.statusIfBridgeRunning() {
                let session = status.sessionBundleID ?? "none"
                line = "ready: \(status.ready) / \(device.label) (\(status.osVersion))"
                    + " / session: \(session)"
            } else {
                line = "bridge not running / \(device.label) (adb responds; the bridge starts on the"
                    + " first operation against this serial)"
            }
            lines.append("  serial \(device.serial): \(line)")
        }
        return lines.joined(separator: "\n")
    }

    /// 探索が止まった画面で「実際に引けるもの」を列挙する。id とラベルが両方あれば
    /// 両方出す(id だけだと、同じ id を複数のラベルが共有する画面で見分けが付かない)。
    /// **多すぎると読めない**ので上限を切る(足りなければ ft_snapshot を撮ればよい)
    /// **飾りの葉を後回しにする**(監査)。実測(Apple マップ・経路詳細で探索が
    /// 止まった回)では、この一覧の 20 枠が地図ピン(`#VKPointFeature "セブン‐イレブン"` 等)で
    /// 埋まり、探していたリストの行が1つも出なかった —— 読み手にとって情報量ゼロの 20 語。
    /// **落とすのではなく順序を落とす**: 枠が余れば出す(地図の POI を探している
    /// 回もあるので、消してしまうと逆の実害が出る)。判定は bulk fold・曖昧ラベル注記と同じ
    /// `SnapshotRenderer.isDecorativeLeaf`(2つ目の「飾りか」を作らない)
    static func actionableFirst(_ elements: [ElementInfo],
                                in snapshot: SnapshotResponse) -> [ElementInfo] {
        var actionable: [ElementInfo] = []
        var decorative: [ElementInfo] = []
        for e in elements {
            if SnapshotRenderer.isDecorativeLeaf(e, in: snapshot.elements) {
                decorative.append(e)
            } else {
                actionable.append(e)
            }
        }
        return actionable + decorative
    }

    static func visibleLabelsHint(_ snapshot: SnapshotResponse) -> String {
        var seen = Set<String>()
        var shown: [String] = []
        for e in Self.actionableFirst(snapshot.elements, in: snapshot) {
            // **ゼロ幅文字を落としてから出す**: ここから写したラベルは**見た目が正しいのに
            // 完全一致しない**(実測。Google マップの発車案内で U+200B が21個
            // 漏れていた。木の描画側は除去済みで、ヒストだけ素通しだった)
            let cleaned = e.label.map(SnapshotRenderer.displayText)
            let id = (e.identifier?.isEmpty == false) ? "#\(e.identifier!)" : nil
            let label = (cleaned?.isEmpty == false) ? "\"\(cleaned!)\"" : nil
            let name = [id, label].compactMap { $0 }.joined(separator: " ")
            guard !name.isEmpty, seen.insert(name).inserted else { continue }
            shown.append(name)
            if shown.count >= 20 { break }
        }
        guard !shown.isEmpty else { return "Nothing selectable is on screen." }
        let more = snapshot.elements.count > shown.count ? " …" : ""
        return "On screen where the search stopped: \(shown.joined(separator: " "))\(more)."
    }

    /// スクロール容器の**完全に外**に報告されている要素(ghost)を先頭で名指しする。
    ///
    /// 一覧そのものからは見分けが付かない —— ghost はフルフレームで並ぶので、
    /// 「画面に見えている行」と同じ形で出る(Compose iOS は容器の外の行も木に残す)。
    /// `waitFor` も素の存在しか見ないので、ghost だけで条件が満たされることがある。
    /// **叩けば RefGuard が止める**が、そこまで行かずに気付けるほうが往復が減る
    static func ghostRefs(_ snapshot: SnapshotResponse) -> [Int] {
        SnapshotGhostFlags.ghostRefs(snapshot)
    }

    /// 残像の行に付ける印。**先頭の注記だけでは足りない**(外部フィードバック):
    /// エージェントは一覧の行から ref をコピーするので、その行自体に出ていないと届かない。
    ///
    /// 積み重なり(`stackedRefs`)にも同じ印を付ける —— 利用者から見ると原因は同じ
    /// 「スクロールの残骸がそこに描かれていない」で、対処(`ft_scroll_to` で出してから撮り直す)
    /// も同じ。**印を2種類に割らない**(見分けても打ち手が変わらないものを増やさない)
    static let leftoverMark = SnapshotGhostFlags.leftoverMark
    /// 単に画面の外に居るだけの行。**危険度が違うので印を割る**。
    /// 上の `ghostFlags` の設計方針は「打ち手が変わらないものは割らない」だが、ここは
    /// **打ち手ではなく危険度**が違う —— leftover は「撃つと別の物に当たる」(沈黙した誤操作)、
    /// offscreen は「今そこに無い」だけ。実測(Apple マップの経路詳細)では、シートを広げた後に
    /// `y=-59` の行まで「別の物に当たるかも」と警告され、本物の leftover と同じ重さで並んでいた
    static let offscreenMark = SnapshotGhostFlags.offscreenMark

    /// **実計算の回数**(観測用。production の分岐には使わない)。`SnapshotAnnotationCache` 側の
    /// カウンタと違い、**キャッシュを迂回した呼び出しも数える** —— あちらだけを数えると、
    /// 「cache を渡し忘れた呼び出しが1つある」形をテストが素通しする(実際に変異2件が生き延びた)。
    /// 読むテストは直前に 0 を入れて直後に読む: `swift test --parallel` はテストごとに
    /// プロセスを分け、直列実行なら順に走るので、どちらでも他のテストと混ざらない
    static var ghostFlagsComputations: Int {
        get { ghostFlagsComputationsStore.withLock { $0 } }
        set { ghostFlagsComputationsStore.withLock { $0 = newValue } }
    }
    private static let ghostFlagsComputationsStore = Mutex(0)

    static func ghostFlags(_ snapshot: SnapshotResponse) -> [Int: String] {
        ghostFlagsComputationsStore.withLock { $0 += 1 }
        return SnapshotGhostFlags.flags(snapshot)
    }

    /// offscreen 行がどちら側にはみ出しているか(ft_scroll_to の direction 選び用)。
    /// **はみ出し量が大きい軸を主方向にする** —— 斜めにはみ出す要素も1方向へ丸める
    /// (「7px 下 + 400px 右」のような行を両方の見出しへ重複させない)。
    /// `rawValue` はそのまま注記の見出し語、`scrollDirection` は ft_scroll_to の `direction:` の語彙
    /// (指の向きではなく「読み進める内容方向」— below な行は下方向へ読み進めると出てくる = down)
    enum OffscreenDirection: String, CaseIterable {
        case below, above
        case right = "to the right"
        case left = "to the left"

        var scrollDirection: String {
            switch self {
            case .below: return "down"
            case .above: return "up"
            case .right: return "right"
            case .left: return "left"
            }
        }
    }

    /// 実測(Apple マップの経路候補・横ページャ): 第2候補は x=401(画面幅402 の右隣ページ)に居て、
    /// 一度も表示していないのに旧文言「scrolled past」は不正確だった。
    /// 中心がどちらの縁をどれだけ超えているかを4方向とも計算し、いちばん超過が大きい方を返す
    static func offscreenDirection(of element: ElementInfo, screen: FTRect) -> OffscreenDirection {
        let cx = element.frame.centerX, cy = element.frame.centerY
        let overflows: [(OffscreenDirection, Double)] = [
            (.below, cy - (screen.y + screen.height)),
            (.above, screen.y - cy),
            (.right, cx - (screen.x + screen.width)),
            (.left, screen.x - cx),
        ]
        // 全方向が非正(=画面内)になることは呼び出し元の条件(offscreenMark 済み)上ないが、
        // 万一そろっても below を既定にして必ず1方向を返す
        return overflows.max { $0.1 < $1.1 }?.0 ?? .below
    }

    /// **collapsingBulk は render() と揃える**: 畳まれる ref をここでも個別に
    /// 列挙すると、地図 POI のような大量群で出力の半分がこの注記に化ける。
    /// どの ref が畳まれるかは `SnapshotRenderer.foldedGroups` — render 本体と同じ関数 — で決める
    /// 残像の行の対処文。**ft_scroll_to の応答では「先に ft_scroll_to で出せ」と言わない**(探索の結果に対して循環する = 計測で指摘)
    static func leftoverRemedy(afterScrollSearch: Bool) -> String {
        afterScrollSearch
            ? " They are rows the search scrolled past; if you need one, verify it with ft_screenshot before tapping"
            : " Bring them into view with ft_scroll_to first, or verify with ft_screenshot"
    }

    static func ghostNote(_ snapshot: SnapshotResponse, collapsingBulk: Bool = true,
                          afterScrollSearch: Bool = false,
                          cache: SnapshotAnnotationCache? = nil) -> String {
        let flagged = cache?.ghostFlags(snapshot) ?? ghostFlags(snapshot)
        let folded = cache?.foldedGroups(snapshot, flagging: flagged, collapsingBulk: collapsingBulk)
            ?? SnapshotRenderer.foldedGroups(snapshot, flagging: flagged,
                                             collapsingBulk: collapsingBulk)
        let leftovers = snapshot.elements.filter { flagged[$0.ref] == leftoverMark }
        let offscreens = snapshot.elements.filter { flagged[$0.ref] == offscreenMark }
        var note = ""
        if !leftovers.isEmpty {
            note += "note: the \(leftoverMark) rows below are not drawn where their frames say"
                + " (outside their scroll container, or clamped onto another row's frame),"
                + " so tapping them may hit something else:"
                + " \(listRefs(leftovers, folded: folded, in: snapshot.elements))."
                + leftoverRemedy(afterScrollSearch: afterScrollSearch) + "\n"
        }
        if !offscreens.isEmpty {
            let byDirection = Dictionary(grouping: offscreens) {
                Self.offscreenDirection(of: $0, screen: snapshot.screen)
            }
            var groups: [String] = []
            var directions: [String] = []
            for direction in OffscreenDirection.allCases {
                guard let elements = byDirection[direction], !elements.isEmpty else { continue }
                groups.append("\(direction.rawValue):"
                    + " \(listRefs(elements, folded: folded, in: snapshot.elements))")
                directions.append(direction.scrollDirection)
            }
            note += "note: the \(offscreenMark) rows below are off the screen, so they are listed"
                + " but not visible — \(groups.joined(separator: " / "))."
                + " Reach them with ft_scroll_to (direction: \(directions.joined(separator: " / ")))"
                + " before using them"
                + Self.pageIndicatorHint(byDirection: byDirection, snapshot: snapshot) + "\n"
        }
        return note
    }

    /// 横ページャ(`pageIndicator`)が居るときだけ、左右の offscreen 行への言い換えを添える
    /// (実測: Apple マップの経路候補・横ページャで、右隣ページの行が「消えた」ように見えた)。
    /// 縦方向(below/above)だけの offscreen では出さない —— 縦スクロールは既に案内済みで、
    /// pageIndicator の有無とは無関係
    private static func pageIndicatorHint(byDirection: [OffscreenDirection: [ElementInfo]],
                                          snapshot: SnapshotResponse) -> String {
        let horizontal = [OffscreenDirection.right, .left]
            .filter { byDirection[$0]?.isEmpty == false }
        guard !horizontal.isEmpty,
              let pager = snapshot.elements.first(where: { $0.type == "pageIndicator" })
        else { return "" }
        let quoted = (pager.value ?? pager.label).map { " \"\(SnapshotRenderer.displayText($0))\"" } ?? ""
        let dirs = horizontal.map(\.scrollDirection).joined(separator: "/")
        let rows = horizontal.flatMap { byDirection[$0] ?? [] }
        return " A horizontal pager\(quoted) is on screen — it renders one page at a time, so the"
            + " \(dirs) rows above are likely just on another page; ft_scroll_to"
            + " (direction: \(dirs)) should reach them."
            + Self.pagerScrollFrameHint(for: rows, in: snapshot)
    }

    /// **特定できたときだけ**足す一文。実測(Apple マップの経路候補・横ページャ): 上の案内どおり
    /// scrollFrame: 無しで撃つと 24.6 秒かけて1ページも動かず、既定の全画面スワイプに落ちて
    /// 地図そのものがパンされた。scrollFrame: に容器を渡すと 3.1 秒で届いた。
    /// 容器は offscreen 行の scrollable な祖先(`TapTargetGeometry.ancestors`)から採る ——
    /// 祖先が1つに決まらない/scrollable な祖先が無い木では黙る(嘘の助言を出さない)
    private static func pagerScrollFrameHint(for rows: [ElementInfo],
                                             in snapshot: SnapshotResponse) -> String {
        var scrollers = Set<Int>()
        for row in rows {
            if let scroller = TapTargetGeometry.ancestors(of: row, in: snapshot.elements)
                .first(where: { $0.scrollable == true }) {
                scrollers.insert(scroller.ref)
            }
        }
        guard scrollers.count == 1, let ref = scrollers.first,
              let container = snapshot.elements.first(where: { $0.ref == ref })
        else { return "" }
        // **id が画面で一意なら #id、でなければ ref**(uniqueScopeID と同じ数え方を使い回す)。
        // 実測: この容器とページャ自身が同じ id を名乗っており(×2)、#id では指せなかった
        let id = container.identifier.flatMap { $0.isEmpty ? nil : $0 }
        let pass = (id.map { Self.idCounts(in: snapshot)[$0] == 1 } ?? false)
            ? "scrollFrame: #\(id!)"
            : "scrollFrame: \(ref) (its ft_snapshot ref — #id here is not unique)"
        return " Pass \(pass) to ft_scroll_to — without it, the default full-screen swipe may pan"
            + " something else (like the map behind it) instead of the pager."
    }

    /// 同じ印の付いた行のうち**最外のものだけ**を残す(実アプリ監査)。
    /// 実測(Apple マップの経路詳細)では leftover 8 件のうち 7 件が先頭行の子孫で、
    /// **1つのはみ出しを 8 回読ませて**いた。子孫を撃つときは祖先も必ず同じ状態なので、
    /// 最外だけ名指しても安全上の情報は減らない(行そのものに付く ⚠️ 印は全行に出る)。
    /// 返り値の第2要素は落とした件数 —— **黙って消さない**(件数は注記に出す)
    static func outermost(_ elements: [ElementInfo],
                          in all: [ElementInfo]) -> (outer: [ElementInfo], dropped: Int) {
        let refs = Set(elements.map(\.ref))
        let outer = elements.filter { e in
            !TapTargetGeometry.ancestors(of: e, in: all).contains { refs.contains($0.ref) }
        }
        return (outer, elements.count - outer.count)
    }

    /// 注記に並べる ref の列挙。**8件で打ち切る**(全部出すと注記だけで木より長くなる)。
    /// **畳まれた ref は個別に出さず、件数だけ言う**(render 側で ×M の1行に既に畳まれているので、
    /// ここでも列挙すると二重に情報過多になる)
    private static func listRefs(_ elements: [ElementInfo], folded: [String: Set<Int>],
                                 in all: [ElementInfo]) -> String {
        let (outer, descendants) = outermost(elements, in: all)
        let visible = outer.filter { e in
            guard let id = e.identifier else { return true }
            return !(folded[id]?.contains(e.ref) ?? false)
        }
        var parts: [String] = []
        if !visible.isEmpty {
            let listed = visible.prefix(8).map { "[\($0.ref)] \(RefGuard.describe($0))" }
                .joined(separator: " ")
            parts.append(listed + (visible.count > 8 ? " (+\(visible.count - 8) more)" : ""))
        }
        if descendants > 0 {
            parts.append("(+\(descendants) descendant row(s) of these, same flag)")
        }
        var byID: [String: Int] = [:]
        var order: [String] = []
        // **畳みの集計も outer で数える**: descendants に数えた行をここでも数えると、
        // 同じ1行が「子孫」と「畳まれた」の両方に乗って合計が実際の件数を超える
        for e in outer {
            guard let id = e.identifier, let group = folded[id], group.contains(e.ref) else { continue }
            if byID[id] == nil { order.append(id) }
            byID[id, default: 0] += 1
        }
        parts.append(contentsOf: order.map {
            "(+\(byID[$0]!) folded into the ×\(folded[$0]!.count) id=\($0) line below)"
        })
        return parts.joined(separator: " ")
    }

    /// 木の中に**同じ連続領域が2回**現れる形の注記(
    /// jma.go.jp を横スクロールした後の iOS Safari で実測)。横スクロールで前後のコピーが
    /// 両方残ると、片方は既にスクロールで動いた実座標を持たないまま木に残る = 読み手が
    /// コピーした ref が古い側かもしれない。
    ///
    /// **判定は `FTCore.DuplicateRegion` が唯一の定義元**(閾値・y/x 制約・誤検知の witness・
    /// アルゴリズムの根拠はそちら。DSL のタップも同じ判定を `StepNote.staleDuplicateRegion`
    /// として運ぶ)。ここが持つのは文言だけ
    /// **2回目からは短縮する**(`abbreviated`)。同じ画面を読み直すたびに同じ長文と「ft_screenshot で確かめよ」が
    /// 出ていた(実測: Apple マップの乗車案内の横スクロールで毎回)。どの ref が対かは毎回言う(ref は読みごとに変わる)
    static func duplicateRegionNote(_ snapshot: SnapshotResponse, abbreviated: Bool = false) -> String {
        guard let match = DuplicateRegion.find(in: snapshot.elements) else { return "" }
        if abbreviated {
            return "note: the same \(match.length) elements are listed twice ([\(match.firstRef)] and"
                + " [\(match.secondRef)]) — refs from one copy may be stale (see the earlier note).\n"
        }
        return "note: the tree appears to list the same \(match.length) elements twice — starting at"
            + " [\(match.firstRef)] and again at [\(match.secondRef)] (same type/label/value, same row,"
            + " shifted x). This happens when a scrollable region moved (e.g. a"
            + " horizontally-scrolled table) but the tree still reports the previous rows"
            + " alongside the new ones — refs from one copy may be stale. Check ft_screenshot to"
            + " see which copy is actually on screen.\n"
    }

    static func lineNote(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "" : "note: \(trimmed)\n"
    }

    /// スクロールできる容器の実名の列挙だけ(理由の断定はしない。呼び出し側の文に添える)
    static func scrollAlternativesHint(_ snapshot: SnapshotResponse) -> String {
        let candidates = ScrollFrameCandidates.candidates(in: snapshot)
        let real = candidates.compactMap(\.selector).prefix(4).joined(separator: " ")
        if !real.isEmpty { return " Scrollable areas here: \(real)." }
        // 申告はあるが id もラベルも無く名指しできないだけ —— 「申告する要素が無い」と言うと事実と逆になる
        // (ref は scrollFrame へそのまま渡せる。MCPServer.scrollTo が整数を frame へ解決する)
        if !candidates.isEmpty {
            let refs = candidates.prefix(4).map { "[\($0.ref)]" }.joined(separator: " ")
            return " This screen has scrollable areas but none has an id or label to name it —"
                + " pass an ft_snapshot ref as scrollFrame instead: \(refs)."
        }
        return " No element on this screen declares itself scrollable."
    }

    /// `isAndroid`: 「in-app ブリッジだけが Compose/Flutter の申告を見られる」は iOS の話
    /// (in-app vs XCUITest ブリッジの差)。Android にブリッジの選択肢は無いので、そのまま出すと
    /// 存在しない切り替え先を示唆する
    /// `swipes`: 探索が送った払いの本数(`StepOutcome.scrollSwipes`。遅いドラッグは数えない = 全画面の払いではなく、関所はドラッグの後にも断る)。
    /// 送れる容器の無い木で 0 本なら、その案内(全画面を払った・横の行は ft_drag・scrollFrame: に渡せる)を出さない(前面のダイアログの関所が
    /// 払わずに断った回に、断りの「no scroll was sent」と矛盾し、一覧の無いダイアログに scrollFrame: を勧めた = r2 探索で観測)。
    /// 容器がある木の候補(`ScrollFrameCandidates`)は 0 本でも出す —— Android の木は操作を受ける窓だけから作る(`getRootInActiveWindow`)ので、
    /// 前面のダイアログの回の候補はダイアログの中の一覧だけ(関所が「一覧の1つを scrollFrame: で名指せ」と断る回に名前を挙げる唯一の口。
    /// E2EX-Android の AlertDialog の木で裏の画面の要素が消えることを観測)。nil(途中でドライバが投げた)は払ったかもしれないので従来どおり出す
    static func scrollAreaHint(_ snapshot: SnapshotResponse, args: [String: Any],
                               isAndroid: Bool, swipes: Int?) -> String {
        // **渡した scrollFrame が複数に当たっているなら、それを先に言う**。`matchDetailed` は
        // 添字が無ければ `matches[0]` を黙って採るので、同名の容器が並ぶ画面では
        // preorder 先頭(たいてい横カルーセル)を掴んだまま「見つからない」で終わる。
        // 実測(Google マップ Android): `#recycler_view` は1画面に4つあり、
        // 注記どおり渡すと高さ126pxのチップ行が選ばれて結果リストは1pxも動かなかった。
        // **ref 指定は曖昧さが無い**(id の重複・欠落を避けるための逃げ道そのものなので、
        // 「他にも当たる」という注記自体が成立しない)。resolveScrollFrameArg 側で
        // 解決済みなのでここでは何も言わない
        if args["scrollFrame"] is Int { return "" }
        // **StepExecutor 側の申告は当てにしない** —— あちらの `pendingScrollFrameNote` は
        // 探索ループの条件分岐の中でしか埋まらず、空振りのまま失敗する回では nil のままになる
        if let frame = args["scrollFrame"] as? String {
            let locator = FTSelector.parse(frame).primary
            let matches = LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen) ?? []
            // **1件も当たらないなら、その事実こそ言う**: 誤字や範囲外の添字でも
            // `scrollContainer` は nil を返し、**探索そのものを打ち切る(fail-fast)**
            // (全画面スワイプへ退化させるとカードのボタン等を誤発火させる実害があった。
            // ここは fail-fast の理由文に添える候補列挙)
            if matches.isEmpty {
                // 「search was not run」とはここでは言わない —— fail-fast の理由文
                // (StepExecutor.scrollNotFoundMessage)が既に言っており、このヒントは
                // 成功時の note にも合流するので、断定すると成功メッセージで嘘になる
                return " scrollFrame \"\(frame)\" matches nothing on this screen."
                    + Self.scrollAlternativesHint(snapshot)
            }
            guard locator.index == nil, matches.count >= 2 else { return "" }
            let listed = matches.prefix(4).enumerated().map { index, element -> String in
                let f = element.frame
                return "[\(index + 1)] (\(Int(saturating: f.x)),\(Int(saturating: f.y)) \(Int(saturating: f.width))x\(Int(saturating: f.height)))"
            }.joined(separator: " ")
            let usedRef = ScrollFrameResolution.resolve(locator, in: snapshot)?.ref
            let used = matches.firstIndex { $0.ref == usedRef }.map { $0 == 0 ? "the first one" : ScrollFrameResolution.skippedFirstPhrase($0) } ?? "the first one"
            return " scrollFrame \"\(frame)\" matches \(matches.count) elements and \(used)"
                + " was used — add [n] to pick another: \(listed)."
        }
        // **スクロール容器が1つも申告されない木**では、案内が出せない理由ごと言う(
        // 監査)。XCUITest ブリッジの木には Compose/Flutter のスクロール容器が出ない。in-app を勧めない = 選べない手を示さない。黙ると「scrollFrame を渡せ」という
        // ツール説明だけが残り、渡す候補が無いことに気づけない
        if !ScrollStartCover.treeHasList(snapshot) {
            guard swipes != 0 else { return "" }
            let bridgeCaveat = isAndroid ? "" : " (the XCUITest tree does not show Compose/Flutter"
                + " scroll containers)"
            // Android の scrollable は a11y の申告(SnapshotBuilder の isScrollable)。申告の無い木で「#id の容器を scrollFrame: に渡せ」は、一覧の無い
            // ダイアログ・メニューで従えない案内になった(r4 amax F1)。申告しない自作の容器(指の操作だけで動く View)は木から見分けられないので、
            // DSL の `ScrollStartCover.treeHasList` と同じ境界で案内しない側に倒す
            guard !isAndroid else { return " No element in this tree declares itself scrollable, so the search swiped the whole screen." }
            return " No element in this tree declares itself scrollable\(bridgeCaveat), so the"
                + " search swiped the whole screen. If the target sits in a horizontal row, scroll"
                + " the row with ft_drag inside its bounds; a container that has a #id (testTag)"
                + " can still be passed as scrollFrame:."
        }
        guard let note = ScrollFrameCandidates.note(snapshot) else { return "" }
        return " " + note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 候補選定の規則(装飾葉の除外・スコア付け・編集距離)は `FTCore.SimilarLabels` が唯一の
    /// 定義元(DSL 側の `LocatorResolver.candidateHint` と共有する)。
    /// ここは MCP 応答の文言(`"note: similar labels on screen: …"`)の組み立てだけを持つ ——
    /// **この文言は既存の MCP テスト・NoteBudgetTests のバイト数ゲート対象で1文字も変えない**
    ///
    /// waitFor が空振りしたとき、画面に**近い**ラベル/id を最大3件挙げる。
    /// 実測: 経路ボタンを `waitFor "経路"` と推測したら実ラベルは「計画」で5秒空振りした。
    /// **断定しない**(「これのことでは」とは書かない) —— 似ているというだけで、
    /// 別物を待っていた可能性を否定できる材料は無い。
    /// 同じ target を label/id 両方の経路で見る(`SimilarLabels.candidates` の labelTarget/idTarget
    /// に同じ文字列を渡す) —— どちらの欄で書き間違えたかは読み手にも分からないため
    static func similarLabelsHint(_ selectorText: String, in snapshot: SnapshotResponse) -> String {
        let locator = FTSelector.parse(selectorText).primary
        // スコープの外に対象そのものが居るなら似た名前を挙げない(完全一致は挙がらず、隣の要素を勧めることになる。DSL と同じ判定)
        if let target = LocatorResolver.targetOutsideScope(locator, in: snapshot.elements) {
            let name = target.identifier.map { "#\($0)" } ?? target.label.map { "\"\($0)\"" } ?? target.type
            return " note: \(name) itself is on screen, but not inside the scope you gave."
        }
        guard let raw = locator.label ?? locator.id,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        let target = FlowMatchMode.normalizeInvisibleCharacters(raw)
        let top = SimilarLabels.candidates(labelTarget: target, idTarget: target, in: snapshot)
        guard !top.isEmpty else { return "" }
        let display = top.map { $0.field == .label ? "\"\($0.matchedText)\"" : "#\($0.matchedText)" }
        // **部分一致が1つも無いなら「似ている」と言わない**: 短い語同士は編集距離で拾うが、2文字の語は互いに必ず距離2以下で
        // 何でも当たる(計測: `*経路*` に「共有」「計画」「追加」を挙げ、根拠が分からないと指摘された。正解の「計画」は残したい)
        guard top.contains(where: { $0.strength == .strong }) else {
            return " note: no label contains it; short labels on screen: \(display.joined(separator: ", "))."
        }
        return " note: similar labels on screen: \(display.joined(separator: ", "))."
    }

    /// セレクタの**記法**が原因で外れたときだけ出す助言。無条件に「\* で囲め」と言うと
    /// 誤った助言を2形返す(Google マップで実測): 既に `*寿司*` を渡した相手に
    /// 同じ `*寿司*` を勧める / `#no_such_id` に**ラベル部分一致**の `*no_such_id*` を勧める。
    /// 判定は DSL と同じ `LocatorResolver.partialMatchHint` に委ねる(3条件そろったときだけ返る)。
    /// 切り詰めラベルの取り違えはそれとは別の形なので独立に足す
    static func notationHint(_ selectorText: String, in snapshot: SnapshotResponse) -> String {
        var parts: [String] = []
        if let hint = SnapshotRenderer.truncatedSelectorHint(selectorText, in: snapshot) {
            parts.append(hint)
        }
        let locator = FTSelector.parse(selectorText).primary
        if let hint = LocatorResolver.partialMatchHint(for: locator, in: snapshot.elements) {
            parts.append(" The element is \(hint).")
        }
        if let hint = LocatorResolver.idWrittenAsLabelHint(for: locator, in: snapshot.elements) {
            parts.append(" \(hint).")
        }
        if let hint = LocatorResolver.imageLabelHint(for: locator, in: snapshot.elements) {
            parts.append(" \(hint.prefix(1).uppercased())\(hint.dropFirst()).")
        }
        parts.append(placeholderNotationHint(selectorText, in: snapshot))
        if let hint = partialMatchFormHint(locator, in: snapshot.elements) {
            parts.append(hint)
        }
        // 「画面には出ているのに当たらない」の残りの形: **本文が複数ノードに割れている**。
        // 判定は DSL と同じ LocatorResolver.splitTextHint(素で当たるものがあれば黙る)
        if let hint = LocatorResolver.splitTextHint(for: locator, in: snapshot.elements) {
            parts.append(" \(hint.prefix(1).uppercased())\(hint.dropFirst()).")
        }
        if let written = LocatorResolver.selectorTextShownAsLabel([locator], in: snapshot.elements) {
            parts.append(" An element on the screen has the label \"\(written)\" — write text=\(written) to match it as text.")
        }
        parts.append(currencyNotationHint(locator.label ?? "", in: snapshot))
        parts.append(innerWildcardHint(selectorText))
        return parts.joined()
    }

    /// 待っている式に一致した空の欄のプレースホルダー(`||` の式では、どの候補が一致したかを文字で示す)
    private static func shownPlaceholder(_ selectorText: String, in snapshot: SnapshotResponse) -> String {
        let parsed = FTSelector.parse(selectorText)
        return LocatorResolver.shownPlaceholderField(for: [parsed.primary] + parsed.fallbacks, in: snapshot.elements)?
            .placeholder.map { "\"\($0)\"" } ?? "this text"
    }

    /// `LocatorResolver.placeholderHint` の MCP の文。無ければ空
    static func placeholderNotationHint(_ selectorText: String, in snapshot: SnapshotResponse) -> String {
        let parsed = FTSelector.parse(selectorText)
        return ([parsed.primary] + parsed.fallbacks).lazy
            .compactMap { LocatorResolver.placeholderHint(for: $0, in: snapshot.elements) }.first
            .map { " \($0.prefix(1).uppercased())\($0.dropFirst())." } ?? ""
    }

    /// 文字の**途中**に置いた `*` は文字どおりに比べる(ワイルドカードは先頭と末尾だけ)ことを言う一言。
    /// 実測(地図の時刻を待つ計測で3回): `waitFor "19:*–*"` が画面の `19:02 – 20:03` に当たらず、上限まで待ってから外れた。
    /// 先頭が `=`(文字どおりと明示した書き方)の節は言わない
    static func innerWildcardHint(_ selectorText: String) -> String {
        let clauses = selectorText.components(separatedBy: "||").map { $0.trimmingCharacters(in: .whitespaces) }
        let parsed = FTSelector.parse(selectorText)
        let literalStars = zip(clauses, [parsed.primary] + parsed.fallbacks).contains { clause, locator in
            // 正規表現(`textMatches=`)の `*` は文字ではない(案内した書き方をここで断ると同じ断りを繰り返す)
            !clause.hasPrefix("=") && locator.labelMatch != .matches && (locator.label ?? "").contains("*")
        }
        guard literalStars else { return "" }
        return " Note: a * in the middle of the text is matched literally — only a leading or trailing * is a wildcard"
            + " (*text, text*, *text*), so a pattern like \"a*b*\" never matches \"a…b\". "
            + innerWildcardRemedy(selectorText) + "."
    }

    /// 途中の `*` をそのまま貼れる書き方へ直した案内。正規表現の節(`textMatches=`)に写せなければ断片で待てと言う
    static func innerWildcardRemedy(_ selectorText: String) -> String {
        if let written = innerWildcardAsRegex(selectorText) { return "Write \"\(written)\" instead" }
        return "Wait for one fragment instead (for example *a* or b*)"
    }

    /// 途中に `*` があるラベルの節を同じ意味の `textMatches=` へ写す(ほかの節はそのまま)。`textMatches=` は部分一致なので、
    /// 端に `*` の無い側だけ `^` / `$` で留める。**読み直して同じ正規表現に戻るときだけ**返す(貼っても当たらない形を示さない)
    static func innerWildcardAsRegex(_ selectorText: String) -> String? {
        let clauses = selectorText.components(separatedBy: "||").map { $0.trimmingCharacters(in: .whitespaces) }
        var written: [String] = []
        for clause in clauses {
            let parsedClause = FTSelector.parse(clause)
            let locator = parsedClause.primary
            // `(a|b)` は代替へ展開される = 1つの正規表現には写せない(写すと代替が消える)
            guard parsedClause.fallbacks.isEmpty else { return nil }
            guard !clause.hasPrefix("="), let label = locator.label, label.contains("*"), locator.labelMatch != .matches else {
                written.append(clause)
                continue
            }
            let mode = locator.labelMatch ?? .exact
            var only = FlowLocator()
            only.label = label
            only.labelMatch = locator.labelMatch
            guard locator == only else { return nil }
            let body = label.components(separatedBy: "*").filter { !$0.isEmpty }
                .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: ".*")
            guard !body.isEmpty else { return nil }
            // 両端の空白はセレクタの読み取りが落とすので、先に落とした形で示す(`19:* – *` → `^19:.* –`)
            let pattern = ((mode == .exact || mode == .startsWith ? "^" : "") + body
                + (mode == .exact || mode == .endsWith ? "$" : "")).trimmingCharacters(in: .whitespaces)
            let rewritten = "textMatches=\(pattern)"
            let reread = FTSelector.parse(rewritten)
            guard reread.fallbacks.isEmpty, reread.primary.label == pattern, reread.primary.labelMatch == .matches else { return nil }
            written.append(rewritten)
        }
        let joined = written.joined(separator: "||")
        guard FTSelector.parse(joined).fallbacks.count == clauses.count - 1 else { return nil }
        return joined
    }

    /// **文字の途中に `*` がある waitFor は撃つ前に断る**(外れた後の `innerWildcardHint` では遅い)。
    /// 実測(Google マップの計測3周すべて): `19:* – *` / `*19:0*–*` が毎回 10 秒待ってから外れていた。
    /// 画面に `*` を含む文字を待つ書き方(`=` で始める)は断らない
    static func innerWildcardWaitForRefusal(_ waitFor: String) -> String? {
        guard !innerWildcardHint(waitFor).isEmpty else { return nil }
        return "waitFor \"\(waitFor)\" was refused before anything was sent: a * in the middle of the text is matched"
            + " literally — only a leading or trailing * is a wildcard (*text, text*, *text*) — so it would wait out"
            + " waitSeconds without matching. \(innerWildcardRemedy(waitFor)), or start the"
            + " selector with = to match a literal *."
    }

    /// 金額の表記が待った語と違うときの一言(`*円*` で待ったのに画面は `¥715`、またはその逆)。
    /// 実測(地図の運賃調べ・計測4回で計7回): waitFor `*円*` が外れ、画面は `¥715 IC料金` / `￥1020` だった。
    /// 同じ金額の書き方の違いだけを言う(何の金額かは言わない = 画面の意味は読み手が決める)
    /// "\u{5186}" = 円(CLI の文字列は英語だけ = CLIEnglishStringsScanTests。これは画面の文字と照合する記号の表で表示ではない)
    static let currencyMarks = ["\u{5186}", "¥", "￥"]

    static func currencyNotationHint(_ selectorLabel: String, in snapshot: SnapshotResponse) -> String {
        guard let asked = currencyMarks.first(where: { selectorLabel.contains($0) }) else { return "" }
        let others = currencyMarks.filter { $0 != asked }
        let examples = snapshot.elements.compactMap { $0.label.map(SnapshotRenderer.displayText) }
            .filter { label in others.contains { label.contains($0) } && label.contains(where: \.isNumber) }
        guard let first = examples.first else { return "" }
        let shown = Array(Set(examples)).sorted().prefix(2).map { "\"\($0.prefix(30))\"" }.joined(separator: ", ")
        let mark = others.first { first.contains($0) } ?? others[0]
        return " note: amounts on this screen are written with \"\(mark)\", not \"\(asked)\" (e.g. \(shown))"
            // **「この画面では」と限る**: 同じアプリでも画面ごとに表記が違う(計測: 運転の画面は「￥1350」、次の交通機関の画面は
            // 「720円」。「*￥* で待て」を次の画面にも持ち越して外した)
            + " — on this screen, wait for *\(mark)* instead; other screens of the same app may use \"\(asked)\"."
    }

    /// 逆向きの content direction(注記で「戻れ」と言うときの語彙)。
    /// `FTScrollDirection.swipe` と値は同じになるが**意味が違う**(あちらは指の向き)ので別に持つ
    static func reversedDirection(_ direction: FTScrollDirection) -> String {
        switch direction {
        case .down: return "up"
        case .up: return "down"
        case .right: return "left"
        case .left: return "right"
        }
    }

    /// 探索が空振りしたときの記法ヒント。**最終木で出なければ探索を始めた木で見る**。
    ///
    /// `notationHint` は渡された1枚の木しか見ないので、部分一致の相手が探索のスワイプで
    /// 画面外へ流れると**ヒントごと黙る** —— 読み手は「`*X*` と書け」を受け取れないまま同じ式で
    /// 撃ち直す。さらに、開始時の木からしか出せなかったということは**その要素はもう後ろにある**
    /// ので、勧めた `*X*` をそのまま同じ向きで撃っても届かない(実害: apple.com で `Shop` が
    /// 8スワイプ空振り → 勧められた `*Shop*` も同じ結果)。
    /// **両方の木から出せた回は「探索前から分かっていた」と帰属させる**(下の分岐の理由)。
    /// `backDirection` は探索方向の逆(呼び手が渡す)
    static func scrollNotationHint(_ selectorText: String, after: SnapshotResponse,
                                   beforeScroll: SnapshotResponse?,
                                   backDirection: String) -> String {
        let fromFinal = notationHint(selectorText, in: after)
        let fromStart = beforeScroll.map { notationHint(selectorText, in: $0) } ?? ""
        if !fromFinal.isEmpty {
            // **待たされた理由を帰属させる**(追加フィードバック): 開始画面から
            // 同じ答えが出せた回は、スワイプの秒数を丸ごと捨てている。**時間は縮まない**
            // (MCP は1応答なので「これから探します」を先に届ける口が無い)が、
            // 黙っていると「完全一致は即成功・部分一致だけは 24 秒かけて失敗」という
            // 非対称が原因不明のまま残り、同じ書き方を繰り返すことになる
            return fromStart.isEmpty ? fromFinal
                : fromFinal + " This was already true on the screen where the search started,"
                    + " so the swipes could not have helped — when a plain label is not on the"
                    + " current screen, check it for a partial match before scrolling."
        }
        guard !fromStart.isEmpty else { return "" }
        return fromStart + " That was on the screen where this search STARTED — the search has"
            + " since scrolled past it, so re-running with direction: \(backDirection) (or going"
            + " back to that screen first) is what actually reaches it."
    }

    /// **記法の形違い**による部分一致の空振り。実測: `*武蔵野線`(endsWith)を渡して
    /// 7スクロール空振りした(正解は `*武蔵野線*`)。LocatorResolver.partialMatchHint は
    /// 「素の完全一致指定が部分一致なら在る」しか見ないので、**既に endsWith/startsWith を
    /// 指定した相手が別の部分一致形でなら当たる**ケースはここで別に見る。
    /// **既に contains 形(`*x*`)を渡している相手には出ない**(mode が endsWith/startsWith
    /// でなければ何もしないので、誤って同じ助言を繰り返すことはない)
    static func partialMatchFormHint(_ locator: FlowLocator, in elements: [ElementInfo]) -> String? {
        if let label = locator.label, !label.isEmpty, let mode = locator.labelMatch,
           mode == .endsWith || mode == .startsWith,
           !elements.contains(where: { mode.matches($0.label, label) }),
           elements.contains(where: { FlowMatchMode.contains.matches($0.label, label) }) {
            return partialMatchFormText(mode: mode,
                                        typed: mode == .endsWith ? "*\(label)" : "\(label)*",
                                        suggestion: "*\(label)*")
        }
        if let id = locator.id, !id.isEmpty, let mode = locator.idMatch,
           mode == .endsWith || mode == .startsWith,
           !elements.contains(where: { mode.matches($0.identifier, id) }),
           elements.contains(where: { FlowMatchMode.contains.matches($0.identifier, id) }) {
            return partialMatchFormText(mode: mode,
                                        typed: mode == .endsWith ? "#*\(id)" : "#\(id)*",
                                        suggestion: "#*\(id)*")
        }
        return nil
    }

    private static func partialMatchFormText(mode: FlowMatchMode, typed: String,
                                              suggestion: String) -> String {
        let article = mode == .endsWith ? "an ends-with" : "a starts-with"
        let verb = mode == .endsWith ? "ends with" : "starts with"
        return " \"\(typed)\" is \(article) match and nothing \(verb) that text —"
            + " \"\(suggestion)\" (contains) would match here."
    }

    /// スナップショットが上限で打ち切られていたときの注記(欠陥①a)。**打ち切りは配列そのものからの
    /// 脱落**であって描画の省略ではないので、waitFor/scrollTo は打ち切られた要素を一生探し続ける。
    /// 実測: 画面に描画されている `#nav_button` を waitFor が「did not appear」、scrollTo が
    /// 「element not found」としか言わず、存在しない要素を探し続けることになっていた。
    ///
    /// **残っている手の判定は `FTCore.SnapshotTruncation.remedy`(DSL と共有)**。文言だけは
    /// 呼び手ごとに持つ —— MCP は `ft_snapshot maxElements:` と書き、DSL は
    /// `.webView >> ...` / `scrollFrame:` と書く。
    /// **逃げ道まで書く**: 「落ちた中に居るかもしれない」で止めると、読み手は同じ探索を
    /// 撃ち直す(ブラウザ監査で 45.3s + 56.1s を空費した)
    static func truncationHint(_ snapshot: SnapshotResponse) -> String {
        guard let remedy = SnapshotTruncation.remedy(for: snapshot) else { return "" }
        let escape = truncationEscape(remedy, for: .hint)
        // **`elements.count` を印字しない**(SnapshotTruncation.budgetedCount のレビュー参照):
        // bulk 群は予算の外で送られるので、生の件数は escape が勧める上限より大きく見える。
        // 予算ぶんの件数を出し、bulk が居るときだけ内訳を添える(DSL 側 truncationHint と同型)
        let budgeted = SnapshotTruncation.budgetedCount(snapshot)
        let bulk = SnapshotTruncation.bulkExemptPresentCount(snapshot)
        let bulkClause = bulk > 0 ? " (plus \(bulk) bulk-exempt elements outside the budget)" : ""
        return " (the tree was truncated at \(budgeted) elements\(bulkClause);"
            + " \(snapshot.truncatedCount) more were omitted — the element you are looking for"
            + " may be among them; scrolling will not bring them back, \(escape))"
    }

    /// `truncationHint`/`truncationNote` の2呼び手が使う逃げ道文言。
    /// **文言は呼び手ごとに意図して別々のまま並置している**(docs/design/ の規律:
    /// 「判定は共有・文言は呼び手ごと」)—— ここへ同居させているのは統一するためではなく、
    /// 次に文言を調整するとき両方が編集者の目に入るようにするため。**片方だけ直すな**
    private enum TruncationEscapeStyle {
        case hint
        case note
    }

    private static func truncationEscape(_ remedy: SnapshotTruncation.Remedy,
                                         for style: TruncationEscapeStyle) -> String {
        switch (style, remedy) {
        case (.hint, .raiseLimit(let limit)):
            return "read again with ft_snapshot maxElements: \(limit)"
        case (.hint, .narrowTheScreen):
            return "raising the limit will not help (already at the"
                + " \(BridgeAPI.maxSnapshotElementsCeiling)-element ceiling) — narrow the screen"
                + " (close a sheet, scroll a big list away)"
        case (.note, .raiseLimit(let limit)):
            return "Read again with ft_snapshot maxElements: \(limit) to get them, or narrow"
                + " the screen (close a sheet, scroll a big list away)."
        case (.note, .narrowTheScreen):
            return "Raising the limit will not help (already at the"
                + " \(BridgeAPI.maxSnapshotElementsCeiling)-element ceiling) — narrow the screen"
                + " (close a sheet, scroll a big list away)."
        }
    }

    /// waitFor タイムアウト文の共通末尾(監査)。waitFor はレンダリング済みの木しか
    /// 見ないので、探した相手がスクロール圏外にいると満額(既定5秒〜)を空費する
    /// (実測: 週間予報表が初期表示の下にあり、25秒2回=52秒を空費した。正解は ft_scroll_to)。
    /// **ft_snapshot(MCPServer+ScreenTools.swift)と snapshotAfter(MCPServer+Snapshot.swift)の
    /// 両方が呼ぶ唯一の定義元**(片方だけ変わる事故を防ぐ)。スクロール容器が1つも申告されて
    /// いない画面ではスクロールが答えになり得ないので黙る
    static func waitForScrollHint(in snapshot: SnapshotResponse, explain: Bool = true) -> String {
        guard !ScrollFrameCandidates.candidates(in: snapshot).isEmpty else { return "" }
        guard explain else { return " — if the target is further down, use ft_scroll_to." }
        return " — waitFor only looks at what is currently rendered: if the target is further down,"
            + " use ft_scroll_to (it searches by scrolling)."
    }

    /// 1回の応答組み立て(snapshotBody / scrollTo)に**閉じた**計算の使い回し。
    /// **寿命は呼び出し元のローカル変数だけ**——インスタンスをまたいで保持すると、木が変わった後の
    /// 応答が古い ghost/graded を返す事故になるので、MCPServer の instance state
    /// (refGenerations 等)には絶対に置かない。呼び出し元は snapshot を撮り直すたびに
    /// 新しいインスタンスを作ること(このクラス自身は「同じ snapshot 値に対して同じ答えを返す」
    /// こと以上は保証しない)。
    ///
    /// 実測(実アプリ 203 要素画面): 素の呼び出しは同じ木に対して ghostFlags を
    /// 3回・foldedGroups を2回払い、ambiguousLabelsNote と duplicateIDsNote は別々の
    /// SelectorNaming を作るので、両方の群に出る要素の graded が二重に走ることがあった。
    final class SnapshotAnnotationCache {
        private var ghostFlagsResult: [Int: String]?
        /// collapsingBulk の値で結果が変わる(duplicateIDsNote は常に true で引く一方、
        /// ghostNote/render は expandBulk 引数由来の値)ので bool をキーにする
        private var foldedGroupsResults: [Bool: [String: Set<Int>]] = [:]
        private var namingInstance: SelectorNaming?

        /// テストが「1応答で1回だけ計算したか」を確かめるための実計算回数(キャッシュヒットは
        /// 数えない)。production の分岐には使わない——観測用のカウンタを増やすだけ
        private(set) var ghostFlagsComputeCount = 0
        private(set) var foldedGroupsComputeCount = 0
        /// `SelectorNaming.gradedComputeCount` への転送(naming が未生成なら 0)
        var gradedComputeCount: Int { namingInstance?.gradedComputeCount ?? 0 }

        func ghostFlags(_ snapshot: SnapshotResponse) -> [Int: String] {
            if let ghostFlagsResult { return ghostFlagsResult }
            ghostFlagsComputeCount += 1
            let result = MCPServer.ghostFlags(snapshot)
            ghostFlagsResult = result
            return result
        }

        /// **テスト専用の注入口**。呼び出し回数のカウンタは「cache を経由した呼び出し」しか
        /// 数えられないので、ある呼び手が cache 引数を丸ごと渡し忘れて生の関数を直呼びしても、
        /// 別の呼び手が後から同じ cache を正しく使えばカウンタは辻褄が合ってしまう
        /// (mutation-check で実際に2件すり抜けた)。**値の出所**を追う ——
        /// ここで明らかに間違った値を仕込み、応答にその値が現れるかで「本当にこのインスタンスを
        /// 読んだか」を確かめる。production コードはこのメソッドを呼ばない
        func primeGhostFlagsForTesting(_ value: [Int: String]) {
            ghostFlagsResult = value
        }

        func foldedGroups(_ snapshot: SnapshotResponse, flagging: [Int: String],
                          collapsingBulk: Bool) -> [String: Set<Int>] {
            if let cached = foldedGroupsResults[collapsingBulk] { return cached }
            foldedGroupsComputeCount += 1
            let result = SnapshotRenderer.foldedGroups(snapshot, flagging: flagging,
                                                       collapsingBulk: collapsingBulk)
            foldedGroupsResults[collapsingBulk] = result
            return result
        }

        /// `ambiguousLabelsNote` と `duplicateIDsNote` が**同じ**インスタンス(=同じ graded メモ)
        /// を共有するための入口。**snapshot はここに渡した1つに固定する**呼び出し規約
        /// (SelectorNaming.graded と同じ規約 — 別の木を渡すと ref が衝突する)
        func selectorNaming(_ snapshot: SnapshotResponse) -> SelectorNaming {
            if let namingInstance { return namingInstance }
            let created = SelectorNaming(snapshot)
            namingInstance = created
            return created
        }
    }

    // SelectorNaming / Durability の実体は FTCore.SelectorNaming / FTCore.Durability
    // (FTCore に置く理由: StepExecutor の自己修復書き戻しも同じ判定を要るため)。
    // ここは呼び出し元・テストの綴りを変えないための typealias + 転送だけ
    // (RefGuard.swift が TapTargetGeometry/OcclusionGeometry へ転送しているのと同じ形)
    typealias SelectorNaming = FTCore.SelectorNaming
    typealias Durability = FTCore.Durability

    static func picksExactly(_ element: ElementInfo, with selector: String,
                             in snapshot: SnapshotResponse) -> Bool {
        SelectorNaming.picksExactly(element, with: selector, in: snapshot)
    }

    static func picksOnlyOne(_ element: ElementInfo, with selector: String,
                             in snapshot: SnapshotResponse) -> Bool {
        SelectorNaming.picksOnlyOne(element, with: selector, in: snapshot)
    }

    static func idCounts(in snapshot: SnapshotResponse) -> [String: Int] {
        SelectorNaming.idCounts(in: snapshot)
    }

    static func uniqueScopeID(for element: ElementInfo, in snapshot: SnapshotResponse,
                              idCounts precomputed: [String: Int]? = nil) -> String? {
        SelectorNaming.uniqueScopeID(for: element, in: snapshot, idCounts: precomputed)
    }

    static func scopedSelector(for element: ElementInfo, in snapshot: SnapshotResponse,
                               idCounts precomputed: [String: Int]? = nil) -> String? {
        SelectorNaming.scopedSelector(for: element, in: snapshot, idCounts: precomputed)
    }

    static func scopedSelector(scope: ElementInfo, for element: ElementInfo,
                               in snapshot: SnapshotResponse) -> String? {
        SelectorNaming.scopedSelector(scope: scope, for: element, in: snapshot)
    }

    /// 木が空(要素0)であること自体を言う。**一覧が空なのと「画面に何も無い」のは別**で、
    /// 実測(Android Chrome の初回起動ダイアログを閉じた直後)では
    /// `screen: 1080x2424` の1行だけが返り、**遷移中である**という手掛かりがどこにも無かった。
    /// 木だけで判る事実なので目録に載る(NoteCatalog)。**次の一手まで書く** ——
    /// ここで読み手が撃つべきは撮り直しではなく `waitFor` 付きの1回
    static func emptyTreeNote(_ snapshot: SnapshotResponse) -> String {
        if KeypadPopover.hidesApp(snapshot) {
            return "note: \(KeypadPopover.fact) — an element missing from this list is not evidence that it is absent."
                + " Close the popover with ft_hide_keyboard, then take a fresh ft_snapshot.\n"
        }
        guard snapshot.elements.isEmpty else { return "" }
        // 全画面のキーボードの下では木は本当に空 = 遷移中ではない(判定は KeyboardWait.fullScreenKeyboardHidingTree)。
        // 矩形が申告されない回は大きさを言えないので従来の文のまま
        if let kb = KeyboardWait.fullScreenKeyboardHidingTree(snapshot) {
            return "note: the element list is empty and the soft keyboard covers most of the screen"
                + " (\(Int(saturating: kb.width))x\(Int(saturating: kb.height)) of \(Int(saturating: snapshot.screen.width))x\(Int(saturating: snapshot.screen.height)))"
                + " — a full-screen keyboard (such as the landscape extract view) hides the app's window from the tree, so"
                + " this is not a screen mid-transition. Close the keyboard (ft_hide_keyboard; ft_navigate back on Android),"
                + " then take a fresh ft_snapshot.\n"
        }
        return "note: the element list is empty — the app published no accessibility element at"
            + " all. That is almost always a screen mid-transition (or one that has not finished"
            + " loading), not an empty screen: read it again with ft_snapshot waitFor set to"
            + " something the destination has, and check ft_screenshot if it stays empty.\n"
    }

    private static func describeFrameless(_ text: FramelessText, in snapshot: SnapshotResponse) -> String {
        let shown = SnapshotRenderer.displayText(text.label).trimmingCharacters(in: .whitespacesAndNewlines)
        let label = "\"" + SnapshotRenderer.truncate(shown, 40) + "\""
        guard let ref = text.containerRef, let container = snapshot.elements.first(where: { $0.ref == ref }) else {
            return label
        }
        return label + " (inside [\(ref)] " + RefGuard.describe(container) + ")"
    }

    /// 枠を持たない名前付きの文字(`SnapshotResponse.framelessTexts`)を名指す。要素の一覧に無い・セレクタが当たらない・
    /// 見えているかは木から確かめられない、を言う(読めるのは中身だけ)。場所は木に出した最も近い祖先の ref
    static func framelessTextsNote(_ snapshot: SnapshotResponse) -> String {
        guard let texts = snapshot.framelessTexts, !texts.isEmpty else { return "" }
        let named = texts.map { describeFrameless($0, in: snapshot) }.joined(separator: ", ")
        let capped = texts.count >= BridgeAPI.maxFramelessTexts ? " (the bridge stops listing at \(BridgeAPI.maxFramelessTexts), so there may be more)" : ""
        return "note: \(texts.count) text(s) are exposed with no position (a zero-size frame)\(capped), so they are not in the"
            + " list and no selector or ref reaches them — read them as content of the named container; whether they are"
            + " drawn cannot be confirmed from the tree: " + named + ".\n"
    }

    /// **打ち切りは先頭でも言う**。`(+91 elements truncated)` は render の末尾に
    /// 1行出るだけで、120 行の一覧のいちばん下にあった —— 実測(Apple マップの経路プランナー)で
    /// **候補 211 件中 91 件が木から落ちて**いたのに、いちばん重い事実がいちばん読まれない位置に
    /// あった。打ち切りは描画の省略ではなく配列からの脱落なので、`waitFor` も `scrollTo` も
    /// 落ちた要素を一生探し続ける。
    ///
    /// **何が落ちたかはブリッジしか知らない**ので、申告があるときだけ内訳を添える
    /// (`SnapshotResponse.truncatedTiers`。無い = 旧ブリッジなら件数だけ)
    static func truncationNote(_ snapshot: SnapshotResponse) -> String {
        guard snapshot.truncatedCount > 0 else { return "" }
        let breakdown = snapshot.truncatedTiers.map { tiers -> String in
            let parts = SnapshotResponse.truncatedTierOrder.compactMap { tier -> String? in
                guard let count = tiers[tier.key], count > 0 else { return nil }
                return "\(count) \(tier.label)"
            }
            return parts.isEmpty ? "" : " (\(parts.joined(separator: ", ")))"
        } ?? ""
        // **逃げ道を必ず添える**(ブラウザ監査): 「画面を狭くする」という助言だけでは
        // web ページでは実行できない(シートも大きなリストも無い ——
        // 1ドキュメントぶんの要素が最初から全部載っている)。実測では tenki.jp の2週間天気で
        // **落ちた 179 件が全部 labelled = 表の本文**で、`ft_scroll_to` が2回で 101 秒を捨てた。
        // 順序は「上限を上げる」が先: 落ちた行がまさに読みたい物である確率が高い
        // 逃げ道の判定は `FTCore.SnapshotTruncation.remedy`(DSL と共有)。**天井まで来ていたら
        // 「上限を上げろ」と言わない** —— 言われたとおり上げても同じ木が返るのが最悪。
        // `remedy` が nil を返すのは `truncatedCount == 0` のときだけで、それは上のガードで
        // 既に排除済み。ここでは到達しない = 渡すのは Remedy の2ケースだけでよい
        guard let remedy = SnapshotTruncation.remedy(for: snapshot) else { return "" }
        let escape = truncationEscape(remedy, for: .note)
        return "note: \(snapshot.truncatedCount) element(s) were dropped by the snapshot limit"
            + "\(breakdown) — they are gone from the tree, not just hidden, so waitFor/ft_scroll_to"
            + " will never find them. \(escape)\(capHogNote(snapshot))\n"
    }

    /// 上限の外で bulk を送ったときの注記(61)。
    ///
    /// **「一覧が上限を超えているのは異常ではない」と言うためにある**: 読み手は
    /// `maxSnapshotElements` を知らないので、120 を超える一覧を見て木が壊れていると読む余地がある。
    /// 同時に「畳まれた群は枠を食っていない」= 打ち切りの原因ではないことも伝わる。
    /// **申告が無いブリッジ(旧版・Android)では黙る** —— 嘘の安心を出さない
    static func bulkExemptNote(_ snapshot: SnapshotResponse, abbreviated: Bool = false) -> String {
        guard let count = snapshot.bulkExemptCount, count > 0 else { return "" }
        // **「無害」と読ませない**: 元の文言は要素上限を守っていることしか言わず、
        // これらの行がコンテキストを消費している事実が伝わらなかった。
        // **満額は初回だけ**(監査。`abbreviated` は他の注記と同じ F-6 の仕組み):
        // 実体は木の1行に畳まれているのに、注記のほうが長いという逆転が毎回の応答で起きていた。
        // 伝えたい2点(枠を食っていない/出力は食う)は一度読めば足りる
        // **2回目以降は何も言わない**: 木の畳み行(`×N … collapsed`)が同じ事実を毎回言っており、短縮形は重複だった(計測で指摘)
        guard !abbreviated else { return "" }
        return "note: \(count) element(s) of large same-id group(s) are listed outside the"
            + " element limit — they did not crowd other elements out of the tree, but they do"
            + " add to this output; the rendering folds them (expandBulk lists them in full).\n"
    }

    /// 打ち切ったときだけ添える「枠を食っている当人」。
    ///
    /// **間引きの方針では直せないから、代わりに名指しする**: 同一 id の地図 POI が
    /// 上限の過半を占めることは実際にある(実測: Apple マップの経路プランナーで 77/120)が、
    /// 「大きな同一 id 群を先に捨てる」は**リストの行にも同じだけ当たる**ので採れない
    /// (BridgeSnapshotThinning.bulkGroupMinimum の却下理由)。読み手にできる手は
    /// 「その群が出ない画面にする」= 地図を畳む・シートを閉じるなので、**どれが原因かだけ**言う
    static func capHogNote(_ snapshot: SnapshotResponse) -> String {
        var counts: [String: Int] = [:]
        for e in snapshot.elements {
            guard let id = e.identifier, !id.isEmpty else { continue }
            counts[id, default: 0] += 1
        }
        guard let (id, count) = counts.max(by: { $0.value < $1.value }),
              count >= SnapshotRenderer.bulkGroupMinimum else { return "" }
        let share = count * 100 / max(1, snapshot.elements.count)
        return " #\(id) alone accounts for \(count) of the \(snapshot.elements.count) kept"
            + " element(s) (\(share)%) — collapsing whatever draws it (a map, a long list)"
            + " frees the most room."
    }

    /// キーボード下に隠れた操作対象。木からは判定できない(キーボードはスナップショットの対象外)
    /// ので、ブリッジ申告の `keyboardFrame` でだけ言える(判定は RefGuard.keyboardWarning と共有)。
    /// 実測(iOS): キーボード下の候補行 ref タップが警告なしで顔文字キーに当たった。
    /// **見出しに出す座標は広げた実効矩形のまま**(申告のまま出すと判定と表示が食い違い、
    /// 読み手が検算できない)。**列挙は chrome 自身とその部分木を除く**(地球儀キー・変換候補
    /// バー等は覆っている側であり、覆われているとは言えない)。
    /// **Android adjustResize では覆われた要素が木から消える**(実測・Pixel 4a:
    /// パスワード欄フォーカスで窓 2340→1267px・送信/クリアが木から脱落)ため、
    /// `covered.isEmpty` を「下に何も無い」と読むと誤った安心になる ——
    /// `windowResizedAboveKeyboard` で分岐する
    static func keyboardCoverageNote(_ snapshot: SnapshotResponse) -> String {
        let occlusion = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
        guard let kb = occlusion.frame else { return "" }
        let header = "the soft keyboard covers"
            + " (\(Int(saturating: kb.x)),\(Int(saturating: kb.y)) \(Int(saturating: kb.width))x\(Int(saturating: kb.height)))"
        // 検索の確定の後などに、焦点の欄の無いまま残った形(OI-916)。Enter では閉じられないので閉じる手を名指す
        let unfocused = StrandedKeyboard.isStranded(snapshot)
            ? "; no field in this tree reports keyboard focus — if you are done typing, close it with ft_hide_keyboard" : ""
        // **入力欄も数える**(キーボードの下に隠れる代表が入力欄。interactiveTypes はタップの受け手だけで入力欄を含まない)
        let covered = snapshot.elements.filter {
            (RefGuard.interactiveTypes.contains($0.type) || TypeReadback.isTextInput($0)) && occlusion.covers($0)
        }
        guard !covered.isEmpty else {
            if occlusion.windowResizedAboveKeyboard {
                return "note: \(header); the window has shrunk to fit above it, so whatever sat"
                    + " below the keyboard is gone from this tree rather than listed beneath it —"
                    + " close the keyboard (ft_navigate back on Android) or scroll inside the"
                    + " container to reach it\n"
            }
            return "note: \(header); nothing tappable is beneath it\(unfocused)\n"
        }
        let listed = covered.prefix(8).map { "[\($0.ref)] \(RefGuard.describe($0))" }
            .joined(separator: " ")
        let more = covered.count > 8 ? " (+\(covered.count - 8) more)" : ""
        return "note: \(header). \(covered.count) listed element(s) are beneath it and a tap would"
            + " hit the keyboard instead: \(listed)\(more)\(unfocused)\n"
    }

    /// ラベル付きだが極端に細い要素(掴めないほど狭い可能性)。
    /// 判定は RefGuard.isClippedSliver = DSL(TapTargetGeometry)と共有。
    /// 判定は要素自身の細さだけ(縁で切れたかは見ない)。
    /// **列挙は操作可能型(operableTypes)に限る**: 文言が「タップに失敗するかも」
    /// なので、タップ対象にならない image/staticText に出すと空振りの注意になる(実測:
    /// 画面下端で 84x9 に切れた「IC 運賃」アイコン)。判定自体は共有のまま型を問わない
    static func sliverNote(_ snapshot: SnapshotResponse) -> String {
        let slivers = snapshot.elements.filter {
            RefGuard.isClippedSliver($0, screen: snapshot.screen)
                && BridgeSnapshotThinning.operableTypes.contains($0.type)
        }
        guard !slivers.isEmpty else { return "" }
        let listed = slivers.prefix(8).map { "[\($0.ref)] \(RefGuard.describe($0))" }
            .joined(separator: " ")
        let more = slivers.count > 8 ? " (+\(slivers.count - 8) more)" : ""
        return "note: \(slivers.count) element(s) are extremely thin with a label"
            + " (≤10 wide/tall, or ≤14 wide/tall and flush against the screen edge)"
            + " — the strip may be too thin to tap, whether clipped at an edge"
            + " or just narrow by design: \(listed)\(more)\n"
    }

    /// 座標ピンチの既定の半径 = 画面の短辺のこの割合。**画面相対**なのは、座標系が
    /// iOS=pt(短辺 402)/ Android=px(短辺 1080)で桁が違うため —— 固定値にすると
    /// 片方で指が開かず、もう片方で画面をはみ出す
    static let pinchRadiusScreenRatio = 0.22
    static let pinchRadiusFallback: Double = 100

    /// **Android の座標ピンチの既定半径は、指の最大間隔が最小スケール距離を超えるように広げる**
    /// (既定 238 px = 間隔 428 px は 440 dpi の 27 mm = 468 px を下回り、一切ズームしない)。
    /// ブリッジは領域の短辺 × 0.9 を最大間隔にする(AndroidRunner BridgeRouter.handlePinch)ので、
    /// 間隔が `minimumSpan × headroom` に届く半径 = `minimumSpan × headroom / (2 × 0.9)`。
    /// headroom は「超えた分だけがスケールとして数えられる」ための余裕(1.25 = 25%)。
    /// 明示の `radius` には触らない(呼び手の指定を黙って変えない)
    static let pinchSpanHeadroom = 1.25
    static let bridgePinchSpanRatio = 0.9
    static func pinchRadiusHonouringMinimumSpan(defaultRadius: Double, minimumSpan: Double?) -> Double {
        guard let minimumSpan, minimumSpan > 0 else { return defaultRadius }
        return max(defaultRadius, (minimumSpan * pinchSpanHeadroom / (2 * bridgePinchSpanRatio)).rounded(.up))
    }

    /// 明示の radius が無い Android の座標ピンチの注記。**実際に撃つ指の間隔(`PinchGesture.androidWidestSpan` = 枠の短辺 × 0.9)**を
    /// 最小スケール距離と比べる(枠の幅・半径は単位が違い、届いているのに「届かない」と言っていた)。
    /// 届かないときだけ警告・広げた半径に届いているなら広げたと言う・間隔は足りるが半径は縮んだときは何も言わない
    static func androidPinchSpanNote(area: FTRect, widened: Double, minimumSpan: Double) -> String? {
        let span = PinchGesture.androidWidestSpan(frame: area)
        if span < minimumSpan {
            return " (the fingers span only \(Int(span)) px here — the screen edge is closer than Android's minimum"
                + " scaling span of \(Int(minimumSpan)) px, so the zoom may not register; pinch nearer the middle)"
        }
        guard area.width / 2 >= widened else { return nil }
        return " (radius widened to \(Int(widened)) px so the fingers exceed Android's minimum scaling span of"
            + " \(Int(minimumSpan)) px — pass radius to override)"
    }

    /// (x,y) を中心にした正方形の対象領域。**画面が分かるなら内側へ収める** ——
    /// 画面外へはみ出した指はタッチとして届かず、要求より小さいズームになる。
    /// 収め方は**中心を動かさず半径を縮める**(中心を寄せるとズームの支点が変わり、
    /// 「この地点を拡大したい」という指定そのものが崩れる)。縁ぎわの指定では
    /// 指の開きが小さくなるぶん倍率が出にくい
    static func pinchArea(x: Double, y: Double, radius: Double?, screen: FTRect?) -> FTRect {
        var r = radius ?? screen.map { min($0.width, $0.height) * pinchRadiusScreenRatio }
            ?? pinchRadiusFallback
        if let screen, screen.width > 0, screen.height > 0 {
            let room = [x - screen.x, screen.x + screen.width - x,
                        y - screen.y, screen.y + screen.height - y].min() ?? r
            r = max(1, min(r, room))
        }
        return FTRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
    }

    /// DSL の pressEnter(StepExecutor+Actions.swift)と値を共有 — FTCore.FocusWait が唯一の定義元
    static let focusWaitSeconds = FocusWait.waitSeconds
    static let focusPollSeconds = FocusWait.pollSeconds

    /// **座標が画面外なら撃たずに拒否する**(実測)。in-app ブリッジは
    /// 「その点を含む最小の frame」を撃つだけで、点そのものが画面の中かは見ない
    /// (`InAppBridge.swift` の tap/press ハンドラ)。木は画面外にも要素を持つことがある
    /// (折り返しの下・別タブの隠れた行 等)ので、画面外の座標はその**実在する**見えない要素を
    /// 実際に押してしまう(実測: (201, 900) で画面外の `#nav_diagnostics` が押されて遷移した)。
    ///
    /// **screen が分からないときは撃つ**(旧ブリッジ等で screen が 0 の形)—— 「分からない」を
    /// 「外れている」と読むと、画面を知らないだけの正常な呼び出しまで拒否することになる。
    /// ただし**「まだ ft_snapshot を撮っていない」は分からないうちに入れない**: 呼び手は
    /// `coordinateScreen` で直近の木の screen を採り、無ければ1枚読んでから判定する
    /// (snapshot 前の `tap (5000, -20)` が done になっていた )。
    ///
    /// **縁は外**(`<`): 幅 1080 の画面で x=1080 は画素の外(0…1079)。iOS の pt も同じ。
    /// 含み側にすると `(1080, 2220)` が done になる
    /// in-app ブリッジ(inapp-boost)は「どれかの frame が点を含むか」しか見ないので、その理由を言う。
    /// 木が画面外にも要素を持つことがある、という事実は bridge を問わず有効
    static func offscreenCoordinateError(x: Double, y: Double, screen: FTRect?,
                                         bridge: String?) -> MCPError? {
        // **判定は TapTargetGeometry.isPointOnScreen の1箇所**(ライブ操作の座標コマンドと共有。
        // LiveControlExitParityTests.sharedJudgements が両側の配線を固定する。screen が nil/幅高さ0
        // のときは isPointOnScreen が true を返すので、そのまま nil で抜ける)
        guard let screen, !TapTargetGeometry.isPointOnScreen(x: x, y: y, screen: screen) else {
            return nil
        }
        let reason = bridge == "inapp"
            ? "The in-app bridge hit-tests only \"does some frame contain this point\", not \"is this point on screen\", so"
            : "The tree can include elements that are off-screen, so"
        return MCPError("(\(x), \(y)) is outside the screen (\(FTSeconds.format(screen.width))"
            + "x\(FTSeconds.format(screen.height)), origin \(FTSeconds.format(screen.x)),"
            + "\(FTSeconds.format(screen.y))) — refusing to fire. \(reason) an offscreen"
            + " coordinate can land on a real, offscreen element (e.g. a tab below the fold,"
            + " or a row still in the tree from a previous screen). Take a fresh ft_snapshot"
            + " and pass an in-bounds coordinate, or use a ref instead.")
    }

    /// ft_batch の座標の手(tap / doubleTap / swipePointToPoint の始点と終点)が画面の外なら断る文。判定は `offscreenCoordinateError` の1箇所
    static func hasCoordinateTarget(_ step: FlowStep) -> Bool {
        switch step.action ?? "" {
        case "tap", "doubleTap": return step.locator == nil && step.x != nil && step.y != nil
        case "swipePointToPoint": return step.x != nil || step.toX != nil
        default: return false
        }
    }

    /// バッチの座標の手が撃つ点(tap / doubleTap = 1点・swipePointToPoint = 始点と終点)。画面外の門とキーボードの警告が共有する
    static func batchCoordinatePoints(_ step: FlowStep) -> [(Double, Double)] {
        var points: [(Double, Double)] = []
        switch step.action ?? "" {
        case "tap", "doubleTap":
            guard step.locator == nil, let x = step.x, let y = step.y else { return [] }
            points = [(x, y)]
        case "swipePointToPoint":
            if let x = step.x, let y = step.y { points.append((x, y)) }
            if let toX = step.toX, let toY = step.toY { points.append((toX, toY)) }
        default:
            return []
        }
        return points
    }

    /// バッチの座標の手がキーボードの中を撃つときの警告(ft_tap / ft_double_tap / ft_drag の座標形と同じ判定・文言)。撃つ前に呼ぶ。無ければ空
    /// `actedEarlierInBatch`: 同じバッチの前の手(launch: を含む)がこの手の前にデバイスを動かした。バッチの手は `sessionActionCounts` を
    /// 進めないので、それを見る `coordinateKeyboardTree` は前の type で出たキーボードを知らない木で黙る。その場合は生で読み直す
    func batchKeyboardCoordinateWarning(_ step: FlowStep, driver: AppDriver, args: [String: Any],
                                        actedEarlierInBatch: Bool) async -> String {
        let points = Self.batchCoordinatePoints(step)
        guard !points.isEmpty else { return "" }
        let tree = await coordinateKeyboardTree(driver, args: args, forceFresh: actedEarlierInBatch)
        return points.map { Self.keyboardCoordinateWarning(x: $0.0, y: $0.1, tree: tree) }.first { !$0.isEmpty } ?? ""
    }

    static func offscreenBatchCoordinateError(_ step: FlowStep, screen: FTRect?, bridge: String?) -> MCPError? {
        for (x, y) in batchCoordinatePoints(step) {
            if let error = offscreenCoordinateError(x: x, y: y, screen: screen, bridge: bridge) { return error }
        }
        return nil
    }

    /// **座標がソフトキーボードの中にある**ときの警告(ft_tap / ft_double_tap / ft_long_press の座標形)。
    /// ref 形は RefGuard.keyboardWarning が言うのに、座標形は無警告で done と返し、実機 Pixel 3a では
    /// 欄にスペースが入った。**拒否はしない**(キーそのものを押す意図があり得る)。
    /// 判定は撃つ前の木の申告(`KeyboardOcclusion` = ref 形・DSL と同じ型)。**撃つ前に呼ぶ**。木が無ければ黙る
    func keyboardCoordinateWarning(_ driver: AppDriver, x: Double, y: Double, args: [String: Any]) async -> String {
        Self.keyboardCoordinateWarning(x: x, y: y, tree: await coordinateKeyboardTree(driver, args: args))
    }

    /// キーボードの判定に使う木。直近の木の後にこのセッションが操作を撃っていたら、キーボードはその後で出入りしたかもしれない
    /// (ft_type の直後は木にキーボードが無く、座標の手が全部黙ってキーを押した)ので生で読み直す
    /// (生読み = lastSnapshots・世代を動かさない。読めなければ直近の木で言う)
    func coordinateKeyboardTree(_ driver: AppDriver, args: [String: Any], forceFresh: Bool = false) async -> SnapshotResponse? {
        let key = Self.sessionKey(args)
        let actedSinceTree = forceFresh
            || (sessionActionCounts[key] ?? 0) > (refGenerations[key]?.last?.actionCount ?? 0)
        guard actedSinceTree, forceFresh || lastSnapshots[key] != nil else { return lastSnapshots[key] }
        guard let fresh = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass) else { return lastSnapshots[key] }
        // 直近の木の後の手で画面の向きが変わっていても、座標の範囲の判定(`coordinateScreen`)が今の大きさを使う
        knownScreens[key] = fresh.screen
        sessions[key, default: DeviceSession()].screenNewerThanTree = true
        // type はキーボードの表示を待たずに返る。出現待ちは ref の経路(verifiedRef)と同じ1箇所を通す
        return (try? await consumePendingTypeKeyboardCheck(fresh, driver: driver, args: args)) ?? fresh
    }

    static func keyboardCoordinateWarning(x: Double, y: Double, tree: SnapshotResponse?) -> String {
        guard let frame = CoordinateGuards.keyboardFrame(containing: x, y, in: tree) else { return "" }
        return " (warning: (\(FTSeconds.format(x)), \(FTSeconds.format(y))) is inside the soft keyboard"
            + " (\(FTSeconds.format(frame.x)),\(FTSeconds.format(frame.y)) \(FTSeconds.format(frame.width))x"
            + "\(FTSeconds.format(frame.height))) — this presses a key, not the app behind it. Dismiss the"
            + " keyboard first (pressEnter, or ft_navigate back on Android) unless a key was meant)"
    }

    /// **座標で撃つ操作の前に、このセッションが起動したアプリが前面かを確かめる**警告。ref の操作は
    /// 撮り直した木で「前面が別アプリ」と断る(verifiedRef)が、座標の操作は木を読まないので、`back` で
    /// アプリを抜けた後のタップ・スワイプがランチャーや他のアプリへ黙って届いた(実機 Pixel で実測 →
    /// MN-60)。**断らない**(ホーム画面を座標で触る意図があり得る)。
    /// 撃つ**前**に読む(その操作自身がアプリを離れた回に警告しない)。
    /// **判定材料が無いときは黙る**: ft_launch していない・ドライバが前面のアプリ名を答えない。
    /// **iOS は前面のアプリ名を問い合わせない**(`foregroundAppID` は通信せず nil)—— XCUITest のランナーは前面に無い
    /// アプリへのジェスチャを自分で断り、in-app は前面から外れると撃てない。ただし**通知センター・スイッチャーが覆う間は
    /// アプリが前面のまま座標が覆いに当たる**ので、iOS は SpringBoard の覆い(`systemUICovering`)を1回だけ聞く。
    /// 権限ダイアログ(`systemDialogPackages`)は座標で押すのが正規の操作なので黙る
    /// `sent: false` = 撃たずに断る側の文(「this would act on」。撃った後の文を継ぐと「nothing was sent」と矛盾する)
    static func frontAppWarning(launched: String, front: String?, sent: Bool = true) -> String {
        guard let front, front != launched, !systemDialogPackages.contains(front) else { return "" }
        return " (warning: \(front) was in front, not \(launched) (the app this session launched)"
            + " — this \(sent ? "acted on" : "would act on") \(front). ft_launch \(launched) to come back, or ft_snapshot to see"
            + " what is on screen)"
    }

    /// 判定は `ForegroundState.judge`(シェードは入力フォーカスを持つ窓の事実で、前面のアプリ名より先に見る =
    /// シェードの下でも `foregroundAppID` は下のアプリを返す)。読めなければ黙る
    func coordinateFrontAppWarning(_ driver: AppDriver, args: [String: Any]) async -> String {
        let probed = await coordinateFrontAppWarningFromProbes(driver, args: args)
        return probed.isEmpty ? await verifiedTreeCoverWarning(driver, args: args) : probed
    }

    /// **ref なしの type / clear / Enter(焦点の欄へ撃つ形)を、別のアプリが前面のときに断る**(Android だけ = iOS はランナーが断る)。
    /// ref 付きは `verifiedRef` が出自の違うアプリを断り、座標は警告するが、ref なしは確認が無く、アプリが落ちて前面に出た別アプリの
    /// 欄を書き換え・消し・送信していた(Enter は取り消せない)。判定は座標の警告と同じ(`coordinateFrontAppWarningFromProbes`)
    func refusalForRefLessInputOnOtherApp(_ driver: AppDriver, args: [String: Any], what: String) async -> String? {
        guard driver is AndroidDriver, let probed = await frontVerdictFromProbes(driver, args: args),
              PreFireGuard.refLessInputBlocked(by: probed.verdict) else { return nil }
        return PreFireGuard.refLessInputRefusal(
            what: what, frontWarning: Self.frontAppWarning(probed.verdict, launched: probed.launched, sent: false))
    }

    /// **ft_batch の ref なし入力(type / clearInput / pressEnter)も、撃つ前に同じ断りを通す**(`ft_type` / `ft_clear_input` と
    /// 同じ `refusalForRefLessInputOnOtherApp`。判定する手は `PreFireGuard.refLessInput`)。ref あり・他の手は nil
    func refusalForRefLessBatchStep(_ step: FlowStep, driver: AppDriver, args: [String: Any]) async -> String? {
        guard PreFireGuard.refLessInput(step) != nil, driver is AndroidDriver,
              let probed = await frontVerdictFromProbes(driver, args: args),
              PreFireGuard.refLessInputBlocked(by: probed.verdict) else { return nil }
        return Self.refLessBatchRefusal(
            step, isAndroid: true, frontWarning: Self.frontAppWarning(probed.verdict, launched: probed.launched, sent: false))
    }

    /// 断るかの決定(プローブの結果 `frontWarning` を受けて決める純粋部分。動作テストの入口)。
    /// 断る = Android かつ ref なしの入力の手かつ前面が別アプリ(警告が空でない)
    static func refLessBatchRefusal(_ step: FlowStep, isAndroid: Bool, frontWarning: String) -> String? {
        guard isAndroid, let input = PreFireGuard.refLessInput(step) else { return nil }
        return PreFireGuard.refLessInputRefusal(what: PreFireGuard.refLessVerb(input), frontWarning: frontWarning)
    }

    /// **ref で引いた対象の木が、このセッションが起動したのと別のアプリのもの**のときの注記(座標の警告と同じ文言)。
    /// 新しい木は別アプリの出自なので `verifiedRef` の出自照合は通ってしまう(断りの案内の前半だけ従うと、別アプリのまま ref で撃てる)。
    /// 判定材料は木の `sessionBundleID` だけ = 読みを足さない。システムのダイアログのパッケージは `frontAppWarning` が黙る
    func refFrontAppNote(_ tree: SnapshotResponse?, args: [String: Any]) -> String {
        // appSwitcher を送ったまま(Android は木がアプリのままでも画面はスイッチャー。ref の tap はカードに当たる)
        if switcherOpenedByNavigate.contains(Self.sessionKey(args)) {
            return " (warning: this session sent appSwitcher and has not returned — the screen is probably the app switcher, so"
                + " a tap by ref can land on an app card instead. Check with ft_screenshot, and ft_launch the app to return)"
        }
        guard let launched = launchedBundleIDs[Self.sessionKey(args)], launched != "com.apple.springboard",
              let front = tree?.sessionBundleID, !front.isEmpty else { return "" }
        return Self.frontAppWarning(launched: launched, front: front)
    }

    /// `lastTreeCoverWarning` を、撃つ前の確認として使える形にしたもの(ft_navigate back もここを通る)
    func verifiedTreeCoverWarning(_ driver: AppDriver, args: [String: Any]) async -> String {
        let key = Self.sessionKey(args)
        let warning = Self.lastTreeCoverWarning(lastSnapshots[key])
        // 直近の木の後にこのセッションが操作を撃っていたら、その木のアラート・覆いは閉じた後かもしれない
        // (自分の ft_tap で閉じた直後の座標の手に誤警告が出ていた)。言う前に生で読み直して確かめる
        // (生読み = lastSnapshots・世代を動かさない。読めなければ確かめられないので言う)
        let actedSinceTree = (sessionActionCounts[key] ?? 0) > (refGenerations[key]?.last?.actionCount ?? 0)
        guard !warning.isEmpty, actedSinceTree else { return warning }
        guard let reread = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass) else { return warning }
        return Self.lastTreeCoverWarning(reread)
    }

    /// 直近に読んだ木(古びうる)が、アプリ内アラート・画面の中心を覆うオーバーレイの窓を申告していたら言う。
    /// 座標の操作とスワイプはその手前の面に当たる(背面は動かない)。木は撃つ前に読み直さない = 「直近の木では」と断る
    static func lastTreeCoverWarning(_ tree: SnapshotResponse?) -> String {
        guard let tree else { return "" }
        if let alert = AlertTreeScope.frontInAppAlert(in: tree) {
            return " (warning: the last snapshot showed \(RefGuard.describe(alert)) in front of the app — a touch or swipe"
                + " acts on the alert, not on the screen behind it. Handle the alert first: ft_tap one of its buttons)"
        }
        let centreX = tree.screen.x + tree.screen.width / 2
        let centreY = tree.screen.y + tree.screen.height / 2
        let covering = OverlayWindowOcclusion.resolve(reported: tree.overlayWindowFrames).frames.contains {
            centreX >= $0.x && centreX <= $0.x + $0.width && centreY >= $0.y && centreY <= $0.y + $0.height
        }
        return covering
            ? " (warning: the last snapshot reported an overlay window drawn over the centre of the screen — a touch or swipe"
                + " acts on that overlay, not on the app behind it. Dismiss it first, then read the screen again)"
            : ""
    }

    func coordinateFrontAppWarningFromProbes(_ driver: AppDriver, args: [String: Any], sent: Bool = true) async -> String {
        guard let probed = await frontVerdictFromProbes(driver, args: args) else { return "" }
        return Self.frontAppWarning(probed.verdict, launched: probed.launched, sent: sent)
    }

    /// 前面の判定(`ForegroundState.judge`)と、その基準にした起こしたアプリ。起こしていなければ nil
    func frontVerdictFromProbes(_ driver: AppDriver, args: [String: Any]) async -> (launched: String, verdict: ForegroundVerdict)? {
        guard let launched = launchedBundleIDs[Self.sessionKey(args)] else { return nil }
        var facts = ForegroundFacts(launched: launched, sessionBundleID: launched)
        if let android = driver as? AndroidDriver {
            facts.shadeHoldsInputFocus = await Self.shadeProbe(android)
            if facts.shadeHoldsInputFocus.value == true {
                facts.keyguardShowing = await lockedFact(keyguard: await ForegroundState.keyguardProbe(android),
                                                         suspectsShade: true, args: args)
            }
        }
        else { facts.covering = await ForegroundState.coveringProbe(driver) }   // iOS: SpringBoard の覆い(通知センター・スイッチャー等)
        facts.front = await ForegroundState.frontProbe(driver)
        return (launched, ForegroundState.judge(facts))
    }

    /// 前面の判定の文言(座標の警告・ref なし入力の断りが共有)。言うことが無い判定は空
    static func frontAppWarning(_ verdict: ForegroundVerdict, launched: String, sent: Bool) -> String {
        let acted = sent ? "acted on" : "would act on"
        switch verdict {
        case .covered(.shade):
            return " (warning: the notification shade or quick settings is open over \(launched) (the app this session launched)"
                + " — this \(acted) the shade, not the app. ft_navigate back closes it and keeps the app's state"
                // ロック画面の窓も入力フォーカスを持つので、シェードと分けられない(解除が先)
                + " (if back changes nothing, this is the lock screen: unlock the device first),"
                + " or ft_snapshot to see what is on screen)"
        case .locked:
            return " (warning: the lock screen is up over \(launched) (the app this session launched)"
                + " — this \(acted) the lock screen, not the app. The tool cannot enter a PIN, pattern or password:"
                + " unlock the device by hand, then ft_launch \(launched) with resume: true)"
        case .covered(let surface):
            return " (warning: \(Self.coveringSurfaceName(surface)) is drawn over \(launched) (the app this session launched)"
                + " — this \(acted) that surface, not the app. Dismiss it first (swipe up from the bottom edge, or"
                + " ft_navigate home), or ft_snapshot to see what is on screen)"
        case .otherApp(let name?):
            return frontAppWarning(launched: launched, front: name, sent: sent)
        default:
            return ""
        }
    }

    /// 操作の後で、前面がアプリを離れていたら事実として言う(ft_gesture と ft_long_press が共有。
    /// 画面の端から始めた指は OS のジェスチャ(戻る・ホーム・シェード)として取られうる)。
    /// 撃つ前の警告(`coordinateFrontAppWarning`)が既に言っているときは重ねない(`alreadyWarned`)
    func leftAppAfterGestureNote(_ driver: AppDriver, args: [String: Any], alreadyWarned: Bool) async -> String {
        guard !alreadyWarned, let launched = launchedBundleIDs[Self.sessionKey(args)] else { return "" }
        var facts = ForegroundFacts(launched: launched, sessionBundleID: launched)
        if let android = driver as? AndroidDriver {
            facts.shadeHoldsInputFocus = await Self.shadeProbe(android)
            if facts.shadeHoldsInputFocus.value == true {
                facts.keyguardShowing = await lockedFact(keyguard: await ForegroundState.keyguardProbe(android),
                                                         suspectsShade: true, args: args)
            }
        }
        else { facts.covering = await ForegroundState.coveringProbe(driver) }   // iOS
        facts.front = await ForegroundState.frontProbe(driver)
        switch ForegroundState.judge(facts) {
        case .covered(.shade):
            return " (warning: after the gesture the notification shade or quick settings was open over \(launched)"
                + " — a touch that starts at the top edge can be taken as the shade gesture. Start the gesture clear of the"
                + " screen edge; ft_navigate back closes the shade)"
        case .locked:
            return " (warning: after the gesture the lock screen was up over \(launched) — the screen is locked"
                + " (the tool cannot enter a PIN, pattern or password): unlock the device by hand, then ft_launch \(launched) with resume: true)"
        case .covered(let surface):
            return " (warning: after the gesture \(Self.coveringSurfaceName(surface)) was drawn over \(launched)"
                + " — a touch that starts at a screen edge can be taken as a system gesture (the notification centre from the top,"
                + " Control Center from the corner, the switcher from the bottom). Start the gesture clear of the screen edge;"
                + " dismiss the surface first (swipe up from the bottom edge, or ft_navigate home))"
        case .otherApp(let front?):
            return " (warning: after the gesture \(front) was in front, not \(launched) — a touch that starts"
                + " at a screen edge can be taken as a system gesture (back / home / the shade). Start the gesture"
                + " clear of the screen edge, or ft_launch \(launched) to come back)"
        default:
            return ""
        }
    }

    /// 座標の操作が画面の範囲を知るための screen。直近の木があればそれ(追加の読みは払わない)、
    /// 無ければ控え(`knownScreens`)、それも無ければ**1枚生読みして控える**(セッション最初の
    /// 座標操作だけ。読めなければ nil = 撃つ側)。**生読み = 世代を作らない**(knownScreens の doc)。
    /// 回転・開閉を送った後は、次に木を採るまで直近の木の screen を使わない(`forgetScreenSize`)
    func coordinateScreen(_ driver: AppDriver, args: [String: Any]) async -> FTRect? {
        let key = Self.sessionKey(args)
        if sessions[key]?.screenNewerThanTree != true, let screen = lastSnapshots[key]?.screen { return screen }
        if let screen = knownScreens[key] { return screen }
        guard let screen = (try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass))?.screen
        else { return nil }
        knownScreens[key] = screen
        return screen
    }

    /// 画面の大きさが変わりうる手(回転・開閉)を**送る前に**呼ぶ(届いたか分からない失敗・その後の木の読みの失敗でも、古い大きさで座標を
    /// 判定しない)。木は残す(ref の当て直しと前後の比較に要る)
    func forgetScreenSize(args: [String: Any]) {
        let key = Self.sessionKey(args)
        knownScreens[key] = nil
        sessions[key, default: DeviceSession()].screenNewerThanTree = true
    }
}

extension MCPServer {
    /// scrollFrame に ref で渡された要素が `scrollable` を申告していないときの但し書き。
    /// **セレクタ依存の本文であって木だけから決まる注記ではないので NoteCatalog には登録しない**
    /// (multiMatchHint と同じ扱い)
    static func scrollFrameNotDeclaredScrollableNote(_ found: ElementInfo) -> String {
        " (the swipe area was taken from [\(found.ref)] \(RefGuard.describe(found))'s frame"
            + " (\(Int(saturating: found.frame.x)),\(Int(saturating: found.frame.y))"
            + " \(Int(saturating: found.frame.width))x\(Int(saturating: found.frame.height)));"
            + " it does not declare itself scrollable, so the gesture is a plain drag inside"
            + " that rectangle)"
    }

    /// `[n]` だけで選ぶ(`>>` のスコープ無し)セレクタへの注記。位置は探索のスワイプのたびに別の要素を指す。
    /// 断らない(画面が動かない対象なら通る)。該当しなければ空
    static func positionalSelectorNote(selector: FTSelector, selectorText: String) -> String {
        guard selector.primary.hasUnscopedOrdinal else { return "" }
        return "note: \"\(selectorText)\" picks by position, which changes as the list moves —"
            + " scroll to an #id or a label instead.\n"
    }
}
