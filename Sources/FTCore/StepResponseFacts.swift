// StepResponseFacts.swift
// 応答計測の collect / prepare の結果から、注入の事実と「最初のフレームを後から決めてよいか」を導く

import Foundation

enum StepResponseFacts {
    /// collect の結果 → 注入の事実。注入が無ければ nil(= このステップは次の判定の宛先にならない)
    static func injectionFacts(_ collected: ResponseCollectResult?, awaitsFirstFrame: Bool = false)
        -> ResponseInjectionFacts? {
        guard let collected, let first = collected.downTimeMs else { return nil }
        return ResponseInjectionFacts(firstDownTimeMs: first, lastDownTimeMs: collected.lastDownTimeMs ?? first,
                                      injections: max(collected.injections, 1), awaitsFirstFrame: awaitsFirstFrame)
    }

    /// 最初のフレームを観測の取得で後から決めてよい記録か: prepare が描画の停止を確かめ(reason 無し・quiet)、
    /// collect の記録に値も欠けた理由も無い(暫定の `noFrame` はここに入る)
    static func awaitsFirstFrame(prepare: ResponsePrepareResult?, record: ResponseMeasurementRecord) -> Bool {
        guard let prepare, prepare.reason == nil, prepare.quiet else { return false }
        return !record.busyBeforeAction && record.firstFrameMs == nil && record.firstFrameMissing == nil
    }
}
