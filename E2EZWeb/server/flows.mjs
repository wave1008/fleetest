// /flows の画面が使う API と、サーバーが組み立てるページ(/flows/srv/*。設定していない版は /noa11y の下)。
// 呼ぶのは server.mjs の1か所だけ。状態はセッションの flows に持ち、/api/reset で消える。説明は docs/catalog/flows.md

const PLAIN = "/noa11y";
const MEMBER = { id: "guest", password: "onsen123", code: "135790", name: "山田 花子" };
/** 定期更新の残り室数(順に返し、最後で終わる) */
const POLL = [8, 7, 5, 4, 3];
const EVENTS = ["清掃が完了しました", "夕食の準備ができました", "送迎バスが到着しました"];
const EVENT_INTERVAL = 700;
const PRICES = { kyoto: 12000, okinawa: 23000 };

const escape = (text) => String(text).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

// 色は src/app.css の :root と同じ値(片方だけ変えない)
const CSS = `
:root{--ink:#1b2433;--sub:#566074;--line:#d5dbe5;--edge:#7b8598;--paper:#f4f6fa;--surface:#fff;--tint:#e8eef8;--ai:#1f4478;--ai-deep:#163157;--koji:#e39a4a;--shu:#ab3522;--radius:14px;--round:10px;--shadow:0 1px 2px rgb(27 36 51/6%),0 6px 20px rgb(27 36 51/7%);--mincho:"Hiragino Mincho ProN","Yu Mincho","Noto Serif JP","Noto Serif CJK JP",serif}
*{box-sizing:border-box}
body{font-family:-apple-system,system-ui,sans-serif;font-size:1rem;line-height:1.6;margin:0;color:var(--ink);background:var(--paper)}
.band{padding:14px 16px;color:#fff;font-family:var(--mincho);font-weight:700;background:linear-gradient(100deg,var(--ai-deep),var(--ai));border-bottom:3px solid var(--koji)}
.body{max-width:640px;margin:0 auto;padding:20px 16px 40px}
.title{font-family:var(--mincho);font-size:1.6rem;font-weight:700;line-height:1.35;margin:4px 0 14px}
.flow{display:table;margin:0 0 14px;padding:3px 12px;font-family:ui-monospace,Menlo,monospace;font-size:.8rem;color:var(--ai-deep);background:var(--tint);border-radius:99px}
.card{margin:0 0 16px;padding:14px 16px;background:var(--surface);border-radius:var(--radius);box-shadow:var(--shadow)}
.label{display:block;padding:6px 0}
input,textarea{display:block;width:100%;font:inherit;font-size:1rem;min-height:46px;padding:10px 14px;color:var(--ink);background:var(--surface);border:1px solid var(--edge);border-radius:var(--round);margin:4px 0 8px}
.btn{display:inline-block;font:inherit;font-size:1rem;font-weight:600;line-height:1.5;min-height:46px;padding:10px 14px;margin:0 8px 8px 0;color:var(--ai);background:var(--surface);border:1px solid var(--edge);border-radius:var(--round);text-decoration:none;cursor:pointer}
.primary{color:#fff;background:var(--ai);border-color:var(--ai)}
.back{display:inline-block;padding:11px 0;margin-right:18px;font-weight:600;color:var(--ai);text-decoration:underline;text-underline-offset:3px;cursor:pointer}
p{margin:10px 0}`;

function document_(plain, body, head = "", bare = false) {
  return `<!doctype html><html${plain ? "" : ' lang="ja"'}><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">${head}<title>E2EZ 予約</title>
<style>${plain ? "html{font:17px -apple-system,system-ui,sans-serif}" : "@supports (font:-apple-system-body){html{font:-apple-system-body}}"}${CSS}</style></head><body>${bare ? body : `<div class="band">E2EZ 予約</div>${body}`}</body></html>`;
}

