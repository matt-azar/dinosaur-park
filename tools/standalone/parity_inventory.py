#!/usr/bin/env python3
"""Rebuild the searchable, source-pinned Dinosaur Park comparison. No play verdicts."""
import argparse
import ast
from collections import Counter, defaultdict
import io
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
FIX = ROOT / "tests/fixtures/parity"
MANIFEST = FIX.with_suffix(".json")
GAME = "scripts/game.gd"
RUNNER = "tools/test/run_all.sh"
SOURCE = "data/source.json"
STATUSES = {"mapped", "different", "unlocated", "deliberate"}


def git(*args, data=None):
    return subprocess.check_output(["git", *args], input=data, cwd=ROOT)


class Tree:
    """Read the named revisions even if a teammate is editing the working tree."""
    def __init__(self, rev):
        if not re.fullmatch("[a-f0-9]{40}", rev):
            raise ValueError("Expected a pinned commit")
        self.rev = rev
        self.files = {}
        for entry in git("ls-tree", "-rz", rev).decode().split("\0"):
            if entry:
                meta, name = entry.split("\t", 1)
                self.files[name] = meta.split()[2]
        self.text = {}

    def read(self, paths):
        keys = sorted(set(paths) - self.text.keys())
        if not keys:
            return
        stream = io.BytesIO(git("cat-file", "--batch",
                                data="".join(self.files[k] + "\n" for k in keys).encode()))
        for key in keys:
            oid, kind, size = stream.readline().split()
            if oid.decode() != self.files[key] or kind != b"blob":
                raise ValueError(f"Bad Git object for {key}")
            self.text[key] = stream.read(int(size)).decode()
            stream.read(1)

    def locations(self, anchors):
        for anchor in anchors.split():
            path, _, line = anchor.rpartition(":")
            if path not in self.files or not line.isdecimal() or int(line) < 1:
                raise ValueError(f"Invalid source anchor {anchor} at {self.rev[:8]}")
            yield path, int(line)


def by_key(rows, name):
    result = {}
    for key, value in rows:
        if key in result:
            raise ValueError(f"Duplicate {name} {key}")
        result[key] = value
    return result


def row(group, name, detail, old="", new="", status="", route="", key=""):
    return dict(group=group, name=name, detail=detail, godot=old, zig=new,
                status=status, route=route, id=key)


def features(old, new, routes):
    cases = []
    for path in sorted(FIX.glob("*.psv")):
        for n, line in enumerate(path.read_text().splitlines(), 1):
            if not line.strip():
                continue
            fields = [s.strip() for s in line.split("|")]
            if len(fields) != 7 or not all(fields):
                raise ValueError(f"{path.name}:{n} needs seven fields")
            key, route, name, before, after, state, check = fields
            if (not re.fullmatch("[a-z0-9]+(?:-[a-z0-9]+)*", key) or route not in routes
                    or state not in STATUSES or (after == "-") != (state == "unlocated")):
                raise ValueError(f"Invalid feature {path.name}:{n} {key}")
            cases.append(row("Features", name, check, before, after if after != "-" else "",
                             state, route, key))
    by_key(((r["id"], r) for r in cases), "feature")
    for tree, side in [(old, "godot"), (new, "zig")]:
        links = {loc for r in cases for loc in tree.locations(r[side])}
        tree.read(p for p, _ in links)
        lines = {p: tree.text[p].splitlines() for p in {path for path, _ in links}}
        for p, n in links:
            if n > len(lines[p]) or not lines[p][n - 1].strip():
                raise ValueError(f"Empty or missing line in {p}:{n}")
    return cases


