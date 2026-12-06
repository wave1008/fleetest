// 実行ログビューへ流す「他人・CLI・リモートの run」のログ(`monitorRunLog`)の読み手。
//
// 書き手は `ScenarioHost.run` のイベントログ(`<runDir>/events/.inflight-<UUID>.ndjson`。契約は
// docs/results-json.md §events)で、どのデバイスのログかは親が run 台帳(`RunProgressLane.eventLog`)へ載せる
// (イベントログ自身にデバイスの情報は無い)。ここは台帳が指すファイルを**先頭から** fd で開き、毎周期、前回の
// 位置から増えたぶんだけ読んで整形した行にする。
//
// 規律:
//   ① **fd を持ち続ける**(シナリオの終わりに inflight は `<fileBase>.ndjson` へ rename されるが、同じ inode を読み続けられる)
//   ② **周期の中で待たない**(ローカルファイルの pread だけ。1周期で読むのは開始時点のファイルサイズまで = 書き手が速くても終わる)
//   ③ **行を省略・間引き・件数で打ち切らない**(テストのエビデンス)。行の途中で切れていたら次の周期へ持ち越す
//   ④ **閉じる条件**: どの lane からも参照されなくなり、かつその周期の読み取りが 0 バイト(読み切った)。
//      run の台帳ごと消えた場合も同じ(読み切ってから閉じる)。閉じるときの持ち越しの残りは1行として出す
//   ⑤ 整形は `ScenarioLogFormatter`(CLI の通常出力と同じ)。整形を2か所に持たない
//   ⑥ 台帳の文字列を強制開封しない・任意のファイルを流さない: 開くのは `events/.inflight-*.ndjson` の通常ファイルだけ
//      (O_NOFOLLOW + O_NONBLOCK + S_ISREG。台帳は機械グローバルで他人も書ける)
// 同期相手: RemoteMonitorFanout.ingest(device をマシン付きへ直す)・vscode-fleetest の monitorRunLog 受け口

import Foundation
import FTCore

/// monitorRunLog イベント。lane ごと・周期ごとに、行があるときだけ1件出す。
/// `machine` は **var**(欠落 = 手元。monitorRuns と同じ綴り。リモートぶんは RemoteMonitorFanout が埋める)。
/// `device` は monitorDevices の id(lane.key = udid / serial で引く。シナリオの間に引けなければ待ち、引けないまま終わった
/// ログだけ `<platform>:<lane.name>` = RunLogTailer.poll。リモートは中継側が `<platform>:<machine>/<name>` へ直す)
/// 実行ログの行のソースの位置(ステップの行だけ)。index はその増分の `lines` の中の位置。file はシナリオの子の作業ディレクトリ
/// からの相対(ScenarioEvent.file そのまま。拡張がワークスペースのルートに繋ぐ = vscode-fleetest の monitorPanel.ts)
struct ApiRunLogSource: Codable, Equatable {
    let index: Int
    let file: String
    let line: Int
}

struct ApiMonitorRunLogEvent: Codable, Equatable {
    private(set) var kind = "monitorRunLog"
    var machine: String?
    var device: String
    let runID: String?
    /// run のプロジェクト(台帳の project)。runID と合わせて結果の置き場 = 拡張の実行ログの「テストセッションを開く」が開く run
    let project: String
    let pid: Int32
    /// run を回しているプロセスの `FT_STREAM_OWNER`(拡張から起こした run の印。CLI の run は nil)
    let owner: String?
    let lines: [String]
    /// この増分で最後に終わったシナリオのレポート(`scenarioFinished` の `reportPath`。リモートはその機械のパス)。
    /// 省略 = この増分にシナリオの終わりが無い(拡張の実行ログの「レポートを開く」が開く。vscode-fleetest の monitorRunLogModel.ts)
    let reportPath: String?
    /// ステップの行のソースの位置(拡張の実行ログの「テストコードを表示」)。省略 = この増分にステップの行が無い
    let sources: [ApiRunLogSource]?

