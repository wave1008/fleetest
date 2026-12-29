// InAppPageFocus.swift
// POST /pagefocus: Compose / Flutter / RNCWebView に載った WebView の欄は XCUITest の座標タップで押すので、押した欄へページの焦点が
// 移ったかをホストへ答える(ページに聞けるのはこのプロセスだけ)。覚える・確かめる JS は `/type`・`/clear` と同じ。
// 契約は BridgeOperations.swift の PageFocusRequest / PageFocusAnswer

import UIKit
import WebKit

extension FTInAppBridge {

    /// 点つきの要求で覚えさせた WebView(点なしの要求が聞く相手)
    private static weak var markedPage: WKWebView?

    func handlePageFocus(_ body: Data) throws -> InAppHTTPServer.Response {
        let req = try decode(PageFocusRequest.self, body)
        guard let x = req.x, let y = req.y else {
            guard let page = Self.markedPage else { return .json(PageFocusResponse(answer: .notMoved)) }
            return .json(PageFocusResponse(answer: pageFocusMoved(page) ? .moved : .notMoved))
        }
        let point = CGPoint(x: x, y: y)
        Self.markedPage = nil
        guard let page = mainSync({ Self.webView(at: point) }) else { return .json(PageFocusResponse(answer: .noPage)) }
        guard let marked = InAppWebViewDOM.markFocusTarget(webView: page, at: point) else {
            return .json(PageFocusResponse(answer: .noAnswer))
        }
        if marked { Self.markedPage = page }
        return .json(PageFocusResponse(answer: marked ? .marked : .noTarget))
    }

    /// 点の WebView。タッチを横取りする入れ物が当たり判定で答える構成(Flutter・Compose)では WebView は受けた view の祖先に居ないので、
    /// 同じ窓の中で点を含む、いちばん手前の WebView を使う。main で呼ぶ
    private static func webView(at point: CGPoint) -> WKWebView? {
        guard let (hit, window) = topmostHitView(at: point) else { return nil }
        var view: UIView? = hit
        while let current = view {
            if let web = current as? WKWebView { return web }
            view = current.superview
        }
        func frontmost(in view: UIView) -> WKWebView? {
            guard !view.isHidden, view.alpha > 0.01 else { return nil }
            if let web = view as? WKWebView {
                return web.bounds.contains(web.convert(window.convert(point, from: nil as UIWindow?), from: nil)) ? web : nil
            }
            for child in view.subviews.reversed() { if let web = frontmost(in: child) { return web } }
            return nil
        }
        return frontmost(in: window)
    }
}
