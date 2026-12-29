// ExternalUpstream.swift
// StubProxy の接続先が外部の HTTPS のサーバーのときの部品。StubProxy へは socketpair の片側を渡し、もう片側で TLS・宛先の検め・ヘッダの書き換えを行う
// (StubProxy の転送の3経路は、手元のサーバーへの接続と同じ平文の fd として扱う)。
// 書き換えるのはヘッダだけ。本文に書かれた URL は触らない(アプリはそこへ直接つなぐ)。リダイレクトは追わない。

import Darwin
import Foundation
import Network
import Security

public final class ExternalUpstream: Sendable {
    public struct Invalid: Error, LocalizedError {
        let reason: String
        public var errorDescription: String? { reason }
    }

    public let host: String
    public let port: UInt16
    /// つなぐたびに評価する(自機のアドレスは、常駐の間に変わる)
    private let destinationPolicy: @Sendable () -> ProxyDestinationPolicy
    private let extraAnchors: [Data]
    /// 流してよい書き込み(`forwardWrites`)
    private let writes: [StubEndpoint]
    /// 名前引き・TCP・TLS の握手を合わせて待つ上限(秒)。アプリの通信の期限(多くは 10 秒以上)より短くして、理由を言えるうちに返す
    static let connectSeconds: Double = 8

    public convenience init(url: String, allowedDomains: [String], writes: [String]) throws {
        try self.init(url: url, allowedDomains: allowedDomains, writes: writes, destinationPolicy: { .standard() }, extraAnchors: [])
    }

    /// `extraAnchors` = 追加で信頼する認証局の証明書(DER)。テストだけが渡す(利用者の認証局はキーチェーンで信頼される)
    init(url: String, allowedDomains: [String], writes: [String], destinationPolicy: @escaping @Sendable () -> ProxyDestinationPolicy, extraAnchors: [Data]) throws {
        guard let (host, port) = Self.destination(of: url) else { throw Invalid(reason: Self.expectedForm) }
        guard SandboxDomainPolicy.allows(host: host, port: port, patterns: allowedDomains) else {
            let entry = "\(host.contains(":") ? "[\(host)]" : host):\(port)"
            throw Invalid(reason: "\(entry) is not allowed on this Mac. Add \"\(entry)\" to sandbox.allowedDomains in ~/.config/fleetest/config.json")
        }
        self.writes = try writes.map {
            switch Self.write(from: $0) {
            case .success(let endpoint): return endpoint
            case .failure(let error): throw Invalid(reason: error.message)
            }
        }
        self.host = host
        self.port = port
        self.destinationPolicy = destinationPolicy
        self.extraAnchors = extraAnchors
    }

    /// 書かなくても流すメソッド。ほかは、共有の環境のデータを変えうる
    private static let readMethods: Set<String> = ["GET", "HEAD", "OPTIONS"]

    /// `forwardWrites` の1行(`"POST /api/v1/auth/*"`)
    public static func write(from text: String) -> Result<StubEndpoint, StubDeclarationError> {
        StubEndpoint.parse(text).flatMap {
            readMethods.contains($0.method) ? .failure(.init("\"\(text)\": \($0.method) requests are always sent, so list only the others")) : .success($0)
        }
    }

    /// 流さない理由。nil = 流してよい
    func refusal(method: String, target: String) -> String? {
        if Self.readMethods.contains(method) { return nil }
        let what = "did not send \(method) \(StubTable.hidingQueryValues(target)) to \(origin)"
        guard writes.contains(where: { $0.matches(method: method, target: target) }) else {
            return "\(what): forwardWrites in compose.yaml does not list it (answer it with stub or fake, or list it there)"
        }
        // `/auth/../orders` は `/auth/*` に当たるが、サーバーは `/orders` と読みうる
        return Self.hasDotSegment(target) ? "\(what): a path with \".\" or \"..\" can reach another path than the one forwardWrites lists" : nil
    }

