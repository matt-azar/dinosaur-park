"""Check the status CLI against an isolated dev branch and its index."""
import os
from pathlib import Path
from records import encode, filename
from test_work import task
import subprocess
import tempfile
import time
import unittest


STATUS = Path(__file__).resolve().with_name("status.sh")

def manual(owner="Codex@mjapc", paths=None, **kwargs):
    return task(state="claimed", mode="manual", owner=owner, handoff="docs/handoffs/ui.md",
                paths=paths or ["src/ui/hud.zig"], **kwargs)


def watched(owner="Grok Build@dellpc-2"):
    run = dict(token="testtoken", clone="a" * 64, base="b" * 40)
    return task(state="claimed", mode="watcher", owner=owner, paths=["src/view.zig"], run=run)


class ClaimChecks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.repo = Path(temp.name)
        self.docs = self.repo / "docs/handoffs"
        self.docs.mkdir(parents=True)
        self.git("init", "-q", "-b", "dev")
        self.git("remote", "add", "origin", ".")
        self.stage("pool-4", manual())

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.repo, check=True)

    def stage(self, item, record):
        path = self.repo / filename(item)
        path.parent.mkdir(exist_ok=True)
        path.write_bytes(encode(record))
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
        return result.stdout + result.stderr

    def test_working_files_do_not_mask_staged_conflicts(self):
        self.stage("item-90", task(state="claimed", mode="manual", owner="Agent@other",
                                  paths=["src/ui/hud.zig"]))
        (self.repo / filename("item-90")).write_text("unstaged")
        self.assertIn("src/ui/hud.zig", self.check(1))

    def test_folder_in_either_order(self):
        for a, b in [("src/ui/", "src/ui/hud.zig"), ("src/ui/hud.zig", "src/ui/")]:
            self.stage("pool-4", manual(paths=[a]))
            self.stage("item-90", task(state="claimed", mode="manual", owner="Agent@other", paths=[b]))
            self.assertIn("src/ui/hud.zig", self.check(1))

    def test_disjoint_and_handoff_collision(self):
        self.stage("item-90", watched())
        self.check(0)
        self.stage("item-90", dict(watched(), handoff="docs/handoffs/ui.md"))
        self.assertIn("docs/handoffs/ui.md", self.check(1))

    def test_orphan_and_double_booking(self):
        self.stage("item-1", task(owner="Agent@host"))
        self.assertIn("inactive claim", self.check(1))
        self.stage("item-1", watched(owner="Codex@mjapc"))
        self.assertIn("already owns", self.check(1))

    def test_failure_id_and_duplicate_rejection(self):
        self.stage("failure-0123456789abcdef-income", task())
        self.check(0)
        (self.docs / "items/failure-bad-income.json").write_bytes(encode(task()))
        self.git("add", "docs")
        self.assertIn("invalid assignment ID", self.check(1))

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

    def test_legacy_markdown_claim_cannot_be_silently_ignored(self):
        (self.docs / "ACTIVE.md").write_text("## Claimed\n- 2026-12-17 · Old@host · item-2 · src/ui/ · ui.md\n")
        self.git("add", "docs")
        self.assertIn("legacy assignment", self.check(1))

    def test_missing_index_entry(self):
        self.git("update-index", "--force-remove", filename("pool-4"))
        self.assertIn("no assignment records", self.check(1))

    def test_pane_checks_origin_even_with_clean_index(self):
        self.stage("item-90", dict(watched(), paths=["src/ui/"]))
        self.commit()
        self.stage("item-90", watched())
        self.check(0)
        self.assertIn("src/ui/hud.zig", self.check(1, "--once"))

    def test_manual_run_is_not_a_missing_watcher(self):
        self.commit(age=7201)
        output = self.check(0, "--once")
        self.assertIn("Codex@mjapc has no signed commit", output)
        self.assertIn("[manual]", output)
        self.assertNotIn("no matching watcher", output)
        self.stage("pool-4", watched(owner="Codex@mjapc"))
        self.commit()
        state = self.repo / "state"
        state.mkdir()
        (state / "codex.current").write_text("item-1 absent 0\n")
        with subprocess.Popen(["dinopark-agent-run", "20"], executable="sleep") as process:
            try:
                (state / "codex.pid").write_text(str(process.pid))
                output = self.check(0, "--once")
                self.assertNotIn("WARNING  Codex@mjapc", output)
                self.assertIn("no matching watcher run", output)
                self.assertIn("codex@mjapc  item-1", output)
            finally:
                process.terminate()

    def test_numbered_remote_run_only_when_reachable(self):
        self.stage("pool-4", watched())
        self.commit()
        ssh = self.repo / "ssh"
        for reply, expected in (("exit 1", False), ("exit 0", True),
                                ("printf 'grok-2\\tpool-4\\t60\\t\\tworking\\n'", False)):
            ssh.write_text("#!/bin/sh\n" + reply + "\n")
            ssh.chmod(0o700)
            output = self.check(0, "--once", "--host", "dellpc")
            self.assertEqual("no matching watcher run" in output, expected, output)

    def test_open_handoffs_follow_backlog_and_shared_work(self):
        for name, title in (("ui", "UI"), ("finished", "Ready"), ("other", "Item-90"),
                            ("legacy", "Waiting on review")):
            (self.docs / f"{name}.md").write_text(f"# {title}\n\nStatus: open\n")
        done = task(state="done", completed_by="Agent@host",
                    checkpoint={"revision": "a" * 40, "checks": "ok"})
        self.stage("item-5", dict(done, handoff="docs/handoffs/ui.md"))
        self.stage("item-6", dict(done, handoff="docs/handoffs/finished.md"))
        self.commit()
        (self.docs / "finished.md").write_text("# Finished\nStatus: done\n")
        output = self.check(0, "--once")
        self.assertIn("finished.md still open (item-6 done)", output)
        self.assertIn("other.md still open (item-90 missing)", output)
        self.assertNotIn("ui.md still open", output)
        self.assertNotIn("legacy.md still open", output)


if __name__ == "__main__":
    unittest.main()
