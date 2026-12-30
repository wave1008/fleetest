import Foundation
import FTCore

/// 送った後の最初のタッチの前に、対象がページの中で本当にその位置に居るかをページへ聞く(Chrome 等のブラウザだけ)。
/// Chrome の要素一覧は、ページの中の一覧を送った後の位置を 0.1〜0.3 秒遅れて出す。その間は同じ古い位置が続けて読めるので
/// 「止まった」と判定され、隣の行を押す(ブリッジの直前の読み直しも同じ要素一覧なので分からない)。
/// ページ自身の送りは対象にしない(錨にできる枠が無い)
enum AndroidPagePositionCheck {
    enum Verdict: Equatable { case agrees, stale, unknown }

    /// 名前が一致した要素の枠と、それを送る枠(どちらも端末の px の大きさ・ページの表示領域が原点)
    struct Match: Codable, Equatable {
        var target: [Double]
        var area: [Double]
        var targetRect: FTRect? { Self.rect(target) }
        var areaRect: FTRect? { Self.rect(area) }
        private static func rect(_ v: [Double]) -> FTRect? {
            v.count == 4 ? FTRect(x: v[0], y: v[1], width: v[2], height: v[3]) : nil
        }
    }

    /// 枠の照合の許容(px)。CSS px の丸めと要素一覧の丸めの和で、行の高さ(数十 px 以上)より十分小さい値
    static let tolerance: Double = 6
    /// 2回の聞き取りの間隔(秒)。60fps で3コマ = 動いていれば位置が変わる
    static let motionProbeSeconds: Double = 0.05
    /// 食い違いがこれより続いたら遅れではないとみなし、聞かなかったときと同じに撃つ(実測の遅れは 0.32 秒未満。
    /// 上限が無いと、名前の付き方が要素一覧と違うページや動き続ける一覧で、押せる物がずっと押せない)
    static let longestLag: Duration = .seconds(1)

    static func name(of element: ElementInfo) -> String? {
        [element.label, element.value, element.placeholder].compactMap { $0?.filter { !$0.isWhitespace } }.first { !$0.isEmpty }
    }

