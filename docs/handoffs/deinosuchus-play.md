# Deinosuchus played as a water ambusher

Status: open

Matt (2026-12-21): "I want it to take some skill for the player to survive as a dinosaur in reserve mode. Examples: walking around as a Thescelosaurus at night or alone without a herd should be scary; a deinosuchus should have to hide in water and ambush drinking dinosaurs or scavenge to survive; a deinonychus should have to learn to hunt with its pack; etc. The player should have to use each animal's strengths and weaknesses to survive."

Matt (2026-12-21): "Along the way, improve animations around the new behaviors, and look for any necessary model improvements."

Plan for every species: <https://claude.ai/artifact/Qh2H7TacfqKjBakYsBw1Sq>. Matt picked **Deinosuchus first** on 2026-12-21. No other species changes until he has played this and given his verdict.

## Done

Planning and the baseline only. No game code has changed.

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

## The test

- The careless script on land survives four days in at most 3 of 12 reserves (now 10).
- A second script that hides and lunges survives in at least 9 of 12.
- From a good bank, the first chance at prey usually comes within 3 minutes.
- Prey numbers after four days without a player stay within 25% of today's on the same seeds.
- Matt plays it for 15 minutes and wants to go again.

If it fails, the lunge and fishing stay and the other species are left as they are.

The main risk is that harder is not more fun. Every death needs a clue the player could have noticed.

## Tests

None yet. Use focused Zig tests beside each owner, then `tests/run_all.sh -q`. Run the full suite once at the end. Get an independent simulation review and a short video in the Godot frontend.

## Left

Everything under What to build. After Matt's verdict comes Thescelosaurus with its herd, then Deinonychus with its pack.
