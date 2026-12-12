// 1台表示の絵の上のカーソル(円形の薄い影 = 指先の大きさの目安)。**絵の表示の大きさに比例させる** —— 固定の px だと、
// 拡大表示を縮めたり広げたりしたときに、デバイスの画面に対する指先の大きさが変わって見える。
// style.css の --touch-cursor は1回目の測定までの既定(同じ形・28px)。gridLiveControls.js が絵の上のポインタの移動ごとに呼ぶ。
// **何も import しない**(純粋な関数と、拡大表示の要素へ CSS 変数を書くだけ)。

// 円の直径 = 絵の短い辺 × この比[無次元]。根拠: 幅 390pt の iPhone で約 39pt = 指で押せる大きさの目安(44pt)に近い。
// タブレットの絵では指先より大きく出る(デバイスの pt 幅を表示の側は知らないので、画面に対する比で決める)
export const TOUCH_CURSOR_FRACTION = 0.1;
// 直径の下限[px]。これより小さいと円が見えない(拡大表示をごく小さくしたとき)
export const TOUCH_CURSOR_MIN_PX = 12;
// 直径の上限[px]。Chromium はカーソルの画像が 128px を超えると使わず、代わりの crosshair に落ちる
export const TOUCH_CURSOR_MAX_PX = 128;

/** 表示の幅・高さ[px]から円の直径[px](整数)。測れない(0 以下)ときは null */
export function touchCursorDiameter(width, height) {
  if (!(width > 0) || !(height > 0)) { return null; }
  const raw = Math.round(Math.min(width, height) * TOUCH_CURSOR_FRACTION);
  return Math.min(Math.max(raw, TOUCH_CURSOR_MIN_PX), TOUCH_CURSOR_MAX_PX);
}

/** 直径[px]の円のカーソル(CSS の cursor の値)。ホットスポット = 円の中心 = タップ座標。縁取りは暗い画面でも見えるため */
export function touchCursorValue(diameter) {
  const c = diameter / 2;
  const r = c - 1.5;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${diameter}" height="${diameter}">`
    + '<defs><radialGradient id="g"><stop offset="55%" stop-color="#000" stop-opacity="0.30"/>'
    + '<stop offset="100%" stop-color="#000" stop-opacity="0"/></radialGradient></defs>'
    + `<circle cx="${c}" cy="${c}" r="${r}" fill="url(#g)" stroke="#fff" stroke-opacity="0.35" stroke-width="1"/></svg>`;
  return `url("data:image/svg+xml,${encodeURIComponent(svg)}") ${Math.floor(c)} ${Math.floor(c)}, crosshair`;
}

/** previewEl(拡大表示)の --touch-cursor を絵 media の今の表示の大きさに合わせる。**直径が変わったときだけ書く** */
export function syncTouchCursor(previewEl, media) {
  if (!previewEl || !media) { return; }
  const rect = media.getBoundingClientRect();
  const diameter = touchCursorDiameter(rect.width, rect.height);
  if (diameter === null || previewEl.dataset.touchCursorPx === String(diameter)) { return; }
  previewEl.dataset.touchCursorPx = String(diameter);
  previewEl.style.setProperty('--touch-cursor', touchCursorValue(diameter));
}
