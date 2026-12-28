import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { PLAIN } from "../ui.js";
import { Section } from "./Catalog.jsx";
import { H } from "./Navigation.jsx";
import "./Structure.css";

const Btn = ({ className = "", ...rest }) => <H className={`btn ${className}`} {...rest} />;

const Nested = ({ report }) => (
  <>
    <div id="box_outer" className="st-outer">
      <p>外の枠: 館内の案内</p>
      {["正面玄関", "帳場", "談話室"].map((t) => <div key={t} className="st-line">{t}</div>)}
      <div id="box_inner" className="st-inner">
        {Array.from({ length: 12 }, (_, i) => <Btn key={i} className="st-full" id={`book_${i + 1}`} onClick={() => report(`book:${i + 1}`)}>{`蔵書 ${i + 1}`}</Btn>)}
      </div>
      {["中庭", "茶室", "土産処", "喫煙所", "非常口", "駐輪場", "勝手口"].map((t) => <div key={t} className="st-line">{t}</div>)}
    </div>
    <div id="box_vh" className="st-outer">
      <p>縦の中の横: 日ごとの献立</p>
      {["春", "夏", "秋", "冬"].map((season) => (
        <div key={season}>
          <div className="st-line">{`${season}の献立`}</div>
          <div id={`rail_${season}`} className="st-rail">
            {["先付", "椀物", "造り", "焼物", "煮物", "御飯", "水菓子"].map((dish) => <Btn key={dish} onClick={() => report(`dish:${season}:${dish}`)}>{`${season}の${dish}`}</Btn>)}
          </div>
        </div>
      ))}
    </div>
  </>
);

