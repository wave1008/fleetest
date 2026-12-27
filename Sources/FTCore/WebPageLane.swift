// ページの真ん中からの払いが何も動かさなかったのに、ページ自身が「まだその向きへ送れる」と答えているときの、払い直しの置き場。
// 指で運ぶ札・手書きの欄・地図のように、払いを自分で受け取る部品(`touch-action: none`・`preventDefault`)が真ん中にあるとこうなる。
// 人が余白から送り直すのと同じに、ページの左右の縁から払う。根拠はページの答えだけ = 答えの無い経路(iOS の xcuitest モード)では払い直さない

import Foundation

enum WebPageLane {
    /// 縁からの距離(pt)。ページの左右の余白(多くは 16 CSS px)の中に収まる値。
    /// Android の戻るの帯(24dp 〜)に掛かるが、帯が取るのは横の払いだけ
    static let insetPt = 8.0

    /// 払い直しの経路(左の縁・右の縁の順)。無ければ空。縦の払いだけ・枠の指定が無い・キーボードが出ていない・
    /// 画面の中心を覆う WebView が1つで、それが `finger` の向きへまだ送れると答えているとき。
    /// 前面の面を外して背面を送っている探索(`liftedModal`)と、開いた面の外から始まる払いは払い直さない(`ContainerRedirect` と同じ)。
    /// `needsAnswer: false` = 答えの無い経路(iOS は `webView` に申告を写さない)でも下へ探す回は払う(「もう送れない」と答えたら払わない。上へは、先頭で引っ張って再読み込みになる)
    static func paths(in snapshot: SnapshotResponse, step: FlowStep, finger: FTSwipeDirection, pointScale: Double,
                      isAndroid: Bool, liftedModal: Bool, needsAnswer: Bool = true) -> [FTSwipePath] {
        guard finger == .up || finger == .down, !liftedModal, step.scrollFrame == nil, step.scrollFrameRect == nil,
              !KeyboardWait.isShown(snapshot) else { return [] }
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = pages.first,
              ContainerRedirect.declaresItCanMove(page, finger: finger) || (!needsAnswer && finger == .up && page.scrollActions == nil),
              !ContainerRedirect.edgeStartMissed(page.frame, screen: snapshot.screen),
              !ContainerRedirect.startsOutsideOpenSurface(page.frame, in: snapshot, finger: finger, vertical: true, isAndroid: isAndroid),
              let area = ScrollGeometry.intersection(page.frame, snapshot.screen) else { return [] }
        let inset = insetPt * pointScale
        guard area.width > inset * 4 else { return [] }
        let low = area.y + area.height * 0.25, high = area.y + area.height * 0.75
        let (from, to) = finger == .up ? (high, low) : (low, high)
        return [area.x + inset, area.x + area.width - inset].map { FTSwipePath(fromX: $0, fromY: from, toX: $0, toY: to) }
    }

    /// ページを短く寄せるドラッグを置く余白(左の縁。`right` = 右の縁)。`area` がページの幅いっぱいで、縦もページの中に収まるときだけ
    /// (内側の枠や、同じ幅のバナーの WebView を中に持つネイティブの一覧を送る手には使わない)。
    /// 真ん中から引くと、写真の比較・地図のような部品が指を取り、ページは動かず部品の値が変わる
    static func margin(of area: FTRect, in snapshot: SnapshotResponse, pointScale: Double, right: Bool) -> FTRect? {
        let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
        guard pages.count == 1, let page = ScrollGeometry.intersection(pages[0].frame, snapshot.screen),
              abs(area.x - page.x) < 1, abs(area.width - page.width) < 1,
              area.y > page.y - 1, area.y + area.height < page.y + page.height + 1 else { return nil }
        let width = insetPt * 2 * pointScale
        guard area.width > width * 2 else { return nil }
        return FTRect(x: right ? area.x + area.width - width : area.x, y: area.y, width: width, height: area.height)
    }

    /// 払いが、ページの内側の送れる枠(長い一覧など)の中身だけを動かしたか。枠の外の、両方の読みに居る物が1つも動いていないこと
    /// (文字だけ変わる物はある: 一覧の読み足しで件数の表示が増える)。
    /// 人は枠の外を払ってページを送り直す。探索は本数を使い切ってからこれを見る = 枠の中の対象を先に探し切る
    static func tookByInnerArea(before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        func place(_ e: ElementInfo) -> String { "\(Int(saturating: e.frame.x)),\(Int(saturating: e.frame.y))" }
        func name(_ e: ElementInfo) -> String { "\(e.type)|" + (e.identifier.flatMap { $0.isEmpty ? nil : "#" + $0 } ?? e.label ?? "") }
        func parts(_ snapshot: SnapshotResponse) -> (areas: Set<String>, inside: Set<String>, outside: [String: [String]])? {
            let pages = snapshot.elements.filter { $0.type.lowercased() == "webview" }
            guard pages.count == 1, let page = pages.first else { return nil }
            let web = LocatorResolver.descendants(of: page, in: snapshot.elements).filter { $0.web == true }
            let areas = web.filter { $0.scrollable == true }
            let inside = Set(areas.flatMap { LocatorResolver.descendants(of: $0, in: snapshot.elements).map(\.ref) })
            return (Set(areas.map { name($0) + place($0) }), Set(web.filter { inside.contains($0.ref) }.map { name($0) + place($0) }),
                    Dictionary(grouping: web.filter { !inside.contains($0.ref) && $0.scrollable != true }, by: name).mapValues { $0.map(place) })
        }
        guard let old = parts(before), let new = parts(after) else { return false }
        let shared = old.outside.keys.filter { new.outside[$0] != nil }
        return !old.areas.isEmpty && old.areas == new.areas && !shared.isEmpty && old.inside != new.inside
            && shared.allSatisfy { old.outside[$0] == new.outside[$0] }
    }

    static let innerNote = "the swipes only scrolled a list inside the page, so the page was then swiped from its edge"
        + " — to scroll the page past that list from the start, move to something after it first, or name the area with scrollFrame:"

    static let note = "a swipe from the middle of the page moved nothing although the page can still scroll"
        + " (a part there takes the finger itself), so the page was swiped from its edge instead"
}
