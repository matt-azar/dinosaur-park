# Assignments: the backlog every agent works from

Matt's coordinator (a Claude session) keeps this file. Read it at the start of every session, after `CLAUDE.md`. Matt, 2026-12-15: "I want agents to have fewer constraints where practical" (18:38 UTC), and one backlog that any number of agents can work from, with names that let several agents of one kind work at once (18:46 UTC: "have agents sign with a name that allows for multiple agents of the same type to work at the same time"). So there is one ranked Backlog below. Any agent, local or cloud, Codex, Grok Build or another, takes the top open item it can do, and its claim in `ACTIVE.md` is the only lock. What binds everyone is short: `dev` only, claims, the shared machines' locks and run limits, tests before each push, your name on your work, handoffs, and the few things that wait for Matt (rule 5). Earlier texts are in git (`git log -p docs/handoffs/assignments.md`).

## Your name

Every running agent signs with a name of its own: its kind, `@`, and where it runs. `Codex@dellpc`, `Grok Build@dellpc`, `Codex@mjapc`. A second agent of one kind on one machine adds `-2` (`Codex@dellpc-2`) and works in a clone of its own. A cloud worker picks four random hex digits once at the start of its session (`openssl rand -hex 2`) and is, for example, `Codex@cloud-3f9a` for the whole session. The name goes in your `ACTIVE.md` line, in the item's `State:` line, in your handoff and on the last line of every commit (`Agent: Codex@dellpc`). On Matt's machines the watcher's prompt gives you your name.

## How work reaches you

