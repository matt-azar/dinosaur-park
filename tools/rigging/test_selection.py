"""Offline fit plans, binding and rerig regression. Run from the project root
with uv run --offline --with numpy --with scipy --with pillow python tools/rigging/test_selection.py
"""
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np

import fit
import rig
import model  # fit adds tools/environment to the search path


def command(script, *args, success=True):
    result = subprocess.run([sys.executable, script, *args], text=True, capture_output=True)
    if (result.returncode == 0) != success:
        raise AssertionError(result.stdout + result.stderr)
    return result.stdout if success else result.stderr


def skin_and_clips(path, doc):
    """Read the packed accessors written by rig.write_model."""
    data = path.read_bytes()
    start = 28 + struct.unpack_from("<I", data, 12)[0]

    def values(index):
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        dtype = {5121: "u1", 5126: "<f4"}[a["componentType"]]
        offset = start + view["byteOffset"]
        packed = memoryview(data)[offset:offset + view["byteLength"]]
        return np.frombuffer(packed, dtype).reshape(a["count"], -1)

    skin, = doc["skins"]
    attrs = doc["meshes"][0]["primitives"][0]["attributes"]
    ids = values(attrs["JOINTS_0"])
    weights = np.zeros((len(ids), len(skin["joints"])))
    np.add.at(weights, (np.arange(len(ids))[:, None], ids), values(attrs["WEIGHTS_0"]))
    clips = {}
    for clip in doc["animations"]:
        for channel in clip["channels"]:
            target = channel["target"]
            sampler = clip["samplers"][channel["sampler"]]
            key = (clip["name"], target["node"], target["path"], sampler["interpolation"])
            clips[key] = values(sampler["input"]), values(sampler["output"])
    return values(skin["inverseBindMatrices"]), weights, clips


class SelectionTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="single rig ")
        self.addCleanup(temp.cleanup)
        self.stage = Path(temp.name)
        self.sources = self.stage / "rig-sources"
        self.output = self.stage / "output"

    def plan(self, name, *options):
        return command(model.__file__, "--stage", self.stage, "--only", "fit", *options, name)

    def bind_command(self, plan):
        line, = [line for line in plan.splitlines() if "tools/rigging/rig.py " in line]
        return shlex.split(line)

    def test_generated_species(self):
        self.assertEqual(set(fit.SPECS), model.generate.DINOS)
        self.sources.mkdir()
        for name, (stem, *_) in fit.SPECS.items():
            with self.subTest(name=name):
                key, = [k for k, source in rig.FILES.items() if source == stem]
                (self.stage / f"{name}.json").touch()
                self.assertIn("fit.py", self.plan(name, "--dry-run"))
                installed = Path("assets/models") / f"{key}.glb"
                shutil.copyfile(installed, self.stage / f"{name}.glb")
                shutil.copyfile(installed, self.sources / f"{stem}.glb")
                plan = self.plan(name)
                self.assertIn("fit: already done", plan)
                self.assertNotIn("fit.py", plan)
                self.assertEqual(self.bind_command(plan)[-3:], [str(self.sources), "assets/models", key])
                self.assertIn("fit.py", self.plan(name, "--dry-run", "--redo", "fit"))

    def test_unknown_before_writes(self):
        for script, args, valid, invalid in (
            (fit, [self.stage, self.output], "ankylosaurus", "ankylosaur"),
            (rig, [self.sources, self.output], "ankylosaur", "ankylosaurus"),
            (rig, ["--rerig", self.output], "ankylosaur", "ankylosaurus"),
        ):
            for names in ([invalid], [valid, invalid]):
                error = command(script.__file__, *args, *names, success=False)
                self.assertIn("unknown", error)
                self.assertIn(invalid, error)
                self.assertFalse(self.output.exists())

    def test_bind_one(self):
        # Stand in for the unavailable dense source with a game mesh and its three maps.
        installed = Path("assets/models/ankylosaur.glb")
        doc, *geometry, _ = rig.read_mesh(installed)
        images = [(installed.parent / image["uri"]).read_bytes() for image in doc["images"]]
        doc["images"] = [{"bufferView": i} for i in range(len(images))]
        with patch.object(fit, "read_mesh", return_value=(doc, *geometry, images)), \
                patch.object(fit, "simplify", return_value=geometry[-1]):
            fit.fit(self.stage, self.sources, "ankylosaurus")
        bind = self.bind_command(self.plan("ankylosaurus", "--dry-run"))
        self.assertEqual(bind, [sys.executable, "tools/rigging/rig.py", str(self.sources), "assets/models", "ankylosaur"])
        bind[-2] = self.output
        command(*bind[1:])
        self.assertEqual(sorted(p.name for p in self.output.iterdir()),
                         sorted([installed.name] + [f"ankylosaur_{s}.png" for s in ("albedo", "normal", "orm")]))

    def test_rerig_copy(self):
        installed = Path("assets/models/ankylosaur.glb")
        original, v, normals, uv, indices, _ = rig.read_mesh(installed)
        for name in [installed.name] + [image["uri"] for image in original["images"]]:
            shutil.copyfile(installed.parent / name, self.stage / name)
        command(rig.__file__, "--rerig", self.stage, "ankylosaur")
        rebuilt = self.stage / installed.name
        doc, v2, normals2, uv2, indices2, _ = rig.read_mesh(rebuilt)
        self.assertEqual(original["images"], doc["images"])
        for image in doc["images"]:
            name = image["uri"]
            self.assertEqual((installed.parent / name).read_bytes(), (self.stage / name).read_bytes())
        np.testing.assert_array_equal(indices, indices2)
        np.testing.assert_array_equal(uv, uv2)
        self.assertEqual(original["skins"], doc["skins"])
        binds, weights, clips = skin_and_clips(installed, original)
        binds2, weights2, clips2 = skin_and_clips(rebuilt, doc)
        rest = [node.pop("translation") for node in original["nodes"] if "translation" in node]
        rest2 = [node.pop("translation") for node in doc["nodes"] if "translation" in node]
        self.assertEqual(original["nodes"], doc["nodes"])
        self.assertEqual(clips.keys(), clips2.keys())
        self.assertEqual({key[0] for key in clips}, {"walk", "run"})
        for key, (times, _) in clips.items():
            np.testing.assert_array_equal(times, clips2[key][0])
        # Weight falloff amplifies rounding of float32 positions. The original
        # binder also differs from the installed weights by up to 7.34e-6.
        for label, a, b in (("positions", v, v2), ("normals", normals, normals2),
                            ("rest", rest, rest2), ("inverse binds", binds, binds2),
                            ("weights", weights, weights2),
                            ("clips", np.concatenate([clips[k][1].ravel() for k in clips]),
                             np.concatenate([clips2[k][1].ravel() for k in clips]))):
            print(label, "max delta", np.max(np.abs(np.subtract(a, b))))
            tolerance = 1e-5 if label == "weights" else 1e-6
            np.testing.assert_allclose(a, b, atol=tolerance, rtol=0, equal_nan=False)


if __name__ == "__main__":
    unittest.main()
