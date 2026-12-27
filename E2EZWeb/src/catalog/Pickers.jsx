import { useEffect, useRef, useState } from "react";
import { PLAIN, UI } from "../ui.js";
import { Section } from "./Catalog.jsx";
import "./Pickers.css";

/** 設定した版だけに付ける属性(role・aria-*・tabIndex 等)。Overlays / Gestures も使う */
export const aria = (props) => (PLAIN ? {} : props);
/** 押せる物。設定した版は <button>、設定していない版は <div>。見た目は className だけで決める */
export function Tap({ children, className = "", onClick, disabled, label, id, style, buttonRef, ...rest }) {
  if (PLAIN) {
    const { onPointerDown, onPointerUp, onPointerMove, onPointerCancel, onPointerLeave, onContextMenu, onDoubleClick } = rest;
    return <div id={id} style={style} ref={buttonRef} className={`tap ${className}${disabled ? " off" : ""}`} onClick={disabled ? undefined : onClick}
      {...{ onPointerDown, onPointerUp, onPointerMove, onPointerCancel, onPointerLeave, onContextMenu, onDoubleClick }}>{children}</div>;
  }
  return <button type="button" id={id} style={style} ref={buttonRef} className={`tap ${className}`} onClick={onClick} disabled={disabled} aria-label={label} {...rest}>{children}</button>;
}

const WEEK = ["日", "月", "火", "水", "木", "金", "土"];
const FULL = [6, 13, 20, 27];
/** 2027年3月を基準にした月めくり(今日の日付は使わない) */
function Calendar({ report }) {
  const [offset, setOffset] = useState(0);
  const [picked, setPicked] = useState(null);
  const first = new Date(2027, 2 + offset, 1);
  const year = first.getFullYear(), month = first.getMonth();
  const lead = first.getDay(), length = new Date(year, month + 1, 0).getDate();
  const cells = Array.from({ length: Math.ceil((lead + length) / 7) * 7 }, (_, i) => new Date(year, month, i - lead + 1));
  const rows = Array.from({ length: cells.length / 7 }, (_, i) => cells.slice(i * 7, i * 7 + 7));
  const Tbl = PLAIN ? "div" : "table", Head = PLAIN ? "div" : "thead", Body = PLAIN ? "div" : "tbody", Row = PLAIN ? "div" : "tr", Th = PLAIN ? "div" : "th", Td = PLAIN ? "div" : "td";
  const iso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
  return (
    <div id="pk_cal" className="pk-cal">
      <div className="pk-cal-head">
        <Tap id="pk_cal_prev" className="pk-round" label="前の月" onClick={() => setOffset(offset - 1)}>‹</Tap>
        <div id="pk_cal_month" className="pk-month" {...aria({ "aria-live": "polite" })}>{`${year}年${month + 1}月`}</div>
        <Tap id="pk_cal_next" className="pk-round" label="次の月" onClick={() => setOffset(offset + 1)}>›</Tap>
      </div>
      <Tbl className="pk-table" {...aria({ "aria-labelledby": "pk_cal_month" })}>
        <Head className="pk-thead"><Row className="pk-row">{WEEK.map((w) => <Th key={w} className="pk-th" {...aria({ scope: "col" })}>{w}</Th>)}</Row></Head>
        <Body className="pk-tbody">
          {rows.map((row) => (
            <Row key={iso(row[0])} className="pk-row">
              {row.map((d) => {
                const out = d.getMonth() !== month;
                const full = !out && offset === 0 && FULL.includes(d.getDate());
                const key = iso(d);
                return (
                  <Td key={key} className="pk-td">
                    <Tap id={`pk_day_${key}`} className={`pk-day${out ? " out" : ""}${full ? " full" : ""}${picked === key ? " on" : ""}`} disabled={full}
                      label={`${d.getMonth() + 1}月${d.getDate()}日${full ? " 満室" : ""}`} {...aria({ "aria-pressed": picked === key })}
                      onClick={() => { setPicked(key); if (out) setOffset((d.getFullYear() - 2027) * 12 + d.getMonth() - 2); report(`day:${key}`); }}>
                      <span className="pk-num">{d.getDate()}</span>{full && <span className="pk-mark">満室</span>}
                    </Tap>
                  </Td>
                );
              })}
            </Row>
          ))}
        </Body>
      </Tbl>
    </div>
  );
}

