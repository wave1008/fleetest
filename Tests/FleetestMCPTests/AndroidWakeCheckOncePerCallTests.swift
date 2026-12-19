// Android の消灯・ロックの確認は1回の呼び出しにつき1回(`MCPServer.wakeCheckNeeded`)。破ると: 呼び出しごとに adb の確認を
// 2〜3回払う(約 33ms ずつ)か、次の呼び出しで確かめずに消灯した画面へ撃つ
import XCTest
@testable import fleetest_mcp

final class AndroidWakeCheckOncePerCallTests: XCTestCase {
    func testSameCallChecksOnce() {
        XCTAssertTrue(MCPServer.wakeCheckNeeded(callID: 7, checkedCallID: nil))
        XCTAssertFalse(MCPServer.wakeCheckNeeded(callID: 7, checkedCallID: 7))
    }

    func testNextCallChecksAgain() {
        XCTAssertTrue(MCPServer.wakeCheckNeeded(callID: 8, checkedCallID: 7))
    }

    func testOutsideACallAlwaysChecks() {
        XCTAssertTrue(MCPServer.wakeCheckNeeded(callID: 0, checkedCallID: 0))
    }
}
