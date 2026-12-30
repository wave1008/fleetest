import Foundation

/// XCUITest の木で見つけた要素の押す点が、その要素の属するスクロール容器に届かないか。容器の枠の外に出た子は描かれず、UIKit の当たり判定も
/// 容器の外の点を子へ渡さないので、XCTest が押せる(`isHittable`)と答えても、点は容器の外の物(ナビゲーションバー等)が受ける
/// (実測: 横向きの一覧の上端 y=52.3 をまたいだスイッチの中心 y=52 を押すと、切り替わらずに一覧が先頭へ戻った)。
/// 容器は XCUITest の木が `scrollable` と申告した最寄りの祖先だけ(推測した容器では決めない = 容器の無い木・申告しない容器は nil)
enum ScrollContainerTouch {
    enum Miss: Equatable {
        /// 点が容器の枠の外
        case outside(container: FTRect)
        /// 枠の中だが、アプリの当たり判定では容器の外の view が受ける
        case takenByAnother(container: FTRect, receiver: String)
    }

    /// `page` = 直近の in-app の木(`ask` の ref の出どころ)。`ask` が容器の中央で「容器に届く」と答えたときだけ点の答えを使う
    /// (Flutter のセマンティクスの容器のように、中央でも自分が受けない view では、届かない答えから何も言えない)
    static func miss(_ target: ElementInfo, point: (x: Double, y: Double), in elements: [ElementInfo], page: SnapshotResponse,
                     ask: (_ x: Double, _ y: Double, _ refs: [Int]) async -> TouchLandsResponse?) async -> Miss? {
        guard let container = TapTargetGeometry.ancestors(of: target, in: elements).first(where: { $0.scrollable == true }),
              container.frame.width > 0, container.frame.height > 0,
              TapTargetGeometry.isKeptDescendant(target, of: container, in: elements) else { return nil }
        guard container.frame.containsClosed(x: point.x, y: point.y) else { return .outside(container: container.frame) }
        let twins = page.elements.filter { $0.scrollable == true && ElementCorrespondence.near($0.frame, container.frame) }
        guard twins.count == 1, let twin = twins.first,
              await ask(twin.frame.centerX, twin.frame.centerY, [twin.ref])?.lands.contains(twin.ref) == true,
              let answer = await ask(point.x, point.y, [twin.ref]), answer.unresolved.isEmpty,
              let receiver = answer.receiver, !answer.lands.contains(twin.ref) else { return nil }
        return .takenByAnother(container: container.frame, receiver: receiver)
    }
}
