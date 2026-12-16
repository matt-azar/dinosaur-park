# Standalone Zig save and resume

Status: done

## Done

Codex@cloud-35d9 claimed item-62 in `e8009e9f`. `a3b261d0` adds a versioned save format. `e395c892` integrates saving, inspection, verification and resume into the CLI. `53eb9f16` compares saved state across processes. `dc56dc47` shares synthetic frame timing between hosts and tests complete viewer and CLI checkpoints.

## Measured

Both parks produced identical files at 12,500 and 72,000 ticks across restarts at 2,937 and 58,143 respectively. In showcase, one million uninterrupted steps matched a run with ten restarts. A paused save advanced in the viewer, then in the CLI, matched direct stepping at 15 and 300 ticks. Both million-step save files have SHA-256 `ba148b80b54a6b1c689bc0f459691504371db42dd568f327ca880fb994751f6c`.

## Choices made

Save the immutable map and scenery, clock and all live state in DPSAVE01. Exclude references, paths to assets and process pointers. Write and synchronize a temporary file and publish it without replacing an existing name. Compare whole files because a simulation digest alone missed 20 ns of extra synthetic frame time.

## Tests

Clean import, 18/18 quick, 5/5 focused. A save with phase 999,999,995 exposed an extra tick in the offscreen check. The fix preserved its phase and every byte. Standalone tests and `engine/check.sh --viewer` exercise pause, resume, damage detection, unsupported input, stale handles, existing files and restarts with different thread counts. In eight groups of four simultaneous saves to one name, only one write per group succeeded. All eight winners matched a repeat run and no temporary files remained. Full game suite 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

The format is for standalone captures and saves. Godot player saves stay separate. Use trusted input because a checksum cannot authenticate a file.
