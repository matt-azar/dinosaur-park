# What else can be more realistic in reserves

Status: open

Matt (2026-12-23): "Is there anything else we can make more realistic". Five ideas were offered, and he answered: "Do all 5. Find a smart way to implement 5 to make it cost as little framerate as possible". His standing rules apply: no caps, no births tied to a count, no hidden protection for rare species, no superficial fixes (2026-12-22). Later the same day: "Don't worry about tuning things to meet artificial metrics like ensuring species survive. We can't keep doing that for every single change." So choose realistic figures and check that the feature works. The population risks below are things to know about, not targets to tune for. He also said goats and pigs won't be a major part of reserve mode in 1.0, so they need no special care.

This is a survey. Nothing here is built. "Now" was read in the code at 995120f1, not tested in a run. "Suggested" is a starting point, not a decision by Matt.

| | Topic | When |
| --- | --- | --- |
| 1 | Wounds that last | Now, thread "Make animal wounds last" |
| 2 | Hunger that shows and builds up | After item-252 (grass and appetites) |
| 3 | Herds that follow the seasons | Built, item-265, [handoff](seasonal-herds.md) |
| 4 | A nesting season | Built, item-261, [handoff](nesting-season.md) |
| 5 | Forests that spread and shrink | Now, thread "Make forests spread and shrink" |

**Overlap.** Item-252 claims `src/kernels/animals.zig`, `src/game/wildlife/wild_plants.zig`, `src/game/simulation/population.zig` and `docs/concepts/animals.md`. Topics 1 and 5 both need some of them. Check `work.py active` and follow rule 13 in [assignments](assignments.md).

## 1. Wounds that last

**Now**

- A dinosaur regains full health in 240 s when hunger and thirst are under 0.7 and it is not sick. The rate is in two places: `kernels/animals.zig` (the needs step, `dt / 240.0`) for the AI and `needs` in `dinosaurs/animal_control.zig` for the played animal. A reserve day is 720 s. Goats and pigs take one day (`Stock_HEAL_DAYS` in `simulation/population.zig`).
- Limps exist: `Dino.lame` slows the animal (`Dinosaur_LAME_SLOW` 0.6), heals by 0.5 a day (`Dinosaur_LAME_HEAL`) and is drawn (`limp` in `presentation/animation/dino_rig.zig`). Only `react` in `wildlife/wild_impact.zig` sets it, for a gunshot to a limb.
- Natural blows go through `injure`, `bite` and `recoil` in `dinosaurs/dino_damage.zig`. They cost health, a flinch and a short stagger. Goats and pigs lose health in `dinosaurs/hunting.zig`.
- Low health already slows an animal (`vigorBy`, down to 0.55 below 60% health), leaves a blood trail (`animal_tracks.wound`) and draws trailing hunters (`stalking.bleeding`, below 75%).

**Suggested:** let hard natural blows add to `lame`, and heal over days. Share one healing rule between the AI and the played animal.

**Watch**

- One `health` figure also carries hunger, thirst and illness. If it all heals slowly, an animal that nearly starved stays weak for days too. Decide whether that is wanted or wounds need their own figure, which would need an optional save section.
- Many rules read health: laying needs 0.5 (`breeding.lay`), defense 0.4 (`herd.zig`, `strike.zig`), stalking 0.5 (`stalking.zig`), rival fights over 0.6 (`rivalry.zig`). Slow healing keeps animals under these limits much longer.
- The rate applies in parks, where animals also get hurt, and in missions. Decide per mode with a parameter, not a second rule.
- A bitten prey that escapes is easier to catch again, and a gored hunter starves more easily. Expect both to move the balance.

## 2. Hunger that shows and builds up

**Now**

- `breeding.lay` is a switch: a herbivore lays below 0.7 hunger, a carnivore below 0.65 (under 1 t) or 0.85. Clutch size is a plain draw from `Profile.brood`, whatever her condition.
- Hunger is the only record of feeding, so one good meal wipes out a bad week. Starvation harms health only at hunger 1.
- `contagion.zig` ignores hunger: `catching`, `fatal` and `outbreak` are the same for a fat and a starving animal.
- Drawn size comes from growth and `Growth.build` in `dinosaurs/dinos.zig`. `build` is an inherited trait that also sets health and food, so don't reuse it for thinness.

**Suggested:** one slow body condition figure per animal, moved over days by how full it is. It feeds clutch size, the rest between clutches, illness and a leaner drawn body. Not a count of animals, so it fits Matt's rule.

