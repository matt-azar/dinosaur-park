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
   - In the standalone engine this bullet does not apply (Matt, 2026-12-16 17:17 UTC): changes there are the agent's call, listed in `docs/engine-changes.md` for Matt's veto. Dropping a feature the Godot game has still waits for him.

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
  - The engine (Matt, 2026-12-16 17:15 UTC: "I want the engine to eventually replace godot completely"; 17:17 UTC: "I want codex to have the freedom to make the game better at its discretion rather than constraining it to fit the current game"). The standalone Zig engine is the game's future and Codex leads it. Where Codex judges the engine's design better than the Godot game's, the engine's wins, and Codex may redesign mechanics it thinks are weak. Guardrails: no feature the current game has is dropped without Matt's say; every deliberate change from how the Godot game looks or plays goes in `docs/engine-changes.md` in the push that makes it, so Matt can veto it; shared low-level Zig (map, routes, rows, spatial index, RNG, jobs) stays one copy in `native/src`. The picks in `docs/handoffs/zig-overlap.md` are Codex's to make, logged the same way. Codex orders the engine's items (item-76) and writes new ones as it goes.
  - Geonomos. The engine will become its own open-source project, Geonomos (Matt, 2026-12-16 21:25 UTC: https://github.com/matt-azar/Geonomos). Keep the general engine core (world and time, rendering, jobs, saves, assets, the UI framework, and the low-level kernels it needs) apart from Dinosaur Park's game rules and content, and the core never depends on game code: the game builds on the core, never the reverse. Third-party code and assets in `engine/` (and anything the core uses) carry licenses compatible with open source, recorded where the engine lists its credits. Nothing moves to the new repository until Matt says so (rule 5). Item-100 sets the boundary.
- **Grok Build**: the simulation, saves, performance and the native library, bugs, tests and the tools around them. Matt, 2026-12-15 06:48 UTC: "Continue porting hotspots to zig (and anything else that can be practically ported -- I still want to incrementally make more and more of the engine our own)".
  - The intent: the game behaves as its docs say, runs the same on every machine and at every preset, and holds the frame-rate targets in `CLAUDE.md`. The 1% low counts as much as the mean.
  - Keep `TICKS` before and after for any change to the simulation (identical for a pure port or speed-up). Keep figures before and after for performance: headless `--framecost`, and on `dellpc` the benchmark under the GPU lock. Keep a test that fails before a fix and passes after.
- Any other agent: say your strengths in your first handoff, and take what suits you.

## Backlog

Ranked, top first (coordinator, 2026-12-15 19:00 UTC). Ids `item-N` and the older `pool-N` are all one list. Through December 16 the highest issued IDs were `item-100` and `pool-8`. Completed work is indexed in the [area docs](README.md).

**The engine replaces Godot** (Matt, 2026-12-16 17:15 and 17:17 UTC, superseding the 16:39 UTC "one Zig simulation" hold): the standalone Zig engine (`engine/`) will eventually replace Godot completely, and Codex has discretion to make the game better rather than match the current one. The guardrails are in Codex's mandate above and in `docs/engine-changes.md`. The engine's items follow item-73 and item-74 (both continue as Codex writes them); Codex sequences them in item-76. The shipped Godot game keeps working on `dev` until then, and moving it onto engine code is optional, wherever it helps.

### item-113 · retire the previous game host from dev
State: claimed 2026-12-17 · Codex@dellpc
Suits: Codex

Matt requested a standalone-only dev tree. Remove the editor project, bindings, resources, obsolete tools and CI. Update launch, operating rules and verification. Preserve local kernels, source art and offline park import. See [retirement](retirement.md).

### item-74 · real 3D models and skeletal animation in the standalone engine
State: done 2026-12-16 (last work commit aff56554) · Codex@cloud-6d6f

Start in `engine/viewer/`, `engine/models/`, `engine/{view*,model*,animation*,resources*,pack*,build,main}.zig`, `engine/{view,models,resources,check}.sh`, `native/src/{standalone,pose*,rig*}.zig`, `tools/engine-experiment/{export_models,export_people,model*,rig*}.gd` and their UIDs, `engine/README.md`, `docs/zig-engine.md`, `docs/handoffs/engine-models/`, `docs/engine-changes.md`, `native/src/animals.zig` (share stock drawing).

Matt requested step 10 of the standalone engine work on December 16, the last step of Codex's plan. The standalone viewer draws the game's real models instead of stand-in shapes: the rigged dinosaurs (`assets/models/*.glb` with their albedo, normal and ORM maps), the livestock, guests and staff (`assets/people`, whose meshes are Godot `.res` files, so export them once to an open format with a Godot tool script, as the capture tool does), vehicles, buildings and the park meshes and vegetation in `assets/environment/`. Dinosaurs and people move with their skeletons: walk, run, idle, eating, drinking and the hunting bite, matching how the game poses them (`dino_model.gd`, `docs/models.md`). The game already poses skeletons in Zig (`native/src/pose.zig`, `pose_kernel.zig`, `pose_rig.zig`): use that code rather than writing a second pose system, and record anything it lacks under Left. Loading models is the host's job, so the loader stays with the viewer, and nothing in the simulation or its checksums changes. A missing or unreadable model falls back to its stand-in with one log line.

Done when:
- the viewer shows a demo and a showcase park with every species, guests, staff, vehicles and buildings drawn from their real models and textures, and pictures at fixed ticks (before and after, a contact sheet) are listed in the handoff;
- dinosaurs and people animate with their skeletons at the speeds the simulation gives them, with no foot sliding worse than the game's;
- `engine/check.sh` and every engine example pass with unchanged checksums, and if `native/src` changed, the game's `TICKS` are identical and the quick tier and `--nativetest` pass;
- load time and frame time in the cloud viewer are noted under Measured (software rendering, so as a check that it works, not a figure to tune);
- `docs/zig-engine.md` and `engine/README.md` say how models are found, loaded and animated.

Handoff in `docs/handoffs/engine-models.md`.

### item-75 · the engine's tests in run_all.sh and CI
State: done 2026-12-16 (last work commit c06012d) · Codex@dellpc
Suits: anyone

Goal: every test of the standalone engine runs with the game's suite, so a change to `native/src` or `engine/` that breaks the engine fails the suite and the nightly CI. Today the engine's Zig tests (`engine/run.sh test`, about 277) and `engine/check.sh` on fresh demo and showcase captures run only by hand. Add them to `tools/test/run_all.sh` (a table line or a step, whatever fits its design: they need Zig, which `tools/setup.sh` installs, and a capture, which needs Godot) and to `.github/workflows/tests.yml` if `run_all.sh` alone does not cover it. Keep the quick tier quick: the engine's unit tests may join it if they take seconds, `check.sh` goes in the full suite. Headless only: no SDL3 window, the viewer check stays optional.

Done when `run_all.sh` lists the engine tests and fails when one fails (try it once with a deliberately broken assertion, not pushed), CI runs them (`gh api repos/matt-azar/dinosaur-park/commits/<sha>/check-runs` after a manual run, or note that the next nightly run will), and `CLAUDE.md` Testing and `docs/zig-engine.md` name the new lines. Handoff not needed if it is one commit.

### item-76 · what the engine needs to replace Godot, in order
State: done 2026-12-16 (last work commit 358f1c8) · Codex@dellpc
Suits: Codex

Goal: a complete, ordered plan to make the engine the whole game. Write `docs/engine-parity.md`: every feature of the Godot game (walk the `docs/concepts/` files, `docs/main-menu.md`, `docs/sound.md`, `docs/dave.md`, the modes, settings and presets, keys, saves) with where the engine stands (done, partial, missing) and the item that brings it. This list is the guardrail that nothing is dropped. Then order items 77 to 84 below as Codex judges best (rewrite, split or merge them, set their `State:` lines, open the first ones), and add items for what the list finds that they miss: Dave's questions and advice, the story and staff dialog, achievements, the title and loading screens, settings and key rebinding, players' Godot saves loading in the engine, and the performance targets in `CLAUDE.md`. Done when the parity list covers every concept doc and each missing feature has an item.

### item-101 · standalone development and Godot retirement roadmap
State: done 2026-12-16 (last work commit 4149192) · Codex@dellpc

Matt asked for a roadmap from today's build to a fully standalone game. Connect the feature inventory to playable milestones, independent content and build tools, Geonomos coordination, save migration, release and rollback. Document the plan in [the roadmap](../standalone-roadmap.md), link it from the feature inventory and engine guide, and check references against the current build and backlog. Handoff in engine-roadmap.md.

### item-102 · remove shipping compatibility from the standalone release criteria
State: done 2026-12-16 (last work commit 4662c86) · Codex@dellpc

Apply Matt’s clarification to the roadmap, backlog dependencies, inventory and engine guide. Verify that legacy import cannot gate release. Handoff in engine-roadmap.md.

### item-85 · engine: live renderer baseline
State: done 2026-12-16 (last work commit ddd4bf6) · Codex@dellpc
Needs: gpu

Add a reproducible benchmark in engine/view.zig, use real elapsed time, full models, active simulation and the HUD. Report resolution, driver, memory, average fps, slow frames and pictures from a fixed showcase route on dellpc. Check the same build on a real display. Record in engine-benchmark.md. See [the feature inventory](../engine-parity.md).

### item-98 · engine: daylight sky and distant haze
State: done 2026-12-16 (last work commit 3ea39d7) · Codex@dellpc
Needs: gpu

Replace the flat sky in engine/viewer with the painted daylight palette and match distant haze. Inspect before and after from showcase cameras and rerun the live benchmark. Record in engine-sky.md. See [the feature inventory](../engine-parity.md).

### item-78 · engine: the interface
State: done 2026-12-16 (last work commit 0609ca8) · Codex@dellpc
Suits: Codex

Goal: the whole interface of the game in the engine: the HUD, the dock and its windows, the build menu with pictures and hover cards, tools and previews, the inspector, the minimap, adviser cards, the Esc menu and its tabs, text and fonts, UI scale, the journal and conversations. Living Paleoart's interface theme applies.

### item-86 · engine: native player saves
State: done 2026-12-16 (last work commit bef05d9) · Codex@dellpc

Build a slot service around engine/save.zig. Cover the saves row of the inventory, atomic replacement, duplicate names, corrupt inputs and restart. Prove a generated park and continued visitor itinerary survive. Record in engine-slots.md. See [the feature inventory](../engine-parity.md).

### item-77 · engine: rendering and lighting
State: waiting on Matt's Low run or authorization for mjapc (see [packaged measurements](engine-rendering.md#installed-performance))
Suits: Codex
Needs: gpu (for the frame-rate checks; the work itself runs in the cloud)

Goal: the engine draws the park at the Living Paleoart standard (`docs/art-direction.md`) at least as well as the Godot game: painted terrain and surfaces, sky and sun, ambient and haze, shadows, water, foliage and grass, people and animals, buildings and their interiors, levels of detail and culling for the whole map, the graphics presets. It holds the targets in `CLAUDE.md` (60 fps on `dellpc` at Medium, 30 on Low on `mjapc`; `mjapc` runs are Matt's, rule 5). fal spend follows rule 5.

### item-87 · engine: a playable park from launch to Continue
State: done 2026-12-16 (last work commit 8729a5c) · Codex@dellpc

Connect title, loading and seed previews to the HUD, settings and slot service. Follow the first playable park acceptance path in the inventory from a clean profile, without a shell. Show before and after reload in engine-title.md. See [the feature inventory](../engine-parity.md).

### item-99 · engine: remaining graphics options and large island views
State: done 2026-12-16 (last work commit 37be04a) · Codex@dellpc
Needs: gpu

Continue the standalone replacement (Matt, item 77) independently of weather and owner interiors. In engine/viewer/ and engine/view.zig add render scale, antialiasing and glow controls, check large-island culling and tune distant scenery. Keep settings round-trip checks small, compare a fixed street camera and a large island from above on dellpc, and record timings and choices in engine-graphics.md. See [the rendering handoff](engine-rendering.md).

### item-88 · engine: island tools and park management
State: done 2026-12-17 (last work commit 73aff48) · Codex@dellpc

Finish the map, buildings, decks and park rows in engine/edit*, construction, finance, weather and their panels. Exercise one complete paid opening, an edit that invalidates routes, and a seasonal rollover. Record in engine-management.md. See [the feature inventory](../engine-parity.md).

### item-100 · engine: the core apart from the game (Geonomos)
State: open (2026-12-17 · organized local source tree, isolated core and combined simulator trial through 4fbb7029. See [remaining boundaries and license review](geonomos.md#left). No production dependency switch.)
Suits: Codex (may reorder it; a split made early is cheaper than one made late)

Goal: the engine can later move to its own open-source repository, Geonomos (Matt, 2026-12-16 21:25 UTC), without untangling. Draw the line between the general core (world and time, rendering, jobs, saves and their container, assets, the UI framework, the low-level kernels it needs) and Dinosaur Park's rules and content (species, buildings, guests, staff, missions, story, its models, sounds and data), and make the build enforce it: the core is a module that builds and passes its own tests with no game module present, and the game imports the core, never the reverse. Shared low-level Zig still stays one copy, with the Godot game using it until the engine replaces it. Audit the licenses of every third-party library, font, shader, model and sound the core uses or `engine/` carries, list them with their licenses where the engine keeps its credits, and replace anything not compatible with open source (fal-made game content stays with the game, not the core). Nothing is copied to the new repository or published until Matt says so (rule 5).

Done when the core builds and tests alone, a check in `run_all.sh` fails if core code imports game code, the license list covers every third-party piece with none incompatible, and `docs/zig-engine.md` shows the boundary. Choices of where the line falls go under Choices made.

### item-89 · engine: demand, exhibits and marketing
State: done 2026-12-17 (last work commit 1f57804) · Codex@dellpc

Complete the guests, exhibits and marketing rows in engine/visitor*, economy and feedback. Measure a paid starter park with and without a campaign and verify the reported guest reasons and ledger. Record in engine-demand.md. See [the feature inventory](../engine-parity.md).

### item-90 · engine: paleontology and engineering
State: done 2026-12-17 (last work commit d2a75cf) · Codex@dellpc

Implement the research row using the catalog, hatchery, commands and lab panels. Prove a dig through to hatching and simultaneous development survive reload. Record in engine-research.md. See [the feature inventory](../engine-parity.md).

### item-91 · engine: complete staff and transport
State: done 2026-12-17 (last work commit c2a526d) · Codex@dellpc

Finish the staff and movement rows in engine/staff*, vehicle*, dispatch and services. Exercise a mixed shift, blocked road, emergency and repair with a restart. Record in engine-services.md. See [the feature inventory](../engine-parity.md).

### item-92 · engine: shared animal behavior
State: done 2026-12-17 (last work commit d2a75cf) · Codex@dellpc

Complete the dinosaur and livestock rows in engine/behavior, hunting and stock with shared native kernels. Check land, air and water routines, a long hunt, a nest and restart. Record in engine-wildlife.md. See [the feature inventory](../engine-parity.md).

### item-79 · engine: sound
State: done 2026-12-17 (last work commit f27f5a9) · Codex@dellpc
Suits: Codex

Goal: everything `docs/sound.md` covers plays in the engine: synthesized sounds, ambience, music, speech clips with their voice limits, positional sound and culling, and the sound settings.

### item-80 · engine: walk mode and the owner
State: done 2026-12-17 (last work commit 73aff48) · Codex@dellpc
Suits: Codex

Goal: the owner in the engine as `docs/concepts/owner.md` describes: walk mode in first and third person, talking to people, swimming, viewing decks and stairs, driving, the helicopter (flying and its gun), the measure tool, and the animated owner model.

### item-93 · engine: Dave and Paula
State: done 2026-12-17 (last work commit df5fdd5) · Codex@dellpc

Port the classifier, live queries and adviser actions from scripts/dave*, manager and paleontologist. Use the documented question set and check one dismissal and one accepted recommendation survive reload. Record in engine-advice.md. See [the feature inventory](../engine-parity.md).

### item-83 · engine: the nature reserve
State: done 2026-12-17 (last work commit d2a75cf) · Codex@dellpc
Suits: Codex

Goal: the nature reserve of `docs/concepts/reserve.md` runs in the engine: herds and packs, grazing and browse, hunting, rivals, breeding and nests, traits, records, fish and flight, scavengers, at the reserve's scale (1,500 animals).

### item-94 · engine: employees, story and Moby
State: done 2026-12-17 (last work commit d2a75cf) · Codex@dellpc

Connect rooms, staff dialog, the journal and titan events to the owner. Check story triggers, a conversation, The Chase and restore without replaying completed beats. Record in engine-story.md. See [the feature inventory](../engine-parity.md).

### item-81 · engine: survival
State: done 2026-12-17 (last work commit d2a75cf) · Codex@dellpc
Suits: Codex

Goal: survival as `docs/concepts/survival.md` describes, in the engine: the owner as prey, the rifle and stealth, hunger and thirst, injuries, living off the land (axe, fires, huts, the cabin, snares, fruit, meat), inventory slots, the survival HUD, nights and cold.

### item-82 · engine: missions and exercises
State: done 2026-12-17 (last work commit 0cafdb8) · Codex@dellpc
Suits: Codex

Goal: every mission and exercise in `docs/concepts/game-modes.md` plays in the engine, the animal missions (playing as the rex and the pig) included.

### item-95 · engine: achievements and records
State: done 2026-12-17 (last work commit d2a75cf) · Codex@dellpc

Port achievement predicates, unlock notices and profile storage from scripts to the menu. Check first unlock, duplicate suppression and isolation of scenarios and sandbox saves. Record in engine-achievements.md. See [the feature inventory](../engine-parity.md).

### item-103 · standalone saves across modes and recovery
State: done 2026-12-17 (last work commit 14bfb6ce) · Codex@dellpc

Matt requested the remaining standalone milestones on December 17. For milestone 5, take the native slots through interrupted writes, corrupted saves, unsupported versions, switching profiles and real restarts across supported modes. Verify in-flight work and mission restrictions. Keep shipping files separate. Record reproducible tests and results in engine-recovery.md.

### item-104 · independent standalone art build
State: done 2026-12-17 (last work commit 14bfb6ce) · Codex@dellpc

Matt requested the remaining standalone milestones on December 17. Replace the active Godot export in the standalone model and room pipeline. Use editable neutral sources and source art, maintain provenance and fidelity, regenerate packs in an empty cache including a person, fence, furnished room, wildlife and buildings, check model integrity and compare with the shipping reference. Record in engine-art.md.

### item-105 · standalone browser build
State: done 2026-12-17 (last work commit 5421edaf) · Codex@dellpc

Matt requested the remaining standalone milestones on December 17. Prove a playable browser island using the real Zig game, then qualify the browser edition described in the roadmap with input, graphics, sound, text, local persistence and transfer. Exercise the built files in a browser and measure limits. No uploads. Use engine-browser.md.

### item-106 · independent desktop packages
State: done 2026-12-17 (last work commit f4067577) · Codex@dellpc

Matt requested the remaining standalone milestones on December 17. Build standalone Linux, Windows and macOS packages with release shaders, library and profile paths, notices and content. Test locally and record target-specific evidence and missing tests in engine-desktop.md. No publication.

### item-107 · build and check an independent game
State: done 2026-12-17 (last work commit 7e2420ae) · Codex@dellpc

Matt requested the remaining standalone milestones on December 17. Replace GDScript as the source of the standalone catalog, generate a native playable showcase with the Zig simulation, and provide a clean build including assets, notices and checks. Prove independence from a fresh checkout. Keep shipping inputs and Geonomos boundaries intact. Record in engine-independent.md.

### item-108 · office pinball on the HQ computer
State: done 2026-12-17 (last work commit 832dc57a) · Codex@dellpc

Matt asked to add pinball to the early-2000s office computer. Add an original table with familiar flippers, bumpers, missions, scoring and keyboard play alongside Solitaire, inside the monitor. Keep the desktop plain and use the existing park controls and profile.

### item-109 · restore context-specific control binding
State: done 2026-12-17 (last work commit 88418e72) · Codex@dellpc

The shared global key swap cannot reproduce the controls offered by the shipping game. Preserve separate actions with shared defaults, working held keys and hints, conflict handling, reset and persistent settings. Check keyboard and pointer input for owner, transport, missions and animal play on both desktop and browser.

### item-110 · engine: complete the exercise editor
State: done 2026-12-17 (last work commit edaa46d1) · Codex@dellpc

Check the shipping developer tools against Zig, restore missing fields and runtime support for user exercises, validate designs, and confirm editing, saving and reopening through the native editor. Keep official scenarios intact.

### item-111 · standalone bus doors at unscheduled stops
State: done 2026-12-17 (last work commit 87271abe) · Codex@dellpc

The shipping owner command lets riders off beside a path. The Zig command currently drops all riders in one tick. Reuse the existing boarding and alighting paths, including shift commuters, safe interruption, handover and recovery from a save. Use scripts/entities/vehicle.gd and owner_jobs.gd as the behavioral references.

### item-112 · engine playthrough and player-facing fixes
State: done 2026-12-17 (last work commit 250add2a) · Codex@dellpc

Matt, 2026-12-17. Play the packaged Zig game from a fresh profile, fix problems experienced as a player and replay the affected steps. Use the shipping game as the baseline. Leave the frozen candidate alone.

### item-96 · engine: import existing player parks
State: done 2026-12-17 (last work commit e063fe9b) · Codex@dellpc

Implement a bounded reader for the supported versions in scripts/save_system.gd. Use copies of old saves and the showcase. Check migration, refused inputs, progress and reloading the new save without Godot. Record in engine-import.md. See [the feature inventory](../engine-parity.md).

### item-97 · engine: performance qualification
State: waiting on item-77
Needs: gpu

Repeat item 85 with the finished presets and first-person path. Include 1,000 guests and 1,500 animals at 4×, load time, memory, slow frames and matched camera images. Meet the performance row. Matt runs or authorizes mjapc. Record in engine-performance.md. See [the feature inventory](../engine-parity.md).

### item-84 · engine: desktop and web builds
State: waiting on item-97
Suits: Codex

Goal: the engine builds as a game players can download: Linux, Windows and macOS (`docs/desktop-build.md`'s channels and limits) and a browser build (`docs/web-build.md`: the itch.io size limits, and the web never constrains the desktop game). Uploads and `--push` wait for Matt (rule 5).

### item-73 · Zig staff and vehicle simulation
State: done 2026-12-16 (last work commit 1751126c) · Codex@cloud-6d6f

Matt requested step 9 of the standalone engine work on December 16. Run staff and vehicle controllers in standalone parks. Cover work allocation and shifts, service and treatment, routing, dispatch, transport, passengers and tours. Exercise lifecycle, costs, disruptions and deterministic resume. Run standalone and game regression checks. Start in `engine/{staff*,vehicle*,operation*,traffic*,dispatch*,transport*,tour*,bus*,visitor*,guest*,economy*,finance*,building*,construction*,edit*,dino*,stock*,routes*,main,catalog,simulation,format,command*,event*,save*,population*,entities*,island*,view*}.zig`, `engine/{viewer,examples,data}/`, `engine/{operations,staff,vehicles,visitors,economy,construction,commands,check,view}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-operations.md`.

### item-72 · Zig guest decision making
State: done 2026-12-16 (last work commit 2c049a2b) · Codex@cloud-6d6f

Matt requested step 8 of the standalone engine work on December 16. Complete guest decisions for a running standalone park. Include admissions, party choices, facility use, purchases, queues, satisfaction, tours, leaving and turnover. Connect navigation and finances. Exercise long runs, edits, restarts and different thread counts. Run standalone and game regression checks. Start in `engine/{visitor*,guest*,park_sim*,party*,queue*,tour*,economy*,finance*,prices,building*,construction*,edit*,routes*,main,catalog,simulation,format,command*,event*,save*,population*,entities*,island*,view*}.zig`, `engine/{viewer,examples,data}/`, `engine/{guests,visitors,economy,construction,commands,check,view}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-visitors.md`.

### item-71 · Zig park economy
State: done 2026-12-16 (last work commit 16b758bf) · Codex@cloud-6d6f

Matt requested step 7 of the standalone engine work on December 16. Run the park's books in Zig. Connect construction, revenue, prices, payroll, operating costs and financing to categorized transactions. Check conservation, affordability, time and save/load. Run standalone and game regression checks. Start in `engine/{economy*,finance*,price*,building*,construction*,edit*,world_grid,main,catalog,simulation,format,command*,event*,save*,island*,view*}.zig`, `engine/{viewer,data,examples}/`, `engine/{economy,construction,edit,commands,resources,check,view}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-economy.md`.

### item-70 · Zig building and construction system
State: done 2026-12-16 (last work commit cb965718) · Codex@cloud-6d6f

Matt requested step 6 of the standalone engine work on December 16. Build, inspect, rotate, relocate and remove real building types in standalone parks. Check footprints and access, construction progress, services, hatching and opening a park, rendering and reload. Exercise an end-to-end new park example. Run standalone and game regression checks. Start in `engine/{construction*,building*,hatch*,dino*,stock*,animal*,main,catalog,simulation,format,command*,event*,save*,view*,edit*,island*,population*,world*,entities*,guest_routes}.zig`, `engine/{viewer,data}/`, `engine/{construction,commands,view,check,resources}.sh`, `engine/examples/`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-construction.md`.

### item-69 · Zig simulation commands and events
State: done 2026-12-16 (last work commit 1927df1b) · Codex@cloud-6d6f

Matt requested step 5 of the standalone engine work on December 16. Introduce ordered commands at tick boundaries and structured results and simulation events for CLI and viewer clients. Exercise replay, failure handling, deterministic ordering and saves. Run standalone and game regression checks. Start in `engine/{command*,event*,simulation,main,save*,format,view*,edit*,population,clock,island*}.zig`, `engine/viewer/`, `engine/{commands,check,edit,island}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-commands.md`.

### item-68 · Zig dynamic world editing
State: done 2026-12-16 (last work commit 6e62d64f) · Codex@cloud-6d6f

Matt requested step 4 of the standalone engine work on December 16. Edit terrain, paths, roads, boundaries and scenery while the standalone world is loaded. Validate operations, invalidate derived data and stale routes, and persist the changes. Test navigation, invalid inputs, graphics and save round trips. Run standalone and game regression checks. Start in `engine/{edit*,world*,main,format,simulation,save*,guests,guest_routes,dinos,stock,island*,population*,behavior*,routes,entities,view*}.zig`, `engine/{viewer,generation}/`, `engine/edit.sh`, `engine/README.md`, `docs/zig-engine.md`, `engine/view.sh`. Handoff in `docs/handoffs/engine-edit.md`.

### item-67 · Zig island generation
State: done 2026-12-16 (last work commit 9ac79a17) · Codex@cloud-6d6f

Matt requested step 3 of the standalone engine work on December 16. Generate a new island in Zig from a seed without Godot. Include terrain, water, vegetation, an accessible park site and initialized simulation state. Check different sizes and seeds, repeatability, navigation, rendering, save and resume. Run standalone and game regression checks. Start in `engine/{island*,world*,main,format,simulation,save,guests,dinos,stock,catalog,view*,population}.zig`, `engine/generation/`, `engine/viewer/`, `engine/{check,island}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-islands.md`.

### item-66 · Zig game data and configuration
State: done 2026-12-16 (last work commit d6083cf3) · Codex@cloud-6d6f

Matt requested step 2 of the standalone engine work on December 16. Load real game data for species, buildings, research, objectives, mode rules and park settings in Zig. Keep a reproducible connection to the game definitions, validate references, and exercise standalone lookups and the resource pack. Run standalone and game regression checks. Start in `engine/data/`, `engine/{catalog,catalog_test,main,build,pack}.zig`, `engine/{catalog,resources}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-catalog.md`.

### item-65 · Zig asset and resource management
State: done 2026-12-16 (last work commit abe2b288) · Codex@cloud-6d6f

Matt requested step 1 of the standalone engine work on December 16. Add an owned resource store for standalone Zig with stable logical names, typed access, deterministic pack building, verification, safe lifetime and cache reuse. Exercise real game resources through the CLI without Godot. Check corruption, names, missing resources, loading and cleanup. Run standalone and game regression checks. Start in `engine/{resources,resource_test,pack,main,build}.zig`, `engine/{run,resources}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/engine-resources.md`.

### item-64 · standalone Zig park viewer with SDL3 GPU
State: done 2026-12-16 (last work commit dc56dc47) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Build a separate interactive SDL3 GPU prototype from actual park terrain and simulated residents with camera controls, time controls and a reproducible build. Preserve a headless build without graphics dependencies. Test mesh generation, shader compilation, both maps and software rendering where supported in the cloud. Reserve hardware performance and visual acceptance for local testing. Run game regression tests and document setup and limitations. Start in `engine/viewer/`, `engine/{view,view_test,build,simulation,main}.zig`, `native/src/{ground,standalone}.zig`, `engine/{view,check}.sh`, `engine/README.md`, `docs/zig-engine.md`, `tools/engine-experiment/{capture_park.gd,park_scenery.gd,park_scenery.gd.uid}`, `engine/{format,save}.zig`. Handoff in `docs/handoffs/zig-viewer.md`.

### item-63 · standalone Zig worker pool
State: done 2026-12-16 (last work commit 53eb9f16) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Run the existing chunked movement jobs on persistent Zig worker threads in the independent executable. Keep Godot's thread pool separate. Test concurrency, serial fallback, failure and teardown, compare event streams and saves at one and eight threads, and verify guest and animal checksums, quick and full suites. Start in `native/src/{jobs,standalone,world}.zig`, `engine/{workers,worker_test,simulation,build,main}.zig`, `engine/check.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/zig-workers.md`.

### item-62 · standalone Zig save and resume
State: done 2026-12-16 (last work commit dc56dc47) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Give the standalone engine a versioned, self-contained park save with its own map, clock, entity generations, guest and dinosaur state and live routes. Support safe file creation and resume without the capture or Godot. Test split vs uninterrupted runs, paused frames, malformed data and repeated saves on demo and showcase. Keep game saves separate. Run the full game suite. Start in `engine/{save,save_test,format,simulation,main,build,guests,dinos,entities,population,world}.zig`, `engine/{run,check}.sh`, `engine/README.md`, `docs/zig-engine.md`. Handoff in `docs/handoffs/zig-save.md`.

### item-61 · standalone Zig entity lifetimes
State: done 2026-12-16 (last work commit fa27ddca) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Own stable handles for guests, dinosaurs, staff and vehicles in the standalone world. Capture the real population, connect rows and references, handle removals, reuse and invalid data, and exercise creation and destruction in Zig. Check both parks, lifecycle and serialization tests, import, quick and full game suites. Start in `engine/{entities,entity_test,population,population_test,simulation,guests,dinos,format,main,build}.zig`, `engine/README.md`, `tools/engine-experiment/{capture_park.gd,park_entities.gd,park_entities.gd.uid}`, `docs/zig-engine.md`. Handoff in `docs/handoffs/zig-entities.md`.

### item-60 · standalone dinosaur simulation in Zig
State: done 2026-12-16 (last work commit 8bb922a0) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Extend the standalone world with actual park dinosaurs and the shared needs, steering and movement kernels. Check the captured rows and events, then run autonomous decisions, routes and feeding or drinking behavior under the Zig clock. Test both real parks, long runs, invalid state, game checksums, import, focused, quick and full suites. Keep the game scripts and player saves unchanged. Start in `engine/{dinos,dino_test,behavior,behavior_test,hunting,hunting_test,stock,stock_test,simulation,format,main,build}.zig`, `engine/README.md`, `native/src/{standalone,animals,body_route}.zig`, `tools/engine-experiment/{capture_park.gd,park_dinos.gd,park_dinos.gd.uid,park_prey.gd,park_prey.gd.uid}`, `docs/zig-engine.md`. Handoff in `docs/handoffs/zig-dinos.md`.

### item-59 · standalone Zig simulation clock
State: done 2026-12-16 (last work commit e395c892) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Own the park's 15 Hz tick in standalone Zig. Support exact stepping, elapsed time, pause and game speeds, with reproducible ordering independent of frame delivery. Integrate with guest motion, compare frame-rate splits, test overflow and resume, and run the game suite. Start in `engine/{clock,clock_test}.zig`, `docs/zig-engine.md`. Handoff in `docs/handoffs/zig-clock.md`.

### item-58 · standalone Zig pathfinding
State: done 2026-12-16 (last work commit 89248e65) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Expose the existing native A* search to the standalone park. Query new paths for dinosaurs, vehicles and buses and compare recorded paths, including unreachable destinations, weights, fences and route changes. Use the shared map from the world item. Check standalone tests, game route checks, import, quick and full suites. Start in `native/src/route.zig`, `engine/{routes,route_test}.zig`, `tools/engine-experiment/{park_routes.gd,park_routes.gd.uid}`, `docs/perf/map.md`. Handoff in `docs/handoffs/zig-routes.md`.

### item-57 · standalone Zig guest movement
State: done 2026-12-16 (last work commit 540d5100) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Extend item-52 from individual walks to the actual guest movement batch on the owned map. Capture and check holes, needs, traffic, leaders, followers, route cursors, events and crowd separation. Reuse the game kernels. Let walking groups take new paths when captured routes finish in standalone runs. Compare both parks with the game, test sustained stepping, guest and thread checks, import, quick and full suites. Start in `native/src/{guest_kernel,guests,rows,spatial,jobs,animals}.zig`, `engine/{guests,guest_test,guest_routes,guest_route_test}.zig`, `tools/engine-experiment/{park_guests.gd,park_guests.gd.uid}`, `docs/perf/guests.md`. Handoff in `docs/handoffs/zig-guests.md`.

### item-56 · standalone Zig world data
State: done 2026-12-16 (last work commit 89248e65) · Codex@cloud-35d9

Matt requested this step toward a Zig engine on December 16. Build on item-52. Load a real demo and showcase into a fully initialized map with owned heights, water, paths, roads, decks, fences and gates in standalone Zig. Share map queries with the extension, replace the partial map in walk replay and keep Godot out of the standalone build. Verify malformed inputs, teardown, fresh queries, guest replay, game checksums, import, quick and full suites. Start in `native/src/{main,storage,owned,standalone,map,upkeep}.zig`, `engine/{.gdignore,build.zig,world.zig,world_test.zig,format.zig,main.zig,run.sh,README.md}`, `tools/engine-experiment/{capture_park.gd,capture_park.gd.uid,park_map.gd,park_map.gd.uid,walk.zig,README.md}`, `docs/engine-experiment.md`. Handoff in `docs/handoffs/zig-world.md`.

### item-43 · more variety in the ordinary trees
State: open
Needs: gpu (shots and frame cost on `dellpc`), fal (within the caps)
Suits: Codex

Matt, 2026-12-16 01:01 UTC: "More variety in trees." What there is: conifer, cycad and broadleaf kinds with their variants, the three giants, and codex-26's Italian cypress and weeping willow (`docs/handoffs/living-paleoart.md` item 28, `tools/environment/README.md`). Add more kinds and more variation within a kind (height, crown shape, lean, color by season and place), so a forest reads as many trees, in the Living Paleoart style and true to the island's climate and period. Mix them sensibly by ground and height (wet lowland, dry slope, near the tree line), and by what the tree brush and new islands place. Keep them working everywhere trees do: the near merged chunks, the far camera-facing views (`INSTANCE_CUSTOM.x` variant and baked views), browsing and overgrazing, felling in survival, giant-tree rules. Hold the draw calls and frame cost on Low and Medium (`--rendercount`, `framecost`, a benchmark walk shot before and after on `dellpc` under `gpu.lock`). Within the art caps (about $24.74 of $50 spent; log spend in `living-paleoart.md`, stop at the cap). `scripts/world/park_visuals.gd` may be claimed (item-21): check `ACTIVE.md`. Tests: repeat bake, import, quick tier, `scenerytest`, `terraintest`, the full suite. Handoff: `docs/handoffs/tree-variety.md`.

### item-21 · static scenery and terrain drawn straight by the renderer
State: open
Needs: gpu

Matt, 2026-12-15 20:37 UTC: yes. Handoff file: `docs/handoffs/direct-instances.md`. pool-1's scene tree ranking in `docs/perf/zig-todo.md` ("Where to try reducing nodes") found that ParkVisuals holds 366 mesh nodes and the terrain 36. Draw those static chunks as `RenderingServer` instances instead of `MeshInstance3D` and `MultiMeshInstance3D` nodes. Keep:
- chunk culling, visibility ranges and shadow flags
- the chunk rebuilds (`tree_dirty`, `fence_dirty`)
- picking, if anything picks through these nodes
- RID cleanup when a park is closed, loaded or replaced

Count nodes and draw calls before and after (`tools/profile/engine_overhead.gd`, `--rendercount`). Take the same pictures before and after, at several distances on Low and Medium, and they must match. Then run `./play --benchmark=1` under the GPU lock. Tests: import, quick tier, `loadtest`, `loadclose`, the save tests, the whole suite.
