# 回帰の終わりの定期の起動し直し(DR-307)。Scripts/regress.py が使う(既定で有効・--no-restart で止める)。
# 起動してから EVERY 回の回帰(段2まで進んだ回)を通った Simulator / Emulator を、回帰を終えた後に裏で down→up する
# (Simulator 1台のメモリは長く動かすと軽くした効果が消える = 起動 1.5 時間で 9.3〜9.7 GB・約 12 時間で 9.8〜12 GB。12/10 の実測)。守ること:
# - **回帰の所要を延ばさない**: 結果を出し終えてから裏で起こし、regress.py は待たない。次の回帰は開始時にその終わりを待つ(印 MARKER)
#   = 続けて回したときだけ待つ。起動直後の CPU の埋まり(全コア約 1.5 分 → E コア約 3.5 分)を次の回帰の段2と重ねないためでもある
# - **回帰に加わる機械の、回帰の対象のプロファイルの台だけ**: `api start-all-devices --restart-machine` は指定した機械の台を起動し直すだけで、
#   止まっている台を起こさず、指定しない機械へ中継しない(プロファイルには回帰に加わらない機械の台も載る)。使用中の台(run・MCP の印)は
#   止める前の門(DeviceBooter.shutdownOne)が断る
# - **数えるのは台の起動時刻より後に段2を終えた回帰**(`.fleetest/regress/<時刻>/stage2.timed.log` の mtime)。数えの控えを持たない =
#   真っ白での起動し直し・Mac の再起動・他のセッションの起動し直しで自然に0へ戻る。起動時刻は回帰の終わりの machine-state の devices
import json, os, re, shlex, subprocess, time

# 回(プラットフォームごと)。根拠: 最近の回帰は1日 4〜9 回なので 4 回 ≈ 半日(上のメモリの戻り方の観測は 1.5 時間と 12 時間の2点だけ)。
# 仮の値(ユーザー決定 2026-12-10)= machine-state の devices(Simulator のプロセス数・Emulator の RSS)がたまったら見直す。
# Emulator は増え方を測っていないので Simulator の値を借りる(ユーザー決定)
EVERY = {"ios": 4, "android": 4}
WAIT_POLL_SECONDS = 5   # 前の起動し直しの終わりを確かめる間隔。待つのは続けて回したときだけ
PLATFORM_LABEL = {"ios": "Simulator", "android": "Emulator"}


def marker_path(root):
    return os.path.join(root, ".fleetest", "regress-restart.json")


def device_key(device):
    """プロファイルの台と machine-state の台を突き合わせる鍵。iOS は Simulator の名前(= プロファイルの name)、Android は AVD"""
    return device.get("name") if device.get("platform") == "ios" else device.get("avd")


def profile_devices(root, project, profile, platform):
    """機械 → そのプロファイルの台の鍵の集合(有効な仮想の台だけ)。読めなければ {}"""
    try:
        with open(os.path.join(root, "TestProjects", project, "profiles", "runs", f"{profile}.json")) as f:
            devices = json.load(f).get("devices", [])
    except (OSError, ValueError):
        return {}
    found = {}
    for d in devices:
        if d.get("platform") != platform or not d.get("enabled", True) or d.get("kind") == "physical":
            continue
        key = d.get("name") if platform == "ios" else d.get("avd")
        if key:
            found.setdefault(d.get("machine") or "local", set()).add(key)
    return found


COMPLETED = "regress-completed.json"   # 段2まで進み中断しなかった回の印。中身は対象のプラットフォーム


def mark_completed(run_dir, platforms):
    with open(os.path.join(run_dir, COMPLETED), "w") as f:
        json.dump({"platforms": sorted(platforms)}, f)


