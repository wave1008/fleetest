// `fleetest api remote-machines --order`(設定タブの↑ボタンが拡張経由で撃つ)。
// --order は単独。--import + --remove だけは併せられる(マシン名の変更を1回の保存にする)。
// run() は ~/.config/fleetest/config.json を読み書きするので、ここでは解析と値の読み取りだけを試す

import XCTest
@testable import fleetest
import FTCore

final class ApiRemoteHostsOrderTests: XCTestCase {

    func testOrderAloneIsAccepted() throws {
        let command = try ApiRemoteHostsCommand.parse(["--order", "M1Ultra,M1Max"])
        XCTAssertEqual(command.order, "M1Ultra,M1Max")
    }

    func testOrderCannotBeCombinedWithOtherWrites() {
        for args in [["--order", "a", "--remove", "b"],
                     ["--order", "a", "--import", "[]"]] {
            XCTAssertThrowsError(try ApiRemoteHostsCommand.parse(args), "\(args)") { error in
                XCTAssertTrue(ApiRemoteHostsCommand.message(for: error).contains("cannot be combined"),
                              ApiRemoteHostsCommand.message(for: error))
            }
        }
    }

    func testImportCanBeCombinedWithRemove() {
        XCTAssertNoThrow(try ApiRemoteHostsCommand.parse(["--import", "[]", "--remove", "b"]))
    }

    /// 改名は旧名を外してから入れる(同じ host でも重複にならない)。pin も送られた値が残る
    func testRenameRemovesTheOldNameBeforeImporting() throws {
        var config = LocalConfig(remoteHosts: [RemoteHostEntry(machine: "old", host: "user@h")])
        try ApiRemoteHostsCommand.applyWrites(
            importJSON: #"[{"machine":"new","host":"user@h","developerDir":"/Applications/Xcode.app"}]"#,
            remove: "old", to: &config)
        XCTAssertEqual(config.remoteHosts?.map(\.machine), ["new"])
        XCTAssertEqual(config.remoteHosts?.first?.developerDir, "/Applications/Xcode.app")
    }

    /// 入れる側が検証で落ちたら投げる = run() は保存しない(旧登録が残る)
    func testRenameWithAnInvalidNewEntryThrows() {
        var config = LocalConfig(remoteHosts: [RemoteHostEntry(machine: "old", host: "user@h")])
        XCTAssertThrowsError(try ApiRemoteHostsCommand.applyWrites(
            importJSON: #"[{"machine":"local","host":"x"},{"machine":"bad name","host":"user@h"}]"#,
            remove: "old", to: &config))
    }

    func testOrderNamesSplitsOnCommasAndDropsBlanks() {
        XCTAssertEqual(ApiRemoteHostsCommand.orderNames("M1Ultra,M1Max"), ["M1Ultra", "M1Max"])
        XCTAssertEqual(ApiRemoteHostsCommand.orderNames(" a , b ,,c "), ["a", "b", "c"])
        XCTAssertEqual(ApiRemoteHostsCommand.orderNames(""), [])
        // split は空の要素を返さないが、空白だけの要素は trim の後に空になる
        XCTAssertEqual(ApiRemoteHostsCommand.orderNames("a, ,b"), ["a", "b"])
    }
}
