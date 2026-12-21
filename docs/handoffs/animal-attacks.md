# Every animal has an attack (item-167)

Status: done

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
- `002c0e3c` Review fixes (see Review).
- Matt (2026-12-20 18:25 UTC): "whenever a dinosaur attacks another animal anywhere near me a health bar pops up, even if the animal I'm controlling isn't involved." While an animal is played the bar shows only its own fights (it is hurt, or it is the attacker): the selected and nearest-within-70 m fallbacks apply only when no animal is played (`attack_bar.Focus.rank`). A played herbivore's strike (kick, gore, tail) now shows its target's bar too, not only a played carnivore's bite.
- Matt (2026-12-20 20:42 UTC): bars for animals his animal was not attacking still popped up. The nearest-attack fallback is gone in every view: a bar shows only for the played animal's own fights, or the selected animal's when none is played. A played strike now pairs only the animal `strike.marked` aims it at (what the blow lands on), not every animal within 10 m, which had let any bite near a striking player show.
- Matt (2026-12-21 00:25 UTC): "Dinosaur health bars should be shown when you shoot a dinosaur in a mission / survival mode." `attack_bar.event` reads `wild_target.apply`'s `game_hit` / `game_down` / `game_head` event (rifle, thrown spear, jab, axe; its subject is the dinosaur) from `Scene.observe`, so the Godot frontend and the viewer both get it. The bar shows at once with the same 3 s hold, says "Wounded" or "Killed", and ranks with the played animal's own fights. Livestock die to any hit, and darts do no harm, so neither shows a bar.

## Review

An independent review of `a2041e2a..efaac1cc` found nine issues. Fixed in `002c0e3c` unless noted:

1. Fixed. `herd.alert` let a nearby undersized raptor replace flight from a hunting T. rex with a charge. A charge (`rush`) is now taken only when no other threat was picked or the picked threat is itself one it would charge (`herd.chargeable`: undersized, or a nest intruder it is not daunted by).
2. Fixed. A bold herbivore stood and watched an undersized hunter whatever its health or rest, so a crippled Edmontosaurus watched a raptor pack until it died. It now stands only when `ready` (no `fight_cool`, health at least 0.4); otherwise it flees as from any hunter.
3. Fixed. `attack_bar.observeHerd` paired any carnivore with its `target` / `skip`, which are also playmates, mothers, rivals and play quarry, and counted any loss of health. Now a stock `target` pairs only in a hunt (or ambush) with `AFTER_STOCK`, a dinosaur `skip` only in a hunt, ambush, fight or defense, and a drop counts only when it is bigger than hunger, thirst and illness can take since the last reading (`needsRate`, from the kernel's and `AnimalControl.needs`' rates, with a 25% margin).
4. Fixed both parts. The rig's strike phase is now interpolated with the frame's `alpha` (`dino_rig.Input.alpha`, set by `models.zig`) exactly like the goat's rear: `1 - (remaining + (1 - alpha) * TICK) / period`, so both draw contact at the tick the simulation lands it. The rig takes its move and period from the simulation (`strike.weaponOf`, `strike.periodOf`, which `strike.weapon` / `period` now wrap). The swim drawing mismatch is left; the AI no longer starts a strike while swimming or afloat (`strike.afloat`, in `provoke` and the guard's strike in `herd.contest`).
5. Fixed. `DS_DEFEND` is now busy in `Animals.reserveBusy`, so a reserve guard decides every tick. No checkpoint or replay fixture changed (all unit tests but the known one, and every `tests/engine.sh` scenario, pass).
6. Premise wrong, change made anyway. `stock_routine.defend` returns at once for goats, so a goat's `opponent` is never a dinosaur today. `strike.foe` now reads `opponent` for any livestock in `ST_DEFEND` (where it names a hunter) and ignores it otherwise (a goat's bout partner), which is the same for pigs and safe if goats ever defend.
7. Fixed. Only a played animal that bites (`weapon == .bite`) takes livestock before dinosaurs.
8. Fixed. A guard sets `fight_cool = herd.cool` when its blow kills (`strike.defend`) and when its target is lost (`herd.contest`), as well as on the other exits. Rivalry's 60 s `fight_cool` after a hard fight also blocks nest rushes for that time: accepted.
9. Fixed as a guard. `strike.aimed` and `strike.foe` check each index entry against the row as it is now (`strike.fresh`: `d_live` / `s_live` set, not dead, carried or gone), since livestock strike from `AnimalControl.needs` before the index is rebuilt.

