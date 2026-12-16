# Roads four cells wide

Status: done

Grok Build@dellpc · item-33 · 2026-12-15

## Done

- `f97ac542` lays the four-cell piece, the version-10 loader, the lane inset and the pictures' code.
- `0c282723` records MapKernel 12 in `docs/native.md` and `docs/orientation.md`, and the test runs from after the rebase.

A new road is a piece four cells square (`ParkMap.ROAD_WIDTH`). Offsets from the dragged cell are -1, 0, 1 and 2. The dragged cell is the south or east cell of the pair that shares the center line (lower z is south, lower x is east), and the line is drawn on the edge between offsets 0 and 1. Each lane is two whole cells, 4 m.

The Road tool, placement, removal, bend packing, fillets, lane dashes, bridge width, footbridge clearance and the bulldoze window all use that piece. `MapKernel` is 12. `Terrain.KERNEL` matches. The shader and `MapRef` tint a whole bend only when the code is below the fillet base (201). Codes 101–144 are bends, not fillets.

Old saves stay three cells wide until the loader. Save version is 10. `widen_fourth` adds one cell on the west or north side of a straight run that is exactly three road cells, when that cell is free, and `widen_fourth_bridges` does the same for a road bridge. A road under a footbridge is left alone. The fill that closes a corner will not make a five-cell strip. Nothing outside the loader treats a three-cell road as a special kind.

`Drive._lane_for` measures the road it is on, up to three cells each side of the route cell. A side cell counts when it is road, not across a fence, and its far side is not a fence. It also has to still be road two cells ahead, unless the road itself ends there. The body is kept inside that measured half-width. A fence on the right uses a 1.05 m inset. The oncoming gap stays 3.4 m. Bend lanes sit a quarter of the road width out (2 m).

`Game.COST_ROAD` is still 25 a cell, so a meter of four-cell road costs four thirds of a meter of the old road, and a square meter costs the same. `route.zig` is unchanged. A road cell is still weight 1 and off-road is still 12.

`docs/concepts/map.md`, `docs/concepts/saves.md` and `docs/perf/map.md` describe the piece, the loader and MapKernel 12.

## Measured

Pictures are not in the repo. They are 1280×720 PNG files under `/home/mja/.cache/dinopark-agents/shots/item-33/`, taken on dellpc with `xvfb-run` under `gpu.lock` and the private XDG home `~/.cache/dinopark/agent-user/grok`. No `--headless` (that path has no viewport texture).

There are no before pictures. The working tree already had the new roads, and a worktree of the claim commit `af517bc4` could not import: the fonts (`SourceSans3.ttf`, Fraunces) are Git LFS and that worktree had no import cache.

After, `--demo --bridges`:

| File | What it shows |
| --- | --- |
| `straight-above.png`, `straight-walk.png` | The east-west road under the footbridge at (171, 35). Two lanes, dashed center line, walking view down the road. |
| `bend-above.png`, `bend-walk.png` | The demo service-road corner near (108, 16). The walk shows the pen fence on the curb. That stretch stayed three cells wide because the fence blocks the fourth cell. |
| `junction-above.png`, `junction-walk.png` | The spur near (109, 28) meeting the service road. |
| `bridge-above.png`, `bridge-walk.png` | The road bridge over water, midpoint near (70, 37). Four cells, dashed center. |
| `overpass-above.png`, `overpass-walk.png` | The footbridge over the road at (171, 35). |
| `gate-above.png`, `gate-walk.png` | The park entrance near (128, 8). That approach is a path, not a four-cell road. |

After, `--showcase` (the demo does not place a bus stop or a fence gate):

| File | What it shows |
| --- | --- |
| `busstop-above.png`, `busstop-walk.png` | The stop at (100, 14) beside a two-lane road. The shelter sits on the curb. A footbridge crosses just north of it. |
| `fencesgate-above.png`, `fencesgate-walk.png` | The fence gate at (46, 100)–(46, 101) along a two-lane road. |

