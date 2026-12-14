// OwnDialogWindows.swift
// Android の「対象アプリ自身のダイアログの窓」の行の書式(`AndroidForegroundWindows` が書き、ここが読む)と、その行からの絞り込み・名指し(純粋関数)。
// DSL・MCP・失敗の証跡が共有する。書式は片方だけ変えない

import Foundation

public enum OwnDialogWindows {

    /// `AndroidForegroundWindows.ownDialogs` が窓の名前に付ける語尾(片方だけ変えない)
    public static let marker = "(the app's own dialog window)"

    /// 窓の行に埋める矩形の印(`[frame l,t wxh] ` / 枠の外の触れを受けない窓は `[frame l,t wxh not-touch-modal] `)。矩形が読めない窓は空
    /// (= 位置は不明)。`frame(in:)` / `isNotTouchModal(in:)` が読む(片方だけ変えない)
    public static func frameText(_ frame: FTRect?, notTouchModal: Bool = false) -> String {
        guard let f = frame else { return "" }
        return "[frame \(Int(saturating: f.x)),\(Int(saturating: f.y)) \(Int(saturating: f.width))x\(Int(saturating: f.height))\(notTouchModal ? notTouchModalMarker : "")] "
    }

    static let notTouchModalMarker = " not-touch-modal"

    static func isNotTouchModal(in line: String) -> Bool { line.contains(notTouchModalMarker + "] ") }

    static func frame(in line: String) -> FTRect? {
        guard let open = line.range(of: "[frame "), let close = line.range(of: "] ", range: open.upperBound..<line.endIndex)
        else { return nil }
        let body = line[open.upperBound..<close.lowerBound].replacingOccurrences(of: notTouchModalMarker, with: "")
        let numbers = body.split(whereSeparator: { !($0.isNumber || $0 == "-") }).compactMap { Double($0) }
        guard numbers.count == 4 else { return nil }
        return FTRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    /// **失敗した操作の点が、自分の窓の矩形の外に落ちるなら、その窓は「操作を吸った」候補から外す**(カーソルのつまみのような小さな子の窓
    /// を、ダイアログと数えて警告していた)。**外すのは「点が矩形の外 かつ その窓が NOT_TOUCH_MODAL」のときだけ**:
    /// touch modal の窓(AlertDialog 等)は枠の外の触れも受けるので、点が外でも残す。**点が無い失敗(type の断り)では
    /// NOT_TOUCH_MODAL の窓を言わない**(矩形の中の触れしか受けない窓が吸ったとは言えない)。矩形・flags の読めない窓・自分の窓でない行は残す
    public static func linesLandedOn(_ lines: [String], point: (x: Double, y: Double)?) -> [String] {
        lines.filter { line in
            // NOT_TOUCH_MODAL の窓(カーソルのつまみ・PopupWindow)は自分の矩形の中の触れしか受けない = 点が無い失敗(type の断り)では
            // 吸ったと言えないので言わない。touch modal の窓(AlertDialog 等)は枠の外の触れも受けるので、点に関わらず言う
            guard line.hasSuffix(marker), isNotTouchModal(in: line) else { return true }
            guard let point else { return false }
            guard let frame = Self.frame(in: line) else { return true }
            return point.x >= frame.x && point.x <= frame.x + frame.width && point.y >= frame.y && point.y <= frame.y + frame.height
        }
    }

    /// **対象アプリ自身のダイアログが手前にあるとき、見つからない失敗で待ちを勧めず、そのダイアログを名指す**(ダイアログの窓は
    /// 木に載らず、裏の要素が解決できない = 待っても出ない = `waitSeconds:` を勧めない)。申告が無い・引けないときは nil(呼び手の既定の文)。
    /// 「裏にある」とは言い切らない(木は窓を跨いで読まれるので、対象がダイアログの中にある場合もある)。
    /// `windows` は呼び手が絞った行(点の無い失敗は `namedWithoutPoint`・操作を吸った窓は `linesLandedOn(point:)`)
    static func hint(windows: [String]) -> String? {
        let own = windows.filter { $0.hasSuffix(marker) }
        guard !own.isEmpty else { return nil }
        return " — the app's own dialog window is in front of the screen (\(own.joined(separator: ", ")))"
            + FailureTextLayout.remedyLine("If the target is behind it, close the dialog first — waiting will not bring back what is behind it")
    }

    /// 前面の窓の申告(`AndroidForegroundWindows.query` の行)のうち、**点を持たない問いで名指してよい**対象アプリ自身のダイアログの窓
    /// (枠の外の触れも受ける窓だけ。NOT_TOUCH_MODAL のカーソルのつまみ・PopupWindow は外す = `linesLandedOn(point: nil)`)。
    /// 探索の関所(`ownDialogSearchGate` の入口)と MCP の一致なしの断り(`MCPServer.ownDialogMissMessage`)が共有する(文言は呼び手ごと)
    public static func namedWithoutPoint(_ windows: [String]) -> [String] {
        linesLandedOn(windows, point: nil).filter { $0.hasSuffix(marker) }
    }
}
