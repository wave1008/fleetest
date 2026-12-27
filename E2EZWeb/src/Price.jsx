import { yen } from "./api.js";

// 数字と「円」は大きさが違う(実アプリで普通の作り)
export const Price = ({ id, value }) => <span id={id} className="price"><span className="num">{yen(value)}</span><span className="yen">円</span></span>;
