import { useEffect, useRef, useState } from "react";
import { UI } from "../ui.js";
import { request } from "../api.js";
import { Flow, Page, Part, Progress, post, useFlows } from "./common.jsx";

const HOLD_SECONDS = 10;

/** 1秒ごとに読み、5回で止める(回数はサーバーのセッションが数える) */
function Polling() {
  const { report } = useFlows();
  const [left, setLeft] = useState(null);
  const [running, setRunning] = useState(true);
  useEffect(() => {
    let alive = true, timer;
    const tick = async (reset) => {
      const r = await request(`/api/flows/poll${reset ? "?reset=1" : ""}`);
      if (!alive || r.status !== 200) return;
      setLeft(r.body.left);
      if (r.body.done) { setRunning(false); report("poll:done"); } else timer = setTimeout(tick, 1000);
    };
    tick(true);
    return () => { alive = false; clearTimeout(timer); };
  }, []);
  return <p id="txt_poll" className="big">{left === null ? "確認中…" : `残り${left}室${running ? "(更新中)" : "(更新を終了)"}`}</p>;
}

function Events() {
  const { report } = useFlows();
  const [messages, setMessages] = useState([]);
  const source = useRef(null);
  useEffect(() => () => source.current?.close(), []);
  const start = () => {
    source.current?.close();
    setMessages([]);
    source.current = new EventSource("/api/flows/events");
    source.current.onmessage = (e) => {
      const { text, last } = JSON.parse(e.data);
      setMessages((m) => [...m, text]);
      if (last) { source.current.close(); report("events:done"); }
    };
  };
  return (
    <>
      <UI.Button id="btn_events" className="primary" onClick={start}>通知の受け取りを始める</UI.Button>
      <UI.Status id="txt_events">{`通知 ${messages.length}件`}</UI.Status>
      <ul className="plain-list">{messages.map((m) => <li key={m}>{m}</li>)}</ul>
    </>
  );
}

function Hold() {
  const { report } = useFlows();
  const [left, setLeft] = useState(null);   // null = 押さえていない
  const [done, setDone] = useState(false);
  useEffect(() => {
    if (left === null || left === 0 || done) return;
    const timer = setTimeout(() => { setLeft(left - 1); if (left === 1) report("hold:expired"); }, 1000);
    return () => clearTimeout(timer);
  }, [left, done]);
  const expired = left === 0;
  return (
    <>
      <UI.Button id="btn_hold" onClick={() => { setDone(false); setLeft(HOLD_SECONDS); }}>{expired ? "もう一度仮押さえする" : "客室を仮押さえする"}</UI.Button>
      {left !== null && (
        <>
          <p id="txt_hold" className={expired ? "error" : "big"}>{done ? "予約が確定しました" : expired ? "仮押さえが失効しました" : `残り ${left} 秒`}</p>
          <UI.Button id="btn_confirm_hold" className="primary" disabled={expired || done} onClick={() => { setDone(true); report("hold:confirmed"); }}>予約を確定する</UI.Button>
        </>
      )}
    </>
  );
}

function Job() {
  const { report } = useFlows();
  const [value, setValue] = useState(null);
  useEffect(() => {
    if (value === null || value >= 100) return;
    const timer = setTimeout(() => { setValue(value + 10); if (value + 10 === 100) report("job:done"); }, 300);
    return () => clearTimeout(timer);
  }, [value]);
  return (
    <>
      <UI.Button id="btn_job" disabled={value !== null && value < 100} onClick={() => setValue(0)}>見積書を作成する</UI.Button>
      {value !== null && (
        <>
          <Progress id="bar_job" value={value} name="見積書の作成" />
          <p id="txt_job">{value < 100 ? `作成中 ${value}%` : "見積書ができました"}</p>
        </>
      )}
    </>
  );
}

const Live = () => (
  <Page title="自動で変わる">
    <Flow state="live" />
    <Part title="定期的な更新" note="1秒ごとに空室を確かめ、3室になると止まります。"><Polling /></Part>
    <Part title="サーバーからの通知" note="0.7秒ごとに3件届きます。"><Events /></Part>
    <Part title="残り時間" note={`仮押さえは${HOLD_SECONDS}秒で失効します。`}><Hold /></Part>
    <Part title="進み具合" note="約3秒で終わります。"><Job /></Part>
  </Page>
);

export const liveRoutes = [["live", <Live />]];
