# Standalone Zig worker pool

Status: done

## Done

Codex@cloud-35d9 claimed item-63 in `5d6a3925`. The worker subagent built a native thread pool in a private source copy to keep the game test inputs stable. The CLI in `e395c892` can use the pool when available. `861381a2` integrates the worker pool. `53eb9f16` reports work split and checks threaded replays and restarts.

## Measured

The 2,000-guest park produced identical 1,500-step saves with 1, 2, 4, 8 and 16 threads and after a restart at step 733. At 8 and 16 threads the helpers ran 42,000 chunks and the caller 6,000. A 543-dinosaur, 543-stock stress run also matched across a restart.

## Choices made

Use the shared 256-row jobs. Give each active helper and the caller a first chunk, share remaining chunks, wait for all completions and combine events in row order. Standalone uses persistent Zig threads. The Godot extension retains its own pool.

## Tests

Clean import, 18/18 quick, 5/5 focused including jobtest and 50 repetitions of the worker checks. The final standalone build passed 98/98 tests. Both parks and the crowded capture matched serial and split runs in `engine/check.sh`. Debug and ReleaseSafe produced identical 300-step saves in all three captures. Full game suite 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

No worker work pending. Thread counts include the caller. The coverage establishes correctness and actual dispatch without a hardware speed claim.
