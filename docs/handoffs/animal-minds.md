# Smarter animals: memory, risk and foresight

Status: open

Matt (2026-12-23) asked "How can we make animal behavior smarter", was offered six ideas and answered: "Do all 6. Emphasize 2. For example, animals should rarely die of thirst if they know of a viable water source because they should be willing to take any risk to satisfy their needs in desperate situations, including leaving their herd."

This is a survey, and nothing here is built. "Now" was read in the code at 8930b18a, not tested in a run. "Suggested" is a starting point, not Matt's decision. His other rules still hold: realistic figures and a check that it works, no tuning to keep species alive (2026-12-23), nothing that obviously makes no sense and no superficial fixes (2026-12-22).

| | Topic | When |
| --- | --- | --- |
| 1 | Memory of places | Built, see [animal memory](animal-memory.md) |
| 2 | Weighing need against risk (Matt's emphasis) | Built, the same note |
| 3 | Hunters that think ahead | Built, see [hunters ahead](hunters-ahead.md) |
| 4 | Pack roles | Built, see [pack roles](pack-roles.md) |
| 5 | Learning from experience | Built, the same note |
| 6 | No free knowledge of water, and more exploring | Built, see [finding water](finding-water.md) |

## How decisions are made now

- `Routine.live` in [behavior.zig](../../src/game/dinosaurs/behavior.zig) runs each animal. Every 0.5 to 0.9 s it first sees to threats and company (`herd.live`), then `decide` runs down a fixed list and takes the first thing that works: something in passing, rest, water, food, the nest, a mate, leisure, a walk.
- [needs.zig](../../src/game/dinosaurs/needs.zig) turns hunger and thirst into one curve and into how far an animal will go (`detour`, any distance from a need of 0.65). Danger is not part of it.
- Danger is handled apart, in `herd.alert` and [wary.zig](../../src/game/dinosaurs/wary.zig), which run before `decide` and can cancel an errand. So need and danger are never weighed in one place. They meet only through scattered thresholds.
- Goats and pigs have their own list: `Herd.choose` in [hunting.zig](../../src/game/dinosaurs/hunting.zig) with [stock_day.zig](../../src/game/wildlife/stock_day.zig) and [stock_routine.zig](../../src/game/wildlife/stock_routine.zig). Matt does not expect them to matter much in 1.0.

**Advice given to Matt:** don't rewrite the whole system, and don't use a trained model. Replace the fixed order one decision at a time.

## 1. Memory of places

**Now.** `Plan` in [dinos.zig](../../src/game/dinosaurs/dinos.zig) remembers a bed, the band's ground (`patrol_post`), the last animal it greeted (`familiar`) and up to 8 places it failed to reach. Those last 60 s or until it is 10 m away. No memory of an attack, a safe drink or a good hunt survives the event.

**Suggested**

- A short list of remembered places per band: cell, kind (attack, safe water, prey), strength and time. Fade it by the clock. A band is small, so this costs little to store and read.
- `ecology.Band` is scratch, rebuilt each second and never saved. The memory needs its own saved home, in an optional section so older saves open.
- Bands split and merge in [bands.zig](../../src/game/dinosaurs/bands.zig) (`split`, `separate`, `join`, all through `rehome`). Decide what each half keeps. The young learn simply by belonging to the band.
- An animal alone needs its memory too. Matt's rule has animals leave their herd, so a leaver must still know the water.
- Write points: a bite landing (`bite.land`, `dino_damage.injure` with `by` set), a kill, and the end of a drink (`act`, `.drink`).

## 2. Weighing need against risk

**Matt's test:** an animal that knows of water it can reach should rarely die of thirst. In desperation it takes any risk, and it leaves its herd.

**What can stop a thirsty animal now**

- **It runs from a hunter however thirsty it is.** `herd.alert` shortens the sight radius to 60% when `critical`, but then flees as usual. A carnivore that only patrols counts as a threat too. An animal already drinking is not exempt.
- **The alarm of others.** `signals.fright` makes a needy animal look up instead of running, but only if the hunter is more than 20 m away.
- **Exhaustion.** `rest.collapse` drops an animal at full fatigue even while it walks to water, and `rest.first` keeps it down (`dropped`) before it looks at thirst. The nap is about 65 s. At full thirst an animal dies in 90 s.
- **A carnivore's thirst is never `critical`.** `herd.critical` counts thirst only for plant eaters. `wary.giveWay` makes its own exception at 0.8.
- **The young are never `critical`** below 0.3 growth.
- **The place is chosen without danger.** `Routine.goDrink` and `Animals.bank` weigh distance, crowding and failed places. An animal chased from a bank can pick the same one again, or a bank beside the hunter.
- **Banks it failed to reach** stay refused for 60 s, which matters when only one pond is left.
- **It may set out too late.** The need curve does not know how far the water is. In a reserve a typical dinosaur goes from full to parched in about 650 s awake, then has 90 s. From 0.8 that leaves about 220 s in all.
- **The herd** calls a dinosaur back only in `herd.leisure`, after its needs, so it can already leave for water. Goats and pigs wait for their leader until 0.55 thirst (`stock_day.water`), and a kid follows its mother before it looks for water (`routines.follow`).

Which of these kills most is not known. Log the state, the threat and the distance to water of each animal that dies of thirst in one run before choosing (`reserve_records.natural` names the cause). Known from earlier work: Brachiosaurus died a few meters from water behind their own herd.

**Suggested**

- One function that scores a place for a need: how badly it is needed, the walk against the time left, the danger seen now, the danger remembered. The weight of danger falls to nothing as death comes near. Use it first for choosing a bank, then for food, then for whether to flee.
- Let the same score decide between fleeing and drinking, so a parched animal drinks beside a hunter. It should still bolt from jaws about to close, then come straight back.
- Set out while there is time to arrive: compare the walk with the time left.
- Replace the separate thresholds (`critical`, `needy`, `wanting`, the 0.8 and 0.85 in `wary.zig`) with it instead of adding one more.
- Hunger works the same way.

**Watch**

- Matt also wants herbivores to avoid carnivores ("They currently will allow predators to be right next to them", 2026-12-22). A mildly thirsty animal must stay careful. Only real need buys risk.
- Two animals or two choices of nearly equal score can make it dither. Keep a choice until another is clearly better.
- The danger term must not make herds so timid that they go thirsty, which is the opposite of the request.

## 3. Hunters that think ahead

**Now**

- A hunter routes to the prey's present cell and follows it (`Routine.hunt`). Close in, it runs at the nearest part of the body where that is now (`bite.quarry`, `bite.close`). Nothing aims ahead.
- A rush ends after 32 s (`rules.chase`), then 45 s of rest (`rules.hunt_rest`), whether it was gaining or falling behind. The exception is prey still bleeding, which it trails. `stalking.hopeless` gives up only during the stalk.

**Suggested:** aim where prey and hunter would meet at their present speeds, only on open ground. Give up when the gap has grown for several seconds or stamina will not last. Carry on past 32 s while it is about to catch up.

**Watch:** prey dodges at the last moment (`herd.sidestep`), and a perfect lead would make that useless. Let the aim lag a little. The dodge and the chase end are shared with parks.

## 4. Pack roles

**Now:** `stalking.muster` brings the band within 60 m along. They spread round the prey 25 m off and go in together, after 30 s at most (`mates`, `approach`). Only styles with `pack`, which is Deinonychus.

**Suggested:** with three or more, one or two show themselves on one side to start the prey, and the rest wait hidden on the side it is likely to run. `herd.flightHeading` and `openGround` already say which way prey bolts. Do 3 first, since the waiting ones must meet the prey.

**Watch:** the roles must follow from the pack's state or be saved, and they must hold when one member is lost.

## 5. Learning from experience

**Now:** a hunter hurt by prey rests from hunting for a while (`herd.repel`, 25 to 90 s). `hunting_select.takes` weighs risk from strength, not from what happened to it. Wounds now last for days ([item-254](animal-wounds.md)), so a mistake already costs something.

**Suggested:** a wariness per prey kind for each hunter, raised by a wound from it or a failed chase, lowered by a kill, fading over days. Use it in `takes` and in the score in `within`. The young could start from their parents' values.

**Watch:** hunger must still win in the end, by the same rule as 2.

## 6. No free knowledge

**Now:** `Animals.bank` searches every shore cell the animal can walk to, over the whole island. `rangeFar` and `prowl` already search without knowing.

**Suggested:** choose among remembered water and water in sight or close enough to smell. With none, explore. New herds should start out knowing the water near their start, because `wild_seed.zig` already places them within about 100 m of some.

**Watch:** this can kill whole herds, and Matt's rule in 2 covers only water they know. So a herd that knows none must search early and well. Build it last, and tell Matt plainly what it did to thirst.

## Rules for all six

- The same seed must give the same bytes on one thread, on four and after a restart. Anything remembered is saved or follows from the clock.
- One mechanic for parks, reserves and missions, with parameters. In an exhibit there may be only one pond, so danger must not keep an animal from it.
- The played animal decides for itself. The inspect card could later tell what its herd remembers.
- Route searches share a budget per tick (`dinos.route_budget`). Score places by straight distance first and search a route only for the winner.
- Item-252 claims `src/kernels/animals.zig`, `population.zig` and `docs/concepts/animals.md`. Check `work.py active`.

## How to check

- Tests for each rule: a parched animal drinks beside a hunter, a mildly thirsty one goes to the other pond, a lone animal leaves its herd for known water.
- One ordinary reserve run that lists every thirst death with what the animal was doing.
- `tools/film.sh` of a herd that avoids the pond where it was attacked, and of a parched animal that takes the risk. Matt was promised the first.

## Left

1. Matt's look at all six.
2. Fold this note into [animals](../concepts/animals.md) after that.