    /// 座標で撃つ手の相手 = 点を含む名前つきの一番小さい要素
    static func element(at x: Double, _ y: Double, in elements: [ElementInfo]) -> ElementInfo? {
        elements.filter { $0.frame.containsClosed(x: x, y: y) && name(of: $0) != nil }
            .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// 対象を中に持つ、送れる入れ物の枠(近い順)
    static func scrollAreas(around target: ElementInfo, in elements: [ElementInfo]) -> [FTRect] {
        elements.filter { area in
            area.scrollable == true && area.ref != target.ref
                && LocatorResolver.descendants(of: area, in: elements).contains { $0.ref == target.ref }
        }.map(\.frame).reversed()
    }

    /// `first` / `second` = 間を空けて2回聞いた答え。`frame` = 要素一覧の対象の枠・`areas` = 対象を送る枠(どちらも要素一覧の側)。
    /// 位置は枠からの相対で比べる(ツールバーの開閉で、ページと画面の原点のずれが変わるため)。
    /// 同じ名前が並ぶ一覧(行ごとの「追加」)では、ずれが行の間隔とちょうど同じ回を見分けられない(DR-403)
    static func verdict(frame: FTRect, pressX x: Double, _ y: Double, areas: [FTRect], first: [Match], second: [Match]) -> Verdict {
        var found: [(index: Int, page: FTRect, anchor: FTRect)] = []
        for (index, match) in second.enumerated() {
            guard let area = match.areaRect, let target = match.targetRect else { return .unknown }
            switch anchor(for: area, among: areas) {
            case .none: continue
            case .ambiguous: return .unknown
            case .at(let anchor):
                found.append((index, FTRect(x: target.x + anchor.x - area.x, y: target.y + anchor.y - area.y,
                                            width: target.width, height: target.height), anchor))
            }
        }
        guard let base = found.first, found.allSatisfy({ near($0.anchor, base.anchor) }) else { return .unknown }
        // 数が違えば中身が替わっただけかもしれないので、動いているとは言わない
        if first.count == second.count,
           found.contains(where: { entry in zip(first[entry.index].target, second[entry.index].target).contains { abs($0 - $1) > 2 } }) {
            return .stale
        }
        if found.contains(where: { near($0.page, frame) || near(clipped($0.page, to: $0.anchor), frame) }) { return .agrees }
        let holding = found.filter {
            x >= $0.page.x - tolerance && x <= $0.page.x + $0.page.width + tolerance
                && y >= $0.page.y - tolerance && y <= $0.page.y + $0.page.height + tolerance
        }
        if holding.isEmpty { return .stale }
        // 同じ部品の中と外(ボタンとその中の文字)は1つと数える
        let outermost = found.filter { one in !found.contains { $0.index != one.index && encloses($0, one) } }
        if outermost.count == 1 { return .agrees }
        // 押す点は同じ名前の別の行に当たる。大きさの合う物が別の位置に在れば遅れ・無ければ枠の取り方が違うだけかもしれない
        return found.contains { abs($0.page.width - frame.width) <= tolerance && abs($0.page.height - frame.height) <= tolerance } ? .stale : .unknown
    }

    private enum Anchor { case none, ambiguous, at(FTRect) }

    /// ページの枠に当たる要素一覧の枠。大きさがぴったり合う物を先に採り、無ければ下が切れた形(見えている部分だけの枠)。
    /// 上が切れた枠は左上がずれるので使わない。別の位置の2つに合えば決めない
    private static func anchor(for page: FTRect, among areas: [FTRect]) -> Anchor {
        let sameWidth = areas.filter { abs($0.width - page.width) <= tolerance }
        let exact = sameWidth.filter { abs($0.height - page.height) <= tolerance }
        let fits = !exact.isEmpty ? exact : page.y >= 0 ? sameWidth.filter { $0.height < page.height } : []
        guard let nearest = fits.first else { return .none }
        return fits.allSatisfy { abs($0.x - nearest.x) <= tolerance && abs($0.y - nearest.y) <= tolerance } ? .at(nearest) : .ambiguous
    }

    private static func near(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    /// 要素一覧の枠は、送る枠からはみ出した分が切れている
    private static func clipped(_ r: FTRect, to area: FTRect) -> FTRect {
        let x = max(r.x, area.x), y = max(r.y, area.y)
        return FTRect(x: x, y: y, width: max(0, min(r.x + r.width, area.x + area.width) - x),
                      height: max(0, min(r.y + r.height, area.y + area.height) - y))
    }

    /// 同じ枠どうしは先に書いた方(外側)だけを残す
    private static func encloses(_ outer: (index: Int, page: FTRect, anchor: FTRect), _ inner: (index: Int, page: FTRect, anchor: FTRect)) -> Bool {
        if near(outer.page, inner.page) { return outer.index < inner.index }
        return outer.page.x <= inner.page.x + tolerance && outer.page.y <= inner.page.y + tolerance
            && outer.page.x + outer.page.width >= inner.page.x + inner.page.width - tolerance
            && outer.page.y + outer.page.height >= inner.page.y + inner.page.height - tolerance
    }

    /// ページの答え。`cut` = 全部は見られなかった(対象が入っていないかもしれないので何も言わない)
    struct Reply: Codable, Equatable {
        var cut: Bool
        var found: [Match]
    }

    /// `id` がページに1つだけならその要素、違えば `name`(空白を除いた名前)と一致する要素を、送れる枠の中から集める。
    /// 完全に一致する物が無いときだけ数字の違いを無視する(「3秒前」のように文字が動く行)。答えは JSON。裏のタブは "hidden"
    static func javaScript(name: String, id: String) -> String? {
        guard let data = try? JSONEncoder().encode([name, id]), let list = String(data: data, encoding: .utf8) else { return nil }
        return """
        (function(){
          if (document.visibilityState === "hidden") return "hidden";
          var asked = \(list), wanted = asked[0], root = document.scrollingElement || document.documentElement;
          var zoom = (window.devicePixelRatio || 1) * ((window.visualViewport && window.visualViewport.scale) || 1);
          function squeeze(s){ return (s || "").replace(/\\s+/g, ""); }
          function loose(s){ return s.replace(/\\d+/g, "0"); }
          function scrolls(e){
            if (e === root || e === document.documentElement || e === document.body) return false;
            var s = window.getComputedStyle(e);
            return (/^(auto|scroll|overlay)$/.test(s.overflowY) && e.scrollHeight - e.clientHeight > 4)
                || (/^(auto|scroll|overlay)$/.test(s.overflowX) && e.scrollWidth - e.clientWidth > 4);
          }
          function rect(e){
            var r = e.getBoundingClientRect();
            return [r.left * zoom, r.top * zoom, r.width * zoom, r.height * zoom];
          }
          function put(e, into){
            var area = e.parentElement;
            while (area && !scrolls(area)) area = area.parentElement;
            var target = rect(e);
            if (area && target[2] >= 1 && target[3] >= 1) into.push({ target: target, area: rect(area) });
          }
          var all = Array.prototype.slice.call(document.querySelectorAll("*")), exact = [], near = [];
          var own = asked[1] ? all.filter(function(e){ return e.id === asked[1]; }) : [];
          if (own.length === 1) { put(own[0], exact); return JSON.stringify({ cut: false, found: exact }); }
          if (!wanted) return JSON.stringify({ cut: false, found: [] });
          all.slice(0, 2000).forEach(function(e){
            var names = [e.getAttribute("aria-label"), e.getAttribute("alt"), e.getAttribute("title"), e.getAttribute("placeholder"),
                         typeof e.value === "string" ? e.value : "", e.labels && e.labels[0] ? e.labels[0].textContent : "", e.textContent].map(squeeze);
            if (names.indexOf(wanted) >= 0) { put(e, exact); }
            else if (names.map(loose).indexOf(loose(wanted)) >= 0) { put(e, near); }
          });
          var found = exact.length ? exact : near;
          return JSON.stringify({ cut: all.length > 2000 || found.length > 200, found: found.slice(0, 200) });
        })()
        """
    }

    /// 読めない答え・全部は見られなかった答えは nil
    static func matches(_ reply: String) -> [Match]? {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: Data(reply.utf8)), !reply.cut else { return nil }
        return reply.found
    }
}

extension AndroidWebViewDOM {
    /// 前面のタブへ間を空けて2回聞く。nil = 聞けない
    static func pagePositions(of name: String, id: String, serial: String, packageID: String, route: Route, urlBarValue: String?,
                              adb: (_ args: [String]) throws -> String)
        async -> (first: [AndroidPagePositionCheck.Match], second: [AndroidPagePositionCheck.Match])? {
        guard case .browser = route, let javaScript = AndroidPagePositionCheck.javaScript(name: name, id: id) else { return nil }
        return await withRankedTabs(serial: serial, packageID: packageID, route: route, webViewLabel: nil, urlBarValue: urlBarValue, adb: adb) { tabs in
            for tab in tabs {
                guard await evaluate(webSocket: tab, javaScript: livenessJavaScript, timeout: livenessTimeout) != nil,
                      let reply = await evaluate(webSocket: tab, javaScript: javaScript), reply != "hidden" else { continue }
                guard let first = AndroidPagePositionCheck.matches(reply) else { return nil }
                if first.isEmpty { return (first, first) }
                try? await Task.sleep(for: .seconds(AndroidPagePositionCheck.motionProbeSeconds))
                guard let again = await evaluate(webSocket: tab, javaScript: javaScript),
                      let second = AndroidPagePositionCheck.matches(again) else { return nil }
                return (first, second)
            }
            return nil
        }
    }
}

extension AndroidDriver {
    /// ページを動かしうる手の始まりに呼ぶ
    func notePageMayMove() {
        guard lastTreeHasWebView else { return }
        pagePositionUnconfirmed = true
        pagePositionDisputedSince = nil
        // 送る前の一覧と比べると必ず食い違う。送った後に読んでいない座標の手は、利用者が指した点をそのまま撃つ
        forgetPageElements()
    }

