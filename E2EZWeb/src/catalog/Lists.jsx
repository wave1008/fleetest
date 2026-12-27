import { useEffect, useRef, useState } from "react";
import { PLAIN } from "../ui.js";
import { Section } from "./Catalog.jsx";
import { H } from "./Navigation.jsx";
import "./Lists.css";

// 表の部品。設定していない版は同じ class の div
const Tb = (p) => <H as="table" {...p} />;
const Thead = (p) => <H as="thead" {...p} />;
const Tbody = (p) => <H as="tbody" {...p} />;
const Tr = ({ className = "", ...p }) => <H as="tr" className={`ls-tr ${className}`} {...p} />;
const Th = ({ a, ...p }) => <H as="th" plain="span" a={{ scope: "col", ...a }} {...p} />;
const Td = (p) => <H as="td" plain="span" {...p} />;
const Ul = ({ className = "", ...p }) => <H as="ul" className={`ls-ul ${className}`} {...p} />;
const Li = (p) => <H as="li" {...p} />;

const HOTELS = [["kamo", "鴨川の宿", 18000, 4.6], ["yunohana", "湯の花荘", 16500, 4.2], ["shio", "潮風リゾート", 32000, 4.8], ["machiya", "町家はなれ", 12800, 3.9]];
const yen = (n) => `${n.toLocaleString("ja-JP")}円`;
const KANA = [["あ", ["会津屋", "青葉館", "伊勢路", "いろは荘", "梅の家"]], ["か", ["加賀亭", "菊水", "雲井", "欅の宿"]], ["さ", ["桜庵", "汐見荘", "鈴の屋", "清流館"]], ["た", ["滝乃湯", "千鳥", "月の庭", "鶴屋"]], ["な", ["長月", "錦楼", "野の花"]]];

function Sortable({ report }) {
  const [sort, setSort] = useState(null);
  const rows = [...HOTELS];
  if (sort) rows.sort((x, y) => (sort.key === 1 ? x[1].localeCompare(y[1], "ja") : x[sort.key] - y[sort.key]) * sort.dir);
  const press = (key, name) => () => {
    const dir = sort?.key === key ? -sort.dir : 1;
    setSort({ key, dir });
    report(`sort:${name}:${dir > 0 ? "asc" : "desc"}`);
  };
  return (
    <Tb id="tbl_sort" className="ls-table">
      <Thead><Tr>
        {[[1, "name", "宿の名前"], [2, "price", "料金"], [3, "score", "評価"]].map(([key, name, label]) => (
          <Th key={name} a={{ "aria-sort": sort?.key === key ? (sort.dir > 0 ? "ascending" : "descending") : undefined }}>
            <H id={`sort_${name}`} className={`ls-sort${sort?.key === key ? (sort.dir > 0 ? " asc" : " desc") : ""}`} onClick={press(key, name)}>{label}</H>
          </Th>
        ))}
      </Tr></Thead>
      <Tbody>{rows.map(([k, name, price, score]) => <Tr key={k}><Td>{name}</Td><Td className="ls-num">{yen(price)}</Td><Td className="ls-num">{score}</Td></Tr>)}</Tbody>
    </Tb>
  );
}

const PLANS = [["素泊まり", ["9,800円", "10,800円", "11,800円", "13,800円", "14,800円", "18,800円", "21,800円"]], ["朝食付き", ["11,400円", "12,400円", "13,400円", "15,400円", "16,400円", "20,400円", "23,400円"]], ["2食付き", ["16,000円", "17,000円", "18,000円", "20,000円", "21,000円", "25,000円", "28,000円"]]];
const DAYS = ["月曜", "火曜", "水曜", "木曜", "金曜", "土曜", "祝前日"];

const Wide = () => (
  <H as="div" id="box_wide" className="ls-wide" a={{ role: "region", "aria-label": "曜日ごとの料金", tabIndex: 0 }}>
    <Tb className="ls-table">
      <Thead><Tr className="w8"><Th>プラン</Th>{DAYS.map((d) => <Th key={d}>{d}</Th>)}</Tr></Thead>
      <Tbody>{PLANS.map(([plan, prices]) => <Tr key={plan} className="w8"><Th a={{ scope: "row" }}>{plan}</Th>{prices.map((p, i) => <Td key={i} className="ls-num">{p}</Td>)}</Tr>)}</Tbody>
    </Tb>
  </H>
);

const GUESTS = [["sato", "佐藤 様", "松の間"], ["suzuki", "鈴木 様", "竹の間"], ["tanaka", "田中 様", "梅の間"]];

