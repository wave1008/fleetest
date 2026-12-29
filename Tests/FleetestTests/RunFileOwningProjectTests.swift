// run-file の「登録済みのファイルか」は利用者のパッケージで調べる(ツールのルートではない)

import FTCore
import XCTest
@testable import fleetest

final class RunFileOwningProjectTests: XCTestCase {
    private var package: URL!

    override func setUpWithError() throws {
        package = FileManager.default.temporaryDirectory.appendingPathComponent("runfile-pkg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: package.appendingPathComponent("TestProjects/app/scenarios/_disabled"), withIntermediateDirectories: true)
        try "".write(to: package.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        setenv(ProcessEnvironmentKey.packageRoot, package.path, 1)
    }

    override func tearDownWithError() throws {
        unsetenv(ProcessEnvironmentKey.packageRoot)
        try? FileManager.default.removeItem(at: package)
    }

    func testAScenarioInTheUsersPackageIsRegistered() {
        let file = package.appendingPathComponent("TestProjects/app/scenarios/A.swift")
        XCTAssertEqual(RunFileCommand.owningProject(of: [file])?.name, "app")
        let disabled = package.appendingPathComponent("TestProjects/app/scenarios/_disabled/B.swift")
        XCTAssertNil(RunFileCommand.owningProject(of: [disabled]))
    }
}
