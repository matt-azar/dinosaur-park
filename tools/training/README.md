# Pack hunting trainer

Trains a pack of Deinonychus with reinforcement learning inside the game's own simulation. The arena is a reserve island with its real terrain, water, wind, senses, stamina, bites and wounds. Nothing here changes or runs in the game.

```sh
tools/training/run.sh train mypack --prey-health 6 --prey-speed 1.25   # 30 minutes
tools/training/run.sh watch mypack                                     # writes a page to open in a browser
```

It needs [uv](https://docs.astral.sh/uv/) and the game's Zig setup (`tools/setup.sh`). The first run downloads PyTorch and builds the arena. `run.sh train --help` lists every option.

## The loop

1. Edit [scoring.py](scoring.py). It says what a kill, a wound or a second is worth, and `SHARED` sets how much of a hunter's reward its packmates get.
2. Train under a new name. Each run keeps a copy of the scoring it used. `--resume RUN` carries on from an earlier pack, for example against harder prey.
3. Compare. A run ends with the kills of today's hunting code and of the trained pack, on islands the pack never trained on. Those tests are only about 20 hunts, so a difference of 10 or 20 points can be chance.
4. Watch. The page plays the trained pack and today's code side by side on the same islands.

Runs are in `~/.cache/dinopark/training/runs/NAME/`. `log.csv` has one row for each lesson.

## Reading the figures

| Figure | Meaning |
|---|---|
| `kills`, `seconds` | share of hunts that end in a kill, and how long those took |
| `biters` | hunters that bit the prey they killed |
| `round` | how evenly the pack stood around the prey at the first bite, 0 all on one side, 1 all around |
| `alarm` | seconds until the herd ran |
| `lost`, `hurt` | hunters killed in a hunt, and health the pack lost |
| `entropy` | how undecided the pack still is, 3.7 at the start |

`biters`, `round` and `alarm` are never rewarded, so a change in them is something the pack found by itself.

## Getting teamwork to emerge

- **The prey must be too much for one hunter.** In the game's rules it seldom is: a trained loner kills ordinary Thescelosaurus and even grown Edmontosaurus. `--prey-health` and `--prey-speed` make prey tougher and faster in the arena only. Train a loner with `--pack 1` on the same prey. If it does as well as the pack, there is nothing to cooperate for.
- **Compare with `--shared 0`**, where each hunter keeps what it earns. If the shared pack is no better, it is five hunters running at the same animal, not a team.
- Prey that outruns the pack favors ambush and heading off. Research with learning hunters saw roles appear when prey was faster and the catch was shared ([Tsutsui et al.](https://elifesciences.org/articles/85694)).
- Reward results. A pack paid for surrounding prey surrounds prey, and shows nothing.

## What the pack knows and does

Five times a second each hunter gets 128 numbers: its own state, up to five packmates, the four nearest prey, and the ground and water in eight directions. It picks one of eight directions and one of five paces, from standing to a sprint. Jaws snap by themselves in reach. Every hunter has the same network and only what it senses differs. They know where packmates and prey are at any distance, even out of sight, and have no calls.

The network runs in Zig ([src/training/](../../src/training)), so hunts run thousands of times faster than play. Python only learns from them, with PPO in [train.py](train.py).

## Limits

- Prey follows today's own code and doesn't learn.
- A hunt ends at the first kill, after 60 seconds, or once the prey is over 150 m away. There is no night, hatchling or rival.
- A change to the senses or actions in [pilot.zig](../../src/training/pilot.zig) makes earlier packs unusable.
