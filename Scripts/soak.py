#!/usr/bin/env python3
# 低頻度の台帳項目(docs/open-issues-waiting.md「低頻度」)の再現シナリオを回し続けて、赤の出た回の材料を貯める(docs/verification/operations.md「低頻度の項目の反復」)。
# 対象の表は Scripts/soak-targets.json(OI の ID → project / profile / scenario / watch)。
# 1周 = 各対象を `fleetest run --project … --profile … --scenario …` で1回。終了コードを見て、run の結果 JSON
# (TestProjects/<project>/results/runs/、docs/results-json.md)から失敗ステップの事実を拾い、<out>/ledger.ndjson へ1行ずつ足す。
# 周ごとに <out>/summary.md を書き直す(対象ごとの回数・赤の署名ごとの件数・台帳の watch)。ツールは赤の原因を言わない —— 事実だけ貯める。
#
# 使い方:
#   Scripts/soak.py --dry-run                                  # 機械ごとに撃つコマンドだけ出す(デバイスを使わない)
#   Scripts/soak.py --check                                    # 対象表の project / profile / シナリオの実在だけ確かめる
#   Scripts/soak.py --targets OI-315,OI-325 --rounds 20        # 全機械(既定 = all)で 20 周ずつ
#   Scripts/soak.py --runner local --hours 8                   # 手元の Mac だけ
#   Scripts/soak.py --runner M1Max,M4Max --hours 8             # 名指しの機械だけ(local も並べられる)
# --runner = local / 登録簿(fleetest remote machines)の機械名 / all(= 手元 + enabled なホスト)のカンマ区切り。既定は all。
# 機械ごとに1本の周回のループを並行に回す(1台で同時に走る run は1本 = dispatch.lock なので、機械の中は順)。
#   --rounds / --hours は機械ごとに効く。ledger.ndjson の追記と summary.md の書き直しはロックで直列・行の `runner` が機械。
#   各機械のループは対象の表を自分の番号ぶんずらして始める(同時に同じ対象を撃たない)。
#   同じ (project, profile, クラス) の対象は同時に1機械だけ回す(下の KEY_LOCKS)。
# 長時間は成果物で待つ(CLAUDE.md「長時間ジョブ」。プロセスの生死で待たない):
#   out=~/github/wave1008/_work/soak-$(date +%Y%m%d-%H%M%S); mkdir -p $out
#   nohup bash -c "Scripts/soak.py --hours 8 --out $out > $out/log 2>&1; echo exit=\$? > $out/log.done" &
#   起動を報告する前に $out/log の実在を確かめる。終わると $out/done(reason と終了コード)が書かれる。
# 前提: SUT のアプリは各 SUT の scripts/build-ios.sh / build-android.sh で手元と対象の機械の両方にビルド済み・
#   リモートは開始前に各リモートへ align.sh を1回撃ち、そのあと食い違いを `fleetest remote status` で確かめる
#   (失敗・食い違いが1つでもあれば全体を始めない = 手元だけで続けない)。--dry-run は align せず、食い違いの確認だけする(ssh を使う)。
# 中断: SIGINT / SIGTERM は走っている全機械の fleetest run へ SIGINT を1回だけ伝え、周を終えずに summary を書いて終わる(130)。
#   子は別のプロセスグループで起こす。`nohup … &` は bash が SIGINT を無視に設定して Python へ継がせるので自前で受ける(regress.py と同じ)。
# 終了コード: 0 = 回し切った(赤があっても 0。赤は ledger と summary の中身)/ 1 = 準備の失敗 / 2 = 引数 / 130 = 中断。
import argparse, glob, json, os, re, shlex, signal, subprocess, sys, threading, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__))))
import remote_fleet  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGETS_FILE = os.path.join(ROOT, "Scripts", "soak-targets.json")
FLEETEST = remote_fleet.FLEETEST
# 秒。1回の fleetest run の上限。尽きたら SIGINT → KILL_GRACE 秒後に SIGKILL して「timeout」として台帳へ書く
# (根拠: 1シナリオの run は供給込みで通常 1〜5 分。ディスパッチの待機列 --wait-lock の上限は別に持つ)
RUN_TIMEOUT = 2700
# 秒。SIGINT の後に子が後始末(ブリッジの返却・結果の書き出し・リモートのロックの解放)を終えるのを待つ上限。尽きたら SIGKILL
# (根拠: 中断の後始末は通常 10 秒台。リモートの ssh 越しの片付けの遅れを見込んだ余裕)
KILL_GRACE = 60
# 秒。--wait-lock の既定。1マシン1 run の不変条件(DR-97)で他人の run を待つ上限。尽きたら run は断られ「no-record」になる
WAIT_LOCK = 1800
DETAIL_LIMIT = 400   # 文字。失敗ステップの detail を台帳へ写す上限(全文は結果 JSON にある)

