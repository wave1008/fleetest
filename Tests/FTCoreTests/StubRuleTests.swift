import XCTest
@testable import FTCore

final class StubRuleTests: XCTestCase {
    private let phone = StubDevice.simulator(udid: "A")
    private let other = StubDevice.emulator(serial: "emulator-5554")

    private func endpoint(_ text: String) throws -> StubEndpoint { try StubEndpoint.parse(text).get() }
    private func rule(_ text: String, status: Int? = 500, body: String? = nil, delay: Double = 0, times: Int? = nil) throws -> StubRule {
        try StubRule.make(text, status: status, body: body, delaySeconds: delay, times: times).get()
    }
    private func reason(_ text: String = "GET /a", status: Int? = nil, body: String? = nil, delay: Double = 0, times: Int? = nil) -> String {
        guard case .failure(let error) = StubRule.make(text, status: status, body: body, delaySeconds: delay, times: times) else { return "" }
        return error.message
    }

    func testMatchingOfMethodPathQueryAndTrailingStar() throws {
        XCTAssertTrue(try endpoint("GET /orders").matches(method: "GET", target: "/orders"))
        XCTAssertTrue(try endpoint("get /orders").matches(method: "GET", target: "/orders?page=2"), "? を書かなければクエリは見ない")
        XCTAssertFalse(try endpoint("GET /orders").matches(method: "POST", target: "/orders"))
        XCTAssertFalse(try endpoint("GET /orders").matches(method: "GET", target: "/orders/1"), "前方一致は * を書いたときだけ")
        XCTAssertTrue(try endpoint("GET /orders*").matches(method: "GET", target: "/orders/1?x=1"))
        XCTAssertTrue(try endpoint("* /orders").matches(method: "DELETE", target: "/orders"))
        XCTAssertTrue(try endpoint("GET /orders?page=2").matches(method: "GET", target: "/orders?page=2"))
        XCTAssertFalse(try endpoint("GET /orders?page=2").matches(method: "GET", target: "/orders?page=3"))
    }

    func testDeclarationsThatCannotWorkAreRefusedWithTheReason() {
        XCTAssertTrue(reason("/orders", status: 500).contains("<METHOD> <path>"))
        XCTAssertTrue(reason("GET http://10.0.2.2/orders", status: 500).contains("must start with \"/\""))
        XCTAssertTrue(reason("GET /a/*/b", status: 500).contains("only at the end"))
        XCTAssertTrue(reason(status: 100).contains("200-599"))
        XCTAssertTrue(reason(status: 500, times: 0).contains("times"))
        XCTAssertTrue(reason(delay: -1).contains("delaySeconds"))
        XCTAssertTrue(reason().contains("nothing to change"))
        XCTAssertTrue(reason(body: "{\"a\": }").contains("not valid JSON"))
        XCTAssertEqual(reason(body: "[]"), "")
        XCTAssertEqual(reason(delay: 1), "")
    }

    func testReplyStatusDefaultsTo200WithABodyAndIsAbsentForADelayOnly() throws {
        XCTAssertEqual(try rule("GET /a", status: nil, body: "[]").replyStatus, 200)
        XCTAssertNil(try rule("GET /a", status: nil, delay: 2).replyStatus)
    }

    func testTheLatestDeclarationWinsAndAUsedUpOneFallsThrough() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        let always = try rule("GET /a*", status: 404), once = try rule("GET /a", status: 500, times: 1)
        table.add(always, to: id)
        table.add(once, to: id)
        XCTAssertEqual(table.decide(device: phone, method: "GET", target: "/a"), .apply(once))
        XCTAssertEqual(table.decide(device: phone, method: "GET", target: "/a"), .apply(always))
        XCTAssertEqual(table.decide(device: phone, method: "GET", target: "/b"), .forward)
        XCTAssertEqual(table.report(id).entries.map(\.used), [1, 1])
    }

    func testAnotherDeviceIsNotAffected() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        table.add(try rule("GET /a"), to: id)
        XCTAssertEqual(table.decide(device: other, method: "GET", target: "/a"), .forward)
        XCTAssertEqual(table.report(id).entries.map(\.used), [0])
        XCTAssertEqual(table.report(id).seen, [], "別のデバイスのリクエストは報告に混ぜない")
    }

    func testClearedAndClosedDeclarationsStopButStayInTheReport() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        table.add(try rule("GET /a"), to: id)
        table.clear(id)
        XCTAssertEqual(table.decide(device: phone, method: "GET", target: "/a"), .forward)
        XCTAssertEqual(table.report(id).entries.count, 1)
        table.add(try rule("GET /a"), to: id)
        table.close(id)
        XCTAssertFalse(table.hasSessions)
        XCTAssertEqual(table.decide(device: phone, method: "GET", target: "/a"), .forward)
    }

    func testTheReportListsRequestsWithoutQueryValuesAndKeepsTheLatest() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        _ = table.decide(device: phone, method: "GET", target: "/a?token=secret&page=1")
        _ = table.decide(device: phone, method: "GET", target: "/a?token=other&page=2")
        XCTAssertEqual(table.report(id).seen, ["GET /a?token=…&page=…"])
        for index in 0..<StubTable.seenLimit { _ = table.decide(device: phone, method: "GET", target: "/\(index)") }
        XCTAssertEqual(table.report(id).seen.count, StubTable.seenLimit)
        XCTAssertEqual(table.report(id).seen.last, "GET /\(StubTable.seenLimit - 1)")
    }
}
