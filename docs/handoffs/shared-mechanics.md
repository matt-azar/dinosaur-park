# Handoff: merging duplicate mechanics (stage 2, animals and the owner)

Matt's rule (2026-12-13): one implementation per feature across modes, mechanics code shared wherever possible without losing behavior. The audit and the record of every merge are in `docs/shared-mechanics.md`; read it first. Thread "Merge duplicate mechanics across modes" did the audit and the first three merges, then handed off here because the rest is a separate stage (animal and owner mechanics on the tick, some of which shift reserve balance).

## Done (on dev)
- 4ca94bf: the audit (`docs/shared-mechanics.md`) and the rule in CLAUDE.md.
- cb5c3c8, item 1: `HitMarker` (`scripts/ui/hit_marker.gd`), one hit marker and bite arc for the rifle, the helicopter's gun, the park Hud and SurvivalHud.
- dbd50a8, item 2: `UiKit.modal` (one dialog: park and reserve welcomes, mission and exercise briefings and results) and `Game.hold(who)` / `release(who)` (one pause, the Esc menu too); `UiKit.modal_open()` frees the pointer and takes the keys in walk mode. Fixed three pause/click bugs.
- 9b5251c, item 3: `Cleaner extends StaffWalker`. StaffWalker hooks: `_lost_way`, `_busy_in_place`, `_body_yaw(step)`.

## Next, in this order
1. Item 4, carcasses (a real bug: a hunter eating a dinosaur carcass counts units and hunger fractions, not kg). One kg-based carcass helper on `Livestock.meat_on/take_meat`, one rot and vulture step, one finder. It shifts reserve balance on purpose: run `python3 tools/test/reserve_runs.py --days 40 --seeds 1-4` before and after and write both tables into the item's line (the 2026-12-13 baseline figures are in `docs/perf/animals.md`).
2. Item 5, prey choice and the feeding ladder (park `_find_prey`/`_go_eat`, reserve `Wildlife.prey_for`/`_wild_eat`, the drifted `WaterHabitat._ambush_prey`). Every per-mode figure stays a parameter. Ask `Animals.K` for who is near (the perf rule). Seeded runs may shift through tie order only: say so with numbers.
3. Items 6 to 9 (weapon hit test, the owner caught/needs/sleep, darting, run-seeded generators), then the rest of the list.

## Rules kept
- A merge keeps each mode's behavior; differences become parameters. Anything that would make modes act alike is a gameplay choice for Matt (list at the end of `docs/shared-mechanics.md`): put them to him on one decision card when the merges reach them, recommend, and keep working meanwhile.
- Wait for other threads' areas (see "Waiting for other work to land"). The breeding and lifespans thread landed c1f434a; check `list_threads` before touching `Wildlife._breed` and its neighbors.
- One merge a commit, pushed to dev, its line in `docs/shared-mechanics.md` marked Merged with the proof.

## How to prove a merge
- Baseline first, from a clean tree: `git stash`, run the checks, `git stash pop`. Do not edit scripts while a baseline runs (Godot compiles scripts when they are first used).
- Checks that print one checksum line (`grep ^TICKS`), compared before and after:
  - `godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --ticks=8000`
  - `... -- --scratch --speed=4 --ticks=8000`
  - `... -- --resttest --speed=4 --ticks=6000 --unlocked` (hashes every vehicle, walker, cleaner, crew)
  - animals: `... -- --reserve --stock --speed=4 --ticks=2000 --unlocked --rowsum` (every animal row)
- Then the area's tests (`tools/test/run_all.sh -k ...`), the quick tier (`-q`), and the whole suite before the push that ends the stage.
