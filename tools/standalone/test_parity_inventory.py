"""Check pinned source coverage. Run python3 -B -m unittest discover -s tools/standalone -p test_parity_inventory.py."""
from collections import Counter
import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import parity_inventory as inv


class InventoryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.index = inv.build()
        cls.rows = cls.index["rows"]

    def group(self, name):
        return [r for r in self.rows if r["group"] == name]

    def test_every_route_stays_open(self):
        self.assertEqual(12, len(self.group("Journeys")))
        self.assertEqual({"open"}, {r["status"] for r in self.group("Journeys")})
        cases = self.group("Features")
        self.assertEqual(set(inv.STATUSES), {r["status"] for r in cases})
        self.assertEqual(set(self.index["routes"]), {r["route"] for r in cases})
        self.assertGreaterEqual(len(cases), 647)
        files = self.group("Reference files")
        self.assertEqual(Counter(test=66, linked=249), Counter(r["status"] for r in files))
        self.assertTrue(all("verdict" not in r for r in self.rows))

    def test_guide_lists_each_route_and_review_count(self):
        guide = (inv.ROOT / "docs/parity-inventory.md").read_text()
        for key in self.index["routes"]:
            counts = Counter(r["status"] for r in self.group("Features") if r["route"] == key)
            runs = sum(r["route"] == key for r in self.group("Godot runs"))
            cells = [key, sum(counts.values()), counts["different"], counts["unlocated"],
                     counts["deliberate"], counts["mapped"], runs]
            self.assertIn("| " + " | ".join(map(str, cells)) + " |", guide)

    def test_runner_coverage(self):
        jobs = self.group("Godot runs")
        self.assertEqual(130, len(jobs))
        prior = {r["name"] for r in jobs if r["status"] == "prior Godot log"}
        self.assertEqual(115, len(prior))
        self.assertIn("slottest", prior)
        self.assertNotIn("maptest", prior)
        self.assertTrue(any("$ROTATING_SEED" in r["detail"] for r in jobs))
        runner = inv.git("show", self.index["godot"] + ":" + inv.RUNNER).decode()
        with self.assertRaisesRegex(ValueError, "assignment mismatch"):
            inv.commands(runner.replace("maptest ", "newtest "), self.index["routes"])

    def test_catalog_and_index(self):
        self.assertEqual({"same data": 233}, Counter(r["status"] for r in self.group("Catalog")))
        self.assertEqual({"same key set": 64, "binding delta": 2, "Zig only": 14}, Counter(r["status"] for r in self.group("Controls")))
        self.assertEqual({"same title": 30}, Counter(r["status"] for r in self.group("Awards")))
        self.assertEqual({"same entry": 1122}, Counter(r["status"] for r in self.group("Speech")))
        clips = [r for r in self.group("Assets") if r["name"].startswith("assets/speech/") and r["name"].endswith(".ogg")]
        self.assertEqual({"same blob": 3662}, Counter(r["status"] for r in clips))

    def test_controls_include_scope_and_browser_differences(self):
        keys = {r["name"]: r for r in self.group("Controls") if r["status"] == "binding delta"}
        self.assertEqual(set(keys), {"zoom_in", "descend"})
        self.assertIn("Web C", keys["descend"]["detail"])
        self.assertIn("KP_ADD or +", keys["zoom_in"]["detail"])

    def test_changed_value_is_not_a_match(self):
        old, new = inv.Tree(self.index["godot"]), inv.Tree(self.index["zig"])
        old.read(p for p in old.files if p.startswith("scripts/") and p.endswith(".gd"))
        data = json.loads(inv.git("show", new.rev + ":" + inv.SOURCE))
        data["buildings"][0]["cost"] += 1
        data["species"][0]["name"] = "Changed species"
        del data["tech"][0]
        new.text[inv.SOURCE] = json.dumps(data, indent=2)
        different = {r["name"] for r in inv.catalog(old, new) if r["status"] == "data delta"}
        self.assertEqual(different, {"buildings / entrance", "species / edmontosaurus", "tech / guest_services"})

    def test_embedded_checks_are_searchable(self):
        methods = self.group("Godot test methods")
        self.assertTrue(all(r["route"] for r in methods))
        self.assertEqual(24, sum(r["detail"] == "scripts/main.gd" for r in methods))
        self.assertEqual(41, sum(r["detail"] == "scripts/guest_tests.gd" for r in methods))
        sites = self.group("Check sites")
        self.assertTrue(any(r["name"] == "_slot_test" and "check.call" in r["detail"] for r in sites))
        self.assertTrue(any(r["godot"].startswith("scripts/guest_tests.gd:") for r in sites))
        self.assertIn("_test", {r["name"] for r in self.group("Godot test methods")
                                if r["godot"].startswith("scripts/ui/title.gd:")})

    def test_invalid_feature_rows_fail(self):
        old, new = inv.Tree(self.index["godot"]), inv.Tree(self.index["zig"])
        base = "sample|construct|Thing|scripts/main.gd:1|src/view.zig:1|mapped|Try an action."
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(inv, "FIX", Path(folder)):
            for bad in (base + "\n" + base, base.replace("mapped", "passed"),
                        base.replace("construct", "unknown"), base.replace("mapped", "unlocated"),
                        base.replace("src/view.zig:1", "-"), base.replace(":1", ":9999999"),
                        base.replace("scripts/main.gd", "scripts/absent.gd")):
                with self.subTest(line=bad), self.assertRaises(ValueError):
                    (Path(folder) / "bad.psv").write_text(bad)
                    inv.features(old, new, self.index["routes"])


if __name__ == "__main__":
    unittest.main()
