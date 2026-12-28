import { useEffect, useRef, useState } from "react";
import { PLAIN } from "../ui.js";
import { Section } from "./Catalog.jsx";
import { aria, Tap } from "./Pickers.jsx";
import "./Gestures.css";

/** 指(マウス)の引きを追う。move/end へは始点からの差 */
function useDrag(move, end) {
  const start = useRef(null);
  const delta = (e) => [e.clientX - start.current.x, e.clientY - start.current.y];
  const finish = (e, cancelled) => {
    if (!start.current) return;
    const [dx, dy] = delta(e), key = start.current.key;
    start.current = null;
    end(dx, dy, key, e, cancelled);
  };
  return (key) => ({
    onPointerDown: (e) => {
      start.current = { x: e.clientX, y: e.clientY, key };
      try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* 合成の操作 */ }
    },
    onPointerMove: (e) => { if (start.current) move(...delta(e), start.current.key, e); },
    onPointerUp: (e) => finish(e, false),
    onPointerCancel: (e) => finish(e, true),
  });
}

const PLANS = [["asa", "朝食つきプラン"], ["yu", "貸切風呂プラン"], ["haya", "早割プラン"]];
/** 左へ払うと削除。裏に削除ボタンがある */
function SwipeRows({ report }) {
  const [rows, setRows] = useState(PLANS);
  const [offset, setOffset] = useState({});
  const [edit, setEdit] = useState(false);
  const base = useRef({});
  const remove = (key) => { setRows((r) => r.filter(([k]) => k !== key)); setOffset({}); report(`delete:${key}`); };
  const drag = useDrag(
    (dx, dy, key, e) => setOffset({ [key]: Math.min(0, Math.max(-Math.max(320, (e.currentTarget.offsetWidth || 0) * 0.7), (base.current[key] || 0) + dx)) }),
    (dx, dy, key, e, cancelled) => {
      const x = (base.current[key] || 0) + dx;
      // 払い切って消すのは行の半分を越えたとき(幅の決め打ちにすると、広い画面では少しの払いで消える)
      if (!cancelled && x < -Math.max(200, e.currentTarget.offsetWidth * 0.55)) { base.current = {}; remove(key); return; }
      const rest = x < -48 ? -96 : 0;
      base.current = { [key]: rest };
      setOffset({ [key]: rest });
    });
  return (
    <>
      <div className="gs-bar">
        <span>左へ払うと削除できます</span>
        <Tap id="gs_edit" className="gs-btn" onClick={() => { setEdit(!edit); setOffset({}); base.current = {}; }} {...aria({ "aria-pressed": edit })}>{edit ? "編集を終える" : "一覧を編集"}</Tap>
      </div>
      <div id="gs_swipe" className="gs-list" {...aria({ role: "list" })}>
        {rows.map(([key, name]) => (
          <div key={key} className="gs-swipe" {...aria({ role: "listitem" })}>
            <Tap id={`gs_del_${key}`} className="gs-behind" label={`${name}を削除`} onClick={() => remove(key)}>削除</Tap>
            <div id={`gs_row_${key}`} className="gs-front" style={{ transform: `translateX(${offset[key] || 0}px)` }} {...drag(key)}>
              <span>{name}</span>
              {edit && <Tap id={`gs_edit_del_${key}`} className="gs-mini gs-danger" label={`${name}を消す`} onPointerDown={(e) => e.stopPropagation()} onClick={() => remove(key)}>消す</Tap>}
            </div>
          </div>
        ))}
        {rows.length === 0 && <div className="gs-empty">プランはありません</div>}
      </div>
    </>
  );
}

