// 探索中の操作を「シナリオへ落とせる形」で覚えておく(ft_draft_scenario の材料)。
//
// **なぜ要るか**: MCP の目的は「デバイスを操作しながら実セレクタを採り、Swift DSL の
// シナリオへ落とす」こと。ところが操作の系列はどこにも残らず、12 手ほど動かしても
// シナリオは会話履歴から人手で組み直すしかなかった(実測)。
//
// **記録するのは FlowStep**(自前の DTO を作らない): 生成器 `ScenarioCodeGen.render` は
// Flow/FlowStep を受けるので、ここで別の形に貯めると写像を2箇所に持つことになる。
// セレクタが決まらなかった手も**落とさずに**残し、生成時に TODO コメントへ回す
// —— 黙って消すと、出来上がったシナリオが実際の手順と食い違う。
//
// 保持はメモリだけ(プロセスが落ちたら消えてよい。永続化は範囲外)。

import Foundation
import FTCore

struct InteractionLog {

    /// 1手ぶん。`step` が nil = セレクタを解決できず DSL の行にできなかった手
    struct Entry {
        /// 生成に使える形(セレクタ解決済み)。nil なら TODO 行になる
        var step: FlowStep?
        /// TODO 行に残す説明(何を撃ったか。ref と frame を含める)
        var unresolved: String?
        /// ft_launch の位置を覚えて「直近の launch 以降」を既定範囲にする
        var isLaunch: Bool = false
        /// ft_launch の bundleID(launch のときだけ)
        var bundleID: String?
        /// @TestClass(platform:) に使う
        var platform: String?
        /// 刈り込みの一覧に出す1行。**記録時に作る** —— 生成時に組み直すと、番号付きで見せた
        /// 説明と実際に落ちる手がズレる(選んで捨てる機能では致命的)
        var summary: String = ""
        /// 手を撃った台の鍵(`MCPServer.draftDeviceKey` = `ios:<udid>` / `android:<serial>`、引けなければ sessionKey。
        /// **sessionKey と比べない**)。**下書きは1台分だけ** —— 1つのプロセスで
        /// 2台を操作すると、別デバイスの手が1本のシナリオへ混ざる。nil は宛先を持たない記録(宣言など)で、どの台の下書きにも入る
        var deviceKey: String?
        /// ツール自身が「効かなかったはず」と警告した手の警告文(下書きが印なしの行にしない。記録する側が渡す)
        var noEffectWarning: String?
        /// 撃ったが FAILED で終わった手の失敗の理由(1行)。nil = 失敗していない。**失敗した手も記録から消さない**
        /// (何を試して止まったかが追える)が、下書きでは印なしの普通の行にせず TODO で残す(`MCPServer.failedStepsAsTodo`)
        var failure: String?
        /// 撃つ直前に ref を撮り直しの木の別の位置へ付け替えた手の注記(`RefGuard.movedNote` の文)。nil = 付け替えていない。
        /// 手は消さず、下書きでは印なしの行にせず TODO を前に付ける(`failure` と同じ流儀。構造化した印 = 文言の一致で決めない)
        var retargeted: String?
        /// step なしの手を、この文のまま TODO として行の位置に残す(下書きの生成時に作る)
        var todoNote: String?
        /// ft_open_url が URL を渡した相手(Android だけ。iOS は OS が受け手を選ぶ)。DSL の openURL は対象アプリ宛てしか書けない
        var openedWith: String?
        /// 起動の直前に端末・アプリの状態を整えた手か。下書きの範囲は launch から始めるので、これが無いと消したデータ・向きが黙って落ちる
        var preparesLaunch: Bool {
            uncertainPreparation || failure == nil && ["clearAppData", "rotateTo", "fold", "unfold", "hinge", "terminate"].contains(step?.action ?? "")
        }
        /// 向き・開閉を変える手が届いたか分からないまま失敗した(`todoNote` 付き)。準備の並びを切らない = その前の clearAppData を落とさない
        var uncertainPreparation = false
        /// 下書きの範囲の起点の launch の準備だった手(`scope` が付ける)。`drop:` で launch だけを落としても launchApp() の前に残すための印
        var preparedTheLaunch = false
        /// `iosAlertHandler` の宣言が押した枚数。シナリオの登録は `times` 枚で外れるので、達した行には次の分を数えない
        var alertAnswers = 0
        /// シナリオのこの手では閉じない場面(最後の手の後・失敗した手)で MCP が閉じた `irregularHandler` の宣言。
        /// 下書きは、後に残る最初の対象なしの手の前に閉じる行を入れる(シナリオの宣言は対象の無い手の前では閉じないことがある)
        var closedDeclarations: [FlowStep] = []
        mutating func addClosedDeclarations(_ declarations: [FlowStep]) {
            for step in declarations where !closedDeclarations.contains(where: { $0.isSameDetection(as: step) }) {
                closedDeclarations.append(step)
            }
        }
        var alertAnswersAreFull: Bool { alertAnswers >= (step?.maxSwipes ?? SystemAlertRule.defaultTimes) }
    }

