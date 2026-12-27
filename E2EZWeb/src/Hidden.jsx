import { useState } from "react";
import { UI } from "./ui.js";

// 隠し方の一覧。同期相手: scripts/probe-dom.swift の期待値(plain と low-contrast だけが人に見える)
const WAYS = ["plain", "display-none", "visibility-hidden", "opacity-zero", "parent-opacity-zero", "offscreen-left",
  "height-zero", "clip-path", "scale-zero", "details-closed", "covered", "low-contrast"];

export function Hidden() {
  const [last, setLast] = useState("none");
  return (
    <>
      <UI.Title>隠し方</UI.Title>
      <UI.Status id="txt_last">{`last=${last}`}</UI.Status>
      {WAYS.map((key) => {
        const item = <UI.Button id={`btn_${key}`} onClick={() => setLast(key)}>{`対象 ${key}`}</UI.Button>;
        return (
          <div key={key} className={`way way-${key}`}>
            {key === "details-closed" ? <details><summary>たたみ</summary>{item}</details> : <div className="target">{item}</div>}
            {key === "covered" && <div className="cover">覆い</div>}
          </div>
        );
      })}
    </>
  );
}