New tests: "herd routine: a herbivore hunted by a big carnivore flees it, never charging a small one nearby" (1), "herd routine: a hurt or resting herbivore flees a small hunter instead of standing" (2), "attack bar: a playing young raptor beside a starving goat shows nothing, a hunter's bite does" (3), "strike: livestock standing up to a hunter strikes that hunter before a nearer carnivore" (6), "strike: a played Triceratops gores the raptor it aims at, not a goat beside it" (7). Each of the four sim tests fails with its fix reverted.

Ran: the focused unit set (`strike herd routine nest brood guard played control "attack bar" wildlife hunt dino_rig`, ReleaseSafe): 261 of 261. `tests/run_all.sh -q`: 1,308 of 1,309 unit tests, the one failure the known "interface diff: every element of every view against 0.3.1" (48 finance rows, also on origin/dev). It stops there, so the rest of `tests/engine.sh` (resources check, the economy, visitors, operations, construction, commands, edit and island scenarios, `tests/park.sh`) was run by hand: all PASS.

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

## Follow-up: played attacks land in a vicinity, with a mark (2026-12-20)

Matt (2026-12-20 18:33 UTC): "Are all animals when controlled by the player able to attack all other animals? ... It's extremely hard to successfully attack. You have to be way too close/accurate. The attacks should work whenever you're within a reasonable vicinity of the target, and there should be some indication of which animal your attack will hit."

- Found: a played goat or pig could only hit dinosaurs, and a played blow needed the target's center within the jaws' reach (`strike.reach`, a raptor 1.5 m) plus its body radius, inside 60 degrees of the aim, measured at the moment of impact.
- Now (`strike.aimed`): every other animal, dinosaur or livestock, except a flyer in the air, within `strike.vicinity` (reach x 1.75 + 1 m: a raptor 3.7 m, a T. rex 7.6 m, a Brachiosaurus 9.2 m) plus its body radius, inside 75 degrees of the aim (`strike.arc`), with a clear line. Of those, the one nearest the aim, distance weighed against angle. A tail swing still hits beside and behind. A played goat or pig hurts other livestock with `hunting.harm` (its weapon's strength x the move's period).
- Played carnivores no longer take livestock before dinosaurs: they hit what they aim at, which is what the mark shows.
- The mark (`src/presentation/attack_mark.zig`, drawn from `mission.world`): an orange ring at the target's feet and an arrow over its head, from `strike.marked`, the same aim the blow uses (a blow under way keeps the aim it started with).
- Tests: "a played goat or pig strikes other livestock", "a played raptor's bite lands within a lunge and off its aim, and the mark names the animal it hits"; the pig-tusk control test now places the dinosaur between a piglet's and a boar's vicinity.
- My figures, unconfirmed: 1.75 x reach + 1 m, 75 degrees, the mark's color and shape. Not seen on a GPU.

## Follow-up: victims of a played attack flee or fight back; left click first (2026-12-20)

Matt (2026-12-20 21:19 UTC): "I attacked a deinonychus with a t-rex in park mode and the deinonychus didn't try to run away or retaliate. It just froze and allowed itself to be killed." 21:20 UTC: "In the key hints when taking over an animal, make left-click the primary for attack, not G".

- Cause: a bitten carnivore never struck back (`strike.retaliation` is 0 for a carnivore with no catalog defense), and nothing told any victim it had been hit. `herd.alert` skips hunters for a grown carnivore, and the played animal is in `hunt` only during its strike, with no `skip`.
- `strike.struck`, called whenever a played blow lands and does not kill, in every mode: a dinosaur with health 0.4 or more, not swimming, and at least half its attacker's body mass (`strike.stand_up`), or struck by a goat or pig, fights. Against a played dinosaur it takes the guard's `.defend` with `skip` = the attacker for up to 14 s (`herd.pressed` keeps it up while the played animal is within 16 m). Against livestock it strikes back once a blow. Any other dinosaur flees (`herd.fleeFrom`). A grown goat with health 0.4 or more rears back. Other livestock bolt (`scareNear` round the attacker).
- `strike.foe` now returns an index entry and takes any played animal, dinosaur or livestock, as well as carnivores, so a herbivore's or a goat's blow can land on a played herbivore or livestock attacker.
- Key hints: the animal card's attack row reads "Left click / G" (`key_hints.rowKeys`). The swoop line reads "Click or G". Left click already attacked whenever the pointer is captured.
- My figures, unconfirmed: half the attacker's mass to fight, health 0.4, 16 m, 14 s.
- Tests: "a raptor bitten by a played T. rex runs, a Triceratops bitten by a played raptor fights back", "a pig a played goat butts runs from it".
