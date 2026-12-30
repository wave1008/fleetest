import { useEffect, useRef, useState } from "react";
import { PLAIN } from "../ui.js";
import { Section } from "./Catalog.jsx";
import "./Inputs.css";

const cx = (...names) => names.filter(Boolean).join(" ");

/** 欄の名前の付いた枠。設定した版は <label for>、設定していない版は隣の文字だけ */
function Field({ id, text, children, cls, note }) {
  const Name = PLAIN ? "span" : "label";
  return (
    <div className={cx("in-field", cls)}>
      <Name className="in-name" {...(PLAIN ? {} : { htmlFor: id })}>{text}</Name>
      {children}
      {note && <span className="in-note">{note}</span>}
    </div>
  );
}

/** 絵のボタン(欄の中)。設定していない版は div */
const Inner = ({ id, name, onClick, children, pressed }) => (PLAIN
  ? <div id={id} className="in-inner" onClick={onClick}>{children}</div>
  : <button type="button" id={id} className="in-inner" aria-label={name} aria-pressed={pressed} onClick={onClick}>{children}</button>);

const Act = ({ id, onClick, children, cls = "" }) => (PLAIN
  ? <div id={id} className={`btn ${cls}`} onClick={onClick}>{children}</div>
  : <button type="button" id={id} className={`btn ${cls}`} onClick={onClick}>{children}</button>);

const PIN = "M12 21s-6-5.4-6-11a6 6 0 0 1 12 0c0 5.6-6 11-6 11zM12 12a2 2 0 1 0 0-4 2 2 0 0 0 0 4z";
const GLASS = "M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM16 16l4 4";
const EYE = "M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z";
const Icon = ({ d }) => <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={d} /></svg>;

/** 打った値をそのまま出す1行の欄 */
function Line({ id, text, type = "text", report, ...rest }) {
  const [value, setValue] = useState("");
  return (
    <Field id={id} text={text}>
      <input id={id} type={type} value={value} onChange={(e) => { setValue(e.target.value); report(`${id}:${e.target.value}`); }} {...rest} />
    </Field>
  );
}

function Basic({ report }) {
  return (
    <Section title="1行の欄">
      <Line id="in_name" text="お名前" report={report} />
      <div className="in-two">
        <Line id="in_sei" text="姓" report={report} />
        <Line id="in_mei" text="名" report={report} />
      </div>
      <Line id="in_tel" text="電話番号" type="tel" report={report} placeholder="090-1234-5678" />
      <Line id="in_mail" text="メールアドレス" type="email" report={report} placeholder="name@example.com" />
      <Line id="in_url" text="ウェブサイト" type="url" report={report} placeholder="https://" />
      <Line id="in_num" text="同行する人数" type="number" report={report} min="0" max="20" inputMode="numeric" />
    </Section>
  );
}

/** 罠: 2つ目の欄は、押すと枠が光ってから少し遅れて焦点が移る(それまで前の欄に焦点が残る) */
function Late({ report }) {
  const [ready, setReady] = useState(false);
  const late = {
    onMouseDown: (e) => { if (document.activeElement !== e.currentTarget) e.preventDefault(); },
    onClick: (e) => { const field = e.currentTarget; setReady(true); setTimeout(() => field.focus(), 500); },
  };
  return (
    <Section title="少し遅れて入力できる欄">
      <Line id="in_late_code" text="招待コード" report={report} />
      <div className={ready ? "in-ready" : ""}><Line id="in_late_word" text="合言葉" report={report} {...late} /></div>
    </Section>
  );
}

function Search({ report }) {
  const [text, setText] = useState("");
  const [word, setWord] = useState("");
  const Box = PLAIN ? "div" : "form";
  return (
    <Section title="検索">
      <Field id="in_search" text="宿の名前で探す">
        <div className="in-box">
          <Icon d={GLASS} />
          <input id="in_search" type="search" value={text} onChange={(e) => { setText(e.target.value); report(`search:${e.target.value}`); }} />
          {text && <Inner id="btn_search_clear" name="入力を消す" onClick={() => { setText(""); report("search:cleared"); }}>×</Inner>}
        </div>
      </Field>
      <Box onSubmit={PLAIN ? undefined : (e) => { e.preventDefault(); const v = e.currentTarget.elements.keyword.value; setWord(v); report(`enter:${v}`); }}>
        <Field id="in_keyword" text="キーワード(改行キーで検索)">
          <input id="in_keyword" type="search" name="keyword" enterKeyHint="search"
            onKeyDown={PLAIN ? (e) => { if (e.key === "Enter" && !e.nativeEvent.isComposing) { setWord(e.target.value); report(`enter:${e.target.value}`); } } : undefined} />
        </Field>
      </Box>
      {word && <p id="txt_keyword" className="in-result">「{word}」の検索結果</p>}
    </Section>
  );
}

