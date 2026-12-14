// スクロール探索の払いごとの記録(測る口。判定には使わない)。足跡の段 `scroll-search-gestures`(docs/results-json.md)。
// 払い(寄せ・逆走査・空打ちを含む)を撃った経路・始点→終点・所要と、探索の各読みの「容器の先頭の要素」を時系列で残す。
// 記録するのは `runScrollSearch` と素の送り(`recordingSendGestures` = scroll* / scrollToEdge)の間だけ(`searchGestureLog` が nil の間は何もしない)

import Foundation

/// 記録の状態(`searchGestureLog`)。開始時刻(読みの経過 ms の基準)と直前の読みの id の集合(消えた・現れた数の基準)を持つ
struct SearchGestureLogState {
    var entries: [SearchGestureEntry] = []
    /// 閉じるときに出す足跡の段(探索 = `scroll-search-gestures`・素の送り = `scroll-gestures`)
    var stage: StepTraceStage = .scrollSearchGestures
    /// 直前の読みの画面。経路の無い払い(ブリッジ既定)がどこを撃つかを計算する材料
    var screen: FTRect?
    /// 探索の終端の足跡(`scroll-search-end`)へ載せる欄(`noteEndFact`。閉じるときに返す)
    var endFacts: [String: String] = [:]
    let start = ContinuousClock.now
    var previousIDs: Set<String>?
    /// 直前の読みの id ごとの要素(最初の1つ)。両方の読みにある id の枠・文字の変化を数える基準
    var previousByID: [String: ElementInfo] = [:]
}

struct SearchGestureEntry {
    var text: String
    /// 呼び手が直後に立てる `scrollTraceLastSend` の値(払いの種類)。読みの行には付かない
    var tag: String?
    var isGesture: Bool
}

/// 記録の上限。根拠: 既定の maxSwipes 8 の払い + 逆走査 8 本 + 各読み(払いと同数)と寄せが収まる倍。
/// 尽きたとき: 先頭の `keepHead` 件(探索の始め)を残し、後ろから詰めて間を `… N more` で省く
enum SearchGestureLogLimits {
    static let maxEntries = 40
    static let keepHead = 4
}

extension StepExecutor {
    func beginSearchGestureLog(stage: StepTraceStage = .scrollSearchGestures) {
        searchGestureLog = SearchGestureLogState(stage: stage)
    }

    /// 探索の終端の足跡の欄を足す(記録していない間は何もしない)
    func noteEndFact(_ key: String, _ value: String) {
        searchGestureLog?.endFacts[key] = value
    }

    /// 払いの行ではない出来事を1行残す(飛び越しの材料・端送りの周ごとの署名など)
    func logSearchNote(_ text: String) {
        searchGestureLog?.entries.append(SearchGestureEntry(text: text, tag: nil, isGesture: false))
    }

    /// 素の送り(scroll* / scrollToEdge)の払いを `scroll-gestures` へ残す入口。探索の中から呼ばれたときは探索の記録に任せる
    func recordingSendGestures(_ body: () async throws -> StepOutcome) async throws -> StepOutcome {
        guard searchGestureLog == nil else { return try await body() }
        beginSearchGestureLog(stage: .scrollGestures)
        defer { finishSearchGestureLog() }
        return try await body()
    }

    /// 撃った払いを1行で残す(`main` = 主ドライバ(inapp-boost なら in-app・xcuitest モードなら XCUITest)/ `fallback` = typeDriver(XCUITest)へ回した)
    /// `isGesture` = 撃った払いか(false = 撃たなかった記録。`tagLastSearchGesture` が種類を付けない)。
    /// 経路があれば末尾に `len=<指の移動量>` と `in=<払った容器の枠>`、無ければ(ブリッジ既定)`screen=` と(Android は)`span=` `~<ブリッジが撃つ座標>`
    /// (`ScrollSearchEvidence`)。`edge` = 端送りの払い。`note` = ブリッジの swipe 応答の注記(`note="…"`)
    func logSearchGesture(_ kind: String, path: FTSwipePath?, viaXCUITest: Bool, ms: Int, isGesture: Bool = true,
                          direction: FTSwipeDirection? = nil, edge: Bool = false, note: String? = nil) {
        guard searchGestureLog != nil else { return }
        let where_ = path.map { p in
            "\(StepTraceFormat.number(p.fromX.rounded())),\(StepTraceFormat.number(p.fromY.rounded()))"
                + ">\(StepTraceFormat.number(p.toX.rounded())),\(StepTraceFormat.number(p.toY.rounded()))"
        } ?? "bridge-default"
        var text = "\(kind) \(where_) \(viaXCUITest ? "fallback" : "main") \(ms)ms"
        if let path { text += ScrollSearchEvidence.pathFacts(path) }
        else if let direction { text += ScrollSearchEvidence.defaultSwipeFacts(direction: direction, screen: searchGestureLog?.screen, isAndroid: isAndroid, edge: edge) }
        if let note, !note.isEmpty { text += " note=\"\(note)\"" }
        searchGestureLog?.entries.append(SearchGestureEntry(text: text, tag: nil, isGesture: isGesture))
    }

