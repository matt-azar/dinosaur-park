# Standalone simulation clock

Status: open

## Done

Codex@cloud-35d9 claimed item-59 in `81536db3`. `11cbc060` is the first step. The clock subagent implemented exact steps and the 15 Hz frame accumulator with pause and resume.

## Measured

Five tests passed including 63,180 frame boundaries, all three speeds, stall capping, pause, resume and overflow.

## Choices made

Keep the fractional tick as an integer numerator over a billion and apply the game's eight-tick frame limit.

## Tests

The baseline and the first integrated storage build each passed `tools/test/run_all.sh -j 2 -q`, 18/18. The game reported this identical line before and after, at both frame rates.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
```

## Left

Integrate the guest simulation and compare equal lengths of game time at several frame rates. Finish regression checks.
