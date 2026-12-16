"""Compare the two archived hosts built by rng-candidate.sh."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
from pathlib import Path
import statistics
import subprocess
import sys
import time

base = Path(sys.argv[1]).resolve()
hosts = ("control", "candidate")
cli = "engine/zig-out/bin/park"


def run(host, label, *args):
    work = base / host
    env = os.environ.copy()
    for key in ("DATA", "CONFIG", "CACHE"):
        env[f"XDG_{key}_HOME"] = str(base / "profiles" / host / label / key)
    path = base / f"{host}.{label}.log"
    with path.open("wb") as log:
        start = time.monotonic()
        proc = subprocess.run(args, cwd=work, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=360)
        elapsed = time.monotonic() - start
    data = path.read_bytes()
    if proc.returncode or any(s in data for s in (b"ERROR:", b"NATIVE FATAL", b"SCRIPT ERROR", b"FAIL")):
        raise RuntimeError(f"check {path}: {data[-500:]!r}")
    return elapsed, data


def game(host, label, *args):
    return run(host, label, "godot", "--headless", "--fixed-fps", "60", "--", *args)


def compare(label, left, right):
    if not left or left != right:
        raise RuntimeError(f"{label} empty or different")
    print(label, hashlib.sha256(left).hexdigest(), flush=True)


def ticks(data):
    line, = [row for row in data.splitlines() if row.startswith(b"TICKS ")]
    return line


def bench(name, action):
    values = {host: [] for host in hosts}
    expected = None
    for i in range(5):
        for host in hosts[::1 if i % 2 == 0 else -1]:
            seconds, result = action(host, f"{name}{i}")
            if not result or expected is not None and result != expected:
                raise RuntimeError(f"{name} output mismatch for {host} run {i}")
            expected = result
            if i:
                values[host].append(seconds)
    print(name, "result", expected.decode().strip(), flush=True)
    for host, times in values.items():
        print(name, host, "seconds", [round(v, 4) for v in times],
              "median", round(statistics.median(times), 4), flush=True)


def godot_bench(host, label):
    elapsed, log = game(host, label, "--demo", "--speed=4", "--ticks=4000", "--rowsum",
                        "--threads=4", "--rng=12345", "--nodraw")
    return elapsed, ticks(log)


def cli_bench(host, label):
    elapsed, log = run(host, label, cli, "run", "staffed", "43200", "--threads", "4")
    return elapsed, log


def exercise(host):
    for name, flags in (("native", ["--nativetest"]), ("save", ["--demo", "--savetest=600"])):
        _, log = game(host, name, *flags)
        marker = {"native": b"NATIVETEST PASS", "save": b"SAVETEST PASS"}[name]
        if marker not in log:
            raise RuntimeError(f"{host} {name} failed")
        print(host, marker.decode(), flush=True)
    mode = ["--mode", "sandbox"] if b"--mode park|sandbox" in run(host, "help", cli, "--help")[1] else []
    run(host, "seed", cli, "new", "12345", "128", *mode, "--save", "island")
    run(host, "opening", cli, "commands", "island", "engine/examples/operations.json", "3320",
        "--threads", "4", "--save", "staffed")
    run(host, "year", cli, "events", "staffed", "169480", "--threads", "4", "--save", "end")
    run(host, "verify", cli, "verify", "end")

# Independent profiles. Finish both before measuring either host.
with ThreadPoolExecutor(max_workers=2) as pool:
    list(pool.map(exercise, hosts))

def saved_state(host):
    lines = (base / f"{host}.save.log").read_bytes().splitlines()
    before, = [line.split(b":", 1)[1].strip() for line in lines if line.strip().startswith(b"before:")]
    after, = [line.split(b":", 1)[1].strip() for line in lines if line.strip().startswith(b"after:")]
    compare(f"{host} reload", before, after)
    return after


compare("saved state", *(saved_state(host) for host in hosts))
for key in ("island", "staffed", "end"):
    compare(key, *((base / host / key).read_bytes() for host in hosts))
for key in ("opening", "year", "verify"):
    compare(key, *((base / f"{host}.{key}.log").read_bytes() for host in hosts))

# Read a control save midway through a storm and finish on the candidate.
_, a = run("control", "before", cli, "events", "staffed", "27280", "--threads", "1", "--save", "storm")
_, b = run("candidate", "after", cli, "events", "../control/storm", "142200", "--threads", "4", "--save", "resumed")
compare("resumed events", a + b, (base / "control.year.log").read_bytes())
compare("resumed save", (base / "candidate/resumed").read_bytes(), (base / "control/end").read_bytes())
rows = [ticks(game(host, "showcase", "--showcase", "--crowd=1500", "--ticks=2000", "--rowsum",
                   f"--threads={workers}")[1]) for host, workers in zip(hosts, (1, 8))]
compare("showcase", *rows)
bench("standalone", cli_bench)
bench("godot", godot_bench)
print("PASS candidate-only RNG on both hosts")
