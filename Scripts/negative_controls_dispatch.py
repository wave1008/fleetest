#!/usr/bin/env python3
# 陽性対照スイートの実行段(Scripts/e2e-negative.sh が呼ぶ。選択・_disabled の出し入れ・手元のクラッシュダイアログ・判定・記録は呼び手)。
# 機械ごとに1レーン(1マシンで同時に走る run は1本 = dispatch.lock)。機械 = 手元 + `fleetest remote machines list` の enabled のホスト。
# 各レーンは空くたびに、取れる未着手の単位のうち見込み所要の長いものを取る。リモートへは手元から
# `fleetest run --runner <機> --device <台>` で配る(ランナーのクローンの中で run / devices up を直接撃たない)。
#   単位 = 対照1本(台 = その対照のプロファイルの devices のうち enabled・kind != physical・machine がレーンの機械に一致する最初の台)。
#     表の split: true の対照は scenarios のキーごとに1単位(`--scenario <クラス>.<キー>`)= 別のレーンで同時に回せる。
#   手元だけの単位 = --with-heal の heal-verify.sh(手元のソースの出し入れ・書き戻し・控えを手元で観測する)。
#   fm-verify.sh(--with-fm)は ios-fm のプロファイルに enabled の台がある機械のレーンが `--runner <機>` で起こす(local も含む)。
#   resetPhotos の対照の前後の後始末は、そのレーンの機械で補助シナリオ(--runner <機> --device <台>)と ssh 越しの simctl privacy reset で撃つ。
# まとめ: 同じ (project, profile, os) の対照で、表の batch が false でなく・resetPhotos も slow も split も無いものは、そのレーンが取れる
#   未着手の分を1回の `fleetest run --scenario <クラス>...` にまとめる(見込みは和)。run 全体に効く対照は表で batch: false。
# 結果の run ディレクトリは「起こす前に無かった run.json」のうち profile 一致・scenarioID がクラス(クラス / クラス. / クラス@)のもの
#   (並行に走る別の単位の run を拾わない)。まとめた対照は同じ run ディレクトリを持つ(判定が自分のクラスだけ読む)。split の対照は
#   全シナリオの run が揃ったときだけ PLAN に書く(1つでも無ければ「結果が無い」)。
#   run ディレクトリが1つもできなかった単位は、ほかに取れるレーンがあれば1回だけ別のレーンへ回す。できた単位は赤でも撃ち直さない。
# 並行の安全性: heal-verify は E2E-CMP の 94/95_指紋照合 を出し入れして 94 のソースを書き戻す。陽性対照は別のファイルなので
#   干渉しないが、同じ E2E-CMP を別レーンがディスパッチ(rsync)している最中は一時的にそれらが写りうる(ビルドに入るだけで走らない)。
# 出力: 単位ごとの全出力は <log-dir>/<添字>-<機>.log。画面は単位の開始・終了を1行ずつ。
# 中断: SIGINT / SIGTERM は走っている子へ1回だけ伝え、次の単位へ進まずに終わる(130)。子は別のプロセスグループで起こす(regress.py と同じ)。
# 終了コード: 0 = 回し切った(赤の判定は呼び手)/ 1 = 開始前の確認で止めた / 2 = 引数 / 130 = 中断。
import argparse, glob, json, os, shlex, signal, subprocess, sys, threading, time
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "Scripts"))
import regress  # noqa: E402  machines() / misaligned() / command() の手本をそのまま使う(アラインの条件を割らない)
import remote_fleet  # noqa: E402  ssh の共通オプション(接続の上限・キープアライブ)

FLEETEST = regress.FLEETEST
DEFAULT_EST = 60      # 秒。手元に実績の run が無い対照の見込み所要(取る順を決めるだけ。尽きても何も起きない)
HEAL_EST = 300        # 秒。heal-verify.sh の見込み所要(7段。同上)
FM_EST = 300          # 秒。fm-verify.sh の見込み所要(同上)
FM_PROJECT, FM_PROFILE, FM_OS = "E2E-CMP", "ios-fm", "ios"   # fm-verify.sh の既定と揃える(どの機械のレーンが取れるかを決める)
WAIT_LOCK = 1800      # 秒。--wait-lock の既定。他人の run が dispatch.lock を持つ間の待ち上限(尽きたら run は断られ未配達になる)
HOLDER_READY_WAIT = 90   # 秒。リモートのクラッシュダイアログの保持者が「止めた」と言うまで(launchctl kickstart を含む)
HOLDER_QUIT_WAIT = 20    # 秒。保持者へ終了を伝えてから HUP を送るまで

