# Animal and crowd behaviors against 0.3.1

Status: open (paused at Matt's request, 2026-12-18 23:34 UTC, to save tokens)

Matt (2026-12-18 23:10 UTC): a comprehensive check for regressed animal and crowd behaviors, "mostly invisible". He expects many regressions and some improvements from 0.3.1 (0ac406c5) to 0.4.0. The ask: list every animal and crowd behavior 0.3.1 has from its code and docs (not from the parity ledger), stage each as a scripted scenario in both games and measure it with numbers, run seeded multi-day runs for population and economy, mark each result regressed, improved, changed or missing, send Matt ONE ranked list (regressions, improvements worth keeping, debatable cases), fix clear regressions in batches after he sees it, and make the comparison a test.

## Done

Read-only so far. No game code changed, no runner built.

- [behavior-diff/catalog-animals.md](behavior-diff/catalog-animals.md): 142 animal behaviors read from 0.3.1's `scripts/` and `native/src/`, in 16 areas (needs, eating and vegetation, water, fish, hunting, defense, routine, breeding, reserve herds, fences and staff, flight, livestock, carcasses, owner as prey, Moby, missions). Each entry has its trigger, the constants with file:line, modes, a proposed scenario with 1 to 4 numeric metrics, and how to stage it in 0.3.1. The end lists multi-day outcome metrics and the flags that print them.
- [behavior-diff/catalog-crowd.md](behavior-diff/catalog-crowd.md): 138 guest, staff and vehicle behaviors in the same format (arrivals, parties, needs, services, destinations, prices, viewing, shows, rides, buses, crowd drawing, weather, panic, litter, emergencies, leaving, rating, vehicles and people, staff, marketing).
- [behavior-diff/zig-staging.md](behavior-diff/zig-staging.md): how to stage the same scenarios in the Zig game headlessly: creating a park, reserve or flat map, editing the world, spawning every kind, reading state and events each tick, determinism, build times. Its recipes were compiled and run as scratch probes.

## Use the shared harness, not a second runner

The thread "Map a full 0.3.1 parity check for every area" designed one harness for every area: [parity-program.md](parity-program.md), "The shared harness: `tools/paritydiff/`" (start states converted from 0.3.1 saves, one JSON scenario file read by both games, one TSV record format, A/A calibration on 0.3.1 against itself, `compare.py`, `zig build test-paritydiff`). Build the animal and crowd scenarios as pieces of it. Its inventory `tests/fixtures/paritydiff/mechanics.tsv` has rows for these areas: reconcile them with the two catalogs above (the catalogs carry the constants, metrics and staging notes the rows lack) and correct the rows first.

## Measured with the shared harness (2026-12-19, item-155)

- **Reserve census, seeds 987, 718 and 12345, 24 days, both versions** (0.3.1 `0ac406c5`, Zig 0.5.0-dev+g1b62ed01; full tables in [paritydiff-g6.md](paritydiff-g6.md) section 1): hunting collapse confirmed. 0.3.1 kills 6 to 32 animals on every day from Day 16 to 24 in all three seeds; all six Zig runs (`reserve.save` and a fresh `park new 7 --mode reserve`) have 1 to 7 zero-kill days in that window and average 0.1 to 2.3 kills a day over Days 18–24 against 0.3.1's 17 to 22. Day 24: 0.3.1 herbivores 193–533, carnivores 115–140, livestock 4–59; Zig herbivores 277–449 (inside), carnivores 93–137 (5 of 6 below), livestock 43–89 (2 of 6 above). Leads for the fix are the carcass-first ranking and the missing fallthrough to live prey (paritydiff-g6.md, "Root-cause diagnosis").
- **`reserve_trace`** (one 480 s day from `reserve.save`, 8 seeds): 18/18 MATCH (`f9ddb2e5`). One day is too short to show the collapse, which starts around Day 16.
- **`showcase_trace`** (guests, 8 seeds, after a 0-noisy 16-seed A/A): 36 MATCH, 9 known regressions, all from guests and food and hotel income (concurrent guests −19%, food −21 to −26%, hotel p50 −83%); see [paritydiff-wave0.md](paritydiff-wave0.md).

## Left

1. Wait for (or take) the harness piece that builds `tools/paritydiff/` (parity-program.md, wave 0). Then write scenarios area by area from the catalogs, highest risk first: hunting and prey choice, fleeing and herd alarm, drinking and thirst, reserve census on seeds 987, 718, 12345 (measured 2026-12-19, above: hunting collapses in all six Zig runs), livestock herds and breeding, guest destinations and needs, queues, panic, rain, staff on paths and buses, the owner hunted.
2. Seeded multi-day runs: reserve census by species per day, births, deaths by cause, kills, carcasses; park guests per day, spend per guest, rating, litter, emergencies, money by category.
3. One ranked list for Matt, then fixes in batches grouped by owning `src/` folder, then the scenarios join `zig build test-paritydiff`.

## Gotchas found while reading

- 0.3.1 parks count no kills or deaths by cause (`wildlife.gd:1707` returns early outside a reserve) and nothing counts escapes: a park recorder has to poll `dead`, `cause_of_death` and `loose` itself. The reserve's `RESERVE` day line lumps goats and pigs into `stock=` and never prints carcasses.
- 0.3.1 quirks that will look like differences: vultures never touch a dinosaur carcass in a park (`lonely` is set only in a reserve); a `livestock.gd` comment says reserve vultures "take nothing" but the code removes 4 kg/s; a guest's `fear` only ever rises (`visitor.gd:1310`), so one fright costs Safety for the whole visit.
- 0.3.1 `--crowd=N` and `main.seed_guests` place parties with the global `randi()`, which `--rng` does not seed: spawn guests by hand (`CrowdTest._make`, `GuestTests._spawn_guest_at`) and pin `Visitor.rng.seed`.
- Lanes, rail watchers, queue lines, push-apart, poses and seats are drawing-only in 0.3.1: headless they need `_present(dt)` called by hand, as `crowd_test.gd` does. Guest thoughts run late with many guests unless the run uses `--ticks` or `--deterministic`.
- Chance-driven behaviors need many seeds (the catalog suggests 20 for rampages and similar).
- Zig: one step is one 15 Hz tick, a park day is 7,200 ticks, a reserve day 10,800. Weather cannot be forced (pick a storm tick with `weather.at`). Changing `park.world.get().seed` after init varies behavior without changing the island, but weather follows `s.input.seed`. Runs repeat exactly across runs, thread counts and build modes. ReleaseSafe probe build about 2 min 20 s cold, Debug about 4 s warm; one reserve day 0.64 s in ReleaseSafe.

## Setting up a cloud thread

`tools/setup.sh` on dev installs Zig 0.17.1 from `/mnt/project-files/tool-cache/`. For 0.3.1: `git worktree add <dir> 0ac406c5`, then that tree's own `tools/setup.sh` (Godot 4.7 from the same cache, import, native library). This thread made the worktree but did not run its setup.