/** 設定していない版の印は色の付いた四角だけ */
const Box = ({ id, on, mixed, label, onClick }) => (PLAIN
  ? <span id={id} className={`box${on || mixed ? " on" : ""}`} onClick={onClick} />
  : <input id={id} type="checkbox" checked={on} ref={(el) => { if (el) el.indeterminate = !!mixed; }} aria-label={label} onChange={onClick} />);

function Selectable({ report }) {
  const [rows, setRows] = useState(GUESTS);
  const [picked, setPicked] = useState([]);
  const toggle = (k) => () => {
    const next = picked.includes(k) ? picked.filter((p) => p !== k) : [...picked, k];
    setPicked(next);
    report(`select:${next.join("+") || "none"}`);
  };
  const all = rows.length > 0 && picked.length === rows.length;
  return (
    <>
      <div className="ls-bulk">
        <span id="txt_picked">{`${picked.length}件を選択中`}</span>
        <H id="btn_bulk" className={`btn${picked.length ? "" : " off"}`} a={{ disabled: !picked.length }} onClick={() => { if (!picked.length) return; setRows(rows.filter(([k]) => !picked.includes(k))); report(`bulk:${picked.join("+")}`); setPicked([]); }}>まとめて取り消す</H>
      </div>
      <Tb id="tbl_select" className="ls-table">
        <Thead><Tr className="sel"><Th><Box id="chk_all" label="すべて選ぶ" on={all} mixed={!all && picked.length > 0} onClick={() => { const next = all ? [] : rows.map(([k]) => k); setPicked(next); report(`select:${next.join("+") || "none"}`); }} /></Th><Th>予約者</Th><Th>部屋</Th></Tr></Thead>
        <Tbody>{rows.map(([k, name, room]) => (
          <Tr key={k} className={`sel${picked.includes(k) ? " picked" : ""}`} a={{ "aria-selected": picked.includes(k) }}>
            <Td><Box id={`chk_${k}`} label={`${name}を選ぶ`} on={picked.includes(k)} onClick={toggle(k)} /></Td><Td>{name}</Td><Td>{room}</Td>
          </Tr>
        ))}</Tbody>
      </Tb>
    </>
  );
}

function Expandable({ report }) {
  const [open, setOpen] = useState(null);
  return (
    <Ul>
      {[["r101", "7月の予約", "2泊・大人2名", "松の間。夕食は18時から。"], ["r102", "9月の予約", "1泊・大人1名", "竹の間。素泊まりプラン。"]].map(([k, title, sum, detail]) => (
        <Li key={k}>
          <H id={`row_${k}`} className={`ls-row chev${open === k ? " open" : ""}`} a={{ "aria-expanded": open === k }} onClick={() => { setOpen(open === k ? null : k); report(`row:${k}:${open === k ? "close" : "open"}`); }}>
            <strong>{title}</strong><span className="ls-sub">{sum}</span>
          </H>
          {open === k && <div className="ls-detail">{detail}<br /><H id={`cancel_${k}`} className="btn" onClick={() => report(`cancel:${k}`)}>この予約を取り消す</H></div>}
        </Li>
      ))}
    </Ul>
  );
}

function Infinite({ report }) {
  const [count, setCount] = useState(20);
  const [loading, setLoading] = useState(false);
  const timer = useRef(null);
  useEffect(() => () => clearTimeout(timer.current), []);
  const onScroll = (e) => {
    const el = e.currentTarget;
    if (loading || count >= 60 || el.scrollHeight - el.scrollTop - el.clientHeight > 40) return;
    setLoading(true);
    timer.current = setTimeout(() => { setCount(count + 20); setLoading(false); report(`infinite:${count + 20}`); }, 600);
  };
  return (
    <div id="box_infinite" className="ls-scroll" onScroll={onScroll}>
      <Ul>{Array.from({ length: count }, (_, i) => <Li key={i}><H id={`review_${i + 1}`} className="ls-row" onClick={() => report(`review:${i + 1}`)}>{`口コミ ${i + 1} 件目`}</H></Li>)}</Ul>
      <div className="ls-foot">{loading ? "読み込み中…" : count >= 60 ? "これで全部です" : "下へ送ると続きを読み込みます"}</div>
    </div>
  );
}

const PHOTOS = ["玄関", "坪庭", "客室", "大浴場", "露天風呂", "夕食", "朝食", "中庭", "帳場"];

