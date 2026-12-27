import { useEffect, useRef, useState } from "react";
import { PLAIN } from "../ui.js";
import { Section } from "./Catalog.jsx";
import { H } from "./Navigation.jsx";
import "./Display.css";

const STAR = "M12 2.5l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.4l-5.9 3.1 1.2-6.5L2.5 9.4l6.6-.9z";
const BARS = [["4月", 62], ["5月", 88], ["6月", 41], ["7月", 74]];

function Progress() {
  return (
    <>
      <div className="dp-line"><span>予約の入力</span><span id="txt_percent">60%</span></div>
      {PLAIN ? <div id="bar_form" className="dp-bar"><div style={{ width: "60%" }} /></div> : <progress id="bar_form" className="dp-bar" value="60" max="100" aria-label="予約の入力" />}
      <div className="dp-line"><span>写真の送信(割合の表示なし)</span></div>
      {PLAIN ? <div id="bar_photo" className="dp-bar"><div style={{ width: "35%" }} /></div> : <progress id="bar_photo" className="dp-bar" value="35" max="100" aria-label="写真の送信" />}
      <div className="dp-line"><span>空室を確認しています</span></div>
      <H as="div" id="bar_wait" className="dp-bar wait" a={{ role: "progressbar", "aria-label": "空室を確認しています" }}><div /></H>
      <div className="dp-spin-row">
        <H as="span" plain="span" id="spin_only" className="dp-spin" a={{ role: "img", "aria-label": "読み込み中" }} />
        <span className="dp-spin small" aria-hidden="true" /><span>料金を計算中</span>
      </div>
    </>
  );
}

function Skeleton({ report }) {
  const [state, setState] = useState("idle");
  const timer = useRef(null);
  useEffect(() => () => clearTimeout(timer.current), []);
  const load = () => {
    setState("loading");
    timer.current = setTimeout(() => { setState("done"); report("skeleton:loaded"); }, 1500);
  };
  return (
    <>
      <H id="btn_skeleton" className="btn" onClick={load}>おすすめの宿を読み込む</H>
      {state === "loading" && (
        <H as="div" id="box_skeleton" className="dp-skel" a={{ "aria-busy": true, "aria-label": "読み込み中" }}><span className="pic" /><span /><span /><span className="short" /></H>
      )}
      {state === "done" && (
        <div id="box_loaded" className="dp-loaded"><img src="/area-hakone.svg" alt={PLAIN ? undefined : ""} /><div><strong>湯の花荘</strong><div>箱根・強羅 源泉かけ流し</div><div>1泊 <b>16,500</b>円から</div></div></div>
      )}
    </>
  );
}

const Stars = () => (
  <H as="span" plain="span" id="star_review" className="dp-stars" a={{ role: "img", "aria-label": "5段階の3.5" }}>
    {[1, 1, 1, .5, 0].map((fill, i) => (
      <svg key={i} viewBox="0 0 24 24" width="24" height="24" aria-hidden="true">
        <path d={STAR} fill="#e3e7ef" />
        <path d={STAR} fill="var(--koji)" style={{ clipPath: `inset(0 ${100 - fill * 100}% 0 0)` }} />
      </svg>
    ))}
  </H>
);

