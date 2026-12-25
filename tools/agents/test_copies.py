import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import work


class CopiesTests(unittest.TestCase):
    def setUp(self):
        top = tempfile.TemporaryDirectory()
        self.addCleanup(top.cleanup)
        self.top = Path(top.name).resolve()
        self.repo, self.home = self.top / "repo", self.top / "copies"
        self.environment = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.environment |= {"DINOPARK_COPIES": str(self.home), "XDG_CACHE_HOME": str(self.top / "cache"),
                             "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t",
                             "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t"}
        self.git(self.top, "init", "-q", "--bare", "-b", "dev", "origin.git")
        self.git(self.top, "clone", "-q", "origin.git", "repo")
        self.git(self.repo, "checkout", "-q", "-B", "dev")
        (self.repo / "tools/agents").mkdir(parents=True)
        # The disk of whoever runs the tests is not under test.
        source = (HERE / "copies.py").read_text().replace("KEEP_FREE = 10", "KEEP_FREE = -99").replace("KEEP_RECORDS = 3", "KEEP_RECORDS = -99")
        (self.repo / "tools/agents/copies.py").write_text(source)
        (self.repo / "build.zig").touch()
        (self.repo / ".gitignore").write_text("zig-out/\ncache/\n__pycache__/\n")
        self.commit(self.repo, "start")
        self.git(self.repo, "push", "-q", "origin", "dev")

    def git(self, folder, *arguments):
        return subprocess.run(["git", "-C", str(folder), *arguments], check=True, capture_output=True, text=True, env=self.environment).stdout

    def commit(self, folder, text):
        self.git(folder, "add", ".")
        self.git(folder, "commit", "-q", "-m", text)

    def run_copies(self, *arguments):
        done = subprocess.run([sys.executable, "-B", str(self.repo / "tools/agents/copies.py"), *arguments],
                              capture_output=True, text=True, env=self.environment, cwd=self.top)
        return done.returncode, done.stdout + done.stderr

    def refuses(self, name, words):
        code, said = self.run_copies("done", name)
        self.assertEqual(code, 1, said)
        self.assertIn(words, said)
        self.assertTrue((self.home / name).is_dir())

    def age(self, name):
        old = time.time() - 5 * 86400
        for top in (self.home / name, self.repo / ".git/worktrees" / name):
            for path in [top, *top.rglob("*")]:
                os.utime(path, (old, old), follow_symlinks=False)

    def test_done_keeps_what_is_not_on_github(self):
        self.assertEqual(self.run_copies("get", "one")[0], 0)
        copy = self.home / "one"
        (copy / "new").write_text("x")
        self.refuses("one", "uncommitted")
        self.commit(copy, "work")
        self.refuses("one", "not on GitHub")
        # A parent picks the commit onto dev after other work, so its id differs.
        (self.repo / "other").write_text("y")
        self.commit(self.repo, "other")
        self.git(self.repo, "cherry-pick", self.git(copy, "rev-parse", "HEAD").strip())
        self.git(self.repo, "push", "-q", "origin", "dev")
        (copy / "cache").mkdir()
        (copy / "cache/save").write_text("mine")
        self.refuses("one", "ignored files")
        shutil.rmtree(copy / "cache")
        sleeper = subprocess.Popen(["sleep", "60"], cwd=copy)
        try:
            self.refuses("one", "is using it")
        finally:
            sleeper.kill()
            sleeper.wait()
        (copy / "zig-out").mkdir()
        (copy / "zig-out/park").write_text("built")
        self.assertEqual(self.run_copies("done", "one"), (0, "Removed one.\n"))
        self.assertFalse(copy.exists())

    def test_limit_counts_copies_made_another_way_and_never_removes_them(self):
        old = self.top / "cache/dinopark-agents/pick"
        self.git(self.top, "clone", "-q", "origin.git", str(old))
        self.git(self.repo, "worktree", "add", "-q", "--detach", str(self.top / "hand"))
        for name in ("a", "b"):
            self.assertEqual(self.run_copies("get", name)[0], 0)
        code, said = self.run_copies("get", "c")
        self.assertEqual(code, 1)
        self.assertIn("4 is the most", said)
        self.assertIn(f"{old}  (not made by copies.py)", said)
        self.assertEqual(self.run_copies("get", "a")[0], 0)
        self.assertEqual(self.run_copies("done", "hand")[0], 1)
        self.run_copies("clean")
        self.assertTrue(old.is_dir() and (self.top / "hand").is_dir())

    def test_clean_takes_only_old_copies_that_are_safe(self):
        for name in ("old", "edited", "fresh"):
            self.assertEqual(self.run_copies("get", name)[0], 0)
        (self.home / "edited/new").write_text("x")
        self.age("old")
        self.age("edited")
        self.run_copies("list")  # looking must not count as touching
        self.run_copies("clean")
        self.assertEqual(sorted(p.name for p in self.home.iterdir() if p.is_dir()), ["edited", "fresh"])

    def test_finish_never_prunes_a_checkout(self):
        cache = self.top / "cache/dinopark-agents"
        for name in ("scratch", "copy/.git", "deep/copy/.git"):
            (cache / name).mkdir(parents=True)
        before = os.environ.get("XDG_CACHE_HOME")
        os.environ["XDG_CACHE_HOME"] = str(self.top / "cache")
        try:
            work.prune_caches(days=-1)
        finally:
            os.environ.pop("XDG_CACHE_HOME")
            if before is not None:
                os.environ["XDG_CACHE_HOME"] = before
        self.assertEqual(sorted(p.name for p in cache.iterdir()), ["copy", "deep"])


if __name__ == "__main__":
    unittest.main()
