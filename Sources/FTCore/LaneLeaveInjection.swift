// 台の離脱の注入口(陽性対照用。実際の離脱 = 真っ白な画面・凍結は意図的に起こせない)。
// 名指したレーン(`RunWorker.logicalName`)は最初に受け取った item を手元のキューへ戻して、そのシナリオを走らせずに終わる
// = 配り手から単位を受け取った直後に抜けた台と同じ形を親に残す(DynamicDispatcher.handleLaneGone の経路)。
// デバイスには触らない(回復・起こし直しを撃たない = `.completed` で終わる)。

public enum LaneLeaveInjection {
    /// 例: `FT_FAKE_LANE_LEAVES_AFTER_TAKE=Pixel 10 Pro(Android 17)-04`(カンマ区切り)
    public static let environmentKey = "FT_FAKE_LANE_LEAVES_AFTER_TAKE"

    /// 名前が nil・空のレーンには効かせない(全レーンの暴発を防ぐ = 明示の一致だけ)
    public static func isInjected(lane: String?, environment: [String: String]) -> Bool {
        guard let lane, !lane.isEmpty, let raw = environment[environmentKey] else { return false }
        return raw.split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == lane }
    }
}
