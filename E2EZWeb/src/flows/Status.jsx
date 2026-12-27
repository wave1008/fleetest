import { useRef, useState } from "react";
import { request, yen } from "../api.js";
import { UI } from "../ui.js";
import { Flow, Page, Part, Spinner, useFlows } from "./common.jsx";

// 地域ごとの料金の応答の遅れ(ms)。京都を押してから 1.5 秒以内に沖縄を押すと、京都の応答が後から届く
const AREAS = [["kyoto", "京都", 2000], ["okinawa", "沖縄", 300]];

function Status() {
  const { report } = useFlows();
  // view = 下の結果の欄。seq は「最後に押した物」だけを画面に出すための番号
  const [view, setView] = useState({ state: "idle" });
  const seq = useRef(0), attempts = useRef(0);
  const run = async (url, show) => {
    const mine = ++seq.current;
    setView({ state: "loading" });
    const r = await request(url);
    if (mine !== seq.current) return report("stale:ignored");
    setView(show(r));
  };
  const failed = (text) => ({ state: "error", text, retry: true });
  const retry = () => {
    const n = ++attempts.current;
    // 1回目は必ず失敗し、2回目から成功する
    run(n === 1 ? "/api/rooms?fail=1&delay=300" : "/api/rooms?delay=300",
      (r) => (r.status === 200 ? { state: "done", text: `空室を${r.body.rooms.length}件読み込みました` } : failed("空室を取得できませんでした")));
  };
  const area = ([key, name, delay]) => run(`/api/flows/price?area=${key}&delay=${delay}`, (r) => ({ state: "done", text: `${name}の最安値は${yen(r.body.price)}円です` }));
  return (
    <Page title="通信の状態">
      <Flow state={view.state} />
      <div id="flow_result" className="result">
        {view.state === "idle" && <p>下のボタンを押すと、結果がここに出ます。</p>}
        {view.state === "loading" && <Spinner />}
        {view.text && <p id="txt_result" className={view.state === "error" ? "error" : ""}>{view.text}</p>}
        {view.retry && <UI.Button id="btn_retry" className="primary" onClick={retry}>もう一度読み込む</UI.Button>}
      </div>
      <Part title="待つ">
        <UI.Button id="btn_slow" onClick={() => run("/api/rooms?delay=3000", (r) => ({ state: "done", text: `3秒かかって${r.body.rooms.length}件届きました` }))}>遅い応答を読む</UI.Button>
      </Part>
      <Part title="失敗">
        <UI.Button id="btn_flaky" onClick={() => { attempts.current = 0; retry(); }}>一度失敗する読み込み</UI.Button>
        <UI.Button id="btn_404" onClick={() => run("/api/hotels/999", (r) => ({ state: "notfound", text: `${r.status} ${r.body.error}` }))}>無い宿を開く</UI.Button>
        <UI.Button id="btn_500" onClick={() => run("/api/rooms?fail=1", (r) => ({ state: "error", text: `${r.status} サーバーで問題が起きました` }))}>サーバーの誤りを起こす</UI.Button>
        <UI.Button id="btn_offline" onClick={() => run("/api/flows/drop", (r) => (r.status === 0 ? { state: "offline", text: "接続できません。通信の状態を確かめてください" } : failed("取得できませんでした")))}>接続を切って読む</UI.Button>
        <p><UI.ButtonLink id="btn_nopage" to="/flows/status/nothing">無い画面へ移る</UI.ButtonLink></p>
      </Part>
      <Part title="空の結果">
        <UI.Button id="btn_empty" onClick={() => run("/api/hotels?q=該当なし", (r) => ({ state: r.body.total ? "done" : "empty", text: r.body.total ? `${r.body.total}件` : "条件に合う宿がありません" }))}>条件に合わない宿を探す</UI.Button>
      </Part>
      <Part title="古い応答" note="京都は2秒、沖縄は0.3秒で返ります。後から押した方だけを表示します。">
        {AREAS.map((a) => <UI.Button key={a[0]} id={`btn_area_${a[0]}`} onClick={() => area(a)}>{`${a[1]}の料金`}</UI.Button>)}
      </Part>
    </Page>
  );
}

export const statusRoutes = [["status", <Status />]];
