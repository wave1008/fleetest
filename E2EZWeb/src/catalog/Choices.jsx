import { useEffect, useRef, useState } from "react";
import { PLAIN, UI } from "../ui.js";
import { Section } from "./Catalog.jsx";
import "./Choices.css";

const cx = (...names) => names.filter(Boolean).join(" ");

/** ネイティブのチェック1つ。設定していない版は div と四角の色だけ */
function Box({ id, checked, mixed, disabled, onChange, children, cls }) {
  const input = useRef(null);
  useEffect(() => { if (input.current) input.current.indeterminate = !!mixed; }, [mixed]);
  if (PLAIN) return (
    <div id={id} className={cx("ch-line", cls, disabled && "ch-off")} onClick={disabled ? undefined : () => onChange(!checked)}>
      <span className={cx("ch-fake", checked && "on", mixed && "mixed")} /><span>{children}</span>
    </div>
  );
  return (
    <label className={cx("ch-line", cls, disabled && "ch-off")}>
      <input ref={input} id={id} type="checkbox" checked={checked} disabled={disabled} onChange={(e) => onChange(e.target.checked)} />
      <span>{children}</span>
    </label>
  );
}

function Checks({ report }) {
  const [mail, setMail] = useState(false);
  const [done, setDone] = useState(false);
  return (
    <Section title="チェックボックス">
      <Box id="chk_mail" checked={mail} onChange={(on) => { setMail(on); report(`mail:${on}`); }}>お得な情報をメールで受け取る</Box>
      <Box id="chk_done" checked disabled>宿泊約款を確認済み</Box>
      <Box id="chk_locked" checked={false} disabled>領収書を郵送する(準備中)</Box>
      <Box id="chk_parking" checked={done} onChange={(on) => { setDone(on); report(`parking:${on}`); }} cls="ch-pill">駐車場を使う</Box>
    </Section>
  );
}

const EXTRAS = [["breakfast", "朝食"], ["dinner", "夕食"], ["shuttle", "駅からの送迎"]];
function SelectAll({ report }) {
  const [on, setOn] = useState(["breakfast"]);
  const all = on.length === EXTRAS.length;
  const apply = (next) => { setOn(next); report(`extras:${EXTRAS.map(([k]) => k).filter((k) => next.includes(k)).join("+") || "none"}`); };
  return (
    <Section title="まとめて選ぶ(3状態)">
      <Box id="chk_all" checked={all} mixed={!all && on.length > 0} onChange={() => apply(all ? [] : EXTRAS.map(([k]) => k))} cls="ch-head">追加の内容をすべて選ぶ</Box>
      <div className="ch-indent">
        {EXTRAS.map(([key, label]) => (
          <Box key={key} id={`chk_${key}`} checked={on.includes(key)} onChange={(v) => apply(v ? [...on, key] : on.filter((k) => k !== key))}>{label}</Box>
        ))}
      </div>
    </Section>
  );
}

// 設定の行: 名前が左・切り替えが右端。作り方を3つ(label で包む checkbox / button role=switch / input role=switch)
function Switches({ report }) {
  const [state, setState] = useState({ push: true, sms: false, quiet: false, dark: false });
  const flip = (key) => { const next = !state[key]; setState({ ...state, [key]: next }); report(`switch:${key}:${next}`); };
  const track = (key) => <span className={cx("ch-track", state[key] && "on")} aria-hidden="true"><span /></span>;
  return (
    <Section title="切り替えスイッチ">
      {PLAIN ? (
        <>
          <div id="sw_push" className="ch-setting" onClick={() => flip("push")}><span>プッシュ通知</span>{track("push")}</div>
          <div className="ch-setting still"><span>SMS で連絡を受ける</span><div id="sw_sms" className="ch-tap" onClick={() => flip("sms")}>{track("sms")}</div></div>
          <div id="sw_quiet" className="ch-setting" onClick={() => flip("quiet")}><span>夜間は知らせない</span>{track("quiet")}</div>
        </>
      ) : (
        <>
          <label className="ch-setting"><span>プッシュ通知</span>
            <input id="sw_push" className="ch-switch" type="checkbox" role="switch" checked={state.push} onChange={() => flip("push")} />
          </label>
          <div className="ch-setting still"><span id="sw_sms_name">SMS で連絡を受ける</span>
            <button type="button" id="sw_sms" className="ch-tap" role="switch" aria-checked={state.sms} aria-labelledby="sw_sms_name" onClick={() => flip("sms")}>{track("sms")}</button>
          </div>
          <label className="ch-setting"><span>夜間は知らせない</span>
            <input id="sw_quiet" className="sr-only" type="checkbox" role="switch" checked={state.quiet} onChange={() => flip("quiet")} />
            {track("quiet")}
          </label>
        </>
      )}
      {PLAIN
        ? <div id="sw_dark" className={cx("ch-onoff", state.dark && "on")} onClick={() => flip("dark")}>{state.dark ? "ON" : "OFF"}<i />画面を暗くする</div>
        : <button type="button" id="sw_dark" className={cx("ch-onoff", state.dark && "on")} role="switch" aria-checked={state.dark} aria-label="画面を暗くする" onClick={() => flip("dark")}>{state.dark ? "ON" : "OFF"}<i />画面を暗くする</button>}
    </Section>
  );
}