const ROWH = 56;
/** つまみを持って上下に運ぶ。↑↓ でも動く */
function Sortable({ report }) {
  const [rows, setRows] = useState(["和室", "洋室", "離れ", "特別室"]);
  const [drag, setDrag] = useState(null);
  const moveTo = (name, to) => {
    const from = rows.indexOf(name);
    if (to === from || to < 0 || to >= rows.length) return;
    const next = rows.filter((r) => r !== name);
    next.splice(to, 0, name);
    setRows(next);
    report(`sort:${next.join(",")}`);
  };
  const handlers = useDrag(
    (dx, dy, name) => setDrag({ name, dy }),
    (dx, dy, name, e, cancelled) => {
      setDrag(null);
      if (!cancelled) moveTo(name, Math.max(0, Math.min(rows.length - 1, rows.indexOf(name) + Math.round(dy / ROWH))));
    });
  return (
    <div id="gs_sort" className="gs-list" {...aria({ role: "list", "aria-label": "部屋の希望の順" })}>
      {rows.map((name, i) => (
        <div key={name} id={`gs_sort_${name}`} className={`gs-sort${drag?.name === name ? " lifted" : ""}`} style={drag?.name === name ? { transform: `translateY(${drag.dy}px)` } : undefined} {...aria({ role: "listitem" })}>
          <div id={`gs_grip_${name}`} className="gs-grip" {...handlers(name)} {...aria({ role: "button", tabIndex: 0, "aria-label": `${name}を並べ替える`, onKeyDown: (e) => { const step = { ArrowUp: -1, ArrowDown: 1 }[e.key]; if (step) { e.preventDefault(); moveTo(name, i + step); } } })}>
            <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true"><path stroke="currentColor" strokeWidth="2" strokeLinecap="round" d="M5 7h14M5 12h14M5 17h14" /></svg>
          </div>
          <span className="gs-name">{name}</span>
          <Tap id={`gs_up_${name}`} className="gs-mini" label={`${name}を上へ`} disabled={i === 0} onClick={() => moveTo(name, i - 1)}>↑</Tap>
          <Tap id={`gs_down_${name}`} className="gs-mini" label={`${name}を下へ`} disabled={i === rows.length - 1} onClick={() => moveTo(name, i + 1)}>↓</Tap>
        </div>
      ))}
    </div>
  );
}

const WISHES = ["温泉", "朝食", "駐車場"];
/** 札を枠へ運ぶ。札を押してから枠を押しても入る */
function DropInto({ report }) {
  const [inside, setInside] = useState([]);
  const [held, setHeld] = useState(null);
  const [moving, setMoving] = useState(null);
  const zone = useRef(null);
  const put = (name) => { setInside((v) => (v.includes(name) ? v : [...v, name])); setHeld(null); report(`drop:${name}`); };
  const drag = useDrag(
    (dx, dy, name) => setMoving({ name, dx, dy }),
    (dx, dy, name, e, cancelled) => {
      setMoving(null);
      if (cancelled) return;
      if (Math.hypot(dx, dy) < 8) { setHeld((h) => (h === name ? null : name)); return; }
      const r = zone.current.getBoundingClientRect();
      if (e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom) put(name);
    });
  return (
    <>
      <div className="gs-chips">
        {WISHES.filter((w) => !inside.includes(w)).map((w) => (
          <Tap key={w} id={`gs_chip_${w}`} className={`gs-chip${held === w ? " on" : ""}`} {...drag(w)} style={moving?.name === w ? { transform: `translate(${moving.dx}px, ${moving.dy}px)`, zIndex: 3 } : undefined}
            {...aria({ "aria-pressed": held === w, onKeyDown: (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); setHeld(w); } } })}>{w}</Tap>
        ))}
      </div>
      <div id="gs_zone" ref={zone} className={`gs-zone${held ? " ready" : ""}`} onClick={() => held && put(held)}
        {...aria({ role: "group", "aria-label": "希望の条件", tabIndex: 0, onKeyDown: (e) => { if (e.key === "Enter" && held) put(held); } })}>
        <div className="gs-zone-title">希望の条件(ここへ運ぶ)</div>
        {inside.map((w) => <span key={w} className="gs-tag">{w}</span>)}
      </div>
    </>
  );
}

