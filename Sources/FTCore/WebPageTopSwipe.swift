// Android の Web のページが先頭に居るときの、枠なしの上向きの探索の払い。既定の始点はページの上に落ち、ページは
// もう動かないので引っ張って更新になる(押した結果・入力が消える)。ページの内側に送れる枠が1つだけあり、始点がその外なら枠の中を払う
// (人は動く方を送る)。枠も先頭まで来ていれば、枠の中の払いもページへ渡って同じ更新になる = 害は既定の払いと同じで増えない

import Foundation

enum WebPageTopSwipe {
    /// 払う先の枠(画面で切る)。無ければ nil = 既定の払い(始点がもう枠の中の回を含む)
    static func innerArea(in snapshot: SnapshotResponse, isAndroid: Bool, finger: FTSwipeDirection, intent: FTSwipeIntent,
                          pageReportIsStale: () -> Bool) -> FTRect? {
        guard isAndroid, finger == .down, let area = soleArea(in: snapshot, pageReportIsStale: pageReportIsStale) else { return nil }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
        return area.containsClosed(x: start.x, y: start.y) ? nil : area
    }

    /// 下向きの探索(枠なし)の逆走査の相手。`chosen` がページで、既定の払いの始点が内側のただ1つの枠の中だったなら枠へ替える = 送ったのは枠の中。
    /// ページが先頭かは問わない: 枠の末尾まで来た払いはページへ渡り、ツールバーが縮んで先頭でなくなる。そこでページをなぞると更新になった(Pixel 4a・3a)
    static func sweepArea(_ chosen: FTRect, in snapshot: SnapshotResponse, isAndroid: Bool, intent: FTSwipeIntent,
                          pageReportIsStale: () -> Bool) -> FTRect {
        guard isAndroid else { return chosen }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .up, intent: intent, screen: snapshot.screen)
        let areas = webAreas(in: snapshot)?.areas.compactMap { ScrollGeometry.intersection($0.frame, snapshot.screen) } ?? []
        let swept = areas.count == 1 && areas[0].containsClosed(x: start.x, y: start.y) ? areas[0]
            : soleArea(in: snapshot, pageReportIsStale: pageReportIsStale)
        guard let swept, !TapTargetGeometry.frameContains(swept, chosen) else { return chosen }
        return swept
    }

    /// 先頭に居るページの内側の、縦に送れるただ1つの枠。`pageReportIsStale` = ページの「先頭」の申告が古いと分かっている
    /// (Chrome の a11y は送った後も「上へは動かせない」と言い続ける)。枠の「動かせない」も同じ理由で信じ切れない =
    /// 上へ送れると申告する枠があればそれだけを、無ければ全部を候補にし、1つに決まる回だけ採る。
    /// `scrollable == false` = DOM が「どちらへも動かせない」と答えたページ(画面ちょうどの高さに組んだ作り。a11y は false を送らない)
    private static func soleArea(in snapshot: SnapshotResponse, pageReportIsStale: () -> Bool) -> FTRect? {
        func movable(_ e: ElementInfo) -> Bool { !ScrollActionAvailability.atEdge(scrollActions: e.scrollActions, forSwipe: .down) }
        guard let (page, areas) = webAreas(in: snapshot), 
              page.scrollActions != nil ? !movable(page) : page.scrollable == false else { return nil }
        let candidates = areas.contains(where: movable) ? areas.filter(movable) : areas
        guard candidates.count == 1, !pageReportIsStale() else { return nil }
        return ScrollGeometry.intersection(candidates[0].frame, snapshot.screen)
    }

    /// 画面のただ1つのページと、その内側の縦に送れる枠。ページを包む送れる容器(アプリの中の WebView)がある画面は外側が動きうるので nil
    private static func webAreas(in snapshot: SnapshotResponse) -> (page: ElementInfo, areas: [ElementInfo])? {
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = pages.first,
              DeclaredScrollEdge.enclosingScrollables(of: page, step: FlowStep(action: "scrollTo"), in: snapshot).isEmpty else { return nil }
        let inside = Set(LocatorResolver.descendants(of: page, in: snapshot.elements).map(\.ref))
        return (page, ContainerGeometry.scrollContainers(in: snapshot, vertical: true).filter {
            inside.contains($0.ref) && !TypeReadback.isTextInput($0) && ScrollGeometry.intersection($0.frame, snapshot.screen) != nil
        })
    }
}