function Password({ report }) {
  const [value, setValue] = useState("");
  const [show, setShow] = useState(false);
  return (
    <Section title="パスワード">
      <Field id="in_pass" text="パスワード" note="8文字以上">
        <div className="in-box">
          <input id="in_pass" type={show ? "text" : "password"} autoComplete="off" value={value} onChange={(e) => { setValue(e.target.value); report(`pass:${e.target.value.length}文字`); }} />
          <Inner id="btn_pass_show" name="パスワードを表示" pressed={show} onClick={() => { setShow(!show); report(`show:${!show}`); }}><Icon d={EYE} /></Inner>
        </div>
      </Field>
    </Section>
  );
}

function Text({ report }) {
  const [value, setValue] = useState("");
  return (
    <Section title="複数行">
      <Field id="in_request" text="ご要望" note={<span id="txt_length">{value.length} / 100文字</span>}>
        <textarea id="in_request" rows="4" maxLength="100" value={value} onChange={(e) => { setValue(e.target.value); report(`request:${e.target.value}`); }} />
      </Field>
      <Editable report={report} />
    </Section>
  );
}

function Editable({ report }) {
  return (
    <div className="in-field">
      <span className="in-name" id="in_review_name">口コミの本文(書式の付く欄)</span>
      <div id="in_review" className="in-editable" contentEditable suppressContentEditableWarning
        {...(PLAIN ? {} : { role: "textbox", "aria-multiline": true, "aria-labelledby": "in_review_name" })}
        onInput={(e) => report(`review:${e.currentTarget.textContent}`)} />
      <span className="in-name" id="in_memo_name">旅のメモ(書きかけあり)</span>
      <div id="in_memo" className="in-editable" contentEditable suppressContentEditableWarning
        {...(PLAIN ? {} : { role: "textbox", "aria-label": "旅のメモ" })}
        onInput={(e) => report(`memo:${e.currentTarget.textContent}`)}>朝は7時に出発</div>
    </div>
  );
}

function Floating({ report }) {
  const [company, setCompany] = useState("");
  const [area, setArea] = useState("");
  const Name = PLAIN ? "span" : "label";
  return (
    <Section title="浮き上がる名前と、名前の無い欄">
      <div className={cx("in-float", company && "filled")}>
        <input id="in_company" type="text" value={company} onChange={(e) => { setCompany(e.target.value); report(`company:${e.target.value}`); }} />
        <Name className="in-float-name" {...(PLAIN ? {} : { htmlFor: "in_company" })}>会社名</Name>
      </div>
      <div className="in-box">
        <Icon d={PIN} />
        <input id="in_area" type="text" placeholder="地域や駅の名前" value={area} onChange={(e) => { setArea(e.target.value); report(`area:${e.target.value}`); }} {...(PLAIN ? {} : { "aria-label": "地域や駅の名前" })} />
      </div>
    </Section>
  );
}

function Units({ report }) {
  return (
    <Section title="単位の付く欄">
      <UnitField id="in_budget" text="予算の上限" unit="円" inside report={report} />
      <UnitField id="in_nights" text="宿泊する数" unit="泊" report={report} />
    </Section>
  );
}
function UnitField({ id, text, unit, inside, report }) {
  const [value, setValue] = useState("");
  return (
    <Field id={id} text={text}>
      <div className={inside ? "in-box" : "in-outside"}>
        <input id={id} type="text" inputMode="numeric" value={value} onChange={(e) => { setValue(e.target.value); report(`${id}:${e.target.value}`); }} />
        <span className="in-unit">{unit}</span>
      </div>
    </Field>
  );
}

