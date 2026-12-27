import { useEffect, useRef, useState } from "react";
import { PLAIN, UI } from "../ui.js";
import { Section } from "./Catalog.jsx";
import "./Buttons.css";

/** 押す物1つ。設定した版は <button>、設定していない版は <div>(name・pressed・expanded は設定した版だけ) */
function Press({ id, cls = "", onPress, disabled, name, pressed, expanded, popup, children, type = "button", bare, ...rest }) {
  const className = `${bare ? "" : "btn "}${cls}${pressed ? " on" : ""}`;
  if (PLAIN) return <div id={id} className={`${className}${disabled ? " off" : ""}`} onClick={disabled ? undefined : onPress}>{children}</div>;
  return (
    <button type={type} id={id} className={className} disabled={disabled} aria-label={name} aria-pressed={pressed}
      aria-expanded={expanded} aria-haspopup={popup} onClick={onPress} {...rest}>{children}</button>
  );
}

const PATHS = {
  pin: "M12 21s-6-5.4-6-11a6 6 0 0 1 12 0c0 5.6-6 11-6 11zM12 12a2 2 0 1 0 0-4 2 2 0 0 0 0 4z",
  share: "M12 3v12M8 7l4-4 4 4M5 12v8h14v-8",
  heart: "M12 20s-8-4.8-8-11a4.5 4.5 0 0 1 8-2.8A4.5 4.5 0 0 1 20 9c0 6.2-8 11-8 11z",
  print: "M7 9V4h10v5M7 17H4v-7h16v7h-3M7 14h10v6H7z",
  phone: "M6 4h4l1.5 4.5-2 1.5a12 12 0 0 0 4.500 4.500l1.5-2L20 14v4a2 2 0 0 1-2 2A14 14 0 0 1 4 6a2 2 0 0 1 2-2z",
  mail: "M4 6h16v12H4zM4 7l8 6 8-6",
  map: "M9 5l6 2 5-2v14l-5 2-6-2-5 2V7zM9 5v14M15 7v14",
  chat: "M4 5h16v11H10l-5 4v-4H4z",
  down: "M6 9l6 6 6-6",
  close: "M6 6l12 12M18 6L6 18",
  bell: "M6 16v-5a6 6 0 0 1 12 0v5l2 2H4zM10 21h4",
};
const Icon = ({ name, size = 22 }) => (
  <svg className={`bt-svg bt-svg-${name}`} width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d={PATHS[name]} />
  </svg>
);

function Basic({ report }) {
  return (
    <Section title="基本の形">
      <div className="bt-wrap">
        <Press id="btn_primary" cls="primary" onPress={() => report("button:primary")}>予約に進む</Press>
        <Press id="btn_outline" onPress={() => report("button:outline")}>条件を変える</Press>
        <Press id="btn_text" cls="bt-text" onPress={() => report("button:text")}>あとで決める</Press>
        <Press id="btn_danger" cls="bt-danger" onPress={() => report("button:danger")}>予約を取り消す</Press>
        <Press id="btn_gradient" cls="bt-gradient" onPress={() => report("button:gradient")}>期間限定プランを見る</Press>
        <Press id="btn_icontext" cls="bt-icontext" onPress={() => report("button:icontext")}><Icon name="pin" />現在地から探す</Press>
      </div>
    </Section>
  );
}

// 絵だけのボタン。名前の付け方を1つずつ変える(どれも正しい付け方)
function Icons({ report }) {
  const press = (key) => () => report(`icon:${key}`);
  return (
    <Section title="絵だけのボタン">
      <div className="bt-wrap">
        <Press id="btn_share" cls="icon" name="共有する" onPress={press("share")}><Icon name="share" /></Press>
        <Press id="btn_print" cls="icon" title={PLAIN ? undefined : "印刷する"} onPress={press("print")}><Icon name="print" /></Press>
        <Press id="btn_phone" cls="icon" aria-labelledby="name_phone" onPress={press("phone")}><Icon name="phone" /></Press>
        {!PLAIN && <span id="name_phone" hidden>電話をかける</span>}
        <Press id="btn_mail" cls="icon" onPress={press("mail")}><Icon name="mail" />{!PLAIN && <span className="sr-only">メールを送る</span>}</Press>
        <Press id="btn_map" cls="icon" onPress={press("map")}>
          {PLAIN ? <Icon name="map" /> : (
            <svg role="img" aria-label="地図を開く" width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round"><path d={PATHS.map} /></svg>
          )}
        </Press>
        <Press id="btn_bell" cls="icon bt-counted" name="お知らせ 2件" onPress={press("bell")}><Icon name="bell" /><span className="bt-count">2</span></Press>
      </div>
      <p className="bt-note">共有・印刷・電話・メール・地図・お知らせ</p>
    </Section>
  );
}

