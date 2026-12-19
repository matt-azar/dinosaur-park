# Performance audit and preset frame rate

Status: open

Paused on December 19, 2026, waiting for hardware timings and Matt's choice among the Medium options. An independent read-only review of the Godot host change found no problems. It did not test an exported build.

Claude@cloud-gv19x5, December 19, 2026. Matt asked for a systematic performance audit written up in the repository, and for ways to raise frame rate on Low, Medium and High, noting the steep fall from Low to Medium. The findings are in the [performance audit](../performance-audit.md).

This session could push only to `claude/intelligent-ride-gv19x5`, so the claim and the work are on that branch and not yet on `dev`.

## Done

- `06733b88` Godot host: models read the clock from one global uniform, and a slot's multimesh buffer is sent only when its rows change.
- The audit document, from four read-only code audits (viewer, Godot frontend, simulation, presentation) and the measurements below.

## Measured

Cloud VM, four CPUs, no GPU. Full tables are in the audit.

- Headless simulation, ReleaseFast, four workers, 720 ticks: park 0.549 ms mean and 2.853 ms worst, reserve 0.941 ms mean and 2.493 ms worst, no tick over 33 ms.
- Godot 4.7 on llvmpipe, Showcase at 941 × 1030: Low to Medium multiplies submitted primitives by 1.94 to 3.26 and Medium to High by 1.49 to 2.08.
- Viewer on Lavapipe: Low to Medium multiplies software frame time by 2.37 to 2.76. Medium with shadows off costs 27 to 38% less. Medium at 75% scale costs 0 to 23% less.
- The Godot change: 12 shots byte-identical to the baseline, buffers sent per resting frame down from 68 to 206 to 0 to 2.

## Choices made

- No preset values changed. Every option that flattens the Low to Medium step changes how Medium looks, so they are listed for Matt in the audit.
- A single shadow cascade for Medium orbit views in the Godot frontend was tried and withdrawn. It saved 0 to 17% of primitives and visibly changed near shadows.
- Drawing opaque land without blending in the viewer was not attempted. The land vertex range also holds blended sky, sea and bridge kinds.
- The audit lives at `docs/performance-audit.md` because `docs/perf/` is claimed by item-162.

## Workarounds

- `tools/view.sh --shot` could not fetch its Debian packages here. The viewer was built against SDL 3.2.10 compiled from source with Ubuntu's glslc and Lavapipe.

## Tests

```sh
tools/godot.sh --xvfb --mute --no-build --showcase --size 941x1030 --shots "$out" --views views.json   # 12 shots, cmp against baseline
tools/godot.sh --xvfb --mute --no-build --showcase --quality medium --size 640x480 --benchmark 4 --warmup 1   # live path, no script errors
tools/agents/status.sh --check-claims
```

No Zig source changed, so the Zig suites were not run.

## Left

- Frame times on `mjapc` and `dellpc` for the Godot change. Software rendering cannot show it.
- Matt's decision on the five Medium options and the in-between preset.
- The findings in the audit, in its suggested order. The shadow caster work in the viewer (V3, V4) is the largest measured lane that keeps the look.
- Merge this branch into `dev`.
