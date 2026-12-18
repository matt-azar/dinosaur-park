#!/usr/bin/env python3
"""Read a Godot park as data. Publish only verified, new standalone saves."""
import argparse
import base64
import json
from pathlib import Path
import struct
import subprocess
import tempfile

LIMIT = 64 * 1024 * 1024


def require(ok, what):
    if not ok:
        raise ValueError(what)


def normalize(src):
    v, n = src["version"], src["cells"]
    require(type(v) is int and 2 <= v <= 10, "unsupported save version")
    require(type(n) is int and 16 <= n <= 1024, "invalid island size")
    game, layers, research = src["game"], src["map"], src["research"]
    require(not src.get("exercise") and not src.get("mission"), "scenario save")
    require(1 <= game["day"] <= 1000000 and 0 <= game["day_time"] <= 1, "invalid day")
    require(abs(game["money"]) < 10**14, "invalid balance")
    # The original stores daylight as a fraction and holds it just below
    # one during the reserve's separate four-minute night.
    hz, daylight = 15, 7200
    night = 240 * hz if game.get("reserve", False) else 0
    left = game.get("night_left", 0)
    require(0 <= left <= 240, "invalid night")
    elapsed = min(daylight - 1, round(daylight * game["day_time"]))
    if night and left > 0:
        elapsed = daylight + min(night - 1, round((240 - left) * hz))
    tick = (game["day"] - 1) * (daylight + night) + elapsed
    fee = game.get("entrance_fee", 100 if v <= 3 else 200 if v <= 7 else 300)
    if v <= 3:
        fee *= 2
    if v <= 7:
        fee = (3 * fee + 1) // 2
    prices = [dict(key=k, value=p * (2 if v <= 3 else 1)) for k, p in game.get("prices", {}).items()]
    out = dict(n=n, seed=game.get("seed", -1) % (1 << 64), tick=tick, reserve=game.get("reserve", False),
               open=not game.get("closed", False), money=game["money"], fee=fee, prices=prices,
               child=game.get("child_ticket", .5), senior=game.get("senior_ticket", .75),
               goals=src["events"].get("completed", []), completed=research.get("completed", 0),
               before_studies="studied" not in research, before_tech="unlocked" not in research,
               studied=research.get("studied", []), unlocked=research.get("unlocked", []),
               lab_progress=research.get("lab_progress", 0), lots=[], sites=[], pad=0,
               stock=[], dinos=[], hand=[])
    fossils = research.get("fossils", {})
    genomes = {"edmontosaurus": 1, **research.get("genome", {})}
    out["species"] = [dict(id=k, genome=genomes.get(k, 0), fossils=fossils.get(k, 0))
                      for k in sorted(genomes.keys() | fossils.keys())]
    market = src.get("marketing", {})
    def job(row, key="id"):
        return dict(id=row[key], left=row["left"])
    out.update(visits=game.get("visitors_total", 0), mascot=market.get("mascot", ""),
               known=market.get("known", False), reputation=market.get("reputation", 50),
               mascot_rep=market.get("mascot_rep", 0), opened=market.get("opened", []),
               ready=research.get("ready", []),
               eggs=[job(row, "species") for row in sorted(research.get("eggs", []), key=lambda e: e["left"])],
               digs=[job(row, "site") for row in research.get("expeditions", [])],
               study=job(research["study"]) if research.get("study") else None,
               projects=[job(research[k]) for k in ("project", "project2") if research.get(k)])
    require(not layers.get("broken"), "repair broken fences before importing")
    for key in "path road track track_mid tree bollard bridge rock deck litter fence_h fence_v fence_kind_h fence_kind_v terrain".split():
        count = (n + 1)**2 if key == "terrain" else n * (n + int(key.startswith("fence")))
        floats = key in ("terrain", "litter", "deck", "fence_h", "fence_v")
        size = count * (4 if floats else 1)
        data = src["terrain"] if key == "terrain" else layers.get(key)
        if data is None:
            require(key not in ("path", "tree", "terrain", "fence_h", "fence_v"), "missing " + key)
            data = base64.b64encode(bytes(size)).decode()
        raw = base64.b64decode(data, validate=True)
        require(len(raw) == size, "invalid size for " + key)
        if floats:
            require(all(-100000 <= f <= 100000 for f, in struct.iter_unpack("<f", raw)), "invalid " + key)
        elif key == "rock":
            require(all(not x or (x <= 61 and (x-1) % 8 < 5) for x in raw), "invalid rock")
        else:
            require(max(raw) <= {"tree": 2, "bridge": 255}.get(key, 1), "invalid " + key)
        name = {"track_mid": "mid", "terrain": "heights", "fence_h": "hp_h", "fence_v": "hp_v"}.get(key, key.removeprefix("fence_"))
        out[name] = data
    for x, z, axis in layers.get("gates", []):
        require(0 <= x < n and 0 <= z < n and axis in (0, 1), "invalid gate")
        out["hand"].append(x | z << 12 | axis << 24)
    out["hand"].sort()
    require(len(src["buildings"]) <= 4096 and len(src["dinosaurs"]) <= 4096, "too many records")
    ruins = src.get("wildlife", {}).get("outpost", {})
    by_site = {tuple(s[:3]): s for s in ruins.get("sites", [])}
    for lot, b in enumerate(src["buildings"], 1):
        kind, x, z = b["type"], b["x"], b["z"]
        if (v <= 4 and kind == "entrance") or (v <= 8 and kind in ("maintenance", "ranger_station")):
            kind += "_small"
        wear = max(0, min(100, b.get("customers", 0) - b.get("at_fix", 0)))
        out["lots"].append(dict(kind=kind, x=x, z=z, turn=b.get("rot", 0), broken=b.get("broken", False), wear=wear))
        if kind.startswith("ruin_"):
            site = by_site[kind, x, z]
            px, pz = ruins["pad"]
            out["pad"] = pz*n + px
            part = site[7].replace(" ", "_") or None
            crate = site[5]*n + site[4] if site[4] >= 0 else None
            out["sites"].append(dict(lot=lot, kind=kind[5:], part=part, crate=crate))
    out["garage_read"] = "garage_1" in ruins.get("read", [])
    out["reviews"] = [dict(rating=r["h"], taste=r["t"], thoughts=r.get("thoughts", []),
                           parts={k.lower(): v for k, v in r.get("parts", {}).items()})
                      for r in game.get("feedback", [])[-100:] if isinstance(r, dict) and "t" in r]
    # Zig assigns consecutive resident numbers. Remap parents after removing carcasses.
    live = [d for d in src["dinosaurs"] if not d.get("dead")]
    numbers = {d["number"]: i for i, d in enumerate(live, 1)}
    require(len(numbers) == len(live), "duplicate dinosaur number")
    def family(row):
        return dict(mother=numbers.get(row.get("mother"), 0), sire=numbers.get(row.get("sire"), 0),
                    band=max(0, row.get("band", 0)))
    out["nests"] = []
    for nest in src.get("wildlife", {}).get("nests", []):
        genes = nest["genes"]
        require(all(0 <= nest[k] < n*2 for k in ("x", "z")), "invalid nest")
        out["nests"].append(dict(species=nest["species"], count=nest["eggs"], days=nest["left"],
                                 cell=int(nest["z"]/2)*n + int(nest["x"]/2), **family(nest),
                                 genes=[dict(build=genes[i], pace=genes[i+1], life_factor=genes[i+2])
                                        for i in (0, 3)]))
    for d in live:
        require(all(0 <= d[k] < n*2 for k in ("x", "z")), "invalid dinosaur position")
        animal = {k: d[k] for k in ("species", "x", "z", "male", "heading", "age", "hatched", "build",
                                   "pace", "hunger", "thirst", "health", "sterile", "sick", "growth") if k in d}
        for key, default in dict(heading=0, age=0, hunger=.2, thirst=.2, male=False, build=1, pace=1,
                                 hatched=d.get("growth", 1) < 1).items():
            animal.setdefault(key, default)
        animal.update(family(d), fatigue=d.get("routine", {}).get("fatigue", 0))
        animal["life_factor"] = d.get("life_factor", 1)
        animal["home"] = d.get("home", [-1, -1])
        if not all(0 <= c < n for c in animal["home"]):
            animal["home"] = [int(d[k]/2) for k in ("x", "z")]
        require(all(abs(f) < 1e6 for f in animal.values() if isinstance(f, (float, int))), "invalid animal")
        require(0 <= animal["age"] and .5 <= d.get("genome", 1) <= 1, "invalid age or genome")
        out["dinos"].append(dict(name=d.get("name", ""), genome=d.get("genome", 1), animal=animal))
    for kind, x, z, *_ in src.get("livestock", {}).get("animals", []):
        require(kind in ("pig", "goat") and 0 <= x < n*2 and 0 <= z < n*2, "invalid livestock")
        out["stock"].append(dict(pig=kind == "pig", x=int(x/2), z=int(z/2)))
    require(len(live) + len(out["stock"]) + sum(r["count"] for r in out["nests"]) <= 1500, "animal limit")
    return out


