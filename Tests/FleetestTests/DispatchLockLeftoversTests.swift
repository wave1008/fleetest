// 取得・解放の ssh が切れたときの、残ったロックの外し直しを本物のシェルのコマンドで通す。
// PATH の先頭に偽の ssh を置き、最後の引数(向こうで走るコマンド)を手元の /bin/sh で一時フォルダに対して実行する

import FTCore
import FTRemote
import Foundation
import XCTest
@testable import fleetest

final class DispatchLockLeftoversTests: XCTestCase {
    private var dir: URL!
    private var savedPath: String?

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleetest-lock-leftovers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ssh = dir.appendingPathComponent("ssh")
        // modes の1行目を1回ぶんとして使う: cut = 実行してから 255 / lost = 実行せずに 255 / それ以外・空 = 普通に実行
        try """
        #!/bin/sh
        d="\(dir.path)"
        for last; do :; done
        mode=$(head -n 1 "$d/modes" 2>/dev/null)
        [ -f "$d/modes" ] && tail -n +2 "$d/modes" > "$d/modes.next" && mv "$d/modes.next" "$d/modes"
        [ "$mode" = lost ] && exit 255
        /bin/sh -c "$last"
        code=$?
        [ "$mode" = cut ] && exit 255
        exit $code
        """.write(to: ssh, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ssh.path)
        savedPath = ProcessInfo.processInfo.environment["PATH"]
        setenv("PATH", dir.path + ":" + (savedPath ?? "/usr/bin:/bin"), 1)
    }

    override func tearDownWithError() throws {
        if let savedPath { setenv("PATH", savedPath, 1) } else { unsetenv("PATH") }
        try? FileManager.default.removeItem(at: dir)
    }

    private var home: String { dir.appendingPathComponent("home").path }
    private var layout: RemoteLayout { RemoteLayout(base: home + "/runner", issuer: "tester", home: home) }
    private var lockInfo: URL { URL(fileURLWithPath: RemoteDispatchLock.infoFilePath(home: home)) }
    private var isLocked: Bool { FileManager.default.fileExists(atPath: RemoteDispatchLock.lockDirPath(home: home)) }

    private func modes(_ list: String...) throws {
        try (list.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("modes"), atomically: true, encoding: .utf8)
    }

    private func dispatcher(_ leftovers: DispatchLockLeftovers?) throws -> RemoteRunDispatcher {
        var made = RemoteRunDispatcher(host: try RemoteHostSpec.parse("ci@runner"), remoteDirRaw: "~/runner", localRepoRoot: dir)
        made.hostLabel = "Runner"
        made.lockLeftovers = leftovers
        return made
    }

    private func assertUnreachable(_ body: () throws -> Void, line: UInt = #line) {
        XCTAssertThrowsError(try body(), line: line) {
            guard case RemoteDispatchError.unreachable = $0 else { return XCTFail("\($0)", line: line) }
        }
    }

    /// 取得が向こうで効いた後に切れても、その場で外す(残すと、続く子が生きた親の pid のロックに断られる)
    func testAnAcquireCutAfterItTookEffectIsReleasedOnTheSpot() throws {
        let box = DispatchLockLeftovers()
        let target = try dispatcher(box)
        try modes("cut")
        assertUnreachable {
            try target.acquireDispatchLockReclaimingOnCut(layout: layout, runGroup: nil, interruptFlag: DispatchInterruptFlag())
        }
        XCTAssertFalse(isLocked)
        XCTAssertEqual(box.uncertainMachines, [])
    }

    /// `--force-lock` の取得が切れたときも、シナリオの失敗(1)でなく「届かなかった」で投げ、その場で外す
    func testAForcedAcquireThatIsCutIsUnreachable() throws {
        let box = DispatchLockLeftovers()
        var target = try dispatcher(box)
        target.forceLock = true
        // 1回目 = 自分のチケットを消す・2回目 = 奪う
        try modes("ok", "cut")
        assertUnreachable {
            try target.acquireDispatchLockReclaimingOnCut(layout: layout, runGroup: nil, interruptFlag: DispatchInterruptFlag())
        }
        XCTAssertFalse(isLocked)
        XCTAssertEqual(box.uncertainMachines, [])
        try modes("ok", "lost", "lost")
        assertUnreachable {
            try target.acquireDispatchLockReclaimingOnCut(layout: layout, runGroup: nil, interruptFlag: DispatchInterruptFlag())
        }
        XCTAssertEqual(box.uncertainMachines, ["Runner"])
    }

    /// 外し直しも届かなければ控えが残り、次の取得の前に外して取り直せる
    func testALeftoverIsReclaimedBeforeTheNextAcquire() throws {
        let box = DispatchLockLeftovers()
        let target = try dispatcher(box)
        try modes("cut", "lost")
        assertUnreachable {
            try target.acquireDispatchLockReclaimingOnCut(layout: layout, runGroup: nil, interruptFlag: DispatchInterruptFlag())
        }
        XCTAssertTrue(isLocked)
        XCTAssertEqual(box.uncertainMachines, ["Runner"])
        try target.acquireDispatchLock(layout: layout, runGroup: nil, interruptFlag: DispatchInterruptFlag())
        XCTAssertTrue(isLocked)
        XCTAssertEqual(box.uncertainMachines, [], "取り直したロックは握っている側")
        target.releaseDispatchLock(layout: layout)
        XCTAssertFalse(isLocked)
    }

    /// 解放が届かなかった後に別の run が取っていたら、外し直しも遅れた解放も消さない
    func testAnotherRunsLockIsNeverRemoved() throws {
        let box = DispatchLockLeftovers()
        let target = try dispatcher(box)
        try target.acquireDispatchLock(layout: layout, runGroup: nil, interruptFlag: DispatchInterruptFlag())
        try modes("lost")
        target.releaseDispatchLock(layout: layout)
        XCTAssertEqual(box.uncertainMachines, ["Runner"])
        try "someone else".write(to: lockInfo, atomically: true, encoding: .utf8)
        target.releaseDispatchLock(layout: layout)
        XCTAssertTrue(isLocked, "他の run のロックを消した")
        box.note(target: "ci@runner", .init(machine: "Runner", home: home,
                                            info: .now(issuerHost: "h", pid: 1, issuer: "i"), uncertain: true))
        try target.reclaimLeftoverLock()
        XCTAssertTrue(isLocked, "他の run のロックを消した")
        XCTAssertEqual(box.uncertainMachines, [])
    }
}
