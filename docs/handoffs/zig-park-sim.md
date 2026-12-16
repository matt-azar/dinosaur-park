# Pool-6 · Park simulation guest work in Zig
Status: done

Codex@cloud-a883 · 2026-12-16 UTC

## Done

- Implementation and reference tests in `a58f2770`.
- GuestKernel 8 chooses poses and places walkers, watchers and queues. `draw` now returns only guests who need `Visitor._present`, including the far-away timing flag. `draw_one` completes the same work directly.
- `needs` and `step` apply the thought and opening pause budgets while collecting results. The script still chooses the budgets, stores references to admitted guests and dispatches events in row order.
- Added reference checks in `guest_test.gd` and `crowd_test.gd`. [Guests](../perf/guests.md#places-and-poses) explains how to keep the rows and the boarding order in sync.

## Measured

Godot 4.7 headless on Linux x86_64 in the cloud, ReleaseFast, fixed 60 fps. The comparison uses the same pool-5 code with and without pool-6, starting from `fb943010`. The showcase used `--showcase --preset=1 --crowd=350`.

Each cell gives two runs in milliseconds per frame at `--threads=1 --framecost=1500`, once in each order. `tools/profile/instrument.py` measured the functions in a separate copy on core 2, including the calls each function makes.

| Measure | Pool-5 | Pool-5 and pool-6 |
|---|---:|---:|
| `sim_tick` | 0.773 / 0.811 | 0.594 / 0.798 |
| `draw_frame` | 0.343 / 0.313 | 0.273 / 0.282 |
| `_queue_thoughts` | 0.037 / 0.026 | 0.025 / 0.029 |
| `_finish_steps` | 0.224 / 0.244 | 0.178 / 0.222 |
| `place` | 0.041 / 0.031 | in kernel |
| `_pose_chosen` | 0.002 / 0.002 | in kernel |
| `flush_lines` | — | 0.002 / 0.003 |
| `watch_targets` | — | 0.034 / 0.035 |

Both passes removed 7.9 `Crowd.place` calls per frame. The instrumented draw took 0.031–0.070 ms less per frame. Guest tick times overlap across runs on the shared cloud machine.

In the guest reference test, 400 guests over 200 frames needed 377 pose selections and 1,550 placements. Both kinds of request now stay in the kernel. All 200 lists of guests still needing script drawing matched. The largest difference in the tested draw rows was 6.69 × 10⁻¹⁴ or less.

## Choices made

- Jobs update independent rows. The kernel resolves placements afterward in row order because a follower can read a leader's place. The stop count belongs to the guest and resets when the row is reused.
- Turning a head and choosing a place used different animal positions. Heads still see the guest tick's positions. Poses and rails use one fresh snapshot per draw to include later animal movement and changes between ticks.
- A building keeps its own boarding order. Removing a party releases its rank immediately. Before drawing, the kernel counts people ahead once per changed queue, including any changes in party size.
- A delayed thought keeps its elapsed time and a simultaneous litter event. A delayed opening pause remains expired for the next tick. Service, passengers, arrivals and patients bypass the opening limit.

## Tests

- Native rebuild, Godot import, `--demo --crowd=150 --guesttest`, `--demo --crowdtest` and `zig fmt --check` on the changed Zig sources passed.
- `guesttest` covers poses, row reuse, simultaneous litter, burst limits and retry order. `crowdtest` compares rail and queue offsets against the prior GDScript, including a moving animal, a watcher following the leader's gaze, boarding, rejoining, a change in party size and clearing a queue.
- `--ticks=1500`, then the same with `--rowsum`, gave the following lines byte for byte before and after.

```
TICKS 1500 browsed=16 dead=0 died=0 habits=2333304235 staff=4,2,1,2,10,10,2,6,1,1 grass=2180.21 gardens=19 manager=Dave/0 park=2994615573 weather=2633195043 marketing=1252233859 story=2274098946 security=2371279281 venues=3427821007 lab=3031861175 fish=1391388550 litter=4177974562 pack=806550401 livestock=4272487972 animals=1138977310 advice=696297534 money=999793 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10474.6 needs=414.31 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=26
TICKS 1500 rows guests=351 76cd9f9b animals=-45aacd410a9d2432 dinos=30 stock=26 money=999793
```

The independent review found no lifecycle, save or ordering defects.

The [integration runs](../perf/parallel-review.md#integration-runs-on-december-16) at `17b0836f` passed 18/18 quick, 14/14 focused, 16/16 release regression checks and 128/128 checked.

## Left

The Medium `./play --benchmark=1` comparison needs a target GPU. The [guest profile](../perf/guests.md#guest-views-and-placement-december-16) gives the cloud measurements and their limits.
