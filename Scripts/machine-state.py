#!/usr/bin/env python3
# この Mac の状態を1行の JSON で出す(読むだけ)。回帰の赤をマシンの劣化と切り分ける材料(Scripts/regress.py が開始と終了で記録する)。
# 書き手の台帳 ~/.fleetest/{fm-liveness,video-encoder-liveness}.json を読むだけで、FM もエンコーダも撃たない。
# 欄の契約: 読めない値は欄ごと省く(0 や dead で埋めない)。ageSeconds が大きい観測は古い = 今の状態とは言えない。
# 判定は置かない(「劣化」と言えるのは人が run と突き合わせたときだけ)。
import json, os, re, socket, subprocess, time


def uptime_seconds(now):
    out = subprocess.run(["sysctl", "-n", "kern.boottime"], capture_output=True, text=True)
    match = re.search(r"sec = (\d+)", out.stdout) if out.returncode == 0 else None
    return round(now - int(match.group(1))) if match else None


def ledger(name):
    try:
        with open(os.path.join(os.path.expanduser("~/.fleetest"), name)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def verdict(entry, now):
    if not isinstance(entry, dict) or "state" not in entry or "checkedAt" not in entry:
        return None
    return {"state": entry["state"], "source": entry.get("source"), "ageSeconds": round(now - entry["checkedAt"])}


def sysctl_text(name):
    out = subprocess.run(["sysctl", "-n", name], capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else None


def sysctl_int(name):
    text = sysctl_text(name)
    try:
        return int(text) if text is not None else None
    except ValueError:
        return None


def vm_bytes():
    """vm_stat の空きと圧縮器(圧縮後)のバイト数。ページの大きさは vm_stat の1行目が言う値(Apple Silicon は 16384)"""
    out = subprocess.run(["vm_stat"], capture_output=True, text=True)
    if out.returncode != 0:
        return {}
    page = re.search(r"page size of (\d+) bytes", out.stdout)
    if not page:
        return {}
    found = {}
    for key, label in (("freeBytes", "Pages free"), ("compressedBytes", "Pages occupied by compressor")):
        match = re.search(rf"^{label}:\s+(\d+)\.", out.stdout, re.M)
        if match:
            found[key] = int(match.group(1)) * int(page.group(1))
    return found


def swap_used_bytes():
    """vm.swapusage の used(形は "total = 11264.00M  used = 10474.50M  free = ..."。単位は M = MiB)"""
    text = sysctl_text("vm.swapusage")
    match = re.search(r"used = ([\d.]+)M", text or "")
    return round(float(match.group(1)) * 1024 * 1024) if match else None


def booted_devices():
    """起動中の Simulator(simctl の Booted)と Emulator(qemu のプロセス)の数。読めない側は欄ごと省く"""
    found = {}
    sims = subprocess.run(["xcrun", "simctl", "list", "devices", "booted", "-j"], capture_output=True, text=True, timeout=20)
    if sims.returncode == 0:
        try:
            found["bootedSimulators"] = sum(
                1 for devices in json.loads(sims.stdout).get("devices", {}).values() for d in devices if d.get("state") == "Booted")
        except ValueError:
            pass
    # pgrep は一致なしで 1 を返す(= 0 台)。2 以上は読めなかった
    qemu = subprocess.run(["pgrep", "-f", "qemu-system-"], capture_output=True, text=True)
    if qemu.returncode in (0, 1):
        found["runningEmulators"] = len(qemu.stdout.split())
    return found


def booted_device_details():
    """起動中の各 Simulator(launchd_sim)と Emulator(qemu)の起動時刻。Scripts/regress.py の定期の起動し直し(DR-307)が
    「起動してから何回の回帰を通ったか」を数える材料。Simulator は配下のプロセス数、Emulator は qemu の RSS も載せる
    (どちらも ps だけで取れる = 1台約10秒の footprint は撃たない)。ps が読めなければ欄ごと省く"""
    # LC_ALL=C: lstart はロケールで書式が変わる(日本語は "木 12/10 15:18:06 2026" の4語)。ssh は LANG/LC_* を送る(SendEnv)
    out = subprocess.run(["ps", "-axo", "pid=,ppid=,rss=,lstart=,command="], capture_output=True, text=True,
                         env={**os.environ, "LC_ALL": "C"})
    if out.returncode != 0:
        return None
    rows, children = {}, {}
    for line in out.stdout.splitlines():
        parts = line.split(None, 8)   # lstart は "Thu Dec 10 02:37:01 2026" の5語
        if len(parts) < 9:
            continue
        try:
            pid, ppid, rss = int(parts[0]), int(parts[1]), int(parts[2])
            started = time.mktime(time.strptime(" ".join(parts[3:8]), "%a %b %d %H:%M:%S %Y"))
        except ValueError:
            continue
        rows[pid] = (rss, started, parts[8])
        children.setdefault(ppid, []).append(pid)
    names = {}
    sims = subprocess.run(["xcrun", "simctl", "list", "devices", "booted", "-j"], capture_output=True, text=True, timeout=20)
    if sims.returncode == 0:
        try:
            names = {d["udid"]: d["name"] for devices in json.loads(sims.stdout).get("devices", {}).values() for d in devices}
        except (ValueError, KeyError):
            pass
    found = []
    for pid, (rss, started, command) in rows.items():
        sim = re.search(r"launchd_sim .*CoreSimulator/Devices/([0-9A-F-]{36})/", command)
        if sim:
            count, stack = 0, [pid]
            while stack:
                p = stack.pop()
                count += 1
                stack += children.get(p, [])
            entry = {"platform": "ios", "udid": sim.group(1), "bootedAt": round(started), "processCount": count}
            if sim.group(1) in names:
                entry["name"] = names[sim.group(1)]
            found.append(entry)
            continue
        emu = re.search(r"qemu-system-\S*\s.*-avd (\S+)", command)
        if emu:
            found.append({"platform": "android", "avd": emu.group(1), "bootedAt": round(started), "rssBytes": rss * 1024})
    return sorted(found, key=lambda d: (d["platform"], d.get("name") or d.get("avd") or ""))


def memory_state():
    """メモリの状態(記録だけ。これを合図に止める・待たせる判定は置かない = DR-242)。memorystatus_vm_pressure_level は
    1=通常・2=警告・4=危険、memorystatus_level は利用可能な割合(%)。どれも root 不要"""
    found = {}
    for key, name in (("physicalMemoryBytes", "hw.memsize"), ("memoryPressureLevel", "kern.memorystatus_vm_pressure_level"),
                      ("memoryAvailablePercent", "kern.memorystatus_level")):
        value = sysctl_int(name)
        if value is not None:
            found[key] = value
    found.update(vm_bytes())
    swap = swap_used_bytes()
    if swap is not None:
        found["swapUsedBytes"] = swap
    try:
        found.update(booted_devices())
    except (OSError, subprocess.TimeoutExpired):
        pass
    return found


def main():
    now = time.time()
    state = {"at": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "host": socket.gethostname(), "cpuCount": os.cpu_count()}
    uptime = uptime_seconds(now)
    if uptime is not None:
        state["uptimeSeconds"] = uptime
    try:
        state["load1"], state["load5"], _ = [round(v, 1) for v in os.getloadavg()]
    except OSError:
        pass
    fm = ledger("fm-liveness.json") or {}
    for key in ("text", "vision"):
        found = verdict(fm.get(key), now)
        if found:
            state[f"fm{key.capitalize()}"] = found
    encoder = verdict(ledger("video-encoder-liveness.json"), now)
    if encoder:
        state["videoEncoder"] = encoder
    state.update(memory_state())
    try:
        devices = booted_device_details()
    except (OSError, subprocess.TimeoutExpired):
        devices = None
    if devices is not None:
        state["devices"] = devices
    print(json.dumps(state, ensure_ascii=False))


if __name__ == "__main__":
    main()
