import { useEffect, useState } from "react";
import { Navigate, useLocation, useNavigate, useSearchParams } from "react-router-dom";
import { useLoad, yen } from "../api.js";
import { UI } from "../ui.js";
import { Flow, Page, Part, Spinner, post, useFlows } from "./common.jsx";

/** ログイン後に戻る先。この分類の中だけを受ける */
const useNext = () => {
  const next = useSearchParams()[0].get("next") ?? "";
  return next.startsWith("/flows/auth/") ? next : "/flows/auth/mypage";
};
const loginPath = (from) => `/flows/auth/login?next=${encodeURIComponent(from)}`;

function Auth() {
  const { status, body } = useLoad("/api/flows/me");
  const state = status === "loading" ? "loading" : status === 200 ? "signedin" : "signedout";
  return (
    <Page title="ログイン">
      <Flow state={state} />
      <p>{state === "signedin" ? `${body.name} さんでログインしています。` : "ログインしていません。"}</p>
      <Part title="ログインが必要な画面" note="ログインすると、開こうとした画面に戻ります。">
        <UI.ButtonLink id="btn_mypage" className="primary" to="/flows/auth/mypage">マイページを開く</UI.ButtonLink>
        <UI.ButtonLink id="btn_stays" to="/flows/auth/stays">宿泊の記録を開く</UI.ButtonLink>
      </Part>
    </Page>
  );
}

function Login() {
  const navigate = useNavigate();
  const next = useNext();
  const [id, setId] = useState(""), [password, setPassword] = useState("");
  const [error, setError] = useState(""), [busy, setBusy] = useState(false);
  const expired = useSearchParams()[0].get("expired") === "1";
  const submit = async () => {
    setBusy(true);
    const r = await post("/api/flows/login", { id, password });
    setBusy(false);
    if (r.status !== 200) return setError(r.body.error ?? "ログインできませんでした");
    navigate(`/flows/auth/code?next=${encodeURIComponent(next)}`, { replace: true });
  };
  return (
    <Page title="会員ログイン">
      <Flow state={error ? "error" : expired ? "expired" : "login"} />
      {expired && <p className="error">ログインの期限が切れました。もう一度ログインしてください。</p>}
      <p className="note">テスト用の会員は ID「guest」、パスワード「onsen123」です。</p>
      <UI.Form className="fpart" onSubmit={submit}>
        <UI.Input id="field_login_id" text="会員ID" type="text" autoCapitalize="none" autoComplete="username" onValue={setId} />
        <UI.Input id="field_login_password" text="パスワード" type="password" autoComplete="current-password" onValue={setPassword} />
        {error && <p id="txt_login_error" className="error">{error}</p>}
        <UI.SubmitButton id="btn_login" className="primary" disabled={busy} onClick={submit}>ログインする</UI.SubmitButton>
      </UI.Form>
    </Page>
  );
}

function Code() {
  const navigate = useNavigate();
  const next = useNext();
  const [code, setCode] = useState(""), [error, setError] = useState("");
  const submit = async () => {
    const r = await post("/api/flows/code", { code });
    if (r.status !== 200) return setError(r.body.error ?? "確認できませんでした");
    navigate(next, { replace: true });
  };
  return (
    <Page title="確認コード">
      <Flow state={error ? "error" : "code"} />
      <p className="note">登録の電話に送った6桁の番号を入力してください(テストでは 135790)。</p>
      <UI.Form className="fpart" onSubmit={submit}>
        <UI.Input id="field_code" text="確認コード" type="text" inputMode="numeric" autoComplete="one-time-code" maxLength={6} onValue={setCode} />
        {error && <p id="txt_code_error" className="error">{error}</p>}
        <UI.SubmitButton id="btn_code" className="primary" onClick={submit}>確認する</UI.SubmitButton>
      </UI.Form>
    </Page>
  );
}

/** 未ログインならログインへ移し、今の画面を next に持つ */
function Guard({ title, children }) {
  const { pathname } = useLocation();
  const { status, body } = useLoad("/api/flows/me");
  if (status === 401) return <><UI.Title>{title}</UI.Title><Navigate to={loginPath(pathname)} replace /></>;
  return (
    <Page title={title}>
      {status === 200 ? children(body) : <><Flow state={status === "loading" ? "loading" : "error"} /><Spinner /></>}
    </Page>
  );
}

function Member({ name }) {
  const { report } = useFlows();
  const navigate = useNavigate();
  const [state, setState] = useState("signedin");
  const [points, setPoints] = useState(null);
  const { pathname } = useLocation();
  const readPoints = async () => {
    const r = await fetch("/api/flows/points").catch(() => null);
    if (r?.status === 401) return navigate(`${loginPath(pathname)}&expired=1`, { replace: true });
    setPoints((await r.json()).points);
    report("points:shown");
  };
  const expire = async () => { await post("/api/flows/expire"); setState("expire-set"); report("expire:set"); };
  const logout = async () => { await post("/api/flows/logout"); navigate("/flows/auth", { replace: true }); };
  return (
    <>
      <Flow state={state} />
      <p id="txt_member" className="big">{`${name} さん`}</p>
      <section className="fpart">
        <UI.Button id="btn_points" className="primary" onClick={readPoints}>ポイントを確かめる</UI.Button>
        {points !== null && <p id="txt_points">{`保有ポイント ${yen(points)}`}</p>}
      </section>
      <section className="fpart">
        <UI.Button id="btn_expire" onClick={expire}>ログインの期限を切らす</UI.Button>
        <UI.Button id="btn_logout" onClick={logout}>ログアウト</UI.Button>
      </section>
    </>
  );
}

const MyPage = () => <Guard title="マイページ">{(me) => <Member name={me.name} />}</Guard>;
const Stays = () => (
  <Guard title="宿泊の記録">
    {() => <><Flow state="signedin" /><p className="fpart">2026年の宿泊は2回です。</p><UI.ButtonLink to="/flows/auth" id="btn_auth_home">ログインの画面へ</UI.ButtonLink></>}
  </Guard>
);

export const authRoutes = [
  ["auth", <Auth />],
  ["auth/login", <Login />],
  ["auth/code", <Code />],
  ["auth/mypage", <MyPage />],
  ["auth/stays", <Stays />],
];