`TICKS` before this change was not measured. The attempt printed `NATIVE FATAL` (AnimalKernel in the loaded library was 11, the game wants 12) and exited 137. That library was stale. It was rebuilt ReleaseFast after the bend-tint edit, and the after run used that build. There is no before line to pair.

After, dellpc, Godot 4.7, `godot --headless --path . --fixed-fps 60 -- --showcase --ticks=600`, same private XDG, under `gpu.lock`:

```text
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=1700418966 advice=2510579916 money=960640 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618704 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1994 stock=27
```

The checksum moves because vehicles drive on wider roads, so paths and times change. `roads=1994` is the showcase after the loader. An earlier published line in `docs/handoffs/zig-posing.md` had `roads=1533`, but that run also passed `--preset=1 --crowd=350`, so it is not a pair. The added cells are the fourth cell. Do not read the other fields as a before and after.

`nativeshow` looks for a clear 40×34. The old walk stepped by two, so it only tried even columns. The fourth cell of the north-south road beside that clearing is the west side (higher x) and occupies x=142, which was the only even column the walk could land on. A probe of the 40×34 at (142, 120) found 26 road cells and nothing else hard. (143, 120) was clear of roads. The walk now steps by one. The passing run found the site at (143, 73) and the ground mesh matched `MapRef`.

## Choices made

- The new piece is the only road the tools know. The loader is the only place that still knows a road used to be three cells wide.
- The fourth cell is the west or north side (higher x or higher z). That is the side a new piece already extends, so the center line stays on the same edge.
- A run is widened only when it is a clean three cells, length at least two, and the new cell is free of road, water, buildings, paths, track, bridge and a fence on the shared edge. Roads and road bridges under a footbridge stay narrow.
- Corner fill refuses a cell that would make the span wider than `ROAD_WIDTH`.
- `route.zig` is not changed. Width does not change the per-cell weight.
- `Game.COST_ROAD` stays 25. Cost per square meter is unchanged.
- Lane scan cap is 3, not 8. Off-road points are not shifted. `_on_rails` still aims at the raw route cell and sets the lane offset back to 0. Following the lane inside the rail, and shoving off-road points off a side fence, put the body over fences (`busfencetest`, `bustest`).
- A side cell counts only with the ahead check above. Dropping the offset on the last cells of a road, with no exception when the road itself ends, put the staff bus on the fence-line cell.
- The right-hand fence inset is 1.05 m. The 0.35 m inset left the 8 m × 2.8 m bus yawing into the demo pen fence on the three-cell leftover (driving west, right is north). An unfenced four-cell bus lane is unchanged: half-width 4 m, want 2.0 m.
- Oncoming separation stays 3.4 m. `BUS_PATIENCE`, the 14 m call distance and the 12-cell feet allowance stay as they are. `_pulled_up` stays.
- Whole-bend tint is `bend > 0 and bend < 201` in both `ground.zig` and `map_ref.gd`. The old `<= 100` dropped codes 101–144, and a stale library then failed the mesh compare.
- `nativeshow` keeps the 40×34 and the margins. Only the step changed, from 2 to 1.
- Integer division in GDScript is `/`. `//` does not parse.
- Version 5 and 6 comments in the save code stay as history.
- `assets/parks/` is not edited. The showcase file stays version 9 and widens on load. The browser zip was not rebuilt.
- When this item ended, item-34, item-21, item-43, item-44 and pool-7 were set to open. item-36, pool-8 and item-23 still need files item-40 claims (`map.zig`, `route.zig`, `movement.md`), so they wait on item-40 instead of item-33.

## Tests

`zig fmt --check` on `native/src/ground.zig` and `native/src/map_kernel.zig`. Headless `--import` exited 0.

The library in `bin/` is ReleaseFast, rebuilt with `native/build.sh` after the bend-tint edit, and newer than `ground.zig`. The runs below use `FAST=1 NO_BUILD=1` so they load that library.

On this tree, before rebasing onto the later `dev` (AnimalKernel 13 and GuestKernel 6 landed while this was open), `FAST=1 NO_BUILD=1`:

