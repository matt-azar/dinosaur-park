# Emergency dispatch in Dinosaur Park 0.4.0-beta.1
Status: done

## Done

- `2999e17a` keeps the original request through blocked repairs, sends returning trucks to nearby breaches and recognizes an empty safari jeep parked at its station. Rescues under guard or in transit stay active. A dead or removed target cancels the call. A guarded animal safely enclosed when the last section closes completes its rescue without another transfer.
- `714f84fb` lets a guard move a sleeping escapee clear of a breach and keeps the call when a return route fails after pickup. Independent review by Codex@dellpc-dispatch-review identified those two cases and checked the fixes.

## Measured

Starting from the same Showcase Park checkpoint at tick 138900, count the simulator's `work_done` and `expired` events by task. Each column covers 25,000 ticks. The comparison is with the previous standalone game, not Godot.

| Outcome | Before, 1cdd1661 | After, 714f84fb |
| --- | ---: | ---: |
| Fence sections broken | 65 | 64 |
| Sections repaired | 30 | 64 |
| Fence orders expired | 18 | 0 |
| Rescues completed | 0 | 15 |
| Rescue orders expired | 18 | 0 |

Different responses changed the later simulation. At the original 64,000-tick cutoff (tick 154226), the old build had mended 21 of 65, with 44 open. Ten rescue expirations included four deaths and six sleeping patients under guard. Four repair calls were waiting for reassignment and one failed when a resident was present. The fix had mended 63 of 64 by this point. At tick 154587 the last repair also completed the five remaining rescues. Of the 15 rescues during the incident, two involved transport. The other 13 were secured in place. The newer item-128 Showcase starter reached the same end tick with all 69 gaps fixed and no rescue or repair expirations.

## Choices made

- Preserve the response deadline until a crew reaches the job. Count actual guard, repair and delivery time separately by advancing the existing deadline. Unstaffed jobs and stalled outbound travel can still time out. No save format change.
- Follow Godot 0.3.1's ranger range, sedation top-ups and boat fallback. Retry an obstructed repair without billing it. Do not build through a person, animal or active vehicle. A guard can move a sedated animal up to three cells over unobstructed ground. Check its body against rebuilt sections before placement. Keep guarding if no safe spot is available.
- The original checkpoint was generated from the item-126 Linux Showcase starter at tick 90226. The emergency save has SHA-256 `05e2c8ef506c90e7494f5d81f4f3d6315bdf7184ca0483184fa3ca0412d5f310`. The scenarios are local development fixtures, outside tracked content.

## Tests

In an isolated profile, with `start` set to the item-126 starter and `out` a fresh directory, run each comparison build separately.

```sh
tools/run.sh run "$start" 48674 --threads 1 --save "$out/emergency.save"
tools/run.sh events "$out/emergency.save" 25000 --save "$out/end.save" > "$out/events.jsonl"
tools/run.sh operations "$out/end.save"
tools/run.sh run "$start" 64000 --threads 1 --save "$out/whole.save"
tools/run.sh run "$start" 56674 --threads 4 --save "$out/halt.save"
tools/run.sh run "$out/halt.save" 7326 --threads 4 --save "$out/resume.save"
cmp "$out/whole.save" "$out/resume.save"
tools/run.sh verify "$out/resume.save"
```

- The final continuous and restarted saves matched byte for byte (SHA-256 `b76bda8712c5cb8c182baa579713bbc0dc8b7c295fd269224f70ed150cf7ae87`). The extended run and the event capture also matched (SHA-256 `135a215a06362432f19e52d95dd1b6b002da15d45eb92558bb5c203dd6f56c5b`).
- `tests/run_all.sh` passed on the first fix with 741 Zig checks and the headless scenarios. After review, the ReleaseSafe application suite in `src/unit.zig` passed all 706 tests including the two additional cases. `tests/operations.sh --viewer` passed both staff and visitor checks using the updated Linux build. Tested the emergency checkpoint on High on the GTX 1660 Ti.

## Left

No outstanding rescue or fence issue in either replay. Three guest medical calls and a separate animal treatment still expired during the first extended replay. The earlier build had two guest medical expirations. No change to their time limits. Windows and browser playthroughs were not exercised for this fix.
