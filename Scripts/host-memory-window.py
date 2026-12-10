#!/usr/bin/env python3
# この Mac のメモリの1分ごとの記録(~/.fleetest/fm-host-memory.ndjson)のうち、引数の時刻(epoch 秒)以降の行をそのまま出す(読むだけ)。
# Scripts/regress.py が回帰の終わりに各マシンで撃ち、回帰の間の推移を run の置き場へ写す(リングは 24 時間で消える)。
# 書き手は FM の常駐プロセス(Sources/FTCore/FMHostMemory.swift。置き換えで書くので読みかけの行は無い)。それが居なかった間は行が無い。
# 出力の契約: 1行1 JSON(元の行の欄のまま)。記録が無い・読めないときは何も出さず exit 0(無いことは regress.py が行数0で言う)。
import json, os, sys


def main():
    since = float(sys.argv[1])
    try:
        with open(os.path.expanduser("~/.fleetest/fm-host-memory.ndjson"), errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return
    for line in lines:
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict) and isinstance(row.get("at"), (int, float)) and row["at"] >= since:
            print(json.dumps(row, ensure_ascii=False))


if __name__ == "__main__":
    main()