def commands(text, routes):
    assignments = []
    for line in (FIX / "commands.txt").read_text().splitlines():
        route, *names = line.split()
        if route not in routes:
            raise ValueError(f"Unknown route {route}")
        assignments.extend((name, route) for name in names)
    owners = by_key(assignments, "command")
    found = []
    inside = False
    for i, line in enumerate(text.splitlines(), 1):
        if line in ("TESTS='", "'"):
            inside = line == "TESTS='"
        elif inside or line.strip().startswith('TESTS+="'):
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            name, flags = line.split('TESTS+="')[-1].split("|", 1)
            name = name.strip()
            found.append((name, row("Godot runs", name, flags.strip(), f"{RUNNER}:{i}",
                                    route=owners.get(name, ""))))
    jobs = by_key(found, "runner name")
    if jobs.keys() != owners.keys():
        raise ValueError(f"Runner assignment mismatch {sorted(jobs.keys() ^ owners.keys())}")
    return list(jobs.values())


def constant(text, key):
    """Only the literal tables in the pinned GDScript. Never execute source."""
    m = re.search(rf"^const {key}\b[^=\n]*=[ \t]*(.*)", text, re.M)
    if not m:
        raise ValueError(f"Expected constant {key}")
    raw = m[1].split("#")[0].rstrip()
    if raw in ("{", "["):
        end = "}" if raw == "{" else "]"
        raw = text[m.start(1):text.index("\n" + end, m.end()) + 2]
    # These constructors encode numeric tuples. Preserve strings verbatim.
    def value(node):
        if isinstance(node, ast.Dict):
            return by_key(((value(k), value(v)) for k, v in zip(node.keys, node.values)), key)
        if isinstance(node, ast.List):
            return [value(x) for x in node.elts]
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id in ("Vector2i", "Vector2", "Color"):
            return [value(x) for x in node.args]
        if isinstance(node, ast.Name):
            return {"true": True, "false": False}[node.id]
        if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Div):
            return value(node.left) / value(node.right)
        return ast.literal_eval(node)
    return value(ast.parse(raw, mode="eval").body)


def locate(text, path, token, start=""):
    pos = text.index(token, text.index(start))
    return f"{path}:{text.count(chr(10), 0, pos) + 1}"


def reference_data(old):
    """Normalize only structural conversions used in data/source.json."""
    game = old.text[GAME]
    for name in ("species", "buildings", "dig_sites", "paleo", "tech"):
        for key, fields in constant(game, name.upper()).items():
            if name == "dig_sites":
                fields["species"] = [{"id": k, "weight": w} for k, w in fields["species"].items()]
            yield name, key, fields, locate(game, GAME, f'"{key}":', "const " + name.upper())
    for entry in constant(game, "OBJECTIVES"):
        key = entry.pop("id")
        yield "objectives", key, entry, locate(game, GAME, f'"{key}"', "const OBJECTIVES")
    modes = {k: constant(game, k) for k in ("PARK", "EXERCISE", "RESERVE", "MISSION")}
    for key, flags in re.findall(r'^\s*&"(\w+)": ([A-Z| ]+),', game, re.M):
        mask = 0
        for mode in flags.split("|"):
            mask |= modes[mode.strip()]
        yield "rules", key, dict(modes=mask), locate(game, GAME, f'&"{key}"')
    for key in re.findall(r"^const (\w+)", game.split("const SPECIES")[0], re.M):
        if key == "MAP_SIZE_NAMES":
            continue
        if key == "FEE_ANCHOR" and "const FEE_ANCHOR := float(START_FEE)" not in game:
            raise ValueError("Check the ticket price anchor")
        val = constant(game, "START_FEE" if key == "FEE_ANCHOR" else key)
        yield "settings", key.lower(), val, locate(game, GAME, "const " + key)
    groups = {
        "staff": ("staff", "guards_on_foot lodge_rent staff_per_room commute_cost"),
        "wildlife": ("wildlife", "chase hunt_rest ceiling genome_life_low"),
        "research": ("research", "eggs_per_hatchery max_expeditions study_lab_gain study_labs_max"),
        "visitors": ("park_sim", "base_cap cap_per_wow base_rate rate_per_wow variety_bonus extra_draw ease_from ease_span"),
        "weather": ("events", "storm_chance storm_gap_days first_storm_day shower_max severe_min cloudy_chance cloudy_swing"),
        "season": ("season", "days swing"),
    }
    for name, (stem, keys) in groups.items():
        path = f"scripts/{stem}.gd"
        text = old.text[path]
        for key in keys.split():
            yield name, key, constant(text, key.upper()), locate(text, path, "const " + key.upper())
    path = "scripts/staff.gd"
    staff = old.text[path]
    for key, count in (constant(staff, "CREW") | constant(staff, "WALKERS")).items():
        fields = dict(count=count, wage=constant(staff, "WAGES").get(key),
                      permanent=key in constant(staff, "PERMANENT"),
                      unique=key in constant(staff, "ONE_PER_PARK"))
        yield "posts", key, fields, locate(staff, path, f'"{key}":')
    path, model = "scripts/wildlife.gd", "scripts/entities/dino_model.gd"
    eco = constant(old.text[path], "ECO")
    body = constant(old.text[model], "BODY")
    for key, species in constant(game, "SPECIES").items():
        name = species["model"]
        links = [locate(old.text[path], path, f'"{key}":', "const ECO"),
                 locate(old.text[model], model, f'"{name}":', "const BODY")]
        yield "profiles", key, dict(life=eco[key]["life"], body=body[name]), " ".join(links)


