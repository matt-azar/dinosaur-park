"""Exercise the actual CLI against temporary repositories, never a real agent."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from records import ROOT, encode, filename, read, state, validate
from work import clone_id

WORK = Path(__file__).resolve().with_name("work.py")
OWNER = "Codex@dellpc-2"


def task(**changes):
    return dict(dict(title="Path checks", goal="Check every path", accept="Overlaps fail",
                     rank=1, state="open", handoff="docs/handoffs/test.md"), **changes)


class AssignmentTests(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.repo = Path(home.name)
        self.git("init", "-qb", "dev")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.org")
        (self.repo / ROOT).mkdir(parents=True)
        self.path = self.repo / filename("item-1")
        self.path.write_bytes(encode(task()))
        self.git("add", ".")
        self.git("commit", "-qm", "Initial")
        self.git("remote", "add", "origin", ".")
        self.git("fetch", "-q", "origin")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, text=True)

    def work(self, *args, fail=False):
        result = subprocess.run([WORK, "--repo", self.repo, *args], capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, not fail, result.stderr or result.stdout)
        return result.stderr if fail else result.stdout

    def operate(self, cmd, *args, **kwargs):
        return self.work(cmd, "item-1", "--owner", OWNER, *args, **kwargs)

    def test_independent_records_and_dependencies(self):
        self.work("new", "--goal", "Check records", "--title", "second", "--accept", "no drift",
                  "--owner", OWNER, "--path", "src/ui/", "--need", "gpu")
        self.assertEqual(self.git("diff", "--cached", "--name-only").strip(), filename("item-2"))
        self.assertIn("src/ui/", self.work("active"))
        self.work("pause", "item-2", "--owner", OWNER, "--next", "wait for validation",
                  "--state", "waiting", "--after", "item-1")
        self.work("claim", "item-2", "--owner", OWNER, "--path", "src/ui", fail=True)
        self.operate("claim", "--path", "tools/agents/")
        self.operate("finish", "--checks", "unit tests")
        records = read(self.repo)
        self.assertEqual(state(records, "item-2"), "open")
        self.work("claim", "item-2", "--owner", OWNER, "--path", "src/ui/")
        self.assertNotIn("after", read(self.repo)["item-2"])

    def test_scope_wrong_owner_invalid_paths_and_unstaged_data(self):
        for path in ("", "/abs", "../oops", "src/**", "file, other", "src/{a,b}", "./a", ".git/config"):
            self.operate("claim", "--path", path, fail=True)
        self.operate("claim", "--path", "src/game/")
        self.work("scope", "item-1", "--owner", "Other@dellpc", "--path", "docs", fail=True)
        self.operate("scope", "--path", "src/view.zig", "--drop", "src/game/")
        self.assertEqual(read(self.repo)["item-1"]["paths"], ["src/view.zig"])
        self.path.write_text("pending local changes")
        self.operate("scope", "--path", "data", fail=True)
        self.assertEqual(self.path.read_text(), "pending local changes")

    def test_review_and_recovery(self):
        self.operate("claim", "--path", "src/saves", "--risk", "saves")
        self.operate("progress", "--checks", "restart passed", "--next", "review")
        self.git("commit", "-qm", "Checkpoint")
        self.git("fetch", "-q", "origin")
        (self.repo / "unfinished").write_text("private work")
        before = self.git("status", "--porcelain")
        output = self.work("recover", "item-1")
        for value in ("unfinished", OWNER, "restart passed"):
            self.assertIn(value, output)
        self.assertEqual(self.git("status", "--porcelain"), before)
        self.operate("finish", "--checks", "OK", fail=True)
        self.operate("review", "--by", OWNER, "--summary", "OK", fail=True)
        self.operate("review", "--by", "second-reader", "--summary", "OK", "--revision", "HEAD^")
        self.operate("finish", "--checks", "OK", fail=True)
        self.operate("review", "--by", "second-reader", "--summary", "replayed")
        self.operate("finish", "--checks", "OK")
        self.assertNotIn("owner", read(self.repo)["item-1"])
        self.work("reopen", "item-1", "--next", "new regression")
        self.assertNotIn("review", read(self.repo)["item-1"])

    def test_bad_schema_cycles_and_duplicate_keys(self):
        for change in [dict(needs=["macos"]), dict(state="claimed", owner=OWNER, mode="manual", paths=[]),
                       dict(owner=OWNER), dict(after="item-2", state="waiting", next="build"),
                       dict(state="done"), dict(rank=True), dict(unknown="field")]:
            with self.assertRaises(ValueError):
                validate({"item-1": task(**change)})
        with self.assertRaisesRegex(ValueError, "cycle"):
            validate({"item-1": task(state="waiting", after="item-2", next="a"),
                      "item-2": task(state="waiting", after="item-1", next="b")})
        self.path.write_text('{"owner":"a","owner":"b"}')
        self.git("add", ".")
        self.assertIn("duplicate field", self.work("list", fail=True))

    def test_adopt_exact_watcher(self):
        run = dict(clone=clone_id(self.repo), token="example1234", base=self.git("rev-parse", "HEAD").strip())
        self.path.write_bytes(encode(task(state="reserved", mode="watcher", owner=OWNER, run=run)))
        self.git("add", ".")
        self.operate("claim", "--path", "src/ui", fail=True)
        self.operate("claim", "--path", "src/ui", "--token", "unrelated", fail=True)
        self.operate("claim", "--path", "src/ui", "--token", run["token"])
        self.assertEqual(read(self.repo)["item-1"]["run"], run)

    def test_only_stage_owned_record(self):
        (self.repo / "private").write_text("local")
        self.operate("claim", "--path", "tools")
        self.assertEqual(self.git("diff", "--cached", "--name-only").strip(), filename("item-1"))
        self.assertEqual(json.loads(self.work("show", "item-1", "--rev", "HEAD"))["state"], "open")