_interrupted = False
_children = {}            # Popen -> 子がスクリプトか(True = プロセスグループへ伝える)
_signalled = set()
_children_lock = threading.Lock()
_say_lock = threading.Lock()


def say(msg):
    with _say_lock:
        print(msg, flush=True)


def _signal_once(proc, group):
    if proc.pid in _signalled or proc.poll() is not None:
        return
    _signalled.add(proc.pid)
    try:
        # fleetest run は自分で中断を中継する = pid だけ。bash のスクリプト(heal-verify)は自分の子へ伝えないのでグループへ
        os.killpg(proc.pid, signal.SIGINT) if group else proc.send_signal(signal.SIGINT)
    except OSError:
        pass


def _on_signal(signum, _frame):
    global _interrupted
    _interrupted = True
    with _children_lock:
        for proc, group in list(_children.items()):
            _signal_once(proc, group)


def run_child(cmd, log_path, group=False):
    """別のプロセスグループで起こして終わりまで待つ。出力は log_path へ追記。終了コードを返す"""
    with open(log_path, "a", encoding="utf-8") as log:
        log.write("$ " + " ".join(shlex.quote(a) for a in cmd) + "\n")
        log.flush()
        proc = subprocess.Popen(cmd, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                process_group=0)
        with _children_lock:
            _children[proc] = group
            if _interrupted:
                _signal_once(proc, group)
        try:
            return proc.wait()
        finally:
            with _children_lock:
                _children.pop(proc, None)


class Unit:
    def __init__(self, kind, name, est, can, crash=False, **fields):
        self.kind, self.name, self.est, self.can = kind, name, est, can   # can = 取れるレーンの機械名の集合
        self.crash = crash
        self.requeued, self.excluded = False, set()
        self.batch, self.key, self.arg = False, None, ""   # batch = まとめてよい / key = split の scenarios のキー / arg = --scenario の値
        self.run_dir = ""
        self.__dict__.update(fields)   # control: idx project file profile os cls photos


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


_profiles = {}


def profile_devices(project, profile):
    key = (project, profile)
    if key not in _profiles:
        path = os.path.join(ROOT, "TestProjects", project, "profiles", "runs", profile + ".json")
        try:
            _profiles[key] = load_json(path).get("devices", [])
        except (OSError, ValueError) as e:
            say(f"⚠️ プロファイルを読めない: {os.path.relpath(path, ROOT)}({e})")
            _profiles[key] = []
    return _profiles[key]


def device_for(u, machine, overrides):
    """レーンの機械でこの対照が使う台の名前。無ければ None(その機械ではこの対照を取らない)"""
    if machine == "local" and overrides.get(u.os):
        return overrides[u.os]
    for d in profile_devices(u.project, u.profile):
        if (d.get("enabled", True) and d.get("kind") != "physical" and d.get("machine", "local") == machine
                and d.get("platform", u.os) == u.os):
            return d["name"]
    return None


def class_matches(scenario_id, cls):
    return scenario_id == cls or scenario_id.startswith(cls + ".") or scenario_id.startswith(cls + "@")


def runs_dir(project):
    return os.path.join(ROOT, "TestProjects", project, "results", "runs")


def run_jsons(project):
    return set(glob.glob(os.path.join(runs_dir(project), "*", "*", "run.json")))


def scenario_ids(run_dir):
    ids = []
    for path in glob.glob(os.path.join(run_dir, "scenarios", "*.json")):
        try:
            ids.append(load_json(path).get("scenarioID", ""))
        except (OSError, ValueError):
            pass
    return ids


def matching_run(project, profile, classes, before):
    """before(run_jsons の控え)に無かった run のうち profile 一致・いずれかのクラス(--scenario の値)に一致する最後(名前順)の run ディレクトリ。無ければ ''"""
    found = []
    for meta_path in sorted(run_jsons(project) - before, key=lambda p: os.path.basename(os.path.dirname(p))):
        try:
            if load_json(meta_path).get("profile") != profile:
                continue
        except (OSError, ValueError):
            continue
        d = os.path.dirname(meta_path)
        if any(class_matches(s, c) for s in scenario_ids(d) for c in classes):
            found.append(d)
    return found[-1] if found else ""