function Toggles({ report }) {
  const [fav, setFav] = useState(false);
  const [follow, setFollow] = useState(false);
  const [open, setOpen] = useState(false);
  const [copied, setCopied] = useState(false);
  return (
    <Section title="押すと状態が変わる">
      <div className="bt-wrap">
        <Press id="btn_fav" cls="bt-icontext bt-fav" pressed={fav} onPress={() => { setFav(!fav); report(`fav:${!fav}`); }}><Icon name="heart" />お気に入り</Press>
        <Press id="btn_follow" cls={follow ? "" : "primary"} onPress={() => { setFollow(!follow); report(`follow:${!follow}`); }}>{follow ? "フォロー中" : "宿をフォロー"}</Press>
        <Press id="btn_copy" onPress={() => { setCopied(true); report("copy:EZ-2048"); }}>{copied ? "コピーしました" : "予約番号をコピー"}</Press>
        <Press id="btn_expand" cls="bt-icontext" expanded={open} onPress={() => { setOpen(!open); report(`expand:${!open}`); }}>詳しい条件<Icon name="down" size={18} /></Press>
      </div>
      {open && <p className="bt-panel">チェックインは15時から、チェックアウトは10時までです。</p>}
    </Section>
  );
}

const VIEWS = [["list", "一覧"], ["map", "地図"], ["calendar", "カレンダー"]];
function Segments({ report }) {
  const [view, setView] = useState("list");
  return (
    <Section title="区切りボタン">
      <div className="bt-segment" {...(PLAIN ? {} : { role: "group", "aria-label": "表示の切り替え" })}>
        {VIEWS.map(([key, label]) => (
          <Press key={key} bare id={`seg_${key}`} cls="bt-seg" pressed={view === key} onPress={() => { setView(key); report(`segment:${key}`); }}>{label}</Press>
        ))}
      </div>
      <p className="bt-note">隙間なく並ぶボタン</p>
      <div className="bt-joined">
        <Press id="btn_prev" onPress={() => report("month:prev")}>前の月</Press>
        <Press id="btn_now" onPress={() => report("month:now")}>今月</Press>
        <Press id="btn_next" onPress={() => report("month:next")}>次の月</Press>
      </div>
    </Section>
  );
}

function Split({ report }) {
  const [open, setOpen] = useState(false);
  const choose = (key) => { setOpen(false); report(`split:${key}`); };
  const Item = ({ id, value, children }) => (PLAIN
    ? <div id={id} className="bt-menuitem" onClick={() => choose(value)}>{children}</div>
    : <li id={id} className="bt-menuitem" role="menuitem" tabIndex={-1} onClick={() => choose(value)} onKeyDown={(e) => e.key === "Enter" && choose(value)}>{children}</li>);
  const List = PLAIN ? "div" : "ul";
  return (
    <Section title="分割ボタン">
      <div className="bt-split">
        <Press id="btn_split" cls="primary bt-split-main" onPress={() => report("split:main")}>旅程を保存</Press>
        <Press id="btn_split_more" cls="primary bt-split-more" name="保存の方法を選ぶ" expanded={open} popup="menu" onPress={() => setOpen(!open)}><Icon name="down" size={18} /></Press>
        {open && (
          <List className="bt-menu" {...(PLAIN ? {} : { role: "menu", "aria-label": "保存の方法" })}>
            <Item id="menu_draft" value="draft">下書きにする</Item>
            <Item id="menu_pdf" value="pdf">PDF を作る</Item>
          </List>
        )}
      </div>
    </Section>
  );
}

function Disabled({ report }) {
  return (
    <Section title="押せないボタン">
      <div className="bt-wrap">
        <Press id="btn_disabled" cls="primary" disabled onPress={() => report("disabled:pressed")}>満室です</Press>
        {PLAIN
          ? <div id="btn_aria_disabled" className="btn off">受付開始前</div>
          : <button type="button" id="btn_aria_disabled" className="btn off" aria-disabled="true">受付開始前</button>}
        {PLAIN ? (
          <div className="bt-set">
            <span className="bt-legend">この宿の特典(会員限定)</span>
            <div id="btn_in_fieldset" className="btn off">特典を受け取る</div>
          </div>
        ) : (
          <fieldset className="bt-set" disabled>
            <legend>この宿の特典(会員限定)</legend>
            <button type="button" id="btn_in_fieldset" className="btn" onClick={() => report("fieldset:pressed")}>特典を受け取る</button>
          </fieldset>
        )}
      </div>
    </Section>
  );
}

