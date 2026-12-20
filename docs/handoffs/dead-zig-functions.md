# Dead Zig functions

Status: done

Matt (2026-12-20 09:33 UTC) approved removing Zig functions that no build compiles. This is a small edit inside `src/kernels/`, which item-142 claims as a directory. It was made under rule 13 because nothing in it changes behavior.

## Done

- Removed 950 lines of functions that no build compiles. They were in `src/kernels/guest_kernel.zig` (the old GDScript-era drawing and row setters), `guests.zig` (the drawing and placement chain only those setters called), `animals.zig` (old row accessors and render paths), `map.zig` (drift checks, gate and fence edge lists, `contactAmong`) and `upkeep.zig` (litter queries).

## Measured

On dev 779f7cdd, with Debug builds of the Godot host library, the browser wasm, `park`, `import-park` and the unit, park, core and data test binaries. DWARF line tables showed which functions were compiled. The scripts and the full list are in the project files under `zig-usage/`. In total, ~9,000 of 199,600 lines are unused: ~4,400 are 0.3.1 comparison probes and engine experiments, ~2,400 are only used by the SDL viewer and the old Zig renderer, and ~1,800 were dead functions in game code. Of those ~1,800, ~950 were removed here. The rest turned out to be compile-time helpers, extern declarations, type constructors, or names the viewer may call.

## Choices made

- `src/kernels/erosion.zig` stays: item-187 is bringing it back.
- Kept: anything whose name appears in the viewer's files (`src/view.zig`, `rendering/gpu*.zig`, `model_gpu.zig`, `platform/`), in `tools/`, or in the model test roots. The viewer cannot be built in the cloud, because its SDK download is blocked.
- `guests.wrapPi` looked dead but a compiled caller uses it. It was restored. A small function can have no line-table entry of its own.

## Tests

- `zig build godot install importer`, the browser `zig build-exe` from `docs/handoffs/ui-fixes.md`, `zig test --test-no-exec` of `src/unit.zig`, `src/kernels/standalone.zig` and `src/model_test.zig`, and `src/model_contacts.zig`: all compile.
- `tests/run_all.sh`: see the commit message.
- Unverified: the SDL viewer (`./view`) build.

## Left

- The `tools/models.sh` command for `src/model_test.zig` already fails without these edits (`no module named 'sdl'`). It needs `--dep sdl -Msdl=src/web/sdl.zig` and `src/ui/clay/layout.c`.
- Remove the comparison probes when the parity work ends, and the viewer-only code when 0.5.0 ships, if Matt agrees.