function Presses({ report }) {
  const [hold, setHold] = useState(false);
  const [down, setDown] = useState(false);
  const [keep, setKeep] = useState(false);
  const timer = useRef(0), lastTap = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);
  const cancel = () => clearTimeout(timer.current);
  const tap = (e) => {
    if (e.timeStamp - lastTap.current < 400) { lastTap.current = 0; report("double:liked"); }
    else lastTap.current = e.timeStamp;
  };
  const press = (on) => { if (on === down) return; setDown(on); report(`press:${on ? "down" : "up"}`); };
  return (
    <>
      <div className="gs-row">
        <Tap id="gs_hold" className="gs-pad" onPointerDown={() => { setHold(false); cancel(); timer.current = setTimeout(() => { setHold(true); report("hold:done"); }, 600); }}
          onPointerUp={cancel} onPointerCancel={cancel} onPointerLeave={cancel} onContextMenu={(e) => e.preventDefault()}>{hold ? "長押しできました" : "長押しする"}</Tap>
        <Tap id="gs_hold_alt" className="gs-btn" onClick={() => { setHold(true); report("hold:done"); }}>長押しの代わり</Tap>
      </div>
      <div className="gs-row">
        <Tap id="gs_double" className="gs-pad" onClick={tap}>二度押しでいいね</Tap>
        <Tap id="gs_double_alt" className="gs-btn" onClick={() => report("double:liked")}>いいねする</Tap>
      </div>
      <div className="gs-row">
        <Tap id="gs_press" className="gs-pad" onPointerDown={() => press(true)} onPointerUp={() => press(false)} onPointerCancel={() => press(false)} onPointerLeave={() => press(false)} onContextMenu={(e) => e.preventDefault()}>押している間だけ料金を表示</Tap>
        <Tap id="gs_keep" className="gs-btn" onClick={() => setKeep(!keep)} {...aria({ "aria-pressed": keep })}>{keep ? "料金を隠す" : "料金を出したままにする"}</Tap>
      </div>
      <div id="gs_secret" className={`gs-secret${down || keep ? " show" : ""}`}>会員料金 ¥14,800</div>
    </>
  );
}

const SLIDES = [["/room.svg", "客室"], ["/area-kyoto.svg", "庭の眺め"], ["/room.svg", "大浴場"]];
function Carousel({ report }) {
  const [index, setIndex] = useState(0);
  const strip = useRef(null), timer = useRef(0), current = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);
  const go = (i) => strip.current.scrollTo({ left: i * strip.current.clientWidth, behavior: "smooth" });
  const onScroll = () => {
    clearTimeout(timer.current);
    timer.current = setTimeout(() => {
      const i = Math.round(strip.current.scrollLeft / strip.current.clientWidth);
      setIndex(i);
      if (i !== current.current) { current.current = i; report(`slide:${i + 1}`); }
    }, 120);
  };
  return (
    <div id="gs_carousel" className="gs-carousel" {...aria({ role: "region", "aria-roledescription": "カルーセル", "aria-label": "宿の写真" })}>
      <div className="gs-stage">
        <div ref={strip} className="gs-strip" onScroll={onScroll} {...aria({ tabIndex: 0 })}>
          {SLIDES.map(([src, name], i) => (
            <div key={name} className="gs-slide" {...aria({ role: "group", "aria-label": `${i + 1} / ${SLIDES.length}` })}>
              <img src={src} draggable={false} {...aria({ alt: name })} /><span className="gs-caption">{name}</span>
            </div>
          ))}
        </div>
        <Tap id="gs_prev" className="gs-arrow left" label="前の写真" disabled={index === 0} onClick={() => go(index - 1)}>‹</Tap>
        <Tap id="gs_next" className="gs-arrow right" label="次の写真" disabled={index === SLIDES.length - 1} onClick={() => go(index + 1)}>›</Tap>
      </div>
      <div className="gs-dots">
        {SLIDES.map(([, name], i) => <Tap key={name} id={`gs_dot_${i + 1}`} className={`gs-dot${i === index ? " on" : ""}`} label={`${i + 1}枚目へ`} {...aria({ "aria-current": i === index })} onClick={() => go(i)} />)}
      </div>
    </div>
  );
}

