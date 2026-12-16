# Real 3D models and skeletal animation in the standalone engine

Status: done

## Done

Codex@cloud-6d6f claimed item-74 in `a7d36693`. The standalone viewer now uses the park's art for the twelve dinosaur species, livestock, people, vehicles, buildings and vegetation. [Run the viewer or take a picture](../../engine/README.md#use-the-games-models). The [technical guide](../zig-engine.md#models-and-animation) describes the shared pose code.

| Commits | What changed |
| --- | --- |
| `955935d7`, `5aeecf5e` | Included the integration tests and shared livestock drawing code in the claim. |
| `c2c27445`, `34afa489`, `3585aaa5` | Defined the mesh, skin and clip data. Read PNGs and indexed GLBs in Zig. |
| `98ee8c60`, `1ff57c14` | Shared the bone writes and single-animal livestock pose between hosts. |
| `56f4f63b`, `b3de19ab`, `b123b618` | Placed the scenery, animated people, added textured GPU batches and bound the original dinosaur tracks. |
| `24fc3d23`, `ebc92524`, `a11c89c2` | Converted Godot-only art once, selected packs at runtime, added fixed cameras and checked recovery from missing or damaged models. |
| `a334d614`, `98a7e43b`, `98b0a61e` | Added animated shadows, freed temporary geometry on upload, improved foliage visibility and followed the interpolated animal through each tick. |
| `3a89010f`, `033a115a`, `074d61b5` | Tilted the body on slopes, checked jaw clearance, fitted sauropod soles and fixed the pterosaur's toe weights on upload. |
| `905e6610`, `e18e4dca`, `7b78f99e` | Documented the viewer, recorded the cameras and cached the linked viewer across launches. |
| `b6c4aa2d`, `7e2e6b3b`, `89cba476` | Added a headless measurement of planted feet, let animals wade and kept the raptor's toes clear on steep banks. |
| `617f0a26`, `80d5535d` | Matched hadrosaur pads to local ground and recorded the change. |
| `e555e2e8`, `8d4440da`, `a9bdac5c`, `7e8a4a06`, `fcb2ba4b`, `3c964554`, `ded166f1`, `99fa6754`, `fb9d5eac` | Logged the [differences from the Godot game](../engine-changes.md), including earlier island and management choices. |
| `7dd65f91`, `20f3ee77`, `aff56554` | Published the contact reports, documented the agreed rule for comparing hosts and refreshed the camera sheets from the final viewer. |

### Fixed cameras

The three sheets use demo and showcase captures made with `--crowd=350` at tick 239. [Camera list](engine-models/cameras.tsv) gives every target, distance, yaw and pitch in reading order. The comparison uses the same viewer twice, with the original stand-ins on the left and the model pack on the right. All 26 individual pictures came from the Linux release viewer at 1440 × 810 without the HUD. Every redraw matched its initial pixels. Here is the third pair.

```bash
engine/view.sh --shot showcase.park --models none --output before.png \
  --camera 107.5,2.55,123.31,10,-0.52,0.22
engine/view.sh --shot showcase.park --models models.dp --output after.png \
  --camera 107.5,2.55,123.31,10,-0.52,0.22
```

[![Four views with the original stand-ins and with real models](engine-models/comparison.jpg)](engine-models/comparison.jpg)

[![Twelve species in the demo and showcase parks](engine-models/species.jpg)](engine-models/species.jpg)

[![Buildings, guests, workers, livestock and vehicles](engine-models/park.jpg)](engine-models/park.jpg)

## Measured

### Foot placement and animation

A foot can slide between frames or sit too high or low in a single frame. These are different measurements.

- **Slide during contact.** The 484 walk and run trials at 120 Hz covered 364 flat, 60 uphill and 60 downhill cases. None showed more drift than the corresponding Godot measurement at 0.1 mm precision. Worst horizontal drift fell from 14.4 to 5.073 mm and vertical motion from 22.2 to 8.028 mm. With identical keys, the largest element difference across 72,600 skinning matrices was 0.0000029. Another 48 cases exercised cross slopes and transitions.
- **Height relative to terrain.** The [headless reader](../../engine/model_contacts.zig) followed the starting cohort for eight simulated seconds at 60 Hz. It measures the lowest skinned point assigned to a planted foot against the local heightfield. It treats every animal as nearby and skips partial planting, including swimming. The threshold in the table is 10 cm of absolute error.
- **People.** Across 1,382,040 vertex poses covering the 18 people, the largest difference from the game's shader was 0.00000026 m. Forward travel between frames matched at f32 precision for 1,581,120 shoe samples.

| Park | Feet at opening | Over 10 cm at opening | Contacts in eight seconds | Over 10 cm | Mean error | Largest error |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Demo](engine-models/footing-demo.csv) | 14 | 0 | 6,872 | 15 | 0.93 cm | 19.19 cm |
| [Showcase](engine-models/footing.csv) | 76 | 0 | 36,273 | 441 | 2.02 cm | 26.66 cm |

Fitting sauropod and pterosaur feet reduced the showcase count from 4,026 to 1,905. Wading brought it to 939. The raptor's uphill reach brought it to 588 and the broad hadrosaur pads to 441. The demo hadrosaur in slot 3 accounts for all 15 demo misses. Replaying its 1,292 contacts with Godot's imported animation yielded 904 misses, compared with 800 before the last adjustment. The adjustment improved sole contact at the cost of 13 more nominal ankle deviations over 10 cm in the diagnostic. The ankles are above the part of the foot that touches the ground.

### Pack and viewer