    /// ref 付きの入力・消去が送る「欄を押すタップ」の前の確かめ。戻り値 = 撃つ ref。断りの後に撃ち直すのはステップ実行器だけなので、
    /// それ以外の呼び手(MCP の ft_type 等)の回はここで撮り直し、同じ欄と言える物の ref へ移す。
    /// 通った後は聞かない(消した後の入力で断ると、消すところからやり直しになる)
    func confirmedFieldRef(_ ref: Int?) async throws -> Int? {
        guard var current = ref, pagePositionUnconfirmed else { return ref }
        while let target = lastPageElements.first(where: { $0.ref == current }), let center = refCenters[current] {
            do {
                try await refuseIfThePageMovedTheTarget(target, x: center.x, y: center.y)
                break
            } catch DriverError.staleRef(let detail) where RefExpectationScope.expected == nil {
                _ = try await snapshot(bypassingCache: true)
                guard let again = ElementCorrespondence.sameElementMoved(target, in: lastPageElements) else {
                    throw DriverError.staleRef(detail: detail)
                }
                current = again.ref
            }
        }
        pagePositionUnconfirmed = false
        return current
    }

    /// 送った後の最初のタッチだけ、撃つ前にページへ位置を聞く。食い違えば**何も送らずに** staleRef = 実行器が撮り直して引き直す。
    /// 聞けない・言い切れない回は従来どおり撃つ
    func refuseIfThePageMovedTheTarget(_ target: ElementInfo?, x: Double, y: Double) async throws {
        guard pagePositionUnconfirmed, let target else { return }
        let name = AndroidPagePositionCheck.name(of: target) ?? "", id = target.identifier ?? ""
        guard !name.isEmpty || !id.isEmpty else { return }
        let areas = AndroidPagePositionCheck.scrollAreas(around: target, in: lastPageElements)
        guard !areas.isEmpty, let package = lastTreeForegroundPackage ?? currentPackage,
              let route = AndroidWebViewDOM.edgeJumpRoute(package: package, path: nil, webViewFrame: nil,
                                                          browserDOMEnabled: AndroidWebViewDOM.isBrowserDOMEnabled,
                                                          appWebViewDOMEnabled: false) else { return }
        let asked = await AndroidWebViewDOM.pagePositions(of: name, id: id, serial: serial ?? "", packageID: package, route: route,
                                                          urlBarValue: lastURLBarValue, adb: { try self.adbForDOM($0) })
        let verdict = asked.map {
            AndroidPagePositionCheck.verdict(frame: target.frame, pressX: x, y, areas: areas, first: $0.first, second: $0.second)
        } ?? .unknown
        let now = ContinuousClock.now
        let since = pagePositionDisputedSince ?? now
        guard verdict == .stale, now - since < AndroidPagePositionCheck.longestLag else {
            pagePositionUnconfirmed = false
            pagePositionDisputedSince = nil
            return
        }
        pagePositionDisputedSince = since
        nextSnapshotBypassesCache = true
        throw DriverError.staleRef(detail: "the page has the target at a different position than the accessibility tree "
            + "(it was just scrolled and may still be moving); nothing was sent")
    }
}