const MEALS = [["none", "食事なし"], ["breakfast", "朝食のみ"], ["both", "朝夕2食"]];
const PLANS = [["std", "スタンダード", "庭側の和室", "12,800円"], ["view", "眺望プラン", "富士山側の洋室", "18,400円"], ["suite", "離れのスイート", "露天風呂付き", "32,000円"]];
const SMOKE = [["no", "禁煙"], ["yes", "喫煙"]];

function Radios({ report }) {
  const [plan, setPlan] = useState("std");
  const [smoke, setSmoke] = useState("no");
  const [bed, setBed] = useState("twin");
  return (
    <Section title="ラジオ">
      <UI.Radios name="meal" text="お食事" options={MEALS} onValue={(v) => report(`meal:${v}`)} />
      <p className="ch-label">プラン(カード型)</p>
      <div className="ch-cards" {...(PLAIN ? {} : { role: "radiogroup", "aria-label": "プラン" })}>
        {PLANS.map(([key, name, note, price]) => {
          const body = <><span className="ch-card-main"><strong>{name}</strong><small>{note}</small></span><span className="ch-price">{price}</span></>;
          const pick = () => { setPlan(key); report(`plan:${key}`); };
          return PLAIN
            ? <div key={key} id={`plan_${key}`} className={cx("ch-card", plan === key && "on")} onClick={pick}><span className="ch-dot" />{body}</div>
            : <label key={key} className={cx("ch-card", plan === key && "on")}><input id={`plan_${key}`} type="radio" name="plan" className="sr-only" checked={plan === key} onChange={pick} /><span className="ch-dot" aria-hidden="true" />{body}</label>;
        })}
      </div>
      <p className="ch-label">お部屋の喫煙</p>
      <div className="ch-segment" {...(PLAIN ? {} : { role: "radiogroup", "aria-label": "お部屋の喫煙" })}>
        {SMOKE.map(([key, label]) => {
          const pick = () => { setSmoke(key); report(`smoke:${key}`); };
          return PLAIN
            ? <div key={key} id={`smoke_${key}`} className={cx("ch-seg", smoke === key && "on")} onClick={pick}>{label}</div>
            : <label key={key} className={cx("ch-seg", smoke === key && "on")}><input id={`smoke_${key}`} type="radio" name="smoke" className="sr-only" checked={smoke === key} onChange={pick} />{label}</label>;
        })}
      </div>
      <p className="ch-label">ベッドの形(ARIA の部品)</p>
      <div className="ch-segment" {...(PLAIN ? {} : { role: "radiogroup", "aria-label": "ベッドの形" })}>
        {[["twin", "ツイン"], ["double", "ダブル"]].map(([key, label]) => (
          <div key={key} id={`bed_${key}`} className={cx("ch-seg", bed === key && "on")} {...(PLAIN ? {} : { role: "radio", "aria-checked": bed === key, tabIndex: bed === key ? 0 : -1 })}
            onClick={() => { setBed(key); report(`bed:${key}`); }}>{label}</div>
        ))}
      </div>
    </Section>
  );
}

