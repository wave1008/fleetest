// doctor / ft_doctor の OCR 確認の判定(文言は呼び手ごと)。
//
// **サンドボックスの中では、正常な Mac でも OCR が何も読めないことがある**(実測: `sandbox-exec` で mach 接続か
// ~/Library への書き込みを塞ぐと、その実行ファイルの認識器のコンパイルが `e5rt_e5_compiler_compile call failed` で
// 落ちて読めない。外で1回読ませてキャッシュができた後は中でも読める = 中の結果は故障の証拠にも健全の証拠にもならない)。エージェントのシェルのサンドボックスで doctor を撃つとこの形になり、❌ と
// 「再起動で戻った」を出すと利用者に不要な再起動をさせた。判定は「このプロセスがサンドボックスの中か」
// (`ProcessSandbox`)だけで決める —— Vision のエラー文言では分けない(書式が変わると黙って壊れる)。
//
// **同じ Mac のほかの fleetest(別のクローンの host-metrics)の OCR の確かめと重ねない**: 実行ファイルの違う2本の
// OCR が重なると片方が何も読めない(`VisionLiveness.refreshIfStale` と同じ形)。host-metrics の確かめと同じロックを待って取ってから
// 撃つ。期限まで取れなかった回の「読めなかった」は取り合いと区別できないので ❌ に数えない(`undeterminedContended`)

import Darwin
import Foundation

public enum OCRReaderCheck: Equatable, Sendable {
    /// macOS が対応していない(故障ではない)
    case unsupported
    case alive
    /// サンドボックスの外で・取り合わずに読めなかった = 読み手の故障。`reason` は Vision の答え(表示だけ・分岐に使わない)
    case dead(reason: String?)
    /// サンドボックスの中で読めなかった = この結果からは判定できない(❌ に数えない)
    case undeterminedInSandbox
    /// ほかのプロセスの OCR の確かめが期限まで終わらず、重ねて撃って読めなかった = 判定できない(❌ に数えない・再起動を案内しない)
    case undeterminedContended

    /// 純粋関数。`alive` は対応しているときだけ意味を持つ。`contended` に既定値を置かない(渡し忘れると取り合いを ❌ に数える)
    public static func verdict(supported: Bool, alive: Bool, sandboxed: Bool, contended: Bool,
                               failure: String?) -> OCRReaderCheck {
        guard supported else { return .unsupported }
        if alive { return .alive }
        if sandboxed { return .undeterminedInSandbox }
        return contended ? .undeterminedContended : .dead(reason: failure)
    }

    /// ほかのプロセスの確かめを待つ上限 = 相手の確かめの期限(`VisionLivenessProbe.deadlineSeconds` = 初回コンパイル込み)
    public static let lockWaitSeconds = VisionLivenessProbe.deadlineSeconds

    /// 実際に埋め込みの絵を読ませて判定する(非対応なら撃たない)。`onWait` はほかのプロセスの確かめを待ち始めたときに1回だけ呼ぶ
    public static func run(onWait: (@Sendable () -> Void)? = nil) async -> OCRReaderCheck {
        guard OCRSupport.isSupported else { return .unsupported }
        let lock = await VisionLiveness.awaitProbeLock(.ocr, timeoutSeconds: 0)
        let held: VisionLiveness.ProbeLockWait
        if case .busy = lock {
            onWait?()
            held = await VisionLiveness.awaitProbeLock(.ocr, timeoutSeconds: lockWaitSeconds)
        } else {
            held = lock
        }
        defer { if case .acquired(let fd, _) = held, fd >= 0 { close(fd) } }
        let failure = await RegionText.readerFailure()
        return verdict(supported: true, alive: failure == nil, sandboxed: failure == nil ? false : ProcessSandbox.isSandboxed,
                       contended: held == .busy, failure: failure)
    }
}

public enum ProcessSandbox {
    /// このプロセスが Seatbelt(`sandbox-exec`・アプリのサンドボックス)の中か。
    /// `sandbox_check(pid, nil, 0)` は中で 1・外で 0(sandbox.h は SDK に無いので dlsym で引く)。
    /// 引けなければ false = 従来どおりの ❌ に倒す(誤って「判定できない」と黙らせない)
    public static var isSandboxed: Bool {
        typealias SandboxCheck = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_check") else { return false }
        return unsafeBitCast(symbol, to: SandboxCheck.self)(getpid(), nil, 0) == 1
    }
}