    /// 区切りの `%2F` `%5C`・`..;x` も、`..` と読むサーバーがある
    private static func hasDotSegment(_ target: String) -> Bool {
        StubEndpoint.normalized(Array(StubEndpoint.pathOnly(target).utf8))
            .replacingOccurrences(of: "%2F", with: "/").replacingOccurrences(of: "%5C", with: "/").replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").contains { [".", ".."].contains($0.prefix { $0 != ";" }) }
    }

    public static let expectedForm = "expected https://host or https://host:port, without a path"

    /// nil = 転送先として書けない形
    public static func destination(of url: String) -> (host: String, port: UInt16)? {
        guard let parts = URLComponents(string: url), parts.scheme?.lowercased() == "https",
              let host = parts.encodedHost, !host.isEmpty,  // `host` は xn-- を日本語へ戻し、許可の照合にも Host にも使えない
              parts.path.isEmpty || parts.path == "/", parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil,
              let port = UInt16(exactly: parts.port ?? 443), port > 0 else { return nil }
        // `URLComponents` は IPv6 の数値を角括弧つきで返す。許可の照合は括弧の無い形
        return (host.hasPrefix("[") ? String(host.dropFirst().dropLast()) : host, port)
    }

    var authority: String {
        let name = host.contains(":") ? "[\(host)]" : host
        return port == 443 ? name : "\(name):\(port)"
    }
    /// 相手とつながっている接続の数(後始末のテスト用)
    let connectionCount = LockedValue(0)
    var origin: String { "https://\(authority)" }

