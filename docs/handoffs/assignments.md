# Assignment procedures

Read the [shared rules](../../AGENTS.md) first. The parent agent owns a result, including delegated work, integration, verification and delivery. Matt’s direct assignment takes priority. Without a specific assignment choose the highest-ranked eligible work within the request. Add a second parent when it can deliver a separate result. There is no fixed parent count or permanent oversight role.

## Your name

Use a separate clone on `dev` and a distinct name for every parent. Use `Kind@host`, for example `Codex@dellpc`, `Grok Build@dellpc` or `Codex@dellpc-2`. For cloud work use a unique suffix such as `Codex@cloud-3f9a`. Keep the same name through the assignment. Subagents work under their parent’s claim.

## Backlog

[One JSON file per assignment](items/) is the shared source of truth. The [work command](../../tools/agents/work.py) generates views directly from the staged index or a named revision. The dashboard fetches `origin/dev` and shows owners, progress, review status, prerequisites and signed commits. It never starts a watcher.

```sh
git fetch origin dev
tools/agents/status.sh --once
tools/agents/work.py list --rev origin/dev
tools/agents/work.py active --rev origin/dev
tools/agents/work.py show item-100 --rev origin/dev
```

Lower ranks come first, then IDs. `suits` is advisory. Machine requirements are `gpu`, `fal`, `dellpc` and `mjapc`. The checker rejects unknown requirements. Check actual capacity and authorization before claiming. Use `list --all` for completed work and [history](../history.md) for earlier assignments.

## How work reaches you

The following examples show separate operations. Substitute the real item, name, paths, commands and evidence. Mutating commands validate the whole staged board and stage only the selected record. They do not commit, push or start services.

### Start or extend a claim

Fetch and rebase before starting. Use `new` with an owner for a direct assignment, or `claim` on an existing open item. A new item without an owner is queued. The next numeric ID is chosen automatically unless you specify `--id`.

```sh
agent=Codex@dellpc-2
tools/agents/work.py new --title "Restore a queued dig" --rank 20 \
  --goal "Keep a paid expedition across a restart" \
  --accept "Reopen a park mid-dig and verify one charge and one result" \
  --owner "$agent" --path src/game/research/ --path tests/research.sh --risk simulation
```

```sh
tools/agents/work.py claim item-123 --owner "$agent" --path src/game/research/ --risk simulation
tools/agents/work.py scope item-123 --owner "$agent" --path tests/research.sh
tools/agents/status.sh --check-claims
```

Each `--path` names a literal project-relative file or directory. Directories include their children. Repeat the flag for separate paths. The handoff is included automatically and defaults to `docs/handoffs/<id>.md`. Use `--handoff` at creation for another topic. Release completed paths with `scope --drop PATH`. Keep at least one owned path until closing. Prefer the narrowest scope that covers the result.

Commit the staged record as `Claim: <id> <goal>` with your attribution. Rebase on fresh `origin/dev`, run `tools/agents/status.sh --check-claims` and push normally before editing. Verify the published owner. On a rejected push fetch again. Preserve the winning owner in any same-item race. If two new items chose the same number, recreate only your unpublished item at the next free ID. A rebase can merge separate files that claim overlapping paths, so repeat validation after every rebase.

### Progress and focused review

Record a meaningful checkpoint with the work that follows the verified commit. Include the actual check and outcome. Keep long evidence, images and reproduction instructions in the [handoff](README.md). The dashboard also derives progress from signed Git commits.

```sh
tools/agents/work.py progress item-123 --owner "$agent" --revision HEAD \
  --checks "Research scenario passed after restarting at tick 450" --next "Review the charge on cancellation"
```

