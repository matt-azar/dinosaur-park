# Handoff: test tooling

Status: done

## Done

- c757dfd: claim.
- 4f4285c: the suite refreshes `.godot/global_script_class_cache.cfg` before the tests. `tools/test/run_all.sh` runs `godot --headless --path . --import` when that file is missing or any `.gd` file is newer than it, then stops the run if the import fails, exceeds 180 s, or prints `SCRIPT ERROR` or `Parse Error`. The two uid files Godot wrote for `Palette` are committed: `scripts/util/palette.gd.uid`, `shaders/palette.gdshaderinc.uid`. `docs/testing-flags.md` has the import step.

## Measured

Import when nothing had changed, this clone, 2026-12-14, `godot --headless --path . --import` (Godot 4.7):

- First run, 8 s. It also wrote the two missing uid files (warnings only, exit 0).
- Second run, nothing left to write, 13.5 s. It rewrote the class cache's modification time.

The staleness check walks the tree for a newer `.gd` file. A Python walk of the 242 `.gd` files took 0.02 s. The runner's `find` (pruning `.git` and `.godot`) took 0.013 s and printed nothing while the cache was current. That is what a run pays when nothing changed, instead of the import.

Rebuilding a deleted cache during the quick tier took 7 s (`Import finished in 7s`), then the same 17 tests. The new cache is 34,348 bytes, newer than the one removed, and lists `Palette`.

## Choices made

- Import only when the cache is missing or a `.gd` is newer, not on every run. An import with nothing to do cost 8 s and 13.5 s. The quick tier is about a minute, and most runs have nothing new to register.
- The check runs when `NO_BUILD=1` too. That flag skips `native/build.sh` only. A new `class_name` does not change `native/src`, and the two-terminal `NO_BUILD=1` note in `docs/testing-flags.md` would still hit a stale cache if the import were skipped.
- A lock on `.godot/class-cache.lock` so two suites in one clone do not import at once. The lock is closed before the tests start. The staleness check runs after the lock is held.
- `Parse Error` fails the import as well as `SCRIPT ERROR`, the same two strings `tools/setup.sh` rejects. The grok-4 failure was a parse error every frame.
- The import is limited to 180 s (`timeout --kill-after=3`). A warm import here was under 15 s. A hung Godot then stops the run instead of holding it until the agent time limit.
- Quick-tier runs for this task use `-j 4`. The machine has 12 cores, so the script's default is 8, and a previous suite was killed while two agents tested at once.
- Did not touch the cache after a successful import. The second import rewrote its modification time, so the next check sees it as current.

## Tests

- `bash -n tools/test/run_all.sh` passed.
- Cache current, `NO_BUILD=1 tools/test/run_all.sh -j 1 -k playgputest` with a stand-in `godot`: printed `Class cache is current.`, did not call the stand-in, `playgputest` passed (4 s).
- Cache moved aside, same command: printed `Class cache is stale. Importing before the tests.`, called the stand-in as `--headless --path . --import`, the stand-in printed `SCRIPT ERROR`, the runner printed `The import failed. Tests were not started.` and exited 1. `playgputest` did not run. The cache file was put back afterward (still lists `Palette`).
- `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok tools/test/run_all.sh -q -j 4` with the cache present: `Class cache is current.`, 17 of 17 passed in 1 min 24 s. Logs: `.../tmp/grok/dinopark-tests/run.ZpNYtn`.
- Same command after deleting `.godot/global_script_class_cache.cfg`: `Class cache is stale. Importing before the tests.` then `Import finished in 7s.`, 17 of 17 passed in 1 min 22 s. The runner rebuilt the cache (lists `Palette`). Logs: `.../tmp/grok/dinopark-tests/run.5Wz4uc`.

## Left

- `docs/orientation.md` section 11 and the Testing section of `CLAUDE.md` still describe `run_all.sh` without the import step. Those files are outside this task.
