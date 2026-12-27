import { useEffect, useState } from "react";
import { PLAIN } from "../ui.js";
import { Section } from "./Catalog.jsx";
import "./Navigation.css";

/** 設定した版は as(と a の属性)、設定していない版は plain に onClick を付けただけ。見た目は className で同じにする */
export function H({ as = "button", plain = "div", a, children, ...rest }) {
  const Tag = PLAIN ? plain : as;
  const extra = PLAIN ? {} : { ...(as === "button" ? { type: "button" } : {}), ...a };
  return <Tag {...rest} {...extra}>{children}</Tag>;
}

const CRUMBS = [["home", "ホーム"], ["kyoto", "京都"], ["higashiyama", "東山"]];
const HTABS = [["all", "すべて"], ["onsen", "温泉"], ["roten", "露天風呂"], ["sea", "海が見える"], ["breakfast", "朝食付き"], ["station", "駅から近い"], ["pet", "ペット可"], ["nosmoking", "禁煙"], ["parking", "駐車場あり"], ["meeting", "会議室"]];
const VTABS = [["basic", "基本情報", "創業1962年。全18室の小さな宿です。"], ["access", "アクセス", "京阪 祇園四条駅から徒歩8分。"], ["fee", "料金の目安", "1泊2食付き 18,000円から。"], ["cancel", "取消の規定", "3日前から宿泊料の30%をいただきます。"]];
const STEPS = ["入力", "確認", "完了"];
const DETAILS = [["pet", "ペットは泊まれますか", "小型犬のみ、1室1匹までお泊まりいただけます。"], ["park", "駐車場はありますか", "敷地内に6台分。1泊500円です。"]];
const SINGLE = [["in", "チェックインは何時ですか", "15時から18時の間にお越しください。"], ["out", "チェックアウトは何時ですか", "10時までです。延長は1時間1,000円です。"], ["pay", "支払い方法を教えてください", "現地でのカード払いと事前決済を選べます。"]];
const MULTI = [["bath", "大浴場", "檜の内湯と露天風呂。夜通し利用できます。"], ["meal", "お食事", "季節の京会席をお部屋でお出しします。"]];
const TREE = [
  { key: "kansai", label: "関西", kids: [{ key: "kyoto", label: "京都府", kids: [{ key: "gion", label: "祇園" }, { key: "arashiyama", label: "嵐山" }] }, { key: "osaka", label: "大阪府" }] },
  { key: "kanto", label: "関東", kids: [{ key: "hakone", label: "箱根" }, { key: "nikko", label: "日光" }] },
];
const BAR = [["home", "見つける", "M3 11 12 3l9 8v10h-6v-6H9v6H3z"], ["heart", "お気に入り", "M12 21 4 13a5 5 0 0 1 8-6 5 5 0 0 1 8 6z"], ["cal", "予約", "M4 5h16v16H4zM4 10h16M8 3v4M16 3v4"], ["user", "アカウント", "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21c1-5 15-5 16 0"]];
const MEGA = [
  ["area", "エリアから", [["近畿", [["kyoto", "京都の宿"], ["nara", "奈良の宿"], ["kobe", "神戸の宿"]]], ["北の旅", [["sapporo", "札幌の宿"], ["hakodate", "函館の宿"]]]]],
  ["theme", "特集から", [["季節", [["momiji", "紅葉の宿"], ["yuki", "雪見の宿"]]], ["目的", [["anniv", "記念日の宿"], ["solo", "一人旅の宿"]]]]],
];

const Breadcrumb = ({ report }) => (
  <H as="nav" a={{ "aria-label": "パンくず" }}>
    <H as="ol" className="nv-crumbs">
      {CRUMBS.map(([key, label]) => (
        <H as="li" key={key}><H as="a" plain="span" id={`crumb_${key}`} className="nv-crumb" a={{ href: `#crumb_${key}` }} onClick={(e) => { e.preventDefault(); report(`crumb:${key}`); }}>{label}</H></H>
      ))}
      <H as="li"><H as="span" plain="span" className="nv-crumb current" a={{ "aria-current": "page" }}>宿の詳細</H></H>
    </H>
  </H>
);