- `tools/test/run_all.sh -j 3 -q`: 18 of 18 passed in 1 min 42 s. Log `run.w9xhzS`.
- `tools/test/run_all.sh -j 3 -k 'movetest|bustest|buslinetest|staffbustest|busfencetest|vehiclebody|bridgetest|nativetest|terraintest|nativeshow'`: 12 of 12 passed in 2 min 20 s. Log `run.97YdaW`. That is `movetest` at speeds 1, 2 and 4, `bustest`, `buslinetest`, `staffbustest`, `busfencetest`, `vehiclebody` (88 s), `bridgetest`, `terraintest`, `nativetest` (86 s) and `nativeshow` (65 s, site (143, 73), mesh matched).

Logs are under `/home/mja/.cache/dinopark-agents/tmp/grok/dinopark-tests/`. Two earlier failures are obsolete: `staffbustest` before the fence inset, and `bustest` / `busfencetest` while rails followed the lane.

After rebasing onto `5a256c1c` and rebuilding ReleaseFast (`AnimalKernel` 13, `GuestKernel` 6, `MapKernel` 12), the same two commands passed again: quick tier 18 of 18 in 1 min 45 s (`run.4JkQ5X`), and the named tests 12 of 12 in 2 min 22 s (`run.K0jMr9`). `nativeshow` matched the mesh.

`flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` on `0c282723` (then fast-forwarded, no code change): 127 of 127 passed in 10 min 11 s. Log `run.EXpVrv`. The slowest were `threadguests` 119 s, `nativetest` 110 s, `vehiclebody` 104 s, `nativeshow` 87 s and `threadreserve` 84 s.

## Left

1. Item-34 tidies the showcase. Start from what the loader left narrow or odd. Roads and road bridges under a footbridge stay the old width. The bus-stop shelter at (100, 14) sits on the curb of the widened road. The fence gate at (46, 100) still reads. `assets/parks/showcase.json` is still version 9. The road at x=142 took the west edge of the clearing `nativeshow` used to find on an even column. The search now finds (143, 73). Do not shrink the 40×34.
2. The demo service road beside the herbivore pen stays three cells wide where the fence between z=17 and z=18 blocks the fourth cell. The pen is (110, 18)–(126, 38) with the park center at 128. The spur near (109, 28) may have gained a cell on the pen side. Bulldoze still takes a narrow road a cell at a time, and `_lane_for` still drives it.
3. `scripts/ui/hud.gd` still says "A two-lane road, three tiles wide." The Road tool hint in `build_tool.gd` already says four tiles. The Ask Dave claim had that file when this item started, so the sentence was left.
4. `scripts/exhibit.gd` line 223 still says a road is three cells wide. The count itself is every road cell once buses run, and `track_mid` once a tour exists. The file was unclaimed. It was left so this item stayed inside its claim.
5. `docs/concepts/movement.md` still describes three-cell roads and three-cell bridges. Item-40 claims that file (`dinosaur-navigation.md`). `docs/native.md`, `docs/orientation.md` and `docs/perf/map.md` say MapKernel 12.
6. MapKernel is 12. Item-36's walls note says the unpushed try used 12, so the next bump is 13. Item-36, pool-8 and item-23 now wait on item-40, which claims `map.zig`, `route.zig` and `movement.md`. This item did not edit `route.zig`. Item-40's claim also names `docs/native.md` for AnimalKernel. The MapKernel row there is 12. The AnimalKernel row was already 13 and was not changed.
7. `--seats=doors` in `scripts/guest_tests.gd` looks for a north-south road core with no road two cells to either side. A four-cell road has no such cell, so the probe falls back to `LANDING + (0, 13)`. Item-37 is done and that file is unclaimed. It was left because the probe is a picture hook, not the road.
8. The browser build still has the old save version. Rebuild it with `tools/web/build.sh` when the desktop release goes out. This item did not run that script.
9. `docs/handoffs/vehicle-people-buildings.md` still describes the three-cell measurements from before this item. Item-36 and item-37 carry that file.
