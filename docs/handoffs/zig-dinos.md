# Standalone dinosaur simulation in Zig

Status: open

## Done

Codex@cloud-35d9 claimed item-60 in `24103cc0`. `532f53b9`, `789922a3` and `cb2ffd3a` restore a real herd, check turns and run autonomous land decisions. The dinosaur and behavior subagents worked on the batch and decision logic.

## Measured

Both exports matched 60 ticks of recorded needs, turns, commands and movement. The 5 and 30 dinosaur parks scheduled 300 and 1,800 decisions respectively. A 12,500-tick standalone trial found starvation in ten carnivores because there was no prey in the input.

## Choices made

Capture actual livestock, feeder access and pasture state. Keep the reference replay separate from new autonomous decisions.

## Tests

Both parks matched all checkpoints including the 5 and 17 active turns. The first livestock trial had zero deaths at 12,500 ticks and reproduced its end state from a save after 2,937 steps.

## Left

Integrate the stock changes, repeat whole-park tests, check import and the full game suite.
