#!/usr/bin/env python3
"""Did a change move the balance of a reserve, or is it chance?

  tools/balance/reserve.py                 dev where you branched, against this checkout with its edits
  tools/balance/reserve.py BASE [NEW]      two commits ("." is this checkout with its edits)
  tools/balance/reserve.py --store         only make the "before" result of origin/dev, for others to reuse
  tools/balance/reserve.py --same [REV]    one build against itself: what chance alone looks like

Each side plays the same 24 islands twice, with two different runs of luck,
for 12.5 game days with no player. A side that has been played before, by
anyone, is read from the store instead of built and played again. The store is
keyed by the code and data that decide the result, so a commit that only
touches documents reuses the one before it.

Columns: the mean of one reserve before and after, the change, and `chance`,
how far two sets of runs of the same unchanged build are apart in 19 cases out
of 20. CHANGED is beyond three standard errors, `maybe` beyond two. About one
row in twenty says `maybe` when nothing changed, so confirm those on
fresh islands with --first-island 25. See docs/balance-runs.md.
"""
import argparse
import collections
import concurrent.futures
import hashlib
import inspect
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
LOCAL = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "dinopark-balance"
SHARED = Path("/mnt/project-files/")
STORE = Path(os.environ.get("PARK_BALANCE_STORE") or (SHARED / "balance" if SHARED.is_dir() else LOCAL / "store"))
# What decides a result. The rest of the tree cannot reach the simulator.
INPUTS = ("src", "data", "build.zig", "build.zig.zon")
# Rows shown even when they did not move, in this order.
MAIN = ("carnivores", "herbivores", "livestock", "born", "died", "killed", "starved", "thirst", "old_age", "hunts", "meals", "drinks")


def git(*words, **more):
    return subprocess.run(["git", *words], cwd=ROOT, check=True, capture_output=True, text=True, **more).stdout.strip()


class Side:
    """One version of the game, and its results by "island/luck"."""

    def __init__(self, revision, options):
        self.options = options
        if revision == ".":
            # A tree of the checkout as it is, made in a scratch index so the
            # real one and its staged files stay as they are.
            with tempfile.TemporaryDirectory() as scratch:
                env = dict(os.environ, GIT_INDEX_FILE=f"{scratch}/index")
                git("read-tree", "HEAD", env=env)
                git("add", "-A", "--", *INPUTS, env=env)
                self.tree = git("write-tree", env=env)
            self.label = f"this checkout ({git('rev-parse', '--short=8', 'HEAD')} and its edits)"
        else:
            self.tree = git("rev-parse", "--verify", f"{revision}^{{tree}}")
            self.label = git("log", "-1", "--format=%h %s", revision)[:80]
        parts = [git("rev-parse", f"{self.tree}:{name}") for name in INPUTS]
        # How a result is measured counts too.
        parts += [inspect.getsource(measure), inspect.getsource(Side.one), subprocess.run(["zig", "version"], capture_output=True, text=True, check=True).stdout]
        parts += [options.size, options.stock, options.ticks]
        if options.probe:
            parts.append(Path(options.probe).read_text())
        self.key = hashlib.sha256("\n".join(map(str, parts)).encode()).hexdigest()[:16]
        self.file = STORE / f"reserve-{self.key}.json"
        self.results = self.stored()

    def stored(self):
        try:
            return json.loads(self.file.read_text())["results"]
        except (OSError, ValueError, KeyError):
            return {}

    def save(self):
        STORE.mkdir(parents=True, exist_ok=True)
        # Someone else may have added islands meanwhile.
        self.results = self.stored() | self.results
        o = self.options
        text = json.dumps({"label": self.label, "size": o.size, "stock": o.stock, "ticks": o.ticks,
                           "made": time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime()), "results": self.results}, sort_keys=True)
        with tempfile.NamedTemporaryFile("w", dir=STORE, suffix=".new", delete=False) as scratch:
            scratch.write(text)
        os.chmod(scratch.name, 0o644)
        os.replace(scratch.name, self.file)

    def build(self):
        home = LOCAL / "builds" / self.key
        for old in (LOCAL / "builds").glob("*/bin/park"):  # results stay stored, builds need not
            if time.time() - old.stat().st_mtime > 3 * 86400:
                shutil.rmtree(old.parents[1], ignore_errors=True)
        exe = home / "bin/park"
        if exe.exists():
            os.utime(exe)
            return exe
        began = time.monotonic()
        with tempfile.TemporaryDirectory(prefix="dinopark-balance.") as scratch:
            archive = subprocess.Popen(["git", "archive", self.tree, *INPUTS], cwd=ROOT, stdout=subprocess.PIPE)
            subprocess.run(["tar", "x", "-C", scratch], stdin=archive.stdout, check=True)
            if archive.wait():
                raise SystemExit("git archive failed")
            if self.options.probe:
                subprocess.run([sys.executable, "-B", self.options.probe, scratch], check=True)
            subprocess.run(["zig", "build", "-Doptimize=ReleaseSafe", "--cache-dir", f"{scratch}/.zig-cache", "--prefix", home], cwd=scratch, check=True)
        print(f"  built in {time.monotonic() - began:.0f} s", file=sys.stderr)
        return exe

    def missing(self, wanted):
        return [w for w in wanted if w not in self.results]

    def play(self, wanted):
        missing = self.missing(wanted)
        print(f"{self.label}: {len(wanted) - len(missing)} of {len(wanted)} runs stored", file=sys.stderr)
        if not missing:
            return
        exe = self.build()
        began = time.monotonic()
        with concurrent.futures.ThreadPoolExecutor(self.options.jobs) as pool:
            for name, result in zip(missing, pool.map(lambda w: self.one(exe, w), missing)):
                self.results[name] = result
        self.save()
        print(f"  played {len(missing)} in {time.monotonic() - began:.0f} s, stored as {self.file}", file=sys.stderr)

    def one(self, exe, name):
        o = self.options
        island, luck = map(int, name.split("/"))
        with tempfile.TemporaryDirectory(prefix="dinopark-balance.") as scratch:
            def park(*words):
                done = subprocess.run([exe, *map(str, words)], capture_output=True, text=True, errors="replace")
                if done.returncode:
                    raise SystemExit(f"{self.label}, island {name}: park {words[0]} failed\n{done.stderr[-3000:]}")
                return done
            start, end = f"{scratch}/start", f"{scratch}/end"
            park("new", island, o.size, "--mode", "reserve", "--stock", o.stock, "--save", start)
            # The island comes from its seed. --seed changes only what happens on it.
            run = park("run", start, o.ticks, "--seed", 1000 * luck + island, "--stats", "--save", end)
            return measure(run.stdout, run.stderr, park("reserve", end).stdout)


