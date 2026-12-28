// `WebViewDOM.pageOrigin` = WebView を外から読むときの、ページの左上の画面座標。外すと隣の部品を押す

import XCTest
@testable import FTCore

final class WebPageOriginTests: XCTestCase {

    private let webView = FTRect(x: 0, y: 100, width: 400, height: 700)

    private func payload(height: Double, _ nodes: [(String, Double)]) throws -> WebViewDOM.Payload {
        let list = nodes.map { #"{"role":"text","label":"\#($0.0)","x":20,"y":\#($0.1),"width":100,"height":20}"# }.joined(separator: ",")
        return try WebViewDOM.decode(#"{"readyState":"complete","viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":400,"height":\#(height),"pageLeft":0,"pageTop":0},"nodes":[\#(list)]}"#)
    }

    private func published(_ rows: [(String, Double)]) -> [ElementInfo] {
        rows.enumerated().map { ElementInfo(ref: $0 + 1, type: "staticText", identifier: nil, label: $1.0, value: nil, placeholder: nil,
                                            enabled: true, frame: FTRect(x: 20, y: $1.1, width: 100, height: 20), depth: 2) }
    }

    func testPageAsLargeAsTheWebViewStartsAtItsCorner() throws {
        let origin = WebViewDOM.pageOrigin(payload: try payload(height: 700.5, [("A", 10)]), webView: webView, published: published([("A", 500)]))
        XCTAssertEqual(origin?.y, 100)
        XCTAssertEqual(origin?.height, 700.5)
    }

    /// バーの下まで広がる WebView: 中身は 62pt 下から始まる。1件のずれ(枠の書き方の違い)には従わない
    func testShiftComesFromTextFoundInBoth() throws {
        let page = try payload(height: 600, [("A", 10), ("B", 60), ("C", 110), ("二つある", 160), ("二つある", 200)])
        let origin = WebViewDOM.pageOrigin(payload: page, webView: webView,
                                           published: published([("A", 172), ("B", 222), ("C", 290), ("二つある", 900)]))
        XCTAssertEqual(origin?.y, 162)
        XCTAssertEqual(origin?.x, 0)
    }

    func testGivesUpWhenTheTextsDisagreeOrAreTooFew() throws {
        let page = try payload(height: 600, [("A", 10), ("B", 60), ("C", 110)])
        XCTAssertNil(WebViewDOM.pageOrigin(payload: page, webView: webView, published: published([("A", 110), ("B", 180), ("C", 260)])))
        XCTAssertNil(WebViewDOM.pageOrigin(payload: page, webView: webView, published: published([("A", 172)])))
        XCTAssertNil(WebViewDOM.pageOrigin(payload: page, webView: webView, published: []))
    }
}
