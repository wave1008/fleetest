#!/usr/bin/env python3
# 「起こす前に無かった run ディレクトリ」のうち、profile が自分のもので scenarios/*.json の scenarioID が自分の撃ったクラス
# (クラス / クラス. / クラス@ 始まり)に当たるものの最後(名前順)を1行で出す。無ければ空。並行に戻ってきた別の run を拾わないため
# (heal-verify.sh / fm-verify.sh が使う。Scripts/soak.py の gather と同じ見分け方)。
# 使い方: pick_run.py <runs ディレクトリ> <profile> <クラス>... < 起こす前の run ディレクトリの一覧(stdin・1行1本)
import glob, json, os, sys

runs, profile, classes = sys.argv[1], sys.argv[2], [c.split(".")[0] for c in sys.argv[3:]]
before = {l.strip() for l in sys.stdin if l.strip()}


def matches(sid):
    return any(sid == c or sid.startswith(c + ".") or sid.startswith(c + "@") for c in classes)


found = []
for d in sorted(glob.glob(os.path.join(glob.escape(runs), "*", "*")), key=os.path.basename):
    if d in before or not os.path.isdir(d):
        continue
    try:
        if json.load(open(os.path.join(d, "run.json"))).get("profile") != profile:
            continue
    except (OSError, ValueError):
        continue
    for f in glob.glob(os.path.join(glob.escape(d), "scenarios", "*.json")):
        try:
            if matches(json.load(open(f)).get("scenarioID", "")):
                found.append(d)
                break
        except (OSError, ValueError):
            pass
print(found[-1] if found else "")
