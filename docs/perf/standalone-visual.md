# Dinosaur Park visual comparisons

The commands and stills here use the **standalone SDL3 viewer** (`./play --shot`, `--shot-list`). For the Godot 0.5.0 frontend use `tools/godot.sh --shots DIR --views VIEWS.json` with `--camera`, `--fov` and `--light-time`, and compare it with the same save, camera and light.

## Reference views

Use the [art direction](../art-direction.md) and the five views from the [shipping capture recipe](../../tools/store/art_direction.json). The archived art review on dellpc repeats each view at trading-day fractions 0.30 and 0.79, with 350 visitors, extra crowds near the street and exhibit, and two staged dinosaurs. The [standalone showcase](../../data/examples/showcase/README.md) starts with 215 paying visitors, 30 animals and 161 buildings at tick 90,226. No one is moved to fit the pictures. Compare the position of the eaves, shadow direction, materials, silhouettes and horizon. Expect different subjects in the foreground.

Start with the [isolated profile](../testing-flags.md). On dellpc take the High image first. Repeat with Ultra and a fresh output name. Keep the camera, light, tick and size fixed. For a historical comparison use the exact preset from the dated run.

```sh
work=$(mktemp -d)
tools/run.sh showcase --save "$work/showcase.save"
tools/models.sh "$work/models.dp"
timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" ./play --shot "$work/showcase.save" --models "$work/models.dp" \
    --threads 4 --quality high --frames 2 --size 932x1005 --ticks 0 \
    --camera 194,4.55602,81,34.015107,-3.112189,-0.004876 \
    --fov 70 --light-time 0.30 --output "$work/fp-street.png"
```

- `--camera` takes the target x, y and z, then distance in meters, yaw and pitch in radians. The table uses the walking height at each eye and look point after converting cell coordinates to meters.
- `--fov` sets the vertical field of view in degrees from 5 through 120. `--light-time` fixes clear outdoor light at a fraction from 0 through 1. Neither changes the clock or weather of the saved game. Omit the latter option for rain, reserve night and other live conditions.
- The `SHOT` line prints the tick, camera, field of view and lighting mode. Check `VIEW` for actual scene and output sizes and `MODELS` for missing art. Capture repeats the frame and checks pixels and simulation state. Use the [live routes](standalone.md) for frame times.

| View | Vertical FOV | Camera |
|---|---:|---|
| `street` | 50 | `193,2.810479,81,56.520837,-3.105894,0.131115` |
| `exhibit` | 45 | `235,11.073832,252,30.548568,-1.405648,-0.093962` |
| `above` | 50 | `235,6.429294,255,45.711456,-0.88848,0.446451` |
| `overview` | 50 | `201,7.46342,121,120,3.3,0.85` |
| `fp_street` | 70 | `194,4.55602,81,34.015107,-3.112189,-0.004876` |

## Matched terrain and living animals

The earlier standalone survey used an island at tick 239. It is useful for alignment, while the shipping art review supplies the original look. At 1280 × 720, six frames, Ultra, with scene lighting and the original field of view, both survey and current showcase report 36,864 terrain cells, 12,616 water cells, 1,529 path cells, 2,040 roads, 270 track cells, 46 bridge cells, 650 fence edges, 12 gates and 2,878 scenery entries. The town roofs, roads, bridges, lagoon and exhibits align despite different trees, clouds, guests and vehicle positions.

| Camera | Target, distance, yaw, pitch | Use |
|---|---|---|
| Town | `187,3,156,268,-0.16,1.22` | Four exhibits, water, dense buildings and long sight lines |
| Horns | `107.5,2.55,123.31,10,-0.52,0.22` | Same fence and path, even after the animals have moved |
| Bramble | `142.9,5.45,126.94,10,0.11,0.22` | Triceratops head, crest and skin at the live starting position |

The survey found Bramble near (107.39, 123.32). By the playable checkpoint the animal was near (142.90, 126.94). Move the camera for the close-up instead of making a new herd. Ultra uses four samples and a 4096² shadow map. Low renders this 1280 × 720 request at 960 × 540, with one sample and no projected shadows.

