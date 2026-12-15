# Test hygiene: leaks at exit and dinotest under load

Status: open (not started: a brief for Codex (with the tooling batch), written by the coordinator 2026-12-15; Matt stopped the cloud threads at 18:03 UTC to save Claude's tokens)

## Task

Two things every agent's handoff has reported since 2026-12-14, so nobody trusts the signal any more:

1. **Objects leaked at exit.** Every `--rendercount` run (`scripts/render_count.gd`) ends with "three leaked ObjectDB instances" and "one resource still in use"; other runs may too. Find what they are (`--verbose` at exit lists them; run headless and on `dellpc`'s GPU), free them at their source (cleanup on quit in `scripts/main.gd` is shared, `render_count.gd` is yours; game files claimed by others are listed under Left instead), and if it fits, make the suite fail on new leaks at exit.
2. **`dinotest` fails under load.** In locked full suites at `-j 4` on `dellpc` it failed once at 23.7 ms against its 20,000 us wall-clock budget for all animals and passed alone (codex-16's handoff, `git show 1648e6f:docs/handoffs/paleoart-interiors.md`). See `tools/test/run_all.sh` (the `dinotest` line and the comments at lines about 18, 49, 256 and 414: it times the shipped ReleaseFast library). Make it measure what it means to (CPU time of the loop rather than wall time, several runs and the best or the median, or a budget scaled by a calibration loop) without loosening what it guards; say which and why.
- Claim `scripts/render_count.gd`, the `dinotest` line of `tools/test/run_all.sh` and its test script. `run_all.sh`'s `TESTS` table is shared: change only the `dinotest` line and add, never reorder.
- Tests: the quick tier after each step, the full suite before the last push. Push each passing step.
- Done: this file rewritten to the usual headings with `Status: done`, your claim line out of `ACTIVE.md`.