_interrupted = False
_children = {}   # 機械 -> 走っている fleetest run(Popen)
_children_lock = threading.Lock()
_ledger_lock = threading.Lock()   # ledger.ndjson の追記・Stats の更新・summary.md の書き直し
_key_locks = {}   # (project, profile, クラス) -> Lock。同じ対象を2機械が同時に回さない
_key_locks_guard = threading.Lock()


def _on_signal(signum, _frame):
    global _interrupted
    already = _interrupted
    _interrupted = True
    if already:
        return   # 子へ送るのは1回だけ(二重の SIGINT は後始末を飛ばす)
    with _children_lock:
        for child in _children.values():
            if child.poll() is None:
                child.send_signal(signal.SIGINT)


def load_targets(selected):
    with open(TARGETS_FILE, encoding="utf-8") as f:
        table = {k: v for k, v in json.load(f).items() if not k.startswith("_")}
    if selected:
        unknown = [k for k in selected if k not in table]
        if unknown:
            sys.exit(f"❌ soak-targets.json に無い対象: {unknown}(有る対象: {', '.join(table)})")
        table = {k: table[k] for k in selected}
    return table


def scenarios_of(target):
    s = target["scenario"]
    return [s] if isinstance(s, str) else list(s)


def check_target(oid, target):
    """対象の実在(project・profile・クラス・メソッド)を確かめる。問題の一覧を返す"""
    problems = []
    project_dir = os.path.join(ROOT, "TestProjects", target["project"])
    if not os.path.isdir(project_dir):
        return [f"{oid}: プロジェクト TestProjects/{target['project']} が無い"]
    profile = os.path.join(project_dir, "profiles", "runs", target["profile"] + ".json")
    if not os.path.isfile(profile):
        problems.append(f"{oid}: プロファイル {os.path.relpath(profile, ROOT)} が無い")
    files = glob.glob(os.path.join(project_dir, "scenarios", "**", "*.swift"), recursive=True)
    for sid in scenarios_of(target):
        cls, _, method = sid.partition(".")
        pat = re.compile(r"^\s*(?:final\s+)?(?:public\s+)?class\s+" + re.escape(cls) + r"\b", re.M)
        hit = None
        for path in files:
            with open(path, encoding="utf-8", errors="replace") as f:
                text = f.read()
            if pat.search(text):
                hit = text
                break
        if hit is None:
            problems.append(f"{oid}: クラス「{cls}」が {target['project']} の scenarios/ に無い")
        elif method and not re.search(r"func\s+" + re.escape(method) + r"\s*\(", hit):
            problems.append(f"{oid}: {cls} にメソッド {method} が無い")
    return problems


def run_args(target, opts, machine):
    args = [FLEETEST, "run", "--project", target["project"], "--profile", target["profile"]]
    for sid in scenarios_of(target):
        args += ["--scenario", sid]
    # 手元も --runner local を明示する(省くとプロファイルの全機械へ配り、他の機械のループとロックを取り合う)
    args += ["--runner", machine]
    if opts.broadcast or target.get("broadcast"):
        args.append("--broadcast")
    if opts.skip_build:
        args.append("--skip-build")
    for kv in target.get("set", []):
        args += ["--set", kv]
    # 結果 JSON は常に書かれる。録画は貯めない(容量)。順番待ち: 他の run が終わるまで待つ
    return args + ["--set", "record=false", "--wait-lock", str(opts.wait_lock)]


