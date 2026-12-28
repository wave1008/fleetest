// StubControl.swift
// シナリオのプロセス(StubClient)が中継(StubProxy)へ宣言を伝える口。サービスを起こしたプロセス(run / `services up` の常駐)が unix ソケットで待つ。
// ワイヤ: 1接続 = 1シナリオ。JSON 1行の要求(StubRequest)に JSON 1行の返事(StubResponse)。**接続が閉じたら宣言は消える**
// (シナリオが途中で死んでも、次のシナリオへ残らない)。
// ソケットのパスはプロジェクトから決まる(`socketPath(projectRoot:)`)= 別のプロセスが起こしたサービスにも届く。

import CryptoKit
import Darwin
import Foundation

enum StubRequest: Codable, Equatable {
    case open(device: StubDevice)
    case add(StubRule)
    case clear
    case report
}

struct StubResponse: Codable, Equatable {
    /// 断った理由(英語)。nil = 受け付けた
    var error: String?
    var report: StubReport?
}

/// 子へ渡す「スタブの口」(`DeviceSessionHandoff.stubs`)。
public enum StubAccess: Codable, Sendable, Equatable {
    case socket(path: String, device: StubDevice)
    /// `stub` を呼んだ行で、この理由(英語)で失敗にする
    case unavailable(reason: String)

    public static let notRunning = "no stub relay is running for this project."
        + " Add `x-fleetest-stub: true` to the service in scripts/compose.yaml; the relay runs while the services are up"
        + " (a run starts them; when running one scenario on its own, start them first with `fleetest services up`)"
    public static let physicalDevice = "stub works only on iOS Simulators and Android Emulators (this is a physical device)."
        + " Exclude physical devices from this test with @ExcludesDevice(.physical)"

    public static func resolve(projectRoot: URL, connection: DriverConnection,
                               socketExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> StubAccess {
        if connection.physical { return .unavailable(reason: physicalDevice) }
        let device: StubDevice
        if connection.platform == "android" {
            guard let serial = connection.serial, serial.hasPrefix("emulator-") else { return .unavailable(reason: physicalDevice) }
            device = .emulator(serial: serial)
        } else {
            guard let udid = connection.udid else {
                return .unavailable(reason: "the Simulator's UDID is unknown on this launch path; run with a profile or with --udid")
            }
            device = .simulator(udid: udid.uppercased())
        }
        let path = StubControl.socketPath(projectRoot: projectRoot)
        return socketExists(path) ? .socket(path: path, device: device) : .unavailable(reason: notRunning)
    }

    var socketPath: String? { if case .socket(let path, _) = self { return path } else { return nil } }
}

/// 宣言の表と、シナリオからの接続を受ける口。
public final class StubControl: Sendable {
    /// Emulator のゲストから中継へ、この番号のポートの `probeTarget(token)` を1回要求する。届けられなければ理由(英語)
    public typealias EmulatorProbe = @Sendable (_ serial: String, _ port: UInt16, _ target: String) -> String?

    private let table = LockedValue(StubTable())
    private let probes = LockedValue<[String: ConnectionOwner]>([:])
    /// 通信元を見分けられると確かめた Emulator(シリアル → qemu の pid)。起動し直すと pid が変わる = 確かめ直す
    private let verified = LockedValue<[String: pid_t]>([:])
    private let emulatorProbe: EmulatorProbe
    private let ports = LockedValue<[UInt16]>([])
    private let listener = LockedValue<(loop: AcceptLoop, path: String)?>(nil)
    private let connections = LockedValue<Set<Int32>>([])

    /// 1つの要求の上限(バイト)。応答の本文を運ぶ。超えたら接続を閉じる(子は「中継が閉じた」で失敗する)
    static let requestLimitBytes = 16 * 1024 * 1024

    public init(emulatorProbe: @escaping EmulatorProbe) { self.emulatorProbe = emulatorProbe }

    /// ユーザーごとの一時フォルダ(環境変数 TMPDIR に依らない = ターミナル・MCP・ssh のどこから見ても同じ)
    public static func socketPath(projectRoot: URL) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        let base = length > 0 ? String(cString: buffer) : "/tmp/"
        let real = realpath(projectRoot.path, nil).map { pointer -> String in
            defer { free(pointer) }
            return String(cString: pointer)
        } ?? projectRoot.path
        let digest = SHA256.hash(data: Data(real.utf8)).map { String(format: "%02x", $0) }.joined().prefix(12)
        return base + "fleetest-stub-\(digest).sock"
    }

    // MARK: 中継から