    private(set) var entries: [Entry] = []

    /// 記録の上限。**古いほうから捨てる** —— 長い探索でメモリを食い続けないための安全弁で、
    /// 捨てたことは draft 側が言う
    static let maximumEntries = 500

    private(set) var droppedFromFront = 0

    /// ライブ操作の操作記録から組んだ記録だけ true: 範囲に launch が無いとき、対象アプリを最後の手の app から採る
    /// (MCP の記録は先頭の手から採る)
    var targetFromLastAppWithoutLaunch = false

    /// 失敗した手の TODO が言う「いつ」(`MCPServer.failedStepsAsTodo`)。MCP の探索は既定、ライブ操作は人の操作なので別の言い方
    var failureOrigin = "the exploration"

    mutating func record(_ entry: Entry) {
        entries.append(entry)
        trimToMaximum()
    }

    private mutating func trimToMaximum() {
        if entries.count > Self.maximumEntries {
            entries.removeFirst()
            droppedFromFront += 1
        }
    }

    /// 枚数の残る最初の同じ宣言へ1枚数える。どれも使い切っていたら、同じ宣言の行をその後ろに足す(下書きの登録の枚数を足りなくしない)。
    /// **直近の launch 以降だけを見る**(記録する側の `scope(all: false, …)` と同じ範囲。
    /// 前の launch の宣言に印が付くと、下書きの行が足りなくなる)
    mutating func markAlertAnswered(summary: String, device: String?) {
        let start = entries.lastIndex { $0.isLaunch && ($0.deviceKey == nil || $0.deviceKey == device) } ?? entries.startIndex
        let same = entries[start...].indices.filter {
            entries[$0].step?.action == "iosAlertHandler" && entries[$0].summary == summary && entries[$0].deviceKey == device
        }
        guard let last = same.last else { return }
        if let index = same.first(where: { !entries[$0].alertAnswersAreFull }) {
            entries[index].alertAnswers += 1
        } else {
            var another = entries[last]
            another.alertAnswers = 1
            entries.insert(another, at: last + 1)
            trimToMaximum()
        }
    }

    /// 閉じた宣言を、その台の最後の記録に付ける(記録が無ければ何もしない)
    mutating func noteClosedDeclarations(_ declarations: [FlowStep], device: String) {
        guard let index = entries.lastIndex(where: { $0.deviceKey == device }) else { return }
        entries[index].addClosedDeclarations(declarations)
    }

    mutating func clear() {
        entries = []
        droppedFromFront = 0
    }

    /// 下書きの材料を**1台分**に絞る(既定の範囲 = その台の直近の ft_launch 以降。launch が無ければその台の全体)。
    /// 台は最後に記録した手の宛先(いま操作している台)。**台で絞らない範囲の口を置かない**(別の台の手が混ざる)。
    /// 絞ってから「直近の launch 以降」を取る(他の台の launch が範囲の起点にならない)
    func scope(all: Bool, device: String?) -> [Entry] {
        let ofDevice = entries.filter { $0.deviceKey == nil || $0.deviceKey == device }
        guard let index = all ? ofDevice.firstIndex(where: \.isLaunch) : ofDevice.lastIndex(where: \.isLaunch) else { return ofDevice }
        // launch の直前に続く準備の手も含める(間に別の手があれば、そこから前は前の探索の続き)
        var start = index
        while start > ofDevice.startIndex, ofDevice[start - 1].preparesLaunch { start -= 1 }
        // 全体を採る回は、準備の前に別の手があれば launch は途中の起動し直し = 前へ持ち上げない
        guard !all || start == ofDevice.startIndex else { return ofDevice }
        return ofDevice[start...].enumerated().map { offset, entry in
            var entry = entry
            entry.preparedTheLaunch = offset < index - start
            return entry
        }
    }

