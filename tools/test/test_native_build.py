"""Check native build publication in a disposable project using a fake Zig."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest


BUILD = Path(__file__).resolve().parents[2] / "native/build.sh"
LINUX = "libdinopark.linux.x86_64.so"
WEB = "libdinopark.web.wasm32.wasm"
WINDOWS = "dinopark.windows.x86_64.dll"
EXTENSION = "dinopark.gdextension"

FAKE = """#!/usr/bin/env python3
import os, sys
from pathlib import Path

args = sys.argv
out = Path(next(s.split("=", 1)[1] for s in args if s.startswith("-femit-bin=")))
target = args[args.index("-target") + 1]
if target == "x86_64-windows-gnu":
    Path("main.pdb").touch()
out.write_text("partial")
if target == os.getenv("PAUSE"):
    Path(os.environ["READY"]).touch()
    sys.stdin.readline()
if target == os.getenv("FAIL"):
    print("compiler error", file=sys.stderr)
    sys.exit(23)
if target == "wasm32-freestanding":
    print("warning: not yet stable", file=sys.stderr)
out.write_text("" if os.getenv("EMPTY") else os.getenv("STAMP", "old") + args[args.index("-O") + 1])
"""


class BuildTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.bin = self.root / "bin"
        self.build = self.root / "native/build.sh"
        self.build.parent.mkdir()
        shutil.copy(BUILD, self.build)
        zig = self.root / "fake zig"
        zig.write_text(FAKE)
        zig.chmod(0o755)
        self.env = dict(os.environ, ZIG=str(zig), READY=str(self.root / "ready"))

    def call(self, *targets, code=0, **env):
        result = subprocess.run([self.build, *targets], cwd=self.root, env={**self.env, **env},
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result.stdout

    def test_compiler_failure_preserves_last_build(self):
        self.call()
        old = {p.name: p.read_bytes() for p in self.bin.iterdir()}
        result = self.call("linux", "web", FAIL="wasm32-freestanding", STAMP="new", code=23)
        self.assertIn("compiler error", result)
        self.call(EMPTY="yes", code=1)
        self.assertEqual({p.name: p.read_bytes() for p in self.bin.iterdir()}, old)

    def test_overlapping_builds_keep_loaded_files_and_all_targets(self):
        self.call()
        library, extension = self.bin / LINUX, self.bin / EXTENSION
        env = dict(self.env, PAUSE="x86_64-linux", STAMP="new")
        with library.open() as loaded, extension.open() as previous, subprocess.Popen(
                [self.build, "linux", "web"], cwd=self.root, env=env, stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as proc:
            deadline = time.monotonic() + 10
            while not (self.root / "ready").exists():
                self.assertIsNone(proc.poll())
                self.assertLess(time.monotonic(), deadline)
                time.sleep(0.01)
            self.assertEqual(library.read_text(), "oldReleaseFast")
            self.assertIn(LINUX, extension.read_text())
            # This build must finish while the other compiler is still paused.
            self.call("windows")
            self.assertIn(WINDOWS, extension.read_text())
            stdout, stderr = proc.communicate("\n", timeout=10)
            self.assertEqual(proc.returncode, 0, stdout + stderr)
            self.assertNotIn("not yet stable", stdout)
            self.assertEqual(loaded.read(), "oldReleaseFast")
            self.assertNotIn(WINDOWS, previous.read())
        self.assertEqual(library.read_text(), "newReleaseFast")
        self.assertFalse((self.root / "main.pdb").exists())
        self.assertEqual({p.name for p in self.bin.iterdir()}, {LINUX, WEB, WINDOWS, EXTENSION})
        for name in (LINUX, WEB, WINDOWS):
            self.assertIn(f'"res://bin/{name}"', extension.read_text())

    def test_checked_target_stays_separate(self):
        self.call()
        dest = self.root / "checked build"
        self.call("--safe", dest)
        self.call("--safe", self.bin, code=64)
        self.assertEqual((dest / LINUX).read_text(), "oldReleaseSafe")
        self.assertEqual((self.bin / LINUX).read_text(), "oldReleaseFast")


if __name__ == "__main__":
    unittest.main()
