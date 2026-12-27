import { ROOT, UI } from "../ui.js";
import { Page, Part } from "./common.jsx";

// 行き先はすべてサーバーが組み立てる HTML(server/flows.mjs)
const srv = (path) => `${ROOT}/flows/srv/${path}`;

const Server = () => (
  <Page title="サーバーの移動">
    <Part title="転送" note="開いた先は、到着した画面に書かれます。">
      <p className="flink"><UI.Anchor id="link_redirect" href={srv("redirect")}>2回の転送で開く</UI.Anchor></p>
      <p className="flink"><UI.Anchor id="link_refresh" href={srv("refresh")}>自動で切り替わるページを開く</UI.Anchor></p>
      <p className="flink"><UI.Anchor id="link_replace" href={srv("replace")}>履歴に残らず移るページを開く</UI.Anchor></p>
      <p className="flink"><UI.Anchor id="link_later" href={srv("later")}>3秒後に移るページを開く</UI.Anchor></p>
    </Part>
    <Part title="フォーム送信">
      <p className="flink"><UI.Anchor id="link_form" href={srv("form")}>問い合わせフォームを開く</UI.Anchor></p>
      <p className="flink"><UI.Anchor id="link_search" href={srv("search")}>サーバーで宿を探す</UI.Anchor></p>
    </Part>
  </Page>
);

export const serverRoutes = [["server", <Server />]];
