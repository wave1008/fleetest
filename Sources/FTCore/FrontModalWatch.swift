// 探索でない送り(素の scroll / scrollToEdge / swipe / flick・MCP の ft_swipe)の前に前面にあったダイアログ・シートが、送った後に
// 消えていたかの判定(DR-311)。**送りは撃ったまま・断らない・読みを足さない**: 呼び手が既に読んだ前後の木だけを渡す。
// 判定は1箇所(MCP と DSL で共有)・文言は呼び手が持つ(`StepNote.modalGoneAfterScrollText` / MCP 側の文)。
// 「閉じた」の定義は探索の関所と同じ関数へ委ねる(`ScrollSearchVerdict.modalGone` / `androidCoverGone`)。
// 閉じたのが送りのせいか自分で閉じたのか(タイマー等)は分けられない = 因果を言わず事実だけ(DR-1)

import Foundation

public enum FrontModalWatch {
    /// 送る前に前面にあった覆い。中身は外へ出さない(Android の覆いの型は internal)
    public struct Cover: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case modalScope(ModalScopeCover)
            case android(AndroidSearchCover)
            /// xcuitest の木の alert / アクションシート(`sheet`)。type は `ElementInfo.normalizedType`
            case surface(type: String, frame: FTRect)
        }
        let kind: Kind

        /// 注記・失敗文に差し込む名指し(英語)
        public var describe: String {
            switch kind {
            case .modalScope(let scope):
                return "a modal at " + scope.frames.map { StepTraceFormat.rect($0) }.joined(separator: ", ")
            case .android(let cover):
                return cover.describe
            case .surface(let type, let frame):
                return (type == "sheet" ? "an action sheet" : "an alert") + " at " + StepTraceFormat.rect(frame)
            }
        }

        /// `modal-watch` の足跡の値
        public var traceText: String {
            switch kind {
            case .modalScope(let scope): return "modalScope " + scope.frames.map { StepTraceFormat.frame($0) }.joined(separator: ";")
            case .android(let cover): return cover.traceText
            case .surface(let type, let frame): return type + " " + StepTraceFormat.frame(frame)
            }
        }
    }

    /// 送る前の木(`before`)の前面の覆い。無ければ nil。出どころは構成ごとに別: iOS inapp-boost = ブリッジのモーダルの申告
    /// (`droppedCount > 0` だけ = 関所と同じ)/ Android = 前面の浮いた窓(`ScrollStartCover.floatingWindow`。adb は引かない)/
    /// iOS xcuitest = 木の中の alert・`sheet`(型だけ。木に材料の無い構成(CMP の xcuitest)は nil = 言えない)。
    /// 空の木では言わない。scrollToEdge が上限で抜けたときの後の木は最後の送りの前の読み(読みを足さないので、最後の1本で閉じた回は言わない)
    public static func cover(before: SnapshotResponse, isAndroid: Bool) -> Cover? {
        guard !before.elements.isEmpty else { return nil }
        if let scope = before.modalScope, scope.droppedCount > 0, !scope.frames.isEmpty { return Cover(kind: .modalScope(scope)) }
        if isAndroid {
            // キーボード表示中は言わない: キーボードで縮んだアプリの窓を浮いた窓と読みうる(`startsOutsideFloatingWindow` と同じ除外)
            guard !KeyboardWait.isShown(before) else { return nil }
            if let window = ScrollStartCover.floatingWindow(in: before) { return Cover(kind: .android(.floatingWindow(window))) }
            // 全面の窓(全幅のボトムシート)は浮いた窓にならない: 全面の押せる要素 + `dismiss` の申告の組だけを覆いと読む(全面の押せる要素だけは地図面等も該当)
            return ScrollStartCover.dismissibleFullScreenScrim(in: before).map { Cover(kind: .android($0)) }
        }
        guard let surface = AlertTreeScope.frontInAppAlertAndActionSheet(in: before).first else { return nil }
        return Cover(kind: .surface(type: ElementInfo.normalizedType(surface.type), frame: surface.frame))
    }

    /// 前後の木の両方で前面に覆いがあれば、前の木の覆いを返す(`after` = nil は撃たなかった回 = 前の木だけで言う)
    public static func stillInFront(before: SnapshotResponse, after: SnapshotResponse?, isAndroid: Bool) -> Cover? {
        if let after, cover(before: after, isAndroid: isAndroid) == nil { return nil }
        return cover(before: before, isAndroid: isAndroid)
    }

    /// 前面の覆い(`cover`)が送った後の木(`after`)で閉じたと言えるか。前後でアプリが替わった(`sessionBundleID` が両方あって違う)・
    /// 後の木が空のときは言わない。**閉じたと言うのは、覆いの裏の要素が木に戻ったときだけ**(申告のある形の証拠は `modalGone`)
    public static func gone(_ cover: Cover, before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        guard !after.elements.isEmpty else { return false }
        if let a = before.sessionBundleID, let b = after.sessionBundleID, a != b { return false }
        switch cover.kind {
        case .modalScope(let scope):
            return ScrollSearchVerdict.modalGone(start: scope, startElements: before.elements, now: after)
        case .android(let android):
            return ScrollSearchVerdict.androidCoverGone(android, now: after)
        case .surface(let type, let frame):
            let stillThere = AlertTreeScope.frontInAppAlertAndActionSheet(in: after)
                .contains { ElementInfo.normalizedType($0.type) == type }
            guard !stillThere else { return false }
            return after.elements.contains { e in
                e.frame.width > 0 && e.frame.height > 0 && !TapTargetGeometry.contains(frame, e.frame)
            }
        }
    }

    /// `cover` と `gone` を続けた形。閉じていれば送る前の覆いを返す
    public static func closed(before: SnapshotResponse, after: SnapshotResponse, isAndroid: Bool) -> Cover? {
        guard let cover = cover(before: before, isAndroid: isAndroid), gone(cover, before: before, after: after) else { return nil }
        return cover
    }
}

extension StepExecutor {
    /// 探索でない送りの前後の木(どちらも既に読んだもの)を比べ、前面の覆いが消えていたら注記を `notes` に足す。
    /// 木が片方でも無いとき(`settle: false` の最後の送り等)は何も言わない。**読みを足さない・送りを断らない**(DR-311)
    func noteModalGoneAfterPlainSend(before: SnapshotResponse?, after: SnapshotResponse?, into notes: inout [String]) {
        guard let before, let after, let cover = FrontModalWatch.closed(before: before, after: after, isAndroid: isAndroid) else { return }
        trace(.modalWatch, facts: ["at": "plain-scroll", "cover": cover.traceText,
                                   "dropped": after.modalScope.map { String($0.droppedCount) } ?? "none"])
        noteCodesThisStep.insert(.modalGoneAfterScroll)
        notes.append(StepNote.modalGoneAfterScrollText(describing: cover.describe))
    }
}
