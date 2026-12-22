# The Godot frontend

Godot 4.7 (GL Compatibility) draws the Zig game on the desktop. Read this before changing `godot/`, `src/godot.zig`, `src/godot/`, the interface in `src/ui/` or how the game's keys, console and voices reach the player. [Orientation](orientation.md#what-runs-where) says how to run each frontend and the [roadmap](standalone-roadmap.md) holds the 0.5.0 milestones. Performance rules and figures are in [perf/godot.md](perf/godot.md) and the drawing choices still under way are in [the 0.5.0 plan](handoffs/godot-return.md).

## Host contract

One `ParkHost` object ([src/godot.zig](../src/godot.zig)) is one game. Zig runs simulation, interface, input and presentation and records what to draw ([gpu.zig](../src/godot/gpu.zig)). [host.gd](../godot/scripts/host.gd) reads the record and draws it with Godot's lights, sky and materials (item-152, item-154). These rules are easy to break:

- **Key codes travel as 64-bit floats.** `ParkHost.input` takes a `PackedFloat64Array`. A 32-bit float rounds SDL's extended codes (`0x400000xx`), so F keys, Ctrl and arrows arrive as the wrong key. A new key needs a line in `KEY_MAP`.
- **Triangles are wound the other way.** Zig meshes are counter-clockwise and Godot's front faces are clockwise. `partIndices` and the terrain upload swap two corners. Without that every outside face is lit from the side away from the sun.
- **Shaders write through `to_output()`.** `OUTPUT_IS_SRGB` is true in Compatibility even with Filmic tone mapping. A shader that converts by itself comes out too dark.
- **Pass a plain `vec4` uniform as `Vector4`, never `Color`.** Godot drops a `Color` when the material is duplicated. That once lost the vehicle glass.
- **`draw_start` is a uniform on one material copy per draw slot.** Instance uniforms run out in Compatibility.
- **Overlay normals stay unpacked** in `ARRAY_CUSTOM1`, because tracks and dust keep flags and ages in them. In the 2D interface the drawing mode is in `UV.x`: -2 is a solid shape, 0 to 1 is atlas art and 1.5 or more is text.
- **`camera()` lanes are read by number.** The host works out fog, sky color, golden hour, sun strength and wind itself, the 0.3.1 way. A Zig change to those camera values does not reach the Godot game. When Zig gains a new visual value, check that a shader or `host.gd` reads it.
- **`src/godot_traced.zig` repeats each root declaration** of `src/godot.zig` for the Tracy build.
- **The packaged game finds its files itself** (`_resolve_base_dir()`): beside the executable, or beside the `.app` on a Mac so that the bundle's signature stays valid.
- **glTF texture clamping (`FLAG_CLAMP`) is ignored on purpose.** Honoring it needs a second variant of every model shader and gains at most a thin line at texture edges.

[tools/godot.sh](../tools/godot.sh) rebuilds the model pack when `assets/`, `data/game.json` or its scripts change. It retries the first Godot import once, because Godot 4.7 can crash while creating a new `.godot/`.

Check the host with `tests/godot_host.sh` (`--g2a-only`, `--g2b-only`, `--flow-only`, `--m3-only` or `--m4-only` for one part). It compares every recorded key case with the headless game, compares checkpoint hashes with the SDL viewer, plays title to Continue and quit, and checks lights, rooms and far trees.

## Look

The reference is 0.3.1's lighting and drawing policy with Living Paleoart surfaces (item-156).

- [policy.zig](../src/godot/policy.zig) holds the draw ranges, mesh error, fence and building detail and shadow reach. Ranges are measured from the camera. Past 0.3.1's 260 m zoom they stay where the 260 m view put them, so the far zoom never adds triangles.
- Ground and water are 64 m chunks. A piece wider than 96 m is unbounded and always drawn.
- Opaque models and cutout models use separate shaders, so the opaque ones keep early depth testing. Far trees are one MultiMesh of pictures with each tree's stripped leaves and strain.
- The room camera must be free of a fixed capture view. `enterRoom` clears `scene.capture`.
- The water mixes the mirrored sky into its lit color, not into emission. As emission it stayed bright and cool at low sun.
- The fog is thinned past a 260 m reach and keeps 0.3.1's view distances, so a shorter draw range is no hazier.
- “Nights in a reserve” sets `NIGHT_SHARES` and the sky's darkness.
- The ground is 0.4.0's style. `--ground 031` or `DINOPARK_GROUND=031` shows 0.3.1's tiled ground for comparison.

