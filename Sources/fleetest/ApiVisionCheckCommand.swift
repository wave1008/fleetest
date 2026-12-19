// `fleetest api vision-check`: 新しく起こしたプロセスで Vision の特徴量を1回確かめ、判定を1行の JSON で返す。
// 起こすのは `VisionColdCheck`(モニターの host-metrics の確かめ)。出力の形はそちらと対(`VisionColdCheck.Verdict`)。
// 台帳には書かない(書くのは起こした側 = 鮮度・連続失敗の扱いを1箇所に保つ)。
import ArgumentParser
import FTCore
import Foundation

struct ApiVisionCheckCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "vision-check",
        abstract: "Check Apple Vision image feature prints once in this fresh process and print the verdict as one JSON line"
            + " (started by the monitor's host-metrics; does not write the liveness ledger)")

    func run() async throws {
        let failure = await VisionLivenessProbe.featurePrintFailure()
        ConsoleOut.out(VisionColdCheck.encode(VisionColdCheck.Verdict(failure: failure)))
    }
}
