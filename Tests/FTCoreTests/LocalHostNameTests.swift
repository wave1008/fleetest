import XCTest
@testable import FTCore

final class LocalHostNameTests: XCTestCase {
    func testIsTheKernelHostNameInLowerCase() throws {
        let raw = try XCTUnwrap(LocalHostName.raw)
        XCTAssertFalse(raw.isEmpty)
        XCTAssertEqual(LocalHostName.current, raw.lowercased())
    }

    /// 逆引きで決まる名前は呼ぶたびに変わりうるので、照合に使う所へ戻さない
    func testNoSourceReadsTheReverseLookedUpName() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil))
        var seen = 0, offenders: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            seen += 1
            if url.lastPathComponent != "LocalHostName.swift", try String(contentsOf: url, encoding: .utf8).contains("processInfo.hostName") {
                offenders.append(url.lastPathComponent)
            }
        }
        XCTAssertGreaterThan(seen, 500)
        XCTAssertEqual(offenders, [], "LocalHostName.current を使う")
    }
}
