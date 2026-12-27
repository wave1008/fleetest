import { useNavigate } from "react-router-dom";
import { UI } from "../ui.js";
import { Flow, useFlows } from "./common.jsx";

export default function LazyGuide() {
  const { report } = useFlows();
  const navigate = useNavigate();
  return (
    <>
      <Flow state="loaded" />
      <section className="fpart">
        <UI.Heading>ご利用案内</UI.Heading>
        <p>浴衣とタオルはお部屋にあります。大浴場は朝6時から入れます。</p>
        <UI.Button id="btn_guide_ok" className="primary" onClick={() => report("guide:read")}>読みました</UI.Button>
        <UI.Button id="btn_back" onClick={() => navigate(-1)}>戻る</UI.Button>
      </section>
    </>
  );
}
