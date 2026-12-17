# Dinosaur Park 0.4.0-beta.1 gameplay review
Status: open

## Done

- Compared the ordinary routines in Godot 0.3.1 (`0ac406c5`, DinoRoutine and Dinosaur) with the current game. Restored remembered beds and patrol posts, shelter, banks, social bedding and individual daily rhythms. Both places use the real route budget and respect changed exhibits.

## Measured

- On dellpc with ReleaseSafe, 128 cells, normal reserve seed 987, the first two nights ended at tick 21600 with 94 living dinosaurs, 16 living livestock and 82 eggs. A restart during the first night produced identical bytes.

## Choices made

- Compute the daily offset from the hatch number and world seed. Limit the search to 96 nearby entries, up to 12 same-species beds, and reserve bandmates. A rejected site is replaced. Keep ECO1–3 readable. ECO4 adds two signed cell indices per dinosaur when needed. No kernel or RNG interface change.

## Tests

- `zig build test --summary all` passed 547 checks before adding the new test. The focused herd, patrol, restart, damaged location and split-exhibit test passed separately.
- `tools/run.sh new 987 128 --mode reserve --stock normal --save start`. Compared 21600 ticks on one worker with 8117 on four then 13483 on two via `run`, `verify` and `cmp`.

## Left

- Follow the population through longer runs, check ordinary park rules and get independent review. Matt excluded exercises. Save recovery follows separately.
