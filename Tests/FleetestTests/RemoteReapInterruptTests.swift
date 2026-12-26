// 孤児 hooks の代行の ssh(最長 300 秒)は中断を子へ中継する。
// **このテストは自プロセスへ SIGINT を撃つ**(先に observer でシグナルソースを張る。InterruptRelayTests と同じ)

import FTCore
import Foundation
import XCTest
@testable import fleetest

final class RemoteReapInterruptTests: XCTestCase {

    override func tearDown() {
        InterruptRelay.resetReceivedInterruptForTesting()
        super.tearDown()
    }

    func testCollectsOutputAndStatus() throws {
        let result = try RemoteRunDispatcher.runRelayingInterrupt(
            ["/bin/sh", "-c", "echo out; echo err >&2; exit 3"], timeoutSeconds: 30)
        XCTAssertEqual(result.status, 3)
        XCTAssertTrue(result.output.contains("out") && result.output.contains("err"), result.output)
    }

    func testAnInterruptStopsTheChild() throws {
        let keep = InterruptRelay.observing {}
        defer { keep.stop() }
        DedicatedThread.start(name: "test.interrupt") {
            Thread.sleep(forTimeInterval: 0.5)
            kill(getpid(), SIGINT)
        }
        // 中継が無ければ期限切れで投げる
        let result = try RemoteRunDispatcher.runRelayingInterrupt(["sleep", "60"], timeoutSeconds: 20)
        XCTAssertNotEqual(result.status, 0)
    }
}
