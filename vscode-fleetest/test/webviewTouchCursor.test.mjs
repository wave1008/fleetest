// 1台表示の絵の上の円形カーソル(touchCursor.js)。契約: 円の直径は絵の表示の短い辺に比例し(下限・上限あり)、
// 拡大表示の要素の --touch-cursor へ、直径が変わったときだけ書く。

import assert from "node:assert/strict";
import { test } from "node:test";
import {
  TOUCH_CURSOR_FRACTION, TOUCH_CURSOR_MAX_PX, TOUCH_CURSOR_MIN_PX,
  syncTouchCursor, touchCursorDiameter, touchCursorValue,
} from "../src/webview/monitor/touchCursor.js";

test("既定の比・下限・上限はリテラルで固定する", () => {
  assert.equal(TOUCH_CURSOR_FRACTION, 0.1);
  assert.equal(TOUCH_CURSOR_MIN_PX, 12);
  assert.equal(TOUCH_CURSOR_MAX_PX, 128);
});

test("直径は絵の短い辺に比例する(縦長・横長とも短い辺)", () => {
  assert.equal(touchCursorDiameter(300, 650), 30);
  assert.equal(touchCursorDiameter(600, 1300), 60);
  assert.equal(touchCursorDiameter(650, 300), 30);
});

test("直径は下限と上限で止まり、測れない大きさは null", () => {
  assert.equal(touchCursorDiameter(50, 100), TOUCH_CURSOR_MIN_PX);
  assert.equal(touchCursorDiameter(2000, 4000), TOUCH_CURSOR_MAX_PX);
  assert.equal(touchCursorDiameter(0, 600), null);
  assert.equal(touchCursorDiameter(300, Number.NaN), null);
});

test("カーソルの値: 直径の大きさの SVG・ホットスポットは円の中心・代わりは crosshair", () => {
  const value = touchCursorValue(40);
  const svg = decodeURIComponent(value.match(/data:image\/svg\+xml,([^"]+)"/)[1]);
  assert.match(svg, /width="40" height="40"/);
  assert.match(svg, /cx="20" cy="20"/);
  assert.ok(value.endsWith(") 20 20, crosshair"), value);
});

function fakeElements(width, height) {
  const writes = [];
  const previewEl = {
    dataset: {},
    style: { setProperty: (name, value) => writes.push([name, value]) },
  };
  const media = { getBoundingClientRect: () => ({ width, height }) };
  return { previewEl, media, writes, resize(w, h) { width = w; height = h; } };
}

test("拡大表示の --touch-cursor を絵の大きさで書き、同じ大きさなら書き直さない", () => {
  let width = 300;
  const writes = [];
  const previewEl = { dataset: {}, style: { setProperty: (name, value) => writes.push([name, value]) } };
  const media = { getBoundingClientRect: () => ({ width, height: 650 }) };
  syncTouchCursor(previewEl, media);
  syncTouchCursor(previewEl, media);
  assert.equal(writes.length, 1);
  assert.deepEqual(writes[0], ["--touch-cursor", touchCursorValue(30)]);
  width = 500;
  syncTouchCursor(previewEl, media);
  assert.equal(writes.length, 2);
  assert.deepEqual(writes[1], ["--touch-cursor", touchCursorValue(50)]);
});

test("測れない(0×0)絵では書かない", () => {
  const { previewEl, media, writes } = fakeElements(0, 0);
  syncTouchCursor(previewEl, media);
  assert.equal(writes.length, 0);
});
