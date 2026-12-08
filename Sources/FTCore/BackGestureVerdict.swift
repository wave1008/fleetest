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

/// DSL の back() から in-app の申告の照会をドライバ(XCUITest の BridgeClient.back)へ運び、左端のドラッグを撃たなかった事実を受け取る
/// TaskLocal(`SettleOverride` と同じく AppDriver のシグネチャを変えない経路)。箱は back() 1回ごとに作る。
/// **照会はドライバが撃つ相手の木を読んだ後に呼ぶ**(DSL が先に読むと、launchApp() 直後で in-app の木が要素 0・RN の native-stack も
/// まだ窓に載らず空 = unknown で撃ち、約 0.2 秒後に描かれた行を押した。E2EY-RN の最初の画面で 3/3)。戻るボタンがあれば照会せずに押す
public final class BackGestureGate: Sendable {
    @TaskLocal public static var current: BackGestureGate?
    private let probe: @Sendable () async -> BackGestureVerdict
    private let skipped = LockedValue(false)
    public init(probe: @escaping @Sendable () async -> BackGestureVerdict) { self.probe = probe }
    /// 照会して「無い」なら撃たなかったことを控えて true(呼び手は撃たずに戻る)
    public func skipsDrag() async -> Bool {
        guard await probe() == .absent else { return false }
        skipped.withLock { $0 = true }
        return true
    }
    public var skippedDrag: Bool { skipped.withLock { $0 } }
}
