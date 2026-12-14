# Test temp files
Status: open

## Done
- `cb391cb` claimed codex-4.
- `e0ff3c2` gives both launch paths a fresh per-agent TMPDIR, honors TMPDIR in TSan and cleans both setup work directories on exit.
- “Isolate suite logs, bound test output and reap interrupted tests” adds the runner changes and the testing-flags note.

## Measured
- The original /tmp folders were already absent. The earlier codex-3 full suite's log directory totaled 1.2 MiB by du, largest paleo-one.log at 216 KiB.
- During the baseline quick run, cmp matched the captured simtest and nativetest logs byte for byte to their respective data/godot/app_userdata/Dinosaur Park/logs/godot.log (4,684 and 5,196 bytes sampled). Eight simultaneous output floods would explain two roughly equal piles of logs. The original messages and trigger cannot be established from size alone.
- The old runner sent each test's output directly to its own log. It kept no user folders under dinopark-tests. Eight 360–400 MiB copies account for about 2.8–3.1 GiB alongside the reported 3.3 GB. No evidence of a particular runaway test or shader cache survived.
- Ran the runner's `remove_stale` function with `TMPDIR=/tmp` after checking it on fixtures. No matches before or after, 0 bytes freed. Left everything else there alone.
- A synthetic writer printed LEDGER PASS and then flooded stdout while ignoring SIGPIPE. The runner stopped it within a second, failed the test and kept 1,048,627 bytes including the overflow byte and failure marker.

## Choices made
- Lock the generated run before clearing its temp directory so a delayed herdr tab cannot race the background launch. Preserve setup's import diagnostics.
- Create one private root per suite and one XDG home per test. Hold the run directory open and shared-locked, including in children. Serialize just the startup scan and creation. Check readable Linux process environments and file descriptors with Python 3. Skip symlinks and other users’ directories. An old runner hidden by /proc permissions cannot be detected reliably. New runners also have the lock.
- Run the build and the tests as separate jobs with their own process groups. On interruption send TERM, allow up to two seconds, then KILL survivors. Keep a separate run directory of logs for CI and local readers. Stop each invocation after the first MiB of output so Godot's second copy also stops. A two-rate test can keep two captures. Agents keep logs until their next launch.

## Tests
- Initial quick run stopped after the missing Grade class produced parse errors. Ran `godot --headless --path . --import` successfully and removed just the two untracked UID files that import generated. Baseline `NO_BUILD=1 tools/test/run_all.sh -q -j 4` passed 17/17 in 82 s with TMPDIR under ~/.cache/dinopark-agents/tmp/codex.
- `bash -n` passed for watch.sh, setup.sh, tsan/run.sh and a generated agent script. `tools/agents/watch.sh --check` passed with DINOPARK_AGENTS_ONLY=codex, isolated state, defaults and herdr off. A fake agent in a temporary HOME saw an empty TMPDIR including removal of a hidden folder. Forced git clone to exit 42 during setup --no-import --no-native --meshopt in that HOME. Exit 42 propagated and no work directory remained.
- Tested `NO_BUILD=1 tools/test/run_all.sh -q -j 2` with Python subprocess.Popen and sent signals to just the runner after two Godot processes started. INT returned 130 (Godot 105747, 105748), TERM 143 (105830, 105831), HUP 129 (105958, 105959). No child PID, process group or private directory remained for any of the three. Two other suites sharing TMPDIR kept running. A TERM-ignoring sleep also disappeared after escalation.
- In an isolated TMPDIR, a test with /bin/false removed a stale directory and preserved one held only by a sleep's environment, another held only by an open file, a symlink and an unrelated directory. The next run after closing both references removed the two released directories. A 0.2 s Godot timeout failed as expected. `NO_BUILD=1 tools/test/run_all.sh -k '^refuse|^playgputest' -j 2` passed both cases.
- Discarded a trial of Godot 4.7 with --log-file /dev/null after startup crashes. Also discarded a quick run where I edited the executing Bash file during the run, causing Bash to reread part of the script after the last test. Stopped it and used unchanged scripts for verification.

- Ran two `NO_BUILD=1 tools/test/run_all.sh -q -j 3` processes in the same TMPDIR with the native library already built. Both passed 17/17 in 172 and 174 seconds. Their separate dinopark-tests/run.Qu7i0K and run.FZ4bpP directories were 96 KiB each by du. No test homes remained.
- Made capture unbuffered after observing that head held a short diagnostic until exit. Repeated the INT, TERM and HUP checks with no survivors or test directories and 71 bytes retained in each interrupted log. Repeated the flood test with the same limit.

- Final `TMPDIR=$HOME/.cache/dinopark-agents/tmp/codex tools/test/run_all.sh -q` built the library and passed 17/17 in 116 seconds (run.D1kzU8). No test directory remained. All four changed scripts passed `bash -n`. No full suite requested.

## Left
- Matt can update the watcher after the run with `git -C ~/Projects/dinosaur-park fetch -q origin dev && git -C ~/Projects/dinosaur-park show origin/dev:tools/agents/watch.sh > /tmp/dinopark-watch.sh && bash /tmp/dinopark-watch.sh --install`. No reinstall or restart here.
- Coordinator, in CLAUDE.md Testing replace the log clause with “Each run keeps logs under `${TMPDIR:-/tmp}/dinopark-tests/run.XXXXXX/` and prints the path. Output over 1 MiB per invocation fails the test.” The log path in orientation section 11 also needs that extra directory.
- Coordinator, in assignments.md Local and cloud use “The watcher sets TMPDIR to `$HOME/.cache/dinopark-agents/tmp/<agent>` and empties it before the next run of that agent. For manual tests on dellpc, create and export a separate on-disk TMPDIR. Keep full suites at `-j 4` or fewer.”
- If a flood recurs, use the retained first MiB to identify the game error. No game changes here.
