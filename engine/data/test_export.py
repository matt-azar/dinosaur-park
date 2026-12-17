"""Run with python3 -B engine/data/test_export.py from the project root."""
import io
from pathlib import Path
import tempfile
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
        self.assertEqual(export.OUTPUT.read_bytes(), export.compile_data(SOURCE)[0])
        game = json.loads(export.compile_data(SOURCE)[0])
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

    def test_prices_and_compiled_constants_are_independent(self):
        data = json.loads(SOURCE)
        data["settings"]["start_fee"] = 123
        game, rules = export.compile_data(json.dumps(data))
        self.assertEqual(json.loads(game)["settings"]["start_fee"], 123)
        self.assertEqual(rules, export.RULES.read_bytes())
        data["simulation"]["visitors"]["base_rate"] = 0.03
        unchanged, updated = export.compile_data(json.dumps(data))
        self.assertEqual(unchanged, game)
        self.assertIn(b"pub const base_rate = 0.03;", updated)

    def test_ambiguous_or_invalid_inputs(self):
        with self.assertRaisesRegex(ValueError, "duplicate key"):
            export.compile_data(SOURCE.replace('"version": 1,', '"version": 1, "version": 1,'))
        data = json.loads(SOURCE)
        for member, key, value, message in (
            (data, "version", 88, "version"),
            (data["species"][0], "id", data["species"][1]["id"], "duplicate ID"),
            (data["species"][0], "model", "../foo", "identifier"),
            (data["simulation"]["posts"]["tour"], "wage", -100, "staff role"),
            (data["simulation"]["weather"], "storm_chance", float("inf"), "finite"),
        ):
            old = member[key]
            member[key] = value
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                export.compile_data(json.dumps(data))
            member[key] = old

    def test_check_reports_drift_without_writing(self):
        with tempfile.TemporaryDirectory() as tmp:
            args = ["export.py", "--output", tmp]
            with patch("sys.argv", args):
                export.main()
            for name in ("game.json", "rules.zig"):
                target = Path(tmp) / name
                good = target.read_bytes()
                target.write_bytes(b"old content")
                with patch("sys.argv", [*args, "--check"]), patch("sys.stderr", new_callable=io.StringIO) as stderr:
                    with self.assertRaises(SystemExit):
                        export.main()
                    self.assertIn(f"stale {name}", stderr.getvalue())
                    self.assertEqual(target.read_bytes(), b"old content")
                target.write_bytes(good)


if __name__ == "__main__":
    unittest.main()
