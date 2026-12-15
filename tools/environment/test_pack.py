"""Offline fit checks. Run with uv run --with numpy --with scipy --with pillow python tools/environment/test_pack.py."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

import bollard
import foliage

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "assets/environment"


class PackTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.stage = Path(folder.name)
        cls.output = cls.stage / "assets/environment"
        cls.output.mkdir(parents=True)
        (cls.stage / "shaders").mkdir()
        (cls.stage / "project.godot").write_text("config_version=5\n[shader_globals]\n" +
            (ROOT / "project.godot").read_text().split("[shader_globals]\n")[1])
        for path in (ROOT / "shaders").glob("*"):
            if path.stem.split(".")[0] in ("rifle", "common"):
                shutil.copy(path, cls.stage / "shaders")
        shutil.copy(ASSETS / "bollard.jpg.import", cls.output)
        shutil.copy(Path(__file__).with_name("pack.gd"), cls.stage)
        with patch.object(bollard, "OUT", cls.output):
            bollard.build(cls.stage, "bollard")
        cls.source = cls.stage / "bollard.json"
        cls.target = cls.output / "bollard.res"
        cls.data = json.loads(cls.source.read_text())
        cls.godot("--import")

    @classmethod
    def godot(cls, *args, status=0):
        env = dict(os.environ, XDG_DATA_HOME=str(cls.stage / ".data"), XDG_CONFIG_HOME=str(cls.stage / ".config"),
                   XDG_CACHE_HOME=str(cls.stage / ".cache"))
        run = subprocess.run(["godot", "--headless", *args], cwd=cls.stage, env=env,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=45)
        if run.returncode != status or "SCRIPT ERROR" in run.stdout:
            raise AssertionError(run.stdout)
        return run.stdout

    def pack(self, *, status=0, **changes):
        self.source.write_text(json.dumps(self.data | changes))
        return self.godot("--script", "pack.gd", "--", self.source, status=status)

    def test_bollard(self):
        output = self.pack()
        self.assertIn("0.950", output)
        self.assertIn("triangles near 484 far 484, texture 256 x 256 px", output)
        for name in ("bollard.jpg", "bollard.res"):
            self.assertEqual((self.output / name).read_bytes(), (ASSETS / name).read_bytes())

    def test_budget_is_advisory(self):
        output = self.pack(budget={"near": 483, "far": 2, "pixels": 255}, lod=[0, 1, 2], error=0.02)
        self.assertIn("near 484 far 1", output)
        self.assertIn("BUDGET bollard.json near 484 exceeds 483", output)
        self.assertIn("BUDGET bollard.json pixels 256 exceeds 255", output)
        self.assertNotIn("BUDGET bollard.json far", output)

    def test_invalid_keeps_last_mesh(self):
        self.target.write_bytes(b"previous")
        for changes in ({"indices": []}, {"indices": [0, 1]}, {"indices": [0, -1, 2]}, {"indices": [0, 1.5, 2]},
                        {"lod": [0, 1, len(self.data["vertices"])], "error": 1}, {"indices": [0, 1, 2 ** 32]},
                        {"vertices": [[0] * 7]}, {"vertices": [[1e99] * 8]}, {"uv2": [[0, 1]]}):
            with self.subTest(changes=changes):
                self.assertIn("INVALID", self.pack(status=1, **changes))
                self.assertEqual(self.target.read_bytes(), b"previous")


class FoliageTest(unittest.TestCase):
    def test_reference_and_clearance(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "broadleaf_c.glb"
            refs = source.parent / "refs"
            refs.mkdir()
            picture = refs / "broadleaf_c.jpg"
            Image.new("RGB", (64, 64), "white").save(picture)
            with self.assertRaisesRegex(ValueError, "no green leaves"):
                foliage.tree_layers(source, [4.8, 5.8, 4.6])
            Image.new("RGB", (64, 64), "green").save(picture)
            self.assertEqual(foliage.crown_strokes(source, 160).shape, (160, 160))
            atlas = Image.new("RGBA", (640, 480), "green")
            foliage.clearance(source, atlas, [4.8, 5.8, 4.6], [0.5, 0, 0.5])
            with Image.open(source.with_suffix(".clearance.png")) as image:
                self.assertEqual(image.getpixel((240, 240)), (0, 128, 0))
                self.assertEqual(image.getpixel((720, 240)), (0, 128, 0))


if __name__ == "__main__":
    unittest.main()