const AREAS = [["関東", ["東京", "箱根", "日光"]], ["関西", ["京都", "大阪", "有馬"]]];
const SERVICES = ["大浴場", "サウナ", "ラウンジ"];
function NativeSelects({ report }) {
  const [area, setArea] = useState("東京");
  const [night, setNight] = useState("1泊");
  const [services, setServices] = useState(["サウナ"]);
  const areaSelect = (
    <select id="sel_area" className="ch-select" value={area} onChange={(e) => { setArea(e.target.value); report(`area:${e.target.value}`); }}>
      {AREAS.map(([group, list]) => <optgroup key={group} label={group}>{list.map((v) => <option key={v}>{v}</option>)}</optgroup>)}
    </select>
  );
  const nightSelect = (
    <select id="sel_night" className="ch-select" value={night} onChange={(e) => { setNight(e.target.value); report(`night:${e.target.value}`); }} {...(PLAIN ? {} : { "aria-label": "泊数" })}>
      {["1泊", "2泊", "3泊"].map((v) => <option key={v}>{v}</option>)}
    </select>
  );
  const multi = (
    <select id="sel_services" className="ch-multi" multiple size="3" value={services}
      onChange={(e) => { const next = [...e.target.selectedOptions].map((o) => o.value); setServices(next); report(`services:${next.join("+") || "none"}`); }}>
      {SERVICES.map((v) => <option key={v}>{v}</option>)}
    </select>
  );
  const Name = PLAIN ? "div" : "label";
  return (
    <Section title="ブラウザの選択欄">
      <Name className="ch-field">エリア{areaSelect}</Name>
      <div className="ch-field"><span aria-hidden="true">泊数</span>{nightSelect}</div>
      <Name className="ch-field">使いたい設備(複数){multi}</Name>
    </Section>
  );
}

const TIMES = ["15:00", "16:00", "17:00", "18:00"];
function Listbox({ report }) {
  const [open, setOpen] = useState(false);
  const [value, setValue] = useState("選んでください");
  const pick = (v) => { setValue(v); setOpen(false); report(`arrival:${v}`); };
  return (
    <Section title="自作の選択リスト">
      <p className="ch-label" id="lb_name">到着予定の時刻</p>
      {PLAIN
        ? <div id="lb_arrival" className="ch-trigger" onClick={() => setOpen(!open)}>{value}</div>
        : <button type="button" id="lb_arrival" className="ch-trigger" aria-haspopup="listbox" aria-expanded={open} aria-labelledby="lb_name lb_arrival" onClick={() => setOpen(!open)}>{value}</button>}
      {open && (
        <div className="ch-list" {...(PLAIN ? {} : { role: "listbox", "aria-labelledby": "lb_name" })}>
          {TIMES.map((v) => (
            <div key={v} id={`opt_${v.slice(0, 2)}`} className={cx("ch-option", v === value && "on")} {...(PLAIN ? {} : { role: "option", "aria-selected": v === value, tabIndex: -1 })} onClick={() => pick(v)}>{v}</div>
          ))}
        </div>
      )}
    </Section>
  );
}

const STATIONS = ["新宿駅", "新横浜駅", "品川駅", "京都駅", "新大阪駅"];
function Combo({ report }) {
  const [text, setText] = useState("");
  const [open, setOpen] = useState(false);
  const found = STATIONS.filter((s) => s.includes(text));
  const pick = (v) => { setText(v); setOpen(false); report(`station:${v}`); };
  return (
    <Section title="絞り込める選択">
      <p className="ch-label" id="combo_name">出発する駅</p>
      <input id="combo_station" className="ch-input" type="text" placeholder="駅名の一部を入力" autoComplete="off" value={text}
        onChange={(e) => { setText(e.target.value); setOpen(true); }} onFocus={() => setOpen(true)}
        {...(PLAIN ? {} : { role: "combobox", "aria-expanded": open, "aria-controls": "combo_list", "aria-labelledby": "combo_name", "aria-autocomplete": "list" })} />
      {open && (
        <div id="combo_list" className="ch-list" {...(PLAIN ? {} : { role: "listbox", "aria-labelledby": "combo_name" })}>
          {found.map((v) => <div key={v} className="ch-option" {...(PLAIN ? {} : { role: "option", "aria-selected": v === text })} onClick={() => pick(v)}>{v}</div>)}
          {found.length === 0 && <div className="ch-empty">該当する駅がありません</div>}
        </div>
      )}
    </Section>
  );
}

