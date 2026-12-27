import { useEffect } from "react";
import { ROOT, UI } from "../ui.js";
import { Flow, Page, Part, useFlows } from "./common.jsx";

function Windows() {
  const { report } = useFlows();
  useEffect(() => {
    const onMessage = (e) => { if (e.origin === window.location.origin && e.data?.flows) report(`window:${e.data.flows}`); };
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  });
  return (
    <Page title="窓と外部リンク">
      <Flow state="ready" />
      <Part title="新しい窓">
        <p className="flink"><UI.Anchor id="link_blank" href={`${ROOT}/flows/srv/child`} newWindow>利用規約を新しい窓で開く</UI.Anchor></p>
        <UI.Button id="btn_window_open" onClick={() => window.open(`${ROOT}/flows/window/child`)}>地図の窓を開く</UI.Button>
      </Part>
      <Part title="アプリが扱わないリンク" note="この画面の殻は扱いません。押しても何も変わりません。">
        <p className="flink"><UI.Anchor id="link_download" href={`${ROOT}/flows/srv/receipt`} download="receipt.csv">領収書をダウンロード</UI.Anchor></p>
        <p className="flink"><UI.Anchor id="link_tel" href="tel:0312345678">電話で問い合わせる</UI.Anchor></p>
        <p className="flink"><UI.Anchor id="link_mail" href="mailto:info@example.com">メールで問い合わせる</UI.Anchor></p>
        <p className="flink"><UI.Anchor id="link_scheme" href="e2ezunknown://open">専用アプリで開く</UI.Anchor></p>
      </Part>
      <Part title="枠の中の移動" note="枠の中だけが移ります。">
        <UI.Frame id="frame_info" name="施設の案内" className="info-frame" src={`${ROOT}/flows/srv/frame/1`} />
      </Part>
    </Page>
  );
}

function Child() {
  const close = () => {
    window.opener?.postMessage({ flows: "closed" }, window.location.origin);
    window.close();
  };
  return (
    <Page title="地図の窓">
      <Flow state="child" />
      <p>宿は駅の北口から歩いて5分です。</p>
      <UI.Button id="btn_window_close" className="primary" onClick={close}>この窓を閉じる</UI.Button>
    </Page>
  );
}

export const windowRoutes = [["window", <Windows />], ["window/child", <Child />]];
