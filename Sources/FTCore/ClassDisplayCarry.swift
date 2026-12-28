// @RunInOrder のクラス × バリアントを同じ台で続けて流す間、表示条件(外観・文字サイズ)と向きをテストの間で戻さないための控え。
// 戻すと次の開始時に掛け直すことになり、Android は Activity が作り直されて持ち越すはずの画面の状態が消える。
//
// 控えは `RunDeviceSession`(1台)が持つ。**置いた経路は必ず `releaseDisplayCarry` を呼ぶ**(ループの後・離脱の出口)。
// 別のクラス・別のバリアントのシナリオが同じ台で始まる前にも `ScenarioHost.run` が自分で戻す。
// テストが失敗・中断・打ち切り・対象外で終わった回は控えず、その場で戻す。
import Foundation

public struct ClassCarryRequest: Sendable, Equatable {
    public let key: String
    /// 向きも戻さない。**true にできるのは向きの戻し(`OrientationRestoreRequests` / `AndroidRotationRestoreRequests`)を
    /// 消化する経路(`RunOrchestrator` のワーカー)だけ** = 他の経路で true にすると台が横向きのまま残る
    public let holdsOrientation: Bool

    /// nil = `@RunInOrder` でないので持ち越さない
    public init?(info: ScenarioInfo, variant: String?, holdsOrientation: Bool) {
        guard let key = Self.key(info: info, variant: variant) else { return nil }
        self.key = key
        self.holdsOrientation = holdsOrientation
    }

    public static func key(info: ScenarioInfo, variant: String?) -> String? {
        guard info.placement == .inOrder else { return nil }
        return "\(ClassPlacementRules.className(of: info.id))\u{0}\(variant ?? "")"
    }

    /// `holdsOrientation: false` の経路(MCP・`--debug`・プロファイル無しの直接実行)が、向きの指定がありながら
    /// 同じ `@RunInOrder` のクラスのテストを2本以上続けて回すか。呼び手は黙って向きの違う緑にせず警告する
    public static func losesOrientationBetweenTests(_ units: [(info: ScenarioInfo, variant: String?)], orientationSet: Bool) -> Bool {
        guard orientationSet else { return false }
        return Dictionary(grouping: units.compactMap { key(info: $0.info, variant: $0.variant) }, by: { $0 }).values.contains { $0.count > 1 }
    }
}

public struct DisplayCarry: Sendable {
    let key: String
    let expected: DisplayExpectation
    let transport: DisplaySettingsTransport
    let platform: String
    let deviceID: String?
    /// まとまりの最初のテストの開始時に読んだ値(2本目以降の開始時は持ち越した状態を読むので使わない)
    let largerAtStart: Bool?
    let orientationHeld: Bool
    let displayCommandRan: Bool
}

/// 1本のシナリオの終わりに端末へすること(`ScenarioHost.run` と控えの解放が同じ1箇所を通る)
struct DisplayScenarioEnd {
    var expected: DisplayExpectation
    var transport: DisplaySettingsTransport
    var platform: String
    var deviceID: String?
    var started: DisplaySettingsStart?
    var inherited: DisplayCarry?
    var displayCommandRan: Bool = false
    /// このシナリオの子へ「向きを戻さない」と伝え、子が失敗を報告していない
    var orientationKeptByChild: Bool = false
    var interrupted: Bool = false
}

extension ScenarioHost {
    static func holdsDisplayCarry(request: ClassCarryRequest?, passed: Bool?, timedOut: Bool,
                                  notApplicable: Bool, interrupted: Bool) -> Bool {
        request != nil && passed == true && !timedOut && !notApplicable && !interrupted
    }

    /// `holdKey` 非 nil = 戻さず控える。nil = 基準の状態へ戻し、向きを持ち越していれば戻しを要求する。戻り値は実行ログの行
    static func finishDisplay(_ end: DisplayScenarioEnd, holdKey: String?, deviceSession: RunDeviceSession) -> [String] {
        let orientationHeld = end.inherited?.orientationHeld == true || end.orientationKeptByChild
        let commandRan = end.inherited?.displayCommandRan == true || end.displayCommandRan
        let largerAtStart = end.inherited.map { $0.largerAtStart ?? end.started?.largerAtStart } ?? end.started?.largerAtStart
        if let holdKey {
            deviceSession.displayCarry.value = DisplayCarry(
                key: holdKey, expected: end.expected, transport: end.transport, platform: end.platform,
                deviceID: end.deviceID, largerAtStart: largerAtStart, orientationHeld: orientationHeld,
                displayCommandRan: commandRan)
            return []
        }
        var lines: [String] = []
        if end.started != nil || end.inherited != nil || commandRan {
            // 開始時は何もしなかったがシナリオが変えた = 「合わせられない」の印を外して戻す(撃てたなら届く端末)
            if commandRan { deviceSession.displaySettings.noteSetSucceeded() }
            var started = end.started
                ?? DisplaySettingsStart(record: nil, notices: [], failureDetail: nil, changed: [], largerAtStart: nil)
            started.largerAtStart = largerAtStart
            // 前のテストが変えた分があるので、今回の開始時の失敗(何も変えていない)でも戻す
            if end.inherited != nil { started.failureDetail = nil }
            lines = DisplaySettingsEngine.end(
                started: started, expected: end.expected, interrupted: end.interrupted,
                transport: end.transport, lane: deviceSession.displaySettings)
        }
        if orientationHeld, let id = end.deviceID {
            if end.platform == "android" {
                AndroidRotationRestoreRequests.shared.requestAfterClass(serial: id)
            } else {
                OrientationRestoreRequests.shared.request(udid: id, cause: .keptForClass)
            }
        }
        return lines
    }

    /// 控えを解いて端末を基準へ戻す。`unlessKey` と同じ控えは残す。**nil = 何もしなかった**
    public static func releaseDisplayCarry(deviceSession: RunDeviceSession, unlessKey: String? = nil,
                                           interrupted: Bool = false) -> [String]? {
        let carry = deviceSession.displayCarry.withLock { (slot: inout DisplayCarry?) -> DisplayCarry? in
            guard let current = slot, current.key != unlessKey else { return nil }
            slot = nil
            return current
        }
        guard let carry else { return nil }
        return finishDisplay(
            DisplayScenarioEnd(expected: carry.expected, transport: carry.transport, platform: carry.platform,
                               deviceID: carry.deviceID, inherited: carry, interrupted: interrupted),
            holdKey: nil, deviceSession: deviceSession)
    }
}
