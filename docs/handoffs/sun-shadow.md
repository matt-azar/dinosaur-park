# Draw the sun's shadow in one pass (item-182)

Status: open

Godot 4.7's Compatibility renderer draws a DirectionalLight3D that casts
shadows in an additive pass, so on Medium and up every sunlit surface runs
its whole `fragment()` twice. This work draws the sun's shadow map ourselves
and adds the shadowed sun inside the game's shaders, so each surface shades
once. It is **opt-in** (`--own-shadow`) because the cloud's software renderer
shows it slower. A real GPU has to decide.

## Done (dev)

- `godot/scripts/sun_shadow.gd` (`SunShadow`): one SubViewport per cascade
  (1 walking, 2 Medium/High, 4 Ultra) with an orthographic camera that sees
  only visual layer 20 (`CASTER_BIT`). The cascades are fitted exactly as Godot fits them
  (`RendererSceneCull::_light_instance_setup_directional_shadow`: split
  distances, sphere, texel snap, pancake 20 m, no casters beyond it as in
  Compatibility). It sets the `sun_*` shader globals (`godot/project.godot`).
- `godot/shaders/sun.gdshaderinc` (included by `common.gdshaderinc`):
  - In a cascade pass, the caster writes its linear depth from the cascade
    camera (/4096 m) as 24 bits in RGB. ALBEDO is chosen so Godot's own
    sRGB round trip lands on exact bytes.
  - Receivers use a 4-texel bilinear compare (Medium) or 5 of them (High+),
    normal offset and fade as Godot.
  - `sun_radiance` is Godot's light_compute: **Lambert** diffuse (Godot
    4.7's default, not Burley) and Schlick-GGX.
  - `sun_compose` rebuilds what base pass + additive pass wrote. The sum is
    formed in sRGB after fog, exposure and (scene-mode) tonemap.
- Shaders with a caster branch and the sun term: model, model cutout,
  ground (incl. the title stage), water, glass, world overlay. Far trees and
  overlays get the sun term only.
- `host.gd`:
  - `--own-shadow` turns it on. The sun then casts nothing and lights
    nothing (cull mask 0), and the main camera skips layer 20.
  - Zig's shadow-only offscreen casters become ordinary instances on
    layer 20 while the maps are on, because Godot draws SHADOWS_ONLY in no
    camera. With Godot's shadow they stay SHADOWS_ONLY on layer 1, as
    before.
  - `--shot-time N` prints SHOTTIME/SHOTPASS per shot.
  - `--shadow-maps` saves the cascades beside each shot.
  - `--rendercount` prints RENDERCOUNT_PASSES (visible vs shadow draws).

## Measured (cloud, llvmpipe, 960x540 showcase, frozen views)

- **Double pass confirmed:**
  - Medium has 227 visible draws with Godot's shadow vs 184 without.
  - In a test project, 6 draws became 13 with a shadowed sun.
- **Look:** 16 views (Low, Medium, High, Ultra; times 0.08, 0.15, 0.3,
  0.92), own vs Godot, mean difference in 8-bit levels:

  | Views | Mean difference |
  |---|---|
  | Low | 0 (identical) |
  | Medium avenue | 0.46 |
  | Medium woodland | 1.07 |
  | Medium woodland at time 0.15 | 1.02 |
  | Medium canopy | 0.10 |
  | Medium lagoon | 1.4 |
  | High and Ultra | 0.5 to 1.0 |

  What remains is leaf-edge speckle where the two maps' texels differ.
  Pictures (Godot left, own right) are in project files
  `agent-shots/2026-12-20-sun-shadow/`. In a test scene the lighting math
  matches Godot to within 1 level.
- **Time (avenue Medium):**

  | Setup | ms per frame |
  |---|---|
  | Godot shadow | 307 |
  | Godot, no shadow | 220 |
  | Own | 538 |
  | Own with empty cascades | 229 |
  | Own, no sampling | 515 |
  | Own with maps at 1/16 size | 461 |

  - So in software the cost is the cascade passes, mostly per-vertex and
    varying work. Godot's shadow pass uses a stripped depth-only shader
    variant, while the cascade viewports run the full color variant.
  - Primitives are similar (383 K Godot vs 465 K own).
  - High avenue is 1380 vs 2645 ms. Ultra is 2691 vs 5088 ms.
  - Receiver sampling costs about 25 ms, which is cheap.

## Choices made

- Opt-in, not default, because of the cloud timing. On a GPU, vertex work
  is cheap and the saved second fragment pass over the screen may win.
  That is unmeasured.
- Linear depth (not the projection's), BACK_M 0 (Godot clips casters
  beyond the pancake), square maps at Godot's atlas size (Godot's two-split
  rect is S x S/2), 3 cm depth bias.

## Left

1. Time `--own-shadow` against the default on dellpc (High, Ultra) and,
   if reachable, mjapc (Medium). Use the same `--shots --views` set with
   `-- --shot-time 10`, or the benchmark. Only make it the default if it is
   faster there.
2. If it must get cheaper: give casters their own instances with a minimal
   material (model vertex code, empty fragment) instead of a branch in the
   full shader. Or skip varyings in `vertex()` when
   `CAMERA_VISIBLE_LAYERS` has the caster bit.
3. Not checked: walking view (orthogonal map) pictures, indoor rooms,
   ShaderWarm warming the caster variants (`shader_warm.gd` untouched).
4. The world overlay's rain/tint branches (ALBEDO 0) miss Godot's small
   specular in own mode.

## Tests

- `tests/run_all.sh -q`: ENGINE PASS.
- Matched shots:
  `tools/godot.sh --xvfb --mute --showcase --size 960x540 --fixed-size --shots DIR --views FILE [-- --own-shadow --shot-time 10]`.
  Views are the showcase cameras of `tests/fixtures/parity.json` with
  `light_time` and `quality`. Compare against the same command without
  `--own-shadow`.