The 170,622,448-byte pack contains 12 original and 122 converted GLBs, 161 PNGs, a 60-row building index and three attribution files. The file SHA-256 is `df0acdde843460a7335442d7f43c3428202d60ee2a8394d497ff812d3cc44fe4`. The first viewer build took 140.8 seconds on a busy cloud machine. Relaunching with the same source, SDK and shaders reused the executable in 0.253 seconds, excluding renderer startup.

At tick 254 both offscreen checks loaded all required models without failures. The counts below come from the 800 × 450 replay checks.

| Park | Scenery from models | Distinct models | Textures | Actor triangles with stand-ins | Actor triangles with models |
| --- | ---: | ---: | ---: | ---: | ---: |
| Demo | 4,192 of 4,192 | 65 | 77 | 68,772 | 482,983 |
| Showcase | 2,878 of 2,878 | 109 | 140 | 119,112 | 1,388,813 |

### Software Vulkan timings

Ran the Linux x86-64 ReleaseSafe viewer on Mesa lavapipe with two rendering workers. Each row used a separate process, the opening camera at tick 239 and a 1440 × 810 target. The first measurement starts after the park loads and SDL starts. It includes device setup, shader pipelines, model loading when enabled and the first readback. Draw time is the mean of five more paused frames with a GPU wait after each. These are cloud functionality checks. Hardware performance remains unmeasured.

| Park | Art | First image | Mean draw |
| --- | --- | ---: | ---: |
| Demo | Stand-ins | 859.2 ms | 120.6 ms |
| Demo | Models | 3988.8 ms | 610.3 ms |
| Showcase | Stand-ins | 358.1 ms | 161.3 ms |
| Showcase | Models | 11601.1 ms | 1966.3 ms |

Repeat with `engine/view.sh --shot demo.park --models models.dp --frames 5 --size 1440x810 --output demo.png`. Use a new output name for every shot.

## Choices made

Read the dinosaur GLBs directly. Export the other art once using a prepared game checkout. This keeps Godot out of the viewer at runtime. Keep all 65 authored keys per limb track because the measured contact drift was lower. Give each tracked animal its own pose clock and feet keyed by generation. Cosmetic poses stay out of saved state.

Use the map's ground height for wading and close-up foot placement. Keep swimmers at their recorded height. Move the follow camera with the same interpolated position as its subject. Preserve the original source meshes. Only the temporary upload copy receives adjusted weights.

## Tests

Run from a prepared checkout. The [capture instructions](../../engine/README.md#capture-fresh-inputs) show how to make the two files.

```bash
engine/run.sh test
engine/resources.sh --check
engine/models.sh --check demo.park
engine/models.sh --footing showcase.park > feet.csv
for example in island edit commands construction economy visitors operations; do
    engine/"$example".sh --viewer
done
engine/check.sh --viewer demo.park showcase.park
```

- The CLI root passed 356 tests in Debug and ReleaseSafe. The shared root contributes seven. The model check passed 147 ReleaseSafe tests, including actual meshes, masks, rigs, banks and all 484 gait cases. Counts from different roots overlap.
- Both independent 299-entry exports matched byte for byte. The 120-entry source pack matched the input files. The Khronos validator found zero errors or warnings in the 122 converted GLBs. An independent PNG decoder matched 101,695,488 pixels across 66 game textures. Exercised 317 generated PNG cases, 8,400 corrupt PNG inputs and 72,320 GLB byte mutations. All six SPIR-V shaders passed Vulkan 1.0 validation.
- The damaged pack produced one warning each for the hadrosaur, clothing mask and ranger jeep. The other 62 models remained available. An absent pack produced one warning and drew 68,772 actor triangles. The source launcher also handled a bad environment path overridden with `--models none`. Temporary shader and source changes invalidated the respective caches.
- All 105 checkpoint hashes from the CLI and viewer matched the list taken before item 74. The list SHA-256 was `557c2ec0bfebbc44a0790a93dd699edec3eac992e7d5e67ad9b4dde2941b8646`. Both window resize checks and all eight example or replay scripts passed.
- The final headless checks agreed byte for byte between Debug with the original GLBs and ReleaseSafe with the pack. Rebuilt both test roots in isolation using the source subset from the Linux bundle. All 363 tests passed. The source launcher and the baseline x86-64 viewer gave the same pixels on the showcase paddock camera.
- The portable build loaded all 85 models and 102 textures in the generated park at tick 18,561. It reproduced the one-minute save from that point on one and four threads. Its CLI also built and opened the small park from `engine/examples/open.json`.

After the last native change the game passed 18 quick tests including `NATIVETEST PASS` and eight focused tests (`060e2e2078dd68d6` and `cb6495aa685f6f1f`). The full game suite passed 128/128 with two jobs. Verification def2be3eb166ad3f (baseline 32d79a6fd084a3da).

Sharing the pose and livestock drawing code changed the native binary. The quick, focused and full post-change runs agreed on the game source and release library SHA-256. The full run kept the earlier 128-test selection. All six TICKS lines matched the pre-change run byte for byte, at 30 and 144 FPS and with one and eight threads. These are the three distinct lines.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

1. Check movement, shading and frame time on a physical GPU. The cloud runs use software Vulkan. Steep banks can still cause toe clipping or a tight knee bend.
2. Restore the game details that the capture lacks, including individual staff profiles, several gestures and continuous gate, wheel and rotor animation. Parked aircraft remain at their docks. Match the richer ground and material effects as part of the rendering work in item 77.
3. Keep animation state cosmetic across reloads. A glance may restart. Breeding, sustained flight and the other missing simulation rules need gameplay work beyond this viewer change.