def estimate(project, profile, cls):
    """手元の results/runs にある直近の同じ(project・profile・クラス)の run の所要の秒。無ければ DEFAULT_EST"""
    metas = sorted(run_jsons(project), key=lambda p: os.path.basename(os.path.dirname(p)), reverse=True)
    for meta_path in metas[:400]:
        try:
            meta = load_json(meta_path)
            if meta.get("profile") != profile:
                continue
            d = os.path.dirname(meta_path)
            if not any(class_matches(s, cls) for s in scenario_ids(d)):
                continue
            t0 = datetime.strptime(meta["startedAt"], "%Y-%m-%dT%H:%M:%SZ")
            t1 = datetime.strptime(meta["finishedAt"], "%Y-%m-%dT%H:%M:%SZ")
            return max(1, int((t1 - t0).total_seconds()))
        except (OSError, ValueError, KeyError):
            continue
    return DEFAULT_EST


def group_of(u, cand):
    """u と同じ1回の run にまとめられる cand の単位(u を含む。名前順)"""
    if not u.batch:
        return [u]
    return sorted([v for v in cand if v is u or (v.batch and (v.project, v.profile, v.os) == (u.project, u.profile, u.os))],
                  key=lambda v: v.name)


def pick_group(pool, machine):
    """レーンが次に取る単位の組。このレーンでしか取れない単位(heal・台がこの機械にしか無い対照)を先に、そのうえで
    見込み所要(組の和)の長いもの(名前は同点の安定化)。先に回さないと、他のレーンでも取れる長い単位を取った後に
    自分だけの単位が残り、このレーンだけが長引く"""
    cand = [u for u in pool if machine in u.can and machine not in u.excluded]
    if not cand:
        return None
    return min((group_of(u, cand) for u in cand),
               key=lambda g: (not all(v.can - v.excluded <= {machine} for v in g), -sum(v.est for v in g), g[0].name))


class Scheduler:
    def __init__(self, units, lanes):
        self.cv = threading.Condition()
        self.pending = list(units)
        self.lanes = lanes       # 機械名の集合
        self.busy = 0

    def take(self, machine):
        """取った単位の組(1回の run にまとめる分)。無ければ None"""
        with self.cv:
            while True:
                if _interrupted:
                    return None
                group = pick_group(self.pending, machine)
                if group:
                    for u in group:
                        self.pending.remove(u)
                    self.busy += 1
                    return group
                if self.busy == 0:
                    self.cv.notify_all()
                    return None
                self.cv.wait(timeout=1)   # 走っている別のレーンが未配達の単位を戻すかもしれない

    def close(self, machine):
        """レーンを閉じる: 以後どの単位もこの機械へ配らない(残った単位は他のレーンが取る・取れなければ「結果が無い」)"""
        with self.cv:
            self.lanes.discard(machine)
            for u in self.pending:
                u.can.discard(machine)
            self.cv.notify_all()

    def done(self, machine, requeue):
        with self.cv:
            self.busy -= 1
            for u in requeue:
                u.requeued = True
                u.excluded.add(machine)
                self.pending.append(u)
            self.cv.notify_all()


class CrashHolder:
    """リモートでクラッシュダイアログを止める保持者を ssh 越しに1本立てる。保持者のシェルが生きている間だけ効く(pid の生死で数える仕組み)"""
    INNER = ("trap 'crash_dialog_restore' EXIT; trap 'crash_dialog_restore; exit 0' HUP INT TERM; "
             ". Scripts/crash-dialog.sh; crash_dialog_suppress; echo FT_HOLDER_READY; "
             'while read -r l; do [ "$l" = quit ] && break; done')

    def __init__(self, host, log_path):
        self.host, self.log_path, self.proc = host, log_path, None
        self.ready = threading.Event()

    def start(self):
        remote = f"cd {regress.REMOTE_CLONE} && bash -c {shlex.quote(self.INNER)}"
        cmd = ["ssh", "-tt", *remote_fleet.SSH_OPTIONS, self.host, f"zsh -lc {shlex.quote(remote)}"]
        self.proc = subprocess.Popen(cmd, cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT, text=True, errors="replace", process_group=0)
        threading.Thread(target=self._read, daemon=True).start()
        return self.ready.wait(HOLDER_READY_WAIT)

    def _read(self):
        with open(self.log_path, "a", encoding="utf-8") as log:
            for line in self.proc.stdout:
                line = line.rstrip("\r\n")
                log.write(line + "\n")
                log.flush()
                if "FT_HOLDER_READY" in line and "echo" not in line:
                    self.ready.set()

    def stop(self):
        p = self.proc
        if p is None:
            return
        try:
            p.stdin.write("quit\n")
            p.stdin.close()
        except (OSError, ValueError):
            pass
        try:
            p.wait(timeout=HOLDER_QUIT_WAIT)
        except subprocess.TimeoutExpired:
            p.send_signal(signal.SIGHUP)   # pty の切断 = 向こうのシェルへ HUP → trap が復元する
            try:
                p.wait(timeout=10)
            except subprocess.TimeoutExpired:
                p.kill()
                p.wait()


