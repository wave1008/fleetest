import XCTest
@testable import fleetest

/// ランタイムの自動選択の規則。探り自体(CLI を撃つ)はここでは行わない。
final class ServicesRuntimeLocatorTests: XCTestCase {
    /// 自動で Apple の常駐サービスを起こすのは Docker が使えないときだけ。明示なら起こす。`allowStart` false は常に起こさない
    func testAutoModeStartsAppleOnlyWhenDockerIsUnusable() {
        XCTAssertFalse(ServicesRuntimeLocator.mayStartApple(explicit: false, dockerUsable: true, allowStart: true))
        XCTAssertTrue(ServicesRuntimeLocator.mayStartApple(explicit: false, dockerUsable: false, allowStart: true))
        XCTAssertTrue(ServicesRuntimeLocator.mayStartApple(explicit: true, dockerUsable: true, allowStart: true))
        XCTAssertFalse(ServicesRuntimeLocator.mayStartApple(explicit: true, dockerUsable: false, allowStart: false))
        XCTAssertFalse(ServicesRuntimeLocator.mayStartApple(explicit: false, dockerUsable: false, allowStart: false))
    }

    /// launchd のドメインの案内は「user ドメインだけに登録」のときだけ出し、移し替えの手順は gui ドメインがあるときだけ添える
    func testAppleDomainNoteOnlyForUserDomainOnly() {
        typealias Reg = ServicesRuntimeLocator.AppleAPIServerRegistration
        let movable = ServicesRuntimeLocator.appleDomainNote(Reg(inUserDomain: true, inGUIDomain: false, guiDomainExists: true), uid: 501)
        XCTAssertTrue(movable?.contains("user/501") == true, movable ?? "")
        XCTAssertTrue(movable?.contains("launchctl bootstrap gui/501") == true, movable ?? "")
        let noGUI = ServicesRuntimeLocator.appleDomainNote(Reg(inUserDomain: true, inGUIDomain: false, guiDomainExists: false), uid: 501)
        XCTAssertTrue(noGUI?.contains("no GUI login session") == true, noGUI ?? "")
        XCTAssertFalse(noGUI?.contains("bootstrap") ?? true, noGUI ?? "")
        XCTAssertNil(ServicesRuntimeLocator.appleDomainNote(Reg(inUserDomain: false, inGUIDomain: true, guiDomainExists: true), uid: 501))
        XCTAssertNil(ServicesRuntimeLocator.appleDomainNote(Reg(inUserDomain: true, inGUIDomain: true, guiDomainExists: true), uid: 501))
        XCTAssertNil(ServicesRuntimeLocator.appleDomainNote(Reg(inUserDomain: false, inGUIDomain: false, guiDomainExists: true), uid: 501))
        XCTAssertNil(ServicesRuntimeLocator.appleDomainNote(nil, uid: 501))
    }

    /// launchctl の終了コードは 0 / 113 / 112(gui だけ)だけを読む。それ以外は「分からない」= 案内を出さない
    func testLaunchctlStatusMapping() {
        typealias Reg = ServicesRuntimeLocator.AppleAPIServerRegistration
        XCTAssertEqual(ServicesRuntimeLocator.appleAPIServerRegistration(userStatus: 0, guiStatus: 113),
                       Reg(inUserDomain: true, inGUIDomain: false, guiDomainExists: true))
        XCTAssertEqual(ServicesRuntimeLocator.appleAPIServerRegistration(userStatus: 0, guiStatus: 112),
                       Reg(inUserDomain: true, inGUIDomain: false, guiDomainExists: false))
        XCTAssertEqual(ServicesRuntimeLocator.appleAPIServerRegistration(userStatus: 113, guiStatus: 0),
                       Reg(inUserDomain: false, inGUIDomain: true, guiDomainExists: true))
        XCTAssertNil(ServicesRuntimeLocator.appleAPIServerRegistration(userStatus: 0, guiStatus: -1))
        XCTAssertNil(ServicesRuntimeLocator.appleAPIServerRegistration(userStatus: 112, guiStatus: 113))
        XCTAssertNil(ServicesRuntimeLocator.appleAPIServerRegistration(userStatus: 5, guiStatus: 0))
    }

    /// 出力が空なら括弧の中身を出さない・複数行は1行に寄せる
    func testOutputFactIsOneLine() {
        XCTAssertEqual(ServicesRuntimeLocator.outputFact("container ls", RuntimeCLIResult(status: 1, output: "", timedOut: false)),
                       "`container ls` exit 1")
        XCTAssertEqual(ServicesRuntimeLocator.outputFact("container ls", RuntimeCLIResult(status: 1, output: "a\nb\nc\n", timedOut: false)),
                       "`container ls` exit 1: b c")
    }
}
