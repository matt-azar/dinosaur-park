# Dinosaur posing in Zig

Status: done

Codex@mjapc · item-14 · 2026-12-15

## Done

- `291d8a21` claimed the pure port. The animation overhaul entry says no agent is active and reserves changes to the look for Matt. The overlap reported by the claim checker is on that entry.
- `1f7c8c1f` added a test-only copy of the current animation and a paired skeleton comparison before switching the live implementation.
- `251dbd03` recorded the initial timing split and the test plan.
- `8f31af78` registered PoseKernel 1, moved the live solver and bone writes into Zig, and added exact difference counts. See [the pose contract](../models.md#native-dinosaur-poses). The test, pose math and rig binding were developed in parallel under Codex@mjapc.

## Measured

On mjapc, headless at fixed 60, 1,500 walking poses per species without foot placement or fence queries. During the baseline quick suite, the original averaged 53.31 µs per pose across all twelve species. Replaying just the bone setters with constant arguments took 3.44 µs including loops and dispatch. That leaves about 49.87 µs for everything else including clip sampling. Target under half the original total cost with unchanged bone transforms.

For the comparison, I stashed the port on `251dbd03`, rebuilt the library and imported, ran the three commands below, restored the port, rebuilt, imported and repeated. Godot 4.7.2, Linux ReleaseFast on mjapc, no suite running alongside. Results are mine, pending review.

| Headless measurement | GDScript | Zig |
| --- | ---: | ---: |
| Walking pose, mean over 12 species | 31.18 µs | 6.82 µs |
| Separate GDScript setter replay | 2.14 µs | 2.23 µs |
| Medium showcase animals draw | 1.27 ms | 0.76 ms |
| Medium showcase animals total | 1.58 ms | 1.10 ms |

The setter replay is a control with constant inputs. The port still calls Godot for each bone, from inside a single native pass. The showcase sample is noisy. Guests went from 1.43 to 1.64 ms and the slowest frame from 19.0 to 33.1 ms, led by guest and staff work. No on-screen frame rate claim.

```sh
godot --headless --path . --fixed-fps 60 -- --showcase --preset=1 --crowd=350 --ticks=600
godot --headless --path . --fixed-fps 60 -- --showcase --preset=1 --crowd=350 --framecost=1500
godot --headless --path . --fixed-fps 60 -- --demo --posetest --posecost
```

Before and after, byte for byte. The simulation does not read the new drawing clocks.

```text
TICKS 600 browsed=15 dead=0 died=0 habits=4233860815 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2415324667 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=702490959 animals=3346446606 advice=913395573 money=1040635 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10735.9 needs=410.03 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=26
TICKS 600 browsed=15 dead=0 died=0 habits=4233860815 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2415324667 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=702490959 animals=3346446606 advice=913395573 money=1040635 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10735.9 needs=410.03 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=26
```

## Choices made

- Keep Godot's interpolation of the imported clips and use its quaternion operations from Zig. Batch the writes for each skeleton. Preserve the script callbacks for ground and fence queries, the shared foot placement pass and the drawing-only random stream.
- Compare every local transform including scale, with a limit of 0.00001 on the length of each basis column difference and origin difference. The reference runs only in the test.

## Tests

- Before the port, clean headless import, `tools/test/run_all.sh -j 3 -q` 18/18, `tools/test/run_all.sh -j 2 -k posetest` 1/1. All 20,160 paired poses matched exactly.
- After the port, clean import and `--demo --posetest --posecost` with zero differing bone transforms across all 20,160 paired poses.

- After the port, `zig fmt --check` on the changed Zig files, `tools/test/run_all.sh -j 3 -q` 18/18 and `tools/test/run_all.sh -j 2 -k 'posetest|rigtest|containtest|dinotest'` 4/4. The latter measured 14.859 ms for crowded livestock.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 3` on the port before rebasing, 125/127 in 26 min 34 s (`run.2XLHyY`). The two failures were busfencetest (39 crossings) and dinotest (22.499 ms for crowded livestock against 20 ms).
- The bus failure matched the entire result line of a checked build from `251dbd03`. Rebased onto `01dee29a`, including the item-26 vehicle fix. `tools/test/run_all.sh -j 1 -k 'dinotest|busfencetest|posetest'` passed the bus test with zero crossings and all poses exactly. Dinotest exceeded the livestock budget and stopped a goat meal early.
- After the item-11 meal test fix in `e6f1c954`, clean import and `FAST=1 NO_BUILD=1 tools/test/run_all.sh -j 1 -k dinotest` passed the meal check and failed only crowded livestock (24.719 ms). For a paired check I archived the scripts and native sources at `e6f1c954`, rebuilt ReleaseFast and ran `godot --headless --path . --fixed-fps 60 -- --demo --dinotest` serially on the archive and the port. Both failed only that timing limit (see below).

## Left

1. The crowded livestock test exceeded 20 ms both without and with this port (34.041 and 38.017 ms respectively, as played 1.902 and 1.983 ms against 8 ms). It times only 120 calls to `stock._step`, outside dinosaur posing. The worst wall step alone took 3.89 and 4.36 seconds. Investigate the single-step spike separately. No test thresholds changed.
2. GPU comparison of the hunting pose sheets on dellpc. GPU runs on mjapc require Matt's approval. The rigs, meshes, clipping decisions and shaders are unchanged.
3. Add PoseKernel 1 to the kernel table in `docs/native.md` when item-26 releases it. The contract is in `docs/models.md`.