function Busy({ report }) {
  const [state, setState] = useState("idle");
  const [done, setDone] = useState(false);
  const count = useRef(0);
  const timer = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);
  const run = () => {
    setState("busy");
    timer.current = setTimeout(() => { setState("done"); report("busy:done"); }, 1500);
  };
  return (
    <Section title="処理中と2度押し防止">
      <div className="bt-wrap">
        <Press id="btn_busy" cls="primary bt-busy" disabled={state === "busy"} aria-busy={PLAIN ? undefined : state === "busy"} onPress={run}>
          {state === "busy" && <span className="bt-spinner" aria-hidden="true" />}
          {state === "idle" ? "空室を確認" : state === "busy" ? "確認中…" : "空室がありました"}
        </Press>
        <Press id="btn_once" cls="primary" disabled={done} onPress={() => { count.current += 1; setDone(true); report(`once:${count.current}`); }}>{done ? "確定しました" : "予約を確定"}</Press>
      </div>
    </Section>
  );
}

function Shapes({ report }) {
  const link = (e) => { e.preventDefault(); report("link:price"); };
  return (
    <Section title="文字の長さ・札・見た目の入れ替え">
      <Press id="btn_long" cls="bt-long" onPress={() => report("long:pressed")}>キャンセル料がかからない期限と返金の方法をくわしく確認してから予約する</Press>
      <Press id="btn_two" cls="bt-two" onPress={() => report("two:pressed")}><span className="bt-main">朝食付きプラン</span><span className="bt-sub">1泊 12,800円から・大人2名</span></Press>
      <div className="bt-wrap">
        <Press id="btn_cart" cls="bt-icontext" onPress={() => report("cart:3")}>カート <span className="badge">3</span></Press>
        {PLAIN
          ? <div id="link_button" className="btn" onClick={() => report("link:price")}>料金表を開く</div>
          : <a id="link_button" className="btn" href="#price" onClick={link}>料金表を開く</a>}
        <Press bare id="btn_linklike" cls="bt-linklike" onPress={() => report("linklike:pressed")}>入力内容を消す</Press>
      </div>
    </Section>
  );
}

const FILTERS = [["breakfast", "朝食付き"], ["onsen", "温泉"], ["nosmoke", "禁煙"], ["station", "駅から近い"]];
const APPLIED = [["kyoto", "京都"], ["two", "大人2名"], ["night", "2泊"]];
function Chips({ report }) {
  const [picked, setPicked] = useState([]);
  const [chips, setChips] = useState(APPLIED);
  const flip = (key) => {
    const next = picked.includes(key) ? picked.filter((k) => k !== key) : [...picked, key];
    setPicked(next);
    report(`filter:${FILTERS.map(([k]) => k).filter((k) => next.includes(k)).join("+") || "none"}`);
  };
  return (
    <Section title="チップ">
      <div className="bt-chips">
        {FILTERS.map(([key, label]) => (
          <Press key={key} bare id={`chip_${key}`} cls="bt-chip" pressed={picked.includes(key)} onPress={() => flip(key)}>{label}</Press>
        ))}
      </div>
      <p className="bt-note">適用中の条件(×で外す)</p>
      <div className="bt-chips">
        {chips.map(([key, label]) => (
          <span key={key} className="bt-tag">{label}
            <Press bare id={`chip_remove_${key}`} cls="bt-x" name={`${label}を外す`} onPress={() => { setChips(chips.filter(([k]) => k !== key)); report(`removed:${key}`); }}><Icon name="close" size={14} /></Press>
          </span>
        ))}
        {chips.length === 0 && <span className="bt-note">条件はありません</span>}
      </div>
    </Section>
  );
}

const HOTELS = [["1", "湯けむりの宿 あさぎり", "箱根・温泉"], ["2", "町家の宿 こもれび", "京都・朝食付き"], ["3", "海辺のホテル なぎさ", "那覇・眺望"]];
function Rows({ report }) {
  const List = PLAIN ? "div" : "ul";
  const Row = PLAIN ? "div" : "li";
  return (
    <Section title="行ごとの同じ名前のボタン">
      <List className="bt-rows">
        {HOTELS.map(([key, name, note]) => (
          <Row key={key} className="bt-row">
            <span><strong>{name}</strong><small>{note}</small></span>
            <Press id={`btn_detail_${key}`} onPress={() => report(`detail:${key}`)}>詳細</Press>
          </Row>
        ))}
      </List>
    </Section>
  );
}

function Nested({ report }) {
  const [saved, setSaved] = useState(false);
  const save = (e) => { e.stopPropagation(); setSaved(!saved); report(`saved:${!saved}`); };
  const open = () => report("card:open");
  return (
    <Section title="押せるカードの中のボタン">
      <div id="card_nest" className="bt-card" onClick={PLAIN ? open : undefined}>
        <img className="bt-card-photo" src="/room-view.svg" {...(PLAIN ? {} : { alt: "" })} />
        <div className="bt-card-body">
          {PLAIN
            ? <div id="card_nest_title" className="bt-card-title">花霞の離れ</div>
            : <a id="card_nest_title" className="bt-card-title" href="#nest" onClick={(e) => { e.preventDefault(); open(); }}>花霞の離れ</a>}
          <div className="bt-card-note">露天風呂付き・1泊 24,000円</div>
        </div>
        <Press bare id="btn_nest_fav" cls="bt-heart" name="花霞の離れを保存" pressed={saved} onPress={save}><Icon name="heart" /></Press>
      </div>
    </Section>
  );
}

