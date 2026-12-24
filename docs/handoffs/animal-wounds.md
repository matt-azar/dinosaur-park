# Wounds that last

Status: done

Matt (2026-12-23) said "Do all 5" to a list of realism ideas. This is the first: "An animal bitten almost to death heals fully in 4 minutes, and only gunshots cause a limp. Bites, horns and tails could too, with healing over days, so a hunter hurt by a Triceratops would struggle to feed itself." He also said not to tune for artificial metrics such as species surviving, so no balance comparison was run.

## Done

- `Plan.wound` in [wounds.zig](../../src/game/dinosaurs/wounds.zig): how much of its health a dinosaur can't get back yet, and how long it still bleeds. `dino_damage.injure` adds to it, so bites, horns, tails, kicks, shots and vehicles all count. Health lost to hunger, thirst and illness still mends in 240 s.
- `wounds.heal` runs once a tick after the herd's needs, for the AI and the played animal alike, in every mode.
- `wounds.lame` can lame an animal hit hard by another. The old `Dino.lame` slows it and shows in its walk. The limp in [pose.zig](../../src/kernels/pose.zig) (`hitch`) is about four times as strong as before, because on film the old one could not be told from a healthy walk. The walking feet still land where they did. A stalking hunter does not lurch (`dino_rig`): low as it is, its head went into the ground.
- A hunter follows blood only while the wound is fresh (`Target.bleeds`). Otherwise it would trail an animal bitten days ago.
- A ranger's visit (goats and pigs too, when asked) closes half of the wound and the limp, and settles the "needs care" card until the animal is hurt again. The Health bar on an animal's card says why health stays down and for how long.
- Saves carry the wounds in an optional part of the dinosaur section (`has_wounds`). Older saves open unchanged.

## Measured

One ordinary reserve (`park new 31 256 --mode reserve --stock normal`), six days with nobody playing, three runs of luck, before the duel rule. This only shows that the feature happens.

- Badly bitten animals that got away were still hurt two to four days later, and healed if left alone. A Triceratops bitten to 0.44 and a Deinonychus gored to 0.08 died within half a day of it.
- Injuries came from hunts (Stegosaurus, Brachiosaurus, Triceratops and Ankylosaurus on their attackers) and from duels. Between 55 and 70 of about 8,700 samples were of a limping animal.

## Choices made (not confirmed by Matt)

- A mortal wound closes in about four days: 0.2 of full health a day on its feet, 0.4 lying down. A year is 24 days here, so four days stand for two months.
- Half speed from 0.7 hunger or thirst. Nothing while starving, parched or sick.
- Blows from 6% of health lame three times in ten, a tail five in ten. The limp is 0.2 to 0.6 a blow, at most 0.9, and heals 0.5 a day as before.
- A duel between rivals of one kind leaves a quarter of its harm as a wound. With all of it, Deinonychus on one island spent 72% of six days badly hurt, mostly by each other.
- The played animal in a mission mends in minutes as before, because a mission lasts minutes.
- Goats and pigs heal and limp the same since [livestock-body](livestock-body.md).

## Tests

- `tests/unit.py wounds` · hunger mends in minutes and wounds in days, the same for a played animal, how often a blow lames, a ranger's visit, a save.
- `tests/changed.py`, and `tests/run_all.sh -q` once before the last changes to the limp.
- A reserve with wounded animals, 3,000 ticks: one thread, and four threads with a save halfway, gave the same bytes.
- The rig tests in `tools/models.sh --check` (`dino_rig_test`): every species limps and stalks at 0.9 lame with its knees and head right.
- On film: `tools/film.sh allosaurus --play third --keys "0.2 +W" --seconds 7 --clip` with a save of lame animals, beside a healthy one (project files `animal-wounds/limp-compare.mp4`). Not seen on a GPU, and the note on the animal's card was not looked at on screen.

## Left

1. Matt's word on the figures above.
2. Fold this into [animals](../concepts/animals.md) and delete it.
