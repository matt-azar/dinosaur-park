# Showcase Park on Intel UHD · Distant scenery and terrain

Dinosaur Park v0.4.0-beta.1 on mjapc, December 17, 2026. This follows the [Low ground and canopy changes](mjapc-showcase.md#low-renderer-follow-up).

## Work submitted

The opening retained 2,600 visible objects with no missing assets. The terrain count below includes bridges, sea and sky. The separate meadow is disabled on Low. These are fixed cameras at tick 90,226. The moving benchmark changes the camera and the park after the initial warm-up.

| Camera | Model triangles before | After d0c084a7 | Model draws before → after | Ground + water before | 32-cell chunks | 16-cell chunks | Ground + water draws at 16 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening | 763,683 | 579,029 | 155 → 155 | 106,129 | 57,143 | 45,285 | 21 |
| Town | 864,925 | 667,963 | 140 → 140 | 106,129 | 62,425 | 52,135 | 20 |
| Sunny overview | 445,432 | 335,140 | 119 → 132 | 106,129 | 41,113 | 24,705 | 17 |
| Lakeside | 230,593 | 221,825 | 56 → 60 | 106,129 | 21,521 | 13,329 | 10 |
| Street | 389,744 | 314,221 | 134 → 140 | 106,129 | 33,863 | 21,345 | 13 |
| Shops | 168,965 | 168,965 | 70 → 70 | 106,129 | 20,165 | 11,133 | 6 |

The 16-cell opening draws 38,913 ground and 6,372 water triangles. It issues 12 and 9 draws respectively. At 32 cells the same view costs 48,129 and 9,014 triangles in 6 and 5 draws. Six of seven Low images matched exactly between chunk sizes. The shop image differed by 0.000002 normalized RMS. There is no distance simplification of the terrain surface.

The first trial of the smallest meshes reduced the opening to 532,981 model triangles but broke some fence lines and lost pad markings. Keep the previous landing pad levels and limit panel simplification to end caps. Reducing the allowed building error from 0.24 to 0.18 m also helped. The d0c084a7 bake added 68 rigid lists while preserving the original 80 entries byte for byte. In the 31-view scenery comparison, all visibility counts matched, all seven higher-preset captures were identical, and the normalized RMS difference for Low peaked at 0.0193 in the zoom series. The opening difference was 0.00823.

An independent graphics review found gaps in the uprights of the viewing tower. Keep the viewing tower, camp tower and viewing platform on their previous levels and omit six unused prop levels. The resulting bake adds 59 far lists. At ba47f001 the High street view changed three pixels between paused frames. A draw probe reproduced the issue with unculled land. Restoring the single reflection draw alone matched the original High and Ultra street captures byte for byte. Keep water culling on the Low ground shader.

## Editing

The desktop path keeps CPU copies of chunk vertices and tint between map edits. Showcase Park uses about 12.1 MiB for these vertices, plus 146 KiB of tint and small per-chunk tables. Each refresh still checks input neighborhoods, assembles the packed arrays and handles the separate meadow and minimap. A growing mesh can require a full GPU allocation.

In the viewer edit test, paving cell (64, 7) on the 128-cell sandbox changed 2,575 rendered pixels. An SDL copy trace showed 122,880 bytes of terrain data for two neighboring chunks. The unpartitioned section and shifted water added 7,226,880 bytes. Both writes targeted the original 11,160,120-byte vertex buffer. The simulator and viewer saves matched. A separate 33-cell test changed a shared corner, a road and a bridge. Four of nine chunks changed and the land and water vertices matched a cold rebuild byte for byte.

## Method

Linux x86-64, i7-10510U, Intel UHD CML GT2, i915, Mesa 26.3.1, AC power and performance energy preference. Use the same 72932384 source tree for each timing build, adding only the relevant renderer files and embedded scenery. This keeps simultaneous 0.3.1 parity work out of the comparison. The live dev viewer and tests are checked separately. Use Zig 0.17.1 ReleaseFast, the owner model pack (SHA-256 prefix `a827edb7d478da72`) and identical isolated Showcase Park checkpoint (`e960b33b288b1ab8`). It starts with 212 guests, 65 staff, 30 dinosaurs, eight livestock and 13 vehicles. Audio is muted.

Use immediate presentation, one simulation worker and two seconds of warm-up. A process-local SDL wrapper fixes the physical framebuffer by clearing the resizable and high-density flags. Low still renders 706 × 773 for a 941 × 1030 output. Draw interception counts submitted primitives without suppressing draws. Estimate game GPU ms by multiplying the mean frame interval by the process's i915 render-engine time fraction, sampled from DRM fdinfo at 200 ms intervals. This includes GPU work across the whole frame. Changes in clock rate and desktop load can affect comparisons. The CSV draw and submit column includes waiting for the GPU.
