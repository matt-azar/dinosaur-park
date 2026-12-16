# Standalone guest movement

Status: done

## Done

Codex@cloud-35d9 claimed item-57 in `fd54d806`. `0bfb64dc` is the first step. I enabled guest and animal rows, spatial indexing and the three guest passes on owned storage. `d2c3b1cc` and `89248e65` capture and check real batches. `a8f978dd` keeps eligible groups walking. `540d5100` checks both group links. Guest movement and routing subagents worked on these passes.

## Measured

351 rows per park, 200 followers each. All 203,580 field comparisons and all 2,600 needs and 1,507 movement event pairs matched over two 60-tick replays. The two 1,200-step autonomous tests started 441 and 398 new walks and matched across a reload halfway through.

## Choices made

Keep verification on the same inputs as the game. Only autonomous runs assign new destinations using the map's guest links. The game still owns facility, purchasing and boarding decisions.

## Tests

Clean import and 18/18 quick. Tests cover holes, groups, crowd, traffic, route changes, malformed input, blocked paths and resume. The worker pool follows under item-63. Full game suite 128/128 with two jobs. Verification c087cd8cf8d20e70 (baseline 8d452274706c5b2f).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

No movement work pending. Vehicle and visitor decisions remain outside the scope of this batch.