function LoadMore({ report }) {
  const [count, setCount] = useState(3);
  return (
    <>
      <Ul>{PHOTOS.slice(0, count).map((p, i) => <Li key={p}><H id={`photo_${i + 1}`} className="ls-row" onClick={() => report(`photo:${i + 1}`)}>{`${p}の写真`}</H></Li>)}</Ul>
      {count < PHOTOS.length ? <H id="btn_load_more" className="btn" onClick={() => { setCount(count + 3); report(`more:${count + 3}`); }}>もっと見る</H> : <p className="ls-foot">写真は以上です</p>}
    </>
  );
}

const ROW = 48, VIEW = 288;
function Virtual({ report }) {
  const [top, setTop] = useState(0);
  const first = Math.max(0, Math.floor(top / ROW) - 2), last = Math.min(1000, Math.ceil((top + VIEW) / ROW) + 2);
  return (
    <H as="div" id="box_virtual" className="ls-scroll" style={{ height: VIEW }} a={{ role: "list", "aria-label": "部屋番号の一覧" }} onScroll={(e) => setTop(e.currentTarget.scrollTop)}>
      <div style={{ height: ROW * 1000, position: "relative" }}>
        {Array.from({ length: last - first }, (_, j) => {
          const n = first + j + 1;
          return (
            <H as="div" key={n} className="ls-abs" style={{ top: (n - 1) * ROW, height: ROW }} a={{ role: "listitem", "aria-setsize": 1000, "aria-posinset": n }}>
              <H id={`vrow_${n}`} className="ls-row" onClick={() => report(`vrow:${n}`)}>{`${n}号室`}</H>
            </H>
          );
        })}
      </div>
    </H>
  );
}

function Kana({ report }) {
  const box = useRef(null);
  const jump = (i) => { const c = box.current; c.scrollTop = c.querySelectorAll(".ls-group")[i].offsetTop; report(`index:${KANA[i][0]}`); };
  return (
    <div className="ls-kana">
      <div id="box_kana" ref={box} className="ls-scroll">
        {KANA.map(([head, names]) => (
          <div key={head} className="ls-group">
            <H as="h3" className="ls-head">{`${head}行`}</H>
            <Ul>{names.map((n) => <Li key={n}><H className="ls-row" onClick={() => report(`kana:${n}`)}>{n}</H></Li>)}</Ul>
          </div>
        ))}
      </div>
      <H as="nav" className="ls-index" a={{ "aria-label": "五十音の索引" }}>
        {KANA.map(([head], i) => <H key={head} id={`index_${i + 1}`} className="ls-idx" a={{ "aria-label": `${head}行へ` }} onClick={() => jump(i)}>{head}</H>)}
      </H>
    </div>
  );
}

const TILES = [["kyoto", "京都", 128], ["hakone", "箱根", 84], ["kanazawa", "金沢", 61], ["naha", "那覇", 97], ["sapporo", "札幌", 73]];

const Tiles = ({ report }) => (
  <Ul className="ls-tiles">
    {TILES.map(([k, name, n]) => (
      <Li key={k}><H id={`tile_${k}`} className="ls-tile" onClick={() => report(`tile:${k}`)}><img src={`/area-${k}.svg`} alt={PLAIN ? undefined : ""} /><span className="ls-tilename">{name}</span><span className="ls-sub">{`${n}軒`}</span></H></Li>
    ))}
  </Ul>
);

const NOTES = [["朝の散歩", "白川沿いは7時台が静かです。"], ["手荷物", "チェックイン前でも荷物をお預かりします。駅からの送迎は前日までにご連絡ください。"], ["雨の日", "番傘を無料でお貸しします。"], ["夜食", "22時まで、お茶漬けを300円でご用意できます。お部屋までお持ちします。"], ["自転車", "1日500円。台数は4台です。"]];

const Masonry = ({ report }) => (
  <div className="ls-masonry">
    {NOTES.map(([t, body], i) => <H key={t} id={`note_${i + 1}`} className="ls-note" onClick={() => report(`note:${i + 1}`)}><strong>{t}</strong><span>{body}</span></H>)}
  </div>
);

function Chat({ report }) {
  const [messages, setMessages] = useState([["me", "7月18日に2名で予約しました。", "9:58"], ["them", "確認いたしました。", "9:59"], ["me", "夕食の時間は選べますか?", "10:00"], ["them", "18時か19時をお選びいただけます。", "10:01"], ["me", "では18時でお願いします。", "10:01 既読"], ["them", "ご予約ありがとうございます。", "10:02"], ["me", "駐車場は使えますか?", "10:05"], ["them", "はい、1台分をお取りします。", "10:06"], ["me", "助かります。", "10:07"], ["them", "当日はお気をつけてお越しください。", "10:08"]]);
  return (
    <>
      <H as="div" id="box_chat" className="ls-scroll ls-chat" a={{ role: "log", "aria-label": "宿とのやりとり", tabIndex: 0 }}>
        {[...messages].reverse().map(([who, text, at]) => (
          <div key={text} className={`ls-msg ${who}`}><span className="ls-bubble">{text}</span><span className="ls-at">{at}</span></div>
        ))}
      </H>
      <H id="btn_send" className="btn" onClick={() => { if (messages.length > 10) return; setMessages([...messages, ["me", "よろしくお願いします。", "10:10"]]); report("chat:sent"); }}>お礼を送る</H>
    </>
  );
}

