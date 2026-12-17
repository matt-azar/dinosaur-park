# Standalone rendering and lighting · item-77
Status: open

## Done
Codex@dellpc · 2026-12-16. Started from 46a5601. d1efbe4, 34c8fb4 and e77893e added painted terrain and paved surfaces, a translucent water layer, adjustable model detail and shadows, and a Graphics tab with four quality settings and optional live FPS. 688910a animated the sun, shadows and sky through the trading day, tuned ripples and extended the ocean.

a632f0a added grass, reeds and flowers, distance and camera culling for their patches, off-camera shadow casters and independent graphics controls.

## Measured
With a632f0a on the same hardware and settings, overview, lakeside and shops gave 119.2, 226.3 and 296.0 FPS respectively. Worst frame times were 18.658, 14.196 and 10.370 ms. All three intervals advanced 75 ticks with no frames over 33 ms.

Showcase tick 239, static triangles fell from 109,117 to 103,829 with lane markings in the surface shader. The 36-step interface check covers switching quality and returning to Medium. CPU checks include terrain, shadow caster clipping, distant skins and preferences.

A first Medium pass with the water and sun before extending the sea to the horizon gave 119.7, 235.4 and 323.9 FPS. Item 78 measured 139.4, 220.1 and 347.5 FPS on the same three views. The animated water and ground shaders increase the work per visible pixel. A single run does not isolate the costs or characterize the entire game.

Final ReleaseSafe build on dellpc, GTX 1660 Ti, four workers, Medium, 932 × 1005, immediate. Two earlier processes received SIGTERM, one after reporting all views. A foreground run of the packaged launcher completed in 28 seconds with exit 0. No measured interval over 33 ms. These are short camera sweeps.

| View | FPS | p99 ms | Worst ms | Ticks |
| --- | ---: | ---: | ---: | ---: |
| Overview | 119.9 | 13.937 | 17.888 | 75 |
| Lakeside | 231.1 | 10.763 | 13.813 | 75 |
| Shops | 326.6 | 9.434 | 9.813 | 75 |

## Choices made
Reuse the existing terrain's way codes and cell weights. Retain the shared skinned vertices and use a second triangle index list for distant dinosaurs. Draw water after solid residents so the view includes submerged geometry. Reuse a single static vertex buffer with a final range for water.

Use the 15 Hz simulation and fractional tick for waves, clouds and the sun. On generated islands, follow the ledger day. At the wrap, the sun changes sides only after its contribution has faded out. Capture files use fixed daylight because they have no active park ledger. The water reflects the sky. Shorelines use the signed difference between the surface and the bed, so submerged animals and sand are visible.

The first surface comparison had too much regular pattern at a distance. Fade small ripples earlier and let jade show closer to shore. The twilight picture also revealed the edge of the map. Continue the ocean analytically on the sky triangle outside the finite mesh so the playable map is unchanged.

The new meadow code uses park.rng.at via the existing park import. It derives a local stream for display. No change to the native module, its RNG, the engine build graph or Zig 0.17.1. Keep using the park module from native/src/standalone.zig pending the separate Geonomos compatibility work.

## Tests
The 41-step interface check passes at 1140 × 740 without models and at 1280 × 720 with the model pack, including independent settings and a reset to Medium. The meadow, preferences and shadow checks passed. See field-custom.png, field-park.png and field-shore.png in the same picture folder. The latter has 31 shadow-only instances at Medium and 150,550 static triangles.

Compare classic and materials pictures in ~/.cache/dinopark-agents/shots/item-77. The three fixed cameras passed repeat-pixel and simulation-digest checks with the showcase model pack. No simulation changes. Check pictures in the same folder with prefixes lit (tuned surfaces), live (staffed park and menu), golden and sunset (trading day ticks 6790 and 7200), and ocean (horizon fix). The old and new showcase cameras were `234,4.19,260,19.8,1.02,0.18`, `234,2.5,260,54,1.28,0.64` and `193,4.4,53,27,-0.84,0.52`. Run the viewer with `--shot showcase.park --models models.dp --camera CAMERA --frames 2 --size 1280x720 --output NEW.png`. Keep these checks focused per Matt. The complete Godot suite was not run.