    init(machine: String? = nil, device: String, runID: String?, project: String, pid: Int32, owner: String?, lines: [String],
         reportPath: String? = nil, sources: [ApiRunLogSource]? = nil) {
        self.machine = machine
        self.device = device
        self.runID = runID
        self.project = project
        self.pid = pid
        self.owner = owner
        self.lines = lines
        self.reportPath = reportPath
        self.sources = sources
    }
}

final class RunLogTailer {
    struct Meta: Equatable {
        /// 名前の宛先 `<platform>:<lane.name>`(タイルを表で引けないまま終わったログの行き先)。ログの宛先は `Tail.device`
        let device: String
        /// lane.key(UDID / adb serial)
        let key: String
        let runID: String?
        let project: String
        let pid: Int32
        let owner: String?
    }

    private struct Tail {
        /// 初めて見た順(出力の順序を決定的にする)
        let order: Int
        let fd: Int32
        var offset: Int64
        var carry: Data
        var meta: Meta
        /// このログの宛先。**観測した周期で一度決めたら変えない**(1本のログは1つのレーン = 1台のシナリオ)。key ごとの表を
        /// 周期ごとに引き直すと、serial が別の AVD に使い回されたとき・観測から一時的に外れたときに別のタイル / タイルの無い
        /// レーンへ流す。nil = まだ決まっていない(観測の無い周期を待っている)
        var device: String?
    }

    /// pread のバッファの大きさ(バイト)。読む量の上限ではない(1周期で開始時点のファイルサイズまで全部読む)
    private static let bufferSize = 64 * 1024

    private var tails: [String: Tail] = [:]
    private var nextOrder = 0

    deinit {
        for tail in tails.values { Darwin.close(tail.fd) }
    }

    /// 追跡中のパス(テスト用)
    var trackedPaths: Set<String> { Set(tails.keys) }