def measure(run, log, reserve):
    """Every count the simulator prints about a reserve, as name: value."""
    values = {}
    words = re.search(r"^reserve (.*)$", reserve, re.M)[1].split()
    values.update((k, int(v)) for k, v in zip(words[::2], words[1::2]) if k in ("herbivores", "carnivores", "livestock", "eggs"))
    for species, males, females in re.findall(r"^species (\S+) males (\d+) females (\d+)", reserve, re.M):
        values[f"left_{species}"] = int(males) + int(females)
    words = re.search(r"^food_web(.*)$", reserve, re.M)[1].split()
    values.update((k, int(v)) for k, v in zip(words[::2], words[1::2]))
    activity = re.search(r"^ACTIVITY (.*)$", run, re.M)[1]
    for k, v in re.findall(r"(\w+)=(\d+)", activity):
        if k in ("hunts", "meals", "meat_meals", "drinks", "rests"):
            values[k] = int(v)
    # Lines a probe prints: "KILL allosaurus goat 12.5" counts one KILL_allosaurus_goat.
    for line in log.splitlines():
        if re.match(r"[A-Z]{3,} ", line):
            name = "_".join(w for w in line.split() if re.fullmatch(r"[A-Za-z_]+", w))
            values[name] = values.get(name, 0) + 1
    return values


def compare(before, after, islands, lucks):
    """Rows of (name, before, after, change, chance, z). `before` and `after`
    give the metrics of (island, luck); luck is 0, 1, ..."""
    names = sorted({k for side in (before, after) for i in islands for r in lucks for k in side(i, r)})
    n, repeats = len(islands), len(lucks)
    rows = []
    for name in names:
        a = [[before(i, r).get(name, 0) for r in lucks] for i in islands]
        b = [[after(i, r).get(name, 0) for r in lucks] for i in islands]
        means = [(sum(x) / repeats, sum(y) / repeats) for x, y in zip(a, b)]
        change = sum(y - x for x, y in means) / n
        spread = sum((y - x - change) ** 2 for x, y in means) / (n - 1)
        # The same build on the same island, different luck, both sides pooled.
        within = sum(sum((v - sum(row) / repeats) ** 2 for v in row) for row in a + b) / (2 * n * (repeats - 1))
        luck = math.sqrt(2 * within / repeats / n)
        error = max(luck, math.sqrt(spread / n))
        rows.append((name, sum(x for x, _ in means) / n, sum(y for _, y in means) / n, change, 1.96 * luck, change / error if error else 0))
    return rows


