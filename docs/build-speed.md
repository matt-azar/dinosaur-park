# Build speed of `./play`

Matt, 2026-12-20: "Is there a way to make compile time faster so I can iterate
through builds faster". Measured in a 4-core cloud container (no GPU) on dev
010a7038. A faster desktop does each LLVM step in less time, but the ratios hold:
each Zig build is one LLVM job on one core, so more cores do not help it.

## What `./play` does after a pull (`tools/godot.sh`)

| Step | When it runs | Before | Now |
|---|---|---|---|
| Host library, `zig build godot` ReleaseFast | always (Zig skips it if nothing changed) | 231 s after any edit under `src/` or `data/` | 183 s (no debug info) |
| Park CLI, `zig build install` | when `src/`, `data/` or `build.zig` changed | 133 s (ReleaseSafe) | 3 s (Debug) |
| Showcase save | when the CLI was rebuilt | 0.7 s | 4 s (Debug CLI) |
| `models.dp` repack | when `assets/`, `data/game.json`, `data/models.py` or `tools/models.sh` changed | 3 s | 19 s (Debug CLI) |
| Godot import | when a file under `godot/` changed | 4-7 s | same |
| Nothing changed | | about 1 s | same |

So a pull that touches Zig code went from about 6 minutes to about 3 here. A
pull that only touches `godot/` (GDScript, shaders) builds nothing in Zig.

## The choices

- **Park CLI in Debug.** It only writes the showcase save and packs the models.
  Debug and ReleaseSafe write byte-identical `showcase.save` and `models.dp`
  (checked with `cmp`). Debug builds with Zig's own x86-64 backend in seconds
  instead of LLVM's minutes. `DINOPARK_CLI_OPTIMIZE=ReleaseSafe` brings the old
  build back.
- **Host library without debug info** (`-Dstrip=true`, added to `build.zig`):
  about a fifth less LLVM time, same machine code, so no frame cost. The library
  drops from 81 MB to 43 MB. Crash backtraces and profilers lose function names:
  `--tracy` keeps them, and `DINOPARK_SYMBOLS=1` keeps them for any build.
- **`./play --quick`**: the host library in Debug, about 8 s to build after an
  edit. The Zig side then runs about 7 times slower (1.27 ms a simulation tick
  instead of 0.19 ms on the showcase, `park run showcase.save 12000`), so it is
  for checking UI, gameplay and art changes, never for frame rate. Switching
  back to a normal `./play` rebuilds ReleaseFast once.

- **Checksums and textures in the Debug host** (2026-12-22): unpacking the model
  pack took over 40 s in Debug before the first frame. A Debug host now links
  that work as a small optimized object (`src/host_codec.zig`, called through
  `src/integration/quick_codec.zig`), and the Showcase draws its first frame
  about 15 s after launch in the cloud container. Other builds are unchanged.

## Tried and not taken

- Zig's own backend in ReleaseFast (`use_llvm = false`): 4 s to build but about
  5 times slower than LLVM at run time, so no better than Debug.
- Zig's incremental compilation (`-fincremental`): only for its own backend,
  and Debug already builds in about 5 to 8 s.
- LLVM has no parallel code generation in Zig 0.17, so one module stays on one
  core. Splitting the game into several separately optimized libraries would
  need a C ABI between them: not worth it.

## Shader compiles on the first launch

Godot 4.7's Compatibility renderer keeps its own shader cache
(`user://shader_cache`). Measured by the thread "Fix low frame rate after
loading a park" in the cloud (llvmpipe, Medium): a cold first launch compiled
about 85 s of shaders under the loading screen, a second launch none. Its
title-screen warm-up (`docs/godot.md`) takes 145-159 s from
empty caches and 26 s with full ones, only while the title is up, and stops when
a park starts loading. So only a pull that changes shaders pays the compile, and
a shaders-hash key is not needed unless the 26 s matters on a real GPU.
