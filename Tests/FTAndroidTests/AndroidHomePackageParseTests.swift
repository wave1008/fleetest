@testable import FTAndroid
import XCTest

/// `resolve-activity --brief -c HOME` の出力からランチャーのパッケージを取る(ライブ操作の「アプリを再起動」がホーム画面を断る)
final class AndroidHomePackageParseTests: XCTestCase {
    func testTakesThePackageOfTheLastComponentLine() {
        let output = "priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=true\n"
            + "com.google.android.apps.nexuslauncher/.NexusLauncherActivity\n"
        XCTAssertEqual(AndroidDriver.parseHomePackage(output), "com.google.android.apps.nexuslauncher")
        // 前置きの行に `/` があっても採るのは最後の行(コンポーネントは末尾に1行だけ出る)
        let withSlashEarlier = "mimeType=*/* priority=0 isDefault=true\n"
            + "com.example.launcher/.Home\n"
        XCTAssertEqual(AndroidDriver.parseHomePackage(withSlashEarlier), "com.example.launcher")
    }

    /// ランチャーが複数あって既定が無いと選択画面が返る = ランチャーを決められない
    func testResolverActivityIsUnknown() {
        XCTAssertNil(AndroidDriver.parseHomePackage("android/com.android.internal.app.ResolverActivity\n"))
    }

    func testNoComponentIsUnknown() {
        XCTAssertNil(AndroidDriver.parseHomePackage("No activity found\n"))
        XCTAssertNil(AndroidDriver.parseHomePackage(""))
    }
}
