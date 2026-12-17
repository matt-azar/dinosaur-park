# Test reliability

Codex@cloud-a883 reviewed the December 14–16 reports for item-54. Use the [runner](../testing-flags.md) and the [shared failure procedure](../handoffs/assignments.md#how-work-reaches-you) to classify a new failure. Verify the same test against a clean build of its baseline before treating it as unrelated.

## Evidence from December 14–16

Reviewed 728 commits from 00:00 UTC December 14 through `9a33b140` (05:49 UTC December 16), including changes to 114 handoff paths, 96 with deletions. Use `git show <commit>:docs/handoffs/<name>.md` to read a folded handoff. The four local verification records available at the audit (`ew8jfe`, `gr0RDY`, `H7s1I5`, `NmXRn5`) had 33 passing results. One had changed inputs. Recording began with item-53, so none establishes the outcome of an earlier desktop run. This was a cloud checkout without the watcher logs on dellpc.

| Test | Cause and evidence | Fix and historical checks |
|---|---|---|
| `dinotest` crowded livestock | Eleven suite reports exceeded 20 ms for 1,000 livestock. Shared load affected the checked build and the release build, including CPU measurements. See figures below. | `222896bf` selected ReleaseFast and `3a7c3c14` charged one thread's CPU time. Contention still mattered. Keep the 120 crowded and 240 ordinary steps, with means below 20 and 8 ms. The load check exposed a real [herd lookup stall](animals.md#forming-herds-after-a-crowded-release). |
| `dinotest` goat meal | In `run.tjikZr` a 35.8 m chase left time for 9 kg of a meal. | `e6f1c954` kept 4,800 steps to start eating and allowed the meal its own duration. Same chase, 41 kg, hunger 0.02. A separate speed drop at a waypoint was real and fixed in `1dbb9ba3`. |
| `dinotest` fishing and ambush | The demo consumed different draws after track curves, failing the swim return and strike on `eac0a68f` and `a1f626c8`. | `45fa5332` seeds the stages independently with 5001 and 5002. The combined suite passed 128/128 (`56038239`). |
| `shifttest` and `viewtest` | The same 124/128 runs lacked a spontaneous outing and counted a shop visit while the other guest was still on the deck. | `db597ac1` uses shift seed 5003, producing three outings. `80525b0d` counts only the tower and door visits. Both passed in the 128/128 run. |
| `medtest` | A departed guest could be freed mid-stage. Later, a low smoothed mark with four perfect scores exposed a real adviser error. | `6ffe3a64` uses `Game.live` for test guests, 115/115. `cc7c60e9` fixed advice when no score was weakest, 128/128. |
| `nativeshow` | Widening roads took the only even x coordinate the fixture checked. The 40×34 site still fit at x=143. | `f97ac542` searches every cell with the same margins, found (143, 73) and matched the reference mesh, 12/12. |
| `buslinetest` | The rider boarded both lines but his random 510.9 s park visit expired before he got off at 533.1 s (`11639412`). | `f2301ea5` keeps the rider for the existing 900 s test window after checking his original plan. Both waits, both rides and arrival on foot remain required. Passed at 533 s (`4d234bff`). |
| Mission bot pause | Space jumped in walk mode. The bot moved 12.67 m during its pause check. | `d59939e9` presses the HUD control. In `2e9ec237` the clock stayed fixed with 0 m motion for 180 frames. |
| Import and quick/full startup | Missing Grade or Palette caused repeated parse errors (`e0ff3c20`, `84bc2204`). Two fonts failed on first import (`f38bf3d6`). | `4f4285c0` refreshes stale caches even with NO_BUILD, `f868bbb9` shares the cache with the checked project, `b970c25c` defers font loading to theme creation. Palette retry 116/116, clean setup and quick tier 18/18. |
| Native import, capture and mesh checks | Concurrent rebuilds removed the binary while Godot started (`3efcb440`, `616ee9fd`, `75924d61`, `d35796ad`, `d6e40dd1`, `c60d3335`). `f97ac542` separately reports a stale AnimalKernel 11 against 12 and stale bend tint. | The overlapping checks passed when repeated after the build. Rebuild matching sources before comparisons and publish only complete binaries and extension files. Reject mismatched versions. |
| Interrupted suites | `cc5a447a` lost a live temp directory. `0d4b97a9` saw TERM after all 17 tests passed. `3d9c3a77` saw a shell error after 127/127, also on an empty command. | A private TMPDIR retry passed 117/117. `cde026a5` isolated output and protected active user directories. No test assertion was identified for these interruptions. |

Crowded means in ms, keyed to the handoff commits. The four-worker reports include `4072de85` 21.606 (alone 11.203), `222896bf` 20.389 (checked alone 15.9, release 11.5) and `1648e6f1` 23.747 (alone passed). `575cf547` recorded 73.556 in parallel and 10.673 alone. Later reports gave `7390be84` 24.842 (alone 11.974), `20d33fcd` 22.499, `97e3c617` 20.860 (serial 11.151), `5a256c1c` 42.497 (serial 16.446), `33df3fb6` 26.140 (busy retry 61.564, quiet 15.751), `aa48e533` 37.258 (alone 13.259 and 11.938), and `7c70fd09` 69.683 (control 30.089, change 28.007). Targeted navigation checks also missed under load, control 64.622 and change 64.882 (`11639412`). The isolated integrated build gave 10.985 crowded and 0.650 ordinary (`4d234bff`).

### Failures that exposed defects

- `dinostuck` logged 86 s on the showcase (`a38c6466`). A later 355 s hold ended in starvation. Item-40 reduced 137 holds to one over 85,000 ticks (`11639412`). The remaining 16 s animal was waiting for treatment and calling. The old probe could also count idle time after a hold started because it closed on elapsed time. Keep the 60 s boundary at 900 ticks of attempted movement.
- `threadguests` disagreed across one and eight threads in `575cf547` and agreed alone. Seat and indoor choices used instance IDs. `13d35b44` and `917abc90` use stable park numbers. Four loaded checked comparisons and one release comparison agreed (`ff1ee9ea`). The original failing pair was never conclusively attributed.
- `busfencetest` reproduced 39 gate or fence violations on the control (`2e9ec237`). Item-26 corrected vehicle behavior and the rerun recorded zero (`20d33fcd`). Early `staffbustest`, `bustest`, `buslinetest` and `outposttest` failures also caught bad routes or clearances (`50364462`, `4b78d4cb`, `f97ac542`). Keep the physical checks.
- A later cloud `guesttest` failure (`QU8IeM`) found a real square-root precision difference in the guest port. Explicit float32 rounding restored parity in `28e7c3b2`, followed by passes in `c4RLAb` and `So6Hfd`.

## New checks

- `621572e8` stages native builds before publication. The tests pause one compiler while another target finishes, fail with partial or empty output and check the final extension. A web-only build cannot conceal a stale desktop library from the launcher.
- `b6806669` starts the livestock timing test before its own worker pool. Processor time removes preemption, but memory contention and frequency scaling can still distort the measurement. The runner also detects missing asset import metadata after a partial cache restore. During integration a copied class cache with no font metadata caused 1 MiB logs. Reimporting with the source metadata restored gave 18/18.
- Recheck the tooling with `python3 -m unittest discover -s tools/test` and `python3 -m unittest discover -s tools/agents`. The first run with both changes passed 20 runner and 29 watcher and status tests.

- The launcher hardware fixture now supplies the same native library entries as the host, including on the case that hides `xrandr`. Its stand-ins run without a GPU. `tools/test/play_gpu_test.sh` passed.
- Two Linux ReleaseSafe builds produced different exact digests (`9f62193df340` and `3beb676dfb9e`). The differences were anonymous Zig symbols. Both gave `4e78a29d99dc` after stripping private copies. [Comparing runs](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#comparing-runs) describes the distinction. The additional verification test passes and detects mid-run replacement.

### Measuring time stuck at a fence

`aacc6827` counts ticks on which a dinosaur has somewhere to go. The probe used to add idle time after detecting an episode. A dinosaur attempting to move for 16 seconds and resting for 45 could therefore fail the one-minute check. An animal waiting for a ranger without a route is also stationary by design. A new destination at the same position still counts toward the same episode.

The limit is unchanged. At 15 Hz the 899th active tick is below 60 seconds and the 900th fails. `--demo --fencestucktest` checks both boundaries as well as 240 active ticks followed by an idle pause and a treatment wait. `--showcase --speed=4 --nodraw --dinostucktest=7500` exercises the live park.


## Loaded checks and a real herd stall

A pre-fix four-worker run (`n7lvY0`) running beside a separate suite missed the crowded deadline, even with the runner's isolated timing slot. Its crowded mean was 21.835 ms of CPU and 21.863 ms elapsed. One step used 2.473 s of 2.624 s elapsed. Another release sample (`90WnQs`) recorded 20.041 ms CPU. Both used the same release library and game inputs for this test. Passing samples also showed a single step longer than a second. The four-worker run was stopped after the failure was recorded and superseded by fresh full runs.

Treat the concentration in one step as a game performance defect. Item-55 changed which neighbor rows need to be resolved in the actual game. It preserved the original sample, both limits, the first crowded tick and the single attempt. The herd assignments agreed with the control. Keep reporting the worst step alongside the mean.

The vehicle tests also caught real regressions during integration. A combined sweep masked contact with a wall while a truck was still backing out of contact with a fence. A separate wall sweep and a regression at the same platform now catch that first contact. `staffbustest` found an impossible departure and `busfencetest` caught a lost route. The revised departure selects a clear berth once. `medtest` failed because the buggy wedged sideways 38 m from the patient. The control finished in 64 game seconds. Allowing the stalled buggy a swept turn cleared it in 94 seconds. See [vehicle checks](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#vehicle-overlap-checks).

### Repeated release tests

Use a private `TMPDIR` per worker. Run `NO_BUILD=1 FAST=1 tools/test/run_all.sh -j 1 -k '^(dinotest|dinostuck|fencestuck) '` after building the matching release library. The first series used the same inputs in all five runs (key `31a3a4afa3f5`). Each test ran on its own in that worker. Other suites were active on the machine. The two fence tests passed five times each. The herd failure in the last row of that series prompted item-55. The second series selected only `dinotest` on the optimized build (key `021e78306616`). All ten records reported stable inputs.

| Test | Result in order | Evidence |
|---|---|---|
| `dinostuck` | 5/5 passed | 7,500 ticks on the showcase each time |
| `fencestuck` | 5/5 passed | 899/900-tick boundary, idle and treatment waits |
| `dinotest` before item-55 | 4/5 passed | Crowded means 10.429, 10.001, 16.245, 9.262, 20.041 ms |
| `dinotest` after item-55 | 5/5 passed | Crowded means 2.150, 1.839, 1.836, 3.085, 1.919 ms |
| Normal play in the same five optimized runs | 5/5 passed | Means 1.114, 1.331, 1.105, 1.536, 1.019 ms |

The table uses mean thread CPU per step. The longest single crowded step by elapsed time in the optimized runs was 241 ms under contention. Meeting the mean budget still allows visible hitches. For new reports keep the worst elapsed step and the CPU mean separate.

### Paired full suites

Both four-worker runs passed `dinotest`, `dinostuck` and `fencestuck` in their first attempts. The crowded and ordinary means in ms were 0.967 and 0.550 in the first run, 0.991 and 0.579 in the second. Their longest crowded steps took 42.412 and 41.827 ms elapsed. The first run failed the vehicle wall check. The next run included the wall and traffic fixes and passed all 128. A release run with one worker overlapped the second suite. It passed all 16 cases, including both fence probes, livestock timing, both native fixtures, migration, shifts, views, guest tick and thread comparisons. While the four checked workers were active, its crowded and ordinary CPU means were 2.601 and 1.047 ms with a worst crowded elapsed step of 105.110 ms. The [integration report](parallel-review.md#integration-runs-on-december-16) records the keys, elapsed times and limits of this comparison.
