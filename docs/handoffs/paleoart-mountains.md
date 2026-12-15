# Mountain rock and cliff faces (codex-20)
Status: open

## Done

- 5e55b42 claimed the mountain surfaces.
- Captured the original terrain. Layer 3 projects straight down, stretching the dark crack pattern up steep faces. Curbs and small ground stones also use that paint.

## Measured

Codex on dellpc, GTX 1660 Ti, isolated Codex XDG folders as in assignments. S is `~/.cache/dinopark-agents/shots/codex-20`. Run `bash "$S/run" before` and `bash "$S/check" before` on the original revision. The camera circles the demo island's highest point at 1.65 m above ground, then looks down from two strategy views. Frames 0–9 at 10:48, 10–19 in evening light. Both scripts use the GPU lock and pick_gpu.

## Choices made

- Budget zero new draws, triangles or simulation work, one additional mipmapped ground layer and at most three texture samples in place of one on exposed rock. Keep road trim and clutter separate. No fal spend.

## Tests

- Original quick tier `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left

- Compare the new paint, check shader cost and run tests.
