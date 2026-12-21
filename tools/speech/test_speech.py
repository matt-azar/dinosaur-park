"""Exercise build.py --check using temporary Vorbis files and no voice models."""
from contextlib import redirect_stderr, redirect_stdout
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

import numpy as np
import soundfile as sf

import build
import catalog
import verify


class SpeechCheck(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        out = root / "speech"
        (out / "m1").mkdir(parents=True)
        cast = root / "staff"
        cast.mkdir()
        lines = root / "lines.json"
        self.index = out / "index.json"
        self.manifest = root / "manifest.json"
        self.clip = out / "m1/greet.ogg"
        for target, values in ((build, dict(OUT=str(out), MANIFEST=str(self.manifest))),
                               (catalog, dict(LINES=str(lines), CAST=str(cast), TALKS=str(root / "conversations.json")))):
            patches = patch.multiple(target, **values)
            patches.start()
            self.addCleanup(patches.stop)

        data = {"voices": {"m1": {"model": "am_michael", "lang": "en-us", "speed": 1.0}},
                "groups": {"guest": ["m1"]}, "lines": []}
        index = {"voices": ["m1"], "groups": data["groups"], "lines": {}, "talks": []}
        hashes = {}
        samples = np.random.default_rng(7).normal(0, 0.1, 22050)
        for cid, text in (("greet", "Good morning!"), ("bye", "See you soon!")):
            data["lines"].append({"id": cid, "group": "guest", "text": text})
            index["lines"][cid] = {"group": "guest", "text": text, "voices": ["m1"]}
            hashes["m1/" + cid] = build.clip_hash(data, "m1", text)
            sf.write(out / "m1" / (cid + ".ogg"), samples, 22050, subtype="VORBIS")
        lines.write_text(json.dumps(data))
        self.index.write_text(json.dumps(index))
        self.manifest.write_text(json.dumps(hashes))

    def check(self, *names, fails=False):
        output = io.StringIO()
        with patch.object(sys, "argv", ["build.py", "--check", *names]), \
                redirect_stdout(output), redirect_stderr(output):
            if fails:
                with self.assertRaises(SystemExit) as error:
                    build.main()
                self.assertNotIn(error.exception.code, (None, 0))
            else:
                self.assertIn(build.main(), (None, 0), output.getvalue())

    def test_read_only(self):
        os.utime(self.index, (1, 1))
        before = self.index.stat().st_mtime_ns
        self.check()
        self.assertEqual(self.index.stat().st_mtime_ns, before)

    def test_unused_recipe_pruned_only_on_full_build(self):
        hashes = json.loads(self.manifest.read_text())
        hashes["old/removed"] = "orphan"
        self.manifest.write_text(json.dumps(hashes))
        self.check(fails=True)
        self.assertEqual(json.loads(self.manifest.read_text()), hashes)
        with patch.object(sys, "argv", ["build.py"]), redirect_stdout(io.StringIO()):
            build.main()
        self.assertNotIn("old/removed", json.loads(self.manifest.read_text()))
        self.check()

    def test_unused_clip_is_reported_and_preserved(self):
        extra = self.clip.with_name("unused.ogg")
        extra.write_bytes(self.clip.read_bytes())
        self.check(fails=True)
        self.assertTrue(extra.exists())

    def test_bad_format(self):
        sf.write(self.clip, np.zeros((8000, 2)), 8000, subtype="VORBIS")
        self.check(fails=True)

    def test_staff_dialog_and_display_text(self):
        staff = {"id": "ann", "name": "Ann", "role": "guide", "voice": "af_heart",
                 "hello": "Hello", "topics": [{"say": "First", "then": [{"say": "Next"}]}]}
        Path(catalog.CAST, "guides.json").write_text(json.dumps([staff]))
        data = catalog.load()
        self.assertEqual(catalog.select(data, ["c_ann/st_ann_a1"]), [("c_ann", "st_ann_a1", "Next")])
        data["lines"][0]["say"] = "Good mornin"
        self.assertEqual(catalog.select(data, ["greet"])[0][2], "Good mornin")
        self.assertEqual(catalog.select(data, ["greet"], spoken=False)[0][2], "Good morning!")
        folder = self.clip.parent.parent / "c_ann"
        folder.mkdir()
        (folder / "st_ann_a1.ogg").write_bytes(self.clip.read_bytes())
        whisper = Mock()
        whisper.WhisperModel.return_value.transcribe.return_value = ([Mock(text="Next")], None)
        output = io.StringIO()
        with patch.dict(sys.modules, faster_whisper=whisper), patch.object(verify, "OUT", build.OUT), \
                patch.object(sys, "argv", ["verify.py", "c_ann/st_ann_a1"]), redirect_stdout(output):
            verify.main()
        self.assertIn("1 clips heard, 0 differ", output.getvalue())

    def test_stale_recipe(self):
        hashes = json.loads(self.manifest.read_text())
        hashes["m1/greet"] = "outdated"
        self.manifest.write_text(json.dumps(hashes))
        self.check(fails=True)

    def test_missing_clip_and_selection(self):
        self.clip.unlink()
        self.check("m1/bye")
        self.check("greet", fails=True)
        self.check("m1/", fails=True)

    def test_corrupt_clip(self):
        self.clip.write_bytes(b"invalid")
        self.check(fails=True)

    def test_index_mismatch_is_reported_without_repair(self):
        stale = self.index.read_text().replace("Good morning!", "Other line")
        self.index.write_text(stale)
        self.check(fails=True)
        self.assertEqual(self.index.read_text(), stale)

    def test_selected_voice_must_be_indexed(self):
        index = json.loads(self.index.read_text())
        index["groups"]["guest"] = []
        self.index.write_text(json.dumps(index))
        self.check("m1/greet", fails=True)

    def test_no_output_directory_is_created(self):
        missing = self.clip.parent / "absent"
        with patch.object(build, "OUT", str(missing)):
            self.check(fails=True)
        self.assertFalse(missing.exists())

    def test_unknown_selector_even_with_a_match(self):
        self.check("greet", "typo", fails=True)


if __name__ == "__main__":
    unittest.main()
