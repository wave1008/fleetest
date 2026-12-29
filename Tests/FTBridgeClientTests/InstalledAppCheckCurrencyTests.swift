// autoInstall の差分判定は、控えがあっても入っている側が差し替わっていれば「最新でない」と言う。

import XCTest
@testable import FTBridgeClient

final class InstalledAppCheckCurrencyTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("installed-currency-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func app(_ name: String, binary: String) throws -> String {
        let dir = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try binary.write(to: dir.appendingPathComponent("App"), atomically: true, encoding: .utf8)
        return dir.path
    }

    func testAReplacedInstallIsNotCurrentEvenWithACachedRecord() throws {
        let source = try app("source.app", binary: "build A")
        let installed = try app("installed.app", binary: "build A")
        var cached: String?
        XCTAssertTrue(InstalledAppCheck.isCurrent(appPath: source, installedPath: installed,
                                                  cached: nil, store: { cached = $0 }))
        XCTAssertNotNil(cached)
        XCTAssertTrue(InstalledAppCheck.isCurrent(appPath: source, installedPath: installed,
                                                  cached: cached, store: { _ in XCTFail("控えが一致すれば書き直さない") }))

        let other = try app("other.app", binary: "build B, installed by another route")
        XCTAssertFalse(InstalledAppCheck.isCurrent(appPath: source, installedPath: other,
                                                   cached: cached, store: { _ in }))
    }
}