    var hasSessions: Bool { table.withLock { $0.hasSessions } }
    func decide(device: StubDevice, method: String, target: String) -> StubTable.Decision {
        table.withLock { $0.decide(device: device, method: method, target: target) }
    }
    func noteDropped() { table.withLock { $0.noteDropped() } }

    private static let probePrefix = "/__fleetest_stub_probe/"
    static func probeTarget(_ token: String) -> String { probePrefix + token }
    static func probeToken(target: String) -> String? {
        target.hasPrefix(probePrefix) ? String(target.dropFirst(probePrefix.count)) : nil
    }
    func recordProbe(token: String, owner: ConnectionOwner) { probes.withLock { $0[token] = owner } }

    // MARK: 待ち受け

    /// `ports` = 中継の待ち受け。同じパスで生きている待ち受けがあれば投げる(横取りすると相手の宣言が届かなくなる)
    public func start(path: String, ports: [UInt16]) throws {
        if let existing = try? UnixSocket.connect(path: path, closeOnExec: true) {
            close(existing)
            throw StubDeclarationError("another stub relay of this project is already running (\(path))")
        }
        self.ports.value = ports
        let fd = try UnixSocket.listen(path: path)
        do {
            let loop = try AcceptLoop(listener: fd, name: "fleetest-stub-control") { [weak self] client in
                guard let self else { close(client); return false }
                self.connections.withLock { _ = $0.insert(client) }
                Thread.detachNewThread { [weak self] in
                    self?.serve(client)
                    self?.connections.withLock { _ = $0.remove(client) }
                    close(client)
                }
                return true
            }
            listener.withLock { $0 = (loop, path) }
        } catch {
            close(fd)
            unlink(path)
            throw error
        }
    }

    public func stop() {
        let current = listener.withLock { value in
            defer { value = nil }
            return value
        }
        guard let current else { return }
        unlink(current.path)
        current.loop.stop()
        connections.withLock { for fd in $0 { shutdown(fd, SHUT_RDWR) } }
    }

    private func serve(_ client: Int32) {
        var session: Int?
        defer { if let session { table.withLock { $0.close(session) } } }
        while let line = UnixSocket.readLine(client, limit: Self.requestLimitBytes) {
            var response = StubResponse()
            if let request = try? JSONDecoder().decode(StubRequest.self, from: line) {
                switch request {
                case .open(let device):
                    if let reason = refusal(device) { response.error = reason } else {
                        session = table.withLock { $0.open(device: device) }
                    }
                case .add(let rule):
                    if let session { table.withLock { $0.add(rule, to: session) } } else { response.error = "no session" }
                case .clear: if let session { table.withLock { $0.clear(session) } }
                case .report: response.report = session.map { id in table.withLock { $0.report(id) } }
                }
            } else {
                response.error = "unreadable request"
            }
            guard var data = try? JSONEncoder().encode(response) else { return }
            data.append(0x0A)
            guard RunLockLineChannel.writeAll(client, data) else { return }
        }
    }

    // MARK: Emulator の通信元を見分けられるか

    /// nil = 見分けられる。**起動の引数ではなく実際の1往復で確かめる**(利用者・Android Studio が起動した台、Emulator の版の違いを問わない)
    private func refusal(_ device: StubDevice) -> String? {
        guard case .emulator(let serial) = device else { return nil }  // Simulator は親プロセスから必ず決まる
        if let pid = verified.withLock({ $0[serial] }), ProcessLiveness.isAlive(pid) { return nil }
        guard let port = ports.value.first else { return "the relay has no port" }
        let token = UUID().uuidString
        let failure = emulatorProbe(serial, port, Self.probeTarget(token))
        let owner = probes.withLock { $0.removeValue(forKey: token) }
        switch owner {
        case .device(let found, let pid)? where found == device:
            verified.withLock { $0[serial] = pid }
            return nil
        case .none:
            return "\(serial) could not reach the relay at 10.0.2.2:\(port)" + (failure.map { " (\($0))" } ?? "")
                + "; check that the Emulator's Wi-Fi is on"
        case let owner?:
            return "requests from \(serial) cannot be told apart from those of other Emulators"
                + " (they arrive from \(Self.describe(owner))). Restart this Emulator with fleetest"
                + " (`fleetest devices down --profile <run profile>`, then run again): fleetest starts Emulators with their own network"
        }
    }

    private static func describe(_ owner: ConnectionOwner) -> String {
        switch owner {
        case .device(let device, _): return device.label
        case .other("netsimd"): return "netsimd, the network process shared by the Emulators on this Mac"
        case .other(let process): return process
        case .notFound: return "an unknown process"
        }
    }
}
