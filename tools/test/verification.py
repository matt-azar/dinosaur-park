"""Record the exact headless run next to its logs. Never skip a test on a cache hit."""
from collections import Counter
from hashlib import sha256
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import time
import tempfile

# Include local edits and new files. Exclude the handoffs, Git metadata, editor
# caches and timing estimates, which can change without changing the simulation.
INPUTS = ("engine", "tools/engine-experiment", "assets", "scenes", "scripts", "shaders", "native/src", "native/build.sh",
          "project.godot", "override.cfg", "play", "tools/test", "tools/rigging", "tools/desktop/pick_gpu.sh")
LIBRARIES = ("*.so", "*.dylib", "*.dll", "*.gdextension")


def library_digest(binary, data):
    # Zig can renumber anonymous symbols in checked builds with identical
    # executable sections. Normalize only a private copy for comparisons.
    # Keep exact hashes too, including for the end-of-run stability check.
    if binary.suffix == ".so" and data.startswith(b"\x7fELF"):
        try:
            with tempfile.TemporaryDirectory() as tmp:
                source = Path(tmp) / "input.so"
                output = Path(tmp) / "output.so"
                source.write_bytes(data)
                subprocess.run(["objcopy", "--strip-all", source, output], check=True,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
                return sha256(output.read_bytes()).digest()
        except (OSError, subprocess.SubprocessError):
            pass
    return sha256(data).digest()


def fingerprint(project):
    h = sha256()
    latest = 0
    libraries = {}

    def add(name, path):
        h.update(os.fsencode(name) + b"\0")
        h.update(sha256(path.read_bytes()).digest())

    for root in INPUTS:
        p = Path(root)
        files = sorted(p.rglob("*")) if p.is_dir() else [p]
        for path in files:
            if ("__pycache__" in path.parts or "cache" in path.parts or
                    path == Path("tools/test/durations.txt") or path.suffix == ".md"):
                continue
            if path.is_file():
                add(path, path)
                if path.suffix in {".gd", ".zig", ".gdshader", ".gdshaderinc", ".tscn"}:
                    latest = max(latest, int(path.stat().st_mtime))
    for variant, folder in (("release", Path("bin")), ("tested", project / "bin")):
        for pattern in LIBRARIES:
            for binary in sorted(folder.glob(pattern)):
                name = f"{variant}/{binary.name}"
                data = binary.read_bytes()
                libraries[name] = sha256(data).hexdigest()
                h.update(os.fsencode(name) + b"\0")
                h.update(library_digest(binary, data))
    return h.hexdigest(), latest, libraries


def command(*args):
    try:
        return subprocess.check_output(args, stderr=subprocess.DEVNULL, text=True,
                                       timeout=10).strip()
    except (OSError, subprocess.SubprocessError):
        return "unknown"


def digest(value):
    return sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


def start(path, project, godot, jobs, wait):
    tests = sorted(sys.stdin.read().splitlines())
    source, last_edit, libraries = fingerprint(project)
    inputs = dict(source=source, system=platform.system(),
                  arch=platform.machine(), godot=command(godot, "--version"),
                  zig=command(os.getenv("ZIG") or "zig", "version"),
                  build="ReleaseFast" if project == Path(".") else "ReleaseSafe + ReleaseFast dinotest",
                  default_seed=12345, timeout=os.getenv("LIMIT", "900"))
    record = dict(inputs=inputs, binary_sha256=libraries, last_source_write=last_edit, tests=tests, jobs=int(jobs), started=int(time.time()),
                  revision=command("git", "rev-parse", "HEAD"), lock_wait_s=int(wait),
                  key=digest([inputs, tests]), baseline=digest(inputs)[:16])
    path.write_text(json.dumps(record, indent=2) + "\n")


def finish(path, project, wall):
    record = json.loads(path.read_text())
    results = (path.parent / "results").read_text(errors="replace").splitlines()
    names = [test.split()[0] for test in record["tests"]]
    if Counter(names) != Counter(row.split()[1] for row in results):
        raise SystemExit("Incomplete or duplicate results. Check the runner logs.")
    failures = [row.split()[1] for row in results if not row.startswith("PASS ")]
    source, last_edit, libraries = fingerprint(project)
    stable = record["inputs"]["source"] == source and libraries == record.get("binary_sha256")
    # These times describe this checkout, including writes made by git pull.
    # They are not a measure of author time. A failed run did not verify it.
    if last_edit and stable and not failures:
        record["seconds_after_edit"] = max(0, int(time.time()) - last_edit)
    ends = sorted(int((path.parent / f"{name}.log").stat().st_mtime)
                  for name in names if (path.parent / f"{name}.log").exists())
    if len(ends) >= 2 and record["jobs"] > 1:
        record["last_two_log_gap_s"] = ends[-1] - ends[-2]
    record.update(stable=stable, seconds=int(wall), failed=failures, results=results)
    path.write_text(json.dumps(record, indent=2) + "\n")
    baseline = record["baseline"]
    if not stable:
        print("WARNING: project changed during the run. Do not reuse this result.")
    print(f"Verification {record['key'][:16]} (baseline {baseline})")
    for name in failures:
        print(f"Check ACTIVE.md for failure {baseline}/{name} before investigating.")
    # Watcher scratch folders are cleared on the next launch. Keep only
    # counts and fingerprints in its state, never test log contents.
    state = Path(os.environ.get("DINOPARK_AGENTS_STATE") or Path.home() / ".local/state/dinopark-agents")
    try:
        state.mkdir(parents=True, exist_ok=True)
        with (state / "suites.tsv").open("a") as out:
            print(record["started"], record["key"], len(names), len(failures),
                  record["seconds"], record["lock_wait_s"], int(stable), sep="\t", file=out)
    except OSError as exc:
        print(f"Could not append local suite statistics: {exc}", file=sys.stderr)


if __name__ == "__main__":
    action, out, view, *args = sys.argv[1:]
    {"start": start, "finish": finish}[action](Path(out) / "verification.json", Path(view), *args)
