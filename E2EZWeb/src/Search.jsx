import { useEffect, useRef, useState } from "react";
import { useLocation, useSearchParams } from "react-router-dom";
import { request, useFaults } from "./api.js";
import { Price } from "./Price.jsx";
import { UI } from "./ui.js";

const SORTS = [["recommended", "おすすめ順"], ["price_asc", "料金が安い順"], ["rating_desc", "評価が高い順"]];
const GUESTS = ["1名", "2名", "3名", "4名"];

export function Search() {
  const location = useLocation();
  // 条件は URL に持つ(詳細から戻っても残る)。欄は、メニュー等で開き直したときだけ作り直す
  const formKey = location.state?.form ?? location.key;
  return (
    <>
      <UI.Title>宿を探す</UI.Title>
      <SearchForm key={formKey} formKey={formKey} />
      <Results />
    </>
  );
}

function SearchForm({ formKey }) {
  const [params, setParams] = useSearchParams();
  const draft = useRef(Object.fromEntries(params));
  const apply = () => {
    const next = new URLSearchParams();
    for (const [key, value] of Object.entries(draft.current)) if (value) next.set(key, value);
    setParams(next, { replace: true, state: { form: formKey } });
  };
  // 並べ替えと絞り込みは選んだ時点で反映する
  const set = (key, now) => (value) => { draft.current[key] = value; if (now) apply(); };
  const initial = draft.current;
  return (
    <UI.Form onSubmit={apply}>
      <div className="grid">
        <UI.Input id="field_keyword" text="キーワード" type="search" defaultValue={initial.q} onValue={set("q")} />
        <UI.Input id="date_checkin" text="日付" type="date" defaultValue={initial.date} onValue={set("date")} />
        <UI.Select id="sel_guests" text="人数" options={GUESTS} initial={GUESTS[(Number(initial.guests) || 1) - 1]} onValue={(v) => set("guests")(String(parseInt(v, 10)))} />
        <UI.Check id="chk_bath" text="大浴場あり" initial={initial.bath === "1"} onValue={(on) => set("bath", true)(on ? "1" : "")} />
        <UI.Check id="chk_breakfast" text="朝食付き" initial={initial.breakfast === "1"} onValue={(on) => set("breakfast", true)(on ? "1" : "")} />
        <UI.Select id="sel_sort" text="並べ替え" options={SORTS.map(([, label]) => label)} initial={(SORTS.find(([key]) => key === initial.sort) ?? SORTS[0])[1]}
          onValue={(label) => set("sort", true)(SORTS.find(([, l]) => l === label)[0])} />
      </div>
      <p><UI.SubmitButton id="btn_search" className="primary" onClick={apply}>検索</UI.SubmitButton></p>
    </UI.Form>
  );
}

function Results() {
  const [params] = useSearchParams();
  const faults = useFaults();   // delay / fail は params にも入っている
  const location = useLocation();
  const query = params.toString();
  const [state, setState] = useState({ status: "loading", hotels: [], total: 0 });
  const [more, setMore] = useState(false);
  const request_ = useRef(0);

  const load = async (offset) => {
    const mine = ++request_.current;
    const url = new URLSearchParams(query);
    url.set("offset", offset);
    const { status, body } = await request(`/api/hotels?${url}`);
    if (mine !== request_.current) return;   // 後から届いた古い応答は捨てる
    setMore(false);
    if (status !== 200) return setState({ status: "error", hotels: [], total: 0 });
    setState((old) => ({ status: "loaded", total: body.total, hotels: offset ? [...old.hotels, ...body.hotels] : body.hotels }));
  };
  // location.key を見る = 同じ条件で「検索」を押し直しても読み直す
  useEffect(() => {
    setState({ status: "loading", hotels: [], total: 0 });
    load(0);
  }, [query, faults, location.key]);

  const { status, hotels, total } = state;
  const summary = status !== "loaded" ? status : total === 0 ? "empty" : `loaded:${hotels.length}/${total}`;
  const carry = new URLSearchParams();
  for (const key of ["date", "guests"]) if (params.get(key)) carry.set(key, params.get(key));
  return (
    <>
      <UI.Status id="txt_search" className="sticky">{`search=${summary}`}</UI.Status>
      {status === "loading" && <p id="txt_loading">読み込み中…</p>}
      {status === "error" && <p id="txt_error" className="error">宿を取得できませんでした</p>}
      {status === "loaded" && total === 0 && <p id="txt_empty">条件に合う宿がありません</p>}
      {total > 0 && <p id="txt_count">{`${total}件の宿`}</p>}
      <UI.List id="list_hotels" className="cards">
        {hotels.map((h) => (
          <UI.Item key={h.id}>
            <UI.Card id={`row_hotel${h.id}`} to={`/rooms/${h.id}${carry.size ? `?${carry}` : ""}`}>
              <UI.Photo name={`${h.name}の写真`} className="photo" src={h.photo} width="160" height="80" />
              <strong className="card-name">{h.name}</strong>
              <Price id={`price_hotel${h.id}`} value={h.price} />
              <span className="card-meta">{`評価 ${h.rating.toFixed(1)}`}</span>
              {h.left <= 3 && <span className="badge">{`残り${h.left}室`}</span>}
            </UI.Card>
          </UI.Item>
        ))}
      </UI.List>
      {hotels.length < total && (
        <p><UI.Button id="btn_more" disabled={more} onClick={() => { setMore(true); load(hotels.length); }}>{more ? "読み込み中…" : "もっと見る"}</UI.Button></p>
      )}
    </>
  );
}
