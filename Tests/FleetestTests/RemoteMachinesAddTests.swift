// `remote machines add` は upsert。省略した欄は既存の値を保つ

import FTCore
import XCTest
@testable import fleetest

final class RemoteMachinesAddTests: XCTestCase {
    private let existing = RemoteHostEntry(machine: "m1", host: "u@old", dir: "~/base",
                                           fmConcurrency: 2, developerDir: "/Applications/Xcode.app")

    private func merged(_ arguments: [String]) throws -> RemoteHostEntry {
        try RemoteCommand.Machines.Add.parse(["m1", "--host", "u@new"] + arguments).mergedEntry(existing: existing)
    }

    func testOmittedSettingsAreKept() throws {
        let entry = try merged([])
        XCTAssertEqual(entry.host, "u@new")
        XCTAssertEqual(entry.dir, "~/base")
        XCTAssertEqual(entry.fmConcurrency, 2)
        XCTAssertEqual(entry.developerDir, "/Applications/Xcode.app")
    }

    func testGivenAndClearedSettingsWin() throws {
        XCTAssertEqual(try merged(["--dir", "~/other"]).dir, "~/other")
        XCTAssertNil(try merged(["--clear-dir"]).dir)
    }
}
