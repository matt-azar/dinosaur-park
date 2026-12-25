#!/usr/bin/env python3
"""Pick and run the checks that cover the files you changed.

  tests/changed.py                  everything that differs from origin/dev
  tests/changed.py --list           say what would run, and why, without running it
  tests/changed.py src/ui/clay.zig  only these files or folders
  tests/changed.py --since HEAD~1   everything that differs from another commit
  tests/changed.py --all-units      every unit test, not only the nearby ones

The checks use a quick Debug build and run side by side. Unit tests come from
the changed file, its folder and every file that imports it. Run
`tests/run_all.sh -q` once before the push that finishes a piece of work: it
runs everything, in the optimized build.
"""
import argparse
import collections
import concurrent.futures
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
CACHE = Path(os.environ.get("PARK_BUILD_DIR") or
             Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "dinopark/engine")

# Which scenario plays the rules in a folder, by path prefix. A change to the
# world, the kernels, the saves or the simulation loop runs all of them.
SCENARIOS = ("year", "visitors", "operations", "island", "park", "construction", "research", "edit", "economy", "commands")
PLAYS = {
    "src/game/economy/": ("economy", "park"),
    "src/game/visitors/": ("visitors", "park"),
    "src/game/staff/": ("operations",),
    "src/game/vehicles/": ("operations",),
    "src/game/buildings/": ("construction", "operations"),
    "src/game/research/": ("research", "park"),
    "src/game/progression/": ("park", "year"),
    "src/game/dinosaurs/": ("construction", "park", "year"),
    "src/game/wildlife/": ("island", "year"),
    "src/game/openings/": ("park", "island"),
    "src/game/simulation/": SCENARIOS,
    "src/world/": SCENARIOS,
    "src/kernels/": SCENARIOS,
    "src/saves/": SCENARIOS,
    "src/core/": SCENARIOS,
    "src/main.zig": SCENARIOS,
    "src/integration/catalog.zig": SCENARIOS,
    "data/game.json": SCENARIOS,
    "data/source.json": SCENARIOS,
    "data/examples/": SCENARIOS,
}

KEYS_NOTE = 'The keyboard comparison did not run. If a key or a player state changed: tests/unit.py "input diff" (about 2 minutes).'


