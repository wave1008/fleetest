import { lazy, Suspense, useState } from "react";
import { flushSync } from "react-dom";
import { useNavigate, useSearchParams } from "react-router-dom";
import { UI } from "../ui.js";
import { Flow, Page, Part, Spinner, useFlows } from "./common.jsx";

const STEPS = [["客室を知る", "全室が川に面した和室です。", "この客室に決める"], ["食事を知る", "夕食は地元の野菜と川魚の会席です。", "この食事に決める"], ["行き方を知る", "駅から送迎の車が30分ごとに出ます。", "送迎を予約する"]];
// ?ms= は切り替えの長さ(既定 300)。途中の画面を読む確かめにも使う
const useDuration = () => Number(useSearchParams()[0].get("ms")) || 300;

function Slide() {
  const ms = useDuration();
  const { report } = useFlows();
  const navigate = useNavigate();
  const [{ step, from, back }, setMove] = useState({ step: 0, from: null, back: false });
  const go = (next) => {
    setMove({ step: next, from: step, back: next < step });
    setTimeout(() => setMove((m) => ({ ...m, from: null })), ms);
  };
  // 滑っている間は前と後の2枚が DOM にある(実アプリの作りのまま。前の面を隠さない)
  const panel = (i, motion) => (
    <div key={i} className={`slide ${motion}`} style={{ animationDuration: `${ms}ms` }}>
      <UI.Heading>{STEPS[i][0]}</UI.Heading>
      <p>{STEPS[i][1]}</p>
      <UI.Button id={`btn_pick_${i + 1}`} className="primary" onClick={() => report(`slide:pick${i + 1}`)}>{STEPS[i][2]}</UI.Button>
      {i > 0 && <UI.Button id={`btn_slide_prev_${i + 1}`} onClick={() => go(i - 1)}>前の面へ</UI.Button>}
      {i < STEPS.length - 1 && <UI.Button id={`btn_slide_next_${i + 1}`} onClick={() => go(i + 1)}>次の面へ</UI.Button>}
    </div>
  );
  return (
    <Page title="横に滑る切り替え">
      <Flow state={from === null ? `step:${step + 1}` : "moving"} />
      <div className="stage">
        {from !== null && panel(from, back ? "out-right" : "out-left")}
        {panel(step, from === null ? "" : back ? "in-left" : "in-right")}
      </div>
      <UI.Button id="btn_back" onClick={() => navigate(-1)}>戻る</UI.Button>
    </Page>
  );
}

function ViewTransition() {
  const ms = useDuration();
  const { report } = useFlows();
  const navigate = useNavigate();
  const [detail, setDetail] = useState(false);
  const change = (next) => {
    document.documentElement.style.setProperty("--vt-ms", `${ms}ms`);
    const apply = () => { setDetail(next); report(`view:${next ? "detail" : "list"}`); };
    if (document.startViewTransition) document.startViewTransition(() => flushSync(apply));
    else apply();
  };
  return (
    <Page title="なめらかな切り替え">
      <Flow state={detail ? "detail" : "list"} />
      <section className="fpart vt">
        {detail ? (
          <>
            <UI.Heading>露天風呂付きの客室</UI.Heading>
            <p>お部屋の露天風呂から紅葉が見えます。</p>
            <UI.Button id="btn_vt_close" onClick={() => change(false)}>一覧の面に戻す</UI.Button>
          </>
        ) : (
          <>
            <UI.Heading>おすすめの客室</UI.Heading>
            <p>人気の客室をまとめました。</p>
            <UI.Button id="btn_vt_open" className="primary" onClick={() => change(true)}>客室の詳細を開く</UI.Button>
          </>
        )}
      </section>
      <UI.Button id="btn_back" onClick={() => navigate(-1)}>戻る</UI.Button>
    </Page>
  );
}

// 読み込みの遅れは固定。一度読んだ後は React が持つので、次からは待たない
const LazyGuide = lazy(async () => {
  await new Promise((resolve) => setTimeout(resolve, 1000));
  return import("./LazyGuide.jsx");
});

const Lazy = () => (
  <Page title="遅れて読む画面">
    <Suspense fallback={<><Flow state="loading" /><Spinner /></>}>
      <LazyGuide />
    </Suspense>
  </Page>
);

const Transition = () => (
  <Page title="切り替えの動き">
    <Part title="横に滑る" note="300ミリ秒で入れ替わります。">
      <UI.ButtonLink id="btn_slide" to="/flows/transition/slide">滑る画面を開く</UI.ButtonLink>
    </Part>
    <Part title="なめらかな切り替え" note="ブラウザの View Transitions を使います。">
      <UI.ButtonLink id="btn_vt" to="/flows/transition/view">なめらかな画面を開く</UI.ButtonLink>
    </Part>
    <Part title="遅れて読む画面" note="画面の部品を開くときに取りに行きます。">
      <UI.ButtonLink id="btn_lazy" to="/flows/transition/lazy">ご利用案内を開く</UI.ButtonLink>
    </Part>
  </Page>
);

export const transitionRoutes = [
  ["transition", <Transition />],
  ["transition/slide", <Slide />],
  ["transition/view", <ViewTransition />],
  ["transition/lazy", <Lazy />],
];
