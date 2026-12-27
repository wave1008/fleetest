import { useState } from "react";
import { useParams } from "react-router-dom";
import { UI } from "../ui.js";
import "./catalog.css";
import { Buttons } from "./Buttons.jsx";
import { Inputs } from "./Inputs.jsx";
import { Choices } from "./Choices.jsx";
import { Pickers } from "./Pickers.jsx";
import { Navigation } from "./Navigation.jsx";
import { Overlays } from "./Overlays.jsx";
import { Display } from "./Display.jsx";
import { Lists } from "./Lists.jsx";
import { Gestures } from "./Gestures.jsx";
import { Structure } from "./Structure.jsx";

// 部品のカタログ。1ページ = 1つの分類。操作の結果は、どのページも上の #txt_last(last=<名前>:<値>)に出す。
// 部品の一覧と #id は docs/ui-contract.md の「カタログ」(片方だけ変えない)
const PAGES = [
  ["buttons", "ボタン", "押す・切り替える・まとめる", Buttons],
  ["inputs", "入力欄", "1行・複数行・候補・番号", Inputs],
  ["choices", "選ぶ部品", "チェック・切り替え・評価", Choices],
  ["pickers", "日付と数", "カレンダー・時刻・つまみ", Pickers],
  ["navigation", "移動と開閉", "タブ・手順・折りたたみ", Navigation],
  ["overlays", "重なる物", "ダイアログ・シート・メニュー", Overlays],
  ["display", "表示", "進み具合・画像・文章", Display],
  ["lists", "一覧と表", "並べ替え・表・読み足し", Lists],
  ["gestures", "指の操作", "払う・運ぶ・長押し", Gestures],
  ["structure", "特殊な作り", "入れ子のページ・縦書き", Structure],
];

export const Catalog = () => (
  <>
    <UI.Title>カタログ</UI.Title>
    <UI.List id="list_catalog" className="cards">
      {PAGES.map(([name, title, note]) => (
        <UI.Item key={name}>
          <UI.Card id={`card_${name}`} to={`/catalog/${name}`}><strong className="card-name">{title}</strong><span className="card-meta">{note}</span></UI.Card>
        </UI.Item>
      ))}
    </UI.List>
  </>
);

export function CatalogPage() {
  const { name } = useParams();
  const [last, setLast] = useState("none");
  const page = PAGES.find(([key]) => key === name);
  if (!page) return <UI.Title>ページがありません</UI.Title>;
  const [, title, , Page] = page;
  return (
    <>
      <UI.Title>{title}</UI.Title>
      <UI.Status id="txt_last" className="sticky">{`last=${last}`}</UI.Status>
      <Page report={setLast} />
    </>
  );
}

/** 部品1つの枠(見出しと中身) */
export const Section = ({ title, children }) => <section className="part"><UI.Heading>{title}</UI.Heading>{children}</section>;
