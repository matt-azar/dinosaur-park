# Name, feeders, and a or an

Status: done (landed in fcafe6e; Left is notes)

Grok Build@dellpc. The food stand's displayed name, herbivores eating from feeders before the land, and one helper for a or an.

## Done

- Display name of the `"juniper"` food theme is Brassclaw Grill in `VenueDesign.THEMES`, `README.md`, `tools/environment/README.md`, and the one stand name in `docs/art-direction.md`. The theme key stays `"juniper"`. Menu stays CHARCOAL GRILL, special stays Smoked brisket, colors and the claw icon stay. `interior.gd` was not edited.
- `Dinosaur._land_eat` tries a Herbivore Feeder first when the exhibit's feeders cover part of what its living herbivores eat, then the old land path, which still tries the feeder once at the end. Coverage 0 draws no extra number. One rule for every mode. No `Game.RULES` line. Goats and pigs are untouched. `Herd.sim_tick` and `dino_due` were not edited.
- `scripts/util/article.gd` (`Article.choose`) picks a or an by the first sound. Player text that puts an article before a species or building name uses it: `research.gd`, `paleontologist.gd`, `wildlife.gd`, `dave.gd`, `exercises.gd`, the pack-hunting sentence in `dinosaur.gd`, a loose-animal headline in `marketing.gd`, and the hatch lines in `achievements.gd`. `Advisor.an` had no callers left, so it was removed. A hatch notice that read "A Edmontosaurus" now reads "An Edmontosaurus". `--articletest` is on the quick tier.
- The reserve note's "Herbivores eat the land in every park" bullet states Matt's 2026-12-15 words, the 400 kg and 0.15 figures, and keeps that bullet's tree, leaf, season, and bite mechanics. No other bullet was edited.

## Measured

Same commands before and after, under `flock` on `~/.cache/dinopark-agents/godot.lock`, `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok-30-feed`. `--forest` prints only from a day report, so the grass pair also passed `--simtest=1` and `--ticks=3600` (half a day). `TICKS` `grass=` is the grounds crew's lawn total (`_staff_checksum`), not the pasture. Pasture is `FOREST` `grazed=` (`Livestock.bare_patches(0.25)`). Trees in use are `FOREST` `browsed=`.

Reserve `--stock --ticks=600 --deterministic`, before and after, the same line:

TICKS 600 reserve males=35 herds=15/606 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=2681281052 staff=0,0,0,0,0,0,0,0,0,0 grass=792.35 gardens=0 manager=/0 money=250000 day=1 buildings=13 dinos=94 fences=0 paths=0 tracks=0 trees=2669 pos=30273.3 needs=886.48 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36

Reserve `--stock --simtest=1 --forest --ticks=3600 --deterministic`, before and after, the same lines:

FOREST 0 died=0 standing=2637 browsed=15 thin=0 strained=0 snags=0 grazed=6

TICKS 3600 reserve males=35 herds=17/618 nests=0 eggs=0 days=0 browsed=11 dead=0 died=0 habits=3052544377 staff=0,0,0,0,0,0,0,0,0,0 grass=1316.76 gardens=0 manager=/0 money=250000 day=1 buildings=13 dinos=94 fences=0 paths=0 tracks=0 trees=2669 pos=29206.9 needs=943.99 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=34

Showcase `--ticks=600 --deterministic`. Before:

TICKS 600 browsed=14 dead=0 died=0 habits=220606782 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 money=960667 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10549.5 needs=410.25 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=27

After (the extra feeder draw moves the run):

TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 money=960640 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=27

Showcase `--simtest=1 --forest --ticks=3600 --deterministic`. Before:

FOREST 13 died=0 standing=2749 browsed=14 thin=0 strained=0 snags=0 grazed=23

FOREST 13 died=0 standing=2749 browsed=21 thin=0 strained=0 snags=0 grazed=26

TICKS 3600 browsed=19 dead=0 died=0 habits=1198471776 staff=4,2,1,2,10,10,2,6,1,1 grass=2178.67 gardens=19 manager=Dave/0 money=981728 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10512.7 needs=420.82 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=24

After:

