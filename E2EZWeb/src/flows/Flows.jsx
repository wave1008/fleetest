import { useState } from "react";
import { Route, Routes, useLocation } from "react-router-dom";
import { UI } from "../ui.js";
import { FlowsContext } from "./common.jsx";
import "./flows.css";
import { moveRoutes } from "./Move.jsx";
import { serverRoutes } from "./Server.jsx";
import { historyRoutes } from "./History.jsx";
import { transitionRoutes } from "./Transition.jsx";
import { windowRoutes } from "./Window.jsx";
import { authRoutes } from "./Auth.jsx";
import { statusRoutes } from "./Status.jsx";
import { saveRoutes } from "./Save.jsx";
import { liveRoutes } from "./Live.jsx";
import { wizardRoutes } from "./Wizard.jsx";

// 画面の移り方と通信の形の一覧。画面と #id は docs/catalog/flows.md(片方だけ変えない)
const GROUPS = [
  ["move", "移動の基本", "push・置き換え・# 移動・再読み込み", moveRoutes],
  ["server", "サーバーの移動", "転送・自動で移る・フォーム送信", serverRoutes],
  ["history", "戻ると復元", "位置の復元・階層・モーダル", historyRoutes],
  ["transition", "切り替えの動き", "横に滑る・遅れて読む画面", transitionRoutes],
  ["window", "窓と外部リンク", "新しい窓・電話・枠の中", windowRoutes],
  ["auth", "ログイン", "確認コード・期限切れ", authRoutes],
  ["status", "通信の状態", "遅い・失敗・空・古い応答", statusRoutes],
  ["save", "保存と確認", "自動保存・二重送信・破棄の確認", saveRoutes],
  ["live", "自動で変わる", "定期更新・通知・残り時間", liveRoutes],
  ["wizard", "段階の入力", "4段の入力と確認", wizardRoutes],
];

const Index = () => (
  <>
    <UI.Title>遷移</UI.Title>
    <UI.List id="list_flows" className="cards">
      {GROUPS.map(([name, title, note]) => (
        <UI.Item key={name}>
          <UI.Card id={`card_${name}`} to={`/flows/${name}`}><strong className="card-name">{title}</strong><span className="card-meta">{note}</span></UI.Card>
        </UI.Item>
      ))}
    </UI.List>
  </>
);

export function Flows() {
  const group = useLocation().pathname.split("/")[2] ?? "";
  // last は分類ごと(同じ分類の中の移動では残る)
  const [result, setResult] = useState({ group, last: "none" });
  const [wizard, setWizard] = useState({});
  const context = {
    last: result.group === group ? result.last : "none",
    report: (last) => setResult({ group, last }),
    wizard, setWizard,
  };
  return (
    <FlowsContext.Provider value={context}>
      <Routes>
        <Route index element={<Index />} />
        {GROUPS.flatMap(([, , , routes]) => routes.map(([path, element]) => <Route key={path} path={path} element={element} />))}
        <Route path="*" element={<UI.Title>ページがありません</UI.Title>} />
      </Routes>
    </FlowsContext.Provider>
  );
}
