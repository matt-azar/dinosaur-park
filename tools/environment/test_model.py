"""Check archive replacement and backups offline using temporary model sources."""
import contextlib
import io
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import model


class ArchiveTest(unittest.TestCase):
    def setUp(self):
        stage = Path(self.enterContext(tempfile.TemporaryDirectory()))
        archive = stage / "archive"
        archive.mkdir()
        self.enterContext(patch.object(model, "PROJECT", archive))
        self.mesh = stage / "sample.glb"
        self.ref = stage / "sample.jpg"
        self.files = [(self.mesh, archive / "art-sources/sample.glb"),
                      (self.ref, archive / "art-refs/sample.jpg"),
                      (stage / "sample.url", archive / "art-refs/sample.url")]
        for src, _ in self.files:
            src.write_bytes(b"old")
        self.save()
        for src, dst in self.files:
            self.assertEqual(dst.read_bytes(), b"old")
            src.write_bytes(b"new")

    def save(self, replace=False, dry_run=False):
        run = SimpleNamespace(a=SimpleNamespace(replace=replace, dry_run=dry_run))
        with contextlib.redirect_stdout(io.StringIO()) as output:
            model.save(run, "sample", "building", self.mesh, self.ref)
        return output.getvalue()

    def test_mesh_differs_only_after_first_megabyte(self):
        src, dst = self.files[0]
        prefix = bytes(1024 * 1024)
        src.write_bytes(prefix + b"new")
        dst.write_bytes(prefix + b"old")
        self.save(replace=True)
        self.assertEqual(dst.read_bytes(), prefix + b"new")
        self.assertEqual(dst.with_stem("sample_prev").read_bytes(), prefix + b"old")

    def test_conflicts_and_dry_run_leave_archive_alone(self):
        self.assertEqual(self.save().count("not overwritten"), 3)
        self.save(replace=True, dry_run=True)
        for _, dst in self.files:
            self.assertEqual(dst.read_bytes(), b"old")
            self.assertFalse(dst.with_stem("sample_prev").exists())

    def test_replace_equal_length_and_preserve_backups_on_repeat(self):
        self.save(replace=True)
        self.save(replace=True)
        for _, dst in self.files:
            self.assertEqual(dst.read_bytes(), b"new")
            self.assertEqual(dst.with_stem("sample_prev").read_bytes(), b"old")


if __name__ == "__main__":
    unittest.main()
