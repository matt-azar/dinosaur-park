# Standalone Zig entity lifetimes

Status: done

## Done

Codex@cloud-35d9 claimed item-61 in `b8dabb50`. `2ff4cdd1`, `8d5e2eac` and `e395c892` link kernel rows to generation-checked handles. The population subagent implemented the registry and capture. `f92c104d` validates groups, unloads passengers and rejects unsafe transfers. `ded99fb7` records the real residents. `fa27ddca` releases depleted dinosaur carcasses and invalidates references after feeding.

## Measured

Demo loaded 368 resident records and showcase 449. A 50,000-operation registry stress test took 250 checkpoints. A million-tick run exposed 30 exhausted records that stayed occupied. The corrected program cleaned up the old save in one step, reloaded an empty dinosaur pool and continued normally.

## Choices made

Keep the game's lowest-free-slot order and combine it with typed generations. Resolve passenger transfers before changing the carrier. Complete all movement and feeding work before freeing a dinosaur, clearing its links and making the slot available for reuse.

## Tests

Clean import, 18/18 quick and 5/5 focused. Tests cover party holes, transport, health and cargo constraints, stale IDs, stored generations, births and removals. An expiry test found four records where two should remain, then passed with the fix. Real parks also survived a guest removal, save and reload. Full game suite 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

The standalone world owns resident identity and typed state. Staff and vehicle controllers, scheduling and new visitor purchasing decisions still run in the game.
