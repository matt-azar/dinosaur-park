# Room entry performance (codex-17)
Status: done

## Done

- 8964459 claimed room entry and staged loading.
- f5d9f27 measured the separate costs.
- 47a9478 staged model reads now include cabin and park furniture. ParkArt retains the meshes after the workers join.
- 086b86d prepared eight fixed layouts as PackedScenes while the screen is up. Cast and populate them on entry. Added a resort layout check to loadtest.
- cc5a447 recorded timings, contact sheets and suite results.

## Measured

Codex on dellpc, GTX 1660 Ti. Local harness and logs in `~/.cache/dinopark-agents/shots/codex-17/`. After the loading screen has faded, `rooms.tscn` visits 25 layouts including themes twice in one process. Each first lap starts in a fresh game process with the normal staged load. OS and shader caches stay warm. Layouts share furniture, and the second lap has it all. Each ROOM line records lap, layout, microseconds in Player.enter, time from return to frame_pre_draw, pre_draw to post_draw, entry through post_draw, following frame, settled calls, triangles and window size. The draw interval measures submission on the main thread, not GPU completion.

In a separate run (`PRIME=1 bash "$D/run" prime`, D is the cache above), loading the 19 resources in isolation took 288/292 ms total Low/Medium plus 1.9/2.0 ms to register them in ParkArt. With those loads out of the way the resort still took 40 ms to construct on both presets. Medium shop took 25 ms, restaurants 18–19 ms, museum 15 ms, cleaning hut 14 ms and hall 13 ms. Median first draw interval was 0.62/0.65 ms. The hall and first food stand cost about 4–5 ms to draw on first sight.

Use `python3 "$D/stats.py" fixed0 fixed1 after0 after1`. These are the matched 932 × 1005 first-person runs (`bash "$D/run" LABEL`, NVIDIA selection, isolated XDG folders, GPU and suite locks, vsync disabled, fixed step 60, `--buildings --preset=N --loadtime --nohud`). Ignore the initial variable-step before0/1 timing trials. Figures in ms across the same 25 views per lap.

| Preset and visit | Median enter before → after | Median through first draw | Worst through first draw | Over 16.7 ms | Over 33 ms |
|---|---:|---:|---:|---:|---:|
| Low first | 14.51 → 7.04 | 16.18 → 9.06 | 97.35 → 14.23 | 12 → 0 | 5 → 0 |
| Low repeat | 7.47 → 6.43 | 9.79 → 8.59 | 41.75 → 12.67 | 5 → 0 | 1 → 0 |
| Medium first | 14.59 → 6.33 | 17.18 → 9.42 | 95.79 → 19.05 | 14 → 1 | 5 → 0 |
| Medium repeat | 7.89 → 6.61 | 12.51 → 9.92 | 43.04 → 14.35 | 7 → 0 | 1 → 0 |

- Medium through first draw at the hall 55.1 → 5.7, clinic 77.1 → 11.2, shop 29.7 → 5.3, resort 95.8 → 10.2, HQ 81.7 → 9.4. Median first draw interval alone was 0.64 → 0.70 Low and 0.72 → 0.74 Medium. The win comes before drawing.
- `comparison-0.jpg` and `comparison-1.jpg` pair before and after left to right (`bash "$D/sheets"`). All 25 Low JPEGs matched byte for byte. Medium differences were small and centered on animated people, maximum mean absolute difference across a picture 0.131% at the cleaning hut. The Medium resort first view remained 12 calls and 122,865 triangles, Low 11 and 106,673. Short settled samples can include an extra character draw depending on the frame.
- `bash "$D/check" LABEL` ran the showcase with `--disable-vsync -- --showcase --crowd=1000 --preset=N --interior=resort,first --framecost=1000 --loadtime`. LOADTIME total in ms Low 2420 → 2732, Medium 2634 → 2755. 146 → 165 files, six readers. Layouts including frame breaks took 185/173 ms. The separate buildings fixture total went 4118 → 4422 and 4347 → 4552. Single runs per combination, including other startup variation.
- Live at 1,002 guests, mean frame time Low 7.43 → 7.34, Medium 7.60 → 7.75. Max 21.4 → 27.6 and 22.6 → 23.0. Livestock count differed by three in the Low run. No steady-state speedup inferred. Outdoor `./play --rendercount --nohud --rcquick --rcshot=walk --preset=N` unchanged at 111 draws / 587k triangles Low and 207 / 1345k Medium.

## Choices made

- Target entry through first draw below 16.7 ms in the paused test, no change to settled drawing, and less than 300 ms extra staged loading on the reference machine. Keep all art. No fal spend.
- Used the previous Codex commit’s identity per commit and the signed-in GitHub CLI credential helper per push because plain Git lacked both. No configuration changes.
- Only prepare layouts that took over 10 ms to build in the primed Medium run and that do not depend on park data. Reuse these bounded, in-memory scenes across park reloads. The in-game room still goes away when the owner leaves.

## Tests

- Before changes, `tools/test/run_all.sh -q -j 4` passed 17/17.
- Furniture stage imported cleanly and passed the quick tier 17/17 and `tools/test/run_all.sh -j 4 -k "interiortest|officetest|loadtest|loadclose"` 4/4. Recorded the 28 building variants with the staged headless capture scene `layout.tscn`.
- Layout stage imported cleanly, quick 17/17 and focused 4/4. Also ran `--buildings --staged --interiortest` (28 rooms passed). Local `bash "$D/verify"` matched all 28 hashes for geometry and light placement, cast and roles, collision rectangles, uses, seats and lift/cot positions against 47a9478. Staged `--demo --interior=resort,first --ticks=600` matched the original unstaged TICKS line.
- Unstaged TICKS also identical after the change (habits 2449229189, money 252300, grass 1408.61, pos 1477.8). Full lines in before-ticks, after-ticks and after-staged.
- At 086b86d the first locked suite lost its temporary directory during the run (full.log). Reran from scratch with TMPDIR="$D/suite-tmp" and `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`. All 117 passed in 8 min 41 s (full-retry.log).

## Left

1. One Medium Juniper food stand entry took 19.05 ms (5.51 entering, 6.34 before drawing, 7.21 drawing). The paired run has no other entries above 16.7 ms. Low loading exceeded the provisional 300 ms increase by 12 ms in the showcase and 4 ms in the buildings fixture. Keep the cache bounded for now.
2. Both versions of rendercount reported three ObjectDB instances and one resource at exit. No exit errors in the room captures. Low on mjapc stays with Matt.
