# Standalone performance measurements

## Live populations

The [fixture writer](../../engine/benchmark_fixture.zig) creates two ordinary, reloadable checkpoints. Run from the project root. Choose a new destination for each save.

```sh
work=$(mktemp -d)
zig build-exe -O ReleaseSafe --cache-dir "$work/cache" --dep park \
    -Mroot=engine/benchmark_fixture.zig -Mpark=native/src/standalone.zig \
    -femit-bin="$work/create"
"$work/create" park "$work/park.save"
"$work/create" reserve "$work/reserve.save"
engine/run.sh verify "$work/park.save"
engine/run.sh verify "$work/reserve.save"
engine/run.sh visitors "$work/park.save"
engine/run.sh reserve "$work/reserve.save"
```

Both islands use seed 12345 and a side length of 192 cells. Keep the same saves when comparing builds.

- **Park.** An authored sandbox layout supplies two entrances, a service plaza, 25 planted enclosures and 174 adult dinosaurs from all 12 species. Normal construction finishes the buildings and opens the park. The standard admission logic brings in whole paying parties at the default prices. The writer stops at the first tick with at least 1,000 guests. No one is inserted into a guest slot, kept from leaving or given an artificial route.
- **Reserve.** The standard full stocking option starts with 1,104 dinosaurs and 396 livestock. The census counts living animals, excluding eggs and carcasses. The same 1,500 were alive after 960 ticks in the first headless trial. It recorded 84,303 animal decisions and 14,676 routes.

On December 17 the park reached exactly 1,000 guests at tick 4,185. The 408 parties paid $248,625 in admissions, made 444 purchases, received 705 services and viewed exhibits 1,916 times. Both fixtures reproduced byte for byte and passed a save and reload check. Ticket sales and service volumes help distinguish a live park from a crowd posing for the camera.
