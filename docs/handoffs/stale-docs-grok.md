# Stale docs, second half

Status: done

## Done

- `1f2e247` Claim: the area in `docs/handoffs/ACTIVE.md`.
- `82a2c71` The performance plan is the record of the finished pass and points at `docs/perf/handoff.md` for what is still open. Guest rows belong to the guest kernel (`native/src/guest_kernel.zig`), not `World`. The laptop runs the plan listed as next are marked done (`docs/perf/rendering.md`, "The pass on real hardware"). The browser template is `web_dlink_nothreads_release.zip`, and the include list has `assets/models/*.hits` and `assets/speech/index.json`. Desktop templates follow the Godot `tools/setup.sh` installs (4.7-stable, folder `4.7.stable`). The machine is `dellpc`. Also corrected the Low depth-pass item the same file had already finished, and the note that there was no desktop export.
- `bd9c019` Comment headers: `scripts/settings.gd` and `scripts/benchmark.gd` state the current targets (30 fps on Low on `mjapc`, 60 fps the goal on `dellpc`, mainly in first person) and the benchmark's four presets take about 5 minutes. `scripts/keys.gd` points a new key at `Menu.CONTROLS`. `tools/rigging/rig.py` says twelve models.

## Measured

None for frame rate. The Godot `tools/setup.sh` installs was checked here: `godot --version` is `4.7.stable.official.5b4e0cb0f`, so the export-template folder is `4.7.stable`.

## Choices made

- `omarchy` stays in the file names that really have it (`baseline-omarchy.md`, `baseline-omarchy-raw.tar.gz`, `perf-rendering/omarchy-2026-12-13-after-pass.md`) and in one note per file that the notes called the machine `omarchy` before 2026-12-14.
- The 2026-12-13 fetch of the 4.7.2 export templates stays as history. A build with setup's Godot needs `4.7.stable`.
- The reason guest rows are not in `World` is the one in `guest_kernel.zig`: guests outlive a park's world by a frame.
- `rendering.md`, "Left to do" item 1: the Low depth-pass rerun is already recorded above that item, so it is not still open. A and B on `dellpc` stay open.
- `docs/concepts/performance.md`: the desktop export exists. Its Linux program is Godot's export, not `./play`, so it does not run `pick_gpu`.

## Tests

- `PATH="$HOME/.local/bin:$PATH" godot --headless --path . --import` (Godot 4.7-stable): no script errors.
- `tools/test/run_all.sh -q`: 17 of 17 passed in 2 min 29 s.

## Left

No assigned work remains. Outside these files: `native/src/world.zig`'s header still says each kind's row tables will land in `World` (guest rows did not), and `scripts/render_count.gd`'s header still says the benchmark's five camera shots (there are six, `Benchmark.SHOTS`, including `walk`).