function Natives({ report }) {
  const [note, setNote] = useState("");
  const send = (e) => { e.preventDefault(); report("submit:sent"); };
  return (
    <Section title="input と summary で作るボタン">
      {PLAIN ? (
        <div className="bt-form">
          <input className="bt-field" placeholder="ひとこと" value={note} onChange={(e) => setNote(e.target.value)} />
          <div className="bt-wrap">
            <div id="btn_submit" className="btn primary" onClick={() => report("submit:sent")}>問い合わせを送る</div>
            <div id="btn_input_button" className="btn" onClick={() => report("input:estimate")}>見積もりを出す</div>
            <div id="btn_reset" className="btn" onClick={() => { setNote(""); report("input:reset"); }}>書き直す</div>
            <div id="btn_image" className="bt-image" onClick={() => report("image:zoom")}><img src="/room-bath.svg" /></div>
          </div>
        </div>
      ) : (
        <form className="bt-form" onSubmit={send}>
          <input className="bt-field" type="text" aria-label="ひとこと" placeholder="ひとこと" value={note} onChange={(e) => setNote(e.target.value)} />
          <div className="bt-wrap">
            <input id="btn_submit" className="btn primary" type="submit" value="問い合わせを送る" />
            <input id="btn_input_button" className="btn" type="button" value="見積もりを出す" onClick={() => report("input:estimate")} />
            <input id="btn_reset" className="btn" type="button" value="書き直す" onClick={() => { setNote(""); report("input:reset"); }} />
            <input id="btn_image" className="bt-image" type="image" src="/room-bath.svg" alt="浴室の写真を拡大" onClick={(e) => { e.preventDefault(); report("image:zoom"); }} />
          </div>
        </form>
      )}
      <Summary report={report} />
    </Section>
  );
}

function Summary({ report }) {
  const [open, setOpen] = useState(false);
  const body = <p className="bt-panel">ご利用日の3日前までは無料です。それ以降は宿泊料金の半額をいただきます。</p>;
  if (PLAIN) return (
    <div className="bt-details">
      <div id="summary_cancel" className="bt-summary" onClick={() => { setOpen(!open); report(`summary:${!open}`); }}>{open ? "▾" : "▸"} キャンセル規定</div>
      {open && body}
    </div>
  );
  return (
    <details className="bt-details" onToggle={(e) => report(`summary:${e.currentTarget.open}`)}>
      <summary id="summary_cancel" className="bt-summary">キャンセル規定</summary>
      {body}
    </details>
  );
}

function Small({ report }) {
  const [banner, setBanner] = useState(true);
  const [more, setMore] = useState(3);
  const [guests, setGuests] = useState(2);
  const step = (by) => () => { const next = Math.min(9, Math.max(1, guests + by)); setGuests(next); report(`guests:${next}`); };
  return (
    <Section title="小さなボタン・ボタンに見えない物">
      {banner && (
        <div className="bt-banner">
          <span>早割は今週末までです</span>
          <Press bare id="btn_close" cls="bt-close" name="お知らせを閉じる" onPress={() => { setBanner(false); report("banner:closed"); }}><Icon name="close" size={14} /></Press>
        </div>
      )}
      <div className="bt-stepper">
        <span>大人</span>
        <Press id="btn_minus" cls="bt-round" name="大人を減らす" disabled={guests === 1} onPress={step(-1)}>−</Press>
        <span id="txt_guests" className="bt-value">{guests}名</span>
        <Press id="btn_plus" cls="bt-round" name="大人を増やす" disabled={guests === 9} onPress={step(1)}>＋</Press>
      </div>
      <div id="btn_nopointer" className="bt-nopointer" {...(PLAIN ? {} : { role: "button", tabIndex: 0 })}
        onClick={() => { setMore(more + 3); report(`more:${more + 3}`); }}>口コミをもっと読み込む</div>
    </Section>
  );
}

export function Buttons({ report }) {
  return (
    <div className="bt-page">
      {[Basic, Icons, Toggles, Segments, Split, Disabled, Busy, Shapes, Chips, Rows, Nested, Natives, Small].map((Part, i) => <Part key={i} report={report} />)}
      <Press bare id="fab_chat" cls="bt-fab" name="チャットで相談" onPress={() => report("fab:chat")}><Icon name="chat" size={26} /></Press>
    </div>
  );
}
