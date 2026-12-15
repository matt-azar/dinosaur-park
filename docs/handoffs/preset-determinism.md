# Preset determinism

Status: done

A graphics preset must not change the simulation. Codex (codex-30) found `--reserve --stock --ticks=600` at fixed 60 Hz printing different `TICKS` lines on Low and Medium even with `--deterministic`.

## Done

- `9eae977` Claim: preset must not change the simulation.
- `1ae1403` The tick no longer reads the current render distance. `Dinosaur.Herd.sim_tick` passes `Settings.sim_view_distance()` (850 m, the farthest the game draws) into `dino_due`. Drawing still uses `Settings.view_distance()`. `presetpark` and `presetreserve` in `tools/test/run_all.sh` run the same ticks at Low and Ultra.

## Measured

Headless on this machine, own `XDG_*` folders, `--fixed-fps 60 --deterministic --ticks=600`. Before is `dev` at the claim (`9eae977`). Low's reserve line matches Codex's `before/locked0.log` (habits `2107766005`).

Reserve `--reserve --stock`, before:

- Low: `habits=2107766005 pos=48579.1 needs=890.93`
- Medium (Codex `locked1.log`, same command, dev before `75c6893`; Low still matches that log, so this line is the same code): `habits=2752150877 pos=48372.4 needs=890.45`
- Ultra: `habits=3692437711 pos=48597.8 needs=890.30`

Reserve after (Low, Medium and Ultra, one line): `habits=3692437711 pos=48597.8 needs=890.30`. That is the old Ultra line. Animals Ultra could draw were already stepped every tick. Low and Medium now step those same animals, including ones their own render distance does not draw.

Demo park `--demo`, before and after, Low and Ultra, one line: `habits=933128002 pos=1486.4 needs=13.19`. A park never coarsens an animal by distance (`dino_due` does that only in a reserve).

`--framecost=800` on the same reserve, Low and Ultra together so the pair shares the machine. Animals tick is the script step the horizon changes. Draw stays on the preset's own distance.

| | Animals tick | Animals draw | Frame mean |
|---|---|---|---|
| Low before | 1.06 ms | 1.18 ms | 4.00 ms |
| Ultra before | 1.42 ms | 2.18 ms | 5.60 ms |
| Low after | 1.80 ms | 1.52 ms | 5.63 ms |
| Ultra after | 1.77 ms | 2.70 ms | 7.04 ms |

Within each pair the two presets ran together, so the frame means are not a quiet-machine figure. The comparison that matters is inside the pair: before, Low's animals tick was 0.36 ms under Ultra; after, they match (1.80 against 1.77). Draw stays apart, because drawing still uses the preset's own distance. Ultra's tick also rose between the pairs, so part of Low's rise is the machine, and the rest is the extra script steps.

## Choices made

- The simulation horizon is the farthest render distance (850 m), not the current preset and not a shorter fixed distance. Anything a player can see on any preset keeps a step every tick. Anything beyond 850 m, or behind the camera, still steps every third tick in a reserve. Using Low's 240 m instead would have left animals visible on Medium and above deciding a third as often.
- The behind-the-camera coarsening stays. It does not read a graphics setting. Where the camera looks still changes who takes a full step. That was already true, and it is the same at every preset.

## Tests

- `godot --headless --path . --import` (no script errors).
- The `TICKS` runs above, Low, Medium and Ultra.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4 -q`: 17 of 17 passed in 1 min 34 s. Logs: `~/.cache/dinopark-agents/tmp/grok/dinopark-tests/run.m8Rox3`.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4 -k 'presetpark|presetreserve'`: 2 of 2 passed in 22 s (`presetpark` 18 s, `presetreserve` 22 s). Logs: `run.Uxb24Z` in that same directory.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`: 122 of 122 passed in 9 min 18 s. Logs: `run.b9HYKn` in that same directory.

## Left

- Model detail and foot placement did not move these checksums. The park lines matched with foot placement off (Low) and on (Ultra). Those files stay with the animation-overhaul claim.
- Clutter, shadows, water and effects did not move the checksum either: the whole preset changed only the reserve, and only through the render-distance horizon.
- A reserve on Low spends the extra script time on animals it does not draw (about 0.36 ms of animals tick on this 94-dinosaur island, before the after pair). A full reserve with many more animals would pay more. Not measured here.
