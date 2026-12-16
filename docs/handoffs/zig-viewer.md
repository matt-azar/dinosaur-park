# Standalone Zig park viewer with SDL3 GPU

Status: done

## Done

Codex@cloud-35d9 claimed item-64 in `517899c5`. `cecf4696` and `f2c1c1f0` prepare SDL3, compile shaders and draw meshes. The renderer subagent tested the GPU backend. The scenery subagent measured the scene placements. `4989e9ec`, `3b189ff2` and `ded99fb7` connect the real map, scenery, residents and time controls. `dc56dc47` keeps the viewer's synthetic frames and checkpoint clock aligned.

## Measured

The maps have 4,192 and 2,878 scenery placements and built 527,175 and 405,086 static triangles. Offscreen checks at 800 × 450 measured visible residents, movement, overlay and camera changes. The hidden swapchain resized to 736 × 464. A 2,000-guest park also rendered and returned an identical state to the CLI.

## Choices made

Use SDL3 GPU with Vulkan and optional software checks. Keep the CLI independent of SDL and shaders. Build terrain with the native mesher and procedural geometry from real placements, animal dimensions and poses. The viewer observes the same simulation and writes the same format.

## Tests

Clean import, 18/18 quick and 5/5 focused. All 98 standalone tests passed. Shader compilation, software Vulkan, validation layer, camera controls, time controls, hidden resize, and complete save comparisons passed. The Linux package also ran with its own copies of SDL3 and sndio from a directory containing spaces. The viewer also checked the empty dinosaur pool from an earlier run. Full game suite 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The following lines are identical before and after. The 4,000-tick check ran at 30 and 144 FPS. The 2,000-tick showcase and reserve checks ran with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

Real GPU performance, visible desktop interaction and visual acceptance need local testing. The prototype approximates parked vehicle headings and uses procedural models. See `engine/README.md` for setup and controls.
