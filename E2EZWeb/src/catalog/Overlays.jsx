import { useEffect, useRef, useState } from "react";
import { PLAIN, UI } from "../ui.js";
import { Section } from "./Catalog.jsx";
import { aria, Tap } from "./Pickers.jsx";
import "./Overlays.css";

/** 自作の覆い。設定した版は role=dialog・aria-modal・Esc・フォーカス。背景を押すと閉じる */
function Layer({ id, title, kind, onClose, dismissible = true, alert, children }) {
  const box = useRef(null);
  useEffect(() => {
    if (PLAIN) return;
    const before = document.activeElement;
    box.current.focus();
    return () => before?.focus?.();
  }, []);
  return (
    <div id={`${id}_back`} className={`ov-back ${kind}`} onClick={(e) => { if (dismissible && e.target === e.currentTarget) onClose(); }}>
      <div id={id} ref={box} className={`ov-box ${kind}`}
        {...aria({ role: alert ? "alertdialog" : "dialog", "aria-modal": true, "aria-labelledby": `${id}_title`, tabIndex: -1, onKeyDown: (e) => { if (e.key === "Escape") { e.stopPropagation(); onClose(); } } })}>
        {PLAIN ? <div id={`${id}_title`} className="heading">{title}</div> : <h2 id={`${id}_title`} className="heading">{title}</h2>}
        {children}
      </div>
    </div>
  );
}

const Actions = ({ children }) => <div className="ov-actions">{children}</div>;

/** ボタンの下に開くメニュー */
function Menu({ report }) {
  const [open, setOpen] = useState(false);
  const [sub, setSub] = useState(false);
  const pick = (v) => { setOpen(false); setSub(false); report(`menu:${v}`); };
  const item = (id, text, onClick, more) => <Tap id={id} className="ov-item" onClick={onClick} {...aria({ role: "menuitem", ...more })}>{text}</Tap>;
  return (
    <div className="ov-menu-wrap" {...aria({ onKeyDown: (e) => { if (e.key === "Escape") { setOpen(false); setSub(false); } } })}>
      <Tap id="ov_menu_btn" className="ov-btn" onClick={() => { setOpen(!open); setSub(false); }} {...aria({ "aria-haspopup": "menu", "aria-expanded": open })}>予約の操作 ▾</Tap>
      {open && (
        <div id="ov_menu" className="ov-menu" {...aria({ role: "menu", "aria-label": "予約の操作" })}>
          {item("ov_menu_change", "日程を変える", () => pick("change"))}
          {item("ov_menu_receipt", "領収書を出す", () => pick("receipt"))}
          {item("ov_menu_share", "友だちに送る ▸", () => setSub(!sub), { "aria-haspopup": "menu", "aria-expanded": sub })}
          {sub && (
            <div id="ov_submenu" className="ov-sub" {...aria({ role: "menu", "aria-label": "友だちに送る" })}>
              {item("ov_sub_mail", "メールで送る", () => pick("mail"))}
              {item("ov_sub_copy", "リンクを写す", () => pick("copy"))}
            </div>
          )}
          <Tap id="ov_menu_export" className="ov-item" disabled {...aria({ role: "menuitem" })}>予定表に出す(準備中)</Tap>
        </div>
      )}
    </div>
  );
}

/** 右クリックと長押しで開くメニュー。ボタンでも開ける */
function ContextMenu({ report }) {
  const [open, setOpen] = useState(false);
  const timer = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);
  const cancel = () => clearTimeout(timer.current);
  const pick = (v) => { setOpen(false); report(`context:${v}`); };
  return (
    <div className="ov-menu-wrap">
      <div id="ov_context" className="ov-card" onContextMenu={(e) => { e.preventDefault(); setOpen(true); }}
        onPointerDown={() => { cancel(); timer.current = setTimeout(() => setOpen(true), 600); }} onPointerUp={cancel} onPointerCancel={cancel} onPointerLeave={cancel}>
        <strong>箱根の湯宿 ふじみ</strong><span>長押しか右クリックで操作を出す</span>
      </div>
      <Tap id="ov_context_btn" className="ov-btn" onClick={() => setOpen(!open)} {...aria({ "aria-haspopup": "menu", "aria-expanded": open })}>宿の操作</Tap>
      {open && (
        <div className="ov-menu" {...aria({ role: "menu", "aria-label": "宿の操作" })}>
          <Tap id="ov_context_save" className="ov-item" onClick={() => pick("save")} {...aria({ role: "menuitem" })}>候補に入れる</Tap>
          <Tap id="ov_context_hide" className="ov-item" onClick={() => pick("hide")} {...aria({ role: "menuitem" })}>この宿を隠す</Tap>
          <Tap id="ov_context_close" className="ov-item" onClick={() => setOpen(false)} {...aria({ role: "menuitem" })}>やめる</Tap>
        </div>
      )}
    </div>
  );
}

