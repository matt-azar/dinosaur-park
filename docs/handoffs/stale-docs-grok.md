# Stale docs, second half

Status: working

## Done

- `1f2e247` Claim: the area in `docs/handoffs/ACTIVE.md`.
- Docs against the code (`docs/orientation.md`, section 15, items 5 to 9). The performance plan now says the pass ended on 2026-12-13 and points at `docs/perf/handoff.md` for what is still open. Guest rows are the guest kernel's, not `World`'s. The laptop runs the plan listed as next are marked done. The browser template is `web_dlink_nothreads_release.zip`, and the include list has `assets/models/*.hits` and `assets/speech/index.json`. Desktop templates follow the Godot `tools/setup.sh` installs (4.7-stable, folder `4.7.stable`). The machine is `dellpc`.

## Measured

None. These are docs. The Godot `tools/setup.sh` installs was checked here: `godot --version` is `4.7.stable.official.5b4e0cb0f`, so the export-template folder is `4.7.stable`.

## Choices made

- `omarchy` stays in the file names that really have it (`baseline-omarchy.md`, `baseline-omarchy-raw.tar.gz`, `perf-rendering/omarchy-2026-12-13-after-pass.md`) and in one note per file that the notes called the machine `omarchy` before 2026-12-14.
- The 2026-12-13 fetch of the 4.7.2 export templates stays as history. A build with setup's Godot needs `4.7.stable`.
- The reason guest rows are not in `World` is the one in `guest_kernel.zig`: guests outlive a park's world by a frame.
- `rendering.md`, "Left to do" item 1: the Low depth-pass rerun is already recorded above that item, so it is not still open. A and B on `dellpc` stay open.
- `docs/concepts/performance.md`: the desktop export exists. Its Linux program is Godot's export, not `./play`, so it does not run `pick_gpu`.

## Tests

Docs only. No tests for this commit.

## Left

- Header comments in `scripts/settings.gd`, `scripts/benchmark.gd` and `scripts/keys.gd`, and the docstring of `tools/rigging/rig.py`. Import and the quick tier before that push.
- Outside these files: `native/src/world.zig`'s header still says each kind's row tables will land in `World`. Guest rows did not. `scripts/render_count.gd`'s header still says the benchmark's five camera shots. There are six (`Benchmark.SHOTS`, including `walk`).