On matched 1280x720 Medium views, M3 drew 16% fewer triangles than 0.3.1 from overhead and 23% fewer in the street. That was before Medium was made lighter.

`tools/godot.sh --shots DIR --views FILE` takes fixed pictures. Add `--xvfb --fixed-size --size 1280x720` for an exact size, because a tiling window manager resizes real windows. `--rendercount` prints draws by kind.

## Presets

Low, High and Ultra keep 0.3.1's preset values (item-158). Medium sits between Low and High by Matt's choice of 2026-12-19 (item-163). The tables are `VIEW_M`, `LOD_PIXELS`, `NEAR_R` and `CLUTTER_DIST` in `policy.zig`, `SHADOWS` and `CLUTTER_DENSITY` in `host.gd` and the presets in `preferences.zig`.

`tools/godot.sh --benchmark all -- --nohud` runs 0.3.1's six-shot route over all presets. A digit from 0 to 3 runs one. Reports go to `user://benchmarks/`.

Gate figures on `dellpc` (GTX 1660 Ti, 1280x720, Showcase, vsync off, commit `7b04c8c1`, 2026-12-19, before the lighter Medium):

| Preset | Whole route, fps | 1% low | Walk, fps |
|---|---:|---:|---:|
| Low | 118.4 | 69.1 | 154.9 |
| High | 77.9 | 41.6 | 96.9 |
| Ultra | 71.7 | 45.4 | 90.1 |

From a cold start, first entering walk mode took 37.6 ms on High. High's walk had one unexplained frame of 173 to 294 ms.

## Shader warm-up

Matt asked on 2026-12-20 for every shader to compile behind the title screen on the first launch after a build, and for no setting to force a recompile in play (item-199).

**Nothing may switch a shader variant in play.** Godot compiles a material again the first time it is drawn with a new set of switches:

- fog on or off, and sun scatter in the fog above or below 0.001
- a sun or no sun, its shadow layout (two or four splits) and its soft-shadow filter
- point or spot lights touching the object
- tone mapping in the scene or after it, which glow and 3D resolution decide
- instancing, depth and shadow passes

When you change an environment, light or shadow setting at run time, keep it on one side of its switch, as `SUN_SCATTER_FLOOR` does at dusk. Otherwise add the state in [shader_stage.gd](../godot/scripts/shader_stage.gd) `_build`. A new shader or material needs a speck in `ShaderWarm.make_specks` ([shader_warm.gd](../godot/scripts/shader_warm.gd)).

- The title stage draws the specks offscreen in every state of the current preset and starts again when the preset changes. It stops when a park starts loading. The rest then compiles behind the loading screen.
- `warm_all_parts` uploads every model part once per park, so the first close view does not stall.
- The browser compiles only two states on the title. The others compile on first use.
- [compile_watch.gd](../godot/scripts/compile_watch.gd) prints `[compile]` in any build when a shader compiles in play. Treat that line as a bug.

`tests/godot_shader_warm.sh [--quality Q]` starts from empty caches and fails on any `[compile]` line by day, at night, on foot or indoors. It takes about 10 minutes in the cloud. In the cloud (llvmpipe, 640x360, Medium, 2026-12-20) the title stage took 145 to 159 s from empty caches and 26 s from full ones.

## Shadows

Matt reported flickering and then jumping shadows on 2026-12-20 (item-202). Godot snaps the shadow map's texels in light space from the world's origin, so any turn of the sun slides the grid under every shadow edge.

