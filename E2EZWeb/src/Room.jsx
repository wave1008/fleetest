import { useState } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router-dom";
import { useFaults, useLoad, yen } from "./api.js";
import { Price } from "./Price.jsx";
import { UI } from "./ui.js";

const INFO = {
  terms: ["利用規約", "予約者は宿泊者全員の情報を正しく入力してください。"],
  fee: ["取消料", "前日の取消は料金の50%、当日の取消は料金の100%がかかります。"],
};

export function Room() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const [info, setInfo] = useState(null);
  const { status, body: hotel } = useLoad(`/api/hotels/${encodeURIComponent(id)}?${useFaults()}`);
  const state = status === "loading" ? "loading" : status === 200 ? "loaded" : status === 404 ? "missing" : "error";
  const carry = new URLSearchParams();
  for (const key of ["date", "guests"]) if (params.get(key)) carry.set(key, params.get(key));
  return (
    <>
      <UI.Title>宿の詳細</UI.Title>
      <UI.Status id="txt_room">{`room=${state}`}</UI.Status>
      {state === "loading" && <p id="txt_loading">読み込み中…</p>}
      {state === "missing" && <p id="txt_error" className="error">宿が見つかりません</p>}
      {state === "error" && <p id="txt_error" className="error">宿を取得できませんでした</p>}
      {state === "loaded" && (
        <>
          <UI.Heading id="txt_hotel">{hotel.name}</UI.Heading>
          <p><Price id="price_room" value={hotel.price} /> <span>{`評価 ${hotel.rating.toFixed(1)}`}</span> {hotel.left <= 3 && <span className="badge">{`残り${hotel.left}室`}</span>}</p>
          <UI.Scroller id="list_photos" name="宿の写真" className="photos">
            {hotel.photos.map(([caption, src], i) => (
              <figure key={src}><UI.Photo name={`${caption}の写真`} id={`img_photo${i + 1}`} src={src} width="160" height="80" /><figcaption>{`${i + 1}/3 ${caption}`}</figcaption></figure>
            ))}
          </UI.Scroller>
          <UI.Tabs text="宿の案内" tabs={[
            ["overview", "概要", hotel.overview],
            ["facility", "設備", hotel.facility],
            ["reviews", "口コミ", hotel.reviews.map((r) => <p key={r}>{r}</p>)],
          ]} />
          <p id="txt_notice">予約の前に<UI.TextLink id="link_terms" onClick={() => setInfo("terms")}>利用規約</UI.TextLink>と<UI.TextLink id="link_fee" onClick={() => setInfo("fee")}>取消料</UI.TextLink>をお読みください。<b>前日と当日の取消は有料です。</b></p>
          <UI.Table id="tbl_price" caption="料金(1名1泊)" head={["区分", "料金"]} rows={hotel.prices.map(([name, value]) => [name, `${yen(value)}円`])} />
          <div className="bottom-bar">
            <UI.Button id="btn_to_book" className="primary" onClick={() => navigate(`/book/${hotel.id}${carry.size ? `?${carry}` : ""}`)}>予約へ進む</UI.Button>
          </div>
        </>
      )}
      {info && (
        <UI.Modal id="dlg_info" title={INFO[info][0]} onClose={() => setInfo(null)}>
          <p>{INFO[info][1]}</p>
          <UI.Button id="btn_info_close" onClick={() => setInfo(null)}>閉じる</UI.Button>
        </UI.Modal>
      )}
    </>
  );
}
