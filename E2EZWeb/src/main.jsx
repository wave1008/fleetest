import { createRoot } from "react-dom/client";
import { BrowserRouter, Route, Routes } from "react-router-dom";
import { Layout } from "./Layout.jsx";
import { Parts } from "./Parts.jsx";
import { Hidden } from "./Hidden.jsx";
import { Search } from "./Search.jsx";
import { Room } from "./Room.jsx";
import { Book } from "./Book.jsx";
import { Bookings } from "./Bookings.jsx";
import { Catalog, CatalogPage } from "./catalog/Catalog.jsx";
import { Flows } from "./flows/Flows.jsx";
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
    <div className="hero">
      <UI.Title>ホーム</UI.Title>
      <p>湯けむりの宿から海辺のリゾートまで、45の宿を探して予約できます。</p>
      <UI.ButtonLink id="btn_hero" to="/search">空いている宿を見る</UI.ButtonLink>
    </div>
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
        <Route path="/search" element={<Search />} />
        <Route path="/rooms/:id" element={<Room />} />
        <Route path="/book/:id" element={<Book />} />
        <Route path="/bookings" element={<Bookings />} />
        <Route path="/catalog" element={<Catalog />} />
        <Route path="/catalog/:name" element={<CatalogPage />} />
        <Route path="/flows/*" element={<Flows />} />
        <Route path="*" element={<UI.Title>ページがありません</UI.Title>} />
      </Route>
    </Routes>
  </BrowserRouter>
);
