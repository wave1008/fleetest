import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { makeServers } from "./server.mjs";

let base, servers;
before(async () => {
  servers = makeServers({ framePort: 1 });
  base = await new Promise((r) => servers.app.listen(0, "127.0.0.1", () => r(`http://127.0.0.1:${servers.app.address().port}`)));
});
after(() => { for (const s of Object.values(servers)) { s.close(); s.closeAllConnections(); } });

const open = async () => (await fetch(`${base}/api/session`)).headers.get("set-cookie").split(";")[0];
const call = (cookie, path, value, method = value === undefined ? "GET" : "POST") => fetch(base + path, { method, redirect: "manual",
  headers: { cookie, "content-type": "application/json" }, body: value === undefined ? undefined : JSON.stringify(value) });
const post = (cookie, path, fields) => fetch(base + path, { method: "POST", redirect: "manual",
  headers: { cookie, "content-type": "application/x-www-form-urlencoded" }, body: new URLSearchParams(fields) });
const signIn = async (cookie) => {
  assert.equal((await call(cookie, "/api/flows/login", { id: "guest", password: "onsen123" })).status, 200);
  assert.equal((await call(cookie, "/api/flows/code", { code: "135790" })).status, 200);
};

test("ログインは確認コードまで済むと通り、期限切れは次の操作で 401", async () => {
  const a = await open(), b = await open();
  assert.equal((await call(a, "/api/flows/me")).status, 401);
  assert.equal((await call(a, "/api/flows/code", { code: "135790" })).status, 409);
  assert.equal((await call(a, "/api/flows/login", { id: "guest", password: "x" })).status, 401);
  await signIn(a);
  assert.equal((await call(a, "/api/flows/me")).status, 200);
  assert.equal((await call(b, "/api/flows/me")).status, 401);
  await call(a, "/api/flows/expire", {});
  assert.equal((await call(a, "/api/flows/me")).status, 200);
  assert.equal((await call(a, "/api/flows/points")).status, 401);
  assert.equal((await call(a, "/api/flows/me")).status, 401);
});

test("メモはセッションごとに残り、/api/reset で消える", async () => {
  const a = await open();
  await call(a, "/api/flows/memo", { text: "浴衣" }, "PUT");
  assert.equal((await (await call(a, "/api/flows/memo")).json()).text, "浴衣");
  await call(a, "/api/reset", {});
  assert.equal((await (await call(a, "/api/flows/memo")).json()).text, "");
});

test("定期更新は決まった順に減って止まる", async () => {
  const a = await open(), seen = [];
  let r = await (await call(a, "/api/flows/poll?reset=1")).json();
  seen.push(r.left);
  while (!r.done) { r = await (await call(a, "/api/flows/poll")).json(); seen.push(r.left); }
  assert.deepEqual(seen, [8, 7, 5, 4, 3]);
});

test("接続を切る口は応答を返さない", async () => {
  await assert.rejects(fetch(`${base}/api/flows/drop`));
});

test("失敗は指定したときだけ", async () => {
  const a = await open();
  assert.equal((await call(a, "/api/flows/favorite", {})).status, 200);
  assert.equal((await call(a, "/api/flows/favorite?fail=1", {})).status, 500);
});

test("サーバーの移動: 302 を2回・303・直接の結果・2つの版", async () => {
  const a = await open();
  for (const root of ["", "/noa11y"]) {
    const first = await call(a, `${root}/flows/srv/redirect`);
    assert.equal(first.status, 302);
    const second = await call(a, first.headers.get("location"));
    assert.equal(second.status, 302);
    assert.match(await (await call(a, second.headers.get("location"))).text(), /flow=arrived:redirect/);
    const sent = await post(a, `${root}/flows/srv/form/redirect`, { name: "<山田>" });
    assert.equal(sent.status, 303);
    assert.equal(sent.headers.get("location"), `${root}/flows/srv/form/result`);
    assert.match(await (await call(a, sent.headers.get("location"))).text(), /&#60;山田&#62; 様/);
    assert.match(await (await post(a, `${root}/flows/srv/form/direct`, { name: "佐藤" })).text(), /flow=sent:direct/);
  }
  assert.match(await (await call(a, "/noa11y/flows/srv/search?q=%E6%9C%89%E9%A6%AC")).text(), /flow=found:1/);
  assert.doesNotMatch(await (await call(a, "/noa11y/flows/srv/form")).text(), /<label|<button|<h1/);
});

test("ダウンロードは添付で返す", async () => {
  const r = await fetch(`${base}/flows/srv/receipt`);
  assert.match(r.headers.get("content-disposition"), /attachment/);
});