const FRAME = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{font:16px -apple-system,sans-serif;margin:0;padding:12px}button,.btn{display:inline-block;font:inherit;min-height:44px;padding:8px 16px;border:1px solid #7b8598;border-radius:10px;background:#fff;color:#1f4478;cursor:pointer}p{margin:0 0 10px}</style>`;

function Framed({ report }) {
  useEffect(() => {
    const on = (e) => { if (e.data === "frame:coupon") report("frame:coupon"); };
    window.addEventListener("message", on);
    return () => window.removeEventListener("message", on);
  }, [report]);
  const button = PLAIN ? `<div class="btn" id="btn_coupon" onclick="parent.postMessage('frame:coupon','*')">クーポンを受け取る</div>`
    : `<button id="btn_coupon" onclick="parent.postMessage('frame:coupon','*')">クーポンを受け取る</button>`;
  return <iframe id="frame_same" className="st-frame" title={PLAIN ? undefined : "お得な案内"} srcDoc={`${FRAME}<p>枠の中の案内: 秋の特典があります。</p>${button}`} />;
}

// shadow DOM の部品。mode は属性 closed の有無。押すと composed の stay イベントを出す
if (!customElements.get("e2ez-guests")) {
  customElements.define("e2ez-guests", class extends HTMLElement {
    connectedCallback() {
      if (this.done) return;
      this.done = true;
      const root = this.attachShadow({ mode: this.hasAttribute("closed") ? "closed" : "open" });
      const name = this.getAttribute("label");
      const tag = PLAIN ? "div" : "button";
      root.innerHTML = `<style>
        :host{display:flex;align-items:center;gap:12px;flex-wrap:wrap;padding:8px 0}
        .b{display:grid;place-items:center;width:46px;height:46px;border:1px solid #7b8598;border-radius:10px;background:#fff;color:#1f4478;font:700 20px system-ui;cursor:pointer;padding:0}
        .n{min-width:3em;text-align:center;font-weight:700}.l{flex:1}
      </style><span class="l">${name}</span><${tag} class="b minus"${PLAIN ? "" : ` aria-label="${name}を減らす"`}>−</${tag}><span class="n">1名</span><${tag} class="b plus"${PLAIN ? "" : ` aria-label="${name}を増やす"`}>+</${tag}>`;
      let count = 1;
      const set = (n) => {
        count = Math.max(0, n);
        root.querySelector(".n").textContent = `${count}名`;
        this.dispatchEvent(new CustomEvent("stay", { bubbles: true, composed: true, detail: count }));
      };
      root.querySelector(".minus").onclick = () => set(count - 1);
      root.querySelector(".plus").onclick = () => set(count + 1);
    }
  });
}

function Shadow({ report }) {
  const box = useRef(null);
  useEffect(() => {
    const on = (e) => report(`${e.target.id}:${e.detail}`);
    const el = box.current;
    el.addEventListener("stay", on);
    return () => el.removeEventListener("stay", on);
  }, [report]);
  return (
    <div ref={box}>
      <e2ez-guests id="shadow_adult" label="大人(開いた部品)" />
      <e2ez-guests id="shadow_child" label="子供(閉じた部品)" closed="" />
    </div>
  );
}

const Writing = ({ report }) => (
  <>
    <div id="box_tate" className="st-tate">
      <H as="h3" className="st-tatehead">お品書き</H>
      <p>季節の先付と椀物をどうぞ。</p>
      <Btn id="btn_tate" onClick={() => report("tate:order")}>注文する</Btn>
    </div>
    <div id="box_rtl" className="st-rtl" dir="rtl">
      <p>右から左に並ぶ欄です(客室 12)</p>
      <div className="st-row">
        <Btn id="rtl_first" onClick={() => report("rtl:first")}>一番目</Btn>
        <Btn id="rtl_second" onClick={() => report("rtl:second")}>二番目</Btn>
        <Btn id="rtl_third" onClick={() => report("rtl:third")}>三番目</Btn>
      </div>
    </div>
  </>
);

const Transformed = ({ report }) => (
  <div className="st-row st-space">
    <Btn id="btn_scaled" className="st-scale" onClick={() => report("scale")}>縮めた札</Btn>
    <Btn id="btn_rotated" className="st-rotate" onClick={() => report("rotate")}>傾いた札</Btn>
    <Btn id="btn_upright" className="st-quarter" onClick={() => report("quarter")}>横倒し</Btn>
    <Btn id="btn_big" className="st-big" onClick={() => report("big")}>拡大</Btn>
  </div>
);

const Columns = () => (
  <div id="box_columns" className="st-columns">
    <p>当館の歴史は大正の末にさかのぼります。はじめは旅の商人を泊める小さな宿でした。</p>
    <p>戦後に建て替え、いまの坪庭はそのころに造ったものです。石灯籠は当時のまま残っています。</p>
    <p>平成の改装で全室に檜の風呂を入れました。柱と梁は創業時の材をそのまま使っています。</p>
  </div>
);

function Bands({ report }) {
  const [on, setOn] = useState(false);
  return (
    <>
      <div id="box_band" className="st-bandbox">
        <div className="st-band top"><span>期間限定の特典</span><H id="btn_band" className="st-bandbtn" onClick={() => report("band:top")}>受け取る</H></div>
        {Array.from({ length: 8 }, (_, i) => <div key={i} className="st-line">{`特典の条件 ${i + 1}`}</div>)}
        <div className="st-band bottom"><span>合計 18,000円</span><H id="btn_band_bottom" className="st-bandbtn" onClick={() => report("band:bottom")}>進む</H></div>
      </div>
      <Btn id="btn_fixed" onClick={() => { setOn(!on); report(`fixed:${on ? "off" : "on"}`); }}>{on ? "画面の帯を消す" : "画面の上下に帯を出す"}</Btn>
      {on && <div className="st-fixed"><span>お問い合わせは 0120-000-000</span><H id="btn_fixed_close" className="st-bandbtn" onClick={() => setOn(false)}>閉じる</H></div>}
    </>
  );
}

function Stacked({ report }) {
  const [front, setFront] = useState("c");
  return (
    <div className="st-stack">
      {[["a", "松の間", "18畳・川側"], ["b", "竹の間", "12畳・庭側"], ["c", "梅の間", "8畳・山側"]].map(([k, name, note]) => (
        <H key={k} id={`stack_${k}`} className={`st-card ${k}${front === k ? " front" : ""}`} onClick={() => { setFront(k); report(`stack:${k}`); }}>
          <strong>{name}</strong><span>{note}</span>
        </H>
      ))}
    </div>
  );
}

const Orders = ({ report }) => (
  <>
    <p className="st-note">並びを CSS で入れ替えた欄</p>
    <div className="st-order">
      {["最初に書いた", "次に書いた", "最後に書いた"].map((t, i) => <Btn key={t} id={`order_${i + 1}`} style={{ order: 3 - i }} onClick={() => report(`order:${i + 1}`)}>{t}</Btn>)}
    </div>
    <div className="st-row">
      <div id="box_contents" className="st-contents">
        <Btn id="btn_contents_a" onClick={() => report("contents:a")}>枠なしの甲</Btn>
        <Btn id="btn_contents_b" onClick={() => report("contents:b")}>枠なしの乙</Btn>
      </div>
    </div>
  </>
);

function Portal({ report }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <Btn id="btn_portal" a={{ "aria-expanded": open }} onClick={() => setOpen(!open)}>末尾に出る小窓を開く</Btn>
      {open && createPortal(
        <H as="div" id="pop_portal" className="st-pop" a={{ role: "dialog", "aria-label": "小窓" }}>
          <p>body の末尾に置いた小窓です。</p>
          <Btn id="btn_portal_close" onClick={() => { setOpen(false); report("portal:close"); }}>小窓を閉じる</Btn>
        </H>, document.body)}
    </>
  );
}

