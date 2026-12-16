# Pool-5 · Guest views of animals

Status: done

Codex@cloud-a883 · December 16, 2026

## Done

- Implementation and reference tests in `28e7c3b2`.
- Ported the animal scan from `Visitor._think` to `GuestKernel.observe` and `ExhibitView.look`, including visibility, weighted excitement gain, the animal to face and sight memories in park order. A single ray answers both concern and enjoyment when an animal is sick.
- Added the native `Watch` table indexed by dinosaur row. The three saved totals and eight recent hidden cells are now owned by the library. `Dinosaur` exposes the old totals to saves, exhibits and marketing through properties. The recent cells are a copy on read.
- Added `GuestDraw.observe_gd` and the exact comparison under `--guesttest`. The first run caught a gain difference of about 0.00000000107. In Zig, asking directly for a double length made the square root run in double precision. Rounding the length as a Godot Vector3 does fixed that discrepancy.
- Documented both sides of the contract in `docs/perf/guests.md`, `docs/perf/animals.md` and `docs/concepts/exhibits.md`. This port bumps GuestKernel to 7 and AnimalKernel to 17. Pool-6 takes the next guest version.

## Measured

The comparison uses the same source tree at `fb943010` with and without this port. Godot 4.7 stable and Zig 0.17.1, ReleaseFast, Linux x86-64. The two parks used the same arguments, headless at fixed 60 with `--showcase --preset=1 --crowd=350`.

`--ticks=1500` and `--ticks=1500 --rowsum` matched byte for byte before and after. Both builds printed these lines.

```text
TICKS 1500 browsed=16 dead=0 died=0 habits=2333304235 staff=4,2,1,2,10,10,2,6,1,1 grass=2180.21 gardens=19 manager=Dave/0 park=2994615573 weather=2633195043 marketing=1252233859 story=2274098946 security=2371279281 venues=3427821007 lab=3031861175 fish=1391388550 litter=4177974562 pack=806550401 livestock=4272487972 animals=1138977310 advice=696297534 money=999793 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10474.6 needs=414.31 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=26
TICKS 1500 rows guests=351 76cd9f9b animals=-45aacd410a9d2432 dinos=30 stock=26 money=999793
```

Two runs of `tools/profile/instrument.py` on copies with `--threads=1 --framecost=1500` used one pinned CPU. The second round ran the builds in reverse order. Each saw 11 thoughts per frame. Times are milliseconds per frame after warmup.

| Profile | Before, runs 1 and 2 | After, runs 1 and 2 |
| --- | --- | --- |
| `_think` own | 0.986, 1.375 | 0.881, 0.826 |
| `_think` including calls | 1.407, 1.911 | 1.948, 1.758 |
| `_view_animals` including calls | part of `_think` | 0.758, 0.661 |
| `_update_happiness` | 0.170, 0.220 | 0.219, 0.195 |
| `_passing` | 0.060, 0.087 | 0.090, 0.075 |

The new helper accounts for part of the drop in `_think`'s own time. Inclusive time rose in the first pair and fell in the second. The port removes about 16 calls to `watched` per frame and leaves 0.2 of the former 16.2 `sight_point` calls. Refreshing all 30 displays for each frame's share raised `wow` calls from 17.2 to 30.8 and `spectacle` from 10.0 to 30.9. These shared-host runs do not establish a speedup.

## Choices made

- The new watch rows are independent of the movement rows and reset on reuse. This keeps the physical row schema and its checksum intact. Watch totals and cells have an independent regression.
- The animal list is indexed when `look_about` runs at the start of the guests' tick. The animals move later, so the library uses a private instance of the same spatial grid for this earlier snapshot. It sorts nearby slots back into encounter order, then reads the actual positions at the time of the look. The scan runs on the main thread in the order guests think.
- Show rules, newborn interest and model height still have one source. Each share of the queue prepares these values on first use so guests see changes between frames. A changed holding-pen flag also invalidates the snapshot within a share. GDScript retains species histories, text, one-off memories and taste-dependent decisions. Shopping and the complete happiness breakdown were optional and are outside this port.

## Tests

Passed `zig fmt --check native/src/{animals,animal_kernel,guests,guest_kernel}.zig`, `native/build.sh`, a clean headless import and `FAST=1 NO_BUILD=1 tools/test/run_all.sh -j 1 -k '^(guesttest|tastetest|sighttest|showtest|crowdtest|animaltest|exhibittest) '`. The updated `guesttest` checked 19 sight lines and 55 memories plus the watch totals and recent cells. It changes pen visibility mid-share, then state, comfort and height before the next share of the same tick.

The independent review found no lifecycle, save or ordering defects.

The [integration runs](../perf/parallel-review.md#integration-runs-on-december-16) at `17b0836f` passed 18/18 quick, 14/14 focused, 16/16 release regression checks and 128/128 checked.

## Left

Measure the Medium showcase on a target GPU. The [guest profile](../perf/guests.md#guest-views-and-placement-december-16) explains what to check if display refresh still dominates.
