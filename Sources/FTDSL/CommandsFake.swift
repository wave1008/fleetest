// CommandsFake.swift
// 状態を持つサーバーの代役 `fake`。指定したパスの範囲を全部受け持ち、本物のサーバーへは1つも流さない(DR-397)。
// 状態と処理はこのプロセス(1シナリオ)の中だけにある = シナリオ・デバイスの間で混ざらず、終わると消える。

import Foundation
import FTCore

/// `fake` のブロックで、リクエストごとの応え方を書く口
public final class FakeRoutes<State> {
    public typealias Respond = (_ request: AppRequest, _ state: inout State) throws -> ServerResponse
    struct Route { let text: String; let endpoint: StubEndpoint; let respond: Respond }
    private(set) var routes: [Route] = []
    private(set) var error: StubDeclarationError?
    private let ranges: [StubEndpoint]

    init(ranges: [StubEndpoint]) { self.ranges = ranges }

    /// `request` = `"POST /api/v1/cart"`(書き方は `stub` と同じ)。複数に当たるときは、より具体的なもの(完全一致 → 長い前方一致)が応える。
    /// `state` は書き換えられる。処理は fake ごとに1つずつ動く
    public func on(_ request: String, _ respond: @escaping Respond) {
        guard error == nil else { return }
        switch StubEndpoint.parse(request) {
        case .failure(let failure): error = failure
        case .success(let endpoint):
            guard ranges.contains(where: { $0.covers(endpoint) }) else {
                error = .init("on(\"\(request)\") is outside the paths of this fake")
                return
            }
            guard !routes.contains(where: { $0.endpoint == endpoint }) else {
                error = .init("on(\"\(request)\") is written twice")
                return
            }
            routes.append(Route(text: request, endpoint: endpoint, respond: respond))
        }
    }

    func route(method: String, target: String) -> Route? {
        routes.filter { $0.endpoint.matches(method: method, target: target) }.max { Self.weight($0.endpoint) < Self.weight($1.endpoint) }
    }

    /// 完全一致 > 前方一致、長いパス > 短いパス、メソッドの指定あり > `*`
    private static func weight(_ endpoint: StubEndpoint) -> (Int, Int, Int) {
        (endpoint.isPrefix ? 0 : 1, endpoint.path.utf8.count, endpoint.method == "*" ? 0 : 1)
    }
}

/// 宣言した fake。状態の写しを読み、シナリオから書き換える。
/// @unchecked: 可変は `current` だけで、`lock` の下でしか触らない。`routes` は宣言の後は変わらない
public final class Fake<State>: @unchecked Sendable {
    /// ログに出る名前
    public let name: String
    /// false = 実行プロファイルの `fakes: false` で外してある(リクエストは本物のサーバーへ流れる)
    public let isEnabled: Bool
    private let initial: State
    private var current: State
    private let lock = NSLock()
    private let routes: FakeRoutes<State>
    private let place: String

    init(name: String, isEnabled: Bool, state: State, routes: FakeRoutes<State>, place: String) {
        self.name = name
        self.isEnabled = isEnabled
        self.initial = state
        self.current = state
        self.routes = routes
        self.place = place
    }

    /// 今の状態の写し。書き換えるときは `update`
    public var state: State {
        guard isReachable("state"), acquire("state") else { return initial }
        defer { lock.unlock() }
        return current
    }

    /// シナリオから状態を変える(次のリクエストから効く)
    public func update(_ body: (inout State) -> Void) {
        guard isReachable("update"), acquire("update") else { return }
        let scope = ServerStandInProblem.Scope()
        scope.fake = self
        ServerStandInProblem.scoped(scope) { body(&current) }
        lock.unlock()
        for problem in scope.problems { ServerStandInProblem.report(problem) }
    }

    /// 戻らないブロックを待ち続けない(中継がブロックを見切る上限と同じ。超えたらもう答えは使われない)
    private func acquire(_ what: String) -> Bool {
        if lock.lock(before: Date(timeIntervalSinceNow: StubControl.answerSeconds)) { return true }
        ServerStandInProblem.report("\(name).\(what) waited \(Int(StubControl.answerSeconds))s for a block of the fake that has not returned")
        return false
    }

