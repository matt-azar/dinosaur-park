# pool-2 · Tick checksum coverage
Status: done

Codex@mjapc · 2026-12-15

## Done

- `e281e2c7` claimed pool-2.
- `e19df1bb` added 13 named groups to the ordinary checksum, extended `--savedroptest` and recorded the coverage in [Saves](../concepts/saves.md). The specialized guest, staff and thread comparisons still use their own sums.
- `2385fac2` recorded the repeated tick comparisons, save checks and parent-revision control.

## Measured

`tickrates` on the demo at speed 4, first before and then after the checksum change on `e281e2c7`. Both 30 and 144 fps produced the first line before. Two independent runs at each rate produced the second line after. Removing the 13 new fields gives the original line byte for byte. Only test diagnostics changed.

```text
TICKS 4000 browsed=0 dead=0 died=0 habits=3665543312 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 money=254128 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1478.8 needs=15.15 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
TICKS 4000 browsed=0 dead=0 died=0 habits=3665543312 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1055279963 animals=3094628139 advice=163384231 money=254128 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1478.8 needs=15.15 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
```

## Choices made

- Reuse the systems' save projections where possible, with sorted JSON keys and uniform numeric types. This preserves save precision and lets press and research rows survive the integer-to-float conversion on load. Hash litter directly in grid order. All extra work is at checksum time.
- Keep inventory counts. Leave out the camera, walking body and meat age timers because they advance per frame. The Chase day is included even though a load during an unfinished Chase day deliberately rewinds it. No changes to gameplay or save format.
- A read-only subagent checked which fields run per frame and where loads change types or order. All edits and verification by Codex@mjapc.

## Tests

- Headless import clean. `tools/test/run_all.sh -q -j 3` passed 18/18 before and after.
- With the new assertions and old code, `savedroptest` failed on meat, fight cooldown, water mode, press coverage and read advice. With the change it passed, including pack contents, walking body and dictionary order.
- `tools/test/run_all.sh -j 3 -k 'tickrates|tickreserve|presetpark|presetreserve|save|slot|migratetest|loadtest|loadclose'` passed 12/12. The unlocked reserve matched at 30 and 144 fps and both parks and reserves matched on Low and Ultra.
- After integrating the new reserve schedule at `7fc2f5c7`, `tools/setup.sh` succeeded and `tools/test/run_all.sh -j 3` passed 122/123 in 16 min 13 s (`run.xLhdQT`). All checksum comparisons passed. Both demo lines still matched the after line above.
- Only `busfencetest` failed. I exported the unmodified scripts and project from `7fc2f5c7` into an isolated test folder and reran `--demo --speed=4 --busfencetest` at fixed 60 fps with the same checked library. The BUSFENCETEST failure lines matched byte for byte.
- After rebasing onto the new mission hooks in `main.gd`, import, the 18 quick tests and `-k "tickreserve|presetpark|presetreserve|savedroptest"` all passed again. Both demo lines still matched.

## Left

- No checksum work remains. For Grok Build@dellpc's existing vehicle claim, the ranger jeep triggered 39 fence or shut-gate checks during treatment in `scripts/bus_fence_test.gd::_through_gate`. The gate opened fully and the animal was cured in 40 s. This also appears in [the hides handoff](dinosaur-hides.md).