function PullRefresh({ report }) {
  const [count, setCount] = useState(0);
  const [pull, setPull] = useState(0);
  const [busy, setBusy] = useState(false);
  const box = useRef(null), from = useRef(null), dist = useRef(0), timer = useRef(0);
  const refresh = () => {
    setBusy(true);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => { setBusy(false); setCount((c) => { report(`refresh:${c + 1}`); return c + 1; }); }, 800);
  };
  const start = (y) => { from.current = box.current.scrollTop <= 0 ? y : null; dist.current = 0; };
  const move = (y) => { if (from.current !== null) { dist.current = Math.max(0, Math.min(90, (y - from.current) * .6)); setPull(dist.current); } };
  const end = () => { if (from.current !== null && dist.current >= 50) refresh(); from.current = null; dist.current = 0; setPull(0); };
  useEffect(() => {
    // 端で下へ引いたときだけ既定の動きを止める(React の touch は passive なので自分で付ける)
    const element = box.current;
    const touchStart = (e) => start(e.touches[0].clientY);
    const touchMove = (e) => { move(e.touches[0].clientY); if (dist.current > 0 && e.cancelable) e.preventDefault(); };
    element.addEventListener("touchstart", touchStart, { passive: true });
    element.addEventListener("touchmove", touchMove, { passive: false });
    element.addEventListener("touchend", end);
    element.addEventListener("touchcancel", end);
    return () => {
      clearTimeout(timer.current);
      element.removeEventListener("touchstart", touchStart); element.removeEventListener("touchmove", touchMove);
      element.removeEventListener("touchend", end); element.removeEventListener("touchcancel", end);
    };
  }, []);
  return (
    <>
      <div className="gs-bar"><span id="gs_updated">{`更新した回数 ${count}`}</span><Tap id="gs_refresh" className="gs-btn" onClick={refresh}>新着を読み直す</Tap></div>
      <div id="gs_pull" ref={box} className="gs-pull"
        onPointerDown={(e) => e.pointerType === "mouse" && start(e.clientY)} onPointerMove={(e) => e.pointerType === "mouse" && move(e.clientY)}
        onPointerUp={(e) => e.pointerType === "mouse" && end()} onPointerLeave={(e) => e.pointerType === "mouse" && end()}
        {...aria({ role: "region", "aria-label": "新着の一覧", tabIndex: 0, "aria-busy": busy })}>
        <div className="gs-pull-head" style={{ height: busy ? 40 : pull * .6 }}>{busy ? "読み込んでいます" : pull >= 50 ? "離すと更新" : "引いて更新"}</div>
        {Array.from({ length: 8 }, (_, i) => <div key={i} className="gs-news">{`新着 ${count * 8 + i + 1}件目の宿`}</div>)}
      </div>
    </>
  );
}

function Signature({ report }) {
  const canvas = useRef(null), drawing = useRef(false), drawn = useRef(false);
  const [signed, setSigned] = useState(false);
  const [typed, setTyped] = useState("");
  const point = (e) => { const c = canvas.current, r = c.getBoundingClientRect(); return [(e.clientX - r.left) * (c.width / r.width), (e.clientY - r.top) * (c.height / r.height)]; };
  const down = (e) => {
    try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* 合成の操作 */ }
    drawing.current = true; drawn.current = false;
    const g = canvas.current.getContext("2d");
    g.lineWidth = 4; g.lineCap = "round"; g.lineJoin = "round"; g.strokeStyle = "#1b2433";
    g.beginPath(); g.moveTo(...point(e));
  };
  const move = (e) => { if (!drawing.current) return; const g = canvas.current.getContext("2d"); g.lineTo(...point(e)); g.stroke(); drawn.current = true; };
  const up = () => { if (!drawing.current) return; drawing.current = false; if (drawn.current) { setSigned(true); report("sign:drawn"); } };
  const clear = () => { canvas.current.getContext("2d").clearRect(0, 0, 800, 280); setSigned(false); report("sign:cleared"); };
  return (
    <>
      <canvas id="gs_sign" ref={canvas} className="gs-sign" width="800" height="280" onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} {...aria({ role: "img", "aria-label": "署名の欄" })} />
      <div className="gs-bar"><span id="gs_sign_state">{signed ? "署名があります" : "指で署名してください"}</span><Tap id="gs_sign_clear" className="gs-btn" onClick={clear}>書き直す</Tap></div>
      <label className="gs-typed">手書きの代わりに名前を入力
        <input id="gs_sign_name" type="text" value={typed} onChange={(e) => { setTyped(e.target.value); report(`sign:${e.target.value}`); }} />
      </label>
    </>
  );
}

/** 2枚を重ね、中央の線を左右に動かして比べる */
function Compare({ report }) {
  const [pos, setPos] = useState(50);
  const box = useRef(null), dragging = useRef(false);
  const set = (v) => { const n = Math.min(100, Math.max(0, Math.round(v))); setPos(n); report(`compare:${n}`); };
  const at = (e) => { const r = box.current.getBoundingClientRect(); set(((e.clientX - r.left) / r.width) * 100); };
  return (
    <>
      <div id="gs_compare" ref={box} className="gs-compare"
        onPointerDown={(e) => { dragging.current = true; try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* 合成の操作 */ } at(e); }}
        onPointerMove={(e) => dragging.current && at(e)} onPointerUp={() => { dragging.current = false; }} onPointerCancel={() => { dragging.current = false; }}>
        <div className="gs-after"><span>改装の後</span></div>
        <div className="gs-before" style={{ clipPath: `inset(0 ${100 - pos}% 0 0)` }}><span>改装の前</span></div>
        <div id="gs_divider" className="gs-divider" style={{ left: `${pos}%` }}
          {...aria({ role: "slider", tabIndex: 0, "aria-label": "比べる線", "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": pos,
            onKeyDown: (e) => { const step = { ArrowRight: 5, ArrowLeft: -5 }[e.key]; if (step) { e.preventDefault(); set(pos + step); } } })}><i /></div>
      </div>
      <div className="gs-row gs-center">
        {[["before", "前だけ見る", 100], ["half", "半分ずつ", 50], ["after", "後だけ見る", 0]].map(([k, text, v]) => <Tap key={k} id={`gs_compare_${k}`} className="gs-btn" onClick={() => set(v)}>{text}</Tap>)}
      </div>
    </>
  );
}

