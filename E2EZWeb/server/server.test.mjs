import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { makeServers } from "./server.mjs";

let base, frameBase, servers;
const listen = (s) => new Promise((r) => s.listen(0, "127.0.0.1", () => r(`http://127.0.0.1:${s.address().port}`)));
before(async () => {
  servers = makeServers({ framePort: 1 });
  base = await listen(servers.app);
  frameBase = await listen(servers.frame);
});
after(() => { for (const s of Object.values(servers)) { s.close(); s.closeAllConnections(); } });

const pay = (cookie, name, root = "") => fetch(`${base}${root}/payment`, { method: "POST", redirect: "manual",
  headers: { cookie, "content-type": "application/x-www-form-urlencoded" }, body: new URLSearchParams({ name }) });
const open = async () => (await fetch(`${base}/api/session`)).headers.get("set-cookie").split(";")[0];
const payment = async (cookie) => (await (await fetch(`${base}/api/session`, { headers: { cookie } })).json()).payment;

test("別のセッションの決済は見えない", async () => {
  const a = await open(), b = await open();
  assert.equal((await pay(a, "山田")).status, 303);
  assert.equal(await payment(a), "山田");
  assert.equal(await payment(b), "none");
});

test("設定していない版の決済は、設定していない版へ戻る", async () => {
  const a = await open();
  assert.equal((await pay(a, "山田", "/noa11y")).headers.get("location"), "/noa11y/parts");
  assert.equal((await pay(a, "山田")).headers.get("location"), "/parts");
  assert.equal(await payment(a), "山田");
});

test("遅延とエラーは指定したときだけ起きる", async () => {
  assert.equal((await (await fetch(`${base}/api/rooms`)).json()).rooms.length, 20);
  assert.equal((await fetch(`${base}/api/rooms?fail=1`)).status, 500);
  const t = Date.now();
  await fetch(`${base}/api/rooms?delay=300`);
  assert.ok(Date.now() - t >= 290);
});

test("dist の外のファイルを返さない", async () => {
  for (const p of ["/..%2fpackage.json", "/..%2f..%2fCLAUDE.md", "/x.js"]) {
    assert.equal((await fetch(base + p)).status, 404, p);
  }
});

test("iframe の口はカードの頁だけを返す", async () => {
  assert.match(await (await fetch(`${frameBase}/card`)).text(), /card_number/);
  assert.match(await (await fetch(`${frameBase}/noa11y/card`)).text(), /card_number/);
  assert.equal((await fetch(`${frameBase}/`)).status, 404);
});

const get = async (path, cookie = "") => (await fetch(base + path, { headers: { cookie } })).json();
const book = (cookie, input, query = "") => fetch(`${base}/api/bookings${query}`, { method: "POST",
  headers: { cookie, "content-type": "application/json" }, body: JSON.stringify(input) });
const valid = { hotelId: 1, name: "山田", tel: "090-1234-5678", email: "a@example.com", date: "2027-01-10", guests: 2, agree: true };
const bookings = async (cookie) => (await get("/api/bookings", cookie)).bookings;

test("宿の検索は20件ずつで、条件と並べ替えが効き、何度読んでも同じ", async () => {
  const first = await get("/api/hotels");
  assert.equal(first.total, 45);
  assert.equal(first.hotels.length, 20);
  assert.equal(first.hotels[0].price, 12000);
  assert.deepEqual(await get("/api/hotels"), first);
  assert.equal((await get("/api/hotels?offset=40")).hotels.length, 5);
  assert.equal((await get("/api/hotels?q=" + encodeURIComponent("京都"))).total, 9);
  assert.equal((await get("/api/hotels?q=" + encodeURIComponent("該当なし"))).total, 0);
  assert.ok((await get("/api/hotels?guests=4&bath=1&breakfast=1")).hotels.every((h) => h.capacity >= 4 && h.bath && h.breakfast));
  const prices = (await get("/api/hotels?sort=price_asc")).hotels.map((h) => h.price);
  assert.deepEqual(prices, [...prices].sort((a, b) => a - b));
  const ratings = (await get("/api/hotels?sort=rating_desc")).hotels.map((h) => h.rating);
  assert.deepEqual(ratings, [...ratings].sort((a, b) => b - a));
  assert.equal((await fetch(`${base}/api/hotels?fail=1`)).status, 500);
});

test("宿の詳細と、無い宿", async () => {
  const hotel = await get("/api/hotels/1");
  assert.equal(hotel.photos.length, 3);
  assert.deepEqual(hotel.prices[0], ["平日", 12000]);
  assert.equal((await fetch(`${base}/api/hotels/999`)).status, 404);
});

test("予約の誤りは欄ごとに返り、保存されない", async () => {
  const a = await open();
  const response = await book(a, { hotelId: 1, tel: "12", email: "x", guests: 4 });
  assert.equal(response.status, 422);
  assert.deepEqual(Object.keys((await response.json()).errors), ["name", "tel", "email", "date", "guests", "agree"]);
  assert.equal((await book(a, valid, "?check=1")).status, 200);
  assert.equal((await book(a, valid, "?fail=1")).status, 500);
  assert.equal((await fetch(`${base}/api/bookings`, { method: "POST", headers: { cookie: a }, body: "null" })).status, 400);
  assert.deepEqual(await bookings(a), []);
});

test("予約と取消はセッションごとで、初期化は自分だけ", async () => {
  const a = await open(), b = await open();
  assert.equal((await (await book(a, valid)).json()).id, 1);
  assert.equal((await (await book(b, valid)).json()).id, 1);
  assert.equal((await (await book(a, valid)).json()).id, 2);
  const cancel = (cookie, id) => fetch(`${base}/api/bookings/${id}`, { method: "DELETE", headers: { cookie } });
  assert.equal((await cancel(a, 1)).status, 200);
  assert.equal((await cancel(a, 1)).status, 404);
  assert.deepEqual((await bookings(a)).map((x) => x.id), [2]);
  assert.equal((await fetch(`${base}/api/reset`, { method: "POST", headers: { cookie: a } })).status, 200);
  assert.deepEqual(await bookings(a), []);
  assert.equal((await bookings(b)).length, 1);
  assert.equal((await (await book(a, valid)).json()).id, 1);
});
