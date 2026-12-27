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
