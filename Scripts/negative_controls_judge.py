#!/usr/bin/env python3
# 陽性対照の判定(Scripts/e2e-negative.sh が呼ぶ)。期待値は Scripts/negative-controls.json。
# 判定は3値 —— ok / fail / unverified。**unverified を ok に畳まない**(FM が死んでいる・既知の見逃し =
# 何を確かめていないかを一覧で出す)。純粋関数 judge_scenario は vscode-fleetest/test/negativeControls.test.mjs が叩く。
#
# 使い方: negative_controls_judge.py <table.json> <plan.tsv> [<summary.json>]
#   plan.tsv の1行 = "<controls の添字>\t<run ディレクトリ>[\t<run ディレクトリ>...]"(空なら実行されていない)。
#   まとめて回した run は複数の対照が同じディレクトリを持つので、各対照は自分のクラスのシナリオだけを読む。
#   split の対照は1つの添字に複数のディレクトリ(シナリオごとの run)が並ぶ
import glob
import json
import os
import sys


def _failed_step(result):
    steps = result.get("failedSteps") or []
    return steps[0] if steps else {}


def _notes(result):
    return {n for st in (result.get("timeline") or []) for n in (st.get("notes") or [])}


def _note_texts(result):
    """ステップの文の注記(`note`)。機械可読の欄(`notes`)を持たない注記(逆走査で拾った 等)を見る"""
    return [st.get("note") for st in (result.get("timeline") or []) if st.get("note")]


def _note_text_shortfalls(spec, result):
    texts = _note_texts(result)
    return [f"注記の文に「{s}」が無い(この経路を通っていない): {[t[:120] for t in texts]}"
            for s in spec.get("noteTextContains", []) if not any(s in t for t in texts)]


def fm_gave_no_verdict(result):
    """その run で FM が判定を返さなかった事実(注記か失敗文言)。FM の生死の推測はしない"""
    detail = _failed_step(result).get("detail") or ""
    return "visibility-guard-skipped" in _notes(result) or "FM gave no verdict" in detail


def judge_scenario(spec, result):
    """(verdict, reasons) を返す。verdict は "ok" / "fail" / "unverified"。result が None = 結果が無い"""
    if result is None:
        return "fail", ["結果が無い(実行されていない・またはビルドに失敗した)"]
    passed = bool(result.get("passed"))

    if spec["expect"] == "green":
        if passed:
            # FM の経路の緑は、FM が判定を返さなかった回なら確かめていない(赤の requiresFM と同じく未検証。❌ に畳まない)
            if spec.get("requiresFM") and fm_gave_no_verdict(result):
                return "unverified", ["FM が判定を返さなかった(この機械の FM が使えない)。FM の経路は未検証"]
            # 緑でも、守っている経路を通った印(注記)が無ければその経路を確かめていない
            missing = [n for n in spec.get("notesContains", []) if n not in _notes(result)]
            # 別の救済(自己修復など)で緑になった回は、守っている経路で通ったとは言えない
            rescued = [n for n in spec.get("notesAbsent", []) if n in _notes(result)]
            problems = [f"緑だが注記 {n} が無い(この経路を通っていない): {sorted(_notes(result))}" for n in missing]
            problems += [f"緑だが注記 {n} が付いた(別の救済で通った): {sorted(_notes(result))}" for n in rescued]
            problems += _note_text_shortfalls(spec, result)
            # FM を呼んだ回数(画面外の幾何など FM より前の段で緑になった回を見分ける)
            problems += _fm_call_shortfalls(spec, result)
            return ("fail", problems) if problems else ("ok", [])
        fs = _failed_step(result)
        return "fail", [f"緑のはずが赤: {fs.get('description')} — {(fs.get('detail') or '')[:200]}"]

    if passed:
        return "fail", ["赤のはずが緑(守っている経路が発火していない)"]

    fs = _failed_step(result)
    detail = fs.get("detail") or ""
    problems = []
    if "command" in spec and fs.get("command") != spec["command"]:
        problems.append(f"落ちたコマンドが {spec['command']} でない: {fs.get('command')}({fs.get('description')})")
    if "failureKind" in spec and fs.get("failureKind") != spec["failureKind"]:
        problems.append(f"failureKind が {spec['failureKind']} でない: {fs.get('failureKind')}")
    for s in spec.get("detailContains", []):
        if s not in detail:
            problems.append(f"失敗文言に「{s}」が無い: {detail[:200]}")
    # 打ち切り(watchdog)の赤は失敗ステップを持たない。事実は timedOut と errorLogs の ⏱ 行にある
    if "timedOut" in spec and bool(result.get("timedOut")) != spec["timedOut"]:
        problems.append(f"timedOut が {spec['timedOut']} でない: {result.get('timedOut')}")
    logs = "\n".join(result.get("errorLogs") or [])
    for s in spec.get("errorLogsContains", []):
        if s not in logs:
            problems.append(f"errorLogs に「{s}」が無い: {logs[:300]}")
    notes = _notes(result)
    for n in spec.get("notesContains", []):
        if n not in notes:
            problems.append(f"注記 {n} が無い: {sorted(notes)}")
    problems += _note_text_shortfalls(spec, result)

    crash = result.get("appCrash")
    if spec.get("knownGap"):
        if crash:
            return "fail", [f"既知の見逃しのはずが記録された({crash.get('evidence')})。直ったなら表の knownGap を外す"]
        if problems:
            return "fail", problems
        return "unverified", [f"既知の見逃し: {spec['knownGap']}"]
    want = spec.get("appCrash")
    if want == "any" and not crash:
        problems.append("appCrash が無い(クラッシュを記録していない)")
    elif want and want != "any" and (crash or {}).get("evidence") != want:
        problems.append(f"appCrash.evidence が {want} でない: {crash}")

    if spec.get("requiresFM") and fm_gave_no_verdict(result):
        # 赤ではあるが FM 以外の段(OCR)で落ちている = FM の経路を通したことにならない
        return "unverified", ["FM が判定を返さなかった(この機械の FM が使えない)。FM の経路は未検証"]
    for s in spec.get("detailNotContains", []):
        if s in detail:
            problems.append(f"失敗文言に「{s}」がある(狙いと別の段で落ちている): {detail[:200]}")
    problems += _fm_call_shortfalls(spec, result)

    return ("fail", problems) if problems else ("ok", [])


