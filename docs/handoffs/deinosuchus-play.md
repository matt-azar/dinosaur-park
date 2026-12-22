# Deinosuchus played as a water ambusher

Status: open

Matt (2026-12-21): "I want it to take some skill for the player to survive as a dinosaur in reserve mode. Examples: walking around as a Thescelosaurus at night or alone without a herd should be scary; a deinosuchus should have to hide in water and ambush drinking dinosaurs or scavenge to survive; a deinonychus should have to learn to hunt with its pack; etc. The player should have to use each animal's strengths and weaknesses to survive."

Matt (2026-12-21): "Along the way, improve animations around the new behaviors, and look for any necessary model improvements."

Matt (2026-12-21): "Note: arbitrary past decisions, like making animals only hunt/drink when they're below 50% for hunger/thirst don't have to be kept. Just do whatever is best to meet my intent"

Plan for every species: <https://claude.ai/artifact/Qh2H7TacfqKjBakYsBw1Sq>. Matt picked **Deinosuchus first** on 2026-12-21. No other species changes until he has played this and given his verdict.

## Done

Everything under What to build, in `src/game/wildlife/lurker.zig` (first pushed in `3bc88239`). The AI's Deinosuchus and the played one use the same sinking, lunge, grip and drowning.

- **Sink.** C. Shift is left for the sprint (Matt, 2026-12-22). Sunk and slower than 2 m/s, it shows at 12% of a watcher's sight radius, afloat at 55%, on land at 100%. In shallows it lies on the bottom, so banks from about 1.6 m of water hide it. `Hunter.seen` of the shared senses takes the figure. In the water it has no footfalls and its scent shrinks with what shows of it.
- **Lunge.** Left click or G in the water, 18 m at most. A miss costs 5 s of breath.
- **Grip.** Prey up to 1.1 times its own mass is held, wounded to a quarter of its health at most, and dragged the way the player steers. It drowns in 3 s (a goat) to 9 s (its own mass), slower while dragged along. On land it fights back and tears loose. A second press lets go. A held animal is `Manual.held` on its own row, renewed every step, so it comes loose by itself if its hunter is shot, sold or put to sleep.
- **Fishing.** Eat in the water with no carcass in reach. Fish fill it to 40%.
- **Land.** In a reserve a played one runs at 62%, for 12 s (`rest.exert`), bites at a quarter strength and burns food up to six times as fast. In the water it burns twice what the AI's does.
- **Prey.** `herd.alert` and livestock run from a played one they notice, from the water too.
- **Drawing.** `src/presentation/animation/dino_grapple.zig`: hidden with only the eyes and snout out, lunge, clamped jaws, death roll when it holds still in deep enough water, the struggle of the held animal, a snap at fish, gulping. Bodies float. Jaw, neck and belly were checked on film at full gape, hidden and gripping. No model change was needed after item-218's new mouth.

## What to build

