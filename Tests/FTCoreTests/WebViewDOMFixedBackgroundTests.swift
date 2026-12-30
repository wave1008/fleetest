// 送れる枠の中に書かれた position: fixed の物は、枠の中身より手前(固定の帯)にも奥(固定の背景の絵)にもなる。どちらかは本物の
// WebKit の当たりの重なりで決まり、ホストは奥の物だけを枠の前へ並べる(塗り順の無い要素は、木の並びの後ろ = 手前と読まれる)

import WebKit
import XCTest
@testable import FTCore

@MainActor
final class WebViewDOMFixedBackgroundTests: XCTestCase {
    private final class Loaded: NSObject, WKNavigationDelegate {
        var done: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
    }

    private func tree(_ body: String) async throws -> [ElementInfo] {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 800)), loaded = Loaded()
        web.navigationDelegate = loaded
        await withCheckedContinuation { next in
            loaded.done = { next.resume() }
            web.loadHTMLString("<!doctype html><meta charset=utf-8><style>body{margin:0;font:16px sans-serif}</style>" + body, baseURL: nil)
        }
        let raw = try await web.evaluateJavaScript(WebViewDOM.javaScript) as? String
        let payload = try WebViewDOM.decode(XCTUnwrap(raw))
        XCTAssertNil(payload.error)
        return WebViewDOM.elements(payload: payload, webViewFrame: FTRect(x: 0, y: 0, width: 402, height: 800), density: 1, startingRef: 1)
    }

    private func picture(_ style: String) -> String {
        "<img id=bg alt=背景 src='data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7'"
            + " style='position:fixed;left:0;top:0;width:402px;\(style)'>"
    }

    private func list(_ fixed: String, content: String) -> String {
        "<div id=area style='width:402px;height:600px;overflow-y:auto'>\(fixed)<div style='\(content)'>"
            + "<button id=go style='margin:100px 20px;width:200px;height:60px'>申し込む</button></div><div style='height:1500px'></div></div>"
    }

    nonisolated private func isInFront(_ a: String, of b: String, in tree: [ElementInfo]) throws -> Bool {
        PaintOrder.drawnAbove(try XCTUnwrap(tree.first { $0.identifier == a }, a), try XCTUnwrap(tree.first { $0.identifier == b }, b))
    }

    func testAFixedPictureUnderTheContentIsNotInFrontOfIt() async throws {
        for (style, content) in [("height:500px", "position:relative"), ("height:500px;z-index:-1", "")] {
            let read = try await tree(list(picture(style), content: content))
            XCTAssertEqual(read.compactMap(\.identifier), ["bg", "area", "go"], style)
            XCTAssertTrue(try isInFront("go", of: "bg", in: read), style)
            XCTAssertEqual(LocatorResolver.descendants(of: read[1], in: read).compactMap(\.identifier), ["go"])
        }
        // 入れ子の枠: いちばん外の枠の前へ出る
        let nested = try await tree("<div id=outer style='width:402px;height:700px;overflow-y:auto'>"
            + list(picture("height:500px"), content: "position:relative") + "<div style='height:900px'></div></div>")
        XCTAssertEqual(nested.compactMap(\.identifier), ["bg", "outer", "area", "go"])
    }

    /// 反例: 先に書いてあっても、中身の上に描かれている固定の帯・絵は手前のまま
    func testAFixedPartDrawnOverTheContentStaysInFront() async throws {
        let bar = "<div id=bar style='position:fixed;left:0;top:0;width:402px;height:120px;background:#fff'>固定の見出し</div>"
        for (fixed, name) in [(bar, "bar"), (picture("height:120px"), "bg")] {
            let read = try await tree(list(fixed, content: ""))
            XCTAssertEqual(read.compactMap(\.identifier), ["area", "go", name])
            XCTAssertTrue(try isInFront(name, of: "go", in: read), name)
        }
    }
}
