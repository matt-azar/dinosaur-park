"""Exercise the real scheduler with a tiny import tree and a stand-in for Godot."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class SchedulerTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for path in ("tools/test", "assets", ".godot", "bin", "native/src", "tools/desktop"):
            (self.root / path).mkdir(parents=True)
        for path in ("tools/test/run_all.sh", "tools/test/verification.py", "play"):
            shutil.copy2(ROOT / path, self.root / path)
        (self.root / "assets/guest font.ttf").write_bytes(b"font")
        (self.root / ".godot/global_script_class_cache.cfg").write_text("cache")
        self.env = dict(os.environ, TMPDIR=tmp.name, HOME=tmp.name, NO_BUILD="1", FAST="1",
                        PATH=tmp.name + os.pathsep + os.environ['PATH'])
        godot = self.root / "godot"
        godot.write_text("""#!/usr/bin/env bash
case " $* " in
    *" --version "*) echo '4.7' ;;
    *" --import "*) echo import >> trace
        echo metadata >'assets/guest font.ttf.import'
        echo cache >.godot/global_script_class_cache.cfg ;;
    *" --dinotest "*) sleep 0.15; echo dino >> trace
        if [[ -n $FAIL_COST ]]; then echo 'FAIL budget'; exit 1; fi
        echo 'DINOTEST PASS' ;;
    *" --articletest "*) echo article >> trace; echo 'ARTICLETEST PASS' ;;
    *) echo unknown >> trace; exit 1 ;;
esac
""")
        godot.chmod(0o755)

    def run_tests(self, pattern, expected=0):
        run = subprocess.run(["tools/test/run_all.sh", "-j", "4", "-k", pattern, "godot"],
                             cwd=self.root, capture_output=True, env=self.env, text=True, timeout=25)
        self.assertEqual(run.returncode, expected, run.stdout + run.stderr)
        trace = self.root / "trace"
        events = trace.read_text().splitlines()
        trace.unlink()
        return events

    def test_restore_missing_sidecars_and_schedule_timing_alone(self):
        self.assertEqual(self.run_tests('^articletest|^dinotest'), ['import', 'dino', 'article'])
        self.assertEqual(self.run_tests('^articletest'), ['article'])
        self.assertEqual(self.run_tests('^dinotest'), ['dino'])

    def test_cost_failure_is_reported_once_and_rest_of_suite_runs(self):
        self.env["FAIL_COST"] = "1"
        self.assertEqual(self.run_tests('^articletest|^dinotest', 1), ['import', 'dino', 'article'])

    @unittest.skipUnless(os.uname().sysname == "Linux" and os.uname().machine == "x86_64", "Linux fixture")
    def test_web_build_cannot_hide_failed_desktop_rebuild(self):
        (self.root / "tools/desktop/pick_gpu.sh").touch()
        binary = self.root / "bin/libdinopark.linux.x86_64.so"
        binary.write_text("previous")
        os.utime(binary, (1, 1))
        (self.root / "native/src/main.zig").touch()
        build = self.root / "native/build.sh"
        build.write_text("#!/bin/sh\necho rebuild >> trace\nexit 1\n")
        build.chmod(0o755)
        (self.root / "bin/dinopark.gdextension").write_text('linux.x86_64 = "res://bin/' + binary.name + '"')
        run = subprocess.run(["./play"], cwd=self.root, capture_output=True, env=self.env, timeout=10)
        self.assertNotEqual(run.returncode, 0)
        self.assertEqual((self.root / "trace").read_text().splitlines(), ["rebuild"])
