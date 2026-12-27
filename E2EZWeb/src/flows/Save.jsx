import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { useLoad } from "../api.js";
import { PLAIN, UI } from "../ui.js";
import { Flow, Page, Part, Spinner, post, useFlows } from "./common.jsx";

/** 楽観的な更新。押した瞬間に変え、失敗したら戻す */
function Favorite({ id, text, fail }) {
  const { report } = useFlows();
  const [on, setOn] = useState(false), [error, setError] = useState(false);
  const toggle = async () => {
    const next = !on;
    setOn(next);
    setError(false);
    const r = await post(`/api/flows/favorite?delay=800${fail ? "&fail=1" : ""}`, { on: next });
    if (r.status === 200) return report(`${id}:saved`);
    setOn(!next);
    setError(true);
    report(`${id}:reverted`);
  };
  return (
    <div className="pair">
      <UI.Button id={`btn_${id}`} className={on ? "primary" : ""} onClick={toggle} {...(PLAIN ? {} : { "aria-pressed": on })}>{`${text}:${on ? "登録中" : "未登録"}`}</UI.Button>
      {error && <p id={`txt_${id}_error`} className="error">保存できなかったので元に戻しました</p>}
    </div>
  );
}

function Orders() {
  const { report } = useFlows();
  const [guarded, setGuarded] = useState(false);
  const [count, setCount] = useState(0);
  const send = async (lock) => {
    if (lock) setGuarded(true);
    await post("/api/flows/order?delay=1000");
    setCount((n) => n + 1);
    if (lock) setGuarded(false);
    report("order:accepted");
  };
  return (
    <>
      <UI.Button id="btn_order_open" onClick={() => send(false)}>夜食を注文する(連打できる)</UI.Button>
      <UI.Button id="btn_order_guard" disabled={guarded} onClick={() => send(true)}>{guarded ? "送信中…" : "朝食を注文する(送信中は押せない)"}</UI.Button>
      <p id="txt_orders">{`受け付けた注文 ${count}件`}</p>
    </>
  );
}

function Memo() {
  const { status, body } = useLoad("/api/flows/memo");
  const [state, setState] = useState("idle");
  const timer = useRef(null), latest = useRef(0);
  const change = (text) => {
    clearTimeout(timer.current);
    const mine = ++latest.current;
    setState("editing");
    timer.current = setTimeout(async () => {
      setState("saving");
      const r = await post("/api/flows/memo?delay=300", { text }, "PUT");
      if (mine === latest.current) setState(r.status === 200 ? "saved" : "error");
    }, 500);
  };
  if (status !== 200) return <Spinner />;
  return (
    <>
      <UI.TextArea id="area_memo" text="旅のメモ(自動で保存)" defaultValue={body.text} onValue={change} />
      <UI.Status id="txt_autosave" className="autosave">{{ idle: "入力すると自動で保存します", editing: "入力中…", saving: "保存中…", saved: "保存しました", error: "保存できませんでした" }[state]}</UI.Status>
    </>
  );
}

function Settings() {
  const { report } = useFlows();
  const [news, setNews] = useState(() => localStorage.getItem("flows.news") === "1");
  const [currency, setCurrency] = useState(() => /(?:^|;\s*)flows_currency=(\w+)/.exec(document.cookie)?.[1] === "usd" ? "米ドル" : "日本円");
  return (
    <>
      <UI.Check id="chk_news" text="お得な情報を受け取る" initial={news} onValue={(v) => { setNews(v); localStorage.setItem("flows.news", v ? "1" : "0"); report(`news:${v}`); }} />
      <UI.Select id="sel_currency" text="表示する通貨" options={["日本円", "米ドル"]} initial={currency}
        onValue={(v) => { setCurrency(v); document.cookie = `flows_currency=${v === "米ドル" ? "usd" : "jpy"}; Path=/; Max-Age=86400; SameSite=Lax`; report(`currency:${v}`); }} />
      <p id="txt_settings">{`覚えている設定:${news ? "受け取る" : "受け取らない"} / ${currency}`}</p>
      <UI.Button id="btn_settings_reload" onClick={() => window.location.reload()}>再読み込みして確かめる</UI.Button>
    </>
  );
}

