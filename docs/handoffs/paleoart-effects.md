# Dust and splashes at eye level (codex-18)
Status: done

## Done

- 6a48ccc claimed dust and splashes.
- 4ddbd00 recorded the baseline. Dust and spray show flat diamonds. Water draws over airborne splash particles at the test shore.
- aa19275 replaced the octahedra with camera-facing strokes, integrated dust drag and drop gravity over each frame and reused the upload buffer. Updated the art audit.

## Measured

Codex on dellpc, GTX 1660 Ti. Capture scene, scripts, pictures and logs in `~/.cache/dinopark-agents/shots/codex-18/` (S). With isolated XDG folders per assignments, run `bash "$S/run-original" shore` and `bash "$S/check" before` on the old version. Run the new version with `bash "$S/run" after` and `bash "$S/check" after`, then `bash "$S/sheets" shore after`. GPU runs use pick_gpu and gpu.lock.

Showcase runs with 1,000 requested guests, `--framecost=1000`, vsync off. One run each with 1,002 guests at the end. Times in ms. Walk counts from `--rendercount --nohud --rcquick --rcshot=walk`.

| Preset | Mean before → after | Max | Effects CPU | Walk draws | Walk triangles |
|---|---:|---:|---:|---:|---:|
| Low | 7.20 → 7.25 | 22.9 → 24.9 | 0.01 → 0.01 | 111 → 111 | 587k → 587k |
| Medium | 8.09 → 8.21 | 24.1 → 20.7 | 0.10 → 0.10 | 207 → 207 | 1345k → 1346k |

The whole-scene triangle counts vary slightly. Low drifted to 110 draws and 585k on both runs. Direct mesh counts in the capture scene went from eight to two triangles each, 4,000 → 1,000 at capacity. One MultiMesh surface. At 500 drops, 300 paused calls to Effects._process including birds and upload averaged 0.320 → 0.339 ms on Low with Effects and 0.321 → 0.322 on Medium. This measures CPU only. The buffer grew from 16 to 20 floats per particle and resizes with the instance count.

Each sheet runs left to right, original above new. Dust at frames 2, 12, 28, 46, 64 and 88. Splash and spray at 2, 8, 15, 22, 30 and 44. Fixed 60 Hz in a 932 × 1005 window, demo scene paused with Effects stepped manually. Dust and splash are one scale-1 emission each. Spray isolates four drops at fountain size and speeds against the path. The camera stays fixed as each batch expires. Use the shore and after folders for the original PNGs.

## Choices made

- Keep one particle draw and the 500 limit. Target two triangles per particle and less than 0.1 ms extra CPU at the cap. Keep the same emitters, counts, random stream and pause behavior.
- Low ships with Effects off. Check that first, then turn on only Effects for its close-ups. Use stock presets for performance.
- Draw the particle batch after transparent water. The island-wide bounds make center sorting unreliable. Limit water life to the shorter of the original span and the return to launch height. This avoids a terrain query per drop. Individual particles within the batch remain unsorted.
- Use the existing cloud texture for moving patches of dust. Use signed remaining life to distinguish dust from water and projected velocity for the angle and length of the drops. No shader clock or instance index, so pausing and swapping out an expired neighbor leave each shape steady.
- Use the preceding Codex commit's Git identity per commit and the GitHub CLI credential helper per push. No configuration edits.

## Tests

- Before changes, `tools/test/run_all.sh -q -j 4` passed 17/17.
- After changes, `tools/test/run_all.sh -q -j 4` passed 17/17 and `tools/test/run_all.sh -j 4 -k 'flytest|swimprey|behaviortest|titantest|animaltest'` passed 6/6.
- `godot --headless --path . --import` clean. Both preset captures checked expiration, capacity and disabling. No shader errors.
- `godot --headless --path . --fixed-fps 60 -- --demo --ticks=600` printed identical TICKS lines before and after (habits=2449229189, money=252300).
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` on aa19275 passed 117/117 in 8 min 40 s.

## Left

- Both original and new rendercount runs report one resource still in use at exit. Outside this task. No such error in the close-up runs.
