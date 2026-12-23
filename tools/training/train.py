#!/usr/bin/env python3
"""Trains a Deinonychus pack. See README.md.

Proximal policy optimization (Schulman et al., 2017). All hunters share one
network and each acts on what it senses itself. The arenas run the network,
so Python only learns from whole stretches of hunting."""
import argparse
import csv
import json
import os
import pathlib
import shutil
import time
from types import SimpleNamespace

import numpy as np
import torch

import arena
import scoring
from brain import Brain

HERE = pathlib.Path(__file__).parent
RUNS = arena.CACHE / "runs"
TESTS = 777  # the seed of the test islands, never trained on


def options():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0], formatter_class=argparse.ArgumentDefaultsHelpFormatter)
    p.add_argument("name", help="what to call this run")
    p.add_argument("--minutes", type=float, default=30, help="how long to train")
    p.add_argument("--resume", metavar="RUN", help="start from this run's pack")
    p.add_argument("--pack", type=int, default=5, help="hunters, 1 to 6")
    p.add_argument("--herd", type=int, default=4, help="prey animals, 1 to 16")
    p.add_argument("--prey", default="edmontosaurus", help="any species in the catalog")
    p.add_argument("--growth", type=float, default=1, help="how grown the prey is, 0 to 1")
    p.add_argument("--prey-speed", type=float, default=1, help="prey running speed beside the game's")
    p.add_argument("--prey-health", type=float, default=1, help="bites it takes to kill, beside the game's")
    p.add_argument("--shared", type=float, help="use this in place of SHARED in scoring.py, 0 to 1")
    p.add_argument("--seconds", type=float, default=60, help="how long a hunt may last")
    p.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 2)), help="arenas at once")
    p.add_argument("--steps", type=int, default=512, help="decisions in each arena between two lessons")
    p.add_argument("--rate", type=float, default=1e-3, help="learning rate")
    p.add_argument("--curious", type=float, default=0.01, help="how strongly it is kept from settling on one habit")
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu", help="cuda learns on the graphics card, cpu without one")
    p.add_argument("--no-build", action="store_true", help="use the arena library as it is")
    return p.parse_args()


def results(hunts):
    """What a set of hunts came to, for the log."""
    kills = hunts[hunts[:, 0] > 0]
    mean = lambda rows, name: float(rows[:, arena.HUNT.index(name)].mean()) if len(rows) else 0.0
    return dict(hunts=len(hunts), kills=mean(hunts, "kill"), seconds=mean(kills, "seconds"), lost=mean(hunts, "lost"),
                hurt=mean(hunts, "hurt"), biters=mean(kills, "biters"), round=mean(kills, "round"), alarm=mean(hunts, "alarm"))


def advantages(reward, value, live, ends, foresight, trust=0.95):
    """Generalized advantage estimation, by decision and hunter."""
    out = np.zeros_like(reward)
    last = np.zeros(reward.shape[1], np.float32)
    for t in range(len(reward) - 1, -1, -1):
        on = 1 - ends[t]
        after = value[t + 1] if t + 1 < len(reward) else value[t]
        last = reward[t] + foresight * after * on - value[t] + foresight * trust * on * last
        last *= live[t]
        out[t] = last
    return out