const Save = () => (
  <Page title="保存と確認">
    <Flow state="ready" />
    <Part title="押すとすぐ変わる" note="保存は0.8秒後に返ります。失敗すると元に戻ります。">
      <Favorite id="fav_ok" text="嵐山の宿" />
      <Favorite id="fav_ng" text="有馬の宿" fail />
    </Part>
    <Part title="二重送信"><Orders /></Part>
    <Part title="自動保存" note="入力が止まって0.5秒で保存します。"><Memo /></Part>
    <Part title="覚える設定"><Settings /></Part>
    <Part title="離れる前の確認">
      <UI.ButtonLink id="btn_edit" to="/flows/save/edit">プロフィールを編集する</UI.ButtonLink>
    </Part>
    <Part title="開いた直後のお知らせ">
      <UI.ButtonLink id="btn_notice" to="/flows/save/notice">お知らせのある画面を開く</UI.ButtonLink>
    </Part>
  </Page>
);

function Edit() {
  const { report } = useFlows();
  const navigate = useNavigate();
  const [name, setName] = useState(""), [asking, setAsking] = useState(false), [saved, setSaved] = useState(false);
  const dirty = name !== "" && !saved;
  // beforeunload の確認は WebView では出ないことがある(殻が扱わない)。画面の中の移動は自作の確認で止める
  useEffect(() => {
    if (!dirty) return;
    const warn = (e) => { e.preventDefault(); e.returnValue = ""; };
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, [dirty]);
  return (
    <Page title="プロフィールの編集">
      <Flow state={saved ? "saved" : dirty ? "dirty" : "clean"} />
      <p className="note">端末の戻る操作やメニューからの移動では確認が出ません。</p>
      <section className="fpart">
        <UI.Input id="field_nickname" text="表示する名前" type="text" onValue={(v) => { setName(v); setSaved(false); }} />
        <UI.Button id="btn_save_profile" className="primary" onClick={() => { setSaved(true); report("profile:saved"); }}>保存する</UI.Button>
        <UI.Button id="btn_leave" onClick={() => (dirty ? setAsking(true) : navigate("/flows/save"))}>一覧へ戻る</UI.Button>
      </section>
      {asking && (
        <UI.Modal id="dlg_leave" title="入力を破棄しますか" onClose={() => setAsking(false)}>
          <p>保存していない内容があります。</p>
          <UI.Button id="btn_discard" className="primary" onClick={() => navigate("/flows/save")}>破棄して戻る</UI.Button>
          <UI.Button id="btn_stay" onClick={() => setAsking(false)}>編集を続ける</UI.Button>
        </UI.Modal>
      )}
    </Page>
  );
}

function Notice() {
  const { report } = useFlows();
  const navigate = useNavigate();
  const [open, setOpen] = useState(true);
  return (
    <Page title="お知らせのある画面">
      <Flow state={open ? "notice" : "closed"} />
      <section className="fpart">
        <p>今週の空室状況をご覧いただけます。</p>
        <UI.Button id="btn_vacancy" className="primary" onClick={() => report("vacancy:opened")}>空室を確かめる</UI.Button>
        <UI.Button id="btn_back" onClick={() => navigate(-1)}>戻る</UI.Button>
      </section>
      {open && (
        <UI.Modal id="dlg_notice" title="お知らせ" onClose={() => setOpen(false)}>
          <p>12月30日は大浴場の清掃のため、15時から17時まで利用できません。</p>
          <UI.Button id="btn_notice_ok" className="primary" onClick={() => setOpen(false)}>確認しました</UI.Button>
        </UI.Modal>
      )}
    </Page>
  );
}

export const saveRoutes = [["save", <Save />], ["save/edit", <Edit />], ["save/notice", <Notice />]];