/** 2本指かボタンで拡大縮小する図。拡大中は1本指で動かせる */
function ZoomMap({ report }) {
  const [view, setView] = useState({ scale: 1, x: 0, y: 0 });
  const points = useRef(new Map()), pinch = useRef(null), view0 = useRef(view);
  view0.current = view;
  const clamp = (s) => Math.min(3, Math.max(1, Math.round(s * 10) / 10));
  const apply = (scale, x, y) => {
    const s = clamp(scale), limit = 150 * (s - 1);
    const next = { scale: s, x: Math.max(-limit, Math.min(limit, x)), y: Math.max(-limit / 2, Math.min(limit / 2, y)) };
    view0.current = next;
    setView(next);
  };
  const zoom = (s) => { apply(s, view.x, view.y); report(`zoom:${clamp(s)}`); };
  const spread = () => { const [a, b] = [...points.current.values()]; return Math.hypot(a.x - b.x, a.y - b.y); };
  const down = (e) => {
    try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* 合成の操作 */ }
    points.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    if (points.current.size === 2) pinch.current = { distance: spread(), scale: view0.current.scale };
  };
  const move = (e) => {
    const before = points.current.get(e.pointerId);
    if (!before) return;
    points.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const v = view0.current;
    if (points.current.size === 2 && pinch.current) apply(pinch.current.scale * (spread() / pinch.current.distance), v.x, v.y);
    else if (points.current.size === 1) apply(v.scale, v.x + e.clientX - before.x, v.y + e.clientY - before.y);
  };
  const up = (e) => {
    points.current.delete(e.pointerId);
    if (pinch.current && points.current.size < 2) { pinch.current = null; report(`zoom:${view0.current.scale}`); }
  };
  return (
    <>
      <div id="gs_map" className="gs-map" onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} {...aria({ role: "group", "aria-label": "周辺の地図" })}>
        <svg viewBox="0 0 360 200" style={{ transform: `translate(${view.x}px, ${view.y}px) scale(${view.scale})` }} {...aria({ role: "img", "aria-label": "宿と駅の地図" })}>
          <rect width="360" height="200" fill="#e6f0e4" />
          <path d="M0 140 C90 110 160 180 360 120" stroke="#a8cbe8" strokeWidth="22" fill="none" />
          <path d="M20 0 L110 200 M0 60 L360 80 M250 0 L220 200" stroke="#fff" strokeWidth="9" fill="none" />
          <circle cx="96" cy="66" r="9" fill="#1f4478" /><text x="96" y="52" textAnchor="middle" fontSize="12" fill="#1b2433">駅</text>
          <circle cx="232" cy="90" r="9" fill="#ab3522" /><text x="232" y="112" textAnchor="middle" fontSize="12" fill="#1b2433">宿</text>
          <text x="232" y="122" textAnchor="middle" fontSize="5" fill="#566074">駅から歩いて6分</text>
        </svg>
      </div>
      <div className="gs-row gs-center">
        <Tap id="gs_zoom_out" className="gs-round" label="縮小" disabled={view.scale <= 1} onClick={() => zoom(view.scale - .5)}>−</Tap>
        <span id="gs_zoom_value" className="gs-zoom-value">{`${Math.round(view.scale * 100)}%`}</span>
        <Tap id="gs_zoom_in" className="gs-round" label="拡大" disabled={view.scale >= 3} onClick={() => zoom(view.scale + .5)}>+</Tap>
      </div>
    </>
  );
}

