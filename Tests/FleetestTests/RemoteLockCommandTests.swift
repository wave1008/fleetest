// `fleetest remote lock`(DR-280)の判定。外してよいのは同じ機械・同じ発行者・同じ pid が取った控えだけ
// (他人のロックや同じ発行者の別のプロセスのロックを消すと、その run・ビルドに次の重い処理を重ねる)。

import FTRemote
import XCTest
@testable import fleetest

final class RemoteLockCommandTests: XCTestCase {
    private let host = "MyMac.local"
    private let issuer = "issuer-a"

    private func info(pid: Int32 = 100, issuer: String? = nil, host: String? = nil) -> RemoteDispatchLockInfo {
        RemoteDispatchLockInfo(issuerHost: host ?? self.host, pid: pid, acquiredAt: "2026-12-07T00:00:00Z",
                               issuer: issuer ?? self.issuer)
    }

    func testOnlyTheSameMachineIssuerAndPidIsReleasable() {
        func releasable(_ held: RemoteDispatchLockInfo?) -> String? {
            RemoteCommand.Lock.releasableInfoText(probe: .held(held), infoText: "raw", holderPid: 100,
                                                  myIssuer: issuer, myHost: host)
        }
        XCTAssertEqual(releasable(info()), "raw")
        XCTAssertEqual(releasable(info(host: "mymac.LOCAL")), "raw", "ホスト名の大小は同じ機械")
        XCTAssertNil(releasable(info(pid: 101)), "同じ発行者の別のプロセス")
        XCTAssertNil(releasable(info(issuer: "issuer-b")), "他人")
        XCTAssertNil(releasable(info(host: "Other.local")), "別の機械")
        XCTAssertNil(releasable(nil), "控えが読めない = 持ち主を確かめられない")
        XCTAssertNil(RemoteCommand.Lock.releasableInfoText(probe: .absent, infoText: "raw", holderPid: 100,
                                                           myIssuer: issuer, myHost: host))
        XCTAssertNil(RemoteCommand.Lock.releasableInfoText(probe: .held(info()), infoText: nil, holderPid: 100,
                                                           myIssuer: issuer, myHost: host),
                     "生のテキストが無いと読んだ控えと同じときだけ消す形にできない")
    }

    func testRefusalIsNilOnlyWhenAcquired() {
        XCTAssertNil(RemoteCommand.Lock.refusal(.acquired))
        let held = RemoteCommand.Lock.refusal(.held(position: 1, total: 1, holder: info(pid: 7)))
        XCTAssertNotNil(held)
        XCTAssertTrue(held?.contains("another dispatch holds this runner") ?? false, held ?? "")
        XCTAssertEqual(RemoteCommand.Lock.refusal(.waiting(position: 3, total: 3, holder: nil)),
                       "2 dispatch(es) are waiting for this runner ahead of this lock")
    }
}