def catalog(old, new):
    before = by_key((((g, k), (v, loc)) for g, k, v, loc in reference_data(old)), "reference row")
    text = new.text[SOURCE]
    data = json.loads(text)
    simulation = data.pop("simulation")
    del data["version"]

    def records():
        for group, things in (data | simulation).items():
            start = f'"{group}": ' + ("[" if isinstance(things, list) else "{")
            if isinstance(things, list):
                for item in things:
                    key = item.pop("id")
                    yield (group, key), (item, locate(text, SOURCE, f'"id": "{key}"', start))
            else:
                for key, fields in things.items():
                    yield (group, key), (fields, locate(text, SOURCE, f'"{key}":', start))
    after = by_key(records(), "current row")
    for g, k in sorted(before.keys() | after.keys()):
        a, ga = before.get((g, k), (None, ""))
        b, zb = after.get((g, k), (None, ""))
        same = a == b and bool(ga and zb)
        detail = json.dumps(a, ensure_ascii=False)
        if not same:
            detail = "Godot " + detail + " · Zig " + json.dumps(b, ensure_ascii=False)
        yield row("Catalog", f"{g} / {k}", detail, ga, zb, "same data" if same else "data delta")



# SDL scancodes used in the shipped bindings, normalized to Godot key names.
SCAN = {57: "CAPSLOCK", 74: "HOME", 75: "PAGEUP", 78: "PAGEDOWN", 79: "RIGHT",
        80: "LEFT", 81: "DOWN", 82: "UP", 86: "KP_SUBTRACT", 87: "KP_ADD",
        88: "KP_ENTER", **{57 + n: f"F{n}" for n in range(1, 13)}}


def binding_keys(text, browser=False):
    keys = []
    raw = text.split(".defaults = .{ ")[1].split(" }")[0]
    names = {"8": "BACKSPACE", "127": "DELETE", "' '": "SPACE", r"'\t'": "TAB",
             r"'\r'": "ENTER", "'='": "EQUAL", "'-'": "MINUS"}
    for key in raw.split(", "):
        if key == "if (browser) 0 else ctrl":
            key = "0" if browser else "ctrl"
        if key.startswith("scan + "):
            keys.append(SCAN[int(key[7:])])
        elif key != "0":
            keys.append(names.get(key, key.strip("'").upper()))
    return keys


def control_detail(a, b):
    if not b:
        return a, "Godot only"
    desk, web = binding_keys(b), binding_keys(b, True)
    aliases = {"foot": "walk wild", "player": "walk wild drive fly", "all": "park walk wild drive fly"}
    contexts = []
    for scope in b.split(".scope = ")[1].split(",")[0].split(" | "):
        contexts.extend(aliases.get(scope, scope).split())
    current = b.split('"')[1] + " · " + ", ".join(contexts) + " · " + " or ".join(desk)
    if desk != web:
        current += " · Web " + " or ".join(web)
    if not a:
        return current, "Zig only"
    title, scopes, defaults, *mouse = ast.literal_eval(re.sub(
        r"\b(?:KEY_|MOUSE_BUTTON_)([A-Z0-9_]+)", r'"\1"', a))
    previous = title + " · " + ", ".join(scopes) + " · " + " or ".join(defaults)
    if mouse:
        previous += " · mouse " + mouse[0]
    same = set(scopes) == set(contexts) and defaults == desk == web
    return f"Godot  {previous}\nZig  {current}", "same key set" if same else "binding delta"


