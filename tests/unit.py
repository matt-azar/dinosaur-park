#!/usr/bin/env python3
"""Run the Zig unit tests in several processes at once.

  tests/unit.py                     every test, quick Debug build
  tests/unit.py thirst picking      only tests whose name contains a word given
  tests/unit.py --skip "input diff"       leave out the slowest group
  tests/unit.py --optimize ReleaseSafe    the build the full suite uses
  tests/unit.py --list [WORD...]    print names

`zig build test` builds the same programs and runs their tests one after
another in a single process. Here each worker process asks for the next test
as it finishes one, over the pipe `zig build` itself uses (std.zig.Server),
slowest first. A failed test, a crash, a logged error or a leak fails the run,
as it does there. Tests share no state across processes: each starts its own
park.
"""
import argparse
import collections
import json
import os
from pathlib import Path
import random
import re
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parent.parent
PROGRAMS = ("core", "park", "content", "game", "slots", "cover")
# Message tags of Zig 0.17.1's std.zig.Client and std.zig.Server.
EXIT, QUERY, RUN = 0, 4, 5
METADATA, RESULTS = 3, 4
STATUS = ("pass", "fail", "skip")


running = set()
links = []


def stop(*_):
    """Interrupted: leave no test process behind."""
    for process in list(running):
        process.kill()
    for folder in links:
        shutil.rmtree(folder, ignore_errors=True)
    os._exit(130)