const Maps = ({ report }) => (
  <>
    <p className="st-note">画像の地図(map / area)</p>
    <div className="st-mapbox">
      <img id="img_map" src="/area-kyoto.svg" width="256" height="120" alt={PLAIN ? undefined : "温泉地の地図"} useMap="#onsen" />
      <map name="onsen">
        <area id="area_west" shape="rect" coords="10,10,120,110" href="#area_west" alt={PLAIN ? undefined : "西の温泉"} title={PLAIN ? undefined : "西の温泉"} onClick={(e) => { e.preventDefault(); report("area:west"); }} />
        <area id="area_east" shape="rect" coords="136,10,246,110" href="#area_east" alt={PLAIN ? undefined : "東の温泉"} title={PLAIN ? undefined : "東の温泉"} onClick={(e) => { e.preventDefault(); report("area:east"); }} />
      </map>
      <span className="st-maplabel west">西の温泉</span><span className="st-maplabel east">東の温泉</span>
    </div>
    <p className="st-note">絵の上の透明な領域</p>
    <div className="st-floor">
      <svg viewBox="0 0 256 120" width="256" height="120" aria-hidden={PLAIN ? undefined : true}>
        <rect width="256" height="120" rx="10" fill="#e8eef8" />
        <path d="M10 10h110v100H10zM136 10h110v100H136z" fill="#fff" stroke="#7b8598" />
        <text x="65" y="66" textAnchor="middle" fontSize="15">北の棟</text><text x="191" y="66" textAnchor="middle" fontSize="15">南の棟</text>
      </svg>
      <H id="hot_north" className="st-hot" style={{ left: 10 }} a={{ "aria-label": "北の棟" }} onClick={() => report("hot:north")} />
      <H id="hot_south" className="st-hot" style={{ left: 136 }} a={{ "aria-label": "南の棟" }} onClick={() => report("hot:south")} />
    </div>
  </>
);

const Heart = () => <span className="st-lig">favorite</span>;

