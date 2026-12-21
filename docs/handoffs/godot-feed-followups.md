# Godot feed follow-ups after item-212

Status: open

Starter note from Claude@cloud-drawslots, December 21, 2026. Matt said "yes" (20:41 UTC) to the next two items after [item-212](item-212.md) (model draw slots in Zig), plus one source for three rules. Nothing below is started.

## The work

1. **Terrain chunk visibility on Huge.** `host.gd` `_update_terrain` (around line 2229) sets visibility on every terrain, water and cover chunk each frame, and runs a distance-to-box test per cover chunk, plus about 20 shader parameters. Huge has about 1,300 chunks. Cloud `[cost]` lap "terrain chunks" on a full Huge reserve (`park new 7 768 --mode reserve --stock full`): 0.7-0.9 ms. The item-212 pattern applies: Zig decides and returns only the chunks whose visibility changed (`src/godot/model_slots.zig` shows the shape, ops as a PackedInt32Array). Set node visibility only on change. The materials and global shader parameters stay in Godot. Check whether the 20 parameter sets also change only on change.
2. **Overlay mesh rebuilt every frame.** `host.gd` `_draw_overlays` (around line 1618) builds a new mesh from Zig's overlay arrays every frame: lap "far trees and overlays" 0.4-0.7 ms in cloud (Showcase and Huge). Have Zig hand out a change counter (or a hash of the overlay vertices) and skip the rebuild when it is the same.
3. **One source for three rules.** These are written in both languages. Make Zig the only copy and send the values (for example in `host.camera()`, or a small call read when the preset changes):
   - `CLUTTER_DIST` (`host.gd:71`) and `clutter_dists` (`src/godot/gpu.zig:1241`)
   - `VIEW_M` (`host.gd:67`) and `policy.VIEW_M` (`src/godot/policy.zig:11`)
   - `night_at` (`host.gd`, about line 1219) and `policy.nightAt` (`policy.zig:120`). **They already differ**: Zig wraps the phase and clamps, GDScript does neither. Find which callers can pass a phase outside 0..1 and say in the handoff whether anything on screen changes. If it does, it is a fix, and it needs before-and-after pictures at dusk and dawn.

The look must not change (except a confirmed fix in 3). Prove it with `--shots` before and after, compared pixel by pixel, as item-212 did, and time it with Matt's new fixed benchmark `tools/bench/compare.sh BASE .` (docs/profiling.md "Fixed benchmark"; `--xvfb` in the cloud gives CPU figures only).

## Claims

`host.gd` is claimed by item-173 and `src/godot.zig` by item-198. item-212 made small edits outside their changes under rule 13. Do the same, or coordinate. `src/godot/gpu.zig` is item-173's too.

## Cloud setup that worked

- Zig: `pip install /mnt/project-files/tool-cache/ziglang-0.17.1-*.whl`, symlink its `zig` into `~/.local/bin`. Godot: unzip `/mnt/project-files/tool-cache/Godot_v4.7-stable_linux.x86_64.zip`, link it as `~/.local/bin/godot`.
- `DINOPARK_CACHE=~/.cache/dinopark`, `MESA_SHADER_CACHE_DISABLE=true`, own `XDG_DATA_HOME` and `XDG_CONFIG_HOME`.
- `zig build godot -Doptimize=ReleaseFast -Dstrip=true` takes about 4 minutes. Then `tools/godot.sh --xvfb --mute --no-build --showcase --size 640x360 --fixed-size --quality medium --benchmark 40 --warmup 8` prints a `[cost]` line every 10 s with the laps.
- `tests/godot_host.sh --skip-build --m3-only` and `--flow-only` print FAIL in the container for the missing ALSA device only. Read the PASS lines.
- `zig build test` takes about 15 minutes. The `park` module failed once under load and passed on a rerun.
