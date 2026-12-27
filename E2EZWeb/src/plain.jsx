// アクセシビリティを設定していない版の部品。実アプリでよくある「div にクリックを付けただけ」の作り。
// role・aria-*・<label>・alt・title・見出し・フォーカスの扱いを**足さない**(例外は NamelessButton と HiddenByMistake だけ。probe-dom.swift が数える)
import { useState } from "react";
import { useNavigate } from "react-router-dom";

export const Header = ({ inert, ...rest }) => <div {...rest} />;
export const Nav = ({ name, inert, ...rest }) => <div {...rest} />;
export const Main = ({ inert, ...rest }) => <div {...rest} />;
export const Title = ({ children }) => <div id="page_title" className="title">{children}</div>;
export const Status = (props) => <span {...props} />;
/** disabled は色だけ */
export const Button = ({ className = "", disabled, onClick, id, children }) => (
  <div id={id} className={`btn ${className}${disabled ? " off" : ""}`} onClick={disabled ? undefined : onClick}>{children}</div>
);
export function Link({ to, id, children }) {
  const navigate = useNavigate();
  return <div id={id} className="link" onClick={() => navigate(to)}>{children}</div>;
}
export const Anchor = ({ id, href, newWindow, children }) => (
  <span id={id} className="anchor" onClick={() => (newWindow ? window.open(href) : window.location.assign(href))}>{children}</span>
);
/** 名前も id も無い(画像の照合か位置でしか指せない) */
export const IconButton = ({ kind, onClick, children }) => <div className={`btn icon ${kind}`} onClick={onClick}>{children}</div>;
/** 名前も id も無いが、<button> なので枠は読める */
export const NamelessButton = ({ kind, onClick, children }) => <button className={`btn icon ${kind}`} onClick={onClick}>{children}</button>;
/** 設定の誤り: 見えて押せるのに aria-hidden が付いている */
export const HiddenByMistake = ({ id, onClick, children }) => <div id={id} className="btn" aria-hidden="true" onClick={onClick}>{children}</div>;
export const Photo = ({ name, ...rest }) => <img {...rest} />;
export const Frame = ({ name, ...rest }) => <iframe {...rest} />;
export const SpokenOnly = () => null;

/** 欄の名前は隣の文字だけ(結び付いていない)。placeholderOnly は隣の文字も無く、入力すると手掛かりが消える */
export const Input = ({ text, naming, placeholderOnly, autoComplete, onValue, ...rest }) => (
  <div className="field">{!placeholderOnly && <span>{text}</span>}<input placeholder={placeholderOnly ? text : undefined} onChange={(e) => onValue(e.target.value)} {...rest} /></div>
);
export const TextArea = ({ text, onValue, ...rest }) => <div className="field"><span>{text}</span><textarea rows="3" onChange={(e) => onValue(e.target.value)} {...rest} /></div>;
/** 選択肢も div。開くまで DOM に無い */
export function Select({ id, text, options, onValue }) {
  const [value, setValue] = useState(options[0]);
  const [open, setOpen] = useState(false);
  return (
    <div className="field"><span>{text}</span>
      <div id={id} className="btn" onClick={() => setOpen(!open)}>{value}</div>
      {open && options.map((v) => <div key={v} className="option" onClick={() => { setOpen(false); if (v !== value) { setValue(v); onValue(v); } }}>{v}</div>)}
    </div>
  );
}
/** 状態は四角の色だけ(DOM には class しか無い) */
export function Check({ id, text, onValue }) {
  const [on, setOn] = useState(false);
  return <div id={id} className="row" onClick={() => { setOn(!on); onValue(!on); }}><span className={`box${on ? " on" : ""}`} />{text}</div>;
}
export function Radios({ text, options, onValue }) {
  const [picked, setPicked] = useState(null);
  return (
    <div className="field"><div>{text}</div>
      {options.map(([value, label]) => (
        <div key={value} id={`radio_${value}`} className="row" onClick={() => { if (value !== picked) { setPicked(value); onValue(value); } }}><span className={`box round${picked === value ? " on" : ""}`} />{label}</div>
      ))}
    </div>
  );
}
export function Tabs({ tabs }) {
  const [selected, setSelected] = useState(0);
  return (
    <>
      <div>{tabs.map(([key, label], i) => <div key={key} id={`tab_${key}`} className={`btn tab${i === selected ? " on" : ""}`} onClick={() => setSelected(i)}>{label}</div>)}</div>
      <div id="tab_panel">{`tab=${tabs[selected][0]}`}</div>
    </>
  );
}
