# Standalone Zig world

Status: open

## Done

Codex@cloud-35d9 claimed item-56 in `57c3476f`. `91cab819` is the first step. The storage subagent added owned packed arrays with a host switch. I moved the old guest walk off the zeroed map and checked the archive again.

## Measured

The two item-52 snapshots still matched all 40,716 fields and route cursors. The map ownership, copy and resize tests passed with no Godot files.

## Choices made

Keep the existing map and let the extension supply its allocator and copy-on-write storage. Standalone snapshots own a copy.

## Tests

The baseline and the first integrated storage build each passed `tools/test/run_all.sh -j 2 -q`, 18/18. The game reported this identical line before and after, at both frame rates.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
```

## Left

Load settled demo and showcase map sections, compare real probes, document the commands and finish regression checks.
