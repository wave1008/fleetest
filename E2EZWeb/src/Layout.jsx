import { useEffect, useRef, useState } from "react";
import { Outlet, useLocation, useNavigationType } from "react-router-dom";
import { PLAIN, UI } from "./ui.js";

// 幅の3段階。app.css の @media と同じ条件で決める(innerWidth の比較にすると端数の幅で CSS と食い違いうる)
const tierNow = () => (matchMedia("(min-width: 1024px)").matches ? "wide" : matchMedia("(min-width: 600px)").matches ? "medium" : "narrow");
const LINKS = [["/", "ホーム"], ["/parts", "部品"], ["/catalog", "カタログ"], ["/flows", "遷移"], ["/hidden", "隠し方"], ["/search", "宿を探す"], ["/bookings", "予約一覧"]];

export function Layout() {
  const [size, setSize] = useState({ tier: tierNow(), width: window.innerWidth });
  const [open, setOpen] = useState(false);
  const location = useLocation();
  const navigationType = useNavigationType();
  const menuButton = useRef(null), closeButton = useRef(null), main = useRef(null);
  // 開いたまま幅が広がると、CSS が引き出しを消した後も背面が inert のまま残る → 狭い幅のときだけ開いているとみなす
  const shown = open && size.tier === "narrow";

  useEffect(() => {
    const onResize = () => {
      const tier = tierNow();
      setSize({ tier, width: window.innerWidth });
      if (tier !== "narrow") setOpen(false);
    };
    window.addEventListener("resize", onResize);
    return () => window.removeEventListener("resize", onResize);
  }, []);

  // key は同じ画面のリンクを押したときも変わる(pathname だと閉じない)
  useEffect(() => setOpen(false), [location.key]);

  // 画面を移ったら先頭から見せる(「戻る」はブラウザの復元に任せる)
  useEffect(() => { if (navigationType !== "POP") window.scrollTo(0, 0); }, [location.pathname]);

  // 設定していない版は、題名・フォーカス・Esc・inert のどれも扱わない(以下の PLAIN)。
  // 画面を移ったら題名を変え、見出しへフォーカスを移す(最初の表示では奪わない)
  const lastPath = useRef(location.pathname), headingWanted = useRef(false), wasShown = useRef(false);
  useEffect(() => {
    if (PLAIN) return;
    document.title = `${main.current.querySelector("h1").textContent} | E2EZ 予約`;
    if (lastPath.current !== location.pathname) headingWanted.current = true;
    lastPath.current = location.pathname;
  }, [location.pathname]);

  // フォーカスは引き出しが閉じ切ってから移す(背面が inert の間は focus() が効かない)
  useEffect(() => {
    if (PLAIN) return;
    if (shown) closeButton.current.focus();
    else if (headingWanted.current || (wasShown.current && size.tier !== "narrow")) main.current.querySelector("h1").focus();   // 広い幅ではメニューボタンが消えている
    else if (wasShown.current) menuButton.current.focus();
    if (!shown) headingWanted.current = false;
    wasShown.current = shown;
  }, [shown, location.pathname]);

  useEffect(() => {
    if (!shown || PLAIN) return;
    const onKey = (e) => { if (e.key === "Escape") setOpen(false); };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [shown]);

  const links = (prefix) => LINKS.map(([to, label]) => (
    <UI.Link key={to} to={to} id={`${prefix}${to === "/" ? "home" : to.slice(1)}`}>{label}</UI.Link>
  ));
  return (
    <>
      <UI.Header className="header" inert={shown}>
        <UI.Button id="btn_menu" ref={menuButton} className="only-narrow" aria-expanded={shown} aria-controls="nav_drawer" onClick={() => setOpen(true)}>メニュー</UI.Button>
        <span id="txt_layout">{`layout=${size.tier}`}</span>
        <span id="txt_a11y">{`a11y=${PLAIN ? "off" : "on"}`}</span>
        <span id="txt_width">{`width=${size.width}`}</span>
        {/* 罠: 狭い幅でも上部メニューは DOM に残し、CSS だけで隠す(引き出しと同じ名前のリンクが2組ある) */}
        <UI.Nav id="nav_top" name="上部メニュー" className="not-narrow">{links("top_")}</UI.Nav>
      </UI.Header>
      {/* 罠: 閉じた引き出しは画面の外へ動かすだけで、DOM と大きさは残る(設定した版は inert なのでフォーカスは入らない) */}
      <UI.Nav id="nav_drawer" name="引き出しメニュー" inert={!shown} className={shown ? "drawer open" : "drawer"}>
        <UI.Button id="btn_menu_close" ref={closeButton} onClick={() => setOpen(false)}>メニューを閉じる</UI.Button>
        {links("drawer_")}
      </UI.Nav>
      <UI.Main className="main" ref={main} inert={shown}><Outlet /></UI.Main>
    </>
  );
}
