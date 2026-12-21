# Showcase Park on Intel UHD · Distant scenery and terrain

Renderer: the **standalone SDL3 viewer** (`src/view.zig`, Vulkan on Mesa), 0.4.0-beta.1, item-143. These figures do not describe the Godot 0.5.0 frontend.

Dinosaur Park v0.4.0-beta.1 on mjapc, December 17, 2026. This follows the [Low ground and canopy changes](mjapc-showcase.md#low-renderer-follow-up).

## Live results at 941 × 1030

**The opening rose from 32.3 to 36.3 FPS on Low.** Estimated GPU work fell from 24.6 to 22.4 ms per frame. The slowest 1% improved from 14.8 to 17.5 FPS. The two changes clear the 35 FPS average and 24 ms GPU targets here. **Frame consistency still misses the 25 FPS target for the slowest 1%.** In the two opening samples 104 of 733 frames exceeded 33.33 ms, down from 140 of 651. The normal-speed shops and walk both improved in average FPS but had slightly worse 1% lows.

Arrows compare the previous Low renderer with the corrected result. The stage 3 column is the intermediate build before the review corrections. GPU time is an estimate. The frame budget is 33.33 ms.

| Route | Speed | Before FPS | Stage 3 FPS | Final FPS | 1% low FPS | p95 ms | GPU ms | Over 33.33 ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Overview | 1× | 32.3 | 36.2 | 36.3 | 14.8 → 17.5 | 51.9 → 46.1 | 24.6 → 22.4 | 21.5% → 14.2% |
| Lakeside | 1× | 45.5 | 45.8 | 54.8 | 22.8 → 26.7 | 35.5 → 29.0 | 16.9 → 14.8 | 8.4% → 1.7% |
| Shops | 1× | 53.2 | 53.6 | 58.1 | 27.9 → 26.3 | 30.2 → 29.4 | 14.3 → 13.2 | 1.9% → 1.5% |
| Walk | 1× | 56.1 | 56.5 | 58.1 | 28.3 → 27.0 | 29.6 → 29.9 | 13.8 → 12.6 | 0.9% → 1.6% |
| Overview | 4× | 31.7 | 33.2 | 36.6 | 18.0 → 19.4 | 49.9 → 44.3 | 24.6 → 22.1 | 24.4% → 15.1% |
| Lakeside | 4× | 45.3 | 48.1 | 53.6 | 20.3 → 23.9 | 37.0 → 31.0 | 16.6 → 14.7 | 9.6% → 2.9% |
| Shops | 4× | 49.5 | 53.5 | 58.1 | 23.7 → 24.3 | 32.4 → 30.2 | 14.5 → 13.3 | 3.2% → 2.2% |
| Walk | 4× | 67.4 | 64.7 | 69.6 | 28.5 → 34.0 | 25.1 → 24.1 | 12.2 → 11.1 | 1.0% → 0.0% |

The two runs of the opening were 32.9 and 31.8 FPS before, 37.3 and 35.1 after stage 3, and 35.7 and 37.0 in the corrected build. The mean submission interval fell from 30.76 to 27.35 ms. Mean main-thread CPU time moved from 2.90 to 3.14 ms. Average GPU clocks were 946, 955 and 944 MHz respectively. The opening benefited mainly from the distant meshes. The lakeside view gained the most from terrain culling. On the 1× walk the final renderer averaged 7,609 land and 207.5 water triangles, compared with 80,897 and 25,232 before. All three walkers covered the same 19.15 m.

## Larger output at 1412 × 1545

**The larger opening still delivers about 20 FPS.** Low draws a 1059 × 1159 scene at this output size. Two short pairs gave 20.1 and 20.0 FPS before, 19.0 and 17.8 after. The longer repeat gave 20.2 before and 21.5 after. Pooling all three gives the following results.

| Camera | Average FPS | 1% low FPS | p95 ms | Estimated GPU ms |
| --- | ---: | ---: | ---: | ---: |
| Opening | 20.1 → 19.9 | 11.1 → 9.0 | 79.4 → 80.6 | 40.3 → 37.0 |
| Lakeside | 26.6 → 28.4 | 14.7 → 14.8 | 58.2 → 56.5 | 30.4 → 27.6 |
| Shops | 30.5 → 32.1 | 16.2 → 17.1 | 52.3 → 49.6 | 25.3 → 24.3 |

The game's render-engine share in the opening fell from about 82% to 75% at similar mean GPU clocks (955 and 957 MHz). The average wait for a swapchain image was 45.8 and 46.1 ms. This wait overlaps GPU work. The measurements cannot assign the difference to a single cause. In a separate offscreen check of this fixed opening with the HUD, the mean times for 60 paused frames were 55.6 ms before, 47.1 ms after stage 3 and 38.4 ms after both changes. That check waits on a GPU fence after each draw and omits live simulation and presentation. Even the reduced estimated GPU time in the live opening exceeds the full 33.33 ms budget.

## Isolating terrain culling

For three separate eight-second pairs, hold the scenery bake constant at the stage 3 version. Each entry is FPS before and after turning on chunk culling. Run the second pair in reverse order. The last pair checks the result after a clock dip in the second opening.

| Camera | First pair | Reverse pair | Third pair | Pooled GPU ms |
| --- | ---: | ---: | ---: | ---: |
| Opening | 36.4 → 35.0 | 37.3 → 26.5 | 35.2 → 36.4 | 22.0 → 23.7 |
| Lakeside | 42.5 → 38.1 | 47.7 → 53.0 | 49.0 → 55.7 | 16.5 → 15.8 |
| Shops | 54.8 → 56.0 | 54.5 → 61.6 | 52.4 → 56.9 | 14.6 → 13.4 |

The shop improvement repeated in every pair. The opening had no reliable gain from culling alone. In the reverse pair the GPU averaged 974 MHz before and 704 MHz with culling. In the third pair it averaged 964 and 973 MHz, with estimated GPU time moving from 22.1 to 21.2 ms. The first lakeside pair also ran at different clocks, 891 and 697 MHz. Retain all samples, including both clock dips. This is a shared desktop and the paired results cannot establish a fixed time saving per triangle.

## Work submitted

The opening retained 2,600 visible objects with no missing assets. The terrain count below includes bridges, sea and sky. The separate meadow is disabled on Low. These are fixed cameras at tick 90,226. The ground counts come from the chunk-size trials and were rechecked on the final build for 16 cells. The moving benchmark changes the camera and the park after the initial warm-up.

| Camera | Model triangles before | After 9e4a173e | Model draws before → after | Ground + water before | 32-cell chunks | 16-cell chunks | Ground + water draws at 16 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening | 763,683 | 599,142 | 155 → 155 | 106,129 | 57,143 | 45,285 | 21 |
| Town | 864,925 | 688,666 | 140 → 140 | 106,129 | 62,425 | 52,135 | 20 |
| Sunny overview | 445,432 | 349,353 | 119 → 130 | 106,129 | 41,113 | 24,705 | 17 |
| Lakeside | 230,593 | 222,415 | 56 → 58 | 106,129 | 21,521 | 13,329 | 10 |
| Street | 389,744 | 324,251 | 134 → 140 | 106,129 | 33,863 | 21,345 | 13 |
| Shops | 168,965 | 168,965 | 70 → 70 | 106,129 | 20,165 | 11,133 | 6 |

The 16-cell opening draws 38,913 ground and 6,372 water triangles. It issues 12 and 9 draws respectively. At 32 cells the same view costs 48,129 and 9,014 triangles in 6 and 5 draws. Six of seven Low images matched exactly between chunk sizes. The shop image differed by 0.000002 normalized RMS. There is no distance simplification of the terrain surface.

The opening submitted 21.5% fewer model triangles and 57.3% fewer ground and water triangles. The lake and street models also got cheaper, while the shops kept all the original model detail. Mixed near and far instances can add draws. The higher-end presets retain the earlier scenery geometry.

## Image checks

The first trial of the smallest meshes reduced the opening to 532,981 model triangles but broke some fence lines and lost pad markings. Keep the previous landing pad levels and limit panel simplification to end caps. Reducing the allowed building error from 0.24 to 0.18 m also helped. The intermediate d0c084a7 bake added 68 rigid lists.

An independent graphics review found gaps in the uprights of the viewing tower. Keep the viewing tower, camp tower and viewing platform on their previous levels and omit six unused prop levels. The resulting bake adds 59 far lists. At ba47f001 the High street view changed three pixels between paused frames. A draw probe reproduced the issue with unculled land. Restoring the single reflection draw alone matched the original High and Ultra street captures byte for byte. Keep water culling on the Low ground shader.

At 9e4a173e all 80 original mesh entries still matched byte for byte. The final 31-view comparison included a zoom sequence, night lighting, moving foliage and preset switches. All visibility counts matched with no asset failures. All seven Medium, High and Ultra captures matched the control pixel for pixel. The normalized RMS difference for Low peaked at 0.01704 in the zoom series. The opening difference was 0.00597. Repeating the High street frame and the other 30 views produced identical paused readbacks. These comparisons used mjapc. Timing High and Ultra on dellpc remains separate.

## Editing

The desktop path keeps CPU copies of chunk vertices and tint between map edits. Showcase Park uses about 12.1 MiB for these vertices, plus 146 KiB of tint and small per-chunk tables. Each refresh still checks input neighborhoods, assembles the packed arrays and handles the separate meadow and minimap. A growing mesh can require a full GPU allocation.

In the viewer edit test, paving cell (64, 7) on the 128-cell sandbox changed 2,575 rendered pixels. An SDL copy trace showed 122,880 bytes of terrain data for two neighboring chunks. The unpartitioned section and shifted water added 7,226,880 bytes. Both writes targeted the original 11,160,120-byte vertex buffer. The simulator and viewer saves matched. A separate 33-cell test changed a shared corner, a road and a bridge. Four of nine chunks changed and the land and water vertices matched a cold rebuild byte for byte.

## Method

Linux x86-64, i7-10510U, Intel UHD CML GT2, i915, Mesa 26.3.1, AC power and performance energy preference. Use the same 72932384 source tree for each timing build, adding only the relevant renderer files and embedded scenery. This keeps simultaneous 0.3.1 parity work out of the comparison. The live dev viewer and tests are checked separately. Use Zig 0.17.1 ReleaseFast, the owner model pack (SHA-256 prefix `a827edb7d478da72`) and identical isolated Showcase Park checkpoint (`e960b33b288b1ab8`). It starts with 212 guests, 65 staff, 30 dinosaurs, eight livestock and 13 vehicles. Audio is muted.

Use immediate presentation, one simulation worker and two seconds of warm-up. A process-local SDL wrapper fixes the physical framebuffer by clearing the resizable and high-density flags. Low still renders 706 × 773 for a 941 × 1030 output. Draw interception counts submitted primitives without suppressing draws. Estimate game GPU ms by multiplying the mean frame interval by the process's i915 render-engine time fraction, sampled from DRM fdinfo at 200 ms intervals. This includes GPU work across the whole frame. Changes in clock rate and desktop load can affect comparisons. The CSV draw and submit column includes waiting for the GPU.

Use `--route showcase` to start at the opening view. The separately named overview route has a different camera. Run each executable in a fresh process with the same source save and a new output path. The movement between the three successive cameras means later viewpoints can differ slightly in simulation tick. The 4× walking route covers more ground.

```sh
export PARK_MODELS=/path/to/models-owner.dp
"$viewer" --benchmark "$checkpoint" --quality low --mute --size 941x1030 \
    --route showcase --warmup 2 --speed 1 --seconds 10 --output "$out/showcase.csv"
"$viewer" --benchmark "$checkpoint" --quality low --mute --size 941x1030 \
    --route walk --warmup 2 --speed 1 --seconds 12 --output "$out/walk.csv"
```

For the 1× three-camera route, pool both runs per build. Divide total frames by total elapsed time for FPS. Calculate p95 from the pooled frame intervals and divide the number of frames in the slowest 1% (rounded down) by their total duration for 1% low FPS. Weight the GPU estimates by frame count. The walks and 4× measurements are single runs per build. The larger-output comparison pools two six-second runs in opposite order and a twelve-second repeat per camera. All 25,851 measured intervals in these tables were checked against the CSVs, with zero dropped simulation ticks.

The timing builds correspond to 72932384, d0c084a7 and 9e4a173e. The middle build is the actual stage 3 milestone, before correcting the thin supports. To measure chunk culling alone, also compare d0c084a7 against ba47f001 with the same 68-list bake. The subsequent water fix affects only the full shader. Run both sequences in forward and reverse order, then repeat the terrain-only pair once. Use seven seconds per showcase camera and ten seconds walking at 4×. The comparison uses active game windows, immediate presentation and warm shader caches. Live audio, other saves and long-term thermal behavior are outside this measurement.