For consequential simulation, save, architecture or graphics work set `--risk simulation`, `saves`, `architecture` or `graphics` at creation, claim or scope expansion. Generate a read-only brief with `tools/agents/work.py brief <id> --revision HEAD`. Give it to an independent reviewer to challenge the specific failure mode at that commit. A fresh subagent can review the integrated result. Have the reviewer inspect the diff and evidence, then resolve findings and recheck. Record the actual reviewer and outcome. Routine work needs proportionate checks by the parent.

```sh
tools/agents/work.py review item-123 --owner "$agent" --by "independent-reviewer" \
  --revision HEAD --summary "Compared restart and cancellation. No duplicate debit."
tools/agents/work.py finish item-123 --owner "$agent" --revision HEAD \
  --checks "Restart and cancellation cases passed"
```

Use the **same verified commit** for review and completion. You can stage both commands together. If only coordination files have changed since review, pass the original commit explicitly. The command rejects self-review and mismatched revisions on flagged work. Commit the implementation first. Outstanding changes in the claimed paths, including untracked files, block completion. Set the handoff to done, commit the evidence and record, then push. Closing clears the claim. Dependent items become available automatically when their prerequisite reaches done.

`finish` also prunes agent scratch under `~/.cache/dinopark/agent-user/`, `~/.cache/dinopark-agents/` and `~/.cache/dinopark-benchmark/`: any top-level entry with nothing written for 3 days is deleted, since per-agent Zig caches and screenshots are never removed otherwise. The shared `dinopark/engine` build is untouched. Pass `--keep-cache` to skip it. It never deletes a git checkout. Keep long-lived data elsewhere.

### Pause or recover

```sh
tools/agents/work.py pause item-123 --owner "$agent" --state waiting --after item-100 \
  --next "Check the exported interface after the boundary review"
git fetch origin dev
tools/agents/work.py recover item-123
```

Use `pause --state open` for work anyone can continue, `waiting` for a prerequisite or `blocked` when someone must intervene. Explain the next action. A wait without `--after` requires `reopen <id> --next "reason"` once cleared. Keep the handoff open and push the pause.

Recovery shows the cached remote record, handoff path, scope, verified checkpoint, unpushed commits, local changes and recent shared work. It never resets, stashes, launches or transfers ownership. A returning parent may resume its own claim after confirming the original session stopped. A replacement first confirms the old session stopped, preserves unfinished work and records a pause for the old owner before claiming as itself. Two hours without a signed commit warrants investigation. After six hours the claim lapses on its own (see below). A missing watcher PID says nothing about a manual session. Keep unreachable owners’ work intact.

### Lapsed claims

A claim ends by itself after six hours without a sign of its owner on `dev`: a commit that names the item in its subject, a commit signed by the owner, or a change to the record or its handoff. Every `work.py` command that changes a record fetches `origin/dev` first and releases all lapsed claims in the same staged change, so commit them with yours. `work.py sweep` does only that. No timer or watcher is involved. A dead claim can therefore never refuse a new one.

Releasing touches the record alone. It never changes code, a branch or anyone's clone, and unpushed work stays where it is. The item becomes `waiting` with its next action kept. To return to it, run `reopen <id> --next "..."` and then `claim`. For long work push a stage or a `progress` record at least every few hours. If the work only waits for Matt's look, `pause` it instead of holding the claim.

One claim may cover at most 60 tracked files, not counting `assets/`. Name the folder you will change, such as `src/game/research/`, not `src/game/`. Split a wider change into stages, or land its small edits under rule 13.

## Unattended runs

The watcher is optional and disabled. Leave it off unless Matt asks to use it. Manual work uses the commands above. `tools/agents/status.sh --once --metrics` reports differences between the checkout and local installed tooling. Check deployment and old state before using unattended dispatch. Running the repository watcher with `--install` alone leaves service startup unchanged. The separate multi-machine setup and start commands can launch agents.

