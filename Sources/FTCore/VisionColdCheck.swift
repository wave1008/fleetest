// Vision の特徴量の確かめを、新しく起こした `fleetest api vision-check` で行う(`VisionLivenessProbe` の featurePrint が使う)。
// 縮退(違う絵に同じ特徴量)はプロセスで最初の特徴量に出るので、長く生きる host-metrics の中の確かめでは捉えられない。
// 出力の契約: 子は stdout に1行の JSON `{"failure": <文字列 | null>}` を書いて 0 で終わる(`ApiVisionCheckCommand` と対)。
// 判定が取れない(起こせない・期限切れ・非ゼロ・読めない)ときは `.unavailable` = 呼び手はこのプロセスで確かめる(死と言わない)。
import Foundation

public enum VisionColdCheck {
    public struct Verdict: Codable, Equatable, Sendable {
        /// nil = 生。失敗は1文
        public var failure: String?
        public init(failure: String?) { self.failure = failure }

        // nil も `"failure": null` として書く(合成の encode は nil の鍵を落とし、読む側で「欠けた出力」と区別できない)
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(failure, forKey: .failure)
        }
    }

    public enum Outcome: Equatable, Sendable {
        case verdict(String?)
        case unavailable(String)
    }

    /// 子の上限(秒)。確かめ全体の期限(`VisionLivenessProbe.deadlineSeconds`)より先に打ち切り、そのときは unavailable =
    /// このプロセスで確かめ直す。健全な機械で子の全体は約 1〜2 秒(Vision の読み込みを含む)なので、10 倍の余裕
    static let timeoutSeconds: Double = 20

    public static func encode(_ verdict: Verdict) -> String {
        guard let data = try? JSONEncoder().encode(verdict), let line = String(data: data, encoding: .utf8) else {
            return #"{"failure":"could not encode the verdict"}"#
        }
        return line
    }

    /// 子の出力から判定を読む(純粋)。非ゼロ・最後の行が契約の形でなければ unavailable
    static func decode(status: Int32, output: String) -> Outcome {
        guard status == 0 else { return .unavailable("the check process exited with status \(status)") }
        guard let line = output.split(separator: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
              let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object.keys.contains("failure") else {
            return .unavailable("the check process printed no verdict")
        }
        return .verdict(object["failure"] as? String)
    }

    /// 子を起こすのは `fleetest` 自身から呼ばれたときだけ(テスト・他の実行ファイルは子のコマンドを持たない)
    static func shouldRun(executableName: String?) -> Bool { executableName == "fleetest" }

    public static func run(executable: URL? = ExecutablePath.current) async -> Outcome {
        guard let executable, shouldRun(executableName: executable.lastPathComponent) else {
            return .unavailable("not running as fleetest")
        }
        let output = TemporaryDirectory.url
            .appendingPathComponent("fleetest-vision-check-\(getpid())-\(UUID().uuidString).out")
        guard FileManager.default.createFile(atPath: output.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: output) else {
            return .unavailable("could not create the output file")
        }
        defer { try? FileManager.default.removeItem(at: output) }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["api", "vision-check"]
        process.environment = ParentDeathWatch.childEnvironment()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .utility
        do {
            try process.run()
        } catch {
            try? handle.close()
            return .unavailable("could not start the check process: \(error.localizedDescription)")
        }
        try? handle.close()
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while process.isRunning, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        if process.isRunning {
            process.terminate()
            let killAt = Date().addingTimeInterval(Shell.killGraceSeconds)
            while process.isRunning, Date() < killAt {
                try? await Task.sleep(for: .milliseconds(50))
            }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            return .unavailable("the check process did not finish within \(Int(timeoutSeconds))s")
        }
        let text = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        return decode(status: process.terminationStatus, output: text)
    }
}
