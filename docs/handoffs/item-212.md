# Model draw slots decided in Zig

Status: done

Claude@cloud-drawslots, December 21, 2026. Item-212, the `_draw_models` part of [optimization sweep](optimization-sweep.md) item 13. Matt said "Do this" to: time the per-model draw loop on Huge, stop if under 1 ms, otherwise move the per-slot decision into Zig with the look unchanged.

## Done

- **`src/godot/model_slots.zig`** (new, std only) keeps the slot table: key (mesh part, surface, shadow mode, material style, as host.gd's string key), instances allocated, first row, shown, and a copy of the rows last sent. `update` walks this frame's draws and returns only the slots that changed, three lanes each (slot id, op bits `new alloc rows start show hide`, draw index). The rules are `_draw_models`'s: a count change reallocates and resends the rows, rows compare value for value (as bytes), a slot not drawn this frame hides, repeated keys in one frame are taken in order.
- **`ParkHost`** (`src/godot.zig`): `model_slots`, `model_slots_hide_all` (models off), `model_slot_unshown` (gpu_cost.gd hid one itself), `model_slots_dirty` (materials dropped by a preset change in `--shots`), `model_slot_drop` (a released mesh). `init` resets the table.
- **`host.gd`**: `_draw_models` loops over the changes only. Slot creation moved to `_new_slot`. A slot keeps its `id`, `key` and `mesh`. A part with no surfaces gets an empty slot that never draws (before, it was skipped every frame). The material is made once per slot, or again after `model_slots_dirty`, instead of being looked up every frame. Released meshes free their slots through `slot_by_id`. `gpu_cost.gd` hides through `hide_slot`.
- `zig build test` runs the table's three tests (build.zig).

## Measured

`0.5.0-dev`, cloud VM (llvmpipe, CPU shared with software rendering, so slower than a desktop), 640x360, Medium, timers around the parts of `_draw_models`, averages over 60 frames after warm-up:

| View | Draw slots | Rows | Before | After |
| --- | --- | --- | --- | --- |
| Huge reserve (768 cells, full stock), opening view | 17-19 | ~100 | 0.27-0.33 ms | not rerun (few slots) |
| Showcase, opening view | 148-154 | ~2,100 | 2.3-2.5 ms steady (4.3 in the window with slot creation) | 0.7 ms steady (1.8 with creation) |

The Zig part (`host.model_slots()`, rows built and compared) is 0.08-0.10 ms of the 0.7. The rest is real work: about 33 slots a frame (animals, people, vehicles) send new rows and about 31 move their first row, each a `multimesh_set_buffer` or two `set_shader_parameter` calls. The Huge empty reserve stays cheap because few slots are in view. A built Huge park would cost like the Showcase by slots in view, not by map size. Not measured on `dellpc`, `mjapc` or `omarchy`.

Look: `--shots` of street, overview and first_person (Medium) before and after are pixel-identical (0 changed pixels).

One change on purpose: with models off (`c[58]`) the old loop reset `shown` only for slots with a caster twin, so a slot without one stayed hidden after models came back. Now every slot shows again.

Review: an independent Claude review of `4b3384f` found no bugs (keys, empty parts, materials and `--shots`, released meshes, id reuse, `gpu_cost.gd`, `shader_warm.gd`, the `Draw` cast).

## Choices made

- The script still owns RIDs and materials and makes the RenderingServer calls. Zig calling RenderingServer itself (multimesh buffers, material params) would remove the last ~0.6 ms but needs Variant and RID calls the thin binding does not have yet.
- The table copies each slot's rows (about 100 KB on the Showcase) to compare them, as the script did.

## Tests

- `zig test src/godot/model_slots.zig` and `zig build test`
- `tools/godot.sh --xvfb --mute --showcase --size 640x360 --fixed-size --shots DIR --views VIEWS.json` before and after, compared with PIL
- `tests/run_all.sh -q`: ENGINE PASS.
- `zig build test`: one run had a failure in the `park` module (which this change does not touch). The same test binary rerun alone passed all 1,329 tests, so it is likely a timing flake under load.
- `tests/godot_host.sh --skip-build --m3-only` and `--flow-only`: M3_CHECK PASS and FLOW_CHECK PASS lines. Both gates still print FAIL, but only for the container's missing ALSA sound device (`ERR_CANT_OPEN`), as before this change.

## Left

- An `instance uniform` for `draw_start` (sweep item 13) would turn the ~31 first-row changes a frame into nothing: the shader reads the first row per instance instead of per material. A shader change, so check the look again.
- Timing on Matt's machines.