def run_child(cmd, log_path, timeout, machine):
    """fleetest run を別のプロセスグループで起こして終わりまで待つ。(終了コード, timeout したか)"""
    with open(log_path, "w") as log:
        with _children_lock:
            child = subprocess.Popen(cmd, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                     process_group=0)
            _children[machine] = child
            if _interrupted:   # 起こす直前に中断が来た = ハンドラは見ていない子。ここで1回だけ送る
                child.send_signal(signal.SIGINT)
        try:
            try:
                return child.wait(timeout=timeout), False
            except subprocess.TimeoutExpired:
                child.send_signal(signal.SIGINT)
                try:
                    child.wait(timeout=KILL_GRACE)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()
                return child.returncode, True
        finally:
            with _children_lock:
                _children.pop(machine, None)


def first_lines_tail(path, n=12):
    try:
        with open(path, errors="replace") as f:
            return [l.rstrip() for l in f.readlines()[-n:]]
    except OSError:
        return []


def step_row(step):
    row = {k: step.get(k) for k in ("index", "section", "description", "command", "failureKind", "notes", "at")
           if step.get(k) is not None}
    if step.get("trace"):   # 判定の足跡(新しい欄。無い run は無視)
        row["trace"] = step["trace"]
    if step.get("detail"):
        row["detail"] = step["detail"][:DETAIL_LIMIT]
    return row


def evidence_of(record, scenario_path):
    """失敗時の証跡のパス(リポジトリ相対)。ある物だけ"""
    ev = {"scenarioJson": os.path.relpath(scenario_path, ROOT)}
    events = os.path.join(os.path.dirname(os.path.dirname(scenario_path)), "events",
                          os.path.basename(scenario_path))
    events = events[:-len(".json")] + ".ndjson"
    if os.path.isfile(events):
        ev["events"] = os.path.relpath(events, ROOT)
    report = record.get("reportPath")
    if report:
        ev["report"] = report
        absolute = report if os.path.isabs(report) else os.path.join(ROOT, report)
        stem = absolute[:-3] if absolute.endswith(".md") else absolute
        extra = [os.path.relpath(p, ROOT) for p in sorted(glob.glob(glob_escape(stem) + "*"))
                 if not p.endswith(".md")]
        if extra:
            ev["files"] = extra
    return ev


def glob_escape(s):
    return glob.escape(s)


def run_meta_paths(target):
    """今ある run.json のパスの集合。新しい run は「起こす前に無かったパス」で見分ける —— mtime の窓で見分けると、
    直前の周の run.json が窓に入って同じ赤を二度数え、リモートの時計のずれ(rsync は向こうの mtime を保つ)で取りこぼす"""
    runs = os.path.join(ROOT, "TestProjects", target["project"], "results", "runs")
    return set(glob.glob(os.path.join(runs, "*", "*", "run.json")))


def gather(target, before):
    """起こす前(before = run_meta_paths の控え)に無かった run の、この対象のシナリオ記録(run.json が profile 一致のものだけ)。
    run.json から自分の機械の run と言える欄は無い(`host` は実行機のホスト名で登録簿の機械名・ssh の宛先から引けず、`issuer` は
    自己申告・`runGroup` は単機の run に無い)ので、取り違えは `key_lock` で防ぐ = 同じ (project, profile, クラス) の run は
    同時に1機械だけ。別のセッションの run は拾う(docs/verification/operations.md)"""
    found = []
    wanted = scenarios_of(target)
    for meta_path in sorted(run_meta_paths(target) - before):
        try:
            with open(meta_path, encoding="utf-8") as f:
                meta = json.load(f)
        except (OSError, ValueError):
            continue
        if meta.get("profile") != target["profile"]:
            continue
        for path in sorted(glob.glob(os.path.join(os.path.dirname(meta_path), "scenarios", "*.json"))):
            try:
                with open(path, encoding="utf-8") as f:
                    rec = json.load(f)
            except (OSError, ValueError):
                continue
            sid = rec.get("scenarioID", "")
            if not any(sid == w or sid.startswith(w + ".") or sid.startswith(w + "@") for w in wanted):
                continue
            found.append((meta, rec, path))
    return found


