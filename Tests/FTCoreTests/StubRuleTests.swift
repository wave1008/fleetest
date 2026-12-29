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

    func testTheSamePathMatchesHoweverItIsPercentEncoded() throws {
        func matches(_ text: String, _ target: String) throws -> Bool { try endpoint(text).matches(method: "GET", target: target) }
        XCTAssertTrue(try matches("GET /検索*", "/%E6%A4%9C%E7%B4%A2/1?q=x"))
        XCTAssertTrue(try matches("GET /%e6%a4%9c%e7%b4%a2", "/%E6%A4%9C%E7%B4%A2"), "16進の大文字と小文字")
        XCTAssertTrue(try matches("GET /users/@me", "/users/%40me"))
        XCTAssertTrue(try matches("GET /users/%40me", "/users/@me"))
        XCTAssertTrue(try matches("GET /%7Ea", "/~a"))
        XCTAssertTrue(try matches("GET /検索", String(data: Data("/検索".utf8), encoding: .isoLatin1)!), "符号化せずに送られた UTF-8")
        XCTAssertTrue(try matches("GET /a?q=検索", "/a?q=%E6%A4%9C%E7%B4%A2"))
        XCTAssertTrue(try matches("GET /a?t=10:30", "/a?t=10%3A30"))
        XCTAssertTrue(try matches("GET /100%", "/100%25"))
        XCTAssertTrue(try endpoint("* /検索*").covers(endpoint("GET /%E6%A4%9C%E7%B4%A2/1")))

        XCTAssertFalse(try matches("GET /files/a/b", "/files/a%2Fb"), "%2F は区切りではない")
        XCTAssertFalse(try matches("GET /files/a?b", "/files/a%3Fb"))
        XCTAssertFalse(try matches("GET /a?q=1&r=2", "/a?q=1%26r=2"), "値の中の & は区切りではない")
        XCTAssertFalse(try matches("GET /a?q=1+2", "/a?q=1%2B2"), "+ は空白・%2B は + の文字")
        XCTAssertFalse(try matches("GET /検索", "/%E6%A4%9C"))
        XCTAssertFalse(try matches("GET /a%2541", "/aA"), "2回は解かない")
        XCTAssertEqual(try endpoint("GET /検索*").shownPath, "/検索*")
        XCTAssertEqual(try endpoint("GET /a%2Fb").shownPath, "/a%2Fb")
    }

    func testDeclarationsThatCannotWorkAreRefusedWithTheReason() {
        XCTAssertTrue(reason("/orders", status: 500).contains("<METHOD> <path>"))
        XCTAssertTrue(reason("GET http://10.0.2.2/orders", status: 500).contains("must start with \"/\""))
        XCTAssertTrue(reason("GET /a/*/b", status: 500).contains("only at the end"))
        XCTAssertTrue(reason("GET /a%*", status: 500).contains("unfinished % escape"))
        XCTAssertTrue(reason("GET /a%2*", status: 500).contains("unfinished % escape"))
        XCTAssertEqual(reason("GET /a%20*", status: 500), "")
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
        XCTAssertEqual(table.route(device: phone, method: "GET", target: "/a")?.rule, once)
        XCTAssertEqual(table.route(device: phone, method: "GET", target: "/a")?.rule, always)
        XCTAssertNil(table.route(device: phone, method: "GET", target: "/b")?.rule)
        XCTAssertEqual(table.report(id).entries.map(\.used), [1, 1])
    }

    func testAnotherDeviceIsNotAffected() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        table.add(try rule("GET /a"), to: id)
        XCTAssertNil(table.route(device: other, method: "GET", target: "/a"))
        XCTAssertEqual(table.report(id).entries.map(\.used), [0])
        XCTAssertEqual(table.report(id).seen, [], "別のデバイスのリクエストは報告に混ぜない")
    }

    func testClearedAndClosedDeclarationsStopButStayInTheReport() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        table.add(try rule("GET /a"), to: id)
        table.clear(id)
        XCTAssertNil(table.route(device: phone, method: "GET", target: "/a")?.rule)
        XCTAssertEqual(table.report(id).entries.count, 1)
        table.add(try rule("GET /a"), to: id)
        table.close(id)
        XCTAssertFalse(table.hasSessions)
        XCTAssertNil(table.route(device: phone, method: "GET", target: "/a")?.rule)
    }

    func testTheReportListsRequestsWithoutQueryValuesAndKeepsTheLatest() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        _ = table.route(device: phone, method: "GET", target: "/a?token=secret&page=1")
        _ = table.route(device: phone, method: "GET", target: "/a?token=other&page=2")
        XCTAssertEqual(table.report(id).seen, ["GET /a?token=…&page=…"])
        for index in 0..<StubTable.seenLimit { _ = table.route(device: phone, method: "GET", target: "/\(index)") }
        XCTAssertEqual(table.report(id).seen.count, StubTable.seenLimit)
        XCTAssertEqual(table.report(id).seen.last, "GET /\(StubTable.seenLimit - 1)")
    }

    // MARK: fake

    private func fake(_ paths: String..., name: String = "Shop", handler: Int = 1) throws -> StubFake {
        try StubFake.make(paths: paths, name: name, handler: handler).get()
    }

    func testAStubAnswersBeforeAFakeWhateverTheOrderAndClearingLeavesTheFake() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        let once = try rule("GET /cart", times: 1), always = try rule("GET /cart", status: 404), shop = try fake("/cart*")
        table.add(once, to: id)
        table.add(shop, to: id)
        table.add(always, to: id)
        XCTAssertEqual(table.route(device: phone, method: "GET", target: "/cart"), StubRoute(session: id, rule: always, fake: shop))
        table.clear(id)
        XCTAssertEqual(table.route(device: phone, method: "GET", target: "/cart"), StubRoute(session: id, rule: nil, fake: shop))
        XCTAssertNil(table.route(device: phone, method: "GET", target: "/products")?.fake)
        let report = table.report(id)
        XCTAssertEqual(report.fakes.map(\.replies), [1], "stub が応えた分は fake の回数に入れない")
        XCTAssertEqual(report.usage, StubUsage(stubs: 2, fakes: ["Shop"], stubReplies: 1, fakeReplies: 1, realReplies: 0))
    }

    func testAFakesPathsAreCheckedAtTheDeclaration() {
        func reason(_ paths: String...) -> String {
            guard case .failure(let error) = StubFake.make(paths: paths, name: "x", handler: 1) else { return "" }
            return error.message
        }
        XCTAssertTrue(reason().contains("at least one path"))
        XCTAssertTrue(reason("GET /cart").contains("without the method"))
        XCTAssertTrue(reason("/cart?x=1").contains("query"))
        XCTAssertTrue(reason("cart").contains("must start with"))
        XCTAssertEqual(reason("/cart*", "/orders"), "")
    }

    func testOverlapAndCoverOfPaths() throws {
        func overlaps(_ a: String, _ b: String) throws -> Bool {
            let (a, b) = (try endpoint("* " + a), try endpoint("* " + b))
            XCTAssertEqual(a.overlaps(b), b.overlaps(a))
            return a.overlaps(b)
        }
        XCTAssertTrue(try overlaps("/cart*", "/cart/items*"))
        XCTAssertTrue(try overlaps("/cart*", "/cart/1"))
        XCTAssertTrue(try overlaps("/cart", "/cart"))
        XCTAssertFalse(try overlaps("/cart", "/cart/1"))
        XCTAssertFalse(try overlaps("/cart*", "/orders*"))
        XCTAssertFalse(try overlaps("/cart/*", "/cart"))
        XCTAssertTrue(try endpoint("* /cart*").covers(endpoint("GET /cart/1*")))
        XCTAssertFalse(try endpoint("* /cart/*").covers(endpoint("GET /cart*")), "範囲より広いものは覆えない")
        XCTAssertFalse(try endpoint("* /cart").covers(endpoint("GET /cart*")))
    }

    func testDisconnectCannotBeCombinedWithAResponse() {
        func make(status: Int?, body: String?) -> Bool {
            if case .success = StubRule.make("GET /a", status: status, body: body, delaySeconds: 0, times: nil, disconnect: true) { return true }
            return false
        }
        XCTAssertTrue(make(status: nil, body: nil))
        XCTAssertFalse(make(status: 500, body: nil))
        XCTAssertFalse(make(status: nil, body: "x"))
    }

    func testRecordedRequestsAreFilteredAndBodiesOverTheTotalAreLeftOut() throws {
        var table = StubTable()
        let id = table.open(device: phone)
        func record(_ method: String, _ target: String, _ bytes: Int) {
            table.record(StubHTTPRequest(method: method, target: target, headers: [], body: Data(count: bytes)), in: id)
        }
        record("POST", "/orders", StubTable.recordedBytesLimit)
        record("GET", "/orders", 0)
        record("POST", "/orders?x=1", 1)
        let received = table.received(try endpoint("POST /orders"), in: id)
        XCTAssertEqual(received.map(\.target), ["/orders", "/orders?x=1"])
        XCTAssertEqual(received.map(\.bodyOmitted), [false, true])
        XCTAssertEqual(table.received(try endpoint("POST /orders"), in: table.open(device: phone)).count, 0, "別のシナリオの分は混ざらない")
    }
}
