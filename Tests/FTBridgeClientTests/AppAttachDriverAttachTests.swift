// AppAttachDriver が「ref 無し操作の前にセッションを自分の bundleID へ揃える」ことの固定。
// これを外すと、使い回された XCUITest ブリッジのセッションが**前のプロジェクトのアプリ**を
// 指したままジェスチャを撃ち、無言で別アプリを操作する(実測: E2E-iOS の次に回った
// E2E-Flutter の scrollTo が 12 回空振り。ランナーが落ちる経路もある。design/ 参照)。

import XCTest
@testable import FTBridgeClient
import FTCore

/// 受けたリクエストのパスを順に・本文をパスごとに記録し、すべて 200 で `body`(既定 `{"ok":true}`)を
/// `delaySeconds` 後に返す最小 HTTP スタブ。
/// **private ではなく internal**: HybridFallbackDriverTests.swift・WaitForSettleWireTests.swift(同じ FTBridgeClientTests
/// ターゲット)が実物のドライバ経由の統合テストで再利用する
/// @unchecked: `_paths` / `_bodies` / `_headers` / `_responseBody` は lock の下・`serverFD` は init と stop(テストのスレッド)だけが書く
final class RecordingStubServer: @unchecked Sendable {
    private var serverFD: Int32 = -1
    let port: UInt16
    private let lock = NSLock()
    private var _paths: [String] = []
    private var _bodies: [String: String] = [:]
    private var _headers: [String: String] = [:]
    private var _responseBody: String
    var paths: [String] { lock.lock(); defer { lock.unlock() }; return _paths }
    /// "POST /waitForSettle" のように「メソッド パス」で引く。最後に受けた本文
    func body(for path: String) -> String? { lock.lock(); defer { lock.unlock() }; return _bodies[path] }
    /// 「メソッド パス」で引く。最後に受けた要求のヘッダ部(要求行を含む生の文字列)
    func headers(for path: String) -> String? { lock.lock(); defer { lock.unlock() }; return _headers[path] }
    /// 以降の応答の本文を差し替える(リクエストの合間に変えられる)
    func setBody(_ body: String) { lock.lock(); _responseBody = body; lock.unlock() }
    private var responseBody: String { lock.lock(); defer { lock.unlock() }; return _responseBody }
    /// "METHOD path" ごとに応答のステータスと本文を差し替える(無ければ 200 と `responseBody`)
    private var _overrides: [String: (status: Int, body: String)] = [:]
    func setResponse(status: Int, body: String, for path: String) { lock.lock(); _overrides[path] = (status, body); lock.unlock() }
    /// "METHOD path" ごとに 200 の本文を順に返す(最後の1つは以後も返し続ける)。`setResponse` より先に引く
    private var _sequences: [String: [String]] = [:]
    func setResponses(_ bodies: [String], for path: String) { lock.lock(); _sequences[path] = bodies; lock.unlock() }
    fileprivate func override(for path: String?) -> (status: Int, body: String)? {
        guard let path else { return nil }
        lock.lock(); defer { lock.unlock() }
        if var queue = _sequences[path], let first = queue.first {
            if queue.count > 1 { queue.removeFirst(); _sequences[path] = queue }
            return (200, first)
        }
        return _overrides[path]
    }

    /// 応答を返すまでの待ち(秒)。クライアントのタイムアウトが効くかを見るテスト用(受付スレッドは1本なので直列に待つ)
    private let delaySeconds: Double

    init(body: String = #"{"ok":true}"#, delaySeconds: Double = 0) throws {  // body の既定は OKResponse(BridgeDTO)と同じ形
        self._responseBody = body
        self.delaySeconds = delaySeconds
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.socket(errno) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0  // エフェメラルポート(固定ポートは並走テストとぶつかる)
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { close(fd); throw Failure.bind(errno) }
        guard listen(fd, 8) == 0 else { close(fd); throw Failure.listen(errno) }
        var assigned = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &assigned) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        self.port = UInt16(bigEndian: assigned.sin_port)
        self.serverFD = fd

