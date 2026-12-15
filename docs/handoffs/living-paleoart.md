# Handoff: Living Paleoart build-out (lead)

Status: open (the style guide is done; the build-out runs as Codex and Grok Build tasks, Claude reviews)

## Done
- 4211675: claim.
- 63345f7: the style guide in `docs/art-direction.md` ("Style guide: Living Paleoart": five checks, the palette table with limits, light, surfaces, shapes, foliage, sky, haze and water, animals and people, the museum-plate interface, what every preset keeps, off-model, checking new art) and the order of work rewritten as tasks. The done options handoff `art-direction.md` deleted (its lasting content was already in `docs/art-direction.md`). Tasks written in `docs/handoffs/assignments.md`: codex-3 (palette in one place), grok-3 (grade, sun, sky, haze), queued: fal briefs and the first building batch, then the interface theme.

## Measured
- Nothing: docs only. Adjustments are already on in `main._setup_environment` (saturation and contrast 1.06), so the grade's table adds one lookup a pixel to a pass that already runs.

## Choices made (not confirmed by Matt)
- Every palette value beyond the six core colors of the options page: ground, water, sky, outpost paints, signal colors, clothes, hides, flowers, and the limits (large surfaces at most 0.6 saturation, value 0.12 to 0.92; accents up to 0.8).
- Hazard bands in ochre and ink, road paint in cream, staff in khaki with deep teal.
- A lower sun (at most about 55 degrees), the museum-plate interface details, the order of tasks and the split between the agents.
- The fal work as an agent task with a $25 stop, by the coordinator's note.

## fal spend
- This thread: $0. Matt added $50 on 2026-12-14 for the art identity. Each fal task logs its own spend in its handoff; the coordinator tells Matt when the total passes $25.
- codex-5 (buildings, 2026-12-14): $19.30 (49 references at $0.08, 41 meshes at $0.375). Running total for the art identity: $19.30 of $50.

## Tests
- Docs only, no tests.

## Left
1. **Done by Matt, 2026-12-14 20:11 UTC (he said "done"): `FAL_KEY` set for the agents on `dellpc`.** For the record: `generate.py` reads `FAL_KEY` from the environment (in a Claude cloud thread the network adds it instead). The watcher sources `~/.config/dinopark/agents.env` once when it starts and passes only exported variables to the agents. So: make a key at https://fal.ai/dashboard/keys, add the line `export FAL_KEY=<your key>` to `~/.config/dinopark/agents.env` (`chmod 600` it), then `systemctl --user restart dinopark-agents`. The agent runs `tools/setup.sh --meshopt` itself.
2. Review codex-3 and grok-3 when they are done (both change drawing only: check the `TICKS` checksum is unchanged, look at the five shots), fold their handoffs into `docs/art-direction.md`, then move the queued tasks in `assignments.md` into the free agent's section.
3. After those: contact shading, procedural textures with strokes, mountains, more fal batches (trees, furniture and props, people, dinosaurs last), the brush filter. Each a task in the same shape.
4. Left by codex-3 (palette, folded 2026-12-14): staff uniforms need khaki and deep teal in the people textures (an asset task); the tunnel's board (`scripts/world/tunnel.gd`) is still yellow; the road bridge's separate white and yellow lines (`ParkVisuals._road_bridge`); the Grand Garden uses the imported `garden_bed` asset's own colors; `xvfb-run` is missing on `dellpc`, so no pictures were taken of the palette change.
5. Found by codex-3, not art: `threadguests` was intermittent in a full run (guest hashes `20ab3fcf` vs `e68528da` at one and eight threads, money 1344557 vs 1345464; both matched when rerun alone), and `scripts/entities/seating.gd:154` picks among seats by the leader's instance id, which can shift when resources load (riders' drawing fields differed between runs). Both want their own task.
6. Left by grok-3 (light, folded 2026-12-14): the five shots before and after, plus golden hour (`t` near 0.15 and 0.85) and a storm; GPU figures (`--benchmark=all` on `dellpc`, `--benchmark=0` on `mjapc`, Matt's to run); real haze along the ground (a pass of its own) if the pictures show the horizon too thin. Why the grok-3 run was SIGKILLed was not found (not the OOM killer, systemd-oomd or its time limit; no journal record). A stale class cache (a pull that added `Palette` without an import) made every test print a parse error each frame: that is what filled `/tmp`, and why a runner that imports first would help.
7. Left by codex-5 (buildings, folded 2026-12-14; 35 models and 30 menu pictures replaced, building triangles 439k to 377k, no view gained draws): the dome entrance was deferred (the new reference's raised steps clash with the stair cut in `RideModels.hut`, z 0.95 to 1.2: a task that owns that code); models tied to code kept their old meshes for a pass with that code (garage door boxes and headroom, resort pool, lodge windows, helipad top, restroom sign, hatchery roof and signs, viewing structures, feeder attachments); hidden and reserve models untouched; `--rendercount` runs report three leaked ObjectDB instances and one resource in use at exit (investigate separately).
8. codex-6 (sky and light comparisons, folded 2026-12-14): the sky shader narrows the warm horizon band and gives clouds warm crowns over violet bases (`8c1eebc`, zero added draws or passes); `--shots` can pose storm light in the frozen park (`b1d1ee6`). Contact sheets on `dellpc` in `~/.cache/dinopark-agents/shots/codex-6/` (`history-before.jpg`: the world at `2c44396` against now; `before-after.jpg` and its `morning_`, `evening_`, `storm_` versions: the sky change alone). Fog and grade left as grok-3 set them. No fal spent (total $19.30). Awaiting Matt's look.
9. codex-7 (museum plates, folded 2026-12-14): the interface theme in plate paper, ink, ochre rules and deep teal across the Esc menu, windows and inspector, with two OFL variable typefaces in `assets/fonts/` (`d7754b8`, `97d9e2c`, `39e3a90`); ink on paper 12.6:1, teal buttons 8:1; no added draws worth counting, HUD time within noise. Left: both OFL notices must ship with distributed builds (the export presets have no filter for license text, a packaging task); very crowded screens can still hide transient notices behind panels; icons and painted portraits are later art steps; the Dinosaurs window's one-second refresh spike (57 to 68 ms of HUD time on the showcase) is codex-8. Seen once (cloud setup, 2026-12-15): the first import of a new checkout reported `Preload file "res://assets/fonts/sourcesans3/SourceSans3.ttf" has no resource loaders` from the font preloads in `hud.gd` and `tools/setup.sh` stopped; a second import was clean and three more fresh imports never repeated it. If CI's setup or a new clone hits it again, `load()` the fonts at run time instead of `preload`.
10. codex-8 (roster refresh, folded 2026-12-14): the Dinosaurs window keeps its tables and updates readings in place (`d6e40dd`), median refresh 57.4 to 2.5 ms; rules and figures in `docs/concepts/advisers-ui.md` (Dinosaurs window refresh). Left: the first opening still costs about 37 ms; the three leaked ObjectDB instances at exit (item 7) remain.

