import XCTest
@testable import FTCore

/// 台の離脱の注入口は名指したレーンにだけ効く(名前の無いレーン・部分一致では効かない = 全レーンの暴発を防ぐ)
final class LaneLeaveInjectionTests: XCTestCase {
    func testOnlyTheNamedLaneIsInjected() {
        let env = [LaneLeaveInjection.environmentKey: "Pixel-04, Pixel-06"]
        XCTAssertTrue(LaneLeaveInjection.isInjected(lane: "Pixel-04", environment: env))
        XCTAssertTrue(LaneLeaveInjection.isInjected(lane: "Pixel-06", environment: env))
        XCTAssertFalse(LaneLeaveInjection.isInjected(lane: "Pixel-0", environment: env))
        XCTAssertFalse(LaneLeaveInjection.isInjected(lane: nil, environment: env))
        XCTAssertFalse(LaneLeaveInjection.isInjected(lane: "", environment: [LaneLeaveInjection.environmentKey: ""]))
        XCTAssertFalse(LaneLeaveInjection.isInjected(lane: "Pixel-04", environment: [:]))
    }
}
