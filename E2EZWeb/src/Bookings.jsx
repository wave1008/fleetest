import { useEffect, useRef, useState } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import { request, useFaults } from "./api.js";
import { UI } from "./ui.js";

// 通知を出しておく時間(ms)。読める長さで、DSL の既定の待ち(5秒)より短くして「消えた」も待てる
const TOAST_MS = 4000;

export function Bookings() {
  const location = useLocation();
  const navigate = useNavigate();
  const faults = useFaults();
  const [list, setList] = useState({ status: "loading", bookings: [] });
  const [target, setTarget] = useState(null);
  const [sending, setSending] = useState(false);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");
  const busy = useRef(false);

  const load = async () => {
    const r = await request(`/api/bookings?${faults}`);
    setList(r.status === 200 ? { status: "loaded", bookings: r.body.bookings } : { status: "error", bookings: [] });
  };
  useEffect(() => { load(); }, [faults]);

  // 予約の画面から渡された通知は1回だけ出す(履歴の state を消す = 「戻る」で出し直さない)
  useEffect(() => {
    if (!location.state?.toast) return;
    setToast(location.state.toast);
    navigate(location.pathname + location.search, { replace: true, state: null });
  }, [location.state]);
  useEffect(() => {
    if (!toast) return;
    const timer = setTimeout(() => setToast(""), TOAST_MS);
    return () => clearTimeout(timer);
  }, [toast]);

  const cancel = async () => {
    if (busy.current) return;
    busy.current = true;
    setSending(true);
    setError("");
    const r = await request(`/api/bookings/${target.id}?${faults}`, { method: "DELETE" });
    if (r.status === 200) {
      setList((old) => ({ ...old, bookings: old.bookings.filter((b) => b.id !== target.id) }));
      setToast("予約を取り消しました");
    } else setError("予約を取り消せませんでした");
    setTarget(null);
    setSending(false);
    busy.current = false;
  };

  const { status, bookings } = list;
  return (
    <>
      <UI.Title>予約一覧</UI.Title>
      <UI.Status id="txt_bookings">{`bookings=${status === "loaded" ? bookings.length : status}`}</UI.Status>
      {status === "loading" && <p id="txt_loading">読み込み中…</p>}
      {status === "error" && <p id="txt_error" className="error">予約の一覧を取得できませんでした</p>}
      {error && <p id="txt_error" className="error">{error}</p>}
      {status === "loaded" && bookings.length === 0 && <p id="txt_empty">予約はありません</p>}
      <UI.List id="list_bookings" className="cards">
        {bookings.map((b) => (
          <UI.Item key={b.id} id={`row_booking${b.id}`} className="card">
            <strong className="card-name">{b.hotel}</strong>
            <span className="card-meta">{`${b.date} / ${b.guests}名 / ${b.name} 様`}</span>
            <UI.Button id={`btn_cancel${b.id}`} onClick={() => setTarget(b)}>取り消す</UI.Button>
          </UI.Item>
        ))}
      </UI.List>
      {target && (
        <UI.Modal id="dlg_cancel" title="この予約を取り消しますか" onClose={() => { if (!sending) setTarget(null); }}>
          <p id="txt_confirm">{`${target.hotel} / ${target.date}`}</p>
          <p>
            <UI.Button id="btn_cancel_ok" className="primary" disabled={sending} onClick={cancel}>{sending ? "送信中…" : "取り消しを確定"}</UI.Button>
            <UI.Button id="btn_cancel_no" disabled={sending} onClick={() => setTarget(null)}>やめる</UI.Button>
          </p>
        </UI.Modal>
      )}
      <UI.Status id="txt_toast" className="toast">{toast}</UI.Status>
    </>
  );
}