/** つまみを右端まで運ぶと確定する */
function SlideToBook({ report }) {
  const [x, setX] = useState(0);
  const [done, setDone] = useState(false);
  const track = useRef(null);
  const max = () => track.current.clientWidth - 60;
  const finish = () => { setDone(true); setX(max()); report("slide-book:done"); };
  const drag = useDrag(
    (dx) => { if (!done) setX(Math.max(0, Math.min(max(), dx))); },
    (dx, dy, key, e, cancelled) => { if (done) return; if (!cancelled && dx >= max() * .9) finish(); else setX(0); });
  return (
    <>
      <div ref={track} className={`gs-slide-track${done ? " done" : ""}`}>
        <span className="gs-slide-text">{done ? "予約を受け付けました" : "右へ運んで予約を確定"}</span>
        <div id="gs_knob" className="gs-knob" style={{ transform: `translateX(${x}px)` }} {...drag("knob")}
          {...aria({ role: "button", tabIndex: 0, "aria-label": "右へ運んで予約を確定", onKeyDown: (e) => { if (e.key === "Enter") finish(); } })}>››</div>
      </div>
      <div className="gs-row">
        <Tap id="gs_book_alt" className="gs-btn" disabled={done} onClick={finish}>押して確定する</Tap>
        <Tap id="gs_book_reset" className="gs-btn" onClick={() => { setDone(false); setX(0); report("slide-book:reset"); }}>最初に戻す</Tap>
      </div>
    </>
  );
}

const GUIDE_ROWS = Array.from({ length: 20 }, (_, i) => `館内のご案内 ${i + 1}`);
/** 送りを自前で作る一覧。枠は overflow:hidden で、中身を transform で動かす(scrollTop は常に 0) */
function OwnList({ report }) {
  const frame = useRef(null);
  const body = useRef(null);
  const y = useRef(0);
  const [end, setEnd] = useState("top");
  useEffect(() => {
    const el = frame.current;
    let from = null, last = "top";
    const move = (e) => {
      if (from === null) return;
      e.preventDefault();
      const min = el.clientHeight - body.current.offsetHeight;
      const next = Math.max(min, Math.min(0, from.y + e.touches[0].clientY - from.touch));
      y.current = next;
      body.current.style.transform = `translateY(${next}px)`;
      const at = next <= min ? "bottom" : next >= 0 ? "top" : "middle";
      if (at === "bottom" && last !== at) report("own-list:bottom");
      last = at;
      setEnd(at);
    };
    const start = (e) => { from = { touch: e.touches[0].clientY, y: y.current }; };
    const stop = () => { from = null; };
    el.addEventListener("touchstart", start, { passive: true });
    el.addEventListener("touchmove", move, { passive: false });
    el.addEventListener("touchend", stop);
    el.addEventListener("touchcancel", stop);
    return () => {
      el.removeEventListener("touchstart", start);
      el.removeEventListener("touchmove", move);
      el.removeEventListener("touchend", stop);
      el.removeEventListener("touchcancel", stop);
    };
  }, []);
  return (
    <>
      <div id="gs_own_list" className="gs-own-list" ref={frame} {...aria({ role: "region", "aria-label": "館内のご案内" })}>
        <div ref={body}>{GUIDE_ROWS.map((t, i) => <div key={t} id={`gs_own_${i + 1}`} className="gs-own-row">{t}</div>)}</div>
      </div>
      <div className="gs-row"><span id="gs_own_state">{{ top: "先頭です", middle: "途中です", bottom: "末尾です" }[end]}</span></div>
    </>
  );
}

export function Gestures({ report }) {
  return (
    <div className={`gs${PLAIN ? " plain" : ""}`}>
      <Section title="払って消す"><SwipeRows report={report} /></Section>
      <Section title="並べ替える"><Sortable report={report} /></Section>
      <Section title="運んで入れる"><DropInto report={report} /></Section>
      <Section title="押し方"><Presses report={report} /></Section>
      <Section title="横に送る写真"><Carousel report={report} /></Section>
      <Section title="引いて更新"><PullRefresh report={report} /></Section>
      <Section title="署名"><Signature report={report} /></Section>
      <Section title="写真を比べる"><Compare report={report} /></Section>
      <Section title="拡大できる地図"><ZoomMap report={report} /></Section>
      <Section title="運んで確定"><SlideToBook report={report} /></Section>
      <Section title="自前で送る一覧"><OwnList report={report} /></Section>
    </div>
  );
}
