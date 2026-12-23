# Train Deinonychus packs to hunt

Status: done

Matt, 2026-12-23: "I want to do some experimenting with training animal behavior with ML models" and "I don't like the idea of training a single deinonychus because I want to see pack hunting techniques emerge."

How to use it: [tools/training/README.md](../../tools/training/README.md).

## Done

- `src/training.zig` and `src/training/`: the game's simulation as a library, built only by `zig build training`.
- `behavior.pilot`: a null hook in [behavior.zig](../../src/game/dinosaurs/behavior.zig) that lets the trainer decide for a hunter in place of its routine. The game never sets it. (Note for item-255, which claims that file: three lines, nothing else changed.)
- `tools/training/`: the learner, the scoring and the arena bridge.
- The replay page, the loner and unshared comparisons (`--pack 1`, `--shared 0`), and prey made tougher or faster in the arena only.

## Measured

### Before [size decided what a bite does](size-matters.md)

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
- In the game's rules then, one Deinonychus could kill a grown Edmontosaurus in about 30 seconds. That led to item-266.

On dellpc, version `ad9b27c4`, Thescelosaurus with health 6 and speed 1.25, 240 to 390 test hunts a row:

| | Kills | Time |
|---|---|---|
| Today's pack | 21% | 50 s |
| Trained loner, 20 min | 51% | 45 s |
| Trained pack, `--shared 0`, 8 min | 64% | 40 s |
| Trained pack, 20 min | 86% | 33 s |

At 8 minutes of training the last was at 82% on its training islands, against 63% unshared and 39% alone. In 400 filmed hunts each, a hunter was ahead of the chased prey 24% of the time in the sharing pack, 14% unshared and 11% in today's code. The widest open angle around the prey was 260, 296 and 322 degrees. Hunters standing at random would leave about 200, so no pack surrounds its prey. Nobody keeps a role other than behind. The sharing pack had trained longer, so part of this gap may be training.

### After it, four grown Edmontosaurus

In the cloud, 20 to 40 test hunts each:

| | Kills |
|---|---|
| Today's pack | 25% |
| Loner trained under the old rules | 0% |
| The same, trained 5 more minutes | 0% |
| Pack trained from nothing, 5 min | 85% |
| Trained pack, 3 to 5 more minutes, shared reward, 3 seeds | 83%, 92%, 98% |
| The same pack, `--shared 0`, 3 seeds | 0%, 0%, 5% |

- Unshared, a kill still paid each hunter more than a failed hunt, yet all three packs stopped making them. Why was not looked into. Free riding, where each leaves the kicks to the others, would fit.

## Choices made

Not confirmed by Matt:

- A small PyTorch learner in the repository in place of PufferLib, whose current version trains only on a GPU and expects environments inside its own source.
- One network for the whole pack, trained in daylight on hunts of a minute.
- Hunters keep the AI's own body and bites, not the bonuses of a played animal, so the comparison with today's code is fair.

## Tests

- `tests/changed.py` and `tests/run_all.sh -q`: pass.
- `tools/training/run.sh train smoke --minutes 1` trains and scores a pack.

## Left

- Prey that learns too: [in the backlog](prey-training.md), not to start until Matt asks.
- Ground that favors ambush, another way to push for roles.
- Runs on Edmontosaurus have been short and in the cloud only. The dellpc teamwork scripts are in `~/.cache/dinopark/training/teamwork/` there and are not in the repository.
