// StubClient.swift
// シナリオのプロセス側。シナリオの始め(外部のサーバーへ流す中継があるとき)か、最初の `stub` / `fake` / `recordRequests` でつなぎ、
// シナリオの終わりまで1本の接続を持つ(閉じると宣言が消える)。
// 宣言・報告は DSL スレッドから。中継からの問い合わせ(加工のブロック・fake の処理)は、1回ごとに別のスレッドで動かす
// (1つの処理が待っていても、他のリクエストと DSL スレッドを止めない)。

import Darwin
import Foundation

public final class StubScenarioState: Sendable {
    /// 中継が頼む処理。`fetch` = 本物のサーバーの応答を取り寄せる(その間このスレッドは待つ)
    public typealias Handler = @Sendable (_ request: StubHTTPRequest,
                                          _ fetch: @escaping () -> Result<StubHTTPReply, StubDeclarationError>) -> StubHTTPReply

    private struct State {
        var access: StubAccess = .unavailable(reason: StubAccess.notRunning)
        var link: Link?
        var isOpen = false
        var isWatching = false
        var handlers: [Int: Handler] = [:]
        var fakes: [StubFake] = []
        var nextHandler = 1
        var exchanges: [StubExchange] = []
        var problems: [String] = []
        var recordingProblem: String?
        var runningBlocks = 0
    }

    private let state = LockedValue(State())

    /// 返事を待つ上限(秒)。最初の1回は Emulator からの1往復(`EmulatorProbe` の上限 10 秒)を含む。尽きたら `stub` の失敗
    public static let replySeconds: Double = 20

    public init() {}
    deinit { state.withLock { $0.link }?.close() }

    public func configure(_ access: StubAccess) { state.withLock { $0.access = access } }

    /// 記録が始まっているか(`stub` / `fake` / `recordRequests` のどれかを呼んだ)
    public var isOpen: Bool { state.withLock { $0.isOpen } }
    /// 送らなかった書き込みの知らせを受けているか(`watchRefusedWrites`)
    public var isWatching: Bool { state.withLock { $0.isWatching } }

    /// 代役を宣言しないシナリオでも、`forwardWrites` に無くて送られなかった書き込みを `takeEvents` の problems で受け取る。
    /// 外部のサーバーへ流す中継が無い・動いていないなら何もしない。もう受けているときは、それまでの知らせが届き終えたことの確認になる(1本の接続の順)。
    /// 戻り値 = 受け取れない理由
    public func watchRefusedWrites() -> String? {
        guard case .socket(_, let device) = state.withLock({ $0.access }) else { return nil }
        let wasWatching = isWatching
        guard connect() == nil else { return nil }
        switch exchange(.watch(device: device)) {
        case .success(let response):
            state.withLock { $0.isWatching = response.isWatching ?? false }
            if !isWatching, !isOpen { close() }
            return nil
        case .failure(let error):
            // 受けていた後に切れたなら、届いている知らせを呼び手が読む
            if !isOpen, !wasWatching { close() }
            return error.message
        }
    }

    // MARK: 宣言(失敗の理由は英語。nil = 効いた)

    public func add(_ rule: StubRule) -> String? { send(.add(rule)) }

    /// 応答をシナリオのブロックが作る stub。`make` に番号を渡して宣言を作らせる
    public func add(handler: @escaping Handler, make: (Int) -> Result<StubRule, StubDeclarationError>) -> String? {
        let number = register(handler)
        switch make(number) {
        case .failure(let error): return error.message
        case .success(let rule): return send(.add(rule))
        }
    }

    public func addFake(paths: [String], name: String, handler: @escaping Handler) -> String? {
        let number = register(handler)
        switch StubFake.make(paths: paths, name: name, handler: number) {
        case .failure(let error): return error.message
        case .success(let fake):
            for other in state.withLock({ $0.fakes }) {
                for (path, range) in zip(fake.paths, fake.ranges) {
                    guard let index = other.ranges.firstIndex(where: range.overlaps) else { continue }
                    return "\"\(path)\" overlaps \"\(other.paths[index])\" of the fake \(other.name); each path can belong to one fake only"
                }
            }
            if let reason = send(.addFake(fake)) { return reason }
            state.withLock { $0.fakes.append(fake) }
            return nil
        }
    }

    /// 宣言せずに、届いたリクエストの記録だけを始める
    public func startRecording() -> String? {
        let reason = isOpen ? nil : open()
        state.withLock { $0.recordingProblem = reason }
        return reason
    }
    /// 最後の `startRecording` が効かなかった理由
    public var recordingProblem: String? { state.withLock { $0.recordingProblem } }

    /// 宣言が無ければ何もしない
    public func clear() -> String? { isOpen ? send(.clear) : nil }

    /// 記録が始まった後にこのデバイスから届いたリクエスト(届いた順)
    public func received(_ endpoint: StubEndpoint) -> Result<(requests: [StubHTTPRequest], dropped: Int), StubDeclarationError> {
        exchange(.received(endpoint)).map { ($0.received ?? [], $0.dropped ?? 0) }
    }