/** 2つの版の部品。plain は div / span に onclick だけ */
function parts(plain) {
  const root = plain ? PLAIN : "";
  const src = (path) => `${root}/flows/srv/${path}`;
  const title = (text) => (plain ? `<div id="page_title" class="title">${escape(text)}</div>` : `<h1 id="page_title" class="title">${escape(text)}</h1>`);
  const flow = (state) => `<span id="txt_flow" class="flow"${plain ? "" : ' role="status"'}>flow=${escape(state)}</span>`;
  const link = (id, href, text) => (plain
    ? `<span id="${id}" class="back" onclick="location.assign('${href}')">${text}</span>`
    : `<a id="${id}" class="back" href="${href}">${text}</a>`);
  const button = (id, text, action, kind = "") => (plain
    ? `<div id="${id}" class="btn ${kind}" onclick="${action}">${text}</div>`
    : `<button id="${id}" type="button" class="btn ${kind}" onclick="${action}">${text}</button>`);
  const field = (id, name, text, value = "") => (plain
    ? `<div class="label"><span>${text}</span><input id="${id}" name="${name}" value="${escape(value)}"></div>`
    : `<label class="label" for="${id}">${text}<input id="${id}" name="${name}" value="${escape(value)}"></label>`);
  const submit = (id, text) => (plain
    ? `<span id="${id}" class="btn primary" onclick="this.closest('form').submit()">${text}</span>`
    : `<button id="${id}" class="btn primary">${text}</button>`);
  const footer = () => `<p>${link("link_back_list", `${root}/flows/server`, "移動の一覧へ戻る")}</p>`;
  const page = (name, state, body, head = "") => document_(plain,
    plain ? `<div class="body">${title(name)}${flow(state)}${body}</div>` : `<main class="body">${title(name)}${flow(state)}${body}</main>`, head);
  return { root, src, title, flow, link, button, field, submit, footer, page };
}

const HOTEL_NAMES = ["嵐山の宿", "祇園の宿", "有馬の宿", "城崎の宿", "別府の宿"];

async function pages({ req, res, url, state, send, readForm }, plain, name) {
  const { src, link, button, field, submit, footer, page } = parts(plain);
  const out = (body, headers) => send(res, 200, "text/html; charset=utf-8", body, headers);
  const move = (status, location) => send(res, status, "text/plain", "", { location });
  const ARRIVED = { redirect: "2回の転送", refresh: "自動の切り替え", replace: "履歴を残さない移動", later: "3秒後の移動" };

  if (name === "redirect") return move(302, src("redirect2"));
  if (name === "redirect2") return move(302, src("arrived?from=redirect"));
  if (name === "arrived") {
    const from = url.searchParams.get("from") ?? "";
    return out(page("到着した画面", `arrived:${from}`, `<div class="card"><p>${escape(ARRIVED[from] ?? "直接の移動")}で到着しました。</p></div>${button("btn_back", "戻る", "history.back()")}${footer()}`));
  }
  if (name === "refresh") {
    return out(page("切り替え中", "waiting", `<div class="card"><p>1秒後に自動で切り替わります。</p></div>${footer()}`,
      `<meta http-equiv="refresh" content="1;url=${src("arrived?from=refresh")}">`));
  }
  if (name === "replace") {
    return out(page("移動中", "waiting", `<div class="card"><p>少し待つと移ります。この画面は履歴に残りません。</p></div>${footer()}<script>setTimeout(function(){location.replace('${src("arrived?from=replace")}')},500)</script>`));
  }
  if (name === "later") {
    return out(page("移動します", "waiting", `<div class="card"><p>3秒後に移動します。</p></div>${footer()}<script>setTimeout(function(){location.assign('${src("arrived?from=later")}')},3000)</script>`));
  }
  if (name === "form" && req.method === "GET") {
    const form = (action, idPrefix, heading, label) => `<form class="card" method="post" action="${src(action)}"><p><b>${heading}</b></p>${field(`${idPrefix}_name`, "name", label)}${submit(`${idPrefix}_submit`, `${heading}で送る`)}</form>`;
    return out(page("問い合わせ", "form", `${form("form/redirect", "form_redirect", "転送あり", "お名前")}${form("form/direct", "form_direct", "転送なし", "ご担当者")}${footer()}`));
  }
  const done = (how, who) => out(page("送信の結果", `sent:${how}`, `<div class="card"><p id="txt_sent">${escape(who || "名前なし")} 様の問い合わせを受け付けました。</p></div>${button("btn_back", "戻る", "history.back()")}${footer()}`));
  if (name === "form/redirect" && req.method === "POST") {
    state.inquiry = (await readForm(req)).get("name");
    return move(303, src("form/result"));
  }
  if (name === "form/result") return done("redirect", state.inquiry);
  if (name === "form/direct" && req.method === "POST") return done("direct", (await readForm(req)).get("name"));
  if (name === "search") {
    const q = url.searchParams.get("q");
    const hits = q === null ? [] : HOTEL_NAMES.filter((h) => h.includes(q));
    const list = q === null ? "" : hits.length
      ? `<div class="card">${hits.map((h) => (plain ? `<div>${h}</div>` : `<p>${h}</p>`)).join("")}</div>`
      : `<div class="card"><p>該当する宿がありません</p></div>`;
    return out(page("サーバーで宿を探す", q === null ? "search" : `found:${hits.length}`,
      `<form class="card" method="get" action="${src("search")}">${field("field_q", "q", "宿の名前", q ?? "")}${submit("btn_q", "この名前で探す")}</form>${list}${footer()}`));
  }
  if (name === "child") {
    return out(page("利用規約", "child", `<div class="card"><p>取消料は前日が50%、当日が100%です。</p></div>${button("btn_window_close", "この窓を閉じる", "window.close()", "primary")}`));
  }
  const frame = /^frame\/([12])$/.exec(name)?.[1];
  if (frame) {
    const [heading, text, to, label] = frame === "1"
      ? ["大浴場", "朝6時から夜12時まで入れます。", "frame/2", "食事の案内へ"]
      : ["お食事", "朝食は7時から9時半までです。", "frame/1", "大浴場の案内へ"];
    const head = plain ? `<div class="title">${heading}</div>` : `<h2 class="title">${heading}</h2>`;
    return out(document_(plain, `<div class="body">${head}<p>${text}</p>${link("frame_next", src(to), label)}</div>`, "", true));
  }
  if (name === "receipt") {
    return send(res, 200, "application/octet-stream", "date,amount\n2027-01-10,12000\n", { "content-disposition": 'attachment; filename="receipt.csv"' });
  }
  return send(res, 404, "text/plain", "not found");
}

