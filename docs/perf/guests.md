# Guests as rows (workstream C)

Part of the performance pass of 2026-12-12 (`docs/perf-overhaul-plan.md`, workstream C). A guest's numbers live in a row of the native library, and the loops over every guest run there. Decisions stay in GDScript and run only for the guests that are due.

## Rules for every thread

- **A guest is not a Node3D** (since 2026-12-12). `Visitor` extends `Node`: still a child of `Game.entities`, so `add_child`, `queue_free`, `is_inside_tree` and `is_instance_valid` work as they did, and it is freed with the park. `position`, `global_position` and `rotation` are properties that read and write the guest's row and mean what they did (`rotation.z` is not kept: nothing used it).
- Never type a variable that may hold a guest as `Node3D`, and never use `is Node3D` to mean "has a place". Type it `Node` (or leave it untyped) and read `g.position` into a `Vector3`.
- Every other public name on `Visitor` is as it was.
- Reading `v.position` is a call into the library (about 85 ns, twice a plain member). A loop over all of `Game.visitors` that reads it is still fine a few times a second, not thousands of times a frame.

## Why not keep the nodes

Measured on 5,000 guests in the cloud container before any change: copying places between engine nodes and rows costs 63 ns a node to read and 74 ns to write (position only; 236 and 188 with the rotation), so keeping `Visitor` a Node3D and mirroring both ways is 0.7 to 2.1 ms a tick at 5,000 guests, more than the whole native step. A property that reads the row costs 80 to 150 ns a read and nothing when nobody reads it.

The whole suite passed (91 of 91) with the base class changed and only these lines changed in other files, all types: `audio.gd` (`say`, `talk`, `_speech_tick`), `camera_rig.gd` (`follow`), `main.gd` (camera follow and the selection ring accept a `Visitor`), `dinosaur.gd` (`_gaze`, `_interest`, the defender's `quarry`), `helicopter.gd` (the gun's `other`).

## The row

`GuestDraw` (`scripts/entities/guest_draw.gd`) names the fields. The same list is in `native/src/guests.zig`. `GuestDraw.kernel` is the park's `GuestKernel`, made when the script loads and typed as the native class, so a call is the library's function and not a lookup by name. A test makes kernels of its own (`Native.make("GuestKernel", GuestDraw.KERNEL)`).

| Fields | What |
|---|---|
| `SX`, `SY`, `SZ`, `SYAW`, `ROTX` | `position`, `rotation.y` (`facing`), `rotation.x` (`lie`): where the simulation has them |
| `DX`..`PLZ` | what is drawn: `draw_pos`, `draw_yaw`, `walk_yaw`, pace, stride, phases, the head, the push and place within the cell |
| `FRAME`..`STRIDEK` | who they are: size, colors, pose, body type, flags |

## Measurements

Cloud container (4 cores, about 1.5 times slower than the one the plan's baseline was measured in), `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=N --framecost=1500`, the `COST guests` line, mean milliseconds a frame at speed 1.

| Step | 1,000 guests | 5,000 guests |
|---|---|---|
| Before (dev cd07f9b) | 11.13 (visitor 9.90, park_sim 1.06, visitor_renderer 0.17) | 61.25 (visitor 53.53, park_sim 7.13, visitor_renderer 0.59) |
| 1. Off Node3D, place and facing in rows | 11.99 (visitor 10.61, park_sim 1.22, visitor_renderer 0.16) | not measured |

Step 1 alone costs a little (each read of `position` is now a call), which the next steps take back many times over: it is the step that lets the loops leave GDScript.
