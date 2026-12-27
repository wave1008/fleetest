import { useState } from "react";
import { Navigate, useNavigate, useParams } from "react-router-dom";
import { UI } from "../ui.js";
import { Flow, Page, useFlows } from "./common.jsx";

const MEALS = [["none", "食事なし"], ["breakfast", "朝食のみ"], ["both", "夕朝食付き"]];
const PAYMENTS = ["現地で支払う", "カードで支払う", "振り込み"];
const STEPS = ["日程", "代表者", "食事", "支払い"];
const base = "/flows/wizard";

/** n 段目の必須の入力がそろっているか(途中の URL を直接開いた回は先頭へ戻す) */
const filled = [
  (w) => !!w.date,
  (w) => !!w.name,
  (w) => !!w.meal,
  (w) => !!w.payment,
];
const reachable = (wizard, step) => filled.slice(0, step - 1).every((f) => f(wizard));

function Stepper({ step }) {
  return (
    <ol className="stepper">
      {STEPS.map((name, i) => <li key={name} className={i + 1 === step ? "now" : i + 1 < step ? "past" : ""}><span>{i + 1}</span>{name}</li>)}
    </ol>
  );
}

function Step() {
  const step = Number(useParams().step);
  const { wizard, setWizard } = useFlows();
  const navigate = useNavigate();
  const [error, setError] = useState("");
  if (!(step >= 1 && step <= 4) || !reachable(wizard, step)) return <><UI.Title>段階の入力</UI.Title><Navigate to={`${base}/1`} replace /></>;
  const set = (key) => (value) => { setWizard({ ...wizard, [key]: value }); setError(""); };
  const next = () => {
    if (!filled[step - 1]({ payment: PAYMENTS[0], ...wizard })) return setError("入力してください");
    if (step === 4) { setWizard({ payment: PAYMENTS[0], ...wizard }); return navigate(`${base}/confirm`); }
    setError("");
    navigate(`${base}/${step + 1}`);
  };
  return (
    <Page title={`${step}. ${STEPS[step - 1]}`}>
      <Flow state={`step:${step}`} />
      <Stepper step={step} />
      <section className="fpart" key={step}>
        {step === 1 && <UI.Input id="date_stay" text="宿泊日" type="date" defaultValue={wizard.date ?? ""} onValue={set("date")} />}
        {step === 2 && <UI.Input id="field_leader" text="代表者の名前" type="text" defaultValue={wizard.name ?? ""} onValue={set("name")} />}
        {step === 2 && <UI.Input id="field_leader_tel" text="連絡先の電話" type="tel" defaultValue={wizard.tel ?? ""} onValue={set("tel")} />}
        {step === 3 && <UI.Radios name="meal" text="食事" options={MEALS} onValue={set("meal")} />}
        {step === 3 && <p id="txt_meal">{`選んだ食事:${MEALS.find(([k]) => k === wizard.meal)?.[1] ?? "未選択"}`}</p>}
        {step === 4 && <UI.Select id="sel_payment" text="支払い方法" options={PAYMENTS} initial={wizard.payment ?? PAYMENTS[0]} onValue={set("payment")} />}
        {error && <p id="txt_wizard_error" className="error">{error}</p>}
      </section>
      {step > 1 && <UI.Button id="btn_wizard_back" onClick={() => navigate(-1)}>前へ</UI.Button>}
      <UI.Button id="btn_wizard_next" className="primary" onClick={next}>{step === 4 ? "内容を確認" : "次へ"}</UI.Button>
    </Page>
  );
}

function Confirm() {
  const { wizard, setWizard, report } = useFlows();
  const navigate = useNavigate();
  if (!reachable(wizard, 5)) return <><UI.Title>段階の入力</UI.Title><Navigate to={`${base}/1`} replace /></>;
  const send = () => { report("wizard:sent"); navigate(`${base}/done`, { replace: true }); };
  return (
    <Page title="内容の確認">
      <Flow state="confirm" />
      <UI.Table id="tbl_confirm" caption="入力した内容" head={["項目", "内容"]} rows={[
        ["宿泊日", wizard.date], ["代表者", wizard.name], ["電話", wizard.tel || "未入力"],
        ["食事", MEALS.find(([k]) => k === wizard.meal)[1]], ["支払い", wizard.payment],
      ]} />
      <UI.Button id="btn_wizard_back" onClick={() => navigate(-1)}>修正する</UI.Button>
      <UI.Button id="btn_wizard_send" className="primary" onClick={send}>この内容で申し込む</UI.Button>
      <UI.Button id="btn_wizard_reset" onClick={() => { setWizard({}); navigate(`${base}/1`, { replace: true }); }}>最初からやり直す</UI.Button>
    </Page>
  );
}

const Done = () => {
  const { wizard, setWizard } = useFlows();
  const navigate = useNavigate();
  return (
    <Page title="申し込み完了">
      <Flow state="done" />
      <section className="fpart"><p className="big">お申し込みを受け付けました。</p><p>{wizard.name ? `${wizard.name} 様、当日をお待ちしています。` : "当日をお待ちしています。"}</p></section>
      <UI.Button id="btn_wizard_again" onClick={() => { setWizard({}); navigate(`${base}/1`); }}>別の申し込みをする</UI.Button>
    </Page>
  );
};

const Start = () => <Navigate to={`${base}/1`} replace />;

export const wizardRoutes = [
  ["wizard", <><UI.Title>段階の入力</UI.Title><Start /></>],
  ["wizard/confirm", <Confirm />],
  ["wizard/done", <Done />],
  ["wizard/:step", <Step />],
];
