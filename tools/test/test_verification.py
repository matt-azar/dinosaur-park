"""Run the evidence writer on a tiny project, with no installed game or repository."""
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

TOOL = Path(__file__).resolve().with_name("verification.py")


class VerificationTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.script = self.root / "scripts/a.gd"
        self.lib = self.root / "bin/a.so"
        for file in [self.script, self.lib]:
            file.parent.mkdir()
            file.write_bytes(b"first")
        self.manifest = self.root / "verification.json"

    def call(self, *args, selection="demo | --demo --rng=4", code=0):
        result = subprocess.run([sys.executable, TOOL, args[0], ".", ".", *args[1:]],
                                cwd=self.root, input=selection + "\n", capture_output=True, text=True,
                                env=dict(os.environ, DINOPARK_AGENTS_STATE=str(self.root),
                                         ZIG="no-zig-expected"), timeout=15)
        self.assertEqual(result.returncode, code, result.stderr)
        return result.stdout

    def start(self, **kwargs):
        self.call("start", "no-godot-expected", "2", "5", **kwargs)
        return json.loads(self.manifest.read_text())

    def test_selection_and_binary_affect_identity(self):
        original = self.start()
        (self.root / "docs").mkdir()
        (self.root / "docs/note.md").touch()
        self.assertEqual(self.start()["key"], original["key"])
        other = self.start(selection="demo | --demo --rng=5")
        self.assertNotEqual(other["key"], original["key"])
        self.assertEqual(other["baseline"], original["baseline"])
        self.lib.write_bytes(b"second")
        self.assertNotEqual(self.start()["baseline"], original["baseline"])

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("objcopy"), "requires ELF objcopy")
    def test_debug_metadata_does_not_mask_a_live_library_change(self):
        # Two ELFs with identical loadable contents but different debug data.
        shutil.copyfile(sys.executable, self.lib)
        original = self.start()
        note = self.root / "note"
        note.write_text("diagnostic data")
        subprocess.run(["objcopy", "--add-section", f".debug_test={note}", self.lib], check=True)
        rebuilt = self.start()
        self.assertEqual(original["baseline"], rebuilt["baseline"])
        self.assertNotEqual(original["binary_sha256"], rebuilt["binary_sha256"])
        shutil.copyfile(sys.executable, self.lib)
        (self.root / "results").write_text("PASS demo 2s\n")
        self.call("finish", "2")
        self.assertFalse(json.loads(self.manifest.read_text())["stable"])

    def test_verified_edit_and_last_worker_times(self):
        self.start(selection="demo | --demo\npark | --showcase")
        for name, end in [("demo", 500), ("park", 517)]:
            path = self.root / (name + ".log")
            path.write_text("PASS")
            os.utime(path, (end, end))
        (self.root / "results").write_text("PASS demo 1s\nPASS park 18s\n")
        self.call("finish", "18")
        report = json.loads(self.manifest.read_text())
        self.assertEqual(report["last_two_log_gap_s"], 17)
        self.assertGreaterEqual(report["seconds_after_edit"], 0)

    def test_failure_and_source_drift(self):
        record = self.start()
        self.script.write_bytes(b"edited")
        (self.root / "results").write_text("FAIL demo 3s mismatch\n")
        log = self.call("finish", "3")
        self.assertIn("failure " + record["baseline"] + "/demo", log)
        self.assertFalse(json.loads(self.manifest.read_text())["stable"])
        self.assertTrue((self.root / "suites.tsv").read_text().endswith("\t1\t1\t3\t5\t0\n"))

    def test_incomplete_results_do_not_count(self):
        self.start()
        (self.root / "results").write_text("PASS other 1s\n")
        self.call("finish", "1", code=1)
        self.assertFalse((self.root / "suites.tsv").exists())


if __name__ == "__main__":
    unittest.main()
