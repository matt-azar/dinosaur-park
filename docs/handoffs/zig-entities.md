# Standalone Zig entity lifetimes

Status: open

## Done

Codex@cloud-35d9 claimed item-61 in `b8dabb50`. `2ff4cdd1`, `8d5e2eac` and `e395c892` link kernel rows to generation-checked handles. The population subagent implemented the registry and capture.

## Measured

Demo exported 368 records, showcase 449. Guest positions, group links, traffic records and dinosaur positions matched the corresponding native rows.

## Choices made

Keep the lowest free slot order from the game. A handle becomes invalid on removal. Staff and vehicle state is present, while their script decisions stay with the game.

## Tests

All six registry tests and the cross-kernel membership test passed. A 50,000-operation stress test took 250 checkpoints.

## Left

Repeat removal and reload checks on complete exports and finish game tests.
