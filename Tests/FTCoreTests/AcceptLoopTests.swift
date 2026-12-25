import XCTest
@testable import FTCore

/// 待ち受けの fd を閉じるのは受付のスレッドだけ(AcceptLoop の宣言)。別のスレッドが閉じると番号が再利用され、
/// 受付のスレッドの次の accept が無関係の待ち受けへの接続を奪う(BridgeRelay を並列で立て直すと 1600 回中 353 回)
final class AcceptLoopTests: XCTestCase {
    private static func listen(port: UInt16) throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, Darwin.listen(fd, 16) == 0 else {
            let code = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        return fd
    }

    private static func port(of fd: Int32) -> UInt16 {
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        return UInt16(bigEndian: actual.sin_port)
    }

    /// stop() から戻った時点で待ち受けは閉じている = 同じ番号へすぐ立て直せる(シナリオごとに同じ番号で立て直す前提)。
    /// 立て直した側の接続は立て直した側の受付に届く
    func testStopReturnsAfterTheListenerIsClosedSoTheSamePortCanBeReboundAtOnce() throws {
        let first = try Self.listen(port: 0)
        let port = Self.port(of: first)
        let loop = try AcceptLoop(listener: first, name: "test-first") { client in close(client); return true }
        loop.stop()
        let accepted = expectation(description: "立て直した待ち受けが受ける")
        let second = try Self.listen(port: port)
        let rebuilt = try AcceptLoop(listener: second, name: "test-second") { client in
            close(client)
            accepted.fulfill()
            return false
        }
        defer { rebuilt.stop() }
        let client = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(client) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(client, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(connected, 0)
        wait(for: [accepted], timeout: 10)
        loop.stop()  // 2回目も返る
    }

    func testAcceptErrorsAreClassified() {
        for code in [EINTR, ECONNABORTED, EAGAIN] { XCTAssertEqual(AcceptLoop.classify(acceptErrno: code), .ignore) }
        for code in [EMFILE, ENFILE, ENOBUFS, ENOMEM] { XCTAssertEqual(AcceptLoop.classify(acceptErrno: code), .retryLater) }
        XCTAssertEqual(AcceptLoop.classify(acceptErrno: EBADF), .giveUp)
        XCTAssertEqual(AcceptLoop.retryMilliseconds, 100)
    }

    /// fd が足りない間に来た接続で受付をやめない。足りるようになった後の接続は受ける(足りない間の1本は macOS が捨てる)
    func testRunningOutOfDescriptorsDoesNotStopAccepting() throws {
        let listener = try Self.listen(port: 0)
        let port = Self.port(of: listener)
        let accepted = expectation(description: "fd が戻った後に受ける")
        let loop = try AcceptLoop(listener: listener, name: "test-emfile") { client in
            close(client)
            accepted.fulfill()
            return true
        }
        defer { loop.stop() }
        accepted.assertForOverFulfill = false
        let client = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(client) }
        let second = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(second) }
        var original = rlimit()
        XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &original), 0)
        // 上限まで使い切る。**上限を今の番号より下げて代えない**: 上限以上の番号の fd は poll が POLLNVAL を返し、実際の fd 不足では
        // 起きない形で受付が終わる(256 = 開いている fd の番号より上・使い切るのが一瞬で済む数)
        var low = rlimit(rlim_cur: 256, rlim_max: original.rlim_max)
        XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &low), 0)
        var fillers: [Int32] = []
        while case let fd = dup(client), fd >= 0 { fillers.append(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        func connect(_ fd: Int32) -> Int32 {
            withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
        }
        let first = connect(client)
        let firstError = errno
        usleep(300_000)
        for fd in fillers { close(fd) }
        XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &original), 0)
        XCTAssertEqual(first, 0, "errno \(firstError) fd \(client)")
        XCTAssertEqual(connect(second), 0, "待ち受けが閉じている(errno \(errno) fd \(second))")
        wait(for: [accepted], timeout: 10)
    }

    /// stop() を呼ばずに手放しても待ち受けは閉じる(閉じなければ同じ番号へ立て直せないまま残る)
    func testDroppingWithoutStopClosesTheListener() throws {
        let first = try Self.listen(port: 0)
        let port = Self.port(of: first)
        _ = try AcceptLoop(listener: first, name: "test-dropped") { client in close(client); return true }
        let deadline = Date().addingTimeInterval(5)
        var rebound: Int32?
        while rebound == nil, Date() < deadline {
            rebound = try? Self.listen(port: port)
            if rebound == nil { usleep(20_000) }
        }
        let fd = try XCTUnwrap(rebound, "手放した AcceptLoop の待ち受けが 5 秒たっても閉じていない")
        close(fd)
    }

    /// 生の accept を書いてよいのは、待ち受けを同じ関数(= 同じスレッド)の defer で閉じる型だけ。
    /// 待ち受けを持つ型を足すときは AcceptLoop を通すか、ここへ理由を書く
    private static let rawAcceptAllowed: [String: String] = [
        "AcceptLoop.swift": "受付のスレッドそのもの",
        "VisionHelperServer.swift": "待ち受けを accept のループと同じ関数の defer で閉じる",
        "FramedUnixSocket.swift": "待ち受けを accept のループと同じ関数の defer で閉じる",
    ]

    func testRawAcceptLivesOnlyWhereTheAcceptingThreadClosesTheListener() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        // 関数の宣言(`func accept(`)・メソッド呼び出し(`.accept(`)は数えない = システムコールの accept だけ
        let call = try NSRegularExpression(pattern: #"(?<![.\w])(?<!func )accept\("#)
        var files: Set<String> = []
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let code = try String(contentsOf: url, encoding: .utf8)
                .components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            if call.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil {
                files.insert(url.lastPathComponent)
            }
        }
        XCTAssertEqual(files, Set(Self.rawAcceptAllowed.keys),
                       "生の accept を書くファイルが増えた/減った —— 待ち受けは AcceptLoop を通すか、理由を表へ書く")
    }
}