def statement(lines, first):
    """Include continued check expressions and their player-readable messages."""
    depth = 0
    pieces = []
    for line in lines[first:first + 32]:
        part = line.strip()
        if not part or part.startswith("#"):
            continue
        pieces.append(part)
        code = re.sub(r'''"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|#.*''', "", part)
        depth += code.count("(") - code.count(")")
        if depth <= 0 and not code.endswith("\\"):
            break
    return " ".join(pieces)


def controls(old, new):
    gd, zig = "scripts/keys.gd", "src/ui/bindings.zig"
    actions = old.text[gd].split("const ACTIONS := {")[1].split("\n}")[0]
    legacy = by_key(re.findall(r'^\s*"(\w+)": (\[.+\]),', actions, re.M), "Godot action")
    current = by_key(re.findall(r'^\s*\.(\w+) = (\.\{ \.title = .+\}),', new.text[zig], re.M),
                     "Zig binding")
    if len(legacy) != actions.count('": [') or len(current) != new.text[zig].count(".defaults = .{"):
        raise ValueError("Unparsed binding")
    for action in sorted(legacy.keys() | current.keys()):
        a, b = legacy.get(action), current.get(action)
        detail, state = control_detail(a, b)
        yield row("Controls", action, detail,
                  locate(old.text[gd], gd, f'"{action}": [') if a else "",
                  locate(new.text[zig], zig, f".{action} = .{{ .title") if b else "",
                  state, "camera-hud")


def medals(old, new):
    gd, zig = "scripts/achievements.gd", "src/game/progression/achievements.zig"
    text = old.text[gd]
    before = {}
    for line, s in enumerate(text.splitlines(), 1):
        if not s.startswith('\t{"id":'):
            continue
        entry = json.loads(s.rstrip(",").split("   #")[0].rstrip(",").replace(": SECRET,", ': "moby",'))
        if entry["id"] == "species":
            for key, fields in constant(old.text[GAME], "SPECIES").items():
                before[key] = (fields["name"], line)
        else:
            before[entry["id"]] = (entry["title"], line)
    after = by_key(((key, (title, i)) for i, s in enumerate(new.text[zig].splitlines(), 1)
                    for key, title in re.findall(r'\.id = \.(\w+), \.title = "([^"]+)"', s)), "award")
    for key in sorted(before.keys() | after.keys()):
        a, ga = before.get(key, ("", 0))
        b, zb = after.get(key, ("", 0))
        yield row("Awards", key, f"Godot {a} · Zig {b}. Check the trigger, notification and profile after restart.",
                  f"{gd}:{ga}" if ga else "", f"{zig}:{zb}" if zb else "",
                  "same title" if a == b else "title delta", "win-retry")


def assets(old, new):
    for path in sorted(old.files.keys() | new.files.keys()):
        if not path.startswith("assets/") or path.endswith((".import", ".uid")):
            continue
        a, b = old.files.get(path), new.files.get(path)
        state = ("same blob" if a == b else "changed blob" if a and b
                 else "Godot path only" if a else "Zig path only")
        yield row("Assets", path, f"Git object  {a or '—'}  /  {b or '—'}",
                  path if a else "", path if b else "", state)


