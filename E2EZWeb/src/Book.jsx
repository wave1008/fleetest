import { useRef, useState } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router-dom";
import { request, useFaults, useLoad } from "./api.js";
import { PLAIN, UI } from "./ui.js";

const GUESTS = ["1名", "2名", "3名", "4名"];
// 画面の上から下の順(最初の誤りの欄へフォーカスを移す)
const FIELDS = [["name", "field_name"], ["tel", "field_tel"], ["email", "field_email"], ["date", "date_checkin"], ["guests", "sel_guests"], ["agree", "chk_agree"]];

export function Book() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const faults = useFaults();
  const { status, body: hotel } = useLoad(`/api/hotels/${encodeURIComponent(id)}`);
  const form = useRef({ hotelId: Number(id), name: "", tel: "", email: "", date: params.get("date") ?? "", guests: Number(params.get("guests")) || 1, note: "", agree: false });
  const [errors, setErrors] = useState({});
  const [phase, setPhase] = useState("idle");   // idle / invalid / confirm / sending / error
  const busy = useRef(false);   // 描き直しの前の2度押しも止める

  const set = (key) => (value) => {
    form.current[key] = value;
    setErrors((old) => { const { [key]: _, ...rest } = old; return rest; });
  };
  const post = (query) => request(`/api/bookings?${query}`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(form.current) });
  const invalid = (found) => {
    setErrors(found);
    setPhase("invalid");
    const first = FIELDS.find(([key]) => found[key]);
    if (!PLAIN && first) document.getElementById(first[1]).focus();
  };
  const once = async (run) => {
    if (busy.current) return;
    busy.current = true;
    try { await run(); } finally { busy.current = false; }
  };
  const check = () => once(async () => {
    const r = await post("check=1");
    if (r.status === 422) return invalid(r.body.errors);
    setErrors({});
    setPhase(r.status === 200 ? "confirm" : "error");
  });
  const send = () => once(async () => {
    setPhase("sending");
    const r = await post(faults);
    if (r.status === 201) return navigate("/bookings", { replace: true, state: { toast: "予約しました" } });   // 「戻る」で入力へ戻さない
    if (r.status === 422) return invalid(r.body.errors);
    setPhase("error");
  });

  const count = Object.keys(errors).length;
  const summary = phase === "invalid" ? (count ? `invalid:${count}` : "idle") : phase;
  const error = (key) => errors[key] ?? null;
  const open = phase === "confirm" || phase === "sending";
  return (
    <>
      <UI.Title>予約</UI.Title>
      <UI.Status id="txt_book" className="sticky">{`book=${summary}`}</UI.Status>
      {status === "loading" && <p id="txt_loading">読み込み中…</p>}
      {status !== "loading" && status !== 200 && <p id="txt_error" className="error">{status === 404 ? "宿が見つかりません" : "宿を取得できませんでした"}</p>}
      {status === 200 && (
        <UI.Form onSubmit={check}>
          <UI.Heading id="txt_hotel">{hotel.name}</UI.Heading>
          <div className="grid">
            <UI.Input id="field_name" text="名前" type="text" autoComplete="name" error={error("name")} onValue={set("name")} />
            <UI.Input id="field_tel" text="電話" type="tel" autoComplete="tel" error={error("tel")} onValue={set("tel")} />
            <UI.Input id="field_email" text="メール" type="email" autoComplete="email" error={error("email")} onValue={set("email")} />
            <UI.Input id="date_checkin" text="日付" type="date" defaultValue={form.current.date} error={error("date")} onValue={set("date")} />
            <UI.Select id="sel_guests" text="人数" options={GUESTS} initial={GUESTS[form.current.guests - 1]} error={error("guests")} onValue={(v) => set("guests")(parseInt(v, 10))} />
            <UI.TextArea id="area_note" text="要望" onValue={set("note")} />
          </div>
          <UI.Check id="chk_agree" text="利用規約に同意する" error={error("agree")} onValue={set("agree")} />
          {phase === "error" && <p id="txt_error" className="error">予約を送れませんでした</p>}
          <p><UI.SubmitButton id="btn_submit" className="primary" onClick={check}>内容を確認する</UI.SubmitButton></p>
        </UI.Form>
      )}
      {open && (
        <UI.Modal id="dlg_book" title="この内容で予約しますか" onClose={() => { if (phase !== "sending") setPhase("idle"); }}>
          <p id="txt_confirm">{`${hotel.name} / ${form.current.date} / ${form.current.guests}名 / ${form.current.name.trim()} 様`}</p>
          <p>
            <UI.Button id="btn_book_ok" className="primary" disabled={phase === "sending"} onClick={send}>{phase === "sending" ? "送信中…" : "予約する"}</UI.Button>
            <UI.Button id="btn_book_back" disabled={phase === "sending"} onClick={() => setPhase("idle")}>戻る</UI.Button>
          </p>
        </UI.Modal>
      )}
    </>
  );
}
