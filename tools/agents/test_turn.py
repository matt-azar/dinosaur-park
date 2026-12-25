"""tools/turn.sh with pretend temperatures and its own locks, so no test waits for the real turn."""
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TURN = ROOT / "tools/turn.sh"


class TurnTests(unittest.TestCase):
    def setUp(self):
        top = tempfile.TemporaryDirectory()
        self.addCleanup(top.cleanup)
        self.top = Path(top.name).resolve()
        self.sensor = self.top / "sensors/hwmon0"
        self.sensor.mkdir(parents=True)
        (self.sensor / "name").write_text("coretemp\n")
        self.heat(50)
        (self.top / "card").write_text("40\n")
        fake = self.top / "bin"
        fake.mkdir()
        # The real card and any real open game are not under test.
        for name, body in {"nvidia-smi": f"cat {self.top}/card", "pgrep": 'case " $* " in *" -a "*) exit 1 ;; esac\nexec /usr/bin/pgrep "$@"'}.items():
            (fake / name).write_text(f"#!/bin/sh\n{body}\n")
            (fake / name).chmod(0o755)
        self.environment = {k: v for k, v in os.environ.items() if k not in ("DINOPARK_HAS_TURN", "DINOPARK_SKIP_TURN")}
        self.environment |= {"HOME": str(self.top), "DINOPARK_SENSORS": str(self.top / "sensors"),
                             "DINOPARK_HEAT_TICK": "0.05", "PATH": f"{fake}:{os.environ['PATH']}"}
        self.turn_lock = self.top / ".local/state/heavy-job.lock"
        self.gpu_lock = self.top / ".cache/dinopark-agents/gpu.lock"
        self.suite_lock = self.gpu_lock.with_name("suite.lock")
        for lock in (self.turn_lock, self.gpu_lock):
            lock.parent.mkdir(parents=True)
            lock.touch()
        self.log = self.top / "log"

    def heat(self, degrees):
        (self.sensor / "temp1_input").write_text(f"{degrees * 1000}\n")

    def start(self, *command, **more):
        job = subprocess.Popen([str(c) for c in command], env=self.environment | more, stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)
        self.addCleanup(self.end, job)
        return job

    def end(self, job):
        try:
            os.killpg(job.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        job.communicate()

    def run_turn(self, *command, code=0, **more):
        job = self.start(*command, **more)
        out, err = job.communicate(timeout=20)
        self.assertEqual(job.returncode, code, err)
        return out, err

    def wait_for(self, check, what):
        end = time.monotonic() + 15
        while time.monotonic() < end:
            if check():
                return
            time.sleep(0.02)
        self.fail(what)

    def lines(self):
        return self.log.read_text().split() if self.log.exists() else []

    def test_one_at_a_time(self):
        body = f'echo in >>{self.log}; sleep 0.2; echo out >>{self.log}'
        jobs = [self.start(TURN, "bash", "-c", body) for _ in range(4)]
        for job in jobs:
            job.communicate(timeout=20)
            self.assertEqual(job.returncode, 0)
        self.assertEqual(self.lines(), ["in", "out"] * 4)

    def test_waits_for_either_lock_alone(self):
        for lock in (self.turn_lock, self.gpu_lock):
            with self.subTest(lock=lock.name):
                self.log.unlink(missing_ok=True)
                other = self.start("flock", lock, "bash", "-c", f"echo in >>{self.log}; sleep 0.4; echo out >>{self.log}")
                self.wait_for(self.lines, "the other job did not start")
                self.run_turn(TURN, "bash", "-c", f"echo mine >>{self.log}")
                other.communicate(timeout=20)
                self.assertEqual(self.lines(), ["in", "out", "mine"])

    def test_caller_that_holds_a_lock_goes_ahead(self):
        for held in ([self.gpu_lock], [self.turn_lock], [self.turn_lock, self.gpu_lock]):
            with self.subTest(held=[h.name for h in held]):
                outer = [part for lock in held for part in ("flock", lock)]
                self.assertEqual(self.run_turn(*outer, TURN, "echo", "ok")[0], "ok\n")

    def test_nested_and_exit_code(self):
        out, _ = self.run_turn(TURN, TURN, "bash", "-c", "echo $DINOPARK_HAS_TURN; exit 7", code=7)
        self.assertEqual(out, "1\n")

    def test_refuses_locks_it_covers(self):
        for lock in (self.gpu_lock, self.suite_lock):
            self.assertIn("leave out the flock", self.run_turn(TURN, "timeout", "9", "flock", lock, "true", code=2)[1])

    def test_ends_a_job_waiting_for_itself(self):
        _, err = self.run_turn(TURN, "bash", "-c", f"flock {self.gpu_lock} true || exit 9", code=9)
        self.assertIn("would wait forever", err)

    def test_suite_lock_holder_and_turn_holder(self):
        # An older recipe holds suite.lock and waits for the turn, whose holder wants suite.lock.
        first = self.start(TURN, "bash", "-c", f"echo in >>{self.log}; sleep 0.5; flock {self.suite_lock} true; exit 0")
        self.wait_for(self.lines, "the first job did not start")
        second = self.start("flock", self.suite_lock, TURN, "true")
        for job in (first, second):
            job.communicate(timeout=20)
            self.assertEqual(job.returncode, 0)

    def test_a_flock_that_got_its_lock_is_left_alone(self):
        self.run_turn(TURN, "bash", "-c", f"flock {self.suite_lock} sleep 0.6")

    def test_killed_job_gives_the_turn_back(self):
        first = self.start(TURN, "bash", "-c", f"echo in >>{self.log}; exec sleep 60")
        self.wait_for(self.lines, "the first job did not start")
        first.kill()
        self.run_turn(TURN, "true")

    def test_starts_cool(self):
        self.heat(85)
        job = self.start(TURN, "bash", "-c", f"echo in >>{self.log}")
        time.sleep(0.6)
        self.assertEqual(self.lines(), [])
        self.heat(60)
        self.assertIn("letting the computer cool", job.communicate(timeout=20)[1])
        self.assertEqual(self.lines(), ["in"])

    def test_rests_after_a_long_job(self):
        self.turn_lock.with_name("heavy-job.lock.long").touch()
        began = time.monotonic()
        self.run_turn(TURN, "true")
        self.assertGreater(time.monotonic() - began, 39 * 0.05)

    def test_waits_while_a_game_is_open(self):
        fake = self.top / "bin/pgrep"
        game = self.top / "game"
        game.write_text("1 /usr/bin/godot --path game\n2 godot --headless --path x\n")
        fake.write_text(fake.read_text().replace("exit 1", f"cat {game}; exit"))
        job = self.start(TURN, "bash", "-c", f"echo in >>{self.log}")
        time.sleep(0.6)
        self.assertEqual(self.lines(), [])
        game.write_text("2 godot --headless --path x\n")
        self.assertIn("until this game is closed: 1 /usr/bin/godot", job.communicate(timeout=20)[1])
        self.assertEqual(self.lines(), ["in"])

    def test_pauses_and_goes_on(self):
        job = self.start(TURN, "bash", "-c", f"while [ ! -e {self.top}/stop ]; do echo x >>{self.log}; sleep 0.02; done")
        self.wait_for(self.lines, "the job did not start")
        self.heat(91)
        time.sleep(0.5)
        state = lambda: Path(f"/proc/{job.pid}/stat").read_text().rsplit(")", 1)[1].split()[0]
        self.assertNotEqual(state(), "T")
        (self.top / "card").write_text("86\n")
        self.wait_for(lambda: state() == "T", "a hot card did not pause the job")
        (self.top / "card").write_text("40\n")
        self.heat(72)
        self.wait_for(lambda: state() != "T", "the job did not go on")
        self.heat(92)
        self.wait_for(lambda: state() == "T", "the job was not paused")
        time.sleep(0.1)
        before = len(self.lines())
        time.sleep(0.3)
        self.assertEqual(len(self.lines()), before)
        self.heat(73)
        time.sleep(0.3)
        self.assertEqual(state(), "T")
        self.heat(72)
        self.wait_for(lambda: len(self.lines()) > before, "the job did not go on")
        (self.top / "stop").touch()
        err = job.communicate(timeout=20)[1]
        self.assertIn("Times measured in this run are wrong", err)
        self.assertEqual(job.returncode, 0)

    def test_no_sensor_never_waits(self):
        (self.sensor / "name").write_text("nvme\n")
        out, _ = self.run_turn("flock", self.turn_lock, "env", TURN, "bash", "-c", "echo $DINOPARK_HAS_TURN")
        self.assertEqual(out, "none\n")

    def test_help_and_matt_do_not_wait(self):
        holder = self.start("flock", self.turn_lock, "bash", "-c", f"echo in >>{self.log}; sleep 60")
        self.wait_for(self.lines, "the holder did not start")
        self.assertEqual(self.run_turn(TURN, "printf", "%s", "--help")[0], "--help")
        self.assertEqual(self.run_turn(TURN, "echo", "x", DINOPARK_SKIP_TURN="1")[0], "x\n")
        self.assertIsNone(holder.poll())

    def test_every_gate_reaches_the_turn(self):
        # Each heavy script asks for the turn before it does anything, and only once.
        fake = self.top / "tools/turn.sh"
        fake.parent.mkdir()
        fake.write_text('#!/bin/sh\necho "turn: $*"\n')
        fake.chmod(0o755)
        gated = [p for d in ("tests", "tools") for p in (ROOT / d).rglob("*.sh")
                 if p != TURN and "/turn.sh" in p.read_text()]
        self.assertGreater(len(gated), 20)
        for path in gated:
            copy = self.top / path.relative_to(ROOT)
            copy.parent.mkdir(parents=True, exist_ok=True)
            copy.write_bytes(path.read_bytes())
            argument = "train" if path.parent.name == "training" else "some"
            with self.subTest(script=path.name):
                self.assertEqual(self.run_turn("bash", copy, argument)[0], f"turn: bash {copy} {argument}\n")
        for name in ("tests/unit.py", "tests/changed.py", "tools/balance/reserve.py"):
            self.assertIn('os.execv(ROOT / "tools/turn.sh"', (ROOT / name).read_text())


if __name__ == "__main__":
    unittest.main()
