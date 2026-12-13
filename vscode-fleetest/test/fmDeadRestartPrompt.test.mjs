// FM が N/A になったときに1回だけ再起動を促す(src/fmDeadRestartPrompt.ts・DR-329)
import { test } from "node:test";
import assert from "node:assert/strict";
import { FmDeadRestartPrompt } from "../src/fmDeadRestartPrompt.ts";

function sample(fmTextState, fmVisionState, { machine, sources } = {}) {
  const dead = fmTextState === "dead" || fmVisionState === "dead";
  return {
    type: "hostMetrics", fmTextState, fmVisionState,
    fmDeadSources: sources ?? (dead ? ["call"] : []),
    ...(machine === undefined ? {} : { machine }),
  };
}

test("死んだときに1回だけ促し、生死を行き来しても繰り返さない", () => {
  const shown = [];
  const prompt = new FmDeadRestartPrompt((m) => shown.push(m));
  prompt.observe(sample("alive", "alive"));
  prompt.observe(sample("dead", "alive"));
  prompt.observe(sample("dead", "dead"));
  prompt.observe(sample("alive", "alive"));
  prompt.observe(sample("dead", null));
  assert.deepEqual(shown, [""]);
});

test("availability だけの死(Apple Intelligence が off 等)では促さない・再起動で戻りうる出どころが混ざれば促す", () => {
  const shown = [];
  const prompt = new FmDeadRestartPrompt((m) => shown.push(m));
  prompt.observe(sample("dead", "dead", { sources: ["availability"] }));
  assert.equal(shown.length, 0, "再起動では戻らない死で促した");
  prompt.observe(sample("dead", "dead", { sources: ["availability", "probe"] }));
  assert.deepEqual(shown, [""]);
});

test("ブレーカ・プローブの死も促す", () => {
  for (const source of ["breaker", "probe"]) {
    const shown = [];
    new FmDeadRestartPrompt((m) => shown.push(m)).observe(sample(null, "dead", { sources: [source] }));
    assert.deepEqual(shown, [""], source);
  }
});

test("機械ごとに分ける・host-metrics 以外は見ない", () => {
  const shown = [];
  const prompt = new FmDeadRestartPrompt((m) => shown.push(m));
  prompt.observe(sample("dead", null, { machine: "M1Ultra" }));
  prompt.observe(sample("dead", null));
  prompt.observe({ type: "monitorDevices", fmTextState: "dead", fmDeadSources: ["call"] });
  prompt.observe(null);
  assert.deepEqual(shown, ["M1Ultra", ""]);
});