    private func isReachable(_ what: String) -> Bool {
        if ServerStandInProblem.current?.isInside(self) == true {
            // 処理と `update` の中では lock を持っている = 待つと詰まる
            ServerStandInProblem.report("use the state given to on(…) / update, not \(name).\(what), inside the block")
            return false
        }
        if !isEnabled {
            ServerStandInProblem.report("the fake \(name) is turned off in this run (fakes: false), so it has no \(what)."
                                        + " Check the screen instead, or guard the line with `if <fake>.isEnabled`")
            return false
        }
        return true
    }

    func respond(_ raw: StubHTTPRequest, problems: (String) -> Void) -> StubHTTPReply {
        let scope = ServerStandInProblem.Scope()
        scope.fake = self
        let request = AppRequest(raw: raw)
        guard let route = routes.route(method: raw.method, target: raw.target) else {
            // 別の origin のページ(WebView)が送る事前の問い合わせ。アプリの通信ではないので宣言を求めない
            if let allowed = raw.preflightReply { return allowed }
            let defined = routes.routes.map(\.text).joined(separator: ", ")
            problems("\(place): \(raw.method) \(raw.path) reached the fake, but it has no on(\"\(raw.method) …\") for it"
                     + " (written: \(defined.isEmpty ? "none" : defined)). The real server is not used for a fake's paths")
            return StubHTTPReply(status: 501, headers: [StubHeader("Content-Type", "text/plain; charset=utf-8")],
                                 body: Data("fleetest: the fake has no answer for this request".utf8))
        }
        return lock.withLock {
            ServerStandInRun.reply("\(place) \(route.text)", scope: scope, problems: problems) { try route.respond(request, &current) }
        }
    }
}

/// サーバーの一部を、状態を持つ代役に置き換える(このデバイスの、このシナリオの間だけ)。`paths` の範囲のリクエストは本物のサーバーへ
/// 1つも流れず、`f.on(…)` に無いものはシナリオの失敗になる。状態は複数のリクエストとアプリの再起動をまたいで残り、シナリオが終わると消える。
/// `name` 省略時は状態の型名(ログの `[FAKE] <name>`)。
/// compose.yaml のサービスに `x-fleetest-stub: true`、本物のサーバーが無い相手なら `x-fleetest-fakes` が要る
@discardableResult
public func fake<State>(_ paths: String..., state: State, name: String? = nil, file: StaticString = #filePath, line: UInt = #line,
                        _ define: (_ f: FakeRoutes<State>) -> Void) -> Fake<State> {
    let core = FTRuntime.requireCore(command: "fake")
    let name = name ?? String(describing: State.self)
    let shown = "fake \(name) (\(paths.joined(separator: ", ")))"
    let place = "\(StubUsage.fakeMark) \(name) (\(URL(fileURLWithPath: "\(file)").lastPathComponent):\(line))"
    var ranges: [StubEndpoint] = []
    var problem: StubDeclarationError?
    switch StubFake.make(paths: paths, name: name, handler: 0) {
    case .success(let made): ranges = made.ranges
    case .failure(let error): problem = error
    }
    if State.self is AnyClass {  // `state` が写しにならず、ブロックと同時に同じ実体を触る
        problem = problem ?? .init("the state must be a value type (a struct, an array, a dictionary …), not the class \(State.self)")
    }
    let routes = FakeRoutes<State>(ranges: ranges)
    if problem == nil {
        define(routes)
        problem = routes.error ?? (routes.routes.isEmpty ? .init("write at least one on(\"<METHOD> <path>\") in the block") : nil)
    }
    let fake = Fake(name: name, isEnabled: core.fakesEnabled, state: state, routes: routes, place: place)
    let description = core.fakesEnabled ? shown : "\(shown) → turned off in this run (fakes: false); requests go to the real server"
    let stubs = core.stubs
    core.standInCommand(description, command: "fake", file: "\(file)", line: Int(line), checked: problem) {
        guard core.fakesEnabled else {
            // まとまりの中の宣言は行が出ないことがある。外した事実は必ず残す
            core.emit(.log("⚠️ \(description)"))
            // fake を書いたシナリオは recordRequests() 無しで receivedRequests を使える。外しても同じに保つ
            // (始められない理由は receivedRequests の行が言う = 使わないシナリオを止めない)
            _ = stubs.startRecording()
            return nil
        }
        return stubs.addFake(paths: paths, name: name) { [weak stubs] request, _ in
            fake.respond(request) { stubs?.addProblem($0) }
        }
    }
    return fake
}
