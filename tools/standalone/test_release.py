"""Check export selection without running a build or requiring Git."""
from pathlib import PurePosixPath
import unittest

import release


class SourceSelectionTest(unittest.TestCase):
    def test_build_inputs_reach_both_export_filters(self):
        # git archive only sends declared paths to the file filter.
        for name in ("play", "tools/view.sh", "tests/launcher.sh", "assets/boot.png",
                     "data/scenery.dpz", "tools/environment/simplify.py", "tools/standalone/art/scenery_lods.py",
                     "tools/standalone/art/hud.py", "src/viewer/pinball.svg",
                     "src/ui/clay/layout.c", "src/ui/clay/clay.h", "src/ui/clay/LICENSE",
                     "assets/standalone/icons/atlas.json", "assets/fonts/sourcesans3/SourceSans3.ttf",
                     "tests/fixtures/paritydiff/mechanics.tsv", "tests/fixtures/paritydiff/parks/showcase.save",
                     "tests/fixtures/uidiff/godot-0.3.1.jsonl"):
            with self.subTest(name=name):
                self.assertTrue(any(PurePosixPath(name).is_relative_to(p) for p in release.PREFIXES))
                self.assertTrue(release.source_file(name))

    def test_export_exceptions_are_exact(self):
        for name in ("play.bak", "assets/other.png", "assets/boot.png.bak", "tools/standalone/art/other.c",
                     "tools/standalone/art/menu.o", *release.GENERATED):
            with self.subTest(name=name):
                self.assertFalse(release.source_file(name))


if __name__ == "__main__":
    unittest.main()