/** 宿泊の期間。1回目で始め、2回目で終わり */
function Range({ report }) {
  const [[from, to], setRange] = useState([null, null]);
  const days = Array.from({ length: 14 }, (_, i) => i + 5);   // 2027年4月5日(月)から2週間
  const pick = (d) => {
    if (from === null || to !== null || d <= from) { setRange([d, null]); report(`checkin:4/${d}`); }
    else { setRange([from, d]); report(`stay:4/${from}-4/${d}`); }
  };
  return (
    <>
      <div id="pk_range_text" className="pk-summary">{from === null ? "泊まる日を選んでください" : to === null ? `4/${from} から(帰る日を選んでください)` : `4/${from} から 4/${to} まで ${to - from}泊`}</div>
      <div className="pk-range" {...aria({ role: "group", "aria-label": "宿泊する期間" })}>
        {days.map((d) => {
          const end = d === from || d === to, mid = to !== null && d > from && d < to;
          return <Tap key={d} id={`pk_stay_${d}`} className={`pk-stay${end ? " on" : ""}${mid ? " mid" : ""}`} {...aria({ "aria-pressed": end || mid })} onClick={() => pick(d)}>{`4/${d}`}</Tap>;
        })}
      </div>
    </>
  );
}

const SLOTS = ["10:00", "10:30", "11:00", "11:30", "13:00", "13:30", "14:00", "14:30", "15:00"];
/** 時間帯の枠。設定した版は見えない radio に span を重ねる(実サイトで普通の形) */
function Slots({ report }) {
  const [picked, setPicked] = useState(null);
  const pick = (t) => { setPicked(t); report(`slot:${t}`); };
  const id = (t) => `pk_slot_${t.replace(":", "")}`;
  return (
    <div className="pk-slots" {...aria({ role: "radiogroup", "aria-label": "到着の時間帯" })}>
      {SLOTS.map((t) => {
        const full = t === "11:30" || t === "14:00";
        const face = <span className="pk-slot-face">{t}<small>{full ? "満" : "空き"}</small></span>;
        const cls = `pk-slot${picked === t ? " on" : ""}${full ? " off" : ""}`;
        return PLAIN
          ? <div key={t} id={id(t)} className={cls} onClick={full ? undefined : () => pick(t)}>{face}</div>
          : <label key={t} className={cls}><input id={id(t)} type="radio" name="pk_slot" disabled={full} onChange={() => pick(t)} />{face}</label>;
      })}
    </div>
  );
}

function Stepper({ id, text, note, initial, min, max, onValue }) {
  const [n, setN] = useState(initial);
  const set = (next) => { setN(next); onValue(next); };
  return (
    <div className="pk-stepper" {...aria({ role: "group", "aria-label": text })}>
      <div className="pk-stepper-name">{text}<small>{note}</small></div>
      <Tap id={`${id}_minus`} className="pk-round" label={`${text}を減らす`} disabled={n <= min} onClick={() => set(n - 1)}>−</Tap>
      <span id={`${id}_value`} className="pk-count" {...aria({ role: "status" })}>{n}</span>
      <Tap id={`${id}_plus`} className="pk-round" label={`${text}を増やす`} disabled={n >= max} onClick={() => set(n + 1)}>+</Tap>
    </div>
  );
}

