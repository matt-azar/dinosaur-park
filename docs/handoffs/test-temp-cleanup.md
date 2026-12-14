# Test temp files
Status: open

## Done
- `cb391cb` claimed codex-4.
- “Keep watcher and sanitizer files on disk and clean failed setup builds” gives both launch paths a fresh per-agent TMPDIR, honors TMPDIR in TSan and cleans both setup work directories on exit.

## Measured
- The original /tmp folders were already absent. The earlier codex-3 full suite's log directory totaled 1.2 MiB by du, largest paleo-one.log at 216 KiB.
- During the baseline quick run, cmp matched the captured simtest and nativetest logs byte for byte to their respective data/godot/app_userdata/Dinosaur Park/logs/godot.log (4,684 and 5,196 bytes sampled). Eight simultaneous output floods would explain two roughly equal piles of logs. The original messages and trigger cannot be established from size alone.

## Choices made
- Lock the generated run before clearing its temp directory so a delayed herdr tab cannot race the background launch. Preserve setup's import diagnostics.

## Tests
- Initial quick run stopped after the missing Grade class produced parse errors. Ran `godot --headless --path . --import` successfully and removed just the two untracked UID files that import generated. Baseline `NO_BUILD=1 tools/test/run_all.sh -q -j 4` passed 17/17 in 82 s with TMPDIR under ~/.cache/dinopark-agents/tmp/codex.
- `bash -n` passed for watch.sh, setup.sh, tsan/run.sh and a generated agent script. `tools/agents/watch.sh --check` passed with DINOPARK_AGENTS_ONLY=codex, isolated state, defaults and herdr off. A fake agent in a temporary HOME saw an empty TMPDIR including removal of a hidden folder. Forced git clone to exit 42 during setup --no-import --no-native --meshopt in that HOME. Exit 42 propagated and no work directory remained.

## Left
- Matt can update the watcher after the run with `git -C ~/Projects/dinosaur-park fetch -q origin dev && git -C ~/Projects/dinosaur-park show origin/dev:tools/agents/watch.sh > /tmp/dinopark-watch.sh && bash /tmp/dinopark-watch.sh --install`. No reinstall or restart here.
- Runner cleanup and documentation in progress.
