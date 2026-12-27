import * as a11y from "./a11y.jsx";
import * as plain from "./plain.jsx";

// アクセシビリティの設定の有無。同じ画面・文言・id・操作の結果で、マークアップだけが違う(切り替えは URL の先頭。変わるときは必ず読み込み直す)
export const PLAIN = /^\/noa11y(\/|$)/.test(window.location.pathname);
export const ROOT = PLAIN ? "/noa11y" : "";
/** a11y.jsx と plain.jsx は同じ名前・同じ引数の部品を持つ(片方だけ変えない) */
export const UI = PLAIN ? plain : a11y;