/** 自作のつまみ(input を使わない)。押す・引く・矢印キー */
function CustomSlider({ report }) {
  const [value, setValue] = useState(30);
  const track = useRef(null), dragging = useRef(false);
  const set = (next) => { const v = Math.min(100, Math.max(0, Math.round(next / 5) * 5)); if (v !== value) { setValue(v); report(`distance:${v}`); } };
  const at = (e) => { const r = track.current.getBoundingClientRect(); set(((e.clientX - r.left) / r.width) * 100); };
  return (
    <div className="pk-slider-row">
      <div className="pk-label-line"><span>駅からの距離</span><strong id="pk_cslider_value">{`${value / 10} km 以内`}</strong></div>
      <div ref={track} className="pk-track"
        onPointerDown={(e) => { dragging.current = true; try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* 合成の操作 */ } at(e); }}
        onPointerMove={(e) => dragging.current && at(e)} onPointerUp={() => { dragging.current = false; }} onPointerCancel={() => { dragging.current = false; }}>
        <div className="pk-fill" style={{ width: `${value}%` }} />
        <div id="pk_cslider" className="pk-thumb" style={{ left: `${value}%` }}
          {...aria({ role: "slider", tabIndex: 0, "aria-label": "駅からの距離", "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": value, "aria-valuetext": `${value / 10} km 以内`,
            onKeyDown: (e) => { const step = { ArrowRight: 5, ArrowUp: 5, ArrowLeft: -5, ArrowDown: -5 }[e.key]; if (step) { e.preventDefault(); set(value + step); } } })} />
      </div>
    </div>
  );
}

/** つまみ2つ。range を2本重ねる */
function DualRange({ report }) {
  const [[low, high], set] = useState([8000, 30000]);
  const change = (l, h) => { set([l, h]); report(`price:${l}-${h}`); };
  const pct = (v) => ((v - 0) / 50000) * 100;
  return (
    <div className="pk-slider-row">
      <div className="pk-label-line"><span>料金の幅</span><strong id="pk_dual_value">{`¥${low.toLocaleString("en-US")} 〜 ¥${high.toLocaleString("en-US")}`}</strong></div>
      <div className="pk-dual">
        <div className="pk-dual-bar"><div className="pk-fill" style={{ left: `${pct(low)}%`, width: `${pct(high) - pct(low)}%` }} /></div>
        <input id="pk_min" type="range" min="0" max="50000" step="1000" value={low} onChange={(e) => change(Math.min(+e.target.value, high), high)} {...aria({ "aria-label": "料金の下限" })} />
        <input id="pk_max" type="range" min="0" max="50000" step="1000" value={high} onChange={(e) => change(low, Math.max(+e.target.value, low))} {...aria({ "aria-label": "料金の上限" })} />
      </div>
    </div>
  );
}

const RATINGS = ["こだわらない", "3.0以上", "3.5以上", "4.0以上", "4.5以上"];
function TickSlider({ report }) {
  const [v, setV] = useState(0);
  return (
    <div className="pk-slider-row">
      <div className="pk-label-line"><span>口コミの点</span><strong id="pk_tick_value">{RATINGS[v]}</strong></div>
      <input id="pk_tick" type="range" min="0" max="4" step="1" value={v} list="pk_tick_marks" onChange={(e) => { setV(+e.target.value); report(`rating:${RATINGS[+e.target.value]}`); }}
        {...aria({ "aria-label": "口コミの点", "aria-valuetext": RATINGS[v] })} />
      <datalist id="pk_tick_marks">{RATINGS.map((_, i) => <option key={i} value={i} />)}</datalist>
      <div className="pk-ticks" {...aria({ "aria-hidden": true })}>{["なし", "3.0", "3.5", "4.0", "4.5"].map((t) => <span key={t}>{t}</span>)}</div>
    </div>
  );
}