// 確認コード: (1) 欄が6つ (2) 見えない欄1つの上に升目を描く
function Codes({ report }) {
  const [digits, setDigits] = useState(Array(6).fill(""));
  const [single, setSingle] = useState("");
  const boxes = useRef([]);
  const type = (i, raw) => {
    const value = raw.replace(/\D/g, "").slice(-1);
    const next = digits.map((d, j) => (j === i ? value : d));
    setDigits(next);
    if (value && i < 5) boxes.current[i + 1].focus();
    report(`code:${next.join("")}`);
  };
  return (
    <Section title="確認コード">
      <p className="in-name">確認コード(6けた)</p>
      <div className="in-code" {...(PLAIN ? {} : { role: "group", "aria-label": "確認コード" })}>
        {digits.map((d, i) => (
          <input key={i} id={`in_code_${i + 1}`} ref={(el) => { boxes.current[i] = el; }} type="text" inputMode="numeric" autoComplete="off" value={d}
            onChange={(e) => type(i, e.target.value)} onKeyDown={(e) => { if (e.key === "Backspace" && !d && i > 0) boxes.current[i - 1].focus(); }}
            {...(PLAIN ? {} : { "aria-label": `${i + 1}けた目` })} />
        ))}
      </div>
      <p className="in-name">合言葉の番号(4けた)</p>
      <div className="in-cells">
        <input id="in_pin" type="text" inputMode="numeric" autoComplete="off" maxLength="4" value={single}
          onChange={(e) => { const v = e.target.value.replace(/\D/g, ""); setSingle(v); report(`pin:${v}`); }} {...(PLAIN ? {} : { "aria-label": "合言葉の番号" })} />
        {[0, 1, 2, 3].map((i) => <span key={i} className={cx("in-cell", i === single.length && "next")} aria-hidden="true">{single[i] ?? ""}</span>)}
      </div>
    </Section>
  );
}

// 1けた打つと 0.3 秒後に次の欄へ進む(それまで満杯の欄に焦点が残る)
function LateCodes({ report }) {
  const boxes = useRef([]);
  return (
    <Section title="遅れて進む番号">
      <p className="in-name">受付番号(4けた)</p>
      <div className="in-code">
        {[0, 1, 2, 3].map((i) => (
          <input key={i} id={`in_slow_${i + 1}`} ref={(el) => { boxes.current[i] = el; }} type="text" inputMode="numeric" autoComplete="off" maxLength="1"
            onChange={(e) => {
              if (e.target.value && i < 3) setTimeout(() => boxes.current[i + 1]?.focus(), 300);
              report(`slow:${boxes.current.map((el) => el.value).join("")}`);
            }}
            {...(PLAIN ? {} : { "aria-label": `受付番号の${i + 1}けた目` })} />
        ))}
      </div>
    </Section>
  );
}

const half = (v) => v.replace(/[！-～]/g, (c) => String.fromCharCode(c.charCodeAt(0) - 0xfee0));
function Format({ report }) {
  const [card, setCard] = useState("");
  const [code, setCode] = useState("");
  const [nick, setNick] = useState("");
  return (
    <Section title="打つと整える欄">
      <Field id="in_card" text="カード番号">
        <input id="in_card" type="text" inputMode="numeric" autoComplete="off" placeholder="0000 0000 0000 0000" value={card}
          onChange={(e) => { const v = half(e.target.value).replace(/\D/g, "").slice(0, 16).replace(/(\d{4})(?=\d)/g, "$1 "); setCard(v); report(`card:${v}`); }} />
      </Field>
      <Field id="in_half" text="予約コード" note="全角で打っても半角の大文字になります">
        <input id="in_half" type="text" autoComplete="off" value={code}
          onChange={(e) => {
            const raw = e.target.value;
            const v = e.nativeEvent.isComposing ? raw : half(raw).toUpperCase();
            setCode(v); report(`code_half:${v}`);
          }}
          onCompositionEnd={(e) => { const v = half(e.target.value).toUpperCase(); setCode(v); report(`code_half:${v}`); }} />
      </Field>
      <Field id="in_nick" text="ニックネーム" note="8文字まで">
        <input id="in_nick" type="text" maxLength="8" value={nick} onChange={(e) => { setNick(e.target.value); report(`nick:${e.target.value}`); }} />
      </Field>
    </Section>
  );
}

const PLACES = ["箱根湯本", "箱根強羅", "箱根仙石原", "草津温泉"];
function Suggest({ report }) {
  const [text, setText] = useState("");
  const [found, setFound] = useState([]);
  const picked = useRef(false);
  useEffect(() => {
    setFound([]);
    if (!text || picked.current) return undefined;
    // 候補は入力の 300ms 後(固定)
    const timer = setTimeout(() => setFound(PLACES.filter((p) => p.includes(text))), 300);
    return () => clearTimeout(timer);
  }, [text]);
  const pick = (v) => { picked.current = true; setText(v); setFound([]); report(`dest:${v}`); };
  return (
    <Section title="候補が出る欄">
      <Field id="in_dest" text="行き先">
        <input id="in_dest" type="text" autoComplete="off" placeholder="「箱根」と打つと候補が出ます" value={text}
          onChange={(e) => { picked.current = false; setText(e.target.value); report(`dest_text:${e.target.value}`); }}
          {...(PLAIN ? {} : { role: "combobox", "aria-expanded": found.length > 0, "aria-controls": "list_dest" })} />
      </Field>
      {found.length > 0 && (
        <div id="list_dest" className="in-suggest" {...(PLAIN ? {} : { role: "listbox", "aria-label": "行き先の候補" })}>
          {found.map((v) => <div key={v} className="in-option" {...(PLAIN ? {} : { role: "option", "aria-selected": false })} onClick={() => pick(v)}>{v}</div>)}
        </div>
      )}
      <Field id="in_station" text="最寄り駅(ブラウザの候補)">
        <input id="in_station" type="text" list={PLAIN ? undefined : "list_station"} onChange={(e) => report(`station:${e.target.value}`)} />
        {!PLAIN && <datalist id="list_station"><option value="小田原駅" /><option value="熱海駅" /><option value="三島駅" /></datalist>}
      </Field>
    </Section>
  );
}

