"""Run with python3 -B engine/data/test_export.py from the project root."""
import io
import json
import unittest
from unittest.mock import patch

if __package__:
    from . import export
else:
    import export


SOURCE = export.SOURCE.read_text(encoding="utf-8")


class ExportTest(unittest.TestCase):
    def test_catalog_matches_source(self):
        self.assertEqual(export.OUTPUT.read_bytes(), export.generate(SOURCE))
        game = json.loads(export.generate(SOURCE))
        self.assertEqual(game["version"], 1)
        species = game["species"]
        self.assertEqual(species[0]["id"], "edmontosaurus")
        self.assertEqual(species[-1]["id"], "tyrannosaurus")
        self.assertEqual(len(species[0]["color"]), 3)
        self.assertEqual(len(species[0]["social"]), 2)
        self.assertEqual(species[0]["thirst_rate"], 1.0 / 260.0)
        self.assertTrue(any(row.get("flies") for row in species))
        self.assertEqual(game["dig_sites"][0]["species"][0], {"id": "deinonychus", "weight": 3})
        buildings = {row["id"]: row for row in game["buildings"]}
        self.assertEqual(buildings["ranger_station"]["garage"]["bays"][0], [-2.985, 0.25])
        rules = {row["id"]: row["modes"] for row in game["rules"]}
        self.assertEqual(rules["survival"], 4 | 8)
        self.assertEqual(rules["saving"], 1 | 2 | 4)

    def test_expression_dependencies_and_comments(self):
        edited = SOURCE.replace("const START_FEE := 300", "const START_FEE := 123  # ( [ {")
        settings = export.catalog(edited)["settings"]
        self.assertEqual(settings["start_fee"], 123)
        self.assertEqual(settings["fee_anchor"], 123.0)
        self.assertIsInstance(settings["fee_anchor"], float)
        self.assertEqual(settings["map_sizes"], [128, 192, 256, 384])
        self.assertEqual(settings["concession_shares"], [0, 0.25, 0.5, 0.75, 1])

    def test_no_execution_or_unknown_fallbacks(self):
        for expr in ("unlisted()", "float.__name__", "UNKNOWN", "1 / 2", "Vector2i(1, 0.5)",
                     "float(a=1)", "1.0 / 0", "7.0 + 2.0", "[x for x in []]"):
            with self.subTest(expr=expr), self.assertRaisesRegex(ValueError, "CELL"):
                export.catalog(SOURCE.replace("const CELL := 2.0", f"const CELL := {expr}"))

    def test_duplicate_keys_and_ids(self):
        cases = [
            (SOURCE + "\nconst PARK := 1\n", "duplicate constant PARK"),
            (SOURCE.replace('"food_stand": {', '"restroom": {'), "duplicate key 'restroom'"),
            (SOURCE.replace('"diet":', '"cost": 1, "diet":', 1), "duplicate key 'cost'"),
            (SOURCE.replace('"id": "first_dino"', '"id": "open"'), "duplicate objective id"),
            (SOURCE.replace('"food_stand": {', '"food_stand": {"id": "other",'), "without an id"),
        ]
        for edit, message in cases:
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                export.catalog(edit)

    def test_missing_tables_are_errors(self):
        for key in (*export.TABLES, "RULES", "OBJECTIVES"):
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, f"missing constants: {key}"):
                export.catalog(SOURCE.replace(f"const {key}", f"const OLD_{key}"))

    def test_check_reports_stale_simulation_rules(self):
        with patch.object(export, "RULES") as output, patch("sys.argv", ["export.py", "--check"]):
            output.exists.return_value = True
            output.read_bytes.return_value = b"old rules"
            with patch("sys.stderr", new_callable=io.StringIO) as stderr, self.assertRaises(SystemExit):
                export.main()
            self.assertIn("stale rules.zig", stderr.getvalue())
            output.write_bytes.assert_not_called()

    def test_check_reports_drift_without_writing(self):
        with patch.object(export, "OUTPUT") as output, patch("sys.argv", ["export.py", "--check"]):
            output.exists.return_value = True
            output.read_bytes.return_value = b"{}"
            with patch("sys.stderr", new_callable=io.StringIO) as stderr, self.assertRaises(SystemExit):
                export.main()
            self.assertIn("stale game.json", stderr.getvalue())
            output.write_bytes.assert_not_called()


if __name__ == "__main__":
    unittest.main()
