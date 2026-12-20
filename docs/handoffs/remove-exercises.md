# Remove the exercises game mode

Status: done

Matt, 2026-12-20: "Remove the exercises game mode from the game completely. Take all references to it off of all relevant menus. If we ever decide to implement it again, we'll pull a snapshot of version 0.3.1." The 0.3.1 reference (`shipping/godot`, tag `v0.3.1`) keeps them. The deliberate change is recorded in [engine changes](../engine-changes.md).

No board record: every path this needed (`src/game/`, `src/ui/`, `src/tests/`, `src/view.zig`, `src/world/`) sits under item-142's claim, and `work.py` refuses an overlapping one. Matt asked for this directly, so it landed under rule 13 with this note.

## Done

- The six exercise ids (`turnaround`, `breakout`, `transit`, `storm_season`, `five_star`, `apex`) and their definitions are gone from `src/game/missions/scenarios/list.zig`. `Definition` keeps only what missions use. `Id.mission()` is gone; `State.mission()` now means "a mission is loaded".
- Deleted: `missions/exercise.zig`, `missions/exercise_layout.zig`, `scenarios/criteria.zig` (its JSON readers live on in `scenarios/read.zig`), `scenarios/plan.zig`, `ui/management/scenario_goals.zig`.
- `scenario.zig`: no rider, hold or loose counters, no authored storms (`forecast` is plain weather), no fixed budget (`FixedExerciseBudget`), no `startLayout`. Reasons `debt`, `deaths`, `escape`, `loose` removed.
- `custom.zig`: rules are only `deadline`, `survive`, `radius`, `pickup`; the `lesson` field is gone. `settings.zig`: `Extras` keeps `cells`, `seed`, `options`, `herd`.
- Modes: `progress.Mode.exercise`, `catalog.Mode.exercise` (bit value 2; `data/source.json` rule modes lost that bit, `game.json` regenerated; `data/research.zig` still accepts the bit because catalogs embedded in older saves and checkpoints carry it, and nothing reads it) and the island `.exercise` mode are gone. Research `Grants`, `initWithGrants` and the sponsored embryo study are gone; `Record.sponsored` stays as a field that must be null because every park save writes it.
- Menus: the title row, the title menu tab, the in-park Esc "Restart exercise" button, the Exercises page, the park objective strip and its Objective/Resume/Keep managing buttons. Loans in a mission say "Loans are unavailable in missions."
- Achievements: "Passed with Honors" is gone. Loading a profile skips the old `exercise` key and keeps the rest.
- Developer tab: only Island, Mission and Herd sections. Old mission design files still read (an empty `lesson` and zero exercise rules are dropped on read); their saved `.island` checkpoints do not, because the scenario state layout changed.
- Stored grounds used only by exercises deleted from `data/islands/` (3/128, 5/128, 7/192, 9/192, 21/192, 7/256).
- Tests: exercise tests removed, mixed ones cut down to missions. `tests/fixtures/paritydiff/mechanics.tsv` marks the nine `exercises.*` rows as removed. `title.exercises` left the uidiff views, and the title views' shifted rows (one row fewer than 0.3.1) are in `tests/fixtures/uidiff/accepted.tsv` citing the engine-changes entry.

## Left

- item-142's comparison records still describe exercise journeys: `tests/fixtures/comparison/win-retry.psv` (and a few rows in `research-story.psv`, `save-return.psv`, `construct.psv`, `herd.psv`), `tools/comparison/win_retry*.{py,gd}`, `docs/handoffs/comparison/win-retry.md`. Their owner should drop those cases.
- `open-operate weather resumes showers storms and severe damage` was removed: it forced a storm through an exercise's authored storm. Park storms are unchanged, but that replay coverage needs a new harness on natural weather.
- Asking Dave in a running mission is refused (`MissionRestricted`), so the old check that he named an exercise objective was dropped from `adviser_test.zig`.
- Dave's training phrases in `tools/dave/questions.py` still contain "exercise" (they map to the goals and menu answers, none of which mention exercises). Changing them needs a retrain (`docs/dave.md`).
- Historical handoffs and measurements under `docs/handoffs/` and `docs/engine-mechanics.md` are left as written.

## Tests

`zig build test` (1284 of 1284 on 2026-12-20, the interface diff included) and `tests/run_all.sh -q` (ENGINE PASS). The title view now has one row fewer than 0.3.1, accepted in `tests/fixtures/uidiff/accepted.tsv`.
