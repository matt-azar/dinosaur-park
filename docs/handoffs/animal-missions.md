# Animal missions
Status: done

Codex@dellpc · item-31 · 2026-12-15

## Done

- 4326a50 and ad9dbb7 claimed the work and the kernel version.
- 5885f93 starts animal missions in third person, shares the owner's survival bars and pursues a swimming pig. The controlled row owns the three values. AnimalKernel 12 leaves needs on that row to Survival and steps the played dinosaur every tick. The shared chase replaces the special pig check for swimmers.

- 2f20238 added the click through Keys and Player.use_held, shared bite and tusk contact, rooting, scavenging, fruit, feeding and drinking. Reused the hunt model through a played subclass so a miss gets the same bite. The stock shader drives the shoulders and snout on the rise. First person follows the head motion through the existing camera target.

## Measured

- Before any change, the seed-24 pig mission spawned at (64, 8). Its five Deinosuchus were 77, 173, 84, 119 and 138 meters away. The four Spinosaurus and the other 23 carnivores were also present. Hunter hunger started at Wildlife.OPPORTUNE (0.25). One pig is under the reserve's respite count of 10, though population defaults to 10 before the daily count. The problem reproduced independently of the count. At sea cell (64, 74) a hunter 6.01 meters away passed within 2.84 meters without targeting the pig in 105 ticks. The pig had no valid land region and the 18-meter exception ran only for hunters already in the water.
- Seed 24 had no freshwater banks on the starting land. Seed 8 has 164 bank cells and three ponds. From (83, 84) in the lake a mission hunter started beyond 18 meters, pursued the pig into the water and closed to 8 meters in 79 ticks. No hunter was moved or made hungrier.
- Budget for player control is one body per tick, no new mesh or draw batch. The original Low opening views at frame 90 reported pig 115 draws and 204k triangles, rex 101 draws and 166k triangles. The final views reported pig 131 draws and 299k triangles, rex 116 draws and 269k triangles. The camera and island both change, so these are scene counts only.
- Headless at 60 fixed fps with `--missionlook --framecost=600` on dellpc, the pig scene averaged 1.99 ms per frame (1.02 ms for animals including drawing), the rex scene 1.17 ms (0.23 ms for animals).
- Ordinary reserve checksum before and after (`--reserve --stock --speed=4 --ticks=1500 --unlocked`). No controlled animal, so no change expected.

```text
TICKS 1500 reserve males=35 herds=16/612 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1981922340 staff=0,0,0,0,0,0,0,0,0,0 grass=1682.50 gardens=0 manager=/0 park=3897766048 weather=1826301293 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=811482532 litter=682983607 pack=806550401 livestock=1409237854 animals=1705930848 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=49147.7 needs=923.02 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
TICKS 1500 reserve males=35 herds=16/612 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1981922340 staff=0,0,0,0,0,0,0,0,0,0 grass=1682.50 gardens=0 manager=/0 park=3897766048 weather=1826301293 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=811482532 litter=682983607 pack=806550401 livestock=1409237854 animals=1705930848 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=49147.7 needs=923.02 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
```

## Choices made

- Both animal missions use 128 cells and seed 8 for accessible fresh water. The goal and time rules stay the same. V switches views. The preview defaults to third person too, with `--animalview=first` available.
- The owner and animals share hunger and thirst progression, cumulative starvation and dehydration, and healing. The HUD reads normalized values from the current body. The pig has 70 health, 720 seconds each for food and water, 960 and 480 seconds of damage to die if empty, and 480 seconds for a full recovery under 80% hunger and thirst. The Tyrannosaurus uses its species and size, 960 and 650 seconds for food and water, 720 and 90 seconds of damage and a 240-second recovery below 70%.
- A swimming pig uses the owner's 22/45 meter detection without human stance modifiers. Dry land keeps normal stock selection. The separate mission owner remains independent.
- The first shoreline view clipped trees. The pig starts at (62, 24) and the Tyrannosaurus at (64, 32). Three Thescelosaurus give the latter prey because the owner was the only target and catching him ends the mission. Existing times stay on record across the island change.
- Left click or G starts one attack. Contact checks the forward 120 degrees at 34% of the cycle. The 1.12-second bite applies 60% of a cycle of hunting damage (53.76 at full growth). The 0.8-second gore applies a cycle of defensive damage (4.8). Both reuse the rifle marker and sound.
- X takes a two-second mouthful, repeated while held. The pig tries reachable fruit first, then scavenging under the herd's safety rules, then pasture. The Tyrannosaurus takes meat from a nearby carcass at the hunting rate. F or T starts a 1.2-second drink and checks for fresh water again at the end. A step or attack interrupts either motion.

## Tests

- Baseline `tools/test/run_all.sh -q -j 3` passed 18/18. Built with `native/build.sh`, imported with `godot --headless --path . --import`, ran quick again (18/18) and `tools/test/run_all.sh -j 3 -k 'animaltest|playastest|pigtest|missiontest|swimprey|keytest|menutest|survivaltest'` (13/13). Both animal tests check the three bars including exact food drain, and the pig test checks swimming needs. The seeded pursuit runs under `--mission=pig --missiontest`.
- Stage one full suite passed 127/127 in 9m29s with `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`.
- Both `--playastest` runs passed headless and on the GTX 1660 Ti. They exercise a short mouse press, wind-up, contact, recovery, eating and drinking. The pig also checks fruit, pasture and rejecting seawater. Inspected the third-person openings and action frames. Local pictures are in `~/.cache/dinopark-agents/shots/item-31/` including `before-after.jpg` and `side.jpg`.

- Final import had no errors. Quick passed 18/18, focused tests 15/15 (both animals, missions, controls, menu, camp, wild and swimmers), full suite 127/127 in 9m44s. The final tickreserve line matched the baseline exactly.

## Left

- No outstanding implementation work. Checks used scripted input and captured frames. A human playthrough could assess the feel of the two attacks.
