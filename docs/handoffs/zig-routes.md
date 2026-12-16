# Standalone pathfinding

Status: done

## Done

Codex@cloud-35d9 claimed item-58 in `aeefd299`. `abcfa5e5` is the first step. I switched the production search scratch memory to the selected host. `d2b02de0`, `57a03692` and `89248e65` expose fresh searches and check route probes. The routing subagent wrote the tests and probe comparison.

## Measured

All 432 queries agreed on route cells, cost and expanded count. Each park had 201 paths with movement, nine unreachable destinations and six stationary queries.

## Choices made

Call the shared search and own one scratch buffer per park and worker. Rebuild stale region data before dinosaur searches and release scratch before replacing a park.

## Tests

Clean import, 18/18 quick and 2/2 focused terrain and native showcase checks. Seven path tests include edits to barriers, malformed endpoints and loading another park at the same address. Full game suite 128/128 with two jobs. Verification c087cd8cf8d20e70 (baseline 8d452274706c5b2f).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

No pathfinding work pending. `engine/run.sh route` documents the three modes.
