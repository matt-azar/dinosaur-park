# Standalone simulation clock

Status: done

## Done

Codex@cloud-35d9 claimed item-59 in `81536db3`. `11cbc060` is the first step. The clock subagent implemented exact steps and the 15 Hz frame accumulator with pause and resume. `57a03692` and `e395c892` connect the clock to exact and paced park simulation.

## Measured

Five clock tests cover 63,180 frame boundaries. Both parks reached the same state in 300 exact ticks and at all nine combinations of 30, 60 and 144 FPS and speeds 1, 2 and 4.

## Choices made

Accumulate billionths of a tick and apply the game's eight-tick frame limit. Keep exact stepping independent of pause and frame timing.

## Tests

Clock tests include stalls, pause, resume, changing speeds and overflow. The 18/18 quick suite passed. Item-62 persists the accumulator, speed and pause flag across process restarts. Full game suite 128/128 with two jobs. Verification c087cd8cf8d20e70 (baseline 8d452274706c5b2f).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

No clock work pending. The SDL3 viewer in item-64 uses the same frame and step functions.