## Playable preview · December 17

Item 99 added the independent [graphics settings](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-graphics.md). The current viewer connects weather and lighting to the active park, including storm flashes, interior lamps and reserve night lighting. Moving vehicles carry the actual riders. The [owner handoff](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-owner.md) covers the 20 room layouts, kitchen designs, chairs, guests and outdoor servers. [Survival](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-survival.md) covers the held equipment and [wildlife](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-wildlife.md) covers the animals, water and contact animation.

The ReleaseSafe preview at 123e94f used the same GTX 1660 Ti, four workers, Medium, 932 × 1005, immediate presentation and live showcase on dellpc. Each view advanced 75 ticks. No measured frame exceeded 33 ms. These are short warm runs.

| View | FPS | p99 ms | Worst ms |
|---|---:|---:|---:|
| Overview | 128.6 | 13.649 | 14.203 |
| Lakeside | 234.2 | 10.915 | 13.340 |
| Shops | 286.8 | 10.093 | 11.598 |

The 1280 × 720 populated-park interface run passed 54 steps. At 62d5589, pressing F at the HQ desk in the installed Linux preview displayed shortcuts for all 13 park tools and Solitaire on the CRT. The test profile opened Solitaire, switched to Finances and returned. The cards matched pixel for pixel. Closing the preview wrote an exit slot to that profile. The food stand and drinks stand keep the customer outside. The restaurant retains its dining room.

## Shipping comparison and populated stress checks · December 17

The [repeatable art views](../perf/standalone-visual.md) pair the live Day 13 showcase with the five shipping art cameras. b62afa69 added `--fov` and `--light-time` for this purpose. 41df90fb lets the nearest leaves yield to the camera and adds soft pedestrian contacts on Low. 58419b08 corrects the sun direction, guest clothes, sky, paving and exterior grade. The bridge pass restores plank decks, timber supports, outside rails, road markings, curbs and piers. All changes are confined to presentation. The visual notes record the original and standalone camera inputs, live rain sample, observed differences and shader checks.

The [performance record](../perf/standalone.md) includes repeatable park and reserve checkpoints with 1,000 guests and 1,500 animals, plus 4× overview and walking routes, headless throughput and frame distributions. On the same Medium reserve overview, b5ef5e56 raised the sample from 39.2 to 83.4 FPS with a 52.1 FPS 1% low. That comparison isolates the distant animal geometry and predates the latest lighting and bridge pass.

### Visible checks in the installed game

The [packaged views](../perf/standalone-visual.md#packaged-scenes-at-20d6307b) cover construction, passengers, helicopter controls, dining and survival after dark. Linux and Chromium used the same starting shuttle and Chase saves. The side camera also shows the driver and seated passengers through separate windows. The comparison plates and per-scene images are local to dellpc under `Zig Preview/Release checks/Candidate - 20d6307b/Receipts/Visuals`. The [desktop checks](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-desktop.md) cover the monitor and high-density Linux windows.

### Installed performance

The [four Medium routes](../perf/standalone.md#packaged-medium-on-dellpc) at 932 × 1005 cleared 60 fps on average on the normal dellpc display. Park overview and walk reached 134.3 and 219.4 fps. The full reserve reached 83.9 and 227.1 fps. The slowest 1% of the overview averaged 56.54 fps there. Every route advanced 720 measured ticks. The longest frame was 20.34 ms and none passed 33 ms. Keep Xvfb timings separate. On this machine its matching runs covered 28.4 to 33.2 fps.

## Left

Review the [matched routes](../perf/standalone.md) at High and Ultra on dellpc alongside item 116. The older Medium figures above describe the earlier package. Item 77 also needs Low on mjapc. Matt can run [the installed Linux test](../perf/standalone.md#run-an-installed-linux-build) using the supplied ZIP, script and two saves, or authorize that machine. Use its normal display with four workers and 4× speed. Keep the logs and per-frame files for item 97. Final human review should include foliage at the windshield, distant terrain, vehicle handovers and lighting on a real Mac. The browser's Day 13 and cockpit checks are recorded in [the visual comparison](../perf/standalone-visual.md).
