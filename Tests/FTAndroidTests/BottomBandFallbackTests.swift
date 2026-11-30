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

    private let noHeight = """
          EdgeBackGestureHandler:
            mIsGestureHandlingEnabled=true
            mEdgeWidthLeft=78
            mEdgeWidthRight=78
          mLastReportedConfig=
        """
    private var withHeight: String { noHeight.replacingOccurrences(of: "mEdgeWidthRight=78", with: "mEdgeWidthRight=78\n            mBottomGestureHeight=88") }

    /// 密度が読めなかった回に見積もりのフォールバックを使った帯は控えない(密度が読めた後まで 192px を持ち越さない)
    func testFallbackFromAnUnreadDensityIsNotCached() {
        let read = AndroidDriver.readBottomBand(dumpsys: noHeight, readDensity: nil)
        XCTAssertEqual(read.value?.bottom, 192)
        XCTAssertFalse(read.cacheable)
    }

    /// ダンプが高さを申告した値は、密度が読めなくても控える(毎回 dumpsys を払わない)
    func testReportedHeightIsCachedEvenWithoutDensity() {
        let read = AndroidDriver.readBottomBand(dumpsys: withHeight, readDensity: nil)
        XCTAssertEqual(read.value?.bottom, 88)
        XCTAssertTrue(read.cacheable)
    }

    /// 読めた密度 1.0(mdpi)はその値のフォールバックで控える
    func testReadDensityOneIsUsedAndCached() {
        let read = AndroidDriver.readBottomBand(dumpsys: noHeight, readDensity: 1)
        XCTAssertEqual(read.value?.bottom, 48)
        XCTAssertTrue(read.cacheable)
    }
}