function States({ report }) {
  const [subject, setSubject] = useState("送迎について");
  const [confirm, setConfirm] = useState("");
  const error = confirm && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(confirm) ? "メールアドレスの形ではありません" : "";
  return (
    <Section title="読み取り専用・無効・下書き・誤り">
      <Field id="in_readonly" text="予約番号(読み取り専用)">
        <input id="in_readonly" type="text" readOnly value="EZ-2048-7731" />
      </Field>
      <Field id="in_disabled" text="会員番号(入力できません)">
        <input id="in_disabled" type="text" disabled value="未登録" />
      </Field>
      <Field id="in_draft" text="件名(下書きあり)">
        <input id="in_draft" type="text" value={subject} onChange={(e) => { setSubject(e.target.value); report(`subject:${e.target.value}`); }} />
      </Field>
      <Field id="in_confirm" text="確認用メールアドレス" cls={error ? "bad" : ""}>
        <input id="in_confirm" type="email" value={confirm} onChange={(e) => { setConfirm(e.target.value); report(`confirm:${e.target.value}`); }}
          {...(!PLAIN && error ? { "aria-invalid": true, "aria-describedby": "in_confirm_error" } : {})} />
        {error && <span id="in_confirm_error" className="error" {...(PLAIN ? {} : { role: "alert" })}>{error}</span>}
      </Field>
    </Section>
  );
}

function Coupon({ report }) {
  const [code, setCode] = useState("");
  const [applied, setApplied] = useState("");
  const [zip, setZip] = useState("");
  const [address, setAddress] = useState("");
  return (
    <Section title="欄の横のボタンと自動入力">
      <Field id="in_coupon" text="クーポンコード">
        <div className="in-with-button">
          <input id="in_coupon" type="text" autoComplete="off" value={code} onChange={(e) => setCode(e.target.value)} />
          <Act id="btn_coupon" onClick={() => { setApplied(code || "なし"); report(`coupon:${code || "none"}`); }}>適用</Act>
        </div>
      </Field>
      {applied && <p id="txt_coupon" className="in-result">クーポン: {applied}</p>}
      <Field id="in_zip" text="郵便番号" note="1000001 と打つと住所が入ります">
        <input id="in_zip" type="text" inputMode="numeric" autoComplete="off" maxLength="8" value={zip}
          onChange={(e) => {
            const v = half(e.target.value);
            setZip(v);
            if (v.replace(/-/g, "") === "1000001") { setAddress("東京都千代田区千代田"); report("zip:filled"); }
          }} />
      </Field>
      <Field id="in_address" text="住所">
        <input id="in_address" type="text" value={address} onChange={(e) => { setAddress(e.target.value); report(`address:${e.target.value}`); }} />
      </Field>
    </Section>
  );
}

function Files({ report }) {
  const [name, setName] = useState("");
  const pick = (e) => { const v = e.target.files[0]?.name ?? ""; setName(v); report(`file:${v || "none"}`); };
  return (
    <Section title="ファイル">
      <Field id="in_file" text="本人確認書類(ブラウザの形)">
        <input id="in_file" type="file" onChange={pick} />
      </Field>
      <p className="in-name">旅行の写真(見た目を作り直した形)</p>
      {PLAIN
        ? <div id="btn_upload" className="in-drop" onClick={(e) => e.currentTarget.nextSibling.click()}>写真を選ぶ</div>
        : <label id="btn_upload" className="in-drop" htmlFor="in_photo">写真を選ぶ</label>}
      <input id="in_photo" className={PLAIN ? "in-none" : "sr-only"} type="file" accept="image/*" onChange={pick} />
      {name && <p id="txt_file" className="in-result">{name}</p>}
    </Section>
  );
}

export function Inputs({ report }) {
  return (
    <div className="in-page">
      {[Basic, Search, Password, Text, Floating, Units, Codes, Format, Suggest, States, Coupon, Files, Late, LateCodes].map((Part, i) => <Part key={i} report={report} />)}
    </div>
  );
}
