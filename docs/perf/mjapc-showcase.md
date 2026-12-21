# Showcase Park on mjapc · December 17, 2026

Renderer: the **standalone SDL3 viewer** (`src/view.zig`, Vulkan on Mesa), 0.4.0-beta.1. These figures do not describe the Godot 0.5.0 frontend. Items 139 (profile) and 141 (Low terrain and canopy shaders).

[Low renderer follow-up](#low-renderer-follow-up) covers the implemented shaders, tree meshes and repeat measurements.

**The opening is GPU-bound.** Model rendering and terrain shading dominate. The highest-value targets are distant foliage and a dedicated Low ground shader. A repeat with both ground and model surface quality compiled as Low improved the overview from 22–23 to 28 FPS.

Dinosaur Park v0.4.0-beta.1+g425b21e5, Linux x86-64, Zig 0.17.1 ReleaseFast, i7-10510U, Intel UHD Graphics CML GT2 (i915, Mesa 26.3.1), AC power, CPU energy preference performance. The goal is 30 FPS on Low, or 33.33 ms per frame.

## Live park

The opening overview missed the target on nearly every frame. On the same save the close cameras averaged above target but still had long frames.

| Camera | Frames | FPS | Slowest 1% FPS | Mean ms | p95 ms | p99 ms | Worst ms | Over budget |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening overview | 226 | 22.3 | 9.2 | 44.3 | 69.5 | 84.3 | 111.8 | 99% |
| Lakeside | 339 | 33.7 | 16.4 | 29.5 | 51.6 | 57.8 | 62.1 | 27% |
| Shops | 422 | 42.0 | 19.4 | 23.7 | 36.7 | 46.3 | 56.3 | 12% |
| Walk | 562 | 46.6 | 22.9 | 21.4 | 34.3 | 40.0 | 45.2 | 7% |

The first three rows are an unmodified showcase sweep. Walk started separately and covered 19.15 m with timing probes. FPS includes the final GPU drain. Frame percentiles use present submission intervals. Slowest 1% uses the game's average of the slowest floor(N/100) frames, only two in the opening row. Treat those tails as samples. First presentation took 8.0 s on the first run and 6.0 s on the repeat, excluded from the table.

The compositor tiled the requested 1365×1030 window to **941×1030**. Low rendered 706×773 and composited to the native HUD. Immediate presentation, no MSAA, FXAA or glow, one simulation thread, speed 1×, audio off. Fresh showcase at tick 90,226 with 212 guests, 65 staff, 30 dinosaurs, 8 livestock and 13 vehicles. No model load failures. The three-camera route advances the park between cameras.

## Where the frame goes

In a seven-second repeat per camera, the opening averaged 43.0 ms between submissions. SDL_WaitAndAcquireGPUSwapchainTexture averaged 40.1 ms, SDL_SubmitGPUCommandBuffer 0.17 ms and main-thread CPU time 3.1 ms. Advance averaged 0.59 ms, included in CPU work. These clocks overlap. The [renderer](../../src/presentation/rendering/gpu.zig) acquires the swapchain image inside draw, so draw_submit includes waiting for earlier frames. No dropped simulation ticks in the baseline. The worst intervals include desktop contention.

The game's i915 render engine was active about 81% of that opening interval, roughly 35 ms per submitted frame at a sampled mean 940 MHz. This alone exceeds the whole budget. In one-second samples Hyprland and ChatGPT also used the same engine, sometimes taking substantial time together. The 1150 MHz maximum was not sustained. CPU package temperature averaged about 76 °C. These observations do not isolate thermal or power limits.

In the slowest tenth of opening frames in the seven-second trace, the mean interval was 69.6 ms and acquire alone averaged 66.3 ms. That calculation excludes the first submission after the warm-up drain. In a 4× run advance rose to 1.77 ms, the overview stayed at 22.2 FPS and the game reported zero dropped ticks across all three cameras. The live simulation had headroom here. Audio, autosaves, long sessions, driver differences and other saves were outside this test.

## Controlled draw tests

Each row uses a fresh process, two seconds of warm-up and four seconds per camera. All at 941×1030. The temporary SDL probe left CPU preparation, model placement, buffer uploads and the HUD running except for the specific draws suppressed. The game counts intended model draws even when the probe omits them. GPU ms estimates use per-client i915 render nanoseconds sampled at 200 ms intervals within each sweep divided by wall time and multiplied by mean frame interval. They exclude most unrelated desktop work. Expect variation from clocks, contention, changed depth coverage and slightly different simulation ticks. The savings overlap and cannot be added.

| Change from Low | Overview FPS | Overview GPU ms | Lake GPU ms | Shops GPU ms |
| --- | ---: | ---: | ---: | ---: |
| Control | 21.8 | 34.5 | 20.9 | 18.3 |
| Omit indexed model draws | 47.5 | 16.2 | 12.6 | 11.4 |
| Omit static land and sky draw | 35.4 | 22.5 | 11.8 | 9.8 |
| Omit lake mesh | 25.1 | 32.2 | 19.6 | 17.6 |
| Omit native HUD draw | 24.3 | 33.3 | 20.2 | 18.0 |
| Reduce scene to 471×515 | 34.2 | 23.6 | 12.3 | 11.0 |
| Constant model fragment output | 38.3 | 20.9 | 13.0 | 12.1 |
| Bypass paintedGround | 30.5 | 25.9 | 14.8 | 13.0 |

The scene-scale test resized only the color and depth targets. The HUD stayed native and the game kept its Low camera and LOD decisions. A constant model fragment also removes cutouts and can let the driver drop unused vertex outputs. It measures an upper bound on opportunities across that path, not a precise cost of lighting.

[Static geometry](../../src/view.zig) submits 80,897 land and sky triangles and 25,232 lake triangles in every camera, including on foot. Those ranges bypass the patch visibility loop, which only handles meadow cover. Low submitted no meadow patches or model shadow triangles in measured frames. The static pass combines large pixel coverage with a [procedural ground shader](../../src/viewer/shaders/ground.glsl) that still does noise, texture sampling, paving and pigment work on Low. Removing paintedGround alone saved about 8.6 GPU ms in the overview. The entire static submission is not a proxy for what chunk culling can save.

## Model cost

The normal opening averaged 2,589 visible model instances in 134 calls. An instrumented repeat classified each indexed draw by the first instance's [kind](../../src/presentation/rendering/model_gpu.zig). These counts assume a common kind within each batch. The control for this probe averaged 34.4 GPU ms.

| Model group | Overview triangles/frame | Share | GPU ms without group | Approximate saving |
| --- | ---: | ---: | ---: | ---: |
| Trees | 90,500 | 12% | 25.6 | 8.8 ms |
| Rigid objects | 430,200 | 56% | 28.3 | 6.1 ms |
| Dinosaurs | 192,500 | 25% | 32.4 | 2.0 ms |
| People | 59,500 | 8% | — | — |

Trees were disproportionately expensive. The [distant tree mesh](../../src/presentation/distant_trees.zig) reduces subdivisions but keeps all the overlapping sheets. The [model shader](../../src/viewer/shaders/model.frag) samples the leaf texture, rejects uncovered fragments and applies the canopy fade. Coverage and repeated shading of overlapping leaves are strong suspects. These tests do not count overdraw directly. The no-tree run received only 66% of engine time versus 83% without dinosaurs, which explains why both reported 25.1 FPS despite very different GPU work.

A second ten-second full-draw opening sweep returned 23.4 FPS, 42.4 ms mean, 66.0 ms p95 and 34.3 GPU ms. The package throttle counter advanced during some loading periods but stayed flat over the measured four-second control and 4× sweeps. Sustained slow rendering reproduced without recorded CPU thermal events.

## What to try first

1. Specialize the Low [ground fragment shader](../../src/viewer/shaders/park.frag) at compile time. In a first diagnostic, forcing material.z to zero reduced estimated opening GPU work to 28.6 ms and raised FPS to 28.3. This input doubles as track opacity. Keep that use dynamic. Forcing only the model shader's field.w to zero saved little by itself (34.1 GPU ms, 23.7 FPS).
2. Focus model work on foliage coverage and shading. Test a dedicated far-canopy shader, tighter geometry around leaf silhouettes and fewer overlapping layers. A diagnostic retaining alpha tests and returning tinted albedo instead of the rest of the model shading averaged 24.4 GPU ms and 32.0 FPS. That intentionally changes the image. Compare canopy density, motion, foreground cutouts and lighting from the same cameras before accepting changes. Rigid-object LOD and static chunk visibility are the next candidates.
3. At the observed desktop share, aim for roughly 26 ms of game GPU time or less to average 30 FPS, then check p95 separately. The existing 50% Custom scale is a practical fallback to test. A ten-second target-size probe reached 34.5 FPS, 43.2 ms p95 and 19% of frames over budget. Expect a softer scene. Keep measuring at 75% for Low.

A nine-second repeat with both surface settings compiled as Low and track opacity preserved reached **28.0 FPS** in the opening (28.9 GPU ms, 56.6 ms p95), 44.7 lakeside and 53.1 at shops. Both replacements were confirmed in the shader creation log. This is a promising first step. Matching images and a stable 30 FPS remain unverified.

## Reproduce the baseline

Follow the [isolated profile and benchmark setup](standalone.md) on authorized hardware. Use the full models-owner.dp pack and a fresh output directory. Match the actual dimensions in BENCH, since tiling may override the request. Use a separate path for every CSV.

```sh
out=$(mktemp -d)
sdk=$(src/viewer/setup.sh)
zig build viewer install -Doptimize=ReleaseFast -Dviewer-sdk="$sdk" --prefix "$out"
"$out/bin/park" showcase --save "$out/show.save"
export PARK_MODELS="$HOME/.cache/dinopark/engine/models-owner.dp"
for route in showcase walk; do
    seconds=10
    if [ "$route" = walk ]; then seconds=12; fi
    timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" \
        "$out/bin/park-view" --benchmark "$out/show.save" --quality low --mute \
        --size 1365x1030 --threads 1 --speed 1 --route "$route" --warmup 2 \
        --seconds "$seconds" --output "$out/$route.csv"
done
```

SDL 3.4.22. SHA-256 of the generated checkpoint was `e960b33b288b1ab8b206b186b7eb8a821b59ac4abd1d306f8d095008c9361b60`. The model pack was `a827edb7d478da72169aae8c3ba877fe09a6e88bf9a6fe9570ef395af902ba22`. Modified draws and shaders were process-local probes. No player settings, production code or assets changed.

## Low renderer follow-up

On mjapc the combined changes brought the opening above 30 FPS on average at 941×1030. **Slow frames remain.** Low is still 75% on both axes. The model pack, population, simulation timing, save, weather and player settings were unchanged. The original profile above describes the cost before the changes.

### What changed

- [Terrain and water](../../src/viewer/shaders/park.frag) at a1bc6f6b compile from the same GLSL with a constant Low surface setting. The single-sample pass with shadows and surface detail off has one texture binding. The compiler eliminates unused noise, reflection and lighting paths. Footprint opacity is independent of the quality constant. The two grass samples still represent different scales. A separate trial removing the warp of the brush strokes changed the ground pattern in every view, so the dev build keeps it.
- [Canopies](../../src/presentation/distant_trees.zig) at d3f18cad keep the existing near mesh. The reduced tree shader uses one masked texture and retains camera fade, browsing damage, colored sunlight, lamps and weather. Around 9% of screen height, Low merges adjacent painted layers and trims empty borders. The tree keeps up to two bent sheets for each of the three axes. Below 3.7%, each remaining sheet uses its four corners. The two switches vary by tree and have an 8% margin in either direction. Wind uses the original motion on fewer vertices. 72932384 preserves edge color when a tile lacks a partner.
- Extra desktop texture storage is about 10 MiB with mipmaps across the eleven tree assets. These atlases are prepared at first load so a player can switch to Low without reloading. The browser keeps the existing meshes and shaders. No rigid scenery or terrain chunk changes.

### Final verification

Dinosaur Park v0.4.0-beta.1, ReleaseFast, Intel UHD CML GT2. The ten-second opening at 941×1030, with a 706×773 scene, gained 51% in average FPS between the control and corrected build. Estimated game GPU time fell 31%. **67 of 314 frames** still took longer than 33.33 ms. The opening missed the stretch goals of 35 FPS, 25 FPS in the slowest 1% and 24 ms of GPU time.

| Opening at 1× | FPS | 1% low | Mean ms | p95 ms | Model triangles | Game GPU busy | Est. GPU ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Control 425b21e5 | 20.6 | 9.5 | 47.6 | 67.5 | 780,846 | 75.0% | 35.7 |
| Terrain a1bc6f6b | 25.7 | 13.6 | 38.6 | 57.8 | 777,686 | 75.7% | 29.2 |
| Both 72932384 | 31.2 | 17.8 | 31.9 | 46.9 | 719,488 | 76.7% | 24.5 |

The final 1× pass averaged 42.5 FPS lakeside, 53.5 at the shops and 54.0 on the 12-second walk. At 4× it reached 30.1 in the opening, 45.2 lakeside, 53.3 at the shops and 63.0 on the ten-second walk. The faster walk follows a different route. No simulation ticks were dropped in these runs. Other dev changes to the HUD typography landed before the corrected build. The earlier comparison below keeps the HUD fixed.

For the final comparison a process-local SDL probe requested a non-resizable 941×1030 window to avoid changes in tiling. On this desktop the same request with high pixel density enabled produced a 1412×1545 framebuffer, with a 1059×1159 scene. Clearing the high-density flag in the probe restored the original 941×1030 pixel count. The application retains its usual resizable, high-density window.

**High-density window.** With 2.25 times as many output pixels, the 1412×1545 opening rose from 13.8 FPS to 16.6 with terrain and 19.5 with both changes. Estimated GPU time fell from 57.0 to 39.6 ms. The final 1% low was 11.7 FPS and p95 was 74.5 ms. Lakeside rose from 19.3 to 25.2 FPS and shops from 23.0 to 28.3. Check the framebuffer dimensions when comparing machines or window layouts. The window's requested logical size alone does not describe the GPU workload.

### Earlier comparison with the same interface

The following comparison repeats the original 425b21e5 build, the ground-only build and the first combined build before the transparent edge correction. The renderer on 093948d9 at assignment start matched 425b21e5. This comparison used the same HUD throughout, before unrelated typography changes. The first three views come from a ten-second-per-camera showcase sweep at 1×. The 12-second walk uses the original profile's matching 19.15 m route. Each run had a two-second warm-up per view. CPU timing probes and process-local i915 counters were enabled on the repeats.

| View | Control FPS | Terrain FPS | Both FPS | Both 1% low | Mean ms | p95 ms | Above 33.33 ms | Est. GPU ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening | 21.3 | 27.0 | 31.9 | 12.2 | 31.2 | 49.2 | 24.6% | 24.8 |
| Lakeside | 35.0 | 43.0 | 45.1 | 23.3 | 22.1 | 35.7 | 8.1% | 16.8 |
| Shops | 43.2 | 51.7 | 53.0 | 27.9 | 18.8 | 29.6 | 0.9% | 14.5 |
| Walk | 46.6 | 52.4 | 53.3 | 21.1 | 18.7 | 31.5 | 3.6% | 14.2 |

| Opening | FPS | 1% low | Mean ms | p95 ms | Model triangles | Model calls | Game GPU busy | Est. GPU ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Control | 21.3 | 10.5 | 46.5 | 74.3 | 774,347 | 135 | 76.7% | 35.6 |
| Terrain | 27.0 | 14.8 | 36.7 | 55.9 | 777,289 | 134 | 80.8% | 29.7 |
| Terrain repeat | 27.7 | 15.0 | 35.7 | 56.3 | 776,610 | 134 | 80.2% | 28.7 |
| Both | 31.9 | 12.2 | 31.2 | 49.2 | 717,557 | 145 | 79.5% | 24.8 |

In the first combined opening, 79 of 321 frames exceeded the 30 FPS budget. The 1% low is sensitive to just three intervals. Mean main-thread CPU time was 2.94 ms including 0.42 ms of advance. GPU time is an estimate from the game's render-engine share times the mean submission interval. The paired drops of about 6 and 5 GPU ms are specific to this scene and clock range. Changes in desktop contention can affect both FPS and tails.

At 4× the six-second-per-camera showcase pass reached 32.3, 42.5 and 47.4 FPS with both changes. Control opening was 22.3 FPS and terrain alone reached 26.2. The first combined 4× opening used about 24.4 GPU ms and averaged 59.2 ticks per second. No simulation ticks were dropped. A 37.1 FPS repeat at 932×1005 is excluded from the table because tiling changed.

On a separate, closer orbit (the eight-second `--route overview` at 932×1005) a draw probe estimated 58,491 tree triangles per frame with the terrain change alone and 23,751 with both stages, a 59% reduction. This assumes the first instance identifies each batch. Total model calls increased from 109 to 118. Game GPU time fell from 24.5 to 20.2 ms, with clocks averaging 909 and 951 MHz respectively.

### Visual checks

Seven matched Low stills after terrain specialization were identical except for normalized RMS differences under 0.000003 at the lake and shops. Foliage changes some distant silhouettes and branch overlap. The paused opening kept 2,600 visible objects and went from 821,235 to 763,683 model triangles, with calls increasing from 144 to 155. The wide town view kept 3,368 objects and went from 963,385 to 864,925 triangles.

The comparison included the opening HUD, town, sunny overview, dusk, lake, street, shops, ten zoom positions and three simulation times. Medium, High and Ultra lakeside and High and Ultra town and street matched exactly before and after the graphics changes. Returning to Low reproduced the direct Low views. The sunny overview at Medium failed the repeat readback with PausedPoseChanged even on the pre-change builds. The lake preset sequence passed. No runtime measurements on dellpc, Metal or WebGL.

Use the commands under [Reproduce the baseline](#reproduce-the-baseline) for each revision. Match BENCH dimensions and use the showcase route for the opening. The route named `overview` runs a different camera. To repeat the faster simulation test use `--speed 4` and `--seconds 6` for showcase or `--seconds 10` for walk.
