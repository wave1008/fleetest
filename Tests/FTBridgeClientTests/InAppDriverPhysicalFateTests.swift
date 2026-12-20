import XCTest
@testable import FTBridgeClient
import FTCore

/// 実機の in-app の接続断は、.ips を探さず生死の照会(`appRunningProbe`)だけで帰属を言う。照会できなければ従来の文
final class InAppDriverPhysicalFateTests: XCTestCase {
    private func driver(alive: Bool?) -> InAppDriver {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        _ = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        let port = UInt16(bigEndian: addr.sin_port)
        close(fd)
        let d = InAppDriver(repoRoot: URL(fileURLWithPath: NSTemporaryDirectory()),
                            udid: "00000000-0000000000000000", port: port, ownBundleID: "com.example.app", physical: true)
        d.appRunningProbe = { _ in alive }
        d.setLastBundleIDForTest("com.example.app")
        return d
    }

    private func fate(of d: InAppDriver) async -> AppFate? {
        do { _ = try await d.status(); return nil }
        catch DriverError.bridgeConnectionRefused(let ctx, _) { return ctx.appFate }
        catch DriverError.bridgeUnreachable(let ctx, _) { return ctx.appFate }
        catch { return nil }
    }

    func testPhysicalProcessGoneIsAttributedWithoutSearchingCrashReports() async {
        let start = Date()
        let f = await fate(of: driver(alive: false))
        XCTAssertEqual(f, .processGone)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3, ".ips のポーリング(約 3.5 秒)へ入っていない")
    }

    func testPhysicalAliveButSilentIsAttributed() async {
        let f = await fate(of: driver(alive: true))
        XCTAssertEqual(f, .aliveButNotAnswering)
    }

    func testPhysicalUnknownLifeKeepsTheOldText() async {
        let f = await fate(of: driver(alive: nil))
        XCTAssertNil(f)
    }
}
