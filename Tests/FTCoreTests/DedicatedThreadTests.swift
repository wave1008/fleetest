// 呼び手が同期で終わりを待つ仕事(子のパイプの読み書き・待受の準備)を共有の列(非 overcommit)に載せない(`DedicatedThread` の doc)。
// 協調スレッドがコア数ぶん同期の待ちで塞がっていると、共有の列に載せた仕事は始まらず、その終わりを同期で待つ呼び手が永久に返らない。

import Foundation
import XCTest
@testable import FTCore

private func blockOnGate(_ gate: DispatchSemaphore, _ started: DispatchSemaphore) {
    started.signal()
    gate.wait()
}

final class DedicatedThreadTests: XCTestCase {

    /// 協調スレッドをコア数より多く塞ぎ、`body` を別スレッドで走らせて返るまで待つ。返らなければ nil
    /// (`body` の結果は終わってから書く。走っている間に `LockedValue` を握ると、返らない形で読み手まで止まって赤にならない)
    private func runWhileCooperativeThreadsAreBlocked<T: Sendable>(_ body: @escaping @Sendable () -> T) -> T? {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let blockers = cores + 4
        let gate = DispatchSemaphore(value: 0)
        let started = DispatchSemaphore(value: 0)
        for _ in 0..<blockers {
            // 高い優先度で塞ぐ = それ以下の QoS の帯が全部塞がる(待つ仕事の QoS に赤の条件を左右させない)
            Task.detached(priority: .high) { blockOnGate(gate, started) }
        }
        defer { for _ in 0..<blockers { gate.signal() } }
        // 協調スレッドの数はコア数で頭打ち = 始まるのはコア数ぶんだけ(残りは枠が空かないので待たない)
        let blocked = (0..<cores).filter { _ in started.wait(timeout: .now() + 2) == .success }.count
        // 塞げなかったら前提が崩れている(直しを外しても緑になる)ので通さない
        XCTAssertEqual(blocked, cores, "could not block every cooperative thread: the test would pass without the fix")

        let result = LockedValue<T?>(nil)
        let finished = DispatchSemaphore(value: 0)
        Thread {
            let value = body()
            result.withLock { $0 = value }
            finished.signal()
        }.start()
        // 正常なら数十 ms。始まらない形では永久に待つ
        guard finished.wait(timeout: .now() + 15) == .success else { return nil }
        return result.withLock { $0 }
    }

    /// 協調スレッドを塞いだまま `Shell.run` が返り、出力も読めること
    func testShellRunReturnsWhileTheCooperativeThreadsAreAllBlocked() {
        let output = runWhileCooperativeThreadsAreBlocked { (try? Shell.run(["echo", "drained"]))?.output ?? "" }
        XCTAssertNotNil(output, "Shell.run did not return while the cooperative threads were blocked: the pipe reader never started")
        XCTAssertEqual(output?.trimmingCharacters(in: .whitespacesAndNewlines), "drained")
    }

    /// 協調スレッドを塞いだまま `SandboxProxy` の待受が始まること(init は準備完了の通知を同期で待つ)
    func testSandboxProxyStartsWhileTheCooperativeThreadsAreAllBlocked() {
        let port = runWhileCooperativeThreadsAreBlocked { () -> UInt16 in
            guard let proxy = try? SandboxProxy(allowedDomains: ["example.com"]) else { return 0 }
            defer { proxy.stop() }
            return proxy.port
        }
        XCTAssertNotNil(port, "SandboxProxy.init did not return while the cooperative threads were blocked: the listener's state never arrived")
        XCTAssertNotEqual(port ?? 0, 0)
    }

    /// 子のパイプを読み書きするループを `DispatchQueue.global(...)` の仕事に書かない
    func testNoPipeReaderIsDispatchedOntoASharedGlobalQueue() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
        let ioWords = ["availableData", " read(", ".read(upToCount", "readData(", "readToEnd(", "poll(", "write(contentsOf"]
        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")
            for (index, line) in lines.enumerated() {
                let code = line.components(separatedBy: "//")[0]
                guard code.contains("DispatchQueue.global("), code.contains(".async") else { continue }
                var body: [String] = []
                let opens = code.filter { $0 == "{" }.count, closes = code.filter { $0 == "}" }.count
                if opens > 0 && opens == closes {
                    // 1行で閉じる仕事は本体をその行だけにする(次の行からの読み取りは無関係な行を拾う)
                    body = [String(code.drop { $0 != "{" })]
                } else {
                    // 仕事の本体 = 次の行から、同じ字下げの閉じ括弧の行まで
                    let indent = line.prefix { $0 == " " }
                    for next in lines[(index + 1)...] {
                        if next.hasPrefix(indent + "}") { break }
                        body.append(next.components(separatedBy: "//")[0])
                    }
                }
                let joined = body.joined(separator: "\n")
                if ioWords.contains(where: { joined.contains($0) }) {
                    offenders.append("\(relative):\(index + 1)")
                }
            }
        }
        XCTAssertEqual(offenders, [], """
            pipe I/O runs on DispatchQueue.global(...): when the cooperative threads are blocked it never starts and \
            the caller waiting for it hangs. Start it with DedicatedThread.start(name:) instead
            """)
    }
}