        let delay = delaySeconds
        Thread.detachNewThread { [weak self, fd] in
            while true {
                var ca = sockaddr()
                var cl = socklen_t(MemoryLayout<sockaddr>.size)
                let c = accept(fd, &ca, &cl)
                if c < 0 { break }  // serverFD の close で脱出
                // 待っている間にクライアントがタイムアウトで切ると、書き込みが SIGPIPE でテストプロセスごと落とす
                var noSigPipe: Int32 = 1
                setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
                // **本文まで読み切る**(URLSession はヘッダと本文を別のセグメントで送りうる)。
                // 縮めると POST の本文が空のまま記録される
                var raw = Data()
                var requestPath: String?
                var buffer = [UInt8](repeating: 0, count: 8192)
                while true {
                    let n = read(c, &buffer, buffer.count)
                    if n <= 0 { break }
                    raw.append(contentsOf: buffer[0..<n])
                    guard let text = String(data: raw, encoding: .utf8),
                          let headerEnd = text.range(of: "\r\n\r\n") else { continue }
                    let header = String(text[text.startIndex..<headerEnd.lowerBound])
                    let length = header.components(separatedBy: "\r\n")
                        .first { $0.lowercased().hasPrefix("content-length:") }
                        .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
                    let requestBody = String(text[headerEnd.upperBound...])
                    guard requestBody.utf8.count >= length else { continue }
                    let head = header.split(separator: " ")
                    if head.count >= 2 {
                        requestPath = "\(head[0]) \(head[1])"
                        self?.lock.lock()
                        self?._paths.append("\(head[0]) \(head[1])")
                        self?._bodies["\(head[0]) \(head[1])"] = requestBody
                        self?._headers["\(head[0]) \(head[1])"] = header
                        self?.lock.unlock()
                    }
                    break
                }
                if delay > 0 { Thread.sleep(forTimeInterval: delay) }
                let override = self?.override(for: requestPath)
                let body = override?.body ?? self?.responseBody ?? #"{"ok":true}"#
                let status = override.map { "\($0.status) Error" } ?? "200 OK"
                let response = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\n"
                    + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                _ = response.withCString { write(c, $0, strlen($0)) }
                close(c)
            }
        }
    }

    func stop() { if serverFD >= 0 { close(serverFD); serverFD = -1 } }
    deinit { stop() }

    enum Failure: Error { case socket(Int32), bind(Int32), listen(Int32) }
}

final class AppAttachDriverAttachTests: XCTestCase {

