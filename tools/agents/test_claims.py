"""Check the status CLI against an isolated dev branch and its index."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


STATUS = Path(__file__).resolve().with_name("status.sh")
BACKLOG = """## Backlog

### pool-4 · UI
State: claimed 2026-12-15 · Codex@mjapc

## In flight under the old format
"""
ACTIVE = """## Claimed

- 2026-12-15 · Codex@mjapc · pool-4 UI · `scripts/ui/hud.gd` · `docs/handoffs/ui.md`
- 2026-12-15 · Grok Build@dellpc · Other work · `scripts/ui/{menu,map}.gd` · `docs/handoffs/other.md`
"""


class ClaimChecks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.repo = Path(temp.name)
        self.docs = self.repo / "docs/handoffs"
        self.docs.mkdir(parents=True)
        self.git("init", "-q", "-b", "dev")
        self.git("remote", "add", "origin", ".")
        self.stage()

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.repo, check=True)

    def stage(self, active=ACTIVE, backlog=BACKLOG):
        (self.docs / "ACTIVE.md").write_text(active)
        (self.docs / "assignments.md").write_text(backlog)
        self.git("add", "docs")

    def check(self, code, flag="--check-claims"):
        result = subprocess.run(
            [STATUS, "--repo", self.repo, flag], capture_output=True, text=True,
            env=dict(os.environ, DINOPARK_AGENTS_STATE=str(self.repo / "state"), COLUMNS="200"),
            timeout=15,
        )
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result.stdout

    def test_legacy_claim_and_unstaged_overlap(self):
        (self.docs / "ACTIVE.md").write_text(ACTIVE.replace("menu", "hud"))
        self.check(0)

    def test_staged_overlap(self):
        for path in ("scripts/ui/hud.gd", "scripts/ui/{menu,hud}.gd"):
            with self.subTest(path=path):
                self.stage(ACTIVE.replace("scripts/ui/{menu,map}.gd", path))
                (self.docs / "ACTIVE.md").write_text(ACTIVE)
                self.assertIn("scripts/ui/hud.gd", self.check(1))

    def test_owner_or_state_mismatch(self):
        for state in ("open", "claimed 2026-12-15 · Codex@cloud-abcd"):
            with self.subTest(state=state):
                self.stage(backlog=BACKLOG.replace("claimed 2026-12-15 · Codex@mjapc", state))
                self.assertIn("pool-4", self.check(1))

    def test_folder_covers_child_in_either_order(self):
        for active in (ACTIVE.replace("scripts/ui/hud.gd", "scripts/ui/"),
                       ACTIVE.replace("scripts/ui/{menu,map}.gd", "scripts/ui")):
            self.stage(active)
            self.assertIn("scripts/ui/", self.check(1))
        self.stage(ACTIVE.replace("scripts/ui/hud.gd", "scripts/u/"))
        self.check(0)

    def test_duplicate_or_missing_claim(self):
        self.stage(ACTIVE.replace("Other work", "pool-4 Other work"))
        self.assertIn("pool-4 claimed twice", self.check(1))
        self.stage(ACTIVE.replace("pool-4", "pool-40"))
        output = self.check(1)
        self.assertIn("pool-4 claimed", output)
        self.assertIn("pool-40 is missing", output)

    def test_duplicate_backlog_id(self):
        self.stage(backlog=BACKLOG.replace("## In flight", "### pool-4 · Another task\nState: open\n## In flight"))
        self.assertIn("pool-4 appears twice", self.check(1))

    def test_missing_index_entry(self):
        self.git("update-index", "--force-remove", "docs/handoffs/ACTIVE.md")
        self.check(2)

    def test_pane_warns_from_origin_even_with_clean_index(self):
        self.stage(ACTIVE.replace("menu", "hud"))
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.org",
                 "commit", "-qm", "Conflicting claims")
        self.stage()
        self.assertIn("scripts/ui/hud.gd", self.check(0, "--once"))


if __name__ == "__main__":
    unittest.main()
