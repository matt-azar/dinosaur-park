# Live standalone showcase baseline

Status: done

## Done

Codex@dellpc, December 16. Added the [windowed benchmark](../../engine/README.md#measure-live-frame-rates) and ran the original scene with the model pack, Vulkan, SDL 3.4.22 and NVIDIA 620.85.02. The two close cameras use the showcase coordinates, so use that park when comparing builds.

## Measured

Showcase capture at tick 239, 351 guest rows, 30 dinosaurs, 56 staff, 12 vehicles. ReleaseSafe, four worker threads, 1×, full viewer detail. Peak RSS is process memory measured by getrusage, separate from graphics memory.

```text
PARK terrain=36864 water=12616 paths=1529 roads=2040 tracks=270 bridges=46 fences=650 gates=12 scenery=2878 static_triangles=109116
GPU NVIDIA GeForce GTX 1660 Ti
BENCH overview 932x1005 immediate frames=712 ticks=75 fps=142.2 p95_us=11884 p99_us=12713 worst_us=13604 over33ms=0
MODELS loaded=109 textures=140 failed=0 scenery=2878 fixed=4210 guests=345 staff=56 dinos=30 stock=28 vehicles=12 visible=2451 triangles=2797087 draws=272
BENCH lakeside 932x1005 immediate frames=1161 ticks=75 fps=232.0 p95_us=9860 p99_us=10291 worst_us=10947 over33ms=0
MODELS loaded=109 textures=140 failed=0 scenery=2878 fixed=4210 guests=345 staff=56 dinos=30 stock=28 vehicles=12 visible=750 triangles=862149 draws=114
BENCH shops 932x1005 immediate frames=1831 ticks=75 fps=366.0 p95_us=8342 p99_us=9294 worst_us=12195 over33ms=0
MODELS loaded=109 textures=140 failed=0 scenery=2878 fixed=4210 guests=345 staff=56 dinos=30 stock=27 vehicles=12 visible=103 triangles=143076 draws=78
Peak RSS KiB 1008204
```

## Choices made

Measure the visible window, including presentation, with warm-up per camera. A final GPU wait is included in throughput. Frame intervals measure submission pacing. Do not compare this to a paused picture or a different resolution. There is no Medium preset yet.

## Tests

Built with the system SDL headers and glslc, ran `engine/view.sh --benchmark showcase.park --threads 4 --models models.dp` via its compiled executable with the NVIDIA ICD. Two fixed-tick pictures passed repeated-pixel and world digest checks. See `~/.cache/dinopark-agents/shots/item-77/{before,ridge-before}.png` on dellpc.

## Left

Compare after item 98. Expand the route to first person and stress scenes in item 97.
