// E2EZ の Web サーバー。Node の標準モジュールだけで動かす(コンテナは実行中に外へ出られない = npm install できない)。
// 口は2つ: PORT = アプリ本体 / FRAME_PORT = 決済の iframe(ポートが違う = 別オリジン)。
// 状態はセッションの Cookie ごとにメモリに持つ(複数の台が1つのサーバーを同時に使うので、全体で共有する状態を置かない)。
import { createServer } from "node:http";
import { randomUUID } from "node:crypto";
import { existsSync, realpathSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { extname, join, normalize, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { HOTELS, bookingErrors, detailOf, searchHotels } from "./hotels.mjs";
import { flows } from "./flows.mjs";

// DIST は確かめ用の別ビルドを配るとき(scripts/read-dom.sh)だけ渡す
const DIST = process.env.DIST ?? join(fileURLToPath(new URL(".", import.meta.url)), "..", "dist");
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8",
                ".css": "text/css; charset=utf-8", ".svg": "image/svg+xml" };
// 遅延の上限(ms)。DSL の既定の待ち5秒を超える形も作れるようにする
const MAX_DELAY = 15000;

/** アクセシビリティを設定していない版のパスの先頭(同期相手: src/ui.js の ROOT) */
const PLAIN = "/noa11y";

const html = (body, plain = false) => `<!doctype html><html${plain ? "" : ' lang="ja"'}><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>E2EZ 決済</title>
<style>${plain ? "html{font-size:17px}" : "@supports (font:-apple-system-body){html{font:-apple-system-body}}"}
body{font-family:-apple-system,system-ui,sans-serif;font-size:1rem;margin:0;padding:16px}
label{display:block}button,input{font-size:1rem;min-height:44px;padding:8px;box-sizing:border-box}input{width:90%}.btn{display:inline-block;border:1px solid #555;border-radius:6px;padding:8px;min-height:44px;background:#eee}</style></head><body>${body}</body></html>`;

function send(res, status, type, body, headers = {}) {
  res.writeHead(status, { "content-type": type, "cache-control": "no-store", ...headers });
  res.end(body);
}
const json = (res, status, value) => send(res, status, "application/json; charset=utf-8", JSON.stringify(value));

async function readForm(req) {
  let text = "";
  for await (const chunk of req) {
    text += chunk;
    if (text.length > 100_000) throw new Error("too large");
  }
  return new URLSearchParams(text);
}

async function readJson(req) {
  let text = "";
  for await (const chunk of req) {
    text += chunk;
    if (text.length > 100_000) throw new Error("too large");
  }
  const value = JSON.parse(text);
  if (!value || typeof value !== "object") throw new Error("not an object");
  return value;
}

// 遅延とエラーはシナリオが指定したときだけ起こす(乱数にしない)
async function delayed(url) {
  const delay = Math.min(Math.max(Number(url.searchParams.get("delay")) || 0, 0), MAX_DELAY);
  if (delay) await new Promise((r) => setTimeout(r, delay));
  return url.searchParams.get("fail") === "1";
}

const freshState = () => ({ payment: "none", bookings: [], lastBooking: 0 });

export function makeServers({ framePort }) {
  const sessions = new Map();

  function sessionOf(req, res) {
    const id = /(?:^|;\s*)sid=([\w-]+)/.exec(req.headers.cookie ?? "")?.[1];
    if (id && sessions.has(id)) return sessions.get(id);
    // Max-Age を付ける: 無いと、アプリの再起動で iOS は消え Android は残る
    const fresh = randomUUID();
    const state = freshState();
    sessions.set(fresh, state);
    res.setHeader("set-cookie", `sid=${fresh}; Path=/; Max-Age=86400; HttpOnly; SameSite=Lax`);
    return state;
  }

  async function serveFile(res, pathname) {
    const file = normalize(join(DIST, decodeURIComponent(pathname)));
    if (file !== DIST + sep && !file.startsWith(DIST + sep)) return send(res, 404, "text/plain", "not found");
    if (extname(file)) {
      try {
        return send(res, 200, TYPES[extname(file)] ?? "application/octet-stream", await readFile(file));
      } catch { return send(res, 404, "text/plain", "not found"); }
    }
    // 拡張子の無いパスは SPA の画面
    return send(res, 200, TYPES[".html"], await readFile(join(DIST, "index.html")));
  }

  async function app(req, res) {
    const url = new URL(req.url, "http://app");
    if (url.pathname === "/health") return json(res, 200, { status: "ok" });
    if (url.pathname === "/api/config") return json(res, 200, { framePort });
    if (url.pathname === "/api/rooms") {
      if (await delayed(url)) return json(res, 500, { error: "空室を取得できませんでした" });
      return json(res, 200, { rooms: Array.from({ length: 20 }, (_, i) => ({ id: i + 1, name: `部屋 ${String(i + 1).padStart(2, "0")}` })) });
    }
    if (url.pathname === "/api/hotels") {
      if (await delayed(url)) return json(res, 500, { error: "宿を取得できませんでした" });
      return json(res, 200, searchHotels(url.searchParams));
    }
    const hotelId = /^\/api\/hotels\/(\d+)$/.exec(url.pathname)?.[1];
    if (hotelId) {
      if (await delayed(url)) return json(res, 500, { error: "宿を取得できませんでした" });
      const hotel = HOTELS.find((h) => h.id === Number(hotelId));
      return hotel ? json(res, 200, detailOf(hotel)) : json(res, 404, { error: "宿が見つかりません" });
    }
    const session = sessionOf(req, res);
    if (await flows({ req, res, url, session, send, json, readJson, readForm, delayed })) return;
    if (url.pathname === "/api/session") return json(res, 200, { payment: session.payment });
    if (url.pathname === "/api/reset" && req.method === "POST") {
      Object.assign(session, freshState());   // 呼んだセッションだけ(並列の端末の状態は残る)
      return json(res, 200, { status: "ok" });
    }
    if (url.pathname === "/api/bookings" && req.method === "GET") {
      if (await delayed(url)) return json(res, 500, { error: "予約の一覧を取得できませんでした" });
      return json(res, 200, { bookings: session.bookings });
    }
    if (url.pathname === "/api/bookings" && req.method === "POST") {
      const input = await readJson(req);
      const errors = bookingErrors(input);
      const check = url.searchParams.get("check") === "1";   // 検査だけ(保存しない・遅延と失敗を起こさない)
      if (!check && await delayed(url)) return json(res, 500, { error: "予約を送れませんでした" });
      if (Object.keys(errors).length) return json(res, 422, { errors });
      if (check) return json(res, 200, { errors });
      const hotel = HOTELS.find((h) => h.id === Number(input.hotelId));
      const booking = { id: ++session.lastBooking, hotelId: hotel.id, hotel: hotel.name, name: String(input.name).trim(),
                        date: String(input.date), guests: Number(input.guests) };
      session.bookings.push(booking);
      return json(res, 201, booking);
    }
    const bookingId = /^\/api\/bookings\/(\d+)$/.exec(url.pathname)?.[1];
    if (bookingId && req.method === "DELETE") {
      if (await delayed(url)) return json(res, 500, { error: "予約を取り消せませんでした" });
      const index = session.bookings.findIndex((b) => b.id === Number(bookingId));
      if (index < 0) return json(res, 404, { error: "予約がありません" });
      session.bookings.splice(index, 1);
      return json(res, 200, { status: "ok" });
    }
    if (url.pathname === `${PLAIN}/payment` && req.method === "GET") {
      return send(res, 200, TYPES[".html"], html(`<div id="page_title">決済</div><form method="post" action="${PLAIN}/payment">
<p><input id="pay_name" name="name" placeholder="カード名義"></p>
<p><span id="pay_submit" class="btn" onclick="document.forms[0].submit()">支払う</span></p></form><p><span id="pay_cancel" onclick="location.assign('${PLAIN}/parts')">決済をやめる</span></p>`, true));
    }
    if (url.pathname === "/payment" && req.method === "GET") {
      return send(res, 200, TYPES[".html"], html(`<main><h1 id="page_title">決済</h1><form method="post" action="/payment">
<p><label for="pay_name">カード名義</label><input id="pay_name" name="name" autocomplete="cc-name"></p>
<p><button id="pay_submit" class="btn">支払う</button></p></form><p><a id="pay_cancel" href="/parts">決済をやめる</a></p></main>`));
    }
    if (["/payment", `${PLAIN}/payment`].includes(url.pathname) && req.method === "POST") {
      session.payment = (await readForm(req)).get("name") || "空";
      return send(res, 303, "text/plain", "", { location: url.pathname.replace("payment", "parts") });
    }
    return serveFile(res, url.pathname);
  }

  function frame(req, res) {
    const confirmCard = `onclick="parent.postMessage({card:document.getElementById('card_number').value},'*')"`;
    const { pathname } = new URL(req.url, "http://frame");
    if (pathname === `${PLAIN}/card`) return send(res, 200, TYPES[".html"], html(`<input id="card_number" placeholder="カード番号"> <span id="card_ok" class="btn" ${confirmCard}>カードを確定</span>`, true));
    if (pathname !== "/card") return send(res, 404, "text/plain", "not found");
    return send(res, 200, TYPES[".html"], html(`<main><label for="card_number">カード番号</label><input id="card_number" inputmode="numeric" autocomplete="cc-number">
<button id="card_ok" class="btn" ${confirmCard}>カードを確定</button></main>`));
  }

  const guard = (handler) => async (req, res) => {
    try { await handler(req, res); } catch { if (!res.headersSent) send(res, 400, "text/plain", "bad request"); else res.end(); }
  };
  return { app: createServer(guard(app)), frame: createServer(guard(frame)) };
}

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  if (!existsSync(join(DIST, "index.html"))) {
    console.error("❌ dist がありません(npm run build)");
    process.exit(1);
  }
  const host = process.env.HOST ?? "127.0.0.1";
  const port = Number(process.env.PORT ?? 18090), framePort = Number(process.env.FRAME_PORT ?? 18091);
  const servers = makeServers({ framePort });
  await Promise.all([[servers.app, port], [servers.frame, framePort]].map(([s, p]) => new Promise((ok) => {
    s.on("error", (e) => { console.error(`❌ ${e.message}`); process.exit(1); });
    s.listen(p, host, ok);
  })));
  for (const s of ["SIGTERM", "SIGINT"]) process.on(s, () => process.exit(0));
  console.log(`E2EZ web: http://${host}:${port} (frame ${framePort})`);
}