const Words = ({ report }) => (
  <>
    <p id="txt_split"><b>予</b>約の内容を<b>確</b>認する</p>
    <Btn id="btn_split" onClick={() => report("split")}><b>予</b>約する</Btn>
    <H as="h3" id="head_chars" className="st-chars" a={{ "aria-label": "京都の宿" }}>{[..."京都の宿"].map((c, i) => <span key={i} aria-hidden={PLAIN ? undefined : true}>{c}</span>)}</H>
    <p id="txt_gap" className="st-gap"><span>夕食</span><span>朝食</span></p>
    <p id="txt_wide_space">ダブル　ルーム</p>
    <div className="st-row">
      <H id="btn_lig" className="st-ligbtn" a={{ "aria-label": "お気に入りに入れる" }} onClick={() => report("lig:button")}>{PLAIN ? <Heart /> : <span aria-hidden="true"><Heart /></span>}</H>
      <span className="st-ligtext"><span className="st-lig" aria-hidden={PLAIN ? undefined : true}>favorite</span> 保存した宿 3件</span>
    </div>
  </>
);

const Odd = ({ report }) => (
  <>
    <p className="st-note">同じ id が2つある欄</p>
    <div className="st-row">
      <Btn id="dup_target" onClick={() => report("dup:first")}>前の控え</Btn>
      <Btn id="dup_target" onClick={() => report("dup:second")}>後の控え</Btn>
    </div>
    <div id="box_long" className="st-long" {...(PLAIN ? {} : { role: "group", "aria-label": "注意事項", tabIndex: 0 })}>{"注意事項: 館内は全室禁煙です。ペットの同伴は事前の連絡が必要です。深夜0時から朝5時までは玄関を施錠します。チェックアウトの後のお荷物は当日中のお引き取りをお願いします。"}</div>
  </>
);

// 部品の中で作ると、描き直すたびに別の部品とみなされて、欄が初期値へ戻る
const Cell = (p) => <H as="td" plain="span" {...p} />;

function Cells({ report }) {
  const rows = [["大人", "2"], ["子供", "1"]];
  return (
    <H as="table" id="tbl_inputs" className="st-table">
      <H as="tbody">
        <H as="tr" className="st-tr"><H as="th" plain="span">区分</H><H as="th" plain="span">人数</H><H as="th" plain="span">呼び名</H></H>
        {rows.map(([label, n], i) => (
          <H as="tr" key={label} className="st-tr">
            <H as="th" plain="span">{label}</H>
            <Cell><input id={`cell_count_${i + 1}`} type="number" defaultValue={n} aria-label={PLAIN ? undefined : `${label}の人数`} onChange={(e) => report(`count${i + 1}:${e.target.value}`)} /></Cell>
            <Cell><input id={`cell_name_${i + 1}`} type="text" placeholder="呼び名" aria-label={PLAIN ? undefined : `${label}の呼び名`} onChange={(e) => report(`name${i + 1}:${e.target.value}`)} /></Cell>
          </H>
        ))}
      </H>
    </H>
  );
}

export const Structure = ({ report }) => (
  <>
    <Section title="入れ子のスクロール"><Nested report={report} /></Section>
    <Section title="同じオリジンの枠"><Framed report={report} /></Section>
    <Section title="影の中の部品"><Shadow report={report} /></Section>
    <Section title="縦書きと右から左"><Writing report={report} /></Section>
    <Section title="縮めた・回した物"><Transformed report={report} /></Section>
    <Section title="段組みの文章"><Columns /></Section>
    <Section title="貼り付く帯"><Bands report={report} /></Section>
    <Section title="重なったカード"><Stacked report={report} /></Section>
    <Section title="見た目と順番が違う欄"><Orders report={report} /></Section>
    <Section title="末尾へ出る部品"><Portal report={report} /></Section>
    <Section title="絵の上の押せる領域"><Maps report={report} /></Section>
    <Section title="分かれた文字"><Words report={report} /></Section>
    <Section title="重なる id と長い1行"><Odd report={report} /></Section>
    <Section title="表の中の入力欄"><Cells report={report} /></Section>
  </>
);
