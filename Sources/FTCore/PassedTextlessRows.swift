// 文字で探す探索が通り過ぎた、文字を一度も読めていない行の控え(`notExist(…, scroll:)` が「無い」を結論しない材料)。
// Compose の iOS の木は、窓の外へ出た行を id と枠だけ残して文字を消す。1本で窓を超えて動くと、その行は窓の中で一度も読まれないまま通り過ぎる

import Foundation

struct PassedTextlessRows {
    /// 窓の中で読んだ・文字つきで読んだ・探索の始めから窓の手前に居た(= この向きの探索の範囲の外)行の id
    private var settled: Set<String> = []
    private var passed: [String] = []
    private var started = false
    private var lastWindow: FTRect?
    /// 動かなかった物の鍵(一覧の外の固定の見出し等)。行が動いた読みでだけ採り直す: 動かない読みでは行の中の文字も入るので採らず、空にも戻さない
    /// (端の確かめは必ず動かない読みになる。戻すと見出しの裏の行が「読めた」になる)
    private var fixed: Set<String> = []

    /// 通り過ぎた後も文字を読めていない行の id(見た順)
    var unread: [String] { passed.filter { !settled.contains($0) } }

    /// 窓の中で見た行の id。逆向きの読み直しが、通り過ぎた行を全部読めたかを確かめる(窓の外で文字が枠に入った行は、開くヘッダの文字かもしれない)
    private(set) var seenInWindow: Set<String> = []

    /// 探索の読み1回を足す。`window` が分からない読み(動いた行が無い等)は、分かった最後の窓で見る。初めて分かった回は前の読みから足す
    mutating func read(_ now: SnapshotResponse, after previous: SnapshotResponse?, finger: FTSwipeDirection, window: FTRect?) {
        lastWindow = window ?? lastWindow
        guard let lastWindow else { return }
        if let previous, ScrollTravel.anyRowMoved(previous, now) { fixed = ScrollTravel.unmoved(previous, now) }
        if !started, let previous { read(previous, window: lastWindow, finger: finger, fixed: fixed) }
        read(now, window: lastWindow, finger: finger, fixed: fixed)
    }

    /// 読み1回を足す。`window` = 払っている一覧の見えている枠。木で1つに決まる id の付いた行だけを数える(無い行は前後の読みで同じ行と言えない)。
    /// 窓の中で見た行は文字が無くても読んだ側(元から文字の無いアイコン)。`fixed` = 動かなかった物の鍵(`ScrollTravel.unmoved`)
    mutating func read(_ snapshot: SnapshotResponse, window: FTRect, finger: FTSwipeDirection, fixed: Set<String> = []) {
        let vertical = finger == .up || finger == .down
        let textless = ScrollTravel.emptiedRefs(snapshot, snapshot, vertical: vertical, fixed: fixed) { e in
            vertical ? e.frame.centerX >= window.x && e.frame.centerX <= window.x + window.width
                : e.frame.centerY >= window.y && e.frame.centerY <= window.y + window.height
        }.0
        var count: [String: Int] = [:]
        for e in snapshot.elements { if let id = e.identifier, !id.isEmpty { count[id, default: 0] += 1 } }
        for e in snapshot.elements {
            guard let id = e.identifier, count[id] == 1 else { continue }
            if window.containsClosed(x: e.frame.centerX, y: e.frame.centerY) { seenInWindow.insert(id) }
            guard textless.contains(e.ref), !window.containsClosed(x: e.frame.centerX, y: e.frame.centerY) else {
                settled.insert(id)
                continue
            }
            let behind: Bool = switch finger {
            case .up: e.frame.centerY < window.y
            case .down: e.frame.centerY > window.y + window.height
            case .left: e.frame.centerX < window.x
            case .right: e.frame.centerX > window.x + window.width
            }
            guard behind else { continue }
            if !started { settled.insert(id) } else if !passed.contains(id) { passed.append(id) }
        }
        started = true
    }
}
