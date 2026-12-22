# Dinosaurs need rest (item-215)

Status: done

Matt (2026-12-21): "Make dinosaurs require rest, similarly to how the player requires rest in walk mode or survival mode." Then: "Along the way, improve animations around the new behaviors, and look for any necessary model improvements." Then: "Make the Quetzalcoatlus expend energy while flying and give it a realistic amount of energy that regenerates quickly while on the ground."

Overlap: item-142 claims `src/game/`, `src/kernels/`, `src/presentation/` and `src/ui/`. This item edits there under rule 13 (Matt's direct ask), keeping to rest, energy and the lying pose.

## Done

- **One rule for every dinosaur** in `src/game/dinosaurs/rest.zig`, for the AI's animals and the played one, in parks and reserves. It builds on `Plan.fatigue`, which the AI already kept but which had no consequences. From 0.85 on an animal is winded (`DF_WINDED`): it cannot run, greet, spar or start hunting the owner, and it looks for its bed before ordinary hunger or thirst (below 0.7). Fear and a fight carry the AI's animal at a run until it is spent. At 1 it lies down where it stands, except in water, in the air, eating, drinking, fleeing or fighting, and sleeps on until it is no longer winded.
- **Breath**, `Plan.spent`: hard effort uses it up and half a minute on the ground brings it back, without sleep. Energy is what tiredness and breath leave (`rest.energy`). New hard efforts call `rest.exert`. Saved in an optional section (`has_spent`), so older saves open unchanged.
- **Quetzalcoatlus.** The glider model counts the work its flapping does (`Craft.work`), and `rest.flapped` turns the joules into breath. Gliding and soaring cost nothing and rest it slowly. Tired wings fade over the last 15%, and it cannot take off while winded. The AI's flyers pay by the flight.
- **Played.** B lies down to sleep and gets up again (from 25% tired). Time runs at 4x while it sleeps, as for the owner. It sleeps until rested, and until morning in a reserve. Moving wakes it, a wound wakes it at once. The plate has a Rest meter, the inspector a Rested bar.
- **Lying down** (`src/kernels/pose.zig`, `src/presentation/animation/dino_rest.zig`). A timed motion that takes longer for larger animals. Four legs kneel in front first and rise from behind first, two legs lean over their feet. Belly, tail and head settle on the ground, worked out from each mesh. Knees fold clear of the ground, arms fold in, breathing slows, the head and tail stir now and then. A sleeper gets to its feet (1.6 s) before it walks off. A threat still moves it at once.
- **Models.** Every dinosaur's back and rump were partly skinned to the thighs, so a crouch pinched the tail's root, the sail of the Spinosaurus and the plates of the Stegosaurus. `Rig.fitSkin` gives that skin back to the body as the model loads. The GLB files are unchanged.

## Measured

- Reserve, 256-cell islands, 30 days, 6 paired seeds, d4b08847 against the final build: dinosaurs 3,214 to 2,220 (-31%), hunters 484 to 462 (-5%). Thescelosaurus 1,641 to 1,011 is most of the drop, Edmontosaurus 609 to 409, Triceratops 228 to 130 (-43%), Stegosaurus 146 to 130, Ankylosaurus 82 to 65, Allosaurus 171 to 141, Tyrannosaurus 50 to 58, Deinosuchus 141 to 145, Deinonychus 14 to 26. At day 15 the totals are about 12% lower. As many species survive. Share of samples winded: 22-35% to 9-20%.
- An earlier 12-seed run, before the breath and getting-up stages: dinosaurs -8%, hunters -10%, Triceratops -45%. Seeds differ a lot, so read single species loosely.
- Quetzalcoatlus holding Climb: about 90 s of flapping from fresh. It reaches the 140 m ceiling after 64 s with 72% of its energy spent. The takeoff and first 8 s take a fifth.

## Choices made (not confirmed by Matt)

- Winded at 0.85 (the owner cannot run below 15% energy either). A nap ends at 0.24 or later. 85 game seconds of sleep from spent to rested.
- A played animal tires at a third of the AI's unscaled rate: about 5 minutes of running or 10 of walking. The AI's rate is 0.75 of the old one.
- Livestock and the animal played in a mission do not tire.
- A hunter too tired to run beds down instead of starting a hunt, but still walks to a carcass. A played sleeper wakes when hunger or thirst starts to cost health.
- (Halved since, and energy is now stamina: see [stamina](stamina.md).) Flapping budget 600 kJ for a grown animal: 75 s at cruise power, 25 s at a full burst (anaerobic bursts of a minute or two, after Witton and Habib, 2010). 30 s standing restores it, 60 s walking.

## Tests

- `zig build test` covers `rest_test.zig`, `played_flight_test.zig` and `animation/dino_rig_test.zig`.
- `tests/run_all.sh -q`.
- Pictures: project files `agent-shots/2026-12-21-dinosaur-rest/`.

## Left

- Not seen on a GPU. The Triceratops drop in reserves wants Matt's view.
- The raptor's mesh is open under its wing, which shows a little when it lies down.