    /// つながっている WebSocket へ送る。1つも無ければ `waitSeconds` まで待つ(画面が出てから接続するまでの間がある)
    public func push(_ message: StubSocketMessage, to endpoints: [StubEndpoint], of fake: String, waitSeconds: Double) -> String? {
        let deadline = ProcessInfo.processInfo.systemUptime + waitSeconds
        while true {
            switch exchange(.push(message, to: endpoints)) {
            case .failure(let error): return error.message
            case .success(let response) where response.pushed ?? 0 > 0:
                let missed = (response.open ?? 0) - (response.pushed ?? 0)
                if missed > 0 {
                    let text = "\(fake) WebSocket: the message could not be sent to \(missed) of \(response.open ?? 0) connections"
                    state.withLock { $0.exchanges.append(StubExchange(isFake: true, text: text)) }
                }
                return nil
            case .success(let response) where response.open ?? 0 > 0:
                // 途中まで届いたかもしれないので、送り直さない
                return "the app has an open WebSocket, but the message could not be sent (the app closed the connection or stopped reading)"
            case .success: break
            }
            guard ProcessInfo.processInfo.systemUptime < deadline else {
                return "the app has no open WebSocket to \(endpoints.map(\.shownPath).joined(separator: ", "))"
                    + " (waited \(FTSeconds.format(waitSeconds))s)"
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    /// 1度もつないでいなければ nil
    public func report() -> Result<StubReport, StubDeclarationError>? {
        guard isOpen else { return nil }
        return exchange(.report).map { $0.report ?? StubReport() }
    }

    /// 中継との接続を終える(宣言が消え、代役が応えている途中の通信は切れる)
    public func close() {
        state.withLock { state in
            defer { state.link = nil; state.isOpen = false; state.isWatching = false }
            return state.link
        }?.close()
    }

    /// 終わりの時点で動いているブロックを待つ上限(秒)。応答を作るだけの処理はミリ秒で終わる。尽きたら呼び手が警告する
    public static let unfinishedBlockSeconds: Double = 5

    /// 動いているブロックが終わるのを待つ。戻り値 = まだ動いている数
    public func waitForBlocks(seconds: Double = unfinishedBlockSeconds) -> Int {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while true {
            let running = state.withLock { $0.runningBlocks }
            if running == 0 || ProcessInfo.processInfo.systemUptime >= deadline { return running }
            Thread.sleep(forTimeInterval: 0.02)
        }
    }

    // MARK: 起きた事

    /// 前に呼んだ後に差し替えた応答と、シナリオを失敗にする事実
    public func takeEvents() -> (exchanges: [StubExchange], problems: [String]) {
        state.withLock { state in
            defer { state.exchanges = []; state.problems = [] }
            return (state.exchanges, state.problems)
        }
    }

    public func addProblem(_ message: String) { state.withLock { $0.problems.append(message) } }

    // MARK: 通信

    private func register(_ handler: @escaping Handler) -> Int {
        state.withLock { state in
            defer { state.nextHandler += 1 }
            state.handlers[state.nextHandler] = handler
            return state.nextHandler
        }
    }

    private func send(_ request: StubRequest) -> String? {
        if !isOpen, let reason = open() { return reason }
        switch exchange(request) {
        case .success: return nil
        case .failure(let error): return error.message
        }
    }

    private func open() -> String? {
        guard case .socket(_, let device) = state.withLock({ $0.access }) else { return connect() }
        // 見張っている間に切れた接続はつなぎ直さない(起動し直した中継は、その間に止めた書き込みを知らない = 誤った緑になる)
        if let reason = connect() { return reason }
        if case .failure(let error) = exchange(.open(device: device)) {
            if !isWatching { close() }
            return error.message
        }
        state.withLock { $0.isOpen = true }
        return nil
    }

    /// もうつながっていれば何もしない
    private func connect() -> String? {
        if state.withLock({ $0.link != nil }) { return nil }
        switch state.withLock({ $0.access }) {
        case .unavailable(let reason): return reason
        case .socket(let path, _):
            guard let fd = try? UnixSocket.connect(path: path, closeOnExec: true) else { return StubAccess.notRunning }
            // 数えるのは受けた時(読むスレッド): 処理のスレッドで数えると、動き出す前に届いた報告の返事が「動いているブロックは無い」と読む
            let link = Link(descriptor: fd, onCallArrived: { [weak self] in
                self?.state.withLock { $0.runningBlocks += 1 }
            }, onCall: { [weak self] call, fetch in
                defer { self?.state.withLock { $0.runningBlocks -= 1 } }
                guard let self, let handler = self.state.withLock({ $0.handlers[call.handler] }) else { return StubHTTPReply(status: 500) }
                return handler(call.request, fetch)
            }, onExchange: { [weak self] exchange in
                self?.state.withLock { $0.exchanges.append(exchange) }
            }, onProblem: { [weak self] message in self?.addProblem(message) })
            state.withLock { $0.link = link }
            return nil
        }
    }

    private func exchange(_ request: StubRequest) -> Result<StubResponse, StubDeclarationError> {
        guard let link = state.withLock({ $0.link }) else { return .failure(.init("not connected")) }
        guard let response = link.exchange(request, seconds: Self.replySeconds) else {
            return .failure(.init("the stub relay did not answer (the services may have stopped)"))
        }
        if let error = response.error { return .failure(.init(error)) }
        return .success(response)
    }

    /// 1本の接続と、それを読むスレッド。fd を閉じるのは読むスレッドだけ(他は shutdown で起こす)
    private final class Link: Sendable {
        private struct Waiting<Value: Sendable>: Sendable {
            let arrived = DispatchSemaphore(value: 0)
            let box = LockedValue<Value?>(nil)
            func deliver(_ value: Value?) { box.withLock { $0 = value }; arrived.signal() }
            func wait(seconds: Double) -> Value? { arrived.wait(timeout: .now() + seconds) == .success ? box.withLock { $0 } : nil }
        }
        private struct State {
            var closed = false
            var nextID = 1
            var responses: [Int: Waiting<StubResponse>] = [:]
            var fetches: [Int: Waiting<Result<StubHTTPReply, StubDeclarationError>>] = [:]
        }

        private let descriptor: Int32
        private let channel: StubLineChannel
        private let state = LockedValue(State())

        init(descriptor: Int32, onCallArrived: @escaping @Sendable () -> Void,
             onCall: @escaping @Sendable (StubCall, @escaping () -> Result<StubHTTPReply, StubDeclarationError>) -> StubHTTPReply,
             onExchange: @escaping @Sendable (StubExchange) -> Void, onProblem: @escaping @Sendable (String) -> Void) {
            self.descriptor = descriptor
            channel = StubLineChannel(descriptor)
            let thread = Thread { [self] in
                while let line = channel.readLine() {
                    guard let message = try? JSONDecoder().decode(StubRelayLine.self, from: line) else { break }
                    switch message {
                    case .response(let id, let response): state.withLock { $0.responses.removeValue(forKey: id) }?.deliver(response)
                    case .fetched(let call, let reply, let error):
                        let result: Result<StubHTTPReply, StubDeclarationError> = reply.map { .success($0) } ?? .failure(.init(error ?? "no response"))
                        state.withLock { $0.fetches.removeValue(forKey: call) }?.deliver(result)
                    case .abandoned(let call):
                        state.withLock { $0.fetches.removeValue(forKey: call) }?.deliver(.failure(.init("the app closed the connection", isAbandoned: true)))
                    case .exchange(let exchange): onExchange(exchange)
                    case .problem(let message): onProblem(message)
                    case .call(let id, let call):
                        onCallArrived()
                        let worker = Thread { [self] in
                            let reply = onCall(call) { [self] in fetch(call: id) }
                            channel.send(StubClientLine.answer(call: id, reply))
                        }
                        worker.name = "fleetest-stub-block"
                        worker.stackSize = 4 << 20  // DSL スレッドと同じ(利用者のコードが動く)
                        worker.start()
                    }
                }
                finish()
            }
            thread.name = "fleetest-stub-client"
            thread.start()
        }

        func close() {
            state.withLock { if !$0.closed { shutdown(descriptor, SHUT_RDWR) } }
        }

        func exchange(_ request: StubRequest, seconds: Double) -> StubResponse? {
            let waiting = Waiting<StubResponse>()
            let id: Int? = state.withLock { state in
                guard !state.closed else { return nil }
                defer { state.nextID += 1 }
                state.responses[state.nextID] = waiting
                return state.nextID
            }
            guard let id, channel.send(StubClientLine.request(id: id, request)) else { return nil }
            return waiting.wait(seconds: seconds)
        }

        private func fetch(call: Int) -> Result<StubHTTPReply, StubDeclarationError> {
            let waiting = Waiting<Result<StubHTTPReply, StubDeclarationError>>()
            let registered = state.withLock { state -> Bool in
                guard !state.closed else { return false }
                state.fetches[call] = waiting
                return true
            }
            guard registered, channel.send(StubClientLine.fetch(call: call)) else { return .failure(.init("the scenario has ended")) }
            return waiting.wait(seconds: StubControl.answerSeconds)
                ?? .failure(.init("no response from the real server within \(Int(StubControl.answerSeconds))s"))
        }

        private func finish() {
            channel.invalidate()
            let waiting = state.withLock { state -> ([Waiting<StubResponse>], [Waiting<Result<StubHTTPReply, StubDeclarationError>>]) in
                state.closed = true
                Darwin.close(descriptor)
                defer { state.responses = [:]; state.fetches = [:] }
                return (Array(state.responses.values), Array(state.fetches.values))
            }
            for response in waiting.0 { response.deliver(nil) }
            for fetch in waiting.1 { fetch.deliver(.failure(.init("the stub relay closed the connection"))) }
        }
    }
}
