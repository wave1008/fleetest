// 枠なしの既定の払いが何も動かさなかったとき、画面で唯一のその軸の scroll 容器の中で払い直す口の判定。
// 探索(`StepExecutor.search`)と端送り(`sendToEdge`)が共有する(別々に判定を持たない)

import Foundation

enum ContainerRedirect {
    /// 払い直す先の容器(無ければ nil)。条件: まだ払い直していない・中身が1度も動いていない・枠の指定が無い・関所を外した探索でない・
    /// キーボードが出ていない・払う軸に動かせる容器(入力欄を除く)がちょうど1つ。複数なら当てずっぽうに選ばない(別の一覧を動かす)
    static func target(in snapshot: SnapshotResponse, step: FlowStep, vertical: Bool, alreadyTried: Bool, contentEverMoved: Bool,
                       liftedModal: Bool) -> ElementInfo? {
        guard !alreadyTried, !contentEverMoved, !liftedModal, step.scrollFrame == nil, step.scrollFrameRect == nil,
              !KeyboardWait.isShown(snapshot) else { return nil }
        return ContainerGeometry.uniqueListContainer(in: snapshot, vertical: vertical)
    }

    /// 端送りの既定の払い(ブリッジのストロークは画面の中心から)が、唯一の容器の外から始まるか。中なら払い直しは同じ所を払うだけ
    static func edgeStartMissed(_ container: FTRect, screen: FTRect) -> Bool {
        let x = screen.x + screen.width / 2, y = screen.y + screen.height / 2
        return !(x >= container.x && x < container.x + container.width && y >= container.y && y < container.y + container.height)
    }

    /// 端送りの払い直しは、容器が**その向きへまだ送れると申告している**ときだけ(Android の scrollActions)。申告の無い構成(iOS)・端と申告した容器は
    /// 払い直さない = 本当に端に居る一覧の中を全力で払うと、上端では引っ張って更新が走り、値の部品(NumberPicker)なら値を回す
    static func declaresItCanMove(_ container: ElementInfo, finger: FTSwipeDirection) -> Bool {
        container.scrollActions != nil && !ScrollActionAvailability.atEdge(scrollActions: container.scrollActions, forSwipe: finger)
    }

    /// 払い直しで動いたときに残す注記(探索と端送りで同じ言い方)
    static func note(vertical: Bool) -> String {
        "the default swipe moved nothing, so the swipes were sent inside the only \(vertical ? "vertically" : "horizontally")"
            + " scrollable area on screen instead (pass scrollFrame: to do this from the first swipe)"
    }
}