const PHOTOS = [["/room.svg", "客室の写真"], ["/area-kyoto.svg", "周りの景色の写真"]];

export function Overlays({ report }) {
  const [open, setOpen] = useState({});
  const show = (k) => setOpen((o) => ({ ...o, [k]: true }));
  const hide = (k) => setOpen((o) => ({ ...o, [k]: false }));
  const done = (k, v) => { hide(k); report(`${k}:${v}`); };
  const [tip, setTip] = useState(false);
  const [saved, setSaved] = useState(true);
  const [toast, setToast] = useState(false);
  const [photo, setPhoto] = useState(0);
  const [banner, setBanner] = useState(true);
  const pop = useRef(null);
  useEffect(() => {
    if (!toast) return;
    const t = setTimeout(() => setToast(false), 10000);
    return () => clearTimeout(t);
  }, [toast]);
  useEffect(() => {
    if (!open.loading) return;
    const t = setTimeout(() => done("loading", "done"), 2000);
    return () => clearTimeout(t);
  }, [open.loading]);
  const opener = (id, text, key) => <Tap id={id} className="ov-btn" onClick={() => show(key)}>{text}</Tap>;

  return (
    <div className="ov">
      {banner && (
        <div id="ov_banner" className="ov-banner" {...aria({ role: "region", "aria-label": "お知らせ" })}>
          <span>春の早割を受け付けています</span>
          <Tap id="ov_banner_close" className="ov-x" label="お知らせを閉じる" onClick={() => { setBanner(false); report("banner:closed"); }}>×</Tap>
        </div>
      )}
      <Section title="ダイアログ">
        <div className="ov-row">
          {opener("ov_dialog_open", "宿の案内", "dialog")}
          {opener("ov_confirm_open", "予約を取り消す", "confirm")}
          {opener("ov_custom_open", "割引の説明", "custom")}
          {opener("ov_stack_open", "支払い方法", "stack")}
          {opener("ov_anim_open", "ゆっくり開く案内", "anim")}
        </div>
      </Section>
      <Section title="シートとパネル">
        <div className="ov-row">
          {opener("ov_sheet_open", "下から絞り込み", "sheet")}
          {opener("ov_panel_open", "横からお気に入り", "panel")}
          {opener("ov_full_open", "全画面で規約", "full")}
          {opener("ov_float_open", "相談の小窓", "float")}
        </div>
      </Section>
      <Section title="メニュー">
        <div className="ov-row ov-top"><Menu report={report} /></div>
        <ContextMenu report={report} />
      </Section>
      <Section title="吹き出しと説明">
        <div className="ov-row">
          <span className="ov-anchor">
            <Tap id="ov_tip_btn" className="ov-btn" onClick={() => setTip(!tip)} {...aria({ "aria-expanded": tip, "aria-controls": "ov_tip" })}>料金の内訳</Tap>
            {tip && <span id="ov_tip" className="ov-bubble" {...aria({ role: "note" })}>室料 ¥18,000 と入湯税 ¥150</span>}
          </span>
          <span className="ov-anchor ov-hover">
            <Tap id="ov_hover" className="ov-btn" {...aria({ "aria-describedby": "ov_hover_tip" })}>サービス料</Tap>
            <span id="ov_hover_tip" className="ov-tooltip" {...aria({ role: "tooltip" })}>料金に含まれています</span>
          </span>
          <Tap id="ov_popover_btn" className="ov-btn" onClick={() => pop.current.togglePopover()}>ポイントの説明</Tap>
          <div id="ov_popover" ref={pop} className="ov-popover" popover="auto" onToggle={(e) => report(`popover:${e.newState}`)}>
            <p>100円ごとに1ポイントたまります</p>
            <Tap id="ov_popover_close" className="ov-btn" onClick={() => pop.current.hidePopover()}>わかりました</Tap>
          </div>
        </div>
      </Section>
      <Section title="通知と読み込み">
        <div className="ov-row">
          <Tap id="ov_toast_btn" className="ov-btn" onClick={() => { setSaved(false); setToast(true); report("saved:off"); }} disabled={!saved}>{saved ? "お気に入りを外す" : "お気に入りから外しました"}</Tap>
          {opener("ov_loading_open", "空室を調べ直す", "loading")}
          {opener("ov_cookie_open", "Cookie の設定", "cookie")}
        </div>
        <div {...aria({ role: "status" })}>
          {toast && (
            <div id="ov_toast" className="ov-toast">
              <span>お気に入りから外しました</span>
              <Tap id="ov_undo" className="ov-undo" onClick={() => { setSaved(true); setToast(false); report("saved:on"); }}>元に戻す</Tap>
            </div>
          )}
        </div>
      </Section>
      <Section title="写真の拡大">
        <Tap id="ov_photo_open" className="ov-thumb" label="客室の写真を大きく見る" onClick={() => { setPhoto(0); show("photo"); }}><img src={PHOTOS[0][0]} {...aria({ alt: "客室の写真" })} /></Tap>
      </Section>
      <Section title="下に固定した帯">
        <div className="ov-row"><Tap id="ov_bar_toggle" className="ov-btn" onClick={() => setOpen((o) => ({ ...o, bar: !o.bar }))} {...aria({ "aria-pressed": !!open.bar })}>{open.bar ? "帯をしまう" : "予約の帯を固定する"}</Tap></div>
        <p>料金の内容と取り消しの決まりを確かめてから予約してください。下の帯は画面の下に貼り付き、この欄の後ろの部品に重なることがあります。</p>
        <Tap id="ov_last" className="ov-btn ov-wide" onClick={() => report("last:policy")}>取り消しの決まりを読む</Tap>
      </Section>
      {open.bar && (
        <>
          <div className="ov-spacer" />
          <div id="ov_bar" className="ov-bar"><span>合計 ¥18,150</span><Tap id="ov_bar_book" className="ov-primary" onClick={() => report("bar:book")}>この内容で予約</Tap></div>
        </>
      )}

      {open.dialog && (
        <UI.Modal id="ov_dialog" title="宿の案内" onClose={() => done("dialog", "esc")}>
          <p>チェックインは15時から、チェックアウトは10時までです。</p>
          <Actions><Tap id="ov_dialog_close" className="ov-primary" onClick={() => done("dialog", "closed")}>閉じる</Tap></Actions>
        </UI.Modal>
      )}
      {open.confirm && (
        <Layer id="ov_confirm" title="予約を取り消しますか" kind="center" alert dismissible={false} onClose={() => done("confirm", "no")}>
          <p>取り消すと元に戻せません。</p>
          <Actions>
            <Tap id="ov_no" className="ov-btn" onClick={() => done("confirm", "no")}>いいえ</Tap>
            <Tap id="ov_yes" className="ov-primary ov-danger" onClick={() => done("confirm", "yes")}>はい</Tap>
          </Actions>
        </Layer>
      )}
      {open.custom && (
        <Layer id="ov_custom" title="割引の説明" kind="center" onClose={() => done("custom", "dismissed")}>
          <p>3泊以上で1割引になります。外側を押すと閉じます。</p>
          <Actions><Tap id="ov_custom_ok" className="ov-primary" onClick={() => done("custom", "ok")}>了解しました</Tap></Actions>
        </Layer>
      )}
      {open.stack && (
        <Layer id="ov_stack" title="支払い方法" kind="center" onClose={() => done("stack", "closed")}>
          <p>現地払いか、カード払いを選べます。</p>
          <Actions>
            <Tap id="ov_stack_close" className="ov-btn" onClick={() => done("stack", "closed")}>支払いをやめる</Tap>
            <Tap id="ov_stack_next" className="ov-primary" onClick={() => show("stack2")}>カードを登録する</Tap>
          </Actions>
        </Layer>
      )}
      {open.stack2 && (
        <Layer id="ov_stack2" title="カードの登録" kind="center upper" onClose={() => done("stack2", "back")}>
          <p>この端末には番号を保存しません。</p>
          <Actions>
            <Tap id="ov_stack2_back" className="ov-btn" onClick={() => done("stack2", "back")}>ひとつ戻る</Tap>
            <Tap id="ov_stack2_ok" className="ov-primary" onClick={() => { hide("stack"); done("stack2", "ok"); }}>登録する</Tap>
          </Actions>
        </Layer>
      )}
      {open.anim && (
        <Layer id="ov_anim" title="ゆっくり開く案内" kind="center slow" onClose={() => done("anim", "closed")}>
          <p>開き終わるまで300ミリ秒かかります。</p>
          <Actions><Tap id="ov_anim_ok" className="ov-primary" onClick={() => done("anim", "ok")}>確認しました</Tap></Actions>
        </Layer>
      )}
      {open.sheet && (
        <Layer id="ov_sheet" title="絞り込み" kind="sheet" onClose={() => done("sheet", "dismissed")}>
          {["温泉つき", "朝食つき", "駅から近い"].map((t, i) => <Tap key={t} id={`ov_filter_${i + 1}`} className="ov-item" onClick={() => done("sheet", t)}>{t}</Tap>)}
        </Layer>
      )}
      {open.panel && (
        <Layer id="ov_panel" title="お気に入り" kind="panel" onClose={() => done("panel", "dismissed")}>
          <Tap id="ov_panel_1" className="ov-item" onClick={() => done("panel", "umi")}>海辺の宿 なぎさ</Tap>
          <Tap id="ov_panel_2" className="ov-item" onClick={() => done("panel", "yama")}>山の宿 こだま</Tap>
          <Actions><Tap id="ov_panel_close" className="ov-btn" onClick={() => done("panel", "closed")}>パネルを閉じる</Tap></Actions>
        </Layer>
      )}
      {open.full && (
        <Layer id="ov_full" title="利用規約" kind="full" onClose={() => done("full", "closed")}>
          {Array.from({ length: 12 }, (_, i) => <p key={i}>第{i + 1}条 予約した人は、到着の予定が変わるときは宿へ知らせてください。</p>)}
          <Actions><Tap id="ov_full_ok" className="ov-primary" onClick={() => done("full", "agree")}>規約に同意する</Tap></Actions>
        </Layer>
      )}
      {open.float && (
        <div id="ov_float" className="ov-float" {...aria({ role: "dialog", "aria-label": "相談の小窓" })}>
          <strong>相談の小窓</strong>
          <p>ご不明な点はありませんか。</p>
          <Actions>
            <Tap id="ov_float_close" className="ov-btn" onClick={() => done("float", "closed")}>小窓を閉じる</Tap>
            <Tap id="ov_float_ask" className="ov-primary" onClick={() => report("float:ask")}>質問する</Tap>
          </Actions>
        </div>
      )}
      {open.photo && (
        <Layer id="ov_viewer" title={PHOTOS[photo][1]} kind="viewer" onClose={() => done("photo", "closed")}>
          <img className="ov-large" src={PHOTOS[photo][0]} {...aria({ alt: PHOTOS[photo][1] })} />
          <Actions>
            <Tap id="ov_photo_close" className="ov-btn" onClick={() => done("photo", "closed")}>拡大をやめる</Tap>
            <Tap id="ov_photo_next" className="ov-btn" onClick={() => { setPhoto((photo + 1) % PHOTOS.length); report(`photo:${((photo + 1) % PHOTOS.length) + 1}`); }}>次の写真</Tap>
          </Actions>
        </Layer>
      )}
      {open.loading && (
        <div id="ov_loading" className="ov-back center ov-loading" {...aria({ role: "alertdialog", "aria-modal": true, "aria-label": "読み込み中", "aria-busy": true })}>
          <div className="ov-spinner" /><div>読み込んでいます</div>
        </div>
      )}
      {open.cookie && (
        <div id="ov_cookie" className="ov-cookie" {...aria({ role: "region", "aria-label": "Cookie の同意" })}>
          <p>使いやすくするために Cookie を使います。</p>
          <Actions>
            <Tap id="ov_cookie_no" className="ov-btn" onClick={() => done("cookie", "necessary")}>必要な分だけ</Tap>
            <Tap id="ov_cookie_yes" className="ov-primary" onClick={() => done("cookie", "all")}>すべて許可</Tap>
          </Actions>
        </div>
      )}
    </div>
  );
}
