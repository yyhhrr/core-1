"""Check a clean Classic v8 export, including file sizes, coordinates, area semantics and reference integrity."""
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path
from struct import unpack_from, unpack, iter_unpack
from sys import argv

base = Path(argv[1]).resolve()
manifest = {}
flags = Counter()
model_names = {f.name.lower() for f in (base/"vmaps").glob("*.vmo")}
trees, params, refs, counts = {}, {}, defaultdict(set), Counter()
tiles = set()
transports = set()


def require(ok, message):
    if not ok:
        raise ValueError(f"{file}: {message}")


def u(pos):
    return unpack_from("<I", b, pos)[0]


def terrain():
    require(b[:8] == b"MAPSz1.4", "terrain version")
    end = 40
    for i, (off, size) in enumerate(iter_unpack("<II", b[8:40])):
        if not off:
            require(not size, "missing chunk")
            continue
        require(off == end and off+size <= len(b), "chunk bounds")
        end = off+size
        if i == 3:
            require(size == 512, "holes")
            continue
        require(b[off:off+4] == (b"AREA", b"MHGT", b"MLIQ")[i], "chunk type")
        f = b[off+4]
        if i == 0:
            expected = 8 + (0 if f & 1 else 512)
        elif i == 1:
            expected = 16 + 33025 * (0 if f & 1 else 2 if f & 2 else 1 if f & 4 else 4)
        else:
            expected = 16 + (0 if f & 1 else 768) + (0 if f & 2 else 4*b[off+10]*b[off+11])
        require(expected == size, "chunk length")
    require(end == len(b), "terrain trailing bytes")


def collision():
    is_go = file.name == "temp_gameobject_models"
    if not is_go:
        require(b[:8] == b"VMAP_7.0", "collision version")
    if file.suffix == ".vmo":
        require(b[8:12] == b"WMOD", "model")
        return
    total = None
    if file.suffix == ".vmtree":
        require(b[9:13] == b"NODE", "tree")
        pos = 41+4*u(37)
        trees[mid] = u(pos)
        pos += 4+4*trees[mid]
        require(b[pos:pos+4] == b"GOBJ", "tree model list")
        pos += 4
    elif is_go:
        pos = 0
    else:
        total, pos = u(8), 12
    n = 0
    while pos < len(b):
        pos += 4 if is_go else 38 + (24 if u(pos) & 4 else 0)
        size = u(pos)
        pos += 4
        name = b[pos:pos+size].decode("latin1").lower()
        require(0 < size < 500 and "\0" not in name and name+".vmo" in model_names, f"unresolved {name!r}")
        pos += size
        if is_go:
            pos += 24
        else:
            refs[mid].add(u(pos))
            pos += 4
        n += 1
    require(pos == len(b) and (total is None or total == n), "spawn count")


def navigation():
    if file.suffix == ".mmap":
        params[mid] = unpack("<5fII", b)
        return
    magic, dt, version, size, liquid, dm, dv, x, y, layer, _, pc, vc, lc, dc, dvc, dtc, bc, oc, ob = unpack_from("<4sIIII4s14I", b)
    require((magic,dt,version,dm,dv) == (b"PAMM",7,8,b"VAND",7), "tile version")
    require(liquid in (0,1) and pc and vc and pc == dc+oc and ob == dc, "tile counts")
    require(len(b)-20 == size == 100+12*vc+32*pc+16*lc+12*dc+12*dvc+4*dtc+16*bc+36*oc, "payload length")
    off = 120+12*vc
    kinds = Counter((area & 63,flag) for flag,area in iter_unpack("<28xHxB", b[off:off+pc*32]))
    require(kinds.keys() <= {(11,1),(11,5),(10,2),(9,4),(8,8)}, f"unknown area or flag {kinds}")
    flags.update(kinds)
    if file.stem.startswith("go"):
        transports.add(int(file.stem[2:]))
        require(set(kinds) == {(11,1)}, "transport ground")
        return
    require((mid,x,y,layer) not in tiles, "duplicate tile")
    tiles.add((mid,x,y,layer))
    ox,_,oz,w,h,cap,_ = params[mid]
    require(abs((31-int(file.stem[5:]))*w-ox-x*w)<0.1 and abs((31-int(file.stem[3:5]))*h-oz-y*h)<0.1, "grid coordinates")
    counts[mid] += 1
    require(counts[mid] <= cap, "tile capacity")


for folder, check in (("maps",terrain),("vmaps",collision),("mmaps",navigation)):
    for file in sorted((base/folder).iterdir()):
        mid = file.name[:3]
        b = file.read_bytes()
        check()
        manifest[file.relative_to(base).as_posix()] = hashlib.sha256(b).hexdigest()
    print(folder, "OK", flush=True)
require(len(trees) == 43 and set(trees) == set(params) == set(counts), "map IDs")
require(len(list((base/"maps").glob("*.map"))) == 2429, "terrain count for build 5875")
require(all(refs[key] == set(range(n)) for key,n in trees.items()), "tree reference range")
require(transports == {360,455,561,807,808,827,852,1587,2454,3015,3031,3831}, "transport coverage")
require(len(flags) == 5, "missing surface type")
print("tiles", len(tiles), "transports", len(transports), "areas", flags)
print("files", len(manifest))
Path(argv[2]).write_text(json.dumps(manifest, indent=2,sort_keys=True), encoding="utf-8")
