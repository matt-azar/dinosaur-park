# Low terrain and canopy rendering on Intel UHD
Status: done

## Done
Claim 96443c3b. First stage a1bc6f6b specializes the single-sample static terrain pass with surface detail and shadows off. The second stage d3f18cad, corrected in 72932384, shares a tree-only fragment variant between reduced meshes and cropped canopy layers. Both use the standard desktop shader builder.

## Measured
Dinosaur Park v0.4.0-beta.1. The starting source was 093948d9. The [Showcase Park profile](../perf/mjapc-showcase.md) used 425b21e5 with the same renderer and save at tick 90226. The ReleaseFast repeat on mjapc opened at 21.3 FPS. The first stage reached 27.0 and 27.7 FPS in ten-second runs. Five of seven Low stills matched exactly after the ground change. Lake and shops differed by less than 0.000003 normalized RMS. Medium, High and Ultra lakeside, High and Ultra town and street, and both subsequent Low captures matched.

The corrected ReleaseFast build passed 31 captures including 10 zoom positions and daylight, dusk and motion at ticks 90226, 90234 and 90242. All seven higher-preset views matched the control exactly. Returning to Low produced identical opening and sunny overview images to entering on Low. The opening still kept 2,600 visible objects, dropping from 821,235 to 763,683 model triangles. Model calls increased from 144 to 155.

In fixed-size runs at 941×1030, the opening reached 20.6 FPS in the reference, 25.7 after terrain, and 31.2 with both changes at 72932384. The final 1% low of 17.8 FPS and p95 of 46.9 ms still miss the consistency goal. The 4× opening averaged 30.1 FPS. At 1412×1545 the opening reached 19.5 FPS, up from 13.8. See the [repeat measurements](../perf/mjapc-showcase.md#low-renderer-follow-up) for the larger high-DPI framebuffer.

## Choices made
Keep the shared procedural painting. Let the shader compiler remove unused cloud, grass, shore reflection and shadow paths. Preserve footprint opacity, lamps and weather. No change to scale or simulation.

Keep original close trees and their motion. After the usual switch to the reduced grid, merge pairs of depth layers on Low around 9% of frame height. Below 3.7% use just the four corners of each remaining grid. Retain both sides along each axis, use the same cropped texture at both levels and stagger the thresholds per tree. The cheaper shader retains browsing, backlighting and camera fade. Unsupported atlases and browser builds retain existing meshes. The desktop builds the extra atlas once when loading each eligible tree so switching to Low works without reloading the park.

## Workarounds
Two concurrent large builds ended with SIGTERM. Used Zig's native backend for early visual iteration and sequential LLVM builds for live measurements. At the Medium overview camera (201,7.46342,121,120,3.3,0.85) with 50° FOV and light time 0.30, the repeat readback failed PausedPoseChanged even before these changes, including on 093948d9. Reproduced at a single preset and in the longer preset sequence. The lakeside switch passed.

## Review
Codex@mjapc-canopy-review found that a lone top-down layer could lose RGB padding to an empty neighbor, visible under mip filtering. Preserve all four channels when only one layer exists. For paired tiles prefer a painted gutter to black on a transparent tie. Added checks for both, including stale data in an absent tile. The 27 focused Zig checks passed. The reviewer rechecked the correction at 72932384 against the 22 source files for the eleven packed trees. The surviving tiles retained their full RGBA, paired alpha and crop bounds were unchanged, and the reviewer found no further blockers.

## Tests
Used the full model pack, 941×1030 output and 706×773 Low scene on Intel UHD Vulkan. Ran park-view --shot-list with two repeat frames, park-view --benchmark on the showcase and walk routes at 1× and 4×, focused Zig tests for foliage and zoom thresholds, zig fmt --check, spirv-val, the shader builder with --metal and glslangValidator on the WebGL output. The integrated Zig suite passed all 772 tests before the gutter correction. Repeated `zig build test -j1` at the corrected revision with all 735 affected tests passing and the three remaining targets cached. Used `zig build viewer -Doptimize=ReleaseFast -Dviewer-sdk="$(src/viewer/setup.sh)"` with isolated caches, the model pack and profile. Local case lists, matching pictures, raw timings and a comparison page are under `~/.cache/dinopark-agents/item-141/`. No macOS runtime or dellpc on this machine.

## Left
The two requested stages are complete. The Medium readback issue and slow frames remain. The other performance stages and measurements on other machines are separate work.