1. **Sink.** A held or toggled key (the owner's crouch binding fits) lowers a played Deinosuchus in deep enough water until only its eyes and nostrils show. Moving slowly keeps it hidden. Swimming fast or floating high shows it.
2. **Lunge.** The attack from the water carries it onto the bank, with the AI's reach and first strike.
3. **Grip and drag.** A lunge that lands holds prey of a fitting size. The player pulls it back into the water and it drowns. Prey too heavy breaks free. The AI's Deinosuchus gets the same grip, so there is one mechanic.
4. **Fishing.** Eat in deep water catches fish from the shared stocks when no carcass is in reach.
5. **Weak on land.** It is slow, tires fast (use the energy from item-215) and prey see it coming.
6. **Prey react.** Land prey flee a played Deinosuchus they notice. One it hides from does not.
7. **Animations and model.** Sinking, floating, lunge, grip and roll. Check the jaw, neck and belly at full gape and in the lowest pose first.

Keep it one implementation with the AI. Parks keep their gentler play. No on-screen "hunting you" notice (Matt, 2026-12-21).

## Where it plugs in (read at d9a94cb)

- `src/game/player/played_animal.zig` holds the player's role and actions. `src/game/dinosaurs/animal_control.zig` replaces the AI's decisions with input. `walk` sets the state to idle or 1, never swim or ambush. `feed` finds only carcasses for a carnivore, so played animals cannot fish.
- `src/game/wildlife/wild_water.zig` has the AI's lurking, `lunge`, `miss` and fishing. `hunting_select.ambush` picks the target within 18 m of the water. `fishery.zig` has the stocks.
- `herd.alert` counts a carnivore as a threat only in the hunt or patrol state, or while raiding a nest. That is why prey ignore a played one.
- `strike.vicinity` and `strike.aimed` set the reach and target of a played bite.
- Cells in open water have no land region (`regionOf` is negative), so target searches from the water need the bank's region.
- Keys: `src/presentation/mission.zig`. Poses: `src/presentation/animation/dino_rig.zig`.

## Work running beside this

| Item | What it owns |
| --- | --- |
| 215 | Energy, rest and B to sleep |
| 216 | Shared senses in `src/kernels/senses.zig` (`park.senses`), `herd.notice`, stalking. It has been asked to make a played animal a threat by how it moves and is seen, not by its state |
| 217 | Inspect on E and the target ring |
| 219 | Calls on F (drinking moves to T), `src/game/dinosaurs/calls.zig` |
| 220 | Habitats, `src/game/wildlife/niche.zig` |

A separate thread, "Fix distorted jaws when carnivores roar", owns existing jaw defects. Item 142 claims `src/game/` and `src/presentation/`: edit there under rule 13. If the senses are not on `dev` yet, agree with item 216 on one small rule for step 6 instead of writing a second sense.

## Measured

Dev d9a94cb, 256-cell reserves, seeds 1 to 12, four game days (48 minutes). A careless scripted player drinks, eats and runs straight at prey up to twice its mass.

- Deinosuchus alive at the end: 10 of 12, with 16 kills. Of 25 approaches, 19 ended in a bite on prey that was not fleeing.
- Alive for the others: Spinosaurus, Stegosaurus, Ankylosaurus and Brachiosaurus 12, Tyrannosaurus and Allosaurus 10, Triceratops 9, Edmontosaurus 4, Thescelosaurus 2, Deinonychus 0, all of 12. Quetzalcoatlus 0 of 8.
- Drinkers within 15 m of the busiest bank spot: one every 12 to 36 seconds on average. A typical spot: 30 to 80 seconds. Herds arrive together, so real gaps vary more.

The script and logs are in project files, `animal-survival/`. To run it, copy `probe_play.zig` to `src/` and add a `probe` branch beside `new` in `src/main.zig`'s `run`. Do not commit it. Then `park probe SEED SPECIES DAYS run`, or `park probe SEED water DAYS x` for the drinkers. All 288 runs take about 90 seconds on 4 cores.

After, same seeds and days, on dev with items 215, 216 and 219 in:

- Careless script alive: 2 of 12. Hide-and-lunge script alive: 12 of 12, with 35 kills.
- First kill of the hide-and-lunge script: median 225 s from the start, travel to the first bank included, 92 to 632 s. More than half of its waits passed 3 minutes with no chance, because it picks a bank by the animals near it at one moment and never reads the herd.
- Prey without a player: Edmontosaurus -16%, livestock -5%, Stegosaurus -7%, Triceratops -1%, Thescelosaurus +3%. All within the 25% limit. Part of that comes from the other items. Kills by the AI's Deinosuchus went from 35 to 41.

Again on `de03f8c9`, with item-225's stamina and sprint in (prey sprint when they flee), same seeds and script, nothing tuned:

- Careless alive: 1 of 12. Hide-and-lunge alive: 12 of 12, with 29 kills from 32 lunges.
- First kill: median 310 s, 63 to 453 s (was 225 s). Most waits still passed 3 minutes with no chance.
- Prey and hunters without a player moved by 11% at most against the run above. Kills by the AI's Deinosuchus went from 41 to 54.

And on `7a42eab2`, with item-230's stamina draining twice as fast: careless 2 of 12, hide-and-lunge 12 of 12 with 24 kills from 29 lunges, first kill median 317 s. Without a player, every species is within 12% of the numbers before this item. Kills by the AI's Deinosuchus are 61, up from 35 before this item.

An independent review of `b375fe3e` proved four bugs, all fixed in `85d16b98` with tests: a goat dying of thirst in the jaws broke saving, a played lunge missed prey standing in the water, two hunters could hold one animal, and a lunge right after a load could aim differently. The figures above are from after the fixes.

## Choices made (not confirmed by Matt)

All the figures under Done, that a second press lets go, that parks keep the ordinary hunger, land speed and unafraid prey, and that the AI's Deinosuchus never grips a played animal.

## The test

- The careless script on land survives four days in at most 3 of 12 reserves (now 10).
- A second script that hides and lunges survives in at least 9 of 12.
- From a good bank, the first chance at prey usually comes within 3 minutes.
- Prey numbers after four days without a player stay within 25% of today's on the same seeds.
- Matt plays it for 15 minutes and wants to go again.

If it fails, the lunge and fishing stay and the other species are left as they are.

The main risk is that harder is not more fun. Every death needs a clue the player could have noticed.

## Tests

- `zig build test`: `src/game/wildlife/lurker_test.zig` (every step is also saved), `ambush_test.zig`.
- `tests/run_all.sh -q`, `zig build test-uidiff`, `zig build test-inputdiff`.
- The `lurk` script is `probe_play_lurk.zig` in project files, `animal-survival/`: `park probe SEED deinosuchus 4 lurk`.

## Left

- Matt plays it for 15 minutes and gives his verdict. Nothing for another species before that.
- Then Thescelosaurus with its herd, then Deinonychus with its pack. For those: old thresholds and figures, such as animals hunting or drinking only below 50%, may change where that serves Matt's intent (his note above). Record what changed and compare before and after on the same seeds.
- Not seen on a GPU.
