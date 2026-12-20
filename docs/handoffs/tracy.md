# Tracy profiler in the desktop build (item-181)

Status: open

Matt approved item 2 of the open-source engine review on 2026-12-20: the Tracy profiler (BSD-3) in the desktop Godot build only, off by default and free when off, so each hitch and slow frame can be traced to its zones. How to use it: [profiling](../profiling.md).

## Done

- `src/kernels/trace.zig` (exported as `park.trace`): zones, frame marks, plots, messages, thread names. Enabled only when the build's root declares `trace_enabled = true`, so every other build (CLI, SDL viewer, browser, tests, `tools/godot-native.sh` packages) compiles it to nothing and links no Tracy code.
- `zig build godot -Dtracy=true` (`./play --tracy`, `DINOPARK_TRACY=1`) builds the host from `src/godot_traced.zig` and compiles the vendored Tracy 0.14.1 client (`src/trace/`, see its README) with TRACY_ON_DEMAND.
- Zones: the host frame (input, simulation, scene draw and its parts, park mesh rebuild, opening a park, title), each sim tick and its four groups of systems, the worker pool, autosave (checkpoint in the frame, write on its thread), saving in the frame, speech decode, audio mix, and from `diagnostics.gd` Godot's script part and Godot's own drawing. Plots: ticks a frame, Godot render CPU, GPU, draw calls, triangles, video memory.
- `tools/tracy/probe.py`: checks a traced game without the profiler window (cloud threads).

## Measured

- Cloud (Xeon 4 threads, llvmpipe, 640x360 Showcase, ReleaseFast, `./play --tracy --xvfb --showcase --mute`): `tools/tracy/probe.py --seconds 10` received 56 frames, the 16 zone kinds above that run in that scene (no worker-pool jobs, autosave or audio in 10 s, audio muted) and all 6 plots. `TRACY PROBE PASS`.
- The ordinary `zig build godot -Doptimize=ReleaseFast` library has no Tracy symbol (`nm -D ... | grep -ci tracy` = 0) and ran the Showcase with no script error.
- No timing on Matt's laptops yet.

## Choices made

- Tracy **0.14.1**, not 0.15.0: conda-forge has a 0.14.1 profiler window and capture tool (installable with pixi without building), and the probe was checked against that layout. GitHub archives were not reachable from the cloud, so the client came from the crates.io `tracy-client-sys` 0.30.0 package (hash in `src/trace/README.md`).
- Vendored, not fetched: builds stay offline and pinned.
- Enabled by a root declaration, not a build option module, so the park module and the direct compiler commands (`tools/godot-native.sh`, `tools/models.sh`, the web packager) need no new `--dep`.
- TRACY_ON_DEMAND: nothing is collected or buffered until the window connects, so a traced game can run for hours.
- TRACY_ONLY_LOCALHOST and TRACY_NO_BROADCAST (review finding): a connected profiler can ask for any source file by path, so the port is on 127.0.0.1 only and the game is not announced on the network. Another computer reaches it through an SSH tunnel. TRACY_NO_CRASH_HANDLER keeps Godot's crash handling.
- Zones are coarse (per system group, not per guest) to keep the traced build's cost small.

## Workarounds

- Tracy's rpmalloc uses an initial-exec thread-local, which marks the library STATIC_TLS; Godot's dlopen then fails ("cannot allocate memory in static TLS block", the game's thread-locals are 256 KB). `src/trace/platform.hpp` supplies the C allocator, 64-byte aligned (the profiler object needs 32-byte alignment; plain malloc crashed in `Profiler::Profiler`).
- A header named through `-DTRACY_PLATFORM_HEADER` was not tracked by Zig's cache (a stale object was linked after editing it), so `src/trace/client.cpp` includes it directly.
- Error paths that leave by `try` between a zone's begin and end in `Simulation.stepWithDriver` (Guests, Animals) and `Scene.draw` (Actors and previews) leave that zone open. Those errors end the session anyway. The host frame's zones use `defer`.

## Small edits in other claims (rule 13)

One-line zones in files claimed by item-142 (`src/view.zig`, `src/game/simulation/simulation.zig`, `src/kernels/jobs.zig`, `src/kernels/standalone.zig`, `src/ui/management/filing.zig`, `src/presentation/audio/audio.zig`, new `src/kernels/trace.zig`) and item-173 (`tools/godot.sh`: `--tracy`). No behavior change: the zones read clocks only and compile away in the ordinary build. The park module gained one file and no import.

## Review

Independent review of ab2625c7 (subagent): nothing blocking. Fixed after it: localhost only, no broadcast, no Tracy crash handler, the 0.14.1 version in `trace.zig` and the item, `defer` on the host frame's zones, Godot script zones past the 16-deep stack, `DINOPARK_TRACY=no/off`, a note on per-line speech and autosave threads.

## Tests

    zig build godot -Dtracy=true && readelf -dW godot/bin/libdinopark_host.linux.x86_64.so | grep FLAGS   # no STATIC_TLS
    ./play --tracy --xvfb --showcase --mute &   # then:
    uv run --with lz4 tools/tracy/probe.py --seconds 10
    zig build godot && nm -D godot/bin/libdinopark_host.linux.x86_64.so | grep -ci tracy   # 0
    tests/run_all.sh -q

`tests/run_all.sh -q`: ENGINE PASS at ab2625c7's parent (cloud, 2026-12-20). After rebasing onto 23a11b30 (item-179, island sizes renamed) one check fails that this item does not touch: `test-uidiff` `title.new` text, 0.3.1 "Large (512 m)" vs "Medium (512 m)". Everything else passes.

## Left

- Worker-pool zones (Job chunks, Job worker N threads) were not seen in the cloud Showcase run: no job was split across threads there. Check them in the profiler on a laptop.
- Matt to run `./play --tracy` with the 0.14.1 window on mjapc and omarchy (docs/profiling.md). The pixi command and the source build are written from the package metadata and Tracy's build docs, not run on his machines.
- Not built here: the SDL viewer (needs its SDK) and Windows/macOS. The traced build is Linux-only as written (`.linux.x86_64.so` name); `tools/godot-native.sh` never traces.
- Worth adding when a hitch points there: zones inside `Scene.load` (terrain, scenery, models), in the wildlife and guest kernels, and on the Godot side around `host.gd`'s mesh uploads.