def _fm_call_shortfalls(spec, result):
    by_kind = ((result.get("fm") or {}).get("byKind") or {})
    out = []
    for kind, at_least in (spec.get("fmCallsAtLeast") or {}).items():
        calls = (by_kind.get(kind) or {}).get("calls", 0)
        if calls < at_least:
            out.append(f"fm.byKind.{kind}.calls が {at_least} 未満: {calls}")
    return out


def class_matches(scenario_id, cls):
    return scenario_id == cls or scenario_id.startswith(cls + ".") or scenario_id.startswith(cls + "@")


def load_results(run_dirs, cls):
    """run_dirs(複数可)の scenarios/*.json のうち自分のクラスのものだけ"""
    out = {}
    for run_dir in run_dirs:
        for f in glob.glob(os.path.join(glob.escape(run_dir), "scenarios", "*.json")):
            d = json.load(open(f))
            if class_matches(d.get("scenarioID", ""), cls):
                out[d.get("scenarioID", "")] = d
    return out


def main():
    table = json.load(open(sys.argv[1]))
    controls = table["controls"]
    summary_path = sys.argv[3] if len(sys.argv) > 3 else None
    counts = {"ok": 0, "fail": 0, "unverified": 0}
    fm_verified = None  # requiresFM の対照が ok になったら True(FM の経路を実際に通った)
    passed = []  # 全シナリオが ok の対照の添字(verification_watch.py が ✅ として記録する。⚠️ を含む対照は記録しない)
    marks = {"ok": "✅", "fail": "❌", "unverified": "⚠️"}

    for line in open(sys.argv[2]):
        if not line.strip():
            continue
        idx, _, run = line.rstrip("\n").partition("\t")
        c = controls[int(idx)]
        results = load_results([r for r in run.strip().split("\t") if r], c["class"])
        print(f"\n{c['project']} / {c['profile']} / {c['file']}")
        all_ok = True
        for sid, spec in c["scenarios"].items():
            verdict, reasons = judge_scenario(spec, results.get(f"{c['class']}.{sid}"))
            counts[verdict] += 1
            all_ok = all_ok and verdict == "ok"
            if spec.get("requiresFM"):
                fm_verified = (verdict == "ok") if fm_verified is None else (fm_verified and verdict == "ok")
            print(f"  {marks[verdict]} {sid}({spec['expect']})")
            for r in reasons:
                print(f"      {r}")
        if all_ok:
            passed.append(int(idx))

    print(f"\n陽性対照: ✅ {counts['ok']} / ❌ {counts['fail']} / ⚠️ 未検証 {counts['unverified']}")
    if summary_path:
        json.dump({"counts": counts, "fmVerified": fm_verified, "passed": passed}, open(summary_path, "w"))
    sys.exit(1 if counts["fail"] else 0)


if __name__ == "__main__":
    main()
