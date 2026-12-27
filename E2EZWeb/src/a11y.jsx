// 正しく設定した版の部品。通常の画面は WCAG 2.2 AA(scripts/probe-dom.sh が axe で見る)
import { useEffect, useRef, useState } from "react";
import { Link as RouterLink, NavLink } from "react-router-dom";

export const Header = (props) => <header {...props} />;
export const Nav = ({ name, ...rest }) => <nav aria-label={name} {...rest} />;
export const Main = (props) => <main {...props} />;
export const Title = ({ children }) => <h1 id="page_title" className="title" tabIndex={-1}>{children}</h1>;
export const Status = (props) => <span role="status" {...props} />;
export const Button = ({ className = "", ...rest }) => <button className={`btn ${className}`} {...rest} />;
/** 画面の切り替え(読み込み直さない) */
export const Link = (props) => <NavLink className="link" {...props} />;
/** 見た目がボタンのリンク */
export const ButtonLink = ({ className = "", ...rest }) => <RouterLink className={`btn ${className}`} {...rest} />;
/** 読み込み直すリンク */
export const Anchor = ({ newWindow, ...rest }) => <a {...rest} {...(newWindow ? { target: "_blank", rel: "opener" } : {})} />;
export const IconButton = ({ name, kind, children, ...rest }) => <button className={`btn icon ${kind}`} aria-label={name} {...rest}><span aria-hidden="true">{children}</span></button>;
export const NamelessButton = IconButton;
export const HiddenByMistake = Button;
export const Photo = ({ name, ...rest }) => <img alt={name} {...rest} />;
export const Frame = ({ name, ...rest }) => <iframe title={name} {...rest} />;
/** 読み上げ専用の文(画面には出ない) */
export const SpokenOnly = (props) => <p className="sr-only" {...props} />;

/** 欄の下の誤りの文。欄とは aria-describedby で結ぶ */
const FieldError = ({ id, error }) => (error ? <p id={`${id}_error`} className="error">{error}</p> : null);
const invalid = (id, error) => (error ? { "aria-invalid": true, "aria-describedby": `${id}_error` } : {});
/** error を渡す欄は、誤りが無くても(null)同じ枠で包む(途中で枠が変わると欄が作り直されて入力が消える) */
const withError = (id, error, field) => (error === undefined ? field : <div>{field}<FieldError id={id} error={error} /></div>);

/** naming = 名前の付け方。どれも画面の文字と名前が同じ */
export function Input({ id, text, naming = "label", placeholderOnly, onValue, error, ...rest }) {
  const input = { id, onChange: (e) => onValue(e.target.value), ...invalid(id, error), ...rest };
  if (naming === "aria-label") return <div><span aria-hidden="true">{text}</span><input aria-label={text} {...input} /></div>;
  if (naming === "aria-labelledby") return <div><span id={`${id}_name`}>{text}</span><input aria-labelledby={`${id}_name`} {...input} /></div>;
  return withError(id, error, <label>{text}<input {...input} /></label>);
}
export const TextArea = ({ text, onValue, ...rest }) => <label>{text}<textarea rows="3" onChange={(e) => onValue(e.target.value)} {...rest} /></label>;
export const Select = ({ id, text, options, initial = options[0], onValue, error }) => withError(id, error,
  <label>{text}<select id={id} defaultValue={initial} onChange={(e) => onValue(e.target.value)} {...invalid(id, error)}>{options.map((v) => <option key={v}>{v}</option>)}</select></label>
);
export function Check({ id, text, custom, initial, onValue, error }) {
  const input = <input id={id} type="checkbox" defaultChecked={initial} onChange={(e) => onValue(e.target.checked)} {...invalid(id, error)} />;
  if (!custom) return withError(id, error, <label>{input}{text}</label>);
  // 罠: 見た目は span、押す相手は上に重ねた透明の input(実アプリで普通の作り。見えなくても押せるのが正しい)
  return withError(id, error, <label className="custom">{input}<span className="box" aria-hidden="true" />{text}</label>);
}
export const Radios = ({ name, text, options, onValue }) => (
  <fieldset><legend>{text}</legend>
    {options.map(([value, label]) => <label key={value}><input id={`radio_${value}`} type="radio" name={name} onChange={() => onValue(value)} />{label}</label>)}
  </fieldset>
);

/** WAI-ARIA のタブ。矢印キーで移り、Tab キーでは選択中の1つにだけ止まる */
export function Tabs({ text, tabs }) {
  // tabs = [key, 名前, 中身?]。中身の無いタブは tab=<key> を出す
  const [selected, setSelected] = useState(0);
  const buttons = useRef([]);
  const move = (e) => {
    const step = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!step) return;
    const next = (selected + step + tabs.length) % tabs.length;
    setSelected(next);
    buttons.current[next].focus();
  };
  return (
    <>
      <div role="tablist" aria-label={text} onKeyDown={move}>
        {tabs.map(([key, label], i) => (
          <button key={key} id={`tab_${key}`} className={`btn tab${i === selected ? " on" : ""}`} role="tab" aria-selected={i === selected} aria-controls="tab_panel"
            tabIndex={i === selected ? 0 : -1} ref={(el) => { buttons.current[i] = el; }} onClick={() => setSelected(i)}>{label}</button>
        ))}
      </div>
      <div id="tab_panel" role="tabpanel" aria-labelledby={`tab_${tabs[selected][0]}`} tabIndex={0}>{tabs[selected][2] ?? `tab=${tabs[selected][0]}`}</div>
    </>
  );
}

export const Heading = (props) => <h2 className="heading" {...props} />;
export const Form = ({ onSubmit, ...rest }) => <form noValidate onSubmit={(e) => { e.preventDefault(); onSubmit(); }} {...rest} />;
/** 送るボタン。押すと Form の onSubmit が呼ばれる */
export const SubmitButton = ({ className = "", onClick, ...rest }) => <button type="submit" className={`btn ${className}`} {...rest} />;
export const List = (props) => <ul {...props} />;
export const Item = (props) => <li {...props} />;
/** 全体が押せるカード */
export const Card = (props) => <RouterLink className="card" {...props} />;
/** 文の途中のリンクの形をした押す物(その場で開く) */
export const TextLink = ({ id, onClick, children }) => <a id={id} className="anchor" href={`#${id}`} onClick={(e) => { e.preventDefault(); onClick(); }}>{children}</a>;
export const Scroller = ({ name, ...rest }) => <div role="group" aria-label={name} tabIndex={0} {...rest} />;
export const Table = ({ id, caption, head, rows }) => (
  <table id={id}>
    <caption>{caption}</caption>
    <thead><tr>{head.map((h) => <th key={h} scope="col">{h}</th>)}</tr></thead>
    <tbody>{rows.map(([name, value]) => <tr key={name}><th scope="row">{name}</th><td>{value}</td></tr>)}</tbody>
  </table>
);
/** 開いている間、背面は操作できない(showModal)。onClose は Esc */
export function Modal({ id, title, onClose, children }) {
  const dialog = useRef(null);
  useEffect(() => {
    const element = dialog.current;
    element.showModal();
    return () => element.close();   // 外す前に閉じると、開く前に居た所へフォーカスが戻る
  }, []);
  return (
    <dialog id={id} ref={dialog} className="modal" aria-labelledby={`${id}_title`} onCancel={(e) => { e.preventDefault(); onClose(); }}>
      <h2 id={`${id}_title`} className="heading">{title}</h2>
      {children}
    </dialog>
  );
}