def main():
    args = options()
    if not args.no_build:
        arena.build()
    torch.manual_seed(args.seed)
    shared = scoring.SHARED if args.shared is None else args.shared
    run = RUNS / args.name
    run.mkdir(parents=True, exist_ok=True)
    setup = dict(pack=args.pack, herd=args.herd, prey=args.prey, growth=args.growth, prey_speed=args.prey_speed,
                 prey_health=args.prey_health, seconds=args.seconds)
    (run / "setup.json").write_text(json.dumps(setup, indent=1))
    shutil.copy(HERE / "scoring.py", run / "scoring.py")

    probe = arena.Arena(**setup)
    sizes = probe.senses, probe.directions, probe.paces, probe.hidden
    probe.close()
    brain = Brain(*sizes)
    if args.resume:
        brain.load_state_dict(torch.load(RUNS / args.resume / "brain.pt", weights_only=True))
    brain.to(args.device)
    learner = torch.optim.Adam(brain.parameters(), lr=args.rate, eps=1e-5)

    game = arena.Farm(args.workers, TESTS, game=1, **setup)
    today = results(game.roll(None, 6000)[3])
    game.close()
    line = lambda r: f"kills {r['kills']:4.0%} in {r['seconds']:4.1f} s, {r['biters']:.1f} biters, round {r['round']:.2f}, lost {r['lost']:.2f}"
    print(f"today's hunting code:  {line(today)}  ({today['hunts']} hunts)", flush=True)
    (run / "today.json").write_text(json.dumps(today, indent=1))

    farm = arena.Farm(args.workers, args.seed, **setup)
    log = csv.writer(open(run / "log.csv", "w", newline=""))
    names = ["minutes", "decisions", "reward", *today, "entropy", "drift"]
    log.writerow(names)
    device = args.device
    scale, decisions, lesson, start = 1.0, 0, 0, time.time()
    recent = []
    while (minutes := (time.time() - start) / 60) < args.minutes:
        for group in learner.param_groups:
            group["lr"] = args.rate * max(0.1, 1 - minutes / args.minutes)
        seen, orders, events, hunts = farm.roll(brain.weights(), args.steps)
        e = SimpleNamespace(**{name: events[..., i] for i, name in enumerate(arena.EVENT)})
        pack, own = scoring.score(e)
        shape = pack.shape
        teams = (pack * e.here).reshape(shape[0], -1, args.pack)
        together = np.broadcast_to(teams.sum(-1, keepdims=True), teams.shape)
        teams = shared * together + (1 - shared) * teams
        reward = ((teams.reshape(shape) + own) * e.here).astype(np.float32)
        # A dead hunter no longer learns from the hunt.
        ends = np.maximum(e.over, e.died)
        live = e.here
        scale = 0.95 * scale + 0.05 * max(0.05, float(reward.std()) * 10) if lesson else max(0.05, float(reward.std()) * 10)
        seen = torch.from_numpy(seen.reshape(-1, sizes[0])).to(device)
        orders = torch.from_numpy(orders.reshape(-1, 2).astype(np.int64)).to(device)
        with torch.no_grad():
            likely, _, value = brain.judge(seen, orders)
        value_now = value.cpu().numpy().reshape(shape)
        gain = advantages(reward / scale, value_now, live, ends, scoring.FORESIGHT)
        target = torch.from_numpy((gain + value_now).ravel()).to(device)
        gain = torch.from_numpy(gain.ravel()).to(device)
        rows = torch.from_numpy(np.flatnonzero(live.ravel())).to(device)
        for _ in range(4):
            for part in rows[torch.randperm(len(rows), device=device)].tensor_split(max(1, min(4, len(rows) // 1024))):
                now, open_, expected = brain.judge(seen[part], orders[part])
                ratio = (now - likely[part]).exp()
                g = gain[part]
                g = (g - g.mean()) / (g.std() + 1e-8)
                loss = 0.5 * (expected - target[part]).square().mean()
                # A resumed pack first learns what its new hunts are worth.
                # Otherwise the first lessons, wrong about that, undo it.
                if not args.resume or lesson >= 10:
                    loss = loss - torch.min(g * ratio, g * ratio.clamp(0.8, 1.2)).mean() - args.curious * open_.mean()
                learner.zero_grad()
                loss.backward()
                torch.nn.utils.clip_grad_norm_(brain.parameters(), 0.5)
                learner.step()
            drift = float((ratio - 1 - (now - likely[part])).detach().mean())
            if drift > 0.03:  # far enough from the pack that made these hunts
                break
        decisions += int(live.sum())
        lesson += 1
        recent.append(hunts)
        recent = recent[-10:]
        done = results(np.concatenate(recent))
        paid = float(reward.sum() / max(1, len(hunts)) / args.pack)
        log.writerow([round(v, 4) for v in (minutes, decisions, paid, *done.values(), float(open_.detach().mean()), drift)])
        if lesson % 10 == 0:
            print(f"{minutes:5.1f} min  {decisions / 1e6:6.2f} M decisions  reward {paid:6.2f}  {line(done)}", flush=True)
            save(run, brain)
    farm.close()
    save(run, brain)
    test = arena.Farm(args.workers, TESTS, **setup)
    trained = results(test.roll(brain.weights(), 6000)[3])
    test.close()
    (run / "trained.json").write_text(json.dumps(trained, indent=1))
    print(f"\non islands it never saw\ntoday's hunting code:  {line(today)}\nthe trained pack:      {line(trained)}\nsaved in {run}")


def save(run, brain):
    torch.save(brain.state_dict(), run / "brain.pt")
    np.save(run / "brain.npy", brain.weights())


if __name__ == "__main__":
    main()
