# Guests at conversation distance (codex-33)
Status: done

## Done

- d6b17dd claimed the guest face bake, assets, shared surface shader, comparison driver and notes.
- d5f2d02 baked lids, irises, brows, nose and mouth into the twelve guest masks. Updated the shared moving and seated shader and documented the rebuild in `tools/people/README.md`. Meshes, albedos, clothing colors, palette indices, poses and animation are unchanged.

## Measured

Budget set before the bake was zero extra draws, triangles, texture samples or CPU work per frame. The existing 512 × 512 masks use RGBA and lossless import for guests. The twelve PNGs grew from 667,813 to 769,693 bytes. The shader uses the same mask sample with a multiply and add for the eye color.

The driver, logs, source masks and comparison sheets are in `~/.cache/dinopark-agents/shots/codex-33/`. Godot 4.7 on dellpc, GTX 1660 Ti, isolated Codex XDG folders, GPU lock and fixed 60 Hz. For the close views copy `faces.gd` and `faces.tscn` from that cache into the clone’s ignored `.godot/`. Run under the lock with `OUT=existing-directory ./play --disable-vsync --fixed-fps 60 res://.godot/faces.tscn -- --preset=1 --demo --people --nohud --frames=270`, then repeat at preset 0.

- In `faces0.jpg` and `faces1.jpg` each pair shows the original on the left and the new mask on the right, in Person order. `talk0.jpg` and `talk1.jpg` use a wider view slightly to the side. The head turns and a few background walkers differ. In `wide0.jpg` and `wide1.jpg` the first two rows show the five showcase cameras at opening and golden hour before the change, the last two after. The crowd reads the same from the deck. Use `--showcase --nohud --shots=FILE` with the saved wide JSON and a fresh output directory.
- `--rendercount --nohud --rckinds=guests,nothing` at Low with 351 guests matched every guest count in all six shots on repeat, including 13 calls and 62,562 triangles in walk. The first after run had 352 guests and the walk reading drifted by 40k triangles while counting. See `after/0/repeat.csv`. Medium with 351 guests matched in four shots including walk at 13 calls and 83,418 triangles. Overview (13 to 12 calls, 201,964 to 184,668 triangles) and low over the guests (13 calls, 207,432 to 209,824) reported drift before and after. The guest meshes and batch sizes were untouched.
- `--showcase --crowd=1000 --framecost=1000`, vsync off under the suite lock. One run each. Low mean / median ms 9.02 / 8.11 to 8.90 / 8.01, Medium 9.89 / 8.86 to 9.91 / 8.86. COST guests Low 3.12 to 3.07 ms, Medium 3.15 to 3.17 ms. Visitor renderer stayed at 0.20 ms Low and 0.21 ms Medium.

- Headless fixed 60 Hz `--demo --ticks=600` matched byte for byte (habits 3949792874, money 252300, pos 1488.2). With `--rowsum` both pairs also matched, guests=1 f7e0989c, animals=-6b650cd293120fa1.

## Choices made

- Register features in the rest pose and paint through the UV layout, using two pixels of padding at seams. Keep differences in eye spacing, brow height and smile. Use the existing skin tint for the features with a narrow ivory accent that can still read on darker complexions.
- The first pass had bright eyes and seams down the nose. Soften the ivory and move the girl’s mouth above the stretched triangle at her chin. The unused blue channel on the staff masks picked up color on lossy import, so use inverse alpha for ivory. Verified in Godot that all four imported staff masks have zero inverse alpha throughout and all twelve guest masks carry the accent. No fal spend.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- `godot --headless --path . --import` clean.
- Quick tier passed 17/17 after the bake. `tools/test/run_all.sh -j 4 -k 'peopletest|guesttest|crowdtest|walktest'` passed 4/4.
- At d5f2d02, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 120/120 in 8 min 49 s.

## Left

- At extreme close range the hiker’s left brow and the girl’s lower lip still show some stretching. The sundress brim leaves the eyes in deep shade on Medium. No geometry or lighting changes in this pass.
- Rendercount logged one resource still in use at exit before and after. All six views wrote to CSV.
