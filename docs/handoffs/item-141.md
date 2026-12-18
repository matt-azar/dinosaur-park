# Low terrain and canopy rendering on Intel UHD
Status: open

## Done
Claim 96443c3b. First stage specializes the single-sample static terrain pass with surface detail and shadows off. The existing pipeline stays available for the rest of the presets, Custom settings and the model-free viewer.

## Measured
Dinosaur Park v0.4.0-beta.1 at 093948d9 is the source baseline. Use the [Showcase Park profile](../perf/mjapc-showcase.md) and identical save on mjapc. Five of seven Low stills were pixel identical after the ground change. Lake and shops differed by less than 0.000003 normalized RMS. Medium, High and Ultra lakeside and the subsequent Low overview matched exactly.

## Choices made
Keep the same shared procedural painting. Let the shader compiler remove unused cloud, grass, shore reflection and shadow paths. Preserve the separate footprint opacity and lamp uniforms. No change to scale or simulation.

## Workarounds
Two simultaneous large builds ended with SIGTERM. Used Zig's native backend for visual iteration and separate LLVM builds for live measurements. A preliminary Medium overview after seven Low shots failed PausedPoseChanged on the old profiling build (425b21e5). A separate lakeside preset sequence passed.

## Tests
Used the full model pack and 941×1030, two repeated frames per view, on the Intel UHD Vulkan device. Ran park-view --shot-list with the Low cameras and preset sequence, spirv-val and the shader builder with --metal. No macOS runtime on this machine.

## Left
Benchmark each stage, finish distant foliage, verify images and obtain focused review.
