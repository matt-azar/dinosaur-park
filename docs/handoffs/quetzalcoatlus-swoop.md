# Played Quetzalcoatlus swoop, carry, drop and fall damage

Status: open

Matt's asks (2026-12-20, 11:05 and 11:06 UTC, voice typed):

- "If Quetzalcoatlus is flying low enough, make its attack a swoop down that can pick up a goat, pig, or person. Allow it to attack guests when the player is controlling it."
- "while carrying a gassed pig or goat. Clicking the attack button again drops the animal or person. Add fall damage."
  "gassed" is most likely "grabbed".

So: a played Quetzalcoatlus flying low presses attack and swoops down to grab a goat, pig or person (guests included while the player controls it). Pressing attack again while carrying drops what it holds. A dropped animal or person takes fall damage.

## Done

Nothing yet. Flight before this: [one-pterosaur.md](one-pterosaur.md) (one model, glider physics, thermals, last commit 1de9c6d9).

## Where to build it (one implementation rule)

- Attack: the played animal's strike goes through `played_animal.zig` (`action == .strike`, around line 195 and 312) to `animal_control.strike` / `strikeStock` and `src/game/dinosaurs/strike.zig` (`weaponOf`, `start`, `Manual`). Make the swoop a variant of that strike for a flying played animal, not a new attack system.
- Carry: the AI Quetzalcoatlus already grabs wild goats and pigs and flies them home (`src/game/wildlife/wild_flight.zig`: `w.air.carry` holds the stock number, `carry(self, land)` moves the carried row with the flyer, the forays in thescelosaurus-quetzalcoatlus-fish memory). The played flyer uses the same `wild.air` state (`Stray.played`), so reuse `air.carry` and `carry()`. For a person (guest, staff, owner on foot) a carried reference is new; check how the owner and guests are already marked caught or carried (the `CARRIED` flag on rows, `interaction.zig` clinic recovery near line 342, owner hunted on foot) before adding one.
- Fall damage: there is none in the game yet. Put it in one place used by animals, guests and the owner (height of the drop, e.g. harmless under ~3 m, lethal for a goat or person well above ~15 m; my suggestion, not Matt's). The owner's injury path is the clinic recovery in `interaction.zig`; guest injury should reuse whatever the carnivore attack on guests already does.
- Guests: today guests are not hunted by played animals or strays. Allow it only while the player controls the flyer.
- "Low enough": a few meters above ground (`played_flight_test.zig` `height()`), my reading. The swoop should dip, grab within reach of the bill or feet, and climb out using the glider's speed.

## Tests

- Area: `src/game/player/played_flight_test.zig` (fly helper, takeoff, water). Add swoop, grab, drop and fall-damage tests there. `zig build test` has no filter option: add a temporary filtered `addTest` of the `root` module in build.zig to run one area and don't commit it.
- `tests/run_all.sh -q` after each change, full suite before the final push.
- Pictures or a recording: see one-pterosaur.md (Godot `--write-movie`, libXtst key presses on the xvfb display).

## Left

- Everything above.
