import { createRoot } from "react-dom/client";
import { BrowserRouter, Route, Routes } from "react-router-dom";
import { Layout } from "./Layout.jsx";
import { Parts } from "./Parts.jsx";
import { Hidden } from "./Hidden.jsx";
import { PLAIN, ROOT, UI } from "./ui.js";
import "./app.css";

// 「戻る」でメモリから復元されたページは古い状態のまま。読み直して iOS と Android をそろえる(Android の WebView は復元しない)
window.addEventListener("pageshow", (e) => { if (e.persisted) window.location.reload(); });

if (PLAIN) {
  document.documentElement.removeAttribute("lang");
  document.documentElement.classList.add("plain");
}

const Home = () => (
  <>
    <UI.Title>ホーム</UI.Title>
    <p><UI.Anchor id="link_mode" href={PLAIN ? "/" : "/noa11y/"}>{PLAIN ? "設定した版へ" : "設定していない版へ"}</UI.Anchor></p>
  </>
);

createRoot(document.getElementById("root")).render(
  <BrowserRouter basename={ROOT || "/"}>
    <Routes>
      <Route element={<Layout />}>
        <Route path="/" element={<Home />} />
        <Route path="/parts" element={<Parts />} />
        <Route path="/hidden" element={<Hidden />} />
        <Route path="*" element={<UI.Title>ページがありません</UI.Title>} />
      </Route>
    </Routes>
  </BrowserRouter>
);
