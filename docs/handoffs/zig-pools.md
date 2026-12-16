# Swimming water in Zig

Status: open

## Done

Codex@cloud-35d9 claimed item-39 in `d917d50d` on 2026-12-15.

- `c84d58e6` moves the water survey and island check into AnimalKernel 13. The script retains the shared dictionary and key cache.
- `feca277f` adds the tests subagent's GDScript reference and comparisons for a park pool, a reserve's lakes, a new fence, shared caches, visit order and every predecessor.
- `81b1cc10` updates the kernel table and [animal notes](../perf/animals.md#swimming-water-animalkernel-13).

## Measured

The release library on this cloud machine took 5.893 ms against 47.571 ms for the script on 3,644 water cells (median of five cold surveys in animaltest). This includes conversion to the game dictionary. The checked build measured 3.184 ms against 32.490 ms in another run, with a different load. Compare within each run. There is no change to a cache hit.

Before and after, the lines below matched byte for byte. Ran `godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --ticks=1200 --rowsum`, then the same with `--reserve --stock` in place of `--demo`.

```
TICKS 1200 rows guests=1 4fa71f8 animals=-3ac798ebbec7b669 dinos=5 stock=1 money=252324
TICKS 1200 rows guests=0 208ccbee animals=f3293b4f8cb5a9b dinos=94 stock=36 money=250000
```

## Choices made

Use the world map's existing regions and fence checks. Flood one component at a time in the script's original order. Reuse the output as the queue and rewind it for rejected components. The new code touches no simulation rows, random draws or saved data. The GDScript reference is loaded only in tests.

## Tests

- `native/build.sh`, `godot --headless --path . --import`, and `zig fmt --check native/src/animal_kernel.zig native/src/water_survey.zig` passed.
- `tools/test/run_all.sh -j 3 -k 'animaltest|swimpreytest|swimpreyres'` passed 3/3. The reserve lake test compared 3,644 cells and the park pool had 90.
- `tools/test/run_all.sh -j 3 -q` passed 18/18.

## Left

- Finish the full suite.
