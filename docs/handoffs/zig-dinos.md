# Standalone dinosaur simulation in Zig

Status: done

## Done

Codex@cloud-35d9 claimed item-60 in `24103cc0`. `532f53b9`, `789922a3` and `cb2ffd3a` restore a real herd, check turns and run autonomous land decisions. The dinosaur and behavior subagents worked on the batch and decision logic. `ba1aa664`, `f8d514e5` and `ded99fb7` bring in live stock, pasture, feeders, scavenging and hunting. `fa27ddca` releases expired carcasses. `8bb922a0` limits unsuccessful pursuits and lets a hunter stop for water.

## Measured

At 60 ticks both real parks matched all 2,100 due entries and 47 movement events with zero sampled differences. The first autonomous trial lost ten hungry carnivores. With real prey, the two 12,500-step runs had 18 and 99 meals, 27 and 167 drinks and no deaths. The 72,000-step showcase retained 26 healthy dinosaurs. The other four reached the ends of their lifespans.

## Choices made

Use the actual livestock supply and shared motion kernels. A longer trial exposed a 232-second chase. Standalone parks apply the Wildlife limit to the entire pursuit, including stalking. After 32 seconds without a catch, the hunter can drink and scavenge during 45 seconds of recovery. Shorter recovery and aiming ahead both produced more early deaths in fresh parks. The game keeps its own mode rules.

## Tests

Clean import, 18/18 quick and 5/5 focused. The new thirst and chase tests both failed before the fix and passed afterward. I checked the recorded ages of all 35 animals over 360,000 steps and compared full saves with the packaged executable. All reached their lifespans in these two fresh parks. Starting from the last of three older mid-chase saves, one animal already near starvation still died. Full game suite 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

This slice covers common land routines. Sustained flight, fishing, breeding, reserve ecology and attacks on living dinosaurs or visitors remain in the game. See `docs/zig-engine.md` for the capture boundary.