def symbols(old, new, cases, routes):
    scripts = {f"scripts/{s}_test.gd": key for key, r in routes.items() for s in r["tests"]}
    expected = {p for p in old.files if p.startswith("scripts/") and p.endswith("_test.gd")}
    if expected != scripts.keys() or len(expected) != sum(len(r["tests"]) for r in routes.values()):
        raise ValueError("Each Godot test script needs exactly one owner")
    helpers = []
    for assignment in (FIX / "embedded.txt").read_text().splitlines():
        stem, key, *methods = assignment.split()
        if key not in routes:
            raise ValueError(f"Invalid embedded test route {key}")
        helpers.extend(((f"scripts/{stem}.gd", name), key) for name in methods)
    embedded = by_key(helpers, "embedded test method")
    grouped = defaultdict(set)
    for c in cases:
        for path, _ in old.locations(c["godot"]):
            grouped[path].add(c["id"])
    for path in sorted(old.files):
        if path.startswith("scripts/") and path.endswith(".gd"):
            owner = route = scripts.get(path, "")
            name = ""
            lines = old.text[path].splitlines()
            for i, line in enumerate(lines, 1):
                fn = re.match(r"^(?:static )?func (\w+)\(", line)
                if fn:
                    name = fn[1]
                    test = owner or path.endswith("guest_tests.gd") or re.search(r"(^|_)test(_|$)", name)
                    route = owner
                    if test and not owner:
                        route = embedded.pop((path, name))
                    yield row("Godot test methods" if test else "Godot methods", name, path,
                              f"{path}:{i}", route=route)
                elif not line.lstrip().startswith("#") and re.search(
                    r'^\s*(?:_?check|check\.call|_expect|_fail|_same|assert)\(|\b(?:failures|errors)\.append\(|"FAIL\b', line
                ):
                    yield row("Check sites", name or path, statement(lines, i - 1), f"{path}:{i}", route=route)
            if owner:
                yield row("Reference files", path, "Assigned test script", path, status="test", route=owner)
                continue
        elif not (path.startswith(("native/src/", "scenes/", "shaders/")) and
                  not path.endswith(".uid") or path in ("project.godot", "export_presets.cfg", "play")):
            continue
        keys = sorted(grouped[path])
        yield row("Reference files", path, " ".join(keys) or "No direct feature link",
                  path, status="linked" if keys else "unlinked")

    if embedded:
        raise ValueError(f"Unknown embedded test methods {sorted(embedded)}")
    for path, text in sorted(new.text.items()):
        if not path.endswith(".zig") or not path.startswith(("src/", "data/")):
            continue
        for i, line in enumerate(text.splitlines(), 1):
            test = re.match(r'^\s*test\s+"(.*)"\s*\{', line)
            viewer = re.match(r"^\s*fn (\w+Test)\(", line) if path == "src/view.zig" else None
            if re.match(r'^\s*test\s*\{', line):
                yield row("Zig test declarations", "Unnamed block", path, new=f"{path}:{i}", status="anonymous")
            if test or viewer:
                yield row("Zig test declarations", (test or viewer)[1], path, new=f"{path}:{i}",
                          status="unit" if test else "viewer")
    for path in sorted(new.files):
        if path.startswith("tests/") and path.endswith((".sh", ".mjs")):
            yield row("Zig test declarations", path, "Integration or host script", new=path, status="script")


def speech(old, new):
    path = "assets/speech/index.json"
    def bank(tree):
        tree.read([path])
        text = tree.text[path]
        lines = json.loads(text)["lines"]
        for key, entry in lines.items():
            for voice in entry["voices"]:
                if f"assets/speech/{voice}/{key}.ogg" not in tree.files:
                    raise ValueError(f"Missing speech clip {voice}/{key} at {tree.rev[:8]}")
        return lines
    a, b = bank(old), bank(new)
    for key in sorted(a.keys() | b.keys()):
        body = a.get(key, b.get(key))
        detail = f"{body['group']} · {body['text']} · {', '.join(body['voices'])}"
        yield row("Speech", key, detail,
                  locate(old.text[path], path, f'"{key}":', '"lines":') if key in a else "",
                  locate(new.text[path], path, f'"{key}":', '"lines":') if key in b else "",
                  "same entry" if a.get(key) == b.get(key) else "index delta")