function Pager({ report }) {
  const [page, setPage] = useState(1);
  const go = (n) => { setPage(n); report(`page:${n}`); };
  const near = [...new Set([1, page - 1, page, page + 1, 9])].filter((n) => n >= 1 && n <= 9);
  if (page <= 2) near.splice(0, near.length, 1, 2, 3, 9);
  if (page >= 8) near.splice(0, near.length, 1, 7, 8, 9);
  const items = near.flatMap((n, i) => (i && n - near[i - 1] > 1 ? [`gap${i}`, n] : [n]));
  const arrow = (id, label, to, off) => (
    <H id={id} className={`nv-page wide${off ? " off" : ""}`} a={{ disabled: off }} onClick={() => !off && go(to)}>{label}</H>
  );
  return (
    <>
      <H as="nav" a={{ "aria-label": "検索結果のページ" }} className="nv-pager">
        {arrow("page_prev", "前へ", page - 1, page === 1)}
        {items.map((n) => (typeof n === "string" ? <span key={n} className="nv-gap">…</span>
          : <H key={n} id={`page_${n}`} className={`nv-page${n === page ? " on" : ""}`} a={{ "aria-current": n === page ? "page" : undefined }} onClick={() => go(n)}>{n}</H>))}
        {arrow("page_next", "次へ", page + 1, page === 9)}
      </H>
      <p className="nv-note" id="txt_page">{`${page} / 9 ページ`}</p>
    </>
  );
}

function ScrollTabs({ report }) {
  const [on, setOn] = useState("all");
  return (
    <>
      <H as="div" id="htabs" className="nv-htabs" a={{ role: "tablist", "aria-label": "こだわり" }}>
        {HTABS.map(([key, label]) => (
          <H key={key} id={`htab_${key}`} className={`nv-htab${on === key ? " on" : ""}`} a={{ role: "tab", "aria-selected": on === key }} onClick={() => { setOn(key); report(`htab:${key}`); }}>{label}</H>
        ))}
      </H>
      <p className="nv-panel">{`表示中の条件: ${HTABS.find(([k]) => k === on)[1]}`}</p>
    </>
  );
}

function SideTabs({ report }) {
  const [on, setOn] = useState(0);
  return (
    <div className="nv-vtabs">
      <H as="div" className="nv-vlist" a={{ role: "tablist", "aria-label": "宿の情報", "aria-orientation": "vertical" }}>
        {VTABS.map(([key, label], i) => (
          <H key={key} id={`vtab_${key}`} className={`nv-vtab${on === i ? " on" : ""}`} a={{ role: "tab", "aria-selected": on === i }} onClick={() => { setOn(i); report(`vtab:${key}`); }}>{label}</H>
        ))}
      </H>
      <H as="div" className="nv-vpanel" a={{ role: "tabpanel", "aria-label": VTABS[on][1] }}>{VTABS[on][2]}</H>
    </div>
  );
}

function Stepper({ report }) {
  const [step, setStep] = useState(0);
  const go = (n) => { setStep(n); report(`step:${n + 1}`); };
  return (
    <>
      <H as="ol" className="nv-steps">
        {STEPS.map((label, i) => (
          <H as="li" key={label} id={`step_${i + 1}`} className={`nv-step${i === step ? " on" : ""}${i < step ? " done" : ""}`} a={{ "aria-current": i === step ? "step" : undefined }}>
            <span className="nv-num">{i + 1}</span><span>{label}</span>
          </H>
        ))}
      </H>
      <p className="nv-panel">{["お名前と人数を入力してください。", "内容を確かめてください。", "予約を受け付けました。"][step]}</p>
      <H as="div" plain="div" className="nv-row">
        <H id="step_back" className={`btn${step === 0 ? " off" : ""}`} a={{ disabled: step === 0 }} onClick={() => step && go(step - 1)}>戻る</H>
        <H id="step_next" className={`btn primary${step === 2 ? " off" : ""}`} a={{ disabled: step === 2 }} onClick={() => step < 2 && go(step + 1)}>次へ</H>
      </H>
    </>
  );
}

