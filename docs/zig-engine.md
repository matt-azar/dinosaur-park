# Standalone simulation

[Build the headless executable](../engine/README.md) to run production Zig code on the demo or showcase outside the game. The shipping game still runs in Godot. This extends the [terrain and guest walk experiment](engine-experiment.md).

## Who owns the data?

The extension supplies the allocator, packed arrays and live node queries through its root module. The standalone build enters through [standalone.zig](../native/src/standalone.zig) and uses [owned.zig](../native/src/owned.zig). One process runs one park at a time. Release every search and batch before shutting down or replacing the world. Arrays returned from a search belong to that search and expire on the next query.

The [capture tool](../tools/engine-experiment/capture_park.gd) settles the main scene at frame 240, restores simulation poses and exports inputs. `DPARK001` begins with the eight-byte magic and three little-endian u64 values for seed, tick and graph version. Each section has a four-byte tag and u32 payload length. The file ends with a SHA-256 of all preceding bytes. The reader checks the envelope and a 128 MiB limit before decoding the sections.

| Section | What comes from the game | What runs independently |
| --- | --- | --- |
| MAP1 | Height grid, water, roads, paths, bridges, barriers, gates and probes | Populate the native map and rebuild its derived data |
| RTE1 | Endpoints, travel modes, weights and expected paths | Call the shared A* and check cells, cost and number expanded |
| GST1 | Live guest slots, routes, traffic, tuning and reference events | Run needs, movement, group following, separation and crowd indexing |

Guest verification holds traffic fixed and leaves the script reactions out of the loop. The 60-tick reference checks event order each tick and row fields plus remaining route lengths at ticks 1, 15, 30, 45 and 60. Repeating a long run tests determinism. It does not demonstrate that every later guest decision matches the game.

## Time

The [clock](../engine/clock.zig) counts 15 ticks per game second. It accumulates elapsed nanoseconds multiplied by speed and tick rate. Each billion accumulated units starts a tick. Pause preserves the pending fraction. Exact steps can advance a paused park. Frames cap at eight ticks like the game and keep the remainder after dropping excess whole ticks. The caller advances the world clock once before each simulation step.

## Checks on December 16, 2026

Two independent exports of each park were byte-identical. A Linux x86-64 build in a directory without the extension bindings verified both parks with an empty environment. A file trace of the demo verification opened only the capture.

| Park at tick 239 | Map probes | Routes | Guest rows | Vehicles | Moved on tick 1 | Waypoints consumed | Need events | Step events |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Demo | 71 | 216 | 351 | 5 | 250 | 262 | 1,300 | 835 |
| Showcase | 75 | 216 | 351 | 12 | 311 | 348 | 1,300 | 672 |

All 203,580 guest field comparisons matched. Per park, the route probes included 201 paths with movement, nine unreachable queries and six stationary queries. Directly stepping 300 ticks matched 30, 60 and 144 FPS at 1×, 2× and 4×. Two separate 3,000-step runs per park reproduced the same guest state.
