# Daylight sky and haze

Status: done

## Done

Codex@dellpc, December 16. The viewer draws one far-plane triangle with the terrain, using the camera basis and the existing shadow direction. The terrain and model fragments use the same sky gradient for haze. The first trial used the horizon color at all heights, leaving pale yellow treetops against the blue sky.

## Measured

Compare the [baseline](engine-benchmark.md) with the same showcase, system SDK, model pack and NVIDIA driver. The sky adds one static triangle, no texture and no draw call. Measurements cover short camera sweeps, not sustained performance in a finished park.

```text
PARK terrain=36864 water=12616 paths=1529 roads=2040 tracks=270 bridges=46 fences=650 gates=12 scenery=2878 static_triangles=109117
GPU NVIDIA GeForce GTX 1660 Ti
BENCH overview 932x1005 immediate frames=682 ticks=75 fps=136.0 p95_us=12788 p99_us=13606 worst_us=14274 over33ms=0
MODELS loaded=109 textures=140 failed=0 scenery=2878 fixed=4210 guests=345 staff=56 dinos=30 stock=28 vehicles=12 visible=2451 triangles=2797087 draws=272
BENCH lakeside 932x1005 immediate frames=1123 ticks=75 fps=224.5 p95_us=9828 p99_us=11056 worst_us=13760 over33ms=0
MODELS loaded=109 textures=140 failed=0 scenery=2878 fixed=4210 guests=345 staff=56 dinos=30 stock=28 vehicles=12 visible=750 triangles=862149 draws=114
BENCH shops 932x1005 immediate frames=1879 ticks=75 fps=375.5 p95_us=8291 p99_us=9053 worst_us=9946 over33ms=0
MODELS loaded=109 textures=140 failed=0 scenery=2878 fixed=4210 guests=345 staff=56 dinos=30 stock=27 vehicles=12 visible=103 triangles=143076 draws=78
Peak RSS KiB 1008256
```

Overview went from 142.2 to 136.0 fps, lakeside from 232.0 to 224.5 and shops from 366.0 to 375.5. No interval exceeded 33 ms on either pass. One run each cannot isolate small shader costs.

## Choices made

Three noise scales and a second sample above the cloud give the crowns and bases different colors. No time-dependent changes yet. The same geometry, palette and angle apply at every camera distance. Keep clouds out of the haze so they do not appear painted on distant objects.

## Tests

Showcase tick 239, 1280 × 720. Repeat with `park-view --shot showcase.park --models models.dp --size 1280x720 --frames 5 --output NEW.png --camera CAMERA` using the system SDK and NVIDIA ICD. The two cameras are `234,4.19,260,19.8,1.02,0.18` and `150.365,4.62,133.13,9.8,0.25,0.05`. Compare left to right in `~/.cache/dinopark-agents/shots/item-77/comparison.jpg`.

Both fixed views passed repeat-pixel and simulation digest checks. The staffed island passed the hardware offscreen check at 800 × 450, including actors, motion, HUD and camera. The CLI reloaded the resulting tick 3335 save byte for byte.

## Left

Item 77 owns changing light, weather, ground and water materials, visibility, interior detail and presets. Run performance qualification again in item 97.