    /// **動いていない対象アプリを activate で起こさない**(起こしたアプリには in-app ブリッジが載らず、操作は ✅ のまま後続が全部届かない)。断るときは /session を撃たず、操作も撃たない
    func testDoesNotActivateAnAppThatIsNotRunning() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                     bundleID: "com.example.target", physicalUDID: nil)
        driver.revivalRefusal.withLock { $0 = { "stopped" } }

        // rotate はここに入れない: 前面にいないと確かめられたら付け直さずランナーの端末の向きの口を撃つ(AppAttachDriverRotateWithoutAppTests)
        for operation in [{ try await driver.swipe(.up) }] as [() async throws -> Void] {
            do {
                try await operation()
                XCTFail("止めたアプリへの操作は断るはず")
            } catch let error as StoppedAppRefusal {
                XCTAssertEqual(error.stepFailureKind, .appStoppedBySession)
            }
        }
        // 前面の照会(/appstate = 読むだけ)は撃ってよい
        XCTAssertEqual(stub.paths.filter { $0 != "POST /appstate" }, [], "activate(/session)も操作も撃たない: \(stub.paths)")
    }

    /// 断り文が無い(nil)・口が無い(ライブ操作)ときはこれまでどおり activate してから撃つ
    func testActivatesWhenTheGateLetsItThroughOrIsAbsent() async throws {
        for gate in [{ nil }, nil] as [(@Sendable () async -> String?)?] {
            let stub = try RecordingStubServer()
            defer { stub.stop() }
            let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                         bundleID: "com.example.target", physicalUDID: nil)
            driver.revivalRefusal.withLock { $0 = gate }
            try await driver.swipe(.up)
            // 照会の答え({"ok":true})に foreground が無い = 前面と言えない → activate
            XCTAssertEqual(stub.paths, ["POST /appstate", "POST /session", "POST /swipe"])
            XCTAssertTrue(stub.body(for: "POST /session")?.contains("\"activate\":true") == true,
                          stub.body(for: "POST /session") ?? "-")
        }
    }

    /// **前面に居るアプリには activate を撃たず attachOnly で付ける**(iPad では activate の直後のタッチが飲まれ、
    /// 文中リンクの OCR の点への tap が毎回効かなかった)
    func testForegroundAppIsAttachedWithoutActivating() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                     bundleID: "com.example.target", physicalUDID: nil)

        try await driver.tap(x: 10, y: 20)

        XCTAssertEqual(stub.paths.filter { $0 != "GET /status" }, ["POST /appstate", "POST /session", "POST /tap"], "\(stub.paths)")
        let session = stub.body(for: "POST /session") ?? "-"
        XCTAssertTrue(session.contains("\"attachOnly\":true"), "attachOnly で付けること: \(session)")
        XCTAssertFalse(session.contains("\"activate\":true"), "前面のアプリに activate を撃った: \(session)")
    }

    /// 最初の swipe の前に /session(activate)を打つこと。snapshot を経ないシナリオ
    /// (scrollTo が最初の操作)で、使い回しセッションが別アプリを指したまま撃たれるのを防ぐ
    func testFirstSwipeAttachesSessionFirst() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                      bundleID: "com.example.target", physicalUDID: nil)

        try await driver.swipe(.up)

        XCTAssertEqual(stub.paths, ["POST /appstate", "POST /session", "POST /swipe"],
                       "swipe の前に attach すること: \(stub.paths)")
    }

    /// **素性と枠の照会(`hitTest(query:)`)も、ランナーのセッションが自分のアプリを指していなければ先に張る**。
    /// inapp-boost モードはアプリを in-app 側で起こすのでランナーにセッションが無く、張らずに聞くと「no session」が
    /// 「答えられない」に畳まれ、照会で断る判定が黙って一度も効かなかった(デバイスで実測。偽ドライバのテストは緑のままだった)。
    /// 張るのは attachOnly(起動も前面化もしない)= activate を撃たない
    func testHitTestQueryAttachesWhenTheRunnerHasNoSessionForTheApp() async throws {
        // /status は ready 等が無く解けない = セッション不明 → 張る。/hittable は false を返す
        let stub = try RecordingStubServer(body: #"{"ok":true,"hittable":false}"#)
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                     bundleID: "com.example.target", physicalUDID: nil)

        let answer = await driver.hitTest(query: HitTestQuery(identifier: "row", label: nil, type: "button",
                                                              frame: FTRect(x: 0, y: 0, width: 10, height: 10)))

        XCTAssertEqual(answer, .hittable(false))
        let methods = stub.paths.map { $0.components(separatedBy: "?")[0] }
        XCTAssertEqual(methods, ["GET /status", "POST /session", "GET /hittable"], "照会の前に張ること: \(stub.paths)")
        XCTAssertTrue(stub.body(for: "POST /session")?.contains("\"attachOnly\":true") == true,
                      "activate でなく attachOnly で張ること: \(stub.body(for: "POST /session") ?? "-")")
    }

    /// セッションが既に自分のアプリなら張らない(張ると直前の snapshot の ref の表が消える)
    func testHitTestQueryDoesNotReattachWhenTheSessionIsAlreadyTheApp() async throws {
        let stub = try RecordingStubServer(body: #"{"ready":true,"device":"d","osVersion":"27.2","sessionBundleID":"com.example.target","ok":true,"hittable":true}"#)
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                     bundleID: "com.example.target", physicalUDID: nil)

        let answer = await driver.hitTest(query: HitTestQuery(identifier: "row", label: nil, type: "button",
                                                              frame: FTRect(x: 0, y: 0, width: 10, height: 10)))

        XCTAssertEqual(answer, .hittable(true))
        XCTAssertFalse(stub.paths.contains("POST /session"), "張り直さないこと: \(stub.paths)")
    }

    /// attach は 1 インスタンスにつき 1 回だけ(activate は refFrames をクリアするので、
    /// 毎回打つと直前 snapshot の ref が無効になる)
    func testAttachHappensOnlyOncePerInstance() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                      bundleID: "com.example.target", physicalUDID: nil)

        try await driver.swipe(.up)
        try await driver.swipe(.down)
        try await driver.drag(fromX: 1, fromY: 2, toX: 3, toY: 4,
                              pressSeconds: 0.05, durationSeconds: 0.05)

        XCTAssertEqual(stub.paths.filter { $0 == "POST /session" }.count, 1,
                       "attach は1回だけであること: \(stub.paths)")
    }

    /// snapshot() の activate でも attached が立つこと(直後の swipe で二重 attach しない)
    func testSnapshotCountsAsAttach() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                      bundleID: "com.example.target", physicalUDID: nil)

        _ = try? await driver.snapshot()
        try await driver.swipe(.up)

        XCTAssertEqual(stub.paths.filter { $0 == "POST /session" }.count, 1,
                       "snapshot の activate 後に再 attach しないこと: \(stub.paths)")
    }

    /// **snapshot も、前面に居るアプリには activate を撃たない**(iPad では activate の直後の ref の tap・長押しが消え、
    /// ステップは ✅ のままだった)。前面と言えない(home の後・答えない)ときは従来どおり activate で前へ戻す
    func testSnapshotAttachesAForegroundAppWithoutActivating() async throws {
        for (body, activates) in [(#"{"ok":true,"foreground":true}"#, false), (#"{"ok":true,"foreground":false}"#, true)] {
            let stub = try RecordingStubServer(body: body)
            defer { stub.stop() }
            let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                         bundleID: "com.example.target", physicalUDID: nil)

            _ = try? await driver.snapshot()

            XCTAssertEqual(stub.paths.filter { $0 != "GET /status" }, ["POST /appstate", "POST /session", "GET /snapshot"], "\(stub.paths)")
            let session = stub.body(for: "POST /session") ?? "-"
            XCTAssertEqual(session.contains("\"activate\":true"), activates, session)
            XCTAssertEqual(session.contains("\"attachOnly\":true"), !activates, session)
        }
    }

    /// セッションが既に自分のアプリなら、前面のアプリへ付け直しも activate もしない(実機では attachOnly が 5 秒待って 500)
    func testSnapshotDoesNotReattachWhenTheSessionIsAlreadyTheApp() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        stub.setResponse(status: 200, body: #"{"ready":true,"device":"d","osVersion":"27.2","sessionBundleID":"com.example.target","ok":true}"#, for: "GET /status")
        stub.setResponse(status: 500, body: #"{"error":"not in the foreground"}"#, for: "POST /session")
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                     bundleID: "com.example.target", physicalUDID: nil)

        _ = try? await driver.snapshot()

        XCTAssertEqual(stub.paths, ["POST /appstate", "GET /status", "GET /snapshot"], "\(stub.paths)")
    }

    /// **`snapshotWithoutReactivating` は activate を打たない**
    /// (HybridFallbackDriver が home()/openAppSwitcher() 後にこれを使う。通常の
    /// `snapshot(bypassingCache:)` は毎回 activate するため、素通しすると背面化した対象を
    /// 読むだけで前面へ戻してしまっていた。2026-09-06 修正)
    func testSnapshotWithoutReactivatingSkipsActivate() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                      bundleID: "com.example.target", physicalUDID: nil)

        _ = try? await driver.snapshotWithoutReactivating(bypassingCache: false)

        XCTAssertEqual(stub.paths, ["GET /snapshot"],
                       "activate を打たず、素の /snapshot だけを撃つこと: \(stub.paths)")
    }

    /// **付いた後でも、ランナーのセッションが別のアプリ(SpringBoard)へ移っていたら付き直す**。SpringBoard は動いているので
    /// 409/503 にならず、焦点を使う ref なしの clearInput が SpringBoard の上で空振りした(E2E-Flutter S0010)。
    /// 自分のアプリを指したままなら付き直さない(activate は refFrames をクリアする)
    func testReattachesWhenTheSessionWasMovedToAnotherApp() async throws {
        func sessions(afterSecondSwipeWithSession session: String) async throws -> Int {
            let stub = try RecordingStubServer()
            defer { stub.stop() }
            let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                          bundleID: "com.example.target", physicalUDID: nil)
            try await driver.swipe(.up)
            // OKResponse と StatusResponse の両方として読める本文(/status だけが sessionBundleID を使う)
            stub.setBody(#"{"ok":true,"ready":true,"device":"d","osVersion":"o","sessionBundleID":"\#(session)"}"#)
            try await driver.clearInput(ref: nil)
            return stub.paths.filter { $0 == "POST /session" }.count
        }
        let moved = try await sessions(afterSecondSwipeWithSession: "com.apple.springboard")
        XCTAssertEqual(moved, 2, "セッションが SpringBoard へ移ったのに付き直していない")
        let kept = try await sessions(afterSecondSwipeWithSession: "com.example.target")
        XCTAssertEqual(kept, 1, "自分のアプリを指しているのに付き直した")
    }

    /// **home() は対象アプリが前面から外れるまで返らない**。inapp-boost ではランナーの /home が外れたかを確かめずに返り、
    /// 直後の約 0.45 秒は /appstate が前面と答えたまま in-app が読み・操作を受けた(18周目 im4 F2/F3)。
    /// 前面と答える間は聞き直し、外れたと答えた時点で返る
    func testHomeWaitsUntilTheAppLeavesTheForeground() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                      bundleID: "com.example.target", physicalUDID: nil)
        let flip = Task {
            try? await Task.sleep(for: .milliseconds(400))
            stub.setBody(#"{"ok":true,"foreground":false}"#)
        }
        let started = Date()
        try await driver.home()
        let elapsed = Date().timeIntervalSince(started)
        _ = await flip.value

        XCTAssertEqual(stub.paths.first, "POST /home", "\(stub.paths)")
        XCTAssertGreaterThanOrEqual(stub.paths.filter { $0 == "POST /appstate" }.count, 2,
                                    "前面と答える間に聞き直していない: \(stub.paths)")
        XCTAssertGreaterThanOrEqual(elapsed, 0.35, "外れる前に返った")
        XCTAssertLessThan(elapsed, AppAttachDriver.homeLeaveSeconds, "外れた後も上限まで待った")
        XCTAssertEqual(stub.paths.last, "POST /appstate", "外れたと聞いた後に別の要求を撃った: \(stub.paths)")
    }

    /// **押しても前面のままなら押し直し、3回とも前面なら赤にする**(Simulator でスイッチャーから押すとアプリへ戻り、
    /// 前面のまま ✅ を返して後続の tap が押されていた = 19周目 im4 F2)。ランナーの確かめられる経路と同じ回数・文言
    func testHomeThatLeavesTheAppInFrontIsRetriedThenFails() async throws {
        let stub = try RecordingStubServer(body: #"{"ok":true,"foreground":true}"#)
        defer { stub.stop() }
        let driver = AppAttachDriver(port: stub.port, host: BridgeEndpoint.loopbackHost,
                                      bundleID: "com.example.target", physicalUDID: nil)
        driver.homeLeaveWindow = 0.2
        do {
            try await driver.home()
            XCTFail("前面のままなのに ✅ を返した: \(stub.paths)")
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, 422)
            XCTAssertTrue(body.contains("still in the foreground"), body)
        }
        XCTAssertEqual(stub.paths.filter { $0 == "POST /home" }.count, AppAttachDriver.homeAttempts, "\(stub.paths)")
    }

    /// 既定値の固定(テストが窓を縮めるので、既定を変える変更が素通りしないように)
    func testHomeDefaultsArePinned() {
        XCTAssertEqual(AppAttachDriver.homeAttempts, 3)
        XCTAssertEqual(AppAttachDriver.homeLeaveSeconds, 2.0)
        let driver = AppAttachDriver(port: 1, host: BridgeEndpoint.loopbackHost, bundleID: "x", physicalUDID: nil)
        XCTAssertEqual(driver.homeLeaveWindow, 2.0)
    }
}
