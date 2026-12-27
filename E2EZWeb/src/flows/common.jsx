import { createContext, useContext } from "react";
import { PLAIN, UI } from "../ui.js";

/** report("<名前>:<値>") と last。wizard / setWizard はウィザードの入力(メモリだけ = 読み込み直すと消える) */
export const FlowsContext = createContext(null);
export const useFlows = () => useContext(FlowsContext);

/** 1画面の枠。見出しは必ず同期で出す(Layout が画面の移動で h1 を読む) */
export function Page({ title, children }) {
  const { last } = useFlows();
  return (
    <>
      <UI.Title>{title}</UI.Title>
      <UI.Status id="txt_last" className="sticky">{`last=${last}`}</UI.Status>
      {children}
    </>
  );
}

export const Part = ({ title, note, children }) => (
  <section className="fpart">
    <UI.Heading>{title}</UI.Heading>
    {note && <p className="note">{note}</p>}
    {children}
  </section>
);

export const Flow = ({ state }) => <UI.Status id="txt_flow" className="flow-state">{`flow=${state}`}</UI.Status>;

/** # だけの移動。設定した版は本物のリンク、していない版は span */
export const HashLink = ({ id, to, children }) => (PLAIN
  ? <span id={id} className="anchor hash" onClick={() => { window.location.hash = to; }}>{children}</span>
  : <a id={id} className="hash" href={`#${to}`}>{children}</a>);

export function Progress({ id, value, name }) {
  const bar = <span style={{ width: `${value}%` }} />;
  return PLAIN
    ? <div id={id} className="meter">{bar}</div>
    : <div id={id} className="meter" role="progressbar" aria-label={name} aria-valuemin={0} aria-valuemax={100} aria-valuenow={value}>{bar}</div>;
}

export const Spinner = ({ text = "読み込み中…" }) => <p className="spinner"><span className="ring" />{text}</p>;

export async function post(url, value, method = "POST") {
  try {
    const r = await fetch(url, { method, headers: { "content-type": "application/json" }, body: JSON.stringify(value ?? {}) });
    return { status: r.status, body: await r.json() };
  } catch {
    return { status: 0, body: {} };
  }
}