def finished_runs(regress_dir):
    """数える回帰: (終わりの時刻 = 印の mtime, 対象のプラットフォームの集合)。印の無い回(中断・段1で止まった・この仕組みの前)は数えない"""
    found = []
    try:
        names = os.listdir(regress_dir)
    except OSError:
        return found
    for name in names:
        path = os.path.join(regress_dir, name, COMPLETED)
        try:
            with open(path) as f:
                platforms = set(json.load(f).get("platforms", []))
            found.append((os.path.getmtime(path), platforms))
        except (OSError, ValueError, AttributeError):
            continue
    return found


def end_states(run_dir):
    """機械 → 回帰の終わりの machine-state の行(読めなかった機械は unread の行)"""
    states = {}
    try:
        with open(os.path.join(run_dir, "machine-state.ndjson")) as f:
            for line in f:
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if row.get("stage") == "end":
                    states[row.get("machine")] = row
    except OSError:
        pass
    return states


def decide(fleet_labels, jobs_by_platform, states, finished, every, force):
    """起動し直す機械と、その理由。純関数。
    jobs_by_platform: platform → [(project, profile, {機械: 鍵の集合})](回帰の対象のプロファイル)。
    戻り値: (platform → {機械: (project, profile)}, 行の一覧)。1つの機械はプラットフォームごとに台の最も多いプロファイル1つで起動し直す
    (同じ台を2つのプロファイルで二度起動し直さない)"""
    plan, lines = {}, []
    for platform, jobs in jobs_by_platform.items():
        for machine in fleet_labels:
            candidates = [(len(sets.get(machine, ())), project, profile, sets.get(machine, set()))
                          for project, profile, sets in jobs if sets.get(machine)]
            if not candidates:
                continue
            _, project, profile, keys = max(candidates, key=lambda c: c[0])
            label = f"{machine} の {PLATFORM_LABEL[platform]}"
            state = states.get(machine)
            if state is None or "unread" in state or not isinstance(state.get("devices"), list):
                lines.append(f"{label}: 回帰の終わりの状態を読めなかったので起動し直しません")
                continue
            booted = [d["bootedAt"] for d in state["devices"]
                      if d.get("platform") == platform and device_key(d) in keys and isinstance(d.get("bootedAt"), (int, float))]
            if not booted:
                lines.append(f"{label}: 対象の台が起動していないので数えません")
                continue
            oldest = min(booted)
            count = sum(1 for t, platforms in finished if t >= oldest and platform in platforms)
            limit = every[platform]
            if force or count >= limit:
                plan.setdefault(platform, {})[machine] = (project, profile)
                why = "--restart-devices" if force else f"起動から {count} 回の回帰 ≥ {limit}"
                lines.append(f"{label} {len(booted)} 台を起動し直します({why})")
            else:
                lines.append(f"{label}: 起動から {count} 回の回帰(起動し直すのは {limit} 回から)")
    return plan, lines


def commands(fleetest, plan):
    """起動し直しのコマンド(iOS → Android の順に1本ずつ。Emulator の起動枠はプロセスの中だけなので並べない)。
    同じプロファイルの機械は1本にまとめる(start-all-devices が機械ごとに並列に回す)"""
    cmds = []
    for platform in ("ios", "android"):
        grouped = {}
        for machine, job in sorted(plan.get(platform, {}).items()):
            grouped.setdefault(job, []).append(machine)
        for (project, profile), machines in grouped.items():
            cmds.append([fleetest, "api", "start-all-devices", "--project", project, "--profile", profile,
                         "--restart-machine", *machines])
    return cmds