const TAGS = ["家族旅行", "記念日", "一人旅", "出張", "ペット連れ"];
function Tags({ report }) {
  const [picked, setPicked] = useState(["一人旅"]);
  const apply = (next) => { setPicked(next); report(`tags:${TAGS.filter((t) => next.includes(t)).join("+") || "none"}`); };
  const flip = (t) => apply(picked.includes(t) ? picked.filter((v) => v !== t) : [...picked, t]);
  return (
    <Section title="複数選ぶタグ">
      <div className="ch-tags" {...(PLAIN ? {} : { role: "listbox", "aria-label": "旅の目的", "aria-multiselectable": true })}>
        {TAGS.map((t) => (
          <div key={t} className={cx("ch-tag", picked.includes(t) && "on")} {...(PLAIN ? {} : { role: "option", "aria-selected": picked.includes(t), tabIndex: 0 })} onClick={() => flip(t)}>{t}</div>
        ))}
      </div>
      <p className="ch-label">選んだタグ</p>
      <div className="ch-chosen">
        {picked.map((t) => (
          <span key={t} className="ch-chip">{t}
            {PLAIN
              ? <span className="ch-remove" onClick={() => flip(t)}>×</span>
              : <button type="button" className="ch-remove" aria-label={`${t}を取り消す`} onClick={() => flip(t)}>×</button>}
          </span>
        ))}
        {picked.length === 0 && <span className="ch-empty">まだありません</span>}
      </div>
    </Section>
  );
}

const STAR = "M12 3l2.7 5.6 6.1.8-4.5 4.3 1.1 6.1-5.4-3-5.4 3 1.1-6.1-4.5-4.3 6.1-.8z";
const Star = () => <svg width="32" height="32" viewBox="0 0 24 24" aria-hidden="true"><path d={STAR} /></svg>;
function Rating({ report }) {
  const [clean, setClean] = useState(0);
  const [meal, setMeal] = useState(3);
  const stars = [1, 2, 3, 4, 5];
  return (
    <Section title="星の評価">
      <p className="ch-label">清潔さ</p>
      <div className="ch-stars" {...(PLAIN ? {} : { role: "radiogroup", "aria-label": "清潔さ" })}>
        {stars.map((n) => {
          const pick = () => { setClean(n); report(`clean:${n}`); };
          const cls = cx("ch-star", n <= clean && "on");
          return PLAIN
            ? <div key={n} id={`star_${n}`} className={cls} onClick={pick}><Star /></div>
            : <label key={n} className={cls}><input id={`star_${n}`} className="sr-only" type="radio" name="clean" checked={clean === n} onChange={pick} /><Star /><span className="sr-only">星{n}つ</span></label>;
        })}
      </div>
      <p className="ch-label">お料理</p>
      <div className="ch-stars">
        {stars.map((n) => {
          const pick = () => { setMeal(n); report(`food:${n}`); };
          const cls = cx("ch-star", n <= meal && "on");
          return PLAIN
            ? <div key={n} id={`food_${n}`} className={cls} onClick={pick}><Star /></div>
            : <button type="button" key={n} id={`food_${n}`} className={cls} aria-label={`お料理に${n}点`} aria-pressed={meal === n} onClick={pick}><Star /></button>;
        })}
        <span className="ch-score">{meal}.0</span>
      </div>
    </Section>
  );
}

const COLORS = [["ai", "藍色", "#1f4478"], ["matsu", "松葉色", "#1f6a4d"], ["shu", "朱色", "#ab3522"], ["koji", "柑子色", "#e39a4a"]];
function Swatches({ report }) {
  const [yukata, setYukata] = useState("ai");
  const [towel, setTowel] = useState("matsu");
  return (
    <Section title="色見本">
      <p className="ch-label">浴衣の色</p>
      <div className="ch-swatches" {...(PLAIN ? {} : { role: "radiogroup", "aria-label": "浴衣の色" })}>
        {COLORS.map(([key, name, color]) => {
          const pick = () => { setYukata(key); report(`yukata:${key}`); };
          return PLAIN
            ? <div key={key} id={`yukata_${key}`} className={cx("ch-swatch", yukata === key && "on")} style={{ background: color }} onClick={pick} />
            : <input key={key} id={`yukata_${key}`} type="radio" name="yukata" className="ch-swatch" style={{ background: color }} aria-label={name} checked={yukata === key} onChange={pick} />;
        })}
      </div>
      <p className="ch-label">タオルの色</p>
      <div className="ch-swatches">
        {COLORS.map(([key, name, color]) => {
          const pick = () => { setTowel(key); report(`towel:${key}`); };
          const cls = cx("ch-swatch", towel === key && "on");
          return PLAIN
            ? <div key={key} id={`towel_${key}`} className={cls} style={{ background: color }} onClick={pick} />
            : <button type="button" key={key} id={`towel_${key}`} className={cls} style={{ background: color }} aria-label={`タオルは${name}`} aria-pressed={towel === key} onClick={pick} />;
        })}
      </div>
    </Section>
  );
}

