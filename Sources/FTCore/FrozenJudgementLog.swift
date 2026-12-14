// 凍結の判定の入力(どの絵が一様と読まれたか)と、その時点のデバイスの応答(木の読み・入力の受理)を
// `.fleetest/` の下に残す。結果 JSON の契約には載せない(判定の材料を貯めて後から読むための記録)。
//
// - 1行 JSON を `frozen-judgements.log` へ追記する(`FrozenJudgementFacts`)。絵は `frozen-judgements/` の PNG で、
//   行の `screenshotPath` が指す。**言えない欄は省く**(nil = 測っていない。「応答なし」とは別)
// - 書くのは判定が出たとき(疑い・確定・注入)だけ = 健全なデバイスでは何も増えない
// - 絵は新しい `maxPictures` 枚だけ残す

import Foundation

public struct FrozenJudgementFacts: Codable, Equatable, Sendable {
    public enum Site: String, Codable, Sendable {
        /// run 前のトリアージ(`BlankWorkerTriage.observedVerdict`)
        case preRunTriage = "pre-run-triage"
        /// シナリオの失敗証跡の絵が一様で、ワーカーを外すとき(`RunOrchestrator.retireUnusable`)。
        /// 絵は外す時点で撮り直したもので、シナリオが判定に使った絵ではない(判定した側の絵は
        /// シナリオのレポートの失敗スクリーンショット)
        case laneRetire = "lane-retire"
    }

    /// 木の読みの結果
    public struct TreeRead: Codable, Equatable, Sendable {
        public enum Outcome: String, Codable, Sendable { case read, failed, noAnswer = "no-answer" }
        public let outcome: Outcome
        /// `read` のときだけ
        public let elements: Int?
        public init(outcome: Outcome, elements: Int? = nil) {
            self.outcome = outcome
            self.elements = elements
        }
    }

    public let site: Site
    public let key: String?
    public let label: String?
    public let scenario: String?
    /// `FrozenEvidence.label` の並び(注入は `injected`)
    public let evidence: [String]
    /// 保存した絵の絶対パス。撮れなかった・注入のときは nil
    public var screenshotPath: String?
    /// 保存した絵が一様フレームか(`BlankFrameDetector.uniformBlankness`。デコードできなければ nil)
    public var screenshotUniform: Bool?
    /// その時点の木の読み。読みに行かなかったときは nil
    public let tree: TreeRead?
    /// 一様が続いた後に画面を変える入力(nudge)を送った結果。`rendered` = 描画が戻った / `still-uniform`。送っていなければ nil
    public let nudge: String?

    public init(site: Site, key: String?, label: String?, scenario: String? = nil, evidence: [String],
                screenshotPath: String? = nil, screenshotUniform: Bool? = nil,
                tree: TreeRead? = nil, nudge: String? = nil) {
        self.site = site
        self.key = key
        self.label = label
        self.scenario = scenario
        self.evidence = evidence
        self.screenshotPath = screenshotPath
        self.screenshotUniform = screenshotUniform
        self.tree = tree
        self.nudge = nudge
    }
}

public enum FrozenJudgementLog {
    public static let fileName = "frozen-judgements.log"
    public static let pictureDirectory = "frozen-judgements"
    /// 残す絵の枚数(PNG 1枚 0.1〜1MB 前後 × 20 = 上限の目安)。判定が出るのは稀なので古い順に捨てる
    public static let maxPictures = 20

    /// 木を1回読む(期限つき)。読めた = `read`・throw = `failed`・期限切れ = `no-answer`
    public static func readTree(
        of driver: any AppDriver, seconds: Double = 5
    ) async -> FrozenJudgementFacts.TreeRead {
        enum Result: Sendable { case read(Int), failed }
        let held = UncheckedTransfer(driver)
        let result = await DeadlineRace.first(seconds: seconds) { () -> Result in
            do { return .read(try await held.value.snapshot().elements.count) } catch { return .failed }
        }
        switch result {
        case .read(let count)?: return .init(outcome: .read, elements: count)
        case .failed?: return .init(outcome: .failed)
        case nil: return .init(outcome: .noAnswer)
        }
    }

    /// 絵を保存して1行を追記し、書いた行を返す(書けなければ nil。記録の失敗で判定を止めない)。
    /// `facts.screenshotPath` は呼び手が渡さず、`screenshot` を保存したパスをここで入れる
    @discardableResult
    public static func record(_ facts: FrozenJudgementFacts, screenshot: Data?, stateDir: URL,
                              now: Date = Date()) -> String? {
        let fm = FileManager.default
        var facts = facts
        if let screenshot, !screenshot.isEmpty {
            let dir = stateDir.appendingPathComponent(pictureDirectory)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "")
            let name = "\(sanitized(facts.key ?? facts.label ?? "unknown"))-\(stamp)-\(UUID().uuidString.prefix(6)).png"
            let url = dir.appendingPathComponent(name)
            if (try? screenshot.write(to: url, options: .atomic)) != nil {
                facts.screenshotPath = url.path
                prunePictures(in: dir)
            }
            if facts.screenshotUniform == nil {
                facts.screenshotUniform = BlankFrameDetector.uniformBlankness(pngData: screenshot)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(facts), let json = String(data: data, encoding: .utf8) else { return nil }
        let line = "\(ISO8601DateFormatter().string(from: now)) \(json)\n"
        try? fm.createDirectory(at: stateDir, withIntermediateDirectories: true)
        let logURL = stateDir.appendingPathComponent(fileName)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: logURL, options: .atomic)
        }
        return line
    }

    private static func sanitized(_ text: String) -> String {
        String(text.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
    }

    private static func prunePictures(in dir: URL) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let pngs = urls.filter { $0.pathExtension == "png" }
        guard pngs.count > maxPictures else { return }
        let dated = pngs.map { url -> (URL, Date) in
            (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                ?? .distantPast)
        }.sorted { $0.1 < $1.1 }
        for (url, _) in dated.prefix(pngs.count - maxPictures) { try? fm.removeItem(at: url) }
    }
}
