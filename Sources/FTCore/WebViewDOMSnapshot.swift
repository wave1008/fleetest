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
      // 1つの窓の読み取り。引数の window / document は、同じサイトの iframe の中ではその窓の物になる
      // clip = 外側の窓で見えている範囲(中の窓の座標)。中身の高さまで伸ばした iframe は、窓の全体が見えているわけではない
      function read(window, document, clip) {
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
          pageTop: vv ? vv.pageTop : window.scrollY,
          // 拡大もキーボードも無いのに可視ビューポートがずれている = 固定・貼り付く要素の配置が、送る前の位置のまま(`fixedBehind` の doc)
          fixedBehind: !!vv && vv.scale === 1 && Math.abs(vv.width - window.innerWidth) <= 1 && Math.abs(vv.height - window.innerHeight) <= 1
            && Math.max(Math.abs(vv.offsetLeft), Math.abs(vv.offsetTop)) > 2
        };
        if (clip) { viewport.offsetLeft = clip.left; viewport.offsetTop = clip.top; viewport.width = clip.width; viewport.height = clip.height; }
        // getBoundingClientRect はレイアウトビューポート基準。ピンチズーム中の可視範囲は
        // [offsetLeft, offsetLeft+width] × [offsetTop, offsetTop+height](width/height だけと比べると範囲がずれる)
        var visRight = viewport.offsetLeft + viewport.width;
        var visBottom = viewport.offsetTop + viewport.height;
        var state = document ? document.readyState : "none";
        if (!document || !document.body) {
          return { readyState: state, viewport: viewport, crossOriginFrames: 0, closedParts: 0, unread: 0, nodes: [] };
        }

        // クロスオリジン iframe は main frame の JS から読めない。**黙って0件にしない**ため数える
        var crossOriginFrames = 0, closedParts = 0, unread = 0;
        var frames = document.querySelectorAll("iframe,frame");
        for (var i = 0; i < frames.length; i++) {
          var readable = false;
          try { readable = !!frames[i].contentDocument; } catch (e) {}
          // 描かれない物(計測用の 0×0・非表示・ページの左や上の外)は、読めなくても画面に欠けは無い
          var drawn = frames[i].getBoundingClientRect(), look = window.getComputedStyle(frames[i]);
          if (!readable && drawn.width >= 2 && drawn.height >= 2 && drawn.right + Math.max(0, window.scrollX) > 0 && drawn.bottom + Math.max(0, window.scrollY) > 0
            && look.visibility !== "hidden" && look.opacity !== "0") crossOriginFrames++;
        }

        var ARIA_ROLES = {
          link: "link", button: "button", tab: "button", menuitem: "button",
          checkbox: "checkBox", radio: "checkBox", menuitemcheckbox: "checkBox", menuitemradio: "checkBox", "switch": "switch",
          img: "image", image: "image", textbox: "textField", searchbox: "textField", spinbutton: "textField",
          slider: "slider", progressbar: "progress", meter: "progress"
        };
        // 属性で読む。`<form>` の el.id は、name="id" の欄を中に持つと文字でなくその欄を返す
        function idOf(el) { return el.getAttribute("id") || ""; }
        function ariaRole(el) { return (el.getAttribute("role") || "").toLowerCase(); }
        function roleOf(el) {
          var explicit = ariaRole(el), tag = tagOf(el);
          // 書式の付く欄は role="textbox" だけでも(aria-multiline が無くても)書式の付く欄。Android はこの型で打ち方を選ぶ
          if (explicit === "textbox" && (el.getAttribute("aria-multiline") === "true" || el.isContentEditable)) return "textView";
          // 本物の欄を包む枠に付いた役割は、入れ物として扱う(打つ相手は中の欄)
          if (/^(textbox|searchbox|spinbutton)$/.test(explicit) && el.querySelector("input:not([type=hidden]), textarea")) return "";
          if (ARIA_ROLES.hasOwnProperty(explicit)) return ARIA_ROLES[explicit];
          if (explicit === "combobox" && tag !== "input" && tag !== "select") return "button";
          if (tag === "a") return el.hasAttribute("href") ? "link" : "";
          if (tag === "button") return "button";
          if (tag === "summary") return el.parentElement && tagOf(el.parentElement) === "details" ? "button" : "";
          if (tag === "select") return "picker";
          if (tag === "label" && hiddenControl(el)) return "stand";
          if (tag === "textarea") return "textView";
          if (tag === "img") return "image";
          if (tag === "progress" || tag === "meter") return "progress";
          if (tag === "input") {
            var t = (el.getAttribute("type") || "text").toLowerCase();
            if (t === "password") return "secureTextField";
            if (["button", "submit", "reset", "image", "file", "color"].indexOf(t) >= 0) return "button";
            if (t === "checkbox" || t === "radio") return "checkBox";
            if (t === "range") return "slider";
            if (t === "hidden") return "skip";
            return "textField";
          }
          // 打てる枠。中の段落(同じく isContentEditable)は枠の一部
          if (el.isContentEditable && !(el.parentElement && el.parentElement.isContentEditable)) return "textView";
          return "";
        }

        // 名前。人が欄やボタンを呼ぶ名前 = 結び付けた文字 → 見えている文字 → 読み上げ専用の文字・絵の名前・title
        function labelOf(el, role) {
          var tied = squash((el.getAttribute("aria-labelledby") || "").split(/\\s+/).map(function(id) {
            var from = id ? el.getRootNode().getElementById(id) : null;
            return from && !isPutAway(from) ? squash(written(from)) || squash(from.textContent) : "";
          }).join(" ")) || squash(el.getAttribute("aria-label"));
          if (tied) return tied;
          if (role === "image") {
            if (el.hasAttribute("alt")) return squash(el.getAttribute("alt"));
            var drawn = svgName(el);
            if (drawn) return drawn;
            // **alt の無い画像は src のファイル名を名前にする**。
            // Chromium の a11y はそうしており(`logo_small.svg` → `logo_small`)、
            // 揃えないと**ブラウザで a11y を DOM に置き換えた瞬間に名前が消える**
            var src = el.getAttribute("src") || "";
            var base = src.split("?")[0].split("#")[0].split("/").pop() || "";
            return base.replace(/\\.[A-Za-z0-9]+$/, "") || squash(el.getAttribute("title"));
          }
          var tag = tagOf(el), type = (el.getAttribute("type") || "").toLowerCase();
          if (tag === "input" && /^(button|submit|reset)$/.test(type) && squash(el.value)) return squash(el.value);
          var label = Array.prototype.map.call(el.labels || [], function(l) {
            return isPutAway(l) ? "" : squash(written(l)) || squash(l.textContent);
          }).join(" ").trim();
          if (label) return label;
          if (tag === "input" && type === "image") return squash(el.getAttribute("alt"));
          var text = NAMED_BY_TEXT.indexOf(role) >= 0 ? squash(written(el)) || squash(el.textContent) || partName(el) : "";
          return text || squash(el.getAttribute("title"));
        }
        // 描かれている名前の文字が、送られた・覆われたせいで今は見えていないか。見えない文字を欄の名前に使うと、`名前:belowInput` の基準が
        // 欄そのものになり、次の欄へ打つ。読み上げ専用・透明な文字(元から描かれない名前)は使う
        function isPutAway(from) {
          if (isHidden(from) || isTiny(from) || isFaded(from, css(from))) return false;
          // 文字だけを見る。`<label>` が欄を包む作りでは、全体の枠に欄の枠も入り「まだ見えている」と読む
          var lines = [], walk = document.createTreeWalker(from, NodeFilter.SHOW_TEXT);
          while (walk.nextNode()) if (squash(walk.currentNode.data)) lines = lines.concat(textRects(walk.currentNode));
          return lines.length > 0 && !lines.some(function(l) {
            var seen = overlap(l, placed({}, from));
            return seen.width >= 2 && seen.height >= 2 && hittable(from, seen, false);
          });
        }
        var NAMED_BY_TEXT = ["button", "link", "checkBox", "switch"];
        function svgName(el) {
          var title = tagOf(el) === "svg" ? el.querySelector("title") : null;
          return squash(el.getAttribute("aria-label")) || (title ? squash(title.textContent) : "");
        }
        // 文字の無い部品の名前になる、中の絵の名前。ファイル名は使わない
        function partName(el) {
          var inside = el.querySelectorAll("img[alt], svg, [role=img][aria-label]");
          for (var i = 0; i < inside.length; i++) {
            var name = squash(inside[i].getAttribute("alt")) || svgName(inside[i]);
            if (name && !isHidden(inside[i])) return name;
          }
          return "";
        }
        // 見た目で分かる状態。押し込まれた・選ばれている・今いる所。付いていなければ undefined
        function markedOn(el) {
          var pressed = el.getAttribute("aria-pressed");
          if (pressed === "true" || pressed === "false") return pressed === "true";
          var current = el.getAttribute("aria-current");
          if (el.getAttribute("aria-selected") === "true" || (current && current !== "false")
              || (tagOf(el) === "option" && el.selected)) return true;
          return undefined;
        }
        function isEnabled(el) {
          return !el.disabled && !(el.matches && el.matches(":disabled")) && !(el.closest && el.closest('[aria-disabled="true"]'));
        }
        // 動かした割合(%)。言葉で言い直していればそれ
        function amountOf(el) {
          var said = squash(el.getAttribute("aria-valuetext"));
          if (said) return said;
          var aria = !/^(progress|meter)$/.test(tagOf(el));
          var now = aria ? el.getAttribute("aria-valuenow") : el.getAttribute("value");
          if (now === null || now === "") return "";
          var least = parseFloat(aria ? el.getAttribute("aria-valuemin") : el.min) || 0;
          var most = parseFloat(aria ? el.getAttribute("aria-valuemax") : el.max);
          if (isNaN(most)) most = aria ? 100 : 1;
          return most > least ? Math.round((parseFloat(now) - least) / (most - least) * 100) + "%" : "";
        }
        // 見た目の部品(label)が代わりに描かれている、隠したチェック・選択・ファイルの欄
        function hiddenControl(el) {
          var c = tagOf(el) === "label" ? el.control : null;
          if (!c || tagOf(c) !== "input" || !/^(checkbox|radio|file)$/.test(c.type)) return null;
          return isUndrawn(c) && standIn(c) === el ? c : null;
        }
        // 読み上げ専用にした input は 1〜2px 角で残る(iOS は 2px)。描かれた既定のチェックは 13px から = その半分より小さければ見えていない
        function isUndrawn(c) {
          var r = c.getBoundingClientRect();
          return isHidden(c) || r.width < 6 || r.height < 6 || (css(c).pointerEvents === "none" && isInFaded(c));
        }
        // 隠した欄の代わりに出す label。絵と文字で2つに分けたページでも、部品は1つだけ(残りは文字として出す)
        function standIn(c) {
          return Array.prototype.filter.call(c.labels || [], function(l) {
            var r = l.getBoundingClientRect();
            return !isHidden(l) && r.width >= 6 && r.height >= 6;
          })[0] || null;
        }

        var styles = new Map();
        function css(el) {
          var known = styles.get(el);
          if (!known) { known = window.getComputedStyle(el); styles.set(el, known); }
          return known;
        }
        function squash(text) { return String(text === null || text === undefined ? "" : text).replace(/\\s+/g, " ").trim(); }
        // 影の木・差し込み口・閉じた details を、描かれるとおりに辿る
        function up(e) { return e.assignedSlot || e.parentElement || (e.getRootNode && e.getRootNode().host) || null; }
        function nodesOf(el) {
          if (el.shadowRoot) return el.shadowRoot.childNodes;
          var tag = tagOf(el);
          if (/^(canvas|video|audio)$/.test(tag)) return [];   // 中身は、描けないブラウザのための代替の文
          if (tag === "slot" && el.assignedNodes) { var given = el.assignedNodes({ flatten: true }); if (given.length > 0) return given; }
          if (tag === "details" && !el.open) return Array.prototype.filter.call(el.children, function(k) { return tagOf(k) === "summary"; }).slice(0, 1);
          return css(el).contentVisibility === "hidden" ? [] : el.childNodes;
        }
        function kidsOf(el) { return Array.prototype.filter.call(nodesOf(el), function(n) { return n.nodeType === 1; }); }
        function holds(a, b) {
          if (a.contains(b)) return true;
          for (var e = b; e; e = up(e)) if (e === a) return true;
          return false;
        }
        function hitAt(x, y) {
          var e = document.elementFromPoint(x, y);
          while (e && e.shadowRoot) { var i = e.shadowRoot.elementFromPoint(x, y); if (!i || i === e) break; e = i; }
          return e;
        }
        // visibility だけで消えた要素か。中の要素は visible に戻して見せていることがある(開くメニューの定番)
        function isOnlyInvisible(el) {
          var s = css(el);
          return s.display !== "none" && s.visibility !== "visible" && el.getAttribute("aria-hidden") !== "true" && !el.hasAttribute("hidden") && !isFaded(el, s);
        }
        function isHidden(el) {
          var s = css(el);
          return s.display === "none" || s.visibility === "hidden" || s.visibility === "collapse"
            || el.getAttribute("aria-hidden") === "true" || el.hasAttribute("hidden") || isFaded(el, s);
        }
        // 透明で見えない物。透明な欄は、見た目の部品に重ねて実際に触らせる作りなので残す(指を通す枠の中の欄は、触れない = 閉じた小窓)
        var FIELDS = "input,select,textarea", faded = new Map();
        function isFaded(el, s) {
          return parseFloat(s.opacity) === 0 && !el.matches(FIELDS) && (s.pointerEvents === "none" || !el.querySelector(FIELDS));
        }
        // 自分か祖先が透明か
        function isInFaded(el) {
          if (!el) return false;
          if (!faded.has(el)) faded.set(el, parseFloat(css(el).opacity) === 0 || isInFaded(up(el)));
          return faded.get(el);
        }
        // 読み上げ専用の文字(1px に切った箱)
        function isTiny(el) {
          var s = css(el);
          return (s.position === "absolute" || s.position === "fixed") && (el.offsetWidth < 2 || el.offsetHeight < 2) && s.overflow !== "visible";
        }
        function tagOf(el) { return el.tagName.toLowerCase(); }
        function isWritten(node) { return node.nodeType === 3 && squash(node.data) !== ""; }
        function hasBareText(el) { return Array.prototype.some.call(nodesOf(el), isWritten); }
        // 押せる印。`cursor: pointer` は子へ受け継がれるので、その要素で初めて付いた所だけを数える
        function isPressable(el) {
          return el !== document.body && css(el).cursor === "pointer"
            && !!up(el) && css(up(el)).cursor !== "pointer";
        }
        function isBoxed(el, style) {
          var s = style || css(el), color = s.backgroundColor || "transparent";
          if (color !== "transparent" && !/, 0\\)$/.test(color)) return true;
          if (s.backgroundImage && s.backgroundImage !== "none") return true;
          return ["Top", "Right", "Bottom", "Left"].every(function(side) { return parseFloat(s["border" + side + "Width"]) > 0; });
        }
        function isInlineBox(el) {
          var d = css(el).display;
          return d === "inline" || d === "inline-block" || d === "contents" || d.indexOf("ruby") === 0;
        }
        // CSS で足した文字(「必須」「¥」)。記号だけの物(区切りの / や箇条書きの点)は飾りなので読まない
        var added = new Map();
        function addedText(el, side) {
          var known = added.get(el) || {};
          if (known[side] === undefined) {
            var s = window.getComputedStyle(el, side), quoted = /^"((?:[^"\\\\]|\\\\.)*)"/.exec(s.content || "");
            // 透明・大きさ 0・潰した箱(触れたときだけ出す吹き出し)は見えていない
            var shown = s.display !== "none" && s.visibility !== "hidden" && parseFloat(s.opacity) !== 0 && parseFloat(s.fontSize) !== 0 && !/^matrix\\(0, 0, 0, 0,/.test(s.transform);
            var text = quoted && shown ? quoted[1].replace(/\\\\(.)/g, "$1") : "";
            var own = css(el);
            // 地の文字と見た目が違えば(「必須」の札)別の1つ。続きに見える物(「¥」)だけを文に含める
            known[side] = { text: /[\\p{L}\\p{N}\\p{Sc}]/u.test(text) ? text : "",
                            apart: isBoxed(el, s) || TEXT_STYLES.some(function(k) { return s[k] !== own[k]; }) };
            added.set(el, known);
          }
          return known[side];
        }
        var TEXT_STYLES = ["fontSize", "fontWeight", "fontStyle", "fontFamily", "color"], SIDES = ["::before", "::after"];
        function joined(el, side) { var a = addedText(el, side); return a.apart ? "" : a.text; }
        // 描かれているとおりの大文字・小文字。大きさ 0 の文字は描かれない
        function drawnText(node) {
          var parent = node.parentElement || up(node);
          if (!parent) return node.data;
          var s = css(parent);
          if (parseFloat(s.fontSize) === 0) return "";
          if (s.textTransform === "uppercase") return node.data.toUpperCase();
          if (s.textTransform === "lowercase") return node.data.toLowerCase();
          if (s.textTransform === "capitalize") return node.data.replace(/(^|\\s)(\\S)/g, function(all, gap, c) { return gap + c.toUpperCase(); });
          return node.data;
        }
        // 要素の中の、見えている文字。目で離れて見える所(塊の境目・flex の間)には空白を置く
        function written(el) {
          var lined = /flex|grid/.test(css(el).display), last = null;
          var inner = Array.prototype.map.call(nodesOf(el), function(node) {
            var text = writtenText(node);
            if (squash(text) === "") return text;
            if (!lined) return node.nodeType !== 1 || isInlineBox(node) || css(node).float !== "none" ? text : " " + text + " ";
            var r = node.nodeType === 1 ? node.getBoundingClientRect() : textRects(node)[0], before = last;
            if (!r) return text;
            last = r;
            return before && (r.left - before.right >= parseFloat(css(el).fontSize) * 0.25 || r.top >= before.bottom || before.top >= r.bottom)
              ? " " + text : text;
          }).join("");
          return joined(el, "::before") + inner + joined(el, "::after");
        }
        // 塊の文字。隠した物・画像・入力部品・ふりがなは含めない
        function writtenText(node) {
          if (node.nodeType === 3) return drawnText(node);
          if (node.nodeType !== 1 || isHidden(node) || isTiny(node)) return "";
          var tag = tagOf(node);
          if (tag === "br") return " ";
          var role = roleOf(node);
          if (tag === "svg" || tag === "rt" || tag === "rp" || (role !== "" && role !== "link")) return "";
          return written(node);
        }
        // `written(el)` が空でないか。最初に見つけた文字で止める(名前だけ付いた入れ子の枠で、段ごとに中の全部を組み立てない)
        function drawsText(el) {
          return Array.prototype.some.call(nodesOf(el), function(node) {
            if (node.nodeType !== 1 || kidsOf(node).length === 0) return squash(writtenText(node)) !== "";
            var role = roleOf(node);
            return !isHidden(node) && !isTiny(node) && !/^(svg|rt|rp)$/.test(tagOf(node)) && (role === "" || role === "link") && drawsText(node);
          }) || squash(joined(el, "::before") + joined(el, "::after")) !== "";
        }
        // 文の流れに入る要素か(行内の箱だけでできていて、リンクと画像のほかに部品を含まない)。
        // 50 = 1つの文に入る要素の数の足切り(超える物は文ではなく一覧。走査は要素ごとに部分木を舐める)
        function flows(el, budget) {
          if (++budget.count > 50) return false;
          if (isHidden(el) || tagOf(el) === "svg") return true;
          var role = roleOf(el);
          if ((role !== "" && role !== "link" && role !== "image") || !isInlineBox(el)) return false;
          return kidsOf(el).every(function(kid) { return flows(kid, budget); });
        }
        // 囲みのある1つの箱か(札・ボタン。箱だけを包んだ枠も)。行内に流れる背景(`<code>`・蛍光ペン)と、背景を文字の形に切り抜いた物
        // (グラデーションの文字)は、文字の飾り
        function isBoxPart(n) {
          if (n.nodeType !== 1 || isHidden(n) || squash(writtenText(n)) === "") return false;
          var s = css(n);
          if (s.display === "inline-block" && isBoxed(n, s) && s.webkitBackgroundClip !== "text") return true;
          if (hasBareText(n) || joined(n, "::before") + joined(n, "::after") !== "") return false;
          return kidsOf(n).every(function(k) { return squash(writtenText(k)) === "" || isBoxPart(k); });
        }
        // 直に文字を書いた塊の中身。boxes = 文と別の1つに見える箱。前後とも同じ行の文字に挟まれた箱(「[Enter] を押す」の途中のキー)は文の一部。
        // 欄の名前は分けない(欄は全体の文字を名前に持つ。分けると `名前:belowInput` の基準が欄だけになり、次の欄へ打つ)
        function sentenceOf(el) {
          var kids = Array.prototype.filter.call(nodesOf(el), function(n) { return n.nodeType === 3 || (n.nodeType === 1 && !isHidden(n)); });
          var inFlow = kids.map(function(n) { return n.nodeType === 3 || flows(n, { count: 0 }); });
          var boxed = kids.map(function(n, i) { return inFlow[i] && isBoxPart(n); });
          function textBeside(i, step) {
            for (var j = i + step; kids[j]; j += step) {
              if (!inFlow[j] || (kids[j].nodeType === 1 && tagOf(kids[j]) === "br")) return false;
              if (!boxed[j] && squash(writtenText(kids[j])) !== "") return true;
            }
            return false;
          }
          var boxes = boxed.map(function(b, i) { return b && !(textBeside(i, -1) && textBeside(i, 1)); });
          if (boxes.indexOf(true) >= 0 && isTied(el)) boxes = boxes.map(function() { return false; });
          return { kids: kids, inFlow: inFlow, boxes: boxes, split: boxes.indexOf(true) >= 0 };
        }
        function textRects(node) {
          // 差し込み口と影の木の持ち主は、範囲で囲んでも描かれている中身に届かない
          if (node.nodeType === 1 && (node.shadowRoot || tagOf(node) === "slot")) {
            return Array.prototype.reduce.call(nodesOf(node), function(all, n) { return n.nodeType === 1 || n.nodeType === 3 ? all.concat(textRects(n)) : all; }, []);
          }
          var range = document.createRange();
          range.selectNodeContents(node);
          return Array.prototype.filter.call(range.getClientRects(), function(b) { return b.width > 0 && b.height > 0; });
        }
        // 直に文字を持たない塊を、文字を持つ要素の単位に分ける。文の流れでなければ null。
        // row = flex の横並び(子は display が block になるので、直下だけは表示の種類を問わない)
        function unitsOf(el, row) {
          var budget = { count: 0 }, found = { units: [], marked: false, link: false, image: false, split: false }, before = [], broken = false;
          function gather(parent, box, direct) {
            return Array.prototype.every.call(nodesOf(parent), function(node) {
              if (node.nodeType === 3) { before.push(node); return true; }
              if (node.nodeType !== 1 || isHidden(node)) return true;
              if (tagOf(node) === "br") { broken = true; return true; }
              if (tagOf(node) === "svg") { found.image = true; return true; }
              if (++budget.count > 50) return false;
              var role = roleOf(node);
              if (role === "image") { found.image = true; return true; }
              if (role === "link") found.link = true; else if (role !== "") return false;
              if (!(direct && row) && !isInlineBox(node)) return false;
              if (idOf(node) || isPressable(node)) found.marked = true;
              var own = isBoxed(node) ? node : box;
              if (kidsOf(node).length > 0 && !hasBareText(node)) return gather(node, own, false);
              if (squash(writtenText(node)) === "") return true;
              var fine = kidsOf(node).every(function(kid) { return flows(kid, budget); });
              if (!fine) return false;
              if (holdsPart(node)) found.marked = true;
              if (hasBareText(node) && sentenceOf(node).split) found.split = true;
              found.units.push({ el: node, box: own, spaces: before, broken: broken });
              before = []; broken = false;
              return true;
            });
          }
          return gather(el, null, true) ? found : null;
        }
        // 文の中に、別に指せるようにする部品(リンク・押せる印・id)があるか
        function isPart(el) { return !isHidden(el) && tagOf(el) !== "svg" && (roleOf(el) !== "" || !!idOf(el) || isPressable(el)); }
        var partHolders = new Map();   // 名前だけ付いた入れ子の枠で、段ごとに中の全部を歩き直さない
        function holdsPart(el) {
          if (!partHolders.has(el)) partHolders.set(el, kidsOf(el).some(function(kid) { return isPart(kid) || (!isHidden(kid) && holdsPart(kid)); }));
          return partHolders.get(el);
        }
        // 見た目で分かれた部品か。文字のスタイルが違う・囲みが違う・改行・語の間の空白より広く空いている。
        // 0.25em = 欧文の空白1つ分の幅。文の空白そのものは引いてから比べるので、文の途中では 0 になる
        function looksApart(el, found, row) {
          if (found.marked || found.link || found.split) return true;
          return found.units.some(function(b, i) {
            if (i === 0) return false;
            var a = found.units[i - 1], sa = css(a.el), sb = css(b.el);
            if (b.broken || a.box !== b.box) return true;
            if (TEXT_STYLES.some(function(k) { return sa[k] !== sb[k]; })) return true;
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

        // 見えているか。**撃つ点 = 見えている部分(窓と祖先の枠で切った残り)の中心**を突いて、当たった物で決める。
        // ページがスクロールして上端に半分だけ残った入力欄は、素の中心が窓の外へ出る = 素の中心で判定すると触れる要素が落ちる
        function hittable(el, box, control) {
          var x = (box.left + box.right) / 2, y = (box.top + box.bottom) / 2;
          var hit = hitAt(x, y);
          if (!hit) return false;
          if (holds(el, hit)) return true;
          // 祖先に当たる = 自分の箱の隙間(行間・角丸)。切り抜かれて描かれていない所は別
          if (holds(hit, el)) return !isClippedAway(el, hit);
          // 透明な欄に見た目の部品を重ねた形(押すと欄が動く)
          if (el.labels && Array.prototype.some.call(el.labels, function(l) { return holds(l, hit); })) return true;
          var through = css(el).pointerEvents === "none";
          return (!control || through) && showsThrough(el, x, y, through);
        }
        function isClippedAway(el, until) {
          for (var e = el; e && e !== until; e = up(e)) {
            var path = css(e).clipPath;
            if (path && path !== "none") return true;
          }
          return false;
        }
        // 手前の物が透明なら、見えてはいる(地図の上の透明な押せる面・影の radio)。指を通す物(pointer-events: none)は当たりに出ないので、
        // 塗る物との前後を重なり順で比べる
        // 手前からの並び。影の木の中は、外からの問い合わせでは持ち主しか出ないので、中へ聞き直す
        function stackAt(root, x, y) {
          var out = [];
          Array.prototype.forEach.call(root.elementsFromPoint(x, y), function(e) {
            if (root !== document && e.getRootNode() !== root) return;
            (e.shadowRoot && e.shadowRoot !== root ? stackAt(e.shadowRoot, x, y) : []).concat([e]).forEach(function(i) { if (out.indexOf(i) < 0) out.push(i); });
          });
          return out;
        }
        function showsThrough(el, x, y, through) {
          var stack = stackAt(document, x, y);
          for (var i = 0; i < stack.length; i++) {
            var e = stack[i];
            if (holds(el, e) || holds(e, el)) return true;
            if (paints(e) && !(through && isAbove(el, e))) return false;
          }
          return false;
        }
        function paints(e) {
          for (var p = e; p; p = up(p)) if (parseFloat(css(p).opacity) === 0) return false;
          var s = css(e), color = s.backgroundColor || "transparent";
          return (color !== "transparent" && !/, 0\\)$/.test(color)) || (!!s.backgroundImage && s.backgroundImage !== "none")
            || (!!s.backdropFilter && s.backdropFilter !== "none") || /^(img|video|canvas|iframe|select|object|embed)$/.test(tagOf(e))
              || (tagOf(e) === "input" && /^(checkbox|radio|range|file|color|image)$/.test(e.type))   // 文字の欄は、背景が透明なら下の名前が透けて見える
            || paintsBehind(e);
        }
        // 背景を `::before` などの全面の箱で塗った帯
        var backed = new Map();
        function paintsBehind(e) {
          if (!backed.has(e)) backed.set(e, SIDES.some(function(side) {
            var s = window.getComputedStyle(e, side);
            if (!/^(absolute|fixed)$/.test(s.position) || !s.content || /^(none|normal)$/.test(s.content) || parseFloat(s.opacity) === 0) return false;
            var filled = (s.backgroundColor && s.backgroundColor !== "transparent" && !/, 0\\)$/.test(s.backgroundColor))
              || (s.backgroundImage && s.backgroundImage !== "none");
            return !!filled && parseFloat(s.width) >= e.clientWidth - 1 && parseFloat(s.height) >= e.clientHeight - 1;
          }));
          return backed.get(e);
        }
        function isAbove(a, b) {
          var chain = [], x = a, y = b;
          for (var e = a; e; e = up(e)) chain.push(e);
          while (y && chain.indexOf(up(y)) < 0) y = up(y);
          if (!y) return true;
          x = chain[chain.indexOf(up(y)) - 1] || a;
          function level(e) { var s = css(e); return s.position === "static" ? -0.5 : parseFloat(s.zIndex) || 0; }
          return level(x) !== level(y) ? level(x) > level(y) : !!(y.compareDocumentPosition(x) & 4);
        }
        // 中心だけを別の物に覆われた部品(重なったカード・下の帯に半分隠れたボタン)の、残って見えている側。24 = 指で押せる最小の幅
        // (WCAG 2.2 の 2.5.8)。無ければ null
        function uncovered(el, box) {
          var over = hitAt((box.left + box.right) / 2, (box.top + box.bottom) / 2);
          if (!over || holds(over, el)) return null;
          for (var e = over; e && !holds(e, el); e = up(e)) if (paints(e)) over = e;
          var c = over.getBoundingClientRect();
          return [[box.left, box.top, box.right, c.top], [box.left, c.bottom, box.right, box.bottom],
                  [box.left, box.top, c.left, box.bottom], [c.right, box.top, box.right, box.bottom]]
            .map(function(s) { return { left: s[0], top: s[1], right: s[2], bottom: s[3], width: s[2] - s[0], height: s[3] - s[1] }; })
            .filter(function(s) { return s.width >= 24 && s.height >= 24 && hittable(el, s, true); })
            .sort(function(a, b) { return b.width * b.height - a.width * a.height; })[0] || null;
        }
        function inView(r) {
          return r.width >= 2 && r.height >= 2 && r.bottom > viewport.offsetTop && r.right > viewport.offsetLeft
            && r.top < visBottom && r.left < visRight;
        }
        // 要素の枠。折り返した行内の要素・段組みを跨ぐ段落は、全体を囲む矩形の中心が隣の文字に落ちることがある。
        // そのときは一番大きい行(段)の枠にする(撃つ点は枠の中心 = リンクを押したつもりで何も起きない)
        function frameOf(el) {
          var whole = css(el).display === "contents" ? contentsFrame(el) : el.getBoundingClientRect();
          if (!inView(whole)) return whole;
          var lines = Array.prototype.filter.call(el.getClientRects(), inView);
          if (lines.length < 2) return whole;
          var hit = hitAt((whole.left + whole.right) / 2, (whole.top + whole.bottom) / 2);
          if (hit && holds(el, hit)) return whole;
          return lines.reduce(function(a, b) { return b.width * b.height > a.width * a.height ? b : a; });
        }

        // 自分の箱を持たない要素(display: contents・差し込み口)は、中身を囲む矩形
        function contentsFrame(el) {
          var rects = Array.prototype.reduce.call(nodesOf(el), function(all, n) {
            if (n.nodeType === 3) return all.concat(textRects(n));
            return n.nodeType === 1 && !isHidden(n) ? all.concat([css(n).display === "contents" ? contentsFrame(n) : n.getBoundingClientRect()]) : all;
          }, []).filter(function(r) { return r.width > 0 && r.height > 0; });
          if (rects.length === 0) return el.getBoundingClientRect();
          return rects.reduce(function(a, b) {
            var o = { left: Math.min(a.left, b.left), top: Math.min(a.top, b.top), right: Math.max(a.right, b.right), bottom: Math.max(a.bottom, b.bottom) };
            o.width = o.right - o.left; o.height = o.bottom - o.top;
            return o;
          });
        }

        // 枠は中央だけを小さなボタンが覆うことがあり、そこで落とすと残りの向きの申告が消える。5点のどれかで見えていればよい
        function frameShows(el, rect) {
          var left = Math.max(rect.left, viewport.offsetLeft), right = Math.min(rect.right, visRight);
          var top = Math.max(rect.top, viewport.offsetTop), bottom = Math.min(rect.bottom, visBottom);
          return [[.5, .5], [.25, .25], [.75, .25], [.25, .75], [.75, .75]].some(function(at) {
            var hit = hitAt(left + (right - left) * at[0], top + (bottom - top) * at[1]);
            return !!hit && holds(el, hit);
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
        var layers = new Map(), rects = new Map();
        function isOnTop(el) { if (!layers.has(el)) layers.set(el, inTopLayer(el)); return layers.get(el); }
        function boxOf(el) { if (!rects.has(el)) rects.set(el, el.getBoundingClientRect()); return rects.get(el); }
        function overlap(a, b) {
          var o = { left: Math.max(a.left, b.left), top: Math.max(a.top, b.top), right: Math.min(a.right, b.right), bottom: Math.min(a.bottom, b.bottom) };
          o.width = o.right - o.left; o.height = o.bottom - o.top;
          return o;
        }
        // 枠に切られて中心が見えていない部品は、見えている部分を枠にする(撃つ点は枠の中心)。軸ごとに見る。
        // 縦に窓の縁で切れた物は元の枠のまま渡す(詰めると、ホストが「画面からはみ出している = 送って寄せる」と読めない)。
        // 横は、窓の縁に着いた棚の半分見えているカードも詰める(縦の送りでは寄せられない)
        function trimmed(rect, seen) {
          var f = overlap(seen, { left: viewport.offsetLeft, top: viewport.offsetTop, right: visRight, bottom: visBottom }), o = overlap(rect, f);
          var x = (rect.left + rect.right) / 2, y = (rect.top + rect.bottom) / 2;
          var inner = f.left > viewport.offsetLeft || f.top > viewport.offsetTop || f.right < visRight || f.bottom < visBottom;
          var across = inner && (x < f.left || x > f.right);
          var along = (y < f.top && f.top > viewport.offsetTop) || (y > f.bottom && f.bottom < visBottom);
          var t = { left: across ? o.left : rect.left, right: across ? o.right : rect.right, top: along ? o.top : rect.top, bottom: along ? o.bottom : rect.bottom };
          t.width = t.right - t.left; t.height = t.bottom - t.top;
          return t;
        }
        // trimmed の枠を node に載せる。枠の縁で詰めた回だけ、詰める前の枠を whole に残す(1 CSS px までは端数)
        function fit(node, rect, seen) {
          var t = trimmed(rect, seen);
          if (!node.whole && (rect.right - rect.left - t.width > 1 || rect.bottom - rect.top - t.height > 1))
            node.whole = { x: rect.left, y: rect.top, width: rect.right - rect.left, height: rect.bottom - rect.top };
          node.x = t.left; node.y = t.top; node.width = t.width; node.height = t.height;
        }
        function cuts(p) {
          if (p === document.documentElement || (p === document.body && scrollers.indexOf(p) < 0)) return false;
          var s = css(p);
          return s.display !== "contents" && s.display !== "inline" && ((s.overflowX || "visible") !== "visible" || (s.overflowY || "visible") !== "visible");
        }
        // node に、属する(一緒に送られ・切られる)いちばん内側の枠の番号 within を付け、窓と祖先の枠で切った残りの範囲を返す。absolute / fixed は
        // 基準の箱に着くまでの枠に属さない。el 自身が枠なら、その文字は枠の中身で、id は文字の側だけに付ける(両方に付けると `#id` が文字の無い枠に当たる)
        function placed(node, el) {
          var seen = { left: viewport.offsetLeft, top: viewport.offsetTop, right: visRight, bottom: visBottom };
          var own = scrollers.indexOf(el);
          if (node.role !== "scroller" && own >= 0) {
            node.within = own;
            if (node.identifier) delete areas[own].identifier;
            seen = overlap(seen, boxOf(el));
          }
          if (isOnTop(el)) return seen;
          var out = css(el).position;
          for (var p = up(el); p; p = up(p)) {
            var ps = css(p);
            if (out !== "absolute" && out !== "fixed") out = "";
            if (out && bases(ps, out)) out = "";
            if (!out && cuts(p)) seen = overlap(seen, boxOf(p));
            var i = scrollers.indexOf(p);
            if (i >= 0 && !out && node.within === undefined) node.within = i;
            if (isOnTop(p)) break;
            if (!out) out = ps.position;
          }
          return seen;
        }
        function underFinger(){
          var found = [], e = hitAt(window.innerWidth / 2, window.innerHeight / 2);
          for (; e; e = up(e)) found.push(e);
          return found;
        }
        function unreadable(e){
          if (/^I?FRAME$/.test(e.tagName)) return true;
          if (e.tagName.indexOf("-") < 0 || e.shadowRoot) return false;
          var r = document.createRange(); r.selectNodeContents(e);
          return !Array.prototype.some.call(r.getClientRects(), function(b){ return b.width * b.height > 0; });
        }
        // 中を見せない部品(閉じた影の木)。描かれているのに、中の要素を1つも読めない
        function isClosedPart(e) {
          if (tagOf(e).indexOf("-") < 0 || !window.customElements || !window.customElements.get(tagOf(e)) || !unreadable(e)) return false;
          var r = e.getBoundingClientRect();
          return inView(r);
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

        // 塗る物が上に乗って載せなかった文字(暗幕・固定の帯の下)。XCUITest の木はこれも残して押せると答える = ホストが採らない根拠
        var covered = [];
        function isPaintedOver(el, x, y) {
          var stack = stackAt(document, x, y);
          for (var i = 0; i < stack.length; i++) {
            var e = stack[i];
            if (holds(el, e) || holds(e, el)) return false;
            if (paints(e)) return true;
          }
          return false;
        }
        function reportCovered(el, label, box) {
          if (label && covered.length < MAX_NODES && isPaintedOver(el, (box.left + box.right) / 2, (box.top + box.bottom) / 2))
            covered.push({ label: label, x: box.left, y: box.top, width: box.width, height: box.height });
        }
        var nodes = [], drawnBy = new Map();
        var MAX_NODES = 400;   // ホスト側の上限(120)より多めに採り、絞り込みはホストへ任せる
        var stopped = false;
        // 1件載せて番号を返す(載せなければ -1)。host = 全体・ボタン・リンクなど、この要素を中に含む載せた物の番号
        function add(node, rect, el, host, control, hit) {
          if (nodes.length >= MAX_NODES) { stopped = true; return -1; }
          if (!inView(rect)) return -1;
          if (!el.matches(FIELDS) && isInFaded(el)) return -1;   // 透明な枠の中で触れるのは欄だけ。文字やボタンは見えていない
          var seen = placed(node, el), box = overlap(rect, seen);
          if (box.width < 2 || box.height < 2) return -1;
          // 塊の箱は文字より広い。箱がはみ出しているときは、文字そのものが残っているかで見る
          if (node.role === "staticText" && (box.width < rect.width || box.height < rect.height)) {
            var lines = textRects(el);
            if (lines.length > 0 && !lines.some(function(l) { var o = overlap(l, seen); return o.width >= 2 && o.height >= 2; })) return -1;
          }
          if (!hit && !hittable(el, box, control)) {
            box = control ? uncovered(el, box) : null;
            if (!box) {
              reportCovered(el, node.label, overlap(rect, seen));
              return -1;
            }
            rect = box;
          }
          fit(node, rect, seen);
          // 送れる枠を跨ぐ親子は作らない(木は枠ごとに並べる)
          if (host >= 0 && nodes[host].within === node.within) node.host = host;
          drawnBy.set(node, el);
          nodes.push(node);
          return nodes.length - 1;
        }
        // 自分で押せる文字。欄の名前として結び付けた物は除く
        var pressTexts = [];
        function isTied(el) {
          return !!el.closest("label") || (!!idOf(el) && !!el.getRootNode().querySelector('[aria-labelledby~="' + CSS.escape(idOf(el)) + '"]'));
        }
        // 押せて囲みのある物は、見た目どおりボタンとして出す
        function textRole(el, single) { return single && isPressable(el) && isBoxed(el) ? "button" : "staticText"; }
        function addText(el, text, rect, host, whole, single) {
          var node = { role: whole ? textRole(el, single) : "staticText", label: text, enabled: isEnabled(el) };
          if (whole && idOf(el)) node.identifier = idOf(el);
          var on = whole ? markedOn(el) : undefined;
          if (on !== undefined) node.checked = on;
          var at = add(node, rect, el, host, isPressable(el));
          if (at >= 0 && whole && single && node.role === "staticText" && isPressable(el) && !isTied(el)) pressTexts.push(node);
          if (whole && at >= 0) addBadges(el, rect, at);
          return at;
        }
        // 別の1つに見える、CSS で足した文字(「必須」の札)。位置は測れないので、枠は付いている要素の物
        function addBadges(el, rect, host) {
          SIDES.forEach(function(side) {
            var a = addedText(el, side);
            if (a.apart && a.text !== "") add({ role: "staticText", label: a.text, enabled: true }, rect, el, host);
          });
        }
        // 見た目の label が代わりに載る、隠した欄
        function isStoodFor(el) { return tagOf(el) === "input" && /^(checkbox|radio|file)$/.test(el.type) && !!standIn(el) && isUndrawn(el); }
        function visitKids(el, host) { kidsOf(el).forEach(function(kid) { visit(kid, host); }); }
        // 文の中の部品だけを載せる。styled = 書式の違う部分(太字・大きい数字)も載せる(文とその部分の両方で指せる = DR-390)
        function visitParts(el, host, styled) {
          if (isHidden(el) || tagOf(el) === "svg") return;
          if (isPart(el)) return visit(el, host);
          if (styled && TEXT_STYLES.some(function(k) { return css(el)[k] !== css(up(el))[k]; })) {
            var text = squash(writtenText(el));   // ふりがなは空
            // 文の全体が同じ書式なら、同じ文字を2度出さない
            var at = text === "" || text === nodes[host].label ? -1 : addText(el, text, frameOf(el), host, true, false);
            if (at >= 0) { nodes[at].part = true; host = at; }
          }
          // 大きい数字の中の小さい単位(「合計 <strong>12,840<small>円</small></strong>」)
          if (styled && hasBareText(el)) return visitPieces(el, sentenceOf(el).kids, host);
          kidsOf(el).forEach(function(kid) { visitParts(kid, host, styled); });
        }
        // 文の中身。改行で分かれていれば行ごとの部分を置き、その中を載せる
        function visitInside(el, run, host) {
          var lines = linesOf(el, run);
          lines.forEach(function(line) {
            var own = addText(el, squash(line.map(writtenText).join("")), rectAround(line), host, false, false);
            if (own >= 0) nodes[own].part = true;
            visitPieces(el, line, own >= 0 ? own : host);
          });
          if (lines.length === 0) visitPieces(el, run, host);
        }
        // 文(または1行)の中身。同じ書体で大きさの違う要素があれば(`<code>` は書体も違う)、親に直に書いた側(「12,840<small>件</small>」の 12,840)も部分として載せる
        function visitPieces(el, list, host) {
          function differs(n) { return n.nodeType === 1 && squash(writtenText(n)) !== "" && css(n).fontSize !== css(el).fontSize && css(n).fontFamily === css(el).fontFamily; }
          var sized = list.some(differs) && !isPressable(el) && !isTied(el), piece = [];
          function flush() {
            var text = squash(piece.map(writtenText).join("")), own = -1;
            if (sized && text !== "") own = addText(el, text, rectAround(piece), host, false, false);
            if (own >= 0) nodes[own].part = true;
            piece.forEach(function(n) { if (n.nodeType === 1) visitParts(n, own >= 0 ? own : host, true); });
            piece = [];
          }
          list.forEach(function(n) {
            if (!differs(n)) { piece.push(n); return; }
            flush();
            visitParts(n, host, true);
          });
          flush();
        }
        // `<br>` で分けた行。全体を1つとして指す物(押せる物・欄の名前)と、1行だけの文では空
        function linesOf(el, run) {
          var lines = [[]];
          run.forEach(function(n) { if (n.nodeType === 1 && tagOf(n) === "br") lines.push([]); else lines[lines.length - 1].push(n); });
          lines = lines.filter(function(line) { return squash(line.map(writtenText).join("")) !== ""; });
          return lines.length < 2 || isPressable(el) || isTied(el) ? [] : lines;
        }
        function rectAround(list) {
          var range = document.createRange();
          range.setStartBefore(list[0]); range.setEndAfter(list[list.length - 1]);
          return range.getBoundingClientRect();
        }
        // 塊で組んだカードや、絵だけの押せる物。中に別の部品があれば、まとめない(部品のほうを押す)。1つでも載せたら true。
        // 50 = 1つの押せる物に入る要素の数の足切り(超える物は画面の一部)
        function addPressable(el, host) {
          var option = ariaRole(el) === "option";
          if (!isPressable(el) && !option && !isFloatingIcon(el)) return false;
          if (el.querySelectorAll("*").length > 50 || holdsControl(el)) return false;
          var text = squash(written(el));
          var node = { role: text === "" || isBoxed(el) ? "button" : "staticText", label: text || partName(el), enabled: isEnabled(el) };
          if (option) node.role = "staticText";
          if (idOf(el)) node.identifier = idOf(el);
          var on = markedOn(el);
          if (on !== undefined) node.checked = on;
          var at = add(node, frameOf(el), el, host, true);
          if (at < 0) return false;
          addBadges(el, frameOf(el), at);
          visitKids(el, at);
          // 全体と同じ1つの文字だけなら、2度出さない(その中の部分は全体の子にする)
          var only = nodes[at + 1];
          if (only && only.role === "staticText" && only.label === node.label && !only.identifier && (nodes.length === at + 2 || only.host === at)
            && nodes.slice(at + 2).every(function(n) { return n.part; })) {
            nodes.splice(at + 1, 1);
            for (var i = at + 1; i < nodes.length; i++) if (nodes[i].host > at) nodes[i].host--;
          }
          return true;
        }
        // 押せるカードの上に置いた、絵だけの物(写真の角のハート)。指の形はカードから受け継ぐので、自分の印を持たない。
        // 24 = 指で押せる最小の幅(WCAG 2.2 の 2.5.8)。飾りの小さい絵と分ける
        function isFloatingIcon(el) {
          var s = css(el);
          return s.position === "absolute" && s.cursor === "pointer" && s.pointerEvents !== "none" && el.offsetWidth >= 24 && el.offsetHeight >= 24
            && squash(written(el)) === "" && kidsOf(el).length > 0 && !!el.querySelector("svg, img");
        }
        function holdsControl(el) {
          return kidsOf(el).some(function(kid) { var r = roleOf(kid); return !isHidden(kid) && ((r !== "" && r !== "image") || holdsControl(kid)); });
        }
        // 役割の無い要素の文字を、見た目で1つに見えるまとまりごとに載せる。子まで済ませたら true。
        // 文(要素に包まれていない文字がある塊)は全体で1件+中の部品。包まれた文字だけの塊は、見た目で分かれていれば部品ごと、
        // 分かれていなければ全体で1件。Chromium の a11y も `<td><span>19</span> / <span>24</span></td>` を1件で出す
        function addWriting(el, host) {
          var spoken = squash(el.getAttribute("aria-label"));
          // 1文字ずつに割って隠し、読みを付けた見出し
          if (spoken && kidsOf(el).length > 0 && !holdsPart(el) && !drawsText(el) && squash(el.textContent) !== "") {
            addText(el, spoken, frameOf(el), host, true, true);
            return true;
          }
          if (kidsOf(el).length === 0) {
            var leaf = squash(written(el));
            if (leaf !== "") addText(el, leaf, frameOf(el), host, true, true);
            else if (!addPressable(el, host)) addBadges(el, frameOf(el), host);
            return true;
          }
          if (hasBareText(el)) { addSentences(el, host); return true; }
          var row = /^(inline-)?flex$/.test(css(el).display);
          var found = unitsOf(el, row);
          if (!found || found.units.length === 0) return addPressable(el, host);
          if (found.link) return false;
          var apart = looksApart(el, found, row), pressable = isPressable(el);
          var whole = pressable || (!!idOf(el) && !(row && found.marked)) || (row ? !apart && found.units.length > 1 : !apart && !found.image);
          if (!whole) return false;
          var at = addText(el, squash(written(el)), frameOf(el), host, true, !apart || pressable);
          if (at < 0) return false;
          if (apart || (row && !pressable)) visitKids(el, at);
          else if (!pressable && !found.image && found.units.length === 1 && hasBareText(found.units[0].el)) {
            // 文を1つの要素で包んだだけの塊。中は文と同じに載せる
            var only = found.units[0].el;
            visitInside(only, sentenceOf(only).kids, at);
          } else kidsOf(el).forEach(function(kid) { visitParts(kid, at); });
          return true;
        }
        function addSentences(el, host) {
          var parsed = sentenceOf(el), kids = parsed.kids, inFlow = parsed.inFlow;
          var whole = inFlow.every(function(f) { return f; });
          if (!whole && addPressable(el, host)) return;
          function isLinked(list) { return list.some(function(n) { return n.nodeType === 1 && (roleOf(n) === "link" || holdsPart(n)); }); }
          var kept = -1;
          // 全体を1つとして指す物(id・押せる物・選ぶ物)は、箱を分けても全体を残し、分けた物をその子にする
          if (whole && parsed.split && (idOf(el) || isPressable(el) || ariaRole(el) === "option" || markedOn(el) !== undefined)) {
            kept = addText(el, squash(written(el)), frameOf(el), host, true, !isLinked(kids));
            if (kept >= 0) host = kept;
          }
          if (parsed.split) whole = false;
          if (!whole && kept < 0) addBadges(el, frameOf(el), host);
          var texts = kids.filter(function(n, i) { return inFlow[i] && !parsed.boxes[i] && isWritten(n); });
          var run = [];
          function flush() {
            var parts = run.filter(function(n) { return n.nodeType === 1; }), at = -1;
            if (run.some(isWritten)) {
              var linked = isLinked(parts);
              var rect;
              rect = whole && !linked ? frameOf(el) : rectAround(run);
              // CSS で足した続きの文字(「¥」)は、最初と最後の文字に付ける(端に分けた箱があっても失わない)
              var text = whole ? written(el) : (run.indexOf(texts[0]) >= 0 ? joined(el, "::before") : "") + run.map(writtenText).join("")
                + (run.indexOf(texts[texts.length - 1]) >= 0 ? joined(el, "::after") : "");
              at = addText(el, squash(text), rect, host, whole, !linked);
            }
            if (at >= 0) visitInside(el, run, at); else parts.forEach(function(n) { visit(n, host); });
            run = [];
          }
          kids.forEach(function(n, i) {
            if (inFlow[i] && !parsed.boxes[i]) { run.push(n); return; }
            flush();
            visit(n, host);
          });
          flush();
        }
        // 自分も中身も窓の外にある塊。中を調べずに飛ばす(長いページのほとんどはこれ)。大きさ 0 の箱は中身がどこにあるか分からないので飛ばさない。
        // 20 = 1段落・1行ぶんの要素の数。大きい塊は中へ降りてから小さい塊ごとに判定する(1つの要素を何度も測らない)
        function isOutside(el) {
          function away(e) {
            var r = e.getBoundingClientRect();
            return !e.shadowRoot && (r.width > 0 && r.height > 0) && !inView(r);
          }
          if (!away(el)) return false;
          var inside = el.getElementsByTagName("*");
          if (inside.length > 20) return false;
          for (var i = 0; i < inside.length; i++) if (!away(inside[i])) return false;
          return true;
        }
        // 1つの部品で例外になっても、ページの残りは読む(独自の部品が、文字を返すはずの所で別の物を返すことがある)
        function visit(el, host) {
          try { visitPart(el, host); } catch (e) { unread++; }
        }
        // 絵の線や面。押せる印も名前も無ければ、読む物が無い(数万の図形で組んだ地図・グラフで時間を取られない)
        function isShape(el) {
          return !!el.ownerSVGElement && /^(path|circle|rect|line|polyline|polygon|ellipse)$/.test(tagOf(el))
            && !idOf(el) && ariaRole(el) === "" && css(el).cursor !== "pointer";
        }
        function visitPart(el, host) {
          if (isShape(el) || isOutside(el)) return;
          if (isHidden(el)) {
            if (isOnlyInvisible(el)) visitKids(el, host);
            return;
          }
          if (isClosedPart(el)) closedParts++;
          if (nodes.length >= MAX_NODES) { stopped = true; return; }
          var scroll = innerScroll(el, css(el));
          if (scroll) {
            var sr = el.getBoundingClientRect();
            var area = { role: "scroller", label: "", x: sr.left, y: sr.top, width: sr.width, height: sr.height,
                         enabled: true, scroll: scroll };
            if (idOf(el)) area.identifier = idOf(el);
            var shown = overlap(sr, placed(area, el));
            if (shown.width >= 2 && shown.height >= 2 && frameShows(el, sr)) {
              if (host >= 0 && nodes[host].within === area.within) area.host = host;
              // 指を置けるのは見えている範囲だけ(外側の枠に切られた所を含めると、払いが枠の外へ落ちてページが動く)
              area.x = shown.left; area.y = shown.top; area.width = shown.width; area.height = shown.height;
              nodes.push(area);
              scrollers.push(el);
              areas.push(area);
            }
          }

          var role = roleOf(el);
          if (/^i?frame$/.test(tagOf(el))) return addFrame(el, host);
          if (role === "stand") {
            var covered = hiddenControl(el);
            var stand = { role: covered.type === "file" ? "button" : ariaRole(covered) === "switch" ? "switch" : "checkBox",
                          label: labelOf(covered, "checkBox"), enabled: isEnabled(covered) };
            if (idOf(covered) || idOf(el)) stand.identifier = idOf(covered) || idOf(el);
            if (stand.role !== "button") setChecked(stand, covered);
            var stood = add(stand, frameOf(el), el, host, true);
            if (stood >= 0) addBadges(el, frameOf(el), stood);
            visitKids(el, stood >= 0 ? stood : host);
            return;
          }
          if (role === "") {
            if (!addWriting(el, host)) { addBadges(el, frameOf(el), host); visitKids(el, host); }
            return;
          }
          var field = /^(textField|secureTextField|textView)$/.test(role), native = /^(img|svg|progress|meter|input|textarea|select)$/.test(tagOf(el));
          if (native && isStoodFor(el)) return;
          if (role !== "skip") {
            var node = { role: role, label: labelOf(el, role), enabled: isEnabled(el) };
            // **DOM の id を `#id` として出す**。a11y 側(WebView 150)も
            // viewIdResourceName に同じものを出すので、経路が変わっても同じ書き方で指せる
            if (idOf(el)) node.identifier = idOf(el);
            if (field) {
              var ph = el.getAttribute("placeholder") || el.getAttribute("aria-placeholder");
              if (ph) node.placeholder = ph;
              // パスワード欄は画面と同じ伏せ字(iOS と同じく UTF-16 の単位ごとに1つ)だけを出す。平文は漏らさない・黙って省くと「空」と読む
              var typed = typeof el.value === "string" ? el.value : squash(written(el));
              if (typed) node.value = role === "secureTextField" ? "\\u2022".repeat(typed.length) : typed;
            } else if (role === "checkBox" || role === "switch") {
              setChecked(node, el);
            } else if (role === "picker") {
              node.value = Array.prototype.map.call(el.selectedOptions || [], function(o) { return squash(o.label || o.textContent); }).join(", ");
            } else if (role === "slider") {
              node.value = squash(el.getAttribute("aria-valuetext") || el.getAttribute("aria-valuenow") || el.value);
            } else if (role === "progress") {
              node.value = amountOf(el);
            } else if (tagOf(el) === "input" && el.type === "file") {
              node.value = Array.prototype.map.call(el.files || [], function(f) { return f.name; }).join(", ");
            }
            // 選ばれているタブ等は checked で出す = WebKit の a11y(XCUITest)と同じ形
            var on = markedOn(el);
            if (on !== undefined && node.checked === undefined) node.checked = on;
            var frame = frameOf(el);
            var at = add(node, frame, el, host, role !== "image");
            if (at >= 0) {
              // リンクは a11y 経路が link + staticText の2要素で出す。ブリッジ間で見え方を
              // 変えないため同じ形にする(片方だけにすると `.staticText&&…` が ブリッジ依存になる)。
              // 名前を別に付けた部品は、見えている文字(「佐藤 花子」の丸に描いた「佐」・「朝食付きを削除」の「削除」)でも指せるようにする
              var leaf = kidsOf(el).length === 0;
              var text = field || native || !(leaf || hasBareText(el)) ? "" : squash(leaf || kidsOf(el).every(function(kid) { return flows(kid, { count: 0 }); })
                ? written(el) : Array.prototype.filter.call(nodesOf(el), isWritten).map(drawnText).join(" "));
              if (text !== "" && ((role === "link" && leaf) || node.label !== text)) add({ role: "staticText", label: text, enabled: true }, frame, el, at);
              if (!native) addBadges(el, frame, at);
              host = at;
            }
            if (role === "image" && el.useMap) addAreas(el);
          }
          // 中身が値や絵そのものの部品は、中へ入らない(役割だけを付けた枠は、中に見えている文字を持つ = 「12件中3件完了」)
          if (field || native || role === "slider") return;
          // 文の途中の飾り(太字の1文字)は載せない。flex の子は並んだ部品なので載せる
          if (hasBareText(el) && !/flex|grid/.test(css(el).display)) kidsOf(el).forEach(function(kid) { visitParts(kid, host); });
          else visitKids(el, host);
        }
        // 状態は value "1"/"0"/"2"(mixed)でも出す = WebKit の a11y(XCUITest)と同じ形。
        // checked は true のときだけ読まれる経路があるので、オフ/mixed は value が運ぶ。
        // ARIA の部品(div role=checkbox)は el.checked を持たない → aria-checked を読む
        function setChecked(node, el) {
          var native = tagOf(el) === "input", aria = (el.getAttribute("aria-checked") || "").toLowerCase();
          var mixed = native ? el.indeterminate === true : aria === "mixed";
          var on = native ? !!el.checked : aria === "true";
          node.checked = on && !mixed;
          node.value = mixed ? "2" : (on ? "1" : "0");
        }
        // 画像の上に決めた押せる範囲(map / area)。要素としての矩形を持たないので、座標から組む
        function addAreas(image) {
          var map = document.querySelector('map[name="' + CSS.escape(image.useMap.replace(/^#/, "")) + '"]');
          var at = image.getBoundingClientRect();
          Array.prototype.forEach.call(map ? map.areas : [], function(area) {
            var c = (area.coords || "").split(",").map(parseFloat), xs, ys;
            if (area.shape === "circle") { xs = [c[0] - c[2], c[0] + c[2]]; ys = [c[1] - c[2], c[1] + c[2]]; }
            else { xs = c.filter(function(v, i) { return i % 2 === 0; }); ys = c.filter(function(v, i) { return i % 2 === 1; }); }
            if (xs.length === 0 || ys.length === 0 || c.some(isNaN)) return;
            var left = at.left + Math.min.apply(null, xs), top = at.top + Math.min.apply(null, ys);
            var right = at.left + Math.max.apply(null, xs), bottom = at.top + Math.max.apply(null, ys);
            var node = { role: "link", label: labelOf(area, "link") || squash(area.getAttribute("alt")), enabled: true };
            if (idOf(area)) node.identifier = idOf(area);
            var hit = hitAt((left + right) / 2, (top + bottom) / 2);
            if (hit === area || hit === image) add(node, { left: left, top: top, right: right, bottom: bottom, width: right - left, height: bottom - top }, hit, -1, true, true);
          });
        }
        // 同じサイトの iframe の中身。中の窓で同じ読み取りを行い、座標・枠の番号・親の番号を外側に合わせる。別オリジンは読めない(数だけ伝える)
        function addFrame(el, host) {
          var inner = null, r = el.getBoundingClientRect(), s = css(el);
          // 縮めて描いた iframe。中の座標は縮める前の大きさ
          var zoomX = el.offsetWidth > 0 ? r.width / el.offsetWidth : 1, zoomY = el.offsetHeight > 0 ? r.height / el.offsetHeight : 1;
          var left = r.left + (el.clientLeft + (parseFloat(s.paddingLeft) || 0)) * zoomX, top = r.top + (el.clientTop + (parseFloat(s.paddingTop) || 0)) * zoomY;
          var own = {}, seen = overlap(r, placed(own, el)), base = scrollers.length, moved = {};
          if (seen.width < 2 || seen.height < 2 || !(zoomX > 0) || !(zoomY > 0)) return;
          var clip = { left: (seen.left - left) / zoomX, top: (seen.top - top) / zoomY, width: seen.width / zoomX, height: seen.height / zoomY };
          try { inner = el.contentDocument ? read(el.contentWindow, el.contentDocument, clip) : null; } catch (e) { unread++; return; }
          if (!inner) return;
          crossOriginFrames += inner.crossOriginFrames; closedParts += inner.closedParts || 0; unread += inner.unread || 0;
          if (inner.truncated) stopped = true;
          (inner.nodes || []).forEach(function(node, i) {
            if (nodes.length >= MAX_NODES) { stopped = true; return; }
            node.x = left + node.x * zoomX; node.y = top + node.y * zoomY; node.width *= zoomX; node.height *= zoomY;
            if (node.whole) node.whole = { x: left + node.whole.x * zoomX, y: top + node.whole.y * zoomY, width: node.whole.width * zoomX, height: node.whole.height * zoomY };
            if (node.role === "scroller") { scrollers.push(null); areas.push(node); }
            var whole = { left: node.x, top: node.y, right: node.x + node.width, bottom: node.y + node.height };
            var box = overlap(whole, seen);
            // 枠の番号は送れる枠の出てきた順で数えるので、枠そのものは見えていなくても載せる
            if (node.role !== "scroller" && (box.width < 2 || box.height < 2)) return;
            if (node.role !== "scroller" && hitAt((box.left + box.right) / 2, (box.top + box.bottom) / 2) !== el) { reportCovered(el, node.label, box); return; }
            if (node.role === "scroller" && box.width >= 2 && box.height >= 2) { node.x = box.left; node.y = box.top; node.width = box.width; node.height = box.height; }
            // 中の窓の縁は、外から見れば枠の縁
            if (node.role !== "scroller") fit(node, whole, seen);
            node.within = node.within === undefined ? own.within : node.within + base;
            var parent = node.host === undefined ? host : moved[node.host];
            delete node.host;
            if (parent !== undefined && parent >= 0) node.host = parent;
            if (node.within === undefined) delete node.within;
            if (node.under !== undefined) node.under += base;
            moved[i] = nodes.length;
            nodes.push(node);
          });
          // 中の窓が「塗る物の下」と申告した文字も、外側の座標で申告する
          (inner.covered || []).forEach(function(c) {
            var x = left + c.x * zoomX, y = top + c.y * zoomY;
            var box = overlap({ left: x, top: y, right: x + c.width * zoomX, bottom: y + c.height * zoomY }, seen);
            if (box.width >= 2 && box.height >= 2 && covered.length < MAX_NODES) covered.push({ label: c.label, x: box.left, y: box.top, width: box.width, height: box.height });
          });
        }
        visit(document.body, -1);
        // 自分で押せる文字と同じ名前の欄が別にある(押すと面が開く「並び順」と、離れた欄の「並び順」)。文字のままだと欄の名前と読まれ、欄のほうを押す
        pressTexts.forEach(function(t) {
          if (nodes.some(function(n) { return n.label === t.label && /^(textField|secureTextField|textView|picker|slider|checkBox|switch)$/.test(n.role); })) t.role = "button";
        });

        // 枠の中に書かれているが枠に属さない物(位置を固定した背景の絵)が、枠の中身の下に描かれているなら、その枠の番号を付ける。
        // 描画の順は当たりの重なりで見る(位置指定・z-index からは決めない)。中身の1つでも上に描かれていれば付けない = 先に書いた固定の帯
        function areasOf(node) {
          var out = [];
          for (var w = node.within; w !== undefined; w = areas[w].within) out.push(w);
          return out;
        }
        function markUnder(node, index) {
          var el = drawnBy.get(node);
          if (!el || node.host !== undefined || nodes.some(function(n) { return n.host === index; })) return;
          var own = areasOf(node);
          var left = scrollers.findIndex(function(s, i) { return !!s && s !== el && own.indexOf(i) < 0 && holds(s, el); });   // 出てきた順 = 外側が先
          if (left < 0) return;
          var above = 0, below = 0;
          nodes.slice(index + 1).forEach(function(other) {
            var part = drawnBy.get(other);
            if (!part || areasOf(other).indexOf(left) < 0 || holds(part, el) || holds(el, part)) return;
            var o = overlap({ left: node.x, top: node.y, right: node.x + node.width, bottom: node.y + node.height },
                            { left: other.x, top: other.y, right: other.x + other.width, bottom: other.y + other.height });
            if (o.width < 2 || o.height < 2) return;
            var stack = stackAt(document, (o.left + o.right) / 2, (o.top + o.bottom) / 2);
            var mine = stack.findIndex(function(e) { return holds(el, e); }), theirs = stack.findIndex(function(e) { return holds(part, e); });
            if (mine >= 0 && theirs >= 0) { if (theirs < mine) above++; else below++; }
          });
          if (above > 0 && below === 0) node.under = left;
        }
        if (scrollers.length > 0) { try { nodes.forEach(markUnder); } catch (e) {} }

        // 文字を持つ部品が、終わりのある動きの途中なら、いちばん長い残り時間 [ms]。繰り返す動き(回る印等)と色だけの動きは数えない
        function movingFor() {
          var longest = 0;
          (document.getAnimations ? document.getAnimations() : []).forEach(function(a) {
            var target = a.effect && a.effect.target;
            if (a.playState !== "running" || !target || !(a.playbackRate > 0) || squash(target.textContent) === "") return;
            var left = (a.effect.getComputedTiming().endTime - a.currentTime) / a.playbackRate;
            if (!(left > longest) || !isFinite(left)) return;
            var moves = a.effect.getKeyframes().some(function(k) {
              return ["transform", "translate", "scale", "top", "left", "right", "bottom", "width", "height", "maxHeight", "marginTop", "marginLeft"]
                .some(function(name) { return k[name] !== undefined; });
            });
            if (moves) longest = left;
          });
          return Math.ceil(longest);
        }
        var moving = 0;
        try { moving = movingFor(); } catch (e) {}
        // 上限で打ち切った = まだ歩いていない要素が残っている(黙ると切り詰めた木を「これが全部」と読まれる)
        return { readyState: state, viewport: viewport, crossOriginFrames: crossOriginFrames, closedParts: closedParts, unread: unread,
                 truncated: stopped, pageScroll: pageDirections(), moving: moving, nodes: nodes, covered: covered };
        }
      try {
        return emit(read(window, document));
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
        if let count = payload.closedParts, count > 0 {
            parts.append("the contents of \(count) web component(s) with a closed shadow root are not readable")
        }
        if let count = payload.unread, count > 0 {
            parts.append("\(count) part(s) of the page could not be read (the page answered with something other than text)")
        }
        if payload.truncated == true {
            parts.append("the page has more elements than the DOM read collects, so the rest are not listed")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// 動き終わるのを待って読み直すまでの秒数。nil = 読み直さない。途中で読むと、上がってくるシートの行を古い座標で押して別の行に当たる
    /// (E2EZ: 「朝食つき」を押して隣の「駅から近い」が選ばれた)。上限 500ms = 画面の部品の出入りに使われる長さ(Material の最長・iOS のシート)。
    /// それより長い動きは待たない。呼び手は1回だけ読み直す(動きを作り続けるページで止まらない)
    public static func rereadDelay(_ payload: Payload) -> Double? {
        guard let moving = payload.moving, moving > 0, moving <= 500 else { return nil }
        return moving / 1000
    }

    public struct Payload: Decodable, Sendable {
        public var readyState: String?
        public var viewport: Viewport?
        public var crossOriginFrames: Int?
        /// 閉じた影の木で、中を読めない部品の数
        public var closedParts: Int?
        /// 読んでいる途中で例外になり、載せなかった部品の数
        public var unread: Int?
        /// JS が `MAX_NODES` で走査を打ち切ったとき true(読み手は木を切り詰めたと名乗る = truncatedCount を立てる)
        public var truncated: Bool?
        public var nodes: [Node]?
        /// 上に塗る物が乗って `nodes` に載せなかった文字(同じサイトの iframe の中も含む)
        public var covered: [CoveredText]?
        /// ページ自身がまだ送れる向き(up / down / left / right = 中身の動く向き)
        public var pageScroll: [String]?
        /// 文字を持つ部品の、終わりのある動きの残り時間 [ms](0 = 動いていない)
        public var moving: Double?
        /// JS 側で例外になったときだけ入る(この場合は XCUITest 経路へ落とす)
        public var error: String?
    }

    public struct CoveredText: Decodable, Sendable {
        public var label: String
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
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
        /// `position: fixed` / `sticky` の要素がスクロールの前の位置で答えているか(要素の枠も当たりも、送った量だけずれる)。
        /// iOS の WKWebView は contentOffset を書いて送ると、負荷の高い機械で 0.25〜4 秒この状態が残る(実測。1px は端数で出るので 2px から)。
        /// ずれたまま読んで、宿の名前の右のボタンの代わりに浮いたボタンを押した
        public var fixedBehind: Bool?
    }

    /// `fixedBehind` を解く: 今と同じ位置へ送り直すと、WebKit が固定の要素を置き直す(実測 8/8・約 20ms。位置は動かず scroll イベントも出ない)
    public static let replaceFixedJavaScript =
        "window.scrollTo({ left: window.scrollX, top: window.scrollY, behavior: 'instant' })"

    /// 欄を押す前に、押す点の要素と今の焦点をページに覚えさせる(点は WKWebView のローカル座標。変換は `localRect` + `contentOrigin` の逆)。
    /// 答えは後の `focusMovedJavaScript` が使う。**枠でなく要素で比べる**(キーボードが出るとページが動き、押した点は別の物の上になる)
    public static func markFocusTargetJavaScript(x: Double, y: Double, zoomScale: Double,
                                                 contentOffsetX: Double, contentOffsetY: Double) -> String {
        let zoom = zoomScale > 0 ? zoomScale : 1
        return """
        (function () {
          var v = window.visualViewport, s = v && v.scale > 0 ? v.scale : 1;
          var left = v ? v.pageLeft : window.scrollX, top = v ? v.pageTop : window.scrollY;   // offsetLeft/Top は使わない(読み取りの viewport と同じ理由)
          var x = (\(x) - (left * \(zoom) - \(contentOffsetX))) / s + left - window.scrollX;
          var y = (\(y) - (top * \(zoom) - \(contentOffsetY))) / s + top - window.scrollY;
          var target = document.elementFromPoint(x, y);
          while (target) {
            var inner = null;
            if (target.tagName === 'IFRAME') {
              var frame = target.getBoundingClientRect(), page = null;
              try { page = target.contentDocument; } catch (e) {}
              // 中の座標は、枠・余白の内側から、縮めて描いた iframe では縮める前の大きさ(読み取りの addFrame と同じ)
              var pad = getComputedStyle(target), zx = frame.width / target.offsetWidth, zy = frame.height / target.offsetHeight;
              if (page && zx > 0 && zy > 0) {
                x = (x - frame.left) / zx - target.clientLeft - (parseFloat(pad.paddingLeft) || 0);
                y = (y - frame.top) / zy - target.clientTop - (parseFloat(pad.paddingTop) || 0);
                inner = page.elementFromPoint(x, y);
              }
            } else if (target.shadowRoot) { inner = target.shadowRoot.elementFromPoint(x, y); }
            if (!inner || inner === target) break;
            target = inner;
          }
          var prior = \(deepActiveElement), last = window.__fleetestFocus;
          // 押した欄そのもの。名前を押したときはその欄・欄に重なる飾りを押したときは下の欄。null = div で作った欄
          var fields = 'input, textarea, [contenteditable]', root = target && target.getRootNode(), own = null;
          (target ? [target].concat(root.elementsFromPoint(x, y)) : []).forEach(function (el) {
            var label = el.closest('label');
            own = own || el.closest(fields) || label && label.control;
          });
          while (own && own.isContentEditable && own.parentElement && own.parentElement.isContentEditable) own = own.parentElement;
          // 前に同じ所を押して着いた欄(隠れた欄へ焦点を回す部品の2手目)
          var landed = last && last.target === target ? last.landed : null, unseen = \(unseen);
          // 焦点の読み(`deepActiveElement`)が入る所を全部見る(見落とした欄は「押した時に見えていなかった」と読まれる)
          var seen = [];
          (function collect(at) {
            at.querySelectorAll('*').forEach(function (el) {
              if (el.matches(fields) && !unseen(el)) seen.push(el);
              if (el.shadowRoot) collect(el.shadowRoot);
              if (el.tagName === 'IFRAME') { try { if (el.contentDocument) collect(el.contentDocument); } catch (e) {} }
            });
          })(document);
          window.__fleetestFocus = { target: target, own: own, prior: prior, landed: landed, seen: seen };
          return target ? 'marked' : 'unknown';
        })()
        """
    }

    /// 押した欄へ焦点が移ったか: 'moved' / 'elsewhere'(まだ前の欄・どこにも無い・打てない要素にある)/ 'unknown'(覚えていない = ページが変わった)。
    /// 押した欄自身のほかに移ったと読むのは、見えない欄(中の隠れた欄へ焦点を回す部品)と、押した時には見えていなかった欄(検索を押すと開く欄・
    /// 作り直された欄)だけ。押した時に見えていた別の欄に着いた回は待つ(前の手が遅れて別の欄へ焦点を移すページがある)
    public static let focusMovedJavaScript = """
        (function () {
          var m = window.__fleetestFocus, a = \(deepActiveElement);
          if (!m || !m.target) return 'unknown';
          if (!a || a !== m.target && !a.isContentEditable && a.tagName !== 'INPUT' && a.tagName !== 'TEXTAREA') return 'elsewhere';
          var hidden = \(unseen)(a), box = a.parentElement, prior = m.prior;
          // ページが欄を丸ごと作り直し、前の欄へ焦点を戻した
          var reborn = !!prior && a !== prior && !prior.isConnected && !!(a.id || a.name) && a.id === prior.id && a.name === prior.name;
          var there = a === m.own || a.contains(m.target) || a === m.landed
            || (a === prior ? !m.own && hidden && box && box !== a.ownerDocument.body && box.contains(m.target)
                            : !reborn && (hidden || !m.own || m.seen.indexOf(a) < 0));
          if (!there) return 'elsewhere';
          m.landed = a;
          return 'moved';
        })()
        """

    /// ページのどこかに焦点があるか。'none' = どこにも無い(打った文字はどこにも入らない)。中を読めない焦点
    /// (別オリジンの iframe・閉じた shadow root)は要素そのものが残るので 'some'
    public static let focusPresenceJavaScript = "(\(deepActiveElement)) ? 'some' : 'none'"

    /// 次に挿入してよい長さ(UTF-16 の数。"0" = 上限なし = 残り全部・"-1" = `fullRoom`・"-2" = `noFocusRoom`)を答える。`callAsyncJavaScript` の本体(引数 `starts` = 本文の最初)。
    /// **先頭の1文字だけを入れて、焦点が次の欄へ進んだかを見る**(1桁ずつ分かれた確認コード)。進まない欄には残りをまとめて入れる =
    /// 打つたびに非同期で値を書き戻す欄へ1文字ずつ入れると、前の文字までの書き戻しが後の文字を消す。
    /// 答える前にページのタイマーを1周待つ(挿入の中で積まれた setTimeout(0) の焦点の移動・書き戻しが先に済む)。
    /// 続きで焦点がどこにも無い間は maxlength によらず "-2"(欄を作り直す・焦点を外してから遅れて移すページ)
    public static let typingRoomJavaScript = """
        if (!starts) await new Promise(function (next) { setTimeout(next, 0); });
        var a = \(deepActiveElement), last = starts ? null : window.__fleetestTyping, stays = !!last && a === last;
        if (!starts && !a) return '-2';
        if (stays && last.maxLength > 0 && last.value.length >= last.maxLength) return '-1';
        window.__fleetestTyping = a;
        var typed = window.__fleetestTyped = starts ? [] : window.__fleetestTyped || [];
        if (typed[typed.length - 1] !== a) typed.push(a);
        if (!a || a.tagName !== 'INPUT') return '0';
        return stays ? String(a.maxLength > 0 ? a.maxLength - a.value.length : 0) : '1';
        """

    /// `typingRoomJavaScript` の答え: いま入れた欄が maxlength まで埋まり、焦点がまだ次へ移っていない。
    /// 呼び手は焦点が移るのを `FocusWait.waitSeconds` まで待って聞き直し、移らなければ残り全部を入れる
    public static let fullRoom = -1

    /// `typingRoomJavaScript` の答え: 続きを入れる焦点がどこにも無い。呼び手は `fullRoom` と同じだけ待ち、戻らなければ**入れない**
    /// (どこにも入らないのに挿入は成功する)
    public static let noFocusRoom = -2

    /// 文字を受けた欄(`typingRoomJavaScript` が覚えたもの)が2つ以上か。'yes' / ''
    public static let typedAcrossFieldsJavaScript = """
        (window.__fleetestTyped || []).filter(function (el, i, all) {
          return el && el.tagName === 'INPUT' && all.indexOf(el) === i;
        }).length > 1 ? 'yes' : ''
        """

    /// 焦点が、最後の1片を入れた欄(`typingRoomJavaScript` が覚えたもの)か、同じまとまり(form・無ければ入れた欄どうしの共通の親)の
    /// まだ入れていない欄(桁の足りない確認コード)にあるか。'yes' / ''
    public static let focusOnLastTypedFieldJavaScript = """
        (function () {
          var typed = window.__fleetestTyped || [], last = typed[typed.length - 1];
          var a = \(deepActiveElement), box = typed[0];
          if (!a || !last || !last.isConnected) return '';
          if (a === last) return 'yes';
          if (a.tagName !== 'INPUT' || typed.indexOf(a) >= 0) return '';
          if (a.form || last.form) return a.form === last.form ? 'yes' : '';
          while (box && !typed.every(function (el) { return box.contains(el); })) box = box.parentElement;
          return box && box !== document.body && box.contains(a) ? 'yes' : '';
        })()
        """

    /// 送ってあったページ(縦の contentOffset = `before`)が先頭(`top` = -adjustedContentInset.top)へ動いたか。1pt は丸めの誤差
    public static func jumpedToTop(from before: Double, to now: Double, top: Double) -> Bool {
        now - top <= 1 && before - now > 1
    }

    /// 焦点が欄から欄へ移りながら文字を受けた欄(`typingRoomJavaScript` が覚えたもの)の値を、受けた順に改行でつないで答える。
    /// '' = 言えない(1つの欄だけ・作り直された・同じ欄へ戻った・中を読めない)。**値は伏せ字の欄の中身も含む = 注記・失敗文へ出さない**
    public static let typedFieldsJavaScript = """
        (function () {
          var fields = window.__fleetestTyped || [];
          var known = fields.length > 1 && fields.every(function (el, i) {
            return el && el.tagName === 'INPUT' && el.isConnected && fields.indexOf(el) === i;
          });
          return known ? fields.map(function (el) { return el.value; }).join('\\n') : '';
        })()
        """

    /// 分かれた欄へ順に入れた本文の一部を、ページが捨てたか(欄の数を超えた桁)。`fields` = `typedFieldsJavaScript` の答え。
    /// 言うのは、どの欄にも英数字が残り、つなぐと打った英数字の並びから文字が抜けた形のときだけ ——
    /// そろった後に空にするページ・伏せ字や前の値を残す欄・書式の記号を捨てる欄は同じ形にならない。
    /// 抜けたのが欄の先頭の 0 だけなら言わない(月・日の "01" を "1" に整えるページ)。ただし1文字ずつの欄で最後の欄だけから
    /// 抜けた形は、欄の数を超えた桁と見分けられないので言う
    public static func droppedText(typed: String, heldIn fields: String) -> Bool {
        func plain(_ text: some StringProtocol) -> String {
            text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil).filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }
        let sent = plain(typed), held = fields.split(separator: "\n", omittingEmptySubsequences: false).map(plain)
        // かな・漢字は変換で文字数が変わる
        guard held.count > 1, held.allSatisfy({ !$0.isEmpty }),
              typed.folding(options: .widthInsensitive, locale: nil).allSatisfy(\.isASCII) else { return false }
        let kept = held.joined()
        // 0 で始まる2文字以上の値は、先頭の 0 を落とす欄のものではない
        let trimmed = "^" + held.map { $0.count > 1 && $0.hasPrefix("0") ? $0 : "0*" + $0 }.joined() + "$"
        let overflows = held.allSatisfy { $0.count == 1 } && sent.hasPrefix(held.dropLast().joined())
        if !overflows, sent.range(of: trimmed, options: .regularExpression) != nil { return false }
        var rest = sent[...]
        return kept.count < sent.count && kept.allSatisfy { character in
            guard let at = rest.firstIndex(of: character) else { return false }
            rest = rest[rest.index(after: at)...]
            return true
        }
    }

    /// 焦点の欄がページの見えている範囲に掛かっているか。'shown' / 'hidden' / ''(1行の欄でない・枠の中の欄)
    public static let focusedFieldShownJavaScript = """
        (function () {
          var a = \(deepActiveElement);
          if (!a || a.tagName !== 'INPUT' || a.ownerDocument !== document) return '';
          var r = a.getBoundingClientRect();
          return r.bottom > 0 && r.top < innerHeight ? 'shown' : 'hidden';
        })()
        """

    /// 焦点の欄のカーソルを末尾へ寄せる(叩いた点 = 値の途中に立つ)。UIKit の側からは寄せられない(WKContentView は文書の範囲を返さない)。
    /// email / number は setSelectionRange が例外になるので選択の移動で送る。どちらもページへ input を出さない
    public static let moveCursorToEndJavaScript = """
        (function () {
          var a = \(deepActiveElement);
          if (!a || a.tagName !== 'INPUT' && a.tagName !== 'TEXTAREA') return '';
          try { a.setSelectionRange(a.value.length, a.value.length); }
          catch (e) { a.ownerDocument.defaultView.getSelection().modify('move', 'forward', 'documentboundary'); }
          return 'moved';
        })()
        """

    /// `typingRoomJavaScript` の答えで本文の先頭を切り出す(0 と `fullRoom` は残り全部・`noFocusRoom` は nil)。1文字は分けない
    public static func nextPiece(of text: String, room: Int) -> String? {
        guard room != noFocusRoom else { return nil }
        guard room > 0 else { return text }
        var units = 0
        let piece = text.prefix { units += $0.utf16.count; return units <= room }
        return String(piece.isEmpty ? text.prefix(1) : piece)
    }

    /// 改行キーを送る前に、ページがそのキーと改行の書き込みをどう扱ったかを見る耳を付ける。'watching' / 'unreadable'(中を読めない焦点)。
    /// 答えは後の `returnOutcomeJavaScript` が使う
    public static let watchReturnJavaScript = """
        (function () {
          var a = \(deepActiveElement), old = window.__fleetestReturn;
          if (old) old.stop();
          window.__fleetestReturn = null;
          if (!a || a.tagName === 'IFRAME') return 'unreadable';
          var page = a.ownerDocument.defaultView, m = { key: null, press: null, target: null, before: null, wrote: false, armed: false };
          // 属性は比べない(焦点・装飾の class の付け替えは書き込みではない)
          m.read = function () {
            var t = m.target;
            return t.tagName === 'TEXTAREA' ? t.value : t.getElementsByTagName('*').length + ':' + t.textContent;
          };
          var ears = {
            keydown: function (e) { if (!m.key) { m.key = e; m.target = e.composedPath()[0]; m.before = m.read(); } },
            keypress: function (e) { if (m.key && !m.press) m.press = e; },
            // キーより前に送った本文の書き込みと、ページが自分で起こした input は数えない
            beforeinput: function (e) {
              if (!m.key || !e.isTrusted) return;
              // 'line' と答えてから改行が届くまでの間にページが自分で書いた。ここで止めないと改行が二重になる
              if (m.armed && (e.data === '\\n' || /^insert(LineBreak|Paragraph)$/.test(e.inputType)) && m.read() !== m.before) {
                e.preventDefault();
                e.stopImmediatePropagation();
                return;
              }
              m.wrote = true;
            },
            input: function (e) { if (m.key && e.isTrusted) m.wrote = true; }
          };
          Object.keys(ears).forEach(function (kind) { page.addEventListener(kind, ears[kind], true); });
          m.stop = function () { Object.keys(ears).forEach(function (kind) { page.removeEventListener(kind, ears[kind], true); }); };
          window.__fleetestReturn = m;
          return 'watching';
        })()
        """

    /// 改行キーの後: 'waiting'(まだ届いていない)/ 'line'(改行の入る欄で、ページは断らず、改行もまだ書かれていない = 入れるのは呼び手)/
    /// 'done'(入れなくてよい: 1行の欄・ページが引き取った・もう書かれた・焦点が移った・読み取り専用)/ 'gone'(ページが変わった)/
    /// 'changed'(ページがキーの後に中身を自分で変えた = Enter を断らずに自分で段落を足す・送信して空にする欄。入れると二重になる)/
    /// 'unreadable'(編集できる要素に見えない = 閉じた shadow root)。
    /// 'line' と答えたら、呼び手の改行が届く時にも中身を見直す(`watchReturnJavaScript` の beforeinput)
    /// **断ったかは届いた後のイベントで見る**(送信に使うチャットの欄は改行させない。そこへ改行を足すと人の操作と違う)
    public static let returnOutcomeJavaScript = """
        (function () {
          var m = window.__fleetestReturn;
          if (!m) return 'gone';
          if (!m.key) return 'waiting';
          var t = m.target, a = \(deepActiveElement);
          if (m.wrote || m.key.defaultPrevented || m.press && m.press.defaultPrevented || t.tagName === 'INPUT') return 'done';
          if (t.tagName !== 'TEXTAREA' && !t.isContentEditable) return 'unreadable';
          if (t.readOnly || t.disabled || a !== t && t !== t.ownerDocument.body) return 'done';
          if (m.read() !== m.before) return 'changed';
          m.armed = true;
          return 'line';
        })()
        """

    /// 耳を外す。残すと、後の打鍵の改行まで止めうる
    public static let stopWatchingReturnJavaScript = """
        (function () { var m = window.__fleetestReturn; if (m) m.stop(); window.__fleetestReturn = null; return ''; })()
        """

    /// 人に見えない欄か(大きさが無い・透明・ページの左の外へ追い出してある)。上の外は見ない(枠の中で上へ送られた普通の欄と区別できない)
    private static let unseen = """
        (function (el) {
          var r = el.getBoundingClientRect(), at = el.ownerDocument.defaultView;
          return r.width < 2 || r.height < 2 || r.right + at.scrollX <= 0 || getComputedStyle(el).opacity === '0'
            || !!el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true });
        })
        """

    /// 焦点のある要素(同じオリジンの iframe と shadow root の中まで。body は、body 自体が編集できるページのときだけ)
    private static let deepActiveElement = """
        (function () {
          var a = document.activeElement;
          while (a) {
            var inner = a.shadowRoot && a.shadowRoot.activeElement;
            if (a.tagName === 'IFRAME') { try { inner = a.contentDocument && a.contentDocument.activeElement; } catch (e) {} }
            if (!inner || inner === a) break;
            a = inner;
          }
          if (!a || a === a.ownerDocument.documentElement) return null;
          // 焦点がどこにも無いときも activeElement は body
          return a === a.ownerDocument.body && !(a.isContentEditable && a.ownerDocument.hasFocus()) ? null : a;
        })()
        """

    /// 置き直せなかったときの注記(押し間違いの原因を結果から辿れるように)
    public static let fixedBehindNote =
        "elements fixed to the page's edges may be listed where they were before the last scroll (the page had not placed them again)"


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
        /// 文の一部だけを写した物(`ElementInfo.sentencePart`)
        public var part: Bool?
        /// role "scroller"(ページの内側の、指で送れる枠)だけが持つ、まだ送れる向き。`typeName` はこの role に型を返さない =
        /// 木の組み立て(`WebViewDOM.elements`・`InAppWebViewDOM.build`)が "other" として載せる
        public var scroll: [String]?
        /// 属するいちばん内側の "scroller" の、"scroller" の中での番号(出てきた順・0 始まり)。無ければ枠の外
        public var within: Int?
        /// この枠(`within` と同じ番号)の中に書かれているが属さず、枠の中身の下に描かれている(固定の背景の絵)。ホストの木は枠の前へ並べる
        public var under: Int?
        /// この要素を中に含む載せた要素(文の全体・ボタン・リンク)の、`nodes` の中での番号。必ず自分より前。無ければ nil
        public var host: Int?
        /// 中心が枠に隠れて、枠を見えている部分へ詰めた要素の、詰める前の枠(`ElementInfo.untrimmedFrame`)。詰めていなければ nil
        public var whole: Box?
    }

    public struct Box: Decodable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
    }

    public static func decode(_ json: String) throws -> Payload {
        try JSONDecoder().decode(Payload.self, from: Data(json.utf8))
    }

    /// CSS px(visual viewport 相対)→ WKWebView のローカル座標(pt)。
    /// **ズーム時は visualViewport の offset/scale を通す**(getBoundingClientRect は
    /// レイアウトビューポート基準なので、ピンチ中は素の値だと画面上の位置とずれる)。
    /// ここから先(ローカル → 画面)は UIView.convert が担う = 親のスケール/回転も含めて正しくなる。
    public static func localRect(_ node: Node, viewport: Viewport) -> FTRect {
        localRect(x: node.x, y: node.y, width: node.width, height: node.height, viewport: viewport)
    }

    public static func localRect(x: Double, y: Double, width: Double, height: Double, viewport: Viewport) -> FTRect {
        let scale = viewport.scale > 0 ? viewport.scale : 1
        return FTRect(x: (x - viewport.offsetLeft) * scale,
                      y: (y - viewport.offsetTop) * scale,
                      width: width * scale,
                      height: height * scale)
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

    /// ページの答えが、画面のスクロール位置に追いついていないか。追いついていれば `contentOrigin` は 0 から覆いの高さ(inset)の間に収まる。
    /// ずれたまま読むと、枠は補正できても貼り付く帯・手前の物の当たりが前の位置の物で、帯の下のボタンを「見えている」と読む
    public static func isBehindScroll(origin: (x: Double, y: Double), insetX: Double, insetY: Double) -> Bool {
        origin.y < -1 || origin.y > max(insetY, 0) + 1 || origin.x < -1 || origin.x > max(insetX, 0) + 1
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

    /// 載せる要素の並びと親。`kept` = 載せる node の番号(文書の順)。送れる枠の中身を枠の直後へ寄せる(枠に属さない固定の要素の後ろの
    /// 中身が、その要素の子に読まれないように)。親は中に含む要素(`host`)、無ければ属する枠。返す親は、返した並びでの番号
    public static func nesting(_ nodes: [Node], kept: [Int]) -> [(node: Int, parent: Int?)] {
        let areas = nodes.indices.filter { nodes[$0].role == "scroller" }
        let shown = Set(kept)
        let area = { (index: Int) -> Int? in
            nodes[index].within.flatMap { areas.indices.contains($0) ? areas[$0] : nil }.flatMap { shown.contains($0) ? $0 : nil }
        }
        var inside: [Int: [Int]] = [:], beneath: [Int: [Int]] = [:]
        for index in kept {
            // 枠の中身の下に描かれた物は枠の前(`Node.under`。`WebViewDOM.elements` と同じ並び)
            if nodes[index].role != "scroller", let under = nodes[index].under, areas.indices.contains(under), shown.contains(areas[under]) {
                beneath[areas[under], default: []].append(index); continue
            }
            inside[area(index) ?? -1, default: []].append(index)
        }
        var order: [Int] = []
        func place(_ key: Int) {
            for index in inside[key] ?? [] {
                order += beneath[index] ?? []
                order.append(index)
                if nodes[index].role == "scroller" { place(index) }
            }
        }
        place(-1)
        let parents = BridgeAPI.keptParents(parents: nodes.indices.map { nodes[$0].host ?? area($0) }, order: order)
        return zip(order, parents).map { (node: $0, parent: $1) }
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
        case "progress": return "Other"   // XCUITest の progressIndicator も Other に畳まれる
        default: return nil
        }
    }
}

extension ElementInfo {
    /// DOM が答えた「まだ送れる向き」を、Android のブリッジの申告(`scrollActions`・`scrollAxis`)と同じ形で載せる
    mutating func declareScroll(_ directions: [String]) {
        scrollable = !directions.isEmpty
        guard !directions.isEmpty else { scrollActions = nil; scrollAxis = nil; return }
        var actions: [String] = []
        if directions.contains("up") || directions.contains("left") { actions.append("backward") }
        if directions.contains("down") || directions.contains("right") { actions.append("forward") }
        scrollActions = actions + directions
        let vertical = directions.contains { $0 == "up" || $0 == "down" }, horizontal = directions.contains { $0 == "left" || $0 == "right" }
        scrollAxis = vertical == horizontal ? nil : vertical ? "vertical" : "horizontal"
    }
}