const Details = ({ report }) => DETAILS.map(([key, q, text]) => (
  PLAIN ? <PlainDetails key={key} id={`det_${key}`} q={q} text={text} onToggle={(open) => report(`details:${key}:${open ? "open" : "close"}`)} />
    : (
      <details key={key} className="nv-acc" onToggle={(e) => report(`details:${key}:${e.target.open ? "open" : "close"}`)}>
        <summary id={`det_${key}`} className="nv-q">{q}</summary>
        <div className="nv-a">{text}</div>
      </details>
    )
));

function PlainDetails({ id, q, text, onToggle }) {
  const [open, setOpen] = useState(false);
  return (
    <div className={`nv-acc${open ? " open" : ""}`}>
      <div id={id} className="nv-q" onClick={() => { setOpen(!open); onToggle(!open); }}>{q}</div>
      {open && <div className="nv-a">{text}</div>}
    </div>
  );
}

function Accordion({ name, items, single, report }) {
  const [open, setOpen] = useState([]);
  const toggle = (key) => {
    const was = open.includes(key);
    setOpen(was ? open.filter((k) => k !== key) : single ? [key] : [...open, key]);
    report(`${name}:${key}:${was ? "close" : "open"}`);
  };
  return items.map(([key, q, text]) => (
    <div key={key} className={`nv-acc${open.includes(key) ? " open" : ""}`}>
      <H as="h3" className="nv-h">
        <H id={`${name}_${key}`} className="nv-q chev" a={{ "aria-expanded": open.includes(key), "aria-controls": `${name}_${key}_body` }} onClick={() => toggle(key)}>{q}</H>
      </H>
      {open.includes(key) && <div id={`${name}_${key}_body`} className="nv-a">{text}</div>}
    </div>
  ));
}

function Tree({ report }) {
  const [open, setOpen] = useState(["kansai"]);
  const [picked, setPicked] = useState(null);
  const level = (nodes, depth) => (
    <H as="ul" className="nv-tree" a={depth === 1 ? { role: "tree", "aria-label": "エリアの一覧" } : { role: "group" }}>
      {nodes.map((n) => {
        const isOpen = open.includes(n.key);
        const press = () => {
          if (n.kids) { setOpen(isOpen ? open.filter((k) => k !== n.key) : [...open, n.key]); report(`tree:${n.key}:${isOpen ? "close" : "open"}`); }
          else { setPicked(n.key); report(`tree:${n.key}:pick`); }
        };
        return (
          <H as="li" key={n.key} a={{ role: "treeitem", "aria-expanded": n.kids ? isOpen : undefined, "aria-selected": n.kids ? undefined : picked === n.key, tabIndex: 0 }}>
            <div id={`tree_${n.key}`} className={`nv-node${n.kids ? (isOpen ? " branch open" : " branch") : ""}${picked === n.key ? " on" : ""}`} onClick={press}>{n.label}</div>
            {n.kids && isOpen && level(n.kids, depth + 1)}
          </H>
        );
      })}
    </H>
  );
  return level(TREE, 1);
}

function ReadMore({ report }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <p id="txt_story" className={open ? "nv-story" : "nv-story cut"}>
        鴨川のほとりに建つ当館は、町家を改装した小さな宿です。坪庭を望む客室では、朝は鳥の声で目が覚め、夕方には川を渡る風が通り抜けます。
        夕食は料理長が毎朝市場で選ぶ京野菜を中心にした会席で、締めの土鍋ご飯はおかわりもできます。大浴場は檜の香りが残る内湯と、
        小さな露天風呂の2つ。貸し切りは無料で、フロントの札を裏返すだけで使えます。最後までお読みいただいた方には、ウェルカム抹茶をご用意します。
      </p>
      <H id="btn_more_text" className="nv-textbtn" a={{ "aria-expanded": open, "aria-controls": "txt_story" }} onClick={() => { setOpen(!open); report(`readmore:${open ? "close" : "open"}`); }}>{open ? "閉じる" : "もっと読む"}</H>
    </>
  );
}

