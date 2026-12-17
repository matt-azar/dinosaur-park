"""Check the status CLI against an isolated dev branch and its index."""
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


STATUS = Path(__file__).resolve().with_name("status.sh")
BACKLOG = """## Backlog

### pool-4 · UI
State: claimed 2026-12-15 · Codex@mjapc

## In flight under the old format
"""
ACTIVE = """## Claimed

- 2026-12-15 · Codex@mjapc · pool-4 UI · `engine/src/ui/hud.zig` · `docs/handoffs/ui.md`
- 2026-12-15 · Grok Build@dellpc · Other work · `engine/src/ui/{menu,map}.zig` · `docs/handoffs/other.md`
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

    def commit(self, age=0):
        subprocess.run(["git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                        "commit", "-qm", "Fixture", "-m", "Agent: Codex@mjapc"],
                       cwd=self.repo, check=True,
                       env=dict(os.environ, GIT_COMMITTER_DATE=f"@{int(time.time()) - age} +0000"))

    def check(self, code, flag="--check-claims", *args):
        result = subprocess.run(
            [STATUS, "--repo", self.repo, flag, *args], capture_output=True, text=True,
            env=dict(os.environ, DINOPARK_AGENTS_STATE=str(self.repo / "state"), COLUMNS="200",
                     DINOPARK_AGENTS_HOST="mjapc", PATH=str(self.repo) + ":" + os.environ["PATH"]),
            timeout=15,
        )
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result.stdout

    def test_legacy_claim_and_unstaged_overlap(self):
        (self.docs / "ACTIVE.md").write_text(ACTIVE.replace("menu", "hud"))
        self.check(0)

    def test_staged_overlap(self):
        for path in ("engine/src/ui/hud.zig", "engine/src/ui/{menu,hud}.zig"):
            with self.subTest(path=path):
                self.stage(ACTIVE.replace("engine/src/ui/{menu,map}.zig", path))
                (self.docs / "ACTIVE.md").write_text(ACTIVE)
                self.assertIn("engine/src/ui/hud.zig", self.check(1))

    def test_owner_or_state_mismatch(self):
        for state in ("open", "claimed 2026-12-15 · Codex@cloud-abcd"):
            with self.subTest(state=state):
                self.stage(backlog=BACKLOG.replace("claimed 2026-12-15 · Codex@mjapc", state))
                self.assertIn("pool-4", self.check(1))

    def test_folder_covers_child_in_either_order(self):
        for active in (ACTIVE.replace("engine/src/ui/hud.zig", "engine/src/ui/"),
                       ACTIVE.replace("engine/src/ui/{menu,map}.zig", "engine/src/ui")):
            self.stage(active)
            self.assertIn("engine/src/ui/", self.check(1))
        self.stage(ACTIVE.replace("engine/src/ui/hud.zig", "engine/src/u/"))
        self.check(0)

    def test_duplicate_or_missing_claim(self):
        self.stage(ACTIVE.replace("Other work", "pool-4 Other work"))
        self.assertIn("pool-4 claimed twice", self.check(1))
        self.stage(ACTIVE.replace("pool-4", "pool-40"))
        output = self.check(1)
        self.assertIn("pool-4 claimed", output)
        self.assertIn("pool-40 is missing", output)

    def test_baseline_failure_cannot_have_two_investigators(self):
        note = "- 2026-12-16 · Codex@mjapc · failure aabbeeff00112233/buslinetest · baseline · notes\n"
        self.stage(ACTIVE + note)
        self.check(0)
        self.stage(ACTIVE + note + note.replace("mjapc", "dellpc"))
        self.assertIn("already assigned", self.check(1))
        self.stage(ACTIVE + note.replace("aabb", ""))
        self.assertIn("Malformed failure", self.check(1))

    def test_metrics_ignore_old_and_moving_inputs(self):
        self.commit()
        state = self.repo / "state"
        state.mkdir()
        now = int(time.time())
        event = f"{now}\tagent\titem-2\tlaunched\ttoken\n"
        (state / "dispatch.tsv").write_text(event + event.replace(str(now), "1"))
        run = f"{now}\tkey\t8\t1\t20\t4\t1\n"
        (state / "suites.tsv").write_text(run * 2 + run[:-2] + "0\n")
        output = self.check(0, "--once", "--metrics")
        self.assertIn("launched 1", output)
        self.assertIn("3 runs, 1 repeated inputs, 3 failed tests, 12s waiting", output)
        self.assertNotIn("LAST 7 DAYS", self.check(0, "--once"))

    def test_duplicate_backlog_id(self):
        self.stage(backlog=BACKLOG.replace("## In flight", "### pool-4 · Another task\nState: open\n## In flight"))
        self.assertIn("pool-4 appears twice", self.check(1))

    def test_missing_index_entry(self):
        self.git("update-index", "--force-remove", "docs/handoffs/ACTIVE.md")
        self.check(2)

    def test_pane_warns_from_origin_even_with_clean_index(self):
        self.stage(ACTIVE.replace("menu", "hud"))
        self.commit()
        self.stage()
        self.assertIn("engine/src/ui/hud.zig", self.check(0, "--once"))

    def test_unclaimed_state_keeps_an_agent(self):
        for state in ("open", "waiting on item-5"):
            self.stage("## Claimed\n", BACKLOG.replace("claimed 2026-12-15", state))
            self.assertIn("pool-4 names an agent", self.check(1))

    def test_signed_commit_age_and_live_agent_on_another_item(self):
        self.commit(age=7201)
        output = self.check(0, "--once")
        self.assertIn("Codex@mjapc has no signed commit", output)
        self.assertIn("Grok Build@dellpc has no signed commit", output)
        self.assertIn("pool-4 claimed by Codex@mjapc with no live run", output)
        self.stage(ACTIVE + "\n")
        self.commit()
        state = self.repo / "state"
        state.mkdir()
        (state / "codex.current").write_text("item-1 absent 0\n")
        with subprocess.Popen(["dinopark-agent-run", "20"], executable="sleep") as process:
            try:
                (state / "codex.pid").write_text(str(process.pid))
                output = self.check(0, "--once")
                self.assertNotIn("WARNING  Codex@mjapc", output)
                self.assertNotIn("no live run", output)
                self.assertIn("codex@mjapc  item-1", output)
            finally:
                process.terminate()

    def test_numbered_remote_run_only_when_reachable(self):
        self.stage(ACTIVE.replace("Codex@mjapc", "Grok Build@dellpc-2"),
                   BACKLOG.replace("Codex@mjapc", "Grok Build@dellpc-2"))
        self.commit()
        ssh = self.repo / "ssh"
        for reply, expected in (("exit 1", False), ("exit 0", True),
                                ("printf 'grok-2\\tpool-4\\t60\\t\\tworking\\n'", False)):
            ssh.write_text("#!/bin/sh\n" + reply + "\n")
            ssh.chmod(0o700)
            output = self.check(0, "--once", "--host", "dellpc")
            self.assertEqual("with no live run" in output, expected, output)

    def test_open_handoffs_follow_backlog_and_shared_work(self):
        for name, title in (("ui", "UI"), ("finished", "Ready"), ("other", "Item-90"),
                            ("legacy", "Waiting on review")):
            (self.docs / f"{name}.md").write_text(f"# {title}\n\nStatus: open\n")
        self.stage(backlog=BACKLOG.replace("## In flight", """
### item-5 · Split
State: done
Handoff: `docs/handoffs/ui.md`
### item-6 · Finished
State: done
Handoff file: `docs/handoffs/finished.md`
## In flight"""))
        self.commit()
        (self.docs / "finished.md").write_text("# Finished\nStatus: done\n")
        output = self.check(0, "--once")
        self.assertIn("finished.md still open (item-6 done)", output)
        self.assertIn("other.md still open (item-90 missing)", output)
        self.assertNotIn("ui.md still open", output)
        self.assertNotIn("legacy.md still open", output)


if __name__ == "__main__":
    unittest.main()
