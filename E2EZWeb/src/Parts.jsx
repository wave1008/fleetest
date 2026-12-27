import { useEffect, useRef, useState } from "react";
import { ROOT, UI } from "./ui.js";

export function Parts() {
  const [last, setLast] = useState("none");
  const [framePort, setFramePort] = useState(null);
  const [payment, setPayment] = useState("");
  const [rooms, setRooms] = useState("idle");
  useEffect(() => {
    fetch("/api/config").then((r) => r.json()).then((c) => setFramePort(c.framePort)).catch(() => setLast("config:error"));
    fetch("/api/session").then((r) => r.json()).then((s) => setPayment(s.payment)).catch(() => setPayment("error"));
    const onMessage = (e) => { if (e.data && typeof e.data.card === "string") setLast(`card:${e.data.card}`); };
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  }, []);
  const on = (name) => (value) => setLast(`${name}:${value}`);
  const check = (name) => (checked) => setLast(`${name}:${checked ? "on" : "off"}`);
  const request = useRef(0);
  const loadRooms = async (query) => {
    const mine = ++request.current;   // 後から届いた古い応答で新しい結果を上書きしない
    setRooms("loading");
    let result = "error";
    try {
      const r = await fetch(`/api/rooms?${query}`);
      if (r.ok) result = `loaded:${(await r.json()).rooms.length}`;
    } catch { /* 通信の失敗も error */ }
    if (mine === request.current) setRooms(result);
  };
  return (
    <>
      <UI.Title>部品</UI.Title>
      {/* 結果の表示は貼り付けて常に見せる(下の部品を操作した直後に、送らずに読めるように) */}
      <UI.Status id="txt_last" className="sticky">{`last=${last}`}</UI.Status>
      <div className="grid">
        <UI.Select id="sel_guests" text="人数" options={["1名", "2名", "3名", "4名"]} onValue={on("guests")} />
        <UI.Input id="date_checkin" text="日付" type="date" onValue={on("date")} />
        <UI.Input id="range_budget" text="予算" type="range" min="0" max="100" step="10" defaultValue="50" onValue={on("budget")} />
        <UI.Check id="chk_breakfast" text="朝食付き" onValue={check("breakfast")} />
        <UI.Check id="chk_parking" text="駐車場" custom onValue={check("parking")} />
        <UI.Radios name="room" text="部屋の種類" options={[["single", "シングル"], ["twin", "ツイン"]]} onValue={on("room")} />
        <UI.Input id="field_email" text="メール" type="email" autoComplete="email" placeholderOnly onValue={on("email")} />
        <UI.Input id="field_tel" text="電話" type="tel" autoComplete="tel" onValue={on("tel")} />
        <UI.Input id="field_nights" text="泊数" type="number" onValue={on("nights")} />
        <UI.Input id="field_coupon" text="クーポン" type="text" naming="aria-label" onValue={on("coupon")} />
        <UI.Input id="field_arrival" text="到着時刻" type="text" naming="aria-labelledby" onValue={on("arrival")} />
        <UI.Input id="field_password" text="パスワード" type="password" onValue={(v) => setLast(`password:${v.length}`)} />
        <UI.TextArea id="area_note" text="要望" onValue={on("note")} />
      </div>
      <p>
        <UI.Photo name="部屋の写真" id="img_room" src="/room.svg" width="160" height="80" />
        <UI.IconButton name="お気に入り" id="btn_favorite" kind="favorite" onClick={() => setLast("favorite")}>
          <svg viewBox="0 0 24 24" width="24" height="24"><path fill="#a00" d="M12 21 3 12a5.5 5.5 0 0 1 9-6 5.5 5.5 0 0 1 9 6z" /></svg>
        </UI.IconButton>
        <UI.NamelessButton name="地図" id="btn_map" kind="map" onClick={() => setLast("map")}>
          <svg viewBox="0 0 24 24" width="24" height="24"><path fill="#246" d="M12 22s7-7 7-13a7 7 0 0 0-14 0c0 6 7 13 7 13zm0-10a3 3 0 1 1 0-6 3 3 0 0 1 0 6z" /></svg>
        </UI.NamelessButton>
        <UI.HiddenByMistake id="btn_share" onClick={() => setLast("share")}>共有</UI.HiddenByMistake>
      </p>
      <p>
        <UI.Button id="btn_alert" onClick={() => { alert("満室です"); setLast("alert:closed"); }}>警告を出す</UI.Button>
        <UI.Button id="btn_confirm" onClick={() => setLast(`confirm:${confirm("取り消しますか") ? "ok" : "cancel"}`)}>確認を出す</UI.Button>
        <UI.Anchor id="link_new_window" href={`${ROOT}/hidden`} newWindow>新しい窓で開く</UI.Anchor>
      </p>
      <p>
        <UI.Button id="btn_rooms" onClick={() => loadRooms("")}>空室を読む</UI.Button>
        <UI.Button id="btn_rooms_slow" onClick={() => loadRooms("delay=3000")}>遅い空室を読む</UI.Button>
        <UI.Button id="btn_rooms_fail" onClick={() => loadRooms("fail=1")}>失敗する空室を読む</UI.Button>
        <UI.Status id="txt_rooms">{`rooms=${rooms}`}</UI.Status>
      </p>
      <p><UI.Button id="btn_disabled" disabled onClick={() => setLast("disabled")}>満室</UI.Button></p>
      <p><UI.Anchor id="link_payment" href={`${ROOT}/payment`}>決済へ進む</UI.Anchor> <span id="txt_payment">{`payment=${payment}`}</span></p>
      {framePort && <UI.Frame id="frame_card" name="カード入力" src={`${location.protocol}//${location.hostname}:${framePort}${ROOT}/card`} />}
      <UI.Tabs text="宿の情報" tabs={[["plan", "プラン"], ["access", "アクセス"], ["review", "口コミ"]]} />
      <UI.SpokenOnly id="txt_sr_only">読み上げ専用の文</UI.SpokenOnly>
      <div id="list_inner" className="inner">
        {Array.from({ length: 30 }, (_, i) => String(i + 1).padStart(2, "0")).map((n) => (
          <UI.Button key={n} id={`row_${n}`} onClick={() => setLast(`row:${n}`)}>{`内側 行 ${n}`}</UI.Button>
        ))}
      </div>
    </>
  );
}