    /// つないでから、平文の HTTP/1.1 を話せる fd を返す。閉じるのは呼び手。失敗は理由(つなげないことを、本物の応答と区別して言うため先につなぐ)
    /// `failure` = つながった後、応答を返せずに終わった理由(fd が終わりを返す前に入る)
    func open() -> Result<(fd: Int32, failure: LockedValue<String?>), StubDeclarationError> {
        let remote: NWConnection
        switch connect() {
        case .success(let connection): remote = connection
        case .failure(let failure): return .failure(.init("cannot reach \(origin): \(failure.reason)"))
        }
        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else {
            remote.cancel()
            return .failure(.init("cannot reach \(origin): no file descriptor is left"))
        }
        var one: Int32 = 1
        for fd in pair {
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)  // 子プロセスが持つと、閉じた合図が届かない
        }
        let inner = pair[1], failure = LockedValue<String?>(nil)
        connectionCount.withLock { $0 += 1 }
        Thread.detachNewThread { [self] in
            serve(inner, remote: remote, failure: failure)
            remote.cancel()
            close(inner)
            connectionCount.withLock { $0 -= 1 }
        }
        return .success((pair[0], failure))
    }

    private func serve(_ local: Int32, remote: NWConnection, failure: LockedValue<String?>) {
        var received: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while StubRequestHead.endOfHead(received) == nil {
            // 中継は上限を最後の1回の読みぶん超えたヘッダも受け付ける
            guard received.count < 2 * StubProxy.headLimitBytes, received.isEmpty || StubRequestHead.couldBeHTTP(received) else { return }
            let count = read(local, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return }
            received += buffer[0..<count]
        }
        guard let head = StubRequestHead(received) else { return }
        let appOrigin = "http://" + (head.value(of: "host") ?? "127.0.0.1")
        // 流すのは1リクエストだけ。続けて届いたものは、代役との照合もヘッダの書き換えも通っていない(`fake` の範囲が外部へ届く)
        var body = StubBodyCutter(head.bodyFraming)
        let firstBody = received[head.byteCount...], firstCount = body.take(firstBody)
        let request = Data(Self.joined(requestLines(head.lines, appOrigin: appOrigin)) + firstBody.prefix(firstCount))
        let rest = body, early = Data(firstBody.dropFirst(firstCount)), isWebSocket = head.isWebSocket
        // WebSocket の続きは、相手が 101 で切り替えた後にだけ流す(切り替えない相手は、続きを次のリクエストと読む)
        let isSwitched = LockedValue(false), answered = DispatchSemaphore(value: 0)
        // アプリの側が閉じたら相手との接続も切る(諦めたリクエスト・終わったシナリオの分を残さない)。
        // local を閉じるのは serve の呼び手だけなので、このスレッドが抜けるまで待つ
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            var next = request, body = rest
            while Self.send(remote, next, from: local) {
                if body.isDone {
                    guard isWebSocket else { break }
                    while answered.wait(timeout: .now() + 0.5) == .timedOut, !StubProxy.hasClosed(local) {}
                    guard isSwitched.value else { break }
                    body = StubBodyCutter(nil)
                    if !early.isEmpty {
                        next = early
                        continue
                    }
                }
                var count = read(local, &buffer, buffer.count)
                while count < 0, errno == EINTR { count = read(local, &buffer, buffer.count) }
                guard count > 0 else { break }
                next = Data(buffer[0..<body.take(buffer[0..<count])])
            }
            // 送り切る前に応答が終わった(413 など)。残りは読み捨てる = 送る側が失敗すると、届いている応答まで捨てられる。
            // 相手との接続を切るのはその後(まだ読んでいる途中の応答がありうる)。アプリの側が閉じていればすぐ終わる
            while true {
                let count = read(local, &buffer, buffer.count)
                if count == 0 || (count < 0 && errno != EINTR) { break }
            }
            remote.cancel()
            done.signal()
        }
        relayResponse(from: remote, to: local, appOrigin: appOrigin, failure: failure) { status in
            isSwitched.value = status == 101
            answered.signal()
        }
        answered.signal()  // 応答の無いまま終わった
        // 相手が本文を読まずに応答を終えると、送る側が待ったままになる → 待つ前に切る
        remote.cancel()
        shutdown(local, SHUT_WR)
        done.wait()
    }

    private func relayResponse(from remote: NWConnection, to local: Int32, appOrigin: String, failure: LockedValue<String?>,
                               onStatus: (Int) -> Void) {
        var pending = Data(), isHead = true
        while let chunk = Self.receive(remote, failure) {
            guard isHead else {
                guard RunLockLineChannel.writeAll(local, chunk) else { return }
                continue
            }
            pending += chunk
            while isHead, let end = pending.range(of: Data("\r\n\r\n".utf8)) {
                guard let text = String(bytes: pending[pending.startIndex..<end.lowerBound], encoding: .isoLatin1) else { return }
                let lines = text.components(separatedBy: "\r\n")
                let status = lines[0].split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
                // 途中経過(100・103)の後には本当の応答のヘッダが続く。101 の後は WebSocket のバイト
                isHead = (100..<200).contains(status) && status != 101
                if !isHead { onStatus(status) }
                // 100(本文を送る許可)だけを渡す。他の途中経過を渡すと、その後に切られても StubProxy からは応答が届いたように見える
                guard (isHead && status != 100) || RunLockLineChannel.writeAll(local, Data(Self.joined(responseLines(lines, appOrigin: appOrigin)))) else { return }
                pending = Data(pending[end.upperBound...])
            }
            if !isHead { guard pending.isEmpty || RunLockLineChannel.writeAll(local, pending) else { return } }
            else if pending.count > StubProxy.headLimitBytes {
                failure.value = "the response headers are larger than \(StubProxy.headLimitBytes / 1024) KiB"
                return
            }
        }
    }

    // MARK: ヘッダ

    func requestLines(_ lines: [String], appOrigin: String) -> [String] {
        // 長さの指定が2通りあると、相手が `Content-Length` で本文を区切り、残りを次のリクエストと読みうる(本文は chunked として切っている)
        let isChunked = StubRequestHead.isChunked(lines)
        return Self.mapHeaders(lines) { name, value in
            switch name {
            case "content-length": isChunked ? nil : value
            case "host": authority
            case "origin": value == appOrigin ? origin : value
            case "referer": value == appOrigin || value.hasPrefix(appOrigin + "/") ? origin + value.dropFirst(appOrigin.count) : value
            default: value
            }
        }
    }

    func responseLines(_ lines: [String], appOrigin: String) -> [String] {
        let mapped = Self.mapHeaders(lines) { name, value in
            switch name {
            case "location":
                // `//host/path` は、平文の中継から見ると http になる → https のときと同じに扱う
                guard let parts = URLComponents(string: value), (parts.scheme ?? "https").lowercased() == "https",
                      parts.encodedHost?.lowercased() == (host.contains(":") ? "[\(host)]" : host).lowercased(), (parts.port ?? 443) == Int(port),
                      let slashes = value.range(of: "//") else { return value }
                let afterAuthority = value[slashes.upperBound...].firstIndex { "/?#".contains($0) } ?? value.endIndex
                return appOrigin + value[afterAuthority...]
            case "access-control-allow-origin": return value == origin ? appOrigin : value
            case "set-cookie": return Self.cookieForPlainHTTP(value)
            // どちらも https の origin への指示。平文の中継の origin には当てはまらない
            case "strict-transport-security", "alt-svc": return nil
            default: return value
            }
        }
        let status = lines[0].split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
        if (100..<200).contains(status) { return mapped }  // 途中経過・WebSocket への切り替え
        // `Connection: close` の頼みに従わない相手でも、アプリに接続を使い回させない
        return mapped.filter { line in !["connection:", "keep-alive:"].contains { line.lowercased().hasPrefix($0) } } + ["Connection: close"]
    }

    /// アプリから見た相手は http://127.0.0.1(Android は 10.0.2.2)なので、`Domain` と `Secure` が付いたままだと保存されない。
    /// `SameSite=None` と `Partitioned` は `Secure` が無いと Cookie ごと捨てられる → 外す。`__Secure-` / `__Host-` で始まる名前は直せない(名前を変えるとサーバーが読めない)
    static func cookieForPlainHTTP(_ value: String) -> String {
        value.components(separatedBy: ";").enumerated().filter { index, part in
            guard index > 0 else { return true }
            let attribute = part.trimmingCharacters(in: .whitespaces).lowercased()
            return attribute != "secure" && attribute != "partitioned" && !attribute.hasPrefix("domain=") && attribute != "samesite=none"
        }.map(\.element).joined(separator: ";")
    }

    private static func mapHeaders(_ lines: [String], _ transform: (String, String) -> String?) -> [String] {
        [lines[0]] + lines.dropFirst().compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return line }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            return transform(line[..<colon].lowercased(), value).map { "\(line[..<colon]): \($0)" }
        }
    }

    private static func joined(_ lines: [String]) -> [UInt8] {
        Array((lines.joined(separator: "\r\n") + "\r\n\r\n").data(using: .isoLatin1) ?? Data())
    }

    // MARK: 接続

    private func connect() -> Result<NWConnection, ProxyDestinationPolicy.Refusal> {
        let deadline = DispatchTime.now() + Self.connectSeconds
        let isAddress = ProxyDestinationPolicy.parseAddress(host) != nil
        let resolved = LockedValue<[String]?>(isAddress ? [host] : nil)
        if !isAddress {  // getaddrinfo には期限が無い
            let done = DispatchSemaphore(value: 0), name = host
            Thread.detachNewThread {
                resolved.value = SandboxProxy.resolve(name)
                done.signal()
            }
            if done.wait(timeout: deadline) == .timedOut { return .failure(.init(reason: "the name lookup did not finish within \(Int(Self.connectSeconds))s")) }
        }
        guard let resolved = resolved.value else { return .failure(.init(reason: "cannot resolve the name")) }
        let addresses: [String]
        switch destinationPolicy().allowed(resolved: resolved) {
        case .success(let passed): addresses = passed
        case .failure(let refusal): return .failure(refusal)
        }
        var last = "no address answered"
        // 検めた数値アドレスへつなぐ(もう一度名前を引くと、別のアドレスが返りうる)。順に試すと、応答の無い1つ目で期限を使い切る → 同時に試して最初の1本を採る
        let distrust = LockedValue<String?>(nil)
        let first = LockedValue<NWConnection?>(nil), failures = LockedValue<[String]>([])
        let settled = DispatchSemaphore(value: 0)
        let connections = addresses.map { address in
            let connection = NWConnection(host: NWEndpoint.Host(address), port: NWEndpoint.Port(rawValue: port)!, using: parameters(distrust: distrust))
            connection.stateUpdateHandler = { [weak connection] state in
                switch state {
                case .ready:
                    guard let connection else { return }
                    if first.withLock({ if $0 == nil { $0 = connection; return true }; return $0 === connection }) { settled.signal() }
                    else { connection.cancel() }
                case .waiting(let error), .failed(let error):
                    // waiting(届かない・握手の失敗)は自分では終わらない
                    let all = failures.withLock { $0.append("\(error)"); return $0.count >= addresses.count }
                    connection?.cancel()
                    if all { settled.signal() }
                default: break
                }
            }
            connection.start(queue: DispatchQueue(label: "fleetest.external-upstream"))
            return connection
        }
        let isTimeout = settled.wait(timeout: deadline) == .timedOut
        // 期限の後に準備ができた接続を採らない・残さない
        let winner = first.withLock { $0 }
        for connection in connections { connection.stateUpdateHandler = nil }  // ハンドラと `first` が接続を持ち合う輪を切る
        for connection in connections where connection !== winner { connection.cancel() }
        if let winner { return .success(winner) }
        if let reason = distrust.value ?? failures.value.last { last = reason } else if isTimeout { last = "no answer within \(Int(Self.connectSeconds))s" }
        return .failure(.init(reason: last))
    }

    /// `distrust` = 証明書を信頼しなかった理由(握手のエラーの番号からは分からない)
    private func parameters(distrust: LockedValue<String?>) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_add_tls_application_protocol(options, "http/1.1")
        // つなぐのは数値アドレスなので、名乗る名前と証明書の照合に使う名前を明示する
        if ProxyDestinationPolicy.parseAddress(host) == nil { sec_protocol_options_set_tls_server_name(options, host) }
        let name = host, anchors = extraAnchors
        sec_protocol_options_set_verify_block(options, { _, trust, complete in
            let trust = sec_trust_copy_ref(trust).takeRetainedValue()
            SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, name as CFString))
            if !anchors.isEmpty {
                SecTrustSetAnchorCertificates(trust, anchors.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) } as CFArray)
                SecTrustSetAnchorCertificatesOnly(trust, false)
            }
            var error: CFError?
            let isTrusted = SecTrustEvaluateWithError(trust, &error)
            if !isTrusted { distrust.value = "the certificate is not trusted (\(error.map { CFErrorCopyDescription($0) as String } ?? "no reason given"))" }
            complete(isTrusted)
        }, DispatchQueue.global(qos: .userInitiated))
        return NWParameters(tls: tls)
    }

    /// 相手が受け取らない間も、`local` の向こう(アプリの側)が閉じたら諦める
    private static func send(_ connection: NWConnection, _ data: Data, from local: Int32) -> Bool {
        let result = LockedValue(false), done = DispatchSemaphore(value: 0)
        connection.send(content: data, completion: .contentProcessed { error in
            result.value = error == nil
            done.signal()
        })
        // 間隔(秒)は閉じたことに気づくまでの遅れ。送れていれば待たない
        while done.wait(timeout: .now() + 0.5) == .timedOut {
            if StubProxy.hasClosed(local) { return false }
        }
        return result.value
    }

    /// nil = 終わり・切れた。2つを区別しないので、長さの無い応答(接続を閉じて終わりを示す)が途中で切れたことは分からない
    private static func receive(_ connection: NWConnection, _ failure: LockedValue<String?>) -> Data? {
        let result = LockedValue<Data?>(nil), done = DispatchSemaphore(value: 0)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, error in
            if let error { failure.value = "\(error)" }
            result.value = data.flatMap { $0.isEmpty ? nil : $0 }
            done.signal()
        }
        done.wait()
        return result.value
    }
}