def convert(source, destination, helper, slot=None):
    if slot:
        require(destination.is_dir(), "provide an existing profile directory")
    else:
        require(not destination.exists(), "destination already exists")
    require(source.is_file(), "expected a regular source file")
    with source.open("rb") as f:
        raw = f.read(LIMIT + 1)
    require(len(raw) <= LIMIT, "file exceeds 64 MiB")
    src = json.loads(raw)
    data = normalize(src)
    with tempfile.TemporaryDirectory(dir=destination if slot else destination.parent) as tmp:
        doc = Path(tmp) / "park.json"
        save = Path(tmp) / "verified.save"
        doc.write_text(json.dumps(data, allow_nan=False))
        if slot:
            subprocess.run([helper, doc, destination, slot], check=True)
        else:
            subprocess.run([helper, doc, save], check=True)
            destination.hardlink_to(save)
    print(f"Imported v{src['version']} day {src['game']['day']}  ${data['money']:,}  "
          f"{len(data['lots'])} buildings  {len(data['dinos'])} dinosaurs  {len(data['stock'])} livestock")
    print("New guest, staff and financial history. Animal routines and survival equipment reset.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--helper", type=Path, default=Path(__file__).with_name("import-park"))
    parser.add_argument("--slot", help="create a named manual slot in the destination profile directory")
    args = parser.parse_args()
    try:
        convert(args.source, args.destination, args.helper.resolve(), args.slot)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError, OverflowError,
            RecursionError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Import failed. {error}\n")