const Timeline = () => (
  <H as="ol" className="ls-time">
    {[["4月1日 9:00", "予約を受け付けました", true], ["4月1日 9:05", "支払いが完了しました", true], ["7月18日", "チェックイン予定", false]].map(([when, what, done]) => (
      <H as="li" key={what} className={done ? "done" : ""}><span className="ls-sub">{when}</span><strong>{what}</strong></H>
    ))}
  </H>
);

function Editable({ report }) {
  const [rows, setRows] = useState([["name", "代表者", "山田 太郎"], ["tel", "電話番号", "090-0000-0000"], ["note", "要望", "静かな部屋を希望"]]);
  const [editing, setEditing] = useState(null);
  const [draft, setDraft] = useState("");
  const save = (k) => { setRows(rows.map((r) => (r[0] === k ? [k, r[1], draft] : r))); setEditing(null); report(`edit:${k}:${draft}`); };
  return (
    <Ul>
      {rows.map(([k, label, value]) => (
        <Li key={k}>
          <div className="ls-edit">
            <span className="ls-sub">{label}</span>
            {editing === k ? (
              <>
                <input id={`edit_${k}`} type="text" value={draft} aria-label={PLAIN ? undefined : label} onChange={(e) => setDraft(e.target.value)} autoFocus />
                <H id={`save_${k}`} className="btn primary" onClick={() => save(k)}>保存</H>
                <H id={`quit_${k}`} className="btn" onClick={() => setEditing(null)}>やめる</H>
              </>
            ) : (
              <>
                <span id={`value_${k}`} className="ls-value" onDoubleClick={() => { setEditing(k); setDraft(value); }}>{value}</span>
                <H id={`pen_${k}`} className="ls-pen" a={{ "aria-label": `${label}を直す` }} onClick={() => { setEditing(k); setDraft(value); }}>
                  <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true"><path d="M4 20l1-5L16 4l4 4L9 19z" /></svg>
                </H>
              </>
            )}
          </div>
        </Li>
      ))}
    </Ul>
  );
}

export const Lists = ({ report }) => (
  <>
    <Section title="並べ替えできる表"><Sortable report={report} /></Section>
    <Section title="横に長い表(1列目は固定)"><Wide /></Section>
    <Section title="行を選べる表"><Selectable report={report} /></Section>
    <Section title="押すと開く行"><Expandable report={report} /></Section>
    <Section title="送ると読み足す一覧"><Infinite report={report} /></Section>
    <Section title="ボタンで読み足す一覧"><LoadMore report={report} /></Section>
    <Section title="1000行の一覧"><Virtual report={report} /></Section>
    <Section title="見出しが貼り付く一覧"><Kana report={report} /></Section>
    <Section title="絵のタイル"><Tiles report={report} /></Section>
    <Section title="段組みの覚え書き"><Masonry report={report} /></Section>
    <Section title="会話"><Chat report={report} /></Section>
    <Section title="時系列"><Timeline /></Section>
    <Section title="その場で直せる行"><Editable report={report} /></Section>
    <Section title="0件の一覧">
      <p className="ls-sub">絞り込み: ペット可・海が見える</p>
      <div id="box_zero" className="ls-zero"><strong>0件</strong><span>条件に合う宿がありません</span><H id="btn_clear_filter" className="btn" onClick={() => report("zero:clear")}>条件を外す</H></div>
    </Section>
    {/* わざと同じ名前を3行に置く(どの行かは左の文字で分かる) */}
    <Section title="同じ名前の行">
      <Ul>
        {[["east", "東館 2階", "14,000円"], ["west", "西館 3階", "15,500円"], ["annex", "別館 1階", "19,000円"]].map(([k, where, price]) => (
          <Li key={k}><div className="ls-same"><div><strong>和室10畳</strong><div className="ls-sub">{where}</div></div><span>{price}</span><H id={`same_${k}`} className="btn" onClick={() => report(`same:${k}`)}>予約する</H></div></Li>
        ))}
      </Ul>
    </Section>
  </>
);
