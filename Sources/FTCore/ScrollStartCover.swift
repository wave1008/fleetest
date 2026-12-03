// ScrollStartCover.swift
// 枠なしの払いの始点(ブリッジ既定 = 画面中央)が、全面を覆う押せる要素(ボトムシートの暗幕等)の上に落ちるかの幾何判定

import Foundation

public enum ScrollStartCover {

    /// 全面とみなす余白(画面の各辺からの差。単位は木と同じ)。丸め・システムバーの端数を吸うだけ
    static let fullScreenTolerance: Double = 2

    static func coversScreen(_ f: FTRect, screen: FTRect) -> Bool {
        f.x <= screen.x + fullScreenTolerance && f.y <= screen.y + fullScreenTolerance
            && f.x + f.width >= screen.x + screen.width - fullScreenTolerance
            && f.y + f.height >= screen.y + screen.height - fullScreenTolerance
    }

    /// 木に、全面を覆う押せる要素(`clickable` を申告し scrollable でなく、枠が画面を収める)があるか。シートの暗幕(scrim)の材料
    /// (`SheetGeometry.hasSheetEvidence`)。始点を問わない = `coveringScrim` と違い中央の要素は見ない。`clickable` を申告しないブリッジ(iOS)は false
    public static func hasFullScreenTouchable(in snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains {
            $0.clickable == true && $0.scrollable != true && $0.frame.width > 0 && $0.frame.height > 0
                && coversScreen($0.frame, screen: snapshot.screen)
        }
    }

    /// 画面中央に払いを始めると触れる、**全面を覆う押せる要素**(`clickable` を申告し、枠が画面を収める)。
    /// 中央に**画面より小さい要素が1つでも**・**scrollable を申告する要素が1つでも**あるときは nil(一覧・本文が中央にあれば払いはそちらへ届く = 暗幕ではない)。キーボード表示中も nil。
    /// 型・id・ラベルの名前は見ない(幾何と申告だけ)。`clickable` を申告しないブリッジ(iOS)は nil
    public static func coveringScrim(in snapshot: SnapshotResponse, at point: (x: Double, y: Double)? = nil) -> ElementInfo? {
        let screen = snapshot.screen
        let x = point?.x ?? screen.centerX, y = point?.y ?? screen.centerY
        func coversScreen(_ f: FTRect) -> Bool { Self.coversScreen(f, screen: screen) }
        let atCentre = snapshot.elements.filter {
            $0.frame.width > 0 && $0.frame.height > 0 && $0.frame.containsClosed(x: x, y: y)
        }
        guard !atCentre.contains(where: { !coversScreen($0.frame) }) else { return nil }
        // 中央を含む要素のどれかが scrollable なら暗幕ではない(全画面の ViewPager の中の押せる全画面の画像)
        guard !atCentre.contains(where: { $0.scrollable == true }) else { return nil }
        // キーボード表示中の実際の払いは keyboardSafePath が上の帯へ移すので画面中央を通らない
        guard !KeyboardWait.isShown(snapshot) else { return nil }
        return atCentre.last { $0.clickable == true && coversScreen($0.frame) }
    }

    /// Android ブリッジが path なしの `/swipe` を撃つ始点(距離を送らない = ブリッジ既定。縦 0.7→0.3・横 0.8→0.2。
    /// 同期相手: `AndroidRunner/…/BridgeRouter.java` の swipe の from/to)。端送り(`.edge`)は画面中央から撃つ(`AndroidDriver.edgeStroke`)。
    /// 画面中央で判定すると、シートの中の一覧へ届く探索の払い(始点 0.7)まで暗幕の上と読んだ
    public static func androidDefaultSwipeStart(finger: FTSwipeDirection, intent: FTSwipeIntent,
                                                screen: FTRect) -> (x: Double, y: Double) {
        if intent == .edge { return (screen.centerX, screen.centerY) }
        switch finger {
        case .up: return (screen.centerX, screen.y + screen.height * 0.7)
        case .down: return (screen.centerX, screen.y + screen.height * 0.3)
        case .left: return (screen.x + screen.width * 0.8, screen.centerY)
        case .right: return (screen.x + screen.width * 0.2, screen.centerY)
        }
    }

