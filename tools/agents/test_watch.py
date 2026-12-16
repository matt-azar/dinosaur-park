"""Run the real watcher against a local dev remote and a harmless fake agent."""
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


WATCH = Path(__file__).resolve().with_name("watch.sh")


class WatchChecks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        home = Path(temp.name)
        self.state = home / "state files"
        self.state.mkdir()
        self.repo = home / "repo"
        self.docs = self.repo / "docs/handoffs"
        self.docs.mkdir(parents=True)
        self.git("init", "-q", "-b", "dev")
        self.git("remote", "add", "origin", ".")
        # No service, desktop notifications, credentials or real agent.
        (home / "notify-send").symlink_to("/bin/true")
        self.env = dict(HOME=str(home), PATH=f"{home}:/usr/bin:/bin",
                        DINOPARK_AGENTS_ONLY="codex-2", DINOPARK_AGENTS_HOST="mjapc",
                        DINOPARK_AGENTS_HERDR="off", DINOPARK_AGENTS_STATE=str(self.state),
                        CODEX_2_CLONE=str(self.repo), CODEX_BIN="/bin/true")
        self.name = "Codex@mjapc-2"

    def git(self, *args):
        subprocess.run(["git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                        *args], cwd=self.repo, check=True)

    def file(self, suffix):
        return self.state / ("codex-2." + suffix)

    def publish(self, state="open", owner=""):
        claim = ""
        if owner:
            claim = f"- 2026-12-15 · {owner} · item-2 two · `a` · `b`"
            state = f"claimed 2026-12-15 · {owner}"
        (self.docs / "ACTIVE.md").write_text("## Claimed\n" + claim + "\n")
        (self.docs / "assignments.md").write_text(
            f"## Backlog\n### item-1 · one\nState: waiting\n### item-2 · two\nState: {state}\n")
        self.git("add", "docs")
        self.git("commit", "-qm", state)

    def watch(self, *args):
        result = subprocess.run([WATCH, *(args or ["--once"])], env=self.env, cwd=self.repo,
                                text=True, capture_output=True, check=True, timeout=10)
        return result.stdout

    def ended(self, item="item-2", code=0):
        log = self.state / "previous.log"
        log.write_text(f"[watch] ended, exit {code}\n")
        self.file("current").write_text(f"{item} {log} {int(time.time())}\n")
        self.file("started").write_text(item + "\n")

    def launch(self):
        self.assertIn("started on item item-2", self.watch())
        log = self.file("current").read_text().partition(" ")[2].rpartition(" ")[0]
        for _ in range(200):
            if Path(log).exists() and "ended, exit 0" in Path(log).read_text():
                return Path(log).with_suffix(".prompt").read_text()
            time.sleep(.025)
        self.fail("fake run never finished")

    def test_reopen_until_third_start(self):
        self.publish()
        self.ended()
        self.launch()
        self.publish("waiting on item-1")
        self.assertNotIn("started on item", self.watch())
        self.publish()
        self.launch()
        self.assertIn("no open item", self.watch())
        self.assertEqual(self.file("started").read_text().split(), ["item-2"] * 3)

    def test_recover_actual_claim_once_even_with_unfinished_edits(self):
        self.publish(owner=self.name)
        self.ended("item-1")
        (self.repo / "unfinished").write_text("work")
        self.assertIn("without closing item-2", self.launch())
        self.assertIn("WARNING: item-2 still claimed", self.watch())
        self.assertNotIn("started on item", self.watch())
        self.assertEqual((self.repo / "unfinished").read_text(), "work")
        self.assertEqual(self.file("started").read_text().split(), ["item-1", "item-2"])

    def test_quick_failure_pauses_before_recovery(self):
        self.publish(owner=self.name)
        self.ended(code=1)
        self.assertIn("paused", self.watch())
        self.assertTrue(self.file("paused").exists())
        self.watch("--retry", "codex-2")
        self.assertIn("without closing item-2", self.launch())

    def test_third_start_limits_recovery(self):
        self.publish(owner=self.name)
        self.ended()
        self.file("started").write_text("item-2\n" * 3)
        self.assertIn("WARNING: item-2 still claimed", self.watch())
        self.assertFalse(self.file("current").exists())

    def test_release_clears_recovery(self):
        self.publish(owner=self.name)
        self.ended()
        self.launch()
        self.publish("open (carry on from handoff)")
        self.assertNotIn("without closing", self.launch())
        self.assertFalse(self.file("resume").exists())

    def test_no_recovery_for_manual_or_other_claim(self):
        self.publish(owner=self.name)
        self.assertNotIn("started on item", self.watch())
        self.publish(owner="Codex@mjapc")
        self.ended()
        self.assertNotIn("started on item", self.watch())


if __name__ == "__main__":
    unittest.main()
