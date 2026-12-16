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

## Left
Connect storms to item 88 and interiors to the owner in 80. Finish the remaining art rows in docs/engine-parity.md, including moving residents, vehicles and shared building forms. Item 99 can proceed separately on render scale, effects and large maps. No mjapc measurements.
