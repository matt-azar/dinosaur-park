"""Run one Low benchmark with an isolated profile and the Linux pacing probe."""
import argparse
import fcntl
import os
from pathlib import Path
import re
import subprocess
import sys
import time


def render_ns(folder):
    # Multiple descriptors can refer to the same i915 client.
    clients = {}
    for path in folder.iterdir():
        try:
            data = path.read_text()
        except OSError:
            continue
        client = re.search(r"drm-client-id:\s+(\d+)", data)
        busy = re.search(r"drm-engine-render:\s+(\d+) ns", data)
        if client and busy:
            clients[client[1]] = int(busy[1])
    return sum(clients.values())


def number(path):
    try:
        return int(path.read_text())
    except OSError:
        return -1


def run(args, root):
    root.mkdir()
    env = {k: v for k, v in os.environ.items() if not k.startswith("PACE_")}
    for var, name in (("PARK_PROFILE", "profile"), ("XDG_CONFIG_HOME", "config"),
                      ("XDG_DATA_HOME", "data")):
        (root / name).mkdir()
        env[var] = str(root / name)
    env.update(PARK_CONSOLE="1", PARK_AUDIO=str(Path.cwd() / "assets"),
               PARK_STAFF=str(Path.cwd() / "assets/staff"), PARK_ADVICE=str(Path.cwd() / "assets/dave"),
               LD_PRELOAD=str(args.tools / "probe.so"), PACE_TRACE=str(root / "trace"))
    if args.vsync:
        env["PACE_VSYNC"] = "1"
    if args.depth:
        env["PACE_DEPTH"] = str(args.depth)
    if args.phase_ms is not None:
        env["PACE_PHASE"] = str(args.phase_ms)
    if args.pace or args.phase_ms is not None:
        env["PACE_30"] = "1"
    if args.control:
        env["PACE_CONTROL"] = "1"
    cmd = [args.viewer, "--benchmark", args.save, "--quality", "low", "--mute", "--size", args.size,
           "--route", args.route, "--seconds", str(args.seconds), "--speed", str(args.speed),
           "--warmup", "2", "--threads", "1", "--output", str(root / "frames.csv")]
    reader = None
    with (root / "log").open("w") as log, (root / "gpu").open("w") as gpu, (root / "reads").open("w") as reads:
        print(args, file=log, flush=True)
        try:
            if args.pressure:
                reader = subprocess.Popen([args.tools / "pressure", args.pressure, str(args.cpu)], stdout=reads)
                time.sleep(3)  # Idle reference before launching the viewer.
            print("launch", time.monotonic_ns(), file=log, flush=True)
            with subprocess.Popen(cmd, stdout=log, stderr=log, env=env) as proc:
                folder = Path("/proc", str(proc.pid), "fdinfo")
                try:
                    while proc.poll() is None:
                        if reader and reader.poll() is not None:
                            raise RuntimeError("Pressure worker failed")
                        try:
                            busy = render_ns(folder)
                        except FileNotFoundError:
                            break
                        print(time.monotonic_ns(), busy, number(args.clock), number(args.temp), file=gpu)
                        time.sleep(.2)
                finally:
                    if proc.poll() is None:
                        proc.terminate()
        finally:
            if reader:
                reader.terminate()
                reader.wait()
    if proc.returncode or not (root / "frames.csv").is_file():
        raise SystemExit((root / "log").read_text()[-1000:])
    if not args.control and not (root / "trace").is_file():
        raise SystemExit("Probe did not intercept benchmark mode setting")
    for line in (root / "log").read_text().splitlines():
        if line.startswith("BENCH "):
            print(root.name, *line.split()[1:3], *line.split()[4:7], line.split()[10], line.split()[-1])


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("tools", type=lambda x: Path(x).resolve(), help="build.sh output directory")
    p.add_argument("viewer")
    p.add_argument("save")
    p.add_argument("output", type=Path, help="new result directory")
    p.add_argument("--route", choices=["showcase", "walk"], default="showcase")
    p.add_argument("--seconds", type=int, default=10)
    p.add_argument("--speed", type=int, choices=[1, 2, 4], default=1)
    p.add_argument("--size", default="941x1030")
    p.add_argument("--vsync", action="store_true")
    p.add_argument("--depth", type=int, choices=[1, 2, 3])
    p.add_argument("--pace", action="store_true", help="space submissions by at least 1/30 second")
    p.add_argument("--phase-ms", type=int, choices=range(16),
                   help="pace at two refreshes using this offset after vblank on a 60 Hz output")
    p.add_argument("--control", action="store_true", help="fixed size and mode without frame tracing")
    p.add_argument("--pressure", choices=["cache", "memory"])
    p.add_argument("--cpu", type=int, default=3)
    p.add_argument("--clock", type=Path, default=Path("/sys/class/drm/card1/gt_act_freq_mhz"))
    p.add_argument("--temp", type=Path, default=Path("/sys/class/thermal/thermal_zone7/temp"))
    options = p.parse_args()
    if (options.pace or options.phase_ms is not None) and options.control:
        p.error("Pacing requires tracing")
    turn = Path(__file__).resolve().parents[2] / "turn.sh"
    if not os.environ.get("DINOPARK_HAS_TURN") and turn.exists():
        os.execv(turn, ["turn.sh", sys.executable, *sys.orig_argv[1:]])  # one heavy job at a time
    lock = Path.home() / ".cache/dinopark-agents/gpu.lock"
    lock.parent.mkdir(parents=True, exist_ok=True)
    with lock.open("a") as handle:
        if os.environ.get("DINOPARK_HAS_TURN") != "1":  # a turn holds it already
            fcntl.flock(handle, fcntl.LOCK_EX)
        run(options, options.output.resolve())