class Program:
    """One running test process."""

    def __init__(self, path, cache, seed=0):
        self.log = tempfile.TemporaryFile()
        self.process = subprocess.Popen(
            [path, f"--cache-dir={cache}", f"--seed={seed}", "--listen=-"],
            cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.log)
        running.add(self.process)

    def send(self, tag, body=b""):
        self.process.stdin.write(struct.pack("<II", tag, len(body)) + body)
        self.process.stdin.flush()

    def receive(self, wanted):
        while True:
            header = self.process.stdout.read(8)
            if len(header) < 8:
                raise EOFError
            tag, size = struct.unpack("<II", header)
            body = self.process.stdout.read(size)
            if len(body) < size:
                raise EOFError
            if tag == wanted:
                return body

    def names(self):
        self.send(QUERY)
        body = self.receive(METADATA)
        size, count = struct.unpack_from("<II", body)
        offsets = struct.unpack_from(f"<{count}I", body, 8)
        text = body[8 + 8 * count:]
        assert len(text) == size, "unexpected test list: did the Zig version change?"
        return [text[o:text.index(b"\0", o)].decode() for o in offsets]

    def run(self, index):
        self.log.seek(0)
        self.log.truncate()
        self.send(RUN, struct.pack("<I", index))
        got, flags = struct.unpack("<IQ", self.receive(RESULTS))
        assert got == index
        return flags

    def output(self):
        self.log.seek(0)
        return self.log.read().decode(errors="replace")

    def close(self):
        try:
            self.send(EXIT)
        except OSError:
            pass
        try:
            self.process.stdin.close()
        except OSError:
            pass
        running.discard(self.process)
        return self.process.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("words", nargs="*", help="run tests whose name contains any of these")
    parser.add_argument("--from", dest="names", metavar="FILE", help="run the tests of the modules listed in FILE, one PROGRAM:PREFIX a line")
    parser.add_argument("--skip", action="append", default=[], metavar="WORD", help="leave out tests whose name contains this")
    parser.add_argument("--optimize", default="Debug", choices=("Debug", "ReleaseSafe"))
    parser.add_argument("--jobs", type=int, default=min(os.cpu_count() or 1, 8))
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--seed", type=int, default=random.getrandbits(32), help="std.testing.random_seed, to repeat a failure")
    parser.add_argument("--slowest", type=int, default=0, metavar="N", help="also print the N slowest tests")
    options = parser.parse_args()
    if not os.environ.get("DINOPARK_HAS_TURN") and not options.list:
        os.execv(ROOT / "tools/turn.sh", ["turn.sh", sys.executable, *sys.orig_argv[1:]])  # one heavy job at a time

    out = Path(os.environ.get("PARK_BUILD_DIR") or
               Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "dinopark/engine")
    # Debug and ReleaseSafe keep separate programs, so one never runs as the other.
    out.mkdir(parents=True, exist_ok=True)
    prefix = out / f"unit-{options.optimize}"
    cache = out / "cache"
    began = time.monotonic()
    built = subprocess.run(["zig", "build", "test-programs", f"-Doptimize={options.optimize}",
                            "--cache-dir", cache, "--prefix", prefix], cwd=ROOT)
    if built.returncode:
        return built.returncode
    ready = time.monotonic()

    # Run private links to the programs: a build in another clone replaces the
    # shared ones, and its tests would then answer under these names.
    for old in prefix.glob("run.*"):  # left by a run that was killed outright
        if time.time() - old.stat().st_mtime > 86400:
            shutil.rmtree(old, ignore_errors=True)
    private = tempfile.TemporaryDirectory(dir=prefix, prefix="run.")
    links.append(private.name)
    programs_at = Path(private.name)
    for name in PROGRAMS:
        os.link(prefix / "test" / name, programs_at / name)
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    tests = []
    for name in PROGRAMS:
        program = Program(programs_at / name, cache)
        tests += [(name, i, test) for i, test in enumerate(program.names())]
        program.close()
    if options.names:
        wanted = [line.split(":", 1) for line in Path(options.names).read_text().split()]
        for program, start in wanted:
            source = ROOT / "src" / (start[:-1].replace(".", "/") + ".zig")
            if program == "game" and source.exists() and re.search(r"^test\b", source.read_text(), re.M) \
                    and not any(t[0] == program and t[2].startswith(start) for t in tests):
                print(f"note: no test program includes the tests in {source.relative_to(ROOT)}")
        if not any(t[0] == program and t[2].startswith(start) for t in tests for program, start in wanted):
            print("UNIT PASS: no test program has tests for these modules, so none ran")
            return 0
        tests = [t for t in tests if any(t[0] == program and t[2].startswith(prefix) for program, prefix in wanted)]
    if options.words:
        tests = [t for t in tests if any(w.lower() in t[2].lower() for w in options.words)]
    skipped = [t for t in tests if any(w.lower() in t[2].lower() for w in options.skip)]
    tests = [t for t in tests if t not in skipped]
    if options.list:
        print(*(t[2] for t in tests), sep="\n")
        return 0
    if not tests:
        print("No test name contains: " + ", ".join(options.words), file=sys.stderr)
        return 1

    times_file = prefix / "times.json"
    try:
        times = json.loads(times_file.read_text())
    except (OSError, ValueError):
        times = {}
    tests.sort(key=lambda t: -times.get(t[2], 0))
    queue = collections.deque(tests)
    lock = threading.Lock()
    counts = collections.Counter()

    def work():
        programs = {}
        while True:
            with lock:
                if not queue:
                    break
                name, index, test = queue.popleft()
            if name not in programs:
                programs[name] = Program(programs_at / name, cache, options.seed)
            program = programs[name]
            start = time.monotonic()
            try:
                flags = program.run(index)
                status = STATUS[flags & 3]
                if flags >> 3:
                    status = "fail"  # it leaked memory or logged an error
            except (EOFError, BrokenPipeError):
                running.discard(program.process)
                program.process.wait()
                status = "crash"
                del programs[name]
            took = time.monotonic() - start
            with lock:
                counts[status] += 1
                times[test] = round(took, 3)
                if status in ("fail", "crash"):
                    print(f"\n{status.upper()} {test} (--seed {options.seed})\n{program.output()}", flush=True)
        for name, program in programs.items():
            if program.close():
                raise RuntimeError(f"the {name} test program did not exit cleanly")

    failures = []

    def guarded():
        try:
            work()
        except BaseException as error:  # a dead worker must not read as a pass
            failures.append(error)
            raise

    workers = [threading.Thread(target=guarded) for _ in range(max(1, min(options.jobs, len(tests))))]
    for worker in workers:
        worker.start()
    for worker in workers:
        worker.join()
    times_file.write_text(json.dumps(times, indent=0, sort_keys=True))
    for _, _, test in sorted(tests, key=lambda t: -times.get(t[2], 0))[:options.slowest]:
        print(f"{times.get(test, 0):7.2f} s  {test}")
    good = not failures and counts["pass"] + counts["skip"] == len(tests)
    print(f"UNIT {'PASS' if good else 'FAIL'} {options.optimize} {counts['pass']} of {len(tests)} passed, "
          f"{counts['skip'] + len(skipped)} skipped, built in {ready - began:.0f} s, ran in {time.monotonic() - ready:.0f} s")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