def signature(rec):
    """赤の署名 = 最初の失敗ステップの 段・コマンド・failureKind・注記。言えない欄は - (推測で埋めない)"""
    steps = rec.get("failedSteps") or []
    if not steps:
        why = rec.get("skipKind") or ("timedOut" if rec.get("timedOut") else "no-failed-step")
        return f"- / - / - / {why}"
    s = steps[0]
    return " / ".join([f"#{s.get('index', '-')} {s.get('section') or '-'}", s.get("command") or "-",
                       s.get("failureKind") or "-", ",".join(sorted(s.get("notes") or [])) or "-"])


def append_ledger(out, rows):
    with open(os.path.join(out, "ledger.ndjson"), "a", encoding="utf-8") as f:
        for row in rows:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")


def key_lock_names(target):
    cls = {sid.partition(".")[0] for sid in scenarios_of(target)}
    return sorted((target["project"], target["profile"], c) for c in cls)


class key_lock:
    """対象が触る (project, profile, クラス) を順序づけて(昇順 = 循環待ちを作らない)すべて取る。中断で取れなければ False を返す"""
    def __init__(self, target):
        self.keys = key_lock_names(target)
        self.held = []
        self.ok = False

    def __enter__(self):
        for key in self.keys:
            with _key_locks_guard:
                lock = _key_locks.setdefault(key, threading.Lock())
            while not lock.acquire(timeout=1):
                if _interrupted:
                    return self
            self.held.append(lock)
        self.ok = True
        return self

    def __exit__(self, *_):
        for lock in reversed(self.held):
            lock.release()


def play_target(oid, target, round_no, opts, out, stats, machine):
    """1対象を1機械で1回回して台帳へ書く。同じ対象を回している機械が居れば終わるまで待つ"""
    with key_lock(target) as held:
        if not held.ok:
            return False
        return play_locked(oid, target, round_no, opts, out, stats, machine)


def play_locked(oid, target, round_no, opts, out, stats, machine):
    started = time.time()
    stamp = time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(started))
    before = run_meta_paths(target)
    log = os.path.join(out, "logs", f"r{round_no:04d}-{oid}@{machine}.log")
    cmd = run_args(target, opts, machine)
    print(f"[{stamp}] {machine} 周 {round_no} {oid} {target['project']}:{target['profile']} {' '.join(scenarios_of(target))}", flush=True)
    code, timed_out = run_child(cmd, log, opts.run_timeout, machine)
    base = {"time": stamp, "round": round_no, "target": oid, "runner": machine, "exit": code,
            "log": os.path.relpath(log, out)}
    if _interrupted:
        print(f"   ⛔ {machine} 中断(exit {code})。この回は数えません", flush=True)
        return False
    records = gather(target, before)
    rows = []
    for meta, rec, path in records:
        row = {**base, "runID": meta.get("runID"), "scenarioID": rec.get("scenarioID"), "worker": rec.get("worker"),
               "host": rec.get("host"), "durationMs": rec.get("durationMs"), "passed": bool(rec.get("passed"))}
        if not row["passed"]:
            row["failedSteps"] = [step_row(s) for s in rec.get("failedSteps") or []]
            if rec.get("errorLogs"):
                row["errorLogs"] = [e[:DETAIL_LIMIT] for e in rec["errorLogs"][:3]]
            if rec.get("skipKind"):
                row["skipKind"] = rec["skipKind"]
            row["signature"] = signature(rec)
            row["evidence"] = evidence_of(rec, path)
            wa = meta.get("workerAnomalies")
            if wa:
                row["workerAnomalies"] = wa   # デバイスの事象(run.json)。赤と同じ run に起きた事実
        rows.append(row)
    if not rows:
        # 結果の記録が1つも出ない = ステップに到達していない(断られた・ビルドの失敗・timeout)。ログの末尾が材料
        rows.append({**base, "passed": None, "signature": f"no-record / exit {code}" + (" / timeout" if timed_out else ""),
                     "logTail": first_lines_tail(log)})
    with _ledger_lock:
        append_ledger(out, rows)
        for row in rows:
            stats.note(oid, row)
            mark = "✅" if row["passed"] else ("❌" if row["passed"] is False else "⚠️")
            print(f"   {mark} {machine} {row.get('scenarioID') or '(記録なし)'} {row.get('worker') or ''} "
                  f"{'' if row['passed'] else row['signature']}", flush=True)
    return True