def prior_runs(jobs):
    records = []
    for line in (FIX / "item-123.sha256").read_text().splitlines():
        match = re.fullmatch(r"([a-f0-9]{64})  original/([a-z-]+)/([\w-]+)\.log", line)
        if not match:
            raise ValueError("Invalid item-123 log digest")
        digest, route, name = match.groups()
        records.append((name, (route, digest)))
    logged = by_key(records, "historical run")
    if len(logged) != 115 or logged.keys() - {j["name"] for j in jobs}:
        raise ValueError("Expected the 115 archived item-123 runs")
    for job in jobs:
        entry = logged.get(job["name"])
        job["status"] = "prior Godot log" if entry else "no prior log"
        if entry:
            route, digest = entry
            job["detail"] += f" · item-123 / {route} · SHA-256 {digest}"


def journeys(new, routes):
    path = "docs/handoffs/paired-recovery.md"
    new.read([path])
    history = {}
    for i, line in enumerate(new.text[path].splitlines(), 1):
        if line.startswith("| "):
            parts = [p.strip() for p in line.strip("|").split("|")]
            if parts[0] in routes:
                history[parts[0]] = (parts[1], parts[2], i)
    for key, route in routes.items():
        previous, todo, i = history[key]
        detail = (f"{route['play']} {route['check']}\n\nPrevious observations · {previous}"
                  f"\n\nStill to compare · {todo}\n\nEvidence · {', '.join(route['evidence'])}")
        yield row("Journeys", key, detail, new=f"{path}:{i}", status="open", route=key)


def build():
    manifest = json.loads(MANIFEST.read_text())
    routes = by_key(((r["id"], r) for r in manifest["routes"]), "route")
    old = Tree(manifest["reference"])
    new = Tree((FIX / "revision.txt").read_text().strip())
    old.read([RUNNER] + [p for p in old.files if p.startswith("scripts/") and p.endswith(".gd")])
    new.read([SOURCE] + [p for p in new.files if p.startswith(("src/", "data/")) and p.endswith(".zig")])
    cases = features(old, new, routes)
    jobs = commands(old.text[RUNNER], routes)
    prior_runs(jobs)
    rows = cases + list(journeys(new, routes)) + jobs
    rows.extend(catalog(old, new))
    rows.extend(controls(old, new))
    rows.extend(medals(old, new))
    rows.extend(symbols(old, new, cases, routes))
    rows.extend(speech(old, new))
    rows.extend(assets(old, new))
    return dict(godot=old.rev, zig=new.rev, routes=routes, rows=rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--html", type=Path, help="Write a standalone search and review page")
    parser.add_argument("--json", type=Path, help="Write the full machine-readable index")
    parser.add_argument("--drift", action="store_true", help="Also fail if the checkout moved beyond the pinned game files")
    opts = parser.parse_args()
    result = build()
    rows = result["rows"]
    print(f"Godot 0.3.1 {result['godot'][:10]} vs Dinosaur Park {result['zig'][:10]} · inventory only")
    for group, n in Counter(r["group"] for r in rows).items():
        states = Counter(r["status"] for r in rows if r["group"] == group and r["status"])
        print(group, n, " ".join(f"{k}={v}" for k, v in sorted(states.items())))
    missing = [r["name"] for r in rows if r["status"] == "unlinked"]
    cases = Counter(r["route"] for r in rows if r["group"] == "Features")
    for key in result["routes"]:
        print(f"{key:20} {cases[key]:3} features · open")
    if opts.json:
        opts.json.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    if opts.html:
        template = Path(__file__).with_name("parity_report.html").read_text()
        payload = json.dumps(result, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c")
        opts.html.write_text(template.replace("/*INVENTORY*/", payload))
    if missing:
        print("Unlinked:", *missing)
    if opts.drift:
        changed = git("diff", "--name-only", result["zig"], "--", "src", "data", "assets",
                      "build.zig", "build.zig.zon", "play", "view", "tests/*.sh", "tests/*.mjs",
                      "tools/view.sh", "tools/standalone/web", "tools/standalone/release.py").decode()
        if changed:
            print("Recheck pinned inventory against changed files:\n" + changed)
            return 1
    return int(bool(missing or result["routes"].keys() - cases.keys()))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Inventory failed. {error}")
