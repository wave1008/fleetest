import { useEffect, useLayoutEffect, useState } from "react";
import { useLocation, useNavigate, useNavigationType, useParams, useSearchParams } from "react-router-dom";
import { PLAIN, UI } from "../ui.js";
import { Flow, Page, Part, useFlows } from "./common.jsx";

const History = () => {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const location = useLocation();
  const { report } = useFlows();
  const open = params.get("coupon") === "1";
  // 開いた履歴の上なら戻る。直接 URL で開いた回は戻り先が無いので置き換える
  const close = () => (location.state?.modal ? navigate(-1) : navigate("/flows/history", { replace: true }));
  return (
    <Page title="戻ると復元">
      <Flow state={open ? "modal" : "list"} />
      <Part title="戻ったときの復元">
        <UI.ButtonLink id="btn_restore" to="/flows/history/list">客室の一覧を開く</UI.ButtonLink>
      </Part>
      <Part title="深い階層">
        <UI.ButtonLink id="btn_area" to="/flows/history/area">地域から選ぶ</UI.ButtonLink>
      </Part>
      <Part title="一覧と詳細の入れ子">
        <UI.ButtonLink id="btn_pane" to="/flows/history/pane">プランを見比べる</UI.ButtonLink>
      </Part>
      <Part title="URL に残るモーダル" note="端末の戻る操作でも閉じます。">
        <UI.Button id="btn_coupon" onClick={() => navigate("?coupon=1", { state: { modal: true } })}>クーポンを見る</UI.Button>
      </Part>
      {open && (
        <UI.Modal id="dlg_coupon" title="秋のクーポン" onClose={close}>
          <p>1泊につき2,000円引きになります。</p>
          <UI.Button id="btn_coupon_use" className="primary" onClick={() => { report("coupon:used"); close(); }}>このクーポンを使う</UI.Button>
          <UI.Button id="btn_coupon_close" onClick={close}>閉じる</UI.Button>
        </UI.Modal>
      )}
    </Page>
  );
};

// 一覧を離れるときの位置と絞り込み(戻る・ブラウザの戻るで来た回だけ戻す)
const saved = { y: 0, filter: "" };
const ROOMS = Array.from({ length: 30 }, (_, i) => `客室 ${String(i + 1).padStart(2, "0")}`);

function RoomList() {
  const restoring = useNavigationType() === "POP";
  const [filter, setFilter] = useState(restoring ? saved.filter : "");
  const navigate = useNavigate();
  const shown = ROOMS.filter((r) => r.includes(filter));
  useLayoutEffect(() => {
    if (!restoring) return;
    // Layout の見出しへのフォーカス(先頭へ送る)の後に戻す
    const timer = setTimeout(() => window.scrollTo(0, saved.y), 50);
    return () => clearTimeout(timer);
  }, []);
  useEffect(() => { saved.filter = filter; }, [filter]);
  return (
    <Page title="客室の一覧">
      <Flow state={`rooms:${shown.length}`} />
      <UI.Input id="field_filter" text="番号で絞り込む" type="text" defaultValue={filter} onValue={setFilter} />
      <UI.List className="rows">
        {shown.map((name) => (
          <UI.Item key={name}>
            <UI.Button id={`btn_room_${name.slice(3)}`} onClick={() => { saved.y = window.scrollY; navigate(`/flows/history/list/${name.slice(3)}`); }}>{`${name} を見る`}</UI.Button>
          </UI.Item>
        ))}
      </UI.List>
    </Page>
  );
}

function RoomDetail() {
  const { n } = useParams();
  const navigate = useNavigate();
  return (
    <Page title="客室の詳細">
      <Flow state={`room:${n}`} />
      <p className="big">{`客室 ${n}`}</p>
      <p>眺めのよい和室です。定員は2名です。</p>
      <UI.Button id="btn_back" onClick={() => navigate(-1)}>一覧へ戻る</UI.Button>
    </Page>
  );
}

const AREAS = { "関西": { "京都": ["嵐山の宿", "祇園の宿"], "兵庫": ["有馬の宿", "城崎の宿"] }, "九州": { "大分": ["別府の宿", "由布院の宿"], "熊本": ["黒川の宿", "阿蘇の宿"] } };

function Area() {
  const { region, pref } = useParams();
  const [params] = useSearchParams();
  const hotel = params.get("hotel");
  const navigate = useNavigate();
  const depth = useLocation().state?.depth ?? 0;
  const go = (to) => navigate(to, { state: { depth: depth + 1 } });
  const names = !region ? Object.keys(AREAS) : !pref ? Object.keys(AREAS[region] ?? {}) : AREAS[region]?.[pref] ?? [];
  const title = hotel ?? pref ?? region ?? "地域から選ぶ";
  return (
    <Page title={title}>
      <Flow state={`depth:${[region, pref, hotel].filter(Boolean).length}`} />
      <p className="crumbs">{["地域", region, pref, hotel].filter(Boolean).join(" › ")}</p>
      {hotel ? <p>{`${hotel}は源泉かけ流しの温泉が自慢です。`}</p> : (
        <UI.List className="rows">
          {names.map((name, i) => (
            <UI.Item key={name}>
              <UI.Button id={`btn_area_${i + 1}`} onClick={() => go(!region ? `/flows/history/area/${name}` : !pref ? `/flows/history/area/${region}/${name}` : `?hotel=${name}`)}>{name}</UI.Button>
            </UI.Item>
          ))}
        </UI.List>
      )}
      {region && <UI.Button id="btn_up" onClick={() => navigate(-1)}>ひとつ上へ</UI.Button>}
      {region && <UI.Button id="btn_top" onClick={() => (depth ? navigate(-depth) : navigate("/flows/history/area", { replace: true }))}>最初の階層へ一気に戻る</UI.Button>}
    </Page>
  );
}

const PLANS = [["素泊まり", "食事なし。チェックアウトは10時です。", "9,800円"], ["朝食付き", "朝は土鍋のご飯をお出しします。", "12,400円"], ["2食付き", "夕食は季節の会席です。", "18,000円"]];

function Pane() {
  const { plan } = useParams();
  const current = PLANS[Number(plan) - 1];
  const navigate = useNavigate();
  return (
    <Page title="プランを見比べる">
      <Flow state={current ? `plan:${plan}` : "plan:none"} />
      <div className="split">
        <UI.List className="rows">
          {PLANS.map(([name], i) => (
            <UI.Item key={name}>
              <UI.Button id={`btn_plan_${i + 1}`} className={Number(plan) === i + 1 ? "primary" : ""} {...(PLAIN ? {} : { "aria-current": Number(plan) === i + 1 ? "true" : undefined })}
                onClick={() => navigate(`/flows/history/pane/${i + 1}`)}>{name}</UI.Button>
            </UI.Item>
          ))}
        </UI.List>
        <div className="fpart" id="pane_detail">
          {current ? (<><p className="big">{current[0]}</p><p>{current[1]}</p><p>{`1泊 ${current[2]}`}</p></>) : <p>左のプランを選んでください。</p>}
        </div>
      </div>
      <UI.Button id="btn_back" onClick={() => navigate(-1)}>戻る</UI.Button>
    </Page>
  );
}

export const historyRoutes = [
  ["history", <History />],
  ["history/list", <RoomList />],
  ["history/list/:n", <RoomDetail />],
  ["history/area", <Area />],
  ["history/area/:region", <Area />],
  ["history/area/:region/:pref", <Area />],
  ["history/pane", <Pane />],
  ["history/pane/:plan", <Pane />],
];
