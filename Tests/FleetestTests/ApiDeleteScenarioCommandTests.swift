import XCTest
@testable import fleetest

final class ApiDeleteScenarioCommandTests: XCTestCase {

    private func file(_ name: String, _ text: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("delete-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func delete(_ url: URL, className: String) async throws {
        let command = try ApiDeleteScenarioCommand.parse(
            ["--file", url.path, "--class", className, "--delete-file"])
        try await command.run()
    }

    func testDeletesTheFileThatDeclaresTheClass() async throws {
        let url = try file("A.swift", "@TestClass\nfinal class A {}\n")
        try await delete(url, className: "A")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// 指されたクラスが無いファイル・.swift でないファイルは消さない
    func testKeepsAFileThatDoesNotDeclareTheClass() async throws {
        for (name, className) in [("B.swift", "A"), ("notes.txt", "B")] {
            let url = try file(name, "@TestClass\nfinal class B {}\n")
            do {
                try await delete(url, className: className)
                XCTFail("must refuse \(name)")
            } catch {}
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), name)
        }
    }
}
