# Compile every shader on the title screen (item-199)

Status: done

Matt (2026-12-20): "a several-second-long hitch on the first load" after a fresh build. He said yes to compiling every shader the game can use behind the title screen on the first launch after a build, so later loads compile nothing, and to stopping settings that force a recompile mid-game.

## How Godot 4.7 Compatibility compiles

A material's shader is compiled per *variant*, the first time it is drawn with a new set of switches (`drivers/gles3/shaders/scene.glsl` specializations, chosen in `rasterizer_scene_gles3.cpp`):

- fog on or off (`DISABLE_FOG`), sun scatter in the fog (`USE_SUN_SCATTER`, on when `fog_sun_scatter > 0.001` and a sun is drawn)
- a sun drawn or not; a shadowed sun is drawn in an extra additive pass (`USE_ADDITIVE_LIGHTING`) whose variant depends on the shadow map: orthogonal (walk mode), 2 or 4 splits (orbit view), and the soft-shadow filter (`SHADOW_MODE_PCF_5/13`)
- point or spot lights touching the object (`DISABLE_LIGHT_OMNI/SPOT`)
- tone mapping in the scene or in a post pass (`APPLY_TONEMAPPING`: post when glow is on or the 3D view is scaled)
- instancing (MultiMesh), depth and shadow passes

Each new variant is written into `user://shader_cache/<Kind>/<hash>/<hash>.cache` (the whole file again, so it grows), and the driver keeps its own cache. A later launch loads them without compiling. The additive sun-pass variants are the dearest: about 2 s each on llvmpipe.

## Done

- `godot/scripts/shader_stage.gd`: on the Title Screen, an offscreen 64x64 SubViewport with its own world, a copy of the park's environment (fog on, glow by preset), the preset's 3D scale and MSAA, its own sun and warm-up point and spot lights, draws ShaderWarm's specks through every state the park can be in at the current preset: each shadow map (orthogonal and splits; none on Low) with sun scatter, plus indoors with no sun, each with no light, the point light, the spot light and both. One speck a frame while frames compile, doubling while they don't. A preset change on the title starts it again. It prints `[warm] title stage: ...` when done. Off with `--no_title_warm` and in the modes that open a park at once (shots, benchmark and the checks).
- `ShaderWarm.make_specks` (shader_warm.gd): the specks, shared by the park's warm-up and the title's. Before the first terrain the ground, cover and water specks carry their own materials of the same shaders. The sky got a speck, and the ground a non-casting one (Medium and below).
- `host.shadow_filter(sh)`: the soft-shadow filter table, used by `_apply_shadows` and the stage.
- `godot/scripts/compile_watch.gd`: once the park's warm-up is done and the loading screen has lifted, checks `user://shader_cache` once a second and prints `[compile] shaders compiled in play at frame N, outdoors|indoors, orbit view|walking, day T, preset P: SceneShaderGLES3 n shader(s) +KB` when it grows. Runs in every build, so Matt's logs show any stall from a compile.
- `tests/godot_shader_warm.sh [--quality Q] [--skip-build]`: from empty caches, Title Screen until the warm-up is done, then the Showcase by day (benchmark route, orbit view and walk mode), at night and indoors; fails on any `[compile]` line or script error.
- Runtime variant switch fixed beside this: the dusk fog-glow switch (sun scatter dropped to 0 at night), `SUN_SCATTER_FLOOR` on dev e8f3ddec (docs/handoffs/dusk-stall.md).

## Rule

Nothing may switch a shader variant in play. Before changing a Godot environment, light or shadow setting at run time (fog on or off, sun scatter to 0, a light's shadow, shadow mode, glow, 3D scale), check the list above: if it is a switch, keep the setting on a value that does not cross it (as `SUN_SCATTER_FLOOR` does) or add the state to `shader_stage.gd`'s `_states`. A new material or shader: make sure `ShaderWarm.make_specks` has a speck for it. `tests/godot_shader_warm.sh` catches what is missed on its route.

## Measured (cloud, llvmpipe, 640x360, Medium, empty caches)

- Before: the park's first three frames under the loading screen compiled about 85 s of shaders (MESA_SHADER_DUMP_PATH dump, 189 shader files), the rest of the route nothing.
- Title warm-up from empty caches: 145-159 s, 48 frames, longest frame 9-10 s (the first: post-process and the first speck). Every title frame in it is 2-4 s on llvmpipe; a real GPU should be several times faster (not measured on Matt's laptops).
- Title warm-up with full caches (second launch): 26 s on llvmpipe, 76 frames, longest 2.3 s (the first), no compiles. It runs only while the title is up and stops when a park starts loading, so it never delays a load. Not measured on a real GPU; if it shows there, key it to a hash of godot/shaders/ and the preset (the build-speed thread's suggestion).
- After the title warm-up: the Showcase by day (orbit views and walk mode), at night and indoors compiled no shader (0 dump files, no `[compile]` line); first walk-mode entry 0.3-0.4 s vs 15 s before.
- Positive check: `--gpucost` turning sun shadows off in play printed a `[compile]` line.

## Tests

- `tests/godot_shader_warm.sh --skip-build` (Medium): PASS, about 10 min in the cloud.
- Independent review (subagent, code read) found the test's night run running at day and other presets falling back to Medium, the stage keeping its states across stops, the 3D scale cap at 100% (the park allows 125%) and the stage running while a park loads. All fixed before the commit.

## Left

- Not measured on mjapc or dellpc (Matt: no mjapc runs for now). How long the title warm-up takes there from empty and full caches, and how choppy the title is meanwhile.
- If the player opens a park before the title warm-up is done, the rest compiles under the loading screen (item-198's covered ShaderWarm), as before.
- A preset change in play still compiles its variants then (ShaderWarm reset, uncovered).
- High, Low and Ultra are not run through the test yet (`--quality high` etc.; about 10 min each in the cloud).
- `--own-shadow` (opt-in) has no stage state and its caster shaders no specks.
- Only the route in the test is checked: rain, fire, vehicle headlights and other light uses are covered by the light states but not driven by the test.