- **The Backlog is ranked**, top first. Each item is a `### <id> · <title>` heading with these lines under it:
  - `State:` `open` (anyone may take it), `waiting <on what>` (not yet: another item's work it needs), `claimed <date> · <name>`, `done <date> (last work commit abc1234)`, or `blocked <why>` (needs Matt).
  - `Needs:` (optional) what the machine must have: `gpu` (a real GPU, for benchmarks, pictures and on-screen runs), `fal` (`FAL_KEY` set), `dellpc` or `mjapc` (that machine). No line: anywhere, the cloud included. An item needs `mjapc` only on Matt's word.
  - `Suits:` (optional) who does it well: `Codex` (art, animation, graphics, the model tools) or `Grok Build` (the simulation, saves, performance, Zig, bugs). A hint, not an assignment: prefer items that suit you, and take any you can do.
- **Taking an item.** Pull `dev` and take the first item that is `open`, whose needs your machine has, and whose waits have cleared. If it waits on another item's work that is not done yet, take the next. A claim on a file it needs is no reason to wait (rule 13). Claim it in one `Claim: <id>` commit, with your `ACTIVE.md` line and the item's `State: claimed <date> · <name>`, rebased and pushed before any other change. If the rebase conflicts on that `State:` line, someone took the item first: drop your commit, pull, and take another. One item per claim. A run may do several, one after another.
- **Ending an item.** In the push that ends it, the handoff says `Status: done`, your line is out of `ACTIVE.md`, and the item says `State: done <date> (last work commit ...)`. Set to `open` any `waiting` item whose wait you have just cleared. If you cannot finish an item, push what passes, write where you stopped in its handoff, set `State: open (carry on from <handoff>)` and take your claim out. The coordinator removes done items when it folds their handoffs.
- **Never end with the item `claimed`.** If you stop short, push what passes and set the item `open` (released: the handoff says where you stopped and what is left), `waiting <on what>` or `blocked <why, and who must act>`, and take your line out of `ACTIVE.md`. A `State:` line carries an agent's name only while `claimed` or `done`. A handoff says `Status: done` once its item is done or the rest has moved to an item it names.
- **Stale claims.** Two hours without a signed commit is a warning. Check whether the owner is still running. A stopped run with an unfinished claim may need its one recovery attempt. Only release after confirming no live run and no recovery pending. Preserve unfinished edits first (on Matt's machines save them in `~/.cache/dinopark-agents/<id>-wip/`, then stash). Reopen the item pointing to its handoff and remove the line in the same push. If a host is offline, leave its claim alone until checked.
- **Shared test failures.** Check the run's `verification.json` and the latest `ACTIVE.md` first. For a shared baseline, one investigator claims `failure <baseline>/<test>` in the area field (copy the runner's label, one line per test). List the files and handoff, check the staged claims with `tools/agents/status.sh --check-claims`, recheck after rebasing and push before investigating. Others share their observations with that handoff. Record the result and remove the line when finished. Compare the complete inputs and selected tests when citing another run. Changed code or a moving source tree needs fresh verification.
- **Adding items.** Anyone may add items, ranked where they belong. Add whatever you find that is bigger than a one-commit fix. When no open item fits you, add the next work in your areas, drawn from:
  - Matt's asks quoted in the docs and handoffs that nobody has done
  - the open handoffs' **Left** lists
  - `docs/playtest/` findings
  - the audit list in `docs/art-direction.md`
  - `docs/perf/zig-todo.md`
  - `docs/shared-mechanics.md`

  Make an item 3 to 5 independent pieces with one goal where you can, run in parallel through subagents (rule 12; Matt, 17:59 UTC: "I want to see more work being done in parallel"). Write what the next agent needs: the goal and who asked, the files, the tests, the handoff file. Put the text in the same push that adds the item, never an `open` item without its text. Then take it yourself if you like.
- **Watcher dispatch.** On Matt's machines the watcher checks for an idle agent, a clean clone and eligible open work. Before launching a model, it pushes a provisional claim on `dev` with a unique dispatch token. Only the winning push launches. A watched agent must pull, verify its exact token and owner in both lists, replace the provisional line with its files and handoff, then push before editing. Stop if ownership changed. Manual starts still follow “Taking an item.” See [orientation](../orientation.md#12-tools-assets-and-builds) for recovery and diagnostics. The watcher allows at most three starts per agent and item, including one recovery of an unfinished claim. A fast failure pauses the agent until explicit retry.

## Unattended runs

A run the watcher started has nobody watching it and nobody to answer a question.

- Never ask a question or wait for an answer. Decide, and write each call under **Choices made**.
- What waits for Matt (rule 5) goes under **Left**. Finish the rest.
- Work only in your own clone. Never touch Matt's checkout (`~/Projects/dinosaur-park`), another agent's clone, or anything outside the repository except the caches the setup and these rules use.
- Push each working stage. A run is stopped after 3 hours (`DINOPARK_AGENTS_MAX_RUN`), and what is not pushed by then is lost. End with your item `done`, `blocked`, `waiting` or released `open`, pushed ("Never end with the item `claimed`" above). A run that ends with its item still `claimed` leaves a stale claim.

## Rules for every task

1. **Set up and read.** In your own clone ("Local and cloud" below): `git checkout dev && git pull --rebase`, then `tools/setup.sh` on a new machine or after a pull that changed `native/src`. Read `CLAUDE.md`, the `docs/` note of whatever you change, and `docs/orientation.md` for the map of the code.
2. **Claim, and grow the claim as you go.** Before your first change, push the `Claim: <id>` commit ("Taking an item" above). Your `ACTIVE.md` line has the date, your name, the area, the files and the handoff. Any file the work needs is yours to use if no other live line claims it: add it to your line, pushed, before you edit it. A one-commit fix in a file nobody claims needs no line. Files in another live line: rule 13 (a small, separate change is fine; never settle for a narrower fix because a file is claimed). If a rebase conflicts in `ACTIVE.md`, keep every line.
3. **Out of bounds.** Matt's saves (`assets/parks/`). The rules in `CLAUDE.md`, `AGENTS.md` and this file are the coordinator's. You may correct a fact in `CLAUDE.md` (the layout, a stale line, the `docs/` index). In this file you may change the Backlog: `State:` lines, items you add, and an item's text when you take it and find it wrong (say so in the commit).
4. **Fix what you find.** A small, clear bug outside your item, in a file nobody claims: fix it in a commit of its own (tests as rule 7) and name it in your handoff. Something larger, or a change of behavior, becomes a Backlog item or goes under **Left**.
5. **What waits for Matt, and only this.**
   - Anything that cannot be undone or that reaches outside the repository: publishing, uploads, `tools/desktop/build.sh --push`, deleting project files, messages or posts.
   - fal spend past $25 in one item, or past $50 in all for the art identity. The running total is in `docs/handoffs/living-paleoart.md`.
   - Benchmarks and other runs on `mjapc`, unless he says otherwise.
   - A change to how the game looks or plays that none of Matt's asks covers. His asks are quoted in the docs and in this file. The Living Paleoart style guide and its audit list cover the look, and making something work as its doc says needs no ask.

   Everything else: decide, do it, and write the call under **Choices made**.
6. **One branch, `dev`.** No other branches, no pull requests. Rebase onto the latest `dev` right before each push, and push each working stage, not one big push at the end.
7. **Tests before each push.** A `.gd` file changed, comments included: `godot --headless --path . --import` with no script errors, then `tools/test/run_all.sh -q` and the tests of what you changed (`-k PATTERN`). The whole suite once before the push that ends an item, and after any change to saves, the tick or the native library's contracts. Only `.md` files changed: no tests.
    - **A failure outside your change is not yours to stop on** (Matt, 2026-12-16 05:48 UTC: agents got "hung up on tests today when they didn't need to"). Rerun that test alone, once, on a clean tree of the `dev` you rebased onto (`git worktree add /tmp/base origin/dev`, rebuild the library there if `native/src` differs). If it fails there too, it is the baseline's: record it as "Shared test failures" says (or add a Backlog item for it if none exists), name it under Tests in your handoff, and finish and push your item. If it passes there, it is yours: fix it. A test that fails and then passes with nothing changed is flaky: record it the same way and carry on.
    - Never loosen or skip a test to get past it. A test whose result depends on the seed, the thread count, the machine's load or the wall clock is a test to fix (a fixed seed per stage as `--reservetest` does, ticks instead of seconds), through its own item.
8. **Sign each commit.** The last line of every commit message is `Agent: <your name>` ("Your name" above).
9. **Handoff.** Keep `docs/handoffs/<topic>.md` current as you push. The first line under the title is `Status: open` or `Status: done`, then come the headings Done (each commit and what it did), Measured, Choices made, Workarounds (only when you kept a second-best fix, rule 13), Tests and Left (`CLAUDE.md`, "Handoff file"). Write your name in it. For a change to the simulation, saves, the tick or the native library, put `TICKS` lines before and after and say why any difference is expected. Do not delete your handoff: the coordinator folds it into the docs.
10. **Finish.** As "Ending an item" says, then take the next item or stop. In a session Matt started by hand, tell him in one line.
11. **Review comes after, never before.** The coordinator reads your handoffs and diffs afterward and writes anything that needs changing into a new item. Never wait for a review.
12. **Delegate to subagents at will** (Matt, 2026-12-15 16:39 UTC: "I want codex and grok to be able to work on more things at once. Empower them to delegate subagents at will.").
    - Codex's CLI and Grok Build both start subagents on request. Codex has them on by default (`[agents]` in its config) and they inherit your sandbox and approvals. Grok Build runs parallel subagents, optionally each in its own git worktree.
    - Use them for anything that splits: reading and searching, measuring, test runs, independent pieces of an item.
    - A subagent edits only files in its parent's claim, and no two subagents edit the same file at once.
    - Subagents share the parent's locks and limits ("Local and cloud"). On one machine, keep to about three headless Godot processes of yours at once, each test run with its own `TMPDIR`.
    - Run them side by side. Use only the locks these rules name (`suite.lock` for a whole suite, `gpu.lock` for a GPU or game run), never a lock of your own around every Godot run. grok-30 (2026-12-15) put all its Godot runs behind one `godot.lock` of its own, and its three subagents spent half to three quarters of their time queued behind each other.
    - Keep working while they run: your own piece, a review of a finished one, the handoff. Do not sit in a blocking wait on a subagent. grok-30's main session waited idle for 45 minutes in its first hour.
    - Stop a subagent before you take over its work, and carry the work on in one tree. grok-30 edited its vehicle subagent's work by hand while that subagent was still running, and the work ended up split across two trees.
    - Push what a subagent finishes as soon as it passes its tests, then go on. Do not hold finished pieces for a batch push.
    - In a cloud container (Matt, 2026-12-15 21:18 UTC) there are no shared locks: `suite.lock` and `gpu.lock` are files on `dellpc`, and a container is a machine of its own. Keep to about one Godot run at once per 2 of the container's cores (`nproc`), counting every subagent's.
    - In a cloud container subagents split the work by code, tests and docs only. Nothing there uses the GPU.
    - Subagents never push. The parent reviews their work, runs the tests, commits it (one commit a piece, signed with the parent's name) and pushes, and names each piece in its handoff. The 3 h run limit is the parent's.

13. **The right fix, not the fix that fits your claim** (Matt, 2026-12-16 02:10 UTC: he does not want agents "funneled into less optimal solutions that stay within their scope"). On 2026-12-15 claims were treated as walls: a fence fix patched the walker because `map.zig` looked claimed (its claim had been released), the swimming pig's chase was special-cased, the smallest Zig hotspot was ported because the big ones were in claimed files, and a second way to make an animal sick was written.
    - The item's goal is its scope. The files an item names are a starting guess, not a limit, and a brief's word that a file is claimed may be out of date: check `ACTIVE.md` yourself. Take any free file the right fix needs (rule 2).
    - A claim protects its holder's changes, not the whole file. You may make a small change in a claimed file, in a part the holder is not changing (another function, a constant, a call, a doc bullet), in a commit of its own, named in your handoff. Rebase right before pushing. If it conflicts with the holder's work, back yours out and wait on their item.
    - When the right fix needs a large change in what another claim is changing, or a change to how the game looks or plays that Matt has not asked for (rule 5), do not ship the narrow version as done. Push what is sound, write the right fix as a Backlog item (or name the item that will do it), and set yours `waiting on <item>` for that work. Wait on an item's work, never on a file.
    - A second-best fix you keep (for time, risk, or a test you could not satisfy) goes under a **Workarounds** heading in your handoff: what you did, the better fix, and what stopped you. The coordinator turns each into an item.
    - `done` means the item's done-when holds (its tests and figures). Otherwise the item stays `open` with what is left, or `waiting` or `blocked` as above.
    - Take each file out of your line in the push that finishes with it, not only at the end.
    - The coordinator writes items as goals with starting files, not file fences, steps in when an item has waited on another's claim for over 2 hours (frees the files or merges the work), and reads every Workarounds heading.

## Local and cloud

Where you run decides what you may do.

- **On Matt's computers (`dellpc`, and `mjapc` when he starts an agent there): a clone of your own.** Never work in Matt's checkout (`~/Projects/dinosaur-park`): his uncommitted edits live there. One agent per clone: `~/Projects/dinosaur-park-codex`, `-grok`, and `-codex-2` for a second Codex on the same machine. Make yours once, then work only in it (the watcher's `--install` makes the clones of the agents it runs; its header has the install lines for `dellpc` and `mjapc`):

  ```sh
  git clone -b dev "$(git -C ~/Projects/dinosaur-park remote get-url origin)" ~/Projects/dinosaur-park-codex
  cd ~/Projects/dinosaur-park-codex && tools/setup.sh
  ```

  Setup shares the download cache (`~/.cache/dinopark`), so a second clone is quick, and it leaves the `dinopark` command pointing at Matt's checkout. If you are ever told to work in Matt's checkout instead, only do it while `git status` there is clean and no other agent is working in it.
- **Commits from Matt's machines** carry the git identity he set up there. Your `Agent:` line says which agent wrote them.
- **Benchmarks, screenshots and anything that needs a real GPU** run only on a local machine, never in the cloud, and never with Matt's own user folder: give the run folders of its own so it cannot touch his settings, saves or achievements, and keep them between runs so the shader cache stays warm. On `dellpc` any agent may run benchmarks and other on-screen GPU runs at will (Matt, 2026-12-14: it is not his daily machine). One at a time: wrap each in `flock ~/.cache/dinopark-agents/gpu.lock <command>` so no two agents share the GPU, and do not run a test suite beside one whose figures matter. Start GPU runs through `./play` (or `source tools/desktop/pick_gpu.sh; pick_gpu` before a bare `godot`) so they use the NVIDIA card the game runs on: codex-12's pictures went to the Intel UHD 630. Hyprland ignores `--fullscreen`, so the window is the size it opens at: read the report's `Window` line and compare only runs of the same size. Benchmarks and GPU runs on `mjapc` (the Low check) are still Matt's call (rule 5), even with an agent running there. Run every GPU or game run in the foreground with a time limit, `timeout 20m flock ~/.cache/dinopark-agents/gpu.lock ...` (longer only for `--benchmark=all`), never as a background job your session waits on: grok-8 and grok-21 both ended (exit 1) when Grok's wait for a background job ran out after two hours, and grok-21's Intel timing run had hung inside it. Pushing a step before each long run means a stopped session loses nothing.

  ```sh
  U=~/.cache/dinopark/agent-user/codex  # your clone's suffix: codex, grok, codex-2
  mkdir -p $U/data $U/config $U/cache
  XDG_DATA_HOME=$U/data XDG_CONFIG_HOME=$U/config XDG_CACHE_HOME=$U/cache ./play --benchmark=all
  ```

  The report is then in `$U/data/godot/app_userdata/Dinosaur Park/benchmarks/`. Headless tests need nothing of this: `run_all.sh` gives each test its own folders.
- **Tests on `dellpc`** (2026-12-14): several agents may be testing at once, and `/tmp` there is a RAM disk with a per-user quota. The watcher sets `TMPDIR=$HOME/.cache/dinopark-agents/tmp/<clone>` (on disk, one per agent) and empties it before that agent's next run; for tests you start by hand there, make and export an on-disk `TMPDIR` of your own. Keep the full suite at `-j 4` or fewer. A run of Grok Build was killed during an 8-job suite while Codex ran one too. One full suite at a time on `dellpc`: start it as `tools/test/suite.sh -j 4` (takes the same `suite.lock` and records the wait) in the foreground, so it simply waits its turn. Do not watch another clone's suite and wait in the background: grok-8's run ended that way (its tool stopped background work after 600 s) with its suite never run.
- **In a cloud container** (software rendering, no GPU): code, headless tests and docs; take no item that needs `gpu`, `dellpc` or `mjapc`, and no fal unless the item needs `fal` and your container has the key. Frame times there are not measurements: for a performance change compare `--framecost`'s per-system `COST` lines (and `TICKS`) before and after, and leave frame rates to a local run (a new item that needs `gpu`). The `dellpc` locks do not apply in your own container. If it cannot run `tools/setup.sh` (no Godot or Zig), take only items that change no `.gd` or native code.

## Areas and strengths

Hints for `Suits:` and for the items you add, not assignments. The coordinator reads every handoff, folds it, and may re-rank the Backlog or rewrite an item.

- **Codex** (Matt, 2026-12-14 21:51 UTC: it has shown it knows its way around this codebase, so it gets significant operational freedom to accomplish his intent): art, animation and graphics, the interface's look, and the tools for models, rigging and animation. First in line for anything about how the game looks.
  - The intent: the game looks as good as it can while it holds 60 fps on `dellpc` (Medium, mainly in first person) and 30 fps on Low on `mjapc`, with one cohesive identity, Living Paleoart (`docs/art-direction.md`).
  - Matt, 2026-12-15 01:26 UTC: "I generally want a lot of attention to small details. There's a lot of variation in the quality of certain objects. For example fish and most building interiors look like they were drawn by children." So the bar is even quality: nothing the player can see may sit far below the best of it (the giant trees and the new buildings are his examples of good). After his named asks, the weakest visible things come first (the audit list).
  - Keep the budget in the style guide's "What every preset keeps" (measure with `--framecost` and `--rendercount`), and a contact sheet of before and after pictures for each visible change in `~/.cache/dinopark-agents/shots/<item id>/`.
- **Grok Build**: the simulation, saves, performance and the native library, bugs, tests and the tools around them. Matt, 2026-12-15 06:48 UTC: "Continue porting hotspots to zig (and anything else that can be practically ported -- I still want to incrementally make more and more of the engine our own)".
  - The intent: the game behaves as its docs say, runs the same on every machine and at every preset, and holds the frame-rate targets in `CLAUDE.md`. The 1% low counts as much as the mean.
  - Keep `TICKS` before and after for any change to the simulation (identical for a pure port or speed-up). Keep figures before and after for performance: headless `--framecost`, and on `dellpc` the benchmark under the GPU lock. Keep a test that fails before a fix and passes after.
- Any other agent: say your strengths in your first handoff, and take what suits you.

## Backlog

Ranked, top first (coordinator, 2026-12-15 19:00 UTC). Ids `item-N` and the older `pool-N` are all one list.

### item-53 · implement the parallel workflow audit
State: claimed 2026-12-16 · Codex@cloud-a883

Matt, December 16, 2026. Clean setup, cross-host dispatch, consistent recovery guidance, shared verification and failure evidence, scheduling, nightly coverage and performance checks. Handoff in `docs/handoffs/parallel-work.md`.
- Coordinator, 2026-12-16 05:48 UTC, for the bridge migration regression in this claim (Matt, 05:47 UTC: "Are the tests being run on islands that were built before the 4 wide roads? If so, couldn't there be obstacles blocking the road and breaking the tests?"): the old-save test must check both cases on a save with 3-wide roads and road bridges. Where the ground beside a road or bridge is clear, it widens to four. Where something blocks it (a building, fence, tree, rock, water, a steep bank), that stretch stays exactly as it was, narrow, with nothing moved, demolished or bent around it. A blocked stretch left narrow is a pass, not a failure. Put at least one blocked road stretch and one blocked bridge in the fixture, and check vehicles still drive the narrow stretch.

### item-54 · tests that stopped work without a real bug
State: claimed 2026-12-16 · Codex@cloud-a883
Suits: Grok Build

Matt, 2026-12-16 05:48 UTC: "I just want to make sure there aren't false positives. A lot of agents seemed to be getting hung up on tests today when they didn't need to." List every test that failed in an agent's run on 2026-12-14 to 2026-12-16 without a real bug behind it: from the handoffs' Tests and Left (also the folded ones in git), the runs' `verification.json`, the watcher logs on `dellpc` if you are there, and commit messages. Known cases: `dinotest`'s crowded-livestock time limit (failed in at least five suite runs, each handoff called it outside its task), the showcase stuck probe's 60 s bar, tests that failed only under load or with the suite run at `-j 4` beside another agent's suite. For each, find the cause (seed or RNG order, thread count, wall-clock or frame-time limits under load, shared temp or user folders, a stale class cache or library, a test that assumes the old 3-wide roads) and fix the test or the harness so it fails only on a real bug: fixed seeds per stage, ticks instead of seconds, limits with a stated reason. Never loosen what a test protects: if one caught a real bug, write that bug as an item. Run each fixed test 5 times alone and twice in a full suite at `-j 4` beside a second suite. Coordinate with item-53 (`tools/test`, verification), which owns the harness. Handoff: `docs/handoffs/test-false-positives.md`, a table of test, cause, fix, runs.

### item-36 · walls on, and a bus path out of the shared stop that the body can drive
State: claimed 2026-12-16 · Codex@cloud-a883
Suits: Grok Build

The rest of item-26's walls piece. See [vehicle overlap checks](../testing-flags.md#vehicle-overlap-checks). Start a new handoff in `docs/handoffs/vehicle-walls.md`. Matt, 2026-12-15 05:24 UTC: vehicles still drive through buildings. On `dev`, walls are still off, so `--buslinetest` passes by driving the corner.

The line-1 bus leaves the shared stop near world (260, 33) heading west. Food is x [258, 262), z [28, 32). The stop building is x [258, 262), z [34, 36). A fence runs along z = 36 from x = 230 to x = 252. The clear opening is 6 m (x 252 to 258). The bus is 8.4 m with bumpers and its driving half-width is 0.75 m. The body test fails a driving-shape overlap above 0.01 m. There is no clear arc from that westbound pose through the opening. Squeezing tunnels the building (side depth about 1.1 m) and the bus then sticks. Do not tune steer, crawl, stop, or reverse again, and do not turn bus squeeze on. Do not raise `BESIDE_BUILT` or `BETWEEN_BUILT`.

Change the path so the bus is already heading along a gap it fits, or the turn is on ground wide enough for this body. The path column at cell x = 128 is 2 m wide. A bus already heading south and centered on it can roll through. Today's route steps (128, 16), (127, 17), (127, 18). The right fix is a route the bus's body can drive. item-40 is building body-aware route search for dinosaurs (`native/src/body_route.zig`): extend that to vehicles, one implementation, and change `route.zig` or the bus-route builder wherever the right fix needs it (rule 13; the coordinator's earlier fence on `route.zig` is withdrawn).

Walls, once the path is drivable: on for every vehicle, no `WALLS` flag, own garage is the open box (`berth`). `settle` ignores walls (mask `BODY_FENCES`) or `--outposttest` puts the truck off its bay. Buses keep `_give` at 0, and so does any vehicle whose unsqueezed body is in a building. A bus does not take the line-fence rail or the stall rail. Arrival within 14 m is buses only. Reverse arc checks are length at least 7 only. No hard stop on a shut gate. MapKernel bumps when the walls land (the unpushed try used 12). `docs/orientation.md` stays as it is. Say the version under Left.

Files: `scripts/entities/drive.gd`, `native/src/map.zig`, `native/src/map_kernel.zig`, `scripts/world/park_map.gd`, `scripts/world/terrain.gd`, `scripts/vehicle_body_test.gd`, `docs/concepts/movement.md`, `docs/native.md`, `docs/perf/map.md`, and the bus-route builder if that is where this path is chosen. `scripts/entities/vehicle.gd` is free (item-22 is done). Not `visitor.gd` unless its claim is back. Delete `docs/handoffs/vehicle-people-buildings.patch` in the push that lands this, if nothing left in it is still ahead. Recheck the opening after item-33. These measurements used a three-cell road and MapKernel 12 now covers four-cell roads. When updating `scripts/vehicle_body_test.gd`, redirect the old handoff comment beside the people count to the vehicle overlap checks above.

Tests: import, quick tier, then `-k 'movetest|drivetest|bustest|busfencetest|buslinetest|staffbustest|garagetest|walktest|medtest|vehiclebody'`. `buslinetest` has to pass with the driving shape clear of buildings. Showcase `--ticks=600` before and after. Full suite at the end. `TICKS` will move when walls go on. Coordinator review from the diffs.

### item-43 · more variety in the ordinary trees
State: open
Needs: gpu (shots and frame cost on `dellpc`), fal (within the caps)
Suits: Codex

Matt, 2026-12-16 01:01 UTC: "More variety in trees." What there is: conifer, cycad and broadleaf kinds with their variants, the three giants, and codex-26's Italian cypress and weeping willow (`docs/handoffs/living-paleoart.md` item 28, `tools/environment/README.md`). Add more kinds and more variation within a kind (height, crown shape, lean, color by season and place), so a forest reads as many trees, in the Living Paleoart style and true to the island's climate and period. Mix them sensibly by ground and height (wet lowland, dry slope, near the tree line), and by what the tree brush and new islands place. Keep them working everywhere trees do: the near merged chunks, the far camera-facing views (`INSTANCE_CUSTOM.x` variant and baked views), browsing and overgrazing, felling in survival, giant-tree rules. Hold the draw calls and frame cost on Low and Medium (`--rendercount`, `framecost`, a benchmark walk shot before and after on `dellpc` under `gpu.lock`). Within the art caps (about $24.74 of $50 spent; log spend in `living-paleoart.md`, stop at the cap). `scripts/world/park_visuals.gd` may be claimed (item-21): check `ACTIVE.md`. Tests: repeat bake, import, quick tier, `scenerytest`, `terraintest`, the full suite. Handoff: `docs/handoffs/tree-variety.md`.

### pool-5 · guest thinking in Zig
State: claimed 2026-12-16 · Codex@cloud-a883
Suits: Grok Build

Brief and handoff: `docs/handoffs/zig-thinking.md` (written for Grok Build; it is yours). Items 2 and 4 of `docs/perf/zig-todo.md`. A pure port: `TICKS` identical. Coordinator review from the diffs.

### pool-6 · the park sim glue in Zig
State: claimed 2026-12-16 · Codex@cloud-a883
Suits: Grok Build

Handoff file: `docs/handoffs/zig-park-sim.md`. Item 3 of `docs/perf/zig-todo.md` (the per-guest loops in `park_sim.gd` that answer the kernels' "ask" bits: the kernel does the work and stops returning the bit; Matt, 2026-12-15 20:37 UTC: yes again). The tick spikes are item-20. Same rules as pool-5. Coordinator review from the diffs.

### item-21 · static scenery and terrain drawn straight by the renderer
State: open
Needs: gpu

Matt, 2026-12-15 20:37 UTC: yes. Handoff file: `docs/handoffs/direct-instances.md`. pool-1's scene tree ranking in `docs/perf/zig-todo.md` ("Where to try reducing nodes") found that ParkVisuals holds 366 mesh nodes and the terrain 36. Draw those static chunks as `RenderingServer` instances instead of `MeshInstance3D` and `MultiMeshInstance3D` nodes. Keep:
- chunk culling, visibility ranges and shadow flags
- the chunk rebuilds (`tree_dirty`, `fence_dirty`)
- picking, if anything picks through these nodes
- RID cleanup when a park is closed, loaded or replaced

Count nodes and draw calls before and after (`tools/profile/engine_overhead.gd`, `--rendercount`). Take the same pictures before and after, at several distances on Low and Medium, and they must match. Then run `./play --benchmark=1` under the GPU lock. Tests: import, quick tier, `loadtest`, `loadclose`, the save tests, the whole suite.

### item-30 · route search: cache each cell's legal moves, only if the real park gains
State: done 2026-12-16 (last work commit 92dc07c0) · Codex@cloud-a883
Suits: Grok Build

Matt's lab (`docs/perf/route-keys/pell-lab/`, 2026-12-15 21:14 UTC): reading one precomputed byte per cell for the legal moves of dinosaur, vehicle and bus, instead of working them out at each expansion, cut search time a further 11% on top of the heap (39% with both) on a 192-cell stress map. Routing is only about 0.04% of a real tick, and the masks must be kept right through every map edit (gates, track, roads, bridges, walkability, fences: the 3 x 3 neighborhood of a changed cell, both ends of an edge, a rebuild on bulk changes; `pell-lab/README.md` lists them), so measure first: route time on the showcase with edits during play (`--nativetest`, a live run, the stress mix), threads on and off. Land only if the real park shows a clear gain worth that upkeep, with `TICKS` and route fingerprints identical and a test that edits the map and checks every mask against a fresh one. Otherwise write the figures in `docs/perf/zig-todo.md` and close it. Files: `native/src/route.zig`, `map.zig`, `map_kernel.zig` and the map's writers. Coordinator review from the diffs (native).
