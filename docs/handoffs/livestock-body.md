# Lasting wounds, thinness and sickness for goats and pigs

Status: open

Matt (2026-12-24): "You need to apply common sense on this sort of thing. Is there anything else you skipped and needs to be fixed because you interpreted it too literally?" The dinosaurs had [wounds that last](animal-wounds.md) and [hunger that builds up](body-condition.md). Goats and pigs had neither, and an illness did not slow them. He also said not to tune for artificial metrics, so no balance comparison was run.

## Done (item-272)

- `Stock.bodies` ([stock_body.zig](../../src/game/wildlife/stock_body.zig)): the wound, the limp and the flesh of each goat and pig. The rules stay in [wounds.zig](../../src/game/dinosaurs/wounds.zig) and [condition.zig](../../src/game/dinosaurs/condition.zig), which now serve both tables, with the same figures as a dinosaur.
- **Wounds**: bites, kicks, falls, a Deinosuchus's grip and the helicopter gun all go through `stock_body.hurt`. A deep wound closes in about four days. Health lost to hunger still mends in one day, as before. A hard blow lames three times in ten. A hunter follows its blood only while the wound is fresh, where before it could trail any hurt goat.
- **Thinness**: condition sets how fast a female gets ready for a litter, how many young she bears, how easily she falls ill and how fast an empty stomach takes her health. The old limit on the hunger of the moment is gone, as it is for dinosaurs.
- **Sickness**: a sick goat or pig keeps 0.6 of its pace, as a dinosaur does, and doesn't mend.
- `Animals.stockVigor` is the pace that age, health, a limp and illness leave. It now slows the played goat or pig too, which nothing did before. `Animals.sustain` is the one rule for starving and mending, for the AI and the played animal.
- **Look** (`poseLivestock` in both shaders): a narrow trunk and a drawn-up belly, and a limp that drops the shoulders and nods. `stockBuild` in `models.zig` packs both beside the swimming.
- The card says how long a wound takes, that it limps, and "Thin", "Very thin" or "Starved". `park wildlife` prints a line for each goat and pig. `tools/film.sh --need` knows `thin` for them and `lame` for any animal.
- Saves carry it in an optional part of the dinosaur section (`has_bodies`, 32768), and for one on a ranger's jeep in an optional `HURT` part of the staff section. Older saves open with every goat and pig sound.

## Choices made (not confirmed by Matt)

- The dinosaurs' figures throughout. A goat goes thin in about a day and a half of hunger, because a small body has less to live off.
- Any hard blow can lame, a shot or a fall included, because hits on goats and pigs have no body part.
- A ranger does not treat goats and pigs.

## Measured

One reserve (`park new 31 256 --mode reserve --stock normal`), six days of 720 s, nobody playing, one run. This only shows what happens. It is not a balance result.

- Thin: 4 of 33 goats and pigs on day 4, 4 of 59 on day 5 and 6 of 72 on day 6. Sick: 3 on days 2 and 3.
- No goat or pig was wounded and got away in five of those days, looked at once a minute. A carnivore's bite usually kills one outright, so a limping goat is a rare sight in a reserve.

## Tests

- `tests/unit.py "stock body"`: healing over days, the same for a played goat, how often a blow lames, the pace lame and sick, thinness, litters, starving, a save, and a played sick or starving goat after a reload.
- `tests/changed.py`: three tests that stated the old rules were corrected (starving meat, the blood trail, litters) and run again.
- 3,000 ticks from day 4 with thin animals in the save: one thread, and four threads with a save halfway, gave the same bytes.
- Joined with the [sleep of goats and pigs](livestock-rest.md): `tests/changed.py` passed, all 1,677 units included, `zig build test-uidiff` showed no new difference, and the thread and save comparison gave the same bytes again.
- `tests/run_all.sh -q` passed on the joined game (042e7dc7). `tests/godot_host.sh` was not run.
- An independent review of the first commit found that a sick or starving goat the player drives fared differently for one tick after a reload. That is fixed, with a test that fails without the fix. The review found the rest sound.
- `src/viewer/shaders/build.py` compiles all twelve stages.
- On film, in software rendering: a thin goat and pig, and a lame goat walking. The new lines on the card were not looked at on screen, nor was a GPU used.

## Left

1. Matt's word on the choices above.
2. Fold this into [animals](../concepts/animals.md) and delete it.