Only a watched launch uses a reservation. After fetching and rebasing, check `show <id>` and adopt the matching record with `claim <id> --owner NAME --token TOKEN --path PATH`. Push adoption before work. The watcher returns only an untouched reservation from the same clone and token. Automatic recovery requires the original watched item, owner, clone and token. It allows one recovery and up to three starts per agent and item. Quick failures pause launches. An unattended run defaults to three hours and cannot wait for an answer. Preserve edits, push working stages and record blocked decisions for Matt.

## Rules for every task

1. Start in your own clone on `dev`. Read [orientation](../orientation.md) and the relevant guide. Use `tools/setup.sh` on a new machine.
2. Publish a claim before multi-commit work. A one-commit fix in an unclaimed file is exempt. Coordinate scope expansions before overlapping work.
3. Leave Matt’s personal parks, settings, checkout and other agents’ clones alone.
4. For a shared test failure use one record with `--id failure-<16 lowercase commit hex digits>-<test>`. Choose a test name containing letters, digits, underscores or hyphens. Include the exact command and input. The first successful push owns the investigation.
5. **What waits for Matt, and only this.**
   - Irreversible or outside actions, including publishing, uploads, deleting project files, messages or posts. Normal commits and pushes to `dev` are authorized.
   - fal spend past $25 in one item, or past $50 in all for the art identity. The running total is in `docs/handoffs/living-paleoart.md`.
   - Benchmarks and other runs on `mjapc`, unless he says otherwise.
   - Dropping an existing game feature, switching production to Geonomos or removing shared implementations. Flag RNG, Zig version and module wiring changes before making them.
   - Agents may improve Dinosaur Park after checking the shipping reference. Record deliberate gameplay and presentation changes in [engine changes](../engine-changes.md).
