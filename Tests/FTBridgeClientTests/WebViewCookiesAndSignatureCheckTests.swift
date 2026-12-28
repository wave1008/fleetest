// clearAppData が「WebView の Cookie が残りうる」と言う条件と、署名を確かめられないときの理由(実機の in-app 注入)

import XCTest
@testable import FTBridgeClient

final class WebViewCookiesAndSignatureCheckTests: XCTestCase {

    /// `<tmp>/data/Containers/Data/Application/X` と端末全体の Cookie ストアを作る
    private func container(webKit: Bool, storePages: UInt8?) throws -> String {
        let fm = FileManager.default
        let data = fm.temporaryDirectory.appendingPathComponent("ft-cookies-\(UUID().uuidString)/data")
        addTeardownBlock { try? FileManager.default.removeItem(at: data.deletingLastPathComponent()) }
        let app = data.appendingPathComponent("Containers/Data/Application/X")
        try fm.createDirectory(at: app.appendingPathComponent("Library/WebKit"), withIntermediateDirectories: true)
        if webKit {
            try fm.createDirectory(at: app.appendingPathComponent("Library/WebKit/com.example"), withIntermediateDirectories: true)
        }
        if let storePages {
            let store = data.appendingPathComponent("Library/Cookies")
            try fm.createDirectory(at: store, withIntermediateDirectories: true)
            try Data([0x63, 0x6F, 0x6F, 0x6B, 0, 0, 0, storePages])
                .write(to: store.appendingPathComponent("Cookies.binarycookies"))
        }
        return app.path
    }

    func testAWebKitAppWithStoredCookiesMayKeepThem() throws {
        XCTAssertTrue(BridgeClient.webViewCookiesMayRemain(dataContainer: try container(webKit: true, storePages: 1)))
    }

    func testNothingToSayWithoutWebKitDataOrCookies() throws {
        for (webKit, pages) in [(false, UInt8(1)), (true, UInt8(0))] {
            XCTAssertFalse(BridgeClient.webViewCookiesMayRemain(dataContainer: try container(webKit: webKit, storePages: pages)))
        }
        XCTAssertFalse(BridgeClient.webViewCookiesMayRemain(dataContainer: try container(webKit: true, storePages: nil)))
    }

    func testNoPackagePathIsNotCalledNotDevelopmentSigned() {
        let verdict = InAppCodeSign.inspect(appBundle: "", sourceDigest: nil)
        XCTAssertFalse(verdict.injectable)
        XCTAssertEqual(verdict.reason, InAppCodeSign.noAppPackageReason)
    }

    func testAFailedCodesignIsNotCalledNotDevelopmentSigned() {
        let verdict = InAppCodeSign.inspect(appBundle: "/nonexistent-ft/App.app", sourceDigest: nil)
        XCTAssertFalse(verdict.injectable)
        XCTAssertTrue(verdict.reason?.hasPrefix("could not check the app's signature") == true, verdict.reason ?? "nil")
    }
}