def git(*words):
    return subprocess.run(["git", *words], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def changed_files(since):
    base = git("merge-base", since, "HEAD").strip()
    names = git("diff", "--name-only", "--no-renames", base).split("\n")  # committed, staged and unstaged
    names += git("ls-files", "--others", "--exclude-standard").split("\n")
    return sorted({n for n in names if n})


def importers():
    """Zig file -> the files that import it directly."""
    found = collections.defaultdict(set)
    for path in (ROOT / "src").rglob("*.zig"):
        for name in re.findall(r'@import\("([^"]+\.zig)"\)', path.read_text()):
            target = Path(os.path.normpath(path.parent / name))
            found[target.relative_to(ROOT).as_posix()].add(path.relative_to(ROOT).as_posix())
    return found


def module(path):
    """A source file as the test program and name prefix tests/unit.py knows."""
    if path in ("src/godot/model_slots.zig", "src/godot/terrain_vis.zig"):  # programs of their own
        return "slots:model_slots." if "slots" in path else "cover:terrain_vis."
    for folder, program in (("src/kernels/", "park"), ("src/core/", "core"), ("data/", "content"), ("src/", "game")):
        if path.startswith(folder):
            return f"{program}:{path[len(folder):-len('.zig')].replace('/', '.')}."


class Plan:
    def __init__(self):
        self.checks = {}
        self.notes = []

    def add(self, name, command, why):
        self.checks.setdefault(name, (command, []))[1].append(why)

    def note(self, text):
        if text not in self.notes:
            self.notes.append(text)


def make_plan(files, all_units, work):
    plan = Plan()
    units, scenarios = {}, {}
    whole = None  # why every unit test should run
    keys = False  # and the slow keyboard comparison with them
    imported_by = importers()
    zig = [f for f in files if f.endswith((".zig", ".zon")) and (ROOT / f).exists()]
    if zig:
        plan.add("format", ["zig", "fmt", "--check", *zig], "changed Zig files")
    documents = [f for f in files if f.endswith(".md") and (ROOT / f).exists()]
    if any(not (ROOT / f).exists() for f in files):
        # Something was deleted or moved: a link to it can be anywhere.
        documents = [f for f in git("ls-files", "*.md").split("\n") if f and (ROOT / f).exists()]
    if documents:
        plan.add("links", [sys.executable, "-B", __file__, "--links", *documents], "changed documents or removed files")
    if any(f.endswith(".zig") for f in files):
        # The library lands beside this prefix, not in the checkout's godot/bin.
        plan.add("godot builds", ["zig", "build", "godot", "--cache-dir", str(CACHE / "cache"), "--prefix", str(CACHE / "host-Debug/out")], "the Godot frontend compiles the same Zig files")
    unchecked = []
    for f in files:
        exists = (ROOT / f).exists()
        before = sum(len(why) for _, why in plan.checks.values()) + len(units) + len(scenarios) + len(plan.notes)
        covered = f in units.values() or f in scenarios.values()
        if f in ("build.zig", "build.zig.zon") or f.startswith("tests/fixtures/") or (f.startswith("data/") and not f.endswith((".py", ".md"))):
            whole = whole or f
            covered = keys = True
        if f.startswith("src/kernels/"):
            whole = whole or f  # the whole game stands on these
        if f.startswith(("assets/dave/", "assets/staff/", "tools/speech/")):
            for n in ("game.advisers.", "game.missions.", "game.player.conversation", "game.buildings.rooms", "tests."):
                units.setdefault(f"game:{n}", f)
            covered = True
        if f.endswith(".zig") and f.startswith(("src/", "data/")):
            near = {f} | imported_by[f]
            folder = f.rsplit("/", 1)[0] + "/"
            if folder != "src/":
                near |= {p.relative_to(ROOT).as_posix() for p in (ROOT / folder).glob("*.zig")}
            for n in near:
                if module(n):
                    units.setdefault(module(n), f)
        if f.startswith(("src/ui/", "src/viewer/")):
            units.setdefault("game:integration.ui_diff_test.", f)
        if f.startswith(("src/ui/bindings", "src/view.zig", "src/game/player/", "src/integration/inputdiff", "src/integration/input_diff", "tests/fixtures/inputdiff/")):
            units.setdefault("game:integration.input_diff_test.", f)
        elif f.startswith(("src/ui/", "src/game/", "src/presentation/")):
            plan.note(KEYS_NOTE)
        for prefix, plays in PLAYS.items():
            if f.startswith(prefix):
                for s in plays:
                    scenarios.setdefault(s, f)
        name = Path(f).stem
        if re.fullmatch(r"tests/[a-z_]+\.sh", f) and exists:
            if name in SCENARIOS:
                scenarios.setdefault(name, f)
            elif name in ("run_all", "engine"):
                plan.note("tests/run_all.sh -q is the check for the suite itself.")
        if f == "tests/unit.py":
            whole = whole or f
            keys = True
        if f.endswith(".sh") and exists:
            plan.add(f"syntax {f}", ["bash", "-n", f], f)
        if f.endswith(".py") and exists:
            plan.add(f"syntax {f}", [sys.executable, "-B", "-c", "import ast,sys; ast.parse(open(sys.argv[1]).read())", f], f)
        if f.startswith("data/") and not f.endswith(".md"):
            plan.add("catalog", [sys.executable, "-B", "data/export.py", "--check"], f)
            plan.add("data tools", [sys.executable, "-B", "-m", "unittest", "discover", "-s", "data", "-p", "test_*.py"], f)
        if f.startswith(("data/models.py", "data/model_index", "data/scenery", "assets/models/", "data/targets")):
            plan.add("embedded models", [sys.executable, "-B", "data/models.py", "rebuild", "--check"], f)
            plan.note("If the model pack changed: tools/models.sh --check.")
        if f.startswith(("assets/models/", "assets/fonts/", "assets/sounds/", "assets/licenses/", "tools/resources.sh", "src/integration/pack", "src/integration/resources")):
            plan.add("resources", ["tools/resources.sh", "--check"], f)
        if f.startswith(("src/saves/", "tests/bench/", "tools/bench/convert.sh")):
            plan.add("bench parks", ["tools/bench/convert.sh", "--check", "PARK_EXE"], f)
        if f.startswith("tools/agents/"):
            plan.add("agent tools", [sys.executable, "-B", "-m", "unittest", "discover", "-s", "tools/agents"], f)
        if f.startswith("docs/handoffs/items/"):
            plan.add("claims", ["tools/agents/status.sh", "--check-claims"], f)
        if f.startswith(("godot/", "src/godot")):
            plan.note("Not run here: tests/godot_host.sh covers the Godot frontend, and tests/godot_shader_warm.sh its materials and shaders.")
        if f.startswith(("godot/", "src/godot", "src/presentation/", "src/ui/", "src/viewer/", "assets/")):
            plan.note("Something visible may have changed. Look at it in the game (the park-playtest skill).")
        if f.startswith(("tools/", "tests/")) and not f.startswith(("tools/agents/", "tests/fixtures/")) and f.endswith((".sh", ".py")):
            plan.note(f"Run {f} itself: only its syntax was checked.") if name not in SCENARIOS + ("unit", "engine", "run_all") else None
        if f == "src/web.zig" or f.startswith("src/web/"):
            plan.note("The browser build was not compiled (tools/web.sh).")
        if f == "src/view.zig" or f.startswith("src/viewer/"):
            plan.note("The standalone SDL3 viewer was not compiled (./view).")
        after = sum(len(why) for _, why in plan.checks.values()) + len(units) + len(scenarios) + len(plan.notes)
        if after == before and not covered and not f.endswith((".zig", ".md")):
            unchecked.append(f)
    if unchecked:
        plan.note("No check here covers: " + ", ".join(unchecked[:12]) + (f" and {len(unchecked) - 12} more" if len(unchecked) > 12 else ""))
    if whole or all_units:
        skip = [] if keys or "game:integration.input_diff_test." in units else ["--skip", "input diff"]
        if skip:
            plan.note(KEYS_NOTE)
        plan.add("units", ["tests/unit.py", *skip], whole or "--all-units")
    elif units:
        listing = work / "units"
        listing.write_text("\n".join(sorted(units)))
        sources = sorted(set(units.values()))
        plan.add("units", ["tests/unit.py", "--from", str(listing)], f"{len(units)} test files near " + ", ".join(sources[:4]) + (" and more" if len(sources) > 4 else ""))
    for s, f in scenarios.items():
        plan.add(s, [f"tests/{s}.sh"], f)
    return plan


def check_links(files):
    bad = 0
    for f in files:
        text = re.sub(r"```.*?```|`[^`\n]*`", "", (ROOT / f).read_text(), flags=re.S)
        for target in re.findall(r"\]\(([^)\s]+)\)", text):
            path = target.split("#")[0]
            if not path or re.match(r"[a-z]+:", target):
                continue
            if not (ROOT / f).parent.joinpath(path).exists():
                print(f"{f}: no such file: {target}")
                bad = 1
    return bad


def main():
    if sys.argv[1:2] == ["--links"]:
        return check_links(sys.argv[2:])
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="*", help="files or folders, instead of asking git")
    parser.add_argument("--since", default="origin/dev", metavar="COMMIT")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--all-units", action="store_true")
    parser.add_argument("--jobs", type=int, default=min(os.cpu_count() or 1, 8))
    options = parser.parse_args()
    if not os.environ.get("DINOPARK_HAS_TURN") and not options.list:
        os.execv(ROOT / "tools/turn.sh", ["turn.sh", sys.executable, *sys.orig_argv[1:]])  # one heavy job at a time
    os.environ["PATH"] = f"{Path.home()}/.local/bin:{os.environ['PATH']}"

    if options.paths:
        files = set()
        for p in options.paths:
            path = Path(os.path.abspath(p)).relative_to(ROOT).as_posix()
            if (ROOT / path).is_dir():
                files.update(git("ls-files", "--cached", "--others", "--exclude-standard", path).split("\n"))
            else:
                files.add(path)
        files = sorted(f for f in files if f)
    else:
        files = changed_files(options.since)
    if not files:
        print(f"Nothing differs from {options.since}.")
        return 0

    work = Path(tempfile.mkdtemp(prefix="dinopark-changed."))
    try:
        plan = make_plan(files, options.all_units, work)
        print(f"{len(files)} changed files, {len(plan.checks)} checks")
        for name, (command, why) in plan.checks.items():
            print(f"  {name:18} for {why[0]}" + (f" and {len(why) - 1} more" if len(why) > 1 else ""))
        for note in plan.notes:
            print(f"  note: {note}")
        return 0 if options.list or not plan.checks else run(plan, options.jobs, work)
    finally:
        shutil.rmtree(work)


