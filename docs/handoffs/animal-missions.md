# Animal missions
Status: open

Codex@dellpc · item-31 · 2026-12-15

## Done

- 4326a50 and ad9dbb7 claimed the work and the kernel version.
- Start animal missions in third person, share the owner's survival bars and pursue a swimming pig. The controlled row owns the three values. AnimalKernel 12 leaves needs on that row to Survival and steps the played dinosaur every tick. The shared chase replaces the special pig check for swimmers.

## Measured

- Before any change, the seed-24 pig mission spawned at (64, 8). Its five Deinosuchus were 77, 173, 84, 119 and 138 meters away. The four Spinosaurus and the other 23 carnivores were also present. Hunter hunger started at Wildlife.OPPORTUNE (0.25). One pig is under the reserve's respite count of 10, though population defaults to 10 before the daily count. The problem reproduced independently of the count. At sea cell (64, 74) a hunter 6.01 meters away passed within 2.84 meters without targeting the pig in 105 ticks. The pig had no valid land region and the 18-meter exception ran only for hunters already in the water.
- Seed 24 had no freshwater banks on the starting land. Seed 8 has 164 bank cells and three ponds. From (83, 84) in the lake a mission hunter started beyond 18 meters, pursued the pig into the water and closed to 8 meters in 79 ticks. No hunter was moved or made hungrier.
- Budget for player control is one body per tick, no new mesh or draw batch. The original Low opening views at frame 90 reported pig 115 draws and 204k triangles, rex 101 draws and 166k triangles. The camera and island both change, so these are scene counts only.
- Ordinary reserve checksum before and after (`--reserve --stock --speed=4 --ticks=1500 --unlocked`). No controlled animal, so no change expected.

```text
TICKS 1500 reserve males=35 herds=16/612 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1981922340 staff=0,0,0,0,0,0,0,0,0,0 grass=1682.50 gardens=0 manager=/0 park=3897766048 weather=1826301293 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=811482532 litter=682983607 pack=806550401 livestock=1409237854 animals=1705930848 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=49147.7 needs=923.02 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
TICKS 1500 reserve males=35 herds=16/612 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1981922340 staff=0,0,0,0,0,0,0,0,0,0 grass=1682.50 gardens=0 manager=/0 park=3897766048 weather=1826301293 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=811482532 litter=682983607 pack=806550401 livestock=1409237854 animals=1705930848 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=49147.7 needs=923.02 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
```

## Choices made

- Both animal missions use 128 cells and seed 8 for accessible fresh water. The goal and time rules stay the same. V switches views. The preview defaults to third person too, with `--animalview=first` available.
- The owner and animals share hunger and thirst progression, cumulative starvation and dehydration, and healing. The HUD reads normalized values from the current body. The pig has 70 health, 720 seconds each for food and water, 960 and 480 seconds of damage to die if empty, and 480 seconds for a full recovery under 80% hunger and thirst. The Tyrannosaurus uses its species and size, 960 and 650 seconds for food and water, 720 and 90 seconds of damage and a 240-second recovery below 70%.
- A swimming pig uses the owner's 22/45 meter detection without human stance modifiers. Dry land keeps normal stock selection. The separate mission owner remains independent.

## Tests

- Baseline `tools/test/run_all.sh -q -j 3` passed 18/18. Built with `native/build.sh`, imported with `godot --headless --path . --import`, ran quick again (18/18) and `tools/test/run_all.sh -j 3 -k 'animaltest|playastest|pigtest|missiontest|swimprey|keytest|menutest|survivaltest'` (13/13). Both animal tests check the three bars including exact food drain, and the pig test checks swimming needs. The seeded pursuit runs under `--mission=pig --missiontest`.
- Stage one full suite passed 127/127 in 9m29s with `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`.

## Left

- Eating, drinking, clicks, poses and visual checks.