def show(rows, everything):
    def verdict(z):
        return "CHANGED" if abs(z) >= 3 else "maybe" if abs(z) >= 2 else ""
    order = {name: i for i, name in enumerate(MAIN)}
    rows.sort(key=lambda r: (order.get(r[0], len(order)), r[0]))
    print(f"{'a reserve':32}{'before':>9}{'after':>9}{'change':>9}{'chance':>9}")
    hidden = 0
    for name, a, b, change, chance, z in rows:
        if not everything and name not in order and abs(z) < 2:
            hidden += 1
            continue
        print(f"{name:32}{a:9.2f}{b:9.2f}{change:+9.2f}{'±' + format(chance, '.2f'):>9}  {verdict(z)}")
    counts = collections.Counter(verdict(r[5]) for r in rows)
    print(f"{len(rows)} rows: {counts['CHANGED']} CHANGED, {counts['maybe']} maybe."
          f" With no change at all, expect about {0.003 * len(rows):.1f} and {0.043 * len(rows):.0f}."
          + (f" {hidden} rows within chance are hidden (--all)." if hidden else ""))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("revisions", nargs="*", metavar="REV")
    parser.add_argument("--store", action="store_true")
    parser.add_argument("--same", action="store_true")
    parser.add_argument("--all", action="store_true", help="also show the rows within chance")
    parser.add_argument("--islands", type=int, default=24)
    parser.add_argument("--first-island", type=int, default=1, help="25 repeats the run on islands the first one did not use")
    parser.add_argument("--ticks", type=int, default=90000, help="7200 make a day")
    parser.add_argument("--size", type=int, default=256)
    parser.add_argument("--stock", default="normal", choices=("normal", "full"))
    parser.add_argument("--probe", metavar="SCRIPT", help="run SCRIPT.py FOLDER on each side's source before building. Lines it makes the game print to stderr, like 'KILL allosaurus goat', are counted")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    options = parser.parse_args()
    if not os.environ.get("DINOPARK_HAS_TURN"):
        os.execv(ROOT / "tools/turn.sh", ["turn.sh", sys.executable, *sys.orig_argv[1:]])  # one heavy job at a time
    os.environ["PATH"] = f"{Path.home()}/.local/bin:{os.environ['PATH']}"
    if len(options.revisions) > (1 if options.store or options.same else 2) or options.islands < 2:
        parser.error("too many versions, or fewer than 2 islands")
    islands, lucks = range(options.first_island, options.first_island + options.islands), (1, 2)
    runs = [f"{i}/{r}" for i in islands for r in lucks]

    if options.same or options.store:
        side = Side(options.revisions[0] if options.revisions else "origin/dev", options)
        side.play(runs + ([f"{i}/{r}" for i in islands for r in (3, 4)] if options.same else []))
        if options.same:
            print(f"both sides: {side.label}\n")
            show(compare(lambda i, r: side.results[f"{i}/{r}"], lambda i, r: side.results[f"{i}/{r + 2}"], islands, lucks), options.all)
        return 0
    base = options.revisions[0] if options.revisions else git("merge-base", "origin/dev", "HEAD")
    before = Side(base, options)
    after = Side(options.revisions[1] if len(options.revisions) == 2 else ".", options)
    if before.key == after.key:
        print("Both sides have the same code and data, so they play the same. Use --same to see chance alone.")
        return 0
    # A build uses one core, so make both at once, each with its own cache:
    # two builds in one cache wait for each other.
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        list(pool.map(lambda side: side.missing(runs) and side.build(), (before, after)))
    before.play(runs)
    after.play(runs)
    print(f"before: {before.label}\nafter:  {after.label}\n"
          f"{len(islands)} islands of {options.size} cells, twice each, {options.ticks / 7200:.1f} days\n")
    show(compare(lambda i, r: before.results[f"{i}/{r}"], lambda i, r: after.results[f"{i}/{r}"], islands, lucks), options.all)
    return 0


if __name__ == "__main__":
    sys.exit(main())