class Runner:
    def __init__(self, opts, table, units, fleet_hosts):
        self.opts, self.table, self.units, self.hosts = opts, table, units, fleet_hosts
        self.results = {}   # 添字 -> {単位の名前 -> run ディレクトリ('' = 配れなかった)}
        self.aux = {}   # "heal" / "fm" -> {exit, log, summary}
        self.sched = None

    def record(self, u, run_dir):
        self.results.setdefault(u.idx, {})[u.name] = run_dir

    def plan_line(self, idx):
        """PLAN の1行の右辺。split は全シナリオの run が揃ったときだけ(1つでも無ければ空 = 「結果が無い」)"""
        parts = self.results.get(idx, {})
        expected = sum(1 for u in self.units if u.kind == "control" and u.idx == idx)
        if len(parts) < expected or not all(parts.values()):
            return ""
        return "\t".join(dict.fromkeys(parts.values()))

    def log_path(self, u, machine):
        if u.kind != "control":
            return os.path.join(self.opts.log_dir, f"{u.kind}-{machine}.log")
        key = f"-{u.key}" if u.key else ""
        return os.path.join(self.opts.log_dir, f"{u.idx:02d}{key}-{machine}.log")

    def simctl(self, machine, args):
        """機械の simctl を撃つ(リモートは ssh 越し。グロブを書かず、引数は quote する)。CompletedProcess か None"""
        host = self.hosts.get(machine)
        cmd = ["xcrun", "simctl", *args]
        if host:
            cmd = ["ssh", *remote_fleet.SSH_OPTIONS, host, "zsh -lc " + shlex.quote(" ".join(shlex.quote(a) for a in cmd))]
        try:
            return subprocess.run(cmd, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=90)
        except (OSError, subprocess.TimeoutExpired):
            return None

    def clear_photos_alert(self, machine, dev, bundle, log):
        c = self.table["photosAlertCleanup"]
        rc = run_child([FLEETEST, "run", "--project", c["project"], "--profile", c["profile"], "--runner", machine,
                        "--device", dev, "--scenario", c["class"], "--wait-lock", str(self.opts.wait_lock)], log)
        if rc != 0 and not _interrupted:
            say(f"⚠️ [{machine}] 写真の権限アラートを閉じられなかった({dev}。次の対照に持ち越しうる)")
        r = self.simctl(machine, ["list", "devices", "-j"])
        try:
            listing = json.loads(r.stdout) if r is not None and r.returncode == 0 else {"devices": {}}
        except ValueError:
            listing = {"devices": {}}
        # プロファイルは udid を持たない(名前だけ)ので、その機械の Simulator の一覧から名前で引く
        udid = next((d["udid"] for ds in listing["devices"].values() for d in ds
                     if d["name"] == dev and d.get("isAvailable", True)), None)
        if udid is None:
            say(f"⚠️ [{machine}] {dev} という名前の Simulator を引けないので、写真の権限を未決定へ戻せない")
            return
        r = self.simctl(machine, ["privacy", udid, "reset", "photos", bundle])
        if r is None or r.returncode != 0:
            say(f"⚠️ [{machine}] 写真の権限のリセットに失敗した({dev} / {bundle})")

    def run_control(self, machine, group):
        """(run ディレクトリ, 配れたか)。group = 1回の run にまとめる単位(1本ならそのまま)"""
        u = group[0]
        dev = device_for(u, machine, self.overrides)
        log = self.log_path(u, machine)
        started = time.time()
        what = ", ".join(v.file + (f"#{v.key}" if v.key else "") for v in group)
        say(f"[{machine}] 開始 {u.project}/{u.profile}/{what}({dev})  ログ: {log}")
        if u.photos != "-":
            self.clear_photos_alert(machine, dev, u.photos, log)   # 前にも閉じる: 手で回した対照などが残したアラートから始めない
        before = run_jsons(u.project)
        scen = [a for v in group for a in ("--scenario", v.arg)]
        # 合否は問わない(落ちるのが正常)。結果は増えた run ディレクトリから読む
        rc = run_child([FLEETEST, "run", "--project", u.project, "--profile", u.profile, "--runner", machine,
                        "--device", dev, *scen, "--wait-lock", str(self.opts.wait_lock)], log)
        run_dir = matching_run(u.project, u.profile, [v.arg for v in group], before)
        if u.photos != "-" and not _interrupted:
            self.clear_photos_alert(machine, dev, u.photos, log)
        say(f"[{machine}] 終了 {u.project}/{u.profile}/{what}({dev}) exit={rc} {int(time.time() - started)}秒 "
            + (f"run={os.path.relpath(run_dir, ROOT)}" if run_dir else "run ディレクトリなし(未配達)") + f"  ログ: {log}")
        return run_dir, bool(run_dir)

    def run_aux(self, machine, u):
        """heal-verify.sh / fm-verify.sh を子として1回起こす(どちらも _disabled のシナリオを出し入れするスクリプト)"""
        log = self.log_path(u, machine)
        script = {"heal": "heal-verify.sh", "fm": "fm-verify.sh"}[u.kind]
        started = time.time()
        say(f"[{machine}] 開始 {script}  ログ: {log}")
        # fm-verify は --runner を省くとプロファイルの全機械へ配りうる = 他のレーンとロックを取り合うのでレーンの機械に固定する
        extra = ["--runner", machine, "--wait-lock", str(self.opts.wait_lock)] if u.kind == "fm" else []
        rc = run_child(["bash", os.path.join(ROOT, "Scripts", script)] + extra, log, group=True)
        summary = []
        try:
            with open(log, encoding="utf-8", errors="replace") as f:
                lines = f.read().splitlines()
            at = max((i for i, l in enumerate(lines) if "=== 各段の結果 ===" in l or "=== FM 呼び出しの実測" in l), default=None)
            summary = lines[at:] if at is not None else lines[-15:]
        except OSError:
            pass
        self.aux[u.kind] = {"exit": rc, "log": log, "summary": summary}
        say(f"[{machine}] 終了 {script} exit={rc} {int(time.time() - started)}秒  ログ: {log}")

    def lane(self, machine, host, with_holder):
        holder = None
        try:
            if with_holder:
                holder = CrashHolder(host, os.path.join(self.opts.log_dir, f"crash-dialog-{machine}.log"))
                if holder.start():
                    say(f"[{machine}] クラッシュダイアログを止めました(レーンが終わるまで)")
                else:
                    say(f"⚠️ [{machine}] クラッシュダイアログを止められたか確認できない(ログ: {holder.log_path})")
            while True:
                group = self.sched.take(machine)
                if group is None:
                    return
                requeue = []
                closed = False
                try:
                    if group[0].kind != "control":
                        self.run_aux(machine, group[0])
                    else:
                        run_dir, delivered = self.run_control(machine, group)
                        if delivered or _interrupted:
                            for u in group:
                                self.record(u, run_dir)
                        else:
                            for u in group:
                                others = (u.can - {machine} - u.excluded) & self.sched.lanes
                                if others and not u.requeued:
                                    requeue.append(u)
                                    say(f"[{machine}] {u.file} は配れなかったので、別のレーン({', '.join(sorted(others))})へ1回だけ戻します")
                                else:
                                    self.record(u, "")
                            # 配れない理由はたいてい機械の側(届かない・道具の中身の食い違い・ロック待ちの上限)= 次の単位も配れない。
                            # 開いたままだと速く断られるレーンが残りの単位を次々に取って空回りする
                            say(f"[{machine}] 配れなかったのでこのレーンを閉じます(理由はログ: {self.log_path(group[0], machine)})")
                            self.sched.close(machine)
                            closed = True
                except Exception as e:  # noqa: BLE001  1単位の例外でレーンを落とさない(判定が「結果が無い」と言う)
                    say(f"⚠️ [{machine}] {group[0].name} の実行中に例外: {e!r}")
                    for u in group:
                        if u.kind == "control":
                            self.record(u, "")
                finally:
                    self.sched.done(machine, requeue)
                if closed:
                    return
        finally:
            if holder is not None:
                holder.stop()