    /// 1周期ぶん。台帳の全 record を渡す(読んだ直後に呼ぶ)。
    /// `deviceIDsByKey` = 直前の周期で観測したデバイスの udid / serial → その key を名乗った monitorDevices の id。**nil = 観測の無い周期**
    /// (起動直後・hold・一時停止 = `ApiMonitorCommand.runLogRouting`)。ログは観測を待たずに開く(参照はシナリオの間だけ。
    /// 開いた fd は rename 後も読める)。宛先の決まっていないログは:
    /// - **台帳が指している間(シナリオがその台で動いている間)に、観測のある周期の表で key を引けたら、そのタイルに決める**
    ///   (2つ以上が名乗るときは `destination`)。
    ///   引けない(観測から一時的に外れた・観測の無い周期)なら決めずに待つ = 読まない(名前の推測で出すとタイルの無いレーンへ
    ///   出て消える。台は動いているので戻ってくる)
    /// - **台帳が指さなくなった(シナリオが終わった)まま決まっていなければ、名前の宛先で読み切って閉じる**。終わった後の表は
    ///   引かない = serial が別の AVD に使い回された表で別のタイルへ流さない。hold の間に終わったログも溜めずに閉じる
    /// 決まった宛先は変えない(1本のログは1台のシナリオ)。決まったログは観測の有無に関わらず読む
    func poll(records: [RunProgressRecord], deviceIDsByKey: [String: Set<String>]?) -> [ApiMonitorRunLogEvent] {
        let refs = Self.references(records: records)
        for (path, meta) in refs.sorted(by: { $0.key < $1.key }) {
            if var tail = tails[path] {
                tail.meta = meta
                tails[path] = tail
                continue
            }
            // 開けなかった(もう rename 済み・消えた)パスは覚えない。参照されている間は次の周期でも試す
            guard let fd = Self.open(path: path) else { continue }
            tails[path] = Tail(order: nextOrder, fd: fd, offset: 0, carry: Data(), meta: meta, device: nil)
            nextOrder += 1
        }

        var grouped: [(meta: Meta, lines: [String], reportPath: String?, sources: [ApiRunLogSource])] = []
        for (path, current) in tails.sorted(by: { $0.value.order < $1.value.order }) {
            var tail = current
            if tail.device == nil {
                if refs[path] == nil {
                    tail.device = tail.meta.device
                } else if let ids = deviceIDsByKey?[tail.meta.key],
                          let id = Self.destination(claimedBy: ids, nameDestination: tail.meta.device) {
                    tail.device = id
                } else {
                    // 待つ: 読まない・閉じない(閉じる条件は「読み切った」なので、読まずに閉じない)
                    continue
                }
            }
            let (data, newOffset) = Self.readIncrement(fd: tail.fd, offset: tail.offset)
            tail.offset = newOffset
            var rawLines: [Data] = []
            if !data.isEmpty {
                let split = Self.split(carry: tail.carry, chunk: data)
                rawLines = split.complete
                tail.carry = split.carry
            }
            if refs[path] == nil && data.isEmpty {
                if !tail.carry.isEmpty { rawLines.append(tail.carry) }
                Darwin.close(tail.fd)
                tails[path] = nil
            } else {
                tails[path] = tail
            }
            let parsed = rawLines.map { Self.parse(rawLine: String(decoding: $0, as: UTF8.self)) }
            let lines = parsed.flatMap(\.lines)
            let reportPath = parsed.last(where: { $0.reportPath != nil })?.reportPath
            // ステップの位置は、そのステップが出した行(節の見出し・失敗の理由を含む)の全部に付ける(index はこの増分の lines の中)
            var sources: [ApiRunLogSource] = []
            var offset = 0
            for entry in parsed {
                if let source = entry.source {
                    sources += entry.lines.indices.map { ApiRunLogSource(index: offset + $0, file: source.file, line: source.line) }
                }
                offset += entry.lines.count
            }
            guard !lines.isEmpty, let device = tail.device else { continue }
            let meta = Meta(device: device, key: tail.meta.key,
                            runID: tail.meta.runID, project: tail.meta.project, pid: tail.meta.pid, owner: tail.meta.owner)
            if let index = grouped.firstIndex(where: { $0.meta.pid == meta.pid && $0.meta.device == meta.device }) {
                let base = grouped[index].lines.count
                grouped[index].lines.append(contentsOf: lines)
                grouped[index].sources.append(contentsOf: sources.map {
                    ApiRunLogSource(index: base + $0.index, file: $0.file, line: $0.line)
                })
                if let reportPath { grouped[index].reportPath = reportPath }
            } else {
                grouped.append((meta, lines, reportPath, sources))
            }
        }
        return grouped.map {
            ApiMonitorRunLogEvent(device: $0.meta.device, runID: $0.meta.runID, project: $0.meta.project, pid: $0.meta.pid,
                                  owner: $0.meta.owner, lines: $0.lines, reportPath: $0.reportPath,
                                  sources: $0.sources.isEmpty ? nil : $0.sources)
        }
    }

    // MARK: - pure

    /// key を名乗った id → 宛先。1つならそれ。**2つ以上(同じ実体を指す別々の登録)なら run が使った登録の名前の宛先が
    /// その中にあるときだけそれ**(どれも同じ台を映すが、どれか分からないまま選ぶと run と関係の無い登録のタイルへ出す)。
    /// 無ければ nil = 決めずに待つ(シナリオが終われば名前の宛先で読み切る)
    static func destination(claimedBy ids: Set<String>, nameDestination: String) -> String? {
        if ids.count == 1 { return ids.first }
        return ids.contains(nameDestination) ? nameDestination : nil
    }