**Watch:** a trial where hungry mothers laid later and fewer, together with 1.5 territories and without the meat check and livestock pace, had 24 herbivores on day 59 against 51 for the territory trial that kept those two ([table](reserve-breeding.md#population-pressure-earlier-trials)). Several things changed at once, so it does not show what hunger did alone. It also predates items 249 and 252.

## 3. Herds that follow the seasons

**Now**

- `territory.refresh` moves a herd's shared ground every 90 to 150 s, by up to 12 cells, or 30 where the grass is bare or the ground suits it badly. `choose` scores 8 random spots by spacing, `niche.suit`, grass and fresh water within 38 cells (`watered`). It never looks at the season or farther away.
- Lakes fall by up to 1.5 m in the dry season and small ponds dry up ([lake-levels.md](lake-levels.md)). `watered` reads the current shore, so a herd leaves a dry pond only if one of the 8 spots nearby happens to have water.
- A herd with a clutch stays at it until the eggs hatch, 2 to 3 days.
- Hunters keep to their ground and go after prey they smell within 150 m, or when hunger is over 0.8.

**Suggested:** when water or grass near its ground is failing, a herd picks a far destination by the same score, prefers lakes deep enough to last, and walks there together. It returns when the rain does. Let the state of the land drive it, not the date.

**Watch:** thirst deaths rose from 544 to 691 when lakes began to move. Crowded banks already kill some Brachiosaurus ([animals](../concepts/animals.md#left-to-do)), and crowding spreads illness. Long walks need routes across the whole island, so keep to one search per herd within the shared route budget.

## 4. A nesting season

Built as item-261, see [the handoff](nesting-season.md). Before that:

**Now:** `breeding.lay` counts `breed_days` up to `Profile.every` (8 to 18 days) and never reads the season. `stock_birth.zig` doesn't either. A year is 24 days, 12 wet then 12 dry. Growth of grass is `weather.growthRate`, 1.6 to 0.4 of the average.

**Suggested:** try topic 2 first. Females in good condition after the rains may already produce a season without a rule. If not, make them readier to lay as the rains begin, as a slope and never a hard window.

**Watch:** Brachiosaurus lays every 18 days, so a strict season could cost it a year. That is realistic for a slow breeder, so mention it to Matt rather than tune it away.

## 5. Forests that spread and shrink

**Now**

- `wild_plants.zig` keeps a row only for trees that were eaten from. Leaves return in 8 growing days. A tree kept under 40% leaves builds up `strain` and becomes a snag.
- `wild_trees.zig` clears a snag after 4 growing days and replants the same cell after 12, if it is open and its grass is at least 0.6. A tree never appears anywhere else, so the forest can't spread.
- Each fall or return goes through `Draft.publish` in `src/world/edit.zig`. It bakes the changed map, rebuilds the scenery rows and advances every map revision. `wild_trees.advance` runs once a second and puts all that are due into one draft.
- Trees matter to more than looks: `niche.suit`, `Pasture.undergrowth`, refuges, `animals.footing`, sight and routes all read them.

**Cost**

- No figure exists for one tree change on a GPU. The nearest is a lake step on `dellpc`, High, Huge: 47 to 50 ms in the simulation and 100 to 117 ms in the scene ([audit](audit-stalls.md#on-dellpc)). That changes far more cells, so measure a tree change first.
- Two separate costs: the hitch when trees change, and the steady cost of more trees on screen.

**Suggested**

- Keep seeds and seedlings as light rows without a map change. Publish only when one becomes a real tree, in small batches many seconds apart. `Blocks` in the audit already limits what is rebuilt, and lake steps already hand chunks to Godot gradually.
- Let grazing hold the forest back: a seedling survives only where the grass is left alone. Then the number of trees can settle near where it began, and the steady cost with it. Nothing guarantees it, so count the trees over one long run, for the frame rate's sake.
- Draw growing trees with the existing models at a smaller size (`width`, `height` and `depth` of `Row` in `src/presentation/scenery.zig`), so no new draws are added. Far trees use one data row per height, so avoid many odd heights.
- Seeds must follow from the island's seed and the clock, as in the other systems, or be saved.

## Smaller finds

- Rain changes neither sound nor scent. `senses.exposure` takes only the wind.
- The player on foot in a reserve, including being stalked, is a stage of the realism plan Matt approved on 2026-12-21 and is still to do.

## How to check

- Focused tests, `tests/changed.py`, and the determinism check for simulation changes (one thread, four threads, a restart halfway). `tests/run_all.sh -q` once at the end.
- One ordinary reserve run to see that the feature happens and nothing makes no sense. No long balance runs or retuning for each change (Matt, 2026-12-23).
- Frame time on `dellpc` for topic 5.
- Matt wants to see changes: `tools/film.sh`.

## Left

1. Topics 1 and 5, in their own threads.
2. Topics 2, 3 and 4, once item-252 is done. Start with 2, because 4 may follow from it.
3. Fold this note into [animals](../concepts/animals.md) when all five are done.