- `_shadow_basis` and `lock_turn` in `host.gd` hold the light still while the view is still, until the sun is `SUN_LAG_DEG` (2°, about 5 s at speed 1) ahead. While the view moves the light catches up by 1° a second. Past the lag it follows every frame, turning about the axis through the ground being looked at. **Never step the light.** Steps of 0.5° were the jumps Matt saw.
- The lag shrinks to nothing within 4° of the horizon, so the light never sets before the sun's disc. The disc and the far trees use the true sun.
- Walk mode uses two shadow maps, with the near one over the first 12% of the range (`WALK_SPLIT`). One map made thin beams flicker.
- On Medium the terrain casts no sun shadow but still receives them.
- `--sun-lock 0` turns the lock off for comparison and `--shadow-walk` shows walk mode's shadows in any view. The opt-in `--own-shadow` is described in [sun-shadow.md](handoffs/sun-shadow.md).

Beside the Viewing Tower on High with the world frozen (cloud, llvmpipe, commit `38e07573`), a still view changed 0.000% of pixels a frame, against 4.92% with a freely turning sun. Run `godot --headless --path godot --script res://scripts/sun_lock_test.gd` after any change here. It must print `SUNLOCKTEST PASS`.

## Desktop packages

[Desktop builds](standalone-desktop.md#godot-desktop-packages) has the commands, sizes and checks (item-159). Lasting rules:

- Packages use Ogg Vorbis audio. With WAV the Mac package passed the 900 MB limit. `compact_audio` turns on only when `tools/godot-native.sh` links the decoder. A development build does without it.
- `import_etc2_astc` in `project.godot` must stay on for the universal Mac export.
- No script uploads anything.

## Console

Matt asked on 2026-12-20 for a console that helps diagnose problems (item-172). [diagnostics.gd](../godot/scripts/diagnostics.gd) prints frame figures and [dev_console.zig](../src/presentation/dev_console.zig) prints the park's lines.

| Line | When |
|---|---|
| `[system]`, `[graphics]` | At start. `[graphics]` again when preset, view or window size changes |
| `PARK`, `[loaded]`, `[loading]` | Once per park |
| `[frames]`, `[cost]` | Every 10 s in a park: frame rate and hitches, then where the time goes and what bounds the frame |
| `[hitch]`, `[stall]` | A frame over 50 ms and 2.5 times the average, or over 500 ms. `[hitch]` prints once per cause every 10 s |
| `[rebuild]` | The first park mesh rebuild after an edit, then a count |
| `[refused]` | A command the simulation refused, with who asked and why |
| `[warm]`, `[compile]` | Shader warm-up, and shaders compiled in play |

- Identical lines within 10 s are printed once and then counted. Keep new lines quiet in the same way.
- `[frames]`, `[hitch]` and `[stall]` end with where the camera is. In the map view `[frames]` adds `--camera X,Y,Z,D,YAW,PITCH`, which `./play --showcase` accepts to open that view again.
- The list of refused commands is never saved or read by the simulation.
- `PARK_CONSOLE=0` turns the console off.

## Interface

Matt decided on 2026-12-18 that the interface goes back to 0.3.1's look, layout and wording (item-157), and on 2026-12-19 the same for the start menu and loading screen (item-161). Features that 0.3.1 lacks stay. Approved differences are in [engine changes](engine-changes.md).

- `zig build test-uidiff` compares 47 views with a recording of 0.3.1 at 1600x900 and 100% scale. The [tool guide](../tools/uidiff/README.md) covers contact sheets, recording again and the lists of known, accepted and unstable rows. A new `DIFF` row is a regression unless an element only moved. Put a row in `accepted.tsv` only for a difference noted in engine changes.
- `known.tsv` holds about 2,250 rows. Most come from the two example parks being in different states, from click areas that 0.3.1 does not record, and from shapes that the two games draw in different pieces.
- The comparison does not see other interface scales, the minimap picture, or states absent from the example park, such as nests, emergencies and vehicles.
- Labels and controls sit on a striped band that lights up under the pointer (Matt, 2026-12-20). A new two-column list calls `kit.pair` ([kit.zig](../src/ui/management/kit.zig)) before drawing its row. Register the control after the band so that the control wins the click.
- One-pixel outlines go through `Canvas.snapRect`, `outlinedBox`, `ruleAlpha` or `plate` in [hud.zig](../src/ui/hud/hud.zig), so they stay sharp at fractional scales.
- The office computer keeps its own layouts (`c.window != null`). Do not restyle it with the management windows.
- The guest inspector moves beside the minimap on short screens. Without that, emergency text and need bars are cut off at 960x600.
- Money is always shown in whole dollars.
- A title tab clears the sibling windows (`Scene.clearTitleModals`), which a test in `ui_diff_test.zig` checks.

## Keys

Matt's split of 2026-12-12, restated on 2026-12-20 (item-192): **F uses** (talk, enter, sit, order, get out) and **E drives**. E takes the controls of every vehicle, including the helicopter and a bus waiting for passengers. Passengers board with F at the bus stop or safari station.

When F points at something else and a vehicle is in reach, the prompt names both keys through `Target.wheel` in [interaction.zig](../src/game/player/interaction.zig). `key_split_test.zig` checks all seven vehicle kinds. Compare every key with 0.3.1 with `zig build test-inputdiff` ([tool guide](../tools/inputdiff/README.md), [open work](handoffs/input-diff.md)).

## Voices

A spoken line takes 10 to 60 ms to decode, so it never decodes in the frame (item-177). `Context.request` in [audio.zig](../src/presentation/audio/audio.zig) starts a short-lived thread and `collect` hands the clip to the mixer in a later frame.

- A line still decoding counts as speaking, so advisers, guests and conversations keep waiting for each other.
- The newest line for a slot wins. Leaving the park drops waiting lines, and `destroy` joins every thread before the decoder goes.
- A build without threads, or with all six places busy, decodes in the frame.

## Waiting on Matt

- **Start menu tabs take two rows.** 0.3.1 had one row with arrows. Two rows keep every tab in sight but make the window 30 pixels taller.
- **Shadows pause while you stand still.** They wait up to about five seconds behind the sun and catch up as you move. Does this look right on your laptop?
- **Which ground do you prefer?** The game has sharper grass clumps and richer dirt. `--ground 031` shows 0.3.1's softer ground.
- **A dead dinosaur cannot be renamed.** 0.3.1 allowed it.
- **The Credits page has a “Copy section” button** and the Load page says you can drop a save file there. 0.3.1 had neither.

## Left to do

Interface and look:

- A dead goat or pig does not say how it died, such as “It starved.” The game does not store the cause (item-161).
- The slow frame rate hint is worded differently from 0.3.1's “The game is running at about N fps...” (item-153).
- Home always turns the map view the same way. 0.3.1 went back to the last heading set (item-142, `camera-home`).
- Tree crowns looked a little darker on their sunlit side than in 0.3.1 (item-156).
- Shadow edges could still crawl past the lag. Softer filtering would help but costs frame time on Intel graphics (item-202).
- A preset change in play still compiles shaders in play. `--own-shadow` has no warm-up states (item-199).

Not yet compared side by side with 0.3.1 in a real view. Matt ended that comparison on 2026-12-22, so these are gaps in what was checked and not known faults. The cases are in `tests/fixtures/parity/` and their observations in `tests/fixtures/comparison/` (item-142):

- Interface, 42 cases partly checked: following guests and vehicles, live rebinding, very small or dense screens, menu settings after a restart, adviser cards and alerts, chart hover, and most minimap overlays.
- Look, 37 cases never viewed and 46 partly: night by a cabin, haze and clouds, cliffs, roads and bridges, shallows and wakes, foreground trees, signs, room interiors, people up close, dinosaur skin and the rifle.
- Sound by ear: music, fountains, footsteps, tools, vehicles, calls and camp.
- Smooth motion between ticks at high refresh rates.

On real machines:

- Run the Windows package on Windows and the Mac package on a Mac (item-159).
- Run the Low route on `mjapc` with `tools/godot.sh --benchmark 0 -- --nohud`. The goal is 30 fps (item-158).
- Time the title warm-up from empty and full caches, and run its test on Low, High and Ultra (item-199).
- Look at shadows on foot and in a slow pan, and time walk mode's near map on `mjapc` and `dellpc` (item-202).
- Listen to guests and advisers while walking (item-177).
- Check on Intel graphics that `[cost]` names the right limit, because its render CPU figure can include waiting on the driver (item-172).

Tools:

- `tools/comparison/ledger.py` stops at its own count check. It expects 71 leads and the fixtures now hold 70.
- `tools/godot-desktop.sh` does not check a hash of the Godot export templates it downloads (item-159).
