"""The hunting arena for Python: the game's own simulation, built as a library
by `zig build training` (src/training.zig). One arena a process.

`Farm` runs several in processes of their own, each on its own islands."""
import ctypes as C
import multiprocessing as mp
import os
import pathlib
import subprocess
import sys

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[2]
CACHE = pathlib.Path(os.environ.get("XDG_CACHE_HOME", pathlib.Path.home() / ".cache")) / "dinopark/training"
LIBRARY = CACHE / ("lib/libpack_arena" + (".dylib" if sys.platform == "darwin" else ".so"))
PACK_MOST, HERD_MOST = 6, 16


class Setup(C.Structure):
    """`Setup` in src/training/arena.zig, which explains each one."""
    _fields_ = [("seed", C.c_uint64), ("size", C.c_uint32), ("pack", C.c_uint32), ("herd", C.c_uint32),
                ("prey", C.c_uint32), ("growth", C.c_float), ("prey_speed", C.c_float), ("prey_health", C.c_float), ("near_m", C.c_float),
                ("far_m", C.c_float), ("seconds", C.c_float), ("think", C.c_uint32), ("hunts", C.c_uint32),
                ("game", C.c_uint32)]


# The fields of `Event`, `Hunt` and `Frame` in src/training/arena.zig, in order.
EVENT = ("here", "bitten", "kill", "pack_kill", "hurt", "died", "gap_before", "gap", "effort", "alarm", "seconds", "over")
HUNT = ("kill", "seconds", "lost", "biters", "round", "alarm", "hurt", "gap")
FRAME = ("x", "z", "heading", "speed", "health", "stamina", "state", "action")
PACES = ("stand", "stalk", "walk", "run", "sprint")


def build():
    """Rebuilds the library if the game changed. The first time takes some minutes."""
    subprocess.run(["zig", "build", "training", "-Doptimize=ReleaseFast", "--prefix", str(CACHE)], cwd=ROOT, check=True)


class Arena:
    def __init__(self, library=None, **setup):
        self.lib = lib = C.CDLL(str(library or os.environ.get("PACK_ARENA") or LIBRARY))
        lib.arena_error.restype = C.c_char_p
        shape = (C.c_uint32 * 8)()
        lib.arena_shape(shape)
        self.senses, self.directions, self.paces, self.hidden, self.weights = shape[:5]
        if (shape[5], shape[6], shape[7]) != (len(EVENT), len(HUNT), C.sizeof(Setup)):
            raise RuntimeError("arena.py does not match src/training/arena.zig")
        prey = lib.arena_species(str(setup.pop("prey", "thescelosaurus")).encode())
        self._check(prey)
        fields = dict(seed=1, size=128, pack=5, herd=6, growth=1, prey_speed=1, prey_health=1, near_m=45, far_m=80, seconds=60,
                      think=3, hunts=12, game=0) | setup
        self.setup = Setup(prey=prey, **fields)
        self._check(lib.arena_open(C.byref(self.setup)))

    def _check(self, code):
        if code < 0:
            raise RuntimeError("arena: " + self.lib.arena_error().decode())
        return code

    def roll(self, weights, steps, best=False, film=False):
        """Lets the pack decide `steps` times with these weights (None with `game`).
        Returns what it sensed, its orders, the events and the hunts that ended,
        and with `film` every animal at every tick of one hunt."""
        n = steps * self.setup.pack
        seen = np.empty((n, self.senses), np.float32)
        orders = np.empty((n, 2), np.uint8)
        events = np.empty((n, len(EVENT)), np.float32)
        hunts = np.zeros((steps, len(HUNT)), np.float32)
        each = self.setup.pack + self.setup.herd
        frames = np.zeros((steps * self.setup.think, each, len(FRAME)), np.float32) if film else None
        ptr = lambda a: None if a is None else a.ctypes.data_as(C.c_void_p)
        if weights is not None:
            weights = np.ascontiguousarray(weights, np.float32)
            assert weights.size == self.weights
        done = self._check(self.lib.arena_roll(
            ptr(weights), C.c_bool(best), C.c_size_t(steps), ptr(seen), ptr(orders), ptr(events), ptr(hunts),
            C.c_size_t(steps), ptr(frames), C.c_size_t(frames.shape[0] * each if film else 0)))
        shape = (steps, self.setup.pack, -1)
        out = seen.reshape(shape), orders.reshape(shape), events.reshape(shape), hunts[:done]
        if not film:
            return out
        used = int(np.argmax(frames[:, 0, 0] == 0)) if (frames[:, 0, 0] == 0).any() else len(frames)
        return *out, frames[:used]

    def ground(self):
        """Height, water, trees and open ground, by cell z and x. A cell is 2 m."""
        n = self.lib.arena_ground(None)
        cells = np.empty((n, n, 4), np.float32)
        self.lib.arena_ground(cells.ctypes.data_as(C.c_void_p))
        return cells

    def close(self):
        self.lib.arena_close()


def _work(pipe, setup):
    try:
        arena = Arena(**setup)
        while (job := pipe.recv()) is not None:
            pipe.send(arena.roll(*job))
    except (EOFError, KeyboardInterrupt):
        pass
    except Exception as error:  # the parent raises it
        pipe.send(error)


class Farm:
    """`count` arenas at once. `roll` joins their hunters side by side."""

    def __init__(self, count, seed=1, **setup):
        context = mp.get_context("spawn")
        self.pipes, self.workers = [], []
        for i in range(count):
            ours, theirs = context.Pipe()
            worker = context.Process(target=_work, args=(theirs, dict(setup, seed=seed * 1000 + i)), daemon=True)
            worker.start()
            theirs.close()
            self.pipes.append(ours)
            self.workers.append(worker)

    def roll(self, weights, steps, best=False):
        for pipe in self.pipes:
            pipe.send((weights, steps, best))
        parts = [pipe.recv() for pipe in self.pipes]
        for part in parts:
            if isinstance(part, Exception):
                raise part
        seen, orders, events, hunts = zip(*parts)
        return (np.concatenate(seen, 1), np.concatenate(orders, 1), np.concatenate(events, 1), np.concatenate(hunts))

    def close(self):
        for pipe in self.pipes:
            pipe.send(None)
        for worker in self.workers:
            worker.join(5)
