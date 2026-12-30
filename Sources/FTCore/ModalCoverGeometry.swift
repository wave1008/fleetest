// ModalCoverGeometry.swift
// ブリッジが申告したモーダルの枠(`modalScope`)と手前の覆いに対する幾何(スコープの容器がモーダルの中か・裏の物を枠が覆うか・探索の向きで覆いから離れるか)

import Foundation

enum ModalCoverGeometry {
    /// ロケータのスコープの最内の容器が木に在り、`modalScope` の枠の中にあるか。モーダルの外は木から外されているので、
    /// 木に残った容器はモーダルの中(か、その枠と同じ大きさの祖先)= 裏の対象は容器の中に入りえない。型名・ラベルでは決めない
    static func scopeContainerIsInModal(_ step: FlowStep, _ snapshot: SnapshotResponse?) -> Bool {
        guard let snapshot, hasModalScope(snapshot), let modal = snapshot.modalScope,
              let scope = step.locator?.scope, !scope.isEmpty else { return false }
        var pool = snapshot.elements
        var container: ElementInfo?
        for locator in scope {
            guard let (found, _) = LocatorResolver.matchDetailed(locator, elements: pool, screen: snapshot.screen, tree: snapshot.elements) else { return false }
            container = found
            pool = LocatorResolver.scopeDescendants(of: found, in: snapshot.elements)
        }
        guard let frame = container?.frame else { return false }
        let tol = 1.0
        return modal.frames.contains { m in
            frame.x >= m.x - tol && frame.y >= m.y - tol
                && frame.x + frame.width <= m.x + m.width + tol && frame.y + frame.height <= m.y + m.height + tol
        }
    }

    /// 覆いが画面のどちら側に付いているかで、探索の向きに送れば覆いから離れるかを決める(下半分のシート・タブ列は中身を上へ送る
    /// `scroll: .down` で離れる)。覆いと対象の中心どうしを比べない: シートのキューの行の中心は対象の中心のわずかに上にもある
    static func searchLeavesCover(_ cover: FTRect, step: FlowStep, screen: FTRect) -> Bool {
        switch FTSwipeDirection(rawValue: step.direction ?? "") {   // **指の向き**(`scroll: .down` は .up。`FTScrollDirection.swipe`)
        case .up?: return cover.centerY >= screen.centerY
        case .down?: return cover.centerY <= screen.centerY
        case .left?: return cover.centerX >= screen.centerX
        case .right?: return cover.centerX <= screen.centerX
        case nil: return false
        }
    }

    /// 対象の中心がブリッジの申告したモーダルの枠(`SnapshotResponse.modalScope`)の中にあり、**横がその枠からはみ出す**(= モーダルの
    /// 中身ではなく裏の物)なら、その枠。モーダルの中身(E2EY-iOS の半分のシートのキューの行 8,465 386x71 / 枠 8..394)は横が枠に収まるので
    /// 外れる。裏の物も横が枠に収まる形は見分けられないので言わない(従来どおり見つかったにする)
    static func modalScopeCovering(_ element: ElementInfo, in snapshot: SnapshotResponse) -> FTRect? {
        guard let frames = snapshot.modalScope?.frames else { return nil }
        let f = element.frame
        return frames.first { m in
            m.containsClosed(x: f.centerX, y: f.centerY) && (f.x < m.x - 1 || f.x + f.width > m.x + m.width + 1)
        }
    }

    static func hasModalScope(_ snapshot: SnapshotResponse) -> Bool {
        (snapshot.modalScope?.droppedCount ?? 0) > 0
    }
}
