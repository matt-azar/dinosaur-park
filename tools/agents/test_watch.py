"""Run the real watcher against a local bare dev remote and harmless fake agents."""
from concurrent.futures import ThreadPoolExecutor
import fcntl
import json
import shutil
from records import encode
from test_work import task, WORK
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
        self.fixture_env = dict(HOME=str(home), PATH="/usr/bin:/bin")
        self.git("init", "-q", "-b", "dev")
        self.identity(self.repo)
        self.remote = home / "remote.git"
        self.git("init", "--bare", "-q", "-b", "dev", str(self.remote))
        self.git("remote", "add", "origin", str(self.remote))
        # No service, desktop notifications, credentials or real agent.
        (home / "notify-send").symlink_to("/bin/true")
        self.env = dict(HOME=str(home), PATH=f"{home}:/usr/bin:/bin",
                        DINOPARK_AGENTS_ONLY="codex-2", DINOPARK_AGENTS_HOST="mjapc",
                        DINOPARK_AGENTS_HERDR="off", DINOPARK_AGENTS_STATE=str(self.state),
                        CODEX_2_CLONE=str(self.repo), CODEX_BIN="/bin/true")
        self.name = "Codex@mjapc-2"

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.repo, env=self.fixture_env, check=True,
                              capture_output=True, text=True).stdout

    def identity(self, repo):
        self.git("-C", repo, "config", "user.name", "Test")
        self.git("-C", repo, "config", "user.email", "test@example.org")

    def dev(self, item="item-2"):
        return json.loads(self.git("--git-dir=" + str(self.remote), "show",
                                   f"dev:docs/handoffs/items/{item}.json"))

    def file(self, suffix):
        return self.state / ("codex-2." + suffix)

    def publish(self, state="open", owner="", second=False, **settings):
        directory = self.docs / "items"
        if directory.exists():
            self.git("pull", "--ff-only", "origin", "dev")
        directory.mkdir(exist_ok=True)
        def save(item, record):
            (directory / f"{item}.json").write_bytes(encode(record))
        save("item-1", task(state="waiting", next="approval", handoff="docs/handoffs/one.md"))
        if owner:
            state = "claimed"
            settings.update(mode="manual", owner=owner, paths=["a"])
        save("item-2", task(title="two", state=state, **settings))
        if second:
            save("pool-1", task(rank=2, title="second choice", handoff="docs/handoffs/second.md",
                                suits="Codex"))
        self.git("add", "docs")
        self.git("commit", "-qm", state)
        self.git("push", "-q", "origin", "dev")

    def adopt(self):
        self.git("pull", "--ff-only", "origin", "dev")
        token = self.file("dispatch").read_text().split()[1]
        subprocess.run([WORK, "--repo", self.repo, "claim", "item-2", "--owner", self.name,
                        "--token", token, "--path", "src/ui/"], env=self.fixture_env,
                       check=True, capture_output=True)
        self.git("commit", "-qm", "Adopt")
        self.git("push", "-q", "origin", "dev")

    def watch(self, *args, env=None, watcher=WATCH):
        result = subprocess.run([watcher, *(args or ["--once"])], env=env or self.env, cwd=self.repo,
                                text=True, capture_output=True, check=True, timeout=30)
        return result.stdout

    def ended(self, item="item-2", code=0):
        log = self.state / "previous.log"
        log.write_text(f"[watch] ended, exit {code}\n")
        self.file("current").write_text(f"{item} {log} {int(time.time())}\n")
        self.file("started").write_text(item + "\n")

    def finished(self, state, code=0):
        log = (state / "codex-2.current").read_text().partition(" ")[2].rpartition(" ")[0]
        for _ in range(200):
            if Path(log).exists() and f"ended, exit {code}" in Path(log).read_text():
                # The wrapper may still hold its lock while tee drains the log.
                with (state / "codex-2.pid.lock").open() as lock:
                    fcntl.flock(lock, fcntl.LOCK_EX)
                return Path(log).with_suffix(".prompt").read_text()
            time.sleep(.025)
        self.fail("fake run never finished")

    def launch(self):
        self.assertIn("started on item item-2", self.watch())
        return self.finished(self.state)

    def race(self):
        # Both watchers must see the same open item. Release their pushes only
        # when both clones reach the pre-push hook on the same bare origin.
        other = self.repo.parent / "other"
        self.git("clone", "-q", "-b", "dev", str(self.remote), str(other))
        self.identity(other)
        homes = [self.env, dict(self.env, HOME=str(other.parent / "home2"),
                                DINOPARK_AGENTS_HOST="dellpc", CODEX_2_CLONE=str(other),
                                DINOPARK_AGENTS_STATE=str(self.repo.parent / "other-state"))]
        for env in homes:
            env["BARRIER"] = str(self.repo.parent)
            hook = Path(env["CODEX_2_CLONE"]) / ".git/hooks/pre-push"
            hook.write_text("""#!/bin/sh
touch "$BARRIER/$DINOPARK_AGENTS_HOST"
for i in $(seq 1 300); do
    if [ -f "$BARRIER/mjapc" ] && [ -f "$BARRIER/dellpc" ]; then exit 0; fi
    sleep .025
done
exit 1
""")
            hook.chmod(0o700)
        with ThreadPoolExecutor(max_workers=2) as pool:
            messages = list(pool.map(lambda env: self.watch(env=env), homes))
        self.assertEqual(sum("dev moved" in msg for msg in messages), 1, messages)
        started = []
        for env in homes:
            state = Path(env["DINOPARK_AGENTS_STATE"])
            if (state / "codex-2.current").exists():
                self.finished(state)
                started.extend((state / "codex-2.started").read_text().split())
            self.assertEqual(self.git("-C", env["CODEX_2_CLONE"], "status", "--porcelain"), "")
        return sorted(started)

    def test_only_one_host_launches_for_one_item(self):
        self.publish()
        self.assertEqual(self.race(), ["item-2"])
        self.assertEqual(self.dev()["state"], "reserved")
        self.assertIn("token", self.dev()["run"])

    def test_losing_host_rechecks_and_takes_next_open_item(self):
        self.publish(second=True)
        self.assertEqual(self.race(), ["item-2", "pool-1"])
        claims = {self.dev()["owner"], self.dev("pool-1")["owner"]}
        self.assertIn("Codex@dellpc-2", claims)
        self.assertIn("Codex@mjapc-2", claims)

    def test_rejected_dispatch_never_starts_agent(self):
        self.publish()
        hook = self.remote / "hooks/pre-receive"
        hook.write_text("#!/bin/sh\nexit 1\n")
        hook.chmod(0o700)
        self.assertIn("could not reserve", self.watch())
        self.assertFalse(self.file("started").exists())
        self.assertFalse(self.file("current").exists())
        self.assertEqual(self.dev()["state"], "open")
        self.assertIn("\terror\t", (self.state / "dispatch.tsv").read_text())

    def test_failed_start_returns_original_state_before_pause_and_retry(self):
        self.publish(next="verification only")
        original = self.dev()
        before = self.git("rev-parse", "HEAD")
        self.assertIn("started on item", self.watch(env=dict(self.env, CODEX_BIN="/bin/false")))
        prompt = self.finished(self.state, code=1)
        marker = "item-2 dispatch " + self.file("dispatch").read_text().split()[1]
        self.assertIn(self.dev()["run"]["token"], marker)
        self.assertIn(marker, prompt)
        self.assertIn("paused", self.watch())
        self.assertEqual(self.dev(), original)
        self.assertEqual(self.git("rev-parse", "HEAD"), before)
        self.assertEqual(self.git("status", "--porcelain"), "")
        events = (self.state / "dispatch.tsv").read_text().splitlines()
        self.assertEqual([row.split("\t")[3] for row in events],
                         ["reserved", "launched", "released", "ended"])
        self.watch("--retry", "codex-2")
        self.assertNotIn(marker, self.launch())

    def test_orphaned_dispatch_needs_idle_wrapper_and_clean_clone(self):
        self.publish()
        self.launch()
        self.file("current").unlink()  # Launcher died after push but before recording run.
        self.file("pid").unlink(missing_ok=True)
        with self.file("pid.lock").open() as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.assertIn("waiting for launcher", self.watch())
            self.assertEqual(self.dev()["state"], "reserved")
        (self.repo / "unfinished").write_text("work")
        self.assertIn("unfinished work", self.watch())
        self.assertEqual(self.dev()["state"], "reserved")
        (self.repo / "unfinished").unlink()
        self.file("paused").write_text("item-2\n")
        self.assertIn("returned untouched", self.watch())
        self.assertEqual(self.dev()["state"], "open")

    def test_adoption_protects_real_claim_from_cleanup(self):
        self.publish()
        self.launch()
        self.adopt()
        self.assertIn("without closing item-2", self.launch())
        self.assertEqual(self.dev()["state"], "claimed")
        self.assertFalse(self.file("dispatch").exists())
        self.assertIn("\tadopted\t", (self.state / "dispatch.tsv").read_text())

    def test_superseded_token_never_released_or_recovered(self):
        self.publish()
        self.launch()
        self.git("pull", "--ff-only", "origin", "dev")
        path = self.docs / "items/item-2.json"
        token = self.file("dispatch").read_text().split()[1]
        path.write_text(path.read_text().replace(token, "newtoken"))
        self.git("commit", "-qam", "Another launcher")
        self.git("push", "-q", "origin", "dev")
        self.assertIn("another dispatch", self.watch())
        self.assertEqual(self.dev()["run"]["token"], "newtoken")
        self.assertEqual(self.file("started").read_text().split(), ["item-2"])

    def test_late_herdr_launch_cannot_restart_expired_run(self):
        self.publish()
        self.launch()
        script, = (self.state / "logs").glob("*.dinopark-agent-run")
        log = script.with_suffix(".log")
        log.unlink()
        self.file("current").write_text(f"item-2 {log} {int(time.time()) - 130}\n")
        self.assertIn("paused", self.watch())
        self.assertEqual(self.dev()["state"], "open")
        subprocess.run(["bash", script], env=self.env, check=True, timeout=10)
        self.assertEqual(log.read_text(), "[watch] launcher did not start, exit 125\n")

    def test_bundle_install_and_dry_check(self):
        self.publish()
        home = self.repo.parent
        (home / "systemctl").symlink_to("/bin/false")
        fake = home / "codex"
        fake.write_text("#!/bin/sh\necho --dangerously-bypass-approvals-and-sandbox -C -o\n")
        fake.chmod(0o700)
        copy = home / "watch.sh"
        copy.write_bytes(WATCH.read_bytes())
        copy.chmod(0o700)
        for helper in ("records.py", "work.py", "dispatch.py"):
            shutil.copy(WATCH.with_name(helper), home / helper)
        index = home / "other.index"
        index.write_text("operator index")
        env = dict(self.env, CODEX_BIN=str(fake), GIT_DIR=str(home / "unrelated"),
                   GIT_INDEX_FILE=str(index), GIT_WORK_TREE=str(home / "other-work"))
        self.assertIn("would take: item-2", self.watch("--install", watcher=copy, env=env))
        installed = home / ".local/share/dinopark-agents/watch.sh"
        self.assertEqual(installed.read_bytes(), WATCH.read_bytes())
        self.assertEqual(self.dev()["state"], "open")
        self.assertIn("started on item item-2", self.watch(watcher=installed, env=env))
        self.finished(self.state)
        self.assertEqual(index.read_text(), "operator index")

    def test_reopen_until_third_start(self):
        self.publish()
        self.ended()
        self.launch()
        self.publish("waiting", after="item-1", next="approval")
        self.assertNotIn("started on item", self.watch())
        self.publish()
        self.launch()
        self.assertIn("no open item", self.watch())
        self.assertEqual(self.file("started").read_text().split(), ["item-2"] * 3)

    def test_recover_actual_claim_once_even_with_unfinished_edits(self):
        self.publish()
        self.launch()
        self.adopt()
        (self.repo / "unfinished").write_text("work")
        self.assertIn("without closing item-2", self.launch())
        self.assertIn("WARNING: item-2 still claimed", self.watch())
        self.assertNotIn("started on item", self.watch())
        self.assertEqual((self.repo / "unfinished").read_text(), "work")
        self.assertEqual(self.file("started").read_text().split(), ["item-2", "item-2"])

    def test_quick_failure_pauses_before_recovery(self):
        self.publish()
        self.launch()
        self.adopt()
        self.ended(code=1)
        self.assertIn("paused", self.watch())
        self.assertTrue(self.file("paused").exists())
        self.watch("--retry", "codex-2")
        self.assertIn("without closing item-2", self.launch())

    def test_third_start_limits_recovery(self):
        self.publish()
        self.launch()
        self.adopt()
        self.ended()
        self.file("started").write_text("item-2\n" * 3)
        self.assertIn("WARNING: item-2 still claimed", self.watch())
        self.assertFalse(self.file("current").exists())

    def test_release_clears_recovery(self):
        self.publish()
        self.launch()
        self.adopt()
        self.ended()
        self.launch()
        self.publish(next="carry on from handoff")
        self.assertNotIn("without closing", self.launch())
        self.assertFalse(self.file("resume").exists())

    def test_mismatched_ended_item_never_resumes(self):
        self.publish()
        self.launch()
        self.adopt()
        self.ended("item-1")
        self.assertNotIn("started on item", self.watch())
        self.assertFalse(self.file("resume").exists())

    def test_recovery_cannot_follow_a_different_clone(self):
        self.publish()
        self.launch()
        self.adopt()
        other = self.repo.parent / "another"
        self.git("clone", "-q", str(self.remote), str(other))
        self.assertNotIn("started on item", self.watch(env=dict(self.env, CODEX_2_CLONE=str(other))))
        self.assertEqual(self.dev()["state"], "claimed")

    def test_old_run_does_not_own_a_new_manual_claim(self):
        self.publish(owner=self.name)
        self.ended()
        self.assertNotIn("started on item", self.watch())
        self.assertFalse(self.file("resume").exists())

    def test_unknown_capability_stops_dispatch(self):
        self.publish(needs=["macos"])
        self.assertIn("cannot validate", self.watch())
        self.assertEqual(self.dev()["state"], "open")

    def test_rank_beats_suits_and_needs_are_required(self):
        self.publish(second=True)
        self.launch()
        self.assertEqual(self.dev()["state"], "reserved")

    def test_skip_item_requiring_unavailable_gpu(self):
        self.publish(second=True, needs=["gpu"])
        self.assertIn("started on item pool-1", self.watch())
        self.finished(self.state)
        self.assertEqual(self.dev()["state"], "open")

    def test_no_recovery_for_manual_or_other_claim(self):
        self.publish(owner=self.name)
        self.assertNotIn("started on item", self.watch())
        self.publish(owner="Codex@mjapc")
        self.ended()
        self.assertNotIn("started on item", self.watch())


if __name__ == "__main__":
    unittest.main()
