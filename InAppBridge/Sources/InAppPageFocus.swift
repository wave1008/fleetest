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
            let moved = pageFocusMoved(page)
            if moved, req.cursorToEnd == true { InAppWebViewDOM.moveCursorToEnd(webView: page) }
            return .json(PageFocusResponse(answer: moved ? .moved : .notMoved))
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

    /// 今の受け口が Web のときの、その WebView。main から呼ばない
    func focusedPage() -> WKWebView? {
        mainSync {
            guard let receiver = FTCurrentTextReceiver() as? UIView,
                  let content = NSClassFromString("WKContentView"), receiver.isKind(of: content) else { return nil }
            var view: UIView? = receiver
            while let current = view, !(current is WKWebView) { view = current.superview }
            return view as? WKWebView
        }
    }

    /// 本文の残りのうち、次に挿入する分。Web の1行の欄だけ分けうる(理由は `WebViewDOM.typingRoomJavaScript`)。page = nil は分けない。
    /// main から呼ばない。nil = 続きを入れる欄が無い(焦点が戻らなかった。`starts` では返さない)
    func nextPiece(of rest: String, on page: WKWebView?, starts: Bool) -> String? {
        // 続きは1文字でも聞く(焦点が次の欄へ移っているか)。待つのはページのタイマー1周だけで、いまの欄が満杯か焦点が無いときだけ
        // 焦点が移るのを上限まで待つ(どちらも入れた文字は捨てられる)。上限の無い欄では待たない = 遅れて移るページは見分けられない
        guard let page, !starts || rest.count > 1 else { return rest }
        let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
        var room = InAppWebViewDOM.typingRoom(webView: page, starts: starts)
        while room == WebViewDOM.fullRoom || room == WebViewDOM.noFocusRoom, Date() < deadline {
            Thread.sleep(forTimeInterval: FocusWait.pollSeconds)
            room = InAppWebViewDOM.typingRoom(webView: page, starts: starts)
        }
        return WebViewDOM.nextPiece(of: rest, room: room)
    }

    /// 改行キーを送る相手の Web のページ。`isReadable` = ページがキーをどう扱ったかを後で聞ける
    struct ReturnWatch {
        let page: WKWebView
        let isReadable: Bool
    }

    /// 改行キーを送る前に呼ぶ(nil = Web の欄でない)
    func watchReturn() -> ReturnWatch? {
        focusedPage().map { ReturnWatch(page: $0, isReadable: InAppWebViewDOM.watchReturn(webView: $0)) }
    }

    /// 改行キーを送った後に呼ぶ。キーのイベントだけではページの複数行の欄に改行が入らない(本物のキーボードは、ページが断らなかったキーの後に
    /// 自分で改行を挿入する)ので、**ページが断らず、まだ書かれてもいないと答えたときだけ** `insertLine` で1回入れる = キー・改行とも二重にしない。
    /// 戻り値は確かめられなかった注記
    /// (`isReadable` の相手には、キーを送った呼び手は**整定を待たずに**呼ぶ = 本物のキーボードはすぐ改行を挿入し、Enter を断らずに
    /// 改行を約 200ms 待って自分で段落を足す編集器がある。整定は `settle` / `insertLine` が待つ)
    func finishReturn(_ watch: ReturnWatch?, settle: () throws -> Void, insertLine: () throws -> Void) throws -> String? {
        guard let watch else { return nil }
        guard watch.isReadable else { return Self.returnUncheckedNote }
        defer { InAppWebViewDOM.stopWatchingReturn(webView: watch.page) }
        let handled = returnOutcome(watch.page, waitingWhile: "waiting", every: Self.returnPollSeconds)
        guard handled == "line" else {
            try settle()
            return Self.returnNote(handled)
        }
        try insertLine()
        let written = returnOutcome(watch.page, waitingWhile: "line", every: FocusWait.pollSeconds)
        guard written != "line" else {
            throw InAppError(422, "the Return key reached the page, but no line break went into the multi-line field; not pressed again"
                + " so the page does not receive it twice")
        }
        return Self.returnNote(written)
    }

    /// 改行を入れる前にキーの扱いを聞き直す間隔(秒)。編集器が改行を待つ約 200ms に対して十分短く取る
    private static let returnPollSeconds = 0.02

    private func returnOutcome(_ page: WKWebView, waitingWhile pending: String, every interval: Double) -> String? {
        let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
        while true {
            let answer = InAppWebViewDOM.returnOutcome(webView: page, by: deadline)
            guard answer == pending, Date() < deadline else { return answer }
            Thread.sleep(forTimeInterval: interval)
        }
    }

    private static func returnNote(_ outcome: String?) -> String? {
        switch outcome {
        case "done", "gone": return nil
        case "changed":
            return "the web page changed the field's content itself after the Return key, so no line break was added to it"
        default: return returnUncheckedNote
        }
    }

    private static let returnUncheckedNote = "the Return key was sent to the web page, but the page could not tell how it was handled,"
        + " so whether a line break went into a multi-line field was not checked"

    /// これから消す欄の中身と受け口の枠(`OKResponse.clearedField`)。main で、消す直前に呼ぶ
    static func clearedFieldReport() -> ClearedFieldReport? {
        guard let text = FTFocusedInputText(), let view = FTCurrentTextReceiver() as? UIView else { return nil }
        let r = InAppSnapshot.screenRect(view)
        // 非有限の枠は JSON にできず応答ごと失う
        guard [r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite) else { return nil }
        return ClearedFieldReport(text: text, frame: FTRect(x: r.minX, y: r.minY, width: r.width, height: r.height))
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
