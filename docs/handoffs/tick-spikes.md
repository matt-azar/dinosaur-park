# Item-20 · Guest decisions on busy ticks
Status: done

Codex@dellpc · 2026-12-15

## Done

- `24f211f` claimed item-20 after item-37 released the guest files.
- `9260f7f` ParkSim limits the thoughts and first destinations admitted on one tick. Added a synchronized burst to guesttest and documented the scheduling in `docs/perf/guests.md`.

## Measured

Codex@dellpc measurements on dev against `24f211f`. One headless run each at fixed 60, ReleaseFast, seed 12345. The showcase starts late on day 13. This covers all of day 14 and both day changes. Durations in ms. Each p99 is sorted sample index floor(0.99 × count), zero based.

| Work | Before p99 | After p99 | Before worst | After worst |
|---|---:|---:|---:|---:|
| All 9,600 simulation ticks including settling | 12.62 | 11.92 | 30.86 | 30.03 |
| Same after the first 300 ticks | 12.59 | 11.78 | 20.09 | 18.89 |
| ParkSim tick plus settling, all ticks | 6.60 | 5.47 | 12.02 | 10.37 |
| ParkSim tick alone | 4.45 | 4.29 | 9.03 | 9.38 |
| Guest settling alone | 5.12 | 3.43 | 7.65 | 6.06 |

The first tick was slowest overall in both runs, before the crowd was seeded at frame 5. Mean COST guests including drawing was 3.09 → 3.08 ms. Peak thoughts went from 52 to 28. The heaviest combined guest tick before the change was tick 9, with eight decisions after waits and 47 thoughts. Tick 13 had 19 destination choices. Afterward tick 23 had four choices and 26 thoughts. The worst standalone ParkSim tick rose to 9.38 ms at tick 6321, with 6.71 ms in gate work. Just seven thoughts followed it.

Bus boarding peaked at six parties before and seven after, with 2.04 and 2.35 ms respectively in the guest tick plus settling. At ticks 1453 and 8653, the two day changes, combined guest work was 2.09 and 3.41 ms before, 4.17 and 2.09 ms after. Neither event accounted for the biggest guest spikes.

Command with isolated XDG directories:

```
godot --headless --path . --fixed-fps 60 -- --showcase --crowd=350 --speed=4 --framecost=10000 --ticks=9600 --rowsum
```

Temporary timing probes measured from just before the tick loop's first settle through the post-tick settle, before drawing, with separate clocks around ParkSim, its step answers, arrivals and thinking. Logged counts of waits, arrivals, thinkers, destination choices, boarding and alighting after the clock stopped. Printed cost_lines at the tick stop so the normal framecost exit did not preempt rowsum. Removed the probes and shared the open-gate check between scheduling and admissions.

Before and after:

```
TICKS 9600 rows guests=348 4ea15680 animals=6fd71e023d1fd684 dinos=30 stock=23 money=1146214
TICKS 9600 rows guests=369 5f68fb54 animals=-48be8e9e1ebc8c77 dinos=30 stock=24 money=1146832
```

On dellpc with isolated XDG directories, `timeout 20m flock ~/.cache/dinopark-agents/gpu.lock ./play --benchmark=1` on the GTX 1660 Ti. Medium, 932 × 1005, 351 guests both times. Overall 1% low 59.0 → 60.8 fps, mean 131.4 → 135.7 fps, p99 15.31 → 14.96 ms. Walk 1% low 58.3 → 60.3 fps. One pair of runs cannot separate small differences from machine load. Four of the five slowest COST frames in each run were dominated by ui.late.

## Choices made

- Limited decisions by guest count and game time. Kept the existing kernel timers for retries and the existing settle queue for work already admitted. No wall-clock decisions, cross-tick object queue, save change or native contract change.
- Reserved three quarters of the usual thought budget on gate report ticks. Only idle opening pauses can wait for a destination. Normal arrivals, treatment, service and bus timeouts still dispatch immediately.
- A delayed decision changes the order in which guests draw random numbers, what they see and buy and the subsequent park simulation. Different seeded rows and money are expected. Compare the same build across frame rates and thread counts.

## Tests

- `tools/setup.sh`, `godot --headless --path . --import` clean. `tools/test/run_all.sh -q -j 3` passed 18/18 before and after, including guesttest.
- `tools/test/run_all.sh -j 3 -k 'crowdtest|partytest|buslinetest|seattest|tickguests|threadguests'` passed 6/6. Matching guest checksums at 30 and 144 fps with spreading, matching rows at one and eight threads in a showcase seeded with 1,500 guests.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 127/127 on the measured base.
- After rebasing onto `4a0078f` and rebuilding with `tools/setup.sh`, the same 9,600 ticks without probes on `9260f7f` matched the after line exactly.

## Left

- The remaining gate spikes coincide with periodic exhibit report refreshes. See the exhibit measurements in `docs/concepts/exhibits.md`. A future pass could measure individual card refreshes before changing their timing.