def build_units(opts, table, selected):
    units = []
    for row in selected:
        idx, project, file, profile, os_, cls, photos = row
        spec = table["controls"][idx]
        crash = any(s.get("appCrash") for s in spec["scenarios"].values())
        est = estimate(project, profile, cls)
        keys = list(spec["scenarios"]) if spec.get("split") else [None]
        for key in keys:
            u = Unit("control", f"{idx:02d}" + (f".{key}" if key else ""), max(1, est // len(keys)), set(), crash=crash,
                     idx=idx, project=project, file=file, profile=profile, os=os_, cls=cls, photos=photos)
            u.key, u.arg = key, cls + (f".{key}" if key else "")
            # まとめてよい = 表で batch: false でなく、後始末(resetPhotos)も長い待ち(slow)も split も無い
            u.batch = spec.get("batch", True) and photos == "-" and not spec.get("slow") and key is None
            units.append(u)
    if opts.with_heal and not opts.no_ios:
        units.append(Unit("heal", "heal", HEAL_EST, {"local"}))
    if opts.with_fm and not opts.no_ios:
        units.append(Unit("fm", "fm", FM_EST, set(), project=FM_PROJECT, profile=FM_PROFILE, os=FM_OS))
    return units


def main():
    # 最初に登録する。親の bash が `&` で起こした子は SIGINT 無視で始まるので、登録より前の中断は捨てられる
    signal.signal(signal.SIGINT, _on_signal)
    signal.signal(signal.SIGTERM, _on_signal)
    signal.signal(signal.SIGHUP, _on_signal)
    sys.stdout.reconfigure(line_buffering=True)
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--selected", required=True, help="e2e-negative.sh の SELECTED(添字 project file profile os class resetPhotos の TSV)")
    ap.add_argument("--plan", required=True, help="判定へ渡す PLAN(<添字>\\t<run ディレクトリ>)の出力先")
    ap.add_argument("--result", required=True, help="heal-verify / fm-verify の結果(JSON)の出力先")
    ap.add_argument("--log-dir", required=True)
    ap.add_argument("--local-only", action="store_true")
    ap.add_argument("--with-heal", action="store_true")
    ap.add_argument("--with-fm", action="store_true")
    ap.add_argument("--no-ios", action="store_true", help="iOS を回さない回(heal-verify / fm-verify は iOS なので外す)")
    ap.add_argument("--ios-device", default="")
    ap.add_argument("--android-device", default="")
    ap.add_argument("--wait-lock", type=int, default=WAIT_LOCK)
    ap.add_argument("--dry-run", action="store_true")
    opts = ap.parse_args()

    table = load_json(opts.table)
    selected = []
    with open(opts.selected, encoding="utf-8") as f:
        for line in f:
            if line.strip():
                p = line.rstrip("\n").split("\t")
                selected.append((int(p[0]), *p[1:7]))
    units = build_units(opts, table, selected)
    overrides = {"ios": opts.ios_device, "android": opts.android_device}

    if opts.local_only:
        fleet = [("local", None)]
    else:
        fleet = regress.machines()
    machine_names = [m for m, _ in fleet]
    hosts = dict(fleet)

    for u in units:
        if u.kind == "heal":
            u.can = {"local"} & set(machine_names)
        elif u.kind == "fm":
            u.can = {m for m in machine_names if device_for(u, m, {})}   # ios-fm に enabled の台がある機械(local も同じ条件)
        else:
            u.can = {m for m in machine_names if device_for(u, m, overrides)}
    lanes = [m for m in machine_names if any(m in u.can for u in units)]
    for u in units:
        u.can &= set(lanes)

    runner = Runner(opts, table, units, hosts)
    runner.overrides = overrides

    if opts.dry_run:
        def label(u):
            return u.name if u.kind != "control" else f"{u.project}/{u.profile}/{u.file}" + (f"#{u.key}" if u.key else "")

        print(f"陽性対照 {len({u.idx for u in units if u.kind == 'control'})} 本(単位 {sum(1 for u in units if u.kind == 'control')})"
              + "".join(f" + {n}" for k, n in (("heal", "heal-verify"), ("fm", "fm-verify")) if any(u.kind == k for u in units))
              + f" / レーン: {', '.join(lanes) or '(なし)'}"
              + ("(--local-only)" if opts.local_only else ""))
        for m in machine_names:
            if m not in lanes:
                print(f"[{m}] 取れる単位なし(レーンを立てない)")
                continue
            print(f"[{m}]" + (f" ssh {hosts[m]}" if hosts[m] else " この Mac")
                  + ("  クラッシュダイアログ: 保持者を ssh で立てる" if hosts[m] and any(u.crash and m in u.can for u in units)
                     else ("  クラッシュダイアログ: e2e-negative.sh が止める" if not hosts[m] else "")))
            pool = list(units)
            while (g := pick_group(pool, m)) is not None:
                for u in g:
                    pool.remove(u)
                if g[0].kind != "control":
                    print("    " + ("heal-verify.sh(手元だけ" if g[0].kind == "heal" else f"fm-verify.sh --runner {m}(ios-fm の台あり")
                          + f"・見込み {g[0].est}秒)")
                    continue
                if len(g) > 1:
                    print(f"    まとめる(1回の fleetest run・{g[0].project}/{g[0].profile}・台: {device_for(g[0], m, overrides)}・"
                          f"見込み {sum(u.est for u in g)}秒)")
                for u in g:
                    others = sorted(u.can - {m})
                    print(("      " if len(g) > 1 else "    ") + f"{u.name} {label(u)}"
                          + ("" if len(g) > 1 else f"  台: {device_for(u, m, overrides)}  見込み {u.est}秒")
                          + ("  split" if u.key else "")
                          + ("  後始末あり(resetPhotos)" if u.photos != "-" else "")
                          + (f"  他に取れるレーン: {', '.join(others)}" if others else ""))
        for u in units:
            if not u.can:
                print(f"⚠️ 取れるレーンが無い: {label(u)}(判定は「結果が無い」になる)")
        return 0

    remotes = [(m, h) for m, h in fleet if h is not None and m in lanes]
    if remotes:
        # ディスパッチの整合チェックに断られる機械へ配らない(断られた分を手元1台が背負う・手元だけで続けない)
        bad = regress.misaligned(remotes)
        if bad:
            for m, (why, _) in bad.items():
                print(f"❌ {m}: {why}")
            print(f"→ Scripts/align.sh {' '.join(bad)} を回してから、もう一度。手元だけで回すなら --local-only")
            return 1

    if _interrupted:   # 見積もり・リモートの確認の間に止められた = レーンを立てない
        return 130
    os.makedirs(opts.log_dir, exist_ok=True)
    runner.sched = Scheduler(units, set(lanes))
    for u in units:
        if u.kind == "control" and not u.can:
            say(f"⚠️ 取れるレーンが無い: {u.project}/{u.profile}/{u.file}(未実行)")
            runner.record(u, "")
    threads = []
    for m in lanes:
        holder = hosts[m] is not None and any(u.crash and m in u.can for u in units)
        t = threading.Thread(target=runner.lane, args=(m, hosts[m], holder), name=m)
        t.start()
        threads.append(t)
    for t in threads:
        while t.is_alive():
            t.join(timeout=1)

    if _interrupted:
        return 130
    for u in runner.sched.pending:   # 取れるレーンが全部閉じた単位
        say(f"⚠️ レーンが閉じて未実行: {u.file if u.kind == 'control' else u.name}")
        if u.kind != "control":
            runner.aux[u.kind] = {"exit": 1, "log": "", "summary": ["未実行(取れるレーンが閉じた)"]}
    with open(opts.plan, "w", encoding="utf-8") as f:
        for row in selected:
            f.write(f"{row[0]}\t{runner.plan_line(row[0])}\n")
    with open(opts.result, "w", encoding="utf-8") as f:
        json.dump(runner.aux, f, ensure_ascii=False)
    return 0


if __name__ == "__main__":
    sys.exit(main())
