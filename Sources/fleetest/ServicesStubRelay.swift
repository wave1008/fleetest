// `x-fleetest-stub: true` のサービスと `x-fleetest-fakes` の中継(StubProxy)と、シナリオから宣言を受ける口(StubControl)の持ち主。寿命は ServicesSession と同じ。

import FTAndroid
import FTCore
import FTServices
import Foundation

final class ServicesStubRelay {
    private let control: StubControl
    private var proxies: [StubProxy] = []

    /// 宣言が無ければ nil。途中で失敗したら立てた分を止めてから投げる
    static func start(_ forwards: [StubForward], workspaceRoot: URL, log: (String) -> Void) throws -> ServicesStubRelay? {
        guard !forwards.isEmpty else { return nil }
        let relay = ServicesStubRelay()
        do {
            for forward in forwards {
                let external: ExternalUpstream?
                do {
                    external = try forward.forwardTo.map {
                        try ExternalUpstream(url: $0, allowedDomains: try ScenarioSandbox.machineSettings().allowedDomains ?? [],
                                             writes: forward.forwardWrites)
                    }
                } catch {
                    throw ServicesError(phase: .start, detail: "x-fleetest-fakes.\(forward.service).forwardTo: \(error.localizedDescription)")
                }
                let service = forward.service, said = LockedValue<Set<String>>([])
                do {
                    relay.proxies.append(try StubProxy(
                        listenAddress: forward.listenIP, listenPort: UInt16(clamping: forward.listenPort),
                        upstreamPort: forward.upstreamPort.map { UInt16(clamping: $0) }, external: external, control: relay.control,
                        onUnreachable: { reason in  // 同じ理由は1回だけ(シナリオの分はシナリオの警告にも出る)
                            guard said.withLock({ $0.insert(reason).inserted }) else { return }
                            ConsoleOut.err("⚠️ services: the relay of \(service) \(reason)")
                        }))
                } catch {
                    throw ServicesError(phase: .start, detail: "the \(forward.upstreamPort == nil ? "stand-in" : "stub") relay of \(forward.service) cannot listen on"
                        + " \(forward.listenIP):\(forward.listenPort) (\(error.localizedDescription))")
                }
                if let url = forward.forwardTo {
                    log("→ services: relay on \(forward.listenIP):\(forward.listenPort) (\(forward.service)) → \(url)"
                        + " (requests that no stub or fake answers are sent there; besides GET, HEAD and OPTIONS, "
                        + (forward.forwardWrites.isEmpty ? "none, because forwardWrites is not set)" : "only \(forward.forwardWrites.joined(separator: ", ")))"))
                    continue
                }
                log(forward.upstreamPort == nil
                    ? "→ services: stand-in relay on \(forward.listenIP):\(forward.listenPort) (\(forward.service), no real server)"
                    : "→ services: stub relay on \(forward.listenIP):\(forward.listenPort) → \(forward.service)")
            }
            do {
                try relay.control.start(path: StubControl.socketPath(workspaceRoot: workspaceRoot), ports: relay.proxies.map(\.listenPort))
            } catch {
                throw ServicesError(phase: .start, detail: (error as? StubDeclarationError)?.message
                    ?? "the stub relay cannot open its control socket (\(error.localizedDescription))")
            }
        } catch {
            relay.stop()
            throw error
        }
        return relay
    }

    private init() { control = StubControl(emulatorProbe: Self.probeFromEmulator) }

    func stop() {
        control.stop()
        for proxy in proxies { proxy.stop() }
        proxies = []
    }

    /// ゲストから中継へ届くのを待つ上限(秒)。根拠: 起動直後の Wi-Fi は boot の完了から 1〜5 秒でつながる(実測)。
    /// 尽きたら `stub` の行の失敗(理由は nc / adb の出力)
    private static let probeSeconds: Double = 10

    @Sendable private static func probeFromEmulator(serial: String, port: UInt16, target: String) -> String? {
        guard let adb = try? AndroidDriver.findADB() else { return "adb was not found" }
        let command = "printf 'GET \(target) HTTP/1.1\\r\\nHost: 10.0.2.2\\r\\n\\r\\n' | nc -w 2 10.0.2.2 \(port)"
        let deadline = ProcessInfo.processInfo.systemUptime + probeSeconds
        var last = ""
        repeat {
            guard let result = try? Shell.run([adb, "-s", serial, "shell", command], timeout: 5) else {
                return "adb did not answer"
            }
            if result.output.contains(" 204 ") { return nil }
            last = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            Thread.sleep(forTimeInterval: 0.5)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return last.isEmpty ? "no answer within \(Int(probeSeconds))s" : last
    }
}