const Marks = () => (
  <>
    <p className="dp-wrap"><span className="badge">残りわずか</span><span className="badge green">朝食付き</span><span className="dp-chip">禁煙</span><span className="dp-chip">Wi-Fi 無料</span></p>
    <p className="dp-wrap">
      <span className="dp-state"><span className="dp-dot ok" />受付中</span>
      <span className="dp-state"><span className="dp-dot busy" />混雑</span>
      <span className="dp-state">大浴場 <H as="span" plain="span" id="dot_only" className="dp-dot ng" a={{ role: "img", "aria-label": "清掃中" }} /></span>
    </p>
    <div className="dp-wrap">
      <H as="span" plain="span" id="avatar_sato" className="dp-avatar" a={{ role: "img", "aria-label": "佐藤 花子" }}>佐</H>
      <span className="dp-avatar c2">YT</span>
      <span className="dp-avatar c3">李</span>
      <span className="dp-avatar more">+5</span>
      <H as="button" id="btn_bell" className="dp-bell" a={{ "aria-label": "お知らせ 12件" }}>
        <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true"><path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4zM10 21h4" /></svg>
        <span className="nv-count">12</span>
      </H>
    </div>
    <div className="dp-stats">
      {[["宿の数", "45", "軒"], ["口コミ", "12,840", "件"], ["平均の評価", "4.6", ""]].map(([label, num, unit]) => (
        <div key={label} className="dp-stat"><div className="dp-statnum">{num}<small>{unit}</small></div><div className="dp-statlabel">{label}</div></div>
      ))}
    </div>
  </>
);

const Texts = () => (
  <>
    <H as="dl" className="dp-dl" id="dl_stay">
      {[["チェックイン", "15:00〜18:00"], ["チェックアウト", "10:00まで"], ["部屋数", "18室"]].map(([k, v]) => (
        <div key={k}><H as="dt" plain="span">{k}</H><H as="dd" plain="span">{v}</H></div>
      ))}
    </H>
    <H as="blockquote" className="dp-quote"><p>坪庭の緑がきれいで、何もしない時間がいちばんのぜいたくでした。</p><H as="footer">30代・二人旅</H></H>
    <p>受付番号は <H as="code" plain="span" id="code_ref" className="dp-code">EZ-4821-KY</H> です。</p>
    <H as="pre" className="dp-pre">{"住所コード: 605-0001\n最寄り停留所: 祇園"}</H>
    <H as="ol" className="dp-list">
      <H as="li">フロントで名前を伝える</H>
      <H as="li">宿帳に記入する
        <H as="ul" className="dp-list">
          <H as="li">代表者の住所</H>
          <H as="li">同行者の人数</H>
        </H>
      </H>
      <H as="li">鍵を受け取る</H>
    </H>
    <p id="txt_clip1" className="dp-clip1">当館は全室から鴨川が見える造りで、春は桜、秋は紅葉を部屋にいながら楽しめます。</p>
    <p id="txt_clip3" className="dp-clip3">夕食は地元の生産者から直接仕入れた食材を使い、月ごとに献立を入れ替えています。苦手な食材やアレルギーがある場合は、ご予約の際にお知らせください。お子様向けの献立もご用意できます。記念日のご利用には小さなお祝いの品を添えます。連泊の場合は2日目の献立を変えてお出しします。</p>
  </>
);

const Inline = ({ report }) => (
  <>
    <p id="txt_rich">当日の取消は<strong>全額</strong>、前日は<em>半額</em>です。<del>電話でのみ受付</del><ins>画面から取り消せます</ins>。</p>
    <p id="txt_sup">客室は25m<sup>2</sup>。温泉の成分は CO<sub>2</sub> を含みます。<small>※1</small></p>
    <p id="txt_ruby"><ruby>祇園<rp>(</rp><rt>ぎおん</rt><rp>)</rp></ruby>の<ruby>白川<rp>(</rp><rt>しらかわ</rt><rp>)</rp></ruby>沿いにあります。</p>
    <p id="txt_abbr">料金は <H as="abbr" plain="span" className="dp-abbr" a={{ title: "朝食と夕食の2食付き" }}>2食付き</H> です。</p>
    <p id="txt_terms">予約を進めると、<H as="a" plain="span" id="link_terms" className="anchor" a={{ href: "#link_terms" }} onClick={(e) => { e.preventDefault(); report("terms:open"); }}>宿泊約款</H>と<H as="a" plain="span" id="link_privacy" className="anchor" a={{ href: "#link_privacy" }} onClick={(e) => { e.preventDefault(); report("privacy:open"); }}>個人情報の扱い</H>に同意したことになります。内容は変わることがあります。</p>
  </>
);

