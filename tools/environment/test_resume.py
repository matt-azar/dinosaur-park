"""Offline resume checks. Use local downloads and stand-ins for fit and clean."""
import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import generate
import model


class ResumeTest(unittest.TestCase):
    def setUp(self):
        self.stage = Path(self.enterContext(tempfile.TemporaryDirectory()))
        (self.stage / "refs").mkdir()
        self.name = "security_cart"
        self.mesh = self.stage / "security_cart.glb"
        self.fitted = self.stage / "security_cart.json"
        self.texture = self.stage / "assets/environment/security_cart.jpg"
        self.texture.parent.mkdir(parents=True)
        self.image = model.ROOT / "assets/environment/bollard.jpg"
        self.source = model.ROOT / "assets/models/ankylosaur.glb"
        self.enterContext(patch.object(model, "ROOT", self.stage))
        self.enterContext(patch.object(generate, "SRC", self.stage))
        self.enterContext(patch.object(model.Run, "sh", side_effect=self.command))
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))
        self.commands = []
        self.prompts = json.loads((model.HERE / "prompts.json").read_text())
        self.reference(self.image)
        generate.publish("mesh", self.name, generate.mesh_request(self.name, self.image.as_uri()),
                         self.source.as_uri(), self.mesh, generate.digest(self.image))

    def reference(self, image):
        generate.publish("ref", self.name, generate.ref_request(self.name, self.prompts),
                         image.as_uri(), self.stage / "refs/security_cart.jpg")

    def command(self, cmd, label):
        self.commands.append(label)
        if label == "the fit":
            self.fitted.write_text("{}")
            self.texture.write_bytes(b"fresh")
        elif label == "clean.py":
            self.assertIn("--force", cmd)
            self.assertEqual(self.texture.read_bytes(), b"fresh")
            self.texture.write_bytes(b"clean")

    def build(self, steps, *args):
        self.commands.clear()
        with patch("sys.argv", ["model", "--stage", str(self.stage), "--only", steps, *args, self.name]):
            model.main()
        return self.commands

    def test_stale_paid_work_stops_before_spend(self):
        self.assertEqual(self.build("ref,mesh"), [])
        self.reference(self.image.with_name("shelter.jpg"))
        with self.assertRaisesRegex(SystemExit, "--redo mesh"):
            self.build("ref,mesh,fit", "--yes")
        self.assertEqual(self.commands, [])
        with self.assertRaisesRegex(SystemExit, "--redo mesh"):
            self.build("fit")
        self.assertEqual(self.build("mesh", "--redo", "mesh"), ["the mesh"])
        self.mesh.unlink()
        with self.assertRaisesRegex(SystemExit, "--redo mesh"):
            self.build("mesh")

    def test_pending_redo_wins_over_old_output(self):
        generate.write_json(generate.receipt(self.stage, "mesh", self.name), {})
        self.assertEqual(self.build("mesh"), ["the mesh"])
        with self.assertRaisesRegex(SystemExit, "resume"):
            self.build("fit")

    def test_clean_once_even_after_refit(self):
        (self.texture.parent / "cleaned.json").write_text(json.dumps([self.name]))
        both = ["the fit", "clean.py"]
        self.assertEqual(self.build("fit,clean"), both)
        self.assertEqual(self.build("fit,clean"), [])
        self.assertEqual(self.build("fit,clean", "--redo", "fit"), both)
        self.assertEqual(self.build("fit,clean", "--redo", "clean"), both)
        self.assertEqual(self.build("fit,clean", "--no-clean"), ["the fit"])
        self.assertEqual(self.build("clean"), ["clean.py"])
        with self.assertRaisesRegex(SystemExit, "include fit"):
            self.build("clean", "--redo", "clean")

    def test_shared_atlas_after_last_pack(self):
        stage = self.stage / "new"
        args = ["model", "--stage", str(stage), "--dry-run", "--only", "pack,atlas",
                "conifer_c", "broadleaf_c", "conifer_c", "goat"]
        with patch("sys.argv", args):
            model.main()
        self.assertEqual(self.commands, ["pack.gd"] * 3 + ["export_trees.gd", "forest.py", "the import"])
        self.assertFalse(stage.exists())

    def test_changed_inputs_and_outputs(self):
        self.assertEqual(self.build("fit"), ["the fit"])
        self.assertEqual(self.build("fit", "--turns", "1"), ["the fit"])
        self.assertEqual(self.build("fit", "--turns", "1"), [])
        self.mesh.write_bytes(self.source.with_name("thescelosaur.glb").read_bytes())
        self.assertEqual(self.build("fit", "--turns", "1"), ["the fit"])
        self.fitted.write_text("bad")
        with self.assertRaisesRegex(SystemExit, "include fit"):
            self.build("pack", "--turns", "1")
        self.assertEqual(self.build("fit", "--turns", "1"), ["the fit"])
        self.texture.unlink()
        self.assertEqual(self.build("fit", "--turns", "1"), ["the fit"])


if __name__ == "__main__":
    unittest.main()
