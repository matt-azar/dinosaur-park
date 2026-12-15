# Agent status pane

Status: done

## Done

Codex@cloud-35d9 claimed item-9 in `063d9f73`. Commit `601982f6` adds [status.sh](../../tools/agents/status.sh), a usage note in the watcher header and the [herdr layout](../orientation.md#12-tools-assets-and-builds). The watcher’s behavior is unchanged.

## Measured

At `e281e2c7`, the pane found four claims, eight distinct agent signatures in 24 hours and 16 backlog entries. This snapshot used the real remote history and a fake local state folder with one running Codex wrapper and one ended Grok wrapper. Only the live wrapper appeared. The clock and ages are from the run.

```text
CLAIMS   origin/dev e281e2c7
   1d00h  animation overhaul (outside agent, reviewed by Claude; code on `dev`)  dinosaur foot place
     27m  Grok Build@dellpc  Open bugs (reserve stepping, vehicles, feeders and names)
     28m  Codex@cloud-35d9  item-9 agent status pane
      1m  Codex@mjapc  pool-2 tick checksum coverage
AGENTS   latest commit in 24h
      1m  Codex@mjapc  e281e2c7  Claim: pool-2
      4m  Grok Build@dellpc  fcafe6eb  Herbivores eat from feeders when an exhibit has enough
      5m  Codex@dellpc  295639a7  Close item-13 after 122 tests and queue the next Living Paleoart b
     20m  Claude CLI@mjapc  2cf3f1d6  Agent watcher: keep the backslash when --install rewrites a se
     28m  Codex@cloud-35d9  063d9f73  Claim: item-9
     35m  Codex  efc15227  Close codex-45 after window verification and 122 passing tests
     49m  Codex (cloud)  2debb47a  Claim: include Godot UID for pool-1 profiling tool
   1h23m  Grok Build  1ccc4bf5  Claim: open bugs (stepping, vehicles, feeders)
BACKLOG  2 claimed  4 done  5 open  5 waiting
  item-10  [anywhere]  three new missions
  item-11  [gpu]  follow guests through their visit
  pool-4  [anywhere]  UI rebuild spikes
  item-15  [gpu, dellpc]  playtest by a second agent
RUNS     14:44:00
  codex@testhost  item-9  3m  tab tab-7
    Testing the status pane
```

## Choices made

- Fetch only the remote tracking branch and pin the result for each refresh. Fall back to the cached revision with a warning. Claim age uses the committer time from blame, so editing a claim resets its age. The first four open items appear in backlog order.
- Check the wrapper command line as the watcher does. Use the start time in `.current` or the file’s modification time for older records. Limit reading to the final 4 KiB of a log and strip terminal controls.
- Use a separate pane per the setup notes. SSH uses known host keys and batch mode, with a six-second limit per remote read.

## Tests

- `bash -n tools/agents/status.sh`, `bash -n tools/agents/watch.sh`, `tools/agents/status.sh --once` and `git diff --check` passed.
- To repeat the fixture, point `DINOPARK_AGENTS_STATE` at a temporary folder. Start `bash -c 'exec -a dinopark-agent-run sleep 90'` in the background. Write its PID to `codex.pid`, a tab ID to `codex.tab` and `item-9 LOG_PATH START_EPOCH` to `codex.current`. Write two log lines. Add a second record with an exited PID and run `DINOPARK_AGENTS_HOST=testhost COLUMNS=100 tools/agents/status.sh --once`. The last line appeared without its ANSI color. State file hashes and working tree status stayed unchanged.
- Checked repeated updates with `--every 1`, invalid interval rejection, `--repo` from another directory, clipping at 46 columns, TTY color and `NO_COLOR`. A failed fetch with `GIT_ALLOW_PROTOCOL=file` showed cached data. A simulated SSH failure followed by a working host showed one warning and the other host’s run. A real refused loopback connection also returned one line.

## Left

The cloud run did not connect to Matt’s machines or open a herdr pane. Check the live layout from a separate pane on `dellpc` with `tools/agents/status.sh --host mjapc`.
