// iOS の back() が左端のドラッグへ落ちる前に、「この画面に戻る身振りが無い」と肯定的に言えるかを決める(DR-294)。
// 材料は in-app ブリッジの GET /backgesture(BackGestureFactsResponse)。**無いと言うのは、戻る仕組みが見つかって全部オフのときだけ**。
// 仕組みが1つも見つからない・Flutter の面がある・申告が無い(XCUITest だけ・旧ブリッジ)は unknown = 今までどおり撃つ
// (撃たない側へ倒すと、木から見分けられない戻れる画面の back() が全部効かなくなった = DR-292)。
// 実測(iOS 27.2・E2EY の最初の画面 → 1画面進んだ後): CMP = 左端の認識器 enabled 0 → 1 / RN(native-stack)= スタックの深さ 1 → 2
// (左端の自前の認識器は根でも enabled = スタックと同じ delegate)/ SwiftUI = 深さ 1 → 2 / Flutter = UIKit 側に何も無い。
// **delegate の gestureRecognizerShouldBegin を呼んで決めない** —— SwiftUI・RN とも根で YES を返した(実際には戻らない)

import Foundation

public enum BackGestureVerdict: Equatable, Sendable {
    case present
    case absent
    case unknown

    /// 木に戻るボタンがあっても「戻る先が無い」と言えるか = 見えるナビゲーションの積みが在って全部深さ 1 以下。
    /// 申告が無い・積みが無い(自前の戻るボタン)・Flutter の面は false
    public static func isAtStackRoot(_ facts: BackGestureFactsResponse?) -> Bool {
        guard let facts, !facts.flutterSurface, !facts.stacks.isEmpty else { return false }
        return facts.stacks.allSatisfy { $0.depth <= 1 }
    }

    /// 木に戻るボタンが無い(要素 0 の木は読めていないので false)
    public static func lacksBackButton(_ tree: SnapshotResponse) -> Bool {
        !tree.elements.isEmpty && !tree.elements.contains { $0.identifier == "BackButton" && $0.type == "button" }
    }

    public static func judge(_ facts: BackGestureFactsResponse?) -> BackGestureVerdict {
        guard let facts, !facts.flutterSurface else { return .unknown }
        if facts.stacks.contains(where: { $0.depth >= 2 && $0.popEnabled }) { return .present }
        for edge in facts.leftEdgeRecognizers where edge.enabled {
            // スタックに結び付く認識器はそのスタックの pop(深さ 2 以上で有効なスタックは上で present)。結び付かない有効な認識器は
            // 何を裁くか分からない(CMP の戻る身振り・ドロワー等)= 戻れるかもしれない
            guard let index = edge.stack, facts.stacks.indices.contains(index) else { return .present }
        }
        if facts.stacks.isEmpty && facts.leftEdgeRecognizers.isEmpty { return .unknown }
        return .absent
    }
}

/// DSL の back() から in-app の申告の照会をドライバ(XCUITest の BridgeClient.back)へ運び、撃たなかった事実を受け取る
/// TaskLocal(`SettleOverride` と同じく AppDriver のシグネチャを変えない経路)。箱は back() 1回ごとに作る。
/// **照会はドライバが撃つ相手の木を読んだ後に呼ぶ**(DSL が先に読むと、launchApp() 直後で in-app の木が要素 0・RN の native-stack も
/// まだ窓に載らず空 = unknown で撃ち、約 0.2 秒後に描かれた行を押した。E2EY-RN の最初の画面で 3/3)。
/// 戻るボタンがある画面は `stackAtRoot`、無い画面は `probe` を聞く
public final class BackGestureGate: Sendable {
    @TaskLocal public static var current: BackGestureGate?
    private let probe: @Sendable () async -> BackGestureVerdict
    private let stackAtRoot: @Sendable () async -> Bool
    private let skipped = LockedValue(false)
    private let recorded = LockedValue(BackFiredFacts())
    /// `stackAtRoot` の既定は「言えない」= 戻るボタンは押す
    public init(probe: @escaping @Sendable () async -> BackGestureVerdict,
                stackAtRoot: @escaping @Sendable () async -> Bool = { false }) {
        self.probe = probe
        self.stackAtRoot = stackAtRoot
    }
    /// 木の戻るボタンを押さないと決めたら、撃たなかったことを控えて true
    public func skipsBackButton() async -> Bool {
        guard await stackAtRoot() else { return false }
        recorded.withLock { $0.stackAtRoot = true }
        skipped.withLock { $0 = true }
        return true
    }
    /// 照会して「無い」なら撃たなかったことを控えて true(呼び手は撃たずに戻る)。照会の答えは足跡のために控える
    public func skipsDrag() async -> Bool {
        let verdict = await probe()
        recorded.withLock { $0.verdict = verdict }
        guard verdict == .absent else { return false }
        skipped.withLock { $0 = true }
        return true
    }
    public var skippedDrag: Bool { skipped.withLock { $0 } }

    /// back() が実際に撃ったもの(足跡 `back-fired` の材料。判定には使わない)。ドライバ(`BridgeClient.back`)が撃った直後に呼ぶ
    public func recordFired(_ fired: BackFiredFacts.Fired, backButton: FTRect?, drag: (from: BackFiredFacts.Point, to: BackFiredFacts.Point)? = nil) {
        recorded.withLock {
            $0.fired = fired
            $0.backButton = backButton
            $0.dragFrom = drag?.from
            $0.dragTo = drag?.to
        }
    }
    public var firedFacts: BackFiredFacts { recorded.withLock { $0 } }
}

/// back() が撃ったものと、その判断に使った材料(足跡 `back-fired`)。記録だけで判定には使わない
public struct BackFiredFacts: Equatable, Sendable {
    public enum Fired: String, Sendable {
        case tapBackButton = "tap-back-button"
        case drag
        case none
    }
    public struct Point: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }
    public var fired: Fired?
    public var backButton: FTRect?
    /// in-app の戻る身振りの照会の答え。戻るボタンがあって照会しなかった回は nil
    public var verdict: BackGestureVerdict?
    /// 戻るボタンがあったが、積みが根だと言えたので押さなかった
    public var stackAtRoot = false
    public var dragFrom: BackFiredFacts.Point?
    public var dragTo: BackFiredFacts.Point?

    public init() {}

    /// 撃つ経路を通らなかった(ドライバが記録しなかった)回は nil = 足跡を残さない
    public var traceFacts: [String: String]? {
        guard let fired else { return nil }
        var facts = ["fired": fired.rawValue, "backButton": StepTraceFormat.frame(backButton),
                     "gate": verdict.map(Self.name) ?? "not-asked"]
        if stackAtRoot { facts["stackAtRoot"] = "true" }
        if let dragFrom, let dragTo {
            facts["dragFrom"] = "\(StepTraceFormat.number(dragFrom.x)),\(StepTraceFormat.number(dragFrom.y))"
            facts["dragTo"] = "\(StepTraceFormat.number(dragTo.x)),\(StepTraceFormat.number(dragTo.y))"
        }
        return facts
    }

    private static func name(_ verdict: BackGestureVerdict) -> String {
        switch verdict {
        case .present: return "present"
        case .absent: return "absent"
        case .unknown: return "unknown"
        }
    }
}
