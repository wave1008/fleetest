// 採番の窓の待受を1回で読む表(PortHolder.ListenerTable)。ポートごとの照会(lookup)と同じ持ち主を返すこと・
// 1回の判定の間に1度しか読まないこと・読めなければポートごとの照会へ戻ることを固定する

import XCTest
import Darwin
@testable import FTBridgeClient

final class ListenerTableTests: XCTestCase {

    func testLsofFieldsMapEachPortToItsFirstPID() {
        let output = """
        p7688
        f8
        n127.0.0.1:8123
        p7793
        f8
        n*:8124
        f9
        n[::1]:8125
        p7800
        f3
        n127.0.0.1:8123
        lsof: WARNING: can't stat() smbfs file system /Volumes/x
        """
        XCTAssertEqual(PortHolder.ListenerTable.parseLsofFields(output),
                       [8123: 7688, 8124: 7793, 8125: 7793])
    }

    func testPSCommandsAreKeyedByTheRightAlignedPID() {
        let output = """
          7688 /Users/u/Library/Developer/CoreSimulator/Devices/0F55/data/App.app/App
         12345 /opt/homebrew/bin/iproxy 8150 8150 -u 00008110-000260242EEB801E
        """
        XCTAssertEqual(PortHolder.ListenerTable.parsePSCommands(output), [
            7688: "/Users/u/Library/Developer/CoreSimulator/Devices/0F55/data/App.app/App",
            12345: "/opt/homebrew/bin/iproxy 8150 8150 -u 00008110-000260242EEB801E",
        ])
    }

    /// 1回の判定の間は何度引いても1回しか読まない。窓の外を問われたら読まずに nil(= ポートごとの照会へ)
    func testLazyTableReadsOnceAndOnlyForPortsInItsWindow() {
        let reads = LockedCounter()
        let tunnel = "/opt/homebrew/bin/iproxy 8150 8150 -u 00008110-000260242EEB801E"
        let lazy = PortHolder.LazyListenerTable(ports: 8123...8154) { _ in
            reads.increment()
            return PortHolder.ListenerTable(holders: [8150: .init(pid: 42, command: tunnel)])
        }
        XCTAssertNil(lazy.table(covering: 9000))
        XCTAssertEqual(reads.value, 0)
        XCTAssertTrue(PortHolder.isHeldByTunnelOnly(port: 8150, in: lazy))
        XCTAssertEqual(PortHolder.describe(port: 8150, in: lazy), "pid 42: \(tunnel)")
        XCTAssertNil(PortHolder.describe(port: 8151, in: lazy), "表に無いポート = 誰も待受していない")
        XCTAssertTrue(PortHolder.isHeldByAnotherDevice(port: 8150, udid: "E38DCA93-95F2-4DDF-B1FE-29527205D3EE", in: lazy))
        XCTAssertFalse(PortHolder.isHeldByAnotherDevice(port: 8150, udid: "00008110-000260242eeb801e", in: lazy))
        XCTAssertEqual(reads.value, 1)
    }

    /// 本物の lsof / ps で読んだ表が、ポートごとの照会と同じ持ち主を返す(待受はテストプロセス自身。
    /// **採番の窓の外の一時ポート**で踏む = 同じ機械の run / MCP のポートに触らない)
    func testTableReadFromTheHostMatchesThePerPortLookup() throws {
        let (fd, port) = try listenOnEphemeralPort()
        defer { close(fd) }
        let table = try XCTUnwrap(PortHolder.ListenerTable.read(ports: port...port))
        let holder = try XCTUnwrap(table.holders[port])
        XCTAssertEqual(holder.pid, getpid())
        let perPort = try XCTUnwrap(PortHolder.lookup(port: port))
        XCTAssertEqual(holder.pid, perPort.pid)
        XCTAssertEqual(holder.command, perPort.command)
    }

    /// 誰も待受していない窓は空の表(lsof は出力なしの 1 で終わる。読めなかった = nil とは区別する)
    func testEmptyWindowIsAnEmptyTableNotAFailure() throws {
        let (fd, port) = try listenOnEphemeralPort()
        close(fd)
        let table = try XCTUnwrap(PortHolder.ListenerTable.read(ports: port...port))
        XCTAssertTrue(table.holders.isEmpty)
    }

    /// 台帳の掃除と採番が表を引く形をソースで固定する(ポートごとの照会へ戻しても型は通り、緑のまま遅くなる)
    func testLedgerSweepAndPortAssignmentReadTheTable() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient/BridgeProvisioner.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("hasInApp ? PortHolder.describe(port: port, in: listeners) : nil"))
        XCTAssertEqual(source.components(separatedBy: "inappSourceDigest: inappSourceDigest, listeners: listeners,").count - 1, 3,
                       "計画の3つの planBridge 呼び出しが表を渡す")
        XCTAssertTrue(source.contains("ignoringPidFileFor: stopStalePort, listeners: listeners)"))
        XCTAssertTrue(source.contains("PortHolder.isHeldByAnotherDevice(port: $0, udid: $1, in: listeners)"))
    }

    private func listenOnEphemeralPort() throws -> (Int32, UInt16) {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_port = 0
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(fd, 4), 0)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(fd, $0, &len) }
        }
        return (fd, UInt16(bigEndian: addr.sin_port))
    }
}

private final class LockedCounter: @unchecked Sendable {
    // 不変条件: count は lock の内側でだけ読み書きする
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
