"""Compare identical ClassicCheck queries. Keep both passing and failing coordinates for review."""
from pathlib import Path
from collections import defaultdict
import csv
import sys

root = Path(sys.argv[1])
def read(name):
    with (root / name).open(newline="", encoding="ascii") as f:
        rows = list(csv.DictReader(f))
        res = {int(row["id"]): row for row in rows}
        if not res or len(rows) != len(res):
            raise ValueError(name)
        return res

old, new = read("old.csv"), read("candidate.csv")
coords = [line.split() for line in (root/"routes.txt").read_text().splitlines()]
if old.keys() != new.keys() or len(old) != len(coords):
    raise ValueError("The route sets differ")
stats = defaultdict(lambda: [0]*9)
with (root/"changes.csv").open("w", newline="", encoding="utf-8-sig") as f:
    writer = csv.writer(f)
    writer.writerow("id map start_x start_y start_z end_x end_y end_z old_bot new_bot old_creature new_creature".split())
    for key in sorted(old):
        a, b = old[key], new[key]
        row = coords[key]
        if row[:2] != [a["id"],a["map"]] or a["map"] != b["map"]:
            raise ValueError(key)
        if a != b:
            writer.writerow(row+[a["bot"],b["bot"],a["creature"],b["creature"]])
        for m in (int(a["map"]),-1):
            st = stats[m]
            st[0] += 1
            for j, mode in enumerate(("bot","creature")):
                was, now = a[mode]=="ok", b[mode]=="ok"
                st[1+j*4] += was
                st[2+j*4] += now
                st[3+j*4] += now and not was
                st[4+j*4] += was and not now

with (root/"summary.csv").open("w", newline="", encoding="utf-8-sig") as f:
    writer = csv.writer(f)
    writer.writerow("map samples old_bot new_bot bot_gain bot_loss old_creature new_creature creature_gain creature_loss".split())
    for k in sorted(stats):
        writer.writerow(["ALL" if k==-1 else k]+stats[k])
        if k in (-1,0,1,33,36,189,230,409,429,533):
            print(k, *stats[k])
