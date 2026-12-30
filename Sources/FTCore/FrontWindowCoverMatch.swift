import Foundation

/// XCUITest の木で見つけた要素を、アプリの手前の別ウィンドウが覆っているか。XCUITest は、手前のウィンドウのアクセシビリティ要素の無い所
/// (バナーの地の面)の下の要素も木に残し、押せるとも答える。
/// 材料は in-app の申告(`FrontWindowCover.elements` = 手前のウィンドウが中心のタッチを受けるので木から落とした要素)だけ。**ウィンドウの枠だけでは
/// 決めない**: 素通しの全画面のウィンドウにカードだけが載る形で、カードの脇の見えている要素まで断る。WebView の中は `WebPageCover`
enum FrontWindowCoverMatch {
    /// `pressPoint`: 中心でない点(XCTest の押す点)を押すとき。中心が覆われていても、点が覆ったウィンドウの枠の外なら押せる
    static func isCovered(_ target: ElementInfo, page: SnapshotResponse, pressPoint: (x: Double, y: Double)? = nil) -> Bool {
        guard target.inOverlayWindow != true, let cover = page.coveredByFrontWindow,
              cover.elements.contains(where: { isSame($0, target) }) else { return false }
        guard let point = pressPoint else { return true }
        return cover.frames.contains { $0.containsClosed(x: point.x, y: point.y) }
    }

    /// 中心が覆われた要素の、中心でない `point` へのタッチも手前のウィンドウが受けるか。素通しの全画面のウィンドウにカードだけが載る形では
    /// ウィンドウの枠(画面全体)で決められないので、アプリの当たり判定に聞く。裏の要素の ref が「手前のウィンドウの裏」と答えない点は裏へ届く。
    /// 裏の要素が ref の中に居るかは、覆われていると分かっている中心で同じ ref を聞いて確かめる(居なければ答えから言えない = 枠のまま)
    static func pointIsCovered(_ target: ElementInfo, point: (x: Double, y: Double), page: SnapshotResponse,
                               ask: (_ x: Double, _ y: Double, _ refs: [Int]) async -> TouchLandsResponse?) async -> Bool {
        guard isCovered(target, page: page, pressPoint: point) else { return false }
        let refs = page.elements.filter { $0.inOverlayWindow != true }.map(\.ref)
        guard !refs.isEmpty, await ask(target.frame.centerX, target.frame.centerY, refs)?.behindWindow?.isEmpty == false,
              let answer = await ask(point.x, point.y, refs) else { return true }
        return answer.behindWindow?.isEmpty == false
    }

    /// 2つのブリッジの木の同じ要素か。枠と型は木ごとに少し違いうるので、名前が一致すれば互いの中心を含むことだけを見る(同じ名前の別の行を分ける)。
    /// どちらかに名前が無ければ、型と枠(1pt)で決める
    private static func isSame(_ dropped: FrontWindowCover.Element, _ target: ElementInfo) -> Bool {
        guard dropped.frame.containsClosed(x: target.frame.centerX, y: target.frame.centerY),
              target.frame.containsClosed(x: dropped.frame.centerX, y: dropped.frame.centerY) else { return false }
        let ids = (dropped.identifier ?? "", target.identifier ?? ""), labels = (text(dropped.label), text(target.label))
        if !ids.0.isEmpty, ids.0 == ids.1 { return true }
        if !labels.0.isEmpty, labels.0 == labels.1 { return true }
        guard (ids.0.isEmpty && labels.0.isEmpty) || (ids.1.isEmpty && labels.1.isEmpty) else { return false }
        return dropped.type.lowercased() == target.type.lowercased() && ElementCorrespondence.near(dropped.frame, target.frame)
    }

    private static func text(_ label: String?) -> String {
        FlowMatchMode.normalizeInvisibleCharacters(label ?? "").filter { !$0.isWhitespace }
    }
}