const THUMB = "M7 11v9H4v-9zM7 11l4-7a2 2 0 0 1 2.5 2L12.8 10H19a2 2 0 0 1 2 2.3l-1.2 6A2 2 0 0 1 17.8 20H7";
function Thumbs({ report }) {
  const [vote, setVote] = useState("");
  const button = (key, label) => {
    const pick = () => { const next = vote === key ? "" : key; setVote(next); report(`vote:${next || "none"}`); };
    const body = <><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" aria-hidden="true" className={key === "bad" ? "ch-flip" : ""}><path d={THUMB} /></svg>{label}</>;
    const cls = cx("ch-vote", vote === key && "on");
    return PLAIN
      ? <div id={`vote_${key}`} className={cls} onClick={pick}>{body}</div>
      : <button type="button" id={`vote_${key}`} className={cls} aria-pressed={vote === key} onClick={pick}>{body}</button>;
  };
  return (
    <Section title="良い・悪い">
      <p className="ch-label">この案内は役に立ちましたか</p>
      <div className="ch-votes">{button("good", "役に立った")}{button("bad", "立たなかった")}</div>
    </Section>
  );
}

function Agree({ report }) {
  const [on, setOn] = useState(false);
  const [terms, setTerms] = useState(false);
  const flip = () => { setOn(!on); report(`agree:${!on}`); };
  const open = (e) => { e.preventDefault(); e.stopPropagation(); setTerms(true); report("terms:open"); };
  return (
    <Section title="同意のチェックと文中のリンク">
      {PLAIN ? (
        <div id="chk_agree" className="ch-line" onClick={flip}>
          <span className={cx("ch-fake", on && "on")} />
          <span><span id="link_terms" className="anchor" onClick={open}>利用規約</span>と個人情報の扱いに同意する</span>
        </div>
      ) : (
        <label className="ch-line">
          <input id="chk_agree" type="checkbox" checked={on} onChange={flip} />
          <span><a id="link_terms" href="#terms" onClick={open}>利用規約</a>と個人情報の扱いに同意する</span>
        </label>
      )}
      {terms && <p className="ch-terms">利用規約: 予約の変更と取り消しは宿泊日の3日前まで無料です。</p>}
    </Section>
  );
}

// 隠した input + 見た目の label。隠し方を2つ(透明 / display:none)
function HiddenInputs({ report }) {
  const [early, setEarly] = useState(false);
  const [late, setLate] = useState(false);
  const part = (id, value, set, label, how) => {
    const flip = () => { set(!value); report(`${id}:${!value}`); };
    const face = <><span className={cx("ch-face", value && "on")} aria-hidden="true">✓</span><span>{label}</span></>;
    return PLAIN
      ? <div id={id} className="ch-line" onClick={flip}>{face}</div>
      : <label className="ch-line" htmlFor={id}><input id={id} className={how} type="checkbox" checked={value} onChange={flip} />{face}</label>;
  };
  return (
    <Section title="見た目を作り直したチェック">
      {part("chk_early", early, setEarly, "早めのチェックインを希望", "ch-ghost")}
      {part("chk_late", late, setLate, "遅めのチェックアウトを希望", "ch-none")}
    </Section>
  );
}

export function Choices({ report }) {
  return (
    <div className="ch-page">
      {[Checks, SelectAll, Switches, Radios, NativeSelects, Listbox, Combo, Tags, Rating, Swatches, Thumbs, Agree, HiddenInputs].map((Part, i) => <Part key={i} report={report} />)}
    </div>
  );
}
