// WKWebView の中身を DOM から直接読むための、プラットフォーム非依存な部品。
// 実行(evaluateJavaScript)は InAppBridge/Sources/InAppWebViewDOM.swift が行い、
// ここには**デバイス無しで固められるロジックだけ**を置く(JS ソース・JSON 写像・座標変換)。
//
// このファイルは **InAppBridge/build.sh が dylib へ直接コンパイルする**(BridgeDTO.swift と同じ扱い)。
// UIKit / WebKit を import してはいけない(ホスト側 FTCore と共有するため)。
//
// なぜ DOM を読むのか: in-app ブリッジからは WKWebView の a11y ツリーが見えず(別プロセス提供)、
// WebView 画面ごと XCUITest へ委譲すると 1 手 378ms(in-app は 3ms)で約120倍の劣化になる。
// DOM を1往復で読めば in-app の速度のまま中身を扱える。

import Foundation

public enum WebViewDOM {

    /// 1往復で DOM を走査して JSON 文字列を返す JS。
    /// **隔離ワールドで評価するのは in-app だけ**(WKContentWorld.defaultClient)。**Android(CDP)と Safari
    /// (WebKit の inspector)はページの main world** —— Safari のプロトコルには隔離ワールドを作る命令が無く、
    /// Android の `Page.createIsolatedWorld` は呼ぶたびに新しい世界を作る(snapshot ごとに撃つとページに積み上がる)
    /// うえ、CDP は1往復ごとに接続を開き直すので文脈 ID を跨いで使えるか確かでない。`JSON.stringify` を書き換える
    /// ページでは decode に失敗して a11y のまま(黙って誤った木にはならない)。DOM のプロトタイプを書き換える
    /// ページでは座標が狂いうる(既知の制約)。
    ///
    /// 可視性の判定はここが本体。a11y ツリーは display:none / visibility:hidden / aria-hidden /
    /// 画面外 / 0px を勝手に落としてくれるが、DOM 走査は全部自分で判定する必要がある
    /// (手を抜くと画面に出ていない要素がセレクタに引っかかる)。
    public static let javaScript = """
    (function () {
      function emit(o) { return JSON.stringify(o); }
      try {
        var vv = window.visualViewport;
        // offset は getBoundingClientRect の原点(scrollX/Y)から見た可視ビューポートの左上 = 仕様の定義 page − scroll から導く。
        // vv.offsetTop を使わない: iOS の WebKit はキーボード表示中・ピンチ中に scroll と食い違う値を返す
        // (実測 iOS 27.2: scrollY=11・pageTop=10.66 なのに offsetTop=10.66 → 枠が 11pt 上へずれ、撃った点が入力補助バーに入った)。Chrome は同値
        var viewport = {
          offsetLeft: vv ? vv.pageLeft - window.scrollX : 0,
          offsetTop: vv ? vv.pageTop - window.scrollY : 0,
          scale: vv ? vv.scale : 1,
          width: vv ? vv.width : window.innerWidth,
          height: vv ? vv.height : window.innerHeight,
          pageLeft: vv ? vv.pageLeft : window.scrollX,
          pageTop: vv ? vv.pageTop : window.scrollY
        };
        // getBoundingClientRect はレイアウトビューポート基準。ピンチズーム中の可視範囲は
        // [offsetLeft, offsetLeft+width] × [offsetTop, offsetTop+height](width/height だけと比べると範囲がずれる)
        var visRight = viewport.offsetLeft + viewport.width;
        var visBottom = viewport.offsetTop + viewport.height;
        var state = document ? document.readyState : "none";
        if (!document || !document.body) {
          return emit({ readyState: state, viewport: viewport, crossOriginFrames: 0, nodes: [] });
        }

        // クロスオリジン iframe は main frame の JS から読めない。**黙って0件にしない**ため数える
        var crossOriginFrames = 0;
        var frames = document.querySelectorAll("iframe,frame");
        for (var i = 0; i < frames.length; i++) {
          try { if (!frames[i].contentDocument) crossOriginFrames++; } catch (e) { crossOriginFrames++; }
        }

        function roleOf(el) {
          var explicit = (el.getAttribute("role") || "").toLowerCase();
          if (explicit === "link") return "link";
          if (explicit === "button") return "button";
          if (explicit === "checkbox" || explicit === "radio") return "checkBox";
          if (explicit === "switch") return "switch";
          if (explicit === "img" || explicit === "image") return "image";
          if (explicit === "textbox") return "textField";
          var tag = el.tagName.toLowerCase();
          if (tag === "a") return el.hasAttribute("href") ? "link" : "";
          if (tag === "button") return "button";
          if (tag === "select") return "picker";
          if (tag === "textarea") return "textView";
          if (tag === "img") return "image";
          if (tag === "input") {
            var t = (el.getAttribute("type") || "text").toLowerCase();
            if (t === "password") return "secureTextField";
            if (t === "button" || t === "submit" || t === "reset" || t === "image") return "button";
            if (t === "checkbox" || t === "radio") return "checkBox";
            if (t === "range") return "slider";
            if (t === "hidden") return "skip";
            return "textField";
          }
          return "";
        }

        function ownText(el) {
          // 子に要素を持たない = テキストの葉。a11y ツリーの staticText と同じ粒度にする
          if (el.children.length > 0) return "";
          var t = (el.textContent || "").replace(/\\s+/g, " ").trim();
          return t;
        }

        function labelOf(el, role) {
          var aria = el.getAttribute("aria-label");
          if (aria && aria.trim()) return aria.trim();
          if (role === "image") {
            var alt = el.getAttribute("alt");
            if (alt && alt.trim()) return alt.trim();
            // **alt が無い画像は src のファイル名を名前にする**。
            // Chromium の a11y はそうしており(`logo_small.svg` → `logo_small`)、
            // 揃えないと**ブラウザで a11y を DOM に置き換えた瞬間に名前が消える**
            var src = el.getAttribute("src") || "";
            var base = src.split("?")[0].split("#")[0].split("/").pop() || "";
            base = base.replace(/\\.[A-Za-z0-9]+$/, "");
            if (base) return base;
          }
          var t = (el.textContent || "").replace(/\\s+/g, " ").trim();
          // 容器の全文が入り込まないよう、葉かボタン/リンクのときだけテキストを label にする
          if (el.children.length === 0 || role === "button" || role === "link") return t;
          return "";
        }

        var styles = new Map();
        function css(el) {
          var known = styles.get(el);
          if (!known) { known = window.getComputedStyle(el); styles.set(el, known); }
          return known;
        }
        function squash(text) { return (text || "").replace(/\\s+/g, " ").trim(); }
        function isHidden(el) {
          var s = css(el);
          return s.display === "none" || s.visibility === "hidden" || s.visibility === "collapse"
            || el.getAttribute("aria-hidden") === "true" || el.hasAttribute("hidden");
        }
        function tagOf(el) { return el.tagName.toLowerCase(); }
        function isWritten(node) { return node.nodeType === 3 && squash(node.data) !== ""; }
        function hasBareText(el) { return Array.prototype.some.call(el.childNodes, isWritten); }
        // 押せる印。`cursor: pointer` は子へ受け継がれるので、その要素で初めて付いた所だけを数える
        function isPressable(el) {
          return el !== document.body && css(el).cursor === "pointer"
            && !!el.parentElement && css(el.parentElement).cursor !== "pointer";
        }
        function isBoxed(el) {
          var s = css(el), color = s.backgroundColor || "transparent";
          if (color !== "transparent" && !/, 0\\)$/.test(color)) return true;
          if (s.backgroundImage && s.backgroundImage !== "none") return true;
          return ["Top", "Right", "Bottom", "Left"].every(function(side) { return parseFloat(s["border" + side + "Width"]) > 0; });
        }
        function isInlineBox(el) {
          var d = css(el).display;
          return d === "inline" || d === "inline-block" || d === "contents";
        }
        // 塊の文字。隠した物・画像・入力部品の中身は含めない
        function writtenText(node) {
          if (node.nodeType === 3) return node.data;
          if (node.nodeType !== 1 || isHidden(node)) return "";
          if (tagOf(node) === "br") return " ";
          var role = roleOf(node);
          if (tagOf(node) === "svg" || (role !== "" && role !== "link")) return "";
          return Array.prototype.map.call(node.childNodes, writtenText).join("");
        }
        // 文の流れに入る要素か(行内の箱だけでできていて、リンクと画像のほかに部品を含まない)。
        // 50 = 1つの文に入る要素の数の足切り(超える物は文ではなく一覧。走査は要素ごとに部分木を舐める)
        function flows(el, budget) {
          if (++budget.count > 50) return false;
          if (isHidden(el) || tagOf(el) === "svg") return true;
          var role = roleOf(el);
          if ((role !== "" && role !== "link" && role !== "image") || !isInlineBox(el)) return false;
          return Array.prototype.every.call(el.children, function(kid) { return flows(kid, budget); });
        }
        function textRects(node) {
          var range = document.createRange();
          range.selectNodeContents(node);
          return Array.prototype.filter.call(range.getClientRects(), function(b) { return b.width > 0 && b.height > 0; });
        }
        // 直に文字を持たない塊を、文字を持つ要素の単位に分ける。文の流れでなければ null。
        // row = flex の横並び(子は display が block になるので、直下だけは表示の種類を問わない)
        function unitsOf(el, row) {
          var budget = { count: 0 }, found = { units: [], marked: false, link: false, image: false }, before = [], broken = false;
          function gather(parent, box, direct) {
            return Array.prototype.every.call(parent.childNodes, function(node) {
              if (node.nodeType === 3) { before.push(node); return true; }
              if (node.nodeType !== 1 || isHidden(node)) return true;
              if (tagOf(node) === "br") { broken = true; return true; }
              if (tagOf(node) === "svg") { found.image = true; return true; }
              if (++budget.count > 50) return false;
              var role = roleOf(node);
              if (role === "image") { found.image = true; return true; }
              if (role === "link") found.link = true; else if (role !== "") return false;
              if (!(direct && row) && !isInlineBox(node)) return false;
              if (node.id || isPressable(node)) found.marked = true;
              var own = isBoxed(node) ? node : box;
              if (node.children.length > 0 && !hasBareText(node)) return gather(node, own, false);
              if (squash(node.textContent) === "") return true;
              var fine = Array.prototype.every.call(node.children, function(kid) { return flows(kid, budget); });
              if (!fine) return false;
              if (node.children.length > 0 && holdsPart(node)) found.marked = true;
              found.units.push({ el: node, box: own, spaces: before, broken: broken });
              before = []; broken = false;
              return true;
            });
          }
          return gather(el, null, true) ? found : null;
        }
        // 文の中に、別に指せるようにする部品(リンク・押せる印・id)があるか
        function isPart(el) { return !isHidden(el) && tagOf(el) !== "svg" && (roleOf(el) !== "" || !!el.id || isPressable(el)); }
        function holdsPart(el) {
          return Array.prototype.some.call(el.children, function(kid) { return isPart(kid) || (!isHidden(kid) && holdsPart(kid)); });
        }
        // 見た目で分かれた部品か。文字のスタイルが違う・囲みが違う・改行・語の間の空白より広く空いている。
        // 0.25em = 欧文の空白1つ分の幅。文の空白そのものは引いてから比べるので、文の途中では 0 になる
        function looksApart(el, found, row) {
          if (found.marked || found.link) return true;
          return found.units.some(function(b, i) {
            if (i === 0) return false;
            var a = found.units[i - 1], sa = css(a.el), sb = css(b.el);
            if (b.broken || a.box !== b.box) return true;
            if (["fontSize", "fontWeight", "fontStyle", "fontFamily", "color"].some(function(k) { return sa[k] !== sb[k]; })) return true;
            var ra = textRects(a.el).pop(), rb = textRects(b.el)[0];
            if (!ra || !rb) return true;
            if (ra.top >= rb.bottom || rb.top >= ra.bottom) return row;   // 行内の文字の折り返しは分かれ目ではない
            // WebKit は word-spacing の分を空白の矩形に入れない(Chromium は入れる = 二重に引いても、分けない側へ寄るだけ)
            var stretch = parseFloat(css(el).wordSpacing) || 0;
            var space = b.spaces.reduce(function(sum, node) {
              return sum + textRects(node).reduce(function(w, r) { return w + r.width + stretch; }, 0);
            }, 0);
            return Math.max(rb.left - ra.right, ra.left - rb.right) - space >= parseFloat(sa.fontSize) * 0.25;
          });
        }

        // 中心点が別要素に取られている = 見えていない。祖先/子孫に当たるのは正常(重なりではない)。
        //
        // **撃つ点は「見えている部分」の中心**(素の中心ではない)。ページがスクロールして
        // 上端に半分だけ残った入力欄は、素の中心が viewport の外へ出る ——
        // 中心で判定すると**触れる要素が木から丸ごと落ちる**(a11y 経路は残すので、
        // 同じページで経路により見え方が割れる = この経路が守るべき不変条件が壊れる)。
        // **交差が空(完全に画面外)のための分岐は置かない** —— elementFromPoint は viewport の
        // 外の点に null を返す規定なので、寄せた点がそのまま false を導く。分岐を足すと
        // 呼び出し側の矩形ゲートに阻まれて**到達しない行**になり、変異で殺せない砦になる
        function hittable(el, rect) {
          var left = Math.max(rect.left, viewport.offsetLeft);
          var right = Math.min(rect.right, visRight);
          var top = Math.max(rect.top, viewport.offsetTop);
          var bottom = Math.min(rect.bottom, visBottom);
          var hit = document.elementFromPoint((left + right) / 2, (top + bottom) / 2);
          if (!hit) return false;
          return hit === el || el.contains(hit) || hit.contains(el);
        }
        function inView(r) {
          return r.width >= 2 && r.height >= 2 && r.bottom > viewport.offsetTop && r.right > viewport.offsetLeft
            && r.top < visBottom && r.left < visRight;
        }
        // 要素の枠。折り返した行内の要素は全体を囲む矩形の中心が隣の文字に落ちることがある。そのときは一番大きい行の枠にする
        // (撃つ点は枠の中心 = リンクを押したつもりで何も起きない)
        function frameOf(el) {
          var whole = el.getBoundingClientRect();
          if (css(el).display !== "inline" || !inView(whole)) return whole;
          var lines = Array.prototype.filter.call(el.getClientRects(), inView);
          if (lines.length < 2) return whole;
          var hit = document.elementFromPoint((whole.left + whole.right) / 2, (whole.top + whole.bottom) / 2);
          if (hit && el.contains(hit)) return whole;
          return lines.reduce(function(a, b) { return b.width * b.height > a.width * a.height ? b : a; });
        }

        // 枠は中央だけを小さなボタンが覆うことがあり、そこで落とすと残りの向きの申告が消える。5点のどれかで見えていればよい
        function frameShows(el, rect) {
          var left = Math.max(rect.left, viewport.offsetLeft), right = Math.min(rect.right, visRight);
          var top = Math.max(rect.top, viewport.offsetTop), bottom = Math.min(rect.bottom, visBottom);
          return [[.5, .5], [.25, .25], [.75, .25], [.25, .75], [.75, .75]].some(function(at) {
            var hit = document.elementFromPoint(left + (right - left) * at[0], top + (bottom - top) * at[1]);
            return !!hit && (hit === el || el.contains(hit));
          });
        }

        // まだ送れる向き(中身の動く向き。画面の軸)。2px 未満の余地は丸め(拡大率の端数)として数えない
        function directions(top, height, viewHeight, left, width, viewWidth, movesY, movesX) {
          var out = [];
          if (movesY && top >= 2) out.push("up");
          if (movesY && height - viewHeight - top >= 2) out.push("down");
          if (movesX && left >= 2) out.push("left");
          if (movesX && width - viewWidth - left >= 2) out.push("right");
          return out;
        }
        // 中身が逆向きに積まれる枠か(終わりの側が位置 0 で、始まりへ送ると負へ動く)。横書きは CSS の値だけで決まる。
        // 中身の矩形では見ない: 枠の外へ少し出る飾り・画面外に置いた文字・枠に重ねた入力欄で逆に読む
        function reversed(el, style, vertical, page) {
          var rtl = style.direction === "rtl";
          if (style.writingMode && style.writingMode !== "horizontal-tb") {
            // 位置が 0 でない回の矩形は、送った分だけ前へはみ出す = 向きの材料にならない
            return Math.abs(vertical ? el.scrollTop : el.scrollLeft) < 2 && overflowsBefore(el, vertical, page);
          }
          if (page || !/flex$/.test(style.display)) return !vertical && rtl;   // 文書へ引き継がれるのは書字の向きだけ
          var column = /^column/.test(style.flexDirection);
          var back = column === vertical ? /reverse$/.test(style.flexDirection) : style.flexWrap === "wrap-reverse";
          return vertical ? back : back !== rtl;
        }
        // 縦書きは組み合わせが多いので、位置 0 で中身がどちら側へはみ出しているかで見る
        function overflowsBefore(el, vertical, page) {
          var box = page ? { top: 0, left: 0, bottom: el.clientHeight, right: el.clientWidth } : el.getBoundingClientRect();
          var range = document.createRange();
          range.selectNodeContents(page ? document.body : el);
          var inner = range.getBoundingClientRect();
          return vertical ? box.top - inner.top > inner.bottom - box.bottom : box.left - inner.left > inner.right - box.right;
        }
        // 0 始まりへ直したスクロール位置
        function offsetFromStart(el, style, vertical, page) {
          var offset = vertical ? el.scrollTop : el.scrollLeft;
          var room = vertical ? el.scrollHeight - el.clientHeight : el.scrollWidth - el.clientWidth;
          if (room < 2) return offset;
          // 逆向きの枠の終わりは端数の丸めで 1 などの正の値にもなる
          return offset < 0 || reversed(el, style, vertical, page) ? offset + room : offset;
        }
        // 枠が裏返しに描かれているか。祖先の裏返しも重なる(下から積む一覧を scaleY(-1) で作る部品がある)。画面での向きが逆になる
        function mirrored(el, vertical) {
          var flipped = false;
          for (var p = el; p; p = p.assignedSlot || p.parentElement || (p.getRootNode && p.getRootNode().host)) {
            var n = (window.getComputedStyle(p).transform || "").replace(/^[^(]*\\(/, "").split(",").map(parseFloat);
            if ((n.length === 16 ? n[vertical ? 5 : 0] : n[vertical ? 3 : 0]) < 0) flipped = !flipped;
          }
          return flipped;
        }
        function fingerScrolls(overflow) { return overflow === "auto" || overflow === "scroll" || overflow === "overlay"; }
        // ページの内側の、指で送れる枠なら送れる向き(端に居れば片方だけ)。枠でなければ null
        var scrollers = [], areas = [];
        // 覆われる・画面の外などで載せない枠。中身はそこでも切られるので、枠の外へ流れた行を落とすのに使う
        var unseen = [];
        function isCutBy(r, node) {
          return node.x >= r.right || node.y >= r.bottom || node.x + node.width <= r.left || node.y + node.height <= r.top;
        }
        // body の overflow は、html が visible なら文書へ引き継がれる。そうでなければ body 自身が1つの枠
        function bodyScrollsItself() {
          var html = window.getComputedStyle(document.documentElement);
          return document.scrollingElement !== document.body && (html.overflowY !== "visible" || html.overflowX !== "visible");
        }
        function innerScroll(el, style) {
          if (el === document.documentElement || (el === document.body && !bodyScrollsItself()) || roleOf(el) !== "") return null;
          var y = fingerScrolls(style.overflowY) && el.scrollHeight - el.clientHeight >= 2;
          var x = fingerScrolls(style.overflowX) && el.scrollWidth - el.clientWidth >= 2;
          if (!y && !x) return null;
          var left = directions(offsetFromStart(el, style, true, false), el.scrollHeight, el.clientHeight,
                                offsetFromStart(el, style, false, false), el.scrollWidth, el.clientWidth, y, x);
          var swaps = {};
          if (mirrored(el, true)) { swaps.up = "down"; swaps.down = "up"; }
          if (mirrored(el, false)) { swaps.left = "right"; swaps.right = "left"; }
          return left.map(function(name) { return swaps[name] || name; });
        }
        // absolute / fixed の基準の箱になる祖先か(位置指定は absolute だけに効く)
        function bases(style, position) {
          function set(value) { return !!value && value !== "none"; }
          if (style.display === "contents") return false;
          if (position === "absolute" && !!style.position && style.position !== "static") return true;
          if (position === "absolute" && /(^|[\\s,])position/.test(style.willChange || "")) return true;
          if (set(style.filter) || set(style.backdropFilter) || /filter/.test(style.willChange || "")) return true;
          if (style.display === "inline") return false;   // 行内の箱に transform / contain は効かない
          if (style.transformStyle === "preserve-3d" || style.contentVisibility === "auto") return true;
          return set(style.transform) || set(style.translate) || set(style.rotate) || set(style.scale)
            || set(style.perspective)
            || /transform|translate|rotate|scale|perspective/.test(style.willChange || "")
            || /paint|layout|strict|content/.test(style.contain || "");
        }
        // 祖先の枠でも transform でも切られない層に出ているか(showModal・popover・全画面)。未対応の擬似クラスは例外になる
        function inTopLayer(el) {
          return [":modal", ":popover-open", ":fullscreen"].some(function(s) { try { return el.matches(s); } catch (e) { return false; } });
        }
        // node に、属する(一緒に送られ・切られる)いちばん内側の枠の番号 within を付ける。absolute / fixed は基準の箱に着くまでの枠に
        // 属さない。見えていない枠の外へ流れた物は null(載せない)。el 自身が枠なら、その文字は枠の中身で、id は文字の側だけに付ける(両方に付けると `#id` が文字の無い枠に当たる)
        function placed(node, el) {
          if (scrollers.length === 0 && unseen.length === 0) return node;
          var own = scrollers.indexOf(el);
          if (node.role !== "scroller" && own >= 0) {
            node.within = own;
            if (node.identifier) delete areas[own].identifier;
            return node;
          }
          if (inTopLayer(el)) return node;
          var out = window.getComputedStyle(el).position;
          for (var p = el.parentElement; p; p = p.parentElement) {
            var ps = window.getComputedStyle(p);
            if (out !== "absolute" && out !== "fixed") out = "";
            if (out && bases(ps, out)) out = "";
            var i = scrollers.indexOf(p);
            if (i >= 0 && !out) { node.within = i; break; }
            if (!out && unseen.indexOf(p) >= 0 && isCutBy(p.getBoundingClientRect(), node)) return null;
            if (inTopLayer(p)) break;
            if (!out) out = ps.position;
          }
          return node;
        }
        function underFinger(){
          var x = window.innerWidth / 2, y = window.innerHeight / 2, found = [], e = document.elementFromPoint(x, y);
          while (e && e.shadowRoot) { var i = e.shadowRoot.elementFromPoint(x, y); if (!i || i === e) break; e = i; }
          for (; e; e = e.assignedSlot || e.parentElement || (e.getRootNode && e.getRootNode().host)) found.push(e);
          return found;
        }
        function unreadable(e){
          if (/^I?FRAME$/.test(e.tagName)) return true;
          if (e.tagName.indexOf("-") < 0 || e.shadowRoot) return false;
          var r = document.createRange(); r.selectNodeContents(e);
          return !Array.prototype.some.call(r.getClientRects(), function(b){ return b.width * b.height > 0; });
        }
        function mainIsFrame(chain){
          var e = chain[0]; if (!e || !unreadable(e)) return false;
          var r = e.getBoundingClientRect(); return r.width * r.height >= window.innerWidth * window.innerHeight / 2;
        }
        function pageDirections() {
          var root = document.scrollingElement || document.documentElement;
          var html = window.getComputedStyle(document.documentElement), body = window.getComputedStyle(document.body);
          // 文書の overflow は html が visible なら body から引き継ぐ。hidden / clip は指で送れない
          function moves(h, b) { var v = h === "visible" ? b : h; return v !== "hidden" && v !== "clip"; }
          var own = directions(offsetFromStart(root, body, true, true), root.scrollHeight, root.clientHeight,
                            offsetFromStart(root, body, false, true), root.scrollWidth, root.clientWidth,
                            moves(html.overflowY, body.overflowY), moves(html.overflowX, body.overflowX));
          // 拡大中(とキーボードの表示中)は、指の払いがページより先に見えている窓を動かす
          // 中身が横へはみ出すページは、拡大しなくてもレイアウトの窓(innerWidth / innerHeight)が見えている窓より大きい
          own = own.concat(directions(viewport.offsetTop, Math.max(root.clientHeight, window.innerHeight || 0), viewport.height,
                                      viewport.offsetLeft, Math.max(root.clientWidth, window.innerWidth || 0), viewport.width, true, true));
          // 指の乗る所の、木に載らない枠の分も足す(ページだけが端でも、そこはまだ送れる)。本体が iframe なら中の残りを読めない = 端と言わない
          var chain = underFinger(), extra = [];
          if (mainIsFrame(chain)) {
            if (own.indexOf("up") >= 0 || own.indexOf("down") >= 0) extra = extra.concat(["up", "down"]);
            if (own.indexOf("left") >= 0 || own.indexOf("right") >= 0) extra = extra.concat(["left", "right"]);
          }
          chain.forEach(function(e) {
            if (e.getRootNode && e.getRootNode() !== document) extra = extra.concat(innerScroll(e, window.getComputedStyle(e)) || []);
          });
          return ["up", "down", "left", "right"].filter(function(d) { return own.indexOf(d) >= 0 || extra.indexOf(d) >= 0; });
        }

        var nodes = [];
        var MAX_NODES = 400;   // ホスト側の上限(120)より多めに採り、絞り込みはホストへ任せる
        var stopped = false;
        // 1件載せて番号を返す(載せなければ -1)。host = 全体・ボタン・リンクなど、この要素を中に含む載せた物の番号
        function add(node, rect, el, host) {
          if (nodes.length >= MAX_NODES) { stopped = true; return -1; }
          if (!inView(rect) || !hittable(el, rect)) return -1;
          node.x = rect.left; node.y = rect.top; node.width = rect.width; node.height = rect.height;
          if (!placed(node, el)) return -1;
          // 送れる枠を跨ぐ親子は作らない(木は枠ごとに並べる)
          if (host >= 0 && nodes[host].within === node.within) node.host = host;
          nodes.push(node);
          return nodes.length - 1;
        }
        // 押せて囲みがあり1行の文字は、見た目どおりボタンとして出す
        function textRole(el, single) {
          if (!single || !isPressable(el) || !isBoxed(el)) return "staticText";
          var rects = textRects(el);
          if (rects.length === 0) return "staticText";
          var top = Math.min.apply(null, rects.map(function(r) { return r.top; }));
          var bottom = Math.max.apply(null, rects.map(function(r) { return r.bottom; }));
          return bottom - top < 2 * Math.min.apply(null, rects.map(function(r) { return r.height; })) ? "button" : "staticText";
        }
        function addText(el, text, rect, host, whole, single) {
          var node = { role: whole ? textRole(el, single) : "staticText", label: text, enabled: true };
          if (whole && el.id) node.identifier = el.id;
          return add(node, rect, el, host);
        }
        function visitKids(el, host) { Array.prototype.forEach.call(el.children, function(kid) { visit(kid, host); }); }
        // 文の中の部品だけを載せる(文の途中の飾りは載せない)
        function visitParts(el, host) {
          if (isHidden(el) || tagOf(el) === "svg") return;
          if (isPart(el)) return visit(el, host);
          Array.prototype.forEach.call(el.children, function(kid) { visitParts(kid, host); });
        }
        // 役割の無い要素の文字を、見た目で1つに見えるまとまりごとに載せる。子まで済ませたら true。
        // 文(要素に包まれていない文字がある塊)は全体で1件+中の部品。包まれた文字だけの塊は、見た目で分かれていれば部品ごと、
        // 分かれていなければ全体で1件。Chromium の a11y も `<td><span>19</span> / <span>24</span></td>` を1件で出す
        function addWriting(el, host) {
          if (el.children.length === 0) {
            var leaf = squash(el.textContent);
            if (leaf !== "") addText(el, leaf, frameOf(el), host, true, true);
            return true;
          }
          if (hasBareText(el)) { addSentences(el, host); return true; }
          var row = /^(inline-)?flex$/.test(css(el).display);
          var found = unitsOf(el, row);
          if (!found || found.units.length === 0 || found.link) return false;
          var apart = looksApart(el, found, row), pressable = isPressable(el);
          var whole = pressable || (row ? !apart && found.units.length > 1 : !!el.id || (!apart && !found.image));
          if (!whole) return false;
          var at = addText(el, squash(writtenText(el)), frameOf(el), host, true, !apart);
          if (at < 0) return false;
          if (apart || (row && !pressable)) visitKids(el, at);
          else Array.prototype.forEach.call(el.children, function(kid) { visitParts(kid, at); });
          return true;
        }
        function addSentences(el, host) {
          var kids = Array.prototype.filter.call(el.childNodes, function(n) { return n.nodeType === 3 || (n.nodeType === 1 && !isHidden(n)); });
          var inFlow = kids.map(function(n) { return n.nodeType === 3 || flows(n, { count: 0 }); });
          var whole = inFlow.every(function(f) { return f; });
          var run = [];
          function flush() {
            var parts = run.filter(function(n) { return n.nodeType === 1; }), at = -1;
            if (run.some(isWritten)) {
              var linked = parts.some(function(n) { return roleOf(n) === "link" || holdsPart(n); });
              var rect;
              if (whole && !linked) rect = frameOf(el);
              else {
                var range = document.createRange();
                range.setStartBefore(run[0]); range.setEndAfter(run[run.length - 1]);
                rect = range.getBoundingClientRect();
              }
              at = addText(el, squash(run.map(writtenText).join("")), rect, host, whole, !linked);
            }
            parts.forEach(function(n) { if (at >= 0) visitParts(n, at); else visit(n, host); });
            run = [];
          }
          kids.forEach(function(n, i) {
            if (inFlow[i]) { run.push(n); return; }
            flush();
            visit(n, host);
          });
          flush();
        }
        function visit(el, host) {
          if (isHidden(el)) return;
          if (nodes.length >= MAX_NODES) { stopped = true; return; }
          var scroll = innerScroll(el, css(el));
          if (scroll) {
            var sr = el.getBoundingClientRect();
            var area = { role: "scroller", label: "", x: sr.left, y: sr.top, width: sr.width, height: sr.height,
                         enabled: true, scroll: scroll };
            if (el.id) area.identifier = el.id;
            if (inView(sr) && frameShows(el, sr) && placed(area, el)) {
              if (host >= 0 && nodes[host].within === area.within) area.host = host;
              nodes.push(area);
              scrollers.push(el);
              areas.push(area);
            } else unseen.push(el);
          }

          var role = roleOf(el);
          if (role === "") {
            if (!addWriting(el, host)) visitKids(el, host);
            return;
          }
          if (role !== "skip") {
            var text = ownText(el);
            var node = { role: role, label: labelOf(el, role), enabled: !el.disabled };
            // **DOM の id を `#id` として出す**。a11y 側(WebView 150)も
            // viewIdResourceName に同じものを出すので、経路が変わっても同じ書き方で指せる
            if (el.id) node.identifier = el.id;
            if (role === "textField" || role === "secureTextField" || role === "textView") {
              var ph = el.getAttribute("placeholder");
              if (ph) node.placeholder = ph;
              // パスワード欄は値を出さない(a11y 経路も伏せる。DOM 経路だけ平文で漏らさない)
              if (el.value && role !== "secureTextField") node.value = el.value;
              node.label = (el.getAttribute("aria-label") || "").trim();
            } else if (role === "checkBox" || role === "switch") {
              // 状態は value "1"/"0"/"2"(mixed)でも出す = WebKit の a11y(XCUITest)と同じ形。
              // checked は true のときだけ読まれる経路があるので、オフ/mixed は value が運ぶ。
              // ARIA の部品(div role=checkbox)は el.checked を持たない → aria-checked を読む
              var tagName = tagOf(el);
              var aria = (el.getAttribute("aria-checked") || "").toLowerCase();
              var mixed = tagName === "input" ? el.indeterminate === true : aria === "mixed";
              var on = tagName === "input" ? !!el.checked : aria === "true";
              node.checked = on && !mixed;
              node.value = mixed ? "2" : (on ? "1" : "0");
            }
            // 選ばれているタブ(`role="tab"` + `aria-selected="true"`)は checked で出す = WebKit の a11y(XCUITest)と同じ形
            // (Yahoo!ニュースのカテゴリのタブ: XCUITest は `button "主要" checked`、ここは checked 無しの button だった)
            if (role === "button" && (el.getAttribute("role") || "").toLowerCase() === "tab"
                && (el.getAttribute("aria-selected") || "").toLowerCase() === "true") {
              node.checked = true;
            }
            var frame = frameOf(el);
            var at = add(node, frame, el, host);
            if (at >= 0) {
              // リンクは a11y 経路が link + staticText の2要素で出す。ブリッジ間で見え方を
              // 変えないため同じ形にする(片方だけにすると `.staticText&&…` が ブリッジ依存になる)
              if (role === "link" && text !== "") add({ role: "staticText", label: text, enabled: true }, frame, el, at);
              host = at;
            }
          }
          visitKids(el, host);
        }
        visit(document.body, -1);

        // 上限で打ち切った = まだ歩いていない要素が残っている(黙ると切り詰めた木を「これが全部」と読まれる)
        return emit({ readyState: state, viewport: viewport,
                      crossOriginFrames: crossOriginFrames, truncated: stopped, pageScroll: pageDirections(), nodes: nodes });
      } catch (e) {
        return emit({ error: String(e) });
      }
    })()
    """

