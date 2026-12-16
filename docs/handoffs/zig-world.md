# Standalone Zig world

Status: done

## Done

Codex@cloud-35d9 claimed item-56 in `57c3476f`. `91cab819` is the first step. The storage subagent added owned packed arrays with a host switch. I moved the old guest walk off the zeroed map and checked the archive again. `11925d9c`, `a0115807`, `57a03692` and `89248e65` separate live scene lookups from the CLI, read the settled map and verify real exports. The map subagent prepared the capture and loader.

## Measured

All 71 demo and 75 showcase probes matched on the 256- and 192-cell maps. Two independent exports per park gave identical bytes. The old guest walk still matched 40,716 fields and all route cursors.

## Choices made

Use the shared map with an owned allocation backend. A capture records inputs, and loading rebuilds the derived tables. Keep generated data outside the game project.

## Tests

Clean Godot import, 18/18 quick, 2/2 focused terrain and showcase, 29/29 initial standalone checks. A static Linux build without Godot sources opened only the capture during a file trace. Full game suite 128/128 with two jobs. Verification c087cd8cf8d20e70 (baseline 8d452274706c5b2f).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

No map work pending. See the later standalone items and `engine/README.md` for the complete park simulator.