## Light, people and weather on dellpc

December 17, 2026 · GeForce GTX 1660 Ti, SDL3 Vulkan, four workers, full pack. At [58419b08](https://github.com/matt-azar/dinosaur-park/commit/58419b08), all five views passed at Medium at both hours and at Low at 0.30. The 932 × 1005 Medium image uses a 2048² shadow map. At Low the scene rendered at 699 × 754 before scaling to 932 × 1005. No model failed to load and each repeated frame preserved both the pixels and simulation digest. The original frames are under `~/.cache/dinopark-agents/shots/item-27/after1/art` on dellpc. The standalone frames are in the neighboring `item-77` folder. Use `sun-<view>-<quality>-day.png` or `sun-<view>-medium-gold.png`.

The entrance street looks along +Z. At both reference hours its left eaves should shade the path. The previous renderer mirrored the sun's x coordinate, casting that shadow from the right. The corrected sunlight matches the orientation in `scripts/main.gd`. The shared shaders now use the guest wardrobe after palette warm-up, low violet haze, bounce from the side opposite the sun and the shadow and paper highlights of the shipping grade. The flat color and glyph passes for the interface stay untouched. The cloud and underside sample the same drifting bank. The paving uses six irregular stone courses every four meters with narrow joints.

The following median RGB8 samples in `fp_street` describe only the selected patches. Rectangles use the upper-left origin of the 932 × 1005 output.

| Patch and time | x, y, width, height | Shipping | Before | After |
|---|---|---|---|---|
| Open sky, 0.30 | 135, 9, 76, 53 | 168/206/229 | 115/149/181 | 165/205/233 |
| Left paving, 0.79 | 140, 804, 74, 70 | 67/73/98 | 202/190/154 | 78/80/95 |
| Right paving, 0.30 | 772, 804, 74, 70 | 221/202/175 | 237/220/176 | 226/205/177 |

For live weather run `tools/run.sh run "$work/showcase.save" 19560 --save "$work/storm.save"`. Use the same first-person camera without `--light-time`. At tick 109,786 the seed 3 forecast gave full cloud and 0.79 rain. Compare `audit-storm.png` with `sun-storm.png`. The revised cloud layer eliminated dark inclusions and the street receded into violet rain. Faces and the crossing remained legible.

[41df90fb](https://github.com/matt-azar/dinosaur-park/commit/41df90fb) added soft pedestrian contacts on Low. The street drew 136 contacts in one extra draw call. In two close-up forest cameras, leaf cover yielded to the camera inside a crown, while trunks remained. Recheck using the [full reserve](standalone.md#live-populations) at tick zero, Low, 932 × 1005, and cameras `257.2,5.793,109,0.2,-1.570796,0` and `257,4.9354,68.2,0.2,3.141593,0`. The original `audit-canopy-low.png` and revised `contact-canopy-low.png` differ at 4,603 pixels. The second pair, `canopy68`, differs at 789.

## Joined decks and ramps

The `street` shot includes the three-cell pedestrian overpass and its stairs. At both hours the surface now uses transverse timber planks, stringers, capped handrails and a mid rail. Road traffic passes underneath without piles in the road. The same park has a two-cell footbridge beside the water near cells (81, 99) to (82, 109). The 46 bridge cells added 1,560 triangles to the static terrain.

For a direct comparison with a tour crossing and a road deck, use a seed 12345, size 128 sandbox. At tick zero, level the 40 × 30 rectangle starting at (40, 5) to 1 m, then level 3 × 24 at (55, 7) to −4 m. Lay horizontal routes from x 46 to 71 at z 11 for the road, z 19 for the track and z 26 for a two-cell path. After one tick there should be 40 bridge cells. Use `--size 1280x720 --fov 49 --light-time 0.30` and the following cameras.

| Use | Camera |
|---|---|
| All three crossings | `113,1.0,37,40,1.25,0.71` |
| Road across four cells | `113,1.0,24,16,-1.07,0.55` |
| Safari trestle | `113,1.0,40,12,-0.92,0.32` |

Compare `sun-crossings.png` and `bridge-crossings.png` in the item 77 folder. The road now carries the center dash, shoulders and edge paint through the span. Curbs and steel barriers run along the outside. In `bridge-track.png` the safari vehicles have an uninterrupted timber surface across both cells. Medium and Low carried the same surface details. The focused `bridge` tests also check both axes and the absence of rails between lanes.

To compare directional shadows use `bridge-street-medium-gold.png` and `span2-street-medium-gold.png`, then `bridge-road.png`, `span2-road.png` and the corresponding `track` pair. The deck, beams and posts share one extra shadow draw when the light reaches them. The renderer uses the sides and underside of each beam to keep the shadow filter from painting a grid across the planks. The 46-cell showcase added 352 instances to the depth pass. The three-crossing fixture added 392. Low skips construction of the shadow data. Both Low PNGs matched the earlier bridge build byte for byte, with identical model and draw counts. A focused rebuild test checks slope and alignment on both axes and an empty shadow cache after demolition.

## Packaged scenes at 20d6307b

The historical comparison used the Linux build at 1280 × 720 and Medium. Supply `--frames 2 --ticks 0 --fov 46 --light-time 0.30` for the two fixed views below. The vehicle, dining room and night saves are isolated examples in the local standalone preview on dellpc. The [candidate's local visual review](../handoffs/engine-rendering.md) includes the comparison frames.

| Scene | Starting point | Observed |
| --- | --- | --- |
| Construction | Sandbox seed 12345, 128 cells, [opening commands](../../data/examples/open.json). Advance one tick, then 45 more. Camera `113.5,3.2,24.5,18,0.80,0.55`. | Both sites start with barriers, footings and posts. The hatchery is ready at tick 30 and HQ at 45. Both buildings are in place in the tick 46 view. |
| Shuttle | `shuttle.save`, tick 1,619, camera `161.137,4.02,29.35,4.5,1.78,0.14`. | The side angle shows the driver and seated riders. The live HUD reports three riders and stop 33, 110 m north. Press V for the dashboard. |
| The Chase | `chase.save`, first morning. Press V to switch views. | The pilot sees the encounter timer and the gun prompt. The exterior view shows the helicopter over the fence. Moby moves during the visit. |
| Restaurant | `dinner.save` in Tidewater Café. | Occupied tables, hanging lamps, bar stools, service counter and staff are visible from walking height. Counter-only food stands stay outdoors. |
| Night | `night.save` at the cabin. | The torch, lit fire, cabin, survival tools and route to the entrance remain visible. |

For the shuttle and helicopter, an interactive import in Chromium and the Linux program used the same starting park and both camera modes. The HUD, vehicle placement, dashboard and road markings agree. Near the canopy, a fading tree leaves a fine pattern against the sky from the driver's seat in both programs. The town and restaurant also need final human review at normal playing speed.

## Remaining qualification

These checks qualify the listed cameras on one Linux GPU. The scene differs from the art plates in the detail of the painted tree crowns, the distant mountain color, some building and fence materials, foreground staging and cloud shapes. Check those again alongside close-up crowds and overlapping riders when reviewing the next packaged build. Retain the bright hall and dark reserve scenes in the [room and owner pass](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-owner.md).

The 1280 × 720 Day 13 view on Linux and in the packaged Chromium game shows the same shoreline, central balloon, shops, enclosure fences and long road bridge. The two visits loaded the same 192-cell park and ran to different ticks. At 150% device scale, the 960 × 540 browser view drew to 1440 × 810. The title, showcase and enlarged pause screen reported zero WebGL errors.

The shared shaders compiled to Vulkan SPIR-V and cross-compiled for Metal with binding checks. WebGL shader sources linked for the park, ground, model and shadow passes. Mac still needs direct comparison. Repeat the [packaged routes](standalone.md#packaged-medium-on-dellpc) at Low on mjapc with Matt's authorization. Include memory, loading and long-frame counts. The Low pictures here use the GTX 1660 Ti and give no performance result for mjapc.