def run(plan, jobs, work):
    began = time.monotonic()
    environment = dict(os.environ)
    environment.pop("PARK_EXE", None)
    if any(c[0][0].startswith("tests/") and c[0][0].endswith(".sh") or "PARK_EXE" in c[0] or c[0][0] == "tools/resources.sh" for c in plan.checks.values()):
        prefix = CACHE / "cli-Debug"
        built = subprocess.run(["zig", "build", "--cache-dir", CACHE / "cache", "--prefix", prefix], cwd=ROOT)
        if built.returncode:
            print("CHANGED FAIL: the simulator does not build")
            return 1
        # A copy, so a build in another clone cannot swap it halfway.
        environment["PARK_EXE"] = str(shutil.copy(prefix / "bin/park", work / "park"))

    def one(item):
        name, (command, _) = item
        start = time.monotonic()
        words = [environment["PARK_EXE"] if w == "PARK_EXE" else w for w in command]
        if words[0] == "tests/unit.py":
            words[1:1] = ["--jobs", str(jobs)]
        result = subprocess.run(words, cwd=ROOT, env=environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        return name, words, result.returncode, result.stdout, time.monotonic() - start

    failed = []
    with concurrent.futures.ThreadPoolExecutor(max(2, jobs)) as pool:
        for job in concurrent.futures.as_completed([pool.submit(one, i) for i in plan.checks.items()]):
            name, words, code, output, took = job.result()
            last = output.strip().splitlines()[-1:] or [""]
            print(f"{'ok  ' if code == 0 else 'FAIL'} {name:18} {took:5.1f} s  {last[0][:150]}", flush=True)
            if code:
                failed.append(name)
                print("  " + " ".join(map(str, words)) + "\n" + output)
    print(f"CHANGED {'FAIL ' + ', '.join(failed) if failed else 'PASS'} in {time.monotonic() - began:.0f} s")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