const Prices = () => (
  <>
    <p id="txt_price" className="dp-price"><span className="yen">¥</span><span className="num">24,800</span><span className="unit">/泊・2名</span></p>
    <p id="txt_sale" className="dp-price"><del className="old">¥32,000</del><span className="now">¥24,800</span><span className="badge">23%引き</span></p>
    <p id="txt_tax" className="dp-price"><span className="num">1,200</span><span className="unit">ポイント</span></p>
    <p id="txt_required" className="dp-required">代表者のお名前</p>
    <p id="txt_cssyen" className="dp-cssyen">8,800</p>
    <p id="txt_upper" className="dp-upper">autumn sale</p>
    <div id="hero_bg" className="dp-hero"><strong>秋の京都</strong><span>紅葉の見頃は11月下旬</span></div>
  </>
);

function Charts() {
  const canvas = useRef(null);
  useEffect(() => {
    const c = canvas.current, g = c.getContext("2d");
    g.fillStyle = "#e8eef8"; g.fillRect(0, 0, c.width, c.height);
    g.fillStyle = "#1f4478"; g.font = "bold 44px sans-serif"; g.textAlign = "center";
    g.fillText("クーポン 2,000円", c.width / 2, c.height / 2 + 15);
  }, []);
  return (
    <>
      <svg id="svg_ticket" className="dp-svg" viewBox="0 0 320 70" role={PLAIN ? undefined : "img"} aria-label={PLAIN ? undefined : "早割 最大15%引き"}>
        <rect x="1" y="1" width="318" height="68" rx="10" fill="var(--shu-tint)" stroke="var(--shu)" />
        <text x="160" y="42" textAnchor="middle" fontSize="20" fontWeight="700" fill="var(--shu)">早割 最大15%引き</text>
      </svg>
      <svg id="svg_chart" className="dp-svg" viewBox="0 0 320 170">
        {BARS.map(([month, v], i) => (
          <g key={month}>
            <rect x={20 + i * 76} y={140 - v * 1.3} width="44" height={v * 1.3} rx="5" fill="var(--ai)" />
            <text x={42 + i * 76} y={133 - v * 1.3} textAnchor="middle" fontSize="13" fill="var(--ink)">{`${v}件`}</text>
            <text x={42 + i * 76} y="160" textAnchor="middle" fontSize="13" fill="var(--sub)">{month}</text>
          </g>
        ))}
      </svg>
      <canvas ref={canvas} id="cv_coupon" className="dp-svg" width="640" height="140" role={PLAIN ? undefined : "img"} aria-label={PLAIN ? undefined : "クーポン 2,000円"} />
    </>
  );
}

function Media({ report }) {
  const [playing, setPlaying] = useState(false);
  return (
    <>
      <div className="dp-images">
        <img id="img_alt" src="/room-view.svg" alt={PLAIN ? undefined : "窓から海が見える客室"} />
        <img id="img_noalt" src="/room-bath.svg" />
      </div>
      <H as="figure" className="dp-figure"><img id="img_fig" src="/area-kanazawa.svg" alt={PLAIN ? undefined : "金沢の町並み"} /><H as="figcaption">図1 ひがし茶屋街の夕暮れ</H></H>
      <div className="dp-video">
        <video id="video_tour" poster="/area-naha.svg" preload="none" muted playsInline />
        <div className="dp-controls">
          <H id="btn_play" className="dp-play" a={{ "aria-label": playing ? "一時停止" : "再生" }} onClick={() => { setPlaying(!playing); report(`video:${playing ? "pause" : "play"}`); }}>
            <svg viewBox="0 0 24 24" width="24" height="24" fill="currentColor" aria-hidden="true"><path d={playing ? "M7 5h3v14H7zM14 5h3v14h-3z" : "M8 5l11 7-11 7z"} /></svg>
          </H>
          <div className="dp-seek"><div style={{ width: playing ? "40%" : "0%" }} /></div>
          <span id="txt_video">{playing ? "0:12 / 0:30" : "0:00 / 0:30"}</span>
        </div>
      </div>
    </>
  );
}

