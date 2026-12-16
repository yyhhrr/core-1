"""Collect short walking segments from the Classic playerbot SQL dump, without importing it."""
from pathlib import Path
import sys
from collections import Counter
from math import dist

links = set()
pairs = set()
section = ""
prev = None
for line in Path(sys.argv[1]).open(encoding="utf-8-sig", errors="replace"):
    if line.startswith("INSERT INTO"):
        section = line.split(chr(96))[1]
    if not line.startswith("\t(") or section not in ("ai_playerbot_travelnode_link","ai_playerbot_travelnode_path"):
        continue
    fields = line.strip().strip("(),;").split(", ")
    key = int(fields[0]), int(fields[1])
    if section == "ai_playerbot_travelnode_link":
        if int(fields[2]) == 1:
            links.add(key)
    elif key in links:
        nr, mid = map(int,fields[2:4])
        point = tuple(map(float,fields[4:7]))
        if prev and prev[:3] == (key,nr-1,mid) and 5 <= dist(point,prev[3]) <= 90:
            pairs.add((mid,*prev[3],*point))
        prev = (key,nr,mid,point)

# Deterministic sample, keeping all less common dungeon segments.
from random import Random
rng = Random(5875)
counts = Counter()
rows = sorted(pairs)
rng.shuffle(rows)
sample = []
for row in rows:
    if counts[row[0]] >= 12000:
        continue
    sample.append(row)
    counts[row[0]] += 1
if not sample:
    raise ValueError("No walking segments found")
with Path(sys.argv[2]).open("w",encoding="ascii") as out:
    for n,row in enumerate(sorted(sample)):
        print(n,*row,file=out)
print("routes",len(sample),counts)