const ROW = 44;
/** 縦に回す列。中央の帯に止まった行が選んだ値 */
function Drum({ id, name, items, initial, onValue }) {
  const [index, setIndex] = useState(initial);
  const box = useRef(null), timer = useRef(0), current = useRef(initial);
  useEffect(() => { box.current.scrollTop = initial * ROW; return () => clearTimeout(timer.current); }, []);
  const settle = () => {
    clearTimeout(timer.current);
    timer.current = setTimeout(() => {
      const next = Math.min(items.length - 1, Math.max(0, Math.round(box.current.scrollTop / ROW)));
      setIndex(next);
      if (next !== current.current) { current.current = next; onValue(items[next]); }
    }, 150);
  };
  const go = (i) => box.current.scrollTo({ top: i * ROW, behavior: "smooth" });
  return (
    <div id={id} ref={box} className="pk-drum" onScroll={settle}
      {...aria({ role: "listbox", tabIndex: 0, "aria-label": name, "aria-activedescendant": `${id}_${index}`,
        onKeyDown: (e) => { const step = { ArrowDown: 1, ArrowUp: -1 }[e.key]; if (step) { e.preventDefault(); go(index + step); } } })}>
      <div className="pk-drum-pad" />
      {items.map((v, i) => <div key={v} id={`${id}_${i}`} className={`pk-drum-row${i === index ? " on" : ""}`} onClick={() => go(i)} {...aria({ role: "option", "aria-selected": i === index })}>{v}</div>)}
      <div className="pk-drum-pad" />
    </div>
  );
}

/** 読み取り専用の欄を押すと候補が開く */
function PopupField({ report }) {
  const [open, setOpen] = useState(false);
  const [value, setValue] = useState("");
  const input = <input id="pk_pop" readOnly value={value} placeholder="押して選ぶ" onClick={() => setOpen(!open)}
    {...aria({ role: "combobox", "aria-expanded": open, "aria-controls": "pk_pop_list", "aria-label": "送迎の時刻", onKeyDown: (e) => { if (e.key === "Enter") setOpen(!open); if (e.key === "Escape") setOpen(false); } })} />;
  return (
    <div className="pk-pop">
      <div>送迎の時刻</div>
      {input}
      {open && (
        <div id="pk_pop_list" className="pk-pop-list" {...aria({ role: "listbox", "aria-label": "送迎の時刻の候補" })}>
          {["午後3時の便", "午後4時の便", "午後5時の便"].map((v) => <div key={v} className={`pk-pop-option${v === value ? " on" : ""}`} onClick={() => { setValue(v); setOpen(false); report(`shuttle:${v}`); }} {...aria({ role: "option", "aria-selected": v === value, tabIndex: 0 })}>{v}</div>)}
        </div>
      )}
    </div>
  );
}

const ROOMS = [["washitsu", "和室", "○△×○○"], ["youshitsu", "洋室", "○○○△×"], ["hanare", "離れ", "×△○×△"]];
const DATES = ["5/1", "5/2", "5/3", "5/4", "5/5"];
const STATE = { "○": "空きあり", "△": "残りわずか", "×": "満室" };
/** 日付×部屋の空き表。記号だけのマスを押す */
function Vacancy({ report }) {
  const [picked, setPicked] = useState(null);
  const Tbl = PLAIN ? "div" : "table", Head = PLAIN ? "div" : "thead", Body = PLAIN ? "div" : "tbody", Row = PLAIN ? "div" : "tr", Th = PLAIN ? "div" : "th", Td = PLAIN ? "div" : "td";
  return (
    <Tbl id="pk_vacancy" className="pk-table pk-vacancy">
      {!PLAIN && <caption className="sr-only">部屋ごとの空き状況</caption>}
      <Head className="pk-thead"><Row className="pk-row"><Th className="pk-th">部屋</Th>{DATES.map((d) => <Th key={d} className="pk-th" {...aria({ scope: "col" })}>{d}</Th>)}</Row></Head>
      <Body className="pk-tbody">
        {ROOMS.map(([key, name, marks]) => (
          <Row key={key} className="pk-row">
            <Th className="pk-th" {...aria({ scope: "row" })}>{name}</Th>
            {[...marks].map((m, i) => (
              <Td key={i} className="pk-td">
                <Tap id={`pk_vac_${key}_${i + 1}`} className={`pk-vac${m === "×" ? " full" : ""}${picked === `${key}${i}` ? " on" : ""}`} disabled={m === "×"}
                  label={`${name} ${DATES[i]} ${STATE[m]}`} {...aria({ "aria-pressed": picked === `${key}${i}` })}
                  onClick={() => { setPicked(`${key}${i}`); report(`vacancy:${name}/${DATES[i]}`); }}>{m}</Tap>
              </Td>
            ))}
          </Row>
        ))}
      </Body>
    </Tbl>
  );
}

