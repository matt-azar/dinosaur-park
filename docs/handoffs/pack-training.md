# Train Deinonychus packs to hunt

Status: open

Matt, 2026-12-23: "I want to do some experimenting with training animal behavior with ML models" and "I don't like the idea of training a single deinonychus because I want to see pack hunting techniques emerge."

How to use it: [tools/training/README.md](../../tools/training/README.md).

## Done

- `src/training.zig` and `src/training/`: the game's simulation as a library, built only by `zig build training`.
- `behavior.pilot`: a null hook in [behavior.zig](../../src/game/dinosaurs/behavior.zig) that lets the trainer decide for a hunter in place of its routine. The game never sets it. (Note for item-255, which claims that file: three lines, nothing else changed.)
- `tools/training/`: the learner, the scoring and the arena bridge.
- The replay page, the loner and unshared comparisons (`--pack 1`, `--shared 0`), and prey made tougher or faster in the arena only.

## Measured

In a 4-core cloud container, single runs, about 20 test hunts each, so 10 to 20 points can be chance.

| Prey | Trained for | Today's code | Trained loner | Trained pack | Pack, `--shared 0` |
|---|---|---|---|---|---|
| 6 Thescelosaurus | 80 s | 76% in 39 s | | 84% in 23 s | |
| the same, speed 1.5 | 6 min | about 50% | about 73% | 62 to 66% | |
| 4 grown Edmontosaurus | 5 min | 22 to 24% | 90 to 97% in 30 s | 98% in 15 s | |
| Thescelosaurus, health 3, speed 1.25 | 3 min | 36% | 65% | 46% | |
| Thescelosaurus, health 6, speed 1.25 | 6 min | 10% | 20% | 29% | 19% |
| Thescelosaurus, health 10, speed 1.1 | 6 min | 0% | | 43% | |

- One core runs about 60,000 game ticks a second.
- On dellpc (6 cores, 12 threads, GTX 1660 Ti), one minute each: cpu 40,600 decisions a second with 6 workers and 46,700 with 12, cuda 84,000 and 109,300. The trainer picks cuda where it can. After one minute at the fastest, the default prey fell in 95% of hunts in 18 s, against 86% in 38 s for today's code.
- The processor read 100°C, its limit, just after those runs, while another agent's game was starting. Long runs may slow down.
- Trained packs rush in together. `round` stays at 0.2 or below, so no technique has shown yet, and sharing the reward has made no clear difference.
- In the game's rules one Deinonychus can kill a grown Edmontosaurus in about 30 seconds (300 health against 16 damage a second, hardly any defense). Today's hunters only don't because their own rules tell them not to try. Not changed.

## Choices made

Not confirmed by Matt:

- A small PyTorch learner in the repository in place of PufferLib, whose current version trains only on a GPU and expects environments inside its own source.
- One network for the whole pack, trained in daylight on hunts of a minute.
- Hunters keep the AI's own body and bites, not the bonuses of a played animal, so the comparison with today's code is fair.

## Tests

- `tests/changed.py` and `tests/run_all.sh -q`: pass.
- `tools/training/run.sh train smoke --minutes 1` trains and scores a pack.

## Left

- Longer runs on dellpc, then replays checked for techniques.
