# Living Paleoart · Quetzalcoatlus and livestock · item-19
Status: done

Codex@dellpc · 2026-12-15

## Done

- `03f85fe` claimed item-19.
- `6721c36` matched the folded Quetzalcoatlus crest to the flying animal using the installed albedo and rest mesh. Extended the repeat bake in `docs/models.md`. No fal spend. Estimated total remains $24.69 of $50.
- `2802a1a` rounded the lower legs and restored the pig tail in the installed meshes. The stock subagent built the mesh tool and checked the poses. Codex@dellpc reviewed it, fixed source-path and random-ID differences, installed the bakes and checked the results.

## Measured

Codex@dellpc on the GTX 1660 Ti. Budget of zero added simulation work and draws, under 100 extra triangles per visible goat or pig. The folded albedo stays 1536 × 1536 and shrank by 6,139 bytes. Flight assets, rigs, shaders and hit shapes stay unchanged.

- Goat 700 to 796 triangles and pig 682 to 772. Combined file growth 4,027 bytes. One material and one surface each, same coat JPGs, bounds and fit metadata.
- Headless fixed 60 fps, `--showcase --preset=1 --crowd=1000 --framecost=900`. Mean 5.81 to 5.96 ms, median 4.75 to 4.93 ms, animals 1.31 to 1.32 ms and livestock tick 0.03 ms both runs. These small timing differences can vary between runs.
- Medium fixed 60 fps, `--showcase --preset=1 --speed=0 --nohud --rendercount --rckinds=dinosaurs,livestock`. Compare `stockbase.csv` (crest installed, original livestock) with `after.csv`. All six total draws match, 183/256/260/307/218/204. Whole-frame triangles increased by 1,422/1,962/1,422/1,422/558/948, at most 0.17%. The counter flagged drift in overview, exhibit and low during isolation in both runs. The low camera's livestock-only difference is unreliable.

## Choices made

- Keep the red in flight as the reference. Adding red left a bright line above the eye, so blend toward madder over the sides of the crest and feather the edge along the brow.
- One tiny cheek triangle maps across the crest. Give higher faces priority in the existing rest-space rasterizer so the crest wraps over the ridge and through the UV cuts.
- Split the shins below the knees and hocks, rounding the new cross sections while leaving the hoof positions alone. A stalk made of coincident faces and a tuft weighted to opposite hind legs made the pig tail disappear or pull apart. Give the stalk volume and keep the tuft with the rump. Check both original resource hashes before using indexed faces.
- Keep the original livestock material and fit data on fresh meshes with stable local IDs so neither temporary directories nor random names enter the results.

## Tests

- Logs and shots under `~/.cache/dinopark-agents/shots/item-19/` on dellpc. Fixed 30 fps, demo light and camera views in an isolated viewport. Compare 0 for Low and 1 for Medium. The first digit on a picture is the view (0 side, 1 above), the second is the pose. Six walk animation steps separate poses on the folded animal. The glide uses the flight shader with flap at 0.7.
- Baseline quick tier passed 18/18. Headless import passed. During crest work the quick tier passed 18/18 and the rigtest, dinotest, pigtest and preytest filter passed 6/6 including swimming. The documented bake reproduced all eight PNGs byte for byte. Compare before and crown.
- Compared `after0` and `after1` at 1.65 m eye height (flight above the viewer) and from above. The goat and pig use the game shader at stride 0.65 and 1, phase 0/0.2/0.4/0.6. The tail stays connected. The folded crest is lighter in direct light and the shapes differ between models, but both now read red. No visible cheek mark in the samples.
- Repeated the livestock recipe from two directories with Godot 4.7. Both pairs matched byte for byte. Reloaded arrays match the preview checked for closed seams, unchanged original coat UVs and non-tail weights, and no degenerate triangles over 24 phases at stride 0.45 and 1 and lying down.

- The five showcase views in morning and evening light (`park.json`, `--showcase --nohud --shots=FILE`) give little view of these animals. Use the close shots for comparison.
- Final headless import passed. A test launch ended with signal 15 during setup. Retried with the watcher test environment. `tools/test/run_all.sh -q -j 3` passed 18/18 and `tools/test/run_all.sh -j 3 -k "rigtest|dinotest|pigtest|preytest"` passed 6/6.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` at `2802a1a` passed 125/126 in 9 min 21 s. Only `busfencetest` failed. The 914-byte failure line (`vehicle-line`) matches item-17's `source-line` byte for byte.

## Left

- The ranger jeep crossed a fence or shut gate 39 times during treatment. This existing failure belongs to Grok Build@dellpc's item-26. No vehicle changes here.
- Queued item-27 for the next exterior batch. When folding this handoff update entry 6 of the audit for the crest, lower legs and tail.
