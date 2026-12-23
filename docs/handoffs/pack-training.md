# Train Deinonychus packs to hunt

Status: open

Matt, 2026-12-23: "I want to do some experimenting with training animal behavior with ML models" and "I don't like the idea of training a single deinonychus because I want to see pack hunting techniques emerge."

How to use it: [tools/training/README.md](../../tools/training/README.md).

## Done

- `src/training.zig` and `src/training/`: the game's simulation as a library, built only by `zig build training`.
- `behavior.pilot`: a null hook in [behavior.zig](../../src/game/dinosaurs/behavior.zig) that lets the trainer decide for a hunter in place of its routine. The game never sets it. (Note for item-255, which claims that file: three lines, nothing else changed.)
- `tools/training/`: the learner, the scoring and the arena bridge.