    /// 始点が**前面の浮いた窓(ダイアログ・メニュー)の外**か。Android の木は前面の窓1枚だけなので、ダイアログが前面のときは木の全要素を
    /// 囲む矩形がダイアログの枠になる。判定は3つの幾何だけ: 囲む矩形が画面の幅に届かない(浮いた窓)・始点がその矩形の外・キーボードが出ていない。
    /// 幅いっぱいの木(WebView の中身が木に無い画面・キーボードで縮んだ窓)は当たらない(固定コーパス 25 画面で当たるのはダイアログとメニューの2画面)。
    /// 窓の外のタッチで閉じるのは Android の AlertDialog の性質で、人の同じ払いでも閉じる = 断らず注記だけ
    public static func startsOutsideFloatingWindow(in snapshot: SnapshotResponse, at point: (x: Double, y: Double)) -> Bool {
        let frames = snapshot.elements.map(\.frame).filter { $0.width > 0 && $0.height > 0 }
        guard !frames.isEmpty, !KeyboardWait.isShown(snapshot) else { return false }
        let minX = frames.map(\.x).min()!, minY = frames.map(\.y).min()!
        let maxX = frames.map { $0.x + $0.width }.max()!, maxY = frames.map { $0.y + $0.height }.max()!
        let screen = snapshot.screen
        guard minX > screen.x + fullScreenTolerance || maxX < screen.x + screen.width - fullScreenTolerance else { return false }
        return point.x < minX || point.x > maxX || point.y < minY || point.y > maxY
    }

    /// 横の払いの始点が、**縦の向きだけを申告する一覧の中の押せる行**の上か。Android の一覧は、横に動かしても指が行の中で離れれば
    /// その行の click になる(プラットフォームの性質。E2E-RN・E2EX-Android の Android で、枠なしの横の払いが行を押して画面が変わった)。
    /// 判定は幾何と申告だけ(行の名前・型を見ない): 始点を含む `clickable` の最小の要素と、その最も近い scrollable の祖先が縦にしか動かないか
    /// (`ContainerGeometry.runsOtherAxis` = 向きの申告 → 内容の広さ → 直下の子の並び。View の RecyclerView は `forward` しか申告しない)。
    /// 軸を言えない祖先・キーボード表示中は言わない。払いは撃つ(断らない)
    public static func rowUnderHorizontalStart(in snapshot: SnapshotResponse, at point: (x: Double, y: Double)) -> ElementInfo? {
        guard !KeyboardWait.isShown(snapshot) else { return nil }
        let rows = snapshot.elements.enumerated().filter { _, e in
            e.clickable == true && e.frame.width > 0 && e.frame.height > 0 && e.frame.containsClosed(x: point.x, y: point.y)
        }
        guard let (index, row) = rows.min(by: { $0.element.frame.width * $0.element.frame.height
                                                 < $1.element.frame.width * $1.element.frame.height }),
              let list = ContainerGeometry.nearestScrollableAncestor(of: row, at: index, in: snapshot.elements),
              ContainerGeometry.runsOtherAxis(list, in: snapshot.elements, vertical: false) else { return nil }
        return row
    }

    public static func rowTapNote(name: String) -> String {
        "the swipe started on \(name) inside a list that scrolls only vertically — a horizontal swipe there can be taken as a tap"
            + " on it; to swipe a horizontal area, name it with scrollFrame:"
    }

    public static func outsideWindowNote() -> String {
        "the swipe started outside the window in front (a dialog or menu smaller than the screen); a touch outside such a window"
            + " can close it — to scroll inside it, name it with scrollFrame:"
    }

    /// 注記の文(英語)。`name` は `TapTargetGeometry.describe` の名指し。払いは撃っている(断らない)
    public static func startNote(name: String) -> String {
        "the swipe started on \(name) — a full-screen touchable; if a sheet or dialog was dismissed, name the list inside it with scrollFrame:"
    }
}
