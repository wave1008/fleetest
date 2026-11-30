// ダンプに帯の高さが無い端末の下端の帯のフォールバック: 読めた密度(mdpi の 1.0 を含む)はその値・読めなかった回だけ最大の段。
// 破ると: 本当の mdpi の端末で帯を 192px と見て、帯より上の棚の払いを断る / 読めなかった回に 48px へ細めて帯の中を払う

import XCTest
@testable import FTAndroid

final class BottomBandFallbackTests: XCTestCase {
    func testReadDensityIsUsedAsIs() {
        XCTAssertEqual(AndroidDriver.bottomBandFallbackPx(readDensity: 1), 48)
        XCTAssertEqual(AndroidDriver.bottomBandFallbackPx(readDensity: 2.75), 132)
    }

    func testUnreadDensityUsesTheLargestBucket() {
        XCTAssertEqual(AndroidDriver.bottomBandFallbackPx(readDensity: nil), 192)
    }
}