async function api({ req, res, url, state, json, readJson, delayed }, name) {
  const get = req.method === "GET";
  if (name === "login" && req.method === "POST") {
    const input = await readJson(req);
    if (input.id !== MEMBER.id || input.password !== MEMBER.password) return json(res, 401, { error: "会員IDかパスワードが違います" });
    state.pending = true;
    return json(res, 200, { next: "code" });
  }
  if (name === "code" && req.method === "POST") {
    const input = await readJson(req);
    if (!state.pending) return json(res, 409, { error: "先にログインしてください" });
    if (input.code !== MEMBER.code) return json(res, 401, { error: "確認コードが違います" });
    Object.assign(state, { pending: false, signedIn: true, expired: false });
    return json(res, 200, { name: MEMBER.name });
  }
  if ((name === "me" || name === "points") && get) {
    // 期限切れは、画面の読み込み(me)では分からず、次の操作(points)で 401 になる
    if (!state.signedIn || (state.expired && name === "points")) {
      if (name === "points") state.signedIn = false;
      return json(res, 401, { error: "ログインしてください" });
    }
    return json(res, 200, name === "me" ? { name: MEMBER.name } : { points: 2400 });
  }
  if (name === "expire" && req.method === "POST") { state.expired = true; return json(res, 200, {}); }
  if (name === "logout" && req.method === "POST") { Object.assign(state, { signedIn: false, pending: false, expired: false }); return json(res, 200, {}); }
  if (name === "favorite" || name === "order") {
    if (req.method !== "POST") return json(res, 405, {});
    if (await delayed(url)) return json(res, 500, { error: "保存できませんでした" });
    return json(res, 200, {});
  }
  if (name === "memo") {
    if (req.method === "PUT") {
      const input = await readJson(req);
      if (await delayed(url)) return json(res, 500, { error: "保存できませんでした" });
      state.memo = String(input.text ?? "");
    }
    return json(res, 200, { text: state.memo ?? "" });
  }
  if (name === "drop") return res.destroy();   // 応答せずに切る = 画面側は通信の失敗(status 0)
  if (name === "price") {
    await delayed(url);
    return json(res, 200, { price: PRICES[url.searchParams.get("area")] ?? 0 });
  }
  if (name === "poll") {
    state.polls = url.searchParams.get("reset") === "1" ? 0 : (state.polls ?? 0) + 1;
    const i = Math.min(state.polls, POLL.length - 1);
    return json(res, 200, { left: POLL[i], done: i === POLL.length - 1 });
  }
  if (name === "events") {
    res.writeHead(200, { "content-type": "text/event-stream; charset=utf-8", "cache-control": "no-store" });
    let sent = 0;
    const timer = setInterval(() => {
      const text = EVENTS[sent++];
      res.write(`data: ${JSON.stringify({ text, last: sent === EVENTS.length })}\n\n`);
      if (sent === EVENTS.length) { clearInterval(timer); res.end(); }
    }, EVENT_INTERVAL);
    res.on("close", () => clearInterval(timer));
    return;
  }
  return json(res, 404, { error: "not found" });
}

/** 受け持つパスなら応答して true */
export async function flows(context) {
  const { req, url, session } = context;
  if (url.pathname === "/api/reset" && req.method === "POST") delete session.flows;   // 応答は server.mjs
  const apiName = /^\/api\/flows\/([\w-]+)$/.exec(url.pathname)?.[1];
  const page = /^(\/noa11y)?\/flows\/srv\/([\w/]+)$/.exec(url.pathname);
  if (!apiName && !page) return false;
  const state = (session.flows ??= {});
  if (apiName) await api({ ...context, state }, apiName);
  else await pages({ ...context, state }, !!page[1], page[2]);
  return true;
}
