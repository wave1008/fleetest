// ホストが点へ解決した ref のタップ・ダブルタップ・長押し。guardRef を添えると、Android ブリッジは注入の直前にその要素を読み直し、
// 点に居なければ何も注入せず stale-ref で断る(同期相手: AndroidRunner の BridgeRouter.requireStillThere)。iOS のブリッジは読まない

import FTCore
import Foundation

extension BridgeClient {
    private struct GuardedTapRequest: Encodable {
        let x: Double
        let y: Double
        let guardRef: Int
    }

    private struct GuardedPressRequest: Encodable {
        let x: Double
        let y: Double
        let duration: Double
        let guardRef: Int
    }

    public func tap(x: Double, y: Double, guardRef: Int) async throws {
        beginAction()
        let res: OKResponse = try await post("/tap", body: GuardedTapRequest(x: x, y: y, guardRef: guardRef),
                                             timeout: interactionTimeout)
        lastActionNote = res.note
        Self.recordSettleWait(res)
    }

    public func doubleTap(x: Double, y: Double, guardRef: Int) async throws {
        beginAction()
        let res: OKResponse = try await post("/doubletap", body: GuardedTapRequest(x: x, y: y, guardRef: guardRef),
                                             timeout: interactionTimeout)
        lastActionNote = res.note
        Self.recordSettleWait(res)
    }

    public func press(x: Double, y: Double, duration: Double, guardRef: Int) async throws {
        beginAction()
        let res: OKResponse = try await post("/press",
                                             body: GuardedPressRequest(x: x, y: y, duration: duration, guardRef: guardRef),
                                             timeout: timeout(forDuration: duration))
        lastActionNote = res.note
        Self.recordSettleWait(res)
    }
}
