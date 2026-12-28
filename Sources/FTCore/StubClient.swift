// StubClient.swift
// シナリオのプロセス側。最初の `stub` でつなぎ、シナリオの終わりまで1本の接続を持つ(閉じると宣言が消える)。DSL スレッド専有。

import Darwin
import Foundation

public final class StubScenarioState {
    private var access: StubAccess = .unavailable(reason: StubAccess.notRunning)
    private var descriptor: Int32?

    /// 返事を待つ上限(秒)。最初の1回は Emulator からの1往復(`EmulatorProbe` の上限 10 秒)を含む。尽きたら `stub` の失敗
    public static let replySeconds: Double = 20

    public init() {}
    deinit { if let descriptor { close(descriptor) } }

    public func configure(_ access: StubAccess) { self.access = access }

    /// 失敗の理由(英語)。nil = 効いた
    public func add(_ rule: StubRule) -> String? {
        if descriptor == nil, let reason = open() { return reason }
        switch exchange(.add(rule)) {
        case .success: return nil
        case .failure(let error): return error.message
        }
    }

    /// 宣言が無ければ何もしない
    public func clear() -> String? {
        guard descriptor != nil else { return nil }
        switch exchange(.clear) {
        case .success: return nil
        case .failure(let error): return error.message
        }
    }

    /// 1度も `stub` を呼んでいなければ nil
    public func report() -> Result<StubReport, StubDeclarationError>? {
        guard descriptor != nil else { return nil }
        return exchange(.report).map { $0.report ?? StubReport() }
    }

    private func open() -> String? {
        switch access {
        case .unavailable(let reason): return reason
        case .socket(let path, let device):
            guard let fd = try? UnixSocket.connect(path: path, closeOnExec: true) else { return StubAccess.notRunning }
            var limit = timeval(tv_sec: Int(Self.replySeconds), tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            descriptor = fd
            if case .failure(let error) = exchange(.open(device: device)) {
                close(fd)
                descriptor = nil
                return error.message
            }
            return nil
        }
    }

    private func exchange(_ request: StubRequest) -> Result<StubResponse, StubDeclarationError> {
        guard let descriptor, var data = try? JSONEncoder().encode(request) else { return .failure(.init("not connected")) }
        data.append(0x0A)
        guard RunLockLineChannel.writeAll(descriptor, data),
              let line = UnixSocket.readLine(descriptor, limit: StubControl.requestLimitBytes),
              let response = try? JSONDecoder().decode(StubResponse.self, from: line) else {
            return .failure(.init("the stub relay did not answer (the services may have stopped)"))
        }
        if let error = response.error { return .failure(.init(error)) }
        return .success(response)
    }
}