function BottomBar({ report }) {
  const [shown, setShown] = useState(false);
  const [on, setOn] = useState("home");
  return (
    <>
      <H id="btn_tabbar" className="btn" a={{ "aria-pressed": shown }} onClick={() => { setShown(!shown); report(`tabbar:${shown ? "hide" : "show"}`); }}>{shown ? "下のタブバーを隠す" : "下のタブバーを出す"}</H>
      {shown && (
        <H as="nav" a={{ "aria-label": "下のタブバー" }} className="nv-bar">
          {BAR.map(([key, label, d]) => (
            <H key={key} id={`bar_${key}`} className={`nv-baritem${on === key ? " on" : ""}`} a={{ "aria-current": on === key ? "page" : undefined }} onClick={() => { setOn(key); report(`bar:${key}`); }}>
              <span className="nv-baricon">
                <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true"><path d={d} /></svg>
                {key === "heart" && <span className="nv-count">3</span>}
              </span>
              <span>{label}</span>
            </H>
          ))}
        </H>
      )}
    </>
  );
}

function PageLinks({ report }) {
  const [far, setFar] = useState(false);
  useEffect(() => {
    const onScroll = () => setFar(window.scrollY > 600);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);
  const jump = (id, name) => (e) => { e.preventDefault(); document.getElementById(id).scrollIntoView(); report(`jump:${name}`); };
  return (
    <>
      <p id="nv_toc" className="nv-toc">
        <H as="a" plain="span" id="jump_mega" className="anchor" a={{ href: "#nv_mega" }} onClick={jump("nv_mega", "mega")}>特集メニューへ移る</H>
        <H as="a" plain="span" id="jump_crumb" className="anchor" a={{ href: "#page_title" }} onClick={jump("page_title", "title")}>題名へ移る</H>
      </p>
      <H id="btn_top" className="btn" onClick={() => { window.scrollTo(0, 0); report("top:button"); }}>ページの先頭へ戻る</H>
      {far && (
        <H id="btn_float_top" className="nv-float" a={{ "aria-label": "先頭へ" }} onClick={() => { window.scrollTo(0, 0); report("top:float"); }}>
          <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" aria-hidden="true"><path d="M5 15l7-7 7 7" /></svg>
        </H>
      )}
    </>
  );
}

function MegaMenu({ report }) {
  const [open, setOpen] = useState(null);
  return (
    <div id="nv_mega" className="nv-mega">
      <H as="div" className="nv-megabar">
        {MEGA.map(([key, label]) => (
          <H key={key} id={`mega_${key}`} className={`nv-megatop${open === key ? " on" : ""}`} a={{ "aria-expanded": open === key }} onClick={() => { setOpen(open === key ? null : key); report(`mega:${key}:${open === key ? "close" : "open"}`); }}>{label}</H>
        ))}
      </H>
      {MEGA.filter(([key]) => key === open).map(([key, , groups]) => (
        <div key={key} className="nv-megapanel">
          {groups.map(([title, links]) => (
            <div key={title}>
              <H as="h3" className="nv-megahead">{title}</H>
              <H as="ul" className="nv-megalist">
                {links.map(([k, text]) => (
                  <H as="li" key={k}><H as="a" id={`mega_${k}`} className="nv-megalink" a={{ href: `#mega_${k}` }} onClick={(e) => { e.preventDefault(); setOpen(null); report(`mega:${k}`); }}>{text}</H></H>
                ))}
              </H>
            </div>
          ))}
        </div>
      ))}
    </div>
  );
}

export const Navigation = ({ report }) => (
  <>
    <Section title="パンくず"><Breadcrumb report={report} /></Section>
    <Section title="ページ番号"><Pager report={report} /></Section>
    <Section title="横に送るタブ"><ScrollTabs report={report} /></Section>
    <Section title="縦のタブ"><SideTabs report={report} /></Section>
    <Section title="手順の表示"><Stepper report={report} /></Section>
    <Section title="開閉する質問(標準)"><Details report={report} /></Section>
    <Section title="1つだけ開く質問"><Accordion name="single" items={SINGLE} single report={report} /></Section>
    <Section title="いくつも開ける案内"><Accordion name="multi" items={MULTI} report={report} /></Section>
    <Section title="木の一覧"><Tree report={report} /></Section>
    <Section title="折りたたんだ紹介文"><ReadMore report={report} /></Section>
    <Section title="下に固定のタブバー"><BottomBar report={report} /></Section>
    <Section title="ページの中の移動"><PageLinks report={report} /></Section>
    <Section title="大きなメニュー"><MegaMenu report={report} /></Section>
  </>
);
