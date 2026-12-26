// align / setup のロック解放は「取ったときの控えと同じときだけ消す」。ssh の代わりに手元の /bin/sh で撃つ。

import FTCore
import FTRemote
import Foundation
import XCTest
@testable import fleetest

final class RemoteAlignLockReleaseTests: XCTestCase {
    private var home = ""

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("ft-align-lock-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: home) }

    private var lockExists: Bool {
        FileManager.default.fileExists(atPath: RemoteDispatchLock.lockDirPath(home: home))
    }

    private func info(pid: Int32) -> RemoteDispatchLockInfo {
        RemoteDispatchLockInfo.now(issuerHost: "host'a", pid: pid, issuer: "me@x")
    }

    /// 取得は align と同じ待機列のコマンド(書かれる info が encode と一致することもここで確かめる)
    private func acquire(_ info: RemoteDispatchLockInfo) throws {
        let ticket = DispatchTicket.now(issuer: info.issuer, group: "g\(info.pid)")
        let result = try Shell.run(["/bin/sh", "-c",
            RemoteDispatchQueue.enqueueAndTryAcquireCommand(home: home, ticket: ticket, info: info)])
        XCTAssertEqual(RemoteDispatchQueue.parseOutcome(result.output, ticket: ticket), .acquired, result.output)
    }

    private func release(_ info: RemoteDispatchLockInfo) throws -> [String] {
        var said: [String] = []
        releaseRemoteDispatchLock(
            hostSpec: try RemoteHostSpec.parse("user@runner"),
            layout: RemoteLayout(base: home + "/base", issuer: "me", home: home), info: info,
            run: { try Shell.run(["/bin/sh", "-c", $0.last ?? ""]) }, report: { said.append($0) })
        return said
    }

    func testReleasesItsOwnLockSilently() throws {
        let mine = info(pid: 1)
        try acquire(mine)
        XCTAssertEqual(try release(mine), [])
        XCTAssertFalse(lockExists)
    }

    func testKeepsALockTakenByAnotherRunAndSaysSo() throws {
        let mine = info(pid: 1)
        try acquire(mine)
        _ = try Shell.run(["/bin/sh", "-c", RemoteDispatchLock.releaseCommand(home: home)])
        try acquire(info(pid: 2))
        let said = try release(mine)
        XCTAssertTrue(lockExists, "消えた = 次の run のロックを消している")
        XCTAssertEqual(said.count, 1)
        XCTAssertTrue(said.first?.contains("did not remove") == true, "\(said)")
    }
}
