# Every animal has an attack (item-167)

Status: open

Matt (2026-12-20, second ask): "The herbivore attacks should be incorporated into their NPCs. When an undersized carnivore is nearby, they should fight back. Mothers should defend their eggs to an extent. I understand this will break the balance but we'll figure it out later."

Matt (2026-12-20): "When a carnivore attacks, the harmed animal's health should be displayed at the top of the screen, centered, similarly to the Moby sequences. Every animal should have an attack, including herbivores. For example, the brachiosaurus should kick and the triceratops should gore with its horns. Goats should rear up and kick with their front hooves."

Overlap: item-142 claims src/game, src/presentation, src/ui, src/kernels. This item edits there under rule 13 (Matt's direct ask), keeping to the strike, defense, pose and HUD code. Item-166 (mating when playing as an animal) edits the played-animal code at the same time.

## Plan

- One strike: `ecology.Weapon` (bite, kick, gore, tail, rear, tusk) per species, `Manual.action == .strike` for the played animal and the AI alike, damage at `animal_control.impact`.
- AI defense: guards in `herd.contest`, bitten prey and goats strike with it.
- Poses for kick, gore, tail swing and the goat's rear.
- A top-center health bar, the Moby bar's look, for the animal a carnivore is attacking.
- Herbivores take the initiative against undersized carnivores, and parents defend their nests, through the same `.defend` state, `herd.contest` and strike.

## Done

- `6fed4c06` Strike: every animal's attack for the played animal and the AI's defense (`src/game/dinosaurs/strike.zig`, `ecology.Weapon`).
- `ac153ec8` HUD: the attacked animal's health bar at the top center, like Moby's (`src/presentation/attack_bar.zig`).
- `c4173f52` Attack poses: kicks, a gore, tail swings and a rearing goat.
- `c7bcdfe8` Herbivores fight back and mothers defend their nests:
  - `herd.bold`, `herd.undersized`, `herd.confrontRange`: a herbivore grown past 0.6 with a body mass (`dino_damage.bodyMass`, growth-scaled) of 1 t or more takes on a carnivore under 1 t and at most a quarter of its body mass. It charges one within 8 m plus 4 m for each 10 t (capped at 12 m), whatever the carnivore is doing, and watches a hunting or prowling one farther off instead of fleeing it. Thescelosaurus (300 kg) never qualifies.
  - `brood.intruded`, `brood.daunting`, `brood.nest_reach`: a grown parent within its watch of its own nest (16 m + 8 for herbivores, 45 m + 8 for carnivores, as before) rushes any carnivore of another species within 12 m of the clutch if it is at most 2.5 times her body mass (the existing raid and young-defense limit, now one function). A bigger one is only faced (`watch`). If it hunts her she flees as before, and a bite still makes her strike back (`strike.provoke`).
  - `brood.power` falls back to the weapon's strength (`ecology.Weapon.strength`: Edmontosaurus 12, Thescelosaurus 5) for a herbivore with no catalog attack or defense, so every mother can defend, guard a nest against raids (`brood.guarded`) and protect her young (`brood.protects`).
  - `herd.alert` picks the charge; `herd.contest` keeps a `.defend` going while the hunter hunts, the raider raids, or the carnivore it took on stays pressed (`herd.pressed`: undersized and within the charge range + 4 m, or still within the nest reach + 6 m), not fleeing, and the defender keeps 40% health. The `.defend` timer (14 s) caps it. On every guard exit the defender gets `fight_cool = herd.cool` (20 s) and does not take the initiative again until it runs out. The blow is `strike.defend`; a carnivore that survives is driven off by `herd.repel` as a beaten hunter.
  - A guard only stands its ground at range against a hunter (`chase`); against a carnivore it charges it closes in.

## Choices made

- The size rule (under 1 t and a quarter of the herbivore's mass) keeps grown Allosaurus (1.8 t), Spinosaurus, Deinosuchus and tyrannosaurs out, so a Brachiosaurus does not charge a passing T. rex. Raptors, a grounded Quetzalcoatlus and young big carnivores are undersized for any herbivore of 4 t or more.
- No new saved state: the charge is the saved `.defend` state, target `skip` and `timer`; the rest is `fight_cool`, a saved row field that the kernel counts down and that rivalry already uses (a male that has just defended waits 20 s before a rivalry fight too).
- Played animals are never driven: controlled rows skip the routine, as before. A played carnivore can be charged.
- No new random draws, and nests and the spatial index are walked in their stable order.

## Tests

- `zig test -OReleaseSafe ... -Mroot=src/unit.zig ... --test-filter "herd routine" --test-filter strike --test-filter nest --test-filter brood --test-filter guard`: 111 of 111. New in `src/game/dinosaurs/routine_test.zig`: "a grown herbivore charges a small carnivore instead of fleeing, drives it off and rests", "a big carnivore is still fled or faced as before, never charged", "a mother rushes a carnivore at her nest up to two and a half times her mass, and only threatens a bigger one".
- Changed: "an unattended nest loses a single egg" had an Edmontosaurus mother beside the clutch to show an unarmed parent cannot drive off a thief. Every mother can now, so the clutch's mother is absent and the herd member stands far off.
- `zig test -OReleaseSafe --dep park --dep content -Mroot=src/model_test.zig ... --test-filter 'herbivores draw'` passes.
- `zig build test`, debug and `-Doptimize=ReleaseSafe`, at `c7bcdfe8`: 1,287 of 1,288 unit tests pass. The one failure is "interface diff: every element of every view against 0.3.1" (48 finance-window entries listed as accepted are now fixed by other work). Origin/dev `3afe782b` fails the same test with the same 48 in a debug run (1,274 of 1,275), so it is not this item's. `tests/run_all.sh -q` stops on the same test.

## Left

- Balance, as Matt said: herbivores in a mixed exhibit now drive raptors off every 20 s, and an Edmontosaurus herd guards its nests. Matt to tune.
- A herd alarm (`signals.warnHerd`) carries only a position, so a bold herbivore can still flee a young herd member's alarm about a raptor it would charge.
- Not watched in the viewer.
