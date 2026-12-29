import XCTest

/// XCUITest ランナーは xcodebuild でしかコンパイルされないので、触る前の確認と状態の後始末をソースで固定する
final class RunnerTouchGuardSourceTests: XCTestCase {

    private func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/\(name)"), encoding: .utf8)
    }

    /// `head` の行から次の4字下げの閉じ括弧まで
    private func body(_ head: String, in code: String) throws -> String {
        let start = try XCTUnwrap(code.range(of: head), "\(head) が見つからない")
        let end = try XCTUnwrap(code.range(of: "\n    }\n", range: start.upperBound..<code.endIndex), head)
        return String(code[start.upperBound..<end.lowerBound])
    }

    func testForegroundIsCheckedAgainAfterTheWaitBeforeReadingOrTouching() throws {
        let router = try source("BridgeRouter.swift")
        let gate = try body("private func refuseIfMovedBeforeFire(", in: router)
        let check = try XCTUnwrap(gate.range(of: "_ = try requireForegroundAppForGesture()"))
        let read = try XCTUnwrap(gate.range(of: "captureOnce(app)"))
        let refOnly = try XCTUnwrap(gate.range(of: "guard let ref"))
        XCTAssertLessThan(check.lowerBound, refOnly.lowerBound, "座標指定のタップが確認を飛ばす")
        XCTAssertLessThan(check.lowerBound, read.lowerBound)
    }

    func testOnlyAReadableStatusBarIsRememberedInPortraitAndTheCacheFollowsTheApp() throws {
        let router = try source("BridgeRouter.swift")
        XCTAssertTrue(try body("private func statusBarBand(screen: CGRect)", in: router)
            .contains("if band != .unknown || screen.width > screen.height { statusBarBottomByScreen[key] = band }"))
        let launch = try body("private func handleLaunch(", in: router)
        XCTAssertTrue(launch.contains("if req.bundleID != sessionBundleID {"))
        XCTAssertTrue(launch.contains("statusBarBottomByScreen = [:]"))
        XCTAssertTrue(launch.contains("webSliderGrab = nil"))
        XCTAssertTrue(try body("private func handleTerminate(", in: router).contains("webSliderGrab = nil"))
    }

    func testAWebSliderGrabThatMovedNothingIsDropped() throws {
        let drag = try body("private func dragWebSlider(", in: try source("BridgeRouter.swift"))
        let drop = try XCTUnwrap(drag.range(of: "webSliderGrab = nil"))
        let search = try XCTUnwrap(drag.range(of: "for start in starts"))
        XCTAssertLessThan(drop.lowerBound, search.lowerBound)
        XCTAssertFalse(drag.contains("var thumb = grabbed"), "控えの位置をそのまま掴めた扱いにしている")
        // 木に見えているつまみから引いた回は、値が同じ刻みに入って変わらなくても探さない(探すと端まで振る)
        XCTAssertTrue(drag.contains("if seen || (slider.value as? String) != before {"))
        let found = try XCTUnwrap(drag.range(of: "guard let thumb else { return }"))
        XCTAssertTrue(drag[found.upperBound...].contains("webSliderGrab = "), "つまみを見つけた後の居場所を控えていない")
    }

    func testEveryTouchRouteChecksForASecondaryDisplay() throws {
        let router = try source("BridgeRouter.swift")
        for head in ["private func handleSwipe(", "private func handleSystemUITap(",
                     "private func handleSystemUISwipe(", "private func dragWebSlider("] {
            XCTAssertTrue(try body(head, in: router).contains("DisplayRouting.target(for:"), head)
        }
        XCTAssertTrue(try body("private func handleTap(", in: router)
            .contains("systemUI: sessionBundleID == \"com.apple.springboard\")"))
        let pinch = try source("CoordinatePinch.swift")
        XCTAssertTrue(pinch.contains("name: \"fleetest tap\", orientation: .portrait, display: display, systemUI: systemUI)"))
    }

    func testGestureRoutesCarryAnXCTestFailureAsANote() throws {
        let router = try source("BridgeRouter.swift")
        for path in ["/press", "/swipe", "/drag", "/doubletap", "/pinch"] {
            let table = try XCTUnwrap(router.range(of: "issueNotedPaths: Set<String> = ["))
            let line = router[table.upperBound...].prefix { $0 != "]" }
            XCTAssertTrue(line.contains("\"\(path)\""), path)
        }
        let handle = try body("func handle(_ request: BridgeHTTPServer.Request)", in: router)
        XCTAssertTrue(handle.contains("if notesIssues { UnrecordedIssues.reset() }"))
        XCTAssertTrue(handle.contains("response = Self.notingIssue(failure, on: response)"))
    }

    /// NSException は `defer` を飛ばすので、次の要求の頭で戻す
    func testStateLeftByAnExceptionIsResetAtTheNextRequest() throws {
        let router = try source("BridgeRouter.swift")
        let handle = try body("func handle(_ request: BridgeHTTPServer.Request)", in: router)
        let reset = try XCTUnwrap(handle.range(of: "QuiescenceWait.resetRequestState()"))
        let enter = try XCTUnwrap(handle.range(of: "ResponseMeasurement.requestDepth += 1"))
        XCTAssertLessThan(reset.lowerBound, enter.lowerBound)
        XCTAssertTrue(handle.contains("ResponseMeasurement.requestDepth = 0"))
        let wait = try source("QuiescenceWait.swift")
        let state = try body("static func resetRequestState()", in: wait)
        for line in ["skipping = false", "capArmed = false", "skippingPostEvent = false", "capOverrideSeconds = nil",
                     "capDepth = 0", "timeoutSetter?(previous)"] {
            XCTAssertTrue(state.contains(line), line)
        }
        XCTAssertTrue(wait.contains("cappedFrom = previous"), "戻す値を控えていない")
    }
}