function LinkedPrice({ report }) {
  const [text, setText] = useState("12000");
  const value = Math.min(50000, Math.max(0, Number(text) || 0));
  return (
    <>
      <label className="pk-price">予算の上限(円)
        <input id="pk_price" type="text" inputMode="numeric" value={text} onChange={(e) => { const t = e.target.value.replace(/\D/g, ""); setText(t); report(`budget:${t}`); }} />
      </label>
      <input id="pk_price_range" type="range" min="0" max="50000" step="1000" value={value} onChange={(e) => { setText(e.target.value); report(`budget:${e.target.value}`); }} {...aria({ "aria-label": "予算の上限のつまみ" })} />
    </>
  );
}

export function Pickers({ report }) {
  const on = (name) => (value) => report(`${name}:${value}`);
  return (
    <div className="pk">
      <Section title="端末の日付と時刻">
        <UI.Input id="pk_date" text="到着日" type="date" onValue={on("date")} />
        <UI.Input id="pk_time" text="到着時刻" type="time" onValue={on("time")} />
        <UI.Input id="pk_datetime" text="出発の日時" type="datetime-local" onValue={on("datetime")} />
        <UI.Input id="pk_month" text="対象の月" type="month" onValue={on("month")} />
        <UI.Input id="pk_week" text="対象の週" type="week" onValue={on("week")} />
      </Section>
      <Section title="カレンダー"><Calendar report={report} /></Section>
      <Section title="宿泊する期間"><Range report={report} /></Section>
      <Section title="空き状況の表"><Vacancy report={report} /></Section>
      <Section title="到着の時間帯"><Slots report={report} /></Section>
      <Section title="人数">
        <Stepper id="pk_adult" text="大人" note="中学生以上" initial={2} min={1} max={6} onValue={on("adult")} />
        <Stepper id="pk_child" text="子供" note="小学生まで" initial={0} min={0} max={4} onValue={on("child")} />
      </Section>
      <Section title="つまみ">
        <div className="pk-slider-row">
          <UI.Input id="pk_slider" text="部屋の広さ" type="range" min="10" max="80" step="5" defaultValue="25" onValue={on("size")} />
        </div>
        <CustomSlider report={report} />
        <DualRange report={report} />
        <TickSlider report={report} />
      </Section>
      <Section title="予算の直接入力"><LinkedPrice report={report} /></Section>
      <Section title="回して選ぶ">
        <div className="pk-drums">
          <Drum id="pk_drum_hour" name="夕食の時" items={["17時", "18時", "19時", "20時", "21時"]} initial={1} onValue={on("hour")} />
          <Drum id="pk_drum_min" name="夕食の分" items={["00分", "15分", "30分", "45分"]} initial={0} onValue={on("minute")} />
        </div>
      </Section>
      <Section title="生年月日">
        <div className="pk-birth">
          <UI.Select id="pk_year" text="年" options={["1980年", "1985年", "1990年", "1995年", "2000年"]} initial="1990年" onValue={on("year")} />
          <UI.Select id="pk_mon" text="月" options={Array.from({ length: 12 }, (_, i) => `${i + 1}月`)} onValue={on("mon")} />
          <UI.Select id="pk_dayno" text="日" options={Array.from({ length: 31 }, (_, i) => `${i + 1}日`)} onValue={on("dayno")} />
        </div>
      </Section>
      <Section title="欄を押して選ぶ"><PopupField report={report} /></Section>
    </div>
  );
}
