# Profiling with Tracy

[Tracy](https://github.com/wolfpld/tracy) shows every frame of the Godot 0.5.0 frontend as a timeline: which part of the Zig game, Godot's script or Godot's drawing took the time, on which thread, frame by frame. Use it to find what causes a hitch or a slow frame. It complements the console's `[frames]`, `[cost]` and `[hitch]` lines (`godot/scripts/diagnostics.gd`), which give averages and the slowest parts every 10 s.

Matt approved it on 2026-12-20 (item 2 of the open-source engine review). It is desktop only and off by default. The ordinary build contains no Tracy code, and every zone compiles to nothing. The browser build never has it.

## Running it on a laptop

1. **Get the Tracy 0.14.1 profiler window.** The version must be 0.14.1 exactly: the game's client and the window refuse each other otherwise ("protocol mismatch"). Either of these:
   - From conda-forge with [pixi](https://pixi.sh) (no build): `pixi exec -c conda-forge -c conda-forge/label/capstone_dev --spec "tracy-profiler-gui==0.14.1" tracy-profiler`
   - From source: `git clone --branch v0.14.1 --depth 1 https://github.com/wolfpld/tracy`, then `cmake -B tracy/profiler/build -S tracy/profiler -DCMAKE_BUILD_TYPE=Release && cmake --build tracy/profiler/build -j6`. It needs CMake, a C++ compiler and the freetype, dbus, Wayland or X11 and EGL development packages, and downloads its other libraries while configuring. The program is `tracy/profiler/build/tracy-profiler`.
   - A distribution's `tracy` package works only if it is 0.14.1.
2. **Start the game with zones:** `./play --tracy` (any other `tools/godot.sh` flags work beside it, such as `./play --tracy --showcase --quality low`). The first build takes a few minutes longer. The console prints `[tracy] Tracy zones on`. A plain `./play` builds the ordinary library again.
3. **Connect:** in the profiler window choose Connect, address `127.0.0.1`, port 8086. The game listens on its own computer only (nothing on the network can connect or read files through it). To watch from another computer, forward the port over SSH: `ssh -L 8086:127.0.0.1:8086 LAPTOP` there, then connect to `127.0.0.1`. The game collects nothing until the window connects, so connect before doing what hitches.
4. **Read it:** the frame bar on top shows each frame's length. Click a tall one to see its zones. Statistics (the sigma button) lists every zone's total, mean and longest time. Find Zone shows every occurrence of one zone. Save the trace (`.tracy`) to send it or compare runs.

Each spoken line and each autosave runs on a short-lived thread of its own, so a long session lists many Speech decode and Autosave writer rows.

Optional: Tracy also samples call stacks (Godot's own C++ included) and shows thread switches when allowed to read kernel events. Run `sudo sysctl kernel.perf_event_paranoid=-1` before starting the game for one session to allow it. Without it the zones still work.

`DINOPARK_TRACY=1 ./play` is the same as `./play --tracy`. `TRACY_PORT=8087 ./play --tracy` listens on another port.

## What the zones show

A frame (one frame mark) runs from one Godot `_process` to the next, so it includes Godot's drawing.

| Zone | Thread | What it covers |
|---|---|---|
| Godot scripts | Main | `host.gd` `_process`: the Zig frame and feeding its draw lists to Godot |
| Zig frame | Main | `src/godot.zig` `step`: everything below |
| Input | Main | Events and commands (`Scene.events`) |
| Simulation | Main | `Scene.advance`: the fixed ticks this frame stepped |
| Sim tick | Main | One 1/15 s tick, its number as the zone's value. Inside it: Weather, owner, story; Guests; Animals; Buildings, research, books, advisers |
| Route search | The caller's | One `route.find`, the cells it expanded as the zone's value |
| Scene draw | Main | `Scene.draw`: Models begin, Actors and previews, HUD, Audio, Renderer submit |
| Park mesh rebuild | Main | `Scene.load`, the whole-island rebuild after a map change |
| Open park | Main | Loading a park or a new island |
| Title screen | Main | The title and its menus |
| Autosave checkpoint, Save in frame | Main | Saving's part in the frame |
| Godot render | Main | Godot's own drawing (`RenderingServer` pre-draw to post-draw signals) |
| Audio mix | Main | Mixing the game's audio for Godot's stream |
| Job chunks, Job wait | Main, Job worker N | The native worker pool: chunks each thread ran and the main thread waiting for them |
| Autosave write | Autosave writer | Writing the save file |
| Speech decode | Speech decode | Decoding a spoken line |

Plots: Ticks a frame, Godot render CPU ms, GPU ms (the previous frame's, as Godot measures it), Draw calls, Triangles, Video memory MB.

The gap between Godot scripts and Godot render, and after Godot render, is Godot's own work outside our code (physics, the scene tree, swapping buffers and waiting for vsync). Call-stack sampling (above) shows what it is.

## Adding a zone

In Zig code (anywhere that can import `park`):

```zig
const trace = @import("park").trace; // inside src/kernels: @import("trace.zig")

const zone = trace.zone(@src(), "Fence rebuild");
defer zone.end();
```

`zone.value(n)` and `zone.text(s)` attach a number or text, `trace.plot("Name", x)` graphs a value, `trace.message("...")` adds a line to the message list, and `trace.threadName("...")` names a thread you start. Names must be literals. Keep zones on work that takes at least tens of microseconds, not on each guest or animal: a zone costs a few nanoseconds in a `-Dtracy` build (more while a profiler is connected) and nothing in the ordinary build. A zone that a `try` can leave before its `end` should use `defer`.

From the Godot scripts: `host.trace_begin("name".to_utf8_buffer())` and `host.trace_end()` on the main thread, `host.trace_plot(...)` and `host.trace_message(...)`. They do nothing without `-Dtracy`, but check `host.trace_enabled()` first in code that runs often to skip building the arguments.

## How it is built

- `src/kernels/trace.zig` declares the few Tracy C functions it uses. It is enabled only when the build's root declares `trace_enabled = true`.
- `zig build godot -Dtracy=true` builds the host from `src/godot_traced.zig` (which sets that flag and repeats `src/godot.zig`'s root declarations) and compiles the client through `src/trace/client.cpp` with `TRACY_ON_DEMAND`, `TRACY_MANUAL_LIFETIME`, `TRACY_DELAYED_INIT`, `TRACY_ONLY_LOCALHOST`, `TRACY_NO_BROADCAST` (the profiler can read any file the game can, so it must not be reachable from the network) and `TRACY_NO_CRASH_HANDLER` (Godot keeps its crash backtraces). The client starts in `boot` and stops in `shutdownHost`. A Tracy function that `trace.zig` declares but the client lacks fails the link.
- `src/trace/platform.hpp` gives Tracy the C allocator (64-byte aligned) instead of its own. Tracy's allocator keeps an initial-exec thread-local, which made Godot refuse the library ("cannot allocate memory in static TLS block"). `godot/bin/libdinopark_host...so` must not carry the `STATIC_TLS` flag (`readelf -d`).
- `src/trace/tracy/` is the vendored client (see its [README](../src/trace/README.md) for the version and how to update it).
- Tracing never reads or writes simulation state, so seeded runs and checkpoints are identical with or without it.

## Checking it without the window

A cloud thread cannot open the profiler window. `tools/tracy/probe.py` connects like the window, names the zones, threads and plots that arrive and counts frames, then disconnects:

    ./play --tracy --xvfb --showcase --mute &
    uv run --with lz4 tools/tracy/probe.py --seconds 10

It prints `TRACY PROBE PASS` when frames and zones arrived. It does not measure time.

`tools/tracy/capture.sh` does. It builds and runs the traced game from a checkout under Xvfb, records with Tracy's own `tracy-capture` and writes each zone's count, mean, median, 95th and 99th percentile and longest time to `summary.csv`:

    tools/tracy/capture.sh REPO_DIR OUT_DIR SECONDS [tools/godot.sh arguments]
    tools/tracy/capture.sh . /tmp/huge 80 --save huge.save --quality medium --size 941x1030
    tools/tracy/capture.sh --compare OUT_A OUT_B

It needs `godot` 4.7, `xvfb-run`, and `tracy-capture` and `tracy-csvexport` 0.14.1 on PATH (or in `tools/tracy/bin/`). Build the two from Tracy's `v0.14.1` tag: `cmake -B capture/build -S capture -DCMAKE_BUILD_TYPE=Release && cmake --build capture/build`, and the same for `csvexport`. Caches, the trial directory and the profile go under `$TMPDIR/dinopark-tracy` (`CAPTURE_STATE_DIR`), never the real profile. The script's header lists the other settings (`CAPTURE_SKIP_S` to leave loading out, `CAPTURE_HOST_ONLY=1` to rebuild only the host library after an edit).

- Compare two builds on one `--save FILE`. `--showcase` regenerates its save from each checkout.
- A software rasterizer draws 3 to 7 frames a second, so capture 60 seconds or more and read medians. The first park frame holds the mesh build and dominates means and maximums.
- `--headless` cannot open a park. Xvfb is the only way to get frames without a display.
- A `--save` path that does not exist lands on the title screen and still records frames. Check `game.log`.
