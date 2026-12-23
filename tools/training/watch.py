#!/usr/bin/env python3
"""Writes a page that replays hunts from above: the trained pack's and, on the
same islands, today's game's. Open it in any browser."""
import argparse
import base64
import json
import pathlib

import numpy as np

import arena
from train import RUNS, TESTS

PAGE = pathlib.Path(__file__).with_name("watch.html")


def hunts(count, setup, weights, seed, best):
    """`count` hunts, each on an island of its own."""
    out = []
    for i in range(count):
        a = arena.Arena(seed=seed + i, game=weights is None, **setup)
        steps = int(setup["seconds"] * 5) + 5
        *_, ended, frames = a.roll(weights, steps, best=best, film=True)
        ground = a.ground()
        # Hunters and prey within the picture: x, z, heading, speed, health, stamina, state, action.
        whole = np.round(frames * [10, 10, 100, 10, 100, 100, 1, 1]).astype(np.int16)
        heights = np.clip(ground[..., 0] * 4 + 40, 0, 255).astype(np.uint8)
        kinds = (ground[..., 1] + 2 * ground[..., 2]).astype(np.uint8)
        pack = lambda v: base64.b64encode(v.tobytes()).decode()
        out.append(dict(who="today's hunting code" if weights is None else "trained pack", island=seed + i, size=len(ground),
                        pack=setup["pack"], herd=setup["herd"], ticks=len(whole), frames=pack(whole), heights=pack(heights),
                        kinds=pack(kinds), result=dict(zip(arena.HUNT, map(float, ended[0]))) if len(ended) else {}))
        a.close()
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0], formatter_class=argparse.ArgumentDefaultsHelpFormatter)
    p.add_argument("name", help="the run to watch")
    p.add_argument("--hunts", type=int, default=6)
    p.add_argument("--seed", type=int, default=TESTS * 100, help="the first island")
    p.add_argument("--best", action="store_true", help="always the pack's first choice, instead of drawing by its odds as in training")
    p.add_argument("--out", help="where to write the page (the run's folder)")
    args = p.parse_args()
    run = RUNS / args.name
    setup = json.loads((run / "setup.json").read_text())
    shown = hunts(args.hunts, setup, np.load(run / "brain.npy"), args.seed, args.best) + hunts(args.hunts, setup, None, args.seed, True)
    out = pathlib.Path(args.out) if args.out else run / "watch.html"
    out.write_text(PAGE.read_text().replace("/*HUNTS*/", json.dumps(shown)).replace("<!--RUN-->", f"{args.name}: {setup['pack']} Deinonychus, {setup['herd']} {setup['prey'].capitalize()}"))
    print(out)


if __name__ == "__main__":
    main()
