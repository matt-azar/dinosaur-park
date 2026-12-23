# Wounds that last

Status: open

Matt (2026-12-23) said "Do all 5" to a list of realism ideas. This is the first: "An animal bitten almost to death heals fully in 4 minutes, and only gunshots cause a limp. Bites, horns and tails could too, with healing over days, so a hunter hurt by a Triceratops would struggle to feed itself." He also said not to tune for artificial metrics such as species surviving, so no balance comparison was run.

## Done

- `Plan.wound` in [wounds.zig](../../src/game/dinosaurs/wounds.zig): how much of its health a dinosaur can't get back yet, and how long it still bleeds. `dino_damage.injure` adds to it, so bites, horns, tails, kicks, shots and vehicles all count. Health lost to hunger, thirst and illness still mends in 240 s.
- `wounds.heal` runs once a tick after the herd's needs, for the AI and the played animal alike, in every mode.
- `wounds.lame` can lame an animal hit hard by another. The old `Dino.lame` slows it and shows in its walk.
- A hunter follows blood only while the wound is fresh (`Target.bleeds`). Otherwise it would trail an animal bitten days ago.
- A ranger's visit closes half of the wound and the limp. The Health bar on an animal's card says why health stays down and for how long.
- Saves carry the wounds in an optional part of the dinosaur section (`has_wounds`). Older saves open unchanged.

## Choices made (not confirmed by Matt)

- A mortal wound closes in about four days: 0.2 of full health a day on its feet, 0.4 lying down. A year is 24 days here, so four days stand for two months.
- Half speed from 0.7 hunger or thirst. Nothing while starving, parched or sick.
- Blows from 6% of health lame three times in ten, a tail five in ten. The limp is 0.2 to 0.6 a blow, at most 0.9, and heals 0.5 a day as before.
- Goats and pigs keep their one day of healing and never limp (Matt: he doesn't expect them to matter much in 1.0).