    /// JS の戻り値(JSON 文字列)をそのまま写した形。
    /// 読めた payload の取りこぼしの申告(クロスオリジン iframe・上限での打ち切り)。無ければ nil。
    /// **3経路(in-app の InAppWebViewDOM・Android の AndroidDriver・Safari の BridgeClient)が同じ文を出す** ——
    /// 経路ごとに書くと、同じページで iOS だけ申告し Android は黙る(実際にそうなっていた)
    public static func payloadNote(_ payload: Payload) -> String? {
        var parts: [String] = []
        if let count = payload.crossOriginFrames, count > 0 {
            parts.append("the contents of \(count) cross-origin iframe(s) are not readable (main frame only)")
        }
        if payload.truncated == true {
            parts.append("the page has more elements than the DOM read collects, so the rest are not listed")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    public struct Payload: Decodable, Sendable {
        public var readyState: String?
        public var viewport: Viewport?
        public var crossOriginFrames: Int?
        /// JS が `MAX_NODES` で走査を打ち切ったとき true(読み手は木を切り詰めたと名乗る = truncatedCount を立てる)
        public var truncated: Bool?
        public var nodes: [Node]?
        /// ページ自身がまだ送れる向き(up / down / left / right = 中身の動く向き)
        public var pageScroll: [String]?
        /// JS 側で例外になったときだけ入る(この場合は XCUITest 経路へ落とす)
        public var error: String?
    }

    /// ピンチズーム時の可視ビューポート。scale=1・offset=0 が既定(未ズーム)。
    public struct Viewport: Decodable, Sendable {
        public var offsetLeft: Double
        public var offsetTop: Double
        public var scale: Double
        public var width: Double
        public var height: Double
        /// 可視ビューポートの左上の文書座標(CSS px。`visualViewport.pageLeft/pageTop`)。`contentOrigin` の入力
        public var pageLeft: Double = 0
        public var pageTop: Double = 0
    }

    public struct Node: Decodable, Sendable {
        public var role: String
        /// DOM の `id`(**`#id` セレクタの供給源**)—— WebView 150 の a11y は既に DOM の id を
        /// `viewIdResourceName` に出しており、
        /// DOM 経路だけ出さないと**同じページで経路によってセレクタが変わる**
        public var identifier: String?
        public var label: String?
        public var value: String?
        public var placeholder: String?
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public var enabled: Bool?
        public var checked: Bool?
        /// role "scroller"(ページの内側の、指で送れる枠)だけが持つ、まだ送れる向き。`typeName` はこの role を落とす =
        /// 木へ載せるのは `WebViewDOM.elements(..., scrollAreas: true)` の呼び手(Android のブラウザ)だけ
        public var scroll: [String]?
        /// 属するいちばん内側の "scroller" の、"scroller" の中での番号(出てきた順・0 始まり)。無ければ枠の外
        public var within: Int?
        /// この要素を中に含む載せた要素(文の全体・ボタン・リンク)の、`nodes` の中での番号。必ず自分より前。無ければ nil
        public var host: Int?
    }

    public static func decode(_ json: String) throws -> Payload {
        try JSONDecoder().decode(Payload.self, from: Data(json.utf8))
    }

    /// CSS px(visual viewport 相対)→ WKWebView のローカル座標(pt)。
    /// **ズーム時は visualViewport の offset/scale を通す**(getBoundingClientRect は
    /// レイアウトビューポート基準なので、ピンチ中は素の値だと画面上の位置とずれる)。
    /// ここから先(ローカル → 画面)は UIView.convert が担う = 親のスケール/回転も含めて正しくなる。
    public static func localRect(_ node: Node, viewport: Viewport) -> FTRect {
        let scale = viewport.scale > 0 ? viewport.scale : 1
        return FTRect(x: (node.x - viewport.offsetLeft) * scale,
                      y: (node.y - viewport.offsetTop) * scale,
                      width: node.width * scale,
                      height: node.height * scale)
    }

    /// `localRect`(可視ビューポートの左上が原点)の原点が WKWebView のローカル座標のどこにあるか(pt)。
    /// **文書の点は scrollView の中身の座標で (page × zoom) にあり、表示はそこから contentOffset を引いた所**なので、
    /// 可視ビューポートの左上 = pageLeft/pageTop × zoom − contentOffset。WKWebView が上下の覆いの下まで広がり
    /// contentInset で中身を下げる形(Safari: 上 62pt・下 98pt)ではこれが inset ぶんになり、足さないと
    /// 木の枠も合成タップも覆いの高さだけ上へずれる(Safari のウェザーニュースで 62pt 上のヘッダを押し、リンクが遷移しなかった)。
    /// inset の無い WKWebView では 0。zoom は scrollView.zoomScale(中身の座標の倍率)を渡す
    public static func contentOrigin(viewport: Viewport, zoomScale: Double,
                                     contentOffsetX: Double, contentOffsetY: Double) -> (x: Double, y: Double) {
        let zoom = zoomScale > 0 ? zoomScale : 1
        return (viewport.pageLeft * zoom - contentOffsetX, viewport.pageTop * zoom - contentOffsetY)
    }

    /// **その WKWebView が interop 越しに埋め込まれているか**を祖先のクラス名から判定する。
    ///
    /// Compose / Flutter は WebView を interop(UIKitView / platform view)で載せ、合成タッチと
    /// `insertText` を横取りする。DOM は読めるのに**操作だけ届かない**状態になるため、
    /// そういう WebView では DOM 経路を使わず画面ごと XCUITest へ委譲する。
    ///
    /// **アプリ単位(bundle に Flutter.framework があるか等)で判定してはいけない**:
    /// UIKit アプリが Flutter add-to-app や CMP 画面を部分的に抱える構成では、アプリは uikit と
    /// 判定されるのに中の WebView は interop 配下になる(逆に、その1画面のために
    /// アプリ全体で DOM 経路を諦めることにもなる)。危険は WKWebView 単位で決まる。
    ///
    /// 目印は実測(iOS 27.0 シミュレータ)の祖先チェーンから採った:
    /// - Flutter: `FlutterTouchInterceptingView < ChildClippingView < FlutterView`
    /// - CMP: `ComposeApp…androidx.compose.ui.viewinterop.InteropWrappingView < … ComposeContainerView`
    ///   (先頭の `ComposeApp` は Kotlin フレームワーク名でプロジェクトごとに変わるため**使わない**)
    /// - SwiftUI ネイティブ: `_TtGC7SwiftUI21UIKitPlatformViewHost…`(どの目印にも当たらない)
    public static func isInteropHosted(ancestorClassNames: [String]) -> Bool {
        let markers = [
            "FlutterView",                  // Flutter(add-to-app 含む)
            "FlutterTouchInterceptingView", // platform view のタッチ横取り本体
            "androidx.compose.ui.",         // Compose Multiplatform の interop / コンテナ
            "RNCWebView",                   // react-native-webview(RNCWebViewImpl も contains で拾う。
                                            // 実測: DOM 読みは通るが合成タッチが Web 側の
                                            // ハンドラに届かず、リンクタップが無反応のまま成功に見える)
        ]
        return ancestorClassNames.contains { name in
            markers.contains { name.contains($0) }
        }
    }

    /// DOM のロール → 既存の型語彙(ブリッジが返す綴り。ホストが先頭小文字へ畳む)。
    /// 未知のロールは Other にせず落とす(容器を掴ませないため)。
    public static func typeName(role: String) -> String? {
        switch role {
        case "link": return "Link"
        case "button": return "Button"
        case "staticText": return "StaticText"
        case "textField": return "TextField"
        case "secureTextField": return "SecureTextField"
        case "textView": return "TextView"
        case "image": return "Image"
        case "checkBox": return "CheckBox"
        case "switch": return "Switch"
        case "picker": return "Picker"
        case "slider": return "Slider"
        default: return nil
        }
    }
}
