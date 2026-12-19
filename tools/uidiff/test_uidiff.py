"""Unit tests for tools/uidiff/sheet.py."""
import json
from pathlib import Path
import tempfile
import unittest
from PIL import Image

import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import sheet


class SheetTest(unittest.TestCase):
    def test_renders_contact_sheet_and_index(self):
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            ref_dir = base / "ref"
            zig_dir = base / "zig"
            out_dir = base / "out"
            ref_dir.mkdir()
            zig_dir.mkdir()
            Image.new("RGB", (sheet.W, sheet.H), (128, 128, 128)).save(ref_dir / "hud.png")
            (zig_dir / "hud.rgba").write_bytes(bytes([128, 128, 128, 255]) * (sheet.W * sheet.H))
            ref_jsonl = base / "ref.jsonl"
            zig_jsonl = base / "zig.jsonl"
            rep_jsonl = base / "report.jsonl"
            ref_jsonl.write_text(json.dumps({"view": "hud", "kind": "box", "x": 10, "y": 10, "w": 100, "h": 40}) + "\n")
            zig_jsonl.write_text(json.dumps({"view": "hud", "kind": "box", "x": 12, "y": 10, "w": 100, "h": 40}) + "\n")
            rep_jsonl.write_text(json.dumps({
                "view": "hud", "status": "known", "magnitude": 2.0,
                "element": "box", "field": "rect", "ref": "10,10 100x40", "zig": "12,10 100x40",
                "ref_box": [10, 10, 100, 40], "zig_box": [12, 10, 100, 40],
            }) + "\n")
            ref_img = Image.open(ref_dir / "hud.png").convert("RGB")
            zig_img = sheet.load_zig_rgba(zig_dir / "hud.rgba")
            out_png = out_dir / "hud.png"
            sheet.render_sheet(
                "hud", ref_img, zig_img,
                sheet.load_jsonl(ref_jsonl)["hud"],
                sheet.load_jsonl(zig_jsonl)["hud"],
                sheet.load_jsonl(rep_jsonl)["hud"],
                out_png,
            )
            self.assertTrue(out_png.is_file())
            with Image.open(out_png) as img:
                self.assertEqual(img.width, sheet.W)
                self.assertGreater(img.height, 900)


if __name__ == "__main__":
    unittest.main()