def start_background(root, run_dir, cmds):
    """裏で順に撃ち、regress.py は待たない(親が終わっても続く = 新しいセッション)。印に pid と開始時刻を残す。
    出力は run_dir/device-restart.log、終わりは device-restart.done(各コマンドの exit)"""
    log = os.path.join(run_dir, "device-restart.log")
    done = os.path.join(run_dir, "device-restart.done")
    script = "; ".join(f"{shlex.join(c)} >> {shlex.quote(log)} 2>&1; echo \"exit=$?\" >> {shlex.quote(done)}" for c in cmds)
    env = {k: v for k, v in os.environ.items() if k not in ("FT_JOB_ID", "FT_JOB_MARKED", "FT_FULL_TEST")}
    proc = subprocess.Popen(["/bin/bash", "-c", script], cwd=root, env=env, start_new_session=True,
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    with open(marker_path(root), "w") as f:
        json.dump({"pid": proc.pid, "startedAt": time.time(), "log": log, "done": done}, f)
    return log


def _alive_since(pid, started_at):
    """pid が生きていて、印を書いた時刻より前に起動したプロセスか(pid の再利用を弾く)"""
    out = subprocess.run(["ps", "-o", "lstart=", "-p", str(pid)], capture_output=True, text=True,
                         env={**os.environ, "LC_ALL": "C"})   # lstart はロケールで書式が変わる
    if out.returncode != 0 or not out.stdout.strip():
        return False
    try:
        began = time.mktime(time.strptime(out.stdout.strip(), "%a %b %d %H:%M:%S %Y"))
    except ValueError:
        return False
    return began <= started_at + 2   # lstart は秒単位。印は Popen の直後に書く


def wait_previous(root):
    """前の回帰が裏で起動し直している間は待つ。待ったら所要を1行言う"""
    try:
        with open(marker_path(root)) as f:
            marker = json.load(f)
    except (OSError, ValueError):
        return
    pid, started_at = marker.get("pid"), marker.get("startedAt")
    if not isinstance(pid, int) or not isinstance(started_at, (int, float)) or not _alive_since(pid, started_at):
        return
    print(f"==> 前の回帰の終わりに始めたデバイスの起動し直しを待ちます(ログ: {os.path.relpath(marker.get('log', ''), root)})")
    began = time.time()
    while _alive_since(pid, started_at):
        time.sleep(WAIT_POLL_SECONDS)
    print(f"   待った時間 {time.time() - began:.0f}s")


def failed_machine(event):
    """api start-all-devices の NDJSON の1件が失敗の知らせなら、その機械の名前。違えば None。
    リモートの失敗と一部の台の失敗は終了コードに出ず、machineFailed か ❌ の log 行にしか出ない。
    中継された log 行には machine の欄が無く、文言の先頭の `[機械]` が名乗り(RemoteDeviceFanout)"""
    if not isinstance(event, dict):
        return None
    machine = event.get("machine")
    if event.get("kind") == "machineFailed":
        return machine or "local"
    message = event.get("message")
    if event.get("kind") != "log" or not isinstance(message, str) or "❌" not in message:
        return None
    relayed = re.match(r"\[([^\]]+)\] ", message)
    return machine or (relayed.group(1) if relayed else "local")


def log_failures(path):
    """起動し直しのログで失敗を知らせた機械(名前順)。読めなければ []"""
    found = set()
    try:
        with open(path, errors="replace") as f:
            for line in f:
                try:
                    machine = failed_machine(json.loads(line))
                except ValueError:
                    continue
                if machine:
                    found.add(machine)
    except OSError:
        pass
    return sorted(found)


def report_previous_failure(root):
    """前の起動し直しの失敗(終了コードが0でない・ログに失敗の知らせがある)を1回だけ言う(裏で走るので誰も見ていない)"""
    path = marker_path(root)
    try:
        with open(path) as f:
            marker = json.load(f)
        if marker.get("reported"):
            return
        with open(marker["done"]) as f:
            codes = [line.strip() for line in f if line.strip()]
    except (OSError, ValueError, KeyError, TypeError):
        return
    machines = log_failures(marker.get("log", ""))
    if machines or any(code != "exit=0" for code in codes):
        where = f"・失敗した機械: {', '.join(machines)}" if machines else ""
        print(f"   ⚠️ 前の回帰の終わりのデバイスの起動し直しに失敗がありました({' '.join(codes)}{where})。"
              f"ログ: {os.path.relpath(marker.get('log', ''), root)}")
    marker["reported"] = True
    with open(path, "w") as f:
        json.dump(marker, f)
