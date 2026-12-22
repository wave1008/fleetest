// jsdom の canvas の 2D コンテキストの代役。spec に無いメソッドは何もしない関数で受ける
// (描画側が使うメソッドが増えるたびに、描画を見ないテストまで落ちるのを防ぐ)。描いた中身を見るテストは spec で上書きする
export function canvasContextStub(spec = {}) {
  const defaults = { measureText: (text) => ({ width: 8 * String(text).length }) };
  return new Proxy(spec, {
    get: (target, key) => (key in target ? target[key] : defaults[key] ?? (() => {})),
  });
}