    /// `scrollTraceLastSend` を立てた直後に、まだ種類の付いていない最後の払いへ付ける
    func tagLastSearchGesture(_ tag: String) {
        guard let index = searchGestureLog?.entries.lastIndex(where: { $0.isGesture }),
              searchGestureLog?.entries[index].tag == nil else { return }
        searchGestureLog?.entries[index].tag = tag
    }

    /// 探索の読み1回の「容器(無ければ画面)の中で一番上の id の付いた要素」を残す(払いの前後で何行動いたかを読む材料)。
    /// 領域を(ほぼ)覆う要素 = 容器自身とその祖先は除く(中身の行を言うため)
    func logSearchRead(_ label: String, _ snapshot: SnapshotResponse, container: FTRect?) {
        guard searchGestureLog != nil else { return }
        let region = container ?? snapshot.screen
        let top = ElementCorrespondence.topIdentifiedElement(in: snapshot.elements, region: region)
        searchGestureLog?.screen = snapshot.screen
        let elapsed = ContinuousClock.now - (searchGestureLog?.start ?? .now)
        let ids = Set(snapshot.elements.compactMap { $0.identifier }.filter { !$0.isEmpty })
        var text = "\(label) +\(DurationConversion.milliseconds(elapsed))ms top=\(top.map { "\($0.identifier ?? "?")@\(StepTraceFormat.number($0.frame.y.rounded()))" } ?? "none")"
        // 木全体の id の出入り(払いで流れた行と、閉じたダイアログの中身のような流れでは説明できない消え方の材料)
        var byID: [String: ElementInfo] = [:]
        for element in snapshot.elements { if let id = element.identifier, !id.isEmpty, byID[id] == nil { byID[id] = element } }
        if let previous = searchGestureLog?.previousIDs {
            text += " ids -\(previous.subtracting(ids).count) +\(ids.subtracting(previous).count)"
            // 両方の読みにある id の変化(測る口: id の出入りが無く移動量 0 なのに「動いた」と数えた回の差の出どころ)
            text += Self.commonChange(previous: searchGestureLog?.previousByID ?? [:], now: byID)
        }
        searchGestureLog?.previousIDs = ids
        searchGestureLog?.previousByID = byID
        searchGestureLog?.entries.append(SearchGestureEntry(text: text, tag: nil, isGesture: false))
    }

    /// ` moved=<枠が動いた数>/max<最大の移動(pt/px)> text=<label・value が変わった数>`(変化が無ければ空)
    static func commonChange(previous: [String: ElementInfo], now: [String: ElementInfo]) -> String {
        var moved = 0, maxShift = 0.0, texts = 0
        for (id, after) in now {
            guard let before = previous[id] else { continue }
            let shift = max(abs(after.frame.x - before.frame.x), abs(after.frame.y - before.frame.y),
                            abs(after.frame.width - before.frame.width), abs(after.frame.height - before.frame.height))
            if shift > 0 { moved += 1; maxShift = max(maxShift, shift) }
            if after.label != before.label || after.value != before.value { texts += 1 }
        }
        var out = ""
        if moved > 0 { out += " moved=\(moved)/max\(StepTraceFormat.number((maxShift * 10).rounded() / 10))" }
        if texts > 0 { out += " text=\(texts)" }
        return out
    }

    /// 足跡へ出して記録を閉じる。払いが1本も無ければ出さない。戻り値 = 探索の終端の足跡へ載せる欄(`noteEndFact`)
    @discardableResult
    func finishSearchGestureLog() -> [String: String] {
        guard let state = searchGestureLog else { return [:] }
        searchGestureLog = nil
        guard state.entries.contains(where: { $0.isGesture }) else { return state.endFacts }
        let lines = Self.boundedGestureLines(state.entries.map { e in e.tag.map { "[\($0)] \(e.text)" } ?? e.text })
        var facts: [String: String] = [:]
        for (i, line) in lines.enumerated() { facts[String(format: "g%02d", i + 1)] = line }
        trace(state.stage, facts: facts)
        return state.endFacts
    }

    static func boundedGestureLines(_ lines: [String]) -> [String] {
        let limit = SearchGestureLogLimits.maxEntries
        guard lines.count > limit else { return lines }
        let head = Array(lines.prefix(SearchGestureLogLimits.keepHead))
        let tail = Array(lines.suffix(limit - head.count - 1))
        return head + ["… \(lines.count - head.count - tail.count) more"] + tail
    }
}

extension StepExecutor {
    /// 直前の rotateTo の次のステップの開始で、rotateTo が返ってからの経過を足跡へ残す(そのステップだけ。控えは使って捨てる)
    func recordElapsedSinceRotate() {
        guard let rotated = lastRotateTo else { return }
        lastRotateTo = nil
        trace(.afterRotate, facts: ["sinceRotateMs": String(DurationConversion.milliseconds(ContinuousClock.now - rotated.at)),
                                    "orientation": rotated.orientation])
    }
}