function Times({ report }) {
  const [left, setLeft] = useState(null);
  useEffect(() => {
    if (left === null) return;
    if (left === 0) { report("countdown:done"); return; }
    const t = setTimeout(() => setLeft(left - 1), 1000);
    return () => clearTimeout(t);
  }, [left]);
  return (
    <>
      <p id="txt_ago">最後の予約は <H as="time" plain="span" a={{ dateTime: "2026-04-01T09:00" }}>3分前</H> でした。</p>
      <H id="btn_countdown" className="btn" onClick={() => setLeft(5)}>仮押さえを始める</H>
      <H as="div" id="txt_countdown" className="dp-count" a={{ role: "timer" }}>{left === null ? "残り --:--" : left === 0 ? "時間切れです" : <>残り <b>00:0{left}</b></>}</H>
    </>
  );
}

const Layouts = ({ report }) => (
  <>
    <div className="dp-empty">
      <svg viewBox="0 0 48 48" width="56" height="56" fill="none" stroke="var(--edge)" strokeWidth="2.5" aria-hidden="true"><path d="M8 14h32v26H8zM8 14l6-7h20l6 7M18 24h12" /></svg>
      <strong>保存した宿はまだありません</strong>
      <span>気になる宿のハートを押すと、ここに並びます。</span>
      <H id="btn_empty" className="btn primary" onClick={() => report("empty:search")}>宿を探しに行く</H>
    </div>
    <p className="dp-right">合計 <b>49,600円</b></p>
    <p className="dp-center">ご利用ありがとうございます</p>
    <table className="dp-table">
      <tbody>
        <tr><th>夕食</th><td>18:00 開始<br />お部屋にお持ちします</td><td className="dp-right">4,400円</td></tr>
        <tr><th>朝食</th><td><div>7:30 から 9:00</div><div>1階の食事処</div></td><td className="dp-right">1,650円</td></tr>
      </tbody>
    </table>
    <H as="address" id="txt_address" className="dp-address">〒605-0001<br />京都府京都市東山区<br />白川筋三条下る 12番地</H>
    <p id="txt_nbsp">大人{"\u00a0"}2名{"\u00a0\u00a0"}子供{"\u00a0"}1名</p>
    <p id="txt_zenkaku">山田{"\u3000"}太郎{"\u3000\u3000"}様</p>
    <p className="dp-digits"><span id="txt_d1">001</span><span id="txt_d2">28</span><span id="txt_d3">3,000</span><span>7</span></p>
  </>
);

export const Display = ({ report }) => (
  <>
    <Section title="進み具合"><Progress /></Section>
    <Section title="仮の表示から本物へ"><Skeleton report={report} /></Section>
    <Section title="量と評価">
      <div className="dp-line"><span>空室の残り</span><span>7 / 10</span></div>
      {PLAIN ? <div id="meter_room" className="dp-bar"><div style={{ width: "70%" }} /></div> : <meter id="meter_room" className="dp-meter" min="0" max="10" value="7" aria-label="空室の残り" />}
      <p className="dp-wrap"><Stars /><b>3.5</b><span className="dp-sub">(248件)</span></p>
    </Section>
    <Section title="札と丸い絵と数字"><Marks /></Section>
    <Section title="説明と引用と箇条書き"><Texts /></Section>
    <Section title="文の中の飾り"><Inline report={report} /></Section>
    <Section title="料金と飾りの文字"><Prices /></Section>
    <Section title="図とグラフ"><Charts /></Section>
    <Section title="画像と動画の枠"><Media report={report} /></Section>
    <Section title="時刻と残り時間"><Times report={report} /></Section>
    <Section title="空の状態と文字の並び"><Layouts report={report} /></Section>
  </>
);