class Stats:
    def __init__(self, targets):
        self.targets = targets
        self.by = {oid: {"runs": 0, "red": 0, "norecord": 0, "sigs": {}} for oid in targets}

    def note(self, oid, row):
        s = self.by[oid]
        if row["passed"] is None:
            s["norecord"] += 1
            key = row["signature"]
        elif row["passed"]:
            s["runs"] += 1
            return
        else:
            s["runs"] += 1
            s["red"] += 1
            key = row["signature"]
        sig = s["sigs"].setdefault(key, {"count": 0, "last": None, "evidence": None, "step": None})
        sig["count"] += 1
        sig["last"] = row["time"]
        sig["evidence"] = (row.get("evidence") or {}).get("report") or row.get("log")
        steps = row.get("failedSteps") or []
        sig["step"] = steps[0].get("description") if steps else None


def write_summary(out, stats, started, rounds_done, state):
    """rounds_done / state = 機械 -> 完了した周 / 状態。書き直しは _ledger_lock の中で(複数の機械のループが呼ぶ)"""
    per_machine = " / ".join(f"{m} {rounds_done[m]} 周({state[m]})" for m in rounds_done)
    lines = [f"# soak の経過", "",
             f"- 開始: {time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(started))} / 経過 {(time.time() - started) / 60:.0f} 分 / "
             f"実行機と完了した周(機械ごと): {per_machine}",
             f"- 台帳: ledger.ndjson(1行 = 1シナリオ記録。赤は失敗ステップ・証跡のパス付き)/ 各回のログ: logs/", ""]
    for oid, target in stats.targets.items():
        s = stats.by[oid]
        lines += [f"## {oid} {target['project']} : {target['profile']} : {' + '.join(scenarios_of(target))}",
                  f"- 回数 {s['runs']} / 赤 {s['red']} / 記録なし {s['norecord']}(記録なし = 結果 JSON が出なかった run。断られた・ビルド失敗・timeout)"
                  + (f" / 形 {target['mode_note']}" if target.get("mode_note") else ""),
                  f"- 台帳の watch: {target['watch']}"]
        if s["sigs"]:
            lines.append("- 赤の署名(最初の失敗ステップの #index 段 / command / failureKind / notes)ごとの件数:")
            for key, sig in sorted(s["sigs"].items(), key=lambda kv: -kv[1]["count"]):
                step = f" — {sig['step'][:80]}" if sig["step"] else ""
                lines.append(f"  - {sig['count']} 回: `{key}`{step}(最後 {sig['last']}・証跡 {sig['evidence'] or '-'})")
        else:
            lines.append("- 赤なし")
        lines.append("")
    tmp = os.path.join(out, "summary.md.tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    os.replace(tmp, os.path.join(out, "summary.md"))


def resolve_machines(spec):
    """--runner の指定 → [(machine, ssh の宛先 or None)]。all = 手元 + 登録簿の enabled なホスト。重複は除く"""
    names = [n for n in spec.split(",") if n]
    if not names:
        sys.exit("❌ --runner が空です(local / 機械名 / all のカンマ区切り)")
    if names == ["local"]:
        return [("local", None)]   # 登録簿を読まない(手元だけなら従来どおり何にも依存しない)
    try:
        enabled = remote_fleet.machines()
        everything = {m: h for m, h, _ in remote_fleet.registry()}
    except (remote_fleet.RegistryError, ValueError) as error:
        sys.exit(f"❌ {error}")
    found = []
    for name in names:
        if name == "all":
            found += enabled
        elif name in everything:
            found.append((name, everything[name]))
        else:
            sys.exit(f"❌ 登録簿に無い機械: {name}(有る機械: local, {', '.join(m for m in everything if m != 'local')})")
    unique = list(dict.fromkeys(found))
    if not unique:
        sys.exit("❌ 回せる機械がありません(登録簿の enabled を確かめる)")
    return unique


def prepare_remotes(fleet, dry_run):
    """リモートが手元と揃っていることを開始前に確かめる。揃っていなければ False(手元だけで続けない)。
    dry_run でなければ先に各リモートへ align.sh を1回(並行)"""
    remotes = [(m, h) for m, h in fleet if h is not None]
    if not remotes:
        return True
    if not dry_run:
        codes = {}

        def align(machine):
            print(f"==> Scripts/align.sh {machine}", flush=True)
            codes[machine] = subprocess.run([os.path.join(ROOT, "Scripts", "align.sh"), machine], cwd=ROOT,
                                            stdin=subprocess.DEVNULL).returncode
        threads = [threading.Thread(target=align, args=(m,)) for m, _ in remotes]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        failed = {m: c for m, c in codes.items() if c != 0}
        if failed:
            for m, c in failed.items():
                print(f"❌ align.sh {m} が失敗しました(exit {c})。揃っていない機械で回さず、手元だけで続けることもしません")
            return False
    report = remote_fleet.misalignment_report(fleet)
    for line in report:
        print(line)
    if report:
        print("❌ リモートが手元と揃っていません。全体を始めません(手元だけで続けない)。"
              f"Scripts/align.sh {' '.join(m for m, _ in remotes)} の後に起こし直してください")
    return not report


def machine_loop(index, machine, targets, opts, out, stats, started, rounds_done, state):
    """1機械の周回のループ。対象は機械の番号ぶんずらして始める(全機械が同じ対象から始めて key_lock で並ぶのを避ける)"""
    order = list(targets.items())
    shift = index % len(order)
    order = order[shift:] + order[:shift]
    try:
        while not _interrupted:
            if opts.rounds is not None and rounds_done[machine] >= opts.rounds:
                break
            if opts.hours is not None and time.time() - started >= opts.hours * 3600:
                break
            for oid, target in order:
                if _interrupted or not play_target(oid, target, rounds_done[machine] + 1, opts, out, stats, machine):
                    break
                with _ledger_lock:
                    write_summary(out, stats, started, rounds_done, state)
            if _interrupted:
                break
            rounds_done[machine] += 1
        state[machine] = "interrupted" if _interrupted else "finished"
    except BaseException as error:   # 1機械のループの想定外の死を他の機械へ伝えない・黙らせない
        state[machine] = f"crashed: {error!r}"
        print(f"❌ {machine} のループが落ちました: {error!r}", flush=True)


def main():
    sys.stdout.reconfigure(line_buffering=True)
    ap = argparse.ArgumentParser(description="低頻度の台帳項目の再現シナリオを回し続けて、赤の出た回の材料を貯める")
    ap.add_argument("--targets", default="", help="OI の ID をカンマ区切り(例 OI-315,OI-325)。省略で soak-targets.json の全部")
    ap.add_argument("--hours", type=float, help="この時間を過ぎたら次の周を始めない(走っている周は終える。機械ごと)")
    ap.add_argument("--rounds", type=int, help="周の数(機械ごと)")
    ap.add_argument("--runner", default="all",
                    help="実行機のカンマ区切り = local(この Mac)/ fleetest remote machines の名前 / all(手元 + enabled なホスト。既定)")
    ap.add_argument("--out", default="", help="成果物の置き場(既定 ~/github/wave1008/_work/soak-<時刻>/)")
    ap.add_argument("--broadcast", action="store_true", help="全対象を各デバイスで1回ずつ回す(表の broadcast: true の対象はこれ無しでも)")
    ap.add_argument("--skip-build", action="store_true", help="fleetest run に --skip-build を渡す(周の間にツールの Sources を変えないとき)")
    ap.add_argument("--wait-lock", type=int, default=WAIT_LOCK, help=f"dispatch.lock の待ち上限の秒(既定 {WAIT_LOCK})")
    ap.add_argument("--run-timeout", type=int, default=RUN_TIMEOUT, help=f"1回の fleetest run の上限の秒(既定 {RUN_TIMEOUT})")
    ap.add_argument("--check", action="store_true", help="対象表の project / profile / シナリオの実在だけ確かめて終わる")
    ap.add_argument("--dry-run", action="store_true", help="機械ごとに撃つコマンドだけ出す(デバイスを使わない。リモートの align の確認だけ ssh を使う)")
    opts = ap.parse_args()

    targets = load_targets([t for t in opts.targets.split(",") if t])
    problems = [p for oid, t in targets.items() for p in check_target(oid, t)]
    if opts.check or opts.dry_run:
        for p in problems:
            print(f"❌ {p}")
        if opts.check:
            print(f"{'❌ 実在しない対象があります' if problems else '✅ 全対象の project / profile / シナリオが実在します'}({len(targets)} 対象)")
            return 1 if problems else 0
    elif problems:
        for p in problems:
            print(f"❌ {p}")
        return 1
    fleet = resolve_machines(opts.runner)
    if opts.dry_run:
        if not prepare_remotes(fleet, dry_run=True):
            return 1
        for machine, _ in fleet:
            print(f"== {machine}")
            for oid, t in targets.items():
                print(f"{oid}: " + " ".join(shlex.quote(a) for a in run_args(t, opts, machine)))
        print(f"# 1周 = 機械ごとに上の {len(targets)} コマンドを順に1回ずつ(機械どうしは並行・開始する対象は機械ごとにずらす・"
              f"同じ (project, profile, クラス) は同時に1機械だけ)。--rounds / --hours は機械ごとに効く。成果物: ledger.ndjson・summary.md・done")
        return 1 if problems else 0
    if opts.rounds is None and opts.hours is None:
        ap.error("--rounds か --hours のどちらかが要ります")
    if not os.access(FLEETEST, os.X_OK):
        print(f"❌ {FLEETEST} が無い(swift build --product fleetest を先に)")
        return 1

    out = os.path.expanduser(opts.out) if opts.out else os.path.expanduser(
        os.path.join("~/github/wave1008/_work", "soak-" + time.strftime("%Y%m%d-%H%M%S")))
    os.makedirs(os.path.join(out, "logs"), exist_ok=True)
    signal.signal(signal.SIGINT, _on_signal)
    signal.signal(signal.SIGTERM, _on_signal)
    started = time.time()
    stats = Stats(targets)
    rounds_done = {m: 0 for m, _ in fleet}
    state = {m: "running" for m, _ in fleet}
    code = 0
    try:
        print(f"==> 成果物: {out} / 対象: {', '.join(targets)} / 実行機: {', '.join(m for m, _ in fleet)}", flush=True)
        if not prepare_remotes(fleet, dry_run=False):
            state = {m: "align-failed" for m in state}
            code = 1
        else:
            with _ledger_lock:
                write_summary(out, stats, started, rounds_done, state)
            threads = [threading.Thread(target=machine_loop, daemon=True,
                                        args=(i, m, targets, opts, out, stats, started, rounds_done, state))
                       for i, (m, _) in enumerate(fleet)]
            for t in threads:
                t.start()
            while any(t.is_alive() for t in threads):
                for t in threads:
                    t.join(0.5)
            if _interrupted:
                code = 130
            elif any(v.startswith("crashed") for v in state.values()):
                code = 1
    finally:
        with _ledger_lock:
            write_summary(out, stats, started, rounds_done, state)
        label = "interrupted" if code == 130 else ("finished" if code == 0 else "failed")
        with open(os.path.join(out, "done"), "w") as f:
            f.write(f"{label} exit={code} rounds={sum(rounds_done.values())} " +
                    " ".join(f"{m}={rounds_done[m]}({state[m]})" for m in rounds_done) + "\n")
        print(f"==> {label}(周 {sum(rounds_done.values())})。summary: {os.path.join(out, 'summary.md')}", flush=True)
    return code


if __name__ == "__main__":
    sys.exit(main())