6. Work on `dev`. Fetch, rebase, validate and push working stages regularly.
7. Follow [testing](../../AGENTS.md#testing). Run focused checks first. For an unrelated failure reproduce on the same clean baseline before changing scope.
8. End each commit with `Agent: <name>`. Preserve other required attribution.
9. Keep the [handoff](README.md) current across multi-commit work. Record assumptions, measured results and remaining choices.
10. Close or pause the item before stopping. Continue independent work within the assignment.
11. Review the integrated result. Use targeted independent review for consequential changes. No standing reviewer is required.
12. Delegate at the parent’s discretion. Give each subagent a distinct write area within the parent’s claim or a read-only question. Share locks, limits and budget. Use separate temporary outputs. Stop a subagent before taking over its edits. The parent reviews, integrates, signs and pushes each working stage. Subagents never push independently.
13. Resolve overlaps by responsibility. Small independent edits outside another owner’s changes may land separately with a handoff note. On conflict preserve their edits and coordinate. If a substantial change depends on another outcome, record the dependency and continue other work. Do not change gameplay or duplicate a system solely to avoid a claimed file.

## Extra copies

Copies made for subagents, benchmarks and comparisons filled `dellpc` until every write failed (Matt, 2026-12-25). Beyond one clone per parent, make a copy only with this command:

```sh
tools/agents/copies.py get NAME                 # at origin/dev, or --from COMMIT. Prints the path
tools/agents/copies.py list
tools/agents/copies.py done NAME
```

- A machine holds at most four, whoever made them. When the limit or the disk refuses one, the message says what to do. Never use `git worktree add`, `git clone` or `cp` instead.
- A copy is a detached worktree in `~/.cache/dinopark-copies`. The parent who gets it brings its commits onto `dev`, pushes, and ends it with `done` in the same session. Leave the folder first.
- `done` refuses while the copy has uncommitted files, commits that are not on GitHub, ignored files a build can't make again, or a program running in it. Fix the reason. Never delete the folder by hand.
- A copy untouched for three days goes with the next `get`, by the same rules. Copies made another way are counted and never removed. They wait for whoever made them, or Matt.

## One heavy job at a time

`dellpc` overheated with several jobs running, so only one runs on the whole computer at a time, whether it uses the processor or the GPU and whichever project it belongs to (Matt, 2026-12-25). `tools/turn.sh COMMAND` waits for that turn, then for the computer to be cool.

- The heavy scripts in `tests/`, `tools/run.sh`, `tools/film.sh`, the package builds, `tools/bench/compare.sh`, `tools/balance/reserve.py` and the isolated profile's wrapper take the turn by themselves. Put `tools/turn.sh` before anything else heavy, such as `tools/turn.sh zig build test` or `tools/turn.sh tools/godot.sh ...`.
- Don't add `flock` for `gpu.lock` or `suite.lock`. A turn covers both, and a job that takes one inside its turn waits for itself. `turn.sh` ends such a wait and says so.
- A wait can be long. Never end another job to get your turn, and never set `DINOPARK_SKIP_TURN`, which is for Matt. Don't hold a turn while you think: give it one job, not a shell. A training run holds it until it ends, and nothing else heavy runs meanwhile.
- Jobs also wait while a game is open. `./play` and `./view` never wait, so agents run them through the wrapper or `tools/turn.sh`.
- Output that says a job was paused for heat has wrong times. Measure again.

## Local and cloud

Where you run decides what you may do.

- **On Matt's computers (`dellpc`, and `mjapc` when he starts an agent there): a clone of your own.** Never work in Matt's checkout (`~/Projects/dinosaur-park`): his uncommitted edits live there. One agent per clone: `~/Projects/dinosaur-park-codex`, `-grok`, and `-codex-2` for a second Codex on the same machine. Make yours once, then work only in it (the watcher's `--install` makes the clones of the agents it runs; its header has the install lines for `dellpc` and `mjapc`):

  ```sh
  git clone -b dev "$(git -C ~/Projects/dinosaur-park remote get-url origin)" ~/Projects/dinosaur-park-codex
  cd ~/Projects/dinosaur-park-codex && tools/setup.sh
  ```

  Setup shares the download cache (`~/.cache/dinopark`), so a second clone is quick, and it leaves the `dinopark` command pointing at Matt's checkout. If you are ever told to work in Matt's checkout instead, only do it while `git status` there is clean and no other agent is working in it.
- **Commits from Matt's machines** carry the git identity he set up there. Your `Agent:` line says which agent wrote them.
- **GPU runs.** On `dellpc` use `tools/godot.sh` (the Godot 0.5.0 frontend) or `./play` (the SDL3 viewer), which both select the GPU, a separate profile, and `tools/turn.sh timeout 20m` before the command. Run in the foreground. Keep comparison runs at the same size and preset, with other workloads idle. Record the actual device and resolution. Rule 5 covers `mjapc`. See [viewer checks](../testing-flags.md#viewer).

  ```sh
  U=~/.cache/dinopark/agent-user/codex  # your clone's suffix: codex, grok, codex-2
  mkdir -p "$U"/{data,config,cache,profile,tmp} "$HOME/.cache/dinopark-agents"
  export XDG_DATA_HOME="$U/data" XDG_CONFIG_HOME="$U/config" XDG_CACHE_HOME="$U/cache" PARK_PROFILE="$U/profile" TMPDIR="$U/tmp"
  ```

  Keep this environment active for all development runs. Save benchmark output beside the test build.
- **Tests on dellpc.** Use an on-disk TMPDIR per clone. For a full headless suite run `tests/run_all.sh -q`. It [waits for its turn](#one-heavy-job-at-a-time).
- **Cloud.** Choose code, headless checks and documentation. Leave GPU and specific hardware assignments to those machines. Use fal only within the authorized scope and budget. Software frame rates cannot qualify GPU performance.

## Proposed, not adopted

The December 17 coordination review (items 117 and 118) led to the records, claim validation, recovery binding and drift warning described above. One suggestion is still open: when trying a new way of dividing work (for example one lead per player-visible goal, a second lead only for a separately shippable result), compare coordination-only commits, merge conflicts, time to the first playable result and reopened defects over the next few assignments.
