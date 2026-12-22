# Draw the sun's shadow in one pass (item-182)

Status: open

Godot 4.7's Compatibility renderer draws a DirectionalLight3D that casts
shadows in an additive pass, so on Medium and up every sunlit surface runs
its whole `fragment()` twice. This work draws the sun's shadow map ourselves
and adds the shadowed sun inside the game's shaders, so each surface shades
once. It is **opt-in** (`--own-shadow`) because the cloud's software renderer
shows it slower. A real GPU has to decide.

## Done (dev)

- 2026-12-20 (item-202, [smooth-shadows](../godot.md#shadows)): the maps' texel grid is snapped from an anchor near the view with a fixed width, so the turning sun no longer makes their edges crawl.

- `godot/scripts/sun_shadow.gd` (`SunShadow`): one SubViewport per cascade
  (1 walking, 2 Medium/High, 4 Ultra) with an orthographic camera that sees
  only visual layer 20 (`CASTER_BIT`). The cascades are fitted exactly as Godot fits them
  (`RendererSceneCull::_light_instance_setup_directional_shadow`: split
  distances, sphere, texel snap, pancake 20 m, no casters beyond it as in
  Compatibility). It sets the `sun_*` shader globals (`godot/project.godot`).
- `godot/shaders/sun.gdshaderinc` (included by `common.gdshaderinc`):
  - In a cascade pass, the caster writes its linear depth from the cascade
    camera (/4096 m) as 24 bits in RGB. ALBEDO is chosen so Godot's own
    sRGB round trip lands on exact bytes (`sun_caster_albedo`).
  - Receivers use a 4-texel bilinear compare (Medium) or 5 of them (High+),
    normal offset and fade as Godot.
  - `sun_radiance` is Godot's light_compute: **Lambert** diffuse (Godot
    4.7's default, not Burley) and Schlick-GGX.
  - `sun_compose` rebuilds what base pass + additive pass wrote. The sum is
    formed in sRGB after fog, exposure and (scene-mode) tonemap.
- The sun term (`sun_emission`) is in model, model cutout, ground (incl.
  the title stage), water, glass, world overlay and far trees.
- Casters are twins drawn on layer 20 with depth-only shaders:
  `zig_model_caster`, `zig_model_caster_cutout`, `zig_ground_caster`. A
  new model or ground material that should cast needs a twin, not a branch.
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
- **Time.** All runs are `--shot-time 10`, ms per frame, Godot shadow vs own.

  | View | Godot | Own, first version | Own, now |
  |---|---|---|---|
  | avenue Medium | 362 | 538 | 336 |
  | woodland Medium | 192 | 335 | 223-249 (noisy) |
  | avenue High | 1433 | 2645 | 1649 |
  | avenue Ultra | 2673 | 5088 | 3082 |

- **Why the first version was slow** (Matt asked, 2026-12-20). The
  cascade passes drew every caster with the full game shader. In a color
  pass Godot keeps all of the vertex outputs and the fragment code. Godot's
  own shadow pass uses a stripped depth-only variant. Empty cascades cost
  9 ms, and maps at 1/16 size saved only 80 ms. So the cost was per vertex
  and per caster, not per pixel.
- **Fixes:**
  - Casters are now separate twin instances with depth-only shaders:
    `zig_model_caster.gdshader`, `zig_model_caster_cutout.gdshader` and
    `zig_ground_caster.gdshader` (`host._slot_layers`, `_terrain_layers`).
  - Two-split maps have Godot's texel count (S/sqrt 2 square, not S).
  - The High+ 5-tap filter reads the 12 texels it shares instead of 20. It
    cost about 415 ms on High in software.
- **What is still extra:** casters. Own avenue High draws 1.12 M caster
  primitives vs Godot's 0.89 M. Ultra is 4.68 M vs 2.83 M. Godot also
  culls casters against the camera frustum extruded toward the sun. A
  SubViewport camera can only cull to its own box, and the model slots are
  island-wide multimeshes.
- The look is unchanged by the fixes: means vs Godot of 0.7 to 1.1 levels.

## Choices made

- Opt-in, not default, because of the cloud timing. On a GPU, vertex work
  is cheap and the saved second fragment pass over the screen may win.
  That is unmeasured.
- Linear depth (not the projection's), BACK_M 0 (Godot clips casters
  beyond the pancake), square maps with Godot's texel count (Godot's
  two-split rect is S x S/2), 3 cm depth bias.
- The High+ filter taps are 1 texel apart on both axes. Godot's two-split
  rect makes its taps 1 x 2 of its own texels.
- Caster cutouts keep browsing and dying leaves (`leaf_alpha`, shared
  with the cutout pass) but not the camera-based leaf fades.

## Left

1. Time `--own-shadow` against the default on dellpc (High, Ultra) and,
   if reachable, mjapc (Medium). Use the same `--shots --views` set with
   `-- --shot-time 10`, or the benchmark. Only make it the default if it is
   faster there.
2. If it must get cheaper still: cull casters per cascade the way Godot
   does (camera frustum extruded toward the sun). That needs per-cascade
   caster layers and finer slots, or Zig choosing the casters per cascade.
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
