import { useEffect, useState } from "react";
import { useLocation, useNavigate, useParams, useSearchParams } from "react-router-dom";
import { ROOT, UI } from "../ui.js";
import { useLoad, yen } from "../api.js";
import { Flow, HashLink, Page, Part, Spinner, useFlows } from "./common.jsx";

const HASH_ROUTES = [["plan", "プラン", "1泊2食付き 18,000円から"], ["meal", "食事", "夕食は京懐石、朝食は湯豆腐です"], ["access", "交通", "京都駅からバスで20分です"]];

function Move() {
  const { report } = useFlows();
  const navigate = useNavigate();
  const { hash } = useLocation();
  const [params] = useSearchParams();
  const [memo, setMemo] = useState("");
  const loaded = params.get("loaded") ?? performance.getEntriesByType("navigation")[0]?.type ?? "navigate";
  const panel = HASH_ROUTES.find(([key]) => hash === `#/${key}`) ?? HASH_ROUTES[0];

  useEffect(() => { if (hash) report(`hash:${hash}`); }, [hash]);

  return (
    <Page title="移動の基本">
      <Flow state={`loaded:${loaded}`} />
      <Part title="画面の切り替え" note="読み込み直さずに移ります。置き換えた画面からの「戻る」は、この画面を飛ばします。">
        <UI.ButtonLink id="btn_push" className="primary" to="/flows/move/push">詳しい案内へ進む</UI.ButtonLink>
        <UI.Button id="btn_replace" onClick={() => navigate("/flows/move/replace", { replace: true })}>置き換えて移る</UI.Button>
        <UI.ButtonLink id="btn_params" to="/flows/move/hotel/1">宿を順に見る</UI.ButtonLink>
      </Part>
      <Part title="戻る・進む">
        <UI.Button id="btn_history_back" onClick={() => window.history.back()}>ひとつ戻る</UI.Button>
        <UI.Button id="btn_history_forward" onClick={() => window.history.forward()}>ひとつ進む</UI.Button>
      </Part>
      <Part title="ハッシュで切り替える画面">
        <div className="hash-row">
          {HASH_ROUTES.map(([key, label]) => <HashLink key={key} id={`link_hash_${key}`} to={`/${key}`}>{label}を見る</HashLink>)}
        </div>
        <p id="txt_hash_panel" className="panel">{panel[2]}</p>
      </Part>
      <Part title="ページの中の移動">
        <HashLink id="link_to_bottom" to="sec_bottom">ページの下の注意事項へ</HashLink>
      </Part>
      <Part title="読み込み直す" note="書きかけの文字は、読み込み直すと消えます。">
        <UI.Input id="field_memo" text="書きかけのメモ" type="text" onValue={setMemo} />
        <p id="txt_memo">{`メモ:${memo || "なし"}`}</p>
        <p className="flink"><UI.Anchor id="link_reload_full" href={`${ROOT}/flows/move?loaded=link`}>読み込み直すリンク</UI.Anchor></p>
        <p><UI.Button id="btn_reload" onClick={() => window.location.reload()}>このページを再読み込み</UI.Button></p>
      </Part>
      <div className="tall">
        <p>この下に注意事項があります。</p>
      </div>
      <section id="sec_bottom" className="fpart">
        <UI.Heading>注意事項</UI.Heading>
        <p>チェックインは15時からです。到着が遅れるときはご連絡ください。</p>
        <HashLink id="link_to_top" to="page_title">ページの上へ戻る</HashLink>
      </section>
    </Page>
  );
}

function Moved({ title, state, note }) {
  const navigate = useNavigate();
  return (
    <Page title={title}>
      <Flow state={state} />
      <p>{note}</p>
      <UI.Button id="btn_back" onClick={() => navigate(-1)}>戻る</UI.Button>
    </Page>
  );
}

function HotelStep() {
  const n = Number(useParams().n);
  const navigate = useNavigate();
  const { report } = useFlows();
  const { status, body } = useLoad(`/api/hotels/${n}`);
  const go = (next) => { report(`hotel:${next}`); navigate(`/flows/move/hotel/${next}`); };
  return (
    <Page title="宿を順に見る">
      <Flow state={status === "loading" ? "loading" : `hotel:${n}`} />
      <section className="fpart">
        {status === 200 ? (<><p id="txt_hotel_name" className="big">{body.name}</p><p id="txt_hotel_price">{`1泊 ${yen(body.price)}円`}</p></>) : <Spinner />}
      </section>
      <UI.Button id="btn_prev" disabled={n <= 1} onClick={() => go(n - 1)}>前の宿</UI.Button>
      <UI.Button id="btn_next" className="primary" disabled={n >= 45} onClick={() => go(n + 1)}>次の宿</UI.Button>
      <p><UI.Button id="btn_back" onClick={() => navigate(-1)}>戻る</UI.Button></p>
    </Page>
  );
}

export const moveRoutes = [
  ["move", <Move />],
  ["move/push", <Moved title="詳しい案内" state="push" note="積み重ねて移った画面です。「戻る」で前の画面に戻ります。" />],
  ["move/replace", <Moved title="置き換えた画面" state="replace" note="前の画面と置き換わりました。「戻る」はその前の画面へ戻ります。" />],
  ["move/hotel/:n", <HotelStep />],
];
