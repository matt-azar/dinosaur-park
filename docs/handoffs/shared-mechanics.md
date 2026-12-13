# Handoff: merging duplicate mechanics (stage 3, the owner, generators, livestock breeding)

Matt's rule (2026-12-13): one implementation per feature across modes, mechanics code shared wherever possible without losing behavior. The audit and the record of every merge are in `docs/shared-mechanics.md`; read it first. Stage 1 (thread "Merge duplicate mechanics across modes") did the audit and items 1-3. Stage 2 (thread "Merge animal and owner mechanics") did items 4, 5, 6 and 8 and handed off here.

## Done (on dev)
- Stage 1: 4ca94bf the audit, cb5c3c8 item 1 `HitMarker`, dbd50a8 item 2 `UiKit.modal` and `Game.hold`, 9b5251c item 3 `Cleaner extends StaffWalker`.
- 0dd3813, item 4: `Carcass` (`scripts/entities/carcass.gd`): one carcass in kilograms (`Dinosaur.meat`, `Carcass.MEAT_SHARE`), `take`, `rot`, vultures, one finder `Carcass.nearest` over `Livestock.carcasses` and `bodies`, one eating step `Dinosaur._eat_meat`. Fixed the raptor stripping ~430 kg off an Edmontosaurus. It shifts reserve balance on purpose: the before/after 40-day table is under the list in `docs/shared-mechanics.md`.
- 2e5fab9, item 5: `Predation` (`scripts/entities/predation.gd`: `might`, `takes`, `partner`, `pick`, `easy`, `quarry_cell`, `ambush`, `near` on the spatial index) and one hunter's ladder `Dinosaur._hunter_eat`. Seeded runs identical.
- ac240c0, item 6: `Strike` (`scripts/entities/strike.gd`): `Strike.ray(from, dir, reach, kinds, spread, past)` and `Strike.ground` for the rifle, spear/axe and the helicopter's gun.
- 9b51b3f, item 8: one `Dinosaur.dart(sleep, dose, onset, from)` for the rifle and the crews (`tranquilize` is gone; the rifle's figures are `Rifle.DART_*`).

## Next, in this order
1. Item 9, run-seeded generators: `Sim.rng(name)` from the run seed (`main._run_seed`, which keeps `--rng=N`), `Sim.island_rng(name)` from the island seed. Replace `hash("<name> %d" % seed)` in six files, `Animals.run_seed`, the fixed seeds that ignore `--rng` (Security, Shifts, Rifle), Plot's unseeded `randomize()` and Ailments' global `randf()`. This shifts the Plot, Security and Shifts sequences: say so with the checksum lines before and after, and rerun `--reservetest` and `--behaviortest` (they seed their own stages, so they should not move). Leave drawing-only generators (effects, audio, tex, dino_model poses) alone.
2. Livestock breeding into the shared breeding code (the coordinator's addition, 2026-12-13): dinosaurs in parks and reserves share `Wildlife._breed`; goats and pigs still breed through `Stock.breed_t` / `Stock.breed_pace` / `Livestock.birth` (litters 1-3 and 2-5, Matt 2026-12-10). One breeding step with the litter, pace and room as each kind's parameters. The livestock ceiling in reserves (`docs/perf/animals.md`, dev 8863de3) must stay. Prove it on `--reserve --stock` 20,000 ticks with `--rowsum` (litters are drawn there) and the livestock and breed tests.
3. Item 7, the owner caught, his needs and sleep: one caught path for `Player.take_damage` (Survival.die, Missions.failed, `_mauled` as the mode's outcome), one needs model (park literals in Player against Survival.tick), one service effect for Player (four copies) and `Visitor._apply_service`, one sleep with one `_speed_before` that guards a paused game (use `Game.hold`), `_recovery_building` onto `Medical.nearest_clinic`. Keep: no hunger or injuries in parks (Matt, 2026-12-12), each mode's outcome (mission failed, reserve respawn, park clinic and fee).
4. Then items 10-21 in the list's order. Item 22 (bus trips) was merged by the bus thread.
5. At the end of the series, put the gameplay choices (end of `docs/shared-mechanics.md`, now including "a park's ambush from the water uses the chase's limit") to Matt on ONE decision card, recommend, keep working meanwhile.

## Rules kept
- A merge keeps each mode's behavior; differences become parameters. Anything that would make modes act alike is a gameplay choice for Matt.
- Other threads' areas: the seasons, overgrazing and breeding threads were done by 16:35 UTC on 2026-12-13, so `events.gd` goals and clock text, regrowth and breeding are open now (check `list_threads` first). The bus thread ("Make buses spread guests") was still working in `bus_lines.gd`, `staff.gd`, `visitor.gd` and `vehicle.gd`.
- One merge a commit, pushed to dev, its line in `docs/shared-mechanics.md` marked Merged with the proof. Fix doc mentions of the names you remove (`grep -rn` the old names in `docs/`).
- Tests (Matt, 2026-12-13): the quick tier (`tools/test/run_all.sh -q`) plus the area's tests (`-k`) and the checksum comparisons after each merge; the whole suite only once, before the push that ends the stage.

## How to prove a merge
- Baseline from a copy of the pushed tree: `cp -a . /tmp/base && cd /tmp/base && git checkout -- . && godot --headless --path . --import` (the import matters: a copy made before importing new classes fails to parse them). Run baselines from the copy so you can keep editing.
- Checks that print one checksum line (`grep ^TICKS`), compared before and after, each run with its own `XDG_DATA_HOME`/`XDG_CONFIG_HOME`/`XDG_CACHE_HOME` temp folders:
  - `godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --ticks=8000`
  - `... -- --scratch --speed=4 --ticks=8000`
  - `... -- --resttest --speed=4 --ticks=6000 --unlocked` (hashes every vehicle, walker, cleaner, crew)
  - `... -- --reserve --stock --speed=4 --ticks=2000 --unlocked --rowsum` (every animal row)
  - longer, where hunts, carcasses or litters matter: `--reserve --stock --speed=4 --ticks=20000 --unlocked --rowsum` and `--demo --speed=4 --ticks=30000 --rowsum`.
- To prove a fix: first merge with the old rule emulated (identical checksums), then switch to the fix.
- Reserve balance: `python3 tools/test/reserve_runs.py --days 40 --seeds 1-4 --out DIR` (about 45 minutes on 4 cores; run before and after from two copies).