FOREST 13 died=0 standing=2749 browsed=15 thin=0 strained=0 snags=0 grazed=21

FOREST 13 died=0 standing=2749 browsed=14 thin=0 strained=0 snags=0 grazed=21

TICKS 3600 browsed=13 dead=0 died=0 habits=1886465621 staff=4,2,1,2,10,10,2,6,1,1 grass=2178.67 gardens=19 manager=Dave/0 money=982608 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10501.9 needs=422.42 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=24

Bare patches under a quarter fell from 26 to 21, and trees in the browse set from 21 to 14, over that half day. The lawn total did not move. The showcase places four Herbivore Feeders (1,600 kg a day). A grown Brachiosaurus eats 500 kg a day, so those four do not cover every exhibit, and half a day is a short window. No shipped debug flag was added.

## Choices made

- Brassclaw Grill is the name this task decided. It is not a real brand. Cinder Grill and Landing Grill are, so those were not used. Saves keep `food_theme` `"juniper"`, so the key was not renamed.
- Each Herbivore Feeder that opens into an exhibit counts as 400 kg of plants a day. They store none. Coverage is that total over the sum of `food_per_day()` of living herbivores in the exhibit (not dead, not carnivores, not loose, not carried), clamped from 0 to 1. No feeders, or no herbivores, is 0. `LAND_SHARE` is 0.15. The chance of trying the feeder first is coverage times 0.85. Both figures are ours, dated 2026-12-15, and not confirmed by Matt.
- Herbivore feeders have no player switch. The Switch control is the Livestock Feeder's. Every herbivore feeder that opens into the region counts, found the same way as `_go_feeder` and `Livestock.feeders_in` (`kind` feeder, `diet` herbivore, a dino access cell in the region). `feeder_on` is not read. `_go_feeder` does not read it either.
- The roll uses `Animals.rng`. Coverage 0 returns before that call, and before any dinosaur scan, so a reserve with no feeders keeps its old draws.
- A feeder-first try that cannot be reached falls through into the old land path. That path still ends in `_go_feeder`, so a failed roll cannot starve the animal.
- `Article.choose` is letter rules, not a word list. `uni`, `use`, and `eu` are "yoo" (a), and those are tested before `un`. `un` is "uhn" (an). `u` plus a consonant is "yoo" (a), so Utahraptor is "a". A vowel letter otherwise is "an". No silent-h rule.
- `scenerytest` puts the feeder on open public ground, so the Triceratops is loose and coverage stays 0. It still grazes first and uses the feeder only after the grass is down. That check was left as it was.

## Tests

- Parent, on `dev` after the edits: `godot --headless --path . --import` exit 0. `tools/test/run_all.sh -q -j 2` 18 of 18, including `articletest` (5 s). `scenerytest` passed (8 s). The worktree run below is the earlier pass.
- `godot --headless --path . --import` after the edits: exit 0, no SCRIPT ERROR, Parse Error, or failed script load.
- The four tick runs above, all exit 0, no script errors.
- `tools/test/run_all.sh -q -j 2`: 17 of 17 passed in 3 min 13 s (simtest, nativetest, tickrates, exercisetest, savetest, stagedsave, movetest4, guesttest, reservetest, missiontest, interiortest, menutest, ticktest, migratetest, starttest, refuse, titletest).
- `scripts/article_test.gd` builds nothing and has no `class_name`. `--articletest` runs it from `main.gd` before the park is built and is on the quick tier (`articletest` in `tools/test/run_all.sh`). It checks Edmontosaurus (An), Tyrannosaurus (A), Welcome Center (A), Old Laboratory (An), Utahraptor (A), Allosaurus, Ankylosaurus, and Egg Sculpture, plus lowercase an/a.

## Left

- Spoken lines: `assets/speech` and `tools/speech` have no Juniper, and `docs/sound.md` does not name the stand. No clips were generated.
- Handoff history still says Juniper. Left on purpose: `docs/handoffs/assignments.md` (this task's text) and `docs/handoffs/living-paleoart.md` ("one Medium Juniper food stand entry at 19 ms").
- `scripts/ui/hud.gd` has no article before a species or building name of this kind. Storm lines in `events.gd` are weather, not species, and were left alone.