    /// 記録に現れる台の鍵(`ft_draft_scenario` の `device:` で選べるもの)
    var deviceKeys: Set<String> { Set(entries.compactMap(\.deviceKey)) }

    /// 最後に宛先付きで記録した手の台
    var latestDevice: String? { entries.last { $0.deviceKey != nil }?.deviceKey }

    /// 絞られて下書きに入らなかった別の台の手の数と、その台の一覧
    /// **範囲に入りえた手だけを数える** = `scope` と同じ起点(その台の直近の launch。`all` なら全体)より後の手
    func otherDevices(than device: String?, all: Bool) -> (count: Int, keys: [String]) {
        let start = all ? 0
            : (entries.lastIndex { $0.isLaunch && ($0.deviceKey == nil || $0.deviceKey == device) } ?? 0)
        let others = entries[start...].compactMap(\.deviceKey).filter { $0 != device }
        return (others.count, Array(Set(others)).sorted())
    }

    /// 刈り込み(F-8)。`lastN` で末尾だけに絞り、`drop` で 1 オリジンの番号を落とす。
    /// **番号は絞り込んだ後の並びに対して振る** —— 一覧を見て選ぶ道具なので、
    /// 見えている番号と落ちる手が一致していなければ意味がない。
    /// 範囲外・重複した番号は黙って無視せず、呼び出し側が報告できるよう返す
    static func prune(_ scope: [Entry], lastN: Int?,
                      drop: [Int]) -> (kept: [Entry], dropped: Int, ignored: [Int]) {
        var narrowed = scope
        if let lastN, lastN > 0, lastN < narrowed.count {
            narrowed = Array(narrowed.suffix(lastN))
        }
        let valid = Set(drop.filter { $0 >= 1 && $0 <= narrowed.count })
        let ignored = Array(Set(drop).subtracting(valid)).sorted()
        var kept: [Entry] = []
        for (offset, entry) in narrowed.enumerated() {
            guard valid.contains(offset + 1) else { kept.append(entry); continue }
            // 落とす手に付いた「閉じた」事実は前の手へ移す(ダイアログを出した手が残るなら、シナリオでも閉じる必要がある)
            if let previous = kept.indices.last { kept[previous].addClosedDeclarations(entry.closedDeclarations) }
        }
        return (kept, valid.count, ignored)
    }

    /// 生成対象のアプリ/プラットフォーム。範囲内の**最初の** launch から採り、無ければ全体の最後から
    /// (condition の launchApp() が起こすのはこのアプリ = 範囲の先頭の手が動いていたアプリでなければならない。
    /// all: true で複数アプリにまたがるとき、後の launch を採ると先頭の手が別アプリの上に並ぶ)。
    /// **全体の最後も `device` の台に絞る**(絞らないと、その台で launch していない下書きが別の台のアプリ・OS で作られる)
    /// **本当の launch(`isLaunch`)を resume(activate・bundleID だけ持つ)より先に採る** —— resume が先にあると、condition の
    /// launchApp() が resume しただけのアプリを起こし、本当の launch に「起動し直した」の TODO が付く(unrenderedStepNote の範囲の最初の launch と揃える)
    func target(in scope: [Entry], device: String?) -> (app: String, platform: String?) {
        // SpringBoard への ft_launch は attach(アラートを読みに行く)= 対象アプリにも起動の起点にもしない
        let candidates = scope.filter { $0.bundleID != nil && $0.bundleID != MCPServer.springboardBundleID }
        let fromScope = candidates.first { $0.isLaunch }
            ?? (targetFromLastAppWithoutLaunch ? candidates.last : candidates.first)
        let ofDevice = entries.filter { $0.bundleID != nil && $0.bundleID != MCPServer.springboardBundleID
            && ($0.deviceKey == nil || $0.deviceKey == device) }
        let fallback = ofDevice.last { $0.isLaunch } ?? ofDevice.last
        let chosen = fromScope ?? fallback
        return (chosen?.bundleID ?? "", chosen?.platform ?? scope.first { $0.platform != nil }?.platform)
    }
}

extension FlowStep {
    /// `dismiss:` と `times:` は見ない(下書きの閉じる行は検出の対象だけで書く)
    func isSameDetection(as other: FlowStep) -> Bool {
        locator == other.locator && (fallbacks ?? []) == (other.fallbacks ?? [])
    }
}
