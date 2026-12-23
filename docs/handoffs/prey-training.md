# Train prey to escape the pack

Status: open

Backlog. Matt (2026-12-23): "Dont train prey yet. Add it to the backlog." Don't start until he asks.

## Why

Trained Deinonychus [packs](pack-training.md) kill well but mostly charge together from behind. None surrounds its prey or keeps roles. The prey follows the game's own code, so one good charge keeps working and nothing pushes the pack to find more. Prey that learns to dodge a charge, bunch up or kick at the right time might. This is a guess, not a promise: the two sides can also go round in circles or settle on something dull.

## Plan

1. Let the trainer steer prey as it steers hunters (`src/training/pilot.zig`, the `behavior.pilot` hook), with senses for hunters, herd mates and ground. The prey keeps its own body, stamina and kicks. Nothing changes in the game.
2. A second network, one for the whole herd, with its own part of `tools/training/scoring.py`: staying alive and unhurt.
3. First train prey alone against a finished pack for about 10 minutes. If kills don't fall, stop there: the prey has nothing to learn with, and the rest is not worth building.
4. Then take turns, a few minutes a side. Each side also meets older versions of the other, so that it doesn't forget how to beat them.
5. Compare with a pack trained as long against today's prey, over several seeds: kills, how often a hunter is ahead of the prey, the widest open angle around it, and roles kept. The first figures are in the pack handoff.

## Left

All of it.