    /// 台帳が指しているイベントログ(パス → 持ち主)。device は名前の宛先 `<platform>:<lane.name>`(タイルを引くのは poll が
    /// key で行う。lane.name はプロファイルの devices[].name で、タイルの名前と限らない = Android のタイルは AVD 名)。
    /// lane.platform が nil のときは同じ record の他の lane の platform が1種類だけならそれを使い、
    /// 推せなければそのログは出さない(誤ったタイルへ流さない)
    static func references(records: [RunProgressRecord]) -> [String: Meta] {
        var refs: [String: Meta] = [:]
        for record in records {
            let platforms = Set(record.lanes.compactMap(\.platform))
            for lane in record.lanes {
                guard let path = lane.eventLog, isEventLogPath(path) else { continue }
                guard let platform = lane.platform ?? (platforms.count == 1 ? platforms.first : nil) else { continue }
                refs[path] = Meta(device: "\(platform):\(lane.name)", key: lane.key, runID: record.runID, project: record.project,
                                  pid: record.pid, owner: record.owner)
            }
        }
        return refs
    }

    /// 開いてよいのは `<…>/events/.inflight-<…>.ndjson` だけ(規律⑥)
    static func isEventLogPath(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        return path.hasPrefix("/") && name.hasPrefix(".inflight-") && name.hasSuffix(".ndjson")
            && url.deletingLastPathComponent().lastPathComponent == "events"
    }

    /// 持ち越しの断片 + 新しく読んだぶん → 完結した行(改行なし)と、次へ持ち越す断片
    static func split(carry: Data, chunk: Data) -> (complete: [Data], carry: Data) {
        var buffer = carry
        buffer.append(chunk)
        var lines: [Data] = []
        var start = buffer.startIndex
        while let newline = buffer[start...].firstIndex(of: 0x0A) {
            lines.append(Data(buffer[start..<newline]))
            start = buffer.index(after: newline)
        }
        return (lines, Data(buffer[start...]))
    }

    /// イベントログの1行 → 実行ログビューの行。stdout / host の `event` が `ScenarioEvent` として読めれば
    /// `ScenarioLogFormatter`(CLI の通常出力と同じ)・stderr と `text` はその文字列をそのまま1行・
    /// 読めない行は原文を1行(黙って捨てない)
    static func displayLines(rawLine: String) -> [String] {
        parse(rawLine: rawLine).lines
    }

    /// `displayLines` と、その行がシナリオの終わり(`scenarioFinished`)ならそのレポートのパス・ステップならソースの位置
    static func parse(rawLine: String) -> (lines: [String], reportPath: String?, source: (file: String, line: Int)?) {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], nil, nil) }
        guard let data = trimmed.data(using: .utf8),
              let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ([trimmed], nil, nil)
        }
        if let text = envelope["text"] as? String { return ([text], nil, nil) }
        guard let stream = envelope["stream"] as? String, stream == "stdout" || stream == "host",
              let eventObject = envelope["event"] as? [String: Any],
              let eventData = try? JSONSerialization.data(withJSONObject: eventObject),
              let event = try? JSONDecoder().decode(ScenarioEvent.self, from: eventData)
        else { return ([trimmed], nil, nil) }
        let reportPath = event.kind == "scenarioFinished" ? event.reportPath : nil
        let source = event.kind == "step" ? event.file.flatMap { file in
            event.line.flatMap { line in file.isEmpty || line <= 0 ? nil : (file, line) }
        } : nil
        return (ScenarioLogFormatter.lines(for: event, showsComments: true), reportPath, source)
    }

    // MARK: - I/O

    private static func open(path: String) -> Int32? {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            Darwin.close(fd)
            return nil
        }
        return fd
    }

    /// `offset` から**呼んだ時点のファイルサイズまで**を pread で読む(待たない・追記が続いても終わる)
    private static func readIncrement(fd: Int32, offset: Int64) -> (data: Data, newOffset: Int64) {
        var info = stat()
        guard fstat(fd, &info) == 0 else { return (Data(), offset) }
        let end = Int64(info.st_size)
        var position = offset
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while position < end {
            let want = Int(min(Int64(buffer.count), end - position))
            let count = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, want, off_t(position)) }
            if count > 0 {
                out.append(contentsOf: buffer[0..<count])
                position += Int64(count)
            } else if count < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }
        return (out, position)
    }
}
