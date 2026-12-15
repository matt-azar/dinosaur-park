# Guest thinking in Zig (Claude cloud thread)

Status: open (not started: a brief for a Claude cloud thread, written by the coordinator 2026-12-15 18:05 UTC)

## Task

Matt, 2026-12-15: "Continue porting hotspots to zig (and anything else that can be practically ported -- I still want to incrementally make more and more of the engine our own)"; 08:26 UTC he said yes to guest thinking as the second port. This is items 2 and 4 of `docs/perf/zig-todo.md`: read it first (its rules, its `TICKS` rule, its baseline), then `docs/native.md`, `docs/perf/guests.md`, `docs/perf/threads.md` and `docs/principles.md`.

- What: `Visitor._think` costs 0.55-0.74 ms a frame of its own on the Medium showcase with 350 guests (grok-12's profile, `git show 3b167aa:docs/handoffs/hot-path-zig.md`), mostly its scan of which animals a guest can see and the thoughts it writes; the calls it makes (`litter_near`, `untidy_at`, `Dinosaur.watched`, `wow`, `showing`, `sight_point`, `spectacle`) are about 0.17 ms. Move the scan into the guest kernel, reading animal positions, sight and show state from rows (the watch fields `watch_raw`, `watch_clear`, `watch_show` and hidden-pen notes move into the animal rows), and return codes that GDScript turns into thought text. `_update_happiness` (0.077 ms) and `_passing` (0.034 ms) may ride along.
- Rule: a pure port. At one commit, `TICKS` and `--rowsum` identical byte for byte before and after (stash the port, rebuild with `native/build.sh`, run; restore, rebuild, run), plus a GDScript reference kept for a test in the `guesttest` pattern (`GuestDraw.*_gd` against the kernel). Bump `GuestKernel` (and `AnimalKernel` if its rows change) and update the version lines in `docs/native.md` and `docs/orientation.md`.
- Claimed for you in `docs/handoffs/ACTIVE.md` ("Claude (cloud) · guest thinking in Zig"): stay inside those files. Grok Build and Codex work beside you on `dev`; read `ACTIVE.md` before each push.
- Measure: headless `--showcase --preset=1 --crowd=350 --framecost=1500` before and after (the cloud has no GPU; `dellpc` figures are not needed), the function split with `tools/profile/instrument.py` on a copy.
- Tests: `tools/setup.sh`, import, the quick tier and `guesttest`, `tastetest`, `crowdtest`, `threadguests`, `rowsum` after each step; the full suite before the last push. Push each passing step.
- Done: this file rewritten to the usual headings (Done, Measured, Choices made, Tests, Left) with `Status: done`, the item ticked off in `docs/perf/zig-todo.md`, the claim line out of `ACTIVE.md`.
